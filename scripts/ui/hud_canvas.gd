extends Control

# Drawing helpers of the battle HUD: text that wraps and shrinks to fit, card icons, balls and creature portraits.
# battle_hud.gd inherits these through hud_model.gd. Of the battle it reads only the config.
#
# Sizes are checked in physical pixels: text wraps, then shrinks to MIN_FONT_PX, then gets an ellipsis.

const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const MIN_FONT_PX := 10       # smallest text, in physical pixels
const BAR_BG := Color("0c1b1f")
const WHITE := Color("f7eed9")
const MUTED := Color("c9cbb9")
const DIM := Color("7d8b96")
const GOLD := Color("f2cf70")
const BALL_RED := Color("e8463c")

var _cost_inset := 0.0           # room for a button name at the top left of a card
var charge_color := BALL_RED     # the filled part of a ball that is still charging

var sim = null                # duck-typed BattleSim

var _font: Font
var _phys := 1.0                        # local pixels to physical pixels
var _arena_view = null
var _avatar_cache: Dictionary = {}       # "creature:stage" -> Texture2D or null
var _avatar_crop: Dictionary = {}        # "creature:stage" -> opaque area, or an empty rect when the pixels cannot be read

var _min_font_px := 9999
var _overflow_count := 0
var _ellipsis_count := 0
var _ellipsized: Array[String] = []     # texts shortened recently
var _level_shape := PackedVector2Array()   # reused by _draw_ball_charge


# --- Text layout ---

func _min_local_px() -> int:
	return ceili(float(MIN_FONT_PX) / _phys - 0.001)


func _note_px(px: int) -> void:
	_min_font_px = mini(_min_font_px, roundi(float(px) * _phys))


# Whether one line fits without an ellipsis at the minimum size.
func _fits_line(value: String, max_width: float) -> bool:
	return _font.get_string_size(BattleText.shown(_font, value), HORIZONTAL_ALIGNMENT_LEFT, -1, _min_local_px()).x <= max_width


# align: 0 left, 1 centre, 2 right. Shrinks to fit max_width down to MIN_FONT_PX, then adds an ellipsis.
# Returns the width drawn.
func _text(value: String, at: Vector2, font_size: float, color: Color, align: int = 0, max_width: float = -1.0) -> float:
	return _text_impl(value, at, font_size, color, align, max_width, 0)


# Centred with a dark outline, for numbers on HP bars.
func _text_outlined(value: String, at: Vector2, font_size: float, color: Color, max_width: float) -> float:
	return _text_impl(value, at, font_size, color, 1, max_width, maxi(1, roundi(font_size * 0.1)))


func _text_impl(raw: String, at: Vector2, font_size: float, color: Color, align: int, max_width: float, outline: int) -> float:
	if raw == "":
		return 0.0
	# Fonts without the arrow glyph measure a placeholder, and draw_text adds a vector arrow.
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var width: float = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var shown := value
	if max_width > 0.0 and width > max_width:
		px = maxi(floor_px, int(floor(float(px) * max_width / width)))
		width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if width > max_width:
			shown = _ellipsize(value, px, max_width)
			width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
	if max_width > 0.0 and width > max_width + 0.5:
		_overflow_count += 1
	var x: float = at.x
	if align == 1:
		x -= width * 0.5
	elif align == 2:
		x -= width
	_note_px(px)
	BattleText.draw_text(self, _font, Vector2(x, at.y), shown, px, color, arrows, outline, Color(0.04, 0.06, 0.08, 0.9))
	return width


func _note_ellipsis(value: String) -> void:
	_ellipsis_count += 1
	if _ellipsized.size() < 16 and not _ellipsized.has(value):
		_ellipsized.append(value)


func _ellipsize(value: String, px: int, max_width: float) -> String:
	var n := value.length()
	while n > 1:
		n -= 1
		var cand := value.substr(0, n).strip_edges() + "…"
		if _font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			return cand
	return "…"


