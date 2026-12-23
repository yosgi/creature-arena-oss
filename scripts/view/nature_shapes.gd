extends RefCounted

# Shapes made of water, ice, wind, rock and plants, used by projectiles, lasting ultimates and one-shot scenes.
# Static functions that draw on the given canvas item; time and progress are parameters.

const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")


static func draw_ground_whiteout(ci: CanvasItem, center: Vector2, radius: float, age: float, alpha: float) -> void:
	ci.draw_circle(center, radius, Color("84cfe8", alpha * 0.17))
	ci.draw_arc(center, radius, 0.0, TAU, 54, Color("b9ecfb", alpha), 2.2, true)
	for i in 8:
		var y := radius * (float(i) / 7.0 * 1.72 - 0.86)
		var limit := sqrt(maxf(0.0, radius * radius - y * y)) * 0.94
		var phase := fposmod(age * (1.57 + 0.08 * float(i)) + 0.618 * float(i), 1.0)
		var head := lerpf(-limit, limit, phase)
		var tail := maxf(-limit, head - radius * (0.49 + 0.10 * float(i % 3)))
		var a := center + Vector2(tail, y + 2.0)
		var b := center + Vector2(head, y)
		var crest := a.lerp(b, 0.62) + Vector2(0, -sin(PI * phase) * (6.0 + float(i % 3) * 2.0))
		var sweep := PackedVector2Array([a, a.lerp(crest, 0.44), crest, b])
		var opacity := sin(PI * phase) * alpha
		ci.draw_polyline(sweep, Color("8fd8ed", 0.47 * opacity), 10.0 + float(i % 3) * 3.0, true)
		ci.draw_polyline(PackedVector2Array([a.lerp(crest, 0.57), crest, b]), Color("e7f8fb", 0.82 * opacity), 3.2, true)


static func whiteout_site(radius: float, beat: int, i: int) -> Vector2:
	return Vector2.from_angle(float(i) * TAU / 6.0 - PI * 0.5 + float(beat) * 0.37) * radius * (0.42 + 0.17 * float(i % 3))


static func draw_whiteout_shower(ci: CanvasItem, center: Vector2, radius: float, beat: int, phase: float) -> void:
	ci.draw_circle(center, radius, Color("709fdf", 0.12 + phase * 0.11))
	ci.draw_arc(center, radius, 0.0, TAU, 48, Color("b8ddff", 0.64 + 0.31 * phase), 2.1, true)
	for i in 6:
		var ground := center + whiteout_site(radius, beat, i)
		var fall := smoothstep(0.13 + 0.065 * float(i % 3), 1.0, phase)
		var tip := ground + Vector2(-15.0, -radius * 0.86) * (1.0 - fall)
		var top := tip + Vector2(-4.0, -18.0 - 4.0 * float(i % 3))
		var opacity := smoothstep(0.04, 0.37, phase)
		ci.draw_arc(ground, 7.0, 0.0, TAU, 15, Color("c6ebff", 0.27 + opacity * 0.43), 1.3, true)
		ci.draw_line(top - Vector2(2, 16), top, Color("b5d9ff", opacity * 0.36), 2.0, true)
		ci.draw_colored_polygon(PackedVector2Array([tip, top + Vector2(-7, 10), top, top + Vector2(7, 7)]), Color("89caf8", opacity))
		ci.draw_line(top, tip, Color("f0fdff", opacity * 0.82), 1.4, true)


static func draw_deep_tide(ci: CanvasItem, at: Vector2, axis: Vector2, radius: float, age: float) -> void:
	var side := axis.orthogonal()
	var lift := lerpf(0.62, 1.0, smoothstep(0.01, 0.17, age))
	var crest := PackedVector2Array()
	var base := PackedVector2Array()
	for i in 13:
		var flank := float(i) / 6.0 - 1.0
		var bow := 1.0 - flank * flank
		var water := at + side * (flank * radius * 1.19) + axis * (bow * 13.0 - 4.0)
		crest.append(water + Vector2.UP * (3.0 + bow * 18.0 * lift))
		base.append(water - axis * (5.0 + bow * 6.0))
	ci.draw_polyline(base, Color("218faa", 0.49), 9.0, true)
	ci.draw_polyline(crest, Color("176090", 0.82), 13.0, true)
	ci.draw_polyline(crest, Color("7cd6eb"), 4.0, true)
	ci.draw_polyline(crest, Color("ecffff", 0.86), 1.6, true)
	for i in 4:
		var position := at - axis * (10.0 + float(i) * 4.0) + side * sin(i * 2.3 + age * 20.0) * radius * 0.66
		ci.draw_line(position - axis * 4.0, position, Color("4eb6cc", 0.51 - float(i) * 0.09), 2.0, true)


