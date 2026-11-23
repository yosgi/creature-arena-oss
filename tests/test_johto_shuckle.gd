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
	var sim = BattleSim.new(cfg, 21313, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["shuckle","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var shell = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	shell.position = Vector2(220,420)
	rival.position = Vector2(220,200)
	rival.max_hp = 5000
	rival.hp = 5000
	check(shell.type == "bug" and shell.secondary_type == "rock" and shell.is_final_stage(), "Shuckle is a standalone Bug/Rock form")
	check(sim.best_signature_aim(shell, shell.signature_move_id).is_empty(), "Shell Smash AI holds its cast while no opponent is near")
	rival.position = Vector2(220,350)
	check(sim.best_signature_aim(shell, shell.signature_move_id).get("point") == shell.position, "Shell Smash AI aims at itself when an opponent is nearby")
	shell.hp = shell.max_hp / 2
	sim.identity.on_windup(sim, rival, "canon_body_slam")
	check(is_equal_approx(sim.identity.damage_taken_mult(shell, rival), 1.0), "Sturdy does not trigger at low HP")
	shell.hp = shell.max_hp
	sim.identity.on_windup(sim, rival, "canon_body_slam")
	check(is_equal_approx(sim.identity.damage_taken_mult(shell, rival), 0.82) and shell.has_status("protect"), "a nearby heavy windup triggers brief protection and Sturdy while healthy")
	sim.apply_hit(shell, rival, shell.move_ids[1])
	check(rival.has_status("attack_down_1"), "Struggle Bug weakens the opponent")
	shell.move_cooldowns[shell.move_ids[1]] = 2.0
	sim.apply_hit(shell, rival, shell.move_ids[0])
	sim.apply_hit(shell, rival, shell.move_ids[0])
	check(is_equal_approx(shell.move_cooldowns[shell.move_ids[1]], 1.25), "two rocks can only refund Struggle Bug once per window")
	rival.position = Vector2(220,380)
	var hp: int = rival.hp
	sim.start_signature(shell, shell.signature_move_id, rival.position)
	for i in 40:
		sim.step()
	check(rival.hp == hp and shell.has_status("attack_up_2") and shell.has_status("haste") and shell.has_status("defense_down_1"), "Shell Smash grants attack and speed and lowers Defense without damage")
	for i in 155:
		sim.step()
	check(not shell.has_status("attack_up_2") and not shell.has_status("defense_down_1"), "the benefit and cost both expire")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", shell.id, 5.0)
	check(rival.has_status("slow") and rival.has_status("rooted") and not ally.has_status("slow") and is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.45), "Sticky Web slows and roots the opponent and advances the ally")
	if failures == 0:
		print("PASS test_johto_shuckle")
	quit(failures)
