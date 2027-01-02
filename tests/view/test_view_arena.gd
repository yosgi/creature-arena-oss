extends SceneTree
# suite: needs-art

# The arena view, driven by mocks. Covers layout and the mapping between world and screen for both
# perspectives; whole battles with sprites or placeholders, locally or remotely; evolution,
# partners, barrels, statuses, signatures and aim previews; interpolation; language switching; 2v2
# colours, labels and effect density; every vfx profile with full and reduced effects; body sizes;
# entrance, recall and faint; and the end beats. No error or warning may appear. Sim and view are
# stepped by hand with a fixed dt, then one frame is awaited so that _draw runs.

const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const MockSim := preload("res://tests/support/view_mock_sim.gd")
const UiMock := preload("res://tests/support/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const DT := 1.0 / 30.0


var failures: Array[String] = []
var checks := 0
var logger := CaptureLogger.new()
var draw_count := 0


func _initialize() -> void:
	OS.add_logger(logger)
	# Content keys may be incomplete, so silence that warning; test_ui_hud checks battle.*
	Loc.warn_missing = false
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_layout()
	_test_camera_motion()
	_test_speed_trails()
	_test_sky_flight_pose()
	_test_projectile_paths()
	_test_flip_mapping()
	await _test_barrel_partner_coords()
	await _test_laid_floor()
	await _run_battle(false, true, "player", false)
	await _run_battle(true, false, "opponent", false)
	await _run_battle(false, true, "opponent", true)
	await _test_v3_events()
	await _test_evolution_low_effects()
	await _test_auto_signature()
	await _test_aim_preview_shapes()
	await _test_remote_interpolation()
	await _test_remote_turn_stability()
	await _test_effect_prewarm()
	await _test_locale_switch()
	await _test_2v2_flip_and_colors()
	await _test_2v2_label_avoidance()
	await _test_2v2_battle()
	await _test_vfx_profiles()
	await _test_v5_status_and_effects()
	await _test_status_sprites()
	await _test_ultimate_pattern_visuals()
	await _test_ultimate_layers()
	await _test_scizor_cross_cut()
	await _test_ultimate_kick_cap()
	await _test_impact_direction()
	await _test_combat_circle_cues()
	await _test_crit_feedback()
	await _test_visual_scale()
	_test_large_sprite_sizing()
	_test_charizard_silhouette()
	await _test_enter_recall_faint_fx()
	await _test_scene_moments()
	Loc.set_locale("en")
	OS.remove_logger(logger)
	_check(draw_count > 100, "unit layer actually drawn (%d)" % draw_count)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("test_view_arena: OK (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: " + f)
		print("test_view_arena: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures.append(msg)


# For sprites from the optional effect atlases (assets/ASSETS.md); skipped when an atlas is not installed.
func _check_atlas(cond: bool, msg: String) -> void:
	for path in AssetVfx.SHEETS.values():
		if not ResourceLoader.exists(path):
			return
	_check(cond, msg)


func _test_large_sprite_sizing() -> void:
	var lib := SpriteLibrary.new()
	var v := UnitView.new()
	v.position = Vector2(240, 340)
	v.radius = 25.8
	v.scale_shown = 1.55
	v.visual_scale = 1.55
	v.sprites = lib.get_sprite_set("res://assets/pokemon/gyarados", Color.WHITE)
	var tex: Texture2D = v.current_texture()
	_check(tex != null and not v.sprites.is_placeholder, "sizing uses the real Gyarados sprite")
	if tex == null:
		return
	var old_rect: Rect2 = v.sprite_rect(tex, v.current_scale(), lib.get_placeholder(Color.WHITE))
	var new_rect: Rect2 = v.sprite_rect(tex, v.current_scale())
	var foot: Vector2 = v.sprites.foot_offset / tex.get_size() + Vector2(0.5, 0.5)
	_check(new_rect.size.x < old_rect.size.x * 0.60, "oversized silhouette takes up less arena space")
	_check((new_rect.position + new_rect.size * foot).is_equal_approx(v.position), "oversized sprite keeps its foot anchor")
	var silhouette: float = v.sprites.arena_silhouette.z * new_rect.size.y / tex.get_height()
	_check(v.head_height() > silhouette and v.head_height() < silhouette + 16.0, "HP bar clears the scaled standing silhouette")
	_check(is_equal_approx(v.radius, 25.8), "view resizing leaves the combat radius intact")
	v.sprites = lib.get_sprite_set("res://assets/pokemon/lapras", Color.WHITE)
	v.visual_scale = 1.32
	tex = v.current_texture()
	var lapras_rect := v.sprite_rect(tex)
	foot = v.sprites.foot_offset / tex.get_size() + Vector2(0.5, 0.5)
	_check(is_equal_approx(lapras_rect.size.x, tex.get_width() * UnitView.SPRITE_SCALE * 0.8), "Lapras uses the same 20 percent oversized sprite reduction")
	_check((lapras_rect.position + lapras_rect.size * foot).is_equal_approx(v.position), "Lapras keeps its foot anchor")
	v.sprites = lib.get_sprite_set("res://assets/pokemon/pikachu", Color.WHITE)
	tex = v.current_texture()
	_check(tex != null and v.sprite_rect(tex, 1.0).size.is_equal_approx(tex.get_size() * UnitView.SPRITE_SCALE),
		"ordinary sprites keep the standard draw scale")


func _test_charizard_silhouette() -> void:
	var lib := SpriteLibrary.new()
	var v := UnitView.new()
	v.position = Vector2(220, 300)
	v.sprites = lib.get_sprite_set("res://assets/pokemon/charizard", Color.WHITE)
	var tex: Texture2D = v.current_texture()
	_check(tex != null and not v.sprites.is_placeholder, "Charizard silhouette uses the real sprite")
	if tex == null:
		return
	var standard := v.sprite_rect(tex, 1.0, lib.get_placeholder(Color.WHITE))
	var slim := v.sprite_rect(tex)
	_check(slim.size.x < standard.size.x and is_equal_approx(slim.size.y, standard.size.y), "Charizard is narrowed at the original height")
	var feet := Vector2(0.5, 0.5) + Vector2(v.sprites.foot_offset) / tex.get_size()
	_check((slim.position + slim.size * feet).is_equal_approx(v.position), "Charizard's narrower drawing retains its foot anchor")
	v.motion.configure("charizard", 24.2, "fire", "flying")
	v.motion.advance(DT, DT, "approaching", "", Vector2.RIGHT)
	_check(v.motion.offset.x > 2.0 and float(v.motion.profile.walk_rate) > 1.0, "Charizard's movement pose leans forward and cycles faster")
	v.motion.configure("pidgeot", 24.2, "normal", "flying")
	v.motion.advance(DT, DT, "approaching", "", Vector2.RIGHT)
	_check(is_zero_approx(v.motion.offset.x) and is_equal_approx(float(v.motion.profile.walk_rate), 1.0), "other flying forms keep their movement profile")


func _make_view(sim, lib = null) -> Node2D:
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.setup(sim, lib if lib != null else SpriteLibrary.new())
	# Step by hand with a fixed dt and disable _process, because headless frame times vary
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.get_node("World/Units").draw.connect(func() -> void: draw_count += 1)
	return view


func _tick_view(view: Node2D, dt: float) -> void:
	view._process(dt)
	view.get_terrain_renderer()._process(dt)
	view.get_effect_layer()._process(dt)
	view.get_pixel_effect_layer()._process(dt)


func _pump(sim, view: Node2D, frames: int = 1) -> void:
	for i in frames:
		sim.advance(DT)
		for ev in sim.drain_events():
			view.handle_event(ev)
		_tick_view(view, DT)


func _drain(sim, view: Node2D) -> void:
	for ev in sim.drain_events():
		view.handle_event(ev)


func _test_ultimate_pattern_visuals() -> void:
	var sim = MockSim.new()
	var view := _make_view(sim)
	var caster = view.get_unit_view("player_0")
	view.handle_event({"type": "signature_telegraph", "telegraph_id": "pose_check", "unit_id": "player_0",
		"side": "player", "move_id": "thunderbolt", "shape": "circle", "center": Vector2(240, 240),
		"origin": Vector2(240, 350), "direction": Vector2.UP, "radius": 70.0, "length": 110.0,
		"width": 0.0, "windup": 1.0})
	_check(view._camera_target_zoom > 1.0, "signature windup cues the camera push")
	_check(caster.anim_name == "attack" and caster.call("_anim_for_state", "channeling") == "attack",
		"signature uses the caster's attack sprite animation")
	var patterns := ["status", "healing", "channel", "orbit", "dash", "rage", "delayed", "aura", "counter",
		"ricochet", "clones", "slam", "laser", "orb", "storm", "spikes", "ring"]
	for pattern in patterns:
		view.get_effect_layer().clear()
		view.get_pixel_effect_layer().clear()
		view.handle_event({"type": "ultimate_pattern_started", "unit_id": "player_0", "side": "player",
			"move_id": "thunderbolt", "pattern": pattern, "center": Vector2(240, 240), "duration": 2.0})
		_check(view.get_effect_layer().effect_count() > 0, "%s has a cast visual" % pattern)
		if not ["status", "healing", "rage"].has(pattern):
			view.get_effect_layer().clear()
			view.get_pixel_effect_layer().clear()
			view.handle_event({"type": "ultimate_pulse", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt",
				"pattern": pattern, "center": Vector2(240, 240), "origin": Vector2(240, 350), "direction": Vector2.UP,
				"radius": 75.0, "length": 120.0, "width": 55.0, "line": ["channel", "laser", "dash", "ricochet"].has(pattern),
				"pulse": 0, "hit_ids": []})
			_check(view.get_effect_layer().effect_count() + view.get_pixel_effect_layer().effect_count() > 0,
				"%s has an impact visual" % pattern)
	_tick_view(view, DT)
	await process_frame
	view.queue_free()


# Every signature pattern: with full effects at least 2 sprite layers, frame stops and a shake or
# flash; with reduced effects one sprite and none of those. Healing and guarding flash but never
# shake.
const ULT_TYPES := {"slam": "ground", "quake": "ground", "spikes": "rock", "laser": "water", "channel": "fire",
	"storm": "ice", "aura": "grass", "healing": "normal", "counter": "ghost", "rage": "normal", "dash": "fighting",
	"ricochet": "flying", "clones": "bug", "ring": "poison", "orb": "fire", "delayed": "psychic", "status": "dark", "orbit": "electric"}


func _ult_move(view: Node2D, pattern: String) -> String:
	var id := "test_ult_" + pattern
	var line := pattern in ["laser", "channel", "dash", "ricochet"]
	view._moves[id] = {"type": ULT_TYPES[pattern], "kind": "signature", "power": 0 if pattern == "healing" else 40,
		"ultimate_pattern": pattern, "shape": "line" if line else "circle", "radius": 80, "range": 220, "width": 56, "windup": 1.0}
	return id


func _ult_round(view: Node2D, pattern: String) -> Dictionary:
	var mid := _ult_move(view, pattern)
	var line := pattern in ["laser", "channel", "dash", "ricochet"]
	var hits: Array = [] if pattern == "healing" else ["opponent_0"]
	view.handle_event({"type": "signature_telegraph", "telegraph_id": "ul_" + pattern, "unit_id": "player_0", "side": "player",
		"move_id": mid, "shape": "line" if line else "circle", "center": Vector2(240, 240), "origin": Vector2(240, 350),
		"direction": Vector2.UP, "radius": 80.0, "length": 220.0, "width": 56.0, "windup": 1.0})
	var tele: Dictionary = view.get_ultimate_log().back()
	view.handle_event({"type": "signature_resolved", "telegraph_id": "ul_" + pattern, "unit_id": "player_0", "side": "player",
		"move_id": mid, "hit_ids": hits})
	var res: Dictionary = view.get_ultimate_log().back()
	var out := {"tele": int(tele["sprites"]), "resolve": int(res["sprites"]), "family": str(res["family"]),
		"shake": view.get_shake_strength(), "flash": view.get_flash_alpha(), "flash_color": view._flash_color,
		"stop": float(view.get_unit_view("opponent_0").hit_stop_left)}
	view.handle_event({"type": "ultimate_pattern_started", "unit_id": "player_0", "side": "player", "move_id": mid,
		"pattern": pattern, "center": Vector2(240, 240), "duration": 2.0})
	# Later pulses: let the first shake and flash end, then look at this pulse alone
	for i in 30:
		_tick_view(view, DT)
	view.get_ultimate_log().clear()
	view.handle_event({"type": "ultimate_pulse", "unit_id": "player_0", "side": "player", "move_id": mid, "pattern": pattern,
		"center": Vector2(240, 240), "origin": Vector2(240, 350), "direction": Vector2.UP, "radius": 90.0, "length": 200.0,
		"width": 56.0, "line": line, "pulse": 0, "hit_ids": hits})
	var log: Array = view.get_ultimate_log()
	out["pulse"] = int((log.back() as Dictionary)["sprites"]) if not log.is_empty() else -1
	out["pulse_shake"] = view.get_shake_strength()
	for i in 30:
		_tick_view(view, DT)
	return out


func _test_scizor_cross_cut() -> void:
	var view := _make_view(MockSim.new())
	var mid := "johto_scizor_x_scissor"
	view._moves[mid] = {"kind": "signature", "type": "bug", "ultimate_pattern": "clones"}
	var geometry := {"center": Vector2(220, 200), "origin": Vector2(220, 325), "direction": Vector2.UP, "radius": 76.0}
	var warning := geometry.duplicate()
	warning.merge({"type": "signature_telegraph", "telegraph_id": "scissor", "unit_id": "player_0", "side": "player",
		"move_id": mid, "shape": "circle", "windup": 1.11})
	for density in [1.0, 0.3]:
		view.set_effect_density(density)
		view.get_effect_layer().clear()
		view.get_pixel_effect_layer().clear()
		view.handle_event(warning)
		view.handle_event({"type": "signature_resolved", "telegraph_id": "scissor", "unit_id": "player_0",
			"move_id": mid, "geometry": geometry, "hit_ids": ["opponent_0"]})
		var effects: Array = view.get_effect_layer().get("_effects")
		var blades := effects.filter(func(effect: Dictionary) -> bool: return str(effect.get("style", "")).begins_with("cross_"))
		_check(blades.size() == 1 and blades[0].get("style") == "cross_cut" and bool(blades[0].get("released")),
			"X-Scissor replaces the generic burst with a cross cut at each effect setting")
		_check(view.get_pixel_effect_layer().effect_count() == 0 and view.get_flash_alpha() == 0.0,
			"X-Scissor does not use the generic elemental impact or a flash")
		view.handle_event({"type": "ultimate_pulse", "unit_id": "player_0", "move_id": mid,
			"pattern": "clones", "center": Vector2(260, 235), "origin": geometry["origin"],
			"radius": 55.0, "hit_ids": []})
		blades = effects.filter(func(effect: Dictionary) -> bool: return str(effect.get("style", "")).begins_with("cross_"))
		_check(blades.size() == 2 and blades[1].get("style") == "cross_echo", "clone pulses use a smaller follow-up blade")
		var prior_count: int = effects.size()
		view.handle_event({"type": "damage", "target_id": "opponent_0", "source_id": "player_0", "move_id": mid,
			"amount": 32, "max_hp": 200, "critical": true})
		_check(effects.size() == prior_count, "a critical X-Scissor leaves the blade silhouette free of the generic starburst")
		for i in 8:
			_tick_view(view, DT)
			await process_frame
	view.queue_free()


func _test_ultimate_layers() -> void:
	for low in [false, true]:
		var view := _make_view(MockSim.new())
		view.set_effect_density(0.3 if low else 1.0)
		_tick_view(view, DT)
		var tag := "low" if low else "full"
		for pattern in ULT_TYPES:
			# Reset the frame stop chain, so the previous pattern's limit does not interfere
			var target = view.get_unit_view("opponent_0")
			target.hit_stop_left = 0.0
			target.set("_hit_stop_chain", 0.0)
			var r := _ult_round(view, str(pattern))
			var fam := str(r["family"])
			if low:
				_check_atlas(int(r["tele"]) == 1, "%s %s: telegraph keeps only the floor circle (%d)" % [tag, pattern, r["tele"]])
				_check_atlas(int(r["resolve"]) == 1, "%s %s: resolve plays one impact sprite (%d)" % [tag, pattern, r["resolve"]])
				_check(float(r["shake"]) == 0.0 and float(r["flash"]) == 0.0, "%s %s: no shake / flash" % [tag, pattern])
				_check(float(r["stop"]) == 0.0, "%s %s: no hit-stop" % [tag, pattern])
				_check(int(r["pulse"]) <= 1, "%s %s: pulse plays at most one sprite (%d)" % [tag, pattern, r["pulse"]])
				_check(float(r["pulse_shake"]) == 0.0, "%s %s: pulse does not shake" % [tag, pattern])
				continue
			_check_atlas(int(r["tele"]) >= 1, "%s %s: telegraph charge sprite (%d)" % [tag, pattern, r["tele"]])
			if pattern == "quake":
				_check_atlas(int(r["resolve"]) >= 1, "full quake: take-off dust")
			else:
				_check_atlas(int(r["resolve"]) >= 2, "%s %s: resolve layers >= 2 sprites (%d)" % [tag, pattern, r["resolve"]])
				_check(float(r["flash"]) > 0.0, "%s %s: resolve flashes" % [tag, pattern])
			if pattern != "orbit":
				_check_atlas(int(r["pulse"]) >= 2, "%s %s: pulse layers >= 2 sprites (%d)" % [tag, pattern, r["pulse"]])
			if fam in ["heal", "guard"]:
				_check(float(r["shake"]) == 0.0, "%s %s: defensive ultimate does not shake" % [tag, pattern])
				var fc: Color = r["flash_color"]
				_check(fc == ArenaView.ULT_HEAL_FLASH or fc == ArenaView.ULT_GUARD_FLASH, "%s %s: gold / blue flash" % [tag, pattern])
			elif pattern != "quake":
				_check(float(r["shake"]) > 0.0, "%s %s: resolve shakes" % [tag, pattern])
			if pattern != "healing" and pattern != "quake":  # the quake's resolve hits nobody; only its shocks stop the frame
				_check(float(r["stop"]) > 0.0, "%s %s: hit unit freezes" % [tag, pattern])
		_check(view.get_pixel_effect_layer().effect_count() <= EffectLayer.MAX_EFFECTS, "%s: pixel pool stays capped" % tag)
		view.queue_free()
		await process_frame


# Repeated pulses (three shocks, Outrage every 0.36 s) must not pile up shakes and flashes: strength
# is capped, one run lasts no longer than a single one, and still frames remain between them.
func _test_ultimate_kick_cap() -> void:
	var view := _make_view(MockSim.new())
	view.set_effect_density(1.0)
	_tick_view(view, DT)
	var mid := _ult_move(view, "slam")
	view.handle_event({"type": "signature_resolved", "telegraph_id": "none", "unit_id": "player_0", "side": "player",
		"move_id": mid, "hit_ids": ["opponent_0"]})
	var peak := 0.0
	var run_s := 0.0
	var run_f := 0.0
	var long_s := 0.0
	var long_f := 0.0
	var calm_s := 0
	var calm_f := 0
	for f in 180:
		if f % 2 == 0:
			view.handle_event({"type": "ultimate_pulse", "unit_id": "player_0", "side": "player", "move_id": mid, "pattern": "slam",
				"center": Vector2(240, 240), "origin": Vector2(240, 350), "direction": Vector2.UP, "radius": 80.0, "length": 100.0,
				"width": 56.0, "line": false, "pulse": f / 2, "hit_ids": ["opponent_0"]})
		peak = maxf(peak, view.get_shake_strength())
		run_s = run_s + DT if view.get_shake_strength() > 0.0 else 0.0
		run_f = run_f + DT if view.get_flash_alpha() > 0.0 else 0.0
		long_s = maxf(long_s, run_s)
		long_f = maxf(long_f, run_f)
		if view.get_shake_strength() == 0.0:
			calm_s += 1
		if view.get_flash_alpha() == 0.0:
			calm_f += 1
		_tick_view(view, DT)
	_check(peak <= ArenaView.SHAKE_AMP * ArenaView.ULT_SHAKE_MAX + 0.001, "ult cap: shake strength capped (%.2f)" % peak)
	_check(long_s <= ArenaView.SHAKE_LIFE + DT * 1.5, "ult cap: no continuous shake blur (%.2f s)" % long_s)
	_check(long_f <= ArenaView.FLASH_LIFE + DT * 1.5, "ult cap: no continuous flash blur (%.2f s)" % long_f)
	_check(calm_s > 30 and calm_f > 120, "ult cap: screen rests between pulses (still %d / unflashed %d of 180 frames)" % [calm_s, calm_f])
	_check(view.get_effect_layer().effect_count() <= EffectLayer.MAX_EFFECTS and view.get_pixel_effect_layer().effect_count() <= EffectLayer.MAX_EFFECTS,
		"ult cap: effect pools capped under 90 pulses")
	view.queue_free()
	await process_frame


func _test_camera_motion() -> void:
	var view := _make_view(MockSim.new())
	view.set_field_rect(Rect2(40, 60, 720, 864))
	var before: Vector2 = view.world_to_screen(Vector2(300, 190))
	view._camera_punch(Vector2(300, 190), ArenaView.CAMERA_PUSH_ZOOM, 0.4)
	_tick_view(view, DT)
	_check(view._camera_zoom > 1.0, "cinematic camera pushes in")
	_check(view.world_to_screen(Vector2(300, 190)).distance_to(before) > 0.1, "camera reframes the clash")
	for p in [Vector2(24, 36), Vector2(240, 288), Vector2(455, 550)]:
		_check(view.screen_to_world(view.world_to_screen(p)).distance_to(p) < 0.001, "camera mapping stays reversible")
	for i in 35:
		_tick_view(view, DT)
	_check(absf(view._camera_zoom - 1.0) < 0.01, "camera returns to the full field")
	view._camera_signature_charge(Vector2(100, 350), Vector2(390, 170), 0.6)
	_tick_view(view, DT)
	var opening_focus: Vector2 = view._camera_target_focus
	for i in 12:
		_tick_view(view, DT)
	_check(view._camera_target_zoom == ArenaView.CAMERA_SIGNATURE_CHARGE_ZOOM, "signature holds a closer charge shot")
	_check(view._camera_target_focus.x > opening_focus.x, "signature camera pans from caster toward target")
	view._camera_signature_impact(Vector2(390, 170))
	_check(view._camera_charge_left == 0.0 and view._camera_impact_left > 0.0, "impact cuts off charge and starts the hit shot")
	_check(view._camera_target_zoom == ArenaView.CAMERA_SIGNATURE_IMPACT_ZOOM, "impact shot peaks on the hit")
	view._camera_signature_charge(Vector2(100, 350), Vector2(390, 170), 0.6, "cancel_test")
	view.handle_event({"type": "signature_cancelled", "telegraph_id": "cancel_test", "unit_id": "player_0"})
	_check(view._camera_charge_left == 0.0 and view._camera_hold == 0.0, "cancelled signature releases the charge shot")
	for p in [Vector2(24, 36), Vector2(240, 288), Vector2(455, 550)]:
		_check(view.screen_to_world(view.world_to_screen(p)).distance_to(p) < 0.001, "signature camera keeps aim mapping reversible")
	for i in 36:
		_tick_view(view, DT)
	_check(absf(view._camera_zoom - 1.0) < 0.01 and view._camera_impact_left == 0.0, "signature shot returns to full field")
	var idle_zoom: float = view._camera_target_zoom
	var idle_focus: Vector2 = view._camera_target_focus
	var effects_before: int = view.get_effect_layer()._effects.size()
	for heavy in [false, true]:
		view.handle_event({"type": "projectile_clash", "move_id": "ember", "reply_move_id": "water_gun",
			"position": Vector2(300, 200), "heavy": heavy})
	_check(view._camera_target_zoom == idle_zoom and view._camera_target_focus == idle_focus
		and view._camera_hold == 0.0 and view.get_shake_strength() == 0.0, "all projectile collisions leave the camera still")
	_check(view.get_effect_layer()._effects.size() > effects_before, "projectile collision retains localized effects")
	var contact := Vector2(162, 200)
	var hold := 0.42
	view.handle_event({"type": "beam_clash", "move_id": "ember", "reply_move_id": "water_gun", "position": contact, "hold": hold})
	for beam in [["ember", Vector2(80, 200), Vector2.RIGHT], ["water_gun", Vector2(270, 202), Vector2.LEFT]]:
		view.handle_event({"type": "attack_pattern_resolved", "move_id": beam[0], "pattern": "beam",
			"unit_id": "", "origin": beam[1], "direction": beam[2], "width": 20.0,
			"clash_point": contact, "clash_hold": hold})
	var effects: Array = view.get_effect_layer()._effects
	var rays := effects.filter(func(e): return e["kind"] == EffectLayer.Kind.MOVE_BEAM)
	_check(rays.size() == 2 and rays[0]["to"] == rays[1]["to"] and rays.all(func(e): return e["steady"] and e["life"] == hold),
		"both rays hold their full length to a shared point")
	var focus: Vector2 = view._camera_target_focus
	_check(view._camera_target_zoom > idle_zoom and focus.x < view.arena_size.x * 0.5, "beam exchange takes the camera to its clash point")
	view.handle_event({"type": "projectile_clash", "move_id": "ember", "reply_move_id": "water_gun", "position": Vector2(350, 220)})
	_check(view._camera_target_focus == focus, "nearby light collisions cannot steal beam focus")
	for i in 44:
		_tick_view(view, DT)
	var wide_a := Vector2(27.0, 78.0)
	var wide_b := Vector2(453.0, 490.0)
	view.set_field_rect(Rect2(0, 0, 390.0, 590.0))
	view.handle_event({"type": "beam_clash", "move_id": "ember", "reply_move_id": "water_gun",
		"position": Vector2(220, 290), "hold": 0.72, "caster_position": wide_a, "reply_position": wide_b})
	_check(view._camera_target_zoom <= 1.01, "wide beam exchange limits zoom to fit both fighters")
	for i in 18:
		_tick_view(view, DT)
	var visible: Rect2 = view.get_arena_screen_rect()
	_check(visible.has_point(view.world_to_screen(wide_a - Vector2(0.0, 62.0)))
		and visible.has_point(view.world_to_screen(wide_b)), "portrait framing keeps the beam endpoints and sprite height visible")
	view.queue_free()


func _test_speed_trails() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	var unit = sim.units["player_0"]
	var sprite = view.get_unit_view("player_0")
	sprite.enter_hold = 0.0
	sprite.enter_timer = 0.0
	unit.state = "seeking"
	unit.position += Vector2(2, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "ordinary movement stays visually clean")
	unit.velocity = Vector2(450, 0)
	unit.position += Vector2(16, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "fast ordinary walk and position correction leave no sprite copies")
	unit.identity_state["motion"] = {"kind": "self_dash", "t": 0.15}
	unit.position += Vector2(16, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.size() == 1 and (view._speed_trails[0]["rect"] as Rect2).get_center().x < sprite.position.x,
		"fast movement leaves the creature's previous pose behind")
	for i in 7:
		_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "speed trail fades promptly")
	unit.position += Vector2(150, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "teleport or delayed snapshot does not draw a streak")
	unit.identity_state["motion"] = {"kind": "push"}
	unit.position += Vector2(16, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "knockback leaves no self-propelled movement copies")
	view.set_effect_density(0.3)
	unit.identity_state["motion"] = {"kind": "self_dash", "t": 0.15}
	unit.position += Vector2(16, 0)
	_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "low effects mode skips movement copies")
	view.queue_free()


