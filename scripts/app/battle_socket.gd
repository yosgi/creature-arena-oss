extends RefCounted

# 战斗 WebSocket 客户端（协议见 docs/net_protocol.md "WebSocket 消息"）。
# - 连接后先发 hello；收到 welcome 才算在线。
# - 意图（ready / play_card / rematch / leave）带 seq，从 1 单调递增；每个 seq 等待恰好一个 ack。
#   幂等意图（ready / rematch / leave）超时按原 seq 重发（服务端对重复 seq 只回缓存 ack，不会重复执行）。
# - play_card 有时效：待确认超过 play_card_timeout 秒（与 HUD 的 PENDING_SECONDS 一致），或收到
#   error rate_limited（被限流的消息服务端直接丢弃、不回 ack），则作废：不再重发，本地发出
#   ack_received(seq, false, "timeout", "play_card")。作废的 seq 号不复用；之后若服务端仍对它回 ack
#   （消息其实已执行），该 ack 被吞掉不再上报，以随后的快照为准。
# - 断线后指数退避自动重连；welcome.last_seq 为服务端已处理的最大 seq：
#   未确认且 seq <= last_seq 的意图按原 seq 重发以取回缓存 ack；seq > last_seq 的意图服务端从未收到，
#   本地判失败（reason "disconnected"），不在重连后补发过期操作；之后从 max(本地下一个 seq, last_seq + 1)
#   续号——已发出过的 seq 号一律不复用（旧连接上的在途消息仍可能被服务端按该 seq 执行）。
# - 服务端以关闭码 4000（"replaced"）关闭连接：同一席位凭证已在另一个客户端（如复制的浏览器标签页）上线，
#   或另一标签页用恢复票据换走了席位。此时进入终止状态，不再重连（否则两端无限互顶），发出 fatal_error("session_replaced")。
# - 协议 v3：hello 收到 error room_not_found（服务器重启后房间已不存在）同样终止，不无限重连；
#   error room_closed 可带 reason（如 "server_update" 部署排空），记录在 fatal_reason 供会话区分提示。
# - 重连（或进入 playing 后首次连接）时先等待完整快照，期间收到的 events 丢弃。
# - 协议 v5（docs/v6_contract.md 第 7 节）：合作随机挑战的 ready 只带 ready（无资格字段）；房主改难度 set_difficulty
#  （幂等意图，带 seq；拒绝原因 not_host / invalid_difficulty / invalid_state 经 ack 上报）；
#   服务端 coop_result 消息 {result, claim_token} 经 coop_result_received(result, claim_token) 上报（result 缺失时取扁平字段）。
#   start 中的 claim_token 原样随 match_started 交给会话；本层不记录、不打印任何令牌。
# - 心跳：每 ping_interval 秒发 ping；超过 idle_timeout 秒没有任何入站消息视为断线。
# - 服务端消息字段按类型安全读取（AppSettings.to_int / to_float / to_bool），畸形消息不产生脚本错误。
# 不依赖场景树：持有者每帧调用 update(delta)，时钟由 delta 累加（可注入），传输层可替换。

const Serde := preload("res://scripts/net/serde.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")

signal state_changed(state: int)
signal welcomed(seat: String, side: String, room: Dictionary, reconnected: bool)
signal room_updated(room: Dictionary)
signal match_started(info: Dictionary)
signal snapshot_received(tick: int, state: Dictionary)
signal events_received(tick: int, events: Array)
signal ack_received(seq: int, ok: bool, reason: String, intent: String)
signal peer_paused(seat: String, grace_left: float)
signal peer_resumed()
signal server_error(code: String, message: String)
signal fatal_error(code: String, message: String)
signal reconnecting(attempt: int, delay: float)
signal connection_lost()
signal coop_result_received(result: Dictionary, claim_token: String)
signal team_ping_received(seat: String, kind: String)
# 合作本地对局被服务端改回权威快照模式（docs/coop_local_lanes.md）
signal lane_mode_changed(mode: String, reason: String, match_seq: int)
# 决胜战：队友（失败方）的支援排在本地对局的某个 tick 生效
signal lane_support_received(tick: int, kind: String, unit_id: String, match_seq: int)

