extends Node2D

# 一次性特效层（显示坐标，见 arena_view）：近战粒子贴图、命中/出入场圆环、火花、全场地形波纹，
# v2 增加绝招结算（圆形落雷 / 直线光束，使用 moves.*.vfx 序列帧放大）、取消碎裂、序列帧单次播放；
# v3 增加木桶碎片（DEBRIS）、进化光柱（PILLARS）、突进残影（STREAK）、治疗十字（PLUS）、护盾罩（DOME）、齐射扇形（FAN）。
# 粒子源图是 512×512 静态图，首次使用时缩到 128×128 并缓存，避免无 mipmap 的大比例缩小闪烁。
# pixel = true 的实例用最近邻过滤（像素序列帧放大不糊），arena_view 用它承载绝招与护盾特效。
# 特效条目存在数组中逐帧推进，结束后原地交换删除；无特效时不重绘。

const PARTICLE_CACHE_SIZE := 128
const MAX_EFFECTS := 64
const FRAME_CELL_MAX := 64        # 序列帧单元格边长上限：高 ≤64 的横条按"高 = 帧宽"切；更高的图按 64 网格切

enum Kind { PARTICLE, RING, SPARKS, FIELD_WAVE, BEAM, SIG_CIRCLE, SIG_LINE, SHARDS, FRAMES, DEBRIS, PILLARS, STREAK, PLUS, DOME, FAN, ELEMENTAL }

var arena_rect := Rect2(0, 0, 480, 576)
var pixel := false
# 特效密度（0.3–1.0）：2v2 / 同屏单位多时由画面层降低，粒子数量与同时存在的特效上限按比例减少（低端手机帧率）
var density := 1.0

var _effects: Array[Dictionary] = []
var _tex_cache: Dictionary = {}       # path -> Texture2D 或 null（缺失）
var _frames_cache: Dictionary = {}    # path -> {tex, regions} 或 {}（缺失）
var _wave_points := PackedVector2Array()
var _had_effects := false
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if pixel else CanvasItem.TEXTURE_FILTER_LINEAR
	_wave_points.resize(49)


# 读取序列帧：返回 {tex, regions: Array[Rect2]}；缺失返回 {}。
# 规则：正方形且边长 > 64 → 整张单帧（粒子大图）；高 ≤ 64 → 横条，帧边长 = 高；否则按 64 网格行优先切。
func get_frames(path: String) -> Dictionary:
	if _frames_cache.has(path):
		return _frames_cache[path]
	var info: Dictionary = {}
	if path != "" and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null and tex.get_height() > 0:
			var w: int = tex.get_width()
			var h: int = tex.get_height()
			var regions: Array[Rect2] = []
			if w == h and h > FRAME_CELL_MAX:
				regions.append(Rect2(0, 0, w, h))
			else:
				var cell: int = h if h <= FRAME_CELL_MAX else FRAME_CELL_MAX
				for row in maxi(1, h / cell):
					for col in maxi(1, w / cell):
						regions.append(Rect2(col * cell, row * cell, cell, cell))
			info = {"tex": tex, "regions": regions}
	_frames_cache[path] = info
	return info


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
	var cap: int = maxi(16, roundi(float(MAX_EFFECTS) * clampf(density, 0.3, 1.0)))
	while _effects.size() >= cap:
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
	_push({"kind": Kind.SPARKS, "pos": pos, "color": color, "n": _scaled(count), "reach": reach, "life": life, "t": 0.0, "seed": randi() % 997})


# 属性命中符号叠在原有贴图上；形状、运动方向与颜色一起区分属性。
func spawn_elemental_impact(element: String, pos: Vector2, color: Color, scale: float = 1.0, life: float = 0.52) -> void:
	_push({"kind": Kind.ELEMENTAL, "element": element, "pos": pos, "color": color, "scale": scale, "life": life, "t": 0.0})


