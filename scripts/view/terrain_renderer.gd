extends Node2D

# 地形绘制（世界坐标，1 单位 = 1 世界像素）。
# 主图集：Kenney Roguelike RPG Pack（CC0，16px 格，1px 间距）。每种地形在 setup 时
# 一次性烘焙成 240×288 的 ImageTexture（16px/格），绘制时整张 2× 放大成 480×576 世界单位
# （32 世界单位/格），nearest 过滤，避免逐格绘制的接缝与开销。
# 图集缺失或无法读取像素时，烘焙为程序生成的纯色地块。

const ATLAS_PATH := "res://assets/terrain/kenney_roguelike_16px.png"
const SRC_TILE := 16
const SRC_PITCH := 17   # 16px + 1px 间距
const TRANSITION_TIME := 0.55

# 图集格子坐标（列, 行），见 assets/terrain/kenney_roguelike_16px.png
const T_DIRT: Array[Vector2i] = [Vector2i(6, 0), Vector2i(6, 1)]
const T_STONE: Array[Vector2i] = [Vector2i(7, 0), Vector2i(7, 1)]
const T_SAND := Vector2i(8, 0)
const T_GRASS: Array[Vector2i] = [Vector2i(5, 0), Vector2i(5, 1)]
const T_GRASS_DARK: Array[Vector2i] = [Vector2i(3, 16)]
const T_FLOWERS: Array[Vector2i] = [Vector2i(28, 9), Vector2i(29, 9), Vector2i(30, 9), Vector2i(31, 9), Vector2i(28, 10)]
const T_WATER: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(3, 1)]
const T_WATER_ROCKS: Array[Vector2i] = [Vector2i(54, 23), Vector2i(55, 23)]
const T_ROCKS: Array[Vector2i] = [Vector2i(54, 21), Vector2i(55, 21), Vector2i(56, 21), Vector2i(54, 22)]
const T_TREE_A_TOP := Vector2i(13, 10)
const T_TREE_A_BOTTOM := Vector2i(13, 11)
const T_TREE_B_TOP := Vector2i(15, 10)
const T_TREE_B_BOTTOM := Vector2i(15, 11)

# 无图集时的纯色方案
const FALLBACK := {
	"neutral": [Color("a3845f"), Color("97795a")],
	"grass": [Color("78b04a"), Color("6aa040")],
	"water": [Color("5bb7d1"), Color("52abc6")],
}
const BORDER_FALLBACK := Color("6c7479")
const OBSTACLE_FALLBACK := Color("6f7a80")
const TERRAIN_TINT := {
	"neutral": Color("d9b98a"),
	"grass": Color("8fe36a"),
	"water": Color("7fd6ff"),
}

var use_atlas := true   # 测试可关闭，强制纯色
var arena_size := Vector2(480, 576)
var tile_size := 32.0
var obstacles: Array[Rect2] = []

var _textures: Dictionary = {}   # terrain -> Texture2D
var _atlas_img: Image = null
var _using_atlas := false
var _current := "neutral"
var _previous := ""
var _blend := 1.0
var _origin := Vector2(240, 288)
var _max_dist := 400.0
var _time := 0.0
var _court_color := Color(1, 1, 1, 0.16)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_arena_size: Vector2, p_tile_size: float, p_obstacles: Array[Rect2]) -> void:
	arena_size = p_arena_size
	tile_size = maxf(4.0, p_tile_size)
	obstacles = p_obstacles
	_textures.clear()
	_atlas_img = _load_atlas_image() if use_atlas else null
	_using_atlas = _atlas_img != null
	for t: String in ["neutral", "grass", "water"]:
		_textures[t] = _bake(t)
	_atlas_img = null   # 烘焙完成后释放 CPU 侧图集
	_current = "neutral"
	_previous = ""
	_blend = 1.0
	queue_redraw()


func is_using_atlas() -> bool:
	return _using_atlas


func get_terrain() -> String:
	return _current


func get_terrain_texture(terrain: String) -> Texture2D:
	return _textures.get(terrain)


func is_transitioning() -> bool:
	return _blend < 1.0


