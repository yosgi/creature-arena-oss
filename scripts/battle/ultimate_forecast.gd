extends RefCounted

# When an ultimate that has begun will first hurt a creature. Many ultimates do no damage when their warning ends: a wave
# runs outwards, a charge crosses the field, fists fall one after the other. So the real rules (SignatureMoves and
# UltimatePatterns) run ahead here on a small copy of the field that holds only the caster and the creature. Nothing of
# the battle is read twice or written: no random numbers, no events.
const SignatureMoves := preload("res://scripts/battle/signature_moves.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const DamageRules := preload("res://scripts/battle/damage_rules.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const HORIZON := 4.0


# {left, scale}: seconds until the first hit if both stay where they are, and its share of the move's full damage.
# {} when it will not hit. cast: an entry of sim.telegraphs without a pattern, or of sim.ultimate_effects.
static func first_hit(sim, cast: Dictionary, target) -> Dictionary:
	var caster = sim.units.get(String(cast.get("unit_id", cast.get("owner_id", ""))))
	if caster == null or not caster.is_alive():
		return {}
	var ghost := Ghost.new()
	ghost.config = sim.config
	ghost.arena = sim.arena
	ghost.tick_delta = sim.tick_delta
	ghost.barrels = sim.barrels.duplicate(true)
	ghost.projectiles = []
	ghost.caster = _copy(caster)
	ghost.target = _copy(target)
	ghost.units = {caster.id: ghost.caster, target.id: ghost.target}
	var wait := 0.0
	if cast.has("time_left"):
		wait = float(cast["time_left"])
		SignatureMoves.resolve_signature(ghost, cast.duplicate(true))
	else:
		ghost.ultimate_effects = [cast.duplicate(true)]
	var age := 0.0
	while ghost.hit.is_empty() and not ghost.ultimate_effects.is_empty() and wait + age < HORIZON:
		age += sim.tick_delta
		UltimatePatterns.tick(ghost)
	if ghost.hit.is_empty():
		return {}
	return {"left": wait + age + float(ghost.hit["later"]), "scale": float(ghost.hit["scale"])}


static func _copy(unit):
	var out = BattleUnit.new()
	for p in unit.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out.set(p["name"], unit.get(p["name"]))
	return out


# What the ultimate rules ask of a simulation, for two creatures.
class Ghost extends RefCounted:
	var config
	var arena
	var identity := Silent.new()
	var _unit_ai := Silent.new()
	var tick_delta := 0.0
	var tick := 1       # never a whole second: burns and healing of a field are no hits
	var tick_rate := 30
	var is_over := false
	var training_mode := true
	var units := {}
	var sides: Array = []
	var teams := {}
	var guests := {}
	var barrels: Array = []
	var projectiles: Array = []
	var telegraphs: Array = []
	var field_zones: Array = []
	var ultimate_effects: Array = []
	var story = null
	var caster
	var target
	var hit := {}

	func enemy_on_field_units(side: String) -> Array:
		return [target] if side == caster.side else [caster]

	func all_on_field_units() -> Array:
		return [caster, target]

	func targetable_enemies(side: String) -> Array:
		return enemy_on_field_units(side).filter(func(u): return u.is_targetable())

	func allied_on_field_units(_side: String) -> Array:
		return []

	func same_team(a: String, b: String) -> bool:
		return a == b

	func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
		return SignatureMoves.telegraph_depth(tele, pos, r)

	func apply_hit(from, to, _move_id: String, _defer := false, _partner := -1, scale := 1.0, _chain := true, _cast := "", _incoming := Vector2.ZERO,
			periodic := false, _style := "") -> int:
		if to == target and from == caster and hit.is_empty() and scale > 0.0 and not periodic:
			hit = {"scale": scale, "later": 0.0}
		return 0

	# A shot that flies straight: the time it needs to where the creature stands.
	func _launch_projectile(from, aim: Vector2, _spread := Vector2.ZERO, _barrel := "", _move_id := "", move := {}, _angle := 0.0, scale := 1.0,
			radius := 0.0, _cast := "", _shot := {}, start: Variant = null) -> void:
		var origin: Vector2 = start if start is Vector2 else from.position
		var way: Vector2 = origin.direction_to(aim)
		var along: float = maxf(0.0, (target.position - origin).dot(way))
		var width := maxf(radius, float(move.get("projectile_radius", 0.0)))
		if hit.is_empty() and target.position.distance_to(origin + way * along) <= width + target.radius:
			hit = {"scale": scale, "later": maxf(0.0, along - target.radius - width) / maxf(1.0, float(move.get("projectile_speed", 300.0)))}

	func set_unit_state(u, state: String, _target_id := "") -> void:
		u.state = state

	func is_incapacitated(u) -> bool:
		return u.state == "stunned"

	func barrel_radius() -> float:
		return config.get_float("barrels", "radius", 0.0)

	func effective_speed(u) -> float:
		return u.speed

	func is_protected(_u) -> bool:
		return false

	func is_held_by_toss(_id: String) -> bool:
		return false

	func barrel_damage(_u, _move_id: String) -> int:
		return 0

	func damage_barrel(_barrel, _amount, _u) -> void:
		pass

	func heal_unit(_u, _amount, _source := "", _move := "", _periodic := false) -> int:
		return 0

	func apply_status(_u, _status, _seconds := 0.0, _source := "", _move := "") -> bool:
		return false

	func apply_shield(_u, _seconds, _share, _move := "") -> void:
		pass

	func arm_move_followup(_u, _move) -> void:
		pass

	func cancel_signature(_u, _why) -> void:
		pass

	func cancel_dash(_u) -> void:
		pass

	func _begin_recovery(_u, _seconds) -> void:
		pass

	func bend_light_shot(_shot, _away, _kind, _move, _side) -> void:
		pass

	func emit_event(_type, _data := {}) -> void:
		pass

	func _emit(_type, _data := {}) -> void:
		pass

	func _process_faints() -> void:
		pass


class Silent extends RefCounted:
	func on_signature_hit(_sim, _a, _b, _move) -> void:
		pass

	func on_cast(_sim, _u, _move) -> void:
		pass

	func push(_sim, _u, _by, _axis, _gap, _seconds, _why) -> void:
		pass

	func is_displaced(_u) -> bool:
		return false

	func can_self_move(_sim, _u) -> bool:
		return true

	func note_beam_passed(_sim, _u, _lane) -> void:
		pass
