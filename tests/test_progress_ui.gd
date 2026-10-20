extends SceneTree

# 单人中心界面的 headless 测试（中英文各跑一遍）：
# - 布局：竖屏 720×1280 逻辑像素内无横向溢出（主页不纵向溢出）；所有可见文字字号 >= 20 逻辑像素
#   （按 canvas_items 拉伸到 360×640 时 >= 10 物理像素）。
# - 单人中心信号：start_stage（只对可挑战 / 已通关关卡）、start_practice(team)、back_requested、ui_sound。
# - 关卡列表显示 NPC 名字、队伍、建议强度、首通奖励（v5：孵蛋印记，不再直接解锁）、完成状态与锁定原因。
# - 图鉴 100 条三态 + 详情；头像按需加载（建屏时不解码，之后每帧少量）。
# - 编队只允许已解锁进化线；确认后写入存档。
# - 导出 / 导入对话框（校验、篡改提示、确认覆盖）、奖励展示、存档失败提示与重试。
# 运行：godot --headless --path . -s res://tests/test_progress_ui.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const SoloHub := preload("res://scripts/app/solo_hub_screen.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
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
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_hub(locale)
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


func _win(svc, sid: String) -> void:
	if not svc.accepted_sim_scripts.has(OutcomeSim):
		svc.accepted_sim_scripts.append(OutcomeSim)
	var b: Dictionary = svc.begin_stage(sid)
	var sim := OutcomeSim.new()
	_sims.append(sim)
	svc.bind_battle(str(b["battle_id"]), sim)
	svc.settle(sid, str(b["battle_id"]), sim)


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
	var svc = ProgressService.new(mem, null, Callable(), _next_id)
	svc.load_progress()
	_win(svc, "stage_01")
	svc.take_unshown_rewards()
	svc.record_seen(["rattata", "raticate", "onix"])
	# v5：进化线只能孵蛋获得；这里直接写入一条已孵出的 Caterpie 进化线（等价于孵化完成）
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("caterpie")
		return {})
	var hub = SoloHub.new()
	hub.setup(svc, null, FormIcons.new())
	var events := {"stage": [], "practice": [], "back": 0, "sound": 0, "settings": []}
	hub.start_stage.connect(func(sid: String) -> void: (events["stage"] as Array).append(sid))
	hub.start_practice.connect(func(team: Array) -> void: (events["practice"] as Array).append(team))
	hub.back_requested.connect(func() -> void: events["back"] = int(events["back"]) + 1)
	hub.ui_sound.connect(func(_id: String) -> void: events["sound"] = int(events["sound"]) + 1)
	hub.settings_imported.connect(func(s: Dictionary) -> void: (events["settings"] as Array).append(s))
	root.add_child(hub)
	await _frames()
	_check(hub.summary_label.text.contains("4") and hub.summary_label.text.contains("44"), "[%s] summary shows unlocked count (%s)" % [locale, hub.summary_label.text])
	_check(not hub.notice_panel.visible, "[%s] no notice on a healthy save" % locale)
	_check_layout(hub, "[%s] hub home" % locale, true)
	# 立即练习 / 返回
	(hub.entries["Practice"]["button"] as Button).pressed.emit()
	_check((events["practice"] as Array).size() == 1 and (events["practice"] as Array)[0] == svc.get_team(), "[%s] practice emits start_practice(team)" % locale)
	hub.back_button.pressed.emit()
	_check(int(events["back"]) == 1 and int(events["sound"]) >= 2, "[%s] back_requested + ui_sound" % locale)

	# 关卡列表
	(hub.entries["Stages"]["button"] as Button).pressed.emit()
	await _frames()
	var stages: Control = hub.page
	_check(stages != null and stages.name == "StageSelect" and not hub.home.visible, "[%s] stage list opened" % locale)
	_check_layout(stages, "[%s] stage list" % locale, false)
	var c1: Dictionary = stages.cards["stage_01"]
	var c2: Dictionary = stages.cards["stage_02"]
	var c5: Dictionary = stages.cards["stage_05"]
	_check((c1["npc"] as Label).text == Loc.t("progress.npc.bug_catcher") and (c1["status"] as Label).text == Loc.t("progress.stage.state.cleared"), "[%s] stage_01 shows NPC name and cleared state" % locale)
	_check((c1["reward"] as Label).text != (c2["reward"] as Label).text and (c2["reward"] as Label).text != "", "[%s] counted vs uncounted egg-mark reward shown differently" % locale)
	_check(((c2["team_names"] as Array)[0] as Label).text == Loc.pokemon_name("rattata"), "[%s] NPC team names shown" % locale)
	_check((c2["power"] as Label).text == Loc.t("progress.stage.power", {"power": 2}), "[%s] suggested strength shown" % locale)
	# S-h：未遇见的进化线不剧透（rattata 已遇见 → 显示名字；pidgey 未遇见 → ??? + 剪影）；首通奖励不再列出宝可梦
	_check(not (c2["reward"] as Label).text.contains(Loc.pokemon_name("rattata")) and not (c2["reward"] as Label).text.contains(Loc.pokemon_name("pidgey")), "[%s] v5: first-clear reward names no Pokémon (%s)" % [locale, (c2["reward"] as Label).text])
	_check(((c2["team_names"] as Array)[2] as Label).text == Loc.t("progress.dex.unknown_name") and ((c2["team_icons"] as Array)[2] as TextureRect).modulate != Color.WHITE and ((c2["team_icons"] as Array)[0] as TextureRect).modulate == Color.WHITE, "[%s] S-h: unseen NPC member shown as silhouette + ???" % locale)
	svc.record_seen(["pidgeotto"])
	stages.refresh()
	_check(((c2["team_names"] as Array)[2] as Label).text == Loc.pokemon_name("pidgey"), "[%s] S-h: name revealed once any form of the line was seen" % locale)
	_check((c5["button"] as Button).disabled and (c5["lock"] as Label).visible and (c5["lock"] as Label).text.contains(Loc.t("progress.npc.lass")), "[%s] locked stage disabled with reason" % locale)
	(c5["button"] as Button).pressed.emit()
	(c2["button"] as Button).pressed.emit()
	(c1["button"] as Button).pressed.emit()
	_check(events["stage"] == ["stage_02", "stage_01"], "[%s] start_stage only for open / cleared stages (%s)" % [locale, events["stage"]])
	(_find(stages, "Back") as Button).pressed.emit()
	await _frames()
	_check(hub.page == null and hub.home.visible, "[%s] back to hub" % locale)

	# 图鉴
	(hub.entries["Pokedex"]["button"] as Button).pressed.emit()
	await _frames()
	var dex: Control = hub.page
	_check(dex.cells.size() == 100, "[%s] pokedex lists 100 entries" % locale)
	_check_layout(dex, "[%s] pokedex" % locale, false)
	var cat: Dictionary = dex.cells["caterpie"]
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
	# 详情的具体字段（配招、属性、职业、来源…）由图鉴方的 tests/test_pokedex.gd 覆盖；这里只核对已解锁条目显示名字
	_check(detail_text.contains(Loc.pokemon_name("caterpie")), "[%s] unlocked detail shows the name" % locale)
	dex.open_detail("abra", false)
	await _frames()
	var unseen_text := _texts(dex.detail)
	_check(not unseen_text.contains(Loc.pokemon_name("abra")) and not unseen_text.contains(Loc.t("progress.npc.psychic")), "[%s] v5: unseen detail hides name; unlock source is no longer a stage" % locale)
	_check_layout(dex.detail, "[%s] dex detail (unseen)" % locale, true)
	dex.close_detail()
	(_find(dex, "Back") as Button).pressed.emit()
	await _frames()

	# 编队
	(hub.entries["Team"]["button"] as Button).pressed.emit()
	await _frames()
	var picker: Control = hub.page
	_check(picker.entry_buttons.size() == 44, "[%s] team picker lists 44 lines" % locale)
	_check_layout(picker, "[%s] team picker" % locale, false)
	var locked := 0
	for fam in picker.entry_buttons:
		if (picker.entry_buttons[fam] as Button).disabled:
			locked += 1
	_check(locked == 40, "[%s] 40 locked lines disabled (%d)" % [locale, locked])
	_check(not (picker.entry_buttons["onix"] as Button).text.contains(Loc.t("progress.npc.hiker")), "[%s] v5: locked entry no longer names a stage" % locale)
	_check((picker.entry_buttons["onix"] as Button).text.contains(Loc.pokemon_name("onix")) and not (picker.entry_buttons["abra"] as Button).text.contains(Loc.pokemon_name("abra")) and (picker.entry_buttons["abra"] as Button).text.contains(Loc.t("progress.dex.unknown_name")), "[%s] S-h: team picker hides unseen locked lines (seen Onix named, unseen Abra ???)" % locale)
	var before: Array = picker.selected.duplicate()
	picker._select_species("onix")
	_check(picker.selected == before, "[%s] locked line cannot be selected" % locale)
	picker._choose_slot(2)
	picker._select_species("caterpie")
	(_find(picker, "Save") as Button).pressed.emit()
	await _frames()
	_check(svc.get_team()[2] == "caterpie" and hub.page == null, "[%s] team saved and picker closed (%s)" % [locale, svc.get_team()])

	# 奖励展示（写入成功后）：印记 +1
	_win(svc, "stage_02")
	hub._show_pending_rewards()
	await _frames()
	_check(hub.dialog != null and hub.dialog.kind == "rewards", "[%s] reward dialog shown after a saved clear" % locale)
	_check(_texts(hub.dialog).contains(Loc.t("progress.reward.mark_line", {"name": svc.content.stage_name("stage_02")})) and _texts(hub.dialog).contains(Loc.t("progress.reward.marks_now", {"marks": 2})), "[%s] reward dialog shows the egg mark and 2/3" % locale)
	_check_layout(hub.dialog, "[%s] reward dialog" % locale, true)
	(_find(hub.dialog, "Close") as Button).pressed.emit()
	await _frames()
	_check(hub.dialog == null, "[%s] reward dialog closes" % locale)

	# 导出
	hub.open_export()
	await _frames()
	var exp_dialog: Control = hub.dialog
	var exported: String = exp_dialog.text_box.text
	_check(JSON.parse_string(exported) is Dictionary and exported.contains("creature-arena-save-export"), "[%s] export dialog shows export JSON" % locale)
	_check_layout(exp_dialog, "[%s] export dialog" % locale, true)
	(_find(exp_dialog, "Close") as Button).pressed.emit()
	await _frames()

	# 导入：篡改 → 拒绝；正确 → 确认覆盖
	hub.open_import()
	await _frames()
	var imp: Control = hub.dialog
	_check(imp.buttons["Confirm"].disabled, "[%s] overwrite disabled before check" % locale)
	imp.text_box.text = exported.replace("caterpie", "onix")
	imp.check_import()
	_check(imp.buttons["Confirm"].disabled and imp.status_label.text == Loc.t("progress.import.error.checksum_mismatch"), "[%s] tampered import rejected (%s)" % [locale, imp.status_label.text])
	imp.text_box.text = exported
	imp.check_import()
	_check(not imp.buttons["Confirm"].disabled and imp.status_label.text.contains(Loc.t("progress.import.overwrite_warning")), "[%s] valid import asks to confirm overwrite" % locale)
	# N10：校验后改动文本 → 作废已校验内容，必须重新检查
	imp.text_box.text = exported + " "
	imp.text_box.text_changed.emit()
	_check(imp.buttons["Confirm"].disabled and svc.store.pending_import.is_empty(), "[%s] N10: edited text invalidates the checked import" % locale)
	imp.confirm_import()
	_check(imp.status_label.text != Loc.t("progress.import.done"), "[%s] N10: cannot overwrite without re-checking" % locale)
	imp.text_box.text = exported
	imp.check_import()
	_check_layout(imp, "[%s] import dialog" % locale, true)
	imp.confirm_import()
	_check(imp.status_label.text == Loc.t("progress.import.done") and (events["settings"] as Array).size() == 1, "[%s] import done, settings_imported emitted" % locale)
	(_find(imp, "Close") as Button).pressed.emit()
	await _frames()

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
	var r: Dictionary = svc.set_team(["charmander", "squirtle", "caterpie"] if svc.get_team() != ["charmander", "squirtle", "caterpie"] else ["bulbasaur", "squirtle", "caterpie"])
	_check(not bool(r["ok"]), "[%s] write fails while storage full" % locale)
	hub.refresh()
	await _frames()
	_check(hub.notice_panel.visible and hub.notice_label.text.contains(Loc.t("progress.save.failed")) and hub.notice_label.text.contains(Loc.t("progress.save.error.quota_exceeded")), "[%s] hub shows 'progress could not be saved'" % locale)
	_check(hub.retry_button.visible, "[%s] retry offered" % locale)
	_check_layout(hub, "[%s] hub with save-failed notice" % locale, true)
	mem.fail_writes = ""
	hub.retry_button.pressed.emit()
	await _frames()
	_check(not hub.notice_panel.visible, "[%s] notice cleared after successful retry" % locale)
	# 加载提示（损坏回退）
	mem.data["creature_arena.save.v1"] = "broken"
	var svc2 = ProgressService.new(mem, null, Callable(), _next_id)
	svc2.load_progress()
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
	mem3.data["creature_arena.save.v1"] = JSON.stringify({"format": "creature-arena-save", "schema_version": 3, "player_id": "ab".repeat(16), "revision": 3})
	var svc3 = ProgressService.new(mem3, null, Callable(), _next_id)
	svc3.load_progress()
	var hub3 = SoloHub.new()
	hub3.setup(svc3, null, FormIcons.new())
	root.add_child(hub3)
	await _frames()
	_check(hub3.export_button.disabled and hub3.notice_label.text.contains(Loc.t("progress.notice.newer_version")) and not hub3.retry_button.visible, "[%s] N4: read-only newer save: export disabled, no retry" % locale)
	hub3.open_export()
	_check(hub3.dialog == null, "[%s] N4: export dialog not opened" % locale)
	hub3.queue_free()
	# 单写者：另一页面持有写锁 → 本页只读；另一页关闭后自动恢复
	var lock := SwitchLock.new()
	var mem4 = Backends.MemoryBackend.new()
	var writer_svc = ProgressService.new(mem4, null, Callable(), _next_id)
	writer_svc.load_progress()
	_win(writer_svc, "stage_01")
	var svc4 = ProgressService.new(mem4, null, Callable(), _next_id, lock)
	svc4.load_progress()
	var hub4 = SoloHub.new()
	hub4.setup(svc4, null, FormIcons.new())
	root.add_child(hub4)
	await _frames()
	var stages_btn: Button = hub4.entries["Stages"]["button"]
	_check(stages_btn.disabled and hub4.import_button.disabled and not hub4.export_button.disabled and not (hub4.entries["Practice"]["button"] as Button).disabled, "[%s] read-only tab: stages / import disabled, practice / export enabled" % locale)
	_check(hub4.notice_label.text.contains(Loc.t("progress.notice.other_tab_active")) and (hub4.entries["Stages"]["hint"] as Label).text == Loc.t("progress.hub.stages_readonly"), "[%s] read-only tab explains why" % locale)
	_check_layout(hub4, "[%s] read-only hub" % locale, true)
	hub4.show_stages()
	_check(hub4.page == null, "[%s] read-only tab cannot open stage list" % locale)
	lock.current = "writer"
	await _frames(3)
	_check(not stages_btn.disabled and not hub4.import_button.disabled and not hub4.notice_label.text.contains(Loc.t("progress.notice.other_tab_active")) and svc4.is_stage_cleared("stage_01"), "[%s] takeover: hub re-enables stages after reloading" % locale)
	# 每日挑战入口停在列表顶部的每日挑战区；关卡入口滚到下一个可挑战关卡
	hub4.show_daily()
	await _frames(4)
	var daily_page: Control = hub4.page
	_check(daily_page != null and str(daily_page.focus) == "daily" and int(daily_page.scroll.scroll_vertical) == 0, "[%s] daily entry opens at the daily section" % locale)
	hub4._close_page()
	hub4.show_stages()
	await _frames(4)
	var stage_page: Control = hub4.page
	_check(stage_page != null and str(stage_page.focus) == "next", "[%s] stages entry focuses the next stage" % locale)
	hub4._close_page()
	hub4.queue_free()
	hub.queue_free()
	hub2.queue_free()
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
	var svc = ProgressService.new(Backends.MemoryBackend.new(), null, Callable(), _next_id)
	svc.load_progress()
	var icons = FormIcons.new()
	var dex = PokedexScreen.new()
	dex.setup(svc, icons)
	root.add_child(dex)
	_check(icons.loads == 0 and icons.pending() == 100, "[%s] pokedex decodes no sprite while building (loads %d, pending %d)" % [locale, icons.loads, icons.pending()])
	await process_frame
	_check(icons.loads <= icons.per_frame, "[%s] icons load a few per frame (%d)" % [locale, icons.loads])
	for i in 30:
		await process_frame
	_check(icons.pending() == 0 and icons.loads == 100, "[%s] all icons eventually loaded once (%d)" % [locale, icons.loads])
	var tex: Texture2D = (dex.cells["charmander"]["icon"] as TextureRect).texture
	_check(tex is AtlasTexture and tex.get_width() <= 64, "[%s] icon is a single small frame (%s)" % [locale, tex])
	dex.queue_free()
	await process_frame
