extends Node

# 可滚动列表的"轻点条目 vs 滑动列表"手势归属（接口约定 v5 第 3 节）。
#
# 问题：ScrollContainer 里每个条目是整块 Button（mouse_filter = STOP）时，从条目上起滑的触摸被按钮截获，
# 列表不动或误打开条目；浏览器把触摸模拟成鼠标时还可能同一次按下触发两次。
#
# 做法：把条目（及其子控件）设为 MOUSE_FILTER_IGNORE，指针事件只落到列表容器（ScrollContainer），
# 由本节点在 ScrollContainer.gui_input 信号里统一判定，并 accept_event() 阻止引擎自带拖动重复处理：
#   - 按下后移动距离 < tap_slop()（TAP_SLOP 逻辑像素按显示缩放换算到画布坐标）且在同一条目上抬起 → 轻点，
#     触发条目（Button 发 pressed，或调用登记的回调）；禁用的 Button 改发 item_rejected。
#   - 超过阈值且纵向为主方向 → 进入滚动（本节点直接改 scroll_vertical），取消该次轻点；
#     横向为主方向 → 只取消轻点（列表横向不滚时什么都不做），不会误触起点或终点的另一张卡片。
#   - 松手时按最近 100ms 的速度做惯性滚动；惯性期间再按下只"接住"列表，不触发任何条目；惯性自然停止也不触发。
#   - 触摸与浏览器 / 引擎的触摸→鼠标模拟去重：一次按下只跟随最先到达的来源（touch / mouse），
#     另一来源在本次手势内全部忽略；松手后 DEDUPE_MS 内、附近位置另一来源的按下也忽略（防 ghost click）。
#   - 滚轮 / 触控板平移不拦截，仍由 ScrollContainer 自己处理；滚动条可直接拖动；
#     条目保留键盘焦点（enable_keyboard_focus），ui_accept 由 Button 自己触发 pressed，follow_focus 让焦点条目滚入可见区。
#   - 只作用于登记的 ScrollContainer，不安装全局 _input，战斗 HUD 的卡牌拖拽不受影响。
#
# 用法（列表界面）：
#   const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
#   var scroll := ScrollContainer.new()
#   ...把条目加进 scroll 的内容容器...
#   var touch = TouchList.attach(scroll)          # 幂等：同一个 ScrollContainer 只挂一个
#   touch.add_item(button)                         # Button：轻点时发 button.pressed（原有 pressed.connect 不用改）
#   touch.add_item(card_panel, _on_card.bind(id))  # 任意 Control：轻点时调用回调
#   touch.add_item(button, Callable(), _on_hold.bind(id)) # 可选：长按回调，不触发轻点
#   touch.enable_keyboard_focus(button)            # 可选：允许 Tab / 方向键聚焦并显示焦点框
# 没有可点条目、只需要拖动滚动的长页（如图鉴详情）只调用 TouchList.attach(scroll) 即可。
# 注意：
#   - 条目内部不要放 MOUSE_FILTER_STOP 的子控件（add_item 会把现有子树设为 IGNORE；之后新增的子控件请用 IGNORE / PASS）。
#   - 内容容器（Grid / VBox / CenterContainer）保持默认 PASS 或 IGNORE，空隙处起滑才能落到 ScrollContainer。
#   - 条目重建时先 remove_item / clear_items；已释放的条目会被自动跳过。
#   - 测试可设 clock_msec（毫秒时钟）与 slop_override；step_inertia(delta) 可手动推进惯性。

signal item_tapped(item: Control)
signal item_rejected(item: Control)
signal scroll_started()
signal scroll_ended()
signal item_drag_started(item: Control, pos: Vector2)
signal item_drag_moved(item: Control, pos: Vector2)
signal item_drag_ended(item: Control, pos: Vector2, canceled: bool)

const META_KEY := "touch_list"
# 轻点阈值：逻辑像素（CSS px），实际使用 tap_slop() 换算后的画布坐标
const TAP_SLOP := 10.0
const SLOP_MIN_CANVAS := 6.0
const SLOP_MAX_CANVAS := 48.0
const DEDUPE_MS := 700
const DEDUPE_RADIUS_SLOPS := 3.0
const VELOCITY_WINDOW_MS := 100
# 惯性（以 TAP_SLOP 对应的画布像素为单位换算，保持不同缩放下手感一致）
const FLING_MIN_SPEED := 30.0      # × unit / 秒：低于此速度松手不惯性
const FLING_MAX_SPEED := 800.0     # × unit / 秒
const FLING_STOP_SPEED := 2.0      # × unit / 秒：低于此速度惯性结束
const FLING_DECAY := 4.0           # 每秒指数衰减系数
const PRESSED_TINT := Color(0.82, 0.82, 0.82, 1.0)
const LONG_PRESS_MS := 480

