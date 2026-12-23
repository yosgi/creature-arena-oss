extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var cfg
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	cfg = BattleConfig.load_default()
	var index = ContentIndex.load_default()
	var sprites := SpriteLibrary.new()
	check(cfg.merge_issues.is_empty() and index.tier_of_family("chinchou") == "uncommon", "line is registered in the uncommon egg pool")
	for form in ["chinchou", "lanturn"]:
		var sprite = sprites.get_sprite_set(String(index.form(form).sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "%s uses its own sprite" % form)
	_test_current()
	_test_discharge_and_support()
	if failures == 0:
		print("PASS test_johto_chinchou")
	quit(failures)

func battle(lead: String = "chinchou", opposing: String = "squirtle"):
	var reserve := "chinchou" if lead != "chinchou" else "pikachu"
	var sim = BattleSim.new(cfg, 17017, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":[lead,reserve,"spinarak"]},
		{"side":"opponent","roster":[opposing,"bulbasaur","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		sim.get_active_unit(side).state = "idle"
	return sim

func _test_current() -> void:
	for stage in [1,2]:
		var sim = battle()
		var unit = sim.get_active_unit("player")
		var rival = sim.get_active_unit("opponent")
		if stage == 2:
			sim.evolve_unit(unit)
		check(unit.type == "water" and unit.secondary_type == "electric" and unit.move_ids.size() == 2, "both forms have dual typing and two ordinary moves")
		unit.hp -= 35
		sim.apply_hit(unit, rival, unit.move_ids[1])
		check(not unit.has_status("partner_guard"), "electric attack alone does not activate the guard")
		sim.apply_hit(unit, rival, unit.move_ids[0])
		check(unit.counter("current") == 1, "water hit banks one charge")
		sim.apply_hit(unit, rival, unit.move_ids[1])
		check(unit.counter("current") == 0 and unit.has_status("partner_guard"), "electric hit spends charge for protection")
		var recovered := false
		for event in sim.drain_events():
			if event.type == "heal" and event.get("unit_id") == unit.id:
				recovered = true
		check(recovered == (stage == 2), "only Lanturn recovers HP when spending, even when the target reflects damage")
	var immune = battle("chinchou", "geodude")
	var caster = immune.get_active_unit("player")
	var ground = immune.get_active_unit("opponent")
	immune.apply_hit(caster, ground, caster.move_ids[0])
	immune.apply_hit(caster, ground, caster.move_ids[1])
	check(ground.hp < ground.max_hp and caster.counter("current") == 0 and caster.has_status("partner_guard"), "resisted hits still build and spend Electric charge")

func _test_discharge_and_support() -> void:
	var sim = battle()
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(unit)
	unit.state = "idle"
	unit.position = Vector2(240, 400)
	rival.position = Vector2(240, 344)
	for battler in [unit,rival]:
		battler.speed = 0
		battler.move_ids.clear()
	rival.max_hp = 10000
	rival.hp = 10000
	sim.start_signature(unit, unit.signature_move_id, unit.position)
	var bolts := 0
	for i in 95:
		sim.step()
		for event in sim.drain_events():
			if event.type == "projectile_launched" and event.move_id == unit.signature_move_id:
				bolts += 1
	check(bolts == 4 and rival.hp < 10000, "Discharge launches four real projectiles")
	check(sim.field_zones.size() == 1 and sim.field_zones[0].kind == "electric", "Discharge leaves an electric field")
	var support = battle("pikachu")
	var ally = support.get_active_unit("player")
	ally.hp -= 30
	var before: int = ally.hp
	support.summon_partner("player","player_1",5.0)
	check(ally.hp > before and ally.has_status("regen"), "Aqua Ring heals and starts regeneration on the main battler")
