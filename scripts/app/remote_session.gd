extends RefCounted

# 好友房间会话（协议 v3，见 docs/progression_2v2_contract.md 第 3 节）：
# 创建（选 1v1 / 2v2）/ 加入 / 刷新重连 / 恢复票据回席 → 大厅（全部席位、准备、倒计时）→ 远程战斗 → 结果（全员重赛投票 / 离开）。
# 战斗期间持有一个**不推进**的 BattleSim 镜像：只在收到 snapshot 时 load_snapshot；
# 画面与 HUD 的事件全部来自服务端 events（镜像自身产生的事件一律丢弃）；
# HUD 的出牌请求转换为 play_card 消息，服务端是唯一权威。
#
# 席位 / 队伍：席位 id s0…s3（s0 为房主；旧服务端为 host / guest）。side 与 team 以服务端为准
#（HTTP 响应、welcome、RoomState.seats[*].side / team），缺失时按 AppSettings 映射回退。
# viewer_side = 本席位的 side（1v1 为 player / opponent，2v2 为 a1 / b1 / a2 / b2）；
# 画面与 HUD 按 viewer_side 所在队伍翻转（由战斗表现层用 sim.team_of 决定）。
#
# 凭证：
# - sessionStorage 席位凭证（刷新同一标签页时直接 WS 重连）：见 AppSettings.save_credentials。
# - localStorage 恢复票据（关闭标签后重开）：create / join / resume 的 HTTP 响应签发，单次使用；
#   start_resume_ticket 调用 /api/rooms/resume 换取新会话与新票据。主动离开、房间结束、
#   ticket_invalid / room_not_found 等房间已不可用的错误时删除。票据不进 URL / 日志 / 单人存档。
# - 服务器重启：hello 收到 room_not_found、resume 收到 ticket_invalid / room_not_found → 终止（不重连），
#   错误页显示"房间已结束"并提供重新开房；server_draining（503）与 room_closed reason server_update
#   → 提示"服务器即将更新，请稍后再开房"。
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
# 重赛投票未成功（ack 被拒或未连接）：battle_screen 据此让 HUD 的"再来一局"按钮恢复可按
signal rematch_rejected(reason: String)

const PHASE_IDLE := "idle"
const PHASE_CONNECTING := "connecting"
const PHASE_LOBBY := "lobby"
const PHASE_BATTLE := "battle"
const PHASE_ERROR := "error"
const PHASE_ENDED := "ended"

# 本地错误码：房间因服务器更新（部署排空）被关闭（服务端 room_closed + reason server_update）
const SERVER_UPDATE_CODE := "server_update"
const SERVER_UPDATE_REASON := "server_update"
# 本地错误码：房主离开导致房间关闭（服务端 close_reason host_left）
const HOST_LEFT_CODE := "host_left"
const HOST_LEFT_REASON := "host_left"

# 加入失败时这些错误说明邀请链接已不可用：把地址改回 /，刷新不再重复加入
const DEAD_INVITE_CODES: Array[String] = ["invite_not_found", "room_full", "room_closed", "version_mismatch", "room_not_found", "server_draining",
	"server_update", "host_left"]
# 这些错误说明本标签页的席位凭证已不可用，清除 sessionStorage（每标签页独立，不影响其他标签页）。
# session_replaced：同一凭证已在另一标签页上线；清除本页副本，避免刷新后再次互顶。
const DEAD_SEAT_CODES: Array[String] = ["unauthorized", "room_closed", "room_not_found", "version_mismatch", "session_replaced",
	"ticket_invalid", "server_draining", "server_update", "host_left"]
