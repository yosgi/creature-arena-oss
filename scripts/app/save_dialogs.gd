extends Control

# 单人中心的覆盖层对话框（铺满父控件，半透明遮罩 + 居中面板，拦截下层点击）：
# - show_message(title, body, buttons)：通用提示；buttons 为 [{text, accent, action: Callable, name}]
# - show_export(progress, bridge)：导出存档文本，可复制 / 下载（Web）/ 保存到 user://（桌面）
# - show_import(progress)：粘贴 → 校验（格式 / 版本 / checksum）→ 摘要 → 二次确认覆盖 → 写入
# - show_rewards(progress, icons, rewards)：孵蛋奖励（印记 +1 / 获得的蛋：蛋色 + 稀有度文字 + 星数 + 孵化时长；只展示已写入成功的奖励）
# - show_tip(tip_id)：孵蛋规则变化（老档升级）/ 孵化器提示；关闭时发 tip_acknowledged(tip_id)
# 文案全部经 Loc（progress.json），字体 Loc.font()；720×1280 基准下正文 >= 26，最小 22（360×640 时 11 物理像素）。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal closed()
signal imported()
signal ui_sound(ui_id: String)
signal eggs_requested()
signal tip_acknowledged(tip_id: String)

const PANEL_WIDTH := 640.0
const EXPORT_FILE := "creature-arena-save.json"
const DESKTOP_EXPORT_DIR := "user://exports"
const NEWLINE := "\n"

var kind := ""
var panel: PanelContainer
var col: VBoxContainer
var title_label: Label
var body_label: Label
var status_label: Label
var text_box: TextEdit
var buttons: Dictionary = {}       # name -> Button
var progress = null
var bridge = null
var export_text := ""


func _init() -> void:
	name = "SaveDialog"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = UiStyle.make_panel()
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	col = UiStyle.make_vbox(16)
	panel.add_child(col)
	title_label = UiStyle.make_label("", 36, UiStyle.GOLD)
	title_label.name = "Title"
	col.add_child(title_label)
	body_label = UiStyle.make_label("", 26, UiStyle.WHITE)
	body_label.name = "Body"
	body_label.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 0)
	col.add_child(body_label)


func close() -> void:
	ui_sound.emit("ui_click")
	closed.emit()
	queue_free()


func _add_button(id: String, text: String, accent: Color, action: Callable, height: float = 92.0) -> Button:
	var b := UiStyle.make_button(text, accent, 30, height)
	b.name = id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		if action.is_valid():
			action.call())
	buttons[id] = b
	return b


func _add_status() -> void:
	status_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	status_label.name = "Status"
	status_label.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 0)
	col.add_child(status_label)


func _add_text_box(editable: bool) -> void:
	text_box = TextEdit.new()
	text_box.name = "SaveText"
	text_box.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 300)
	text_box.editable = editable
	text_box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_box.add_theme_font_override("font", Loc.font())
	text_box.add_theme_font_size_override("font_size", 22)
	col.add_child(text_box)


# 存档里的 UTC 时间（YYYY-MM-DDTHH:MM:SSZ）→ 人读文本：只在展示层转换为 UTC+8 并明确标注
const DISPLAY_OFFSET_SECONDS := 8 * 3600


static func format_time(iso: String) -> String:
	if iso == "" or iso == "1970-01-01T00:00:00Z":
		return Loc.t("progress.time_unknown")
	var unix := Time.get_unix_time_from_datetime_string(iso.trim_suffix("Z"))
	var local := Time.get_datetime_string_from_unix_time(unix + DISPLAY_OFFSET_SECONDS, true)
	return Loc.t("progress.time_utc8", {"time": local.substr(0, 16)})


# ---------------------------------------------------------------- 通用提示

func show_message(title: String, body: String, button_specs: Array = []) -> void:
	kind = "message"
	title_label.text = title
	body_label.text = body
	if button_specs.is_empty():
		button_specs = [{"name": "Close", "text": Loc.t("progress.dialog.close"), "accent": UiStyle.DIM}]
	for spec in button_specs:
		var s: Dictionary = spec
		var action: Callable = s.get("action", Callable())
		var keep_open: bool = bool(s.get("keep_open", false))
		var b := _add_button(str(s.get("name", "Button")), str(s.get("text", "")), s.get("accent", UiStyle.LINK_ACCENT), func() -> void:
			if action.is_valid():
				action.call()
			if not keep_open:
				closed.emit()
				queue_free())
		col.add_child(b)


# ---------------------------------------------------------------- 导出

