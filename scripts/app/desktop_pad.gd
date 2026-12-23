extends CanvasLayer

# Gamepad control for the desktop app: moves a focus ring over the buttons of any screen and passes card buttons to the
# battle HUD. Keyboard, mouse or touch input switches it off until the gamepad is used again.

const Loc := preload("res://scripts/i18n/loc.gd")

# Controller focus is separate from keyboard focus. The touch lists intentionally
# ignore mouse events on individual buttons, so activate their existing signals.
const MODALS := [&"TrainingPicker", &"TeamDetail", &"DexDetail", &"SaveDialog", &"EggReveal",
	&"GuideOverlay", &"RoomOptionsOverlay", &"DiagnosticLog", &"TeamPicker"]
const DIRECTIONS := {JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN,
	JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT}
const CARDS := {JOY_BUTTON_A:"a", JOY_BUTTON_B:"b", JOY_BUTTON_X:"x", JOY_BUTTON_Y:"y", JOY_BUTTON_LEFT_SHOULDER:"lb"}
var app
var ring := Panel.new()
var selected: Control
var scope: Control
var enabled := false
var focused := true
var pad_id := -1
var stick := Vector2.ZERO
var direction := Vector2.ZERO
var next_repeat := 0
var last_hud
var cached: Dictionary = {}

func _ready() -> void:
	app = get_parent()
	layer = 80
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.set_border_width_all(5)
	style.border_color = Color("ffe288")
	style.set_corner_radius_all(12)
	style.draw_center = false
	ring.add_theme_stylebox_override("panel", style)
	ring.hide()
	add_child(ring)
	Input.joy_connection_changed.connect(_connection)
	if not Input.get_connected_joypads().is_empty():
		_connection(Input.get_connected_joypads()[0], true)

func _connection(id: int, connected: bool) -> void:
	if not connected and id == pad_id:
		_reset()
	elif connected and focused and not enabled:
		pad_id = id
		enabled = true

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		focused = false
		_reset()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		focused = true

func _reset() -> void:
	direction = Vector2.ZERO
	stick = Vector2.ZERO
	enabled = false
	pad_id = -1
	ring.hide()
	if is_instance_valid(last_hud):
		last_hud.pad_hint = ""
		last_hud.queue_redraw()
	last_hud = null

func _input(event: InputEvent) -> void:
	if not focused:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
		if event.is_pressed():
			_reset()
		return
	if not event is InputEventJoypadButton and not event is InputEventJoypadMotion:
		return
	get_viewport().set_input_as_handled()
	if event is InputEventJoypadMotion:
		if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return
		if pad_id != event.device and absf(event.axis_value) < 0.55:
			return
		if pad_id != event.device:
			_reset()
		stick[event.axis] = event.axis_value
		var dir := Vector2.ZERO
		if maxf(absf(stick.x), absf(stick.y)) >= 0.55:
			dir = Vector2(signf(stick.x), 0) if absf(stick.x) > absf(stick.y) else Vector2(0, signf(stick.y))
		if dir == direction:
			return
		direction = dir
		if direction == Vector2.ZERO:
			return
		_wake(event.device)
		_move(direction)
		next_repeat = Time.get_ticks_msec() + 370
		return
	var button: int = event.button_index
	if not event.pressed:
		if pad_id == event.device and DIRECTIONS.get(button) == direction:
			direction = Vector2.ZERO
		return
	if event.device != pad_id:
		_reset()
	var was_enabled := enabled
	_wake(event.device)
	if button in DIRECTIONS:
		direction = DIRECTIONS[button]
		_move(direction)
		next_repeat = Time.get_ticks_msec() + 370
	elif was_enabled or button != JOY_BUTTON_A or is_instance_valid(last_hud):
		_press(button)

func _wake(id: int) -> void:
	enabled = true
	pad_id = id
	_sync()

func _process(_dt: float) -> void:
	if not enabled or not focused:
		return
	_sync()
	if direction != Vector2.ZERO and Time.get_ticks_msec() >= next_repeat:
		_move(direction)
		next_repeat = Time.get_ticks_msec() + 135
	if is_instance_valid(selected) and selected.is_visible_in_tree() and not is_instance_valid(last_hud):
		var rect := selected.get_global_rect()
		var node := selected.get_parent()
		while node is Control:
			if node.clip_contents:
				rect = rect.intersection(node.get_global_rect())
			node = node.get_parent()
		ring.visible = rect.has_area()
		ring.position = rect.position - Vector2(3,3)
		ring.size = rect.size + Vector2(6,6)
	else:
		ring.hide()

func _top(root: Control) -> Control:
	# Only inspect the active screen's direct overlays and active child page.
	var children := root.get_children()
	children.reverse()
	for child in children:
		if child is Control and child.is_visible_in_tree() and not child.is_queued_for_deletion():
			if child.name in MODALS or child.name in [&"PvePreview",&"Pokedex",&"Eggs",&"SaveManagement"] and child.get_child_count() > 0:
				return _top(child)
			if child.get_script() == preload("res://scripts/app/training_controls.gd"):
				return _top(child)
	return root

