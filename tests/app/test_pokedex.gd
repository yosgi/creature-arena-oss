extends SceneTree

# 图鉴（scripts/app/pokedex_screen.gd + scripts/ui_kit/dex_model.gd）的 headless 测试，中英文各跑一遍：
# - 筛选：状态 / 属性（含第二属性）/ 职业 / 阶段可组合；结果数文字；一键清除；只切换变化条目的可见性，不重建
# - 搜索：编号（含全角数字）/ 中文名 / 英文名；未遇见条目的真实名字不参与匹配、列表与详情都不泄露
# - 详情：战斗数值、配招、绝招冷却、进化变化与冒险战斗配置和 BattleUnit 一致；
#   已遇见只给基础资料 + 蛋的稀有度（不附非官方稀有度说明），未遇见剪影；不显示原作参考与数值来源说明；详情可滚动，关闭按钮始终在屏幕内
# - 切换语言：保留筛选、列表滚动位置、打开的条目与详情滚动位置
# - 手势：从条目中心起滑能滚到第 100 条且不打开详情；短点只打开一次
# - 布局：720×1280 逻辑像素（360×640 CSS px）内无横向溢出，字号 >= 20 逻辑像素
# 运行：godot --headless --path . -s res://tests/app/test_pokedex.gd

const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const DexModel := preload("res://scripts/ui_kit/dex_model.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const VIEW := Vector2(720, 1280)
const MIN_FONT := 20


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


# 进度服务替身：只提供图鉴需要的三态查询（真实服务的集成由 test_progress_ui 覆盖）
class FakeProgress extends RefCounted:
	var content = null
	var unlocked: Dictionary = {}
	var seen: Dictionary = {}

	func dex_state(fid: String) -> String:
		if not content.has_form(fid):
			return "unseen"
		if unlocked.has(content.family_of(fid)):
			return "unlocked"
		return "seen" if seen.has(fid) else "unseen"

	func dex_counts() -> Dictionary:
		var counts := {"unseen": 0, "seen": 0, "unlocked": 0}
		for f in content.forms:
			var st := dex_state(str((f as Dictionary)["id"]))
			counts[st] = int(counts[st]) + 1
		return counts

	func is_family_unlocked(fam: String) -> bool:
		return unlocked.has(fam)


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var content = null
var cfg = null
var vp: SubViewport


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	_run.call_deferred()


func _run() -> void:
	content = ContentIndex.load_default()
	cfg = BattleConfig.load_default()
	vp = SubViewport.new()
	vp.size = Vector2i(VIEW)
	vp.gui_disable_input = false
	root.add_child(vp)
	_test_model_filters()
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_screen(locale)
	Loc.set_locale("en")
	await _test_locale_switch()
	await _test_gestures()
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_canon_reference(locale)
	Loc.set_locale("en")
	vp.queue_free()
	await process_frame
	_check(logger.lines.is_empty(), "no engine errors/warnings (incl. missing Loc keys): %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_pokedex: %d checks" % checks)
		quit(0)
	else:
		printerr("test_pokedex: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _progress() -> FakeProgress:
	var p := FakeProgress.new()
	p.content = content
	for fam in ["bulbasaur", "charmander", "squirtle", "caterpie"]:
		p.unlocked[fam] = true
	for fid in ["rattata", "pidgey", "ekans", "geodude"]:
		p.seen[fid] = true
	return p


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


# 独立于实现的期望结果：逐条按规则判断
func _expected(p: FakeProgress, f: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for raw in content.forms:
		var fd: Dictionary = raw
		var fid: String = str(fd["id"])
		var st: String = p.dex_state(fid)
		var want: String = str(f.get("state", "all"))
		if want != "all" and want != st:
			continue
		var attr: bool = str(f.get("type", "")) != "" or str(f.get("role", "")) != "" or int(f.get("stage", 0)) != 0
		if attr and st == "unseen":
			continue
		if str(f.get("type", "")) != "" and str(fd.get("type", "")) != str(f["type"]) and str(fd.get("secondary_type", "")) != str(f["type"]):
			continue
		if str(f.get("role", "")) != "" and content.form_role(fid) != str(f["role"]):
			continue
		if int(f.get("stage", 0)) != 0 and int(fd.get("stage", 1)) != int(f["stage"]):
			continue
		out.append(fid)
	return out


func _filter(overrides: Dictionary) -> Dictionary:
	var f := DexModel.default_filter()
	f.merge(overrides, true)
	return f


func _test_model_filters() -> void:
	var p := _progress()
	var m = DexModel.new(p, cfg)
	_check(m.filter_ids(DexModel.default_filter()).size() == content.forms.size(), "no filter shows the complete catalog")
	var ids_all: Array[String] = m.filter_ids(DexModel.default_filter())
	var sorted := true
	for i in range(1, ids_all.size()):
		if int(content.form(ids_all[i - 1])["dex"]) >= int(content.form(ids_all[i])["dex"]):
			sorted = false
	_check(sorted, "results sorted by dex number")
	var combos: Array = [
		{"state": "unlocked"}, {"state": "seen"}, {"state": "unseen"},
		{"type": "poison"}, {"type": "flying"}, {"type": "fire", "stage": 2},
		{"state": "unlocked", "type": "poison"}, {"role": "defender"}, {"role": "attacker", "stage": 1},
		{"state": "seen", "type": "normal"}, {"state": "unseen", "type": "fire"}, {"stage": 3},
	]
	for raw in combos:
		var o: Dictionary = raw
		var got: Array[String] = m.filter_ids(_filter(o))
		_check(got == _expected(p, _filter(o)), "filter %s -> %s" % [o, got])
	_check(m.filter_ids(_filter({"state": "unlocked"})).size() == 12, "4 unlocked lines = 12 forms")
	_check(m.filter_ids(_filter({"type": "poison"})).has("ivysaur"), "secondary type matches (Ivysaur grass/poison)")
	_check(m.filter_ids(_filter({"state": "unseen", "type": "fire"})).is_empty(), "unseen entries never match attribute filters")
	# 搜索
	_check(m.filter_ids(_filter({"query": "025"})) == ["pikachu"], "number search 025 finds unseen #25 (number is public)")
	_check(m.filter_ids(_filter({"query": "#25"})) == ["pikachu"], "number search #25")
	_check(m.filter_ids(_filter({"query": "#251"})) == ["celebi"], "explicit Johto number finds only Celebi")
	_check(m.filter_ids(_filter({"query": "25"})) == ["pikachu", "ho-oh", "celebi", "treecko", "grovyle", "sceptile",
		"torchic", "combusken", "blaziken", "mudkip", "marshtomp"], "plain numbers find every registered 25-prefix form")
	_check(m.filter_ids(_filter({"query": "０２５"})) == ["pikachu"], "full-width digits from IME")
	_check(m.filter_ids(_filter({"query": "No. 4"})).has("charmander"), "'No. 4' prefix search")
	_check(m.filter_ids(_filter({"query": "Pikachu"})).is_empty() and m.filter_ids(_filter({"query": "皮卡丘"})).is_empty(), "unseen name (en / zh) never matches")
	_check(m.filter_ids(_filter({"query": "rattata"})) == ["rattata"] and m.filter_ids(_filter({"query": "小拉达"})) == ["rattata"], "seen entry searchable by en / zh name")
	_check(m.filter_ids(_filter({"query": "CHAR"})) == ["charmander", "charmeleon", "charizard"], "case-insensitive substring, unlocked line fully named")
	_check(m.filter_ids(_filter({"query": "小火"})) == ["charmander"], "zh substring")
	_check(m.filter_ids(_filter({"query": "火恐龙"})) == ["charmeleon"], "zh name of evolved unlocked form")
	var leaks: Array[String] = []
	for raw in content.forms:
		var fd: Dictionary = raw
		var fid: String = str(fd["id"])
		if p.dex_state(fid) != "unseen":
			continue
		for q in [str(fd.get("name_en", "")), str(fd.get("name_zh", ""))]:
			for hit in m.filter_ids(_filter({"query": q})):
				if p.dex_state(hit) == "unseen":
					leaks.append("%s->%s" % [q, hit])
	_check(leaks.is_empty(), "searching any unseen name returns no unseen entry (%s)" % [leaks.slice(0, 5)])
	_check(DexModel.is_filter_active(_filter({"query": " "})) == false, "blank query is not an active filter")
	# 稀有度（孵蛋分级）
	var r: Dictionary = m.rarity("rattata")
	_check(not r.is_empty() and int(r["stars"]) == 1, "rattata is a 1-star egg tier (%s)" % [r])
	_check(int(m.rarity("abra").get("stars", 0)) == 3, "abra is a 3-star egg tier")
	_check(m.rarity("bulbasaur").is_empty(), "starters are not in egg pools")
	_check(str(m.unlock_source("bulbasaur")["kind"]) == "starter" and str(m.unlock_source("abra")["kind"]) == "egg", "unlock source: starter / egg")
	var no_pools = DexModel.new(p, cfg, {})
	_check(no_pools.rarity("rattata").is_empty(), "no egg_pools data -> no rarity shown")


# 战斗配置的独立期望：直接用战斗核心的单位计算
func _unit(fid: String, battle_config):
	var fam: String = content.family_of(fid)
	var creature: Dictionary = battle_config.creature(fam)
	var u = BattleUnit.new()
	u.setup("t", "player", 0, fam, creature)
	u.apply_stage(creature, content.form_stage(fid))
	return u


func _test_screen(locale: String) -> void:
	var p := _progress()
	var icons = FormIcons.new()
	var dex = PokedexScreen.new()
	dex.setup(p, icons)
	vp.add_child(dex)
	await _frames()
	_check(dex.cells.size() == content.forms.size(), "[%s] all catalog cells" % locale)
	_check_layout(dex, "[%s] pokedex" % locale, false)
	_check(icons.pending() <= content.forms.size(), "[%s] icons requested lazily" % locale)
	# 记录每格可见性变化次数，验证筛选只刷新必要条目
	var toggles := {"n": 0}
	var ids_before := {}
	for fid in dex.cells:
		var b: Button = dex.cells[fid]["button"]
		ids_before[fid] = b.get_instance_id()
		b.visibility_changed.connect(func() -> void: toggles["n"] = int(toggles["n"]) + 1)
	dex.set_filter("type", "fire")
	var fire: Array[String] = _expected(p, _filter({"type": "fire"}))
	_check(dex.visible_ids == fire and _visible_cells(dex) == fire.size(), "[%s] type filter shows %d cells" % [locale, fire.size()])
	_check(int(toggles["n"]) == content.forms.size() - fire.size(), "[%s] only changed cells toggled (%d)" % [locale, int(toggles["n"])])
	toggles["n"] = 0
	dex.set_filter("stage", 1)
	var fire1: Array[String] = _expected(p, _filter({"type": "fire", "stage": 1}))
	_check(dex.visible_ids == fire1 and int(toggles["n"]) == fire.size() - fire1.size(), "[%s] adding stage filter toggles only %d cells" % [locale, fire.size() - fire1.size()])
	_check(dex.result_label.text == Loc.t("pokedex.filter.result", {"shown": fire1.size(), "total": content.forms.size()}), "[%s] result count text (%s)" % [locale, dex.result_label.text])
	_check(dex.type_option.get_item_text(dex.type_option.selected) == Loc.t("type.fire"), "[%s] type dropdown shows selection" % locale)
	_check(not dex.clear_button.disabled and dex.hint_label.visible, "[%s] clear enabled; unseen-attribute hint shown" % locale)
	_check_layout(dex, "[%s] pokedex filtered" % locale, false)
	# 下拉框选择（用户操作路径：item_selected）
	dex.role_option.select(dex._role_ids.find("attacker") + 1)
	dex.role_option.item_selected.emit(dex.role_option.selected)
	_check(dex.visible_ids == _expected(p, _filter({"type": "fire", "stage": 1, "role": "attacker"})), "[%s] role dropdown combines" % locale)
	(dex.state_buttons["unseen"] as Button).pressed.emit()
	_check(dex.visible_ids.is_empty() and dex.empty_label.visible, "[%s] unseen + attributes -> empty with message" % locale)
	_check_layout(dex, "[%s] pokedex empty result" % locale, false)
	dex.clear_button.pressed.emit()
	_check(dex.visible_ids.size() == content.forms.size() and _visible_cells(dex) == content.forms.size() and dex.clear_button.disabled and dex.filter == DexModel.default_filter(), "[%s] clear resets all filters" % locale)
	_check(dex.type_option.selected == 0 and dex.role_option.selected == 0 and dex.stage_option.selected == 0 and (dex.state_buttons["all"] as Button).button_pressed, "[%s] controls reset" % locale)
	# 搜索框（输入法提交后 text_changed）
	dex.search_edit.text = "025"
	dex.search_edit.text_changed.emit("025")
	_check(dex.visible_ids == ["pikachu"], "[%s] search box filters by number" % locale)
	var pika: Dictionary = dex.cells["pikachu"]
	_check((pika["name"] as Label).text == Loc.t("progress.dex.unknown_name"), "[%s] unseen #25 still shows ??? when found by number" % locale)
	dex.search_edit.text = Loc.pokemon_name("pikachu")
	dex.search_edit.text_changed.emit(dex.search_edit.text)
	_check(dex.visible_ids.is_empty(), "[%s] unseen name search finds nothing" % locale)
	dex.clear_filters()
	_check(dex.search_edit.text == "", "[%s] clear empties the search box" % locale)
	var same := true
	for fid in dex.cells:
		if (dex.cells[fid]["button"] as Button).get_instance_id() != ids_before[fid]:
			same = false
	_check(same, "[%s] cells never rebuilt by filtering" % locale)

	# 详情：已解锁进化中间形态
	(dex.cells["charmeleon"]["button"] as Button).pressed.emit()
	await _frames(3)
	_check(dex.detail != null and dex.detail_form == "charmeleon" and dex.detail.find_child("Close", true, false) != null, "[%s] detail opens" % locale)
	_check_layout(dex.detail, "[%s] detail (unlocked)" % locale, true)
	var adventure = cfg.for_adventure()
	var u = _unit("charmeleon", adventure)
	for s in ["hp", "attack", "defense", "speed"]:
		var l: Label = dex.detail.find_child("Stat_" + s, true, false)
		var val: int = int(u.max_hp) if s == "hp" else (int(u.attack) if s == "attack" else (int(u.defense) if s == "defense" else int(round(float(u.speed)))))
		_check(l != null and l.text == Loc.t("pokedex.detail.stat." + s, {"value": val}), "[%s] %s matches battle unit (%s vs %d)" % [locale, s, l.text if l != null else "null", val])
	var creature: Dictionary = adventure.creature("charmander")
	var st2: Dictionary = BattleUnit.stage_entry(creature, 2)
	_check(int(u.max_hp) == maxi(1, int(round(float(creature["max_hp"]) * float(st2.get("hp_mult", 1.0))))), "[%s] HP = base x stage hp_mult (independent formula)" % locale)
	var stats_grid: Node = dex.detail.find_child("Stats", true, false)
	_check(stats_grid != null and stats_grid.get_child_count() == 4, "[%s] exactly 4 battle stats (single attack / defense, no special split)" % locale)
	var regular_count: int = cfg.creature("charmander")["moves"].size()
	for mid in u.move_ids.slice(0, regular_count):
		var head: Label = dex.detail.find_child(("Move_move_" + str(mid)).validate_node_name(), true, false)
		var eff: Label = dex.detail.find_child(("Effect_move_" + str(mid)).validate_node_name(), true, false)
		var mdef: Dictionary = adventure.move(str(mid))
		_check(head != null and eff != null, "[%s] move %s listed" % [locale, mid])
		_check(head != null and head.text.contains(dex.model.move_name(str(mid))), "[%s] move %s localized by canonical identity" % [locale, mid])
		if eff != null and float(mdef.get("cooldown", 0.0)) > 0.0:
			var seconds: float = adventure.move_cooldown_seconds(mdef, u.speed)
			_check(eff.text.contains(Loc.t("pokedex.move.cooldown", {"sec": PokedexScreen._num(seconds)})), "[%s] move %s shows its effective cooldown (%s)" % [locale, mid, eff.text])
		if eff != null and float(mdef.get("power", 0.0)) > 0.0:
			_check(eff.text.contains(Loc.t("pokedex.move.power", {"value": PokedexScreen._num(float(mdef["power"]))})), "[%s] move %s power from config" % [locale, mid])
	var extra := String(dex.model.form_battle("charmeleon")["adventure_move"])
	var adventure_heading: Label = dex.detail.find_child("Move_adventure_" + extra, true, false)
	_check(extra == "adventure_flame_pounce" and adventure_heading != null and adventure_heading.text == Loc.t(
		"pokedex.detail.slot.adventure", {"name": dex.model.move_name(extra)}), "[%s] third move is marked as an adventure skill" % locale)
	var sig: Label = dex.detail.find_child("Effect_signature_" + str(u.signature_move_id), true, false)
	var charge_seconds := BattleConfig.signature_charge_seconds(adventure.card("signature"), adventure.section("combat"),
		2, u.speed, adventure.move(u.signature_move_id))
	_check(sig != null and sig.text.contains(Loc.t("pokedex.move.signature_cd", {"sec": PokedexScreen._num(charge_seconds)})), "[%s] signature shows stage 2 charge time at this form's speed" % locale)
	_check(dex.detail.find_child("Effect_partner_" + str(u.partner_skill_id), true, false) != null, "[%s] partner skill listed" % locale)
	var u3 = _unit("charizard", adventure)
	var ev_hp: Label = dex.detail.find_child("Evolve_hp", true, false)
	_check(ev_hp != null and ev_hp.text.contains(str(int(u.max_hp))) and ev_hp.text.contains(str(int(u3.max_hp))), "[%s] evolution delta shows HP %d -> %d" % [locale, int(u.max_hp), int(u3.max_hp)])
	var text := _texts(dex.detail)
	_check(text.contains(Loc.pokemon_name("charmander", 3)) and text.contains(Loc.t("type.fire")) and text.contains(Loc.t("pokedex.detail.source.starter")), "[%s] chain, type and starter source" % locale)
	_check(text.contains(Loc.t("pokedex.detail.team.evolved", {"name": Loc.pokemon_name("charmander", 1)})), "[%s] team hint for evolved form" % locale)
	# 详情可滚动，关闭按钮始终在屏幕内
	var ds: ScrollContainer = dex.detail_scroll
	_check(ds.get_v_scroll_bar().max_value > ds.size.y, "[%s] long detail scrolls (%d > %d)" % [locale, int(ds.get_v_scroll_bar().max_value), int(ds.size.y)])
	_check(TouchList.of(ds) != null, "[%s] detail page uses touch list dragging" % locale)
	ds.scroll_vertical = 100000
	await _frames()
	var close: Button = dex.detail.find_child("Close", true, false)
	_check(Rect2(Vector2.ZERO, VIEW).encloses(close.get_global_rect()) and close.is_visible_in_tree(), "[%s] close button on screen after scrolling to the bottom" % locale)
	close.pressed.emit()
	await _frames()
	_check(dex.detail == null, "[%s] detail closes" % locale)
	# 已遇见：基础资料 + 稀有度，没有战斗数值
	dex.open_detail("rattata", false)
	await _frames()
	text = _texts(dex.detail)
	_check(text.contains(Loc.pokemon_name("rattata")) and dex.detail.find_child("Stats", true, false) == null and text.contains(Loc.t("pokedex.catalog_only.detail")), "[%s] catalog-only: seen name and unavailable message, no battle stats" % locale)
	_check(not text.contains(Loc.t("pokedex.detail.source.egg")), "[%s] catalog-only: no playable acquisition path shown" % locale)
	_check(not text.contains("官方") and not text.to_lower().contains("official"), "[%s] seen: rarity has no official-rarity note" % locale)
	_check_layout(dex.detail, "[%s] detail (seen)" % locale, true)
	# 未遇见：剪影、无名字、无属性、无稀有度
	dex.open_detail("pikachu", false)
	await _frames()
	text = _texts(dex.detail)
	_check(not text.contains(Loc.pokemon_name("pikachu")) and not text.contains(Loc.t("type.electric")) and not text.contains("★") and dex.detail.find_child("Stats", true, false) == null, "[%s] unseen detail leaks nothing" % locale)
	_check_layout(dex.detail, "[%s] detail (unseen)" % locale, true)
	dex.close_detail()
	p.unlocked["scizor"] = true
	(dex.cells["scizor"]["button"] as Button).pressed.emit()
	await _frames()
	_check(_texts(dex.detail).contains(Loc.t("pokedex.detail.team.ready")),
		"[%s] the selectable Scizor form has the correct team hint" % locale)
	dex.queue_free()
	await _frames()


func _test_locale_switch() -> void:
	var p := _progress()
	var dex = PokedexScreen.new()
	dex.setup(p, FormIcons.new())
	vp.add_child(dex)
	await _frames()
	dex.set_filter("state", "unlocked")
	dex.set_filter("type", "poison")
	dex.search_edit.text = "saur"
	dex.search_edit.text_changed.emit("saur")
	var shown: Array[String] = dex.visible_ids.duplicate()
	_check(shown == ["bulbasaur", "ivysaur", "venusaur"], "combined state + type + query (%s)" % [shown])
	dex.clear_filters()
	await _frames()
	# 筛选 + 打开详情时切换语言
	dex.set_filter("role", "speedster")
	var before_ids: Array[String] = dex.visible_ids.duplicate()
	dex.open_detail("venusaur", false)
	await _frames()
	dex.detail_scroll.scroll_vertical = 240
	await _frames()
	Loc.set_locale("zh_CN")
	await _frames(4)
	_check(dex.filter["role"] == "speedster" and dex.visible_ids == before_ids, "locale switch keeps filters and results")
	_check(dex.role_option.get_item_text(dex.role_option.selected) == Loc.role_name("speedster") and dex.role_option.text == Loc.role_name("speedster"), "dropdown relabelled in new language (%s)" % dex.role_option.text)
	_check(dex.detail != null and dex.detail_form == "venusaur", "locale switch keeps the open entry")
	_check(dex.detail_scroll.scroll_vertical == 240, "locale switch keeps detail scroll (%d)" % dex.detail_scroll.scroll_vertical)
	_check(_texts(dex.detail).contains(Loc.pokemon_name("bulbasaur", 3)), "detail re-rendered in Chinese")
	dex.close_detail()
	dex.clear_filters()
	await _frames()
	# 列表滚动位置：切换语言、打开 / 关闭详情后保持
	dex.scroll.scroll_vertical = 900
	await _frames()
	var y: int = dex.scroll.scroll_vertical
	_check(y == 900, "list scrolled to 900")
	dex.open_detail("pidgey", false)
	Loc.set_locale("en")
	await _frames(4)
	Loc.set_locale("zh_CN")
	await _frames(2)
	dex.close_detail()
	await _frames()
	_check(dex.scroll.scroll_vertical == y, "list scroll position kept after switching language twice and closing detail (%d vs %d)" % [dex.scroll.scroll_vertical, y])
	Loc.set_locale("en")
	await _frames()
	dex.queue_free()
	await _frames()


func _test_gestures() -> void:
	var p := _progress()
	var dex = PokedexScreen.new()
	dex.setup(p, FormIcons.new())
	vp.add_child(dex)
	await _frames(3)
	var touch = TouchList.of(dex.scroll)
	var t := {"ms": 100000}
	touch.clock_msec = func() -> int: return int(t["ms"])
	var opened := {"n": 0}
	dex.ui_sound.connect(func(id: String) -> void:
		if id == "ui_click":
			opened["n"] = int(opened["n"]) + 1)
	var last: Button = dex.cells["mew"]["button"] if dex.cells.has("mew") else dex.cells[str((content.forms[99] as Dictionary)["id"])]["button"]
	var guard := 0
	while not dex.scroll.get_global_rect().encloses(last.get_global_rect()) and guard < 40:
		var start := _cell_near(dex, Vector2(240, 1000))
		var from: Vector2 = start.get_global_rect().get_center()
		_drag(from, from - Vector2(0, 500), t)
		await process_frame
		guard += 1
	_check(dex.scroll.get_global_rect().encloses(last.get_global_rect()), "dragging from cell centers reaches entry #100 (%d drags)" % guard)
	_check(dex.detail == null and int(opened["n"]) == 0, "no detail opened while scrolling")
	t["ms"] = int(t["ms"]) + 5000
	touch.reset_dedupe()
	var target := _cell_near(dex, Vector2(360, 700))
	var c: Vector2 = target.get_global_rect().get_center()
	_touch(c, true)
	t["ms"] = int(t["ms"]) + 60
	_touch(c, false)
	await _frames()
	_check(dex.detail != null and int(opened["n"]) == 1, "short tap opens the detail exactly once")
	# 详情页拖动滚动
	var ds: ScrollContainer = dex.detail_scroll
	var dtouch = TouchList.of(ds)
	dtouch.clock_msec = touch.clock_msec
	dtouch.reset_dedupe()
	t["ms"] = int(t["ms"]) + 5000
	if ds.get_v_scroll_bar().max_value > ds.size.y:
		var mid: Vector2 = ds.get_global_rect().get_center()
		_drag(mid, mid - Vector2(0, 300), t)
		await _frames()
		_check(ds.scroll_vertical > 0, "detail page scrolls by dragging (%d)" % ds.scroll_vertical)
	dex.queue_free()
	await _frames()


# 原作参考（moves_canon 的 canon 字段）不在详情展示，数值也不附来源说明；没有翻译 key 的新招式仍用 canon 名字
func _test_canon_reference(locale: String) -> void:
	var data: Dictionary = cfg.data.duplicate(true)
	var moves: Dictionary = data["moves"]
	var ember: Dictionary = moves["ember"]
	ember["canon"] = {"game": "scarlet-violet", "api_id": 52, "name_en": "Ember", "name_zh": "火花", "type": "fire", "category": "special", "summary_en": "", "summary_zh": "", "source_url": "https://pokeapi.co/api/v2/move/52/"}
	moves["canon_only_move"] = {"type": "fire", "kind": "projectile", "power": 30, "cooldown": 3.0, "range": 200, "canon": {"name_en": "Flame Wheel", "name_zh": "火焰轮", "type": "fire", "category": "physical"}}
	var creature: Dictionary = (data["creatures"] as Dictionary)["charmander"]
	var stages: Array = (creature["evolution"] as Dictionary)["stages"]
	for raw in stages:
		var st: Dictionary = raw
		if int(st["stage"]) == 1:
			st["move_overrides"] = {str((creature["moves"] as Array)[0]): "canon_only_move"}
	var custom = BattleConfig.from_dict(data)
	var p := _progress()
	var m = DexModel.new(p, custom)
	_check(str(m.move_canon("ember").get("category", "")) == "special", "[%s] canon info read from merged config" % locale)
	_check(m.move_name("canon_only_move") == ("火焰轮" if locale == "zh_CN" else "Flame Wheel"), "[%s] move without a Loc key falls back to its canon name" % locale)
	var dex = PokedexScreen.new()
	dex.setup(p, FormIcons.new(), m)
	vp.add_child(dex)
	await _frames()
	dex.open_detail("charmander", false)
	await _frames()
	var text := _texts(dex.detail)
	# 原作参考行、"原作参考只用于说明"与"数值来自本游戏战斗配置"等解释都不显示
	var banned: Array[String] = ["原作", "原作参考", "种族值", "本游戏", "官方", "Original game", "original base stats", "this game", "official", "Special", "特殊"]
	var leaked: Array[String] = []
	for b in banned:
		if text.contains(b):
			leaked.append(b)
	_check(leaked.is_empty(), "[%s] no original-game reference or stat-source notes (%s)" % [locale, leaked])
	_check(text.contains(Loc.t("pokedex.detail.section.battle", {"name": Loc.pokemon_name("charmander")})), "[%s] plain battle stats heading" % locale)
	var eff: Label = dex.detail.find_child("Effect_move_canon_only_move", true, false)
	var speed := float(m.form_battle("charmander")["move_speed"])
	var seconds: float = custom.move_cooldown_seconds(custom.move("canon_only_move"), speed)
	_check(eff != null and eff.text.contains(Loc.t("pokedex.move.power", {"value": 30})) and eff.text.contains(Loc.t("pokedex.move.cooldown", {"sec": PokedexScreen._num(seconds)})), "[%s] battle values reflect the configured move and form speed" % locale)
	_check_layout(dex.detail, "[%s] detail with canon references" % locale, true)
	dex.queue_free()
	await _frames()


func _cell_near(dex, p: Vector2) -> Button:
	var best: Button = null
	var best_d := INF
	for fid in dex.cells:
		var b: Button = dex.cells[fid]["button"]
		if not b.is_visible_in_tree() or not dex.scroll.get_global_rect().encloses(b.get_global_rect()):
			continue
		var d := b.get_global_rect().get_center().distance_to(p)
		if d < best_d:
			best_d = d
			best = b
	return best


func _touch(pos: Vector2, pressed: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.device = InputEvent.DEVICE_ID_EMULATION
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	vp.push_input(mb, true)
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = pressed
	ev.position = pos
	vp.push_input(ev, true)


func _touch_move(pos: Vector2, rel: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = InputEvent.DEVICE_ID_EMULATION
	mm.position = pos
	mm.global_position = pos
	mm.relative = rel
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(mm, true)
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = pos
	ev.relative = rel
	vp.push_input(ev, true)


func _drag(from: Vector2, to: Vector2, t: Dictionary) -> void:
	_touch(from, true)
	var prev := from
	for i in range(1, 9):
		t["ms"] = int(t["ms"]) + 200
		var p := from.lerp(to, float(i) / 8.0)
		_touch_move(p, p - prev)
		prev = p
	t["ms"] = int(t["ms"]) + 200
	_touch(to, false)


func _visible_cells(dex) -> int:
	var n := 0
	for fid in dex.cells:
		if (dex.cells[fid]["button"] as Button).visible:
			n += 1
	return n


func _texts(node: Node) -> String:
	var out: Array[String] = []
	for c in node.find_children("*", "Label", true, false):
		out.append((c as Label).text)
	return "|".join(out)


# 布局：可见文字字号 >= 20 逻辑像素（360 CSS px 下 >= 10 px）；控件不横向溢出 720 宽（check_vertical 时滚动区外也不纵向溢出）
func _check_layout(node: Node, where: String, check_vertical: bool) -> void:
	var bad_font: Array = []
	var overflow: Array = []
	_walk(node, bad_font, overflow, check_vertical)
	_check(bad_font.is_empty(), "%s: all text >= %d logical px (%s)" % [where, MIN_FONT, bad_font.slice(0, 5)])
	_check(overflow.is_empty(), "%s: nothing overflows the 720x1280 screen (%s)" % [where, overflow.slice(0, 5)])


func _walk(node: Node, bad_font: Array, overflow: Array, check_vertical: bool) -> void:
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Control:
		var c: Control = node
		var has_text := false
		if c is Label:
			has_text = (c as Label).text != ""
		elif c is Button:
			has_text = (c as Button).text != ""
		elif c is LineEdit:
			has_text = true
		if has_text and c.get_theme_font_size("font_size") < MIN_FONT:
			bad_font.append("%s=%d" % [c.name, c.get_theme_font_size("font_size")])
		var r := c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > VIEW.x + 1.0:
			overflow.append("%s x[%d,%d]" % [c.get_path(), int(r.position.x), int(r.end.x)])
		elif check_vertical and not _inside_scroll(c) and (r.position.y < -1.0 or r.end.y > VIEW.y + 1.0):
			overflow.append("%s y[%d,%d]" % [c.get_path(), int(r.position.y), int(r.end.y)])
	for child in node.get_children():
		_walk(child, bad_font, overflow, check_vertical)


static func _inside_scroll(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false
