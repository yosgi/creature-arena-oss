extends RefCounted

# 好友房间会话（协议 v5，见 docs/v6_contract.md 第 7 节与 docs/progression_2v2_contract.md 第 3 节）：
# 创建（选 1v1 / 2v2 / 合作随机挑战）/ 加入 / 刷新重连 / 恢复票据回席 → 大厅（全部席位、准备、倒计时）→ 远程战斗 → 结果（全员重赛投票 / 离开）。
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
# 双人冒险（mode "coop_pve"，两人各自进行 1v1，胜负分歧时一人补赛、一人观战；详见 docs/coop_duel_adventure.md）：
# - 建房带难度 difficulty（easy / normal / hard）与本机队伍（进度服务当前队伍）；加入带本机队伍（join_team，由 app_main 设置）。
#   没有资格检查：两人都可从新档参加；ready 只带 ready。
# - 房主可在开战前改难度：change_difficulty → WS set_difficulty（成功后服务端把两人 ready 清零，新难度随 RoomState 到达；
#   被拒 not_host / invalid_difficulty / invalid_state 或未送达 → difficulty_change_rejected(reason)）。
# - 席位：真人 s0→a1、s1→a2（A 队）；RoomState 中 bot: true 的伪席位为服务端 AI（B 队 b1 / b2），
#   get_seat_ids() 只含真人席位（计数 / 重赛 / 断线横幅），get_display_seat_ids() 另附 AI 席位供大厅显示。
#   两人入房后在 60 秒 planning 阶段公开两名 AI 的阵容；双方分别编队并准备。补赛 start 会递增 match_seq。
# - 结算：start 中本席位的 claim_token 只交给进度服务暂存（remember_coop_claim {room_id, battle_id, seat, difficulty, claim_token}）
#   与内存，不进 sessionStorage / URL / 日志 / 恢复票据；收到 coop_result → CoopClaims：
#   progress.settle_coop(result + claim_token)（是否发奖只由进度服务决定，幂等键 coop:<battle_id>）→ 写入成功后才展示
#  "孵蛋进度 x/3" / 获得的蛋 → POST /api/coop/ack → 进度服务删除暂存凭据；写入失败 → 可重试（不 ack）。
#   1v1 / 2v2 PvP 不处理 coop_result，不调用 settle_coop。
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
const CoopLane := preload("res://scripts/battle/coop_lane.gd")

# 合作本地对局（docs/coop_local_lanes.md）
const LANE_CAP := "coop_local_v1"
const LANE_PROGRESS_INTERVAL := 0.2   # 进度上报间隔（秒）
const LANE_OVER_RESEND := 1.0         # 本线结束后补发 over 的间隔（秒）
const LANE_HASH_EVERY := 30           # 每多少 tick 计算一次状态指纹
const LANE_MAX_STEPS := 8             # 单帧最多补推的 tick；积压留到后续帧追（服务端按进度等待，追赶是安全的）
const LANE_MAX_BACKLOG := 5.0         # 积压上限（秒）：超过时服务端早已改回权威模式，不必再追

signal phase_changed(phase: String)
signal room_changed(room: Dictionary)
signal sim_changed()
signal banner_changed(text: String)
signal failed(code: String, message: String)
signal ended()
# 重赛投票未成功（ack 被拒或未连接）：battle_screen 据此让 HUD 的"再来一局"按钮恢复可按
signal rematch_rejected(reason: String)
signal team_ping_received(seat: String, kind: String)
signal reconnect_summary(info: Dictionary)
# 合作奖励领取状态变化（coop_claims.state）：battle_screen 刷新奖励面板
signal coop_reward_changed()
# 决胜战支援请求被服务端拒绝（reason 同 BattleSim.can_support 或 not_supporting / disconnected）
signal support_rejected(reason: String)
# 房主改难度（set_difficulty）被拒或未送达：room_screen 在大厅提示
signal difficulty_change_rejected(reason: String)
signal team_change_rejected(reason: String)
# 合作"继续"的 select_opponent 被拒或未送达：room_screen 恢复"继续"并提示
signal opponent_select_rejected(reason: String)

# 合作大厅提示（服务端非致命错误，如 encounter_unavailable：没能抽到合格的随机对手，双方已回到未准备）。
# 进入倒计时 / 开战时清除。界面用 Loc 的 error.<code> 显示，不显示原始码。
var coop_notice := ""
# 合作"继续"（select_opponent / rematch）待确认的 seq；确认前"继续"按钮保持禁用，避免连点重复发送
var _continue_seq := -1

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
const RECREATE_CODES: Array[String] = ["room_not_found", "ticket_invalid", "room_closed", "host_left", "invalid_difficulty", "invalid_team"]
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

var api            # room_api.gd 或测试替身：create_room / join_room / resume_room / leave_room（合作另用 coop_result / coop_ack）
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
# 合作随机挑战
var progress = null          # 进度服务（app_main 注入）：settle_coop / 暂存领取凭据 / get_team / family_display_name
var difficulty := ""         # 合作难度（建房选择，或 create / join 响应、RoomState、start 的 difficulty）
var encounter: Dictionary = {}   # 本场遭遇 {template_id, npc_name_key, terrain}；开战前为 {}（RoomState.encounter 为 null）
var difficulty_pending := ""  # 房主已发出、尚未确认的改难度（界面高亮用；ack / RoomState 到达后清除）
var local_team: Array = []   # 本机队伍（建房 / 加入时提交）
var _team_pending: Array = []
var join_team: Array = []    # 加入时提交的本机队伍（app_main 设置；为空则不带）
var coop_claims = null       # CoopClaims：本会话的合作结算领取
var _claim_token := ""       # 本局本席位的 claim_token（只在内存与进度服务暂存中）

var _events: Array = []
var _ticket_used := ""         # 本次 start_resume_ticket 使用的票据（失败时只删这一张）
var _ticket_seat := ""         # 该票据记录的席位
var _ticket := ""              # 本席位当前持有的恢复票据（最近一次 HTTP 签发）
var _ticket_ttl := AppSettings.RESUME_DEFAULT_TTL
var _ticket_refresh_left := 0.0
var _result_shown := false     # 本局结算（battle_ended）已交给画面 / HUD：服务端事件或本地合成，二者只取其一
var _resyncing := false        # 重连后尚未收到第一份快照
var _show_reconnect_summary := false
var _synth_result: Dictionary = {}   # 本局本地合成的结算 {winner, end_reason, winner_team}
var _match_seq := -1           # 服务端对局序号（start / RoomState 的 match_seq；服务端未提供时为 -1）
var _last_snapshot_tick := -1  # 最近一份快照的 tick（换局回退判断）
var _new_match_pending := false
var _resync_same_match := false   # 对战中断线重连：服务端会补发 start + snapshot，属于同一局
var _peer_grace := -1.0        # 其他席位断线宽限剩余秒，<0 表示无
var _pause_seat := ""          # 断线暂停的席位
var _countdown_left := -1.0
var _planning_left := -1.0
var _coop_spectating := false
# 合作本地对局：本人对局在本机推进（像单人一样流畅），服务端按进度重放校验；被改回服务端模式后按快照镜像显示
var _lane_local := false
var _lane_acc := 0.0
var _lane_progress_left := 0.0
var _lane_hash_tick := -1        # 待上报的指纹（下一条进度带上）
var _lane_hash := ""
var _lane_over_sent := false
var lane_fallback_reason := ""   # 最近一次被改回服务端模式的原因（诊断 / 测试）
var _pending_supports: Dictionary = {}   # tick -> Array[{kind, unit_id}]：队友支援，本线到达该 tick 时生效
var _support_seqs: Dictionary = {}       # 支援请求 seq（ack 被拒时提示）
var _intro_left := 0.0           # 合作开场 VS 剩余秒（start.intro_left；服务端在此期间不推进本场；暂停 / 断线时不走）
var _banner_key := ""         # 横幅词条 key（"" 表示无横幅）；文案按当前语言在 get_banner() 生成
var _banner_params: Dictionary = {}
var _card_by_seq: Dictionary = {}
var _local_rejects: Dictionary = {}    # card_id -> socket 时钟：本地已合成 card_rejected
var _server_rejects: Dictionary = {}   # card_id -> socket 时钟：服务端已发来本方 card_rejected
var _config = null
var config_mismatch: bool = false   # 最近一次 start 的 config_hash 与本地战斗配置指纹不同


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
	if socket.has_signal("lane_mode_changed"):
		socket.lane_mode_changed.connect(_on_lane_mode_changed)
	if socket.has_signal("lane_support_received"):
		socket.lane_support_received.connect(_on_lane_support)
	if "caps" in socket:
		socket.caps = [LANE_CAP]
	socket.events_received.connect(_on_events)
	socket.ack_received.connect(_on_ack)
	socket.peer_paused.connect(_on_peer_paused)
	socket.peer_resumed.connect(_on_peer_resumed)
	if socket.has_signal("team_ping_received"):
		socket.team_ping_received.connect(_on_team_ping)
	socket.fatal_error.connect(_on_fatal_error)
	socket.connection_lost.connect(_on_connection_lost)
	socket.state_changed.connect(_on_socket_state)
	if socket.has_signal("coop_result_received"):
		socket.coop_result_received.connect(_on_coop_result)
	if socket.has_signal("server_error"):
		socket.server_error.connect(_on_server_error)
	coop_claims = CoopClaims.new(api, null)
	# 用方法 Callable（不持有强引用），避免 会话 → coop_claims → lambda → 会话 的循环引用
	coop_claims.changed.connect(_on_coop_claims_changed)


