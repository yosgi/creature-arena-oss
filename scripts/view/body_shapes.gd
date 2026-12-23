extends RefCounted

# Shapes of body parts and natural weapons: wings, feathers, claws, jaws, fists, tails, horns and shells.
# Static functions that draw on the given canvas item; time and progress are parameters.

const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")


static func draw_rescue_wings(ci: CanvasItem, feet: Vector2, radius: float, spread: float, alpha: float, boundary := true) -> void:
	if boundary:
		ci.draw_circle(feet, radius, Color("db5e88", 0.055 * alpha))
		ci.draw_arc(feet, radius, 0.0, TAU, 48, Color("ffb7c7", 0.65 * alpha), 1.7, true)
	var base := feet + Vector2(0.0, -13.0)
	for sign_side in [-1.0, 1.0]:
		var span := float(sign_side) * radius * spread
		var tip := base + Vector2(span * 0.96, -radius * (0.52 + 0.16 * spread))
		var shoulder := base + Vector2(span * 0.38, -radius * 0.38)
		var joint := base + Vector2(span * 0.52, -radius * 0.11)
		var trailing := base + Vector2(span * 0.71, radius * 0.10)
		var outline := PackedVector2Array([base, shoulder, tip, joint, trailing])
		ci.draw_colored_polygon(outline, Color("d84674", 0.65 * alpha))
		ci.draw_polyline(PackedVector2Array([base, shoulder, tip, joint]), Color("ffc5d0", alpha), 2.3, true)
		ci.draw_polyline(PackedVector2Array([tip, base.lerp(shoulder, 0.43), joint, trailing]), Color("fff2ea", alpha * 0.78), 1.4, true)


static func draw_phoenix_feather_path(ci: CanvasItem, foot: Vector2, tip: Vector2, width: float, tint: Color, alpha: float) -> void:
	var axis := foot.direction_to(tip)
	if axis.is_zero_approx() or width <= 0.1:
		return
	var side := axis.orthogonal()
	var root := foot.lerp(tip, 0.23)
	var belly := foot.lerp(tip, 0.58)
	ci.draw_colored_polygon(PackedVector2Array([foot, root + side * width * 0.61, tip, belly - side * width]),
		Color(tint, alpha * 0.65))
	ci.draw_line(foot, tip, Color(tint.lightened(0.54), alpha), 1.7, true)


static func draw_redwing_blade(ci: CanvasItem, at: Vector2, axis: Vector2, returning: bool, tint: Color) -> void:
	var normal := axis.orthogonal()
	var tip := at + axis * 14.0 - normal * 2.0
	var high := at - axis * 6.0 - normal * 10.0
	var feather := at - axis * 24.0 + normal * 9.0
	var root := at - axis * 4.0 + normal * 7.0
	ci.draw_colored_polygon(PackedVector2Array([tip, high, feather, root]), Color(tint, 0.84))
	ci.draw_polyline(PackedVector2Array([feather, high, tip]), Color(tint.lightened(0.55), 0.98), 3.0 if returning else 1.9, true)
	ci.draw_line(feather, at - normal * 4.0, Color("ffe3e9", 0.54), 1.6, true)


static func draw_cinder_quill(ci: CanvasItem, at: Vector2, axis: Vector2, age: float, tint: Color) -> void:
	var side := axis.orthogonal()
	var tip := at + axis * 12.0
	var rear := at - axis * 24.0 + side * 5.0
	var spine := PackedVector2Array([tip, at - axis * 4.0 - side * 7.0, rear, at - axis * 10.0 + side * 7.0])
	ci.draw_colored_polygon(spine, Color(tint, 0.88))
	ci.draw_line(rear, tip, Color("fff0ac"), 2.2, true)
	for i in 3:
		var phase := fposmod(age * 3.1 + i * 0.28, 1.0)
		var ember := rear - axis * phase * (21.0 + 5.0 * float(i)) + side * sin(float(i) * 2.2 + age * 19.0) * 5.0
		ci.draw_circle(ember, 2.1 - phase, Color(tint.lightened(0.36), 0.58 * (1.0 - phase)))


static func draw_shear_warning(ci: CanvasItem, start: Vector2, axis: Vector2, length: float, width: float, phase: float) -> void:
	var across := axis.orthogonal() * width * 0.5
	var end := start + axis * length
	ci.draw_colored_polygon(PackedVector2Array([start - across, end - across, end + across, start + across]), Color("427f89", 0.18 + phase * 0.16))
	for sign_side in [-1.0, 1.0]:
		var offset := across * float(sign_side)
		ci.draw_line(start + offset, end + offset, Color("a2f0eb", 0.60 + phase * 0.33), 1.8, true)
	ci.draw_line(start, end, Color("b3c5f2", 0.43 + phase * 0.21), 1.2, true)
	var front := start.lerp(end, smoothstep(0.0, 1.0, phase))
	ci.draw_line(start, front, Color("e1fbff", 0.88), 2.1, true)


