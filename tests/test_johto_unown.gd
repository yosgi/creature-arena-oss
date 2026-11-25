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
	var sim = BattleSim.new(cfg, 20124, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["unown","marill","sentret"]},
		{"side":"opponent","roster":["umbreon","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var glyph = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(rival)
	rival.speed = 0
	glyph.position = Vector2(220,420)
	rival.position = Vector2(220,310)
	rival.max_hp = 5000
	rival.hp = 5000
	check(glyph.is_final_stage() and glyph.type == "psychic", "Unown has one Johto battle stage")
	for move_id in glyph.move_ids + [glyph.signature_move_id, glyph.partner_skill_id]:
		check(cfg.move(move_id).get("canon", {}).get("api_id") == "hidden-power", "all four move patterns keep the one legal source move")
	sim.identity.on_enter(sim, glyph)
	for i in 6:
		glyph.position.x += 13
		sim.step()
	check(glyph.counter("glyph_charge") == 1, "moving 78 units traces one glyph")
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(glyph, rival, glyph.move_ids[0]) == 0 and glyph.counter("glyph_charge") == 1, "Protect blocks Hidden Power without spending the glyph")
	sim.remove_status(rival, "protect", "test")
	sim.apply_hit(glyph, rival, glyph.move_ids[1])
	check(glyph.counter("glyph_charge") == 0 and glyph.has_status("partner_guard"), "Fighting coverage spends the glyph on protection")
	glyph.position = Vector2(220, 440)
	rival.position = Vector2(220, 300)
	glyph.current_move_id = glyph.move_ids[1]
	glyph.target_id = rival.id
	sim.resolve_attack(glyph)
	check(sim.projectiles.size() == 3, "Hidden Power Fan launches three separate shots")
	if sim.projectiles.size() == 3:
		var middle: Vector2 = sim.projectiles[1].velocity
		check(middle.normalized().is_equal_approx(Vector2.UP), "the middle shot covers the aim line against a stationary target")
	sim.projectiles.clear()
	rival.type = "fire"
	glyph.position = Vector2(220,410)
	rival.position = Vector2(220,347)
	sim.start_signature(glyph, glyph.signature_move_id, rival.position)
	var pulses := 0
	var bolts := 0
	for i in 115:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == glyph.signature_move_id:
				pulses += 1
			if event.type == "projectile_launched" and event.get("move_id") == glyph.signature_move_id:
				bolts += 1
	check(pulses == 4 and bolts == 4, "Orbit releases four independent projectiles")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.apply_shield(ally, 2.0, .4)
	sim.summon_partner("player", glyph.id, 5.0)
	check(ally.has_status("crit_guard") and is_equal_approx(ally.shield_reduction, .4), "Ward grants critical protection without replacing a stronger shield")
	if failures == 0:
		print("PASS test_johto_unown")
	quit(failures)
