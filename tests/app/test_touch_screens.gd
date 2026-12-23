extends SceneTree

# Touch on the solo hub and in the room lobby: swiping never presses a button, the difficulty and
# challenge controls stay visible, and layout and text size hold at a width of 720 in both
# languages.

const SoloHub := preload("res://scripts/app/solo_hub_screen.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const VIEW := Vector2(720, 1280)
const MIN_FONT := 20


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


# Progress service on memory storage.
func _service():
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	svc._commit(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = Array(svc.content.starter_families)
		doc["team"] = Array(svc.content.starter_families)
		doc["online_team"] = Array(svc.content.starter_families)
		return {})
	return svc


func _test_hub_list(locale: String) -> void:
	var svc = _service()
	# With a run in progress and the odds expanded, the main action is on screen and the other
	# entries are touchable
	svc.begin_pve("easy")
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	var ready: Array = []
	var sounds: Array = []
	hub.battle_ready.connect(func(b: Dictionary) -> void: ready.append(b))
	hub.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	vp.add_child(hub)
	await _frames(3)
	hub.toggle_odds()
	await _frames(3)
	sounds.clear()
	var touch = TouchList.of(hub.scroll)
	_check(touch != null and touch.item_count() == 3, "[%s] hub team, eggs and dex entries use touch_list (%d)" % [locale, touch.item_count() if touch != null else -1])
	touch.clock_msec = func() -> int: return now_ms
	_check_layout(hub, "[%s] hub" % locale)
	for b in [hub.diff_selector, hub.challenge_button]:
		_check(not hub.scroll.is_ancestor_of(b) and b.get_global_rect().end.y <= VIEW.y and b.get_global_rect().position.y >= 0.0, "[%s] challenge control outside scroll, on screen" % locale)
	# A swipe from the middle of an entry does not press it
	hub.scroll.scroll_vertical = 0
	await _frames()
	var team_btn: Button = hub.entries["Team"]["button"]
	var p: Vector2 = team_btn.get_global_rect().get_center()
	_drag(p, p - Vector2(0, 200), "touch")
	await _frames()
	_check(hub.page == null and not sounds.has("ui_click"), "[%s] swipe from an entry does not activate it" % locale)
	# A tap still opens the team page
	await _settle(touch, ready, sounds)
	_tap(team_btn.get_global_rect().get_center(), "touch")
	await _frames()
	_check(hub.page != null and hub.page.name == "TeamPicker", "[%s] tap on Team opens team picker" % locale)
	hub._close_page()
	await _frames()
	# The unfinished run is easy, so a tap on the challenge continues to its preview
	await _settle(touch, ready, sounds)
	_tap(hub.challenge_button.get_global_rect().get_center(), "touch")
	await _frames()
	_check(hub.page != null and hub.page.name == "PvePreview" and bool(hub.page.begin.get("resumed", false)), "[%s] tapping Challenge opens the unfinished run" % locale)
	hub.queue_free()
	await _frames()


func _ensure_visible(scroll: ScrollContainer, item: Control) -> void:
	var sr := scroll.get_global_rect()
	var ir := item.get_global_rect()
	if not sr.encloses(ir):
		scroll.scroll_vertical = maxi(0, int(scroll.scroll_vertical + ir.position.y - sr.position.y - 4.0))


# When the room lobby exceeds the screen, a swipe from the settings button only scrolls; leaving is
# inside that dialog.
func _test_room_lobby() -> void:
	var screen = RoomScreen.new()
	screen.setup(null, null)
	vp.add_child(screen)
	await _frames()
	screen._show_only(screen.lobby_box)
	for b in [screen.ready_button, screen.rematch_button, screen.options_button]:
		(b as Control).visible = true
	var filler := Control.new()
	filler.custom_minimum_size = Vector2(10, 2400)
	screen.lobby_box.add_child(filler)
	screen.lobby_scroll.custom_minimum_size = Vector2(0, 600)
	await _frames(3)
	var lobby_top: float = screen.lobby_scroll.get_global_rect().position.y
	screen.lobby_scroll.scroll_vertical = int(screen.options_button.get_global_rect().position.y - lobby_top - 200.0)
	await _frames(2)
	var touch = screen.lobby_touch
	_check(touch != null and touch.item_count() >= 5, "visible lobby buttons registered with touch_list (%s)" % [touch.item_count() if touch != null else -1])
	touch.clock_msec = func() -> int: return now_ms
	var leaves: Array = []
	screen.leave_button.pressed.disconnect(screen._on_leave_pressed)
	screen.leave_button.pressed.connect(func() -> void: leaves.append(1))
	var c: Vector2 = screen.options_button.get_global_rect().get_center()
	var before: int = screen.lobby_scroll.scroll_vertical
	_drag(c, c - Vector2(0, 220), "touch")
	await _frames()
	_check(leaves.is_empty() and screen.lobby_scroll.scroll_vertical > before and not screen.options_overlay.visible, "swipe on Room options scrolls without opening it")
	touch._stop_fling(false)
	touch.reset_dedupe()
	now_ms += 5000
	screen.lobby_scroll.scroll_vertical = before
	await _frames()
	c = screen.options_button.get_global_rect().get_center()
	_tap(c, "touch")
	await _frames()
	_check(screen.options_overlay.visible, "tap opens room options")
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