func _test_sky_flight_pose() -> void:
	var sim := BattleSim.new(BattleConfig.load_default(), 605)
	var actor = sim.get_active_unit("player")
	actor.state = "seeking"
	actor.facing = Vector2.RIGHT
	var view := _make_view(sim)
	var sprite = view.get_unit_view(actor.id)
	# Use a checked-in sheet for the directional frame contract.
	sprite.sprites = SpriteLibrary.new().get_sprite_set("res://assets/pokemon/gyarados", Color.WHITE)
	_tick_view(view, DT)
	_check(sprite.anim_name == "walk", "ordinary seeking uses the walk cycle")
	sim.ultimate_effects.append({"pattern": "sky_flight", "owner_id": actor.id,
		"move_id": "hoenn_skybreak", "side": actor.side, "center": actor.position, "duration": 10.0, "age": 0.25})
	_tick_view(view, DT)
	var attack = sprite.sprites.get_anim("attack")
	_check(sprite.anim_name == "attack" and sprite.current_texture() == attack.get_frame(sprite.dir, attack.impact_time(), false),
		"the active effect holds the attack impact pose without needing a cast event")
	var start: Vector2 = actor.position
	actor.position += Vector2(22, -14)
	actor.facing = Vector2.UP
	sprite.on_damaged(true)
	_tick_view(view, DT)
	_check(sprite.position != start and sprite.dir == SpriteLibrary.dir_index(Vector2.UP)
		and sprite.current_texture() == attack.get_frame(sprite.dir, attack.impact_time(), false),
		"the held attack pose turns with the moving unit and survives a hit flash")
	sim.ultimate_effects.clear()
	sprite.hurt_timer = 0.0
	_tick_view(view, DT)
	_check(sprite.anim_name == "walk" and not sprite.hold_attack_pose, "the walk cycle resumes when the flight expires")
	view.queue_free()


func _test_projectile_paths() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	sim.projectiles.append({"id": "curving_shot", "owner_id": "player_0", "move_id": "ember",
		"position": Vector2(180, 330), "velocity": Vector2(260, -180)})
	_tick_view(view, DT)
	for point in [Vector2(188, 326), Vector2(198, 325), Vector2(209, 329)]:
		sim.projectiles[0]["position"] = point
		_tick_view(view, DT)
	_check(view._projectile_paths["curving_shot"].size() == 4,
		"projectile trail follows its actual curved path")
	sim.projectiles[0]["position"] = Vector2(340, 400)
	_tick_view(view, DT)
	_check(view._projectile_paths["curving_shot"].size() == 1,
		"snapshot jump resets the projectile path")
	view.set_effect_density(0.3)
	_tick_view(view, DT)
	_check(view._projectile_paths.is_empty(), "low effects mode skips path history")
	view.set_effect_density(1.0)
	_tick_view(view, DT)
	sim.projectiles.clear()
	_tick_view(view, DT)
	_check(view._projectile_paths.is_empty(), "finished projectiles release their path history")
	view.queue_free()


func _test_layout() -> void:
	var view := _make_view(MockSim.new())
	# Limited by width: 720x1000 gives scale 1.5, centred vertically
	view.set_field_rect(Rect2(0, 100, 720, 1000))
	_check(is_equal_approx(view.view_scale, 1.5), "scale 1.5 got %f" % view.view_scale)
	var p0: Vector2 = view.world_to_screen(Vector2.ZERO)
	var p1: Vector2 = view.world_to_screen(Vector2(480, 576))
	_check(p0.is_equal_approx(Vector2(0, 100 + (1000 - 864) * 0.5)), "top-left maps %s" % p0)
	_check(p1.is_equal_approx(Vector2(720, 100 + (1000 - 864) * 0.5 + 864)), "bottom-right maps %s" % p1)
	# Limited by height: 720x576 gives scale 1.0, centred horizontally
	view.set_field_rect(Rect2(0, 0, 720, 576))
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(Vector2(360, 288)), "center maps when height-limited")
	_check(view.screen_to_world(view.world_to_screen(Vector2(33, 77))).is_equal_approx(Vector2(33, 77)), "screen_to_world inverse")
	# Terrain has no obstacles
	_check(not "obstacles" in view.get_terrain_renderer(), "terrain renderer has no obstacles")
	view.free()


