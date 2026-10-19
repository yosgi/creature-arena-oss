extends RefCounted

# 场上单位 AI：寻敌、接近/保持距离/后撤、选择招式。
# 只读写传入的单位与 sim 状态；状态变化统一经 sim.set_unit_state 发 ai_state_changed。
# 这里的常量是行为比例，不涉及费用、伤害、时长等平衡数值（那些全部来自配置）。

# preferred_range 上方的容差比例：超出 (1 + HOLD_BAND) 倍才开始接近。
# 浮点累减的残差容差，与 battle_sim.TIME_EPSILON 一致
const TIME_EPSILON := 0.000001
const HOLD_BAND := 0.2
# 距离小于 preferred_range × 此比例视为太近：远程就绪时先后撤再发射。
const MIN_FIRE_RATIO := 0.55
# 发射投射物时视线检查给障碍外扩的距离（近似投射物半径）。
const PROJECTILE_LOS_MARGIN := 6.0
# 实际位移低于期望位移的此比例视为被卡住。
const STUCK_MOVE_RATIO := 0.25
# 连续卡住多少秒后触发侧移 / 允许近距离发射（换算成 tick）。
const STUCK_SECONDS := 0.4
# 后撤时依次尝试的偏转角（度），选能拉开最远距离的方向。
const RETREAT_ANGLES := [0.0, 45.0, -45.0, 90.0, -90.0]
# 每次出手后重新随机的保持距离比例区间（让站位有变化）。
const HOLD_RATIO_MIN := 0.8
const HOLD_RATIO_MAX := 1.1
# 每次出手后有此概率进入"压制"：远程冷却期间主动贴身近战。
const PRESS_CHANCE := 0.3
# 冷却等待时横向游走：每段持续秒数区间、静止概率、速度比例。
const STRAFE_SECONDS_MIN := 0.4
const STRAFE_SECONDS_MAX := 1.2
const STRAFE_STILL_CHANCE := 0.3
const STRAFE_SPEED_RATIO := 0.6
# v2 闪避：敌方远程就绪 / 正在前摇远程招式时的横向走位速度比例（不再原地静止）。
const EVASIVE_SPEED_RATIO := 0.85
# 敌方投射物：预计在此秒数内飞到、且最近距离 < 半径 + DODGE_MARGIN 的才视为威胁。
const DODGE_HORIZON := 0.8
const DODGE_MARGIN := 6.0
# 每颗来袭投射物只掷一次是否反应及反应延迟（秒），可观察但不必躲。
const DODGE_CHANCE := 0.55
const DODGE_REACT_MIN := 0.05
const DODGE_REACT_MAX := 0.25
# 敌方绝招预警：每个预警掷一次反应延迟（秒）后全速移出区域。
const ZONE_REACT_MIN := 0.15
const ZONE_REACT_MAX := 0.5
const ZONE_EXIT_MARGIN := 4.0
const ZONE_FLEE_DIRECTIONS := 16

var _memory: Dictionary = {}   # unit_id -> 每个单位的 AI 记忆


func _mem(u) -> Dictionary:
	if not _memory.has(u.id):
		_memory[u.id] = {
			"stuck": 0, "sidestep": 0, "side_sign": 1.0,
			"hold_ratio": 1.0, "press": false,
			"strafe_ticks": 0, "strafe_sign": 0.0,
			"seen": {},   # 投射物 / 预警 id -> {react, at_tick, sign}
		}
	return _memory[u.id]


# 每 tick 由 sim 对每个在场单位调用一次。
func update(sim, u, dt: float) -> void:
	_tick_move_cooldowns(u, dt)
	if u.state == "channeling":
		# 施放绝招期间原地不动，计时与结算由 sim 负责
		return
	if u.state == "entering":
		u.action_time_left -= dt
		if u.action_time_left <= TIME_EPSILON:
			u.action_time_left = 0.0
			sim.set_unit_state(u, "idle", "")
		return
	if u.state == "attacking":
		var tgt = sim.units.get(u.target_id)
		if tgt != null:
			_face(u, tgt.position)
		u.action_time_left -= dt
		if u.action_time_left > TIME_EPSILON:
			return
		# 前摇结束：结算近战或发射投射物，然后同一 tick 内立即决定下一步
		u.action_time_left = 0.0
		sim.resolve_attack(u)
		u.current_move_id = ""
		if sim.is_over:
			return
	_think(sim, u, dt)


