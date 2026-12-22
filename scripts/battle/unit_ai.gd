extends RefCounted

# 场上单位 AI（v5）：职业画像驱动的决策层 + 平滑移动层。
# - 决策层（每 roles.*.decision_interval 内随机时长一次，随机数只来自 sim.rng）：选目标（主战 / 伙伴 / 木桶，
#   taunt 优先）、按 range_factor / wander_angle_deg / strafe_weight 选一个锚定在目标上的短期位置点，
#   肉盾挡在伙伴与敌人之间、辅助躲在伙伴身后。
# - 移动层（每 tick）：朝目标点连续移动，方向变化受 MAX_TURN_DEG_PER_SEC 限制，接近时减速、到达后停下；
#   与其他单位沿切向避让，不逐帧重抽方向。
# - 保留 v2：来袭投射物横向闪避、敌方绝招预警区域内优先移出、施放绝招期间原地不动。
# - 技能：常规招式（melee / projectile / heal / status / field）按需使用；伙伴在助战期内最多一次伙伴技能；
#   主战到最终阶段且专属牌超过手动优先窗口时自动释放同一张牌。
# v5：控制状态（睡眠 / 眩晕 / 麻痹短停）下原地不动、不出手；保护招式在被瞄准 / 绝招预警将结算 / 投射物将命中时使用；
#   效果类招式（自增益在交战时、对敌减益 / 控制在目标未持有且不免疫时、范围增益 / 减益在范围内有合适对象时）；
#   power <= 0 的 melee / projectile 带状态时视为对敌状态招式，不当作普通攻击。
# 只读写传入的单位与 sim 状态；状态变化统一经 sim.set_unit_state 发 ai_state_changed。
# v4 队伍：敌我一律按队伍判断（sim.same_team / enemy_on_field_units），目标只选敌队在场单位；
# 治疗 / 增益 / 护卫可作用于同队（含 2v2 队友席位）的在场单位，本席位单位优先。
# 这里的常量是行为比例与反应参数，不涉及费用、伤害、时长等平衡数值（那些全部来自配置）。
# v7：共享移动层只读 u.move_style（ranged / melee / tank / support，画像来自 config.move_styles）；u.role 是五定位，
#   由 role_tactics.gd 在出手与走位前给出意图（目标点覆盖 / 压住火力 / 不撤退）并发 ai_decision。
#   个性层：临时姿态 immobile / no_attack、强制位移（击退 / 自身突进）期间不转向不移动；出手节拍 × sim.action_interval_multiplier；
#   入场结束、前摇开始、突进开始 / 结束时通知 sim.identity（enter / enemy_windup / cast / dash_end 触发）。
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const RoleTactics := preload("res://scripts/battle/role_tactics.gd")
const MovementPlanner := preload("res://scripts/battle/movement_planner.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const TIME_EPSILON := 0.000001
const SKILL_EVADE_LEAD := 0.19
const SKILL_EVADE_GRACE := 0.22
const SKILL_EVADE_SLIDE := 0.16
const ADVENTURE_APPROACH_SECONDS := 0.58
const ADVENTURE_APPROACH_RETRY := 2.8
const DEFENSE_REPLY_WINDOW := 0.85
const DEFENSE_REPLY_PAUSE := 0.15
const DEFENSE_REPLY_STEP := 28.0
# 转向速率上限（度/秒）：所有移动方向变化都经此平滑，避免逐帧方向突变。
const MAX_TURN_DEG_PER_SEC := 600.0
# 到达目标点的判定距离、减速半径与最低速度比例（像素 / 比例）。
const ARRIVE_RADIUS := 5.0
const SLOW_RADIUS := 22.0
const MIN_SPEED_SCALE := 0.52
# 与其他单位保持的额外间隙（像素）。
const BODY_GAP := 2.0
# 软避让区宽度（像素）：在此范围内逐渐削弱朝向其他单位的速度分量，避免逐 tick 开关造成抖动。
const BODY_SOFT := 14.0
# 贴着其他单位推不动时沿侧面绕行一小段，避免一直原地踏步。
const BLOCKED_SECONDS := 0.2
const DETOUR_SECONDS := 0.65
const HOLD_HYSTERESIS := 12.0
# 远程单位在等待下一次出手时偶尔沿攻击距离侧移；目标固定一小段时间，不逐帧重抽。
const HOLD_STEP_DEG := 32.0
const HOLD_STEP_GAP := 2.4
const HOLD_STEP_LIMIT := 0.9
# 目标点离边界的最小距离（在单位半径之外，像素）。
const WALL_MARGIN := 14.0
# 侧移弧（度）：strafe_weight × 此值叠加到随机角度上；每次决策换向的概率。
const STRAFE_ARC_DEG := 50.0
const STRAFE_FLIP_CHANCE := 0.35
# 选位时依次尝试的偏转角（度），避开预警区域 / 墙角 / 队友身位。
const GOAL_TRY_ANGLES := [0.0, 35.0, -35.0, 70.0, -70.0, 110.0, -110.0, 180.0]
# 目标选择：距离归一化、当前目标黏性、对入场保护目标的惩罚、taunt 优先。
const TARGET_DIST_NORM := 300.0
const TARGET_STICKY := 0.25
const TARGET_ENTERING_PENALTY := 5.0
const TARGET_TAUNT_BONUS := 10.0
# 远程招式：距离小于 preferred_range × 此比例且近战就绪时先近战。
const MIN_FIRE_RATIO := 0.45
# 近战 / 肉盾在近战就绪时切入到 melee range × 此比例。
const ENGAGE_RATIO := 0.6
# 木桶：近距离判定、敌人不可打时转火的最大距离、单次专注上限与放弃后的冷却（秒）。
const BARREL_NEAR := 110.0
const BARREL_IDLE_RANGE := 320.0
const BARREL_FOCUS_MAX := 5.0
const BARREL_GIVEUP := 8.0
# 辅助与伙伴技能阈值（HP 比例 / 秒 / 像素）。
const SELF_HEAL_HP := 0.6
const ALLY_HEAL_HP := 0.7
const GUARD_ALLY_HP := 0.75
const PARTNER_LAST_CALL := 2.0
# 伙伴技能前摇结束到退场之间的余量 = 2 个 tick + 此值（秒）：在场时间与前摇都按 tick 扣减，
# 取整后最坏差两拍；按 tick_delta 推导，换 tick_rate（如 10 Hz）时仍保证退场前结算
const PARTNER_RESOLVE_EPSILON := 0.01
const ENGAGED_RANGE := 300.0
const DASH_MIN_EDGE := 30.0
const DASH_HIT_EDGE := 6.0
# dash 超时仍未贴身时，按近战射程 × 此值判定是否命中（与 battle_sim.MELEE_REACH_TOLERANCE 一致）。
const DASH_REACH_TOLERANCE := 1.5
const DASH_COUNTER_GRACE := 0.65
const MELEE_REPLY_GRACE := 0.16
const PARRY_GRACE := 0.24
const DASH_DODGE_CHANCE := {"speedster": 0.65, "attacker": 0.55, "defender": 0.35, "supporter": 0.50, "all_rounder": 0.45}
const MELEE_STEP_CHANCE := {"speedster": 0.62, "attacker": 0.46, "all_rounder": 0.42, "supporter": 0.37, "defender": 0.18}
const MELEE_STEP_MAX := 78.0
# v2 闪避：敌方投射物预计在此秒数内飞到、且最近距离 < 半径 + DODGE_MARGIN 的才视为威胁。
const DODGE_HORIZON := 0.8
const DODGE_MARGIN := 6.0
# 每颗来袭投射物只掷一次是否反应及反应延迟（秒），可观察但不必躲。
const DODGE_CHANCE := 0.55
const DODGE_REACT_MIN := 0.05
const DODGE_REACT_MAX := 0.25
const ZONE_EXIT_MARGIN := 4.0
# 保护：威胁预计在（保护前摇 + 此余量）秒内落到自己身上时开保护。
const PROTECT_MARGIN := 0.2
# 只对 power 不低于此值的敌方招式开保护（避免为轻攻击浪费保护）。
const PROTECT_MIN_POWER := 12.0

enum UtilityMoves { ALL, ADVENTURE, STANDARD }

var _memory: Dictionary = {}   # unit_id -> 每个单位的 AI 记忆
var roles = RoleTactics.new()  # 五定位战术包（按单位记忆）


func _mem(u) -> Dictionary:
	if not _memory.has(u.id):
		_memory[u.id] = {
			"heading": Vector2.ZERO, "moving": false,
			"blocked_time": 0.0, "detour_until": -1, "detour_dir": Vector2.ZERO,
			"holding": false, "hold_target": "",
			"direct_holding": false, "direct_target": "", "direct_mode": "",
			"step_goal": Vector2.ZERO, "step_until": -1, "next_step_tick": -1,
			"anchor": "", "goal_rel": Vector2.ZERO, "has_goal": false,
			"decide_tick": -1, "retarget_tick": -1, "target": "",
			"strafe_sign": 1.0 if u.team == "A" else -1.0,
			"retreat_armed": true,
			"pressing": false, "press_until_tick": -1,
			"chase_time": 0.0,
			"barrel_focus": 0.0, "barrel_giveup": 0.0,
			"dash": {},
			"seen": {},   # 投射物 / 预警 id -> {react, at_tick, sign}
			"zone_plan": {}, "pursuit": {}, "riposte": "",
		}
	return _memory[u.id]


# 单位离场/倒地时清掉记忆。
func forget(unit_id: String) -> void:
	_memory.erase(unit_id)
	roles.forget(unit_id)


# 被睡眠 / 眩晕打断：取消进行中的突进（前摇已由 sim 清除）。
func interrupt(u) -> void:
	if _memory.has(u.id):
		_memory[u.id]["dash"] = {}
		_memory[u.id].erase("dash_followup")
		_memory[u.id]["moving"] = false


# 取消进行中的突进记忆（个性击退 / 瞬移 / 开始施放绝招）；返回之前是否在突进。
func cancel_dash(u) -> bool:
	if not _memory.has(u.id):
		return false
	_memory[u.id].erase("dash_followup")
	if (_memory[u.id]["dash"] as Dictionary).is_empty():
		return false
	_memory[u.id]["dash"] = {}
	_memory[u.id]["moving"] = false
	return true


func bend_dash(sim, runner, source, move_id: String, degrees: float) -> bool:
	var dash: Dictionary = _mem(runner)["dash"]
	if dash.is_empty():
		return false
	if dash.has("bent"):
		return true
	var heading: Vector2 = runner.facing
	var dash_target = sim.units.get(runner.target_id)
	if dash_target != null:
		var running_move: Dictionary = sim.config.move(dash["move_id"])
		var profile: Dictionary = sim.config.attack_pattern(runner.form_id, dash["move_id"])
		if float(profile.get("recovery", running_move.get("dash_miss_recovery", 0.0))) <= 0.0:
			heading = runner.position.direction_to(dash_target.position)
	var cross: float = heading.cross(source.position - runner.position)
	var side := -1.0 if cross < -0.001 else 1.0
	runner.facing = heading.rotated(deg_to_rad(degrees) * side)
	dash["bent"] = true
	if dash.has("trail_origin"):
		# The delayed cut should follow the post-deflection leg of the rush.
		dash["trail_origin"] = runner.position
	sim.emit_event("dash_bent", {"unit_id": runner.id, "side": runner.side, "move_id": move_id,
		"origin": source.position, "position": runner.position, "previous_direction": heading, "direction": runner.facing})
	return true


# 每 tick 由 sim 对每个在场单位（主战与伙伴）调用一次。
func update(sim, u, dt: float) -> void:
	var attack_time := dt * (2.0 if u.has_status("mirror_transform") else 1.0)
	_tick_move_cooldowns(u, attack_time / sim.move_cooldown_time_multiplier(u))
	u.action_cooldown = maxf(0.0, u.action_cooldown - attack_time)
	var mem := _mem(u)
	if float(mem["barrel_giveup"]) > 0.0:
		mem["barrel_giveup"] = maxf(0.0, float(mem["barrel_giveup"]) - dt)
	if sim.is_clashing(u.id) or UltimatePatterns.sky_flight_active(sim, u):
		mem["moving"] = false
		return
	if u.state == "channeling":
		# 施放绝招期间原地不动，计时与结算由 sim 负责
		mem["moving"] = false
		return
	if u.state == "entering":
		mem["moving"] = false
		u.action_time_left -= dt
		if u.action_time_left <= TIME_EPSILON:
			u.action_time_left = 0.0
			sim.set_unit_state(u, "idle", "")
			sim.identity.on_enter(sim, u)
		return
	if u.state == "recovering":
		u.action_time_left = maxf(0.0, u.action_time_left - dt)
		if u.action_time_left > TIME_EPSILON:
			return
		sim.set_unit_state(u, "idle", u.target_id)
	# 控制状态：原地不动、不出手（进行中的前摇在麻痹短停时照常完成；睡眠 / 眩晕施加时已被打断）
	if u.state != "attacking" and sim.is_incapacitated(u):
		mem.erase("dash_followup")
		mem["moving"] = false
		if u.state != "idle":
			sim.set_unit_state(u, "idle", u.target_id)
		return
	# v7 强制位移（击退 / 自身突进）中：不转向、不移动、不做新决策（进行中的普通前摇照常计时）
	if sim.identity.is_displaced(u):
		mem["moving"] = false
		if u.state != "attacking":
			return
	if u.state == "attacking":
		mem["moving"] = false
		if not (mem["dash"] as Dictionary).is_empty():
			_dash_step(sim, u, dt)
			return
		var mv: Dictionary = sim.config.move(u.current_move_id)
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, u.current_move_id)
		if float(mv.get("dash_miss_recovery", 0.0)) <= 0.0 and not AttackPatterns.locks_facing(profile):
			var tpos := _target_pos(sim, u.target_id)
			if tpos.x > -9000.0:
				_face(u, tpos)
		u.action_time_left -= dt
		if u.action_time_left > TIME_EPSILON:
			return
		u.action_time_left = 0.0
		if String(mv.get("kind", "")) == "dash":
			_start_dash(sim, u, mv)
			return
		# 前摇结束：结算，然后同一 tick 内立即决定下一步
		sim.resolve_attack(u)
		u.current_move_id = ""
		if mv.has("evade_distance"):
			if u.state == "attacking":
				sim.set_unit_state(u, "idle", "")
			return
		if sim.is_over or not u.is_on_field() or u.state == "recovering":
			return
	if _try_dash_followup(sim, u, mem):
		return
	_think(sim, u, dt)


func _tick_move_cooldowns(u, dt: float) -> void:
	for move_id in u.move_cooldowns.keys():
		var left: float = float(u.move_cooldowns[move_id])
		if left > 0.0:
			var rest: float = left - dt
			u.move_cooldowns[move_id] = rest if rest > TIME_EPSILON else 0.0


# Structural callers also see a usable later move instead of a cooling first slot.
# When none is ready, plan around the earliest cooldown; ties prefer usable reach.
func _pick_move(sim, u, kind: String) -> String:
	var best := ""
	var wait := INF
	var reach := -1.0
	for move_id in u.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		var move_kind := String(mv.get("kind", ""))
		if not (move_kind == kind or (kind == "projectile" and move_kind == "volley")) or float(mv.get("power", 0.0)) <= 0.0:
			continue
		var left := _cooldown_left(u, move_id)
		var r := float(mv.get("range", 0.0))
		if left < wait - TIME_EPSILON or (absf(left - wait) <= TIME_EPSILON and r > reach):
			best = move_id
			wait = left
			reach = r
	return best


