extends RefCounted

# 战斗模拟核心（v4）：固定步长推进、伤害/倒地/胜负、手牌与精灵球（委托 card_rules）、
# 三人队伍与助战伙伴、进化、状态效果、非追踪投射物、专属绝招预警与结算（手动 / 自动共用）、
# 护盾、地形（由技能触发）、补给木桶、事件队列与快照。
# v4 席位（side）/ 队伍（team）模型：1v1 席位 player（A）/ opponent（B）；2v2 席位 a1、a2（A）与 b1、b2（B）。
# 资源、手牌、绝招、主战、伙伴按席位独立；伙伴每队最多 1 只；同队不互伤；一队所有席位全灭判负。
# 不依赖任何 Node / 场景树 / 贴图 / 输入 / 网络，可 headless 运行；服务端与单人共用。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const CardRules := preload("res://scripts/battle/card_rules.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")

# 1v1 席位（旧版默认）与 2v2 席位，顺序即 sides 的固定顺序（事件 / 结算顺序依赖它，保证确定性）。
const SIDES: Array[String] = ["player", "opponent"]
const SIDES_2V2: Array[String] = ["a1", "a2", "b1", "b2"]
const TEAM_IDS: Array[String] = ["A", "B"]
const MODES: Array[String] = ["1v1", "2v2"]
# 单次 advance 最多补的 tick 数，防止卡顿后追帧爆炸。
const MAX_CATCHUP_STEPS := 10
# 浮点累减的残差容差：低于此值的剩余时间视为 0，避免计时多出 1 tick
const TIME_EPSILON := 0.000001
# 近战结算时允许目标比出手时稍远（前摇期间目标可能移动）。
const MELEE_REACH_TOLERANCE := 1.5
# 木桶刷新点与在场单位、其他木桶的最小间隙（像素，在双方半径之外）；找不到位置时多少秒后重试。
const BARREL_UNIT_GAP := 24.0
const BARREL_SPAWN_ATTEMPTS := 16
const BARREL_RETRY_SECONDS := 1.0

var config
var arena
# 席位顺序、模式与席位 → 队伍（构造时确定；load_snapshot 可按快照重建）
var sides: Array[String] = ["player", "opponent"]
var mode: String = "1v1"
var side_teams: Dictionary = {}     # side -> "A" | "B"
# 构造时 match 的校验问题（空 = 无问题）；回落处理见 _setup_match。
var match_issues: Array[String] = []
# 为 false 时 match 校验问题只记入 match_issues、不 push_error / push_warning（测试非法输入用）。
static var report_match_issues: bool = true
# 随机流（N2：隐藏信息不可由公开量推算）：
# - rng：公开流，只用于伤害浮动、单位 AI 决策层走位与木桶刷新 / 奖励，其输出体现在公开快照 / 事件里。
# - draw_rng[side]：每方独立的抽牌流，输出只决定该方手牌内容，不影响任何公开随机数。
# 三条流的种子都在构造时确定，且都不进入快照。
var rng := RandomNumberGenerator.new()
var draw_rng: Dictionary = {}       # side -> RandomNumberGenerator
var rules                           # CardRules：精灵球、手牌、绝招蓄力
var tick_rate: int = 30
var tick_delta: float = 1.0 / 30.0
var tick: int = 0
var elapsed: float = 0.0
var units: Dictionary = {}          # unit_id -> BattleUnit
var teams: Dictionary = {}          # side -> Array[String]（roster 顺序）
var active: Dictionary = {}         # side -> unit_id，无在场单位为 ""
var partner: Dictionary = {}        # side -> 助战伙伴 unit_id 或 ""
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
# Dictionary: id, move_id, owner_id, side, position, velocity, travel_left（+ 内部 target_id、ended）
var projectiles: Array = []
# Dictionary: id, unit_id, side, move_id, shape, center, origin, direction, radius, length, width, time_left, windup
var telegraphs: Array = []
# Dictionary: id, position, hp, max_hp, state("warning"|"landed"), time_left
var barrels: Array = []
var is_over: bool = false
# 1v1：获胜席位（player / opponent / draw）；2v2：等于 winner_team
var winner: String = ""
var winner_team: String = ""        # "A" | "B" | "draw"，未结束为 ""
var end_reason: String = ""

var _events: Array = []
var _accumulator: float = 0.0
var _next_projectile_id: int = 1
var _next_telegraph_id: int = 1
var _next_barrel_id: int = 1
var _barrel_timer: float = 0.0
var _unit_ai
var _tactics: Dictionary = {}           # side -> TacticsAI
var _tactics_enabled: Dictionary = {}   # side -> bool
var _tactics_profile: Dictionary = {}   # side -> profile id
var _prev_positions: Dictionary = {}    # unit_id -> 上一 tick 结束时的位置


# draw_seeds：可选 {side: int}。服务端应为每个席位传入独立的 64 位密码学随机种子；缺省的席位用主种子派生
#（单人 / 测试，保持确定性）。所有种子都经 SHA-256 加域分隔标签派生：已知公开流种子推不出主种子，
# 也就推不出抽牌流种子。
# p_match：空 = 旧版 1v1（席位 player / opponent，阵容取 config.teams）。否则
#   {"mode": "1v1" | "2v2", "seats": [{"side", "team", "roster": [creature id ×3]}, …]}；
# 缺少的席位用 default_roster（config.room_rosters → config.teams）补齐。
func _init(p_config = null, rng_seed: int = 1, draw_seeds: Dictionary = {}, p_match: Dictionary = {}) -> void:
	config = p_config if p_config != null else BattleConfig.load_default()
	var rosters := _setup_match(p_match)
	rng.seed = derive_seed(rng_seed, "public")
	for side in sides:
		var r := RandomNumberGenerator.new()
		var src: Variant = draw_seeds.get(side)
		if typeof(src) == TYPE_INT:
			r.seed = derive_seed(int(src), "draw:" + side)
		else:
			if src != null:
				push_error("BattleSim: draw_seeds.%s must be int, got %s; falling back to master seed" % [side, type_string(typeof(src))])
			r.seed = derive_seed(rng_seed, "draw:" + side)
		draw_rng[side] = r
	tick_rate = maxi(1, config.get_int("sim", "tick_rate", 30))
	tick_delta = 1.0 / float(tick_rate)
	arena = BattleArena.new()
	arena.setup(config.section("arena"))
	for side in sides:
		arena.set_side_flipped(side, team_of(side) == "B")
	rules = CardRules.new()
	rules.setup(self)
	_unit_ai = UnitAI.new()
	for side in sides:
		_tactics[side] = TacticsAI.new(side)
		_tactics_profile[side] = "default"
		# 旧版 1v1：player 关、opponent 按 tactics.opponent_enabled；2v2 默认全关，由调用方 set_tactics 开启
		_tactics_enabled[side] = false
	if mode == "1v1":
		_tactics_enabled["opponent"] = bool(config.section("tactics").get("opponent_enabled", true))
	for side in sides:
		active[side] = ""
		partner[side] = ""
		var roster: Array[String] = []
		var slot := 0
		for creature_id in rosters.get(side, []):
			var cid := String(creature_id)
			var u := BattleUnit.new()
			u.setup("%s_%d" % [side, slot], side, slot, cid, config.creature(cid))
			u.team = team_of(side)
			u.facing = _forward(side)
			u.position = arena.clamp_to_bounds(arena.spawn_point(side), u.radius)
			units[u.id] = u
			_prev_positions[u.id] = u.position
			roster.append(u.id)
			slot += 1
		teams[side] = roster
	_emit("battle_started", {})
	for side in sides:
		var first := pick_swap_target(side, "")
		if first != "":
			_send_in(side, first)
	rules.deal_start_hands(self)
	# 开局就有一方无可用单位时直接结算
	_check_end()


# 解析 match：确定 mode / sides / side_teams，返回 side -> creature id 数组。
# 非法输入记入 match_issues 并按缺省处理：模式未知 → 1v1；席位 / 队伍非法 → 忽略或按规范队伍；
# 未知 creature id 跳过；阵容为空或全部未知（含缺少该席位）→ 回落 default_roster，不产生空席位。
func _setup_match(p_match: Dictionary) -> Dictionary:
	var rosters := {}
	if p_match.is_empty():
		mode = "1v1"
		sides = SIDES.duplicate()
		for side in sides:
			side_teams[side] = canonical_team(side)
			var ids: Variant = config.section("teams").get(side, [])
			rosters[side] = ids if ids is Array else []
		return rosters
	mode = String(p_match.get("mode", "1v1"))
	if not MODES.has(mode):
		_match_issue("unknown match mode '%s'; falling back to 1v1" % mode, true)
		mode = "1v1"
	sides = canonical_sides(mode)
	for side in sides:
		side_teams[side] = canonical_team(side)
	var seats: Variant = p_match.get("seats", [])
	if seats is Array:
		for seat in seats:
			if not seat is Dictionary:
				_match_issue("match seat must be a Dictionary", true)
				continue
			var side := String((seat as Dictionary).get("side", ""))
			if not sides.has(side):
				_match_issue("seat side '%s' is not valid in %s" % [side, mode], true)
				continue
			if rosters.has(side):
				_match_issue("duplicate seat '%s'" % side, true)
				continue
			var team := String((seat as Dictionary).get("team", side_teams[side]))
			if team != String(side_teams[side]):
				_match_issue("seat %s must be on team %s, got '%s'" % [side, side_teams[side], team], true)
			var src: Variant = (seat as Dictionary).get("roster", [])
			if not src is Array:
				_match_issue("seat %s roster must be an Array" % side, true)
				src = []
			var roster := _known_creatures(src as Array, "seat " + side)
			if roster.is_empty():
				_match_issue("seat %s has no valid creatures; using default roster" % side, false)
				continue
			rosters[side] = roster
	elif seats != null:
		_match_issue("match.seats must be an Array", true)
	for side in sides:
		if not rosters.has(side):
			rosters[side] = _known_creatures(default_roster(config, mode, side), "default roster of " + side)
			if (rosters[side] as Array).is_empty():
				_match_issue("default roster for %s is empty (check config.room_rosters / teams)" % side, true)
	return rosters


