extends RefCounted

# 双人房间会话：创建 / 加入 / 恢复席位 → 大厅（准备、倒计时）→ 远程战斗 → 结果（重赛投票 / 离开）。
# 战斗期间持有一个**不推进**的 BattleSim 镜像：只在收到 snapshot 时 load_snapshot；
# 画面与 HUD 的事件全部来自服务端 events（镜像自身产生的事件一律丢弃）；
# HUD 的出牌请求转换为 play_card 消息，服务端是唯一权威。
#
# 会话公共接口（与 solo_session.gd 一致，供 battle_screen.gd 使用）：
#   var sim; var viewer_side: String
#   signal sim_changed(); signal banner_changed(text); signal ended()
#   func is_remote() -> bool; func update(delta); func drain_events() -> Array
#   func play_card(card_id, target); func rematch(); func leave(); func get_banner() -> String; func dispose()

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal phase_changed(phase: String)
signal room_changed(room: Dictionary)
signal sim_changed()
signal banner_changed(text: String)
signal failed(code: String, message: String)
signal ended()

const PHASE_IDLE := "idle"
const PHASE_CONNECTING := "connecting"
const PHASE_LOBBY := "lobby"
const PHASE_BATTLE := "battle"
const PHASE_ERROR := "error"
const PHASE_ENDED := "ended"

# 加入失败时这些错误说明邀请链接已不可用：把地址改回 /，刷新不再重复加入
const DEAD_INVITE_CODES: Array[String] = ["invite_not_found", "room_full", "room_closed", "version_mismatch"]
# 这些错误说明本标签页的席位凭证已不可用，清除 sessionStorage（每标签页独立，不影响其他标签页）。
# session_replaced：同一凭证已在另一标签页上线；清除本页副本，避免刷新后再次互顶。
const DEAD_SEAT_CODES: Array[String] = ["unauthorized", "room_closed", "room_not_found", "version_mismatch", "session_replaced"]
# 席位已被另一客户端接管：本页不得再以该席位发出任何意图（含 HTTP leave，否则会让另一标签页弃权）
const SEAT_TAKEN_CODES: Array[String] = ["session_replaced"]
# 本地合成的 card_rejected 与服务端同 card_id 的 card_rejected 视为同一次拒绝的时间窗口（秒）
const REJECT_DEDUPE_SECONDS := 2.0

var api            # room_api.gd 或测试替身：create_room / join_room / leave_room
var socket         # battle_socket.gd
var bridge         # web_bridge.gd 或测试替身
var sim_factory: Callable   # () -> BattleSim 镜像；无效时用默认配置构造
var server_url := ""
var protocol_version := 1

var phase := PHASE_IDLE
var busy_key := ""           # 连接阶段给等待页显示的词条 key，如 room.busy.creating（界面经 Loc 取文案）
var room_id := ""
var seat := ""
var side := ""
var viewer_side := "player"
var session_token := ""
var ws_url := ""
var invite_path := ""
var room: Dictionary = {}
var sim = null
var error_code := ""
var error_message := ""
var last_reject_reason := ""

var _events: Array = []
var _new_match_pending := false
var _resync_same_match := false   # 对战中断线重连：服务端会补发 start + snapshot，属于同一局
var _peer_grace := -1.0        # 对方断线宽限剩余秒，<0 表示无
var _countdown_left := -1.0
var _banner_key := ""         # 横幅词条 key（"" 表示无横幅）；文案按当前语言在 get_banner() 生成
var _banner_params: Dictionary = {}
var _card_by_seq: Dictionary = {}
var _local_rejects: Dictionary = {}    # card_id -> socket 时钟：本地已合成 card_rejected
var _server_rejects: Dictionary = {}   # card_id -> socket 时钟：服务端已发来本方 card_rejected
var _config = null


func _init(p_api, p_socket, p_bridge, p_server_url: String = "", p_protocol_version: int = 1, p_sim_factory: Callable = Callable()) -> void:
	api = p_api
	socket = p_socket if p_socket != null else BattleSocket.new()
	bridge = p_bridge
	server_url = p_server_url
	protocol_version = p_protocol_version
	sim_factory = p_sim_factory
	socket.welcomed.connect(_on_welcomed)
	socket.room_updated.connect(_on_room_updated)
	socket.match_started.connect(_on_match_started)
	socket.snapshot_received.connect(_on_snapshot)
	socket.events_received.connect(_on_events)
	socket.ack_received.connect(_on_ack)
	socket.peer_paused.connect(_on_peer_paused)
	socket.peer_resumed.connect(_on_peer_resumed)
	socket.fatal_error.connect(_on_fatal_error)
	socket.connection_lost.connect(_on_connection_lost)
	socket.state_changed.connect(_on_socket_state)