# At most two lines within [top, top + box_h]: wrap first (at spaces, or per character in Chinese), then shrink, then add
# an ellipsis. align 1 centres on x, 0 starts at x.
func _text_box(raw: String, x: float, top: float, box_h: float, font_size: float, color: Color, max_width: float, align: int = 1) -> void:
	if raw == "":
		return
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var lines: Array[String] = [value]
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_width:
		lines = _wrap_two(value, px, max_width)
	# The box height also limits the size of two lines.
	var line_h_k := 1.15
	if lines.size() > 1:
		px = maxi(floor_px, mini(px, int(floor(box_h / (2.0 * line_h_k)))))
		lines = _wrap_two(value, px, max_width)
	var widest := 0.0
	for ln in lines:
		widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	while widest > max_width and px > floor_px:
		px -= 1
		lines = _wrap_two(value, px, max_width) if lines.size() > 1 else lines
		widest = 0.0
		for ln in lines:
			widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var n := lines.size()
	var lh: float = float(px) * line_h_k
	var block_h: float = lh * float(n)
	var y0: float = top + (box_h - block_h) * 0.5 + float(px) * 0.9
	for i in n:
		var ln: String = lines[i]
		var wln := _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if wln > max_width:
			ln = _ellipsize(ln, px, max_width)
			wln = _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
		if wln > max_width + 0.5:
			_overflow_count += 1
		var lx: float = x - wln * 0.5 if align == 1 else x
		_note_px(px)
		BattleText.draw_text(self, _font, Vector2(lx, y0 + lh * float(i)), ln, px, color, arrows)


