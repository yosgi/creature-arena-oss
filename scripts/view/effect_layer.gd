extends "res://scripts/view/effect_canvas.gd"

# One-shot effects in display space: particles, rings, slashes, lightning, debris, ultimates and sprite sequences.
# It knows nothing about units or battle events; arena_view decides what to spawn and where.
#
# Entries live in one array, advance every frame and are removed by swapping with the last one. Nothing is redrawn while
# the array is empty. With pixel = true the layer uses nearest filtering, so enlarged pixel art stays sharp.
# spawn_hold implements hit-stop: a new effect plays for HOLD_AT seconds and then freezes for spawn_hold seconds.
# time_scale slows every effect down for the final slow motion.

const EffectPrimitives := preload("res://scripts/view/effect_primitives.gd")
const SignatureScenes := preload("res://scripts/view/signature_scenes.gd")
const MoveEffects := preload("res://scripts/view/move_effects.gd")

const PARTICLE_CACHE_SIZE := 128
const BALL_RED := GlyphShapes.BALL_RED
const MAX_EFFECTS := 64
const FRAME_CELL_MAX := 64        # strips up to this height are cut into square cells of their own height, taller sheets into a grid of this size
const HOLD_AT := 0.035            # hit-stop freezes an effect here, once the impact has taken shape

enum Kind { PARTICLE, RING, SPARKS, FIELD_WAVE, BEAM, SIG_CIRCLE, SIG_LINE, SHARDS, FRAMES, DEBRIS, PILLARS, STREAK, PLUS, DOME, FAN, ELEMENTAL,
	# Primitives composed per move by data/vfx_profiles.json; see spawn_prim.
	BOLT, ARCS, ORBIT, CONVERGE, GLYPH, SPEEDLINES, AFTERIMAGE, SLASH, CRACKS, LATTICE, FLASH, SPIRAL, STARBURST, STARS, BARRIER, CRIT, ASSET, ASSET_BEAM,
	MOVE_WAVE, MOVE_BEAM, MOVE_ROCKS, MOVE_STORM, MOVE_PSYCHIC, MOVE_DRAIN, MOVE_BUBBLES, MOVE_QUAKE, ATTACK_SWEEP,
	BALL_ENTER, HIT_ARC, DUST, CLASH_CONTACT, SIGNATURE_SCENE, SPECTRAL_ECHO }

# Primitive names used in profiles; spawn_prim returns false for unknown names.
const PRIM_KINDS := {
	"ring": Kind.RING, "sparks": Kind.SPARKS, "flash": Kind.FLASH, "starburst": Kind.STARBURST, "bolt": Kind.BOLT, "arcs": Kind.ARCS,
	"orbit": Kind.ORBIT, "converge": Kind.CONVERGE, "glyph": Kind.GLYPH, "speedlines": Kind.SPEEDLINES, "afterimage": Kind.AFTERIMAGE,
	"slash": Kind.SLASH, "cracks": Kind.CRACKS, "lattice": Kind.LATTICE, "spiral": Kind.SPIRAL, "stars": Kind.STARS,
	"crit_marker": Kind.CRIT, "elemental": Kind.ELEMENTAL, "plus": Kind.PLUS, "dome": Kind.DOME, "barrier": Kind.BARRIER,
	"pillar": Kind.PILLARS, "streak": Kind.STREAK, "fan": Kind.FAN, "debris": Kind.DEBRIS,
}

var _primitives: EffectPrimitives
var _scenes: SignatureScenes
var _moves: MoveEffects

var pixel := false
var time_scale := 1.0
# Above 0, _push stores this freeze time on new effects. The caller resets it after spawning the hit effects.
var spawn_hold := 0.0

var _effects: Array[Dictionary] = []
var _tex_cache: Dictionary = {}       # path -> Texture2D, or null when missing
var _frames_cache: Dictionary = {}    # path -> {tex, regions}, or {} when missing
var _had_effects := false


