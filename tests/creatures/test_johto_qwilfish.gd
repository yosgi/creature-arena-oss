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
	var sim = BattleSim.new(cfg, 21113, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["qwilfish","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var fish = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	fish.position = Vector2(220,440)
	rival.position = Vector2(220,345)
	rival.max_hp = 5000
	rival.hp = 5000
	check(fish.type == "water" and fish.secondary_type == "poison" and fish.is_final_stage(), "the Johto Water/Poison form is available immediately")
	rival.secondary_type = "steel"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(fish, rival, fish.move_ids[0])
	check(not rival.has_status("poisoned") and rival.hp == 5000, "Protect blocks both barb damage and poison")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	var dealt: int = sim.apply_hit(fish, rival, fish.move_ids[0])
	check(rival.has_status("poisoned") and rival.hp == 5000 - dealt, "the first barb primes poison without the bonus hit")
	var hp: int = rival.hp
	dealt = sim.apply_hit(fish, rival, fish.move_ids[0])
	check(rival.hp < hp - dealt, "the second barb adds damage to a poisoned target")
	fish.move_cooldowns[fish.move_ids[0]] = 2.0
	sim.apply_hit(fish, rival, fish.move_ids[1])
	check(is_equal_approx(fish.move_cooldowns[fish.move_ids[0]], 2.0), "Brine does not refund its companion move against a healthy foe")
	rival.hp = 2250
	sim.apply_hit(fish, rival, fish.move_ids[1])
	check(is_equal_approx(fish.move_cooldowns[fish.move_ids[0]], 0.95), "Brine refunds Barb Barrage against a weakened target")
	sim.remove_status(rival, "poisoned", "test")
	var aim := Vector2(220,320)
	rival.position = Vector2(365,320)
	hp = rival.hp
	sim.start_signature(fish, fish.signature_move_id, aim)
	for i in 48:
		sim.step()
	check(rival.hp == hp and not rival.has_status("poisoned"), "sidestepping the telegraph avoids the initial impact")
	rival.position = aim
	var pulses: Array[Vector2] = []
	for i in 105:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == fish.signature_move_id:
				pulses.append(event.center)
	check(rival.hp < hp and rival.has_status("poisoned"), "moving into the lane after release can still hit a spike bed")
	check(pulses.size() == 5 and pulses.all(func(p: Vector2) -> bool: return is_equal_approx(p.x, aim.x)), "five spike beds erupt along the cast line")
	if pulses.size() == 5:
		check(is_equal_approx(pulses[0].y - pulses[4].y, 140.0), "the spike beds are spaced in the cast direction")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", fish.id, 5.0)
	check(sim.get_active_unit("player").has_status("defense_up_1") and not rival.has_status("defense_up_1"), "Stockpile protects the active ally on entry")
	if failures == 0:
		print("PASS test_johto_qwilfish")
	quit(failures)
