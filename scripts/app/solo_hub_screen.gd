extends Control

# 单人中心：孵蛋、关卡挑战、每日挑战、图鉴、编队、立即练习、存档导出 / 导入、返回主菜单；
# 子页面（孵蛋 egg_screens.gd / 关卡列表（顶部含每日挑战）/ 图鉴 / 编队）在本屏内切换。
# 孵蛋入口显示：孵蛋印记 x/3、孵化中剩余时间、可孵化蛋数、背包蛋数；没有蛋时给出下一个可挑战的关卡（每秒刷新倒计时）。
# 每日挑战入口显示今日已计 x/3 与距 UTC 换日的剩余时间；未开放时写明开放条件。
# 对外信号：start_stage(stage_id)、start_practice(team)、back_requested、ui_sound(id)；
#   settings_imported(settings)：导入存档后带出存档里的设置（app_main 可选择应用）。
# 用法：hub = SoloHubScreen.new(); hub.setup(progress_service, bridge); add_child(hub)
#   进入时自动展示：已写入成功但尚未展示的孵蛋奖励（progress.take_unshown_rewards）、存档提示（损坏回退、合并、存储不可用…）、
#   孵蛋提示（老档规则变化说明 / 孵化器提示，progress.pending_tips → ack_tip，只展示一次）。
#   结算 / 保存失败时显示"本次进度无法保存"与"重试"（progress.retry_save，同一 battle_id 不会重复发放）。
# 奖励只来自进度服务的结算结果；本屏没有任何直接发放奖励的入口。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const StageSelectScreen := preload("res://scripts/app/stage_select_screen.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")
const EggScreens := preload("res://scripts/app/egg_screens.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal start_stage(stage_id: String)
signal start_practice(team: Array)
signal back_requested()
signal ui_sound(ui_id: String)
signal settings_imported(settings: Dictionary)

const NEWLINE := "\n"

var progress = null
var bridge = null
var icons = null
var home: Control
var page: Control = null           # 当前子页面（null = 主页）
var dialog: Control = null
var title_label: Label
var summary_label: Label
var notice_panel: PanelContainer
var notice_label: Label
var retry_button: Button
var dismiss_button: Button
var entries: Dictionary = {}       # name -> {button, title, hint}
var export_button: Button
var import_button: Button
var back_button: Button
var _tick := 0.0


func setup(p_progress, p_bridge = null, p_icons = null) -> void:
	progress = p_progress
	bridge = p_bridge
	icons = p_icons if p_icons != null else FormIcons.new()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	home = Control.new()
	home.name = "Home"
	home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(home)
	var col := UiStyle.make_screen_column(home, 16)
	title_label = UiStyle.make_label("", 52, UiStyle.WHITE)
	col.add_child(title_label)
	summary_label = UiStyle.make_label("", 26, UiStyle.MUTED)
	col.add_child(summary_label)
	notice_panel = UiStyle.make_panel()
	notice_panel.name = "Notice"
	col.add_child(notice_panel)
	var nv := UiStyle.make_vbox(10)
	notice_panel.add_child(nv)
	notice_label = UiStyle.make_label("", 24, UiStyle.GOLD)
	notice_label.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 60.0, 0)
	nv.add_child(notice_label)
	var nrow := UiStyle.make_hbox(10)
	nv.add_child(nrow)
	retry_button = UiStyle.make_button("", UiStyle.GOLD, 26, 80)
	retry_button.name = "Retry"
	retry_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	retry_button.pressed.connect(retry_save)
	nrow.add_child(retry_button)
	dismiss_button = UiStyle.make_button("", UiStyle.DIM, 26, 80)
	dismiss_button.name = "Dismiss"
	dismiss_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dismiss_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		progress.clear_notices()
		refresh())
	nrow.add_child(dismiss_button)
	_entry(col, "Eggs", UiStyle.GOLD, show_eggs, 124.0)
	var row1 := UiStyle.make_hbox(12)
	col.add_child(row1)
	_entry(row1, "Stages", UiStyle.PLAYER_ACCENT, show_stages, 124.0, true)
	_entry(row1, "Daily", UiStyle.GOLD, show_daily, 124.0, true)
	var row2 := UiStyle.make_hbox(12)
	col.add_child(row2)
	_entry(row2, "Team", UiStyle.GREEN, show_team, 124.0, true)
	_entry(row2, "Pokedex", UiStyle.LINK_ACCENT, show_pokedex, 124.0, true)
	_entry(col, "Practice", UiStyle.RIVAL_ACCENT, func() -> void: start_practice.emit(progress.get_team()), 100.0)
	var row := UiStyle.make_hbox(12)
	col.add_child(row)
	export_button = UiStyle.make_button("", UiStyle.DIM, 28, 88)
	export_button.name = "Export"
	export_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	export_button.pressed.connect(open_export)
	row.add_child(export_button)
	import_button = UiStyle.make_button("", UiStyle.DIM, 28, 88)
	import_button.name = "Import"
	import_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	import_button.pressed.connect(open_import)
	row.add_child(import_button)
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 88)
	back_button.name = "Back"
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	if progress.has_signal("changed"):
		progress.changed.connect(refresh)
	refresh()
	_show_pending_rewards()