# origin：过渡波从该世界坐标扩散（默认场地中心）
func set_terrain(terrain: String, animate: bool = true, origin: Vector2 = Vector2(-1, -1)) -> void:
	if not _textures.has(terrain):
		terrain = "neutral"
	if terrain == _current:
		return
	_previous = _current
	_current = terrain
	_blend = 0.0 if animate else 1.0
	_origin = origin if origin.x >= 0.0 else arena_size * 0.5
	# 最远角落距离，决定波前走完全场的半径
	_max_dist = 0.0
	for c in [Vector2.ZERO, Vector2(arena_size.x, 0), Vector2(0, arena_size.y), arena_size]:
		_max_dist = maxf(_max_dist, _origin.distance_to(c))
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	var dirty := false
	if _blend < 1.0:
		_blend = minf(1.0, _blend + delta / TRANSITION_TIME)
		dirty = true
	# 水面高光在缓慢流动，只有水面可见时才逐帧重绘
	if _current == "water" or (_previous == "water" and _blend < 1.0):
		dirty = true
	if dirty:
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, arena_size)
	var cur_tex: Texture2D = _textures.get(_current)
	if _blend < 1.0 and _previous != "":
		var prev_tex: Texture2D = _textures.get(_previous)
		if prev_tex != null:
			draw_texture_rect(prev_tex, rect, false)
		if cur_tex != null:
			_draw_wipe(cur_tex)
	elif cur_tex != null:
		draw_texture_rect(cur_tex, rect, false)
	if _current == "water" or (_previous == "water" and _blend < 1.0):
		var a := 1.0 if _current == "water" else 1.0 - _blend
		if _current == "water" and _blend < 1.0:
			a = _blend
		_draw_water_shimmer(a)
	_draw_court()
	# 边框
	draw_rect(rect, Color(0.05, 0.08, 0.1, 0.9), false, 4.0)
	draw_rect(rect.grow(-3.0), Color(1, 1, 1, 0.12), false, 1.0)


# 逐格揭开新地形：波前（半径 = 进度 × 最远距离）内的格子画新贴图，靠近波前的格子提亮并淡入。
# 只在过渡的约 0.5 秒内逐帧执行（≤270 次区域绘制）。
func _draw_wipe(cur_tex: Texture2D) -> void:
	var grid := _grid_size()
	var radius := _ease(_blend) * (_max_dist + tile_size * 1.5)
	var band := tile_size * 1.5
	for y in grid.y:
		for x in grid.x:
			var center := Vector2((float(x) + 0.5) * tile_size, (float(y) + 0.5) * tile_size)
			var d := center.distance_to(_origin)
			if d > radius:
				continue
			var k := clampf((radius - d) / band, 0.0, 1.0)
			var mod := Color(1.0 + 0.6 * (1.0 - k), 1.0 + 0.6 * (1.0 - k), 1.0 + 0.6 * (1.0 - k), 0.35 + 0.65 * k)
			var dst := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
			var src := Rect2(x * SRC_TILE, y * SRC_TILE, SRC_TILE, SRC_TILE)
			draw_texture_rect_region(cur_tex, dst, src, mod)


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# 场地标线：中线、中圈、双方出场圈（与样机一致，低透明度不抢角色）
func _draw_court() -> void:
	var w := arena_size.x
	var h := arena_size.y
	var c := _court_color
	draw_line(Vector2(tile_size * 1.0, h * 0.5), Vector2(w - tile_size * 1.0, h * 0.5), c, 2.0)
	draw_arc(Vector2(w * 0.5, h * 0.5), 64.0, 0.0, TAU, 48, c, 2.0)
	draw_arc(Vector2(w * 0.5, h * 0.5), 6.0, 0.0, TAU, 12, c, 3.0)


func _draw_water_shimmer(alpha: float) -> void:
	if alpha <= 0.01:
		return
	var col := Color(1, 1, 1, 0.22 * alpha)
	# 固定 24 条短高光，位置由序号哈希决定，随时间水平漂移
	for i in 24:
		var hx := float(_hash(i, 7, 3) % 1000) / 1000.0
		var hy := float(_hash(i, 11, 5) % 1000) / 1000.0
		var speed := 6.0 + float(i % 5) * 2.0
		var x := fposmod(hx * arena_size.x + _time * speed, arena_size.x)
		var y := tile_size + hy * (arena_size.y - tile_size * 2.0)
		var phase := sin(_time * 1.7 + float(i))
		var length := 10.0 + 6.0 * phase
		if length < 6.0:
			continue
		draw_line(Vector2(x, y), Vector2(minf(x + length, arena_size.x - 4.0), y), col, 2.0)


