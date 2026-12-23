extends RefCounted
## Form-specific basic attack geometry. All positions and timers are in simulation space.

const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")
const CONTACT := ["thrust", "cleave", "spin", "combo"]
const SHOTS := ["dart", "burst", "stagger", "fan", "wave", "homing", "curve", "return", "ricochet", "fork"]
const BEAM_CLASH_WINDOW := 0.20
const BEAM_CLASH_HOLD := 0.42
const BEAM_CLASH_EXTRA_SECONDS := 2.0


static func locks_facing(profile: Dictionary) -> bool:
	return String(profile.get("kind", "")) in CONTACT + ["beam", "dash", "tail_wave", "ribbon"]


static func reach(profile: Dictionary, move: Dictionary) -> float:
	return float(profile.get("reach", move.get("range", 0.0)))


static func area(origin: Vector2, facing: Vector2, user_radius: float, move: Dictionary, profile: Dictionary, beat: int = 0) -> Dictionary:
	var length := reach(profile, move) + user_radius
	var half := deg_to_rad(float(profile.get("arc", 360.0)) * 0.5)
	if profile.has("rect_width"):
		var start := origin + facing * user_radius * 0.35
		return {"shape": "rect", "origin": start, "direction": facing, "center": start,
			"length": float(profile["rect_depth"]), "width": float(profile["rect_width"])}
	var shape := "line" if profile.has("width") else ("circle" if half >= PI else "cone")
	if beat > 0 and profile.has("swing"):
		facing = facing.rotated(deg_to_rad(float(profile["swing"])) * (1.0 if beat % 2 == 1 else -1.0))
	return {"shape": shape, "origin": origin, "direction": facing, "center": origin,
		"radius": length, "length": length, "width": float(profile.get("width", 0.0)), "half_angle": half}


static func cone_depth(tele: Dictionary, point: Vector2, radius: float) -> float:
	var offset: Vector2 = point - Vector2(tele["origin"])
	var delta := absf(Vector2(tele["direction"]).angle_to(offset))
	var half := float(tele["half_angle"])
	var length := float(tele["length"])
	var distance := offset.length()
	if delta <= half:
		return length + radius - distance
	var edge := Vector2(tele["direction"]).rotated(half if Vector2(tele["direction"]).cross(offset) >= 0.0 else -half)
	var closest := edge * clampf(offset.dot(edge), 0.0, length)
	return radius - offset.distance_to(closest)


static func resolve(sim, u, move_id: String, move: Dictionary, profile: Dictionary) -> bool:
	var kind := String(profile.get("kind", ""))
	if kind == "ward":
		_ward(sim, u, move_id, move, profile)
		return false # The original heal or status effect still resolves.
	if kind in UltimatePatterns.REGULAR_EFFECTS:
		UltimatePatterns.start_regular_effect(sim, u, move_id, profile)
		return true
	if kind == "ribbon":
		var lane := beam_lane(sim, u, u.facing, move, profile)
		lane["width"] = float(profile["width"])
		sim.queue_attack_pattern(u, move_id, lane, profile, float(profile["delay"]))
		sim._begin_recovery(u, float(profile["delay"]) + float(profile["interval"]) + 0.08)
		return true
	if kind in CONTACT or kind == "beam":
		if kind == "beam":
			var lane := beam_lane(sim, u, u.facing, move, profile)
			sim.queue_attack_pattern(u, move_id, lane, profile, float(profile["delay"]))
			sim._begin_recovery(u, float(profile["delay"]) + 0.06)
		else:
			_contact(sim, u, move_id, move, profile, area(u.position, u.facing, u.radius, move, profile))
		return true
	var target = sim.units.get(u.target_id)
	var barrel: Dictionary = sim.find_barrel(u.target_id)
	if kind in ["bomb", "fox_fire"] or kind in SHOTS:
		if (target == null or not target.is_targetable()) and String(barrel.get("state", "")) != "landed":
			return true
		var aim: Vector2 = target.position if target != null else barrel["position"]
		if kind == "bomb":
			var point: Vector2 = u.position if profile.get("field_follows_caster", false) else sim.arena.clamp_to_bounds(aim, 0.0)
			if profile.has("rain_band_width"):
				_queue_rain_bands(sim, u, move_id, profile, point)
				return true
			var shape := {"shape": "circle", "center": point, "origin": u.position, "radius": float(profile["radius"])}
			if profile.has("field"):
				shape["field"] = profile["field"]
			if profile.has("spore_duration"):
				shape["direction"] = Vector2(u.position).direction_to(point)
			if profile.has("lob_spacing"):
				var space := float(profile["lob_spacing"])
				var aim_axis := Vector2(u.position).direction_to(point)
				shape["direction"] = aim_axis if not aim_axis.is_zero_approx() else u.facing
				shape["lob_spacing"] = space
				shape["lob_bounds"] = sim.arena.size
			sim.queue_attack_pattern(u, move_id, shape, profile, float(profile["delay"]))
		else:
			_fire(sim, u, move_id, move, profile, aim, target)
		return true
	return false