static func rock_shard(ci: CanvasItem, foot: Vector2, height: float, width: float, lean: float, alpha: float) -> void:
	if height < 1.0:
		return
	var tip := foot + Vector2(lean * height, -height)
	var corner := foot + Vector2(width * 0.65, -height * 0.37)
	ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(-width, 0), tip, corner, foot + Vector2(width * 0.84, 2)]), Color("795a49", alpha))
	ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(-width, 0), tip, foot + Vector2(width * 0.08, -height * 0.18)]), Color("ceb18b", alpha))
	ci.draw_line(tip, foot + Vector2(width * 0.08, -height * 0.18), Color("f6dcb0", alpha), 2.0, true)


static func ground_faults(ci: CanvasItem, center: Vector2, radius: float, rise: float, alpha: float) -> void:
	for i in 7:
		var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 0.4)
		var side := ray.orthogonal()
		var root := center + ray * radius * 0.11 - Vector2.DOWN * rise
		var corner := center + ray * radius * 0.45 + side * (7.0 if i % 2 == 0 else -6.0) - Vector2.DOWN * rise * 0.52
		var edge := center + ray * radius * (0.72 + float(i % 3) * 0.11)
		var fault := PackedVector2Array([root, root.lerp(corner, 0.43) - side * 5.0, corner, edge])
		ci.draw_polyline(fault, Color("482c28", alpha), 4.0, true)
		ci.draw_line(corner, edge, Color("f1bd86", alpha * 0.63), 1.4, true)


static func draw_delayed_impact(ci: CanvasItem, style: String, at: Vector2, radius: float, progress: float) -> void:
	match style:
		"earth_heave":
			var rise := 23.0 * smoothstep(0.03, 0.78, progress)
			var land := PackedVector2Array([at + Vector2(-radius * 0.84, 8.0), at + Vector2(-radius * 0.45, -rise - 9.0),
				at + Vector2(radius * 0.50, -rise - 6.0), at + Vector2(radius * 0.78, 11.0), at + Vector2(radius * 0.39, radius * 0.47), at + Vector2(-radius * 0.53, radius * 0.40)])
			ci.draw_colored_polygon(land, Color("a37759", 0.55))
			ci.draw_polyline(PackedVector2Array([land[0], land[1], land[2], land[3]]), Color("cfa27a", 0.85), 3.0, true)
			ground_faults(ci, at, radius, rise, smoothstep(0.0, 0.83, progress) * 0.92)
		"sacred_feather":
			ci.draw_arc(at, radius, 0, TAU, 40, Color("eaa654", 0.31 + progress * 0.3), 2.4, true)
			var drift := sin(progress * PI) * 25.0
			var top := at + Vector2(drift, -lerpf(153.0, 0.0, pow(progress, 1.32)))
			var feather := PackedVector2Array([top + Vector2(-8, 18), top + Vector2(-9, -5), top + Vector2(4, -20),
				top + Vector2(15, -24), top + Vector2(16, -7), top + Vector2(6, 9)])
			ci.draw_colored_polygon(feather, Color("ffba57"))
			ci.draw_line(top + Vector2(-12, 22), top + Vector2(13, -20), Color("fff6ce"), 2.7, true)
			for i in 3:
				ci.draw_line(top + Vector2(5 - i * 4, -12 + i * 8), top + Vector2(-6 - i, -9 + i * 6), Color("fff0b8", 0.82), 1.6, true)
		"psychic_lift":
			var squeeze := smoothstep(0.15, 1.0, progress)
			ci.draw_arc(at, radius, 0, TAU, 40, Color("c678f3", 0.36), 2.2, true)
			for i in 4:
				var ray := Vector2.from_angle(TAU * float(i) / 4.0 + progress * 0.9)
				var level := at - Vector2(0, 22) + ray * radius * (1.0 - 0.63 * squeeze)
				var bend := level + ray.orthogonal() * 10.0
				ci.draw_polyline(PackedVector2Array([bend - ray * 17.0, level, bend + ray * 17.0]), Color("e2adfa", 0.86), 3.0, true)
		"sunlight":
			var shaft := 21.0 + 14.0 * progress
			var lit := at - Vector2(0, 17)
			ci.draw_colored_polygon(PackedVector2Array([lit - Vector2(shaft, 0), lit - Vector2(shaft * 0.43, 158),
				lit - Vector2(-shaft * 0.43, 158), lit + Vector2(shaft, 0)]), Color("fff1a5", 0.18 + 0.10 * progress))
			for i in 7:
				var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 1.1)
				var mote := at + ray * radius * (0.68 - progress * 0.57) - Vector2(0, 12.0 + (1.0 - progress) * float(24 + i % 3 * 10))
				ci.draw_circle(mote, 2.4 + progress, Color("fff3ad", 0.82), true)


