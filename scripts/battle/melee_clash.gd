extends RefCounted

# Melee reach, and clashes: two units that strike each other at the same moment exchange a few beats before one wins.
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const TIME_EPSILON := 0.000001

# Melee may still connect slightly beyond its range because the target can move during the windup.
const MELEE_REACH_TOLERANCE := 1.5
const MELEE_CLASH_COOLDOWN := "@melee_clash"
const CLASH_DAMAGE_MULTIPLIER := 1.5
const MELEE_CLASH_BEAT_SECONDS := 0.17
const MELEE_CLASH_BEATS := 3
const CLASH_FINISH_SECONDS := 0.49


static func is_heavy_melee(sim, move: Dictionary) -> bool:
	var tuning: Dictionary = sim.config.section("combat").get("melee_exchange", {})
	return sim.mode == "1v1" and String(move.get("kind", "")) == "melee" and float(move.get("power", 0.0)) >= float(tuning.get("heavy_power", INF)) \
		and float(move.get("windup", 0.0)) >= 0.22


static func melee_clash_available(first, second) -> bool:
	return not first.identity_state["icd"].has(MELEE_CLASH_COOLDOWN) and not second.identity_state["icd"].has(MELEE_CLASH_COOLDOWN)


static func is_close_melee_duel(sim, u, rival) -> bool:
	return sim.mode == "1v1" and not u.is_partner and not rival.is_partner \
		and u.move_style in ["melee", "tank"] and rival.move_style in ["melee", "tank"]


static func melee_reach(move: Dictionary) -> float:
	return float(move.get("range", 0.0)) * MELEE_REACH_TOLERANCE


# Use the same reach and shape that the normal melee hit uses.
static func melee_reaches(sim, attacker, defender, move_id: String, move: Dictionary, facing: Vector2) -> bool:
	var profile: Dictionary = sim.config.attack_pattern(attacker.form_id, move_id)
	if profile.is_empty():
		var gap: float = attacker.position.distance_to(defender.position) - attacker.radius - defender.radius
		return gap <= melee_reach(move)
	if profile.get("kind") not in AttackPatterns.CONTACT:
		return false
	var area := AttackPatterns.area(attacker.position, facing, attacker.radius, move, profile)
	return sim.telegraph_depth(area, defender.position, defender.radius) > 0.0


static func try_melee_clash(sim, u, move: Dictionary) -> bool:
	if u.state != "attacking" or sim.is_incapacitated(u):
		return false
	var rival = sim.units.get(u.target_id)
	if rival == null or rival.state != "attacking" or rival.target_id != u.id or sim.same_team(u.side, rival.side) or not is_close_melee_duel(sim, u, rival):
		return false
	if not u.is_targetable() or not rival.is_targetable() or sim.is_protected(u) or sim.is_protected(rival) or sim.is_incapacitated(rival):
		return false
	var tuning: Dictionary = sim.config.section("combat").get("melee_exchange", {})
	if rival.action_time_left > float(tuning.get("clash_window", 0.10)) + TIME_EPSILON:
		return false
	var reply: Dictionary = sim.config.move(rival.current_move_id)
	var min_power := float(tuning.get("clash_power", INF))
	if String(reply.get("kind", "")) != "melee" or minf(float(move.get("power", 0.0)), float(reply.get("power", 0.0))) < min_power:
		return false
	var first_timers: Dictionary = u.identity_state["icd"]
	var reply_timers: Dictionary = rival.identity_state["icd"]
	if not melee_clash_available(u, rival):
		return false
	if not melee_reaches(sim, u, rival, u.current_move_id, move, u.facing) \
			or not melee_reaches(sim, rival, u, rival.current_move_id, reply, rival.facing):
		return false
	var first_move: String = u.current_move_id
	var reply_move: String = rival.current_move_id
	var between: Vector2 = rival.position - u.position
	var dir := between.normalized() if between.length_squared() > TIME_EPSILON else Vector2.RIGHT
	var contact: Vector2 = u.position.lerp(rival.position, u.radius / maxf(1.0, u.radius + rival.radius))
	var hold := MELEE_CLASH_BEAT_SECONDS * MELEE_CLASH_BEATS
	var cooldown := float(tuning.get("clash_cooldown", 3.5))
	first_timers[MELEE_CLASH_COOLDOWN] = cooldown
	reply_timers[MELEE_CLASH_COOLDOWN] = cooldown
	sim._begin_recovery(u, hold)
	sim._begin_recovery(rival, hold)
	var clash := {"clash_id": "blade:%s:%d" % [u.id, sim.tick], "unit_id": u.id, "side": u.side, "target_id": rival.id,
		"move_id": first_move, "reply_move_id": reply_move, "position": contact, "direction": dir, "hold": hold,
		"beat_seconds": MELEE_CLASH_BEAT_SECONDS}
	start_battle_clash(sim, clash, "melee")
	return true