static func _hash(x: int, y: int, salt: int) -> int:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16)) & 0x7fffffff


# ---------------------------------------------------------------- 烘焙

func _load_atlas_image() -> Image:
	if not ResourceLoader.exists(ATLAS_PATH):
		return null
	var tex := load(ATLAS_PATH) as Texture2D
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		if img.decompress() != OK:
			return null
	img.convert(Image.FORMAT_RGBA8)
	# 图集尺寸检查：至少要覆盖用到的最大格子 (56, 24)
	if img.get_width() < 57 * SRC_PITCH - 1 or img.get_height() < 25 * SRC_PITCH:
		return null
	return img


func _grid_size() -> Vector2i:
	return Vector2i(ceili(arena_size.x / tile_size), ceili(arena_size.y / tile_size))


func _bake(terrain: String) -> Texture2D:
	var grid := _grid_size()
	var img := Image.create_empty(grid.x * SRC_TILE, grid.y * SRC_TILE, false, Image.FORMAT_RGBA8)
	if _atlas_img != null:
		_bake_atlas(img, terrain, grid)
	else:
		_bake_fallback(img, terrain, grid)
	return ImageTexture.create_from_image(img)


func _src_rect(cell: Vector2i) -> Rect2i:
	return Rect2i(cell.x * SRC_PITCH, cell.y * SRC_PITCH, SRC_TILE, SRC_TILE)


func _put(img: Image, cell: Vector2i, at: Vector2i) -> void:
	img.blit_rect(_atlas_img, _src_rect(cell), at * SRC_TILE)


func _overlay(img: Image, cell: Vector2i, at: Vector2i) -> void:
	img.blend_rect(_atlas_img, _src_rect(cell), at * SRC_TILE)


func _is_border(x: int, y: int, grid: Vector2i) -> bool:
	return x == 0 or y == 0 or x == grid.x - 1 or y == grid.y - 1


func _obstacle_cells() -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for r in obstacles:
		var p := Vector2i(floori(r.position.x / tile_size), floori(r.position.y / tile_size))
		var e := Vector2i(ceili(r.end.x / tile_size), ceili(r.end.y / tile_size))
		out.append(Rect2i(p, e - p))
	return out


func _cell_in_obstacle(x: int, y: int, cells: Array[Rect2i]) -> bool:
	for c in cells:
		if c.has_point(Vector2i(x, y)):
			return true
	return false