enum State { IDLE, CONNECTING, AUTHENTICATING, ONLINE, WAITING_RETRY, CLOSED }

# 传输层就绪状态（与 WebSocketPeer.State 数值一致）
const T_CONNECTING := 0
const T_OPEN := 1
const T_CLOSING := 2
const T_CLOSED := 3

# 收到这些 error 后不再重连
const FATAL_CODES: Array[String] = ["unauthorized", "version_mismatch", "room_closed", "room_not_found"]
# 服务端用新连接顶替同一席位的旧连接时使用的关闭码（server/room.gd CLOSE_REPLACED）
const CLOSE_REPLACED := 4000
const SESSION_REPLACED_CODE := "session_replaced"
const PLAY_CARD_TIMEOUT_REASON := "timeout"
const MAX_VOIDED_SEQS := 64
const DRAIN_SECONDS := 2.0


# 默认传输层：包装 WebSocketPeer
class WebSocketTransport extends RefCounted:
	var peer := WebSocketPeer.new()

	func _init() -> void:
		peer.inbound_buffer_size = 1 << 20
		peer.outbound_buffer_size = 1 << 18

	func connect_to_url(url: String) -> int:
		return peer.connect_to_url(url)

	func poll() -> void:
		peer.poll()

	func get_ready_state() -> int:
		return peer.get_ready_state()

	func send_text(text: String) -> int:
		if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return ERR_UNAVAILABLE
		return peer.send_text(text)

	func get_available_packet_count() -> int:
		return peer.get_available_packet_count()

	func get_packet_text() -> String:
		return peer.get_packet().get_string_from_utf8()

	# 对端关闭码；未正常关闭为 -1
	func get_close_code() -> int:
		return peer.get_close_code()

	func close(code: int, reason: String) -> void:
		var s := peer.get_ready_state()
		if s == WebSocketPeer.STATE_OPEN or s == WebSocketPeer.STATE_CONNECTING:
			peer.close(code, reason)


var ping_interval := 5.0
var idle_timeout := 15.0
var connect_timeout := 10.0
var ack_timeout := 3.0
var play_card_timeout := 1.5       # play_card 待确认上限（秒），超过即作废；与 HUD PENDING_SECONDS 一致
var backoff_base := 0.5
var backoff_max := 8.0
var backoff_jitter := 0.2          # 退避时长的随机比例；测试设 0
var max_reconnect_attempts := 10   # 连续失败超过此数发 connection_lost
var transport_factory: Callable    # () -> 传输层对象；无效时用 WebSocketTransport

var state: int = State.IDLE
var url := ""
var room_id := ""
var session_token := ""
var protocol_version := 1
var caps: Array = []   # hello.caps：客户端能力（合作本地对局 "coop_local_v1"）
var seat := ""
var side := ""
var team := ""                     # welcome 的 team（或 room.seats[seat].team）；旧服务端为 ""
var mode := ""                     # welcome 的 mode（或 room.mode）；旧服务端为 ""
var next_seq := 1
var last_server_seq := 0
var awaiting_snapshot := false
var attempt := 0
var rtt_ms := -1
var fatal_code := ""
var fatal_reason := ""             # 致命 error 附带的 reason（如 room_closed / server_update）

var _transport = null
var _draining: Array = []          # [{transport, until}]：已关闭但仍需 poll 以发出关闭帧 / 剩余数据
var _clock := 0.0
var _phase_started := 0.0
var _last_rx := 0.0
var _last_ping := 0.0
var _retry_at := 0.0
var _welcomed_once := false
var _pending: Dictionary = {}      # seq -> {msg, intent, sent_at, first_sent_at}
var _voided: Dictionary = {}       # 已作废但服务端可能已执行的 play_card：seq -> true（迟到 ack 静默丢弃）
var _rng := RandomNumberGenerator.new()


