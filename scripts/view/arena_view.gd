extends Node2D

# 战场画面（v2）：把 480×576 世界等比缩放居中进 HUD 给出的战场矩形（四周深色留边），
# 每帧读 sim 状态绘制地形、单位、非追踪投射物、绝招预警、护盾，并消费事件触发一次性反馈。
#
# 坐标：
#   世界坐标 —— sim 中的坐标（原点左上，player 在下方）。
#   显示坐标 —— World 节点内部使用的坐标。viewer_side == "opponent" 时 = arena_size - 世界坐标
#                （绕战场中心旋转 180°），使本方永远在屏幕下方；否则与世界坐标相同。
#   屏幕坐标 —— 本节点局部坐标（与 HUD 局部坐标一致）。screen = view_origin + 显示坐标 × view_scale。
#   精灵、HP 条、文字不随视角旋转（只旋转位置与朝向），所以翻转在数据层做，而不是旋转 World 节点。
#
# 节点结构（全部在 setup 前自动创建）：
#   ArenaView (本节点，屏幕坐标；_draw 画留边)
#   ├─ World (Node2D，position/scale = 显示→屏幕变换，叠加屏幕震动偏移)
#   │   ├─ Terrain (terrain_renderer.gd，nearest；障碍按显示坐标烘焙)
#   │   ├─ Units (绝招预警、瞄准预览、前摇范围、阴影、精灵、护盾、投射物、HP 条，nearest)
#   │   ├─ Effects (effect_layer.gd，linear)
#   │   └─ PixelEffects (effect_layer.gd，nearest：绝招结算、护盾序列帧)
#   ├─ Overlay (屏幕坐标：伤害飘字、施放者头顶招式名、瞄准标签)
#   └─ Flash (屏幕坐标：绝招结算的短促全屏闪光，只覆盖战场矩形)
#
# 公开接口（见 docs/battle_contract.md「画面、HUD、应用层接口」）：setup(sim, sprites)、set_field_rect(rect)、
# set_viewer_side(side)、world_to_screen(p)、screen_to_world(p)、handle_event(ev)、set_aim_preview(preview)、
# set_remote_mode(on)。sim 按鸭子类型访问契约中的公开字段。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")

const MARGIN_COLOR := Color("0d151c")
const ALLY_COLOR := Color("4fc3f7")        # 观察者本方
const ENEMY_COLOR := Color("ff6b5e")       # 对方
const ALLY_TELEGRAPH := Color("4fc3f7")
const ALLY_TELEGRAPH_EDGE := Color("e8fbff")
const ENEMY_TELEGRAPH := Color("ff1e3c")
const ENEMY_TELEGRAPH_EDGE := Color("ffd23f")
const INVALID_COLOR := Color("ff3b30")
const AIM_COLOR := Color("ffe14d")
const SHIELD_COLOR := Color("8fe3ff")
const TYPE_COLORS := {
	"normal": Color("efe6d2"),
	"fire": Color("ff8a3d"),
	"water": Color("4aa8ff"),
	"grass": Color("6cd36c"),
	"electric": Color("ffe14d"),
}
const TERRAIN_COLORS := {
	"neutral": Color("e0c08f"),
	"grass": Color("8fe36a"),
	"water": Color("7fd6ff"),
}
const SHIELD_VFX := "res://assets/effects/spells/pixelart_shield.png"
const PROJECTILE_SIZE := 40.0       # 投射物显示边长（世界单位）
const PROJECTILE_FPS := 14.0
const MELEE_VFX_SIZE := 78.0
const BODY_HEIGHT := 22.0           # 身体中心相对脚底的高度，用于特效/飘字定位
const TEXT_LIFE := 0.95
const TEXT_RISE := 46.0             # 飘字上升距离（基准像素）
const MAX_TEXTS := 24
const GHOST_LIFE := 0.4
const MIN_TEXT_PX := 10             # 屏幕文字下限（物理像素）
const EXTRAPOLATE_MAX := 0.35       # 远程模式投射物外推上限（秒），防止快照长时间不到时飞出太远
const SHAKE_LIFE := 0.35
const SHAKE_AMP := 9.0              # 基准像素（随 view_scale / 1.5 缩放）
const FLASH_LIFE := 0.16
const FLASH_ALPHA := 0.5
const BIG_TEXT_LIFE := 1.0

var sim = null
var sprites = null                  # SpriteLibrary 实例
var field_rect := Rect2(0, 166, 720, 868)
var arena_size := Vector2(480, 576)
var tile_size := 32.0
var view_scale := 1.0
var view_origin := Vector2.ZERO
var viewer_side := "player"
var remote_mode := false

var _flip := false
var _cfg: Dictionary = {}
var _moves: Dictionary = {}
var _creatures: Dictionary = {}
var _obstacles: Array[Rect2] = []   # 世界坐标
var _time := 0.0
var _world: Node2D
var _terrain: Node2D
var _units_layer: Node2D
var _fx: Node2D
var _pfx: Node2D
var _overlay: Node2D
var _flash_node: Node2D
var _views: Dictionary = {}         # unit_id -> UnitView
var _order: Array = []              # 复用的绘制顺序数组
var _ghosts: Array[Dictionary] = []
var _texts: Array[Dictionary] = []
var _cone := PackedVector2Array()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
# 绝招预警本地副本：id -> {data(世界坐标字典), time_left, sim_tl, seen, gone, gone_t}。
# sim 中消失（seen 后缺席）的条目标记 gone 并保留 1 秒不绘制：远程模式下快照可能先于 signature_resolved 事件到达。
var _tele: Dictionary = {}
# 远程投射物外推：id -> {pos(上次快照世界坐标), age}
var _proj_track: Dictionary = {}
var _aim: Dictionary = {}
var _aim_shape: Dictionary = {}     # 最近一次计算的绝招瞄准区域（世界坐标），供测试核对
var _shake_t := 0.0
var _shake_amp := 0.0
var _flash_t := 0.0
var _flash_color := Color.WHITE
var _min_text_px := 9999


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ensure_nodes() -> void:
	if _world != null:
		return
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	_terrain = TerrainRenderer.new()
	_terrain.name = "Terrain"
	_world.add_child(_terrain)
	_units_layer = Node2D.new()
	_units_layer.name = "Units"
	_units_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_units_layer.draw.connect(_draw_units)
	_world.add_child(_units_layer)
	_fx = EffectLayer.new()
	_fx.name = "Effects"
	_world.add_child(_fx)
	_pfx = EffectLayer.new()
	_pfx.name = "PixelEffects"
	_pfx.pixel = true
	_world.add_child(_pfx)
	_overlay = Node2D.new()
	_overlay.name = "Overlay"
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_flash_node = Node2D.new()
	_flash_node.name = "Flash"
	_flash_node.draw.connect(_draw_flash)
	add_child(_flash_node)
	_cone.resize(14)


# ---------------------------------------------------------------- 公开接口