# 这些错误说明房间已结束 / 不可回：删除 localStorage 恢复票据（只删本房间或本次使用的那张，不误删其他标签页的新票据）。
# session_replaced 与 unauthorized 不删：席位可能正被另一标签页以新票据使用。
# version_mismatch 不删：刷新到新版客户端后仍可用票据回到房间（房间若已不在，届时服务端回 room_not_found 再删）。
const ROOM_ENDED_CODES: Array[String] = ["room_closed", "room_not_found", "ticket_invalid", "server_draining", "server_update", "host_left"]
# 错误页提供"重新开房"的错误码
const RECREATE_CODES: Array[String] = ["room_not_found", "ticket_invalid", "room_closed", "host_left"]
# 席位已被另一客户端接管：本页不得再以该席位发出任何意图（含 HTTP leave，否则会让另一标签页弃权）
const SEAT_TAKEN_CODES: Array[String] = ["session_replaced"]
# 房间状态：等待玩家加入 / 全部席位已加入（兼容旧名 waiting_for_guest / both_joined）
const WAITING_STATES: Array[String] = ["waiting_for_guest", "waiting_for_players", "waiting"]
const FULL_STATES: Array[String] = ["both_joined", "all_joined", "full"]
# 本地合成的 card_rejected 与服务端同 card_id 的 card_rejected 视为同一次拒绝的时间窗口（秒）
const REJECT_DEDUPE_SECONDS := 2.0
# 在线期间刷新本地票据到期时间的间隔（秒）。服务端规则：席位在线时票据一直有效，
# 断线后自 max(签发 / 使用, 断线) 起 resume_ticket_ttl 内有效；本地到期时间因此在在线期间滑动，最多比服务端早这么久。
const TICKET_REFRESH_SECONDS := 30.0

var api            # room_api.gd 或测试替身：create_room / join_room / resume_room / leave_room
var socket         # battle_socket.gd
var bridge         # web_bridge.gd 或测试替身
var sim_factory: Callable   # () -> BattleSim 镜像；无效时用默认配置构造
var clock_unix: Callable    # () -> Unix 秒（UTC），用于恢复票据到期；测试可注入
var server_url := ""
var protocol_version := 1

var phase := PHASE_IDLE
var busy_key := ""           # 连接阶段给等待页显示的词条 key，如 room.busy.creating（界面经 Loc 取文案）
var mode := AppSettings.MODE_1V1
var room_id := ""
var seat := ""
var side := ""
var team := ""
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
var _ticket_used := ""         # 本次 start_resume_ticket 使用的票据（失败时只删这一张）
var _ticket_seat := ""         # 该票据记录的席位
var _ticket := ""              # 本席位当前持有的恢复票据（最近一次 HTTP 签发）
var _ticket_ttl := AppSettings.RESUME_DEFAULT_TTL
var _ticket_refresh_left := 0.0
var _result_shown := false     # 本局结算（battle_ended）已交给画面 / HUD：服务端事件或本地合成，二者只取其一
var _resyncing := false        # 重连后尚未收到第一份快照
var _synth_result: Dictionary = {}   # 本局本地合成的结算 {winner, end_reason, winner_team}
var _match_seq := -1           # 服务端对局序号（start / RoomState 的 match_seq；服务端未提供时为 -1）
var _last_snapshot_tick := -1  # 最近一份快照的 tick（换局回退判断）
var _new_match_pending := false
var _resync_same_match := false   # 对战中断线重连：服务端会补发 start + snapshot，属于同一局
var _peer_grace := -1.0        # 其他席位断线宽限剩余秒，<0 表示无
var _pause_seat := ""          # 断线暂停的席位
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

# 房主建房：p_mode 为 "1v1"（2 席位）或 "2v2"（4 席位）
func start_create(p_mode: String = AppSettings.MODE_1V1) -> void:
	mode = AppSettings.normalize_mode(p_mode)
	_set_busy("room.busy.creating")
	api.create_room(mode, _on_create_done)


func start_join(invite_token: String) -> void:
	_set_busy("room.busy.joining")
	api.join_room(invite_token, _on_join_done)


# 用 sessionStorage 中的席位凭证重回原席位（同一标签页刷新后）：直接 WS hello，不走 HTTP
func start_reconnect(creds: Dictionary) -> void:
	_set_busy("room.busy.reconnecting")
	_adopt({"room_id": creds.get("room_id", ""), "seat": creds.get("seat", ""), "session_token": creds.get("session_token", ""), "ws_url": creds.get("ws_url", "")})
	# 刷新前本标签页签发的恢复票据仍在 localStorage：继续在在线期间顺延它的本地到期时间
	# 按 room_id + seat 匹配：同一浏览器其他席位的票据（及房主的邀请路径）不会被取到
	var rec := AppSettings.peek_resume_ticket(bridge, room_id, seat) if seat != "" and room_id != "" else {}
	if not rec.is_empty():
		_ticket = str(rec["resume_ticket"])
		# 房主刷新：邀请令牌不会再由服务端返回，从票据记录取回邀请路径，继续邀请空位
		if str(rec.get("invite_path", "")) != "" and _seat_is_host_id(seat):
			invite_path = str(rec["invite_path"])
	_open_socket()


# 旧名（v2）：等同 start_reconnect
func start_resume(creds: Dictionary) -> void:
	start_reconnect(creds)


