extends Control

# Chooses a team of three first-stage creatures. With a progress service only unlocked families can be picked; without one
# everything can. Tap a slot and then a creature, or swap by dragging; a long press opens the details.
# Families never met appear as silhouettes without a role. The line below the team only says which roles are missing.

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

var entries: Array = []                  # first-stage forms
var adventure_only := false
var selected: Array[String] = ["pikachu", "squirtle", "bulbasaur"]
var slot_index := 0
var progress = null
var title_key := "progress.team.title"
var content = null
var icons = null
var title_label: Label
var hint_label: Label
var team_advice_label: Label
var status_label: Label
var slot_buttons: Array[Button] = []
var entry_buttons: Dictionary = {}       # family id -> Button
var save_button: Button
var back_button: Button
var scroll: ScrollContainer
var touch = null
var entry_badges: Dictionary = {}        # family id -> role badge
var entry_grips: Dictionary = {}
var slot_badges: Array = []              # role badges on the team slots
var detail: Control = null
var detail_form := ""
var detail_scroll: ScrollContainer = null
var slots_row: HBoxContainer
var search_edit: LineEdit
var state_option: OptionButton
var type_option: OptionButton
var role_option: OptionButton
var filter_count: Label
var _type_ids: Array[String] = []
const ROLE_IDS: Array[String] = ["attacker", "speedster", "all_rounder", "defender", "supporter"]
const TYPE_IDS: Array[String] = ["normal", "fire", "water", "grass", "electric", "ice", "fighting", "poison", "ground", "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel", "fairy"]
var filter_state := "unlocked"
var filter_type := ""
var filter_role := ""
var filter_query := ""
var slot_clock_msec: Callable = Callable()
var _slot_kind := ""
var _slot_touch_index := -1
var _slot_start := -1
var _slot_press_pos := Vector2.ZERO
var _slot_press_ms := 0
var _slot_dragging := false
var _slot_long_done := false
var _slot_ghost: Button
var _entry_drag_id := ""
var _entry_dragging := false
var _slot_last_release := {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
const SLOT_LONG_PRESS_MS := 480
const SLOT_DRAG_SLOP := 16.0


# p_icons is a form_icons.gd; anything else (older callers pass a SpriteLibrary) is replaced by a new one.
func setup(p_icons, team: Array, p_progress = null, p_adventure_only: bool = false) -> void:
	icons = p_icons if p_icons != null and p_icons.has_method("request") else FormIcons.new()
	progress = p_progress
	adventure_only = p_adventure_only
	filter_state = "all" if progress == null else "unlocked"
	content = progress.content if progress != null else ContentIndex.load_default()
	var families: Array = content.adventure_families_from(content.families) if adventure_only else content.families
	for family_id in families:
		entries.append(content.form(content.team_form(family_id)))
	var initial: Array = team if team.size() == 3 else (progress.get_team() if progress != null else [])
	if initial.size() == 3:
		selected.clear()
		for id in initial:
			selected.append(str(id))


func is_selectable(family_id: String) -> bool:
	return (not adventure_only or content.adventure_allows(family_id)) \
		and (progress == null or progress.is_family_unlocked(family_id))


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
	UiStyle.center_content(self, margin)
	var col := UiStyle.make_vbox(12)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44)
	col.add_child(title_label)
	hint_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(hint_label)
	slots_row = UiStyle.make_hbox(20)
	slots_row.mouse_filter = Control.MOUSE_FILTER_STOP
	slots_row.gui_input.connect(_on_slots_input)
	col.add_child(slots_row)
	for i in 3:
		var slot := UiStyle.make_pokemon_tile("", 24, 148)
		slot.name = "Slot%d" % i
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.custom_minimum_size.x = 100
		slot.expand_icon = true
		slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		slot.add_theme_constant_override("icon_max_width", 56)
		slot.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		TouchList.enable_keyboard_focus(slot)
		slot.pressed.connect(_choose_slot.bind(i))
		slots_row.add_child(slot)
		slot_buttons.append(slot)
		slot_badges.append(_attach_badge(slot, "", true))
	team_advice_label = UiStyle.make_label("", 22, UiStyle.MUTED)
	team_advice_label.name = "TeamAdvice"
	col.add_child(team_advice_label)
	_build_filters(col)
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
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 20)
	scroll.add_child(grid)
	UiStyle.fit_columns(self, scroll, grid, 340.0, 2)
	for form in entries:
		var f: Dictionary = form
		var id: String = str(f["family_id"])
		var button := UiStyle.make_pokemon_tile("", 24, 132)
		button.name = "Pick_" + id
		button.custom_minimum_size.x = 315
		grid.add_child(button)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 70)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# Silhouette, which marks the lock and does not give the creature away.
		button.add_theme_color_override("icon_disabled_color", Color(0.05, 0.07, 0.1, 0.9))
		button.pressed.connect(_select_species.bind(id))
		icons.request(button, str(f.get("sprite_dir", "")))
		# Keep the name clear of the badge.
		for st in ["normal", "hover", "pressed", "disabled"]:
			var surface: StyleBox = button.get_theme_stylebox(st)
			var flat: StyleBoxFlat = surface.get("base").duplicate() as StyleBoxFlat
			flat.content_margin_right = BADGE_R * 2.0 + 38.0
			button.add_theme_stylebox_override(st, UiStyle._fantasy(flat, Color(UiStyle.PANEL_EDGE, 0.78 if st != "disabled" else 0.35), true))
		entry_badges[id] = _attach_badge(button, str(content.family_role(id)), true)
		var grip := UiStyle.make_label("⇧", 30, UiStyle.GOLD)
		grip.name = "DragGrip"
		grip.anchor_left = 1.0
		grip.anchor_right = 1.0
		grip.anchor_top = 1.0
		grip.anchor_bottom = 1.0
		grip.offset_left = -62
		grip.offset_right = -4
		grip.offset_top = -57
		grip.offset_bottom = -4
		button.add_child(grip)
		entry_grips[id] = grip
		touch.add_item(button, Callable(), _open_detail.bind(id))
		TouchList.enable_keyboard_focus(button)
		entry_buttons[id] = button
	touch.drag_handle_width = 62.0
	touch.item_drag_started.connect(func(item: Control, pos: Vector2) -> void: _begin_entry_drag(item, pos))
	touch.item_drag_moved.connect(func(_item: Control, pos: Vector2) -> void: _update_entry_drag(pos))
	touch.item_drag_ended.connect(func(_item: Control, pos: Vector2, canceled: bool) -> void: _end_entry_drag(pos, canceled))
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


