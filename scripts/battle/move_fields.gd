extends RefCounted

# Local fields that moves leave on the ground (sim.field_zones): creating them, their damage over time, and how they change the
# speed, cooldowns, attack and defence of the units inside.
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")
const EffectGeometry := preload("res://scripts/battle/effect_geometry.gd")

const FIELD_BY_TYPE := {"grass": "grass", "water": "water", "electric": "electric", "ice": "ice", "fire": "lava", "rock": "rock", "ground": "rock", "psychic": "mist", "ghost": "mist", "poison": "mist"}
const FIELD_COLORS := {"grass": "8fe36a", "water": "7fd6ff", "electric": "ffe14d", "ice": "9ee8ff", "lava": "ff7040", "rock": "b5aa8a", "mist": "d3a6ff", "time_room": "88d6ba", "sand_trap": "caa276", "mudflat": "9c8a70", "fire_vortex": "ff8839", "ember_pool": "ffb05f"}
const DAMAGE_FIELDS := {
	"sand_trap": {"interval": 0.70, "scale": 0.18},
	"fire_vortex": {"interval": 0.40, "scale": 0.30},
	"ember_pool": {"interval": 0.43, "scale": 0.28},
}
const TIME_ROOM_SPEED := 100.0


static func add_field(sim, kind: String, caster, center: Vector2, radius: float, duration: float, move_id: String = "", follow_id: String = "", cast_id: String = "") -> void:
	if kind in ["fire_vortex", "ember_pool"] or follow_id == caster.id:
		for i in range(sim.field_zones.size() - 1, -1, -1):
			if sim.field_zones[i]["kind"] == kind and sim.field_zones[i]["owner_id"] == caster.id:
				sim.field_zones.remove_at(i)
	if sim.field_zones.size() >= 2:
		sim.field_zones.pop_front()
	var tracked = sim.units.get(follow_id)
	var field_center := center
	if tracked != null:
		field_center = tracked.position
	elif DAMAGE_FIELDS.has(kind):
		field_center = sim.arena.clamp_to_bounds(center, 0.0)
	elif kind != "time_room":
		field_center = sim.arena.clamp_to_bounds(center, radius)
	var field := {"kind": kind, "owner_id": caster.id, "side": caster.side, "center": field_center,
		"radius": radius, "time_left": duration, "duration": duration, "move_id": move_id}
	var wind := float(sim.config.move(move_id).get("crosswind_deg", 0.0))
	if wind > 0.0:
		var axis: Vector2 = caster.position.direction_to(field_center)
		field["crosswind_axis"] = (caster.facing if axis.is_zero_approx() else axis).orthogonal()
		field["crosswind_deg"] = wind
		field["crosswind_id"] = "%s:%d" % [caster.id, sim.tick]
	if tracked != null:
		field["follow_id"] = follow_id
	if not cast_id.is_empty() and not move_id.is_empty():
		field["cast_id"] = cast_id
	sim.field_zones.append(field)
	sim.emit_event("field_zone_started", field.duplicate())


static func tick_fields(sim) -> void:
	for i in range(sim.field_zones.size() - 1, -1, -1):
		var field: Dictionary = sim.field_zones[i]
		field["time_left"] = float(field["time_left"]) - sim.tick_delta
		if float(field["time_left"]) <= 0.0:
			sim.field_zones.remove_at(i)
			continue
		if field.get("follow_id", "") == field["owner_id"]:
			var owner = sim.units.get(field["owner_id"])
			if owner == null or not owner.is_on_field() or not owner.is_alive():
				sim.field_zones.remove_at(i)
				continue
		if field.has("ridge_point") and not field.get("raised", false) and float(field["time_left"]) <= float(field["ridge_seconds"]):
			field["raised"] = true
			var owner = sim.units.get(field["owner_id"])
			if owner != null and owner.is_targetable():
				ReactionObjects.place_reaction(sim, owner, field["move_id"], ReactionObjects.RIDGE, float(field["ridge_seconds"]), field["ridge_point"], 19.0)
		var damage: Dictionary = DAMAGE_FIELDS.get(field["kind"], {})
		if not damage.is_empty():
			_tick_damage_field(sim, field, float(damage["interval"]), float(damage["scale"]))
		if field["kind"] == "time_room":
			var move: Dictionary = sim.config.move(String(field["move_id"]))
			var interval := float(move.get("field_tick_interval", 0.0))
			if interval > 0.0:
				_tick_damage_field(sim, field, interval, 1.0)
		if String(field["kind"]) == "grass":
			for unit in sim.all_on_field_units():
				if unit.is_alive() and unit.position.distance_to(field["center"]) <= float(field["radius"]):
					unit.heal_carry += float(unit.max_hp) * 0.008 * sim.tick_delta
					var n := int(floor(unit.heal_carry))
					if n > 0:
						unit.heal_carry -= float(n)
						sim.heal_unit(unit, n, String(field["owner_id"]), "", true)
		if String(field["kind"]) == "lava" and sim.tick % sim.tick_rate == 0:
			for unit in sim.all_on_field_units():
				if unit.is_alive() and not sim.same_team(unit.side, String(field["side"])) and unit.position.distance_to(field["center"]) <= float(field["radius"]):
					sim.apply_status(unit, "burn", 1.5, String(field["owner_id"]), "")


