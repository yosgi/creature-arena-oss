extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const PartnerSupport := preload("res://scripts/battle/partner_support.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 20013, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["misdreavus","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var ghost = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	ghost.position = Vector2(220,420)
	rival.position = Vector2(220,295)
	rival.max_hp = 5000
	rival.hp = 5000
	check(ghost.form_id == "misdreavus" and ghost.is_final_stage() and ghost.type == "ghost", "the Johto form starts as a pure Ghost")
	sim.drain_events()
	sim.apply_hit(ghost, rival, ghost.move_ids[0])
	check(not _hex_bonus(sim.drain_events()), "unmarked Hex deals no extra damage")
	sim.apply_hit(ghost, rival, ghost.move_ids[1])
	check(rival.has_status("attack_down_1"), "Psybeam lowers Attack")
	sim.apply_hit(ghost, rival, ghost.move_ids[0])
	check(_hex_bonus(sim.drain_events()), "Hex punishes the weakened target")
	rival.type = "normal"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(ghost, rival, ghost.move_ids[0]) == 0 and not _hex_bonus(sim.drain_events()), "Protect blocks Hex and its follow-up")
	sim.remove_status(rival, "protect", "test")
	rival.type = "fire"
	var point: Vector2 = rival.position
	sim.start_signature(ghost, ghost.signature_move_id, point)
	var escaped := false
	for i in 100:
		sim.step()
		if i == 48:
			rival.position = Vector2(395,120)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == ghost.signature_move_id:
				escaped = event.center == point and event.hit_ids.is_empty()
	check(escaped, "Shadow Ball does not track an enemy that leaves the marked point")
	sim.swap_in("player", "player_1", false)
	rival.move_cooldowns[rival.move_ids[0]] = .65
	rival.move_cooldowns[rival.move_ids[1]] = 1.85
	var signature_cd: float = rival.signature_cooldown
	sim.summon_partner("player", ghost.id, 5.0)
	check(is_equal_approx(float(rival.move_cooldowns[rival.move_ids[0]]), .65) and is_equal_approx(float(rival.move_cooldowns[rival.move_ids[1]]), 2.85), "Spite extends only the longest active cooldown")
	check(rival.signature_cooldown == signature_cd, "Spite leaves the ultimate cooldown intact")
	for move_id in rival.move_ids:
		rival.move_cooldowns[move_id] = 0.0
	check(not PartnerSupport.apply(sim, ghost), "Spite does not put a ready move on cooldown")
	if failures == 0:
		print("PASS test_johto_misdreavus")
	quit(failures)


func _hex_bonus(events: Array) -> bool:
	for event in events:
		if event.type == "damage" and event.get("move_id") == "identity:misdreavus:misdreavus_hex_follow":
			return true
	return false
