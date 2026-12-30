extends Node2D

# Each surface is baked once at pixel-art resolution. A common limestone
# perimeter marks the arena boundary and remains in place through terrain changes.

const ATLAS_PATH := "res://assets/terrain/kenney_roguelike_16px.png"
const SRC_TILE := 16
const SRC_PITCH := 17   # 16 px tiles with 1 px spacing
const TRANSITION_TIME := 0.55
const LAID_FADE := 0.4   # seconds in which what is laid on the floor comes and goes

const T_WATER_ROCKS: Array[Vector2i] = [Vector2i(54, 23), Vector2i(55, 23)]
const SURFACE_PALETTES := {
	"neutral": [Color("756047"), Color("a78a64"), Color("866a4f")],
	"grass": [Color("455749"), Color("727d53"), Color("768055")],
	"water": [Color("31595f"), Color("4e7777"), Color("84a49a")],
	"ice": [Color("536b76"), Color("819a9b"), Color("a5bcc0")],
	"electric": [Color("383f42"), Color("636763"), Color("938757")],
	"sand": [Color("8c7350"), Color("b6986a"), Color("d5b780")],
	"lava": [Color("423a3b"), Color("65504a"), Color("9b5f4f")],
	# Only looks, from the place where the adventure's battle happens (adventure/server/battle/scenery.py): no rule
	# knows them. Each is baked when a battle first needs it.
	"snow": [Color("8fa3b2"), Color("c3d2da"), Color("dfe9ec")],
	"wood": [Color("6d4b36"), Color("a47750"), Color("c4935f")],
	"stone": [Color("6b665e"), Color("a19885"), Color("b9b09a")],
	"cave": [Color("3a374b"), Color("666079"), Color("8a80a6")],
}
const LOOKS := ["snow", "wood", "stone", "cave"]
# Procedural detail colours: [main line, secondary]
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

var use_atlas := true   # tests turn this off to force plain colours
var laid := ""          # a terrain that only counts for the first seconds, shown on top of the floor of the place
var ambient := true     # moving details; arena_view turns them off in low-effect mode
var arena_size := Vector2(480, 576)
var tile_size := 32.0

# The surfaces baked last, shared by all battles. Baking every pixel of the seven terrains takes
# hundreds of milliseconds in the browser, during which the whole page stands still.
static var _baked: Dictionary = {}

var _textures: Dictionary = {}   # terrain -> Texture2D, shared: replace it, never change it
var _atlas_img: Image = null
var _using_atlas := false
var _wanted_atlas := true
var _current := "neutral"
var _previous := ""
var _blend := 1.0
var _laid_shown := ""   # still fades out after `laid` is empty again
var _laid_alpha := 0.0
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
	var rebuild := _textures.is_empty() or arena_size != p_arena_size or tile_size != step or use_atlas != _wanted_atlas
	arena_size = p_arena_size
	tile_size = step
	if rebuild:
		_wanted_atlas = use_atlas
		var key := [arena_size, tile_size, use_atlas]
		if _baked.get("key") != key:
			_baked = _bake_all(key)
		_textures = _baked.textures
		_rim = _baked.rim
		_using_atlas = _baked.using_atlas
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


# origin is the world position the transition spreads from; the default is the arena centre.
func set_terrain(terrain: String, animate: bool = true, origin: Vector2 = Vector2(-1, -1)) -> void:
	if terrain in LOOKS and not _textures.is_empty() and not _textures.has(terrain):
		# Shared as well: the next battle here finds it ready.
		var size := _grid_size() * SRC_TILE
		_textures[terrain] = _bake(terrain, size, _bake_lighting(size))
	if not _textures.has(terrain):
		terrain = "neutral"
	if terrain == _current:
		return
	_previous = _current
	_current = terrain
	_blend = 0.0 if animate else 1.0
	_origin = origin if origin.x >= 0.0 else arena_size * 0.5
	# The farthest corner decides how far the wave front has to travel.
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
	if laid != "" and laid != _laid_shown and _laid_alpha <= 0.0:
		_laid_shown = laid
	if _laid_shown != "":
		_laid_alpha = move_toward(_laid_alpha, 1.0 if laid == _laid_shown else 0.0, delta / LAID_FADE)
		if _laid_alpha <= 0.0:
			_laid_shown = ""
		dirty = true
	# Redraw every frame only while something moving is visible (water glints, sparks, embers).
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
	if _laid_shown != "":
		_draw_laid(_laid_shown, _laid_alpha)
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


