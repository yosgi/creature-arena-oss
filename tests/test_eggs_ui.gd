extends SceneTree

# 孵蛋界面的 headless 测试（docs/egg_hatching_progression.md 第 6 节验收 6；中英文各跑一遍）：
# - 竖屏 720×1280 逻辑像素（= 360 CSS px 宽）内：单人中心孵蛋入口（印记 x/3、孵化剩余时间、可孵化数、没有蛋时提示选难度）、
#   孵蛋页（印记、已计场次的难度、稀有保底"最多还差 N 颗"、孵化器蛋色 + 稀有度文字 + 星数 + 剩余时间、孵化按钮、背包）、
#   揭晓界面（无需滚动即可领取）、奖励对话框、规则变化提示 —— 不横向溢出（主页 / 揭晓 / 对话框也不纵向溢出），文字 >= 20。
# - 背包超过 9 颗只显示 9 颗并提示其余在队列；从蛋上滑动列表不会选中蛋，轻点才选中；两步"选中 → 放入孵化器"。
# - 孵化到时间后轻点孵化 → 揭晓动画可跳过 → 显示名字；揭晓前不出现宝可梦名字；重复点击不重复解锁。
# - 空背包时"去 AI 挑战"回到难度选择；老档升级提示"AI 挑战现已改为难度随机匹配"（pve_intro）只出现一次。
# - 全程零引擎 error / warning（含缺失的 Loc key）。
# 运行：godot --headless --path . -s res://tests/test_eggs_ui.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const SoloHub := preload("res://scripts/app/solo_hub_screen.gd")
const EggScreens := preload("res://scripts/app/egg_screens.gd")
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


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0
var now := 0
var now_ms := 100000
var _sims: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	EggUi.offset_override = 8 * 3600
	_run.call_deferred()


func _run() -> void:
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_hub_and_eggs(locale)
		await _test_empty_bag(locale)
		await _test_legacy_tip(locale)
	Loc.set_locale("en")
	_check(logger.lines.is_empty(), "no engine errors/warnings (incl. missing Loc keys): %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_eggs_ui: %d checks" % checks)
		quit(0)
	else:
		printerr("test_eggs_ui: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _clock() -> int:
	return now


func _ticks() -> int:
	return now_ms


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


# 进度服务（v6：begin_pve / settle_pve …）
func _service(mem):
	var svc = ProgressService.new(mem, null, _clock, _next_id)
	svc.ticks = _ticks
	svc.accepted_sim_scripts.append(OutcomeSim)
	svc.load_progress()
	_inject_pve(svc)
	return svc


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


# 赢一场随机挑战（begin_pve → bind_battle → settle_pve）
func _win(svc, difficulty: String) -> Dictionary:
	var b: Dictionary = svc.begin_pve(difficulty)
	var sim := OutcomeSim.new()
	_sims.append(sim)
	svc.bind_battle(str(b["run_id"]), sim)
	return svc.settle_pve(str(b["run_id"]), sim)


func _give_eggs(svc, tiers: Array) -> void:
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		for t in tiers:
			var seq: int = int(doc["egg_awards_count"])
			var tier: String = str(t)
			var fam := ""
			for f in svc.content.egg_tier_families(tier):
				if not EggRules.owned_families(doc).has(str(f)):
					fam = str(f)
					break
			(doc["eggs"] as Array).append({"egg_id": EggRules.egg_id_for(str(doc["player_id"]), seq), "seq": seq, "source_reward_id": "pve:%032x" % (0xfeed0000 + seq),
				"tier": tier, "family_id": fam, "commemorative": false, "duration_sec": svc.content.egg_tier_hatch_sec(tier),
				"awarded_at_utc": "2026-10-20T00:00:00Z", "started_at_utc": null, "ready_at_utc": null, "hatched_at_utc": null})
			doc["egg_awards_count"] = seq + 1
		return {})


# ---------------------------------------------------------------- 布局检查（同 test_progress_ui.gd）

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
		if has_text and c.get_theme_font_size("font_size") < MIN_FONT:
			bad_font.append("%s=%d" % [c.name, c.get_theme_font_size("font_size")])
		var r := c.get_global_rect()
		var in_scroll := _inside_scroll(c)
		if r.position.x < -1.0 or r.end.x > VIEW.x + 1.0:
			overflow.append("%s x[%d,%d]" % [c.get_path(), int(r.position.x), int(r.end.x)])
		elif check_vertical and not in_scroll and (r.position.y < -1.0 or r.end.y > VIEW.y + 1.0):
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


