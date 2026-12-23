extends RefCounted

# Projectiles: extrapolation between remote snapshots, sampled paths for trails, and drawing.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")
const BodyShapes := preload("res://scripts/view/body_shapes.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")

const PROJECTILE_PATH_POINTS := 6
const PROJECTILE_PATH_MAX_STEP := 48.0

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


func track_projectiles(delta: float) -> void:
	if not _stage.remote_mode:
		return
	var projs = _stage.sim.get("projectiles")
	var present: Dictionary = {}
	if projs is Array:
		for p in projs:
			if not (p is Dictionary):
				continue
			var pd: Dictionary = p
			var id: String = str(pd.get("id", ""))
			present[id] = true
			var pos: Vector2 = ArenaStage._vec(pd.get("position", Vector2.ZERO))
			var tr: Dictionary = _stage._proj_track.get(id, {})
			if tr.is_empty() or not (tr["pos"] as Vector2).is_equal_approx(pos):
				_stage._proj_track[id] = {"pos": pos, "age": 0.0}
			else:
				tr["age"] = float(tr["age"]) + delta
	for id in _stage._proj_track.keys():
		if not present.has(id):
			_stage._proj_track.erase(id)


func projectile_world_pos(pd: Dictionary) -> Vector2:
	var pos: Vector2 = ArenaStage._vec(pd.get("position", Vector2.ZERO))
	if not _stage.remote_mode or (pd.get("pattern") == "fox_fire" and float(pd.get("age", 0.0)) < 0.14):
		return pos
	var tr: Dictionary = _stage._proj_track.get(str(pd.get("id", "")), {})
	if tr.is_empty():
		return pos
	var vel: Vector2 = ArenaStage._vec(pd.get("velocity", Vector2.ZERO))
	var age: float = minf(float(tr["age"]), ArenaStage.EXTRAPOLATE_MAX)
	var step := vel * age
	if pd.has("travel_left"):
		var left: float = maxf(0.0, float(pd["travel_left"]))
		if step.length() > left:
			step = step.normalized() * left
	return pos + step


func sample_sky_wakes() -> void:
	var active := {}
	var effects: Variant = _stage.sim.get("ultimate_effects")
	if effects is Array:
		for effect: Dictionary in effects:
			if effect["pattern"] != "sky_flight":
				continue
			var uid := str(effect["owner_id"])
			var actor = _stage._views.get(uid)
			if actor == null or not actor.visible:
				continue
			active[uid] = true
			var points: PackedVector2Array = _stage._sky_wakes.get(uid, PackedVector2Array())
			var point := _stage._body(actor)
			if not points.is_empty() and point.distance_to(points[-1]) > 65.0:
				points.clear()
			if points.is_empty() or point.distance_to(points[-1]) >= 9.0:
				points.append(point)
				if points.size() > 17:
					points.remove_at(0)
			_stage._sky_wakes[uid] = points
	for uid in _stage._sky_wakes.keys():
		if not active.has(uid):
			_stage._sky_wakes.erase(uid)


func sample_projectile_paths() -> void:
	var low := _stage.is_low_effects()
	var projs = _stage.sim.get("projectiles")
	var present := {}
	if projs is Array:
		for projectile in projs:
			if not (projectile is Dictionary):
				continue
			var pd: Dictionary = projectile
			if low and not str(pd.get("pattern", "")) in ["homing", "curve", "return", "ricochet"] and not pd.get("split_child", false) and not pd.get("split_center", false):
				continue
			var id: String = str(pd.get("id", ""))
			if id == "":
				continue
			present[id] = true
			var pos: Vector2 = _stage.to_display(projectile_world_pos(pd))
			var path: Array = _stage._projectile_paths.get(id, [])
			if path.is_empty() or pos.distance_to(path.back()) > PROJECTILE_PATH_MAX_STEP:
				path = [pos]
			elif pos.distance_to(path.back()) >= 2.0:
				path.append(pos)
				if path.size() > PROJECTILE_PATH_POINTS:
					path.remove_at(0)
			_stage._projectile_paths[id] = path
	for id in _stage._projectile_paths.keys():
		if not present.has(id):
			_stage._projectile_paths.erase(id)


