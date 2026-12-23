extends RefCounted

# Loads creature sprites in the PMD SpriteCollab layout (<sprite_dir>/AnimData.xml and *-Anim.png) and cuts them into
# idle, walk, attack, hurt and faint animations with eight directions.
# A missing or malformed file silently falls back to a generated placeholder, so the game runs without the art package.
# Only the idle sheet loads up front; other actions are decoded on first use and cached for the match.

# Game animation -> SpriteCollab actions in order of preference. Action sets differ between creatures, so a missing hurt or
# faint sheet must not turn the whole creature into a placeholder.
const ANIM_FILES := {
	"idle": ["Idle", "Walk"],
	"walk": ["Walk"],
	"attack": ["Attack"],
	"hurt": ["Pain", "Hurt", "Cringe", "Idle"],
	"faint": ["HitGround", "Faint", "Sleep", "Idle"],
}
const ANIM_NAMES: Array[String] = ["idle", "walk", "attack", "hurt", "faint"]
const LOOPING := {"idle": true, "walk": true, "attack": false, "hurt": false, "faint": false}
const DIR_COUNT := 8
# Feet (centre of the shadow) relative to the frame centre, in source pixels.
const PMD_FOOT_OFFSET := Vector2(0, 4)
const PLACEHOLDER_FRAME := 32
const DEFAULT_COLOR := Color("c4ced5")
# Maximum opaque width, height and height above the foot across Idle and Walk frames.
const SILHOUETTE_PATH := "res://data/battle_sprite_silhouettes.json"
const ARENA_WIDTH_SCALES := {"charizard": 0.88}
# Draw multiplier and tallest idle/walk silhouette above the foot in source pixels.
const ARENA_BODY_SIZING := {
	"articuno": Vector2(0.77, 47.0),
	"dragonair": Vector2(0.72, 32.0),
	"gyarados": Vector2(0.51, 66.0),
	"ho-oh": Vector2(0.64, 58.0),
	"lugia": Vector2(0.64, 52.0),
	"mantine": Vector2(0.89, 39.0),
	"moltres": Vector2(0.62, 52.0),
	"onix": Vector2(0.82, 58.0),
	"steelix": Vector2(0.68, 59.0),
}

# For tests: ignore the art and always use placeholders.
var force_placeholders := false

static var _silhouettes: Dictionary = {}

var _cache: Dictionary = {}              # cache_key -> SpriteSet
var _placeholder_cache: Dictionary = {}  # color html -> SpriteSet


# frames[dir][frame] is an AtlasTexture.
class SpriteAnim extends RefCounted:
	var name: String = ""
	var frame_size: Vector2i = Vector2i.ZERO
	var frame_count: int = 0
	var dir_count: int = 1
	var durations: PackedFloat32Array = PackedFloat32Array()   # seconds
	var frame_ends: PackedFloat32Array = PackedFloat32Array()  # cumulative end times
	var total_time: float = 0.0
	var rush_frame: int = -1
	var hit_frame: int = -1
	var return_frame: int = -1
	var loop: bool = true
	var frames: Array = []   # Array[Array[Texture2D]], one entry per direction

	func set_durations(d: PackedFloat32Array) -> void:
		durations = d
		frame_ends.resize(d.size())
		var acc := 0.0
		for i in d.size():
			acc += d[i]
			frame_ends[i] = acc
		total_time = acc

	# Animations that do not loop stay on their last frame.
	func frame_at(t: float, looping: bool) -> int:
		if frame_count <= 1 or total_time <= 0.0:
			return 0
		var tt := t
		if looping:
			tt = fposmod(t, total_time)
		elif tt >= total_time:
			return frame_count - 1
		for i in frame_count:
			if tt < frame_ends[i]:
				return i
		return frame_count - 1

	func get_frame(dir: int, t: float, looping: bool) -> Texture2D:
		if frames.is_empty():
			return null
		var row: int = clampi(dir, 0, dir_count - 1) if dir_count > 1 else 0
		var row_frames: Array = frames[row]
		if row_frames.is_empty():
			return null
		return row_frames[mini(frame_at(t, looping), row_frames.size() - 1)]

	func is_finished(t: float) -> bool:
		return t >= total_time

	func frame_start(index: int) -> float:
		return frame_ends[clampi(index - 1, 0, frame_ends.size() - 1)] if index > 0 and not frame_ends.is_empty() else 0.0

	func impact_time() -> float:
		return frame_start(hit_frame) if hit_frame >= 0 else total_time * 0.45


