extends SceneTree

# Touch list gestures (scripts/ui_kit/touch_list.gd) through the real GUI routing. A swipe from an
# entry or a gap scrolls without selecting; a tap selects once despite emulated or late mouse
# events; a press only catches a gliding list; sideways and returned drags are not taps; mouse,
# wheel and keyboard still work; disabled entries emit item_rejected.

const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const VIEW := Vector2(720, 1280)
const ROWS := 100
const ROW_H := 120.0
const GAP := 24.0


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var vp: SubViewport
var scroll: ScrollContainer
var touch: Node
var buttons: Array[Button] = []
var presses: Dictionary = {}  # index -> number of presses
var rejected: Array = []
var now_ms := 100000


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run.call_deferred()


func _run() -> void:
	await _build()
	await _test_basics()
	await _test_scroll_from_center_and_gap()
	await _test_tap_once()
	await _test_scroll_cancels_tap()
	await _test_horizontal()
	await _test_fling()
	await _test_mouse_and_wheel()
	await _test_keyboard()
	await _test_disabled_and_dedupe()
	await _test_toggle_item()
	await _test_slop_scaling()
	vp.queue_free()
	await process_frame
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_touch_list: %d checks" % checks)
		quit(0)
	else:
		printerr("test_touch_list: %d/%d failed" % [failures.size(), checks])
		quit(1)


# A grid of 100 buttons in two columns with gaps between the rows.
func _build() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(VIEW)
	vp.gui_disable_input = false
	root.add_child(vp)
	var host := Control.new()
	host.size = VIEW
	vp.add_child(host)
	scroll = ScrollContainer.new()
	scroll.position = Vector2(0, 100)
	scroll.size = Vector2(720, 1000)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	host.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", int(GAP))
	scroll.add_child(grid)
	touch = TouchList.attach(scroll)
	touch.clock_msec = func() -> int: return now_ms
	for i in ROWS:
		var b := UiStyle.make_button("%d" % i, UiStyle.DIM, 24, ROW_H)
		b.name = "Item%d" % i
		b.custom_minimum_size = Vector2(320, ROW_H)
		b.pressed.connect(func() -> void: presses[i] = int(presses.get(i, 0)) + 1)
		grid.add_child(b)
		buttons.append(b)
		touch.add_item(b)
	touch.item_rejected.connect(func(item: Control) -> void: rejected.append(item))
	await _frames(3)


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


func _settle() -> void:
	now_ms += 5000
	touch.reset_dedupe()
	presses.clear()
	rejected.clear()
	await process_frame


func _total_presses() -> int:
	var n := 0
	for k in presses:
		n += int(presses[k])
	return n


func _center(b: Control) -> Vector2:
	return b.get_global_rect().get_center()


# --- Input helpers

func _touch(pos: Vector2, pressed: bool, emulate_mouse: bool = true) -> void:
	# With emulate_mouse_from_touch the engine sends the emulated mouse event (device -1) before the
	# touch
	if emulate_mouse:
		_mouse(pos, pressed, InputEvent.DEVICE_ID_EMULATION)
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = pressed
	ev.position = pos
	vp.push_input(ev, true)


func _touch_move(pos: Vector2, rel: Vector2, emulate_mouse: bool = true) -> void:
	if emulate_mouse:
		_mouse_move(pos, rel, InputEvent.DEVICE_ID_EMULATION)
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = pos
	ev.relative = rel
	vp.push_input(ev, true)