# Breaks at the space nearest the middle that lets the first line fit. Without spaces it fills the first line.
func _wrap_two(value: String, px: int, max_width: float) -> Array[String]:
	var out: Array[String] = []
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
		out.append(value)
		return out
	var words := value.split(" ", false)
	if words.size() >= 2:
		var best_i := -1
		for i in range(1, words.size()):
			var first := " ".join(words.slice(0, i))
			if _font.get_string_size(first, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
				best_i = i
		if best_i < 0:
			best_i = 1
		out.append(" ".join(words.slice(0, best_i)))
		out.append(" ".join(words.slice(best_i)))
		return out
	var n := value.length()
	var cut := int(n / 2.0)
	for i in range(n - 1, 0, -1):
		if _font.get_string_size(value.substr(0, i), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			cut = i
			break
	# Keep the lines balanced, so the second is not left with one or two characters.
	cut = maxi(cut, 1)
	if n - cut < cut and float(n - cut) < float(cut) * 0.5:
		cut = maxi(1, int((n + 1) / 2.0))
	out.append(value.substr(0, cut))
	out.append(value.substr(cut))
	return out


# --- Icons ---

# One ball icon per cost, or "ball xN" when they do not fit.
# One ball per point, filled as far as `energy` (balls and progress of the next) pays for it, and "1/2" beside
# costs above one. Without room for all balls only the text remains.
func _draw_cost(left_center: Vector2, cost: int, s: float, a: float, max_w: float = 9999.0, energy: float = 9999.0) -> void:
	if cost <= 0:
		return
	var count := ""
	if cost > 1 and energy < 9999.0:
		count = _cost_text(cost, energy)
	if float(cost) * 18.0 * s > max_w:
		_draw_ball_charge(left_center, 8.0 * s, clampf(energy / float(cost), 0.0, 1.0), a, false)
		_text(count if count != "" else Loc.t("battle.card.cost_n", {"n": cost}), Vector2(left_center.x + 11.0 * s, left_center.y + 7.0 * s), 18.0 * s, Color(WHITE, a), 0, max_w - 14.0 * s)
		return
	for i in cost:
		_draw_ball_charge(left_center + Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, clampf(energy - float(i), 0.0, 1.0), a, false)
	var left := float(cost) * 18.0 * s - 6.0 * s
	if count != "" and max_w - left > 24.0 * s:
		_text(count, Vector2(left_center.x + left, left_center.y + 7.0 * s), 18.0 * s, Color(WHITE, a), 0, max_w - left)


# Whole balls paid and needed: "1/2".
func _cost_text(cost: int, energy: float) -> String:
	return "%d/%d" % [mini(cost, floori(energy)), cost]


# From right to left, for the ultimate's card. Returns the width used.
func _draw_cost_right(right_center: Vector2, cost: int, s: float, a: float) -> float:
	if cost <= 0:
		return 0.0
	for i in cost:
		_draw_ball(right_center - Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)
	return float(cost) * 18.0 * s


# A ball that charges: grey while empty, filled from the bottom, and the whole ball only when it is full.
func _draw_ball_charge(c: Vector2, r: float, level: float, a: float, flash: bool) -> void:
	if level >= 1.0:
		_draw_ball(c, r, a, flash)
		return
	_draw_ball(c, r, 0.0, false)
	if level <= 0.02:
		return
	if _level_shape.is_empty():
		_level_shape.resize(20)
	# The part of the circle below the surface, which rises with the level.
	var inner := r * 0.88
	# It stays visibly below the rim until the ball is full.
	var half := acos(clampf(1.0 - 1.8 * level, -1.0, 1.0))
	for i in _level_shape.size():
		var angle := PI * 0.5 - half + 2.0 * half * float(i) / float(_level_shape.size() - 1)
		_level_shape[i] = c + Vector2(cos(angle), sin(angle)) * inner
	draw_colored_polygon(_level_shape, Color(charge_color, 0.9 * a))
	draw_line(_level_shape[0], _level_shape[_level_shape.size() - 1], Color(charge_color.lightened(0.55), a), maxf(1.0, r * 0.13))


func _draw_ball(c: Vector2, r: float, fill: float, flash: bool) -> void:
	if fill <= 0.0:
		draw_circle(c, r, BAR_BG)
		draw_arc(c, r, 0.0, TAU, 24, Color(DIM, 0.9), maxf(1.0, r * 0.12), true)
		return
	var a := fill
	var rr := r * (1.15 if flash else 1.0)
	draw_circle(c, rr, Color(WHITE, a))
	var top := PackedVector2Array()
	var n := 12
	for k in n + 1:
		var ang := PI + PI * float(k) / float(n)
		top.append(c + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(top, Color(BALL_RED, a))
	draw_line(c - Vector2(rr, 0), c + Vector2(rr, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, rr * 0.2))
	draw_circle(c, rr * 0.32, Color(0.08, 0.08, 0.1, a))
	draw_circle(c, rr * 0.18, Color(WHITE, a))
	if flash:
		draw_arc(c, rr + 3.0, 0.0, TAU, 24, GOLD, 2.0, true)


func _draw_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
	match kind:
		"swap":
			draw_arc(c, r * 0.8, PI * 1.1, PI * 1.9, 12, col, r * 0.2, true)
			draw_arc(c, r * 0.8, PI * 0.1, PI * 0.9, 12, col, r * 0.2, true)
			var t1 := c + Vector2(cos(PI * 1.9), sin(PI * 1.9)) * r * 0.8
			var t2 := c + Vector2(cos(PI * 0.9), sin(PI * 0.9)) * r * 0.8
			draw_colored_polygon(PackedVector2Array([t1 + Vector2(-r * 0.3, -r * 0.15), t1 + Vector2(r * 0.25, -r * 0.25), t1 + Vector2(0, r * 0.3)]), col)
			draw_colored_polygon(PackedVector2Array([t2 + Vector2(r * 0.3, r * 0.15), t2 + Vector2(-r * 0.25, r * 0.25), t2 + Vector2(0, -r * 0.3)]), col)
		"shield":
			var pts := PackedVector2Array([c + Vector2(-r * 0.8, -r * 0.8), c + Vector2(r * 0.8, -r * 0.8), c + Vector2(r * 0.8, 0.0), c + Vector2(0.0, r), c + Vector2(-r * 0.8, 0.0)])
			draw_colored_polygon(pts, Color(col, col.a * 0.35))
			pts.append(pts[0])
			draw_polyline(pts, col, r * 0.14, true)
		"partner":
			# Two heads side by side and a plus sign.
			draw_circle(c + Vector2(-r * 0.32, -r * 0.25), r * 0.36, Color(col, col.a * 0.45))
			draw_circle(c + Vector2(r * 0.25, -r * 0.3), r * 0.4, col)
			draw_arc(c + Vector2(r * 0.25, r * 0.75), r * 0.62, PI, TAU, 12, col, r * 0.2, true)
			draw_line(c + Vector2(-r * 0.95, r * 0.55), c + Vector2(-r * 0.45, r * 0.55), col, r * 0.16)
			draw_line(c + Vector2(-r * 0.7, r * 0.3), c + Vector2(-r * 0.7, r * 0.8), col, r * 0.16)
		"evolve":
			# Up arrow with a star.
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.6, -r * 0.25), c + Vector2(r * 0.22, -r * 0.25),
				c + Vector2(r * 0.22, r * 0.8), c + Vector2(-r * 0.22, r * 0.8), c + Vector2(-r * 0.22, -r * 0.25), c + Vector2(-r * 0.6, -r * 0.25)]), col)
			var star := PackedVector2Array()
			var sc := c + Vector2(r * 0.72, r * 0.45)
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				star.append(sc + Vector2(cos(ang), sin(ang)) * (r * 0.32 if k % 2 == 0 else r * 0.14))
			draw_colored_polygon(star, Color(WHITE, col.a))
		"signature":
			var star2 := PackedVector2Array()
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				var rad := r if k % 2 == 0 else r * 0.45
				star2.append(c + Vector2(cos(ang), sin(ang)) * rad)
			draw_colored_polygon(star2, col)


