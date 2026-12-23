extends SceneTree

# 本地化词表与字体的 headless 测试：
# - 四个词表（common / content / app / battle）en 与 zh_CN 的 key 完全一致、无空值、占位符一致、跨表无重复 key。
# - battle_config 中每个宝可梦阶段（evolution.stages[].name_key）、move、card、role、status、terrain 都有 content 词条。
# - 所有错误码（AppErrors.CODES）有 error.<code> 与标题；所有拒绝原因（战斗契约 v2+v3 与客户端合成原因）有 reject.<reason>。
# - Loc：占位符替换、缺 key 回退英文、语言规范化、切换通知。
# - 字体：所有词表 zh_CN 文本（及英文文本）的每个字符都在 Noto Sans SC 子集里（源文件与 Loc.font() 都检查）。
# 运行：godot --headless --path . -s res://tests/app/test_i18n_tables.gd

const Loc := preload("res://scripts/i18n/loc.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")

const CONFIG_PATH := "res://data/battle_config.json"
# 战斗契约 v2 + v3 的出牌拒绝原因
const CORE_REJECT_REASONS: Array[String] = [
	"battle_over", "card_not_in_hand", "unknown_card", "insufficient_pokeballs", "invalid_target",
	"swap_in_progress", "no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown",
	"max_stage", "partner_active", "partner_cooldown",
]
# 客户端合成 / 协议层的拒绝原因（ack reason 与本地作废）
const CLIENT_REJECT_REASONS: Array[String] = [
	"timeout", "disconnected", "rate_limited", "not_playing", "paused", "stale_seq", "bad_message",
	"invalid_state", "opponent_left",
]
# net_protocol.md 中出现的全部错误码（HTTP / WS error / ack）与客户端本地码
const PROTOCOL_ERROR_CODES: Array[String] = [
	"version_mismatch", "rate_limited", "server_full", "invite_not_found", "room_full", "room_closed",
	"unauthorized", "room_not_found", "bad_message", "hello_timeout", "invalid_state", "opponent_left",
	"bad_request", "not_found", "not_playing", "paused", "stale_seq",
	"network_error", "connection_lost", "bad_response", "http_error", "session_replaced", "service_unavailable",
	"ticket_invalid", "server_draining", "server_update", "mode_unavailable",
]


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = false
	Loc.reload_tables()
	_test_tables_aligned()
	_test_config_coverage()
	_test_error_and_reject_coverage()
	_test_loc_api()
	_test_font_coverage()
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_i18n_tables: %d checks" % checks)
		quit(0)
	else:
		printerr("test_i18n_tables: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _read_json(path: String) -> Variant:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	return json.data


func _area(area: String) -> Dictionary:
	var data: Variant = _read_json(Loc.TABLE_DIR + area + ".json")
	return data as Dictionary if data is Dictionary else {}


static func _placeholders(text: String) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("\\{([a-z_]+)\\}")
	for m in re.search_all(text):
		var name := m.get_string(1)
		if not out.has(name):
			out.append(name)
	out.sort()
	return out


# ---------------------------------------------------------------- 词表结构

func _test_tables_aligned() -> void:
	var owner: Dictionary = {}    # key -> area（检测跨表重复）
	for area in Loc.AREAS:
		var data := _area(area)
		_check(data.has("en") and data.has("zh_CN") and data.size() == 2, "%s.json has exactly en and zh_CN" % area)
		var en: Dictionary = data.get("en", {})
		var zh: Dictionary = data.get("zh_CN", {})
		var en_keys: Array = en.keys()
		var zh_keys: Array = zh.keys()
		en_keys.sort()
		zh_keys.sort()
		_check(en_keys == zh_keys, "%s.json en / zh_CN keys identical (only en: %s, only zh: %s)" % [area, _diff(en_keys, zh_keys), _diff(zh_keys, en_keys)])
		for k in en_keys:
			var e: String = str(en.get(k, ""))
			var z: String = str(zh.get(k, ""))
			_check(e.strip_edges() != "" and z.strip_edges() != "", "%s: %s non-empty in both languages" % [area, k])
			_check(_placeholders(e) == _placeholders(z), "%s: %s placeholders match (%s vs %s)" % [area, k, _placeholders(e), _placeholders(z)])
			_check(not owner.has(k), "key %s defined only once (also in %s)" % [k, str(owner.get(k, ""))])
			owner[k] = area
	var common_n := (_area("common").get("en", {}) as Dictionary).size()
	var content_n := (_area("content").get("en", {}) as Dictionary).size()
	var app_n := (_area("app").get("en", {}) as Dictionary).size()
	var battle_n := (_area("battle").get("en", {}) as Dictionary).size()
	print("i18n keys: common=%d content=%d app=%d battle=%d" % [common_n, content_n, app_n, battle_n])


static func _diff(a: Array, b: Array) -> Array:
	var out: Array = []
	for x in a:
		if not b.has(x):
			out.append(x)
	return out


func _has_both(key: String) -> bool:
	return Loc.table("en").has(key) and Loc.table("zh_CN").has(key)


# ---------------------------------------------------------------- 配置覆盖

func _test_config_coverage() -> void:
	var cfg_v: Variant = _read_json(CONFIG_PATH)
	_check(cfg_v is Dictionary, "battle_config.json parses")
	if not cfg_v is Dictionary:
		return
	var cfg: Dictionary = cfg_v
	var creatures: Dictionary = cfg.get("creatures", {})
	_check(creatures.size() >= 4, "config has creatures")
	for cid in creatures:
		var c: Dictionary = creatures[cid]
		var evo: Dictionary = c.get("evolution", {}) if c.get("evolution", {}) is Dictionary else {}
		var stages: Array = evo.get("stages", []) if evo.get("stages", []) is Array else []
		var max_stage: int = int(evo.get("max_stage", 1))
		_check(stages.size() == max_stage, "%s has %d stage entries" % [cid, max_stage])
		for n in range(1, max_stage + 1):
			_check(_has_both("pokemon.%s.stage%d" % [cid, n]), "content key pokemon.%s.stage%d" % [cid, n])
		for st in stages:
			var name_key: String = str((st as Dictionary).get("name_key", ""))
			_check(name_key != "" and _has_both(name_key), "stage name_key %s exists" % name_key)
		if c.has("role"):
			_check(_has_both("role." + str(c["role"])), "role of %s localized" % cid)
	var moves: Dictionary = cfg.get("moves", {})
	for mid in moves:
		_check(_has_both("move." + str(mid)), "content key move.%s" % mid)
	var cards: Dictionary = cfg.get("cards", {})
	var card_count := 0
	for def_id in cards:
		var def: Variant = cards[def_id]
		# 非卡牌段（如 draw_rules）没有 cost
		if not (def is Dictionary and (def as Dictionary).has("cost")):
			continue
		card_count += 1
		_check(_has_both("card." + str(def_id)), "content key card.%s" % def_id)
		_check(_has_both("card.%s.desc" % def_id), "content key card.%s.desc" % def_id)
	_check(card_count >= 5, "config has swap / shield / partner / evolve / signature cards (%d)" % card_count)
	for role in (cfg.get("move_styles", {}) as Dictionary):
		_check(_has_both("role." + str(role)), "content key role.%s" % role)
	for st in (cfg.get("statuses", {}) as Dictionary):
		_check(_has_both("status." + str(st)), "content key status.%s" % st)
	for tr in (cfg.get("terrains", {}) as Dictionary):
		_check(_has_both("terrain." + str(tr)), "content key terrain.%s" % tr)
	# 中文名用官方常见译名
	Loc.set_locale("zh_CN")
	_check(Loc.pokemon_name("pikachu", 1) == "皮丘" and Loc.pokemon_name("pikachu", 2) == "皮卡丘" and Loc.pokemon_name("pikachu", 3) == "雷丘" and Loc.pokemon_name("charmander", 3) == "喷火龙", "official Chinese names")
	_check(Loc.move_name("thunderbolt") == "十万伏特" and Loc.card_name("partner") == "伙伴助战" and Loc.card_name("evolve") == "进化", "move / card Chinese names")
	Loc.set_locale("en")
	_check(Loc.pokemon_name("squirtle", 3) == "Blastoise" and Loc.pokemon_name("bulbasaur", 9) == "Bulbasaur", "official English names, stage fallback")


func _test_error_and_reject_coverage() -> void:
	for code in AppErrors.CODES:
		_check(_has_both("error." + code) and _has_both("error.%s.title" % code), "common keys error.%s(.title)" % code)
		_check(AppErrors.is_known(code), "AppErrors knows %s" % code)
	for code in PROTOCOL_ERROR_CODES:
		_check(AppErrors.CODES.has(code), "protocol error code %s listed in AppErrors.CODES" % code)
	_check(_has_both("error.unknown") and _has_both("error.unknown.title"), "generic error text")
	for reason in CORE_REJECT_REASONS + CLIENT_REJECT_REASONS:
		_check(_has_both("reject." + reason), "common key reject.%s" % reason)
	# 战斗核心 card_rules 中实际返回的拒绝原因也都要有词条
	var src := FileAccess.get_file_as_string("res://scripts/battle/card_rules.gd")
	var re := RegEx.new()
	re.compile("return \"([a-z_]+)\"")
	for m in re.search_all(src):
		var reason := m.get_string(1)
		_check(_has_both("reject." + reason), "card_rules reason %s localized" % reason)
	_check(Loc.reject_text("no_such_reason") == Loc.t("reject.unknown"), "unknown reject reason falls back")


# ---------------------------------------------------------------- Loc API

func _test_loc_api() -> void:
	Loc.set_locale("en")
	_check(Loc.t("banner.rematch_in", {"seconds": 3}) == "Rematch in 3", "placeholder replaced")
	_check(Loc.normalize("zh-TW") == "zh_CN" and Loc.normalize("ZH_hans") == "zh_CN" and Loc.normalize("zh") == "zh_CN", "Chinese variants -> zh_CN")
	_check(Loc.normalize("en-US") == "en" and Loc.normalize("fr_FR") == "en" and Loc.normalize("") == "en", "other languages -> en")
	var got: Array = []
	var cb := func(loc: String) -> void: got.append(loc)
	Loc.subscribe(cb)
	Loc.set_locale("zh-CN")
	Loc.set_locale("zh_CN")
	Loc.set_locale("en")
	Loc.unsubscribe(cb)
	Loc.set_locale("zh_CN")
	_check(got == ["zh_CN", "en"], "listeners notified once per actual change (%s)" % [got])
	_check(Loc.t("menu.solo") == "单人冒险" and Loc.t("card.partner") == "伙伴助战", "Chinese texts from tables")
	_check(Loc.t("status.partner_time_unknown_test_key") == "status.partner_time_unknown_test_key", "missing key shows key")
	Loc.set_locale("en")
	_check(Loc.language_name("zh_CN") == "中文" and Loc.language_name("en") == "English", "language names in their own script")


# ---------------------------------------------------------------- 字体覆盖

func _all_chars() -> Dictionary:
	var chars := {}
	for area in Loc.AREAS:
		var data := _area(area)
		for loc in ["en", "zh_CN"]:
			var part: Dictionary = data.get(loc, {})
			for k in part:
				var text: String = str(part[k])
				for i in text.length():
					var code := text.unicode_at(i)
					if code > 32:
						chars[code] = true
	return chars


func _test_font_coverage() -> void:
	var chars := _all_chars()
	_check(chars.size() > 100, "collected characters from tables (%d)" % chars.size())
	# 1) 源子集文件（tools/subset_cjk_font.py 的输出），不经导入缓存
	var raw := FontFile.new()
	var err := raw.load_dynamic_font(ProjectSettings.globalize_path(Loc.FONT_PATH))
	_check(err == OK, "subset font file loads")
	var missing_raw: Array = []
	var missing_loaded: Array = []
	var font := Loc.font()
	_check(font != null and font.resource_path == Loc.FONT_PATH, "Loc.font() is the bundled CJK font (%s)" % (font.resource_path if font != null else "null"))
	for code in chars:
		if err == OK and not raw.has_char(int(code)):
			missing_raw.append(String.chr(int(code)))
		# 2) 运行时实际使用的字体（导入后的资源；导出包里也是它）
		if font != null and not font.has_char(int(code)):
			missing_loaded.append(String.chr(int(code)))
	_check(missing_raw.is_empty(), "subset font file covers every table character (missing: %s) — run python3 tools/subset_cjk_font.py" % ["".join(missing_raw)])
	_check(missing_loaded.is_empty(), "Loc.font() covers every table character (missing: %s) — reimport assets/fonts after rebuilding the subset" % ["".join(missing_loaded)])
	# 项目级 custom_font 会让不做资源导入的 headless 服务端启动时报错（评审 B3）：改由客户端 app_main 运行时设置
	_check(str(ProjectSettings.get_setting("gui/theme/custom_font", "")) == "", "no project-level custom_font (server starts without import)")
	var main_src := FileAccess.get_file_as_string("res://scripts/app/app_main.gd")
	_check(main_src.contains("ThemeDB.fallback_font = cjk") and main_src.contains("app_theme.default_font = cjk"), "client sets CJK font at runtime (fallback + root theme)")
