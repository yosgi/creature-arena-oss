extends SceneTree

# 关卡列表（scripts/app/stage_select_screen.gd）接入触摸列表后的手势测试（SubViewport.push_input，触摸 + 引擎模拟鼠标）：
# - 从关卡卡片中部（头像 / 文字区）起滑能滚到最后一关，滑动中不开战
# - 短点"挑战"只发一次 start_stage；点锁定关卡只播放拒绝音效
# - 滑动起点在按钮上、超过阈值后松开不会开战；鼠标点击仍可用
# - v5 首通奖励显示孵蛋印记；每日挑战区（未开放写明条件；开放后 3 张卡，短点发 start_stage(daily 源 id)）
# - 中英文 720 宽布局与字号下限
# 运行：godot --headless --path . -s res://tests/test_touch_screens.gd

const StageSelect := preload("res://scripts/app/stage_select_screen.gd")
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


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"


var logger := CaptureLogger.new()
var _sims: Array = []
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
		await _test_stage_list(locale)
		await _test_daily(locale)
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


func _test_stage_list(locale: String) -> void:
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	var screen = StageSelect.new()
	screen.setup(svc, FormIcons.new())
	vp.add_child(screen)
	await _frames(4)
	var touch = TouchList.of(screen.scroll)
	_check(touch != null and touch.item_count() == screen.cards.size(), "[%s] stage list uses touch_list for every Start button" % locale)
	touch.clock_msec = func() -> int: return now_ms
	var started: Array = []
	var sounds: Array = []
	screen.start_stage.connect(func(sid: String) -> void: started.append(sid))
	screen.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	_check_layout(screen, "[%s] stage list" % locale)
	var c1: Dictionary = screen.cards["stage_01"]
	var mark := int((svc.content.stage("stage_01").get("first_clear_reward", {}) as Dictionary).get("egg_mark", 0))
	if mark > 0:
		_check((c1["reward"] as Label).text == StageSelect._mark_text(false, mark), "[%s] v5 reward shows the egg mark (%s)" % [locale, (c1["reward"] as Label).text])
	# 短点"挑战"
	screen.scroll.scroll_vertical = 0
	await _frames()
	var start1: Button = c1["button"]
	_tap(start1.get_global_rect().get_center(), "touch")
	_check(started == ["stage_01"] and sounds.count("ui_click") == 1, "[%s] one tap on Start emits start_stage once (%s / %s)" % [locale, started, sounds])
	# 从按钮起滑超过阈值：不开战
	await _settle(touch, started, sounds)
	var b: Vector2 = start1.get_global_rect().get_center()
	_drag(b, b - Vector2(0, 200), "touch")
	_check(started.is_empty(), "[%s] drag starting on Start does not start the stage" % locale)
	# 锁定关卡
	await _settle(touch, started, sounds)
	screen.scroll.scroll_vertical = 0
	await _frames()
	var c2: Dictionary = screen.cards["stage_02"]
	var start2: Button = c2["button"]
	if not screen.scroll.get_global_rect().encloses(start2.get_global_rect()):
		screen.scroll.scroll_vertical = int(start2.get_parent().get_parent().position.y)
		await _frames()
	_tap(start2.get_global_rect().get_center(), "touch")
	_check(started.is_empty() and sounds == ["card_reject"], "[%s] locked stage: reject sound only (%s)" % [locale, sounds])
	# 从卡片中部（队伍头像行）起滑到最后一关
	await _settle(touch, started, sounds)
	screen.scroll.scroll_vertical = 0
	await _frames()
	var ids: Array = screen.cards.keys()
	var last_panel: Control = ((screen.cards[ids[ids.size() - 1]] as Dictionary)["button"] as Control).get_parent().get_parent()
	var guard := 0
	while not screen.scroll.get_global_rect().encloses(last_panel.get_global_rect()) and guard < 40:
		var p: Vector2 = screen.scroll.get_global_rect().get_center()
		_drag(p, p - Vector2(0, 450), "touch")
		await process_frame
		guard += 1
	_check(screen.scroll.get_global_rect().encloses(last_panel.get_global_rect()), "[%s] dragging from card middles reaches the last stage (%d drags)" % [locale, guard])
	_check(started.is_empty() and sounds.is_empty(), "[%s] scrolling never starts or rejects (%s / %s)" % [locale, started, sounds])
	# 鼠标点击
	await _settle(touch, started, sounds)
	screen.scroll.scroll_vertical = 0
	await _frames()
	_tap(start1.get_global_rect().get_center(), "mouse")
	_check(started == ["stage_01"], "[%s] mouse click on Start works" % locale)
	screen.queue_free()
	await _frames()


