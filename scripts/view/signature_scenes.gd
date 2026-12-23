extends RefCounted

# The catalogue of named one-shot scenes (Kind.SIGNATURE_SCENE): one match branch per style.
# Every scene gets the same few inputs (start, end, radius, colour, progress), so the catalogue stays in one place. Shapes that
# more than one module uses are in the *_shapes.gd files.

const EffectCanvas := preload("res://scripts/view/effect_canvas.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const BodyShapes := preload("res://scripts/view/body_shapes.gd")

var _layer: EffectCanvas


func _init(p_layer: EffectCanvas) -> void:
	_layer = p_layer


# Swept, pointed blade with a bright cutting edge and a thin red trail.
func _draw_scissor_edge(center: Vector2, axis: Vector2, reach: float, progress: float, echo: bool) -> void:
	if progress < 0.0:
		return
	var reveal := smoothstep(0.0, 0.25, progress)
	var fade := 1.0 - smoothstep(0.47, 1.0, progress)
	var width := (5.0 if echo else 15.0) * (0.55 + 0.45 * fade)
	var side := axis.orthogonal()
	var start := center - axis * reach
	var tip := start.lerp(center + axis * reach, reveal)
	var middle := start.lerp(tip, 0.53)
	if reveal < 0.035:
		return
	_layer.draw_colored_polygon(PackedVector2Array([start, middle + side * width, tip, middle - side * width * 0.57]),
		Color("bd342c", fade * (0.63 if echo else 0.97)))
	_layer.draw_colored_polygon(PackedVector2Array([start, middle + side * width * 0.29, tip, middle - side * width * 0.21]),
		Color("ffe7c8", fade))
	if not echo:
		_layer.draw_line(start.lerp(tip, 0.25) + side * width * 0.86, start.lerp(tip, 0.85) + side * width * 0.44,
			Color("f87666", fade * 0.70), 2.0, true)


func _draw_ground_bolt(start: Vector2, end: Vector2, width: float, count: int, t: float, alpha: float) -> void:
	var direction := start.direction_to(end)
	if direction.is_zero_approx():
		return
	var points := PackedVector2Array([start])
	for i in range(1, count):
		var part := float(i) / float(count)
		var bend := sin(float(i) * 4.7 + t * 19.0) * width * sin(PI * part)
		points.append(start.lerp(end, part) + direction.orthogonal() * bend)
	points.append(end)
	_layer.draw_polyline(points, Color("d3a254", alpha * 0.52), 7.2, true)
	_layer.draw_polyline(points, Color("fff2b5", alpha), 2.3, true)


func draw_signature_scene(e: Dictionary, p: float) -> void:
	var start: Vector2 = e["pos"]
	var end: Vector2 = e["to"]
	var radius := float(e["r"])
	var style := str(e["style"])
	var scene_color: Color = e.get("color", Color.WHITE)
	var released := bool(e["released"])
	var axis := start.direction_to(end) if start.distance_squared_to(end) > 1.0 else Vector2.UP
	var side := axis.orthogonal()
	var alpha := minf(1.0, (1.0 - p) * 4.0)
	if alpha < 0.025:
		return
	match style:
		"leaf_trail_wait", "leaf_trail_rip":
			var fired := style == "leaf_trail_rip"
			var distinct := smoothstep(0.02, 0.68, p)
			var back := end.lerp(start, distinct) if fired else start
			var rail := side * radius * 0.42
			for i in [-1.0, 1.0]:
				var offset := rail * float(i)
				_layer.draw_line(back + offset, end + offset, Color("c0ef7a", alpha * (0.93 if fired else 0.47)), 2.7 if fired else 1.6, true)
			if fired:
				for i in _layer._scaled(8):
					var cutting := end.lerp(back, float(i) / 7.0)
					GlyphShapes.draw_orbit_item(_layer, "leaf", cutting + side * sin(i * 2.4) * radius * 0.54,
						axis.angle() + 2.1 + p, 11.0 * alpha, Color("dbff9b", alpha))
		"prism_planes", "prism_pulse":
			var shield := style == "prism_planes"
			var t := smoothstep(0.04, 0.74, p)
			var rays := 5 if shield else 7
			for i in rays:
				var ray := Vector2.from_angle(TAU * float(i) / float(rays) + 0.4)
				var edge := ray.orthogonal()
				var range_scale := lerpf(1.30, 0.89, t) if shield else lerpf(0.24, 1.0, t)
				var at := start + ray * radius * range_scale
				var facet := PackedVector2Array([at - edge * radius * 0.14, at + ray * radius * 0.13,
					at + edge * radius * 0.14, at - ray * radius * 0.12])
				_layer.draw_colored_polygon(facet, Color(Color("cbaff4") if shield else scene_color, 0.53 * alpha))
				_layer.draw_polyline(PackedVector2Array([facet[0], facet[1], facet[2]]), Color("f8ecff", alpha), 2.1, true)
			if not shield:
				_layer.draw_arc(start, radius * maxf(0.12, t), 0.0, TAU, 52, Color(scene_color, 0.86 * alpha), 3.2, true)
		"flood_break_surf":
			var travel := smoothstep(0.06, 0.71, p)
			var crest := start.lerp(end, travel * 0.76)
			NatureShapes.draw_water_wall(_layer, crest, axis, radius * 0.81, p * 2.0, alpha * 0.95, 0.59 + 0.57 * sin(PI * travel))
			for i in _layer._scaled(6):
				var point := crest + side * (float(i) - 2.5) * radius * 0.21 - axis * p * 32.0
				_layer.draw_circle(point, 2.8 * alpha, Color(scene_color, alpha))
		"absol_moon_edge":
			var tip := start.lerp(end, smoothstep(0.0, 0.49, p))
			var width := radius * 0.31
			if tip.distance_squared_to(start) > 9.0:
				var curve := start.lerp(tip, 0.68)
				var edge := PackedVector2Array([start, curve + side * width, tip, curve - side * width * 0.25])
				_layer.draw_colored_polygon(edge, Color("6c4a90", 0.85 * alpha))
				_layer.draw_line(start, tip, Color("e6ccfa", alpha), 2.5 if radius < 28.0 else 4.0, true)
		"gem_mirror_fracture", "chime_cut_note":
			var mirror := style == "gem_mirror_fracture"
			for i in _layer._scaled(7):
				var spread := float(i) * 2.399
				var ray := Vector2.from_angle(spread)
				var at := start + ray * radius * (0.17 + 0.68 * p)
				var points := PackedVector2Array([at - ray * 3.0, at + ray.orthogonal() * 3.2, at + ray * 8.0])
				_layer.draw_colored_polygon(points, Color(scene_color if mirror else Color("a8d9ef"), alpha))
			if not mirror:
				_layer.draw_line(start - Vector2(11, -2), start + Vector2(-1, -12), Color("f2fafd", alpha), 3.1, true)
				_layer.draw_line(start + Vector2(4, -14), start + Vector2(14, -24), Color("f2fafd", alpha), 3.1, true)
		"spore_roll_dust", "spore_crushed", "spore_shattered":
			var roll := style == "spore_roll_dust"
			var burst := style == "spore_shattered"
			var dust := start.lerp(end, p * 0.62) if roll else start
			if not roll:
				_layer.draw_arc(dust, radius * (0.30 + p * (1.0 if burst else 0.58)), 0.0, TAU, 24,
					Color("c9d985", alpha * 0.78), 2.0, true)
			for i in _layer._scaled(9):
				var ray := Vector2.from_angle(float(i) * 2.399)
				var at := dust + ray * radius * (0.39 + p * 0.85) - Vector2(0, (4.0 + i % 4 * 3.0) * sin(p * PI))
				_layer.draw_circle(at, (2.3 + float(i % 3) * 1.3) * alpha, Color("d7e584" if burst else "a9b85e", 0.86 * alpha))
		"ocean_barrel_parting":
			for flip in [-1.0, 1.0]:
				var n := side * float(flip)
				var drift := smoothstep(0.0, 0.93, p)
				var tip := start + (n * 0.78 + axis * 0.56) * radius * (1.12 + drift)
				var line := PackedVector2Array([start - axis * radius * 0.28, start + n * radius * 0.62, tip])
				_layer.draw_polyline(line, Color("81ddeb", alpha * 0.86), 8.0, true)
				_layer.draw_polyline(line, Color("e5fbff", alpha), 2.7, true)
		"magnet_dash_redirect":
			for i in 2:
				var at := start + axis * (10.0 + p * 18.0 - i * 9.0)
				_layer.draw_arc(at, radius * (0.57 + p * 0.31), axis.angle() - 0.92, axis.angle() + 0.92,
					17, Color("c1faff", alpha * 0.91), 3.2, true)
		"tether_reel":
			var reel := smoothstep(0.0, 0.73, p)
			var thread := PackedVector2Array()
			for i in 11:
				var f := float(i) / 10.0
				thread.append(start.lerp(end, lerpf(reel, 1.0, f)) + side * sin(f * TAU * 2.0) * (1.0 - reel) * 6.0)
			_layer.draw_polyline(thread, Color("e4afff", alpha * 0.87), 2.7, true)
		"jaw_unlock":
			BodyShapes.draw_mawile_jaw(_layer, start, axis, radius, 1.0 - smoothstep(0.0, 0.82, p), alpha)
		"toxin_reaction":
			var phase := smoothstep(0.0, 0.73, p)
			for i in _layer._scaled(8):
				var ray := Vector2.from_angle(float(i) * 2.40)
				var acid := start + ray * radius * (0.38 + phase * 0.73) - Vector2(0, sin(PI * p) * (10.0 + float(i % 3) * 13.0))
				_layer.draw_circle(acid, maxf(1.6, (7.0 + float(i % 3)) * alpha), Color("602095", 0.84 * alpha))
				_layer.draw_arc(acid, 4.0 + float(i % 3), -2.5, -0.33, 10, Color("ebadff", alpha), 2.0, true)
		"crunch_armor":
			for i in 5:
				var ray := Vector2.from_angle(float(i) * TAU / 5.0 + 0.51)
				var at := start + ray * radius * (0.42 + 0.81 * p)
				_layer.draw_line(at, at + ray.rotated(0.58) * radius * 0.28, Color("ffeac1", alpha), 2.7, true)
		"safeguard_shell":
			var travel := smoothstep(0.0, 0.60, p)
			var at := start.lerp(end, travel)
			for i in 2:
				var wing := -1.0 if i == 0 else 1.0
				var pin := at + Vector2(radius * wing * (0.40 + 0.37 * travel), -6.0)
				_layer.draw_arc(pin, radius * 0.32, -2.06, 1.82, 17, Color("fff2b5", alpha), 2.7, true)
			if travel >= 0.56:
				_layer.draw_set_transform(end, 0.0, Vector2(0.87, 1.18))
				_layer.draw_arc(Vector2.ZERO, radius * lerpf(0.37, 0.87, travel), -2.52, 2.52, 28, Color("fff2b5", alpha * 0.77), 3.0, true)
				_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
		"horn_lift":
			var lift := smoothstep(0.05, 0.66, p)
			var tip := start.lerp(end + Vector2.UP * radius * 0.58, lift)
			var root := tip - axis * (radius * 0.49) + Vector2(0, radius * 0.47)
			var hook := PackedVector2Array([root, root.lerp(tip, 0.55) + side * radius * 0.16, tip])
			_layer.draw_polyline(hook, Color("92794b", alpha * 0.82), 9.5, true)
			_layer.draw_polyline(hook, Color("f6e6b0", alpha), 2.9, true)
		"ice_skate_scratch":
			var length := start.distance_to(end)
			for i in 2:
				var slant := side * (i * 9.0 - 4.5) * (0.82 + p * 0.15)
				var foot := start + slant
				_layer.draw_line(foot, foot + axis * length * (0.83 + p * 0.14), Color("9ae1fb", alpha * 0.72), 2.5, true)
		"bear_charge_spent":
			var blow := start.lerp(end, smoothstep(0.05, 0.48, p))
			for i in 3:
				var claw := side * (i * 13.0 - 13.0)
				_layer.draw_line(blow - axis * 13.0 + claw, blow + axis * radius * 0.80 + claw * 0.57, Color("ffb07d", alpha), 4.5, true)
		"inferno_snuffed":
			for i in _layer._scaled(7):
				var tip := start.lerp(end, float(i) / 6.0)
				tip -= Vector2(0, sin(p * PI) * (10 + i * 4))
				_layer.draw_circle(tip, 3.0 + i % 3, Color("6d4e49", 0.72 * alpha))
		"undertow_open", "undertow_jaw":
			var opening := style == "undertow_open"
			var phase := smoothstep(0.0, 0.71, p)
			var jaw_center := start.lerp(end, phase * (0.91 if opening else 0.35))
			var snap := (1.0 - phase) * 0.40 if opening else phase * 0.40
			_draw_jaw(jaw_center, axis, radius, snap, alpha * (0.76 if opening else 0.94), Color("3f83a5"))
		"ferry_split":
			var break_age := smoothstep(0.0, 0.84, p)
			for i in _layer._scaled(9):
				var lane := axis.rotated(lerpf(-1.14, 1.14, float(i) / 8.0))
				var bead := start + lane * radius * (0.39 + 1.19 * break_age)
				bead.y -= sin(PI * p) * (12 + (i % 4) * 8)
				_layer.draw_line(bead - lane * 9.0, bead, Color("bff3fd", alpha), 3.7, true)
				_layer.draw_circle(bead, 3.5 * alpha, Color("f2ffff", alpha))
		"ribbon_backsplash", "ribbon_wet_edge":
			var drift := smoothstep(0.0, 0.85, p)
			var returning := style == "ribbon_backsplash"
			var wet := start.lerp(end, drift)
			if end.distance_squared_to(start) < 9.0:
				return
			for edge in [-1.0, 1.0]:
				var offset := side * radius * float(edge) * (0.63 if returning else 1.0)
				var curl := wet + offset - Vector2(0.0, 8.0 * sin(PI * p))
				var surface := wet.lerp(start, 0.52) + offset
				_layer.draw_polyline(PackedVector2Array([surface, curl - axis * 7.0, curl + axis * 11.0]),
					Color("d3fbff" if returning else "80c6e4", alpha), 3.1 if returning else 2.4, true)
		"gravity_ring_uncoil":
			var release := smoothstep(0.18, 0.82, p)
			_layer.draw_arc(start, radius * maxf(0.10, release), 0.0, TAU, 42, Color("dbabfa", alpha * 0.90), 3.8, true)
			for i in _layer._scaled(8):
				var ray := Vector2.from_angle(float(i) * 2.4)
				var point := start + ray * radius * (0.34 + 0.63 * release)
				_layer.draw_line(point - ray * 8.0, point, Color("f0d4ff", alpha), 2.2, true)
		"pouch_jab":
			var travel := smoothstep(0.01, 0.57, p)
			var lo := start.lerp(end, travel)
			_draw_action_fist(lo, axis, radius * 0.63, Color("a8e5ff"), alpha)
			_layer.draw_arc(start, radius * (0.38 + p * 0.33), axis.angle() - 1.05, axis.angle() + 1.05,
				16, Color("d1f3ff", alpha * 0.66), 2.5, true)
		"jab_beat":
			var drive := smoothstep(0.0, 0.44, p)
			var punch := start.lerp(end, drive)
			if start.distance_squared_to(punch) > 2.0:
				_layer.draw_line(start.lerp(punch, p * 0.75), punch, Color(scene_color, alpha * 0.56), radius * 0.49, true)
			_draw_action_fist(punch, axis, radius, scene_color, alpha)
		"tidal_scissor_blade":
			var slide := smoothstep(0.0, 0.58, p)
			var tip := start.lerp(end, slide)
			var curve := PackedVector2Array([tip - axis * radius * 0.53, tip - axis * radius * 0.21 + side * radius * 0.21, tip])
			_layer.draw_polyline(curve, Color("3577a9", alpha * 0.79), radius * 0.24, true)
			_layer.draw_polyline(curve, Color(scene_color, alpha), 3.1, true)
		"leek_edge":
			var sweep := smoothstep(0.0, 0.58, p)
			var tip := start.lerp(end, sweep)
			_layer.draw_line(start.lerp(tip, 0.22), tip, Color("94b64c", alpha * 0.94), radius * 0.56, true)
			_layer.draw_line(start.lerp(tip, 0.58), tip, Color("e0fab0", alpha), 2.6, true)
		"ice_wall_turn":
			var shards := PackedVector2Array([start - side * radius * 0.82, start, start + side * radius * 0.82])
			_layer.draw_polyline(shards, Color("bceeff", alpha), 4.2, true)
			for i in 4:
				var ray := axis.rotated(-0.84 + float(i) * 0.56)
				var tip := start + ray * radius * (0.34 + p * 0.82)
				_layer.draw_line(tip - ray * 7.0, tip, Color("ebfcff", alpha), 2.1, true)
		"prism_decoy", "prism_spoons":
			for flip in [-1.0, 1.0]:
				var offset := side * float(flip) * radius * (1.0 + p * 0.26)
				var at := start + offset
				var tilt := axis.rotated(float(flip) * 0.55)
				_layer.draw_line(at - tilt * radius * 0.61, at + tilt * radius * 0.28, Color("ad81c4", alpha), 3.4, true)
				_layer.draw_arc(at + tilt * radius * 0.43, radius * 0.20, tilt.angle() - 2.45, tilt.angle() + 2.45,
					14, Color("fbe6ff", 0.88 * alpha), 2.5, true)
			if style == "prism_decoy":
				_layer.draw_line(start - axis * 14.0, end + axis * p * 16.0, Color("dabbee", alpha * 0.73), 2.5, true)
		"shadow_gap", "shadow_rise":
			var split := smoothstep(0.07, 0.73, p)
			var squash := Vector2(1.0, 0.55)
			var shadow := PackedVector2Array()
			for i in 12:
				var angle := TAU * float(i) / 12.0
				shadow.append(start + Vector2.from_angle(angle) * squash * radius * (0.70 + split * 0.36))
			_layer.draw_colored_polygon(shadow, Color("372546", alpha * 0.89))
			if style == "shadow_gap":
				_layer.draw_line(start - axis * radius, start + axis * (radius + p * 13.0), Color("c899e7", alpha), 3.0, true)
			else:
				var crown := start + Vector2.UP * (sin(PI * split) * radius)
				_layer.draw_line(start, crown, Color("8262a5", alpha), 6.4, true)
		"gallop_hooves":
			var strength := 1.0 if scene_color.r > 0.95 and scene_color.g > 0.80 else 0.65
			var fall := smoothstep(0.0, 0.35, p)
			for side_sign in [-1.0, 1.0]:
				var foot := start + side * float(side_sign) * radius * 0.39
				var toe := foot - Vector2(0.0, (1.0 - fall) * radius * strength)
				var hoof := radius * (0.20 + 0.08 * strength)
				_layer.draw_arc(toe, hoof, axis.angle() - 2.16, axis.angle() + 2.16, 19, Color(scene_color, alpha), 4.3, true)
				if fall > 0.63:
					EnergyShapes.ci_flame(_layer, foot, (Vector2.UP + axis * 0.35).normalized(),
						radius * sin(PI * p) * (0.55 + strength * 0.60), alpha)
		"bee_needle":
			var tip := start.lerp(end, smoothstep(0.0, 0.51, p))
			var base := start.lerp(tip, smoothstep(0.25, 0.91, p))
			if base.distance_squared_to(tip) < 4.0:
				return
			var width := side * radius * (0.58 + 0.42 * alpha)
			_layer.draw_colored_polygon(PackedVector2Array([base - width, tip, base + width]), Color(scene_color, 0.69 * alpha))
			_layer.draw_line(base, tip, Color("fff2d4", alpha), 2.2, true)
		"foxfire_tail_spark":
			var drift := smoothstep(0.04, 0.69, p)
			var head := start.lerp(end, drift)
			head.y -= 9.0 * sin(drift * PI)
			if start.distance_squared_to(head) > 4.0:
				_layer.draw_line(start.lerp(head, 0.37), head, Color("f99aaf", 0.49 * alpha), 3.6, true)
			EnergyShapes.ci_flame(_layer, head, Vector2.UP, radius * (0.55 + sin(drift * PI) * 0.45), alpha)
		"silver_wingbeat":
			var sweep := smoothstep(0.03, 0.8, p)
			var front := start + axis * radius * lerpf(-0.50, 0.64, sweep)
			for sign_side in [-1.0, 1.0]:
				var wing := side * float(sign_side)
				var edge := PackedVector2Array()
				for i in 10:
					var fraction := float(i) / 9.0
					edge.append(front + wing * radius * fraction * 0.92 - axis * radius * 0.43 * fraction * fraction)
				_layer.draw_polyline(edge, Color("8ca9a2", alpha * 0.72), 8.2, true)
				_layer.draw_polyline(edge, Color("f0ffe3", alpha * 0.93), 3.2, true)
				for i in _layer._scaled(6):
					var dot := edge[mini(i * 2, 9)] - axis * (3.0 + p * (9.0 + i * 4.0))
					_layer.draw_circle(dot, maxf(1.0, (3.4 - float(i % 3)) * alpha), Color("fcffe2", alpha))
		"rock_heave", "mud_heave":
			var muddy := style == "mud_heave"
			var lift := sin(PI * clampf(0.12 + p, 0.0, 1.0))
			var rim := radius * lerpf(0.62, 1.0, smoothstep(0.0, 0.64, p))
			var ground := PackedVector2Array()
			var ledge := PackedVector2Array()
			for i in 12:
				var angle := TAU * float(i) / 12.0
				var radial := Vector2.from_angle(angle) * rim
				ground.append(start + radial)
				if i <= 6:
					ledge.append(start + radial - Vector2(0.0, lift * (12.0 if muddy else 24.0) * sin(angle)))
			for i in range(6, -1, -1):
				ledge.append(ground[i] + Vector2(0, 0.6))
			_layer.draw_circle(start, rim, Color("846047" if muddy else "704d55", 0.39 * alpha))
			ground.append(ground[0])
			if lift > 0.06:
				_layer.draw_colored_polygon(ledge, Color("6d4639" if muddy else "654453", 0.87 * alpha))
			_layer.draw_polyline(ground, Color("bda07c" if muddy else "e3b698", 0.86 * alpha), 2.6, true)
			for i in _layer._scaled(7):
				var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 0.21)
				var at := start + ray * rim * (0.48 + 0.43 * p) - Vector2(0.0, lift * (15.0 + 7.0 * float(i % 3)))
				if muddy:
					_layer.draw_circle(at, (5.0 + float(i % 2) * 3.0) * alpha, Color("a57350", alpha))
				else:
					NatureShapes.rock_shard(_layer, at, 19.0 * maxf(0.14, lift), 10.0, ray.x * 0.67, alpha)
		"elastic_whip":
			var extend := smoothstep(0.0, 0.31, p) * (1.0 - smoothstep(0.35, 0.92, p))
			var tip := start.lerp(end, extend)
			if start.distance_squared_to(tip) > 4.0:
				var bend := side * sin(p * TAU * 1.28) * radius * 0.38
				var near := start.lerp(tip, 0.32) + bend
				var middle := start.lerp(tip, 0.72) - bend * 0.49
				_layer.draw_polyline(PackedVector2Array([start, near, middle, tip]), Color("b867a5", 0.88 * alpha), radius, true)
				_layer.draw_polyline(PackedVector2Array([near, middle, tip]), Color("f7b2d9", 0.92 * alpha), radius * 0.55, true)
				_layer.draw_circle(tip, radius * 0.46, Color("eea2d8", alpha))
		"elastic_defense_draw":
			for i in 3:
				var travel := smoothstep(0.12 + float(i) * 0.085, 0.66 + float(i) * 0.115, p)
				var arc := side * (float(i) - 1.0) * 17.0 - Vector2(0, 8)
				var head := start.lerp(end, travel) + arc * sin(PI * travel)
				var tail_phase := maxf(0.0, travel - 0.26)
				var tail := start.lerp(end, tail_phase) + arc * sin(PI * tail_phase)
				if travel > 0.0 and travel < 1.0:
					_layer.draw_line(tail, head, Color("326b8e", alpha * 0.88), 8.2, true)
					_layer.draw_line(tail.lerp(head, 0.37), head, Color("8ef5f4", alpha), 4.0, true)
				_layer._draw_starburst(head, maxf(2.0, 6.9 * alpha), 4, Color("d8fcff", alpha), 0.42)
			if p > 0.63:
				var bind := smoothstep(0.63, 0.92, p)
				_layer.draw_arc(end, radius * (0.42 + bind * 0.64), 0.0, TAU, 24, Color("94f7ef", alpha), 2.65, true)
		"elastic_deflect":
			var bend := smoothstep(0.03, 0.63, p)
			var span := side * radius * 0.71 * alpha
			var rebound := start.lerp(end, bend)
			var pad := PackedVector2Array([start - span, start - axis * radius * 0.34, start + span])
			_layer.draw_polyline(pad, Color("dc94c2", alpha), 7.0, true)
			_layer.draw_line(start, rebound, Color(scene_color, 0.92 * alpha), 3.6, true)
		"volt_net_fray":
			for i in 4:
				var outward := Vector2.from_angle(PI * float(i) * 0.5)
				var base := start + Vector2(outward.x, outward.y * 0.42) * radius * (0.68 + 0.46 * p)
				var cross := outward.orthogonal()
				_layer.draw_polyline(PackedVector2Array([base - cross * 7.0, base + outward * 4.5, base + cross * 4.4]),
					Color("ffd990", alpha), 2.1, true)
		"steel_wing_cut":
			var heading := axis.angle()
			var half := float(e["half_angle"])
			for i in 2:
				var spread := smoothstep(0.03 + float(i) * 0.04, 0.49, p)
				var edge := PackedVector2Array()
				for j in 12:
					var beat := float(j) / 11.0
					var tip := Vector2.from_angle(heading - half + 2.0 * half * spread * beat)
					edge.append(start + tip * (radius * (0.87 - 0.19 * float(i)) + sin(PI * beat) * 9.0))
				_layer.draw_polyline(edge, Color("6c899c", alpha * 0.71), 7.5 - float(i) * 2.0, true)
				_layer.draw_polyline(edge, Color("dffaff", alpha), 2.4 - float(i) * 0.65, true)
		"steel_chest_press":
			var forward := smoothstep(0.02, 0.51, p)
			var chest := start.lerp(end, forward)
			var rim := side * radius * 0.40 * alpha
			var plate := PackedVector2Array([chest - rim, chest + axis * 13.0 - rim * 0.60,
				chest + axis * 13.0 + rim * 0.60, chest + rim, chest - axis * 9.0])
			_layer.draw_colored_polygon(plate, Color("637b90", alpha * 0.82))
			_layer.draw_polyline(plate, Color("c8edfa", alpha), 2.4, true)
		"steel_press_hit":
			var squeeze := sin(PI * p) * radius * 0.40
			for sign_side in [-1.0, 1.0]:
				var edge := start + side * float(sign_side) * squeeze
				_layer.draw_line(edge - axis * 11.0, edge + axis * 14.0, Color("e2f6fe", alpha), 3.0, true)
		"steel_armor_refresh":
			var shine := radius * lerpf(0.53, 0.83, p)
			_layer.draw_arc(start, shine, axis.angle() - 0.85, axis.angle() + 0.85, 18, Color("bcd5dc", 0.72 * alpha), 2.0, true)
		"ditto_disguise":
			var rise := smoothstep(0.0, 0.86, p)
			for i in _layer._scaled(8):
				var phase := float(i) * TAU / 8.0
				var ripple := Vector2(cos(phase), sin(phase) * 0.60)
				var at := start + ripple * radius * (0.47 + rise * 0.63)
				at.y -= sin(rise * PI) * radius * 0.78
				_layer.draw_circle(at, (2.5 + float(i % 3)) * alpha, Color(scene_color, 0.8 * alpha))
		"steel_one_plate", "steel_two_plates":
			var single := style == "steel_one_plate"
			for s in ([1.0] if single else [-1.0, 1.0]):
				var offset := side * float(s) * radius
				var lock := start + offset * lerpf(1.37, 0.57, smoothstep(0.0, 0.55, p))
				var span := axis * 12.0
				var plate := PackedVector2Array([lock - span + offset * 0.27, lock + span + offset * 0.16, lock + span * 0.81 - offset * 0.20, lock - span * 0.66 - offset * 0.21])
				_layer.draw_colored_polygon(plate, Color("80a3b3", alpha * 0.88))
				_layer.draw_polyline(plate, Color("e4f9ff", alpha), 2.0, true)
		"dread_fold":
			var shrink := smoothstep(0.0, 0.79, p)
			var r := radius * (1.0 - 0.71 * shrink)
			for i in 3:
				var angle := float(i) * TAU / 3.0 + shrink * 0.86
				_layer.draw_arc(start, r, angle, angle + 1.21, 17, Color("b87cdd", alpha * 0.91), 3.0, true)
			_layer.draw_circle(start, radius * 0.34 * shrink + 1.0, Color("75408e", 0.42 * alpha))
		"twin_pulse_muzzles":
			var merge := smoothstep(0.02, 0.57, p)
			for sign_side in [-1.0, 1.0]:
				var barrel := start + side * float(sign_side) * radius + axis * 4.0
				var out := barrel.lerp(end, merge)
				var tail := barrel.lerp(out, smoothstep(0.44, 0.91, p))
				_layer.draw_arc(barrel, radius * 0.42, 0.0, TAU, 18, Color("9aebff", alpha * (1.0 - merge)), 2.8, true)
				if tail.distance_squared_to(out) > 2.0:
					NatureShapes.draw_pressure_stream(_layer, tail, out, radius * 0.45, p * 0.45, alpha)
			if merge >= 0.75 and p <= 0.63:
				_layer.draw_circle(end, 3.5 + 10.0 * sin(PI * p), Color("d6faff", 0.81 * alpha))
		"pulse_fan_splash":
			for i in 7:
				var ray := axis.rotated((float(i) - 3.0) * 0.32)
				var impact := start + ray * radius * (0.32 + p * 0.98) - Vector2.DOWN * sin(PI * p) * (6.0 + float(i % 3) * 7.0)
				_layer.draw_line(impact - ray * 6.0, impact, Color("a7effd", alpha), 3.0, true)
				_layer.draw_circle(impact + ray * 4.2, 2.55 * alpha, Color("edfcff", alpha))
		"magnetic_discharge":
			var travel := smoothstep(0.0, 0.85, p)
			for side_sign in [-1.0, 1.0]:
				var sign_value := float(side_sign)
				var root := start + Vector2(sign_value * radius * 0.72, -6.0)
				var arc := PackedVector2Array([root, root + Vector2(sign_value * 11.0, -9.0),
					root + Vector2(sign_value * 4.0, -17.0), root + Vector2(sign_value * 29.0, -28.0) * (0.67 + travel * 0.33)])
				_layer.draw_polyline(arc, Color("e5fcff", alpha), 3.0, true)
		"magnetic_lock", "magnetic_release":
			var closing := style == "magnetic_lock"
			var growth := smoothstep(0.0, 0.68, p)
			var split := smoothstep(0.0, 0.28, p) * (1.0 - smoothstep(0.30, 0.85, p))
			var gap := 0.65 + 0.82 * split if closing else lerpf(0.66, 1.40, growth)
			for sign_side in [-1.0, 1.0]:
				var n := float(sign_side)
				var clip := start + Vector2(n * radius * gap, -8.0)
				EnergyShapes.draw_magnetic_bracket(_layer, clip, PI if n > 0.0 else 0.0, Color("a0e6eb") if n < 0.0 else Color("f3a7a5"), alpha)
		"pounce_skid":
			var slide := smoothstep(0.0, 0.74, p)
			for i in 4:
				var offset := -axis * (6.0 + float(i) * 7.0) + side * (9.0 if i % 2 else -9.0)
				var at := start + offset * (0.32 + slide) + axis * slide * 8.0
				EnergyShapes.ci_flame(_layer, at, (Vector2.UP - axis * 0.82).normalized(), radius * alpha * (0.48 + 0.2 * (i % 2)), alpha)
		"pounce_takeoff", "pounce_trail", "pounce_land":
			var live := sin(PI * clampf(p + 0.11, 0.0, 1.0)) * alpha
			for i in (5 if style == "pounce_land" else 4):
				var slot := float(i) / (4.0 if style == "pounce_land" else 3.0)
				var at := start.lerp(end, slot)
				var flare := -axis * 0.54 + Vector2.UP
				if style == "pounce_land":
					var fan := axis.rotated(lerpf(-1.05, 1.05, slot))
					at = start + fan * radius * (0.27 + 0.65 * p)
					flare = fan * 0.70 + Vector2.UP
				elif style == "pounce_takeoff":
					at = start - axis * radius * slot + side * sin(float(i) * 2.2) * 7.0
				EnergyShapes.ci_flame(_layer, at, flare.normalized(), maxf(0.1, radius * (0.57 + 0.33 * float(i % 3)) * live), alpha)
		"furret_footwork":
			var start_step := start.lerp(end, 0.18)
			var tail := start_step.lerp(end, smoothstep(0.07, 0.86, p))
			if tail.distance_squared_to(end) > 1.0:
				_layer.draw_line(tail, tail.lerp(end, 0.87), Color(scene_color, alpha * 0.83), maxf(1.5, radius * 0.21), true)
			for i in _layer._scaled(5):
				var pace := float(i) / 4.0
				var dust := start_step.lerp(end, pace * 0.90) + side * ((pace - 0.5) * (8.0 + p * 10.0))
				dust.y -= sin(p * PI) * (5.0 + float(i % 2) * 5.0)
				_layer.draw_circle(dust, maxf(1.0, radius * (0.22 - pace * 0.12) * alpha), Color(scene_color, alpha * 0.78))
		"espeon_gem_flash":
			_layer._draw_starburst(start, maxf(2.0, radius * sin(PI * p) * alpha), 4, Color("ffeefc", alpha), 0.28)
		"sun_petal_wave":
			var fraction := smoothstep(0.0, 0.81, p)
			var rim := radius * maxf(0.13, fraction)
			_layer.draw_arc(start, rim, 0.0, TAU, 54, Color("d9f0a3", alpha * 0.83), 2.6, true)
			for i in _layer._scaled(8):
				var plant := Vector2.from_angle(float(i) * 2.40)
				var at := end.lerp(start + plant * radius * 0.86, fraction)
				GlyphShapes.draw_orbit_item(_layer, "leaf", at, plant.angle() + 2.1, 5.8, Color("e9ffce", alpha * 0.77))
		"sun_petal_heal":
			for i in 3:
				var flight := smoothstep(0.02 + float(i) * 0.08, 0.72 + float(i) * 0.08, p)
				var at := start.lerp(end, flight)
				at.y -= (14.0 + i * 6.0) * sin(PI * flight)
				GlyphShapes.draw_orbit_item(_layer, "leaf", at, p * 4.0 + i, 6.3, Color("ddffa8", alpha))
		"whirlpool_backwash":
			if start.distance_squared_to(end) > 4.0:
				var wave := start.lerp(end, smoothstep(0.0, 0.85, p))
				for i in 3:
					var across := side * radius * (float(i) - 1.0) * 0.7
					var foam := wave + across
					_layer.draw_line(foam - axis * (10.0 - i * 2.0), foam, Color("d3fbff", alpha), 3.4, true)
		"flame_toe", "flame_heel", "flame_heel_air":
			var heavy := style == "flame_heel"
			var front := start.lerp(end, smoothstep(0.0, 0.49, p))
			var root := start.lerp(front, smoothstep(0.23, 0.91, p))
			var bend := root.lerp(front, 0.57) + side * radius * (0.43 if heavy else 0.21) * alpha
			var core := Color("ffd6a0", alpha * 0.66) if style == "flame_heel_air" else Color("fff0a8", alpha)
			_layer.draw_polyline(PackedVector2Array([root, bend, front]), Color("ed6744", 0.86 * alpha), (11.2 if heavy else 5.3) * alpha, true)
			_layer.draw_polyline(PackedVector2Array([root, bend, front]), core, 2.6, true)
			if heavy and p > 0.25:
				EnergyShapes.ci_flame(_layer, end - axis * 10.0, (Vector2.UP + axis * 0.33).normalized(), radius * alpha, alpha)
		"water_sidestep", "redwing_sidestep":
			var drift := smoothstep(0.0, 0.41, p)
			var tip := start.lerp(end, drift)
			if style == "water_sidestep":
				for sign_side in [-1.0, 1.0]:
					var normal := side * float(sign_side)
					var trough := start + normal * radius * 0.46
					var wave := PackedVector2Array([trough, start.lerp(tip, 0.46) + normal * radius,
						tip - axis * radius * 0.13 + normal * radius * 0.34, tip])
					_layer.draw_polyline(wave, Color("329cbd", 0.54 * alpha), 7.0, true)
					_layer.draw_polyline(wave, Color("cefbfd", 0.88 * alpha), 2.1, true)
			else:
				var flank := side if axis.x > 0.0 else -side
				var root := tip - Vector2(0, 17)
				var shoulder := root - axis * 12.0 + flank * radius * 0.78
				var feather := root - axis * 40.0 + flank * radius * 1.82 - Vector2(0, 5)
				_layer.draw_colored_polygon(PackedVector2Array([root, shoulder, feather, root - axis * 29.0 + flank * 8.0]),
					Color("e24c70", alpha * 0.64))
				_layer.draw_polyline(PackedVector2Array([root, shoulder, feather]), Color("ffacbc", alpha), 2.9, true)
				_layer.draw_line(start - Vector2(0, 12), root, Color("f87096", alpha * 0.46), 3.0, true)
		"water_dodge_trace", "redwing_gap":
			var tint := Color("c5f9ff") if style == "water_dodge_trace" else Color("ffabc7")
			for sign_side in [-1.0, 1.0]:
				var n := side * float(sign_side)
				var start_side := start + n * radius * (0.14 + 0.58 * p)
				var tip := start_side - axis * radius * (0.87 - 0.23 * p)
				_layer.draw_polyline(PackedVector2Array([tip, start_side - axis * radius * 0.26 + n * radius * 0.44,
					start_side + axis * radius * 0.73]), Color(tint, alpha * 0.86), 2.5, true)
			_layer.draw_line(start - axis * radius, start + axis * radius, Color(tint, 0.49 * alpha), 1.5, true)
		"aurora_reply":
			var glow := sin(PI * p) * alpha
			_layer.draw_line(start, start.lerp(end, smoothstep(0.0, 0.7, p)), Color("a8ffeb", glow * 0.82), 3.0, true)
			_layer.draw_circle(start, 4.0 + radius * 0.54 * glow, Color("dafafc", glow))
		"redwing_turn":
			var bend := radius * smoothstep(0.04, 0.82, p)
			_layer.draw_arc(start + side * 4.0, maxf(1.0, bend), axis.angle() - 0.94, axis.angle() + 1.32, 19,
				Color("ffb9d5", alpha), 2.9, true)
			_layer.draw_line(start - side * radius * 0.43 * alpha, start + side * radius * 0.43 * alpha, Color("fff0ee", alpha), 2.1, true)
		"shear_open":
			var opening := smoothstep(0.04, 0.45, p)
			var face := side * radius * 0.47 * opening
			var middle := start.lerp(end, 0.52)
			if opening > 0.025:
				_layer.draw_colored_polygon(PackedVector2Array([start, middle + face, end, middle - face]), Color("70469d", 0.61 * alpha))
			_layer.draw_polyline(PackedVector2Array([start, middle + face, end]), Color("acfff4", alpha), 2.8, true)
			_layer.draw_polyline(PackedVector2Array([start, middle - face, end]), Color("ebbcff", alpha * 0.83), 2.1, true)
			_layer.draw_line(start, end, Color("f1faff", alpha * 0.86), 2.0, true)
		"wind_shot_break", "crust_shot_split":
			var wind := style == "wind_shot_break"
			var growth := smoothstep(0.05, 0.88, p)
			var color := Color("d9fdf3") if wind else Color("ffe1a6")
			for sign_side in [-1.0, 1.0]:
				var flare := axis.rotated(float(sign_side) * (0.49 if wind else 1.04))
				var contact := start + flare * radius * 1.38 * growth
				var width := flare.orthogonal() * (3.6 - 2.2 * p)
				_layer.draw_colored_polygon(PackedVector2Array([contact + width, contact + flare * radius * 0.43, contact - width]),
					Color(color, alpha))
			_layer.draw_arc(start, lerpf(5.0, radius, growth), axis.angle() - 1.37, axis.angle() + 1.37, 16, Color(color, alpha * 0.78), 2.4, true)
		"cinder_release":
			var span := side * radius * sin(PI * p)
			_layer.draw_polyline(PackedVector2Array([start - span, start + span * 0.61, end]), Color("f46a2e", alpha * 0.73), 5.6, true)
			_layer.draw_line(start, end, Color("fff1ac", alpha), 2.2, true)
		"cinder_split":
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * 0.54)
				var ember := start + ray * (radius * (0.30 + p * (1.19 + float(i % 2) * 0.44)))
				_layer.draw_line(ember - ray * 7.0, ember, Color("ffa45f", alpha * 0.87), 2.4, true)
				_layer.draw_circle(ember, 2.6 - p, Color("fff1ac", alpha))
		"crust_sweep":
			var half := float(e["half_angle"])
			var angle := axis.angle()
			for i in 3:
				var outer := radius * (1.0 - float(i) * 0.17)
				var arc := smoothstep(0.0, 0.39 + 0.04 * float(i), p)
				var last := angle - half + maxf(0.035, 2.0 * half * arc)
				var path := PackedVector2Array()
				for n in 13:
					var heading := Vector2.from_angle(lerpf(angle - half, last, float(n) / 12.0))
					path.append(start + heading * (outer - float(n % 3) * 2.5))
				_layer.draw_polyline(path, Color("936249", 0.87 * alpha), 8.0 - float(i), true)
				_layer.draw_polyline(path, Color("f8ca8b", alpha), 2.1, true)
		"crust_impact":
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * 0.51)
				var at := start + ray * radius * (0.33 + p * 1.15) - Vector2.DOWN * sin(PI * p) * 9.0
				NatureShapes.rock_shard(_layer, at, (11.0 + float(i % 3) * 3.0) * alpha, 4.6, ray.x * 0.43, alpha)
			_layer.draw_line(start - side * radius * alpha, start + side * radius * alpha, Color("fff0c6", alpha), 2.1, true)
		"deep_tide_break":
			for i in 6:
				var ray := axis.rotated((float(i) - 2.5) * 0.29)
				var at := start + ray * radius * (0.34 + p) - Vector2.DOWN * sin(PI * p) * float(5 + i % 3 * 7)
				_layer.draw_line(at - ray * 6.0, at, Color("d7fafd", alpha * 0.85), 2.4, true)
		"deep_tide_slow":
			for i in 2:
				var angle := PI * float(i) + p * 3.2
				var r := radius * lerpf(1.18, 0.66, p)
				_layer.draw_arc(start, r, angle, angle + PI * 0.62, 20, Color("91deee", alpha), 2.7, true)
		"raikou_ground_surge":
			var point := start.lerp(end, smoothstep(0.0, 0.45, p))
			_draw_ground_bolt(start.lerp(point, smoothstep(0.24, 0.94, p)), point, radius * 0.38, 6, p, alpha)
		"raikou_ready_paws":
			_draw_ground_bolt(start - Vector2(8.0, 0.0), end - Vector2(4.0, 0.0), radius * 0.29, 4, p, 0.83 * alpha)
			_draw_ground_bolt(start + Vector2(10.0, 2.0), end + Vector2(10.0, 5.0), radius * 0.28, 4, p + 0.4, 0.76 * alpha)
		"raikou_strike":
			_draw_ground_bolt(start, end, radius * 0.48, 7, p, alpha)
			_layer.draw_line(end - side * radius * alpha, end + side * radius * alpha, Color("fff2b1", alpha * 0.89), 2.2, true)
		"raikou_brake":
			var tail := start.lerp(end, smoothstep(0.02, 0.84, p))
			_draw_ground_bolt(tail, end, radius * 0.44, 5, p, alpha)
		"gravity_release":
			var growth := smoothstep(0.02, 0.57, p)
			var ring := lerpf(9.0, radius, growth)
			_layer.draw_arc(start, ring, 0.0, TAU, 46, Color("a566d3", alpha * 0.53), 12.0, true)
			_layer.draw_arc(start, ring, 0.0, TAU, 46, Color("f2ccff", alpha * 0.94), 3.6, true)
			for i in 6:
				var angle := float(i) * PI / 3.0 + p * 0.56
				_layer.draw_arc(start, maxf(2.0, ring - 6.0), angle, angle + 0.51, 9, Color("d497fa", alpha), 3.2, true)
		"phoenix_brand":
			_layer.draw_arc(start, radius, 0.0, TAU, 50, Color("ffc372", 0.92 * alpha), 2.0, true)
			for i in 7:
				var ray := Vector2.UP.rotated((float(i) - 3.0) * 0.45)
				var root := start + ray * (radius * 0.19)
				var tip := start + ray * (radius * (0.52 + 0.39 * p))
				BodyShapes.draw_phoenix_feather_path(_layer, root, tip, radius * 0.11, Color("d66c38"), 0.81 * alpha)
		"phoenix_bloom":
			var spread := smoothstep(0.01, 0.69, p)
			var fire_palette := [Color("ed603b"), Color("f6a947"), Color("ffda8a"), Color("eb81ab"), Color("f4a85e")]
			for i in 9:
				var fan := (float(i) - 4.0) / 4.0
				var from := start + Vector2(radius * fan * 0.20, absf(fan) * radius * 0.17)
				var to := start + Vector2(radius * fan * (0.41 + spread * 0.58),
					-radius * (1.35 - absf(fan) * 0.47) * (0.26 + 0.74 * spread))
				BodyShapes.draw_phoenix_feather_path(_layer, from, to, radius * 0.15, fire_palette[i % fire_palette.size()], alpha * 0.91)
			_layer.draw_arc(start, radius, 0.0, TAU, 48, Color("ffba77", alpha * 0.83), 3.0, true)
		"phoenix_heal":
			for i in 4:
				var side_offset := radius * (float(i) - 1.5) * 0.67
				var foot := start.lerp(end, p) + Vector2(side_offset, -p * 22.0)
				BodyShapes.draw_phoenix_feather_path(_layer, foot, foot + Vector2(side_offset * 0.21, -14.0 - float(i % 2) * 6.0),
					4.0, Color("ffdb7a"), alpha)
		"electric_wing_split":
			for sign_side in [-1.0, 1.0]:
				var wing := side * float(sign_side) * radius
				var forward := axis * radius
				var reach := smoothstep(0.0, 0.36, p)
				var bolt := PackedVector2Array([start, start + (forward * 0.30 + wing * 0.34) * reach,
					start + (forward * 0.12 + wing * 0.48) * reach, start + (forward * 0.73 + wing) * reach])
				_layer.draw_polyline(bolt, Color("7ec7f4", alpha * 0.47), 10.0, true)
				_layer.draw_polyline(bolt, Color("d9f6ff", alpha), 3.0, true)
			_layer.draw_circle(start, 9.0 * (1.0 - p), Color("fff3ae", alpha))
		"entei_fire_jaw":
			var close := smoothstep(0.0, 0.60, p)
			for sign_side in [-1.0, 1.0]:
				var n := side * float(sign_side)
				var jaw := start + n * radius * lerpf(0.57, 0.17, close)
				var rear := jaw - axis * radius * 0.62
				var tip := jaw + axis * radius * 0.54 - n * 4.0
				_layer.draw_polyline(PackedVector2Array([rear, jaw - axis * radius * 0.24, tip]), Color("ff8d4c", alpha * 0.70), 7.3, true)
				for i in 3:
					var root := rear.lerp(tip, 0.28 + float(i) * 0.28)
					var tooth := root - n * radius * (0.29 - i * 0.046) + axis * 5.0
					_layer.draw_colored_polygon(PackedVector2Array([root - axis * 5.2, tooth, root + axis * 5.1]), Color("ffe2a9", alpha))
		"entei_payback":
			var edge := start.lerp(end, smoothstep(0.02, 0.38, p))
			for i in 5:
				var direction := axis.rotated((float(i) - 2.0) * 0.35)
				var tip := edge + direction * radius * (0.28 + 0.68 * p)
				var kink := edge.lerp(tip, 0.58) + direction.orthogonal() * (8.0 if i % 2 == 0 else -7.0)
				_layer.draw_polyline(PackedVector2Array([start, edge, kink, tip]), Color("ab491d", alpha * 0.83), 6.6, true)
				_layer.draw_polyline(PackedVector2Array([edge, kink, tip]), Color("ffd17c", alpha), 2.5, true)
		"wish_star_break":
			for i in 4:
				var ray := axis.rotated((float(i) - 1.5) * 0.93)
				var at := start.lerp(end, p) + ray * radius * (0.42 + p)
				_layer._draw_starburst(at, maxf(2.0, 7.0 * (1.0 - p)), 4, Color("fff3b7", alpha), 0.43)
		"clash_beam_break":
			var tip := start.lerp(end, smoothstep(0.0, 0.38, p))
			var behind := start.lerp(tip, smoothstep(0.19, 0.91, p))
			_layer.draw_line(behind, tip, Color(scene_color, alpha * 0.37), radius * 1.38, true)
			_layer.draw_line(behind, tip, Color(scene_color, alpha * 0.94), radius * 0.68, true)
			_layer.draw_line(behind, tip, Color("fff7df", alpha), radius * 0.27, true)
			if p >= 0.26:
				_layer.draw_arc(end, lerpf(7.0, radius * 1.32, p), axis.angle() - 1.5, axis.angle() + 1.5, 20,
					Color(scene_color, alpha), 3.6, true)
		"clash_blade_break":
			var cut := Vector2.RIGHT.rotated(axis.angle() + 0.99)
			var edge := end.lerp(start, p * 0.38)
			_layer.draw_colored_polygon(PackedVector2Array([edge - cut * radius, edge - cut * 9.0 - axis * 9.0,
				edge + cut * radius, edge + axis * 9.0]), Color(scene_color, alpha * 0.70))
			_layer.draw_line(edge - cut * radius, edge + cut * radius, Color("fff1c1", alpha), 3.1, true)
		"clash_victory":
			for i in 3:
				var offset := Vector2(float(i - 1) * radius, -p * (30.0 + float(i % 2) * 13.0))
				var foot := start + offset
				_layer.draw_line(foot, foot + Vector2.UP * (12.0 + float(i % 2) * 8.0), Color("ffe59b", alpha * 0.83), 2.5, true)
			_layer.draw_arc(end, radius * (0.72 + p * 0.50), 0.0, PI, 22, Color("ffe59b", alpha * 0.86), 2.1, true)
		"rescue_wings_open", "rescue_wings_fold":
			var closing := style == "rescue_wings_fold"
			var beat := smoothstep(0.0, 0.77, p)
			var spread := lerpf(1.0, 0.22, beat) if closing else lerpf(0.61, 1.08, beat)
			BodyShapes.draw_rescue_wings(_layer, start, radius, spread, alpha * 0.91, false)
			_layer.draw_arc(start, radius * lerpf(0.84, 1.0, beat), 0.0, TAU, 46, Color("ffd0d4", alpha * 0.74), 2.1, true)
		"rescue_feather":
			for i in 3:
				var travel := smoothstep(0.02 + float(i) * 0.12, 0.78 + float(i) * 0.07, p)
				var sway := (float(i) - 1.0) * radius * 0.54 * sin(travel * PI)
				var at := start.lerp(end, travel) + Vector2(sway, -sin(travel * PI) * (22.0 + 5.0 * float(i)))
				GlyphShapes.draw_orbit_item(_layer, "leaf", at, -1.3 + 0.3 * float(i), 9.0, Color("fff3cb", alpha))
		"compression_fold":
			var squeeze := smoothstep(0.0, 0.87, p)
			for i in 8:
				var ray := Vector2.from_angle(TAU * float(i) / 8.0)
				var tip := start + ray * radius * lerpf(0.90, 0.09, squeeze)
				var shoulder := tip + ray * radius * 0.25
				var edge := ray.orthogonal() * lerpf(8.0, 1.6, squeeze)
				_layer.draw_polyline(PackedVector2Array([shoulder + edge, tip, shoulder - edge]), Color("dcbcff", alpha), 2.6, true)
			if p > 0.45:
				_layer.draw_circle(start, 10.0 * (1.0 - p), Color("fff1ff", alpha), true)
		"crosswind_turn", "beam_glass_break":
			var cold := style == "beam_glass_break"
			var scatter := smoothstep(0.0, 0.90, p)
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * (0.59 if cold else 0.22))
				var at := start + ray * radius * scatter
				var edge := ray.orthogonal()
				var tip := at + ray * (8.0 if cold else 13.0)
				_layer.draw_colored_polygon(PackedVector2Array([at + edge * 3.0, tip, at - edge * 2.1]),
					Color("bedcff" if cold else "ffe6aa", alpha))
		"dive_impact":
			var expand := smoothstep(0.0, 0.77, p)
			for flank in [-1.0, 1.0]:
				var wing := side * float(flank)
				var edge := start + wing * radius * expand * 0.94
				_layer.draw_polyline(PackedVector2Array([start - axis * radius * expand * 0.41, edge, edge - axis * radius * 0.48]),
					Color("edb7ff", alpha), 4.0, true)
			if p > 0.05:
				_layer.draw_arc(start, radius * expand, 0.0, TAU, 36, Color("fad1fc", alpha * 0.8), 2.5, true)
		"thunderbank_contact":
			var rim := lerpf(3.0, radius, smoothstep(0.0, 0.7, p))
			_layer.draw_line(start - side * rim, start + side * rim, Color("fff3aa", 0.86 * alpha), 2.8, true)
			_layer.draw_line(start, start + axis * rim * 1.25, Color("d4f4ff", alpha * 0.81), 3.1, true)
			for i in 3:
				var ray := axis.rotated(float(i - 1) * 0.75)
				var mid := start + ray * rim * 0.53 - ray.orthogonal() * 3.2
				_layer.draw_polyline(PackedVector2Array([start, mid, start + ray * rim]), Color("c0ebff", alpha), 1.7, true)
		"time_seed_bloom":
			EnergyShapes.draw_time_roots(_layer, start, radius, 0.85 + 0.15 * smoothstep(0.0, 0.8, p), Vector2.UP, alpha)
			_layer.draw_arc(start, radius, 0.0, TAU, 36, Color("dbffa8", alpha * 0.86), 2.6, true)
		"shell_release":
			for i in 4:
				var outward := Vector2.from_angle(-PI * 0.25 + float(i) * PI * 0.5)
				var shard := start + outward * radius * lerpf(0.98, 1.65, p)
				var rim := outward.orthogonal() * radius * (0.21 - 0.12 * p)
				_layer.draw_polyline(PackedVector2Array([shard - rim, shard + outward * radius * 0.14, shard + rim]),
					Color("b5e3ff", alpha * 0.84), 2.7, true)
		"ground_whiteout_hit":
			for i in 5:
				var y := radius * (float(i) - 2.0) * 0.31
				var limit := sqrt(radius * radius - y * y) * 0.94
				var front := start + Vector2(lerpf(-limit, limit, smoothstep(0.0, 0.88, p)), y)
				var tail := start + Vector2(maxf(-limit, front.x - start.x - radius * 0.42), y + 2.0)
				_layer.draw_line(tail, front, Color(scene_color, alpha * 0.45), 9.0, true)
				_layer.draw_line(tail.lerp(front, 0.45), front, Color(scene_color, alpha * 0.92), 2.0, true)
		"whiteout_icefall":
			for i in 4:
				var aim := Vector2.from_angle(float(i) * PI * 0.5 + 0.4)
				var front := start + aim * radius * lerpf(0.14, 1.0, p) - Vector2(0, sin(PI * p) * 7.0)
				var end_tip := front + aim * radius * 0.43 - Vector2(0, 5.0)
				_layer.draw_colored_polygon(PackedVector2Array([front + aim.orthogonal() * 2.5, end_tip, front - aim.orthogonal() * 2.5]),
					Color("c1e9ff", alpha))
		"latios_slice":
			var front := start.lerp(end, smoothstep(0.0, 0.24, p))
			var length := start.distance_to(front)
			var root := start + axis * length * smoothstep(0.21, 0.93, p)
			var edge := side * radius * 0.47 * alpha
			if root.distance_squared_to(front) > 1.0:
				_layer.draw_colored_polygon(PackedVector2Array([root - edge, front, root + edge]), Color("4eaeec", alpha * 0.66))
				_layer.draw_line(root, front, Color("edfcff", alpha), 2.4, true)
		"latios_cut":
			for sign_side in [-1.0, 1.0]:
				var heading := axis.rotated(sign_side * 0.72)
				var shard := start + heading * (p * 39.0)
				_layer.draw_line(shard, shard + heading * (19.0 - p * 8.0), Color("c9f5ff", alpha), 3.2, true)
			_layer.draw_arc(start, 4.0 + radius * p, 0.0, TAU, 18, Color("76c4f8", 0.70 * alpha), 2.0, true)
		"rain_band":
			var length := start.distance_to(end)
			var span := side * radius * 0.5
			_layer.draw_colored_polygon(PackedVector2Array([start - span, end - span, end + span, start + span]),
				Color("1d5c7b", alpha * 0.34))
			for bank in [-1.0, 1.0]:
				var edge := span * float(bank)
				_layer.draw_line(start + edge, end + edge, Color("8adff5", alpha * 0.63), 2.5, true)
			for i in 28:
				var run := (floorf(float(i) * 0.5) + 0.5) / 14.0
				var lateral := sin(float(i) * 2.4) * radius * 0.41
				var feet := start + axis * length * run + side * lateral
				var phase := fposmod(p * 1.7 + float(i % 5) / 5.0, 1.0)
				var top := feet - Vector2(15.0, 105.0) * (1.0 - phase)
				_layer.draw_line(top, top + Vector2(5, 31) * minf(1.0, (1.0 - phase) * 6.0),
					Color("c2edff", alpha * (0.92 if i % 2 == 0 else 0.60)), 2.7 if i % 2 == 0 else 1.4, true)
				if i % 3 == 0:
					_layer.draw_arc(feet, 4.0 + phase * 9.0, PI * 0.12, PI * 0.88, 10, Color("90ebff", alpha * (1.0 - phase)), 1.9, true)
		"wishfall_shard":
			var expand := smoothstep(0.0, 0.8, p)
			var tip := start + Vector2(0, -7.0) * (1.0 - expand)
			GlyphShapes.draw_starburst(_layer, tip, radius * (0.44 + 0.33 * expand), 5, Color("fff3b8", alpha), 0.32)
			_layer.draw_arc(start, radius * (0.28 + expand * 0.7), 0.0, TAU, 22, Color("eac188", alpha * 0.63), 1.6, true)
		"wishfall_burst":
			var expand := smoothstep(0.0, 0.76, p)
			_layer.draw_circle(start, radius * (0.42 + expand * 0.52), Color("524059", 0.32 * alpha), true)
			_layer.draw_arc(start, radius * lerpf(0.50, 1.0, expand), 0.0, TAU, 32, Color("ffe9a6", alpha), 2.3, true)
			if radius > 30.0:
				GlyphShapes.draw_starburst(_layer, start - Vector2(0, 18.0 * p), radius * (0.63 - 0.17 * p), 5, Color("fff0a3", alpha), 0.46)
			for i in 6:
				var direction := Vector2.from_angle(float(i) * TAU / 6.0 + 0.16)
				var chip := start + direction * radius * (0.26 + 0.61 * expand) - Vector2(0, 12.0 * sin(p * PI))
				GlyphShapes.draw_starburst(_layer, chip, 6.0 - p * 2.0, 4, Color("ffebbc", alpha), 0.36)
		"wish_heal":
			for i in 4:
				var angle := float(i) * TAU / 4.0 + p * 4.0
				var point := start.lerp(end, p) + Vector2(cos(angle) * radius * 0.75, sin(angle) * radius * 0.25)
				GlyphShapes.draw_starburst(_layer, point, 6.5, 4, Color("d9ffa9", alpha), 0.40)
		"jab_trail", "pierce_trail", "steel_gust":
			var takeoff := smoothstep(0.0, 0.46, p)
			var fade := 1.0 - smoothstep(0.42, 1.0, p)
			var tip := start.lerp(end, takeoff)
			var tail := start.lerp(tip, smoothstep(0.21, 0.95, p))
			if style == "jab_trail":
				_layer.draw_line(tail, tip, Color(scene_color, alpha * fade * 0.68), radius * 0.43, true)
				_draw_action_fist(tip, axis, radius * 0.61, scene_color.lightened(0.44), alpha)
			elif style == "steel_gust":
				for i in 3:
					var offset := side * (float(i) - 1.0) * radius * 0.40
					var point := tip + offset
					_layer.draw_polyline(PackedVector2Array([tail + offset * 0.71, point - axis * radius * 0.45, point]),
						Color("d0efff", alpha * fade), 2.9, true)
			else:
				var base := tip - axis * clampf(tail.distance_to(tip), 4.0, radius)
				var breadth := side * radius * 0.21
				_layer.draw_colored_polygon(PackedVector2Array([base + breadth, tip + axis * 6.0, base - breadth]),
					Color(scene_color.lightened(0.52), alpha * fade))
				_layer.draw_line(tail, tip, Color("fff6ce", alpha), 2.7, true)
		"icicle_fall":
			for i in 3:
				var lateral := (float(i) - 1.0) * radius * 0.44
				var fall := smoothstep(0.0, 0.37, clampf(p - float(i % 2) * 0.04, 0.0, 1.0))
				var foot := start + side * lateral + axis * (radius * 0.10 * (-1.0 if i == 1 else 1.0))
				var tip := foot - Vector2(0.0, radius * 1.8 * (1.0 - fall))
				var ridge := tip - Vector2(0.0, radius * 0.49)
				_layer.draw_colored_polygon(PackedVector2Array([tip, ridge - Vector2(radius * 0.13, 0.0), ridge + Vector2(0, -radius * 0.27),
					ridge + Vector2(radius * 0.15, 0.0)]), Color("98e9ff", alpha))
				_layer.draw_line(tip, ridge, Color("f5ffff", alpha), 2.6, true)
			if p > 0.32:
				_layer.draw_arc(start, radius * smoothstep(0.32, 0.8, p), 0.0, TAU, 34, Color("c9f3ff", alpha), 3.0, true)
		"prism_crush", "shadow_implode":
			var shadow := style == "shadow_implode"
			var fade := 1.0 - smoothstep(0.52, 0.98, p)
			var in_color := Color("c6a1ff") if shadow else Color("fff1ff")
			var collapse := smoothstep(0.0, 0.40, p)
			for i in (5 if shadow else 6):
				var angle := float(i) * TAU / (5.0 if shadow else 6.0) + 0.42
				var heading := Vector2.from_angle(angle)
				var at := start + heading * radius * (1.0 - collapse)
				var edge := at + heading.orthogonal() * radius * 0.14
				_layer.draw_line(edge, at - heading * radius * (0.39 if shadow else 0.23), Color(in_color, alpha * fade), 3.1, true)
				if not shadow:
					_layer.draw_line(edge, at + heading * radius * 0.12, Color(scene_color, alpha * fade), 4.1, true)
			if p >= 0.26:
				_layer.draw_arc(start, radius * smoothstep(0.23, 0.78, p), 0.0, TAU, 40, Color(in_color, alpha), 4.5 if shadow else 2.6, true)
		"hammer_fist", "tandem_fists", "boxing_line", "rage_rebound":
			var extent := (0.74 if style == "hammer_fist" else 0.51) * radius
			var angle := Vector2.DOWN if style == "hammer_fist" else axis
			var progress := smoothstep(0.0, 0.42, p)
			var at := start - angle * extent * 1.9 * (1.0 - progress) - Vector2(0.0, 13.0)
			var light := Color("ffb2fb") if style == "rage_rebound" else Color("fff0c2")
			_layer.draw_line(at - angle * extent * (1.0 - progress), at, Color(light, alpha * 0.55), extent * 0.74, true)
			_draw_action_fist(at, angle, extent, light, alpha)
			if p >= 0.29:
				_layer.draw_arc(start, radius * smoothstep(0.29, 0.87, p), 0.0, TAU, 36, Color(scene_color.lightened(0.48), alpha), 2.8, true)
		"water_whirlpool":
			var pull := smoothstep(0.14, 0.94, p)
			NatureShapes.draw_whirlpool(_layer, start, radius * lerpf(1.0, 0.88, pull), p * 1.8, alpha)
			for i in _layer._scaled(7):
				var ray := Vector2.from_angle(float(i) * 2.399 + pull * 1.12)
				var crest := start + ray * radius * lerpf(0.92, 0.22, pull)
				_layer.draw_line(crest + ray * 18.0, crest, Color("c2f6ff", alpha * 0.77), 2.7, true)
		"tail_crash":
			var half := start.distance_to(end) / maxf(1.0, radius)
			var tide := smoothstep(0.0, 0.57, p)
			BodyShapes.draw_tail_arc(_layer, start, axis, radius * lerpf(0.87, 1.04, tide), half, 1.0, alpha * 0.93, true)
			for i in 12:
				var along := float(i) / 11.0
				var outward := axis.rotated(lerpf(-half, half, along))
				var water := start + outward * radius * lerpf(0.78, 1.09, tide)
				water.y -= sin(PI * clampf(p * 1.3, 0.0, 1.0)) * (12.0 + float(i % 4) * 5.0)
				_layer.draw_line(water - outward * (5.0 + i % 3 * 2.0), water, Color("c8fbff", alpha), 3.5, true)
		"stone_teeth":
			for i in 5:
				var lane := float(i) - 2.0
				var foot := start + axis * radius * lane * 0.20 + side * (float(i % 2) - 0.5) * radius * 0.75
				var rise := smoothstep(float(i) * 0.026, 0.22 + float(i) * 0.026, p)
				NatureShapes.rock_shard(_layer, foot, radius * (1.32 + float(i % 3) * 0.24) * rise, radius * 0.31, lane * 0.14, alpha)
		"earth_heave":
			_layer.draw_circle(start, radius * lerpf(0.68, 1.0, p), Color("b77c52", alpha * 0.22))
			for i in 9:
				var dir := Vector2.from_angle(TAU * float(i) / 9.0)
				var base := start + dir * radius * (0.62 + 0.32 * p)
				var chip := base + Vector2(0, -sin(PI * p) * (18.0 + 10.0 * float(i % 3)))
				NatureShapes.rock_shard(_layer, chip, 11.0 + i % 4 * 3.0, 9.0, dir.x * 0.65, alpha)
			NatureShapes.ground_faults(_layer, start, radius, 0.0, alpha)
		"sludge_crest", "heat_front":
			for i in 7:
				var spray := axis.rotated(-1.0 + float(i) / 3.0)
				var foot := start + spray * (7.0 + p * 44.0)
				var height := sin(PI * p) * (10.0 + float(i % 3) * 10.0)
				if style == "sludge_crest":
					_layer.draw_circle(foot - Vector2(0, height), lerpf(6.0, 2.0, p), Color("c27afa", alpha), true)
				else:
					EnergyShapes.ci_flame(_layer, foot, (Vector2.UP + spray * 0.55).normalized(), height, alpha)
		"sacred_feather":
			_layer.draw_arc(start, radius * lerpf(0.15, 1.0, smoothstep(0.0, 0.64, p)), 0, TAU, 42, Color("ffdd87", alpha * 0.76), 3.0, true)
			for i in 9:
				var ray := Vector2.from_angle(TAU * float(i) / 9.0)
				var foot := start + ray * radius * (0.22 + 0.62 * p)
				var flame := sin(PI * clampf(p * 0.91 + 0.12, 0.0, 1.0)) * (23.0 + float(i % 3) * 12.0)
				EnergyShapes.ci_flame(_layer, foot, (Vector2.UP + ray * 0.27).normalized(), flame, alpha)
		"psychic_lift":
			var spread := smoothstep(0.0, 0.5, p)
			var ground := radius * lerpf(0.27, 1.0, spread)
			_layer.draw_arc(start, ground, 0, TAU, 44, Color("e296ff", alpha * 0.83), lerpf(7.0, 1.5, p), true)
			for i in 9:
				var ray := Vector2.from_angle(TAU * float(i) / 9.0)
				var foot := start + ray * ground * (0.65 + 0.2 * float(i % 2))
				_layer.draw_line(foot, foot - Vector2(0, (1.0 - p) * 36.0), Color("ffe6ff", alpha), 2.8, true)
		"voice_pressure":
			var ring := radius * lerpf(0.78, 1.04, smoothstep(0.0, 0.70, p))
			_layer.draw_arc(start, ring, 0, TAU, 42, Color("f9d193", alpha * 0.82), 3.5, true)
			_layer.draw_arc(start - Vector2(0, 17), ring * 0.92, axis.angle() - 1.0, axis.angle() + 1.0, 24, Color("fff0c7", alpha), 5.0, true)
			_layer.draw_arc(start - Vector2(0, 24), ring * 0.73, axis.angle() - 0.82, axis.angle() + 0.82, 20, Color("f1bf68", alpha * 0.72), 2.5, true)
		"sunlight":
			var radius_now := radius * smoothstep(0.0, 0.78, p)
			_layer.draw_arc(start, radius_now, 0, TAU, 48, Color("d8f38a", alpha * 0.78), 3.0, true)
			for i in 7:
				var ray := Vector2.from_angle(TAU * float(i) / 7.0)
				var cross := start + ray * radius * (0.35 + 0.53 * p) - Vector2(0, 11 + p * 22.0)
				var size := 3.0 + (1.0 - p) * 3.0
				_layer.draw_line(cross - Vector2.RIGHT * size, cross + Vector2.RIGHT * size, Color("c9ffb0", alpha), 2.6, true)
				_layer.draw_line(cross - Vector2.DOWN * size, cross + Vector2.DOWN * size, Color("c9ffb0", alpha), 2.6, true)
		"coin_scatter":
			for i in 5:
				var dir := axis.rotated(-1.52 + 0.76 * float(i))
				var ground := start + dir * (14.0 + i % 3 * 9.0) * smoothstep(0.0, 0.76, p)
				var arc := sin(TAU * (0.33 + float(i % 3) * 0.14) * p)
				var lift := absf(arc) * (1.0 - p) * (28.0 + float(i % 3) * 13.0)
				GlyphShapes.draw_coin(_layer, ground - Vector2(0, lift + 2.0), 6.7, p * 24.0 + float(i), alpha)
		"bullet_claw":
			var fore := start + axis * lerpf(-20.0, 12.0, smoothstep(0.0, 0.38, p))
			for sign_side in [-1.0, 1.0]:
				var tine: Vector2 = side * float(sign_side)
				var jaw := PackedVector2Array([fore - axis * 22.0 + tine * 9.0, fore - axis * 9.0 + tine * 17.0,
					fore + axis * 13.0 + tine * (5.0 + 10.0 * p), fore + axis * 3.0 + tine * 3.0])
				_layer.draw_colored_polygon(jaw, Color("c72c3f", alpha))
				_layer.draw_polyline(jaw, Color("ffe7cd", alpha), 3.0, true)
			_layer.draw_line(fore - axis * 4.0, fore + axis * 25.0, Color("fffdf1", alpha), 4.3, true)

		"eruption_column":
			var jet := smoothstep(0.0, 0.25, p)
			var spread := smoothstep(0.08, 0.83, p)
			_layer.draw_set_transform(start, 0.0, Vector2(1, 0.66))
			_layer.draw_circle(Vector2.ZERO, radius * (0.35 + 0.62 * spread), Color("db4b25", alpha * 0.4))
			_layer.draw_arc(Vector2.ZERO, radius * (0.24 + 0.76 * spread), 0.0, TAU, 24, Color("ffd47f", alpha * 0.85), 3.0, true)
			_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
			for i in 5:
				var lateral := (float(i) - 2.0) * radius * 0.24
				var foot := start + Vector2(lateral, absf(lateral) * 0.15)
				var up := Vector2(lateral / radius * 0.48, -1).normalized()
				var height := start.distance_to(end) * (1.0 - absf(lateral) / radius * 0.70) * jet
				EnergyShapes.ci_flame(_layer, foot, up, height * (0.5 + 0.5 * alpha), alpha * 0.87)
			for i in _layer._scaled(12):
				var speed := 0.36 + 0.13 * float(i % 5)
				var at := start + Vector2(sin(float(i) * 2.4) * radius * spread, -radius * 3.2 * spread * speed)
				_layer.draw_circle(at, 1.5 + float(i % 3), Color("ffdfa3", alpha * 0.88), true)
		"flare_windup":
			var charge := smoothstep(0.0, 0.78, p)
			for k in 4:
				var foot := start - axis * (11.0 + float(k) * 8.0) + side * sin(float(k) * 2.0) * 15.0
				var flicker := 0.80 + 0.20 * sin(p * 25.0 + float(k) * 3.0)
				EnergyShapes.ci_flame(_layer, foot, (Vector2.UP - axis * 0.27).normalized(), radius * charge * flicker, alpha * 0.84)
		"flare_contact":
			for i in 7:
				var ray := axis.rotated((float(i) - 3.0) * 0.30)
				var at := start + ray * radius * (0.30 + p * 1.45)
				at.y -= sin(PI * p) * (17.0 + float(i % 3) * 7.0)
				_layer.draw_line(at - ray * 13.0, at, Color("ff9e41", alpha), 4.0, true)
				_layer.draw_circle(at, 2.6, Color("fff2af", alpha), true)
		"electric_cannon":
			var charge := smoothstep(0.0, 0.84, p)
			var hub := start + axis * 15.0
			_layer.draw_circle(hub, radius * (0.16 + 0.35 * charge), Color("ed9a28", 0.31 + 0.28 * charge), true)
			_layer.draw_circle(hub, radius * (0.05 + 0.19 * charge), Color("fff5b7", 0.94), true)
			for i in 5:
				var angle := TAU * float(i) / 5.0 + p * 7.5
				var direction := Vector2.from_angle(angle)
				var point := hub + direction * radius * lerpf(0.99, 0.27, charge)
				_layer.draw_polyline(PackedVector2Array([point, point.lerp(hub, 0.48) + direction.orthogonal() * 5.0, hub]),
					Color("ffe380", 0.84), 2.4, true)
		"sky_bolt":
			var travel := smoothstep(0.0, 0.15, p)
			var tip := end.lerp(start, travel)
			for branch in 3:
				var points := PackedVector2Array()
				for i in 7:
					var height := float(i) / 6.0
					var offset := sin(float(i) * 2.4 + branch * 1.7) * sin(PI * height) * (10.0 + branch * 9.0)
					points.append(end.lerp(tip, height) + Vector2(offset, 0))
				_layer.draw_polyline(points, Color("ffc133", alpha * 0.64), 10.0 - float(branch) * 2.5, true)
				_layer.draw_polyline(points, Color("fff3ba", alpha * (1.0 if branch == 0 else 0.66)), 3.8, true)
			if travel >= 0.99:
				_layer.draw_circle(start, radius * 0.35, Color("ffc54c", alpha * 0.31), true)
				_layer.draw_arc(start, radius * lerpf(0.15, 0.97, p), 0.0, TAU, 32, Color("ffe78c", alpha * 0.75), 3.0, true)
		"venom_splash":
			var spread := smoothstep(0.02, 0.78, p)
			_layer.draw_circle(start, radius * (0.21 + 0.66 * spread), Color("5c246a", alpha * 0.31), true)
			for i in _layer._scaled(13):
				var direction := Vector2.from_angle(float(i) * 2.399)
				var position := start + direction * radius * spread * (0.46 + float(i % 5) * 0.11)
				position.y -= sin(PI * spread) * (13.0 + float(i % 4) * 9.0)
				_layer.draw_line(position - direction * 11.0, position, Color("a141b8", alpha * 0.76), 5.0, true)
				_layer.draw_circle(position, 2.8 + float(i % 3), Color("e68af8", alpha), true)
		"roar":
			var travel := smoothstep(0.0, 0.85, p)
			var front := start.lerp(end, travel)
			var wavefront := PackedVector2Array()
			var width := radius * lerpf(0.12, 0.48, travel)
			for i in 17:
				var across := float(i) / 8.0 - 1.0
				var teeth := sin(float(i) * 2.9) * 3.0 * (1.0 - absf(across))
				wavefront.append(front + side * across * width - axis * (16.0 * across * across + teeth))
			_layer.draw_polyline(wavefront, Color("401f4f", alpha * 0.86), 15.0, true)
			_layer.draw_polyline(wavefront, Color("cf91e2", alpha * 0.91), 3.25, true)
			for i in _layer._scaled(7):
				var tail := wavefront[mini(i * 2 + 2, 16)]
				_layer.draw_line(tail - axis * (11.0 + float(i % 3) * 5.0), tail, Color("856196", alpha * 0.64), 2.8, true)
		"body_impact":
			var travel := smoothstep(0.0, 1.0, p)
			_layer.draw_set_transform(start, 0.0, Vector2(1.0, 0.52))
			_layer.draw_arc(Vector2.ZERO, radius * (0.18 + travel), 0.0, TAU, 34, Color("fff1c1", alpha * 0.81), 7.0, true)
			_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
			for i in _layer._scaled(10):
				var direction := Vector2.from_angle(float(i) * 2.399)
				var dust := start + direction * radius * travel - Vector2(0, sin(p * PI) * (10.0 + float(i % 4) * 8.0))
				_layer.draw_circle(dust, 3.0 + float(i % 5), Color("c7986f", alpha * 0.75), true)
		"dragon_claw":
			var reveal := smoothstep(0.0, 0.31, p)
			var root := start + axis * 24.0
			var spirit := (1.0 - smoothstep(0.23, 0.65, p)) * alpha
			_draw_dragon_head(root - side * 33.0 + axis * (12.0 * reveal), axis, 29.0, Color("a77cff"), spirit * 0.84)
			for i in 3:
				var lateral := side * (float(i) - 1.0) * 22.0
				var heel := root + lateral - axis * 15.0
				var tip := heel.lerp(end + lateral * 0.74 + side * 26.0, reveal)
				if heel.distance_squared_to(tip) < 4.0:
					continue
				var middle := heel.lerp(tip, 0.56) + side * 13.0
				_layer.draw_colored_polygon(PackedVector2Array([heel, middle - side * 11.0, tip, middle + side * 6.0]), Color("8660ea", alpha))
				_layer.draw_polyline(PackedVector2Array([heel, middle, tip]), Color("fff0ff", alpha), 3.7, true)
		"dazzle_fringe":
			var reveal := smoothstep(0.0, 0.44, p)
			for i in _layer._scaled(9):
				var direction := axis.rotated(deg_to_rad(96.0) * (float(i) / 8.0 - 0.5))
				var at := start + direction * radius * reveal * (0.68 + float(i % 3) * 0.14)
				_layer.draw_line(start + direction * radius * reveal * 0.31, at, Color("ef9cd2", alpha * 0.65), 4.8, true)
				GlyphShapes.draw_starburst(_layer, at, 8.0 + float(i % 3) * 2.5, 4, Color("fff4e7", alpha), 0.30)
		"waterfall_rush", "water_jet_rush":
			var travel := smoothstep(0.0, 0.68, p)
			var at := start.lerp(end, travel)
			if style == "waterfall_rush":
				NatureShapes.draw_water_wall(_layer, at, axis, 45.0, p, alpha * 0.92, 0.55 + 0.62 * sin(PI * travel))
				NatureShapes.draw_pressure_stream(_layer, at + Vector2(0, 21), at - Vector2(0, 47) + axis * 14.0, 42.0, p, alpha * 0.76)
			else:
				NatureShapes.draw_pressure_stream(_layer, at - axis * 63.0, at + axis * 27.0, 45.0, p, alpha)
			for i in _layer._scaled(9):
				var drop := at - axis * float(i) * travel * 6.0 + side * sin(float(i) * 2.4) * (12.0 + travel * 28.0)
				drop.y -= sin(PI * travel) * float(i % 4) * 7.0
				_layer.draw_circle(drop, 2.5 + float(i % 3), Color("d5fdff", alpha * 0.79), true)
		"dragon_breath":
			var beam_end := start.lerp(end, smoothstep(0.0, 0.22, p))
			var tint: Color = e["color"].lerp(Color("9073ed"), 0.65)
			var head_scale := clampf(radius * 0.62, 12.0, 23.0)
			_layer.draw_line(start, beam_end, Color(tint, alpha * 0.46), radius * 0.84, true)
			_layer.draw_line(start, beam_end, Color(tint.lightened(0.72), alpha), radius * 0.28, true)
			_layer.draw_line(start, beam_end, Color("f9edff", alpha * 0.95), radius * 0.09, true)
			_draw_dragon_head(start, axis, head_scale, tint, alpha)
		"wake_gather":
			var rise := smoothstep(0.0, 0.72, p)
			var at := start.lerp(end, rise * 0.35)
			NatureShapes.draw_water_wall(_layer, at, axis, radius * lerpf(0.44, 1.0, rise), p, rise * minf(1.0, alpha * 2.2), rise * 0.52)
		"wake_break":
			var fall := smoothstep(0.0, 0.76, p)
			var at := start + axis * lerpf(0.0, 13.0, fall)
			NatureShapes.draw_water_wall(_layer, at, axis, radius * lerpf(0.90, 1.42, fall), p, alpha * (1.0 - 0.43 * fall), 1.0 - 0.85 * fall)
			for i in _layer._scaled(11):
				var across := sin(float(i) * 2.4) * radius * (0.28 + 0.84 * fall)
				var lift := sin(PI * smoothstep(0.0, 1.0, p)) * (9.0 + float(i % 4) * 10.0)
				var point := at + side * across + axis * (18.0 + 21.0 * sin(float(i))) * fall - Vector2(0, lift)
				_layer.draw_circle(point, 2.0 + float(i % 3), Color("e1fbff", alpha * 0.84), true)
			if fall > 0.12:
				_layer.draw_set_transform(at, 0.0, Vector2(1.0, 0.50))
				_layer.draw_arc(Vector2.ZERO, radius * (0.58 + 0.9 * fall), 0.0, TAU, 30, Color("c5f3f2", alpha * 0.65), 3.0, true)
				_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
		"flame_dash":
			for i in 8:
				var beat := float(i) / 7.0
				var q := start + axis * (beat * 66.0 - 15.0) + side * sin(float(i) * 2.1) * 11.0
				var height := (13.0 + 22.0 * (1.0 - beat)) * sin(PI * clampf(p + 0.19, 0.0, 1.0))
				EnergyShapes.ci_flame(_layer, q, Vector2(0.22 + axis.x * 0.35, -1.0).normalized(), height, alpha)
		"wing_dash":
			for sign_x in [-1.0, 1.0]:
				var wing: Vector2 = side * float(sign_x)
				var root := start - axis * p * 27.0
				var edge := root + wing * (40.0 + 18.0 * p) - axis * 35.0 - Vector2(0, 12)
				_layer.draw_colored_polygon(PackedVector2Array([root, root + wing * 25.0 - Vector2(0, 24), edge,
					root + wing * 31.0 - axis * 31.0, root + wing * 20.0 - axis * 42.0]), Color("9ef5f0", alpha * 0.74))
				_layer.draw_line(root, edge, Color("f1ffff", alpha), 3.6, true)
		"water_dash":
			var crest := start.lerp(end, smoothstep(0.0, 0.72, p))
			NatureShapes.draw_water_wall(_layer, crest, axis, radius * 0.64, p * 0.75, alpha)
		"stone_barricade":
			var lift := lerpf(0.70, 1.0, smoothstep(0.0, 0.22, p))
			for i in range(-2, 3):
				var across := float(i) * radius * 0.25
				var base := start + axis * radius * (0.74 - 0.053 * absf(float(i))) + side * across
				NatureShapes.rock_shard(_layer, base, (25.0 + 4.0 * float(i % 2)) * lift, 11.0, float(i) * 0.12, alpha)
		"ridge_contact":
			NatureShapes.rock_shard(_layer, start, 26.0 * (1.0 - 0.53 * p), 13.0, axis.x * 0.23, alpha)
			for i in 5:
				var ray := Vector2.from_angle(float(i) * TAU / 5.0)
				var chunk := start + ray * (7.0 + 24.0 * p) - Vector2(0.0, 3.0 + sin(p * PI) * (14.0 + 5.0 * float(i % 2)))
				_layer.draw_circle(chunk, 3.4 - p, Color("efc79d", alpha), true)
			_layer.draw_arc(start - Vector2(0.0, 17.0), radius * (0.65 + p), axis.angle() - 0.9,
				axis.angle() + 0.9, 16, Color("fff1c9", alpha), 3.0, true)
		"belly_rebound":
			for i in 2:
				var phase := clampf(p * 1.24 - float(i) * 0.14, 0.0, 1.0)
				var expand := smoothstep(0.0, 0.83, phase)
				var ripple := start.lerp(end, expand * 0.76)
				var reach := lerpf(radius * 0.55, radius * (1.66 - float(i) * 0.35), expand)
				_layer.draw_arc(ripple, reach, axis.angle() - 0.96, axis.angle() + 0.96, 20,
					Color("fff0c2" if i == 0 else "e1a965", alpha * (1.0 - phase)), 4.0 - float(i), true)
		"paws_stomp":
			BodyShapes.draw_stomp_paw(_layer, start - Vector2(0.0, 4.0), axis, 19.0, alpha * (1.0 - smoothstep(0.08, 0.51, p)))
			var travel := smoothstep(0.0, 0.81, p)
			NatureShapes.draw_radial_fissures(_layer, start, radius * travel, axis.angle(), alpha * 0.81)
			_layer.draw_arc(start, maxf(1.0, radius * travel), 0.0, TAU, 38, Color("e9c696", 0.74 * alpha), 2.9, true)
		"downward_hammer":
			var strength := 1.0 - smoothstep(0.19, 0.51, p)
			for i in 3:
				var lane := side * (float(i) - 1.0) * 9.0
				_layer.draw_line(start + lane - Vector2(0.0, 43.0), start + lane - Vector2(0.0, 10.0),
					Color("ffedce", alpha * strength), 3.0 - float(i % 2), true)
			BodyShapes.draw_hammer_fist(_layer, start - Vector2(0.0, 10.0), axis, radius * 0.60, alpha * strength)
			NatureShapes.draw_radial_fissures(_layer, start, radius * smoothstep(0.0, 0.72, p), axis.angle() + 0.4, alpha)
		"rock_lob_land":
			var spread := smoothstep(0.0, 0.7, p)
			var front := maxf(0.1, lerpf(radius * 0.25, radius, spread))
			_layer.draw_arc(start, front, 0.0, TAU, 32, Color("ffe0a7", 0.77 * alpha), 2.8, true)
			for i in 7:
				var ray := Vector2.from_angle(float(i) * TAU / 7.0)
				var point := start + ray * radius * (0.12 + 0.72 * spread) - Vector2(0.0, sin(PI * p) * 16.0)
				NatureShapes.draw_lob_rock(_layer, point, 5.5 + float(i % 3), alpha)
		"mean_look_flash":
			var line := 1.0 - smoothstep(0.07, 0.52, p)
			EnergyShapes.draw_mean_look_mark(_layer, end, radius * lerpf(0.60, 1.0, smoothstep(0.0, 0.49, p)), alpha)
			_layer.draw_line(start, end - Vector2(0.0, 6.0), Color("332548", alpha * line * 0.74), 2.0, true)
			EnergyShapes.draw_eye(_layer, start, 13.0 + 7.0 * line, alpha * line)
		"life_dew":
			for i in 5:
				var elapsed := clampf(p * 1.64 - float(i) * 0.10, 0.0, 1.0)
				var f := smoothstep(0.0, 0.68, elapsed)
				var landing := start + Vector2.from_angle(float(i) * 2.4) * radius * (0.46 + 0.08 * float(i % 2))
				var drop := landing - Vector2(0.0, 46.0 * (1.0 - f))
				if elapsed < 0.70:
					var hint := smoothstep(0.0, 0.12, elapsed)
					_layer.draw_colored_polygon(PackedVector2Array([drop - Vector2(0, 9), drop + Vector2(-4, 2),
						drop + Vector2(0, 6), drop + Vector2(4, 2)]), Color("a7f8fb", alpha * hint))
					_layer.draw_circle(drop + Vector2(-1, 1), 1.7, Color("efffff", alpha * hint), true)
				else:
					_layer.draw_arc(landing, lerpf(2.0, 11.0, (elapsed - 0.70) / 0.30), 0.0, TAU, 18,
						Color("abfbec", alpha * (1.0 - elapsed) / 0.30), 1.9, true)
		"phantom_ray", "aurora_ray":
			var show := 1.0 - smoothstep(0.34, 1.0, p)
			var tint := Color("eb9cfa") if style == "phantom_ray" else Color("a0ffdf")
			_layer.draw_line(start, end, Color(tint, 0.21 * show), radius * 0.68, true)
			_layer.draw_line(start, end, Color("e8ffff", show), 2.4, true)
			for layer in 2:
				var stream := PackedVector2Array()
				for i in 25:
					var f := float(i) / 24.0
					var drift := sin(f * TAU * (4.40 if style == "phantom_ray" else 1.9) - p * TAU * 2.3 + float(layer) * PI)
					stream.append(start.lerp(end, f) + side * drift * radius * (0.18 + 0.18 * sin(f * PI)))
				_layer.draw_polyline(stream, Color(tint if layer == 0 else Color("b4c3ff"), show * 0.72),
					2.3 if style == "phantom_ray" else 5.0, true)
		"plate_sweep":
			var across := side * radius * 0.5
			var impact := 1.0 - smoothstep(0.04, 0.58, p)
			var front := PackedVector2Array([start - across, end - across, end + across, start + across])
			_layer.draw_colored_polygon(front, Color("829bb4", alpha * (0.14 + impact * 0.42)))
			_layer.draw_line(end - across, end + across, Color("edf7ff", alpha * (0.55 + impact * 0.45)), 4.8, true)
			var slide := lerpf(-0.96, 0.96, smoothstep(0.0, 0.64, p))
			var rim := across * slide
			var wake := across * maxf(slide - 0.43, -1.0)
			_layer.draw_colored_polygon(PackedVector2Array([start + wake, end + wake, end + rim, start + rim]), Color("b5cbdb", alpha * 0.66))
			_layer.draw_line(start + rim, end + rim, Color("f3fbff", alpha), 4.2, true)
			for i in 4:
				var tip := start.lerp(end, (float(i) + 0.65) / 4.6) + rim
				_layer.draw_line(tip, tip.lerp(tip + wake - rim, 1.2 + float(i % 2) * 0.26),
					Color("f9e4c1", alpha * 0.70), 2.5, true)
		"mawile_sweep":
			var swing := smoothstep(0.0, 0.82, p)
			var offset := end - start
			var falloff := 1.0 - smoothstep(0.49, 1.0, p)
			var jaw_center := start + offset.rotated(swing * 0.92)
			for i in 2:
				var width := offset.length() + 12.0 + float(i) * 11.0
				_layer.draw_arc(start, width, axis.angle() - 0.76, axis.angle() + 0.33 + swing * 0.61,
					24, Color("daab93" if i == 0 else "f6e7bf", alpha * falloff * (0.74 if i == 0 else 0.92)), 3.5 if i == 0 else 2.1, true)
			BodyShapes.draw_mawile_jaw(_layer, jaw_center, axis, radius, 1.0, alpha, swing * 0.61)
		"cloud_echo":
			var spread := smoothstep(0.0, 0.84, p)
			for i in 3:
				var height := float(i) * radius * 0.36
				var ring := radius * lerpf(0.24 + float(i) * 0.10, 0.86 + float(i) * 0.13, spread)
				var center := start + Vector2(0.0, -height - spread * 10.0)
				var sweep := float(i) * 1.97 + spread
				_layer.draw_arc(center, ring, sweep, sweep + PI * 0.84, 18, Color("b1e3de", alpha * 0.60), 5.0, true)
				_layer.draw_arc(center, ring, sweep + 0.15, sweep + PI * 0.79, 18, Color("f0fff3", alpha * 0.92), 2.0, true)
		"fire_glyph":
			_layer.draw_arc(start, radius, 0.0, TAU, 44, Color("ffc47a", alpha * 0.58), 2.4, true)
			EnergyShapes.draw_fire_blast_glyph(_layer, start, radius, p, scene_color, alpha)
		"headbutt":
			var hit := smoothstep(0.0, 0.33, p)
			var center := start.lerp(end, lerpf(0.37, 1.0, hit))
			var sidecar := side * radius * 0.72
			var impact_edge := PackedVector2Array([center - sidecar - axis * 10.0, center - sidecar * 0.72 + axis * 5.0,
				center + axis * 12.0, center + sidecar * 0.72 + axis * 5.0, center + sidecar - axis * 10.0])
			_layer.draw_polyline(impact_edge, Color("dcc3a0", alpha * 0.75), 10.0, true)
			_layer.draw_polyline(impact_edge, Color("fff1d0", alpha), 3.8, true)
			for sign_side in [-1.0, 1.0]:
				var sign_lane: float = sign_side
				var mark := center + sidecar * sign_lane
				_layer.draw_line(mark - axis * (14.0 + 8.0 * p), mark + axis * 5.0, Color("f9dfb1", alpha * 0.82), 2.3, true)
		"steelix_tail":
			var turn := lerpf(-1.80, 1.80, smoothstep(0.0, 0.69, p))
			var rim := PackedVector2Array()
			for i in 7:
				var fraction := (float(i) + 1.0) / 7.0
				var tangent := axis.rotated(turn * fraction + (0.28 - 0.50 * fraction))
				rim.append(start + tangent * radius * fraction)
			_layer.draw_polyline(rim, Color("344451", alpha * 0.87), 17.0, true)
			for i in rim.size():
				var link := rim[i]
				var next := rim[mini(i + 1, rim.size() - 1)]
				var joint := link.direction_to(next) if i + 1 < rim.size() else rim[i - 1].direction_to(link)
				var size := lerpf(13.0, 5.5, float(i) / float(rim.size() - 1))
				var normal := joint.orthogonal()
				var shell := PackedVector2Array([link - joint * size, link - normal * size,
					link + joint * size * 0.96, link + normal * size * 0.79])
				_layer.draw_colored_polygon(shell, Color("718eab", alpha))
				_layer.draw_polyline(PackedVector2Array([shell[0], shell[1], shell[2]]), Color("e3edf6", alpha), 2.9, true)
			var tip := rim[-1]
			var tail_from := start + axis.rotated(turn - 0.38) * radius
			var tail_to := start + axis.rotated(turn + 0.15) * radius
			_layer.draw_polyline(PackedVector2Array([tail_from, tip, tail_to]), Color("c6e9ff", alpha * 0.69), 3.4, true)
		"pinsir_clamp":
			BodyShapes.draw_pinsir_pincers(_layer, start, axis, radius, smoothstep(0.0, 0.21, p), alpha)
		"mawile_bite":
			BodyShapes.draw_mawile_jaw(_layer, start, axis, radius, smoothstep(0.04, 0.52, p), alpha)
		"sky_talons":
			var travel := smoothstep(0.0, 0.57, p)
			for i in 3:
				var lane := float(i - 1)
				var heel := start + side * lane * radius * 0.31 - axis * 5.0
				var tip := heel.lerp(end + side * lane * radius * 0.60, travel)
				var mid := heel.lerp(tip, 0.57) - side * (12.0 + lane * 5.0)
				if heel.distance_squared_to(tip) <= 5.0:
					continue
				var edge := PackedVector2Array([heel, mid - side * 9.0, tip, mid + side * 4.0])
				_layer.draw_colored_polygon(edge, Color("2f935e", alpha * 0.90))
				_layer.draw_polyline(PackedVector2Array([heel, mid - side * 5.0, tip]), Color("d9ffd0", alpha), 3.8, true)
				_layer.draw_line(mid, tip, Color("ffffd7", alpha * 0.93), 1.7, true)
		"fault_lock":
			var rise := smoothstep(0.0, 0.24, p)
			NatureShapes.ground_faults(_layer, start, radius, -0.17, alpha)
			for i in 4:
				var ray := Vector2.from_angle(PI * 0.26 + float(i) * TAU / 4.0)
				var base := start + ray * lerpf(radius * 0.95, radius * 0.56, rise)
				var point := base - ray * 13.0 * rise - Vector2(0.0, 29.0 * rise)
				var rim := PackedVector2Array([base + ray.orthogonal() * 14.0, point, base - ray.orthogonal() * 13.0])
				_layer.draw_colored_polygon(rim, Color("754436", alpha))
				_layer.draw_line(rim[0], point, Color("edaa74", alpha), 3.0, true)
		"precipice_shatter":
			var spread := smoothstep(0.0, 0.78, p)
			NatureShapes.draw_precipice_blade(_layer, start, radius, 1.0, 1.0 - smoothstep(0.31, 0.92, p))
			NatureShapes.ground_faults(_layer, start, radius * (0.65 + 0.52 * spread), p * 0.18, alpha)
			for i in 10:
				var ray := Vector2.from_angle(float(i) * TAU / 10.0)
				var base := start + ray * radius * (0.20 + 0.81 * spread)
				base.y -= sin(PI * p) * (22.0 + float(i % 3) * 14.0)
				NatureShapes.rock_shard(_layer, base, float(11 + i % 3 * 4), 6.0, ray.x * 0.74, alpha)
		"sky_eye_wave":
			var sweep := smoothstep(0.0, 0.49, p)
			var tip := start.lerp(end, sweep)
			if sweep > 0.012:
				var span := side * radius
				_layer.draw_colored_polygon(PackedVector2Array([start + span * 0.12, start.lerp(tip, 0.37) + span * 0.31, tip,
					start.lerp(tip, 0.37) - span * 0.31, start - span * 0.12]), Color("66dcb0", alpha * 0.58))
				_layer.draw_line(start, tip, Color("d7ff9f", alpha * 0.87), radius * 0.21, true)
				_layer.draw_line(start, tip, Color("faffdf", alpha), 2.4, true)
			for i in 4:
				var f := sweep - float(i) * 0.13
				if f <= 0.0:
					continue
				var q := start.lerp(end, f)
				var spread := radius * (0.32 + f * 0.31)
				_layer.draw_arc(q, spread, axis.angle() - 1.0, axis.angle() + 1.0, 15, Color("e8ffc0", alpha * (0.8 - float(i) * 0.11)), 2.1, true)
		"jaw":
			_draw_jaw(start, axis, radius, p, alpha)
		"toss_charge":
			var f := smoothstep(0.12, 0.85, p)
			for offset in [-1.0, 1.0]:
				var claw := start + side * float(offset) * lerpf(34.0, 18.0, p)
				_layer.draw_line(claw, claw + axis * (16.0 + 14.0 * f), Color("ffc78a", alpha * f), 3.0, true)
		"toss_impact":
			var spread := smoothstep(0.0, 0.78, p)
			_layer.draw_arc(start, radius * maxf(0.06, spread), 0.0, TAU, 32, Color("c88356", alpha * 0.76), 4.0, true)
			for i in _layer._scaled(7):
				var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 0.21)
				var at := start + ray * radius * spread
				_layer.draw_line(at - ray * 10.0, at, Color("f6cc92", alpha), 3.0, true)
		"cross_cut":
			if released:
				var slope := clampf(axis.x * 0.16, -0.16, 0.16)
				_draw_scissor_edge(start, Vector2.from_angle(PI * 0.25 + slope), radius, p, false)
				_draw_scissor_edge(start, Vector2.from_angle(-PI * 0.25 + slope), radius * 0.94, p - 0.08, false)
			else:
				var glow := smoothstep(0.17, 0.79, p) * alpha
				for sign_value in [-1.0, 1.0]:
					var offset := side * float(sign_value) * lerpf(29.0, 19.0, p)
					var tip := start + axis * 38.0 + offset * 0.35
					_layer.draw_line(start - axis * 9.0 + offset, tip, Color("f77367", glow * 0.82), 3.0, true)
					_layer.draw_line(tip - axis * 12.0, tip, Color("fff0db", glow), 2.0, true)
		"cross_echo":
			_draw_scissor_edge(start, axis.rotated(0.62), radius * 0.72, p, true)
		"mew", "mewtwo":
			EnergyShapes.draw_psychic_focus(_layer, start, radius, style == "mewtwo", p, p * 1.8)
		"mew_impact", "mewtwo_impact":
			var heavy := style == "mewtwo_impact"
			var color := Color("be9aff") if heavy else Color("ffb8e8")
			var spread := minf(1.0, p * 3.7 + 0.12)
			_layer.draw_circle(start, radius * 0.29 * spread, Color(color, 0.21 * alpha))
			var count := _layer._scaled(8 if heavy else 6)
			for i in count:
				var a := TAU * float(i) / float(count) + 0.16 * sin(float(i) * 2.7)
				var ray := Vector2.from_angle(a)
				var q := start + ray * radius * (0.22 + 0.59 * spread)
				var edge := ray.orthogonal() * (4.7 if heavy else 2.6) * alpha
				_layer.draw_colored_polygon(PackedVector2Array([q + ray * 13.0, q + edge, q - ray * 18.0, q - edge]),
					Color(color.lightened(0.38), alpha))
			if heavy:
				var top := start - Vector2(0, radius * 1.16 * alpha)
				var foot := start + Vector2(0, 11.0)
				var rim := Vector2(22.0 * alpha, 0)
				_layer.draw_colored_polygon(PackedVector2Array([top, start - rim - Vector2(0, 15), foot, start + rim - Vector2(0, 15)]),
					Color("7752d0", alpha * 0.8))
				_layer.draw_colored_polygon(PackedVector2Array([top.lerp(start, 0.16), start - rim * 0.45, foot, start + rim * 0.45]),
					Color("f1e6ff", alpha))
			_layer.draw_arc(start, radius * spread, 0.0, TAU, 40, Color(color, alpha * 0.59), 3.0 if heavy else 2.0, true)
		"fire":
			if released:
				var tip := start.lerp(end, minf(1.0, p * 4.1))
				var tail := start.lerp(end, maxf(0.0, p * 1.5 - 0.45))
				_layer.draw_line(tail, tip, Color("fc6a31", 0.54 * alpha), 33.0 * alpha, true)
				_layer.draw_line(tail, tip, Color("ffd476", alpha), 12.0 * alpha, true)
				for i in _layer._scaled(6):
					var along := fposmod(p * 3.0 + float(i) * 0.18, 1.0)
					var q := tail.lerp(tip, along) + side * sin(float(i) * 3.4) * 12.0
					_layer.draw_colored_polygon(PackedVector2Array([q + axis * 8.0, q - axis * 3.0 + side * 3.0,
						q - axis * 21.0, q - axis * 3.0 - side * 3.0]), Color("fff0b4", alpha))
			else:
				_draw_muzzle_charge(start, axis, p, Color("ff8d3d"), false)
		"fire_impact":
			var burst := minf(1.0, p * 5.0 + 0.15)
			var color := Color("ff8b40")
			_layer.draw_circle(start, radius * 0.24 * burst, Color("ffe8a0", alpha * 0.5))
			_layer.draw_arc(start, radius * burst, 0.0, TAU, 40, Color(color, alpha * 0.55), 3.0, true)
			for i in _layer._scaled(10):
				var ray := Vector2.from_angle(float(i) * 2.4)
				var root := start + ray * radius * (0.12 + 0.68 * burst)
				var height := (20.0 + 32.0 * absf(sin(float(i) * 2.8))) * alpha
				var tilt := 13.0 * ray.x
				var tip := root + Vector2(tilt, -height)
				var width := (7.0 + float(i % 3) * 2.0) * alpha
				var bend := root + Vector2(tilt * 0.32, -height * 0.52)
				var shoulder := Vector2(width * 0.77, 0.0)
				_layer.draw_colored_polygon(PackedVector2Array([root - Vector2(width, 0.0), bend - shoulder, tip, bend + shoulder,
					root + Vector2(width, 0.0)]), Color("fa522a", alpha))
				_layer.draw_colored_polygon(PackedVector2Array([root - Vector2(width * 0.48, 0.0), root + Vector2(tilt * 0.45, -height * 0.65),
					root + Vector2(width * 0.45, 0.0)]), Color("ffdf75", alpha))
				var ember := root + ray * (10.0 + 13.0 * p) - Vector2(0, height + 13.0)
				_layer.draw_circle(ember, 2.5 * alpha, Color("ffe8a0", alpha))
		"water":
			if released:
				NatureShapes.draw_pressure_stream(_layer, start, start.lerp(end, minf(1.0, 0.3 + p * 7.0)), radius, p * 0.56, alpha)
			else:
				_draw_muzzle_charge(start, axis, p, Color("80ddff"), true)
		"vines":
			if released:
				_draw_vine_cluster(start, radius, p, alpha)
			else:
				_draw_muzzle_charge(start, axis, p, Color("aee16a"), false)
		_:
			_draw_move_impact(style, start, axis, radius, e["color"], p)