static func _queue_rain_bands(sim, u, move_id: String, profile: Dictionary, point: Vector2) -> void:
	var axis := Vector2(u.position).direction_to(point)
	if axis.is_zero_approx():
		axis = u.facing
	var length := float(profile["rain_band_length"])
	for beat in 3:
		var center := point + axis.orthogonal() * (float(beat - 1) * float(profile["rain_band_spacing"]))
		var band := {"shape": "rect", "origin": center - axis * length * 0.5, "direction": axis,
			"center": center, "length": length, "width": float(profile["rain_band_width"]), "beat": beat}
		sim.queue_attack_pattern(u, move_id, band, profile, float(profile["delay"]) + beat * float(profile["interval"]))


static func _ward(sim, u, move_id: String, move: Dictionary, profile: Dictionary) -> void:
	var ally = sim.units.get(u.target_id)
	var target_kind := String(move.get("target", move.get("status_target", "self")))
	if target_kind == "active_ally":
		ally = sim.get_active_unit(u.side)
	elif target_kind == "area_ally":
		ally = u
		for candidate in sim.allied_on_field_units(u.side):
			if candidate.is_targetable() and candidate.hp_ratio() < ally.hp_ratio() and u.position.distance_to(candidate.position) <= reach(profile, move):
				ally = candidate
	if ally == null or not ally.is_on_field() or not ally.is_alive() or not sim.same_team(u.side, ally.side):
		ally = u
	var duration := float(profile["duration"])
	var reduction: float = float(profile["reduction"]) * (sim.partner_mult("support_mult") if u.is_partner else 1.0)
	# A short cast should never replace a stronger shield.
	if ally.has_shield() and ally.shield_reduction > reduction:
		return
	if ally != u and ally.position.distance_to(u.position) > reach(profile, move) + ally.radius + u.radius:
		return
	sim.apply_shield(ally, maxf(duration, ally.shield_time_left), reduction, move_id)
	if profile.has("reprisal_window"):
		ReactionObjects.place_reaction(sim, u, move_id, ReactionObjects.REPRISAL, duration, u.position, u.radius)