# All animations of one creature.
class SpriteSet extends RefCounted:
	var sprite_dir: String = ""
	var is_placeholder: bool = false
	var color: Color = Color.WHITE
	var anims: Dictionary = {}   # anim name -> SpriteAnim
	var lazy_anims: Dictionary = {} # anim name -> candidate XML entries; decode on first use
	var reload_anims: Dictionary = {} # loaded non-idle anims can be decoded again after a web cache trim
	var foot_offset: Vector2 = Vector2(0, 4)   # feet relative to the frame centre, in source pixels
	var arena_draw_scale := 1.0
	var arena_width_scale := 1.0
	var arena_standing_height := 0.0
	var arena_silhouette := Vector3.ZERO

	func get_anim(anim_name: String) -> SpriteAnim:
		if anims.has(anim_name):
			return anims[anim_name]
		if lazy_anims.has(anim_name):
			var candidates: Array = lazy_anims[anim_name]
			lazy_anims.erase(anim_name)
			for entry in candidates:
				var anim: SpriteAnim = build_real_anim(sprite_dir, anim_name, entry)
				if anim != null:
					anims[anim_name] = anim
					reload_anims[anim_name] = candidates
					return anim
		return anims.get("idle")

	func release_non_idle() -> void:
		for anim_name in reload_anims:
			anims.erase(anim_name)
			lazy_anims[anim_name] = reload_anims[anim_name]

	static func build_real_anim(base: String, anim_name: String, entry: Dictionary) -> SpriteAnim:
		var fw: int = int(entry["frame_width"])
		var fh: int = int(entry["frame_height"])
		if fw <= 0 or fh <= 0:
			return null
		var png := "%s/%s-Anim.png" % [base, str(entry["source"])]
		if not ResourceLoader.exists(png):
			return null
		var tex := load(png) as Texture2D
		if tex == null:
			return null
		var cols: int = tex.get_width() / fw
		var rows: int = tex.get_height() / fh
		if cols <= 0 or rows <= 0:
			return null
		var ticks: PackedInt32Array = entry["durations"]
		var count: int = mini(cols, ticks.size()) if ticks.size() > 0 else cols
		var secs := PackedFloat32Array()
		for i in count:
			var tick: int = ticks[i] if i < ticks.size() else 6
			secs.append(maxf(1.0, float(tick)) / 60.0)
		var anim := SpriteAnim.new()
		anim.name = anim_name
		anim.frame_size = Vector2i(fw, fh)
		anim.frame_count = count
		anim.loop = anim_name == "idle" or anim_name == "walk"
		anim.set_durations(secs)
		anim.rush_frame = int(entry.get("rush_frame", -1))
		anim.hit_frame = int(entry.get("hit_frame", -1))
		anim.return_frame = int(entry.get("return_frame", -1))
		if anim.hit_frame < 0 or anim.hit_frame >= count:
			anim.hit_frame = -1
		if anim.rush_frame < 0 or anim.rush_frame > anim.hit_frame:
			anim.rush_frame = -1
		if anim.return_frame < anim.hit_frame or anim.return_frame >= count:
			anim.return_frame = -1
		anim.dir_count = 8 if rows >= 8 else 1
		for row in anim.dir_count:
			var row_frames: Array = []
			for col in count:
				var at := AtlasTexture.new()
				at.atlas = tex
				at.region = Rect2(col * fw, row * fh, fw, fh)
				row_frames.append(at)
			anim.frames.append(row_frames)
		return anim


# 0 down, 1 down-right, 2 right, 3 up-right, 4 up, 5 up-left, 6 left, 7 down-left.
static func dir_index(v: Vector2) -> int:
	if v.length_squared() < 0.000001:
		return 0
	var steps: float = (PI * 0.5 - atan2(v.y, v.x)) / (PI * 0.25)
	return posmod(roundi(steps), DIR_COUNT)


# Screen space, y pointing down.
static func dir_vector(index: int) -> Vector2:
	var a: float = PI * 0.5 - float(posmod(index, DIR_COUNT)) * PI * 0.25
	return Vector2(cos(a), sin(a))


func clear_cache() -> void:
	_cache.clear()
	_placeholder_cache.clear()


# Web matches keep action sheets only for creatures on the field. Idle sheets stay for the card portraits, and a released
# action is loaded again on its next use.
func trim_inactive_animations(active_sets: Array) -> void:
	for sset in _cache.values():
		if sset is SpriteSet and not active_sets.has(sset):
			(sset as SpriteSet).release_non_idle()