func _cooldown_left(u, move_id: String) -> float:
	if move_id == "":
		return INF
	return float(u.move_cooldowns.get(move_id, 0.0))


# 最终配招可能在姿态之后被覆盖；没有近战伤害招式时不沿用贴身画像。
# 只修共享走位层，保留单位的定位、姿态与肉盾护卫等职业战术。
func _movement_style(sim, u) -> String:
	if u.move_style in ["melee", "tank"] and _pick_move(sim, u, "melee") == "" and _pick_move(sim, u, "dash") == "" and _pick_move(sim, u, "projectile") != "":
		return "support" if u.role == "supporter" else "ranged"
	return u.move_style


func _profile(sim, u) -> Dictionary:
	return sim.config.move_style(_movement_style(sim, u))


# 同队另一只在场单位：优先本席位（主战的伙伴 / 伙伴的主战），否则取最近的队友席位单位（2v2）。
func _ally(sim, u):
	var best = null
	for o in sim.allied_on_field_units(u.side):
		if o.id == u.id:
			continue
		if o.side == u.side:
			return o
		if best == null or u.position.distance_to(o.position) < u.position.distance_to(best.position):
			best = o
	return best


# ---------------------------------------------------------------- 主流程

func _think(sim, u, dt: float) -> void:
	var style := _movement_style(sim, u)
	_forget_stale(sim, u)
	var mem := _mem(u)
	# v7 临时姿态：immobile 不移动，no_attack 不发起新动作（缩壳 / 侧移后的停顿等）
	var temp: Dictionary = sim.identity.temp_flags(u)
	var no_act: bool = bool(temp.get("no_attack", false)) or sim.training_actions_disabled(u)
	var immobile := bool(temp.get("immobile", false))
	if no_act and immobile:
		_stop(u)
		if u.state != "idle":
			sim.set_unit_state(u, "idle", u.target_id)
		return
	# -1) 保护：被瞄准 / 预警将结算 / 投射物将命中
	if not no_act and _try_protect(sim, u):
		return
	if not no_act and not immobile and _try_skill_evasion(sim, u):
		return
	if not no_act and u.action_cooldown <= 0.10 and _try_beam_reply(sim, u):
		return
	# 0) 位于敌方绝招预警区域内（反应延迟过后）：优先移出
	var zone = _zone_threat(sim, u) if not immobile else null
	if zone != null:
		if _flee_zone(sim, u, zone, dt):
			return
	# 突进前摇是可读的威胁，目标有机会横移脱离冲锋线。
	var dash_dodge := _dash_dodge_dir(sim, u) if not immobile and sim.effective_speed(u) > TIME_EPSILON else Vector2.ZERO
	if dash_dodge != Vector2.ZERO:
		sim.set_unit_state(u, "seeking", u.target_id)
		_steer(sim, u, dash_dodge, 1.55, INF, dt)
		return
	if not no_act and u.action_cooldown <= MELEE_REPLY_GRACE and _try_melee_reply(sim, u):
		return
	if not immobile and _try_melee_backstep(sim, u):
		return
	if not no_act and _try_riposte(sim, u, dt, zone == null and not immobile):
		return
	if not no_act and u.action_cooldown <= PARRY_GRACE and _try_break_enemy_hold(sim, u):
		return
	# 1) 自动绝招（主战、最终阶段、手动优先窗口已过、有合适目标）
	if not no_act and not u.is_partner and _try_auto_signature(sim, u):
		return
	# 2) 伙伴技能（助战期内最多一次）
	if not no_act and u.action_cooldown <= TIME_EPSILON and u.is_partner and not u.partner_skill_used and _try_partner_skill(sim, u):
		return
	# Let a ready blade answer incoming fire before the unit spends its next action on utility.
	if not no_act and u.action_cooldown <= PARRY_GRACE and _try_cut_projectiles(sim, u):
		return
	# Adventure utility in the third slot has the same priority as an offensive third move.
	var adventure := _has_adventure_move(u)
	var can_start: bool = not no_act and u.action_cooldown <= TIME_EPSILON and not _partner_holding_for_guard(sim, u)
	if can_start and _try_utility(sim, u, UtilityMoves.ADVENTURE if adventure else UtilityMoves.ALL):
		return
	# 4) 目标：决策时刻重选，当前目标失效时立即重选
	var t := _current_target(sim, u, dt)
	if t.is_empty():
		if adventure and can_start and _try_utility(sim, u, UtilityMoves.STANDARD):
			return
		_stop(u)
		sim.set_unit_state(u, "idle", "")
		return
	# 5) 来袭投射物：横向闪避
	var dodge := _projectile_dodge_dir(sim, u, true) if not immobile else Vector2.ZERO
	if dodge != Vector2.ZERO:
		sim.set_unit_state(u, "seeking", String(t["id"]))
		_steer(sim, u, dodge, 1.0, INF, dt)
		return
	if not no_act and _try_defense_followup(sim, u, dt, zone == null and not immobile):
		return
	if not no_act and bool(t["attackable"]) and _try_counter(sim, u, t, dt, zone == null and not immobile):
		return
	# 5b) v7 定位战术包：意图（目标点覆盖 / 压住火力 / 不撤退），进入模式时发 ai_decision
	var intent: Dictionary = roles.think(sim, u, self, t, dt)
	if not no_act and not immobile and zone == null and not bool(intent.get("hold_fire", false)) \
			and _try_adventure_approach(sim, u, t, dt):
		return
	# Prepare a linked move when its target and cooldown give it a chance to land.
	if can_start and _try_followup_setup(sim, u, t):
		return
	# 6) 出手
	if can_start and bool(t["attackable"]) and (zone != null or not bool(intent.get("hold_fire", false)) or _can_fire_before_reposition(sim, u, t, intent)) \
			and _try_attack(sim, u, t):
		return
	if adventure and can_start and _try_utility(sim, u, UtilityMoves.STANDARD):
		return
	if immobile:
		_stop(u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		_face(u, t["pos"])
		return
	if zone != null:
		# No safer reachable route: utilities/attacks above remain available,
		# but do not waste the remaining warning time shuffling inside the blast.
		_stop(u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		_face(u, t["pos"])
		return
	if sim.gym != null:
		# 道馆的场地规则：浪来了上礁石、换风了去上风口、抢便当。
		var spot: Variant = sim.gym.goal(sim, u, t)
		if spot is Vector2:
			intent["goal"] = spot
	if intent.has("goal") and not _goal_in_telegraph(sim, u, Vector2(intent["goal"])):
		_move_direct(sim, u, t, Vector2(intent["goal"]), dt)
		return
	# 7) 走位：决策时刻选短期位置点，之后平滑移动
	var edge: float = u.position.distance_to(t["pos"]) - u.radius - float(t["radius"])
	var melee_id := _pick_move(sim, u, "melee")
	if (style == "melee" or style == "tank") and melee_id != "" and edge > float(sim.config.move(melee_id).get("range", 0.0)) * 1.25:
		mem["chase_time"] = float(mem["chase_time"]) + dt
	else:
		mem["chase_time"] = 0.0
	var prof := _profile(sim, u)
	var retreat_at: float = u.preferred_range * float(prof.get("retreat_when_closer_than", 0.0))
	if bool(intent.get("no_retreat", false)):
		retreat_at = 0.0
	if retreat_at > 0.0 and edge < retreat_at:
		if bool(mem["retreat_armed"]):
			mem["retreat_armed"] = false
			mem["decide_tick"] = -1
	elif retreat_at > 0.0 and edge > retreat_at * 1.2:
		mem["retreat_armed"] = true
	if int(sim.tick) >= int(mem["decide_tick"]) or not bool(mem["has_goal"]) or String(mem["anchor"]) != String(t["id"]):
		_decide_goal(sim, u, t)
	elif _goal_in_telegraph(sim, u, _goal_pos(sim, u, t)):
		_decide_goal(sim, u, t)
	_move_to_goal(sim, u, t, dt)


# ---------------------------------------------------------------- 目标

# 目标描述：{id, pos, radius, unit(或 null), barrel(或 {}), attackable}；无可用目标返回 {}。
func _target_info(sim, target_id: String) -> Dictionary:
	if target_id == "":
		return {}
	var b: Dictionary = sim.find_barrel(target_id)
	if not b.is_empty():
		if String(b["state"]) != "landed":
			return {}
		return {"id": target_id, "pos": b["position"], "radius": sim.barrel_radius(), "unit": null, "barrel": b, "attackable": true}
	var t = sim.units.get(target_id)
	if t == null or not t.is_alive() or not t.is_on_field():
		return {}
	return {"id": target_id, "pos": t.position, "radius": t.radius, "unit": t, "barrel": {}, "attackable": t.is_targetable()}


func _target_pos(sim, target_id: String) -> Vector2:
	var t := _target_info(sim, target_id)
	return Vector2(t["pos"]) if not t.is_empty() else Vector2(-9999, -9999)


func _current_target(sim, u, dt: float) -> Dictionary:
	var mem := _mem(u)
	var cur := _target_info(sim, String(mem["target"]))
	var is_barrel := not cur.is_empty() and not (cur["barrel"] as Dictionary).is_empty()
	if is_barrel:
		mem["barrel_focus"] = float(mem["barrel_focus"]) + dt
		if float(mem["barrel_focus"]) > BARREL_FOCUS_MAX:
			mem["barrel_giveup"] = BARREL_GIVEUP
			cur = {}
	else:
		mem["barrel_focus"] = 0.0
	# taunt 出现时立即改打嘲讽单位
	var taunter = _taunting_enemy(sim, u)
	if taunter != null and (cur.is_empty() or String(cur["id"]) != taunter.id):
		cur = {}
	var need := cur.is_empty() or not bool(cur["attackable"]) or int(sim.tick) >= int(mem["retarget_tick"])
	if need:
		var picked := _pick_target(sim, u)
		if String(picked.get("id", "")) != String(mem["target"]):
			mem["barrel_focus"] = 0.0
		cur = picked
		mem["target"] = String(cur.get("id", ""))
		# 下次例行重选：与决策层同节奏（取画像区间中值，不额外抽随机数）
		var interval: Array = _profile(sim, u).get("decision_interval", [1.0, 1.0]) if _profile(sim, u).get("decision_interval", [1.0, 1.0]) is Array else [1.0, 1.0]
		var secs: float = (float(interval[0]) + float(interval[interval.size() - 1])) * 0.5
		mem["retarget_tick"] = int(sim.tick) + maxi(1, int(round(secs * float(sim.tick_rate))))
	return cur


func _taunting_enemy(sim, u):
	var best = null
	for e in sim.targetable_enemies(u.side):
		if sim.is_taunting(e) and (best == null or u.position.distance_to(e.position) < u.position.distance_to(best.position)):
			best = e
	return best


# 按职业画像评分：距离、追残血、肉盾护卫、taunt 优先、当前目标黏性；木桶按 barrel_interest 有限度转火。
func _pick_target(sim, u) -> Dictionary:
	var mem := _mem(u)
	var prof := _profile(sim, u)
	var chase: float = float(prof.get("chase_low_hp_weight", 0.0))
	var guard: float = float(prof.get("guard_ally_weight", 0.0))
	var ally = _ally(sim, u)
	var best = null
	var best_score := -INF
	var any_attackable := false
	for e in sim.enemy_on_field_units(u.side):
		if not e.is_alive():
			continue
		var score: float = -u.position.distance_to(e.position) / TARGET_DIST_NORM + chase * (1.0 - e.hp_ratio())
		score -= sim.field_target_penalty(e, e.id != String(mem["target"]))
		if ally != null and guard > 0.0:
			score += guard * (1.0 - clampf(ally.position.distance_to(e.position) / TARGET_DIST_NORM, 0.0, 1.0)) * 0.5
		if e.id == String(mem["target"]):
			score += TARGET_STICKY
		if not e.is_targetable():
			score -= TARGET_ENTERING_PENALTY
		else:
			any_attackable = true
			if sim.is_taunting(e):
				score += TARGET_TAUNT_BONUS
		if score > best_score:
			best_score = score
			best = e
	var barrel := _barrel_choice(sim, u, any_attackable, prof)
	if not barrel.is_empty():
		return _target_info(sim, String(barrel["id"]))
	if best == null:
		return {}
	return _target_info(sim, best.id)


# 木桶转火：敌人暂时不可打且木桶不远，或木桶很近 / 快破时按 barrel_interest 掷一次。放弃冷却期间不转火。
func _barrel_choice(sim, u, any_attackable: bool, prof: Dictionary) -> Dictionary:
	var mem := _mem(u)
	if float(mem["barrel_giveup"]) > 0.0:
		return {}
	var interest: float = float(prof.get("barrel_interest", 0.0))
	if interest <= 0.0:
		return {}
	var nearest := {}
	var nd := INF
	for b in sim.barrels:
		if String(b["state"]) != "landed":
			continue
		var d: float = u.position.distance_to(b["position"])
		if d < nd:
			nd = d
			nearest = b
	if nearest.is_empty():
		return {}
	if String(mem["target"]) == String(nearest["id"]):
		return nearest
	if _taunting_enemy(sim, u) != null:
		return {}
	if not any_attackable and nd < BARREL_IDLE_RANGE:
		return nearest
	if nd < BARREL_NEAR and sim.rng.randf() < interest:
		return nearest
	var quick: bool = int(nearest["hp"]) <= int(nearest["max_hp"]) / 3
	if quick and nd < BARREL_NEAR * 2.0 and sim.rng.randf() < interest:
		return nearest
	return {}


# ---------------------------------------------------------------- 出手

func _has_adventure_move(u) -> bool:
	for move_id in u.move_ids:
		if String(move_id).begins_with("adventure_"):
			return true
	return false


# Adventure fighters take the first valid move tier. Other damage choices
# still use the usual score, including time-sensitive counterattacks.
func _attack_choice(sim, u, t: Dictionary, impact_limit: float = INF, riposte: bool = false, dash_followup: bool = false) -> String:
	var distance: float = u.position.distance_to(t["pos"])
	var edge: float = distance - u.radius - float(t["radius"])
	var enemy = t.get("unit")
	var adventure_order: bool = enemy != null and impact_limit == INF and not riposte \
		and _has_adventure_move(u)
	var basic_id := ""
	var ready_basic := ""
	var best := ""
	var best_score := -INF
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		var kind := String(mv.get("kind", ""))
		if kind not in ["melee", "projectile", "volley", "dash"] or float(mv.get("power", 0.0)) <= 0.0:
			continue
		var adventure_move: bool = String(mid).begins_with("adventure_")
		if adventure_order and basic_id == "" and not adventure_move:
			basic_id = mid
		if dash_followup:
			if not _is_dash_followup_move(mid, mv):
				continue
		elif _cooldown_left(u, mid) > TIME_EPSILON:
			continue
		if kind == "dash" and enemy == null:
			continue # Body dashes need a unit target; choose another move for barrels.
		if kind == "dash" and edge < float(mv.get("dash_min_edge", -INF)):
			continue # Authored approach moves can reserve their cooldown at contact.
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, mid)
		var pattern := String(profile.get("kind", ""))
		var contact := kind == "dash" or (kind == "melee" and pattern != "wave") or pattern == "orbiting_blades"
		if riposte and (kind != "melee" or (not profile.is_empty() and pattern not in AttackPatterns.CONTACT)):
			continue
		var reach := AttackPatterns.reach(profile, mv)
		if kind == "melee" and profile.is_empty() and impact_limit < INF and enemy != null and sim.is_close_melee_duel(u, enemy):
			reach = sim.melee_reach(mv) # A recovering enemy can be reached at the edge of contact.
		if (edge if contact else distance) > reach:
			continue
		var damage: float = sim.estimate_damage(u, enemy, mid, false) if enemy != null else float(sim.barrel_damage(u, mid))
		if enemy != null and mv.has("sketch_power_cap"):
			var copy_id: String = sim.sketch_projectile_id(u, mid, enemy)
			if copy_id != mid:
				damage = sim.estimate_damage(u, enemy, copy_id, false) * sim.sketch_power_scale(mv, sim.config.move(copy_id))
		if damage <= 0.0:
			continue
		var windup := maxf(0.05, float(mv.get("windup", 0.0)))
		var impact := windup
		if pattern in ["bomb", "beam"]:
			impact += float(profile["delay"])
		elif pattern in ["breath", "orbiting_blades", "shell_spin", "tail_wave", "body_drop"]:
			impact += float(profile["interval"])
		elif kind in ["projectile", "volley"] or pattern == "wave":
			impact += maxf(0.0, distance - u.radius) / maxf(1.0, float(profile.get("speed", mv.get("projectile_speed", 300.0))))
		elif kind == "dash":
			var speed: float = float(mv.get("dash_speed", 300.0))
			impact += maxf(0.0, edge) / maxf(1.0, speed)
		if impact > impact_limit:
			continue
		if adventure_order:
			if adventure_move:
				if not sim.is_protected(enemy):
					return mid
				continue
			if mid == basic_id:
				ready_basic = mid
				continue
		var score := damage / (0.8 + impact)
		if riposte:
			score = 1.0 / maxf(0.05, impact)
		if kind == "melee":
			score *= 1.15 # Prefer contact attacks when already beside the target.
		var status := String(mv.get("status", ""))
		if enemy != null and status != "" and _status_useful(sim, enemy, status, true):
			score *= 1.2
			if not riposte and mv.has("control_opportunity") and _control_opportunity(sim, u, enemy, mv) != "":
				score *= 2.5
		if enemy != null:
			score *= 1.0 + _ready_combo_bonus(sim, u, enemy, mid, mv)
		# A conservative single-hit finisher beats speculative multi-shot damage.
		if enemy != null:
			var crit: Dictionary = sim.config.section("combat").get("crit", {})
			var expectation: float = 1.0 + sim.crit_rate(u, enemy, mid) * (maxf(1.0, float(crit.get("mult", 1.5))) - 1.0)
			var conservative: float = damage / expectation * maxf(0.0, 1.0 - sim.config.get_float("damage", "variance", 0.0))
			if conservative >= enemy.hp:
				score += 10000.0 / (1.0 + impact)
		if score > best_score + TIME_EPSILON:
			best = mid
			best_score = score
	return ready_basic if ready_basic != "" else best


# Short-range techniques can spend part of one action closing distance.
# A missed approach leaves a pause before trying again against a kiting target.
func _try_adventure_approach(sim, u, target: Dictionary, dt: float) -> bool:
	var enemy = target.get("unit")
	if enemy == null or not bool(target["attackable"]) or sim.is_protected(enemy) \
			or u.hp_ratio() < 0.35 or not sim.identity.can_self_move(sim, u):
		return false
	var mem := _mem(u)
	var now: float = sim.elapsed
	var continuing: bool = mem.get("adventure_approach_target", "") == enemy.id \
		and now < float(mem.get("adventure_approach_until", 0.0))
	if not continuing and now < float(mem.get("adventure_approach_retry", 0.0)):
		return false
	var offset: Vector2 = enemy.position - u.position
	var edge: float = offset.length() - u.radius - enemy.radius
	var speed: float = sim.effective_speed(u)
	for mid in u.move_ids:
		var move: Dictionary = sim.config.move(mid)
		if not bool(move.get("approach_when_ready", false)) or _cooldown_left(u, mid) > TIME_EPSILON:
			continue
		var reach := AttackPatterns.reach(sim.config.attack_pattern(u.form_id, mid), move)
		var step := edge - reach
		if step <= 0.0 or step > speed * ADVENTURE_APPROACH_SECONDS or u.action_cooldown > ADVENTURE_APPROACH_SECONDS \
				or sim.estimate_damage(u, enemy, mid, false) <= 0.0:
			continue
		var goal: Vector2 = u.position + offset.normalized() * (step + 8.0)
		if _goal_in_telegraph(sim, u, goal):
			continue
		if not continuing:
			mem["adventure_approach_target"] = enemy.id
			mem["adventure_approach_until"] = now + ADVENTURE_APPROACH_SECONDS
			mem["adventure_approach_retry"] = now + ADVENTURE_APPROACH_RETRY
		_move_direct(sim, u, target, goal, dt)
		return true
	return false


# Read existing, conditional move-specific combos (e.g. Eevee's feint -> Bite).
# This only values ready effects; it does not fire rules, spend counters, set
# ICDs, or roll proc chances while considering a move.
func _ready_combo_bonus(sim, u, enemy, mid: String, mv: Dictionary) -> float:
	var ident: Dictionary = sim.identity.identity_of(sim, u)
	var bonus := 0.0
	for rule in ident.get("rules", []):
		var trigger: Dictionary = rule.get("trigger", {})
		var required: Dictionary = trigger.get("require", {})
		var filter: Variant = trigger.get("moves")
		if str(trigger.get("on", "")) != "hit" or required.is_empty() or filter == null:
			continue
		var names: Array = filter if filter is Array else [filter]
		if not (names.has(mid) or names.has(sim.config.base_move_id(mid))):
			continue
		if not sim.identity.requires_ok(sim, u, required, {"target": enemy, "move_id": mid}):
			continue
		var icd := str(rule.get("id", ""))
		if str(rule.get("icd_scope", "self")) == "target":
			icd += "|" + str(enemy.id)
		if float(u.identity_state.get("icd", {}).get(icd, 0.0)) > TIME_EPSILON:
			continue
		var value := 0.0
		for effect in rule.get("effects", []):
			if str(effect.get("do", "")) == "bonus_damage":
				value += minf(0.5, float(effect.get("power", 0.0)) / maxf(1.0, float(mv.get("power", 0.0))))
			elif str(effect.get("do", "")) == "apply_status" and str(effect.get("to", "target")) == "target" and _status_useful(sim, enemy, str(effect.get("status", "")), true):
				value += 0.35
		bonus += value * clampf(float(rule.get("chance", 1.0)), 0.0, 1.0)
	return minf(bonus, 0.9)


func _control_opportunity(sim, u, enemy, move: Dictionary) -> String:
	if enemy == null or sim.is_protected(enemy):
		return ""
	var cue := String(move.get("control_opportunity", ""))
	var velocity: Vector2 = enemy.velocity
	var line: Vector2 = u.position.direction_to(enemy.position)
	var closing := -velocity.dot(line)
	match cue:
		"intercept":
			var edge: float = u.position.distance_to(enemy.position) - u.radius - enemy.radius
			if edge > 48.0 and enemy.move_style in ["melee", "tank"]:
				var dashing: bool = enemy.state == "attacking" and enemy.target_id == u.id and enemy.facing.dot(-line) > 0.75 \
					and sim.config.move(enemy.current_move_id).get("kind") == "dash"
				if dashing or closing > maxf(24.0, sim.effective_speed(enemy) * 0.35):
					return cue
		"strafe":
			var lateral := absf(velocity.cross(line))
			if lateral > 32.0 and lateral > absf(closing) * 1.25:
				return cue
	return ""


func _try_attack(sim, u, t: Dictionary) -> bool:
	var mid := _attack_choice(sim, u, t)
	if mid == "":
		return false
	var move: Dictionary = sim.config.move(mid)
	var enemy = t.get("unit")
	var reason := ""
	if enemy != null and move.has("control_opportunity") and _status_useful(sim, enemy, String(move.get("status", "")), true):
		reason = _control_opportunity(sim, u, enemy, move)
	_start_attack(sim, u, t, mid, false, reason)
	return true


# A beam user can challenge another beam during its visible windup, when the
# two lanes and release timings will meet. Slow beams still need an early read.
func _try_beam_reply(sim, u) -> bool:
	var lanes: Array = []
	for move_id in u.move_ids:
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		if profile.get("kind") != "beam" or _cooldown_left(u, move_id) > TIME_EPSILON:
			continue
		if lanes.is_empty():
			lanes = _incoming_beams(sim, u)
			if lanes.is_empty():
				return false
		var move: Dictionary = sim.config.move(move_id)
		var release := float(move.get("windup", 0.0)) + float(profile["delay"])
		for opposing in lanes:
			if absf(release - float(opposing["time_left"])) > AttackPatterns.BEAM_CLASH_WINDOW:
				continue
			var enemy = sim.units.get(opposing["unit_id"])
			if enemy == null or not enemy.is_targetable() or sim.is_incapacitated(enemy):
				continue
			var lane := AttackPatterns.beam_lane(sim, u, u.position.direction_to(enemy.position), move, profile)
			if AttackPatterns.beam_contact(lane, opposing).x < 0.0:
				continue
			_start_attack(sim, u, _target_info(sim, enemy.id), move_id, true)
			return true
	return false


func _incoming_beams(sim, u) -> Array:
	var lanes: Array = []
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id:
			continue
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		if profile.get("kind") != "beam":
			continue
		var beam := AttackPatterns.beam_lane(sim, enemy, enemy.facing, sim.config.move(enemy.current_move_id), profile)
		if sim.telegraph_depth(beam, u.position, u.radius) > 0.0:
			beam["time_left"] = enemy.action_time_left + float(profile["delay"])
			beam["unit_id"] = enemy.id
			beam["move_id"] = enemy.current_move_id
			lanes.append(beam)
	for tele in sim.telegraphs:
		if sim.same_team(u.side, tele["side"]) or (tele.get("pattern") != "beam" and not sim._is_guardable_beam(tele)):
			continue
		if sim.telegraph_depth(tele, u.position, u.radius) > 0.0:
			lanes.append(tele)
	return lanes


# Active dodges choose a reachable side of the incoming line before committing.
func _try_skill_evasion(sim, u) -> bool:
	for move_id in u.move_ids:
		var move: Dictionary = sim.config.move(move_id)
		var distance := float(move.get("evade_distance", 0.0))
		if distance <= 0.0 or _cooldown_left(u, move_id) > TIME_EPSILON or not sim.identity.can_self_move(sim, u):
			continue
		if u.action_cooldown > float(move.get("evade_action_grace", SKILL_EVADE_GRACE)):
			continue
		var windup := float(move["windup"])
		var slide := 0.0 if bool(move.get("evade_blink", false)) else float(move.get("evade_slide_seconds", SKILL_EVADE_SLIDE))
		var ready: float = windup + slide + sim.tick_delta
		var horizon := ready + SKILL_EVADE_LEAD
		for lane in _incoming_beams(sim, u):
			var time_left := float(lane["time_left"])
			if time_left > horizon or time_left < ready:
				continue
			var landing := _evasion_landing(sim, u, lane, distance)
			if landing != u.position:
				_remember_evasion(sim, u, move_id, move, String(lane["unit_id"]), String(lane["move_id"]))
				_start_skill(sim, u, move_id, u.id, landing, false)
				return true
		for warning in sim.telegraphs:
			if warning.get("shape") != "circle" or sim.same_team(u.side, warning["side"]):
				continue
			var time_left := float(warning["time_left"])
			if time_left < ready or time_left > horizon or sim.telegraph_depth(warning, u.position, u.radius) <= 0.0:
				continue
			var threat: Dictionary = sim.config.move(warning["move_id"])
			if float(threat.get("power", 0.0)) <= 0.0:
				continue
			var landing := _evasion_landing(sim, u, warning, distance)
			if landing != u.position:
				_start_skill(sim, u, move_id, u.id, landing, false)
				return true
		var contact_landing := _evade_contact_windup(sim, u, distance, ready, horizon)
		if contact_landing != u.position:
			_start_skill(sim, u, move_id, u.id, contact_landing, false)
			return true
		for shot in sim.projectiles:
			if shot["ended"] or sim.same_team(u.side, shot["side"]):
				continue
			var velocity: Vector2 = shot["velocity"]
			var speed := velocity.length()
			if speed < 1.0:
				continue
			var from: Vector2 = shot["position"]
			var direction := velocity / speed
			var length := minf(float(shot["travel_left"]), speed * horizon)
			var padding := float(shot.get("hit_radius", 0.0))
			var time_hit: float = sim._segment_circle_t(from, from + direction * length, u.position, u.radius + padding) * length / speed
			if time_hit < ready:
				continue
			var lane := {"shape": "line", "origin": from, "direction": direction, "length": length, "width": padding * 2.0}
			var landing := _evasion_landing(sim, u, lane, distance)
			if landing == u.position:
				continue
			var origins: Dictionary = shot.get("dodge_origins", {})
			origins[u.id] = u.position
			shot["dodge_origins"] = origins
			_remember_evasion(sim, u, move_id, move, String(shot["owner_id"]), String(shot["id"]))
			_start_skill(sim, u, move_id, u.id, landing, false)
			return true
	return false


# A committed charge or a close swing can give a short-ranged fighter an
# escape window, even in a duel with no incoming projectiles.
func _evade_contact_windup(sim, u, distance: float, ready: float, horizon: float) -> Vector2:
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id or enemy.action_time_left <= TIME_EPSILON:
			continue
		var threat: Dictionary = sim.config.move(enemy.current_move_id)
		if float(threat.get("power", 0.0)) < PROTECT_MIN_POWER:
			continue
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		var time_left: float = enemy.action_time_left
		var warning := {}
		match String(threat.get("kind", "")):
			"melee":
				if profile.is_empty():
					warning = {"shape": "circle", "center": enemy.position, "radius": sim.melee_reach(threat) + enemy.radius}
				elif profile.get("kind") in AttackPatterns.CONTACT:
					warning = AttackPatterns.area(enemy.position, enemy.facing, enemy.radius, threat, profile)
			"dash":
				if float(profile.get("recovery", threat.get("dash_miss_recovery", 0.0))) <= 0.0:
					continue
				var offset: Vector2 = u.position - enemy.position
				var clearance: float = enemy.radius + DASH_HIT_EDGE * 0.5
				var gap: float = offset.dot(enemy.facing) - clearance - u.radius
				var speed: float = float(threat.get("dash_speed", 400.0))
				time_left += maxf(0.0, gap) / maxf(1.0, speed)
				warning = {"shape": "line", "origin": enemy.position, "direction": enemy.facing,
					"length": float(profile.get("distance", threat["range"])), "width": clearance * 2.0}
		if warning.is_empty() or time_left < ready or time_left > horizon or sim.telegraph_depth(warning, u.position, u.radius) <= 0.0:
			continue
		var landing := _evasion_landing(sim, u, warning, distance)
		if landing != u.position:
			return landing
	return u.position


func _evasion_landing(sim, u, lane: Dictionary, distance: float) -> Vector2:
	var headings: Array[Vector2] = []
	if lane.get("shape") in ["circle", "cone"]:
		var away: Vector2 = Vector2(lane["center"]).direction_to(u.position)
		if away.is_zero_approx():
			away = -u.facing
		headings = [away, away.rotated(PI / 3.0), away.rotated(-PI / 3.0)]
	else:
		var sideways := Vector2(lane["direction"]).orthogonal()
		if (u.position - lane["origin"]).dot(sideways) < 0.0:
			sideways = -sideways
		headings = [sideways, -sideways]
	for heading in headings:
		var stop: Vector2 = sim.arena.clamp_unit(u.position + heading * distance, u.radius)
		if u.position.distance_to(stop) > 1.0 and sim.telegraph_depth(lane, stop, u.radius) < -2.0 \
				and not sim.arena.is_unit_blocked(stop, u.radius):
			return stop
	return u.position


func _try_break_enemy_hold(sim, u) -> bool:
	for effect: Dictionary in sim.ultimate_effects:
		var tether: bool = effect.get("pattern") == UltimatePatterns.TETHER
		if tether:
			if effect.get("cut", false) or effect["target_id"] != u.id:
				continue
		elif effect.get("pattern") != "toss" or effect.get("rescued", false) \
				or not sim.config.move(effect["move_id"]).get("ally_can_break_grab", false):
			continue
		else:
			var victim = sim.units.get(effect.get("grabbed_id", ""))
			if victim == null or victim.id == u.id or not sim.same_team(u.side, victim.side):
				continue
		var owner = sim.units.get(effect["owner_id"])
		if owner == null or not owner.is_targetable() or sim.is_protected(owner) or sim.same_team(u.side, owner.side):
			continue
		var time_left: float = float(effect["duration"]) - float(effect["age"]) - sim.tick_delta
		var target := _target_info(sim, owner.id)
		var move := _attack_choice(sim, u, target, time_left, tether)
		if not move.is_empty():
			_start_attack(sim, u, target, move, true, "cut_tether" if tether else "rescue")
			return true
	return false


# Use a committed swing when a light shot will be inside its blade arc at
# release and would otherwise reach this unit. The same cooldown pays for it.
func _try_cut_projectiles(sim, u) -> bool:
	if sim.projectiles.is_empty():
		return false
	var parries: Array = u.move_ids.duplicate()
	for mid in u.move_ids:
		var follow := String(sim.config.move(mid).get("defense_followup", ""))
		if follow != "" and u.move_ids.has(follow) and _cooldown_left(u, follow) <= DEFENSE_REPLY_WINDOW:
			parries.erase(mid)
			parries.push_front(mid)
			break
	for move_id in parries:
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		if int(profile.get("clear", 0)) <= 0 or _cooldown_left(u, move_id) > TIME_EPSILON:
			continue
		var move: Dictionary = sim.config.move(move_id)
		var windup := float(move.get("windup", 0.0))
		for p in sim.projectiles:
			if p["ended"] or sim.same_team(u.side, p["side"]) or int(p.get("weight", 1)) != 1 or p.get("signature_cast_id", "") != "":
				continue
			var velocity: Vector2 = p["velocity"]
			if velocity.length_squared() < 1.0:
				continue
			var start: Vector2 = p["position"]
			var remaining: float = minf(float(p["travel_left"]), velocity.length() * (windup + 0.32))
			var to := start + velocity.normalized() * remaining
			var hit_radius: float = u.radius + float(p.get("hit_radius", 0.0))
			var guard_margin := 11.0 if int(profile["clear"]) >= 3 else 4.0
			var t_hit: float = sim._segment_circle_t(start, to, u.position, hit_radius)
			if t_hit >= 0.0 and t_hit * remaining < velocity.length() * windup:
				continue
			if (u.position - start).dot(velocity) <= 0.0 or sim._segment_circle_t(start, to, u.position, hit_radius + guard_margin) < 0.0:
				continue
			var aim := start + velocity * windup
			var heading: Vector2 = u.position.direction_to(aim)
			var area := AttackPatterns.area(u.position, heading, u.radius, move, profile)
			if sim.telegraph_depth(area, aim, 2.0) <= 0.0:
				continue
			_start_attack(sim, u, {"id": u.target_id, "pos": aim}, move_id)
			return true
	return false


# A follow-up spends its own move cooldown. The defensive action earns one
# earlier decision only after the cut or dodge has actually succeeded.
func _remember_evasion(sim, u, move_id: String, move: Dictionary, enemy_id: String, threat: String) -> void:
	if not move.has("defense_followup"):
		return
	_mem(u)["skill_evasion"] = {"source": enemy_id, "threat": threat, "origin": u.position,
		"move": String(move["defense_followup"]), "evade_move": move_id, "expires": sim.elapsed + 0.8,
		"cooldown_reduction": float(move.get("dodge_reply_cooldown_reduction", 0.0))}


func note_skill_evasion_moved(u) -> void:
	var attempt: Dictionary = _mem(u).get("skill_evasion", {})
	if not attempt.is_empty():
		attempt["moved"] = true


func note_beam_passed(sim, u, lane: Dictionary) -> void:
	var attempt: Dictionary = _mem(u).get("skill_evasion", {})
	if attempt.is_empty() or attempt["source"] != lane["unit_id"] or attempt["threat"] != lane["move_id"]:
		return
	if sim.telegraph_depth(lane, Vector2(attempt["origin"]), u.radius) > 0.0 \
			and sim.telegraph_depth(lane, u.position, u.radius) <= 0.0:
		note_skill_dodge(sim, u, String(lane["unit_id"]), String(lane["move_id"]), lane["direction"])


func note_skill_dodge(sim, u, enemy_id: String, threat: String, direction := Vector2.ZERO) -> void:
	var attempt: Dictionary = _mem(u).get("skill_evasion", {})
	if attempt.is_empty() or attempt["source"] != enemy_id or attempt["threat"] != threat:
		return
	_mem(u).erase("skill_evasion")
	if bool(attempt.get("moved", false)) and sim.elapsed <= float(attempt["expires"]) and u.position.distance_to(attempt["origin"]) >= 20.0:
		var move_id := String(attempt["move"])
		var reduction := float(attempt.get("cooldown_reduction", 0.0))
		if reduction > 0.0 and u.move_ids.has(move_id):
			u.move_cooldowns[move_id] = maxf(0.0, _cooldown_left(u, move_id) - reduction)
		note_defense_followup(sim, u, enemy_id, move_id, "sidestep")
		sim.emit_event("skill_dodge_confirmed", {"unit_id": u.id, "side": u.side, "move_id": attempt["evade_move"],
			"position": attempt["origin"], "landing": u.position, "direction": direction, "reply_move_id": move_id})


func note_defense_followup(sim, u, enemy_id: String, move_id: String, reason: String) -> void:
	if not u.move_ids.has(move_id):
		return
	_mem(u)["defense_followup"] = {"target": enemy_id, "move": move_id, "reason": reason,
		"ready": sim.elapsed + DEFENSE_REPLY_PAUSE, "expires": sim.elapsed + DEFENSE_REPLY_WINDOW}


func _try_defense_followup(sim, u, dt: float, can_move: bool) -> bool:
	var mem := _mem(u)
	var follow: Dictionary = mem.get("defense_followup", {})
	if follow.is_empty():
		return false
	var mid := String(follow["move"])
	var enemy = sim.units.get(follow["target"])
	if sim.elapsed > float(follow["expires"]) or not u.move_ids.has(mid) or enemy == null \
			or not enemy.is_targetable() or sim.same_team(u.side, enemy.side) or sim.is_protected(enemy):
		mem.erase("defense_followup")
		return false
	if sim.elapsed < float(follow["ready"]) or _cooldown_left(u, mid) > TIME_EPSILON or not can_move:
		return false
	if sim.estimate_damage(u, enemy, mid, u.is_partner) <= 0.0:
		mem.erase("defense_followup")
		return false
	var move: Dictionary = sim.config.move(mid)
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, mid)
	var offset: Vector2 = enemy.position - u.position
	var distance := offset.length()
	var melee: bool = move.get("kind") == "melee"
	if melee:
		distance -= u.radius + enemy.radius
	var gap := distance - AttackPatterns.reach(profile, move)
	if gap <= 0.0:
		mem.erase("defense_followup")
		_start_attack(sim, u, _target_info(sim, enemy.id), mid, true, String(follow["reason"]))
		return true
	var step := gap + 2.0
	if melee and step <= DEFENSE_REPLY_STEP and sim.effective_speed(u) * (float(follow["expires"]) - sim.elapsed) >= step \
			and not _goal_in_telegraph(sim, u, u.position + offset.normalized() * step):
		sim.set_unit_state(u, "approaching", enemy.id)
		_steer(sim, u, offset.normalized(), 1.2, step, dt)
		return true
	return false


