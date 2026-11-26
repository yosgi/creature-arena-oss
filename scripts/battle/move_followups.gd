extends RefCounted
## Adventure-only effects armed by a resolved buff. Timers use simulation ticks.

static func arm(sim, u, source_id: String) -> void:
	var tuning: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	if tuning.get("source", "") != source_id and tuning.get("guard_source", "") != source_id:
		return
	var state: Dictionary = u.identity_state["move_followup"]
	state["charges"] = int(tuning["charges"])
	state["was_hit"] = false
	state["expires"] = sim.tick + ceili(float(tuning["seconds"]) / sim.tick_delta)
	sim.emit_event("move_followup_armed", {"unit_id": u.id, "side": u.side, "move_id": source_id,
		"followup_move": tuning["move"], "charges": state["charges"], "duration": tuning["seconds"]})


static func _consume(sim, u, move_id: String) -> Dictionary:
	var state: Dictionary = u.identity_state["move_followup"]
	if state.has("pending") or int(state.get("charges", 0)) <= 0 or sim.tick >= int(state.get("expires", 0)):
		return {}
	var tuning: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	if tuning.get("move", "") != move_id:
		return {}
	state["charges"] = int(state["charges"]) - 1
	return tuning


static func queue_hit(sim, u, target, move_id: String, heading: Vector2, finisher: bool = false) -> bool:
	if sim.is_over or not u.is_alive() or not u.is_on_field() or not target.is_targetable() \
			or sim.is_incapacitated(u) or sim.is_held_by_toss(u.id):
		return false
	var style: String = sim.config.section("adventure_followups").get(u.form_id, {}).get("style", "")
	var state: Dictionary = u.identity_state["move_followup"]
	if style in ["pouch_reply", "grip_throw"] or (style == "extra_jab" and not finisher) \
			or (style == "rage_hook" and not state.get("was_hit", false)):
		return false
	var tuning := _consume(sim, u, move_id)
	if tuning.is_empty():
		return false
	var delay := float(tuning["delay"])
	var strike := String(tuning.get("strike", move_id))
	_queue(sim, u, target.id, strike, heading, delay)
	sim._begin_recovery(u, delay + 0.10)
	if tuning["style"] == "pounce" and sim.identity.can_self_move(sim, u):
		var gap: float = u.position.distance_to(target.position) - u.radius - target.radius
		sim.identity.push(sim, u, u, heading, clampf(gap - 2.0, 0.0, 16.0), delay, "self_dash")
	return true


static func on_damaged(sim, u) -> void:
	if sim.config.section("adventure_followups").get(u.form_id, {}).get("style") == "rage_hook":
		u.identity_state["move_followup"]["was_hit"] = true


static func on_block(sim, u, attacker) -> void:
	if sim.config.section("adventure_followups").get(u.form_id, {}).get("style") != "pouch_reply" \
			or not attacker.is_targetable() or sim.training_actions_disabled(u) or sim.is_incapacitated(u):
		return
	var reach: float = u.radius + attacker.radius + 52.0
	if u.position.distance_squared_to(attacker.position) > reach * reach:
		return
	var attack := "canon_headbutt@kangaskhan"
	var tuning := _consume(sim, u, attack)
	if tuning.is_empty():
		return
	var direction: Vector2 = u.position.direction_to(attacker.position)
	var delay := float(tuning["delay"])
	_queue(sim, u, attacker.id, attack, direction, delay)
	sim._begin_recovery(u, delay + 0.12)


static func throw_enemy(sim, u, target, move_id: String, heading: Vector2) -> bool:
	if not target.is_targetable() or target.state == "channeling" or sim.is_incapacitated(u):
		return false
	var state: Dictionary = u.identity_state["move_followup"]
	if state.has("pending") or not sim.apply_status(target, "stun", 0.33, u.id, move_id):
		return false
	var tuning := _consume(sim, u, move_id)
	var delay := 0.21
	_queue(sim, u, target.id, move_id, heading, delay)
	var pending: Dictionary = state["pending"]
	pending["target_form"] = target.form_id
	pending["throw"] = true
	pending["strong"] = not tuning.is_empty()
	sim._begin_recovery(u, delay + 0.19)
	sim.emit_event("move_followup_strike", {"unit_id": u.id, "side": u.side, "move_id": move_id,
		"style": "throw_grip", "origin": u.position, "direction": heading, "position": target.position, "hit": true})
	return true


