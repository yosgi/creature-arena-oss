extends Control

# 三人编队：列出前 100 图鉴中 44 条进化线的阶段 1 形态；只有已解锁进化线可选，未解锁的显示锁定与解锁方式（v5：孵蛋获得）。
# - setup(icons_or_sprites, team, progress = null)：progress 为 progress_service.gd 时按存档解锁状态限制；
#   为 null 时是旧版选队预览（全部可选，兼容尚未接入单人中心的 app_main）。
# - 先点队伍位置，再点宝可梦；已在队中的会与当前位置交换。确认后发 team_confirmed(team)（由单人中心写入存档）。
# 头像按需加载（form_icons.gd），只取每个形态第一帧。
# 列表手势：scripts/ui_kit/touch_list.gd（从条目中部起滑滚动列表，短点才选择；点未解锁条目播放拒绝音效）。
# v7：每个条目右侧与队伍位置右上角显示五定位徽章（外形 + 颜色，见 role_badge.gd）；未遇见过的进化线不显示定位。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const RoleBadgeControl := preload("res://scripts/ui_kit/role_badge_control.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")

const BADGE_R := 13.0

signal team_confirmed(team: Array)
signal back_requested()
signal ui_sound(ui_id: String)

var entries: Array = []                  # 阶段 1 形态字典（44 个）
var selected: Array[String] = ["pikachu", "squirtle", "bulbasaur"]
var slot_index := 0
var progress = null
var title_key := "progress.team.title"
var content = null
var icons = null
var title_label: Label
var hint_label: Label
var status_label: Label
var slot_buttons: Array[Button] = []
var entry_buttons: Dictionary = {}       # family id -> Button
var detail_buttons: Dictionary = {}      # family id -> Button
var save_button: Button
var back_button: Button
var scroll: ScrollContainer
var touch = null
var entry_badges: Dictionary = {}        # family id -> 定位徽章控件
var slot_badges: Array = []              # 队伍位置上的定位徽章
var detail: Control = null
var detail_form := ""
var detail_scroll: ScrollContainer = null


# p_icons：form_icons.gd（推荐）；传入其他对象（如旧调用方的 SpriteLibrary）时自建 form_icons
func setup(p_icons, team: Array, p_progress = null) -> void:
	icons = p_icons if p_icons != null and p_icons.has_method("request") else FormIcons.new()
	progress = p_progress
	content = progress.content if progress != null else ContentIndex.load_default()
	for f in content.forms:
		if int((f as Dictionary).get("stage", 0)) == 1:
			entries.append(f)
	var initial: Array = team if team.size() == 3 else (progress.get_team() if progress != null else [])
	if initial.size() == 3:
		selected.clear()
		for id in initial:
			selected.append(str(id))


