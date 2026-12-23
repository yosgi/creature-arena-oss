extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleHUD := preload("res://scripts/ui/battle_hud.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")

var failures := 0
var config

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	config = BattleConfig.load_default()
	_test_small_moves()
	_test_bounce(false)
	_test_bounce(true)
	if failures == 0:
		print("PASS test_johto_hoppip")
	quit(failures)


func _battle():
	var sim = BattleSim.new(config, 18731, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["hoppip","marill","sentret"]},
		{"side":"opponent","roster":["charmander","bulbasaur","rattata"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120
	return sim


func _test_small_moves() -> void:
	var sim = _battle()
	var plant = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	plant.position = Vector2(220,420)
	rival.position = Vector2(220,326)
	check(plant.type == "grass" and plant.secondary_type == "flying" and plant.form_id == "hoppip", "Hoppip opens as Grass/Flying")
	plant.signature_charge = 1.0
	plant.current_move_id = plant.move_ids[1]
	plant.target_id = rival.id
	sim.resolve_attack(plant)
	check(rival.has_status("slow"), "Cotton Spore controls a nearby enemy")
	sim.apply_hit(plant, rival, plant.move_ids[0])
	var motion: Dictionary = plant.identity_state["motion"]
	check(motion.get("kind") == "self_dash" and absf(float(motion.get("vx", 0.0))) > absf(float(motion.get("vy", 0.0))), "Fairy Wind opens a limited sideways drift")
	sim.evolve_unit(plant)
	check(plant.form_id == "skiploom" and plant.signature_charge == 1.0 and sim.rules.find_signature_card("player", plant.id).is_empty(), "Skiploom retains banked charge")
	plant.current_move_id = plant.move_ids[1]
	plant.target_id = rival.id
	rival.type = "grass"
	sim.resolve_attack(plant)
	check(not rival.has_status("seeded"), "Leech Seed respects Grass immunity")
	rival.type = "fire"
	sim.resolve_attack(plant)
	check(rival.has_status("seeded"), "Leech Seed marks a non-Grass target")
	plant.current_move_id = plant.move_ids[0]
	sim.resolve_attack(plant)
	check(sim.projectiles.size() == 3, "Bullet Seed launches three separate seeds")
	sim.apply_hit(plant, rival, plant.move_ids[0])
	check(plant.has_status("partner_speed"), "Bullet Seed hitting a seeded foe grants speed")
	sim.evolve_unit(plant)
	check(plant.form_id == "jumpluff" and sim.rules.find_signature_card("player", plant.id).get("move_id") == "johto_jumpluff_bounce", "Jumpluff unlocks Bounce")
	rival.position = Vector2(220,367)
	sim.apply_hit(plant, rival, plant.move_ids[0])
	check(plant.has_status("partner_guard") and not rival.has_status("partner_guard"), "Seed Bomb protects the lowest-HP allied battler")
	sim.apply_hit(plant, rival, plant.move_ids[1])
	motion = plant.identity_state["motion"]
	check(motion.get("kind") == "self_dash" and float(motion.get("vy", 0.0)) > 0.0, "Acrobatics disengages away from the enemy")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", plant.id, 5.0)
	var ally = sim.get_active_unit("player")
	check(ally.has_status("partner_speed") and ally.has_status("partner_haste") and not rival.has_status("partner_haste"), "Tailwind buffs only the active ally")


func _test_bounce(interrupt: bool) -> void:
	var sim = _battle()
	var plant = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(plant)
	sim.evolve_unit(plant)
	plant.speed = 0
	rival.speed = 0
	plant.position = Vector2(220,440)
	var point := Vector2(220,284)
	rival.position = Vector2(255,337)
	rival.max_hp = 5000
	rival.hp = 5000
	var start: Vector2 = plant.position
	var landings: Array[Vector2] = []
	var hud := BattleHUD.new()
	hud.setup(sim, "player")
	var sfx := SfxPlayer.new()
	sim.start_signature(plant, plant.signature_move_id, point)
	for i in 135:
		sim.step()
		for event in sim.drain_events():
			if event.type == "signature_resolved":
				check(event.hit_ids.is_empty() and rival.hp == rival.max_hp, "Bounce does not damage at windup release")
				var prior_feedback := hud.get_feedback_text()
				hud.handle_event(event)
				check(bool(event.deferred_impact) and hud.get_feedback_text() == prior_feedback and sfx.resolve_event(event, "player").is_empty(), "takeoff does not give false miss feedback")
			if event.type == "ultimate_pulse" and event.get("move_id") == plant.signature_move_id:
				landings.append(event.center)
				if interrupt and landings.size() == 1:
					sim.apply_status(plant, "stun", 1.0, rival.id, "")
	if interrupt:
		check(landings.size() == 1, "hard control interrupts the remaining landings")
	else:
		check(landings.size() == 3 and landings[0].distance_to(start.lerp(point, 1.0 / 3.0)) < 1.0 and landings[2].distance_to(point) < 1.0, "three pulses land along the aimed path")
		check(rival.hp < rival.max_hp, "a landing deals damage to a target inside the pulse")
	hud.free()
	sfx.free()
