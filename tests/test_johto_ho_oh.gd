extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const AIR := "johto_ho_oh_air_cutter"
const FLAME := "johto_ho_oh_flamethrower"
const SACRED := "johto_ho_oh_sacred_fire"

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("ho-oh") == "legendary" and not content.starter_families.has("ho-oh"), "Ho-Oh is in the legendary unlock pool")
	var spec := {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["ho-oh", "sentret", "marill"]}, {"side": "a2", "roster": ["totodile"]},
		{"side": "b1", "roster": ["stantler"]}, {"side": "b2", "roster": ["squirtle"]}]}
	var sim = BattleSim.new(cfg, 25015, {}, spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var bird = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	var other_rival = sim.get_active_unit("b2")
	check(bird.type == "fire" and bird.secondary_type == "flying" and bird.role == "defender" and bird.move_ids == [AIR, FLAME], "Ho-Oh uses the Fire/Flying ranged defender kit")
	check(cfg.type_multiplier("rock", bird.type, bird.secondary_type) == 4.0, "Ho-Oh preserves its Rock weakness")

	bird.hp -= 60
	var hp: int = bird.hp
	sim.swap_in("a1", "a1_1", false)
	sim.summon_partner("a1", bird.id, 5.0)
	for i in 20:
		sim.step()
	check(bird.hp == hp, "returning as a partner does not trigger Regenerator")
	sim.return_partner("a1", "timeout")
	sim.swap_in("a1", bird.id, false)
	for i in 20:
		sim.step()
	check(bird.hp == hp + roundi(float(bird.max_hp) * .07), "returning as active heals a wounded Ho-Oh")
	hp = bird.hp
	sim.swap_in("a1", "a1_1", false)
	sim.swap_in("a1", bird.id, false)
	for i in 20:
		sim.step()
	check(bird.hp == hp, "immediate repeated switching does not bypass Regenerator cooldown")

	rival.max_hp = 5000
	rival.hp = 5000
	sim.apply_hit(bird, rival, FLAME)
	check(not rival.has_status("burn"), "Flamethrower alone does not burn")
	sim.apply_hit(bird, rival, AIR)
	sim.apply_hit(bird, rival, FLAME)
	check(rival.has_status("speed_down_1") and rival.has_status("burn"), "Air Cutter prepares the burn")
	sim.remove_status(rival, "burn", "test")

	var aim := Vector2(220, 340)
	bird.position = Vector2(220, 492)
	bird.action_cooldown = 120.0
	ally.position = Vector2(264, 370)
	ally.hp -= 65
	var ally_hp: int = ally.hp
	rival.position = Vector2(378, 340)
	other_rival.position = Vector2(60, 300)
	other_rival.hp -= 25
	var other_hp: int = other_rival.hp
	var rival_hp: int = rival.hp
	bird.signature_charge = 1.0
	var card: Dictionary = sim.rules.find_signature_card("a1", bird.id)
	check(not card.is_empty() and sim.play_card("a1", str(card.get("card_id", "")), {"point": aim}), "Sacred Fire can be aimed through the signature card")
	for i in 39:
		sim.step()
	check(ally.hp == ally_hp and rival.hp == rival_hp, "the opening flare does not heal and the outside rival avoids it")

	var resumed = BattleSim.new(cfg, 25015, {}, spec)
	resumed.load_snapshot(sim.snapshot("a1"))
	bird = resumed.get_active_unit("a1")
	ally = resumed.get_active_unit("a2")
	rival = resumed.get_active_unit("b1")
	other_rival = resumed.get_active_unit("b2")
	for unit in [bird, ally, rival, other_rival]:
		unit.speed = 0
		unit.action_cooldown = 120.0
	rival.position = aim
	for i in 47:
		resumed.step()
	check(rival.hp < rival_hp and rival.has_status("burn"), "the delayed pulse damages and burns a rival in the original area")
	check(ally.hp == ally_hp + roundi(float(ally.max_hp) * .075) and bird.hp == hp and other_rival.hp == other_hp, "the delayed pulse heals only living allies inside its circle")
	check(resumed.field_zones.is_empty(), "the restorative fire leaves no harmful lava field")

	resumed.swap_in("a1", "a1_1", false)
	resumed.apply_status(ally, "heal_block", 4.0, rival.id)
	ally_hp = ally.hp
	resumed.summon_partner("a1", bird.id, 5.0)
	check(not ally.has_status("heal_block") and ally.hp == ally_hp + roundi(float(ally.max_hp) * .07), "Life Dew clears the weakest ally's Heal Block before healing")
	if failures == 0:
		print("PASS test_johto_ho_oh")
	quit(failures)
