extends Control

# 战场画面演示：mock sim 驱动 ArenaView，模拟 HUD 占位的上下面板。
# 运行：godot --path . res://tests/view_demo.tscn
# 用户参数（放在 -- 之后）：--placeholders 强制占位角色；--no-terrain-atlas 强制纯色地形。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/view_mock_sim.gd")

const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")

var sim = null
var view: Node2D = null
var sprites = null
var _field := Rect2()
var _scale := 1.0


func _ready() -> void:
	get_viewport().transparent_bg = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var args := OS.get_cmdline_user_args()
	sprites = SpriteLibrary.new()
	sprites.force_placeholders = args.has("--placeholders")
	sim = MockSim.new()
	view = ArenaView.new()
	view.name = "ArenaView"
	add_child(view)
	if args.has("--no-terrain-atlas"):
		view.get_terrain_renderer().use_atlas = false
	view.setup(sim, sprites)
	resized.connect(_layout)
	_layout()
	_dispatch()


func _layout() -> void:
	_scale = minf(size.x / 720.0, size.y / 1280.0)
	var top := 166.0 * _scale
	var bottom := 246.0 * _scale
	_field = Rect2(0, top, size.x, size.y - top - bottom)
	view.set_field_rect(_field)
	queue_redraw()


func _process(delta: float) -> void:
	sim.advance(delta)
	_dispatch()
	queue_redraw()


func _dispatch() -> void:
	for ev in sim.drain_events():
		view.handle_event(ev)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BASE)
	var font := ThemeDB.fallback_font
	var s := _scale
	draw_rect(Rect2(0, 0, size.x, _field.position.y), PANEL)
	draw_line(Vector2(0, _field.position.y), Vector2(size.x, _field.position.y), PANEL_EDGE, 3 * s)
	var y2 := _field.end.y
	draw_rect(Rect2(0, y2, size.x, size.y - y2), PANEL)
	draw_line(Vector2(0, y2), Vector2(size.x, y2), PANEL_EDGE, 3 * s)
	var fs := maxi(10, roundi(26 * s))
	draw_string(font, Vector2(18 * s, 60 * s), "VIEW DEMO  %.1fs" % sim.elapsed, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)
	var mode := "PLACEHOLDER" if sprites.force_placeholders else "ASSETS"
	draw_string(font, Vector2(18 * s, 110 * s), "FIELD: %s  %.1f  |  %s" % [str(sim.terrain).to_upper(), sim.terrain_time_left, mode], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, roundi(22 * s)), MUTED)
	draw_string(font, Vector2(18 * s, y2 + 60 * s), "MOCK SIM  •  NO HUD", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, roundi(22 * s)), MUTED)
