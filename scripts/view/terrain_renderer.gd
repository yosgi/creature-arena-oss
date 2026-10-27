extends Node2D

# 地形绘制（世界坐标，1 单位 = 1 世界像素）。
# 主图集：Kenney Roguelike RPG Pack（CC0，16px 格，1px 间距）。每种地形在 setup 时
# 一次性烘焙成 240×288 的 ImageTexture（16px/格），绘制时整张 2× 放大成 480×576 世界单位
# （32 世界单位/格），nearest 过滤，避免逐格绘制的接缝与开销。
# 图集缺失或无法读取像素时，烘焙为程序生成的纯色地块。
# v3：移除固定障碍物（改为可破坏木桶，由 arena_view 绘制），这里只画地面、边界与场地标线。
# 电气 / 冰 / 熔岩 / 沙地没有对应图集格：纯色地块上再烘焙程序细节（电路纹 / 冰裂 / 熔岩裂缝 / 沙纹），
# 有图集时外圈仍用同一圈石地；场地生效期间叠一层少量动态点缀（电花 / 冰晶闪光 / 余烬 / 飞沙，ambient 关闭时不画）。
# 切换时波前处画一圈地形色光环（夹在场地矩形内），与逐格揭开同步。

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

# 无图集时的纯色方案
const FALLBACK := {
	"neutral": [Color("a3845f"), Color("97795a")],
	"grass": [Color("78b04a"), Color("6aa040")],
	"water": [Color("5bb7d1"), Color("52abc6")],
	"electric": [Color("696858"), Color("636153")],
	"sand": [Color("d2b47c"), Color("c8a970")],
	"ice": [Color("b4dfe8"), Color("a5d5e0")],
	"lava": [Color("67443a"), Color("603e36")],
}
# 程序细节配色：[主线, 辅色]
const DETAIL := {
	"electric": [Color("f2d44a"), Color("fff3a6")],
	"ice": [Color("eefcff"), Color("86c2d2")],
	"lava": [Color("ff7a2e"), Color("ffc65a")],
	"sand": [Color("b39260"), Color("e4cb98")],
}
const AMBIENT_TERRAINS := ["electric", "ice", "lava", "sand"]
const BORDER_FALLBACK := Color("6c7479")
const TERRAIN_TINT := {
	"neutral": Color("d9b98a"),
	"grass": Color("8fe36a"),
	"water": Color("7fd6ff"),
	"electric": Color("ffe14d"),
	"sand": Color("e6c88a"),
	"ice": Color("bff4ff"),
	"lava": Color("ff7040"),
}

var use_atlas := true   # 测试可关闭，强制纯色
var ambient := true     # 动态点缀（低特效模式由 arena_view 关闭）
var arena_size := Vector2(480, 576)
var tile_size := 32.0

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
var _front_points := PackedVector2Array()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_front_points.resize(49)


func setup(p_arena_size: Vector2, p_tile_size: float) -> void:
	arena_size = p_arena_size
	tile_size = maxf(4.0, p_tile_size)
	_textures.clear()
	_atlas_img = _load_atlas_image() if use_atlas else null
	_using_atlas = _atlas_img != null
	for t: String in ["neutral", "grass", "water", "electric", "sand", "ice", "lava"]:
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
	# 水面高光在缓慢流动、电花 / 余烬等点缀在变化，只有它们可见时才逐帧重绘
	if _current == "water" or (_previous == "water" and _blend < 1.0):
		dirty = true
	if ambient and _current in AMBIENT_TERRAINS:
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
	if ambient and _current in AMBIENT_TERRAINS:
		_draw_ambient(_current, _blend)
	if _blend < 1.0 and _previous != "":
		_draw_front()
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


# 波前光环：半径与 _draw_wipe 相同，外圈地形色宽线 + 内侧白芯；点夹在场地矩形内（贴边成圆角矩形），收尾淡出
func _draw_front() -> void:
	if _front_points.size() < 2:
		_front_points.resize(49)
	var radius := _ease(_blend) * (_max_dist + tile_size * 1.5)
	if radius < 6.0:
		return
	var a := 1.0 - _blend * _blend
	var col: Color = TERRAIN_TINT.get(_current, Color.WHITE)
	var n := _front_points.size()
	for ring in 2:
		var r := radius - float(ring) * tile_size * 0.6
		if r <= 4.0:
			continue
		for k in n:
			var ang := TAU * float(k) / float(n - 1)
			var pt := _origin + Vector2(cos(ang), sin(ang)) * r
			_front_points[k] = Vector2(clampf(pt.x, 3.0, arena_size.x - 3.0), clampf(pt.y, 3.0, arena_size.y - 3.0))
		if ring == 0:
			draw_polyline(_front_points, Color(col, 0.75 * a), 7.0, true)
			draw_polyline(_front_points, Color(col.lightened(0.6), 0.9 * a), 2.5, true)
		else:
			draw_polyline(_front_points, Color(col, 0.3 * a), 3.0, true)


