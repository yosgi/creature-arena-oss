extends RefCounted

# 邀请房间：1v1、2v2 PvP，或两名真人各自挑战一名 AI 的 coop_pve。
# 状态机、席位与队伍、会话凭证与恢复票据、seq/ack 幂等、限流、暂停与重连、部署排空、战斗驱动、
# 合作随机挑战的难度 / 队伍 / 每场随机对手与结算凭据（claim_token → coop_result）。
# 合作状态：waiting_for_guest → planning（60 秒）→ countdown → playing → finished。
# 状态名沿用 v1：waiting_for_guest = 仍有空席位；both_joined = 全部席位已加入。
# 契约见 docs/progression_2v2_contract.md 第 3、4 节、docs/v6_contract.md 第 7 节与 docs/net_protocol.md。
# 所有时间参数 now 为服务端单调时钟秒数（可注入）。

const Secure := preload("res://server/secure.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const WsSchema := preload("res://server/ws_schema.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")

const ACK_CACHE_SIZE := 64
# 一个限流窗口内超过 max_messages_per_second × 该倍数时直接断开连接
const RATE_HARD_FACTOR := 5
const MODES: Array[String] = ["1v1", "2v2", "coop_pve"]
const COOP := "coop_pve"
const HOST_SEAT := "s0"
# 席位 → 战斗 side / team（契约 3 节）；数组顺序即加入时填空位的顺序
const SEAT_LAYOUT := {
	"1v1": [
		{"seat": "s0", "side": "player", "team": "A"},
		{"seat": "s1", "side": "opponent", "team": "B"},
	],
	"2v2": [
		{"seat": "s0", "side": "a1", "team": "A"},
		{"seat": "s1", "side": "b1", "team": "B"},
		{"seat": "s2", "side": "a2", "team": "A"},
		{"seat": "s3", "side": "b2", "team": "B"},
	],
	# 合作随机挑战：两个真人都在 A 队（与 PvP 2v2 的 s1→b1 不同）；b1 / b2 为服务端 AI，不占邀请位
	"coop_pve": [
		{"seat": "s0", "side": "a1", "team": "A"},
		{"seat": "s1", "side": "a2", "team": "A"},
	],
}
# coop_pve 的 AI 伪席位（RoomState.seats 中以 bot: true 展示，键即 side）
const BOT_SIDES: Array[String] = ["b1", "b2"]
const PRE_GAME_STATES: Array[String] = ["waiting_for_guest", "both_joined", "planning", "ready", "countdown"]
# WS 关闭码
const CLOSE_NORMAL := 1000
const CLOSE_POLICY := 1008
const CLOSE_REPLACED := 4000
# 合作本地对局（docs/coop_local_lanes.md）：客户端 hello.caps 带 LANE_CAP 时，本人对局在客户端运行，
# 服务端按 lane 进度重放输入并比对指纹；任何不一致 / 落后过多 / 重连都退回服务端权威快照模式（lane_mode server）。
const LANE_CAP := "coop_local_v1"
const LANE_SLACK_TICKS := 15          # 客户端进度可领先本线服务端时钟的 tick（开场消息的单程延迟）
const LANE_MAX_LAG := 4.0             # 本线落后服务端时钟超过该秒数（客户端卡死 / 切后台 / 设备过慢）→ 退回服务端模式
const LANE_MAX_STEPS := 30            # 每个服务端帧每条本地对局最多重放的 tick（客户端憋住进度后一次追赶不会卡住整个进程）
const LANE_MAX_INPUTS := 32           # 已收到、尚未到达生效 tick 的出牌上限
const LANE_MAX_AHEAD := 600           # 出牌 tick 最多领先本线已确认进度的 tick 数
const LANE_MAX_HASHES := 8
const SUPPORT_LEAD_TICKS := 30        # 决胜战支援排在本线已确认进度 / 服务端时钟之后多少 tick 生效（给转发留出单程延迟）
const SUPPORT_MAX_QUEUED := 8


# 本人对局的本地运行状态（只用于 coop_pve 的真人对局）
class LaneSync:
	extends RefCounted
	var local := false
	var spec: Dictionary = {}
	var confirmed := -1           # 客户端报告已推进到的 tick；-1 = 尚未收到进度（本线不推进）
	var clock := 0.0              # 本线已运行的服务端时间（开场 VS 与暂停不计）
	var inputs: Dictionary = {}   # tick -> Array[{seq, card_id, target}]
	var input_count := 0
	var hashes: Dictionary = {}   # tick -> 客户端指纹（本线尚未到达）
	var queued_seqs: Dictionary = {}  # 已排队、尚未回 ack 的出牌 seq（重发的同一 seq 静默忽略）
	var supports: Dictionary = {}     # tick -> Array[{kind, unit_id}]：决胜战支援（先于同 tick 的出牌生效）
	var support_count := 0
	var checked_through := -1     # 已到达并比对过指纹的最大 tick
	var client_over_tick := -1


class Seat:
	extends RefCounted
	var name: String = ""
	var side: String = ""
	var team: String = ""
	var is_host: bool = false
	var joined: bool = false
	var connected: bool = false
	var is_ready: bool = false
	var pauses_used: int = 0
	var rematch: bool = false
	var token_digest: PackedByteArray = PackedByteArray()
	var ticket_digest: PackedByteArray = PackedByteArray()
	var ticket_anchor: float = 0.0      # 票据有效期起点：签发 / 使用时刻，席位断线时顺延到断线时刻
	var conn = null
	var last_seq: int = 0
	var acks: Dictionary = {}          # seq -> ack 消息
	var ack_order: Array[int] = []
	var rate_window_start: float = -1.0
	var rate_count: int = 0
	var rate_notified: bool = false
	var joined_at: float = 0.0         # 本次占据席位的时刻
	var ever_connected: bool = false   # 本次占据后是否连上过 WS
	var offline_since: float = 0.0     # 最近一次不在线的起点（占据席位时 = joined_at）
	var grace_deadline: float = -1.0   # 对战中断线的宽限截止时刻；-1 表示无
	var no_pause: bool = false         # 本次离线由 /resume 顶替旧连接造成：不暂停、不计 pauses_used（宽限照常）
	var roster: Array = []             # 本席位提交的 3 个 family_id（已校验；旧 PvP 客户端可为空）
	var caps: Array = []               # 本连接 hello.caps 中服务端认识的能力（每次 attach 更新）
	var last_team_ping_at: float = -100.0

	func _init(p_name: String, p_side: String, p_team: String) -> void:
		name = p_name
		side = p_side
		team = p_team
		is_host = p_name == "s0"

	# 席位让出：会话凭证与恢复票据作废，seq 状态清空
	func reset_session() -> void:
		token_digest = PackedByteArray()
		ticket_digest = PackedByteArray()
		ticket_anchor = 0.0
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
		offline_since = 0.0
		grace_deadline = -1.0
		no_pause = false
		roster = []
		last_team_ping_at = -100.0

	# grace_left：对战中离线席位距本队判负的秒数（含暂停次数用尽、未触发暂停的离线席位），否则 0
	func to_state(now: float) -> Dictionary:
		var gl := 0.0
		if joined and not connected and grace_deadline >= 0.0:
			gl = snappedf(maxf(0.0, grace_deadline - now), 0.01)
		return {
			"joined": joined, "connected": connected, "ready": is_ready, "side": side, "team": team,
			"is_host": is_host, "pauses_used": pauses_used, "grace_left": gl, "bot": false,
		}


var room_id: String = ""
var mode: String = "1v1"
var state: String = "created"
var config: Dictionary = {}
var log = null
var runner = null
var seat_order: Array[String] = []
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
var draining: bool = false
var drain_close_at: float = -1.0         # 排空中 finished 房间展示结果后的关闭时刻
var _snap_acc: float = 0.0
var _now: float = 0.0                    # 最近一次看到的时钟（RoomState 中的 grace_left 用）
var match_seq: int = 0                   # 每次开局 / 重赛进入 playing 时 +1（start 与 RoomState 都带）
# ---- coop_pve
var difficulty: String = ""              # easy / normal / hard（房主建房时选、开战前可 set_difficulty）
var catalog = null                       # server/coop_catalog.gd（难度 / 队伍校验、随机对手抽取）
var results_store = null                 # server/coop_results.gd（结算凭据持久化）；null 时只经 WS 下发
# AI 伪席位 [{side, team, roster, profile, seat_bonus}]：roster / profile 开战前为 [] / ""，开战后为本场阵容
var bots: Array = []
var encounter: Dictionary = {}           # 本场（playing / finished）对手：catalog.pick_encounter 的结果；开战前 {}
var last_template_id: String = ""        # 上一场实际开战的模板 id（下一场抽取时避开）
var next_opponents: Array[Dictionary] = [] # 赛后固定候选；重连后保持，避免反复刷新刷对手
var selected_next_opponent := ""
var _pending_encounter: Dictionary = {}  # 准备阶段锁定的对手；取消倒计时仍保留。
var battle_id: String = ""               # 本局 id（16 字节 hex）；coop_result 与客户端幂等结算的依据
var _claims: Dictionary = {}             # seat -> {digest: PackedByteArray, token: String（仅内存，供重连补发）, side}
var _coop_results: Dictionary = {}       # seat -> 本局 coop_result（重连时补发）
var planning_left: float = 0.0
var planning_deadline: float = 0.0
var coop_runners: Dictionary = {}        # seat -> independent 1v1 BattleRunner
var coop_active: Array[String] = []
var coop_outcomes: Dictionary = {}       # seat -> win / lose / draw
var coop_round: int = 0                 # 1 = two lanes; 2 = survivor versus other AI
var coop_survivor: String = ""
var coop_forfeits: Dictionary = {}       # seat -> left / disconnected, retained until shared result
var lanes: Dictionary = {}               # seat -> LaneSync（本局该席位自己的对局；补赛时只有幸存者）
var intro_left: float = 0.0              # 合作每场开局的 VS 展示：期间所有对局不推进、不收出牌（暂停时同样冻结）
var _coop_sim_factory: Callable


func _init(p_room_id: String, p_config: Dictionary, p_log, sim_factory: Callable, now: float, p_mode: String = "1v1") -> void:
	room_id = p_room_id
	config = p_config
	log = p_log
	mode = p_mode if MODES.has(p_mode) else "1v1"
	runner = BattleRunner.new(sim_factory)
	_coop_sim_factory = sim_factory
	var layout: Array = SEAT_LAYOUT[mode]
	for entry in layout:
		var e: Dictionary = entry
		var seat_name := str(e["seat"])
		seat_order.append(seat_name)
		seats[seat_name] = Seat.new(seat_name, str(e["side"]), str(e["team"]))
	state_since = now
	last_activity = now


# 容量权重：合作模式同时运行两场 1v1，仍按 2v2 的保守权重计。
func weight() -> int:
	return weight_for(mode, config)


static func weight_for(p_mode: String, p_config: Dictionary) -> int:
	if p_mode == "2v2" or p_mode == COOP:
		return maxi(1, int(p_config.get("room_weight_2v2", 3)))
	return 1


func is_coop() -> bool:
	return mode == COOP


# coop_pve：设定难度与房主队伍。两人进入后抽取并公开对手。
func setup_coop(p_difficulty: String, host_team: Array) -> void:
	var host: Seat = seats[HOST_SEAT]
	host.roster = host_team.duplicate()
	difficulty = p_difficulty
	_clear_bots()


# 清除 AI 阵容与当前遭遇。
func _clear_bots() -> void:
	bots = []
	for side in BOT_SIDES:
		bots.append({"side": side, "team": "B", "roster": [], "profile": "", "seat_bonus": {}})
	encounter = {}


# 本场对手转为 AI 席位（准备阶段调用）。
func _apply_encounter(enc: Dictionary) -> void:
	encounter = enc.duplicate(true)
	bots = []
	for b in enc.get("bots", []):
		var bot: Dictionary = b
		bots.append({"side": str(bot["side"]), "team": "B", "roster": (bot["roster"] as Array).duplicate(), "profile": str(bot["profile"]), "seat_bonus": (bot.get("seat_bonus", {}) as Dictionary).duplicate(true)})


# RoomState / start 中公开的对手模板信息。
func public_encounter() -> Variant:
	if encounter.is_empty():
		return null
	return {"template_id": str(encounter.get("template_id", "")), "npc_name_key": str(encounter.get("npc_name_key", "")), "terrain": str(encounter.get("terrain", ""))}


# ---------------------------------------------------------------- 凭证与加入

# 创建：生成房主会话凭证、恢复票据与邀请令牌（只返回给调用方一次，内存中只存摘要）
func open_for_host(now: float) -> Dictionary:
	var host: Seat = seats[HOST_SEAT]
	var session_token := Secure.random_hex(32)
	var invite_token := Secure.random_hex(32)
	host.token_digest = Secure.sha256(session_token)
	host.joined = true
	host.joined_at = now
	host.offline_since = now
	var ticket := _issue_ticket(host, now)
	invite_digest = Secure.sha256(invite_token)
	_set_state("waiting_for_guest", now, "created")
	return {"seat": HOST_SEAT, "session_token": session_token, "invite_token": invite_token, "resume_ticket": ticket}


# 邀请令牌能否占据席位："ok" | "full" | "closed"
func join_status() -> String:
	if state == "closed":
		return "closed"
	if state == "waiting_for_guest" and next_free_seat() != "":
		return "ok"
	return "full"


# 按加入顺序的第一个空席位；没有返回 ""
func next_free_seat() -> String:
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			return n
	return ""


func invite_matches(invite_token: String) -> bool:
	return Secure.token_matches(invite_token, invite_digest)


# 占据下一个空席位；返回 {seat, session_token, resume_ticket}。coop_pve 的 team 为已校验的 3 个 family_id
func join_next(now: float, team: Array = []) -> Dictionary:
	var seat_name := next_free_seat()
	var seat: Seat = seats[seat_name]
	seat.reset_session()
	if is_coop():
		seat.roster = team.duplicate()
	elif not team.is_empty():
		seat.roster = team.duplicate()
	var session_token := Secure.random_hex(32)
	seat.token_digest = Secure.sha256(session_token)
	seat.joined = true
	seat.joined_at = now
	seat.offline_since = now
	var ticket := _issue_ticket(seat, now)
	last_activity = now
	_log_info("seat_joined", {"seat": seat_name})
	if _all_joined():
		_set_state("both_joined", now, "all_joined")
	_broadcast_room()
	return {"seat": seat_name, "session_token": session_token, "resume_ticket": ticket}


func _issue_ticket(seat: Seat, now: float) -> String:
	var ticket := Secure.random_hex(32)
	seat.ticket_digest = Secure.sha256(ticket)
	seat.ticket_anchor = now
	return ticket


# 用会话凭证找席位（定长比较，所有席位都比较一遍）；失败返回 ""
func seat_for_token(session_token: String) -> String:
	var found := ""
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		if Secure.token_matches(session_token, seat.token_digest) and found == "":
			found = seat_name
	return found


# 用恢复票据摘要找席位（定长比较）；失败返回 ""
func seat_for_ticket_digest(digest: PackedByteArray) -> String:
	var found := ""
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		if not seat.ticket_digest.is_empty() and Secure.digest_equals(digest, seat.ticket_digest) and found == "":
			found = seat_name
	return found


# 恢复票据是否仍在有效期：席位在线时有效；不在线时自 max(签发 / 使用, 断线) 起不超过 resume_ticket_ttl
func ticket_alive(seat_name: String, now: float) -> bool:
	var seat: Seat = seats[seat_name]
	if seat.ticket_digest.is_empty() or not seat.joined or state == "closed":
		return false
	if seat.connected:
		return true
	return now - seat.ticket_anchor <= float(config.get("resume_ticket_ttl", 900.0))


func revoke_ticket(seat_name: String) -> void:
	var seat: Seat = seats[seat_name]
	seat.ticket_digest = PackedByteArray()


# 当前所有有效票据摘要（hex），供 RoomManager 清理索引
func ticket_digests_hex() -> Array[String]:
	var out: Array[String] = []
	if state == "closed":
		return out
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.ticket_digest.is_empty():
			out.append(s.ticket_digest.hex_encode())
	return out


# /resume 成功：轮换会话凭证与恢复票据（单次使用）。旧凭证立即作废，旧连接以 4000 关闭（客户端终止，不重连）。
# 返回 {session_token, resume_ticket}
func resume_seat(seat_name: String, now: float) -> Dictionary:
	var seat: Seat = seats[seat_name]
	var session_token := Secure.random_hex(32)
	seat.token_digest = Secure.sha256(session_token)
	var ticket := _issue_ticket(seat, now)
	# 不刷新 last_activity / offline_since：只有 WS hello 成功才算活跃，
	# 否则反复 /resume 却从不连 WS 的席位 / 房间永远不会被释放（seat_connect_timeout / room_idle_timeout）
	_log_info("seat_resumed", {"seat": seat_name, "state": state, "had_conn": seat.conn != null})
	var old = seat.conn
	if old != null:
		seat.conn = null
		old.close_with(CLOSE_REPLACED, "replaced")
		# 在线席位被 /resume 顶替：不是真实断线，不暂停、不计 pauses_used（否则可借 /resume 无限暂停）；宽限照常计时
		seat.no_pause = true
		_seat_offline(seat, now, "replaced_by_resume")
	return {"session_token": session_token, "resume_ticket": ticket}


func is_closed() -> bool:
	return state == "closed"


# create / join / resume 的响应主体。coop_pve 另带 difficulty 与本席位 roster（请求中的 team 数组；
# 响应里的 team 仍是队伍字母 A / B，与旧模式一致）
func seat_info(seat_name: String) -> Dictionary:
	var s: Seat = seats[seat_name]
	var d := {"room_id": room_id, "mode": mode, "seat": seat_name, "side": s.side, "team": s.team}
	if is_coop():
		d["difficulty"] = difficulty
		d["roster"] = s.roster.duplicate()
	elif not s.roster.is_empty():
		d["roster"] = s.roster.duplicate()
	return d


# ---------------------------------------------------------------- RoomState

func room_state() -> Dictionary:
	var seat_states := {}
	var rematch := {}
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		var st: Dictionary = seat.to_state(_now)
		if is_coop() or not seat.roster.is_empty():
			st["roster"] = seat.roster.duplicate()
		seat_states[seat_name] = st
		rematch[seat_name] = seat.rematch
	# AI 伪席位：不占邀请位、不参与准备 / 重赛投票，始终视为已加入、在线、已准备；
	# roster / profile 开战前为 [] / ""（对手每场开战时才生成），开战后为本场阵容
	for b in bots:
		var bot: Dictionary = b
		seat_states[str(bot["side"])] = {
			"joined": true, "connected": true, "ready": true, "side": bot["side"], "team": bot["team"],
			"is_host": false, "pauses_used": 0, "grace_left": 0.0, "bot": true,
			"roster": (bot["roster"] as Array).duplicate(), "profile": str(bot["profile"]),
		}
	var d := {
		"room_id": room_id,
		"mode": mode,
		"state": state,
		"protocol_version": int(config.get("protocol_version", 6)),
		"difficulty": difficulty,
		"encounter": public_encounter(),
		"match_seq": match_seq,
		"seats": seat_states,
		"paused": paused,
		"pause_seat": pause_seat,
		"grace_left": snappedf(maxf(0.0, grace_left), 0.01) if paused else 0.0,
		"result": result.duplicate(true),
		"rematch": rematch,
		"next_opponents": _public_next_opponents() if is_coop() and state == "finished" else [],
		"selected_next_opponent": selected_next_opponent if is_coop() and state == "finished" else "",
		"draining": draining,
	}
	if state == "countdown":
		d["countdown_left"] = snappedf(maxf(0.0, countdown_left), 0.01)
	if state == "planning":
		d["planning_left"] = snappedf(maxf(0.0, planning_left), 0.01)
	if is_coop():
		d["coop_round"] = coop_round
		d["coop_outcomes"] = coop_outcomes.duplicate()
		d["coop_survivor"] = coop_survivor
	if state == "closed":
		d["close_reason"] = close_reason
	return d


# ---------------------------------------------------------------- 连接

# hello 鉴权成功后挂上连接：发 welcome；战斗中补发 start 与完整快照；若是暂停方回来则恢复
func attach(seat_name: String, conn, now: float, caps: Array = []) -> void:
	var seat: Seat = seats[seat_name]
	_now = now
	var old = seat.conn
	seat.conn = conn
	seat.caps = [LANE_CAP] if caps.has(LANE_CAP) else []
	seat.connected = true
	seat.ever_connected = true
	seat.grace_deadline = -1.0
	seat.no_pause = false
	last_activity = now
	if old != null and old != conn:
		# 同一凭证新连接顶替旧连接（如刷新页面 / 双标签）；旧连接关闭时不会再触发断线逻辑
		old.close_with(CLOSE_REPLACED, "replaced")
	_log_info("seat_connected", {"seat": seat_name, "replaced": old != null and old != conn})
	# 暂停方回来：先恢复状态，使 welcome 中的 RoomState 已是恢复后的
	var resumed := false
	if state == "playing" and paused and pause_seat == seat_name:
		_resume_state(now)
		resumed = true
	conn.send({
		"t": "welcome", "seat": seat_name, "side": seat.side, "team": seat.team, "mode": mode,
		"room": room_state(), "last_seq": seat.last_seq,
	})
	if is_coop() and state == "both_joined" and _all_connected() and encounter.is_empty():
		_start_planning(now)
	if is_coop() and state == "playing" and not coop_runners.is_empty():
		# 重连的客户端已没有可信的本地对局：本线改由服务端推进
		_lane_fallback(seat_name, "reconnect", false)
		_send_start(seat)
		_send_snapshot(seat)
	elif state == "playing" and runner.has_sim():
		_send_start(seat)
		_send_snapshot(seat)
	elif state == "finished" and runner.has_sim():
		_send_snapshot(seat)
	if state == "finished" and _coop_results.has(seat_name):
		_send_coop_result(seat_name)
	if resumed:
		_announce_resumed(now)
	elif state == "playing" and paused:
		conn.send({"t": "paused", "seat": pause_seat, "grace_left": snappedf(maxf(0.0, grace_left), 0.01)})
	_broadcast_room()


# 连接断开（非主动 leave）
func on_conn_closed(conn, now: float) -> void:
	var seat_name := ""
	for n in seat_order:
		var s: Seat = seats[n]
		if s.conn == conn:
			seat_name = n
	if seat_name == "":
		return
	var seat: Seat = seats[seat_name]
	seat.conn = null
	_seat_offline(seat, now, "disconnect")


# 席位转为不在线（断线 / 被 /resume 顶替）
func _seat_offline(seat: Seat, now: float, why: String) -> void:
	_now = now
	seat.connected = false
	seat.offline_since = now
	# 票据有效期从断线时刻起算（在线期间不过期）
	seat.ticket_anchor = maxf(seat.ticket_anchor, now)
	_log_info("seat_disconnected", {"seat": seat.name, "state": state, "why": why})
	if state in PRE_GAME_STATES:
		# 不在线的席位不能保持准备；倒计时中断线取消倒计时；seat_connect_timeout 后释放席位（tick）
		seat.is_ready = false
		if state == "countdown" or state == "ready":
			_cancel_countdown(now, "disconnect")
	elif state == "playing":
		seat.grace_deadline = now + float(config.get("reconnect_grace", 30.0)) if not is_coop() or coop_active.has(seat.name) else -1.0
		if seat.grace_deadline >= 0.0:
			_maybe_pause(seat, now)
	elif state == "finished":
		# 离线席位不保留准备 / 重赛投票残留，回来后需重新投票
		seat.is_ready = false
		seat.rematch = false
	_broadcast_room()


# 任一席位断线 → 全场暂停（受每席位次数限制）。暂停次数用尽的席位不暂停，但宽限照常计时，到期该队判负。
func _maybe_pause(seat: Seat, now: float) -> void:
	if paused:
		return  # 已在为另一席位暂停；该席位回来后再轮到本席位
	if seat.no_pause:
		return
	var max_pauses := int(config.get("max_pauses_per_seat", 3))
	if seat.pauses_used >= max_pauses:
		_log_info("pause_skipped", {"seat": seat.name, "pauses_used": seat.pauses_used})
		return
	seat.pauses_used += 1
	paused = true
	pause_seat = seat.name
	grace_left = maxf(0.0, seat.grace_deadline - now)
	last_activity = now
	_log_info("battle_paused", {"seat": seat.name, "pauses_used": seat.pauses_used, "grace": snappedf(grace_left, 0.01)})
	for n in seat_order:
		if n != seat.name:
			_send(n, {"t": "paused", "seat": seat.name, "grace_left": snappedf(grace_left, 0.01)})


func _resume_state(now: float) -> void:
	_log_info("battle_resumed", {"seat": pause_seat})
	paused = false
	pause_seat = ""
	grace_left = 0.0
	last_activity = now


func _announce_resumed(now: float) -> void:
	for n in seat_order:
		_send(n, {"t": "resumed"})
	# 若还有其他席位不在线，轮到它暂停（受次数限制）
	for n in seat_order:
		var s: Seat = seats[n]
		if s.joined and not s.connected and s.grace_deadline >= 0.0:
			_maybe_pause(s, now)
			if paused:
				return


# ---------------------------------------------------------------- 消息

# 已鉴权连接上的一条消息：ws_server 已在解码前调用 admit_message 计入限流，
# 并已用 WsSchema 校验字段类型（类型不符的走 handle_bad_message，不会到这里）
func handle_message(seat_name: String, msg: Dictionary, now: float) -> void:
	var seat: Seat = seats[seat_name]
	if state == "closed":
		_send(seat_name, {"t": "error", "code": "room_closed", "reason": close_reason, "message": "Room is closed."})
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
		"ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping", "support":
			pass
		"lane":
			_on_lane_progress(seat, msg)
			return
		"hello":
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Already authenticated."})
			return
		_:
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Unknown message type."})
			return
	var seq := WsSchema.parse_seq(msg.get("seq", null))
	if seq < 1:
		_send(seat_name, {"t": "error", "code": "bad_message", "message": "Missing or invalid seq."})
		return
	if seq <= seat.last_seq:
		_replay_ack(seat, seq)
		return
	seat.last_seq = seq
	match t:
		"ready":
			_on_ready(seat, seq, msg, now)
		"play_card":
			_on_play_card(seat, seq, msg, now)
		"rematch":
			_on_rematch(seat, seq, now)
		"select_opponent":
			_on_select_opponent(seat, seq, msg, now)
		"team_ping":
			_on_team_ping(seat, seq, msg, now)
		"support":
			_on_support(seat, seq, msg, now)
		"set_difficulty":
			_on_set_difficulty(seat, seq, msg, now)
		"set_team":
			_on_set_team(seat, seq, msg, now)
		"leave":
			_commit_ack(seat, seq, true, "")
			leave(seat_name, now, "ws")


# 重放：不执行，只重发缓存的 ack（缓存外回 stale_seq）
func _replay_ack(seat: Seat, seq: int) -> void:
	var ls: LaneSync = lanes.get(seat.name)
	if ls != null and ls.queued_seqs.has(seq):
		return   # 本地对局排队中的出牌：生效时会回唯一一个 ack
	if seat.acks.has(seq):
		var cached: Dictionary = seat.acks[seq]
		_send(seat.name, cached.duplicate(true))
	else:
		_send(seat.name, {"t": "ack", "seq": seq, "ok": false, "reason": "stale_seq"})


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
				_replay_ack(seat, seq)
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
	if is_coop() and state == "both_joined" and encounter.is_empty() and _all_connected():
		_start_planning(now)
	var want: bool = v
	# v5：合作无资格门槛，v4 的 eligible 字段被忽略
	# 等待其他玩家（waiting_for_guest）时也可准备；全部席位加入、在线并准备后才倒计时
	if state != "waiting_for_guest" and state != "both_joined" and state != "planning" and state != "countdown":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if is_coop() and state != "planning" and state != "countdown":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	if seat.is_ready == want:
		return
	seat.is_ready = want
	_log_info("seat_ready", {"seat": seat.name, "ready": want})
	if state == "countdown" and not _all_ready():
		_cancel_countdown(now, "unready")
	elif (state == "both_joined" or state == "planning") and _all_ready():
		_set_state("ready", now, "all_ready")
		_start_countdown(now)
		return
	_broadcast_room()


# 全部席位已加入、在线并准备
func _all_ready() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.joined and s.connected and s.is_ready):
			return false
	return true