func open(p_url: String, p_room_id: String, p_session_token: String, p_protocol_version: int) -> void:
	url = p_url
	room_id = p_room_id
	session_token = p_session_token
	protocol_version = p_protocol_version
	attempt = 0
	next_seq = 1
	last_server_seq = 0
	awaiting_snapshot = false
	fatal_code = ""
	fatal_reason = ""
	_welcomed_once = false
	_pending.clear()
	_voided.clear()
	_connect()


# 主动关闭：不再重连，未确认的意图丢弃。
func close() -> void:
	_close_transport(1000, "client_close")
	_pending.clear()
	if state != State.CLOSED:
		_set_state(State.CLOSED)


func is_online() -> bool:
	return state == State.ONLINE


func is_reconnecting() -> bool:
	return state == State.WAITING_RETRY or (_welcomed_once and (state == State.CONNECTING or state == State.AUTHENTICATING))


func now() -> float:
	return _clock


func pending_seqs() -> Array:
	var keys := _pending.keys()
	keys.sort()
	return keys


func voided_seqs() -> Array:
	var keys := _voided.keys()
	keys.sort()
	return keys


# extra：附加字段（目前没有模式需要；保留扩展位）；不会覆盖 ready / t / seq
func send_ready(ready: bool, extra: Dictionary = {}) -> int:
	var fields := extra.duplicate()
	fields["ready"] = ready
	return _send_intent("ready", fields)


func send_play_card(card_id: String, target: Dictionary) -> int:
	return _send_intent("play_card", {"card_id": card_id, "target": target})


# 合作本地对局的出牌：已在本机 tick 生效，服务端在本线到达同一 tick 时重放后才回 ack（可能晚于 play_card_timeout），
# 因此不进出牌超时 / 作废流程，也不重发；ack 只用于诊断。
func send_lane_input(card_id: String, target: Dictionary, at_tick: int, match_seq: int) -> int:
	return _send_intent("lane_input", {"card_id": card_id, "target": target, "tick": at_tick, "match_seq": match_seq}, "play_card")


# 合作本地对局进度（无 seq、无 ack）：{match_seq, tick, hash_tick?, hash?, over?, decline?}
func send_lane_progress(fields: Dictionary) -> bool:
	if state != State.ONLINE:
		return false
	var msg := fields.duplicate()
	msg["t"] = "lane"
	_send_raw(msg)
	return true


# 决胜战支援（失败方）：kind = shield | partner（unit_id = 自己的客串单位）
func send_support(kind: String, unit_id: String = "") -> int:
	var fields := {"kind": kind}
	if unit_id != "":
		fields["unit_id"] = unit_id
	return _send_intent("support", fields)


# 合作随机挑战：房主改难度（服务端仅开战前接受，倒计时中则取消倒计时；成功后两人 ready 清零）
func send_set_difficulty(difficulty: String) -> int:
	return _send_intent("set_difficulty", {"difficulty": difficulty})


func send_set_team(team: Array) -> int:
	return _send_intent("set_team", {"team": team.duplicate()})


func send_rematch() -> int:
	return _send_intent("rematch", {})


func send_select_opponent(template_id: String) -> int:
	return _send_intent("select_opponent", {"template_id": template_id})


func send_team_ping(kind: String) -> int:
	if kind not in ["focus", "shield"]:
		return -1
	return _send_intent("team_ping", {"kind": kind})


func send_leave() -> int:
	return _send_intent("leave", {})


