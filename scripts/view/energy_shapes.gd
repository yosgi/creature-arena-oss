extends RefCounted

# Shapes made of fire, electricity, light, gravity, time and other energy, used by projectiles, lasting ultimates and
# one-shot scenes.
# Static functions that draw on the given canvas item; time and progress are parameters.

const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")


static func draw_thunderbank(ci: CanvasItem, at: Vector2, heading: Vector2, scale: float, tint: Color, returning: bool) -> void:
	var across := heading.orthogonal() * scale
	var ahead := heading * scale
	var stretch := 1.46 if returning else 1.0
	var bolt := PackedVector2Array([at - ahead * 36.0 * stretch, at - ahead * 23.0 * stretch + across * 4.0,
		at - ahead * 19.0 * stretch - across * 4.0, at - ahead * 9.0, at + ahead * 9.0])
	ci.draw_polyline(bolt, Color(tint, 0.34), (12.0 if returning else 9.0) * scale, true)
	ci.draw_polyline(bolt, tint, 3.0 * scale, true)
	ci.draw_colored_polygon(PackedVector2Array([at + ahead * 12.0, at - ahead * 5.0 + across * 5.7,
		at - ahead * 1.0, at - ahead * 5.0 - across * 5.7]), Color("f7fbff") if returning else Color("fff4b2"))


static func draw_cinder_wisp(ci: CanvasItem, at: Vector2, heading: Vector2, age: float, tint: Color) -> void:
	var float_height := 3.8 * sin(age * 8.0)
	var carried := at - Vector2(0.0, float_height)
	var tongue := carried + Vector2.UP * 17.0 - heading * 4.0
	var side := heading.orthogonal()
	for i in range(1, 4):
		var tail := at - heading * float(i) * 5.0 + side * sin(age * 11.0 - float(i)) * 3.8
		ci.draw_circle(tail, 3.6 - float(i) * 0.64, Color(tint, 0.59 / float(i)))
	var outline := PackedVector2Array([carried - Vector2(7.6, 2.0), tongue, carried + Vector2(8.0, 2.0), carried + Vector2(0.0, 7.0)])
	ci.draw_colored_polygon(outline, Color(tint.darkened(0.35), 0.83))
	ci.draw_colored_polygon(PackedVector2Array([carried - Vector2(4.0, 0.0), tongue.lerp(carried, 0.33),
		carried + Vector2(4.2, 0.0), carried + Vector2(0.0, 3.8)]), Color(tint.lightened(0.65), 0.93))


static func draw_time_seed(ci: CanvasItem, origin: Vector2, center: Vector2, radius: float, progress: float) -> void:
	ci.draw_circle(center, radius, Color("6cbd81", 0.13 + 0.12 * progress))
	ci.draw_arc(center, radius, 0.0, TAU, 36, Color("d5f5a5", 0.53 + 0.4 * progress), 2.0, true)
	var flight := smoothstep(0.0, 0.46, progress)
	if progress < 0.46:
		var seed := origin.lerp(center, flight) - Vector2(0.0, sin(PI * flight) * 39.0 + (1.0 - flight) * 19.0)
		GlyphShapes.draw_orbit_item(ci, "leaf", seed, flight * TAU, 10.0, Color("e4fb97"))
		return
	var growth := smoothstep(0.43, 0.94, progress)
	var stem := center + Vector2(-2.0, -6.0 - growth * 15.0)
	ci.draw_line(center, stem, Color("81dc7a"), 3.1, true)
	for i in [-1.0, 1.0]:
		var leaf := stem + Vector2(float(i) * (2.0 + growth * 5.0), 1.0)
		GlyphShapes.draw_orbit_item(ci, "leaf", leaf, -0.42 * float(i), 5.0 + growth * 5.5, Color("c3f090"))
	draw_time_roots(ci, center, radius, growth, Vector2.UP, 0.32 + progress * 0.55)