func setup(p_sim, p_sprites) -> void:
	_ensure_nodes()
	sim = p_sim
	sprites = p_sprites if p_sprites != null else SpriteLibrary.new()
	_cfg = _config_dict()
	_moves = _cfg.get("moves", {})
	_creatures = _cfg.get("creatures", {})
	var arena: Dictionary = _cfg.get("arena", {})
	var size_arr: Array = arena.get("size", [480, 576])
	if size_arr.size() >= 2:
		arena_size = Vector2(float(size_arr[0]), float(size_arr[1]))
	tile_size = float(arena.get("tile", 32))
	_obstacles.clear()
	for o in arena.get("obstacles", []):
		if o is Dictionary:
			var r: Array = (o as Dictionary).get("rect", [])
			if r.size() >= 4:
				_obstacles.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
	_setup_terrain()
	_fx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_fx.clear()
	_pfx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_pfx.clear()
	_views.clear()
	_ghosts.clear()
	_texts.clear()
	_tele.clear()
	_proj_track.clear()
	_aim = {}
	_aim_shape = {}
	_shake_t = 0.0
	_flash_t = 0.0
	_time = 0.0
	_sync_units(0.0)
	_apply_layout()


func set_field_rect(rect: Rect2) -> void:
	field_rect = rect
	_apply_layout()


# viewer_side == "opponent"：整体绕战场中心旋转 180° 显示（本方永远在下方）
func set_viewer_side(side: String) -> void:
	var want := side == "opponent"
	viewer_side = "opponent" if want else "player"
	if want == _flip:
		return
	_flip = want
	_setup_terrain()
	# 已有画面状态全部换算到新显示坐标
	for uid in _views:
		var v = _views[uid]
		v.flip = _flip
		v.snap_to(arena_size - v.position)
		v.dir = (int(v.dir) + 4) % 8
	_ghosts.clear()
	_texts.clear()
	_fx.clear()
	_pfx.clear()
	_queue_all()


func is_flipped() -> bool:
	return _flip


# 远程镜像模式：单位显示位置指数逼近快照位置，投射物按 velocity 外推到下一个快照
func set_remote_mode(on: bool) -> void:
	remote_mode = on
	for uid in _views:
		_views[uid].remote = on
	_proj_track.clear()


func world_to_screen(p: Vector2) -> Vector2:
	return view_origin + to_display(p) * view_scale


func screen_to_world(p: Vector2) -> Vector2:
	return to_display((p - view_origin) / maxf(view_scale, 0.0001))


# 世界 ↔ 显示（翻转是对合变换，两个方向相同）
func to_display(p: Vector2) -> Vector2:
	return arena_size - p if _flip else p


func dir_to_display(v: Vector2) -> Vector2:
	return -v if _flip else v


# 当前战场在屏幕上的实际矩形（不含留边）
func get_arena_screen_rect() -> Rect2:
	return Rect2(view_origin, arena_size * view_scale)


# 拖拽瞄准预览：{} 清除；{kind, point(世界), unit_id, valid}，可选 arg（地形 id）、move_id（绝招，缺省取单位的绝招）
func set_aim_preview(preview: Dictionary) -> void:
	_aim = preview.duplicate()
	_aim_shape = {}
	if str(_aim.get("kind", "")) == "signature":
		_aim_shape = _compute_aim_shape(_aim)
	if _units_layer != null:
		_units_layer.queue_redraw()
		_overlay.queue_redraw()


func get_aim_preview() -> Dictionary:
	return _aim


# 绝招瞄准区域（世界坐标），与契约结算一致；没有预览或不是绝招时为 {}
func get_aim_shape() -> Dictionary:
	return _aim_shape


# 契约「绝招结算」的区域计算：circle 中心 = 目标点（距施放者超过 range 截到 range）；
# line 起点 = 施放者位置，方向指向目标点，长度 = range。目标点与施放者重合时方向取 fallback_dir。
static func signature_area(caster_pos: Vector2, point: Vector2, move: Dictionary, fallback_dir: Vector2 = Vector2.UP) -> Dictionary:
	var shape: String = str(move.get("shape", "circle"))
	var rng: float = float(move.get("range", 200.0))
	var to := point - caster_pos
	var dir := to.normalized() if to.length() > 0.001 else fallback_dir.normalized()
	var out := {"shape": shape, "origin": caster_pos, "direction": dir, "range": rng}
	if shape == "line":
		out["length"] = rng
		out["width"] = float(move.get("width", 48.0))
		out["center"] = caster_pos + dir * rng * 0.5
		out["radius"] = 0.0
	else:
		out["center"] = point if to.length() <= rng else caster_pos + dir * rng
		out["radius"] = float(move.get("radius", 64.0))
		out["length"] = 0.0
		out["width"] = 0.0
	return out


func get_unit_view(unit_id: String):
	return _views.get(unit_id)


# 单位当前显示位置（世界坐标，含远程插值）
func get_unit_display_position(unit_id: String) -> Vector2:
	var v = _views.get(unit_id)
	if v == null:
		var u = _unit(unit_id)
		return _vec(u.position) if u != null else Vector2.ZERO
	return to_display(v.position)


# 单位当前在屏幕上的脚底位置（HUD 用于拖拽目标判定）
func get_unit_screen_position(unit_id: String) -> Vector2:
	return world_to_screen(get_unit_display_position(unit_id))


# 投射物当前显示位置（世界坐标，远程模式含外推）；不存在时返回 null
func get_projectile_display_position(projectile_id: String):
	var projs = sim.get("projectiles") if sim != null else null
	if not (projs is Array):
		return null
	for p in projs:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == projectile_id:
			return _projectile_world_pos(p)
	return null


func get_terrain_renderer() -> Node2D:
	return _terrain


func get_effect_layer() -> Node2D:
	return _fx


func get_pixel_effect_layer() -> Node2D:
	return _pfx


func floating_text_count() -> int:
	return _texts.size()


# 正在显示的绝招预警 id
func get_telegraph_ids() -> Array:
	var out: Array = []
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			out.append(id)
	return out


func get_shake_strength() -> float:
	return _shake_amp * (_shake_t / SHAKE_LIFE) if _shake_t > 0.0 else 0.0


func get_flash_alpha() -> float:
	return FLASH_ALPHA * (_flash_t / FLASH_LIFE) if _flash_t > 0.0 else 0.0


# 自上次调用以来绘制过的最小屏幕字号（物理像素，测试用），调用后重置
func take_min_text_px() -> int:
	var v := _min_text_px
	_min_text_px = 9999
	return v