# Same radius as _draw_wipe. Points are clamped to the arena, so the ring ends as a rounded rectangle along the edges.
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


# What a gym begins with, and what the second stage of a boss brings into a room, lies on the floor of the place: a glow
# in the colour of the terrain, strongest along the edges, and grass that grows out of the boards, frost that creeps in
# from the walls, or current that runs along them. The middle stays clear for the battle.
func _draw_laid(terrain: String, alpha: float) -> void:
	var tint: Color = TERRAIN_TINT.get(terrain, Color.WHITE)
	draw_rect(Rect2(Vector2.ZERO, arena_size), Color(tint, 0.10 * alpha))
	for i in 4:
		var inset := 10.0 + i * 9.0
		draw_rect(Rect2(Vector2.ONE * inset, arena_size - Vector2.ONE * inset * 2.0), Color(tint, (0.34 - i * 0.08) * alpha), false, 9.0)
	if terrain == "grass":
		for i in 46:
			var spot := Vector2(float(_hash(i, 3, 61) % 1000), float(_hash(i, 7, 67) % 1000)) / 1000.0
			if i % 2 == 0:   # half of them along the two sides
				spot.x = spot.x * 0.16 if i % 4 == 0 else 1.0 - spot.x * 0.16
			var p := Vector2(16, 24) + spot * (arena_size - Vector2(32, 40))
			var sway := sin(_time * 1.7 + float(i)) * 1.6 if ambient else 0.0
			var size := (7.0 + float(i % 4) * 2.5) * alpha
			for blade in [-1, 0, 1]:
				draw_line(p, p + Vector2(blade * 4.5 + sway, -size), Color("4f7a3c", 0.95 * alpha), 3.4)
				draw_line(p, p + Vector2(blade * 4.5 + sway, -size), Color("a9d977", 0.95 * alpha), 1.5)
	elif terrain == "ice":
		# Frost creeps in from the four walls: a rim of uneven crystals, two layers deep.
		for side in 4:
			var length := arena_size.x if side < 2 else arena_size.y
			for k in int(length / 13.0):
				var along := 7.0 + k * 13.0
				var lean := float(_hash(k + side * 60, 5, 71) % 11) - 5.0
				for layer in 2:
					var wide := 11.0 - layer * 5.0
					var deep := (12.0 + float(_hash(k + side * 60, 7 + layer, 73) % 24)) * (1.0 - layer * 0.45) * alpha
					var points := PackedVector2Array()
					for q: Vector2 in [Vector2(along - wide, 4.0), Vector2(along + wide, 4.0), Vector2(along + lean, 4.0 + deep)]:
						points.append([q, Vector2(q.x, arena_size.y - q.y), Vector2(q.y, q.x), Vector2(arena_size.x - q.y, q.x)][side])
					draw_colored_polygon(points, Color("dff6fc" if layer == 0 else "ffffff", (0.42 + layer * 0.2) * alpha))
	elif terrain == "electric":
		# Current runs along the four walls: a jagged line that jumps to a new shape a few times a second.
		var jump := int(_time * 7.0) if ambient else 0
		for side in 4:
			var length := arena_size.x if side < 2 else arena_size.y
			var points := PackedVector2Array()
			for k in 25:
				var along := lerpf(14.0, length - 14.0, k / 24.0)
				var off := 15.0 + float(_hash(k + side * 40, jump + side, 79) % 15)
				points.append([Vector2(along, off), Vector2(along, arena_size.y - off), Vector2(off, along), Vector2(arena_size.x - off, along)][side])
			draw_polyline(points, Color("ffb81f", 0.55 * alpha), 6.0)
			draw_polyline(points, Color("ffe14d", 0.95 * alpha), 3.0)
			draw_polyline(points, Color("fffbe0", alpha), 1.2)
	if ambient and terrain != "grass":
		_draw_ambient(terrain, alpha)