func _texts(node: Node) -> String:
	var out: Array[String] = []
	for c in node.find_children("*", "Label", true, false):
		if (c as Label).is_visible_in_tree():
			out.append((c as Label).text)
	return "|".join(out)


# ---------------------------------------------------------------- 输入（经视口，走 touch_list 手势判定）

func _mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(ev, true)


func _move(pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(ev, true)


func _drag(from: Vector2, to: Vector2) -> void:
	_mouse(from, true)
	var prev := from
	for i in range(1, 9):
		now_ms += 40
		var p := from.lerp(to, float(i) / 8.0)
		_move(p, p - prev)
		prev = p
	now_ms += 40
	_mouse(to, false)


func _tap(pos: Vector2) -> void:
	_mouse(pos, true)
	now_ms += 60
	_mouse(pos, false)
	now_ms += 1000


# ---------------------------------------------------------------- 用例

func _test_hub_and_eggs(locale: String) -> void:
	now = EggRules.unix_of("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	root.add_child(hub)
	await _frames()
	var eggs_hint: Label = hub.entries["Eggs"]["hint"]
	_check(eggs_hint.text.contains(Loc.t("progress.hub.eggs_marks", {"marks": 0})) and eggs_hint.text.contains(Loc.t("progress.hub.eggs_pick")), "[%s] hub: 0/3 marks and 'pick a difficulty' when there are no eggs (%s)" % [locale, eggs_hint.text])
	_check(hub.find_child("Daily", true, false) == null, "[%s] hub: no daily entry" % locale)
	_check_layout(hub, "[%s] hub home" % locale, true)
	# 任意难度、重复同难度都计数：三场胜利恰得 1 蛋，第四场 +1 印记
	for d in ["easy", "hard", "easy", "easy"]:
		_win(svc, d)
	_give_eggs(svc, ["common", "uncommon", "rare", "common", "common", "uncommon", "common", "common", "common", "uncommon"])
	hub.refresh()
	# 奖励对话框：印记 +1 与蛋（蛋色 + 稀有度文字 + 星数 + 孵化时长；不泄露宝可梦）
	hub._show_pending_rewards()
	await _frames()
	var dlg: Control = hub.dialog
	_check(dlg != null and dlg.kind == "rewards" and dlg.find_child("RewardEgg", true, false) != null, "[%s] rewards dialog shows the egg" % locale)
	var first_egg: Dictionary = (svc.data()["eggs"] as Array)[0]
	var dtext := _texts(dlg)
	_check(dtext.contains(EggUi.egg_label(str(first_egg["tier"]))) and not dtext.contains(Loc.pokemon_name(str(first_egg["family_id"]))), "[%s] rewards dialog: tier text + stars, no Pokémon name" % locale)
	_check_layout(dlg, "[%s] rewards dialog" % locale, true)
	(dlg.find_child("Close", true, false) as Button).pressed.emit()
	await _frames()
	# 孵化器提示（第一次获得蛋）
	_check(hub.dialog != null and hub.dialog.kind == "tip" and _texts(hub.dialog).contains(Loc.t("progress.tip.incubator.title")), "[%s] incubator tip after the first egg" % locale)
	_check_layout(hub.dialog, "[%s] incubator tip" % locale, true)
	(hub.dialog.find_child("Close", true, false) as Button).pressed.emit()
	await _frames(3)
	_check(hub.dialog == null and svc.pending_tips().is_empty(), "[%s] tip acknowledged once" % locale)
	_check(eggs_hint.text.contains(Loc.t("progress.hub.eggs_marks", {"marks": 1})) and eggs_hint.text.contains(Loc.t("progress.hub.eggs_bag", {"count": 11})), "[%s] hub: marks 1/3 + eggs in bag (%s)" % [locale, eggs_hint.text])
	# 孵蛋页
	(hub.entries["Eggs"]["button"] as Button).pressed.emit()
	await _frames(3)
	var page: Control = hub.page
	_check(page != null and page.name == "Eggs", "[%s] egg page opened" % locale)
	_check(page.marks_label.text.contains(Loc.t("progress.egg.marks", {"marks": 1})) and page.marks_hint.text == Loc.t("progress.egg.marks_hint", {"left": 2}), "[%s] marks 1/3 with hint" % locale)
	_check(page.counted_label.visible and page.counted_label.text == Loc.t("progress.egg.counted", {"list": Loc.t("progress.difficulty.easy")}), "[%s] counted win shows its difficulty (%s)" % [locale, page.counted_label.text])
	_check(page.pity_label.text == Loc.t("progress.egg.pity", {"count": svc.pity_remaining()}), "[%s] pity 'at most N more' shown (%s)" % [locale, page.pity_label.text])
	_check(page.cells.size() == 9 and page.bag_more.visible and page.bag_more.text == Loc.t("progress.egg.bag_more", {"count": 2}), "[%s] bag shows 9 eggs, 2 more in the queue" % locale)
	_check(page.inc_detail.text == Loc.t("progress.egg.incubator_empty") and page.place_button.disabled, "[%s] empty incubator explained; place disabled until an egg is selected" % locale)
	for eid in page.cells:
		var c: Dictionary = page.cells[eid]
		var egg: Dictionary = EggRules.find_egg(svc.data(), str(eid))
		_check((c["tier"] as Label).text == Loc.t("progress.egg.name", {"tier": EggUi.tier_name(str(egg["tier"]))}) and (c["stars"] as Label).text == EggUi.tier_stars(str(egg["tier"])) and (c["time"] as Label).text != "", "[%s] egg cell: tier text + stars + hatch time" % locale)
	_check(not _texts(page).contains(Loc.pokemon_name(str(first_egg["family_id"]))), "[%s] egg page never names unhatched Pokémon" % locale)
	_check_layout(page, "[%s] egg page" % locale, true)
	# 列表手势：从蛋中间起滑不选中；轻点才选中
	page.touch.clock_msec = _ticks
	var cell0: Control = page.cells.values()[4]["panel"]
	var center: Vector2 = cell0.get_global_rect().get_center()
	_drag(center, center - Vector2(0, 200))
	await _frames()
	_check(page.selected == "", "[%s] swiping from the middle of the bag does not select an egg" % locale)
	for i in 200:
		if not page.touch.step_inertia(0.05):
			break
	page.touch.reset_dedupe()
	page.scroll.scroll_vertical = 0
	await _frames()
	var target_id: String = page.cells.keys()[0]
	var cell_t: Control = page.cells[target_id]["panel"]
	_tap(cell_t.get_global_rect().get_center())
	await _frames()
	_check(page.selected == target_id and not page.place_button.disabled, "[%s] tap selects an egg, place enabled" % locale)
	page.place_button.pressed.emit()
	await _frames()
	var tier: String = str(EggRules.find_egg(svc.data(), target_id)["tier"])
	_check(page.inc_title.text == EggUi.egg_label(tier) and page.inc_time.text.contains(Loc.t("progress.egg.remaining", {"time": EggUi.duration_text(svc.content.egg_tier_hatch_sec(tier))})) and page.hatch_button.disabled, "[%s] incubator shows tier + stars + remaining time, hatch disabled (%s)" % [locale, page.inc_time.text])
	_check(page.cells.size() == 9 and page.bag_more.text == Loc.t("progress.egg.bag_more", {"count": 1}), "[%s] next queued egg appears in the bag" % locale)
	_check_layout(page, "[%s] egg page incubating" % locale, true)
	# 离线到时间 → 可孵化
	now += svc.content.egg_tier_hatch_sec(tier) + 1
	page._acc = 1.0
	page._process(0.0)
	await _frames()
	_check(not page.hatch_button.disabled and page.inc_time.text == Loc.t("progress.egg.ready"), "[%s] ready to hatch" % locale)
	hub._refresh_egg_entry()
	_check(eggs_hint.text.contains(Loc.t("progress.hub.eggs_ready", {"count": 1})), "[%s] hub shows eggs ready to hatch" % locale)
	var fam: String = str(EggRules.find_egg(svc.data(), target_id)["family_id"])
	page.hatch_button.pressed.emit()
	await _frames()
	var rv: Control = page.reveal
	_check(rv != null and not rv.revealed and not _texts(rv).contains(Loc.pokemon_name(fam)), "[%s] reveal animation starts without naming the Pokémon" % locale)
	_check(svc.is_family_unlocked(fam), "[%s] family unlocked in the same write, before the reveal" % locale)
	_check_layout(rv, "[%s] reveal (animating)" % locale, true)
	rv.skip()
	await _frames()
	_check(rv.revealed and rv.name_label.text == Loc.t("progress.egg.reveal.got", {"name": svc.content.family_name(fam)}) and rv.buttons.has("Team") and rv.buttons.has("Dex"), "[%s] skip reveals name, team and dex buttons" % locale)
	_check_layout(rv, "[%s] reveal result (no scrolling needed)" % locale, true)
	var unlocked_n: int = (svc.data()["unlocked"] as Array).size()
	(rv.buttons["Done"] as Button).pressed.emit()
	await _frames()
	page.hatch_current()
	_check(page.reveal == null and (svc.data()["unlocked"] as Array).size() == unlocked_n, "[%s] repeated hatch tap: no second reveal / unlock" % locale)
	# 揭晓动画 2–3 秒自然结束
	var res := {"ok": true, "family_id": "", "already": false}
	page._open_reveal("commemorative", res)
	await _frames()
	var rv2: Control = page.reveal
	rv2.advance(1.0)
	_check(not rv2.revealed, "[%s] still animating after 1 s" % locale)
	rv2.advance(1.5)
	_check(rv2.revealed and _texts(rv2).contains(Loc.t("progress.egg.reveal.memorial")), "[%s] animation ends within 2–3 s (keepsake egg text)" % locale)
	(rv2.buttons["Done"] as Button).pressed.emit()
	await _frames()
	(page.find_child("Back", true, false) as Button).pressed.emit()
	await _frames()
	hub.queue_free()
	await _frames()


# 空背包：孵蛋页"去 AI 挑战"回到单人中心的难度选择
func _test_empty_bag(locale: String) -> void:
	now = EggRules.unix_of("2026-10-20T10:00:00Z")
	var svc = _service(Backends.MemoryBackend.new())
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	root.add_child(hub)
	await _frames()
	hub.show_eggs()
	await _frames()
	var page: Control = hub.page
	_check(page.bag_empty.visible and page.next_button.visible and page.next_button.text == Loc.t("progress.egg.go_challenge") and not page.counted_label.visible, "[%s] empty bag offers 'play an AI challenge'" % locale)
	_check(page.inc_detail.text == Loc.t("progress.egg.incubator_none"), "[%s] no-egg incubator text talks about wins (%s)" % [locale, page.inc_detail.text])
	_check_layout(page, "[%s] empty egg page" % locale, true)
	page.next_button.pressed.emit()
	await _frames()
	_check(hub.page == null and hub.home.visible and (hub.diff_buttons["easy"]["button"] as Button).is_visible_in_tree(), "[%s] 'play an AI challenge' returns to the difficulty buttons" % locale)
	hub.queue_free()
	await _frames()


func _test_legacy_tip(locale: String) -> void:
	now = EggRules.unix_of("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var v1 := JSON.stringify({"format": "creature-arena-save", "schema_version": 1, "player_id": "12".repeat(16), "revision": 3, "updated_at": "2026-10-19T08:00:00Z",
		"unlocked": ["bulbasaur", "squirtle", "pikachu", "caterpie"], "seen": [], "stage_clears": {"stage_01": {"first_clear_at": "2026-10-18T01:00:00Z"}},
		"claimed_rewards": ["stage:stage_01:first_clear"], "settled_battles": [], "team": ["pikachu", "caterpie", "squirtle"], "settings": {}})
	mem.data[SaveStore.MAIN_KEY] = v1
	mem.data[SaveStore.BACKUP_KEY] = v1
	var svc = _service(mem)
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	root.add_child(hub)
	await _frames()
	# 老档升级：逐个展示一次性提示，其中必须有"AI 挑战现已改为难度随机匹配"
	var shown: Array = []
	var guard := 0
	while hub.dialog != null and hub.dialog.kind == "tip" and guard < 5:
		guard += 1
		var title: String = hub.dialog.title_label.text
		shown.append(title)
		if title == Loc.t("progress.tip.pve_intro.title"):
			_check(_texts(hub.dialog).contains(Loc.t("progress.tip.pve_intro.body")), "[%s] pve_intro tip explains the change" % locale)
			_check_layout(hub.dialog, "[%s] pve_intro tip" % locale, true)
		(hub.dialog.find_child("Close", true, false) as Button).pressed.emit()
		await _frames(3)
	_check(shown.has(Loc.t("progress.tip.pve_intro.title")), "[%s] upgraded save: 'AI challenges are now random by difficulty' shown (%s)" % [locale, shown])
	_check(hub.dialog == null and svc.pending_tips().is_empty(), "[%s] tips acknowledged" % locale)
	_check(svc.is_family_unlocked("pikachu") and hub.egg_progress_label.text == Loc.t("progress.hub.egg_progress", {"marks": int(svc.egg_marks())}), "[%s] upgraded save keeps unlocks; old clears give no wins" % locale)
	hub.queue_free()
	var hub2 = SoloHub.new()
	var svc2 = _service(mem)
	hub2.setup(svc2, null, FormIcons.new())
	root.add_child(hub2)
	await _frames()
	_check(hub2.dialog == null, "[%s] tip not shown again after reload" % locale)
	hub2.queue_free()
	await _frames()
