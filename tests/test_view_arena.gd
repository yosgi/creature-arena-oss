extends SceneTree

# 战场画面冒烟测试：godot --headless --path . -s res://tests/test_view_arena.gd
# 用 mock sim 驱动 ArenaView 跑 16 秒（第 11 秒重开一次）（覆盖移动、攻击、投射物、伤害、倒地、换人、地形切换），
# 断言坐标换算、事件反馈与无 error/warning；并验证占位角色 + 纯色地形组合与重复 setup。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/view_mock_sim.gd")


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


func _initialize() -> void:
	OS.add_logger(logger)
	_test_layout()
	_run_battle(false, true)
	_run_battle(true, false)
	OS.remove_logger(logger)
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


func _test_layout() -> void:
	var view := ArenaView.new()
	root.add_child(view)
	view.setup(MockSim.new(), SpriteLibrary.new())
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
	view.queue_free()


func _run_battle(placeholders: bool, use_atlas: bool) -> void:
	var tag := "placeholders=%s atlas=%s" % [placeholders, use_atlas]
	var lib := SpriteLibrary.new()
	lib.force_placeholders = placeholders
	var sim := MockSim.new()
	var view := ArenaView.new()
	root.add_child(view)
	view.get_terrain_renderer().use_atlas = use_atlas
	view.setup(sim, lib)
	view.set_field_rect(Rect2(0, 166, 720, 868))
	var seen: Dictionary = {}
	var saw_texts := false
	var saw_effects := false
	var saw_water := false
	var saw_faint_view := false
	var dt := 1.0 / 30.0
	for frame in 480:
		sim.advance(dt)
		for ev in sim.drain_events():
			seen[str(ev["type"])] = true
			view.handle_event(ev)
		view._process(dt)
		view.get_terrain_renderer()._process(dt)
		view.get_effect_layer()._process(dt)
		if view.floating_text_count() > 0:
			saw_texts = true
		if view.get_effect_layer().effect_count() > 0:
			saw_effects = true
		if view.get_terrain_renderer().get_terrain() == "water":
			saw_water = true
		for uid in sim.units:
			var v = view.get_unit_view(uid)
			if v != null and v.faint_time >= 0.0 and v.visible:
				saw_faint_view = true
		if frame == 330:
			# 中途重开：setup 必须能重置所有状态
			sim = MockSim.new()
			view.setup(sim, lib)
	for t: String in ["damage", "projectile_launched", "terrain_changed", "unit_swapped", "attack_started"]:
		_check(seen.has(t), "%s: mock emitted %s" % [tag, t])
	_check(saw_texts, "%s: floating texts spawned" % tag)
	_check(saw_effects, "%s: effects spawned" % tag)
	_check(saw_water, "%s: terrain switched to water" % tag)
	_check(saw_faint_view, "%s: fainted unit drawn while fading" % tag)
	if not use_atlas:
		_check(not view.get_terrain_renderer().is_using_atlas(), "%s: fallback terrain used" % tag)
	_check(view.get_terrain_renderer().get_terrain_texture("grass") != null, "%s: grass texture baked" % tag)
	# 在场单位都有画面状态，且朝向索引合法
	for uid in sim.units:
		var u = sim.units[uid]
		if u.is_on_field():
			var v = view.get_unit_view(uid)
			_check(v != null, "%s: view for %s" % [tag, uid])
			if v != null:
				_check(v.dir >= 0 and v.dir < 8, "%s: dir range" % tag)
				_check(v.current_texture() != null, "%s: %s has frame texture" % [tag, uid])
				_check(v.sprites.is_placeholder == placeholders or not FileAccess.file_exists("res://assets/pokemon/pikachu/AnimData.xml"), "%s: placeholder mode" % tag)
	view.queue_free()
