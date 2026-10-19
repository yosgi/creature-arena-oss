extends Node2D

# 战场画面：把 480×576 世界等比缩放居中进 HUD 给出的战场矩形（四周深色留边），
# 每帧读 sim 状态绘制地形、单位、投射物，并消费事件触发一次性反馈。
#
# 节点结构（全部在 setup 前自动创建）：
#   ArenaView (本节点，屏幕坐标；_draw 画留边)
#   ├─ World (Node2D，position/scale = 世界→屏幕变换)
#   │   ├─ Terrain (terrain_renderer.gd，nearest)
#   │   ├─ Units (目标标记/前摇范围、阴影、精灵、投射物、HP 条，nearest)
#   │   └─ Effects (effect_layer.gd，linear)
#   └─ Overlay (屏幕坐标：伤害飘字)
#
# 公开接口（见 docs/battle_contract.md）：setup(sim, sprites)、set_field_rect(rect)、
# world_to_screen(p)、handle_event(ev)。sim 按鸭子类型访问契约中的公开字段。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")

const MARGIN_COLOR := Color("0d151c")
const PLAYER_COLOR := Color("4fc3f7")
const OPPONENT_COLOR := Color("ff6b5e")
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
const PROJECTILE_SIZE := 40.0       # 投射物显示边长（世界单位）
const PROJECTILE_FPS := 14.0
const MELEE_VFX_SIZE := 78.0
const BODY_HEIGHT := 22.0           # 身体中心相对脚底的高度，用于特效/飘字定位
const TEXT_LIFE := 0.95
const TEXT_RISE := 46.0             # 飘字上升距离（基准像素）
const MAX_TEXTS := 24
const GHOST_LIFE := 0.4

var sim = null
var sprites = null                  # SpriteLibrary 实例
var field_rect := Rect2(0, 166, 720, 868)
var arena_size := Vector2(480, 576)
var tile_size := 32.0
var view_scale := 1.0
var view_origin := Vector2.ZERO

var _cfg: Dictionary = {}
var _moves: Dictionary = {}
var _creatures: Dictionary = {}
var _time := 0.0
var _world: Node2D
var _terrain: Node2D
var _units_layer: Node2D
var _fx: Node2D
var _overlay: Node2D
var _views: Dictionary = {}         # unit_id -> UnitView
var _order: Array = []              # 复用的绘制顺序数组
var _ghosts: Array[Dictionary] = []
var _texts: Array[Dictionary] = []
var _strip_cache: Dictionary = {}   # vfx path -> {tex, regions, frame} 或 {}（缺失）
var _cone := PackedVector2Array()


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
	_overlay = Node2D.new()
	_overlay.name = "Overlay"
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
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
	var obstacles: Array[Rect2] = []
	for o in arena.get("obstacles", []):
		if o is Dictionary:
			var r: Array = (o as Dictionary).get("rect", [])
			if r.size() >= 4:
				obstacles.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
	_terrain.setup(arena_size, tile_size, obstacles)
	_terrain.set_terrain(_sim_terrain(), false)
	_fx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_fx.clear()
	_views.clear()
	_ghosts.clear()
	_texts.clear()
	_time = 0.0
	_sync_units(0.0)
	_apply_layout()


func set_field_rect(rect: Rect2) -> void:
	field_rect = rect
	_apply_layout()


func world_to_screen(p: Vector2) -> Vector2:
	return view_origin + p * view_scale


func screen_to_world(p: Vector2) -> Vector2:
	return (p - view_origin) / maxf(view_scale, 0.0001)


# 当前战场在屏幕上的实际矩形（不含留边）
func get_arena_screen_rect() -> Rect2:
	return Rect2(view_origin, arena_size * view_scale)


func get_unit_view(unit_id: String):
	return _views.get(unit_id)


func get_terrain_renderer() -> Node2D:
	return _terrain


func get_effect_layer() -> Node2D:
	return _fx


