extends Control

# 图鉴：100 个编号条目（data/roster_001_100.json 的 forms），三态明确区分：
#   未遇见 —— 黑色剪影 + "???"；已遇见 —— 头像 + 名字（蓝色"已遇见"）；已解锁 —— 头像 + 名字（绿色"已解锁"，所属进化线可编队）。
# 顶部：搜索（编号 / 中文名 / 英文名，未遇见条目的名字不参与匹配）、状态筛选（全部 / 已解锁 / 已遇见 / 未遇见）、
#   属性（含第二属性）/ 职业 / 阶段下拉，可组合；显示结果数与"清除"。排序按图鉴编号。
#   筛选只切换已建条目的 visible（100 条只在进入时建一次，不每帧重建），逻辑在 scripts/ui_kit/dex_model.gd。
# 列表手势：scripts/ui_kit/touch_list.gd（从条目中心 / 空隙起滑都滚动，短点才打开详情）。
# 详情：可垂直滚动的长页，关闭按钮固定在面板底部始终可点；展示形态名与编号、属性 / 职业、进化线与解锁状态、可编队提示、
#   解锁来源与稀有度（仅已遇见 / 已解锁）、本游戏战斗数值与配招（仅已解锁；读取与战斗相同的合并配置）、进化后变化、原作参考。
# 切换语言：保留筛选、列表滚动位置、打开的详情及其滚动位置。头像按需加载（form_icons.gd，每帧少量）。
# v7（docs/v7_unite_contract.md 第 5 节）：列表格右上角为定位徽章（未遇见不显示）；定位筛选固定五定位；
#   详情显示定位徽章 + 定位名与职责、来源（官方 / 官方起点·项目延伸 / 项目，附来源说明）、姿态，
#   以及设计卡（打法 / 强项 / 弱点 / 反制 / 进化质变，读 identity.<form>.* 文案，缺失的条目隐藏，整卡缺失时不显示）。
#   进化后变化显示姿态变化（定位在进化线内不变）。
const DESIGN_FIELDS: Array[String] = ["playstyle", "strength", "weakness", "counter", "evolve"]

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const DexModel := preload("res://scripts/ui_kit/dex_model.gd")
const RoleBadgeControl := preload("res://scripts/ui_kit/role_badge_control.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")

signal back_requested()
signal ui_sound(ui_id: String)

const COLUMNS := 4
const CELL_SIZE := Vector2(156, 214)
const ICON_SIZE := 88.0
const SILHOUETTE := Color(0.05, 0.07, 0.1, 1.0)
const CONTROL_HEIGHT := 72.0
const FILTER_FONT := 24

var progress = null
var icons = null
var model = null
var filter: Dictionary = DexModel.default_filter()
var title_label: Label
var count_labels: Dictionary = {}   # state -> Label
var result_label: Label
var hint_label: Label
var empty_label: Label
var search_edit: LineEdit
var clear_button: Button
var state_buttons: Dictionary = {}  # state filter -> Button
var type_option: OptionButton
var role_option: OptionButton
var stage_option: OptionButton
var back_button: Button
var scroll: ScrollContainer
var touch = null
var cells: Dictionary = {}          # form_id -> {button, icon, number, name, state}
var visible_ids: Array[String] = []
var detail: Control = null
var detail_form := ""
var detail_scroll: ScrollContainer = null
var _type_ids: Array[String] = []
var _role_ids: Array[String] = []
var _stage_ids: Array[int] = []