func _all_joined() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			return false
	return true


func _all_connected() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.joined and s.connected):
			return false
	return true


func _on_play_card(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if state != "playing":
		_commit_ack(seat, seq, false, "not_playing")
		return
	# 本地对局的出牌带明确的生效 tick：暂停 / 开场期间到达也照常排队（客户端可能在得知暂停之前已在本机打出）
	var local_lane := _lane_is_local(seat.name) and msg.has("tick")
	if paused and not local_lane:
		_commit_ack(seat, seq, false, "paused")
		return
	if intro_left > 0.0 and not local_lane:
		_commit_ack(seat, seq, false, "not_playing")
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
	# 只能以本席位 side 出牌：side 来自鉴权后的席位，不来自消息
	if is_coop() and (not coop_active.has(seat.name) or (coop_round == 2 and seat.name != coop_survivor)):
		_commit_ack(seat, seq, false, "spectating")
		return
	# 本地对局的出牌（带 tick）必须带本场 match_seq：上一场晚到的出牌不进入本场（无论本线是否已退回服务端模式）
	if is_coop() and msg.has("tick") and (not msg.has("match_seq") or int(msg["match_seq"]) != match_seq):
		_commit_ack(seat, seq, false, "not_playing")
		return
	if _lane_is_local(seat.name):
		_queue_lane_input(seat, seq, str(card_v), target, msg.get("tick", null))
		return
	var active_runner = _runner_for(seat.name) if is_coop() else runner
	var r: Dictionary = active_runner.try_play("player" if is_coop() else seat.side, str(card_v), target)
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


# 重赛须全部席位同意且在线；排空中不允许重赛
func _on_rematch(seat: Seat, seq: int, now: float) -> void:
	if state != "finished":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if draining:
		_commit_ack(seat, seq, false, "server_draining")
		return
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			_commit_ack(seat, seq, false, "opponent_left")
			return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	seat.rematch = true
	_log_info("rematch_requested", {"seat": seat.name})
	var all_in := true
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.rematch and s.connected):
			all_in = false
	if all_in:
		if is_coop():
			_start_planning(now)
		else:
			_start_countdown(now)
		return
	_broadcast_room()