# 用 localStorage 中未过期的恢复票据换取原席位的新会话（关闭标签后重开）。record 见 AppSettings.load_resume_ticket。
func start_resume_ticket(record: Dictionary) -> void:
	_ticket_used = str(record.get("resume_ticket", ""))
	room_id = str(record.get("room_id", ""))
	ws_url = str(record.get("ws_url", ""))
	_ticket_seat = str(record.get("seat", ""))
	if str(record.get("invite_path", "")) != "" and _seat_is_host_id(_ticket_seat):
		invite_path = str(record.get("invite_path", ""))
	_set_busy("room.busy.resuming")
	if _ticket_used == "":
		_fail("ticket_invalid", "missing resume ticket")
		return
	api.resume_room(_ticket_used, room_id, _on_resume_done)


# ---------------------------------------------------------------- 会话公共接口

func is_remote() -> bool:
	return true


func update(delta: float) -> void:
	socket.update(delta)
	_ticket_refresh_left -= delta
	if _ticket_refresh_left <= 0.0 and socket.is_online():
		_touch_ticket()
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
	if socket.send_rematch() < 0:
		rematch_rejected.emit("disconnected")


func set_ready(ready: bool) -> bool:
	return socket.send_ready(ready) > 0


# 主动离开：WS leave（在线时）+ HTTP leave 兜底，清除席位凭证与恢复票据，回到菜单。
# 席位已被另一标签页接管时不发任何 leave：那是另一标签页仍在使用的席位（票据也属于它，不删）。
func leave() -> void:
	if phase == PHASE_ENDED:
		return
	var seat_taken := error_code in SEAT_TAKEN_CODES
	if socket.is_online() and not seat_taken:
		socket.send_leave()
	if api != null and room_id != "" and session_token != "" and not seat_taken:
		api.leave_room(room_id, session_token, Callable())
	if not seat_taken:
		_clear_ticket(true)
	_shutdown()
	_set_phase(PHASE_ENDED)
	ended.emit()


# 不经 leave 直接结束（如错误页返回菜单）：关闭连接并清除本标签页席位凭证。
# 恢复票据保留（房间可能仍在，例如网络错误），房间已结束的错误在 _fail 时已删除。
func dispose() -> void:
	if phase == PHASE_ENDED:
		return
	_shutdown()
	phase = PHASE_ENDED


# 当前横幅文案（按当前语言）；语言切换后调用方重新取即可，不影响会话状态
func get_banner() -> String:
	if _banner_key == "":
		return ""
	var params := _banner_params.duplicate()
	if params.has("who_seat"):
		params["who"] = who_text(str(params["who_seat"]))
	return Loc.t(_banner_key, params)


func get_banner_key() -> String:
	return _banner_key


# ---------------------------------------------------------------- 大厅辅助

func get_room_state() -> String:
	return str(room.get("state", ""))


func is_two_vs_two() -> bool:
	return mode == AppSettings.MODE_2V2


func is_draining() -> bool:
	return AppSettings.to_bool(room.get("draining", false), false)


func is_waiting_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in WAITING_STATES


func is_full_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in FULL_STATES


func get_seat_info(which_seat: String) -> Dictionary:
	var seats: Dictionary = room.get("seats", {}) if room.get("seats", {}) is Dictionary else {}
	var v: Variant = seats.get(which_seat, {})
	return v as Dictionary if v is Dictionary else {}


# 旧版房间（host / guest 席位）
func is_legacy_room() -> bool:
	if AppSettings.LEGACY_SEATS.has(seat):
		return true
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		for k in (seats as Dictionary).keys():
			if AppSettings.LEGACY_SEATS.has(str(k)):
				return true
	return false


# 本房间全部席位 id（按席位号）：1v1 两个、2v2 四个；服务端多报的合法席位也包含
func get_seat_ids() -> Array[String]:
	if is_legacy_room():
		return AppSettings.seat_ids_for(mode, true)
	var ids := AppSettings.seat_ids_for(mode)
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		for k in AppSettings.SEAT_IDS:
			if (seats as Dictionary).has(k) and not ids.has(k):
				ids.append(k)
	return ids


# 大厅显示顺序：本方队伍在前，同队按席位号
func get_display_seat_ids() -> Array[String]:
	var mine := get_my_team()
	var out: Array[String] = []
	var rest: Array[String] = []
	for s in get_seat_ids():
		if get_seat_team(s) == mine:
			out.append(s)
		else:
			rest.append(s)
	out.append_array(rest)
	return out


