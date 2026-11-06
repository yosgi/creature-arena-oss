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
	var sim = BattleSim.new(cfg, 20312, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["girafarig","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var giraffe = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	giraffe.position = Vector2(220,420)
	rival.position = Vector2(220,285)
	rival.hp = 5000
	rival.max_hp = 5000
	check(giraffe.form_id == "girafarig" and giraffe.type == "normal" and giraffe.secondary_type == "psychic" and giraffe.is_final_stage(), "Girafarig is a single-stage Normal/Psychic")
	sim.apply_hit(giraffe, rival, giraffe.move_ids[0])
	check(giraffe.has_status("partner_speed"), "long-range Psybeam gives a repositioning window")
	giraffe.move_cooldowns[giraffe.move_ids[0]] = 2.82
	rival.position = Vector2(220,370)
	sim.apply_hit(giraffe, rival, giraffe.move_ids[1])
	check(rival.has_status("slow") and is_equal_approx(float(giraffe.move_cooldowns[giraffe.move_ids[0]]), 2.02), "Stomp helps return to Psybeam")
	giraffe.speed = 0
	rival.speed = 0
	rival.position = Vector2(220,288)
	sim.start_signature(giraffe, giraffe.signature_move_id, rival.position)
	var first_hit := false
	var followups := 0
	var escaped := false
	for i in 85:
		sim.step()
		if i == 40:
			rival.position = Vector2(365,288)
		for event in sim.drain_events():
			if event.type == "signature_resolved" and event.get("move_id") == giraffe.signature_move_id:
				first_hit = event.hit_ids.has(rival.id)
			if event.type == "ultimate_pulse" and event.get("move_id") == giraffe.signature_move_id:
				followups += 1
				escaped = event.line and not event.hit_ids.has(rival.id)
	check(first_hit and followups == 1 and escaped, "Twin Beam hits on release, then sends one independent strike along the same line")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = .74
	ally.move_cooldowns[ally.move_ids[1]] = .38
	var ultimate: float = ally.signature_cooldown
	sim.summon_partner("player", giraffe.id, 5.0)
	check(float(ally.move_cooldowns[ally.move_ids[0]]) == 0.0 and is_equal_approx(float(ally.move_cooldowns[ally.move_ids[1]]), .38) and ally.signature_cooldown == ultimate, "Baton Pass only advances one active ordinary cooldown and stops at zero")
	if failures == 0:
		print("PASS test_johto_girafarig")
	quit(failures)
