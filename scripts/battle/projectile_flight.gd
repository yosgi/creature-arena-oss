extends RefCounted

# Moves projectiles and resolves what they meet, in a fixed order each tick: units, barrels, reflecting stances, crosswinds,
# walls and other projectiles. Also handles splitting, bouncing, deflecting and the end of a shot.
const MoveResolution := preload("res://scripts/battle/move_resolution.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const TIME_EPSILON := 0.000001

const MAX_REFLECTIONS := 3


# Trace every shot to its first possible impact. Opposing shots can only clash
# before either would have hit a unit, barrel, or wall.
static func update_projectiles(sim) -> void:
	if sim.projectiles.is_empty():
		return
	var paths: Array = []
	var forks: Array = []
	var hit_any := bool(sim.config.section("projectiles").get("hit_any_enemy", true))
	for p in sim.projectiles:
		if p["ended"]:
			continue
		var velocity: Vector2 = p["velocity"]
		if String(p.get("form", "")) != "":
			var profile: Dictionary = sim.config.attack_pattern(String(p["form"]), String(p["move_id"]))
			if float(p["age"]) + TIME_EPSILON < float(p.get("hold_seconds", 0.0)):
				p["age"] = float(p["age"]) + sim.tick_delta
				if float(p["hold_seconds"]) > 0.14 and float(p["age"]) + TIME_EPSILON >= float(p["hold_seconds"]):
					sim._emit("fox_flame_released", {"unit_id": p["owner_id"], "position": p["position"],
						"direction": velocity.normalized()})
				continue
			if p.get("pattern", "") == "fork" and float(p["age"]) + TIME_EPSILON >= float(profile["split_after"]):
				forks.append({"shot": p, "profile": profile})
				continue
			velocity = AttackPatterns.steer(sim, p, profile, sim.tick_delta)
			p["velocity"] = velocity
			p["age"] = float(p.get("age", 0.0)) + sim.tick_delta
			if velocity.is_zero_approx():
				end_projectile(sim, p, p["position"], "returned", "")
				continue
		var from: Vector2 = p["position"]
		var distance := minf(velocity.length() * sim.tick_delta, maxf(float(p["travel_left"]), 0.0))
		var to := from + velocity.normalized() * distance
		paths.append({"projectile": p, "from": from, "to": to, "distance": distance,
			"impact": _trace_projectile(sim, p, from, to, hit_any)})
	_resolve_projectile_clashes(sim, paths)
	var targets_changed := false
	for path in paths:
		var p: Dictionary = path["projectile"]
		if sim.is_over or p["ended"]:
			continue
		var from: Vector2 = path["from"]
		var to: Vector2 = path["to"]
		# An earlier hit may have made a target or barrel unavailable.
		var impact: Dictionary = _trace_projectile(sim, p, from, to, hit_any) if targets_changed else path["impact"]
		var reason: String = impact["reason"]
		var point := from.lerp(to, float(impact["t"])) if reason != "" else to
		if p.has("dodge_origins"):
			_report_projectile_dodges(sim, p, from, point, impact["unit"])
		if reason != "":
			if reason == "reaction_object":
				end_projectile(sim, p, point, "field_obstacle", "")
				UltimatePatterns.hit_reaction_with_shot(sim, impact["object"])
				targets_changed = true
				continue
			if reason == "reflect_stance":
				_reflect_in_stance(sim, p, point, impact["stance"])
				targets_changed = true
				continue
			if reason == "crosswind":
				_bend_projectile_in_crosswind(sim, p, point, impact["field"])
				continue
			if reason == "bounds":
				var profile: Dictionary = sim.config.attack_pattern(String(p.get("form", "")), String(p["move_id"]))
				if profile.get("retrace", false) and not p.get("return_pass", false):
					p["position"] = point.move_toward(p["return_origin"], 1.0)
					AttackPatterns.turn_tide_arc(sim, p, profile)
					continue
				if profile.get("wall_split", false):
					_split_projectile_at_wall(sim, p, point, profile)
					continue
				if int(p.get("bounces", 0)) > 0:
					_bounce_projectile(sim, p, point)
					continue
			var target = impact["unit"]
			var barrel: Dictionary = impact["barrel"]
			if target != null and target.has_status("mirror_wall") and can_reflect_projectile(p) \
					and not sim.is_incapacitated(target) and not sim.is_protected(target):
				p["position"] = point
				deflect_projectile(sim, p, target, "johto_chikorita_reflect", 0.88)
				continue
			if target != null and p.has("pierced_units"):
				p["pierced_units"][target.id] = true
				p["travel_left"] = maxf(0.0, float(p["travel_left"]) - from.distance_to(point))
				p["position"] = point
				sim._emit("projectile_pierced", {"move_id": p["move_id"], "position": point, "direction": p["velocity"]})
			else:
				end_projectile(sim, p, point, reason, target.id if target != null else "", String(barrel.get("id", "")))
			var owner = sim.units.get(String(p["owner_id"]))
			if owner != null:
				var fp := int(bool(p.get("partner", false)))
				var scale := float(p.get("damage_scale", 1.0))
				if target != null:
					var units_before: int = sim.all_on_field_units().size()
					var followup_style := String(p.get("followup_style", ""))
					var group := String(p.get("scatter_id", ""))
					var ledger: Dictionary = sim._scatter_hits.get(group, {})
					var hits := int(ledger.get(target.id, 0))
					if not group.is_empty():
						scale *= float(sim.SCATTER_DAMAGE[mini(hits, sim.SCATTER_DAMAGE.size() - 1)])
					var dealt: int = sim.apply_hit(owner, target, String(p["move_id"]), false, fp, scale, followup_style == "",
						String(p.get("signature_cast_id", "")), to - from, false, followup_style)
					if not group.is_empty() and dealt > 0:
						ledger[target.id] = hits + 1
						sim._scatter_hits[group] = ledger
					if dealt > 0 and p.has("chime_beat"):
						_resolve_chime(sim, ledger, p, owner, target)
					var push := float(sim.config.move(String(p["move_id"])).get("impact_push", 0.0)) if hits == 0 else 0.0
					if dealt > 0 and push > 0.0 and target.is_alive():
						sim.identity.push(sim, target, owner, (to - from).normalized(), push, 0.14, "push")
					targets_changed = targets_changed or not target.is_targetable() or not owner.is_alive() or sim.all_on_field_units().size() != units_before
				elif not barrel.is_empty():
					sim.damage_barrel(barrel, maxi(1, roundi(float(sim.barrel_damage(owner, String(p["move_id"]), fp)) * scale)), owner)
					targets_changed = targets_changed or int(barrel["hp"]) <= 0
			continue
		p["position"] = to
		p["travel_left"] = maxf(0.0, float(p["travel_left"]) - float(path["distance"]))
		if float(p["travel_left"]) <= TIME_EPSILON:
			end_projectile(sim, p, to, "range", "")
	if not sim.is_over:
		for fork in forks:
			_split_projectile(sim, fork["shot"], fork["profile"])
	prune_projectiles(sim)


static func _resolve_chime(sim, ledger: Dictionary, shot: Dictionary, owner, target) -> void:
	var key := "chime:" + String(target.id)
	var beat := int(shot["chime_beat"])
	var heard := int(ledger.get(key, 0))
	if beat == 0 or (heard & (1 << beat)) != 0:
		return
	ledger[key] = heard | (1 << beat)
	if int(ledger[key]) != 6 or target.state != "attacking" or target.action_time_left <= TIME_EPSILON:
		return
	var interrupted_move: String = target.current_move_id
	if interrupted_move.is_empty():
		return
	MoveResolution.begin_recovery(sim, target, 0.36)
	sim._emit("chime_interrupted", {"unit_id": owner.id, "target_id": target.id, "side": owner.side,
		"move_id": shot["move_id"], "interrupted_move_id": interrupted_move, "position": target.position})


static func _report_projectile_dodges(sim, p: Dictionary, from: Vector2, to: Vector2, hit_unit) -> void:
	var origins: Dictionary = p["dodge_origins"]
	for id in origins.keys():
		var unit = sim.units.get(id)
		if unit == null or unit == hit_unit or not unit.is_targetable() or sim.same_team(unit.side, p["side"]):
			origins.erase(id)
			continue
		var start: Vector2 = origins[id]
		var radius: float = unit.radius + float(p.get("hit_radius", 0.0))
		if unit.position.distance_squared_to(start) < 36.0 or segment_circle_t(from, to, start, radius) < 0.0:
			continue
		var heading := (to - from).normalized()
		if (start - to).dot(heading) > 0.0:
			continue
		if absf((unit.position - to).cross(heading)) <= radius and (unit.position - to).dot(heading) > 0.0:
			continue
		origins.erase(id)
		sim._unit_ai.note_skill_dodge(sim, unit, String(p["owner_id"]), String(p["id"]), heading)
		sim._emit("projectile_dodged", {"unit_id": unit.id, "side": unit.side, "move_id": p["move_id"],
			"position": start, "direction": (to - from).normalized()})
	if origins.is_empty():
		p.erase("dodge_origins")


# Branches can hit, clash or be cut independently on the following tick.
# Moves with a center scale keep a weaker straight shot through the split.
static func _split_projectile(sim, p: Dictionary, profile: Dictionary) -> void:
	var point: Vector2 = p["position"]
	var velocity: Vector2 = p["velocity"]
	var angle := deg_to_rad(float(profile["split_spread"])) * 0.5
	var distance := float(p["travel_left"])
	_spawn_projectile_branches(sim, p, point, velocity, angle, distance, float(profile["split_scale"]), 0.75)
	var center_scale := float(profile.get("split_center_scale", 0.0))
	if center_scale > 0.0:
		p["damage_scale"] = float(p["damage_scale"]) * center_scale
		p["split_center"] = true
		p["pattern"] = "dart"
		p["form"] = ""
	else:
		end_projectile(sim, p, point, "split", "")
	sim._emit("projectile_split", {"move_id": p["move_id"], "side": p["side"], "position": point, "direction": velocity.normalized()})


static func _spawn_projectile_branches(sim, p: Dictionary, point: Vector2, velocity: Vector2, angle: float, distance: float, scale: float, radius_scale: float, at_wall: bool = false) -> void:
	for sign in [-1.0, 1.0]:
		var branch := p.duplicate()
		branch.erase("dodge_origins")
		branch.erase("pierced_units")
		branch["split_child"] = true
		branch["id"] = "proj_%d" % sim._next_projectile_id
		sim._next_projectile_id += 1
		branch["position"] = point
		var heading := velocity.rotated(angle * sign)
		branch["velocity"] = _wall_reflection(sim, point, heading) if at_wall else heading
		branch["damage_scale"] = float(p["damage_scale"]) * scale
		branch["hit_radius"] = float(p.get("hit_radius", 0.0)) * radius_scale
		branch["travel_left"] = distance
		branch["pattern"] = "dart"
		branch["form"] = ""
		branch["weight"] = 1
		if at_wall:
			branch["bounces"] = 0
			branch["return_origin"] = point
			branch["age"] = 0.0
		sim.projectiles.append(branch)
		sim._emit("projectile_launched", {
			"projectile_id": branch["id"], "unit_id": p["owner_id"], "target_id": p["target_id"], "move_id": p["move_id"],
			"side": p["side"], "from": point, "to": point + Vector2(branch["velocity"]).normalized() * distance,
			"velocity": branch["velocity"], "pattern": "dart", "split_child": true,
		})


static func _split_projectile_at_wall(sim, p: Dictionary, point: Vector2, profile: Dictionary) -> void:
	var reflected := _wall_reflection(sim, point, p["velocity"])
	var angle := deg_to_rad(float(profile["wall_split_spread"])) * 0.5
	_spawn_projectile_branches(sim, p, point, reflected, angle, float(profile["wall_split_travel"]), float(profile["wall_split_scale"]), 0.5, true)
	end_projectile(sim, p, point, "bounds", "")
	sim._emit("projectile_split", {"move_id": p["move_id"], "side": p["side"], "position": point, "direction": reflected.normalized()})


static func can_reflect_projectile(p: Dictionary) -> bool:
	return int(p.get("reflect_count", int(bool(p.get("deflected", false))))) < MAX_REFLECTIONS \
		and String(p.get("signature_cast_id", "")).is_empty()


static func deflect_projectile(sim, p: Dictionary, defender, deflect_move: String, strength: float) -> void:
	var previous_owner: String = p["owner_id"]
	p.erase("dodge_origins")
	p.erase("pierced_units")
	p.erase("chime_beat")
	p["owner_id"] = defender.id
	p["target_id"] = previous_owner
	p["side"] = defender.side
	p["partner"] = defender.is_partner
	p["velocity"] = -Vector2(p["velocity"]) * 0.9
	var origin: Vector2 = p["position"]
	var source = sim.units.get(previous_owner)
	if source != null and source.is_targetable():
		var direction: Vector2 = origin.direction_to(source.position)
		if not direction.is_zero_approx():
			p["velocity"] = direction * Vector2(p["velocity"]).length()
	var reach: float = origin.distance_to(source.position) + 30.0 if source != null and source.is_targetable() else 150.0
	p["travel_left"] = clampf(maxf(reach, float(p["travel_left"])), 110.0, 420.0)
	p["scatter_id"] = ""
	p["reflect_count"] = int(p.get("reflect_count", int(bool(p.get("deflected", false))))) + 1
	p["damage_scale"] = float(p.get("damage_scale", 1.0)) * strength
	p["pattern"] = "dart"
	p["hold_seconds"] = 0.0
	p["form"] = ""
	p["bounces"] = 0
	p["deflected"] = true
	sim._emit("projectile_deflected", {"projectile_id": p["id"], "move_id": deflect_move, "reply_move_id": p["move_id"],
		"unit_id": defender.id, "side": defender.side, "position": p["position"], "direction": Vector2(p["velocity"]).normalized(), "reflect_count": p["reflect_count"]})


static func _trace_projectile(sim, p: Dictionary, from: Vector2, to: Vector2, hit_any: bool) -> Dictionary:
	var best_t := INF
	var reason := ""
	var target = null
	var barrel := {}
	for cand in sim.enemy_on_field_units(String(p["side"])):
		if not cand.is_targetable() or (not hit_any and cand.id != String(p["target_id"])) or p.get("pierced_units", {}).has(cand.id):
			continue
		var t := segment_circle_t(from, to, cand.position, cand.radius + float(p.get("hit_radius", 0.0)))
		if t >= 0.0 and t < best_t:
			best_t = t
			reason = "unit"
			target = cand
	for b in sim.barrels:
		if b["state"] != "landed" or int(b["hp"]) <= 0 or (not hit_any and String(b["id"]) != String(p["target_id"])):
			continue
		var t := segment_circle_t(from, to, b["position"], sim.barrel_radius())
		if t >= 0.0 and t < best_t:
			best_t = t
			reason = "barrel"
			target = null
			barrel = b
	var exit := segment_exit_bounds_t(sim, from, to)
	if exit >= 0.0 and exit < best_t:
		best_t = exit
		reason = "bounds"
		target = null
		barrel = {}
	var bend_field := {}
	if int(p.get("weight", 1)) == 1 and String(p.get("signature_cast_id", "")).is_empty():
		for field: Dictionary in sim.field_zones:
			if not field.has("crosswind_id") or p.get("crosswind_fields", []).has(field["crosswind_id"]):
				continue
			var t := segment_circle_t(from, to, field["center"], float(field["radius"]))
			if t >= 0.0 and t < best_t:
				best_t = t
				bend_field = field
	var guard := _trace_reflect_stance(sim, p, from, to, best_t)
	var object_hit := _trace_reaction_objects(sim, p, from, to, float(guard.get("t", best_t)))
	if not object_hit.is_empty():
		return object_hit
	if not guard.is_empty():
		return guard
	if not bend_field.is_empty():
		return {"t": best_t, "reason": "crosswind", "unit": null, "barrel": {}, "field": bend_field}
	return {"t": best_t, "reason": reason, "unit": target, "barrel": barrel}


static func bend_light_shot(sim, shot: Dictionary, direction: Vector2, event: String, move_id: String, side: String) -> void:
	var velocity: Vector2 = shot["velocity"]
	shot["velocity"] = direction * velocity.length()
	if shot["pattern"] in ["homing", "curve", "return", "fork"]:
		shot["form"] = ""
		shot["pattern"] = "dart"
	shot.erase("dodge_origins")
	sim._emit(event, {"move_id": move_id, "side": side, "position": shot["position"],
		"previous_direction": velocity.normalized(), "direction": direction})


static func _trace_reaction_objects(sim, p: Dictionary, from: Vector2, to: Vector2, limit: float) -> Dictionary:
	if not String(p.get("signature_cast_id", "")).is_empty():
		return {}
	var hit := {}
	for effect: Dictionary in sim.ultimate_effects:
		if effect.get("spent", false):
			continue
		var kind: String = effect.get("pattern", "")
		if kind != UltimatePatterns.SPORE and (kind != UltimatePatterns.RIDGE or int(p.get("weight", 1)) != 1 or sim.same_team(effect["side"], p["side"])):
			continue
		var t := segment_circle_t(from, to, effect["center"], float(effect["radius"]))
		if t >= 0.0 and t < limit:
			hit = {"t": t, "reason": "reaction_object", "unit": null, "barrel": {}, "object": effect}
			limit = t
	return hit


static func _trace_reflect_stance(sim, p: Dictionary, from: Vector2, to: Vector2, limit: float) -> Dictionary:
	if int(p.get("weight", 1)) != 1 or not can_reflect_projectile(p):
		return {}
	var hit := {}
	for stance: Dictionary in sim.ultimate_effects:
		if stance.get("pattern") != UltimatePatterns.REFLECT_STANCE or int(stance["charges"]) < 1 \
				or float(stance["age"]) + TIME_EPSILON < float(stance["ready_at"]) or sim.same_team(stance["side"], p["side"]):
			continue
		var owner = sim.units.get(stance["owner_id"])
		if owner == null or not owner.is_targetable() or sim.is_incapacitated(owner) or owner.form_id != stance["form"]:
			continue
		var profile: Dictionary = sim.config.attack_pattern(owner.form_id, stance["move_id"])
		var direction: Vector2 = stance["direction"]
		var coverage := deg_to_rad(float(profile["arc"]) * 0.5)
		var t := segment_circle_t(from, to, owner.position, owner.radius + float(profile["reach"]))
		var approach: Vector2 = owner.position - from
		if t >= 0.0 and t < limit and approach.dot(to - from) > 0.0 \
				and absf(direction.angle_to(-approach)) <= coverage:
			hit = {"t": t, "reason": "reflect_stance", "unit": null, "barrel": {}, "stance": stance}
			limit = t
	return hit


static func _reflect_in_stance(sim, p: Dictionary, point: Vector2, stance: Dictionary) -> void:
	var owner = sim.units[stance["owner_id"]]
	var profile: Dictionary = sim.config.attack_pattern(owner.form_id, stance["move_id"])
	var source: String = p["owner_id"]
	stance["charges"] = int(stance["charges"]) - 1
	stance["ready_at"] = float(stance["age"]) + float(profile["reflect_interval"])
	p["position"] = point
	deflect_projectile(sim, p, owner, stance["move_id"], float(profile["reflect"]))
	sim.note_projectile_cut(owner, stance["move_id"], source)
	sim._emit("reflect_stance_hit", {"unit_id": owner.id, "side": owner.side, "move_id": stance["move_id"],
		"position": point, "direction": stance["direction"], "charges": stance["charges"]})


static func _bend_projectile_in_crosswind(sim, p: Dictionary, point: Vector2, field: Dictionary) -> void:
	var visited: Array = p.get("crosswind_fields", [])
	p["crosswind_fields"] = visited + [field["crosswind_id"]]
	var velocity: Vector2 = p["velocity"]
	var previous := velocity.normalized()
	var angle := deg_to_rad(float(field["crosswind_deg"])) * previous.cross(Vector2(field["crosswind_axis"]))
	p["travel_left"] = maxf(0.0, float(p["travel_left"]) - point.distance_to(p["position"]))
	p["position"] = point
	p["velocity"] = velocity.rotated(angle)
	if absf(angle) > 0.01:
		p.erase("dodge_origins")
		sim._emit("projectile_wind_bent", {"projectile_id": p["id"], "move_id": field["move_id"],
			"position": point, "previous_direction": previous, "direction": Vector2(p["velocity"]).normalized()})


static func _wall_reflection(sim, point: Vector2, velocity: Vector2) -> Vector2:
	if (point.x <= 0.001 and velocity.x < 0.0) or (point.x >= sim.arena.size.x - 0.001 and velocity.x > 0.0):
		velocity.x = -velocity.x
	if (point.y <= 0.001 and velocity.y < 0.0) or (point.y >= sim.arena.size.y - 0.001 and velocity.y > 0.0):
		velocity.y = -velocity.y
	return velocity


static func _bounce_projectile(sim, p: Dictionary, point: Vector2) -> void:
	var velocity := _wall_reflection(sim, point, p["velocity"])
	p["travel_left"] = maxf(0.0, float(p["travel_left"]) - point.distance_to(p["position"]))
	p["position"] = point.clamp(Vector2.ZERO, sim.arena.size)
	p["velocity"] = velocity
	p["bounces"] = int(p["bounces"]) - 1
	p.erase("dodge_origins")
	sim._emit("projectile_ricochet", {"move_id": p["move_id"], "side": p["side"], "position": point,
		"direction": velocity.normalized()})


static func _resolve_projectile_clashes(sim, paths: Array) -> void:
	var crossings: Array = []
	for i in paths.size():
		var a: Dictionary = paths[i]
		var first: Dictionary = a["projectile"]
		if String(first.get("signature_cast_id", "")) != "":
			continue
		for j in range(i + 1, paths.size()):
			var b: Dictionary = paths[j]
			var second: Dictionary = b["projectile"]
			if sim.same_team(String(first["side"]), String(second["side"])) or String(second.get("signature_cast_id", "")) != "":
				continue
			if String(first.get("pattern", "")) == "" and String(second.get("pattern", "")) == "":
				continue
			var radius := 7.0 + 0.45 * (float(first.get("hit_radius", 0.0)) + float(second.get("hit_radius", 0.0)))
			var t := segment_circle_t(a["from"] - b["from"], a["to"] - b["to"], Vector2.ZERO, radius)
			if t >= 0.0 and t < minf(float(a["impact"]["t"]), float(b["impact"]["t"])):
				crossings.append({"t": t, "a": i, "b": j})
	crossings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["t"] != b["t"]:
			return a["t"] < b["t"]
		return a["a"] < b["a"] or (a["a"] == b["a"] and a["b"] < b["b"]))
	for crossing in crossings:
		var a: Dictionary = paths[crossing["a"]]
		var b: Dictionary = paths[crossing["b"]]
		var first: Dictionary = a["projectile"]
		var second: Dictionary = b["projectile"]
		if first["ended"] or second["ended"]:
			continue
		var pa: Vector2 = Vector2(a["from"]).lerp(a["to"], crossing["t"])
		var pb: Vector2 = Vector2(b["from"]).lerp(b["to"], crossing["t"])
		var aw := int(first.get("weight", 1))
		var bw := int(second.get("weight", 1))
		_apply_projectile_clash(sim, first, pa, aw, bw)
		_apply_projectile_clash(sim, second, pb, bw, aw)
		var event := {"move_id": first["move_id"], "reply_move_id": second["move_id"],
			"position": (pa + pb) * 0.5, "heavy": maxi(aw, bw) > 1}
		if first["move_id"] == "adventure_wind_break" and bw == 1:
			_mark_wind_wall_contact(event, first, pa)
		elif second["move_id"] == "adventure_wind_break" and aw == 1:
			_mark_wind_wall_contact(event, second, pb)
		sim._emit("projectile_clash", event)


