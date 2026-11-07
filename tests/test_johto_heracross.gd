extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _duel(cfg):
	var sim = BattleSim.new(cfg, 21413, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["heracross","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var beetle = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	beetle.position = Vector2(220,420)
	rival.position = Vector2(220,320)
	rival.max_hp = 5000
	rival.hp = 5000
	return sim


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = _duel(cfg)
	var beetle = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(beetle.type == "bug" and beetle.secondary_type == "fighting" and beetle.is_final_stage(), "Heracross is a single-stage Bug/Fighting bruiser")
	check(cfg.type_multiplier("flying", beetle.type, beetle.secondary_type) == 4.0, "Heracross retains its Flying weakness")
	sim.apply_hit(beetle, rival, beetle.move_ids[1])
	check(not rival.has_status("stun"), "unprepared Arm Thrust has no grab")
	var ai := UnitAI.new()
	var start: Vector2 = beetle.position
	ai._start_attack(sim, beetle, ai._target_info(sim, rival.id), beetle.move_ids[0])
	for i in 30:
		ai.update(sim, beetle, 1.0 / 30.0)
		if beetle.current_move_id == "":
			break
	check(beetle.counter("horn_entry") == 1 and beetle.position.distance_to(start) <= 104.01, "Aerial Ace must make contact in its dash budget")
	sim.apply_hit(beetle, rival, beetle.move_ids[1])
	check(rival.has_status("stun") and beetle.counter("horn_entry") == 0 and beetle.position.distance_to(rival.position) < 40, "the next Arm Thrust spends its setup to pin the rival")
	sim.apply_status(beetle, "burn", 3.0, rival.id)
	sim.apply_status(beetle, "poisoned", 3.0, rival.id)
	sim.identity.on_cast(sim, beetle, beetle.move_ids[1])
	check(beetle.stacks_of("attack_up_1") == 1, "overlapping status conditions trigger only one Guts boost")
	sim.apply_shield(rival, 2.0, 0.4)
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.apply_shield(ally, 2.0, 0.4)
	sim.summon_partner("player", beetle.id, 5.0)
	check(is_equal_approx(rival.shield_time_left, 1.1) and is_equal_approx(rival.shield_reduction, 0.4) and is_equal_approx(ally.shield_time_left, 2.0), "Feint cuts only the enemy shield duration")
	check(sim.shorten_shield(rival, 1.2) and not rival.has_shield() and not sim.shorten_shield(rival, 1.2), "a shield can expire early exactly once")
	_check_megahorn(cfg)
	if failures == 0:
		print("PASS test_johto_heracross")
	quit(failures)


func _check_megahorn(cfg) -> void:
	var sim = _duel(cfg)
	var beetle = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.start_signature(beetle, beetle.signature_move_id, rival.position)
	for i in 35:
		sim.step()
	check(beetle.state == "channeling" and sim.ultimate_effects.size() == 1, "Megahorn winds up for one subsequent lunge")
	var snapshot: Dictionary = sim.snapshot("player")
	var effect: Dictionary = snapshot.ultimate_effects[0]
	var point: Vector2 = effect.dash_destination
	effect["dash_destination"] = [point.x, point.y]
	check(UltimatePatterns.restore_effects(snapshot.ultimate_effects)[0].dash_destination == point, "the fixed destination restores from network coordinates")
	var restored = _duel(cfg)
	restored.load_snapshot(snapshot)
	var restored_beetle = restored.get_active_unit("player")
	var restored_rival = restored.get_active_unit("opponent")
	restored.apply_status(restored_beetle, "stun", .6, restored_rival.id)
	for i in 25:
		restored.step()
	check(restored_beetle.position == Vector2(220,420) and restored.ultimate_effects.is_empty(), "control interrupts the lunge after restoring the windup")
	rival.position = Vector2(360,320)
	var hp: int = rival.hp
	var count := 0
	for i in 60:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == beetle.signature_move_id:
				count += 1
	check(count == 1 and beetle.position.is_equal_approx(Vector2(220,263)), "Megahorn lunges once to the fixed end of the announced lane")
	check(rival.hp == hp, "an opponent that sidesteps can dodge the lunge")