# A fixed number of details, placed by hashing their index and looping over time. alpha follows the transition.
func _draw_ambient(terrain: String, alpha: float) -> void:
	var cols: Array = DETAIL.get(terrain, [Color.WHITE, Color.WHITE])
	var c0: Color = cols[0]
	var c1: Color = cols[1]
	var inner := Rect2(Vector2(tile_size, tile_size), arena_size - Vector2(tile_size, tile_size) * 2.0)
	match terrain:
		"electric":
			# Sparks: each spot flashes for 0.18 s about every 1.6 s.
			for i in 7:
				var period := 1.4 + float(i % 3) * 0.25
				var ph := fposmod(_time + float(_hash(i, 3, 17) % 1000) / 1000.0 * period, period)
				if ph > 0.18:
					continue
				var cyc := int(floor((_time + float(_hash(i, 3, 17) % 1000) / 1000.0 * period) / period))
				var cells := _grid_size() * SRC_TILE
				var p := Vector2(_feature_origin(cells, i)) / Vector2(cells) * arena_size
				var k := (1.0 - ph / 0.18) * 0.67
				var dx := 7.0 if _hash(i, cyc, 29) % 2 == 0 else -7.0
				var pts := PackedVector2Array([p + Vector2(-dx, -6), p + Vector2(dx * 0.3, -1), p + Vector2(-dx * 0.3, 1), p + Vector2(dx, 6)])
				draw_polyline(pts, Color(c0, 0.85 * k * alpha), 4.0)
				draw_polyline(pts, Color(c1, k * alpha), 1.5)
		"ice":
			# Ice glints.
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
			# Embers rising from the ground.
			for i in 12:
				var period := 1.8 + float(i % 4) * 0.3
				var ph := fposmod(_time + float(i) * 0.37, period) / period
				var cyc := int(floor((_time + float(i) * 0.37) / period))
				var xl := float(_hash(i, cyc, 41) % 1000) / 1000.0 * 68.0
				var x := inner.position.x + xl if i % 2 == 0 else inner.end.x - xl
				var base := Vector2(x, inner.position.y + float(_hash(i, cyc, 43) % 1000) / 1000.0 * inner.size.y)
				var p := base + Vector2(sin(ph * 5.0 + float(i)) * 3.0, -26.0 * ph)
				var k := sin(ph * PI)
				draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color(c0, 0.75 * k * alpha))
				draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color(c1, k * alpha))
		"sand":
			# Sand blown along the ground.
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


# --- Baking ---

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
	# The atlas must reach the farthest tile in use, (56, 24).
	if img.get_width() < 57 * SRC_PITCH - 1 or img.get_height() < 25 * SRC_PITCH:
		return null
	return img


func _grid_size() -> Vector2i:
	return Vector2i(ceili(arena_size.x / tile_size), ceili(arena_size.y / tile_size))


func _bake_all(key: Array) -> Dictionary:
	_atlas_img = _load_atlas_image() if use_atlas else null
	var size := _grid_size() * SRC_TILE
	var lighting := _bake_lighting(size)
	var textures := {}
	for t: String in ["neutral", "grass", "water", "electric", "sand", "ice", "lava"]:
		textures[t] = _bake(t, size, lighting)
	var result := {"key": key, "textures": textures, "rim": _bake_rim(), "using_atlas": _atlas_img != null}
	_atlas_img = null
	return result


func _bake(terrain: String, size: Vector2i, lighting: PackedVector4Array) -> Texture2D:
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	_bake_courtyard(img, terrain, lighting)
	return ImageTexture.create_from_image(img)


# Material layers use the same direction of light and recessed shadows.
func _bake_lighting(size: Vector2i) -> PackedVector4Array:
	var lighting := PackedVector4Array()
	lighting.resize(size.x * size.y / 4)
	var sample_index := 0
	for y in range(0, size.y, 2):
		for x in range(0, size.x, 2):
			var uv := Vector2(float(x) / size.x, float(y) / size.y)
			var edge := minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y))
			var light_angle := uv.x + uv.y * 0.55
			var bank := 1.0 - smoothstep(0.04, 0.23, edge)
			var broad_light := smoothstep(0.22, 0.53, light_angle) * (1.0 - smoothstep(0.78, 1.29, light_angle))
			var drift := sin(uv.x * 14.0 - uv.y * 5.0) * cos(uv.y * 12.0)
			var grain := float(_hash(x, y, 41) % 17) / 16.0 - 0.5
			var level := clampf(0.42 + broad_light * 0.43 - bank * 0.32 + drift * 0.08 + grain * 0.1, 0.0, 1.0)
			lighting[sample_index] = Vector4(level, bank, drift, light_angle)
			sample_index += 1
	return lighting


