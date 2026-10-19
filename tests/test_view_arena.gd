extends SceneTree

# 战场画面测试（v2）：godot --headless --path . -s res://tests/test_view_arena.gd
# 覆盖：布局与坐标换算（含 opponent 视角翻转、screen_to_world / world_to_screen 互逆）、
# mock 驱动整场（非追踪投射物、绝招预警 / 结算 / 取消、护盾、出牌、换人、地形；两种视角 × 素材/占位），
# 瞄准预览形状与契约结算一致、远程模式单位插值收敛与投射物外推，以及全程零 error/warning。
# 每帧先手动推进 sim 与画面（固定 dt，可复现），再 await 一帧让 _draw 真正执行。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/view_mock_sim.gd")
const UiMock := preload("res://tests/ui_mock_sim.gd")

const DT := 1.0 / 30.0


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var failures: Array[String] = []
var checks := 0
var logger := CaptureLogger.new()
var draw_count := 0


func _initialize() -> void:
	OS.add_logger(logger)
	_run.call_deferred()


func _run() -> void:
	_test_layout()
	_test_flip_mapping()
	await _run_battle(false, true, "player", false)
	await _run_battle(true, false, "opponent", false)
	await _run_battle(false, true, "opponent", true)
	await _test_aim_preview_shapes()
	await _test_remote_interpolation()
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


func _make_view(sim, lib = null) -> Node2D:
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.setup(sim, lib if lib != null else SpriteLibrary.new())
	# 固定 dt 手动推进，关闭节点自带的 _process（headless 下真实帧间隔不可控）
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.get_node("World/Units").draw.connect(func() -> void: draw_count += 1)
	return view


func _tick_view(view: Node2D, dt: float) -> void:
	view._process(dt)
	view.get_terrain_renderer()._process(dt)
	view.get_effect_layer()._process(dt)
	view.get_pixel_effect_layer()._process(dt)


func _test_layout() -> void:
	var view := _make_view(MockSim.new())
	# 宽受限：720×1000 → 缩放 1.5，纵向居中
	view.set_field_rect(Rect2(0, 100, 720, 1000))
	_check(is_equal_approx(view.view_scale, 1.5), "scale 1.5 got %f" % view.view_scale)
	var p0: Vector2 = view.world_to_screen(Vector2.ZERO)
	var p1: Vector2 = view.world_to_screen(Vector2(480, 576))
	_check(p0.is_equal_approx(Vector2(0, 100 + (1000 - 864) * 0.5)), "top-left maps %s" % p0)
	_check(p1.is_equal_approx(Vector2(720, 100 + (1000 - 864) * 0.5 + 864)), "bottom-right maps %s" % p1)
	# 高受限：720×576 → 缩放 1.0，横向居中
	view.set_field_rect(Rect2(0, 0, 720, 576))
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(Vector2(360, 288)), "center maps when height-limited")
	_check(view.screen_to_world(view.world_to_screen(Vector2(33, 77))).is_equal_approx(Vector2(33, 77)), "screen_to_world inverse")
	view.free()


func _test_flip_mapping() -> void:
	var sim = MockSim.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var ar: Rect2 = view.get_arena_screen_rect()
	view.set_viewer_side("opponent")
	_check(view.is_flipped(), "flipped after set_viewer_side(opponent)")
	# 旋转 180°：世界左上 → 屏幕右下；中心不动；player 出生点（下方）显示在上方
	_check(view.world_to_screen(Vector2.ZERO).is_equal_approx(ar.end), "flip: world origin -> arena bottom-right (%s vs %s)" % [view.world_to_screen(Vector2.ZERO), ar.end])
	_check(view.world_to_screen(Vector2(480, 576)).is_equal_approx(ar.position), "flip: world far corner -> arena top-left")
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(ar.get_center()), "flip: center fixed")
	_check(view.world_to_screen(Vector2(240, 470)).y < ar.get_center().y, "flip: player spawn shown in upper half")
	_check(view.world_to_screen(Vector2(240, 106)).y > ar.get_center().y, "flip: opponent spawn shown in lower half")
	for p: Vector2 in [Vector2(0, 0), Vector2(33, 77), Vector2(480, 576), Vector2(401.5, 12.25)]:
		_check(view.screen_to_world(view.world_to_screen(p)).distance_to(p) < 0.001, "flip: world->screen->world %s" % p)
	for s: Vector2 in [Vector2(10, 300), Vector2(360, 585), Vector2(700, 950)]:
		_check(view.world_to_screen(view.screen_to_world(s)).distance_to(s) < 0.001, "flip: screen->world->screen %s" % s)
	# 显式公式：world = arena_size - (screen - origin) / scale
	var s0 := Vector2(500, 400)
	var expect: Vector2 = Vector2(480, 576) - (s0 - ar.position) / view.view_scale
	_check(view.screen_to_world(s0).is_equal_approx(expect), "flip: explicit formula")
	# 单位画面：位置与朝向都旋转 180°（opponent 单位面朝世界下方 → 屏幕上朝上）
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