# ---------------------------------------------------------------- 入口

# 房主建房：p_mode 为 "1v1"（2 席位）或 "2v2"（4 席位）
func start_create(p_mode: String = AppSettings.MODE_1V1) -> void:
	mode = AppSettings.normalize_mode(p_mode)
	local_team = AppSettings.normalize_coop_team(join_team)
	_set_busy("room.busy.creating")
	if local_team.is_empty():
		api.create_room(mode, _on_create_done)
	else:
		api.create_room(mode, _on_create_done, {"team": local_team.duplicate()})


# 房主建合作房：p_difficulty 为 easy / normal / hard，team 为本机编队（3 个 family_id）。
# 难度不合法时仍按原值发出（服务端回 invalid_difficulty，错误页说明），不在本地猜测替换。
func start_create_coop(p_difficulty: String, team_ids: Array) -> void:
	mode = AppSettings.MODE_COOP
	difficulty = AppSettings.difficulty_of(p_difficulty)
	encounter = {}
	local_team = AppSettings.normalize_coop_team(team_ids)
	_set_busy("room.busy.creating")
	api.create_room(mode, _on_create_done, {"difficulty": p_difficulty, "team": local_team.duplicate()})


func start_join(invite_token: String) -> void:
	_set_busy("room.busy.joining")
	var t := AppSettings.normalize_coop_team(join_team)
	if t.is_empty():
		api.join_room(invite_token, _on_join_done)
	else:
		local_team = t
		api.join_room(invite_token, _on_join_done, t.duplicate())


# 用 sessionStorage 中的席位凭证重回原席位（同一标签页刷新后）：直接 WS hello，不走 HTTP
func start_reconnect(creds: Dictionary) -> void:
	_show_reconnect_summary = true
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
	_show_reconnect_summary = true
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
	if _planning_left > 0.0:
		_planning_left = maxf(0.0, _planning_left - delta)
	if _peer_grace > 0.0:
		_peer_grace = maxf(0.0, _peer_grace - delta)
	if _intro_left > 0.0 and _peer_grace < 0.0 and socket.is_online():
		_intro_left = maxf(0.0, _intro_left - delta)
	if _lane_local:
		_update_local_lane(delta)
	_refresh_banner()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func play_card(card_id: String, target: Dictionary) -> void:
	if phase != PHASE_BATTLE:
		return
	if is_coop() and _coop_spectating:
		_push_reject(card_id, "spectating")
		return
	if _lane_local:
		_play_local_card(card_id, target)
		return
	var seq: int = socket.send_play_card(card_id, target)
	if seq < 0:
		_push_reject(card_id, "disconnected")
		return
	_card_by_seq[seq] = card_id


func rematch() -> void:
	var seq: int = socket.send_rematch()
	if seq < 0:
		rematch_rejected.emit("disconnected")
		return
	if is_coop():
		_continue_seq = seq


func select_opponent(template_id: String) -> bool:
	if not is_coop():
		return false
	var seq: int = socket.send_select_opponent(template_id)
	if seq <= 0:
		opponent_select_rejected.emit("disconnected")
		return false
	_continue_seq = seq
	return true


# 合作"继续"已发出、服务端尚未确认（断线丢弃的待确认意图不算）
func is_continue_pending() -> bool:
	return _continue_seq > 0 and socket.pending_seqs().has(_continue_seq)


func send_team_ping(kind: String) -> bool:
	return phase == PHASE_BATTLE and socket.send_team_ping(kind) > 0


# 准备 / 取消准备（协议 v5 合作也只带 ready，无资格字段）。未送达返回 false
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


func is_coop() -> bool:
	return mode == AppSettings.MODE_COOP


# 2v2 PvP 与合作挑战（四 side 队伍制）
func is_team_mode() -> bool:
	return AppSettings.is_team_mode(mode)


func is_draining() -> bool:
	return AppSettings.to_bool(room.get("draining", false), false)


func is_waiting_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in WAITING_STATES


func is_full_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in FULL_STATES or (is_coop() and (rs if rs != "" else get_room_state()) == "planning")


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


# 本房间全部真人席位 id（按席位号）：1v1 两个、2v2 四个、合作两个；服务端多报的合法席位也包含（AI 伪席位除外）
func get_seat_ids() -> Array[String]:
	if is_legacy_room():
		return AppSettings.seat_ids_for(mode, true)
	var ids: Array[String] = []
	for k in AppSettings.seat_ids_for(mode):
		if not is_bot_seat(k):
			ids.append(k)
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		for k in AppSettings.SEAT_IDS:
			if (seats as Dictionary).has(k) and not ids.has(k) and not is_bot_seat(k):
				ids.append(k)
	return ids


# 合作挑战的 AI 伪席位（RoomState 中 bot: true，按 key 排序）；服务端尚未下发时用 b1 / b2 占位显示
func get_bot_seat_ids() -> Array[String]:
	var out: Array[String] = []
	if not is_coop():
		return out
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		var keys: Array = (seats as Dictionary).keys()
		keys.sort()
		for k in keys:
			if is_bot_seat(str(k)):
				out.append(str(k))
	if out.is_empty():
		out.append("b1")
		out.append("b2")
	return out


func is_bot_seat(which_seat: String) -> bool:
	var info := get_seat_info(which_seat)
	if info.has("bot"):
		return AppSettings.to_bool(info["bot"])
	return is_coop() and (which_seat == "b1" or which_seat == "b2")


# 大厅显示顺序：本方队伍在前，同队按席位号；合作挑战最后附两个 AI 席位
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
	out.append_array(get_bot_seat_ids())
	return out


func get_seat_team(which_seat: String) -> String:
	var t: String = AppSettings.team_letter(get_seat_info(which_seat).get("team", ""))
	if t == "" and which_seat == seat and team != "":
		return team
	if t == "" and is_bot_seat(which_seat):
		return "B"
	return t if t != "" else AppSettings.team_for_seat(which_seat, mode)


func get_seat_side(which_seat: String) -> String:
	var s: String = AppSettings.str_of(get_seat_info(which_seat).get("side", ""))
	if s == "" and which_seat == seat and side != "":
		return side
	if s == "" and is_bot_seat(which_seat):
		var bots := get_bot_seat_ids()
		return "b2" if bots.find(which_seat) == 1 else "b1"
	return s if s != "" else AppSettings.side_for_seat(which_seat, mode)


func get_my_team() -> String:
	return team if team != "" else get_seat_team(seat)


func is_host_seat(which_seat: String) -> bool:
	var info := get_seat_info(which_seat)
	if info.has("is_host"):
		return AppSettings.to_bool(info["is_host"])
	return which_seat == "s0" or which_seat == "host"


# "you" | "teammate" | "rival" | "ai"（合作挑战的 AI 席位）
func relation_of(which_seat: String) -> String:
	if which_seat == seat:
		return "you"
	if is_bot_seat(which_seat):
		return "ai"
	return "teammate" if get_seat_team(which_seat) == get_my_team() else "rival"