func _draw_dragon_head(mouth: Vector2, axis: Vector2, size: float, tint: Color, alpha: float) -> void:
	var side := axis.orthogonal()
	var points := PackedVector2Array()
	for pt in [Vector2(-1.5, 0.0), Vector2(-1.7, -0.68), Vector2(-1.9, -1.12),
			Vector2(-0.98, -0.68), Vector2(-0.64, -0.43), Vector2(0.1, -0.38), Vector2(0.25, -0.10),
			Vector2(-0.49, -0.02), Vector2(0.16, 0.18), Vector2(-0.35, 0.39),
			Vector2(-1.09, 0.45), Vector2(-1.61, 0.93), Vector2(-1.49, 0.36)]:
		points.append(mouth + (axis * pt.x + side * pt.y) * size)
	_layer.draw_colored_polygon(points, Color(tint.darkened(0.25), alpha * 0.95))
	points.append(points[0])
	_layer.draw_polyline(points, Color(tint.lightened(0.54), alpha), 2.3, true)
	_layer.draw_circle(mouth - (axis * 0.79 + side * 0.30) * size, 3.1, Color("fff3bf", alpha), true)
	for i in 2:
		var tooth := mouth + (axis * (0.09 - 0.22 * float(i)) - side * 0.14) * size
		_layer.draw_colored_polygon(PackedVector2Array([tooth - axis * 2.6, tooth + axis * 2.6, tooth + side * 5.0]), Color("fff3f2", alpha))