func note_melee_miss(defender, attacker) -> void:
	var mem := _mem(defender)
	var slip: Dictionary = mem["seen"].get("melee:" + attacker.id, {})
	if bool(slip.get("used", false)):
		mem["riposte"] = attacker.id


func _try_riposte(sim, u, dt: float, can_move: bool) -> bool:
	var mem := _mem(u)
	var enemy_id := str(mem["riposte"])
	if enemy_id == "":
		return false
	var enemy = sim.units.get(enemy_id)
	if enemy == null or not enemy.is_targetable() or enemy.state != "recovering":
		mem["riposte"] = ""
		return false
	return _try_counter(sim, u, _target_info(sim, enemy_id), dt, can_move, true)


func _try_counter(sim, u, t: Dictionary, dt: float, can_move: bool, riposte: bool = false) -> bool:
	var enemy = t.get("unit")
	if enemy == null or enemy.state != "recovering":
		return false
	var speed_role: bool = u.role in ["speedster", "attacker"]
	var close_duel: bool = sim.is_close_melee_duel(u, enemy)
	if not speed_role and not close_duel:
		return false
	# Faster roles can answer their own evasion a little early. Move-specific
	# cooldowns still apply, and other roles can answer with ready attacks.
	var grace := DASH_COUNTER_GRACE if enemy.target_id == u.id and (speed_role or (close_duel and u.move_style == "melee")) else TIME_EPSILON
	if riposte:
		grace = maxf(grace, 0.9)
	if u.action_cooldown > grace or sim.is_protected(enemy):
		return false
	var mid := _attack_choice(sim, u, t, enemy.action_time_left, riposte)
	if mid != "":
		_mem(u)["riposte"] = ""
		_start_attack(sim, u, t, mid, true)
		return true
	if not can_move or not close_duel or enemy.target_id != u.id:
		return false
	var offset: Vector2 = enemy.position - u.position
	var gap: float = offset.length() - enemy.radius - u.radius
	var speed: float = sim.effective_speed(u) * 1.28
	if speed <= TIME_EPSILON or gap <= 0.0:
		return false
	for move_id in u.move_ids:
		var move: Dictionary = sim.config.move(move_id)
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		var reach: float = sim.melee_reach(move) if profile.is_empty() else AttackPatterns.reach(profile, move)
		var step: float = gap - reach + 2.0
		var time := step / speed + float(move.get("windup", 0.0)) + dt
		if String(move.get("kind", "")) != "melee" or (not profile.is_empty() and profile.get("kind") not in AttackPatterns.CONTACT) or step <= 0.0 or time > enemy.action_time_left:
			continue
		if _cooldown_left(u, move_id) > step / speed or sim.estimate_damage(u, enemy, move_id, u.is_partner) <= 0.0:
			continue
		sim.set_unit_state(u, "approaching", enemy.id)
		_steer(sim, u, offset.normalized(), 1.28, step, dt)
		return true
	return false