func is_selectable(family_id: String) -> bool:
	return progress == null or progress.is_family_unlocked(family_id)


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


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
	hint_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(hint_label)
	var slots := UiStyle.make_hbox(8)
	col.add_child(slots)
	for i in 3:
		var slot := UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 24, 128)
		slot.name = "Slot%d" % i
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.custom_minimum_size.x = 100
		slot.expand_icon = true
		slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		slot.add_theme_constant_override("icon_max_width", 56)
		slot.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		slot.pressed.connect(_choose_slot.bind(i))
		slots.add_child(slot)
		slot_buttons.append(slot)
		slot_badges.append(_attach_badge(slot, "", true))
	scroll = ScrollContainer.new()
	scroll.name = "PickScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	touch = TouchList.attach(scroll)
	touch.item_rejected.connect(func(_item: Control) -> void: ui_sound.emit("card_reject"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)
	for form in entries:
		var f: Dictionary = form
		var id: String = str(f["family_id"])
		var item := UiStyle.make_hbox(6)
		item.custom_minimum_size.x = 300
		grid.add_child(item)
		var button := UiStyle.make_button("", UiStyle.LINK_ACCENT, 24, 104)
		button.name = "Pick_" + id
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 52)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# 未解锁：头像显示为剪影（不剧透未遇见的形态，也更明确是锁定状态）
		button.add_theme_color_override("icon_disabled_color", Color(0.05, 0.07, 0.1, 0.9))
		button.pressed.connect(_select_species.bind(id))
		icons.request(button, str(f.get("sprite_dir", "")))
		# 右侧留出徽章位置，名字不与徽章重叠
		for st in ["normal", "hover", "pressed", "disabled"]:
			var sb := button.get_theme_stylebox(st).duplicate() as StyleBoxFlat
			if sb != null:
				sb.content_margin_right = BADGE_R * 2.0 + 26.0
				button.add_theme_stylebox_override(st, sb)
		entry_badges[id] = _attach_badge(button, str(content.family_role(id)), false)
		item.add_child(button)
		touch.add_item(button)
		TouchList.enable_keyboard_focus(button)
		entry_buttons[id] = button
		if progress != null:
			var info := UiStyle.make_button("", UiStyle.LINK_ACCENT, 20, 104)
			info.name = "Info_" + id
			info.custom_minimum_size.x = 96
			info.pressed.connect(_open_detail.bind(id))
			item.add_child(info)
			touch.add_item(info)
			TouchList.enable_keyboard_focus(info, UiStyle.LINK_ACCENT)
			detail_buttons[id] = info
	status_label = UiStyle.make_label("", 24, UiStyle.RED)
	status_label.name = "Status"
	col.add_child(status_label)
	var row := UiStyle.make_hbox(10)
	col.add_child(row)
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 92)
	back_button.name = "Back"
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	row.add_child(back_button)
	save_button = UiStyle.make_button("", UiStyle.GREEN, 30, 92)
	save_button.name = "Save"
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		team_confirmed.emit(selected.duplicate()))
	row.add_child(save_button)
	refresh_texts()


# 定位徽章：条目为右侧居中，队伍位置为右上角；不拦截点击
func _attach_badge(button: Button, role: String, corner: bool) -> Control:
	var badge := RoleBadgeControl.new(role, BADGE_R * (0.85 if corner else 1.0))
	badge.name = "RoleBadge"
	var bs: Vector2 = badge.custom_minimum_size
	badge.anchor_left = 1.0
	badge.anchor_right = 1.0
	badge.offset_left = -bs.x - (6.0 if corner else 12.0)
	badge.offset_right = -(6.0 if corner else 12.0)
	if corner:
		badge.offset_top = 12.0
		badge.offset_bottom = 12.0 + bs.y
	else:
		badge.anchor_top = 0.5
		badge.anchor_bottom = 0.5
		badge.offset_top = -bs.y * 0.5
		badge.offset_bottom = bs.y * 0.5
	button.add_child(badge)
	return badge


# 按钮整体着色（已选金色 / 未选位置变暗）会传给子节点：徽章反向抵消颜色，保持定位配色可辨（透明度照常跟随）
func _keep_badge_colors(badge: Control, parent_mod: Color) -> void:
	badge.modulate = Color(1.0 / maxf(0.05, parent_mod.r), 1.0 / maxf(0.05, parent_mod.g), 1.0 / maxf(0.05, parent_mod.b), 1.0)


# 是否可以显示进化线的定位（未遇见过的进化线不剧透）
func _role_visible(family_id: String) -> bool:
	if progress == null or is_selectable(family_id):
		return true
	return progress.has_method("is_family_known") and progress.is_family_known(family_id)


