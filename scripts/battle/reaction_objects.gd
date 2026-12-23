extends RefCounted

# Objects that moves place and that react to other moves: tethers that can be cut, spore pods, magma ridges, reflecting stances
# and stored reprisals. They live in sim.ultimate_effects under the kinds below.
const EffectGeometry := preload("res://scripts/battle/effect_geometry.gd")

const TETHER := "shadow_tether"
const REFLECT_STANCE := "reflect_stance"
const REPRISAL := "plate_reprisal"
const SPORE := "spore_pod"
const RIDGE := "magma_ridge"
const REACTION_EFFECTS := [TETHER, REFLECT_STANCE, REPRISAL, SPORE, RIDGE]
const TETHER_HIT_SCALE := 0.52


static func plant_spore_patch(sim, caster, move_id: String, center: Vector2, direction: Vector2, profile: Dictionary) -> void:
	for old: Dictionary in sim.ultimate_effects:
		if old["pattern"] == SPORE and old["owner_id"] == caster.id:
			old["spent"] = true
	var sites: PackedVector2Array = EffectGeometry.spore_sites(center, direction, sim.arena.size)
	for index in sites.size():
		sim.ultimate_effects.append({"pattern": SPORE, "owner_id": caster.id, "form": caster.form_id, "side": caster.side,
			"move_id": move_id, "center": sites[index], "radius": profile["spore_radius"], "age": 0.0,
			"duration": profile["spore_duration"], "seed": index})
	sim.emit_event("spore_planted", {"unit_id": caster.id, "move_id": move_id, "position": center, "sites": sites})


static func check_spore_step(sim, caster, effect: Dictionary) -> void:
	if effect.get("spent", false) or float(effect["age"]) < 0.21 or caster.form_id != effect["form"]:
		return
	for enemy in sim.targetable_enemies(caster.side):
		if not sim.is_protected(enemy) and Vector2(effect["center"]).distance_to(enemy.position) <= float(effect["radius"]) + enemy.radius * 0.55:
			_break_reaction(sim, effect, "spore_stepped")
			var profile: Dictionary = sim.config.attack_pattern(effect["form"], effect["move_id"])
			sim.apply_hit(caster, enemy, effect["move_id"], false, -1, float(profile.get("spore_scale", 0.45)))
			return


static func place_reaction(sim, caster, move_id: String, kind: String, duration: float, point: Vector2, radius: float) -> void:
	for old: Dictionary in sim.ultimate_effects:
		if old.get("pattern") == kind and old["owner_id"] == caster.id:
			old["spent"] = true
	sim.ultimate_effects.append({"pattern": kind, "owner_id": caster.id, "form": caster.form_id, "side": caster.side,
		"move_id": move_id, "center": point, "radius": radius, "age": 0.0, "duration": duration})
	if kind == RIDGE:
		sim.emit_event("ridge_raised", {"unit_id": caster.id, "move_id": move_id, "position": point})


static func strike_reaction_objects(sim, attacker, shape: Dictionary, direction: Vector2) -> int:
	var hits := 0
	for effect: Dictionary in sim.ultimate_effects:
		var kind: String = effect.get("pattern", "")
		if kind not in [SPORE, RIDGE] or effect.get("spent", false) or sim.telegraph_depth(shape, effect["center"], effect["radius"]) <= 0.0:
			continue
		if kind == RIDGE:
			if not sim.same_team(attacker.side, effect["side"]):
				_break_reaction(sim, effect, "ridge_broken")
				hits += 1
		elif not effect.get("rolled", false):
			var profile: Dictionary = sim.config.attack_pattern(effect["form"], effect["move_id"])
			var from: Vector2 = effect["center"]
			effect["center"] = sim.arena.clamp_to_bounds(from + direction.normalized() * float(profile["spore_roll"]), float(effect["radius"]))
			effect["rolled"] = true
			effect["duration"] = maxf(float(effect["duration"]), float(effect["age"]) + 0.46)
			sim.emit_event("spore_rolled", {"move_id": effect["move_id"], "origin": from,
				"position": effect["center"], "direction": direction})
			hits += 1
	return hits


static func hit_reaction_with_shot(sim, effect: Dictionary) -> void:
	var kind: String = effect["pattern"]
	_break_reaction(sim, effect, "ridge_broken" if kind == RIDGE else "spore_shot")
	if kind == SPORE:
		var owner = sim.units.get(effect["owner_id"])
		if owner != null and owner.is_on_field() and owner.is_alive():
			_schedule_spore_pop(sim, owner, effect)


static func _break_reaction(sim, effect: Dictionary, event: String) -> void:
	effect["spent"] = true
	sim.emit_event(event, {"unit_id": effect["owner_id"], "move_id": effect["move_id"], "position": effect["center"]})


static func _schedule_spore_pop(sim, caster, effect: Dictionary) -> void:
	var profile: Dictionary = sim.config.attack_pattern(effect["form"], effect["move_id"])
	if not profile.has("spore_duration") or caster.form_id != effect["form"]:
		return
	var shape := {"shape": "circle", "center": effect["center"], "origin": effect["center"],
		"direction": caster.facing, "radius": float(effect["radius"]), "spore_pop": true}
	sim.queue_attack_pattern(caster, effect["move_id"], shape, profile, sim.tick_delta)


