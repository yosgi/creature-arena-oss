extends Control

# 单人练习队伍预览：前 100 图鉴中的 44 条初始进化线可选，正式解锁规则由单人进度系统接入。
const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal team_confirmed(team: Array)
signal back_requested()
signal ui_sound(ui_id: String)

var entries: Array = []
var selected: Array[String] = ["pikachu", "squirtle", "bulbasaur"]
var slot_index := 0
var sprites = null
var title_label: Label
var hint_label: Label
var slot_buttons: Array[Button] = []
var entry_buttons: Dictionary = {}
var save_button: Button
var back_button: Button

func setup(p_sprites, team: Array) -> void:
	sprites = p_sprites
	var text := FileAccess.get_file_as_string("res://data/roster_001_100.json")
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		for raw in (parsed as Dictionary).get("forms", []):
			if raw is Dictionary and int((raw as Dictionary).get("stage", 0)) == 1:
				entries.append(raw)
	if team.size() == 3:
		selected.clear()
		for id in team:
			selected.append(str(id))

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
	var col := UiStyle.make_vbox(14)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44)
	col.add_child(title_label)
	hint_label = UiStyle.make_label("", 25, UiStyle.MUTED)
	col.add_child(hint_label)
	var slots := UiStyle.make_hbox(8)
	col.add_child(slots)
	for i in 3:
		var slot := UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 26, 106)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_choose_slot.bind(i))
		slots.add_child(slot)
		slot_buttons.append(slot)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)
	for form in entries:
		var f: Dictionary = form
		var id: String = str(f["id"])
		var button := UiStyle.make_button("", UiStyle.LINK_ACCENT, 25, 104)
		button.custom_minimum_size.x = 300
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_species.bind(id))
		if sprites != null:
			var sset = sprites.get_sprite_set(str(f["sprite_dir"]), Color.WHITE)
			if not sset.is_placeholder:
				button.icon = sset.get_anim("idle").get_frame(0, 0.0, true)
				button.expand_icon = true
		grid.add_child(button)
		entry_buttons[id] = button
	save_button = UiStyle.make_button("", UiStyle.GREEN, 32, 92)
	save_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		team_confirmed.emit(selected.duplicate()))
	col.add_child(save_button)
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 80)
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	refresh_texts()

func _choose_slot(index: int) -> void:
	slot_index = index
	ui_sound.emit("ui_click")
	refresh_texts()

func _select_species(id: String) -> void:
	var old_index := selected.find(id)
	if old_index >= 0 and old_index != slot_index:
		var previous: String = selected[slot_index]
		selected[old_index] = previous
	selected[slot_index] = id
	ui_sound.emit("ui_click")
	refresh_texts()

func _name(id: String) -> String:
	for raw in entries:
		var f: Dictionary = raw
		if str(f["id"]) == id:
			return str(f["name_zh"] if Loc.get_locale() == "zh_CN" else f["name_en"])
	return id

func refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("team.title")
	hint_label.text = Loc.t("team.hint")
	for i in 3:
		slot_buttons[i].text = Loc.t("team.slot", {"number": i + 1, "name": _name(selected[i])})
		slot_buttons[i].modulate = Color.WHITE if i == slot_index else Color(0.7, 0.7, 0.7)
	for raw in entries:
		var f: Dictionary = raw
		var id: String = str(f["id"])
		var button: Button = entry_buttons[id]
		button.text = "#%03d %s" % [int(f["dex"]), _name(id)]
		button.modulate = UiStyle.PLAYER_ACCENT if selected.has(id) else Color.WHITE
	save_button.text = Loc.t("team.save")
	back_button.text = Loc.t("team.back")

func _on_locale_changed(_locale: String) -> void:
	refresh_texts()