static func _fire(sim, u, move_id: String, move: Dictionary, profile: Dictionary, aim: Vector2, target) -> void:
	var kind := String(profile["kind"])
	var count := int(profile.get("count", 1))
	if sim.fire_move_followup(u, move_id, move, profile, aim, target):
		return
	if kind == "fox_fire":
		profile = sim.scatter_profile(profile)
		var center: Vector2 = u.position
		for i in count:
			var ray := Vector2.from_angle(u.facing.angle() + TAU * float(i) / float(count))
			var spawn: Vector2 = sim.arena.clamp_to_bounds(center + ray * float(profile["offset_radius"]), 1.0)
			var heading := ray.lerp(spawn.direction_to(aim), 0.42).normalized()
			sim._launch_projectile(u, spawn + heading * 100.0, Vector2.ZERO, u.target_id, move_id, move, 0.0,
				float(profile["scale"]), 6.0, "", profile, spawn)
		return
	sim._observe_sketch_projectile(u, target, move_id, move)
	if kind in ["burst", "stagger"]:
		sim._start_bubble_burst(u, aim, target, move_id, move, profile)
		return
	var aim_spread := float(profile.get("spread", 0.0))
	if target != null and profile.has("mark_status") and target.has_status(String(profile["mark_status"])):
		count = int(profile["marked_count"])
		aim_spread = float(profile.get("marked_spread", aim_spread))
	var spread := deg_to_rad(aim_spread)
	var offset := deg_to_rad(float(profile.get("offset", 0.0)))
	var velocity: Vector2 = target.velocity if target != null else Vector2.ZERO
	if kind == "ricochet" and bool(profile.get("bank_shot", false)) and target != null:
		var reflected_aim := _bank_aim(sim, u, target, profile, move)
		if reflected_aim != aim:
			aim = reflected_aim
			velocity = Vector2.ZERO
	if (kind == "fan" and count > 1) or kind == "fork" or profile.get("wall_split", false):
		profile = sim.scatter_profile(profile)
	if profile.has("parallel_spacing"):
		var speed := float(profile["speed"])
		var flight: float = u.position.distance_to(aim) / speed
		var lead: float = clampf(sim.config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
		var axis: Vector2 = Vector2(u.position).direction_to(aim + velocity * flight * lead)
		if axis.is_zero_approx():
			axis = u.facing
		for shot in count:
			var offset_pixels := (float(shot) - (float(count) - 1.0) * 0.5) * float(profile["parallel_spacing"])
			var start: Vector2 = sim.arena.clamp_to_bounds(u.position + axis * u.radius + axis.orthogonal() * offset_pixels, 1.0)
			sim._launch_projectile(u, start + axis * reach(profile, move), Vector2.ZERO, u.target_id, move_id, move,
				0.0, float(profile["scale"]), float(profile["hit_radius"]), "", profile, start)
		return
	for shot in count:
		var angle := offset
		if count > 1:
			angle += spread * (float(shot) / float(count - 1) - 0.5)
		var shot_profile := profile
		if move_id == "johto_misdreavus_hex":
			var shape := "hex_core"
			if count == 4:
				if shot == 0:
					shape = "hex_flank_l"
				elif shot == count - 1:
					shape = "hex_flank_r"
			shot_profile = profile.merged({"shape": shape}, true)
		if move_id == "adventure_rolling_boulder":
			shot_profile = profile.merged({"shape": "rolling_rock_core" if shot * 2 == count - 1 else "rolling_rock_side"}, true)
		if profile.get("shape") == "wish_star" and shot * 2 == count - 1:
			shot_profile = profile.merged({"shape": "wish_star_core"}, true)
		sim._launch_projectile(u, aim, velocity, u.target_id, move_id, move, angle,
			float(profile.get("scale", 1.0)), float(profile.get("hit_radius", 0.0)), "", shot_profile)
	if profile.get("time_echo", false) and MoveFields.in_own_time_room(sim, u):
		var shot: Dictionary = sim.projectiles.back()
		var lane := beam_lane(sim, u, Vector2(shot["velocity"]).normalized(), move, profile)
		lane["origin"] = shot["position"]
		lane["shape"] = "line"
		lane["width"] = 14.0
		sim.queue_attack_pattern(u, move_id, lane, profile, 0.54)


static func _bank_aim(sim, u, target, profile: Dictionary, move: Dictionary) -> Vector2:
	var start: Vector2 = u.position
	var point: Vector2 = target.position
	var size: Vector2 = sim.arena.size
	var mirrored := [Vector2(-point.x, point.y), Vector2(2.0 * size.x - point.x, point.y),
		Vector2(point.x, -point.y), Vector2(point.x, 2.0 * size.y - point.y)]
	var best := point
	var limit: float = reach(profile, move) * sim.config.get_float("projectiles", "max_travel_factor", 1.0)
	for candidate in mirrored:
		var path: float = start.distance_to(candidate)
		if path > limit:
			continue
		var crossing: float = sim._segment_exit_bounds_t(start, candidate)
		if crossing < 0.0:
			continue
		var wall: Vector2 = start.lerp(candidate, crossing)
		var nearest := Geometry2D.get_closest_point_to_segment(point, start, wall)
		if point.distance_to(nearest) <= target.radius + float(profile["hit_radius"]) + 2.0:
			continue
		best = candidate
		limit = path
	return best


static func _contact(sim, u, move_id: String, move: Dictionary, profile: Dictionary, shape: Dictionary) -> void:
	var kind := String(profile["kind"])
	if kind == "combo":
		shape["beat"] = 0
	var hits := strike(sim, u, move_id, profile, shape)
	if not u.is_on_field() or not u.is_alive() or sim.is_over:
		return
	if kind == "combo":
		var count := int(profile["count"])
		var interval := float(profile["interval"])
		for beat in range(1, count):
			var follow := area(u.position, u.facing, u.radius, move, profile, beat)
			follow["beat"] = beat
			follow["finisher"] = beat == count - 1
			sim.queue_attack_pattern(u, move_id, follow, profile, interval * beat)
		sim._begin_recovery(u, maxf(float(profile.get("recovery", 0.0)), interval * (count - 1) + 0.08))
	elif hits == 0 and profile.has("recovery"):
		sim._begin_recovery(u, float(profile["recovery"]))
		sim.report_melee_miss(u, move_id)


static func strike(sim, u, move_id: String, profile: Dictionary, shape: Dictionary, partner_hit: int = -1) -> int:
	var kind := String(profile["kind"])
	var scale := float(profile.get("finisher_scale", profile.get("scale", 1.0))) if bool(shape.get("finisher", false)) else float(profile.get("scale", 1.0))
	if profile.get("time_echo", false):
		var origin: Vector2 = shape["origin"]
		var aim: Vector2 = origin + Vector2(shape["direction"]) * float(shape["length"])
		var echo := profile.duplicate()
		echo["followup_style"] = "time_echo"
		sim._launch_projectile(u, aim, Vector2.ZERO, "", move_id, sim.config.move(move_id), 0.0, 0.47, 0.0, "", echo, origin)
		sim.emit_event("attack_pattern_resolved", shape)
		return 0
	var cut := int(profile.get("clear", 0))
	if profile.has("reflect_window"):
		ReactionObjects.start_reflect_stance(sim, u, move_id, profile, shape["direction"])
		cut = 0
	if kind == "ribbon" and shape.get("finisher", false) and profile.has("return_deflect_deg"):
		_bend_ribbon_light_shot(sim, u, move_id, profile, shape)
	if profile.get("pressure_bend", false):
		_bend_pressure_shots(sim, u, move_id, shape)
	var hit_count := 0
	if kind in CONTACT:
		hit_count += ReactionObjects.cut_tethers(sim, u, shape)
		hit_count += ReactionObjects.strike_reaction_objects(sim, u, shape, shape["direction"])
	if profile.has("spore_duration"):
		if not shape.get("spore_pop", false):
			ReactionObjects.plant_spore_patch(sim, u, move_id, shape["center"], shape["direction"], profile)
			return hit_count
		scale *= float(profile["spore_scale"])
	if cut > 0:
		var clearable: Array = []
		for p in sim.projectiles:
			if not p["ended"] and int(p.get("weight", 1)) == 1 and String(p.get("signature_cast_id", "")) == "" \
					and not sim.same_team(u.side, String(p["side"])) and sim.telegraph_depth(shape, p["position"], 2.0) > 0.0:
				clearable.append(p)
		var origin: Vector2 = shape["origin"]
		clearable.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return origin.distance_squared_to(a["position"]) < origin.distance_squared_to(b["position"]))
		var reflect := float(profile.get("reflect", 0.0))
		var deflected := false
		var reflected_source := ""
		var cut_count := 0
		var cut_points := PackedVector2Array()
		var cut_at := Vector2.ZERO
		var cut_source := ""
		for i in mini(cut, clearable.size()):
			var p: Dictionary = clearable[i]
			if reflect > 0.0 and sim.can_reflect_projectile(p):
				if not deflected:
					reflected_source = String(p["owner_id"])
				sim._deflect_projectile(p, u, move_id, reflect)
				deflected = true
			else:
				if cut_count == 0:
					cut_at = p["position"]
					cut_source = String(p["owner_id"])
				cut_count += 1
				cut_points.append(p["position"])
				sim._end_projectile(p, p["position"], "cut", "")
			hit_count += 1
		if cut_count > 0:
			sim.emit_event("projectile_cut", {"unit_id": u.id, "side": u.side, "move_id": move_id,
				"position": cut_at, "direction": shape.get("direction", u.facing), "count": cut_count, "cut_points": cut_points})
		if cut_count > 0 or deflected:
			sim.note_projectile_cut(u, move_id, reflected_source if deflected else cut_source)
	var event := shape.duplicate()
	event.merge({"pattern": kind, "move_id": move_id, "unit_id": u.id, "side": u.side})
	if profile.has("field"):
		event["field"] = profile["field"]
	sim.emit_event("attack_pattern_resolved", event)
	if shape.has("lob_spacing"):
		return _strike_lob(sim, u, move_id, profile, shape, partner_hit)
	if bool(profile.get("trap_only", false)):
		var follow_id := ""
		var field_kind := str(profile["field"])
		if profile.get("field_follows_caster", false):
			if not u.is_on_field() or not u.is_alive() or u.form_id != shape["form"]:
				return 0
			follow_id = u.id
		elif field_kind == "fire_vortex":
			var closest := INF
			for target in sim.targetable_enemies(u.side):
				if sim.is_protected(target) or sim.telegraph_depth(shape, target.position, target.radius) <= 0.0:
					continue
				var distance := Vector2(shape["center"]).distance_squared_to(target.position)
				if distance < closest:
					closest = distance
					follow_id = target.id
		MoveFields.add_field(sim, field_kind, u, shape["center"], float(shape["radius"]), float(profile["field_duration"]), move_id, follow_id)
		return 0
	for target in sim.enemy_on_field_units(u.side):
		if not target.is_targetable() or sim.telegraph_depth(shape, target.position, target.radius) <= 0.0:
			continue
		var short_throw := bool(profile.get("throw", false))
		var tether_seconds := float(profile.get("tether_seconds", 0.0))
		var tag := "short_throw" if short_throw else ""
		var contact_scale := 0.52 if short_throw else (ReactionObjects.TETHER_HIT_SCALE if tether_seconds > 0.0 else 1.0)
		if sim.apply_hit(u, target, move_id, true, partner_hit, scale * contact_scale, true, "",
				shape.get("direction", u.facing), false, tag) > 0:
			hit_count += 1
			var push := float(profile.get("push", 0.0))
			var chained := false
			if short_throw:
				chained = sim.queue_short_throw(u, target, move_id, shape.get("direction", u.facing))
			elif kind == "ribbon":
				if shape.get("finisher", false):
					var pull: Vector2 = target.position.direction_to(shape["origin"])
					var distance: float = minf(29.0, target.position.distance_to(shape["origin"]) - u.radius - target.radius)
					sim.identity.push(sim, target, u, pull, distance, 0.22, "water_pull")
				else:
					sim.apply_status(target, "slow", 0.53, u.id, move_id)
			else:
				chained = sim.queue_move_followup_hit(u, target, move_id, shape.get("direction", u.facing), bool(shape.get("finisher", false)))
			if not target.is_alive() or chained:
				continue
			var pull := float(profile.get("pull", 0.0))
			if tether_seconds > 0.0:
				ReactionObjects.start_tether(sim, u, target, move_id, tether_seconds)
			elif pull > 0.0:
				var bend := float(profile.get("bend_dash_deg", 0.0))
				if bend <= 0.0 or not sim.bend_active_dash(target, u, move_id, bend):
					var offset: Vector2 = u.position - target.position
					var gap: float = offset.length() - u.radius - target.radius
					var seconds := float(profile.get("pull_seconds", 0.19))
					sim.identity.push(sim, target, u, offset.normalized(), minf(gap, pull), seconds, "pull")
			elif push > 0.0:
				var direction: Vector2 = (target.position - Vector2(shape.get("center", u.position))).normalized()
				sim.identity.push(sim, target, u, direction, push, 0.14, "push")
	if hit_count > 0 and profile.has("retreat_on_hit") and sim.identity.can_self_move(sim, u) and not sim.identity.is_displaced(u):
		sim.identity.push(sim, u, u, -Vector2(shape["direction"]), float(profile["retreat_on_hit"]), 0.16, "self_dash")
	for barrel in sim.barrels.duplicate():
		if barrel["state"] == "landed" and int(barrel["hp"]) > 0 and sim.telegraph_depth(shape, barrel["position"], sim.barrel_radius()) > 0.0:
			hit_count += 1
			sim.damage_barrel(barrel, maxi(1, roundi(float(sim.barrel_damage(u, move_id, partner_hit)) * scale)), u)
	if kind == "bomb" and profile.has("field"):
		MoveFields.add_field(sim, String(profile["field"]), u, shape["center"], float(shape["radius"]), float(profile["field_duration"]), move_id)
		if profile.has("ridge_seconds"):
			var front: Vector2 = Vector2(shape["center"]).lerp(u.position, 0.26)
			var field: Dictionary = sim.field_zones.back()
			field["ridge_point"] = front
			field["ridge_seconds"] = profile["ridge_seconds"]
	if kind == "ribbon" and not shape.get("finisher", false):
		var retrace := shape.duplicate()
		retrace.erase("id")
		retrace.erase("time_left")
		retrace.erase("windup")
		retrace["finisher"] = true
		sim.queue_attack_pattern(u, move_id, retrace, profile, float(profile["interval"]))
	sim._process_faints()
	return hit_count