# ---------------------------------------------------------------- 入口

func start_create() -> void:
	_set_busy("room.busy.creating")
	api.create_room(_on_create_done)


func start_join(invite_token: String) -> void:
	_set_busy("room.busy.joining")
	api.join_room(invite_token, _on_join_done)


# 用已保存的凭证重回原席位（刷新页面后）
func start_resume(creds: Dictionary) -> void:
	_set_busy("room.busy.reconnecting")
	_adopt({"room_id": creds.get("room_id", ""), "seat": creds.get("seat", ""), "session_token": creds.get("session_token", ""), "ws_url": creds.get("ws_url", "")})
	_open_socket()


# ---------------------------------------------------------------- 会话公共接口

func is_remote() -> bool:
	return true


func update(delta: float) -> void:
	socket.update(delta)
	if _countdown_left > 0.0:
		_countdown_left = maxf(0.0, _countdown_left - delta)
	if _peer_grace > 0.0:
		_peer_grace = maxf(0.0, _peer_grace - delta)
	_refresh_banner()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func play_card(card_id: String, target: Dictionary) -> void:
	if phase != PHASE_BATTLE:
		return
	var seq: int = socket.send_play_card(card_id, target)
	if seq < 0:
		_push_reject(card_id, "disconnected")
		return
	_card_by_seq[seq] = card_id


func rematch() -> void:
	socket.send_rematch()


func set_ready(ready: bool) -> bool:
	return socket.send_ready(ready) > 0


# 主动离开：WS leave（在线时）+ HTTP leave 兜底，清除凭证，回到菜单。
# 席位已被另一标签页接管时不发任何 leave：那是另一标签页仍在使用的席位。
func leave() -> void:
	if phase == PHASE_ENDED:
		return
	var seat_taken := error_code in SEAT_TAKEN_CODES
	if socket.is_online() and not seat_taken:
		socket.send_leave()
	if api != null and room_id != "" and session_token != "" and not seat_taken:
		api.leave_room(room_id, session_token, Callable())
	_shutdown()
	_set_phase(PHASE_ENDED)
	ended.emit()


# 不经 leave 直接结束（如错误页返回菜单）：关闭连接并清除凭证
func dispose() -> void:
	if phase == PHASE_ENDED:
		return
	_shutdown()
	phase = PHASE_ENDED


# 当前横幅文案（按当前语言）；语言切换后调用方重新取即可，不影响会话状态
func get_banner() -> String:
	return Loc.t(_banner_key, _banner_params) if _banner_key != "" else ""


func get_banner_key() -> String:
	return _banner_key


# ---------------------------------------------------------------- 大厅辅助

func get_room_state() -> String:
	return str(room.get("state", ""))


func get_seat_info(which_seat: String) -> Dictionary:
	var seats: Dictionary = room.get("seats", {}) if room.get("seats", {}) is Dictionary else {}
	var v: Variant = seats.get(which_seat, {})
	return v as Dictionary if v is Dictionary else {}


func is_my_ready() -> bool:
	return bool(get_seat_info(seat).get("ready", false))


func get_countdown_left() -> float:
	return _countdown_left


func is_online() -> bool:
	return socket.is_online()


func is_reconnecting() -> bool:
	return socket.is_reconnecting()


# 邀请链接：Web 版用页面 origin，桌面版用服务器地址（服务端对 /join/* 返回 index.html）
func get_invite_url() -> String:
	if invite_path == "":
		return ""
	var base := ""
	if bridge != null and bridge.is_web():
		base = str(bridge.get_origin())
	if base == "":
		base = server_url
	return base + invite_path


func get_result() -> Dictionary:
	var v: Variant = room.get("result", {})
	return v as Dictionary if v is Dictionary else {}


# ---------------------------------------------------------------- HTTP 回调

func _on_create_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return   # 已取消
	if not bool(res.get("ok", false)):
		_fail(str(res.get("error", "")), str(res.get("message", "")))
		return
	var data: Dictionary = res.get("data", {})
	_adopt(data)
	invite_path = str(data.get("invite_path", ""))
	_open_socket()