func _on_select_opponent(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not is_coop() or state != "finished" or draining:
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if not seat.is_host:
		_commit_ack(seat, seq, false, "not_host")
		return
	var template_id := str(msg.get("template_id", ""))
	var found := false
	for candidate in next_opponents:
		if str(candidate.get("template_id", "")) == template_id:
			found = true
			break
	if not found:
		_commit_ack(seat, seq, false, "invalid_opponent")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	selected_next_opponent = template_id
	for n in seat_order:
		(seats[n] as Seat).rematch = false
	seat.rematch = true
	_broadcast_room()


func _on_team_ping(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if state != "playing" or mode == "1v1":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if now - seat.last_team_ping_at < 4.0:
		_commit_ack(seat, seq, false, "cooldown")
		return
	seat.last_team_ping_at = now
	_commit_ack(seat, seq, true, "")
	for n in seat_order:
		var teammate: Seat = seats[n]
		if teammate.team == seat.team and teammate.name != seat.name:
			_send(n, {"t": "team_ping", "seat": seat.name, "kind": str(msg.get("kind", ""))})


func _public_next_opponents() -> Array[Dictionary]:
	var result_list: Array[Dictionary] = []
	for candidate in next_opponents:
		result_list.append({"template_id": str(candidate.get("template_id", "")),
			"npc_name_key": str(candidate.get("npc_name_key", "")),
			"terrain": str(candidate.get("terrain", ""))})
	return result_list


func _roll_next_opponents() -> void:
	next_opponents.clear()
	selected_next_opponent = ""
	if catalog == null:
		return
	var avoid := last_template_id
	for _i in 2:
		var picked: Dictionary = {}
		for _attempt in 8:
			var roll: Dictionary = catalog.pick_encounter(difficulty, Secure.random_seed(), avoid)
			var roll_id := str(roll.get("template_id", ""))
			if _encounter_ok(roll) and roll_id != last_template_id and not next_opponents.any(func(c: Dictionary) -> bool: return str(c.get("template_id", "")) == roll_id):
				picked = roll
				break
		if picked.is_empty():
			break
		var id := str(picked.get("template_id", ""))
		next_opponents.append(picked)
		avoid = id


# coop_pve：房主改难度。开战前（waiting_for_guest / both_joined / countdown）与一场结束后（finished，换难度再来）可用；
# 难度变化时：两个真人席位取消准备与重赛投票，倒计时取消（回到 both_joined），上一场对手信息清空（encounter → null）。
# 难度不变：ack ok，不改任何状态。ack 拒绝原因：invalid_state（非 coop / 对战中 / 已关闭）、not_host、invalid_difficulty
func _on_set_difficulty(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not is_coop() or not (state in ["waiting_for_guest", "both_joined", "planning", "countdown", "finished"]):
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if not seat.is_host:
		_commit_ack(seat, seq, false, "not_host")
		return
	var v: Variant = msg.get("difficulty", null)
	if catalog == null or not catalog.has_difficulty(v):
		_commit_ack(seat, seq, false, "invalid_difficulty")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	var new_difficulty: String = v
	if new_difficulty == difficulty:
		return
	difficulty = new_difficulty
	if state == "finished":
		_roll_next_opponents()
	for n in seat_order:
		var s: Seat = seats[n]
		s.is_ready = false
		s.rematch = false
	_log_info("difficulty_changed", {"difficulty": difficulty})
	if state == "countdown":
		_cancel_countdown(now, "difficulty_changed")
	_clear_bots()
	if state == "planning":
		_start_planning(now)
	_broadcast_room()


# 席位赛前改队伍（本机编队变化）；本席位取消准备。ack 拒绝原因：invalid_state、invalid_team
func _on_set_team(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not PRE_GAME_STATES.has(state):
		_commit_ack(seat, seq, false, "invalid_state")
		return
	var checked: Dictionary = catalog.validate_team(msg.get("team", null)) if catalog != null else {"ok": false}
	if not bool(checked.get("ok", false)):
		_commit_ack(seat, seq, false, "invalid_team")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	var team: Array = checked["team"]
	if str(team) == str(seat.roster):
		return
	seat.roster = team.duplicate()
	seat.is_ready = false
	_log_info("team_changed", {"seat": seat.name})
	if state == "countdown":
		_cancel_countdown(now, "team_changed")
	_broadcast_room()


# 主动离开（WS leave 或 HTTP leave）：凭证与恢复票据作废；对战中视同本队立即弃权
func leave(seat_name: String, now: float, via: String) -> void:
	var seat: Seat = seats[seat_name]
	if not seat.joined or state == "closed":
		return
	_log_info("seat_left", {"seat": seat_name, "state": state, "via": via})
	var conn = seat.conn
	var team := seat.team
	match state:
		"waiting_for_guest", "both_joined", "planning", "ready", "countdown":
			# planning（合作准备阶段）同样是开战前：离开即让出席位，不必等掉线超时才释放
			seat.reset_session()
			_close_conn(conn, CLOSE_NORMAL, "left")
			if seat.is_host:
				close(now, "host_left")
				return
			# 非房主让出席位：同一邀请链接可再次占用；其余席位需对新阵容重新准备
			_vacate_pre_game(now, "seat_left")
			_broadcast_room()
			return
		"playing":
			seat.reset_session()
			_close_conn(conn, CLOSE_NORMAL, "left")
			_forfeit(team, seat_name, now, "left")
			return
		"finished":
			seat.reset_session()
	_close_conn(conn, CLOSE_NORMAL, "left")
	var any_joined := false
	for n in seat_order:
		var s: Seat = seats[n]
		any_joined = any_joined or s.joined
	if state == "finished" and not any_joined:
		close(now, "all_left")
		return
	_broadcast_room()


# 开战前有席位空出：取消所有准备与倒计时，回到 waiting_for_guest
func _vacate_pre_game(now: float, reason: String) -> void:
	for n in seat_order:
		var s: Seat = seats[n]
		s.is_ready = false
	runner.discard()
	coop_runners.clear()
	_pending_encounter = {}
	if is_coop():
		_clear_bots()
	planning_left = 0.0
	planning_deadline = 0.0
	countdown_left = 0.0
	_set_state("waiting_for_guest", now, reason)


func _close_conn(conn, code: int, reason: String) -> void:
	if conn != null:
		conn.close_with(code, reason)


# ---------------------------------------------------------------- 排空

# 进入排空：未开战的房间关闭（server_update）；finished 房间展示结果后关闭；playing 继续到结束
func on_drain(now: float) -> void:
	if state == "closed":
		return
	draining = true
	if state in PRE_GAME_STATES:
		close(now, "server_update")
		return
	if state == "finished":
		drain_close_at = now + float(config.get("drain_result_linger", 30.0))
	_broadcast_room()


func on_undrain(_t: float) -> void:
	if state == "closed":
		return
	draining = false
	drain_close_at = -1.0
	_broadcast_room()


func is_active_match() -> bool:
	return state == "playing" or state == "countdown"


# ---------------------------------------------------------------- 对局流程

func _start_planning(now: float) -> void:
	if not is_coop() or not _all_joined():
		return
	var picked: Dictionary = {}
	for candidate in next_opponents:
		if str(candidate.get("template_id", "")) == selected_next_opponent:
			picked = candidate.duplicate(true)
			break
	if picked.is_empty():
		picked = catalog.pick_encounter(difficulty, Secure.random_seed(), last_template_id) if catalog != null else {}
	if not _encounter_ok(picked):
		_encounter_failed(now)
		return
	_apply_encounter(picked)
	_pending_encounter = picked.duplicate(true)
	next_opponents.clear()
	selected_next_opponent = ""
	# 上一场的轮次 / 胜负 / 补赛者只属于上一场；不清掉的话准备阶段的 RoomState 仍带 coop_round 2，
	# 客户端会把上一场补赛的观战者当作"观战中"。
	coop_round = 0
	coop_outcomes.clear()
	coop_forfeits.clear()
	coop_survivor = ""
	planning_left = 60.0
	planning_deadline = now + 60.0
	for n in seat_order:
		(seats[n] as Seat).is_ready = false
	_set_state("planning", now, "opponents_revealed")
	_broadcast_room()


func _start_countdown(now: float) -> void:
	if is_coop():
		if not _encounter_ok(_pending_encounter):
			_encounter_failed(now)
			return
	else:
		var draw_seeds := {}
		for n in seat_order:
			var s: Seat = seats[n]
			draw_seeds[s.side] = Secure.random_seed()
		runner.prepare(Secure.random_seed(), draw_seeds, _build_match())
	result = {}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	for n in seat_order:
		var s: Seat = seats[n]
		s.rematch = false
		s.pauses_used = 0
		s.is_ready = true
		s.grace_deadline = -1.0
	countdown_left = float(config.get("countdown_seconds", 3.0))
	_set_state("countdown", now, "start")
	_broadcast_room()


# 开局前再确认一次：两个 AI 席位都有非空阵容（catalog 已校验为已知 creature），否则 B 队为空会让 A 队开局即胜
static func _encounter_ok(enc: Dictionary) -> bool:
	if enc.is_empty() or str(enc.get("template_id", "")).is_empty():
		return false
	var list: Variant = enc.get("bots", [])
	if not list is Array or (list as Array).size() != BOT_SIDES.size():
		return false
	for i in BOT_SIDES.size():
		var b: Variant = (list as Array)[i]
		if not b is Dictionary or str((b as Dictionary).get("side", "")) != BOT_SIDES[i]:
			return false
		var roster: Variant = (b as Dictionary).get("roster", [])
		if not roster is Array or (roster as Array).is_empty():
			return false
	return true


# 抽不出合格对手（内容异常）：不开局，取消准备 / 重赛投票，通知两个真人席位（error encounter_unavailable）
func _encounter_failed(now: float) -> void:
	_log_warn("encounter_unavailable", {"difficulty": difficulty})
	_pending_encounter = {}
	if is_coop():
		_clear_bots()
	for n in seat_order:
		var s: Seat = seats[n]
		s.is_ready = false
		s.rematch = false
	if state == "ready" or state == "countdown" or state == "planning":
		runner.discard()
		countdown_left = 0.0
		_set_state("both_joined", now, "encounter_unavailable")
	for n in seat_order:
		_send(n, {"t": "error", "code": "encounter_unavailable", "message": "No opponent could be generated for this difficulty."})
	_broadcast_room()


# PvP match 参数。合作模式通过 _prepare_coop_runner 构造两场独立 1v1。
func _build_match() -> Dictionary:
	if mode == "1v1" and (seats["s0"] as Seat).roster.is_empty() and (seats["s1"] as Seat).roster.is_empty():
		return {}
	var list: Array = []
	for n in seat_order:
		var s: Seat = seats[n]
		var entry := {"side": s.side, "team": s.team}
		if not s.roster.is_empty():
			entry["roster"] = s.roster.duplicate()
		list.append(entry)
	return {"mode": mode, "seats": list}


func _cancel_countdown(now: float, reason: String) -> void:
	runner.discard()
	countdown_left = 0.0
	if is_coop() and not _pending_encounter.is_empty():
		planning_left = maxf(10.0, planning_left)
		planning_deadline = now + planning_left
		_set_state("planning", now, reason)
	else:
		_pending_encounter = {}
		_set_state("both_joined", now, reason)


func _begin_battle(now: float) -> void:
	match_seq += 1
	_coop_results = {}
	_claims = {}
	if is_coop():
		last_template_id = str(encounter.get("template_id", ""))
		_issue_claims()
		coop_round = 1
		coop_outcomes.clear()
		coop_forfeits.clear()
		coop_survivor = ""
		coop_active = seat_order.duplicate()
		_retire_lanes()
		for n in seat_order:
			_prepare_coop_runner(n, 0 if n == "s0" else 1)
		_pending_encounter = {}
		intro_left = _coop_intro_seconds()
	_set_state("playing", now, "countdown_done")
	_snap_acc = 0.0
	var main_runner = _runner_for("s0") if is_coop() else runner
	var fields := {"mode": mode, "tick_rate": main_runner.tick_rate(), "config_version": main_runner.config_version(), "config_hash": main_runner.config_hash(), "match_seq": match_seq}
	if is_coop():
		fields["battle_id"] = battle_id
		fields["difficulty"] = match_difficulty()
		fields["template_id"] = last_template_id
	_log_info("battle_started", fields)
	_broadcast_room()
	for n in seat_order:
		var s: Seat = seats[n]
		if s.connected:
			_send_start(s)
			if not _lane_is_local(n):
				_send_snapshot(s)
	_flush_events()


# guests：决胜战时失败方的阵容，作为客串单位建在幸存者一侧，供失败方支援（docs/coop_duel_adventure.md）
func _prepare_coop_runner(seat_name: String, bot_index: int, guests: Array = []) -> void:
	var b: Dictionary = encounter["bots"][bot_index]
	var human: Seat = seats[seat_name]
	var bot_entry := {"side": "opponent", "team": "B", "roster": (b["roster"] as Array).duplicate()}
	for k in (b.get("seat_bonus", {}) as Dictionary):
		bot_entry[k] = b["seat_bonus"][k]
	var player_entry := {"side": "player", "team": "A", "roster": human.roster.duplicate()}
	if not guests.is_empty():
		player_entry["guests"] = guests.duplicate()
	var match_info := {"mode": "1v1", "seats": [player_entry, bot_entry]}
	var spec := CoopLane.make_spec(Secure.random_seed(), {"player": Secure.random_seed(), "opponent": Secure.random_seed()}, match_info,
		str(b.get("profile", "")), str(encounter.get("terrain", "")))
	var lane = BattleRunner.new(_coop_sim_factory)
	lane.prepare(int(spec["seed"]), spec["draw_seeds"], spec["match"])
	lane.enable_tactics("opponent", str(spec["profile"]))
	lane.apply_opening_terrain(str(spec["terrain"]), "opponent")
	coop_runners[seat_name] = lane
	var ls := LaneSync.new()
	ls.spec = spec
	ls.local = human.connected and human.caps.has(LANE_CAP) and lane.supports_local()
	lanes[seat_name] = ls


# ---------------------------------------------------------------- 合作本地对局

# 该席位正在本地运行自己的对局（补赛的观战者不算）
func _lane_is_local(seat_name: String) -> bool:
	var ls: LaneSync = lanes.get(seat_name)
	return ls != null and ls.local and coop_active.has(seat_name)


# 客户端进度 {tick, hash_tick?, hash?, over?}：只记录，推进在 tick() 中进行（同一帧先处理消息再推进，输入顺序不变）
func _on_lane_progress(seat: Seat, msg: Dictionary) -> void:
	if not is_coop() or state != "playing" or not _lane_is_local(seat.name):
		return
	# 上一场（如补赛前第一轮）的进度可能晚到：只认本场
	if not msg.has("match_seq") or int(msg["match_seq"]) != match_seq:
		return
	var ls: LaneSync = lanes[seat.name]
	var lane: BattleRunner = coop_runners[seat.name]
	if bool(msg.get("decline", false)):
		_lane_fallback(seat.name, "declined")
		return
	var t := int(msg["tick"])
	if t > ls.confirmed:
		ls.confirmed = t
	if msg.has("hash"):
		var ht := int(msg["hash_tick"])
		if ht >= lane.tick() and ht > ls.checked_through and ls.hashes.size() < LANE_MAX_HASHES:
			ls.hashes[ht] = str(msg["hash"])
	if bool(msg.get("over", false)) and ls.client_over_tick < 0:
		ls.client_over_tick = t


# 本地对局的出牌：客户端在推进到 tick 之后、推进到 tick+1 之前已生效；这里排队，本线到达该 tick 时同样生效后再回 ack。
func _queue_lane_input(seat: Seat, seq: int, card_id: String, target: Dictionary, tick_v: Variant) -> void:
	var ls: LaneSync = lanes[seat.name]
	var lane: BattleRunner = coop_runners[seat.name]
	var t := int(tick_v) if (tick_v is int or tick_v is float) else -1
	if t < lane.tick() or t > maxi(ls.confirmed, lane.tick()) + LANE_MAX_AHEAD or ls.input_count >= LANE_MAX_INPUTS:
		_commit_ack(seat, seq, false, "invalid_tick")
		_lane_fallback(seat.name, "late_input" if t >= 0 and t < lane.tick() else "bad_input")
		return
	if not ls.inputs.has(t):
		ls.inputs[t] = []
	(ls.inputs[t] as Array).append({"seq": seq, "card_id": card_id, "target": target})
	ls.input_count += 1
	ls.queued_seqs[seq] = true


# 按客户端进度逐 tick 推进本线：到达每个 tick 先比对指纹、再应用该 tick 的输入；不超过客户端进度，也不超过本线服务端时钟。
func _run_local_lane(seat_name: String) -> void:
	var ls: LaneSync = lanes[seat_name]
	var lane: BattleRunner = coop_runners[seat_name]
	var rate := maxi(1, lane.tick_rate())
	var clock_tick := int(ls.clock * float(rate))
	if ls.confirmed >= 0:
		var target := mini(mini(ls.confirmed, clock_tick + LANE_SLACK_TICKS), lane.tick() + LANE_MAX_STEPS)
		while true:
			var t := lane.tick()
			if ls.checked_through < t:
				ls.checked_through = t
				if ls.hashes.has(t):
					var expected := str(ls.hashes[t])
					ls.hashes.erase(t)
					if expected != lane.state_hash():
						_lane_fallback(seat_name, "desync")
						return
				_apply_lane_supports(seat_name, t)
			if not _apply_lane_inputs(seat_name, t):
				return
			if t >= target or lane.is_over():
				break
			lane.step_tick()
	if lane.is_over():
		return
	if ls.client_over_tick >= 0 and lane.tick() >= ls.client_over_tick:
		_lane_fallback(seat_name, "desync_end")
	elif clock_tick - ls.confirmed > int(LANE_MAX_LAG * float(rate)):
		# 按客户端进度判断落后（服务端自身卡顿后的分帧追赶不算客户端落后）
		_lane_fallback(seat_name, "lag")


func _apply_lane_inputs(seat_name: String, t: int) -> bool:
	var ls: LaneSync = lanes[seat_name]
	if not ls.inputs.has(t):
		return true
	var seat: Seat = seats[seat_name]
	var lane: BattleRunner = coop_runners[seat_name]
	var queued: Array = ls.inputs[t]
	ls.inputs.erase(t)
	ls.input_count -= queued.size()
	for i in queued.size():
		var item: Dictionary = queued[i]
		ls.queued_seqs.erase(int(item["seq"]))
		var r: Dictionary = lane.try_play("player", str(item["card_id"]), item["target"])
		_commit_ack(seat, int(item["seq"]), bool(r["ok"]), str(r["reason"]))
		if not bool(r["ok"]):
			# 客户端已当作打出：两边状态从这里分叉。同一 tick 剩下的出牌不再生效，各回一个 ack
			for rest in queued.slice(i + 1):
				ls.queued_seqs.erase(int(rest["seq"]))
				_commit_ack(seat, int(rest["seq"]), false, "not_playing")
			_lane_fallback(seat_name, "rejected_input")
			return false
	return true


# 决胜战支援（只给失败方）：{kind: shield | partner, unit_id?}。ack ok 表示已排期；能否生效由本线到达该 tick 时决定
#（确定性，服务端与幸存者客户端结果相同；不能生效时本线发 support_failed 事件）。本线在生效 tick 之前结束时，排期的支援随之作废、不再提示。
func _on_support(seat: Seat, seq: int, msg: Dictionary, _now: float) -> void:
	if not is_coop() or state != "playing" or coop_round != 2 or seat.name == coop_survivor:
		_commit_ack(seat, seq, false, "not_supporting")
		return
	if intro_left > 0.0 or paused:
		_commit_ack(seat, seq, false, "not_playing")
		return
	var lane: BattleRunner = coop_runners.get(coop_survivor)
	if lane == null or not coop_active.has(coop_survivor) or lane.is_over() or not lane.sim.has_method("can_support"):
		_commit_ack(seat, seq, false, "not_supporting")
		return
	var kind := str(msg.get("kind", ""))
	var unit_id := str(msg.get("unit_id", ""))
	var check: Dictionary = lane.sim.can_support("player", kind, unit_id)
	if not bool(check["ok"]):
		_commit_ack(seat, seq, false, str(check["reason"]))
		return
	var ls: LaneSync = lanes.get(coop_survivor)
	if ls != null and ls.local:
		if ls.support_count >= SUPPORT_MAX_QUEUED:
			_commit_ack(seat, seq, false, "rate_limited")
			return
		var rate := maxi(1, lane.tick_rate())
		var t := maxi(maxi(ls.confirmed, lane.tick()), int(ls.clock * float(rate))) + SUPPORT_LEAD_TICKS
		if not ls.supports.has(t):
			ls.supports[t] = []
		(ls.supports[t] as Array).append({"kind": kind, "unit_id": unit_id})
		ls.support_count += 1
		_commit_ack(seat, seq, true, "")
		_send(coop_survivor, {"t": "lane_support", "tick": t, "kind": kind, "unit_id": unit_id, "match_seq": match_seq})
		return
	lane.sim.play_support("player", kind, unit_id)
	_commit_ack(seat, seq, true, "")
	_flush_events()


func _apply_lane_supports(seat_name: String, t: int) -> void:
	var ls: LaneSync = lanes[seat_name]
	if not ls.supports.has(t):
		return
	var lane: BattleRunner = coop_runners[seat_name]
	for item in ls.supports[t]:
		lane.sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
	ls.support_count -= (ls.supports[t] as Array).size()
	ls.supports.erase(t)


# 本线不再重放时，排队中的出牌各回一个 ack（不生效）
func _drop_lane_inputs(seat_name: String) -> void:
	var ls: LaneSync = lanes.get(seat_name)
	if ls == null:
		return
	var seat: Seat = seats[seat_name]
	var ticks := ls.inputs.keys()
	ticks.sort()
	for t in ticks:
		for item in ls.inputs[t]:
			_commit_ack(seat, int(item["seq"]), false, "not_playing")
	ls.inputs.clear()
	ls.input_count = 0
	ls.queued_seqs.clear()


func _retire_lanes() -> void:
	for n in lanes:
		_drop_lane_inputs(str(n))
	lanes.clear()


# 退回服务端权威：此后本线按真实时间推进，事件与快照照常发给该席位。notify = false 时由调用方随后补发 start + 快照（重连）。
func _lane_fallback(seat_name: String, reason: String, notify: bool = true) -> void:
	var ls: LaneSync = lanes.get(seat_name)
	if ls == null or not ls.local:
		return
	# 已排队的支援改为立即在服务端生效（客户端此后按快照显示）。先于下面的 flush：这些事件已包含在随后的快照里，不再发给本席位
	var support_ticks := ls.supports.keys()
	support_ticks.sort()
	for t in support_ticks:
		for item in ls.supports[t]:
			(coop_runners[seat_name] as BattleRunner).sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
	ls.supports.clear()
	ls.support_count = 0
	# 先把本线已重放出的事件发给其他观看者（本席位仍按本地跳过），否则这些事件会在快照之后再发给本席位一次
	_flush_events()
	ls.local = false
	var seat: Seat = seats[seat_name]
	_drop_lane_inputs(seat_name)
	ls.hashes.clear()
	var lane: BattleRunner = coop_runners.get(seat_name)
	_log_info("coop_lane_fallback", {"seat": seat_name, "reason": reason, "tick": lane.tick() if lane != null else -1, "match_seq": match_seq})
	if notify and seat.connected:
		_send(seat_name, {"t": "lane_mode", "mode": "server", "reason": reason, "match_seq": match_seq})
		_send_snapshot(seat)


func _coop_intro_seconds() -> float:
	return clampf(float(config.get("coop_intro_seconds", 0.0)), 0.0, 10.0)


func _runner_for(seat_name: String):
	if not is_coop():
		return runner
	var viewed := coop_survivor if coop_round == 2 else seat_name
	return coop_runners.get(viewed, runner)


# 本场（playing / finished）的难度：以开战时抽取对手所用的难度为准（finished 后房主可能已改下一场的难度）
func match_difficulty() -> String:
	return str(encounter.get("difficulty", difficulty))


# coop_pve 开战：新 battle_id；每个真人席位一个 claim_token（32 字节 CSPRNG），持久化只存 SHA-256。
# 明文只在本房间内存中保留到房间关闭，用于本席位重连时在 start / coop_result 中补发（只发给本席位）。
func _issue_claims() -> void:
	battle_id = Secure.random_hex(16)
	for n in seat_order:
		var s: Seat = seats[n]
		var token := Secure.random_hex(32)
		_claims[n] = {"digest": Secure.sha256(token), "token": token, "side": s.side}


# 弃权：loser_team 判负（宽限到期 why = "disconnected" / 主动离开 why = "left"）
func _forfeit(loser_team: String, loser_seat: String, now: float, why: String = "disconnected") -> void:
	if is_coop():
		if not coop_active.has(loser_seat):
			(seats[loser_seat] as Seat).grace_deadline = -1.0
			return
		coop_forfeits[loser_seat] = why
		paused = false
		pause_seat = ""
		grace_left = 0.0
		if coop_round == 2 and loser_seat == coop_survivor:
			result = {"winner_team": "B", "winner_side": "B", "reason": "forfeit", "forfeit_seat": loser_seat}
			_finish(now, loser_seat, why)
			return
		coop_outcomes[loser_seat] = "lose"
		coop_active.erase(loser_seat)
		_drop_lane_inputs(loser_seat)
		_check_coop_round(now, loser_seat, why)
		return
	var winner_team := "B" if loser_team == "A" else "A"
	result = {"winner_team": winner_team, "winner_side": _winner_side_for_team(winner_team), "reason": "forfeit", "forfeit_seat": loser_seat}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	_finish(now, loser_seat, why)


# 兼容字段 winner_side：1v1 为获胜席位的 side；2v2 等于 winner_team（与核心 winner 一致）
func _winner_side_for_team(team: String) -> String:
	if mode != "1v1" or team == "draw":
		return team
	for n in seat_order:
		var s: Seat = seats[n]
		if s.team == team:
			return s.side
	return ""


func _check_battle_over(now: float) -> void:
	if is_coop():
		for n in coop_active.duplicate():
			var lane = coop_runners.get(n)
			if lane == null or not lane.is_over():
				continue
			_send_snapshot(seats[n])
			if coop_round == 2:
				result = {"winner_team": "A" if lane.winner_team() == "A" else "B", "winner_side": lane.winner(), "reason": lane.end_reason()}
				_finish(now)
				return
			coop_outcomes[n] = "win" if lane.winner_team() == "A" else "lose"
			coop_active.erase(n)
			_drop_lane_inputs(n)
			_broadcast_room()
		_check_coop_round(now)
		return
	if state != "playing" or not runner.is_over():
		return
	var w: String = runner.winner()
	var wt: String = runner.winner_team()
	result = {"winner_team": wt, "winner_side": w, "reason": runner.end_reason()}
	for n in seat_order:
		var s: Seat = seats[n]
		if s.connected:
			_send_snapshot(s)
	_finish(now)


# 第一轮与补赛的胜负推进规则另有离线副本 tests/coop_duel_proxy.gd 的 play()（平衡统计用，由 tests/test_coop_balance.gd 断言）；
# 改这里或 _check_battle_over 的推进 / 结果 reason 时须同步该文件。
func _check_coop_round(now: float, forfeit_seat: String = "", forfeit_why: String = "") -> void:
	if state != "playing" or coop_round != 1 or not coop_active.is_empty():
		return
	var a := str(coop_outcomes.get("s0", "lose"))
	var b := str(coop_outcomes.get("s1", "lose"))
	if a == b:
		var both_timed := (coop_runners["s0"] as BattleRunner).end_reason() == "time_limit" and (coop_runners["s1"] as BattleRunner).end_reason() == "time_limit"
		var final_reason := "forfeit" if not coop_forfeits.is_empty() else ("time_limit" if both_timed else "knockout")
		result = {"winner_team": "A" if a == "win" else "B", "winner_side": "A" if a == "win" else "B", "reason": final_reason}
		if not coop_forfeits.is_empty():
			result["forfeit_seat"] = str(coop_forfeits.keys()[0])
		_finish(now, forfeit_seat, forfeit_why)
		return
	coop_survivor = "s0" if a == "win" else "s1"
	coop_round = 2
	coop_active = [coop_survivor]
	_retire_lanes()
	# The other trainer takes the defeated partner's lane as a fresh 1v1.
	var loser := "s1" if coop_survivor == "s0" else "s0"
	_prepare_coop_runner(coop_survivor, 1 if coop_survivor == "s0" else 0, (seats[loser] as Seat).roster)
	match_seq += 1
	intro_left = _coop_intro_seconds()
	_snap_acc = 0.0
	_broadcast_room()
	for n in seat_order:
		var s: Seat = seats[n]
		if s.connected:
			_send_start(s)
			if not _lane_is_local(n):
				_send_snapshot(s)
	_flush_events()


func _finish(now: float, forfeit_seat: String = "", forfeit_why: String = "") -> void:
	# coop_pve：按结束瞬间的在线状态判定各席位 reason（先于下面清理离线席位的准备状态）
	if is_coop():
		for n in lanes:
			_drop_lane_inputs(str(n))
		_record_coop_results(forfeit_seat, forfeit_why)
		_roll_next_opponents()
	for n in seat_order:
		var s: Seat = seats[n]
		s.rematch = false
		s.grace_deadline = -1.0
		if not s.connected:
			s.is_ready = false
	if draining:
		drain_close_at = now + float(config.get("drain_result_linger", 30.0))
	_set_state("finished", now, str(result.get("reason", "")))
	var final_runner = _runner_for("s0") if is_coop() else runner
	_log_info("battle_finished", {"winner_team": result.get("winner_team", ""), "reason": result.get("reason", ""), "tick": final_runner.tick(), "match_seq": match_seq, "battle_id": battle_id})
	_broadcast_room()
	for n in seat_order:
		if _coop_results.has(n):
			_send_coop_result(n)


# 各真人席位的 coop_result（docs/v5_contract.md 第 5 节）：
# {room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable, finished_at_utc}
# reason（本席位视角）：knockout / time_limit（结束时在线、完成了战斗）；left（本席位主动离开判负）；
# disconnected（本席位断线宽限到期判负，或结束时不在线——不让 AI 替掉线玩家赢关）；
# teammate_forfeit（队友离开 / 断线导致本队判负）；aborted（服务端关闭导致对局中止，winner_team = "none"）。
# rewardable = winner_team == "A" 且 reason 为 knockout / time_limit（A 队胜且该席位正常打完；无资格门槛）。
# difficulty / template_id 为本场开战时的难度与对手模板（客户端按 difficulty 计品质分）。
# 结果原子写入 results_store（以 claim_token 的 SHA-256 为键），再经 WS 发给在线席位（只带本席位 claim_token）。
func _record_coop_results(forfeit_seat: String, forfeit_why: String) -> void:
	if _claims.is_empty():
		return
	var wt := str(result.get("winner_team", ""))
	var battle_reason := str(result.get("reason", ""))
	var finished_unix: float = results_store.now_unix() if results_store != null else Time.get_unix_time_from_system()
	var finished_at := Time.get_datetime_string_from_unix_time(int(floor(finished_unix)), false) + "Z"
	var entries: Array = []
	for n in seat_order:
		if not _claims.has(n):
			continue
		var claim: Dictionary = _claims[n]
		var s: Seat = seats[n]
		var seat_reason := battle_reason
		if battle_reason == "aborted":
			seat_reason = "aborted"
		elif is_coop() and coop_forfeits.has(n):
			seat_reason = str(coop_forfeits[n])
		elif n == forfeit_seat:
			seat_reason = forfeit_why if not forfeit_why.is_empty() else "disconnected"
		elif is_coop() and battle_reason == "forfeit":
			seat_reason = "disconnected" if not s.connected else "knockout"
		elif battle_reason == "forfeit":
			seat_reason = "teammate_forfeit" if s.team == _team_of_seat(forfeit_seat) else "opponent_forfeit"
		elif not s.connected:
			seat_reason = "disconnected"
		var completed := seat_reason == "knockout" or seat_reason == "time_limit"
		var res := {
			"room_id": room_id, "battle_id": battle_id, "match_seq": match_seq,
			"difficulty": match_difficulty(), "template_id": str(encounter.get("template_id", "")),
			"winner_team": wt, "seat": n, "side": str(claim["side"]), "reason": seat_reason,
			"battle_reason": battle_reason,
			"rewardable": wt == "A" and completed,
			"finished_at_utc": finished_at,
		}
		_coop_results[n] = res
		entries.append({"digest": claim["digest"], "result": res})
	var saved := true
	if results_store != null:
		saved = results_store.put_many(entries)
	_log_info("coop_result_recorded", {"battle_id": battle_id, "difficulty": match_difficulty(), "template_id": str(encounter.get("template_id", "")), "winner_team": wt, "reason": battle_reason, "seats": entries.size(), "persisted": saved})


func _team_of_seat(seat_name: String) -> String:
	if seats.has(seat_name):
		return (seats[seat_name] as Seat).team
	return ""


func _send_coop_result(seat_name: String) -> void:
	var claim: Dictionary = _claims.get(seat_name, {})
	var res: Dictionary = _coop_results.get(seat_name, {})
	if claim.is_empty() or res.is_empty():
		return
	_send(seat_name, {"t": "coop_result", "result": res.duplicate(true), "claim_token": str(claim["token"])})


func close(now: float, reason: String) -> void:
	if state == "closed":
		return
	# coop_pve 对局进行中被关闭（如进程退出）：记下 aborted 结果，客户端据此清除待结算凭据（不发奖）
	if is_coop() and state == "playing":
		result = {"winner_team": "none", "winner_side": "none", "reason": "aborted"}
		_record_coop_results("", "")
		for n in seat_order:
			_send_coop_result(n)
	close_reason = reason
	closed_at = now
	paused = false
	pause_seat = ""
	grace_left = 0.0
	drain_close_at = -1.0
	runner.discard()
	coop_runners.clear()
	_set_state("closed", now, reason)
	for n in seat_order:
		var s: Seat = seats[n]
		# 房间结束即撤销恢复票据（会话凭证保留到清除前，用于 GET 房间查看 closed 状态）
		s.ticket_digest = PackedByteArray()
		if s.conn != null:
			s.conn.send({"t": "room", "room": room_state()})
			s.conn.send({"t": "error", "code": "room_closed", "reason": reason, "message": "Room is closed."})
			s.conn.close_with(CLOSE_NORMAL, "room_closed")
			s.conn = null
		s.connected = false
	# 房间结束后不再需要补发：清除内存中的 claim_token 明文（持久化记录只有摘要）
	for n in _claims:
		(_claims[n] as Dictionary)["token"] = ""


# 每帧调用：倒计时、战斗推进、暂停宽限、席位释放、空闲超时、排空关闭
func tick(delta: float, now: float) -> void:
	_now = now
	var idle := float(config.get("room_idle_timeout", 600.0))
	match state:
		"planning":
			if _release_offline_seats(now):
				return
			if _all_connected():
				planning_left = maxf(0.0, planning_deadline - now)
				if planning_left <= 0.0:
					for n in seat_order:
						(seats[n] as Seat).is_ready = true
					_start_countdown(now)
			else:
				planning_deadline += delta
				if now - last_activity > idle:
					close(now, "idle_timeout")
		"countdown":
			countdown_left -= delta
			if countdown_left <= 0.0:
				countdown_left = 0.0
				# 倒计时结束时有席位不在线：取消开局回到 both_joined（不进入暂停），不在线席位取消准备
				if not _all_connected():
					for n in seat_order:
						var s: Seat = seats[n]
						if not s.connected:
							s.is_ready = false
					_cancel_countdown(now, "seat_offline")
					_broadcast_room()
				else:
					_begin_battle(now)
		"playing":
			# 宽限到期（暂停中的席位，或暂停次数用尽的离线席位）→ 该席位所在队伍判负；多个同时到期取最早的
			var expired: Seat = null
			for n in seat_order:
				var s: Seat = seats[n]
				if s.joined and not s.connected and s.grace_deadline >= 0.0 and now >= s.grace_deadline:
					if expired == null or s.grace_deadline < expired.grace_deadline:
						expired = s
			if expired != null:
				_log_info("grace_expired", {"seat": expired.name, "team": expired.team})
				_forfeit(expired.team, expired.name, now, "disconnected")
				return
			if paused:
				var ps: Seat = seats[pause_seat]
				grace_left = maxf(0.0, ps.grace_deadline - now)
				return
			if intro_left > 0.0:
				intro_left = maxf(0.0, intro_left - delta)
				return
			if is_coop():
				for n in coop_active.duplicate():
					var ls: LaneSync = lanes.get(n)
					if ls != null and ls.local:
						ls.clock += delta
						_run_local_lane(n)
					else:
						(coop_runners[n] as BattleRunner).advance(delta)
			else:
				runner.advance(delta)
			_flush_events()
			_check_battle_over(now)
			if state != "playing":
				return
			var hz := 8.0 if is_coop() else maxf(1.0, float(config.get("snapshot_hz", 15)))
			_snap_acc += delta
			if _snap_acc >= 1.0 / hz:
				_snap_acc = fmod(_snap_acc, 1.0 / hz)
				for n in seat_order:
					var s: Seat = seats[n]
					if s.connected and not _lane_is_local(n):
						_send_snapshot(s)
		"waiting_for_guest", "both_joined":
			if _release_offline_seats(now):
				return
			if now - last_activity > idle:
				close(now, "idle_timeout")
		"finished":
			if draining and drain_close_at >= 0.0 and now >= drain_close_at:
				close(now, "server_update")
			elif now - last_activity > idle:
				close(now, "idle_timeout")


# 等待室中 seat_connect_timeout 秒内不在线（从未连上，或断线后未回来）的席位：
# 房主 → 房间关闭；其他席位 → 释放（凭证与票据作废、回到 waiting_for_guest、同一邀请可再加入）。
# 返回 true 表示房间已关闭。
func _release_offline_seats(now: float) -> bool:
	var timeout := float(config.get("seat_connect_timeout", 60.0))
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined or s.connected or now - s.offline_since <= timeout:
			continue
		if s.is_host:
			close(now, "host_never_connected" if not s.ever_connected else "host_left")
			return true
		_release_seat(s, now, "guest_never_connected" if not s.ever_connected else "seat_disconnected")
	return false


func _release_seat(seat: Seat, now: float, reason: String) -> void:
	_log_info("seat_released", {"seat": seat.name, "reason": reason})
	_close_conn(seat.conn, CLOSE_NORMAL, "seat_released")
	seat.reset_session()
	_vacate_pre_game(now, reason)
	_broadcast_room()


# ---------------------------------------------------------------- 发送

func _flush_events() -> void:
	if is_coop():
		for lane_name in coop_active:
			var lane: BattleRunner = coop_runners[lane_name]
			var raw_lane: Array = lane.drain()
			if raw_lane.is_empty():
				continue
			for n in seat_order:
				if _runner_for(n) != lane or not (seats[n] as Seat).connected or _lane_is_local(n):
					continue
				var filtered_lane := BattleRunner.filter_events(raw_lane, "" if coop_round == 2 and n != coop_survivor else "player")
				for g in BattleRunner.group_by_tick(filtered_lane, lane.tick()):
					_send(n, {"t": "events", "tick": g["tick"], "events": g["events"]})
		return
	var raw: Array = runner.drain()
	if raw.is_empty():
		return
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.connected:
			continue
		var filtered := BattleRunner.filter_events(raw, s.side)
		for g in BattleRunner.group_by_tick(filtered, runner.tick()):
			var group: Dictionary = g
			_send(n, {"t": "events", "tick": group["tick"], "events": group["events"]})


# start：所有模式带 match_seq；coop_pve 另带 battle_id、本席位的 claim_token（只发给本席位）、difficulty 与 encounter
func _send_start(seat: Seat) -> void:
	var active_runner = _runner_for(seat.name)
	var msg := {"t": "start", "seed_hidden": true, "config_version": active_runner.config_version(), "tick_rate": active_runner.tick_rate(), "mode": mode, "match_seq": match_seq}
	var chash: String = active_runner.config_hash()
	if chash != "":
		msg["config_hash"] = chash
	if is_coop():
		msg["battle_mode"] = "1v1"
		msg["battle_side"] = "player"
		msg["coop_round"] = coop_round
		msg["spectating"] = coop_round == 2 and seat.name != coop_survivor
		msg["difficulty"] = match_difficulty()
		msg["encounter"] = public_encounter()
		msg["battle_id"] = battle_id
		msg["intro_left"] = snappedf(intro_left, 0.01)
		if _lane_is_local(seat.name):
			msg["lane"] = CoopLane.to_wire((lanes[seat.name] as LaneSync).spec)
		var claim: Dictionary = _claims.get(seat.name, {})
		msg["claim_token"] = str(claim.get("token", ""))
	_send(seat.name, msg)


func _send_snapshot(seat: Seat) -> void:
	var active_runner = _runner_for(seat.name)
	var view_side := "" if is_coop() and coop_round == 2 and seat.name != coop_survivor else ("player" if is_coop() else seat.side)
	_send(seat.name, {"t": "snapshot", "tick": active_runner.tick(), "state": active_runner.snapshot_for(view_side)})


func _broadcast_room() -> void:
	var rs := room_state()
	for n in seat_order:
		_send(n, {"t": "room", "room": rs})


func _send(seat_name: String, msg: Dictionary) -> void:
	var seat: Seat = seats[seat_name]
	if seat.conn != null:
		seat.conn.send(msg)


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
