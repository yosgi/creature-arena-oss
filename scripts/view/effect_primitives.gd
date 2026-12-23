extends RefCounted

# Draws the general-purpose effects: the primitives that data/vfx_profiles.json combines per move, and the older one-shot
# shapes such as debris, domes, magic circles and the opening ball.
# p is the progress of an effect from 0 to 1.

const EffectCanvas := preload("res://scripts/view/effect_canvas.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")

const HIT_ARC_SEGS := 12
const CONFETTI := [Color("ffd76a"), Color("7cf2c2"), Color("ff8fb8"), Color("8fd3ff"), Color("ffffff")]

var _layer: EffectCanvas

var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


func _init(p_layer: EffectCanvas) -> void:
	_layer = p_layer


# From the caster: one trunk with branches to the target. With sky set: n bolts falling near the target.
func draw_bolt(e: Dictionary, p: float) -> void:
	var col: Color = e["color"]
	var flicker: float = 1.0 if int(float(e["t"]) * 30.0) % 3 != 0 else 0.55
	var a: float = (1.0 - p) * flicker
	var w: float = float(e["w"])
	var sd: int = int(e["seed"])
	if bool(e["sky"]):
		var c: Vector2 = e["pos"]
		var n: int = maxi(1, int(e["n"]))
		for k in n:
			var foot := c + Vector2(float(k - (n - 1) * 0.5) * 22.0 * float(e["s"]), float((sd + k * 11) % 9) - 4.0)
			_jagged(foot + Vector2(float((sd + k * 7) % 30) - 15.0, -170.0), foot, 7, sd + k * 13, Color(col.lightened(0.45), a), w, int(e["branches"]) if k == 0 else 0)
			_layer.draw_circle(foot, 10.0 * float(e["s"]) * (1.0 - p), Color(1, 1, 1, a))
		return
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	_jagged(a0, b0, 8, sd, Color(col.lightened(0.45), a), w, int(e["branches"]))


func _jagged(a0: Vector2, b0: Vector2, segs: int, sd: int, col: Color, w: float, branches: int) -> void:
	var d := b0 - a0
	var n := Vector2(-d.y, d.x).normalized()
	var amp := clampf(d.length() * 0.08, 5.0, 18.0)
	var prev := a0
	for j in range(1, segs + 1):
		var q := float(j) / float(segs)
		var jit := 0.0 if j == segs else float(((sd + j * 17) % 11) - 5) / 5.0 * amp
		var nxt := a0.lerp(b0, q) + n * jit
		_layer.draw_line(prev, nxt, col, w)
		_layer.draw_line(prev, nxt, Color(1, 1, 1, col.a), maxf(1.0, w * 0.4))
		if branches > 0 and j < segs and j % 3 == 1:
			var bend := nxt + (d.normalized().rotated(0.7 * (1.0 if j % 2 == 0 else -1.0))) * amp * 2.2
			_layer.draw_line(nxt, bend, Color(col, col.a * 0.8), maxf(1.0, w * 0.5))
			branches -= 1
		prev = nxt


# With sky = false and a separate target the waves travel towards it; otherwise they spread from pos.
func draw_arcs(e: Dictionary, p: float) -> void:
	var col: Color = e["color"]
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	var d: Vector2 = e["dir"]
	var spread: float = float(e["spread"])
	var n: int = maxi(1, int(e["n"]))
	var travel := a0.distance_to(b0) > 4.0
	for k in n:
		var ph := clampf(p * 1.3 - float(k) * 0.12, 0.0, 1.0)
		if ph <= 0.0:
			continue
		var c: Vector2
		var r: float
		if travel:
			c = a0.lerp(b0, ph)
			r = 18.0 * float(e["s"]) + 8.0 * float(k)
		else:
			c = a0
			r = float(e["len"]) * ph + 6.0
		var aa := (1.0 - ph) * 0.9 + 0.1
		if spread >= TAU - 0.01:
			_layer.draw_arc(c, r, 0.0, TAU, 32, Color(col.lightened(0.3), aa), 3.0, true)
		else:
			var base := d.angle()
			_layer.draw_arc(c, r, base - spread * 0.5, base + spread * 0.5, 14, Color(col.lightened(0.3), aa), 3.5, true)
			# Sparks on the arc set it apart from a plain bolt.
			var tip := c + Vector2(cos(base), sin(base)) * r
			_layer.draw_line(tip, tip + d.rotated(0.9) * 6.0, Color(1, 1, 1, aa), 2.0)


