extends Node2D

# Short-lived floor marks share a small history beneath fighters and telegraphs.
const MAX_MARKS := 32
const LIFE := 2.4
const STEP := 38.0
const DISC_SIDES := 64  # as draw_circle has them
const TERRAIN_COLORS := {
	"neutral": Color("b79d78"), "grass": Color("79a86b"),
	"sand": Color("d6b377"), "water": Color("7bc4ce"),
	"ice": Color("d7f0e8"), "lava": Color("a9654d"),
	"electric": Color("b2a25c"),
}
const ELEMENT_COLORS := {
	"fire": Color("dd7548"), "electric": Color("f3d466"),
	"grass": Color("8cce73"), "water": Color("80cbe9"),
	"ice": Color("d8eff5"), "poison": Color("b684d9"),
	"ground": Color("c7a773"), "rock": Color("b9ae92"),
}

var marks: Array[Dictionary] = []
var tracks: Dictionary = {}
var terrain := "neutral"
var density := 1.0
static var _disc: ArrayMesh


func clear() -> void:
	marks.clear()
	tracks.clear()
	queue_redraw()


func track(views: Dictionary, field: String, delta: float, low_effects: bool) -> void:
	terrain = field
	density = 0.5 if low_effects else 1.0
	var present := {}
	for uid in views:
		var v = views[uid]
		if not v.is_drawable() or v.faint_time >= 0.0:
			continue
		present[uid] = true
		var now: Vector2 = v.position
		var old: Dictionary = tracks.get(uid, {})
		if old.is_empty():
			tracks[uid] = {"pos": now, "travel": 0.0, "age": 0.0, "trail_age": 0.0}
			continue
		var previous: Vector2 = old["pos"]
		var distance: float = now.distance_to(previous)
		old["pos"] = now
		old["age"] = float(old["age"]) + delta
		old["trail_age"] = float(old["trail_age"]) + delta
		# Teleports and snapshot corrections must not paint a line across the arena.
		if distance < 2.0 or distance > 32.0:
			continue
		if not low_effects and delta > 0.0 and distance / delta > 105.0 and float(old["trail_age"]) >= 0.16:
			old["trail_age"] = 0.0
			_add_sprint(now, (now - previous).normalized(), float(v.scale_shown))
		old["travel"] = float(old["travel"]) + distance
		if float(old["travel"]) >= (STEP * (1.5 if low_effects else 1.0)) and float(old["age"]) >= 0.28:
			old["travel"] = 0.0
			old["age"] = 0.0
			_add(now, maxf(0.7, float(v.scale_shown)), false, "")
	for uid in tracks.keys():
		if not present.has(uid):
			tracks.erase(uid)


func impact(pos: Vector2, scale: float = 1.0, element: String = "") -> void:
	_add(pos, scale, true, element)


func landing(pos: Vector2, radius: float) -> void:
	_push_mark({"pos": pos, "radius": radius, "kind": "landing", "life": 1.8})


func fissure(pos: Vector2, direction: Vector2, radius: float) -> void:
	_push_mark({"pos": pos, "direction": direction.normalized(), "radius": radius, "kind": "fissure", "life": 2.0})


func wake(from: Vector2, to: Vector2, half_width: float) -> void:
	if from.distance_squared_to(to) >= 16.0:
		_push_mark({"pos": from, "to": to, "radius": half_width, "kind": "wash", "life": 1.55})


func _add(pos: Vector2, scale: float, heavy: bool, element: String) -> void:
	_push_mark({"pos": pos, "scale": minf(scale, 2.2), "heavy": heavy, "element": element})


func _add_sprint(pos: Vector2, direction: Vector2, scale: float) -> void:
	_push_mark({"pos": pos, "scale": minf(scale, 2.2), "heavy": false,
		"element": "", "life": 0.24, "sprint": true, "direction": direction})


func _push_mark(mark: Dictionary) -> void:
	while marks.size() >= int(MAX_MARKS * density):
		marks.pop_front()
	var pos: Vector2 = mark["pos"]
	mark["age"] = 0.0
	mark["seed"] = marks.size() * 13 + int(pos.x + pos.y)
	marks.append(mark)
	queue_redraw()


func _process(delta: float) -> void:
	if marks.is_empty():
		return
	for i in range(marks.size() - 1, -1, -1):
		marks[i]["age"] = float(marks[i]["age"]) + delta
		if float(marks[i]["age"]) >= float(marks[i].get("life", LIFE)):
			marks.remove_at(i)
	queue_redraw()