func _bake_courtyard(img: Image, terrain: String, lighting: PackedVector4Array) -> void:
	var size := img.get_size()
	var palette: Array = SURFACE_PALETTES[terrain]
	var shadow: Color = palette[0]
	var light: Color = palette[1]
	var accent: Color = palette[2]
	var sample_index := 0
	for y in range(0, size.y, 2):
		for x in range(0, size.x, 2):
			var sample := lighting[sample_index]
			sample_index += 1
			var tone := shadow.lerp(light, sample.x)
			match terrain:
				"neutral":
					var sun := smoothstep(0.35, 0.48, sample.w) * (1.0 - smoothstep(0.52, 0.69, sample.w))
					tone = tone.lerp(Color("b9a076"), sun * 0.25)
				"water":
					var shallow := clampf(sample.y + sample.z * 0.09, 0.0, 1.0)
					var flow := pow(0.5 + 0.5 * sin(y * 0.17 - x * 0.047 + sample.z * 1.8), 7.0)
					tone = tone.lerp(accent, shallow * 0.23 + flow * (0.12 + 0.12 * shallow))
				"ice":
					var frost := sample.y * (0.39 + 0.17 * sample.z)
					var streak := pow(0.5 + 0.5 * sin(y * 0.083 - x * 0.055 + sample.z), 8.0)
					tone = tone.lerp(accent, frost + streak * 0.095)
				"sand":
					var dune := 0.5 + 0.5 * sin(y * 0.10 + x * 0.061 + sample.z * 1.4)
					tone = tone.lerp(accent, pow(dune, 3.0) * (0.17 + sample.y * 0.3))
				"lava":
					var pressure := sin(x * 0.11 + y * 0.034 + sample.z) * cos(y * 0.095 - x * 0.022)
					var ledge := 1.0 - smoothstep(0.0, 0.19, absf(pressure + 0.18))
					tone = tone.darkened(ledge * (0.105 + sample.y * 0.15)).lerp(accent, maxf(0.0, pressure) * 0.12)
				"snow":
					var drifted := 0.5 + 0.5 * sin(y * 0.062 - x * 0.031 + sample.z * 2.2)
					tone = tone.lerp(accent, pow(drifted, 2.0) * 0.42)
				"wood":
					# Boards across the room, each with its own tone and its joints.
					var board := y / 16
					var along := x + _hash(board, 3, 2) % 90
					tone = tone.lerp(accent, float(_hash(board, along / 90, 6) % 10) / 40.0)
					if y % 16 == 0 or along % 90 < 2:
						tone = tone.darkened(0.19)
					elif y % 16 == 2:
						tone = tone.lightened(0.05)
				"stone":
					# Setts in rows, every other row moved by half a stone.
					var course_at := y / 16
					var sett := x + (course_at % 2) * 12
					tone = tone.lerp(accent, float(_hash(course_at, sett / 24, 9) % 10) / 30.0)
					if y % 16 == 0 or sett % 24 < 2:
						tone = tone.darkened(0.15)
					elif y % 16 == 2:
						tone = tone.lightened(0.07)
				"cave":
					var ledge_at := pow(0.5 + 0.5 * sin(y * 0.071 + x * 0.043 + sample.z * 2.0), 5.0)
					tone = tone.darkened(ledge_at * 0.16)
				"electric":
					var row := floori((y + x * 0.22) / 34.0)
					var course := fposmod(y + x * 0.22, 34.0)
					var joint := fposmod(x - (row % 2) * 31.0, 63.0)
					if course <= 1.8 or joint < 1.7:
						tone = tone.darkened(0.12 + sample.y * 0.17)
					elif course < 4.0:
						tone = tone.lerp(accent, 0.10 + sample.y * 0.09)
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
				var height := 3 + roll % 4
				var width := 3 if edge < 25 else 1
				var shadow_rect := Rect2i(px + Vector2i(-width, -1), Vector2i(width * 2 + 1, 2))
				img.fill_rect(shadow_rect.intersection(bounds), base.darkened(0.16))
				for i in range(-1, 2):
					var tip := px + Vector2i(i * width, -height + absi(i) * 2)
					_bake_line(img, bounds, px + Vector2i(i, 0), tip, Color("b0b27a"), 0.36 + i * 0.07, false)
			elif terrain == "ice" and roll < (49 if edge < 35 else 14):
				for i in 4 + roll % 5:
					var pt := px + Vector2i(i, i / 2 + i % 2)
					if bounds.has_point(pt):
						img.set_pixelv(pt, base.lerp(Color("d2e5e2"), 0.28))
						if i > 1 and i < 5 and bounds.has_point(pt + Vector2i(0, -i)):
							img.set_pixelv(pt + Vector2i(0, -i), base.lerp(Color("cadcdb"), 0.17))
			elif terrain == "snow" and roll < (44 if edge < 34 else 13):
				# Soft dents with a lit edge.
				img.fill_rect(Rect2i(px, Vector2i(3 + roll % 4, 1)).intersection(bounds), base.darkened(0.10))
				img.fill_rect(Rect2i(px + Vector2i(1, 1), Vector2i(3 + roll % 4, 1)).intersection(bounds), base.lightened(0.24))
			elif terrain == "wood" and roll < 22:
				img.fill_rect(Rect2i(px, Vector2i(5 + roll % 9, 1)).intersection(bounds), base.darkened(0.09))
			elif terrain in ["neutral", "cave"] and roll < (79 if edge < 31 else 32):
				img.fill_rect(Rect2i(px, Vector2i(1 + roll % 4, 1)).intersection(bounds), base.darkened(0.11 if edge >= 31 else 0.22))
				if edge < 23 and roll % 3 == 0:
					img.fill_rect(Rect2i(px - Vector2i(0, 1), Vector2i(2 + roll % 4, 1)).intersection(bounds), base.lightened(0.17))
			elif terrain == "lava" and roll < (46 if edge < 34 else 13):
				var pebble := Rect2i(px, Vector2i(2 + roll % 3, 1 + roll % 2)).intersection(bounds)
				img.fill_rect(pebble, base.darkened(0.22))
				img.set_pixelv(px, base.lerp(accent, 0.33))
			elif terrain == "sand" and roll < (51 if edge < 34 else 20):
				var grain := Vector2i(1 + roll % 3, 1)
				img.fill_rect(Rect2i(px, grain).intersection(bounds), base.lerp(accent, 0.31))
	_bake_surface_features(img, terrain, bounds)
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