func handle_event(ev: Dictionary) -> void:
	if sim == null:
		return
	var t: String = str(ev.get("type", ""))
	match t:
		"unit_spawned":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				# 换回曾下场的单位时，视图缓存的是旧位置；以事件中的出生点为准
				if ev.has("position"):
					v.snap_to(to_display(_vec(ev["position"])))
				v.start_enter()
				_fx.spawn_beam(v.position, _side_color(v.side))
				_fx.spawn_ring(v.position, 8.0, 46.0, _side_color(v.side), 4.0, 0.45, 0.45)
		"attack_started":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.on_attack_started(str(ev.get("move_id", "")), str(ev.get("target_id", "")), float(ev.get("windup", 0.4)))
		"projectile_launched":
			var from: Vector2 = to_display(_vec(ev.get("from", Vector2.ZERO)))
			var col := _move_color(str(ev.get("move_id", "")))
			_fx.spawn_ring(from + Vector2(0, -BODY_HEIGHT), 4.0, 20.0, col, 3.0, 0.2)
		"projectile_ended":
			_on_projectile_ended(ev)
		"damage":
			_on_damage(ev)
		"heal":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and int(ev.get("amount", 0)) > 0:
				_spawn_text("+%d" % int(ev.get("amount", 0)), v.position + Vector2(14, -BODY_HEIGHT * 2.0), Color("7dff9a"), 30.0)
		"unit_fainted":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.start_faint()
				_fx.spawn_ring(v.position, 10.0, 44.0, Color(0.8, 0.75, 0.7), 4.0, 0.5, 0.45)
		"unit_swapped":
			_on_swapped(ev)
		"terrain_changed":
			var terrain: String = str(ev.get("terrain", "neutral"))
			var origin := arena_size * 0.5
			var active_id := _active_id(str(ev.get("by_side", "")))
			if active_id != "" and _views.has(active_id):
				origin = (_views[active_id]).position
			_terrain.set_terrain(terrain, true, origin)
			_fx.spawn_field_wave(origin, TERRAIN_COLORS.get(terrain, Color.WHITE), 0.9)
		"terrain_expired":
			_terrain.set_terrain(_sim_terrain(), true)
			_fx.spawn_field_wave(arena_size * 0.5, TERRAIN_COLORS["neutral"], 0.7)
		"card_played":
			_on_card_played(ev)
		"shield_applied":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.shield_left = float(ev.get("duration", 2.0))
				var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
				_pfx.spawn_frames(c, 78.0, _pfx.get_frames(SHIELD_VFX), SHIELD_COLOR, 0.45)
				_fx.spawn_ring(c, 10.0, 46.0, SHIELD_COLOR, 5.0, 0.4)
		"shield_expired":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and v.is_drawable():
				v.shield_left = 0.0
				_fx.spawn_ring(v.position + Vector2(0, -BODY_HEIGHT), 30.0, 44.0, Color(SHIELD_COLOR, 0.8), 3.0, 0.3)
		"signature_telegraph":
			_on_signature_telegraph(ev)
		"signature_resolved":
			_on_signature_resolved(ev)
		"signature_cancelled":
			_on_signature_cancelled(ev)
		_:
			pass


# ---------------------------------------------------------------- 内部：数据访问

func _config_dict() -> Dictionary:
	if sim == null:
		return {}
	var c = sim.get("config")
	if c is Dictionary:
		return c
	if c is Object and "data" in c:
		var d = c.data
		if d is Dictionary:
			return d
	return {}


func _sim_terrain() -> String:
	if sim == null:
		return "neutral"
	var t = sim.get("terrain")
	return str(t) if t != null else "neutral"


func _active_id(side: String) -> String:
	if sim == null or side == "":
		return ""
	var act = sim.get("active")
	if act is Dictionary:
		return str((act as Dictionary).get(side, ""))
	return ""


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


func _side_color(side: String) -> Color:
	return ALLY_COLOR if side == viewer_side else ENEMY_COLOR


func _move(move_id: String) -> Dictionary:
	var m = _moves.get(move_id)
	return m if m is Dictionary else {}


func _move_color(move_id: String) -> Color:
	var m := _move(move_id)
	return TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)


func _move_name(move_id: String) -> String:
	return str(_move(move_id).get("display_name", move_id)).to_upper()


func _unit(unit_id: String):
	if sim == null:
		return null
	var units = sim.get("units")
	if units is Dictionary:
		return (units as Dictionary).get(unit_id)
	return null


func _ensure_view(unit_id: String):
	if unit_id == "":
		return null
	if _views.has(unit_id):
		return _views[unit_id]
	var u = _unit(unit_id)
	if u == null:
		return null
	var v := UnitView.new()
	var creature: Dictionary = _creatures.get(str(u.creature_id), {})
	v.init_from_unit(u, sprites.get_for_creature(creature), _flip, arena_size)
	v.remote = remote_mode
	_views[unit_id] = v
	return v


func _setup_terrain() -> void:
	var disp: Array[Rect2] = []
	for r in _obstacles:
		disp.append(Rect2(arena_size - r.end, r.size) if _flip else r)
	var current: String = _sim_terrain()
	_terrain.setup(arena_size, tile_size, disp)
	_terrain.set_terrain(current, false)


# ---------------------------------------------------------------- 内部：布局与每帧

func _apply_layout() -> void:
	var sx := field_rect.size.x / maxf(arena_size.x, 1.0)
	var sy := field_rect.size.y / maxf(arena_size.y, 1.0)
	view_scale = maxf(0.01, minf(sx, sy))
	view_origin = field_rect.position + (field_rect.size - arena_size * view_scale) * 0.5
	_apply_world_transform()
	_queue_all()


func _apply_world_transform() -> void:
	if _world == null:
		return
	var off := _shake_offset()
	_world.position = view_origin + off
	_world.scale = Vector2(view_scale, view_scale)
	_overlay.position = off


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k := _shake_t / SHAKE_LIFE
	var amp := _shake_amp * k * view_scale / 1.5
	return Vector2(sin(_time * 91.0) * amp, cos(_time * 67.0) * amp * 0.7)


func _queue_all() -> void:
	queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
		_units_layer.queue_redraw()
		_flash_node.queue_redraw()


func _process(delta: float) -> void:
	if sim == null:
		return
	_time += delta
	_sync_units(delta)
	_sync_telegraphs(delta)
	_track_projectiles(delta)
	# 兜底：直接读 sim.terrain，漏掉事件时也能切换
	var t := _sim_terrain()
	if t != _terrain.get_terrain():
		_terrain.set_terrain(t, true)
	var i := 0
	while i < _ghosts.size():
		var g: Dictionary = _ghosts[i]
		g["t"] = float(g["t"]) + delta
		if float(g["t"]) >= GHOST_LIFE:
			_ghosts.remove_at(i)
		else:
			i += 1
	i = 0
	while i < _texts.size():
		var tx: Dictionary = _texts[i]
		tx["t"] = float(tx["t"]) + delta
		if float(tx["t"]) >= float(tx["life"]):
			_texts.remove_at(i)
		else:
			i += 1
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
	_apply_world_transform()
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta)
	_flash_node.queue_redraw()
	_units_layer.queue_redraw()
	_overlay.queue_redraw()


func _sync_units(delta: float) -> void:
	var units = sim.get("units")
	if not (units is Dictionary):
		return
	for uid in units:
		var u = units[uid]
		var on_field: bool = u.is_on_field()
		var v = _views.get(uid)
		if v == null:
			if not on_field:
				continue
			v = _ensure_view(str(uid))
			if v == null:
				continue
		v.update(delta, u)
		v.visible = on_field or (v.faint_time >= 0.0 and v.alive_view)


