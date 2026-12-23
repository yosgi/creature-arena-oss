extends RefCounted

# Small shapes shared by effects, statuses and badges: glyphs, orbiting items, stars, barriers and the ball.
# Static functions that draw on the given canvas item; time and progress are parameters.

const BALL_RED := Color("ec3b35")
const BALL_DARK := Color("1d1f24")


# Shapes: blade, leaf, star, orb.
static func draw_orbit_item(ci: CanvasItem, shape: String, q: Vector2, ang: float, sz: float, col: Color) -> void:
	var d := Vector2(cos(ang), sin(ang))
	var n := Vector2(-d.y, d.x)
	match shape:
		"blade":
			ci.draw_colored_polygon(PackedVector2Array([q - d * sz * 1.2, q + n * sz * 0.28, q + d * sz * 1.3, q - n * sz * 0.28]), Color(col.lightened(0.5), col.a))
			ci.draw_line(q - d * sz * 1.2, q - d * sz * 1.6, Color(col.darkened(0.3), col.a), maxf(1.5, sz * 0.35))
			ci.draw_line(q - d * sz * 1.2 + n * sz * 0.5, q - d * sz * 1.2 - n * sz * 0.5, Color(col.darkened(0.2), col.a), maxf(1.5, sz * 0.25))
		"leaf":
			ci.draw_colored_polygon(PackedVector2Array([q - d * sz, q + n * sz * 0.5, q + d * sz, q - n * sz * 0.5]), col)
		"star":
			draw_starburst(ci, q, sz, 5, col, 0.45)
		_:
			ci.draw_circle(q, sz * 0.55, col)
			ci.draw_circle(q, sz * 0.25, Color(1, 1, 1, col.a))


# Diamond with crossed diagonals: marks paralysis, freezing and binding.
static func draw_lattice_shape(ci: CanvasItem, c: Vector2, r: float, col: Color, w: float = 2.5) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0), c + Vector2(0, -r)])
	ci.draw_polyline(pts, col, w, true)
	for k in 3:
		var f := float(k + 1) / 4.0
		ci.draw_line(pts[0].lerp(pts[3], f), pts[1].lerp(pts[2], f), Color(col, col.a * 0.7), maxf(1.0, w * 0.6))
		ci.draw_line(pts[0].lerp(pts[1], f), pts[3].lerp(pts[2], f), Color(col, col.a * 0.7), maxf(1.0, w * 0.6))


# inner = 0 gives radiating spikes, above 0 a solid star.
static func draw_starburst(ci: CanvasItem, c: Vector2, r: float, n: int, col: Color, inner: float) -> void:
	var m := maxi(3, n)
	if inner > 0.0:
		var pts := PackedVector2Array()
		for k in m * 2:
			var ang := -PI * 0.5 + PI * float(k) / float(m)
			pts.append(c + Vector2(cos(ang), sin(ang)) * (r if k % 2 == 0 else r * inner))
		ci.draw_colored_polygon(pts, col)
		return
	for k in m:
		var ang := TAU * float(k) / float(m) - PI * 0.5
		var d := Vector2(cos(ang), sin(ang))
		var nn := Vector2(-d.y, d.x)
		ci.draw_colored_polygon(PackedVector2Array([c + nn * r * 0.14, c + d * r, c - nn * r * 0.14]), col)


# Protect barrier: a honeycomb with a strong outline and a sweeping light, unlike the round shield bubble and the single
# hexagon of a partner's guard.
static func draw_barrier(ci: CanvasItem, c: Vector2, r: float, col: Color, a: float, t: float, detailed: bool) -> void:
	var pts := PackedVector2Array()
	for k in 7:
		var ang := TAU * float(k) / 6.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	ci.draw_colored_polygon(pts.slice(0, 6), Color(col, 0.16 * a))
	ci.draw_polyline(pts, Color(col.lightened(0.4), 0.95 * a), 4.5, true)
	ci.draw_polyline(pts, Color(1, 1, 1, 0.6 * a), 1.5, true)
	if detailed:
		var cell := r * 0.32
		for k in 6:
			var ang2 := TAU * float(k) / 6.0 + PI / 6.0
			var q := c + Vector2(cos(ang2), sin(ang2)) * r * 0.55
			var hex := PackedVector2Array()
			for j in 7:
				var aj := TAU * float(j) / 6.0
				hex.append(q + Vector2(cos(aj), sin(aj)) * cell)
			ci.draw_polyline(hex, Color(col, 0.45 * a), 1.5, true)
		var sweep := fmod(t * 2.5, TAU)
		ci.draw_arc(c, r * 0.92, sweep, sweep + 0.7, 8, Color(1, 1, 1, 0.55 * a), 3.0, true)