func _mouse(pos: Vector2, pressed: bool, device: int = 0, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = device
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.factor = 1.0
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	vp.push_input(ev, true)


func _mouse_move(pos: Vector2, rel: Vector2, device: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = device
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(ev, true)


# Drag: press, move in steps of step_ms, release. mode is "touch" or "mouse".
func _drag(from: Vector2, to: Vector2, mode: String, steps: int = 8, step_ms: int = 40) -> void:
	if mode == "touch":
		_touch(from, true)
	else:
		_mouse(from, true)
	var prev := from
	for i in range(1, steps + 1):
		now_ms += step_ms
		var p := from.lerp(to, float(i) / float(steps))
		if mode == "touch":
			_touch_move(p, p - prev)
		else:
			_mouse_move(p, p - prev)
		prev = p
	now_ms += step_ms
	if mode == "touch":
		_touch(to, false)
	else:
		_mouse(to, false)


func _tap(pos: Vector2, mode: String = "touch") -> void:
	if mode == "touch":
		_touch(pos, true)
		now_ms += 60
		_touch(pos, false)
	else:
		_mouse(pos, true)
		now_ms += 60
		_mouse(pos, false)


# --- Cases

func _test_basics() -> void:
	_check(TouchList.attach(scroll) == touch and TouchList.of(scroll) == touch, "attach is idempotent")
	_check(touch.item_count() == ROWS, "100 items registered")
	_check(buttons[0].mouse_filter == Control.MOUSE_FILTER_IGNORE, "items ignore pointer (list owns the gesture)")
	var slop: float = touch.tap_slop()
	_check(slop >= TouchList.SLOP_MIN_CANVAS and slop <= TouchList.SLOP_MAX_CANVAS, "tap slop within bounds (%.1f)" % slop)
	_check(is_equal_approx(slop, 20.0), "headless 360x640 window over 720x1280 canvas -> 10 css px = 20 canvas px (%.1f)" % slop)
	_check(scroll.scroll_deadzone == int(ceil(slop)), "ScrollContainer.scroll_deadzone matches the slop (%d)" % scroll.scroll_deadzone)
	_check(scroll.get_v_scroll_bar().max_value > 5000.0, "content taller than viewport")


func _test_scroll_from_center_and_gap() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	# Swipe from the middle of an entry, 700 pixels at a time, to the bottom
	var guard := 0
	while scroll.scroll_vertical < int(touch._scroll_limit(1)) and guard < 40:
		var start := _center(_visible_button_near(Vector2(180, 900)))
		_drag(start, start - Vector2(0, 700), "touch", 10, 200)
		await process_frame
		guard += 1
	_check(scroll.scroll_vertical >= int(touch._scroll_limit(1)) - 1, "dragging from item centers reaches the end (%d / %d)" % [scroll.scroll_vertical, int(touch._scroll_limit(1))])
	_check(_visible(buttons[ROWS - 1]), "item #100 is visible after scrolling")
	_check(_total_presses() == 0, "no item fired while scrolling from centers (%s)" % [presses])
	# Swipe from the gap between the columns back to the top
	await _settle()
	guard = 0
	while scroll.scroll_vertical > 0 and guard < 40:
		var gap_pt := Vector2(340, 300)
		if guard == 0:
			_check(_button_at(gap_pt) == null, "gap point is not on an item")
		_drag(gap_pt, gap_pt + Vector2(0, 700), "touch", 10, 200)
		await process_frame
		guard += 1
	_check(scroll.scroll_vertical == 0, "dragging from gaps scrolls back to top (%d)" % scroll.scroll_vertical)
	_check(_total_presses() == 0, "no item fired while scrolling from gaps")
	_check(not touch.is_flinging(), "slow drags do not start inertia")


func _test_tap_once() -> void:
	await _settle()
	var b := buttons[4]
	_tap(_center(b))
	await process_frame
	_check(int(presses.get(4, 0)) == 1 and _total_presses() == 1, "short touch tap fires exactly once (touch + emulated mouse) %s" % [presses])
	# A wobble below the threshold is still a tap
	await _settle()
	var c := _center(b)
	var jitter: float = touch.tap_slop() * 0.5
	_touch(c, true)
	now_ms += 30
	_touch_move(c + Vector2(jitter, -jitter * 0.5), Vector2(jitter, -jitter * 0.5))
	now_ms += 30
	_touch(c + Vector2(jitter, -jitter * 0.5), false)
	await process_frame
	_check(int(presses.get(4, 0)) == 1, "tap with jitter below slop still fires once")
	# Touch without an emulated mouse, as in some browsers, also taps
	await _settle()
	_touch(c, true, false)
	now_ms += 50
	_touch(c, false, false)
	_check(int(presses.get(4, 0)) == 1, "touch without mouse emulation fires once")
	# The compatibility mouse event a browser sends after the touch (device 0) triggers nothing
	_mouse(c, true)
	_mouse(c, false)
	_check(int(presses.get(4, 0)) == 1, "browser compatibility mouse click after a touch is deduped")
	_check(buttons[4].self_modulate == Color.WHITE, "pressed tint restored after tap")


func _test_scroll_cancels_tap() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var b := buttons[6]
	var c := _center(b)
	var slop: float = touch.tap_slop()
	# Past the vertical threshold it is a scroll, even when dragged back before the release
	_touch(c, true)
	now_ms += 40
	_touch_move(c + Vector2(0, -slop * 3.0), Vector2(0, -slop * 3.0))
	_check(touch.phase == TouchList.Phase.SCROLLING, "vertical move beyond slop becomes scrolling")
	now_ms += 40
	_touch_move(c, Vector2(0, slop * 3.0))
	now_ms += 300
	_touch(c, false)
	await process_frame
	_check(_total_presses() == 0, "drag beyond slop then back does not fire")
	# Releasing over another entry while scrolling triggers nothing
	await _settle()
	_drag(_center(buttons[8]), _center(buttons[8]) + Vector2(0, -260), "touch", 6, 150)
	await process_frame
	_check(_total_presses() == 0, "release over another item after scrolling does not fire")


func _test_horizontal() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var left := buttons[10]
	var right := buttons[11]
	var before := scroll.scroll_vertical
	_drag(_center(left), _center(right), "touch", 6, 40)
	await process_frame
	_check(_total_presses() == 0, "horizontal swipe from one card to the next fires neither")
	_check(scroll.scroll_vertical == before, "horizontal swipe does not scroll a vertical list")
	await _settle()
	_drag(_center(left), _center(right), "mouse", 6, 40)
	await process_frame
	_check(_total_presses() == 0, "horizontal mouse drag fires neither card")


func _test_fling() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var start := _center(buttons[12])
	# A fast swipe (400 pixels in 80 ms) glides on
	_drag(start, start - Vector2(0, 400), "touch", 8, 10)
	_check(touch.is_flinging(), "fast swipe starts inertia")
	var after_release := scroll.scroll_vertical
	touch.step_inertia(0.05)
	_check(scroll.scroll_vertical > after_release, "inertia keeps scrolling (%d -> %d)" % [after_release, scroll.scroll_vertical])
	# A press during the glide only catches the list
	var under := _visible_button_near(Vector2(180, 600))
	var idx := buttons.find(under)
	now_ms += 200
	_tap(_center(under))
	await process_frame
	_check(not touch.is_flinging(), "touch during inertia stops the list")
	_check(_total_presses() == 0, "touch that catches inertia does not fire item %d" % idx)
	# Swipe again and let the glide end by itself: no entry triggers
	await _settle()
	start = _center(_visible_button_near(Vector2(180, 900)))
	_drag(start, start - Vector2(0, 300), "touch", 6, 10)
	_check(touch.is_flinging(), "second fling running")
	var ended := [false]
	var on_end := func() -> void: ended[0] = true
	touch.scroll_ended.connect(on_end)
	var steps := 0
	while touch.step_inertia(1.0 / 60.0) and steps < 2000:
		steps += 1
	touch.scroll_ended.disconnect(on_end)
	_check(not touch.is_flinging() and bool(ended[0]), "inertia ends by itself and emits scroll_ended (%d steps)" % steps)
	await _frames(2)
	_check(_total_presses() == 0, "inertia ending does not fire the item under the finger's last position")
	# After the glide a tap works
	await _settle()
	var b := _visible_button_near(Vector2(540, 600))
	_tap(_center(b))
	_check(int(presses.get(buttons.find(b), 0)) == 1, "tap after inertia stopped works")
	# Real frames (_process) also advance the glide
	await _settle()
	start = _center(_visible_button_near(Vector2(180, 900)))
	_drag(start, start - Vector2(0, 300), "touch", 6, 10)
	var y0 := scroll.scroll_vertical
	await _frames(3)
	_check(scroll.scroll_vertical != y0 or not touch.is_flinging(), "inertia advances on process frames")
	touch._stop_fling(false)


func _test_mouse_and_wheel() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var b := buttons[2]
	_tap(_center(b), "mouse")
	_check(int(presses.get(2, 0)) == 1 and _total_presses() == 1, "mouse click fires once")
	await _settle()
	# A mouse drag scrolls too, for desktops and browsers that send only mouse events
	_drag(_center(buttons[6]), _center(buttons[6]) - Vector2(0, 400), "mouse", 8, 200)
	await process_frame
	_check(scroll.scroll_vertical > 300 and _total_presses() == 0, "mouse drag scrolls without firing (%d)" % scroll.scroll_vertical)
	# The ScrollContainer still handles the wheel
	await _settle()
	var y0 := scroll.scroll_vertical
	var p := _center(_visible_button_near(Vector2(180, 600)))
	for i in 3:
		_mouse(p, true, 0, MOUSE_BUTTON_WHEEL_DOWN)
		_mouse(p, false, 0, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(10)
	_check(scroll.scroll_vertical > y0, "mouse wheel over an item scrolls (%d -> %d)" % [y0, scroll.scroll_vertical])
	_check(_total_presses() == 0, "wheel does not fire items")


func _test_keyboard() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var b := buttons[90]
	TouchList.enable_keyboard_focus(b)
	b.grab_focus()
	await _frames(3)
	_check(b.has_focus(), "item can take keyboard focus")
	_check(_visible(b), "follow_focus scrolls the focused item into view")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.physical_keycode = KEY_ENTER
	ev.pressed = true
	vp.push_input(ev, true)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	vp.push_input(up, true)
	await process_frame
	_check(int(presses.get(90, 0)) == 1, "Enter on focused item fires once (%s)" % [presses])
	b.release_focus()


func _test_disabled_and_dedupe() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var b := buttons[3]
	b.disabled = true
	_tap(_center(b))
	_check(_total_presses() == 0 and rejected.size() == 1 and rejected[0] == b, "disabled item: no press, item_rejected once")
	b.disabled = false
	# A second finger is ignored while the first is down
	await _settle()
	var c0 := _center(buttons[0])
	var c1 := _center(buttons[1])
	_touch(c0, true)
	var second := InputEventScreenTouch.new()
	second.index = 1
	second.pressed = true
	second.position = c1
	vp.push_input(second, true)
	var second_up := second.duplicate() as InputEventScreenTouch
	second_up.pressed = false
	vp.push_input(second_up, true)
	now_ms += 50
	_touch(c0, false)
	_check(int(presses.get(0, 0)) == 1 and int(presses.get(1, 0)) == 0, "second finger ignored, first tap fires once (%s)" % [presses])
	# A touch cancelled by the system triggers nothing
	await _settle()
	_touch(c0, true, false)
	var cancel := InputEventScreenTouch.new()
	cancel.index = 0
	cancel.pressed = false
	cancel.canceled = true
	cancel.position = c0
	vp.push_input(cancel, true)
	_check(_total_presses() == 0 and touch.phase == TouchList.Phase.IDLE, "canceled touch does not fire")
	# Hiding the list resets the gesture
	await _settle()
	_touch(c0, true, false)
	scroll.visible = false
	scroll.visible = true
	_touch(c0, false, false)
	_check(_total_presses() == 0, "hiding the list mid-press cancels the tap")
	# Freed entries are skipped
	await _settle()
	var tmp := UiStyle.make_button("x", UiStyle.DIM, 24, 60)
	scroll.get_child(0).add_child(tmp)
	touch.add_item(tmp)
	tmp.free()
	await process_frame
	_tap(_center(buttons[0]))
	_check(int(presses.get(0, 0)) == 1 and touch.item_count() == ROWS, "freed items are skipped and pruned")


func _test_toggle_item() -> void:
	await _settle()
	scroll.scroll_vertical = 0
	await process_frame
	var b := buttons[5]
	b.toggle_mode = true
	var toggled: Array = []
	b.toggled.connect(func(on: bool) -> void: toggled.append(on))
	_tap(_center(b))
	_check(b.button_pressed and toggled == [true] and int(presses.get(5, 0)) == 1, "toggle item: tap flips state and emits toggled + pressed once")
	b.button_pressed = false
	b.toggle_mode = false


func _test_slop_scaling() -> void:
	touch.slop_override = 33.0
	_check(is_equal_approx(touch.tap_slop(), 33.0), "slop override for tests")
	touch.slop_override = -1.0


func _visible(c: Control) -> bool:
	var r := c.get_global_rect()
	var s := scroll.get_global_rect()
	return s.encloses(r)


func _button_at(p: Vector2) -> Button:
	for b in buttons:
		if b.get_global_rect().has_point(p):
			return b
	return null


func _visible_button_near(p: Vector2) -> Button:
	var best: Button = null
	var best_d := INF
	for b in buttons:
		if not _visible(b):
			continue
		var d := _center(b).distance_to(p)
		if d < best_d:
			best_d = d
			best = b
	return best