func _test_flip_mapping() -> void:
	var sim = MockSim.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var ar: Rect2 = view.get_arena_screen_rect()
	view.set_viewer_side("opponent")
	_check(view.is_flipped(), "flipped after set_viewer_side(opponent)")
	# Turned by 180 degrees: the world's top left is the screen's bottom right, the centre stays
	_check(view.world_to_screen(Vector2.ZERO).is_equal_approx(ar.end), "flip: world origin -> arena bottom-right (%s vs %s)" % [view.world_to_screen(Vector2.ZERO), ar.end])
	_check(view.world_to_screen(Vector2(480, 576)).is_equal_approx(ar.position), "flip: world far corner -> arena top-left")
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(ar.get_center()), "flip: center fixed")
	_check(view.world_to_screen(Vector2(240, 470)).y < ar.get_center().y, "flip: player spawn shown in upper half")
	_check(view.world_to_screen(Vector2(240, 106)).y > ar.get_center().y, "flip: opponent spawn shown in lower half")
	for p: Vector2 in [Vector2(0, 0), Vector2(33, 77), Vector2(480, 576), Vector2(401.5, 12.25)]:
		_check(view.screen_to_world(view.world_to_screen(p)).distance_to(p) < 0.001, "flip: world->screen->world %s" % p)
	for s: Vector2 in [Vector2(10, 300), Vector2(360, 585), Vector2(700, 950)]:
		_check(view.world_to_screen(view.screen_to_world(s)).distance_to(s) < 0.001, "flip: screen->world->screen %s" % s)
	var s0 := Vector2(500, 400)
	var expect: Vector2 = Vector2(480, 576) - (s0 - ar.position) / view.view_scale
	_check(view.screen_to_world(s0).is_equal_approx(expect), "flip: explicit formula")
	_tick_view(view, DT)
	var ou = sim.get_active_unit("opponent")
	var ov = view.get_unit_view(ou.id)
	_check(ov != null and ov.position.is_equal_approx(Vector2(480, 576) - ou.position), "flip: unit display position rotated")
	_check(ov != null and ov.dir == SpriteLibrary.dir_index(-ou.facing), "flip: unit facing rotated (dir %d)" % (ov.dir if ov != null else -1))
	_check(view.get_unit_display_position(ou.id).is_equal_approx(ou.position), "flip: display position reported in world coords")
	view.set_viewer_side("player")
	_check(not view.is_flipped() and view.world_to_screen(Vector2.ZERO).is_equal_approx(ar.position), "unflip restores mapping")
	_check(ov.position.is_equal_approx(ou.position), "unflip restores unit display position")
	view.free()


# Barrels and partners follow world_to_screen and the explicit flip formula in both perspectives.
func _test_barrel_partner_coords() -> void:
	for viewer: String in ["player", "opponent"]:
		var sim = UiMock.new()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_viewer_side(viewer)
		var ar: Rect2 = view.get_arena_screen_rect()
		var k: float = view.view_scale
		var bpos := Vector2(100, 200)
		var b: Dictionary = sim.spawn_barrel(bpos)
		sim.summon_partner("player", "player_1")
		sim.summon_partner("opponent", "opponent_2")
		_drain(sim, view)
		_tick_view(view, DT)
		var tag := "coords viewer=%s" % viewer
		var bs = view.get_barrel_screen_position(str(b["id"]))
		_check(bs is Vector2, tag + ": barrel shown during warning")
		if bs is Vector2:
			var expect_b: Vector2 = ar.position + ((Vector2(480, 576) - bpos) if viewer == "opponent" else bpos) * k
			_check((bs as Vector2).distance_to(expect_b) < 0.01, tag + ": barrel screen %s expect %s" % [bs, expect_b])
			_check((bs as Vector2).distance_to(view.world_to_screen(bpos)) < 0.01, tag + ": barrel = world_to_screen")
		for side: String in ["player", "opponent"]:
			var pu = sim.get_partner_unit(side)
			_check(pu != null, tag + ": %s partner summoned" % side)
			if pu == null:
				continue
			var pv = view.get_unit_view(pu.id)
			_check(pv != null and pv.is_partner, tag + ": %s partner view flagged" % side)
			var ps: Vector2 = view.get_unit_screen_position(pu.id)
			var expect_p: Vector2 = ar.position + ((Vector2(480, 576) - pu.position) if viewer == "opponent" else pu.position) * k
			_check(ps.distance_to(expect_p) < 0.01, tag + ": %s partner screen %s expect %s" % [side, ps, expect_p])
			# The own partner is always in the lower half, the opponent's in the upper
			var own := side == viewer
			_check((ps.y > ar.get_center().y) == own, tag + ": %s partner on %s half" % [side, "lower" if own else "upper"])
		# The inverse mapping returns to the barrel; the HUD's drop test needs it
		_check(view.screen_to_world(view.world_to_screen(bpos)).distance_to(bpos) < 0.001, tag + ": barrel inverse mapping")
		await process_frame
		view.free()


# What a gym begins with is drawn on top of its own floor and fades when it no longer counts.
func _test_laid_floor() -> void:
	var floor_view: Node2D = load("res://scripts/view/terrain_renderer.gd").new()
	root.add_child(floor_view)
	floor_view.set_process(false)
	floor_view.setup(Vector2(480, 576), 32.0)
	floor_view.set_terrain("wood", false)
	for terrain: String in ["electric", "grass", "ice"]:
		for moving: bool in [true, false]:
			floor_view.ambient = moving
			floor_view.laid = terrain
			floor_view._process(1.0)
			await process_frame
			_check(floor_view._laid_shown == terrain and is_equal_approx(floor_view._laid_alpha, 1.0), "%s lies on the floor" % terrain)
			_check(floor_view.get_terrain() == "wood", "the floor below stays")
			floor_view.laid = ""
			floor_view._process(0.1)
			_check(floor_view._laid_alpha > 0.0 and floor_view._laid_alpha < 1.0, "%s fades" % terrain)
			await process_frame
			floor_view._process(1.0)
			_check(floor_view._laid_shown == "", "%s is gone" % terrain)
	floor_view.free()


func _run_battle(placeholders: bool, use_atlas: bool, viewer: String, remote: bool) -> void:
	var tag := "placeholders=%s atlas=%s viewer=%s remote=%s" % [placeholders, use_atlas, viewer, remote]
	var lib := SpriteLibrary.new()
	lib.force_placeholders = placeholders
	var sim = MockSim.new()
	sim.damage_scale = 0.3
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.get_terrain_renderer().use_atlas = use_atlas
	view.setup(sim, lib)
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.get_node("World/Units").draw.connect(func() -> void: draw_count += 1)
	view.set_viewer_side(viewer)
	view.set_remote_mode(remote)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var seen: Dictionary = {}
	var saw := {"texts": false, "effects": false, "pixel_fx": false, "grass": false, "faint": false, "telegraph": false,
		"shake": false, "flash": false, "shield": false, "projectile": false, "barrel_warning": false, "barrel_landed": false,
		"partner_view": false, "evolved_view": false, "status_icons": false, "auto_countdown": false, "debris": false, "evolution_cue": false,
		"auto_card": false}
	var flip_dir_ok := true
	var forced_faint := false
	for frame in 640:
		sim.advance(DT)
		for ev in sim.drain_events():
			seen[str(ev["type"])] = true
			if str(ev["type"]) == "card_played" and bool(ev.get("auto", false)):
				saw["auto_card"] = true
			view.handle_event(ev)
		_tick_view(view, DT)
		if frame % 3 == 0:
			await process_frame
		if view.floating_text_count() > 0:
			saw["texts"] = true
		if view.get_effect_layer().effect_count() > 0:
			saw["effects"] = true
			if view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS):
				saw["debris"] = true
		if view.get_pixel_effect_layer().effect_count() > 0:
			saw["pixel_fx"] = true
		if view.get_terrain_renderer().get_terrain() == "grass":
			saw["grass"] = true
		if not view.get_telegraph_ids().is_empty():
			saw["telegraph"] = true
		if view.get_shake_strength() > 0.0:
			saw["shake"] = true
		if view.get_flash_alpha() > 0.0:
			saw["flash"] = true
		for bid in view.get_barrel_ids():
			var st: Dictionary = view.get_barrel_state(str(bid))
			saw["barrel_" + str(st.get("state", ""))] = true
		if not sim.projectiles.is_empty():
			saw["projectile"] = true
			var p: Dictionary = sim.projectiles[0]
			var dp = view.get_projectile_display_position(str(p["id"]))
			_check(dp is Vector2, "%s: projectile display position" % tag)
		for side: String in ["player", "opponent"]:
			if view.get_auto_countdown(str(sim.active[side])) > 0.0:
				saw["auto_countdown"] = true
		for uid in sim.units:
			var u = sim.units[uid]
			var v = view.get_unit_view(uid)
			if v == null:
				continue
			if v.faint_time >= 0.0 and v.visible:
				saw["faint"] = true
			if v.shield_left > 0.0 and v.visible:
				saw["shield"] = true
			if v.is_partner and v.visible:
				saw["partner_view"] = true
			if v.evolution_stage > 1:
				saw["evolved_view"] = true
			if v.evolution_cue > 0.0 and v.visible:
				saw["evolution_cue"] = true
			if not v.statuses.is_empty() and v.visible:
				saw["status_icons"] = true
			if u.is_on_field() and u.facing.length() > 0.1 and not remote and v.dir != SpriteLibrary.dir_index(-u.facing if viewer == "opponent" else u.facing):
				flip_dir_ok = false
			# Displayed positions follow the sim; remote mode may lag through interpolation
			if u.is_on_field() and v.visible and not remote:
				if view.get_unit_display_position(uid).distance_to(u.position) > 0.01:
					flip_dir_ok = false
		if frame >= 400 and not forced_faint:
			# Force a faint at a fixed time, or later while the unit is still entering
			var victim = sim.get_active_unit("player")
			var killer = sim.get_active_unit("opponent")
			if victim != null and killer != null and victim.is_targetable():
				sim._apply_damage(killer, victim, "tackle", 10.0)
				forced_faint = true
		if frame == 620:
			# Restart midway: setup must reset everything except the perspective
			sim = MockSim.new()
			view.setup(sim, lib)
			_check(view.is_flipped() == (viewer == "opponent"), "%s: setup keeps viewer side" % tag)
			_check(view.get_barrel_ids().is_empty(), "%s: setup clears barrels" % tag)
	for t: String in ["damage", "projectile_launched", "projectile_ended", "terrain_changed", "unit_swapped", "attack_started",
			"card_played", "shield_applied", "shield_expired", "signature_telegraph", "signature_resolved", "signature_cancelled",
			"partner_summoned", "partner_skill_used", "partner_returned", "evolved", "status_applied", "skill_used",
			"barrel_warning", "barrel_landed", "barrel_damaged", "barrel_broken", "heal"]:
		_check(seen.has(t), "%s: mock emitted %s" % [tag, t])
	for k: String in saw:
		_check(bool(saw[k]), "%s: saw %s" % [tag, k])
	_check(flip_dir_ok, "%s: unit facing / position matches viewer orientation" % tag)
	if not use_atlas:
		_check(not view.get_terrain_renderer().is_using_atlas(), "%s: fallback terrain used" % tag)
	_check(view.get_terrain_renderer().get_terrain_texture("grass") != null, "%s: grass texture baked" % tag)
	for uid in sim.units:
		var u = sim.units[uid]
		if u.is_on_field():
			var v = view.get_unit_view(uid)
			_check(v != null, "%s: view for %s" % [tag, uid])
			if v != null:
				_check(v.dir >= 0 and v.dir < 8, "%s: dir range" % tag)
				_check(v.current_texture() != null, "%s: %s has frame texture" % [tag, uid])
	_check(view.take_min_text_px() >= ArenaView.MIN_TEXT_PX, "%s: overlay text >= %d px" % [tag, ArenaView.MIN_TEXT_PX])
	view.queue_free()
	await process_frame


# Evolution, partners, barrels, statuses, field moves and barrels as attack targets, event by event.
func _test_v3_events() -> void:
	var sim = UiMock.new()
	# The visual mock keeps Pikachu → Raichu as a two-form sequence.
	sim.config.creature("pikachu")["evolution"]["stages"][1]["name_key"] = "pokemon.pikachu.stage3"
	sim.drain_events()  # drop the opening events; the entrance scaling would disturb the size checks
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	var starting_view = view.get_unit_view("player_0")
	_check(starting_view != null and starting_view.stage_sprite_dirs.has(2) and not starting_view.stage_sprites.has(2), "future evolution atlas stays unloaded before evolution")
	# Evolving keeps showing the current action; the notice and the stars are checked separately
	starting_view.on_attack_started("tackle", "opponent_0", 0.4)
	sim.evolve_unit("player_0")
	var texts_before: int = view.floating_text_count()
	var effects_before: int = view.get_effect_layer().effect_count() + view.get_pixel_effect_layer().effect_count()
	_drain(sim, view)
	var v0 = view.get_unit_view("player_0")
	_check(v0.evolution_cue > 0.0 and v0.motion.phase == "prepare", "evolved: local cue starts without cancelling the attack pose")
	_check(view.get_flash_alpha() == 0.0 and view.floating_text_count() == texts_before, "evolved: preserves visibility of the battlefield")
	_check(view.get_effect_layer().effect_count() + view.get_pixel_effect_layer().effect_count() == effects_before,
		"evolved: all feedback stays on the unit")
	_tick_view(view, DT)
	_check(v0.evolution_stage == 2 and v0.max_stage == 2, "evolved: stage %d/%d" % [v0.evolution_stage, v0.max_stage])
	_check(v0.sprites.sprite_dir == "res://assets/pokemon/raichu", "evolved: new form displayed on the next frame")
	_check(v0.stage_sprites.has(2), "evolved: Raichu atlas loads when evolution happens")
	_tick_view(view, 0.30)
	_check(v0.evolution_cue == 0.0 and v0.evolution_stage == 2, "evolved: cue fades and stage marker persists")
	# Partner: entrance effect and badge, skill, exit
	sim.summon_partner("player", "player_2")
	_drain(sim, view)
	var pv = view.get_unit_view("player_2")
	_check(pv != null and pv.visible, "partner: view created and visible")
	_tick_view(view, DT)
	_check(pv.is_partner and pv.partner_left > 0.0, "partner: badge timer %.2f" % pv.partner_left)
	sim.settle()
	sim.use_partner_skill("player_2")  # Bulbasaur's heal_pulse heals the active unit
	var eff_before: int = view.get_effect_layer().effect_count()
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.PLUS), "partner heal: green plus particles")
	_check(view.get_effect_layer().effect_count() > eff_before, "partner skill: effects spawned")
	# The guard, volley and dash skills all have visuals
	var s2 = UiMock.new()
	s2.summon_partner("opponent", "opponent_1")   # Squirtle: shell_guard
	s2.settle()
	var view2 := _make_view(s2)
	view2.set_field_rect(Rect2(0, 206, 720, 758))
	_drain(s2, view2)
	_tick_view(view2, DT)
	s2.use_partner_skill("opponent_1")
	_drain(s2, view2)
	_check(view2.get_effect_layer().has_kind(EffectLayer.Kind.DOME), "partner guard: dome on active")
	_check(not s2.get_active_unit("opponent").statuses.is_empty() or not s2.units["opponent_1"].statuses.is_empty(), "partner guard: taunt applied")
	_tick_view(view2, DT)
	_check(view2.get_unit_view("opponent_1").statuses.has("taunt"), "partner guard: taunt icon data on view")
	view2.free()
	# Volley with a Pikachu partner, dash with a Charmander one
	var cfg: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_config.json")) as Dictionary)
	cfg["teams"] = {"player": ["squirtle", "pikachu", "charmander"], "opponent": ["bulbasaur", "squirtle", "charmander"]}
	var s3 = UiMock.new(1, 0.0, cfg)
	var view3 := _make_view(s3)
	view3.set_field_rect(Rect2(0, 206, 720, 758))
	s3.summon_partner("player", "player_1")
	s3.settle()
	_drain(s3, view3)
	_tick_view(view3, DT)
	s3.use_partner_skill("player_1")
	_drain(s3, view3)
	_check(view3.get_effect_layer().has_kind(EffectLayer.Kind.FAN), "partner volley: fan rays")
	_check(s3.projectiles.size() >= 3, "partner volley: multiple projectiles (%d)" % s3.projectiles.size())
	s3._return_partner("player", "timeout")
	_drain(s3, view3)
	s3.units["player_2"].partner_cooldown = 0.0
	s3.summon_partner("player", "player_2")
	s3.settle()
	_drain(s3, view3)
	_tick_view(view3, DT)
	s3.use_partner_skill("player_2")
	_drain(s3, view3)
	_check(view3.get_effect_layer().has_kind(EffectLayer.Kind.STREAK), "partner dash: streak")
	view3.free()
	# Timeout: ghost, then hidden
	sim._return_partner("player", "timeout")
	var ghosts_before: int = (view.get("_ghosts") as Array).size()
	_drain(sim, view)
	_tick_view(view, DT)
	_check(not pv.visible, "partner returned: view hidden")
	_check((view.get("_ghosts") as Array).size() > ghosts_before, "partner returned: ghost")
	# Barrel: warning, landing, hit flash, shards and a reward text with an icon
	var b: Dictionary = sim.spawn_barrel(Vector2(240, 300))
	var bid: String = str(b["id"])
	_drain(sim, view)
	_tick_view(view, DT)
	_check(str(view.get_barrel_state(bid).get("state", "")) == "warning", "barrel: warning shown")
	var tl0: float = float(view.get_barrel_state(bid)["time_left"])
	_pump(sim, view, 10)
	_check(float(view.get_barrel_state(bid)["time_left"]) < tl0, "barrel: warning counts down")
	_pump(sim, view, 30)
	_check(str(view.get_barrel_state(bid).get("state", "")) == "landed", "barrel: landed")
	sim.damage_barrel(bid, 12, "player", "player_0")
	_drain(sim, view)
	_check(int(view.get_barrel_state(bid)["hp"]) == 28, "barrel: hp after hit (%s)" % str(view.get_barrel_state(bid)))
	_check(float((view.get("_barrels") as Dictionary)[bid]["flash"]) > 0.0, "barrel: hit flash")
	# Four cells: intact, cracked, badly cracked, white; the crack follows the HP left
	var btex: Texture2D = ArenaView.BARREL_SPRITE
	_check(btex != null and is_equal_approx(btex.get_width(), ArenaView.BARREL_SPRITE_CELL * 4.0)
		and btex.get_height() == int(ArenaView.BARREL_SPRITE_SIZE.y) + 2, "barrel: sprite strip size")
	_check(ArenaView.barrel_frame(1.0) == 0 and ArenaView.barrel_frame(0.7) == 0 and ArenaView.barrel_frame(0.5) == 1
		and ArenaView.barrel_frame(0.2) == 2 and ArenaView.barrel_frame(0.0) == 2, "barrel: crack frame by hp ratio")
	# A windup aimed at a barrel causes no error
	sim.auto_battle = true
	var u0 = sim.get_active_unit("player")
	sim._start_attack_at(u0, bid, Vector2(240, 300), "thunder_shock")
	_drain(sim, view)
	_tick_view(view, DT)
	await process_frame
	sim.auto_battle = false
	sim.damage_barrel(bid, 999, "player", "player_0")
	var tb: int = view.floating_text_count()
	_drain(sim, view)
	_check(view.get_barrel_ids().is_empty(), "barrel: removed when broken")
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS), "barrel: debris")
	var has_icon := false
	for tx in (view.get("_texts") as Array):
		if str((tx as Dictionary).get("icon", "")) != "":
			has_icon = true
	_check(view.floating_text_count() > tb and has_icon, "barrel: reward text with icon")
	# Statuses: icon data and floating text
	sim.apply_status("opponent_0", "burn", 3.0, "player_0")
	sim.apply_status("opponent_0", "mark", 3.0, "player_0")
	_drain(sim, view)
	_tick_view(view, DT)
	var ov = view.get_unit_view("opponent_0")
	_check(ov.statuses.has("burn") and ov.statuses.has("mark"), "status: icons data on view")
	await process_frame
	# Field move: the terrain changes, spreading from the caster
	sim.use_skill("player_0", "grassy_terrain")
	_drain(sim, view)
	_tick_view(view, DT)
	_check(view.get_terrain_renderer().get_terrain() == "grass", "field skill: terrain changed")
	_check(view.get_terrain_renderer().is_transitioning(), "field skill: animated wipe")
	await process_frame
	view.free()


