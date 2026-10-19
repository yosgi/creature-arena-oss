extends Node2D

# 一次性特效层（世界坐标，线性过滤）：近战粒子贴图、命中/出入场圆环、火花、全场地形波纹。
# 粒子源图是 512×512 静态图，首次使用时缩到 128×128 并缓存，避免无 mipmap 的大比例缩小闪烁。
# 特效条目存在数组中逐帧推进，结束后原地交换删除；无特效时不重绘。

const PARTICLE_CACHE_SIZE := 128
const MAX_EFFECTS := 64

enum Kind { PARTICLE, RING, SPARKS, FIELD_WAVE, BEAM }

var arena_rect := Rect2(0, 0, 480, 576)

var _effects: Array[Dictionary] = []
var _tex_cache: Dictionary = {}       # path -> Texture2D 或 null（缺失）
var _wave_points := PackedVector2Array()
var _had_effects := false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_wave_points.resize(49)


func clear() -> void:
	_effects.clear()
	queue_redraw()


func effect_count() -> int:
	return _effects.size()


# 读取并缩小粒子贴图；缺失返回 null（调用方画纯色替代）
func get_particle_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var result: Texture2D = null
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			result = tex
			if tex.get_width() > PARTICLE_CACHE_SIZE:
				var img := tex.get_image()
				if img != null and not img.is_empty():
					if img.is_compressed():
						img.decompress()
					if not img.is_compressed():
						img.convert(Image.FORMAT_RGBA8)
						img.resize(PARTICLE_CACHE_SIZE, PARTICLE_CACHE_SIZE, Image.INTERPOLATE_LANCZOS)
						result = ImageTexture.create_from_image(img)
	_tex_cache[path] = result
	return result


func _push(e: Dictionary) -> void:
	if _effects.size() >= MAX_EFFECTS:
		_effects.remove_at(0)
	_effects.append(e)
	queue_redraw()


# 静态粒子贴图：放大并淡出（近战命中）
func spawn_particle(path: String, pos: Vector2, rotation_rad: float, size: float, color: Color, life: float = 0.38) -> void:
	var tex := get_particle_texture(path)
	if tex == null:
		# 贴图缺失：用彩色圆点 + 圆环替代
		spawn_ring(pos, size * 0.15, size * 0.5, color, 4.0, life)
		spawn_sparks(pos, color, 8, size * 0.55, life)
		return
	_push({"kind": Kind.PARTICLE, "tex": tex, "pos": pos, "rot": rotation_rad, "s0": size * 0.75, "s1": size * 1.15, "color": color, "life": life, "t": 0.0})


func spawn_ring(pos: Vector2, r0: float, r1: float, color: Color, width: float = 3.0, life: float = 0.35, squash: float = 1.0) -> void:
	_push({"kind": Kind.RING, "pos": pos, "r0": r0, "r1": r1, "color": color, "width": width, "life": life, "t": 0.0, "squash": squash})


func spawn_sparks(pos: Vector2, color: Color, count: int, reach: float, life: float = 0.3) -> void:
	_push({"kind": Kind.SPARKS, "pos": pos, "color": color, "n": count, "reach": reach, "life": life, "t": 0.0, "seed": randi() % 997})


# 出入场光柱
func spawn_beam(pos: Vector2, color: Color, life: float = 0.45) -> void:
	_push({"kind": Kind.BEAM, "pos": pos, "color": color, "life": life, "t": 0.0})


# 全场波纹：从 origin 扩散，圆环被夹在场地矩形内，最终贴边成圆角矩形
func spawn_field_wave(origin: Vector2, color: Color, life: float = 0.9) -> void:
	_push({"kind": Kind.FIELD_WAVE, "pos": origin, "color": color, "life": life, "t": 0.0})