func update(delta: float) -> void:
	_clock += delta
	_poll_draining()
	# 出牌时效与连接状态无关：断线等待期间同样到期作废，重连后不再补发
	if state != State.IDLE and state != State.CLOSED:
		_expire_play_cards()
	match state:
		State.WAITING_RETRY:
			if _clock >= _retry_at:
				_connect()
		State.CONNECTING, State.AUTHENTICATING, State.ONLINE:
			_poll_transport()


# ---------------------------------------------------------------- 连接管理

func _connect() -> void:
	_close_transport(1000, "reconnect")
	_transport = transport_factory.call() if transport_factory.is_valid() else WebSocketTransport.new()
	_phase_started = _clock
	_set_state(State.CONNECTING)
	var err: int = _transport.connect_to_url(url)
	if err != OK:
		_connection_dropped()


func _poll_transport() -> void:
	var t = _transport
	if t == null:
		return
	t.poll()
	var rs: int = t.get_ready_state()
	if rs == T_OPEN and state == State.CONNECTING:
		_set_state(State.AUTHENTICATING)
		_phase_started = _clock
		_last_rx = _clock
		var hello := {"t": "hello", "v": protocol_version, "room_id": room_id, "session_token": session_token}
		if not caps.is_empty():
			hello["caps"] = caps.duplicate()
		_send_raw(hello)
	while t == _transport and t.get_available_packet_count() > 0:
		_handle_text(t.get_packet_text())
	# 处理消息时可能已关闭或换了传输层
	if t != _transport:
		return
	if rs == T_CLOSED:
		if _close_code_of(t) == CLOSE_REPLACED:
			_on_replaced()
		else:
			_connection_dropped()
		return
	match state:
		State.CONNECTING, State.AUTHENTICATING:
			if _clock - _phase_started > connect_timeout:
				_connection_dropped()
		State.ONLINE:
			if _clock - _last_rx > idle_timeout:
				_connection_dropped()
				return
			if _clock - _last_ping >= ping_interval:
				_last_ping = _clock
				_send_raw({"t": "ping", "ts": int(_clock * 1000.0)})
			_retransmit_overdue()


func _connection_dropped() -> void:
	_close_transport(1000, "drop")
	attempt += 1
	if attempt > max_reconnect_attempts:
		_fail_pending("disconnected", -1)
		_set_state(State.CLOSED)
		connection_lost.emit()
		return
	var delay := minf(backoff_base * pow(2.0, float(attempt - 1)), backoff_max)
	if backoff_jitter > 0.0:
		delay *= 1.0 + _rng.randf_range(-backoff_jitter, backoff_jitter)
	_retry_at = _clock + delay
	_set_state(State.WAITING_RETRY)
	reconnecting.emit(attempt, delay)


# 同一席位已在别处上线：终止，不重连
func _on_replaced() -> void:
	_terminate(SESSION_REPLACED_CODE, "This seat was opened in another tab or window.")


func _terminate(code: String, message: String) -> void:
	fatal_code = code
	_close_transport(1000, code)
	_pending.clear()
	_set_state(State.CLOSED)
	fatal_error.emit(code, message)


static func _close_code_of(t) -> int:
	if t != null and t.has_method("get_close_code"):
		return int(t.get_close_code())
	return -1


func _close_transport(code: int, reason: String) -> void:
	if _transport == null:
		return
	var t = _transport
	_transport = null
	t.close(code, reason)
	# 继续 poll 一小段时间，让已排队的 leave / 关闭帧发出去
	_draining.append({"transport": t, "until": _clock + DRAIN_SECONDS})


func _poll_draining() -> void:
	if _draining.is_empty():
		return
	var keep: Array = []
	for d in _draining:
		var t = d["transport"]
		t.poll()
		if t.get_ready_state() != T_CLOSED and _clock < float(d["until"]):
			keep.append(d)
	_draining = keep


func _set_state(s: int) -> void:
	if state == s:
		return
	state = s
	state_changed.emit(s)


# ---------------------------------------------------------------- 收发

func _send_raw(msg: Dictionary) -> void:
	if _transport != null:
		_transport.send_text(Serde.to_json(msg))