# A fully evolved unit with its card in hand shows a countdown; at its end the card plays by itself
# with the usual telegraph.
func _test_auto_signature() -> void:
	for viewer: String in ["player", "opponent"]:
		var sim = UiMock.new()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_viewer_side(viewer)
		_tick_view(view, DT)
		var tag := "auto viewer=%s" % viewer
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": no countdown before max stage")
		sim.grant_signature("player_0")
		_drain(sim, view)
		_tick_view(view, DT)
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": no countdown at stage 1 with card")
		sim.evolve_unit("player_0")
		sim.set_pokeballs("player", 0)  # an automatic release costs no balls
		_drain(sim, view)
		_pump(sim, view, 1)
		var window: float = float(sim.config.card("signature").get("manual_priority_window", 4.0))
		var c0: float = view.get_auto_countdown("player_0")
		_check(c0 > window - 0.2 and c0 <= window, tag + ": countdown starts near window (%.2f)" % c0)
		_pump(sim, view, 30)
		var c1: float = view.get_auto_countdown("player_0")
		_check(c1 < c0 - 0.9 and c1 > 0.0, tag + ": countdown decreases (%.2f -> %.2f)" % [c0, c1])
		var auto_seen := false
		var tele_seen := false
		for i in 120:
			sim.advance(DT)
			for ev in sim.drain_events():
				if str(ev["type"]) == "card_played" and bool(ev.get("auto", false)):
					auto_seen = true
				if str(ev["type"]) == "signature_telegraph":
					tele_seen = true
				view.handle_event(ev)
			_tick_view(view, DT)
			if auto_seen and tele_seen:
				break
		_check(auto_seen, tag + ": auto card_played after window")
		_check(tele_seen and not view.get_telegraph_ids().is_empty(), tag + ": same telegraph flow")
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": countdown hidden while channeling")
		await process_frame
		view.free()


# The aim preview must match the telegraph the sim creates: two shapes, both perspectives, in and
# out of range. Partner and evolve previews must draw.
func _test_aim_preview_shapes() -> void:
	for viewer: String in ["player", "opponent"]:
		var cases: Array = [
			["player", Vector2(30, -120), "circle in range"],
			["player", Vector2(-200, -400), "circle clamped to range"],
			["opponent", Vector2(60, 150), "line toward point"],
			["opponent", Vector2(0, 600), "line far point"],
		]
		for c: Array in cases:
			var side: String = c[0]
			var sim = UiMock.new()
			var view := _make_view(sim)
			view.set_viewer_side(viewer)
			view.set_field_rect(Rect2(0, 206, 720, 758))
			_tick_view(view, DT)
			var caster = sim.get_active_unit(side)
			var card: Dictionary = sim.grant_signature(caster.id)
			var point: Vector2 = caster.position + (c[1] as Vector2)
			view.set_aim_preview({"kind": "signature", "point": point, "unit_id": caster.id, "valid": true})
			await process_frame
			var shape: Dictionary = view.get_aim_shape()
			var tag := "aim %s viewer=%s" % [c[2], viewer]
			_check(not shape.is_empty(), tag + ": shape computed")
			sim.set_pokeballs(side, 5)
			var ok: bool = sim.play_card(side, str(card["card_id"]), {"point": point})
			_check(ok, tag + ": mock accepted signature")
			if shape.is_empty() or not ok or sim.telegraphs.is_empty():
				view.free()
				continue
			var tg: Dictionary = sim.telegraphs[0]
			_check(str(shape["shape"]) == str(tg["shape"]), tag + ": shape kind %s vs %s" % [shape["shape"], tg["shape"]])
			if str(tg["shape"]) == "circle":
				_check((shape["center"] as Vector2).distance_to(tg["center"]) < 0.01, tag + ": circle center %s vs %s" % [shape["center"], tg["center"]])
				_check(is_equal_approx(float(shape["radius"]), float(tg["radius"])), tag + ": radius")
				_check((shape["center"] as Vector2).distance_to(caster.position) <= float(shape["range"]) + 0.01, tag + ": center within range")
			else:
				_check((shape["origin"] as Vector2).distance_to(tg["origin"]) < 0.01, tag + ": line origin")
				_check((shape["direction"] as Vector2).distance_to(tg["direction"]) < 0.001, tag + ": line direction")
				_check(is_equal_approx(float(shape["length"]), float(tg["length"])), tag + ": line length = range")
				_check(is_equal_approx(float(shape["width"]), float(tg["width"])), tag + ": line width")
			# Other previews and clearing only have to draw without errors
			for pv: Dictionary in [
				{"kind": "signature", "point": point, "unit_id": caster.id, "valid": false, "reason_text": "LOW BALLS"},
				{"kind": "swap", "unit_id": str(sim.get_swap_target(viewer)), "valid": true},
				{"kind": "shield", "unit_id": str(sim.active[viewer]), "valid": false},
				{"kind": "partner", "unit_id": "%s_1" % viewer, "valid": true},
				{"kind": "partner", "unit_id": "%s_2" % viewer, "valid": false, "reason_text": "CD 8s"},
				{"kind": "evolve", "unit_id": str(sim.active[viewer]), "valid": true},
				{"kind": "evolve", "unit_id": str(sim.active[viewer]), "valid": false, "reason_text": "MAX"},
				{}]:
				view.set_aim_preview(pv)
				_tick_view(view, DT)
				await process_frame
			_check(view.get_aim_preview().is_empty() and view.get_aim_shape().is_empty(), tag + ": preview cleared")
			view.free()
	# Partner entry point: the own spawn plus an offset, mirrored for the opponent, as in the mock
	var sim2 = UiMock.new()
	var view2 := _make_view(sim2)
	for side: String in ["player", "opponent"]:
		sim2.summon_partner(side, "%s_1" % side)
		_check(view2.partner_spawn_world(side).distance_to(sim2.get_partner_unit(side).position) < 0.01, "partner spawn preview point %s" % side)
	view2.free()


func _test_remote_interpolation() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	view.set_viewer_side("opponent")
	view.set_remote_mode(true)
	_tick_view(view, DT)
	var u = sim.get_active_unit("player")
	var start: Vector2 = u.position
	u.position = start + Vector2(60, -20)
	_tick_view(view, 1.0 / 60.0)
	var d1: Vector2 = view.get_unit_display_position(u.id)
	_check(d1.distance_to(start) > 1.0 and d1.distance_to(u.position) > 10.0, "remote: first frame moves part way (%s)" % d1)
	var prev_err: float = d1.distance_to(u.position)
	var monotonic := true
	for i in 30:
		_tick_view(view, 1.0 / 60.0)
		var e: float = view.get_unit_display_position(u.id).distance_to(u.position)
		if e > prev_err + 0.0001:
			monotonic = false
		prev_err = e
	_check(monotonic, "remote: error decreases monotonically")
	_check(prev_err < 0.5, "remote: converged within 0.5s (err %.3f)" % prev_err)
	u.position = start + Vector2(0, -300)
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).distance_to(u.position) < 0.01, "remote: large jump snaps")
	# Partners are interpolated too
	sim.summon_partner("player", "player_1")
	sim.settle()
	_drain(sim, view)
	_tick_view(view, 1.0 / 60.0)
	var pu = sim.get_partner_unit("player")
	var pstart: Vector2 = pu.position
	pu.position = pstart + Vector2(-50, -30)
	_tick_view(view, 1.0 / 60.0)
	var pd: Vector2 = view.get_unit_display_position(pu.id)
	_check(pd.distance_to(pstart) > 1.0 and pd.distance_to(pu.position) > 5.0, "remote: partner interpolates (%s)" % pd)
	for i in 40:
		_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(pu.id).distance_to(pu.position) < 0.5, "remote: partner converges")
	view.set_remote_mode(false)
	u.position = start
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).is_equal_approx(start), "local: display = sim position")
	# Projectiles are extrapolated
	view.set_remote_mode(true)
	sim.projectiles.append({"id": "px", "move_id": "ember", "owner_id": "opponent_0", "side": "opponent",
		"position": Vector2(100, 200), "velocity": Vector2(300, 0), "travel_left": 1000.0})
	_tick_view(view, 0.0)
	_tick_view(view, 0.05)
	_tick_view(view, 0.05)
	var pp: Vector2 = view.get_projectile_display_position("px")
	_check(pp.distance_to(Vector2(130, 200)) < 0.01, "remote: projectile extrapolated by velocity (%s)" % pp)
	(sim.projectiles[0] as Dictionary)["position"] = Vector2(133, 200)
	_tick_view(view, 0.05)
	pp = view.get_projectile_display_position("px")
	_check(pp.distance_to(Vector2(133, 200)) < 0.01, "remote: new snapshot resets extrapolation (%s)" % pp)
	for i in 30:
		_tick_view(view, 0.05)
	pp = view.get_projectile_display_position("px")
	_check(pp.x <= 133.0 + 300.0 * ArenaView.EXTRAPOLATE_MAX + 0.01, "remote: extrapolation capped (%s)" % pp)
	sim.projectiles.clear()
	# Remote barrels count down between snapshots, follow a new snapshot and vanish when it drops
	# them
	var b: Dictionary = sim.spawn_barrel(Vector2(200, 250))
	var bid: String = str(b["id"])
	sim.drain_events()  # remote: events are lost or late, only snapshots count
	_tick_view(view, 0.0)
	var t0: float = float(view.get_barrel_state(bid)["time_left"])
	_tick_view(view, 0.1)
	_tick_view(view, 0.1)
	_check(absf(float(view.get_barrel_state(bid)["time_left"]) - (t0 - 0.2)) < 0.01, "remote: barrel warning counts down between snapshots")
	b["time_left"] = 0.5
	_tick_view(view, 0.0)
	_check(absf(float(view.get_barrel_state(bid)["time_left"]) - 0.5) < 0.01, "remote: snapshot resets barrel countdown")
	b["state"] = "landed"
	_tick_view(view, 0.05)
	_check(str(view.get_barrel_state(bid)["state"]) == "landed", "remote: barrel lands from snapshot alone")
	sim.barrels.clear()
	_tick_view(view, 0.05)
	_check(view.get_barrel_ids().is_empty(), "remote: barrel dropped once snapshot removes it")
	# A late barrel_broken still shows the shards
	view.handle_event({"type": "barrel_broken", "barrel_id": bid, "position": Vector2(200, 250), "side": "opponent", "reward_kind": "draw", "amount": 0.5})
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS), "remote: late barrel_broken still plays debris")
	# When a snapshot removes the telegraph before signature_resolved arrives, the resolve still
	# uses its shape
	var caster = sim.get_active_unit("player")
	var card: Dictionary = sim.grant_signature(caster.id)
	sim.set_pokeballs("player", 5)
	sim.play_card("player", str(card["card_id"]), {"point": caster.position + Vector2(0, -100)})
	for ev in sim.drain_events():
		view.handle_event(ev)
	_tick_view(view, 0.05)
	var tg_id: String = str((sim.telegraphs[0] as Dictionary)["id"])
	_check(view.get_telegraph_ids().has(tg_id), "remote: telegraph shown")
	var saved: Array = sim.telegraphs.duplicate(true)
	sim.telegraphs.clear()
	_tick_view(view, 0.05)
	_check(not view.get_telegraph_ids().has(tg_id), "remote: telegraph hidden once snapshot drops it")
	var before: int = view.get_pixel_effect_layer().effect_count()
	view.handle_event({"type": "signature_resolved", "telegraph_id": tg_id, "unit_id": caster.id, "side": "player", "move_id": str((saved[0] as Dictionary)["move_id"]), "hit_ids": []})
	_check(view.get_pixel_effect_layer().effect_count() >= before + 2 and view.get_pixel_effect_layer().has_kind(EffectLayer.Kind.ELEMENTAL), "remote: late resolve plays area and elemental effects")
	_check(view.get_shake_strength() > 0.0 and view.get_flash_alpha() > 0.0, "remote: late resolve shakes and flashes")
	await process_frame
	view.free()


func _test_remote_turn_stability() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_remote_mode(true)
	var u = sim.get_active_unit("player")
	var v = view.get_unit_view(u.id)
	v.dir = 2
	u.facing = Vector2.RIGHT.rotated(-deg_to_rad(25.0))
	_tick_view(view, 1.0 / 60.0)
	_check(v.dir == 2, "remote facing stays stable near an eight-way boundary")
	u.facing = Vector2.RIGHT.rotated(-deg_to_rad(45.0))
	_tick_view(view, 1.0 / 60.0)
	_check(v.dir == 3, "remote facing follows a clear turn")
	u.facing = Vector2.RIGHT
	_tick_view(view, 1.0 / 60.0)
	_check(v.dir == 3, "remote facing holds briefly after turning")
	_tick_view(view, 0.1)
	_check(v.dir == 2, "remote facing catches up after hold")
	u.state = "attacking"
	u.facing = Vector2.UP
	_tick_view(view, 1.0 / 60.0)
	_check(v.dir == 4, "attacks turn immediately")
	await process_frame
	view.free()


