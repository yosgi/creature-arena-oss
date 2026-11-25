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
	var sim = BattleSim.new(cfg, 20713, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["gligar","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var flier = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	flier.position = Vector2(220,420)
	rival.position = Vector2(220,298)
	rival.max_hp = 5000
	rival.hp = 5000
	check(flier.form_id == "gligar" and flier.type == "ground" and flier.secondary_type == "flying" and flier.is_final_stage(), "Gligar retains its Johto typing")
	sim.apply_hit(flier, rival, flier.move_ids[0])
	check(not rival.has_status("poisoned"), "an unprepared Poison Jab does not apply poison")
	var ai := UnitAI.new()
	var start: Vector2 = flier.position
	ai._start_attack(sim, flier, ai._target_info(sim, rival.id), flier.move_ids[1])
	for i in 30:
		ai.update(sim, flier, 1.0 / 30.0)
		if flier.current_move_id == "":
			break
	check(flier.counter("glide_line") == 1 and flier.position.distance_to(start) <= 120.01, "the bounded glide banks a charge only after contact")
	sim.apply_hit(flier, rival, flier.move_ids[0])
	check(flier.counter("glide_line") == 0 and rival.has_status("poisoned") and flier.has_status("partner_guard"), "the next Poison Jab spends the charge")
	sim.remove_status(rival, "poisoned", "test")
	flier.speed = 0
	rival.speed = 0
	flier.state = "idle"
	flier.action_cooldown = 120.0
	flier.position = Vector2(220,420)
	var point: Vector2 = rival.position
	var hp: int = rival.hp
	rival.secondary_type = "flying"
	sim.start_signature(flier, flier.signature_move_id, point)
	for i in 55:
		sim.step()
	check(rival.hp < hp and rival.has_status("slow"), "resisted Sand Tomb still chips and slows a Flying target")
	rival.secondary_type = ""
	var fixed := false
	var count := 0
	for i in 85:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == flier.signature_move_id:
				count += 1
				fixed = fixed or event.center == point
	check(fixed and count == 5 and rival.hp < hp, "Sand Tomb pulses five times at its fixed point")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", flier.id, 5.0)
	check(rival.has_status("defense_down_1") and not sim.get_active_unit("player").has_status("defense_down_1"), "Screech lowers enemy Defense")
	if failures == 0:
		print("PASS test_johto_gligar")
	quit(failures)