# Symbols shared by profiles, status marks and status icons. c is the centre, s half the height.
static func draw_glyph(ci: CanvasItem, g: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(1.5, s * 0.22)
	match g:
		"sword":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.22, -s * 0.2), c + Vector2(s * 0.22, s * 0.35),
				c + Vector2(-s * 0.22, s * 0.35), c + Vector2(-s * 0.22, -s * 0.2)]), col)
			ci.draw_line(c + Vector2(-s * 0.55, s * 0.4), c + Vector2(s * 0.55, s * 0.4), col, w)
			ci.draw_line(c + Vector2(0, s * 0.4), c + Vector2(0, s), col, w * 1.1)
		"arrow_up", "arrow_down", "chevrons":
			# Legacy status profiles share this small, non-directional light.
			ci.draw_circle(c, s * 0.21, Color(col, col.a * 0.62))
		"crit":
			draw_starburst(ci, c, s, 4, col, 0.32)
			ci.draw_circle(c, s * 0.18, Color(1, 1, 1, col.a))
		"shield":
			var sh := PackedVector2Array([c + Vector2(-s * 0.7, -s * 0.7), c + Vector2(s * 0.7, -s * 0.7), c + Vector2(s * 0.7, 0.0), c + Vector2(0, s), c + Vector2(-s * 0.7, 0.0)])
			ci.draw_colored_polygon(sh, Color(col, col.a * 0.45))
			sh.append(sh[0])
			ci.draw_polyline(sh, col, w)
		"fist":
			ci.draw_rect(Rect2(c - Vector2(s * 0.6, s * 0.5), Vector2(s * 1.2, s)), col)
			for k in 3:
				ci.draw_line(c + Vector2(-s * 0.6 + s * 0.4 * float(k + 1), -s * 0.5), c + Vector2(-s * 0.6 + s * 0.4 * float(k + 1), -s * 0.1), Color(0, 0, 0, col.a * 0.5), 1.5)
		"eye":
			ci.draw_arc(c, s * 0.8, PI * 1.15, PI * 1.85, 10, col, w)
			ci.draw_arc(c, s * 0.8, PI * 0.15, PI * 0.85, 10, col, w)
			ci.draw_circle(c, s * 0.3, col)
		"wing":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s, s * 0.4), c + Vector2(s * 0.8, -s * 0.8), c + Vector2(s * 0.4, 0), c + Vector2(s, s * 0.2)]), col)
		"gift":
			var box := Rect2(c + Vector2(-0.78, -0.42) * s, Vector2(1.56, 1.24) * s)
			ci.draw_rect(box, Color(col, col.a * 0.34))
			ci.draw_rect(box, col, false, w)
			ci.draw_line(c + Vector2(0, -0.42) * s, c + Vector2(0, 0.82) * s, col, w)
			ci.draw_line(c + Vector2(-0.78, 0.09) * s, c + Vector2(0.78, 0.09) * s, col, w)
			for sign_x in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([c + Vector2(0, -0.42) * s,
					c + Vector2(sign_x * 0.47, -0.92) * s, c + Vector2(sign_x * 0.54, -0.60) * s,
					c + Vector2(0, -0.42) * s]), col, w)
		"heart":
			ci.draw_circle(c + Vector2(-s * 0.35, -s * 0.2), s * 0.4, col)
			ci.draw_circle(c + Vector2(s * 0.35, -s * 0.2), s * 0.4, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.72, -s * 0.05), c + Vector2(s * 0.72, -s * 0.05), c + Vector2(0, s * 0.8)]), col)
		"moon":
			ci.draw_circle(c, s * 0.7, col)
			ci.draw_circle(c + Vector2(s * 0.35, -s * 0.2), s * 0.55, Color(0.05, 0.07, 0.1, col.a * 0.9))
		"zzz":
			for k in 3:
				var o := c + Vector2(float(k) * s * 0.5 - s * 0.5, -float(k) * s * 0.45 + s * 0.3)
				var z := s * (0.35 + 0.12 * float(k))
				ci.draw_polyline(PackedVector2Array([o + Vector2(-z, -z), o + Vector2(z, -z), o + Vector2(-z, z), o + Vector2(z, z)]), col, maxf(1.2, w * 0.8))
		"drop":
			ci.draw_circle(c + Vector2(0, s * 0.25), s * 0.55, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.5, s * 0.1), c + Vector2(-s * 0.5, s * 0.1)]), col)
		"flame":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.6, s * 0.2), c + Vector2(0, s * 0.8), c + Vector2(-s * 0.6, s * 0.2)]), col)
			ci.draw_circle(c + Vector2(0, s * 0.3), s * 0.25, Color(1, 1, 0.8, col.a))
		"skull":
			ci.draw_circle(c + Vector2(0, -s * 0.15), s * 0.6, col)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.35, s * 0.25), Vector2(s * 0.7, s * 0.45)), col)
			ci.draw_circle(c + Vector2(-s * 0.22, -s * 0.15), s * 0.16, Color(0, 0, 0, col.a))
			ci.draw_circle(c + Vector2(s * 0.22, -s * 0.15), s * 0.16, Color(0, 0, 0, col.a))
		"fang":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.6, -s * 0.6), c + Vector2(-s * 0.1, -s * 0.6), c + Vector2(-s * 0.35, s * 0.6)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.1, -s * 0.6), c + Vector2(s * 0.6, -s * 0.6), c + Vector2(s * 0.35, s * 0.6)]), col)
		"mark":
			ci.draw_arc(c, s * 0.6, 0.0, TAU, 14, col, w)
			ci.draw_line(c + Vector2(-s, 0), c + Vector2(-s * 0.3, 0), col, w)
			ci.draw_line(c + Vector2(s * 0.3, 0), c + Vector2(s, 0), col, w)
		"bolt":
			ci.draw_polyline(PackedVector2Array([c + Vector2(s * 0.3, -s), c + Vector2(-s * 0.3, 0), c + Vector2(s * 0.3, 0), c + Vector2(-s * 0.3, s)]), col, w * 1.2)
		_:
			ci.draw_circle(c, s * 0.4, col)


