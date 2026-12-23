extends RefCounted

# Walking out of danger: noticing warned areas, dashes, melee windups and projectiles after a reaction delay, and choosing
# the direction to leave.
const UnitTargeting := preload("res://scripts/battle/unit_targeting.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const MovementPlanner := preload("res://scripts/battle/movement_planner.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const UnitSteering := preload("res://scripts/battle/unit_steering.gd")

const TIME_EPSILON := 0.000001

# An enemy projectile is a threat if it arrives within this many seconds and passes closer than radius + DODGE_MARGIN.
const DODGE_HORIZON := 0.8
const DODGE_MARGIN := 6.0
# Each projectile gets one roll for whether to react and one for the delay in seconds.
const DODGE_CHANCE := 0.55
const DODGE_REACT_MIN := 0.05
const DODGE_REACT_MAX := 0.25
const DASH_DODGE_CHANCE := {"speedster": 0.65, "attacker": 0.55, "defender": 0.35, "supporter": 0.50, "all_rounder": 0.45}
const MELEE_STEP_CHANCE := {"speedster": 0.62, "attacker": 0.46, "all_rounder": 0.42, "supporter": 0.37, "defender": 0.18}
const MELEE_STEP_MAX := 78.0


# One roll per threat (projectile or warned area): whether to react, the delay, and a side when neither is better. Uses
# sim.rng only.
static func _seen(ai, sim, u, threat_id: String, chance: float, react_min: float, react_max: float) -> Dictionary:
	var seen: Dictionary = ai._mem(u)["seen"]
	if not seen.has(threat_id):
		var react: bool = chance >= 1.0 or sim.rng.randf() < chance
		var delay: float = sim.rng.randf_range(react_min, react_max)
		seen[threat_id] = {
			"react": react,
			"at_tick": int(sim.tick) + int(round(delay * float(sim.tick_rate))),
			"sign": 1.0 if sim.rng.randi_range(0, 1) == 0 else -1.0,
		}
	return seen[threat_id]


# Drops records of projectiles and warned areas that no longer exist.
static func forget_stale(ai, sim, u) -> void:
	var mem: Dictionary = ai._mem(u)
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


static func noticed_zone(ai, sim, u, tele: Dictionary) -> bool:
	var id := String(tele["id"])
	var info: Dictionary = (ai._mem(u)["seen"] as Dictionary).get(id, {})
	if info.is_empty():
		var p := MovementPlanner.profile(u)
		info = _seen(ai, sim, u, id, float(p["notice"]), float(p["react_min"]), float(p["react_max"]))
	return bool(info["react"]) and sim.tick >= int(info["at_tick"])


# Enemy signature area covering this unit after the reaction delay, or null.
static func zone_threat(ai, sim, u):
	var chosen = null
	for t in sim.telegraphs:
		if sim.same_team(String(t["side"]), u.side):
			continue
		var mv: Dictionary = sim.config.move(String(t["move_id"]))
		if String(mv.get("ultimate_target", "")) == "time_room":
			if u.speed <= MoveFields.TIME_ROOM_SPEED:
				continue
		elif float(mv.get("power", 0.0)) <= 0.0 and String(mv.get("status", "")) == "":
			continue
		if not noticed_zone(ai, sim, u, t):
			continue
		if sim.telegraph_depth(t, u.position, u.radius + ai.ZONE_EXIT_MARGIN) <= 0.0:
			continue
		if chosen == null or float(t["time_left"]) < float(chosen["time_left"]):
			chosen = t
	return chosen


# Replan at most once per short commitment interval, considering all noticed
# warnings and nearby projectiles. A hopeless escape does not suppress attacks.
static func flee_zone(ai, sim, u, tele: Dictionary, dt: float) -> bool:
	var mem: Dictionary = ai._mem(u)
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
	if to_goal.length() < UnitSteering.ARRIVE_RADIUS:
		mem["zone_plan"] = {}
		return false
	var enemy = sim.units.get(String(tele["unit_id"]))
	sim.set_unit_state(u, "retreating", enemy.id if enemy != null else "")
	var want: float = sim.effective_speed(u) * dt
	var moved: float = UnitSteering.steer(ai, sim, u, to_goal.normalized(), 1.0, to_goal.length(), dt)
	if moved < want * 0.3:
		plan["until"] = mini(int(plan["until"]), sim.tick + maxi(1, int(round(UnitSteering.BLOCKED_SECONDS * sim.tick_rate))))
	return true


static func try_melee_reply(ai, sim, u) -> bool:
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
			if reply.get("kind") != "melee" or float(reply.get("power", 0.0)) < power or ai._cooldown_left(u, move_id) > TIME_EPSILON:
				continue
			if absf(float(reply.get("windup", 0.0)) - enemy.action_time_left) > timing - sim.tick_delta * 0.5:
				continue
			if not sim.melee_reaches(u, enemy, move_id, reply, heading) or sim.estimate_damage(u, enemy, move_id, false) <= 0.0:
				continue
			ai._start_attack(sim, u, UnitTargeting.target_info(sim, enemy.id), move_id, true)
			return true
	return false


# Step just outside the swing, then face the attacker until it commits.
static func try_melee_backstep(ai, sim, u) -> bool:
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
		var noticed: Dictionary = ai._mem(u)["seen"].get(key, {})
		if bool(noticed.get("used", false)) and away.length() > reach:
			UnitSteering.stop(ai, u)
			UnitSteering.face(u, enemy.position)
			return true
		if u.action_cooldown <= TIME_EPSILON or left <= sim.tick_delta:
			continue
		var distance: float = reach - away.length() + 5.0
		if distance < 6.0 or distance > MELEE_STEP_MAX or away.length_squared() < 1.0:
			continue
		var info := _seen(ai, sim, u, key, float(MELEE_STEP_CHANCE.get(u.role, 0.36)), 0.04, 0.09)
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
			if inside or UnitSteering.goal_in_telegraph(ai, sim, u, goal):
				continue
			info["used"] = true
			UnitSteering.stop(ai, u)
			sim.set_unit_state(u, "retreating", enemy.id)
			var step: Vector2 = goal - u.position
			sim.identity.push(sim, u, u, step.normalized(), step.length(), duration, "self_dash")
			return true
	return false


# Sidesteps late in a dash windup, once its direction is readable. Near a wall, picks the open side.
static func dash_dodge_dir(ai, sim, u) -> Vector2:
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
		var info := _seen(ai, sim, u, "dash:" + enemy.id, chance, 0.04, 0.14)
		if not bool(info["react"]) or int(sim.tick) < int(info["at_tick"]):
			continue
		var heading: Vector2 = enemy.facing if committed else toward.normalized()
		var perp := Vector2(-heading.y, heading.x)
		var sign: float = float(info["sign"])
		if committed:
			var lateral := toward.dot(perp)
			var clearance: float = u.radius + enemy.radius + ai.DASH_HIT_EDGE
			if absf(lateral) >= clearance or toward.dot(heading) < 0.0:
				continue
			if absf(lateral) > 1.0:
				sign = signf(lateral)
		if sim.arena.is_unit_blocked(u.position + perp * sign * 48.0, u.radius):
			sign = -sign
		return perp * sign
	return Vector2.ZERO


# Unit vector to sidestep an incoming projectile, or ZERO. Near a wall, picks the side away from it.
static func projectile_dodge_dir(ai, sim, u, track: bool = false) -> Vector2:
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
		var info := _seen(ai, sim, u, String(p["id"]), DODGE_CHANCE, DODGE_REACT_MIN, DODGE_REACT_MAX)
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
