extends RefCounted

# Characters the font of the game does not have, drawn as images elsewhere (the browser) and added as a fallback font.
# The font contains only the characters of the game's own texts, but players choose their own names.

const Loc := preload("res://scripts/i18n/loc.gd")
const SIZE := 48              # pixels per em of the images
const MAX_GLYPHS := 64        # of one session; more stay invisible

static var _drawn: FontFile = null
static var _count := 0
static var _asked: Dictionary = {}


# The characters of a text to draw. Each is reported once.
static func missing(text: String) -> String:
	var out := ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code > 32 and not _asked.has(code) and not Loc.font().has_char(code):
			_asked[code] = true
			out += text[i]
	return out


# glyphs: [{char, width, png}], each image SIZE wide per em, 1.4 * SIZE high with the baseline at 1.1 * SIZE.
static func add(glyphs: Variant) -> void:
	if not (glyphs is Array):
		return
	var cache := Vector2i(SIZE, 0)
	for glyph in glyphs:
		var image := Image.new()
		if _count >= MAX_GLYPHS or not (glyph is Dictionary) or str(glyph.get("char", "")).is_empty():
			continue
		if image.load_png_from_buffer(Marshalls.base64_to_raw(str(glyph.get("png", "")))) != OK or image.get_width() > SIZE * 3:
			continue
		if _drawn == null:
			_drawn = FontFile.new()
			_drawn.fixed_size = SIZE
			_drawn.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
			_drawn.set_cache_ascent(0, SIZE, SIZE * 1.1)
			_drawn.set_cache_descent(0, SIZE, SIZE * 0.3)
			var fallbacks := Loc.font().fallbacks
			fallbacks.append(_drawn)
			Loc.font().fallbacks = fallbacks
		image.convert(Image.FORMAT_LA8)
		var code := str(glyph["char"]).unicode_at(0)
		var area := Vector2(image.get_size())
		_drawn.set_texture_image(0, cache, _count, image)
		_drawn.set_glyph_texture_idx(0, cache, code, _count)
		_drawn.set_glyph_uv_rect(0, cache, code, Rect2(Vector2.ZERO, area))
		_drawn.set_glyph_size(0, cache, code, area)
		_drawn.set_glyph_offset(0, cache, code, Vector2(0.0, -SIZE * 1.1))
		_drawn.set_glyph_advance(0, SIZE, code, Vector2(float(glyph.get("width", SIZE)), 0.0))
		_count += 1