# Keep emergency retreat/dodges intact. A ranged attacker may fire before its
# discretionary kite step if a contact enemy cannot reach it during the windup.
func _can_fire_before_reposition(sim, u, t: Dictionary, intent: Dictionary) -> bool:
	if u.role != "attacker" or String(intent.get("mode", "")) != "kite_step" or u.hp_ratio() < 0.35:
		return false
	var enemy = t.get("unit")
	if enemy == null or _goal_in_telegraph(sim, u, u.position):
		return false
	var mid := _attack_choice(sim, u, t)
	if mid == "" or String(sim.config.move(mid).get("kind", "")) not in ["projectile", "volley"]:
		return false
	var windup := float(sim.config.move(mid).get("windup", 0.0))
	var edge: float = u.position.distance_to(enemy.position) - u.radius - enemy.radius
	var contact := 0.0
	for enemy_mid in enemy.move_ids:
		var mv: Dictionary = sim.config.move(enemy_mid)
		if String(mv.get("kind", "")) in ["melee", "dash"]:
			contact = maxf(contact, float(mv.get("range", 0.0)))
	# Incoming active shots are handled before this branch; do not pause in an
	# enemy's already-started attack even if its body remains far away.
	return enemy.state not in ["attacking", "channeling"] and edge > contact + sim.effective_speed(enemy) * windup + 12.0


func _start_attack(sim, u, t: Dictionary, move_id: String, counter: bool = false, reason: String = "") -> void:
	_mem(u).erase("defense_followup")
	var mv: Dictionary = sim.config.move(move_id)
	_stop(u)
	u.current_move_id = move_id
	u.action_time_left = float(mv.get("windup", 0.0)) * (0.5 if u.has_status("mirror_transform") else 1.0)
	u.action_cooldown = maxf(0.0, float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0)))) * sim.action_interval_multiplier(u)
	u.move_cooldowns[move_id] = sim.config.move_cooldown_seconds(mv, u.speed)
	_face(u, t["pos"])
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
	sim.set_unit_state(u, "attacking", String(t["id"]))
	var event := {
		"unit_id": u.id,
		"target_id": String(t["id"]),
		"move_id": move_id,
		"windup": u.action_time_left,
		"direction": u.facing if float(mv.get("dash_miss_recovery", 0.0)) > 0.0 or AttackPatterns.locks_facing(profile) or reason == "strafe" else Vector2.ZERO,
		"counter": counter,
	}
	if reason != "":
		event["reason"] = reason
	sim.emit_event("attack_started", event)
	roles.on_attack_started(sim, u, String(t["id"]))
	sim.identity.on_windup(sim, u, move_id)


# 非伤害小技能 / 伙伴技能的前摇：同样进入 attacking，前摇结束由 sim.resolve_attack 生效。
func _start_skill(sim, u, move_id: String, target_id: String, target_pos: Vector2, partner_skill: bool) -> void:
	_mem(u).erase("defense_followup")
	var mv: Dictionary = sim.config.move(move_id)
	_stop(u)
	u.current_move_id = move_id
	u.action_time_left = float(mv.get("windup", 0.0))
	u.action_cooldown = maxf(0.0, float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0)))) * sim.action_interval_multiplier(u)
	if not partner_skill and u.move_cooldowns.has(move_id):
		u.move_cooldowns[move_id] = sim.config.move_cooldown_seconds(mv, u.speed)
	if target_pos != u.position:
		_face(u, target_pos)
	sim.set_unit_state(u, "attacking", target_id)
	if partner_skill:
		u.partner_skill_used = true
		sim.emit_event("partner_skill_used", {"side": u.side, "unit_id": u.id, "move_id": move_id, "target_id": target_id, "position": target_pos})
	else:
		sim.emit_event("skill_used", {"unit_id": u.id, "side": u.side, "move_id": move_id, "kind": String(mv.get("kind", "")),
			"target_id": target_id, "windup": float(mv.get("windup", 0.0))})
	sim.identity.on_windup(sim, u, move_id)


