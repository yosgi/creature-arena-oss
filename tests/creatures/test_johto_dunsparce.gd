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
	var sim = BattleSim.new(cfg, 20612, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["dunsparce","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var brawler = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	brawler.position = Vector2(220,420)
	rival.position = Vector2(220,358)
	rival.max_hp = 5000
	rival.hp = 5000
	check(brawler.form_id == "dunsparce" and brawler.type == "normal" and brawler.is_final_stage(), "Dunsparce starts as a single-stage Normal brawler")
	sim.apply_hit(brawler, rival, brawler.move_ids[0])
	check(not rival.has_status("stun"), "Headbutt without the speed window does not flinch")
	brawler.hp = int(brawler.max_hp * .45)
	sim.apply_hit(rival, brawler, rival.move_ids[0])
	check(brawler.has_status("partner_speed"), "real damage while low on HP creates the speed window")
	sim.apply_hit(brawler, rival, brawler.move_ids[0])
	check(rival.has_status("stun"), "Headbutt during the speed window briefly flinches")
	brawler.move_cooldowns[brawler.move_ids[0]] = 2.46
	sim.apply_hit(brawler, rival, brawler.move_ids[1])
	check(is_equal_approx(float(brawler.move_cooldowns[brawler.move_ids[0]]), 1.61), "Drill Run advances Headbutt")
	var point: Vector2 = rival.position
	sim.start_signature(brawler, brawler.signature_move_id, point)
	var escaped := false
	for i in 105:
		sim.step()
		if i == 46:
			rival.position = Vector2(390,125)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == brawler.signature_move_id:
				escaped = event.center == point and event.hit_ids.is_empty()
	check(escaped, "the later Rock Slide impact stays at the marked point")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", brawler.id, 5.0)
	check(rival.has_status("paralysis") and not sim.get_active_unit("player").has_status("paralysis"), "Glare paralyzes an opposing target")
	if failures == 0:
		print("PASS test_johto_dunsparce")
	quit(failures)