# 过滤出配置中存在的 creature id（未知的记入 match_issues）。
func _known_creatures(src: Array, where: String) -> Array:
	var out: Array = []
	for cid in src:
		if config.creature(String(cid)).is_empty():
			_match_issue("unknown creature '%s' in %s" % [String(cid), where], true)
			continue
		out.append(String(cid))
	return out


# 记录 match 校验问题；report_match_issues 为 true（缺省）时同时 push_error / push_warning。
func _match_issue(msg: String, is_error: bool) -> void:
	match_issues.append(msg)
	if not report_match_issues:
		return
	if is_error:
		push_error("BattleSim: " + msg)
	else:
		push_warning("BattleSim: " + msg)


# 某模式的席位顺序。
static func canonical_sides(p_mode: String) -> Array[String]:
	return SIDES_2V2.duplicate() if p_mode == "2v2" else SIDES.duplicate()


# 席位所属队伍：player / a1 / a2 → A，opponent / b1 / b2 → B。
static func canonical_team(side: String) -> String:
	match side:
		"player", "a1", "a2":
			return "A"
		"opponent", "b1", "b2":
			return "B"
	return ""


# 席位的缺省阵容：config.room_rosters[mode][side] → 1v1 取 config.teams[side]；2v2 取同队 1v1 席位的 teams。
static func default_roster(cfg, p_mode: String, side: String) -> Array:
	var rr: Variant = cfg.section("room_rosters").get(p_mode, {})
	if rr is Dictionary and (rr as Dictionary).get(side, []) is Array and not ((rr as Dictionary).get(side, []) as Array).is_empty():
		return ((rr as Dictionary)[side] as Array).duplicate()
	var key := side
	if p_mode == "2v2":
		key = "player" if canonical_team(side) == "A" else "opponent"
	var ids: Variant = cfg.section("teams").get(key, [])
	return (ids as Array).duplicate() if ids is Array else []


# 按 default_roster 组装的完整 match（服务端 / 测试便捷构造）。
static func default_match(cfg, p_mode: String) -> Dictionary:
	var seats: Array = []
	for side in canonical_sides(p_mode):
		seats.append({"side": side, "team": canonical_team(side), "roster": default_roster(cfg, p_mode, side)})
	return {"mode": p_mode, "seats": seats}


# SHA-256("creature-arena/rng/v1" | label | seed 的 8 字节小端) 取前 8 字节作为 64 位种子。
static func derive_seed(seed_value: int, label: String) -> int:
	var buf := PackedByteArray()
	buf.append_array(("creature-arena/rng/v1|%s|" % label).to_utf8_buffer())
	var tail := PackedByteArray()
	tail.resize(8)
	tail.encode_s64(0, seed_value)
	buf.append_array(tail)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf)
	var digest := ctx.finish()
	return digest.decode_s64(0)


# ---------------------------------------------------------------- 时间推进

func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= tick_delta and steps < MAX_CATCHUP_STEPS:
		step()
		_accumulator -= tick_delta
		steps += 1
	if _accumulator >= tick_delta:
		# 超过追帧上限：丢弃积压时间
		_accumulator = 0.0


func step() -> void:
	if is_over:
		return
	tick += 1
	elapsed += tick_delta
	_tick_terrain()
	_tick_shields()
	_tick_statuses()
	_tick_partners()
	rules.tick(self, tick_delta)
	for side in sides:
		if bool(_tactics_enabled.get(side, false)) and not is_over:
			_tactics[side].update(self, tick_delta)
	for u in all_on_field_units():
		if u.is_on_field() and not is_over:
			_unit_ai.update(self, u, tick_delta)
	_separate_units()
	_update_projectiles()
	_update_telegraphs()
	_update_barrels()
	_apply_terrain_heal()
	_update_velocities()
	_check_end()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


# ---------------------------------------------------------------- 查询