func _build_filters(col: VBoxContainer) -> void:
	var search_row := UiStyle.make_hbox(8)
	col.add_child(search_row)
	search_edit = LineEdit.new()
	search_edit.name = "TeamSearch"
	search_edit.custom_minimum_size.y = 68
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.clear_button_enabled = true
	search_edit.add_theme_font_override("font", Loc.font())
	search_edit.add_theme_font_size_override("font_size", 24)
	search_edit.add_theme_color_override("font_color", UiStyle.WHITE)
	search_edit.add_theme_stylebox_override("normal", UiStyle._box(UiStyle.BAND, UiStyle.PANEL_EDGE, Color.TRANSPARENT, 2))
	search_edit.add_theme_stylebox_override("focus", UiStyle._box(UiStyle.BAND, UiStyle.GOLD, Color.TRANSPARENT, 2))
	search_edit.text_changed.connect(func(value: String) -> void:
		filter_query = value
		_apply_filters())
	search_row.add_child(search_edit)
	filter_count = UiStyle.make_label("", 22, UiStyle.MUTED)
	filter_count.custom_minimum_size.x = 88
	search_row.add_child(filter_count)
	var filters := UiStyle.make_hbox(8)
	col.add_child(filters)
	state_option = _filter_option("TeamState")
	state_option.item_selected.connect(func(index: int) -> void:
		filter_state = ["all", "unlocked", "locked"][index]
		_apply_filters())
	filters.add_child(state_option)
	type_option = _filter_option("TeamType")
	for t in TYPE_IDS:
		for f in entries:
			if str((f as Dictionary).get("type", "")) == t or str((f as Dictionary).get("secondary_type", "")) == t:
				_type_ids.append(t)
				break
	type_option.item_selected.connect(func(index: int) -> void:
		filter_type = "" if index == 0 else _type_ids[index - 1]
		_apply_filters())
	filters.add_child(type_option)
	role_option = _filter_option("TeamRole")
	role_option.item_selected.connect(func(index: int) -> void:
		filter_role = "" if index == 0 else ROLE_IDS[index - 1]
		_apply_filters())
	filters.add_child(role_option)