static func draw_time_roots(ci: CanvasItem, center: Vector2, radius: float, growth: float, direction: Vector2, alpha: float) -> void:
	for i in 5:
		var axis := direction.rotated(float(i) * TAU / 5.0)
		var base := center + axis * radius * 0.91
		var mid := base.lerp(center, 0.52 * growth) + axis.orthogonal() * radius * growth * 0.18
		var tip := base.lerp(center, 0.79 * growth) - Vector2(0, 3.0 * growth)
		ci.draw_polyline(PackedVector2Array([base, mid, tip]), Color("50975c", 0.75 * alpha), 4.1, true)
		ci.draw_polyline(PackedVector2Array([mid, tip]), Color("c5f4a0", alpha), 1.8, true)


static func draw_time_echo_lane(ci: CanvasItem, origin: Vector2, heading: Vector2, length: float, progress: float) -> void:
	var marks := maxi(1, int(ceil(length / 29.0)))
	for i in marks:
		var offset := float(i) * 29.0
		var beat := smoothstep(float(i) / float(marks) * 0.64, 0.87, progress)
		var start := origin + heading * offset
		var length_left := minf(13.0 + beat * 8.0, length - offset)
		ci.draw_line(start, start + heading * length_left, Color("a3e4cf", 0.24 + beat * 0.60), 2.5, true)
		ci.draw_circle(start, 2.8, Color("d5f6e9", 0.20 + beat * 0.61))


static func draw_compression_shell(ci: CanvasItem, center: Vector2, radius: float, lock: float, outward: float,
		hit_side: Vector2, flash: float, alpha: float) -> void:
	for i in 4:
		var axis := Vector2.from_angle(-PI * 0.25 + float(i) * PI * 0.5)
		var edge := center + axis * radius * (1.0 + (1.0 - lock) * 0.56 + outward)
		var side := axis.orthogonal() * radius * 0.53
		var corner := axis * radius * 0.25
		var struck := smoothstep(0.20, 0.93, axis.dot(hit_side)) * clampf(flash, 0.0, 1.0)
		if struck > 0.04:
			edge += axis * struck * 4.0
		var points := PackedVector2Array([edge - side - corner, edge - side * 0.68, edge + side * 0.68, edge + side - corner])
		ci.draw_colored_polygon(points, Color("7fafd4", alpha * (0.39 + struck * 0.50)))
		ci.draw_polyline(points, Color(Color("a5dafa").lerp(Color.WHITE, struck), alpha * (0.76 + struck * 0.24)), 2.5 + struck * 3.0, true)
		if struck > 0.12:
			var crack := PackedVector2Array([edge - side * 0.53, edge - axis * 7.0, edge + side * 0.12, edge - axis * 13.0 + side * 0.43])
			ci.draw_polyline(crack, Color("fff4f3", struck * alpha), 2.0, true)


static func draw_beam_struggle(ci: CanvasItem, contact: Vector2, axis: Vector2, drift: float, time: float) -> void:
	var radius := 8.5 + absf(drift) * 0.44
	var cross := axis.orthogonal()
	ci.draw_circle(contact, radius * 1.55, Color("fff3a8", 0.17))
	ci.draw_circle(contact, radius * 0.75, Color("fff9db", 0.94))
	for i in 6:
		var phase := fposmod(time * (2.1 + float(i % 3) * 0.24) + float(i) * 0.23, 1.0)
		var direction := cross * (-1.0 if i % 2 == 0 else 1.0) + axis * cos(float(i) * 2.15) * 0.84
		var at := contact + direction * (radius * 0.55 + 20.0 * phase)
		ci.draw_line(at, at + direction * (7.0 + 6.0 * phase), Color("fff0be", (1.0 - phase) * 0.89), 2.4, true)


static func draw_gravity_charge(ci: CanvasItem, palm: Vector2, radius: float, progress: float) -> void:
	var squeeze := smoothstep(0.07, 0.83, progress)
	var reach := lerpf(radius * 0.78, 5.0, squeeze)
	ci.draw_circle(palm, 5.5 + 4.0 * squeeze, Color("703b99", 0.38 + 0.29 * squeeze))
	for i in 3:
		var angle := float(i) * TAU / 3.0 - progress * 2.6
		ci.draw_arc(palm, reach, angle, angle + 1.17, 18, Color("ddaaff", 0.65), 2.9, true)
		ci.draw_arc(palm, reach * 0.72, angle + 0.23, angle + 0.92, 12, Color("f9e2ff", 0.78), 1.8, true)


