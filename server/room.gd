extends RefCounted

# 双人邀请房间：状态机、席位、会话凭证、seq/ack 幂等、限流、暂停与重连、战斗驱动。
# 状态：created → waiting_for_guest → both_joined → ready → countdown → playing → finished → closed
# 契约见 docs/net_protocol.md。所有时间参数 now 为服务端单调时钟秒数（可注入）。

const Secure := preload("res://server/secure.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const WsSchema := preload("res://server/ws_schema.gd")

const ACK_CACHE_SIZE := 64
# 一个限流窗口内超过 max_messages_per_second × 该倍数时直接断开连接
const RATE_HARD_FACTOR := 5
const SEAT_NAMES: Array[String] = ["host", "guest"]
const SEAT_SIDES := {"host": "player", "guest": "opponent"}
const PRE_GAME_STATES: Array[String] = ["waiting_for_guest", "both_joined", "ready", "countdown"]
# WS 关闭码
const CLOSE_NORMAL := 1000
const CLOSE_POLICY := 1008
const CLOSE_REPLACED := 4000


class Seat:
	extends RefCounted
	var name: String = ""
	var side: String = ""
	var joined: bool = false
	var connected: bool = false
	var is_ready: bool = false
	var pauses_used: int = 0
	var rematch: bool = false
	var token_digest: PackedByteArray = PackedByteArray()
	var conn = null
	var last_seq: int = 0
	var acks: Dictionary = {}          # seq -> ack 消息
	var ack_order: Array[int] = []
	var rate_window_start: float = -1.0
	var rate_count: int = 0
	var rate_notified: bool = false
	var joined_at: float = 0.0         # 本次占据席位的时刻
	var ever_connected: bool = false   # 本次占据后是否连上过 WS

	func _init(p_name: String, p_side: String) -> void:
		name = p_name
		side = p_side

	# 席位让出：凭证作废，seq 状态清空
	func reset_session() -> void:
		token_digest = PackedByteArray()
		conn = null
		joined = false
		connected = false
		is_ready = false
		rematch = false
		pauses_used = 0
		last_seq = 0
		acks = {}
		ack_order = []
		rate_window_start = -1.0
		rate_count = 0
		rate_notified = false
		joined_at = 0.0
		ever_connected = false

	func to_state() -> Dictionary:
		return {"joined": joined, "connected": connected, "ready": is_ready, "side": side, "pauses_used": pauses_used}


var room_id: String = ""
var state: String = "created"
var config: Dictionary = {}
var log = null
var runner = null
var seats: Dictionary = {}               # seat 名 -> Seat
var invite_digest: PackedByteArray = PackedByteArray()
var countdown_left: float = 0.0
var paused: bool = false
var pause_seat: String = ""
var grace_left: float = 0.0
var result: Dictionary = {}
var state_since: float = 0.0
var last_activity: float = 0.0
var closed_at: float = 0.0
var close_reason: String = ""
var creator_ip: String = ""
var _snap_acc: float = 0.0


func _init(p_room_id: String, p_config: Dictionary, p_log, sim_factory: Callable, now: float) -> void:
	room_id = p_room_id
	config = p_config
	log = p_log
	runner = BattleRunner.new(sim_factory)
	for seat_name in SEAT_NAMES:
		seats[seat_name] = Seat.new(seat_name, str(SEAT_SIDES[seat_name]))
	state_since = now
	last_activity = now


# ---------------------------------------------------------------- 凭证与加入

# 创建：生成 host 会话凭证与邀请令牌（只返回给调用方一次，内存中只存摘要）
func open_for_host(now: float) -> Dictionary:
	var host: Seat = seats["host"]
	var session_token := Secure.random_hex(32)
	var invite_token := Secure.random_hex(32)
	host.token_digest = Secure.sha256(session_token)
	host.joined = true
	host.joined_at = now
	invite_digest = Secure.sha256(invite_token)
	_set_state("waiting_for_guest", now, "created")
	return {"session_token": session_token, "invite_token": invite_token}


# 邀请令牌能否占据 guest 席位："ok" | "full" | "closed"
func join_status() -> String:
	if state == "closed":
		return "closed"
	var guest: Seat = seats["guest"]
	if state == "waiting_for_guest" and not guest.joined:
		return "ok"
	return "full"


func invite_matches(invite_token: String) -> bool:
	return Secure.token_matches(invite_token, invite_digest)


func join_guest(now: float) -> String:
	var guest: Seat = seats["guest"]
	guest.reset_session()
	var session_token := Secure.random_hex(32)
	guest.token_digest = Secure.sha256(session_token)
	guest.joined = true
	guest.joined_at = now
	_set_state("both_joined", now, "guest_joined")
	_broadcast_room()
	return session_token


# 用会话凭证找席位（定长比较，两席都比较一遍）；失败返回 ""
func seat_for_token(session_token: String) -> String:
	var found := ""
	for seat_name in SEAT_NAMES:
		var seat: Seat = seats[seat_name]
		if Secure.token_matches(session_token, seat.token_digest) and found == "":
			found = seat_name
	return found


func is_closed() -> bool:
	return state == "closed"


# ---------------------------------------------------------------- RoomState

func room_state() -> Dictionary:
	var seat_states := {}
	for seat_name in SEAT_NAMES:
		var seat: Seat = seats[seat_name]
		seat_states[seat_name] = seat.to_state()
	var host: Seat = seats["host"]
	var guest: Seat = seats["guest"]
	var d := {
		"room_id": room_id,
		"state": state,
		"protocol_version": int(config.get("protocol_version", 1)),
		"seats": seat_states,
		"paused": paused,
		"pause_seat": pause_seat,
		"grace_left": snappedf(maxf(0.0, grace_left), 0.01) if paused else 0.0,
		"result": result.duplicate(true),
		"rematch": {"host": host.rematch, "guest": guest.rematch},
	}
	if state == "countdown":
		d["countdown_left"] = snappedf(maxf(0.0, countdown_left), 0.01)
	return d


# ---------------------------------------------------------------- 连接

# hello 鉴权成功后挂上连接：发 welcome；战斗中补发 start 与完整快照；若是暂停方回来则恢复
func attach(seat_name: String, conn, now: float) -> void:
	var seat: Seat = seats[seat_name]
	var old = seat.conn
	seat.conn = conn
	seat.connected = true
	seat.ever_connected = true
	last_activity = now
	if old != null and old != conn:
		# 同一席位新连接顶替旧连接（如刷新页面）；旧连接关闭时不会再触发断线逻辑
		old.close_with(CLOSE_REPLACED, "replaced")
	_log_info("seat_connected", {"seat": seat_name, "replaced": old != null and old != conn})
	# 暂停方回来：先恢复状态，使 welcome 中的 RoomState 已是恢复后的
	var resumed := false
	if state == "playing" and paused and pause_seat == seat_name:
		_resume_state(now)
		resumed = true
	conn.send({"t": "welcome", "seat": seat_name, "side": seat.side, "room": room_state(), "last_seq": seat.last_seq})
	if state == "playing" and runner.has_sim():
		_send_start(seat)
		_send_snapshot(seat)
	elif state == "finished" and runner.has_sim():
		_send_snapshot(seat)
	if resumed:
		_announce_resumed(seat_name, now)
	elif state == "playing" and paused:
		conn.send({"t": "paused", "seat": pause_seat, "grace_left": snappedf(maxf(0.0, grace_left), 0.01)})
	_broadcast_room()


# 连接断开（非主动 leave）
func on_conn_closed(conn, now: float) -> void:
	var seat_name := ""
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if s.conn == conn:
			seat_name = n
	if seat_name == "":
		return
	var seat: Seat = seats[seat_name]
	seat.conn = null
	seat.connected = false
	_log_info("seat_disconnected", {"seat": seat_name, "state": state})
	if state in PRE_GAME_STATES:
		# 不在线的一方不能保持准备；倒计时中断线取消倒计时
		seat.is_ready = false
		if state == "countdown" or state == "ready":
			_cancel_countdown(now, "disconnect")
	elif state == "playing":
		_maybe_pause(seat, now)
	elif state == "finished":
		# 离线席位不保留准备 / 重赛投票残留，回来后需重新投票
		seat.is_ready = false
		seat.rematch = false
	_broadcast_room()


func _maybe_pause(seat: Seat, now: float) -> void:
	if paused:
		return  # 已在为另一方暂停；该方宽限结束后再看本方
	var max_pauses := int(config.get("max_pauses_per_seat", 3))
	if seat.pauses_used >= max_pauses:
		_log_info("pause_skipped", {"seat": seat.name, "pauses_used": seat.pauses_used})
		return
	seat.pauses_used += 1
	paused = true
	pause_seat = seat.name
	grace_left = float(config.get("reconnect_grace", 30.0))
	last_activity = now
	_log_info("battle_paused", {"seat": seat.name, "pauses_used": seat.pauses_used, "grace": grace_left})
	_send(_other_seat_name(seat.name), {"t": "paused", "seat": seat.name, "grace_left": snappedf(grace_left, 0.01)})


func _resume_state(now: float) -> void:
	_log_info("battle_resumed", {"seat": pause_seat})
	paused = false
	pause_seat = ""
	grace_left = 0.0
	last_activity = now


func _announce_resumed(returned_seat: String, now: float) -> void:
	for n in SEAT_NAMES:
		_send(n, {"t": "resumed"})
	# 若另一方此时也不在线，轮到它暂停（受次数限制）
	var other: Seat = seats[_other_seat_name(returned_seat)]
	if other.joined and not other.connected:
		_maybe_pause(other, now)


# ---------------------------------------------------------------- 消息

# 已鉴权连接上的一条消息：ws_server 已在解码前调用 admit_message 计入限流，
# 并已用 WsSchema 校验字段类型（类型不符的走 handle_bad_message，不会到这里）
func handle_message(seat_name: String, msg: Dictionary, now: float) -> void:
	var seat: Seat = seats[seat_name]
	if state == "closed":
		_send(seat_name, {"t": "error", "code": "room_closed", "message": "Room is closed."})
		if seat.conn != null:
			seat.conn.close_with(CLOSE_NORMAL, "room_closed")
		return
	var t := str(msg.get("t", ""))
	match t:
		"ping":
			var ts: Variant = msg.get("ts", null)
			if not (ts is float or ts is int or ts is String):
				ts = null
			_send(seat_name, {"t": "pong", "ts": ts})
			return
		"ready", "play_card", "rematch", "leave":
			pass
		"hello":
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Already authenticated."})
			return
		_:
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Unknown message type."})
			return
	var seq := _parse_seq(msg.get("seq", null))
	if seq < 1:
		_send(seat_name, {"t": "error", "code": "bad_message", "message": "Missing or invalid seq."})
		return
	if seq <= seat.last_seq:
		# 重放：不执行，只重发缓存的 ack
		if seat.acks.has(seq):
			var cached: Dictionary = seat.acks[seq]
			_send(seat_name, cached.duplicate(true))
		else:
			_send(seat_name, {"t": "ack", "seq": seq, "ok": false, "reason": "stale_seq"})
		return
	seat.last_seq = seq
	match t:
		"ready":
			_on_ready(seat, seq, msg, now)
		"play_card":
			_on_play_card(seat, seq, msg, now)
		"rematch":
			_on_rematch(seat, seq, now)
		"leave":
			_commit_ack(seat, seq, true, "")
			leave(seat_name, now, "ws")


# 已鉴权连接上的坏消息（无法解析 / 非对象 / 字段类型不符），已在解码前计入限流。
# 是合法 seq 的意图（ready / play_card / rematch / leave）：seq 已处理过 → 按幂等规则重发缓存 ack；
# 否则消耗该 seq 并回 ack{ok:false, reason:"bad_message"}（每个 seq 恰好一个 ack）。其余回 error bad_message。
func handle_bad_message(seat_name: String, msg: Variant, message: String, now: float) -> void:
	var seat: Seat = seats[seat_name]
	if state == "closed":
		handle_message(seat_name, {}, now)
		return
	if msg is Dictionary:
		var d: Dictionary = msg
		var t: Variant = d.get("t", null)
		var seq := WsSchema.parse_seq(d.get("seq", null))
		if t is String and WsSchema.INTENTS.has(str(t)) and seq >= 1:
			if seq <= seat.last_seq:
				if seat.acks.has(seq):
					var cached: Dictionary = seat.acks[seq]
					_send(seat_name, cached.duplicate(true))
				else:
					_send(seat_name, {"t": "ack", "seq": seq, "ok": false, "reason": "stale_seq"})
				return
			seat.last_seq = seq
			_commit_ack(seat, seq, false, "bad_message")
			return
	_send(seat_name, {"t": "error", "code": "bad_message", "message": message})


# 解码之前由 ws_server 对每条完整数据消息调用（含无法解析的坏帧）：返回 false 表示丢弃。
func admit_message(seat_name: String, now: float) -> bool:
	return _rate_ok(seats[seat_name], now)


# 每席位每秒最多 max_messages_per_second 条；超出丢弃并回 rate_limited（每个窗口只提示一次）。
# 被丢弃的消息不执行、不回 ack、不消耗 seq（服务端只要求 seq > last_seq）。
# 客户端约定：play_card 待确认超过 1.5 秒或收到 error rate_limited 即作废，不按原 seq 重发；
# 之后的新意图用更大的 seq（可跳号，从不复用），重连后 next_seq = max(next_seq, last_seq + 1)。
func _rate_ok(seat: Seat, now: float) -> bool:
	var limit := int(config.get("max_messages_per_second", 20))
	if seat.rate_window_start < 0.0 or now - seat.rate_window_start >= 1.0:
		seat.rate_window_start = now
		seat.rate_count = 0
		seat.rate_notified = false
	seat.rate_count += 1
	if seat.rate_count <= limit:
		return true
	if seat.rate_count > limit * RATE_HARD_FACTOR and seat.conn != null:
		_log_warn("rate_limit_disconnect", {"seat": seat.name, "count": seat.rate_count})
		seat.conn.close_with(CLOSE_POLICY, "rate_limited")
		return false
	if not seat.rate_notified:
		seat.rate_notified = true
		_log_warn("rate_limited", {"seat": seat.name})
		_send(seat.name, {"t": "error", "code": "rate_limited", "message": "Too many messages."})
	return false


static func _parse_seq(v: Variant) -> int:
	return WsSchema.parse_seq(v)


func _commit_ack(seat: Seat, seq: int, ok: bool, reason: String) -> void:
	var ack := {"t": "ack", "seq": seq, "ok": ok, "reason": reason}
	seat.acks[seq] = ack
	seat.ack_order.append(seq)
	while seat.ack_order.size() > ACK_CACHE_SIZE:
		var old: int = seat.ack_order.pop_front()
		seat.acks.erase(old)
	_send(seat.name, ack.duplicate(true))


func _on_ready(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	var v: Variant = msg.get("ready", null)
	if not v is bool:
		_commit_ack(seat, seq, false, "bad_message")
		return
	var want: bool = v
	if state != "both_joined" and state != "countdown":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	if seat.is_ready == want:
		return
	seat.is_ready = want
	_log_info("seat_ready", {"seat": seat.name, "ready": want})
	if state == "countdown" and not want:
		_cancel_countdown(now, "unready")
	elif state == "both_joined" and _both_ready():
		_set_state("ready", now, "both_ready")
		_start_countdown(now)
		return
	_broadcast_room()


func _both_ready() -> bool:
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if not (s.joined and s.connected and s.is_ready):
			return false
	return true


func _on_play_card(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if state != "playing":
		_commit_ack(seat, seq, false, "not_playing")
		return
	if paused:
		_commit_ack(seat, seq, false, "paused")
		return
	var card_v: Variant = msg.get("card_id", null)
	if not card_v is String or str(card_v).is_empty() or str(card_v).length() > 64:
		_commit_ack(seat, seq, false, "card_not_in_hand")
		return
	var target := _sanitize_target(msg.get("target", {}))
	if target.has("__invalid"):
		_commit_ack(seat, seq, false, "invalid_target")
		return
	last_activity = now
	var r: Dictionary = runner.try_play(seat.side, str(card_v), target)
	_commit_ack(seat, seq, bool(r["ok"]), str(r["reason"]))
	_flush_events()
	_check_battle_over(now)


# 只保留契约里的目标字段：unit_id(String)、point(Vector2，有限值)。类型不对视为非法目标。
static func _sanitize_target(v: Variant) -> Dictionary:
	if v == null:
		return {}
	if not v is Dictionary:
		return {"__invalid": true}
	var d: Dictionary = v
	var out := {}
	if d.has("unit_id"):
		var u: Variant = d["unit_id"]
		if not u is String or str(u).length() > 64:
			return {"__invalid": true}
		out["unit_id"] = str(u)
	if d.has("point"):
		var p: Variant = d["point"]
		if not p is Vector2:
			return {"__invalid": true}
		var pv: Vector2 = p
		if not pv.is_finite():
			return {"__invalid": true}
		out["point"] = pv
	return out


func _on_rematch(seat: Seat, seq: int, now: float) -> void:
	if state != "finished":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	var other: Seat = seats[_other_seat_name(seat.name)]
	if not other.joined:
		_commit_ack(seat, seq, false, "opponent_left")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	seat.rematch = true
	_log_info("rematch_requested", {"seat": seat.name})
	# 进入倒计时前要求双方都在线（离线席位的投票在断线时已清除，这里再兜底）
	if other.rematch and other.connected and seat.connected:
		_start_countdown(now)
		return
	_broadcast_room()


# 主动离开（WS leave 或 HTTP leave）：凭证作废；对战中视同立即弃权
func leave(seat_name: String, now: float, via: String) -> void:
	var seat: Seat = seats[seat_name]
	if not seat.joined or state == "closed":
		return
	_log_info("seat_left", {"seat": seat_name, "state": state, "via": via})
	var conn = seat.conn
	var prev_state := state
	match prev_state:
		"waiting_for_guest", "both_joined", "ready", "countdown":
			if seat_name == "host":
				seat.reset_session()
				_close_conn(conn, CLOSE_NORMAL, "left")
				close(now, "host_left")
				return
			seat.reset_session()
			# guest 让出席位：同一邀请链接可再次占用（席位空出、房间未关闭）；房主需对新对手重新准备
			var host: Seat = seats["host"]
			host.is_ready = false
			runner.discard()
			countdown_left = 0.0
			_set_state("waiting_for_guest", now, "guest_left")
		"playing":
			seat.joined = false
			seat.connected = false
			seat.token_digest = PackedByteArray()
			seat.conn = null
			_close_conn(conn, CLOSE_NORMAL, "left")
			_forfeit(seat_name, now)
			return
		"finished":
			seat.joined = false
			seat.connected = false
			seat.rematch = false
			seat.token_digest = PackedByteArray()
			seat.conn = null
	_close_conn(conn, CLOSE_NORMAL, "left")
	var any_joined := false
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		any_joined = any_joined or s.joined
	if state == "finished" and not any_joined:
		close(now, "both_left")
		return
	_broadcast_room()


func _close_conn(conn, code: int, reason: String) -> void:
	if conn != null:
		conn.close_with(code, reason)


# ---------------------------------------------------------------- 对局流程

func _start_countdown(now: float) -> void:
	# 主种子与每方抽牌种子都是独立的 63 位 CSPRNG 正整数，只在服务端内存中，不进快照 / 事件 / 日志
	runner.prepare(Secure.random_seed(), {"player": Secure.random_seed(), "opponent": Secure.random_seed()})
	result = {}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		s.rematch = false
		s.pauses_used = 0
		s.is_ready = true
	countdown_left = float(config.get("countdown_seconds", 3.0))
	_set_state("countdown", now, "start")
	_broadcast_room()


func _cancel_countdown(now: float, reason: String) -> void:
	runner.discard()
	countdown_left = 0.0
	_set_state("both_joined", now, reason)


func _begin_battle(now: float) -> void:
	_set_state("playing", now, "countdown_done")
	_snap_acc = 0.0
	_log_info("battle_started", {"tick_rate": runner.tick_rate(), "config_version": runner.config_version()})
	_broadcast_room()
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if s.connected:
			_send_start(s)
			_send_snapshot(s)
	_flush_events()


func _forfeit(loser_seat: String, now: float) -> void:
	var winner_seat := _other_seat_name(loser_seat)
	result = {"winner_side": str(SEAT_SIDES[winner_seat]), "winner_seat": winner_seat, "reason": "forfeit"}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	_finish(now)


func _check_battle_over(now: float) -> void:
	if state != "playing" or not runner.is_over():
		return
	var w: String = runner.winner()
	var winner_seat := ""
	for n in SEAT_NAMES:
		if str(SEAT_SIDES[n]) == w:
			winner_seat = n
	# 平局：winner_side 与 sim 一致为 "draw"，winner_seat 为 ""
	result = {"winner_side": w, "winner_seat": winner_seat, "reason": runner.end_reason()}
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if s.connected:
			_send_snapshot(s)
	_finish(now)


func _finish(now: float) -> void:
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		s.rematch = false
		if not s.connected:
			s.is_ready = false
	_set_state("finished", now, str(result.get("reason", "")))
	_log_info("battle_finished", {"winner_seat": result.get("winner_seat", ""), "reason": result.get("reason", ""), "tick": runner.tick()})
	_broadcast_room()


func close(now: float, reason: String) -> void:
	if state == "closed":
		return
	close_reason = reason
	closed_at = now
	paused = false
	pause_seat = ""
	grace_left = 0.0
	runner.discard()
	_set_state("closed", now, reason)
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if s.conn != null:
			s.conn.send({"t": "room", "room": room_state()})
			s.conn.send({"t": "error", "code": "room_closed", "message": "Room is closed."})
			s.conn.close_with(CLOSE_NORMAL, "room_closed")
			s.conn = null
		s.connected = false


# 每帧调用：倒计时、战斗推进、暂停宽限、空闲超时
func tick(delta: float, now: float) -> void:
	match state:
		"countdown":
			countdown_left -= delta
			if countdown_left <= 0.0:
				countdown_left = 0.0
				# 倒计时结束时任一方不在线：取消开局回到 both_joined（不进入暂停），不在线一方取消准备
				if not _both_connected():
					for n in SEAT_NAMES:
						var s: Seat = seats[n]
						if not s.connected:
							s.is_ready = false
					_cancel_countdown(now, "seat_offline")
					_broadcast_room()
				else:
					_begin_battle(now)
		"playing":
			if paused:
				grace_left -= delta
				if grace_left <= 0.0:
					_log_info("grace_expired", {"seat": pause_seat})
					_forfeit(pause_seat, now)
				return
			runner.advance(delta)
			_flush_events()
			_check_battle_over(now)
			if state != "playing":
				return
			var hz := maxf(1.0, float(config.get("snapshot_hz", 15)))
			_snap_acc += delta
			if _snap_acc >= 1.0 / hz:
				_snap_acc = fmod(_snap_acc, 1.0 / hz)
				for n in SEAT_NAMES:
					var s: Seat = seats[n]
					if s.connected:
						_send_snapshot(s)
		"waiting_for_guest":
			if _seat_never_connected("host", now):
				close(now, "host_never_connected")
			elif now - state_since > float(config.get("room_idle_timeout", 600.0)):
				close(now, "idle_timeout")
		"both_joined":
			if _seat_never_connected("host", now):
				close(now, "host_never_connected")
			elif _seat_never_connected("guest", now):
				_release_guest(now, "guest_never_connected")
			elif now - last_activity > float(config.get("room_idle_timeout", 600.0)):
				close(now, "idle_timeout")
		"finished":
			if now - last_activity > float(config.get("room_idle_timeout", 600.0)):
				close(now, "idle_timeout")


# 席位占据后 seat_connect_timeout 秒内从未连上 WS（如加入响应丢失的“幽灵 guest”、建房后不进房的 host）
func _seat_never_connected(seat_name: String, now: float) -> bool:
	var s: Seat = seats[seat_name]
	return s.joined and not s.ever_connected and now - s.joined_at > float(config.get("seat_connect_timeout", 60.0))


# 释放 guest 席位：凭证作废，房间回到 waiting_for_guest，同一邀请可再次加入
func _release_guest(now: float, reason: String) -> void:
	var guest: Seat = seats["guest"]
	_log_info("seat_released", {"seat": "guest", "reason": reason})
	_close_conn(guest.conn, CLOSE_NORMAL, "seat_released")
	guest.reset_session()
	var host: Seat = seats["host"]
	host.is_ready = false
	runner.discard()
	countdown_left = 0.0
	_set_state("waiting_for_guest", now, reason)
	_broadcast_room()


func _both_connected() -> bool:
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if not (s.joined and s.connected):
			return false
	return true


# ---------------------------------------------------------------- 发送

func _flush_events() -> void:
	var raw: Array = runner.drain()
	if raw.is_empty():
		return
	for n in SEAT_NAMES:
		var s: Seat = seats[n]
		if not s.connected:
			continue
		var filtered := BattleRunner.filter_events(raw, s.side)
		for g in BattleRunner.group_by_tick(filtered, runner.tick()):
			var group: Dictionary = g
			_send(n, {"t": "events", "tick": group["tick"], "events": group["events"]})


func _send_start(seat: Seat) -> void:
	_send(seat.name, {"t": "start", "seed_hidden": true, "config_version": runner.config_version(), "tick_rate": runner.tick_rate()})


func _send_snapshot(seat: Seat) -> void:
	_send(seat.name, {"t": "snapshot", "tick": runner.tick(), "state": runner.snapshot_for(seat.side)})


func _broadcast_room() -> void:
	var rs := room_state()
	for n in SEAT_NAMES:
		_send(n, {"t": "room", "room": rs})


func _send(seat_name: String, msg: Dictionary) -> void:
	var seat: Seat = seats[seat_name]
	if seat.conn != null:
		seat.conn.send(msg)


func _other_seat_name(seat_name: String) -> String:
	return "guest" if seat_name == "host" else "host"


func _set_state(new_state: String, now: float, reason: String) -> void:
	if new_state == state:
		return
	_log_info("room_state", {"from": state, "to": new_state, "reason": reason})
	state = new_state
	state_since = now
	last_activity = now


func _log_info(event: String, fields: Dictionary) -> void:
	if log != null:
		log.info(event, room_id, fields)


func _log_warn(event: String, fields: Dictionary) -> void:
	if log != null:
		log.warn(event, room_id, fields)