func get_seat_team(which_seat: String) -> String:
	var t: String = str(get_seat_info(which_seat).get("team", ""))
	if t == "" and which_seat == seat and team != "":
		return team
	return t if t != "" else AppSettings.team_for_seat(which_seat, mode)


func get_seat_side(which_seat: String) -> String:
	var s: String = str(get_seat_info(which_seat).get("side", ""))
	if s == "" and which_seat == seat and side != "":
		return side
	return s if s != "" else AppSettings.side_for_seat(which_seat, mode)


func get_my_team() -> String:
	return team if team != "" else get_seat_team(seat)


func is_host_seat(which_seat: String) -> bool:
	var info := get_seat_info(which_seat)
	if info.has("is_host"):
		return AppSettings.to_bool(info["is_host"])
	return which_seat == "s0" or which_seat == "host"


# "you" | "teammate" | "rival"
func relation_of(which_seat: String) -> String:
	if which_seat == seat:
		return "you"
	return "teammate" if get_seat_team(which_seat) == get_my_team() else "rival"


# 席位号（1 起）：s0…s3 → 1…4，host / guest → 1 / 2
func seat_number(which_seat: String) -> int:
	var i := AppSettings.SEAT_IDS.find(which_seat)
	if i < 0:
		i = AppSettings.LEGACY_SEATS.find(which_seat)
	return i + 1 if i >= 0 else 0


func seat_label(which_seat: String) -> String:
	return Loc.t("room.seat.n", {"n": seat_number(which_seat)})


# 横幅里称呼其他席位，如"队友（玩家 3）"/"对手（玩家 2）"
func who_text(which_seat: String) -> String:
	var rel := relation_of(which_seat)
	var rel_key := "room.relation.teammate" if rel == "teammate" else "room.relation.rival"
	return Loc.t("room.who", {"relation": Loc.t(rel_key), "seat": seat_label(which_seat)})


func count_joined() -> int:
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(get_seat_info(s).get("joined", false), false):
			n += 1
	return n


func count_ready() -> int:
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(get_seat_info(s).get("ready", false), false):
			n += 1
	return n


func get_rematch_votes() -> Dictionary:
	var v: Variant = room.get("rematch", {})
	return v as Dictionary if v is Dictionary else {}


func count_rematch_votes() -> int:
	var votes := get_rematch_votes()
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(votes.get(s, false), false):
			n += 1
	return n


func is_my_ready() -> bool:
	return AppSettings.to_bool(get_seat_info(seat).get("ready", false), false)


func get_countdown_left() -> float:
	return _countdown_left


func is_online() -> bool:
	return socket.is_online()


func is_reconnecting() -> bool:
	return socket.is_reconnecting()


# 错误页是否提供"重新开房"
func can_recreate() -> bool:
	return error_code in RECREATE_CODES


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


# 本方结果："win" | "lose" | "draw"；无结果为 ""。v3 用 winner_team，旧版用 winner_seat。
func get_outcome() -> String:
	var r := get_result()
	if r.is_empty():
		return ""
	var wt: String = AppSettings.team_of_result(r.get("winner_team", ""))
	if wt != "":
		if wt == "draw":
			return "draw"
		return "win" if wt == get_my_team() else "lose"
	var ws: String = AppSettings.str_of(r.get("winner_seat", ""))
	if ws == "":
		return "draw"
	return "win" if ws == seat else "lose"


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
		var body: Variant = res.get("data", {})
		if code == "room_closed" and body is Dictionary:
			code = _closed_code(_close_reason(body as Dictionary))
		_fail_keep_ticket(code, str(res.get("message", "")))
		return
	_adopt(res.get("data", {}))
	# 凭证已存入 sessionStorage 之后再改地址，刷新时据此重连原席位而不是重复加入
	_reset_address()
	_open_socket()


func _on_resume_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return
	if not bool(res.get("ok", false)):
		var code: String = str(res.get("error", ""))
		# 房间已不可回：只删除本次使用的那张票据（另一标签页可能已换到新票据）；网络错误等保留，下次再试
		if code in ROOM_ENDED_CODES:
			AppSettings.clear_resume_ticket(bridge, "", _ticket_used)
		_fail_keep_ticket(code, str(res.get("message", "")))
		return
	var data: Dictionary = res.get("data", {})
	if str(data.get("ws_url", "")) == "" and ws_url != "":
		data = data.duplicate()
		data["ws_url"] = ws_url
	_adopt(data)
	_open_socket()


