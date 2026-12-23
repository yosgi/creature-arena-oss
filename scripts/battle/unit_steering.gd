extends RefCounted

# Walking: where a unit wants to stand, and the smoothed steps that take it there around bodies, walls and warned areas.
const MovementPlanner := preload("res://scripts/battle/movement_planner.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")

# Turn rate limit in degrees per second; every change of direction is smoothed by it.
const MAX_TURN_DEG_PER_SEC := 600.0
# Arrival distance and slow-down radius in pixels, and the lowest speed ratio while slowing down.
const ARRIVE_RADIUS := 5.0
const SLOW_RADIUS := 22.0
const MIN_SPEED_SCALE := 0.52
# Width in pixels of the zone where speed towards another unit fades out; switching it on and off would jitter.
const BODY_SOFT := 14.0
# When stuck against another unit, walk around its side for a moment instead of marching on the spot.
const BLOCKED_SECONDS := 0.2
const DETOUR_SECONDS := 0.65
# A ranged unit waiting for its next shot sometimes steps sideways at the same distance, keeping one goal for a while.
const HOLD_STEP_DEG := 32.0
const HOLD_STEP_GAP := 2.4
const HOLD_STEP_LIMIT := 0.9
# Strafe arc in degrees, scaled by strafe_weight and added to the random angle, and the chance to flip it per decision.
const STRAFE_ARC_DEG := 50.0
const STRAFE_FLIP_CHANCE := 0.35
# Angle offsets in degrees tried in order when a goal falls in a warned area, a corner or a teammate.
const GOAL_TRY_ANGLES := [0.0, 35.0, -35.0, 70.0, -70.0, 110.0, -110.0, 180.0]
# Melee and tank units with melee ready close in to melee range x this.
const ENGAGE_RATIO := 0.6


# Picks a short-lived position anchored to the target (goal_rel = goal - target position), using only sim.rng.
static func decide_goal(ai, sim, u, t: Dictionary) -> void:
	var style: String = ai._movement_style(sim, u)
	var mem: Dictionary = ai._mem(u)
	var prof: Dictionary = ai._profile(sim, u)
	var tpos: Vector2 = t["pos"]
	var trad: float = float(t["radius"])
	var interval: Array = prof.get("decision_interval", [1.0, 1.0]) if prof.get("decision_interval", [1.0, 1.0]) is Array else [1.0, 1.0]
	var secs: float = sim.rng.randf_range(float(interval[0]), float(interval[interval.size() - 1]))
	mem["decide_tick"] = int(sim.tick) + maxi(1, int(round(secs * float(sim.tick_rate))))
	var rf: Array = prof.get("range_factor", [1.0, 1.0]) if prof.get("range_factor", [1.0, 1.0]) is Array else [1.0, 1.0]
	var r_edge: float = u.preferred_range * sim.rng.randf_range(float(rf[0]), float(rf[rf.size() - 1]))
	# Ranged units press forward now and then, up to melee range if they have a melee move. Lasts a few seconds so that they
	# do not hop back and forth on every decision.
	if style == "ranged" and int(sim.tick) >= int(mem["press_until_tick"]):
		var pressure_chance: float = float(prof.get("pressure_chance_with_melee", 0.0)) if ai._pick_move(sim, u, "melee") != "" else float(prof.get("pressure_chance", 0.0))
		mem["pressing"] = sim.rng.randf() < pressure_chance
		mem["press_until_tick"] = int(sim.tick) + maxi(1, int(round(float(prof.get("pressure_seconds", 4.0)) * float(sim.tick_rate))))
	if style == "ranged" and bool(mem["pressing"]):
		var press_melee: String = ai._pick_move(sim, u, "melee")
		if press_melee != "":
			r_edge = minf(r_edge, float(sim.config.move(press_melee).get("range", 0.0)) * 0.65)
		else:
			r_edge = minf(r_edge, u.preferred_range * 0.55)
	if not (t["barrel"] as Dictionary).is_empty():
		# Barrel: stand where a move can reach it.
		var proj_id: String = ai._pick_move(sim, u, "projectile")
		var melee_id: String = ai._pick_move(sim, u, "melee")
		if proj_id != "" and r_edge > 60.0:
			r_edge = minf(r_edge, float(sim.config.move(proj_id).get("range", 0.0)) * 0.6)
		elif melee_id != "":
			r_edge = float(sim.config.move(melee_id).get("range", 0.0)) * ENGAGE_RATIO
	# preferred_range can exceed the real move range, which would leave the unit standing out of reach at its goal.
	var shot_id: String = ai._pick_move(sim, u, "projectile")
	var close_id: String = ai._pick_move(sim, u, "melee")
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
	var ally = ai._ally(sim, u)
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
		var clamped: Vector2 = sim.arena.clamp_unit(goal, u.radius, ai.WALL_MARGIN)
		var cost: float = clamped.distance_to(goal) + absf(float(extra)) * 0.05
		if goal_in_telegraph(ai, sim, u, clamped):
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


static func goal_pos(ai, sim, u, t: Dictionary) -> Vector2:
	var mem: Dictionary = ai._mem(u)
	var center: Vector2 = t["pos"]
	var enemy = t.get("unit")
	if enemy != null:
		center = pursuit_point(ai, sim, u, enemy)
	var goal: Vector2 = sim.arena.clamp_unit(center + Vector2(mem["goal_rel"]), u.radius, ai.WALL_MARGIN)
	if center != Vector2(t["pos"]) and goal_in_telegraph(ai, sim, u, goal):
		goal = sim.arena.clamp_unit(Vector2(t["pos"]) + Vector2(mem["goal_rel"]), u.radius, ai.WALL_MARGIN)
	return goal


static func goal_in_telegraph(ai, sim, u, p: Vector2) -> bool:
	for tele in sim.telegraphs:
		if sim.same_team(String(tele["side"]), u.side):
			continue
		var move: Dictionary = sim.config.move(String(tele["move_id"]))
		if String(move.get("ultimate_target", "")) == "time_room" and u.speed <= MoveFields.TIME_ROOM_SPEED:
			continue
		if ai._noticed_zone(sim, u, tele) and sim.telegraph_depth(tele, p, u.radius + ai.ZONE_EXIT_MARGIN) > 0.0:
			return true
	return false


static func anticipate(sim, enemy, seconds: float) -> Vector2:
	return MovementPlanner.observed_position(sim, enemy, seconds)


static func pursuit_point(ai, sim, u, enemy) -> Vector2:
	var reach: float = u.radius + enemy.radius
	var melee: String = ai._pick_move(sim, u, "melee")
	if melee != "":
		reach += float(sim.config.move(melee).get("range", 0.0)) * ENGAGE_RATIO
	# Stay on the current target when already in contact. Ranged units only
	# lead when closing a gap, never walk out of a usable firing position.
	if u.position.distance_to(enemy.position) <= reach + 10.0:
		return enemy.position
	if ai._movement_style(sim, u) in ["ranged", "support"] and u.position.distance_to(enemy.position) <= u.preferred_range + u.radius + enemy.radius:
		return enemy.position
	var cached: Dictionary = ai._mem(u)["pursuit"]
	if cached.get("target", "") == enemy.id and sim.tick < int(cached.get("until", -1)):
		return Vector2(cached["point"])
	var point := MovementPlanner.intercept_position(sim, u, enemy, reach)
	# Do not knowingly cut through an imminent danger area to intercept.
	for fraction in [0.33, 0.66, 1.0]:
		if goal_in_telegraph(ai, sim, u, u.position.lerp(point, fraction)):
			point = enemy.position
			break
	ai._mem(u)["pursuit"] = {"target": enemy.id, "point": point,
		"until": sim.tick + maxi(1, int(round(MovementPlanner.PLAN_SECONDS * sim.tick_rate)))}
	return point


# The holding hysteresis must stay within real reach: +12 px would leave a short move unable to connect.
static func _melee_hold_edge(ai, reach: float, already_holding: bool) -> float:
	return minf(maxf(0.0, reach - 0.25), reach * 0.8 + (ai.HOLD_HYSTERESIS if already_holding else 0.0))


static func move_to_goal(ai, sim, u, t: Dictionary, dt: float) -> void:
	var style: String = ai._movement_style(sim, u)
	var tpos: Vector2 = t["pos"]
	var mem: Dictionary = ai._mem(u)
	var already_holding: bool = bool(mem["holding"]) and String(mem["hold_target"]) == String(t["id"])
	# Stop at a good attack distance so the player can read the move; danger and dodging were handled earlier. Melee uses
	# the move's real reach, ranged the preferred distance, instead of circling through random goals.
	var edge_now: float = u.position.distance_to(tpos) - u.radius - float(t["radius"])
	var hold: bool = false
	if style == "melee" or style == "tank":
		var hold_melee: String = ai._pick_move(sim, u, "melee")
		if hold_melee != "":
			hold = edge_now <= _melee_hold_edge(ai, float(sim.config.move(hold_melee).get("range", 0.0)), already_holding)
	else:
		var hold_proj: String = ai._pick_move(sim, u, "projectile")
		if hold_proj != "":
			var retreat_at: float = u.preferred_range * float(ai._profile(sim, u).get("retreat_when_closer_than", 0.0))
			if style == "ranged" and bool(ai._mem(u)["pressing"]):
				var press_melee: String = ai._pick_move(sim, u, "melee")
				if press_melee != "":
					hold = edge_now <= _melee_hold_edge(ai, float(sim.config.move(press_melee).get("range", 0.0)), false)
				else:
					hold = edge_now <= u.preferred_range * 0.6
			else:
				hold = edge_now >= maxf(retreat_at, u.preferred_range * 0.65) - (ai.HOLD_HYSTERESIS if already_holding else 0.0) and edge_now <= u.preferred_range * 1.1 + (ai.HOLD_HYSTERESIS if already_holding else 0.0) \
					and u.position.distance_to(tpos) <= float(sim.config.move(hold_proj).get("range", 0.0)) * 0.95
		else:
			var hold_melee: String = ai._pick_move(sim, u, "melee")
			if hold_melee != "":
				hold = edge_now <= _melee_hold_edge(ai, float(sim.config.move(hold_melee).get("range", 0.0)), already_holding)
	mem["holding"] = hold
	mem["hold_target"] = String(t["id"])
	if hold and not goal_in_telegraph(ai, sim, u, u.position):
		if style == "ranged" or style == "support":
			if int(sim.tick) < int(mem["step_until"]) and u.position.distance_to(Vector2(mem["step_goal"])) > ARRIVE_RADIUS:
				move_direct(ai, sim, u, t, Vector2(mem["step_goal"]), dt)
				return
			if int(sim.tick) >= int(mem["next_step_tick"]) and attack_wait(ai, sim, u) > 0.8 and (t["barrel"] as Dictionary).is_empty():
				var radial: Vector2 = u.position - tpos
				if radial.length_squared() > 0.01:
					var sign: float = float(mem["strafe_sign"])
					var side_goal: Vector2 = sim.arena.clamp_unit(tpos + radial.rotated(deg_to_rad(HOLD_STEP_DEG) * sign), u.radius, ai.WALL_MARGIN)
					if side_goal.distance_to(u.position) > ARRIVE_RADIUS * 2.0 and not goal_in_telegraph(ai, sim, u, side_goal):
						mem["step_goal"] = side_goal
						mem["step_until"] = int(sim.tick) + maxi(1, int(round(HOLD_STEP_LIMIT * float(sim.tick_rate))))
						mem["next_step_tick"] = int(sim.tick) + maxi(1, int(round(HOLD_STEP_GAP * float(sim.tick_rate))))
						mem["strafe_sign"] = -sign
						move_direct(ai, sim, u, t, side_goal, dt)
						return
		stop(ai, u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		face(u, tpos)
		return
	var goal := goal_pos(ai, sim, u, t)
	# Melee and tank units (or those that can only hit the barrel in melee) close in when melee is ready. Keeps the current
	# bearing and draws no random number.
	var melee_id: String = ai._pick_move(sim, u, "melee")
	if bool(t["attackable"]) and melee_id != "" and ai._cooldown_left(u, melee_id) <= 0.0:
		var wants_melee: bool = style == "melee" or style == "tank"
		if not (t["barrel"] as Dictionary).is_empty() and ai._pick_move(sim, u, "projectile") == "":
			wants_melee = true
		if wants_melee:
			var rel: Vector2 = Vector2(ai._mem(u)["goal_rel"])
			if rel.length_squared() < 0.01:
				rel = u.position - tpos
			var reach: float = float(sim.config.move(melee_id).get("range", 0.0)) * ENGAGE_RATIO + u.radius + float(t["radius"])
			var enemy = t.get("unit")
			var center: Vector2 = pursuit_point(ai, sim, u, enemy) if enemy != null else tpos
			# Approach the predicted contact from our current side, rather than
			# orbiting an outdated side of a moving opponent.
			if enemy != null and center.distance_to(tpos) > 2.0:
				rel = u.position - center
			var engage: Vector2 = sim.arena.clamp_unit(center + rel.normalized() * reach, u.radius)
			if not goal_in_telegraph(ai, sim, u, engage):
				goal = engage
	var to_goal: Vector2 = goal - u.position
	var dist: float = to_goal.length()
	var tid := String(t["id"])
	if dist < ARRIVE_RADIUS:
		stop(ai, u)
		sim.set_unit_state(u, "idle", tid)
		face(u, tpos)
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
	steer(ai, sim, u, to_goal / dist, scale, dist, dt)
	# Face the target while strafing so the pose is readable; otherwise face the movement direction.
	if state == "seeking" and d_now < u.preferred_range * 1.6:
		face(u, tpos)


# Seconds until a damaging move can be used, including the shared action interval.
static func attack_wait(ai, sim, u) -> float:
	var move_wait := INF
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if String(mv.get("kind", "")) in ["melee", "projectile", "volley", "dash"] and float(mv.get("power", 0.0)) > 0.0:
			move_wait = minf(move_wait, ai._cooldown_left(u, mid))
	return maxf(u.action_cooldown, move_wait if move_wait < INF else 0.0)


# Moves to a goal set by role tactics. The goal is recomputed from the target every tick; on arrival, stop and face it.
static func move_direct(ai, sim, u, t: Dictionary, goal: Vector2, dt: float) -> void:
	var tpos: Vector2 = t["pos"]
	var tid := String(t["id"])
	var mem: Dictionary = ai._mem(u)
	var mode: String = ai.roles.mode_of(u)
	var same_goal_context: bool = String(mem["direct_target"]) == tid and String(mem["direct_mode"]) == mode
	if not same_goal_context:
		mem["direct_holding"] = false
	mem["direct_target"] = tid
	mem["direct_mode"] = mode
	var to_goal: Vector2 = goal - u.position
	var dist: float = to_goal.length()
	if dist < ARRIVE_RADIUS + (ai.HOLD_HYSTERESIS if bool(mem["direct_holding"]) else 0.0):
		mem["direct_holding"] = true
		stop(ai, u)
		sim.set_unit_state(u, "idle", tid)
		face(u, tpos)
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
	steer(ai, sim, u, to_goal / dist, clampf(dist / SLOW_RADIUS, MIN_SPEED_SCALE, 1.0), dist, dt)
	if state != "approaching" and d_now < u.preferred_range * 1.6:
		face(u, tpos)


# Turns the heading by at most MAX_TURN_DEG_PER_SEC x dt (a standing start aligns at once) and moves at constant speed.
# Slides around other units by dropping the component towards them; only the map border constrains it.
static func steer(ai, sim, u, desired: Vector2, speed_scale: float, max_step: float, dt: float) -> float:
	var mem: Dictionary = ai._mem(u)
	var heading: Vector2 = mem["heading"]
	if desired.length_squared() < 0.000001:
		stop(ai, u)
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
	var new_pos: Vector2 = _separated_position(ai, sim, u, delta)
	var moved: float = new_pos.distance_to(u.position)
	if moved < step * 0.15 and step > 0.01:
		mem["blocked_time"] = float(mem["blocked_time"]) + dt
	else:
		mem["blocked_time"] = 0.0
	if float(mem["blocked_time"]) >= BLOCKED_SECONDS and int(sim.tick) >= int(mem["detour_until"]):
		var side := Vector2(-desired.y, desired.x)
		var first: Vector2 = _separated_position(ai, sim, u, side * step)
		var second: Vector2 = _separated_position(ai, sim, u, -side * step)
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


static func _separated_position(ai, sim, u, delta: Vector2) -> Vector2:
	for o in sim.all_on_field_units():
		if o.id == u.id:
			continue
		# Within min_d + BODY_SOFT, remove the approaching component in proportion to depth, entirely on contact.
		var min_d: float = u.radius + o.radius + ai.BODY_GAP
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


static func stop(ai, u) -> void:
	var mem: Dictionary = ai._mem(u)
	mem["moving"] = false


static func face(u, point: Vector2) -> void:
	var v: Vector2 = point - u.position
	if v.length_squared() > 0.000001:
		u.facing = v.normalized()
