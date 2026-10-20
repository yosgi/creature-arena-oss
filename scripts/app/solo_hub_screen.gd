extends Control

# 单人中心：关卡挑战、图鉴、编队、立即练习、存档导出 / 导入、返回主菜单；子页面（关卡列表 / 图鉴 / 编队）在本屏内切换。
# 对外信号：start_stage(stage_id)、start_practice(team)、back_requested、ui_sound(id)；
#   settings_imported(settings)：导入存档后带出存档里的设置（app_main 可选择应用）。
# 用法：hub = SoloHubScreen.new(); hub.setup(progress_service, bridge); add_child(hub)
#   进入时自动展示：已写入成功但尚未展示的首通奖励（progress.take_unshown_rewards）、存档提示（损坏回退、合并、存储不可用…）。
#   结算 / 保存失败时显示"本次进度无法保存"与"重试"（progress.retry_save，同一 battle_id 不会重复发放）。
# 奖励只来自进度服务的结算结果；本屏没有任何直接发放奖励的入口。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const StageSelectScreen := preload("res://scripts/app/stage_select_screen.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")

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
	_entry(col, "Stages", UiStyle.PLAYER_ACCENT, show_stages)
	_entry(col, "Pokedex", UiStyle.LINK_ACCENT, show_pokedex)
	_entry(col, "Team", UiStyle.GREEN, show_team)
	_entry(col, "Practice", UiStyle.RIVAL_ACCENT, func() -> void: start_practice.emit(progress.get_team()))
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
	# 单写者锁：另一页关闭后本页自动接手（服务会重新加载存档并发 changed → refresh）
	if progress != null and progress.has_method("poll"):
		progress.poll(delta)


func _entry(col: VBoxContainer, id: String, accent: Color, action: Callable) -> void:
	var b := UiStyle.make_button("", accent, 34, 132.0)
	b.name = id
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(6)
	center.add_child(v)
	var t := UiStyle.make_label("", 36, UiStyle.WHITE)
	t.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(t)
	var h := UiStyle.make_label("", 24, accent)
	h.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 60.0, 0)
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
		return
	var dlg := _open_dialog()
	dlg.show_rewards(progress, icons, rewards)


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


func show_stages() -> void:
	if not progress.can_play_stages():
		return
	var s: Control = StageSelectScreen.new()
	s.name = "StageSelect"
	s.setup(progress, icons)
	s.start_stage.connect(func(sid: String) -> void: start_stage.emit(sid))
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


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