static func _mark_wind_wall_contact(event: Dictionary, wall: Dictionary, wall_at: Vector2) -> void:
	var direction := Vector2(wall["velocity"]).normalized()
	event["wind_projectile_id"] = wall["id"]
	event["direction"] = direction
	event["wind_offset"] = (Vector2(event["position"]) - wall_at).dot(direction.orthogonal()) / float(wall["hit_radius"])


static func _apply_projectile_clash(sim, p: Dictionary, point: Vector2, weight: int, opposing: int) -> void:
	if weight <= opposing:
		end_projectile(sim, p, point, "clash", "")
	else:
		p["weight"] = weight - opposing
		p["damage_scale"] = float(p.get("damage_scale", 1.0)) * 0.72


# Earliest parameter (0..1) at which segment a-b meets the circle: 0 if it starts inside, -1 if it misses.
static func segment_circle_t(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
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


# Parameter (0..1) at which segment a-b leaves the arena, or -1.
static func segment_exit_bounds_t(sim, a: Vector2, b: Vector2) -> float:
	var best := INF
	for axis in 2:
		var lo := 0.0
		var hi: float = sim.arena.size[axis]
		var pa: float = a[axis]
		var pb: float = b[axis]
		if pb < lo and pb < pa:
			best = minf(best, (lo - pa) / (pb - pa))
		elif pb > hi and pb > pa:
			best = minf(best, (hi - pa) / (pb - pa))
	return clampf(best, 0.0, 1.0) if best != INF else -1.0


static func end_projectile(sim, p: Dictionary, pos: Vector2, reason: String, unit_id: String, barrel_id: String = "") -> void:
	if bool(p["ended"]):
		return
	p["ended"] = true
	p["position"] = pos
	var event := {
		"projectile_id": String(p["id"]),
		"move_id": String(p["move_id"]),
		"owner_id": String(p["owner_id"]),
		"position": pos,
		"velocity": p["velocity"],
		"hit": reason == "unit",
		"reason": reason,
		"unit_id": unit_id,
		"barrel_id": barrel_id,
	}
	if p.get("shape") == "water_wall":
		var velocity: Vector2 = p["velocity"]
		event["trail_from"] = pos - velocity.normalized() * 35.0 if p.get("deflected", false) else p["return_origin"]
		event["hit_radius"] = p["hit_radius"]
	sim._emit("projectile_ended", event)


static func prune_projectiles(sim) -> void:
	var keep: Array = []
	for p in sim.projectiles:
		if not bool(p["ended"]):
			keep.append(p)
	sim.projectiles = keep
	if not sim._scatter_hits.is_empty():
		var live := {}
		for shot in sim.projectiles + sim.bubble_bursts:
			live[shot.get("scatter_id", "")] = true
		for unit in sim.all_on_field_units():
			var follow: Dictionary = unit.identity_state.get("move_followup", {}).get("pending", {})
			if follow.has("scatter_id"):
				live[follow["scatter_id"]] = true
		for group in sim._scatter_hits.keys():
			if not live.has(group):
				sim._scatter_hits.erase(group)
