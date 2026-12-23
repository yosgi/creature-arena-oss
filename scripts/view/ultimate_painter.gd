extends RefCounted

# Draws the lasting parts of ultimates every frame: zones, beams, clones, throws, tethers and stances, from the state of
# the simulation.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const UltimateFx := preload("res://scripts/view/ultimate_fx.gd")
const TelegraphPainter := preload("res://scripts/view/telegraph_painter.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")
const BodyShapes := preload("res://scripts/view/body_shapes.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

var _stage: ArenaStage
var _ult_fx: UltimateFx
var _telegraphs: TelegraphPainter


func _init(p_stage: ArenaStage, ult_fx: UltimateFx, telegraphs: TelegraphPainter) -> void:
	_stage = p_stage
	_ult_fx = ult_fx
	_telegraphs = telegraphs


func _draw_crosswind(ci: CanvasItem, center: Vector2, radius: float, axis: Vector2, opacity: float) -> void:
	ci.draw_circle(center, radius, Color("b2865c", 0.22 * opacity))
	var side := axis.orthogonal()
	for lane in (9 if _stage.is_low_effects() else 17):
		var across := (fposmod(float(lane) * 0.618, 1.0) * 1.8 - 0.9) * radius
		var half := sqrt(maxf(0.0, radius * radius - across * across))
		var slide := fposmod(_stage._time * 1.33 + float(lane) * 0.279, 1.0)
		var tail := lerpf(-half, half, slide)
		var head := minf(half, tail + 11.0 + float(lane % 4) * 3.0)
		var fade := sin(slide * PI) * opacity
		var lane_center := center + side * across
		var root := lane_center + axis * tail
		var end := lane_center + axis * head
		ci.draw_polyline(PackedVector2Array([root, root.lerp(end, 0.58) + side * sin(slide * PI) * 3.3, end]),
			Color("f6d495", 0.74 * fade), 1.8, true)


func draw_field_zones(ci: CanvasItem) -> void:
	var source: Variant = _stage.sim.get("field_zones")
	if not source is Array:
		return
	for field in source:
		if not field is Dictionary:
			continue
		var kind := str(field.get("kind", ""))
		var center := _stage.to_display(ArenaStage._vec(field.get("center", Vector2.ZERO)))
		var radius := float(field.get("radius", 100.0))
		var duration := maxf(0.1, float(field.get("duration", 7.0)))
		var fraction := clampf(float(field.get("time_left", 0.0)) / duration, 0.0, 1.0)
		var col: Color = ArenaStage.TERRAIN_COLORS.get(kind, Color.WHITE)
		if kind == "ember_pool":
			EnergyShapes.draw_ember_pool(ci, center, radius, duration * (1.0 - fraction), minf(1.0, fraction * 5.0))
			continue
		if kind == "fire_vortex":
			draw_fire_vortex(ci, field, false)
			continue
		if kind == "mudflat":
			var opacity := minf(1.0, fraction * 5.0)
			ci.draw_circle(center, radius, Color("665843", 0.44 * opacity))
			ci.draw_arc(center, radius, 0.0, TAU, 40, Color(col, 0.60 * opacity), 2.5, true)
			for i in (8 if _stage.is_low_effects() else 16):
				var angle := float(i) * 2.40
				var bubble := center + Vector2.from_angle(angle) * radius * sqrt(fposmod(i * 0.63, 1.0)) * 0.84
				var pulse := fposmod(_stage._time * 0.55 + i * 0.71, 1.0)
				ci.draw_arc(bubble, 2.0 + pulse * 7.0, 0.0, TAU, 12, Color("c9b998", 0.36 * (1.0 - pulse) * opacity), 1.5, true)
			continue
		if kind == "sand_trap":
			var owner = _stage._views.get(str(field.get("follow_id", "")))
			if owner != null and owner.visible:
				center = owner.position
			var opacity := minf(1.0, fraction * 6.0)
			if field.has("crosswind_axis"):
				_draw_crosswind(ci, center, radius, _stage.dir_to_display(ArenaStage._vec(field["crosswind_axis"])).normalized(), opacity)
				continue
			ci.draw_circle(center, radius, Color("a27852", 0.28 * opacity))
			ci.draw_arc(center, radius, 0.0, TAU, 54, Color("d5b182", 0.47 * opacity), 2.8, true)
			for grain in (28 if _stage.is_low_effects() else 65):
				var distance := sqrt(fposmod(float(grain) * 0.618, 1.0)) * radius * 0.96
				var angle := float(grain) * 2.399 + _stage._time * lerpf(1.3, 0.42, distance / radius)
				var grain_at := center + Vector2.from_angle(angle) * distance
				var grain_tint := Color("f7d894", (0.32 + 0.10 * (grain % 4)) * opacity)
				var scrape := Vector2.from_angle(angle).orthogonal()
				ci.draw_line(grain_at - scrape * (1.7 + grain % 3), grain_at, grain_tint, 1.4, true)
			continue
		if UltimateFx.quiet_signature_field(str(field.get("move_id", ""))):
			ci.draw_circle(center, radius, Color(col, 0.045 * fraction))
			for segment in 12:
				var angle := TAU * float(segment) / 12.0
				ci.draw_arc(center, radius, angle, angle + 0.18, 5, Color(col, 0.32 * fraction), 1.5, true)
			continue
		ci.draw_circle(center, radius, Color(col, (0.055 if kind == "time_room" else 0.11) * fraction))
		ci.draw_arc(center, radius, 0.0, TAU, 48, Color(col, 0.65 * fraction), 3.0)
		if kind == "time_room":
			var dial := Color(col.lightened(0.25), 0.75 * fraction)
			var hand_count := 12
			for i in hand_count:
				var direction := Vector2.UP.rotated(TAU * float(i) / float(hand_count))
				ci.draw_line(center + direction * radius * 0.84, center + direction * radius * 0.94, dial, 2.0)
			var interval := float(_stage._move(str(field.get("move_id", ""))).get("field_tick_interval", 0.0))
			if interval > 0.0:
				var step := int(field.get("pulse_index", 0))
				var next := clampf(1.0 - float(field.get("pulse_left", interval)) / interval, 0.0, 1.0)
				var hand := Vector2.UP.rotated((float(step) + smoothstep(0.45, 1.0, next)) * TAU / 12.0)
				var flash := (1.0 - smoothstep(0.0, 0.42, next)) * fraction if step > 0 else 0.0
				var lit := Vector2.UP.rotated(float(step) * TAU / float(hand_count))
				ci.draw_line(center + lit * radius * 0.81, center + lit * radius * 0.97, Color("d4fff0", flash * 0.94), 5.0, true)
				ci.draw_line(center, center + hand * radius * 0.82, dial, 3.1, true)
				var slow_hand := Vector2.UP.rotated((float(step) + next) * TAU / 30.0)
				ci.draw_line(center, center + slow_hand * radius * 0.47, Color("d3adce", 0.69 * fraction), 4.0, true)
				ci.draw_circle(center, 3.0, dial)
			else:
				ci.draw_line(center, center + Vector2.UP.rotated(-_stage._time * 1.8) * radius * 0.6, dial, 3.0)
				ci.draw_line(center, center + Vector2.UP.rotated(-_stage._time * 0.47) * radius * 0.38, dial, 4.0)
		elif kind == "electric" or kind == "ice" or kind == "lava":
			for i in 8:
				var angle := TAU * float(i) / 8.0 + _stage._time * (0.5 if kind == "electric" else 0.15)
				var p := center + Vector2.RIGHT.rotated(angle) * radius * 0.68
				ci.draw_circle(p, 3.0, Color(col, 0.7 * fraction))


func draw_fire_vortex(ci: CanvasItem, field: Dictionary, front: bool) -> void:
	var center := _stage.to_display(ArenaStage._vec(field["center"]))
	var actor = _stage._views.get(str(field.get("follow_id", "")))
	if actor != null and actor.visible:
		center = actor.position
	var left := float(field["time_left"])
	var age := float(field["duration"]) - left
	var alpha := smoothstep(0.0, 0.13, age) * minf(1.0, left / 0.22)
	EnergyShapes.draw_fire_vortex(ci, center, float(field["radius"]), age, alpha, front)


func draw_healing_auras(ci: CanvasItem) -> void:
	var source: Variant = _stage.sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary or str(effect.get("pattern", "")) != "healing":
			continue
		var view = _stage._views.get(str(effect.get("owner_id", "")))
		if view != null and view.visible:
			var radius := float(effect.get("radius", 90.0))
			ci.draw_circle(view.position, radius, Color(ArenaStage.HEAL_COLOR, 0.06))
			ci.draw_arc(view.position, radius, 0.0, TAU, 48, Color(ArenaStage.HEAL_COLOR, 0.55), 2.0)


func draw_ultimate_clones(ci: CanvasItem) -> void:
	var source: Variant = _stage.sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary:
			continue
		var tandem: bool = _stage._move(str(effect["move_id"])).get("pulse_fx") == "tandem_fists"
		if not tandem and str(effect.get("pattern", "")) not in ["clones", "copy_echo"]:
			continue
		var v = _stage._views.get(str(effect.get("owner_id", "")))
		if v == null or not v.visible or not v.is_drawable():
			continue
		var age := float(effect.get("age", 0.0))
		if tandem:
			var phase := age / float(effect["interval"])
			if phase < 1.28:
				# The front-facing attack cell includes the child's visible head in the pouch.
				var pouch: Vector2 = v.position - Vector2(0, ArenaStage.BODY_HEIGHT * 0.38)
				var focus := _stage.to_display(ArenaStage._vec(effect["center"]))
				var axis := pouch.direction_to(focus)
				var launch := smoothstep(0.22, 0.94, phase)
				var at := pouch.lerp(focus - Vector2(0.0, 13.0), launch * 0.82)
				at += axis.orthogonal() * sin(PI * launch) * 25.0 - Vector2(0.0, sin(PI * launch) * 16.0)
				var alpha := smoothstep(0.04, 0.27, phase) * (1.0 - smoothstep(1.02, 1.28, phase))
				# Loaded at run time: the sprite is part of the optional art package.
				var tex_path := "res://assets/pokemon/kangaskhan/Attack-Anim.png"
				var tex: Texture2D = load(tex_path) if ResourceLoader.exists(tex_path) else null
				if tex != null:
					ci.draw_texture_rect_region(tex, Rect2(at - Vector2(9, 7.5), Vector2(18, 15)), Rect2(33, 41, 6, 5), Color(1.0, 1.0, 1.0, alpha))
				if launch > 0.24:
					ci.draw_line(at, at - axis * 15.0, Color("c9efff", alpha * 0.7), 2.0, true)
			continue
		if effect["pattern"] == "copy_echo":
			var path := str(effect.get("echo_sprite", ""))
			if path != "":
				var echo = _stage.sprites.get_sprite_set(path, Color.WHITE)
				var animation = echo.get_anim("attack")
				if animation != null:
					var beat := fposmod(age, float(effect["interval"])) / float(effect["interval"])
					var offset := _stage.to_display(ArenaStage._vec(effect["origin"])).lerp(_stage.to_display(ArenaStage._vec(effect["center"])), sin(PI * beat) * 0.50)
					var frame: Texture2D = animation.get_frame(v.dir, animation.impact_time() * beat, false)
					if frame != null:
						var image_rect: Rect2 = v.sprite_rect(frame, v.current_scale() * 0.90, echo)
						image_rect.position += offset - v.position
						ci.draw_texture_rect(frame, image_rect, false, Color(0.88, 0.80, 1.0, 0.78 * (1.0 - smoothstep(0.46, 0.60, age))))
			continue
		if bool(effect.get("surround", false)):
			var beat := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			var strike := smoothstep(0.56, 1.0, beat)
			if int(effect["pulse"]) > 0:
				strike = maxf(strike, 1.0 - smoothstep(0.0, 0.23, beat))
			var center := _stage.to_display(ArenaStage._vec(effect["center"]))
			var animation = v.sprites.get_anim("attack") if v.sprites != null else null
			if animation == null:
				continue
			var alpha := minf(1.0, age / 0.08) * (1.0 - smoothstep(1.29, 1.50, age))
			var pulse := int(effect["pulse"]) - (1 if beat < 0.3 else 0)
			var attacker := posmod(pulse * 5, 6)
			for i in 6:
				var direction := Vector2.from_angle(TAU * float(i) / 6.0 + 0.26)
				var lunge := strike if i == attacker else 0.0
				var radius := float(effect["radius"]) * lerpf(1.20, 0.58, lunge)
				var at := center + direction * radius
				if lunge > 0.53:
					var near := at.lerp(center, 0.56)
					ci.draw_line(at - Vector2(0, 15), near - Vector2(0, 15), Color("ffe0ec", alpha * lunge * 0.82), 3.2, true)
				var frame: Texture2D = animation.get_frame(SpriteLibrary.dir_index(-direction), animation.impact_time() * lunge, false)
				if frame != null:
					var image_rect: Rect2 = v.sprite_rect(frame, v.current_scale() * 0.75)
					image_rect.position += at - v.position
					ci.draw_texture_rect(frame, image_rect, false, Color(1.0, 0.79, 0.93, (0.57 + lunge * 0.43) * alpha))
			continue
		var tex: Texture2D = v.current_texture()
		if tex == null:
			continue
		for i in 3:
			var angle := TAU * float(i) / 3.0 + age * 0.8
			var offset := Vector2.RIGHT.rotated(angle) * 60.0
			var rect: Rect2 = v.posed_rect(tex, v.current_scale() * 0.88)
			rect.position += offset
			ci.draw_texture_rect(tex, rect, false, Color(0.75, 0.95, 1.0, 0.48))


func _draw_sweeping_beam(ci: CanvasItem, effect: Dictionary, move_id: String, color: Color) -> void:
	if effect.get("clash_retreat", false) and UltimatePatterns.beam_guarded(effect):
		return
	var move := _stage._move(move_id)
	var paths := UltimatePatterns.beam_paths(UltimatePatterns.beam_geometry(effect), move, _stage.arena_size)
	if not UltimatePatterns.beam_visible(effect, move):
		var left := float(effect["next_pulse"]) - float(effect["age"])
		if move_id == "johto_ampharos_zap_cannon" and left < 0.34:
			var lamp = _stage._views.get(str(effect["owner_id"]))
			if lamp != null and lamp.visible:
				var tail: Vector2 = _stage._body(lamp, 0.57) - SpriteLibrary.dir_vector(lamp.dir) * lamp.radius * 0.74
				var charge := 1.0 - clampf(left / 0.34, 0.0, 1.0)
				ci.draw_circle(tail, 4.8 + charge * 5.5, Color("fed676", 0.71 + charge * 0.27))
		if move_id == "hoenn_vanishing_beam" and int(effect["pulse"]) < int(move["pulse_count"]) and left <= 0.23:
			for lane in paths:
				var lane_from := _stage.to_display(ArenaStage._vec(lane["origin"]))
				var heading := _stage.dir_to_display(ArenaStage._vec(lane["direction"]))
				var lane_len := float(lane["length"])
				var opacity := lerpf(0.27, 0.66, 1.0 - clampf(left / 0.23, 0.0, 1.0))
				TelegraphPainter.draw_lane_outline(ci, lane_from, heading, lane_len, float(lane["width"]), Color("bbecff", opacity))
		return
	var caster = _stage._views.get(str(effect["owner_id"]))
	var altitude := ArenaStage.BODY_HEIGHT
	for i in paths.size():
		var ray := paths[i]
		var feet := _stage.to_display(ArenaStage._vec(ray["origin"]))
		var axis := _stage.dir_to_display(ArenaStage._vec(ray["direction"]))
		var length := float(ray["length"])
		var width := float(ray["width"])
		var reflected: bool = i > 0 and move.get("beam_layout") == "bounce"
		var detached: bool = i > 0 and (reflected or move.get("beam_layout") == "segmented")
		var muzzle := feet - Vector2(0, altitude) if detached else _stage._beam_muzzle(caster, feet, axis)
		var forehead := move_id == "canon_hydro_pump" and caster != null and not detached
		if forehead:
			muzzle = feet - Vector2(0, caster.head_height() * 0.91) + axis * caster.radius * 0.43
			ci.draw_circle(muzzle, 4.2, Color("fff1be", 0.91))
		altitude = feet.y - muzzle.y
		var tip := feet + axis * length - Vector2(0, altitude)
		_telegraphs.fill_rect_dir(ci, feet, axis, length, width, Color(color, 0.16 if forehead else 0.10))
		var beam_color := color
		if reflected and move_id == "johto_lugia_aeroblast":
			beam_color = Color("a0efd6")
		NatureShapes.draw_tracking_stream(ci, muzzle, tip, width * (0.50 if forehead else 1.0),
			-_stage._time if reflected else _stage._time, beam_color, String(move["beam_style"]))
		if reflected:
			ci.draw_arc(muzzle, 14.0 + 4.0 * sin(_stage._time * 14.0), axis.angle() - 1.61, axis.angle() + 1.61,
				22, Color(beam_color.lightened(0.60), 0.77), 3.6, true)


func draw_recoiling_beams(ci: CanvasItem) -> void:
	for i in range(_stage._beam_locks.size() - 1, -1, -1):
		if float(_stage._beam_locks[i]["end"]) <= _stage._time:
			_stage._beam_locks.remove_at(i)
			continue
		var ev: Dictionary = _stage._beam_locks[i]["event"]
		var a = _stage._views.get(str(ev["caster_id"]))
		var b = _stage._views.get(str(ev["reply_id"]))
		if a == null or b == null or not a.visible or not b.visible:
			continue
		var point := _stage.to_display(ArenaStage._vec(ev["position"]))
		var drift := sin((_stage._time - float(_stage._beam_locks[i]["start"])) * TAU * 0.9) * 10.0
		var struggle: Vector2 = a.position.direction_to(b.position) * drift
		var contact := point + struggle - Vector2(0.0, (a.head_height() + b.head_height()) * 0.38)
		var ids := [String(ev["move_id"]), String(ev["reply_move_id"])]
		var fighters := [a, b]
		for side in 2:
			var actor = fighters[side]
			var axis: Vector2 = actor.position.direction_to(point)
			var mid: String = ids[side]
			var muzzle := _stage._beam_muzzle(actor, actor.position, axis)
			var move := _stage._move(mid)
			var style := String(move.get("beam_style", "energy"))
			var color := _stage._move_color(mid)
			if move.get("beam_layout") == "twin":
				var gap := axis.orthogonal() * 13.0
				NatureShapes.draw_tracking_stream(ci, muzzle + gap, contact, 26.0, _stage._time, color, style)
				NatureShapes.draw_tracking_stream(ci, muzzle - gap, contact, 26.0, _stage._time, color, style)
			else:
				NatureShapes.draw_tracking_stream(ci, muzzle, contact, 36.0, _stage._time, color, style)
		if ev.has("clash_id"):
			EnergyShapes.draw_beam_struggle(ci, contact, a.position.direction_to(b.position), drift, _stage._time)


func toss_height(effect: Dictionary, uid: String) -> float:
	var progress := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var has_rescue := bool(_stage._move(str(effect["move_id"])).get("ally_can_break_grab", false))
	var rise := smoothstep(0.45, 0.68, progress) if has_rescue else smoothstep(0.18, 0.57, progress)
	var drop := 1.0 - smoothstep(0.72 if has_rescue else 0.66, 1.0, progress)
	var height := 78.0 if uid == str(effect["owner_id"]) else 96.0
	return rise * drop * height


func draw_toss_sprite(ci: CanvasItem, view, effect: Dictionary) -> void:
	var p := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var has_rescue := bool(_stage._move(str(effect["move_id"])).get("ally_can_break_grab", false))
	if _stage._move(str(effect["move_id"])).get("pulse_fx") == "pincer_toss":
		view.draw_sprite(ci, _stage._time)
		return
	var angle := TAU * smoothstep(0.56 if has_rescue else 0.36, 0.91 if has_rescue else 0.88, p)
	var pivot: Vector2 = (_stage._body(view) + _stage.to_display(Vector2(effect["center"]))) * 0.5 - Vector2(0, view.hop_height)
	ci.draw_set_transform(pivot - pivot.rotated(angle), angle)
	view.draw_sprite(ci, _stage._time)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_toss_motion(ci: CanvasItem, effect: Dictionary) -> void:
	var caster = _stage._views.get(str(effect["owner_id"]))
	var grabbed = _stage._views.get(str(effect["grabbed_id"]))
	if caster == null or grabbed == null or not caster.visible or not grabbed.visible:
		return
	var p := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	if effect.get("rescued", false):
		return
	var has_rescue := bool(_stage._move(str(effect["move_id"])).get("ally_can_break_grab", false))
	if has_rescue and p < 0.8:
		_draw_grab_jaw(ci, grabbed, _stage.dir_to_display(ArenaStage._vec(effect["direction"])), p)
	if _stage._move(str(effect["move_id"])).get("pulse_fx") == "pincer_toss":
		var held: Vector2 = _stage._body(grabbed) - Vector2(0, grabbed.hop_height)
		var grip: Vector2 = _stage.dir_to_display(ArenaStage._vec(effect["direction"]))
		BodyShapes.draw_pinsir_hold(ci, held, grip, 54.0, p)
		return
	var arc_start := 0.56 if has_rescue else 0.22
	if p < arc_start or p > 0.94:
		return
	var center: Vector2 = (_stage._body(caster) + _stage._body(grabbed)) * 0.5 - Vector2(0, (caster.hop_height + grabbed.hop_height) * 0.5)
	var fade := smoothstep(arc_start, 0.73 if has_rescue else 0.44, p) * (1.0 - smoothstep(0.77 if has_rescue else 0.72, 0.95, p))
	var angle := p * TAU * 2.0
	ci.draw_arc(center, 37.0, angle, angle + PI * 0.87, 24, Color("ee9a5f", fade * 0.68), 4.0, true)
	ci.draw_arc(center, 30.0, angle + 0.35, angle + PI * 0.73, 18, Color("ffe3ae", fade * 0.85), 2.0, true)


func _draw_grab_jaw(ci: CanvasItem, grabbed, heading: Vector2, progress: float) -> void:
	var body: Vector2 = _stage._body(grabbed) - Vector2(0, grabbed.hop_height)
	BodyShapes.draw_mawile_jaw(ci, body, heading, 45.0, smoothstep(0.0, 0.18, progress), 1.0 - smoothstep(0.66, 0.80, progress))


func _draw_shadow_tether(ci: CanvasItem, effect: Dictionary) -> void:
	if effect.get("cut", false):
		return
	var caster = _stage._views.get(str(effect["owner_id"]))
	var target = _stage._views.get(str(effect["target_id"]))
	if caster == null or target == null or not caster.visible or not target.visible:
		return
	var from: Vector2 = _stage._body(caster)
	var to: Vector2 = _stage._body(target)
	var normal := from.direction_to(to).orthogonal()
	var rope := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		rope.append(UltimatePatterns.tether_point(from, to, effect, t))
	ci.draw_polyline(rope, Color("442459", 0.9), 5.0, true)
	ci.draw_polyline(rope, Color("d8a9fa", 0.92), 2.0, true)
	for i in [3, 6, 9]:
		var at := rope[i]
		ci.draw_line(at - normal * 3.0, at + normal * 3.0, Color("f7dbff", 0.8), 1.5, true)


func _draw_flame_breath(ci: CanvasItem, effect: Dictionary) -> void:
	var caster = _stage._views.get(str(effect["owner_id"]))
	if caster == null or not caster.breath_active:
		return
	var cone := UltimatePatterns.breath_geometry(effect, _stage.arena_size)
	var feet := _stage.to_display(ArenaStage._vec(cone["origin"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(cone["direction"]))
	var length := float(cone["length"])
	var half := float(cone["half_angle"])
	var muzzle := feet - Vector2(0, caster.head_height() * 0.68)
	var fade := 1.0 - smoothstep(float(effect["duration"]) - 0.10, float(effect["duration"]), float(effect["age"]))
	_telegraphs.fill_cone(ci, feet, axis.angle(), half, length, Color("ff9b4a", fade * 0.17))
	match str(effect.get("move_id", "")):
		"adventure_ember_breath":
			EnergyShapes.draw_ground_flame_fan(ci, feet + axis * 8.0, axis, length, half, _stage._time, fade)
		"adventure_kiln_breath":
			EnergyShapes.draw_flame_breath(ci, muzzle + axis * caster.radius * 0.39, axis, length, half, _stage._time, fade, true)
		_:
			EnergyShapes.draw_flame_breath(ci, muzzle, axis, length, half, _stage._time, fade)


func _draw_reaction_object(ci: CanvasItem, effect: Dictionary) -> void:
	if effect.get("spent", false):
		return
	var phase := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	if effect["pattern"] == UltimatePatterns.REPRISAL:
		var owner = _stage._views.get(str(effect["owner_id"]))
		if owner != null and owner.visible and effect.get("charged", false):
			var axis := SpriteLibrary.dir_vector(owner.dir)
			var at := _stage._body(owner) + axis * 11.0
			ci.draw_arc(at, 17.0, axis.angle() - 0.82, axis.angle() + 0.82, 12, Color("ffd583", 0.76), 3.0, true)
		return
	var at := _stage.to_display(ArenaStage._vec(effect["center"]))
	if effect["pattern"] == UltimatePatterns.SPORE:
		var fall := smoothstep(0.0, 0.20, float(effect["age"]))
		var seed_index := float(effect.get("seed", 0))
		var breath := 0.5 + 0.5 * sin(_stage._time * 7.0 + seed_index)
		var bulge := 1.0 + breath * 2.0
		var fade := 1.0 - smoothstep(0.86, 1.0, phase)
		ci.draw_circle(at, float(effect["radius"]), Color("7c9b4e", 0.24 * fade * fall))
		ci.draw_arc(at, float(effect["radius"]), 0.0, TAU, 24, Color("d8eb85", 0.60 * fade * fall), 1.5, true)
		at.y -= (1.0 - fall) * (18.0 + seed_index * 4.0)
		ci.draw_circle(at + Vector2(0, -6), 10.0 + bulge, Color("474c32"))
		for i in 5:
			var seed := at + Vector2.from_angle(float(i) * 2.4) * (bulge + 3.0) - Vector2(0, 7)
			ci.draw_circle(seed, 3.6, Color("bdd583"))
			ci.draw_circle(seed - Vector2(1.1, 1.0), 1.2, Color("eff5b4"))
		return
	var rise := smoothstep(0.0, 0.22, float(effect["age"]))
	var fade := 1.0 - smoothstep(0.82, 1.0, phase)
	for i in range(-2, 3):
		var p := at + Vector2(float(i) * 7.0, float(abs(i)) * 2.0)
		var h := (31.0 - absf(float(i)) * 6.0) * rise
		var slab := PackedVector2Array([p + Vector2(-9, 3), p + Vector2(-5, -h), p + Vector2(4, -h - 3.0), p + Vector2(8, -2)])
		ci.draw_colored_polygon(slab, Color("5d3730", 0.9 * fade))
		ci.draw_line(slab[1], slab[2], Color("f89458", fade), 2.0, true)


func _draw_reflect_stance(ci: CanvasItem, effect: Dictionary) -> void:
	var owner = _stage._views.get(str(effect["owner_id"]))
	if owner == null or not owner.visible or int(effect["charges"]) <= 0:
		return
	var profile := _stage._attack_profile(str(effect["owner_id"]), str(effect["move_id"]))
	var radius: float = owner.radius + float(profile.get("reach", 65.0))
	var axis := _stage.dir_to_display(ArenaStage._vec(effect["direction"])).normalized()
	var center: Vector2 = _stage._body(owner)
	var amber := float(effect["age"]) < float(effect["ready_at"])
	var fade := clampf((float(effect["duration"]) - float(effect["age"])) * 7.0, 0.0, 1.0)
	var tint := Color("f6db9d") if amber else Color("d7afff")
	var rim := PackedVector2Array()
	var half := deg_to_rad(float(profile.get("arc", 140.0)) * 0.5)
	for i in 9:
		rim.append(center + axis.rotated(lerpf(-half, half, float(i) / 8.0)) * radius)
	for i in range(1, rim.size()):
		ci.draw_colored_polygon(PackedVector2Array([center, rim[i - 1], rim[i]]), Color(tint, 0.07 * fade))
	ci.draw_polyline(rim, Color("4e355f", 0.76 * fade), 7.0, true)
	ci.draw_polyline(rim, Color(tint, 0.9 * fade), 2.4, true)
	if int(effect["charges"]) == 1:
		var tip := rim[4]
		var tangent := axis.orthogonal()
		var crack := PackedVector2Array([tip + tangent * 12.0, tip - axis * 12.0 + tangent * 3.0,
			tip - axis * 6.0 - tangent * 2.0, tip - axis * 24.0 - tangent * 13.0])
		ci.draw_polyline(crack, Color("fff2db", fade * 0.93), 2.6, true)


func _draw_sky_flight(ci: CanvasItem, effect: Dictionary) -> void:
	var uid := str(effect["owner_id"])
	var actor = _stage._views.get(uid)
	if actor == null or not actor.visible:
		return
	var points: PackedVector2Array = _stage._sky_wakes.get(uid, PackedVector2Array())
	for i in range(1, points.size()):
		var opacity := float(i) / float(points.size() - 1)
		var side := points[i - 1].direction_to(points[i]).orthogonal()
		var swerve := sin(_stage._time * 12.0 - float(i) * 0.55) * 9.0
		ci.draw_line(points[i - 1], points[i], Color("207d60", 0.24 + opacity * 0.49), 2.0 + opacity * 12.0, true)
		ci.draw_line(points[i - 1] + side * swerve, points[i] + side * swerve, Color("8ff2a7", opacity * 0.76), 2.0 + opacity * 3.8, true)
		if i % 3 == 0:
			ci.draw_circle(points[i] - side * swerve, 1.9 + opacity * 2.0, Color("eefb99", opacity * 0.79), true)
	if effect.has("flight_aim"):
		var heading := _stage.dir_to_display(ArenaStage._vec(effect["direction"]))
		var origin: Vector2 = actor.position + heading * actor.radius * 0.62
		var height: float = actor.head_height() * 0.86
		var aim := _stage.to_display(ArenaStage._vec(effect["flight_aim"]))
		var tip := origin + origin.direction_to(aim) * minf(origin.distance_to(aim), float(_stage._move(str(effect["move_id"]))["flight_ray_range"]))
		var strength := 1.0 - clampf((float(effect["next_pulse"]) - float(effect["age"])) / 0.19, 0.0, 1.0)
		var eye: Vector2 = actor.position + _stage._sky_eye_offset(actor, SpriteLibrary.dir_vector(actor.dir))
		ci.draw_line(eye, tip - Vector2(0, height * 0.56), Color("d4f58c", 0.22 + strength * 0.34), 1.7, true)
		ci.draw_circle(eye, 3.5 + strength * 4.0, Color("fbffbd", 0.92), true)


func draw_ultimate_zones(ci: CanvasItem) -> void:
	var source: Variant = _stage.sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary or effect.has("clash_id"):
			continue
		var pattern := str(effect.get("pattern", ""))
		if pattern in [UltimatePatterns.SPORE, UltimatePatterns.RIDGE, UltimatePatterns.REPRISAL]:
			_draw_reaction_object(ci, effect)
			continue
		if pattern == UltimatePatterns.REFLECT_STANCE:
			_draw_reflect_stance(ci, effect)
			continue
		if pattern == UltimatePatterns.TETHER:
			_draw_shadow_tether(ci, effect)
			continue
		if pattern == "sky_flight":
			_draw_sky_flight(ci, effect)
			continue
		if effect.has("charge_front"):
			var actor = _stage._views.get(str(effect["owner_id"]))
			if actor != null and actor.visible:
				var start := _stage.to_display(ArenaStage._vec(effect["origin"]))
				var end := _stage.to_display(ArenaStage._vec(effect["dash_destination"]))
				var style := str(_stage._move(str(effect["move_id"])).get("pulse_fx", ""))
				var heading := start.direction_to(end)
				if style == "boulder_roll":
					NatureShapes.draw_boulder_roll(ci, actor.position, heading, float(effect["width"]), float(effect["age"]))
				elif style in ["leek_dive", "horn_charge"]:
					EnergyShapes.draw_charge_edge(ci, actor.position - Vector2(0, 12), heading, float(effect["width"]),
						Color("a7ec78") if style == "leek_dive" else Color("e2a556"), style == "horn_charge")
				elif effect.has("flight_offset"):
					var offset := _stage.dir_to_display(ArenaStage._vec(effect["flight_offset"]))
					var travel := clampf(float(effect["age"]) / maxf(float(effect["duration"]), 0.01), 0.0, 1.0)
					var tangent := (end - start + offset * PI * cos(travel * PI)).normalized()
					BodyShapes.draw_crescent_dive(ci, actor.position, tangent, end, float(effect["width"]) * 0.5, travel)
				elif style == "flare_charge":
					EnergyShapes.draw_flare_charge(ci, start, actor.position, end, float(effect["width"]), _stage._time)
				else:
					EnergyShapes.draw_committed_charge(ci, start, actor.position, end, float(effect["width"]), style == "steel_dive")
			continue
		if bool(effect.get("eruption", false)):
			var first := int(effect["pulse"])
			for index in range(first, mini(first + 2, 5)):
				var site := _stage.to_display(UltimatePatterns.eruption_site(effect, index, _stage.arena_size))
				var radius := UltimatePatterns.eruption_radius(index)
				var alpha := 0.66 if index == first else 0.28
				ci.draw_circle(site, radius, Color("ce5829", alpha * 0.28))
				ci.draw_arc(site, radius, 0.0, TAU, 26, Color("ff9a49", alpha), 2.0, true)
			continue
		if pattern == "quake" and _stage._move(str(effect["move_id"])).get("pulse_fx") == "steel_ram":
			var caster = _stage._views.get(str(effect["owner_id"]))
			if caster != null and caster.visible:
				var origin := _stage.to_display(ArenaStage._vec(effect["origin"]))
				var direction := _stage.dir_to_display(ArenaStage._vec(effect["direction"]))
				var tail: Vector2 = caster.position - direction * minf(56.0, origin.distance_to(caster.position))
				var side: Vector2 = direction.orthogonal() * caster.radius * 0.72
				for sign_side in [-1.0, 1.0]:
					var offset: Vector2 = side * sign_side
					ci.draw_line(tail + offset, caster.position + offset, Color("8d6851", 0.7), 6.0, true)
					for section in 3:
						var at: Vector2 = caster.position - direction * (19.0 * section) + offset
						if (at - origin).dot(direction) > 0.0:
							ci.draw_line(at, at - direction * 9.0 + Vector2.UP * (7.0 + 4.0 * section),
								Color("b8c6c0", 0.64 - 0.13 * section), 3.0, true)
					for i in 4:
						var phase := fposmod(_stage._time * 3.1 + i * 0.27, 1.0)
						var dust: Vector2 = caster.position.lerp(tail, phase) + offset
						ci.draw_circle(dust, 4.0 + phase * 5.0, Color("e5b58c", 0.55 * (1.0 - phase)), true)
			continue
		if pattern == "breath":
			_draw_flame_breath(ci, effect)
			continue
		if pattern in ["shell_spin", "orbiting_blades"]:
			var owner = _stage._views.get(str(effect["owner_id"]))
			if owner != null and owner.visible:
				if _stage._attack_profile(str(effect["owner_id"]), str(effect["move_id"])).get("wind_coil", false):
					var axis := SpriteLibrary.dir_vector(owner.dir)
					NatureShapes.draw_wind_coil(ci, owner.position, axis, float(effect["length"]), float(effect["age"]), float(effect["duration"]))
				else:
					BodyShapes.draw_combat_orbit(ci, owner.position, float(effect["length"]), float(effect["age"]), pattern == "shell_spin")
			continue
		if pattern == "tail_wave":
			if int(effect["pulse"]) == 0:
				BodyShapes.draw_tail_windup(ci, _stage.to_display(ArenaStage._vec(effect["origin"])), _stage.dir_to_display(ArenaStage._vec(effect["direction"])),
					float(effect["length"]), float(effect["half_angle"]), float(effect["age"]) / float(effect["interval"]))
			continue
		if pattern == "toss":
			_draw_toss_motion(ci, effect)
			continue
		if not ["delayed", "orb", "storm", "aura", "laser", "channel", "spikes", "ring", "counter", "healing"].has(pattern):
			continue
		var move_id := str(effect.get("move_id", ""))
		var move := _stage._move(move_id)
		if move_id == "canon_rage_fist@primeape" and int(effect.get("stored_damage", 0)) > 0:
			var ape = _stage._views.get(str(effect["owner_id"]))
			if ape != null and ape.visible:
				var force := clampf(float(effect["stored_damage"]) / 90.0, 0.12, 1.0)
				var direction := SpriteLibrary.dir_vector(ape.dir)
				BodyShapes.draw_rage_knuckle(ci, _stage._body(ape, 0.64) + direction * 12.0, direction, force, _stage._time)
		var band := clampf(float(move.get("pulse_band_width", 0.0)), 0.0, 54.0)
		var c := _stage.to_display(ArenaStage._vec(effect.get("center", Vector2.ZERO)))
		if not effect.has("wave_front") and band <= 0.0 and ["aura", "ring", "counter", "healing"].has(pattern) and _stage._views.has(str(effect.get("owner_id", ""))):
			c = _stage._views[str(effect.get("owner_id", ""))].position
		var col := _stage._move_color(move_id)
		var age := float(effect.get("age", 0.0))
		var duration := maxf(0.1, float(effect.get("duration", 1.0)))
		var pulse := 0.6 + 0.4 * sin(_stage._time * 8.0)
		var style := _ult_fx.signature_scene(move_id, _stage._views.get(str(effect.get("owner_id", ""))))
		var effect_radius := float(effect["radius"])
		var pulse_index := int(effect["pulse"])
		if style == "rescue_wings":
			var approach := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
			var spread := lerpf(0.69, 0.84, approach) if pulse_index == 0 else lerpf(0.11, 0.94, approach)
			BodyShapes.draw_rescue_wings(ci, c, effect_radius, spread, 0.53 + approach * 0.19)
			continue
		if style == "ground_whiteout":
			NatureShapes.draw_ground_whiteout(ci, c, effect_radius, age, 0.74)
			continue
		if style == "whiteout":
			if pulse_index < int(move["pulse_count"]):
				var next_radius := UltimatePatterns.delayed_pulse_radius(move, effect_radius, pulse_index)
				var phase := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
				if pulse_index > 0:
					ci.draw_arc(c, next_radius, 0.0, TAU, 48, Color("d5f4ff", 0.37 + 0.41 * phase), 2.5, true)
				NatureShapes.draw_whiteout_shower(ci, c, next_radius, pulse_index, lerpf(0.21, 1.0, phase) if pulse_index == 0 else phase)
			continue
		if pattern == "healing":
			if move.has("wind_funnels"):
				var sites := UltimatePatterns.wind_funnel_sites(ArenaStage._vec(effect["center"]), float(effect["radius"]), move, age)
				var flyer = _stage._views.get(str(effect["owner_id"]))
				var shift: Vector2 = flyer.position - _stage.to_display(ArenaStage._vec(effect["center"])) if flyer != null else Vector2.ZERO
				var glow := 0.5 + 0.5 * cos((float(effect["next_pulse"]) - age) * TAU / float(effect["interval"]))
				for i in sites.size():
					NatureShapes.draw_cloud_funnel(ci, _stage.to_display(sites[i]) + shift, float(move["funnel_radius"]), age + float(i) * 0.19, glow)
				continue
			if style != "sunlight":
				continue
		if style == "wishfall":
			if pulse_index >= int(move["pulse_count"]):
				continue
			var phase := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
			_telegraphs.draw_wishfall_warning(ci, ArenaStage._vec(effect["center"]), float(effect["radius"]), move, pulse_index,
				lerpf(0.45, 1.0, phase) if pulse_index == 0 else phase)
			continue
		if style == "precipice_blade":
			NatureShapes.draw_precipice_blade(ci, c, float(effect["radius"]), clampf(age / duration, 0.0, 1.0))
			continue
		if effect.has("wave_front") and style == "tidal_crest":
			var covers: Array = []
			for cover: Dictionary in effect.get("wave_covers", []):
				covers.append({"center": _stage.to_display(ArenaStage._vec(cover["center"])), "radius": cover["radius"]})
			NatureShapes.draw_tidal_crest(ci, c, float(effect["wave_front"]), float(move["wave_depth"]), age, covers)
		elif effect.has("wave_front"):
			NatureShapes.draw_expanding_crest(ci, c, float(effect["wave_front"]), float(move["wave_depth"]), age, style == "sludge_crest")
		elif style in ["thunder_crown", "paw_crescendo", "fire_bloom", "fire_glyph"]:
			var next_radius := UltimatePatterns.delayed_pulse_radius(move, float(effect["radius"]), int(effect["pulse"]))
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			ci.draw_circle(c, next_radius, Color(col, 0.09 + phase * 0.09))
			ci.draw_arc(c, next_radius, 0.0, TAU, 38, Color(col.lightened(0.52), 0.28 + 0.45 * phase), 2.1, true)
			if style == "fire_glyph" and int(effect["pulse"]) == 0:
				EnergyShapes.draw_fire_blast_glyph(ci, c, next_radius, phase, Color("ff8e4d"), phase * 0.37)
		elif style == "water_whirlpool":
			NatureShapes.draw_whirlpool(ci, c, float(effect["radius"]), age, 0.81)
		elif style in ["prism_crush", "shadow_implode", "icicle_fall", "hammer_fist", "tandem_fists"]:
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			var radius := float(effect["radius"])
			ci.draw_circle(c, radius, Color(col, 0.08 + 0.10 * phase))
			ci.draw_arc(c, radius, 0.0, TAU, 40, Color(col.lightened(0.42), 0.68), 2.0, true)
			ci.draw_arc(c, radius * lerpf(1.0, 0.13, phase), 0.0, TAU, 36, Color(col, 0.29), 1.5, true)
		elif move.get("compression", false):
			var beat := clampi(int(effect["pulse"]), 0, 2)
			var radius := UltimatePatterns.delayed_pulse_radius(move, float(effect["radius"]), beat)
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			EnergyShapes.draw_compression(ci, c, radius, phase, beat)
		elif style in ["earth_heave", "sacred_feather", "psychic_lift", "sunlight"]:
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"]) if style == "sunlight" else clampf(age / duration, 0.0, 1.0)
			NatureShapes.draw_delayed_impact(ci, style, c, float(effect["radius"]), phase)
		elif style == "voice_pressure":
			var actor = _stage._views.get(str(effect["owner_id"]))
			if actor != null:
				var heading := SpriteLibrary.dir_vector(actor.dir)
				var mouth := _stage._beam_muzzle(actor, c, heading)
				var breath := fposmod(age, float(effect["interval"])) / float(effect["interval"])
				ci.draw_arc(mouth, lerpf(3.0, 13.0, breath), heading.angle() - 1.0, heading.angle() + 1.0, 11,
					Color("ffe5a4", 0.34 + 0.61 * breath), 3.4, true)
		elif style == "sweep_beam":
			_draw_sweeping_beam(ci, effect, move_id, col)
		elif bool(move.get("lane_strikes", false)):
			_telegraphs.draw_lane_strike_markers(ci, effect, move, col, int(effect.get("pulse", 0)))
		elif style == "water":
			var origin := _stage.to_display(ArenaStage._vec(effect["origin"]))
			var axis := _stage.dir_to_display(ArenaStage._vec(effect["direction"]))
			var width := float(effect["width"])
			var guarded := UltimatePatterns.beam_guarded(effect)
			var length := float(effect["guard_length"]) if guarded else float(effect["length"])
			var end := _stage.to_display(ArenaStage._vec(effect["clash_point"])) if guarded else origin + axis * length
			_telegraphs.fill_rect_dir(ci, origin, axis, length, width, Color(col, 0.12))
			NatureShapes.draw_pressure_stream(ci, origin - Vector2(0, ArenaStage.BODY_HEIGHT),
				end - Vector2(0, ArenaStage.BODY_HEIGHT), width, _stage._time, 0.8)
		elif style in ["fire", "mew", "mewtwo"]:
			var radius := 125.0 if style == "fire" else 105.0
			ci.draw_circle(c, radius, Color(col, 0.07))
			ci.draw_arc(c, radius, 0.0, TAU, 44, Color(col.lightened(0.2), 0.58), 2.0, true)
			if style != "fire":
				EnergyShapes.draw_psychic_focus(ci, c, radius, style == "mewtwo", clampf(age / duration, 0.0, 1.0), _stage._time)
		elif ["laser", "channel"].has(pattern):
			var origin := _stage.to_display(ArenaStage._vec(effect.get("origin", Vector2.ZERO)))
			var direction := _stage.dir_to_display(ArenaStage._vec(effect.get("direction", Vector2.UP)))
			var alpha := 0.10 if str(_stage._move(move_id).get("pulse_fx", "")) == "sound" else 0.35
			ci.draw_line(origin, origin + direction * float(effect.get("length", 180.0)), Color(col, alpha * pulse), float(effect.get("width", 48.0)))
		else:
			var radius := float(effect.get("radius", 80.0))
			if ["delayed", "orb"].has(pattern):
				radius = 105.0 if pattern == "delayed" else 125.0
			elif pattern == "ring":
				radius = UltimatePatterns.ring_pulse_radius(int(effect.get("pulse", 0)), band)
			if band > 0.0:
				ci.draw_arc(c, radius - band * 0.5, 0.0, TAU, 40, Color(col, 0.18), band)
			else:
				ci.draw_circle(c, radius, Color(col, 0.08 + 0.1 * age / duration))
			ci.draw_arc(c, radius, 0.0, TAU, 40, Color(col, 0.4 + 0.35 * pulse), 3.0)