func get_active_unit(side: String):
	var uid: String = String(active.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


func get_partner_unit(side: String):
	var uid: String = String(partner.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


# 本方在场单位：主战（若在场）+ 助战伙伴（若有）。
func get_on_field_units(side: String) -> Array:
	var out: Array = []
	var a = get_active_unit(side)
	if a != null and a.is_on_field():
		out.append(a)
	var p = get_partner_unit(side)
	if p != null and p.is_on_field():
		out.append(p)
	return out


# 全部在场单位，按 sides 顺序逐席位：主战、伙伴（1v1：player 主战、player 伙伴、opponent 主战、opponent 伙伴）。
func all_on_field_units() -> Array:
	var out: Array = []
	for side in sides:
		out.append_array(get_on_field_units(side))
	return out


# 敌队所有席位的在场单位（按 sides 顺序）。
func enemy_on_field_units(side: String) -> Array:
	var out: Array = []
	for s in enemy_sides(side):
		out.append_array(get_on_field_units(s))
	return out


# 同队在场单位：本席位在前，其后是队友席位（按 sides 顺序）。
func allied_on_field_units(side: String) -> Array:
	var out: Array = get_on_field_units(side)
	for s in teammates(side):
		out.append_array(get_on_field_units(s))
	return out


# 某席位可被攻击的敌方在场单位（敌队主战与伙伴，排除入场保护）。
func targetable_enemies(side: String) -> Array:
	var out: Array = []
	for u in enemy_on_field_units(side):
		if u.is_targetable():
			out.append(u)
	return out


# 战术 AI 参照的"主要敌人"：1v1 为对方主战（可能为 null）；2v2 为离 from 最近的存活在场敌方主战。
func primary_enemy(side: String, from: Vector2):
	if mode != "2v2":
		return get_active_unit(other_side(side))
	var best = null
	for s in enemy_sides(side):
		var e = get_active_unit(s)
		if e == null or not e.is_alive() or not e.is_on_field():
			continue
		if best == null or from.distance_to(e.position) < from.distance_to(best.position):
			best = e
	return best


# ---------------------------------------------------------------- 席位与队伍

func team_of(side: String) -> String:
	return String(side_teams.get(side, ""))


# 同队其他席位（不含自己）。
func teammates(side: String) -> Array:
	var out: Array = []
	var team := team_of(side)
	for s in sides:
		if s != side and team != "" and team_of(s) == team:
			out.append(s)
	return out


# 敌队席位。
func enemy_sides(side: String) -> Array:
	var out: Array = []
	var team := team_of(side)
	for s in sides:
		if team_of(s) != "" and team_of(s) != team:
			out.append(s)
	return out


func team_sides(team: String) -> Array:
	var out: Array = []
	for s in sides:
		if team_of(s) == team:
			out.append(s)
	return out


func same_team(a: String, b: String) -> bool:
	var ta := team_of(a)
	return ta != "" and ta == team_of(b)


# 本队当前的助战伙伴 unit id（每队最多 1 只），没有为 ""。
func partner_of_team(team: String) -> String:
	for s in team_sides(team):
		var pid := String(partner.get(s, ""))
		if pid != "":
			return pid
	return ""


func team_has_alive(team: String) -> bool:
	for s in team_sides(team):
		if side_has_alive(s):
			return true
	return false


# 席位的前进方向：A 队（画面下方）朝上，B 队朝下。
func _forward(side: String) -> Vector2:
	return Vector2.UP if team_of(side) == "A" else Vector2.DOWN


# 本方可换上的后备：非在场且处于 benched（存活）的单位，按 roster 顺序（助战伙伴在场，不算后备）。
func get_bench_units(side: String) -> Array:
	var out: Array = []
	var roster: Array = teams.get(side, [])
	for uid in roster:
		if uid == String(active.get(side, "")):
			continue
		var u = units.get(uid)
		if u != null and u.state == "benched" and u.is_alive():
			out.append(u)
	return out


# 可被伙伴牌指定的队员 id：本席位存活 benched、不在召回冷却中；本队（任一席位）已有伙伴时为空。
func get_partner_targets(side: String) -> Array:
	var out: Array = []
	if partner_of_team(team_of(side)) != "":
		return out
	for u in get_bench_units(side):
		if u.partner_cooldown <= TIME_EPSILON:
			out.append(u.id)
	return out


# 1v1：对方席位。2v2：对位的敌方席位（a1↔b1、a2↔b2），只供 HUD 等需要单一对手的旧调用方使用。
func other_side(side: String) -> String:
	if mode == "2v2":
		match side:
			"a1":
				return "b1"
			"a2":
				return "b2"
			"b1":
				return "a1"
			"b2":
				return "a2"
	return "opponent" if side == "player" else "player"


func terrain_speed_multiplier() -> float:
	return float(config.terrain(terrain).get("speed_multiplier", 1.0))


# 不带目标的 swap 将换上的单位 id（HUD 预告用）；无可换时返回 ""。
func get_swap_target(side: String) -> String:
	return pick_swap_target(side, "")


func side_has_alive(side: String) -> bool:
	for uid in teams.get(side, []):
		var u = units.get(uid)
		if u != null and u.is_alive():
			return true
	return false


func find_barrel(barrel_id: String) -> Dictionary:
	for b in barrels:
		if String(b["id"]) == barrel_id:
			return b
	return {}


# 战术 AI 开关（旧接口，保留为 set_tactics 的别名，不改 profile）：1v1 默认 player 关、opponent 按
# tactics.opponent_enabled；2v2 默认全关；联网房间由调用方关闭所有玩家席位。
func set_tactics_enabled(side: String, enabled: bool) -> void:
	if sides.has(side):
		_tactics_enabled[side] = enabled


# 战术 AI 开关 + 出牌画像（config.tactics_profiles 的 id；未知 id 回退 default 并告警）。
func set_tactics(side: String, enabled: bool, profile_id: String = "default") -> void:
	if not sides.has(side):
		push_error("BattleSim.set_tactics: unknown side '%s'" % side)
		return
	var pid := profile_id
	if pid != "default" and not config.section("tactics_profiles").has(pid):
		push_warning("BattleSim.set_tactics: unknown tactics profile '%s', using default" % pid)
		pid = "default"
	_tactics_enabled[side] = enabled
	_tactics_profile[side] = pid
	_tactics[side].set_profile(config, pid)


func is_tactics_enabled(side: String) -> bool:
	return bool(_tactics_enabled.get(side, false))


func tactics_profile(side: String) -> String:
	return String(_tactics_profile.get(side, "default"))


# ---------------------------------------------------------------- 状态效果与有效属性

# 某单位所有状态对某属性倍率键（attack_mult / defense_mult / speed_mult / damage_taken_mult）的乘积。
func status_mult(u, key: String) -> float:
	var m := 1.0
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON:
			m *= float(config.status_def(String(sid)).get(key, 1.0))
	return m


func effective_attack(u) -> float:
	return float(u.attack) * status_mult(u, "attack_mult")


func effective_defense(u) -> float:
	return maxf(0.01, float(u.defense) * status_mult(u, "defense_mult"))


# 移动速度：基础 × 状态 × 地形。
func effective_speed(u) -> float:
	return u.speed * config.get_float("sim", "movement_speed_multiplier", 1.0) * status_mult(u, "speed_mult") * terrain_speed_multiplier()


func is_taunting(u) -> bool:
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON and bool(config.status_def(String(sid)).get("taunt", false)):
			return true
	return false


# 施加状态：同 id 再次施加刷新时长，不叠层。未定义的状态或时长 <= 0 忽略。
func apply_status(u, status_id: String, duration: float, source_id: String, move_id: String = "") -> void:
	if u == null or not u.is_alive() or status_id == "" or duration <= TIME_EPSILON:
		return
	if config.status_def(status_id).is_empty():
		return
	u.statuses[status_id] = duration
	u.status_sources[status_id] = {"source_id": source_id, "move_id": move_id}
	if not u.status_carry.has(status_id):
		u.status_carry[status_id] = 0.0
	_emit("status_applied", {"unit_id": u.id, "side": u.side, "status": status_id, "duration": duration, "source_id": source_id})


# 离场 / 倒地时清空状态（逐个发 status_expired）。
func clear_statuses(u) -> void:
	for sid in u.statuses.keys():
		_emit("status_expired", {"unit_id": u.id, "side": u.side, "status": String(sid)})
	u.statuses.clear()
	u.status_sources.clear()
	u.status_carry.clear()


# 持续效果（regen / burn）按秒结算到整数 HP，再倒计时；到期发 status_expired。
func _tick_statuses() -> void:
	for u in all_on_field_units():
		if u.statuses.is_empty() or not u.is_alive():
			continue
		for sid in u.statuses.keys():
			var status_id := String(sid)
			var def: Dictionary = config.status_def(status_id)
			var src: Dictionary = u.status_sources.get(status_id, {})
			var heal_pct: float = float(def.get("heal_pct_per_second", 0.0))
			var dmg_pct: float = float(def.get("damage_pct_per_second", 0.0))
			if heal_pct > 0.0 or dmg_pct > 0.0:
				var carry: float = float(u.status_carry.get(status_id, 0.0)) + float(u.max_hp) * (heal_pct + dmg_pct) * tick_delta
				var amount := int(floor(carry))
				u.status_carry[status_id] = carry - float(amount)
				if amount >= 1 and u.is_alive():
					if heal_pct > 0.0:
						heal_unit(u, amount, String(src.get("source_id", "")), String(src.get("move_id", "")))
					else:
						_status_damage(u, status_id, amount, String(src.get("source_id", "")))
			var left: float = float(u.statuses.get(status_id, 0.0)) - tick_delta
			if left <= TIME_EPSILON:
				u.statuses.erase(status_id)
				u.status_sources.erase(status_id)
				u.status_carry.erase(status_id)
				_emit("status_expired", {"unit_id": u.id, "side": u.side, "status": status_id})
			else:
				u.statuses[status_id] = left
	_process_faints()


# 持续伤害（如 burn）：damage 事件 move_id 为 ""、带 status 字段；施加者仍可获得抽牌进度。
func _status_damage(u, status_id: String, amount: int, source_id: String) -> void:
	if is_over or not u.is_targetable():
		return
	amount = mini(amount, u.hp)
	if amount <= 0:
		return
	u.hp -= amount
	_emit("damage", {
		"source_id": source_id,
		"target_id": u.id,
		"move_id": "",
		"amount": amount,
		"hp": u.hp,
		"max_hp": u.max_hp,
		"effectiveness": 1.0,
		"terrain_multiplier": 1.0,
		"shielded": false,
		"status": status_id,
	})
	var src = units.get(source_id)
	rules.on_damage(self, src, u, amount, "")


# 治疗（技能 / 地形 / regen）：不超过 max_hp，0 点不发事件。
func heal_unit(u, amount: int, source_id: String, move_id: String) -> int:
	if u == null or not u.is_alive():
		return 0
	amount = mini(amount, u.max_hp - u.hp)
	if amount <= 0:
		return 0
	u.hp += amount
	_emit("heal", {"unit_id": u.id, "amount": amount, "hp": u.hp, "max_hp": u.max_hp, "source_id": source_id, "move_id": move_id})
	return amount


# ---------------------------------------------------------------- 手牌（委托 card_rules）

func get_side_state(side: String) -> Dictionary:
	var st: Dictionary = rules.get_side_state(side)
	st["partner_unit_id"] = String(partner.get(side, ""))
	return st


func get_hand(side: String) -> Array:
	return rules.get_hand(side)


func get_card_cost(card_id: String, side: String) -> int:
	return rules.get_card_cost(self, card_id, side)


func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	return rules.can_play(self, side, card_id, target)


# 校验通过才扣球并生效；失败发 card_rejected，状态不变。
func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	return rules.play(self, side, card_id, target)


# 单位 AI 自动释放专属绝招：与手动同一套校验与结算，card_played.auto=true，失败不发事件。
func play_card_auto(side: String, card_id: String, target: Dictionary) -> bool:
	return rules.play(self, side, card_id, target, true)


# 卡牌目标查询（HUD 显示"换上：<名字>"等）：card_id 为手牌实例 id 或卡牌定义 id。
# 元素 {unit_id, creature_id, stage, name_key, ok, reason}；swap / partner 列出本席位除主战外的全部队员
#（倒地 reason = "fainted"）；evolve 为主战并附 next_stage / max_stage / next_name_key；shield 为主战；
# signature 为所属单位并附 move_id。ok / reason 与对该目标 can_play_card 的结果一致：不在手中的 id
# 每个目标 ok=false、reason=card_not_in_hand；preview=true 时按"假设持有该牌"计算（卡面预览）。
func card_targets(side: String, card_id: String, preview: bool = false) -> Array:
	return rules.card_targets(self, side, card_id, preview)


# ---------------------------------------------------------------- 卡牌生效（供 card_rules 调用）

# arg 为空：按 roster 顺序从当前在场的下一个开始找第一个存活后备；
# arg 为单位 id：必须是本方存活后备（助战伙伴不是后备）。找不到返回 ""。
func pick_swap_target(side: String, arg: String) -> String:
	var roster: Array = teams.get(side, [])
	var cur_id := String(active.get(side, ""))
	if arg != "":
		if not units.has(arg):
			return ""
		var u = units[arg]
		if u.side == side and arg != cur_id and u.state == "benched" and u.is_alive():
			return arg
		return ""
	if roster.is_empty():
		return ""
	var start := roster.find(cur_id) + 1
	for i in roster.size():
		var uid: String = roster[(start + i) % roster.size()]
		if uid == cur_id:
			continue
		var c = units[uid]
		if c.state == "benched" and c.is_alive():
			return uid
	return ""


# 换人：换下的单位取消正在施放的绝招、清护盾与状态、回到后备（保留 HP、阶段与绝招蓄力）。
func swap_in(side: String, in_id: String, forced: bool) -> void:
	var out_id := String(active.get(side, ""))
	var out_u = units.get(out_id) if out_id != "" else null
	if out_u != null and out_u.is_alive():
		if out_u.state == "channeling":
			cancel_signature(out_u, "swapped")
		_clear_shield(out_u)
		clear_statuses(out_u)
		out_u.current_move_id = ""
		out_u.action_time_left = 0.0
		out_u.heal_carry = 0.0
		out_u.velocity = Vector2.ZERO
		set_unit_state(out_u, "benched", "")
	if out_id != "":
		_unit_ai.forget(out_id)
	_emit("unit_swapped", {"side": side, "out_id": out_id, "in_id": in_id, "forced": forced})
	_send_in(side, in_id)


# 新单位在本方出生点入场，enter_delay 秒内为 entering（不可行动、不可被打）。
func _send_in(side: String, unit_id: String) -> void:
	var u = units[unit_id]
	active[side] = unit_id
	_unit_ai.forget(unit_id)
	u.is_partner = false
	u.partner_time_left = 0.0
	u.position = arena.clamp_to_bounds(arena.spawn_point(side), u.radius)
	_prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = _forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.card("swap").get("enter_delay", 0.0))
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": false})
	set_unit_state(u, "entering", "")


# 伙伴入场：本方主战出生点 + 偏移，entering 后独立行动；持续 duration 秒。
func summon_partner(side: String, unit_id: String, duration: float) -> void:
	var u = units[unit_id]
	partner[side] = unit_id
	_unit_ai.forget(unit_id)
	u.is_partner = true
	u.partner_time_left = duration
	u.partner_skill_used = false
	u.partner_cooldown = 0.0
	u.position = arena.clamp_to_bounds(arena.partner_spawn_point(side), u.radius)
	_prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = _forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.card("swap").get("enter_delay", 0.0))
	_emit("partner_summoned", {"side": side, "unit_id": unit_id, "duration": duration})
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": true})
	set_unit_state(u, "entering", "")