static func _tick_damage_field(sim, field: Dictionary, interval: float, scale: float) -> void:
	var follows_owner: bool = field.get("follow_id", "") == field["owner_id"]
	if field.has("follow_id"):
		var tracked = sim.units.get(field["follow_id"])
		if tracked != null and (follows_owner or tracked.is_targetable()):
			field["center"] = tracked.position
		else:
			field.erase("follow_id")
	var cooldown: float = float(field.get("pulse_left", interval)) - sim.tick_delta
	field["pulse_left"] = cooldown
	if cooldown > 0.00001:
		return
	field["pulse_left"] = cooldown + interval
	var owner = sim.units.get(field["owner_id"])
	if owner == null:
		return
	var room: bool = field["kind"] == "time_room"
	var center: Vector2 = field["center"]
	if room:
		field["pulse_index"] = int(field.get("pulse_index", 0)) + 1
	for enemy in sim.enemy_on_field_units(field["side"]):
		var reach: float = float(field["radius"]) + (0.0 if room else enemy.radius)
		if enemy.is_targetable() and enemy.position.distance_to(center) <= reach:
			sim.apply_hit(owner, enemy, field["move_id"], true, -1, scale, false, String(field.get("cast_id", "")), Vector2.ZERO,
				follows_owner or field["kind"] in ["fire_vortex", "ember_pool", "time_room"])
	sim._process_faints()


static func in_own_time_room(sim, caster) -> bool:
	for field in sim.field_zones:
		if field["kind"] == "time_room" and field["owner_id"] == caster.id and caster.position.distance_to(field["center"]) <= float(field["radius"]):
			return true
	return false


static func _field_zone_at(sim, unit) -> Dictionary:
	if unit == null:
		return {}
	for i in range(sim.field_zones.size() - 1, -1, -1):
		var z: Dictionary = sim.field_zones[i]
		if z["kind"] not in ["fire_vortex", "ember_pool"] and unit.position.distance_to(z["center"]) <= float(z["radius"]):
			return z
	return {}


static func field_at(sim, unit) -> String:
	return String(_field_zone_at(sim, unit).get("kind", ""))


static func speed_mult(sim, unit) -> float:
	for field in sim.field_zones:
		if field["kind"] in ["sand_trap", "mudflat"] and not sim.same_team(unit.side, field["side"]) \
				and unit.position.distance_to(field["center"]) <= float(field["radius"]) + unit.radius:
			return 0.70 if field["kind"] == "mudflat" else 0.63
	return 1.15 if field_at(sim, unit) == "water" and unit.has_type("water") else 1.0


static func _room_shift(sim, field: Dictionary) -> float:
	if field.get("kind") != "time_room":
		return 0.0
	return clampf(float(sim.config.move(String(field.get("move_id", ""))).get("field_cooldown_shift", 0.0)), 0.0, 0.8)


static func cooldown_time_multiplier(sim, unit) -> float:
	for i in range(sim.field_zones.size() - 1, -1, -1):
		var field: Dictionary = sim.field_zones[i]
		var shift := _room_shift(sim, field)
		if shift > 0.0 and unit.position.distance_to(field["center"]) <= float(field["radius"]):
			return 1.0 - shift if sim.same_team(field["side"], unit.side) else 1.0 + shift
	return 1.0


static func action_interval_mult(sim, unit) -> float:
	var field := _field_zone_at(sim, unit)
	if field.get("kind") != "time_room" or _room_shift(sim, field) > 0.0:
		return 1.0
	return 0.78 if unit.speed <= TIME_ROOM_SPEED else 1.22


static func attack_mult(sim, attacker, move_type: String) -> float:
	var kind := field_at(sim, attacker)
	if kind == "electric" and move_type == "electric": return 1.2
	if kind == "lava" and move_type == "fire": return 1.18
	if kind == "mist" and move_type == "psychic": return 1.18
	return 1.0


static func defense_mult(sim, target) -> float:
	return 0.85 if field_at(sim, target) == "rock" and target.has_type("rock") else 1.0


static func status_duration_mult(sim, target, status_id: String) -> float:
	var kind := field_at(sim, target)
	if kind == "water" and target.has_type("water") and status_id == "burn": return 0.5
	if kind == "rock" and target.has_type("rock") and ["stun", "freeze", "sleep", "paralysis"].has(status_id): return 0.7
	return 1.0


static func target_penalty(sim, target, reacquiring: bool) -> float:
	var penalty := 0.5 if reacquiring and field_at(sim, target) == "mist" else 0.0
	for e in sim.ultimate_effects:
		if String(e["pattern"]) == "clones" and String(e["owner_id"]) == target.id:
			penalty += 0.65
	return penalty


static func restore_fields(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for item in raw:
			if item is Dictionary and FIELD_COLORS.has(String(item.get("kind", ""))):
				var e: Dictionary = item.duplicate()
				e["center"] = EffectGeometry.vec(e.get("center"))
				for key in ["crosswind_axis", "ridge_point"]:
					if e.has(key):
						e[key] = EffectGeometry.vec(e[key])
				out.append(e)
	return out