static func draw_entei_ember(ci: CanvasItem, paw: Vector2, time: float) -> void:
	for i in 3:
		var rise := fposmod(time * 1.6 + float(i) * 0.36, 1.0)
		var at := paw - Vector2((float(i) - 1.0) * 8.0, rise * 21.0)
		ci.draw_circle(at, 3.7 - rise * 2.3, Color("ff9b4d", (1.0 - rise) * 0.88))
	ci.draw_arc(paw, 7.0 + sin(time * 8.0) * 1.2, 0.05, PI - 0.05, 14, Color("e7aa64", 0.73), 2.3, true)


static func draw_wish_star(ci: CanvasItem, at: Vector2, axis: Vector2, age: float, core: bool, tint: Color) -> void:
	var size := 11.2 if core else 7.5
	var side := axis.orthogonal()
	for i in range(1, 5):
		var part := float(i) / 5.0
		var q := at - axis * size * part * 3.1 + side * sin(age * 24.0 - i * 1.29) * 3.5
		GlyphShapes.draw_starburst(ci, q, (1.0 - part) * size * 0.73, 4, Color(tint, 0.76 - part * 0.49), 0.49)
	GlyphShapes.draw_starburst(ci, at, size, 5, tint, 0.48)
	GlyphShapes.draw_starburst(ci, at, size * 0.61, 5, Color("fff9d9"), 0.48)


static func draw_volt_thread(ci: CanvasItem, at: Vector2, heading: Vector2, age: float, tint: Color) -> void:
	var side := heading.orthogonal()
	for i in [-1.0, 1.0]:
		var thread := PackedVector2Array()
		for j in 7:
			var progress := float(j) / 6.0
			var curl := sin(progress * TAU * 1.35 - age * 34.0) * (1.0 - progress)
			thread.append(at + heading * lerpf(-25.0, 9.0, progress) + side * (float(i) * 5.0 * curl))
		ci.draw_polyline(thread, Color(tint, 0.34), 3.8, true)
		ci.draw_polyline(thread, tint.lightened(0.28), 1.55, true)
	ci.draw_circle(at + heading * 6.0, 2.5, Color("fff2c2"))


static func draw_dread_warning(ci: CanvasItem, at: Vector2, radius: float, progress: float) -> void:
	ci.draw_circle(at, radius, Color("6b3b85", 0.17 + progress * 0.12))
	ci.draw_arc(at, radius, 0.0, TAU, 40, Color("d091ec", 0.55 + progress * 0.31), 2.2, true)
	for i in 3:
		var angle := float(i) * TAU / 3.0 - progress * 0.52
		var claw := Vector2.from_angle(angle)
		var point := at + claw * radius * lerpf(0.94, 0.27, smoothstep(0.07, 0.97, progress))
		var bend := claw.orthogonal() * radius * 0.24
		ci.draw_polyline(PackedVector2Array([at + claw * radius * 0.87 + bend, point + bend * 0.66, point]),
			Color("f1bee9", 0.46 + progress * 0.38), 2.1, true)


static func draw_dread_mark(ci: CanvasItem, at: Vector2, time: float, alpha: float) -> void:
	var hover := at + Vector2(0, sin(time * 5.4) * 2.3)
	ci.draw_arc(hover, 10.0, 0.14, PI - 0.17, 19, Color("c7a3ee", alpha * 0.80), 2.35, true)
	ci.draw_line(hover + Vector2(0, -9.0), hover + Vector2(0, 1.0), Color("ecd0fc", 0.81 * alpha), 1.8, true)
	ci.draw_circle(hover + Vector2(0, 5), 2.5, Color("bc83e8", alpha))


