extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 21013, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["snubbull","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var bull = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	bull.position = Vector2(220,420)
	rival.position = Vector2(220,350)
	rival.max_hp = 5000
	rival.hp = 5000
	bull.signature_charge = 1.0
	check(bull.form_id == "snubbull" and bull.type == "fairy" and sim.rules.find_signature_card("player", bull.id).is_empty(), "Snubbull banks its ultimate in the first stage")
	rival.secondary_type = "normal"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(bull, rival, bull.move_ids[1])
	check(not rival.has_status("slow"), "Protect blocks Lick and its slow")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	sim.apply_hit(bull, rival, bull.move_ids[1])
	check(rival.has_status("slow"), "Lick slows after damaging contact")
	sim.apply_hit(bull, rival, bull.move_ids[0])
	check(bull.has_status("partner_guard"), "Headbutt protects Snubbull after the setup")
	sim.remove_status(rival, "slow", "test")
	sim.evolve_unit(bull)
	check(bull.form_id == "granbull" and bull.type == "fairy" and bull.move_ids == ["johto_granbull_crunch", "johto_granbull_stomping_tantrum"], "Granbull retains Fairy typing with two new moves")
	check(sim.rules.find_signature_card("player", bull.id).get("move_id") == "johto_granbull_play_rough", "Granbull can release the charge earned as Snubbull")
	rival.position = Vector2(220,200)
	sim.identity.on_windup(sim, rival, bull.move_ids[0])
	check(not rival.has_status("attack_down_1"), "Intimidate does not cover distant attacks")
	rival.position = Vector2(220,348)
	sim.identity.on_windup(sim, rival, bull.move_ids[0])
	check(rival.has_status("attack_down_1"), "a nearby heavy windup triggers Intimidate")
	sim.apply_hit(bull, rival, bull.move_ids[0])
	check(not rival.has_status("defense_down_1"), "Crunch without a slow cannot lower Defense")
	var ai := UnitAI.new()
	var start: Vector2 = bull.position
	rival.position = Vector2(220,290)
	ai._start_attack(sim, bull, ai._target_info(sim, rival.id), bull.move_ids[1])
	for i in 32:
		ai.update(sim, bull, 1.0 / 30.0)
		if bull.current_move_id == "":
			break
	check(rival.has_status("slow") and bull.position.distance_to(start) <= 101.01, "the bounded stomp must reach its target to slow")
	sim.apply_hit(bull, rival, bull.move_ids[0])
	check(rival.has_status("defense_down_1"), "Crunch cashes in the slow")
	bull.speed = 0
	bull.action_cooldown = 120.0
	bull.state = "idle"
	var hp: int = rival.hp
	sim.start_signature(bull, bull.signature_move_id, rival.position)
	for i in 40:
		sim.step()
	check(rival.hp < hp and bull.has_status("attack_up_2") and bull.has_status("haste"), "Play Rough lands and grants its timed rage")
	sim.remove_status(rival, "slow", "test")
	sim.swap_in("player", "player_1", false)
	rival.move_cooldowns[rival.move_ids[0]] = 2.0
	rival.move_cooldowns[rival.move_ids[1]] = 1.0
	sim.summon_partner("player", bull.id, 5.0)
	check(rival.has_status("slow") and not sim.get_active_unit("player").has_status("slow"), "Scary Face slows the nearest enemy")
	check(is_equal_approx(rival.move_cooldowns[rival.move_ids[0]], 2.6) and is_equal_approx(rival.move_cooldowns[rival.move_ids[1]], 1.0), "Scary Face delays only the longest running ordinary cooldown")
	if failures == 0:
		print("PASS test_johto_snubbull")
	quit(failures)