func _tick_move_cooldowns(u, dt: float) -> void:
	for move_id in u.move_cooldowns.keys():
		var left: float = float(u.move_cooldowns[move_id])
		if left > 0.0:
			var rest: float = left - dt
			u.move_cooldowns[move_id] = rest if rest > TIME_EPSILON else 0.0


func _pick_move(sim, u, kind: String) -> String:
	for move_id in u.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		if String(mv.get("kind", "")) == kind:
			return move_id
	return ""


func _cooldown_left(u, move_id: String) -> float:
	if move_id == "":
		return INF
	return float(u.move_cooldowns.get(move_id, 0.0))


func _think(sim, u, dt: float) -> void:
	_forget_stale(sim, u)
	# 0) 位于敌方绝招预警区域内（反应延迟过后）：优先移出
	var zone = _zone_threat(sim, u)
	if zone != null:
		_flee_zone(sim, u, zone, dt)
		return
	var target = sim.get_active_unit(sim.other_side(u.side))
	if target == null or not target.is_alive() or not target.is_on_field():
		_set_idle(sim, u, "")
		return
	# 0b) 有敌方投射物飞来且决定反应：横向闪避
	var dodge := _projectile_dodge_dir(sim, u)
	if dodge != Vector2.ZERO:
		_dodge(sim, u, target, dodge, dt)
		return
	if target.state == "entering":
		# 对手处于入场保护：靠拢到预定距离但不出手
		sim.set_unit_state(u, "seeking", target.id)
		if u.position.distance_to(target.position) > u.preferred_range:
			_approach(sim, u, target, dt, "seeking")
		else:
			_face(u, target.position)
		return

	var d: float = u.position.distance_to(target.position)
	var edge: float = d - u.radius - target.radius
	var los: bool = sim.arena.has_line_of_sight(u.position, target.position, PROJECTILE_LOS_MARGIN)
	var mem := _mem(u)
	var stuck_ticks := maxi(1, int(round(STUCK_SECONDS * float(sim.tick_rate))))
	var stuck: bool = int(mem["stuck"]) >= stuck_ticks

	var melee_id := _pick_move(sim, u, "melee")
	var proj_id := _pick_move(sim, u, "projectile")
	var melee_mv: Dictionary = sim.config.move(melee_id) if melee_id != "" else {}
	var proj_mv: Dictionary = sim.config.move(proj_id) if proj_id != "" else {}
	var melee_ready := melee_id != "" and _cooldown_left(u, melee_id) <= 0.0
	var proj_ready := proj_id != "" and _cooldown_left(u, proj_id) <= 0.0
	var melee_range: float = float(melee_mv.get("range", 0.0))
	var proj_range: float = float(proj_mv.get("range", 0.0))
	var min_fire: float = u.preferred_range * MIN_FIRE_RATIO

	# 1) 近身且近战就绪：直接近战
	if melee_ready and edge <= melee_range:
		_start_attack(sim, u, target, melee_id)
		return
	# 2) 远程就绪、射程内、有视线、距离不过近（或后撤被卡住/没有近战）：发射
	if proj_ready and d <= proj_range and los and (d >= min_fire or stuck or melee_id == ""):
		_start_attack(sim, u, target, proj_id)
		return
	# 3) 远程就绪但太近：后撤拉开距离
	if proj_ready and los and d < min_fire:
		_retreat(sim, u, target, dt)
		return
	# 4) 远程就绪但射程外或被遮挡：接近 / 绕行
	if proj_ready:
		_approach(sim, u, target, dt)
		return
	# 5) 已经贴得较近（或处于压制）、远程冷却中、近战就绪且来得及在远程就绪前出手：贴上去近战
	if melee_ready and (d < min_fire or bool(mem["press"])):
		var speed_eff: float = maxf(1.0, u.speed * sim.terrain_speed_multiplier())
		var reach_time: float = maxf(0.0, edge - melee_range) / speed_eff + float(melee_mv.get("windup", 0.0))
		if _cooldown_left(u, proj_id) > reach_time:
			_approach(sim, u, target, dt)
			return
	# 6) 都在冷却：保持在 preferred_range 附近，期间横向游走
	var hold: float = u.preferred_range * float(mem["hold_ratio"])
	if not los or d > hold * (1.0 + HOLD_BAND):
		_approach(sim, u, target, dt)
	elif u.state == "approaching" and d > hold:
		_approach(sim, u, target, dt)
	else:
		_strafe(sim, u, target, hold, dt, _enemy_ranged_threat(sim, u, target))