static func draw_hex_wisp(ci: CanvasItem, at: Vector2, heading: Vector2, age: float, cast_side: float, tint: Color) -> void:
	var side := heading.orthogonal()
	var flank := not is_zero_approx(cast_side)
	var k := 0.86 if flank else 1.05
	var hue := tint.lerp(Color("a0ecf5"), 0.80) if flank else tint
	var vapor := PackedVector2Array()
	for j in 9:
		var p := float(j) / 8.0
		var release_curve := cast_side * (1.0 - smoothstep(0.05, 0.26, age)) * 18.0
		vapor.append(at - heading * 27.0 * k * (1.0 - p) + side * release_curve * (1.0 - p)
			+ side * sin((1.0 - p) * TAU * 1.35 + age * 22.0) * 7.0 * k * (1.0 - p))
	ci.draw_polyline(vapor, Color(hue, 0.69), 3.7 * k, true)
	var spot := at + heading * 2.0
	ci.draw_circle(spot, 6.4 * k, Color(hue, 0.56))
	ci.draw_circle(spot + heading * 2.0, 3.4 * k, Color("f9dcff") if not flank else Color("d3fcff"))


static func draw_compressed_pulse(ci: CanvasItem, at: Vector2, heading: Vector2, age: float, tint: Color) -> void:
	var side := heading.orthogonal()
	for i in range(2, -1, -1):
		var spread := (15.0 + float(i) * 4.0 + 3.2 * sin(age * 21.0 - i * 0.72))
		var wave := PackedVector2Array()
		for j in 11:
			var lateral := float(j) / 5.0 - 1.0
			wave.append(at + side * (lateral * spread) + heading * (10.0 * (1.0 - lateral * lateral) - float(i) * 8.0))
		ci.draw_polyline(wave, Color(tint.darkened(0.42), 0.68 - float(i) * 0.15), 8.0 - float(i) * 2.0, true)
		ci.draw_polyline(wave, Color(tint.lightened(0.56), 0.91 - float(i) * 0.22), 2.7 - float(i) * 0.55, true)


static func draw_magnetic_shot(ci: CanvasItem, at: Vector2, heading: Vector2, path: Array, altitude: float, tint: Color) -> void:
	var raise := Vector2(0, -altitude)
	for j in range(1, path.size()):
		var alpha := float(j) / float(path.size() - 1)
		ci.draw_line(Vector2(path[j - 1]) + raise, Vector2(path[j]) + raise, Color(tint, alpha * 0.72), 1.5 + alpha * 2.2, true)
	var side := heading.orthogonal() * 7.0
	ci.draw_colored_polygon(PackedVector2Array([at + heading * 11.0, at + side - heading * 4.0, at - heading * 11.0, at - side - heading * 4.0]),
		Color(tint.darkened(0.34)))
	ci.draw_line(at - heading * 9.0, at + heading * 11.0, Color(tint.lightened(0.49)), 2.5, true)


static func draw_magnetic_mark(ci: CanvasItem, center: Vector2, radius: float, t: float, alpha: float) -> void:
	for i in 2:
		var angle := t * 1.72 + float(i) * PI
		var dir := Vector2.from_angle(angle)
		var at := center + Vector2(dir.x * radius, dir.y * radius * 0.45 - 8.0)
		var ink := Color("92e4ed") if i == 0 else Color("efa1a2")
		draw_magnetic_bracket(ci, at, angle + PI, ink, alpha)


static func draw_magnetic_bracket(ci: CanvasItem, at: Vector2, angle: float, tint: Color, alpha: float) -> void:
	var axis := Vector2.from_angle(angle)
	var side := axis.orthogonal()
	var metal := PackedVector2Array([at + axis * 7.0 - side * 5.0, at - side * 5.0,
		at - axis * 3.0, at + side * 5.0, at + axis * 7.0 + side * 5.0])
	ci.draw_polyline(metal, Color(tint.darkened(0.42), alpha), 5.0, true)
	ci.draw_polyline(metal, Color(tint, alpha), 2.0, true)