func _test_effect_prewarm() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	var slash := "res://assets/effects/particles/slash_02.png"
	_check(view._effect_prewarm_queue.has(slash), "current roster particle queued before battle")
	for i in 80:
		_tick_view(view, 1.0 / 60.0)
	_check(view._effect_prewarm_queue.is_empty(), "current roster effects prepared within the opening frames")
	_check(view.get_effect_layer()._tex_cache.has(slash), "first hit particle is cached")
	var tex := load(slash) as Texture2D
	_check(tex != null and tex.get_width() == 128, "particle imported at gameplay size")
	await process_frame
	view.free()


# Reduced effects skip the silhouette and reveal the new form on the event's frame. A faint during
# the change cancels the reveal.
func _test_evolution_low_effects() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	view.set_effect_density(0.3)
	_tick_view(view, DT)
	_check(view.is_low_effects(), "evo low: low effects on")
	sim.evolve_unit("player_0")
	_drain(sim, view)
	var v0 = view.get_unit_view("player_0")
	_check(v0.evolution_cue > 0.0 and view.get_flash_alpha() == 0.0, "evo low: same small cue")
	v0.start_faint()
	_check(v0.evolution_cue == 0.0, "evo low: fainting clears the unit cue")
	view.handle_event({"type": "evolved", "unit_id": "player_0", "side": "player", "stage": 2})
	_check(v0.evolution_cue == 0.0, "evo low: a late evolution event does not relight a fainted unit")
	view.queue_free()
	await process_frame


# Floating texts in flight switch language; units and barrels are untouched.
func _test_locale_switch() -> void:
	Loc.set_locale("en")
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	sim.evolve_unit("player_0")
	sim.spawn_barrel(Vector2(120, 280))
	view.handle_event({"type": "signature_resolved", "telegraph_id": "tz", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "hit_ids": []})
	_drain(sim, view)
	_tick_view(view, DT)
	var en_texts: Array[String] = view.get_floating_texts()
	var pos_before: Vector2 = view.get_unit_display_position("player_0")
	var barrels_before: Array = view.get_barrel_ids()
	_check(en_texts.has(Loc.t("battle.fx.miss")), "locale: en miss text (%s)" % str(en_texts))
	await process_frame
	Loc.set_locale("zh_CN")
	var zh_texts: Array[String] = view.get_floating_texts()
	_check(zh_texts.size() == en_texts.size(), "locale: same number of texts")
	_check(zh_texts.has(Loc.t("battle.fx.miss")) and Loc.t("battle.fx.miss") != "MISS", "locale: texts re-rendered in zh_CN (%s)" % str(zh_texts))
	_check(zh_texts != en_texts, "locale: text content changed")
	_check(view.get_unit_display_position("player_0").is_equal_approx(pos_before), "locale: unit state unchanged")
	_check(view.get_barrel_ids() == barrels_before, "locale: barrel state unchanged")
	_check(view.get_unit_view("player_0").evolution_stage == 2, "locale: evolution state unchanged")
	await process_frame
	await process_frame
	Loc.set_locale("en")
	view.free()


# --- 2v2

func _make_2v2(viewer: String, ui_mock: bool = true):
	var sim = UiMock.new(3, 0.0, {}, MockSim.default_match_2v2()) if ui_mock else MockSim.new(3, 0.0, {}, MockSim.default_match_2v2())
	sim.drain_events()
	return sim


func _test_2v2_flip_and_colors() -> void:
	for viewer: String in ["a1", "a2", "b1", "b2"]:
		var sim = _make_2v2(viewer)
		var view := _make_view(sim)
		view.set_viewer_side(viewer)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		_pump(sim, view, 2)
		var tag := "2v2 %s" % viewer
		_check(view.is_flipped() == viewer.begins_with("b"), tag + ": B team viewer flipped (%s)" % view.is_flipped())
		var ar: Rect2 = view.get_arena_screen_rect()
		var mate: String = str(sim.teammates(viewer)[0])
		var ally_damage: Color = view.call("_damage_number_color", str(sim.active[mate]), 1.0)
		var enemy_side: String = str(sim.enemy_sides(viewer)[0])
		var enemy_damage: Color = view.call("_damage_number_color", str(sim.active[enemy_side]), 1.0)
		_check(ally_damage == ArenaView.ALLY_DAMAGE_COLOR and enemy_damage == ArenaView.ENEMY_DAMAGE_COLOR, tag + ": teammate and enemy damage use team colors")
		for side: String in sim.sides:
			var y: float = view.get_unit_screen_position(str(sim.active[side])).y
			var own_team: bool = sim.team_of(side) == sim.team_of(viewer)
			_check((y > ar.get_center().y) == own_team, tag + ": %s shown in %s half (y=%.0f)" % [side, "lower" if own_team else "upper", y])
			var rel := "self" if side == viewer else ("mate" if side == mate else "enemy")
			var want: Color = TeamView.SELF if rel == "self" else (TeamView.MATE if rel == "mate" else TeamView.ENEMY)
			_check(view.call("_side_color", side) == want, tag + ": %s ring / HP colour = %s" % [side, rel])
			var tcols: Array = view.call("_telegraph_colors", side)
			var want_t: Color = ArenaView.ALLY_TELEGRAPH if rel == "self" else (TeamView.MATE if rel == "mate" else ArenaView.ENEMY_TELEGRAPH)
			_check(tcols[0] == want_t, tag + ": %s telegraph colour = %s" % [side, rel])
			_check(view.call("_partner_color", side) == (TeamView.PARTNER_ENEMY if rel == "enemy" else TeamView.PARTNER_TEAM), tag + ": %s partner colour" % side)
		# Partner entry point: the seat's spawn plus an offset, mirrored for team B, as in the mock
		for side: String in sim.sides:
			sim.summon_partner(side, str(sim.teams[side][1])) if sim.partner_of_team(sim.team_of(side)) == "" else null
		_pump(sim, view, 1)
		for side: String in sim.sides:
			var pid: String = str(sim.partner[side])
			if pid != "":
				_check(view.partner_spawn_world(side).distance_to(sim.units[pid].position) < 0.5, tag + ": %s partner spawn point (%s vs %s)" % [side, view.partner_spawn_world(side), sim.units[pid].position])
		_check(sim.partner_of_team("A") != "" and sim.partner_of_team("B") != "", tag + ": one partner per team")
		var own_pid: String = sim.partner_of_team(sim.team_of(viewer))
		_check(view.get_unit_screen_position(own_pid).y > ar.get_center().y, tag + ": own team partner in lower half")
		# 2v2 lowers the effect density, a 1v1 does not, and it can be set by hand
		_check(is_equal_approx(view.get_effect_density(), ArenaView.CROWDED_DENSITY), tag + ": 2v2 effect density lowered (%.2f)" % view.get_effect_density())
		_check(view.is_low_effects(), tag + ": 2v2 uses lightweight move profiles")
		view.set_effect_density(0.4)
		_tick_view(view, DT)
		_check(is_equal_approx(view.get_effect_density(), 0.4), tag + ": density override")
		view.set_effect_density(0.0)
		_tick_view(view, DT)
		_check(is_equal_approx(view.get_effect_density(), ArenaView.CROWDED_DENSITY), tag + ": density back to auto")
		view.free()
	var sim1 = UiMock.new()
	var v1 := _make_view(sim1)
	_tick_view(v1, DT)
	_check(is_equal_approx(v1.get_effect_density(), 1.0), "1v1: full effect density")
	_check(v1.call("_side_color", "player") == ArenaView.ALLY_COLOR and v1.call("_side_color", "opponent") == ArenaView.ENEMY_COLOR, "1v1 colours unchanged")
	_check(not v1.is_flipped(), "1v1 player not flipped")
	v1.set_viewer_side("opponent")
	_check(v1.is_flipped(), "1v1 opponent flipped")
	v1.free()
	# The same call creates fewer particles at a lower density
	var fx: Node2D = EffectLayer.new()
	fx.spawn_sparks(Vector2.ZERO, Color.WHITE, 10, 20.0)
	fx.density = 0.6
	fx.spawn_sparks(Vector2.ZERO, Color.WHITE, 10, 20.0)
	var effects: Array = fx.get("_effects")
	_check(effects.size() == 2 and int(effects[0]["n"]) == 10 and int(effects[1]["n"]) == 6, "sparks scaled by density (%s)" % str(effects.map(func(e: Dictionary) -> int: return int(e["n"]))))
	fx.free()


# Six crowded units with two telegraphs, two countdowns, a barrel warning and foot labels: no
# overlap.
func _test_2v2_label_avoidance() -> void:
	for loc: String in ["en", "zh_CN"]:
		Loc.set_locale(loc)
		var sim = _make_2v2("a1")
		# In a 360x640 SubViewport, where the text minimum counts physical pixels
		var vp := SubViewport.new()
		vp.size = Vector2i(360, 640)
		root.add_child(vp)
		var view: Node2D = ArenaView.new()
		vp.add_child(view)
		view.setup(sim, SpriteLibrary.new())
		for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
			n.set_process(false)
		view.set_viewer_side("a1")
		view.set_field_rect(Rect2(0, 103, 360, 379))  # the arena rectangle on a 360x640 phone
		sim.summon_partner("a1", "a1_1")
		sim.summon_partner("b2", "b2_1")
		sim.settle()
		var pts := [Vector2(220, 300), Vector2(260, 300), Vector2(240, 330), Vector2(200, 270), Vector2(280, 270), Vector2(240, 260)]
		var ids: Array = [sim.active["a1"], sim.active["a2"], sim.active["b1"], sim.active["b2"], sim.partner["a1"], sim.partner["b2"]]
		for i in ids.size():
			sim.units[str(ids[i])].position = pts[i]
		for side: String in ["a1", "b1"]:
			var u = sim.get_active_unit(side)
			while u.evolution_stage < u.max_evolution_stage:
				sim.evolve_unit(u.id)
			sim.grant_signature(u.id)
			u.signature_ready_time = 1.0
		sim._start_signature(sim.get_active_unit("a2"), str(sim.get_active_unit("a2").signature_move_id), Vector2(240, 120))
		sim._start_signature(sim.get_active_unit("b2"), str(sim.get_active_unit("b2").signature_move_id), Vector2(240, 450))
		sim.spawn_barrel(Vector2(240, 230))
		_drain(sim, view)
		for i in 3:
			_tick_view(view, DT)
			await process_frame
		view.take_min_text_px()
		_tick_view(view, DT)
		await process_frame
		var labels: Array = view.get_overlay_labels()
		var kinds: Dictionary = {}
		for lab in labels:
			kinds[str(lab["kind"])] = int(kinds.get(str(lab["kind"]), 0)) + 1
		_check(int(kinds.get("telegraph", 0)) == 2, "%s: both telegraph pills drawn (%s)" % [loc, kinds])
		_check(int(kinds.get("auto", 0)) == 2, "%s: both auto countdowns drawn (%s)" % [loc, kinds])
		var overlaps := 0
		for i in labels.size():
			for j in range(i + 1, labels.size()):
				if (labels[i]["rect"] as Rect2).intersects(labels[j]["rect"]):
					overlaps += 1
		_check(overlaps == 0, "%s: 6 units clustered - labels do not overlap (%d overlaps in %d labels)" % [loc, overlaps, labels.size()])
		var field: Rect2 = view.field_rect
		for lab in labels:
			var r: Rect2 = lab["rect"]
			_check(r.position.x >= field.position.x - 0.5 and r.end.x <= field.end.x + 0.5 and r.position.y >= field.position.y - 0.5 and r.end.y <= field.end.y + 0.5, "%s: label %s inside field (%s)" % [loc, lab["kind"], r])
		# Other players' countdowns show only seconds, the own one the full text
		for lab in labels:
			if str(lab["kind"]) == "auto":
				var txt: String = str(lab["text"])
				_check(txt.length() <= 12, "%s: auto countdown label compact (%s)" % [loc, txt])
		var min_px: int = view.take_min_text_px()
		_check(min_px >= 10 and min_px < 40, "%s: crowded overlay text >= 10px (%d)" % [loc, min_px])
		# Spread out, the four active units have foot labels (you, ally, foe 1, foe 2) without
		# overlap
		sim.telegraphs.clear()
		for side: String in sim.sides:
			sim.get_active_unit(side).position = Vector2(sim.call("_spawn_of", side)[0], sim.call("_spawn_of", side)[1])
			sim.get_active_unit(side).state = "idle"
			sim.get_active_unit(side).signature_ready_time = 9.0
		for i in 2:
			_tick_view(view, DT)
			await process_frame
		var tags: Array = view.get_overlay_labels().filter(func(l: Dictionary) -> bool: return str(l["kind"]) == "tag")
		_check(tags.size() == 4, "%s: 4 player tags when spread out (%d)" % [loc, tags.size()])
		for tg in tags:
			var side: String = str(tg["side"])
			_check(str(tg["text"]) == BattleText.resolve(TeamView.tag_ref(sim, "a1", side)), "%s: tag text for %s (%s)" % [loc, side, tg["text"]])
		_check(BattleText.resolve(TeamView.tag_ref(sim, "a1", "b2")) == Loc.t("battle.tag.foe", {"n": 2}), "%s: b2 is FOE 2 for a1" % loc)
		vp.free()
	Loc.set_locale("en")


# Six seconds of an automatic 2v2 without errors in both perspectives, drawing every unit.
func _test_2v2_battle() -> void:
	for viewer: String in ["a2", "b1"]:
		var sim = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
		var view := _make_view(sim)
		view.set_viewer_side(viewer)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		for i in 180:
			_pump(sim, view, 1)
			if i % 30 == 0:
				await process_frame
		_check(view.get_unit_view(str(sim.active[viewer])) != null, "2v2 %s: own active has a view" % viewer)
		var visible := 0
		for side: String in sim.sides:
			var v = view.get_unit_view(str(sim.active[side]))
			if v != null and v.visible:
				visible += 1
		_check(visible == 4, "2v2 %s: 4 active units visible (%d)" % [viewer, visible])
		view.free()


# --- Move effect profiles

const SAMPLE_PROFILES := {"agility": "afterimage", "swords_dance": "blades", "focus_energy": "focus", "thunder_wave": "static",
	"thunderbolt": "", "protect": "barrier", "recover": "regen"}
const ALL_TYPES: Array[String] = ["normal", "fire", "water", "grass", "electric", "bug", "poison", "ground", "rock", "psychic", "ghost",
	"fairy", "fighting", "flying", "ice", "dragon", "dark", "steel"]


func _is_template_profile(pid: String, p: Dictionary) -> bool:
	if p.has("alias_of"):
		return true
	for suffix in ["_projectile", "_melee", "_signature", "_generic"]:
		if pid.ends_with(suffix):
			return true
	return pid == "default" or pid.begins_with("roster_")