# ---------------------------------------------------------------- 辅助小技能

func _try_followup_setup(sim, u, target: Dictionary) -> bool:
	var tuning: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	if tuning.is_empty() or not bool(target.get("attackable", false)):
		return false
	var enemy = target.get("unit")
	if enemy == null or sim.is_protected(enemy):
		return false
	var source_id := String(tuning["source"])
	var move_id := String(tuning["move"])
	if not u.move_ids.has(source_id) or _cooldown_left(u, source_id) > TIME_EPSILON 			or _cooldown_left(u, move_id) > 1.1:
		return false
	# Keep the five-second rush window clear of a ready third-slot bark.
	if tuning["style"] == "pounce" and u.move_ids.has("adventure_warning_bark") 			and _cooldown_left(u, "adventure_warning_bark") <= 2.8:
		return false
	var source: Dictionary = sim.config.move(source_id)
	var status := String(source.get("status", ""))
	if status != "" and not _status_useful(sim, u, status, false):
		return false
	var followup: Dictionary = sim.config.move(move_id)
	var distance: float = u.position.distance_to(enemy.position)
	if followup["kind"] == "dash":
		distance -= u.radius + enemy.radius
		if distance < float(followup.get("dash_min_edge", 0.0)):
			return false
	if distance > float(followup["range"]) or sim.estimate_damage(u, enemy, move_id, false) <= 0.0:
		return false
	_start_skill(sim, u, source_id, u.id, u.position, false)
	return true


func _try_utility(sim, u, scope: UtilityMoves) -> bool:
	var followup: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	for move_id in u.move_ids:
		if followup.get("style") == "pounce" and move_id == followup["source"]:
			continue # Howl needs to start near enough for both rushes.
		if _cooldown_left(u, move_id) > 0.0:
			continue
		var mv: Dictionary = sim.config.move(move_id)
		var setup_status := str(mv.get("adventure_setup_status", "")) if scope == UtilityMoves.ADVENTURE else ""
		if setup_status == "" and scope != UtilityMoves.ALL and String(move_id).begins_with("adventure_") != (scope == UtilityMoves.ADVENTURE):
			continue
		match String(mv.get("kind", "")):
			"heal":
				var tgt = _heal_target(sim, u, mv, SELF_HEAL_HP if String(mv.get("target", "self")) == "self" else ALLY_HEAL_HP)
				if tgt != null:
					_start_skill(sim, u, move_id, tgt.id, tgt.position, false)
					return true
			"status":
				var st = _status_target(sim, u, mv, setup_status)
				if st != null:
					_start_skill(sim, u, move_id, st.id, st.position, false)
					return true
			"melee", "projectile":
				# 无伤害的弹道 / 近战招式只负责附加状态：目标未持有且不免疫时才用
				if float(mv.get("power", 0.0)) > 0.0 or String(mv.get("status", "")) == "":
					continue
				var e = _status_enemy_in_reach(sim, u, mv, String(mv["status"]))
				if e != null:
					_start_attack(sim, u, _target_info(sim, e.id), move_id)
					return true
			"field":
				var tid := String(mv.get("terrain", ""))
				if tid == "" or tid == sim.terrain or sim.config.terrain(tid).is_empty():
					continue
				if not _engaged(sim, u):
					continue
				var tcfg: Dictionary = sim.config.terrain(tid)
				var good: bool = sim.config.terrain_type_multiplier(tid, u.type) > 1.0 or float(tcfg.get("heal_per_second_pct", 0.0)) > 0.0
				if good:
					_start_skill(sim, u, move_id, u.id, u.position, false)
					return true
	return false


func _engaged(sim, u) -> bool:
	for e in sim.targetable_enemies(u.side):
		if u.position.distance_to(e.position) < ENGAGED_RANGE:
			return true
	return false


# 治疗目标：HP 比例低于阈值且在射程内。
func _heal_target(sim, u, mv: Dictionary, threshold: float):
	var cand = null
	match String(mv.get("target", mv.get("status_target", "self"))):
		"self":
			cand = u
		"active_ally":
			cand = sim.get_active_unit(u.side)
		"ally":
			# 自己与同队在场单位中 HP 比例最低者；队友席位的单位只在射程内才考虑（本席位行为同 v3）
			cand = u
			for a in sim.allied_on_field_units(u.side):
				if a.id == u.id:
					continue
				if a.side != u.side and u.position.distance_to(a.position) > float(mv.get("range", 0.0)) + a.radius + u.radius:
					continue
				if a.hp_ratio() < cand.hp_ratio():
					cand = a
	if cand == null or not cand.is_alive() or not cand.is_on_field() or cand.state == "entering":
		return null
	if cand.hp_ratio() >= threshold:
		return null
	if cand != u and u.position.distance_to(cand.position) > float(mv.get("range", 0.0)) + cand.radius + u.radius:
		return null
	return cand


# 状态对某单位是否有用：未持有（或 add_stack 未满层）、无免疫、不在同类免疫窗口；对敌时目标不在保护中，
# 控制类不叠在已有控制上。
func _status_useful(sim, o, sid: String, hostile: bool) -> bool:
	var def: Dictionary = sim.config.status_def(sid)
	if def.is_empty() or o == null or not o.is_alive() or sim.status_application_immune(o, sid):
		return false
	if o.has_status(sid):
		if String(def.get("refresh", "refresh_duration")) != "add_stack" or o.stacks_of(sid) >= maxi(1, int(def.get("max_stacks", 1))):
			return false
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and float(o.status_immune.get(tag, 0.0)) > TIME_EPSILON:
		return false
	if hostile and sim.is_protected(o):
		return false
	if hostile and String(def.get("control", "")) != "" and sim.control_status(o) != "":
		return false
	return true


# 射程内、状态有用的最近敌人（无伤害弹道 / 近战的附加状态招式用）。
func _status_enemy_in_reach(sim, u, mv: Dictionary, sid: String):
	var best = null
	for e in sim.targetable_enemies(u.side):
		if not _status_useful(sim, e, sid, true):
			continue
		var d: float = u.position.distance_to(e.position)
		if d - e.radius - u.radius <= float(mv.get("range", 0.0)) and (best == null or d < u.position.distance_to(best.position)):
			best = e
	return best


# 自我增益按预计接敌时间释放：让前摇/出手节拍尽量发生在接近途中，保留大部分增益时长。
# 治疗、嘲讽等非能力增益仍走原条件；不缩短公共节拍、不改变招式 CD。
func _self_buff_ready(sim, u, mv: Dictionary) -> bool:
	if not _engaged(sim, u):
		return false
	var def: Dictionary = sim.config.status_def(String(mv.get("status", "")))
	var stat := String(def.get("stat", ""))
	var stages := int(def.get("stage_delta", 0))
	var speed_buff: bool = (stat == "speed" and stages > 0) or float(def.get("speed_mult", 1.0)) > 1.0
	var defense_buff: bool = (stat == "defense" and stages > 0) or float(def.get("defense_mult", 1.0)) > 1.0 or float(def.get("damage_taken_mult", 1.0)) < 1.0
	var offensive_buff: bool = (stat in ["attack", "crit_stage"] and stages > 0) or float(def.get("attack_mult", 1.0)) > 1.0
	if not speed_buff and not defense_buff and not offensive_buff:
		return true
	var windup := maxf(0.0, float(mv.get("windup", 0.0)))
	if defense_buff and _protect_threat(sim, u, windup + 0.6):
		return true
	var eta := INF
	var speed: float = sim.effective_speed(u)
	if speed_buff:
		# 速度增益本身能帮助接敌；用提升后的保守速度估计，不改单位状态。
		speed *= maxf(float(def.get("speed_mult", 1.0)), 1.0 + float(maxi(0, stages)) * float((sim.config.section("combat").get("stat_stage_step", {}) as Dictionary).get("speed", 0.2)))
	for enemy in sim.targetable_enemies(u.side):
		var direction: Vector2 = (enemy.position - u.position).normalized()
		var closing: float = maxf(1.0, speed - enemy.velocity.dot(direction))
		for mid in u.move_ids:
			var attack: Dictionary = sim.config.move(mid)
			var kind := String(attack.get("kind", ""))
			if float(attack.get("power", 0.0)) <= 0.0 or kind not in ["melee", "dash", "projectile", "volley"]:
				continue
			if _movement_style(sim, u) in ["melee", "tank"] and _pick_move(sim, u, "melee") != "" and kind in ["projectile", "volley"]:
				continue
			var distance: float = u.position.distance_to(enemy.position)
			if kind in ["melee", "dash"]:
				distance -= u.radius + enemy.radius
			eta = minf(eta, maxf(0.0, distance - float(attack.get("range", 0.0))) / closing)
	if eta == INF:
		return false
	var beat: float = float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 2.35))) * sim.action_interval_multiplier(u)
	var duration: float = float(mv.get("duration", def.get("duration", 5.0)))
	if speed_buff and eta <= TIME_EPSILON:
		# 已贴身且能直接攻击时，不为移动增益空耗一个节拍；残血逃生或伤害招式长 CD 时仍可用。
		return u.hp_ratio() < float(u.ai_profile.get("retreat_hp_ratio", 0.3)) or _attack_wait(sim, u) > beat
	return eta <= minf(beat, duration * 0.4) + windup


func _status_target(sim, u, mv: Dictionary, setup_status: String = ""):
	var sid := String(mv.get("status", ""))
	match sim.status_target_type(mv):
		"enemy":
			var best = null
			for e in sim.targetable_enemies(u.side):
				if setup_status != "" and not e.has_status(setup_status):
					continue
				if not _status_useful(sim, e, sid, true):
					continue
				if u.position.distance_to(e.position) <= float(mv.get("range", 0.0)) + e.radius + u.radius:
					if best == null or u.position.distance_to(e.position) < u.position.distance_to(best.position):
						best = e
			return best
		"self":
			return u if _status_useful(sim, u, sid, false) and _self_buff_ready(sim, u, mv) else null
		"area_enemy":
			# 以自己为圆心：范围内至少一个敌人用得上才放
			var r: float = sim.status_area_radius(mv)
			for e in sim.targetable_enemies(u.side):
				if u.position.distance_to(e.position) <= r + e.radius + u.radius and _status_useful(sim, e, sid, true):
					return u
			return null
		"area_ally":
			if not _engaged(sim, u):
				return null
			var r2: float = sim.status_area_radius(mv)
			for a in sim.allied_on_field_units(u.side):
				if a.state == "entering":
					continue
				if (a == u or u.position.distance_to(a.position) <= r2 + a.radius + u.radius) and _status_useful(sim, a, sid, false):
					return u
			return null
		"ally":
			# 本席位的同伴优先（行为同 v3）；2v2 中本席位没有同伴时，取射程内最近的队友席位单位
			if not _engaged(sim, u):
				return null
			var own = null
			var mate = null
			for a in sim.allied_on_field_units(u.side):
				if a.id == u.id:
					continue
				if a.side == u.side:
					own = a
					break
				if u.position.distance_to(a.position) > float(mv.get("range", 0.0)) + a.radius + u.radius:
					continue
				if mate == null or u.position.distance_to(a.position) < u.position.distance_to(mate.position):
					mate = a
			var pick = own if own != null else mate
			if pick != null and _status_useful(sim, pick, sid, false) and pick.state != "entering":
				return pick
	return null


# ---------------------------------------------------------------- 保护

# 保护招式（kind = "protect"）就绪且威胁将在前摇 + PROTECT_MARGIN 秒内落到自己身上时使用：
# 敌方绝招预警覆盖自己且即将结算、敌方针对自己的近战 / 突进前摇即将结束、敌方投射物即将命中。
func _try_protect(sim, u) -> bool:
	if u.is_partner:
		return false
	for move_id in u.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		if String(mv.get("kind", "")) != "protect" or _cooldown_left(u, move_id) > 0.0:
			continue
		if not _status_useful(sim, u, String(mv.get("status", "protect")), false):
			continue
		if _protect_threat(sim, u, float(mv.get("windup", 0.0)) + PROTECT_MARGIN):
			_start_skill(sim, u, move_id, u.id, u.position, false)
			return true
	return false


func _protect_threat(sim, u, lead: float) -> bool:
	for t in sim.telegraphs:
		if sim.same_team(String(t["side"]), u.side):
			continue
		if String(sim.config.move(String(t["move_id"])).get("ultimate_target", "")) == "time_room":
			continue
		if float(t["time_left"]) <= lead and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	for e in sim.targetable_enemies(u.side):
		if e.state != "attacking" or e.target_id != u.id or e.current_move_id == "":
			continue
		var mv: Dictionary = sim.config.move(e.current_move_id)
		if float(mv.get("power", 0.0)) < PROTECT_MIN_POWER:
			continue
		var k := String(mv.get("kind", ""))
		if (k == "melee" or k == "dash") and e.action_time_left <= lead:
			return true
	for p in sim.projectiles:
		if sim.same_team(String(p["side"]), u.side):
			continue
		var v: Vector2 = p["velocity"]
		var vv: float = v.length_squared()
		if vv < 0.000001:
			continue
		var rel: Vector2 = u.position - Vector2(p["position"])
		var tt: float = rel.dot(v) / vv
		if tt < 0.0 or tt > lead:
			continue
		if (rel - v * tt).length() <= u.radius + DODGE_MARGIN and float(sim.config.move(String(p["move_id"])).get("power", 0.0)) >= PROTECT_MIN_POWER:
			return true
	return false


# ---------------------------------------------------------------- 伙伴技能

func _try_partner_skill(sim, u) -> bool:
	var move_id: String = u.partner_skill_id
	var mv: Dictionary = sim.config.move(move_id)
	if mv.is_empty():
		return false
	var last_call: bool = _partner_last_call(sim, u, mv)
	var rng_px: float = float(mv.get("range", 0.0))
	match String(mv.get("kind", "")):
		"volley":
			var tgt = _nearest_enemy_within(sim, u, rng_px)
			if tgt != null:
				_start_skill(sim, u, move_id, tgt.id, tgt.position, true)
				return true
		"dash":
			var tgt2 = _preferred_enemy(sim, u)
			if tgt2 != null:
				var edge: float = u.position.distance_to(tgt2.position) - u.radius - tgt2.radius
				if edge <= rng_px and (edge >= DASH_MIN_EDGE or last_call):
					_start_skill(sim, u, move_id, tgt2.id, tgt2.position, true)
					return true
		"guard":
			var a = sim.get_active_unit(u.side)
			if a != null and a.is_alive() and a.is_on_field() and a.state != "entering":
				if last_call or a.hp_ratio() < GUARD_ALLY_HP or _ally_under_pressure(sim, a):
					_start_skill(sim, u, move_id, a.id, a.position, true)
					return true
		"heal":
			var threshold := 1.0 if last_call else ALLY_HEAL_HP
			var h = _heal_target(sim, u, mv, threshold)
			if h != null:
				_start_skill(sim, u, move_id, h.id, h.position, true)
				return true
		"status":
			var s = _status_target(sim, u, mv)
			if s != null:
				_start_skill(sim, u, move_id, s.id, s.position, true)
				return true
		"field":
			var tid := String(mv.get("terrain", ""))
			if tid != "" and tid != sim.terrain and (last_call or _engaged(sim, u)):
				_start_skill(sim, u, move_id, u.id, u.position, true)
				return true
		"protect":
			var a2 = sim.get_active_unit(u.side)
			if last_call or _protect_threat(sim, u, float(mv.get("windup", 0.0)) + PROTECT_MARGIN) \
					or (a2 != null and a2.is_on_field() and _ally_under_pressure(sim, a2)):
				_start_skill(sim, u, move_id, u.id, u.position, true)
				return true
		"melee", "projectile":
			# 伤害类伙伴技能（如 learnset 指定的普通招式）：射程内最近敌人
			var tgt3 = _nearest_enemy_within(sim, u, rng_px + u.radius + 24.0)
			if tgt3 != null:
				_start_skill(sim, u, move_id, tgt3.id, tgt3.position, true)
				return true
	return false