func setup(p_progress, p_icons = null, p_model = null) -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()
	model = p_model if p_model != null else DexModel.new(p_progress)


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
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	add_child(margin)
	var col := UiStyle.make_vbox(10)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 40)
	col.add_child(title_label)
	_build_filters(col)
	var legend := UiStyle.make_hbox(10)
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(legend)
	result_label = UiStyle.make_label("", 22, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	result_label.name = "Result"
	result_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	result_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.add_child(result_label)
	for state in ["unlocked", "seen", "unseen"]:
		var l := UiStyle.make_label("", 22, state_color(state))
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		legend.add_child(l)
		count_labels[state] = l
	hint_label = UiStyle.make_label("", 22, UiStyle.MUTED)
	hint_label.name = "FilterHint"
	hint_label.visible = false
	col.add_child(hint_label)
	empty_label = UiStyle.make_label("", 26, UiStyle.MUTED)
	empty_label.name = "Empty"
	empty_label.visible = false
	col.add_child(empty_label)
	scroll = ScrollContainer.new()
	scroll.name = "DexScroll"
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
	touch = TouchList.attach(scroll)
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


# 返回 / Esc：先关详情，再退出图鉴
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		if detail != null and is_instance_valid(detail):
			close_detail()
		else:
			back_requested.emit()


# ---------------------------------------------------------------- 筛选区

func _build_filters(col: VBoxContainer) -> void:
	var search_row := UiStyle.make_hbox(8)
	col.add_child(search_row)
	search_edit = LineEdit.new()
	search_edit.name = "Search"
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.custom_minimum_size = Vector2(0, CONTROL_HEIGHT)
	search_edit.clear_button_enabled = true
	search_edit.add_theme_font_override("font", Loc.font())
	search_edit.add_theme_font_size_override("font_size", 26)
	search_edit.add_theme_color_override("font_color", UiStyle.WHITE)
	search_edit.add_theme_color_override("font_placeholder_color", UiStyle.DIM)
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiStyle.BAND
	sb.border_color = UiStyle.PANEL_EDGE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16
	sb.content_margin_right = 12
	search_edit.add_theme_stylebox_override("normal", sb)
	var sbf := sb.duplicate() as StyleBoxFlat
	sbf.border_color = UiStyle.PLAYER_ACCENT
	search_edit.add_theme_stylebox_override("focus", sbf)
	search_edit.text_changed.connect(func(t: String) -> void: set_filter("query", t))
	search_row.add_child(search_edit)
	clear_button = UiStyle.make_button("", UiStyle.GOLD, FILTER_FONT, CONTROL_HEIGHT)
	clear_button.name = "ClearFilters"
	clear_button.custom_minimum_size.x = 132
	clear_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		clear_filters())
	search_row.add_child(clear_button)
	var state_row := UiStyle.make_hbox(6)
	col.add_child(state_row)
	for st in DexModel.STATE_FILTERS:
		var b := UiStyle.make_button("", state_color(st) if st != "all" else UiStyle.PLAYER_ACCENT, FILTER_FONT, CONTROL_HEIGHT)
		b.name = "State_" + st
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = 60
		b.clip_text = true
		b.pressed.connect(func() -> void:
			ui_sound.emit("ui_click")
			set_filter("state", st))
		state_row.add_child(b)
		state_buttons[st] = b
	var opt_row := UiStyle.make_hbox(6)
	col.add_child(opt_row)
	_type_ids = model.type_options()
	_role_ids = model.role_options()
	_stage_ids = model.stage_options()
	type_option = _make_option("TypeFilter", _type_ids.size() + 1)
	type_option.item_selected.connect(func(i: int) -> void: set_filter("type", "" if i <= 0 else _type_ids[i - 1]))
	opt_row.add_child(type_option)
	role_option = _make_option("RoleFilter", _role_ids.size() + 1)
	role_option.item_selected.connect(func(i: int) -> void: set_filter("role", "" if i <= 0 else _role_ids[i - 1]))
	opt_row.add_child(role_option)
	stage_option = _make_option("StageFilter", _stage_ids.size() + 1)
	stage_option.item_selected.connect(func(i: int) -> void: set_filter("stage", 0 if i <= 0 else _stage_ids[i - 1]))
	opt_row.add_child(stage_option)