static func rock_lob_points(shape: Dictionary) -> PackedVector2Array:
	var center: Vector2 = shape["center"]
	var axis: Vector2 = shape["direction"]
	var spread := axis.orthogonal() * float(shape["lob_spacing"])
	var front := axis * 11.0
	var inset := Vector2.ONE * 13.0
	var limit: Vector2 = shape["lob_bounds"] - inset
	return PackedVector2Array([center, (center + front - spread).clamp(inset, limit),
		(center + front + spread).clamp(inset, limit)])


static func _strike_lob(sim, actor, move_id: String, profile: Dictionary, shape: Dictionary, partner_hit: int) -> int:
	var points := rock_lob_points(shape)
	var radius := float(shape["radius"])
	var total := 0
	for target in sim.targetable_enemies(actor.side):
		var hits := 0
		for i in points.size():
			if target.position.distance_to(points[i]) > radius + target.radius:
				continue
			var scale := float(profile["scale"] if i == 0 else profile["lob_side_scale"])
			if sim.apply_hit(actor, target, move_id, true, partner_hit, scale * float(sim.SCATTER_DAMAGE[hits])) > 0:
				hits += 1
				total += 1
	for barrel: Dictionary in sim.barrels.duplicate():
		if barrel["state"] == "landed" and sim.telegraph_depth(shape, barrel["position"], sim.barrel_radius()) > 0.0:
			sim.damage_barrel(barrel, sim.barrel_damage(actor, move_id, partner_hit), actor)
	sim._process_faints()
	return total