static func draw_expanding_crest(ci: CanvasItem, at: Vector2, front: float, depth: float, age: float, sludge: bool) -> void:
	if front <= 1.0:
		return
	var thickness := minf(depth, front)
	var arc := front - thickness * 0.5
	var edge := Color("d387fb", 0.93) if sludge else Color("ffd18c", 0.89)
	var body := Color("6b2877", 0.82) if sludge else Color("f07b35", 0.54)
	ci.draw_arc(at, arc, 0, TAU, 52, body, thickness, true)
	ci.draw_arc(at, front, 0, TAU, 52, edge, 3.1 if sludge else 3.8, true)
	for i in 18:
		var angle := TAU * float(i) / 18.0
		var ray := Vector2.from_angle(angle)
		var ridge := at + ray * (front - thickness * (0.2 + float(i % 4) * 0.12))
		var swell := 0.50 + 0.50 * sin(age * 18.0 + float(i) * 1.9)
		if sludge:
			var bulb := ridge - Vector2(0, 3.0 + swell * 10.0)
			ci.draw_circle(bulb, 3.5 + swell * 5.0, Color("9e53bc", 0.86), true)
			ci.draw_circle(bulb - Vector2(1, 1), 1.8 + swell * 1.7, Color("e4a1f3", 0.78), true)
		else:
			ci.draw_line(ridge, ridge + ray * (8.0 + swell * 11.0) - Vector2(0, swell * 7.0), Color(edge, 0.38 + swell * 0.45), 2.0, true)


static func draw_tidal_crest(ci: CanvasItem, at: Vector2, front: float, depth: float, age: float, covers: Array = []) -> void:
	if front < 2.0:
		return
	var thickness := minf(front, depth)
	var slices := 72
	var step := TAU / float(slices)
	var start := 0
	for i in range(slices + 1):
		var visible := i < slices and not _crest_shadowed(at, Vector2.from_angle((float(i) + 0.5) * step), front, covers)
		if visible:
			continue
		if i > start:
			var first := float(start) * step
			var last := float(i) * step
			var points := maxi(2, i - start + 1)
			ci.draw_arc(at, front - thickness * 0.56, first, last, points, Color("22698e", 0.84), thickness, true)
			ci.draw_arc(at - Vector2(0, 7), front - thickness * 0.15, first, last, points, Color("52bad7", 0.89), thickness * 0.49, true)
			ci.draw_arc(at - Vector2(0, 11), front, first, last, points, Color("c8faff", 0.94), 3.8, true)
		start = i + 1
	for i in 20:
		var ray := Vector2.from_angle(TAU * float(i) / 20.0)
		if _crest_shadowed(at, ray, front, covers):
			continue
		var root := at + ray * (front - thickness * 0.42)
		var lift := 6.0 + 8.0 * (0.5 + 0.5 * sin(age * 22.0 + i * 2.2))
		var n := ray.orthogonal() * (3.0 + float(i % 3))
		ci.draw_colored_polygon(PackedVector2Array([root - n, root + ray * 3.0 - Vector2(0, lift), root + n]), Color("e3ffff", 0.81))


