extends RefCounted

# Draws the choreography of ordinary moves: waves, beams, rocks, storms, attack sweeps and clash contacts.
# p is the progress of an effect from 0 to 1.

const EffectCanvas := preload("res://scripts/view/effect_canvas.gd")

var _layer: EffectCanvas


func _init(p_layer: EffectCanvas) -> void:
	_layer = p_layer


func draw_move_wave(e: Dictionary, p: float) -> void:
	var a: Vector2 = e["pos"]
	var b: Vector2 = e["to"]
	var col: Color = e["color"]
	var dir := (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.UP
	var side := Vector2(-dir.y, dir.x)
	var scale: float = float(e["s"])
	var center := a.lerp(b, clampf(p * 1.1, 0.0, 1.0))
	var fade := minf(1.0, (1.0 - p) * 4.0)
	for band in 3:
		var back := dir * float(band) * 13.0 * scale
		var points := PackedVector2Array()
		for i in 9:
			var u := float(i) / 8.0 * 2.0 - 1.0
			points.append(center - back + side * u * 52.0 * scale + dir * (1.0 - u * u) * 15.0 * scale)
		_layer.draw_polyline(points, Color(col.lightened(0.25 * float(2 - band)), fade * (0.9 - 0.2 * float(band))),
			(7.0 - float(band) * 1.5) * scale, true)
	for i in 5:
		var u := float(i) / 4.0 * 2.0 - 1.0
		var q := center + side * u * 44.0 * scale + dir * (18.0 + 8.0 * sin(float(i) * 2.4)) * scale
		_layer.draw_circle(q, (2.0 + float(i % 2)) * scale, Color(0.88, 0.98, 1.0, fade))


func draw_attack_sweep(e: Dictionary, p: float) -> void:
	var position: Vector2 = e["pos"]
	var color: Color = e["color"]
	var radius := float(e["r"])
	var half := float(e["half_angle"])
	if radius <= 2.0 or half <= 0.0:
		return
	var turn := -1.0 if bool(e["reverse"]) else 1.0
	var start := float(e["angle"]) - half * turn
	var tip := 2.0 * half * minf(1.0, p * 2.8 + 0.08)
	var tail := maxf(0.0, tip - 1.45)
	var strength := float(e["strength"])
	var alpha := minf(1.0, (1.0 - p) * 2.1)
	var edge := PackedVector2Array()
	var blade := PackedVector2Array()
	for i in 13:
		var along := float(i) / 12.0
		var ray := Vector2.from_angle(start + lerpf(tail, tip, along) * turn)
		edge.append(position + ray * radius)
		blade.append(position + ray * (radius - 2.0 - sin(PI * along) * 11.0 * strength))
	blade.reverse()
	blade.append_array(edge)
	_layer.draw_colored_polygon(blade, Color(color, 0.65 * alpha))
	_layer.draw_polyline(edge, Color(color.lightened(0.68), alpha), 2.2 * strength, true)


func draw_clash_contact(e: Dictionary, p: float) -> void:
	var point: Vector2 = e["pos"]
	var axis: Vector2 = e["axis"]
	var side := axis.orthogonal()
	var first: Color = e["color"]
	var second: Color = e["reply"]
	var scale := float(e["s"])
	var alpha := minf(1.0, (1.0 - p) * 6.0)
	var pulse := 0.5 + 0.5 * sin(p * TAU * 3.0)
	var radius := (5.0 + 2.0 * pulse) * scale
	_layer.draw_line(point - axis * radius * 1.7, point, Color(first.lightened(0.2), alpha), 5.0 * scale, true)
	_layer.draw_line(point, point + axis * radius * 1.7, Color(second.lightened(0.2), alpha), 5.0 * scale, true)
	_layer.draw_circle(point, radius * 0.58, Color(1.0, 0.99, 0.92, alpha))
	if bool(e.get("beam", false)) and p > 0.74:
		var release := inverse_lerp(0.74, 1.0, p)
		var ring_radius := lerpf(6.0, 22.0, release) * scale
		var angle := axis.angle() + PI * 0.5
		_layer.draw_arc(point, ring_radius, angle, angle + PI, 16, Color(first.lightened(0.45), 1.0 - release), 2.0, true)
		_layer.draw_arc(point, ring_radius, angle + PI, angle + TAU, 16, Color(second.lightened(0.45), 1.0 - release), 2.0, true)
	for i in _layer._scaled(6):
		var phase := fposmod(p * 2.4 + float(i) * 0.31, 1.0)
		var sign := 1.0 if i % 2 == 0 else -1.0
		var ray := side * sign + axis * sin(float(i) * 2.3) * 0.75
		var q := point + ray * (4.0 + 22.0 * phase) * scale
		var color := first if sign > 0.0 else second
		_layer.draw_line(q, q + ray * 5.0 * scale, Color(color.lightened(0.55), (1.0 - phase) * alpha), 1.8 * scale, true)


func draw_move_beam(e: Dictionary, p: float) -> void:
	var a: Vector2 = e["pos"]
	var b: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var steady := bool(e.get("steady", false))
	var reach := 1.0 if steady else minf(1.0, p * 7.0)
	var end := a.lerp(b, reach)
	var glow := (0.88 + 0.12 * sin(p * TAU * 4.0)) * minf(1.0, (1.0 - p) * 9.0) if steady \
		else minf(1.0, p * 9.0) * minf(1.0, (1.0 - p) * 5.0)
	_layer.draw_line(a, end, Color(col, 0.16 * glow), 35.0 * scale, true)
	_layer.draw_line(a, end, Color(col, 0.68 * glow), 15.0 * scale, true)
	_layer.draw_line(a, end, Color.WHITE * Color(1, 1, 1, glow), 5.0 * scale, true)
	var dir := (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.RIGHT
	var side := Vector2(-dir.y, dir.x)
	for i in 5:
		var t := fposmod(p * 3.0 + float(i) * 0.23, 1.0) * reach
		var q := a.lerp(b, t) + side * sin(float(i) * 2.7 + p * 22.0) * 8.0 * scale
		_layer.draw_circle(q, 2.5 * scale, Color(col.lightened(0.55), glow))
	if reach > 0.98 and not steady:
		_layer.draw_arc(b, 12.0 * scale * (0.7 + 0.4 * sin(p * 25.0)), 0.0, TAU, 20, Color(col, glow), 3.0 * scale, true)


func draw_move_rocks(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	for i in 5:
		var phase := clampf(p * 1.35 - float(i) * 0.08, 0.0, 1.0)
		if phase <= 0.0:
			continue
		var x := float((i * 41 + int(e["seed"])) % 90 - 45) * scale
		var y := float((i * 23) % 35 - 17) * scale
		var landing := c + Vector2(x, y)
		var q := landing + Vector2(0, -85.0 * scale * (1.0 - phase) * (1.0 - phase))
		var radius := (8.0 + float(i % 3) * 3.0) * scale
		_layer.draw_arc(landing, radius * 1.4, 0.0, TAU, 16, Color(col.darkened(0.5), 0.45 * phase), 2.0, true)
		if phase < 0.92:
			var poly := PackedVector2Array([q + Vector2(-radius, -radius * 0.2), q + Vector2(-radius * 0.3, -radius),
				q + Vector2(radius * 0.8, -radius * 0.8), q + Vector2(radius, radius * 0.5), q + Vector2(-radius * 0.5, radius)])
			_layer.draw_colored_polygon(poly, Color(col.darkened(0.2), 1.0))
			_layer.draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[4], poly[0]]), Color(col.lightened(0.25), 0.8), 2.0)
		else:
			_layer.draw_arc(landing, radius * (1.0 + (phase - 0.92) * 12.0), 0.0, TAU, 16, Color(col, (1.0 - phase) * 10.0), 3.0, true)