# wire_type：线上的消息类型（默认同 intent）；intent 只用于本地 ack / 超时分流
func _send_intent(intent: String, fields: Dictionary, wire_type: String = "") -> int:
	if state != State.ONLINE:
		return -1
	var seq := next_seq
	next_seq += 1
	var msg := fields.duplicate(true)
	msg["t"] = intent if wire_type == "" else wire_type
	msg["seq"] = seq
	_pending[seq] = {"msg": msg, "intent": intent, "sent_at": _clock, "first_sent_at": _clock}
	_send_raw(msg)
	return seq


func _retransmit_overdue() -> void:
	for seq in pending_seqs():
		var p: Dictionary = _pending[seq]
		if str(p["intent"]) == "play_card" or str(p["intent"]) == "lane_input":
			continue   # 出牌不重发：到期作废（_expire_play_cards）；本地对局出牌只等 ack
		if _clock - float(p["sent_at"]) >= ack_timeout:
			p["sent_at"] = _clock
			_send_raw(p["msg"])


func _expire_play_cards() -> void:
	for seq in pending_seqs():
		var p: Dictionary = _pending.get(seq, {})
		if str(p.get("intent", "")) == "play_card" and _clock - float(p["first_sent_at"]) >= play_card_timeout:
			_void_play_card(int(seq))


# 作废所有待确认的出牌（如收到 rate_limited：被丢弃的是哪条无从得知）
func _void_all_play_cards() -> void:
	for seq in pending_seqs():
		if str((_pending[seq] as Dictionary)["intent"]) == "play_card":
			_void_play_card(int(seq))


# 作废一条出牌：不再重发；seq 号保留不复用；服务端若已执行，迟到 ack 由 _on_ack 吞掉
func _void_play_card(seq: int) -> void:
	if not _pending.has(seq):
		return
	_pending.erase(seq)
	_voided[seq] = true
	while _voided.size() > MAX_VOIDED_SEQS:
		_voided.erase(voided_seqs()[0])
	ack_received.emit(seq, false, PLAY_CARD_TIMEOUT_REASON, "play_card")


# 本地判失败：seq 大于 above 的未确认意图（above < 0 表示全部）
func _fail_pending(reason: String, above: int) -> void:
	for seq in pending_seqs():
		if above >= 0 and int(seq) <= above:
			continue
		var p: Dictionary = _pending[seq]
		_pending.erase(seq)
		ack_received.emit(int(seq), false, reason, str(p["intent"]))


func _handle_text(text: String) -> void:
	# 先静默解析（坏帧不打印引擎错误），再按 serde 规则还原 Vector2
	var raw: Variant = AppSettings.parse_json_quiet(text)
	if not raw is Dictionary:
		return
	var msg: Dictionary = Serde.decode(raw)
	_last_rx = _clock
	var t: String = str(msg.get("t", ""))
	# welcome 之前只接受 welcome 与 error
	if state != State.ONLINE and t != "welcome" and t != "error":
		return
	match t:
		"welcome":
			_on_welcome(msg)
		"room":
			room_updated.emit(_as_dict(msg.get("room", {})))
		"start":
			awaiting_snapshot = true
			match_started.emit(msg)
		"snapshot":
			awaiting_snapshot = false
			snapshot_received.emit(AppSettings.to_int(msg.get("tick", 0)), _as_dict(msg.get("state", {})))
		"events":
			if awaiting_snapshot:
				return
			var evs: Variant = msg.get("events", [])
			events_received.emit(AppSettings.to_int(msg.get("tick", 0)), evs as Array if evs is Array else [])
		"ack":
			_on_ack(msg)
		"paused":
			peer_paused.emit(str(msg.get("seat", "")), maxf(0.0, AppSettings.to_float(msg.get("grace_left", 0.0))))
		"resumed":
			peer_resumed.emit()
		"coop_result":
			var inner: Variant = msg.get("result", null)
			var result: Dictionary = (inner as Dictionary).duplicate() if inner is Dictionary else msg.duplicate()
			result.erase("t")
			result.erase("claim_token")
			coop_result_received.emit(result, AppSettings.str_of(msg.get("claim_token", "")))
		"lane_support":
			lane_support_received.emit(AppSettings.to_int(msg.get("tick", -1), -1), AppSettings.str_of(msg.get("kind", "")), AppSettings.str_of(msg.get("unit_id", "")), AppSettings.to_int(msg.get("match_seq", -1), -1))
		"lane_mode":
			lane_mode_changed.emit(AppSettings.str_of(msg.get("mode", "")), AppSettings.str_of(msg.get("reason", "")), AppSettings.to_int(msg.get("match_seq", -1)))
		"team_ping":
			var kind := AppSettings.str_of(msg.get("kind", ""))
			if kind in ["focus", "shield"]:
				team_ping_received.emit(AppSettings.str_of(msg.get("seat", "")), kind)
		"pong":
			rtt_ms = maxi(0, int(_clock * 1000.0) - AppSettings.to_int(msg.get("ts", 0)))
		"error":
			_on_error(msg)