func _process(_delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()


# 返回 / Esc
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		if detail != null:
			_close_detail()
		else:
			back_requested.emit()


func _open_detail(family_id: String, with_sound: bool = true) -> void:
	if progress == null:
		return
	_close_detail()
	if with_sound:
		ui_sound.emit("ui_click")
	detail_form = content.stage1_form(family_id)
	var overlay := Control.new()
	overlay.name = "TeamDetail"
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
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 36)
	margin.add_theme_constant_override("margin_bottom", 36)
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
	var body := UiStyle.make_vbox(10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(body)
	# 复用图鉴的完整属性、配招与进化数据生成逻辑；不把整页图鉴加入场景树。
	var renderer := PokedexScreen.new()
	renderer.setup(progress, icons)
	renderer.fill_detail_body(body, detail_form)
	renderer.free()
	var close := UiStyle.make_button(Loc.t("progress.dialog.close"), UiStyle.DIM, 30, 88)
	close.name = "CloseDetail"
	close.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		_close_detail())
	outer.add_child(close)


func _close_detail() -> void:
	if detail != null and is_instance_valid(detail):
		detail.queue_free()
		remove_child(detail)
	detail = null
	detail_scroll = null


func _restore_detail_scroll(value: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if detail_scroll != null and is_instance_valid(detail_scroll):
		detail_scroll.scroll_vertical = value


func _choose_slot(index: int) -> void:
	slot_index = index
	ui_sound.emit("ui_click")
	refresh_texts()


# 未解锁的进化线不能入队（按钮已禁用；这里再挡一次，防止测试 / 键盘绕过）
func _select_species(id: String) -> void:
	if not is_selectable(id):
		ui_sound.emit("card_reject")
		return
	var old_index := selected.find(id)
	if old_index >= 0 and old_index != slot_index:
		var previous: String = selected[slot_index]
		selected[old_index] = previous
	selected[slot_index] = id
	ui_sound.emit("ui_click")
	refresh_texts()


func set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text


func _name(id: String) -> String:
	return content.family_name(id)


func refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t(title_key)
	hint_label.text = Loc.t("progress.team.hint" if progress != null else "progress.team.hint_preview")
	for i in 3:
		var slot := slot_buttons[i]
		slot.text = Loc.t("progress.team.slot", {"number": i + 1, "name": _name(selected[i])})
		slot.modulate = Color.WHITE if i == slot_index else Color(0.7, 0.7, 0.7)
		var sf: Dictionary = content.form(content.stage1_form(selected[i]))
		slot.icon = icons.icon_for_dir(str(sf.get("sprite_dir", "")))
		(slot_badges[i] as Control).call("set_role", str(content.family_role(selected[i])))
		_keep_badge_colors(slot_badges[i], slot.modulate)
	for raw in entries:
		var f: Dictionary = raw
		var id: String = str(f["family_id"])
		var button: Button = entry_buttons[id]
		var dex := "%03d" % int(f["dex"])
		(entry_badges[id] as Control).visible = _role_visible(id)
		if is_selectable(id):
			button.disabled = false
			button.text = Loc.t("progress.team.entry", {"dex": dex, "name": _name(id)})
			button.modulate = UiStyle.PLAYER_ACCENT if selected.has(id) else Color.WHITE
		else:
			button.disabled = true
			# 未遇见过的进化线不剧透名字（头像在禁用状态下显示为剪影）；未解锁的进化线一律通过孵蛋获得
			var shown: String = progress.family_display_name(id) if progress != null else _name(id)
			button.text = Loc.t("pokedex.team.entry_locked", {"dex": dex, "name": shown})
			button.modulate = Color(1, 1, 1, 0.75)
		_keep_badge_colors(entry_badges[id], button.modulate)
		if detail_buttons.has(id):
			(detail_buttons[id] as Button).text = Loc.t("progress.team.info")
	save_button.text = Loc.t("progress.team.save")
	back_button.text = Loc.t("progress.back")


func _on_locale_changed(_locale: String) -> void:
	refresh_texts()
	if detail != null and detail_form != "":
		var family_id: String = content.family_of(detail_form)
		var keep_scroll := detail_scroll.scroll_vertical if detail_scroll != null else 0
		_open_detail(family_id, false)
		_restore_detail_scroll.call_deferred(keep_scroll)