static func _crest_shadowed(center: Vector2, axis: Vector2, front: float, covers: Array) -> bool:
	for cover: Dictionary in covers:
		var offset: Vector2 = Vector2(cover["center"]) - center
		var along := offset.dot(axis)
		if along > 0.0 and along < front and absf(offset.cross(axis)) < float(cover["radius"]) * 0.8:
			return true
	return false


static func draw_boulder_roll(ci: CanvasItem, front: Vector2, direction: Vector2, width: float, age: float) -> void:
	var body := front + Vector2(0, -width * 0.36)
	var rim := PackedVector2Array()
	for i in 10:
		var turn := float(i) * TAU / 10.0 + age * 18.0
		var radius := width * (0.43 if i % 3 else 0.48)
		rim.append(body + Vector2.from_angle(turn) * radius)
	ci.draw_colored_polygon(rim, Color("846859", 0.97))
	var seam := direction.orthogonal().rotated(age * 18.0)
	var facet := PackedVector2Array([body + seam * width * 0.41, body - seam.orthogonal() * width * 0.45,
		body - seam * width * 0.42, body + seam.orthogonal() * width * 0.25])
	ci.draw_colored_polygon(facet, Color("b89165", 0.96))
	facet.append(facet[0])
	ci.draw_polyline(facet, Color("594538"), 3.7, true)
	rim.append(rim[0])
	ci.draw_polyline(rim, Color("eecea0", 0.93), 3.0, true)
	for i in 5:
		var ray := Vector2.from_angle(float(i) * TAU / 5.0 + age * 18.0)
		ci.draw_line(body + ray * width * 0.13, body + ray * width * 0.43, Color("4f4039", 0.90), 2.6, true)
		var slip := fposmod(age * 3.7 + i * 0.33, 1.0)
		var dust := front - direction * slip * width * 1.42 + direction.orthogonal() * sin(i * 2.4) * width * 0.32
		ci.draw_circle(dust, 2.0 + slip * 4.5, Color("e7c097", 0.77 * (1.0 - slip)), true)


static func draw_wind_wall(ci: CanvasItem, at: Vector2, axis: Vector2, radius: float, age: float, tint: Color,
		contact := 0.0, dent := 0.0) -> void:
	var side := axis.orthogonal()
	for row in 2:
		var stroke := PackedVector2Array()
		var rotate := 1.0 if row == 0 else -1.0
		for i in 17:
			var flank := float(i) / 8.0 - 1.0
			var bow := 1.0 - flank * flank
			var fold := sin(age * 17.0 * rotate + flank * TAU)
			var impact := 1.0 - smoothstep(0.0, 0.58, absf(flank - contact))
			var push := bow * 15.0 + fold * bow * 5.0 - impact * dent * (13.0 if row == 0 else 8.0)
			var height := lerpf(14.0, 32.0, float(row)) + fold * 4.0 + bow * 5.0
			stroke.append(at + side * flank * radius + axis * push - Vector2.DOWN * height)
		ci.draw_polyline(stroke, Color(tint, 0.43 + float(row) * 0.13), 16.0 - row * 2.0, true)
		ci.draw_polyline(stroke, Color(tint.lightened(0.59), 0.84 - float(row) * 0.11), 3.1, true)
	for i in 5:
		var phase := fposmod(age * (1.34 + float(i % 2) * 0.30) + float(i) * 0.29, 1.0)
		var lateral := float(i) * 0.44 - 0.88 + 0.23 * sin(phase * TAU)
		var debris := at + side * radius * lateral - axis * (radius * 0.25 + 18.0 * phase) - Vector2(0, sin(PI * phase) * 9.0)
		ci.draw_line(debris - axis * 5.0, debris, Color("e5e1ca", 0.74 * (1.0 - phase)), 2.6, true)


static func draw_binding_vines(ci: CanvasItem, at: Vector2, radius: float, progress: float) -> void:
	var size := radius * lerpf(1.57, 0.79, progress)
	for i in 3:
		var flare := Vector2.from_angle(TAU * float(i) / 3.0 + 0.53)
		var curls := PackedVector2Array()
		for j in 15:
			var step := float(j) / 14.0
			var theta := flare.angle() + step * 3.4
			var r := size * lerpf(1.60, 0.73, step)
			curls.append(at + Vector2(cos(theta), sin(theta) * 0.45) * r - Vector2(0, step * 12.0))
		ci.draw_polyline(curls, Color("274b2b", 0.92), 7.2, true)
		ci.draw_polyline(curls, Color("9bd55e", 0.94), 4.0, true)
		GlyphShapes.draw_orbit_item(ci, "leaf", curls[9], flare.angle(), 9.0, Color("bae278"))