static func draw_compression(ci: CanvasItem, center: Vector2, radius: float, phase: float, beat: int) -> void:
	var tint: Color = [Color("8bd9fb"), Color("d1a6ff"), Color("ffac90")][beat]
	ci.draw_circle(center, radius, Color(tint, 0.075 + 0.055 * phase))
	ci.draw_arc(center, radius, 0.0, TAU, 52, Color(tint, 0.58), 1.5, true)
	var orbit := lerpf(0.35, 0.88, phase) if beat == 0 else lerpf(1.0, 0.20, phase)
	var point := center - Vector2(0, 9.0)
	for i in 8:
		var angle := float(i) * TAU / 8.0 + phase * 0.21
		var axis := Vector2.from_angle(angle)
		var edge := point + axis * radius * orbit
		var length := 12.0 + 6.0 * phase
		var tail := edge - axis * length if beat == 0 else edge + axis * length
		ci.draw_line(tail, edge, Color(tint, 0.73), 1.4 if beat < 2 else 2.9, true)
	ci.draw_circle(point, 2.0 + phase * float(beat + 1) * 2.3, Color(tint.lightened(0.52), 0.85), true)


static func draw_ember_pool(ci: CanvasItem, at: Vector2, radius: float, age: float, opacity: float) -> void:
	ci.draw_circle(at, radius, Color("92351d", 0.33 * opacity))
	for i in 7:
		var ray := Vector2.from_angle(i * 2.399)
		var phase := fposmod(age * 1.9 + i * 0.381, 1.0)
		var start := at + ray * radius * (0.23 + float(i % 4) * 0.20)
		var finish := start + ray * radius * 0.18
		ci.draw_line(start, finish, Color("fa6938", opacity * 0.63), 1.6, true)
		ci_flame(ci, start, Vector2.UP, 4.0 + sin(phase * PI) * 10.0, opacity * (1.0 - phase) * 0.72)


static func draw_charge_edge(ci: CanvasItem, at: Vector2, axis: Vector2, width: float, color: Color, sharp: bool) -> void:
	var flank := axis.orthogonal() * width * 0.36
	var tip := at + axis * width * (0.94 if sharp else 0.62)
	var tail := at - axis * width * 0.92
	ci.draw_colored_polygon(PackedVector2Array([tail - flank, at - flank, tip, at + flank, tail + flank, at - axis * width * 0.24]), Color(color, 0.65))
	ci.draw_polyline(PackedVector2Array([at - flank, tip, at + flank]), color.lightened(0.65), 2.8, true)


static func draw_wishfall_site(ci: CanvasItem, at: Vector2, radius: float, progress: float, final_hit: bool) -> void:
	var strength := 0.52 + progress * 0.36
	ci.draw_circle(at, radius, Color("50445b", strength * 0.39), true)
	ci.draw_arc(at, radius, 0.0, TAU, 30, Color("ffe6af", strength), 1.9 if not final_hit else 2.7, true)
	var height := (128.0 if final_hit else 71.0) * (1.0 - smoothstep(0.08, 1.0, progress))
	var star := at - Vector2(height * 0.20, height)
	var size := radius * (0.58 if final_hit else 0.60)
	ci.draw_line(star - Vector2(6.0, 34.0 if final_hit else 25.0), star, Color("f7c371", strength * 0.65), 3.0, true)
	GlyphShapes.draw_starburst(ci, star, size, 5, Color("ffe687", strength), 0.44)
	GlyphShapes.draw_starburst(ci, star, size * 0.60, 5, Color("fff8dd", strength), 0.48)


static func draw_eye(ci: CanvasItem, at: Vector2, radius: float, alpha: float) -> void:
	ci.draw_arc(at + Vector2(0.0, radius * 0.48), radius, -2.44, -0.70, 16, Color("bb8ff0", 0.95 * alpha), 2.4, true)
	ci.draw_arc(at - Vector2(0.0, radius * 0.48), radius, 0.69, 2.45, 16, Color("8b63bc", 0.94 * alpha), 2.4, true)
	ci.draw_circle(at, radius * 0.31, Color("1c1730", 0.95 * alpha), true)
	ci.draw_line(at - Vector2(0, radius * 0.28), at + Vector2(0, radius * 0.28), Color("e9b6ff", alpha), 1.8, true)


static func draw_mean_look_mark(ci: CanvasItem, feet: Vector2, radius: float, alpha: float) -> void:
	ci.draw_set_transform(feet, 0.0, Vector2(1.0, 0.57))
	draw_eye(ci, Vector2.ZERO, radius, alpha * 0.79)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


