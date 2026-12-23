extends RefCounted

# Arena art for gym leader battles; the rules live in scripts/battle/gym_rules.gd. Reads sim.gym_view, which is empty in
# every other battle. Each arena view owns one, so on a split screen directions flip with each viewer.
# Fixed shapes (rocks, dashed frame) are rebuilt only when the arena size changes.
const Rules := preload("res://scripts/battle/gym_rules.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")

const WATER := Color("2f86a0")
const DEEP := Color("1c5d7d")
const FOAM := Color("e8fffb")
const STRAW := Color("f2d27c")
const LEAF := Color("e8622c")
const INK := Color("253342")
const GOLD := Color("ffe07a")

var _view                              # arena_view
var _size := Vector2.ZERO
var _rocks: Array = []                 # per rock: {at, base, top}
var _wave_key := ""
var _wave_at := 0.0
var _water := 0.0
var _phase := ""
var _phase_at := 0.0
var _now := 0.0


func _init(view) -> void:
	_view = view


func state() -> Dictionary:
	var out: Variant = _view.sim.get("gym_view") if _view.sim != null else null
	return out if out is Dictionary else {}


# Turns the progress in snapshots into continuous time.
func sync(delta: float) -> void:
	var g := state()
	if g.is_empty():
		return
	_now += delta
	_water = move_toward(_water, float(g.get("water", 0.0)), delta * 1.6)
	if str(g.get("phase", "")) != _phase:
		_phase = str(g.get("phase", ""))
		_phase_at = _now - float(g.get("t", 0.0))
	var wave: Dictionary = g.get("wave", {})
	var key := "" if wave.is_empty() else "%s%d" % [wave.get("state", ""), int(wave.get("dir", 1))]
	if key != _wave_key:
		_wave_key = key
		_wave_at = _now - float(wave.get("t", 0.0))


# --- Ground ---

func ground(ci: CanvasItem) -> void:
	var g := state()
	if g.is_empty():
		return
	match str(g.get("kind", "")):
		"tide":
			_tide_ground(ci, g)
		"wind":
			_wind_ground(ci, g)
		"bento":
			_bento_ground(ci, g)


func _build_rocks() -> void:
	_size = _view.arena_size
	_rocks.clear()
	for n in Rules.ROCKS.size():
		var at: Vector2 = _view.to_display(_size * 0.5 + Rules.ROCKS[n])
		var base := PackedVector2Array()
		var top := PackedVector2Array()
		for i in 10:
			var a := TAU * float(i) / 10.0
			var r: float = Rules.ROCK_RADIUS * (0.92 + 0.1 * sin(float(i * 5 + n * 3)))
			base.append(at + Vector2(cos(a) * r, sin(a) * r * 0.78 + 5.0))
			top.append(at + Vector2(cos(a) * r * 0.86, sin(a) * r * 0.62 - 4.0))
		_rocks.append({"at": at, "base": base, "top": top})