# 伙伴技能的"最后机会"：剩余在场时间 < PARTNER_LAST_CALL，或再出一次普通行动后剩下的时间不够技能结算
#（前摇 + 突进飞行 + 余量）。技能只有一次、只在伙伴在场时结算：以前只看固定的 2 秒，
# 伙伴在剩约 2.05 秒时先打一发普攻（如水枪行动间隔 ≈2.35 秒）就会把技能拖到退场后，白白浪费。
func _partner_last_call(sim, u, mv: Dictionary) -> bool:
	if u.partner_time_left < PARTNER_LAST_CALL:
		return true
	var interval := 0.0
	for move_id in u.move_ids:
		var m: Dictionary = sim.config.move(move_id)
		interval = maxf(interval, float(m.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0))))
	interval *= sim.action_interval_multiplier(u)
	var need: float = float(mv.get("windup", 0.0)) + 2.0 * sim.tick_delta + PARTNER_RESOLVE_EPSILON
	if String(mv.get("kind", "")) == "dash":
		need += float(mv.get("range", 0.0)) / maxf(1.0, float(mv.get("dash_speed", 400.0)))
	return u.partner_time_left - interval < need


# 护卫已到最后机会、只因主战正在入场（刚换上）而放不出：这一刻不开始普通行动 / 小技能，
# 否则行动间隔会拖过退场；主战入场结束后立刻放护卫。
func _partner_holding_for_guard(sim, u) -> bool:
	if not u.is_partner or u.partner_skill_used:
		return false
	var mv: Dictionary = sim.config.move(u.partner_skill_id)
	if String(mv.get("kind", "")) != "guard" or not _partner_last_call(sim, u, mv):
		return false
	var a = sim.get_active_unit(u.side)
	return a != null and a.is_alive() and a.state == "entering"


func _nearest_enemy_within(sim, u, reach: float):
	var best = null
	var bd := INF
	for e in sim.targetable_enemies(u.side):
		var d: float = u.position.distance_to(e.position)
		if d <= reach and (d < bd or (sim.is_taunting(e) and best != null and not sim.is_taunting(best))):
			bd = d
			best = e
	return best


func _preferred_enemy(sim, u):
	var t := _target_info(sim, String(_mem(u)["target"]))
	if not t.is_empty() and t["unit"] != null and bool(t["attackable"]):
		return t["unit"]
	return _nearest_enemy_within(sim, u, INF)


# 敌方正在前摇 / 施放绝招，或有敌方投射物朝本方单位飞来，或敌人贴近。
func _ally_under_pressure(sim, a) -> bool:
	for e in sim.targetable_enemies(a.side):
		if e.state == "channeling" or (e.state == "attacking" and e.target_id == a.id):
			return true
		if e.position.distance_to(a.position) < a.radius + e.radius + 60.0:
			return true
	for p in sim.projectiles:
		if not sim.same_team(String(p["side"]), a.side) and String(p.get("target_id", "")) == a.id:
			return true
	return false


# dash：前摇结束后以 dash_speed 冲向目标，贴身（或超时）时结算一次近战命中。
func _start_dash(sim, u, mv: Dictionary) -> void:
	if u.has_status("rooted"):
		u.current_move_id = ""
		sim.set_unit_state(u, "idle", u.target_id)
		return
	var t = sim.units.get(u.target_id)
	if t == null or not t.is_targetable():
		u.current_move_id = ""
		return
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, u.current_move_id)
	var spd: float = maxf(1.0, float(mv.get("dash_speed", 400.0)))
	_mem(u)["dash"] = {"move_id": u.current_move_id, "time_left": float(mv.get("range", 0.0)) / spd + 0.25, "speed": spd,
		"distance_left": maxf(0.0, float(profile.get("distance", mv.get("dash_distance", INF))))}
	if profile.has("trail"):
		_mem(u)["dash"]["trail_origin"] = u.position
	if bool(mv.get("arm_followup_on_dash", false)):
		sim.arm_move_followup(u, u.current_move_id)
	var heading: Vector2 = u.position.direction_to(t.position)
	sim.emit_event("dash_started", {"unit_id": u.id, "side": u.side, "move_id": u.current_move_id,
		"position": u.position, "direction": heading})
	sim.identity.on_cast(sim, u, u.current_move_id)


func _dash_step(sim, u, dt: float) -> void:
	if u.has_status("rooted"):
		_end_dash(u)
		sim.set_unit_state(u, "idle", u.target_id)
		return
	var mem := _mem(u)
	var dash: Dictionary = mem["dash"]
	var move_id := String(dash["move_id"])
	var mv: Dictionary = sim.config.move(move_id)
	var t = sim.units.get(u.target_id)
	dash["time_left"] = float(dash["time_left"]) - dt
	if t == null or not t.is_targetable():
		_end_dash(u)
		sim.identity.on_dash_end(sim, u, t, move_id, false)
		return
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
	var recovery := float(profile.get("recovery", mv.get("dash_miss_recovery", 0.0)))
	if recovery > 0.0 or dash.has("bent"):
		_committed_dash_step(sim, u, t, dash, dt, maxf(recovery, 0.22), profile)
		return
	var to_t: Vector2 = t.position - u.position
	var edge: float = to_t.length() - u.radius - t.radius
	var step: float = float(dash["speed"]) * dt
	step = minf(step, float(dash["distance_left"]))
	if edge > DASH_HIT_EDGE:
		var adv := minf(step, edge - DASH_HIT_EDGE * 0.5)
		var before: Vector2 = u.position
		u.position = sim.arena.clamp_unit(u.position + to_t.normalized() * adv, u.radius)
		dash["distance_left"] = maxf(0.0, float(dash["distance_left"]) - before.distance_to(u.position))
		u.facing = to_t.normalized()
		edge = u.position.distance_to(t.position) - u.radius - t.radius
	if edge <= DASH_HIT_EDGE or float(dash["time_left"]) <= TIME_EPSILON or float(dash["distance_left"]) <= TIME_EPSILON:
		# 超时仍未贴身：在近战容差内也算命中，否则落空
		var reach: float = float(sim.config.move(_pick_move(sim, u, "melee")).get("range", 0.0)) * DASH_REACH_TOLERANCE
		var dealt := 0
		if not mv.is_empty() and (edge <= DASH_HIT_EDGE or (not bool(mv.get("dash_contact_only", false)) and edge <= reach)):
			dealt = sim.apply_hit(u, t, move_id)
		_end_dash(u)
		sim.identity.on_dash_end(sim, u, t, move_id, dealt > 0)
		_finish_dash(sim, u, t.id)


# The heading is fixed at windup. Check the swept segment so even a fast
# dash can contact a target between two simulation ticks.
func _committed_dash_step(sim, u, target, dash: Dictionary, dt: float, recovery: float, profile: Dictionary) -> void:
	var move_id := String(dash["move_id"])
	var start: Vector2 = u.position
	var heading: Vector2 = u.facing
	var distance := minf(float(dash["distance_left"]), float(dash["speed"]) * dt)
	var end: Vector2 = sim.arena.clamp_unit(start + heading * distance, u.radius)
	var contact: float = u.radius + target.radius + DASH_HIT_EDGE * 0.5
	var closest := Geometry2D.get_closest_point_to_segment(target.position, start, end)
	if closest.distance_squared_to(Vector2(target.position)) <= contact * contact:
		# Stop at contact rather than overlapping the target at the end of the step.
		var path := (end - start).normalized()
		var offset: Vector2 = target.position - start
		var along := offset.dot(path)
		var sideways_sq := (offset - path * along).length_squared()
		var entry := along - sqrt(maxf(0.0, contact * contact - sideways_sq))
		u.position = start + path * clampf(entry, 0.0, start.distance_to(end))
		var dealt: int = sim.apply_hit(u, target, move_id)
		_report_flame_landing(sim, u, move_id, heading, dealt > 0)
		_queue_dash_trail(sim, u, dash, profile)
		_end_dash(u)
		sim.identity.on_dash_end(sim, u, target, move_id, dealt > 0)
		if dealt > 0 and not profile.is_empty():
			_profiled_dash_hit(sim, u, target, heading, profile, move_id)
		if dealt <= 0 or not sim.queue_move_followup_hit(u, target, move_id, heading):
			_finish_dash(sim, u, target.id)
		return
	u.position = end
	dash["distance_left"] = maxf(0.0, float(dash["distance_left"]) - start.distance_to(end))
	if float(dash["time_left"]) > TIME_EPSILON and float(dash["distance_left"]) > TIME_EPSILON and start != end:
		return
	_queue_dash_trail(sim, u, dash, profile)
	_end_dash(u)
	u.action_time_left = recovery
	sim.set_unit_state(u, "recovering", u.target_id)
	sim.emit_event("dash_missed", {"unit_id": u.id, "side": u.side, "target_id": target.id,
		"move_id": move_id, "position": u.position, "direction": heading, "recovery": recovery})
	_report_flame_landing(sim, u, move_id, heading, false)
	sim.identity.on_dash_end(sim, u, target, move_id, false)


func _report_flame_landing(sim, u, move_id: String, heading: Vector2, hit: bool) -> void:
	if move_id == "adventure_flame_pounce":
		sim.emit_event("flame_pounce_landed", {"unit_id": u.id, "side": u.side, "move_id": move_id,
			"position": u.position, "direction": heading, "hit": hit})


func _queue_dash_trail(sim, u, dash: Dictionary, profile: Dictionary) -> void:
	if not dash.has("trail_origin"):
		return
	var origin: Vector2 = dash["trail_origin"]
	var offset: Vector2 = u.position - origin
	if offset.length_squared() < 16.0:
		return
	var trail: Dictionary = profile["trail"]
	var lane := {"shape": "line", "origin": origin, "center": origin.lerp(u.position, 0.5),
		"direction": offset.normalized(), "length": offset.length(), "width": float(trail["width"]), "dash_trail": true}
	sim.queue_attack_pattern(u, String(dash["move_id"]), lane, {"kind": "thrust"}, float(trail["delay"]))


func _profiled_dash_hit(sim, u, target, heading: Vector2, profile: Dictionary, move_id: String) -> void:
	if profile.has("push"):
		var bonus := UltimatePatterns.spend_reprisal(sim, u, target, move_id)
		sim.identity.push(sim, target, u, heading, float(profile["push"]) + bonus, 0.23 if bonus > 0.0 else 0.13, "push")
	if not sim.identity.can_self_move(sim, u) or sim.identity.is_displaced(u):
		return
	if profile.has("retreat"):
		sim.identity.push(sim, u, u, -heading, float(profile["retreat"]), 0.18, "self_dash")
	elif profile.has("side_step"):
		var distance := float(profile["side_step"])
		var side := heading.orthogonal()
		var limit: Vector2 = Vector2.ONE * u.radius
		var maximum: Vector2 = sim.arena.size - limit
		if u.position.distance_to((u.position + side * distance).clamp(limit, maximum)) < distance * 0.7:
			side = -side
		sim.identity.push(sim, u, u, side, distance, 0.15, "self_dash")


func _end_dash(u) -> void:
	_mem(u)["dash"] = {}
	u.current_move_id = ""
	u.action_time_left = 0.0


func _finish_dash(sim, u, target_id: String) -> void:
	if u.state == "attacking":
		sim.set_unit_state(u, "idle", target_id)
	_mem(u)["dash_followup"] = target_id


# A completed rush grants one attack against its target before normal repositioning.
func _try_dash_followup(sim, u, mem: Dictionary) -> bool:
	var target_id := String(mem.get("dash_followup", ""))
	if target_id == "":
		return false
	mem.erase("dash_followup")
	if sim.is_over or sim.training_actions_disabled(u) or bool(sim.identity.temp_flags(u).get("no_attack", false)):
		return false
	var target := _target_info(sim, target_id)
	if bool(target.get("attackable", false)) and not sim.is_protected(target["unit"]):
		var move_id := _attack_choice(sim, u, target, INF, false, true)
		if move_id != "":
			# The regular windup sets the next cooldown as soon as it starts.
			_start_attack(sim, u, target, move_id, false, "dash_followup")
			return true
	# A target can move out of reach during an authored follow-through.
	for move_id in u.move_ids:
		if _is_dash_followup_move(move_id, sim.config.move(move_id)):
			u.move_cooldowns[move_id] = 0.0
			u.action_cooldown = 0.0
			break
	return false


func _is_dash_followup_move(move_id: String, move: Dictionary) -> bool:
	return not move_id.begins_with("adventure_") and String(move.get("kind", "")) in ["melee", "projectile", "volley"] and float(move.get("power", 0.0)) > 0.0


# ---------------------------------------------------------------- 自动绝招

func _try_auto_signature(sim, u) -> bool:
	if not u.is_final_stage() or u.signature_move_id == "":
		return false
	var card: Dictionary = sim.rules.find_signature_card(u.side, u.id)
	if card.is_empty():
		return false
	var window: float = float(sim.config.card("signature").get("manual_priority_window", 0.0))
	if u.signature_ready_time + TIME_EPSILON < window:
		return false
	var aim: Dictionary = sim.best_signature_aim(u, String(card["move_id"]))
	if aim.is_empty() or int(aim["hits"]) <= 0:
		return false
	if not sim.play_card_auto(u.side, String(card["card_id"]), {"point": aim["point"]}):
		return false
	_stop(u)
	return true


# ---------------------------------------------------------------- 走位（决策层）

