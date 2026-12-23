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
	var sim = BattleSim.new(cfg, 20214, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["wobbuffet","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var wall = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	wall.position = Vector2(220,420)
	rival.position = Vector2(220,364)
	rival.hp = 5000
	rival.max_hp = 5000
	check(wall.form_id == "wobbuffet" and wall.role == "defender" and wall.is_final_stage(), "Wobbuffet opens as a Johto defender")
	sim.apply_hit(rival, wall, rival.move_ids[0])
	sim.apply_hit(rival, wall, rival.move_ids[0])
	check(wall.counter("impact_stock") == 1, "two simultaneous hits cannot immediately fill the stock")
	for i in 26:
		sim.step()
	sim.apply_hit(rival, wall, rival.move_ids[0])
	check(wall.counter("impact_stock") == 2, "a second separated hit fills the stock")
	sim.apply_hit(wall, rival, wall.move_ids[1])
	check(wall.counter("impact_stock") == 1 and wall.has_status("partner_guard"), "Mirror Coat spends one impact on protection")
	sim.drain_events()
	sim.apply_hit(wall, rival, wall.move_ids[0])
	var bonus := false
	for event in sim.drain_events():
		bonus = bonus or (event.type == "damage" and event.get("move_id") == "identity:wobbuffet:wobbuffet_release_impact")
	check(wall.counter("impact_stock") == 0 and bonus, "Counter spends the rest on bonus damage")
	sim.start_signature(wall, wall.signature_move_id, wall.position)
	for i in 34:
		sim.step()
	check(wall.has_shield() and is_equal_approx(wall.shield_reduction, .5), "Destiny Bond creates its own guarded window")
	var hp: int = rival.hp
	sim.apply_hit(rival, wall, rival.move_ids[0])
	for i in 80:
		sim.step()
	check(rival.hp < hp and wall.is_alive(), "Destiny Bond returns guarded damage without forcing a knockout")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.state = "idle"
	sim.apply_status(ally, "sleep", 2.0, rival.id)
	sim.apply_status(ally, "rooted", 2.0, rival.id)
	sim.apply_status(ally, "burn", 2.0, rival.id)
	check(ally.has_status("sleep"), "the ally is controlled before Safeguard")
	sim.summon_partner("player", wall.id, 5.0)
	check(not ally.has_status("sleep") and not ally.has_status("rooted") and ally.has_status("burn") and ally.has_status("partner_guard"), "Safeguard clears control and root while leaving burn alone")
	if failures == 0:
		print("PASS test_johto_wobbuffet")
	quit(failures)