static func draw_crescent_dive(ci: CanvasItem, feet: Vector2, axis: Vector2, landing: Vector2, radius: float, travel: float) -> void:
	var strength := sin(travel * PI)
	var front := feet - Vector2(0, 17.0 + strength * 24.0)
	var side := axis.orthogonal()
	for flank in [-1.0, 1.0]:
		var wing := side * float(flank) * radius
		var path := PackedVector2Array([front, front - axis * 11.0 + wing * 0.37, front - axis * 27.0 + wing * 0.60,
			front - axis * 54.0 + wing * 0.51, front - axis * 68.0 + wing * 0.24])
		ci.draw_polyline(path, Color("713889", strength * 0.58), 7.0, true)
		ci.draw_polyline(path, Color("ecc1fb", strength * 0.91), 2.3, true)
	ci.draw_arc(landing, radius, 0.0, TAU, 38, Color("efb5fa", 0.54 + 0.30 * travel), 2.2, true)


static func draw_tail_arc(ci: CanvasItem, at: Vector2, axis: Vector2, radius: float, half: float, portion: float, alpha: float, foaming: bool) -> void:
	var first := axis.angle() - half
	var last := first + half * 2.0 * maxf(0.06, portion)
	ci.draw_arc(at, radius, first, last, 30, Color("246ba1", alpha), 15.0 if foaming else 8.0, true)
	ci.draw_arc(at - Vector2(0, 4), radius, first, last, 30, Color("6fdced", alpha), 8.5 if foaming else 4.8, true)
	ci.draw_arc(at - Vector2(0, 8), radius, first, last, 30, Color("dcfbff", alpha), 2.6, true)


static func draw_tail_windup(ci: CanvasItem, at: Vector2, axis: Vector2, reach: float, half: float, progress: float) -> void:
	var turn := smoothstep(0.08, 1.0, progress)
	var swing := axis.rotated(lerpf(-half * 1.18, half, turn))
	var tail := PackedVector2Array([at - axis * 11.0 - Vector2(0, 12),
		at + swing * reach * 0.37 - Vector2(0, 17), at + swing * reach * 0.66 - Vector2(0, 21)])
	ci.draw_polyline(tail, Color("317aaa", 0.80), 11.0, true)
	ci.draw_polyline(tail, Color("a4e5ef", 0.91), 4.2, true)
	if progress > 0.30:
		draw_tail_arc(ci, at, axis, reach * lerpf(0.59, 0.91, turn), half, turn, smoothstep(0.30, 0.84, progress) * 0.74, false)


static func draw_wing_rush(ci: CanvasItem, at: Vector2, axis: Vector2, radius: float, clock: float, alpha: float) -> void:
	var side := axis.orthogonal()
	for sign_side in [-1.0, 1.0]:
		var out: Vector2 = side * float(sign_side)
		var beat := 0.86 + sin(clock * 20.0) * 0.14
		var tail := at - axis * radius * 0.62
		var tip := at - axis * radius * 0.70 + out * radius * 1.53 * beat - Vector2(0, 11)
		var wing := PackedVector2Array([tail, at + axis * radius * 0.20 + out * radius * 0.48, tip,
			tip - axis * radius * 0.43 - out * radius * 0.19, tail - axis * radius * 0.30 + out * radius * 0.43])
		ci.draw_colored_polygon(wing, Color("8eeee0", alpha * 0.56))
		ci.draw_polyline(wing, Color("d5fffc", alpha * 0.93), 3.4, true)
		ci.draw_line(tip - axis * radius * 1.28, tip - axis * radius * 0.24, Color("9ae9ed", alpha * 0.54), 2.1, true)


static func draw_stomp_paw(ci: CanvasItem, at: Vector2, facing: Vector2, radius: float, alpha: float) -> void:
	var across := facing.orthogonal()
	ci.draw_circle(at, radius * 0.72, Color("b3764c", alpha * 0.84), true)
	for i in range(-1, 2):
		var toe := at + facing * radius * 0.62 + across * float(i) * radius * 0.43
		var tip := toe + facing * radius * 0.45
		ci.draw_line(toe, tip, Color("f8e0b0", alpha), radius * 0.25, true)