func _process(delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()
	# 孵化倒计时 / 每日换日：主页可见时每秒刷新入口文字
	_tick += delta
	if _tick >= 1.0:
		_tick = 0.0
		if page == null and title_label != null:
			_refresh_egg_entries()
	# 单写者锁：另一页关闭后本页自动接手（服务会重新加载存档并发 changed → refresh）
	if progress != null and progress.has_method("poll"):
		progress.poll(delta)


func _entry(col: BoxContainer, id: String, accent: Color, action: Callable, height: float = 132.0, half: bool = false) -> void:
	var b := UiStyle.make_button("", accent, 34, height)
	b.name = id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(6)
	center.add_child(v)
	var t := UiStyle.make_label("", 32 if half else 36, UiStyle.WHITE)
	t.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(t)
	var h := UiStyle.make_label("", 22 if half else 24, accent)
	h.custom_minimum_size = Vector2((UiStyle.CONTENT_WIDTH - 12.0) * 0.5 - 30.0 if half else UiStyle.CONTENT_WIDTH - 60.0, 0)
	v.add_child(h)
	b.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		action.call())
	col.add_child(b)
	entries[id] = {"button": b, "title": t, "hint": h}


# ---------------------------------------------------------------- 文案与提示

func refresh() -> void:
	if title_label == null:
		return
	var content = progress.content
	var d: Dictionary = progress.data()
	var unlocked: int = (d.get("unlocked", []) as Array).size()
	var cleared: int = (d.get("stage_clears", {}) as Dictionary).size()
	var counts: Dictionary = progress.dex_counts()
	title_label.text = Loc.t("progress.hub.title")
	summary_label.text = Loc.t("progress.hub.summary", {"unlocked": unlocked, "families": content.families.size(), "cleared": cleared, "stages": content.stage_ids().size()})
	_set_entry("Stages", Loc.t("progress.hub.stages"), _next_stage_hint())
	_set_entry("Pokedex", Loc.t("progress.hub.dex"), Loc.t("progress.hub.dex_hint", {"unlocked": int(counts["unlocked"]), "seen": int(counts["seen"]), "total": content.forms.size()}))
	_set_entry("Team", Loc.t("progress.hub.team"), Loc.t("progress.hub.team_hint", {"names": content.family_list_text(progress.get_team())}))
	_set_entry("Practice", Loc.t("progress.hub.practice"), Loc.t("progress.hub.practice_hint"))
	_refresh_egg_entries()
	export_button.text = Loc.t("progress.hub.export")
	# 存档来自更新版本（只读）时内存里只是占位新档，不允许导出
	export_button.disabled = not progress.can_export()
	import_button.text = Loc.t("progress.hub.import")
	# 非写者（单人进度正在另一个页面使用）：关卡挑战与导入禁用，立即练习与导出可用
	import_button.disabled = not progress.can_import()
	(entries["Stages"]["button"] as Button).disabled = not progress.can_play_stages()
	back_button.text = Loc.t("progress.hub.back")
	retry_button.text = Loc.t("progress.save.retry")
	dismiss_button.text = Loc.t("progress.dialog.dismiss")
	_refresh_notice()
	if page != null and is_instance_valid(page):
		if page.has_method("refresh"):
			page.call("refresh")
		elif page.has_method("refresh_texts"):
			page.call("refresh_texts")