# 出入场光柱
func spawn_beam(pos: Vector2, color: Color, life: float = 0.45) -> void:
	_push({"kind": Kind.BEAM, "pos": pos, "color": color, "life": life, "t": 0.0})


# 绝招结算：圆形区域（中心爆闪 + 冲击环 + 落雷折线 + 放大序列帧）
func spawn_signature_circle(center: Vector2, radius: float, color: Color, frames: Dictionary, life: float = 0.75, element: String = "electric") -> void:
	_push({"kind": Kind.SIG_CIRCLE, "pos": center, "radius": radius, "color": color, "frames": frames, "life": life, "t": 0.0, "element": element, "seed": randi() % 997})


# 绝招结算：直线光束（外辉 + 白芯 + 沿方向滚动平铺的序列帧 + 末端冲击）
func spawn_signature_line(origin: Vector2, dir: Vector2, length: float, width: float, color: Color, frames: Dictionary, life: float = 0.7) -> void:
	_push({"kind": Kind.SIG_LINE, "pos": origin, "dir": dir.normalized(), "length": length, "width": width, "color": color, "frames": frames, "life": life, "t": 0.0})


# 碎裂：沿给定轮廓点生成碎片向外飞散并下落淡出（绝招取消）
func spawn_shards(points: PackedVector2Array, center: Vector2, color: Color, life: float = 0.6) -> void:
	_push({"kind": Kind.SHARDS, "pos": center, "points": points, "color": color, "life": life, "t": 0.0})


# 序列帧单次播放（护盾展开等）
func spawn_frames(pos: Vector2, size: float, frames: Dictionary, color: Color, life: float = 0.4) -> void:
	if frames.is_empty():
		spawn_ring(pos, size * 0.2, size * 0.5, color, 4.0, life)
		return
	_push({"kind": Kind.FRAMES, "pos": pos, "size": size, "frames": frames, "color": color, "life": life, "t": 0.0})


# 全场波纹：从 origin 扩散，圆环被夹在场地矩形内，最终贴边成圆角矩形
func spawn_field_wave(origin: Vector2, color: Color, life: float = 0.9) -> void:
	_push({"kind": Kind.FIELD_WAVE, "pos": origin, "color": color, "life": life, "t": 0.0})


# 木桶碎片：木板块向外上抛、受重力下落、旋转淡出
func spawn_debris(pos: Vector2, color: Color, count: int = 10, life: float = 0.75) -> void:
	_push({"kind": Kind.DEBRIS, "pos": pos, "color": color, "n": _scaled(count), "life": life, "t": 0.0, "seed": randi() % 997})


# 进化：数道光柱自脚下升起 + 上升光点
func spawn_pillars(pos: Vector2, color: Color, life: float = 1.0) -> void:
	_push({"kind": Kind.PILLARS, "pos": pos, "color": color, "life": life, "t": 0.0, "seed": randi() % 997})


# 突进：起点到终点的粗拖尾 + 等距残影圈
func spawn_streak(from: Vector2, to: Vector2, color: Color, life: float = 0.45) -> void:
	_push({"kind": Kind.STREAK, "pos": from, "to": to, "color": color, "life": life, "t": 0.0})


# 治疗：绿色十字在目标周围上升淡出
func spawn_plus(pos: Vector2, color: Color, count: int = 6, life: float = 0.9) -> void:
	_push({"kind": Kind.PLUS, "pos": pos, "color": color, "n": _scaled(count), "life": life, "t": 0.0, "seed": randi() % 997})


# 护盾罩：六边形罩展开后保持并淡出
func spawn_dome(pos: Vector2, radius: float, color: Color, life: float = 0.8) -> void:
	_push({"kind": Kind.DOME, "pos": pos, "radius": radius, "color": color, "life": life, "t": 0.0})


