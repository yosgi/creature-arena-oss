extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

func _target(u) -> Dictionary:
	return {"id": u.id, "pos": u.position, "radius": u.radius, "unit": u, "barrel": {}, "attackable": true}


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	(cfg.data["move_styles"]["ranged"] as Dictionary)["pressure_chance_with_melee"] = 1.0
	var sim = BattleSim.new(cfg, 19)
	var ai = UnitAI.new()
	var ranged = sim.get_active_unit("player")  # Pikachu: melee and projectile
	var melee = sim.get_active_unit("opponent")  # Charmander: melee and projectile
	ranged.position = Vector2(240, 380)
	melee.position = Vector2(240, 200)
	var far_edge: float = ranged.position.distance_to(melee.position) - ranged.radius - melee.radius
	if far_edge <= float(cfg.move(melee.move_ids[0]).get("range", 0.0)) * 1.25:
		printerr("FAIL setup: units are not far apart")
		quit(1)
		return
	if not ai._try_attack(sim, melee, _target(ranged)) or cfg.base_move_id(melee.current_move_id) != "ember":
		printerr("FAIL ready ranged opportunity was suppressed by the old chase timer")
		quit(1)
		return
	ai._decide_goal(sim, ranged, _target(melee))
	if not bool(ai._mem(ranged)["pressing"]) or not ai._try_attack(sim, ranged, _target(melee)):
		printerr("FAIL ranged pressure suppressed an in-range attack")
		quit(1)
		return
	var desired_edge: float = Vector2(ai._mem(ranged)["goal_rel"]).length() - ranged.radius - melee.radius
	if desired_edge > float(cfg.move(ranged.move_ids[0]).get("range", 0.0)):
		printerr("FAIL pressured ranged goal is outside contact range")
		quit(1)
		return
	for mid in melee.move_ids:
		if cfg.base_move_id(mid) == "ember":
			melee.move_cooldowns[mid] = 0.0
	ai._mem(melee)["chase_time"] = 0.0
	if not ai._try_attack(sim, melee, _target(ranged)) or cfg.base_move_id(melee.current_move_id) != "ember":
		printerr("FAIL ready ranged fallback requires a chase delay")
		quit(1)
		return
	var contact_attacks := 0
	var ranged_attacks := 0
	for seed in [3, 7, 11]:
		var match_sim = BattleSim.new(BattleConfig.load_default(), seed)
		match_sim.set_tactics("opponent", false)
		for tick in 30 * 75:
			if match_sim.is_over:
				break
			match_sim.step()
			for ev in match_sim.drain_events():
				if String(ev.get("type", "")) != "attack_started" or String(ev.get("unit_id", "")) != "opponent_0":
					continue
				if match_sim.config.base_move_id(String(ev.get("move_id", ""))) == "scratch":
					contact_attacks += 1
				elif match_sim.config.base_move_id(String(ev.get("move_id", ""))) == "ember":
					ranged_attacks += 1
	if contact_attacks == 0:
		printerr("FAIL melee starter never reached contact (projectiles %d)" % ranged_attacks)
		quit(1)
		return
	print("Contact attacks %d, ranged fallback attacks %d" % [contact_attacks, ranged_attacks])
	print("PASS test_positioning_pressure: ready shots during pressure and actual melee contact in stage-one matches")
	quit(0)
