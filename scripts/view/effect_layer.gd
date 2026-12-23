extends Node2D

# One-shot effects in display space: particles, rings, slashes, lightning, debris, ultimates and sprite sequences.
# It knows nothing about units or battle events; arena_view decides what to spawn and where.
#
# Entries live in one array, advance every frame and are removed by swapping with the last one. Nothing is redrawn while
# the array is empty. With pixel = true the layer uses nearest filtering, so enlarged pixel art stays sharp.
# spawn_hold implements hit-stop: a new effect plays for HOLD_AT seconds and then freezes for spawn_hold seconds.
# time_scale slows every effect down for the final slow motion.

const PARTICLE_CACHE_SIZE := 128
const MAX_EFFECTS := 64
const FRAME_CELL_MAX := 64        # strips up to this height are cut into square cells of their own height, taller sheets into a grid of this size
const HOLD_AT := 0.035            # hit-stop freezes an effect here, once the impact has taken shape
const HIT_ARC_SEGS := 12

enum Kind { PARTICLE, RING, SPARKS, FIELD_WAVE, BEAM, SIG_CIRCLE, SIG_LINE, SHARDS, FRAMES, DEBRIS, PILLARS, STREAK, PLUS, DOME, FAN, ELEMENTAL,
	# Primitives composed per move by data/vfx_profiles.json; see spawn_prim.
	BOLT, ARCS, ORBIT, CONVERGE, GLYPH, SPEEDLINES, AFTERIMAGE, SLASH, CRACKS, LATTICE, FLASH, SPIRAL, STARBURST, STARS, BARRIER, CRIT, ASSET, ASSET_BEAM,
	MOVE_WAVE, MOVE_BEAM, MOVE_ROCKS, MOVE_STORM, MOVE_PSYCHIC, MOVE_DRAIN, MOVE_BUBBLES, MOVE_QUAKE, ATTACK_SWEEP,
	BALL_ENTER, HIT_ARC, DUST, CLASH_CONTACT, SIGNATURE_SCENE, SPECTRAL_ECHO }

const BALL_RED := Color("ec3b35")
const BALL_DARK := Color("1d1f24")
const CONFETTI := [Color("ffd76a"), Color("7cf2c2"), Color("ff8fb8"), Color("8fd3ff"), Color("ffffff")]

# Primitive names used in profiles; spawn_prim returns false for unknown names.
const PRIM_KINDS := {
	"ring": Kind.RING, "sparks": Kind.SPARKS, "flash": Kind.FLASH, "starburst": Kind.STARBURST, "bolt": Kind.BOLT, "arcs": Kind.ARCS,
	"orbit": Kind.ORBIT, "converge": Kind.CONVERGE, "glyph": Kind.GLYPH, "speedlines": Kind.SPEEDLINES, "afterimage": Kind.AFTERIMAGE,
	"slash": Kind.SLASH, "cracks": Kind.CRACKS, "lattice": Kind.LATTICE, "spiral": Kind.SPIRAL, "stars": Kind.STARS,
	"crit_marker": Kind.CRIT, "elemental": Kind.ELEMENTAL, "plus": Kind.PLUS, "dome": Kind.DOME, "barrier": Kind.BARRIER,
	"pillar": Kind.PILLARS, "streak": Kind.STREAK, "fan": Kind.FAN, "debris": Kind.DEBRIS,
}

var arena_rect := Rect2(0, 0, 480, 576)
var pixel := false
# 0.3-1.0. Fewer particles and fewer simultaneous effects in crowded fights, to protect the frame rate on slow phones.
var density := 1.0
var time_scale := 1.0
# Above 0, _push stores this freeze time on new effects. The caller resets it after spawning the hit effects.
var spawn_hold := 0.0

var _effects: Array[Dictionary] = []
var _tex_cache: Dictionary = {}       # path -> Texture2D, or null when missing
var _frames_cache: Dictionary = {}    # path -> {tex, regions}, or {} when missing
var _wave_points := PackedVector2Array()
var _had_effects := false
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if pixel else CanvasItem.TEXTURE_FILTER_LINEAR
	_wave_points.resize(49)


# Returns {tex, regions: Array[Rect2]}, or {} when missing. Square images above 64 px are a single frame, images up to
# 64 px high are a strip of square frames, and anything else is a 64 px grid read row by row.
func get_frames(path: String) -> Dictionary:
	if _frames_cache.has(path):
		return _frames_cache[path]
	var info: Dictionary = {}
	if path != "" and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null and tex.get_height() > 0:
			var w: int = tex.get_width()
			var h: int = tex.get_height()
			var regions: Array[Rect2] = []
			if w == h and h > FRAME_CELL_MAX:
				regions.append(Rect2(0, 0, w, h))
			else:
				var cell: int = h if h <= FRAME_CELL_MAX else FRAME_CELL_MAX
				for row in maxi(1, h / cell):
					for col in maxi(1, w / cell):
						regions.append(Rect2(col * cell, row * cell, cell, cell))
			info = {"tex": tex, "regions": regions}
	_frames_cache[path] = info
	return info


func clear() -> void:
	_effects.clear()
	queue_redraw()


func clear_cache() -> void:
	_tex_cache.clear()
	_frames_cache.clear()


func effect_count() -> int:
	return _effects.size()


# Null when missing; callers then draw a plain shape instead.
func get_particle_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var result: Texture2D = null
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			result = tex
			if tex.get_width() > PARTICLE_CACHE_SIZE:
				var img := tex.get_image()
				if img != null and not img.is_empty():
					if img.is_compressed():
						img.decompress()
					if not img.is_compressed():
						img.convert(Image.FORMAT_RGBA8)
						img.resize(PARTICLE_CACHE_SIZE, PARTICLE_CACHE_SIZE, Image.INTERPOLATE_LANCZOS)
						result = ImageTexture.create_from_image(img)
	_tex_cache[path] = result
	return result


func _push(e: Dictionary) -> void:
	var cap: int = maxi(16, roundi(float(MAX_EFFECTS) * clampf(density, 0.3, 1.0)))
	while _effects.size() >= cap:
		_effects.remove_at(0)
	if spawn_hold > 0.0:
		e["hold"] = spawn_hold
	_effects.append(e)
	queue_redraw()


# A still particle that grows and fades.
func spawn_particle(path: String, pos: Vector2, rotation_rad: float, size: float, color: Color, life: float = 0.38) -> void:
	var tex := get_particle_texture(path)
	if tex == null:
		# No texture: a coloured dot and ring instead.
		spawn_ring(pos, size * 0.15, size * 0.5, color, 4.0, life)
		spawn_sparks(pos, color, 8, size * 0.55, life)
		return
	_push({"kind": Kind.PARTICLE, "tex": tex, "pos": pos, "rot": rotation_rad, "s0": size * 0.75, "s1": size * 1.15, "color": color, "life": life, "t": 0.0})


func spawn_ring(pos: Vector2, r0: float, r1: float, color: Color, width: float = 3.0, life: float = 0.35, squash: float = 1.0) -> void:
	_push({"kind": Kind.RING, "pos": pos, "r0": r0, "r1": r1, "color": color, "width": width, "life": life, "t": 0.0, "squash": squash})


func spawn_sparks(pos: Vector2, color: Color, count: int, reach: float, life: float = 0.3) -> void:
	_push({"kind": Kind.SPARKS, "pos": pos, "color": color, "n": _scaled(count), "reach": reach, "life": life, "t": 0.0, "seed": randi() % 997})


# Type symbol over the hit art; shape, motion and colour together identify the type.
func spawn_elemental_impact(element: String, pos: Vector2, color: Color, scale: float = 1.0, life: float = 0.52) -> void:
	_push({"kind": Kind.ELEMENTAL, "element": element, "pos": pos, "color": color, "scale": scale, "life": life, "t": 0.0})


# Light column for entering and leaving.
func spawn_beam(pos: Vector2, color: Color, life: float = 0.45) -> void:
	_push({"kind": Kind.BEAM, "pos": pos, "color": color, "life": life, "t": 0.0})


# The ball flies from `from` to `pos` (the feet) in ball_t seconds, then opens with a flash, rays and an accent ring.
# body_h is the height of the flash above the feet; ball_top colours the upper half of the ball.
func spawn_ball_enter(pos: Vector2, from: Vector2, accent: Color, ball_t: float, body_h: float = 22.0, life: float = 0.62,
		ball_top: Color = BALL_RED) -> void:
	_push({"kind": Kind.BALL_ENTER, "pos": pos, "from": from, "color": accent, "ball_t": clampf(ball_t, 0.05, life - 0.1),
		"body_h": body_h, "n": _scaled(10), "life": life, "t": 0.0, "seed": randi() % 997, "ball": ball_top})


# Circular ultimate: flash, shock rings, lightning and enlarged frames.
func spawn_signature_circle(center: Vector2, radius: float, color: Color, frames: Dictionary, life: float = 0.75, element: String = "electric") -> void:
	_push({"kind": Kind.SIG_CIRCLE, "pos": center, "radius": radius, "color": color, "frames": frames, "life": life, "t": 0.0, "element": element, "seed": randi() % 997})


# Beam ultimate: outer glow, white core, frames tiled along the beam and an end impact.
func spawn_signature_line(origin: Vector2, dir: Vector2, length: float, width: float, color: Color, frames: Dictionary, life: float = 0.7) -> void:
	_push({"kind": Kind.SIG_LINE, "pos": origin, "dir": dir.normalized(), "length": length, "width": width, "color": color, "frames": frames, "life": life, "t": 0.0})


# Shards fly out from the given outline and fall; used for cancelled ultimates.
func spawn_shards(points: PackedVector2Array, center: Vector2, color: Color, life: float = 0.6) -> void:
	_push({"kind": Kind.SHARDS, "pos": center, "points": points, "color": color, "life": life, "t": 0.0})


# Plays a frame sequence once.
func spawn_frames(pos: Vector2, size: float, frames: Dictionary, color: Color, life: float = 0.4) -> void:
	if frames.is_empty():
		spawn_ring(pos, size * 0.2, size * 0.5, color, 4.0, life)
		return
	_push({"kind": Kind.FRAMES, "pos": pos, "size": size, "frames": frames, "color": color, "life": life, "t": 0.0})


# Atlas frame animation. Floor marks stay flattened beneath units and fade out.
# tint multiplies the sprite (white = untouched), so neutral white art can take a type colour.
func spawn_asset(pos: Vector2, size: float, frames: Dictionary, life: float, floor_mark: bool = false,
		tint: Color = Color.WHITE) -> void:
	if frames.is_empty():
		return
	_push({"kind": Kind.ASSET, "pos": pos, "size": size, "frames": frames, "color": tint,
		"life": life, "t": 0.0, "floor": floor_mark})


func spawn_asset_beam(origin: Vector2, target: Vector2, width: float, frames: Dictionary, life: float = 0.42,
		tint: Color = Color.WHITE) -> void:
	if frames.is_empty() or origin.distance_to(target) < 1.0:
		return
	_push({"kind": Kind.ASSET_BEAM, "pos": (origin + target) * 0.5, "angle": (target - origin).angle(),
		"length": origin.distance_to(target), "width": width, "frames": frames, "color": tint,
		"life": life, "t": 0.0})


# Crescent slash bulging along `dir`: coloured outside, white core, pointed ends. The caller picks radius and width from
# power and body size. mirror flips the sweep and delay is for the second slash of a heavy hit.
func spawn_hit_arc(pos: Vector2, dir: Vector2, radius: float, width: float, color: Color, life: float = 0.26,
		mirror: bool = false, delay: float = 0.0) -> void:
	_push({"kind": Kind.HIT_ARC, "pos": pos, "dir": dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT,
		"r": radius, "w": width, "color": color, "mirror": mirror, "life": maxf(0.08, life), "t": -delay})


# pos is at the feet, dir the direction of movement. kick throws the dust backwards; otherwise it scatters.
func spawn_dust(pos: Vector2, dir: Vector2, size: float, color: Color, kick: bool = true, life: float = 0.42) -> void:
	_push({"kind": Kind.DUST, "pos": pos, "dir": dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP,
		"size": size, "color": color, "kick": kick, "n": _scaled(6 if kick else 7), "life": maxf(0.1, life), "t": 0.0,
		"seed": randi() % 997})


# Signature silhouettes for familiar moves. These draw from the same capped effect pool
# as ordinary particles, so a crowded mobile battle cannot grow an unbounded scene tree.
func spawn_attack_sweep(origin: Vector2, direction: Vector2, radius: float, half_angle: float,
		color: Color, finisher: bool = false, reverse: bool = false) -> void:
	_push({"kind": Kind.ATTACK_SWEEP, "pos": origin, "angle": direction.angle(), "half_angle": half_angle,
		"r": radius, "color": color, "life": 0.34 if finisher else 0.26, "t": 0.0,
		"strength": 1.55 if finisher else 1.0, "reverse": reverse})


func spawn_move_choreography(style: String, origin: Vector2, target: Vector2, color: Color,
		scale: float = 1.0, life: float = 0.55, steady: bool = false) -> void:
	var kinds := {"wave": Kind.MOVE_WAVE, "beam": Kind.MOVE_BEAM, "rocks": Kind.MOVE_ROCKS,
		"storm": Kind.MOVE_STORM, "psychic": Kind.MOVE_PSYCHIC, "drain": Kind.MOVE_DRAIN,
		"bubbles": Kind.MOVE_BUBBLES, "quake": Kind.MOVE_QUAKE}
	if not kinds.has(style):
		return
	_push({"kind": kinds[style], "pos": origin, "to": target, "color": color,
		"s": scale, "life": maxf(0.15, life), "t": 0.0, "seed": randi() % 997, "steady": steady})


func spawn_signature_scene(style: String, start: Vector2, end: Vector2, radius: float, life: float, released: bool, charge_id: String = "", tint: Color = Color.WHITE) -> void:
	_push({"kind": Kind.SIGNATURE_SCENE, "pos": start, "to": end, "r": radius,
		"life": maxf(life, 0.04), "t": 0.0, "color": tint, "style": style, "released": released, "charge_id": charge_id})


func spawn_steel_wing(at: Vector2, axis: Vector2, reach: float, half_angle: float) -> void:
	_push({"kind": Kind.SIGNATURE_SCENE, "pos": at, "to": at + axis * 20.0, "r": reach, "life": 0.34,
		"t": 0.0, "color": Color.WHITE, "style": "steel_wing_cut", "released": true, "half_angle": half_angle})


func spawn_crust_sweep(at: Vector2, axis: Vector2, reach: float, half_angle: float) -> void:
	_push({"kind": Kind.SIGNATURE_SCENE, "pos": at, "to": at + axis * 20.0, "r": reach, "life": 0.37,
		"t": 0.0, "color": Color.WHITE, "style": "crust_sweep", "released": true, "half_angle": half_angle})


func spawn_spectral_echo(texture: Texture2D, rect: Rect2, cross: Vector2) -> void:
	_push({"kind": Kind.SPECTRAL_ECHO, "tex": texture, "rect": rect, "side": cross.normalized(),
		"pos": rect.position, "color": Color.WHITE, "t": 0.0, "life": 0.43})


func cancel_signature_charge(id: String) -> void:
	if id == "":
		return
	for i in range(_effects.size() - 1, -1, -1):
		if _effects[i].get("charge_id") == id:
			_effects.remove_at(i)


func spawn_clash_contact(pos: Vector2, axis: Vector2, first: Color, second: Color, life: float, scale: float, beam: bool = false) -> void:
	_push({"kind": Kind.CLASH_CONTACT, "pos": pos, "axis": axis.normalized(), "color": first, "reply": second,
		"life": life, "s": scale, "t": 0.0, "beam": beam})


# Ring clamped to the arena rectangle, so it ends as a rounded rectangle along the edges.
func spawn_field_wave(origin: Vector2, color: Color, life: float = 0.9) -> void:
	_push({"kind": Kind.FIELD_WAVE, "pos": origin, "color": color, "life": life, "t": 0.0})


# Planks thrown up and out, falling and spinning.
func spawn_debris(pos: Vector2, color: Color, count: int = 10, life: float = 0.75) -> void:
	_push({"kind": Kind.DEBRIS, "pos": pos, "color": color, "n": _scaled(count), "life": life, "t": 0.0, "seed": randi() % 997})


# Evolution: light columns and rising sparks.
func spawn_pillars(pos: Vector2, color: Color, life: float = 1.0) -> void:
	_push({"kind": Kind.PILLARS, "pos": pos, "color": color, "life": life, "t": 0.0, "seed": randi() % 997})


# Dash trail with evenly spaced ghost rings.
func spawn_streak(from: Vector2, to: Vector2, color: Color, life: float = 0.45) -> void:
	_push({"kind": Kind.STREAK, "pos": from, "to": to, "color": color, "life": life, "t": 0.0})


# Healing: green crosses rising around the target.
func spawn_plus(pos: Vector2, color: Color, count: int = 6, life: float = 0.9) -> void:
	_push({"kind": Kind.PLUS, "pos": pos, "color": color, "n": _scaled(count), "life": life, "t": 0.0, "seed": randi() % 997})


# Hexagonal shield that opens, holds and fades.
func spawn_dome(pos: Vector2, radius: float, color: Color, life: float = 0.8) -> void:
	_push({"kind": Kind.DOME, "pos": pos, "radius": radius, "color": color, "life": life, "t": 0.0})


# Rays fanning out from pos along dir.
func spawn_fan(pos: Vector2, dir: Vector2, spread_rad: float, count: int, length: float, color: Color, life: float = 0.4) -> void:
	_push({"kind": Kind.FAN, "pos": pos, "dir": dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP, "spread": spread_rad,
		"n": maxi(1, count), "length": length, "color": color, "life": life, "t": 0.0})


# --- Profile primitives ---

# pos is the anchor and `to` the direction or end point (bolt, arcs, streak, fan), both in display space.
# spec holds the fields from vfx_profiles.json and k scales the whole effect. Returns false for unknown names.
func spawn_prim(p_name: String, pos: Vector2, to: Vector2, color: Color, spec: Dictionary = {}, k: float = 1.0) -> bool:
	if not PRIM_KINDS.has(p_name):
		return false
	var kind: int = int(PRIM_KINDS[p_name])
	var life: float = float(spec.get("life", _default_life(kind)))
	var delay: float = float(spec.get("delay", 0.0))
	var sc: float = float(spec.get("scale", 1.0)) * k
	match kind:
		Kind.RING:
			spawn_ring(pos, float(spec.get("r0", 6.0)) * sc, float(spec.get("r1", 34.0)) * sc, color, float(spec.get("w", 3.0)), life, float(spec.get("squash", 1.0)))
		Kind.SPARKS:
			spawn_sparks(pos, color, int(spec.get("n", 8)), float(spec.get("reach", 30.0)) * sc, life)
		Kind.ELEMENTAL:
			spawn_elemental_impact(str(spec.get("element", "normal")), pos, color, sc, life)
		Kind.PLUS:
			spawn_plus(pos, color, int(spec.get("n", 6)), life)
		Kind.DOME:
			spawn_dome(pos, float(spec.get("r", 44.0)) * sc, color, life)
		Kind.PILLARS:
			spawn_pillars(pos, color, life)
		Kind.STREAK:
			spawn_streak(pos, to, color, life)
		Kind.FAN:
			spawn_fan(pos, to - pos, deg_to_rad(float(spec.get("spread", 30.0))), int(spec.get("n", 3)), float(spec.get("len", 60.0)) * sc, color, life)
		Kind.DEBRIS:
			_push({"kind": Kind.DEBRIS, "pos": pos, "color": color, "n": _scaled(int(spec.get("n", 10))), "life": life, "t": -delay,
				"seed": randi() % 997, "style": str(spec.get("style", "wood"))})
		_:
			var dir := to - pos
			_push({"kind": kind, "pos": pos, "to": to, "dir": dir.normalized() if dir.length_squared() > 0.01 else Vector2.UP,
				"color": color, "life": life, "t": -delay, "s": sc, "seed": randi() % 997,
				"n": _scaled(int(spec.get("n", _default_n(kind)))), "r": float(spec.get("r", spec.get("r0", 30.0))) * sc,
				"len": float(spec.get("len", 40.0)) * sc, "w": float(spec.get("w", 4.0)), "spread": deg_to_rad(float(spec.get("spread", 60.0))),
				"spin": float(spec.get("spin", 6.0)), "shape": str(spec.get("shape", "orb")), "g": str(spec.get("g", "")),
				"size": float(spec.get("size", 14.0)) * sc, "angle": deg_to_rad(float(spec.get("angle", -40.0))),
				"turns": float(spec.get("turns", 1.0)), "branches": int(spec.get("branches", 2)), "sky": str(spec.get("from", "")) == "sky",
				"cross": bool(spec.get("cross", false)), "jaws": bool(spec.get("jaws", false)), "squash": float(spec.get("squash", 1.0))})
	return true


static func _default_life(kind: int) -> float:
	match kind:
		Kind.ORBIT, Kind.GLYPH, Kind.STARS:
			return 0.9
		Kind.CONVERGE, Kind.LATTICE, Kind.BARRIER, Kind.SPIRAL:
			return 0.6
		Kind.FLASH, Kind.STARBURST:
			return 0.25
		Kind.CRIT:
			return 0.7
	return 0.45


static func _default_n(kind: int) -> int:
	match kind:
		Kind.ORBIT:
			return 3
		Kind.CONVERGE:
			return 10
		Kind.ARCS:
			return 3
		Kind.SPEEDLINES:
			return 4
		Kind.AFTERIMAGE:
			return 3
		Kind.SLASH:
			return 2
		Kind.CRACKS:
			return 5
		Kind.SPIRAL:
			return 2
		Kind.STARBURST:
			return 6
		Kind.STARS:
			return 3
		Kind.BOLT:
			return 1
	return 4


# The same effect for every critical hit, whatever the move.
func spawn_crit(pos: Vector2, color: Color = Color("ffd23f"), k: float = 1.0) -> void:
	_push({"kind": Kind.CRIT, "pos": pos, "to": pos, "dir": Vector2.UP, "color": color, "life": 0.7, "t": 0.0, "s": k, "seed": randi() % 997,
		"n": 8, "r": 36.0 * k, "len": 0.0, "w": 4.0, "spread": 0.0, "spin": 0.0, "shape": "", "g": "", "size": 14.0, "angle": 0.0,
		"turns": 0.0, "branches": 0, "sky": false, "cross": false, "jaws": false, "squash": 1.0})


# Never below 2, so there is always visible feedback.
func _scaled(count: int) -> int:
	if density >= 0.999:
		return count
	return maxi(2, roundi(float(count) * clampf(density, 0.3, 1.0)))


func has_kind(kind: int) -> bool:
	for e in _effects:
		if int(e["kind"]) == kind:
			return true
	return false


func _process(delta: float) -> void:
	if _effects.is_empty():
		if _had_effects:
			_had_effects = false
			queue_redraw()
		return
	_had_effects = true
	delta *= time_scale
	var i := 0
	while i < _effects.size():
		var e: Dictionary = _effects[i]
		var hold: float = float(e.get("hold", 0.0))
		if hold > 0.0 and float(e["t"]) >= HOLD_AT:
			# Hit-stop: t stands still, which also extends the effect's life.
			e["hold"] = hold - delta
			i += 1
			continue
		var t: float = float(e["t"]) + delta
		e["t"] = t
		if t >= float(e["life"]):
			_effects[i] = _effects[_effects.size() - 1]
			_effects.pop_back()
		else:
			i += 1
	queue_redraw()