static func draw_fire_blast_glyph(ci: CanvasItem, center: Vector2, radius: float, phase: float, core: Color, alpha: float) -> void:
	var span := radius * 0.84
	var junction := center + Vector2(0.03, -0.11) * span
	var start := center + Vector2(0.09, -0.86) * span
	var ends := PackedVector2Array([center + Vector2(-0.87, 0.62) * span, center + Vector2(0.85, 0.66) * span])
	var strokes := [
		PackedVector2Array([center + Vector2(-0.81, -0.26) * span, center + Vector2(0.77, -0.33) * span]),
		PackedVector2Array([start, junction, ends[0]]),
		PackedVector2Array([junction, ends[1]]),
	]
	for stroke in strokes:
		ci.draw_polyline(stroke, Color("dc4823", alpha * 0.60), radius * 0.28, true)
		ci.draw_polyline(stroke, Color("fa8b36", alpha), radius * 0.15, true)
		ci.draw_polyline(stroke, Color(core, alpha), radius * 0.065, true)
		var foot: Vector2 = stroke[-1]
		var root: Vector2 = stroke[0]
		for i in 4:
			var along := (float(i) + 0.48) * 0.23
			var flame := root.lerp(foot, along)
			var lift := radius * (0.13 + 0.10 * sin(phase * TAU + float(i) * 1.87))
			ci_flame(ci, flame, Vector2(0.14, -1.0).normalized(), lift, alpha * 0.78)


static func ci_flame(ci: CanvasItem, foot: Vector2, up: Vector2, height: float, alpha: float) -> void:
	if height < 1.0:
		return
	var side := up.orthogonal()
	for layer in 2:
		var size := height * (1.0 if layer == 0 else 0.56)
		var tint := Color("f96a27", alpha) if layer == 0 else Color("ffdc78", alpha)
		ci.draw_colored_polygon(PackedVector2Array([foot - side * size * 0.27, foot + up * size * 0.37 - side * size * 0.30,
			foot + up * size, foot + up * size * 0.58 + side * size * 0.19, foot + side * size * 0.23]), tint)


static func draw_fire_vortex(ci: CanvasItem, center: Vector2, radius: float, age: float, alpha: float, front: bool) -> void:
	if not front:
		ci.draw_circle(center, radius, Color("c84c25", alpha * 0.18))
		ci.draw_arc(center, radius, 0.0, TAU, 30, Color("ed7e36", alpha * 0.72), 2.1, true)
	for i in 10:
		var angle := age * 8.8 + TAU * float(i) / 10.0
		var direction := Vector2.from_angle(angle)
		if (direction.y > 0.0) != front:
			continue
		var orbit := radius * (0.76 + 0.08 * sin(age * 8.0 + i))
		var start := center + Vector2(direction.x, direction.y * 0.57) * orbit
		var flicker := 0.68 + 0.32 * sin(age * 15.0 + i * 2.4)
		var tongue := Vector2.UP.lerp(direction.orthogonal(), 0.37).normalized()
		ci_flame(ci, start, tongue, (15.0 + 21.0 * flicker) * alpha, alpha * 0.93)
		var ember := start - direction.orthogonal() * 8.0 - Vector2(0, 16.0 + 14.0 * flicker)
		ci.draw_circle(ember, 1.5 + flicker, Color("ffd268", alpha * 0.83), true)


static func draw_committed_charge(ci: CanvasItem, start: Vector2, front: Vector2, end: Vector2, width: float, steel: bool) -> void:
	var axis := start.direction_to(end)
	if axis.is_zero_approx():
		return
	var side := axis.orthogonal()
	var trail := front - axis * minf(start.distance_to(front), 82.0)
	var col := Color("b5e6ff") if steel else Color("ffd185")
	for i in [-1.0, 1.0]:
		var span := side * float(i) * width * 0.39
		var tip := front + span * (1.6 if steel else 0.36) - Vector2(0.0, 14.0)
		var edges := PackedVector2Array([trail + span * 0.34, tip - axis * 28.0 + span, tip])
		ci.draw_polyline(edges, Color(col, 0.80), 4.2 if steel else 3.0, true)
		ci.draw_line(trail + span * 0.21, tip, Color("f8ffff", 0.86), 1.8, true)


