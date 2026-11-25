extends Control

const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")

signal field_changed(rect: Rect2)
signal ui_sound(ui_id: String)

var session
var field: Control
var title: Label
var player_button: Button
var opponent_button: Button
var behavior_button: Button
var ultimate_button: Button
var back_button: Button
var picker: ColorRect
var picker_title: Label
var search: LineEdit
var results: ScrollContainer
var form_rows: VBoxContainer
var no_results: Label
var close_button: Button
var _side := "player"
var _forms: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var column := UiStyle.make_vbox(0)
	column.mouse_filter = MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	add_child(column)
	var ticker_space := Control.new()
	ticker_space.mouse_filter = MOUSE_FILTER_IGNORE
	ticker_space.custom_minimum_size.y = BattleTicker.height_for(size)
	column.add_child(ticker_space)
	resized.connect(func(): ticker_space.custom_minimum_size.y = BattleTicker.height_for(size))
	title = UiStyle.make_label("", 31, UiStyle.GOLD)
	title.custom_minimum_size.y = 64
	column.add_child(title)
	field = Control.new()
	field.mouse_filter = MOUSE_FILTER_IGNORE
	field.size_flags_vertical = SIZE_EXPAND_FILL
	field.resized.connect(_emit_field.call_deferred)
	column.add_child(field)

	var footer := UiStyle.make_panel()
	column.add_child(footer)
	var rows := UiStyle.make_vbox(10)
	footer.add_child(rows)
	var fighters := UiStyle.make_hbox(10)
	rows.add_child(fighters)
	player_button = _button(fighters, "ChoosePlayer", UiStyle.PLAYER_ACCENT, func(): _open_picker("player"))
	opponent_button = _button(fighters, "ChooseOpponent", UiStyle.RIVAL_ACCENT, func(): _open_picker("opponent"))
	var actions := UiStyle.make_hbox(10)
	rows.add_child(actions)
	behavior_button = _button(actions, "OpponentBehavior", UiStyle.RIVAL_ACCENT, session.cycle_opponent_mode)
	ultimate_button = _button(actions, "TrainingUltimate", UiStyle.GOLD, session.cast_ultimate)
	back_button = _button(actions, "TrainingBack", UiStyle.DIM, session.leave)
	_build_picker()
	refresh()


func _process(_delta: float) -> void:
	ultimate_button.disabled = not session.can_cast_ultimate()


func field_rect() -> Rect2:
	return field.get_rect()


func _emit_field() -> void:
	field_changed.emit(field_rect())


func _button(parent: Control, id: String, color: Color, action: Callable) -> Button:
	var button := UiStyle.make_button("", color, 28, 80)
	button.name = id
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(func():
		ui_sound.emit("ui_click")
		action.call())
	parent.add_child(button)
	return button


func _build_picker() -> void:
	picker = ColorRect.new()
	picker.name = "TrainingPicker"
	picker.color = Color(0.02, 0.06, 0.07, 0.94)
	picker.mouse_filter = MOUSE_FILTER_STOP
	picker.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	picker.hide()
	add_child(picker)

	var panel := UiStyle.make_panel()
	panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	panel.offset_left = 16
	panel.offset_right = -16
	panel.offset_top = 24
	panel.offset_bottom = -24
	picker.add_child(panel)
	var column := UiStyle.make_vbox(12)
	panel.add_child(column)
	picker_title = UiStyle.make_label("", 36, UiStyle.GOLD)
	column.add_child(picker_title)
	search = LineEdit.new()
	search.name = "SearchTrainingRoster"
	search.custom_minimum_size.y = 68
	search.clear_button_enabled = true
	search.add_theme_font_override("font", Loc.font())
	search.add_theme_font_size_override("font_size", 30)
	search.text_changed.connect(_filter_forms)
	column.add_child(search)

	results = ScrollContainer.new()
	results.name = "TrainingRoster"
	results.size_flags_vertical = SIZE_EXPAND_FILL
	results.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(results)
	form_rows = UiStyle.make_vbox(8)
	form_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	results.add_child(form_rows)
	no_results = UiStyle.make_label("", 30, UiStyle.MUTED)
	form_rows.add_child(no_results)
	close_button = _button(column, "CloseTrainingPicker", UiStyle.DIM, picker.hide)


func _build_form_rows() -> void:
	for raw in session.content.forms:
		var id := String(raw["id"])
		if not session.can_select_form(id):
			continue
		var dex := "%03d" % int(raw.get("dex", 0))
		var button := _button(form_rows, "Pick_" + id, UiStyle.LINK_ACCENT, _select.bind(id))
		_forms.append({"id": id, "dex": dex, "button": button})
	_refresh_form_labels()


func _refresh_form_labels() -> void:
	for entry in _forms:
		var button: Button = entry["button"]
		button.text = "%s   %s" % [entry["dex"], session.content.form_name(entry["id"])]
	_filter_forms(search.text)


func _filter_forms(value: String) -> void:
	var query := value.strip_edges().to_lower().trim_prefix("#")
	var any := false
	for entry in _forms:
		var button: Button = entry["button"]
		button.visible = query.is_empty() or button.text.to_lower().contains(query) or String(entry["id"]).contains(query)
		any = any or button.visible
	no_results.visible = not any
	results.scroll_vertical = 0


func _open_picker(side: String) -> void:
	_side = side
	if _forms.is_empty():
		_build_form_rows()
	search.clear()
	_filter_forms("")
	picker_title.text = Loc.t("training.pick." + _side)
	picker.show()


func _select(form_id: String) -> void:
	if session.set_fighter(_side, form_id):
		picker.hide()
		refresh()


func refresh() -> void:
	title.text = Loc.t("training.header")
	player_button.text = Loc.t("training.player", {"name": session.content.form_name(session.chosen["player"])})
	opponent_button.text = Loc.t("training.opponent", {"name": session.content.form_name(session.chosen["opponent"])})
	match session.opponent_mode:
		BattleSim.TrainingOpponent.FIGHT:
			behavior_button.text = Loc.t("training.behavior.fight")
		BattleSim.TrainingOpponent.STATIONARY:
			behavior_button.text = Loc.t("training.behavior.stationary")
		_:
			behavior_button.text = Loc.t("training.behavior.move")
	ultimate_button.text = Loc.t("training.ultimate")
	back_button.text = Loc.t("training.back")
	picker_title.text = Loc.t("training.pick." + _side)
	search.placeholder_text = Loc.t("training.search")
	no_results.text = Loc.t("training.no_results")
	close_button.text = Loc.t("room.cancel")
	if not _forms.is_empty():
		_refresh_form_labels()