static func draw_hammer_fist(ci: CanvasItem, at: Vector2, facing: Vector2, radius: float, alpha: float) -> void:
	var points := PackedVector2Array([Vector2(-1.0, 0.0), Vector2(-0.69, -0.77), Vector2(0.69, -0.80),
		Vector2(1.0, -0.05), Vector2(0.69, 0.46), Vector2(-0.69, 0.38)])
	for i in points.size():
		points[i] = at + points[i] * radius
	ci.draw_colored_polygon(points, Color("885238", alpha))
	ci.draw_polyline(points, Color("f3c391", alpha), 3.2, true)
	for i in range(-1, 2):
		var mark := at + Vector2(float(i) * radius * 0.44, -radius * 0.19)
		ci.draw_line(mark, mark + Vector2(facing.x * 3.0, radius * 0.32), Color("ffdda9", alpha * 0.75), 2.2, true)


static func draw_wall_feather(ci: CanvasItem, position: Vector2, axis: Vector2, age: float) -> void:
	var side := axis.orthogonal()
	var edge := PackedVector2Array([position + axis * 9.0, position + side * 12.3,
		position - axis * 13.0, position - side * 12.3])
	ci.draw_colored_polygon(edge, Color("354859", 0.93))
	ci.draw_colored_polygon(PackedVector2Array([edge[0], edge[1], edge[2], position + side * 2.0]), Color("9ab7c9", 0.93))
	ci.draw_polyline(PackedVector2Array([edge[1], edge[0], edge[3]]), Color("e5f2fb"), 2.35, true)
	ci.draw_line(edge[2] - axis * (11.0 + 3.0 * sin(age * 14.0)), edge[0], Color("bee3f2", 0.52), 2.1, true)
	for i in 2:
		var flank := side * (4.0 + float(i) * 4.5)
		ci.draw_line(position - axis * 3.0 + flank, position + axis * 3.0 + flank * 0.45, Color("c8e1ee", 0.83), 1.5, true)


static func draw_pinsir_pincers(ci: CanvasItem, center: Vector2, axis: Vector2, reach: float, close: float, alpha: float) -> void:
	var side := axis.orthogonal()
	for sign_side in [-1.0, 1.0]:
		var lateral := side * float(sign_side)
		var spread := lerpf(31.0, 12.0, close)
		var jaw := center + lateral * spread
		var base := jaw - axis * reach * 0.65 + lateral * 9.0
		var elbow := jaw + lateral * 13.0
		var tip := jaw + axis * reach * 0.64 - lateral * 9.0
		var inner := jaw + lateral * 1.0 + axis * 3.0
		var shell := PackedVector2Array([base, elbow, tip, inner])
		ci.draw_colored_polygon(shell, Color("744a3c", alpha))
		ci.draw_polyline(PackedVector2Array([base, elbow, tip]), Color("edb885", alpha), 4.2, true)
		for i in 3:
			var tooth := inner.lerp(tip, (float(i) + 0.23) * 0.27)
			ci.draw_colored_polygon(PackedVector2Array([tooth - axis * 5.0, tooth + axis * 5.0,
				tooth - lateral * 7.0 - axis * 2.0]), Color("fff0c9", alpha))


static func draw_mawile_jaw(ci: CanvasItem, center: Vector2, axis: Vector2, radius: float, close: float, alpha: float, tilt := 0.0) -> void:
	var across := Vector2.RIGHT.rotated(clampf(axis.x * 0.31, -0.31, 0.31) + tilt)
	var up := -across.orthogonal()
	var gap := lerpf(radius * 0.91, radius * 0.27, close)
	for side in [-1.0, 1.0]:
		var outer := up * float(side)
		var row := center + outer * gap
		var rim := PackedVector2Array()
		for i in 9:
			var x := (float(i) - 4.0) / 4.0
			var tip := row + across * x * radius + outer * (1.0 - x * x) * radius * 0.27
			rim.append(tip)
		ci.draw_polyline(rim, Color("4d3344", alpha), 12.0, true)
		ci.draw_polyline(rim, Color("b68d8b", alpha * 0.88), 4.5, true)
		for i in 7:
			var x := (float(i) - 3.0) / 3.0
			var root := row + across * x * radius * 0.89 + outer * (1.0 - x * x) * radius * 0.23
			var length := radius * (0.38 if i == 0 or i == 6 else 0.28)
			var fang := root - outer * length - across * x * 5.0
			var tooth := PackedVector2Array([root - across * 7.0, root + across * 7.0, fang])
			ci.draw_colored_polygon(tooth, Color("fff4d5", alpha))
			ci.draw_line(tooth[0], fang, Color("b99883", alpha * 0.89), 1.7, true)


