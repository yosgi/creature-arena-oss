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
	_test_bark_and_support()
	_test_counter(true)
	_test_counter(false)
	if failures == 0:
		print("PASS test_johto_sudowoodo")
	quit(failures)


func _battle():
	var sim = BattleSim.new(config, 18517, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["sudowoodo","marill","sentret"]},
		{"side":"opponent","roster":["machop","oddish","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120
	return sim


func _test_bark_and_support() -> void:
	var sim = _battle()
	var tree = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	tree.position = Vector2(230,410)
	rival.position = Vector2(230,210)
	rival.max_hp = 3000
	rival.hp = 3000
	check(tree.form_id == "sudowoodo" and tree.type == "rock" and tree.secondary_type == "" and tree.is_final_stage(), "Sudowoodo opens as a final-form pure Rock unit")
	sim.apply_hit(rival, tree, rival.move_ids[0])
	check(tree.counter("braced") == 0, "a distant hit cannot prime the close counter")
	rival.position = Vector2(230,350)
	sim.apply_hit(rival, tree, rival.move_ids[0])
	check(tree.counter("braced") == 1, "a damaging hit from nearby primes the counter")
	sim.apply_hit(tree, rival, tree.move_ids[1])
	check(rival.has_status("slow") and rival.has_status("rooted") and tree.counter("braced") == 1, "Rock Tomb slows and roots without spending the counter")
	sim.apply_hit(tree, rival, tree.move_ids[0])
	check(tree.has_status("partner_guard") and tree.has_shield() and tree.counter("braced") == 0, "Wood Hammer consumes the charge and briefly shields Sudowoodo")
	sim.remove_status(rival, "slow", "test")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", tree.id, 5.0)
	check(sim.get_active_unit("player").has_status("partner_guard") and rival.has_status("slow"), "Block helps the active ally and slows the enemy")


func _test_counter(receives_hit: bool) -> void:
	var sim = _battle()
	var tree = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	tree.position = Vector2(230,410)
	rival.position = Vector2(230,350)
	rival.hp = 5000
	rival.max_hp = 5000
	var aim: Dictionary = sim.best_signature_aim(tree, tree.signature_move_id)
	check(aim.get("point") == tree.position, "Counter is aimed around the caster")
	sim.start_signature(tree, tree.signature_move_id, tree.position)
	for i in 28:
		sim.step()
	check(tree.has_shield() and is_equal_approx(tree.shield_reduction, 0.5), "Counter begins with a visible 50% guard")
	var hp: int = rival.hp
	if receives_hit:
		sim.apply_hit(rival, tree, rival.move_ids[0])
	for i in 80:
		sim.step()
	check((rival.hp < hp) == receives_hit, "Counter return pulse only deals damage if the guard took a hit")