func _draw() -> void:
	for e in _effects:
		if float(e["t"]) < 0.0:
			continue   # delayed start
		var p: float = clampf(float(e["t"]) / float(e["life"]), 0.0, 1.0)
		var kind: int = int(e["kind"])
		var pos: Vector2 = e["pos"]
		var color: Color = e["color"]
		match kind:
			Kind.PARTICLE:
				var tex: Texture2D = e["tex"]
				var s: float = lerpf(float(e["s0"]), float(e["s1"]), 1.0 - (1.0 - p) * (1.0 - p))
				var a: float = 1.0 - p * p
				draw_set_transform(pos, float(e["rot"]), Vector2.ONE)
				# Colour below, white core above: an approximation of additive glow.
				draw_texture_rect(tex, Rect2(Vector2(-s, -s) * 0.5, Vector2(s, s)), false, Color(color, a))
				draw_texture_rect(tex, Rect2(Vector2(-s, -s) * 0.35, Vector2(s, s) * 0.7), false, Color(1, 1, 1, a * 0.8))
				draw_set_transform_matrix(Transform2D.IDENTITY)
			Kind.RING:
				var r: float = lerpf(float(e["r0"]), float(e["r1"]), 1.0 - (1.0 - p) * (1.0 - p))
				var sq: float = float(e["squash"])
				draw_set_transform(pos, 0.0, Vector2(1.0, sq))
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color(color, 1.0 - p), float(e["width"]) * (1.0 - p * 0.5), true)
				draw_set_transform_matrix(Transform2D.IDENTITY)
			Kind.SPARKS:
				var n: int = int(e["n"])
				var reach: float = float(e["reach"])
				var sd: int = int(e["seed"])
				for k in n:
					var ang := TAU * float(k) / float(n) + float((sd + k * 37) % 100) * 0.02
					var dir := Vector2(cos(ang), sin(ang))
					var d0 := reach * (0.25 + 0.75 * p)
					var d1 := d0 + reach * 0.3 * (1.0 - p)
					draw_line(pos + dir * d0, pos + dir * d1, Color(color.lightened(0.3), 1.0 - p), 3.0)
			Kind.BEAM:
				var a2: float = sin(p * PI)
				var w: float = 34.0 * (1.0 - p * 0.6)
				draw_rect(Rect2(pos.x - w * 0.5, pos.y - 130.0, w, 130.0), Color(color, 0.35 * a2))
				draw_rect(Rect2(pos.x - w * 0.18, pos.y - 130.0, w * 0.36, 130.0), Color(1, 1, 1, 0.55 * a2))
			Kind.FIELD_WAVE:
				_draw_field_wave(pos, color, p)
			Kind.SIG_CIRCLE:
				_draw_sig_circle(e, p)
			Kind.SIG_LINE:
				_draw_sig_line(e, p)
			Kind.SHARDS:
				_draw_shards(e, p)
			Kind.FRAMES:
				var fr: Dictionary = e["frames"]
				var regions: Array[Rect2] = fr["regions"]
				var idx: int = mini(int(p * float(regions.size())), regions.size() - 1)
				var sz: float = float(e["size"])
				draw_texture_rect_region(fr["tex"], Rect2(pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), regions[idx], Color(1, 1, 1, 1.0 - p * p))
			Kind.ASSET:
				var asset: Dictionary = e["frames"]
				var cells: Array[Rect2] = asset["regions"]
				var frame: int = mini(int(float(e["t"]) * float(asset.get("fps", 12.0))), cells.size() - 1)
				if bool(asset.get("loop", false)):
					frame = frame % cells.size()
				var size: float = float(e["size"])
				var alpha: float = minf(1.0, (1.0 - p) * 4.0) if bool(e["floor"]) else minf(1.0, (1.0 - p) * 6.0)
				if bool(e["floor"]):
					draw_set_transform(pos, 0.0, Vector2(1.0, 0.42))
					draw_texture_rect_region(asset["tex"], Rect2(-size * 0.5, -size * 0.5, size, size), cells[frame], Color(color, color.a * alpha * 0.68))
					draw_set_transform_matrix(Transform2D.IDENTITY)
				else:
					draw_texture_rect_region(asset["tex"], Rect2(pos - Vector2(size, size) * 0.5, Vector2(size, size)), cells[frame], Color(color, color.a * alpha))
			Kind.ASSET_BEAM:
				var beam: Dictionary = e["frames"]
				var beam_cells: Array[Rect2] = beam["regions"]
				var beam_frame: int = int(float(e["t"]) * float(beam.get("fps", 12.0))) % beam_cells.size()
				var length: float = float(e["length"])
				var width: float = float(e["width"])
				draw_set_transform(pos, float(e["angle"]), Vector2.ONE)
				draw_texture_rect_region(beam["tex"], Rect2(-length * 0.5, -width * 0.5, length, width), beam_cells[beam_frame], Color(color, color.a * minf(1.0, (1.0 - p) * 5.0)))
				draw_set_transform_matrix(Transform2D.IDENTITY)
			Kind.ATTACK_SWEEP:
				_draw_attack_sweep(e, p)
			Kind.CLASH_CONTACT:
				_draw_clash_contact(e, p)
			Kind.SIGNATURE_SCENE:
				_draw_signature_scene(e, p)
			Kind.SPECTRAL_ECHO:
				var rect: Rect2 = e["rect"]
				var offset: Vector2 = e["side"] * lerpf(7.0, 27.0, smoothstep(0.0, 0.67, p))
				var fade := 0.53 * (1.0 - p)
				for j in 2:
					rect.position = e["rect"].position + offset * (1.0 if j == 0 else -1.0) - Vector2(0.0, 7.0 * p)
					draw_texture_rect(e["tex"], rect, false, Color("bc85ff" if j == 0 else "8decf7", fade))
			Kind.MOVE_WAVE:
				_draw_move_wave(e, p)
			Kind.MOVE_BEAM:
				_draw_move_beam(e, p)
			Kind.MOVE_ROCKS:
				_draw_move_rocks(e, p)
			Kind.MOVE_STORM:
				_draw_move_storm(e, p)
			Kind.MOVE_PSYCHIC:
				_draw_move_psychic(e, p)
			Kind.MOVE_DRAIN:
				_draw_move_drain(e, p)
			Kind.MOVE_BUBBLES:
				_draw_move_bubbles(e, p)
			Kind.MOVE_QUAKE:
				_draw_move_quake(e, p)
			Kind.BALL_ENTER:
				_draw_ball_enter(e)
			Kind.HIT_ARC:
				_draw_hit_arc(e, p)
			Kind.DUST:
				_draw_dust(e, p)
			Kind.DEBRIS:
				_draw_debris(e, p)
			Kind.PILLARS:
				_draw_pillars(e, p)
			Kind.STREAK:
				_draw_streak(e, p)
			Kind.PLUS:
				_draw_plus(e, p)
			Kind.DOME:
				_draw_dome(e, p)
			Kind.FAN:
				_draw_fan(e, p)
			Kind.ELEMENTAL:
				_draw_elemental(e, p)
			Kind.BOLT:
				_draw_bolt(e, p)
			Kind.ARCS:
				_draw_arcs(e, p)
			Kind.ORBIT:
				_draw_orbit(e, p)
			Kind.CONVERGE:
				_draw_converge(e, p)
			Kind.GLYPH:
				var rise: float = 26.0 * float(e["s"]) * (1.0 - (1.0 - p) * (1.0 - p))
				var ga: float = 1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35
				var pop: float = 1.0 + 0.35 * maxf(0.0, 1.0 - p * 6.0)
				draw_glyph(self, str(e["g"]), pos + Vector2(0, -rise), float(e["size"]) * pop, Color(color, ga))
			Kind.SPEEDLINES:
				_draw_speedlines(e, p)
			Kind.AFTERIMAGE:
				var n_ai: int = int(e["n"])
				var d_ai: Vector2 = e["dir"]
				for k in n_ai:
					var off := -d_ai * (14.0 + 12.0 * float(k)) * float(e["s"]) * (0.6 + 0.4 * p)
					draw_arc(pos + off, 16.0 * float(e["s"]), 0.0, TAU, 20, Color(color, (1.0 - p) * (0.6 - 0.15 * float(k))), 3.0, true)
			Kind.SLASH:
				_draw_slash(e, p)
			Kind.CRACKS:
				_draw_cracks(e, p)
			Kind.LATTICE:
				_draw_lattice(e, p)
			Kind.FLASH:
				var fr: float = float(e["r"]) * (0.6 + 0.4 * p)
				draw_circle(pos, fr, Color(color.lerp(Color.WHITE, 0.6), 0.75 * (1.0 - p)))
			Kind.SPIRAL:
				_draw_spiral(e, p)
			Kind.STARBURST:
				_draw_starburst(pos, float(e["r"]) * (0.5 + 0.7 * p), int(e["n"]), Color(color, 1.0 - p), 0.0)
			Kind.STARS:
				var ns: int = int(e["n"])
				var sa: float = 1.0 if p < 0.75 else 1.0 - (p - 0.75) / 0.25
				for k in ns:
					var ang := float(e["t"]) * 5.0 + TAU * float(k) / float(maxi(1, ns))
					var q := pos + Vector2(cos(ang) * float(e["r"]), -18.0 * float(e["s"]) + sin(ang) * float(e["r"]) * 0.35)
					_draw_starburst(q, 6.0 * float(e["s"]), 5, Color(color, sa), 0.45)
			Kind.BARRIER:
				_draw_barrier(self, pos, float(e["r"]) * (0.75 + 0.25 * minf(1.0, p * 5.0)), color, 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4, float(e["t"]), true)
			Kind.CRIT:
				_draw_crit(e, p)


# --- Primitive drawing ---

# From the caster: one trunk with branches to the target. With sky set: n bolts falling near the target.
func _draw_bolt(e: Dictionary, p: float) -> void:
	var col: Color = e["color"]
	var flicker: float = 1.0 if int(float(e["t"]) * 30.0) % 3 != 0 else 0.55
	var a: float = (1.0 - p) * flicker
	var w: float = float(e["w"])
	var sd: int = int(e["seed"])
	if bool(e["sky"]):
		var c: Vector2 = e["pos"]
		var n: int = maxi(1, int(e["n"]))
		for k in n:
			var foot := c + Vector2(float(k - (n - 1) * 0.5) * 22.0 * float(e["s"]), float((sd + k * 11) % 9) - 4.0)
			_jagged(foot + Vector2(float((sd + k * 7) % 30) - 15.0, -170.0), foot, 7, sd + k * 13, Color(col.lightened(0.45), a), w, int(e["branches"]) if k == 0 else 0)
			draw_circle(foot, 10.0 * float(e["s"]) * (1.0 - p), Color(1, 1, 1, a))
		return
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	_jagged(a0, b0, 8, sd, Color(col.lightened(0.45), a), w, int(e["branches"]))


func _jagged(a0: Vector2, b0: Vector2, segs: int, sd: int, col: Color, w: float, branches: int) -> void:
	var d := b0 - a0
	var n := Vector2(-d.y, d.x).normalized()
	var amp := clampf(d.length() * 0.08, 5.0, 18.0)
	var prev := a0
	for j in range(1, segs + 1):
		var q := float(j) / float(segs)
		var jit := 0.0 if j == segs else float(((sd + j * 17) % 11) - 5) / 5.0 * amp
		var nxt := a0.lerp(b0, q) + n * jit
		draw_line(prev, nxt, col, w)
		draw_line(prev, nxt, Color(1, 1, 1, col.a), maxf(1.0, w * 0.4))
		if branches > 0 and j < segs and j % 3 == 1:
			var bend := nxt + (d.normalized().rotated(0.7 * (1.0 if j % 2 == 0 else -1.0))) * amp * 2.2
			draw_line(nxt, bend, Color(col, col.a * 0.8), maxf(1.0, w * 0.5))
			branches -= 1
		prev = nxt


# With sky = false and a separate target the waves travel towards it; otherwise they spread from pos.
func _draw_arcs(e: Dictionary, p: float) -> void:
	var col: Color = e["color"]
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	var d: Vector2 = e["dir"]
	var spread: float = float(e["spread"])
	var n: int = maxi(1, int(e["n"]))
	var travel := a0.distance_to(b0) > 4.0
	for k in n:
		var ph := clampf(p * 1.3 - float(k) * 0.12, 0.0, 1.0)
		if ph <= 0.0:
			continue
		var c: Vector2
		var r: float
		if travel:
			c = a0.lerp(b0, ph)
			r = 18.0 * float(e["s"]) + 8.0 * float(k)
		else:
			c = a0
			r = float(e["len"]) * ph + 6.0
		var aa := (1.0 - ph) * 0.9 + 0.1
		if spread >= TAU - 0.01:
			draw_arc(c, r, 0.0, TAU, 32, Color(col.lightened(0.3), aa), 3.0, true)
		else:
			var base := d.angle()
			draw_arc(c, r, base - spread * 0.5, base + spread * 0.5, 14, Color(col.lightened(0.3), aa), 3.5, true)
			# Sparks on the arc set it apart from a plain bolt.
			var tip := c + Vector2(cos(base), sin(base)) * r
			draw_line(tip, tip + d.rotated(0.9) * 6.0, Color(1, 1, 1, aa), 2.0)


func _draw_orbit(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r: float = float(e["r"]) * (0.7 + 0.3 * minf(1.0, p * 4.0))
	var a: float = 1.0 if p < 0.7 else 1.0 - (p - 0.7) / 0.3
	var t: float = float(e["t"])
	for k in n:
		var ang := t * float(e["spin"]) + TAU * float(k) / float(n)
		var q := c + Vector2(cos(ang) * r, sin(ang) * r * 0.45)
		draw_orbit_item(self, str(e["shape"]), q, ang + PI * 0.5, 9.0 * float(e["s"]), Color(col, a))


# Shapes: blade, leaf, star, orb.
static func draw_orbit_item(ci: CanvasItem, shape: String, q: Vector2, ang: float, sz: float, col: Color) -> void:
	var d := Vector2(cos(ang), sin(ang))
	var n := Vector2(-d.y, d.x)
	match shape:
		"blade":
			ci.draw_colored_polygon(PackedVector2Array([q - d * sz * 1.2, q + n * sz * 0.28, q + d * sz * 1.3, q - n * sz * 0.28]), Color(col.lightened(0.5), col.a))
			ci.draw_line(q - d * sz * 1.2, q - d * sz * 1.6, Color(col.darkened(0.3), col.a), maxf(1.5, sz * 0.35))
			ci.draw_line(q - d * sz * 1.2 + n * sz * 0.5, q - d * sz * 1.2 - n * sz * 0.5, Color(col.darkened(0.2), col.a), maxf(1.5, sz * 0.25))
		"leaf":
			ci.draw_colored_polygon(PackedVector2Array([q - d * sz, q + n * sz * 0.5, q + d * sz, q - n * sz * 0.5]), col)
		"star":
			_draw_starburst_static(ci, q, sz, 5, col, 0.45)
		_:
			ci.draw_circle(q, sz * 0.55, col)
			ci.draw_circle(q, sz * 0.25, Color(1, 1, 1, col.a))


func _draw_converge(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r0: float = float(e["r"])
	var sd: int = int(e["seed"])
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 23) % 40) * 0.02
		var d := Vector2(cos(ang), sin(ang))
		var ph := clampf(p * 1.25 - float(k % 3) * 0.08, 0.0, 1.0)
		var outer := r0 * (1.0 - ph) + 6.0
		var inner := maxf(4.0, outer - 16.0 * float(e["s"]))
		draw_line(c + d * outer, c + d * inner, Color(col.lightened(0.3), 0.3 + 0.7 * ph), 2.5)
	# Focus light, brighter towards the end.
	draw_circle(c, 5.0 + 9.0 * p * float(e["s"]), Color(col.lerp(Color.WHITE, 0.5), 0.25 + 0.5 * p))


func _draw_speedlines(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"])
	var d: Vector2 = e["dir"]
	var nrm := Vector2(-d.y, d.x)
	var a := 1.0 - p
	for k in n:
		var off := nrm * (float(k) - float(n - 1) * 0.5) * 9.0 * float(e["s"])
		var back := -d * (8.0 + l * p + float(k % 2) * 8.0)
		draw_line(c + off + back, c + off + back - d * l * (1.0 - p * 0.5), Color(col.lightened(0.4), a * 0.85), 2.5)


func _draw_slash(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"])
	var w: float = float(e["w"])
	var ang: float = float(e["angle"])
	var reach := minf(1.0, p * 4.0)
	var a := 1.0 if p < 0.5 else 1.0 - (p - 0.5) / 0.5
	for k in n:
		var dk := Vector2(cos(ang), sin(ang))
		if bool(e["cross"]) and k % 2 == 1:
			dk = Vector2(cos(-ang), sin(-ang))
		var nk := Vector2(-dk.y, dk.x)
		var off := nk * (float(k) - float(n - 1) * 0.5) * (w * 2.2)
		if bool(e["jaws"]):
			# Bite: upper and lower rows of teeth closing.
			var sgn := -1.0 if k % 2 == 0 else 1.0
			var gap := (1.0 - reach) * 14.0 * float(e["s"])
			var cc := c + Vector2(0, sgn * (gap + 6.0))
			draw_arc(cc, l * 0.4, (0.15 if sgn < 0 else PI + 0.15), (PI - 0.15 if sgn < 0 else TAU - 0.15), 10, Color(col.lightened(0.4), a), w, true)
			continue
		var a0 := c + off - dk * l * 0.5
		var b0 := a0 + dk * l * reach
		draw_line(a0, b0, Color(col, a * 0.6), w * 1.8)
		draw_line(a0, b0, Color(1, 1, 1, a), maxf(1.0, w * 0.5))


# The arc is centred behind the hit and bulges along the attack. It sweeps open in the first 12% of its life, so it has
# taken shape when hit-stop freezes it. Drawn with draw_primitive quads: triangulation fails on the very thin first slices.
func _draw_hit_arc(e: Dictionary, p: float) -> void:
	var d: Vector2 = e["dir"]
	var col: Color = e["color"]
	var r: float = float(e["r"])
	var w: float = float(e["w"])
	var sweep := minf(1.0, p / 0.12)
	var a := 1.0 if p < 0.4 else 1.0 - (p - 0.4) / 0.6
	var half := deg_to_rad(62.0)
	var c: Vector2 = e["pos"] - d * r * (0.6 - 0.35 * p)
	var sgn := -1.0 if bool(e["mirror"]) else 1.0
	var a0 := d.angle() - half * sgn
	var span := half * 2.0 * sgn * sweep
	var thick := w * (1.0 - 0.35 * p)
	# Dark rim (readable over a white flashing sprite), type colour, white core.
	var rim := Color(col.darkened(0.55), a * 0.55)
	var prev_ro := Vector2.ZERO
	var prev_ri := Vector2.ZERO
	var prev_o := Vector2.ZERO
	var prev_i := Vector2.ZERO
	var prev_co := Vector2.ZERO
	var prev_ci := Vector2.ZERO
	for k in HIT_ARC_SEGS + 1:
		var u := float(k) / float(HIT_ARC_SEGS)
		var ang := a0 + span * u
		var rd := Vector2(cos(ang), sin(ang))
		# Pointed ends, widest at the leading edge.
		var taper := 0.12 + 0.88 * sin(PI * clampf(u * 0.85 + 0.15 * sweep, 0.0, 1.0))
		var hw := thick * 0.5 * taper
		var ro := c + rd * (r + hw + 2.5)
		var ri := c + rd * (r - hw - 2.5)
		var o := c + rd * (r + hw)
		var n := c + rd * (r - hw)
		var co := c + rd * (r + hw * 0.32)
		var ci := c + rd * (r - hw * 0.32)
		if k > 0:
			_quad[0] = prev_ro
			_quad[1] = ro
			_quad[2] = ri
			_quad[3] = prev_ri
			draw_primitive(_quad, PackedColorArray([rim]), PackedVector2Array())
			_quad[0] = prev_o
			_quad[1] = o
			_quad[2] = n
			_quad[3] = prev_i
			draw_primitive(_quad, PackedColorArray([Color(col, a * 0.85)]), PackedVector2Array())
			_quad[0] = prev_co
			_quad[1] = co
			_quad[2] = ci
			_quad[3] = prev_ci
			draw_primitive(_quad, PackedColorArray([Color(1, 1, 1, a)]), PackedVector2Array())
		prev_ro = ro
		prev_ri = ri
		prev_o = o
		prev_i = n
		prev_co = co
		prev_ci = ci


# Flattened puffs spreading along the ground. A darker disc below each one keeps its outline on pale ground.
func _draw_dust(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var d: Vector2 = e["dir"]
	var col: Color = e["color"]
	var s: float = float(e["size"])
	var n: int = maxi(1, int(e["n"]))
	var sd: int = int(e["seed"])
	var kick: bool = bool(e["kick"])
	var ease := 1.0 - (1.0 - p) * (1.0 - p)
	var a := (1.0 - p) * minf(1.0, p * 12.0 + 0.4)
	var back := (-d).angle()
	for k in n:
		var u := (float(k) + 0.5) / float(n)
		var jitter := float((sd + k * 31) % 40) * 0.02 - 0.4
		var ang := (back + (u - 0.5) * deg_to_rad(140.0) + jitter * 0.4) if kick else (TAU * u + jitter)
		var reach := s * (0.45 + 0.35 * float((sd + k * 17) % 10) / 10.0)
		# Start away from the feet, where the sprite and its shadow would hide the puff.
		var off := Vector2(cos(ang), sin(ang) * 0.5) * (s * 0.22 + reach * ease)
		var r := s * (0.13 + 0.09 * float((sd + k * 13) % 5) / 5.0) * (0.6 + 0.7 * ease)
		var q := c + off - Vector2(0, s * 0.12 * ease)
		draw_set_transform(q, 0.0, Vector2(1.0, 0.7))
		draw_circle(Vector2(0, r * 0.35), r, Color(col.darkened(0.45), 0.4 * a))
		draw_circle(Vector2.ZERO, r * 0.86, Color(col, 0.75 * a))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_cracks(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var l: float = float(e["len"]) * minf(1.0, p * 3.0)
	var sd: int = int(e["seed"])
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 19) % 30) * 0.03
		var d := Vector2(cos(ang), sin(ang) * 0.45)
		var mid := c + d * l * 0.5 + Vector2(-d.y, d.x) * float(((sd + k * 7) % 9) - 4)
		draw_polyline(PackedVector2Array([c, mid, c + d * l]), Color(col.darkened(0.35), a), 3.0)
		draw_polyline(PackedVector2Array([c, mid, c + d * l]), Color(col.lightened(0.35), a * 0.6), 1.2)


func _draw_lattice(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["r"]) * (0.8 + 0.2 * minf(1.0, p * 5.0))
	var flicker: float = 1.0 if int(float(e["t"]) * 20.0) % 2 == 0 else 0.6
	var a: float = (1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35) * flicker
	draw_lattice_shape(self, c, r, Color(col.lightened(0.3), a))


# Diamond with crossed diagonals: marks paralysis, freezing and binding.
static func draw_lattice_shape(ci: CanvasItem, c: Vector2, r: float, col: Color, w: float = 2.5) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0), c + Vector2(0, -r)])
	ci.draw_polyline(pts, col, w, true)
	for k in 3:
		var f := float(k + 1) / 4.0
		ci.draw_line(pts[0].lerp(pts[3], f), pts[1].lerp(pts[2], f), Color(col, col.a * 0.7), maxf(1.0, w * 0.6))
		ci.draw_line(pts[0].lerp(pts[1], f), pts[3].lerp(pts[2], f), Color(col, col.a * 0.7), maxf(1.0, w * 0.6))


