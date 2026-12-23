extends SceneTree

# Shared base of the battle rule suites: check bookkeeping, quiet configs, stepping and event lookup.
# Every drained event is validated against EVENT_FIELDS, so each suite also guards the event contract.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Serde := preload("res://scripts/net/serde.gd")
# Event contract: type -> required fields. type, time and tick are checked separately.
const EVENT_FIELDS := {
	"battle_started": [],
	"unit_spawned": ["unit_id", "side", "creature_id", "position"],
	"ai_state_changed": ["unit_id", "state", "target_id"],
	"attack_started": ["unit_id", "target_id", "move_id", "windup"],
	"dash_started": ["unit_id", "side", "move_id", "position", "direction"],
	"projectile_dodged": ["unit_id", "side", "move_id", "position", "direction"],
	"dash_missed": ["unit_id", "side", "target_id", "move_id", "position", "direction"],
	"melee_missed": ["unit_id", "side", "target_id", "move_id", "position"],
	"melee_clash": ["unit_id", "side", "target_id", "move_id", "reply_move_id", "position", "direction", "hold"],
	"projectile_launched": ["projectile_id", "unit_id", "target_id", "move_id", "from", "to", "velocity", "side"],
	"projectile_ended": ["projectile_id", "move_id", "position", "hit", "reason", "unit_id"],
	"projectile_clash": ["move_id", "reply_move_id", "position", "heavy"],
	"projectile_ricochet": ["move_id", "side", "position"],
	"projectile_split": ["move_id", "side", "position", "direction"],
	"projectile_deflected": ["projectile_id", "move_id", "reply_move_id", "unit_id", "side", "position", "direction"],
	"beam_clash": ["move_id", "reply_move_id", "position", "direction", "hold"],
	"melee_clash_beat": ["clash_id", "unit_id", "target_id", "beat", "hold"],
	"beam_clash_surge": ["clash_id", "unit_id", "target_id", "beat", "hold"],
	"battle_clash_resolved": ["clash_id", "winner_id", "loser_id", "winner_move_id", "amount", "damage_multiplier"],
	"battle_clash_cancelled": ["clash_id", "unit_id", "target_id", "kind"],
	"pressure_shot_bent": ["move_id", "side", "position", "previous_direction", "direction"],
	"skill_dodge_confirmed": ["move_id", "unit_id", "side", "position", "landing", "direction", "reply_move_id"],
	"projectile_returning": ["move_id", "unit_id", "side", "position", "direction"],
	"defense_transferred": ["move_id", "unit_id", "target_id", "side"],
	"defense_gain": ["move_id", "unit_id", "side", "stages"],
	"flame_pounce_landed": ["move_id", "unit_id", "side", "position", "direction", "hit"],
	"projectile_cut": ["unit_id", "side", "move_id", "position", "direction", "count"],
	"attack_pattern_warning": ["id", "unit_id", "side", "move_id", "pattern", "shape", "windup"],
	"attack_pattern_resolved": ["unit_id", "side", "move_id", "pattern", "shape"],
	"regular_effect_started": ["unit_id", "side", "move_id", "pattern"],
	"attack_pattern_cancelled": ["id", "unit_id", "side"],
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier", "shielded"],
	"heal": ["unit_id", "amount", "hp", "max_hp", "source_id", "move_id"],
	"unit_fainted": ["unit_id", "side"],
	"unit_swapped": ["side", "out_id", "in_id", "forced"],
	"terrain_changed": ["terrain", "duration", "by_side", "by_unit"],
	"terrain_expired": ["terrain"],
	"battle_ended": ["winner", "reason"],
	"pokeballs_changed": ["side", "pokeballs", "delta", "reason"],
	"card_drawn": ["side", "card", "reason"],
	"signature_ready": ["side", "unit_id", "card"],
	"card_played": ["side", "card_id", "def_id", "kind", "arg", "unit_id", "target", "cost", "auto"],
	"card_rejected": ["side", "card_id", "reason"],
	"shield_applied": ["unit_id", "side", "duration", "reduction"],
	"shield_expired": ["unit_id", "side"],
	"signature_telegraph": ["telegraph_id", "unit_id", "side", "move_id", "shape", "center", "origin", "direction", "radius", "length", "width", "windup"],
	"signature_resolved": ["telegraph_id", "unit_id", "side", "move_id", "hit_ids"],
	"signature_cancelled": ["telegraph_id", "unit_id", "side", "reason"],
	"partner_summoned": ["side", "unit_id", "duration"],
	"partner_skill_used": ["side", "unit_id", "move_id", "target_id", "position"],
	"partner_support_triggered": ["side", "unit_id", "profile_id", "target_id", "position"],
	"partner_returned": ["side", "unit_id", "reason"],
	"evolved": ["side", "unit_id", "stage", "max_stage", "name_key", "auto_signature_unlocked", "max_hp", "hp"],
	"status_applied": ["unit_id", "side", "status", "duration", "source_id"],
	"status_expired": ["unit_id", "side", "status"],
	"skill_used": ["unit_id", "side", "move_id", "kind", "target_id"],
	"barrel_warning": ["barrel_id", "position", "land_in"],
	"barrel_landed": ["barrel_id", "position", "hp"],
	"barrel_damaged": ["barrel_id", "hp", "max_hp", "amount", "source_id", "side"],
	"barrel_broken": ["barrel_id", "position", "side", "reward_kind", "amount"],
	"card_recycled": ["side", "card_id", "def_id", "reason", "refund"],
	"status_stacks_changed": ["unit_id", "side", "status", "stacks", "duration", "source_id", "move_id"],
	"protect_blocked": ["unit_id", "side", "source_id", "move_id"],
	"status_no_effect": ["unit_id", "side", "status", "source_id", "move_id"],  # type immunity
	# Identity and role AI
	"identity_proc": ["unit_id", "side", "family", "form", "identity_key", "rule_id", "effects", "target_id", "position", "vfx", "sfx"],
	"zone_spawned": ["zone_id", "def_id", "unit_id", "side", "position", "radius", "duration", "affects", "vfx"],
	"zone_expired": ["zone_id", "def_id", "unit_id", "side", "position", "reason"],
	"knockback": ["unit_id", "side", "source_id", "from", "to", "distance", "duration", "kind"],
	"blink": ["unit_id", "side", "from", "to", "mode"],
	"ai_decision": ["unit_id", "side", "decision", "target_id"],
	# Ultimate patterns and fields, covered in test_ultimate_patterns.gd
	"ultimate_pattern_started": ["pattern", "unit_id", "side", "move_id", "center", "duration"],
	"ultimate_pulse": ["pattern", "unit_id", "side", "move_id", "center", "origin", "radius", "direction", "length", "width", "line", "pulse", "hit_ids"],
	"ultimate_pattern_interrupted": ["unit_id", "move_id", "pattern"],
	"field_zone_started": ["kind", "owner_id", "side", "center", "radius", "time_left", "duration"],
	"field_chain": ["from", "to", "move_id"],
	"clone_intercept": ["unit_id", "side", "move_id", "charges"],
}

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _current_test: String = ""