static func charge_reprisal(sim, target, move: Dictionary, incoming: Vector2, attacker) -> void:
	if not target.has_shield() or (float(move.get("power", 0.0)) < 20.0 and move.get("kind") != "signature"):
		return
	var approach: Vector2 = -incoming.normalized()
	if approach.is_zero_approx():
		approach = target.position.direction_to(attacker.position)
	if target.facing.dot(approach) < 0.55:
		return
	for effect: Dictionary in sim.ultimate_effects:
		if effect.get("pattern") == REPRISAL and effect["owner_id"] == target.id and not effect.get("charged", false):
			var profile: Dictionary = sim.config.attack_pattern(effect["form"], effect["move_id"])
			effect["charged"] = true
			effect["duration"] = float(effect["age"]) + float(profile["reprisal_window"])
			sim.emit_event("plate_charged", {"unit_id": target.id, "side": target.side,
				"move_id": effect["move_id"], "position": target.position, "direction": approach})
			return


static func spend_reprisal(sim, caster, target, move_id: String) -> float:
	if not sim.config.move(move_id).get("plate_counter", false):
		return 0.0
	for effect: Dictionary in sim.ultimate_effects:
		if effect.get("pattern") == REPRISAL and effect["owner_id"] == caster.id and effect.get("charged", false) and not effect.get("spent", false):
			effect["spent"] = true
			var profile: Dictionary = sim.config.attack_pattern(effect["form"], effect["move_id"])
			sim.emit_event("plate_counter_hit", {"unit_id": caster.id, "side": caster.side, "move_id": move_id,
				"position": target.position, "direction": caster.position.direction_to(target.position)})
			return float(profile.get("reprisal_push", 0.0))
	return 0.0


static func start_reflect_stance(sim, caster, move_id: String, profile: Dictionary, direction: Vector2) -> void:
	sim.ultimate_effects.append({"pattern": REFLECT_STANCE, "owner_id": caster.id, "form": caster.form_id,
		"side": caster.side, "move_id": move_id, "direction": direction, "age": 0.0,
		"duration": profile["reflect_window"], "ready_at": 0.0, "charges": profile["clear"]})


static func start_tether(sim, caster, target, move_id: String, duration: float) -> void:
	if sim.ultimate_effects.any(func(e: Dictionary) -> bool:
		return e.get("pattern") == TETHER and e["owner_id"] == caster.id and not e.get("cut", false)):
		return
	sim.ultimate_effects.append({"pattern": TETHER, "owner_id": caster.id, "side": caster.side, "form": caster.form_id,
		"target_id": target.id, "target_form": target.form_id, "move_id": move_id, "age": 0.0, "duration": duration})


static func cut_tethers(sim, cutter, shape: Dictionary) -> int:
	var count := 0
	for e in sim.ultimate_effects:
		if e.get("pattern") != TETHER or e.get("cut", false) or sim.same_team(cutter.side, e["side"]):
			continue
		var caster = sim.units.get(e["owner_id"])
		var target = sim.units.get(e["target_id"])
		if caster == null or target == null or not caster.is_targetable() or not target.is_targetable():
			continue
		# Sample with overlapping 3px hit probes so a narrow slice can cut either end or the middle.
		var steps := clampi(ceili((caster.position.distance_to(target.position) + 30.0) / 5.0), 1, 32)
		for i in range(steps + 1):
			var point: Vector2 = EffectGeometry.tether_point(caster.position, target.position, e, float(i) / steps)
			if sim.telegraph_depth(shape, point, 3.0) > 0.0:
				_snap_tether(sim, e, caster.position, target.position, point)
				count += 1
				break
	return count


static func _snap_tether(sim, effect: Dictionary, from: Vector2, to: Vector2, point: Vector2) -> void:
	effect["cut"] = true
	sim.emit_event("tether_snapped", {"move_id": effect["move_id"], "origin": from, "target": to, "position": point})


static func tick_tether(sim, caster, effect: Dictionary) -> bool:
	if effect.get("cut", false):
		return true
	var target = sim.units.get(effect["target_id"])
	if target == null or not target.is_targetable() or caster.form_id != effect["form"] or target.form_id != effect["target_form"]:
		return true
	var profile: Dictionary = sim.config.attack_pattern(caster.form_id, effect["move_id"])
	var distance: float = caster.position.distance_to(target.position)
	var gap: float = distance - caster.radius - target.radius
	if gap > float(profile["tether_limit"]) or sim.is_incapacitated(caster):
		_snap_tether(sim, effect, caster.position, target.position, caster.position.lerp(target.position, 0.5))
		return true
	effect["age"] = float(effect["age"]) + sim.tick_delta
	if float(effect["age"]) + 0.000001 < float(effect["duration"]):
		return false
	var direction: Vector2 = target.position.direction_to(caster.position)
	var amount: int = sim.apply_hit(caster, target, effect["move_id"], true, -1, 1.0 - TETHER_HIT_SCALE, false, "", direction, false, "tether_pull")
	if amount > 0 and target.is_alive():
		var seconds := float(profile.get("pull_seconds", 0.19))
		sim.identity.push(sim, target, caster, direction, minf(gap, float(profile["pull"])), seconds, "pull")
		sim.emit_event("tether_retracted", {"move_id": effect["move_id"], "origin": caster.position,
			"position": target.position, "direction": direction})
	sim._process_faints()
	return true