func _set_idle(sim, u, target_id: String) -> void:
	var mem := _mem(u)
	mem["stuck"] = 0
	mem["sidestep"] = 0
	sim.set_unit_state(u, "idle", target_id)


func _start_attack(sim, u, target, move_id: String) -> void:
	var mv: Dictionary = sim.config.move(move_id)
	var mem := _mem(u)
	mem["stuck"] = 0
	mem["sidestep"] = 0
	u.current_move_id = move_id
	u.action_time_left = float(mv.get("windup", 0.0))
	u.move_cooldowns[move_id] = float(mv.get("cooldown", 0.0))
	mem["hold_ratio"] = sim.rng.randf_range(HOLD_RATIO_MIN, HOLD_RATIO_MAX)
	# 远程招式被克制（属性 × 地形倍率低于近战）时总是压上近战，否则按概率
	mem["press"] = sim.rng.randf() < PRESS_CHANCE or _melee_preferred(sim, u, target)
	mem["strafe_ticks"] = 0
	_face(u, target.position)
	sim.set_unit_state(u, "attacking", target.id)
	sim.emit_event("attack_started", {
		"unit_id": u.id,
		"target_id": target.id,
		"move_id": move_id,
		"windup": float(mv.get("windup", 0.0)),
	})


# 接近目标：直线被障碍挡住时走障碍外扩角点；持续卡住时随机方向侧移一段。
func _approach(sim, u, target, dt: float, state: String = "approaching") -> void:
	sim.set_unit_state(u, state, target.id)
	var mem := _mem(u)
	var step: float = u.speed * sim.terrain_speed_multiplier() * dt
	var waypoint: Vector2 = sim.arena.next_waypoint(u.position, target.position, u.radius)
	var dir: Vector2 = waypoint - u.position
	var max_step: float = dir.length()
	if waypoint == target.position:
		# 不要挤进对方身体
		max_step = maxf(0.0, max_step - (u.radius + target.radius + 2.0))
	if int(mem["sidestep"]) > 0:
		mem["sidestep"] = int(mem["sidestep"]) - 1
		var base: Vector2 = (target.position - u.position).normalized()
		dir = Vector2(-base.y, base.x) * float(mem["side_sign"])
		max_step = step
	if dir.length_squared() < 0.000001 or max_step <= 0.0:
		_face(u, target.position)
		return
	var desired: float = minf(step, max_step)
	var moved := _move(sim, u, dir.normalized() * desired)
	_track_stuck(sim, u, moved, desired)
	if int(mem["stuck"]) >= maxi(1, int(round(STUCK_SECONDS * float(sim.tick_rate)))) and int(mem["sidestep"]) == 0:
		# 卡住：随机选一侧横移一段时间再重试
		mem["sidestep"] = maxi(1, int(round(STUCK_SECONDS * float(sim.tick_rate))))
		mem["side_sign"] = 1.0 if sim.rng.randi_range(0, 1) == 0 else -1.0
		mem["stuck"] = 0


# 近战招式对目标的综合倍率是否高于远程招式。
func _melee_preferred(sim, u, target) -> bool:
	var melee_id := _pick_move(sim, u, "melee")
	var proj_id := _pick_move(sim, u, "projectile")
	if melee_id == "" or proj_id == "":
		return false
	return _move_multiplier(sim, melee_id, target) > _move_multiplier(sim, proj_id, target) + 0.001