static func draw_tracking_stream(ci: CanvasItem, start: Vector2, end: Vector2, width: float, clock: float, color: Color, style: String) -> void:
	if start.distance_squared_to(end) < 4.0:
		return
	if style == "water_cannon":
		draw_pressure_stream(ci, start, end, width * 1.13, clock, 1.0)
		return
	var axis := start.direction_to(end)
	var side := axis.orthogonal()
	if style == "wind":
		ci.draw_line(start, end, Color("97d8e7", 0.14), width * 0.72, true)
		for ribbon in 3:
			var points := PackedVector2Array()
			for i in 21:
				var along := float(i) / 20.0
				var twist := sin(along * TAU * 1.35 - clock * 16.0 + ribbon * TAU / 3.0)
				var breadth := width * (0.13 + 0.27 * smoothstep(0.0, 0.26, along))
				points.append(start.lerp(end, along) + side * twist * breadth)
			ci.draw_polyline(points, Color("5caac4", 0.35), width * 0.13, true)
			ci.draw_polyline(points, Color("ddf6ff", 0.86 if ribbon == 0 else 0.57), width * 0.042, true)
		for i in 8:
			var along := fposmod(clock * 2.8 + float(i) / 8.0, 1.0)
			var at := start.lerp(end, along) + side * sin(i * 2.4 + clock * 11.0) * width * 0.32
			ci.draw_line(at - axis * minf(24.0, start.distance_to(at) * 0.75), at, Color("effbff", 0.73), 2.0, true)
		return
	if style == "sapphire":
		var across := side * width * 0.48
		ci.draw_colored_polygon(PackedVector2Array([start - across * 0.51, end - across, end + across, start + across * 0.51]),
			Color("259bcc", 0.61))
		ci.draw_line(start, end, Color("9eefff", 0.91), width * 0.36, true)
		ci.draw_line(start, end, Color("f2feff", 0.88), width * 0.12, true)
		return
	if style == "ice":
		ci.draw_line(start, end, Color("64c7f8", 0.36), width * 0.82, true)
		ci.draw_line(start, end, Color("d9f7ff", 0.96), width * 0.31, true)
		ci.draw_line(start, end, Color.WHITE, width * 0.13, true)
		for i in 8:
			var t := fposmod(clock * 3.9 + float(i) / 8.0, 1.0)
			var at := start.lerp(end, t) + side * width * 0.31 * sin(float(i) * 2.4)
			var shard := axis * (5.0 + float(i % 3) * 4.0)
			ci.draw_colored_polygon(PackedVector2Array([at - shard, at + side * 3.0, at + shard, at - side * 2.1]), Color("b7edff", 0.87))
		return
	var tint := color if style != "energy" else color.lerp(Color("df95d6"), 0.6)
	var core := width * (0.12 if style == "electric" else 0.25)
	ci.draw_line(start, end, Color(tint, 0.32), width * 0.68, true)
	ci.draw_line(start, end, Color(tint.lightened(0.55), 0.77), core, true)
	ci.draw_line(start, end, Color("fff9e1", 0.83), core * 0.37, true)
	for i in 7:
		var along := fposmod(clock * 3.0 + float(i) / 7.0, 1.0)
		var point := start.lerp(end, along)
		var across := side * sin(float(i) * 2.4 + clock * 16.0) * width * 0.28
		var trail := minf(27.0, start.distance_to(point))
		if style == "electric":
			ci.draw_polyline(PackedVector2Array([point - axis * trail, point + across, point + axis * 10.0]),
				Color(tint.lightened(0.62), 0.72), 2.0, true)
		else:
			ci.draw_line(point + across - axis * trail, point + across, Color(tint.lightened(0.75), 0.68), 2.0, true)