static func draw_flare_charge(ci: CanvasItem, start: Vector2, front: Vector2, end: Vector2, width: float, clock: float) -> void:
	if start.distance_squared_to(end) < 1.0:
		return
	var axis := start.direction_to(end)
	var side := axis.orthogonal()
	var traveled := clampf((front - start).dot(axis), 0.0, start.distance_to(end))
	var tail := front - axis * minf(116.0, traveled)
	for paw in 4:
		var near := paw >= 2
		var stride := fposmod(clock * 5.3 + float(paw) * 0.24, 1.0)
		var lag := minf(traveled, (18.0 if near else 4.0) + stride * 26.0)
		var stance := side * width * (0.20 if paw % 2 == 0 else -0.20)
		var foot := front - axis * lag + stance
		ci_flame(ci, foot, (Vector2.UP - axis * 0.78).normalized(),
			width * lerpf(0.50, 0.28, stride), 0.93 * (1.0 - stride))
	ci.draw_line(start, end, Color("a74a21", 0.28), width * 0.72, true)
	ci.draw_line(tail, front, Color("a63619", 0.63), width * 0.64, true)
	for edge in [-1.0, 1.0]:
		var offset := side * width * 0.29 * float(edge)
		for i in 8:
			var progress := float(i) / 8.0
			var foot := front.lerp(tail, progress) + offset * (0.72 + 0.28 * progress)
			var height := (16.0 + 19.0 * (1.0 - progress)) * (0.78 + 0.22 * sin(clock * 24.0 + i * 2.1 + edge))
			ci_flame(ci, foot, (Vector2.UP - axis * 0.66).normalized(), height, 0.96 - 0.55 * progress)
	ci.draw_arc(front + axis * 4.0, width * 0.43, axis.angle() - 0.80, axis.angle() + 0.80, 14, Color("ffc470", 0.81), 3.0, true)


static func draw_volt_mesh(ci: CanvasItem, feet: Vector2, radius: float, clock: float, closure: float, anchor_axis: Vector2) -> void:
	var contraction := smoothstep(0.29, 0.90, closure)
	var r := radius * lerpf(1.38, 1.04, contraction)
	var ink := Color("ffe18c", 0.83 + 0.11 * sin(clock * 20.0))
	var frame := PackedVector2Array()
	for i in 5:
		var ray := anchor_axis.rotated(TAU * float(i % 4) / 4.0)
		frame.append(feet + Vector2(ray.x, ray.y * 0.69) * r - Vector2(0.0, 2.0))
	var bind := smoothstep(0.14, 0.88, closure)
	if bind > 0.0:
		ci.draw_polyline(frame, Color("805b33", 0.89 * bind), 5.4, true)
		ci.draw_polyline(frame, Color(ink, ink.a * bind), 2.5, true)
		for i in range(1, 4):
			var fraction := float(i) / 4.0
			var thread := Color(ink, ink.a * smoothstep(0.12 * i, 0.85, closure))
			ci.draw_line(frame[0].lerp(frame[1], fraction), frame[3].lerp(frame[2], fraction), thread, 1.9, true)
			ci.draw_line(frame[0].lerp(frame[3], fraction), frame[1].lerp(frame[2], fraction), thread, 1.9, true)
	for i in 4:
		var live := 1.0 if i == 0 else smoothstep(0.1 * i, 0.59, closure)
		ci.draw_circle(frame[i], (5.5 if i == 0 else 3.8) * live, Color("fff5bd", 0.94 * live))


static func draw_mirror_wall(ci: CanvasItem, center: Vector2, heading: Vector2, radius: float) -> void:
	var at := center + heading * 25.0
	var edge := heading.orthogonal() * radius
	var up := Vector2(0, 35)
	var plate := PackedVector2Array([at - edge - up, at + edge - up, at + edge + up * 0.56, at - edge + up * 0.56])
	ci.draw_colored_polygon(plate, Color("9bdcff", 0.29))
	plate.append(plate[0])
	ci.draw_polyline(plate, Color("dbfbff", 0.80), 3.0, true)