func _draw_move_impact(style: String, center: Vector2, axis: Vector2, radius: float, tint: Color, p: float) -> void:
	var fade := 1.0 - smoothstep(0.35, 1.0, p)
	var bloom := smoothstep(0.0, 0.44, p)
	var edge := Color(tint.lightened(0.65), fade)
	var side := axis.orthogonal()
	match style:
		"roots_close":
			for sign_x in [-1.0, 1.0]:
				var x := float(sign_x) * radius
				var curl := lerpf(0.44, 0.83, bloom)
				var points := PackedVector2Array([center + Vector2(x, 12), center + Vector2(x * 0.71, 2), center + Vector2(x * (1.0 - curl), -17), center + Vector2(-x * 0.14, -24)])
				_layer.draw_polyline(points, Color("3c692e", fade), 7.0, true)
				_layer.draw_polyline(points, Color("a3da6b", fade), 3.0, true)
		"edge_glint", "metal_edge", "three_claws", "night_edge", "wind_edge":
			var count := 3 if style == "three_claws" else 2 if style == "wind_edge" else 1
			for i in count:
				var spread := (float(i) - (float(count) - 1.0) * 0.5) * 13.0
				var base := center + side * spread
				var angle := axis.angle() + (0.32 if i % 2 == 0 else -0.26)
				if style == "night_edge":
					angle += PI * 0.28
				var heading := Vector2.from_angle(angle)
				var from := base - heading * radius * 0.8
				var to := from.lerp(base + heading * radius * 0.94, bloom)
				if bloom > 0.035:
					var width := heading.orthogonal() * (8.0 if style == "metal_edge" else 5.0) * fade
					var middle := from.lerp(to, 0.68)
					_layer.draw_colored_polygon(PackedVector2Array([from, middle + width, to, middle - width * 0.58]), Color(tint, 0.65 * fade))
					_layer.draw_line(middle, to, edge, 2.2, true)
		"water_shear":
			for i in 2:
				var angle := axis.angle() + float(i) * 0.32 - 0.16
				var reach := maxf(1.0, radius * (0.38 + 0.56 * bloom) * (1.0 - 0.18 * float(i)))
				_layer.draw_arc(center - axis * float(i) * 12.0, reach, angle - 0.83, angle + 0.78, 17, Color("60dff7", fade), 5.0 - float(i) * 2.0, true)
			for i in _layer._scaled(6):
				var ray := axis.rotated((float(i) - 2.5) * 0.29)
				var q := center + ray * radius * bloom - Vector2(0, sin(p * PI) * (8.0 + float(i % 3) * 7.0))
				_layer.draw_circle(q, 2.2 + float(i % 3), Color("d0fcff", fade * 0.87), true)
		"electric_snap", "zigzag":
			for k in (3 if style == "electric_snap" else 2):
				var heading := axis.rotated((float(k) - 1.0) * (1.9 if style == "electric_snap" else 0.30))
				var normal := heading.orthogonal()
				var points := PackedVector2Array()
				for i in 5:
					var t := float(i) / 4.0
					var flicker := sin(float(i) * 3.8 + float(k)) * sin(PI * t) * radius * 0.20
					points.append(center + heading * (t - 0.37) * radius * (0.68 + 0.47 * bloom) + normal * flicker)
				_layer.draw_polyline(points, Color(tint, fade * 0.74), 5.0, true)
				_layer.draw_polyline(points, edge, 2.0, true)
		"sound_rings":
			for i in 3:
				var beat := clampf(p * 1.35 - float(i) * 0.14, 0.0, 1.0)
				if beat > 0.0:
					var r := lerpf(4.0, radius * 1.12, beat)
					var heading := axis.angle()
					_layer.draw_arc(center - axis * float(i) * 6.0, r, heading - 1.08, heading + 1.08, 17, Color(edge, fade * (1.0 - beat) * 0.92), 4.0, true)
		"magnet_poles", "gravity_lock":
			for sign_x in [-1.0, 1.0]:
				var direction := side * float(sign_x)
				var at := center + direction * lerpf(radius * 1.13, radius * 0.56, bloom)
				var color := Color("8ac9ff", fade) if float(sign_x) > 0.0 else Color(tint.lightened(0.45), fade)
				_layer.draw_polyline(PackedVector2Array([at - axis * 17.0, at - axis * 9.0 - direction * 9.0,
					at + axis * 9.0 - direction * 9.0, at + axis * 17.0]), color, 4.0, true)
			if style == "gravity_lock":
				_layer.draw_circle(center, radius * (0.32 + 0.10 * bloom), Color("4c1d77", fade * 0.24))
		"ground_split", "mud_fan", "ice_fan":
			for i in _layer._scaled(7):
				var ray := axis.rotated((float(i) - 3.0) * (0.43 if style == "ice_fan" else 0.69))
				var point := center + ray * radius * (0.12 + 0.78 * bloom)
				if style == "ground_split":
					_layer.draw_polyline(PackedVector2Array([center, center.lerp(point, 0.36) + ray.orthogonal() * 5.0, point]), Color("6d472e", fade), 4.0, true)
				var lift := sin(p * PI) * (8.0 + float(i % 3) * 8.0)
				point.y -= lift
				var color := Color("8f6647", fade) if style == "mud_fan" else edge
				_layer.draw_colored_polygon(PackedVector2Array([point - ray * 6.0, point + ray.orthogonal() * 4.5,
					point + ray * 8.0, point - ray.orthogonal() * 4.5]), color)
		"venom_fangs":
			_draw_jaw(center, axis, radius * 0.78, p, fade)
		"elastic_snap":
			var offset := side * sin(p * TAU * 1.4) * radius * (1.0 - p) * 0.35
			_layer.draw_polyline(PackedVector2Array([center - axis * radius, center - axis * radius * 0.36 + offset,
				center + axis * radius * 0.39 - offset, center + axis * radius * 0.65]), Color("f0a4e2", fade * 0.8), 7.0, true)
		"clock_steps":
			var angle := p * PI * 1.5
			var r := radius * (0.38 + 0.40 * bloom)
			_layer.draw_arc(center, r, angle - PI, angle + PI * 0.45, 25, edge, 3.5, true)
			_layer.draw_line(center, center + Vector2.from_angle(angle - PI * 0.5) * r * 0.90, edge, 3.0, true)
		"coin_scatter", "fox_sparks", "psychic_shards", "petal_scatter", "star_fall":
			for i in _layer._scaled(7):
				var angle := float(i) * 2.4 + axis.angle()
				var ray := Vector2.from_angle(angle)
				var point := center + ray * radius * bloom - Vector2(0, sin(p * PI) * (7.0 + float(i % 3) * 8.0))
				match style:
					"coin_scatter":
						_layer.draw_set_transform(point, angle + p * 7.0, Vector2(0.53 + 0.47 * absf(sin(p * 15.0 + angle)), 1.0))
						_layer.draw_circle(Vector2.ZERO, 5.5, Color("d98b2b", fade))
						_layer.draw_arc(Vector2.ZERO, 4.2, 0.0, TAU, 12, Color("fff0a7", fade), 2.0, true)
						_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
					"fox_sparks":
						EnergyShapes.ci_flame(_layer, point, Vector2.UP, 10.0 + 5.0 * float(i % 3), fade)
					"petal_scatter":
						GlyphShapes.draw_orbit_item(_layer, "leaf", point, angle + p * 6.0, 7.0, Color("ffc6dc", fade))
					"star_fall":
						GlyphShapes.draw_starburst(_layer, point, 6.0 + float(i % 3), 4, edge, 0.33)
					_:
						_layer.draw_colored_polygon(PackedVector2Array([point - ray * 7.0, point + ray.orthogonal() * 4.0,
							point + ray * 11.0, point - ray.orthogonal() * 4.0]), edge)


