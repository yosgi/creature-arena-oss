extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	var config = BattleConfig.load_default()
	var index = ContentIndex.load_default()
	var sprites := SpriteLibrary.new()
	check(config.merge_issues.is_empty() and index.tier_of_family("ledyba") == "common", "the evolution line loads from the ordinary egg pool")
	for id in ["ledyba", "ledian"]:
		var sprite = sprites.get_sprite_set(String(index.form(id).sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "%s has its own walk animation" % id)

	var sim = BattleSim.new(config, 16501, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["ledyba","pikachu","totodile"]},
		{"side":"a2","team":"A","roster":["chikorita","squirtle","sentret"]},
		{"side":"b1","team":"B","roster":["charmander","bulbasaur","pidgey"]},
		{"side":"b2","team":"B","roster":["hoothoot","rattata","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		sim.get_active_unit(side).state = "idle"
	var unit = sim.get_active_unit("a1")
	var mate = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	var far_rival = sim.get_active_unit("b2")
	unit.position = Vector2(220, 400)
	mate.position = Vector2(280, 400)
	rival.position = Vector2(220, 280)
	far_rival.position = Vector2(420, 120)
	unit.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", unit.id).is_empty(), "stage one can charge but cannot cast")
	for stage in [1, 2]:
		check(unit.move_ids.size() == 2, "only two ordinary skills")
		unit.current_move_id = unit.move_ids[1]
		sim.resolve_attack(unit)
		var status := "defense_up_1" if stage == 1 else "fortify"
		check(unit.has_status(status) and mate.has_status(status) and not rival.has_status(status), "the barrier benefits nearby teammates only")
		var barrier: String = unit.move_ids[1]
		unit.move_cooldowns[barrier] = 6.0
		sim.apply_hit(unit, rival, unit.move_ids[0])
		check(float(unit.move_cooldowns[barrier]) < 6.0, "Silver Wind earns back barrier cooldown")
		var after: float = unit.move_cooldowns[barrier]
		sim.apply_hit(unit, rival, unit.move_ids[0])
		check(is_equal_approx(float(unit.move_cooldowns[barrier]), after), "the barrier recovery has an internal cooldown")
		if stage == 1:
			sim.evolve_unit(unit)
			unit.state = "idle"
	for side in sim.sides:
		sim.get_active_unit(side).speed = 0
		sim.get_active_unit(side).move_ids.clear()
	var move_id: String = unit.signature_move_id
	sim.start_signature(unit, move_id, rival.position)
	for i in 53:
		sim.step()
	var pulsed := false
	for event in sim.drain_events():
		if event.type == "ultimate_pulse" and event.move_id == move_id:
			pulsed = true
	check(pulsed and unit.state == "channeling", "Bug Buzz uses directional pulses and roots its caster")
	sim.apply_status(unit, "stun", 1.0, rival.id)
	sim.step()
	check(sim.ultimate_effects.is_empty(), "a stun interrupts the remaining Bug Buzz pulses")
	var switch_sim = BattleSim.new(config, 16502, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["pikachu","ledyba","totodile"]},
		{"side":"opponent","roster":["charmander","bulbasaur","pidgey"]}]})
	var ally = switch_sim.get_active_unit("player")
	ally.state = "idle"
	switch_sim.apply_shield(ally, 2.0, 0.4)
	switch_sim.summon_partner("player", "player_1", 5.0)
	check(ally.has_status("crit_guard") and is_equal_approx(ally.shield_reduction, 0.4), "Safeguard adds crit protection without weakening a stronger shield")
	if failures == 0:
		print("PASS test_johto_ledyba")
	quit(failures)
