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
	var sim = BattleSim.new(cfg, 21913, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["slugma","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var slug = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	slug.position = Vector2(220,440)
	rival.position = Vector2(220,300)
	rival.max_hp = 5000
	rival.hp = 5000
	slug.signature_charge = 1.0
	check(slug.type == "fire" and slug.secondary_type == "" and sim.rules.find_signature_card("player", slug.id).is_empty(), "Slugma starts as pure Fire and cannot release a banked ultimate")
	sim.apply_hit(slug, rival, slug.move_ids[1])
	check(not rival.has_status("attack_down_1"), "Smog requires a burn to lower Attack")
	sim.apply_hit(slug, rival, slug.move_ids[0])
	sim.apply_hit(slug, rival, slug.move_ids[1])
	check(rival.has_status("burn") and rival.has_status("attack_down_1"), "Flame Burst sets up Smog")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", slug.id, 5.0)
	check(rival.has_status("sleep") and is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.58), "Yawn sleeps a foe and advances one allied move")
	sim.return_partner("player", "timeout")
	sim.evolve_unit(slug)
	sim.swap_in("player", slug.id, false)
	slug.state = "idle"
	slug.action_cooldown = 120.0
	slug.speed = 0
	slug.position = Vector2(220,440)
	check(slug.form_id == "magcargo" and slug.type == "fire" and slug.secondary_type == "rock", "Magcargo gains Rock on evolution")
	check(cfg.type_multiplier("water", slug.type, slug.secondary_type) == 4.0 and cfg.type_multiplier("ground", slug.type, slug.secondary_type) == 4.0, "Magcargo keeps both fourfold weaknesses")
	check(sim.rules.find_signature_card("player", slug.id).get("move_id") == "johto_magcargo_fire_spin", "Magcargo can release its banked ultimate")
	sim.remove_status(rival, "burn", "test")
	sim.apply_hit(slug, rival, slug.move_ids[0])
	check(sim.zones.is_empty() and rival.has_status("burn"), "first Lava Plume ignites without leaving magma")
	sim.apply_hit(slug, rival, slug.move_ids[0])
	var zone_center: Vector2 = rival.position
	check(sim.zones.size() == 1 and sim.zones[0].position == zone_center and not sim.zones[0].follow, "the follow-up leaves a fixed magma patch")
	sim.apply_hit(slug, rival, slug.move_ids[1])
	check(slug.has_status("partner_guard"), "Ancient Power reinforces Magcargo after a distant hit")
	rival.position = Vector2(210,312)
	var point: Vector2 = rival.position
	sim.start_signature(slug, slug.signature_move_id, point)
	var hits := 0
	var locked := true
	for i in 137:
		if i == 75:
			rival.position.x = 340
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == slug.signature_move_id:
				hits += 1
				locked = locked and event.center.is_equal_approx(point)
	check(hits == 5 and locked and not sim.field_zones.is_empty() and sim.field_zones[0].kind == "lava", "Fire Spin pulses five times at the fixed point and leaves lava")
	sim.swap_in("player", ally.id, false)
	ally.hp -= 30
	var hp: int = ally.hp
	sim.summon_partner("player", slug.id, 5.0)
	check(ally.hp > hp and ally.has_status("partner_guard") and not rival.has_status("partner_guard"), "Recover heals and protects an allied fighter")
	if failures == 0:
		print("PASS test_johto_slugma")
	quit(failures)