func _draw_vine_cluster(center: Vector2, radius: float, progress: float, alpha: float) -> void:
	var roots := [Vector2(0.0, -0.20), Vector2(-0.68, 0.15), Vector2(0.66, 0.29)]
	var heights := [1.36, 1.73, 2.02]
	var leans := [0.14, -0.36, 0.35]
	for i in roots.size():
		var base: Vector2 = center + roots[i] * radius
		var age := maxf(0.0, progress - float(i) * 0.106)
		if age <= 0.0:
			continue
		var earth_spread := smoothstep(0.0, 0.49, age)
		var earth_alpha := alpha * (1.0 - smoothstep(0.26, 0.82, age))
		for j in 3:
			var ray := Vector2.from_angle(float(j) * TAU / 3.0 + 0.4 + float(i) * 0.63)
			var split := base + ray * radius * (0.08 + 0.20 * earth_spread)
			var jag := split + ray.orthogonal() * radius * 0.07 * earth_spread
			var edge := base + ray * radius * (0.14 + 0.38 * earth_spread)
			_layer.draw_polyline(PackedVector2Array([base, split, jag, edge]), Color("583623", earth_alpha), 3.0, true)
			var chip := split + ray * (5.0 + 11.0 * earth_spread) - Vector2(0, sin(earth_spread * PI) * (9.0 + float(j) * 5.0))
			_layer.draw_colored_polygon(PackedVector2Array([chip + Vector2(-3, 1), chip + Vector2(1, -4),
				chip + Vector2(5, -1), chip + Vector2(2, 4)]), Color("dbad6a", earth_alpha))
		var growth := smoothstep(0.0, 0.24, age)
		if growth > 0.02:
			var sway := sin(age * 10.0 + float(i) * 1.8) * 0.09 * growth
			_draw_plant_vine(base, radius * float(heights[i]) * growth,
				radius * (float(leans[i]) + sway) * growth, growth, alpha)


