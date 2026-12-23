extends RefCounted

# Draws everything that announces an attack: warning areas, windups, target marks and the aim preview of a dragged card.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BodyShapes := preload("res://scripts/view/body_shapes.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const INVALID_COLOR := Color("ff3b30")
const PARTNER_ALLY := TeamView.PARTNER_TEAM     # outline and badge of allied partners

var _stage: ArenaStage

var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# The simulation is authoritative. The local copy keeps countdowns smooth between snapshots and still has the area
# when the resolve event arrives.
func sync_telegraphs(delta: float) -> void:
	var present: Dictionary = {}
	var tgs = _stage.sim.get("telegraphs")
	if tgs is Array:
		for t in tgs:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			var id: String = str(td.get("id", ""))
			present[id] = true
			var tl: float = float(td.get("time_left", 0.0))
			if not _stage._tele.has(id):
				_stage._tele[id] = {"data": td.duplicate(), "time_left": tl, "sim_tl": tl, "seen": true, "gone": false, "gone_t": 0.0}
				continue
			var e: Dictionary = _stage._tele[id]
			e["seen"] = true
			e["gone"] = false
			if not is_equal_approx(tl, float(e["sim_tl"])):
				e["sim_tl"] = tl
				e["time_left"] = tl
				e["data"] = td.duplicate()
			else:
				e["time_left"] = float(e["time_left"]) - delta
	for id in _stage._tele.keys():
		var e: Dictionary = _stage._tele[id]
		if present.has(id):
			continue
		e["time_left"] = float(e["time_left"]) - delta
		if bool(e["seen"]):
			e["gone"] = true
			e["gone_t"] = float(e["gone_t"]) + delta
			if float(e["gone_t"]) > 1.0:
				_stage._tele.erase(id)
		elif float(e["time_left"]) < -0.4:
			_stage._tele.erase(id)