static func _bend_pressure_shots(sim, caster, move_id: String, area: Dictionary) -> void:
	for shot: Dictionary in sim.projectiles:
		if shot["ended"] or int(shot.get("weight", 1)) != 1 or not String(shot.get("signature_cast_id", "")).is_empty() \
				or sim.same_team(caster.side, shot["side"]) or sim.telegraph_depth(area, shot["position"], 2.0) <= 0.0:
			continue
		var outward: Vector2 = Vector2(caster.position).direction_to(shot["position"])
		var incoming := Vector2(shot["velocity"]).normalized()
		if outward.is_zero_approx() or incoming.dot(outward) >= -0.12:
			continue
		var side := outward.orthogonal()
		if incoming.dot(side) < 0.0:
			side = -side
		sim.bend_light_shot(shot, (side + outward * 0.36).normalized(), "pressure_shot_bent", move_id, caster.side)


static func _bend_ribbon_light_shot(sim, caster, move_id: String, profile: Dictionary, lane: Dictionary) -> void:
	var chosen := {}
	var closest := INF
	for shot: Dictionary in sim.projectiles:
		if shot["ended"] or int(shot.get("weight", 1)) != 1 or not String(shot.get("signature_cast_id", "")).is_empty() \
				or sim.same_team(caster.side, shot["side"]) or sim.telegraph_depth(lane, shot["position"], 2.0) <= 0.0:
			continue
		var distance: float = caster.position.distance_squared_to(shot["position"])
		if distance < closest:
			closest = distance
			chosen = shot
	if chosen.is_empty():
		return
	var axis: Vector2 = lane["direction"]
	var direction := Vector2(chosen["velocity"]).normalized()
	var sign := -1.0 if axis.cross(Vector2(chosen["position"]) - Vector2(lane["origin"])) < 0.0 else 1.0
	var next := direction.rotated(deg_to_rad(float(profile["return_deflect_deg"])) * sign)
	if next.dot(axis.orthogonal() * sign) < direction.dot(axis.orthogonal() * sign):
		next = direction.rotated(-deg_to_rad(float(profile["return_deflect_deg"])) * sign)
	sim.bend_light_shot(chosen, next, "ribbon_shot_bent", move_id, caster.side)