func draw_move_storm(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var alpha := minf(1.0, p * 5.0) * minf(1.0, (1.0 - p) * 4.0)
	var radius := 70.0 * scale
	_layer.draw_arc(c, radius, 0.0, TAU, 32, Color(col, 0.45 * alpha), 2.0, true)
	for i in 15:
		var theta := float(i) * 2.399 + p * (3.0 + float(i % 3) * 0.5)
		var r := radius * (0.2 + 0.75 * float((i * 37) % 13) / 13.0)
		var q := c + Vector2(cos(theta), sin(theta) * 0.55) * r
		var tail := Vector2(cos(theta + 0.7), sin(theta + 0.7) * 0.55) * (7.0 + float(i % 4) * 3.0) * scale
		_layer.draw_line(q - tail, q, Color(col.lightened(0.5), alpha), 2.0 * scale, true)
		if i % 3 == 0:
			_layer.draw_circle(q, 2.0 * scale, Color.WHITE * Color(1, 1, 1, alpha))


func draw_move_psychic(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var fade := minf(1.0, (1.0 - p) * 4.0)
	for i in 3:
		var r := (55.0 - p * 44.0 + float(i) * 10.0) * scale
		_layer.draw_set_transform(c, p * (1.5 + float(i) * 0.4), Vector2(1.0, 0.65))
		_layer.draw_arc(Vector2.ZERO, maxf(7.0, r), 0.0, TAU, 32, Color(col.lightened(float(i) * 0.16), fade * (0.9 - 0.18 * float(i))), 3.0 * scale, true)
		_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
	if p > 0.63:
		_layer.draw_line(c - Vector2(21, 0) * scale, c + Vector2(21, 0) * scale, Color.WHITE * Color(1, 1, 1, fade), 3.0 * scale)


func draw_move_drain(e: Dictionary, p: float) -> void:
	var source: Vector2 = e["pos"]
	var target: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var fade := minf(1.0, (1.0 - p) * 4.0)
	_layer.draw_line(target, source, Color(col, fade * 0.24), 6.0 * scale, true)
	for i in 7:
		var t := fposmod(p * 1.8 + float(i) / 7.0, 1.0)
		var q := target.lerp(source, t)
		_layer.draw_circle(q, (2.5 + float(i % 3)) * scale, Color(col.lightened(0.45), fade))
	_layer.draw_arc(target, 20.0 * scale, 0.0, TAU, 24, Color(col, fade * 0.7), 2.0, true)
	_layer.draw_arc(source, (8.0 + 12.0 * p) * scale, 0.0, TAU, 24, Color(col.lightened(0.4), fade), 2.0, true)


func draw_move_bubbles(e: Dictionary, p: float) -> void:
	var a: Vector2 = e["pos"]
	var b: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var direction := (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.RIGHT
	var side := Vector2(-direction.y, direction.x)
	for i in 5:
		var t := clampf(p * 1.55 - float(i) * 0.12, 0.0, 1.0)
		if t <= 0.0 or t >= 1.0:
			continue
		var q := a.lerp(b, t) + side * sin(t * 8.0 + float(i) * 1.8) * 13.0 * scale
		var r := (7.0 + float(i % 3) * 2.0) * scale
		_layer.draw_circle(q, r, Color(col, 0.18))
		_layer.draw_arc(q, r, -PI * 0.9, PI * 0.3, 14, Color(0.9, 1.0, 1.0, 0.9), 2.0 * scale, true)
		_layer.draw_circle(q + Vector2(-r * 0.3, -r * 0.35), 2.0 * scale, Color.WHITE)


func draw_move_quake(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	for pulse in 1:
		var t := (p - float(pulse) * 0.28) / 0.42
		if t < 0.0 or t > 1.0:
			continue
		var r := (12.0 + 86.0 * t) * scale
		var pts := PackedVector2Array()
		for i in 25:
			var ang := TAU * float(i) / 24.0
			var jag := 1.0 + 0.08 * sin(float(i * 17 + pulse * 9))
			pts.append(c + Vector2(cos(ang), sin(ang) * 0.55) * r * jag)
		_layer.draw_polyline(pts, Color(col, (1.0 - t) * 0.85), 3.0 * scale, true)
		for i in 6:
			var ang := TAU * float(i) / 6.0 + float(pulse) * 0.28
			var at := c + Vector2(cos(ang), sin(ang) * 0.55) * r * 0.6
			_layer.draw_line(at, at + Vector2(cos(ang + 0.25), sin(ang + 0.25) * 0.55) * 15.0 * scale,
				Color(col.darkened(0.35), (1.0 - t) * 0.8), 2.0 * scale)