func _move_multiplier(sim, move_id: String, target) -> float:
	var mtype := String(sim.config.move(move_id).get("type", "normal"))
	return sim.config.type_multiplier(mtype, target.type) * sim.config.terrain_type_multiplier(sim.terrain, mtype)


# 冷却等待：绕目标横向游走一段或原地等一段（随机），同时把距离拉回 hold。
# evasive（敌方远程就绪或正在前摇远程）时不原地静止，并以更高速度横移，让闪避可被观察到。
func _strafe(sim, u, target, hold: float, dt: float, evasive: bool = false) -> void:
	var mem := _mem(u)
	if evasive and float(mem["strafe_sign"]) == 0.0:
		mem["strafe_ticks"] = 0
	if int(mem["strafe_ticks"]) <= 0:
		var secs: float = sim.rng.randf_range(STRAFE_SECONDS_MIN, STRAFE_SECONDS_MAX)
		mem["strafe_ticks"] = maxi(1, int(round(secs * float(sim.tick_rate))))
		if not evasive and sim.rng.randf() < STRAFE_STILL_CHANCE:
			mem["strafe_sign"] = 0.0
		else:
			mem["strafe_sign"] = 1.0 if sim.rng.randi_range(0, 1) == 0 else -1.0
	mem["strafe_ticks"] = int(mem["strafe_ticks"]) - 1
	var sign: float = float(mem["strafe_sign"])
	if sign == 0.0:
		_set_idle(sim, u, target.id)
		_face(u, target.position)
		return
	sim.set_unit_state(u, "seeking", target.id)
	var to_t: Vector2 = target.position - u.position
	var dist: float = to_t.length()
	if dist < 0.0001:
		return
	var radial: Vector2 = to_t / dist
	var tangent := Vector2(-radial.y, radial.x) * sign
	var dir: Vector2 = (tangent + radial * clampf((dist - hold) / maxf(hold, 1.0), -1.0, 1.0)).normalized()
	var ratio := EVASIVE_SPEED_RATIO if evasive else STRAFE_SPEED_RATIO
	var desired: float = u.speed * sim.terrain_speed_multiplier() * ratio * dt
	var moved := _move(sim, u, dir * desired)
	_face(u, target.position)
	if moved < desired * STUCK_MOVE_RATIO:
		# 撞墙/障碍：换个方向
		mem["strafe_sign"] = -sign


# 后撤：在若干偏转方向中选能离目标最远的一个（贴墙时会沿墙滑开）。
func _retreat(sim, u, target, dt: float) -> void:
	sim.set_unit_state(u, "retreating", target.id)
	var step: float = u.speed * sim.terrain_speed_multiplier() * dt
	var away: Vector2 = u.position - target.position
	if away.length_squared() < 0.000001:
		away = Vector2.DOWN if u.side == "player" else Vector2.UP
	away = away.normalized()
	var best_pos: Vector2 = u.position
	var best_dist: float = u.position.distance_to(target.position)
	for angle in RETREAT_ANGLES:
		var cand_dir := away.rotated(deg_to_rad(float(angle)))
		var cand: Vector2 = sim.arena.resolve_move(u.position, u.position + cand_dir * step, u.radius)
		var cd: float = cand.distance_to(target.position)
		if cd > best_dist + 0.001:
			best_dist = cd
			best_pos = cand
	var moved: float = best_pos.distance_to(u.position)
	if moved > 0.0001:
		u.facing = (best_pos - u.position).normalized()
	u.position = best_pos
	_track_stuck(sim, u, moved, step)


func _move(sim, u, delta: Vector2) -> float:
	var new_pos: Vector2 = sim.arena.resolve_move(u.position, u.position + delta, u.radius)
	var moved: float = new_pos.distance_to(u.position)
	if moved > 0.0001:
		u.facing = (new_pos - u.position).normalized()
	u.position = new_pos
	return moved