func draw_orbit(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r: float = float(e["r"]) * (0.7 + 0.3 * minf(1.0, p * 4.0))
	var a: float = 1.0 if p < 0.7 else 1.0 - (p - 0.7) / 0.3
	var t: float = float(e["t"])
	for k in n:
		var ang := t * float(e["spin"]) + TAU * float(k) / float(n)
		var q := c + Vector2(cos(ang) * r, sin(ang) * r * 0.45)
		GlyphShapes.draw_orbit_item(_layer, str(e["shape"]), q, ang + PI * 0.5, 9.0 * float(e["s"]), Color(col, a))


func draw_converge(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r0: float = float(e["r"])
	var sd: int = int(e["seed"])
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 23) % 40) * 0.02
		var d := Vector2(cos(ang), sin(ang))
		var ph := clampf(p * 1.25 - float(k % 3) * 0.08, 0.0, 1.0)
		var outer := r0 * (1.0 - ph) + 6.0
		var inner := maxf(4.0, outer - 16.0 * float(e["s"]))
		_layer.draw_line(c + d * outer, c + d * inner, Color(col.lightened(0.3), 0.3 + 0.7 * ph), 2.5)
	# Focus light, brighter towards the end.
	_layer.draw_circle(c, 5.0 + 9.0 * p * float(e["s"]), Color(col.lerp(Color.WHITE, 0.5), 0.25 + 0.5 * p))