static func draw_wind_intake(ci: CanvasItem, muzzle: Vector2, axis: Vector2, progress: float, clock: float) -> void:
	var across := axis.orthogonal()
	for wing in [-1.0, 1.0]:
		var path := PackedVector2Array()
		for i in 15:
			var step := float(i) / 14.0
			var curl := sin(step * PI * 0.91) * (29.0 + 18.0 * progress) * float(wing)
			var sway := sin(clock * 12.0 + step * 7.0) * 4.0 * step
			path.append(muzzle - axis * (step * 52.0) + across * (curl + sway))
		ci.draw_polyline(path, Color("cbf3ff", 0.76 * smoothstep(0.08, 0.64, progress)), 2.9, true)


static func draw_radial_fissures(ci: CanvasItem, start: Vector2, radius: float, angle: float, alpha: float) -> void:
	if radius < 0.2:
		return
	for i in 7:
		var axis := Vector2.from_angle(angle + float(i) * TAU / 7.0)
		var side := axis.orthogonal()
		var reach := radius * (0.66 + 0.10 * float(i % 3))
		var path := PackedVector2Array([start, start + axis * reach * 0.33 + side * 4.0,
			start + axis * reach * 0.61 - side * 2.5, start + axis * reach])
		ci.draw_polyline(path, Color("5b3a2a", alpha * 0.88), 4.7, true)
		ci.draw_polyline(path, Color("dca775", alpha * 0.76), 1.65, true)


static func draw_lob_rock(ci: CanvasItem, center: Vector2, radius: float, alpha: float) -> void:
	var rim := PackedVector2Array()
	for i in 7:
		var axis := Vector2.from_angle(float(i) * TAU / 7.0 + 0.20)
		rim.append(center + axis * radius * (0.69 + float(i % 3) * 0.12))
	ci.draw_colored_polygon(rim, Color("765a46", alpha))
	ci.draw_colored_polygon(PackedVector2Array([rim[4], rim[5], rim[6], rim[0], center]), Color("c79e78", alpha))
	ci.draw_line(rim[5], rim[6], Color("ecd3ae", alpha), 2.0, true)


static func draw_lob_stone(ci: CanvasItem, origin: Vector2, landing: Vector2, radius: float, progress: float, index: int) -> void:
	var shrink := lerpf(radius * 1.10, radius * 0.83, progress)
	ci.draw_circle(landing, radius, Color("d3a574", 0.12 + 0.13 * progress))
	ci.draw_arc(landing, radius, 0.0, TAU, 25, Color("ffdeb0", 0.50 + 0.27 * progress), 1.65, true)
	ci.draw_set_transform(landing, 0.0, Vector2(1.0, 0.47))
	ci.draw_circle(Vector2.ZERO, shrink * 0.64, Color("504331", 0.24 + 0.17 * progress))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	var arc := (76.0 + float(index) * 12.0)
	var flight := origin.lerp(landing, progress) - Vector2(0.0, sin(progress * PI) * arc)
	var previous := maxf(0.0, progress - 0.14)
	var trail := origin.lerp(landing, previous) - Vector2(0.0, sin(previous * PI) * arc)
	ci.draw_line(trail, flight, Color("ecbe84", 0.55), 2.7, true)
	draw_lob_rock(ci, flight, radius * (0.64 if index == 0 else 0.53), 0.98)


static func draw_aqua_ring(ci: CanvasItem, body: Vector2, radius: float, clock: float, pulse: float, alpha: float) -> void:
	for half in 2:
		var water := PackedVector2Array()
		for i in 20:
			var angle := float(i) * PI / 19.0 + float(half) * PI
			var sway := 2.0 * sin(angle * 3.0 - clock * 7.0)
			water.append(body + Vector2(cos(angle) * (radius + sway), sin(angle) * radius * 0.34 + sway * 0.46))
		ci.draw_polyline(water, Color("258ba6", alpha * (0.42 + 0.20 * pulse)), 6.0 + 2.0 * pulse, true)
		ci.draw_polyline(water, Color("b1f9f2", alpha * (0.50 + 0.49 * pulse)), 2.25, true)
	for i in 3:
		var angle := clock * 4.0 + float(i) * TAU / 3.0
		var tip := body + Vector2(cos(angle) * radius, sin(angle) * radius * 0.34)
		ci.draw_circle(tip, 2.5 + pulse * 1.80, Color("d2fff9", alpha * 0.87), true)