func _init() -> void:
	_primitives = EffectPrimitives.new(self)
	_scenes = SignatureScenes.new(self)
	_moves = MoveEffects.new(self)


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
		ball_top: Color = GlyphShapes.BALL_RED) -> void:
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
				_primitives.draw_field_wave(pos, color, p)
			Kind.SIG_CIRCLE:
				_primitives.draw_sig_circle(e, p)
			Kind.SIG_LINE:
				_primitives.draw_sig_line(e, p)
			Kind.SHARDS:
				_primitives.draw_shards(e, p)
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
				_moves.draw_attack_sweep(e, p)
			Kind.CLASH_CONTACT:
				_moves.draw_clash_contact(e, p)
			Kind.SIGNATURE_SCENE:
				_scenes.draw_signature_scene(e, p)
			Kind.SPECTRAL_ECHO:
				var rect: Rect2 = e["rect"]
				var offset: Vector2 = e["side"] * lerpf(7.0, 27.0, smoothstep(0.0, 0.67, p))
				var fade := 0.53 * (1.0 - p)
				for j in 2:
					rect.position = e["rect"].position + offset * (1.0 if j == 0 else -1.0) - Vector2(0.0, 7.0 * p)
					draw_texture_rect(e["tex"], rect, false, Color("bc85ff" if j == 0 else "8decf7", fade))
			Kind.MOVE_WAVE:
				_moves.draw_move_wave(e, p)
			Kind.MOVE_BEAM:
				_moves.draw_move_beam(e, p)
			Kind.MOVE_ROCKS:
				_moves.draw_move_rocks(e, p)
			Kind.MOVE_STORM:
				_moves.draw_move_storm(e, p)
			Kind.MOVE_PSYCHIC:
				_moves.draw_move_psychic(e, p)
			Kind.MOVE_DRAIN:
				_moves.draw_move_drain(e, p)
			Kind.MOVE_BUBBLES:
				_moves.draw_move_bubbles(e, p)
			Kind.MOVE_QUAKE:
				_moves.draw_move_quake(e, p)
			Kind.BALL_ENTER:
				_primitives.draw_ball_enter(e)
			Kind.HIT_ARC:
				_primitives.draw_hit_arc(e, p)
			Kind.DUST:
				_primitives.draw_dust(e, p)
			Kind.DEBRIS:
				_primitives.draw_debris(e, p)
			Kind.PILLARS:
				_primitives.draw_pillars(e, p)
			Kind.STREAK:
				_primitives.draw_streak(e, p)
			Kind.PLUS:
				_primitives.draw_plus(e, p)
			Kind.DOME:
				_primitives.draw_dome(e, p)
			Kind.FAN:
				_primitives.draw_fan(e, p)
			Kind.ELEMENTAL:
				_primitives.draw_elemental(e, p)
			Kind.BOLT:
				_primitives.draw_bolt(e, p)
			Kind.ARCS:
				_primitives.draw_arcs(e, p)
			Kind.ORBIT:
				_primitives.draw_orbit(e, p)
			Kind.CONVERGE:
				_primitives.draw_converge(e, p)
			Kind.GLYPH:
				var rise: float = 26.0 * float(e["s"]) * (1.0 - (1.0 - p) * (1.0 - p))
				var ga: float = 1.0 if p < 0.65 else 1.0 - (p - 0.65) / 0.35
				var pop: float = 1.0 + 0.35 * maxf(0.0, 1.0 - p * 6.0)
				GlyphShapes.draw_glyph(self, str(e["g"]), pos + Vector2(0, -rise), float(e["size"]) * pop, Color(color, ga))
			Kind.SPEEDLINES:
				_primitives.draw_speedlines(e, p)
			Kind.AFTERIMAGE:
				var n_ai: int = int(e["n"])
				var d_ai: Vector2 = e["dir"]
				for k in n_ai:
					var off := -d_ai * (14.0 + 12.0 * float(k)) * float(e["s"]) * (0.6 + 0.4 * p)
					draw_arc(pos + off, 16.0 * float(e["s"]), 0.0, TAU, 20, Color(color, (1.0 - p) * (0.6 - 0.15 * float(k))), 3.0, true)
			Kind.SLASH:
				_primitives.draw_slash(e, p)
			Kind.CRACKS:
				_primitives.draw_cracks(e, p)
			Kind.LATTICE:
				_primitives.draw_lattice(e, p)
			Kind.FLASH:
				var fr: float = float(e["r"]) * (0.6 + 0.4 * p)
				draw_circle(pos, fr, Color(color.lerp(Color.WHITE, 0.6), 0.75 * (1.0 - p)))
			Kind.SPIRAL:
				_primitives.draw_spiral(e, p)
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
				GlyphShapes.draw_barrier(self, pos, float(e["r"]) * (0.75 + 0.25 * minf(1.0, p * 5.0)), color, 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4, float(e["t"]), true)
			Kind.CRIT:
				_primitives.draw_crit(e, p)