static func draw_rage_knuckle(ci: CanvasItem, at: Vector2, axis: Vector2, power: float, clock: float) -> void:
	var radius := 11.0 + 11.0 * power
	var tint := Color("f678ac", 0.48 + 0.27 * sin(clock * 14.0))
	var fingers := PackedVector2Array()
	for i in 5:
		var space := float(i) / 4.0 - 0.5
		var ridge := space * radius
		fingers.append(at + axis.orthogonal() * ridge + axis * (4.5 if i % 2 == 0 else 9.5) * power)
	ci.draw_polyline(fingers, Color("5d2439", 0.90), 6.2, true)
	ci.draw_polyline(fingers, tint, 2.65, true)
	ci.draw_arc(at, radius, axis.angle() - 0.81, axis.angle() + 0.81, 17, tint, 3.2, true)


static func draw_combat_orbit(ci: CanvasItem, at: Vector2, radius: float, age: float, shell: bool) -> void:
	var alpha := minf(1.0, age * 10.0)
	var tint := Color("5cdbe7") if shell else Color("e39df7")
	ci.draw_circle(at, radius, Color(tint, alpha * 0.11))
	var count := 3 if shell else 4
	var spin := age * (16.5 if shell else 9.1)
	for i in count:
		var angle := spin + TAU * float(i) / float(count)
		ci.draw_arc(at - Vector2(0, 9), radius * 0.86, angle, angle + 1.03, 18, Color(tint, alpha * 0.72), 8.0 if shell else 5.0, true)
		var tip := at - Vector2(0, 9) + Vector2.from_angle(angle + 1.03) * radius * 0.86
		GlyphShapes.draw_orbit_item(ci, "drop" if shell else "blade", tip, angle + 2.5, 13.0, Color(tint.lightened(0.47), alpha))


static func draw_spinning_shell(ci: CanvasItem, center: Vector2, size: float, time: float, alpha: float) -> void:
	var rotation := time * 17.0
	var squash := Vector2(1.0, 0.72)
	var radius := 27.0 * size
	var texture := PackedVector2Array()
	for i in 10:
		texture.append(center + Vector2.from_angle(rotation + TAU * float(i) / 10.0) * radius * squash)
	ci.draw_colored_polygon(texture, Color("815430", alpha))
	texture.append(texture[0])
	ci.draw_polyline(texture, Color("f5e4b1", alpha), 5.5 * size, true)
	var inner := PackedVector2Array()
	for i in 6:
		var ray := Vector2.from_angle(rotation + TAU * float(i) / 6.0) * squash
		inner.append(center + ray * radius * 0.40)
		ci.draw_line(center + ray * radius * 0.40, center + ray * radius * 0.88, Color("5a3b2a", alpha), 2.7 * size, true)
	ci.draw_colored_polygon(inner, Color("ac7847", alpha))
	inner.append(inner[0])
	ci.draw_polyline(inner, Color("5a3b2a", alpha), 2.7 * size, true)


static func draw_horn_drill(ci: CanvasItem, origin: Vector2, axis: Vector2, time: float) -> void:
	var normal := axis.orthogonal()
	var tip := origin + axis * 62.0
	ci.draw_colored_polygon(PackedVector2Array([origin + normal * 21.0, tip, origin - normal * 21.0]), Color("b987ff", 0.48))
	ci.draw_line(origin, tip, Color("f4d6ff", 0.90), 5.0, true)
	for blade in 2:
		var coil := PackedVector2Array()
		for i in 19:
			var t := float(i) / 18.0
			var spiral := sin(time * 49.0 + t * TAU * 1.65 + float(blade) * PI)
			coil.append(origin.lerp(tip, t) + normal * spiral * (1.0 - t) * 21.0)
		ci.draw_polyline(coil, Color("f2ceff") if blade == 0 else Color("8659dc"), 3.4, true)
	ci.draw_circle(tip, 4.0, Color("fff5ff"))


static func draw_pinsir_hold(ci: CanvasItem, at: Vector2, axis: Vector2, size: float, progress: float) -> void:
	var close := smoothstep(0.0, 0.22, progress)
	var side := axis.orthogonal()
	var tines := side * size * lerpf(0.66, 0.29, close)
	for sign_value in [-1.0, 1.0]:
		var tooth := at + tines * float(sign_value)
		var hook := tooth + Vector2(0, -size * 0.51) - side * float(sign_value) * size * 0.12
		var points := PackedVector2Array([tooth + Vector2(0, size * 0.35), tooth, hook])
		ci.draw_polyline(points, Color("796445"), 8.7, true)
		ci.draw_polyline(points, Color("efe0b7"), 3.0, true)