func _adopt(data: Dictionary) -> void:
	if str(data.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(data.get("mode", "")))
	room_id = str(data.get("room_id", ""))
	seat = str(data.get("seat", ""))
	session_token = str(data.get("session_token", ""))
	ws_url = str(data.get("ws_url", ""))
	side = str(data.get("side", ""))
	if side == "":
		side = AppSettings.side_for_seat(seat, mode)
	team = str(data.get("team", ""))
	if team == "":
		team = AppSettings.team_for_seat(seat, mode)
	viewer_side = side if side != "" else "player"
	AppSettings.save_credentials(bridge, {"room_id": room_id, "seat": seat, "session_token": session_token, "ws_url": ws_url})
	var ticket: String = str(data.get("resume_ticket", ""))
	if ticket != "":
		var now := _now_unix()
		var expires := AppSettings.resume_expiry_from_response(data, now)
		_ticket = ticket
		_ticket_ttl = maxf(1.0, expires - now)
		_ticket_refresh_left = TICKET_REFRESH_SECONDS
		var rec := {"room_id": room_id, "seat": seat, "resume_ticket": ticket, "ws_url": ws_url, "expires_at": expires}
		# 邀请路径只随房主席位的票据保存（同浏览器的其他席位刷新时不会显示房主的邀请面板）
		var inv: String = str(data.get("invite_path", ""))
		if inv == "":
			inv = invite_path
		if inv != "" and _seat_is_host_id(seat):
			rec["invite_path"] = inv
		AppSettings.save_resume_ticket(bridge, rec)


func _open_socket() -> void:
	if room_id == "" or session_token == "" or ws_url == "":
		_fail("bad_response", "missing room credentials")
		return
	socket.open(ws_url, room_id, session_token, protocol_version)


func _reset_address() -> void:
	if bridge != null and bridge.is_web():
		bridge.replace_path("/")


# ---------------------------------------------------------------- WS 回调

func _on_welcomed(p_seat: String, p_side: String, p_room: Dictionary, reconnected: bool) -> void:
	# 此时 room 仍是断线前的状态（room_updated 在 welcomed 之后发出）
	_resync_same_match = reconnected and sim != null and get_room_state() == "playing"
	_resyncing = reconnected and sim != null
	if str(p_room.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(p_room.get("mode", "")))
	elif str(socket.mode) != "":
		mode = AppSettings.normalize_mode(str(socket.mode))
	if p_seat != "":
		seat = p_seat
	if p_side != "":
		side = p_side
		viewer_side = p_side
	if str(socket.team) != "":
		team = str(socket.team)
	elif team == "":
		team = AppSettings.team_for_seat(seat, mode)
	_touch_ticket()
	if phase == PHASE_CONNECTING:
		_set_phase(PHASE_LOBBY)


func _on_room_updated(p_room: Dictionary) -> void:
	if p_room.is_empty():
		return
	room = p_room
	if str(room.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(room.get("mode", "")))
	var mine := get_seat_info(seat)
	if str(mine.get("team", "")) != "":
		team = str(mine.get("team", ""))
	var rs := get_room_state()
	_countdown_left = maxf(0.0, AppSettings.to_float(room.get("countdown_left", 0.0))) if rs == "countdown" else -1.0
	var room_pause_seat: String = str(room.get("pause_seat", ""))
	if AppSettings.to_bool(room.get("paused", false), false) and room_pause_seat != seat:
		_peer_grace = maxf(0.0, AppSettings.to_float(room.get("grace_left", 0.0)))
		_pause_seat = room_pause_seat
	elif not AppSettings.to_bool(room.get("paused", false), false):
		_peer_grace = -1.0
		_pause_seat = ""
	if _note_match_seq(room.get("match_seq", null)) and sim != null:
		_resync_same_match = false
		_begin_new_match()
	room_changed.emit(room)
	if rs == "closed":
		# 房间已结束：恢复票据与席位凭证都不再可用
		_clear_ticket()
		AppSettings.clear_credentials(bridge)
		if phase == PHASE_CONNECTING or phase == PHASE_LOBBY:
			_fail(_closed_code(_close_reason(room)), "room closed")
			return
	if rs == "finished":
		_synth_result_from_room()
	_refresh_banner()


