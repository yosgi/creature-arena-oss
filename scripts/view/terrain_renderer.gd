extends Node2D

# Each surface is baked once at pixel-art resolution. A common limestone
# perimeter marks the arena boundary and remains in place through terrain changes.

const ATLAS_PATH := "res://assets/terrain/kenney_roguelike_16px.png"
const SRC_TILE := 16
const SRC_PITCH := 17   # 16px + 1px 间距
const TRANSITION_TIME := 0.55

const T_WATER_ROCKS: Array[Vector2i] = [Vector2i(54, 23), Vector2i(55, 23)]
const COURTYARD_SURFACES := {
	"neutral": [Color("88704f"), Color("a88e64"), Color("7f694c")],
	"grass": [Color("526447"), Color("788258"), Color("4c654d")],
	"water": [Color("356366"), Color("507d7c"), Color("426e72")],
	"ice": [Color("5d7780"), Color("859c9b"), Color("7d979e")],
}

# 无图集时的纯色方案
const FALLBACK := {
	"electric": [Color("696858"), Color("636153")],
	"sand": [Color("d2b47c"), Color("c8a970")],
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
var _front_points := PackedVector2Array()
var _rim: Texture2D


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_front_points.resize(49)


func setup(p_arena_size: Vector2, p_tile_size: float) -> void:
	var step := maxf(4.0, p_tile_size)
	var rebuild := _textures.is_empty() or arena_size != p_arena_size or tile_size != step or use_atlas != _using_atlas
	arena_size = p_arena_size
	tile_size = step
	if rebuild:
		_textures.clear()
		_atlas_img = _load_atlas_image() if use_atlas else null
		_using_atlas = _atlas_img != null
		_rim = _bake_rim()
		for t: String in ["neutral", "grass", "water", "electric", "sand", "ice", "lava"]:
			_textures[t] = _bake(t)
		_atlas_img = null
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
	if ambient and (_current == "water" or (_previous == "water" and _blend < 1.0)):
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
	if ambient and (_current == "water" or (_previous == "water" and _blend < 1.0)):
		var a := 1.0 if _current == "water" else 1.0 - _blend
		if _current == "water" and _blend < 1.0:
			a = _blend
		_draw_water_shimmer(a)
	if ambient and _current in AMBIENT_TERRAINS:
		_draw_ambient(_current, _blend)
	if _blend < 1.0 and _previous != "":
		_draw_front()
	_draw_court()
	if _rim != null:
		draw_texture_rect(_rim, rect, false)


# Draw equal-opacity runs together so a finer transition stays inexpensive.
func _draw_wipe(cur_tex: Texture2D) -> void:
	var size := Vector2i(cur_tex.get_size())
	var step := SRC_TILE / 2 if ambient else SRC_TILE
	var px := arena_size / Vector2(size)
	for y in range(0, size.y, step):
		var start := 0
		var last := 0
		for x in range(0, size.x + step, step):
			var level := 0
			if x < size.x:
				level = roundi(_reveal_at((Vector2(x, y) + Vector2.ONE * step * 0.5) * px) * 10.0)
			if level == last:
				continue
			if last > 0:
				var src := Rect2(start, y, x - start, step)
				var alpha := float(last) / 10.0
				var sheen := 1.0 + 0.09 * sin(PI * alpha)
				var dst := Rect2(src.position * px, src.size * px)
				draw_texture_rect_region(cur_tex, dst, src, Color(sheen, sheen, sheen, alpha))
			start = x
			last = level


func _reveal_at(point: Vector2) -> float:
	var edge := minf(minf(point.x, arena_size.x - point.x), minf(point.y, arena_size.y - point.y))
	var distance := point.distance_to(_origin) / maxf(1.0, _max_dist)
	match _current:
		"grass":
			distance = edge / maxf(1.0, minf(arena_size.x, arena_size.y) * 0.5)
			distance += 0.05 * sin(point.x * 0.048 + point.y * 0.034)
		"water":
			distance = (point.x + point.y * 0.28 + sin(point.y * 0.046) * 10.0) / (arena_size.x + arena_size.y * 0.28 + 10.0)
		"ice":
			distance *= 1.0 - 0.19 * pow(absf(cos((point - _origin).angle() * 3.0)), 6.0)
	return clampf((_ease(_blend) * 1.19 - maxf(0.0, distance)) / 0.17, 0.0, 1.0)


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# 波前光环：半径与 _draw_wipe 相同，外圈地形色宽线 + 内侧白芯；点夹在场地矩形内（贴边成圆角矩形），收尾淡出
func _draw_front() -> void:
	var a := sin(PI * _blend)
	var inner := Rect2(Vector2(16, 16), arena_size - Vector2(32, 32))
	match _current:
		"grass":
			for i in (22 if ambient else 10):
				var row := float(i % 11 + 1) / 12.0
				var side := 1.0 if i < 11 else -1.0
				var distance := minf(arena_size.x, arena_size.y) * 0.5 * _ease(_blend)
				var x := arena_size.x * 0.5 + side * (arena_size.x * 0.5 - distance)
				var p := Vector2(x + sin(i * 4.4) * 11.0, row * arena_size.y)
				var size := 4.0 + float(i % 4) * 2.0
				if inner.has_point(p):
					for blade in [-1, 0, 1]:
						draw_line(p, p + Vector2(blade * 4.0, -size * a), Color("b4c289", a * 0.48), 1.6, true)
		"water":
			for i in 3:
				var run := PackedVector2Array()
				for step in 25:
					var y := lerpf(inner.position.y, inner.end.y, float(step) / 24.0)
					var x := (arena_size.x + arena_size.y * 0.28) * (_ease(_blend) * 1.19 - 0.07) - y * 0.28
					x += sin(y * 0.046) * 10.0 - i * 13.0
					if x >= inner.position.x and x <= inner.end.x:
						run.append(Vector2(x, y))
				if run.size() >= 2:
					draw_polyline(run, Color("b3d2ca", a * (0.40 - i * 0.10)), 2.7 - i * 0.5, true)
		"ice":
			var len := _ease(_blend) * _max_dist * 1.25
			for i in 6:
				var axis := Vector2.from_angle(float(i) * TAU / 6.0)
				var tip := _origin + axis * len
				if inner.has_point(tip):
					var branch := tip - axis * 18.0
					draw_line(branch, tip, Color("ecf6f3", a * 0.70), 2.0, true)
					for d in [-0.65, 0.65]:
						var twig := branch + axis.rotated(d) * 12.0
						if inner.has_point(twig):
							draw_line(branch, twig, Color("d7eaeb", a * 0.52), 1.3, true)
		_:
			if _front_points.size() < 2:
				_front_points.resize(49)
			var radius := _ease(_blend) * (_max_dist + tile_size * 1.5)
			if radius < 6.0:
				return
			var col: Color = TERRAIN_TINT.get(_current, Color.WHITE)
			for k in _front_points.size():
				var pt := _origin + Vector2.from_angle(TAU * float(k) / 48.0) * radius
				_front_points[k] = pt.clamp(inner.position, inner.end)
			draw_polyline(_front_points, Color(col, a * 0.32), 2.8, true)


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


# Scuffed markings leave the middle open for feet, trails and telegraphs.
func _draw_court() -> void:
	var center := arena_size * 0.5
	var col := Color("e9d6ac", 0.14 if _current == "neutral" else 0.11)
	for i in 8:
		var angle := TAU * float(i) / 8.0
		draw_arc(center, 60.0, angle + 0.08, angle + 0.51, 12, col, 1.8, true)
	for sign_side in [-1.0, 1.0]:
		var axis := Vector2(sign_side, 0)
		draw_line(center + axis * (arena_size.x * 0.5 - 22.0), center + axis * (arena_size.x * 0.5 - 52.0), col, 2.0, true)
	draw_circle(center, 2.6, col, true)


func _draw_water_shimmer(alpha: float) -> void:
	if alpha <= 0.01:
		return
	var inner := Rect2(Vector2(13, 19), arena_size - Vector2(26, 38))
	for i in 18:
		var hx := float(_hash(i, 7, 3) % 1000) / 1000.0
		var hy := float(_hash(i, 11, 5) % 1000) / 1000.0
		var speed := 8.0 + float(i % 5) * 2.0
		var x := inner.position.x + fposmod(hx * inner.size.x + _time * speed, inner.size.x)
		var y := inner.position.y + hy * inner.size.y + sin(_time * 0.8 + i) * 4.0
		var phase := 0.5 + 0.5 * sin(_time * 1.3 + float(i))
		var length := minf(19.0 + 19.0 * phase, inner.end.x - x)
		if length >= 8.0:
			var p := Vector2(x, y)
			var tint := Color("c7e1d4", alpha * (0.14 + 0.16 * phase))
			draw_polyline(PackedVector2Array([p, p + Vector2(length * 0.4, -2.0), p + Vector2(length, 0)]), tint, 1.8, true)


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
	if COURTYARD_SURFACES.has(terrain):
		_bake_courtyard(img, terrain)
	else:
		_bake_fallback(img, terrain, grid)
	return ImageTexture.create_from_image(img)


func _bake_courtyard(img: Image, terrain: String) -> void:
	var size := img.get_size()
	var palette: Array = COURTYARD_SURFACES[terrain]
	var shadow: Color = palette[0]
	var light: Color = palette[1]
	var accent: Color = palette[2]
	for y in range(0, size.y, 2):
		for x in range(0, size.x, 2):
			var uv := Vector2(float(x) / size.x, float(y) / size.y)
			var middle := 1.0 - clampf(uv.distance_to(Vector2(0.43, 0.45)) * 1.55, 0.0, 1.0)
			var light_angle := smoothstep(-0.1, 0.24, uv.x - uv.y * 0.51) * (1.0 - smoothstep(0.28, 0.62, uv.x - uv.y * 0.51))
			var drift := sin(uv.x * 12.0 - uv.y * 5.0) * cos(uv.y * 10.0)
			var tone := shadow.lerp(light, clampf(middle * 0.63 + light_angle * 0.26 + drift * 0.06 + 0.09, 0.0, 1.0))
			if terrain in ["water", "ice"]:
				var streak := pow(0.5 + 0.5 * sin(y * (0.12 if terrain == "water" else 0.06) - x * 0.032 + drift * 0.7), 5.0)
				tone = tone.lerp(accent.lightened(0.27), streak * (0.31 if terrain == "water" else 0.21))
			img.fill_rect(Rect2i(x, y, 2, 2), tone)
	var bounds := Rect2i(Vector2i(3, 3), size - Vector2i(6, 6))
	var pitch := 8 if terrain == "grass" else 10
	for y in range(3, size.y - 3, pitch):
		for x in range(3, size.x - 3, pitch):
			var px := Vector2i(mini(size.x - 4, x + _hash(x, y, 52) % pitch), mini(size.y - 4, y + _hash(x, y, 37) % pitch))
			var edge := mini(mini(px.x, size.x - px.x), mini(px.y, size.y - px.y))
			var roll := _hash(x, y, 8) % 100
			var base := img.get_pixelv(px)
			if terrain == "grass" and roll < (66 if edge < 25 else 12):
				var h := 1 + roll % 4
				img.fill_rect(Rect2i(px + Vector2i(-1, 0), Vector2i(4, 2)).intersection(bounds), base.darkened(0.16))
				var stem := base.lerp(Color("a2a670"), 0.43)
				for i in 3:
					img.fill_rect(Rect2i(px + Vector2i(i, -h - i % 2), Vector2i(1, h + i % 2)).intersection(bounds), stem)
			elif terrain == "ice" and roll < (49 if edge < 35 else 14):
				for i in 4 + roll % 5:
					var pt := px + Vector2i(i, i / 2 + i % 2)
					if bounds.has_point(pt):
						img.set_pixelv(pt, base.lerp(Color("d2e5e2"), 0.28))
						if i > 1 and i < 5 and bounds.has_point(pt + Vector2i(0, -i)):
							img.set_pixelv(pt + Vector2i(0, -i), base.lerp(Color("cadcdb"), 0.17))
			elif terrain == "neutral" and roll < (79 if edge < 31 else 32):
				img.fill_rect(Rect2i(px, Vector2i(1 + roll % 4, 1)).intersection(bounds), base.darkened(0.11 if edge >= 31 else 0.22))
				if edge < 23 and roll % 3 == 0:
					img.fill_rect(Rect2i(px - Vector2i(0, 1), Vector2i(2 + roll % 4, 1)).intersection(bounds), base.lightened(0.17))
	if _atlas_img != null and terrain == "water":
		for center in [Vector2i(12, 25), size - Vector2i(29, 35)]:
			var cell: Vector2i = T_WATER_ROCKS[_hash(center.x, center.y, 19) % T_WATER_ROCKS.size()]
			# Keep the warm stone pixels and composite them into the shallow water.
			for y in SRC_TILE:
				for x in SRC_TILE:
					var at: Vector2i = center + Vector2i(x, y)
					var stone := _atlas_img.get_pixelv(cell * SRC_PITCH + Vector2i(x, y))
					if stone.a > 0.1 and stone.r > stone.b * 1.15 and bounds.has_point(at):
						img.set_pixelv(at, img.get_pixelv(at).lerp(stone.darkened(0.14), 0.64))


func _bake_rim() -> Texture2D:
	var size := _grid_size() * SRC_TILE
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var edges := [
		Rect2i(0, 0, size.x, 11), Rect2i(0, size.y - 9, size.x, 9),
		Rect2i(0, 11, 8, size.y - 20), Rect2i(size.x - 8, 11, 8, size.y - 20),
	]
	for edge_index in edges.size():
		var edge: Rect2i = edges[edge_index]
		var horizontal := edge_index < 2
		var length := edge.size.x if horizontal else edge.size.y
		var cursor := 0
		img.fill_rect(edge, Color("232d2a"))
		while cursor < length:
			var span := mini(13 + _hash(cursor, edge_index, 11) % 15, length - cursor)
			var block := Rect2i(edge.position + (Vector2i(cursor, 0) if horizontal else Vector2i(0, cursor)),
				Vector2i(span, edge.size.y) if horizontal else Vector2i(edge.size.x, span))
			var tint := Color("46504a").lerp(Color("6f7160"), float(_hash(cursor, edge_index, 18) % 9) / 12.0)
			if span >= 4:
				img.fill_rect(block.grow(-1), tint)
				img.fill_rect(Rect2i(block.position + Vector2i(2, 1), Vector2i(block.size.x - 3, 1)), tint.lightened(0.23))
				img.fill_rect(Rect2i(block.position + Vector2i(1, block.size.y - 3), Vector2i(block.size.x - 2, 2)), tint.darkened(0.31))
				if span >= 14:
					img.fill_rect(Rect2i(block.position + Vector2i(4, 4), Vector2i(3, 1)), tint.darkened(0.20))
			cursor += span
	var shade := Color("242c23", 0.32)
	img.fill_rect(Rect2i(8, 11, size.x - 16, 3), shade)
	img.fill_rect(Rect2i(8, 14, size.x - 16, 2), Color(shade, 0.15))
	for i in 4:
		var at := Vector2i(4 if i % 2 == 0 else size.x - 17, 4 if i < 2 else size.y - 17)
		img.fill_rect(Rect2i(at, Vector2i(13, 13)), Color("303a31"))
		img.fill_rect(Rect2i(at + Vector2i.ONE, Vector2i(11, 10)), Color("6d725f"))
		img.fill_rect(Rect2i(at + Vector2i(2, 1), Vector2i(9, 1)), Color("a39778"))
		img.fill_rect(Rect2i(at + Vector2i(3, 4), Vector2i(6, 1)), Color("4f5647"))
		img.fill_rect(Rect2i(at + Vector2i(5, 3), Vector2i(2, 5)), Color("4f5647"))
		for n in 4:
			var chip := at + Vector2i((n * 7 + i) % 13, 14 + n % 3 if i < 2 else -2 - n % 3)
			img.fill_rect(Rect2i(chip, Vector2i(2, 1)), Color("84806a", 0.72))
	return ImageTexture.create_from_image(img)


func _bake_fallback(img: Image, terrain: String, grid: Vector2i) -> void:
	var cols: Array = FALLBACK[terrain]
	var c0: Color = cols[0]
	var c1: Color = cols[1]
	for y in grid.y:
		for x in grid.x:
			var r := Rect2i(x * SRC_TILE, y * SRC_TILE, SRC_TILE, SRC_TILE)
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