# 席位号（1 起）：s0…s3 → 1…4，host / guest → 1 / 2
func seat_number(which_seat: String) -> int:
	var i := AppSettings.SEAT_IDS.find(which_seat)
	if i < 0:
		i = AppSettings.LEGACY_SEATS.find(which_seat)
	return i + 1 if i >= 0 else 0


func seat_label(which_seat: String) -> String:
	if is_bot_seat(which_seat):
		return Loc.t("room.coop.ai_n", {"n": get_bot_seat_ids().find(which_seat) + 1})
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


func get_next_opponents() -> Array:
	var v: Variant = room.get("next_opponents", [])
	return v as Array if v is Array else []


func get_selected_next_opponent() -> String:
	return str(room.get("selected_next_opponent", ""))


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


func get_planning_left() -> float:
	return _planning_left


func is_online() -> bool:
	return socket.is_online()


func is_reconnecting() -> bool:
	return socket.is_reconnecting()


# 合作：本席位宝可梦已全部倒下而对局未结束（队友仍在作战）
func is_spectating() -> bool:
	if is_coop() and _coop_spectating:
		return true
	if not is_coop() or sim == null or _sim_over() or not sim.has_method("side_has_alive"):
		return false
	return not bool(sim.side_has_alive(viewer_side))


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
	side = AppSettings.str_of(data.get("side", ""))
	if side == "":
		side = AppSettings.side_for_seat(seat, mode)
	# 合作建房 / 加入请求里的 team 是 family 列表；响应里的 team 只接受队伍字母
	team = AppSettings.team_letter(data.get("team", ""))
	if team == "":
		team = AppSettings.team_for_seat(seat, mode)
	var diff: String = AppSettings.difficulty_of(data.get("difficulty", ""))
	if diff != "":
		difficulty = diff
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
	_show_reconnect_summary = _show_reconnect_summary or (reconnected and str(p_room.get("state", "")) == "playing")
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
	# 合作：断线期间对局已结束时，服务端在重连后补发本席位的 coop_result（附 claim_token），由 _on_coop_result 处理；
	# 离开房间后仍未领取的，下次启动由 app_main 补领。


func _on_room_updated(p_room: Dictionary) -> void:
	if p_room.is_empty():
		return
	room = p_room
	if str(room.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(room.get("mode", "")))
	var mine := get_seat_info(seat)
	if AppSettings.team_letter(mine.get("team", "")) != "":
		team = AppSettings.team_letter(mine.get("team", ""))
	if is_coop():
		_note_coop_fields(room)
	var rs := get_room_state()
	if rs != "playing" and rs != "countdown":
		_show_reconnect_summary = false
	if coop_notice != "" and (rs == "countdown" or rs == "playing"):
		coop_notice = ""
	_countdown_left = maxf(0.0, AppSettings.to_float(room.get("countdown_left", 0.0))) if rs == "countdown" else -1.0
	_planning_left = maxf(0.0, AppSettings.to_float(room.get("planning_left", 0.0))) if rs == "planning" else -1.0
	_coop_spectating = is_coop() and int(room.get("coop_round", 0)) == 2 and str(room.get("coop_survivor", "")) != seat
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
	# 合作：赛后选好下一名对手，房间回到开战前（准备 / 等人）→ 会话回到大厅阶段。
	# 否则 phase 停在 battle：改队伍 / 改难度在本地被拦下，下一局开战时 app 也不会切回战斗屏。
	# 也包括 ready / countdown：断线期间错过了 planning 广播、重连时房间已在倒计时
	if is_coop() and phase == PHASE_BATTLE and (rs == "planning" or rs == "ready" or rs == "countdown" or is_waiting_state(rs) or rs in FULL_STATES):
		_set_phase(PHASE_LOBBY)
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
	_check_config_hash(info.get("config_hash", null))
	if is_coop() and str(info.get("battle_mode", "")) == "1v1":
		viewer_side = str(info.get("battle_side", "player"))
		_coop_spectating = AppSettings.to_bool(info.get("spectating", false), false)
	var seq_changed := _note_match_seq(info.get("match_seq", null))
	# 重连补发的 start：继续使用同一镜像，只等完整快照覆盖（若其实已换局，快照 tick 回退会再判出）
	var resync := _resync_same_match and not seq_changed
	_resync_same_match = false
	if not resync:
		_begin_new_match()
	if is_coop():
		_note_coop_fields(info)
		_take_claim_token(info)
		var intro: Variant = info.get("intro_left", 0.0)
		_intro_left = clampf(float(intro), 0.0, 10.0) if (intro is float or intro is int) else 0.0
	else:
		_intro_left = 0.0
	_lane_local = false
	if is_coop() and info.has("lane") and not resync:
		_start_local_lane(info.get("lane", null))


# start 的 config_hash（服务端战斗内容指纹，含招式库）与本地配置指纹不同：本地镜像的招式 / 数值与服务端不一致
#（多为网页缓存了旧版本）。记 config_mismatch 并警告一次；对局照常进行（权威结果在服务端）。旧服务端不带该字段时不判定。
func _check_config_hash(v: Variant) -> void:
	if not v is String or str(v) == "":
		return
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	if not _config.has_method("fingerprint"):
		return
	var local: String = str(_config.fingerprint())
	var mismatch: bool = local != str(v)
	if mismatch and not config_mismatch:
		push_warning("RemoteSession: battle config differs from server (local %s, server %s); reload to update" % [local, str(v)])
	config_mismatch = mismatch


# 合作：start 中本席位的 claim_token 交给进度服务暂存（领取成功后由进度服务删除）；同一凭据只暂存一次。
# 暂存记录只有 {room_id, battle_id, seat, difficulty, claim_token}（docs/v6_contract.md 第 5 节）。
# 凭据不写日志 / sessionStorage / URL / 恢复票据记录。
func _take_claim_token(info: Dictionary) -> void:
	var token := AppSettings.claim_token_of(info.get("claim_token", ""))
	if token == "" or token == _claim_token:
		return
	_claim_token = token
	var d := AppSettings.difficulty_of(info.get("difficulty", ""))
	if d != "":
		difficulty = d
	var rec := {"room_id": room_id, "battle_id": AppSettings.str_of(info.get("battle_id", "")), "seat": seat,
		"difficulty": difficulty, "claim_token": token}
	CoopClaims.stash_claim(progress, rec)


# 合作：RoomState / start 中的难度与遭遇。encounter 键存在时以它为准（null = 开战前 / 尚未抽取 → 清空）；
# 键缺失时保留已知值（如服务端只在 start 中下发）。字段按类型安全读取，畸形值不显示原样字符串。
func _note_coop_fields(src: Dictionary) -> void:
	var d := AppSettings.difficulty_of(src.get("difficulty", ""))
	if d != "":
		difficulty = d
		if difficulty_pending == d:
			difficulty_pending = ""
	if src.has("encounter"):
		encounter = CoopClaims.sanitize_encounter(src.get("encounter", null))


# 服务端 coop_result（附本席位 claim_token，重连补发时 start 可能已错过）：只在合作房间处理；
# 只处理本房间、本席位的结果。领取流程见 CoopClaims。
func _on_coop_result(result: Dictionary, token: String = "") -> void:
	if not is_coop():
		return
	var rid: String = AppSettings.str_of(result.get("room_id", ""))
	if rid != "" and room_id != "" and rid != room_id:
		return
	var rseat: String = AppSettings.str_of(result.get("seat", ""))
	if rseat != "" and seat != "" and rseat != seat:
		return
	if AppSettings.claim_token_of(token) != "" and token != _claim_token:
		_take_claim_token({"claim_token": token, "difficulty": result.get("difficulty", ""), "battle_id": result.get("battle_id", "")})
	coop_claims.api = api
	coop_claims.progress = progress
	coop_claims.handle_result(result, _claim_token)


func _on_server_error(code: String, _message: String = "") -> void:
	if is_coop() and AppSettings.reason_of(code) == "encounter_unavailable":
		coop_notice = "encounter_unavailable"
		room_changed.emit(room)