func _draw_plant_vine(base: Vector2, height: float, lean: float, growth: float, alpha: float) -> void:
	var middle := base + Vector2(-lean * 0.33, -height * 0.42)
	var shoulder := base + Vector2(lean * 0.45, -height * 0.74)
	var tip := base + Vector2(lean, -height)
	var wide := Vector2(9.0, 0.0) * growth
	var edge := PackedVector2Array([base - wide, middle - wide, shoulder - wide * 0.56, tip,
		shoulder + wide * 0.54, middle + wide * 0.72, base + wide])
	_layer.draw_colored_polygon(edge, Color("293c25", alpha))
	_layer.draw_colored_polygon(PackedVector2Array([base - wide * 0.62, middle - wide * 0.55,
		shoulder - wide * 0.24, tip, shoulder + wide * 0.39, middle + wide * 0.44, base + wide * 0.66]), Color("62aa3c", alpha))
	_layer.draw_polyline(PackedVector2Array([base - wide * 0.28, middle - wide * 0.22, shoulder, tip]), Color("b6dc64", alpha), 2.5 * growth, true)
	for i in 2:
		var joint := middle if i == 0 else shoulder
		var sign_x := -1.0 if i == 0 else 1.0
		var blade := Vector2(sign_x * (24.0 - float(i) * 4.0), -18.0) * growth
		var bulge := blade.orthogonal().normalized() * 7.0 * growth
		_layer.draw_colored_polygon(PackedVector2Array([joint, joint + blade * 0.54 + bulge, joint + blade,
			joint + blade * 0.54 - bulge]), Color("3f7e34", alpha))
		_layer.draw_line(joint, joint + blade * 0.85, Color("aada68", alpha), 2.0 * growth, true)