func _win(svc, sid: String) -> void:
	if not svc.accepted_sim_scripts.has(OutcomeSim):
		svc.accepted_sim_scripts.append(OutcomeSim)
	var b: Dictionary = svc.begin_stage(sid)
	var sim := OutcomeSim.new()
	_sims.append(sim)
	svc.bind_battle(str(b["battle_id"]), sim)
	svc.settle(sid, str(b["battle_id"]), sim)


func _test_daily(locale: String) -> void:
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	if not svc.has_method("daily_challenges"):
		return
	var screen = StageSelect.new()
	screen.setup(svc, FormIcons.new())
	vp.add_child(screen)
	await _frames(4)
	_check(screen.daily_box != null and screen.daily_cards.is_empty() and screen.daily_info.text.contains(svc.content.stage_name(str(svc.content.daily_unlock_stage))), "[%s] daily section explains when it opens (%s)" % [locale, screen.daily_info.text])
	_check(screen.marks_label.visible and screen.marks_label.text == Loc.t("progress.egg.marks", {"marks": 0}), "[%s] egg marks shown (%s)" % [locale, screen.marks_label.text])
	screen.queue_free()
	await _frames()
	for sid in ["stage_01", "stage_02", "stage_03"]:
		_win(svc, sid)
	_check(svc.daily_unlocked(), "[%s] daily unlocked after stage_03" % locale)
	screen = StageSelect.new()
	screen.setup(svc, FormIcons.new())
	vp.add_child(screen)
	await _frames(4)
	var expected: Array = svc.daily_challenges()
	_check(screen.daily_cards.size() == expected.size() and expected.size() == 3, "[%s] 3 daily cards (%d)" % [locale, screen.daily_cards.size()])
	_check(screen.marks_label.text == Loc.t("progress.egg.marks", {"marks": svc.egg_marks()}), "[%s] marks label follows progress (%s)" % [locale, screen.marks_label.text])
	_check_layout(screen, "[%s] stage list with daily challenges" % locale)
	var touch = TouchList.of(screen.scroll)
	touch.clock_msec = func() -> int: return now_ms
	var started: Array = []
	var sounds: Array = []
	screen.start_stage.connect(func(sid: String) -> void: started.append(sid))
	screen.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	await _settle(touch, started, sounds)
	screen.scroll.scroll_vertical = 0
	await _frames()
	var first: Dictionary = screen.daily_cards[0]
	var btn: Button = first["button"]
	if not screen.scroll.get_global_rect().encloses(btn.get_global_rect()):
		screen.scroll.scroll_vertical = int((first["panel"] as Control).position.y)
		await _frames()
	_tap(btn.get_global_rect().get_center(), "touch")
	_check(started == [str((expected[0] as Dictionary)["id"])], "[%s] tapping a daily card starts that challenge once (%s)" % [locale, started])
	# 从每日卡片中部起滑：只滚动
	await _settle(touch, started, sounds)
	screen.scroll.scroll_vertical = 0
	await _frames()
	var p: Vector2 = (first["panel"] as Control).get_global_rect().get_center()
	var y0: int = screen.scroll.scroll_vertical
	_drag(p, p - Vector2(0, 300), "touch")
	await _frames()
	_check(screen.scroll.scroll_vertical > y0 and started.is_empty(), "[%s] drag from a daily card scrolls without starting" % locale)
	screen.queue_free()
	await _frames()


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
