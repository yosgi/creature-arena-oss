extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 19814, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["murkrow","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var bird = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	bird.position = Vector2(220,420)
	rival.position = Vector2(220,140)
	rival.max_hp = 5000
	rival.hp = 5000
	check(bird.form_id == "murkrow" and bird.is_final_stage() and bird.type == "dark" and bird.secondary_type == "flying", "Murkrow opens in its final Johto form")
	sim.identity.on_windup(sim, rival, rival.move_ids[0])
	check(bird.counter("opening") == 0, "a distant attack does not bank the counter window")
	rival.position = Vector2(220,360)
	sim.identity.on_windup(sim, rival, rival.move_ids[0])
	check(bird.counter("opening") == 1, "a real nearby ordinary windup banks the window")
	sim.apply_hit(bird, rival, bird.move_ids[0])
	check(bird.counter("opening") == 1 and not bird.has_status("partner_speed"), "Air Cutter does not consume the opportunity")
	sim.apply_hit(bird, rival, bird.move_ids[1])
	check(bird.counter("opening") == 0 and bird.has_status("partner_speed"), "a damaging Sucker Punch consumes the window")
	var flank := false
	for ev in sim.drain_events():
		if ev.type == "blink" and ev.get("unit_id", "") == bird.id and ev.get("mode", "") == "flank":
			flank = true
	check(flank and absf(bird.position.x - rival.position.x) > 25.0, "Sucker Punch uses the opening to teleport to the flank")
	bird.speed = 0
	rival.speed = 0
	sim.start_signature(bird, bird.signature_move_id, rival.position)
	for i in 38:
		sim.step()
	check(sim.ultimate_effects.size() == 1 and int(sim.ultimate_effects[0].charges) == 2, "Night Shade creates two interception charges")
	var blocked := 0
	for i in 32:
		if UltimatePatterns.intercept_clone(sim, bird, rival.move_ids[0], cfg.move(rival.move_ids[0])):
			blocked += 1
	check(blocked == 2, "the shadow can intercept at most two ordinary attacks")
	var waves := 0
	for i in 100:
		sim.step()
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.get("move_id") == bird.signature_move_id:
				waves += 1
	check(waves == 5, "Night Shade releases five echo strikes")
	var interval: float = sim.action_interval_multiplier(rival)
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", bird.id, 5.0)
	check(rival.has_status("quashed") and is_equal_approx(sim.action_interval_multiplier(rival), interval * 1.32) and not sim.is_incapacitated(rival), "Quash delays new actions without interrupting")
	if failures == 0:
		print("PASS test_johto_murkrow")
	quit(failures)
