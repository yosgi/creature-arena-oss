extends Control

## Procedural egg art adapted from the user's Evo Expedition game. No texture is loaded:
## shell, pattern, glow, crack and light burst are drawn with a few polygons.
## Tier is told by SHAPE as well as colour (never a warning colour, never a chart):
##   C  cream shell with soft green spots          B  sky shell with two stripes
##   A  lilac shell with small gold stars + glow    S  pearl shell with diagonal sheen, sparkles and a double halo
## `crack` 0..1 draws the zig-zag crack; `burst` 0..1 the soft light that follows it; `dim` 0..1 greys the egg out
## (an unchosen egg is visibly unavailable). The portrait that replaces the egg is a separate node owned by the ceremony.

const SHELL := {
	"C": {"base": Color("f4ebd6"), "edge": Color("b9a47a"), "mark": Color("8fbf8a")},
	"B": {"base": Color("dcebf7"), "edge": Color("6f9cc4"), "mark": Color("79aedb")},
	"A": {"base": Color("eadbf6"), "edge": Color("9c7bbd"), "mark": Color("e8c25a")},
	"S": {"base": Color("fff3d3"), "edge": Color("d4a64a"), "mark": Color("f3b6d4")},
}
const POINTS := 40
const SHELL_HALF_HEIGHT := 0.44

## Rock only the shell around its contact with the ground; the shadow stays still.
var rock_angle := 0.0:
	set(value):
		rock_angle = value
		queue_redraw()

var tier: String = "C":
	set(v):
		tier = v if SHELL.has(v) else "C"
		queue_redraw()
var crack: float = 0.0:
	set(v):
		crack = clampf(v, 0.0, 1.0)
		queue_redraw()
var burst: float = 0.0:
	set(v):
		burst = clampf(v, 0.0, 1.0)
		queue_redraw()
var dim: float = 0.0:
	set(v):
		dim = clampf(v, 0.0, 1.0)
		queue_redraw()
## `glow` 0..1: soft warm light seen from inside the shell (stage 2 of the three-tap hatch). Static between taps, never animated idly.
var glow: float = 0.0:
	set(v):
		glow = clampf(v, 0.0, 1.0)
		queue_redraw()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func shell_anchor() -> Vector2:
	return Vector2(size.x * 0.5, size.y * (0.5 + SHELL_HALF_HEIGHT))

func shell_transform() -> Transform2D:
	var anchor := shell_anchor()
	return Transform2D(rock_angle, anchor - anchor.rotated(rock_angle))

## Egg outline half-width factor at normalised height y (-1 top … +1 bottom): narrower at the top, rounder at the bottom.
static func half_width(y: float) -> float:
	var c: float = clampf(-y, -1.0, 1.0)
	var s: float = sqrt(maxf(0.0, 1.0 - c * c))
	return s * (1.0 - 0.14 * c)

