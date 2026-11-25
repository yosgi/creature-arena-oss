extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SENSE := "johto_lugia_extrasensory"
const TAIL := "johto_lugia_dragon_tail"
const AERO := "johto_lugia_aeroblast"

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("lugia") == "legendary" and not content.starter_families.has("lugia"), "Lugia is a legendary unlock")
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["lugia", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 24916, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
	var bird = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	freeze_position(bird, Vector2(220, 455))
	freeze_position(rival, Vector2(220, 270))
	rival.max_hp = 5000
	rival.hp = 5000
	check(bird.type == "psychic" and bird.secondary_type == "flying" and bird.role == "defender" and bird.move_ids == [SENSE, TAIL], "Lugia uses its Psychic/Flying defender kit")
	check(is_equal_approx(sim.damage_taken_mult(bird, rival), .76), "Multiscale reduces direct damage at full HP")
	check(sim.apply_hit(rival, bird, TAIL) > 0 and is_equal_approx(sim.damage_taken_mult(bird, rival), 1.0), "the next hit after leaving full HP loses Multiscale")
	sim.heal_unit(bird, bird.max_hp, bird.id, "")
	var resumed = BattleSim.new(cfg, 24916, {}, match_spec)
	resumed.load_snapshot(sim.snapshot("player"))
	check(is_equal_approx(resumed.damage_taken_mult(resumed.get_active_unit("player")), .76), "healing to full restores Multiscale through a snapshot")

	rival.type = "dark"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(bird, rival, SENSE) == 0 and not rival.has_status("quashed"), "Protect blocks Extrasensory and its cadence effect")
	sim.remove_status(rival, "protect", "test")
	rival.type = "normal"
	sim.apply_hit(bird, rival, SENSE)
	check(rival.has_status("quashed"), "a distant damaging Extrasensory slows the enemy attack cadence")
	rival.position = Vector2(220, 405)
	sim.apply_hit(bird, rival, TAIL)
	check(rival.identity_state.get("motion", {}).get("kind") == "knockback", "Dragon Tail pushes back an attacker at close range")
	rival.identity_state["motion"] = {}

	var aim := Vector2(220, 245)
	rival.position = aim
	bird.signature_charge = 1.0
	var card: Dictionary = sim.rules.find_signature_card("player", bird.id)
	check(not card.is_empty() and sim.play_card("player", str(card.get("card_id", "")), {"point": aim}), "Aeroblast begins through the signature card")
	for i in 57:
		sim.step()
	var first := pulses(sim)
	check(first.size() == 1 and first[0].hit_ids.has(rival.id) and bird.state == "channeling", "the first sustained pulse hits down the original lane")
	rival.position = Vector2(315, 245)
	for i in 18:
		sim.step()
	var second := pulses(sim)
	check(second.size() == 1 and second[0].hit_ids.is_empty(), "a lateral dodge avoids the next pulse")
	check(sim.apply_status(bird, "stun", 1.1, rival.id), "hard control can land during the sustained beam")
	for i in 44:
		sim.step()
	var interrupted := false
	for event in sim.drain_events():
		if event.type == "ultimate_pattern_interrupted" and event.move_id == AERO:
			interrupted = true
		elif event.type == "ultimate_pulse" and event.move_id == AERO:
			check(false, "no further pulses after the interruption")
	check(interrupted and sim.ultimate_effects.is_empty(), "stun terminates the active Aeroblast")

	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.hp -= 42
	var hp: int = ally.hp
	sim.summon_partner("player", bird.id, 5.0)
	check(ally.hp == hp + roundi(float(ally.max_hp) * .065) and is_equal_approx(ally.shield_reduction, .18) and not rival.has_shield(), "Recover heals and shields the weakest active ally only")

	if failures == 0:
		print("PASS test_johto_lugia")
	quit(failures)


func freeze_position(unit, point: Vector2) -> void:
	unit.position = point
	unit.state = "idle"
	unit.speed = 0
	unit.action_cooldown = 120.0


func pulses(sim) -> Array:
	var found := []
	for event in sim.drain_events():
		if event.type == "ultimate_pulse" and event.move_id == AERO:
			found.append(event)
	return found