# draw_circle makes new buffers for every circle in every picture, and this dust alone was almost half of all shapes of a
# battle. One disc with the same corners stays in memory and is only moved and scaled.
static func disc() -> ArrayMesh:
	if _disc == null:
		var corners := PackedVector2Array([Vector2.ZERO])
		var order := PackedInt32Array()
		for i in DISC_SIDES:
			corners.append(Vector2.from_angle(float(i) * TAU / float(DISC_SIDES)))
			order.append_array([0, i + 1, (i + 1) % DISC_SIDES + 1])
		var parts := []
		parts.resize(Mesh.ARRAY_MAX)
		parts[Mesh.ARRAY_VERTEX] = corners
		parts[Mesh.ARRAY_INDEX] = order
		_disc = ArrayMesh.new()
		_disc.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts)
	return _disc


func _draw() -> void:
	var base: Color = TERRAIN_COLORS.get(terrain, TERRAIN_COLORS["neutral"])
	for mark in marks:
		var t: float = float(mark["age"]) / float(mark.get("life", LIFE))
		match mark.get("kind", ""):
			"landing":
				_draw_landing(mark["pos"], mark["radius"], t, base)
				continue
			"fissure":
				_draw_fissure(mark["pos"], mark["direction"], mark["radius"], t, int(mark["seed"]))
				continue
			"wash":
				_draw_wash(mark["pos"], mark["to"], mark["radius"], t)
				continue
		var alpha := (1.0 - t) * (0.34 if bool(mark["heavy"]) else 0.22)
		var p: Vector2 = mark["pos"]
		var k: float = float(mark["scale"])
		var radius := (17.0 if bool(mark["heavy"]) else 8.0) * k
		var col := Color(base, alpha)
		if bool(mark.get("sprint", false)):
			var back: Vector2 = -Vector2(mark["direction"])
			var side := Vector2(-back.y, back.x)
			for sign in [-1.0, 1.0]:
				draw_line(p + side * 7.0 * sign * k, p + back * (20.0 + 12.0 * t) * k + side * 9.0 * sign * k,
					Color(base.lightened(0.4), (1.0 - t) * 0.55), 2.2 * k, true)
			continue
		var element: String = str(mark["element"])
		if element != "":
			_draw_element(p, radius, element, alpha)
			continue
		if terrain == "water":
			draw_arc(p, radius * (0.5 + t), 0, TAU, 20, col, 1.5, true)
		elif terrain == "ice":
			for i in 3:
				var a := TAU * float(i) / 3.0 + float(mark["seed"]) * 0.1
				draw_line(p + Vector2.from_angle(a) * radius * 0.2, p + Vector2.from_angle(a) * radius, col, 1.5)
		else:
			var particles := 5 if bool(mark["heavy"]) else 3
			for i in particles:
				var a := TAU * float(i) / float(particles) + float(mark["seed"]) * 0.08
				var offset := Vector2(cos(a) * radius, sin(a) * radius * 0.38)
				var size := (3.2 if bool(mark["heavy"]) else 2.2) * k * (1.0 - t * 0.4)
				# Not the transform of draw_mesh: the engine leaves it out when it asks whether this node is on the picture, and
				# all the dust would be gone as soon as the camera leaves the origin.
				draw_set_transform(p + offset, 0.0, Vector2(size, size))
				draw_mesh(disc(), null, Transform2D.IDENTITY, col)
			draw_set_transform(Vector2.ZERO)


func _draw_landing(at: Vector2, radius: float, progress: float, base: Color) -> void:
	var fade := 1.0 - smoothstep(0.22, 1.0, progress)
	var outline := PackedVector2Array()
	for i in 14:
		var ray := Vector2.from_angle(float(i) * TAU / 14.0)
		outline.append(at + Vector2(ray.x, ray.y * 0.56) * radius * (0.72 + 0.07 * sin(i * 3.1)))
	draw_colored_polygon(outline, Color(base.darkened(0.68), 0.26 * fade))
	outline.append(outline[0])
	draw_polyline(outline, Color(base.lightened(0.28), 0.36 * fade), 1.8, true)
	var burst := clampf(progress * 3.1, 0.0, 1.0)
	var dust_fade := 1.0 - smoothstep(0.06, 1.0, burst)
	for i in (8 if density >= 1.0 else 4):
		var ray := Vector2.from_angle(float(i) * TAU / (8.0 if density >= 1.0 else 4.0))
		var p := at + Vector2(ray.x, ray.y * 0.56) * radius * (0.48 + burst * (0.53 + i % 3 * 0.08))
		draw_rect(Rect2(p - Vector2(2, 2), Vector2(5, 4)), Color(base.lightened(0.32), dust_fade * 0.65))


