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
	var sim = BattleSim.new(cfg, 22513, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["delibird","marill","sentret"]},
		{"side":"a2","team":"A","roster":["pikachu","sentret","marill"]},
		{"side":"b1","team":"B","roster":["charmander","geodude","squirtle"]},
		{"side":"b2","team":"B","roster":["bulbasaur","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var bird = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	bird.position = Vector2(220,445)
	ally.position = Vector2(360,435)
	rival.position = Vector2(220,392)
	sim.get_active_unit("b2").position = Vector2(425,170)
	rival.max_hp = 5000
	rival.hp = 5000
	check(bird.type == "ice" and bird.secondary_type == "flying" and bird.is_final_stage(), "Delibird is a single-stage Ice/Flying form")
	check(cfg.type_multiplier("rock", bird.type, bird.secondary_type) == 4.0 and cfg.type_multiplier("ground", bird.type, bird.secondary_type) == 0.5, "Delibird has a Rock weakness and takes half damage from Ground")
	sim.apply_hit(bird, rival, bird.move_ids[0])
	check(not rival.has_status("slow"), "a close Icy Wind does not trigger the delivery speed window")
	rival.position = Vector2(220,320)
	sim.apply_hit(bird, rival, bird.move_ids[0])
	check(rival.has_status("slow") and bird.has_status("partner_speed"), "distant Ice Wind slows the opponent and speeds Delibird")
	bird.move_cooldowns[bird.move_ids[0]] = 2.0
	var ai := UnitAI.new()
	var start: Vector2 = bird.position
	ai._start_attack(sim, bird, ai._target_info(sim, rival.id), bird.move_ids[1])
	var ticks := 0
	for i in 32:
		ai.update(sim, bird, 1.0 / 30.0)
		ticks += 1
		if bird.current_move_id == "":
			break
	var expected := 1.3 - float(ticks) / 30.0
	check(bird.position.distance_to(start) <= 106.01 and is_equal_approx(bird.move_cooldowns[bird.move_ids[0]], expected), "Drill Peck must reach its target to advance Icy Wind")
	bird.state = "idle"
	bird.speed = 0
	bird.action_cooldown = 120.0
	bird.position = Vector2(220,420)
	rival.position = Vector2(220,320)
	ally.hp -= 45
	bird.hp -= 15
	var ally_hp: int = ally.hp
	var bird_hp: int = bird.hp
	var rival_hp: int = rival.hp
	var point: Vector2 = rival.position
	rival.secondary_type = "ghost"
	sim.start_signature(bird, bird.signature_move_id, point)
	for i in 42:
		sim.step()
	check(ally.hp > ally_hp and bird.hp == bird_hp and rival.hp < rival_hp, "Present heals the lowest ally and its initial hit chips a resistant Ghost")
	rival_hp = rival.hp
	rival.secondary_type = ""
	rival.position = Vector2(380,320)
	var pulses := 0
	for i in 59:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == bird.signature_move_id and event.center.is_equal_approx(point):
				pulses += 1
	check(pulses == 1 and rival.hp == rival_hp, "the delayed blast is fixed and can be dodged")
	sim.swap_in("a1", "a1_1", false)
	sim.apply_shield(ally, 2.0, .4)
	sim.summon_partner("a1", bird.id, 5.0)
	check(ally.has_status("crit_guard") and is_equal_approx(ally.shield_reduction, .4) and not rival.has_status("crit_guard"), "Bestow protects the wounded teammate without overwriting their stronger shield")
	if failures == 0:
		print("PASS test_johto_delibird")
	quit(failures)