func draw_speedlines(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"])
	var d: Vector2 = e["dir"]
	var nrm := Vector2(-d.y, d.x)
	var a := 1.0 - p
	for k in n:
		var off := nrm * (float(k) - float(n - 1) * 0.5) * 9.0 * float(e["s"])
		var back := -d * (8.0 + l * p + float(k % 2) * 8.0)
		_layer.draw_line(c + off + back, c + off + back - d * l * (1.0 - p * 0.5), Color(col.lightened(0.4), a * 0.85), 2.5)


func draw_slash(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"])
	var w: float = float(e["w"])
	var ang: float = float(e["angle"])
	var reach := minf(1.0, p * 4.0)
	var a := 1.0 if p < 0.5 else 1.0 - (p - 0.5) / 0.5
	for k in n:
		var dk := Vector2(cos(ang), sin(ang))
		if bool(e["cross"]) and k % 2 == 1:
			dk = Vector2(cos(-ang), sin(-ang))
		var nk := Vector2(-dk.y, dk.x)
		var off := nk * (float(k) - float(n - 1) * 0.5) * (w * 2.2)
		if bool(e["jaws"]):
			# Bite: upper and lower rows of teeth closing.
			var sgn := -1.0 if k % 2 == 0 else 1.0
			var gap := (1.0 - reach) * 14.0 * float(e["s"])
			var cc := c + Vector2(0, sgn * (gap + 6.0))
			_layer.draw_arc(cc, l * 0.4, (0.15 if sgn < 0 else PI + 0.15), (PI - 0.15 if sgn < 0 else TAU - 0.15), 10, Color(col.lightened(0.4), a), w, true)
			continue
		var a0 := c + off - dk * l * 0.5
		var b0 := a0 + dk * l * reach
		_layer.draw_line(a0, b0, Color(col, a * 0.6), w * 1.8)
		_layer.draw_line(a0, b0, Color(1, 1, 1, a), maxf(1.0, w * 0.5))


# The arc is centred behind the hit and bulges along the attack. It sweeps open in the first 12% of its life, so it has
# taken shape when hit-stop freezes it. Drawn with draw_primitive quads: triangulation fails on the very thin first slices.
func draw_hit_arc(e: Dictionary, p: float) -> void:
	var d: Vector2 = e["dir"]
	var col: Color = e["color"]
	var r: float = float(e["r"])
	var w: float = float(e["w"])
	var sweep := minf(1.0, p / 0.12)
	var a := 1.0 if p < 0.4 else 1.0 - (p - 0.4) / 0.6
	var half := deg_to_rad(62.0)
	var c: Vector2 = e["pos"] - d * r * (0.6 - 0.35 * p)
	var sgn := -1.0 if bool(e["mirror"]) else 1.0
	var a0 := d.angle() - half * sgn
	var span := half * 2.0 * sgn * sweep
	var thick := w * (1.0 - 0.35 * p)
	# Dark rim (readable over a white flashing sprite), type colour, white core.
	var rim := Color(col.darkened(0.55), a * 0.55)
	var prev_ro := Vector2.ZERO
	var prev_ri := Vector2.ZERO
	var prev_o := Vector2.ZERO
	var prev_i := Vector2.ZERO
	var prev_co := Vector2.ZERO
	var prev_ci := Vector2.ZERO
	for k in HIT_ARC_SEGS + 1:
		var u := float(k) / float(HIT_ARC_SEGS)
		var ang := a0 + span * u
		var rd := Vector2(cos(ang), sin(ang))
		# Pointed ends, widest at the leading edge.
		var taper := 0.12 + 0.88 * sin(PI * clampf(u * 0.85 + 0.15 * sweep, 0.0, 1.0))
		var hw := thick * 0.5 * taper
		var ro := c + rd * (r + hw + 2.5)
		var ri := c + rd * (r - hw - 2.5)
		var o := c + rd * (r + hw)
		var n := c + rd * (r - hw)
		var co := c + rd * (r + hw * 0.32)
		var ci := c + rd * (r - hw * 0.32)
		if k > 0:
			_quad[0] = prev_ro
			_quad[1] = ro
			_quad[2] = ri
			_quad[3] = prev_ri
			_layer.draw_primitive(_quad, PackedColorArray([rim]), PackedVector2Array())
			_quad[0] = prev_o
			_quad[1] = o
			_quad[2] = n
			_quad[3] = prev_i
			_layer.draw_primitive(_quad, PackedColorArray([Color(col, a * 0.85)]), PackedVector2Array())
			_quad[0] = prev_co
			_quad[1] = co
			_quad[2] = ci
			_quad[3] = prev_ci
			_layer.draw_primitive(_quad, PackedColorArray([Color(1, 1, 1, a)]), PackedVector2Array())
		prev_ro = ro
		prev_ri = ri
		prev_o = o
		prev_i = n
		prev_co = co
		prev_ci = ci


# Flattened puffs spreading along the ground. A darker disc below each one keeps its outline on pale ground.
func draw_dust(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var d: Vector2 = e["dir"]
	var col: Color = e["color"]
	var s: float = float(e["size"])
	var n: int = maxi(1, int(e["n"]))
	var sd: int = int(e["seed"])
	var kick: bool = bool(e["kick"])
	var ease := 1.0 - (1.0 - p) * (1.0 - p)
	var a := (1.0 - p) * minf(1.0, p * 12.0 + 0.4)
	var back := (-d).angle()
	for k in n:
		var u := (float(k) + 0.5) / float(n)
		var jitter := float((sd + k * 31) % 40) * 0.02 - 0.4
		var ang := (back + (u - 0.5) * deg_to_rad(140.0) + jitter * 0.4) if kick else (TAU * u + jitter)
		var reach := s * (0.45 + 0.35 * float((sd + k * 17) % 10) / 10.0)
		# Start away from the feet, where the sprite and its shadow would hide the puff.
		var off := Vector2(cos(ang), sin(ang) * 0.5) * (s * 0.22 + reach * ease)
		var r := s * (0.13 + 0.09 * float((sd + k * 13) % 5) / 5.0) * (0.6 + 0.7 * ease)
		var q := c + off - Vector2(0, s * 0.12 * ease)
		_layer.draw_set_transform(q, 0.0, Vector2(1.0, 0.7))
		_layer.draw_circle(Vector2(0, r * 0.35), r, Color(col.darkened(0.45), 0.4 * a))
		_layer.draw_circle(Vector2.ZERO, r * 0.86, Color(col, 0.75 * a))
	_layer.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_cracks(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"]) * minf(1.0, p * 3.0)
	var sd: int = int(e["seed"])
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 19) % 30) * 0.03
		var d := Vector2(cos(ang), sin(ang) * 0.45)
		var mid := c + d * l * 0.5 + Vector2(-d.y, d.x) * float(((sd + k * 7) % 9) - 4)
		_layer.draw_polyline(PackedVector2Array([c, mid, c + d * l]), Color(col.darkened(0.35), a), 3.0)
		_layer.draw_polyline(PackedVector2Array([c, mid, c + d * l]), Color(col.lightened(0.35), a * 0.6), 1.2)


func draw_lattice(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["r"]) * (0.8 + 0.2 * minf(1.0, p * 5.0))
	var flicker: float = 1.0 if int(float(e["t"]) * 20.0) % 2 == 0 else 0.6
	var a: float = (1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35) * flicker
	GlyphShapes.draw_lattice_shape(_layer, c, r, Color(col.lightened(0.3), a))


func draw_spiral(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r: float = float(e["r"])
	var turns: float = float(e["turns"])
	var a := 1.0 - p
	var t: float = float(e["t"])
	var pts := PackedVector2Array()
	for k in n:
		pts.clear()
		var off := TAU * float(k) / float(n) + t * 4.0
		for j in 17:
			var q := float(j) / 16.0
			var ang := off + q * TAU * turns
			var rr := r * q * (0.6 + 0.4 * p)
			pts.append(c + Vector2(cos(ang) * rr, sin(ang) * rr * 0.6))
		_layer.draw_polyline(pts, Color(col.lightened(0.25), a), 3.0, true)


func draw_crit(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["r"])
	if p < 0.3:
		_layer.draw_circle(c, r * (0.5 + p), Color(1, 1, 1, 0.8 * (1.0 - p / 0.3)))
	_layer._draw_starburst(c, r * (0.7 + 0.8 * p), 8, Color(col, 1.0 - p), 0.0)
	_layer.draw_arc(c, r * (0.6 + 1.1 * p), 0.0, TAU, 32, Color(col.lightened(0.3), 1.0 - p), 5.0 * (1.0 - p) + 1.0, true)


# Few large shapes, so the type stays readable on small screens.
func draw_elemental(e: Dictionary, p: float) -> void:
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
				_layer.draw_colored_polygon(PackedVector2Array([foot + Vector2(-5, 0) * scale, foot + Vector2(5, 0) * scale, tip]), Color(col, a * 0.8))
		"water":
			for k in 6:
				var ang := TAU * float(k) / 6.0
				var q := c + Vector2(cos(ang), sin(ang) * 0.6) * r
				_layer.draw_circle(q, (4.0 + float(k % 2) * 2.0) * scale * a, Color(col.lightened(0.35), a))
			_layer.draw_arc(c, r * 0.8, 0.0, TAU, 24, Color(col, a * 0.7), 3.0 * scale, true)
		"electric":
			for k in 4:
				var ang := TAU * float(k) / 4.0 + PI * 0.25
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var tip := c + d * r * 1.55
				_layer.draw_polyline(PackedVector2Array([c, c + d * r * 0.6 + n * 7.0 * scale, c + d * r * 0.9 - n * 5.0 * scale, tip]), Color(col.lightened(0.3), a), 4.0 * scale, true)
		"grass", "bug":
			for k in 5:
				var ang := TAU * float(k) / 5.0 + p * (0.5 if element == "bug" else -0.3)
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var q := c + d * r
				_layer.draw_colored_polygon(PackedVector2Array([q - d * 9.0 * scale, q + n * 6.0 * scale, q + d * 12.0 * scale, q - n * 6.0 * scale]), Color(col, a * 0.85))
		"rock", "ground":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * r
				if element == "rock":
					_layer.draw_colored_polygon(PackedVector2Array([q + Vector2(-5, 4) * scale, q + Vector2(0, -7) * scale, q + Vector2(7, -2) * scale, q + Vector2(5, 6) * scale]), Color(col, a))
				else:
					_layer.draw_circle(q + Vector2(0, 7.0 * p) * scale, 6.0 * scale * a, Color(col, a * 0.75))
		"poison":
			for k in 5:
				var q := c + Vector2(float(k - 2) * 12.0, -r * (0.4 + float(k % 3) * 0.25)) * scale
				_layer.draw_arc(q, (5.0 + float(k % 2) * 3.0) * scale, 0.0, TAU, 16, Color(col, a), 2.5 * scale, true)
		"ice":
			for k in 6:
				var ang := TAU * float(k) / 6.0
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * r
				_layer.draw_colored_polygon(PackedVector2Array([q - d * 8.0 * scale, q + Vector2(-d.y, d.x) * 3.5 * scale, q + d * 8.0 * scale, q - Vector2(-d.y, d.x) * 3.5 * scale]), Color(col.lightened(0.4), a))
		"flying", "dark":
			for k in 3:
				var base := float(k) * TAU / 3.0 + p * (2.0 if element == "flying" else -1.0)
				_layer.draw_arc(c, r * (0.7 + 0.15 * float(k)), base, base + PI * 0.6, 12, Color(col, a), 3.0 * scale, true)
		"psychic", "ghost", "dragon":
			for k in 3:
				var rr := r * (0.5 + float(k) * 0.27)
				_layer.draw_arc(c, rr, p * TAU + float(k), p * TAU + float(k) + PI * 1.3, 24, Color(col, a * (1.0 - float(k) * 0.2)), (4.0 - float(k)) * scale, true)
		"fairy", "steel":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var q := c + Vector2(cos(ang), sin(ang)) * r
				_layer.draw_line(q + Vector2(-6, 0) * scale, q + Vector2(6, 0) * scale, Color(col, a), 2.5 * scale)
				_layer.draw_line(q + Vector2(0, -6) * scale, q + Vector2(0, 6) * scale, Color(col, a), 2.5 * scale)
		"fighting", "normal":
			for k in 3:
				var q := c + Vector2(-15.0 + float(k) * 13.0, -r * 0.5 + float(k) * 5.0) * scale
				_layer.draw_line(q, q + Vector2(18, 21) * scale, Color(col, a), (5.0 if element == "fighting" else 3.0) * scale)


func _frame_at(frames: Dictionary, t: float, fps: float) -> int:
	var regions: Array[Rect2] = frames["regions"]
	return int(t * fps) % regions.size()


func draw_sig_circle(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var r: float = float(e["radius"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# Flash: the whole area goes from white to the type colour.
	if p < 0.25:
		var k := 1.0 - p / 0.25
		_layer.draw_circle(c, r, Color(col.lerp(Color.WHITE, k), 0.55 * k + 0.2))
	# Two shock rings.
	for ring in 2:
		var rp := clampf(p * 1.4 - float(ring) * 0.18, 0.0, 1.0)
		if rp <= 0.0:
			continue
		var rr := r * (0.5 + 0.9 * (1.0 - (1.0 - rp) * (1.0 - rp)))
		_layer.draw_arc(c, rr, 0.0, TAU, 48, Color(col.lightened(0.4), 1.0 - rp), 8.0 * (1.0 - rp) + 2.0, true)
	# Lightning.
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
				_layer.draw_line(prev, nxt, Color(col.lightened(0.5), a), 5.0)
				_layer.draw_line(prev, nxt, Color(1, 1, 1, a), 2.0)
				prev = nxt
	# Enlarged frames.
	if not (e["frames"] as Dictionary).is_empty():
		var fr: Dictionary = e["frames"]
		var regions: Array[Rect2] = fr["regions"]
		var idx := _frame_at(fr, t, 16.0)
		# At most 3x the original size; scaling small art to the full radius turns it into blocks.
		var s := minf(r * 2.5, regions[idx].size.x * 3.0)
		var a2 := 1.0 if p < 0.7 else 1.0 - (p - 0.7) / 0.3
		_layer.draw_texture_rect_region(fr["tex"], Rect2(c - Vector2(s, s) * 0.5, Vector2(s, s)), regions[idx], Color(1.4, 1.4, 1.4, a2))
	else:
		_layer.draw_circle(c, r * (1.0 - p) * 0.6, Color(1, 1, 1, 0.7 * (1.0 - p)))


func draw_sig_line(e: Dictionary, p: float) -> void:
	var o: Vector2 = e["pos"]
	var d: Vector2 = e["dir"]
	var n := Vector2(-d.y, d.x)
	var length: float = float(e["length"])
	var w: float = float(e["width"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# The beam reaches its end within 15% of its life, holds, then narrows and fades.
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
			_layer.draw_set_transform(o + d * along, d.angle(), Vector2.ONE)
			_layer.draw_texture_rect_region(fr["tex"], Rect2(-tile * 0.5, -tile * 0.5, tile, tile), regions[idx], Color(1.2, 1.2, 1.2, fade))
		_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
	if p >= 0.15:
		var ip := (p - 0.15) / 0.85
		_layer.draw_arc(o + d * length, w * (0.4 + 0.8 * ip), 0.0, TAU, 32, Color(col.lightened(0.4), 1.0 - ip), 6.0 * (1.0 - ip) + 1.0, true)


func _fill_quad(o: Vector2, d: Vector2, n: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5 or width <= 0.5:
		return
	var h := width * 0.5
	_quad[0] = o + n * h
	_quad[1] = o + d * length + n * h
	_quad[2] = o + d * length - n * h
	_quad[3] = o - n * h
	_layer.draw_colored_polygon(_quad, col)


func draw_shards(e: Dictionary, p: float) -> void:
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
		_layer.draw_line(a0, a1, Color(col, a), 4.0)


func draw_field_wave(origin: Vector2, color: Color, p: float) -> void:
	var max_r := _layer.arena_rect.size.length()
	var ease_p := 1.0 - (1.0 - p) * (1.0 - p)
	var a := 1.0 - p
	# A light tint over the whole arena before the ring finishes it.
	_layer.draw_rect(_layer.arena_rect, Color(color, 0.08 * a))
	for ring in 2:
		var r := max_r * ease_p - float(ring) * 36.0
		if r <= 4.0:
			continue
		var n := _layer._wave_points.size()
		for k in n:
			var ang := TAU * float(k) / float(n - 1)
			var pt := origin + Vector2(cos(ang), sin(ang)) * r
			pt.x = clampf(pt.x, _layer.arena_rect.position.x + 3.0, _layer.arena_rect.end.x - 3.0)
			pt.y = clampf(pt.y, _layer.arena_rect.position.y + 3.0, _layer.arena_rect.end.y - 3.0)
			_layer._wave_points[k] = pt
		_layer.draw_polyline(_layer._wave_points, Color(color.lightened(0.35), a * (0.9 - 0.4 * float(ring))), 6.0 - float(ring) * 2.0, true)


func draw_debris(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var t: float = float(e["t"])
	var style: String = str(e.get("style", "wood"))
	if style != "wood":
		_draw_debris_style(e, p, style)
		return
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
		_layer.draw_colored_polygon(poly, Color(col.darkened(0.15 * float(k % 3)), a))
	if p < 0.35:
		var k2 := 1.0 - p / 0.35
		_layer.draw_circle(c, 26.0 * (1.0 - k2 * 0.5), Color(1, 0.95, 0.8, 0.45 * k2))


# Styles: drops, bubbles, powder, dirt, rock, dust (along the ground, for fainting) and confetti.
func _draw_debris_style(e: Dictionary, p: float, style: String) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var t: float = float(e["t"])
	var a := 1.0 if p < 0.55 else 1.0 - (p - 0.55) / 0.45
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 29) % 40) * 0.03
		var spd := 60.0 + float((sd + k * 13) % 50)
		match style:
			"bubbles":
				var q := c + Vector2(cos(ang) * 22.0 * p, -70.0 * p * (0.5 + float(k % 3) * 0.25))
				_layer.draw_arc(q, 3.0 + float(k % 3) * 1.5, 0.0, TAU, 12, Color(col.lightened(0.35), a), 1.8, true)
			"powder":
				var q2 := c + Vector2(cos(ang), sin(ang) * 0.6) * (10.0 + 30.0 * p) + Vector2(0, -10.0 * p)
				_layer.draw_circle(q2, 2.5 + 2.0 * p, Color(col, a * 0.75))
			"drops":
				var q3 := c + Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.4 * t - 120.0 * t + 320.0 * t * t)
				_layer.draw_circle(q3, 3.5 * (1.0 - p * 0.4), Color(col.lightened(0.3), a))
			"dust":
				# Grey puffs spread sideways, fast then slow, growing and fading.
				var side := 1.0 if k % 2 == 0 else -1.0
				var ez := 1.0 - (1.0 - p) * (1.0 - p)
				var spread := 10.0 + (18.0 + float((sd + k * 17) % 16)) * ez
				var q5 := c + Vector2(side * spread * (0.7 + 0.3 * absf(cos(ang))), sin(ang) * 2.5 - (2.0 + 5.0 * float(k % 3)) * ez)
				_layer.draw_circle(q5, (3.0 + float(k % 3)) * (1.0 + 1.2 * ez), Color(col, 0.6 * (1.0 - p) * (1.0 - p * 0.3)))
			"confetti":
				# Confetti is thrown up, then drifts down swaying. Pieces narrow as they flip; the first uses the caller's colour.
				var pc: Color = col if k % CONFETTI.size() == 0 else CONFETTI[k % CONFETTI.size()]
				var vx := cos(ang) * (50.0 + float((sd + k * 13) % 60))
				var vy := -150.0 - float((sd + k * 7) % 80)
				var q6 := c + Vector2(vx * t + sin(t * 7.0 + float(k)) * 6.0, vy * t + 230.0 * t * t)
				var flip := absf(cos(t * (7.0 + float(k % 5)) + float(k)))
				_layer.draw_rect(Rect2(q6 - Vector2(4.5, 0.8 + 2.6 * flip), Vector2(9.0, 1.6 + 5.2 * flip)), Color(pc, a))
			"rock", "dirt":
				var q4 := c + Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.5 * t - 140.0 * t + 360.0 * t * t)
				var hw := 4.0 + float(k % 3)
				if style == "rock":
					_layer.draw_colored_polygon(PackedVector2Array([q4 + Vector2(-hw, hw * 0.6), q4 + Vector2(0, -hw), q4 + Vector2(hw, -hw * 0.2), q4 + Vector2(hw * 0.6, hw)]), Color(col.darkened(0.1 * float(k % 3)), a))
				else:
					_layer.draw_circle(q4, hw * 0.7, Color(Color("8a6a45").darkened(0.1 * float(k % 3)), a))
			_:
				_layer.draw_circle(c + Vector2(cos(ang), sin(ang)) * 30.0 * p, 3.0, Color(col, a))


# Flight first (spin and ghosts), then the opening (halves apart, flash, rays, ground ring).
func draw_ball_enter(e: Dictionary) -> void:
	var t: float = float(e["t"])
	var bt: float = float(e["ball_t"])
	var feet: Vector2 = e["pos"]
	var from: Vector2 = e["from"]
	var accent: Color = e["color"]
	var land := feet + Vector2(0, -6)
	if t < bt:
		var q := t / bt
		# The arc height depends on the distance.
		var arc := minf(70.0, from.distance_to(land) * 0.55)
		for k in 3:
			var qk := maxf(0.0, q - 0.07 * float(k + 1))
			var tp := from.lerp(land, qk) + Vector2(0, -arc * 4.0 * qk * (1.0 - qk))
			_layer.draw_circle(tp, 6.5 - float(k), Color(accent.lerp(Color.WHITE, 0.4), 0.35 - 0.1 * float(k)))
		var bp := from.lerp(land, q) + Vector2(0, -arc * 4.0 * q * (1.0 - q))
		GlyphShapes.draw_ball(_layer, bp, 9.5, t * 16.0, 1.0, e.get("ball", GlyphShapes.BALL_RED))
		return
	var p := clampf((t - bt) / maxf(0.01, float(e["life"]) - bt), 0.0, 1.0)
	var body := feet + Vector2(0, -float(e["body_h"]))
	var fade := 1.0 - p
	# Ground ring in the team colour.
	_layer.draw_set_transform(feet, 0.0, Vector2(1.0, 0.45))
	_layer.draw_arc(Vector2.ZERO, lerpf(10.0, 54.0, 1.0 - fade * fade), 0.0, TAU, 32, Color(accent, fade), 4.5 * (1.0 - p * 0.5), true)
	_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
	# The two halves fly apart.
	if p < 0.4:
		var hp := p / 0.4
		var ha := 1.0 - hp
		var top := land + Vector2(-4.0 * hp, -16.0 * hp)
		var bot := land + Vector2(3.0 * hp, 4.0 * hp)
		_layer.draw_colored_polygon(GlyphShapes.half_disc(top, 9.5, PI - 0.9 * hp, TAU - 0.9 * hp), Color(e.get("ball", GlyphShapes.BALL_RED), ha))
		_layer.draw_colored_polygon(GlyphShapes.half_disc(bot, 9.5, 0.4 * hp, PI + 0.4 * hp), Color(1, 1, 1, ha))
	# Rays pushed outwards.
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var r0 := 6.0 + 30.0 * p
	var r1 := r0 + 30.0 * (1.0 - p * 0.6) * (0.75 + 0.25 * float((sd + 3) % 2))
	for k in n:
		var ang := TAU * float(k) / float(n) + float(sd % 31) * 0.05
		var d := Vector2(cos(ang), sin(ang) * 0.85)
		var nn := Vector2(-d.y, d.x) * (2.6 * fade + 0.4)
		var len_k := r1 if k % 2 == 0 else lerpf(r0, r1, 0.65)
		_layer.draw_colored_polygon(PackedVector2Array([body + d * r0 + nn, body + d * len_k, body + d * r0 - nn]), Color(Color.WHITE.lerp(accent, 0.25 * float(k % 2)), fade))
	# Brightest at the moment of opening, then shrinks quickly.
	var fa := fade * fade * fade
	_layer.draw_circle(body, 12.0 + 22.0 * p, Color(accent.lerp(Color.WHITE, 0.7), 0.35 * fa))
	_layer.draw_circle(body, 9.0 + 14.0 * p * (1.0 - p), Color(1, 1, 1, 0.95 * fa))


func draw_pillars(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var sd: int = int(e["seed"])
	var a: float = sin(p * PI)
	for k in 3:
		var x := c.x + (float(k) - 1.0) * 18.0
		var h := 140.0 * minf(1.0, p * 2.5) * (1.0 if k == 1 else 0.75)
		var w := (14.0 if k == 1 else 8.0) * (1.0 - p * 0.4)
		_layer.draw_rect(Rect2(x - w * 0.5, c.y - h, w, h), Color(col, 0.35 * a))
		_layer.draw_rect(Rect2(x - w * 0.18, c.y - h, w * 0.36, h), Color(1, 1, 1, 0.6 * a))
	for k in 10:
		var ph := fmod(p * 1.6 + float((sd + k * 17) % 100) / 100.0, 1.0)
		var x2 := c.x + float(((sd + k * 23) % 60) - 30)
		var y2 := c.y - ph * 120.0
		_layer.draw_circle(Vector2(x2, y2), 2.5, Color(col.lightened(0.5), (1.0 - ph) * a))


func draw_streak(e: Dictionary, p: float) -> void:
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	var col: Color = e["color"]
	var a := 1.0 - p
	_layer.draw_line(a0, b0, Color(col, 0.35 * a), 22.0 * (1.0 - p * 0.5))
	_layer.draw_line(a0, b0, Color(1, 1, 1, 0.6 * a), 6.0 * (1.0 - p * 0.5))
	for k in 4:
		var q := a0.lerp(b0, float(k + 1) / 5.0)
		_layer.draw_arc(q, 14.0 + 6.0 * p, 0.0, TAU, 20, Color(col, a * (0.3 + 0.15 * float(k))), 3.0, true)


func draw_plus(e: Dictionary, p: float) -> void:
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
		_layer.draw_line(Vector2(x - s, y), Vector2(x + s, y), cc, 3.0)
		_layer.draw_line(Vector2(x, y - s), Vector2(x, y + s), cc, 3.0)


func draw_dome(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["radius"]) * (0.6 + 0.4 * minf(1.0, p * 4.0))
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var pts := PackedVector2Array()
	for k in 7:
		var ang := TAU * float(k) / 6.0 + PI / 6.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	_layer.draw_colored_polygon(pts.slice(0, 6), Color(col, 0.18 * a))
	_layer.draw_polyline(pts, Color(col.lightened(0.3), 0.9 * a), 4.0, true)
	for k in 6:
		_layer.draw_line(c, pts[k], Color(col, 0.25 * a), 2.0)


func draw_fan(e: Dictionary, p: float) -> void:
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
		_layer.draw_line(c + dir * 12.0, c + dir * length, Color(col, 0.7 * a), 4.0)
		_layer.draw_circle(c + dir * length, 4.0, Color(1, 1, 1, a))