# 房主改难度（服务端 set_difficulty；仅开战前，含倒计时）。与当前难度相同时不发消息。未送达返回 false
func change_difficulty(new_difficulty: String) -> bool:
	var d := AppSettings.difficulty_of(new_difficulty)
	if not is_coop() or not is_host_seat(seat) or d == "":
		return false
	if d == difficulty and difficulty_pending == "":
		return true
	if not socket.has_method("send_set_difficulty") or socket.send_set_difficulty(d) < 0:
		difficulty_change_rejected.emit("disconnected")
		return false
	difficulty_pending = d
	room_changed.emit(room)
	return true


func change_team(team_ids: Array) -> bool:
	var checked := AppSettings.normalize_coop_team(team_ids)
	if checked.is_empty() or phase != PHASE_LOBBY or not socket.has_method("send_set_team"):
		return false
	if socket.send_set_team(checked) < 0:
		return false
	_team_pending = checked.duplicate()
	return true


# 房主、开战前（等待 / 已就位 / 准备 / 倒计时）与一局结束后（finished，换难度会重抽候选对手）才能改难度
func can_change_difficulty() -> bool:
	if not is_coop() or not is_host_seat(seat):
		return false
	var rs := get_room_state()
	if rs == "finished":
		# 队友已离开：房间无法再开下一场，改难度没有意义
		for s in get_seat_ids():
			if not AppSettings.to_bool(get_seat_info(s).get("joined", true), true):
				return false
		return (phase == PHASE_BATTLE or phase == PHASE_LOBBY) and not is_draining()
	return phase == PHASE_LOBBY and (is_waiting_state(rs) or is_full_state(rs) or rs == "ready" or rs == "countdown")


func _on_coop_claims_changed() -> void:
	coop_reward_changed.emit()


# 合作奖励写入失败后的重试（battle_screen 的"重试"按钮）
func retry_coop_reward() -> void:
	coop_claims.progress = progress
	coop_claims.retry()


# 合作奖励文案（按当前语言；写入成功后为"孵蛋进度 x/3…"或获得的蛋）。battle_screen 可直接显示
func get_coop_reward_text() -> String:
	return CoopClaims.state_text(coop_claims)


# ---------------------------------------------------------------- 合作：本地对局（docs/coop_local_lanes.md）

func is_lane_local() -> bool:
	return _lane_local


# start.lane：用服务端给出的种子与参数在本机建同一局。参数不合法或本地战斗配置与服务端不同（网页缓存了旧版本）
# → 回 decline，服务端立即改回权威快照模式，本局照旧按快照显示。
func _start_local_lane(wire: Variant) -> void:
	var spec := CoopLane.from_wire(wire)
	if spec.is_empty() or config_mismatch or _coop_spectating:
		socket.send_lane_progress({"tick": 0, "decline": true, "match_seq": maxi(0, _match_seq)})
		return
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	sim = CoopLane.build(_config, spec)
	_lane_local = true
	_lane_acc = 0.0
	_lane_progress_left = 0.0
	_lane_over_sent = false
	lane_fallback_reason = ""
	_pending_supports.clear()
	_new_match_pending = false
	_last_snapshot_tick = 0
	socket.awaiting_snapshot = false
	_events.clear()
	_collect_lane_events()
	_lane_hash_tick = 0
	_lane_hash = sim.state_hash()
	_send_lane_progress()
	if phase != PHASE_BATTLE:
		_set_phase(PHASE_BATTLE)
	else:
		sim_changed.emit()


# 开场 VS、任一席位断线暂停、本机离线时不推进（服务端此时同样不推进本线）
func _update_local_lane(delta: float) -> void:
	if sim == null or phase != PHASE_BATTLE:
		return
	var frozen: bool = _intro_left > 0.0 or _peer_grace >= 0.0 or not socket.is_online()
	if not frozen and not bool(sim.is_over):
		_lane_acc += delta
		var steps := 0
		_lane_acc = minf(_lane_acc, LANE_MAX_BACKLOG)
		while _lane_acc >= sim.tick_delta and steps < LANE_MAX_STEPS and not bool(sim.is_over):
			sim.step()
			_lane_acc -= sim.tick_delta
			steps += 1
			if int(sim.tick) % LANE_HASH_EVERY == 0 or bool(sim.is_over):
				_lane_hash_tick = int(sim.tick)
				_lane_hash = sim.state_hash()
			# 与服务端同序：到达 tick 先算指纹，再生效队友支援，再生效本人出牌（出牌发生在帧内推进之后）
			if _pending_supports.has(int(sim.tick)):
				for item in _pending_supports[int(sim.tick)]:
					sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
				_pending_supports.erase(int(sim.tick))
		_collect_lane_events()
	_lane_progress_left -= delta
	if _lane_progress_left <= 0.0 or (bool(sim.is_over) and not _lane_over_sent):
		_send_lane_progress()


func _send_lane_progress() -> void:
	var msg := {"tick": int(sim.tick), "match_seq": maxi(0, _match_seq)}
	if _lane_hash_tick >= 0:
		msg["hash_tick"] = _lane_hash_tick
		msg["hash"] = _lane_hash
	if bool(sim.is_over):
		msg["over"] = true
	if socket.send_lane_progress(msg):
		# 结束后每秒补发一次 over（单条可能被限流丢弃）；带 match_seq，晚到也不会落到下一场
		_lane_progress_left = LANE_OVER_RESEND if bool(sim.is_over) else LANE_PROGRESS_INTERVAL
		_lane_hash_tick = -1
		if bool(sim.is_over):
			_lane_over_sent = true


# 与单人相同：本机校验并立即生效（失败时核心自己发 card_rejected），再把输入与生效 tick 发给服务端重放。
# 离线时不出牌：服务端收不到这次输入，两边会分叉。
func _play_local_card(card_id: String, target: Dictionary) -> void:
	if not socket.is_online():
		_push_reject(card_id, "disconnected")
		return
	if _peer_grace >= 0.0:
		_push_reject(card_id, "paused")   # 本线冻结中（服务端同样不推进）
		return
	if _intro_left > 0.0 or bool(sim.is_over):
		return
	var at_tick := int(sim.tick)
	if sim.play_card(viewer_side, card_id, target):
		socket.send_lane_input(card_id, target, at_tick, maxi(0, _match_seq))
	_collect_lane_events()


func _collect_lane_events() -> void:
	for ev in sim.drain_events():
		var e: Dictionary = ev
		# 合作：一条线结束不等于整场结束，共同结算由房间 finished 决定（与服务端事件同一规则）
		if str(e.get("type", "")) == "battle_ended" and is_coop() and get_room_state() == "playing":
			continue
		_events.append(e)


# 队友支援排在 tick 生效。必须晚于本机当前 tick（同 tick 本人可能已出过牌，顺序会与服务端不同）；
# 已经错过 → 拒绝本地运行，服务端改回权威模式并立即让支援生效。
func _on_lane_support(at_tick: int, kind: String, unit_id: String, seq: int) -> void:
	if not _lane_local or sim == null or (seq >= 0 and _match_seq >= 0 and seq != _match_seq):
		return
	if at_tick <= int(sim.tick):
		socket.send_lane_progress({"tick": int(sim.tick), "decline": true, "match_seq": maxi(0, _match_seq)})
		return
	if not _pending_supports.has(at_tick):
		_pending_supports[at_tick] = []
	(_pending_supports[at_tick] as Array).append({"kind": kind, "unit_id": unit_id})


# ---------------------------------------------------------------- 合作：决胜战支援（失败方）

# 本席位此刻是决胜战的支援方（输掉第一轮、正在看队友打决胜战）
func is_supporting() -> bool:
	return is_coop() and phase == PHASE_BATTLE and _coop_spectating and int(room.get("coop_round", 0)) == 2 \
		and get_room_state() == "playing" and sim != null and "support" in sim and (sim.support as Dictionary).has("player")


# {pokeballs, progress, max} 或 {}
func get_support_state() -> Dictionary:
	if not is_supporting():
		return {}
	var st: Dictionary = sim.support["player"]
	var pb: Dictionary = sim.config.section("resources").get("pokeballs", {}) if sim.config != null else {}
	return {"pokeballs": int(st.get("pokeballs", 0)), "progress": float(st.get("progress", 0.0)), "max": int(pb.get("max", 5))}