func get_for_creature(creature: Dictionary) -> SpriteSet:
	var dir: String = str(creature.get("sprite_dir", ""))
	var color_text: String = str(creature.get("placeholder_color", ""))
	return get_sprite_set(dir, Color.from_string(color_text, DEFAULT_COLOR))


func get_sprite_set(sprite_dir: String, placeholder_color: Color) -> SpriteSet:
	var key := "%s|%s|%d" % [sprite_dir, placeholder_color.to_html(), int(force_placeholders)]
	if _cache.has(key):
		return _cache[key]
	var result: SpriteSet = null
	if not force_placeholders and sprite_dir != "":
		result = _load_real(sprite_dir)
	if result == null:
		result = get_placeholder(placeholder_color)
	_cache[key] = result
	return result


# ---------------------------------------------------------------- AnimData.xml

# Returns {anim_name: {frame_width, frame_height, durations (PackedInt32Array, ticks), source}}, or {} when the file is
# missing or invalid. source is the PNG prefix after resolving CopyOf.
static func parse_anim_data(path: String) -> Dictionary:
	var raw: Dictionary = {}
	if not FileAccess.file_exists(path):
		return {}
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return {}
	var parser := XMLParser.new()
	if parser.open_buffer(bytes) != OK:
		return {}
	var in_anim := false
	var field := ""
	var a_name := ""
	var a_fw := 0
	var a_fh := 0
	var a_copy := ""
	var a_durs := PackedInt32Array()
	var a_marks: Dictionary = {}
	while parser.read() == OK:
		var node_type := parser.get_node_type()
		if node_type == XMLParser.NODE_ELEMENT:
			var n := parser.get_node_name()
			if n == "Anim":
				in_anim = true
				a_name = ""
				a_fw = 0
				a_fh = 0
				a_copy = ""
				a_durs = PackedInt32Array()
				a_marks = {}
				field = ""
			elif in_anim:
				field = "" if parser.is_empty() else n
		elif node_type == XMLParser.NODE_TEXT:
			if not in_anim or field == "":
				continue
			var txt := parser.get_node_data().strip_edges()
			if txt == "":
				continue
			match field:
				"Name":
					a_name = txt
				"FrameWidth":
					a_fw = txt.to_int()
				"FrameHeight":
					a_fh = txt.to_int()
				"Duration":
					a_durs.append(txt.to_int())
				"CopyOf":
					a_copy = txt
				"RushFrame":
					a_marks["rush_frame"] = txt.to_int()
				"HitFrame":
					a_marks["hit_frame"] = txt.to_int()
				"ReturnFrame":
					a_marks["return_frame"] = txt.to_int()
		elif node_type == XMLParser.NODE_ELEMENT_END:
			var n := parser.get_node_name()
			if n == "Anim" and in_anim:
				in_anim = false
				if a_name != "":
					raw[a_name] = {"frame_width": a_fw, "frame_height": a_fh, "durations": a_durs, "copy_of": a_copy}
					(raw[a_name] as Dictionary).merge(a_marks)
			field = ""
	# Resolve CopyOf, at most 8 levels deep to survive loops.
	var result: Dictionary = {}
	for anim_name: String in raw:
		var cur_name := anim_name
		var hops := 0
		var entry: Dictionary = raw[cur_name]
		while str(entry.get("copy_of", "")) != "" and hops < 8:
			var target: String = str(entry["copy_of"])
			if not raw.has(target):
				break
			cur_name = target
			entry = raw[target]
			hops += 1
		if str(entry.get("copy_of", "")) != "":
			continue   # broken or circular reference
		result[anim_name] = {
			"frame_width": int(entry["frame_width"]),
			"frame_height": int(entry["frame_height"]),
			"durations": entry["durations"],
			"source": cur_name,
			"rush_frame": int(entry.get("rush_frame", -1)),
			"hit_frame": int(entry.get("hit_frame", -1)),
			"return_frame": int(entry.get("return_frame", -1)),
		}
	return result


# --- Real art ---