func _test_vfx_profiles() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/vfx_profiles.json"))
	_check(data is Dictionary and int((data as Dictionary).get("schema_version", 0)) == 1, "vfx_profiles.json parses (schema 1)")
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var lib = view.get_vfx_library()
	var ids: Array = lib.profile_ids()
	_check(ids.size() >= 100, "vfx profiles loaded (%d)" % ids.size())
	view.set_effect_density(1.0)
	_check(float(view.call("_regular_vfx_scale", "tackle")) > 1.0, "basic attack VFX is enlarged")
	_check(float(view.call("_regular_vfx_scale", "ember")) > float(view.call("_regular_vfx_scale", "tackle")), "strong skill VFX is larger than basic attack")
	_check(is_equal_approx(float(view.call("_regular_vfx_scale", "thunderbolt")), 1.0), "signature VFX scale stays unchanged")
	view.set_effect_density(0.3)
	_check(float(view.call("_regular_vfx_scale", "ember")) < 1.2, "low effects mode limits skill size")
	var prim_names: Dictionary = EffectLayer.PRIM_KINDS
	var from := Vector2(240, 430)
	var to := Vector2(240, 160)
	var unknown_prims: Array = []
	var bad_low: Array = []
	var empty: Array = []
	for pid in ids:
		var p: Dictionary = lib.profile(str(pid))
		_check(p.has("cast") and p.has("travel") and p.has("impact") and p.has("low"), "profile %s has cast/travel/impact/low" % pid)
		_check(view.TYPE_COLORS.has(str(p.get("type", ""))), "profile %s type color (%s)" % [pid, p.get("type", "")])
		var full_n := 0
		var low_n := 0
		for phase in ["cast", "beam", "impact"]:
			for spec in lib.phase_specs(str(pid), phase, false):
				if not prim_names.has(str((spec as Dictionary).get("p", ""))):
					unknown_prims.append("%s.%s" % [pid, (spec as Dictionary).get("p", "")])
		view.set_effect_density(1.0)
		for phase in ["cast", "beam", "impact"]:
			full_n += int(view.play_vfx(str(pid), phase, from, to))
		view.set_effect_density(0.3)
		for phase in ["cast", "beam", "impact"]:
			low_n += int(view.play_vfx(str(pid), phase, from, to))
		if full_n == 0:
			empty.append(pid)
		if low_n > full_n or (full_n > 0 and low_n == 0):
			bad_low.append("%s(%d/%d)" % [pid, low_n, full_n])
		# Projectile looks and trails must be implemented styles
		var tr: Dictionary = lib.travel(str(pid))
		_check((data as Dictionary)["travel_shapes"].has(str(tr.get("shape", "orb"))) and (data as Dictionary)["trails"].has(str(tr.get("trail", "line"))), "profile %s travel shape/trail known" % pid)
	view.set_effect_density(-1.0)
	_check(unknown_prims.is_empty(), "every profile primitive is implemented (unknown: %s)" % str(unknown_prims))
	_check(empty.is_empty(), "every profile spawns something (empty: %s)" % str(empty))
	_check(bad_low.is_empty(), "low mode keeps key outline and never adds primitives (%s)" % str(bad_low))
	# Draw all primitives for some frames; the logger checks for errors and warnings
	for i in 20:
		_tick_view(view, DT)
		if i % 5 == 0:
			await process_frame
	# The contract's sample profiles exist and have the required lasting effects
	for pid in SAMPLE_PROFILES:
		_check(lib.has_profile(pid), "sample profile %s exists" % pid)
		var aura: String = SAMPLE_PROFILES[pid]
		if aura != "":
			_check(lib.profile_aura(pid) == aura, "sample %s aura = %s (got %s)" % [pid, aura, lib.profile_aura(pid)])
	# Thunder Wave and Thunderbolt are both electric and must differ in outline, not just colour
	_check(lib.profile_type("thunder_wave") == "electric" and lib.profile_type("thunderbolt") == "electric", "thunder wave / thunderbolt both electric")
	_check(lib.outline_signature("thunder_wave") != lib.outline_signature("thunderbolt"), "thunder wave vs thunderbolt outlines differ (%s | %s)" % [lib.outline_signature("thunder_wave"), lib.outline_signature("thunderbolt")])
	var tw_prims: Array = []
	for spec in lib.phase_specs("thunder_wave", "beam") + lib.phase_specs("thunder_wave", "impact"):
		tw_prims.append(str((spec as Dictionary)["p"]))
	var tb_prims: Array = []
	for spec in lib.phase_specs("thunderbolt", "beam") + lib.phase_specs("thunderbolt", "impact"):
		tb_prims.append(str((spec as Dictionary)["p"]))
	_check(tw_prims.has("arcs") and tw_prims.has("lattice") and not tw_prims.has("bolt"), "thunder wave = arcs + lattice (%s)" % str(tw_prims))
	_check(tb_prims.has("bolt") and not tb_prims.has("lattice"), "thunderbolt = jagged bolts (%s)" % str(tb_prims))
	# Different moves of one type have different outline signatures
	var by_type: Dictionary = {}
	for pid in ids:
		var p2: Dictionary = lib.profile(str(pid))
		if _is_template_profile(str(pid), p2):
			continue
		var key := "%s|%s" % [p2.get("type", ""), lib.outline_signature(str(pid))]
		_check(not by_type.has(key), "same-type profiles distinct: %s vs %s" % [pid, by_type.get(key, "")])
		by_type[key] = pid
	# Default profile per type, and the lookup order
	for t in ALL_TYPES:
		for cat in ["projectile", "melee", "signature"]:
			_check(lib.has_profile("%s_%s" % [t, cat]), "type default %s_%s" % [t, cat])
	_check(lib.resolve_id("anything", {"vfx_profile": "thunder_wave", "type": "fire"}) == "thunder_wave", "explicit vfx_profile wins")
	_check(lib.resolve_id("thunder-wave", {"type": "electric", "kind": "status"}) == "thunder_wave", "move id with hyphen -> same-name profile")
	_check(lib.resolve_id("brand_new_move", {"type": "fire", "kind": "projectile"}) == "fire_projectile", "unknown fire projectile -> fire default")
	_check(lib.resolve_id("brand_new_ult", {"type": "ice", "kind": "signature"}) == "ice_signature", "unknown ice signature -> ice default")
	_check(lib.resolve_id("brand_new_claw", {"type": "rock", "kind": "melee"}) == "rock_melee", "unknown rock melee -> rock default")
	_check(lib.resolve_id("brand_new_buff", {"type": "bug", "kind": "status"}) == "status_generic", "unknown status move -> status default")
	_check(lib.resolve_id("missing_ref", {"vfx_profile": "no_such_profile", "type": "water", "kind": "projectile"}) == "water_projectile", "missing vfx_profile falls back safely")
	_check(lib.resolve_id("", {}) == "normal_projectile", "empty move -> normal default")
	_check(view.play_vfx("no_such_profile", "cast", from, to) >= 0, "unknown profile id does not crash")
	# The basic moves have their own profiles
	for mid in ["tackle", "scratch", "quick_attack", "thunder_shock", "water_gun", "ember", "razor_leaf", "thunderbolt", "hydro_pump",
			"flamethrower", "solar_beam", "slash", "aqua_tail", "synthesis", "grassy_terrain", "blast_burn", "hydro_cannon", "frenzy_plant",
			"spark_volley", "thunder_volley", "flame_dash", "blaze_dash", "shell_guard", "fortress_guard", "heal_pulse", "heal_pulse_plus", "aromatherapy"]:
		_check(view.get_vfx_profile_id(mid) == mid, "existing move %s has its own profile" % mid)
	# Every vfx_profile used by the move library exists
	if FileAccess.file_exists("res://data/moves_canon.json"):
		var canon: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
		var missing: Array = []
		if canon is Dictionary:
			var mv: Dictionary = (canon as Dictionary).get("moves", {})
			for mid in mv:
				var ref := str((mv[mid] as Dictionary).get("vfx_profile", ""))
				if ref != "" and not lib.has_profile(ref):
					missing.append("%s->%s" % [mid, ref])
		_check(missing.is_empty(), "moves_canon vfx_profile ids all provided (missing: %s)" % str(missing))
	view.free()


# Control and damage statuses play a sprite animation once when applied; general stat changes use
# their own cue.
func _test_status_sprites() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	var cases := {"burn": "status_burn", "poisoned": "status_poison", "sleep": "status_sleep",
		"paralysis": "", "stun": "status_stun", "freeze": "", "atk_up": "", "def_up": "", "haste": "", "slow": "", "protect": ""}
	for sid in cases:
		view.get_pixel_effect_layer().clear()
		view.handle_event({"type": "status_applied", "unit_id": "opponent_0", "status": sid, "stacks": 1})
		var hit := false
		var assets := 0
		for e in view.get_pixel_effect_layer()._effects:
			if int(e["kind"]) != EffectLayer.Kind.ASSET:
				continue
			assets += 1
			if str(cases[sid]) != "" and (e["frames"] as Dictionary)["regions"] == AssetVfx.frames(str(cases[sid]))["regions"]:
				hit = true
		if str(cases[sid]) == "" or AssetVfx.frames(str(cases[sid])).is_empty():
			_check(assets == 0, "%s keeps its vector apply burst (assets %d)" % [sid, assets])
		else:
			_check(hit and assets == 1, "%s apply plays one %s sprite (assets %d)" % [sid, cases[sid], assets])
	# Many statuses on one unit draw together without errors
	for sid in ["burn", "poisoned", "sleep", "paralysis", "stun", "freeze", "rooted", "atk_up", "def_up", "slow", "protect", "mark", "partner_guard", "untargetable", "heal_block"]:
		sim.units["opponent_0"].statuses[sid] = {"time_left": 5.0, "stacks": 1}
	for i in 4:
		_tick_view(view, DT)
		await process_frame
	var target = view.get_unit_view("opponent_0")
	_check(target.control == "freeze" and view.call("_aura_of", "opponent_0", "freeze") == "ice", "freeze uses ice and stays distinct from stun")
	_check(view.call("_aura_of", "opponent_0", "partner_guard") == "guard_plates", "damage mitigation uses the guard cue")
	_check(target.ailment_tint.a < 1.0, "the untargetable status gives the sprite a translucent tint")
	sim.units["opponent_0"].statuses.clear()
	_tick_view(view, DT)
	_check(target.ailment_tint == Color.WHITE and target.control == "", "the sprite returns to its own palette as soon as statuses clear")
	var moves: Dictionary = view.get("_moves")
	moves["rage_test"] = {"kind": "signature", "ultimate_pattern": "rage"}
	target.status_sources = {"haste": {"move_id": "rage_test"}}
	_check(view.call("_aura_of", "opponent_0", "haste") == "rage", "a restored rage signature keeps its crimson aura")
	target.status_sources = {}
	_check(view.call("_aura_of", "opponent_0", "haste") == "afterimage", "ordinary haste keeps the speed cue")
	view.set_effect_density(0.3)
	view.get_pixel_effect_layer().clear()
	view.handle_event({"type": "status_applied", "unit_id": "player_0", "status": "burn", "stacks": 1})
	var low_assets: Array = []
	for e in view.get_pixel_effect_layer()._effects:
		if int(e["kind"]) == EffectLayer.Kind.ASSET:
			low_assets.append(e)
	_check_atlas(low_assets.size() == 1 and float(low_assets[0]["life"]) <= 1.1, "low effects: apply sprite is a single finite one-shot")
	for i in 3:
		_tick_view(view, DT)
		await process_frame
	view.set_effect_density(-1.0)
	view.free()


func _test_v5_status_and_effects() -> void:
	Loc.set_locale("en")
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	_check(view.call("_show_tick_feedback", {"periodic": true, "unit_id": "player_0", "time": 1.0}, "heal"), "first periodic heal displays")
	_check(not view.call("_show_tick_feedback", {"periodic": true, "unit_id": "player_0", "time": 1.2}, "heal"), "rapid periodic heal hidden")
	_check(view.call("_show_tick_feedback", {"periodic": true, "unit_id": "player_0", "time": 1.8}, "heal"), "later periodic heal displays")
	_check(view.call("_show_tick_feedback", {"unit_id": "player_0", "time": 1.9}, "heal"), "direct heal always displays")
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	# Agility: speed lines and ghosts
	sim.use_skill("player_0", "agility")
	_drain(sim, view)
	var log1: Array = view.get_vfx_log()
	var has_agility := false
	for e in log1:
		if str(e["profile"]) == "agility" and str(e["phase"]) == "cast" and int(e["count"]) >= 2:
			has_agility = true
	_check(has_agility, "agility skill_used -> agility cast primitives (%s)" % str(log1))
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.SPEEDLINES) and not view.get_effect_layer().has_kind(EffectLayer.Kind.AFTERIMAGE), "agility has speed lines and leaves sprite copies for real dashes")
	var pv = view.get_unit_view("player_0")
	_tick_view(view, DT)
	_check(pv.statuses.has("speed_up") and pv.status_stacks("speed_up") == 1, "speed_up status on view (stacks 1)")
	# Ghosts are sampled while moving
	var u0 = sim.units["player_0"]
	for i in 10:
		u0.position += Vector2(6, 0)
		_tick_view(view, DT)
	_check(view._speed_trails.is_empty(), "speed buff does not add copies to walking")
	# Swords Dance twice: circling blades and a stack
	sim.use_skill("player_0", "swords_dance")
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.ORBIT) and view.get_effect_layer().has_kind(EffectLayer.Kind.GLYPH), "swords dance: orbiting blades + attack glyph")
	sim.use_skill("player_0", "swords_dance")
	var evs: Array = sim.drain_events()
	var stack_ev := false
	for ev in evs:
		if str((ev as Dictionary)["type"]) == "status_stacks_changed" and int((ev as Dictionary)["stacks"]) == 2:
			stack_ev = true
		view.handle_event(ev)
	_check(stack_ev, "swords dance again -> status_stacks_changed stacks 2")
	_check(" ".join(view.get_floating_texts()).contains("×2"), "stack text shown (%s)" % " ".join(view.get_floating_texts()))
	_check(view.call("_aura_of", "player_0", "attack_up") == "blades", "attack_up aura recorded = blades")
	# Focus Energy: a focusing glow
	sim.use_skill("player_0", "focus_energy")
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.CONVERGE), "focus energy: converging focus lines")
	_tick_view(view, DT)
	await process_frame
	# Status row: one for the active unit, with stacks and seconds
	var rows: Array = view.get_status_rows()
	var row: Dictionary = {}
	for r in rows:
		if str((r as Dictionary)["unit_id"]) == "player_0":
			row = r
	_check(not row.is_empty(), "status row drawn for player_0 (%s)" % str(rows))
	var atk: Dictionary = {}
	for it in row.get("items", []):
		if str((it as Dictionary)["id"]) == "attack_up":
			atk = it
	_check(int(atk.get("stacks", 0)) == 2 and str(atk.get("text", "")).begins_with("×2"), "attack_up row item shows ×2 (%s)" % str(atk))
	var left: float = float((sim.units["player_0"].statuses["attack_up"] as Dictionary)["time_left"])
	_check(int(atk.get("seconds", -1)) == ceili(left), "row shows remaining whole seconds (%s vs %.2f)" % [str(atk), left])
	_check(int(row.get("items", []).size()) == 3, "three statuses on the row (speed / attack / crit)")
	# The partner has its own row
	sim.summon_partner("player", "player_2")
	sim.settle()
	_drain(sim, view)
	sim.apply_status("player_2", "speed_up", 4.0, "player_2", "agility")
	_drain(sim, view)
	for i in 3:
		_tick_view(view, DT)
	await process_frame
	var partner_row := false
	var main_row := false
	for r in view.get_status_rows():
		var rd: Dictionary = r
		if str(rd["unit_id"]) == "player_2" and bool(rd["partner"]) and (rd["items"] as Array).size() == 1:
			partner_row = true
		if str(rd["unit_id"]) == "player_0" and not bool(rd["partner"]):
			main_row = true
	_check(partner_row and main_row, "main and partner have separate status rows")
	# Thunder Wave paralyses the own unit: arc wave, electric net and control tint
	sim.use_skill("opponent_0", "thunder_wave")
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.ARCS) and view.get_effect_layer().has_kind(EffectLayer.Kind.LATTICE), "thunder wave: arcs + lattice")
	_check(not view.get_effect_layer().has_kind(EffectLayer.Kind.BOLT), "thunder wave draws no jagged bolt")
	_tick_view(view, DT)
	_check(pv.control == "paralysis", "paralysis -> control state (%s)" % pv.control)
	var paralyzed_mod := false
	for i in 12:
		_tick_view(view, DT)
		if pv.shake_offset(float(i) * 0.07) != Vector2.ZERO:
			paralyzed_mod = true
	_check(paralyzed_mod, "paralysis: intermittent twitch")
	await process_frame
	# Thunderbolt: telegraph, then a zigzag strike
	sim.grant_signature("player_0")
	var sig_card: Dictionary = {}
	for c in sim.get_hand("player"):
		if str(c["kind"]) == "signature":
			sig_card = c
	sim.units["player_0"].statuses.erase("paralysis")
	sim.settle()
	sim.set_pokeballs("player", 5)
	sim.play_card("player", str(sig_card["card_id"]), {"point": sim.units["opponent_0"].position})
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.CONVERGE) or view.get_effect_layer().has_kind(EffectLayer.Kind.SPARKS), "thunderbolt telegraph: charging cast")
	_check(not view.get_telegraph_ids().is_empty(), "signature keeps its telegraph")
	for i in 60:
		_pump(sim, view, 1)
	var bolt_seen := false
	for e in view.get_vfx_log():
		if str(e["profile"]) == "thunderbolt" and str(e["phase"]) == "impact":
			bolt_seen = true
	_check(bolt_seen, "thunderbolt resolve -> impact phase (bolts)")
	# Protect: a barrier, and "protected" when it blocks
	sim.use_skill("opponent_0", "protect")
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.BARRIER), "protect: barrier shown")
	var ov = view.get_unit_view("opponent_0")
	_tick_view(view, DT)
	_check(ov.protected, "protect -> view.protected")
	sim._apply_damage(sim.units["player_0"], sim.units["opponent_0"], "thunder_shock", 0.1)
	_drain(sim, view)
	_check(" ".join(view.get_floating_texts()).contains(Loc.t("battle.fx.protected")), "blocked hit -> PROTECTED text")
	_check(int(sim.units["opponent_0"].hp) == int(sim.units["opponent_0"].max_hp), "protect blocked damage in mock")
	await process_frame
	# Sleep and stun belong to the control category
	sim.apply_status("opponent_1", "sleep", 2.0)
	sim.apply_status("player_1", "stun", 1.0)
	_check(VfxLibrary.status_category("sleep") == "sleep" and VfxLibrary.status_category("stun") == "stun", "sleep / stun categories")
	_check(VfxLibrary.status_category("brand_new", {"control": "sleep"}) == "sleep" and VfxLibrary.status_category("x", {"protect": true}) == "protect", "unknown ids categorized by status config")
	_check(VfxLibrary.status_category("x", {"stat": "speed", "mult": 1.3}) == "speed_up" and VfxLibrary.status_category("y", {"stat": "crit_stage", "stage_delta": 1}) == "crit_up", "stat-based categories")
	_check(VfxLibrary.normalize_statuses({"burn": 2.5, "attack_up": {"time_left": 3.0, "stacks": 2}}) == {"burn": {"time_left": 2.5, "stacks": 1}, "attack_up": {"time_left": 3.0, "stacks": 2}}, "statuses normalize old + v5 formats")
	_check(VfxLibrary.normalize_statuses({"attack_up_1": 4.0}, {"attack_up_1": 3}) == {"attack_up_1": {"time_left": 4.0, "stacks": 3}}, "local BattleUnit statuses + status_stacks merged")
	_check(VfxLibrary.status_category("speed_up_2") == "speed_up" and VfxLibrary.status_category("attack_down_1") == "attack_down" and VfxLibrary.status_category("toxic") == "poison", "suffixed canon status ids categorized")
	_check(not BattleText.resolve(BattleText.status_ref("attack_up_1")).contains("_") and not BattleText.resolve(BattleText.status_ref("attack_up_1")).contains("1"), "suffixed status id gets a readable name (%s)" % BattleText.resolve(BattleText.status_ref("attack_up_1")))
	# Without a record in status_sources the lasting effect comes from the source move
	var pv1 = view.get_unit_view("player_0")
	pv1.status_sources = {"crit_up": {"source_id": "player_0", "move_id": "focus_energy"}}
	(view.get("_aura_rec") as Dictionary).erase("player_0")
	_check(view.call("_aura_of", "player_0", "crit_up") == "focus", "status_sources move -> profile aura")
	# Reduced effects create fewer primitives of a profile but keep its main outline
	view.set_effect_density(1.0)
	var full_n: int = view.play_vfx("swords_dance", "cast", Vector2(200, 300), Vector2(200, 200))
	view.set_effect_density(0.3)
	_check(view.is_low_effects(), "density 0.3 -> low effects")
	var low_n: int = view.play_vfx("swords_dance", "cast", Vector2(200, 300), Vector2(200, 200))
	_check(low_n >= 1 and low_n < full_n, "low effects keep key outline (%d < %d)" % [low_n, full_n])
	for i in 6:
		_tick_view(view, DT)
	await process_frame
	view.set_effect_density(-1.0)
	_check(not view.is_low_effects(), "auto density is not low mode")
	view.free()
	# Reconnect: a new view draws lasting effects from the snapshot alone
	var view2 := _make_view(sim)
	view2.set_field_rect(Rect2(0, 206, 720, 758))
	sim.drain_events()
	sim.units["opponent_0"].statuses["protect"] = {"time_left": 1.2, "stacks": 1}
	sim.units["player_0"].statuses["paralysis"] = {"time_left": 2.0, "stacks": 1}
	for i in 2:
		_tick_view(view2, DT)
	await process_frame
	_check(view2.call("_aura_of", "opponent_0", "protect") == "barrier" and view2.call("_aura_of", "player_0", "paralysis") == "static", "snapshot restore infers auras")
	_check(view2.get_unit_view("opponent_0").protected and view2.get_unit_view("player_0").control == "paralysis", "snapshot restore: protect / control visuals")
	var restored := 0
	for r in view2.get_status_rows():
		restored += ((r as Dictionary)["items"] as Array).size()
	_check(restored >= 2, "snapshot restore: status rows drawn (%d)" % restored)
	view2.free()


