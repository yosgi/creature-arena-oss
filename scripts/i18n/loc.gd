extends RefCounted

# 本地化：静态 API，不依赖 autoload，可在 headless 测试中直接使用。
# 词表 data/i18n/<area>.json：{"en": {key: text}, "zh_CN": {key: text}}；占位符写作 {name}。
# 语言只影响本地呈现，不进入战斗结算、随机种子或房间协议。

const LOCALES: Array[String] = ["en", "zh_CN"]
# 设置界面语言按钮的顺序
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
# 开发版缺 key 时告警；测试可关闭以断言零输出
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


# 任意系统 / 浏览器语言代码 → 支持的语言；中文（含繁体与地区变体）落到 zh_CN，其余落到英文。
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


# 覆盖中英文的字体；字体资源缺失时退回引擎默认字体
static func font() -> Font:
	if _font == null:
		if ResourceLoader.exists(FONT_PATH):
			_font = load(FONT_PATH) as Font
		if _font == null:
			_font = ThemeDB.fallback_font
	return _font


# 测试 / 热重载用：重新读取词表。
# 注意：经 preload 常量调用 Loc.reload() 会命中 GDScript 资源自身的 reload()（重新编译脚本并重置静态变量），
# 不会走到这里；请改用 Loc.reload_tables()。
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
		var data: Dictionary = json.data
		for loc in LOCALES:
			var part: Variant = data.get(loc, {})
			if part is Dictionary:
				(_tables[loc] as Dictionary).merge(part, true)


# ---------------------------------------------------------------- 便捷查询（稳定 id → 文案）
# 服务端 / 核心只发 id 与错误码；界面一律经这些函数取文案，不拼接英文片段。

# 宝可梦名称：pokemon.<creature_id>.stage<n>；缺阶段时回退阶段 1
static func pokemon_name(creature_id: String, stage: int = 1) -> String:
	var key := "pokemon.%s.stage%d" % [creature_id, maxi(1, stage)]
	if not has_key(key):
		key = "pokemon.%s.stage1" % creature_id
	return t(key)


# 招式可以按形态命名；无专属名称时使用基础招式。
static func move_name(move_id: String) -> String:
	var form_key := "move." + move_id
	return t(form_key) if has_key(form_key) else t("move." + base_move_id(move_id))


# 派生招式 id → 基础招式 id（"canon_thunderbolt@raichu" → "canon_thunderbolt"）；普通 id 原样返回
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


# 出牌拒绝原因；未知原因显示通用文案，不直出 key
static func reject_text(reason: String) -> String:
	var key := "reject." + reason
	return t(key) if has_key(key) else t("reject.unknown")


# 错误码说明 / 标题；未知错误码显示通用文案
static func error_text(code: String) -> String:
	var key := "error." + code
	return t(key) if has_key(key) and has_key(key + ".title") else t("error.unknown")


static func error_title(code: String) -> String:
	var key := "error.%s.title" % code
	return t(key) if has_key(key) else t("error.unknown.title")


# 语言选项的显示名（各自用本语言书写）
static func language_name(code: String) -> String:
	return t("settings.lang." + normalize(code))


static func listener_count() -> int:
	return _listeners.size()
