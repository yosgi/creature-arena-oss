extends SceneTree
# suite: needs-art
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UV := preload("res://scripts/view/unit_view.gd")
const SL := preload("res://scripts/view/sprite_library.gd")
const CM := preload("res://scripts/view/combat_motion.gd")
var cfg
var sprites = SL.new()
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	cfg = BC.load_default()
	_test_templates()
	_test_frame_alignment_and_recovery()
	_test_volley_and_interrupts()
	_test_projection_and_isolation()
	_test_all_forms_and_fallback()
	if failures.is_empty():
		print("PASS test_combat_expression: %d checks" % checks)
		quit(0)
	else:
		for message in failures:
			printerr("FAIL: ", message)
		quit(1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func fixture(family: String = "pikachu", flipped: bool = false) -> Dictionary:
	var sim = BS.new(cfg, 9420, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [family]}, {"side": "opponent", "roster": ["squirtle"]}]})
	var unit = sim.get_active_unit("player")
	unit.state = "idle"
	unit.position = Vector2(180, 380)
	unit.facing = Vector2.RIGHT
	var view = UV.new()
	view.status_defs = cfg.section("statuses")
	view.init_from_unit(unit, sprites.get_for_creature(cfg.creature(family)), flipped)
	return {"sim": sim, "unit": unit, "view": view}

func _test_templates() -> void:
	for spec in [["pikachu", "light"], ["snorlax", "heavy"], ["gastly", "floating"], ["pidgey", "flying"]]:
		var f := fixture(spec[0])
		check(f.view.motion.style == spec[1], "%s selects %s" % spec)
	var motion = CM.new()
	motion.configure("charmander", 17, "fire", "")
	check(motion.style == "light", "small ground form is light")
	motion.configure("charizard", 22, "fire", "flying")
	check(motion.style == "flying", "evolved flying form changes presentation template")
	motion.configure("dodrio", 19, "normal", "flying")
	check(motion.style != "flying", "ground-running bird does not hover")
	motion.configure("unknown", 28, "normal", "")
	check(motion.style == "heavy", "unknown large body gets a safe generic template")

func _test_frame_alignment_and_recovery() -> void:
	var f := fixture()
	var view = f.view
	var unit = f.unit
	var anim = view.sprites.get_anim("attack")
	check(anim.hit_frame == 3 and anim.rush_frame == 1 and anim.return_frame == 6, "real Pikachu attack retains its PMD timing markers")
	view.on_attack_started("test", "opponent_0", 0.6, "melee")
	unit.state = "attacking"
	view.update(0.30, unit)
	check(view._attack_frame_time(anim) < anim.impact_time(), "preparation does not show the impact frame early")
	view.update(0.30, unit)
	check(is_equal_approx(view._attack_frame_time(anim), anim.impact_time()), "hit frame aligns with the actual windup end")
	check(view.motion.offset.x > 0.0, "contact strike leans toward its actual facing")
	view.on_attack_released("test")
	view.hit_stop(0.06)
	var before: float = view._attack_frame_time(anim)
	view.update(0.03, unit)
	check(is_equal_approx(view._attack_frame_time(anim), before), "impact hold respects existing visual hit-stop")
	unit.state = "approaching"
	unit.position += Vector2(12, 8)
	view.update(0.05, unit)
	check(view.anim_name == "attack" and view.position == unit.position, "return frames continue while authoritative movement keeps updating")
	view.update(0.35, unit)
	check(view.anim_name == "walk" and view.motion.phase == "", "normal locomotion resumes after bounded recovery")
	view.on_attack_started("bolt", "opponent_0", 0.4, "projectile")
	view.on_attack_released("bolt")
	view.update(0.01, unit)
	check(view.motion.offset.x < 0.0, "projectile release recoils away from the shot")
	var partial = SL.SpriteAnim.new()
	partial.set_durations(PackedFloat32Array([0.1, 0.1, 0.1, 0.1]))
	partial.return_frame = 0
	view.motion.recovery = view.motion.recovery_duration * 0.2
	check(view._attack_frame_time(partial) >= partial.impact_time(), "partial legacy metadata does not rewind return frames")

