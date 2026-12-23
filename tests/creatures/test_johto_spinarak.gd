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
	var idx = ContentIndex.load_default()
	var sprites := SpriteLibrary.new()
	check(cfg.merge_issues.is_empty() and idx.tier_of_family("spinarak") == "common", "family and ordinary egg load")
	for id in ["spinarak", "ariados"]:
		var sprite = sprites.get_sprite_set(String(idx.form(id).sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "%s uses its own animations" % id)
	_test_venom()
	_test_web()
	if failures == 0:
		print("PASS test_johto_spinarak")
	quit(failures)

func duel(with_partner: bool = false):
	var team := ["pikachu", "spinarak", "ledyba"] if with_partner else ["spinarak", "pikachu", "ledyba"]
	var sim = BattleSim.new(cfg, 16705, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":team},
		{"side":"opponent","roster":["squirtle","bulbasaur","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	unit.state = "idle"
	rival.state = "idle"
	unit.position = Vector2(240, 400)
	rival.position = Vector2(240, 340)
	return sim

func _test_venom() -> void:
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(unit.move_style == "ranged", "Spinarak uses the ranged movement stance")
	sim.apply_hit(unit, rival, unit.move_ids[0])
	check(not rival.has_status("poisoned"), "Poison Sting alone does not poison")
	unit.current_move_id = unit.move_ids[1]
	unit.target_id = rival.id
	sim.resolve_attack(unit)
	check(rival.has_status("slow"), "String Shot lands a real slow")
	sim.apply_hit(unit, rival, unit.move_ids[0])
	check(rival.has_status("poisoned"), "Poison Sting cashes in the slow")
	sim.evolve_unit(unit)
	check(unit.move_style == "melee" and unit.move_ids.size() == 2, "Ariados shifts toward melee with the same two slots")
	sim.remove_status(rival, "slow", "test")
	sim.remove_status(rival, "poisoned", "test")
	sim.apply_hit(unit, rival, unit.move_ids[1])
	check(rival.has_status("slow"), "first needle hit slows")
	sim.remove_status(rival, "slow", "test")
	sim.apply_hit(unit, rival, unit.move_ids[1])
	check(not rival.has_status("slow"), "the rest of the same volley cannot keep refreshing slow")
	sim.apply_status(rival, "slow", 1.0, unit.id)
	sim.apply_hit(unit, rival, unit.move_ids[0])
	check(rival.has_status("poisoned"), "Cross Poison poisons slowed enemies")

func _test_web() -> void:
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(unit)
	unit.state = "idle"
	unit.move_ids.clear()
	rival.move_ids.clear()
	unit.speed = 0
	rival.speed = 0
	rival.hp = 10000
	rival.max_hp = 10000
	sim.start_signature(unit, unit.signature_move_id, unit.position)
	for i in 32:
		sim.step()
	check(rival.has_status("slow"), "Infestation's first effective hit slows")
	var original: Vector2 = unit.position
	unit.position += Vector2(80, 0)
	rival.position += Vector2(80, 0)
	var first_center := Vector2.ZERO
	for i in 24:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.move_id == unit.signature_move_id:
				first_center = event.center
	check(first_center != original and first_center == unit.position, "the aura follows the caster instead of its original warning")
	var support = duel(true)
	var enemy = support.get_active_unit("opponent")
	support.summon_partner("player", "player_1", 5.0)
	check(enemy.has_status("slow") and enemy.has_status("rooted") and not support.get_active_unit("player").has_status("slow"), "Sticky Web slows and roots only the opposing battler")