func _test_impact_direction() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	var fx = view.get_effect_layer()
	for spec in [["tackle", EffectLayer.Kind.HIT_ARC], ["thunder_shock", EffectLayer.Kind.SPEEDLINES]]:
		fx.clear()
		view.handle_event({"type": "damage", "source_id": "player_0", "target_id": "opponent_0",
			"move_id": spec[0], "amount": 8, "max_hp": 100, "effectiveness": 1.0})
		_check(fx.has_kind(spec[1]), "%s: direct hit has directional impact" % spec[0])

	fx.clear()
	view.get_pixel_effect_layer().clear()
	view._ground_assets.clear()
	view.handle_event({"type": "damage", "source_id": "player_0", "target_id": "opponent_0",
		"move_id": "razor_leaf", "amount": 8, "max_hp": 100, "effectiveness": 1.0})
	_check(fx.has_kind(EffectLayer.Kind.SLASH) and fx.has_kind(EffectLayer.Kind.ELEMENTAL),
		"Razor Leaf keeps its cut and leaf silhouettes")
	_check(not fx.has_kind(EffectLayer.Kind.STARBURST) and not fx.has_kind(EffectLayer.Kind.FLASH)
		and view.get_pixel_effect_layer().effect_count() == 0 and view._ground_assets.effect_count() == 0,
		"ordinary Grass hit avoids layered explosions")
	_check(fx._effects.all(func(effect): return float(effect["life"]) <= 0.22),
		"Grass contact feedback clears quickly so follow-up hits remain readable")
	view.handle_event({"type": "projectile_ended", "owner_id": "player_0", "position": Vector2(240, 240),
		"move_id": "razor_leaf", "reason": "unit", "hit": true})
	var sparks: Dictionary = fx._effects.back()
	_check(int(sparks["kind"]) == EffectLayer.Kind.SPARKS and float(sparks["reach"]) <= 27.0,
		"Grass projectile hit keeps a short arrival cue")
	for element in ALL_TYPES:
		fx.clear()
		view._texts.clear()
		var move_id := "test_ordinary_" + element
		view._moves[move_id] = {"kind": "projectile", "type": element, "power": 18.0}
		var hit := {"type": "damage", "source_id": "player_0", "target_id": "opponent_0",
			"move_id": move_id, "amount": 4, "max_hp": 100, "effectiveness": 1.0}
		view.handle_event(hit)
		_check(fx._effects.any(func(effect): return effect.get("element", "") == element),
			"%s keeps its elemental impact shape" % element)
		_check(fx.effect_count() <= 3 and not fx.has_kind(EffectLayer.Kind.STARBURST)
			and not fx.has_kind(EffectLayer.Kind.FLASH)
			and view.get_pixel_effect_layer().effect_count() == 0,
			"%s basic hit skips the explosion overlays" % element)
		var effects: int = fx.effect_count()
		var texts: int = view.get_floating_text_entries().size()
		view.handle_event(hit)
		_check(fx.effect_count() == effects and view.get_floating_text_entries().size() == texts + 1,
			"%s overlapping hits share decoration and still display every damage number" % element)
		view._time += 0.10
		view.handle_event(hit)
		_check(fx.effect_count() > effects, "%s follow-up hit can play its own impact" % element)
	var receiver = view.get_unit_view("opponent_0")
	_check(receiver._soft_hit_flash and is_equal_approx(receiver.flash_timer, UnitView.BASIC_FLASH_TIME),
		"ordinary hits briefly brighten the sprite with its colours intact")
	view.handle_event({"type": "damage", "source_id": "player_0", "target_id": "opponent_0",
		"move_id": "thunderbolt", "amount": 20, "max_hp": 100, "effectiveness": 1.0})
	_check(not receiver._soft_hit_flash and is_equal_approx(receiver.flash_timer, UnitView.FLASH_TIME),
		"signature damage retains its brighter hit reaction")
	fx.clear()
	var launch := {"type": "projectile_launched", "from": Vector2(200, 350), "velocity": Vector2.UP * 300.0,
		"unit_id": "player_0", "move_id": "water_gun", "pattern": "fan"}
	for pellet in 5:
		launch["projectile_id"] = "spread_%d" % pellet
		view.handle_event(launch)
	_check(fx.effect_count() == 1 and fx.has_kind(EffectLayer.Kind.SPEEDLINES),
		"the five-shot volley plays one launch cue")
	_check(ArenaView._projectile_shape("orb", "electric") == "bolt" and
		ArenaView._projectile_shape("orb", "water") == "droplet" and
		ArenaView._projectile_shape("leaf", "grass") == "leaf", "travel silhouette follows move and type")
	view.free()
	await process_frame


func _test_combat_circle_cues() -> void:
	var view := _make_view(UiMock.new())
	var fx = view.get_effect_layer()
	var floor = view._ground_assets
	view._moves["test_basic_ring"] = {"kind": "projectile", "type": "fire", "power": 18.0}
	view.handle_event({"type": "attack_started", "unit_id": "player_0", "target_id": "opponent_0",
		"move_id": "test_basic_ring", "windup": 0.5})
	_check(not fx.has_kind(EffectLayer.Kind.RING) and floor.effect_count() == 0,
		"a basic windup does not use the default spell ring")
	view.handle_event({"type": "attack_pattern_resolved", "unit_id": "player_0", "move_id": "tackle",
		"pattern": "spin", "origin": Vector2(240, 300), "center": Vector2(240, 300),
		"direction": Vector2.UP, "shape": "circle", "length": 60.0})
	_check(fx.has_kind(EffectLayer.Kind.ATTACK_SWEEP) and not fx.has_kind(EffectLayer.Kind.RING),
		"a spin draws open slashes instead of a floor ring")
	fx.clear()
	view.handle_event({"type": "identity_proc", "unit_id": "player_0", "family": "mew",
		"trigger": "enemy_windup", "vfx": "identity_mew", "effects": ["blink"]})
	_check(not fx.has_kind(EffectLayer.Kind.RING), "Mew's dodge does not draw the healing aura ring")
	var feet: Vector2 = view.get_unit_view("player_0").position
	fx.clear()
	view.handle_event({"type": "identity_proc", "unit_id": "player_0", "family": "mew",
		"trigger": "cast", "vfx": "identity_mew", "effects": ["zone"]})
	_check(fx._effects.any(func(e): return e["kind"] == EffectLayer.Kind.RING and e["pos"] == feet),
		"Mew's actual aura can show a ring at the caster's feet")
	floor.clear()
	view.handle_event({"type": "signature_telegraph", "unit_id": "player_0", "move_id": "thunderbolt",
		"telegraph_id": "ritual_test", "side": "player", "windup": 0.7, "center": Vector2(240, 240)})
	_check_atlas(floor._effects.any(func(e): return e["kind"] == EffectLayer.Kind.ASSET and e["pos"] == feet),
		"an ultimate still lays a spell circle under the caster")
	view.free()
	await process_frame


# Critical text is larger, says so, and comes with an impact effect.
func _test_crit_feedback() -> void:
	for locale: String in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		var sim = UiMock.new()
		sim.drain_events()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		_tick_view(view, DT)
		sim._apply_damage(sim.units["player_0"], sim.units["opponent_0"], "thunder_shock", 0.1)
		_drain(sim, view)
		var normal_size := 0.0
		var outgoing_color_found := false
		for e in view.get_floating_text_entries():
			normal_size = maxf(normal_size, float((e as Dictionary)["size"]))
			if str((e as Dictionary)["text"]).is_valid_int() and (e as Dictionary)["color"] == view.call("_damage_number_color", "player_0", 1.0):
				outgoing_color_found = true
		_check(outgoing_color_found, "%s: own damage number uses ally color" % locale)
		_check(view.call("_damage_number_color", "opponent_0", 1.0) == ArenaView.ENEMY_DAMAGE_COLOR, "%s: enemy damage uses enemy color" % locale)
		sim.force_crit_next = true
		var evs: Array = sim.drain_events()
		sim._apply_damage(sim.units["player_0"], sim.units["opponent_0"], "thunder_shock", 0.1)
		evs = sim.drain_events()
		var crit_ev: Dictionary = {}
		for ev in evs:
			if str((ev as Dictionary)["type"]) == "damage":
				crit_ev = ev
			view.handle_event(ev)
		_check(bool(crit_ev.get("critical", false)), "%s: damage event critical" % locale)
		var crit_text := false
		var crit_size := 0.0
		for e in view.get_floating_text_entries():
			var ed: Dictionary = e
			if str(ed["text"]) == Loc.t("battle.fx.crit"):
				crit_text = true
			if str(ed["text"]) == str(int(crit_ev.get("amount", -1))):
				crit_size = maxf(crit_size, float(ed["size"]))
		_check(crit_text, "%s: crit label shown (%s)" % [locale, str(view.get_floating_texts())])
		_check(crit_size > normal_size, "%s: crit number bigger (%.0f > %.0f)" % [locale, crit_size, normal_size])
		_check(view.get_effect_layer().has_kind(EffectLayer.Kind.CRIT), "%s: crit burst effect" % locale)
		_check(view.get_shake_strength() == 0.0 and view._camera_target_zoom == 1.0, "%s: crit leaves the camera stable" % locale)
		# A critical briefly stops both units' view clocks; sim positions are unchanged
		var hit_v = view.get_unit_view("opponent_0")
		var src_v = view.get_unit_view("player_0")
		_check(hit_v.hit_stop_left > 0.0 and src_v.hit_stop_left > 0.0, "%s: crit hit-stop on attacker and target" % locale)
		_check(view.get_effect_layer().get("spawn_hold") == 0.0, "%s: effect hold is reset after the hit" % locale)
		var frozen_anim: float = hit_v.anim_time
		var frozen_pos: Vector2 = hit_v.position
		_tick_view(view, DT)
		_check(hit_v.anim_time == frozen_anim and hit_v.position == frozen_pos, "%s: hit-stop freezes the sprite clock only" % locale)
		for f in 6:
			_tick_view(view, DT)
		_check(hit_v.hit_stop_left == 0.0 and hit_v.anim_time > frozen_anim, "%s: sprite clock resumes after hit-stop" % locale)
		# No frame stop with reduced effects
		view.set_effect_density(0.3)
		for f in 12:
			_tick_view(view, DT)
		sim.force_crit_next = true
		sim._apply_damage(sim.units["player_0"], sim.units["opponent_0"], "thunder_shock", 0.1)
		_drain(sim, view)
		_check(hit_v.hit_stop_left == 0.0, "%s: no hit-stop in low effects" % locale)
		view.set_effect_density(0.0)
		_tick_view(view, DT)
		await process_frame
		var px: int = view.take_min_text_px()
		_check(px >= 10, "%s: crit texts >= 10px (%d)" % [locale, px])
		view.free()
	Loc.set_locale("en")