func _on_join_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return
	if not bool(res.get("ok", false)):
		var code: String = str(res.get("error", ""))
		if code in DEAD_INVITE_CODES:
			_reset_address()
		_fail(code, str(res.get("message", "")))
		return
	_adopt(res.get("data", {}))
	# 凭证已存入 sessionStorage 之后再改地址，刷新时据此重连原席位而不是重复加入
	_reset_address()
	_open_socket()


func _adopt(data: Dictionary) -> void:
	room_id = str(data.get("room_id", ""))
	seat = str(data.get("seat", ""))
	session_token = str(data.get("session_token", ""))
	ws_url = str(data.get("ws_url", ""))
	side = str(data.get("side", ""))
	if side == "":
		side = AppSettings.side_for_seat(seat)
	viewer_side = side if side != "" else "player"
	AppSettings.save_credentials(bridge, {"room_id": room_id, "seat": seat, "session_token": session_token, "ws_url": ws_url})


func _open_socket() -> void:
	if room_id == "" or session_token == "" or ws_url == "":
		_fail("bad_response", "missing room credentials")
		return
	socket.open(ws_url, room_id, session_token, protocol_version)


func _reset_address() -> void:
	if bridge != null and bridge.is_web():
		bridge.replace_path("/")


# ---------------------------------------------------------------- WS 回调

func _on_welcomed(p_seat: String, p_side: String, _room: Dictionary, reconnected: bool) -> void:
	# 此时 room 仍是断线前的状态（room_updated 在 welcomed 之后发出）
	_resync_same_match = reconnected and sim != null and get_room_state() == "playing"
	if p_seat != "":
		seat = p_seat
	if p_side != "":
		side = p_side
		viewer_side = p_side
	if phase == PHASE_CONNECTING:
		_set_phase(PHASE_LOBBY)


func _on_room_updated(p_room: Dictionary) -> void:
	if p_room.is_empty():
		return
	room = p_room
	var rs := get_room_state()
	_countdown_left = float(room.get("countdown_left", 0.0)) if rs == "countdown" else -1.0
	if bool(room.get("paused", false)) and str(room.get("pause_seat", "")) != seat:
		_peer_grace = float(room.get("grace_left", 0.0))
	elif not bool(room.get("paused", false)):
		_peer_grace = -1.0
	room_changed.emit(room)
	if rs == "closed" and (phase == PHASE_CONNECTING or phase == PHASE_LOBBY):
		_fail("room_closed", "room closed")
		return
	_refresh_banner()


func _on_match_started(_info: Dictionary) -> void:
	if _resync_same_match:
		# 重连补发的 start：继续使用同一镜像，只等完整快照覆盖
		_resync_same_match = false
		return
	_new_match_pending = true
	_card_by_seq.clear()
	_local_rejects.clear()
	_server_rejects.clear()


func _on_snapshot(_tick: int, state: Dictionary) -> void:
	if phase == PHASE_ERROR or phase == PHASE_ENDED:
		return
	_resync_same_match = false
	if sim == null or _new_match_pending:
		sim = _make_sim()
		_discard_sim_events()
		sim.load_snapshot(state)
		_discard_sim_events()
		_events.clear()
		_new_match_pending = false
		if phase != PHASE_BATTLE:
			_set_phase(PHASE_BATTLE)
		else:
			sim_changed.emit()
	else:
		sim.load_snapshot(state)
		_discard_sim_events()
	_refresh_banner()


func _on_events(_tick: int, events: Array) -> void:
	if sim == null or phase != PHASE_BATTLE:
		return
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		if str(e.get("type", "")) == "card_rejected" and str(e.get("side", "")) == viewer_side:
			var cid: String = str(e.get("card_id", ""))
			# 本地已就同一张卡合成过拒绝（ack 先到）：不再重复提示
			if _recent(_local_rejects, cid):
				_local_rejects.erase(cid)
				continue
			_server_rejects[cid] = socket.now()
			last_reject_reason = str(e.get("reason", ""))
		_events.append(e)


# 出牌 ack：服务端对规则层（can_play_card）与协议层的拒绝都只回 ack ok:false，不发 card_rejected 事件，
# 因此任何 ok:false 都在本地合成 card_rejected，供 HUD 显示原因并让卡牌立即回手。
# 每个 seq 至多合成一次（_card_by_seq 取出即删）；若服务端已就同一张卡发来 card_rejected 则不再合成。
# 本地作废的出牌（reason "timeout"）同样经此处反馈；其迟到 ack 由 socket 吞掉，不会二次提示。
func _on_ack(seq: int, ok: bool, reason: String, intent: String) -> void:
	if intent != "play_card" or not _card_by_seq.has(seq):
		return
	var card_id: String = str(_card_by_seq[seq])
	_card_by_seq.erase(seq)
	if ok:
		return
	last_reject_reason = reason
	if _recent(_server_rejects, card_id):
		_server_rejects.erase(card_id)
		return
	_push_reject(card_id, reason)