# 齐射：从 pos 沿 dir 展开 count 条扇形射线
func spawn_fan(pos: Vector2, dir: Vector2, spread_rad: float, count: int, length: float, color: Color, life: float = 0.4) -> void:
	_push({"kind": Kind.FAN, "pos": pos, "dir": dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP, "spread": spread_rad,
		"n": maxi(1, count), "length": length, "color": color, "life": life, "t": 0.0})


# 按密度缩减的粒子数（至少 2，保留可见反馈）
func _scaled(count: int) -> int:
	if density >= 0.999:
		return count
	return maxi(2, roundi(float(count) * clampf(density, 0.3, 1.0)))


func has_kind(kind: int) -> bool:
	for e in _effects:
		if int(e["kind"]) == kind:
			return true
	return false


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
			Kind.SIG_CIRCLE:
				_draw_sig_circle(e, p)
			Kind.SIG_LINE:
				_draw_sig_line(e, p)
			Kind.SHARDS:
				_draw_shards(e, p)
			Kind.FRAMES:
				var fr: Dictionary = e["frames"]
				var regions: Array[Rect2] = fr["regions"]
				var idx: int = mini(int(p * float(regions.size())), regions.size() - 1)
				var sz: float = float(e["size"])
				draw_texture_rect_region(fr["tex"], Rect2(pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), regions[idx], Color(1, 1, 1, 1.0 - p * p))
			Kind.DEBRIS:
				_draw_debris(e, p)
			Kind.PILLARS:
				_draw_pillars(e, p)
			Kind.STREAK:
				_draw_streak(e, p)
			Kind.PLUS:
				_draw_plus(e, p)
			Kind.DOME:
				_draw_dome(e, p)
			Kind.FAN:
				_draw_fan(e, p)
			Kind.ELEMENTAL:
				_draw_elemental(e, p)


