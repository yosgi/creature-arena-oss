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
	var sim = BattleSim.new(cfg, 22113, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["swinub","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var pig = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	pig.position = Vector2(220,420)
	rival.position = Vector2(220,300)
	rival.max_hp = 5000
	rival.hp = 5000
	pig.signature_charge = 1.0
	check(pig.type == "ice" and pig.secondary_type == "ground" and sim.rules.find_signature_card("player", pig.id).is_empty(), "Swinub opens as Ice/Ground and banks the ultimate")
	check(cfg.type_multiplier("electric", pig.type, pig.secondary_type) == 0.5, "Ground limits Electric damage to the floor")
	sim.apply_hit(pig, rival, pig.move_ids[0])
	check(rival.has_status("slow"), "the first damaging Powder Snow flake slows")
	sim.apply_hit(pig, rival, pig.move_ids[1])
	check(rival.identity_state.get("motion", {}).is_empty(), "distant Mud Bomb does not knock back")
	rival.position = Vector2(220,362)
	rival.secondary_type = "flying"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(pig, rival, pig.move_ids[1])
	check(rival.identity_state.get("motion", {}).is_empty(), "Protect prevents Mud Bomb knockback")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	sim.apply_hit(pig, rival, pig.move_ids[1])
	check(rival.identity_state.get("motion", {}).get("kind") == "knockback", "a damaging Mud Bomb peels nearby attackers")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.hp -= 35
	sim.apply_status(ally, "stun", 1.5, rival.id)
	sim.summon_partner("player", pig.id, 5.0)
	check(not ally.has_status("stun") and ally.has_status("partner_guard") and not rival.has_status("partner_guard"), "Mist cleanses and protects the threatened ally")
	sim.return_partner("player", "timeout")
	sim.evolve_unit(pig)
	sim.swap_in("player", pig.id, false)
	pig.state = "idle"
	pig.speed = 0
	pig.action_cooldown = 120.0
	pig.position = Vector2(220,420)
	rival.position = Vector2(220,350)
	rival.identity_state["motion"] = {}
	sim.remove_status(rival, "slow", "test")
	check(pig.form_id == "piloswine" and pig.partner_skill_id == "johto_piloswine_snowscape" and pig.visual_scale > 1.0, "Piloswine grows and selects its own partner skill")
	sim.apply_hit(pig, rival, pig.move_ids[0])
	check(not rival.has_status("freeze"), "Ice Fang does not freeze without setup")
	sim.apply_hit(pig, rival, pig.move_ids[1])
	sim.apply_hit(pig, rival, pig.move_ids[0])
	check(rival.has_status("slow") and rival.has_status("freeze"), "Bulldoze slows so the next fang can freeze")
	var point := Vector2(220,335)
	rival.position = point
	var hp: int = rival.hp
	sim.start_signature(pig, pig.signature_move_id, point)
	for i in 42:
		sim.step()
	check(rival.hp < hp, "Icicle Crash has a light initial impact")
	rival.position = Vector2(375,335)
	hp = rival.hp
	var pulses := 0
	for i in 58:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == pig.signature_move_id and event.center.is_equal_approx(point):
				pulses += 1
	check(pulses == 1 and rival.hp == hp, "the heavy icicle remains at the warning point and can be dodged")
	sim.swap_in("player", ally.id, false)
	sim.summon_partner("player", pig.id, 5.0)
	check(sim.terrain == "ice" and is_equal_approx(sim.terrain_time_left, 3.4) and ally.has_status("partner_speed") and not rival.has_status("partner_speed"), "Snowscape changes the shared field and helps the active ally reposition")
	if failures == 0:
		print("PASS test_johto_swinub")
	quit(failures)