func _on_welcome(msg: Dictionary) -> void:
	var reconnected := _welcomed_once
	_welcomed_once = true
	attempt = 0
	seat = AppSettings.str_of(msg.get("seat", ""))
	side = AppSettings.str_of(msg.get("side", ""))
	last_server_seq = maxi(0, AppSettings.to_int(msg.get("last_seq", 0)))
	var room := _as_dict(msg.get("room", {}))
	var seat_info := _as_dict(_as_dict(room.get("seats", {})).get(seat, {}))
	team = AppSettings.team_letter(msg.get("team", seat_info.get("team", "")))
	mode = AppSettings.str_of(msg.get("mode", room.get("mode", "")))
	_set_state(State.ONLINE)
	_last_ping = _clock
	# 进入 playing 的房间：服务端随后先发完整快照，之前的增量事件不可用
	awaiting_snapshot = str(room.get("state", "")) == "playing"
	# 续号先于回调，保证监听方在信号里发送的新意图使用正确 seq；已发出过的 seq 号不复用
	next_seq = maxi(next_seq, last_server_seq + 1)
	for seq in pending_seqs():
		if int(seq) <= last_server_seq:
			var p: Dictionary = _pending[seq]
			p["sent_at"] = _clock
			_send_raw(p["msg"])
	_fail_pending("disconnected", last_server_seq)
	welcomed.emit(seat, side, room, reconnected)
	room_updated.emit(room)


func _on_ack(msg: Dictionary) -> void:
	var seq: int = AppSettings.to_int(msg.get("seq", -1), -1)
	if _voided.has(seq):
		# 已作废的出牌其实被服务端处理了：已在本地提示过，不再上报，界面由后续快照修正
		_voided.erase(seq)
		return
	if not _pending.has(seq):
		return   # 重发导致的重复 ack
	var p: Dictionary = _pending[seq]
	_pending.erase(seq)
	ack_received.emit(seq, AppSettings.to_bool(msg.get("ok", false)), str(msg.get("reason", "")), str(p["intent"]))


func _on_error(msg: Dictionary) -> void:
	var code: String = str(msg.get("code", ""))
	var message: String = str(msg.get("message", ""))
	if code in FATAL_CODES:
		fatal_reason = str(msg.get("reason", ""))
		_terminate(code, message)
		return
	if code == "rate_limited":
		# 被限流的消息服务端直接丢弃且不回 ack；出牌按原 seq 稍后重发会执行过时操作，立即作废
		_void_all_play_cards()
	server_error.emit(code, message)


static func _as_dict(v: Variant) -> Dictionary:
	return v as Dictionary if v is Dictionary else {}