func _feature_origin(size: Vector2i, index: int) -> Vector2i:
	var x := 13 + _hash(index, 4, 31) % 28
	var y := 21 + (size.y - 42) * index / 9 + _hash(index, 8, 51) % 12
	return Vector2i(x if index % 2 == 0 else size.x - x, y)


# Ledges carry the high contrast marks while the center remains readable.
func _bake_surface_features(img: Image, terrain: String, bounds: Rect2i) -> void:
	if terrain not in ["ice", "lava", "electric"]:
		return
	var size := img.get_size()
	for i in 9:
		var origin := _feature_origin(size, i)
		var sign_x := 1 if i % 2 == 0 else -1
		var length := 15 + _hash(i, 0, 22) % 37
		var elbow := origin + Vector2i(sign_x * length / 3, (i % 3 - 1) * 12)
		var tip := elbow + Vector2i(sign_x * length * 2 / 3, 7 - i % 4 * 5)
		match terrain:
			"electric":
				var tint := Color("b9a869")
				elbow = Vector2i(origin.x, elbow.y + 7)
				tip.y = elbow.y
				_bake_line(img, bounds, origin, elbow, tint, 0.45, false)
				_bake_line(img, bounds, elbow, tip, tint, 0.34, false)
				img.fill_rect(Rect2i(origin - Vector2i.ONE, Vector2i(3, 3)).intersection(bounds), tint.darkened(0.28))
				if bounds.has_point(tip):
					img.set_pixelv(tip, tint)
			"lava":
				var tint := Color("dd8256")
				var middle := (elbow + tip) / 2 + Vector2i(0, 4 - i % 3 * 4)
				_bake_line(img, bounds, origin, elbow, tint, 0.54, true)
				_bake_line(img, bounds, elbow, middle, tint, 0.50, true)
				_bake_line(img, bounds, middle, tip, tint, 0.38, true)
				var branch := elbow + Vector2i(sign_x * (7 + i % 10), 6 + i % 13)
				_bake_line(img, bounds, elbow, branch, tint, 0.45, false)
			"ice":
				var tint := Color("d5e9e3")
				_bake_line(img, bounds, origin, elbow, tint, 0.42, false)
				_bake_line(img, bounds, elbow, tip, tint, 0.31, false)
				var branch := elbow + Vector2i(sign_x * (7 + i % 10), 6 + i % 13)
				_bake_line(img, bounds, elbow, branch, tint, 0.33, false)


