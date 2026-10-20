extends SceneTree

# 单人中心（scripts/app/solo_hub_screen.gd）接入触摸列表后的手势测试（SubViewport.push_input，触摸 + 引擎模拟鼠标）：
# - 次要入口（孵蛋 / 编队 / 图鉴 / 立即练习 / 导出 / 导入）在 touch_list 滚动区；从条目中部起滑只滚动，不触发任何入口
# - 短点"立即练习"只发一次 start_practice；鼠标点击仍可用
# - 三档难度按钮不在滚动区（一屏可见），短点进入对手预览
# - 中英文 720 宽布局与字号下限；房间大厅（room_screen）从"离开"按钮起滑只滚动
# 运行：godot --headless --path . -s res://tests/test_touch_screens.gd

const SoloHub := preload("res://scripts/app/solo_hub_screen.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const VIEW := Vector2(720, 1280)
const MIN_FONT := 20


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


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var vp: SubViewport
var now_ms := 100000


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	_run.call_deferred()


func _run() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(VIEW)
	vp.gui_disable_input = false
	root.add_child(vp)
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_hub_list(locale)
	Loc.set_locale("en")
	await _test_room_lobby()
	vp.queue_free()
	await process_frame
	_check(logger.lines.is_empty(), "no engine errors/warnings (incl. missing Loc keys): %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_touch_screens: %d checks" % checks)
		quit(0)
	else:
		printerr("test_touch_screens: %d/%d failed" % [failures.size(), checks])
		quit(1)


# 进度服务（v6：begin_pve / settle_pve …）
func _service():
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	_inject_pve(svc)
	return svc


# 内容方 data/pve_encounters.json 尚未就绪时的测试兜底（契约 v6 第 2 节格式）；文件存在时用真实数据
const PVE_DATA_PATH := "res://data/pve_encounters.json"


static func _fallback_pve() -> Dictionary:
	var mk := func(id: String, d: String, npc: String, team: Array, terrain: String, stage: int, hp: float) -> Dictionary:
		return {"id": id, "difficulty": d, "npc_name_key": npc, "team": team, "tactics_profile": "default", "tactics_enabled": true, "terrain": terrain,
			"seat_bonus": {"start_stage": stage, "stat_mult": {"hp": hp, "attack": 1.0, "defense": 1.0}}, "weight_solo": 1, "weight_coop": 0}
	return {"schema_version": 1, "content_version": "test", "difficulties": {"easy": {"quality": 0, "power": 1}, "normal": {"quality": 1, "power": 3}, "hard": {"quality": 2, "power": 5}},
		"templates": [
			mk.call("t_forest", "easy", "progress.npc.bug_catcher", ["caterpie", "weedle", "pidgey"], "grass", 1, 1.0),
			mk.call("t_lane", "easy", "progress.npc.youngster", ["rattata", "spearow", "ekans"], "", 1, 1.0),
			mk.call("t_plant", "normal", "progress.npc.engineer", ["pikachu", "geodude", "zubat"], "", 1, 1.1),
			mk.call("t_harbor", "normal", "progress.npc.sailor", ["psyduck", "mankey", "growlithe"], "water", 1, 1.0),
			mk.call("t_tower", "hard", "progress.npc.psychic", ["onix", "abra", "gastly"], "water", 2, 1.2),
			mk.call("t_dojo", "hard", "progress.npc.black_belt", ["machop", "ponyta", "magnemite"], "grass", 2, 1.1),
		]}


static func _inject_pve(svc) -> void:
	if "pve_data" in svc and not FileAccess.file_exists(PVE_DATA_PATH):
		svc.pve_data = _fallback_pve()


func _test_hub_list(locale: String) -> void:
	var svc = _service()
	# 有进行中的一场 + 展开概率：次要入口的滚动区放不下全部条目，需要滚动
	svc.begin_pve("easy")
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	var practice: Array = []
	var ready: Array = []
	var sounds: Array = []
	hub.start_practice.connect(func(team: Array) -> void: practice.append(team))
	hub.battle_ready.connect(func(b: Dictionary) -> void: ready.append(b))
	hub.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	vp.add_child(hub)
	await _frames(3)
	hub.toggle_odds()
	await _frames(3)
	sounds.clear()
	var touch = TouchList.of(hub.scroll)
	_check(touch != null and touch.item_count() == 6, "[%s] hub secondary entries use touch_list (%d)" % [locale, touch.item_count() if touch != null else -1])
	touch.clock_msec = func() -> int: return now_ms
	_check_layout(hub, "[%s] hub" % locale)
	var list_h: float = (hub.scroll.get_child(0) as Control).size.y
	_check(list_h > hub.scroll.size.y + 40.0, "[%s] secondary list taller than its scroll area (%d > %d)" % [locale, int(list_h), int(hub.scroll.size.y)])
	for d in ["easy", "normal", "hard"]:
		var b: Button = hub.diff_buttons[d]["button"]
		_check(not hub.scroll.is_ancestor_of(b) and b.get_global_rect().end.y <= VIEW.y and b.get_global_rect().position.y >= 0.0, "[%s] %s button outside the scroll, on screen" % [locale, d])
	# 从条目中部起滑：只滚动，不触发入口
	hub.scroll.scroll_vertical = 0
	await _frames()
	var eggs_btn: Button = hub.entries["Eggs"]["button"]
	var p: Vector2 = eggs_btn.get_global_rect().get_center()
	_drag(p, p - Vector2(0, 200), "touch")
	await _frames()
	_check(hub.scroll.scroll_vertical > 0 and hub.page == null and practice.is_empty() and not sounds.has("ui_click"), "[%s] swipe from the middle of an entry scrolls only (scroll %d, page %s)" % [locale, hub.scroll.scroll_vertical, hub.page])
	# 从"立即练习"上起滑超过阈值：不触发
	await _settle(touch, practice, sounds)
	var prac: Button = hub.entries["Practice"]["button"]
	_ensure_visible(hub.scroll, prac)
	await _frames()
	var c: Vector2 = prac.get_global_rect().get_center()
	_drag(c, c + Vector2(0, 160), "touch")
	await _frames()
	_check(practice.is_empty(), "[%s] drag starting on Practice does not start practice" % locale)
	# 短点"立即练习"：只发一次
	await _settle(touch, practice, sounds)
	_ensure_visible(hub.scroll, prac)
	await _frames()
	_tap(prac.get_global_rect().get_center(), "touch")
	await _frames()
	_check(practice.size() == 1 and sounds.count("ui_click") == 1, "[%s] one tap on Practice emits once (%d / %s)" % [locale, practice.size(), sounds])
	# 鼠标点击仍可用：孵蛋入口打开孵蛋页
	await _settle(touch, practice, sounds)
	hub.scroll.scroll_vertical = 0
	await _frames()
	_tap(eggs_btn.get_global_rect().get_center(), "mouse")
	await _frames()
	_check(hub.page != null and hub.page.name == "Eggs", "[%s] mouse click on Eggs opens the egg page" % locale)
	hub._close_page()
	await _frames()
	# 难度按钮：轻点进入预览（继续上一场）
	await _settle(touch, practice, sounds)
	var easy: Button = hub.diff_buttons["easy"]["button"]
	_tap(easy.get_global_rect().get_center(), "touch")
	await _frames()
	_check(hub.page != null and hub.page.name == "PvePreview" and bool(hub.page.begin.get("resumed", false)), "[%s] tapping Easy opens the preview of the unfinished run" % locale)
	hub.queue_free()
	await _frames()


func _ensure_visible(scroll: ScrollContainer, item: Control) -> void:
	var sr := scroll.get_global_rect()
	var ir := item.get_global_rect()
	if not sr.encloses(ir):
		scroll.scroll_vertical = maxi(0, int(scroll.scroll_vertical + ir.position.y - sr.position.y - 4.0))


# 房间大厅：超出一屏时，从"离开"按钮上起滑只滚动列表、不触发离开；轻点触发一次
func _test_room_lobby() -> void:
	var screen = RoomScreen.new()
	screen.setup(null, null)
	vp.add_child(screen)
	await _frames()
	screen._show_only(screen.lobby_box)
	for b in [screen.ready_button, screen.rematch_button, screen.leave_button]:
		(b as Control).visible = true
	var filler := Control.new()
	filler.custom_minimum_size = Vector2(10, 2400)
	screen.lobby_box.add_child(filler)
	screen.lobby_scroll.custom_minimum_size = Vector2(0, 600)
	await _frames(3)
	var lobby_top: float = screen.lobby_scroll.get_global_rect().position.y
	screen.lobby_scroll.scroll_vertical = int(screen.leave_button.get_global_rect().position.y - lobby_top - 200.0)
	await _frames(2)
	var touch = screen.lobby_touch
	_check(touch != null and touch.item_count() >= 7, "lobby buttons registered with touch_list (%s)" % [touch.item_count() if touch != null else -1])
	touch.clock_msec = func() -> int: return now_ms
	var leaves: Array = []
	screen.leave_button.pressed.disconnect(screen._on_leave_pressed)
	screen.leave_button.pressed.connect(func() -> void: leaves.append(1))
	var c: Vector2 = screen.leave_button.get_global_rect().get_center()
	var before: int = screen.lobby_scroll.scroll_vertical
	_drag(c, c - Vector2(0, 220), "touch")
	await _frames()
	_check(leaves.is_empty() and screen.lobby_scroll.scroll_vertical > before, "swipe starting on Leave scrolls the lobby and does not leave (scroll %d -> %d, presses %d)" % [before, screen.lobby_scroll.scroll_vertical, leaves.size()])
	touch._stop_fling(false)
	touch.reset_dedupe()
	now_ms += 5000
	screen.lobby_scroll.scroll_vertical = before
	await _frames()
	c = screen.leave_button.get_global_rect().get_center()
	_tap(c, "touch")
	await _frames()
	_check(leaves.size() == 1, "tap on Leave fires exactly once (%d)" % leaves.size())
	screen.queue_free()
	await _frames()


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


func _settle(touch, started: Array, sounds: Array) -> void:
	for i in 200:
		if not touch.step_inertia(0.05):
			break
	now_ms += 5000
	touch.reset_dedupe()
	started.clear()
	sounds.clear()
	await process_frame


func _mouse(pos: Vector2, pressed: bool, device: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = device
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)


func _press(pos: Vector2, pressed: bool, mode: String) -> void:
	if mode == "touch":
		_mouse(pos, pressed, InputEvent.DEVICE_ID_EMULATION)
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.pressed = pressed
		ev.position = pos
		vp.push_input(ev, true)
	else:
		_mouse(pos, pressed, 0)


func _move(pos: Vector2, rel: Vector2, mode: String) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = InputEvent.DEVICE_ID_EMULATION if mode == "touch" else 0
	mm.position = pos
	mm.global_position = pos
	mm.relative = rel
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(mm, true)
	if mode == "touch":
		var ev := InputEventScreenDrag.new()
		ev.index = 0
		ev.position = pos
		ev.relative = rel
		vp.push_input(ev, true)


func _tap(pos: Vector2, mode: String) -> void:
	_press(pos, true, mode)
	now_ms += 60
	_press(pos, false, mode)


func _drag(from: Vector2, to: Vector2, mode: String) -> void:
	_press(from, true, mode)
	var prev := from
	for i in range(1, 9):
		now_ms += 150
		var p := from.lerp(to, float(i) / 8.0)
		_move(p, p - prev, mode)
		prev = p
	now_ms += 150
	_press(to, false, mode)


func _check_layout(node: Node, where: String) -> void:
	var bad_font: Array = []
	var overflow: Array = []
	_walk(node, bad_font, overflow)
	_check(bad_font.is_empty(), "%s: all text >= %d logical px (%s)" % [where, MIN_FONT, bad_font.slice(0, 5)])
	_check(overflow.is_empty(), "%s: nothing overflows the 720 px width (%s)" % [where, overflow.slice(0, 5)])


func _walk(node: Node, bad_font: Array, overflow: Array) -> void:
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Control:
		var c: Control = node
		var has_text := (c is Label and (c as Label).text != "") or (c is Button and (c as Button).text != "")
		if has_text and c.get_theme_font_size("font_size") < MIN_FONT:
			bad_font.append("%s=%d" % [c.name, c.get_theme_font_size("font_size")])
		var r := c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > VIEW.x + 1.0:
			overflow.append("%s x[%d,%d]" % [c.get_path(), int(r.position.x), int(r.end.x)])
	for child in node.get_children():
		_walk(child, bad_font, overflow)