func _draw_stars(center_first: Vector2, stage: int, p_max: int, r: float) -> void:
	for i in p_max:
		var c := center_first + Vector2(float(i) * r * 2.4, 0.0)
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + PI * float(k) / 5.0
			var rad := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		if i < stage:
			draw_colored_polygon(pts, GOLD)
		else:
			pts.append(pts[0])
			draw_polyline(pts, Color(DIM, 0.9), maxf(1.0, r * 0.18), true)


# --- Portraits ---

# Cropped from the first idle frame facing down. Without a sprite library it is a dot in the placeholder colour.
func _draw_avatar(c: Vector2, r: float, creature_id: String, stage: int, ring: Color, dim: bool, alpha: float = 1.0) -> void:
	draw_circle(c, r, Color(0.07, 0.1, 0.13, alpha))
	var tex := _avatar_tex(creature_id, stage)
	var mod := Color(1, 1, 1, alpha * (0.4 if dim else 1.0))
	if tex != null:
		var src := _avatar_src(tex, "%s:%d" % [creature_id, stage])
		draw_texture_rect_region(tex, Rect2(c - Vector2(r, r) * 0.9, Vector2(r, r) * 1.8), src, mod)
	else:
		var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
		var col := Color.from_string(str(cr.get("placeholder_color", "c4ced5")), MUTED)
		draw_circle(c, r * 0.62, Color(col.darkened(0.5) if dim else col, alpha))
	draw_arc(c, r, 0.0, TAU, 28, ring, maxf(1.5, r * 0.12), true)


# Square around the opaque pixels, so small and large creatures both fill the circle. Without readable pixels it is the
# central 62% of the frame.
func _avatar_src(tex: Texture2D, key: String) -> Rect2:
	var ts: Vector2 = tex.get_size()
	var side_len: float = minf(ts.x, ts.y) * 0.62
	var fallback := Rect2((ts.x - side_len) * 0.5, (ts.y - side_len) * 0.5 - ts.y * 0.04, side_len, side_len)
	if _avatar_crop.has(key):
		var cached: Rect2 = _avatar_crop[key]
		return cached if cached.size.x > 0.0 else fallback
	var crop := Rect2()
	var img: Image = tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var used: Rect2i = img.get_used_rect()
		if used.size.x >= 4 and used.size.y >= 4:
			# Slightly larger than the longer side and moved up, because the head is the recognisable part.
			var side2: float = minf(maxf(float(used.size.x), float(used.size.y)) * 1.08, minf(ts.x, ts.y))
			var cx: float = float(used.position.x) + float(used.size.x) * 0.5
			var cy: float = float(used.position.y) + minf(float(used.size.y) * 0.5, side2 * 0.5)
			crop = Rect2(clampf(cx - side2 * 0.5, 0.0, ts.x - side2), clampf(cy - side2 * 0.5, 0.0, ts.y - side2), side2, side2)
	_avatar_crop[key] = crop
	return crop if crop.size.x > 0.0 else fallback


func _avatar_tex(creature_id: String, stage: int) -> Texture2D:
	var key := "%s:%d" % [creature_id, stage]
	if _avatar_cache.has(key):
		return _avatar_cache[key]
	var tex: Texture2D = null
	var lib = _arena_view.get("sprites") if _arena_view != null else null
	var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
	if lib != null and not cr.is_empty():
		var c2: Dictionary = cr
		var stages: Array = (cr.get("evolution", {}) as Dictionary).get("stages", [])
		if stage >= 2 and stage <= stages.size() and stages[stage - 1] is Dictionary:
			var sd: String = str((stages[stage - 1] as Dictionary).get("sprite_dir", ""))
			if sd != "":
				c2 = cr.duplicate()
				c2["sprite_dir"] = sd
		var sset = lib.get_for_creature(c2)
		if sset != null:
			var anim = sset.get_anim("idle")
			if anim != null:
				tex = anim.get_frame(0, 0.0, true)
	# Do not cache a miss while the sprite library is not available yet.
	if tex != null or _arena_view != null:
		_avatar_cache[key] = tex
	return tex


# --- Battle config ---

func _cfg() -> Dictionary:
	if sim == null:
		return {}
	var c = sim.get("config")
	if c is Dictionary:
		return c
	if c is Object and "data" in c:
		var d = c.data
		if d is Dictionary:
			return d
	return {}


func _cfg_section(name: String) -> Dictionary:
	var d = _cfg().get(name, {})
	return d if d is Dictionary else {}