func draw_projectiles(ci: CanvasItem) -> void:
	for id in _stage._wind_wall_dents.keys():
		if float(_stage._wind_wall_dents[id]["until"]) <= _stage._time:
			_stage._wind_wall_dents.erase(id)
	var projs = _stage.sim.get("projectiles")
	if not (projs is Array):
		return
	var low := _stage.is_low_effects()
	for p in projs:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var owner = _stage._views.get(str(pd.get("owner_id", "")))
		var body_k := _stage._body_vfx_scale(owner)
		var pos: Vector2 = _stage.to_display(projectile_world_pos(pd)) + Vector2(0, -ArenaStage.BODY_HEIGHT * body_k)
		var vel: Vector2 = _stage.dir_to_display(ArenaStage._vec(pd.get("velocity", Vector2.RIGHT)))
		var mid: String = str(pd.get("move_id", ""))
		var m := _stage._move(mid)
		var col: Color = ArenaStage.TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
		# Shape and trail come from profile.travel, or from the type.
		var profile_id: String = _stage.get_vfx_profile_id(mid)
		var travel: Dictionary = _stage.get_vfx_library().travel(profile_id)
		var recipe := str(pd.get("shape", ""))
		var shape := ArenaStage._projectile_shape(str(travel.get("shape", "orb")) if recipe.is_empty() else recipe, str(m.get("type", "normal")))
		var trail: String = str(travel.get("trail", "line"))
		var weight := int(pd.get("weight", 1))
		var pattern := str(pd.get("pattern", ""))
		var branch := bool(pd.get("split_child", false))
		var primary := bool(pd.get("split_center", false))
		var water_flank: bool = pd.get("followup_style") == "water_flank"
		var traced := pattern in ["homing", "curve", "return", "ricochet", "fox_fire"] or branch or primary or water_flank
		var reflected := bool(pd.get("deflected", false))
		if primary:
			col = col.lightened(0.43)
		var edge := _stage._side_color(str(pd.get("side", ""))) if reflected else col
		if reflected:
			col = edge.lightened(0.30)
		var size_k: float = float(travel.get("size", 1.0)) * (1.14 if low else 1.26) * body_k * (1.0 + 0.22 * (weight - 1))
		if pattern == "wave":
			size_k *= 1.17
		elif branch or water_flank:
			size_k *= 0.66
		elif primary:
			size_k *= 1.12
		var dir := vel.normalized() if vel.length_squared() > 1.0 else Vector2.RIGHT
		if recipe in ["wish_star", "wish_star_core"]:
			EnergyShapes.draw_wish_star(ci, pos, dir, float(pd["age"]), recipe == "wish_star_core", edge if reflected else Color("ffd587"))
			continue
		if mid == "adventure_wing_conductor":
			var tint := edge if reflected else (Color("bce8ff") if branch else Color("ffd479"))
			EnergyShapes.draw_thunderbank(ci, pos, dir, 0.76 if branch else 1.02, tint, branch)
			continue
		if mid == "adventure_thunderbank":
			var returning := int(pd.get("bounces", 0)) == 0
			var tint := edge if reflected else (Color("95dcff") if returning else Color("ffd169"))
			EnergyShapes.draw_thunderbank(ci, pos, dir, minf(size_k, 1.65), tint, returning)
			continue
		if mid == "canon_psyshock" and pd.get("form") == "mew":
			EnergyShapes.draw_mew_psychic_shot(ci, pos, dir, branch, float(pd["age"]),
				edge if reflected else Color("f2a9e8"))
			continue
		if recipe.begins_with("rolling_rock_"):
			NatureShapes.draw_scatter_stone(ci, pos + Vector2(0, ArenaStage.BODY_HEIGHT * body_k), dir,
				recipe == "rolling_rock_core", float(pd["age"]), edge if reflected else Color("e4cda7"))
			continue
		if recipe.begins_with("jolteon_volt_"):
			var beat := int(recipe.trim_prefix("jolteon_volt_"))
			var alt := Color("ffe898") if beat % 2 == 0 else Color("f9f4d2")
			EnergyShapes.draw_volt_thread(ci, pos + Vector2(0, (float(beat % 2) - 0.5) * 5.0), dir,
				float(pd["age"]) + beat * 0.12, edge if reflected else alt)
			continue
		if recipe == "cinder_wisp":
			EnergyShapes.draw_cinder_wisp(ci, pos, dir, float(pd["age"]), edge if reflected else Color("aa71e9"))
			continue
		if pd.get("followup_style") == "time_echo":
			ci.draw_line(pos - dir * 28.0, pos, Color("9ae0cb", 0.54), 4.0, true)
			_draw_travel_shape(ci, "clod", pos, dir, Color("a3e4d0"), size_k * 0.78, _stage._time)
			continue
		if pd.has("chime_beat"):
			var beat := int(pd["chime_beat"])
			var tint: Color = [Color("e3f7f6"), Color("b3e5ff"), Color("fff0bb")][beat]
			var head := pos + Vector2(-2.0, 4.0) * size_k
			ci.draw_line(pos - dir * 22.0 * size_k, pos, Color(tint, 0.45), 2.0, true)
			ci.draw_circle(head, (3.2 + beat * 0.5) * size_k, tint)
			ci.draw_line(head + Vector2(3.0, 0.0) * size_k, head + Vector2(3.0, -12.0) * size_k, tint, 2.0, true)
			ci.draw_line(head + Vector2(3.0, -12.0) * size_k, head + Vector2(8.0, -9.0) * size_k, tint, 2.0, true)
			continue
		if mid == "adventure_volt_net":
			EnergyShapes.draw_volt_thread(ci, pos, dir, float(pd["age"]), edge if reflected else Color("ffdb77"))
			continue
		if recipe.begins_with("hex_"):
			var cast_side := -1.0 if recipe == "hex_flank_l" else (1.0 if recipe == "hex_flank_r" else 0.0)
			EnergyShapes.draw_hex_wisp(ci, pos, dir, float(pd["age"]), cast_side, edge if reflected else Color("bd85ec"))
			continue
		if mid == "canon_water_pulse@blastoise":
			EnergyShapes.draw_compressed_pulse(ci, pos, dir, float(pd["age"]), edge if reflected else Color("79dafa"))
			continue
		if mid == "adventure_magnetic_marker":
			EnergyShapes.draw_magnetic_shot(ci, pos, dir, _stage._projectile_paths.get(str(pd["id"]), []), ArenaStage.BODY_HEIGHT * body_k,
				edge if reflected else Color("93ded8"))
			continue
		if mid == "hoenn_wing_return":
			var returning := bool(pd.get("return_pass", false))
			var tint := edge if reflected else (Color("ffc6d5") if returning else Color("ed557a"))
			var trace: Array = _stage._projectile_paths.get(str(pd["id"]), [])
			for j in range(1, trace.size()):
				var alpha := float(j) / float(trace.size() - 1)
				var altitude := Vector2(0, -ArenaStage.BODY_HEIGHT * body_k)
				ci.draw_line(Vector2(trace[j - 1]) + altitude, Vector2(trace[j]) + altitude, Color(tint, 0.16 + 0.45 * alpha), 2.4 + alpha * 1.6, true)
			BodyShapes.draw_redwing_blade(ci, pos, dir, returning, tint)
			continue
		if recipe == "cinder_quill":
			BodyShapes.draw_cinder_quill(ci, pos, dir, float(pd["age"]), edge if reflected else Color("f2813a"))
			continue
		if mid == "hoenn_wake_front":
			NatureShapes.draw_deep_tide(ci, pos + Vector2(0, ArenaStage.BODY_HEIGHT * body_k), dir, float(pd["hit_radius"]), float(pd["age"]))
			continue
		if mid == "hoenn_tide_arc":
			var returning := bool(pd.get("return_pass", false))
			var rim := Color("d2fff8") if returning else Color("9ceaff")
			var wake := Color("63ead0") if returning else Color("2c73c5")
			var arc_width := 26.0 if returning else 22.0
			var flank := dir.orthogonal()
			var crest := PackedVector2Array()
			for index in 9:
				var cross := (float(index) - 4.0) / 4.0
				crest.append(pos + flank * cross * arc_width + dir * (1.0 - cross * cross) * 11.0)
			ci.draw_polyline(crest, wake, 8.0, true)
			ci.draw_polyline(crest, rim, 2.9, true)
			ci.draw_line(pos - dir * (46.0 if returning else 27.0), pos, Color(wake, 0.62), 4.0, true)
			if returning:
				for offset in [-1.0, 1.0]:
					var bubble := pos - dir * 16.0 + flank * float(offset) * 15.0
					ci.draw_circle(bubble, 2.9, Color("e5fff6", 0.85))
			continue
		var seed_offset := float(str(pd.get("id", "")).hash() % 7) * 0.05
		if recipe == "steel_wall_feather":
			BodyShapes.draw_wall_feather(ci, pos, dir, _stage._time + float(str(pd["id"]).hash() % 7) * 0.05)
			continue
		if recipe == "wind_wall":
			var hit: Dictionary = _stage._wind_wall_dents.get(str(pd["id"]), {})
			var dent := clampf((float(hit.get("until", _stage._time)) - _stage._time) / 0.22, 0.0, 1.0)
			NatureShapes.draw_wind_wall(ci, pos + Vector2(0, ArenaStage.BODY_HEIGHT * body_k), dir, float(pd["hit_radius"]), _stage._time,
				edge if reflected else Color("b5e7e6"), float(hit.get("flank", 0.0)), dent)
			continue
		if recipe == "coin":
			var coin_radius := 14.5 if mid == "canon_pay_day@persian" else 7.4
			ci.draw_line(pos - dir * coin_radius * 1.55, pos, Color(edge if reflected else Color("f4c660"), 0.48), 3.0, true)
			GlyphShapes.draw_coin(ci, pos, coin_radius, float(pd.get("age", 0.0)) * 22.0 + 0.2, 1.0)
			if reflected:
				ci.draw_arc(pos, coin_radius + 1.7, 0.0, TAU, 16, Color(edge, 0.81), 1.7, true)
			continue
		if recipe == "vine_coil":
			ci.draw_line(pos - dir * 25.0, pos, Color("72ad50", 0.85), 4.5, true)
			for j in 3:
				var leaf := pos - dir * (float(j) * 7.3) + dir.orthogonal() * sin(_stage._time * 21.0 + j * 2.0) * 5.2
				GlyphShapes.draw_orbit_item(ci, "leaf", leaf, dir.angle() + j * 0.59, 9.3 - j * 1.0, Color("b4ea73"))
			continue
		# Keep the projectile's silhouette readable. A universal glow and atlas orb
		# made unrelated moves look like the same coloured ball.
		ci.draw_set_transform(pos + Vector2(0, ArenaStage.BODY_HEIGHT), 0.0, Vector2(1.0, 0.4))
		ci.draw_circle(Vector2.ZERO, 6.0 * size_k, Color(0, 0, 0, 0.18))
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		var path: Array = _stage._projectile_paths.get(str(pd.get("id", "")), [])
		var show_path := (reflected or traced or (not low and trail != "none")) and path.size() > 1
		if show_path:
			for j in range(1, path.size()):
				var fade: float = float(j) / float(path.size() - 1)
				var opacity := (0.22 + 0.58 * fade) if traced else (0.12 + 0.36 * fade)
				ci.draw_line(path[j - 1] + Vector2(0, -ArenaStage.BODY_HEIGHT * body_k),
					path[j] + Vector2(0, -ArenaStage.BODY_HEIGHT * body_k), Color(edge, opacity),
					(1.5 + 3.3 * fade) * size_k, true)
		# The recorded arc replaces only the generic straight line; bubbles, leaves,
		# smoke and other move-specific particles keep their own silhouette.
		if not show_path or (not traced and trail != "line"):
			_draw_trail(ci, trail if not low and not reflected else "line", pos, dir, edge, size_k, _stage._time + seed_offset)
		if reflected:
			var side := dir.orthogonal() * 6.0 * size_k
			var tail := pos - dir * 15.0 * size_k
			ci.draw_polyline(PackedVector2Array([tail + side, pos, tail - side]), edge, 4.0 * size_k, true)
		if recipe == "leaf" and mid == "razor_leaf@venusaur":
			GlyphShapes.draw_orbit_item(ci, "leaf", pos, dir.angle() + float(pd.get("age", 0.0)) * 21.0, 11.0 * size_k, Color("b9ea63"))
			continue
		if recipe == "cannon_orb":
			var r := 13.0 * size_k
			ci.draw_line(pos - dir * (r * 2.8), pos, Color("ffbc4e", 0.62), r, true)
			ci.draw_circle(pos, r, Color("ffb32c", 0.42), true)
			ci.draw_circle(pos, r * 0.60, Color("fff49c"), true)
			ci.draw_circle(pos, r * 0.31, Color("fffddb"), true)
			for i in 4:
				var axis := Vector2.from_angle(float(i) * PI * 0.5 + _stage._time * 17.0)
				ci.draw_polyline(PackedVector2Array([pos + axis * r * 0.56, pos + axis * r + axis.orthogonal() * 5.0, pos + axis * r * 1.42]), Color("ffe67c"), 2.0, true)
			continue
		if shape == "water_wall":
			var rise := smoothstep(0.0, 0.25, float(pd.get("age", 0.0)))
			var lift := lerpf(0.53, 1.22, rise) if not branch else lerpf(0.38, 0.81, rise)
			NatureShapes.draw_water_wall(ci, pos + Vector2(0, ArenaStage.BODY_HEIGHT * body_k), dir, float(pd.get("hit_radius", 42.0)),
				_stage._time, 0.84 if branch else 0.97, lift)
		elif shape == "fox_flame":
			var staged := float(pd.get("hold_seconds", 0.0)) > 0.14
			var waiting := staged and float(pd["age"]) < float(pd["hold_seconds"])
			var tint := (Color("ffc7ff") if staged else Color("ef83ff")) if not reflected else edge
			var glow := 0.21 + 0.20 * smoothstep(0.14, float(pd["hold_seconds"]), float(pd["age"])) if waiting else 0.30
			ci.draw_circle(pos, 12.0, Color(tint, glow))
			EnergyShapes.ci_flame(ci, pos + Vector2(0, 6), Vector2(0.22 * sin(_stage._time * 11.0 + seed_offset), -1).normalized(),
				17.0 if waiting else 21.0, 0.94)
		else:
			_draw_travel_shape(ci, shape, pos, dir, col.lerp(edge, 0.78), size_k, _stage._time + seed_offset)
		if reflected or primary:
			ci.draw_circle(pos, 2.5 * size_k, col.lightened(0.4))