# 换局判断：服务端 start / RoomState 带 match_seq（对局序号）时以它为准；没有时用快照 tick 回退
#（新一局 tick 从 0 起，同一局 tick 单调递增）。断线跨局时重连补发的 start 因此不会被当作同一局。
func _on_match_started(info: Dictionary) -> void:
	var seq_changed := _note_match_seq(info.get("match_seq", null))
	if _resync_same_match and not seq_changed:
		# 重连补发的 start：继续使用同一镜像，只等完整快照覆盖（若其实已换局，快照 tick 回退会再判出）
		_resync_same_match = false
		return
	_resync_same_match = false
	_begin_new_match()


func _begin_new_match() -> void:
	_new_match_pending = true
	_result_shown = false
	_synth_result = {}
	_card_by_seq.clear()
	_local_rejects.clear()
	_server_rejects.clear()


# 记录对局序号；与已知序号不同返回 true。字段缺失 / 类型不符时不处理
func _note_match_seq(v: Variant) -> bool:
	if not (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT):
		return false
	var n := AppSettings.to_int(v, -1)
	if n < 0:
		return false
	var changed := _match_seq >= 0 and n != _match_seq
	_match_seq = n
	return changed


func _on_snapshot(tick: int, state: Dictionary) -> void:
	if phase == PHASE_ERROR or phase == PHASE_ENDED:
		return
	_resync_same_match = false
	var resync := _resyncing
	_resyncing = false
	# 快照 tick 回退：已是新的一局（start 可能在断线时错过，或被当作重连补发）
	if sim != null and not _new_match_pending and _last_snapshot_tick >= 0 and tick < _last_snapshot_tick:
		_begin_new_match()
	_last_snapshot_tick = tick
	var started_new := _new_match_pending   # 新开的一局：此时房间状态可能仍是上一局的 finished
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
		var was_over := _sim_over()
		sim.load_snapshot(state)
		_discard_sim_events()
		# 断线期间对局已结束：结束事件在快照之前、已被丢弃 → 按快照补一条 battle_ended，HUD 出结算层
		if resync and not was_over and _sim_over():
			_synth_battle_ended(AppSettings.str_of(_sim_field("winner", "")), AppSettings.reason_of(_sim_field("end_reason", "")), AppSettings.team_of_result(_sim_field("winner_team", "")))
	# 已合成过结算而快照仍报告未结束（弃权局服务端快照 is_over 为 false）：保持镜像的结束标记
	if _result_shown and not _synth_result.is_empty() and not _sim_over():
		_apply_result_to_mirror(_synth_result)
	# 房间已 finished（如刷新进入、弃权结束）但快照仍未结束：按房间结果补结算
	if get_room_state() == "finished" and not started_new:
		_synth_result_from_room()
	_refresh_banner()


func _on_events(_tick: int, events: Array) -> void:
	if sim == null or phase != PHASE_BATTLE:
		return
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		if str(e.get("type", "")) == "battle_ended":
			if _result_shown:
				continue   # 已按房间结果 / 快照合成过
			_result_shown = true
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
# 本地作废的出牌（reason "timeout"）与断线期间未送达的出牌（"disconnected"）同样经此处反馈，不当作成功；
# 其迟到 ack 由 socket 吞掉，不会二次提示。
func _on_ack(seq: int, ok: bool, reason: String, intent: String) -> void:
	if intent == "rematch":
		if not ok:
			rematch_rejected.emit(reason)
		return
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
		_pause_seat = p_seat
		_refresh_banner()


func _on_peer_resumed() -> void:
	_peer_grace = -1.0
	_pause_seat = ""
	_refresh_banner()


func _on_fatal_error(code: String, message: String) -> void:
	if code == "room_closed":
		_fail(_closed_code(str(socket.fatal_reason)), message)
		return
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
	var c: String = code if code != "" else "http_error"
	if c in ROOM_ENDED_CODES:
		_clear_ticket()
	_fail_keep_ticket(c, message)


func _fail_keep_ticket(code: String, message: String) -> void:
	if phase == PHASE_ENDED or phase == PHASE_ERROR:
		return
	error_code = code if code != "" else "http_error"
	error_message = message
	socket.close()
	if error_code in DEAD_SEAT_CODES:
		AppSettings.clear_credentials(bridge)
	_set_phase(PHASE_ERROR)
	failed.emit(error_code, message)


