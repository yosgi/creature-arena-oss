extends Control

# 主场景：组装战斗核心、战场画面与 HUD，每帧推进模拟并分发事件。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")

const BACKGROUND := Color("17232f")
const PLAYER_SIDE := "player"

# 测试钩子：强制占位角色（模拟 GitHub 克隆无 assets/pokemon/）、固定随机种子（0 = 按时间）。
var force_placeholders := false
var fixed_seed := 0

var config
var sim
var sprites
var arena_view: Node2D
var hud: Control
var match_index := 0


func _ready() -> void:
	get_viewport().transparent_bg = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 开发用：`godot --path . -- --placeholders` 可在有本地素材时预览无素材画面。
	if "--placeholders" in OS.get_cmdline_user_args():
		force_placeholders = true
	config = BattleConfig.load_default()
	sprites = SpriteLibrary.new()
	sprites.force_placeholders = force_placeholders
	arena_view = ArenaView.new()
	arena_view.name = "ArenaView"
	add_child(arena_view)
	hud = BattleHud.new()
	hud.name = "BattleHud"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.command_requested.connect(_on_command_requested)
	hud.restart_requested.connect(_start_match)
	hud.layout_changed.connect(_on_layout_changed)
	_start_match()


func _start_match() -> void:
	match_index += 1
	# 每局换种子，避免重开后完全重复；需要复现时设置 fixed_seed。
	var rng_seed := fixed_seed + match_index if fixed_seed != 0 else int(Time.get_unix_time_from_system()) + match_index
	sim = BattleSim.new(config, rng_seed)
	arena_view.setup(sim, sprites)
	hud.setup(sim)
	arena_view.set_field_rect(hud.get_field_rect())
	_dispatch_events()


func _process(delta: float) -> void:
	if sim == null:
		return
	sim.advance(delta)
	_dispatch_events()


func _dispatch_events() -> void:
	for ev in sim.drain_events():
		arena_view.handle_event(ev)
		hud.handle_event(ev)


func _on_command_requested(command: String, arg: String) -> void:
	sim.execute_command(PLAYER_SIDE, command, arg)
	_dispatch_events()


func _on_layout_changed(field_rect: Rect2) -> void:
	arena_view.set_field_rect(field_rect)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