# 伙伴退场。reason：timeout / battle_over → 回 benched（保留 HP、清护盾与状态；timeout 进入召回冷却）；
# fainted → 只解除伙伴身份（单位已倒地）；promoted → 解除身份，随后由调用方换成主战。
func return_partner(side: String, reason: String) -> void:
	var pid := String(partner.get(side, ""))
	if pid == "":
		return
	var u = units[pid]
	partner[side] = ""
	u.is_partner = false
	u.partner_time_left = 0.0
	if reason == "fainted" or reason == "promoted":
		_emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
		return
	_clear_shield(u)
	clear_statuses(u)
	u.current_move_id = ""
	u.action_time_left = 0.0
	u.heal_carry = 0.0
	u.velocity = Vector2.ZERO
	if reason == "timeout":
		u.partner_cooldown = float(config.card("partner").get("recall_cooldown", 0.0))
	_unit_ai.forget(pid)
	_emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
	set_unit_state(u, "benched", "")


func _tick_partners() -> void:
	for side in sides:
		var p = get_partner_unit(side)
		if p == null:
			continue
		p.partner_time_left -= tick_delta
		if p.partner_time_left <= TIME_EPSILON:
			p.partner_time_left = 0.0
			return_partner(side, "timeout")
	for uid in units:
		var u = units[uid]
		if u.partner_cooldown > 0.0 and not u.is_partner:
			var rest: float = u.partner_cooldown - tick_delta
			u.partner_cooldown = rest if rest > TIME_EPSILON else 0.0


# 进化一阶段：按新阶段倍率重算属性（相对基础形态），保持 HP 比例（向下取整，至少 1），
# 应用技能替换；手中该单位的专属牌改为新绝招。
func evolve_unit(u) -> void:
	if u.is_final_stage():
		return
	var old_max: int = u.max_hp
	var old_hp: int = u.hp
	var creature: Dictionary = config.creature(u.creature_id)
	u.apply_stage(creature, u.evolution_stage + 1)
	u.hp = maxi(1, int(old_hp * u.max_hp / maxi(1, old_max)))
	rules.update_signature_card(u.side, u.id, u.signature_move_id)
	var entry: Dictionary = BattleUnit.stage_entry(creature, u.evolution_stage)
	_emit("evolved", {
		"side": u.side,
		"unit_id": u.id,
		"stage": u.evolution_stage,
		"max_stage": u.max_evolution_stage,
		"name_key": String(entry.get("name_key", "pokemon.%s.stage%d" % [u.creature_id, u.evolution_stage])),
		"auto_signature_unlocked": u.is_final_stage(),
		"max_hp": u.max_hp,
		"hp": u.hp,
	})


# 护盾不叠加：再次施加只刷新剩余时间与减伤比例。
func apply_shield(u, duration: float, reduction: float) -> void:
	u.shield_time_left = duration
	u.shield_reduction = clampf(reduction, 0.0, 1.0)
	_emit("shield_applied", {"unit_id": u.id, "side": u.side, "duration": duration, "reduction": u.shield_reduction})


func _clear_shield(u) -> void:
	if not u.has_shield():
		u.shield_time_left = 0.0
		return
	u.shield_time_left = 0.0
	_emit("shield_expired", {"unit_id": u.id, "side": u.side})


# 地形由技能（moves.*.kind = "field"）触发；by_unit 为施放者 id。
func set_terrain(terrain_id: String, by_side: String, by_unit: String = "") -> void:
	terrain = terrain_id
	terrain_time_left = float(config.terrain(terrain_id).get("duration", 0.0))
	for uid in units:
		units[uid].heal_carry = 0.0
	_emit("terrain_changed", {"terrain": terrain, "duration": terrain_time_left, "by_side": by_side, "by_unit": by_unit})


# 打出绝招：以目标点确定预警区域（打出瞬间固定），施放者进入 channeling（打断进行中的前摇）。
func start_signature(u, move_id: String, point: Vector2) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var shape := String(mv.get("shape", "circle"))
	var max_range: float = float(mv.get("range", 0.0))
	var windup: float = float(mv.get("windup", 0.0))
	var origin: Vector2 = u.position
	var to_point: Vector2 = point - origin
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	var center: Vector2
	var radius := 0.0
	var length := 0.0
	var width := 0.0
	if shape == "line":
		length = max_range
		width = float(mv.get("width", 0.0))
		center = origin + dir * length * 0.5
	else:
		shape = "circle"
		radius = float(mv.get("radius", 0.0))
		length = minf(to_point.length(), max_range)
		center = origin + dir * length
	var tid := "tele_%d" % _next_telegraph_id
	_next_telegraph_id += 1
	var tele := {
		"id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"time_left": windup,
		"windup": windup,
	}
	telegraphs.append(tele)
	u.current_move_id = move_id
	u.action_time_left = windup
	u.facing = dir
	set_unit_state(u, "channeling", "")
	_emit("signature_telegraph", {
		"telegraph_id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"windup": windup,
	})
	return tele


# 施放者倒地 / 下场：取消其预警（卡已消耗）。
func cancel_signature(u, reason: String) -> void:
	var keep: Array = []
	for t in telegraphs:
		if String(t["unit_id"]) == u.id:
			_emit("signature_cancelled", {"telegraph_id": String(t["id"]), "unit_id": u.id, "side": u.side, "reason": reason})
		else:
			keep.append(t)
	telegraphs = keep
	u.current_move_id = ""
	u.action_time_left = 0.0


# 半径为 r 的圆与预警区域的重叠深度：> 0 表示在区域内（line 视为两端圆头的胶囊）。
static func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
	if String(tele.get("shape", "circle")) == "line":
		var origin: Vector2 = tele["origin"]
		var dir: Vector2 = tele["direction"]
		var s := clampf((pos - origin).dot(dir), 0.0, float(tele["length"]))
		var closest: Vector2 = origin + dir * s
		return float(tele["width"]) * 0.5 + r - pos.distance_to(closest)
	var center: Vector2 = tele["center"]
	return float(tele["radius"]) + r - pos.distance_to(center)