func floating_text_count() -> int:
	return _texts.size()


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
					v.position = _vec(ev["position"])
				v.start_enter()
				_fx.spawn_beam(v.position, _side_color(v.side))
				_fx.spawn_ring(v.position, 8.0, 46.0, _side_color(v.side), 4.0, 0.45, 0.45)
		"attack_started":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.on_attack_started(str(ev.get("move_id", "")), str(ev.get("target_id", "")), float(ev.get("windup", 0.4)))
		"projectile_launched":
			var from: Vector2 = _vec(ev.get("from", Vector2.ZERO))
			var col := _move_color(str(ev.get("move_id", "")))
			_fx.spawn_ring(from + Vector2(0, -BODY_HEIGHT), 4.0, 20.0, col, 3.0, 0.2)
		"projectile_ended":
			var pos: Vector2 = _vec(ev.get("position", Vector2.ZERO))
			if bool(ev.get("hit", false)):
				var col2 := _move_color(str(ev["move_id"])) if ev.has("move_id") else _projectile_color(ev.get("projectile_id", ""))
				_fx.spawn_sparks(pos, col2, 8, 30.0, 0.28)
			else:
				_fx.spawn_ring(pos, 4.0, 18.0, Color(0.85, 0.85, 0.8), 3.0, 0.3)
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
			var by_side: String = str(ev.get("by_side", ""))
			var active_id := _active_id(by_side)
			if active_id != "" and _views.has(active_id):
				origin = (_views[active_id]).position
			_terrain.set_terrain(terrain, true, origin)
			_fx.spawn_field_wave(origin, TERRAIN_COLORS.get(terrain, Color.WHITE), 0.9)
		"terrain_expired":
			_terrain.set_terrain(_sim_terrain(), true)
			_fx.spawn_field_wave(arena_size * 0.5, TERRAIN_COLORS["neutral"], 0.7)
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


func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	return Vector2.ZERO


func _side_color(side: String) -> Color:
	return PLAYER_COLOR if side == "player" else OPPONENT_COLOR


func _move(move_id: String) -> Dictionary:
	var m = _moves.get(move_id)
	return m if m is Dictionary else {}


func _move_color(move_id: String) -> Color:
	var m := _move(move_id)
	return TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)


func _projectile_color(projectile_id) -> Color:
	var projs = sim.get("projectiles")
	if projs is Array:
		for p in projs:
			if p is Dictionary and str((p as Dictionary).get("id", "")) == str(projectile_id):
				return _move_color(str((p as Dictionary).get("move_id", "")))
	return Color(1, 0.95, 0.8)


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
	v.init_from_unit(u, sprites.get_for_creature(creature))
	_views[unit_id] = v
	return v


# ---------------------------------------------------------------- 内部：布局与每帧

func _apply_layout() -> void:
	var sx := field_rect.size.x / maxf(arena_size.x, 1.0)
	var sy := field_rect.size.y / maxf(arena_size.y, 1.0)
	view_scale = maxf(0.01, minf(sx, sy))
	view_origin = field_rect.position + (field_rect.size - arena_size * view_scale) * 0.5
	if _world != null:
		_world.position = view_origin
		_world.scale = Vector2(view_scale, view_scale)
	queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()


func _process(delta: float) -> void:
	if sim == null:
		return
	_time += delta
	_sync_units(delta)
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
		if float(tx["t"]) >= TEXT_LIFE:
			_texts.remove_at(i)
		else:
			i += 1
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


# ---------------------------------------------------------------- 事件细节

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
	if str(m.get("kind", "")) == "melee":
		var src = _views.get(str(ev.get("source_id", "")))
		var ang := 0.0
		if src != null:
			ang = (v.position - src.position).angle()
		_fx.spawn_particle(str(m.get("vfx", "")), hit_pos, ang, MELEE_VFX_SIZE, col)
	else:
		_fx.spawn_ring(hit_pos, 6.0, 34.0, col, 4.0, 0.3)
	var eff: float = float(ev.get("effectiveness", 1.0))
	var amount: int = int(ev.get("amount", 0))
	var base: Vector2 = v.position + Vector2(0, -BODY_HEIGHT * 2.2)
	if eff > 1.01:
		_spawn_text(str(amount), base, Color("ffb22e"), 54.0)
		_spawn_text("SUPER!", base + Vector2(0, -26), Color("ffe08a"), 28.0)
	elif eff < 0.99:
		_spawn_text(str(amount), base, Color("c3ccd2"), 32.0)
		_spawn_text("RESIST", base + Vector2(0, -20), Color("c3ccd2"), 22.0)
	else:
		_spawn_text(str(amount), base, Color.WHITE, 42.0)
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
	# 入场表现由随后的 unit_spawned 统一处理（带出生点坐标），这里只确保视图存在
	_ensure_view(str(ev.get("in_id", "")))