func _make_option(node_name: String, count: int) -> OptionButton:
	var o := OptionButton.new()
	o.name = node_name
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.custom_minimum_size = Vector2(60, CONTROL_HEIGHT)
	o.clip_text = true
	o.fit_to_longest_item = false
	o.focus_mode = Control.FOCUS_NONE
	o.add_theme_font_override("font", Loc.font())
	o.add_theme_font_size_override("font_size", FILTER_FONT)
	o.add_theme_color_override("font_color", UiStyle.WHITE)
	o.add_theme_color_override("font_hover_color", UiStyle.WHITE)
	o.add_theme_color_override("font_pressed_color", UiStyle.PLAYER_ACCENT)
	var tmpl := UiStyle.make_button("", UiStyle.LINK_ACCENT, FILTER_FONT, CONTROL_HEIGHT)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		o.add_theme_stylebox_override(st, tmpl.get_theme_stylebox(st))
	tmpl.free()
	for i in count:
		o.add_item("", i)
	var popup := o.get_popup()
	popup.add_theme_font_override("font", Loc.font())
	popup.add_theme_font_size_override("font_size", 30)
	popup.add_theme_constant_override("v_separation", 18)
	return o


# 修改一个筛选条件并刷新列表（key: state / type / role / stage / query）
func set_filter(key: String, value: Variant) -> void:
	if filter.get(key) == value:
		return
	filter[key] = value
	apply_filter()


func clear_filters() -> void:
	filter = DexModel.default_filter()
	if search_edit != null:
		search_edit.text = ""
	apply_filter()


# 只切换可见性变化的条目；返回结果数
func apply_filter() -> int:
	if scroll == null:
		return 0
	var ids: Array[String] = model.filter_ids(filter)
	var keep := {}
	for fid in ids:
		keep[fid] = true
	for fid in cells:
		var b: Button = (cells[fid] as Dictionary)["button"]
		var want := keep.has(fid)
		if b.visible != want:
			b.visible = want
	visible_ids = ids
	_refresh_filter_controls()
	return ids.size()


func _refresh_filter_controls() -> void:
	if result_label == null:
		return
	result_label.text = Loc.t("pokedex.filter.result", {"shown": visible_ids.size(), "total": cells.size()})
	empty_label.visible = visible_ids.is_empty()
	hint_label.visible = DexModel.has_attribute_filter(filter) and str(filter["state"]) in ["all", "unseen"]
	clear_button.disabled = not DexModel.is_filter_active(filter)
	for st in state_buttons:
		(state_buttons[st] as Button).set_pressed_no_signal(str(st) == str(filter["state"]))
	type_option.select(_type_ids.find(str(filter["type"])) + 1)
	role_option.select(_role_ids.find(str(filter["role"])) + 1)
	stage_option.select(_stage_ids.find(int(filter["stage"])) + 1)
	if search_edit.text != str(filter["query"]):
		search_edit.text = str(filter["query"])


func _refresh_filter_texts() -> void:
	search_edit.placeholder_text = Loc.t("pokedex.search.placeholder")
	clear_button.text = Loc.t("pokedex.filter.clear")
	for st in state_buttons:
		(state_buttons[st] as Button).text = Loc.t("pokedex.filter.state." + str(st))
	type_option.set_item_text(0, Loc.t("pokedex.filter.type.any"))
	for i in _type_ids.size():
		type_option.set_item_text(i + 1, Loc.t("type." + _type_ids[i]))
	role_option.set_item_text(0, Loc.t("pokedex.filter.role.any"))
	for i in _role_ids.size():
		role_option.set_item_text(i + 1, Loc.role_name(_role_ids[i]))
	stage_option.set_item_text(0, Loc.t("pokedex.filter.stage.any"))
	for i in _stage_ids.size():
		stage_option.set_item_text(i + 1, Loc.t("pokedex.filter.stage.n", {"n": _stage_ids[i]}))
	# OptionButton 的按钮文字是选中项的副本：重新选中一次刷新
	for o in [type_option, role_option, stage_option]:
		var opt: OptionButton = o
		opt.select(opt.selected)
	hint_label.text = Loc.t("pokedex.filter.unknown_hint")
	empty_label.text = Loc.t("pokedex.filter.empty")