func _test_volley_and_interrupts() -> void:
	var f := fixture()
	var view = f.view
	var unit = f.unit
	unit.state = "idle"
	view.on_attack_started("burst", "opponent_0", 0.2, "volley")
	view.on_attack_released("burst")
	view.update(0.3, unit)
	view.on_attack_released("burst")
	check(view.motion.recovering() and view.motion.windup == 0.2, "later volley shot reuses a short release without starting a new windup")
	for i in 40:
		view.on_attack_released("burst")
		view.update(1.0 / 60.0, unit)
		check(view.motion.offset.length() <= 8.001, "dense volley cannot accumulate unbounded recoil")
	view.on_attack_started("cast", "opponent_0", 0.8, "status")
	unit.state = "attacking"
	view.update(0.1, unit)
	unit.state = "idle"
	unit.statuses["sleep"] = 1.0
	view.update(0.02, unit)
	check(view.motion.phase == "" and view.motion.offset == Vector2.ZERO, "sleep cancels the visual action without completing a strike")
	unit.statuses.clear()
	view.on_damaged(false)
	check(view.motion._hurt == 0.0, "light damage does not add body recoil")
	view.on_damaged(false, Vector2.LEFT)
	view.update(0.01, unit)
	check(view.motion.offset.x < 0.0 and view.hurt_timer == 0.0,
		"light damage gives a small directional reaction without interrupting the action")
	view.on_damaged(true, Vector2.LEFT)
	view.update(0.01, unit)
	check(view.motion.offset.x < 0.0, "heavy damage recoil follows the incoming attack direction")
	view.start_faint()
	check(view.motion.phase == "", "fainting cancels an old attack pose")

func _test_projection_and_isolation() -> void:
	var normal := fixture("pikachu")
	var flipped := fixture("pikachu", true)
	for f in [normal, flipped]:
		f.unit.state = "attacking"
		f.view.on_attack_started("contact", "opponent_0", 0.2, "melee")
		f.view.update(0.2, f.unit)
	check(normal.view.motion.offset.x > 0 and flipped.view.motion.offset.x < 0, "opponent viewpoint flips pose direction with the sprite")
	var f := fixture("snorlax")
	var before: Dictionary = f.sim.snapshot("player")
	var rng_state: int = f.sim.rng.state
	for i in 240:
		if i % 60 == 0:
			f.view.on_attack_started("contact", "opponent_0", 0.3, "melee")
		f.view.update(1.0 / 60.0, f.unit)
		check(f.view.position == f.unit.position and f.view.motion.offset.length() <= 8.001, "pose remains separate from authoritative position")
	check(f.sim.snapshot("player") == before and f.sim.rng.state == rng_state, "view animation cannot change HP, positions, cooldowns, battle RNG or snapshots")

func _test_all_forms_and_fallback() -> void:
	var motion = CM.new()
	for family in cfg.section("creatures"):
		var creature: Dictionary = cfg.creature(family)
		for stage in (creature.get("evolution", {}) as Dictionary).get("stages", []):
			motion.configure(str(stage.get("form_id", family)), float(creature.get("radius", 18.0)), str(creature.get("type", "")), str(creature.get("secondary_type", "")))
			check(CM.PROFILES.has(motion.style), "%s stage has a motion fallback" % family)
	var library = SL.new()
	library.force_placeholders = true
	var f := fixture()
	f.view.sprites = library.get_for_creature(cfg.creature("pikachu"))
	f.view.on_attack_started("fallback", "opponent_0", 0.4)
	f.unit.state = "attacking"
	f.view.update(0.2, f.unit)
	check(f.view.current_texture() != null, "missing artwork still uses existing placeholder frames")
	for style in CM.PROFILES:
		motion.style = style
		motion.profile = CM.PROFILES[style]
		motion.cancel()
		for i in 180:
			motion.advance(1.0 / 60.0, 1.0 / 60.0, "idle", "", Vector2.RIGHT)
			check(motion.stretch.x >= 0.94 and motion.stretch.y <= 1.06 and motion.offset.length() <= 8.001, "template pose stays within small geometric bounds")
		motion.advance(0.1, 0.1, "fainted", "", Vector2.RIGHT)
		check(motion.offset == Vector2.ZERO and motion.stretch == Vector2.ONE, "fainted body has no idle hover or breathing")