func _load_real(sprite_dir: String) -> SpriteSet:
	var base := sprite_dir.trim_suffix("/")
	var info := parse_anim_data(base + "/AnimData.xml")
	if info.is_empty():
		return null
	var sset := SpriteSet.new()
	sset.sprite_dir = base
	sset.foot_offset = PMD_FOOT_OFFSET
	var form := base.get_file()
	var sizing: Vector2 = ARENA_BODY_SIZING.get(form, Vector2(1.0, 0.0))
	sset.arena_draw_scale = sizing.x
	sset.arena_width_scale = float(ARENA_WIDTH_SCALES.get(form, 1.0))
	sset.arena_standing_height = sizing.y
	if _silhouettes.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SILHOUETTE_PATH))
		if data is Dictionary:
			_silhouettes = data
	var silhouette: Array = _silhouettes.get(form, [])
	if silhouette.size() == 3:
		sset.arena_silhouette = Vector3(float(silhouette[0]), float(silhouette[1]), float(silhouette[2]))
	for anim_name: String in ANIM_NAMES:
		var candidates: Array = []
		for file_name: String in ANIM_FILES[anim_name]:
			if info.has(file_name):
				var entry: Dictionary = info[file_name]
				var png := "%s/%s-Anim.png" % [base, str(entry["source"])]
				if ResourceLoader.exists(png):
					candidates.append(entry)
		if candidates.is_empty():
			return null
		if anim_name == "idle":
			for entry in candidates:
				var anim := SpriteSet.build_real_anim(base, anim_name, entry)
				if anim != null:
					sset.anims[anim_name] = anim
					break
			if not sset.anims.has("idle"):
				return null
		else:
			sset.lazy_anims[anim_name] = candidates
	return sset


# --- Placeholders ---

# A round body with eyes, nose and tail that shows its facing, steps, lunges, flinches and faints. Generated once per colour.
func get_placeholder(color: Color) -> SpriteSet:
	var key := color.to_html()
	if _placeholder_cache.has(key):
		return _placeholder_cache[key]
	var sset := SpriteSet.new()
	sset.is_placeholder = true
	sset.color = color
	sset.foot_offset = Vector2(0, 4)
	# Per frame: bob (vertical), lean (along the facing), squash, feet (step phase), flash, eyes (0 open, 1 closed, 2 crossed).
	var specs := {
		"idle": [
			{"t": 0.45}, {"t": 0.45, "bob": -1},
		],
		"walk": [
			{"t": 0.12, "feet": 1}, {"t": 0.12, "bob": -1}, {"t": 0.12, "feet": -1}, {"t": 0.12, "bob": -1},
		],
		"attack": [
			{"t": 0.08, "lean": -2, "squash": 0.9}, {"t": 0.06, "lean": 3}, {"t": 0.10, "lean": 5, "squash": 1.08},
			{"t": 0.08, "lean": 2}, {"t": 0.10},
		],
		"hurt": [
			{"t": 0.08, "lean": -3, "flash": true, "eyes": 1}, {"t": 0.10, "lean": -2, "eyes": 1}, {"t": 0.12, "lean": -1},
		],
		"faint": [
			{"t": 0.10, "squash": 0.85, "eyes": 2}, {"t": 0.10, "squash": 0.65, "eyes": 2, "dim": 0.15},
			{"t": 0.12, "squash": 0.5, "eyes": 2, "dim": 0.25}, {"t": 0.30, "squash": 0.38, "eyes": 2, "dim": 0.35},
		],
	}
	for anim_name: String in ANIM_NAMES:
		var frames_spec: Array = specs[anim_name]
		sset.anims[anim_name] = _build_placeholder_anim(anim_name, frames_spec, color)
	_placeholder_cache[key] = sset
	return sset


func _build_placeholder_anim(anim_name: String, frames_spec: Array, color: Color) -> SpriteAnim:
	var fs := PLACEHOLDER_FRAME
	var count := frames_spec.size()
	var img := Image.create_empty(fs * count, fs * DIR_COUNT, false, Image.FORMAT_RGBA8)
	var secs := PackedFloat32Array()
	for i in count:
		var spec: Dictionary = frames_spec[i]
		secs.append(float(spec.get("t", 0.1)))
		for dir in DIR_COUNT:
			_draw_placeholder_frame(img, Vector2i(i * fs, dir * fs), dir, spec, color)
	var tex := ImageTexture.create_from_image(img)
	var anim := SpriteAnim.new()
	anim.name = anim_name
	anim.frame_size = Vector2i(fs, fs)
	anim.frame_count = count
	anim.loop = bool(LOOPING[anim_name])
	anim.set_durations(secs)
	anim.dir_count = DIR_COUNT
	for dir in DIR_COUNT:
		var row_frames: Array = []
		for i in count:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(i * fs, dir * fs, fs, fs)
			row_frames.append(at)
		anim.frames.append(row_frames)
	return anim


