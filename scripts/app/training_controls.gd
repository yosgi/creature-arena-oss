extends Control

# Controls around a training battle: pick both creatures, change the opponent's behaviour, use the ultimate.
# Replaces the battle HUD there and reports the free area for the arena. The rules are in training_session.gd.

const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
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
var picker: Control
var _side := "player"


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


func _open_picker(side: String) -> void:
	_side = side
	var forms: Array = []
	for form in session.content.forms:
		if session.can_select_form(form["id"]):
			forms.append(form["id"])
	picker = PokedexScreen.new()
	picker.name = "TrainingPicker"
	picker.setup_picker(session.content, forms, side)
	picker.back_requested.connect(_close_picker)
	picker.form_selected.connect(_select)
	picker.ui_sound.connect(func(ui_id: String) -> void: ui_sound.emit(ui_id))
	add_child(picker)


func _close_picker() -> void:
	if is_instance_valid(picker):
		picker.hide()
		picker.queue_free()
		picker = null


func _select(form_id: String) -> void:
	if session.set_fighter(_side, form_id):
		_close_picker()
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