func _bake_atlas(img: Image, terrain: String, grid: Vector2i) -> void:
	var cells := _obstacle_cells()
	for y in grid.y:
		for x in grid.x:
			var at := Vector2i(x, y)
			var h := _hash(x, y, 1) % 100
			if _is_border(x, y, grid):
				# 外圈石地：三种地形下保持一致，压暗作为场地边界
				_put(img, T_STONE[h % T_STONE.size()], at)
				_darken_rect(img, Rect2i(at * SRC_TILE, Vector2i(SRC_TILE, SRC_TILE)), 0.0, 0.32)
				continue
			match terrain:
				"grass":
					if h < 12:
						_put(img, T_GRASS_DARK[h % T_GRASS_DARK.size()], at)
					else:
						_put(img, T_GRASS[h % T_GRASS.size()], at)
					var d := _hash(x, y, 9) % 100
					if d < 7 and not _cell_in_obstacle(x, y, cells):
						_overlay(img, T_FLOWERS[d % T_FLOWERS.size()], at)
				"water":
					_put(img, T_WATER[h % T_WATER.size()], at)
					var d := _hash(x, y, 13) % 100
					# 少量浅滩石块，表现“可站立的浅水”
					if d < 3 and not _cell_in_obstacle(x, y, cells):
						_overlay(img, T_WATER_ROCKS[d % T_WATER_ROCKS.size()], at)
				_:
					_put(img, T_DIRT[0] if h < 70 else T_DIRT[1], at)
	# 障碍：底座 + 岩石或树丛（按序号交替），覆盖其 2×2 格
	for i in cells.size():
		var c: Rect2i = cells[i]
		for y in range(c.position.y, c.end.y):
			for x in range(c.position.x, c.end.x):
				if x < 0 or y < 0 or x >= grid.x or y >= grid.y:
					continue
				var at := Vector2i(x, y)
				match terrain:
					"water":
						_put(img, T_SAND, at)
					"grass":
						_put(img, T_GRASS_DARK[0], at)
					_:
						_put(img, T_DIRT[1], at)
		_darken_rect(img, Rect2i(c.position * SRC_TILE + Vector2i(2, 4), c.size * SRC_TILE), 0.25)
		if i % 2 == 0:
			var k := 0
			for y in range(c.position.y, c.end.y):
				for x in range(c.position.x, c.end.x):
					if x >= 0 and y >= 0 and x < grid.x and y < grid.y:
						_overlay(img, T_ROCKS[(k + i) % T_ROCKS.size()], Vector2i(x, y))
					k += 1
		else:
			for x in range(c.position.x, c.end.x):
				var top_cell := T_TREE_A_TOP if (x - c.position.x) % 2 == 0 else T_TREE_B_TOP
				var bottom_cell := T_TREE_A_BOTTOM if (x - c.position.x) % 2 == 0 else T_TREE_B_BOTTOM
				for y in range(c.position.y, c.end.y, 2):
					if x < 0 or y < 0 or x >= grid.x or y + 1 >= grid.y:
						continue
					_overlay(img, top_cell, Vector2i(x, y))
					_overlay(img, bottom_cell, Vector2i(x, y + 1))


# 给障碍底座加一层柔和阴影，突出“不可通行”
func _darken_rect(img: Image, r: Rect2i, amount: float, flat: float = 0.0) -> void:
	var clip := r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(clip.position.y, clip.end.y):
		for x in range(clip.position.x, clip.end.x):
			var edge := mini(mini(x - r.position.x, r.end.x - 1 - x), mini(y - r.position.y, r.end.y - 1 - y))
			var f := flat + amount * clampf(float(edge + 1) / 4.0, 0.0, 1.0)
			var px := img.get_pixel(x, y)
			img.set_pixel(x, y, px.darkened(f))


func _bake_fallback(img: Image, terrain: String, grid: Vector2i) -> void:
	var cols: Array = FALLBACK.get(terrain, FALLBACK["neutral"])
	var c0: Color = cols[0]
	var c1: Color = cols[1]
	for y in grid.y:
		for x in grid.x:
			var r := Rect2i(x * SRC_TILE, y * SRC_TILE, SRC_TILE, SRC_TILE)
			if _is_border(x, y, grid):
				img.fill_rect(r, BORDER_FALLBACK if (x + y) % 2 == 0 else BORDER_FALLBACK.darkened(0.08))
				continue
			var h := _hash(x, y, 1) % 100
			img.fill_rect(r, c0 if h < 65 else c1)
			# 每格两三个小斑点，避免大面积纯色
			for k in 3:
				var hk := _hash(x, y, 20 + k)
				var px := r.position + Vector2i(1 + hk % 13, 1 + (hk / 13) % 13)
				var spot := c0.lightened(0.12) if k == 0 else c1.darkened(0.12)
				img.fill_rect(Rect2i(px, Vector2i(2, 2)), spot)
	for c in _obstacle_cells():
		var r := Rect2i(c.position * SRC_TILE, c.size * SRC_TILE)
		img.fill_rect(Rect2i(r.position + Vector2i(2, 4), r.size), Color(0, 0, 0, 0.0).blend(c0.darkened(0.35)))
		img.fill_rect(r.grow(-2), OBSTACLE_FALLBACK.darkened(0.3))
		img.fill_rect(r.grow(-4), OBSTACLE_FALLBACK)
		img.fill_rect(Rect2i(r.position + Vector2i(6, 6), Vector2i(r.size.x / 3, 3)), OBSTACLE_FALLBACK.lightened(0.3))