# 低密度几何叠层：手机小屏也能从轮廓辨认招式属性。
func _draw_elemental(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var element: String = e["element"]
	var scale: float = float(e["scale"])
	var a := 1.0 - p
	var r := (13.0 + 24.0 * p) * scale
	match element:
		"fire":
			for k in 5:
				var x := float(k - 2) * 8.0 * scale
				var foot := c + Vector2(x, 7.0 * scale)
				var tip := c + Vector2(x * 0.5, -(18.0 + float(k % 3) * 8.0) * scale - 22.0 * p * scale)
				draw_colored_polygon(PackedVector2Array([foot + Vector2(-5, 0) * scale, foot + Vector2(5, 0) * scale, tip]), Color(col, a * 0.8))
		"water":
			for k in 6:
				var ang := TAU * float(k) / 6.0
				var q := c + Vector2(cos(ang), sin(ang) * 0.6) * r
				draw_circle(q, (4.0 + float(k % 2) * 2.0) * scale * a, Color(col.lightened(0.35), a))
			draw_arc(c, r * 0.8, 0.0, TAU, 24, Color(col, a * 0.7), 3.0 * scale, true)
		"electric":
			for k in 4:
				var ang := TAU * float(k) / 4.0 + PI * 0.25
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var tip := c + d * r * 1.55
				draw_polyline(PackedVector2Array([c, c + d * r * 0.6 + n * 7.0 * scale, c + d * r * 0.9 - n * 5.0 * scale, tip]), Color(col.lightened(0.3), a), 4.0 * scale, true)
		"grass", "bug":
			for k in 5:
				var ang := TAU * float(k) / 5.0 + p * (0.5 if element == "bug" else -0.3)
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var q := c + d * r
				draw_colored_polygon(PackedVector2Array([q - d * 9.0 * scale, q + n * 6.0 * scale, q + d * 12.0 * scale, q - n * 6.0 * scale]), Color(col, a * 0.85))
		"rock", "ground":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * r
				if element == "rock":
					draw_colored_polygon(PackedVector2Array([q + Vector2(-5, 4) * scale, q + Vector2(0, -7) * scale, q + Vector2(7, -2) * scale, q + Vector2(5, 6) * scale]), Color(col, a))
				else:
					draw_circle(q + Vector2(0, 7.0 * p) * scale, 6.0 * scale * a, Color(col, a * 0.75))
		"poison":
			for k in 5:
				var q := c + Vector2(float(k - 2) * 12.0, -r * (0.4 + float(k % 3) * 0.25)) * scale
				draw_arc(q, (5.0 + float(k % 2) * 3.0) * scale, 0.0, TAU, 16, Color(col, a), 2.5 * scale, true)
		"psychic", "ghost":
			for k in 3:
				var rr := r * (0.5 + float(k) * 0.27)
				draw_arc(c, rr, p * TAU + float(k), p * TAU + float(k) + PI * 1.3, 24, Color(col, a * (1.0 - float(k) * 0.2)), (4.0 - float(k)) * scale, true)
		"fairy":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var q := c + Vector2(cos(ang), sin(ang)) * r
				draw_line(q + Vector2(-6, 0) * scale, q + Vector2(6, 0) * scale, Color(col, a), 2.5 * scale)
				draw_line(q + Vector2(0, -6) * scale, q + Vector2(0, 6) * scale, Color(col, a), 2.5 * scale)
		"fighting", "normal":
			for k in 3:
				var q := c + Vector2(-15.0 + float(k) * 13.0, -r * 0.5 + float(k) * 5.0) * scale
				draw_line(q, q + Vector2(18, 21) * scale, Color(col, a), (5.0 if element == "fighting" else 3.0) * scale)


func _frame_at(frames: Dictionary, t: float, fps: float) -> int:
	var regions: Array[Rect2] = frames["regions"]
	return int(t * fps) % regions.size()


func _draw_sig_circle(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var r: float = float(e["radius"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# 1. 爆闪：前 20% 整个区域白 → 类型色
	if p < 0.25:
		var k := 1.0 - p / 0.25
		draw_circle(c, r, Color(col.lerp(Color.WHITE, k), 0.55 * k + 0.2))
	# 2. 冲击环两道
	for ring in 2:
		var rp := clampf(p * 1.4 - float(ring) * 0.18, 0.0, 1.0)
		if rp <= 0.0:
			continue
		var rr := r * (0.5 + 0.9 * (1.0 - (1.0 - rp) * (1.0 - rp)))
		draw_arc(c, rr, 0.0, TAU, 48, Color(col.lightened(0.4), 1.0 - rp), 8.0 * (1.0 - rp) + 2.0, true)
	# 3. 落雷折线（前 45%）
	if p < 0.45 and str(e.get("element", "electric")) == "electric":
		var a := 1.0 - p / 0.45
		var sd: int = int(e["seed"])
		for k in 5:
			var ang := TAU * float(k) / 5.0 + float((sd + k * 31) % 50) * 0.02
			var foot := c + Vector2(cos(ang), sin(ang) * 0.6) * r * 0.55
			var top := foot + Vector2(0, -150.0)
			var prev := top
			for j in range(1, 6):
				var q := float(j) / 5.0
				var jitter := float(((sd + k * 17 + j * 13) % 9) - 4) * 4.0
				var nxt := top.lerp(foot, q) + Vector2(jitter, 0)
				draw_line(prev, nxt, Color(col.lightened(0.5), a), 5.0)
				draw_line(prev, nxt, Color(1, 1, 1, a), 2.0)
				prev = nxt
	# 4. 放大序列帧
	if not (e["frames"] as Dictionary).is_empty():
		var fr: Dictionary = e["frames"]
		var regions: Array[Rect2] = fr["regions"]
		var idx := _frame_at(fr, t, 16.0)
		var s := r * 2.5
		var a2 := 1.0 if p < 0.7 else 1.0 - (p - 0.7) / 0.3
		draw_texture_rect_region(fr["tex"], Rect2(c - Vector2(s, s) * 0.5, Vector2(s, s)), regions[idx], Color(1.4, 1.4, 1.4, a2))
	else:
		draw_circle(c, r * (1.0 - p) * 0.6, Color(1, 1, 1, 0.7 * (1.0 - p)))


func _draw_sig_line(e: Dictionary, p: float) -> void:
	var o: Vector2 = e["pos"]
	var d: Vector2 = e["dir"]
	var n := Vector2(-d.y, d.x)
	var length: float = float(e["length"])
	var w: float = float(e["width"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# 光束先在 15% 内射到末端，再保持并在末段收窄淡出
	var reach := length * clampf(p / 0.15, 0.0, 1.0)
	var fade := 1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35
	var ww := w * (1.0 if p < 0.65 else fade)
	_fill_quad(o, d, n, reach, ww * 1.25, Color(col, 0.35 * fade))
	_fill_quad(o, d, n, reach, ww * 0.8, Color(col.lightened(0.2), 0.75 * fade))
	_fill_quad(o, d, n, reach, ww * 0.3, Color(1, 1, 1, 0.9 * fade))
	if not (e["frames"] as Dictionary).is_empty() and reach > 1.0:
		var fr: Dictionary = e["frames"]
		var regions: Array[Rect2] = fr["regions"]
		var tile := maxf(16.0, ww * 0.9)
		var scroll := fmod(t * 420.0, tile)
		var count := int(reach / tile) + 1
		for k in count:
			var along := float(k) * tile + scroll - tile * 0.5
			if along < 0.0 or along > reach - tile * 0.3:
				continue
			var idx := (_frame_at(fr, t, 14.0) + k) % regions.size()
			draw_set_transform(o + d * along, d.angle(), Vector2.ONE)
			draw_texture_rect_region(fr["tex"], Rect2(-tile * 0.5, -tile * 0.5, tile, tile), regions[idx], Color(1.2, 1.2, 1.2, fade))
		draw_set_transform_matrix(Transform2D.IDENTITY)
	if p >= 0.15:
		var ip := (p - 0.15) / 0.85
		draw_arc(o + d * length, w * (0.4 + 0.8 * ip), 0.0, TAU, 32, Color(col.lightened(0.4), 1.0 - ip), 6.0 * (1.0 - ip) + 1.0, true)


func _fill_quad(o: Vector2, d: Vector2, n: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5 or width <= 0.5:
		return
	var h := width * 0.5
	_quad[0] = o + n * h
	_quad[1] = o + d * length + n * h
	_quad[2] = o + d * length - n * h
	_quad[3] = o - n * h
	draw_colored_polygon(_quad, col)


func _draw_shards(e: Dictionary, p: float) -> void:
	var pts: PackedVector2Array = e["points"]
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var a := 1.0 - p
	for k in pts.size():
		var base: Vector2 = pts[k]
		var out := (base - c).normalized()
		if out.length_squared() < 0.01:
			out = Vector2(cos(float(k)), sin(float(k)))
		var disp := out * 40.0 * p + Vector2(0, 90.0 * p * p)
		var tang := Vector2(-out.y, out.x) * 9.0
		var spin := float(k % 3 - 1) * p * 1.5
		var a0 := base + disp + tang.rotated(spin)
		var a1 := base + disp - tang.rotated(spin)
		draw_line(a0, a1, Color(col, a), 4.0)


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


func _draw_debris(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var t: float = float(e["t"])
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 29) % 40) * 0.03
		var spd := 70.0 + float((sd + k * 13) % 50)
		var off := Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.5 * t - 150.0 * t + 380.0 * t * t)
		var q := c + off
		var rot := float(k % 2 * 2 - 1) * t * 9.0
		var hw := 5.0 + float(k % 3)
		var hh := 2.5
		var ax := Vector2(cos(rot), sin(rot))
		var ay := Vector2(-ax.y, ax.x)
		var poly := PackedVector2Array([q - ax * hw - ay * hh, q + ax * hw - ay * hh, q + ax * hw + ay * hh, q - ax * hw + ay * hh])
		draw_colored_polygon(poly, Color(col.darkened(0.15 * float(k % 3)), a))
	if p < 0.35:
		var k2 := 1.0 - p / 0.35
		draw_circle(c, 26.0 * (1.0 - k2 * 0.5), Color(1, 0.95, 0.8, 0.45 * k2))


func _draw_pillars(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var sd: int = int(e["seed"])
	var a: float = sin(p * PI)
	for k in 3:
		var x := c.x + (float(k) - 1.0) * 18.0
		var h := 140.0 * minf(1.0, p * 2.5) * (1.0 if k == 1 else 0.75)
		var w := (14.0 if k == 1 else 8.0) * (1.0 - p * 0.4)
		draw_rect(Rect2(x - w * 0.5, c.y - h, w, h), Color(col, 0.35 * a))
		draw_rect(Rect2(x - w * 0.18, c.y - h, w * 0.36, h), Color(1, 1, 1, 0.6 * a))
	for k in 10:
		var ph := fmod(p * 1.6 + float((sd + k * 17) % 100) / 100.0, 1.0)
		var x2 := c.x + float(((sd + k * 23) % 60) - 30)
		var y2 := c.y - ph * 120.0
		draw_circle(Vector2(x2, y2), 2.5, Color(col.lightened(0.5), (1.0 - ph) * a))


func _draw_streak(e: Dictionary, p: float) -> void:
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	var col: Color = e["color"]
	var a := 1.0 - p
	draw_line(a0, b0, Color(col, 0.35 * a), 22.0 * (1.0 - p * 0.5))
	draw_line(a0, b0, Color(1, 1, 1, 0.6 * a), 6.0 * (1.0 - p * 0.5))
	for k in 4:
		var q := a0.lerp(b0, float(k + 1) / 5.0)
		draw_arc(q, 14.0 + 6.0 * p, 0.0, TAU, 20, Color(col, a * (0.3 + 0.15 * float(k))), 3.0, true)


func _draw_plus(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	for k in n:
		var ph := clampf(p * 1.3 - float(k) * 0.05, 0.0, 1.0)
		if ph <= 0.0:
			continue
		var x := c.x + float(((sd + k * 31) % 50) - 25)
		var y := c.y - ph * 60.0 + float((sd + k * 7) % 12)
		var s := 5.0
		var cc := Color(col, 1.0 - ph)
		draw_line(Vector2(x - s, y), Vector2(x + s, y), cc, 3.0)
		draw_line(Vector2(x, y - s), Vector2(x, y + s), cc, 3.0)


func _draw_dome(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["radius"]) * (0.6 + 0.4 * minf(1.0, p * 4.0))
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var pts := PackedVector2Array()
	for k in 7:
		var ang := TAU * float(k) / 6.0 + PI / 6.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	draw_colored_polygon(pts.slice(0, 6), Color(col, 0.18 * a))
	draw_polyline(pts, Color(col.lightened(0.3), 0.9 * a), 4.0, true)
	for k in 6:
		draw_line(c, pts[k], Color(col, 0.25 * a), 2.0)


func _draw_fan(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var d: Vector2 = e["dir"]
	var n: int = int(e["n"])
	var spread: float = float(e["spread"])
	var length: float = float(e["length"]) * minf(1.0, p * 3.0)
	var a := 1.0 - p
	for k in n:
		var ang := (float(k) - float(n - 1) * 0.5) * (spread / maxf(1.0, float(n - 1)))
		var dir := d.rotated(ang)
		draw_line(c + dir * 12.0, c + dir * length, Color(col, 0.7 * a), 4.0)
		draw_circle(c + dir * length, 4.0, Color(1, 1, 1, a))
	draw_arc(c, 20.0 + 20.0 * p, 0.0, TAU, 24, Color(col, a), 3.0, true)