# 在线期间把本地票据到期时间顺延为 now + ttl（只更新仍是本席位票据的记录；另一标签页已轮换则不动）
func _touch_ticket() -> void:
	_ticket_refresh_left = TICKET_REFRESH_SECONDS
	if _ticket == "":
		return
	var rec := AppSettings.peek_resume_ticket(bridge, room_id, seat)
	if rec.is_empty() or str(rec["resume_ticket"]) != _ticket:
		return
	rec["expires_at"] = _now_unix() + _ticket_ttl
	AppSettings.save_resume_ticket(bridge, rec)


# 删除恢复票据（只在存储中的记录属于本房间时删除）。
# seat_only：只删本席位持有的那张（主动离开时；同一浏览器另一席位的票据不动）。
# 房间已结束时不限定席位：该房间所有票据都已失效。
func _clear_ticket(seat_only: bool = false) -> void:
	if room_id != "":
		if seat_only:
			# 本席位：按 room + seat（+ 已知票据）匹配；票据未知时按 room + seat
			AppSettings.clear_resume_ticket(bridge, room_id, _ticket, seat if seat != "" else _ticket_seat)
		else:
			AppSettings.clear_resume_ticket(bridge, room_id)
	elif _ticket_used != "":
		AppSettings.clear_resume_ticket(bridge, "", _ticket_used)


func _shutdown() -> void:
	socket.close()
	AppSettings.clear_credentials(bridge)
	_events.clear()


func _now_unix() -> float:
	if clock_unix.is_valid():
		return float(clock_unix.call())
	return AppSettings.unix_now()


# room_closed 的 reason → 错误码：server_update / host_left 有专门文案，其余为 room_closed
static func _closed_code(reason: String) -> String:
	match reason:
		SERVER_UPDATE_REASON:
			return SERVER_UPDATE_CODE
		HOST_LEFT_REASON:
			return HOST_LEFT_CODE
	return "room_closed"


func _sim_over() -> bool:
	return sim != null and AppSettings.to_bool(_sim_field("is_over", false))


func _sim_field(field: String, default: Variant) -> Variant:
	if sim == null or not (field in sim):
		return default
	return sim.get(field)


# 房间 finished 而镜像 sim 尚未结束（弃权：宽限到期 / 有人离开时服务端不发 battle_ended）：按 room.result 合成
func _synth_result_from_room() -> void:
	if _result_shown or phase != PHASE_BATTLE or sim == null or _sim_over():
		return
	var r := get_result()
	if r.is_empty():
		return
	var wt: String = AppSettings.team_of_result(r.get("winner_team", ""))
	var winner: String = AppSettings.str_of(r.get("winner_side", ""))
	if is_two_vs_two() and wt != "":
		winner = wt
	elif winner == "":
		if wt == "draw":
			winner = "draw"
		elif wt != "":
			for s in get_seat_ids():
				if get_seat_team(s) == wt:
					winner = get_seat_side(s)
					break
		else:
			var ws: String = AppSettings.str_of(r.get("winner_seat", ""))
			winner = get_seat_side(ws) if ws != "" else "draw"
	_synth_battle_ended(winner, AppSettings.reason_of(r.get("reason", "")), wt)


# 合成一条 battle_ended 交给画面 / HUD，并把结果写进镜像（之后重新绑定时 HUD.setup 也会显示结算层）
func _synth_battle_ended(winner: String, reason: String, winner_team: String) -> void:
	if _result_shown or sim == null:
		return
	_result_shown = true
	_synth_result = {"winner": winner, "end_reason": reason, "winner_team": winner_team}
	_apply_result_to_mirror(_synth_result)
	var ev := {"type": "battle_ended", "winner": winner, "reason": reason, "winner_team": winner_team,
		"time": AppSettings.to_float(_sim_field("elapsed", 0.0)), "tick": AppSettings.to_int(_sim_field("tick", 0)), "synthetic": true}
	_events.append(ev)


func _apply_result_to_mirror(r: Dictionary) -> void:
	if sim == null:
		return
	for pair in [["is_over", true], ["winner", r.get("winner", "")], ["end_reason", r.get("end_reason", "")], ["winner_team", r.get("winner_team", "")]]:
		if str(pair[0]) in sim:
			sim.set(str(pair[0]), pair[1])


# 席位 id 是否为房主席位（s0 / 旧版 host）；房间状态里有 is_host 时以之为准
func _seat_is_host_id(which_seat: String) -> bool:
	if which_seat == "":
		return false
	var info := get_seat_info(which_seat)
	if info.has("is_host"):
		return AppSettings.to_bool(info["is_host"])
	return which_seat == "s0" or which_seat == "host"


