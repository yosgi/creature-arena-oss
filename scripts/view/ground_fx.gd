extends Node2D

# World-space footprints and impact scuffs. Tiny fixed-size history; no textures or particles
# are allocated during combat, even when four players and their partners are visible.
const MAX_MARKS := 32
const LIFE := 2.4
const STEP := 38.0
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


func _add(pos: Vector2, scale: float, heavy: bool, element: String) -> void:
	while marks.size() >= int(MAX_MARKS * density):
		marks.pop_front()
	marks.append({"pos": pos, "scale": minf(scale, 2.2), "heavy": heavy,
		"element": element, "age": 0.0, "seed": marks.size() * 13 + int(pos.x + pos.y)})
	queue_redraw()


func _add_sprint(pos: Vector2, direction: Vector2, scale: float) -> void:
	while marks.size() >= int(MAX_MARKS * density):
		marks.pop_front()
	marks.append({"pos": pos, "scale": minf(scale, 2.2), "heavy": false,
		"element": "", "age": 0.0, "life": 0.24, "sprint": true, "direction": direction, "seed": 0})
	queue_redraw()


func _process(delta: float) -> void:
	if marks.is_empty():
		return
	for i in range(marks.size() - 1, -1, -1):
		marks[i]["age"] = float(marks[i]["age"]) + delta
		if float(marks[i]["age"]) >= float(marks[i].get("life", LIFE)):
			marks.remove_at(i)
	queue_redraw()


func _draw() -> void:
	var base: Color = TERRAIN_COLORS.get(terrain, TERRAIN_COLORS["neutral"])
	for mark in marks:
		var t: float = float(mark["age"]) / float(mark.get("life", LIFE))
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
				draw_circle(p + offset, (3.2 if bool(mark["heavy"]) else 2.2) * k * (1.0 - t * 0.4), col)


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