# 选一个锚定在目标上的短期位置点（goal_rel = 目标点 − 目标位置），随机只来自 sim.rng。
func _decide_goal(sim, u, t: Dictionary) -> void:
	var style := _movement_style(sim, u)
	var mem := _mem(u)
	var prof := _profile(sim, u)
	var tpos: Vector2 = t["pos"]
	var trad: float = float(t["radius"])
	var interval: Array = prof.get("decision_interval", [1.0, 1.0]) if prof.get("decision_interval", [1.0, 1.0]) is Array else [1.0, 1.0]
	var secs: float = sim.rng.randf_range(float(interval[0]), float(interval[interval.size() - 1]))
	mem["decide_tick"] = int(sim.tick) + maxi(1, int(round(secs * float(sim.tick_rate))))
	var rf: Array = prof.get("range_factor", [1.0, 1.0]) if prof.get("range_factor", [1.0, 1.0]) is Array else [1.0, 1.0]
	var r_edge: float = u.preferred_range * sim.rng.randf_range(float(rf[0]), float(rf[rf.size() - 1]))
	# 远程单位间歇性压进，带近战招式时贴到近战射程；保持几秒，不会每次决策都反复横跳。
	if style == "ranged" and int(sim.tick) >= int(mem["press_until_tick"]):
		var pressure_chance: float = float(prof.get("pressure_chance_with_melee", 0.0)) if _pick_move(sim, u, "melee") != "" else float(prof.get("pressure_chance", 0.0))
		mem["pressing"] = sim.rng.randf() < pressure_chance
		mem["press_until_tick"] = int(sim.tick) + maxi(1, int(round(float(prof.get("pressure_seconds", 4.0)) * float(sim.tick_rate))))
	if style == "ranged" and bool(mem["pressing"]):
		var press_melee := _pick_move(sim, u, "melee")
		if press_melee != "":
			r_edge = minf(r_edge, float(sim.config.move(press_melee).get("range", 0.0)) * 0.65)
		else:
			r_edge = minf(r_edge, u.preferred_range * 0.55)
	if not (t["barrel"] as Dictionary).is_empty():
		# 木桶：站到能打到的距离
		var proj_id := _pick_move(sim, u, "projectile")
		var melee_id := _pick_move(sim, u, "melee")
		if proj_id != "" and r_edge > 60.0:
			r_edge = minf(r_edge, float(sim.config.move(proj_id).get("range", 0.0)) * 0.6)
		elif melee_id != "":
			r_edge = float(sim.config.move(melee_id).get("range", 0.0)) * ENGAGE_RATIO
	# preferred_range 可以比实际招式射程远；否则到达目标点后会站在打不到敌人的位置。
	var shot_id := _pick_move(sim, u, "projectile")
	var close_id := _pick_move(sim, u, "melee")
	if (style == "melee" or style == "tank") and close_id != "":
		r_edge = minf(r_edge, float(sim.config.move(close_id).get("range", 0.0)) * 0.75)
	elif shot_id != "":
		var shot_range: float = float(sim.config.move(shot_id).get("range", 0.0))
		r_edge = minf(r_edge, maxf(0.0, shot_range - u.radius - trad - 12.0))
	elif close_id != "":
		r_edge = minf(r_edge, float(sim.config.move(close_id).get("range", 0.0)) * 0.75)
	var wander: float = float(prof.get("wander_angle_deg", 0.0))
	var angle: float = sim.rng.randf_range(-wander, wander)
	if sim.rng.randf() < STRAFE_FLIP_CHANCE:
		mem["strafe_sign"] = -float(mem["strafe_sign"])
	angle += float(mem["strafe_sign"]) * float(prof.get("strafe_weight", 0.0)) * STRAFE_ARC_DEG
	var bearing: Vector2 = u.position - tpos
	if bearing.length_squared() < 0.01:
		bearing = Vector2.DOWN if u.team == "A" else Vector2.UP
	bearing = bearing.normalized()
	var dist_c: float = r_edge + u.radius + trad
	var guard: float = float(prof.get("guard_ally_weight", 0.0))
	var ally = _ally(sim, u)
	var best_goal := Vector2.ZERO
	var best_cost := INF
	for extra in GOAL_TRY_ANGLES:
		var dir: Vector2 = bearing.rotated(deg_to_rad(angle + float(extra)))
		var goal: Vector2 = tpos + dir * dist_c
		if ally != null and guard > 0.0 and t["unit"] != null:
			var away: Vector2 = ally.position - tpos
			away = away.normalized() if away.length_squared() > 0.01 else bearing
			var guard_point: Vector2
			if style == "tank":
				guard_point = tpos + away * dist_c
			else:
				guard_point = ally.position + away * (ally.radius + u.radius + 40.0)
			goal = goal.lerp(guard_point, guard)
		var clamped: Vector2 = sim.arena.clamp_unit(goal, u.radius, WALL_MARGIN)
		var cost: float = clamped.distance_to(goal) + absf(float(extra)) * 0.05
		if _goal_in_telegraph(sim, u, clamped):
			cost += 1000.0
		if ally != null and clamped.distance_to(ally.position) < ally.radius + u.radius + 16.0:
			cost += 200.0
		if cost < best_cost:
			best_cost = cost
			best_goal = clamped
		if cost < 1.0:
			break
	mem["anchor"] = String(t["id"])
	mem["goal_rel"] = best_goal - tpos
	mem["has_goal"] = true


func _goal_pos(sim, u, t: Dictionary) -> Vector2:
	var mem := _mem(u)
	var center: Vector2 = t["pos"]
	var enemy = t.get("unit")
	if enemy != null:
		center = _pursuit_point(sim, u, enemy)
	var goal: Vector2 = sim.arena.clamp_unit(center + Vector2(mem["goal_rel"]), u.radius, WALL_MARGIN)
	if center != Vector2(t["pos"]) and _goal_in_telegraph(sim, u, goal):
		goal = sim.arena.clamp_unit(Vector2(t["pos"]) + Vector2(mem["goal_rel"]), u.radius, WALL_MARGIN)
	return goal


func _goal_in_telegraph(sim, u, p: Vector2) -> bool:
	for tele in sim.telegraphs:
		if sim.same_team(String(tele["side"]), u.side):
			continue
		var move: Dictionary = sim.config.move(String(tele["move_id"]))
		if String(move.get("ultimate_target", "")) == "time_room" and u.speed <= UltimatePatterns.TIME_ROOM_SPEED:
			continue
		if _noticed_zone(sim, u, tele) and sim.telegraph_depth(tele, p, u.radius + ZONE_EXIT_MARGIN) > 0.0:
			return true
	return false


func _anticipate(sim, enemy, seconds: float) -> Vector2:
	return MovementPlanner.observed_position(sim, enemy, seconds)


func _pursuit_point(sim, u, enemy) -> Vector2:
	var reach: float = u.radius + enemy.radius
	var melee := _pick_move(sim, u, "melee")
	if melee != "":
		reach += float(sim.config.move(melee).get("range", 0.0)) * ENGAGE_RATIO
	# Stay on the current target when already in contact. Ranged units only
	# lead when closing a gap, never walk out of a usable firing position.
	if u.position.distance_to(enemy.position) <= reach + 10.0:
		return enemy.position
	if _movement_style(sim, u) in ["ranged", "support"] and u.position.distance_to(enemy.position) <= u.preferred_range + u.radius + enemy.radius:
		return enemy.position
	var cached: Dictionary = _mem(u)["pursuit"]
	if cached.get("target", "") == enemy.id and sim.tick < int(cached.get("until", -1)):
		return Vector2(cached["point"])
	var point := MovementPlanner.intercept_position(sim, u, enemy, reach)
	# Do not knowingly cut through an imminent danger area to intercept.
	for fraction in [0.33, 0.66, 1.0]:
		if _goal_in_telegraph(sim, u, u.position.lerp(point, fraction)):
			point = enemy.position
			break
	_mem(u)["pursuit"] = {"target": enemy.id, "point": point,
		"until": sim.tick + maxi(1, int(round(MovementPlanner.PLAN_SECONDS * sim.tick_rate)))}
	return point


# ---------------------------------------------------------------- 走位（移动层）

# 停步滞回只能留在实际射程内；短招式不能因 +12px 的容差停在够不着的位置。
func _melee_hold_edge(reach: float, already_holding: bool) -> float:
	return minf(maxf(0.0, reach - 0.25), reach * 0.8 + (HOLD_HYSTERESIS if already_holding else 0.0))


