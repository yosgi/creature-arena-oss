extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0
var config

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	config = BattleConfig.load_default()
	_test_moves()
	_test_recoil(false, false)
	_test_recoil(false, true)
	_test_recoil(true, false)
	if failures == 0:
		print("PASS test_johto_pineco")
	quit(failures)


func _battle():
	var sim = BattleSim.new(config, 20418, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["pineco","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var armor = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	armor.position = Vector2(220,420)
	rival.position = Vector2(220,345)
	armor.speed = 0
	rival.speed = 0
	rival.max_hp = 5000
	rival.hp = 5000
	return sim


func _test_moves() -> void:
	var sim = _battle()
	var armor = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	armor.signature_charge = 1.0
	check(armor.type == "bug" and armor.secondary_type == "" and sim.rules.find_signature_card("player", armor.id).is_empty(), "Pineco banks ultimate charge as a pure Bug")
	armor.move_cooldowns[armor.move_ids[0]] = 2.96
	armor.current_move_id = armor.move_ids[1]
	sim.resolve_attack(armor)
	check(armor.has_status("fortify") and armor.has_status("protect") and sim.identity.blocks_movement(armor) and not sim.identity.blocks_attack(armor), "Iron Defense briefly protects and anchors without locking attacks")
	check(is_equal_approx(float(armor.move_cooldowns[armor.move_ids[0]]), 2.21), "Iron Defense advances Pin Missile")
	armor.current_move_id = armor.move_ids[0]
	armor.target_id = rival.id
	sim.resolve_attack(armor)
	check(sim.projectiles.size() == 3, "Pin Missile fires a three-shot fan")
	sim.apply_hit(armor, rival, armor.move_ids[0])
	check(rival.has_status("slow"), "a braced needle slows the target")
	sim.evolve_unit(armor)
	check(armor.form_id == "forretress" and armor.secondary_type == "steel" and sim.rules.find_signature_card("player", armor.id).get("move_id") == "johto_forretress_explosion", "Forretress gains Steel and unlocks Explosion")
	armor.move_cooldowns[armor.move_ids[0]] = 3.45
	sim.apply_hit(armor, rival, armor.move_ids[1])
	check(armor.has_status("partner_guard") and is_equal_approx(float(armor.move_cooldowns[armor.move_ids[0]]), 2.85), "Rapid Spin protects and advances Gyro Ball")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", armor.id, 5.0)
	check(sim.terrain == "sand" and is_equal_approx(sim.terrain_time_left, 3.3), "Sandstorm changes the shared field briefly")


func _test_recoil(interrupt: bool, low_hp: bool) -> void:
	var sim = _battle()
	var armor = sim.get_active_unit("player")
	sim.evolve_unit(armor)
	armor.speed = 0
	if low_hp:
		armor.hp = 3
	var before: int = armor.hp
	sim.start_signature(armor, armor.signature_move_id, armor.position)
	for i in 15:
		sim.step()
	check(armor.hp == before, "charging does not charge the recoil")
	if interrupt:
		sim.swap_in("player", "player_1", false)
	var recoil := 0
	var pulse := false
	for i in 85:
		sim.step()
		for event in sim.drain_events():
			if event.type == "signature_resolved":
				recoil += int(event.get("self_recoil", 0))
			if event.type == "ultimate_pulse":
				pulse = true
	if interrupt:
		check(armor.hp == before and recoil == 0 and not pulse, "a cancelled Explosion costs no HP")
	else:
		var expected := mini(before - 1, roundi(float(armor.max_hp) * .15))
		check(armor.hp == before - expected and recoil == expected and pulse, "Explosion pays the declared cost once and cannot KO the caster")