static func steer(sim, p: Dictionary, profile: Dictionary, dt: float) -> Vector2:
	var velocity: Vector2 = p["velocity"]
	var age := float(p.get("age", 0.0))
	var kind := String(p.get("pattern", ""))
	var turn := deg_to_rad(float(profile.get("turn", 0.0))) * dt
	if kind == "curve":
		return velocity.rotated(turn) if age < 0.43 else velocity
	if kind == "return" and (p.get("return_pass", false) or age >= float(profile["return_at"])):
		var destination: Vector2 = p["return_origin"]
		if profile.get("retrace", false):
			if not p.get("return_pass", false):
				turn_tide_arc(sim, p, profile)
			return Vector2(p["position"]).direction_to(destination) * velocity.length() if destination.distance_squared_to(p["position"]) > 64.0 else Vector2.ZERO
		if p["move_id"] == "hoenn_wing_return" and not p.get("return_pass", false):
			p["return_pass"] = true
			sim.emit_event("projectile_returning", {"move_id": p["move_id"], "unit_id": p["owner_id"], "side": p["side"],
				"position": p["position"], "direction": velocity.normalized()})
		if destination.distance_squared_to(p["position"]) < 64.0:
			return Vector2.ZERO
		return velocity.rotated(clampf(velocity.angle_to(destination - Vector2(p["position"])), -turn, turn))
	if turn > 0.0 and age < float(profile.get("seek", 0.0)):
		var target = sim.units.get(String(p["target_id"]))
		if target != null and target.is_targetable():
			var offset: Vector2 = target.position - Vector2(p["position"])
			return velocity.rotated(clampf(velocity.angle_to(offset), -turn, turn))
	return velocity