func _draw_muzzle_charge(at: Vector2, axis: Vector2, p: float, color: Color, water: bool) -> void:
	var shift := Vector2(0, 6.0 * p) if water else Vector2.ZERO
	var focus := at + axis * (12.0 + 10.0 * p) + shift
	var size := lerpf(3.0, 12.0, p)
	_layer.draw_circle(focus, size, Color(color, 0.41))
	_layer.draw_circle(focus, size * 0.49, color.lightened(0.52))
	for i in _layer._scaled(7):
		var phase := fposmod(p * 3.0 + float(i) * 0.19, 1.0)
		var ray := Vector2.from_angle(float(i) * 2.4)
		var q := focus + ray * lerpf(39.0, size, phase)
		_layer.draw_line(q, q - ray * 7.0, Color(color.lightened(0.2), 0.35 + 0.55 * phase), 2.0, true)


func _draw_jaw(center: Vector2, axis: Vector2, radius: float, progress: float, alpha: float, outline := Color("5f365a")) -> void:
	var side := Vector2.RIGHT.rotated(clampf(axis.x * 0.25, -0.25, 0.25))
	var up := -side.orthogonal()
	var gap := lerpf(radius * 0.74, radius * 0.12, smoothstep(0.0, 0.40, progress))
	for sign_y in [-1.0, 1.0]:
		var normal := up * float(sign_y)
		var row := center + normal * gap
		var bone := PackedVector2Array()
		for i in 7:
			var across := float(i) / 3.0 - 1.0
			bone.append(row + side * across * radius * 0.84 + normal * (1.0 - across * across) * 12.0)
		_layer.draw_polyline(bone, Color(outline, alpha), 8.0, true)
		for i in 5:
			var across := float(i) * 0.4 - 0.8
			var root := row + side * across * radius * 0.86 + normal * (1.0 - across * across) * 10.0
			var tooth := radius * (0.43 if i == 0 or i == 4 else 0.31)
			_layer.draw_colored_polygon(PackedVector2Array([root - side * 6.4, root + side * 6.4,
				root - normal * tooth + side * across * 3.0]), Color("fff2ca", alpha))


func _draw_action_fist(at: Vector2, axis: Vector2, size: float, tint: Color, alpha: float) -> void:
	var side := axis.orthogonal()
	var points := PackedVector2Array([at + axis * size * 0.64 - side * size * 0.31,
		at + axis * size * 0.50 + side * size * 0.51, at - axis * size * 0.19 + side * size * 0.65,
		at - axis * size * 0.52 + side * size * 0.34, at - axis * size * 0.44 - side * size * 0.46,
		at + axis * size * 0.10 - side * size * 0.60])
	_layer.draw_colored_polygon(points, Color(tint.darkened(0.39), alpha * 0.81))
	points.append(points[0])
	_layer.draw_polyline(points, Color(tint, alpha), 2.8, true)
	for i in 3:
		var knuckle := at + side * ((float(i) - 1.0) * size * 0.31)
		_layer.draw_line(knuckle + axis * size * 0.18, knuckle + axis * size * 0.53, Color(tint.lightened(0.37), alpha), 1.9, true)