static func draw_mew_psychic_shot(ci: CanvasItem, at: Vector2, axis: Vector2, branch: bool, age: float, tint: Color) -> void:
	var side := axis.orthogonal()
	var span := 24.0 if branch else 37.0
	var shimmer := 0.82 + 0.18 * sin(age * 21.0)
	ci.draw_line(at - axis * span, at, Color(tint, 0.65 * shimmer), 3.4 if branch else 7.1, true)
	var tip := at + axis * (7.0 if branch else 10.0)
	var core := side * (3.1 if branch else 6.6)
	ci.draw_colored_polygon(PackedVector2Array([tip, at + core, at - axis * 11.0, at - core]),
		Color(tint.lightened(0.53), 0.94))


static func draw_ground_flame_fan(ci: CanvasItem, start: Vector2, axis: Vector2, reach: float, half: float, clock: float, alpha: float) -> void:
	for i in 9:
		var ray := axis.rotated(lerpf(-half, half, float(i) / 8.0))
		var run := fposmod(clock * 3.6 + float(i) * 0.23, 1.0)
		var point := start + ray * reach * (0.17 + 0.79 * run)
		ci_flame(ci, point, (Vector2.UP * 0.69 + ray).normalized(), (13.0 + 12.0 * sin(PI * run)), alpha * (0.88 - 0.38 * run))
		ci.draw_line(start.lerp(point, 0.11), point, Color("de5b33", alpha * 0.38), 5.1, true)


static func draw_flame_breath(ci: CanvasItem, start: Vector2, axis: Vector2, reach: float, half: float, clock: float, alpha: float, kiln := false) -> void:
	if reach < 2.0:
		return
	var side := axis.orthogonal()
	var jet := PackedVector2Array([start])
	for i in 13:
		var t := float(i) / 12.0
		var angle := lerpf(half, -half, t)
		var length := reach * (0.82 + 0.14 * sin(t * PI) + 0.04 * sin(clock * 32.0 + float(i) * 2.0))
		jet.append(start + axis.rotated(angle) * length)
	ci.draw_colored_polygon(jet, Color("e94b1f", alpha * 0.82))
	ci.draw_colored_polygon(PackedVector2Array([start,
		start + axis.rotated(half * 0.56) * reach * 0.78, start + axis * reach * 0.91,
		start + axis.rotated(-half * 0.56) * reach * 0.75]), Color("ff9d38", alpha * 0.84))
	for i in 15:
		var along := fposmod(clock * (2.8 + 0.18 * float(i % 3)) + float(i) / 15.0, 1.0)
		var ray := axis.rotated(sin(float(i) * 2.4) * half * 0.79)
		var pos := start + ray * reach * along
		var back := minf(reach * along, 22.0 + 14.0 * along)
		var edge := ray.orthogonal() * lerpf(2.8 if kiln else 1.5, 11.0 if kiln else 7.0, along)
		ci.draw_colored_polygon(PackedVector2Array([pos - ray * back, pos + edge, pos + ray * 7.0 * (1.0 - along), pos - edge]),
			Color(Color("ffe196").lerp(Color("ff6226"), along), alpha * (0.92 - 0.42 * along)))
	ci.draw_circle(start, 4.5, Color("fff4bf", alpha * 0.94))


static func draw_psychic_focus(ci: CanvasItem, center: Vector2, radius: float, heavy: bool, progress: float, clock: float) -> void:
	var color := Color("a280ed") if heavy else Color("ffaee6")
	var reach := radius * lerpf(0.78, 0.13, progress)
	for i in 6:
		var angle := TAU * float(i) / 6.0 + clock * (0.9 if heavy else 3.6)
		var ray := Vector2.from_angle(angle)
		var q := center + ray * reach
		if heavy:
			ci.draw_line(q + ray * 13.0, q - ray * 5.0, Color(color, 0.76), 4.0, true)
		else:
			ci.draw_arc(center, reach, angle, angle + 0.42, 8, Color(color, 0.62), 2.2, true)
			ci.draw_circle(q, 3.6, Color("ffe9ff", 0.82))
	ci.draw_circle(center, lerpf(3.0, 11.0, progress), Color(color.lightened(0.36), 0.67))
