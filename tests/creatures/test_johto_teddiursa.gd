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
	var sim = BattleSim.new(cfg, 21713, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["teddiursa","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var bear = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	bear.position = Vector2(220,460)
	rival.position = Vector2(220,300)
	rival.max_hp = 5000
	rival.hp = 5000
	bear.signature_charge = 1.0
	check(bear.form_id == "teddiursa" and bear.type == "normal" and sim.rules.find_signature_card("player", bear.id).is_empty(), "Teddiursa opens at stage one and banks charge")
	sim.identity.reset_positions(sim)
	for i in 11:
		bear.position += Vector2(0,-10)
		sim.step()
	check(bear.counter("honey") == 1, "walking collects one honey charge")
	bear.target_id = rival.id
	bear.current_move_id = bear.move_ids[1]
	sim.resolve_attack(bear)
	bear.current_move_id = ""
	check(rival.has_status("attack_down_1"), "Baby-Doll Eyes applies the authored Attack drop")
	sim.apply_hit(bear, rival, bear.move_ids[0])
	check(bear.counter("honey") == 1, "a healthy Teddiursa keeps the honey")
	bear.hp -= 50
	var hp: int = bear.hp
	sim.apply_hit(bear, rival, bear.move_ids[0])
	check(bear.hp > hp and bear.counter("honey") == 0, "a damaging low-health bite consumes honey and heals")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.hp -= 30
	hp = ally.hp
	sim.summon_partner("player", bear.id, 5.0)
	check(ally.hp > hp and rival.has_status("slow") and not rival.has_status("heal_block"), "Sweet Scent heals and slows on entry")
	sim.return_partner("player", "timeout")
	var missing: int = bear.max_hp - bear.hp
	sim.evolve_unit(bear)
	sim.swap_in("player", bear.id, false)
	check(bear.form_id == "ursaring" and bear.max_hp - bear.hp == missing and bear.partner_skill_id == "johto_ursaring_scary_face", "evolution preserves damage and selects the new partner move")
	check(sim.rules.find_signature_card("player", bear.id).get("move_id") == "johto_ursaring_thrash", "Ursaring spends the banked charge")
	bear.state = "idle"
	bear.position = Vector2(220,420)
	rival.position = Vector2(220,350)
	sim.remove_status(rival, "slow", "test")
	sim.apply_hit(bear, rival, bear.move_ids[0])
	check(bear.has_status("slow") and bear.counter("hammer_weight") == 1, "Hammer Arm takes a speed cost and sets up the charge")
	rival.position = Vector2(220,299)
	var ai := UnitAI.new()
	ai._start_attack(sim, bear, ai._target_info(sim, rival.id), bear.move_ids[1])
	for i in 35:
		ai.update(sim, bear, 1.0 / 30.0)
		if bear.current_move_id == "":
			break
	check(bear.counter("hammer_weight") == 0 and rival.has_status("slow"), "the contact charge spends the setup")
	bear.state = "idle"
	bear.speed = 0
	bear.action_cooldown = 120.0
	bear.position = Vector2(220,420)
	rival.position = Vector2(220,360)
	rival.secondary_type = "ghost"
	hp = rival.hp
	check(not sim.best_signature_aim(bear, bear.signature_move_id).is_empty(), "automatic Thrash can hit a heavily resistant Ghost target")
	sim.start_signature(bear, bear.signature_move_id, bear.position)
	for i in 51:
		sim.step()
	check(rival.hp < hp, "Thrash chips Ghost targets during its first sweep")
	rival.secondary_type = ""
	var hits := 0
	var follows := false
	for i in 100:
		if i == 19:
			bear.position.x = 260
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == bear.signature_move_id:
				hits += 1
				follows = follows or is_equal_approx(event.center.x, 260.0)
	check(hits == 5 and follows and rival.hp < hp, "five Thrash sweeps follow the caster and hurt vulnerable targets")
	sim.swap_in("player", ally.id, false)
	sim.summon_partner("player", bear.id, 5.0)
	check(rival.has_status("heal_block") and sim.heal_unit(rival, 30, rival.id, "") == 0 and not ally.has_status("heal_block"), "Scary Face blocks enemy healing on entry")
	if failures == 0:
		print("PASS test_johto_teddiursa")
	quit(failures)