func _tide_ground(ci: CanvasItem, g: Dictionary) -> void:
	var size: Vector2 = _view.arena_size
	if _size != size or _rocks.is_empty():
		_build_rocks()
	var phase := str(g.get("phase", ""))
	var edge: Vector2 = Rules.TIDE_INSET * _water
	if phase == "bell":
		# A dashed frame shows how far the water will rise.
		var inner := Rect2(Rules.TIDE_INSET, size - Rules.TIDE_INSET * 2.0)
		var a := 0.45 + 0.4 * sin(_now * 9.0)
		_dashed(ci, inner, Color(FOAM, a))
		for r in _bands(size, Rules.TIDE_INSET):
			ci.draw_rect(r, Color(WATER, 0.12 + 0.08 * a))
	if _water > 0.01:
		for r in _bands(size, edge):
			ci.draw_rect(r, Color(DEEP, 0.82))
		for r in _bands(size, edge - Vector2(9, 9) * _water):
			ci.draw_rect(r, Color(WATER, 0.5))
		_shore(ci, Rect2(edge, size - edge * 2.0))
	var wave: Dictionary = g.get("wave", {})
	var alert := not wave.is_empty()
	for rock in _rocks:
		if _water > 0.3:
			ci.draw_arc(rock["at"] + Vector2(0, 5), Rules.ROCK_RADIUS + 3.0 + sin(_now * 3.0) * 1.5, 0.0, TAU, 26, Color(FOAM, 0.55 * _water), 3.0, true)
		ci.draw_colored_polygon(rock["base"], Color("4b5b62"))
		ci.draw_colored_polygon(rock["top"], Color("9fb0ae"))
		ci.draw_circle(rock["at"] + Vector2(-7, -9), 7.0, Color("c3d0ca"))
		ci.draw_line(rock["at"] + Vector2(3, -2), rock["at"] + Vector2(14, 4), Color("7b8b8c"), 2.0)
		if alert:
			# Safe spots light up when the wave comes.
			ci.draw_arc(rock["at"], Rules.ROCK_RADIUS + 6.0, 0.0, TAU, 30, Color(GOLD, 0.6 + 0.35 * sin(_now * 8.0)), 3.5, true)
	if not alert:
		return
	var dir := float(wave.get("dir", 1))
	var way: Vector2 = _view.dir_to_display(Vector2(dir, 0))
	if str(wave.get("state", "")) == "warn":
		var k := clampf((_now - _wave_at) / Rules.WAVE_WARN, 0.0, 1.0)
		var from := 0.0 if way.x > 0.0 else size.x
		ci.draw_rect(Rect2(minf(from, from + way.x * 34.0), 0, 34.0, size.y), Color(FOAM, 0.16 + 0.3 * k))
		for row in 5:
			for col in 3:
				var at := Vector2(from + way.x * (50.0 + col * 26.0 + 14.0 * fposmod(_now * 1.6, 1.0)), size.y * (0.14 + 0.18 * row))
				_chevron(ci, at, way, 11.0, Color(FOAM, (0.35 + 0.45 * k) * (1.0 - col * 0.24)), 4.0)
	else:
		var x := _front_x(dir)
		var body := Rect2(minf(x, x - way.x * 92.0), 0, 92.0, size.y)
		ci.draw_rect(body, Color(WATER, 0.42))
		ci.draw_rect(Rect2(minf(x, x - way.x * 40.0), 0, 40.0, size.y), Color(WATER.lightened(0.25), 0.5))


func _front_x(dir: float) -> float:
	var x: float = Rules.wave_front(_now - _wave_at, dir, _view.arena_size.x)
	return _view.to_display(Vector2(x, 0)).x


func _bands(size: Vector2, edge: Vector2) -> Array[Rect2]:
	var e := edge.max(Vector2.ZERO)
	return [Rect2(0, 0, size.x, e.y), Rect2(0, size.y - e.y, size.x, e.y),
		Rect2(0, e.y, e.x, size.y - e.y * 2.0), Rect2(size.x - e.x, e.y, e.x, size.y - e.y * 2.0)]


# Moving foam along the shore.
func _shore(ci: CanvasItem, r: Rect2) -> void:
	var low: bool = _view.is_low_effects()
	var pts := PackedVector2Array()
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var steps := 1 if low else 12
	for n in 4:
		var a: Vector2 = corners[n]
		var b: Vector2 = corners[(n + 1) % 4]
		var out := (b - a).normalized().orthogonal()
		for i in steps:
			var q := float(i) / float(steps)
			pts.append(a.lerp(b, q) + out * (0.0 if low else sin(_now * 2.6 + q * 21.0 + n * 2.0) * 3.0))
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(FOAM, 0.35 * _water), 9.0)
	ci.draw_polyline(pts, Color(FOAM, 0.95 * _water), 3.0)