# sim.telegraphs 是权威；本地副本让倒计时在快照之间连续，并在结算事件时还能拿到区域形状
func _sync_telegraphs(delta: float) -> void:
	var present: Dictionary = {}
	var tgs = sim.get("telegraphs")
	if tgs is Array:
		for t in tgs:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			var id: String = str(td.get("id", ""))
			present[id] = true
			var tl: float = float(td.get("time_left", 0.0))
			if not _tele.has(id):
				_tele[id] = {"data": td.duplicate(), "time_left": tl, "sim_tl": tl, "seen": true, "gone": false, "gone_t": 0.0}
				continue
			var e: Dictionary = _tele[id]
			e["seen"] = true
			e["gone"] = false
			if not is_equal_approx(tl, float(e["sim_tl"])):
				e["sim_tl"] = tl
				e["time_left"] = tl
				e["data"] = td.duplicate()
			else:
				e["time_left"] = float(e["time_left"]) - delta
	for id in _tele.keys():
		var e: Dictionary = _tele[id]
		if present.has(id):
			continue
		e["time_left"] = float(e["time_left"]) - delta
		if bool(e["seen"]):
			e["gone"] = true
			e["gone_t"] = float(e["gone_t"]) + delta
			if float(e["gone_t"]) > 1.0:
				_tele.erase(id)
		elif float(e["time_left"]) < -0.4:
			_tele.erase(id)


func _track_projectiles(delta: float) -> void:
	if not remote_mode:
		return
	var projs = sim.get("projectiles")
	var present: Dictionary = {}
	if projs is Array:
		for p in projs:
			if not (p is Dictionary):
				continue
			var pd: Dictionary = p
			var id: String = str(pd.get("id", ""))
			present[id] = true
			var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
			var tr: Dictionary = _proj_track.get(id, {})
			if tr.is_empty() or not (tr["pos"] as Vector2).is_equal_approx(pos):
				_proj_track[id] = {"pos": pos, "age": 0.0}
			else:
				tr["age"] = float(tr["age"]) + delta
	for id in _proj_track.keys():
		if not present.has(id):
			_proj_track.erase(id)


func _projectile_world_pos(pd: Dictionary) -> Vector2:
	var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
	if not remote_mode:
		return pos
	var tr: Dictionary = _proj_track.get(str(pd.get("id", "")), {})
	if tr.is_empty():
		return pos
	var vel: Vector2 = _vec(pd.get("velocity", Vector2.ZERO))
	var age: float = minf(float(tr["age"]), EXTRAPOLATE_MAX)
	var step := vel * age
	if pd.has("travel_left"):
		var left: float = maxf(0.0, float(pd["travel_left"]))
		if step.length() > left:
			step = step.normalized() * left
	return pos + step


# ---------------------------------------------------------------- 事件细节

func _on_projectile_ended(ev: Dictionary) -> void:
	var pos: Vector2 = to_display(_vec(ev.get("position", Vector2.ZERO))) + Vector2(0, -BODY_HEIGHT)
	var reason: String = str(ev.get("reason", "unit" if bool(ev.get("hit", false)) else "range"))
	var col := _move_color(str(ev.get("move_id", "")))
	match reason:
		"unit":
			_fx.spawn_sparks(pos, col, 8, 30.0, 0.28)
		"obstacle", "bounds":
			# 撞墙：碎屑 + 扁圆尘环
			_fx.spawn_sparks(pos, Color(0.85, 0.8, 0.7), 6, 22.0, 0.25)
			_fx.spawn_ring(pos + Vector2(0, BODY_HEIGHT * 0.6), 4.0, 22.0, Color(0.85, 0.8, 0.7), 3.0, 0.3, 0.5)
		_:
			# 射程耗尽：淡出小环
			_fx.spawn_ring(pos, 4.0, 16.0, Color(col, 0.7), 2.0, 0.3)


func _on_damage(ev: Dictionary) -> void:
	var target_id: String = str(ev.get("target_id", ""))
	var v = _ensure_view(target_id)
	if v == null:
		return
	v.on_damaged()
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var hit_pos: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	var kind: String = str(m.get("kind", ""))
	if kind == "melee":
		var src = _views.get(str(ev.get("source_id", "")))
		var ang := 0.0
		if src != null:
			ang = (v.position - src.position).angle()
		_fx.spawn_particle(str(m.get("vfx", "")), hit_pos, ang, MELEE_VFX_SIZE, col)
	elif kind != "signature":
		_fx.spawn_ring(hit_pos, 6.0, 34.0, col, 4.0, 0.3)
	if v.shield_left > 0.0:
		_fx.spawn_ring(hit_pos, 26.0, 34.0, SHIELD_COLOR, 4.0, 0.25)
	var eff: float = float(ev.get("effectiveness", 1.0))
	var amount: int = int(ev.get("amount", 0))
	var base: Vector2 = v.position + Vector2(0, -BODY_HEIGHT * 2.2)
	var big := 1.25 if kind == "signature" else 1.0
	if eff > 1.01:
		_spawn_text(str(amount), base, Color("ffb22e"), 54.0 * big)
		_spawn_text("SUPER!", base + Vector2(0, -26), Color("ffe08a"), 28.0)
	elif eff < 0.99:
		_spawn_text(str(amount), base, Color("c3ccd2"), 32.0 * big)
		_spawn_text("RESIST", base + Vector2(0, -20), Color("c3ccd2"), 22.0)
	else:
		_spawn_text(str(amount), base, Color.WHITE, 42.0 * big)
	# 场地加成：飘字下方小字提示
	var tm: float = float(ev.get("terrain_multiplier", 1.0))
	if tm > 1.01:
		_spawn_text("FIELD+", base + Vector2(0, 14), TERRAIN_COLORS.get(_sim_terrain(), Color.WHITE), 22.0)
	elif tm < 0.99:
		_spawn_text("FIELD-", base + Vector2(0, 14), Color("c3ccd2"), 22.0)


func _on_swapped(ev: Dictionary) -> void:
	var side: String = str(ev.get("side", ""))
	var col := _side_color(side)
	var out = _views.get(str(ev.get("out_id", "")))
	if out != null and out.is_drawable() and out.faint_time < 0.0:
		var tex: Texture2D = out.current_texture()
		if tex != null:
			_ghosts.append({"tex": tex, "rect": out.sprite_rect(tex), "t": 0.0, "color": col})
		_fx.spawn_beam(out.position, col, 0.4)
		out.visible = false
		out.shield_left = 0.0
	# 入场表现由随后的 unit_spawned 统一处理（带出生点坐标），这里只确保视图存在
	_ensure_view(str(ev.get("in_id", "")))


func _on_card_played(ev: Dictionary) -> void:
	var kind: String = str(ev.get("kind", ""))
	if kind != "shield" and kind != "terrain":
		return   # 换人 / 绝招由 unit_swapped / signature_telegraph 演出
	var side: String = str(ev.get("side", ""))
	var actor = _views.get(_active_id(side))
	if actor == null:
		return
	var def: Dictionary = (_cfg.get("cards", {}) as Dictionary).get(str(ev.get("def_id", "")), {})
	var label: String = str(def.get("display_name", kind)).to_upper()
	var col: Color = SHIELD_COLOR if kind == "shield" else TERRAIN_COLORS.get(str(ev.get("arg", "")), Color.WHITE)
	_spawn_text(label, actor.position + Vector2(0, -BODY_HEIGHT * 3.4), col, 30.0, 1.2)