# pos is the centre of the projectile, dir its flight direction, both in display space.
func _draw_travel_shape(ci: CanvasItem, shape: String, pos: Vector2, dir: Vector2, col: Color, k: float, t: float) -> void:
	var n := Vector2(-dir.y, dir.x)
	var s := 9.0 * k
	match shape:
		"pollen":
			for i in 5:
				var dust := pos - dir * float(i) * s * 0.50 + n * sin(t * 14.0 + i * 2.1) * s * 0.52
				ci.draw_circle(dust, (3.0 - 0.31 * i) * k, Color("eaf6a4", 0.92 - 0.12 * i), true)
		"frost_blade":
			var blade := PackedVector2Array([pos - n * s * 1.35, pos + dir * s * 0.92, pos + n * s * 1.35, pos + dir * s * 0.26])
			ci.draw_colored_polygon(blade, Color("66bbdf", 0.85))
			ci.draw_polyline(PackedVector2Array([blade[0], blade[1], blade[2]]), Color("e2faff", 0.95), 2.4 * k, true)

		"ribbon":
			var ribbon := PackedVector2Array()
			for i in 9:
				var progress := float(i) / 8.0
				ribbon.append(pos - dir * progress * s * 4.2 + n * sin(progress * TAU - t * 14.0) * progress * s * 0.67)
			ci.draw_polyline(ribbon, Color(col, 0.68), 5.2 * k, true)
			ci.draw_polyline(ribbon, Color("ddfbff", 0.87), 1.9 * k, true)
			ci.draw_circle(pos, 3.5 * k, Color("e8ffff"), true)
		"feather":
			var feather := PackedVector2Array([pos + dir * s * 1.8, pos + n * s * 0.46,
				pos - dir * s * 1.33 + n * s * 0.42, pos - dir * s * 1.49, pos - n * s * 0.31])
			ci.draw_colored_polygon(feather, col.lightened(0.38))
			ci.draw_line(pos - dir * s * 1.05, pos + dir * s * 1.8, Color("f1fbff"), 1.7 * k, true)
		"bolt":
			var pts := PackedVector2Array()
			for j in 6:
				var q := float(j) / 5.0
				var jit := (5.0 if j % 2 == 0 else -5.0) * k * (1.0 if int(t * 24.0) % 2 == 0 else -1.0)
				pts.append(pos + dir * (s * 1.6 - q * s * 3.2) + n * (0.0 if j == 0 or j == 5 else jit))
			ci.draw_polyline(pts, Color(col.lightened(0.4), 1.0), 4.0 * k)
			ci.draw_polyline(pts, Color.WHITE, 1.5 * k)
		"ring":
			var rr := s * (0.9 + 0.25 * sin(t * 18.0))
			ci.draw_arc(pos, rr, 0.0, TAU, 20, col.lightened(0.3), 3.5 * k, true)
			ci.draw_arc(pos, rr * 0.55, 0.0, TAU, 16, Color(1, 1, 1, 0.8), 2.0 * k, true)
		"star":
			GlyphShapes.draw_starburst(ci, pos, s * 1.2, 5, col.lightened(0.3), 0.45)
			ci.draw_circle(pos, s * 0.3, Color.WHITE)
		"needle":
			ci.draw_line(pos - dir * s * 1.4, pos + dir * s * 1.4, col.lightened(0.3), 3.0 * k)
			ci.draw_line(pos + dir * s * 0.6, pos + dir * s * 1.4, Color.WHITE, 2.0 * k)
		"rock", "clod":
			var rot := t * 9.0
			var poly := PackedVector2Array()
			for j in 5:
				var a := rot + TAU * float(j) / 5.0
				poly.append(pos + Vector2(cos(a), sin(a)) * s * (0.8 + 0.25 * float(j % 2)))
			ci.draw_colored_polygon(poly, col.darkened(0.15) if shape == "rock" else Color("8a6a45"))
			poly.append(poly[0])
			ci.draw_polyline(poly, col.lightened(0.3), 1.5 * k)
		"wisp":
			ci.draw_circle(pos, s * 0.9, Color(col.darkened(0.4), 0.9))
			var sp := t * 8.0
			ci.draw_arc(pos, s * 1.2, sp, sp + PI * 1.2, 12, col.lightened(0.3), 2.5 * k, true)
			ci.draw_circle(pos + n * s * 0.3, s * 0.25, Color.WHITE)
		"crescent":
			var base := dir.angle()
			ci.draw_arc(pos, s * 1.2, base - 1.2, base + 1.2, 12, col.lightened(0.35), 4.0 * k, true)
			ci.draw_arc(pos - dir * s * 0.3, s * 1.0, base - 1.0, base + 1.0, 10, Color(1, 1, 1, 0.7), 1.5 * k, true)
		"shard":
			ci.draw_colored_polygon(PackedVector2Array([pos + dir * s * 1.5, pos + n * s * 0.5, pos - dir * s * 0.9, pos - n * s * 0.5]), col.lightened(0.3))
			ci.draw_line(pos - dir * s * 0.6, pos + dir * s * 1.2, Color.WHITE, 1.5 * k)
		"fist":
			ci.draw_rect(Rect2(pos - Vector2(s, s) * 0.7, Vector2(s, s) * 1.4), col)
			ci.draw_rect(Rect2(pos - Vector2(s, s) * 0.7, Vector2(s, s) * 1.4), Color.WHITE, false, 1.5 * k)
		"blob":
			ci.draw_circle(pos, s * 0.95, col.darkened(0.1))
			ci.draw_circle(pos + Vector2(-s * 0.3, -s * 0.3), s * 0.3, Color(1, 1, 1, 0.7))
		"flame":
			var flick := 1.0 + 0.15 * sin(t * 30.0)
			ci.draw_colored_polygon(PackedVector2Array([pos + dir * s * 1.1, pos + n * s * 0.75, pos - dir * s * 1.6 * flick, pos - n * s * 0.75]), col)
			ci.draw_circle(pos + dir * s * 0.2, s * 0.45, Color(1, 0.95, 0.7))
		"droplet":
			ci.draw_circle(pos, s * 0.8, col.lightened(0.15))
			ci.draw_colored_polygon(PackedVector2Array([pos - dir * s * 1.6, pos + n * s * 0.7, pos - n * s * 0.7]), col.lightened(0.15))
			ci.draw_circle(pos + dir * s * 0.2 - n * s * 0.25, s * 0.22, Color.WHITE)
		"leaf":
			var spin := t * 14.0
			var d2 := Vector2(cos(spin), sin(spin))
			GlyphShapes.draw_orbit_item(ci, "leaf", pos, spin, s * 1.1, col)
			ci.draw_line(pos - d2 * s, pos + d2 * s, col.darkened(0.3), 1.0)
		_:
			ci.draw_circle(pos, 7.0 * k, col)
			ci.draw_circle(pos, 3.0 * k, Color.WHITE)


