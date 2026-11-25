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
	var sim = BattleSim.new(cfg, 23413, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["stantler", "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "geodude", "charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var deer = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	deer.position = Vector2(220, 450)
	rival.position = Vector2(220, 344)
	rival.max_hp = 5000
	rival.hp = 5000
	check(deer.type == "normal" and deer.is_final_stage(), "Stantler is a standalone Normal form")
	var mind: String = deer.move_ids[0]
	var tackle: String = deer.move_ids[1]
	rival.secondary_type = "dark"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(deer, rival, mind) == 0 and not rival.has_status("quashed"), "Protect stops Confusion and cadence disruption")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	rival.position = Vector2(220, 400)
	sim.apply_hit(deer, rival, mind)
	check(not rival.has_status("quashed"), "close Confusion does not disrupt actions")
	deer.move_cooldowns[mind] = 2.0
	sim.apply_hit(deer, rival, tackle)
	check(not rival.has_status("slow") and is_equal_approx(deer.move_cooldowns[mind], 2.0), "unprepared Take Down only deals damage")
	rival.position = Vector2(220, 344)
	sim.apply_hit(deer, rival, mind)
	check(rival.has_status("quashed"), "ranged Confusion delays the rival's actions")
	rival.position = Vector2(220, 400)
	rival.secondary_type = "ghost"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(deer, rival, tackle) == 0 and not rival.has_status("slow"), "Protect blocks Take Down and the follow-up")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	sim.apply_hit(deer, rival, tackle)
	check(rival.has_status("slow") and is_equal_approx(deer.move_cooldowns[mind], 1.25), "Take Down converts the opening into movement slow and a cooldown refund")
	sim.remove_status(rival, "slow", "test")
	var aim := Vector2(220, 320)
	rival.position = Vector2(355, 320)
	var hp: int = rival.hp
	sim.start_signature(deer, deer.signature_move_id, aim)
	for i in 45:
		sim.step()
	check(rival.hp == hp, "sidestepping Extrasensory avoids the initial impact")
	rival.position = aim
	var pulses: Array[Vector2] = []
	for i in 106:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == deer.signature_move_id:
				pulses.append(event.center)
	check(rival.hp < hp and pulses.size() == 5, "five distortions resolve, including a hit on the rival entering the trail")
	if pulses.size() == 5:
		check(pulses[0] == Vector2(220, 390) and pulses[4] == Vector2(220, 250), "the trail advances along the original aim")
	rival.move_cooldowns[rival.move_ids[0]] = 0.0
	rival.move_cooldowns[rival.move_ids[1]] = 1.5
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", deer.id, 5.0)
	check(is_zero_approx(rival.move_cooldowns[rival.move_ids[0]]) and is_equal_approx(rival.move_cooldowns[rival.move_ids[1]], 2.65), "Imprison prolongs only the rival's longest already running ordinary cooldown")
	if failures == 0:
		print("PASS test_johto_stantler")
	quit(failures)