func _on_signature_telegraph(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	if id != "" and not _tele.has(id):
		var data := ev.duplicate()
		data["id"] = id
		var w: float = float(ev.get("windup", 1.0))
		data["time_left"] = w
		_tele[id] = {"data": data, "time_left": w, "sim_tl": w, "seen": false, "gone": false, "gone_t": 0.0}
	var v = _views.get(str(ev.get("unit_id", "")))
	if v != null:
		var col := _move_color(str(ev.get("move_id", "")))
		_fx.spawn_ring(v.position, 6.0, 60.0, col, 6.0, 0.5, 0.45)
		_fx.spawn_beam(v.position, col, 0.5)


func _on_signature_resolved(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var col := _move_color(move_id)
	var frames: Dictionary = _pfx.get_frames(str(m.get("vfx", "")))
	var entry: Dictionary = _tele.get(id, {})
	var focus := arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var length: float = float(d.get("length", m.get("range", 200.0)))
			_pfx.spawn_signature_line(o + Vector2(0, -BODY_HEIGHT * 0.6), dir, length, float(d.get("width", 48.0)), col, frames)
			focus = o + dir * length * 0.5
		else:
			focus = to_display(_vec(d.get("center", Vector2.ZERO)))
			_pfx.spawn_signature_circle(focus, float(d.get("radius", 64.0)), col, frames)
		_tele.erase(id)
	else:
		var caster = _views.get(str(ev.get("unit_id", "")))
		if caster != null:
			focus = caster.position
		_fx.spawn_ring(focus, 10.0, 90.0, col, 8.0, 0.5)
	_spawn_text(_move_name(move_id) + "!", focus + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
	var hits: Array = ev.get("hit_ids", [])
	if hits.is_empty():
		_spawn_text("MISS", focus + Vector2(0, -6), Color("c3ccd2"), 30.0, BIG_TEXT_LIFE)
	_shake_t = SHAKE_LIFE
	_shake_amp = SHAKE_AMP * (1.0 if not hits.is_empty() else 0.6)
	_flash_t = FLASH_LIFE
	_flash_color = col.lightened(0.6)


func _on_signature_cancelled(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var entry: Dictionary = _tele.get(id, {})
	var pts := PackedVector2Array()
	var center := arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var n := Vector2(-dir.y, dir.x)
			var length: float = float(d.get("length", 200.0))
			var hw: float = float(d.get("width", 48.0)) * 0.5
			for k in 9:
				var along := length * float(k) / 8.0
				pts.append(o + dir * along + n * hw)
				pts.append(o + dir * along - n * hw)
			center = o + dir * length * 0.5
		else:
			center = to_display(_vec(d.get("center", Vector2.ZERO)))
			var r: float = float(d.get("radius", 64.0))
			for k in 16:
				var a := TAU * float(k) / 16.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		_tele.erase(id)
		_fx.spawn_shards(pts, center, Color("9aa4ab"), 0.65)
	var caster = _views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = caster.position + Vector2(0, -BODY_HEIGHT * 3.0) if caster != null else center
	_spawn_text("CANCELLED", at, Color("c3ccd2"), 34.0, 1.1)
	if caster != null:
		_fx.spawn_sparks(caster.position + Vector2(0, -BODY_HEIGHT), Color("9aa4ab"), 10, 34.0, 0.4)


func _spawn_text(text: String, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE) -> void:
	if _texts.size() >= MAX_TEXTS:
		_texts.remove_at(0)
	# 同一位置连续飘字时横向错开，避免重叠
	var jitter := float((_texts.size() * 7) % 5 - 2) * 4.0
	_texts.append({"text": text, "pos": display_pos + Vector2(jitter, 0), "t": 0.0, "color": color, "size": size, "life": life})


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(field_rect, MARGIN_COLOR)
	var ar := get_arena_screen_rect()
	draw_rect(Rect2(ar.position + Vector2(0, 6), ar.size), Color(0, 0, 0, 0.35))


func _draw_units() -> void:
	if sim == null:
		return
	var ci := _units_layer
	# 0. 地形预览（拖拽地形牌）：全场色调
	if str(_aim.get("kind", "")) == "terrain":
		_draw_terrain_preview(ci)
	# 1. 绝招预警区域（最底层，单位画在上面）
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			_draw_signature_telegraph(ci, _tele[id])
	# 2. 地面层：前摇范围 / 瞄准线、目标标记、施法光环
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			continue
		if str(v.state) == "channeling":
			_draw_channel_aura(ci, v)
		var wp: float = v.windup_progress()
		if wp >= 0.0:
			_draw_attack_windup(ci, v, wp)
		elif v.target_id != "" and _views.has(v.target_id):
			var tv = _views[v.target_id]
			if tv.visible and tv.faint_time < 0.0:
				_draw_target_mark(ci, tv.position, _side_color(v.side), 0.55)
	# 3. 瞄准预览（绝招区域 / 单位高亮）
	_draw_aim_preview(ci)
	# 4. 阴影与阵营底圈
	_order.clear()
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable():
			v.draw_ground(ci, _side_color(v.side))
			_order.append(v)
	# 5. 精灵按 y 排序（单位很少，插入排序无分配）
	for a in range(1, _order.size()):
		var item = _order[a]
		var b := a - 1
		while b >= 0 and (_order[b]).position.y > item.position.y:
			_order[b + 1] = _order[b]
			b -= 1
		_order[b + 1] = item
	for v in _order:
		v.draw_sprite(ci, _time)
	# 6. 换下单位的残影：收缩、闪白、淡出
	for g in _ghosts:
		var p: float = float(g["t"]) / GHOST_LIFE
		var r: Rect2 = g["rect"]
		var sc := 1.0 - p * 0.8
		var c := r.get_center()
		var sz := Vector2(r.size.x * sc, r.size.y * (1.0 + p * 0.3) * sc)
		ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5 + Vector2(0, -p * 30.0), sz), false, Color(4, 4, 4, 1.0 - p))
	# 7. 护盾气泡
	for v in _order:
		if v.shield_left > 0.0 and v.faint_time < 0.0:
			_draw_shield_bubble(ci, v)
	# 8. 投射物
	_draw_projectiles(ci)
	# 9. HP 条
	for v in _order:
		v.draw_hp_bar(ci, _side_color(v.side))


func _telegraph_colors(side: String) -> Array[Color]:
	if side == viewer_side:
		return [ALLY_TELEGRAPH, ALLY_TELEGRAPH_EDGE]
	return [ENEMY_TELEGRAPH, ENEMY_TELEGRAPH_EDGE]


# 绝招预警：区域填充随前摇加深；外圈从 1.6 倍收缩到区域边界（倒计时）；边框闪烁频率随剩余时间加快。
# 对方预警用红 / 黄警示色并加旋转虚线与行进箭头，本方用青色。
func _draw_signature_telegraph(ci: CanvasItem, entry: Dictionary) -> void:
	var d: Dictionary = entry["data"]
	var windup: float = maxf(0.05, float(d.get("windup", 1.0)))
	var tl: float = clampf(float(entry["time_left"]), 0.0, windup)
	var progress := 1.0 - tl / windup
	var cols := _telegraph_colors(str(d.get("side", "")))
	var base: Color = cols[0]
	var edge: Color = cols[1]
	var enemy := str(d.get("side", "")) != viewer_side
	var blink_hz := lerpf(3.0, 12.0, progress)
	var blink := sin(_time * TAU * blink_hz) > 0.0
	var edge_col := edge if blink else base
	if str(d.get("shape", "circle")) == "line":
		var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
		var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
		var n := Vector2(-dir.y, dir.x)
		var length: float = float(d.get("length", 200.0))
		var w: float = float(d.get("width", 48.0))
		if enemy:
			_fill_rect_dir(ci, o, dir, length, w, Color(0.1, 0.0, 0.02, 0.28))
		_fill_rect_dir(ci, o, dir, length, w, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		_fill_rect_dir(ci, o, dir, length * progress, w, Color(base, 0.4 if enemy else 0.32))
		# 收缩边：从 1.7 倍宽收到区域宽度
		var ww := w * (1.0 + 0.7 * (1.0 - progress))
		for s in [-1.0, 1.0]:
			ci.draw_line(o + n * ww * 0.5 * s, o + dir * length + n * ww * 0.5 * s, Color(base, 0.55), 2.0)
			ci.draw_line(o + n * w * 0.5 * s, o + dir * length + n * w * 0.5 * s, edge_col, 4.0)
		ci.draw_line(o + dir * length + n * w * 0.5, o + dir * length - n * w * 0.5, edge_col, 4.0)
		if enemy:
			# 行进箭头：沿方向流动的 V 形
			var spacing := 46.0
			var off := fmod(_time * 140.0, spacing)
			var k := 0
			while k * spacing + off < length - 10.0:
				var c := o + dir * (float(k) * spacing + off)
				var hw := w * 0.28
				ci.draw_polyline(PackedVector2Array([c - dir * 10.0 + n * hw, c + dir * 4.0, c - dir * 10.0 - n * hw]), Color(edge, 0.85), 4.0)
				k += 1
	else:
		var c := to_display(_vec(d.get("center", Vector2.ZERO)))
		var r: float = float(d.get("radius", 64.0))
		if enemy:
			ci.draw_circle(c, r, Color(0.1, 0.0, 0.02, 0.28))
		ci.draw_circle(c, r, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		ci.draw_circle(c, r * progress, Color(base, 0.4 if enemy else 0.3))
		ci.draw_arc(c, r * (1.0 + 0.6 * (1.0 - progress)), 0.0, TAU, 48, Color(base, 0.6), 3.0, true)
		ci.draw_arc(c, r, 0.0, TAU, 48, edge_col, 4.0, true)
		if enemy:
			var segs := 12
			var spin := _time * 1.6
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(c, r + 9.0, a0, a0 + TAU / float(segs) * 0.5, 6, Color(edge, 0.9), 3.0, true)
			# 中心警示符号
			ci.draw_line(c + Vector2(0, -14), c + Vector2(0, 4), Color(edge, 0.9), 5.0)
			ci.draw_circle(c + Vector2(0, 11), 3.0, Color(edge, 0.9))
		# 施放者到区域中心的连线
		var caster = _views.get(str(d.get("unit_id", "")))
		if caster != null:
			ci.draw_dashed_line(caster.position, c, Color(base, 0.6), 2.0, 8.0)


func _fill_rect_dir(ci: CanvasItem, o: Vector2, dir: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5:
		return
	var n := Vector2(-dir.y, dir.x) * width * 0.5
	_quad[0] = o + n
	_quad[1] = o + dir * length + n
	_quad[2] = o + dir * length - n
	_quad[3] = o - n
	ci.draw_colored_polygon(_quad, col)


func _draw_channel_aura(ci: CanvasItem, v) -> void:
	var m := _move(_channel_move(str(v.unit_id)))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var pulse := 0.5 + 0.5 * sin(_time * 14.0)
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	ci.draw_arc(Vector2.ZERO, v.radius + 10.0 + pulse * 6.0, 0.0, TAU, 32, Color(col, 0.9), 4.0, true)
	ci.draw_circle(Vector2.ZERO, v.radius + 6.0, Color(col, 0.18 + 0.12 * pulse))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# 上升的能量线
	for k in 4:
		var ph := fmod(_time * 1.8 + float(k) * 0.25, 1.0)
		var x: float = v.position.x + (float(k) - 1.5) * 10.0
		var y0: float = v.position.y - ph * 56.0
		ci.draw_line(Vector2(x, y0), Vector2(x, y0 - 10.0), Color(col.lightened(0.3), 1.0 - ph), 3.0)


func _channel_move(unit_id: String) -> String:
	for id in _tele:
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if str(d.get("unit_id", "")) == unit_id:
			return str(d.get("move_id", ""))
	var u = _unit(unit_id)
	if u != null:
		var sm = u.get("signature_move_id")
		if sm != null:
			return str(sm)
	return ""


func _draw_shield_bubble(ci: CanvasItem, v) -> void:
	var a: float = v.current_alpha()
	if v.shield_left < 0.6 and int(_time * 10.0) % 2 == 0:
		a *= 0.4
	var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	var r := 32.0 + sin(_time * 4.0) * 1.5
	ci.draw_circle(c, r, Color(SHIELD_COLOR, 0.16 * a))
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR, 0.85 * a), 3.0, true)
	ci.draw_arc(c, r - 6.0, PI * 1.1, PI * 1.45, 10, Color(1, 1, 1, 0.8 * a), 3.0, true)
	var sweep := fmod(_time * 2.2, TAU)
	ci.draw_arc(c, r + 3.0, sweep, sweep + 0.6, 8, Color(1, 1, 1, 0.5 * a), 2.0, true)


func _draw_terrain_preview(ci: CanvasItem) -> void:
	var valid := bool(_aim.get("valid", true))
	var col: Color = TERRAIN_COLORS.get(str(_aim.get("arg", "")), Color.WHITE) if valid else INVALID_COLOR
	var pulse := 0.5 + 0.5 * sin(_time * 6.0)
	ci.draw_rect(Rect2(Vector2.ZERO, arena_size), Color(col, (0.18 if valid else 0.1) + 0.08 * pulse))
	ci.draw_rect(Rect2(Vector2.ZERO, arena_size).grow(-4.0), Color(col, 0.9), false, 6.0)
	if _aim.get("point") is Vector2:
		var p := to_display(_aim["point"])
		for k in 3:
			var ph := fmod(_time * 0.9 + float(k) / 3.0, 1.0)
			ci.draw_arc(p, 20.0 + ph * 160.0, 0.0, TAU, 40, Color(col, 0.7 * (1.0 - ph)), 4.0, true)


func _compute_aim_shape(preview: Dictionary) -> Dictionary:
	if not (preview.get("point") is Vector2):
		return {}
	var uid: String = str(preview.get("unit_id", ""))
	var u = _unit(uid)
	if u == null:
		return {}
	var move_id: String = str(preview.get("move_id", ""))
	if move_id == "":
		var sm = u.get("signature_move_id")
		move_id = str(sm) if sm != null else ""
	if move_id == "":
		var cr: Dictionary = _creatures.get(str(u.creature_id), {})
		move_id = str(cr.get("signature", ""))
	var m := _move(move_id)
	if m.is_empty():
		return {}
	var shape := signature_area(_vec(u.position), preview["point"], m, _vec(u.facing))
	shape["move_id"] = move_id
	shape["unit_id"] = uid
	return shape


func _draw_aim_preview(ci: CanvasItem) -> void:
	if _aim.is_empty():
		return
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	match kind:
		"signature":
			_aim_shape = _compute_aim_shape(_aim)   # 施放者在移动：每帧按当前位置重算
			if _aim_shape.is_empty():
				return
			var col: Color = AIM_COLOR if valid else INVALID_COLOR
			var origin := to_display(_aim_shape["origin"])
			var dir := dir_to_display(_aim_shape["direction"])
			var aim_pt := to_display(_aim["point"])
			# 射程圈（虚线）
			var rng: float = float(_aim_shape["range"])
			var dashes := 36
			var bounds := Rect2(Vector2.ZERO, arena_size).grow(-2.0)
			for k in dashes:
				if k % 2 == 0:
					var a0 := TAU * float(k) / float(dashes)
					var a1 := a0 + TAU / float(dashes)
					# 只画落在战场内的虚线段（World 层不裁剪）
					if bounds.has_point(origin + Vector2(cos(a0), sin(a0)) * rng) and bounds.has_point(origin + Vector2(cos(a1), sin(a1)) * rng):
						ci.draw_arc(origin, rng, a0, a1, 4, Color(col, 0.45), 2.0, true)
			if str(_aim_shape["shape"]) == "line":
				var length: float = float(_aim_shape["length"])
				var w: float = float(_aim_shape["width"])
				var n := Vector2(-dir.y, dir.x)
				_fill_rect_dir(ci, origin, dir, length, w, Color(col, 0.26))
				for s in [-1.0, 1.0]:
					ci.draw_line(origin + n * w * 0.5 * s, origin + dir * length + n * w * 0.5 * s, Color(col, 0.95), 4.0)
				ci.draw_line(origin + dir * length + n * w * 0.5, origin + dir * length - n * w * 0.5, Color(col, 0.95), 4.0)
			else:
				var c := to_display(_aim_shape["center"])
				var r: float = float(_aim_shape["radius"])
				ci.draw_circle(c, r, Color(col, 0.26))
				ci.draw_arc(c, r, 0.0, TAU, 48, Color(col, 0.95), 4.0, true)
				ci.draw_dashed_line(origin, c, Color(col, 0.7), 2.0, 8.0)
			_draw_reticle(ci, aim_pt + Vector2(0, BODY_HEIGHT * 0.6), col, 0.5)
		"swap", "shield":
			var col2: Color = (Color("c4a5e5") if kind == "swap" else SHIELD_COLOR) if valid else INVALID_COLOR
			var target_id: String = str(_aim.get("unit_id", ""))
			if kind == "swap" or not _views.has(target_id):
				target_id = _active_id(viewer_side)
			var v = _views.get(target_id)
			if v == null or not v.visible:
				return
			var c2: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
			var spin := _time * 3.0
			ci.draw_circle(c2, 40.0, Color(col2, 0.18))
			for k in 2:
				var a := spin + PI * float(k)
				ci.draw_arc(c2, 40.0, a, a + PI * 0.7, 12, Color(col2, 0.95), 5.0, true)
				var tip := c2 + Vector2(cos(a + PI * 0.7), sin(a + PI * 0.7)) * 40.0
				ci.draw_circle(tip, 5.0, Color(col2, 0.95))
			_draw_target_mark(ci, v.position, col2, 0.95)


func _draw_attack_windup(ci: CanvasItem, v, progress: float) -> void:
	var m: Dictionary = _move(str(v.windup_move_id))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var tv = _views.get(v.windup_target_id)
	var origin: Vector2 = v.position
	var target: Vector2 = tv.position if tv != null else origin + SpriteLibrary.dir_vector(v.dir) * 80.0
	var dirv := target - origin
	if dirv.length_squared() < 1.0:
		dirv = SpriteLibrary.dir_vector(v.dir)
	dirv = dirv.normalized()
	var rng: float = float(m.get("range", 44.0))
	if str(m.get("kind", "melee")) == "melee":
		# 近战：扇形范围，内圈随前摇填满
		var reach: float = rng + v.radius
		var half := deg_to_rad(42.0)
		var base_ang := dirv.angle()
		_fill_cone(ci, origin, base_ang, half, reach, Color(col, 0.16 + 0.12 * progress))
		_fill_cone(ci, origin, base_ang, half, reach * progress, Color(col, 0.30))
		ci.draw_arc(origin, reach, base_ang - half, base_ang + half, 12, Color(col, 0.85), 2.5, true)
	else:
		# 远程（非追踪）：直线瞄准线指向发射瞬间的目标位置；射程弧淡显
		var start: Vector2 = origin + dirv * (v.radius + 4.0)
		var end := target
		var w := 2.0 + 2.0 * progress
		ci.draw_dashed_line(start, end, Color(col, 0.45 + 0.45 * progress), w, 8.0)
		ci.draw_arc(origin, rng, dirv.angle() - 0.35, dirv.angle() + 0.35, 10, Color(col, 0.35), 2.0, true)
		_draw_reticle(ci, target, col, progress)


func _fill_cone(ci: CanvasItem, origin: Vector2, base_ang: float, half: float, reach: float, col: Color) -> void:
	if reach <= 1.0:
		return
	var n := _cone.size()
	_cone[0] = origin
	for k in range(1, n):
		var a := base_ang - half + 2.0 * half * float(k - 1) / float(n - 2)
		_cone[k] = origin + Vector2(cos(a), sin(a)) * reach
	ci.draw_colored_polygon(_cone, col)


func _draw_reticle(ci: CanvasItem, pos: Vector2, col: Color, progress: float) -> void:
	var r := 30.0 - 10.0 * progress
	var spin := _time * 3.0
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.6)
	for k in 4:
		var a := spin + float(k) * PI * 0.5
		ci.draw_arc(c, r, a - 0.4, a + 0.4, 6, Color(col, 0.9), 3.0, true)
	ci.draw_circle(c, 3.0, Color(col, 0.9))


# 目标标记：四角括号，轻微呼吸
func _draw_target_mark(ci: CanvasItem, pos: Vector2, col: Color, alpha: float) -> void:
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.8)
	var h := 30.0 + sin(_time * 5.0) * 2.0
	var l := 9.0
	var cc := Color(col, alpha)
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sy := -1.0 if k < 2 else 1.0
		var corner: Vector2 = c + Vector2(h * sx, h * sy)
		ci.draw_line(corner, corner - Vector2(l * sx, 0), cc, 3.0)
		ci.draw_line(corner, corner - Vector2(0, l * sy), cc, 3.0)


func _draw_projectiles(ci: CanvasItem) -> void:
	var projs = sim.get("projectiles")
	if not (projs is Array):
		return
	for p in projs:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var pos: Vector2 = to_display(_projectile_world_pos(pd)) + Vector2(0, -BODY_HEIGHT)
		var vel: Vector2 = dir_to_display(_vec(pd.get("velocity", Vector2.RIGHT)))
		var m := _move(str(pd.get("move_id", "")))
		var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
		# 地面投影 + 发光底 + 运动拖尾（非追踪，拖尾即飞行方向）
		ci.draw_set_transform(pos + Vector2(0, BODY_HEIGHT), 0.0, Vector2(1.0, 0.4))
		ci.draw_circle(Vector2.ZERO, 9.0, Color(0, 0, 0, 0.25))
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		if vel.length_squared() > 1.0:
			var back := -vel.normalized()
			ci.draw_line(pos, pos + back * 26.0, Color(col, 0.35), 8.0)
			ci.draw_line(pos, pos + back * 14.0, Color(col.lightened(0.4), 0.6), 4.0)
		ci.draw_circle(pos, 13.0, Color(col, 0.28))
		var info: Dictionary = _fx.get_frames(str(m.get("vfx", "")))
		if info.is_empty():
			ci.draw_circle(pos, 7.0, col)
			ci.draw_circle(pos, 3.0, Color.WHITE)
			continue
		var regions: Array[Rect2] = info["regions"]
		var seed_offset := float(str(pd.get("id", "")).hash() % 7) * 0.05
		var idx := int((_time + seed_offset) * PROJECTILE_FPS) % regions.size()
		var s := PROJECTILE_SIZE
		ci.draw_set_transform(pos, vel.angle(), Vector2.ONE)
		ci.draw_texture_rect_region(info["tex"], Rect2(-s * 0.5, -s * 0.5, s, s), regions[idx])
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _disp_to_screen(p: Vector2) -> Vector2:
	return view_origin + p * view_scale


func _draw_overlay() -> void:
	var font: Font = ThemeDB.fallback_font
	var k := view_scale / 1.5    # 文本随战场缩放（基准 720 宽 ≈ 1.5）
	# 施放者头顶：招式名 + 倒计时（对方红底）
	for id in _tele:
		var e: Dictionary = _tele[id]
		if bool(e["gone"]):
			continue
		var d: Dictionary = e["data"]
		var v = _views.get(str(d.get("unit_id", "")))
		if v == null or not v.visible:
			continue
		var enemy := str(d.get("side", "")) != viewer_side
		var label := "%s %.1f" % [_move_name(str(d.get("move_id", ""))), maxf(0.0, float(e["time_left"]))]
		var sp := _disp_to_screen(v.position + Vector2(0, -78.0))
		var bg := Color(0.55, 0.05, 0.05, 0.9) if enemy else Color(0.03, 0.2, 0.3, 0.9)
		var fg := Color("ffe14d") if enemy else Color("e8fbff")
		_draw_pill(font, sp, label, maxi(MIN_TEXT_PX, roundi(26.0 * k)), bg, fg, enemy)
	# 瞄准标签
	if not _aim.is_empty():
		_draw_aim_label(font, k)
	for tx in _texts:
		var t: float = float(tx["t"])
		var life: float = float(tx["life"])
		var p := t / life
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.12)
		var size_px: int = maxi(MIN_TEXT_PX, roundi(float(tx["size"]) * k * pop))
		var rise := TEXT_RISE * k * (1.0 - (1.0 - p) * (1.0 - p))
		var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
		var text: String = tx["text"]
		var sp2 := _disp_to_screen(tx["pos"]) - Vector2(0, rise)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var at := Vector2(sp2.x - w * 0.5, sp2.y)
		var col: Color = tx["color"]
		_note_text(size_px)
		_overlay.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, maxi(4, size_px / 5), Color(0.05, 0.07, 0.1, a))
		_overlay.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(col, a))


