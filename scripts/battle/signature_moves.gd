extends RefCounted

# Signature moves: aiming, the warned area that is fixed when the card is played, cancelling and the final hit.
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")
const TelegraphResolution := preload("res://scripts/battle/telegraph_resolution.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const EffectGeometry := preload("res://scripts/battle/effect_geometry.gd")


# Plays a signature. The warned area is fixed now from the target point, and the caster starts channelling, which
# cancels any windup in progress.
static func start_signature(sim, u, move_id: String, point: Vector2) -> Dictionary:
	var mv: Dictionary = sim.config.move(move_id)
	if bool(mv.get("clear_control_on_cast", false)):
		sim.clear_crowd_control(u, "signature_cleanse")
	var shape := String(mv.get("shape", "circle"))
	var max_range: float = float(mv.get("range", 0.0))
	var windup: float = float(mv.get("windup", 0.0))
	var origin: Vector2 = u.position
	if float(mv.get("pulse_damage_scale", 0.0)) > 0.0 and mv.get("ultimate_target") == "ally":
		point = origin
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
	var tid := "tele_%d" % sim._next_telegraph_id
	sim._next_telegraph_id += 1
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
	if float(mv.get("beam_turn_deg", 0.0)) > 0.0:
		var closest := INF
		for enemy in sim.targetable_enemies(u.side):
			var aim_error: float = enemy.position.distance_squared_to(point)
			if aim_error < closest:
				closest = aim_error
				tele["beam_target"] = enemy.id
	sim.telegraphs.append(tele)
	sim._unit_ai.cancel_dash(u)
	u.current_move_id = move_id
	u.action_time_left = windup
	u.facing = dir
	sim.set_unit_state(u, "channeling", "")
	sim._emit("signature_telegraph", {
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
	sim.identity.on_windup(sim, u, move_id)
	return tele


# The caster fainted or left the field: cancel its warned area. The card stays spent.
static func cancel_signature(sim, u, reason: String) -> void:
	cancel_unit_telegraphs(sim, u, reason, true)
	u.current_move_id = ""
	u.action_time_left = 0.0


static func cancel_unit_telegraphs(sim, u, reason: String, include_signatures: bool) -> void:
	var keep: Array = []
	for t in sim.telegraphs:
		var pattern := String(t.get("pattern", ""))
		if t["unit_id"] != u.id or pattern == "bomb" or (pattern == "" and not include_signatures):
			keep.append(t)
		elif pattern != "":
			sim._emit("attack_pattern_cancelled", {"id": t["id"], "unit_id": u.id, "side": u.side})
		else:
			sim._emit("signature_cancelled", {"telegraph_id": String(t["id"]), "unit_id": u.id, "side": u.side,
				"move_id": t.get("move_id", ""), "reason": reason})
	sim.telegraphs = keep


# How far a circle of radius r overlaps a warned area; > 0 means inside. A line is a capsule with round ends.
static func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
	if tele.get("shape") == "rect":
		var offset: Vector2 = pos - Vector2(tele["origin"])
		var axis: Vector2 = tele["direction"]
		var local := Vector2(offset.dot(axis), axis.cross(offset))
		var half := float(tele["width"]) * 0.5
		var length := float(tele["length"])
		var inside := minf(minf(local.x, length - local.x), half - absf(local.y))
		if inside >= 0.0:
			return r + inside
		var closest := local.clamp(Vector2(0.0, -half), Vector2(length, half))
		return r - local.distance_to(closest)
	if String(tele.get("shape", "")) == "cone":
		return AttackPatterns.cone_depth(tele, pos, r)
	if String(tele.get("shape", "circle")) == "line":
		var origin: Vector2 = tele["origin"]
		var dir: Vector2 = tele["direction"]
		var along := (pos - origin).dot(dir)
		if (tele.get("guarded", false) or tele.get("clash_retreat", false)) and along > float(tele["length"]):
			return -INF
		var s := clampf(along, 0.0, float(tele["length"]))
		var closest: Vector2 = origin + dir * s
		return float(tele["width"]) * 0.5 + r - pos.distance_to(closest)
	if tele.has("lob_spacing"):
		var depth := -INF
		for landing in AttackPatterns.rock_lob_points(tele):
			depth = maxf(depth, float(tele["radius"]) + r - pos.distance_to(landing))
		return depth
	var center: Vector2 = tele["center"]
	return float(tele["radius"]) + r - pos.distance_to(center)


# Aim point (led by aim_lead) that covers the most targetable enemies for u's move_id.
# Returns {point: Vector2, hits: int}, or {} when no target is in range.
static func best_signature_aim(sim, u, move_id: String) -> Dictionary:
	var mv: Dictionary = sim.config.move(move_id)
	if mv.is_empty():
		return {}
	# Recovery pulses are centered on the caster.
	if String(mv.get("ultimate_target", "")) == "ally":
		var useful_targets := 0
		var pulse_radius := maxf(44.0, float(mv.get("radius", 0.0))) if int(mv.get("heal_pulse_count", 0)) > 0 else INF
		for ally in sim.allied_on_field_units(u.side):
			if ally.is_alive() and ally.state != "entering" and ally.hp_ratio() <= 0.82 \
					and ally.position.distance_to(u.position) <= pulse_radius and not ally.has_status("heal_block"):
				useful_targets += 1
		if float(mv.get("pulse_damage_scale", 0.0)) > 0.0:
			for enemy in sim.targetable_enemies(u.side):
				if not sim.is_protected(enemy) and enemy.position.distance_to(u.position) <= pulse_radius + enemy.radius:
					useful_targets += 1
		return {"point": u.position, "hits": useful_targets} if useful_targets > 0 else {}
	# Self buffs aim at the caster, but wait until an opponent is close enough to engage.
	if String(mv.get("ultimate_target", "")) == "self_buff":
		var buff_range := maxf(0.0, float(mv.get("auto_use_range", 0.0)))
		for enemy in sim.targetable_enemies(u.side):
			if u.position.distance_to(enemy.position) <= buff_range:
				return {"point": u.position, "hits": 1}
		return {}
	if String(mv.get("ultimate_target", "")) == "self_area":
		var tele := _preview_telegraph(u, mv, u.position)
		var hits := 0
		for enemy in sim.targetable_enemies(u.side):
			if telegraph_depth(tele, enemy.position, enemy.radius) > 0.0:
				hits += 1
		return {"point": u.position, "hits": hits} if hits > 0 else {}
	if String(mv.get("ultimate_target", "")) == "time_room":
		return _best_time_room_aim(sim, u, mv)
	var reach: float = float(mv.get("range", 0.0))
	if String(mv.get("shape", "circle")) == "line":
		reach += float(mv.get("width", 0.0)) * 0.5
	else:
		reach += float(mv.get("radius", 0.0)) * 0.5
	var lead: float = clampf(sim.config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var enemies: Array = sim.targetable_enemies(u.side)
	var best := {}
	for e in enemies:
		if u.position.distance_to(e.position) > reach:
			continue
		var aim: Vector2 = sim.arena.clamp_to_bounds(e.position + e.velocity * float(mv.get("windup", 0.0)) * lead, 0.0)
		var tele := _preview_telegraph(u, mv, aim)
		var hits := 0
		for o in enemies:
			if telegraph_depth(tele, o.position, o.radius) > 0.0:
				hits += 1
		if best.is_empty() or hits > int(best["hits"]):
			best = {"point": aim, "hits": hits}
	return best


static func _best_time_room_aim(sim, caster, move: Dictionary) -> Dictionary:
	var on_field: Array = sim.all_on_field_units()
	var best := {}
	var best_score := 0
	var cooldown_field := float(move.get("field_cooldown_shift", 0.0)) > 0.0
	var candidates: Array = on_field.filter(func(unit): return unit.state != "entering" and unit.is_alive()) 		.map(func(unit): return unit.position)
	if cooldown_field:
		for enemy in sim.targetable_enemies(caster.side):
			candidates.append(caster.position.lerp(enemy.position, 0.5))
	for point in candidates:
		var tele := _preview_telegraph(caster, move, point)
		var center: Vector2 = tele["center"]
		var radius: float = tele["radius"]
		var score := 0
		var targets := 0
		for unit in on_field:
			if unit.state == "entering" or not unit.is_alive() or unit.position.distance_to(center) > radius:
				continue
			var enemy: bool = not sim.same_team(caster.side, unit.side)
			if cooldown_field:
				targets += int(enemy)
				score += 2 if enemy else 1
			else:
				var fast: bool = unit.speed > MoveFields.TIME_ROOM_SPEED
				score += 1 if enemy == fast else -1
		if score > best_score and (not cooldown_field or targets > 0):
			best_score = score
			best = {"point": center, "hits": score}
	return best


# The area start_signature would create, without queueing it.
static func _preview_telegraph(u, mv: Dictionary, point: Vector2) -> Dictionary:
	var to_point: Vector2 = point - u.position
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	if String(mv.get("shape", "circle")) == "line":
		return {"shape": "line", "origin": u.position, "direction": dir, "length": float(mv.get("range", 0.0)), "width": float(mv.get("width", 0.0))}
	return {"shape": "circle", "center": u.position + dir * minf(to_point.length(), float(mv.get("range", 0.0))), "radius": float(mv.get("radius", 0.0))}


static func resolve_signature(sim, t: Dictionary) -> void:
	var caster = sim.units.get(String(t["unit_id"]))
	var move: Dictionary = sim.config.move(String(t["move_id"]))
	var paths: Array[Dictionary] = []
	var sweeps := move.has("beam_turn_deg")
	if sweeps:
		var lane := t.duplicate()
		lane["guarded"] = lane.has("clash_point")
		paths = EffectGeometry.beam_paths(lane, move, sim.arena.size)
	var hits: Array = []
	for target in sim.enemy_on_field_units(String(t["side"])):
		var hit := EffectGeometry.beams_reach(sim, paths, target.position, target.radius) if sweeps else telegraph_depth(t, target.position, target.radius) > 0.0
		if target.is_targetable() and hit:
			hits.append(target)
	var hit_barrels: Array = []
	for b in sim.barrels:
		var hit := EffectGeometry.beams_reach(sim, paths, b["position"], sim.barrel_radius()) if sweeps else telegraph_depth(t, b["position"], sim.barrel_radius()) > 0.0
		if String(b["state"]) == "landed" and hit:
			hit_barrels.append(b)
	var base_scale: float = UltimatePatterns.base_damage_scale(move)
	if t.has("clash_id") or String(move.get("ultimate_target", "")) in ["self_buff", "time_room"] or int(move.get("heal_pulse_count", 0)) > 0:
		hits.clear()
		hit_barrels.clear()
	var hit_ids: Array = []
	if base_scale > 0.0:
		for h in hits:
			hit_ids.append(h.id)
	if caster != null and caster.state == "channeling":
		caster.current_move_id = ""
		caster.action_time_left = 0.0
		sim.set_unit_state(caster, "idle", "")
	var recoil := 0
	if caster != null and caster.is_alive() and not sim.training_mode:
		var fraction := clampf(float(move.get("self_recoil_pct", 0.0)), 0.0, 0.35)
		if fraction > 0.0:
			recoil = mini(caster.hp - 1, roundi(float(caster.max_hp) * fraction))
			caster.hp -= recoil
	sim._emit("signature_resolved", {
		"telegraph_id": String(t["id"]),
		"unit_id": String(t["unit_id"]),
		"side": String(t["side"]),
		"move_id": String(t["move_id"]),
		"hit_ids": hit_ids,
		"form": caster.form_id if caster != null else "",
		"geometry": t.duplicate(),
		"deferred_impact": base_scale <= 0.0,
		"self_recoil": recoil,
	})
	if caster == null:
		return
	sim.identity.on_cast(sim, caster, String(t["move_id"]))
	if base_scale > 0.0 and TelegraphResolution.is_guardable_beam(sim, t):
		TelegraphResolution.report_beam_dodges(sim, t)
	# Signatures whose warning deals no damage (base_scale = 0, e.g. Earthquake) fire signature_hit from their damaging
	# pulse instead (UltimatePatterns.pulse).
	if base_scale > 0.0:
		for h in hits:
			if sim.apply_hit(caster, h, String(t["move_id"]), true, -1, base_scale, true, String(t["id"])) > 0:
				sim.identity.on_signature_hit(sim, caster, h, String(t["move_id"]))
		for b in hit_barrels:
			sim.damage_barrel(b, sim.barrel_damage(caster, String(t["move_id"])), caster)
	UltimatePatterns.activate(sim, caster, t)
	UnitRotation.process_faints(sim)