static func turn_tide_arc(sim, shot: Dictionary, profile: Dictionary) -> void:
	if shot.get("return_pass", false):
		return
	shot["return_pass"] = true
	shot["pierced_units"] = {}
	shot["damage_scale"] = float(profile["return_scale"])
	sim.emit_event("tide_arc_return", {"unit_id": shot["owner_id"], "move_id": shot["move_id"],
		"position": shot["position"], "direction": Vector2(shot["velocity"]).normalized()})


static func beam_lane(sim, u, heading: Vector2, move: Dictionary, profile: Dictionary) -> Dictionary:
	var shape := area(u.position, heading, u.radius, move, profile)
	var origin: Vector2 = u.position + heading * u.radius
	shape["origin"] = origin
	var limit: float = sim._segment_exit_bounds_t(origin, origin + heading * float(shape["length"]))
	if limit >= 0.0:
		shape["length"] *= limit
	return shape


# Return distance along both beam lanes to the crossing. Head-on beams also
# meet when their center lines are parallel and their widths overlap.
static func beam_contact(first: Dictionary, second: Dictionary) -> Vector2:
	var a: Vector2 = first["origin"]
	var b: Vector2 = second["origin"]
	var da: Vector2 = first["direction"]
	var db: Vector2 = second["direction"]
	var al := float(first["length"])
	var bl := float(second["length"])
	var crossing: Variant = Geometry2D.segment_intersects_segment(a, a + da * al, b, b + db * bl)
	if crossing != null:
		return Vector2((Vector2(crossing) - a).dot(da), (Vector2(crossing) - b).dot(db))
	if da.dot(db) > -0.985:
		return Vector2(-1, -1)
	var overlap := (b - a).dot(da)
	var half_width := (float(first["width"]) + float(second["width"])) * 0.5
	if absf((b - a).cross(da)) > half_width or overlap <= 0.0 or overlap > al + bl:
		return Vector2(-1, -1)
	var split := clampf(overlap * 0.5, maxf(0.0, overlap - bl), minf(al, overlap))
	return Vector2(split, overlap - split)