func _draw_fissure(at: Vector2, axis: Vector2, radius: float, progress: float, seed: int) -> void:
	var side := axis.orthogonal()
	var depth := 1.0 - smoothstep(0.22, 1.0, progress)
	var size := radius * 0.93
	var seam := PackedVector2Array([at - axis * size])
	for i in range(1, 6):
		var offset := sin(float(seed + i) * 2.42) * radius * 0.21
		seam.append(at + axis * size * (float(i) / 3.0 - 1.0) + side * offset)
	seam.append(at + axis * size)
	var dark := Color("3d3029", depth * 0.73)
	draw_polyline(seam, dark, 3.6, true)
	draw_line(seam[2] + side * 2.4, seam[4] + side * 2.4, Color("ba9a72", depth * 0.54), 1.5, true)
	for i in [2, 4]:
		var branch := seam[i] + side * size * (0.43 if i == 2 else -0.48) + axis * 4.0
		draw_line(seam[i], branch, dark, 2.2, true)


func _draw_wash(from: Vector2, to: Vector2, radius: float, progress: float) -> void:
	var direction := from.direction_to(to)
	var side := direction.orthogonal()
	var fade := 1.0 - smoothstep(0.11, 1.0, progress)
	var run := from.lerp(to, progress * 0.55)
	var width := radius * lerpf(0.83, 0.27, progress)
	draw_colored_polygon(PackedVector2Array([run + side * width * 0.36, run.lerp(to, 0.35) + side * width,
		to + side * width * 0.74, to - side * width * 0.66, run.lerp(to, 0.42) - side * width * 0.68,
		run - side * width * 0.25]), Color("477e83", fade * 0.34))
	for i in (5 if density >= 1.0 else 3):
		var offset := (float(i) - (2.0 if density >= 1.0 else 1.0)) * width * 0.29
		var a := run.lerp(to, 0.11 + float(i % 3) * 0.12) + side * offset
		var b := run.lerp(to, 0.77 + float(i % 3) * 0.08) + side * offset
		draw_polyline(PackedVector2Array([a, a.lerp(b, 0.45) + side * width * 0.12, b]),
			Color("bfe8de", fade * (0.34 - float(i % 2) * 0.12)), 1.9, true)


func _draw_element(p: Vector2, r: float, element: String, alpha: float) -> void:
	var col: Color = Color(ELEMENT_COLORS.get(element, Color("c9c0a6")), alpha * 1.6)
	match element:
		"water":
			for i in 2:
				draw_arc(p, r * (0.55 + float(i) * 0.35), 0, TAU, 24, col, 2.0, true)
		"electric":
			for i in 3:
				var a := TAU * float(i) / 3.0
				var q := p + Vector2.from_angle(a) * r * 0.35
				draw_polyline(PackedVector2Array([p, q, q + Vector2.from_angle(a + 0.4) * r * 0.45]), col, 2.0, true)
		"grass":
			for i in 3:
				var a := TAU * float(i) / 3.0
				var q := p + Vector2.from_angle(a) * r * 0.7
				draw_colored_polygon(PackedVector2Array([q, q + Vector2.from_angle(a + 0.7) * r * 0.4,
					q + Vector2.from_angle(a - 0.7) * r * 0.4]), col)
		"ice":
			for i in 4:
				var a := TAU * float(i) / 4.0
				draw_line(p, p + Vector2.from_angle(a) * r, col, 2.0)
		"poison":
			for i in 3:
				var a := TAU * float(i) / 3.0
				draw_circle(p + Vector2.from_angle(a) * r * 0.65, r * 0.18, col)
		"fire":
			draw_arc(p, r * 0.75, 0, TAU, 20, col, 3.0, true)
			for i in 3:
				var a := TAU * float(i) / 3.0
				draw_circle(p + Vector2.from_angle(a) * r, 2.0, col)
		_:
			for i in 3:
				var a := TAU * float(i) / 3.0
				draw_line(p + Vector2.from_angle(a) * r * 0.2, p + Vector2.from_angle(a) * r, col, 2.0)
