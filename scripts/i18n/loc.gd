extends RefCounted

# Localization as a static API without an autoload, so headless tests can use it directly.
# Tables: data/i18n/<area>.json = {"en": {key: text}, "zh_CN": {key: text}}, with {name} placeholders. Community packs carry
# the same structure in their "text" section; they can add keys but not replace existing ones.
# The language only affects local presentation, never battle results, random seeds or the room protocol.

const CommunityPacks := preload("res://scripts/content/community_packs.gd")
const LOCALES: Array[String] = ["en", "zh_CN"]
# Order of the language buttons in settings.
const LOCALES_ORDER_FOR_UI: Array[String] = ["zh_CN", "en"]
const FALLBACK := "en"
const AREAS: Array[String] = ["common", "content", "app", "battle", "progress", "pokedex", "moves", "adventure_moves", "identity_a", "identity_b", "identity_c", "identity_d", "identity_e1", "identity_e2", "identity_e3", "identity_e4", "identity_johto", "hoenn", "chapter1", "chapter2", "chapter3", "chapter4", "chapter5", "partner"]
const TABLE_DIR := "res://data/i18n/"
const FONT_PATH := "res://assets/fonts/NotoSansSC-Subset.otf"

static var _locale := FALLBACK
static var _tables: Dictionary = {}          # locale -> {key: text}
static var _loaded := false
static var _listeners: Array[Callable] = []
static var _warned: Dictionary = {}
static var _font: Font = null
# Warns about missing keys in debug builds; tests that require silent output turn it off.
static var warn_missing := OS.is_debug_build()


static func t(key: String, params: Dictionary = {}) -> String:
	_ensure_loaded()
	var text := ""
	var cur: Dictionary = _tables.get(_locale, {})
	if cur.has(key):
		text = str(cur[key])
	else:
		var fb: Dictionary = _tables.get(FALLBACK, {})
		if warn_missing and not _warned.has(key):
			_warned[key] = true
			push_warning("Loc: missing key '%s' for locale %s" % [key, _locale])
		text = str(fb[key]) if fb.has(key) else key
	for p in params:
		text = text.replace("{%s}" % str(p), str(params[p]))
	return text


static func has_key(key: String) -> bool:
	_ensure_loaded()
	return (_tables.get(FALLBACK, {}) as Dictionary).has(key)


static func get_locale() -> String:
	return _locale


static func set_locale(code: String) -> void:
	var next := normalize(code)
	if next == _locale:
		return
	_locale = next
	for cb in _listeners.duplicate():
		if cb.is_valid():
			cb.call(_locale)


# Any system or browser language code -> a supported locale. All Chinese variants map to zh_CN, the rest to en.
static func normalize(code: String) -> String:
	var c := code.strip_edges().replace("-", "_").to_lower()
	if c.begins_with("zh"):
		return "zh_CN"
	return FALLBACK


static func subscribe(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func unsubscribe(cb: Callable) -> void:
	_listeners.erase(cb)


# Font covering Chinese and English, or the engine default if the resource is missing.
static func font() -> Font:
	if _font == null:
		if ResourceLoader.exists(FONT_PATH):
			_font = load(FONT_PATH) as Font
		if _font == null:
			_font = ThemeDB.fallback_font
	return _font


# Reloads the tables. Do not call Loc.reload() through a preload constant: that hits GDScript's own reload(), which
# recompiles the script and resets its statics. Use Loc.reload_tables() instead.
static func reload() -> void:
	reload_tables()


static func reload_tables() -> void:
	_loaded = false
	_tables.clear()
	_warned.clear()
	_ensure_loaded()


static func table(locale: String) -> Dictionary:
	_ensure_loaded()
	return _tables.get(locale, {})


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for loc in LOCALES:
		_tables[loc] = {}
	for area in AREAS:
		var text := FileAccess.get_file_as_string(TABLE_DIR + area + ".json")
		if text.is_empty():
			continue
		var json := JSON.new()
		if json.parse(text) != OK or not (json.data is Dictionary):
			push_warning("Loc: cannot parse %s.json" % area)
			continue
		_merge_tables(json.data, true)
	for pack in CommunityPacks.read_all():
		_merge_tables(pack.get("text", {}), false)


static func _merge_tables(data: Dictionary, overwrite: bool) -> void:
	for loc in LOCALES:
		var part: Variant = data.get(loc, {})
		if part is Dictionary:
			(_tables[loc] as Dictionary).merge(part, overwrite)


# ---------------------------------------------------------------- lookups by stable id
# The server and core only send ids and error codes; the UI gets all text here and never joins sentence fragments.

# Creature name pokemon.<creature_id>.stage<n>; falls back to stage 1.
static func pokemon_name(creature_id: String, stage: int = 1) -> String:
	var key := "pokemon.%s.stage%d" % [creature_id, maxi(1, stage)]
	if not has_key(key):
		key = "pokemon.%s.stage1" % creature_id
	return t(key)


# A move may have a name per form, otherwise the base move's name is used.
static func move_name(move_id: String) -> String:
	var form_key := "move." + move_id
	return t(form_key) if has_key(form_key) else t("move." + base_move_id(move_id))


# Derived move id -> base id ("canon_thunderbolt@raichu" -> "canon_thunderbolt"); other ids are returned as is.
static func base_move_id(move_id: String) -> String:
	var cut := move_id.find("@")
	return move_id.substr(0, cut) if cut > 0 else move_id


static func card_name(def_id: String) -> String:
	return t("card." + def_id)


static func card_desc(def_id: String) -> String:
	return t("card.%s.desc" % def_id)


static func role_name(role: String) -> String:
	return t("role." + role)


static func status_name(status_id: String) -> String:
	return t("status." + status_id)


static func terrain_name(terrain_id: String) -> String:
	return t("terrain." + terrain_id)


# Why a card was rejected; an unknown reason shows a generic text, never the raw key.
static func reject_text(reason: String) -> String:
	var key := "reject." + reason
	return t(key) if has_key(key) else t("reject.unknown")


# Text and title of an error code; an unknown code shows a generic text.
static func error_text(code: String) -> String:
	var key := "error." + code
	return t(key) if has_key(key) and has_key(key + ".title") else t("error.unknown")


static func error_title(code: String) -> String:
	var key := "error.%s.title" % code
	return t(key) if has_key(key) else t("error.unknown.title")


# Name of a language, written in that language.
static func language_name(code: String) -> String:
	return t("settings.lang." + normalize(code))


static func listener_count() -> int:
	return _listeners.size()
