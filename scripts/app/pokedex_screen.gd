extends Control

# 图鉴：100 个编号条目（data/roster_001_100.json 的 forms），三态明确区分：
#   未遇见 —— 黑色剪影 + "???"；已遇见 —— 头像 + 名字（蓝色"已遇见"）；已解锁 —— 头像 + 名字（绿色"已解锁"，所属进化线可编队）。
# 点条目打开详情：编号、名字、属性、职业、进化关系、状态与解锁方式（未遇见时隐藏名字以外的细节）。
# 头像按需加载（form_icons.gd，每帧少量），不解码完整动画。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")

signal back_requested()
signal ui_sound(ui_id: String)

const COLUMNS := 4
const CELL_SIZE := Vector2(156, 214)
const ICON_SIZE := 88.0
const SILHOUETTE := Color(0.05, 0.07, 0.1, 1.0)

var progress = null
var icons = null
var title_label: Label
var count_labels: Dictionary = {}   # state -> Label
var back_button: Button
var cells: Dictionary = {}          # form_id -> {button, icon, number, name, state}
var detail: Control = null
var detail_form := ""


func setup(p_progress, p_icons = null) -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


static func state_color(state: String) -> Color:
	match state:
		"unlocked":
			return UiStyle.GREEN
		"seen":
			return UiStyle.LINK_ACCENT
	return UiStyle.DIM


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UiStyle.BASE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	add_child(margin)
	var col := UiStyle.make_vbox(12)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44)
	col.add_child(title_label)
	var legend := UiStyle.make_hbox(10)
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(legend)
	for state in ["unlocked", "seen", "unseen"]:
		var l := UiStyle.make_label("", 24, state_color(state))
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		legend.add_child(l)
		count_labels[state] = l
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	center.add_child(grid)
	for f in progress.content.forms:
		grid.add_child(_make_cell(str((f as Dictionary)["id"])))
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 88)
	back_button.name = "Back"
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	refresh()


func _process(_delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()


func _make_cell(fid: String) -> Control:
	var b := UiStyle.make_button("", UiStyle.DIM, 22, CELL_SIZE.y)
	b.name = "Dex_" + fid
	b.custom_minimum_size = CELL_SIZE
	b.clip_contents = true
	b.pressed.connect(open_detail.bind(fid))
	var v := UiStyle.make_vbox(2)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_top = 10
	v.offset_bottom = -6
	b.add_child(v)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	icons.request(icon, str(progress.content.form(fid).get("sprite_dir", "")))
	var number := UiStyle.make_label("", 22, UiStyle.MUTED)
	number.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(number)
	var name_label := UiStyle.make_label("", 22, UiStyle.WHITE)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	v.add_child(name_label)
	var state := UiStyle.make_label("", 22, UiStyle.DIM)
	state.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(state)
	cells[fid] = {"button": b, "icon": icon, "number": number, "name": name_label, "state": state}
	return b


func refresh() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("progress.dex.title")
	var counts: Dictionary = progress.dex_counts()
	for st in count_labels:
		(count_labels[st] as Label).text = Loc.t("progress.dex.count." + str(st), {"count": int(counts.get(st, 0))})
	back_button.text = Loc.t("progress.back")
	for fid in cells:
		var c: Dictionary = cells[fid]
		var st: String = progress.dex_state(fid)
		var f: Dictionary = progress.content.form(fid)
		(c["number"] as Label).text = Loc.t("progress.dex.number", {"dex": "%03d" % int(f.get("dex", 0))})
		(c["name"] as Label).text = progress.content.form_name(fid) if st != "unseen" else Loc.t("progress.dex.unknown_name")
		var sl: Label = c["state"]
		sl.text = Loc.t("progress.dex.state." + st)
		sl.add_theme_color_override("font_color", state_color(st))
		(c["icon"] as TextureRect).modulate = SILHOUETTE if st == "unseen" else (Color(1, 1, 1, 0.8) if st == "seen" else Color.WHITE)
	if detail != null and is_instance_valid(detail):
		var keep := detail_form
		close_detail()
		open_detail(keep, false)


func dex_cell_state(fid: String) -> String:
	return progress.dex_state(fid)


# ---------------------------------------------------------------- 详情

func open_detail(fid: String, with_sound: bool = true) -> void:
	if with_sound:
		ui_sound.emit("ui_click")
	close_detail()
	detail_form = fid
	var content = progress.content
	var st: String = progress.dex_state(fid)
	var f: Dictionary = content.form(fid)
	var overlay := Control.new()
	overlay.name = "DexDetail"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	detail = overlay
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var panel := UiStyle.make_panel()
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)
	var v := UiStyle.make_vbox(12)
	panel.add_child(v)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(160, 160)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = icons.icon_for_form(content, fid)
	icon.modulate = SILHOUETTE if st == "unseen" else Color.WHITE
	v.add_child(icon)
	var shown_name: String = content.form_name(fid) if st != "unseen" else Loc.t("progress.dex.unknown_name")
	v.add_child(_detail_label(Loc.t("progress.dex.detail.title", {"dex": "%03d" % int(f.get("dex", 0)), "name": shown_name}), 36, UiStyle.WHITE))
	v.add_child(_detail_label(Loc.t("progress.dex.state_long." + st), 26, state_color(st)))
	if st != "unseen":
		var types: Array[String] = [Loc.t("type." + str(f.get("type", "normal")))]
		if str(f.get("secondary_type", "")) != "":
			types.append(Loc.t("type." + str(f["secondary_type"])))
		v.add_child(_detail_label(Loc.t("progress.dex.detail.types", {"types": Loc.t("progress.type_sep").join(types)}), 26, UiStyle.MUTED))
		var role: String = content.family_role(content.family_of(fid))
		if role != "":
			v.add_child(_detail_label(Loc.t("progress.dex.detail.role", {"role": Loc.role_name(role)}), 26, UiStyle.MUTED))
	var chain: Array[String] = []
	for other in content.forms_of_family(content.family_of(fid)):
		var ofid: String = str(other)
		chain.append(content.form_name(ofid) if progress.dex_state(ofid) != "unseen" else Loc.t("progress.dex.unknown_name"))
	v.add_child(_detail_label(Loc.t("progress.dex.detail.evolution", {"chain": Loc.t("progress.evo_sep").join(chain)}) if chain.size() > 1 else Loc.t("progress.dex.detail.no_evolution"), 26, UiStyle.MUTED))
	var source: String = progress.unlock_source(content.family_of(fid))
	var source_text := ""
	if source == "starter":
		source_text = Loc.t("progress.dex.detail.source_starter")
	elif source != "":
		source_text = Loc.t("progress.dex.detail.source_stage", {"npc": content.npc_name(source), "stage": content.stage_name(source)})
	if source_text != "":
		v.add_child(_detail_label(source_text, 24, UiStyle.GOLD))
	if st == "unlocked" and content.form_stage(fid) > 1:
		v.add_child(_detail_label(Loc.t("progress.dex.detail.evolve_in_battle"), 24, UiStyle.MUTED))
	var close := UiStyle.make_button(Loc.t("progress.dialog.close"), UiStyle.DIM, 30, 88)
	close.name = "Close"
	close.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		close_detail())
	v.add_child(close)


func _detail_label(text: String, font_size: int, color: Color) -> Label:
	var l := UiStyle.make_label(text, font_size, color)
	l.custom_minimum_size = Vector2(560, 0)
	return l


func close_detail() -> void:
	if detail != null and is_instance_valid(detail):
		detail.queue_free()
		remove_child(detail)
	detail = null


func _on_locale_changed(_locale: String) -> void:
	refresh()