func _on_peer_paused(p_seat: String, grace_left: float) -> void:
	if p_seat != seat:
		_peer_grace = grace_left
		_refresh_banner()


func _on_peer_resumed() -> void:
	_peer_grace = -1.0
	_refresh_banner()


func _on_fatal_error(code: String, message: String) -> void:
	_fail(code, message)


func _on_connection_lost() -> void:
	_fail("connection_lost", "could not reconnect")


func _on_socket_state(_state: int) -> void:
	_refresh_banner()
	room_changed.emit(room)


# ---------------------------------------------------------------- 内部

func _set_busy(key: String) -> void:
	busy_key = key
	error_code = ""
	error_message = ""
	_set_phase(PHASE_CONNECTING)


func _set_phase(p: String) -> void:
	if phase == p:
		return
	phase = p
	phase_changed.emit(p)


func _fail(code: String, message: String) -> void:
	if phase == PHASE_ENDED or phase == PHASE_ERROR:
		return
	error_code = code if code != "" else "http_error"
	error_message = message
	socket.close()
	if error_code in DEAD_SEAT_CODES:
		AppSettings.clear_credentials(bridge)
	_set_phase(PHASE_ERROR)
	failed.emit(error_code, message)


func _shutdown() -> void:
	socket.close()
	AppSettings.clear_credentials(bridge)
	_events.clear()


func _make_sim():
	if sim_factory.is_valid():
		return sim_factory.call()
	if _config == null:
		_config = BattleConfig.load_default()
	return BattleSim.new(_config, 1)


func _discard_sim_events() -> void:
	if sim != null and sim.has_method("drain_events"):
		sim.drain_events()


func _push_reject(card_id: String, reason: String) -> void:
	last_reject_reason = reason
	if sim == null:
		return
	_local_rejects[card_id] = socket.now()
	_events.append({"type": "card_rejected", "side": viewer_side, "card_id": card_id, "reason": reason,
		"time": float(sim.elapsed), "tick": int(sim.tick)})


# card_id 是否在去重窗口内出现过；过期条目顺带清理
func _recent(table: Dictionary, card_id: String) -> bool:
	var now: float = socket.now()
	for k in table.keys():
		if now - float(table[k]) > REJECT_DEDUPE_SECONDS:
			table.erase(k)
	return table.has(card_id)


func _refresh_banner() -> void:
	var b := _compute_banner()
	var key: String = str(b[0])
	var params: Dictionary = b[1]
	if key != _banner_key or params != _banner_params:
		_banner_key = key
		_banner_params = params
		banner_changed.emit(get_banner())


# 返回 [词条 key, 占位参数]；key 为 "" 表示无横幅
func _compute_banner() -> Array:
	if phase != PHASE_BATTLE:
		return ["", {}]
	if not socket.is_online():
		return ["banner.reconnecting", {}]
	if socket.awaiting_snapshot:
		return ["banner.syncing", {}]
	var other := AppSettings.other_seat(seat)
	var rs := get_room_state()
	if _peer_grace >= 0.0:
		return ["banner.opponent_disconnected_grace", {"seconds": ceili(_peer_grace)}]
	match rs:
		"playing":
			if not bool(get_seat_info(other).get("connected", true)):
				return ["banner.opponent_disconnected", {}]
		"countdown":
			return ["banner.rematch_in", {"seconds": maxi(1, ceili(_countdown_left))}]
		"closed":
			return ["banner.room_closed", {}]
		"finished":
			var other_info := get_seat_info(other)
			if not bool(other_info.get("joined", true)):
				return ["banner.rival_left", {}]
			var votes: Dictionary = room.get("rematch", {}) if room.get("rematch", {}) is Dictionary else {}
			var mine := bool(votes.get(seat, false))
			var theirs := bool(votes.get(other, false))
			if mine and not theirs:
				return ["banner.waiting_rematch", {}]
			if theirs and not mine:
				return ["banner.rival_wants_rematch", {}]
	return ["", {}]