static func draw_cloud_funnel(ci: CanvasItem, foot: Vector2, radius: float, age: float, glow: float) -> void:
	ci.draw_circle(foot, radius, Color("b5dfdd", 0.14 + glow * 0.09))
	ci.draw_arc(foot, radius, age * 3.6, age * 3.6 + TAU - 0.36, 25, Color("d4f7ea", 0.35 + glow * 0.40), 1.8, true)
	var height := radius * (1.5 + glow * 0.35)
	for band in 5:
		var ribbon := PackedVector2Array()
		var fraction := float(band) * 0.21
		var wide := radius * lerpf(0.22, 1.04, fraction)
		var center := foot + Vector2(sin(age * 7.0 + fraction * 4.0) * fraction * 12.0, -height * fraction)
		var phase := age * 11.0 - fraction * 4.5
		for i in 17:
			var a := phase + float(i) * 0.31
			ribbon.append(center + Vector2(cos(a) * wide, sin(a) * 6.5 - float(i) * 0.30))
		ci.draw_polyline(ribbon, Color("689fa9", 0.64), 6.5 - fraction * 1.7, true)
		ci.draw_polyline(ribbon, Color("defff2", 0.63 + glow * 0.30), 2.7, true)


static func draw_precipice_blade(ci: CanvasItem, ground: Vector2, radius: float, progress: float, alpha := 1.0) -> void:
	if progress < 1.0:
		ci.draw_circle(ground, radius, Color("ca6137", 0.14))
		ci.draw_arc(ground, radius, 0.0, TAU, 42, Color("ffbd6d", 0.48 + progress * 0.39), 2.4, true)
	var fall := smoothstep(0.14, 0.99, progress)
	var tip := ground + Vector2(18.0, -196.0) * (1.0 - fall)
	var shadow := ground + Vector2(10.0 * (1.0 - fall), 0.0)
	ci.draw_set_transform(shadow, 0.0, Vector2(0.92, 0.43))
	ci.draw_circle(Vector2.ZERO, radius * lerpf(0.28, 0.69, fall), Color("40293a", (0.21 + fall * 0.36) * alpha))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	var axis := Vector2(0.18, 1.0).normalized()
	var across := axis.orthogonal()
	var base := tip - axis * radius * 1.52
	var wide := radius * 0.34
	var edge := PackedVector2Array([tip, base.lerp(tip, 0.25) + across * wide,
		base + across * wide * 0.78, base - across * wide * 0.78, base.lerp(tip, 0.25) - across * wide])
	ci.draw_colored_polygon(edge, Color("725044", alpha))
	ci.draw_colored_polygon(PackedVector2Array([tip, edge[4], edge[3], base + across * 4.0]), Color("bd633e", alpha))
	ci.draw_line(tip, edge[1], Color("ffb866", alpha), 4.0, true)
	ci.draw_line(tip, edge[4], Color("ffe3a6", alpha), 3.0, true)
	ci.draw_line(base - across * wide * 1.4, base + across * wide * 1.4, Color("dba26e", alpha), 6.0, true)
	ci.draw_line(base, base - axis * radius * 0.35, Color("8f5746", alpha), 8.0, true)


static func draw_wind_coil(ci: CanvasItem, ground: Vector2, axis: Vector2, radius: float, age: float, duration: float) -> void:
	var fade := smoothstep(0.0, 0.22, age) * (1.0 - smoothstep(duration - 0.25, duration, age))
	var phase := age * 11.0
	for band in 3:
		var ribbon := PackedVector2Array()
		var shift := float(band) / 2.0
		for i in 23:
			var along := float(i) / 22.0
			var angle := phase + float(band) * TAU / 3.0 + along * 2.50
			var flow := Vector2.from_angle(angle) * radius * (0.63 + 0.35 * along)
			var rise := 6.0 + sin(along * PI) * (18.0 + shift * 11.0)
			ribbon.append(ground + flow + axis * (12.0 * shift - 16.0 * along) - Vector2(0, rise))
		ci.draw_polyline(ribbon, Color("7eb9ad", 0.56 * fade), 10.0 - shift * 2.9, true)
		ci.draw_polyline(ribbon, Color("e8fff6", 0.90 * fade), 2.6, true)
		for i in [5, 11, 18]:
			var tip := ribbon[i]
			var tangent := ribbon[i - 1].direction_to(tip)
			ci.draw_line(tip - tangent * 7.0, tip + tangent * 8.0, Color("e6f4c6", 0.65 * fade), 2.6, true)