enum Phase { IDLE, PENDING, SCROLLING, CANCELLED, DRAGGING }

var scroll: ScrollContainer = null
var clock_msec: Callable = Callable()
var slop_override := -1.0
var drag_handle_width := 0.0       # Opt-in: right edge of an enabled item can be dragged out of the list.
var phase := Phase.IDLE

var _items: Array = []              # [{control, action: Callable, long_action: Callable}]
var _kind := ""                     # 当前手势来源 "touch" | "mouse"
var _touch_index := -1
var _ignored_kind := ""
var _press_item: Control = null
var _drag_candidate: Control = null
var _press_pos := Vector2.ZERO      # 画布坐标
var _drag_origin := Vector2.ZERO
var _scroll_origin := Vector2.ZERO
var _axis := 1                      # 0 横向 / 1 纵向
var _caught_fling := false
var _samples: Array = []            # [{ms, pos}]
var _velocity := 0.0                # 惯性速度（画布像素 / 秒，沿 _axis，正值 = 内容向上 / 左移动）
var _fling_axis := 1
var _fling_pos := 0.0
var _last_press := {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _last_release := {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _tinted: Control = null
var _tint_saved := Color.WHITE


# 挂到 ScrollContainer 上（作为它的子节点）；重复调用返回同一个实例
static func attach(p_scroll: ScrollContainer) -> Node:
	if p_scroll.has_meta(META_KEY):
		var existing: Variant = p_scroll.get_meta(META_KEY)
		if existing is Node and is_instance_valid(existing):
			return existing
	var tl: Node = new()
	tl.name = "TouchList"
	tl.call("_bind", p_scroll)
	p_scroll.add_child(tl, false, Node.INTERNAL_MODE_BACK)
	p_scroll.set_meta(META_KEY, tl)
	return tl


static func of(p_scroll: ScrollContainer) -> Node:
	if p_scroll != null and p_scroll.has_meta(META_KEY):
		var existing: Variant = p_scroll.get_meta(META_KEY)
		if existing is Node and is_instance_valid(existing):
			return existing
	return null


func _bind(p_scroll: ScrollContainer) -> void:
	scroll = p_scroll
	scroll.follow_focus = true
	if scroll.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.gui_input.connect(_on_gui_input)
	scroll.visibility_changed.connect(_on_visibility_changed)


func _ready() -> void:
	# 引擎自带的触摸拖动也用同一阈值（本节点已接管指针事件，这里只是兜底）
	scroll.scroll_deadzone = int(ceil(tap_slop()))
	set_process(false)


func _exit_tree() -> void:
	_reset_gesture()
	_velocity = 0.0
	set_process(false)


# ---------------------------------------------------------------- 条目

func add_item(item: Control, action: Callable = Callable(), long_action: Callable = Callable()) -> void:
	remove_item(item)
	_set_ignore_recursive(item)
	_items.append({"control": item, "action": action, "long_action": long_action})


func remove_item(item: Control) -> void:
	for i in range(_items.size() - 1, -1, -1):
		if (_items[i] as Dictionary)["control"] == item:
			_items.remove_at(i)
	if _press_item == item:
		_cancel_tap()


func clear_items() -> void:
	_items.clear()
	_cancel_tap()


func item_count() -> int:
	return _items.size()


# 条目允许键盘聚焦：显示描边焦点框（UiStyle 默认焦点框为空），焦点移动时列表自动滚到该条目
static func enable_keyboard_focus(item: Control, color: Color = Color("f2d664")) -> void:
	item.focus_mode = Control.FOCUS_ALL
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = color
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(10)
	item.add_theme_stylebox_override("focus", sb)


static func _set_ignore_recursive(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in c.get_children():
		if child is Control:
			_set_ignore_recursive(child as Control)


# ---------------------------------------------------------------- 阈值与时钟

# 显示缩放：画布（逻辑 720 宽）→ 窗口像素的倍率，以及窗口像素 / CSS 像素（设备像素比）
# （按根窗口计算；headless 没有真实窗口时按项目设置的窗口尺寸 360×640 估算）
func display_scale() -> float:
	if not is_inside_tree():
		return 1.0
	var w: Window = get_tree().root
	var vis := w.get_visible_rect().size
	var win_size := Vector2(w.size)
	if DisplayServer.get_name() == "headless":
		var ow := float(ProjectSettings.get_setting("display/window/size/window_width_override", 0))
		var oh := float(ProjectSettings.get_setting("display/window/size/window_height_override", 0))
		win_size = Vector2(ow, oh) if ow > 0.0 and oh > 0.0 else vis
	if vis.x <= 0.0 or vis.y <= 0.0 or win_size.x <= 0.0 or win_size.y <= 0.0:
		return 1.0
	return minf(win_size.x / vis.x, win_size.y / vis.y)


# 轻点阈值（画布坐标）：TAP_SLOP 个 CSS 像素对应的画布距离
func tap_slop() -> float:
	if slop_override > 0.0:
		return slop_override
	var dpr := 1.0
	if DisplayServer.get_name() != "headless":
		dpr = maxf(1.0, DisplayServer.screen_get_scale())
	var s := display_scale()
	return clampf(TAP_SLOP * dpr / maxf(s, 0.01), SLOP_MIN_CANVAS, SLOP_MAX_CANVAS)


func _unit() -> float:
	return tap_slop() / TAP_SLOP


func _now() -> int:
	if clock_msec.is_valid():
		return int(clock_msec.call())
	return Time.get_ticks_msec()


func is_flinging() -> bool:
	return absf(_velocity) > 0.0


# 测试用：清空去重记录（真实时间间隔太短时，相邻步骤会被当成同一次触摸）
func reset_dedupe() -> void:
	_last_press = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
	_last_release = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
	_ignored_kind = ""


# ---------------------------------------------------------------- 输入

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		scroll.accept_event()
		if st.pressed:
			_pointer_down("touch", st.index, _to_canvas(st.position))
		elif st.canceled:
			_pointer_cancel("touch", st.index)
		else:
			_pointer_up("touch", st.index, _to_canvas(st.position))
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		scroll.accept_event()
		_pointer_move("touch", sd.index, _to_canvas(sd.position))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			# 滚轮等交给 ScrollContainer；滚轮滚动时取消待定的轻点
			if mb.pressed and phase == Phase.PENDING:
				_cancel_tap()
			return
		scroll.accept_event()
		if mb.pressed:
			_pointer_down("mouse", 0, _to_canvas(mb.position))
		else:
			_pointer_up("mouse", 0, _to_canvas(mb.position))
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _kind == "mouse" and phase != Phase.IDLE:
			scroll.accept_event()
			_pointer_move("mouse", 0, _to_canvas(mm.position))
		elif _kind == "touch" and mm.device == InputEvent.DEVICE_ID_EMULATION:
			scroll.accept_event()


func _to_canvas(local_pos: Vector2) -> Vector2:
	return scroll.get_global_transform() * local_pos


func _accept_press(kind: String, pos: Vector2) -> bool:
	var now := _now()
	var radius := tap_slop() * DEDUPE_RADIUS_SLOPS
	for rec: Dictionary in [_last_press, _last_release]:
		if str(rec["kind"]) != "" and str(rec["kind"]) != kind and now - int(rec["ms"]) <= DEDUPE_MS \
				and pos.distance_to(rec["pos"]) <= radius:
			return false
	return true


func _pointer_down(kind: String, index: int, pos: Vector2) -> void:
	if phase != Phase.IDLE:
		# 正在跟随另一来源（或第二根手指）：本次按下忽略
		if _kind != kind:
			_ignored_kind = kind
		return
	if not _accept_press(kind, pos):
		_ignored_kind = kind
		return
	_ignored_kind = ""
	_kind = kind
	_touch_index = index
	_last_press = {"kind": kind, "ms": _now(), "pos": pos}
	_press_pos = pos
	_drag_origin = pos
	_samples.clear()
	_samples.append({"ms": _now(), "pos": pos})
	# 惯性中按下 = 接住列表：停住，但这次按下不触发条目
	_caught_fling = is_flinging()
	_stop_fling(true)
	phase = Phase.PENDING
	_press_item = null if _caught_fling else _item_at(pos)
	_drag_candidate = null
	if drag_handle_width > 0.0 and _press_item is BaseButton and not (_press_item as BaseButton).disabled:
		var rect := _press_item.get_global_rect()
		if pos.x >= rect.end.x - drag_handle_width:
			_drag_candidate = _press_item
	_tint(_press_item)
	if _press_item != null and _long_action_for(_press_item).is_valid():
		set_process(true)


func _pointer_move(kind: String, index: int, pos: Vector2) -> void:
	if phase == Phase.IDLE or kind != _kind or (kind == "touch" and index != _touch_index):
		return
	_samples.append({"ms": _now(), "pos": pos})
	_trim_samples()
	if phase == Phase.PENDING:
		var total := pos - _press_pos
		if total.length() < tap_slop():
			return
		if _drag_candidate != null:
			var grabbed := _drag_candidate
			_untint()
			_press_item = null
			phase = Phase.DRAGGING
			set_process(false)
			item_drag_started.emit(grabbed, pos)
			return
		_cancel_tap()
		_axis = 1 if absf(total.y) >= absf(total.x) else 0
		if _axis_scrollable(_axis):
			phase = Phase.SCROLLING
			# 越过阈值时以当前位置为起点，避免列表突然跳动
			_drag_origin = pos
			_scroll_origin = Vector2(scroll.scroll_horizontal, scroll.scroll_vertical)
			scroll_started.emit()
		else:
			phase = Phase.CANCELLED
		return
	if phase == Phase.SCROLLING:
		var d := pos - _drag_origin
		if _axis == 1:
			_set_scroll(1, _scroll_origin.y - d.y)
		else:
			_set_scroll(0, _scroll_origin.x - d.x)
	elif phase == Phase.DRAGGING and _drag_candidate != null:
		item_drag_moved.emit(_drag_candidate, pos)


func _pointer_up(kind: String, index: int, pos: Vector2) -> void:
	if phase == Phase.IDLE or kind != _kind:
		if kind == _ignored_kind:
			_ignored_kind = ""
		return
	if kind == "touch" and index != _touch_index:
		return
	_last_release = {"kind": kind, "ms": _now(), "pos": pos}
	var was := phase
	var item := _press_item
	_untint()
	if was == Phase.PENDING and item != null and not _caught_fling:
		if (pos - _press_pos).length() < tap_slop() and _item_at(pos) == item and not poll_long_press():
			_activate(item)
	elif was == Phase.SCROLLING:
		_samples.append({"ms": _now(), "pos": pos})
		_trim_samples()
		_start_fling()
		if not is_flinging():
			scroll_ended.emit()
	elif was == Phase.DRAGGING and _drag_candidate != null:
		item_drag_ended.emit(_drag_candidate, pos, false)
	_reset_gesture()


func _pointer_cancel(kind: String, index: int) -> void:
	if phase == Phase.IDLE or kind != _kind or (kind == "touch" and index != _touch_index):
		return
	if phase == Phase.SCROLLING:
		scroll_ended.emit()
	elif phase == Phase.DRAGGING and _drag_candidate != null:
		item_drag_ended.emit(_drag_candidate, _press_pos, true)
	_reset_gesture()


# Called by an opt-in screen when a drag leaves the ScrollContainer and ends
# elsewhere. Without this, the list could remain stuck in DRAGGING after a drop.
func finish_external_drag(pos: Vector2, canceled: bool = false) -> void:
	if phase != Phase.DRAGGING:
		return
	if _drag_candidate != null:
		item_drag_ended.emit(_drag_candidate, pos, canceled)
	_reset_gesture()


func _on_visibility_changed() -> void:
	if not scroll.is_visible_in_tree():
		_reset_gesture()
		_stop_fling(true)


func _reset_gesture() -> void:
	_untint()
	phase = Phase.IDLE
	_kind = ""
	_touch_index = -1
	_press_item = null
	_drag_candidate = null
	_caught_fling = false
	_samples.clear()
	set_process(is_flinging())


func _cancel_tap() -> void:
	_untint()
	_press_item = null
	if not is_flinging():
		set_process(false)


func _item_at(pos: Vector2) -> Control:
	if not scroll.get_global_rect().has_point(pos):
		return null
	for i in range(_items.size() - 1, -1, -1):
		var c: Variant = (_items[i] as Dictionary)["control"]
		if not is_instance_valid(c):
			_items.remove_at(i)
			continue
		var ctrl: Control = c
		if ctrl.is_visible_in_tree() and ctrl.get_global_rect().has_point(pos):
			return ctrl
	return null


func _action_for(item: Control) -> Callable:
	for e in _items:
		if (e as Dictionary)["control"] == item:
			return (e as Dictionary)["action"]
	return Callable()


func _long_action_for(item: Control) -> Callable:
	for e in _items:
		if (e as Dictionary)["control"] == item:
			return (e as Dictionary)["long_action"]
	return Callable()


# Called every frame while a finger is held; exposed for deterministic gesture tests.
func poll_long_press() -> bool:
	if phase != Phase.PENDING or _press_item == null or _caught_fling:
		return false
	if _now() - int(_last_press["ms"]) < LONG_PRESS_MS:
		return false
	var action := _long_action_for(_press_item)
	if not action.is_valid():
		return false
	var item := _press_item
	_last_release = {"kind": _kind, "ms": _now(), "pos": _press_pos}
	_reset_gesture()
	if is_instance_valid(item):
		action.call()
	return true


func _activate(item: Control) -> void:
	if not is_instance_valid(item):
		return
	if item is BaseButton and (item as BaseButton).disabled:
		item_rejected.emit(item)
		return
	item_tapped.emit(item)
	var action := _action_for(item)
	if action.is_valid():
		action.call()
	elif item is BaseButton:
		# 与真实点击一致：切换按钮先翻转状态（发 toggled），再发 pressed
		var b := item as BaseButton
		if b.toggle_mode:
			var group := b.button_group
			if not (b.button_pressed and group != null and not group.allow_unpress):
				b.button_pressed = not b.button_pressed
		b.pressed.emit()


func _tint(item: Control) -> void:
	_untint()
	if item == null:
		return
	_tinted = item
	_tint_saved = item.self_modulate
	item.self_modulate = _tint_saved * PRESSED_TINT


func _untint() -> void:
	if _tinted != null and is_instance_valid(_tinted):
		_tinted.self_modulate = _tint_saved
	_tinted = null


# ---------------------------------------------------------------- 滚动与惯性

func _axis_scrollable(axis: int) -> bool:
	if axis == 1:
		return scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED
	return scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED


func _scroll_limit(axis: int) -> float:
	var bar: ScrollBar = scroll.get_v_scroll_bar() if axis == 1 else scroll.get_h_scroll_bar()
	return maxf(0.0, bar.max_value - bar.page)


func _set_scroll(axis: int, value: float) -> void:
	var v := clampf(value, 0.0, _scroll_limit(axis))
	if axis == 1:
		scroll.scroll_vertical = int(round(v))
	else:
		scroll.scroll_horizontal = int(round(v))


func _trim_samples() -> void:
	var now := _now()
	while _samples.size() > 2 and now - int((_samples[0] as Dictionary)["ms"]) > VELOCITY_WINDOW_MS:
		_samples.pop_front()


func _start_fling() -> void:
	_velocity = 0.0
	if _samples.size() < 2:
		return
	var a: Dictionary = _samples[0]
	var b: Dictionary = _samples[_samples.size() - 1]
	var dt := float(int(b["ms"]) - int(a["ms"])) / 1000.0
	if dt <= 0.0 or int(b["ms"]) - int(a["ms"]) > VELOCITY_WINDOW_MS * 2:
		return
	var d: Vector2 = (b["pos"] as Vector2) - (a["pos"] as Vector2)
	var v := -(d.y if _axis == 1 else d.x) / dt
	var u := _unit()
	if absf(v) < FLING_MIN_SPEED * u:
		return
	_velocity = clampf(v, -FLING_MAX_SPEED * u, FLING_MAX_SPEED * u)
	_fling_axis = _axis
	_fling_pos = float(scroll.scroll_vertical if _axis == 1 else scroll.scroll_horizontal)
	set_process(true)


func _stop_fling(emit: bool) -> void:
	var was := is_flinging()
	_velocity = 0.0
	set_process(false)
	if was and emit:
		scroll_ended.emit()


func _process(delta: float) -> void:
	poll_long_press()
	step_inertia(delta)


# 推进惯性一步；返回是否仍在惯性中
func step_inertia(delta: float) -> bool:
	if not is_flinging():
		return false
	_fling_pos += _velocity * delta
	var limit := _scroll_limit(_fling_axis)
	if _fling_pos <= 0.0 or _fling_pos >= limit:
		_fling_pos = clampf(_fling_pos, 0.0, limit)
		_set_scroll(_fling_axis, _fling_pos)
		_stop_fling(true)
		return false
	_set_scroll(_fling_axis, _fling_pos)
	_velocity *= exp(-FLING_DECAY * delta)
	if absf(_velocity) < FLING_STOP_SPEED * _unit():
		_stop_fling(true)
		return false
	return true
