extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 19406, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["wooper","mareep","sentret"]},
		{"side":"opponent","roster":["charmander","squirtle","rattata"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var marsh = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	marsh.position = Vector2(132,395)
	rival.position = Vector2(257,395)
	rival.max_hp = 5000
	rival.hp = 5000
	check(marsh.type == "water" and marsh.secondary_type == "ground", "Wooper is the Water/Ground form")
	check(cfg.type_multiplier("electric", marsh.type, marsh.secondary_type) == 0.5 and cfg.type_multiplier("grass", marsh.type, marsh.secondary_type) == 4.0, "dual typing keeps strong Grass weakness and limits Electric damage to the floor")
	sim.apply_hit(marsh, rival, marsh.move_ids[1])
	check(not marsh.has_status("partner_guard"), "Aqua Tail alone does not protect Wooper")
	sim.apply_hit(marsh, rival, marsh.move_ids[0])
	sim.apply_hit(marsh, rival, marsh.move_ids[1])
	check(rival.has_status("slow") and marsh.has_status("partner_guard"), "Aqua Tail protects when hitting a target slowed by mud")
	marsh.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", marsh.id).is_empty(), "Wooper banks ultimate charge")
	sim.evolve_unit(marsh)
	check(marsh.form_id == "quagsire" and sim.rules.find_signature_card("player", marsh.id).get("move_id") == "johto_quagsire_earth_power", "Quagsire unlocks Earth Power")
	marsh.current_move_id = marsh.move_ids[0]
	marsh.target_id = rival.id
	sim.resolve_attack(marsh)
	check(sim.projectiles.size() == 2, "Muddy Water sends two waves")
	sim.projectiles.clear()
	marsh.move_cooldowns[marsh.move_ids[0]] = 3.03
	marsh.current_move_id = marsh.move_ids[1]
	sim.resolve_attack(marsh)
	check(marsh.has_status("fortify") and marsh.has_status("crit_guard") and is_equal_approx(float(marsh.move_cooldowns[marsh.move_ids[0]]), 2.23), "Amnesia protects and refunds part of Muddy Water")
	sim.drain_events()
	sim.apply_hit(marsh, rival, marsh.move_ids[0])
	var counter := false
	for event in sim.drain_events():
		counter = counter or (event.type == "damage" and event.get("move_id") == "identity:wooper:quagsire_silt_counter")
	check(counter, "a muddy wave deals its Ground follow-up during Amnesia")
	marsh.speed = 0
	marsh.state = "idle"
	sim.start_signature(marsh, marsh.signature_move_id, rival.position)
	var points: Array[Vector2] = []
	for i in 135:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == marsh.signature_move_id:
				points.append(event.center)
	check(points.size() == 5 and points[0].x < points[2].x and points[2].x < points[4].x, "Earth Power erupts five times along the aimed direction")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.apply_status(ally, "attack_up_1", 6.0, ally.id)
	sim.apply_status(rival, "attack_up_1", 6.0, rival.id)
	sim.apply_status(rival, "crit_up_2", 6.0, rival.id)
	sim.apply_status(rival, "attack_down_1", 6.0, ally.id)
	sim.apply_status(rival, "partner_speed", 6.0, rival.id)
	sim.apply_shield(rival, 2.0, 0.4)
	sim.summon_partner("player", marsh.id, 5.0)
	check(not rival.has_status("attack_up_1") and not rival.has_status("crit_up_2"), "Haze clears positive stat stages")
	check(rival.has_status("attack_down_1") and rival.has_status("partner_speed") and rival.has_shield() and ally.has_status("attack_up_1"), "Haze leaves debuffs, flat speed, shields, and allied buffs intact")
	if failures == 0:
		print("PASS test_johto_wooper")
	quit(failures)