func _set_entry(id: String, title: String, hint: String) -> void:
	var e: Dictionary = entries[id]
	(e["title"] as Label).text = title
	(e["hint"] as Label).text = hint


# 孵蛋入口：印记 x/3 · 孵化中剩余 / 可孵化 / 背包；没有蛋时给出下一关。每日入口：今日已计 x/3 · 距换日
func _refresh_egg_entries() -> void:
	var sum: Dictionary = progress.egg_summary()
	var parts: Array[String] = [Loc.t("progress.hub.eggs_marks", {"marks": int(sum["marks"])})]
	var inc: Dictionary = sum["incubating"]
	if int(sum["ready"]) > 0:
		parts.append(Loc.t("progress.hub.eggs_ready", {"count": int(sum["ready"])}))
	elif not inc.is_empty():
		parts.append(Loc.t("progress.hub.eggs_incubating", {"time": EggUi.duration_text(int(inc["remaining_sec"]))}))
	if int(sum["queued"]) > 0:
		parts.append(Loc.t("progress.hub.eggs_bag", {"count": int(sum["queued"])}))
	if inc.is_empty() and int(sum["queued"]) == 0:
		parts.append(Loc.t("progress.hub.eggs_none"))
		var next: Dictionary = progress.next_challenge()
		parts.append(Loc.t("progress.hub.eggs_next", {"name": str(next["name"])}) if not next.is_empty() else Loc.t("progress.hub.eggs_all_done"))
	_set_entry("Eggs", Loc.t("progress.hub.eggs"), Loc.t("progress.hub.sep").join(parts))
	var daily_hint := ""
	if progress.daily_unlocked():
		var done := 0
		for ch in progress.daily_challenges():
			if bool((ch as Dictionary)["claimed"]):
				done += 1
		daily_hint = Loc.t("progress.hub.daily_hint", {"done": done, "left": EggUi.duration_text(int(progress.daily_reset_unix()) - int(progress.now_floor()))})
	else:
		daily_hint = Loc.t("progress.hub.daily_locked", {"stage": progress.content.stage_name(str(progress.content.daily_unlock_stage))})
	_set_entry("Daily", Loc.t("progress.hub.daily"), daily_hint)
	(entries["Daily"]["button"] as Button).disabled = not progress.can_play_stages() or not progress.daily_unlocked()


func _next_stage_hint() -> String:
	if not progress.can_play_stages():
		return Loc.t("progress.hub.stages_readonly")
	for sid in progress.stage_ids():
		if progress.stage_state(sid) == "available":
			return Loc.t("progress.hub.next_stage", {"npc": progress.content.npc_name(sid)})
	return Loc.t("progress.hub.all_cleared")


# 存档提示：保存失败（可重试）优先，其次损坏回退 / 合并 / 存储不可用等
func _refresh_notice() -> void:
	var kinds: Array = progress.notices.duplicate()
	var failed: bool = not progress.save_ok() or progress.has_unsettled()
	if failed and not kinds.has("save_failed"):
		kinds.push_front("save_failed")
	notice_panel.visible = not kinds.is_empty()
	var lines: Array[String] = []
	for k in kinds:
		var kind: String = str(k)
		if kind == "save_failed":
			lines.append(Loc.t("progress.save.failed"))
			var err: String = progress.last_error()
			if err != "":
				lines.append(Loc.t("progress.save.error." + err))
		else:
			lines.append(Loc.t("progress.notice." + kind))
	notice_label.text = NEWLINE.join(lines)
	notice_label.add_theme_color_override("font_color", UiStyle.RED if failed else UiStyle.GOLD)
	retry_button.visible = failed and progress.can_save() and (progress.has_unsettled() or progress.is_retryable(progress.last_error()))
	dismiss_button.visible = not failed


func retry_save() -> void:
	ui_sound.emit("ui_click")
	progress.retry_save()
	refresh()
	_show_pending_rewards()


