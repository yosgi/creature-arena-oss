extends Node2D

# HUD 可视化演示：mock sim + 简易战场占位 + 脚本化点击，用于 --write-movie 截图检查。
# 运行：godot --path . --write-movie <dir>/frame.png --fixed-fps 10 --quit-after 150 res://tests/ui_demo.tscn
# 检查其他长宽比：命令末尾追加 -- --viewport=720x1600（或 720x1100）。Movie Maker 固定按项目窗口 360x640 录制，
# 因此演示把 HUD 放进一个该逻辑尺寸的 Control 框，等比缩放居中进 720x1280 视口（四周留黑边）。
# 脚本化点击经 Input.parse_input_event 注入 ScreenTouch，与真机一样会触发 emulate_mouse_from_touch，可验证不会双击。

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")

const START_ELAPSED := 160.0     # 从 2:40 开始，便于看到计时器接近上限变色
const TERRAIN_TINT := {"neutral": Color("8e9fad"), "grass": Color("819f8c"), "water": Color("6e9fb4")}

# [相对秒数, 目标]：目标为按钮 id 或 "field"
const TAPS: Array = [
	[0.4, "swap"],      # 能量不足 → 拒绝、抖动
	[1.2, "water"],     # 能量不足
	[2.0, "field"],     # 战场点击应穿透到本节点
	[2.3, "swap"],      # 成功换人，进入冷却
	[3.0, "swap"],      # 冷却中 → 拒绝
	[6.6, "grass"],     # 成功改草地（对手在 3.5s 设置了水域）
]

var sim = null
var frame: Control               # 逻辑尺寸的容器，HUD 铺满它
var hud: Control
var field_rect := Rect2()        # frame 局部坐标
var t := 0.0
var _tap_index := 0
var _field_taps: Array = []      # [frame 局部位置, 时间]
var _release_queue: Array = []


func _ready() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	var logical: Vector2 = _logical_size_arg(vp_size)
	var k: float = minf(vp_size.x / logical.x, vp_size.y / logical.y)
	frame = Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = logical
	frame.scale = Vector2(k, k)
	frame.position = (vp_size - logical * k) * 0.5
	add_child(frame)
	hud = BattleHud.new()
	hud.layout_changed.connect(_on_layout_changed)
	hud.command_requested.connect(_on_command_requested)
	hud.restart_requested.connect(_on_restart_requested)
	frame.add_child(hud)
	print("[demo] logical size %s scale %.3f" % [str(logical), k])
	_new_battle()


func _logical_size_arg(fallback: Vector2) -> Vector2:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewport="):
			var parts: PackedStringArray = arg.trim_prefix("--viewport=").split("x")
			if parts.size() == 2:
				return Vector2(float(parts[0]), float(parts[1]))
	return fallback


func _new_battle() -> void:
	sim = MockSim.new({}, 7, START_ELAPSED)
	sim.damage_taken = {"player": 14, "opponent": 9}
	sim.opponent_script = [{"time": 3.5, "command": "terrain", "arg": "water"}]
	sim.energy["opponent"] = 40
	hud.setup(sim)
	field_rect = hud.get_field_rect()
	t = 0.0
	_tap_index = 0


func _on_layout_changed(rect: Rect2) -> void:
	field_rect = rect
	queue_redraw()


func _on_command_requested(command: String, arg: String) -> void:
	print("[demo t=%.1f] command_requested %s %s" % [t, command, arg])
	sim.execute_command("player", command, arg)


func _on_restart_requested() -> void:
	print("[demo] restart_requested")
	_new_battle()


func _process(delta: float) -> void:
	t += delta
	for ev in _release_queue:
		Input.parse_input_event(ev)
	_release_queue.clear()
	while _tap_index < TAPS.size() and t >= float(TAPS[_tap_index][0]):
		_tap(str(TAPS[_tap_index][1]))
		_tap_index += 1
	sim.advance(delta)
	for ev in sim.drain_events():
		var e: Dictionary = ev
		if str(e.get("type", "")) in ["command_executed", "command_rejected", "unit_swapped", "unit_fainted", "battle_ended", "terrain_changed"]:
			print("[demo t=%.1f] event %s" % [t, str(e)])
		hud.handle_event(e)
	queue_redraw()


# 模拟真机触摸：ScreenTouch 经 Input 单例分发（会自动生成模拟鼠标事件）
func _tap(target: String) -> void:
	var local: Vector2 = field_rect.get_center() + Vector2(60, 80) if target == "field" else hud.get_button_rect(target).get_center()
	var screen_pos: Vector2 = get_viewport().get_final_transform() * (frame.get_transform() * local)
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = screen_pos
	Input.parse_input_event(press)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = screen_pos
	_release_queue.append(release)
	print("[demo t=%.1f] tap %s at %s" % [t, target, str(local)])


# 战场区未被 HUD 拦截的输入会到这里（视口坐标）
func _unhandled_input(event: InputEvent) -> void:
	var pressed := false
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch:
		pressed = (event as InputEventScreenTouch).pressed
		pos = (event as InputEventScreenTouch).position
	elif event is InputEventMouseButton:
		pressed = (event as InputEventMouseButton).pressed
		pos = (event as InputEventMouseButton).position
	if pressed:
		_field_taps.append([frame.get_transform().affine_inverse() * pos, t])
		print("[demo t=%.1f] field received %s at %s" % [t, event.get_class(), str(pos)])


# 简易战场占位（代替画面层）：按 480x576 等比放入战场矩形，画地形底色与双方单位标记
func _draw() -> void:
	draw_rect(get_viewport_rect(), Color("05080b"))
	draw_set_transform(frame.position, 0.0, frame.scale)
	draw_rect(Rect2(Vector2.ZERO, frame.size), Color("17232f"))
	if field_rect.size.x <= 0.0:
		return
	var arena_size := Vector2(480, 576)
	var k: float = minf((field_rect.size.x - 16.0) / arena_size.x, (field_rect.size.y - 16.0) / arena_size.y)
	var arena_rect := Rect2(field_rect.get_center() - arena_size * k * 0.5, arena_size * k)
	var terrain_id: String = str(sim.terrain) if sim != null else "neutral"
	var tint: Color = TERRAIN_TINT.get(terrain_id, Color("8e9fad"))
	draw_rect(arena_rect, tint)
	draw_rect(arena_rect, Color(1, 1, 1, 0.3), false, 2.0)
	var font := ThemeDB.fallback_font
	draw_string(font, arena_rect.position + Vector2(10, 26), "ARENA STUB (VIEW LAYER)", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.6))
	if sim != null:
		for side in ["player", "opponent"]:
			var unit = sim.get_active_unit(side)
			if unit == null:
				continue
			var world := Vector2(240, 470) if side == "player" else Vector2(240, 106)
			var p: Vector2 = arena_rect.position + world * k
			draw_circle(p, 26.0 * k, Color("f3d15c") if side == "player" else Color("ee9d5a"))
			draw_string(font, p + Vector2(-100, 50.0 * k), str(unit.display_name), HORIZONTAL_ALIGNMENT_CENTER, 200, 20, Color.WHITE)
	for tap in _field_taps:
		var age: float = t - float(tap[1])
		if age < 1.5:
			var tp: Vector2 = tap[0]
			draw_arc(tp, 20.0 + age * 40.0, 0.0, TAU, 32, Color(1, 1, 1, 1.0 - age / 1.5), 4.0)
			draw_string(font, tp + Vector2(-100, -40), "FIELD TAP PASSED", HORIZONTAL_ALIGNMENT_CENTER, 200, 18, Color(1, 1, 1, 1.0 - age / 1.5))
