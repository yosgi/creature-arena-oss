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
	var sim = BattleSim.new(cfg, 19308, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["yanma","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var flier = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	flier.position = Vector2(220,480)
	rival.position = Vector2(220,350)
	rival.hp = 5000
	rival.max_hp = 5000
	check(flier.type == "bug" and flier.secondary_type == "flying" and flier.is_final_stage(), "Yanma starts in its Johto form")
	rival.type = "ghost"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(flier, rival, flier.move_ids[0])
	check(flier.counter("wingbeat") == 0, "a blocked hit does not generate a wingbeat")
	sim.remove_status(rival, "protect", "test")
	rival.type = "fire"
	sim.apply_hit(flier, rival, flier.move_ids[1])
	check(not flier.has_status("partner_speed"), "Air Cutter alone does not trigger the combo")
	sim.apply_hit(flier, rival, flier.move_ids[0])
	check(flier.counter("wingbeat") == 1, "Sonic Boom banks one wingbeat")
	flier.move_cooldowns[flier.move_ids[0]] = 2.28
	sim.apply_hit(flier, rival, flier.move_ids[1])
	check(flier.counter("wingbeat") == 0 and flier.has_status("partner_speed") and is_equal_approx(float(flier.move_cooldowns[flier.move_ids[0]]), 1.68), "Air Cutter spends the wingbeat for speed and a cooldown refund")
	flier.current_move_id = flier.move_ids[1]
	flier.target_id = rival.id
	sim.resolve_attack(flier)
	check(sim.projectiles.size() == 2, "Air Cutter launches two independent wind blades")
	sim.projectiles.clear()
	sim.start_signature(flier, flier.signature_move_id, rival.position)
	var crossings := 0
	var hit := false
	for i in 120:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == flier.signature_move_id:
				if event.line and float(event.length) > 0.0:
					crossings += 1
				hit = hit or event.hit_ids.has(rival.id)
	check(crossings == 6 and hit, "U-turn makes six crossing line passes after release")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", flier.id, 5.0)
	check(rival.has_status("slow") and rival.has_status("exposed") and not sim.get_active_unit("player").has_status("exposed"), "Supersonic marks the opposing battler")
	if failures == 0:
		print("PASS test_johto_yanma")
	quit(failures)