func _bake_line(img: Image, bounds: Rect2i, from: Vector2i, to: Vector2i, tint: Color, strength: float, core: bool) -> void:
	var delta := to - from
	var steps := maxi(1, maxi(absi(delta.x), absi(delta.y)))
	for step in steps + 1:
		var t := float(step) / steps
		var point := Vector2i(Vector2(from).lerp(Vector2(to), t).round())
		if not bounds.has_point(point):
			continue
		var weight := strength * (0.73 + 0.27 * sin(t * PI))
		var under := img.get_pixelv(point)
		img.set_pixelv(point, under.lerp(tint, weight * (1.4 if core else 1.0)))
		if core and bounds.has_point(point + Vector2i.DOWN):
			img.set_pixelv(point + Vector2i.DOWN, under.lerp(tint.darkened(0.2), weight * 0.58))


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
			var warmth := float(_hash(cursor, edge_index, 18) % 9) / 12.0
			var tint := Color("404940").lerp(Color("88806b"), warmth + (0.09 if edge_index in [0, 2] else 0.0))
			if span >= 4:
				var face := block.grow(-1)
				img.fill_rect(face, tint)
				img.fill_rect(Rect2i(face.position, Vector2i(face.size.x, 1)), tint.lightened(0.21))
				img.fill_rect(Rect2i(face.position + Vector2i(0, 1), Vector2i(1, face.size.y - 1)), tint.lightened(0.09))
				img.fill_rect(Rect2i(face.position + Vector2i(0, face.size.y - 2), Vector2i(face.size.x, 2)), tint.darkened(0.34))
				if span >= 14:
					var center := face.position + face.size / 2
					var nick := Vector2i(3, 1) if horizontal else Vector2i(1, 3)
					img.fill_rect(Rect2i(center - nick / 2, nick), tint.darkened(0.20))
					img.set_pixelv(face.position + Vector2i(face.size.x - 1, 1), Color("303930"))
			cursor += span
	var shade := Color("242c23", 0.39)
	img.fill_rect(Rect2i(8, 11, size.x - 16, 3), shade)
	img.fill_rect(Rect2i(8, 14, size.x - 16, 3), Color(shade, 0.17))
	img.fill_rect(Rect2i(8, 17, size.x - 16, 1), Color(shade, 0.075))
	img.fill_rect(Rect2i(8, 16, 4, size.y - 29), Color(shade, 0.20))
	img.fill_rect(Rect2i(size.x - 10, 16, 2, size.y - 29), Color(shade, 0.23))
	for i in 20:
		var x := 8 + _hash(i, 5, 54) % (size.x - 16)
		var y := 8 - i % 4 if i < 11 else size.y - 7 + i % 3
		var edge := Vector2i(x, y)
		var base := img.get_pixelv(edge)
		var tint := base.lerp(Color("677957"), 0.62)
		for j in 1 + i % 4:
			var point := edge + Vector2i(j, j % 2)
			img.set_pixelv(point, tint)
			if i % 3 == 0:
				img.set_pixelv(point + Vector2i.UP, tint.darkened(0.24))
	for i in 4:
		var at := Vector2i(4 if i % 2 == 0 else size.x - 17, 4 if i < 2 else size.y - 17)
		img.fill_rect(Rect2i(at, Vector2i(13, 13)), Color("303a31"))
		img.fill_rect(Rect2i(at + Vector2i.ONE, Vector2i(11, 10)), Color("6d725f"))
		img.fill_rect(Rect2i(at + Vector2i(2, 1), Vector2i(9, 1)), Color("a39778"))
		var carving := Color("474d40")
		for j in 4:
			img.set_pixelv(at + Vector2i(6 - j, 3 + j), carving)
			img.set_pixelv(at + Vector2i(6 + j, 3 + j), carving)
			img.set_pixelv(at + Vector2i(6 - j, 9 - j), carving)
			img.set_pixelv(at + Vector2i(6 + j, 9 - j), carving)
		img.fill_rect(Rect2i(at + Vector2i(5, 6), Vector2i(3, 1)), Color("a39778"))
		for n in 4:
			var chip := at + Vector2i((n * 7 + i) % 13, 14 + n % 3 if i < 2 else -2 - n % 3)
			img.fill_rect(Rect2i(chip, Vector2i(2, 1)), Color("84806a", 0.72))
	return ImageTexture.create_from_image(img)