static func _close_reason(r: Dictionary) -> String:
	for k in ["close_reason", "closed_reason", "reason"]:
		var v: String = AppSettings.reason_of(r.get(k, ""))
		if v != "":
			return v
	return ""


func _make_sim():
	if sim_factory.is_valid():
		return sim_factory.call()
	if _config == null:
		_config = BattleConfig.load_default()
	var match_info := build_match_info()
	if match_info.is_empty() or not _sim_accepts_match():
		return BattleSim.new(_config, 1)
	return BattleSim.new(_config, 1, {}, match_info)


# 镜像构造用的 match（战斗契约第 1 节）：1v1 返回 {}（默认构造与 v3 兼容）；
# 2v2 按席位给出 side / team / roster（roster 取 RoomState 席位的 roster，否则 config.room_rosters / teams；快照随后覆盖单位）。
func build_match_info() -> Dictionary:
	if not is_two_vs_two():
		return {}
	if _config == null:
		_config = BattleConfig.load_default()
	var rosters: Dictionary = _config.section("room_rosters")
	var teams_cfg: Dictionary = _config.section("teams")
	var seats_out: Array = []
	for s in get_seat_ids():
		var s_side := get_seat_side(s)
		var s_team := get_seat_team(s)
		var roster: Variant = get_seat_info(s).get("roster", null)
		if not roster is Array:
			roster = rosters.get(s_side, rosters.get(s_team, null))
		if not roster is Array:
			roster = teams_cfg.get(s_side, teams_cfg.get("player" if s_team == "A" else "opponent", []))
		seats_out.append({"side": s_side, "team": s_team, "roster": (roster as Array).duplicate()})
	return {"mode": mode, "seats": seats_out}


# 战斗核心是否已支持第 4 个构造参数 match（并行开发期间可能尚未合入）
static func _sim_accepts_match() -> bool:
	var script: Script = BattleSim
	for m in script.get_script_method_list():
		if str(m.get("name", "")) == "_init":
			var args: Variant = m.get("args", [])
			return args is Array and (args as Array).size() >= 4
	return false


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


# 返回 [词条 key, 占位参数]；key 为 "" 表示无横幅。参数 who_seat 在 get_banner 时按当前语言换成称呼。
func _compute_banner() -> Array:
	if phase != PHASE_BATTLE:
		return ["", {}]
	if not socket.is_online():
		return ["banner.reconnecting", {}]
	if socket.awaiting_snapshot:
		return ["banner.syncing", {}]
	var team_mode := is_two_vs_two()
	var rs := get_room_state()
	if _peer_grace >= 0.0:
		if team_mode:
			if _pause_seat != "":
				return ["banner.player_disconnected_grace", {"who_seat": _pause_seat, "seconds": ceili(_peer_grace)}]
			return ["banner.someone_disconnected_grace", {"seconds": ceili(_peer_grace)}]
		return ["banner.opponent_disconnected_grace", {"seconds": ceili(_peer_grace)}]
	var others: Array[String] = []
	for s in get_seat_ids():
		if s != seat:
			others.append(s)
	match rs:
		"playing":
			for s in others:
				if not AppSettings.to_bool(get_seat_info(s).get("connected", true), true):
					if team_mode:
						return ["banner.player_disconnected", {"who_seat": s}]
					return ["banner.opponent_disconnected", {}]
			if is_draining():
				return ["banner.server_update_soon", {}]
		"countdown":
			return ["banner.rematch_in", {"seconds": maxi(1, ceili(_countdown_left))}]
		"closed":
			return ["banner.room_closed", {}]
		"finished":
			for s in others:
				if not AppSettings.to_bool(get_seat_info(s).get("joined", true), true):
					return ["banner.player_left" if team_mode else "banner.rival_left", {}]
			if is_draining():
				return ["banner.server_update_soon", {}]
			var votes := get_rematch_votes()
			var mine := AppSettings.to_bool(votes.get(seat, false), false)
			var total := get_seat_ids().size()
			var count := count_rematch_votes()
			if team_mode:
				if mine and count < total:
					return ["banner.waiting_rematch_all", {"votes": count, "total": total}]
				if not mine and count > 0:
					return ["banner.others_want_rematch", {"votes": count, "total": total}]
			else:
				var theirs := count - (1 if mine else 0) > 0
				if mine and not theirs:
					return ["banner.waiting_rematch", {}]
				if theirs and not mine:
					return ["banner.rival_wants_rematch", {}]
	return ["", {}]