# 支援方自己的宝可梦：[{unit_id, creature_id, alive, cooldown, on_field}]
func get_support_guests() -> Array:
	var out: Array = []
	if not is_supporting():
		return out
	for uid in (sim.guests.get("player", []) as Array):
		var u = sim.units.get(str(uid))
		if u == null:
			continue
		out.append({"unit_id": str(uid), "creature_id": str(u.creature_id), "alive": bool(u.is_alive()),
			"cooldown": float(u.partner_cooldown), "on_field": bool(u.is_on_field())})
	return out


# 本地预检（用快照镜像，服务端会再按本线实际状态判定）；{ok, reason}
func can_send_support(kind: String, unit_id: String = "") -> Dictionary:
	if not is_supporting():
		return {"ok": false, "reason": "not_supporting"}
	if not socket.is_online():
		return {"ok": false, "reason": "disconnected"}
	if _intro_left > 0.0 or _peer_grace >= 0.0:
		return {"ok": false, "reason": "not_playing"}
	return sim.can_support("player", kind, unit_id)


func send_support(kind: String, unit_id: String = "") -> bool:
	var check := can_send_support(kind, unit_id)
	if not bool(check.get("ok", false)):
		support_rejected.emit(str(check.get("reason", "rejected")))
		return false
	var seq: int = socket.send_support(kind, unit_id)
	if seq < 0:
		support_rejected.emit("disconnected")
		return false
	_support_seqs[seq] = true
	return true


# 服务端改回权威模式（指纹不一致 / 落后过多 / 输入被拒）：停止本机推进，之后按快照与服务端事件显示。
func _on_lane_mode_changed(mode_name: String, reason: String, seq: int) -> void:
	if mode_name != "server" or not _lane_local or (seq >= 0 and _match_seq >= 0 and seq != _match_seq):
		return
	_lane_local = false
	lane_fallback_reason = reason
	_pending_supports.clear()
	_discard_sim_events()
	_events.clear()


# ---------------------------------------------------------------- 合作：开场 VS

func get_intro_left() -> float:
	return _intro_left if phase == PHASE_BATTLE else 0.0


# 开场 VS 画面文案（battle_hud.set_vs_intro）：上方为本场 AI 训练家，下方为本场出战的玩家（你 / 队友）。
func get_vs_info() -> Dictionary:
	if not is_coop():
		return {}
	var rnd := int(room.get("coop_round", 0))
	var lane_seat := str(room.get("coop_survivor", "")) if rnd == 2 else seat
	var trainer := "2" if (rnd == 2 and lane_seat == "s0") or (rnd != 2 and lane_seat == "s1") else "1"
	var caption := Loc.t("battle.vs.caption", {"difficulty": CoopClaims.difficulty_name(difficulty)})
	if rnd == 2:
		caption = Loc.t("battle.vs.caption_watch" if _coop_spectating else "battle.vs.caption_decider")
	return {"top": CoopClaims.encounter_npc(encounter), "top_sub": Loc.t("battle.vs.trainer", {"number": trainer}),
		"bottom": Loc.t("battle.vs.mate" if lane_seat != seat else "battle.vs.you"), "bottom_sub": "", "caption": caption}


# ---------------------------------------------------------------- 合作：难度与遭遇

func get_difficulty() -> String:
	return difficulty


# 本场遭遇（开战前为 {}）
func get_encounter() -> Dictionary:
	return encounter.duplicate()


func has_encounter() -> bool:
	return not encounter.is_empty()


# 大厅 / 战斗条的标题："普通" 或 "普通 · 捕虫少年阿力"（开战后）
func get_encounter_title() -> String:
	return CoopClaims.encounter_title(difficulty, encounter)


# battle_screen 的合作条调用（get_encounter_name 优先，旧名 get_stage_name 兼容）：难度 + 遭遇标题
func get_encounter_name() -> String:
	return get_encounter_title()


func get_stage_name() -> String:
	return get_encounter_title()


# 席位队伍（family 列表）：RoomState 的 seats.*.roster（或数组形式的 team）；本席位缺失时用本机队伍。
# 两名玩家都入房后，AI 阵容在准备阶段公开。
func get_seat_roster(which_seat: String) -> Array:
	var info := get_seat_info(which_seat)
	for k in ["roster", "team"]:
		var v: Variant = info.get(k, null)
		if v is Array:
			var out: Array = []
			for item in v as Array:
				var id := AppSettings.str_of(item)
				if id != "":
					out.append(id)
			return out
	if which_seat == seat:
		return local_team.duplicate()
	return []


func roster_text(roster: Array) -> String:
	return CoopClaims.family_names(progress, roster)


func _begin_new_match() -> void:
	_new_match_pending = true
	_result_shown = false
	_claim_token = ""
	if coop_claims != null:
		coop_claims.reset_view()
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
	if _lane_local:
		return   # 本人对局在本机运行：服务端快照不覆盖（被改回服务端模式时先收到 lane_mode）
	_resync_same_match = false
	var resync := _resyncing
	_resyncing = false
	var before := _team_total_hp() if _show_reconnect_summary and sim != null else Vector2i(-1, -1)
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
	if _show_reconnect_summary and phase == PHASE_BATTLE and get_room_state() == "playing":
		_show_reconnect_summary = false
		var after := _team_total_hp()
		reconnect_summary.emit({"seconds": int(_sim_field("elapsed", 0.0)),
			"our_loss": maxi(0, before.x - after.x) if before.x >= 0 else -1,
			"their_loss": maxi(0, before.y - after.y) if before.y >= 0 else -1})
	_refresh_banner()


func _team_total_hp() -> Vector2i:
	if not sim is BattleSim:
		return Vector2i(-1, -1)
	var mine := get_my_team()
	var ours := 0
	var theirs := 0
	for unit in sim.units.values():
		if "guests" in sim and sim.is_guest(str(unit.id)):
			continue   # 决胜战的客串单位不是本队队员
		var hp := maxi(0, int(unit.hp))
		if str(unit.team) == mine:
			ours += hp
		else:
			theirs += hp
	return Vector2i(ours, theirs)


func _on_events(_tick: int, events: Array) -> void:
	if sim == null or phase != PHASE_BATTLE or _lane_local:
		return
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		if str(e.get("type", "")) == "battle_ended":
			if is_coop() and get_room_state() == "playing":
				continue # A lane is complete; the shared challenge is not settled yet.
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
	if intent == "lane_input":
		return   # 已在本机生效；服务端重放失败会另发 lane_mode
	if intent == "support":
		if _support_seqs.has(seq):
			_support_seqs.erase(seq)
			if not ok:
				support_rejected.emit(reason if reason != "" else "rejected")
		return
	# 合作"继续"的 ack（含重连后服务端重放的缓存 ack，它不会再广播房间）：清掉待确认后必须刷新界面，
	# 否则"继续"会一直禁用到下一条房间消息
	if intent == "rematch":
		var was_continue: bool = seq == _continue_seq
		if was_continue:
			_continue_seq = -1
		if not ok:
			rematch_rejected.emit(reason)
		if was_continue:
			room_changed.emit(room)
		return
	if intent == "select_opponent":
		if seq == _continue_seq:
			_continue_seq = -1
		if not ok:
			opponent_select_rejected.emit(reason if reason != "" else "rejected")
		room_changed.emit(room)
		return
	if intent == "set_difficulty":
		difficulty_pending = ""
		if not ok:
			difficulty_change_rejected.emit(reason if reason != "" else "rejected")
		room_changed.emit(room)
		return
	if intent == "set_team":
		if ok:
			local_team = _team_pending.duplicate()
		else:
			team_change_rejected.emit(reason if reason != "" else "rejected")
		_team_pending.clear()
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
	_continue_seq = -1
	if code == "room_closed":
		_fail(_closed_code(str(socket.fatal_reason)), message)
		return
	_fail(code, message)


func _on_connection_lost() -> void:
	_continue_seq = -1
	_fail("connection_lost", "could not reconnect")