func _dashed(ci: CanvasItem, r: Rect2, col: Color) -> void:
	for seg in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
			[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
		ci.draw_dashed_line(seg[0], seg[1], col, 4.0, 16.0)


func _chevron(ci: CanvasItem, at: Vector2, way: Vector2, n: float, col: Color, w: float) -> void:
	var side := way.orthogonal()
	ci.draw_polyline(PackedVector2Array([at - way * n * 0.5 + side * n, at + way * n * 0.5, at - way * n * 0.5 - side * n]), col, w, true)


func _wind_ground(ci: CanvasItem, g: Dictionary) -> void:
	var size: Vector2 = _view.arena_size
	var wind := _way(g, "wind")
	if wind != Vector2.ZERO:
		var fresh := 1.0 - clampf((_now - _phase_at) / 1.5, 0.0, 1.0) if _phase == "blow" else 0.0
		for i in (9 if _view.is_low_effects() else 20):
			var run := _now * (120.0 + 26.0 * float(i % 4) + 160.0 * fresh)
			var at := Vector2(fposmod(i * 97.0 + wind.x * run, size.x), fposmod(i * 171.0 + wind.y * run, size.y))
			var tail := at - wind * (26.0 + 9.0 * float(i % 3) + 30.0 * fresh)
			ci.draw_line(tail, at, Color("f4ffe0", 0.3 + 0.3 * fresh), 2.0 + float(i % 2), true)
			if i % 4 == 0:
				ci.draw_line(at, at + Vector2.from_angle(_now * 5.0 + i) * 6.0, Color(STRAW, 0.85), 2.5)
	if _phase == "warn":
		# Next gust: the windward side lights up first, then rows of arrows push inwards.
		var next := _way(g, "next")
		var k := clampf((_now - _phase_at) / Rules.WIND_WARN, 0.0, 1.0)
		var side := next.orthogonal()
		var start := size * 0.5 - next * (absf(next.x) * size.x + absf(next.y) * size.y) * 0.5
		var span: float = absf(side.x) * size.x + absf(side.y) * size.y
		for row in 3:
			for n in 5:
				var at := start + side * span * (float(n) - 2.0) * 0.19 + next * (24.0 + 34.0 * row + 22.0 * fposmod(_now * 1.8, 1.0))
				_chevron(ci, at, next, 12.0, Color(GOLD, (0.3 + 0.55 * k) * (1.0 - row * 0.25)), 4.5)


func _way(g: Dictionary, key: String) -> Vector2:
	var v: Array = g.get(key, [0, 0])
	return _view.dir_to_display(Vector2(float(v[0]), float(v[1])))


func _bento_ground(ci: CanvasItem, g: Dictionary) -> void:
	if not g.has("box"):
		return
	var at: Vector2 = _view.to_display(Vector2(float(g["box"][0]), float(g["box"][1])))
	var age := _now - _phase_at
	var warn := _phase == "warn"
	ci.draw_circle(at, Rules.BENTO_RADIUS, Color(LEAF, 0.16 if warn else 0.22))
	for i in 12:
		var a := TAU * float(i) / 12.0 + _now * 0.6
		ci.draw_arc(at, Rules.BENTO_RADIUS, a, a + 0.3, 5, Color(GOLD, 0.5 + 0.4 * sin(_now * 8.0) if warn else 0.85), 3.0, true)
	var lift := 0.0
	if warn:
		# Falls from the sky towards its landing spot.
		var k := clampf(age / Rules.BENTO_WARN, 0.0, 1.0)
		lift = 190.0 * (1.0 - k * k)
		ci.draw_circle(at, 8.0 + 9.0 * k, Color(0, 0, 0, 0.28))
	else:
		lift = absf(sin(age * 7.0)) * 12.0 * maxf(0.0, 1.0 - age * 1.6)
	_box(ci, at - Vector2(0, lift + 6.0))
	if not warn and not _view.is_low_effects():
		for i in 3:
			var q := fposmod(_now * 0.6 + float(i) / 3.0, 1.0)
			ci.draw_circle(at + Vector2(sin(_now * 2.0 + i * 2.0) * 5.0 + (i - 1) * 7.0, -20.0 - q * 22.0), 3.0 + q * 4.0, Color(1, 1, 1, 0.4 * (1.0 - q)))
	var eat: Dictionary = g.get("eat", {})
	if not eat.is_empty():
		var own: bool = str(eat.get("team", "")) == str(_view._team_of(_view.viewer_side))
		var col := Color("8fe6a0") if own else Color("ff8f7a")
		ci.draw_arc(at, Rules.BENTO_RADIUS + 7.0, 0.0, TAU, 40, Color(INK, 0.5), 7.0, true)
		ci.draw_arc(at, Rules.BENTO_RADIUS + 7.0, -PI / 2.0, -PI / 2.0 + TAU * float(eat.get("k", 0.0)), 40, col, 6.0, true)


func _box(ci: CanvasItem, at: Vector2) -> void:
	ci.draw_rect(Rect2(at - Vector2(20, 13), Vector2(40, 27)), INK)
	ci.draw_rect(Rect2(at - Vector2(18, 11), Vector2(36, 23)), Color("8f3a32"))
	ci.draw_rect(Rect2(at - Vector2(16, 9), Vector2(17, 18)), Color("fffaf0"))
	ci.draw_circle(at + Vector2(-8, 0), 3.0, Color("d8403a"))
	ci.draw_rect(Rect2(at + Vector2(3, -9), Vector2(13, 7)), Color("ffd451"))
	ci.draw_rect(Rect2(at + Vector2(3, 0), Vector2(6, 9)), Color("d2523f"))
	ci.draw_rect(Rect2(at + Vector2(10, 0), Vector2(6, 9)), Color("83bd5f"))


# --- Overlay ---

func overlay(ci: CanvasItem, font: Font, k: float) -> void:
	var g := state()
	if g.is_empty():
		return
	var kind := str(g.get("kind", ""))
	if kind == "tide" and _wave_key.begins_with("sweep"):
		_crest(ci, float((g.get("wave", {}) as Dictionary).get("dir", 1)))
	elif kind == "wind":
		_weather_vane(ci, g, k)
	var key := str(g.get("line", ""))
	if key != "" and _view._end_beat.is_empty():
		# Below the title that the page puts over the top of the field in couch play.
		_view.draw_battle_line(font, k, key, {"tide": Color("bfe8ff"), "wind": STRAW, "bento": Color("ffc9a0")}.get(kind, GOLD), 0.125)


# The crest washes over the feet with rolling foam.
func _crest(ci: CanvasItem, dir: float) -> void:
	var x := _front_x(dir)
	var size: Vector2 = _view.arena_size
	if x < 0.0 or x > size.x:
		return
	var s: float = _view.view_scale
	for i in 13:
		var y := size.y * (float(i) + 0.5) / 13.0
		var at: Vector2 = _view._disp_to_screen(Vector2(clampf(x + sin(_now * 16.0 + i * 1.7) * 7.0, 0.0, size.x), y))
		ci.draw_circle(at, (17.0 + 4.0 * float(i % 3)) * s, Color(FOAM, 0.55))
		ci.draw_circle(at, (10.0 + 3.0 * float(i % 2)) * s, Color(FOAM, 0.9))


# Weather vane in the top left corner; its needle trembles before the wind turns.
func _weather_vane(ci: CanvasItem, g: Dictionary, k: float) -> void:
	var r := maxf(17.0, 25.0 * k)
	var at: Vector2 = _view.field_rect.position + Vector2(r * 1.35, r * 1.35)
	var warn := _phase == "warn"
	var wind := _way(g, "wind")
	ci.draw_circle(at, r, Color(INK, 0.86))
	ci.draw_arc(at, r, 0.0, TAU, 30, GOLD if warn and sin(_now * 14.0) > 0.0 else STRAW, maxf(2.0, r * 0.1), true)
	if wind == Vector2.ZERO and not warn:
		ci.draw_circle(at, r * 0.16, STRAW)
		return
	var way := _way(g, "next") if warn else wind
	if warn:
		way = way.rotated(sin(_now * 26.0) * 0.22)
	var tip := at + way * r * 0.68
	ci.draw_line(at - way * r * 0.62, tip, Color("ef6a4c"), r * 0.17, true)
	_chevron(ci, tip - way * r * 0.18, way, r * 0.36, Color("ef6a4c"), r * 0.17)


# --- Events ---

func on_beat(ev: Dictionary) -> void:
	var fx = _view._fx
	var v = _view._views.get(str(ev.get("unit_id", "")))
	var low: bool = _view.is_low_effects()
	match str(ev.get("phase", "")):
		"wave_hit":
			if v != null:
				fx.spawn_ring(v.position, 12.0, 52.0, FOAM, 4.0, 0.4, 0.45)
				if not low:
					_view._ground_assets.spawn_asset(v.position, 90.0, AssetVfx.frames("splash_water"), 0.6, false)
		"wave_held":
			if v != null:
				fx.spawn_ring(v.position, 46.0, 34.0, GOLD, 4.0, 0.45, 0.45)
		"share":
			for id in ev.get("fed", []):
				var fed = _view._views.get(str(id))
				if fed != null:
					fx.spawn_ring(fed.position, 14.0, 48.0, Color("8fe6a0"), 4.0, 0.5, 0.45)
					if not low:
						fx.spawn_prim("converge", _view._body(fed), fed.position, Color("ffe6a0"), {"n": 9, "r": 46.0, "life": 0.6})
		"spill":
			if v != null:
				fx.spawn_debris(v.position + Vector2(0, -12), Color("fffaf0"), 6 if low else 11, 0.6)