func _filter_option(id: String) -> OptionButton:
	var option := OptionButton.new()
	option.name = id
	option.custom_minimum_size = Vector2(80, 68)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.fit_to_longest_item = false
	option.clip_text = true
	option.add_theme_font_override("font", Loc.font())
	option.add_theme_font_size_override("font_size", 22)
	option.add_theme_color_override("font_color", UiStyle.WHITE)
	var button := UiStyle.make_button("", UiStyle.LINK_ACCENT, 22, 68)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		option.add_theme_stylebox_override(st, button.get_theme_stylebox(st))
	button.free()
	option.get_popup().add_theme_font_override("font", Loc.font())
	option.get_popup().add_theme_font_size_override("font_size", 26)
	return option


func _refresh_filter_texts() -> void:
	search_edit.placeholder_text = Loc.t("progress.team.search")
	for option in [state_option, type_option, role_option]:
		option.clear()
	for state in ["all", "unlocked", "locked"]:
		state_option.add_item(Loc.t("progress.team.filter." + state))
	type_option.add_item(Loc.t("pokedex.filter.type.any"))
	for t in _type_ids:
		type_option.add_item(Loc.t("type." + t))
	role_option.add_item(Loc.t("pokedex.filter.role.any"))
	for role in ROLE_IDS:
		role_option.add_item(Loc.role_name(role))
	state_option.select(["all", "unlocked", "locked"].find(filter_state))
	type_option.select(_type_ids.find(filter_type) + 1)
	role_option.select(ROLE_IDS.find(filter_role) + 1)


func _apply_filters() -> void:
	if entry_buttons.is_empty():
		return
	var shown := 0
	var query: String = filter_query.strip_edges().to_lower()
	for f in entries:
		var item: Dictionary = f
		var id: String = str(item["family_id"])
		var available := is_selectable(id)
		var visible := (filter_state == "all" or (filter_state == "unlocked") == available)
		if filter_type != "":
			visible = visible and (available or _role_visible(id)) and (str(item.get("type", "")) == filter_type or str(item.get("secondary_type", "")) == filter_type)
		if filter_role != "":
			visible = visible and (available or _role_visible(id)) and content.family_role(id) == filter_role
		if query != "":
			var number := "%03d" % int(item["dex"])
			var names := [str(item.get("name_en", "")), str(item.get("name_zh", "")), _name(id)] if available or _role_visible(id) else []
			var match_query := number.contains(query)
			for candidate in names:
				match_query = match_query or candidate.to_lower().contains(query)
			visible = visible and match_query
		(entry_buttons[id] as Button).visible = visible
		if visible:
			shown += 1
	filter_count.text = Loc.t("progress.team.filter_count", {"shown": shown, "total": entries.size()})


# In the middle of the right edge for list entries, top right for team slots.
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


# Buttons tint their children. Cancel the tint so the role colours stay recognisable, but follow the opacity.
func _keep_badge_colors(badge: Control, parent_mod: Color) -> void:
	badge.modulate = Color(1.0 / maxf(0.05, parent_mod.r), 1.0 / maxf(0.05, parent_mod.g), 1.0 / maxf(0.05, parent_mod.b), 1.0)


# Families never met do not reveal their role.
func _role_visible(family_id: String) -> bool:
	if progress == null or is_selectable(family_id):
		return true
	return progress.has_method("is_family_known") and progress.is_family_known(family_id)