# 绝招瞄准：对 u 的 move_id，在可被攻击的敌方单位中选能覆盖最多敌人的瞄准点（按 aim_lead 预判）。
# 返回 {point: Vector2, hits: int}；没有射程内目标返回 {}。
func best_signature_aim(u, move_id: String) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	if mv.is_empty():
		return {}
	var reach: float = float(mv.get("range", 0.0))
	if String(mv.get("shape", "circle")) == "line":
		reach += float(mv.get("width", 0.0)) * 0.5
	else:
		reach += float(mv.get("radius", 0.0)) * 0.5
	var lead: float = clampf(config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var enemies := targetable_enemies(u.side)
	var best := {}
	for e in enemies:
		if u.position.distance_to(e.position) > reach:
			continue
		var aim: Vector2 = arena.clamp_to_bounds(e.position + e.velocity * float(mv.get("windup", 0.0)) * lead, 0.0)
		var tele := _preview_telegraph(u, mv, aim)
		var hits := 0
		for o in enemies:
			if telegraph_depth(tele, o.position, o.radius) > 0.0:
				hits += 1
		if best.is_empty() or hits > int(best["hits"]):
			best = {"point": aim, "hits": hits}
	return best


# 不入队的预警区域预览（与 start_signature 同一几何）。
func _preview_telegraph(u, mv: Dictionary, point: Vector2) -> Dictionary:
	var to_point: Vector2 = point - u.position
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	if String(mv.get("shape", "circle")) == "line":
		return {"shape": "line", "origin": u.position, "direction": dir, "length": float(mv.get("range", 0.0)), "width": float(mv.get("width", 0.0))}
	return {"shape": "circle", "center": u.position + dir * minf(to_point.length(), float(mv.get("range", 0.0))), "radius": float(mv.get("radius", 0.0))}


# ---------------------------------------------------------------- 供 AI 调用

# 状态或目标变化时才发 ai_state_changed。
func set_unit_state(u, new_state: String, target_id: String) -> void:
	if u.state == new_state and u.target_id == target_id:
		return
	u.state = new_state
	u.target_id = target_id
	_emit("ai_state_changed", {"unit_id": u.id, "state": new_state, "target_id": target_id})


func emit_event(type: String, fields: Dictionary) -> void:
	_emit(type, fields)


# 前摇结束：按招式 kind 结算。target_id 可以是单位 id 或木桶 id。
# melee / projectile：目标已离场 / 倒地 / 入场保护 / 木桶已毁则落空；heal / status / field / volley / guard 见各自规则。
# dash 的突进移动由 unit_ai 负责，命中时调 apply_hit。
func resolve_attack(u) -> void:
	var move_id: String = u.current_move_id
	if move_id == "":
		return
	var mv: Dictionary = config.move(move_id)
	var kind := String(mv.get("kind", "melee"))
	match kind:
		"heal":
			_resolve_heal(u, move_id, mv)
			return
		"status":
			_resolve_status_skill(u, move_id, mv)
			return
		"field":
			var tid := String(mv.get("terrain", ""))
			if tid != "" and not config.terrain(tid).is_empty() and tid != terrain:
				set_terrain(tid, u.side, u.id)
			return
		"guard":
			var a = get_active_unit(u.side)
			if a != null and a.is_alive() and a.is_on_field():
				apply_shield(a, float(mv.get("duration", 0.0)), float(mv.get("shield_reduction", 0.0)))
			apply_status(u, "taunt", float(mv.get("duration", 0.0)), u.id, move_id)
			return
	var barrel := find_barrel(u.target_id)
	var target = units.get(u.target_id) if barrel.is_empty() else null
	var aim := Vector2.ZERO
	var target_radius := 0.0
	if not barrel.is_empty():
		if String(barrel["state"]) != "landed":
			return
		aim = barrel["position"]
		target_radius = barrel_radius()
	else:
		if target == null or not target.is_targetable():
			return
		aim = target.position
		target_radius = target.radius
	match kind:
		"projectile":
			_launch_projectile(u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv)
		"volley":
			var count := maxi(1, int(mv.get("count", 1)))
			var spread: float = deg_to_rad(float(mv.get("spread_deg", 0.0)))
			for i in count:
				var off := 0.0 if count == 1 else -spread * 0.5 + spread * float(i) / float(count - 1)
				_launch_projectile(u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv, off)
		_:
			var edge: float = u.position.distance_to(aim) - u.radius - target_radius
			if edge <= float(mv.get("range", 0.0)) * MELEE_REACH_TOLERANCE:
				if target != null:
					apply_hit(u, target, move_id)
				else:
					damage_barrel(barrel, barrel_damage(u, move_id), u)


func _resolve_heal(u, move_id: String, mv: Dictionary) -> void:
	var tgt = u
	match String(mv.get("target", "self")):
		"active_ally":
			tgt = get_active_unit(u.side)
		"ally":
			tgt = units.get(u.target_id) if u.target_id != "" else u
	# 治疗只作用于同队（2v2 可治疗队友的在场单位）
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field() or not same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	var amount := int(round(float(tgt.max_hp) * float(mv.get("heal_pct", 0.0))))
	heal_unit(tgt, amount, u.id, move_id)
	if String(mv.get("status", "")) != "":
		apply_status(tgt, String(mv["status"]), float(mv.get("duration", 0.0)), u.id, move_id)


func _resolve_status_skill(u, move_id: String, mv: Dictionary) -> void:
	var status_id := String(mv.get("status", ""))
	var tgt = u
	match String(mv.get("target", "enemy")):
		"enemy", "ally":
			tgt = units.get(u.target_id)
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field():
		return
	var tgt_type := String(mv.get("target", "enemy"))
	# enemy 类只对敌队、self / ally 类只对同队（不会把减益施加到队友身上）
	if tgt_type == "enemy" and (same_team(tgt.side, u.side) or not tgt.is_targetable()):
		return
	if tgt_type != "enemy" and not same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	apply_status(tgt, status_id, float(mv.get("duration", 0.0)), u.id, move_id)


# 非追踪：发射瞬间按 aim_lead 预判瞄准点定方向（可再偏转 angle_offset 弧度），之后直线飞行。
func _launch_projectile(u, aim_pos: Vector2, aim_vel: Vector2, target_id: String, move_id: String, mv: Dictionary, angle_offset: float = 0.0) -> void:
	var speed: float = maxf(1.0, float(mv.get("projectile_speed", 300.0)))
	var lead: float = clampf(config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var aim: Vector2 = aim_pos
	if lead > 0.0:
		var flight: float = u.position.distance_to(aim_pos) / speed
		aim = aim_pos + aim_vel * flight * lead
	var dir: Vector2 = aim - u.position
	dir = dir.normalized() if dir.length_squared() > 0.000001 else u.facing
	if angle_offset != 0.0:
		dir = dir.rotated(angle_offset)
		aim = u.position + dir * u.position.distance_to(aim)
	var from: Vector2 = u.position + dir * u.radius
	var pid := "proj_%d" % _next_projectile_id
	_next_projectile_id += 1
	var vel: Vector2 = dir * speed
	projectiles.append({
		"id": pid,
		"move_id": move_id,
		"owner_id": u.id,
		"side": u.side,
		"position": from,
		"velocity": vel,
		"travel_left": float(mv.get("range", 0.0)) * config.get_float("projectiles", "max_travel_factor", 1.0),
		"target_id": target_id,
		"ended": false,
	})
	_emit("projectile_launched", {
		"projectile_id": pid,
		"unit_id": u.id,
		"target_id": target_id,
		"move_id": move_id,
		"side": u.side,
		"from": from,
		"to": aim,
		"velocity": vel,
	})


# 伤害公式：power × 攻击 / 防御（含状态倍率）× 属性相克 × 地形倍率 × (1 − 护盾) × 受伤倍率（mark 等）× rng(1 ± variance)，
# 取整，下限 damage.min。
func compute_damage(attacker, target, move_id: String) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var mtype := String(mv.get("type", "normal"))
	var effectiveness: float = config.type_multiplier(mtype, target.type)
	var terrain_mult: float = config.terrain_type_multiplier(terrain, mtype)
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var taken_mult: float = status_mult(target, "damage_taken_mult")
	var variance: float = config.get_float("damage", "variance", 0.0)
	var roll: float = rng.randf_range(1.0 - variance, 1.0 + variance)
	var raw: float = float(mv.get("power", 0.0)) * effective_attack(attacker) / effective_defense(target) * effectiveness * terrain_mult * shield_mult * taken_mult * roll
	var amount := maxi(config.get_int("damage", "min", 1), int(round(raw)))
	return {"amount": amount, "effectiveness": effectiveness, "terrain_multiplier": terrain_mult, "shield_multiplier": shield_mult}


# 命中一个单位：扣血、发 damage、推进资源、附加招式状态。defer=true 时倒地处理留给调用方批量执行
#（绝招同时命中多个单位时先结算全部伤害，再按"倒地 → 伙伴退场 → 自动换人"顺序处理）。
func apply_hit(attacker, target, move_id: String, defer: bool = false) -> int:
	if is_over or target == null or not target.is_targetable():
		return 0
	# 同队不互伤（各调用方已只选敌队，此处兜底）
	if attacker != null and same_team(attacker.side, target.side):
		return 0
	var dmg := compute_damage(attacker, target, move_id)
	var amount: int = int(dmg["amount"])
	target.hp = maxi(0, target.hp - amount)
	_emit("damage", {
		"source_id": attacker.id,
		"target_id": target.id,
		"move_id": move_id,
		"amount": amount,
		"hp": target.hp,
		"max_hp": target.max_hp,
		"effectiveness": float(dmg["effectiveness"]),
		"terrain_multiplier": float(dmg["terrain_multiplier"]),
		"shielded": float(dmg["shield_multiplier"]) < 1.0,
	})
	rules.on_damage(self, attacker, target, amount, move_id)
	var mv: Dictionary = config.move(move_id)
	if target.hp > 0 and String(mv.get("status", "")) != "" and String(mv.get("kind", "")) != "heal":
		apply_status(target, String(mv["status"]), float(mv.get("duration", 0.0)), attacker.id, move_id)
	if not defer:
		_process_faints()
	return amount


# ---------------------------------------------------------------- 木桶

func barrel_radius() -> float:
	return float(config.section("barrels").get("radius", 16.0))


# 木桶受伤（无浮动、无相克）：power × 攻击方有效攻击 / barrels.defense，下限 damage.min。
func barrel_damage(attacker, move_id: String) -> int:
	var power: float = float(config.move(move_id).get("power", 0.0))
	var def: float = maxf(0.01, float(config.section("barrels").get("defense", 10.0)))
	return maxi(config.get_int("damage", "min", 1), int(round(power * effective_attack(attacker) / def)))


# 木桶伤害不计入"命中敌人"抽牌进度；HP 归零时最后一击方由 sim.rng 随机获得奖励进度。
func damage_barrel(barrel: Dictionary, amount: int, attacker) -> void:
	if barrel.is_empty() or String(barrel["state"]) != "landed" or int(barrel["hp"]) <= 0 or attacker == null:
		return
	barrel["hp"] = maxi(0, int(barrel["hp"]) - amount)
	_emit("barrel_damaged", {"barrel_id": String(barrel["id"]), "hp": int(barrel["hp"]), "max_hp": int(barrel["max_hp"]),
		"amount": amount, "source_id": attacker.id, "side": attacker.side})
	if int(barrel["hp"]) > 0:
		return
	barrels.erase(barrel)
	var reward: Dictionary = config.section("barrels").get("reward", {}) if config.section("barrels").get("reward", {}) is Dictionary else {}
	var kinds: Array = reward.get("kinds", []) if reward.get("kinds", []) is Array else []
	var kind := ""
	if not kinds.is_empty():
		kind = String(kinds[rng.randi_range(0, kinds.size() - 1)])
	var amount_r: float = float(reward.get("amount", 0.0))
	_emit("barrel_broken", {"barrel_id": String(barrel["id"]), "position": barrel["position"], "side": attacker.side,
		"reward_kind": kind, "amount": amount_r})
	match kind:
		"draw":
			rules.add_draw_progress(self, attacker.side, amount_r, "natural")
		"pokeball":
			rules.add_pokeball_progress(self, attacker.side, amount_r, "natural")


func _update_barrels() -> void:
	var cfg: Dictionary = config.section("barrels")
	if cfg.is_empty():
		return
	for b in barrels:
		if String(b["state"]) != "warning":
			continue
		var left: float = float(b["time_left"]) - tick_delta
		if left <= TIME_EPSILON:
			b["time_left"] = 0.0
			b["state"] = "landed"
			_emit("barrel_landed", {"barrel_id": String(b["id"]), "position": b["position"], "hp": int(b["hp"])})
		else:
			b["time_left"] = left
	var interval: float = float(cfg.get("interval", 0.0))
	if interval <= 0.0 or barrels.size() >= int(cfg.get("max_active", 0)):
		return
	_barrel_timer += tick_delta
	if _barrel_timer < interval - TIME_EPSILON:
		return
	var pos := _pick_barrel_position(cfg)
	if pos.x < 0.0:
		_barrel_timer = maxf(0.0, interval - BARREL_RETRY_SECONDS)
		return
	_barrel_timer = 0.0
	var hp := maxi(1, int(cfg.get("hp", 1)))
	var warning: float = maxf(0.0, float(cfg.get("warning", 0.0)))
	var b := {"id": "barrel_%d" % _next_barrel_id, "position": pos, "hp": hp, "max_hp": hp, "state": "warning", "time_left": warning}
	_next_barrel_id += 1
	barrels.append(b)
	_emit("barrel_warning", {"barrel_id": String(b["id"]), "position": pos, "land_in": warning})
	if warning <= TIME_EPSILON:
		b["state"] = "landed"
		b["time_left"] = 0.0
		_emit("barrel_landed", {"barrel_id": String(b["id"]), "position": pos, "hp": hp})


# 中立区域随机点：避开双方出生点（含伙伴入场点）、在场单位、其他木桶与当前绝招预警区域。找不到返回 (-1, -1)。
func _pick_barrel_position(cfg: Dictionary) -> Vector2:
	var margin: float = float(cfg.get("spawn_margin", 0.0))
	var avoid: float = float(cfg.get("avoid_spawn_radius", 0.0))
	var r := barrel_radius()
	var lo := Vector2(margin, margin)
	var hi: Vector2 = arena.size - lo
	if hi.x <= lo.x or hi.y <= lo.y:
		return Vector2(-1, -1)
	for attempt in BARREL_SPAWN_ATTEMPTS:
		var p := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		var ok := true
		for side in sides:
			if p.distance_to(arena.spawn_point(side)) < avoid or p.distance_to(arena.partner_spawn_point(side)) < avoid:
				ok = false
		for u in all_on_field_units():
			if p.distance_to(u.position) < u.radius + r + BARREL_UNIT_GAP:
				ok = false
		for b in barrels:
			if p.distance_to(Vector2(b["position"])) < r * 2.0 + BARREL_UNIT_GAP:
				ok = false
		for t in telegraphs:
			if telegraph_depth(t, p, r) > 0.0:
				ok = false
		if ok:
			return p
	return Vector2(-1, -1)


# ---------------------------------------------------------------- 内部

# 统一的倒地处理，同 tick 事件顺序：（伤害已发）→ 倒地 unit_fainted → 伙伴退场 partner_returned → 自动换人 unit_swapped(forced)；
# 每一阶段内按 sides 顺序（2v2：a1、a2、b1、b2）、席位内按 roster 顺序处理，保证多席位同 tick 倒地时顺序确定。
# 胜负在 step 末尾判定（battle_ended）。主战倒地时优先派出非伙伴的存活 benched，若只剩助战伙伴，则伙伴结束助战并成为主战；
# 席位无存活队员时主战置 ""（2v2 中队友继续作战）。
func _process_faints() -> void:
	var newly: Array = []
	for side in sides:
		for uid in teams.get(side, []):
			var u = units[uid]
			if u.hp <= 0 and u.is_on_field():
				newly.append(u)
	if newly.is_empty():
		return
	for u in newly:
		if u.state == "channeling":
			cancel_signature(u, "fainted")
		_clear_shield(u)
		clear_statuses(u)
		u.current_move_id = ""
		u.action_time_left = 0.0
		u.velocity = Vector2.ZERO
		_emit("unit_fainted", {"unit_id": u.id, "side": u.side})
		set_unit_state(u, "fainted", "")
		_unit_ai.forget(u.id)
		rules.remove_signature_cards(u.side, u.id)
	for side in sides:
		var pid := String(partner.get(side, ""))
		if pid != "" and units[pid].state == "fainted":
			return_partner(side, "fainted")
	for side in sides:
		var aid := String(active.get(side, ""))
		if aid == "" or units[aid].state != "fainted":
			continue
		var next_id := pick_swap_target(side, "")
		if next_id != "":
			swap_in(side, next_id, true)
		elif String(partner.get(side, "")) != "":
			var pid := String(partner[side])
			return_partner(side, "promoted")
			swap_in(side, pid, true)
		else:
			active[side] = ""


# 测试 / 旧调用方兼容：令单位立即倒地并按统一顺序处理。
func _on_fainted(u) -> void:
	u.hp = 0
	_process_faints()


func _tick_terrain() -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= tick_delta
	if terrain_time_left <= TIME_EPSILON:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit("terrain_expired", {"terrain": old})


func _tick_shields() -> void:
	for u in all_on_field_units():
		if not u.has_shield():
			continue
		u.shield_time_left -= tick_delta
		if u.shield_time_left <= TIME_EPSILON:
			u.shield_time_left = 0.0
			_emit("shield_expired", {"unit_id": u.id, "side": u.side})


# 安全网：重叠的在场单位各退一半；施放绝招（channeling）的一方不动，由另一方让开。
# 单位 AI 移动时已沿切向避让，正常情况下不会触发。
func _separate_units() -> void:
	var on_field := all_on_field_units()
	for i in on_field.size():
		for j in range(i + 1, on_field.size()):
			var a = on_field[i]
			var b = on_field[j]
			var diff: Vector2 = b.position - a.position
			var min_d: float = a.radius + b.radius
			var dist: float = diff.length()
			if dist >= min_d:
				continue
			var n: Vector2 = diff / dist if dist > 0.0001 else Vector2.RIGHT
			var overlap: float = min_d - dist
			var share_a := 0.5
			if a.state == "channeling" and b.state != "channeling":
				share_a = 0.0
			elif b.state == "channeling" and a.state != "channeling":
				share_a = 1.0
			if share_a > 0.0:
				a.position = arena.clamp_to_bounds(a.position - n * overlap * share_a, a.radius)
			if share_a < 1.0:
				b.position = arena.clamp_to_bounds(b.position + n * overlap * (1.0 - share_a), b.radius)


# 非追踪投射物：直线推进，取本 tick 路径上最早的碰撞（敌方在场单位 / 已落地木桶 / 边界），否则超过最大飞行距离消失。
func _update_projectiles() -> void:
	var hit_any := bool(config.section("projectiles").get("hit_any_enemy", true))
	var br := barrel_radius()
	for p in projectiles.duplicate():
		if bool(p["ended"]):
			continue
		var pos: Vector2 = p["position"]
		var vel: Vector2 = p["velocity"]
		var speed: float = vel.length()
		var left: float = float(p["travel_left"])
		var seg_len: float = minf(speed * tick_delta, maxf(left, 0.0))
		var dir: Vector2 = vel / speed if speed > 0.000001 else Vector2.ZERO
		var next: Vector2 = pos + dir * seg_len
		var best_t := INF
		var best_reason := ""
		var best_unit = null
		var best_barrel := {}
		for cand in enemy_on_field_units(String(p["side"])):
			if not cand.is_targetable():
				continue
			if not hit_any and cand.id != String(p["target_id"]):
				continue
			var t := _segment_circle_t(pos, next, cand.position, cand.radius)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_reason = "unit"
				best_unit = cand
				best_barrel = {}
		for b in barrels:
			if String(b["state"]) != "landed":
				continue
			if not hit_any and String(b["id"]) != String(p["target_id"]):
				continue
			var t := _segment_circle_t(pos, next, b["position"], br)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_reason = "barrel"
				best_unit = null
				best_barrel = b
		var tb := _segment_exit_bounds_t(pos, next)
		if tb >= 0.0 and tb < best_t:
			best_t = tb
			best_reason = "bounds"
			best_unit = null
			best_barrel = {}
		if best_reason != "":
			_end_projectile(p, pos.lerp(next, best_t), best_reason, best_unit.id if best_unit != null else "", String(best_barrel.get("id", "")))
			var owner = units.get(String(p["owner_id"]))
			if owner != null:
				if best_unit != null:
					apply_hit(owner, best_unit, String(p["move_id"]))
				elif not best_barrel.is_empty():
					damage_barrel(best_barrel, barrel_damage(owner, String(p["move_id"])), owner)
			continue
		p["position"] = next
		p["travel_left"] = left - seg_len
		if float(p["travel_left"]) <= TIME_EPSILON:
			p["travel_left"] = 0.0
			_end_projectile(p, next, "range", "")
	_prune_projectiles()


# 线段 a→b 与圆的最早相交参数（0..1），起点已在圆内返回 0，不相交返回 -1。
static func _segment_circle_t(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	var d: Vector2 = b - a
	var f: Vector2 = a - c
	var cc: float = f.dot(f) - r * r
	if cc <= 0.0:
		return 0.0
	var aa: float = d.dot(d)
	if aa < 0.000001:
		return -1.0
	var bb: float = 2.0 * f.dot(d)
	var disc: float = bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return -1.0
	var t: float = (-bb - sqrt(disc)) / (2.0 * aa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


# 线段 a→b 离开战场边界的参数（0..1），不离开返回 -1。
func _segment_exit_bounds_t(a: Vector2, b: Vector2) -> float:
	var best := INF
	for axis in 2:
		var lo := 0.0
		var hi: float = arena.size[axis]
		var pa: float = a[axis]
		var pb: float = b[axis]
		if pb < lo and pb < pa:
			best = minf(best, (lo - pa) / (pb - pa))
		elif pb > hi and pb > pa:
			best = minf(best, (hi - pa) / (pb - pa))
	return clampf(best, 0.0, 1.0) if best != INF else -1.0


func _end_projectile(p: Dictionary, pos: Vector2, reason: String, unit_id: String, barrel_id: String = "") -> void:
	if bool(p["ended"]):
		return
	p["ended"] = true
	p["position"] = pos
	_emit("projectile_ended", {
		"projectile_id": String(p["id"]),
		"move_id": String(p["move_id"]),
		"position": pos,
		"hit": reason == "unit",
		"reason": reason,
		"unit_id": unit_id,
		"barrel_id": barrel_id,
	})


func _prune_projectiles() -> void:
	var keep: Array = []
	for p in projectiles:
		if not bool(p["ended"]):
			keep.append(p)
	projectiles = keep


# 预警倒计时结束：对区域内所有可被攻击的敌方单位与已落地木桶结算（区域在打出时已固定）。
func _update_telegraphs() -> void:
	if telegraphs.is_empty():
		return
	var due: Array = []
	var keep: Array = []
	for t in telegraphs:
		var left: float = float(t["time_left"]) - tick_delta
		t["time_left"] = left if left > TIME_EPSILON else 0.0
		if left <= TIME_EPSILON:
			due.append(t)
		else:
			keep.append(t)
	telegraphs = keep
	for t in due:
		if is_over:
			return
		_resolve_signature(t)


func _resolve_signature(t: Dictionary) -> void:
	var caster = units.get(String(t["unit_id"]))
	var hits: Array = []
	for target in enemy_on_field_units(String(t["side"])):
		if target.is_targetable() and telegraph_depth(t, target.position, target.radius) > 0.0:
			hits.append(target)
	var hit_barrels: Array = []
	for b in barrels:
		if String(b["state"]) == "landed" and telegraph_depth(t, b["position"], barrel_radius()) > 0.0:
			hit_barrels.append(b)
	var hit_ids: Array = []
	for h in hits:
		hit_ids.append(h.id)
	if caster != null and caster.state == "channeling":
		caster.current_move_id = ""
		caster.action_time_left = 0.0
		set_unit_state(caster, "idle", "")
	_emit("signature_resolved", {
		"telegraph_id": String(t["id"]),
		"unit_id": String(t["unit_id"]),
		"side": String(t["side"]),
		"move_id": String(t["move_id"]),
		"hit_ids": hit_ids,
	})
	if caster == null:
		return
	for h in hits:
		apply_hit(caster, h, String(t["move_id"]), true)
	for b in hit_barrels:
		damage_barrel(b, barrel_damage(caster, String(t["move_id"])), caster)
	_process_faints()


func _apply_terrain_heal() -> void:
	var pct: float = float(config.terrain(terrain).get("heal_per_second_pct", 0.0))
	if pct <= 0.0:
		return
	for u in all_on_field_units():
		if not u.is_alive():
			continue
		if u.hp >= u.max_hp:
			u.heal_carry = 0.0
			continue
		u.heal_carry += float(u.max_hp) * pct * tick_delta
		var amount := int(floor(u.heal_carry))
		if amount < 1:
			continue
		u.heal_carry -= float(amount)
		heal_unit(u, amount, "", "")


# velocity = 上一 tick 位移 / dt；不在场的单位为零。
func _update_velocities() -> void:
	for uid in units:
		var u = units[uid]
		var prev: Vector2 = _prev_positions.get(uid, u.position)
		u.velocity = (u.position - prev) / tick_delta if u.is_on_field() else Vector2.ZERO
		_prev_positions[uid] = u.position


# 胜负按队伍判定：一队所有席位都无存活队员 → 该队负（同 tick 两队全灭 → draw）；
# 超时按队伍所有队员 HP 比例之和比较。
func _check_end() -> void:
	if is_over:
		return
	var alive_a := team_has_alive("A")
	var alive_b := team_has_alive("B")
	if not alive_a and not alive_b:
		_end("draw", "knockout")
	elif not alive_a:
		_end("B", "knockout")
	elif not alive_b:
		_end("A", "knockout")
	elif elapsed >= config.get_float("sim", "match_time_limit", 180.0) - TIME_EPSILON:
		var diff: float = team_hp_score("A") - team_hp_score("B")
		if absf(diff) < 0.000001:
			_end("draw", "time_limit")
		else:
			_end("A" if diff > 0.0 else "B", "time_limit")


# 队伍剩余 HP 比例之和（超时判定用）。
func team_hp_score(team: String) -> float:
	var total := 0.0
	for side in team_sides(team):
		for uid in teams.get(side, []):
			total += units[uid].hp_ratio()
	return total


# 获胜队伍 → winner 字段：1v1 为该队席位（player / opponent），2v2 为队伍 id；平局 "draw"。
func _winner_label(team: String) -> String:
	if team == "draw" or mode == "2v2":
		return team
	var ss := team_sides(team)
	return String(ss[0]) if not ss.is_empty() else team


func _end(p_winner_team: String, reason: String) -> void:
	is_over = true
	winner_team = p_winner_team
	winner = _winner_label(p_winner_team)
	end_reason = reason
	for p in projectiles:
		_end_projectile(p, p["position"], "range", "")
	_prune_projectiles()
	telegraphs = []
	for side in sides:
		if String(partner.get(side, "")) != "" and units[String(partner[side])].is_alive():
			return_partner(side, "battle_over")
	# 场上存活单位停手
	for side in sides:
		var u = get_active_unit(side)
		if u != null and u.is_alive() and u.is_on_field():
			u.current_move_id = ""
			u.action_time_left = 0.0
			u.velocity = Vector2.ZERO
			set_unit_state(u, "idle", "")
	_emit("battle_ended", {"winner": winner, "reason": reason, "winner_team": winner_team})


# 2v2 中带 side 的事件附加 team（事件所属席位的队伍）；1v1 事件保持 v3 字段不变。
func _emit(type: String, fields: Dictionary) -> void:
	var ev := {"type": type, "time": elapsed, "tick": tick}
	ev.merge(fields)
	if mode == "2v2" and ev.has("side") and not ev.has("team"):
		ev["team"] = team_of(String(ev["side"]))
	_events.append(ev)


# ---------------------------------------------------------------- 快照

# 只含 JSON 基础类型与 Vector2。hand 仅含 viewer_side 的手牌（"" 或非本局席位时为空）。
# 额外字段 viewer_side 供 load_snapshot 判断 hand 属于哪一方；v4 增加 mode、side_order、side_teams、
# winner_team 与 units.*.team（1v1 也带，供镜像重建席位）。
func snapshot(viewer_side: String) -> Dictionary:
	var us := {}
	for uid in units:
		var u = units[uid]
		us[uid] = {
			"id": u.id,
			"side": u.side,
			"team": u.team,
			"slot": u.slot,
			"creature_id": u.creature_id,
			"hp": u.hp,
			"max_hp": u.max_hp,
			"position": u.position,
			"facing": u.facing,
			"velocity": u.velocity,
			"state": u.state,
			"target_id": u.target_id,
			"current_move_id": u.current_move_id,
			"action_time_left": u.action_time_left,
			"shield_time_left": u.shield_time_left,
			"signature_charge": u.signature_charge,
			"signature_cooldown": u.signature_cooldown,
			"role": u.role,
			"evolution_stage": u.evolution_stage,
			"max_evolution_stage": u.max_evolution_stage,
			"is_partner": u.is_partner,
			"partner_time_left": u.partner_time_left,
			"partner_skill_used": u.partner_skill_used,
			"partner_cooldown": u.partner_cooldown,
			"statuses": u.statuses.duplicate(),
			"signature_ready_time": u.signature_ready_time,
		}
	var teams_out := {}
	for side in teams:
		var roster: Array = []
		for uid in teams[side]:
			roster.append(String(uid))
		teams_out[side] = roster
	var projs: Array = []
	for p in projectiles:
		projs.append({
			"id": String(p["id"]),
			"move_id": String(p["move_id"]),
			"owner_id": String(p["owner_id"]),
			"side": String(p["side"]),
			"position": p["position"],
			"velocity": p["velocity"],
			"travel_left": float(p["travel_left"]),
		})
	var teles: Array = []
	for t in telegraphs:
		teles.append((t as Dictionary).duplicate())
	var bars: Array = []
	for b in barrels:
		bars.append((b as Dictionary).duplicate())
	var sides_out := {}
	for side in sides:
		sides_out[side] = get_side_state(side)
	var viewer := viewer_side if sides.has(viewer_side) else ""
	var order: Array = []
	for side in sides:
		order.append(side)
	return {
		"mode": mode,
		"side_order": order,
		"side_teams": side_teams.duplicate(),
		"tick": tick,
		"elapsed": elapsed,
		"terrain": terrain,
		"terrain_time_left": terrain_time_left,
		"is_over": is_over,
		"winner": winner,
		"winner_team": winner_team,
		"end_reason": end_reason,
		"teams": teams_out,
		"active": active.duplicate(),
		"partner": partner.duplicate(),
		"units": us,
		"projectiles": projs,
		"telegraphs": teles,
		"barrels": bars,
		"sides": sides_out,
		"hand": rules.get_hand(viewer) if viewer != "" else [],
		"viewer_side": viewer,
	}


# 客户端镜像：用快照覆盖状态，不推进；丢弃本地构造时产生的事件。
# JSON 往返后整数变成 float，这里统一转换。阶段相关属性（攻击、防御、速度、招式、绝招、伙伴技能）由配置按阶段重建。
# 席位按快照的 mode / side_order / side_teams 重建（镜像可用 1v1 默认构造后载入 2v2 快照）；旧快照视为 1v1。
func load_snapshot(snap: Dictionary) -> void:
	_load_seats(snap)
	tick = int(snap.get("tick", 0))
	elapsed = float(snap.get("elapsed", 0.0))
	terrain = String(snap.get("terrain", "neutral"))
	terrain_time_left = float(snap.get("terrain_time_left", 0.0))
	is_over = bool(snap.get("is_over", false))
	winner = String(snap.get("winner", ""))
	end_reason = String(snap.get("end_reason", ""))
	winner_team = String(snap.get("winner_team", ""))
	if winner_team == "" and winner != "":
		winner_team = winner if winner == "draw" or TEAM_IDS.has(winner) else team_of(winner)
	var teams_snap: Dictionary = snap.get("teams", {}) if snap.get("teams", {}) is Dictionary else {}
	teams = {}
	for side in sides:
		var roster: Array[String] = []
		var ids: Variant = teams_snap.get(side, [])
		if ids is Array:
			for uid in ids:
				roster.append(String(uid))
		teams[side] = roster
	var active_snap: Dictionary = snap.get("active", {}) if snap.get("active", {}) is Dictionary else {}
	var partner_snap: Dictionary = snap.get("partner", {}) if snap.get("partner", {}) is Dictionary else {}
	active = {}
	partner = {}
	for side in sides:
		active[side] = String(active_snap.get(side, ""))
		partner[side] = String(partner_snap.get(side, ""))
	var units_snap: Dictionary = snap.get("units", {}) if snap.get("units", {}) is Dictionary else {}
	var shield_cut: float = float(config.card("shield").get("damage_reduction", 0.0))
	for uid in units.keys():
		if not units_snap.has(uid):
			units.erase(uid)
			_prev_positions.erase(uid)
			_unit_ai.forget(uid)
	for key in units_snap:
		var uid := String(key)
		var d: Dictionary = units_snap[key]
		var u = units.get(uid)
		var cid := String(d.get("creature_id", ""))
		if u == null or u.creature_id != cid:
			u = BattleUnit.new()
			u.setup(uid, String(d.get("side", "")), int(d.get("slot", 0)), cid, config.creature(cid))
			units[uid] = u
		u.side = String(d.get("side", u.side))
		u.team = String(d.get("team", team_of(u.side)))
		u.slot = int(d.get("slot", u.slot))
		u.apply_stage(config.creature(cid), int(d.get("evolution_stage", 1)))
		u.max_evolution_stage = int(d.get("max_evolution_stage", u.max_evolution_stage))
		u.role = String(d.get("role", u.role))
		u.hp = int(d.get("hp", u.hp))
		u.max_hp = int(d.get("max_hp", u.max_hp))
		u.position = _vec(d.get("position"))
		u.facing = _vec(d.get("facing"))
		u.velocity = _vec(d.get("velocity"))
		u.state = String(d.get("state", u.state))
		u.target_id = String(d.get("target_id", ""))
		u.current_move_id = String(d.get("current_move_id", ""))
		u.action_time_left = float(d.get("action_time_left", 0.0))
		u.shield_time_left = float(d.get("shield_time_left", 0.0))
		u.shield_reduction = shield_cut if u.shield_time_left > 0.0 else 0.0
		u.signature_charge = float(d.get("signature_charge", 0.0))
		u.signature_cooldown = float(d.get("signature_cooldown", 0.0))
		u.is_partner = bool(d.get("is_partner", false))
		u.partner_time_left = float(d.get("partner_time_left", 0.0))
		u.partner_skill_used = bool(d.get("partner_skill_used", false))
		u.partner_cooldown = float(d.get("partner_cooldown", 0.0))
		u.signature_ready_time = float(d.get("signature_ready_time", 0.0))
		u.statuses.clear()
		u.status_sources.clear()
		u.status_carry.clear()
		var st_snap: Variant = d.get("statuses", {})
		if st_snap is Dictionary:
			for sid in st_snap:
				u.statuses[String(sid)] = float((st_snap as Dictionary)[sid])
		_prev_positions[uid] = u.position
	projectiles = []
	for item in snap.get("projectiles", []):
		var p: Dictionary = item
		projectiles.append({
			"id": String(p.get("id", "")),
			"move_id": String(p.get("move_id", "")),
			"owner_id": String(p.get("owner_id", "")),
			"side": String(p.get("side", "")),
			"position": _vec(p.get("position")),
			"velocity": _vec(p.get("velocity")),
			"travel_left": float(p.get("travel_left", 0.0)),
			"target_id": "",
			"ended": false,
		})
	telegraphs = []
	for item in snap.get("telegraphs", []):
		var t: Dictionary = item
		telegraphs.append({
			"id": String(t.get("id", "")),
			"unit_id": String(t.get("unit_id", "")),
			"side": String(t.get("side", "")),
			"move_id": String(t.get("move_id", "")),
			"shape": String(t.get("shape", "circle")),
			"center": _vec(t.get("center")),
			"origin": _vec(t.get("origin")),
			"direction": _vec(t.get("direction")),
			"radius": float(t.get("radius", 0.0)),
			"length": float(t.get("length", 0.0)),
			"width": float(t.get("width", 0.0)),
			"time_left": float(t.get("time_left", 0.0)),
			"windup": float(t.get("windup", 0.0)),
		})
	barrels = []
	for item in snap.get("barrels", []):
		var b: Dictionary = item
		barrels.append({
			"id": String(b.get("id", "")),
			"position": _vec(b.get("position")),
			"hp": int(b.get("hp", 0)),
			"max_hp": int(b.get("max_hp", 0)),
			"state": String(b.get("state", "warning")),
			"time_left": float(b.get("time_left", 0.0)),
		})
	var hand_snap: Array = snap.get("hand", []) if snap.get("hand", []) is Array else []
	var viewer := String(snap.get("viewer_side", ""))
	if viewer == "" and not hand_snap.is_empty():
		# 兼容不带 viewer_side 的快照：从实例 id（"<side>_c<n>"）推断
		var first_id := String((hand_snap[0] as Dictionary).get("card_id", ""))
		for side in sides:
			if first_id.begins_with(side + "_"):
				viewer = side
	if not sides.has(viewer):
		viewer = ""
	var sides_snap: Dictionary = snap.get("sides", {}) if snap.get("sides", {}) is Dictionary else {}
	rules.load_snapshot(self, sides_snap, viewer, hand_snap)
	_events = []
	_accumulator = 0.0


# 按快照重建席位结构（mode / sides / side_teams 及各按席位字典的键）。镜像不推进，所有席位的战术 AI
# 一律关闭（席位未变化时也关闭）；席位变化时删除旧席位在各按席位字典里的残留键。
func _load_seats(snap: Dictionary) -> void:
	var new_mode := String(snap.get("mode", "1v1"))
	if not MODES.has(new_mode):
		new_mode = "1v1"
	var new_sides: Array[String] = []
	var order: Variant = snap.get("side_order", [])
	if order is Array and not (order as Array).is_empty():
		for s in order:
			new_sides.append(String(s))
	else:
		new_sides = canonical_sides(new_mode)
	var st_snap: Dictionary = snap.get("side_teams", {}) if snap.get("side_teams", {}) is Dictionary else {}
	var new_teams := {}
	for s in new_sides:
		new_teams[s] = String(st_snap.get(s, canonical_team(s)))
	mode = new_mode
	side_teams = new_teams
	if new_sides != sides:
		sides = new_sides
		for d in [draw_rng, _tactics, _tactics_enabled, _tactics_profile, arena.flipped_sides]:
			for s in (d as Dictionary).keys():
				if not sides.has(String(s)):
					(d as Dictionary).erase(s)
		for s in sides:
			arena.set_side_flipped(s, team_of(s) == "B")
			if not draw_rng.has(s):
				# 镜像不抽牌；只为保持按席位字典完整
				var r := RandomNumberGenerator.new()
				r.seed = derive_seed(0, "draw:" + s)
				draw_rng[s] = r
			if not _tactics.has(s):
				_tactics[s] = TacticsAI.new(s)
				_tactics_profile[s] = "default"
		rules.ensure_sides(self)
	for s in sides:
		_tactics_enabled[s] = false


static func _vec(v: Variant) -> Vector2:
	match typeof(v):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return Vector2(v)
		TYPE_ARRAY:
			var a: Array = v
			if a.size() >= 2:
				return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO
