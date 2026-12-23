extends RefCounted

# Dash moves: start, the step of every tick, contact, trails and the follow-up attack.
const UnitTargeting := preload("res://scripts/battle/unit_targeting.gd")
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")

const TIME_EPSILON := 0.000001

# A dash that times out still hits within melee range x this. Same value as battle_sim.MELEE_REACH_TOLERANCE.
const DASH_REACH_TOLERANCE := 1.5


static func bend_dash(ai, sim, runner, source, move_id: String, degrees: float) -> bool:
	var dash: Dictionary = ai._mem(runner)["dash"]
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


# Dash: after the windup, rushes the target at dash_speed and resolves one melee hit on contact or timeout.
static func start_dash(ai, sim, u, mv: Dictionary) -> void:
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
	ai._mem(u)["dash"] = {"move_id": u.current_move_id, "time_left": float(mv.get("range", 0.0)) / spd + 0.25, "speed": spd,
		"distance_left": maxf(0.0, float(profile.get("distance", mv.get("dash_distance", INF))))}
	if profile.has("trail"):
		ai._mem(u)["dash"]["trail_origin"] = u.position
	if bool(mv.get("arm_followup_on_dash", false)):
		sim.arm_move_followup(u, u.current_move_id)
	var heading: Vector2 = u.position.direction_to(t.position)
	sim.emit_event("dash_started", {"unit_id": u.id, "side": u.side, "move_id": u.current_move_id,
		"position": u.position, "direction": heading})
	sim.identity.on_cast(sim, u, u.current_move_id)


static func dash_step(ai, sim, u, dt: float) -> void:
	if u.has_status("rooted"):
		_end_dash(ai, u)
		sim.set_unit_state(u, "idle", u.target_id)
		return
	var mem: Dictionary = ai._mem(u)
	var dash: Dictionary = mem["dash"]
	var move_id := String(dash["move_id"])
	var mv: Dictionary = sim.config.move(move_id)
	var t = sim.units.get(u.target_id)
	dash["time_left"] = float(dash["time_left"]) - dt
	if t == null or not t.is_targetable():
		_end_dash(ai, u)
		sim.identity.on_dash_end(sim, u, t, move_id, false)
		return
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
	var recovery := float(profile.get("recovery", mv.get("dash_miss_recovery", 0.0)))
	if recovery > 0.0 or dash.has("bent"):
		_committed_dash_step(ai, sim, u, t, dash, dt, maxf(recovery, 0.22), profile)
		return
	var to_t: Vector2 = t.position - u.position
	var edge: float = to_t.length() - u.radius - t.radius
	var step: float = float(dash["speed"]) * dt
	step = minf(step, float(dash["distance_left"]))
	if edge > ai.DASH_HIT_EDGE:
		var adv := minf(step, edge - ai.DASH_HIT_EDGE * 0.5)
		var before: Vector2 = u.position
		u.position = sim.arena.clamp_unit(u.position + to_t.normalized() * adv, u.radius)
		dash["distance_left"] = maxf(0.0, float(dash["distance_left"]) - before.distance_to(u.position))
		u.facing = to_t.normalized()
		edge = u.position.distance_to(t.position) - u.radius - t.radius
	if edge <= ai.DASH_HIT_EDGE or float(dash["time_left"]) <= TIME_EPSILON or float(dash["distance_left"]) <= TIME_EPSILON:
		# Timed out without contact: hit if within the melee tolerance, otherwise miss.
		var reach: float = float(sim.config.move(ai._pick_move(sim, u, "melee")).get("range", 0.0)) * DASH_REACH_TOLERANCE
		var dealt := 0
		if not mv.is_empty() and (edge <= ai.DASH_HIT_EDGE or (not bool(mv.get("dash_contact_only", false)) and edge <= reach)):
			dealt = sim.apply_hit(u, t, move_id)
		_end_dash(ai, u)
		sim.identity.on_dash_end(sim, u, t, move_id, dealt > 0)
		_finish_dash(ai, sim, u, t.id)


