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
	var sim = BattleSim.new(cfg, 22913, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["houndour","marill","sentret"]},
		{"side":"a2","team":"A","roster":["pikachu","sentret","marill"]},
		{"side":"b1","team":"B","roster":["charmander","geodude","squirtle"]},
		{"side":"b2","team":"B","roster":["bulbasaur","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var dog = sim.get_active_unit("a1")
	var friend = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	dog.position = Vector2(220,420)
	friend.position = Vector2(286,420)
	rival.position = Vector2(220,275)
	sim.get_active_unit("b2").position = Vector2(426,150)
	rival.max_hp = 5000
	rival.hp = 5000
	dog.signature_charge = 1.0
	check(dog.type == "dark" and dog.secondary_type == "fire" and sim.rules.find_signature_card("a1", dog.id).is_empty(), "Houndour keeps Dark/Fire and banks its ultimate")
	sim.apply_hit(dog, rival, dog.move_ids[0])
	check(not rival.has_status("slow"), "a distant Ember does not slow")
	rival.position = Vector2(220,357)
	sim.apply_hit(dog, rival, dog.move_ids[0])
	check(rival.has_status("slow"), "close Ember slows")
	rival.hp = 2700
	sim.apply_hit(dog, rival, dog.move_ids[1])
	check(dog.has_status("partner_speed") and friend.has_status("partner_speed") and not rival.has_status("partner_speed"), "Bite rallies the nearby pack against a weakened target")
	sim.swap_in("a1", "a1_1", false)
	var main = sim.get_active_unit("a1")
	sim.summon_partner("a1", dog.id, 5.0)
	check(main.has_status("partner_attack") and main.has_status("partner_haste"), "Howl buffs the current main on entry")
	sim.return_partner("a1", "timeout")
	sim.evolve_unit(dog)
	sim.swap_in("a1", dog.id, false)
	dog.state = "idle"
	dog.position = Vector2(220,420)
	dog.action_cooldown = 120.0
	rival.position = Vector2(220,307)
	check(dog.form_id == "houndoom" and dog.partner_skill_id == "johto_houndoom_embargo" and sim.rules.find_signature_card("a1", dog.id).get("move_id") == "johto_houndoom_inferno", "evolution unlocks Inferno and changes the partner move")
	sim.apply_hit(rival, dog, "canon_tackle")
	check(not dog.has_status("attack_up_1"), "a non-Fire hit does not trigger Flash Fire")
	sim.apply_hit(rival, dog, "canon_ember")
	check(dog.has_status("attack_up_1"), "a direct Fire hit triggers the Attack window")
	sim.apply_hit(dog, rival, dog.move_ids[1])
	check(not rival.has_status("heal_block"), "Dark Pulse needs a burn to block healing")
	var ai := UnitAI.new()
	ai._start_attack(sim, dog, ai._target_info(sim, rival.id), dog.move_ids[0])
	for i in 34:
		ai.update(sim, dog, 1.0 / 30.0)
		if dog.current_move_id == "":
			break
	check(rival.has_status("burn"), "a contact Fire Fang burns")
	sim.apply_hit(dog, rival, dog.move_ids[1])
	check(rival.has_status("heal_block"), "Dark Pulse blocks healing against the burned target")
	dog.state = "idle"
	dog.speed = 0
	dog.action_cooldown = 120.0
	dog.position = Vector2(220,420)
	sim.start_signature(dog, dog.signature_move_id, Vector2(220,290))
	for i in 43:
		sim.step()
	check(dog.state == "channeling" and sim.ultimate_effects.size() == 1, "Inferno keeps a channel open after the initial release")
	var restored = BattleSim.new(cfg, 22913)
	restored.load_snapshot(sim.snapshot("a1"))
	restored.apply_status(restored.get_active_unit("a1"), "stun", .7, rival.id)
	restored.step()
	check(restored.ultimate_effects.is_empty(), "control interrupts Inferno after the snapshot")
	rival.position = Vector2(382,300)
	var count := 0
	for i in 66:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == dog.signature_move_id and event.direction.is_equal_approx(Vector2.UP):
				count += 1
	check(count == 3 and dog.position.is_equal_approx(Vector2(220,420)), "three Inferno pulses keep the original direction")
	sim.apply_shield(rival, 2.0, .4)
	sim.swap_in("a1", main.id, false)
	sim.summon_partner("a1", dog.id, 5.0)
	check(rival.has_status("heal_block") and is_equal_approx(rival.shield_time_left, 1.3) and not main.has_status("heal_block"), "Embargo blocks healing and shortens only the enemy shield")
	if failures == 0:
		print("PASS test_johto_houndour")
	quit(failures)