func _draw_trail(ci: CanvasItem, trail: String, pos: Vector2, dir: Vector2, col: Color, k: float, t: float) -> void:
	var back := -dir
	var n := Vector2(-dir.y, dir.x)
	match trail:
		"none":
			return
		"sparks":
			for j in 3:
				var q := pos + back * (10.0 + 9.0 * float(j)) * k
				var jit := n * (5.0 if (j + int(t * 20.0)) % 2 == 0 else -5.0) * k
				ci.draw_line(q, q + back * 7.0 * k + jit, Color(col.lightened(0.5), 0.8 - 0.2 * float(j)), 2.0)
		"smoke", "dust":
			for j in 3:
				var q2 := pos + back * (12.0 + 10.0 * float(j)) * k + n * sin(t * 8.0 + float(j)) * 3.0
				var gc := Color(0.4, 0.4, 0.4, 0.35 - 0.1 * float(j)) if trail == "smoke" else Color(0.75, 0.62, 0.45, 0.4 - 0.1 * float(j))
				ci.draw_circle(q2, (5.0 + 2.0 * float(j)) * k, gc)
		"bubbles":
			for j in 3:
				var q3 := pos + back * (12.0 + 9.0 * float(j)) * k + n * sin(t * 6.0 + float(j) * 2.0) * 4.0
				ci.draw_arc(q3, (2.5 + float(j)) * k, 0.0, TAU, 10, Color(col.lightened(0.4), 0.7 - 0.15 * float(j)), 1.5, true)
		"leaves":
			for j in 2:
				var q4 := pos + back * (14.0 + 12.0 * float(j)) * k
				GlyphShapes.draw_orbit_item(ci, "leaf", q4, t * 10.0 + float(j), 4.0 * k, Color(col, 0.6 - 0.2 * float(j)))
		"ghost":
			for j in 3:
				ci.draw_circle(pos + back * (10.0 + 9.0 * float(j)) * k, (8.0 - 2.0 * float(j)) * k, Color(col, 0.25 - 0.06 * float(j)))
		"sparkle":
			for j in 3:
				var q5 := pos + back * (12.0 + 10.0 * float(j)) * k + n * (4.0 if j % 2 == 0 else -4.0) * k
				GlyphShapes.draw_starburst(ci, q5, 3.5 * k, 4, Color(1, 1, 1, 0.8 - 0.2 * float(j)), 0.4)
		"wind":
			for j in 2:
				var q6 := pos + back * (10.0 + 12.0 * float(j)) * k
				ci.draw_arc(q6, 6.0 * k, dir.angle() + PI * 0.6, dir.angle() + PI * 1.4, 8, Color(col.lightened(0.4), 0.6 - 0.2 * float(j)), 2.0, true)
		"spiral":
			var sp := t * 12.0
			for j in 4:
				var q7 := pos + back * (8.0 + 7.0 * float(j)) * k + n * sin(sp + float(j)) * 6.0 * k
				ci.draw_circle(q7, 2.5 * k, Color(col.lightened(0.3), 0.7 - 0.15 * float(j)))
		_:
			ci.draw_line(pos, pos + back * 26.0 * k, Color(col, 0.35), 8.0 * k)
			ci.draw_line(pos, pos + back * 14.0 * k, Color(col.lightened(0.4), 0.6), 4.0 * k)