func show_export(p_progress, p_bridge = null) -> void:
	kind = "export"
	progress = p_progress
	bridge = p_bridge
	title_label.text = Loc.t("progress.export.title")
	body_label.text = Loc.t("progress.export.body")
	var res: Dictionary = progress.export_text()
	export_text = str(res.get("text", ""))
	_add_text_box(false)
	text_box.text = export_text
	_add_status()
	if not bool(res.get("ok", false)):
		status_label.text = Loc.t("progress.export.readonly" if str(res.get("error", "")) == "newer_version" else "progress.export.failed")
	var row := UiStyle.make_hbox(12)
	col.add_child(row)
	row.add_child(_add_button("Copy", Loc.t("progress.export.copy"), UiStyle.LINK_ACCENT, _copy_export))
	row.add_child(_add_button("Download", Loc.t("progress.export.download") if OS.has_feature("web") else Loc.t("progress.export.save_file"), UiStyle.GREEN, _download_export))
	col.add_child(_add_button("Close", Loc.t("progress.dialog.close"), UiStyle.DIM, close))


func _copy_export() -> void:
	if export_text == "":
		return
	if bridge != null and bridge.has_method("copy_to_clipboard"):
		if bridge.has_signal("copy_finished") and not bridge.is_connected("copy_finished", _on_copy_finished):
			bridge.connect("copy_finished", _on_copy_finished, CONNECT_ONE_SHOT)
		bridge.copy_to_clipboard(export_text)
		return
	var ok := DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	if ok:
		DisplayServer.clipboard_set(export_text)
	_on_copy_finished(ok)


func _on_copy_finished(ok: bool) -> void:
	if is_instance_valid(status_label):
		status_label.text = Loc.t("progress.export.copied" if ok else "progress.export.copy_failed")


func _download_export() -> void:
	if export_text == "":
		return
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(export_text.to_utf8_buffer(), EXPORT_FILE, "application/json")
		status_label.text = Loc.t("progress.export.downloaded")
		return
	DirAccess.make_dir_recursive_absolute(DESKTOP_EXPORT_DIR)
	var path := "%s/%s" % [DESKTOP_EXPORT_DIR, EXPORT_FILE]
	var f := FileAccess.open(path, FileAccess.WRITE)
	var ok := f != null and f.store_string(export_text)
	if f != null:
		f.close()
	status_label.text = Loc.t("progress.export.saved_to", {"path": ProjectSettings.globalize_path(path)}) if ok else Loc.t("progress.export.copy_failed")


# ---------------------------------------------------------------- 导入

func show_import(p_progress) -> void:
	kind = "import"
	progress = p_progress
	title_label.text = Loc.t("progress.import.title")
	body_label.text = Loc.t("progress.import.body")
	_add_text_box(true)
	text_box.text_changed.connect(_on_import_text_changed)
	_add_status()
	var row := UiStyle.make_hbox(12)
	col.add_child(row)
	row.add_child(_add_button("Check", Loc.t("progress.import.check"), UiStyle.LINK_ACCENT, check_import))
	row.add_child(_add_button("Confirm", Loc.t("progress.import.confirm"), UiStyle.RED, confirm_import))
	col.add_child(_add_button("Close", Loc.t("progress.dialog.cancel"), UiStyle.DIM, func() -> void:
		progress.cancel_import()
		closed.emit()
		queue_free()))
	buttons["Confirm"].disabled = true


# 文本在校验之后又被改动：作废已校验的内容，必须重新检查才能覆盖
func _on_import_text_changed() -> void:
	if buttons.has("Confirm") and not buttons["Confirm"].disabled:
		buttons["Confirm"].disabled = true
		progress.cancel_import()
		status_label.text = ""


# 第一步：校验并显示摘要；校验通过才允许"确认覆盖"
func check_import() -> void:
	var res: Dictionary = progress.preview_import(text_box.text)
	if not bool(res.get("ok", false)):
		buttons["Confirm"].disabled = true
		status_label.add_theme_color_override("font_color", UiStyle.RED)
		status_label.text = Loc.t("progress.import.error." + str(res.get("error", "bad_format")))
		return
	var s: Dictionary = res["summary"]
	status_label.add_theme_color_override("font_color", UiStyle.GOLD)
	status_label.text = Loc.t("progress.import.summary", {
		"unlocked": s.get("unlocked", 0), "total": s.get("total_families", 0),
		"cleared": s.get("cleared", 0), "stages": s.get("total_stages", 0),
		"seen": s.get("seen", 0), "updated_at": format_time(str(s.get("updated_at", ""))),
		"eggs": s.get("eggs", 0), "marks": s.get("egg_marks", 0),
	}) + NEWLINE + Loc.t("progress.import.overwrite_warning")
	buttons["Confirm"].disabled = false