func _draw_aim_label(font: Font, k: float) -> void:
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	var text := ""
	var at := Vector2.ZERO
	match kind:
		"swap":
			var tu = _unit(str(_aim.get("unit_id", "")))
			text = "SWAP IN %s" % (str(tu.display_name).to_upper() if tu != null else "?")
			var v = _views.get(_active_id(viewer_side))
			if v == null:
				return
			at = _disp_to_screen(v.position + Vector2(0, -84.0))
		"shield":
			text = "SHIELD"
			var v2 = _views.get(str(_aim.get("unit_id", "")))
			if v2 == null:
				v2 = _views.get(_active_id(viewer_side))
			if v2 == null:
				return
			at = _disp_to_screen(v2.position + Vector2(0, -84.0))
		"signature":
			if _aim_shape.is_empty() or not (_aim.get("point") is Vector2):
				return
			text = _move_name(str(_aim_shape.get("move_id", "")))
			at = _disp_to_screen(to_display(_aim["point"]) + Vector2(0, -56.0))
		"terrain":
			var tdef: Dictionary = (_cfg.get("terrains", {}) as Dictionary).get(str(_aim.get("arg", "")), {})
			text = "%s FIELD" % str(tdef.get("display_name", "FIELD")).to_upper()
			at = _disp_to_screen(Vector2(arena_size.x * 0.5, 44.0))
	if text == "":
		return
	if not valid:
		var reason: String = str(_aim.get("reason_text", ""))
		text = text + (" - %s" % reason if reason != "" else " - NO TARGET")
	var bg := Color(0.5, 0.05, 0.05, 0.9) if not valid else Color(0.08, 0.1, 0.14, 0.88)
	var fg := Color.WHITE if not valid else AIM_COLOR
	_draw_pill(font, at, text, maxi(MIN_TEXT_PX, roundi(26.0 * k)), bg, fg, false)