func _on_team_ping(sender: String, kind: String) -> void:
	team_ping_received.emit(sender, kind)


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
	if _result_shown or phase != PHASE_BATTLE or sim == null or (_sim_over() and not is_coop()):
		return
	var r := get_result()
	if r.is_empty():
		return
	var wt: String = AppSettings.team_of_result(r.get("winner_team", ""))
	var winner: String = AppSettings.str_of(r.get("winner_side", ""))
	if is_team_mode() and wt != "":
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
		_config = BattleConfig.load_default().for_adventure()
	var match_info := build_match_info()
	if match_info.is_empty() or not _sim_accepts_match():
		return BattleSim.new(_config, 1)
	return BattleSim.new(_config, 1, {}, match_info)


# 镜像构造用的 match（战斗契约第 1 节）：1v1 返回 {}（默认构造与 v3 兼容）；
# 2v2 按席位给出 side / team / roster（roster 取 RoomState 席位的 roster，否则 config.room_rosters / teams；快照随后覆盖单位）。
# 合作挑战在每个客户端建立自己所在一局的 1v1 镜像。
func build_match_info() -> Dictionary:
	if not is_team_mode():
		return {}
	if is_coop() and int(room.get("coop_round", 0)) > 0:
		var lane_seat := str(room.get("coop_survivor", "")) if int(room.get("coop_round", 0)) == 2 else seat
		var bot_seat := "b2" if (int(room.get("coop_round", 0)) == 2 and lane_seat == "s0") or (int(room.get("coop_round", 0)) == 1 and lane_seat == "s1") else "b1"
		return {"mode": "1v1", "seats": [
			{"side": "player", "team": "A", "roster": get_seat_roster(lane_seat)},
			{"side": "opponent", "team": "B", "roster": get_seat_roster(bot_seat)}]}
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	var rosters: Dictionary = _config.section("room_rosters")
	var teams_cfg: Dictionary = _config.section("teams")
	var seats_out: Array = []
	var ids: Array[String] = get_seat_ids()
	ids.append_array(get_bot_seat_ids())
	for s in ids:
		var s_side := get_seat_side(s)
		var s_team := get_seat_team(s)
		var roster: Variant = _known_roster(get_seat_roster(s))
		if (roster as Array).is_empty():
			roster = rosters.get(s_side, rosters.get(s_team, null))
		if not roster is Array:
			roster = teams_cfg.get(s_side, teams_cfg.get("player" if s_team == "A" else "opponent", []))
		seats_out.append({"side": s_side, "team": s_team, "roster": (roster as Array).duplicate()})
	return {"mode": AppSettings.MODE_2V2, "seats": seats_out}


