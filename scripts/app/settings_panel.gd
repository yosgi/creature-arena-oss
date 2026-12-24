extends Control

# Settings overlay for the menu and the battle: language, volume and mute. Changes only local settings and never pauses a
# battle. Usage: panel.setup(settings, sfx), then add_child. It emits closed and frees itself.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal closed()
signal quit_solo_requested()

const DIM_COLOR := Color(0.03, 0.05, 0.07, 0.72)

var settings = null      # settings_store.gd
var sfx = null           # sfx_player.gd or null
var music = null         # music_player.gd or null
var bridge = null        # web_bridge.gd or null

var title_label: Label
var language_label: Label
var lang_buttons: Dictionary = {}    # locale -> Button
var volume_label: Label
var volume_value_label: Label
var volume_slider: HSlider
var music_label: Label
var music_value_label: Label
var music_slider: HSlider
var mute_check: CheckButton
var note_label: Label
var credits_label: Label
var close_button: Button
var quit_solo_button: Button
var log_button: Button
var log_overlay: Control
var log_title: Label
var log_text: TextEdit
var log_copy_button: Button
var log_back_button: Button
var log_status: Label
var show_battle_note := false
var can_quit_solo := false


func setup(p_settings, p_sfx = null, p_battle: bool = false, p_quit_solo: bool = false, p_music = null, p_bridge = null) -> void:
	settings = p_settings
	sfx = p_sfx
	music = p_music
	bridge = p_bridge
	show_battle_note = p_battle
	can_quit_solo = p_quit_solo


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Block input below while the battle goes on.
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := UiStyle.make_panel()
	panel.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH, 0)
	center.add_child(panel)
	var col := UiStyle.make_vbox(22)
	panel.add_child(col)

	title_label = UiStyle.make_label("", 44, UiStyle.WHITE)
	col.add_child(title_label)

	language_label = UiStyle.make_label("", 28, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(language_label)
	var lang_row := UiStyle.make_hbox(16)
	col.add_child(lang_row)
	for code in Loc.LOCALES_ORDER_FOR_UI:
		var b := UiStyle.make_button("", UiStyle.LINK_ACCENT, 32, 96.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.name = "Lang_" + code
		b.pressed.connect(_on_language_pressed.bind(code))
		lang_row.add_child(b)
		lang_buttons[code] = b

	var vol_row := UiStyle.make_hbox(12)
	col.add_child(vol_row)
	volume_label = UiStyle.make_label("", 28, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	volume_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_row.add_child(volume_label)
	volume_value_label = UiStyle.make_label("", 28, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	volume_value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	vol_row.add_child(volume_value_label)
	volume_slider = HSlider.new()
	volume_slider.min_value = 0
	volume_slider.max_value = 100
	volume_slider.step = 5
	volume_slider.custom_minimum_size = Vector2(0, 64)
	volume_slider.focus_mode = Control.FOCUS_NONE
	volume_slider.add_theme_icon_override("grabber", _knob_texture(UiStyle.PLAYER_ACCENT))
	volume_slider.add_theme_icon_override("grabber_highlight", _knob_texture(UiStyle.GOLD))
	var track := StyleBoxFlat.new()
	track.bg_color = UiStyle.BUTTON_BG
	track.set_corner_radius_all(8)
	track.content_margin_top = 10
	track.content_margin_bottom = 10
	volume_slider.add_theme_stylebox_override("slider", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.PLAYER_ACCENT
	fill.set_corner_radius_all(8)
	fill.content_margin_top = 10
	fill.content_margin_bottom = 10
	volume_slider.add_theme_stylebox_override("grabber_area", fill)
	volume_slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	volume_slider.value_changed.connect(_on_volume_changed)
	col.add_child(volume_slider)
	var music_row := UiStyle.make_hbox(12)
	col.add_child(music_row)
	music_label = UiStyle.make_label("", 28, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	music_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	music_row.add_child(music_label)
	music_value_label = UiStyle.make_label("", 28, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	music_value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	music_row.add_child(music_value_label)
	music_slider = HSlider.new()
	music_slider.min_value = 0
	music_slider.max_value = 100
	music_slider.step = 5
	music_slider.custom_minimum_size = Vector2(0, 64)
	music_slider.focus_mode = Control.FOCUS_NONE
	music_slider.add_theme_icon_override("grabber", _knob_texture(UiStyle.PLAYER_ACCENT))
	music_slider.add_theme_icon_override("grabber_highlight", _knob_texture(UiStyle.GOLD))
	music_slider.add_theme_stylebox_override("slider", track)
	music_slider.add_theme_stylebox_override("grabber_area", fill)
	music_slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	music_slider.value_changed.connect(_on_music_volume_changed)
	col.add_child(music_slider)

	mute_check = CheckButton.new()
	mute_check.focus_mode = Control.FOCUS_NONE
	mute_check.custom_minimum_size = Vector2(0, 80)
	mute_check.add_theme_font_override("font", Loc.font())
	mute_check.add_theme_font_size_override("font_size", 30)
	mute_check.add_theme_color_override("font_color", UiStyle.WHITE)
	mute_check.add_theme_color_override("font_pressed_color", UiStyle.WHITE)
	mute_check.add_theme_color_override("font_hover_color", UiStyle.WHITE)
	mute_check.add_theme_color_override("font_hover_pressed_color", UiStyle.WHITE)
	mute_check.toggled.connect(_on_mute_toggled)
	col.add_child(mute_check)

	note_label = UiStyle.make_label("", 24, UiStyle.DIM)
	note_label.visible = show_battle_note
	col.add_child(note_label)
	quit_solo_button = UiStyle.make_button("", UiStyle.RED, 30, 88.0)
	quit_solo_button.name = "QuitSoloBattle"
	quit_solo_button.visible = can_quit_solo
	quit_solo_button.pressed.connect(func() -> void:
		_click()
		quit_solo_requested.emit()
		close())
	col.add_child(quit_solo_button)

	# The leohpaz sounds are CC-BY 4.0 and must be credited in the game (see the README in the audio folder).
	credits_label = UiStyle.make_label("", 20, UiStyle.DIM)
	credits_label.name = "Credits"
	credits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(credits_label)

	var bottom_row := UiStyle.make_hbox(12)
	col.add_child(bottom_row)
	log_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 30, 100.0)
	log_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_button.pressed.connect(_open_log)
	bottom_row.add_child(log_button)
	close_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 34, 100.0)
	close_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_button.pressed.connect(close)
	bottom_row.add_child(close_button)
	_build_log_overlay()

	_sync_controls()
	refresh_texts()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("settings.title")
	language_label.text = Loc.t("settings.language")
	for code in lang_buttons:
		(lang_buttons[code] as Button).text = Loc.language_name(str(code))
	volume_label.text = Loc.t("settings.sfx_volume")
	volume_value_label.text = Loc.t("settings.volume_value", {"percent": int(round(volume_slider.value))})
	music_label.text = Loc.t("settings.music_volume")
	music_value_label.text = Loc.t("settings.volume_value", {"percent": int(round(music_slider.value))})
	mute_check.text = Loc.t("settings.mute")
	note_label.text = Loc.t("settings.battle_note")
	credits_label.text = Loc.t("settings.credits")
	quit_solo_button.text = Loc.t("settings.quit_solo")
	close_button.text = Loc.t("settings.close")
	log_button.text = Loc.t("settings.log")
	log_title.text = Loc.t("settings.log_title")
	log_copy_button.text = Loc.t("settings.log_copy")
	log_back_button.text = Loc.t("settings.log_back")


func _build_log_overlay() -> void:
	log_overlay = Control.new()
	log_overlay.name = "DiagnosticLog"
	log_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(log_overlay)
	var bg := ColorRect.new()
	bg.color = DIM_COLOR
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	log_overlay.add_child(margin)
	var panel := UiStyle.make_panel()
	margin.add_child(panel)
	var col := UiStyle.make_vbox(16)
	panel.add_child(col)
	log_title = UiStyle.make_label("", 36, UiStyle.WHITE)
	col.add_child(log_title)
	log_text = TextEdit.new()
	log_text.name = "DiagnosticText"
	log_text.editable = false
	log_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_text.add_theme_font_override("font", Loc.font())
	log_text.add_theme_font_size_override("font_size", 22)
	col.add_child(log_text)
	log_status = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(log_status)
	var row := UiStyle.make_hbox(12)
	col.add_child(row)
	log_copy_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 30, 88.0)
	log_copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_copy_button.pressed.connect(_copy_log)
	row.add_child(log_copy_button)
	log_back_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 30, 88.0)
	log_back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_back_button.pressed.connect(func() -> void: log_overlay.visible = false)
	row.add_child(log_back_button)
	log_overlay.visible = false


func _open_log() -> void:
	_click()
	log_status.text = ""
	log_text.text = str(bridge.call("diagnostic_text")) if bridge != null and bridge.has_method("diagnostic_text") else ""
	log_overlay.visible = true


func _copy_log() -> void:
	_click()
	if bridge == null or not bridge.has_method("copy_to_clipboard"):
		log_status.text = Loc.t("settings.log_copy_failed")
		return
	if bridge.has_signal("copy_finished"):
		bridge.copy_finished.connect(_on_log_copy_finished, CONNECT_ONE_SHOT)
	bridge.call("copy_to_clipboard", log_text.text)


func _on_log_copy_finished(ok: bool) -> void:
	log_status.text = Loc.t("settings.log_copied" if ok else "settings.log_copy_failed")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		if log_overlay.visible:
			log_overlay.visible = false
		else:
			close()


func close() -> void:
	_click()
	closed.emit()
	queue_free()


func _sync_controls() -> void:
	var lang := Loc.get_locale()
	var vol := 0.7
	var is_muted := false
	if settings != null:
		lang = str(settings.language)
		vol = float(settings.sfx_volume)
		is_muted = bool(settings.muted)
	for code in lang_buttons:
		(lang_buttons[code] as Button).set_pressed_no_signal(str(code) == lang)
	volume_slider.set_value_no_signal(round(vol * 100.0))
	music_slider.set_value_no_signal(round(float(settings.music_volume if settings != null else 0.45) * 100.0))
	mute_check.set_pressed_no_signal(is_muted)


func _on_locale_changed(_locale: String) -> void:
	if title_label != null:
		_sync_controls()
		refresh_texts()


func _on_language_pressed(code: String) -> void:
	_click()
	if settings != null:
		settings.set_language(code)
	else:
		Loc.set_locale(code)
	_sync_controls()


func _on_volume_changed(value: float) -> void:
	var linear := clampf(value / 100.0, 0.0, 1.0)
	if settings != null:
		settings.set_sfx_volume(linear)
	if sfx != null:
		sfx.set_volume(linear)
	volume_value_label.text = Loc.t("settings.volume_value", {"percent": int(round(value))})
	# A click as a sample of the volume; throttling keeps it from becoming a rattle.
	_click()


func _on_mute_toggled(on: bool) -> void:
	if settings != null:
		settings.set_muted(on)
	if sfx != null:
		sfx.set_muted(on)
	if music != null:
		music.set_muted(on)
	_click()


func _on_music_volume_changed(value: float) -> void:
	var linear := clampf(value / 100.0, 0.0, 1.0)
	if settings != null:
		settings.set_music_volume(linear)
	if music != null:
		music.set_volume(linear)
	music_value_label.text = Loc.t("settings.volume_value", {"percent": int(round(value))})


func _click() -> void:
	if sfx != null:
		sfx.play_ui("ui_click")


static func _knob_texture(color: Color) -> Texture2D:
	var img := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in 40:
		for x in 40:
			if Vector2(x - 19.5, y - 19.5).length() <= 19.0:
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)
