extends RefCounted

# Player settings of this device: language ("zh_CN" or "en"), sfx_volume (linear, 0..1) and muted.
# Stored as JSON in localStorage on the web and in user://settings.cfg on desktop.
# Without a saved language the first run uses the browser or system language: any Chinese variant gives zh_CN, anything else en.
# Settings affect presentation only and never enter network messages or battle seeds.
# Usage: store = SettingsStore.new(bridge); store.load_settings(); store.apply_locale()

const Loc := preload("res://scripts/i18n/loc.gd")

signal changed()

const STORAGE_KEY := "creature_arena.settings"
const DEFAULT_PATH := "user://settings.cfg"
const SECTION := "settings"
const DEFAULT_VOLUME := 0.7
const DEFAULT_MUSIC_VOLUME := 0.45

var bridge = null                # web_bridge.gd; null means desktop
var path := DEFAULT_PATH         # desktop settings file
var system_locale_override := "" # replaces OS.get_locale() in tests

var language := "en"
var sfx_volume := DEFAULT_VOLUME
var music_volume := DEFAULT_MUSIC_VOLUME
var muted := false
var preferred_difficulty := "normal"
var tutorial_steps := 0            # first-use tips: shield=1, evolve=2, ultimate=4
var language_was_detected := false   # the language was detected, not saved


func _init(p_bridge = null, p_path: String = DEFAULT_PATH) -> void:
	bridge = p_bridge
	path = p_path


func is_web() -> bool:
	return bridge != null and bridge.is_web()


# Missing fields use defaults; a missing language is detected.
func load_settings() -> void:
	var raw := _read_raw()
	var lang_raw: Variant = raw.get("language", "")
	var lang: String = str(lang_raw).strip_edges() if typeof(lang_raw) == TYPE_STRING else ""
	language_was_detected = lang == ""
	language = Loc.normalize(lang) if lang != "" else detect_language()
	# Damaged or hand-edited storage falls back field by field.
	var vol: Variant = raw.get("sfx_volume", DEFAULT_VOLUME)
	var vol_ok: bool = (typeof(vol) == TYPE_FLOAT or typeof(vol) == TYPE_INT) and is_finite(float(vol))
	sfx_volume = clampf(float(vol), 0.0, 1.0) if vol_ok else DEFAULT_VOLUME
	var music_vol: Variant = raw.get("music_volume", DEFAULT_MUSIC_VOLUME)
	var music_ok: bool = (typeof(music_vol) == TYPE_FLOAT or typeof(music_vol) == TYPE_INT) and is_finite(float(music_vol))
	music_volume = clampf(float(music_vol), 0.0, 1.0) if music_ok else DEFAULT_MUSIC_VOLUME
	var mute: Variant = raw.get("muted", false)
	muted = bool(mute) if typeof(mute) == TYPE_BOOL else false
	var difficulty: Variant = raw.get("preferred_difficulty", "normal")
	preferred_difficulty = str(difficulty) if str(difficulty) in ["easy", "normal", "hard"] else "normal"
	var steps: Variant = raw.get("tutorial_steps", 0)
	tutorial_steps = clampi(int(steps), 0, 7) if steps is int or steps is float else 0


# Browser language on the web, or the system language when the browser gives none.
func detect_language() -> String:
	var code := ""
	if is_web():
		code = str(bridge.get_browser_language())
	if code == "":
		code = system_locale_override if system_locale_override != "" else OS.get_locale()
	return Loc.normalize(code)


func apply_locale() -> void:
	Loc.set_locale(language)


func set_language(code: String) -> void:
	var next := Loc.normalize(code)
	language = next
	language_was_detected = false
	save_settings()
	Loc.set_locale(next)
	changed.emit()


func set_sfx_volume(linear: float) -> void:
	var v := clampf(linear, 0.0, 1.0)
	if is_equal_approx(v, sfx_volume):
		return
	sfx_volume = v
	save_settings()
	changed.emit()


func set_music_volume(linear: float) -> void:
	var v := clampf(linear, 0.0, 1.0)
	if is_equal_approx(v, music_volume):
		return
	music_volume = v
	save_settings()
	changed.emit()


func set_muted(on: bool) -> void:
	if on == muted:
		return
	muted = on
	save_settings()
	changed.emit()


func set_preferred_difficulty(value: String) -> void:
	if value not in ["easy", "normal", "hard"] or preferred_difficulty == value:
		return
	preferred_difficulty = value
	save_settings()
	changed.emit()


func mark_tutorial_step(bit: int) -> void:
	if bit not in [1, 2, 4] or (tutorial_steps & bit) != 0:
		return
	tutorial_steps |= bit
	save_settings()
	changed.emit()


func to_dict() -> Dictionary:
	return {"language": language, "sfx_volume": sfx_volume, "music_volume": music_volume, "muted": muted, "preferred_difficulty": preferred_difficulty, "tutorial_steps": tutorial_steps}


func save_settings() -> void:
	var d := to_dict()
	if is_web():
		bridge.local_set(STORAGE_KEY, JSON.stringify(d))
		return
	var cfg := ConfigFile.new()
	for k in d:
		cfg.set_value(SECTION, str(k), d[k])
	var err := cfg.save(path)
	if err != OK:
		push_warning("SettingsStore: cannot save %s (error %d)" % [path, err])


func _read_raw() -> Dictionary:
	if is_web():
		var text: String = str(bridge.local_get(STORAGE_KEY))
		if text.strip_edges() == "":
			return {}
		var json := JSON.new()
		if json.parse(text) != OK or not (json.data is Dictionary):
			return {}
		return json.data as Dictionary
	if not FileAccess.file_exists(path):
		return {}
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return {}
	var out := {}
	for k in ["language", "sfx_volume", "music_volume", "muted", "preferred_difficulty", "tutorial_steps"]:
		if cfg.has_section_key(SECTION, k):
			out[k] = cfg.get_value(SECTION, k)
	return out