# 只保留配置中存在的单位 id；有任何未知 id 时返回 []（改用默认阵容，快照随后覆盖），避免核心报 match 错误
func _known_roster(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if _config.creature(str(id)).is_empty():
			return []
		out.append(str(id))
	return out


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
	var team_mode := is_team_mode()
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
			if is_coop() and int(room.get("coop_round", 0)) == 1 and (room.get("coop_outcomes", {}) as Dictionary).has(seat):
				return ["banner.coop_lane_waiting", {}]
			for s in others:
				if not AppSettings.to_bool(get_seat_info(s).get("connected", true), true):
					if team_mode:
						return ["banner.player_disconnected", {"who_seat": s}]
					return ["banner.opponent_disconnected", {}]
			if is_draining():
				return ["banner.server_update_soon", {}]
			# 合作：本席位全灭、对局未结束 → 队友仍在作战，继续观战（不阻塞画面）
			if is_spectating():
				return ["banner.coop_spectating", {}]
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
			# 合作：继续票不叫"再来一局"（房主点继续即记票，队友在结算层也能看到）
			if is_coop():
				if mine and count < total:
					return ["banner.coop_waiting_continue", {}]
				if not mine and count > 0:
					return ["banner.coop_partner_continue", {}]
			elif team_mode:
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


# ---------------------------------------------------------------- 合作结算领取（会话内与 app_main 启动补领共用）

# 进度服务接口（docs/v6_contract.md 第 5 节；按方法名探测，缺失时安全降级）：
#   remember_coop_claim({room_id, battle_id, seat, difficulty, claim_token}) —— 收到 start 后暂存领取凭据
#   pending_coop_claims() -> [{claim_token, settled, created_at_utc, …}]：settled = false 的取回结果后结算，settled = true 的只需 ack
#   ack_coop_claim(claim_token) —— 服务端 ack 成功（或已无记录）后删除本地凭据
#   settle_coop(result + claim_token) -> {ok, error, retryable, won, already, mark_gained, egg_marks, pending_quality, quality,
#     egg: {egg_id, tier, duration_sec} | {}, source_id, reason}：是否发奖只由进度服务决定（A 队胜、reason ∈ {knockout, time_limit}、
#     rewardable、合法难度；幂等键 coop:<battle_id>）。本层只按 classify 给"为什么没有奖励"选文案，不替进度服务做发奖判断。
# 状态（state）：
#   "" 无；"settling" 写入中；"settled" 已写入且有新进度（印记 / 蛋）；"already" 已写入过（不重复发放）；
#   "retry" 写入失败可重试；"lost" 未获胜；"forfeit" 断线判负 / 离开；"ineligible" 本局不计奖励（进度服务拒绝，如非法难度）；
#   "aborted" 服务端中止；"unavailable" 本机进度不可用。
class CoopClaims extends RefCounted:
	signal changed()

	const STASH_METHOD := "remember_coop_claim"
	const PENDING_METHOD := "pending_coop_claims"
	const DROP_METHOD := "ack_coop_claim"
	const SETTLE_METHOD := "settle_coop"
	# 旧调用方（app_main 探测进度脚本）用的名单形式
	const PENDING_METHODS: Array[String] = ["pending_coop_claims"]
	# 结果原因中表示断线判负 / 离开的取值（只发给败方队伍；合作中真人断线即 A 队判负）
	# 服务端本席位视角的 reason：knockout / time_limit 为完成战斗；
	# left（本席位离开）、disconnected（本席位断线判负或结束时不在线）、teammate_forfeit（队友离开 / 断线致本队判负）、aborted（服务端中止）
	const FORFEIT_REASONS: Array[String] = ["forfeit", "left", "leave", "disconnected", "teammate_forfeit"]
	# 取回 / 确认时这些错误说明服务端已没有该记录或凭据格式不符：删除本地暂存
	const DEAD_CLAIM_CODES: Array[String] = ["claim_not_found", "bad_request"]
	const NO_REWARD_STATES: Array[String] = ["lost", "forfeit", "ineligible", "aborted"]
	# /api/coop/result 回 404 时：凭据暂存超过这么久（秒）才放弃并删除。对局进行中（如对战中刷新页面）结果尚未产生也会 404，
	# 不能立即删除；服务进程崩溃导致没有结算记录时，超过此时长（> 最长对局 + 排空上限）后放弃。
	const CLAIM_GIVE_UP_SECONDS := 7200.0
	const MARKS_PER_EGG := 3
	const TIER_STARS := {"common": 1, "uncommon": 2, "rare": 3, "legendary": 4, "commemorative": 1}

	var api = null
	var progress = null
	var state := ""
	var rewards: Variant = null      # settle_coop 的返回（写入成功后）；只用于显示
	var error := ""
	var difficulty := ""
	var settled_count := 0       # 本实例写入成功且得到新进度（印记 / 蛋）的结算数（启动补领的提示用）
	var waiting_count := 0       # 补领因网络等原因暂未完成的数量
	var _retry_result: Dictionary = {}
	var _retry_token := ""
	var _done: Dictionary = {}       # 结果键 -> true：已写入，重复收到不再结算
	var _acked: Dictionary = {}      # claim_token -> true：ack 已发出或已完成
	var _inflight: Dictionary = {}   # claim_token -> true：/api/coop/result 进行中
	var _created: Dictionary = {}    # claim_token -> 暂存时间（Unix 秒，未知为 -1）
	var clock_unix: Callable         # () -> Unix 秒（UTC）；无效时用系统时间

	func _init(p_api = null, p_progress = null) -> void:
		api = p_api
		progress = p_progress

	# 新一局：清除展示（暂存凭据仍在进度服务中，未领取的会在下次启动补领）
	func reset_view() -> void:
		if state == "" and rewards == null:
			return
		state = ""
		rewards = null
		error = ""
		_retry_result = {}
		_retry_token = ""
		changed.emit()

	func can_retry() -> bool:
		return state == "retry" and not _retry_result.is_empty()

	# 处理一份服务端 coop_result（WS 推送或 /api/coop/result 取回）；token 为本席位 claim_token（可空）。
	# 每份结果都交给进度服务 settle_coop（含败北：进度服务记为已结算、不发奖）；写入成功后才 ack。
	func handle_result(result: Dictionary, token: String) -> void:
		var key := result_key(result)
		if key != "" and _done.has(key):
			_ack(token)
			return
		difficulty = AppSettings.difficulty_of(result.get("difficulty", ""))
		var outcome := classify(result)
		if progress == null or not (progress as Object).has_method(SETTLE_METHOD):
			if outcome == "win":
				# 本方胜利但本机进度不可用：不 ack，服务端保留结果，之后补领
				_set_state("unavailable", null, "progress_unavailable")
				return
			# 没有奖励可写：说明原因并 ack
			if key != "":
				_done[key] = true
			_set_state(outcome, null, "")
			_ack(token)
			return
		_settle(result, token)

	func retry() -> void:
		if not can_retry():
			return
		_settle(_retry_result, _retry_token)

	# 补领：claims 为 claim_token 或 {claim_token, settled}。未结算的调用 POST /api/coop/result 取回后按 handle_result 处理；
	# 已结算（ack 曾失败）的只需再 ack
	func reclaim(claims: Array) -> void:
		for c in claims:
			var token := AppSettings.claim_token_of((c as Dictionary).get("claim_token", "") if c is Dictionary else c)
			if token == "" or _inflight.has(token):
				continue
			if c is Dictionary and AppSettings.to_bool((c as Dictionary).get("settled", false)):
				_ack(token)
				continue
			_created[token] = _parse_utc((c as Dictionary).get("created_at_utc", "")) if c is Dictionary else -1.0
			if api == null or not api.has_method("coop_result"):
				waiting_count += 1
				continue
			_inflight[token] = true
			api.coop_result(token, _on_reclaimed.bind(token))

	func _on_reclaimed(res: Dictionary, token: String) -> void:
		_inflight.erase(token)
		if bool(res.get("ok", false)):
			var data: Variant = res.get("data", {})
			var d: Dictionary = data if data is Dictionary else {}
			var inner: Variant = d.get("result", null)
			handle_result(inner as Dictionary if inner is Dictionary else d, token)
			return
		var code := str(res.get("error", ""))
		if code == "bad_request" or (code == "claim_not_found" and _claim_too_old(token)):
			drop_claim(progress, token)
			return
		waiting_count += 1
		changed.emit()

	# 404 时是否放弃：暂存时间未知，或已超过 CLAIM_GIVE_UP_SECONDS
	func _claim_too_old(token: String) -> bool:
		var at := float(_created.get(token, -1.0))
		if at < 0.0:
			return true
		var now := float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()
		return now - at >= CLAIM_GIVE_UP_SECONDS

	static func _parse_utc(v: Variant) -> float:
		var t := AppSettings.str_of(v)
		if t.length() < 19:
			return -1.0
		var unix := Time.get_unix_time_from_datetime_string(t.trim_suffix("Z"))
		return float(unix) if unix > 0 else -1.0

	func _settle(result: Dictionary, token: String) -> void:
		var key := result_key(result)
		var outcome := classify(result)
		_set_state("settling", null, "")
		# 结果原样 + 本席位 claim_token（进度服务据此把暂存凭据标为已结算）；令牌不进日志
		var payload := result.duplicate(true)
		payload.erase("t")
		if AppSettings.claim_token_of(token) != "":
			payload["claim_token"] = token
		var raw: Variant = (progress as Object).call(SETTLE_METHOD, payload)
		var res: Dictionary = raw if raw is Dictionary else {}
		if not AppSettings.to_bool(res.get("ok", false)):
			var code := AppSettings.reason_of(res.get("error", ""))
			if outcome != "win":
				# 没有奖励的结果写入失败（如另一标签页持有存档）：只说明结果，不 ack；凭据留在服务端，之后补领时再写
				_set_state(outcome, null, code)
				return
			_retry_result = result.duplicate(true)
			_retry_token = token
			_set_state("retry", null, code if code != "" else "write_failed")
			return
		_retry_result = {}
		_retry_token = ""
		if key != "":
			_done[key] = true
		var why := AppSettings.reason_of(res.get("reason", ""))
		var sm := reward_summary(res)
		var already := AppSettings.to_bool(res.get("already", res.get("already_settled", false)))
		var fresh := (int(sm["marks"]) > 0 or int(sm["eggs"]) > 0) and not already
		var st := ""
		if outcome != "win":
			st = outcome
		elif fresh:
			st = "settled"
			settled_count += 1
		elif already:
			st = "already"
		else:
			st = "ineligible"
		_set_state(st, res.duplicate(true), why)
		_ack(token)

	# 写入成功（或无奖励可写）后确认领取；ack 成功或服务端已无记录 → 进度服务删除暂存凭据
	func _ack(token: String) -> void:
		if token == "" or _acked.has(token):
			return
		if api == null or not api.has_method("coop_ack"):
			return
		_acked[token] = true
		api.coop_ack(token, func(res: Dictionary) -> void:
			if bool(res.get("ok", false)) or str(res.get("error", "")) in DEAD_CLAIM_CODES:
				drop_claim(progress, token)
			else:
				# 网络等失败：保留暂存凭据，下次启动补领时重新取回、幂等结算后再 ack
				_acked.erase(token))

	func _set_state(s: String, got: Variant, err: String) -> void:
		state = s
		rewards = got
		error = err
		changed.emit()

	# 结果键：battle_id；缺失时 room_id + seat + finished_at_utc
	static func result_key(result: Dictionary) -> String:
		var bid := AppSettings.str_of(result.get("battle_id", ""))
		if bid != "":
			return bid
		var parts := PackedStringArray([AppSettings.str_of(result.get("room_id", "")), AppSettings.str_of(result.get("seat", "")), AppSettings.str_of(result.get("finished_at_utc", ""))])
		return "" if (parts[0] == "" and parts[2] == "") else ":".join(parts)

	# 只用于选文案："win" | "lost" | "forfeit" | "ineligible" | "aborted"。服务端 rewardable 为 false 时不是 win
	static func classify(result: Dictionary) -> String:
		var wt := AppSettings.str_of(result.get("winner_team", ""))
		var reason := AppSettings.reason_of(result.get("reason", ""))
		if reason == "aborted" or wt == "none":
			return "aborted"
		if reason in FORFEIT_REASONS:
			return "forfeit"
		if wt != "A":
			return "lost"
		if result.has("rewardable") and not AppSettings.to_bool(result.get("rewardable", false)):
			return "ineligible"
		return "win"

	# 奖励摘要（只用于显示）：{marks: 新增印记数, eggs: 蛋数, first_clear: 恒 false（v6 无首通）, egg_marks: 当前印记（-1 未知）,
	#   egg_tier, egg_duration_sec}。v 为 settle_coop 的返回（mark_gained / egg_marks / egg），也兼容 v5 的 rewards 数组
	static func reward_summary(v: Variant) -> Dictionary:
		var out := {"marks": 0, "eggs": 0, "first_clear": false, "egg_marks": -1, "egg_tier": "", "egg_duration_sec": 0}
		var items: Array = []
		if v is Dictionary:
			var d: Dictionary = v
			# v6 字段（mark_gained / egg）优先；只有 rewards 数组的旧形状照旧读取
			if d.has("mark_gained"):
				if AppSettings.to_bool(d.get("mark_gained", false)):
					items = [{"mark": 1, "egg": d.get("egg", {})}]
			elif d.get("rewards", null) is Array:
				items = d["rewards"]
			var em: Variant = d.get("egg_marks", null)
			if typeof(em) == TYPE_INT or typeof(em) == TYPE_FLOAT:
				out["egg_marks"] = clampi(AppSettings.to_int(em), 0, MARKS_PER_EGG)
		elif v is Array:
			items = v
		for item in items:
			if not item is Dictionary:
				continue
			var it: Dictionary = item
			var mk: Variant = it.get("mark", 0)
			if typeof(mk) == TYPE_BOOL:
				out["marks"] = int(out["marks"]) + (1 if bool(mk) else 0)
			else:
				out["marks"] = int(out["marks"]) + maxi(0, AppSettings.to_int(mk))
			var egg: Variant = it.get("egg", null)
			if egg is Dictionary and not (egg as Dictionary).is_empty():
				out["eggs"] = int(out["eggs"]) + 1
				var tier := AppSettings.reason_of((egg as Dictionary).get("tier", ""))
				if AppSettings.to_bool((egg as Dictionary).get("commemorative", false)):
					tier = "commemorative"
				if tier != "":
					out["egg_tier"] = tier
				out["egg_duration_sec"] = maxi(0, AppSettings.to_int((egg as Dictionary).get("duration_sec", 0)))
		return out

	# 写入成功后的奖励文案：获得蛋 → 稀有度 + 星数 + 可立即孵化；否则提示剩余胜场。
	static func reward_text(v: Variant) -> String:
		var sm := reward_summary(v)
		if int(sm["eggs"]) > 0:
			var tier := str(sm["egg_tier"])
			var tier_key := "room.coop.reward.tier." + tier
			var tier_name := Loc.t(tier_key) if tier != "" and Loc.has_key(tier_key) else Loc.t("room.coop.reward.tier.unknown")
			var stars := "★".repeat(int(TIER_STARS.get(tier, 1)))
			return Loc.t("room.coop.reward.egg", {"marks": MARKS_PER_EGG, "total": MARKS_PER_EGG, "tier": tier_name, "stars": stars})
		var marks := int(sm["egg_marks"])
		if int(sm["marks"]) > 0 and marks >= 0:
			return Loc.t("room.coop.reward.progress", {"marks": marks, "total": MARKS_PER_EGG, "left": maxi(1, MARKS_PER_EGG - marks)})
		if int(sm["marks"]) > 0:
			return Loc.t("room.coop.reward.item.marks", {"count": int(sm["marks"])})
		return Loc.t("room.coop.reward.item.saved")

	# 当前领取状态的整行文案（"" 表示无）；battle_screen / 其他界面可直接显示
	static func state_text(claims) -> String:
		if claims == null:
			return ""
		var st := str(claims.state)
		match st:
			"":
				return ""
			"settled":
				return Loc.t("room.coop.reward.settled", {"items": reward_text(claims.rewards)})
			_:
				var key := "room.coop.reward." + st
				return Loc.t(key) if Loc.has_key(key) else ""

	# ------------------------------------------------ 难度 / 遭遇文案

	static func difficulty_name(d: String) -> String:
		var dd := AppSettings.difficulty_of(d)
		return Loc.t("room.coop.difficulty." + dd) if dd != "" else Loc.t("room.coop.difficulty.unknown")

	# 服务端 encounter：只接受 {template_id, npc_name_key, terrain} 的安全字符串；null / 畸形 → {}
	static func sanitize_encounter(v: Variant) -> Dictionary:
		if not v is Dictionary:
			return {}
		var d: Dictionary = v
		var out := {}
		var tid := AppSettings.str_of(d.get("template_id", "")).strip_edges()
		if tid != "" and tid.length() <= 64:
			out["template_id"] = tid
		var nk := AppSettings.str_of(d.get("npc_name_key", "")).strip_edges()
		if nk != "" and nk.length() <= 96 and (nk.begins_with("progress.npc.") or nk.begins_with("pve.npc.")):
			out["npc_name_key"] = nk
		var terr := AppSettings.reason_of(d.get("terrain", ""))
		out["terrain"] = terr if terr in ["grass", "water"] else ""
		if not out.has("template_id") and not out.has("npc_name_key"):
			return {}
		return out

	# 遭遇里的 NPC 名（词条缺失时为"随机对手"）
	static func encounter_npc(enc: Dictionary) -> String:
		var nk := str(enc.get("npc_name_key", ""))
		if nk != "" and Loc.has_key(nk):
			return Loc.t(nk)
		return Loc.t("room.coop.random_opponent")

	static func encounter_title(d: String, enc: Dictionary) -> String:
		var dname := difficulty_name(d)
		if enc.is_empty():
			return dname
		return Loc.t("room.coop.encounter_title", {"difficulty": dname, "npc": encounter_npc(enc)})

	# 地形文案（无地形为 ""）
	static func encounter_terrain(enc: Dictionary) -> String:
		var terr := str(enc.get("terrain", ""))
		if terr == "":
			return ""
		return Loc.terrain_name(terr)

	# ------------------------------------------------ 进度服务适配（按方法名探测）

	static func _has(p, m: String) -> bool:
		return p != null and p is Object and (p as Object).has_method(m)

	# 本机存档暂不可写（如另一标签页持有写锁）时没能落盘的凭据：claim_token -> 记录。
	# 静态保存，房间会话结束 / 再来一局也不丢；本标签成为写者时由 app_main 先补写再补领（服务端结果保留 7 天）。
	# 只在内存中，标签页关闭即丢失；不写日志 / sessionStorage / URL。
	static var _unsaved: Dictionary = {}

	static func stash_claim(p, record: Dictionary) -> bool:
		var token := AppSettings.claim_token_of(record.get("claim_token", ""))
		if not _has(p, STASH_METHOD):
			if token != "":
				_unsaved[token] = record.duplicate(true)
			return false
		var res: Variant = (p as Object).call(STASH_METHOD, record.duplicate(true))
		# 已交给写者标签页的收件箱也算保住了（本页关闭不丢）
		var ok: bool = not (res is Dictionary) or AppSettings.to_bool((res as Dictionary).get("ok", false)) or AppSettings.to_bool((res as Dictionary).get("inboxed", false))
		if token != "":
			if ok:
				_unsaved.erase(token)
			else:
				_unsaved[token] = record.duplicate(true)
		return ok

	# 把内存中未落盘的凭据补写进进度服务；返回仍未写入的条数
	static func flush_unsaved(p) -> int:
		for token in _unsaved.keys():
			stash_claim(p, (_unsaved[token] as Dictionary))
		return _unsaved.size()

	static func unsaved_count() -> int:
		return _unsaved.size()

	static func clear_unsaved() -> void:
		_unsaved.clear()

	static func drop_claim(p, token: String) -> void:
		_unsaved.erase(token)
		if _has(p, DROP_METHOD) and token != "":
			(p as Object).call(DROP_METHOD, token)

	static func supports_claims(p) -> bool:
		return _has(p, PENDING_METHOD)

	# 进度服务中尚未领取的凭据：[{claim_token, settled, created_at_utc}]（记录可为字典或字符串；同一凭据只取一次）
	static func pending_claims(p) -> Array:
		var out: Array = []
		if not _has(p, PENDING_METHOD):
			return out
		var raw: Variant = (p as Object).call(PENDING_METHOD)
		var items: Array = []
		if raw is Array:
			items = raw
		elif raw is Dictionary:
			for k in (raw as Dictionary):
				var v: Variant = (raw as Dictionary)[k]
				items.append(v if v is Dictionary else k)
		var seen := {}
		for item in items:
			var token := AppSettings.claim_token_of((item as Dictionary).get("claim_token", "") if item is Dictionary else item)
			if token == "" or seen.has(token):
				continue
			seen[token] = true
			var settled := item is Dictionary and AppSettings.to_bool((item as Dictionary).get("settled", false))
			var created := AppSettings.str_of((item as Dictionary).get("created_at_utc", "")) if item is Dictionary else ""
			out.append({"claim_token": token, "settled": settled, "created_at_utc": created})
		return out

	# 本机在线编队；旧进度服务没有独立队伍时回退到单人编队。
	static func local_team(p) -> Array:
		if _has(p, "get_online_team"):
			return AppSettings.normalize_coop_team((p as Object).call("get_online_team"))
		if not _has(p, "get_team"):
			return []
		return AppSettings.normalize_coop_team((p as Object).call("get_team"))

	static func family_names(p, roster: Array) -> String:
		if roster.is_empty():
			return ""
		var names := PackedStringArray()
		for fam in roster:
			var f := str(fam)
			if _has(p, "family_display_name"):
				names.append(str((p as Object).call("family_display_name", f)))
			else:
				names.append(f)
		return Loc.t("room.coop.list_sep").join(names)