func _spawn_text(text: String, world_pos: Vector2, color: Color, size: float) -> void:
	if _texts.size() >= MAX_TEXTS:
		_texts.remove_at(0)
	# 同一位置连续飘字时横向错开，避免重叠
	var jitter := float((_texts.size() * 7) % 5 - 2) * 4.0
	_texts.append({"text": text, "pos": world_pos + Vector2(jitter, 0), "t": 0.0, "color": color, "size": size})


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(field_rect, MARGIN_COLOR)
	var ar := get_arena_screen_rect()
	draw_rect(Rect2(ar.position + Vector2(0, 6), ar.size), Color(0, 0, 0, 0.35))


func _draw_units() -> void:
	var ci := _units_layer
	# 1. 地面层：前摇范围 / 瞄准线、目标标记
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			continue
		var wp: float = v.windup_progress()
		if wp >= 0.0:
			_draw_telegraph(ci, v, wp)
		elif v.target_id != "" and _views.has(v.target_id):
			var tv = _views[v.target_id]
			if tv.visible and tv.faint_time < 0.0:
				_draw_target_mark(ci, tv.position, _side_color(v.side), 0.55)
	# 2. 阴影与阵营底圈
	_order.clear()
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable():
			v.draw_ground(ci, _side_color(v.side))
			_order.append(v)
	# 3. 精灵按 y 排序（单位很少，插入排序无分配）
	for a in range(1, _order.size()):
		var item = _order[a]
		var b := a - 1
		while b >= 0 and (_order[b]).position.y > item.position.y:
			_order[b + 1] = _order[b]
			b -= 1
		_order[b + 1] = item
	for v in _order:
		v.draw_sprite(ci, _time)
	# 4. 换下单位的残影：收缩、闪白、淡出
	for g in _ghosts:
		var p: float = float(g["t"]) / GHOST_LIFE
		var r: Rect2 = g["rect"]
		var sc := 1.0 - p * 0.8
		var c := r.get_center()
		var sz := Vector2(r.size.x * sc, r.size.y * (1.0 + p * 0.3) * sc)
		ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5 + Vector2(0, -p * 30.0), sz), false, Color(4, 4, 4, 1.0 - p))
	# 5. 投射物
	_draw_projectiles(ci)
	# 6. HP 条
	for v in _order:
		v.draw_hp_bar(ci, _side_color(v.side))


func _draw_telegraph(ci: CanvasItem, v, progress: float) -> void:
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
		# 远程：虚线瞄准线 + 目标准星；射程圈淡显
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


func _strip(path: String) -> Dictionary:
	if _strip_cache.has(path):
		return _strip_cache[path]
	var info: Dictionary = {}
	if path != "" and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null and tex.get_height() > 0:
			var fh: int = tex.get_height()
			var frames: int = maxi(1, tex.get_width() / fh)
			var regions: Array[Rect2] = []
			if tex.get_width() == fh and fh > 64:
				# 静态大图（粒子）：整张作为单帧
				regions.append(Rect2(0, 0, fh, fh))
			else:
				for k in frames:
					regions.append(Rect2(k * fh, 0, fh, fh))
			info = {"tex": tex, "regions": regions}
	_strip_cache[path] = info
	return info


func _draw_projectiles(ci: CanvasItem) -> void:
	var projs = sim.get("projectiles")
	if not (projs is Array):
		return
	for p in projs:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO)) + Vector2(0, -BODY_HEIGHT)
		var vel: Vector2 = _vec(pd.get("velocity", Vector2.RIGHT))
		var m := _move(str(pd.get("move_id", "")))
		var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
		# 地面投影 + 发光底
		ci.draw_set_transform(pos + Vector2(0, BODY_HEIGHT), 0.0, Vector2(1.0, 0.4))
		ci.draw_circle(Vector2.ZERO, 9.0, Color(0, 0, 0, 0.25))
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		ci.draw_circle(pos, 13.0, Color(col, 0.28))
		var info := _strip(str(m.get("vfx", "")))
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


func _draw_overlay() -> void:
	if _texts.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var k := view_scale / 1.5    # 文本随战场缩放（基准 720 宽 ≈ 1.5）
	for tx in _texts:
		var t: float = float(tx["t"])
		var p := t / TEXT_LIFE
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.12)
		var size_px: int = maxi(10, roundi(float(tx["size"]) * k * pop))
		var rise := TEXT_RISE * k * (1.0 - (1.0 - p) * (1.0 - p))
		var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
		var text: String = tx["text"]
		var sp := world_to_screen(tx["pos"]) - Vector2(0, rise)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var at := Vector2(sp.x - w * 0.5, sp.y)
		var col: Color = tx["color"]
		_overlay.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, maxi(4, size_px / 5), Color(0.05, 0.07, 0.1, a))
		_overlay.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(col, a))