static func draw_whirlpool(ci: CanvasItem, center: Vector2, radius: float, age: float, alpha: float) -> void:
	ci.draw_circle(center, radius, Color("299ed7", alpha * 0.16))
	for i in 4:
		var spin := age * 6.8 + float(i) * TAU / 4.0
		var trail := PackedVector2Array()
		for j in 18:
			var phase := float(j) / 17.0
			var dir := Vector2.from_angle(spin - phase * TAU * 0.43)
			trail.append(center + dir * radius * lerpf(0.35, 0.96, phase))
		ci.draw_polyline(trail, Color("44b8f1", alpha * 0.75), 5.0, true)
		ci.draw_polyline(trail, Color("c8f6ff", alpha * 0.81), 1.9, true)


static func draw_water_wall(ci: CanvasItem, at: Vector2, heading: Vector2, half_width: float, clock: float, alpha: float, lift: float = 1.0) -> void:
	var span := heading.orthogonal()
	if absf(span.x) < 0.36:
		span.x = 0.36 if span.x >= 0.0 else -0.36
	var base := PackedVector2Array()
	var ridge := PackedVector2Array()
	for i in 11:
		var t := float(i) / 5.0 - 1.0
		var ground := at + span * t * half_width + heading * (1.0 - t * t) * 13.0
		base.append(ground)
		var height := (12.0 + 34.0 * sqrt(maxf(0, 1.0 - t * t))) * (0.89 + 0.11 * sin(clock * 15.0 + float(i) * 1.6)) * maxf(0.04, lift)
		ridge.append(ground + Vector2(0, -height) - heading * (5.0 + 3.0 * lift))
	var water := Color("2488bd", alpha * 0.85)
	for i in 10:
		ci.draw_colored_polygon(PackedVector2Array([base[i], base[i + 1], ridge[i]]), water)
		ci.draw_colored_polygon(PackedVector2Array([ridge[i], base[i + 1], ridge[i + 1]]), water)
	ci.draw_polyline(base, Color("64dae8", alpha * 0.77), 5.0, true)
	ci.draw_polyline(ridge, Color("9ef4ff", alpha), 8.0, true)
	for i in range(1, 10, 2):
		var q := ridge[i] + Vector2(0, -5.0 - 3.0 * sin(clock * 19.0 + float(i)))
		ci.draw_circle(q, 2.0 + float(i % 3), Color("efffff", alpha * 0.9))


static func draw_scatter_stone(ci: CanvasItem, ground: Vector2, axis: Vector2, core: bool, age: float, tint: Color) -> void:
	var radius := 13.5 if core else 8.4
	var at := ground + Vector2(0, -radius * 0.73)
	var rim := PackedVector2Array()
	for i in 7:
		var angle := TAU * float(i) / 7.0 + age * (9.0 if core else 13.0)
		rim.append(at + Vector2.from_angle(angle) * radius * (0.91 if i % 2 else 1.04))
	ci.draw_colored_polygon(rim, Color("9a765c"))
	var edge := PackedVector2Array([rim[1], rim[3], rim[4]])
	ci.draw_polyline(edge, tint, 2.5 if core else 1.6, true)
	ci.draw_line(ground - axis * (radius * 2.3), ground, Color("dbaf76", 0.51), 3.4, true)


static func draw_pressure_stream(ci: CanvasItem, start: Vector2, end: Vector2, width: float, clock: float, alpha: float) -> void:
	var direction := start.direction_to(end)
	var normal := direction.orthogonal()
	ci.draw_line(start, end, Color("1671ad", 0.49 * alpha), width * 0.52, true)
	ci.draw_line(start, end, Color("54c9ff", 0.75 * alpha), width * 0.36, true)
	ci.draw_line(start, end, Color("d7f9ff", 0.85 * alpha), width * 0.13, true)
	for i in 7:
		var along := fposmod(clock * 3.9 + float(i) / 7.0, 1.0)
		var at := start.lerp(end, along) + normal * sin(float(i) * 5.1) * width * 0.19
		ci.draw_line(at - direction * minf(20.0, start.distance_to(at) * 0.5), at,
			Color("e2faff", alpha * sin(PI * along)), 2.0, true)