# ---------------------------------------------------------------- 列表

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
	# 定位徽章：格子右上角（盖在头像区域外沿，不挡名字）；未遇见时隐藏，不提前泄露定位
	var badge := RoleBadgeControl.new(str(progress.content.form_role(fid)), 13.0)
	badge.name = "RoleBadge"
	var bs: Vector2 = badge.custom_minimum_size
	badge.anchor_left = 1.0
	badge.anchor_right = 1.0
	badge.offset_left = -bs.x - 6.0
	badge.offset_right = -6.0
	badge.offset_top = 8.0
	badge.offset_bottom = 8.0 + bs.y
	b.add_child(badge)
	touch.add_item(b)
	TouchList.enable_keyboard_focus(b)
	cells[fid] = {"button": b, "icon": icon, "number": number, "name": name_label, "state": state, "badge": badge}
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
		(c["badge"] as Control).visible = st != "unseen" and str((c["badge"] as Control).get("role")) != ""
	_refresh_filter_texts()
	apply_filter()
	if detail != null and is_instance_valid(detail):
		# 语言切换：重建详情文字并恢复其滚动位置（列表本身不重建，滚动位置不变）
		var keep := detail_form
		var keep_scroll := detail_scroll.scroll_vertical if detail_scroll != null else 0
		close_detail()
		open_detail(keep, false)
		_restore_detail_scroll.call_deferred(keep_scroll)


func _restore_detail_scroll(value: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if detail_scroll != null and is_instance_valid(detail_scroll):
		detail_scroll.scroll_vertical = value


func dex_cell_state(fid: String) -> String:
	return progress.dex_state(fid)


# ---------------------------------------------------------------- 详情

func open_detail(fid: String, with_sound: bool = true) -> void:
	if with_sound:
		ui_sound.emit("ui_click")
	close_detail()
	detail_form = fid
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
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	overlay.add_child(margin)
	var panel := UiStyle.make_panel()
	margin.add_child(panel)
	var outer := UiStyle.make_vbox(12)
	panel.add_child(outer)
	detail_scroll = ScrollContainer.new()
	detail_scroll.name = "DetailScroll"
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(detail_scroll)
	TouchList.attach(detail_scroll)
	var v := UiStyle.make_vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(v)
	_fill_detail(v, fid)
	# 关闭按钮在滚动区之外，详情滚到哪里都能点到
	var close := UiStyle.make_button(Loc.t("progress.dialog.close"), UiStyle.DIM, 30, 88)
	close.name = "Close"
	close.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		close_detail())
	outer.add_child(close)


# 允许编队页在不创建完整图鉴列表的情况下复用同一份详情内容。
func fill_detail_body(v: VBoxContainer, fid: String) -> void:
	_fill_detail(v, fid)