func _track_stuck(_sim, u, moved: float, desired: float) -> void:
	var mem := _mem(u)
	if desired > 0.0001 and moved < desired * STUCK_MOVE_RATIO:
		mem["stuck"] = int(mem["stuck"]) + 1
	else:
		mem["stuck"] = 0


func _face(u, point: Vector2) -> void:
	var v: Vector2 = point - u.position
	if v.length_squared() > 0.000001:
		u.facing = v.normalized()


# 单位离场/倒地时清掉记忆。
func forget(unit_id: String) -> void:
	_memory.erase(unit_id)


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
	var seen: Dictionary = _mem(u)["seen"]
	if seen.is_empty():
		return
	var live := {}
	for p in sim.projectiles:
		live[String(p["id"])] = true
	for t in sim.telegraphs:
		live[String(t["id"])] = true
	for k in seen.keys():
		if not live.has(k):
			seen.erase(k)


# 覆盖本单位的敌方绝招预警（已过反应延迟）；没有返回 null。
func _zone_threat(sim, u):
	for t in sim.telegraphs:
		if String(t["side"]) == u.side:
			continue
		if sim.telegraph_depth(t, u.position, u.radius + ZONE_EXIT_MARGIN) <= 0.0:
			continue
		var info := _seen(sim, u, String(t["id"]), 1.0, ZONE_REACT_MIN, ZONE_REACT_MAX)
		if int(sim.tick) < int(info["at_tick"]):
			continue
		return t
	return null


# 在若干方向中选移动后与区域重叠最浅的一个，全速移出。
func _flee_zone(sim, u, tele: Dictionary, dt: float) -> void:
	var enemy = sim.get_active_unit(sim.other_side(u.side))
	sim.set_unit_state(u, "retreating", enemy.id if enemy != null else "")
	var step: float = u.speed * sim.terrain_speed_multiplier() * dt
	var best_pos: Vector2 = u.position
	var best_depth: float = sim.telegraph_depth(tele, u.position, u.radius + ZONE_EXIT_MARGIN)
	for i in ZONE_FLEE_DIRECTIONS:
		var dir := Vector2.RIGHT.rotated(TAU * float(i) / float(ZONE_FLEE_DIRECTIONS))
		var cand: Vector2 = sim.arena.resolve_move(u.position, u.position + dir * step, u.radius)
		var depth: float = sim.telegraph_depth(tele, cand, u.radius + ZONE_EXIT_MARGIN)
		if depth < best_depth - 0.001:
			best_depth = depth
			best_pos = cand
	if best_pos.distance_to(u.position) > 0.0001:
		u.facing = (best_pos - u.position).normalized()
	u.position = best_pos


# 来袭敌方投射物的横向闪避方向（单位向量）；无需闪避返回 ZERO。
func _projectile_dodge_dir(sim, u) -> Vector2:
	for p in sim.projectiles:
		if String(p["side"]) == u.side:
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
		return perp * sign
	return Vector2.ZERO


# 全速横移；被墙挡住则反向。
func _dodge(sim, u, target, dir: Vector2, dt: float) -> void:
	sim.set_unit_state(u, "seeking", target.id)
	var step: float = u.speed * sim.terrain_speed_multiplier() * dt
	var moved := _move(sim, u, dir * step)
	if moved < step * STUCK_MOVE_RATIO:
		_move(sim, u, -dir * step)
	_face(u, target.position)


# 敌方远程招式就绪（射程内、有视线）或正在前摇远程招式。
func _enemy_ranged_threat(sim, u, enemy) -> bool:
	if enemy.state == "attacking" and enemy.current_move_id != "":
		return String(sim.config.move(enemy.current_move_id).get("kind", "")) == "projectile"
	var proj_id := _pick_move(sim, enemy, "projectile")
	if proj_id == "" or _cooldown_left(enemy, proj_id) > 0.0:
		return false
	var rng_px: float = float(sim.config.move(proj_id).get("range", 0.0))
	if u.position.distance_to(enemy.position) > rng_px * 1.1:
		return false
	return sim.arena.has_line_of_sight(enemy.position, u.position, PROJECTILE_LOS_MARGIN)
