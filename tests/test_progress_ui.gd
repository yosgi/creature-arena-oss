extends SceneTree

# 单人中心界面的 headless 测试（接口约定 v6 第 6 节；中英文各跑一遍）：
# - 布局：竖屏 720×1280 逻辑像素内无横向溢出（主页 / 预览不纵向溢出）；所有可见文字字号 >= 20 逻辑像素
#   （按 canvas_items 拉伸到 360×640 时 >= 10 物理像素）；三档难度按钮不在滚动区内、一屏可见（含展开概率、存档提示时）。
# - 单人中心：孵蛋进度 x/3 + 已计场次难度格、"难度越高稀有蛋机会越高"+ 可展开概率（next_egg_odds）、三档按钮（推荐强度、品质 +0/+1/+2）。
# - 点难度 → begin_pve → 对手预览（NPC、敌队 3 只、地形、难度、奖励；预览不记"已遇见"）→ 开战发 battle_ready(begin_result)；
#   返回保留 active_run →"继续上一场"（同一 run_id / 种子）；切换难度先确认放弃；"放弃这一场"；battle_ready 无连接时发 start_pve(difficulty)。
# - SoloSession.setup_pve：对手席位（roster / seat_bonus / 画像 / 地形）、种子、bind_battle、settle_pve 后横幅（2/3、蛋、失败、保存失败）、重赛新一场；
#   battle_screen 顶部"AI 挑战 · 难度 · NPC"条。
# - 图鉴 100 条三态 + 详情（解锁来源不再提关卡）；头像按需加载；编队只允许已解锁进化线。
# - 导出 / 导入对话框（校验、篡改提示、确认覆盖）、奖励展示（"AI 挑战胜利（难度）：孵蛋印记 +1"）、存档失败提示与重试、只读页。
# 运行：godot --headless --path . -s res://tests/test_progress_ui.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const SoloHub := preload("res://scripts/app/solo_hub_screen.gd")
const SaveManagement := preload("res://scripts/app/save_management_screen.gd")
const CloudSaveClient := preload("res://scripts/app/cloud_save_client.gd")
const WebBridge := preload("res://scripts/app/web_bridge.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamRecommendation := preload("res://scripts/app/team_recommendation.gd")
const PvePreview := preload("res://scripts/app/pve_preview_screen.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")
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


class CloudCreateApi extends RefCounted:
	func cloud_create(_save_text: String, cb: Callable) -> void:
		cb.call({"ok": true, "data": {"code": "a".repeat(32), "generation": 1}})


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0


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
	_check(root.get_visible_rect().size == VIEW, "logical viewport is 720x1280 (%s)" % root.get_visible_rect().size)
	await _test_layout_checker_self_test()
	await _test_starter_ui()
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_hub(locale)
		await _test_pve_flow(locale)
		await _test_team_recommendations(locale)
		await _test_session(locale)
		await _test_lazy_icons(locale)
	Loc.set_locale("en")
	_check(logger.lines.is_empty(), "no engine errors/warnings (incl. missing Loc keys): %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_progress_ui: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_ui: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"


# 单人会话用的战斗核心替身：记录种子 / 战术 / 地形调用；finish(team) 产生 battle_ended
class FakeSim extends RefCounted:
	var is_over := false
	var winner_team := ""
	var elapsed := 0.0
	var units := {}
	var rng_seed := 0
	var calls: Array = []
	var queued: Array = []

	func advance(delta: float) -> void:
		elapsed += delta

	func drain_events() -> Array:
		var out := queued
		queued = []
		return out

	func play_card(_side: String, _card_id: String, _target: Dictionary) -> bool:
		return true

	func set_tactics(side: String, enabled: bool, profile: String = "default") -> void:
		calls.append(["set_tactics", side, enabled, profile])

	func set_terrain(terrain_id: String, by_side: String, _by_unit: String = "", _max_duration: float = -1.0) -> void:
		calls.append(["set_terrain", terrain_id, by_side])

	func finish(team: String) -> void:
		is_over = true
		winner_team = team
		queued.append({"type": "battle_ended", "winner_team": team, "winner": "player" if team == "A" else "opponent", "time": elapsed})


class MockView extends Node2D:
	func set_viewer_side(_side: String) -> void:
		pass

	func set_remote_mode(_on: bool) -> void:
		pass

	func setup(_sim, _sprites) -> void:
		pass

	func set_field_rect(_rect: Rect2) -> void:
		pass

	func handle_event(_ev: Dictionary) -> void:
		pass


class MockHud extends Control:
	signal card_play_requested(card_id: String, target: Dictionary)
	signal restart_requested()
	signal exit_requested()
	signal layout_changed(field_rect: Rect2)
	var banner := ""

	func setup(_sim, _viewer_side: String) -> void:
		pass

	func set_arena_view(_view) -> void:
		pass

	func set_result_actions(_m: String) -> void:
		pass

	func get_field_rect() -> Rect2:
		return Rect2(0, 200, 720, 860)

	func set_status_banner(text: String) -> void:
		banner = text

	func handle_event(_ev: Dictionary) -> void:
		pass


var _sims: Array = []


# 单写者锁替身：state 可由测试切换
class SwitchLock extends RefCounted:
	var current := "waiting"

	func start() -> void:
		pass

	func state() -> String:
		return current

	func is_soft() -> bool:
		return false


func _service(mem, lock = null):
	var svc = ProgressService.new(mem, null, Callable(), _next_id, lock)
	if not svc.accepted_sim_scripts.has(OutcomeSim):
		svc.accepted_sim_scripts.append(OutcomeSim)
	if not svc.accepted_sim_scripts.has(FakeSim):
		svc.accepted_sim_scripts.append(FakeSim)
	svc.load_progress()
	if svc.unlocked_families().is_empty():
		svc._commit(func(doc: Dictionary) -> Dictionary:
			doc["unlocked"] = Array(svc.content.starter_families)
			doc["team"] = Array(svc.content.starter_families)
			doc["online_team"] = Array(svc.content.starter_families)
			return {})
	_inject_pve(svc)
	return svc


func _test_starter_ui() -> void:
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	var hub = SoloHub.new()
	hub.setup(svc)
	root.add_child(hub)
	await _frames()
	_check(hub.dialog != null and hub.dialog.kind == "message" and hub.dialog.find_child("squirtle", true, false) != null,
		"new save asks for one starter")
	(hub.dialog.find_child("squirtle", true, false) as Button).pressed.emit()
	await _frames()
	_check(hub.page != null and hub.page.name == "Eggs" and svc.bag()["total"] == 5,
		"starter choice opens five eggs")
	var eggs: Array = svc.data()["eggs"]
	for i in 2:
		svc.hatch_egg(str((eggs[i] as Dictionary)["egg_id"]))
	hub._close_page()
	_check(not hub.challenge_button.disabled and svc.get_team().size() == 3,
		"two hatches unlock challenges")
	hub.queue_free()
	await _frames()


# 内容方 data/pve_encounters.json 尚未就绪时的测试兜底（契约 v6 第 2 节格式）；文件存在时用真实数据
const PVE_DATA_PATH := "res://data/pve_encounters.json"


static func _fallback_pve() -> Dictionary:
	var mk := func(id: String, d: String, npc: String, team: Array, terrain: String, stage: int, hp: float) -> Dictionary:
		return {"id": id, "difficulty": d, "npc_name_key": npc, "team": team, "tactics_profile": "default", "tactics_enabled": true, "terrain": terrain,
			"seat_bonus": {"start_stage": stage, "stat_mult": {"hp": hp, "attack": 1.0, "defense": 1.0}}, "weight_solo": 1, "weight_coop": 0}
	return {"schema_version": 1, "content_version": "test", "difficulties": {"easy": {"quality": 0, "power": 1}, "normal": {"quality": 1, "power": 3}, "hard": {"quality": 2, "power": 5}},
		"templates": [
			mk.call("t_forest", "easy", "progress.npc.bug_catcher", ["caterpie", "weedle", "pidgey"], "grass", 1, 1.0),
			mk.call("t_lane", "easy", "progress.npc.youngster", ["rattata", "spearow", "ekans"], "", 1, 1.0),
			mk.call("t_plant", "normal", "progress.npc.engineer", ["pikachu", "geodude", "zubat"], "", 1, 1.1),
			mk.call("t_harbor", "normal", "progress.npc.sailor", ["psyduck", "mankey", "growlithe"], "water", 1, 1.0),
			mk.call("t_tower", "hard", "progress.npc.psychic", ["onix", "abra", "gastly"], "water", 2, 1.2),
			mk.call("t_dojo", "hard", "progress.npc.black_belt", ["machop", "ponyta", "magnemite"], "grass", 2, 1.1),
		]}


static func _inject_pve(svc) -> void:
	if "pve_data" in svc and not FileAccess.file_exists(PVE_DATA_PATH):
		svc.pve_data = _fallback_pve()


# 赢 / 输一场随机挑战（begin_pve → bind_battle → settle_pve）
func _play(svc, difficulty: String, won: bool = true) -> Dictionary:
	var b: Dictionary = svc.begin_pve(difficulty)
	if not bool(b.get("ok", false)):
		return b
	var sim := OutcomeSim.new()
	sim.winner_team = "A" if won else "B"
	_sims.append(sim)
	svc.bind_battle(str(b["run_id"]), sim)
	return svc.settle_pve(str(b["run_id"]), sim)


# 递归检查：可见文字控件字号下限；控件不横向溢出屏幕（check_vertical 时也不纵向溢出）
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
		elif c is TextEdit:
			has_text = true
		if has_text:
			var fs := c.get_theme_font_size("font_size")
			if fs < MIN_FONT:
				bad_font.append("%s=%d" % [c.name, fs])
		var r := c.get_global_rect()
		if not _inside_scroll(c):
			if r.position.x < -1.0 or r.end.x > VIEW.x + 1.0:
				overflow.append("%s x[%d,%d]" % [c.get_path(), int(r.position.x), int(r.end.x)])
			elif check_vertical and (r.position.y < -1.0 or r.end.y > VIEW.y + 1.0):
				overflow.append("%s y[%d,%d]" % [c.get_path(), int(r.position.y), int(r.end.y)])
		elif r.end.x > VIEW.x + 1.0 or r.position.x < -1.0:
			overflow.append("%s x[%d,%d] (in scroll)" % [c.get_path(), int(r.position.x), int(r.end.x)])
	for child in node.get_children():
		_walk(child, bad_font, overflow, check_vertical)


static func _inside_scroll(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _find(node: Node, node_name: String) -> Node:
	return node.find_child(node_name, true, false)


func _test_hub(locale: String) -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var r1: Dictionary = _play(svc, "easy")
	_check(bool(r1.get("ok", false)) and bool(r1.get("mark_gained", false)), "[%s] a saved easy win gives a mark (%s)" % [locale, r1])
	svc.take_unshown_rewards()
	svc.record_seen(["rattata", "raticate", "onix"])
	# 模拟冒险里孵出喵喵。
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("meowth")
		return {})
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	var events := {"pve": [], "ready": [], "practice": [], "back": 0, "sound": 0, "settings": []}
	hub.start_pve.connect(func(d: String) -> void: (events["pve"] as Array).append(d))
	hub.battle_ready.connect(func(b: Dictionary) -> void: (events["ready"] as Array).append(b))
	hub.start_practice.connect(func(team: Array) -> void: (events["practice"] as Array).append(team))
	hub.back_requested.connect(func() -> void: events["back"] = int(events["back"]) + 1)
	hub.ui_sound.connect(func(_id: String) -> void: events["sound"] = int(events["sound"]) + 1)
	hub.settings_imported.connect(func(st: Dictionary) -> void: (events["settings"] as Array).append(st))
	root.add_child(hub)
	await _frames()
	# 0508999 起图鉴 / 编队覆盖完整第一世代（151 形态）：进化线总数取自内容索引，不再写死 44
	var n_families: int = svc.content.families.size()
	var n_adventure: int = svc.content.adventure_roster.size()
	var n_forms: int = svc.content.forms.size()
	_check(n_families >= 81 and n_forms == preload("res://scripts/battle/roster_catalog.gd").load_default().forms.size(), "[%s] content covers Gen 1 (%d lines, %d forms)" % [locale, n_families, n_forms])
	_check(hub.summary_label.text == Loc.t("progress.hub.summary", {"unlocked": svc.content.starter_families.size() + 1, "families": n_adventure, "wins": 1}), "[%s] summary shows unlocked count and AI wins (%s)" % [locale, hub.summary_label.text])
	_check(not hub.notice_panel.visible, "[%s] no notice on a healthy save" % locale)
	_check(hub.find_child("Stages", true, false) == null and hub.find_child("Daily", true, false) == null, "[%s] no stage list / daily entries" % locale)
	_check_layout(hub, "[%s] hub home" % locale, true)
	_check_diff_visible(hub, "[%s] hub home" % locale)
	# 孵蛋进度 1/3 + 已计场次（简单）
	_check(hub.egg_progress_label.text == Loc.t("progress.hub.egg_progress", {"marks": 1}), "[%s] egg progress 1/3 (%s)" % [locale, hub.egg_progress_label.text])
	_check(hub.slot_chips[0].text == Loc.t("progress.difficulty.easy") and hub.slot_chips[1].text == "○" and hub.slot_chips[2].text == "○", "[%s] slot chips: easy counted, 2 open" % locale)
	_check(hub.quality_label.text == Loc.t("progress.hub.quality_line") and not hub.odds_panel.visible, "[%s] one-line quality hint, odds collapsed" % locale)
	for i in 3:
		_check(hub.diff_selector.get_item_text(i) == Loc.t("progress.difficulty." + SoloHub.DIFFICULTIES[i]), "[%s] difficulty option %d translated" % [locale, i])
	_check(hub.selected_difficulty == "normal" and hub.diff_hint.text == Loc.t("progress.hub.diff_hint", {"power": SoloHub.difficulty_power("normal"), "quality": 1}), "[%s] normal selected with its hint" % locale)
	_check(int(svc.quality_of("easy")) == 0 and int(svc.quality_of("normal")) == 1 and int(svc.quality_of("hard")) == 2, "[%s] quality 0 / 1 / 2" % locale)
	_check(not hub.abandon_button.visible, "[%s] no abandon button without an active run" % locale)
	# 展开概率
	hub.odds_button.pressed.emit()
	await _frames()
	_check(hub.odds_panel.visible and hub.odds_button.text == Loc.t("progress.hub.odds_hide"), "[%s] odds panel expands" % locale)
	var hard_odds: Dictionary = svc.next_egg_odds("hard")
	var easy_odds: Dictionary = svc.next_egg_odds("easy")
	_check((hub.odds_rows["hard"] as Label).text == Loc.t("progress.hub.odds_row", {"difficulty": Loc.t("progress.difficulty.hard"), "odds": SoloHub.odds_text(hard_odds)}) and (hub.odds_rows["hard"] as Label).text.contains("%d%%" % SoloHub.percent(float(hard_odds["rare"]))), "[%s] hard odds row from next_egg_odds (%s)" % [locale, (hub.odds_rows["hard"] as Label).text])
	_check(float(hard_odds["rare"]) > float(easy_odds["rare"]), "[%s] harder difficulty has better rare odds (%s vs %s)" % [locale, hard_odds, easy_odds])
	_check_layout(hub, "[%s] hub with odds open" % locale, true)
	_check_diff_visible(hub, "[%s] hub with odds open" % locale)
	hub.odds_button.pressed.emit()
	await _frames()
	_check(not hub.odds_panel.visible, "[%s] odds panel collapses" % locale)
	# 单人页只保留编队与图鉴入口
	_check(hub.touch.item_count() == 3 and hub.entries.has("Team") and hub.entries.has("Eggs") and hub.entries.has("Pokedex") and not hub.entries.has("Practice"), "[%s] secondary entries include team, eggs and dex" % locale)
	hub.back_button.pressed.emit()
	_check(int(events["back"]) == 1 and int(events["sound"]) >= 2, "[%s] back_requested + ui_sound" % locale)

	# 图鉴
	(hub.entries["Pokedex"]["button"] as Button).pressed.emit()
	await _frames()
	var dex: Control = hub.page
	_check(dex.cells.size() == n_forms, "[%s] pokedex lists all %d forms (%d)" % [locale, n_forms, dex.cells.size()])
	_check_layout(dex, "[%s] pokedex" % locale, false)
	var cat: Dictionary = dex.cells["meowth"]
	var rat: Dictionary = dex.cells["rattata"]
	var abra: Dictionary = dex.cells["abra"]
	_check((cat["state"] as Label).text == Loc.t("progress.dex.state.unlocked"), "[%s] unlocked state" % locale)
	_check((rat["state"] as Label).text == Loc.t("progress.dex.state.seen") and (rat["name"] as Label).text == Loc.pokemon_name("rattata"), "[%s] seen state shows name" % locale)
	_check((abra["state"] as Label).text == Loc.t("progress.dex.state.unseen") and (abra["name"] as Label).text == Loc.t("progress.dex.unknown_name"), "[%s] unseen state hides name" % locale)
	_check((abra["icon"] as TextureRect).modulate != (cat["icon"] as TextureRect).modulate and (rat["icon"] as TextureRect).modulate != (cat["icon"] as TextureRect).modulate, "[%s] three states visually distinct" % locale)
	(cat["button"] as Button).pressed.emit()
	await _frames()
	_check(dex.detail != null and _find(dex.detail, "Close") != null, "[%s] detail opens" % locale)
	_check_layout(dex.detail, "[%s] dex detail (unlocked, 3 stages)" % locale, true)
	var detail_text := _texts(dex.detail)
	_check(detail_text.contains(Loc.pokemon_name("meowth")) and detail_text.contains(Loc.t("pokedex.detail.source.egg")), "[%s] unlocked detail shows the name and the egg source" % locale)
	dex.open_detail("onix", false)
	await _frames()
	var onix_text := _texts(dex.detail)
	_check(onix_text.contains(Loc.t("pokedex.detail.source.egg")) and not onix_text.contains(Loc.t("progress.npc.hiker")), "[%s] v6: unlock source never names a stage / NPC" % locale)
	dex.open_detail("abra", false)
	await _frames()
	var unseen_text := _texts(dex.detail)
	_check(not unseen_text.contains(Loc.pokemon_name("abra")) and not unseen_text.contains(Loc.t("progress.npc.psychic")), "[%s] unseen detail hides name" % locale)
	_check_layout(dex.detail, "[%s] dex detail (unseen)" % locale, true)
	dex.close_detail()
	(_find(dex, "Back") as Button).pressed.emit()
	await _frames()

	# 编队
	(hub.entries["Team"]["button"] as Button).pressed.emit()
	await _frames()
	var picker: Control = hub.page
	_check(picker.entry_buttons.size() == n_adventure and not picker.entry_buttons.has("caterpie"), "[%s] team picker lists its %d adventure lines (%d)" % [locale, n_adventure, picker.entry_buttons.size()])
	_check_layout(picker, "[%s] team picker" % locale, false)
	var locked := 0
	for fam in picker.entry_buttons:
		if (picker.entry_buttons[fam] as Button).disabled:
			locked += 1
	_check(locked == n_adventure - svc.content.starter_families.size() - 1, "[%s] %d locked lines disabled (%d)" % [locale, n_adventure - svc.content.starter_families.size() - 1, locked])
	_check((picker.entry_buttons["onix"] as Button).text == Loc.t("pokedex.team.entry_locked", {"dex": "095", "name": Loc.pokemon_name("onix")}), "[%s] locked entry says it hatches from an egg, no stage (%s)" % [locale, (picker.entry_buttons["onix"] as Button).text])
	_check(not (picker.entry_buttons["gastly"] as Button).text.contains(Loc.pokemon_name("gastly")) and (picker.entry_buttons["gastly"] as Button).text.contains(Loc.t("progress.dex.unknown_name")), "[%s] team picker hides unseen locked lines" % locale)
	var team_before_detail: Array = picker.selected.duplicate()
	picker._open_detail("bulbasaur")
	await _frames()
	_check(picker.detail != null and _find(picker.detail, "Stat_hp") != null, "[%s] team info opens battle stats" % locale)
	_check(picker.selected == team_before_detail, "[%s] inspecting a Pokémon keeps unsaved team choices" % locale)
	_check_layout(picker.detail, "[%s] team info", true)
	(_find(picker.detail, "CloseDetail") as Button).pressed.emit()
	await _frames()
	_check(picker.detail == null, "[%s] team info closes back to picker" % locale)
	picker._open_detail("gastly")
	await _frames()
	_check(picker.detail != null and _find(picker.detail, "Stat_hp") == null and not _texts(picker.detail).contains(Loc.pokemon_name("gastly")), "[%s] locked unseen team info respects Pokédex visibility" % locale)
	picker._close_detail()
	var before: Array = picker.selected.duplicate()
	picker._select_species("onix")
	_check(picker.selected == before, "[%s] locked line cannot be selected" % locale)
	picker._choose_slot(2)
	picker._select_species("meowth")
	(_find(picker, "Save") as Button).pressed.emit()
	await _frames()
	_check(svc.get_team()[2] == "meowth" and hub.page == null, "[%s] team saved and picker closed (%s)" % [locale, svc.get_team()])

	# 奖励展示（写入成功后）：AI 挑战胜利（困难）：孵蛋印记 +1，当前 2/3
	_play(svc, "hard")
	hub._show_pending_rewards()
	await _frames()
	_check(hub.dialog != null and hub.dialog.kind == "rewards", "[%s] reward dialog shown after a saved win" % locale)
	var rtext := _texts(hub.dialog)
	var line := Loc.t("progress.reward.mark_line", {"name": Loc.t("progress.reward.pve_name", {"difficulty": Loc.t("progress.difficulty.hard")})})
	_check(rtext.contains(line) and rtext.contains(Loc.t("progress.reward.marks_now", {"marks": 2})) and rtext.contains(Loc.t("progress.reward.hint_marks", {"left": 1})), "[%s] reward dialog: win line, 2/3, win 1 more (%s)" % [locale, rtext])
	_check_layout(hub.dialog, "[%s] reward dialog" % locale, true)
	(_find(hub.dialog, "Close") as Button).pressed.emit()
	await _frames()
	_check(hub.dialog == null, "[%s] reward dialog closes" % locale)
	_check(hub.slot_chips[1].text == Loc.t("progress.difficulty.hard") and hub.egg_progress_label.text == Loc.t("progress.hub.egg_progress", {"marks": 2}), "[%s] hub shows 2/3 with easy + hard counted" % locale)

	# 存档管理从最外层进入
	var cloud = CloudSaveClient.new()
	cloud.setup(null, WebBridge.new())
	cloud.set_progress(svc)
	root.add_child(cloud)
	var saves = SaveManagement.new()
	saves.setup(svc, null, cloud)
	saves.settings_imported.connect(func(st: Dictionary) -> void: (events["settings"] as Array).append(st))
	root.add_child(saves)
	await _frames()
	_check(saves.export_button.text == Loc.t("progress.hub.export") and saves.import_button.text == Loc.t("progress.hub.import"), "[%s] top-level save management has export/import" % locale)
	_check(saves.cloud_button.text == Loc.t("progress.cloud.create") and saves.restore_button.text == Loc.t("progress.cloud.restore"), "[%s] cloud save controls shown" % locale)
	_check_layout(saves, "[%s] save management" % locale, true)
	cloud.api = CloudCreateApi.new()
	saves._create_cloud()
	await _frames()
	_check(cloud.code.length() == 32 and saves.dialog != null and saves.dialog.body_label.text.contains("aaaa-aaaa"), "[%s] create cloud save shows recovery code" % locale)
	(_find(saves.dialog, "Close") as Button).pressed.emit()
	await _frames()
	cloud.unlink()
	saves._open_export()
	await _frames()
	var exp_dialog: Control = saves.dialog
	var exported: String = exp_dialog.export_text
	_check(JSON.parse_string(exported) is Dictionary and exported.contains("creature-arena-save-export"), "[%s] export dialog has export JSON" % locale)
	_check(_find(exp_dialog, "SaveText") == null, "[%s] export dialog does not render large save text" % locale)
	_check_layout(exp_dialog, "[%s] export dialog" % locale, true)
	(_find(exp_dialog, "Close") as Button).pressed.emit()
	await _frames()

	# 导入：篡改 → 拒绝；正确 → 确认覆盖
	saves._open_import()
	await _frames()
	var imp: Control = saves.dialog
	_check(imp.buttons["Confirm"].disabled, "[%s] overwrite disabled before check" % locale)
	_check(_find(imp, "SaveText") == null, "[%s] import dialog does not open a text input" % locale)
	imp.set_import_text(exported.replace("meowth", "onix"))
	imp.check_import()
	_check(imp.buttons["Confirm"].disabled and imp.status_label.text == Loc.t("progress.import.error.checksum_mismatch"), "[%s] tampered import rejected (%s)" % [locale, imp.status_label.text])
	imp.set_import_text(exported)
	imp.check_import()
	_check(not imp.buttons["Confirm"].disabled and imp.status_label.text.contains(Loc.t("progress.import.overwrite_warning")), "[%s] valid import asks to confirm overwrite" % locale)
	# N10：校验后改动文本 → 作废已校验内容，必须重新检查
	imp.set_import_text(exported + " ")
	_check(imp.buttons["Confirm"].disabled and svc.store.pending_import.is_empty(), "[%s] N10: edited text invalidates the checked import" % locale)
	imp.confirm_import()
	_check(imp.status_label.text != Loc.t("progress.import.done"), "[%s] N10: cannot overwrite without re-checking" % locale)
	imp.set_import_text(exported)
	imp.check_import()
	_check_layout(imp, "[%s] import dialog" % locale, true)
	imp.confirm_import()
	_check(imp.status_label.text == Loc.t("progress.import.done") and (events["settings"] as Array).size() == 1, "[%s] import done, settings_imported emitted" % locale)
	(_find(imp, "Close") as Button).pressed.emit()
	await _frames()
	saves.queue_free()
	cloud.queue_free()

	# N8：编队错误显示原因，不显示"存档失败"
	(hub.entries["Team"]["button"] as Button).pressed.emit()
	await _frames()
	var picker2: Control = hub.page
	hub._on_team_confirmed(["charmander", "charmander", "squirtle"], picker2)
	_check(picker2.status_label.text == Loc.t("progress.team.error.duplicate"), "[%s] N8: team error shows its reason (%s)" % [locale, picker2.status_label.text])
	(_find(picker2, "Back") as Button).pressed.emit()
	await _frames()

	# 存档失败提示与重试
	mem.fail_writes = "quota_exceeded"
	var r: Dictionary = svc.set_team(["charmander", "squirtle", "meowth"] if svc.get_team() != ["charmander", "squirtle", "meowth"] else ["bulbasaur", "squirtle", "meowth"])
	_check(not bool(r["ok"]), "[%s] write fails while storage full" % locale)
	hub.refresh()
	await _frames()
	_check(hub.notice_panel.visible and hub.notice_label.text.contains(Loc.t("progress.save.failed")) and hub.notice_label.text.contains(Loc.t("progress.save.error.quota_exceeded")), "[%s] hub shows 'progress could not be saved'" % locale)
	_check(hub.retry_button.visible, "[%s] retry offered" % locale)
	_check_layout(hub, "[%s] hub with save-failed notice" % locale, true)
	_check_diff_visible(hub, "[%s] hub with save-failed notice" % locale)
	mem.fail_writes = ""
	hub.retry_button.pressed.emit()
	await _frames()
	_check(not hub.notice_panel.visible, "[%s] notice cleared after successful retry" % locale)
	# 加载提示（损坏回退）
	mem.data["creature_arena.save.v1"] = "broken"
	var svc2 = _service(mem)
	var hub2 = SoloHub.new()
	hub2.setup(svc2, null, FormIcons.new())
	root.add_child(hub2)
	await _frames()
	_check(hub2.notice_panel.visible and hub2.notice_label.text.contains(Loc.t("progress.notice.restored_from_backup")) and hub2.dismiss_button.visible, "[%s] backup-restore notice shown" % locale)
	_check_layout(hub2, "[%s] hub with restore notice" % locale, true)
	hub2.dismiss_button.pressed.emit()
	_check(not hub2.notice_panel.visible, "[%s] notice dismissed" % locale)
	# N4：存档来自更新版本 → 只读，导出按钮禁用，不提供重试
	var mem3 = Backends.MemoryBackend.new()
	mem3.data["creature_arena.save.v1"] = JSON.stringify({"format": "creature-arena-save", "schema_version": 99, "player_id": "ab".repeat(16), "revision": 3})
	var svc3 = _service(mem3)
	var hub3 = SoloHub.new()
	hub3.setup(svc3, null, FormIcons.new())
	root.add_child(hub3)
	await _frames()
	var saves3 = SaveManagement.new()
	saves3.setup(svc3, null)
	root.add_child(saves3)
	await _frames()
	_check(saves3.export_button.disabled and hub3.notice_label.text.contains(Loc.t("progress.notice.newer_version")) and not hub3.retry_button.visible, "[%s] N4: read-only newer save: export disabled, no retry" % locale)
	saves3._open_export()
	_check(saves3.dialog == null, "[%s] N4: export dialog not opened" % locale)
	saves3.queue_free()
	hub3.queue_free()
	# 单写者：另一页面持有写锁 → 本页只读（三档禁用并说明）；另一页关闭后自动恢复
	var lock := SwitchLock.new()
	var mem4 = Backends.MemoryBackend.new()
	var writer_svc = _service(mem4)
	_play(writer_svc, "normal")
	var svc4 = _service(mem4, lock)
	var hub4 = SoloHub.new()
	hub4.setup(svc4, null, FormIcons.new())
	var started4: Array = []
	hub4.battle_ready.connect(func(b: Dictionary) -> void: started4.append(b))
	root.add_child(hub4)
	await _frames()
	var easy_btn: Button = hub4.challenge_button
	_check(easy_btn.disabled and hub4.diff_selector.disabled, "[%s] read-only tab: challenge disabled" % locale)
	_check(hub4.notice_label.text.contains(Loc.t("progress.notice.other_tab_active")) and hub4.diff_hint.text == Loc.t("progress.hub.pve_readonly"), "[%s] read-only tab explains why" % locale)
	_check_layout(hub4, "[%s] read-only hub" % locale, true)
	hub4.choose_difficulty("easy")
	_check(hub4.page == null and svc4.active_run().is_empty(), "[%s] read-only tab cannot start a battle" % locale)
	lock.current = "writer"
	await _frames(3)
	_check(not easy_btn.disabled and not hub4.diff_selector.disabled and not hub4.notice_label.text.contains(Loc.t("progress.notice.other_tab_active")) and hub4.egg_progress_label.text == Loc.t("progress.hub.egg_progress", {"marks": 1}), "[%s] takeover: hub re-enables challenge after reloading (%s)" % [locale, hub4.egg_progress_label.text])
	hub4.queue_free()
	hub.queue_free()
	hub2.queue_free()
	await _frames()


# 难度下拉框与挑战按钮固定在滚动区外
func _check_diff_visible(hub: Control, where: String) -> void:
	var ok := true
	var info: Array = []
	for b in [hub.diff_selector, hub.challenge_button]:
		var r: Rect2 = b.get_global_rect()
		info.append("%s y[%d,%d]" % [b.name, int(r.position.y), int(r.end.y)])
		if not b.is_visible_in_tree() or _inside_scroll(b) or r.position.y < 0.0 or r.end.y > VIEW.y or r.size.y < 80.0:
			ok = false
	_check(ok, "%s: difficulty and challenge visible without scrolling (%s)" % [where, info])


func _press_difficulty(hub: Control, d: String) -> void:
	var index: int = SoloHub.DIFFICULTIES.find(d)
	hub.diff_selector.select(index)
	hub.diff_selector.item_selected.emit(index)
	hub.challenge_button.pressed.emit()


func _test_team_recommendations(locale: String) -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var opponents := ["charmander", "squirtle", "bulbasaur"]
	var config = BattleConfig.load_default()
	var starters := ["bulbasaur", "charmander", "squirtle"]
	var orders := TeamRecommendation.ranked_teams(svc.content, starters, opponents, config)
	_check(orders.size() == 6 and orders.front() == ["squirtle", "bulbasaur", "charmander"],
		"[%s] the starter team covers all opponents and can rotate all six positions" % locale)
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"].append_array(["articuno", "lapras", "growlithe", "mewtwo"])
		return {})
	var ranked := TeamRecommendation.ranked_teams(svc.content, svc.unlocked_families(), opponents, config)
	_check(ranked.front() == ["lapras", "bulbasaur", "mewtwo"],
		"[%s] raw base stat totals break ties between teams with full advantage coverage" % locale)
	_check(ranked.size() == 84 and ranked.all(func(team: Array) -> bool: return svc.validate_team(team, true) == ""),
		"[%s] only unlocked Adventure members are recommended, even with stronger full-roster unlocks" % locale)

	var preview := PvePreview.new()
	preview.setup(svc, null, {"difficulty": "normal", "encounter": {"solo": {"team": opponents}}})
	root.add_child(preview)
	await _frames()
	mem.fail_writes = "quota_exceeded"
	preview.recommend_button.pressed.emit()
	_check(svc.get_team() == starters and preview.recommendation_status.text.contains(Loc.t("progress.save.error.quota_exceeded")),
		"[%s] a genuine write failure keeps the old team and explains why" % locale)
	mem.fail_writes = ""
	var distinct_members := {}
	for i in 4:
		preview.recommend_button.pressed.emit()
		var team: Array = svc.get_team()
		var members := team.duplicate()
		members.sort()
		distinct_members[JSON.stringify(members)] = true
		_check(team == ranked[i] and preview.recommendation_status.text == Loc.t("progress.preview.recommend_applied"),
			"[%s] recommendation %d saves the next ranked team" % [locale, i + 1])
	_check(distinct_members.size() == 4, "[%s] successive recommendations change actual members" % locale)
	_check(_service(mem).get_team() == ranked[3], "[%s] the last recommendation survives reload" % locale)
	preview.queue_free()
	await _frames()


# 点难度 → 预览 → 返回保留 →"继续上一场"→ 开战；切换难度确认；放弃；契约回退信号 start_pve
func _test_pve_flow(locale: String) -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	var ready: Array = []
	var pve: Array = []
	hub.battle_ready.connect(func(b: Dictionary) -> void: ready.append(b))
	hub.start_pve.connect(func(d: String) -> void: pve.append(d))
	root.add_child(hub)
	await _frames()
	_press_difficulty(hub, "normal")
	await _frames()
	var prev: Control = hub.page
	var run: Dictionary = svc.active_run()
	_check(prev != null and prev.name == "PvePreview" and not hub.home.visible, "[%s] difficulty opens the opponent preview" % locale)
	_check(str(run.get("difficulty", "")) == "normal" and str(prev.begin.get("run_id", "")) == str(run.get("run_id", "-")), "[%s] begin_pve wrote the active run before the preview" % locale)
	var enc: Dictionary = prev.encounter()
	var team: Array = prev.enemy_team()
	var first_seed: int = int(prev.begin["seed"])
	_check(team.size() == 3 and prev.team_names.size() == 3 and prev.team_icons.size() == 3, "[%s] preview shows the 3 enemy members" % locale)
	_check(prev.own_team_names.size() == 3 and prev.own_team_title.text == Loc.t("progress.preview.own_team"), "[%s] preview shows the player team" % locale)
	_check(prev.npc_label.text == Loc.t(str(enc["npc_name_key"])) and prev.npc_label.text != "", "[%s] preview shows the NPC name (%s)" % [locale, prev.npc_label.text])
	var want_power: int = int(enc["power"]) if int(enc.get("power", 0)) > 0 else SoloHub.difficulty_power("normal")
	_check(prev.difficulty_label.text == Loc.t("progress.preview.difficulty", {"difficulty": Loc.t("progress.difficulty.normal"), "power": want_power, "quality": 1}), "[%s] preview shows difficulty, strength, quality (%s)" % [locale, prev.difficulty_label.text])
	var terrain: String = str(enc.get("terrain", ""))
	var want_terrain := Loc.t("progress.preview.terrain", {"terrain": Loc.terrain_name(terrain)}) if terrain != "" and terrain != "neutral" else Loc.t("progress.preview.terrain_none")
	_check(prev.terrain_label.text == want_terrain, "[%s] preview shows the terrain (%s)" % [locale, prev.terrain_label.text])
	_check(prev.reward_label.text == Loc.t("progress.preview.reward", {"marks": 0}) and not prev.resumed_label.visible, "[%s] preview shows the reward line" % locale)
	for i in 3:
		var fam: String = str(team[i])
		_check((prev.team_names[i] as Label).text == svc.family_display_name(fam), "[%s] enemy %s name (or ??? when unseen)" % [locale, fam])
		_check(svc.dex_state(svc.content.stage1_form(fam)) == "unseen" or svc.is_family_known(fam), "[%s] preview records nothing as seen (%s)" % [locale, fam])
	var seen_before: int = int(svc.dex_counts()["seen"])
	_check_layout(prev, "[%s] opponent preview" % locale, true)
	_check(int(svc.dex_counts()["seen"]) == seen_before, "[%s] preview does not change seen counts" % locale)
	# 返回：active_run 保留，主页对应难度显示"继续上一场"
	(_find(prev, "Back") as Button).pressed.emit()
	await _frames()
	_check(hub.page == null and hub.home.visible and svc.active_run().get("run_id", "") == run["run_id"], "[%s] back keeps the active run" % locale)
	_check(hub.diff_hint.text == Loc.t("progress.hub.diff_resume", {"npc": Loc.t(str(enc["npc_name_key"]))}) and hub.abandon_button.visible and hub.abandon_button.text == Loc.t("progress.hub.abandon", {"difficulty": Loc.t("progress.difficulty.normal")}), "[%s] resume hint + abandon button (%s)" % [locale, hub.diff_hint.text])
	_check_layout(hub, "[%s] hub with an active run" % locale, true)
	_check_diff_visible(hub, "[%s] hub with an active run" % locale)
	# 继续上一场：同一 run_id / 种子 / 敌队
	_press_difficulty(hub, "normal")
	await _frames()
	var prev2: Control = hub.page
	_check(prev2 != null and bool(prev2.begin.get("resumed", false)) and prev2.resumed_label.visible and str(prev2.begin["run_id"]) == str(run["run_id"]) and int(prev2.begin["seed"]) == first_seed and prev2.enemy_team() == team, "[%s] resume returns the same run, seed and team" % locale)
	_check(pve.is_empty(), "[%s] start_pve not emitted while battle_ready is connected" % locale)
	(_find(prev2, "EditTeam") as Button).pressed.emit()
	await _frames()
	var picker: Control = hub.page
	_check(picker != null and picker.name == "TeamPicker", "[%s] preview opens team editor" % locale)
	var changed_team := ["squirtle", "charmander", "bulbasaur"]
	picker.team_confirmed.emit(changed_team)
	await _frames()
	prev2 = hub.page
	_check(prev2 != null and prev2.name == "PvePreview" and svc.get_team() == changed_team and prev2.own_team_names[0].text == svc.content.family_name("squirtle"), "[%s] preview refreshes the edited team" % locale)
	(_find(prev2, "RecommendTeam") as Button).pressed.emit()
	var recommended: Array = svc.get_team()
	_check(svc.validate_team(recommended) == "", "[%s] recommendation saves an unlocked team" % locale)
	_check(prev2.recommendation_status.text == Loc.t("progress.preview.recommend_applied"), "[%s] recommendation confirms the save" % locale)
	for i in 3:
		_check(prev2.own_team_names[i].text == svc.content.family_name(str(recommended[i])), "[%s] recommended slot %d refreshes" % [locale, i])
	# 开战：发 battle_ready(begin_result) 一次（连点不重复）
	(_find(prev2, "Fight") as Button).pressed.emit()
	(_find(prev2, "Fight") as Button).pressed.emit()
	_check(ready.size() == 1 and str((ready[0] as Dictionary)["run_id"]) == str(run["run_id"]) and bool((ready[0] as Dictionary)["ok"]) and (ready[0] as Dictionary)["player_team"] == recommended, "[%s] fight emits the recommended team once" % locale)
	hub._close_page()
	await _frames()
	# 切换到另一难度：先确认放弃上一场
	_press_difficulty(hub, "hard")
	await _frames()
	_check(hub.dialog != null and hub.dialog.kind == "message" and hub.page == null and str(svc.active_run().get("difficulty", "")) == "normal", "[%s] switching difficulty asks first" % locale)
	_check_layout(hub.dialog, "[%s] switch confirm" % locale, true)
	(_find(hub.dialog, "Confirm") as Button).pressed.emit()
	await _frames()
	_check(hub.page != null and hub.page.name == "PvePreview" and str(svc.active_run().get("difficulty", "")) == "hard" and str(svc.active_run().get("run_id", "")) != str(run["run_id"]), "[%s] confirmed switch starts a new hard run" % locale)
	_check(int((svc.pve_stats()["normal"] as Dictionary).get("abandons", 0)) == 1, "[%s] the normal run counts as abandoned (%s)" % [locale, svc.pve_stats()])
	(_find(hub.page, "Back") as Button).pressed.emit()
	await _frames()
	# 放弃这一场
	hub.abandon_button.pressed.emit()
	await _frames()
	_check(hub.dialog != null and _texts(hub.dialog).contains(Loc.t("progress.hub.abandon_body")), "[%s] abandon asks for confirmation" % locale)
	(_find(hub.dialog, "Confirm") as Button).pressed.emit()
	await _frames()
	_check(svc.active_run().is_empty() and not hub.abandon_button.visible and hub.diff_hint.text == Loc.t("progress.hub.diff_hint", {"power": SoloHub.difficulty_power("hard"), "quality": 2}), "[%s] abandon clears the active run" % locale)
	hub.queue_free()
	# 契约流程：battle_ready 无人连接时，难度按钮直接发 start_pve(difficulty)，由 app_main 处理 begin_pve / 预览
	var hub2 = SoloHub.new()
	hub2.setup(svc, null, FormIcons.new())
	var pve2: Array = []
	hub2.start_pve.connect(func(d: String) -> void: pve2.append(d))
	root.add_child(hub2)
	await _frames()
	_press_difficulty(hub2, "easy")
	_check(pve2 == ["easy"] and hub2.page == null and svc.active_run().is_empty(), "[%s] without battle_ready: start_pve(easy) emitted, no begin_pve here" % locale)
	hub2.queue_free()
	await _frames()


# SoloSession.setup_pve：对手席位、种子、地形、画像、结算横幅、重赛；battle_screen 顶部条
func _test_session(locale: String) -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var cfg = BattleConfig.load_default()
	var made: Array = []
	var factory := func(_c, rng_seed: int):
		var fs := FakeSim.new()
		fs.rng_seed = rng_seed
		made.append(fs)
		return fs
	var begin: Dictionary = svc.begin_pve("hard")
	_check(bool(begin.get("ok", false)), "[%s] begin_pve(hard) ok (%s)" % [locale, begin.get("error", "")])
	var enc: Dictionary = begin["encounter"]
	var solo_enc: Dictionary = enc["solo"]
	var solo = SoloSession.new(cfg, factory)
	solo.setup_pve(svc, begin)
	var outcomes: Array = []
	solo.settled.connect(func(o: Dictionary) -> void: outcomes.append(o))
	solo.start()
	var sim: FakeSim = made[0]
	_check(solo.is_pve() and solo.run_id == str(begin["run_id"]) and sim.rng_seed == int(begin["seed"]), "[%s] session uses the run's seed (%d vs %d)" % [locale, sim.rng_seed, int(begin["seed"])])
	var spec: Dictionary = solo.match_spec()
	var seats: Array = spec.get("seats", [])
	_check(seats.size() == 2 and (seats[1] as Dictionary)["roster"] == solo_enc["team"] and (seats[0] as Dictionary)["roster"] == begin["player_team"], "[%s] match: player team vs encounter.solo.team" % locale)
	var bonus: Dictionary = solo_enc.get("seat_bonus", {})
	var want_stage: int = int(bonus.get("start_stage", 1))
	_check(int((seats[1] as Dictionary).get("start_stage", 1)) == want_stage and ((seats[1] as Dictionary).has("start_stage") == (want_stage > 1)), "[%s] seat bonus start_stage in match.seats[1] (%s)" % [locale, seats[1]])
	var mult: Dictionary = bonus.get("stat_mult", {}) if bonus.get("stat_mult", {}) is Dictionary else {}
	var non_default := mult.values().any(func(v) -> bool: return float(v) != 1.0)
	_check(((seats[1] as Dictionary).get("stat_mult", {}) == mult) if non_default else not (seats[1] as Dictionary).has("stat_mult"), "[%s] seat bonus stat_mult in match.seats[1] only when not default" % locale)
	_check(not (seats[0] as Dictionary).has("start_stage") and not (seats[0] as Dictionary).has("stat_mult"), "[%s] player seat has no bonus" % locale)
	# 加成字段与 PveRules.seat_fields 一致（内容方的规范化）
	var rules_script = load("res://scripts/progress/pve_rules.gd") if ResourceLoader.exists("res://scripts/progress/pve_rules.gd") else null
	if rules_script != null:
		var want: Dictionary = rules_script.seat_fields(bonus)
		var got := {}
		for k in ["start_stage", "stat_mult"]:
			if (seats[1] as Dictionary).has(k):
				got[k] = (seats[1] as Dictionary)[k]
		_check(got == want, "[%s] seat fields match PveRules.seat_fields (%s vs %s)" % [locale, got, want])
	_check(sim.calls.has(["set_tactics", "opponent", bool(solo_enc.get("tactics_enabled", true)), solo.resolve_profile(str(solo_enc.get("profile", "default")))]), "[%s] opponent tactics profile applied (%s)" % [locale, sim.calls])
	var terrain: String = str(enc.get("terrain", ""))
	var terrain_calls := sim.calls.filter(func(c: Array) -> bool: return c[0] == "set_terrain")
	if terrain != "" and terrain != "neutral":
		_check(terrain_calls == [["set_terrain", terrain, "opponent"]], "[%s] opponent opens with the encounter terrain (%s)" % [locale, terrain_calls])
	else:
		_check(terrain_calls.is_empty(), "[%s] no opening terrain when the encounter has none" % locale)
	_check(solo.pve_strip_text() == Loc.t("progress.battle.pve_strip", {"difficulty": Loc.t("progress.difficulty.hard"), "npc": Loc.t(str(enc["npc_name_key"]))}), "[%s] strip text: AI challenge · Hard · NPC (%s)" % [locale, solo.pve_strip_text()])
	# 战斗屏：顶部条 + 横幅
	var screen = BattleScreen.new()
	screen.view_factory = func() -> Node2D: return MockView.new()
	var hud := MockHud.new()
	screen.hud_factory = func() -> Control: return hud
	root.add_child(screen)
	screen.setup(solo, null)
	await _frames()
	# 8567ac4 / b176534：单人 AI 挑战不再在战场上悬浮信息条（对手信息在 HUD 左侧抽屉），也没有合作奖励面板
	_check(screen.coop_strip == null and screen.reward_panel == null, "[%s] battle screen floats no AI challenge strip over the field" % locale)
	# 对局中出场的敌方形态在对战结束时记为已遇见
	var enemy0: String = str((solo_enc["team"] as Array)[0])
	sim.queued.append({"type": "unit_spawned", "unit_id": "o1", "creature_id": enemy0})
	solo.update(0.1)
	_check(svc.active_run().get("run_id", "") == begin["run_id"], "[%s] mid-battle the run stays active (leave = resume later)" % locale)
	sim.finish("A")
	solo.update(0.1)
	screen._process(0.0)
	await _frames()
	_check(svc.is_form_seen(svc.content.stage1_form(enemy0)), "[%s] enemy seen once it appeared in battle" % locale)
	_check(outcomes.size() == 1 and bool(outcomes[0]["ok"]) and bool(outcomes[0]["won"]) and bool(outcomes[0]["mark_gained"]), "[%s] win settled via settle_pve (%s)" % [locale, outcomes])
	_check(solo.get_banner() == Loc.t("progress.battle.mark", {"marks": 1, "left": 2}) and hud.banner == solo.get_banner(), "[%s] banner: egg progress 1/3, win 2 more (%s)" % [locale, hud.banner])
	_check(svc.active_run().is_empty(), "[%s] settled run cleared" % locale)
	# 重赛：同一难度签发新的一场
	var old_run: String = solo.run_id
	solo.rematch()
	var sim2: FakeSim = made[1]
	_check(solo.run_id != old_run and solo.run_id == str(svc.active_run().get("run_id", "")) and solo.get_banner() == "", "[%s] rematch begins a new run (%s → %s)" % [locale, old_run, solo.run_id])
	await _frames()
	_check(screen.coop_strip == null and solo.pve_strip_text() != "", "[%s] rematch keeps the field clear; session still names the new opponent (%s)" % [locale, solo.pve_strip_text()])
	# 失败：不计进度，清空 active_run
	sim2.finish("B")
	solo.update(0.1)
	_check(solo.get_banner() == Loc.t("progress.battle.pve_lost") and svc.active_run().is_empty() and int((svc.pve_stats()["hard"] as Dictionary).get("losses", 0)) == 1 and int(svc.egg_marks()) == 1, "[%s] loss: no progress, run cleared (%s)" % [locale, solo.get_banner()])
	# 第二、三场胜利 → 第三场得蛋
	solo.rematch()
	(made[2] as FakeSim).finish("A")
	solo.update(0.1)
	_check(solo.get_banner() == Loc.t("progress.battle.mark", {"marks": 2, "left": 1}), "[%s] banner: egg progress 2/3, win 1 more (%s)" % [locale, solo.get_banner()])
	solo.rematch()
	(made[3] as FakeSim).finish("A")
	solo.update(0.1)
	var egg: Dictionary = outcomes[-1].get("egg", {})
	_check(not egg.is_empty() and solo.get_banner() == Loc.t("progress.battle.egg", {"egg": EggUi.egg_label(str(egg["tier"])), "duration": EggUi.duration_text(int(egg["duration_sec"]))}), "[%s] third win banner shows the egg (%s)" % [locale, solo.get_banner()])
	_check(solo.get_banner().contains(Loc.t("progress.egg.stars." + str(egg.get("tier", "common")))), "[%s] egg banner has tier stars" % locale)
	# 保存失败：横幅提示去单人中心重试，不报奖励
	solo.rematch()
	mem.fail_writes = "quota_exceeded"
	(made[4] as FakeSim).finish("A")
	solo.update(0.1)
	_check(solo.get_banner() == Loc.t("progress.battle.save_failed") and not bool(solo.last_outcome["ok"]) and bool(solo.last_outcome["retryable"]), "[%s] save failure: retry banner, no reward (%s)" % [locale, solo.get_banner()])
	mem.fail_writes = ""
	solo.dispose()
	screen.queue_free()
	# 真实战斗核心：带席位加成的 match 能构造（未知键不报错）
	var svc2 = _service(Backends.MemoryBackend.new())
	var b2: Dictionary = svc2.begin_pve("hard")
	var solo2 = SoloSession.new(cfg)
	solo2.setup_pve(svc2, b2)
	solo2.start()
	_check(solo2.sim != null and solo2.sim.has_method("advance"), "[%s] real core builds the PvE match" % locale)
	solo2.dispose()
	await _frames()


# 自检：检查器必须能发现过小字号与越界控件
func _test_layout_checker_self_test() -> void:
	var box := Control.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(box)
	var small := Label.new()
	small.text = "x"
	small.add_theme_font_size_override("font_size", 12)
	box.add_child(small)
	var wide := Label.new()
	wide.text = "y"
	wide.add_theme_font_size_override("font_size", 30)
	wide.position = Vector2(400, 0)
	wide.size = Vector2(500, 40)
	box.add_child(wide)
	await _frames()
	var bad_font: Array = []
	var overflow: Array = []
	_walk(box, bad_font, overflow, true)
	_check(bad_font.size() == 1 and overflow.size() == 1, "layout checker self-test catches small font and overflow (%s / %s)" % [bad_font, overflow])
	box.queue_free()
	await _frames()


func _texts(node: Node) -> String:
	var out: Array[String] = []
	for c in node.find_children("*", "Label", true, false):
		out.append((c as Label).text)
	return "|".join(out)


func _test_lazy_icons(locale: String) -> void:
	var svc = _service(Backends.MemoryBackend.new())
	var icons = FormIcons.new()
	var dex = PokedexScreen.new()
	dex.setup(svc, icons)
	root.add_child(dex)
	var n_forms: int = svc.content.forms.size()
	_check(icons.loads == 0 and icons.pending() == n_forms, "[%s] pokedex decodes no sprite while building (loads %d, pending %d)" % [locale, icons.loads, icons.pending()])
	await process_frame
	_check(icons.loads <= icons.per_frame, "[%s] icons load a few per frame (%d)" % [locale, icons.loads])
	for i in ceili(float(n_forms) / float(icons.per_frame)):
		await process_frame
	_check(icons.pending() == 0 and icons.loads == n_forms, "[%s] all icons eventually loaded once (%d)" % [locale, icons.loads])
	var tex: Texture2D = (dex.cells["charmander"]["icon"] as TextureRect).texture
	_check(tex is AtlasTexture and tex.get_width() <= 64, "[%s] icon is a single small frame (%s)" % [locale, tex])
	dex.queue_free()
	await process_frame