func _process(_delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()
	_poll_slot_long_press()


func _slot_now() -> int:
	return int(slot_clock_msec.call()) if slot_clock_msec.is_valid() else Time.get_ticks_msec()


func _slot_at(pos: Vector2) -> int:
	for i in slot_buttons.size():
		if slot_buttons[i].get_global_rect().has_point(pos):
			return i
	# Allow a finger to land in the space between slots or slightly above/below them.
	var row_rect := slots_row.get_global_rect().grow(22.0)
	if row_rect.has_point(pos):
		var nearest := 0
		var distance := INF
		for i in slot_buttons.size():
			var d := absf(slot_buttons[i].get_global_rect().get_center().x - pos.x)
			if d < distance:
				distance = d
				nearest = i
		return nearest
	return -1


func _entry_at(pos: Vector2) -> String:
	if scroll == null or not scroll.get_global_rect().has_point(pos):
		return ""
	for id in entry_buttons:
		var button: Button = entry_buttons[id]
		if button.visible and not button.disabled and button.get_global_rect().has_point(pos):
			return str(id)
	return ""


func _make_drag_ghost(id: String, pos: Vector2) -> void:
	_clear_drag_ghost()
	_slot_ghost = UiStyle.make_pokemon_tile(_name(id), 22, 92)
	_slot_ghost.icon = icons.icon_for_dir(str(content.form(content.team_form(id)).get("sprite_dir", "")))
	_slot_ghost.expand_icon = true
	_slot_ghost.add_theme_constant_override("icon_max_width", 52)
	_slot_ghost.custom_minimum_size.x = 176
	_slot_ghost.size = Vector2(176, 92)
	_slot_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_ghost.modulate.a = 0.92
	_slot_ghost.z_index = 20
	add_child(_slot_ghost)
	_move_drag_ghost(pos)


func _move_drag_ghost(pos: Vector2) -> void:
	if _slot_ghost != null:
		_slot_ghost.position = get_global_transform().affine_inverse() * pos + Vector2(18, -106)
	var target := _slot_at(pos)
	for i in slot_buttons.size():
		var slot := slot_buttons[i]
		slot.pivot_offset = slot.size * 0.5
		slot.self_modulate = Color(1.12, 0.95, 0.58) if i == target else Color.WHITE
		slot.scale = Vector2.ONE * (1.045 if i == target else 1.0)
	for id in entry_buttons:
		(entry_buttons[id] as Button).self_modulate = Color(1.12, 0.95, 0.58) if str(id) == _entry_at(pos) and _slot_dragging else Color.WHITE


func _clear_drag_ghost() -> void:
	if _slot_ghost != null:
		_slot_ghost.queue_free()
		_slot_ghost = null
	for slot in slot_buttons:
		slot.self_modulate = Color.WHITE
		slot.scale = Vector2.ONE
	for id in entry_buttons:
		(entry_buttons[id] as Button).self_modulate = Color.WHITE


func _on_slots_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		slots_row.accept_event()
		if e.pressed:
			_slot_down("touch", e.index, slots_row.get_global_transform() * e.position)
		elif e.canceled:
			_slot_end("touch", e.index, Vector2.INF, true)
		else:
			_slot_end("touch", e.index, slots_row.get_global_transform() * e.position)
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		slots_row.accept_event()
		_slot_move("touch", e.index, slots_row.get_global_transform() * e.position)
	elif event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index != MOUSE_BUTTON_LEFT:
			return
		slots_row.accept_event()
		if e.pressed:
			_slot_down("mouse", 0, slots_row.get_global_transform() * e.position)
		else:
			_slot_end("mouse", 0, slots_row.get_global_transform() * e.position)
	elif event is InputEventMouseMotion and _slot_kind == "mouse":
		var e := event as InputEventMouseMotion
		slots_row.accept_event()
		_slot_move("mouse", 0, slots_row.get_global_transform() * e.position)


func _slot_down(kind: String, index: int, pos: Vector2) -> void:
	if _slot_kind != "":
		return
	if str(_slot_last_release["kind"]) != kind and _slot_now() - int(_slot_last_release["ms"]) < 700 \
			and pos.distance_to(_slot_last_release["pos"]) < 48.0:
		return
	var found := _slot_at(pos)
	if found < 0:
		return
	_slot_kind = kind
	_slot_touch_index = index
	_slot_start = found
	_slot_press_pos = pos
	_slot_press_ms = _slot_now()
	_slot_dragging = false
	_slot_long_done = false


func _slot_move(kind: String, index: int, pos: Vector2) -> void:
	if kind != _slot_kind or index != _slot_touch_index:
		return
	if not _slot_dragging and pos.distance_to(_slot_press_pos) >= SLOT_DRAG_SLOP:
		_slot_dragging = true
		_slot_long_done = false
		_make_drag_ghost(selected[_slot_start], pos)
	if _slot_dragging:
		_move_drag_ghost(pos)


func _slot_end(kind: String, index: int, pos: Vector2, canceled: bool = false) -> void:
	if kind != _slot_kind or index != _slot_touch_index:
		return
	_slot_last_release = {"kind": kind, "ms": _slot_now(), "pos": pos}
	if not canceled:
		if _slot_dragging:
			var target := _slot_at(pos)
			if target >= 0 and target != _slot_start:
				_swap_slots(_slot_start, target)
			elif target < 0:
				var entry := _entry_at(pos)
				if entry != "":
					slot_index = _slot_start
					_select_species(entry)
		elif not _slot_long_done and _slot_at(pos) == _slot_start:
			if _slot_now() - _slot_press_ms >= SLOT_LONG_PRESS_MS:
				_open_detail(selected[_slot_start])
			else:
				_choose_slot(_slot_start)
	_clear_drag_ghost()
	_slot_kind = ""
	_slot_start = -1
	_slot_dragging = false


func _begin_entry_drag(item: Control, pos: Vector2) -> void:
	if not item is Button or (item as Button).disabled:
		return
	_entry_drag_id = str(item.name).trim_prefix("Pick_")
	_entry_dragging = true
	_make_drag_ghost(_entry_drag_id, pos)
	_move_drag_ghost(pos)


func _update_entry_drag(pos: Vector2) -> void:
	if _entry_dragging:
		_move_drag_ghost(pos)


func _end_entry_drag(pos: Vector2, canceled: bool = false) -> void:
	if not _entry_dragging:
		return
	if not canceled:
		var target := _slot_at(pos)
		if target >= 0:
			slot_index = target
			_select_species(_entry_drag_id)
	_entry_dragging = false
	_entry_drag_id = ""
	_clear_drag_ghost()


# List and slot Controls stop receiving gui_input after the pointer leaves them.
# Continue active drags at viewport level so upward and downward drops both work.
func _input(event: InputEvent) -> void:
	if not _entry_dragging and _slot_kind == "":
		return
	var pos := Vector2.ZERO
	var ending := false
	var canceled := false
	var kind := ""
	var index := 0
	if event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		kind = "touch"
		index = e.index
		pos = e.position
	elif event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		kind = "touch"
		index = e.index
		pos = e.position
		ending = not e.pressed
		canceled = e.canceled
	elif event is InputEventMouseMotion:
		kind = "mouse"
		pos = (event as InputEventMouseMotion).position
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		kind = "mouse"
		pos = (event as InputEventMouseButton).position
		ending = not (event as InputEventMouseButton).pressed
	else:
		return
	if _slot_kind == kind and _slot_touch_index == index:
		if ending:
			_slot_end(kind, index, pos, canceled)
		else:
			_slot_move(kind, index, pos)
	elif _entry_dragging:
		if ending:
			touch.finish_external_drag(pos, canceled)
			_end_entry_drag(pos, canceled)
		else:
			_update_entry_drag(pos)


func _poll_slot_long_press() -> void:
	if _slot_kind != "" and not _slot_dragging and not _slot_long_done and _slot_now() - _slot_press_ms >= SLOT_LONG_PRESS_MS:
		_slot_long_done = true
		var id: String = selected[_slot_start]
		_slot_last_release = {"kind": _slot_kind, "ms": _slot_now(), "pos": _slot_press_pos}
		_slot_kind = ""
		_slot_start = -1
		_open_detail(id)


func _swap_slots(from_index: int, to_index: int) -> void:
	var held: String = selected[from_index]
	selected[from_index] = selected[to_index]
	selected[to_index] = held
	slot_index = to_index
	ui_sound.emit("ui_click")
	refresh_texts()
	_pulse_slot.call_deferred(from_index)
	_pulse_slot.call_deferred(to_index)


func _pulse_slot(index: int) -> void:
	if index < 0 or index >= slot_buttons.size() or not is_inside_tree():
		return
	var slot: Button = slot_buttons[index]
	slot.pivot_offset = slot.size * 0.5
	slot.scale = Vector2.ONE * 1.08
	slot.self_modulate = Color(1.22, 1.08, 0.66)
	var tween := slot.create_tween().set_parallel(true)
	tween.tween_property(slot, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "self_modulate", Color.WHITE, 0.24)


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
	detail_form = content.team_form(family_id)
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
	UiStyle.center_content(overlay, margin, 24, 1100.0)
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
	# Use the Pokédex only to build the detail text; the page never enters the tree.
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


# The button is disabled already; this also covers the keyboard.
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
	_pulse_slot.call_deferred(slot_index)
	if old_index >= 0 and old_index != slot_index:
		_pulse_slot.call_deferred(old_index)


# Red by default for errors; pass another colour for neutral notes such as the planning timer.
func set_status(text: String, color: Color = UiStyle.RED) -> void:
	if status_label != null:
		status_label.text = text
		status_label.add_theme_color_override("font_color", color)


func _name(id: String) -> String:
	return content.family_name(id)


func refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t(title_key)
	hint_label.text = Loc.t("progress.team.hint" if progress != null else "progress.team.hint_preview")
	# Mentions only what the team lacks.
	var roles: Array[String] = []
	for family_id in selected:
		roles.append(str(content.family_role(family_id)))
	var gap_key := "progress.team.gap.balanced"
	if not roles.has("defender"):
		gap_key = "progress.team.gap.defender"
	elif not roles.has("supporter"):
		gap_key = "progress.team.gap.supporter"
	team_advice_label.text = Loc.t(gap_key)
	for i in 3:
		var slot := slot_buttons[i]
		slot.text = Loc.t("progress.team.slot", {"number": i + 1, "name": _name(selected[i])})
		slot.modulate = Color.WHITE if i == slot_index else Color(0.7, 0.7, 0.7)
		var sf: Dictionary = content.form(content.team_form(selected[i]))
		slot.icon = icons.icon_for_dir(str(sf.get("sprite_dir", "")))
		(slot_badges[i] as Control).call("set_role", str(content.family_role(selected[i])))
		_keep_badge_colors(slot_badges[i], slot.modulate)
	for raw in entries:
		var f: Dictionary = raw
		var id: String = str(f["family_id"])
		var button: Button = entry_buttons[id]
		var dex := "%03d" % int(f["dex"])
		(entry_badges[id] as Control).visible = _role_visible(id)
		(entry_grips[id] as Label).visible = is_selectable(id)
		if is_selectable(id):
			button.disabled = false
			button.text = Loc.t("progress.team.entry", {"dex": dex, "name": _name(id)})
			button.modulate = UiStyle.PLAYER_ACCENT if selected.has(id) else Color.WHITE
		else:
			button.disabled = true
			# Families never met keep their name secret. Every locked family comes from an egg.
			var shown: String = progress.family_display_name(id) if progress != null else _name(id)
			button.text = Loc.t("pokedex.team.entry_locked", {"dex": dex, "name": shown})
			button.modulate = Color(1, 1, 1, 0.75)
		_keep_badge_colors(entry_badges[id], button.modulate)
	save_button.text = Loc.t("progress.team.save")
	back_button.text = Loc.t("progress.back")
	_refresh_filter_texts()
	_apply_filters()


func _on_locale_changed(_locale: String) -> void:
	refresh_texts()
	if detail != null and detail_form != "":
		var family_id: String = content.family_of(detail_form)
		var keep_scroll := detail_scroll.scroll_vertical if detail_scroll != null else 0
		_open_detail(family_id, false)
		_restore_detail_scroll.call_deferred(keep_scroll)