func _outline(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(POINTS):
		var th: float = TAU * float(i) / float(POINTS)
		var c: float = cos(th)
		pts.push_back(centre + Vector2(rx * sin(th) * (1.0 - 0.14 * c), -ry * c))
	return pts

## A horizontal band of the shell between normalised heights y0..y1 (a polygon following the outline on both sides).
func _band(centre: Vector2, rx: float, ry: float, y0: float, y1: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var steps: int = 6
	for i in range(steps + 1):
		var y: float = lerpf(y0, y1, float(i) / float(steps))
		pts.push_back(centre + Vector2(-rx * half_width(y), ry * y))
	for i in range(steps, -1, -1):
		var y2: float = lerpf(y0, y1, float(i) / float(steps))
		pts.push_back(centre + Vector2(rx * half_width(y2), ry * y2))
	return pts

func _star(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(8):
		var rr: float = r if i % 2 == 0 else r * 0.38
		var a: float = -PI / 2.0 + TAU * float(i) / 8.0
		pts.push_back(c + Vector2(cos(a), sin(a)) * rr)
	return pts

## A soft round glow: a few stacked discs whose alpha adds up to `peak` at the centre (no gradient texture, no shader).
func _glow(centre: Vector2, radius: float, col: Color, peak: float) -> void:
	var steps: int = 6
	for i in range(steps):
		var k: float = float(i + 1) / float(steps)
		draw_circle(centre, radius * (1.0 - 0.72 * (k - 1.0 / float(steps)) ), Color(col.r, col.g, col.b, peak * col.a / float(steps) * (0.6 + 0.4 * k)))

func _draw() -> void:
	var col: Dictionary = SHELL[tier]
	var w: float = size.x
	var h: float = size.y
	if w < 8.0 or h < 8.0:
		return
	var rx: float = w * 0.40
	var ry: float = h * SHELL_HALF_HEIGHT
	var centre := Vector2(w * 0.5, h * 0.5)
	var fade: float = 1.0 - 0.62 * dim
	var tint := func(c: Color) -> Color:
		var g: float = (c.r + c.g + c.b) / 3.0
		return Color(lerpf(c.r, g, dim * 0.85), lerpf(c.g, g, dim * 0.85), lerpf(c.b, g, dim * 0.85), c.a * fade)
	# halo: A = one soft disc, S = two; C/B none (a still glow, never animated)
	if tier == "A" or tier == "S":
		_glow(centre, minf(w, h) * (0.50 if tier == "A" else 0.58), tint.call(Color(1.0, 0.93, 0.66, 1.0)), 0.16 if tier == "A" else 0.24)
		if tier == "S":
			_glow(centre, minf(w, h) * 0.44, tint.call(Color(1.0, 0.86, 0.92, 1.0)), 0.16)
	# soft ground shadow
	draw_colored_polygon(_band(shell_anchor(), rx * 0.78, h * 0.035, -1.0, 1.0), tint.call(Color(0, 0, 0, 0.20)))
	draw_set_transform_matrix(shell_transform())
	var shell: PackedVector2Array = _outline(centre, rx, ry)
	draw_colored_polygon(shell, tint.call(col["base"]))
	# marks
	var mark: Color = tint.call(col["mark"])
	match tier:
		"C":
			for p in [Vector2(-0.34, -0.12), Vector2(0.30, -0.42), Vector2(0.10, 0.28), Vector2(-0.22, 0.52), Vector2(0.42, 0.36)]:
				draw_circle(centre + Vector2(p.x * rx, p.y * ry), rx * (0.13 + 0.03 * absf(p.x)), tint.call(Color(col["mark"].r, col["mark"].g, col["mark"].b, 0.85)))
		"B":
			draw_colored_polygon(_band(centre, rx, ry, -0.34, -0.14), mark)
			draw_colored_polygon(_band(centre, rx, ry, 0.20, 0.42), mark)
		"A":
			for p in [Vector2(-0.30, -0.34), Vector2(0.28, -0.14), Vector2(-0.10, 0.20), Vector2(0.30, 0.46), Vector2(-0.36, 0.50)]:
				draw_colored_polygon(_star(centre + Vector2(p.x * rx, p.y * ry), rx * 0.17), mark)
		"S":
			draw_colored_polygon(_band(centre, rx, ry, -0.62, -0.46), tint.call(Color(0.98, 0.72, 0.86, 0.55)))
			draw_colored_polygon(_band(centre, rx, ry, -0.12, 0.04), tint.call(Color(0.70, 0.84, 0.98, 0.55)))
			draw_colored_polygon(_band(centre, rx, ry, 0.38, 0.54), tint.call(Color(1.0, 0.88, 0.52, 0.60)))
			for p in [Vector2(0.52, -0.58), Vector2(-0.56, 0.10), Vector2(0.58, 0.34)]:
				draw_colored_polygon(_star(centre + Vector2(p.x * rx, p.y * ry), rx * 0.14), tint.call(Color(1.0, 1.0, 0.92, 0.95)))
	# highlight (upper left) and outline
	draw_colored_polygon(_outline(centre + Vector2(-rx * 0.30, -ry * 0.40), rx * 0.20, ry * 0.15), tint.call(Color(1, 1, 1, 0.42)))
	var ring: PackedVector2Array = shell.duplicate()
	ring.push_back(shell[0])
	draw_polyline(ring, tint.call(col["edge"]), maxf(2.5, w * 0.022), true)
	# light from inside (kept well inside the shell outline)
	if glow > 0.0:
		_glow(centre, minf(rx, ry) * 0.85, Color(1.0, 0.95, 0.70, 1.0 - 0.6 * dim), 0.55 * glow)
	# crack: a zig-zag across the middle, drawn segment by segment as `crack` grows
	if crack > 0.0:
		var zig: Array = [Vector2(-0.78, -0.10), Vector2(-0.52, 0.08), Vector2(-0.30, -0.12), Vector2(-0.06, 0.10), Vector2(0.16, -0.10), Vector2(0.40, 0.10), Vector2(0.62, -0.08), Vector2(0.80, 0.06)]
		var segs: float = crack * float(zig.size() - 1)
		var line := PackedVector2Array()
		for i in range(zig.size()):
			if float(i) <= segs:
				line.push_back(centre + Vector2(zig[i].x * rx, zig[i].y * ry))
			elif float(i - 1) < segs:
				var t: float = segs - float(i - 1)
				var a: Vector2 = zig[i - 1]
				var b: Vector2 = zig[i]
				line.push_back(centre + a.lerp(b, t) * Vector2(rx, ry))
		var wd: float = 0.6 + 0.4 * crack   # a fine hairline at first, a bolder crack later
		if line.size() >= 2:
			draw_polyline(line, Color(0.32, 0.26, 0.22, 0.85 * fade), maxf(1.6, w * 0.024 * wd), true)
			draw_polyline(line, Color(1.0, 0.97, 0.86, 0.80 * fade), maxf(0.9, w * 0.010 * wd), true)
		if crack >= 0.6:   # a second branch: the larger, persistent crack of stage 2
			var branch := PackedVector2Array()
			for p in [Vector2(-0.06, 0.10), Vector2(0.02, 0.30), Vector2(-0.10, 0.46), Vector2(-0.02, 0.62)]:
				branch.push_back(centre + Vector2(p.x * rx, p.y * ry))
			draw_polyline(branch, Color(0.32, 0.26, 0.22, 0.85 * fade), maxf(1.6, w * 0.020), true)
			draw_polyline(branch, Color(1.0, 0.97, 0.86, 0.80 * fade), maxf(0.9, w * 0.008), true)
	if burst > 0.0:
		draw_circle(centre, minf(w, h) * (0.20 + 0.34 * burst), Color(1.0, 0.98, 0.88, 0.55 * (1.0 - 0.55 * burst)))
	# Keep overlays drawn by subclasses (such as the selection ring) stationary too.
	draw_set_transform_matrix(Transform2D.IDENTITY)