func _sync() -> void:
	var root: Control = app.settings_panel if is_instance_valid(app.settings_panel) else app.screen
	if not is_instance_valid(root):
		return
	var current := _top(root)
	var hud = current.get_node_or_null("BattleHud")
	if is_instance_valid(hud) and hud.has_method("pad_input"):
		if last_hud != hud or hud.pad_hint == "":
			last_hud = hud
			hud.pad_hint = "ABXY Cards · LB Ultimate · Start" if Loc.get_locale() == "en" else "ABXY 出牌 · LB 绝招 · Start 设置"
			hud.queue_redraw()
		selected = null
		scope = current
		return
	last_hud = null
	if current == scope and _valid(selected):
		return
	scope = current
	var items := _items()
	var preferred = cached.get(scope.get_instance_id())
	if not is_instance_valid(preferred) or not items.has(preferred):
		preferred = items.front() if not items.is_empty() else null
		for item in items:
			if item.name == &"Close" or item.name == &"Cancel":
				preferred = item
				break
			if scope.name in [&"TrainingPicker",&"Pokedex"] and str(item.name).begins_with("Dex_"):
				preferred = item
				break
	_select(preferred)

func _valid(c) -> bool:
	return is_instance_valid(c) and c.is_visible_in_tree() and not c.is_queued_for_deletion() and (not c is BaseButton or not c.disabled) and scope.is_ancestor_of(c)

func _items() -> Array:
	var items := []
	for item in scope.find_children("*", "Control", true, false):
		if (item is BaseButton or item is HSlider) and _valid(item) and item.size.x > 0 and item.size.y > 0:
			items.append(item)
	return items

func _select(item: Control) -> void:
	selected = item
	if not is_instance_valid(item):
		return
	if cached.size() > 40:
		cached.clear()
	cached[scope.get_instance_id()] = item
	var parent := item.get_parent()
	while parent is Control:
		if parent is ScrollContainer:
			parent.ensure_control_visible(item)
		parent = parent.get_parent()

func _move(dir: Vector2) -> void:
	if is_instance_valid(last_hud):
		if dir.x != 0:
			last_hud.pad_input({"nav":"left" if dir.x < 0 else "right"})
		return
	if not is_instance_valid(selected):
		return
	if selected is HSlider and dir.x != 0:
		selected.value += dir.x * selected.step
		return
	if selected is OptionButton and dir.x != 0:
		_option(selected, int(dir.x))
		return
	var best: Control
	var score := INF
	var origin := selected.get_global_rect()
	for target in _items():
		# Keep vertical navigation inside long grids until their edge.
		if selected.get_parent() is GridContainer and selected.get_parent() != target.get_parent():
			var grid := selected.get_parent() as GridContainer
			if dir.y != 0 and grid.get_children().any(func(c): return c is BaseButton and _valid(c) and (c.position.y-selected.position.y)*dir.y > 1):
				continue
		var rect: Rect2 = target.get_global_rect()
		var diff := rect.get_center() - origin.get_center()
		var along := diff.dot(dir)
		if along < 5:
			continue
		var across := absf(diff.dot(dir.orthogonal()))
		if across > along * 2.5 and across > 0.5 * (rect.size + origin.size).dot(dir.orthogonal().abs()):
			continue
		var distance := along + across * 2.0
		if distance < score:
			best = target
			score = distance
	if best:
		_select(best)
	elif scope.name in [&"GuideOverlay", &"DexDetail", &"TeamDetail"]:
		var scroll := scope.find_child("*Scroll", true, false) as ScrollContainer
		if scroll:
			scroll.scroll_vertical += int(dir.y * 110)

func _option(item: OptionButton, change: int) -> void:
	for step in range(1,item.item_count+1):
		var index := posmod(item.selected+change*step,item.item_count)
		if not item.is_item_disabled(index) and not item.is_item_separator(index):
			item.select(index)
			item.item_selected.emit(index)
			return

func _activate(item: Control) -> void:
	if not _valid(item):
		return
	if item is OptionButton:
		_option(item,1)
	elif item is BaseButton:
		if item.toggle_mode:
			item.button_pressed = not item.button_pressed
		item.pressed.emit()

func _press(button: int) -> void:
	if not is_instance_valid(scope):
		return
	if button == JOY_BUTTON_START:
		if is_instance_valid(app.settings_panel):
			app.settings_panel.close()
		elif scope == app.screen or is_instance_valid(last_hud) or scope.get_script() == preload("res://scripts/app/training_controls.gd"):
			app.open_settings(is_instance_valid(last_hud))
		return
	if is_instance_valid(last_hud):
		if last_hud._overlay_visible and button == JOY_BUTTON_X:
			if last_hud.get_result_intro_progress() >= 1.0:
				last_hud._press_result_button(last_hud.get_result_button_rect("rematch").get_center())
			return
		if button in CARDS and last_hud.get_vs_intro_left() <= 0.0:
			last_hud.pad_input({CARDS[button]:true})
		return
	if button == JOY_BUTTON_A:
		_activate(selected)
	elif button == JOY_BUTTON_B:
		if scope == app.settings_panel:
			scope.close()
			return
		if scope.name == &"GuideOverlay":
			app.screen.guide_close_button.pressed.emit()
			return
		if scope.name == &"DiagnosticLog":
			app.settings_panel.log_back_button.pressed.emit()
			return
		for item in _items():
			if item.name in [&"Close",&"CloseDetail",&"Cancel",&"Back",&"RoomOptionsClose",&"TrainingBack"]:
				_activate(item)
				return
		for key in ["mode_back_button","coop_back_button","menu_button","cancel_button"]:
			if key in scope and _valid(scope.get(key)):
				_activate(scope.get(key))
				return
	elif button in [JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER]:
		var shortcut := "OpponentBehavior" if button == JOY_BUTTON_X else "TrainingUltimate"
		_activate(scope.find_child(shortcut,true,false))