func _show_pending_rewards() -> void:
	var rewards: Array = progress.take_unshown_rewards()
	if rewards.is_empty():
		_show_pending_tip()
		return
	var dlg := _open_dialog()
	dlg.show_rewards(progress, icons, rewards)
	dlg.eggs_requested.connect(show_eggs)
	dlg.closed.connect(_show_pending_tip.call_deferred)


# 孵蛋提示（规则变化 / 孵化器）：一次一个，玩家点"知道了"后记入存档，不再出现
func _show_pending_tip() -> void:
	if not is_inside_tree() or (dialog != null and is_instance_valid(dialog) and not dialog.is_queued_for_deletion()):
		return
	var tips: Array = progress.pending_tips()
	if tips.is_empty():
		return
	var dlg := _open_dialog()
	dlg.show_tip(str(tips[0]))
	dlg.tip_acknowledged.connect(func(tip_id: String) -> void:
		progress.ack_tip(tip_id)
		_show_pending_tip.call_deferred())


# ---------------------------------------------------------------- 子页面

func _open_page(next: Control) -> void:
	_close_page()
	page = next
	home.visible = false
	add_child(next)
	if dialog != null and is_instance_valid(dialog):
		move_child(dialog, get_child_count() - 1)


func _close_page() -> void:
	if page != null and is_instance_valid(page):
		page.queue_free()
		remove_child(page)
	page = null
	icons.clear_queue()
	home.visible = true
	refresh()


func show_stages(focus: String = "next") -> void:
	if not progress.can_play_stages():
		return
	var s: Control = StageSelectScreen.new()
	s.name = "StageSelect"
	s.setup(progress, icons, focus)
	s.start_stage.connect(func(sid: String) -> void: start_stage.emit(sid))
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func show_eggs() -> void:
	var s: Control = EggScreens.new()
	s.setup(progress, icons)
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	s.team_requested.connect(show_team)
	s.dex_requested.connect(func(form_id: String) -> void:
		show_pokedex()
		if page != null and page.has_method("open_detail"):
			page.call("open_detail", form_id, false))
	s.start_stage.connect(func(sid: String) -> void: start_stage.emit(sid))
	_open_page(s)


# 每日挑战：关卡列表顶部即每日挑战区（start_stage("daily:<UTC 日期>:<slot>")）
func show_daily() -> void:
	show_stages("daily")


func show_pokedex() -> void:
	var s: Control = PokedexScreen.new()
	s.name = "Pokedex"
	s.setup(progress, icons)
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func show_team() -> void:
	var s: Control = TeamPickerScreen.new()
	s.name = "TeamPicker"
	s.setup(icons, progress.get_team(), progress)
	s.team_confirmed.connect(_on_team_confirmed.bind(s))
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func _on_team_confirmed(team: Array, picker: Control) -> void:
	var res: Dictionary = progress.set_team(team)
	if bool(res.get("ok", false)):
		_close_page()
		return
	var code: String = str(res.get("error", "write_failed"))
	if progress.is_team_error(code):
		# 队伍本身不合法（不是存储问题）：说明原因，不提示存档失败
		picker.call("set_status", Loc.t("progress.team.error." + code))
		return
	# 写入失败：留在编队页并如实提示（内存中的队伍未改变）
	picker.call("set_status", Loc.t("progress.save.failed") + NEWLINE + Loc.t("progress.save.error." + code))


# ---------------------------------------------------------------- 存档导出 / 导入

func _open_dialog() -> Control:
	if dialog != null and is_instance_valid(dialog):
		dialog.queue_free()
		remove_child(dialog)
	var dlg: Control = SaveDialogs.new()
	dlg.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	dlg.closed.connect(func() -> void:
		dialog = null
		refresh())
	add_child(dlg)
	dialog = dlg
	return dlg


func open_export() -> void:
	if not progress.can_export():
		return
	ui_sound.emit("ui_click")
	_open_dialog().show_export(progress, bridge)


func open_import() -> void:
	if not progress.can_import():
		return
	ui_sound.emit("ui_click")
	var dlg := _open_dialog()
	dlg.show_import(progress)
	dlg.imported.connect(func() -> void:
		refresh()
		settings_imported.emit(progress.get_settings()))


func _on_locale_changed(_locale: String) -> void:
	refresh()
