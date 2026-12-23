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
	var sim = BattleSim.new(cfg, 23213, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["phanpy","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var elephant = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	elephant.position = Vector2(220,420)
	rival.position = Vector2(220,344)
	rival.max_hp = 5000
	rival.hp = 5000
	elephant.signature_charge = 1.0
	check(elephant.type == "ground" and sim.rules.find_signature_card("player", elephant.id).is_empty(), "Phanpy banks its ultimate")
	sim.apply_hit(elephant, rival, elephant.move_ids[1])
	check(not elephant.has_status("partner_guard"), "Rollout alone does not grant guard")
	sim.apply_hit(elephant, rival, elephant.move_ids[0])
	sim.apply_hit(elephant, rival, elephant.move_ids[1])
	check(rival.has_status("slow") and elephant.has_status("partner_guard"), "Mud-Slap sets up Rollout’s guard")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.summon_partner("player", elephant.id, 5.0)
	check(is_equal_approx(ally.shield_reduction, .23) and not rival.has_shield(), "Defense Curl shields the active ally")
	sim.return_partner("player", "timeout")
	sim.evolve_unit(elephant)
	sim.swap_in("player", elephant.id, false)
	elephant.state = "idle"
	elephant.position = Vector2(220,420)
	elephant.action_cooldown = 120.0
	rival.position = Vector2(220,305)
	check(elephant.form_id == "donphan" and elephant.partner_skill_id == "johto_donphan_roar" and sim.rules.find_signature_card("player", elephant.id).get("move_id") == "johto_donphan_earthquake", "Donphan unlocks Earthquake and Roar")
	sim.apply_hit(elephant, rival, elephant.move_ids[1])
	check(not elephant.has_status("partner_speed"), "Rapid Spin alone cannot speed Donphan")
	var ai := UnitAI.new()
	var start: Vector2 = elephant.position
	ai._start_attack(sim, elephant, ai._target_info(sim, rival.id), elephant.move_ids[0])
	for i in 35:
		ai.update(sim, elephant, 1.0 / 30.0)
		if elephant.current_move_id == "":
			break
	check(elephant.counter("spin_window") == 1 and elephant.position.distance_to(start) <= 118.01, "the bounded charge prepares Rapid Spin on contact")
	elephant.move_cooldowns[elephant.move_ids[0]] = 2.0
	sim.apply_hit(elephant, rival, elephant.move_ids[1])
	check(elephant.counter("spin_window") == 0 and elephant.has_status("partner_speed") and is_equal_approx(elephant.move_cooldowns[elephant.move_ids[0]], 1.1), "Rapid Spin advances the next charge")
	elephant.state = "idle"
	elephant.speed = 0
	elephant.action_cooldown = 120.0
	elephant.position = Vector2(220,420)
	rival.position = Vector2(220,357)
	rival.secondary_type = "flying"
	var hp: int = rival.hp
	sim.start_signature(elephant, elephant.signature_move_id, rival.position)
	for i in 65:
		sim.step()
	check(rival.hp < hp, "Earthquake still deals resisted damage to Flying")
	rival.secondary_type = ""
	var pulses := 0
	for i in 58:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == elephant.signature_move_id and event.center.is_equal_approx(Vector2(220,420)):
				pulses += 1
	check(pulses == 3 and rival.hp < hp, "three tremors stay centered on Donphan")
	sim.swap_in("player", ally.id, false)
	sim.summon_partner("player", elephant.id, 5.0)
	check(elephant.has_status("taunt") and rival.has_status("attack_down_1") and not ally.has_status("taunt"), "Roar draws attention and weakens the enemy")
	if failures == 0:
		print("PASS test_johto_phanpy")
	quit(failures)