func _draw_spiral(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = maxi(1, int(e["n"]))
	var r: float = float(e["r"])
	var turns: float = float(e["turns"])
	var a := 1.0 - p
	var t: float = float(e["t"])
	var pts := PackedVector2Array()
	for k in n:
		pts.clear()
		var off := TAU * float(k) / float(n) + t * 4.0
		for j in 17:
			var q := float(j) / 16.0
			var ang := off + q * TAU * turns
			var rr := r * q * (0.6 + 0.4 * p)
			pts.append(c + Vector2(cos(ang) * rr, sin(ang) * rr * 0.6))
		draw_polyline(pts, Color(col.lightened(0.25), a), 3.0, true)


func _draw_starburst(c: Vector2, r: float, n: int, col: Color, inner: float) -> void:
	_draw_starburst_static(self, c, r, n, col, inner)


# inner = 0 gives radiating spikes, above 0 a solid star.
static func _draw_starburst_static(ci: CanvasItem, c: Vector2, r: float, n: int, col: Color, inner: float) -> void:
	var m := maxi(3, n)
	if inner > 0.0:
		var pts := PackedVector2Array()
		for k in m * 2:
			var ang := -PI * 0.5 + PI * float(k) / float(m)
			pts.append(c + Vector2(cos(ang), sin(ang)) * (r if k % 2 == 0 else r * inner))
		ci.draw_colored_polygon(pts, col)
		return
	for k in m:
		var ang := TAU * float(k) / float(m) - PI * 0.5
		var d := Vector2(cos(ang), sin(ang))
		var nn := Vector2(-d.y, d.x)
		ci.draw_colored_polygon(PackedVector2Array([c + nn * r * 0.14, c + d * r, c - nn * r * 0.14]), col)


# Protect barrier: a honeycomb with a strong outline and a sweeping light, unlike the round shield bubble and the single
# hexagon of a partner's guard.
static func _draw_barrier(ci: CanvasItem, c: Vector2, r: float, col: Color, a: float, t: float, detailed: bool) -> void:
	var pts := PackedVector2Array()
	for k in 7:
		var ang := TAU * float(k) / 6.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	ci.draw_colored_polygon(pts.slice(0, 6), Color(col, 0.16 * a))
	ci.draw_polyline(pts, Color(col.lightened(0.4), 0.95 * a), 4.5, true)
	ci.draw_polyline(pts, Color(1, 1, 1, 0.6 * a), 1.5, true)
	if detailed:
		var cell := r * 0.32
		for k in 6:
			var ang2 := TAU * float(k) / 6.0 + PI / 6.0
			var q := c + Vector2(cos(ang2), sin(ang2)) * r * 0.55
			var hex := PackedVector2Array()
			for j in 7:
				var aj := TAU * float(j) / 6.0
				hex.append(q + Vector2(cos(aj), sin(aj)) * cell)
			ci.draw_polyline(hex, Color(col, 0.45 * a), 1.5, true)
		var sweep := fmod(t * 2.5, TAU)
		ci.draw_arc(c, r * 0.92, sweep, sweep + 0.7, 8, Color(1, 1, 1, 0.55 * a), 3.0, true)


func _draw_crit(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["r"])
	if p < 0.3:
		draw_circle(c, r * (0.5 + p), Color(1, 1, 1, 0.8 * (1.0 - p / 0.3)))
	_draw_starburst(c, r * (0.7 + 0.8 * p), 8, Color(col, 1.0 - p), 0.0)
	draw_arc(c, r * (0.6 + 1.1 * p), 0.0, TAU, 32, Color(col.lightened(0.3), 1.0 - p), 5.0 * (1.0 - p) + 1.0, true)


# Symbols shared by profiles, status marks and status icons. c is the centre, s half the height.
static func draw_glyph(ci: CanvasItem, g: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(1.5, s * 0.22)
	match g:
		"sword":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.22, -s * 0.2), c + Vector2(s * 0.22, s * 0.35),
				c + Vector2(-s * 0.22, s * 0.35), c + Vector2(-s * 0.22, -s * 0.2)]), col)
			ci.draw_line(c + Vector2(-s * 0.55, s * 0.4), c + Vector2(s * 0.55, s * 0.4), col, w)
			ci.draw_line(c + Vector2(0, s * 0.4), c + Vector2(0, s), col, w * 1.1)
		"arrow_up", "arrow_down", "chevrons":
			# Legacy status profiles share this small, non-directional light.
			ci.draw_circle(c, s * 0.21, Color(col, col.a * 0.62))
		"crit":
			_draw_starburst_static(ci, c, s, 4, col, 0.32)
			ci.draw_circle(c, s * 0.18, Color(1, 1, 1, col.a))
		"shield":
			var sh := PackedVector2Array([c + Vector2(-s * 0.7, -s * 0.7), c + Vector2(s * 0.7, -s * 0.7), c + Vector2(s * 0.7, 0.0), c + Vector2(0, s), c + Vector2(-s * 0.7, 0.0)])
			ci.draw_colored_polygon(sh, Color(col, col.a * 0.45))
			sh.append(sh[0])
			ci.draw_polyline(sh, col, w)
		"fist":
			ci.draw_rect(Rect2(c - Vector2(s * 0.6, s * 0.5), Vector2(s * 1.2, s)), col)
			for k in 3:
				ci.draw_line(c + Vector2(-s * 0.6 + s * 0.4 * float(k + 1), -s * 0.5), c + Vector2(-s * 0.6 + s * 0.4 * float(k + 1), -s * 0.1), Color(0, 0, 0, col.a * 0.5), 1.5)
		"eye":
			ci.draw_arc(c, s * 0.8, PI * 1.15, PI * 1.85, 10, col, w)
			ci.draw_arc(c, s * 0.8, PI * 0.15, PI * 0.85, 10, col, w)
			ci.draw_circle(c, s * 0.3, col)
		"wing":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s, s * 0.4), c + Vector2(s * 0.8, -s * 0.8), c + Vector2(s * 0.4, 0), c + Vector2(s, s * 0.2)]), col)
		"gift":
			var box := Rect2(c + Vector2(-0.78, -0.42) * s, Vector2(1.56, 1.24) * s)
			ci.draw_rect(box, Color(col, col.a * 0.34))
			ci.draw_rect(box, col, false, w)
			ci.draw_line(c + Vector2(0, -0.42) * s, c + Vector2(0, 0.82) * s, col, w)
			ci.draw_line(c + Vector2(-0.78, 0.09) * s, c + Vector2(0.78, 0.09) * s, col, w)
			for sign_x in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([c + Vector2(0, -0.42) * s,
					c + Vector2(sign_x * 0.47, -0.92) * s, c + Vector2(sign_x * 0.54, -0.60) * s,
					c + Vector2(0, -0.42) * s]), col, w)
		"heart":
			ci.draw_circle(c + Vector2(-s * 0.35, -s * 0.2), s * 0.4, col)
			ci.draw_circle(c + Vector2(s * 0.35, -s * 0.2), s * 0.4, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.72, -s * 0.05), c + Vector2(s * 0.72, -s * 0.05), c + Vector2(0, s * 0.8)]), col)
		"moon":
			ci.draw_circle(c, s * 0.7, col)
			ci.draw_circle(c + Vector2(s * 0.35, -s * 0.2), s * 0.55, Color(0.05, 0.07, 0.1, col.a * 0.9))
		"zzz":
			for k in 3:
				var o := c + Vector2(float(k) * s * 0.5 - s * 0.5, -float(k) * s * 0.45 + s * 0.3)
				var z := s * (0.35 + 0.12 * float(k))
				ci.draw_polyline(PackedVector2Array([o + Vector2(-z, -z), o + Vector2(z, -z), o + Vector2(-z, z), o + Vector2(z, z)]), col, maxf(1.2, w * 0.8))
		"drop":
			ci.draw_circle(c + Vector2(0, s * 0.25), s * 0.55, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.5, s * 0.1), c + Vector2(-s * 0.5, s * 0.1)]), col)
		"flame":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.6, s * 0.2), c + Vector2(0, s * 0.8), c + Vector2(-s * 0.6, s * 0.2)]), col)
			ci.draw_circle(c + Vector2(0, s * 0.3), s * 0.25, Color(1, 1, 0.8, col.a))
		"skull":
			ci.draw_circle(c + Vector2(0, -s * 0.15), s * 0.6, col)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.35, s * 0.25), Vector2(s * 0.7, s * 0.45)), col)
			ci.draw_circle(c + Vector2(-s * 0.22, -s * 0.15), s * 0.16, Color(0, 0, 0, col.a))
			ci.draw_circle(c + Vector2(s * 0.22, -s * 0.15), s * 0.16, Color(0, 0, 0, col.a))
		"fang":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.6, -s * 0.6), c + Vector2(-s * 0.1, -s * 0.6), c + Vector2(-s * 0.35, s * 0.6)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.1, -s * 0.6), c + Vector2(s * 0.6, -s * 0.6), c + Vector2(s * 0.35, s * 0.6)]), col)
		"mark":
			ci.draw_arc(c, s * 0.6, 0.0, TAU, 14, col, w)
			ci.draw_line(c + Vector2(-s, 0), c + Vector2(-s * 0.3, 0), col, w)
			ci.draw_line(c + Vector2(s * 0.3, 0), c + Vector2(s, 0), col, w)
		"bolt":
			ci.draw_polyline(PackedVector2Array([c + Vector2(s * 0.3, -s), c + Vector2(-s * 0.3, 0), c + Vector2(s * 0.3, 0), c + Vector2(-s * 0.3, s)]), col, w * 1.2)
		_:
			ci.draw_circle(c, s * 0.4, col)