func _run_battle(placeholders: bool, use_atlas: bool, viewer: String, remote: bool) -> void:
	var tag := "placeholders=%s atlas=%s viewer=%s remote=%s" % [placeholders, use_atlas, viewer, remote]
	var lib := SpriteLibrary.new()
	lib.force_placeholders = placeholders
	var sim = MockSim.new()
	sim.damage_scale = 0.36   # 加快节奏，保证 20 秒内出现倒地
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
	var saw := {"texts": false, "effects": false, "pixel_fx": false, "water": false, "faint": false, "telegraph": false,
		"shake": false, "flash": false, "shield": false, "projectile": false}
	var flip_dir_ok := true
	var forced_faint := false
	for frame in 600:
		sim.advance(DT)
		for ev in sim.drain_events():
			seen[str(ev["type"])] = true
			view.handle_event(ev)
		_tick_view(view, DT)
		if frame % 3 == 0:
			await process_frame
		if view.floating_text_count() > 0:
			saw["texts"] = true
		if view.get_effect_layer().effect_count() > 0:
			saw["effects"] = true
		if view.get_pixel_effect_layer().effect_count() > 0:
			saw["pixel_fx"] = true
		if view.get_terrain_renderer().get_terrain() == "water":
			saw["water"] = true
		if not view.get_telegraph_ids().is_empty():
			saw["telegraph"] = true
		if view.get_shake_strength() > 0.0:
			saw["shake"] = true
		if view.get_flash_alpha() > 0.0:
			saw["flash"] = true
		if not sim.projectiles.is_empty():
			saw["projectile"] = true
			var p: Dictionary = sim.projectiles[0]
			var dp = view.get_projectile_display_position(str(p["id"]))
			_check(dp is Vector2, "%s: projectile display position" % tag)
		for uid in sim.units:
			var u = sim.units[uid]
			var v = view.get_unit_view(uid)
			if v == null:
				continue
			if v.faint_time >= 0.0 and v.visible:
				saw["faint"] = true
			if v.shield_left > 0.0 and v.visible:
				saw["shield"] = true
			if u.is_on_field() and u.facing.length() > 0.1 and v.dir != SpriteLibrary.dir_index(-u.facing if viewer == "opponent" else u.facing):
				flip_dir_ok = false
		if frame >= 300 and not forced_faint:
			# 确定性地制造一次倒地（mock 的走位命中率不稳定）；单位入场中不可被攻击则顺延
			var victim = sim.get_active_unit("player")
			var killer = sim.get_active_unit("opponent")
			if victim != null and killer != null and victim.is_targetable():
				sim._apply_damage(killer, victim, "tackle", 10.0)
				forced_faint = true
		if frame == 520:
			# 中途重开：setup 必须能重置所有状态（视角保留）
			sim = MockSim.new()
			view.setup(sim, lib)
			_check(view.is_flipped() == (viewer == "opponent"), "%s: setup keeps viewer side" % tag)
	for t: String in ["damage", "projectile_launched", "projectile_ended", "terrain_changed", "unit_swapped", "attack_started",
			"card_played", "shield_applied", "shield_expired", "signature_telegraph", "signature_resolved", "signature_cancelled"]:
		_check(seen.has(t), "%s: mock emitted %s" % [tag, t])
	for k: String in saw:
		_check(bool(saw[k]), "%s: saw %s" % [tag, k])
	_check(flip_dir_ok, "%s: unit facing index matches viewer orientation" % tag)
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


# 拖拽瞄准预览的绝招区域必须与 sim 打出后生成的预警区域一致（两种形状、两种视角、射程内外）
func _test_aim_preview_shapes() -> void:
	for viewer: String in ["player", "opponent"]:
		var cases: Array = [
			# [side, 目标点相对施放者的偏移, 说明]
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
			# 其它预览类型与清除：只要求绘制无报错
			for pv: Dictionary in [
				{"kind": "signature", "point": point, "unit_id": caster.id, "valid": false, "reason_text": "LOW BALLS"},
				{"kind": "swap", "unit_id": str(sim.get_swap_target(viewer)), "valid": true},
				{"kind": "shield", "unit_id": str(sim.active[viewer]), "valid": false},
				{"kind": "terrain", "arg": "water", "point": Vector2(100, 100), "valid": true},
				{}]:
				view.set_aim_preview(pv)
				_tick_view(view, DT)
				await process_frame
			_check(view.get_aim_preview().is_empty() and view.get_aim_shape().is_empty(), tag + ": preview cleared")
			view.free()


func _test_remote_interpolation() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	view.set_viewer_side("opponent")
	view.set_remote_mode(true)
	_tick_view(view, DT)
	var u = sim.get_active_unit("player")
	var start: Vector2 = u.position
	# 快照把单位移动 60：显示位置逐帧指数逼近，不会一帧跳到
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
	# 远距离瞬移（换人出生点）直接跳
	u.position = start + Vector2(0, -300)
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).distance_to(u.position) < 0.01, "remote: large jump snaps")
	# 非远程模式：直接等于 sim 位置
	view.set_remote_mode(false)
	u.position = start
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).is_equal_approx(start), "local: display = sim position")
	# 投射物外推：快照不变时按 velocity 前进，新快照到达后回到快照位置；有上限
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
	(sim.projectiles[0] as Dictionary)["travel_left"] = 10.0
	(sim.projectiles[0] as Dictionary)["position"] = Vector2(200, 200)
	_tick_view(view, 0.0)
	_tick_view(view, 0.2)
	pp = view.get_projectile_display_position("px")
	_check(pp.distance_to(Vector2(210, 200)) < 0.01, "remote: extrapolation limited by travel_left (%s)" % pp)
	# 远程：快照先移除预警，signature_resolved 事件后到 → 仍按区域形状播放结算（像素特效层有条目）
	sim.projectiles.clear()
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
	_check(view.get_pixel_effect_layer().effect_count() == before + 1, "remote: late resolve still plays area effect")
	_check(view.get_shake_strength() > 0.0 and view.get_flash_alpha() > 0.0, "remote: late resolve shakes and flashes")
	await process_frame
	view.free()