func _process(delta: float) -> void:
	if _effects.is_empty():
		if _had_effects:
			_had_effects = false
			queue_redraw()
		return
	_had_effects = true
	var i := 0
	while i < _effects.size():
		var e: Dictionary = _effects[i]
		var t: float = float(e["t"]) + delta
		e["t"] = t
		if t >= float(e["life"]):
			_effects[i] = _effects[_effects.size() - 1]
			_effects.pop_back()
		else:
			i += 1
	queue_redraw()


func _draw() -> void:
	for e in _effects:
		var p: float = clampf(float(e["t"]) / float(e["life"]), 0.0, 1.0)
		var kind: int = int(e["kind"])
		var pos: Vector2 = e["pos"]
		var color: Color = e["color"]
		match kind:
			Kind.PARTICLE:
				var tex: Texture2D = e["tex"]
				var s: float = lerpf(float(e["s0"]), float(e["s1"]), 1.0 - (1.0 - p) * (1.0 - p))
				var a: float = 1.0 - p * p
				draw_set_transform(pos, float(e["rot"]), Vector2.ONE)
				# 叠两次：底层彩色、上层白色核心，模拟加色发光
				draw_texture_rect(tex, Rect2(Vector2(-s, -s) * 0.5, Vector2(s, s)), false, Color(color, a))
				draw_texture_rect(tex, Rect2(Vector2(-s, -s) * 0.35, Vector2(s, s) * 0.7), false, Color(1, 1, 1, a * 0.8))
				draw_set_transform_matrix(Transform2D.IDENTITY)
			Kind.RING:
				var r: float = lerpf(float(e["r0"]), float(e["r1"]), 1.0 - (1.0 - p) * (1.0 - p))
				var sq: float = float(e["squash"])
				draw_set_transform(pos, 0.0, Vector2(1.0, sq))
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color(color, 1.0 - p), float(e["width"]) * (1.0 - p * 0.5), true)
				draw_set_transform_matrix(Transform2D.IDENTITY)
			Kind.SPARKS:
				var n: int = int(e["n"])
				var reach: float = float(e["reach"])
				var sd: int = int(e["seed"])
				for k in n:
					var ang := TAU * float(k) / float(n) + float((sd + k * 37) % 100) * 0.02
					var dir := Vector2(cos(ang), sin(ang))
					var d0 := reach * (0.25 + 0.75 * p)
					var d1 := d0 + reach * 0.3 * (1.0 - p)
					draw_line(pos + dir * d0, pos + dir * d1, Color(color.lightened(0.3), 1.0 - p), 3.0)
			Kind.BEAM:
				var a2: float = sin(p * PI)
				var w: float = 34.0 * (1.0 - p * 0.6)
				draw_rect(Rect2(pos.x - w * 0.5, pos.y - 130.0, w, 130.0), Color(color, 0.35 * a2))
				draw_rect(Rect2(pos.x - w * 0.18, pos.y - 130.0, w * 0.36, 130.0), Color(1, 1, 1, 0.55 * a2))
			Kind.FIELD_WAVE:
				_draw_field_wave(pos, color, p)


func _draw_field_wave(origin: Vector2, color: Color, p: float) -> void:
	var max_r := arena_rect.size.length()
	var ease_p := 1.0 - (1.0 - p) * (1.0 - p)
	var a := 1.0 - p
	# 整场先轻微染色，再由扩散圆环收尾
	draw_rect(arena_rect, Color(color, 0.08 * a))
	for ring in 2:
		var r := max_r * ease_p - float(ring) * 36.0
		if r <= 4.0:
			continue
		var n := _wave_points.size()
		for k in n:
			var ang := TAU * float(k) / float(n - 1)
			var pt := origin + Vector2(cos(ang), sin(ang)) * r
			pt.x = clampf(pt.x, arena_rect.position.x + 3.0, arena_rect.end.x - 3.0)
			pt.y = clampf(pt.y, arena_rect.position.y + 3.0, arena_rect.end.y - 3.0)
			_wave_points[k] = pt
		draw_polyline(_wave_points, Color(color.lightened(0.35), a * (0.9 - 0.4 * float(ring))), 6.0 - float(ring) * 2.0, true)