func _move_to_goal(sim, u, t: Dictionary, dt: float) -> void:
	var style := _movement_style(sim, u)
	var tpos: Vector2 = t["pos"]
	var mem := _mem(u)
	var already_holding: bool = bool(mem["holding"]) and String(mem["hold_target"]) == String(t["id"])
	# 已站在合适的攻击距离时停下来读招式；危险预警与投射物闪避在上层优先处理。
	# 近战依招式实际射程，远程依站位偏好，避免每次重选随机位置后绕着目标不停走。
	var edge_now: float = u.position.distance_to(tpos) - u.radius - float(t["radius"])
	var hold: bool = false
	if style == "melee" or style == "tank":
		var hold_melee := _pick_move(sim, u, "melee")
		if hold_melee != "":
			hold = edge_now <= _melee_hold_edge(float(sim.config.move(hold_melee).get("range", 0.0)), already_holding)
	else:
		var hold_proj := _pick_move(sim, u, "projectile")
		if hold_proj != "":
			var retreat_at: float = u.preferred_range * float(_profile(sim, u).get("retreat_when_closer_than", 0.0))
			if style == "ranged" and bool(_mem(u)["pressing"]):
				var press_melee := _pick_move(sim, u, "melee")
				if press_melee != "":
					hold = edge_now <= _melee_hold_edge(float(sim.config.move(press_melee).get("range", 0.0)), false)
				else:
					hold = edge_now <= u.preferred_range * 0.6
			else:
				hold = edge_now >= maxf(retreat_at, u.preferred_range * 0.65) - (HOLD_HYSTERESIS if already_holding else 0.0) and edge_now <= u.preferred_range * 1.1 + (HOLD_HYSTERESIS if already_holding else 0.0) \
					and u.position.distance_to(tpos) <= float(sim.config.move(hold_proj).get("range", 0.0)) * 0.95
		else:
			var hold_melee := _pick_move(sim, u, "melee")
			if hold_melee != "":
				hold = edge_now <= _melee_hold_edge(float(sim.config.move(hold_melee).get("range", 0.0)), already_holding)
	mem["holding"] = hold
	mem["hold_target"] = String(t["id"])
	if hold and not _goal_in_telegraph(sim, u, u.position):
		if style == "ranged" or style == "support":
			if int(sim.tick) < int(mem["step_until"]) and u.position.distance_to(Vector2(mem["step_goal"])) > ARRIVE_RADIUS:
				_move_direct(sim, u, t, Vector2(mem["step_goal"]), dt)
				return
			if int(sim.tick) >= int(mem["next_step_tick"]) and _attack_wait(sim, u) > 0.8 and (t["barrel"] as Dictionary).is_empty():
				var radial: Vector2 = u.position - tpos
				if radial.length_squared() > 0.01:
					var sign: float = float(mem["strafe_sign"])
					var side_goal: Vector2 = sim.arena.clamp_unit(tpos + radial.rotated(deg_to_rad(HOLD_STEP_DEG) * sign), u.radius, WALL_MARGIN)
					if side_goal.distance_to(u.position) > ARRIVE_RADIUS * 2.0 and not _goal_in_telegraph(sim, u, side_goal):
						mem["step_goal"] = side_goal
						mem["step_until"] = int(sim.tick) + maxi(1, int(round(HOLD_STEP_LIMIT * float(sim.tick_rate))))
						mem["next_step_tick"] = int(sim.tick) + maxi(1, int(round(HOLD_STEP_GAP * float(sim.tick_rate))))
						mem["strafe_sign"] = -sign
						_move_direct(sim, u, t, side_goal, dt)
						return
		_stop(u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		_face(u, tpos)
		return
	var goal := _goal_pos(sim, u, t)
	# 近战 / 肉盾（或只能近战打木桶）在近战就绪时切入；保持当前方位角，不额外抽随机数
	var melee_id := _pick_move(sim, u, "melee")
	if bool(t["attackable"]) and melee_id != "" and _cooldown_left(u, melee_id) <= 0.0:
		var wants_melee: bool = style == "melee" or style == "tank"
		if not (t["barrel"] as Dictionary).is_empty() and _pick_move(sim, u, "projectile") == "":
			wants_melee = true
		if wants_melee:
			var rel: Vector2 = Vector2(_mem(u)["goal_rel"])
			if rel.length_squared() < 0.01:
				rel = u.position - tpos
			var reach: float = float(sim.config.move(melee_id).get("range", 0.0)) * ENGAGE_RATIO + u.radius + float(t["radius"])
			var enemy = t.get("unit")
			var center: Vector2 = _pursuit_point(sim, u, enemy) if enemy != null else tpos
			# Approach the predicted contact from our current side, rather than
			# orbiting an outdated side of a moving opponent.
			if enemy != null and center.distance_to(tpos) > 2.0:
				rel = u.position - center
			var engage: Vector2 = sim.arena.clamp_unit(center + rel.normalized() * reach, u.radius)
			if not _goal_in_telegraph(sim, u, engage):
				goal = engage
	var to_goal: Vector2 = goal - u.position
	var dist: float = to_goal.length()
	var tid := String(t["id"])
	if dist < ARRIVE_RADIUS:
		_stop(u)
		sim.set_unit_state(u, "idle", tid)
		_face(u, tpos)
		return
	var state := "seeking"
	var d_now: float = u.position.distance_to(tpos)
	var d_goal: float = goal.distance_to(tpos)
	if d_goal < d_now - 8.0:
		state = "approaching"
	elif d_goal > d_now + 8.0:
		state = "retreating"
	sim.set_unit_state(u, state, tid)
	var scale := clampf(dist / SLOW_RADIUS, MIN_SPEED_SCALE, 1.0)
	_steer(sim, u, to_goal / dist, scale, dist, dt)
	# 侧移时面朝目标，便于阅读；其余面朝移动方向
	if state == "seeking" and d_now < u.preferred_range * 1.6:
		_face(u, tpos)


# 下次有伤害招式可出手还要等多久；包括公共出手间隔。
func _attack_wait(sim, u) -> float:
	var move_wait := INF
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if String(mv.get("kind", "")) in ["melee", "projectile", "volley", "dash"] and float(mv.get("power", 0.0)) > 0.0:
			move_wait = minf(move_wait, _cooldown_left(u, mid))
	return maxf(u.action_cooldown, move_wait if move_wait < INF else 0.0)


# v7：定位战术包给出的目标点（每 tick 按目标位置重算，平滑移动；到达后停下面向目标）。
func _move_direct(sim, u, t: Dictionary, goal: Vector2, dt: float) -> void:
	var tpos: Vector2 = t["pos"]
	var tid := String(t["id"])
	var mem := _mem(u)
	var mode := roles.mode_of(u)
	var same_goal_context: bool = String(mem["direct_target"]) == tid and String(mem["direct_mode"]) == mode
	if not same_goal_context:
		mem["direct_holding"] = false
	mem["direct_target"] = tid
	mem["direct_mode"] = mode
	var to_goal: Vector2 = goal - u.position
	var dist: float = to_goal.length()
	if dist < ARRIVE_RADIUS + (HOLD_HYSTERESIS if bool(mem["direct_holding"]) else 0.0):
		mem["direct_holding"] = true
		_stop(u)
		sim.set_unit_state(u, "idle", tid)
		_face(u, tpos)
		return
	mem["direct_holding"] = false
	var state := "seeking"
	var d_now: float = u.position.distance_to(tpos)
	var d_goal: float = goal.distance_to(tpos)
	if d_goal < d_now - 8.0:
		state = "approaching"
	elif d_goal > d_now + 8.0:
		state = "retreating"
	sim.set_unit_state(u, state, tid)
	_steer(sim, u, to_goal / dist, clampf(dist / SLOW_RADIUS, MIN_SPEED_SCALE, 1.0), dist, dt)
	if state != "approaching" and d_now < u.preferred_range * 1.6:
		_face(u, tpos)


# 平滑转向 + 恒速移动：heading 每 tick 最多转 MAX_TURN_DEG_PER_SEC × dt；静止起步时直接对准。
# 与其他在场单位沿切向避让（去掉朝对方的分量），只受地图边界约束。
func _steer(sim, u, desired: Vector2, speed_scale: float, max_step: float, dt: float) -> float:
	var mem := _mem(u)
	var heading: Vector2 = mem["heading"]
	if desired.length_squared() < 0.000001:
		_stop(u)
		return 0.0
	desired = desired.normalized()
	if int(sim.tick) < int(mem["detour_until"]):
		desired = Vector2(mem["detour_dir"])
	if bool(mem["moving"]) and heading.length_squared() > 0.5:
		var ang: float = heading.angle_to(desired)
		var max_turn: float = deg_to_rad(MAX_TURN_DEG_PER_SEC) * dt
		heading = heading.rotated(clampf(ang, -max_turn, max_turn)).normalized()
	else:
		heading = desired
	# Close the empty distance quickly, then return to readable footwork in range.
	var travel_boost := lerpf(1.0, 1.45, smoothstep(75.0, 170.0, max_step))
	var step: float = minf(sim.effective_speed(u) * dt * speed_scale * travel_boost * (sim.gym.pace(heading) if sim.gym != null else 1.0), max_step)
	var delta: Vector2 = heading * step
	var new_pos: Vector2 = _separated_position(sim, u, delta)
	var moved: float = new_pos.distance_to(u.position)
	if moved < step * 0.15 and step > 0.01:
		mem["blocked_time"] = float(mem["blocked_time"]) + dt
	else:
		mem["blocked_time"] = 0.0
	if float(mem["blocked_time"]) >= BLOCKED_SECONDS and int(sim.tick) >= int(mem["detour_until"]):
		var side := Vector2(-desired.y, desired.x)
		var first: Vector2 = _separated_position(sim, u, side * step)
		var second: Vector2 = _separated_position(sim, u, -side * step)
		if first.distance_to(u.position) >= second.distance_to(u.position):
			heading = side
			new_pos = first
		else:
			heading = -side
			new_pos = second
		moved = new_pos.distance_to(u.position)
		if moved > step * 0.15:
			mem["detour_dir"] = heading
			mem["detour_until"] = int(sim.tick) + maxi(1, int(round(DETOUR_SECONDS * float(sim.tick_rate))))
		mem["blocked_time"] = 0.0
	mem["heading"] = heading
	mem["moving"] = moved > 0.01
	if moved > 0.0001:
		u.facing = (new_pos - u.position) / moved
	u.position = new_pos
	return moved


func _separated_position(sim, u, delta: Vector2) -> Vector2:
	for o in sim.all_on_field_units():
		if o.id == u.id:
			continue
		# 软避让：进入 min_d + BODY_SOFT 范围后按深度逐渐去掉朝对方的分量，贴身时完全去掉（沿切向滑动）
		var min_d: float = u.radius + o.radius + BODY_GAP
		var n: Vector2 = u.position - o.position
		var d: float = n.length()
		if d >= min_d + BODY_SOFT or d < 0.000001:
			continue
		n /= d
		var into: float = -delta.dot(n)
		if into <= 0.0:
			continue
		var factor := clampf((min_d + BODY_SOFT - d) / BODY_SOFT, 0.0, 1.0)
		if (u.position + delta).distance_to(o.position) < min_d:
			factor = 1.0
		delta += n * into * factor
	return sim.arena.clamp_unit(u.position + delta, u.radius)


func _stop(u) -> void:
	var mem := _mem(u)
	mem["moving"] = false


func _face(u, point: Vector2) -> void:
	var v: Vector2 = point - u.position
	if v.length_squared() > 0.000001:
		u.facing = v.normalized()


# ---------------------------------------------------------------- v2 闪避

# 每个威胁（投射物 / 预警）只掷一次：是否反应、反应延迟、无明显偏向时的闪避方向。全部用 sim.rng。
func _seen(sim, u, threat_id: String, chance: float, react_min: float, react_max: float) -> Dictionary:
	var seen: Dictionary = _mem(u)["seen"]
	if not seen.has(threat_id):
		var react: bool = chance >= 1.0 or sim.rng.randf() < chance
		var delay: float = sim.rng.randf_range(react_min, react_max)
		seen[threat_id] = {
			"react": react,
			"at_tick": int(sim.tick) + int(round(delay * float(sim.tick_rate))),
			"sign": 1.0 if sim.rng.randi_range(0, 1) == 0 else -1.0,
		}
	return seen[threat_id]


# 清掉已不存在的投射物 / 预警的记录。
func _forget_stale(sim, u) -> void:
	var mem := _mem(u)
	var seen: Dictionary = mem["seen"]
	if seen.is_empty() and (mem["zone_plan"] as Dictionary).is_empty():
		return
	var live := {}
	for p in sim.projectiles:
		live[String(p["id"])] = true
	for t in sim.telegraphs:
		live[String(t["id"])] = true
	for enemy in sim.units.values():
		if enemy.state == "attacking" and String(sim.config.move(enemy.current_move_id).get("kind", "")) == "dash":
			live["dash:" + enemy.id] = true
		if enemy.state == "attacking" and seen.has("melee:" + enemy.id) and sim.is_heavy_melee(sim.config.move(enemy.current_move_id)):
			live["melee:" + enemy.id] = true
	for k in seen.keys():
		if not live.has(k):
			seen.erase(k)
	var plan: Dictionary = mem["zone_plan"]
	if not plan.is_empty() and not live.has(String(plan["id"])):
		mem["zone_plan"] = {}


func _noticed_zone(sim, u, tele: Dictionary) -> bool:
	var id := String(tele["id"])
	var info: Dictionary = (_mem(u)["seen"] as Dictionary).get(id, {})
	if info.is_empty():
		var p := MovementPlanner.profile(u)
		info = _seen(sim, u, id, float(p["notice"]), float(p["react_min"]), float(p["react_max"]))
	return bool(info["react"]) and sim.tick >= int(info["at_tick"])


# 覆盖本单位的敌方绝招预警（已过反应延迟）；没有返回 null。
func _zone_threat(sim, u):
	var chosen = null
	for t in sim.telegraphs:
		if sim.same_team(String(t["side"]), u.side):
			continue
		var mv: Dictionary = sim.config.move(String(t["move_id"]))
		if String(mv.get("ultimate_target", "")) == "time_room":
			if u.speed <= UltimatePatterns.TIME_ROOM_SPEED:
				continue
		elif float(mv.get("power", 0.0)) <= 0.0 and String(mv.get("status", "")) == "":
			continue
		if not _noticed_zone(sim, u, t):
			continue
		if sim.telegraph_depth(t, u.position, u.radius + ZONE_EXIT_MARGIN) <= 0.0:
			continue
		if chosen == null or float(t["time_left"]) < float(chosen["time_left"]):
			chosen = t
	return chosen


# Replan at most once per short commitment interval, considering all noticed
# warnings and nearby projectiles. A hopeless escape does not suppress attacks.
func _flee_zone(sim, u, tele: Dictionary, dt: float) -> bool:
	var mem := _mem(u)
	var tid := String(tele["id"])
	var plan: Dictionary = mem["zone_plan"]
	if plan.is_empty() or String(plan.get("id", "")) != tid or sim.tick >= int(plan.get("until", -1)):
		plan = MovementPlanner.escape_plan(sim, u, tele, mem["seen"], mem["heading"])
		plan["id"] = tid
		plan["until"] = sim.tick + maxi(1, int(round(MovementPlanner.PLAN_SECONDS * sim.tick_rate)))
		mem["zone_plan"] = plan
	if not bool(plan["evade"]):
		return false
	var to_goal: Vector2 = Vector2(plan["goal"]) - u.position
	if to_goal.length() < ARRIVE_RADIUS:
		mem["zone_plan"] = {}
		return false
	var enemy = sim.units.get(String(tele["unit_id"]))
	sim.set_unit_state(u, "retreating", enemy.id if enemy != null else "")
	var want: float = sim.effective_speed(u) * dt
	var moved := _steer(sim, u, to_goal.normalized(), 1.0, to_goal.length(), dt)
	if moved < want * 0.3:
		plan["until"] = mini(int(plan["until"]), sim.tick + maxi(1, int(round(BLOCKED_SECONDS * sim.tick_rate))))
	return true


func _try_melee_reply(sim, u) -> bool:
	if sim.mode != "1v1" or u.is_partner:
		return false
	var tune: Dictionary = sim.config.section("combat").get("melee_exchange", {})
	var timing := float(tune.get("clash_window", 0.18))
	var power := float(tune.get("clash_power", INF))
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id or not sim.is_close_melee_duel(u, enemy):
			continue
		var first: Dictionary = sim.config.move(enemy.current_move_id)
		if first.get("kind") != "melee" or float(first.get("power", 0.0)) < power:
			continue
		if u.has_shield() or sim.is_protected(u) or not sim.melee_clash_available(u, enemy):
			continue
		if not sim.melee_reaches(enemy, u, enemy.current_move_id, first, enemy.facing):
			continue
		var heading: Vector2 = u.position.direction_to(enemy.position)
		for move_id in u.move_ids:
			var reply: Dictionary = sim.config.move(move_id)
			if reply.get("kind") != "melee" or float(reply.get("power", 0.0)) < power or _cooldown_left(u, move_id) > TIME_EPSILON:
				continue
			if absf(float(reply.get("windup", 0.0)) - enemy.action_time_left) > timing - sim.tick_delta * 0.5:
				continue
			if not sim.melee_reaches(u, enemy, move_id, reply, heading) or sim.estimate_damage(u, enemy, move_id, false) <= 0.0:
				continue
			_start_attack(sim, u, _target_info(sim, enemy.id), move_id, true)
			return true
	return false


# Step just outside the swing, then face the attacker until it commits.
func _try_melee_backstep(sim, u) -> bool:
	if sim.mode != "1v1" or u.is_partner or not sim.identity.can_self_move(sim, u) or u.has_shield() or sim.is_protected(u):
		return false
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id or not sim.is_close_melee_duel(u, enemy):
			continue
		var move: Dictionary = sim.config.move(enemy.current_move_id)
		var left: float = enemy.action_time_left
		if not sim.is_heavy_melee(move):
			continue
		var away: Vector2 = u.position - enemy.position
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		if not profile.is_empty() and not String(profile["kind"]) in AttackPatterns.CONTACT:
			continue
		var reach: float = (sim.melee_reach(move) if profile.is_empty() else AttackPatterns.reach(profile, move)) + u.radius + enemy.radius
		var key: String = "melee:" + enemy.id
		var noticed: Dictionary = _mem(u)["seen"].get(key, {})
		if bool(noticed.get("used", false)) and away.length() > reach:
			_stop(u)
			_face(u, enemy.position)
			return true
		if u.action_cooldown <= TIME_EPSILON or left <= sim.tick_delta:
			continue
		var distance: float = reach - away.length() + 5.0
		if distance < 6.0 or distance > MELEE_STEP_MAX or away.length_squared() < 1.0:
			continue
		var info := _seen(sim, u, key, float(MELEE_STEP_CHANCE.get(u.role, 0.36)), 0.04, 0.09)
		if not bool(info["react"]) or bool(info.get("used", false)) or sim.tick < int(info["at_tick"]):
			continue
		var duration := clampf(distance / (sim.effective_speed(u) * 3.6), 0.12, 0.24)
		if duration + sim.tick_delta > left:
			continue
		for angle in [0.0, deg_to_rad(33.0), deg_to_rad(-33.0)]:
			var goal: Vector2 = sim.arena.clamp_unit(u.position + away.normalized().rotated(angle) * distance, u.radius)
			var inside: bool = goal.distance_to(enemy.position) <= reach + 1.0
			if not profile.is_empty():
				var area := AttackPatterns.area(enemy.position, enemy.facing, enemy.radius, move, profile)
				inside = sim.telegraph_depth(area, goal, u.radius + 1.0) > 0.0
			if inside or _goal_in_telegraph(sim, u, goal):
				continue
			info["used"] = true
			_stop(u)
			sim.set_unit_state(u, "retreating", enemy.id)
			var step: Vector2 = goal - u.position
			sim.identity.push(sim, u, u, step.normalized(), step.length(), duration, "self_dash")
			return true
	return false


# 冲锋目标在前摇末段横移，读到方向后才做反应；靠墙时选可走的一侧。
func _dash_dodge_dir(sim, u) -> Vector2:
	for enemy in sim.units.values():
		if sim.same_team(enemy.side, u.side) or enemy.state != "attacking" or enemy.target_id != u.id:
			continue
		var mv: Dictionary = sim.config.move(enemy.current_move_id)
		if String(mv.get("kind", "")) != "dash" or enemy.action_time_left > 0.42:
			continue
		var toward: Vector2 = u.position - enemy.position
		if toward.length() < 1.0 or toward.length() > float(mv.get("range", 0.0)) + 100.0:
			continue
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		var committed := float(profile.get("recovery", mv.get("dash_miss_recovery", 0.0))) > 0.0
		if committed and u.role == "defender" and u.has_shield() and sim.estimate_damage(enemy, u, enemy.current_move_id, enemy.is_partner) < u.hp * 0.10:
			continue
		var chance := float(DASH_DODGE_CHANCE.get(u.role, 0.45)) if committed else 0.8
		var info := _seen(sim, u, "dash:" + enemy.id, chance, 0.04, 0.14)
		if not bool(info["react"]) or int(sim.tick) < int(info["at_tick"]):
			continue
		var heading: Vector2 = enemy.facing if committed else toward.normalized()
		var perp := Vector2(-heading.y, heading.x)
		var sign: float = float(info["sign"])
		if committed:
			var lateral := toward.dot(perp)
			var clearance: float = u.radius + enemy.radius + DASH_HIT_EDGE
			if absf(lateral) >= clearance or toward.dot(heading) < 0.0:
				continue
			if absf(lateral) > 1.0:
				sign = signf(lateral)
		if sim.arena.is_unit_blocked(u.position + perp * sign * 48.0, u.radius):
			sign = -sign
		return perp * sign
	return Vector2.ZERO


# 来袭敌方投射物的横向闪避方向（单位向量）；无需闪避返回 ZERO。靠墙时选离墙的一侧。
func _projectile_dodge_dir(sim, u, track: bool = false) -> Vector2:
	for p in sim.projectiles:
		if sim.same_team(String(p["side"]), u.side):
			continue
		var v: Vector2 = p["velocity"]
		var vv: float = v.length_squared()
		if vv < 0.000001:
			continue
		var rel: Vector2 = u.position - Vector2(p["position"])
		var t: float = rel.dot(v) / vv
		if t < 0.0 or t > DODGE_HORIZON:
			continue
		if t * sqrt(vv) > float(p["travel_left"]) + u.radius:
			continue
		var off: Vector2 = rel - v * t
		if off.length() > u.radius + DODGE_MARGIN:
			continue
		var info := _seen(sim, u, String(p["id"]), DODGE_CHANCE, DODGE_REACT_MIN, DODGE_REACT_MAX)
		if not bool(info["react"]) or int(sim.tick) < int(info["at_tick"]):
			continue
		var perp := Vector2(-v.y, v.x).normalized()
		var side_off: float = off.dot(perp)
		var sign: float = float(info["sign"]) if absf(side_off) < 1.0 else signf(side_off)
		var probe: Vector2 = u.position + perp * sign * 40.0
		if sim.arena.is_unit_blocked(probe, u.radius):
			sign = -sign
		if track and absf(side_off) < u.radius:
			var origins: Dictionary = p.get("dodge_origins", {})
			if not origins.has(u.id):
				origins[u.id] = u.position
				p["dodge_origins"] = origins
		return perp * sign
	return Vector2.ZERO
