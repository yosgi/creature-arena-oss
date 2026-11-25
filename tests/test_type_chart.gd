extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const TYPES := ["normal", "fire", "water", "grass", "electric", "ice", "fighting", "poison",
	"ground", "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel", "fairy"]


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var failures: Array[String] = []
	var chart: Dictionary = cfg.section("type_chart")
	for attack in TYPES:
		if not chart.has(attack):
			failures.append("missing attacking type %s" % attack)
			continue
		for defend in TYPES:
			var mult: float = cfg.type_multiplier(attack, defend)
			if not (is_equal_approx(mult, 0.5) or is_equal_approx(mult, 0.75) or is_equal_approx(mult, 1.0) or is_equal_approx(mult, 2.0)):
				failures.append("bad %s -> %s: %s" % [attack, defend, mult])
	var examples := [
		["fire", "grass", 2.0], ["fire", "water", 0.75], ["fire", "normal", 1.0],
		["electric", "ground", 0.5], ["ground", "flying", 0.5],
		["normal", "ghost", 0.5], ["fighting", "ghost", 0.5],
		["psychic", "dark", 0.5], ["dragon", "fairy", 0.5], ["poison", "steel", 0.5],
		["ice", "dragon", 2.0], ["fairy", "dragon", 2.0],
	]
	for example in examples:
		if not is_equal_approx(cfg.type_multiplier(example[0], example[1]), example[2]):
			failures.append("wrong %s -> %s" % [example[0], example[1]])
	if not is_equal_approx(cfg.type_multiplier("rock", "fire", "flying"), 4.0):
		failures.append("dual weakness does not multiply to 4x")
	if not is_equal_approx(cfg.type_multiplier("grass", "grass", "poison"), 0.625):
		failures.append("dual resistance is softened after combining the types")
	if not is_equal_approx(cfg.type_multiplier("electric", "water", "ground"), 0.5):
		failures.append("the floor applies after combining a weakness with a former immunity")
	var damage_examples := [
		["rock", "fire", "", 1.3], ["rock", "fire", "flying", 1.9], ["rock", "fire", "fighting", 1.0],
		["grass", "grass", "poison", 0.625], ["electric", "water", "ground", 0.5],
	]
	for example in damage_examples:
		var actual: float = cfg.type_damage_multiplier(example[0], example[1], example[2])
		if not is_equal_approx(actual, example[3]):
			failures.append("battle type multiplier %s -> %s/%s: %s" % [example[0], example[1], example[2], actual])
	for creature in cfg.data["creatures"].values():
		if not TYPES.has(String(creature.get("type", ""))):
			failures.append("creature has unsupported primary type")
		var secondary := String(creature.get("secondary_type", ""))
		if secondary != "" and not TYPES.has(secondary):
			failures.append("creature has unsupported secondary type")
	var charizard: Dictionary = cfg.creature("charmander")
	var unit = BattleUnit.new()
	unit.setup("test", "player", 0, "charmander", charizard)
	if unit.type != "fire" or unit.secondary_type != "":
		failures.append("Charmander typing is not Fire")
	unit.apply_stage(charizard, 3)
	if unit.type != "fire" or unit.secondary_type != "flying":
		failures.append("Charizard typing is not Fire/Flying")
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_151.json"))
	for form in roster.get("forms", []):
		var family := String(form.get("family_id", ""))
		var creature: Dictionary = cfg.creature(family)
		if creature.is_empty():
			failures.append("missing family for %s" % form.get("id", ""))
			continue
		unit.apply_stage(creature, int(form.get("stage", 1)))
		if unit.type != String(form.get("type", "")) or unit.secondary_type != String(form.get("secondary_type", "")):
			failures.append("wrong typing for %s" % form.get("id", ""))
	# Reuse one attacker/target so the damage and estimates differ only by typing.
	cfg.data["damage"]["variance"] = 0.0
	cfg.data["combat"].erase("crit")
	cfg.data["moves"]["tackle"]["type"] = "rock"
	var matchup_sim = BattleSim.new(cfg, 21)
	var source = matchup_sim.get_active_unit("player")
	var defender = matchup_sim.get_active_unit("opponent")
	defender.secondary_type = ""
	defender.type = "normal"
	var neutral: float = matchup_sim.estimate_damage(source, defender, "tackle")
	defender.type = "fire"
	var single: Dictionary = matchup_sim.compute_damage(source, defender, "tackle")
	if not is_equal_approx(single["effectiveness"], 1.3) or single["amount"] != roundi(neutral * 1.3):
		failures.append("single weakness combat damage")
	defender.secondary_type = "flying"
	var dual: Dictionary = matchup_sim.compute_damage(source, defender, "tackle")
	if not is_equal_approx(dual["effectiveness"], 1.9) or dual["amount"] != roundi(neutral * 1.9) \
			or not is_equal_approx(matchup_sim.estimate_damage(source, defender, "tackle"), neutral * 1.9):
		failures.append("double weakness damage and AI estimate")
	cfg.data["moves"]["tackle"]["type"] = "normal"
	(cfg.data["moves"]["tackle"] as Dictionary).merge({"status": "burn", "duration": 2.0, "status_chance": 1.0}, true)
	var sim = BattleSim.new(cfg, 17)
	var attacker = sim.units[String(sim.active["player"])]
	var target = sim.units[String(sim.active["opponent"])]
	target.type = "ghost"
	target.secondary_type = ""
	attacker.state = "idle"
	target.state = "idle"
	var hp_before: int = target.hp
	var low: Dictionary = sim.compute_damage(attacker, target, "tackle")
	if not is_equal_approx(float(low["effectiveness"]), 0.5) 			or not is_equal_approx(sim.estimate_damage(attacker, target, "tackle"), neutral * 0.5):
		failures.append("damage and AI estimates use the same nonzero floor")
	var amount: int = sim.apply_hit(attacker, target, "tackle")
	if amount <= 0 or target.hp != hp_before - amount:
		failures.append("Normal attack must chip a Ghost target")
	if not target.has_status("burn"):
		failures.append("a resisted hit retains its status rider")
	sim.apply_status(target, "protect", 1.0, target.id)
	if sim.apply_hit(attacker, target, "tackle") != 0:
		failures.append("Protect still blocks the entire attack")
	if failures.is_empty():
		print("PASS test_type_chart: 18 types, 151 forms, dual typing, damage floor")
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL ", failure)
		quit(1)