# The heading is fixed at windup. Check the swept segment so even a fast
# dash can contact a target between two simulation ticks.
static func _committed_dash_step(ai, sim, u, target, dash: Dictionary, dt: float, recovery: float, profile: Dictionary) -> void:
	var move_id := String(dash["move_id"])
	var start: Vector2 = u.position
	var heading: Vector2 = u.facing
	var distance := minf(float(dash["distance_left"]), float(dash["speed"]) * dt)
	var end: Vector2 = sim.arena.clamp_unit(start + heading * distance, u.radius)
	var contact: float = u.radius + target.radius + ai.DASH_HIT_EDGE * 0.5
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
		_end_dash(ai, u)
		sim.identity.on_dash_end(sim, u, target, move_id, dealt > 0)
		if dealt > 0 and not profile.is_empty():
			_profiled_dash_hit(sim, u, target, heading, profile, move_id)
		if dealt <= 0 or not sim.queue_move_followup_hit(u, target, move_id, heading):
			_finish_dash(ai, sim, u, target.id)
		return
	u.position = end
	dash["distance_left"] = maxf(0.0, float(dash["distance_left"]) - start.distance_to(end))
	if float(dash["time_left"]) > TIME_EPSILON and float(dash["distance_left"]) > TIME_EPSILON and start != end:
		return
	_queue_dash_trail(sim, u, dash, profile)
	_end_dash(ai, u)
	u.action_time_left = recovery
	sim.set_unit_state(u, "recovering", u.target_id)
	sim.emit_event("dash_missed", {"unit_id": u.id, "side": u.side, "target_id": target.id,
		"move_id": move_id, "position": u.position, "direction": heading, "recovery": recovery})
	_report_flame_landing(sim, u, move_id, heading, false)
	sim.identity.on_dash_end(sim, u, target, move_id, false)


static func _report_flame_landing(sim, u, move_id: String, heading: Vector2, hit: bool) -> void:
	if move_id == "adventure_flame_pounce":
		sim.emit_event("flame_pounce_landed", {"unit_id": u.id, "side": u.side, "move_id": move_id,
			"position": u.position, "direction": heading, "hit": hit})


static func _queue_dash_trail(sim, u, dash: Dictionary, profile: Dictionary) -> void:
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


static func _profiled_dash_hit(sim, u, target, heading: Vector2, profile: Dictionary, move_id: String) -> void:
	if profile.has("push"):
		var bonus := ReactionObjects.spend_reprisal(sim, u, target, move_id)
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


static func _end_dash(ai, u) -> void:
	ai._mem(u)["dash"] = {}
	u.current_move_id = ""
	u.action_time_left = 0.0


static func _finish_dash(ai, sim, u, target_id: String) -> void:
	if u.state == "attacking":
		sim.set_unit_state(u, "idle", target_id)
	ai._mem(u)["dash_followup"] = target_id


# A completed rush grants one attack against its target before normal repositioning.
static func try_dash_followup(ai, sim, u, mem: Dictionary) -> bool:
	var target_id := String(mem.get("dash_followup", ""))
	if target_id == "":
		return false
	mem.erase("dash_followup")
	if sim.is_over or sim.training_actions_disabled(u) or bool(sim.identity.temp_flags(u).get("no_attack", false)):
		return false
	var target: Dictionary = UnitTargeting.target_info(sim, target_id)
	if bool(target.get("attackable", false)) and not sim.is_protected(target["unit"]):
		var move_id: String = ai._attack_choice(sim, u, target, INF, false, true)
		if move_id != "":
			# The regular windup sets the next cooldown as soon as it starts.
			ai._start_attack(sim, u, target, move_id, false, "dash_followup")
			return true
	# A target can move out of reach during an authored follow-through.
	for move_id in u.move_ids:
		if is_dash_followup_move(move_id, sim.config.move(move_id)):
			u.move_cooldowns[move_id] = 0.0
			u.action_cooldown = 0.0
			break
	return false


static func is_dash_followup_move(move_id: String, move: Dictionary) -> bool:
	return not move_id.begins_with("adventure_") and String(move.get("kind", "")) in ["melee", "projectile", "volley"] and float(move.get("power", 0.0)) > 0.0
