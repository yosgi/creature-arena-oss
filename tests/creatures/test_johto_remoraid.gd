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
	var sim = BattleSim.new(cfg, 22413, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["remoraid","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var shooter = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	shooter.position = Vector2(220,435)
	rival.position = Vector2(220,387)
	rival.max_hp = 5000
	rival.hp = 5000
	shooter.signature_charge = 1.0
	check(shooter.type == "water" and shooter.secondary_type == "" and sim.rules.find_signature_card("player", shooter.id).is_empty(), "Remoraid opens as pure Water and banks its ultimate")
	sim.apply_hit(shooter, rival, shooter.move_ids[0])
	check(shooter.counter("sight_round") == 0, "a point-blank shot does not prepare Aurora Beam")
	rival.position = Vector2(220,276)
	sim.apply_hit(shooter, rival, shooter.move_ids[0])
	check(shooter.counter("sight_round") == 1, "a distant hit prepares Aurora Beam")
	var hp: int = rival.hp
	var dealt: int = sim.apply_hit(shooter, rival, shooter.move_ids[1])
	check(shooter.counter("sight_round") == 0 and rival.hp < hp - dealt and rival.has_status("slow"), "Aurora Beam spends its setup for damage and slow")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", shooter.id, 5.0)
	check(ally.has_status("partner_crit") and is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.48), "Lock-On sharpens the active ally's attacks")
	sim.return_partner("player", "timeout")
	sim.evolve_unit(shooter)
	sim.swap_in("player", shooter.id, false)
	shooter.state = "idle"
	shooter.speed = 0
	shooter.action_cooldown = 120.0
	shooter.position = Vector2(220,435)
	check(shooter.form_id == "octillery" and shooter.partner_skill_id == "johto_octillery_rain_dance", "Octillery has a new partner skill and heavier kit")
	check(sim.rules.find_signature_card("player", shooter.id).get("move_id") == "johto_octillery_octazooka", "the banked ultimate is now available")
	sim.apply_hit(shooter, rival, shooter.move_ids[0])
	check(rival.has_status("burn"), "Scald burns from a distance")
	shooter.move_cooldowns[shooter.move_ids[0]] = 2.0
	sim.apply_hit(shooter, rival, shooter.move_ids[1])
	check(not shooter.has_status("partner_guard"), "distant seed shots do not add guard")
	rival.position = Vector2(220,377)
	sim.apply_hit(shooter, rival, shooter.move_ids[1])
	check(shooter.has_status("partner_guard") and is_equal_approx(shooter.move_cooldowns[shooter.move_ids[0]], 1.4), "a close seed hit adds guard and advances Scald")
	var point := Vector2(220,305)
	rival.position = point
	sim.start_signature(shooter, shooter.signature_move_id, point)
	for i in 43:
		sim.step()
	check(rival.has_status("quashed") and sim.action_interval_multiplier(rival) > 1.0, "the first ink impact delays enemy actions")
	rival.position = Vector2(390,307)
	sim.remove_status(rival, "burn", "test")
	hp = rival.hp
	var pulses := 0
	for i in 55:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == shooter.signature_move_id and event.center.is_equal_approx(point):
				pulses += 1
	check(pulses == 1 and rival.hp == hp, "the ink bursts once at its original point and a sidestep avoids it")
	sim.swap_in("player", ally.id, false)
	sim.summon_partner("player", shooter.id, 5.0)
	check(sim.terrain == "water" and is_equal_approx(sim.terrain_time_left, 3.2) and ally.has_status("partner_haste"), "Rain Dance changes the field and aids the active ally")
	if failures == 0:
		print("PASS test_johto_remoraid")
	quit(failures)