# 场地生效期间的动态点缀（固定数量，位置按序号哈希、随时间循环）；alpha 随过渡淡入
func _draw_ambient(terrain: String, alpha: float) -> void:
	var cols: Array = DETAIL.get(terrain, [Color.WHITE, Color.WHITE])
	var c0: Color = cols[0]
	var c1: Color = cols[1]
	var inner := Rect2(Vector2(tile_size, tile_size), arena_size - Vector2(tile_size, tile_size) * 2.0)
	match terrain:
		"electric":
			# 电花：每个点约 1.6 秒闪一次，持续 0.18 秒，三折线 + 白芯
			for i in 7:
				var period := 1.4 + float(i % 3) * 0.25
				var ph := fposmod(_time + float(_hash(i, 3, 17) % 1000) / 1000.0 * period, period)
				if ph > 0.18:
					continue
				var cyc := int(floor((_time + float(_hash(i, 3, 17) % 1000) / 1000.0 * period) / period))
				var p := inner.position + Vector2(float(_hash(i, cyc, 21) % 1000) / 1000.0 * inner.size.x, float(_hash(i, cyc, 23) % 1000) / 1000.0 * inner.size.y)
				var k := 1.0 - ph / 0.18
				var dx := 7.0 if _hash(i, cyc, 29) % 2 == 0 else -7.0
				var pts := PackedVector2Array([p + Vector2(-dx, -6), p + Vector2(dx * 0.3, -1), p + Vector2(-dx * 0.3, 1), p + Vector2(dx, 6)])
				draw_polyline(pts, Color(c0, 0.85 * k * alpha), 4.0)
				draw_polyline(pts, Color(c1, k * alpha), 1.5)
		"ice":
			# 冰晶闪光：四角星缓慢明灭
			for i in 10:
				var p := inner.position + Vector2(float(_hash(i, 5, 31) % 1000) / 1000.0 * inner.size.x, float(_hash(i, 5, 37) % 1000) / 1000.0 * inner.size.y)
				var s := sin(_time * (1.6 + float(i % 4) * 0.35) + float(i) * 1.9)
				if s < 0.55:
					continue
				var k := (s - 0.55) / 0.45
				var r := 3.0 + 4.0 * k
				draw_line(p - Vector2(r, 0), p + Vector2(r, 0), Color(c0, 0.9 * k * alpha), 2.0)
				draw_line(p - Vector2(0, r), p + Vector2(0, r), Color(c0, 0.9 * k * alpha), 2.0)
		"lava":
			# 余烬：从地面缓慢上升、闪烁淡出
			for i in 12:
				var period := 1.8 + float(i % 4) * 0.3
				var ph := fposmod(_time + float(i) * 0.37, period) / period
				var cyc := int(floor((_time + float(i) * 0.37) / period))
				var base := inner.position + Vector2(float(_hash(i, cyc, 41) % 1000) / 1000.0 * inner.size.x, float(_hash(i, cyc, 43) % 1000) / 1000.0 * inner.size.y)
				var p := base + Vector2(sin(ph * 5.0 + float(i)) * 3.0, -26.0 * ph)
				var k := sin(ph * PI)
				draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color(c0, 0.75 * k * alpha))
				draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color(c1, k * alpha))
		"sand":
			# 飞沙：贴地横向漂过的短线
			for i in 14:
				var hx := float(_hash(i, 9, 47) % 1000) / 1000.0
				var hy := float(_hash(i, 9, 53) % 1000) / 1000.0
				var x := inner.position.x + fposmod(hx * inner.size.x + _time * (28.0 + float(i % 4) * 9.0), inner.size.x)
				var y := inner.position.y + hy * inner.size.y + sin(_time * 2.0 + float(i)) * 3.0
				var length := 8.0 + float(i % 3) * 4.0
				draw_line(Vector2(x, y), Vector2(minf(x + length, inner.end.x), y), Color(c1, 0.45 * alpha), 2.0)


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
	if _atlas_img != null and terrain in ["neutral", "grass", "water"]:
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


func _bake_atlas(img: Image, terrain: String, grid: Vector2i) -> void:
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
					if d < 7:
						_overlay(img, T_FLOWERS[d % T_FLOWERS.size()], at)
				"water":
					_put(img, T_WATER[h % T_WATER.size()], at)
					var d := _hash(x, y, 13) % 100
					# 少量浅滩石块，表现“可站立的浅水”
					if d < 3:
						_overlay(img, T_WATER_ROCKS[d % T_WATER_ROCKS.size()], at)
				_:
					_put(img, T_DIRT[0] if h < 70 else T_DIRT[1], at)