# 第二步：玩家确认覆盖
func confirm_import() -> void:
	if buttons["Confirm"].disabled:
		return
	var res: Dictionary = progress.confirm_import()
	buttons["Confirm"].disabled = true
	if bool(res.get("ok", false)):
		status_label.add_theme_color_override("font_color", UiStyle.GREEN)
		status_label.text = Loc.t("progress.import.done")
		text_box.editable = false
		buttons["Check"].disabled = true
		imported.emit()
	else:
		status_label.add_theme_color_override("font_color", UiStyle.RED)
		status_label.text = Loc.t("progress.save.failed") + NEWLINE + Loc.t("progress.save.error." + str(res.get("error", "write_failed")))


# ---------------------------------------------------------------- 奖励

# rewards：progress.take_unshown_rewards() 的结果 [{source_id, kind, stage_id, date, slot, egg}]
# 每条奖励源一行"<关卡 / 每日挑战>：孵蛋印记 +1"；获得的蛋另起一格：蛋图形（颜色）+ 稀有度文字 + 星数 + 孵化时长（不泄露宝可梦）
func show_rewards(p_progress, _icons, rewards: Array) -> void:
	kind = "rewards"
	progress = p_progress
	title_label.text = Loc.t("progress.reward.title")
	var lines: Array[String] = []
	var eggs: Array = []
	for r in rewards:
		var rd: Dictionary = r
		lines.append(Loc.t("progress.reward.mark_line", {"name": _source_name(rd)}))
		var egg: Dictionary = rd.get("egg", {})
		if not egg.is_empty():
			eggs.append(egg)
	body_label.text = NEWLINE.join(lines)
	for egg in eggs:
		var e: Dictionary = egg
		var tier: String = str(e.get("tier", "common"))
		var row := UiStyle.make_hbox(16)
		row.name = "RewardEgg"
		col.add_child(row)
		row.add_child(EggUi.EggIcon.new(tier, Vector2(96, 120)))
		var v := UiStyle.make_vbox(4)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UiStyle.make_label(EggUi.egg_label(tier), 30, EggUi.tier_color(tier), HORIZONTAL_ALIGNMENT_LEFT))
		var line := UiStyle.make_label(Loc.t("progress.reward.egg_line", {"egg": EggUi.egg_label(tier), "time": EggUi.duration_text(int(e.get("duration_sec", 0)))}), 24, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		line.custom_minimum_size = Vector2(PANEL_WIDTH - 200.0, 0)
		v.add_child(line)
	var marks := UiStyle.make_label(Loc.t("progress.reward.marks_now", {"marks": progress.egg_marks()}), 28, UiStyle.GOLD)
	marks.name = "MarksNow"
	col.add_child(marks)
	# 只获得印记时不提示"放进孵化器"（还没有蛋）
	var hint_key := "progress.reward.hint" if not eggs.is_empty() else "progress.reward.hint_marks"
	var hint := UiStyle.make_label(Loc.t(hint_key, {"left": maxi(0, 3 - int(progress.egg_marks()))}), 24, UiStyle.MUTED)
	hint.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 0)
	col.add_child(hint)
	var brow := UiStyle.make_hbox(12)
	col.add_child(brow)
	if not eggs.is_empty():
		brow.add_child(_add_button("Eggs", Loc.t("progress.reward.go_eggs"), UiStyle.GOLD, func() -> void:
			closed.emit()
			eggs_requested.emit()
			queue_free()))
	brow.add_child(_add_button("Close", Loc.t("progress.reward.ok"), UiStyle.GREEN, close))


func _source_name(rd: Dictionary) -> String:
	if str(rd.get("kind", "")) == "daily":
		var name := ""
		for ch in progress.daily_challenges():
			if str((ch as Dictionary).get("id", "")) == str(rd.get("source_id", "")):
				name = Loc.t(str((ch as Dictionary).get("name_key", "")))
		if name == "":
			name = Loc.t("progress.daily.date", {"date": str(rd.get("date", ""))})
		return Loc.t("progress.reward.daily_name", {"name": name})
	return progress.content.stage_name(str(rd.get("stage_id", "")))


# ---------------------------------------------------------------- 提示

func show_tip(tip_id: String) -> void:
	kind = "tip"
	title_label.text = Loc.t("progress.tip.%s.title" % tip_id)
	body_label.text = Loc.t("progress.tip.%s.body" % tip_id)
	col.add_child(_add_button("Close", Loc.t("progress.dialog.dismiss"), UiStyle.GREEN, func() -> void:
		tip_acknowledged.emit(tip_id)
		close()))