# Half disc from a0 to a1, closed through the centre.
static func half_disc(c: Vector2, r: float, a0: float, a1: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 9:
		var ang := lerpf(a0, a1, float(k) / 8.0)
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts


# Also used when a unit is recalled. rot is the rotation, a the opacity, top the colour of the upper half.
static func draw_ball(ci: CanvasItem, c: Vector2, r: float, rot: float, a: float, top: Color = BALL_RED) -> void:
	ci.draw_circle(c, r + 1.2, Color(BALL_DARK, a))
	ci.draw_colored_polygon(half_disc(c, r, PI + rot, TAU + rot), Color(top, a))
	ci.draw_colored_polygon(half_disc(c, r, rot, PI + rot), Color(0.97, 0.97, 0.97, a))
	var d := Vector2(cos(rot), sin(rot)) * r
	ci.draw_line(c - d, c + d, Color(BALL_DARK, a), maxf(1.0, r * 0.22))
	ci.draw_circle(c, r * 0.36, Color(BALL_DARK, a))
	ci.draw_circle(c, r * 0.22, Color(1, 1, 1, a))
	# Highlight.
	ci.draw_circle(c + Vector2(-r * 0.4, -r * 0.45), r * 0.18, Color(1, 1, 1, 0.55 * a))


static func draw_coin(ci: CanvasItem, at: Vector2, radius: float, phase: float, alpha: float) -> void:
	var width := maxf(0.17, absf(cos(phase)))
	ci.draw_set_transform(at, 0.27 + 0.14 * sin(phase), Vector2(width, 1.0))
	ci.draw_circle(Vector2(-1.8, 1.3), radius, Color("aa5a19", alpha), true)
	ci.draw_circle(Vector2.ZERO, radius, Color("e6a639", alpha), true)
	ci.draw_arc(Vector2.ZERO, radius * 0.78, 0, TAU, 24, Color("fff0ad", alpha), 2.3, true)
	ci.draw_line(Vector2(-1.6, 3.6), Vector2(1.6, -3.6), Color("fff9d9", alpha), 1.8, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