func _run(name: String, fn: Callable) -> void:
	_current_test = name
	var before := _failures.size()
	fn.call()
	print("%s %s" % ["ok  " if _failures.size() == before else "FAIL", name])


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current_test, msg])
	return cond


func _cfg(mutate: Callable = Callable()):
	var d: Dictionary = _base.duplicate(true)
	if mutate.is_valid():
		mutate.call(d)
	return BattleConfig.from_dict(d)


func _new_sim(rng_seed: int = 1, mutate: Callable = Callable(), tactics: bool = false):
	var sim = BattleSim.new(_cfg(mutate), rng_seed)
	sim.set_tactics_enabled("opponent", tactics)
	return sim


# Stops natural resources, charge and barrels so a test controls every change.
func _quiet(d: Dictionary) -> void:
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	(res["pokeballs"] as Dictionary)["on_damage_taken_per_hp_ratio"] = 0.0
	# Fixed actions removed resources.draw; writing to a missing key would abort this override.
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
		(res["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0


func _drain(sim) -> Array:
	var evs: Array = sim.drain_events()
	for ev in evs:
		_validate_event(sim, ev)
	return evs


# Override to add suite-specific rules, and call super first.
func _validate_event(sim, ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if not EVENT_FIELDS.has(type):
		_check(false, "unknown event type %s" % type)
		return
	if typeof(ev.get("time")) != TYPE_FLOAT:
		_check(false, "%s missing float time" % type)
	if typeof(ev.get("tick")) != TYPE_INT or int(ev["tick"]) < 0 or int(ev["tick"]) > sim.tick:
		_check(false, "%s bad tick %s (sim.tick %d)" % [type, str(ev.get("tick")), sim.tick])
	elif absf(float(ev["time"]) - float(ev["tick"]) / float(sim.tick_rate)) > 0.0001:
		_check(false, "%s time/tick mismatch" % type)
	for field in EVENT_FIELDS[type]:
		if not ev.has(field):
			_check(false, "%s missing field %s" % [type, field])


func _step_seconds(sim, seconds: float, sink: Array = []) -> void:
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		sim.step()
		sink.append_array(_drain(sim))


func _settle(sim, sink: Array = []) -> void:
	for i in 600:
		var busy := false
		for u in sim.all_on_field_units():
			if u.state == "entering":
				busy = true
		if not busy:
			return
		sim.step()
		sink.append_array(_drain(sim))


func _find(evs: Array, type: String, filter: Dictionary = {}) -> Array:
	var out: Array = []
	for ev in evs:
		if String(ev["type"]) != type:
			continue
		var ok := true
		for k in filter:
			if ev.get(k) != filter[k]:
				ok = false
				break
		if ok:
			out.append(ev)
	return out


func _index(evs: Array, type: String, filter: Dictionary = {}) -> int:
	for i in evs.size():
		var ev: Dictionary = evs[i]
		if String(ev["type"]) != type:
			continue
		var ok := true
		for k in filter:
			if ev.get(k) != filter[k]:
				ok = false
				break
		if ok:
			return i
	return -1


func _give(sim, side: String, def_id: String) -> String:
	return String(sim.rules.add_card(sim, side, def_id, "start")["card_id"])


func _immortal(sim) -> void:
	for uid in sim.units:
		sim.units[uid].max_hp = 100000
		sim.units[uid].hp = 100000


func _set_balls(sim, side: String, n: int) -> void:
	sim.rules.sides[side]["pokeballs"] = n


func _balls(sim, side: String) -> int:
	return int(sim.get_side_state(side)["pokeballs"])


func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var v := values.duplicate()
	v.sort()
	return float(v[v.size() / 2])


func _finish(suite: String) -> void:
	if _failures.is_empty():
		print("PASS %s: %d checks, 0 failures" % [suite, _passes])
		quit(0)
		return
	for failure in _failures:
		printerr("FAIL ", failure)
	printerr("%s: %d checks passed, %d FAILED" % [suite, _passes, _failures.size()])
	quit(1)