static func is_clashing(sim, unit_id: String) -> bool:
	for clash: Dictionary in sim.battle_clashes:
		if unit_id == clash["unit_id"] or unit_id == clash["target_id"]:
			return true
	return false


static func start_battle_clash(sim, clash: Dictionary, kind: String) -> void:
	clash["kind"] = kind
	clash["age"] = 0.0
	clash["beat"] = 1
	sim.battle_clashes.append(clash)
	sim._emit(kind + "_clash", clash)


static func clash_strike_scale(sim, unit, move_id: String, pulse: int) -> float:
	var move: Dictionary = sim.config.move(move_id)
	if move.get("kind") == "signature":
		var base := UltimatePatterns.base_damage_scale(move)
		if base > 0.0:
			return base
		return UltimatePatterns.pulse_damage_scale(move, {"pattern": move.get("ultimate_pattern", "")}, pulse, 0.0)
	var profile: Dictionary = sim.config.attack_pattern(unit.form_id, move_id)
	return float(profile.get("scale", 1.0))


static func update_battle_clashes(sim) -> void:
	for i in range(sim.battle_clashes.size() - 1, -1, -1):
		var clash: Dictionary = sim.battle_clashes[i]
		var first = sim.units.get(String(clash["unit_id"]))
		var reply = sim.units.get(String(clash["target_id"]))
		var interrupted := not _clash_fighter_ready(sim, first) or not _clash_fighter_ready(sim, reply)
		clash["age"] = float(clash["age"]) + sim.tick_delta
		if not interrupted and float(clash["age"]) + TIME_EPSILON < float(clash["hold"]):
			if clash["kind"] == "beam" and float(clash["age"]) >= float(clash["beat"]) * 0.96 \
					and float(clash["hold"]) - float(clash["age"]) > 0.38:
				clash["beat"] = int(clash["beat"]) + 1
				sim._emit("beam_clash_surge", clash)
			if clash["kind"] == "melee" and int(clash["beat"]) < MELEE_CLASH_BEATS \
					and float(clash["age"]) + TIME_EPSILON >= float(clash["beat"]) * MELEE_CLASH_BEAT_SECONDS:
				clash["beat"] = int(clash["beat"]) + 1
				sim._emit("melee_clash_beat", clash)
			continue
		sim.battle_clashes.remove_at(i)
		var clash_id: String = clash["clash_id"]
		for index in range(sim.ultimate_effects.size() - 1, -1, -1):
			if sim.ultimate_effects[index].get("clash_id") == clash_id:
				sim.ultimate_effects.remove_at(index)
		for fighter in [first, reply]:
			if fighter != null and fighter.is_on_field() and fighter.is_alive() and fighter.current_move_id.is_empty():
				sim._begin_recovery(fighter, 0.08 if interrupted else CLASH_FINISH_SECONDS)
		if interrupted:
			sim._emit("battle_clash_cancelled", clash)
		else:
			_resolve_battle_clash(sim, clash, first, reply)


static func _clash_fighter_ready(sim, unit) -> bool:
	return unit != null and unit.is_targetable() and not sim.is_incapacitated(unit) and not sim.is_held_by_toss(unit.id)


static func _resolve_battle_clash(sim, clash: Dictionary, first, reply) -> void:
	var first_wins: bool = sim.rng.randi_range(0, 1) == 0
	var victor = first if first_wins else reply
	var defeated = reply if first_wins else first
	var move_id := String(clash["move_id"] if first_wins else clash["reply_move_id"])
	var scales: Array = clash.get("strike_scales", [])
	var scale := float(scales[0 if first_wins else 1]) if not scales.is_empty() else clash_strike_scale(sim, victor, move_id, 0)
	var direction: Vector2 = victor.position.direction_to(defeated.position)
	if direction.is_zero_approx():
		direction = Vector2(clash["direction"]) * (1.0 if first_wins else -1.0)
	var damage: int = sim.apply_hit(victor, defeated, move_id, true, -1, scale * CLASH_DAMAGE_MULTIPLIER,
		false, "", direction, false, String(clash["kind"]) + "_clash_finish")
	var result := clash.duplicate()
	result.merge({"winner_id": victor.id, "loser_id": defeated.id, "winner_move_id": move_id, "amount": damage,
		"damage_multiplier": CLASH_DAMAGE_MULTIPLIER, "finish_direction": direction, "pose_seconds": CLASH_FINISH_SECONDS})
	sim._emit("battle_clash_resolved", result)
	if damage > 0 and defeated.is_alive() and defeated.current_move_id.is_empty():
		sim.identity.push(sim, defeated, victor, direction, 30.0 if clash["kind"] == "melee" else 42.0, 0.24, "clash_recoil")
	UnitRotation.process_faints(sim)