func _draw_pill(font: Font, center: Vector2, text: String, size_px: int, bg: Color, fg: Color, blink_edge: bool) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var h := float(size_px) * 1.45
	var r := Rect2(center.x - w * 0.5 - h * 0.4, center.y - h * 0.5, w + h * 0.8, h)
	_overlay.draw_rect(r, bg)
	var edge := fg if (not blink_edge or int(_time * 8.0) % 2 == 0) else Color(fg, 0.3)
	_overlay.draw_rect(r, edge, false, maxf(1.5, float(size_px) * 0.1))
	_note_text(size_px)
	_overlay.draw_string(font, Vector2(center.x - w * 0.5, center.y + float(size_px) * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, fg)


func _note_text(px: int) -> void:
	_min_text_px = mini(_min_text_px, px)


func _draw_flash() -> void:
	# 对方绝招预警期间：战场边框红色脉冲（不遮挡战场内部）
	if has_enemy_telegraph():
		var pulse := 0.5 + 0.5 * sin(_time * 14.0)
		var ar := get_arena_screen_rect()
		var wpx := maxf(3.0, 6.0 * view_scale / 1.5)
		_flash_node.draw_rect(ar.grow(-wpx * 0.5), Color(ENEMY_TELEGRAPH, 0.35 + 0.5 * pulse), false, wpx)
	if _flash_t <= 0.0:
		return
	var a := get_flash_alpha()
	_flash_node.draw_rect(field_rect, Color(_flash_color, a))


func has_enemy_telegraph() -> bool:
	for id in _tele:
		if bool((_tele[id] as Dictionary)["gone"]):
			continue
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if str(d.get("side", "")) != viewer_side:
			return true
	return false