func _fill_detail(v: VBoxContainer, fid: String) -> void:
	var content = progress.content
	var st: String = progress.dex_state(fid)
	var f: Dictionary = content.form(fid)
	var fam: String = content.family_of(fid)
	var known := st != "unseen"
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(160, 160)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = icons.icon_for_form(content, fid)
	icon.modulate = SILHOUETTE if not known else Color.WHITE
	v.add_child(icon)
	var shown_name: String = content.form_name(fid) if known else Loc.t("progress.dex.unknown_name")
	_label(v, Loc.t("progress.dex.detail.title", {"dex": "%03d" % int(f.get("dex", 0)), "name": shown_name}), 36, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_label(v, Loc.t("progress.dex.state_long." + st), 26, state_color(st), HORIZONTAL_ALIGNMENT_CENTER)
	if known:
		var types: Array[String] = [Loc.t("type." + str(f.get("type", "normal")))]
		if str(f.get("secondary_type", "")) != "":
			types.append(Loc.t("type." + str(f["secondary_type"])))
		_label(v, Loc.t("progress.dex.detail.types", {"types": Loc.t("progress.type_sep").join(types)}), 26, UiStyle.MUTED)
		_fill_identity(v, fid)
	# 进化线：每个形态的名字（未遇见为 ???）与状态
	var chain_forms: Array = content.forms_of_family(fam)
	_section(v, Loc.t("pokedex.detail.section.line"))
	if chain_forms.size() > 1:
		var names: Array[String] = []
		for other in chain_forms:
			var ofid: String = str(other)
			names.append(content.form_name(ofid) if progress.dex_state(ofid) != "unseen" else Loc.t("progress.dex.unknown_name"))
		_label(v, Loc.t("progress.dex.detail.evolution", {"chain": Loc.t("progress.evo_sep").join(names)}), 24, UiStyle.MUTED)
		for other in chain_forms:
			var ofid: String = str(other)
			var ost: String = progress.dex_state(ofid)
			var entry := Loc.t("pokedex.detail.chain_entry", {"dex": "%03d" % int(content.form(ofid).get("dex", 0)), "name": content.form_name(ofid) if ost != "unseen" else Loc.t("progress.dex.unknown_name"), "state": Loc.t("progress.dex.state." + ost)})
			if ofid == fid:
				entry = Loc.t("pokedex.detail.current", {"entry": entry})
			_label(v, entry, 24, state_color(ost))
	else:
		_label(v, Loc.t("progress.dex.detail.no_evolution"), 24, UiStyle.MUTED)
	# 可编队提示
	if st == "unlocked":
		if content.form_stage(fid) > 1:
			_label(v, Loc.t("pokedex.detail.team.evolved", {"name": content.form_name(content.stage1_form(fam))}), 24, UiStyle.MUTED)
		else:
			_label(v, Loc.t("pokedex.detail.team.ready"), 24, UiStyle.GREEN)
	elif known:
		_label(v, Loc.t("pokedex.detail.team.locked"), 24, UiStyle.MUTED)
	# 解锁来源（不泄露具体内容）与稀有度（仅已遇见 / 已解锁）：v6 起只有"初始伙伴"或"孵蛋获得"（旧关卡来源也按孵蛋显示，不再提关卡）
	var src: Dictionary = model.unlock_source(fam)
	if str(src["kind"]) == "starter":
		_label(v, Loc.t("pokedex.detail.source.starter"), 24, UiStyle.GOLD)
	else:
		_label(v, Loc.t("pokedex.detail.source.egg"), 24, UiStyle.GOLD)
	if known:
		var r: Dictionary = model.rarity(fam)
		if not r.is_empty():
			_label(v, Loc.t("pokedex.detail.rarity", {"rarity": DexModel.rarity_label(r), "stars": "★".repeat(maxi(0, int(r.get("stars", 0))))}), 24, UiStyle.GOLD)
			_label(v, Loc.t("pokedex.detail.rarity_note"), 22, UiStyle.DIM)
	if known:
		_fill_design_card(v, fid)
	if st == "seen":
		_label(v, Loc.t("pokedex.detail.locked_battle"), 24, UiStyle.MUTED)
	if st == "unlocked":
		_fill_battle(v, fid)


# 定位（徽章 + 名称 + 一句职责）、来源（附来源说明）、姿态
func _fill_identity(v: VBoxContainer, fid: String) -> void:
	var content = progress.content
	var role: String = content.form_role(fid)
	if role != "":
		var tag := UiStyle.make_role_tag(role, 26, UiStyle.WHITE, Loc.t("progress.dex.detail.role", {"role": Loc.role_name(role)}))
		tag.name = "RoleTag"
		v.add_child(tag)
		if Loc.has_key("role.%s.desc" % role):
			var desc := _label(v, Loc.t("role.%s.desc" % role), 22, UiStyle.MUTED)
			desc.name = "RoleDesc"
	var src: String = content.form_role_source(fid) if content.has_method("form_role_source") else ""
	if src != "" and Loc.has_key("role_source." + src):
		var sl := _label(v, Loc.t("pokedex.detail.role_source", {"source": Loc.t("role_source." + src)}), 22, UiStyle.MUTED)
		sl.name = "RoleSource"
		var note := source_note_text(fid)
		if note != "":
			var nl := _label(v, note, 20, UiStyle.DIM)
			nl.name = "RoleSourceNote"
	var stance: String = content.form_stance(fid) if content.has_method("form_stance") else ""
	if stance != "" and Loc.has_key("stance." + stance):
		var stl := _label(v, Loc.t("pokedex.detail.stance", {"stance": Loc.t("stance." + stance)}), 22, UiStyle.MUTED)
		stl.name = "Stance"


# 来源说明：词表 role_source.note.<form> 优先；没有译文时，数据里的中文核对记录只在中文界面显示
func source_note_text(fid: String) -> String:
	var key := "role_source.note." + fid
	if Loc.has_key(key):
		return Loc.t(key)
	var raw: String = progress.content.form_source_note(fid) if progress.content.has_method("form_source_note") else ""
	return raw if raw != "" and Loc.get_locale() == "zh_CN" else ""


# 设计卡的条目：[[字段, 文案]]，只含词表里存在的 identity.<form>.<字段>（第一阶段不显示进化质变）
func design_entries(fid: String) -> Array:
	var out: Array = []
	for field in DESIGN_FIELDS:
		if field == "evolve" and progress.content.form_stage(fid) <= 1:
			continue
		var key := "identity.%s.%s" % [fid, field]
		if Loc.has_key(key):
			out.append([field, Loc.t(key)])
	return out


# 设计卡：深色卡片，每条为强调色小标题 + 正文；没有任何条目时整卡不显示
func _fill_design_card(v: VBoxContainer, fid: String) -> void:
	var entries := design_entries(fid)
	if entries.is_empty():
		return
	_section(v, Loc.t("pokedex.detail.section.design"))
	var card := PanelContainer.new()
	card.name = "DesignCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiStyle.BAND
	sb.border_color = Color(RoleBadge.color(str(progress.content.form_role(fid))), 0.9)
	sb.border_width_left = 6
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", sb)
	v.add_child(card)
	var box := UiStyle.make_vbox(4)
	card.add_child(box)
	var fam: String = progress.content.family_of(fid)
	var ikey: String = str(progress.content.form_identity(fid).get("identity_key", "")) if progress.content.has_method("form_identity") else ""
	var name_key := "identity.%s.%s.name" % [fam, ikey]
	if ikey != "" and Loc.has_key(name_key):
		var nl := _label(box, Loc.t("pokedex.detail.design.name", {"name": Loc.t(name_key)}), 24, UiStyle.GOLD)
		nl.name = "Design_name"
	for e in entries:
		var field: String = str(e[0])
		var head := _label(box, Loc.t("pokedex.detail.design." + field), 22, UiStyle.PLAYER_ACCENT)
		head.name = "DesignHead_" + field
		var body := _label(box, str(e[1]), 24, UiStyle.WHITE)
		body.name = "Design_" + field


func _fill_battle(v: VBoxContainer, fid: String) -> void:
	var content = progress.content
	var data: Dictionary = model.form_battle(fid)
	if data.is_empty():
		return
	_section(v, Loc.t("pokedex.detail.section.battle", {"name": content.form_name(fid)}))
	var grid := GridContainer.new()
	grid.name = "Stats"
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	for s in DexModel.STATS:
		var l := _label(grid, Loc.t("pokedex.detail.stat." + s, {"value": int(data[s])}), 28, UiStyle.WHITE)
		l.name = "Stat_" + s
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(v, Loc.t("pokedex.detail.battle_note"), 22, UiStyle.DIM)
	_section(v, Loc.t("pokedex.detail.section.moves"))
	var stage: int = int(data["stage"])
	var any_canon := false
	var moves: Array = data["moves"]
	for i in moves.size():
		any_canon = _move_block(v, str(moves[i]), Loc.t("pokedex.detail.slot.move", {"n": i + 1, "name": model.move_name(str(moves[i]))}), "move", stage) or any_canon
	if str(data["signature"]) != "":
		any_canon = _move_block(v, str(data["signature"]), Loc.t("pokedex.detail.slot.signature", {"name": model.move_name(str(data["signature"]))}), "signature", stage) or any_canon
	if str(data["partner_skill"]) != "":
		any_canon = _move_block(v, str(data["partner_skill"]), Loc.t("pokedex.detail.slot.partner", {"name": model.move_name(str(data["partner_skill"]))}), "partner", stage) or any_canon
	if any_canon:
		_label(v, Loc.t("pokedex.detail.canon_note"), 22, UiStyle.DIM)
	# 进化后的变化
	var delta: Dictionary = model.evolution_delta(fid)
	if delta.is_empty():
		_section(v, Loc.t("pokedex.detail.evolve.final"))
		return
	_section(v, Loc.t("pokedex.detail.section.evolve", {"name": content.form_name(str(delta["next_form"]))}))
	var stats: Dictionary = delta["stats"]
	for s in DexModel.STATS:
		var pair: Array = stats[s]
		var d: int = int(pair[1]) - int(pair[0])
		var l := _label(v, Loc.t("pokedex.detail.evolve.stat", {"stat": Loc.t("pokedex.stat." + s), "old": int(pair[0]), "new": int(pair[1]), "delta": ("+%d" % d) if d >= 0 else str(d)}), 24, UiStyle.GREEN if d > 0 else UiStyle.MUTED)
		l.name = "Evolve_" + s
	var cd: Array = delta["signature_cooldown"]
	if not is_equal_approx(float(cd[0]), float(cd[1])):
		_label(v, Loc.t("pokedex.detail.evolve.signature_cd", {"old": _num(float(cd[0])), "new": _num(float(cd[1]))}), 24, UiStyle.GREEN)
	# 定位在进化线内不变；姿态随形态变化（例如蛹期转为防守姿态）
	var stances: Array = delta.get("stance", ["", ""])
	if str(stances[0]) != str(stances[1]) and Loc.has_key("stance." + str(stances[0])) and Loc.has_key("stance." + str(stances[1])):
		var sl := _label(v, Loc.t("pokedex.detail.evolve.stance", {"old": Loc.t("stance." + str(stances[0])), "new": Loc.t("stance." + str(stances[1]))}), 24, UiStyle.GREEN)
		sl.name = "Evolve_stance"
	var slots: Array = delta["slots"]
	if slots.is_empty():
		_label(v, Loc.t("pokedex.detail.evolve.moves_same"), 24, UiStyle.MUTED)
	for raw in slots:
		var e: Array = raw
		var slot_name := Loc.t("pokedex.slot.move", {"n": int(e[3])}) if str(e[0]) == "move" else Loc.t("pokedex.slot." + str(e[0]))
		_label(v, Loc.t("pokedex.detail.evolve.slot", {"slot": slot_name, "old": model.move_name(str(e[1])), "new": model.move_name(str(e[2]))}), 24, UiStyle.GREEN)


# 一个招式：标题 + 效果行（属性 · 类型 · 威力 · 状态 · 冷却）+ 说明 + 原作参考；返回是否有原作参考
func _move_block(v: VBoxContainer, move_id: String, title: String, slot: String, stage: int) -> bool:
	var m: Dictionary = model.move_def(move_id)
	var head := _label(v, title, 26, UiStyle.WHITE)
	head.name = "Move_%s_%s" % [slot, move_id]
	var parts: Array[String] = []
	var mtype: String = str(m.get("type", ""))
	if mtype != "" and Loc.has_key("type." + mtype):
		parts.append(Loc.t("type." + mtype))
	var kind: String = str(m.get("kind", ""))
	parts.append(Loc.t("pokedex.move.kind." + kind) if Loc.has_key("pokedex.move.kind." + kind) else Loc.t("pokedex.move.kind.other"))
	var power := float(m.get("power", 0.0))
	if power > 0.0:
		parts.append(Loc.t("pokedex.move.power", {"value": _num(power)}))
	if int(m.get("count", 0)) > 1:
		parts.append(Loc.t("pokedex.move.count", {"count": int(m["count"])}))
	if float(m.get("heal_pct", 0.0)) > 0.0:
		parts.append(Loc.t("pokedex.move.heal", {"pct": int(round(float(m["heal_pct"]) * 100.0))}))
	if float(m.get("shield_reduction", 0.0)) > 0.0:
		parts.append(Loc.t("pokedex.move.guard", {"pct": int(round(float(m["shield_reduction"]) * 100.0)), "sec": _num(float(m.get("duration", 0.0)))}))
	var status: String = str(m.get("status", ""))
	if status != "":
		var sdef: Dictionary = model.config().status_def(status)
		var sec := float(m.get("duration", sdef.get("duration", 0.0)))
		var sname := Loc.status_name(status) if Loc.has_key("status." + status) else status
		var target: String = str(m.get("status_target", ""))
		if target != "" and Loc.has_key("pokedex.move.status_target." + target):
			parts.append(Loc.t("pokedex.move.status_target", {"status": sname, "sec": _num(sec), "target": Loc.t("pokedex.move.status_target." + target)}))
		else:
			parts.append(Loc.t("pokedex.move.status", {"status": sname, "sec": _num(sec)}))
	var terrain: String = str(m.get("terrain", ""))
	if terrain != "":
		parts.append(Loc.t("pokedex.move.terrain", {"terrain": Loc.terrain_name(terrain) if Loc.has_key("terrain." + terrain) else terrain}))
	if float(m.get("range", 0.0)) > 0.0:
		parts.append(Loc.t("pokedex.move.range", {"value": _num(float(m["range"]))}))
	match slot:
		"signature":
			parts.append(Loc.t("pokedex.move.signature_cd", {"sec": _num(model.signature_cooldown(stage))}))
		"partner":
			parts.append(Loc.t("pokedex.move.partner_once"))
		_:
			if float(m.get("cooldown", 0.0)) > 0.0:
				parts.append(Loc.t("pokedex.move.cooldown", {"sec": _num(float(m["cooldown"]))}))
	var eff := _label(v, Loc.t("pokedex.move.sep").join(parts), 24, UiStyle.MUTED)
	eff.name = "Effect_%s_%s" % [slot, move_id]
	if slot == "partner":
		var mult: Dictionary = model.partner_mults()
		if not is_equal_approx(float(mult["attack"]), 1.0) or not is_equal_approx(float(mult["support"]), 1.0):
			_label(v, Loc.t("pokedex.move.partner_mult", {"attack": _num(float(mult["attack"])), "support": _num(float(mult["support"]))}), 22, UiStyle.MUTED)
	var base_id: String = model.base_move_id(move_id)
	if Loc.has_key("move.%s.desc" % base_id):
		_label(v, Loc.t("move.%s.desc" % base_id), 22, UiStyle.MUTED)
	var canon: Dictionary = model.move_canon(move_id)
	if canon.is_empty():
		return false
	var zh := Loc.get_locale() == "zh_CN"
	var cname: String = str(canon.get("name_zh" if zh else "name_en", canon.get("name_en", "")))
	var ctype: String = str(canon.get("type", "")).to_lower()
	var ccat: String = str(canon.get("category", ""))
	_label(v, Loc.t("pokedex.detail.canon", {
		"name": cname,
		"type": Loc.t("type." + ctype) if Loc.has_key("type." + ctype) else ctype,
		"category": Loc.t("pokedex.canon.category." + ccat) if Loc.has_key("pokedex.canon.category." + ccat) else ccat,
	}), 22, UiStyle.LINK_ACCENT)
	return true


static func _num(x: float) -> String:
	if is_equal_approx(x, round(x)):
		return str(int(round(x)))
	var s := "%.2f" % x
	return s.rstrip("0").rstrip(".")


func _label(parent: Control, text: String, font_size: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := UiStyle.make_label(text, font_size, color, align)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l


func _section(v: VBoxContainer, text: String) -> void:
	var sep := HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sep.add_theme_constant_override("separation", 12)
	v.add_child(sep)
	_label(v, text, 28, UiStyle.PLAYER_ACCENT)


func close_detail() -> void:
	if detail != null and is_instance_valid(detail):
		detail.queue_free()
		remove_child(detail)
	detail = null
	detail_scroll = null


func _on_locale_changed(_locale: String) -> void:
	refresh()