# 区域压暗（外圈边界石地）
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
				if _atlas_img != null:
					# 有图集：外圈与图集地形一致（压暗石地），切换场地时边界不跳变
					_put(img, T_STONE[_hash(x, y, 1) % T_STONE.size()], Vector2i(x, y))
					_darken_rect(img, r, 0.0, 0.32)
				else:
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
			if DETAIL.has(terrain):
				_bake_detail(img, terrain, r, x, y)


# 单格程序细节（源图 16px 一格，绘制时放大 2×）：电路纹 / 冰裂 / 熔岩裂缝与小熔池 / 沙纹与碎石
func _bake_detail(img: Image, terrain: String, r: Rect2i, x: int, y: int) -> void:
	var cols: Array = DETAIL[terrain]
	var d0: Color = cols[0]
	var d1: Color = cols[1]
	var h := _hash(x, y, 61) % 100
	var o := r.position
	match terrain:
		"electric":
			if h < 24:
				# 电路走线：一横一竖拐角 + 端点焊盘
				var ty := 3 + _hash(x, y, 62) % 10
				var tx := 3 + _hash(x, y, 63) % 10
				img.fill_rect(Rect2i(o + Vector2i(0, ty), Vector2i(tx + 1, 1)), d0.darkened(0.25))
				img.fill_rect(Rect2i(o + Vector2i(tx, ty), Vector2i(1, SRC_TILE - ty)), d0.darkened(0.25))
				img.fill_rect(Rect2i(o + Vector2i(tx - 1, ty - 1), Vector2i(3, 3)), d0)
				img.set_pixelv(o + Vector2i(tx, ty), d1)
			elif h < 31:
				# 小闪电符号
				var bx := 4 + _hash(x, y, 64) % 7
				for k in 4:
					img.fill_rect(Rect2i(o + Vector2i(bx + (k % 2) * 2, 3 + k * 2), Vector2i(2, 2)), d0)
		"ice":
			if h < 30:
				# 冰裂：一道斜线 + 一个短分叉
				var sx := 2 + _hash(x, y, 65) % 6
				var ln := 6 + _hash(x, y, 66) % 6
				for k in ln:
					img.set_pixelv(o + Vector2i(mini(15, sx + k), mini(15, 2 + k)), d0)
				var mid := ln >> 1
				for k in 3:
					img.set_pixelv(o + Vector2i(mini(15, sx + mid + k), maxi(0, 2 + mid - k)), d1)
			elif h < 40:
				img.fill_rect(Rect2i(o + Vector2i(5 + h % 6, 6), Vector2i(3, 1)), d0)
				img.fill_rect(Rect2i(o + Vector2i(6 + h % 6, 5), Vector2i(1, 3)), d0)
		"lava":
			if h < 26:
				# 发光裂缝：折线，外层暗橙、芯亮橙
				var cy := 3 + _hash(x, y, 67) % 10
				var px := 0
				while px < SRC_TILE:
					var seg := 2 + _hash(x + px, y, 68) % 3
					img.fill_rect(Rect2i(o + Vector2i(px, cy), Vector2i(mini(seg, SRC_TILE - px), 1)), d0)
					px += seg
					cy = clampi(cy + (1 if _hash(x, y + px, 69) % 2 == 0 else -1), 1, 14)
			elif h < 32:
				# 小熔池
				var c := o + Vector2i(4 + _hash(x, y, 70) % 6, 4 + _hash(x, y, 71) % 6)
				img.fill_rect(Rect2i(c - Vector2i(2, 1), Vector2i(5, 3)), d0.darkened(0.2))
				img.fill_rect(Rect2i(c - Vector2i(1, 1), Vector2i(3, 2)), d0)
				img.set_pixelv(c, d1)
		"sand":
			if h < 45:
				# 风成沙纹：两道浅弧（中间高、两端低）
				var by := 4 + _hash(x, y, 72) % 6
				for row in 2:
					var yy := by + row * 5
					for k in 9:
						var lift := 1 if k >= 3 and k <= 5 else 0
						img.set_pixelv(o + Vector2i(3 + k, mini(15, yy - lift)), d0 if row == 0 else d0.lightened(0.08))
			elif h < 53:
				img.fill_rect(Rect2i(o + Vector2i(5 + h % 6, 9), Vector2i(2, 2)), d0.darkened(0.15))
				img.set_pixelv(o + Vector2i(5 + h % 6, 9), d1)