# Few large shapes, so the type stays readable on small screens.
func _draw_elemental(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var element: String = e["element"]
	var scale: float = float(e["scale"])
	var a := 1.0 - p
	var r := (13.0 + 24.0 * p) * scale
	match element:
		"fire":
			for k in 5:
				var x := float(k - 2) * 8.0 * scale
				var foot := c + Vector2(x, 7.0 * scale)
				var tip := c + Vector2(x * 0.5, -(18.0 + float(k % 3) * 8.0) * scale - 22.0 * p * scale)
				draw_colored_polygon(PackedVector2Array([foot + Vector2(-5, 0) * scale, foot + Vector2(5, 0) * scale, tip]), Color(col, a * 0.8))
		"water":
			for k in 6:
				var ang := TAU * float(k) / 6.0
				var q := c + Vector2(cos(ang), sin(ang) * 0.6) * r
				draw_circle(q, (4.0 + float(k % 2) * 2.0) * scale * a, Color(col.lightened(0.35), a))
			draw_arc(c, r * 0.8, 0.0, TAU, 24, Color(col, a * 0.7), 3.0 * scale, true)
		"electric":
			for k in 4:
				var ang := TAU * float(k) / 4.0 + PI * 0.25
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var tip := c + d * r * 1.55
				draw_polyline(PackedVector2Array([c, c + d * r * 0.6 + n * 7.0 * scale, c + d * r * 0.9 - n * 5.0 * scale, tip]), Color(col.lightened(0.3), a), 4.0 * scale, true)
		"grass", "bug":
			for k in 5:
				var ang := TAU * float(k) / 5.0 + p * (0.5 if element == "bug" else -0.3)
				var d := Vector2(cos(ang), sin(ang))
				var n := Vector2(-d.y, d.x)
				var q := c + d * r
				draw_colored_polygon(PackedVector2Array([q - d * 9.0 * scale, q + n * 6.0 * scale, q + d * 12.0 * scale, q - n * 6.0 * scale]), Color(col, a * 0.85))
		"rock", "ground":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * r
				if element == "rock":
					draw_colored_polygon(PackedVector2Array([q + Vector2(-5, 4) * scale, q + Vector2(0, -7) * scale, q + Vector2(7, -2) * scale, q + Vector2(5, 6) * scale]), Color(col, a))
				else:
					draw_circle(q + Vector2(0, 7.0 * p) * scale, 6.0 * scale * a, Color(col, a * 0.75))
		"poison":
			for k in 5:
				var q := c + Vector2(float(k - 2) * 12.0, -r * (0.4 + float(k % 3) * 0.25)) * scale
				draw_arc(q, (5.0 + float(k % 2) * 3.0) * scale, 0.0, TAU, 16, Color(col, a), 2.5 * scale, true)
		"ice":
			for k in 6:
				var ang := TAU * float(k) / 6.0
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * r
				draw_colored_polygon(PackedVector2Array([q - d * 8.0 * scale, q + Vector2(-d.y, d.x) * 3.5 * scale, q + d * 8.0 * scale, q - Vector2(-d.y, d.x) * 3.5 * scale]), Color(col.lightened(0.4), a))
		"flying", "dark":
			for k in 3:
				var base := float(k) * TAU / 3.0 + p * (2.0 if element == "flying" else -1.0)
				draw_arc(c, r * (0.7 + 0.15 * float(k)), base, base + PI * 0.6, 12, Color(col, a), 3.0 * scale, true)
		"psychic", "ghost", "dragon":
			for k in 3:
				var rr := r * (0.5 + float(k) * 0.27)
				draw_arc(c, rr, p * TAU + float(k), p * TAU + float(k) + PI * 1.3, 24, Color(col, a * (1.0 - float(k) * 0.2)), (4.0 - float(k)) * scale, true)
		"fairy", "steel":
			for k in 5:
				var ang := TAU * float(k) / 5.0
				var q := c + Vector2(cos(ang), sin(ang)) * r
				draw_line(q + Vector2(-6, 0) * scale, q + Vector2(6, 0) * scale, Color(col, a), 2.5 * scale)
				draw_line(q + Vector2(0, -6) * scale, q + Vector2(0, 6) * scale, Color(col, a), 2.5 * scale)
		"fighting", "normal":
			for k in 3:
				var q := c + Vector2(-15.0 + float(k) * 13.0, -r * 0.5 + float(k) * 5.0) * scale
				draw_line(q, q + Vector2(18, 21) * scale, Color(col, a), (5.0 if element == "fighting" else 3.0) * scale)


func _frame_at(frames: Dictionary, t: float, fps: float) -> int:
	var regions: Array[Rect2] = frames["regions"]
	return int(t * fps) % regions.size()


func _draw_sig_circle(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var r: float = float(e["radius"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# Flash: the whole area goes from white to the type colour.
	if p < 0.25:
		var k := 1.0 - p / 0.25
		draw_circle(c, r, Color(col.lerp(Color.WHITE, k), 0.55 * k + 0.2))
	# Two shock rings.
	for ring in 2:
		var rp := clampf(p * 1.4 - float(ring) * 0.18, 0.0, 1.0)
		if rp <= 0.0:
			continue
		var rr := r * (0.5 + 0.9 * (1.0 - (1.0 - rp) * (1.0 - rp)))
		draw_arc(c, rr, 0.0, TAU, 48, Color(col.lightened(0.4), 1.0 - rp), 8.0 * (1.0 - rp) + 2.0, true)
	# Lightning.
	if p < 0.45 and str(e.get("element", "electric")) == "electric":
		var a := 1.0 - p / 0.45
		var sd: int = int(e["seed"])
		for k in 5:
			var ang := TAU * float(k) / 5.0 + float((sd + k * 31) % 50) * 0.02
			var foot := c + Vector2(cos(ang), sin(ang) * 0.6) * r * 0.55
			var top := foot + Vector2(0, -150.0)
			var prev := top
			for j in range(1, 6):
				var q := float(j) / 5.0
				var jitter := float(((sd + k * 17 + j * 13) % 9) - 4) * 4.0
				var nxt := top.lerp(foot, q) + Vector2(jitter, 0)
				draw_line(prev, nxt, Color(col.lightened(0.5), a), 5.0)
				draw_line(prev, nxt, Color(1, 1, 1, a), 2.0)
				prev = nxt
	# Enlarged frames.
	if not (e["frames"] as Dictionary).is_empty():
		var fr: Dictionary = e["frames"]
		var regions: Array[Rect2] = fr["regions"]
		var idx := _frame_at(fr, t, 16.0)
		# At most 3x the original size; scaling small art to the full radius turns it into blocks.
		var s := minf(r * 2.5, regions[idx].size.x * 3.0)
		var a2 := 1.0 if p < 0.7 else 1.0 - (p - 0.7) / 0.3
		draw_texture_rect_region(fr["tex"], Rect2(c - Vector2(s, s) * 0.5, Vector2(s, s)), regions[idx], Color(1.4, 1.4, 1.4, a2))
	else:
		draw_circle(c, r * (1.0 - p) * 0.6, Color(1, 1, 1, 0.7 * (1.0 - p)))


func _draw_sig_line(e: Dictionary, p: float) -> void:
	var o: Vector2 = e["pos"]
	var d: Vector2 = e["dir"]
	var n := Vector2(-d.y, d.x)
	var length: float = float(e["length"])
	var w: float = float(e["width"])
	var col: Color = e["color"]
	var t: float = float(e["t"])
	# The beam reaches its end within 15% of its life, holds, then narrows and fades.
	var reach := length * clampf(p / 0.15, 0.0, 1.0)
	var fade := 1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35
	var ww := w * (1.0 if p < 0.65 else fade)
	_fill_quad(o, d, n, reach, ww * 1.25, Color(col, 0.35 * fade))
	_fill_quad(o, d, n, reach, ww * 0.8, Color(col.lightened(0.2), 0.75 * fade))
	_fill_quad(o, d, n, reach, ww * 0.3, Color(1, 1, 1, 0.9 * fade))
	if not (e["frames"] as Dictionary).is_empty() and reach > 1.0:
		var fr: Dictionary = e["frames"]
		var regions: Array[Rect2] = fr["regions"]
		var tile := maxf(16.0, ww * 0.9)
		var scroll := fmod(t * 420.0, tile)
		var count := int(reach / tile) + 1
		for k in count:
			var along := float(k) * tile + scroll - tile * 0.5
			if along < 0.0 or along > reach - tile * 0.3:
				continue
			var idx := (_frame_at(fr, t, 14.0) + k) % regions.size()
			draw_set_transform(o + d * along, d.angle(), Vector2.ONE)
			draw_texture_rect_region(fr["tex"], Rect2(-tile * 0.5, -tile * 0.5, tile, tile), regions[idx], Color(1.2, 1.2, 1.2, fade))
		draw_set_transform_matrix(Transform2D.IDENTITY)
	if p >= 0.15:
		var ip := (p - 0.15) / 0.85
		draw_arc(o + d * length, w * (0.4 + 0.8 * ip), 0.0, TAU, 32, Color(col.lightened(0.4), 1.0 - ip), 6.0 * (1.0 - ip) + 1.0, true)


func _fill_quad(o: Vector2, d: Vector2, n: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5 or width <= 0.5:
		return
	var h := width * 0.5
	_quad[0] = o + n * h
	_quad[1] = o + d * length + n * h
	_quad[2] = o + d * length - n * h
	_quad[3] = o - n * h
	draw_colored_polygon(_quad, col)


func _draw_shards(e: Dictionary, p: float) -> void:
	var pts: PackedVector2Array = e["points"]
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var a := 1.0 - p
	for k in pts.size():
		var base: Vector2 = pts[k]
		var out := (base - c).normalized()
		if out.length_squared() < 0.01:
			out = Vector2(cos(float(k)), sin(float(k)))
		var disp := out * 40.0 * p + Vector2(0, 90.0 * p * p)
		var tang := Vector2(-out.y, out.x) * 9.0
		var spin := float(k % 3 - 1) * p * 1.5
		var a0 := base + disp + tang.rotated(spin)
		var a1 := base + disp - tang.rotated(spin)
		draw_line(a0, a1, Color(col, a), 4.0)


func _draw_field_wave(origin: Vector2, color: Color, p: float) -> void:
	var max_r := arena_rect.size.length()
	var ease_p := 1.0 - (1.0 - p) * (1.0 - p)
	var a := 1.0 - p
	# A light tint over the whole arena before the ring finishes it.
	draw_rect(arena_rect, Color(color, 0.08 * a))
	for ring in 2:
		var r := max_r * ease_p - float(ring) * 36.0
		if r <= 4.0:
			continue
		var n := _wave_points.size()
		for k in n:
			var ang := TAU * float(k) / float(n - 1)
			var pt := origin + Vector2(cos(ang), sin(ang)) * r
			pt.x = clampf(pt.x, arena_rect.position.x + 3.0, arena_rect.end.x - 3.0)
			pt.y = clampf(pt.y, arena_rect.position.y + 3.0, arena_rect.end.y - 3.0)
			_wave_points[k] = pt
		draw_polyline(_wave_points, Color(color.lightened(0.35), a * (0.9 - 0.4 * float(ring))), 6.0 - float(ring) * 2.0, true)


func _draw_debris(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var t: float = float(e["t"])
	var style: String = str(e.get("style", "wood"))
	if style != "wood":
		_draw_debris_style(e, p, style)
		return
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 29) % 40) * 0.03
		var spd := 70.0 + float((sd + k * 13) % 50)
		var off := Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.5 * t - 150.0 * t + 380.0 * t * t)
		var q := c + off
		var rot := float(k % 2 * 2 - 1) * t * 9.0
		var hw := 5.0 + float(k % 3)
		var hh := 2.5
		var ax := Vector2(cos(rot), sin(rot))
		var ay := Vector2(-ax.y, ax.x)
		var poly := PackedVector2Array([q - ax * hw - ay * hh, q + ax * hw - ay * hh, q + ax * hw + ay * hh, q - ax * hw + ay * hh])
		draw_colored_polygon(poly, Color(col.darkened(0.15 * float(k % 3)), a))
	if p < 0.35:
		var k2 := 1.0 - p / 0.35
		draw_circle(c, 26.0 * (1.0 - k2 * 0.5), Color(1, 0.95, 0.8, 0.45 * k2))


# Styles: drops, bubbles, powder, dirt, rock, dust (along the ground, for fainting) and confetti.
func _draw_debris_style(e: Dictionary, p: float, style: String) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var t: float = float(e["t"])
	var a := 1.0 if p < 0.55 else 1.0 - (p - 0.55) / 0.45
	for k in n:
		var ang := TAU * float(k) / float(n) + float((sd + k * 29) % 40) * 0.03
		var spd := 60.0 + float((sd + k * 13) % 50)
		match style:
			"bubbles":
				var q := c + Vector2(cos(ang) * 22.0 * p, -70.0 * p * (0.5 + float(k % 3) * 0.25))
				draw_arc(q, 3.0 + float(k % 3) * 1.5, 0.0, TAU, 12, Color(col.lightened(0.35), a), 1.8, true)
			"powder":
				var q2 := c + Vector2(cos(ang), sin(ang) * 0.6) * (10.0 + 30.0 * p) + Vector2(0, -10.0 * p)
				draw_circle(q2, 2.5 + 2.0 * p, Color(col, a * 0.75))
			"drops":
				var q3 := c + Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.4 * t - 120.0 * t + 320.0 * t * t)
				draw_circle(q3, 3.5 * (1.0 - p * 0.4), Color(col.lightened(0.3), a))
			"dust":
				# Grey puffs spread sideways, fast then slow, growing and fading.
				var side := 1.0 if k % 2 == 0 else -1.0
				var ez := 1.0 - (1.0 - p) * (1.0 - p)
				var spread := 10.0 + (18.0 + float((sd + k * 17) % 16)) * ez
				var q5 := c + Vector2(side * spread * (0.7 + 0.3 * absf(cos(ang))), sin(ang) * 2.5 - (2.0 + 5.0 * float(k % 3)) * ez)
				draw_circle(q5, (3.0 + float(k % 3)) * (1.0 + 1.2 * ez), Color(col, 0.6 * (1.0 - p) * (1.0 - p * 0.3)))
			"confetti":
				# Confetti is thrown up, then drifts down swaying. Pieces narrow as they flip; the first uses the caller's colour.
				var pc: Color = col if k % CONFETTI.size() == 0 else CONFETTI[k % CONFETTI.size()]
				var vx := cos(ang) * (50.0 + float((sd + k * 13) % 60))
				var vy := -150.0 - float((sd + k * 7) % 80)
				var q6 := c + Vector2(vx * t + sin(t * 7.0 + float(k)) * 6.0, vy * t + 230.0 * t * t)
				var flip := absf(cos(t * (7.0 + float(k % 5)) + float(k)))
				draw_rect(Rect2(q6 - Vector2(4.5, 0.8 + 2.6 * flip), Vector2(9.0, 1.6 + 5.2 * flip)), Color(pc, a))
			"rock", "dirt":
				var q4 := c + Vector2(cos(ang) * spd * t, sin(ang) * spd * 0.5 * t - 140.0 * t + 360.0 * t * t)
				var hw := 4.0 + float(k % 3)
				if style == "rock":
					draw_colored_polygon(PackedVector2Array([q4 + Vector2(-hw, hw * 0.6), q4 + Vector2(0, -hw), q4 + Vector2(hw, -hw * 0.2), q4 + Vector2(hw * 0.6, hw)]), Color(col.darkened(0.1 * float(k % 3)), a))
				else:
					draw_circle(q4, hw * 0.7, Color(Color("8a6a45").darkened(0.1 * float(k % 3)), a))
			_:
				draw_circle(c + Vector2(cos(ang), sin(ang)) * 30.0 * p, 3.0, Color(col, a))


# Flight first (spin and ghosts), then the opening (halves apart, flash, rays, ground ring).
func _draw_ball_enter(e: Dictionary) -> void:
	var t: float = float(e["t"])
	var bt: float = float(e["ball_t"])
	var feet: Vector2 = e["pos"]
	var from: Vector2 = e["from"]
	var accent: Color = e["color"]
	var land := feet + Vector2(0, -6)
	if t < bt:
		var q := t / bt
		# The arc height depends on the distance.
		var arc := minf(70.0, from.distance_to(land) * 0.55)
		for k in 3:
			var qk := maxf(0.0, q - 0.07 * float(k + 1))
			var tp := from.lerp(land, qk) + Vector2(0, -arc * 4.0 * qk * (1.0 - qk))
			draw_circle(tp, 6.5 - float(k), Color(accent.lerp(Color.WHITE, 0.4), 0.35 - 0.1 * float(k)))
		var bp := from.lerp(land, q) + Vector2(0, -arc * 4.0 * q * (1.0 - q))
		draw_ball(self, bp, 9.5, t * 16.0, 1.0, e.get("ball", BALL_RED))
		return
	var p := clampf((t - bt) / maxf(0.01, float(e["life"]) - bt), 0.0, 1.0)
	var body := feet + Vector2(0, -float(e["body_h"]))
	var fade := 1.0 - p
	# Ground ring in the team colour.
	draw_set_transform(feet, 0.0, Vector2(1.0, 0.45))
	draw_arc(Vector2.ZERO, lerpf(10.0, 54.0, 1.0 - fade * fade), 0.0, TAU, 32, Color(accent, fade), 4.5 * (1.0 - p * 0.5), true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# The two halves fly apart.
	if p < 0.4:
		var hp := p / 0.4
		var ha := 1.0 - hp
		var top := land + Vector2(-4.0 * hp, -16.0 * hp)
		var bot := land + Vector2(3.0 * hp, 4.0 * hp)
		draw_colored_polygon(_half_disc(top, 9.5, PI - 0.9 * hp, TAU - 0.9 * hp), Color(e.get("ball", BALL_RED), ha))
		draw_colored_polygon(_half_disc(bot, 9.5, 0.4 * hp, PI + 0.4 * hp), Color(1, 1, 1, ha))
	# Rays pushed outwards.
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	var r0 := 6.0 + 30.0 * p
	var r1 := r0 + 30.0 * (1.0 - p * 0.6) * (0.75 + 0.25 * float((sd + 3) % 2))
	for k in n:
		var ang := TAU * float(k) / float(n) + float(sd % 31) * 0.05
		var d := Vector2(cos(ang), sin(ang) * 0.85)
		var nn := Vector2(-d.y, d.x) * (2.6 * fade + 0.4)
		var len_k := r1 if k % 2 == 0 else lerpf(r0, r1, 0.65)
		draw_colored_polygon(PackedVector2Array([body + d * r0 + nn, body + d * len_k, body + d * r0 - nn]), Color(Color.WHITE.lerp(accent, 0.25 * float(k % 2)), fade))
	# Brightest at the moment of opening, then shrinks quickly.
	var fa := fade * fade * fade
	draw_circle(body, 12.0 + 22.0 * p, Color(accent.lerp(Color.WHITE, 0.7), 0.35 * fa))
	draw_circle(body, 9.0 + 14.0 * p * (1.0 - p), Color(1, 1, 1, 0.95 * fa))


# Half disc from a0 to a1, closed through the centre.
static func _half_disc(c: Vector2, r: float, a0: float, a1: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 9:
		var ang := lerpf(a0, a1, float(k) / 8.0)
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts


# Also used when a unit is recalled. rot is the rotation, a the opacity, top the colour of the upper half.
static func draw_ball(ci: CanvasItem, c: Vector2, r: float, rot: float, a: float, top: Color = BALL_RED) -> void:
	ci.draw_circle(c, r + 1.2, Color(BALL_DARK, a))
	ci.draw_colored_polygon(_half_disc(c, r, PI + rot, TAU + rot), Color(top, a))
	ci.draw_colored_polygon(_half_disc(c, r, rot, PI + rot), Color(0.97, 0.97, 0.97, a))
	var d := Vector2(cos(rot), sin(rot)) * r
	ci.draw_line(c - d, c + d, Color(BALL_DARK, a), maxf(1.0, r * 0.22))
	ci.draw_circle(c, r * 0.36, Color(BALL_DARK, a))
	ci.draw_circle(c, r * 0.22, Color(1, 1, 1, a))
	# Highlight.
	ci.draw_circle(c + Vector2(-r * 0.4, -r * 0.45), r * 0.18, Color(1, 1, 1, 0.55 * a))


func _draw_pillars(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var sd: int = int(e["seed"])
	var a: float = sin(p * PI)
	for k in 3:
		var x := c.x + (float(k) - 1.0) * 18.0
		var h := 140.0 * minf(1.0, p * 2.5) * (1.0 if k == 1 else 0.75)
		var w := (14.0 if k == 1 else 8.0) * (1.0 - p * 0.4)
		draw_rect(Rect2(x - w * 0.5, c.y - h, w, h), Color(col, 0.35 * a))
		draw_rect(Rect2(x - w * 0.18, c.y - h, w * 0.36, h), Color(1, 1, 1, 0.6 * a))
	for k in 10:
		var ph := fmod(p * 1.6 + float((sd + k * 17) % 100) / 100.0, 1.0)
		var x2 := c.x + float(((sd + k * 23) % 60) - 30)
		var y2 := c.y - ph * 120.0
		draw_circle(Vector2(x2, y2), 2.5, Color(col.lightened(0.5), (1.0 - ph) * a))


func _draw_streak(e: Dictionary, p: float) -> void:
	var a0: Vector2 = e["pos"]
	var b0: Vector2 = e["to"]
	var col: Color = e["color"]
	var a := 1.0 - p
	draw_line(a0, b0, Color(col, 0.35 * a), 22.0 * (1.0 - p * 0.5))
	draw_line(a0, b0, Color(1, 1, 1, 0.6 * a), 6.0 * (1.0 - p * 0.5))
	for k in 4:
		var q := a0.lerp(b0, float(k + 1) / 5.0)
		draw_arc(q, 14.0 + 6.0 * p, 0.0, TAU, 20, Color(col, a * (0.3 + 0.15 * float(k))), 3.0, true)


func _draw_plus(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var n: int = int(e["n"])
	var sd: int = int(e["seed"])
	for k in n:
		var ph := clampf(p * 1.3 - float(k) * 0.05, 0.0, 1.0)
		if ph <= 0.0:
			continue
		var x := c.x + float(((sd + k * 31) % 50) - 25)
		var y := c.y - ph * 60.0 + float((sd + k * 7) % 12)
		var s := 5.0
		var cc := Color(col, 1.0 - ph)
		draw_line(Vector2(x - s, y), Vector2(x + s, y), cc, 3.0)
		draw_line(Vector2(x, y - s), Vector2(x, y + s), cc, 3.0)


func _draw_dome(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var r: float = float(e["radius"]) * (0.6 + 0.4 * minf(1.0, p * 4.0))
	var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
	var pts := PackedVector2Array()
	for k in 7:
		var ang := TAU * float(k) / 6.0 + PI / 6.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	draw_colored_polygon(pts.slice(0, 6), Color(col, 0.18 * a))
	draw_polyline(pts, Color(col.lightened(0.3), 0.9 * a), 4.0, true)
	for k in 6:
		draw_line(c, pts[k], Color(col, 0.25 * a), 2.0)


func _draw_fan(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["pos"]
	var col: Color = e["color"]
	var d: Vector2 = e["dir"]
	var n: int = int(e["n"])
	var spread: float = float(e["spread"])
	var length: float = float(e["length"]) * minf(1.0, p * 3.0)
	var a := 1.0 - p
	for k in n:
		var ang := (float(k) - float(n - 1) * 0.5) * (spread / maxf(1.0, float(n - 1)))
		var dir := d.rotated(ang)
		draw_line(c + dir * 12.0, c + dir * length, Color(col, 0.7 * a), 4.0)
		draw_circle(c + dir * length, 4.0, Color(1, 1, 1, a))


func _draw_move_wave(e: Dictionary, p: float) -> void:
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
		draw_polyline(points, Color(col.lightened(0.25 * float(2 - band)), fade * (0.9 - 0.2 * float(band))),
			(7.0 - float(band) * 1.5) * scale, true)
	for i in 5:
		var u := float(i) / 4.0 * 2.0 - 1.0
		var q := center + side * u * 44.0 * scale + dir * (18.0 + 8.0 * sin(float(i) * 2.4)) * scale
		draw_circle(q, (2.0 + float(i % 2)) * scale, Color(0.88, 0.98, 1.0, fade))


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
	draw_colored_polygon(PackedVector2Array([start, middle + side * width, tip, middle - side * width * 0.57]),
		Color("bd342c", fade * (0.63 if echo else 0.97)))
	draw_colored_polygon(PackedVector2Array([start, middle + side * width * 0.29, tip, middle - side * width * 0.21]),
		Color("ffe7c8", fade))
	if not echo:
		draw_line(start.lerp(tip, 0.25) + side * width * 0.86, start.lerp(tip, 0.85) + side * width * 0.44,
			Color("f87666", fade * 0.70), 2.0, true)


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
		draw_orbit_item(ci, "leaf", seed, flight * TAU, 10.0, Color("e4fb97"))
		return
	var growth := smoothstep(0.43, 0.94, progress)
	var stem := center + Vector2(-2.0, -6.0 - growth * 15.0)
	ci.draw_line(center, stem, Color("81dc7a"), 3.1, true)
	for i in [-1.0, 1.0]:
		var leaf := stem + Vector2(float(i) * (2.0 + growth * 5.0), 1.0)
		draw_orbit_item(ci, "leaf", leaf, -0.42 * float(i), 5.0 + growth * 5.5, Color("c3f090"))
	_draw_time_roots(ci, center, radius, growth, Vector2.UP, 0.32 + progress * 0.55)


static func _draw_time_roots(ci: CanvasItem, center: Vector2, radius: float, growth: float, direction: Vector2, alpha: float) -> void:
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
		_draw_starburst_static(ci, q, (1.0 - part) * size * 0.73, 4, Color(tint, 0.76 - part * 0.49), 0.49)
	_draw_starburst_static(ci, at, size, 5, tint, 0.48)
	_draw_starburst_static(ci, at, size * 0.61, 5, Color("fff9d9"), 0.48)


static func _draw_phoenix_feather_path(ci: CanvasItem, foot: Vector2, tip: Vector2, width: float, tint: Color, alpha: float) -> void:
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
	draw_polyline(points, Color("d3a254", alpha * 0.52), 7.2, true)
	draw_polyline(points, Color("fff2b5", alpha), 2.3, true)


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
		_draw_magnetic_bracket(ci, at, angle + PI, ink, alpha)


static func _draw_magnetic_bracket(ci: CanvasItem, at: Vector2, angle: float, tint: Color, alpha: float) -> void:
	var axis := Vector2.from_angle(angle)
	var side := axis.orthogonal()
	var metal := PackedVector2Array([at + axis * 7.0 - side * 5.0, at - side * 5.0,
		at - axis * 3.0, at + side * 5.0, at + axis * 7.0 + side * 5.0])
	ci.draw_polyline(metal, Color(tint.darkened(0.42), alpha), 5.0, true)
	ci.draw_polyline(metal, Color(tint, alpha), 2.0, true)


func _draw_signature_scene(e: Dictionary, p: float) -> void:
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
				draw_line(back + offset, end + offset, Color("c0ef7a", alpha * (0.93 if fired else 0.47)), 2.7 if fired else 1.6, true)
			if fired:
				for i in _scaled(8):
					var cutting := end.lerp(back, float(i) / 7.0)
					draw_orbit_item(self, "leaf", cutting + side * sin(i * 2.4) * radius * 0.54,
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
				draw_colored_polygon(facet, Color(Color("cbaff4") if shield else scene_color, 0.53 * alpha))
				draw_polyline(PackedVector2Array([facet[0], facet[1], facet[2]]), Color("f8ecff", alpha), 2.1, true)
			if not shield:
				draw_arc(start, radius * maxf(0.12, t), 0.0, TAU, 52, Color(scene_color, 0.86 * alpha), 3.2, true)
		"flood_break_surf":
			var travel := smoothstep(0.06, 0.71, p)
			var crest := start.lerp(end, travel * 0.76)
			draw_water_wall(self, crest, axis, radius * 0.81, p * 2.0, alpha * 0.95, 0.59 + 0.57 * sin(PI * travel))
			for i in _scaled(6):
				var point := crest + side * (float(i) - 2.5) * radius * 0.21 - axis * p * 32.0
				draw_circle(point, 2.8 * alpha, Color(scene_color, alpha))
		"absol_moon_edge":
			var tip := start.lerp(end, smoothstep(0.0, 0.49, p))
			var width := radius * 0.31
			if tip.distance_squared_to(start) > 9.0:
				var curve := start.lerp(tip, 0.68)
				var edge := PackedVector2Array([start, curve + side * width, tip, curve - side * width * 0.25])
				draw_colored_polygon(edge, Color("6c4a90", 0.85 * alpha))
				draw_line(start, tip, Color("e6ccfa", alpha), 2.5 if radius < 28.0 else 4.0, true)
		"gem_mirror_fracture", "chime_cut_note":
			var mirror := style == "gem_mirror_fracture"
			for i in _scaled(7):
				var spread := float(i) * 2.399
				var ray := Vector2.from_angle(spread)
				var at := start + ray * radius * (0.17 + 0.68 * p)
				var points := PackedVector2Array([at - ray * 3.0, at + ray.orthogonal() * 3.2, at + ray * 8.0])
				draw_colored_polygon(points, Color(scene_color if mirror else Color("a8d9ef"), alpha))
			if not mirror:
				draw_line(start - Vector2(11, -2), start + Vector2(-1, -12), Color("f2fafd", alpha), 3.1, true)
				draw_line(start + Vector2(4, -14), start + Vector2(14, -24), Color("f2fafd", alpha), 3.1, true)
		"spore_roll_dust", "spore_crushed", "spore_shattered":
			var roll := style == "spore_roll_dust"
			var burst := style == "spore_shattered"
			var dust := start.lerp(end, p * 0.62) if roll else start
			if not roll:
				draw_arc(dust, radius * (0.30 + p * (1.0 if burst else 0.58)), 0.0, TAU, 24,
					Color("c9d985", alpha * 0.78), 2.0, true)
			for i in _scaled(9):
				var ray := Vector2.from_angle(float(i) * 2.399)
				var at := dust + ray * radius * (0.39 + p * 0.85) - Vector2(0, (4.0 + i % 4 * 3.0) * sin(p * PI))
				draw_circle(at, (2.3 + float(i % 3) * 1.3) * alpha, Color("d7e584" if burst else "a9b85e", 0.86 * alpha))
		"ocean_barrel_parting":
			for flip in [-1.0, 1.0]:
				var n := side * float(flip)
				var drift := smoothstep(0.0, 0.93, p)
				var tip := start + (n * 0.78 + axis * 0.56) * radius * (1.12 + drift)
				var line := PackedVector2Array([start - axis * radius * 0.28, start + n * radius * 0.62, tip])
				draw_polyline(line, Color("81ddeb", alpha * 0.86), 8.0, true)
				draw_polyline(line, Color("e5fbff", alpha), 2.7, true)
		"magnet_dash_redirect":
			for i in 2:
				var at := start + axis * (10.0 + p * 18.0 - i * 9.0)
				draw_arc(at, radius * (0.57 + p * 0.31), axis.angle() - 0.92, axis.angle() + 0.92,
					17, Color("c1faff", alpha * 0.91), 3.2, true)
		"tether_reel":
			var reel := smoothstep(0.0, 0.73, p)
			var thread := PackedVector2Array()
			for i in 11:
				var f := float(i) / 10.0
				thread.append(start.lerp(end, lerpf(reel, 1.0, f)) + side * sin(f * TAU * 2.0) * (1.0 - reel) * 6.0)
			draw_polyline(thread, Color("e4afff", alpha * 0.87), 2.7, true)
		"jaw_unlock":
			draw_mawile_jaw(self, start, axis, radius, 1.0 - smoothstep(0.0, 0.82, p), alpha)
		"toxin_reaction":
			var phase := smoothstep(0.0, 0.73, p)
			for i in _scaled(8):
				var ray := Vector2.from_angle(float(i) * 2.40)
				var acid := start + ray * radius * (0.38 + phase * 0.73) - Vector2(0, sin(PI * p) * (10.0 + float(i % 3) * 13.0))
				draw_circle(acid, maxf(1.6, (7.0 + float(i % 3)) * alpha), Color("602095", 0.84 * alpha))
				draw_arc(acid, 4.0 + float(i % 3), -2.5, -0.33, 10, Color("ebadff", alpha), 2.0, true)
		"crunch_armor":
			for i in 5:
				var ray := Vector2.from_angle(float(i) * TAU / 5.0 + 0.51)
				var at := start + ray * radius * (0.42 + 0.81 * p)
				draw_line(at, at + ray.rotated(0.58) * radius * 0.28, Color("ffeac1", alpha), 2.7, true)
		"safeguard_shell":
			var travel := smoothstep(0.0, 0.60, p)
			var at := start.lerp(end, travel)
			for i in 2:
				var wing := -1.0 if i == 0 else 1.0
				var pin := at + Vector2(radius * wing * (0.40 + 0.37 * travel), -6.0)
				draw_arc(pin, radius * 0.32, -2.06, 1.82, 17, Color("fff2b5", alpha), 2.7, true)
			if travel >= 0.56:
				draw_set_transform(end, 0.0, Vector2(0.87, 1.18))
				draw_arc(Vector2.ZERO, radius * lerpf(0.37, 0.87, travel), -2.52, 2.52, 28, Color("fff2b5", alpha * 0.77), 3.0, true)
				draw_set_transform_matrix(Transform2D.IDENTITY)
		"horn_lift":
			var lift := smoothstep(0.05, 0.66, p)
			var tip := start.lerp(end + Vector2.UP * radius * 0.58, lift)
			var root := tip - axis * (radius * 0.49) + Vector2(0, radius * 0.47)
			var hook := PackedVector2Array([root, root.lerp(tip, 0.55) + side * radius * 0.16, tip])
			draw_polyline(hook, Color("92794b", alpha * 0.82), 9.5, true)
			draw_polyline(hook, Color("f6e6b0", alpha), 2.9, true)
		"ice_skate_scratch":
			var length := start.distance_to(end)
			for i in 2:
				var slant := side * (i * 9.0 - 4.5) * (0.82 + p * 0.15)
				var foot := start + slant
				draw_line(foot, foot + axis * length * (0.83 + p * 0.14), Color("9ae1fb", alpha * 0.72), 2.5, true)
		"bear_charge_spent":
			var blow := start.lerp(end, smoothstep(0.05, 0.48, p))
			for i in 3:
				var claw := side * (i * 13.0 - 13.0)
				draw_line(blow - axis * 13.0 + claw, blow + axis * radius * 0.80 + claw * 0.57, Color("ffb07d", alpha), 4.5, true)
		"inferno_snuffed":
			for i in _scaled(7):
				var tip := start.lerp(end, float(i) / 6.0)
				tip -= Vector2(0, sin(p * PI) * (10 + i * 4))
				draw_circle(tip, 3.0 + i % 3, Color("6d4e49", 0.72 * alpha))
		"undertow_open", "undertow_jaw":
			var opening := style == "undertow_open"
			var phase := smoothstep(0.0, 0.71, p)
			var jaw_center := start.lerp(end, phase * (0.91 if opening else 0.35))
			var snap := (1.0 - phase) * 0.40 if opening else phase * 0.40
			_draw_jaw(jaw_center, axis, radius, snap, alpha * (0.76 if opening else 0.94), Color("3f83a5"))
		"ferry_split":
			var break_age := smoothstep(0.0, 0.84, p)
			for i in _scaled(9):
				var lane := axis.rotated(lerpf(-1.14, 1.14, float(i) / 8.0))
				var bead := start + lane * radius * (0.39 + 1.19 * break_age)
				bead.y -= sin(PI * p) * (12 + (i % 4) * 8)
				draw_line(bead - lane * 9.0, bead, Color("bff3fd", alpha), 3.7, true)
				draw_circle(bead, 3.5 * alpha, Color("f2ffff", alpha))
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
				draw_polyline(PackedVector2Array([surface, curl - axis * 7.0, curl + axis * 11.0]),
					Color("d3fbff" if returning else "80c6e4", alpha), 3.1 if returning else 2.4, true)
		"gravity_ring_uncoil":
			var release := smoothstep(0.18, 0.82, p)
			draw_arc(start, radius * maxf(0.10, release), 0.0, TAU, 42, Color("dbabfa", alpha * 0.90), 3.8, true)
			for i in _scaled(8):
				var ray := Vector2.from_angle(float(i) * 2.4)
				var point := start + ray * radius * (0.34 + 0.63 * release)
				draw_line(point - ray * 8.0, point, Color("f0d4ff", alpha), 2.2, true)
		"pouch_jab":
			var travel := smoothstep(0.01, 0.57, p)
			var lo := start.lerp(end, travel)
			_draw_action_fist(lo, axis, radius * 0.63, Color("a8e5ff"), alpha)
			draw_arc(start, radius * (0.38 + p * 0.33), axis.angle() - 1.05, axis.angle() + 1.05,
				16, Color("d1f3ff", alpha * 0.66), 2.5, true)
		"jab_beat":
			var drive := smoothstep(0.0, 0.44, p)
			var punch := start.lerp(end, drive)
			if start.distance_squared_to(punch) > 2.0:
				draw_line(start.lerp(punch, p * 0.75), punch, Color(scene_color, alpha * 0.56), radius * 0.49, true)
			_draw_action_fist(punch, axis, radius, scene_color, alpha)
		"tidal_scissor_blade":
			var slide := smoothstep(0.0, 0.58, p)
			var tip := start.lerp(end, slide)
			var curve := PackedVector2Array([tip - axis * radius * 0.53, tip - axis * radius * 0.21 + side * radius * 0.21, tip])
			draw_polyline(curve, Color("3577a9", alpha * 0.79), radius * 0.24, true)
			draw_polyline(curve, Color(scene_color, alpha), 3.1, true)
		"leek_edge":
			var sweep := smoothstep(0.0, 0.58, p)
			var tip := start.lerp(end, sweep)
			draw_line(start.lerp(tip, 0.22), tip, Color("94b64c", alpha * 0.94), radius * 0.56, true)
			draw_line(start.lerp(tip, 0.58), tip, Color("e0fab0", alpha), 2.6, true)
		"ice_wall_turn":
			var shards := PackedVector2Array([start - side * radius * 0.82, start, start + side * radius * 0.82])
			draw_polyline(shards, Color("bceeff", alpha), 4.2, true)
			for i in 4:
				var ray := axis.rotated(-0.84 + float(i) * 0.56)
				var tip := start + ray * radius * (0.34 + p * 0.82)
				draw_line(tip - ray * 7.0, tip, Color("ebfcff", alpha), 2.1, true)
		"prism_decoy", "prism_spoons":
			for flip in [-1.0, 1.0]:
				var offset := side * float(flip) * radius * (1.0 + p * 0.26)
				var at := start + offset
				var tilt := axis.rotated(float(flip) * 0.55)
				draw_line(at - tilt * radius * 0.61, at + tilt * radius * 0.28, Color("ad81c4", alpha), 3.4, true)
				draw_arc(at + tilt * radius * 0.43, radius * 0.20, tilt.angle() - 2.45, tilt.angle() + 2.45,
					14, Color("fbe6ff", 0.88 * alpha), 2.5, true)
			if style == "prism_decoy":
				draw_line(start - axis * 14.0, end + axis * p * 16.0, Color("dabbee", alpha * 0.73), 2.5, true)
		"shadow_gap", "shadow_rise":
			var split := smoothstep(0.07, 0.73, p)
			var squash := Vector2(1.0, 0.55)
			var shadow := PackedVector2Array()
			for i in 12:
				var angle := TAU * float(i) / 12.0
				shadow.append(start + Vector2.from_angle(angle) * squash * radius * (0.70 + split * 0.36))
			draw_colored_polygon(shadow, Color("372546", alpha * 0.89))
			if style == "shadow_gap":
				draw_line(start - axis * radius, start + axis * (radius + p * 13.0), Color("c899e7", alpha), 3.0, true)
			else:
				var crown := start + Vector2.UP * (sin(PI * split) * radius)
				draw_line(start, crown, Color("8262a5", alpha), 6.4, true)
		"gallop_hooves":
			var strength := 1.0 if scene_color.r > 0.95 and scene_color.g > 0.80 else 0.65
			var fall := smoothstep(0.0, 0.35, p)
			for side_sign in [-1.0, 1.0]:
				var foot := start + side * float(side_sign) * radius * 0.39
				var toe := foot - Vector2(0.0, (1.0 - fall) * radius * strength)
				var hoof := radius * (0.20 + 0.08 * strength)
				draw_arc(toe, hoof, axis.angle() - 2.16, axis.angle() + 2.16, 19, Color(scene_color, alpha), 4.3, true)
				if fall > 0.63:
					ci_flame(self, foot, (Vector2.UP + axis * 0.35).normalized(),
						radius * sin(PI * p) * (0.55 + strength * 0.60), alpha)
		"bee_needle":
			var tip := start.lerp(end, smoothstep(0.0, 0.51, p))
			var base := start.lerp(tip, smoothstep(0.25, 0.91, p))
			if base.distance_squared_to(tip) < 4.0:
				return
			var width := side * radius * (0.58 + 0.42 * alpha)
			draw_colored_polygon(PackedVector2Array([base - width, tip, base + width]), Color(scene_color, 0.69 * alpha))
			draw_line(base, tip, Color("fff2d4", alpha), 2.2, true)
		"foxfire_tail_spark":
			var drift := smoothstep(0.04, 0.69, p)
			var head := start.lerp(end, drift)
			head.y -= 9.0 * sin(drift * PI)
			if start.distance_squared_to(head) > 4.0:
				draw_line(start.lerp(head, 0.37), head, Color("f99aaf", 0.49 * alpha), 3.6, true)
			ci_flame(self, head, Vector2.UP, radius * (0.55 + sin(drift * PI) * 0.45), alpha)
		"silver_wingbeat":
			var sweep := smoothstep(0.03, 0.8, p)
			var front := start + axis * radius * lerpf(-0.50, 0.64, sweep)
			for sign_side in [-1.0, 1.0]:
				var wing := side * float(sign_side)
				var edge := PackedVector2Array()
				for i in 10:
					var fraction := float(i) / 9.0
					edge.append(front + wing * radius * fraction * 0.92 - axis * radius * 0.43 * fraction * fraction)
				draw_polyline(edge, Color("8ca9a2", alpha * 0.72), 8.2, true)
				draw_polyline(edge, Color("f0ffe3", alpha * 0.93), 3.2, true)
				for i in _scaled(6):
					var dot := edge[mini(i * 2, 9)] - axis * (3.0 + p * (9.0 + i * 4.0))
					draw_circle(dot, maxf(1.0, (3.4 - float(i % 3)) * alpha), Color("fcffe2", alpha))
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
			draw_circle(start, rim, Color("846047" if muddy else "704d55", 0.39 * alpha))
			ground.append(ground[0])
			if lift > 0.06:
				draw_colored_polygon(ledge, Color("6d4639" if muddy else "654453", 0.87 * alpha))
			draw_polyline(ground, Color("bda07c" if muddy else "e3b698", 0.86 * alpha), 2.6, true)
			for i in _scaled(7):
				var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 0.21)
				var at := start + ray * rim * (0.48 + 0.43 * p) - Vector2(0.0, lift * (15.0 + 7.0 * float(i % 3)))
				if muddy:
					draw_circle(at, (5.0 + float(i % 2) * 3.0) * alpha, Color("a57350", alpha))
				else:
					_rock_shard(self, at, 19.0 * maxf(0.14, lift), 10.0, ray.x * 0.67, alpha)
		"elastic_whip":
			var extend := smoothstep(0.0, 0.31, p) * (1.0 - smoothstep(0.35, 0.92, p))
			var tip := start.lerp(end, extend)
			if start.distance_squared_to(tip) > 4.0:
				var bend := side * sin(p * TAU * 1.28) * radius * 0.38
				var near := start.lerp(tip, 0.32) + bend
				var middle := start.lerp(tip, 0.72) - bend * 0.49
				draw_polyline(PackedVector2Array([start, near, middle, tip]), Color("b867a5", 0.88 * alpha), radius, true)
				draw_polyline(PackedVector2Array([near, middle, tip]), Color("f7b2d9", 0.92 * alpha), radius * 0.55, true)
				draw_circle(tip, radius * 0.46, Color("eea2d8", alpha))
		"elastic_defense_draw":
			for i in 3:
				var travel := smoothstep(0.12 + float(i) * 0.085, 0.66 + float(i) * 0.115, p)
				var arc := side * (float(i) - 1.0) * 17.0 - Vector2(0, 8)
				var head := start.lerp(end, travel) + arc * sin(PI * travel)
				var tail_phase := maxf(0.0, travel - 0.26)
				var tail := start.lerp(end, tail_phase) + arc * sin(PI * tail_phase)
				if travel > 0.0 and travel < 1.0:
					draw_line(tail, head, Color("326b8e", alpha * 0.88), 8.2, true)
					draw_line(tail.lerp(head, 0.37), head, Color("8ef5f4", alpha), 4.0, true)
				_draw_starburst(head, maxf(2.0, 6.9 * alpha), 4, Color("d8fcff", alpha), 0.42)
			if p > 0.63:
				var bind := smoothstep(0.63, 0.92, p)
				draw_arc(end, radius * (0.42 + bind * 0.64), 0.0, TAU, 24, Color("94f7ef", alpha), 2.65, true)
		"elastic_deflect":
			var bend := smoothstep(0.03, 0.63, p)
			var span := side * radius * 0.71 * alpha
			var rebound := start.lerp(end, bend)
			var pad := PackedVector2Array([start - span, start - axis * radius * 0.34, start + span])
			draw_polyline(pad, Color("dc94c2", alpha), 7.0, true)
			draw_line(start, rebound, Color(scene_color, 0.92 * alpha), 3.6, true)
		"volt_net_fray":
			for i in 4:
				var outward := Vector2.from_angle(PI * float(i) * 0.5)
				var base := start + Vector2(outward.x, outward.y * 0.42) * radius * (0.68 + 0.46 * p)
				var cross := outward.orthogonal()
				draw_polyline(PackedVector2Array([base - cross * 7.0, base + outward * 4.5, base + cross * 4.4]),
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
				draw_polyline(edge, Color("6c899c", alpha * 0.71), 7.5 - float(i) * 2.0, true)
				draw_polyline(edge, Color("dffaff", alpha), 2.4 - float(i) * 0.65, true)
		"steel_chest_press":
			var forward := smoothstep(0.02, 0.51, p)
			var chest := start.lerp(end, forward)
			var rim := side * radius * 0.40 * alpha
			var plate := PackedVector2Array([chest - rim, chest + axis * 13.0 - rim * 0.60,
				chest + axis * 13.0 + rim * 0.60, chest + rim, chest - axis * 9.0])
			draw_colored_polygon(plate, Color("637b90", alpha * 0.82))
			draw_polyline(plate, Color("c8edfa", alpha), 2.4, true)
		"steel_press_hit":
			var squeeze := sin(PI * p) * radius * 0.40
			for sign_side in [-1.0, 1.0]:
				var edge := start + side * float(sign_side) * squeeze
				draw_line(edge - axis * 11.0, edge + axis * 14.0, Color("e2f6fe", alpha), 3.0, true)
		"steel_armor_refresh":
			var shine := radius * lerpf(0.53, 0.83, p)
			draw_arc(start, shine, axis.angle() - 0.85, axis.angle() + 0.85, 18, Color("bcd5dc", 0.72 * alpha), 2.0, true)
		"ditto_disguise":
			var rise := smoothstep(0.0, 0.86, p)
			for i in _scaled(8):
				var phase := float(i) * TAU / 8.0
				var ripple := Vector2(cos(phase), sin(phase) * 0.60)
				var at := start + ripple * radius * (0.47 + rise * 0.63)
				at.y -= sin(rise * PI) * radius * 0.78
				draw_circle(at, (2.5 + float(i % 3)) * alpha, Color(scene_color, 0.8 * alpha))
		"steel_one_plate", "steel_two_plates":
			var single := style == "steel_one_plate"
			for s in ([1.0] if single else [-1.0, 1.0]):
				var offset := side * float(s) * radius
				var lock := start + offset * lerpf(1.37, 0.57, smoothstep(0.0, 0.55, p))
				var span := axis * 12.0
				var plate := PackedVector2Array([lock - span + offset * 0.27, lock + span + offset * 0.16, lock + span * 0.81 - offset * 0.20, lock - span * 0.66 - offset * 0.21])
				draw_colored_polygon(plate, Color("80a3b3", alpha * 0.88))
				draw_polyline(plate, Color("e4f9ff", alpha), 2.0, true)
		"dread_fold":
			var shrink := smoothstep(0.0, 0.79, p)
			var r := radius * (1.0 - 0.71 * shrink)
			for i in 3:
				var angle := float(i) * TAU / 3.0 + shrink * 0.86
				draw_arc(start, r, angle, angle + 1.21, 17, Color("b87cdd", alpha * 0.91), 3.0, true)
			draw_circle(start, radius * 0.34 * shrink + 1.0, Color("75408e", 0.42 * alpha))
		"twin_pulse_muzzles":
			var merge := smoothstep(0.02, 0.57, p)
			for sign_side in [-1.0, 1.0]:
				var barrel := start + side * float(sign_side) * radius + axis * 4.0
				var out := barrel.lerp(end, merge)
				var tail := barrel.lerp(out, smoothstep(0.44, 0.91, p))
				draw_arc(barrel, radius * 0.42, 0.0, TAU, 18, Color("9aebff", alpha * (1.0 - merge)), 2.8, true)
				if tail.distance_squared_to(out) > 2.0:
					draw_pressure_stream(self, tail, out, radius * 0.45, p * 0.45, alpha)
			if merge >= 0.75 and p <= 0.63:
				draw_circle(end, 3.5 + 10.0 * sin(PI * p), Color("d6faff", 0.81 * alpha))
		"pulse_fan_splash":
			for i in 7:
				var ray := axis.rotated((float(i) - 3.0) * 0.32)
				var impact := start + ray * radius * (0.32 + p * 0.98) - Vector2.DOWN * sin(PI * p) * (6.0 + float(i % 3) * 7.0)
				draw_line(impact - ray * 6.0, impact, Color("a7effd", alpha), 3.0, true)
				draw_circle(impact + ray * 4.2, 2.55 * alpha, Color("edfcff", alpha))
		"magnetic_discharge":
			var travel := smoothstep(0.0, 0.85, p)
			for side_sign in [-1.0, 1.0]:
				var sign_value := float(side_sign)
				var root := start + Vector2(sign_value * radius * 0.72, -6.0)
				var arc := PackedVector2Array([root, root + Vector2(sign_value * 11.0, -9.0),
					root + Vector2(sign_value * 4.0, -17.0), root + Vector2(sign_value * 29.0, -28.0) * (0.67 + travel * 0.33)])
				draw_polyline(arc, Color("e5fcff", alpha), 3.0, true)
		"magnetic_lock", "magnetic_release":
			var closing := style == "magnetic_lock"
			var growth := smoothstep(0.0, 0.68, p)
			var split := smoothstep(0.0, 0.28, p) * (1.0 - smoothstep(0.30, 0.85, p))
			var gap := 0.65 + 0.82 * split if closing else lerpf(0.66, 1.40, growth)
			for sign_side in [-1.0, 1.0]:
				var n := float(sign_side)
				var clip := start + Vector2(n * radius * gap, -8.0)
				_draw_magnetic_bracket(self, clip, PI if n > 0.0 else 0.0, Color("a0e6eb") if n < 0.0 else Color("f3a7a5"), alpha)
		"pounce_skid":
			var slide := smoothstep(0.0, 0.74, p)
			for i in 4:
				var offset := -axis * (6.0 + float(i) * 7.0) + side * (9.0 if i % 2 else -9.0)
				var at := start + offset * (0.32 + slide) + axis * slide * 8.0
				ci_flame(self, at, (Vector2.UP - axis * 0.82).normalized(), radius * alpha * (0.48 + 0.2 * (i % 2)), alpha)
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
				ci_flame(self, at, flare.normalized(), maxf(0.1, radius * (0.57 + 0.33 * float(i % 3)) * live), alpha)
		"furret_footwork":
			var start_step := start.lerp(end, 0.18)
			var tail := start_step.lerp(end, smoothstep(0.07, 0.86, p))
			if tail.distance_squared_to(end) > 1.0:
				draw_line(tail, tail.lerp(end, 0.87), Color(scene_color, alpha * 0.83), maxf(1.5, radius * 0.21), true)
			for i in _scaled(5):
				var pace := float(i) / 4.0
				var dust := start_step.lerp(end, pace * 0.90) + side * ((pace - 0.5) * (8.0 + p * 10.0))
				dust.y -= sin(p * PI) * (5.0 + float(i % 2) * 5.0)
				draw_circle(dust, maxf(1.0, radius * (0.22 - pace * 0.12) * alpha), Color(scene_color, alpha * 0.78))
		"espeon_gem_flash":
			_draw_starburst(start, maxf(2.0, radius * sin(PI * p) * alpha), 4, Color("ffeefc", alpha), 0.28)
		"sun_petal_wave":
			var fraction := smoothstep(0.0, 0.81, p)
			var rim := radius * maxf(0.13, fraction)
			draw_arc(start, rim, 0.0, TAU, 54, Color("d9f0a3", alpha * 0.83), 2.6, true)
			for i in _scaled(8):
				var plant := Vector2.from_angle(float(i) * 2.40)
				var at := end.lerp(start + plant * radius * 0.86, fraction)
				draw_orbit_item(self, "leaf", at, plant.angle() + 2.1, 5.8, Color("e9ffce", alpha * 0.77))
		"sun_petal_heal":
			for i in 3:
				var flight := smoothstep(0.02 + float(i) * 0.08, 0.72 + float(i) * 0.08, p)
				var at := start.lerp(end, flight)
				at.y -= (14.0 + i * 6.0) * sin(PI * flight)
				draw_orbit_item(self, "leaf", at, p * 4.0 + i, 6.3, Color("ddffa8", alpha))
		"whirlpool_backwash":
			if start.distance_squared_to(end) > 4.0:
				var wave := start.lerp(end, smoothstep(0.0, 0.85, p))
				for i in 3:
					var across := side * radius * (float(i) - 1.0) * 0.7
					var foam := wave + across
					draw_line(foam - axis * (10.0 - i * 2.0), foam, Color("d3fbff", alpha), 3.4, true)
		"flame_toe", "flame_heel", "flame_heel_air":
			var heavy := style == "flame_heel"
			var front := start.lerp(end, smoothstep(0.0, 0.49, p))
			var root := start.lerp(front, smoothstep(0.23, 0.91, p))
			var bend := root.lerp(front, 0.57) + side * radius * (0.43 if heavy else 0.21) * alpha
			var core := Color("ffd6a0", alpha * 0.66) if style == "flame_heel_air" else Color("fff0a8", alpha)
			draw_polyline(PackedVector2Array([root, bend, front]), Color("ed6744", 0.86 * alpha), (11.2 if heavy else 5.3) * alpha, true)
			draw_polyline(PackedVector2Array([root, bend, front]), core, 2.6, true)
			if heavy and p > 0.25:
				ci_flame(self, end - axis * 10.0, (Vector2.UP + axis * 0.33).normalized(), radius * alpha, alpha)
		"water_sidestep", "redwing_sidestep":
			var drift := smoothstep(0.0, 0.41, p)
			var tip := start.lerp(end, drift)
			if style == "water_sidestep":
				for sign_side in [-1.0, 1.0]:
					var normal := side * float(sign_side)
					var trough := start + normal * radius * 0.46
					var wave := PackedVector2Array([trough, start.lerp(tip, 0.46) + normal * radius,
						tip - axis * radius * 0.13 + normal * radius * 0.34, tip])
					draw_polyline(wave, Color("329cbd", 0.54 * alpha), 7.0, true)
					draw_polyline(wave, Color("cefbfd", 0.88 * alpha), 2.1, true)
			else:
				var flank := side if axis.x > 0.0 else -side
				var root := tip - Vector2(0, 17)
				var shoulder := root - axis * 12.0 + flank * radius * 0.78
				var feather := root - axis * 40.0 + flank * radius * 1.82 - Vector2(0, 5)
				draw_colored_polygon(PackedVector2Array([root, shoulder, feather, root - axis * 29.0 + flank * 8.0]),
					Color("e24c70", alpha * 0.64))
				draw_polyline(PackedVector2Array([root, shoulder, feather]), Color("ffacbc", alpha), 2.9, true)
				draw_line(start - Vector2(0, 12), root, Color("f87096", alpha * 0.46), 3.0, true)
		"water_dodge_trace", "redwing_gap":
			var tint := Color("c5f9ff") if style == "water_dodge_trace" else Color("ffabc7")
			for sign_side in [-1.0, 1.0]:
				var n := side * float(sign_side)
				var start_side := start + n * radius * (0.14 + 0.58 * p)
				var tip := start_side - axis * radius * (0.87 - 0.23 * p)
				draw_polyline(PackedVector2Array([tip, start_side - axis * radius * 0.26 + n * radius * 0.44,
					start_side + axis * radius * 0.73]), Color(tint, alpha * 0.86), 2.5, true)
			draw_line(start - axis * radius, start + axis * radius, Color(tint, 0.49 * alpha), 1.5, true)
		"aurora_reply":
			var glow := sin(PI * p) * alpha
			draw_line(start, start.lerp(end, smoothstep(0.0, 0.7, p)), Color("a8ffeb", glow * 0.82), 3.0, true)
			draw_circle(start, 4.0 + radius * 0.54 * glow, Color("dafafc", glow))
		"redwing_turn":
			var bend := radius * smoothstep(0.04, 0.82, p)
			draw_arc(start + side * 4.0, maxf(1.0, bend), axis.angle() - 0.94, axis.angle() + 1.32, 19,
				Color("ffb9d5", alpha), 2.9, true)
			draw_line(start - side * radius * 0.43 * alpha, start + side * radius * 0.43 * alpha, Color("fff0ee", alpha), 2.1, true)
		"shear_open":
			var opening := smoothstep(0.04, 0.45, p)
			var face := side * radius * 0.47 * opening
			var middle := start.lerp(end, 0.52)
			if opening > 0.025:
				draw_colored_polygon(PackedVector2Array([start, middle + face, end, middle - face]), Color("70469d", 0.61 * alpha))
			draw_polyline(PackedVector2Array([start, middle + face, end]), Color("acfff4", alpha), 2.8, true)
			draw_polyline(PackedVector2Array([start, middle - face, end]), Color("ebbcff", alpha * 0.83), 2.1, true)
			draw_line(start, end, Color("f1faff", alpha * 0.86), 2.0, true)
		"wind_shot_break", "crust_shot_split":
			var wind := style == "wind_shot_break"
			var growth := smoothstep(0.05, 0.88, p)
			var color := Color("d9fdf3") if wind else Color("ffe1a6")
			for sign_side in [-1.0, 1.0]:
				var flare := axis.rotated(float(sign_side) * (0.49 if wind else 1.04))
				var contact := start + flare * radius * 1.38 * growth
				var width := flare.orthogonal() * (3.6 - 2.2 * p)
				draw_colored_polygon(PackedVector2Array([contact + width, contact + flare * radius * 0.43, contact - width]),
					Color(color, alpha))
			draw_arc(start, lerpf(5.0, radius, growth), axis.angle() - 1.37, axis.angle() + 1.37, 16, Color(color, alpha * 0.78), 2.4, true)
		"cinder_release":
			var span := side * radius * sin(PI * p)
			draw_polyline(PackedVector2Array([start - span, start + span * 0.61, end]), Color("f46a2e", alpha * 0.73), 5.6, true)
			draw_line(start, end, Color("fff1ac", alpha), 2.2, true)
		"cinder_split":
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * 0.54)
				var ember := start + ray * (radius * (0.30 + p * (1.19 + float(i % 2) * 0.44)))
				draw_line(ember - ray * 7.0, ember, Color("ffa45f", alpha * 0.87), 2.4, true)
				draw_circle(ember, 2.6 - p, Color("fff1ac", alpha))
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
				draw_polyline(path, Color("936249", 0.87 * alpha), 8.0 - float(i), true)
				draw_polyline(path, Color("f8ca8b", alpha), 2.1, true)
		"crust_impact":
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * 0.51)
				var at := start + ray * radius * (0.33 + p * 1.15) - Vector2.DOWN * sin(PI * p) * 9.0
				_rock_shard(self, at, (11.0 + float(i % 3) * 3.0) * alpha, 4.6, ray.x * 0.43, alpha)
			draw_line(start - side * radius * alpha, start + side * radius * alpha, Color("fff0c6", alpha), 2.1, true)
		"deep_tide_break":
			for i in 6:
				var ray := axis.rotated((float(i) - 2.5) * 0.29)
				var at := start + ray * radius * (0.34 + p) - Vector2.DOWN * sin(PI * p) * float(5 + i % 3 * 7)
				draw_line(at - ray * 6.0, at, Color("d7fafd", alpha * 0.85), 2.4, true)
		"deep_tide_slow":
			for i in 2:
				var angle := PI * float(i) + p * 3.2
				var r := radius * lerpf(1.18, 0.66, p)
				draw_arc(start, r, angle, angle + PI * 0.62, 20, Color("91deee", alpha), 2.7, true)
		"raikou_ground_surge":
			var point := start.lerp(end, smoothstep(0.0, 0.45, p))
			_draw_ground_bolt(start.lerp(point, smoothstep(0.24, 0.94, p)), point, radius * 0.38, 6, p, alpha)
		"raikou_ready_paws":
			_draw_ground_bolt(start - Vector2(8.0, 0.0), end - Vector2(4.0, 0.0), radius * 0.29, 4, p, 0.83 * alpha)
			_draw_ground_bolt(start + Vector2(10.0, 2.0), end + Vector2(10.0, 5.0), radius * 0.28, 4, p + 0.4, 0.76 * alpha)
		"raikou_strike":
			_draw_ground_bolt(start, end, radius * 0.48, 7, p, alpha)
			draw_line(end - side * radius * alpha, end + side * radius * alpha, Color("fff2b1", alpha * 0.89), 2.2, true)
		"raikou_brake":
			var tail := start.lerp(end, smoothstep(0.02, 0.84, p))
			_draw_ground_bolt(tail, end, radius * 0.44, 5, p, alpha)
		"gravity_release":
			var growth := smoothstep(0.02, 0.57, p)
			var ring := lerpf(9.0, radius, growth)
			draw_arc(start, ring, 0.0, TAU, 46, Color("a566d3", alpha * 0.53), 12.0, true)
			draw_arc(start, ring, 0.0, TAU, 46, Color("f2ccff", alpha * 0.94), 3.6, true)
			for i in 6:
				var angle := float(i) * PI / 3.0 + p * 0.56
				draw_arc(start, maxf(2.0, ring - 6.0), angle, angle + 0.51, 9, Color("d497fa", alpha), 3.2, true)
		"phoenix_brand":
			draw_arc(start, radius, 0.0, TAU, 50, Color("ffc372", 0.92 * alpha), 2.0, true)
			for i in 7:
				var ray := Vector2.UP.rotated((float(i) - 3.0) * 0.45)
				var root := start + ray * (radius * 0.19)
				var tip := start + ray * (radius * (0.52 + 0.39 * p))
				_draw_phoenix_feather_path(self, root, tip, radius * 0.11, Color("d66c38"), 0.81 * alpha)
		"phoenix_bloom":
			var spread := smoothstep(0.01, 0.69, p)
			var fire_palette := [Color("ed603b"), Color("f6a947"), Color("ffda8a"), Color("eb81ab"), Color("f4a85e")]
			for i in 9:
				var fan := (float(i) - 4.0) / 4.0
				var from := start + Vector2(radius * fan * 0.20, absf(fan) * radius * 0.17)
				var to := start + Vector2(radius * fan * (0.41 + spread * 0.58),
					-radius * (1.35 - absf(fan) * 0.47) * (0.26 + 0.74 * spread))
				_draw_phoenix_feather_path(self, from, to, radius * 0.15, fire_palette[i % fire_palette.size()], alpha * 0.91)
			draw_arc(start, radius, 0.0, TAU, 48, Color("ffba77", alpha * 0.83), 3.0, true)
		"phoenix_heal":
			for i in 4:
				var side_offset := radius * (float(i) - 1.5) * 0.67
				var foot := start.lerp(end, p) + Vector2(side_offset, -p * 22.0)
				_draw_phoenix_feather_path(self, foot, foot + Vector2(side_offset * 0.21, -14.0 - float(i % 2) * 6.0),
					4.0, Color("ffdb7a"), alpha)
		"electric_wing_split":
			for sign_side in [-1.0, 1.0]:
				var wing := side * float(sign_side) * radius
				var forward := axis * radius
				var reach := smoothstep(0.0, 0.36, p)
				var bolt := PackedVector2Array([start, start + (forward * 0.30 + wing * 0.34) * reach,
					start + (forward * 0.12 + wing * 0.48) * reach, start + (forward * 0.73 + wing) * reach])
				draw_polyline(bolt, Color("7ec7f4", alpha * 0.47), 10.0, true)
				draw_polyline(bolt, Color("d9f6ff", alpha), 3.0, true)
			draw_circle(start, 9.0 * (1.0 - p), Color("fff3ae", alpha))
		"entei_fire_jaw":
			var close := smoothstep(0.0, 0.60, p)
			for sign_side in [-1.0, 1.0]:
				var n := side * float(sign_side)
				var jaw := start + n * radius * lerpf(0.57, 0.17, close)
				var rear := jaw - axis * radius * 0.62
				var tip := jaw + axis * radius * 0.54 - n * 4.0
				draw_polyline(PackedVector2Array([rear, jaw - axis * radius * 0.24, tip]), Color("ff8d4c", alpha * 0.70), 7.3, true)
				for i in 3:
					var root := rear.lerp(tip, 0.28 + float(i) * 0.28)
					var tooth := root - n * radius * (0.29 - i * 0.046) + axis * 5.0
					draw_colored_polygon(PackedVector2Array([root - axis * 5.2, tooth, root + axis * 5.1]), Color("ffe2a9", alpha))
		"entei_payback":
			var edge := start.lerp(end, smoothstep(0.02, 0.38, p))
			for i in 5:
				var direction := axis.rotated((float(i) - 2.0) * 0.35)
				var tip := edge + direction * radius * (0.28 + 0.68 * p)
				var kink := edge.lerp(tip, 0.58) + direction.orthogonal() * (8.0 if i % 2 == 0 else -7.0)
				draw_polyline(PackedVector2Array([start, edge, kink, tip]), Color("ab491d", alpha * 0.83), 6.6, true)
				draw_polyline(PackedVector2Array([edge, kink, tip]), Color("ffd17c", alpha), 2.5, true)
		"wish_star_break":
			for i in 4:
				var ray := axis.rotated((float(i) - 1.5) * 0.93)
				var at := start.lerp(end, p) + ray * radius * (0.42 + p)
				_draw_starburst(at, maxf(2.0, 7.0 * (1.0 - p)), 4, Color("fff3b7", alpha), 0.43)
		"clash_beam_break":
			var tip := start.lerp(end, smoothstep(0.0, 0.38, p))
			var behind := start.lerp(tip, smoothstep(0.19, 0.91, p))
			draw_line(behind, tip, Color(scene_color, alpha * 0.37), radius * 1.38, true)
			draw_line(behind, tip, Color(scene_color, alpha * 0.94), radius * 0.68, true)
			draw_line(behind, tip, Color("fff7df", alpha), radius * 0.27, true)
			if p >= 0.26:
				draw_arc(end, lerpf(7.0, radius * 1.32, p), axis.angle() - 1.5, axis.angle() + 1.5, 20,
					Color(scene_color, alpha), 3.6, true)
		"clash_blade_break":
			var cut := Vector2.RIGHT.rotated(axis.angle() + 0.99)
			var edge := end.lerp(start, p * 0.38)
			draw_colored_polygon(PackedVector2Array([edge - cut * radius, edge - cut * 9.0 - axis * 9.0,
				edge + cut * radius, edge + axis * 9.0]), Color(scene_color, alpha * 0.70))
			draw_line(edge - cut * radius, edge + cut * radius, Color("fff1c1", alpha), 3.1, true)
		"clash_victory":
			for i in 3:
				var offset := Vector2(float(i - 1) * radius, -p * (30.0 + float(i % 2) * 13.0))
				var foot := start + offset
				draw_line(foot, foot + Vector2.UP * (12.0 + float(i % 2) * 8.0), Color("ffe59b", alpha * 0.83), 2.5, true)
			draw_arc(end, radius * (0.72 + p * 0.50), 0.0, PI, 22, Color("ffe59b", alpha * 0.86), 2.1, true)
		"rescue_wings_open", "rescue_wings_fold":
			var closing := style == "rescue_wings_fold"
			var beat := smoothstep(0.0, 0.77, p)
			var spread := lerpf(1.0, 0.22, beat) if closing else lerpf(0.61, 1.08, beat)
			draw_rescue_wings(self, start, radius, spread, alpha * 0.91, false)
			draw_arc(start, radius * lerpf(0.84, 1.0, beat), 0.0, TAU, 46, Color("ffd0d4", alpha * 0.74), 2.1, true)
		"rescue_feather":
			for i in 3:
				var travel := smoothstep(0.02 + float(i) * 0.12, 0.78 + float(i) * 0.07, p)
				var sway := (float(i) - 1.0) * radius * 0.54 * sin(travel * PI)
				var at := start.lerp(end, travel) + Vector2(sway, -sin(travel * PI) * (22.0 + 5.0 * float(i)))
				draw_orbit_item(self, "leaf", at, -1.3 + 0.3 * float(i), 9.0, Color("fff3cb", alpha))
		"compression_fold":
			var squeeze := smoothstep(0.0, 0.87, p)
			for i in 8:
				var ray := Vector2.from_angle(TAU * float(i) / 8.0)
				var tip := start + ray * radius * lerpf(0.90, 0.09, squeeze)
				var shoulder := tip + ray * radius * 0.25
				var edge := ray.orthogonal() * lerpf(8.0, 1.6, squeeze)
				draw_polyline(PackedVector2Array([shoulder + edge, tip, shoulder - edge]), Color("dcbcff", alpha), 2.6, true)
			if p > 0.45:
				draw_circle(start, 10.0 * (1.0 - p), Color("fff1ff", alpha), true)
		"crosswind_turn", "beam_glass_break":
			var cold := style == "beam_glass_break"
			var scatter := smoothstep(0.0, 0.90, p)
			for i in 5:
				var ray := axis.rotated((float(i) - 2.0) * (0.59 if cold else 0.22))
				var at := start + ray * radius * scatter
				var edge := ray.orthogonal()
				var tip := at + ray * (8.0 if cold else 13.0)
				draw_colored_polygon(PackedVector2Array([at + edge * 3.0, tip, at - edge * 2.1]),
					Color("bedcff" if cold else "ffe6aa", alpha))
		"dive_impact":
			var expand := smoothstep(0.0, 0.77, p)
			for flank in [-1.0, 1.0]:
				var wing := side * float(flank)
				var edge := start + wing * radius * expand * 0.94
				draw_polyline(PackedVector2Array([start - axis * radius * expand * 0.41, edge, edge - axis * radius * 0.48]),
					Color("edb7ff", alpha), 4.0, true)
			if p > 0.05:
				draw_arc(start, radius * expand, 0.0, TAU, 36, Color("fad1fc", alpha * 0.8), 2.5, true)
		"thunderbank_contact":
			var rim := lerpf(3.0, radius, smoothstep(0.0, 0.7, p))
			draw_line(start - side * rim, start + side * rim, Color("fff3aa", 0.86 * alpha), 2.8, true)
			draw_line(start, start + axis * rim * 1.25, Color("d4f4ff", alpha * 0.81), 3.1, true)
			for i in 3:
				var ray := axis.rotated(float(i - 1) * 0.75)
				var mid := start + ray * rim * 0.53 - ray.orthogonal() * 3.2
				draw_polyline(PackedVector2Array([start, mid, start + ray * rim]), Color("c0ebff", alpha), 1.7, true)
		"time_seed_bloom":
			_draw_time_roots(self, start, radius, 0.85 + 0.15 * smoothstep(0.0, 0.8, p), Vector2.UP, alpha)
			draw_arc(start, radius, 0.0, TAU, 36, Color("dbffa8", alpha * 0.86), 2.6, true)
		"shell_release":
			for i in 4:
				var outward := Vector2.from_angle(-PI * 0.25 + float(i) * PI * 0.5)
				var shard := start + outward * radius * lerpf(0.98, 1.65, p)
				var rim := outward.orthogonal() * radius * (0.21 - 0.12 * p)
				draw_polyline(PackedVector2Array([shard - rim, shard + outward * radius * 0.14, shard + rim]),
					Color("b5e3ff", alpha * 0.84), 2.7, true)
		"ground_whiteout_hit":
			for i in 5:
				var y := radius * (float(i) - 2.0) * 0.31
				var limit := sqrt(radius * radius - y * y) * 0.94
				var front := start + Vector2(lerpf(-limit, limit, smoothstep(0.0, 0.88, p)), y)
				var tail := start + Vector2(maxf(-limit, front.x - start.x - radius * 0.42), y + 2.0)
				draw_line(tail, front, Color(scene_color, alpha * 0.45), 9.0, true)
				draw_line(tail.lerp(front, 0.45), front, Color(scene_color, alpha * 0.92), 2.0, true)
		"whiteout_icefall":
			for i in 4:
				var aim := Vector2.from_angle(float(i) * PI * 0.5 + 0.4)
				var front := start + aim * radius * lerpf(0.14, 1.0, p) - Vector2(0, sin(PI * p) * 7.0)
				var end_tip := front + aim * radius * 0.43 - Vector2(0, 5.0)
				draw_colored_polygon(PackedVector2Array([front + aim.orthogonal() * 2.5, end_tip, front - aim.orthogonal() * 2.5]),
					Color("c1e9ff", alpha))
		"latios_slice":
			var front := start.lerp(end, smoothstep(0.0, 0.24, p))
			var length := start.distance_to(front)
			var root := start + axis * length * smoothstep(0.21, 0.93, p)
			var edge := side * radius * 0.47 * alpha
			if root.distance_squared_to(front) > 1.0:
				draw_colored_polygon(PackedVector2Array([root - edge, front, root + edge]), Color("4eaeec", alpha * 0.66))
				draw_line(root, front, Color("edfcff", alpha), 2.4, true)
		"latios_cut":
			for sign_side in [-1.0, 1.0]:
				var heading := axis.rotated(sign_side * 0.72)
				var shard := start + heading * (p * 39.0)
				draw_line(shard, shard + heading * (19.0 - p * 8.0), Color("c9f5ff", alpha), 3.2, true)
			draw_arc(start, 4.0 + radius * p, 0.0, TAU, 18, Color("76c4f8", 0.70 * alpha), 2.0, true)
		"rain_band":
			var length := start.distance_to(end)
			var span := side * radius * 0.5
			draw_colored_polygon(PackedVector2Array([start - span, end - span, end + span, start + span]),
				Color("1d5c7b", alpha * 0.34))
			for bank in [-1.0, 1.0]:
				var edge := span * float(bank)
				draw_line(start + edge, end + edge, Color("8adff5", alpha * 0.63), 2.5, true)
			for i in 28:
				var run := (floorf(float(i) * 0.5) + 0.5) / 14.0
				var lateral := sin(float(i) * 2.4) * radius * 0.41
				var feet := start + axis * length * run + side * lateral
				var phase := fposmod(p * 1.7 + float(i % 5) / 5.0, 1.0)
				var top := feet - Vector2(15.0, 105.0) * (1.0 - phase)
				draw_line(top, top + Vector2(5, 31) * minf(1.0, (1.0 - phase) * 6.0),
					Color("c2edff", alpha * (0.92 if i % 2 == 0 else 0.60)), 2.7 if i % 2 == 0 else 1.4, true)
				if i % 3 == 0:
					draw_arc(feet, 4.0 + phase * 9.0, PI * 0.12, PI * 0.88, 10, Color("90ebff", alpha * (1.0 - phase)), 1.9, true)
		"wishfall_shard":
			var expand := smoothstep(0.0, 0.8, p)
			var tip := start + Vector2(0, -7.0) * (1.0 - expand)
			_draw_starburst_static(self, tip, radius * (0.44 + 0.33 * expand), 5, Color("fff3b8", alpha), 0.32)
			draw_arc(start, radius * (0.28 + expand * 0.7), 0.0, TAU, 22, Color("eac188", alpha * 0.63), 1.6, true)
		"wishfall_burst":
			var expand := smoothstep(0.0, 0.76, p)
			draw_circle(start, radius * (0.42 + expand * 0.52), Color("524059", 0.32 * alpha), true)
			draw_arc(start, radius * lerpf(0.50, 1.0, expand), 0.0, TAU, 32, Color("ffe9a6", alpha), 2.3, true)
			if radius > 30.0:
				_draw_starburst_static(self, start - Vector2(0, 18.0 * p), radius * (0.63 - 0.17 * p), 5, Color("fff0a3", alpha), 0.46)
			for i in 6:
				var direction := Vector2.from_angle(float(i) * TAU / 6.0 + 0.16)
				var chip := start + direction * radius * (0.26 + 0.61 * expand) - Vector2(0, 12.0 * sin(p * PI))
				_draw_starburst_static(self, chip, 6.0 - p * 2.0, 4, Color("ffebbc", alpha), 0.36)
		"wish_heal":
			for i in 4:
				var angle := float(i) * TAU / 4.0 + p * 4.0
				var point := start.lerp(end, p) + Vector2(cos(angle) * radius * 0.75, sin(angle) * radius * 0.25)
				_draw_starburst_static(self, point, 6.5, 4, Color("d9ffa9", alpha), 0.40)
		"jab_trail", "pierce_trail", "steel_gust":
			var takeoff := smoothstep(0.0, 0.46, p)
			var fade := 1.0 - smoothstep(0.42, 1.0, p)
			var tip := start.lerp(end, takeoff)
			var tail := start.lerp(tip, smoothstep(0.21, 0.95, p))
			if style == "jab_trail":
				draw_line(tail, tip, Color(scene_color, alpha * fade * 0.68), radius * 0.43, true)
				_draw_action_fist(tip, axis, radius * 0.61, scene_color.lightened(0.44), alpha)
			elif style == "steel_gust":
				for i in 3:
					var offset := side * (float(i) - 1.0) * radius * 0.40
					var point := tip + offset
					draw_polyline(PackedVector2Array([tail + offset * 0.71, point - axis * radius * 0.45, point]),
						Color("d0efff", alpha * fade), 2.9, true)
			else:
				var base := tip - axis * clampf(tail.distance_to(tip), 4.0, radius)
				var breadth := side * radius * 0.21
				draw_colored_polygon(PackedVector2Array([base + breadth, tip + axis * 6.0, base - breadth]),
					Color(scene_color.lightened(0.52), alpha * fade))
				draw_line(tail, tip, Color("fff6ce", alpha), 2.7, true)
		"icicle_fall":
			for i in 3:
				var lateral := (float(i) - 1.0) * radius * 0.44
				var fall := smoothstep(0.0, 0.37, clampf(p - float(i % 2) * 0.04, 0.0, 1.0))
				var foot := start + side * lateral + axis * (radius * 0.10 * (-1.0 if i == 1 else 1.0))
				var tip := foot - Vector2(0.0, radius * 1.8 * (1.0 - fall))
				var ridge := tip - Vector2(0.0, radius * 0.49)
				draw_colored_polygon(PackedVector2Array([tip, ridge - Vector2(radius * 0.13, 0.0), ridge + Vector2(0, -radius * 0.27),
					ridge + Vector2(radius * 0.15, 0.0)]), Color("98e9ff", alpha))
				draw_line(tip, ridge, Color("f5ffff", alpha), 2.6, true)
			if p > 0.32:
				draw_arc(start, radius * smoothstep(0.32, 0.8, p), 0.0, TAU, 34, Color("c9f3ff", alpha), 3.0, true)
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
				draw_line(edge, at - heading * radius * (0.39 if shadow else 0.23), Color(in_color, alpha * fade), 3.1, true)
				if not shadow:
					draw_line(edge, at + heading * radius * 0.12, Color(scene_color, alpha * fade), 4.1, true)
			if p >= 0.26:
				draw_arc(start, radius * smoothstep(0.23, 0.78, p), 0.0, TAU, 40, Color(in_color, alpha), 4.5 if shadow else 2.6, true)
		"hammer_fist", "tandem_fists", "boxing_line", "rage_rebound":
			var extent := (0.74 if style == "hammer_fist" else 0.51) * radius
			var angle := Vector2.DOWN if style == "hammer_fist" else axis
			var progress := smoothstep(0.0, 0.42, p)
			var at := start - angle * extent * 1.9 * (1.0 - progress) - Vector2(0.0, 13.0)
			var light := Color("ffb2fb") if style == "rage_rebound" else Color("fff0c2")
			draw_line(at - angle * extent * (1.0 - progress), at, Color(light, alpha * 0.55), extent * 0.74, true)
			_draw_action_fist(at, angle, extent, light, alpha)
			if p >= 0.29:
				draw_arc(start, radius * smoothstep(0.29, 0.87, p), 0.0, TAU, 36, Color(scene_color.lightened(0.48), alpha), 2.8, true)
		"water_whirlpool":
			var pull := smoothstep(0.14, 0.94, p)
			draw_whirlpool(self, start, radius * lerpf(1.0, 0.88, pull), p * 1.8, alpha)
			for i in _scaled(7):
				var ray := Vector2.from_angle(float(i) * 2.399 + pull * 1.12)
				var crest := start + ray * radius * lerpf(0.92, 0.22, pull)
				draw_line(crest + ray * 18.0, crest, Color("c2f6ff", alpha * 0.77), 2.7, true)
		"tail_crash":
			var half := start.distance_to(end) / maxf(1.0, radius)
			var tide := smoothstep(0.0, 0.57, p)
			_draw_tail_arc(self, start, axis, radius * lerpf(0.87, 1.04, tide), half, 1.0, alpha * 0.93, true)
			for i in 12:
				var along := float(i) / 11.0
				var outward := axis.rotated(lerpf(-half, half, along))
				var water := start + outward * radius * lerpf(0.78, 1.09, tide)
				water.y -= sin(PI * clampf(p * 1.3, 0.0, 1.0)) * (12.0 + float(i % 4) * 5.0)
				draw_line(water - outward * (5.0 + i % 3 * 2.0), water, Color("c8fbff", alpha), 3.5, true)
		"stone_teeth":
			for i in 5:
				var lane := float(i) - 2.0
				var foot := start + axis * radius * lane * 0.20 + side * (float(i % 2) - 0.5) * radius * 0.75
				var rise := smoothstep(float(i) * 0.026, 0.22 + float(i) * 0.026, p)
				_rock_shard(self, foot, radius * (1.32 + float(i % 3) * 0.24) * rise, radius * 0.31, lane * 0.14, alpha)
		"earth_heave":
			draw_circle(start, radius * lerpf(0.68, 1.0, p), Color("b77c52", alpha * 0.22))
			for i in 9:
				var dir := Vector2.from_angle(TAU * float(i) / 9.0)
				var base := start + dir * radius * (0.62 + 0.32 * p)
				var chip := base + Vector2(0, -sin(PI * p) * (18.0 + 10.0 * float(i % 3)))
				_rock_shard(self, chip, 11.0 + i % 4 * 3.0, 9.0, dir.x * 0.65, alpha)
			_ground_faults(self, start, radius, 0.0, alpha)
		"sludge_crest", "heat_front":
			for i in 7:
				var spray := axis.rotated(-1.0 + float(i) / 3.0)
				var foot := start + spray * (7.0 + p * 44.0)
				var height := sin(PI * p) * (10.0 + float(i % 3) * 10.0)
				if style == "sludge_crest":
					draw_circle(foot - Vector2(0, height), lerpf(6.0, 2.0, p), Color("c27afa", alpha), true)
				else:
					ci_flame(self, foot, (Vector2.UP + spray * 0.55).normalized(), height, alpha)
		"sacred_feather":
			draw_arc(start, radius * lerpf(0.15, 1.0, smoothstep(0.0, 0.64, p)), 0, TAU, 42, Color("ffdd87", alpha * 0.76), 3.0, true)
			for i in 9:
				var ray := Vector2.from_angle(TAU * float(i) / 9.0)
				var foot := start + ray * radius * (0.22 + 0.62 * p)
				var flame := sin(PI * clampf(p * 0.91 + 0.12, 0.0, 1.0)) * (23.0 + float(i % 3) * 12.0)
				ci_flame(self, foot, (Vector2.UP + ray * 0.27).normalized(), flame, alpha)
		"psychic_lift":
			var spread := smoothstep(0.0, 0.5, p)
			var ground := radius * lerpf(0.27, 1.0, spread)
			draw_arc(start, ground, 0, TAU, 44, Color("e296ff", alpha * 0.83), lerpf(7.0, 1.5, p), true)
			for i in 9:
				var ray := Vector2.from_angle(TAU * float(i) / 9.0)
				var foot := start + ray * ground * (0.65 + 0.2 * float(i % 2))
				draw_line(foot, foot - Vector2(0, (1.0 - p) * 36.0), Color("ffe6ff", alpha), 2.8, true)
		"voice_pressure":
			var ring := radius * lerpf(0.78, 1.04, smoothstep(0.0, 0.70, p))
			draw_arc(start, ring, 0, TAU, 42, Color("f9d193", alpha * 0.82), 3.5, true)
			draw_arc(start - Vector2(0, 17), ring * 0.92, axis.angle() - 1.0, axis.angle() + 1.0, 24, Color("fff0c7", alpha), 5.0, true)
			draw_arc(start - Vector2(0, 24), ring * 0.73, axis.angle() - 0.82, axis.angle() + 0.82, 20, Color("f1bf68", alpha * 0.72), 2.5, true)
		"sunlight":
			var radius_now := radius * smoothstep(0.0, 0.78, p)
			draw_arc(start, radius_now, 0, TAU, 48, Color("d8f38a", alpha * 0.78), 3.0, true)
			for i in 7:
				var ray := Vector2.from_angle(TAU * float(i) / 7.0)
				var cross := start + ray * radius * (0.35 + 0.53 * p) - Vector2(0, 11 + p * 22.0)
				var size := 3.0 + (1.0 - p) * 3.0
				draw_line(cross - Vector2.RIGHT * size, cross + Vector2.RIGHT * size, Color("c9ffb0", alpha), 2.6, true)
				draw_line(cross - Vector2.DOWN * size, cross + Vector2.DOWN * size, Color("c9ffb0", alpha), 2.6, true)
		"coin_scatter":
			for i in 5:
				var dir := axis.rotated(-1.52 + 0.76 * float(i))
				var ground := start + dir * (14.0 + i % 3 * 9.0) * smoothstep(0.0, 0.76, p)
				var arc := sin(TAU * (0.33 + float(i % 3) * 0.14) * p)
				var lift := absf(arc) * (1.0 - p) * (28.0 + float(i % 3) * 13.0)
				draw_coin(self, ground - Vector2(0, lift + 2.0), 6.7, p * 24.0 + float(i), alpha)
		"bullet_claw":
			var fore := start + axis * lerpf(-20.0, 12.0, smoothstep(0.0, 0.38, p))
			for sign_side in [-1.0, 1.0]:
				var tine: Vector2 = side * float(sign_side)
				var jaw := PackedVector2Array([fore - axis * 22.0 + tine * 9.0, fore - axis * 9.0 + tine * 17.0,
					fore + axis * 13.0 + tine * (5.0 + 10.0 * p), fore + axis * 3.0 + tine * 3.0])
				draw_colored_polygon(jaw, Color("c72c3f", alpha))
				draw_polyline(jaw, Color("ffe7cd", alpha), 3.0, true)
			draw_line(fore - axis * 4.0, fore + axis * 25.0, Color("fffdf1", alpha), 4.3, true)

		"eruption_column":
			var jet := smoothstep(0.0, 0.25, p)
			var spread := smoothstep(0.08, 0.83, p)
			draw_set_transform(start, 0.0, Vector2(1, 0.66))
			draw_circle(Vector2.ZERO, radius * (0.35 + 0.62 * spread), Color("db4b25", alpha * 0.4))
			draw_arc(Vector2.ZERO, radius * (0.24 + 0.76 * spread), 0.0, TAU, 24, Color("ffd47f", alpha * 0.85), 3.0, true)
			draw_set_transform_matrix(Transform2D.IDENTITY)
			for i in 5:
				var lateral := (float(i) - 2.0) * radius * 0.24
				var foot := start + Vector2(lateral, absf(lateral) * 0.15)
				var up := Vector2(lateral / radius * 0.48, -1).normalized()
				var height := start.distance_to(end) * (1.0 - absf(lateral) / radius * 0.70) * jet
				ci_flame(self, foot, up, height * (0.5 + 0.5 * alpha), alpha * 0.87)
			for i in _scaled(12):
				var speed := 0.36 + 0.13 * float(i % 5)
				var at := start + Vector2(sin(float(i) * 2.4) * radius * spread, -radius * 3.2 * spread * speed)
				draw_circle(at, 1.5 + float(i % 3), Color("ffdfa3", alpha * 0.88), true)
		"flare_windup":
			var charge := smoothstep(0.0, 0.78, p)
			for k in 4:
				var foot := start - axis * (11.0 + float(k) * 8.0) + side * sin(float(k) * 2.0) * 15.0
				var flicker := 0.80 + 0.20 * sin(p * 25.0 + float(k) * 3.0)
				ci_flame(self, foot, (Vector2.UP - axis * 0.27).normalized(), radius * charge * flicker, alpha * 0.84)
		"flare_contact":
			for i in 7:
				var ray := axis.rotated((float(i) - 3.0) * 0.30)
				var at := start + ray * radius * (0.30 + p * 1.45)
				at.y -= sin(PI * p) * (17.0 + float(i % 3) * 7.0)
				draw_line(at - ray * 13.0, at, Color("ff9e41", alpha), 4.0, true)
				draw_circle(at, 2.6, Color("fff2af", alpha), true)
		"electric_cannon":
			var charge := smoothstep(0.0, 0.84, p)
			var hub := start + axis * 15.0
			draw_circle(hub, radius * (0.16 + 0.35 * charge), Color("ed9a28", 0.31 + 0.28 * charge), true)
			draw_circle(hub, radius * (0.05 + 0.19 * charge), Color("fff5b7", 0.94), true)
			for i in 5:
				var angle := TAU * float(i) / 5.0 + p * 7.5
				var direction := Vector2.from_angle(angle)
				var point := hub + direction * radius * lerpf(0.99, 0.27, charge)
				draw_polyline(PackedVector2Array([point, point.lerp(hub, 0.48) + direction.orthogonal() * 5.0, hub]),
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
				draw_polyline(points, Color("ffc133", alpha * 0.64), 10.0 - float(branch) * 2.5, true)
				draw_polyline(points, Color("fff3ba", alpha * (1.0 if branch == 0 else 0.66)), 3.8, true)
			if travel >= 0.99:
				draw_circle(start, radius * 0.35, Color("ffc54c", alpha * 0.31), true)
				draw_arc(start, radius * lerpf(0.15, 0.97, p), 0.0, TAU, 32, Color("ffe78c", alpha * 0.75), 3.0, true)
		"venom_splash":
			var spread := smoothstep(0.02, 0.78, p)
			draw_circle(start, radius * (0.21 + 0.66 * spread), Color("5c246a", alpha * 0.31), true)
			for i in _scaled(13):
				var direction := Vector2.from_angle(float(i) * 2.399)
				var position := start + direction * radius * spread * (0.46 + float(i % 5) * 0.11)
				position.y -= sin(PI * spread) * (13.0 + float(i % 4) * 9.0)
				draw_line(position - direction * 11.0, position, Color("a141b8", alpha * 0.76), 5.0, true)
				draw_circle(position, 2.8 + float(i % 3), Color("e68af8", alpha), true)
		"roar":
			var travel := smoothstep(0.0, 0.85, p)
			var front := start.lerp(end, travel)
			var wavefront := PackedVector2Array()
			var width := radius * lerpf(0.12, 0.48, travel)
			for i in 17:
				var across := float(i) / 8.0 - 1.0
				var teeth := sin(float(i) * 2.9) * 3.0 * (1.0 - absf(across))
				wavefront.append(front + side * across * width - axis * (16.0 * across * across + teeth))
			draw_polyline(wavefront, Color("401f4f", alpha * 0.86), 15.0, true)
			draw_polyline(wavefront, Color("cf91e2", alpha * 0.91), 3.25, true)
			for i in _scaled(7):
				var tail := wavefront[mini(i * 2 + 2, 16)]
				draw_line(tail - axis * (11.0 + float(i % 3) * 5.0), tail, Color("856196", alpha * 0.64), 2.8, true)
		"body_impact":
			var travel := smoothstep(0.0, 1.0, p)
			draw_set_transform(start, 0.0, Vector2(1.0, 0.52))
			draw_arc(Vector2.ZERO, radius * (0.18 + travel), 0.0, TAU, 34, Color("fff1c1", alpha * 0.81), 7.0, true)
			draw_set_transform_matrix(Transform2D.IDENTITY)
			for i in _scaled(10):
				var direction := Vector2.from_angle(float(i) * 2.399)
				var dust := start + direction * radius * travel - Vector2(0, sin(p * PI) * (10.0 + float(i % 4) * 8.0))
				draw_circle(dust, 3.0 + float(i % 5), Color("c7986f", alpha * 0.75), true)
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
				draw_colored_polygon(PackedVector2Array([heel, middle - side * 11.0, tip, middle + side * 6.0]), Color("8660ea", alpha))
				draw_polyline(PackedVector2Array([heel, middle, tip]), Color("fff0ff", alpha), 3.7, true)
		"dazzle_fringe":
			var reveal := smoothstep(0.0, 0.44, p)
			for i in _scaled(9):
				var direction := axis.rotated(deg_to_rad(96.0) * (float(i) / 8.0 - 0.5))
				var at := start + direction * radius * reveal * (0.68 + float(i % 3) * 0.14)
				draw_line(start + direction * radius * reveal * 0.31, at, Color("ef9cd2", alpha * 0.65), 4.8, true)
				_draw_starburst_static(self, at, 8.0 + float(i % 3) * 2.5, 4, Color("fff4e7", alpha), 0.30)
		"waterfall_rush", "water_jet_rush":
			var travel := smoothstep(0.0, 0.68, p)
			var at := start.lerp(end, travel)
			if style == "waterfall_rush":
				draw_water_wall(self, at, axis, 45.0, p, alpha * 0.92, 0.55 + 0.62 * sin(PI * travel))
				draw_pressure_stream(self, at + Vector2(0, 21), at - Vector2(0, 47) + axis * 14.0, 42.0, p, alpha * 0.76)
			else:
				draw_pressure_stream(self, at - axis * 63.0, at + axis * 27.0, 45.0, p, alpha)
			for i in _scaled(9):
				var drop := at - axis * float(i) * travel * 6.0 + side * sin(float(i) * 2.4) * (12.0 + travel * 28.0)
				drop.y -= sin(PI * travel) * float(i % 4) * 7.0
				draw_circle(drop, 2.5 + float(i % 3), Color("d5fdff", alpha * 0.79), true)
		"dragon_breath":
			var beam_end := start.lerp(end, smoothstep(0.0, 0.22, p))
			var tint: Color = e["color"].lerp(Color("9073ed"), 0.65)
			var head_scale := clampf(radius * 0.62, 12.0, 23.0)
			draw_line(start, beam_end, Color(tint, alpha * 0.46), radius * 0.84, true)
			draw_line(start, beam_end, Color(tint.lightened(0.72), alpha), radius * 0.28, true)
			draw_line(start, beam_end, Color("f9edff", alpha * 0.95), radius * 0.09, true)
			_draw_dragon_head(start, axis, head_scale, tint, alpha)
		"wake_gather":
			var rise := smoothstep(0.0, 0.72, p)
			var at := start.lerp(end, rise * 0.35)
			draw_water_wall(self, at, axis, radius * lerpf(0.44, 1.0, rise), p, rise * minf(1.0, alpha * 2.2), rise * 0.52)
		"wake_break":
			var fall := smoothstep(0.0, 0.76, p)
			var at := start + axis * lerpf(0.0, 13.0, fall)
			draw_water_wall(self, at, axis, radius * lerpf(0.90, 1.42, fall), p, alpha * (1.0 - 0.43 * fall), 1.0 - 0.85 * fall)
			for i in _scaled(11):
				var across := sin(float(i) * 2.4) * radius * (0.28 + 0.84 * fall)
				var lift := sin(PI * smoothstep(0.0, 1.0, p)) * (9.0 + float(i % 4) * 10.0)
				var point := at + side * across + axis * (18.0 + 21.0 * sin(float(i))) * fall - Vector2(0, lift)
				draw_circle(point, 2.0 + float(i % 3), Color("e1fbff", alpha * 0.84), true)
			if fall > 0.12:
				draw_set_transform(at, 0.0, Vector2(1.0, 0.50))
				draw_arc(Vector2.ZERO, radius * (0.58 + 0.9 * fall), 0.0, TAU, 30, Color("c5f3f2", alpha * 0.65), 3.0, true)
				draw_set_transform_matrix(Transform2D.IDENTITY)
		"flame_dash":
			for i in 8:
				var beat := float(i) / 7.0
				var q := start + axis * (beat * 66.0 - 15.0) + side * sin(float(i) * 2.1) * 11.0
				var height := (13.0 + 22.0 * (1.0 - beat)) * sin(PI * clampf(p + 0.19, 0.0, 1.0))
				ci_flame(self, q, Vector2(0.22 + axis.x * 0.35, -1.0).normalized(), height, alpha)
		"wing_dash":
			for sign_x in [-1.0, 1.0]:
				var wing: Vector2 = side * float(sign_x)
				var root := start - axis * p * 27.0
				var edge := root + wing * (40.0 + 18.0 * p) - axis * 35.0 - Vector2(0, 12)
				draw_colored_polygon(PackedVector2Array([root, root + wing * 25.0 - Vector2(0, 24), edge,
					root + wing * 31.0 - axis * 31.0, root + wing * 20.0 - axis * 42.0]), Color("9ef5f0", alpha * 0.74))
				draw_line(root, edge, Color("f1ffff", alpha), 3.6, true)
		"water_dash":
			var crest := start.lerp(end, smoothstep(0.0, 0.72, p))
			draw_water_wall(self, crest, axis, radius * 0.64, p * 0.75, alpha)
		"stone_barricade":
			var lift := lerpf(0.70, 1.0, smoothstep(0.0, 0.22, p))
			for i in range(-2, 3):
				var across := float(i) * radius * 0.25
				var base := start + axis * radius * (0.74 - 0.053 * absf(float(i))) + side * across
				_rock_shard(self, base, (25.0 + 4.0 * float(i % 2)) * lift, 11.0, float(i) * 0.12, alpha)
		"ridge_contact":
			_rock_shard(self, start, 26.0 * (1.0 - 0.53 * p), 13.0, axis.x * 0.23, alpha)
			for i in 5:
				var ray := Vector2.from_angle(float(i) * TAU / 5.0)
				var chunk := start + ray * (7.0 + 24.0 * p) - Vector2(0.0, 3.0 + sin(p * PI) * (14.0 + 5.0 * float(i % 2)))
				draw_circle(chunk, 3.4 - p, Color("efc79d", alpha), true)
			draw_arc(start - Vector2(0.0, 17.0), radius * (0.65 + p), axis.angle() - 0.9,
				axis.angle() + 0.9, 16, Color("fff1c9", alpha), 3.0, true)
		"belly_rebound":
			for i in 2:
				var phase := clampf(p * 1.24 - float(i) * 0.14, 0.0, 1.0)
				var expand := smoothstep(0.0, 0.83, phase)
				var ripple := start.lerp(end, expand * 0.76)
				var reach := lerpf(radius * 0.55, radius * (1.66 - float(i) * 0.35), expand)
				draw_arc(ripple, reach, axis.angle() - 0.96, axis.angle() + 0.96, 20,
					Color("fff0c2" if i == 0 else "e1a965", alpha * (1.0 - phase)), 4.0 - float(i), true)
		"paws_stomp":
			draw_stomp_paw(self, start - Vector2(0.0, 4.0), axis, 19.0, alpha * (1.0 - smoothstep(0.08, 0.51, p)))
			var travel := smoothstep(0.0, 0.81, p)
			_draw_radial_fissures(self, start, radius * travel, axis.angle(), alpha * 0.81)
			draw_arc(start, maxf(1.0, radius * travel), 0.0, TAU, 38, Color("e9c696", 0.74 * alpha), 2.9, true)
		"downward_hammer":
			var strength := 1.0 - smoothstep(0.19, 0.51, p)
			for i in 3:
				var lane := side * (float(i) - 1.0) * 9.0
				draw_line(start + lane - Vector2(0.0, 43.0), start + lane - Vector2(0.0, 10.0),
					Color("ffedce", alpha * strength), 3.0 - float(i % 2), true)
			draw_hammer_fist(self, start - Vector2(0.0, 10.0), axis, radius * 0.60, alpha * strength)
			_draw_radial_fissures(self, start, radius * smoothstep(0.0, 0.72, p), axis.angle() + 0.4, alpha)
		"rock_lob_land":
			var spread := smoothstep(0.0, 0.7, p)
			var front := maxf(0.1, lerpf(radius * 0.25, radius, spread))
			draw_arc(start, front, 0.0, TAU, 32, Color("ffe0a7", 0.77 * alpha), 2.8, true)
			for i in 7:
				var ray := Vector2.from_angle(float(i) * TAU / 7.0)
				var point := start + ray * radius * (0.12 + 0.72 * spread) - Vector2(0.0, sin(PI * p) * 16.0)
				_draw_lob_rock(self, point, 5.5 + float(i % 3), alpha)
		"mean_look_flash":
			var line := 1.0 - smoothstep(0.07, 0.52, p)
			draw_mean_look_mark(self, end, radius * lerpf(0.60, 1.0, smoothstep(0.0, 0.49, p)), alpha)
			draw_line(start, end - Vector2(0.0, 6.0), Color("332548", alpha * line * 0.74), 2.0, true)
			_draw_eye(self, start, 13.0 + 7.0 * line, alpha * line)
		"life_dew":
			for i in 5:
				var elapsed := clampf(p * 1.64 - float(i) * 0.10, 0.0, 1.0)
				var f := smoothstep(0.0, 0.68, elapsed)
				var landing := start + Vector2.from_angle(float(i) * 2.4) * radius * (0.46 + 0.08 * float(i % 2))
				var drop := landing - Vector2(0.0, 46.0 * (1.0 - f))
				if elapsed < 0.70:
					var hint := smoothstep(0.0, 0.12, elapsed)
					draw_colored_polygon(PackedVector2Array([drop - Vector2(0, 9), drop + Vector2(-4, 2),
						drop + Vector2(0, 6), drop + Vector2(4, 2)]), Color("a7f8fb", alpha * hint))
					draw_circle(drop + Vector2(-1, 1), 1.7, Color("efffff", alpha * hint), true)
				else:
					draw_arc(landing, lerpf(2.0, 11.0, (elapsed - 0.70) / 0.30), 0.0, TAU, 18,
						Color("abfbec", alpha * (1.0 - elapsed) / 0.30), 1.9, true)
		"phantom_ray", "aurora_ray":
			var show := 1.0 - smoothstep(0.34, 1.0, p)
			var tint := Color("eb9cfa") if style == "phantom_ray" else Color("a0ffdf")
			draw_line(start, end, Color(tint, 0.21 * show), radius * 0.68, true)
			draw_line(start, end, Color("e8ffff", show), 2.4, true)
			for layer in 2:
				var stream := PackedVector2Array()
				for i in 25:
					var f := float(i) / 24.0
					var drift := sin(f * TAU * (4.40 if style == "phantom_ray" else 1.9) - p * TAU * 2.3 + float(layer) * PI)
					stream.append(start.lerp(end, f) + side * drift * radius * (0.18 + 0.18 * sin(f * PI)))
				draw_polyline(stream, Color(tint if layer == 0 else Color("b4c3ff"), show * 0.72),
					2.3 if style == "phantom_ray" else 5.0, true)
		"plate_sweep":
			var across := side * radius * 0.5
			var impact := 1.0 - smoothstep(0.04, 0.58, p)
			var front := PackedVector2Array([start - across, end - across, end + across, start + across])
			draw_colored_polygon(front, Color("829bb4", alpha * (0.14 + impact * 0.42)))
			draw_line(end - across, end + across, Color("edf7ff", alpha * (0.55 + impact * 0.45)), 4.8, true)
			var slide := lerpf(-0.96, 0.96, smoothstep(0.0, 0.64, p))
			var rim := across * slide
			var wake := across * maxf(slide - 0.43, -1.0)
			draw_colored_polygon(PackedVector2Array([start + wake, end + wake, end + rim, start + rim]), Color("b5cbdb", alpha * 0.66))
			draw_line(start + rim, end + rim, Color("f3fbff", alpha), 4.2, true)
			for i in 4:
				var tip := start.lerp(end, (float(i) + 0.65) / 4.6) + rim
				draw_line(tip, tip.lerp(tip + wake - rim, 1.2 + float(i % 2) * 0.26),
					Color("f9e4c1", alpha * 0.70), 2.5, true)
		"mawile_sweep":
			var swing := smoothstep(0.0, 0.82, p)
			var offset := end - start
			var falloff := 1.0 - smoothstep(0.49, 1.0, p)
			var jaw_center := start + offset.rotated(swing * 0.92)
			for i in 2:
				var width := offset.length() + 12.0 + float(i) * 11.0
				draw_arc(start, width, axis.angle() - 0.76, axis.angle() + 0.33 + swing * 0.61,
					24, Color("daab93" if i == 0 else "f6e7bf", alpha * falloff * (0.74 if i == 0 else 0.92)), 3.5 if i == 0 else 2.1, true)
			draw_mawile_jaw(self, jaw_center, axis, radius, 1.0, alpha, swing * 0.61)
		"cloud_echo":
			var spread := smoothstep(0.0, 0.84, p)
			for i in 3:
				var height := float(i) * radius * 0.36
				var ring := radius * lerpf(0.24 + float(i) * 0.10, 0.86 + float(i) * 0.13, spread)
				var center := start + Vector2(0.0, -height - spread * 10.0)
				var sweep := float(i) * 1.97 + spread
				draw_arc(center, ring, sweep, sweep + PI * 0.84, 18, Color("b1e3de", alpha * 0.60), 5.0, true)
				draw_arc(center, ring, sweep + 0.15, sweep + PI * 0.79, 18, Color("f0fff3", alpha * 0.92), 2.0, true)
		"fire_glyph":
			draw_arc(start, radius, 0.0, TAU, 44, Color("ffc47a", alpha * 0.58), 2.4, true)
			draw_fire_blast_glyph(self, start, radius, p, scene_color, alpha)
		"headbutt":
			var hit := smoothstep(0.0, 0.33, p)
			var center := start.lerp(end, lerpf(0.37, 1.0, hit))
			var sidecar := side * radius * 0.72
			var impact_edge := PackedVector2Array([center - sidecar - axis * 10.0, center - sidecar * 0.72 + axis * 5.0,
				center + axis * 12.0, center + sidecar * 0.72 + axis * 5.0, center + sidecar - axis * 10.0])
			draw_polyline(impact_edge, Color("dcc3a0", alpha * 0.75), 10.0, true)
			draw_polyline(impact_edge, Color("fff1d0", alpha), 3.8, true)
			for sign_side in [-1.0, 1.0]:
				var sign_lane: float = sign_side
				var mark := center + sidecar * sign_lane
				draw_line(mark - axis * (14.0 + 8.0 * p), mark + axis * 5.0, Color("f9dfb1", alpha * 0.82), 2.3, true)
		"steelix_tail":
			var turn := lerpf(-1.80, 1.80, smoothstep(0.0, 0.69, p))
			var rim := PackedVector2Array()
			for i in 7:
				var fraction := (float(i) + 1.0) / 7.0
				var tangent := axis.rotated(turn * fraction + (0.28 - 0.50 * fraction))
				rim.append(start + tangent * radius * fraction)
			draw_polyline(rim, Color("344451", alpha * 0.87), 17.0, true)
			for i in rim.size():
				var link := rim[i]
				var next := rim[mini(i + 1, rim.size() - 1)]
				var joint := link.direction_to(next) if i + 1 < rim.size() else rim[i - 1].direction_to(link)
				var size := lerpf(13.0, 5.5, float(i) / float(rim.size() - 1))
				var normal := joint.orthogonal()
				var shell := PackedVector2Array([link - joint * size, link - normal * size,
					link + joint * size * 0.96, link + normal * size * 0.79])
				draw_colored_polygon(shell, Color("718eab", alpha))
				draw_polyline(PackedVector2Array([shell[0], shell[1], shell[2]]), Color("e3edf6", alpha), 2.9, true)
			var tip := rim[-1]
			var tail_from := start + axis.rotated(turn - 0.38) * radius
			var tail_to := start + axis.rotated(turn + 0.15) * radius
			draw_polyline(PackedVector2Array([tail_from, tip, tail_to]), Color("c6e9ff", alpha * 0.69), 3.4, true)
		"pinsir_clamp":
			draw_pinsir_pincers(self, start, axis, radius, smoothstep(0.0, 0.21, p), alpha)
		"mawile_bite":
			draw_mawile_jaw(self, start, axis, radius, smoothstep(0.04, 0.52, p), alpha)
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
				draw_colored_polygon(edge, Color("2f935e", alpha * 0.90))
				draw_polyline(PackedVector2Array([heel, mid - side * 5.0, tip]), Color("d9ffd0", alpha), 3.8, true)
				draw_line(mid, tip, Color("ffffd7", alpha * 0.93), 1.7, true)
		"fault_lock":
			var rise := smoothstep(0.0, 0.24, p)
			_ground_faults(self, start, radius, -0.17, alpha)
			for i in 4:
				var ray := Vector2.from_angle(PI * 0.26 + float(i) * TAU / 4.0)
				var base := start + ray * lerpf(radius * 0.95, radius * 0.56, rise)
				var point := base - ray * 13.0 * rise - Vector2(0.0, 29.0 * rise)
				var rim := PackedVector2Array([base + ray.orthogonal() * 14.0, point, base - ray.orthogonal() * 13.0])
				draw_colored_polygon(rim, Color("754436", alpha))
				draw_line(rim[0], point, Color("edaa74", alpha), 3.0, true)
		"precipice_shatter":
			var spread := smoothstep(0.0, 0.78, p)
			draw_precipice_blade(self, start, radius, 1.0, 1.0 - smoothstep(0.31, 0.92, p))
			_ground_faults(self, start, radius * (0.65 + 0.52 * spread), p * 0.18, alpha)
			for i in 10:
				var ray := Vector2.from_angle(float(i) * TAU / 10.0)
				var base := start + ray * radius * (0.20 + 0.81 * spread)
				base.y -= sin(PI * p) * (22.0 + float(i % 3) * 14.0)
				_rock_shard(self, base, float(11 + i % 3 * 4), 6.0, ray.x * 0.74, alpha)
		"sky_eye_wave":
			var sweep := smoothstep(0.0, 0.49, p)
			var tip := start.lerp(end, sweep)
			if sweep > 0.012:
				var span := side * radius
				draw_colored_polygon(PackedVector2Array([start + span * 0.12, start.lerp(tip, 0.37) + span * 0.31, tip,
					start.lerp(tip, 0.37) - span * 0.31, start - span * 0.12]), Color("66dcb0", alpha * 0.58))
				draw_line(start, tip, Color("d7ff9f", alpha * 0.87), radius * 0.21, true)
				draw_line(start, tip, Color("faffdf", alpha), 2.4, true)
			for i in 4:
				var f := sweep - float(i) * 0.13
				if f <= 0.0:
					continue
				var q := start.lerp(end, f)
				var spread := radius * (0.32 + f * 0.31)
				draw_arc(q, spread, axis.angle() - 1.0, axis.angle() + 1.0, 15, Color("e8ffc0", alpha * (0.8 - float(i) * 0.11)), 2.1, true)
		"jaw":
			_draw_jaw(start, axis, radius, p, alpha)
		"toss_charge":
			var f := smoothstep(0.12, 0.85, p)
			for offset in [-1.0, 1.0]:
				var claw := start + side * float(offset) * lerpf(34.0, 18.0, p)
				draw_line(claw, claw + axis * (16.0 + 14.0 * f), Color("ffc78a", alpha * f), 3.0, true)
		"toss_impact":
			var spread := smoothstep(0.0, 0.78, p)
			draw_arc(start, radius * maxf(0.06, spread), 0.0, TAU, 32, Color("c88356", alpha * 0.76), 4.0, true)
			for i in _scaled(7):
				var ray := Vector2.from_angle(TAU * float(i) / 7.0 + 0.21)
				var at := start + ray * radius * spread
				draw_line(at - ray * 10.0, at, Color("f6cc92", alpha), 3.0, true)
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
					draw_line(start - axis * 9.0 + offset, tip, Color("f77367", glow * 0.82), 3.0, true)
					draw_line(tip - axis * 12.0, tip, Color("fff0db", glow), 2.0, true)
		"cross_echo":
			_draw_scissor_edge(start, axis.rotated(0.62), radius * 0.72, p, true)
		"mew", "mewtwo":
			draw_psychic_focus(self, start, radius, style == "mewtwo", p, p * 1.8)
		"mew_impact", "mewtwo_impact":
			var heavy := style == "mewtwo_impact"
			var color := Color("be9aff") if heavy else Color("ffb8e8")
			var spread := minf(1.0, p * 3.7 + 0.12)
			draw_circle(start, radius * 0.29 * spread, Color(color, 0.21 * alpha))
			var count := _scaled(8 if heavy else 6)
			for i in count:
				var a := TAU * float(i) / float(count) + 0.16 * sin(float(i) * 2.7)
				var ray := Vector2.from_angle(a)
				var q := start + ray * radius * (0.22 + 0.59 * spread)
				var edge := ray.orthogonal() * (4.7 if heavy else 2.6) * alpha
				draw_colored_polygon(PackedVector2Array([q + ray * 13.0, q + edge, q - ray * 18.0, q - edge]),
					Color(color.lightened(0.38), alpha))
			if heavy:
				var top := start - Vector2(0, radius * 1.16 * alpha)
				var foot := start + Vector2(0, 11.0)
				var rim := Vector2(22.0 * alpha, 0)
				draw_colored_polygon(PackedVector2Array([top, start - rim - Vector2(0, 15), foot, start + rim - Vector2(0, 15)]),
					Color("7752d0", alpha * 0.8))
				draw_colored_polygon(PackedVector2Array([top.lerp(start, 0.16), start - rim * 0.45, foot, start + rim * 0.45]),
					Color("f1e6ff", alpha))
			draw_arc(start, radius * spread, 0.0, TAU, 40, Color(color, alpha * 0.59), 3.0 if heavy else 2.0, true)
		"fire":
			if released:
				var tip := start.lerp(end, minf(1.0, p * 4.1))
				var tail := start.lerp(end, maxf(0.0, p * 1.5 - 0.45))
				draw_line(tail, tip, Color("fc6a31", 0.54 * alpha), 33.0 * alpha, true)
				draw_line(tail, tip, Color("ffd476", alpha), 12.0 * alpha, true)
				for i in _scaled(6):
					var along := fposmod(p * 3.0 + float(i) * 0.18, 1.0)
					var q := tail.lerp(tip, along) + side * sin(float(i) * 3.4) * 12.0
					draw_colored_polygon(PackedVector2Array([q + axis * 8.0, q - axis * 3.0 + side * 3.0,
						q - axis * 21.0, q - axis * 3.0 - side * 3.0]), Color("fff0b4", alpha))
			else:
				_draw_muzzle_charge(start, axis, p, Color("ff8d3d"), false)
		"fire_impact":
			var burst := minf(1.0, p * 5.0 + 0.15)
			var color := Color("ff8b40")
			draw_circle(start, radius * 0.24 * burst, Color("ffe8a0", alpha * 0.5))
			draw_arc(start, radius * burst, 0.0, TAU, 40, Color(color, alpha * 0.55), 3.0, true)
			for i in _scaled(10):
				var ray := Vector2.from_angle(float(i) * 2.4)
				var root := start + ray * radius * (0.12 + 0.68 * burst)
				var height := (20.0 + 32.0 * absf(sin(float(i) * 2.8))) * alpha
				var tilt := 13.0 * ray.x
				var tip := root + Vector2(tilt, -height)
				var width := (7.0 + float(i % 3) * 2.0) * alpha
				var bend := root + Vector2(tilt * 0.32, -height * 0.52)
				var shoulder := Vector2(width * 0.77, 0.0)
				draw_colored_polygon(PackedVector2Array([root - Vector2(width, 0.0), bend - shoulder, tip, bend + shoulder,
					root + Vector2(width, 0.0)]), Color("fa522a", alpha))
				draw_colored_polygon(PackedVector2Array([root - Vector2(width * 0.48, 0.0), root + Vector2(tilt * 0.45, -height * 0.65),
					root + Vector2(width * 0.45, 0.0)]), Color("ffdf75", alpha))
				var ember := root + ray * (10.0 + 13.0 * p) - Vector2(0, height + 13.0)
				draw_circle(ember, 2.5 * alpha, Color("ffe8a0", alpha))
		"water":
			if released:
				draw_pressure_stream(self, start, start.lerp(end, minf(1.0, 0.3 + p * 7.0)), radius, p * 0.56, alpha)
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
	draw_colored_polygon(points, Color(tint.darkened(0.25), alpha * 0.95))
	points.append(points[0])
	draw_polyline(points, Color(tint.lightened(0.54), alpha), 2.3, true)
	draw_circle(mouth - (axis * 0.79 + side * 0.30) * size, 3.1, Color("fff3bf", alpha), true)
	for i in 2:
		var tooth := mouth + (axis * (0.09 - 0.22 * float(i)) - side * 0.14) * size
		draw_colored_polygon(PackedVector2Array([tooth - axis * 2.6, tooth + axis * 2.6, tooth + side * 5.0]), Color("fff3f2", alpha))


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
				draw_polyline(points, Color("3c692e", fade), 7.0, true)
				draw_polyline(points, Color("a3da6b", fade), 3.0, true)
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
					draw_colored_polygon(PackedVector2Array([from, middle + width, to, middle - width * 0.58]), Color(tint, 0.65 * fade))
					draw_line(middle, to, edge, 2.2, true)
		"water_shear":
			for i in 2:
				var angle := axis.angle() + float(i) * 0.32 - 0.16
				var reach := maxf(1.0, radius * (0.38 + 0.56 * bloom) * (1.0 - 0.18 * float(i)))
				draw_arc(center - axis * float(i) * 12.0, reach, angle - 0.83, angle + 0.78, 17, Color("60dff7", fade), 5.0 - float(i) * 2.0, true)
			for i in _scaled(6):
				var ray := axis.rotated((float(i) - 2.5) * 0.29)
				var q := center + ray * radius * bloom - Vector2(0, sin(p * PI) * (8.0 + float(i % 3) * 7.0))
				draw_circle(q, 2.2 + float(i % 3), Color("d0fcff", fade * 0.87), true)
		"electric_snap", "zigzag":
			for k in (3 if style == "electric_snap" else 2):
				var heading := axis.rotated((float(k) - 1.0) * (1.9 if style == "electric_snap" else 0.30))
				var normal := heading.orthogonal()
				var points := PackedVector2Array()
				for i in 5:
					var t := float(i) / 4.0
					var flicker := sin(float(i) * 3.8 + float(k)) * sin(PI * t) * radius * 0.20
					points.append(center + heading * (t - 0.37) * radius * (0.68 + 0.47 * bloom) + normal * flicker)
				draw_polyline(points, Color(tint, fade * 0.74), 5.0, true)
				draw_polyline(points, edge, 2.0, true)
		"sound_rings":
			for i in 3:
				var beat := clampf(p * 1.35 - float(i) * 0.14, 0.0, 1.0)
				if beat > 0.0:
					var r := lerpf(4.0, radius * 1.12, beat)
					var heading := axis.angle()
					draw_arc(center - axis * float(i) * 6.0, r, heading - 1.08, heading + 1.08, 17, Color(edge, fade * (1.0 - beat) * 0.92), 4.0, true)
		"magnet_poles", "gravity_lock":
			for sign_x in [-1.0, 1.0]:
				var direction := side * float(sign_x)
				var at := center + direction * lerpf(radius * 1.13, radius * 0.56, bloom)
				var color := Color("8ac9ff", fade) if float(sign_x) > 0.0 else Color(tint.lightened(0.45), fade)
				draw_polyline(PackedVector2Array([at - axis * 17.0, at - axis * 9.0 - direction * 9.0,
					at + axis * 9.0 - direction * 9.0, at + axis * 17.0]), color, 4.0, true)
			if style == "gravity_lock":
				draw_circle(center, radius * (0.32 + 0.10 * bloom), Color("4c1d77", fade * 0.24))
		"ground_split", "mud_fan", "ice_fan":
			for i in _scaled(7):
				var ray := axis.rotated((float(i) - 3.0) * (0.43 if style == "ice_fan" else 0.69))
				var point := center + ray * radius * (0.12 + 0.78 * bloom)
				if style == "ground_split":
					draw_polyline(PackedVector2Array([center, center.lerp(point, 0.36) + ray.orthogonal() * 5.0, point]), Color("6d472e", fade), 4.0, true)
				var lift := sin(p * PI) * (8.0 + float(i % 3) * 8.0)
				point.y -= lift
				var color := Color("8f6647", fade) if style == "mud_fan" else edge
				draw_colored_polygon(PackedVector2Array([point - ray * 6.0, point + ray.orthogonal() * 4.5,
					point + ray * 8.0, point - ray.orthogonal() * 4.5]), color)
		"venom_fangs":
			_draw_jaw(center, axis, radius * 0.78, p, fade)
		"elastic_snap":
			var offset := side * sin(p * TAU * 1.4) * radius * (1.0 - p) * 0.35
			draw_polyline(PackedVector2Array([center - axis * radius, center - axis * radius * 0.36 + offset,
				center + axis * radius * 0.39 - offset, center + axis * radius * 0.65]), Color("f0a4e2", fade * 0.8), 7.0, true)
		"clock_steps":
			var angle := p * PI * 1.5
			var r := radius * (0.38 + 0.40 * bloom)
			draw_arc(center, r, angle - PI, angle + PI * 0.45, 25, edge, 3.5, true)
			draw_line(center, center + Vector2.from_angle(angle - PI * 0.5) * r * 0.90, edge, 3.0, true)
		"coin_scatter", "fox_sparks", "psychic_shards", "petal_scatter", "star_fall":
			for i in _scaled(7):
				var angle := float(i) * 2.4 + axis.angle()
				var ray := Vector2.from_angle(angle)
				var point := center + ray * radius * bloom - Vector2(0, sin(p * PI) * (7.0 + float(i % 3) * 8.0))
				match style:
					"coin_scatter":
						draw_set_transform(point, angle + p * 7.0, Vector2(0.53 + 0.47 * absf(sin(p * 15.0 + angle)), 1.0))
						draw_circle(Vector2.ZERO, 5.5, Color("d98b2b", fade))
						draw_arc(Vector2.ZERO, 4.2, 0.0, TAU, 12, Color("fff0a7", fade), 2.0, true)
						draw_set_transform_matrix(Transform2D.IDENTITY)
					"fox_sparks":
						ci_flame(self, point, Vector2.UP, 10.0 + 5.0 * float(i % 3), fade)
					"petal_scatter":
						draw_orbit_item(self, "leaf", point, angle + p * 6.0, 7.0, Color("ffc6dc", fade))
					"star_fall":
						_draw_starburst_static(self, point, 6.0 + float(i % 3), 4, edge, 0.33)
					_:
						draw_colored_polygon(PackedVector2Array([point - ray * 7.0, point + ray.orthogonal() * 4.0,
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
			draw_polyline(PackedVector2Array([base, split, jag, edge]), Color("583623", earth_alpha), 3.0, true)
			var chip := split + ray * (5.0 + 11.0 * earth_spread) - Vector2(0, sin(earth_spread * PI) * (9.0 + float(j) * 5.0))
			draw_colored_polygon(PackedVector2Array([chip + Vector2(-3, 1), chip + Vector2(1, -4),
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
	draw_colored_polygon(edge, Color("293c25", alpha))
	draw_colored_polygon(PackedVector2Array([base - wide * 0.62, middle - wide * 0.55,
		shoulder - wide * 0.24, tip, shoulder + wide * 0.39, middle + wide * 0.44, base + wide * 0.66]), Color("62aa3c", alpha))
	draw_polyline(PackedVector2Array([base - wide * 0.28, middle - wide * 0.22, shoulder, tip]), Color("b6dc64", alpha), 2.5 * growth, true)
	for i in 2:
		var joint := middle if i == 0 else shoulder
		var sign_x := -1.0 if i == 0 else 1.0
		var blade := Vector2(sign_x * (24.0 - float(i) * 4.0), -18.0) * growth
		var bulge := blade.orthogonal().normalized() * 7.0 * growth
		draw_colored_polygon(PackedVector2Array([joint, joint + blade * 0.54 + bulge, joint + blade,
			joint + blade * 0.54 - bulge]), Color("3f7e34", alpha))
		draw_line(joint, joint + blade * 0.85, Color("aada68", alpha), 2.0 * growth, true)


func _draw_muzzle_charge(at: Vector2, axis: Vector2, p: float, color: Color, water: bool) -> void:
	var shift := Vector2(0, 6.0 * p) if water else Vector2.ZERO
	var focus := at + axis * (12.0 + 10.0 * p) + shift
	var size := lerpf(3.0, 12.0, p)
	draw_circle(focus, size, Color(color, 0.41))
	draw_circle(focus, size * 0.49, color.lightened(0.52))
	for i in _scaled(7):
		var phase := fposmod(p * 3.0 + float(i) * 0.19, 1.0)
		var ray := Vector2.from_angle(float(i) * 2.4)
		var q := focus + ray * lerpf(39.0, size, phase)
		draw_line(q, q - ray * 7.0, Color(color.lightened(0.2), 0.35 + 0.55 * phase), 2.0, true)


static func _rock_shard(ci: CanvasItem, foot: Vector2, height: float, width: float, lean: float, alpha: float) -> void:
	if height < 1.0:
		return
	var tip := foot + Vector2(lean * height, -height)
	var corner := foot + Vector2(width * 0.65, -height * 0.37)
	ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(-width, 0), tip, corner, foot + Vector2(width * 0.84, 2)]), Color("795a49", alpha))
	ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(-width, 0), tip, foot + Vector2(width * 0.08, -height * 0.18)]), Color("ceb18b", alpha))
	ci.draw_line(tip, foot + Vector2(width * 0.08, -height * 0.18), Color("f6dcb0", alpha), 2.0, true)


static func _ground_faults(ci: CanvasItem, center: Vector2, radius: float, rise: float, alpha: float) -> void:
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
			_ground_faults(ci, at, radius, rise, smoothstep(0.0, 0.83, progress) * 0.92)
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


static func draw_ember_pool(ci: CanvasItem, at: Vector2, radius: float, age: float, opacity: float) -> void:
	ci.draw_circle(at, radius, Color("92351d", 0.33 * opacity))
	for i in 7:
		var ray := Vector2.from_angle(i * 2.399)
		var phase := fposmod(age * 1.9 + i * 0.381, 1.0)
		var start := at + ray * radius * (0.23 + float(i % 4) * 0.20)
		var finish := start + ray * radius * 0.18
		ci.draw_line(start, finish, Color("fa6938", opacity * 0.63), 1.6, true)
		ci_flame(ci, start, Vector2.UP, 4.0 + sin(phase * PI) * 10.0, opacity * (1.0 - phase) * 0.72)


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


static func draw_charge_edge(ci: CanvasItem, at: Vector2, axis: Vector2, width: float, color: Color, sharp: bool) -> void:
	var flank := axis.orthogonal() * width * 0.36
	var tip := at + axis * width * (0.94 if sharp else 0.62)
	var tail := at - axis * width * 0.92
	ci.draw_colored_polygon(PackedVector2Array([tail - flank, at - flank, tip, at + flank, tail + flank, at - axis * width * 0.24]), Color(color, 0.65))
	ci.draw_polyline(PackedVector2Array([at - flank, tip, at + flank]), color.lightened(0.65), 2.8, true)


static func _draw_tail_arc(ci: CanvasItem, at: Vector2, axis: Vector2, radius: float, half: float, portion: float, alpha: float, foaming: bool) -> void:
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
		_draw_tail_arc(ci, at, axis, reach * lerpf(0.59, 0.91, turn), half, turn, smoothstep(0.30, 0.84, progress) * 0.74, false)


static func draw_coin(ci: CanvasItem, at: Vector2, radius: float, phase: float, alpha: float) -> void:
	var width := maxf(0.17, absf(cos(phase)))
	ci.draw_set_transform(at, 0.27 + 0.14 * sin(phase), Vector2(width, 1.0))
	ci.draw_circle(Vector2(-1.8, 1.3), radius, Color("aa5a19", alpha), true)
	ci.draw_circle(Vector2.ZERO, radius, Color("e6a639", alpha), true)
	ci.draw_arc(Vector2.ZERO, radius * 0.78, 0, TAU, 24, Color("fff0ad", alpha), 2.3, true)
	ci.draw_line(Vector2(-1.6, 3.6), Vector2(1.6, -3.6), Color("fff9d9", alpha), 1.8, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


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
		draw_orbit_item(ci, "leaf", curls[9], flare.angle(), 9.0, Color("bae278"))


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


static func draw_wishfall_site(ci: CanvasItem, at: Vector2, radius: float, progress: float, final_hit: bool) -> void:
	var strength := 0.52 + progress * 0.36
	ci.draw_circle(at, radius, Color("50445b", strength * 0.39), true)
	ci.draw_arc(at, radius, 0.0, TAU, 30, Color("ffe6af", strength), 1.9 if not final_hit else 2.7, true)
	var height := (128.0 if final_hit else 71.0) * (1.0 - smoothstep(0.08, 1.0, progress))
	var star := at - Vector2(height * 0.20, height)
	var size := radius * (0.58 if final_hit else 0.60)
	ci.draw_line(star - Vector2(6.0, 34.0 if final_hit else 25.0), star, Color("f7c371", strength * 0.65), 3.0, true)
	_draw_starburst_static(ci, star, size, 5, Color("ffe687", strength), 0.44)
	_draw_starburst_static(ci, star, size * 0.60, 5, Color("fff8dd", strength), 0.48)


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


static func _draw_radial_fissures(ci: CanvasItem, start: Vector2, radius: float, angle: float, alpha: float) -> void:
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


static func _draw_lob_rock(ci: CanvasItem, center: Vector2, radius: float, alpha: float) -> void:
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
	_draw_lob_rock(ci, flight, radius * (0.64 if index == 0 else 0.53), 0.98)


static func _draw_eye(ci: CanvasItem, at: Vector2, radius: float, alpha: float) -> void:
	ci.draw_arc(at + Vector2(0.0, radius * 0.48), radius, -2.44, -0.70, 16, Color("bb8ff0", 0.95 * alpha), 2.4, true)
	ci.draw_arc(at - Vector2(0.0, radius * 0.48), radius, 0.69, 2.45, 16, Color("8b63bc", 0.94 * alpha), 2.4, true)
	ci.draw_circle(at, radius * 0.31, Color("1c1730", 0.95 * alpha), true)
	ci.draw_line(at - Vector2(0, radius * 0.28), at + Vector2(0, radius * 0.28), Color("e9b6ff", alpha), 1.8, true)


static func draw_mean_look_mark(ci: CanvasItem, feet: Vector2, radius: float, alpha: float) -> void:
	ci.draw_set_transform(feet, 0.0, Vector2(1.0, 0.57))
	_draw_eye(ci, Vector2.ZERO, radius, alpha * 0.79)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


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
		draw_polyline(bone, Color(outline, alpha), 8.0, true)
		for i in 5:
			var across := float(i) * 0.4 - 0.8
			var root := row + side * across * radius * 0.86 + normal * (1.0 - across * across) * 10.0
			var tooth := radius * (0.43 if i == 0 or i == 4 else 0.31)
			draw_colored_polygon(PackedVector2Array([root - side * 6.4, root + side * 6.4,
				root - normal * tooth + side * across * 3.0]), Color("fff2ca", alpha))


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


func _draw_action_fist(at: Vector2, axis: Vector2, size: float, tint: Color, alpha: float) -> void:
	var side := axis.orthogonal()
	var points := PackedVector2Array([at + axis * size * 0.64 - side * size * 0.31,
		at + axis * size * 0.50 + side * size * 0.51, at - axis * size * 0.19 + side * size * 0.65,
		at - axis * size * 0.52 + side * size * 0.34, at - axis * size * 0.44 - side * size * 0.46,
		at + axis * size * 0.10 - side * size * 0.60])
	draw_colored_polygon(points, Color(tint.darkened(0.39), alpha * 0.81))
	points.append(points[0])
	draw_polyline(points, Color(tint, alpha), 2.8, true)
	for i in 3:
		var knuckle := at + side * ((float(i) - 1.0) * size * 0.31)
		draw_line(knuckle + axis * size * 0.18, knuckle + axis * size * 0.53, Color(tint.lightened(0.37), alpha), 1.9, true)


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
		draw_orbit_item(ci, "drop" if shell else "blade", tip, angle + 2.5, 13.0, Color(tint.lightened(0.47), alpha))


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


func _draw_attack_sweep(e: Dictionary, p: float) -> void:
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
	draw_colored_polygon(blade, Color(color, 0.65 * alpha))
	draw_polyline(edge, Color(color.lightened(0.68), alpha), 2.2 * strength, true)


func _draw_clash_contact(e: Dictionary, p: float) -> void:
	var point: Vector2 = e["pos"]
	var axis: Vector2 = e["axis"]
	var side := axis.orthogonal()
	var first: Color = e["color"]
	var second: Color = e["reply"]
	var scale := float(e["s"])
	var alpha := minf(1.0, (1.0 - p) * 6.0)
	var pulse := 0.5 + 0.5 * sin(p * TAU * 3.0)
	var radius := (5.0 + 2.0 * pulse) * scale
	draw_line(point - axis * radius * 1.7, point, Color(first.lightened(0.2), alpha), 5.0 * scale, true)
	draw_line(point, point + axis * radius * 1.7, Color(second.lightened(0.2), alpha), 5.0 * scale, true)
	draw_circle(point, radius * 0.58, Color(1.0, 0.99, 0.92, alpha))
	if bool(e.get("beam", false)) and p > 0.74:
		var release := inverse_lerp(0.74, 1.0, p)
		var ring_radius := lerpf(6.0, 22.0, release) * scale
		var angle := axis.angle() + PI * 0.5
		draw_arc(point, ring_radius, angle, angle + PI, 16, Color(first.lightened(0.45), 1.0 - release), 2.0, true)
		draw_arc(point, ring_radius, angle + PI, angle + TAU, 16, Color(second.lightened(0.45), 1.0 - release), 2.0, true)
	for i in _scaled(6):
		var phase := fposmod(p * 2.4 + float(i) * 0.31, 1.0)
		var sign := 1.0 if i % 2 == 0 else -1.0
		var ray := side * sign + axis * sin(float(i) * 2.3) * 0.75
		var q := point + ray * (4.0 + 22.0 * phase) * scale
		var color := first if sign > 0.0 else second
		draw_line(q, q + ray * 5.0 * scale, Color(color.lightened(0.55), (1.0 - phase) * alpha), 1.8 * scale, true)


func _draw_move_beam(e: Dictionary, p: float) -> void:
	var a: Vector2 = e["pos"]
	var b: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var steady := bool(e.get("steady", false))
	var reach := 1.0 if steady else minf(1.0, p * 7.0)
	var end := a.lerp(b, reach)
	var glow := (0.88 + 0.12 * sin(p * TAU * 4.0)) * minf(1.0, (1.0 - p) * 9.0) if steady \
		else minf(1.0, p * 9.0) * minf(1.0, (1.0 - p) * 5.0)
	draw_line(a, end, Color(col, 0.16 * glow), 35.0 * scale, true)
	draw_line(a, end, Color(col, 0.68 * glow), 15.0 * scale, true)
	draw_line(a, end, Color.WHITE * Color(1, 1, 1, glow), 5.0 * scale, true)
	var dir := (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.RIGHT
	var side := Vector2(-dir.y, dir.x)
	for i in 5:
		var t := fposmod(p * 3.0 + float(i) * 0.23, 1.0) * reach
		var q := a.lerp(b, t) + side * sin(float(i) * 2.7 + p * 22.0) * 8.0 * scale
		draw_circle(q, 2.5 * scale, Color(col.lightened(0.55), glow))
	if reach > 0.98 and not steady:
		draw_arc(b, 12.0 * scale * (0.7 + 0.4 * sin(p * 25.0)), 0.0, TAU, 20, Color(col, glow), 3.0 * scale, true)


func _draw_move_rocks(e: Dictionary, p: float) -> void:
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
		draw_arc(landing, radius * 1.4, 0.0, TAU, 16, Color(col.darkened(0.5), 0.45 * phase), 2.0, true)
		if phase < 0.92:
			var poly := PackedVector2Array([q + Vector2(-radius, -radius * 0.2), q + Vector2(-radius * 0.3, -radius),
				q + Vector2(radius * 0.8, -radius * 0.8), q + Vector2(radius, radius * 0.5), q + Vector2(-radius * 0.5, radius)])
			draw_colored_polygon(poly, Color(col.darkened(0.2), 1.0))
			draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[4], poly[0]]), Color(col.lightened(0.25), 0.8), 2.0)
		else:
			draw_arc(landing, radius * (1.0 + (phase - 0.92) * 12.0), 0.0, TAU, 16, Color(col, (1.0 - phase) * 10.0), 3.0, true)


func _draw_move_storm(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var alpha := minf(1.0, p * 5.0) * minf(1.0, (1.0 - p) * 4.0)
	var radius := 70.0 * scale
	draw_arc(c, radius, 0.0, TAU, 32, Color(col, 0.45 * alpha), 2.0, true)
	for i in 15:
		var theta := float(i) * 2.399 + p * (3.0 + float(i % 3) * 0.5)
		var r := radius * (0.2 + 0.75 * float((i * 37) % 13) / 13.0)
		var q := c + Vector2(cos(theta), sin(theta) * 0.55) * r
		var tail := Vector2(cos(theta + 0.7), sin(theta + 0.7) * 0.55) * (7.0 + float(i % 4) * 3.0) * scale
		draw_line(q - tail, q, Color(col.lightened(0.5), alpha), 2.0 * scale, true)
		if i % 3 == 0:
			draw_circle(q, 2.0 * scale, Color.WHITE * Color(1, 1, 1, alpha))


func _draw_move_psychic(e: Dictionary, p: float) -> void:
	var c: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var fade := minf(1.0, (1.0 - p) * 4.0)
	for i in 3:
		var r := (55.0 - p * 44.0 + float(i) * 10.0) * scale
		draw_set_transform(c, p * (1.5 + float(i) * 0.4), Vector2(1.0, 0.65))
		draw_arc(Vector2.ZERO, maxf(7.0, r), 0.0, TAU, 32, Color(col.lightened(float(i) * 0.16), fade * (0.9 - 0.18 * float(i))), 3.0 * scale, true)
		draw_set_transform_matrix(Transform2D.IDENTITY)
	if p > 0.63:
		draw_line(c - Vector2(21, 0) * scale, c + Vector2(21, 0) * scale, Color.WHITE * Color(1, 1, 1, fade), 3.0 * scale)


func _draw_move_drain(e: Dictionary, p: float) -> void:
	var source: Vector2 = e["pos"]
	var target: Vector2 = e["to"]
	var col: Color = e["color"]
	var scale: float = float(e["s"])
	var fade := minf(1.0, (1.0 - p) * 4.0)
	draw_line(target, source, Color(col, fade * 0.24), 6.0 * scale, true)
	for i in 7:
		var t := fposmod(p * 1.8 + float(i) / 7.0, 1.0)
		var q := target.lerp(source, t)
		draw_circle(q, (2.5 + float(i % 3)) * scale, Color(col.lightened(0.45), fade))
	draw_arc(target, 20.0 * scale, 0.0, TAU, 24, Color(col, fade * 0.7), 2.0, true)
	draw_arc(source, (8.0 + 12.0 * p) * scale, 0.0, TAU, 24, Color(col.lightened(0.4), fade), 2.0, true)


func _draw_move_bubbles(e: Dictionary, p: float) -> void:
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
		draw_circle(q, r, Color(col, 0.18))
		draw_arc(q, r, -PI * 0.9, PI * 0.3, 14, Color(0.9, 1.0, 1.0, 0.9), 2.0 * scale, true)
		draw_circle(q + Vector2(-r * 0.3, -r * 0.35), 2.0 * scale, Color.WHITE)


func _draw_move_quake(e: Dictionary, p: float) -> void:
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
		draw_polyline(pts, Color(col, (1.0 - t) * 0.85), 3.0 * scale, true)
		for i in 6:
			var ang := TAU * float(i) / 6.0 + float(pulse) * 0.28
			var at := c + Vector2(cos(ang), sin(ang) * 0.55) * r * 0.6
			draw_line(at, at + Vector2(cos(ang + 0.25), sin(ang + 0.25) * 0.55) * 15.0 * scale,
				Color(col.darkened(0.35), (1.0 - t) * 0.8), 2.0 * scale)
