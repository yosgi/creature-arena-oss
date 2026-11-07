extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _duel(cfg):
	var sim = BattleSim.new(cfg, 21513, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["sneasel","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var flanker = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	flanker.position = Vector2(220,420)
	rival.position = Vector2(220,330)
	rival.max_hp = 5000
	rival.hp = 5000
	return sim


func _initialize() -> void:
	var data: Dictionary = BattleConfig.load_default().data.duplicate(true)
	data.damage.variance = 0.0
	data.combat.crit.base_rate = 0.0
	data.combat.crit.stage_rates[0] = 0.0
	var cfg = BattleConfig.from_dict(data)
	var sim = _duel(cfg)
	var flanker = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(flanker.type == "dark" and flanker.secondary_type == "ice" and flanker.is_final_stage(), "only Johto's Dark/Ice Sneasel is in the line")
	check(cfg.type_multiplier("fighting", flanker.type, flanker.secondary_type) == 4.0, "Fighting remains a fourfold weakness")
	flanker.speed = 133
	rival.position = Vector2(220,360)
	var start: Vector2 = flanker.position
	sim.apply_hit(flanker, rival, flanker.move_ids[1])
	check(flanker.position == start, "a normal Feint Attack cannot reposition")
	sim.apply_hit(flanker, rival, flanker.move_ids[0])
	check(rival.has_status("slow"), "a damaging Ice Shard slows")
	sim.apply_hit(flanker, rival, flanker.move_ids[1])
	check(flanker.position != start and is_equal_approx(flanker.position.y, rival.position.y) and flanker.has_status("partner_speed"), "hitting a slowed enemy moves Sneasel to its flank")
	sim.apply_status(rival, "attack_up_2", 4.0, rival.id)
	sim.apply_status(rival, "speed_up_2", 4.0, rival.id)
	sim.apply_shield(rival, 2.0, 0.4)
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", flanker.id, 5.0)
	check(not rival.has_status("attack_up_2") and not rival.has_status("speed_up_2") and rival.has_shield(), "Snatch removes positive stat stages and preserves the shield")
	check(flanker.has_status("partner_speed") and not sim.get_active_unit("player").has_status("partner_speed"), "Snatch speeds the partner only")
	_check_axel(cfg)
	if failures == 0:
		print("PASS test_johto_sneasel")
	quit(failures)


func _check_axel(cfg) -> void:
	var sim = _duel(cfg)
	var flanker = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.start_signature(flanker, flanker.signature_move_id, Vector2(220,322))
	var hp: int = rival.hp
	for i in 36:
		sim.step()
	check(rival.hp == hp, "Triple Axel does not damage on initial release")
	var centers: Array[Vector2] = []
	var damage: Array[int] = []
	for i in 99:
		sim.step()
		for event in sim.drain_events():
			if event.get("move_id") != flanker.signature_move_id:
				continue
			if event.type == "ultimate_pulse":
				centers.append(event.center)
			elif event.type == "damage":
				damage.append(event.amount)
	check(centers.size() == 3 and centers[0].y > centers[1].y and centers[1].y > centers[2].y, "Triple Axel advances through three landings")
	check(damage.size() == 3 and damage[0] < damage[1] and damage[1] < damage[2], "the three kicks do strictly escalating base damage")
	sim = _duel(cfg)
	flanker = sim.get_active_unit("player")
	rival = sim.get_active_unit("opponent")
	sim.start_signature(flanker, flanker.signature_move_id, rival.position)
	for i in 64:
		sim.step()
	hp = rival.hp
	sim.apply_status(flanker, "stun", .65, rival.id)
	for i in 65:
		sim.step()
	check(rival.hp == hp and sim.ultimate_effects.is_empty(), "stun interrupts the remaining kicks")