# visual_scale scales around the feet with a short transition; health bar and labels rise with the
# body and the radius follows the snapshot.
func _test_visual_scale() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	var v = view.get_unit_view("player_0")
	_check(is_equal_approx(v.current_scale(), 1.0) and is_equal_approx(v.visual_scale, 1.0), "stage 1 visual scale 1.0")
	var head0: float = v.head_height()
	var label0: Vector2 = view.call("_head_pos", v)
	var tex: Texture2D = v.current_texture()
	_check(tex != null, "unit has a texture")
	var r1: Rect2 = v.sprite_rect(tex, 1.0)
	var r2: Rect2 = v.sprite_rect(tex, 1.3)
	var foot1: Vector2 = (v.position - r1.position) / r1.size
	var foot2: Vector2 = (v.position - r2.position) / r2.size
	_check(foot1.is_equal_approx(foot2), "foot anchor fixed under scaling (%s vs %s)" % [foot1, foot2])
	_check(r2.size.y > r1.size.y and absf(r2.end.y - r1.end.y) < r2.size.y * 0.2, "larger body grows upward from the feet")
	var r_before: float = float(sim.units["player_0"].radius)
	sim.evolve_unit("player_0")  # a two-stage family: the final size comes from the stage's visual_scale, 1.12 by default
	_drain(sim, view)
	var u = sim.units["player_0"]
	var want: float = float(u.visual_scale)
	_check(want > 1.0 and float(u.radius) > r_before, "mock evolve: visual_scale grows to %.2f, radius grows (%.2f > %.2f)" % [want, float(u.radius), r_before])
	_tick_view(view, 0.1)
	_check(v.is_scaling() and v.current_scale() > 1.0, "evolve: short scale transition running (%.3f)" % v.current_scale())
	var peak := 0.0
	for i in 20:
		_tick_view(view, DT)
		peak = maxf(peak, v.scale_shown)
	_check(peak > want, "transition briefly overshoots (%.3f > %.3f)" % [peak, want])
	for i in 30:
		_tick_view(view, DT)
	_check(not v.is_scaling() and is_equal_approx(v.scale_shown, want), "transition settles at %.2f (%.3f)" % [want, v.scale_shown])
	_check(is_equal_approx(v.radius, float(u.radius)), "view radius follows snapshot radius")
	_check(v.head_height() > head0, "HP bar rises with body (%.1f > %.1f)" % [v.head_height(), head0])
	_check((view.call("_head_pos", v) as Vector2).y < label0.y, "head labels rise with body")
	# A visual_scale from a snapshot, without an evolved event, also applies
	u.visual_scale = 1.3
	for i in 30:
		_tick_view(view, DT)
	_check(is_equal_approx(v.scale_shown, 1.3), "snapshot visual_scale applied (%.3f)" % v.scale_shown)
	_check(is_equal_approx(float(view.call("_body_vfx_scale", v)), 1.3), "skill size follows shown body size")
	_check(is_equal_approx(float(view.call("_regular_vfx_scale", "ember", v)), 1.45 * 1.3), "regular move profile grows with caster")
	_check(is_equal_approx(float(view.call("_regular_vfx_scale", "thunderbolt", v)), 1.0), "signature keeps its own size")
	var fx = view.get_effect_layer()
	view.handle_event({"type": "projectile_launched", "unit_id": "player_0", "move_id": "ember", "from": u.position})
	var launch_streak_found := false
	for effect in fx.get("_effects"):
		if int(effect.get("kind", -1)) == EffectLayer.Kind.SPEEDLINES and is_equal_approx(float(effect.get("s", 0.0)), 1.3):
			launch_streak_found = true
	_check(launch_streak_found, "projectile launch streak grows with caster")
	view.handle_event({"type": "skill_used", "unit_id": "player_0", "move_id": "agility", "kind": "status"})
	var agility_afterimage_found := false
	var generic_skill_ring_found := false
	for effect in fx.get("_effects"):
		if int(effect.get("kind", -1)) == EffectLayer.Kind.AFTERIMAGE:
			agility_afterimage_found = true
		if int(effect.get("kind", -1)) == EffectLayer.Kind.RING and is_equal_approx(float(effect.get("r1", 0.0)), 72.0 * 1.3):
			generic_skill_ring_found = true
	_check(not agility_afterimage_found and not generic_skill_ring_found, "support skill cast uses speed cues without a movement copy")
	await process_frame
	view.free()


# Entrance ball, recall and faint dust with full and reduced effects; reduced creates fewer.
func _test_enter_recall_faint_fx() -> void:
	var spawned := {}
	for low: bool in [false, true]:
		var tag := "low" if low else "full"
		var sim = UiMock.new()
		sim.drain_events()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_effect_density(0.3 if low else 1.0)
		_tick_view(view, DT)
		var fx = view.get_effect_layer()
		fx.clear()
		var ghosts_before: int = (view.get("_ghosts") as Array).size()
		sim._voluntary_swap("player", "player_1")
		_drain(sim, view)
		spawned[tag] = fx.effect_count()
		var vin = view.get_unit_view("player_1")
		var ghosts: Array = view.get("_ghosts")
		_check(ghosts.size() == ghosts_before + 1 and (ghosts[-1] as Dictionary).has("to"), tag + " swap out: recall ghost pulled toward the ball")
		_check(bool((ghosts[-1] as Dictionary).get("beam", false)) != low, tag + " swap out: recall beam only in full effects")
		_check(fx.has_kind(EffectLayer.Kind.BALL_ENTER) != low, tag + " swap in: poke ball arc only in full effects")
		_check(fx.has_kind(EffectLayer.Kind.RING), tag + " swap in/out: side-colour ring kept")
		if low:
			_check(vin.enter_hold <= 0.0 and is_equal_approx(vin.enter_timer, UnitView.ENTER_TIME), "low swap in: bounce starts at once (no ball hold)")
		else:
			_check(vin.enter_hold > 0.0 and vin.current_alpha() <= 0.0, "full swap in: unit hidden while the ball flies")
		# After 0.6 s it can be attacked, so sprite and health bar must be visible
		for i in 18:
			_tick_view(view, DT)
		_check(vin.enter_hold <= 0.0 and vin.current_alpha() > 0.0, tag + " swap in: sprite visible once targetable")
		_check(vin.enter_timer <= UnitView.ENTER_TIME * 0.6, tag + " swap in: HP bar shown once targetable (%.2f)" % vin.enter_timer)
		for i in 10:
			_tick_view(view, DT)
		_check((view.get("_ghosts") as Array).size() == ghosts_before, tag + " recall ghost expires")
		if not low:
			# Remote lag: the snapshot has already left entering, so the sprite no longer waits for
			# the ball
			vin.start_enter(UnitView.ENTER_BALL_TIME)
			sim.units["player_1"].state = "idle"
			_tick_view(view, DT)
			_check(vin.enter_hold <= 0.0, "late ball enter never hides a targetable unit")
		# Faint: a grey ring, plus dust and darkening with full effects
		fx.clear()
		var fid: String = str(sim.active["opponent"])
		sim.units[fid].hp = 0
		sim.units[fid].state = "fainted"
		view.handle_event({"type": "unit_fainted", "unit_id": fid, "side": "opponent"})
		_check(fx.has_kind(EffectLayer.Kind.RING), tag + " faint: grey ring")
		_check(fx.has_kind(EffectLayer.Kind.DEBRIS) != low, tag + " faint: dust puff only in full effects")
		spawned[tag] = int(spawned[tag]) + fx.effect_count()
		var fv = view.get_unit_view(fid)
		for i in 12:
			_tick_view(view, DT)
		_check(fv.faint_time > 0.0 and fv.current_alpha() > 0.9, tag + " faint: still visible before the fade")
		await process_frame
		view.free()
	_check(int(spawned["low"]) < int(spawned["full"]), "low effects spawn fewer enter/faint effects (%d < %d)" % [int(spawned["low"]), int(spawned["full"])])


static func _layer_has(layer, kind: int, style: String = "") -> bool:
	for e in (layer.get("_effects") as Array):
		if int((e as Dictionary)["kind"]) == kind and (style == "" or str((e as Dictionary).get("style", "")) == style):
			return true
	return false


func _effect_total(view: Node2D) -> int:
	return view.get_effect_layer().effect_count() + view.get_pixel_effect_layer().effect_count() + (view.get("_ground_assets")).effect_count()


func _clear_layers(view: Node2D) -> void:
	view.get_effect_layer().clear()
	view.get_pixel_effect_layer().clear()
	(view.get("_ground_assets")).clear()


# Terrain, barrel, partner and result beats: full effects add sprites and confetti, reduced ones
# keep the main outline.
func _test_scene_moments() -> void:
	var spawned := {}
	for low: bool in [false, true]:
		var tag := "low" if low else "full"
		var sim = UiMock.new()
		sim.drain_events()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_effect_density(0.3 if low else 1.0)
		_tick_view(view, DT)
		var fx = view.get_effect_layer()
		var pfx = view.get_pixel_effect_layer()
		var ga = view.get("_ground_assets")
		var total := 0
		# Terrain: a magic circle and ring at the caster, a wave in step with the revealed tiles;
		# moving decoration only with full effects
		_clear_layers(view)
		sim._set_terrain("lava", "player", 8.0, "player_0")
		_drain(sim, view)
		_check(view.get_terrain_renderer().get_terrain() == "lava" and view.get_terrain_renderer().is_transitioning(), tag + " terrain: lava wipe")
		_check(fx.has_kind(EffectLayer.Kind.RING), tag + " terrain: burst ring at the caster")
		_check(not fx.has_kind(EffectLayer.Kind.FIELD_WAVE), tag + " terrain: no second, out-of-sync field wave")
		_check_atlas(ga.has_kind(EffectLayer.Kind.ASSET) != low, tag + " terrain: summoning circle only in full effects")
		total += _effect_total(view)
		_tick_view(view, DT)
		_check(bool(view.get_terrain_renderer().ambient) != low, tag + " terrain: ambient sparks follow effect density")
		await process_frame
		# Barrel: landing dust, hit stars and splinters, a shock wave with iron pieces
		_clear_layers(view)
		var b: Dictionary = sim.spawn_barrel(Vector2(240, 330))
		var bid: String = str(b["id"])
		_pump(sim, view, 45)
		_check(str(view.get_barrel_state(bid).get("state", "")) == "landed", tag + " barrel: landed")
		_check_atlas(ga.has_kind(EffectLayer.Kind.ASSET) != low, tag + " barrel: landing dust ring only in full effects")
		total += _effect_total(view)
		_clear_layers(view)
		sim.damage_barrel(bid, 12, "player", "player_0")
		_drain(sim, view)
		_check(fx.has_kind(EffectLayer.Kind.SPARKS), tag + " barrel hit: sparks")
		_check_atlas(pfx.has_kind(EffectLayer.Kind.ASSET) != low, tag + " barrel hit: hit star only in full effects")
		total += _effect_total(view)
		_clear_layers(view)
		sim.damage_barrel(bid, 999, "player", "player_0")
		_drain(sim, view)
		_check(fx.has_kind(EffectLayer.Kind.DEBRIS), tag + " barrel break: planks")
		_check_atlas(ga.has_kind(EffectLayer.Kind.ASSET) != low, tag + " barrel break: flattened shockwave only in full effects")
		total += _effect_total(view)
		# Partner: a ball in partner colour and a summoning circle; the recall uses the same colour
		_clear_layers(view)
		sim.summon_partner("player", "player_2")
		_drain(sim, view)
		var pv = view.get_unit_view("player_2")
		_check(fx.has_kind(EffectLayer.Kind.BALL_ENTER) != low, tag + " partner: ball arc only in full effects")
		_check_atlas(ga.has_kind(EffectLayer.Kind.ASSET) != low, tag + " partner: landing dust only in full effects")
		_check((pv.enter_hold > 0.0) != low, tag + " partner: hidden until the ball opens (full only)")
		var balls: Array = []
		for e in (fx.get("_effects") as Array):
			if int((e as Dictionary)["kind"]) == EffectLayer.Kind.BALL_ENTER:
				balls.append(e)
		_check(low or (balls.size() == 1 and (balls[0] as Dictionary).get("ball", EffectLayer.BALL_RED) != EffectLayer.BALL_RED), tag + " partner: ball is partner-coloured, not the red switch-in ball")
		total += _effect_total(view)
		sim.settle()
		for i in 20:
			_tick_view(view, DT)
		var ghosts_before: int = (view.get("_ghosts") as Array).size()
		sim._return_partner("player", "timeout")
		_drain(sim, view)
		var ghosts: Array = view.get("_ghosts")
		_check(ghosts.size() == ghosts_before + 1 and (ghosts[-1] as Dictionary).has("to") and (ghosts[-1] as Dictionary).has("recall"), tag + " partner return: pulled back into a partner-coloured ball")
		await process_frame
		# Victory: the last blow in slow motion with a line that names it, then the body stays down, and only after
		# the fall the K.O. banner, gold flash, circle, stars, confetti and two jumps of the winner
		_clear_layers(view)
		var foe: String = str(sim.active["opponent"])
		sim.units[foe].hp = 0
		sim.units[foe].state = "fainted"
		var hero := str(sim.active["player"])
		view.handle_event({"type": "damage", "source_id": hero, "target_id": foe, "move_id": "", "amount": 9, "hp": 0, "max_hp": 100})
		view.handle_event({"type": "unit_fainted", "unit_id": foe, "side": "opponent"})
		sim.force_end("A")
		_drain(sim, view)
		var beat: Dictionary = view.get_end_beat()
		_check(view.get_end_outcome() == "victory" and bool(beat.get("ko", false)), tag + " victory: outcome + K.O. banner (%s)" % beat)
		_check(view.get_time_scale() < 0.5, tag + " victory: final hit plays in slow motion")
		view.handle_event({"type": "barrel_warning", "barrel_id": "late", "position": Vector2(100, 100), "land_in": 1.0})
		_tick_view(view, DT)
		_check(view.get_barrel_state("late").is_empty(), tag + " victory: no barrel is announced after the last blow")
		_check((beat.get("blow", {}) as Dictionary).get("target_id", "") == foe and view._ending.blow_text() != "", tag + " victory: the last blow is named")
		_check(view.get_flash_alpha() <= 0.0 and (beat["winners"] as Array).is_empty(), tag + " victory: no cheer before the fall is seen")
		_check((view.get("_camera_target_zoom") > 1.05) != low, tag + " victory: the camera moves in on the blow")
		while float(view.get_end_beat()["t"]) < 1.36:
			_tick_view(view, DT)
		beat = view.get_end_beat()
		_check(view.get_unit_view(foe).is_drawable(), tag + " victory: whoever fell is still on the ground")
		_check(view.get_flash_alpha() > 0.0, tag + " victory: flash after the fall")
		_check(view.get_unit_view(foe).knock.length() > 10.0, tag + " victory: whoever fell was thrown back")
		_check((beat["winners"] as Array).has(str(sim.active["player"])), tag + " victory: viewer's active unit celebrates")
		_check(_layer_has(fx, EffectLayer.Kind.DEBRIS, "confetti") != low, tag + " victory: confetti only in full effects")
		total += _effect_total(view)
		var winner_v = view.get_unit_view(str(sim.active["player"]))
		var hopped := false
		for i in 30:
			_tick_view(view, DT)
			hopped = hopped or winner_v.hop_height > 0.0
		_check(hopped, tag + " victory: winner hops")
		_check(is_equal_approx(view.get_time_scale(), 1.0), tag + " victory: slow motion is over at the cheer")
		for i in 60:
			_tick_view(view, DT)
		_check(view.get_unit_view(foe).is_drawable(), tag + " victory: the body does not fade before the result")
		await process_frame
		spawned[tag] = total
		view.free()
	# Defeat: grey K.O., no flash or confetti, a darker arena. A draw or abort shows nothing
	var sim2 = UiMock.new()
	sim2.drain_events()
	var view2 := _make_view(sim2)
	view2.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view2, DT)
	view2.get_effect_layer().clear()
	sim2.force_end("B")
	_drain(sim2, view2)
	_check(view2.get_end_outcome() == "defeat", "defeat: outcome")
	_check(view2.get_flash_alpha() <= 0.0 and not _layer_has(view2.get_effect_layer(), EffectLayer.Kind.DEBRIS, "confetti"), "defeat: muted (no flash, no confetti)")
	_check((view2.get_end_beat()["winners"] as Array).is_empty(), "defeat: nobody celebrates")
	for i in 10:
		_tick_view(view2, DT)
	await process_frame
	view2.handle_event({"type": "battle_ended", "winner": "draw", "winner_team": "draw", "reason": "time_limit"})
	_check(view2.get_end_outcome() == "draw" and is_equal_approx(view2.get_time_scale(), 1.0), "draw: no end beat")
	view2.free()
	# A 2v2 viewer on team B: team B winning is a victory
	var sim3 = UiMock.new(1, 0.0, {}, UiMock.default_match_2v2())
	sim3.drain_events()
	var view3 := _make_view(sim3)
	view3.set_viewer_side("b1")
	_tick_view(view3, DT)
	view3.handle_event({"type": "battle_ended", "winner": "B", "winner_team": "B", "reason": "knockout"})
	_check(view3.get_end_outcome() == "victory", "2v2 B viewer: team B win is a victory")
	view3.free()
	_check(int(spawned["low"]) < int(spawned["full"]), "low effects spawn fewer scene-moment effects (%d < %d)" % [int(spawned["low"]), int(spawned["full"])])