static func fire(sim, u, move_id: String, move: Dictionary, profile: Dictionary, aim: Vector2, target) -> bool:
	var tuning := _consume(sim, u, move_id)
	if tuning.is_empty():
		return false
	var heading: Vector2 = u.position.direction_to(aim)
	if heading.is_zero_approx():
		heading = u.facing
	if tuning["style"] == "water_flank":
		var lead_shot: Dictionary = sim.scatter_profile({"kind": "wave", "shape": "ring", "weight": 2, "speed": 320.0})
		sim._launch_projectile(u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id,
			move_id, move, 0.0, 1.0, 12.0, "", lead_shot)
		var central: Dictionary = sim.projectiles.back()
		_queue(sim, u, u.target_id, move_id, Vector2(central["velocity"]).normalized(), float(tuning["delay"]))
		u.identity_state["move_followup"]["pending"]["scatter_id"] = lead_shot["scatter_id"]
		return true
	# All five flames telegraph around the caster. The second group waits on the flanks.
	var angles := [-15.0, 15.0, -98.0, 98.0, 180.0]
	var shot: Dictionary = sim.scatter_profile(profile)
	for i in angles.size():
		var ray := heading.rotated(deg_to_rad(angles[i]))
		var spawn: Vector2 = sim.arena.clamp_to_bounds(u.position + ray * float(profile["offset_radius"]), 1.0)
		var steer := spawn.direction_to(aim)
		var launch := ray.lerp(steer, 0.74).normalized() if i != 4 else steer.rotated(deg_to_rad(52.0))
		shot["hold_seconds"] = 0.14 if i < 2 else float(tuning["delay"])
		sim._launch_projectile(u, spawn + launch * 100.0, Vector2.ZERO, u.target_id,
			move_id, move, 0.0, float(profile["scale"]), 6.0, "", shot, spawn)
	return true


static func _queue(sim, u, target_id: String, move_id: String, heading: Vector2, delay: float) -> void:
	u.identity_state["move_followup"]["pending"] = {"tick": sim.tick + ceili(delay / sim.tick_delta),
		"move_id": move_id, "target_id": target_id, "angle": heading.angle()}


static func tick(sim, u) -> void:
	var state: Dictionary = u.identity_state["move_followup"]
	var pending: Dictionary = state.get("pending", {})
	if pending.is_empty():
		return
	var tuning: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	if sim.is_over or not u.is_targetable() or sim.is_incapacitated(u) or sim.is_held_by_toss(u.id) \
			or sim.training_actions_disabled(u) or (tuning.get("style") != "water_flank" and u.state != "recovering"):
		state.erase("pending")
		return
	if sim.tick < int(pending["tick"]):
		return
	state.erase("pending")
	var move_id := String(pending["move_id"])
	var target_id := String(pending["target_id"])
	var direction := Vector2.from_angle(float(pending["angle"]))
	var move: Dictionary = sim.config.move(move_id)
	if pending.get("throw", false):
		var grabbed = sim.units.get(target_id)
		if grabbed == null or not grabbed.is_targetable() or grabbed.form_id != pending["target_form"] \
				or u.position.distance_squared_to(grabbed.position) > pow(u.radius + grabbed.radius + 75.0, 2.0):
			return
		var side := direction.orthogonal()
		var point: Vector2 = grabbed.position
		var shove := 62.0 if pending["strong"] else 40.0
		var clockwise: Vector2 = sim.arena.clamp_unit(point + side * shove, grabbed.radius)
		var counterclockwise: Vector2 = sim.arena.clamp_unit(point - side * shove, grabbed.radius)
		if clockwise.distance_squared_to(point) < counterclockwise.distance_squared_to(point):
			side = -side
		var dealt: int = sim.apply_hit(u, grabbed, move_id, true, -1, 1.03 if pending["strong"] else 0.65, false, "", side, false, "short_throw")
		if dealt > 0:
			if grabbed.is_alive():
				sim.identity.push(sim, grabbed, u, side, shove, 0.16, "short_throw")
			sim.emit_event("move_followup_strike", {"unit_id": u.id, "side": u.side, "move_id": move_id,
				"style": "throw_finish", "origin": point, "direction": side,
				"position": sim.arena.clamp_unit(point + side * shove, grabbed.radius), "hit": true})
		sim._process_faints()
		return
	var style := String(tuning["style"])
	var scale := float(tuning["scale"])
	if style == "water_flank":
		var flank := {"kind": "dart", "shape": "droplet", "speed": 350.0, "followup_style": style, "scatter_id": pending.get("scatter_id", "")}
		var aim: Vector2 = u.position + direction * 130.0
		for angle in [-16.0, 16.0]:
			sim._launch_projectile(u, aim, Vector2.ZERO, target_id, move_id, move,
				deg_to_rad(angle), scale, 5.0, "", flank)
		return
	var target = sim.units.get(target_id)
	var reaches := false
	if target != null and target.is_targetable():
		if style in ["pounce", "horn_shove"]:
			var offset: Vector2 = target.position - u.position
			reaches = offset.length() <= u.radius + target.radius + 32.0 and direction.dot(offset.normalized()) > 0.6
		else:
			reaches = sim.melee_reaches(u, target, move_id, move, direction)
	var point: Vector2 = target.position if reaches else u.position + direction * (u.radius + 32.0)
	var origin: Vector2 = u.position
	if style == "flank_sting":
		origin = sim.arena.clamp_to_bounds(origin + direction.orthogonal() * 24.0, 0.0)
		direction = origin.direction_to(point)
	elif style == "pouch_reply":
		origin += direction * 10.0
	var amount: int = sim.apply_hit(u, target, move_id, true, -1, scale, false, "", direction, false, style) if reaches else 0
	sim.emit_event("move_followup_strike", {"unit_id": u.id, "side": u.side, "move_id": move_id,
		"style": style, "origin": origin, "direction": direction, "position": point, "hit": amount > 0})
	var push: float = {"bite": 28.0, "claw": 17.0, "horn_shove": 37.0}.get(style, 0.0)
	if amount > 0 and push > 0.0 and target.is_alive():
		sim.identity.push(sim, target, u, direction, push, 0.14, "push")
	sim._process_faints()