func _draw_placeholder_frame(img: Image, origin: Vector2i, dir: int, spec: Dictionary, color: Color) -> void:
	var dv := dir_vector(dir)
	var perp := Vector2(-dv.y, dv.x)
	# Top-down perspective: compress vertical offsets.
	var dv_flat := Vector2(dv.x, dv.y * 0.6)
	var bob: float = float(spec.get("bob", 0))
	var lean: float = float(spec.get("lean", 0))
	var squash: float = float(spec.get("squash", 1.0))
	var feet: float = float(spec.get("feet", 0))
	var flash: bool = bool(spec.get("flash", false))
	var eyes: int = int(spec.get("eyes", 0))
	var dim: float = float(spec.get("dim", 0.0))
	var ox := float(origin.x)
	var oy := float(origin.y)
	var rx := 9.0
	var ry := 8.0 * squash
	# Feet 4 px below the frame centre, as in the PMD sheets.
	var foot := Vector2(ox + 16.0, oy + 20.0) + dv_flat * lean
	var center := foot + Vector2(0, -ry + bob)
	var body := color.darkened(dim)
	var outline := color.darkened(0.6)
	var light := color.lightened(0.4)
	if flash:
		body = Color(1, 1, 1)
		light = Color(1, 1, 1)
	# Feet alternate along the facing.
	if squash > 0.7:
		for s in [-1.0, 1.0]:
			var fp: Vector2 = foot + perp * (4.5 * s) + dv_flat * (feet * s * 1.5) + Vector2(0, -1)
			_fill_ellipse(img, fp, 2.6, 1.8, outline)
	# The tail goes first so the body covers it.
	var tail := center - dv_flat * (rx - 1.0) + Vector2(0, -2)
	_fill_ellipse(img, tail, 3.4, 3.0, outline)
	_fill_ellipse(img, tail, 2.4, 2.0, body.darkened(0.15))
	_fill_ellipse(img, center, rx + 1.0, ry + 1.0, outline)
	_fill_ellipse(img, center, rx, ry, body)
	_fill_ellipse(img, center + Vector2(-3, -3) * squash, 2.6, 1.8 * squash, light)
	# Eyes only when facing the viewer.
	var facing_viewer := dv.y > -0.1
	if facing_viewer:
		var face := center + Vector2(dv.x * 4.0, dv.y * 2.0 * squash + 0.5)
		var spread := 3.2 * (0.45 + 0.55 * absf(dv.y))
		for s in [-1.0, 1.0]:
			var e: Vector2 = face + Vector2(spread * s, -1.0 * squash)
			# The far eye is hidden in side views.
			if absf(dv.x) > 0.9 and s * dv.x < 0.0:
				continue
			_draw_eye(img, e, eyes, outline)
		# Nose and mouth.
		var nose := center + Vector2(dv.x * (rx - 1.5), dv.y * (ry * 0.55) + 1.5 * squash)
		_fill_ellipse(img, nose, 1.4, 1.0, outline)
	else:
		var stripe := center + Vector2(-dv.x * 2.0, 1.0)
		_fill_ellipse(img, stripe, 3.0, 1.6 * squash, body.darkened(0.25))
		# Facing away: two ear tips show the direction.
		var tip := center + Vector2(dv.x * (rx - 1.0), -ry * 0.8)
		_fill_ellipse(img, tip, 1.6, 1.6, outline)


func _draw_eye(img: Image, p: Vector2, mode: int, ink: Color) -> void:
	var x := roundi(p.x)
	var y := roundi(p.y)
	match mode:
		0:
			_fill_ellipse(img, p, 1.3, 1.6, ink)
			_set_px(img, x, y - 1, Color(1, 1, 1))
		1:
			img.fill_rect(Rect2i(x - 1, y, 3, 1), ink)
		_:
			for d in [-1, 0, 1]:
				_set_px(img, x + d, y + d, ink)
				_set_px(img, x + d, y - d, ink)


func _set_px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


# Row by row; Image.fill_rect clips to the image.
func _fill_ellipse(img: Image, c: Vector2, rx: float, ry: float, col: Color) -> void:
	if rx <= 0.0 or ry <= 0.0:
		return
	var y0 := floori(c.y - ry)
	var y1 := ceili(c.y + ry)
	for y in range(y0, y1 + 1):
		var dy: float = (float(y) + 0.5 - c.y) / ry
		if absf(dy) > 1.0:
			continue
		var half: float = rx * sqrt(1.0 - dy * dy)
		var x0 := roundi(c.x - half)
		var x1 := roundi(c.x + half)
		if x1 <= x0:
			continue
		img.fill_rect(Rect2i(x0, y, x1 - x0, 1), col)