# The fill deepens during the windup, an outer edge closes in as a countdown, and the border blinks faster near the end.
# Enemy warnings add rotating dashes and lines that flow forwards.
func draw_signature_telegraph(ci: CanvasItem, entry: Dictionary) -> void:
	var d: Dictionary = entry["data"]
	var windup: float = maxf(0.05, float(d.get("windup", 1.0)))
	var tl: float = clampf(float(entry["time_left"]), 0.0, windup)
	var progress := 1.0 - tl / windup
	var cols := _stage._telegraph_colors(str(d.get("side", "")))
	var base: Color = cols[0]
	var edge: Color = cols[1]
	var enemy := _stage._is_enemy(str(d.get("side", "")))
	if d.has("pattern"):
		_draw_pattern_warning(ci, d, edge, progress)
		return
	var blink_hz := lerpf(3.0, 12.0, progress)
	var blink := sin(_stage._time * TAU * blink_hz) > 0.0
	var edge_col := edge if blink else base
	var move := _stage._move(str(d.get("move_id", "")))
	match str(move.get("pulse_fx", "")):
		"rescue_wings":
			var actor = _stage._views.get(str(d.get("unit_id", "")))
			var feet: Vector2 = actor.position if actor != null else _stage.to_display(ArenaStage._vec(d["center"]))
			BodyShapes.draw_rescue_wings(ci, feet, float(d["radius"]), lerpf(0.3, 0.85, progress), 0.43 + progress * 0.29)
			return
		"ground_whiteout":
			NatureShapes.draw_ground_whiteout(ci, _stage.to_display(ArenaStage._vec(d["center"])), float(d["radius"]), _stage._time, 0.28 + progress * 0.42)
			return
		"whiteout":
			NatureShapes.draw_whiteout_shower(ci, _stage.to_display(ArenaStage._vec(d["center"])), float(d["radius"]), 0, progress * 0.21)
			return
	if move.get("beam_style") == "wind":
		var from := _stage.to_display(ArenaStage._vec(d.get("origin", Vector2.ZERO)))
		var axis := _stage.dir_to_display(ArenaStage._vec(d.get("direction", Vector2.UP)))
		var actor = _stage._views.get(str(d.get("unit_id", "")))
		NatureShapes.draw_wind_intake(ci, _stage._beam_muzzle(actor, from, axis), axis, progress, _stage._time)
	if move.get("pulse_fx") == "wishfall":
		draw_wishfall_warning(ci, ArenaStage._vec(d["center"]), float(d["radius"]), move, 0, progress * 0.45)
		return
	if move.get("pulse_fx") == "cloud_echo":
		var center := ArenaStage._vec(d.get("center", Vector2.ZERO))
		var radius := float(d.get("radius", 89.0))
		for site in UltimatePatterns.wind_funnel_sites(center, radius, move, 0.0):
			var ground := _stage.to_display(site)
			ci.draw_arc(ground, float(move["funnel_radius"]) * (0.57 + progress * 0.42),
				progress * PI, progress * PI + PI * 1.5, 22, Color("d2f7ea", 0.28 + 0.52 * progress), 2.1, true)
		return
	if move.get("pulse_fx") == "dragon_ascent":
		var actor = _stage._views.get(str(d.get("unit_id", "")))
		if actor != null:
			var at := _stage._body(actor)
			ci.draw_arc(at, 22.0 + 15.0 * progress, -2.9, -0.19, 25, Color("e2ec8b", 0.75), 3.1, true)
			ci.draw_arc(at - Vector2(0, 9), 16.0 + 9.0 * progress, 0.1, PI - 0.1, 22, Color("78f7b0", progress), 2.2, true)
		return
	if bool(move.get("lane_strikes", false)):
		draw_lane_strike_markers(ci, d, move, edge_col)
		return
	if str(d.get("shape", "circle")) == "line":
		var o := _stage.to_display(ArenaStage._vec(d.get("origin", Vector2.ZERO)))
		var dir := _stage.dir_to_display(ArenaStage._vec(d.get("direction", Vector2.UP)))
		var n := Vector2(-dir.y, dir.x)
		var length: float = float(d.get("length", 200.0))
		var w: float = float(d.get("width", 48.0))
		if enemy:
			fill_rect_dir(ci, o, dir, length, w, Color(0.1, 0.0, 0.02, 0.28))
		fill_rect_dir(ci, o, dir, length, w, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		fill_rect_dir(ci, o, dir, length * progress, w, Color(base, 0.4 if enemy else 0.32))
		# The closing edge starts 1.7 times as wide as the area.
		var ww := w * (1.0 + 0.7 * (1.0 - progress))
		for s in [-1.0, 1.0]:
			ci.draw_line(o + n * ww * 0.5 * s, o + dir * length + n * ww * 0.5 * s, Color(base, 0.55), 2.0)
			ci.draw_line(o + n * w * 0.5 * s, o + dir * length + n * w * 0.5 * s, edge_col, 4.0)
		ci.draw_line(o + dir * length + n * w * 0.5, o + dir * length - n * w * 0.5, edge_col, 4.0)
		if enemy:
			# Short bright lines advance in the attack direction.
			var spacing := 46.0
			var off := fmod(_stage._time * 140.0, spacing)
			var k := 0
			while k * spacing + off < length - 10.0:
				var c := o + dir * (float(k) * spacing + off)
				ci.draw_line(c - dir * 8.0, c + dir * 4.0, Color(edge, 0.75), 3.0, true)
				k += 1
	else:
		var c := _stage.to_display(ArenaStage._vec(d.get("center", Vector2.ZERO)))
		var r: float = float(d.get("radius", 64.0))
		if enemy:
			ci.draw_circle(c, r, Color(0.1, 0.0, 0.02, 0.28))
		ci.draw_circle(c, r, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		ci.draw_circle(c, r * progress, Color(base, 0.4 if enemy else 0.3))
		ci.draw_arc(c, r * (1.0 + 0.6 * (1.0 - progress)), 0.0, TAU, 48, Color(base, 0.6), 3.0, true)
		ci.draw_arc(c, r, 0.0, TAU, 48, edge_col, 4.0, true)
		if enemy:
			var segs := 12
			var spin := _stage._time * 1.6
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(c, r + 9.0, a0, a0 + TAU / float(segs) * 0.5, 6, Color(edge, 0.9), 3.0, true)
			# Exclamation mark.
			ci.draw_line(c + Vector2(0, -14), c + Vector2(0, 4), Color(edge, 0.9), 5.0)
			ci.draw_circle(c + Vector2(0, 11), 3.0, Color(edge, 0.9))
		# Line from the caster to the area.
		var caster = _stage._views.get(str(d.get("unit_id", "")))
		if caster != null:
			ci.draw_dashed_line(caster.position, c, Color(base, 0.6), 2.0, 8.0)


func draw_wishfall_warning(ci: CanvasItem, center: Vector2, radius: float, move: Dictionary, beat: int, phase: float) -> void:
	if beat == 0:
		var size := float(move["wish_star_radius"])
		var sites := UltimatePatterns.wish_star_sites(center, radius, size)
		for i in sites.size():
			var delay := float(i % 3) * 0.13
			var progress := clampf((phase - delay) / (1.0 - delay), 0.0, 1.0)
			EnergyShapes.draw_wishfall_site(ci, _stage.to_display(sites[i]), size, progress, false)
	else:
		var size := UltimatePatterns.delayed_pulse_radius(move, radius, beat)
		EnergyShapes.draw_wishfall_site(ci, _stage.to_display(center), size, phase, true)


static func draw_lane_outline(ci: CanvasItem, origin: Vector2, axis: Vector2, length: float, width: float, color: Color) -> void:
	var side := axis.orthogonal() * width * 0.5
	var tip := origin + axis * length
	ci.draw_polyline(PackedVector2Array([origin - side, tip - side, tip + side, origin + side, origin - side]), color, 1.7, true)


func _draw_pattern_warning(ci: CanvasItem, data: Dictionary, col: Color, progress: float) -> void:
	var origin := _stage.to_display(ArenaStage._vec(data["origin"]))
	var facing := _stage.dir_to_display(ArenaStage._vec(data.get("direction", Vector2.RIGHT)))
	if data.get("move_id") == "adventure_hoenn_shear_step" and data.get("dash_trail", false):
		BodyShapes.draw_shear_warning(ci, origin, facing, float(data["length"]), float(data["width"]), progress)
		return
	if data.get("move_id") == "adventure_dread_seal":
		EnergyShapes.draw_dread_warning(ci, _stage.to_display(ArenaStage._vec(data["center"])), float(data["radius"]), progress)
		return
	if data.get("move_id") == "adventure_time_seed":
		EnergyShapes.draw_time_seed(ci, origin, _stage.to_display(ArenaStage._vec(data["center"])), float(data["radius"]), progress)
		return
	if data.get("move_id") == "johto_celebi_ancient_power" and data.get("pattern") == "dart":
		EnergyShapes.draw_time_echo_lane(ci, origin, facing, float(data["length"]), progress)
		return
	if data.get("move_id") == "hoenn_pressure_rain":
		var length := float(data["length"])
		var width := float(data["width"])
		var intensity := lerpf(0.14, 0.82, smoothstep(0.43, 1.0, progress))
		fill_rect_dir(ci, origin, facing, length, width, Color("348eaf", 0.21 * intensity))
		draw_lane_outline(ci, origin, facing, length, width, Color(col, intensity))
		return
	if data.has("lob_spacing"):
		var radius := float(data["radius"])
		var points := AttackPatterns.rock_lob_points(data)
		for i in points.size():
			var landing := _stage.to_display(points[i])
			NatureShapes.draw_lob_stone(ci, origin, landing, radius, progress, i)
		return
	if data.get("move_id") == "hoenn_spore_patch" and not data.get("spore_pop", false):
		var sites := UltimatePatterns.spore_sites(ArenaStage._vec(data["center"]), ArenaStage._vec(data.get("direction")), _stage.arena_size)
		for i in sites.size():
			var point := _stage.to_display(sites[i])
			ci.draw_circle(point, 12.0, Color("a3ca60", 0.20 + 0.16 * progress))
			ci.draw_arc(point, 13.0, 0.0, TAU, 16, Color("cfe996", 0.73), 1.5, true)
			var seed := origin.lerp(point, progress) + Vector2(0.0, -sin(PI * progress) * (39.0 + float(i) * 7.0))
			ci.draw_circle(seed, 3.6, Color("e3fc9e"), true)
		return
	if data.get("spore_pop", false):
		return
	var converted := data.duplicate()
	converted["origin"] = origin
	converted["direction"] = facing
	if data.has("center"):
		converted["center"] = _stage.to_display(ArenaStage._vec(data["center"]))
	if data.get("pattern") == "ribbon" and data.get("finisher", false):
		var length := float(data["length"])
		var width := float(data["width"])
		fill_rect_dir(ci, origin, facing, length, width, Color("30bfd0", 0.28))
		for track in [-1.0, 1.0]:
			var film := PackedVector2Array()
			for i in range(13):
				var along := float(i) / 12.0
				var ripple := sin(along * TAU * 2.0 + progress * TAU * 1.5) * 3.6
				film.append(origin + facing * length * along + facing.orthogonal() * (width * 0.36 * track + ripple))
			ci.draw_polyline(film, Color("9bfaff", 0.78), 2.0, true)
		return
	_draw_pattern_shape(ci, converted, col, progress)


func _draw_pattern_shape(ci: CanvasItem, data: Dictionary, col: Color, progress: float) -> void:
	var origin: Vector2 = data["origin"]
	var facing: Vector2 = data["direction"] if data.has("direction") else Vector2.RIGHT
	var reach := float(data.get("length", 0.0))
	match str(data["shape"]):
		"rect":
			var width := float(data["width"])
			var side := facing.orthogonal() * width * 0.5
			var fore := facing * reach
			fill_rect_dir(ci, origin, facing, reach, width, Color(col, 0.13 + 0.18 * progress))
			ci.draw_polyline(PackedVector2Array([origin - side, origin + side, origin + fore + side,
				origin + fore - side, origin - side]), Color(col.lightened(0.25), 0.81), 2.0, true)
			var line_at := origin + side * lerpf(-1.0, 1.0, progress)
			ci.draw_line(line_at, line_at + fore, Color(col.lightened(0.57), 0.85), 2.5, true)
		"line":
			var width := float(data["width"])
			fill_rect_dir(ci, origin, facing, reach, width, Color(col, 0.16 + 0.24 * progress))
			fill_rect_dir(ci, origin, facing, reach * progress, width * 0.48, Color(col, 0.38))
			var side := facing.orthogonal() * width * 0.5
			ci.draw_line(origin + side, origin + side + facing * reach, Color(col, 0.85), 2.0, true)
			ci.draw_line(origin - side, origin - side + facing * reach, Color(col, 0.85), 2.0, true)
		"cone":
			var half := float(data["half_angle"])
			fill_cone(ci, origin, facing.angle(), half, reach, Color(col, 0.14 + progress * 0.19))
			ci.draw_arc(origin, reach, facing.angle() - half, facing.angle() + half, 22, Color(col, 0.82), 2.5, true)
		_:
			var center: Vector2 = data["center"]
			var radius := float(data["radius"])
			ci.draw_circle(center, radius, Color(col, 0.08 + 0.15 * progress))
			# Open boundary marks show the damage area without forming a spell circle.
			for segment in 8:
				var angle := TAU * float(segment) / 8.0
				ci.draw_arc(center, radius, angle, angle + 0.43, 6, Color(col, 0.5 + 0.32 * progress), 2.0, true)
			if data.get("field") == "fire_vortex":
				EnergyShapes.draw_fire_vortex(ci, center, radius * lerpf(1.16, 0.96, progress), _stage._time, 0.46 * progress, false)
				return
			if data.get("pattern", "") == "bomb":
				var falling := center + Vector2(0.0, -75.0 * (1.0 - progress))
				ci.draw_line(falling + Vector2(0.0, -20.0), falling, Color(col, 0.84), 4.0, true)
				ci.draw_circle(falling, 4.5, col.lightened(0.45))


func draw_lane_strike_markers(ci: CanvasItem, shape: Dictionary, move: Dictionary, col: Color, first: int = 0) -> void:
	var origin := _stage.to_display(ArenaStage._vec(shape.get("origin", Vector2.ZERO)))
	var dir := _stage.dir_to_display(ArenaStage._vec(shape.get("direction", Vector2.UP)))
	var length := float(shape.get("length", 200.0))
	var radius := UltimatePatterns.lane_strike_radius(float(shape.get("width", 48.0)))
	var count := UltimatePatterns.lane_strike_count(move)
	for i in range(first, count):
		var point := UltimatePatterns.lane_strike_center(origin, dir, length, i, count)
		ci.draw_circle(point, radius, Color(col, 0.14))
		ci.draw_arc(point, radius, 0.0, TAU, 24, Color(col, 0.75 if i == first else 0.45), 2.0)


func fill_rect_dir(ci: CanvasItem, o: Vector2, dir: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5:
		return
	var n := Vector2(-dir.y, dir.x) * width * 0.5
	_quad[0] = o + n
	_quad[1] = o + dir * length + n
	_quad[2] = o + dir * length - n
	_quad[3] = o - n
	ci.draw_colored_polygon(_quad, col)


func draw_channel_aura(ci: CanvasItem, v) -> void:
	var m := _stage._move(_channel_move(str(v.unit_id)))
	var col: Color = ArenaStage.TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var pulse := 0.5 + 0.5 * sin(_stage._time * 14.0)
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	ci.draw_arc(Vector2.ZERO, v.radius + 10.0 + pulse * 6.0, 0.0, TAU, 32, Color(col, 0.9), 4.0, true)
	ci.draw_circle(Vector2.ZERO, v.radius + 6.0, Color(col, 0.18 + 0.12 * pulse))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# Rising energy lines.
	for k in 4:
		var ph := fmod(_stage._time * 1.8 + float(k) * 0.25, 1.0)
		var x: float = v.position.x + (float(k) - 1.5) * 10.0
		var y0: float = v.position.y - ph * 56.0
		ci.draw_line(Vector2(x, y0), Vector2(x, y0 - 10.0), Color(col.lightened(0.3), 1.0 - ph), 3.0)


func _channel_move(unit_id: String) -> String:
	for id in _stage._tele:
		var d: Dictionary = (_stage._tele[id] as Dictionary)["data"]
		if not d.has("pattern") and str(d.get("unit_id", "")) == unit_id:
			return str(d.get("move_id", ""))
	var u = _stage._unit(unit_id)
	if u != null:
		var sm = u.get("signature_move_id")
		if sm != null:
			return str(sm)
	return ""


func compute_aim_shape(preview: Dictionary) -> Dictionary:
	if not (preview.get("point") is Vector2):
		return {}
	var uid: String = str(preview.get("unit_id", ""))
	var u = _stage._unit(uid)
	if u == null:
		return {}
	var move_id: String = str(preview.get("move_id", ""))
	if move_id == "":
		var sm = u.get("signature_move_id")
		move_id = str(sm) if sm != null else ""
	if move_id == "":
		var cr: Dictionary = _stage._creatures.get(str(u.creature_id), {})
		move_id = str(cr.get("signature", ""))
	var m := _stage._move(move_id)
	if m.is_empty():
		return {}
	var shape := ArenaStage.signature_area(ArenaStage._vec(u.position), preview["point"], m, ArenaStage._vec(u.facing))
	shape["move_id"] = move_id
	shape["unit_id"] = uid
	return shape


func draw_aim_preview(ci: CanvasItem) -> void:
	if _stage._aim.is_empty():
		return
	var kind: String = str(_stage._aim.get("kind", ""))
	var valid := bool(_stage._aim.get("valid", true))
	match kind:
		"signature":
			_stage._aim_shape = compute_aim_shape(_stage._aim)   # the caster moves, so recompute every frame
			if _stage._aim_shape.is_empty():
				return
			var col: Color = ArenaStage.AIM_COLOR if valid else INVALID_COLOR
			var origin := _stage.to_display(_stage._aim_shape["origin"])
			var dir := _stage.dir_to_display(_stage._aim_shape["direction"])
			var aim_pt := _stage.to_display(_stage._aim["point"])
			# Dashed range ring.
			var rng: float = float(_stage._aim_shape["range"])
			var dashes := 36
			var bounds := Rect2(Vector2.ZERO, _stage.arena_size).grow(-2.0)
			for k in dashes:
				if k % 2 == 0:
					var a0 := TAU * float(k) / float(dashes)
					var a1 := a0 + TAU / float(dashes)
					# Only dashes inside the arena, because the World layer does not clip.
					if bounds.has_point(origin + Vector2(cos(a0), sin(a0)) * rng) and bounds.has_point(origin + Vector2(cos(a1), sin(a1)) * rng):
						ci.draw_arc(origin, rng, a0, a1, 4, Color(col, 0.45), 2.0, true)
			if str(_stage._aim_shape["shape"]) == "line":
				var length: float = float(_stage._aim_shape["length"])
				var w: float = float(_stage._aim_shape["width"])
				var n := Vector2(-dir.y, dir.x)
				fill_rect_dir(ci, origin, dir, length, w, Color(col, 0.26))
				for s in [-1.0, 1.0]:
					ci.draw_line(origin + n * w * 0.5 * s, origin + dir * length + n * w * 0.5 * s, Color(col, 0.95), 4.0)
				ci.draw_line(origin + dir * length + n * w * 0.5, origin + dir * length - n * w * 0.5, Color(col, 0.95), 4.0)
			else:
				var c := _stage.to_display(_stage._aim_shape["center"])
				var r: float = float(_stage._aim_shape["radius"])
				ci.draw_circle(c, r, Color(col, 0.26))
				ci.draw_arc(c, r, 0.0, TAU, 48, Color(col, 0.95), 4.0, true)
				ci.draw_dashed_line(origin, c, Color(col, 0.7), 2.0, 8.0)
			_draw_reticle(ci, aim_pt + Vector2(0, ArenaStage.BODY_HEIGHT * 0.6), col, 0.5)
		"partner":
			# Partner entry point.
			var colp: Color = PARTNER_ALLY if valid else INVALID_COLOR
			var at := _stage.to_display(_stage.partner_spawn_world(_stage.viewer_side))
			var pulse := 0.5 + 0.5 * sin(_stage._time * 6.0)
			ci.draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
			ci.draw_circle(Vector2.ZERO, 30.0, Color(colp, 0.16 + 0.1 * pulse))
			for k in 10:
				var a0 := _stage._time * 2.0 + TAU * float(k) / 10.0
				ci.draw_arc(Vector2.ZERO, 34.0, a0, a0 + TAU / 20.0, 6, Color(colp, 0.95), 4.0, true)
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		"evolve":
			var cole: Color = ArenaStage.GOLD if valid else INVALID_COLOR
			var ve = _stage._views.get(_stage._active_id(_stage.viewer_side))
			if ve == null or not ve.visible:
				return
			var ce: Vector2 = _stage._body(ve)
			ci.draw_circle(ce, 42.0, Color(cole, 0.16))
			ci.draw_arc(ce, 42.0, 0.0, TAU, 40, Color(cole, 0.95), 4.0, true)
			for k in 3:
				var ph := fmod(_stage._time * 1.5 + float(k) / 3.0, 1.0)
				var yy2: float = ce.y + 24.0 - ph * 56.0
				var xx: float = ce.x + (float(k) - 1.0) * 18.0
				ci.draw_polyline(PackedVector2Array([Vector2(xx - 7.0, yy2 + 5.0), Vector2(xx, yy2 - 3.0), Vector2(xx + 7.0, yy2 + 5.0)]), Color(cole, 1.0 - ph), 3.5)
			draw_target_mark(ci, ve.position, cole, 0.95)
		"blocked":
			# Red frame on units that cannot be targeted (2v2 teammates).
			var vb = _stage._views.get(str(_stage._aim.get("unit_id", "")))
			if vb != null and vb.visible:
				ci.draw_circle(_stage._body(vb), 38.0, Color(INVALID_COLOR, 0.16))
				draw_target_mark(ci, vb.position, INVALID_COLOR, 0.95)
		"swap", "shield":
			var col2: Color = (Color("c4a5e5") if kind == "swap" else ArenaStage.SHIELD_COLOR) if valid else INVALID_COLOR
			var target_id: String = str(_stage._aim.get("unit_id", ""))
			if kind == "swap" or not _stage._views.has(target_id):
				target_id = _stage._active_id(_stage.viewer_side)
			var v = _stage._views.get(target_id)
			if v == null or not v.visible:
				return
			var c2: Vector2 = _stage._body(v)
			var spin := _stage._time * 3.0
			ci.draw_circle(c2, 40.0, Color(col2, 0.18))
			for k in 2:
				var a := spin + PI * float(k)
				ci.draw_arc(c2, 40.0, a, a + PI * 0.7, 12, Color(col2, 0.95), 5.0, true)
				var tip := c2 + Vector2(cos(a + PI * 0.7), sin(a + PI * 0.7)) * 40.0
				ci.draw_circle(tip, 5.0, Color(col2, 0.95))
			draw_target_mark(ci, v.position, col2, 0.95)


func draw_attack_windup(ci: CanvasItem, v, progress: float) -> void:
	var m: Dictionary = _stage._move(str(v.windup_move_id))
	var col: Color = ArenaStage.TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var kind := str(m.get("kind", ""))
	var tv = _stage._views.get(v.windup_target_id)
	var origin: Vector2 = v.position
	var profile := _stage._attack_profile(v.unit_id, str(v.windup_move_id))
	var pattern := str(profile.get("kind", ""))
	if kind == "dash" and v.windup_direction != Vector2.ZERO:
		var aim: Vector2 = v.windup_direction.normalized()
		var limit: Vector2 = Vector2.ONE * v.radius
		var tip: Vector2 = (origin + aim * float(profile.get("distance", m.get("dash_distance", m.get("range", 100.0))))).clamp(limit, _stage.arena_size - limit)
		var start := origin.move_toward(tip, v.radius)
		var side := aim.orthogonal() * 7.0
		ci.draw_line(start, tip, Color(col, 0.3), 3.0, true)
		ci.draw_line(start, start.lerp(tip, progress), Color(col.lightened(0.3), 0.92), 5.0, true)
		ci.draw_colored_polygon(PackedVector2Array([tip, tip - aim * 13.0 + side, tip - aim * 13.0 - side]), Color(col.lightened(0.3), 0.8))
		return
	var target: Vector2 = tv.position if tv != null else origin + SpriteLibrary.dir_vector(v.dir) * 80.0
	if tv == null and _stage._barrels.has(str(v.windup_target_id)):
		# The target may be a barrel.
		target = _stage.to_display((_stage._barrels[str(v.windup_target_id)] as Dictionary)["pos"])
	var dirv := target - origin
	if dirv.length_squared() < 1.0:
		dirv = SpriteLibrary.dir_vector(v.dir)
	dirv = dirv.normalized()
	var rng := AttackPatterns.reach(profile, m) if not m.is_empty() else 44.0
	if pattern in AttackPatterns.CONTACT or pattern == "beam":
		var facing: Vector2 = v.windup_direction if v.windup_direction != Vector2.ZERO else dirv
		var shape := AttackPatterns.area(origin, facing, v.radius, m, profile)
		shape["pattern"] = pattern
		# The delayed beam gets its complete lane warning once the charge finishes.
		if pattern == "beam":
			ci.draw_line(origin + facing * v.radius, origin + facing * rng * progress, Color(col, 0.75), 2.5, true)
		else:
			_draw_pattern_shape(ci, shape, col, progress)
			if v.windup_move_id == "adventure_gravity_crush":
				EnergyShapes.draw_gravity_charge(ci, _stage._body(v), float(shape["length"]), progress)
			if v.windup_move_id == "johto_ursaring_hammer_arm":
				var shoulder: Vector2 = _stage._body(v) + facing * 10.0
				BodyShapes.draw_hammer_fist(ci, shoulder - Vector2(0.0, 21.0 * smoothstep(0.15, 0.65, progress)),
					facing, 18.0, 0.68 * smoothstep(0.05, 0.32, progress))
			if v.windup_move_id == "johto_entei_stomping_tantrum":
				var paw: Vector2 = v.position + facing * 14.0
				BodyShapes.draw_stomp_paw(ci, paw - Vector2(0.0, 26.0 * smoothstep(0.12, 0.76, progress)), facing,
					14.0, 0.65 * smoothstep(0.12, 0.60, progress))
			if v.windup_move_id == "adventure_pincer_clamp":
				var jaw: Vector2 = _stage._body(v) + facing * float(shape["length"]) * 0.58
				BodyShapes.draw_pinsir_pincers(ci, jaw, facing, 35.0, 0.2 * progress, 0.75 * progress)
			if v.windup_move_id == "hoenn_jaw_sweep":
				var body := _stage._body(v)
				var jaw_axis := facing.rotated(lerpf(-1.12, 0.0, smoothstep(0.06, 1.0, progress)))
				var jaw: Vector2 = body + jaw_axis * float(shape["length"]) * 0.69
				BodyShapes.draw_mawile_jaw(ci, jaw, jaw_axis, 35.0, smoothstep(0.71, 1.0, progress),
					smoothstep(0.16, 0.62, progress) * 0.86, -0.42 * (1.0 - progress))
		return
	if profile.has("parallel_spacing"):
		var width := float(profile["parallel_spacing"]) * (int(profile["count"]) - 1) + 2.0 * float(profile["hit_radius"])
		var muzzle: Vector2 = origin + dirv * v.radius
		fill_rect_dir(ci, muzzle, dirv, rng, width, Color(col, 0.11 + 0.14 * progress))
		var edge := dirv.orthogonal() * width * 0.5
		var face := muzzle + dirv * (10.0 + 20.0 * progress)
		ci.draw_line(face - edge, face + edge, Color("e5eef8", 0.53 + 0.39 * progress), 3.0, true)
		return
	if pattern in ["fan", "stagger"] and float(profile.get("spread", 0.0)) > 0.0:
		var half := deg_to_rad(float(profile["spread"]) * 0.5)
		fill_cone(ci, origin, dirv.angle(), half, rng, Color(col, 0.08 + progress * 0.10))
		for angle in [-half, 0.0, half]:
			var ray := dirv.rotated(angle)
			ci.draw_dashed_line(origin + ray * v.radius, origin + ray * rng, Color(col, 0.3 + progress * 0.34), 2.0, 9.0)
		return
	if str(m.get("kind", "melee")) == "melee" and pattern != "wave":
		# Melee: a cone whose inner part fills up during the windup.
		var reach: float = rng + v.radius
		var half := deg_to_rad(42.0)
		var base_ang := dirv.angle()
		fill_cone(ci, origin, base_ang, half, reach, Color(col, 0.16 + 0.12 * progress))
		fill_cone(ci, origin, base_ang, half, reach * progress, Color(col, 0.30))
		ci.draw_arc(origin, reach, base_ang - half, base_ang + half, 12, Color(col, 0.85), 2.5, true)
	else:
		# Ranged, non-homing: a line to the target position at launch.
		var start: Vector2 = origin + dirv * (v.radius + 4.0)
		var end := target
		var w := 2.0 + 2.0 * progress
		ci.draw_dashed_line(start, end, Color(col, 0.45 + 0.45 * progress), w, 8.0)
		ci.draw_arc(origin, rng, dirv.angle() - 0.35, dirv.angle() + 0.35, 10, Color(col, 0.35), 2.0, true)
		draw_target_mark(ci, target, col, 0.45 + 0.4 * progress)


func fill_cone(ci: CanvasItem, origin: Vector2, base_ang: float, half: float, reach: float, col: Color) -> void:
	if reach <= 1.0:
		return
	var n := _stage._cone.size()
	_stage._cone[0] = origin
	for k in range(1, n):
		var a := base_ang - half + 2.0 * half * float(k - 1) / float(n - 2)
		_stage._cone[k] = origin + Vector2(cos(a), sin(a)) * reach
	ci.draw_colored_polygon(_stage._cone, col)


func _draw_reticle(ci: CanvasItem, pos: Vector2, col: Color, progress: float) -> void:
	var r := 30.0 - 10.0 * progress
	var spin := _stage._time * 3.0
	var c := pos + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6)
	for k in 4:
		var a := spin + float(k) * PI * 0.5
		ci.draw_arc(c, r, a - 0.4, a + 0.4, 6, Color(col, 0.9), 3.0, true)
	ci.draw_circle(c, 3.0, Color(col, 0.9))


# Four corner brackets that breathe slightly.
func draw_target_mark(ci: CanvasItem, pos: Vector2, col: Color, alpha: float) -> void:
	var c := pos + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.8)
	var h := 30.0 + sin(_stage._time * 5.0) * 2.0
	var l := 9.0
	var cc := Color(col, alpha)
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sy := -1.0 if k < 2 else 1.0
		var corner: Vector2 = c + Vector2(h * sx, h * sy)
		ci.draw_line(corner, corner - Vector2(l * sx, 0), cc, 3.0)
		ci.draw_line(corner, corner - Vector2(0, l * sy), cc, 3.0)
