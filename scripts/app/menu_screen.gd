extends Control

# Main menu. When this device holds a valid resume ticket it offers "return to room" instead of resuming by itself, so a new
# tab does not push out an old one that is still playing. set_coop_notice shows a line about co-op rewards collected at startup.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")
const DEX_ICON := preload("res://assets/ui/expedition/encyclopedia.png")
const SETTINGS_ICON := preload("res://assets/ui/expedition/settings.png")

class MenuMedallion extends Control:
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 38.0, Color("0a191d"))
		draw_arc(c, 38.0, 0, TAU, 48, Color("b79d60"), 3.0, true)
		draw_arc(c, 32.0, PI, TAU, 24, Color("db6b59"), 20.0, true)
		draw_arc(c, 32.0, 0, PI, 24, Color("e8e1ce"), 20.0, true)
		draw_line(c + Vector2(-32, 0), c + Vector2(32, 0), Color("0a191d"), 7.0)
		draw_circle(c, 11.0, Color("0a191d"))
		draw_circle(c, 7.0, Color("f2cf70"))

signal solo_requested()
signal training_requested()
signal friend_requested()
signal pokedex_requested()
signal resume_requested()
signal eggs_requested()
signal saves_requested()
signal settings_requested()
signal ui_sound(ui_id: String)

const WebBridge := preload("res://scripts/app/web_bridge.gd")

var solo_button: Button
var friend_button: Button
var pokedex_button: Button
var resume_button: Button
var settings_button: Button
var guide_button: Button
var guide_overlay: ColorRect
var guide_panel: PanelContainer
var guide_title: Label
var guide_body: Label
var guide_start_button: Button
var guide_close_button: Button
var eggs_button: Button
var saves_button: Button
var move_gallery_button: Button
var developer_mode := false
var developer_label: Label
var title_label: Label
var subtitle_label: Label
var coop_notice_label: Label
var _coop_notice_key := ""
var _coop_notice_params: Dictionary = {}
var _entry_labels: Dictionary = {}   # Button -> [title Label, hint Label, title key, hint key]
var _egg_marks := 0
var _egg_ready := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UiStyle.BASE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 36)
	add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.name = "MenuScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var col := UiStyle.make_vbox(16)
	col.custom_minimum_size.x = UiStyle.CONTENT_WIDTH
	center.add_child(col)
	title_label = UiStyle.make_label("", 64, UiStyle.WHITE)
	col.add_child(title_label)
	subtitle_label = UiStyle.make_label("", 28, UiStyle.MUTED)
	col.add_child(subtitle_label)
	title_label.visible = false
	subtitle_label.visible = false
	var emblem := MenuMedallion.new()
	emblem.name = "MenuMedallion"
	emblem.custom_minimum_size = Vector2(0, 88)
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(emblem)
	if developer_mode:
		developer_label = UiStyle.make_label(Loc.t("menu.developer_mode"), 24, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		developer_label.name = "DeveloperMode"
		col.add_child(developer_label)
	solo_button = _entry(col, "SoloPractice", "menu.solo", "menu.solo.hint", UiStyle.PLAYER_ACCENT)
	solo_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		solo_requested.emit())
	# The web build opens the story through WebBridge's origin: in the same tab on this site, or in a new tab from itch.io, whose
	# package does not contain it. The Mac app opens it in its own WebKit window.
	if OS.has_feature("web") or OS.has_feature("rumblefield_mac"):
		var story_button := _entry(col, "StoryAdventure", "menu.story", "menu.story.hint", UiStyle.GOLD)
		story_button.pressed.connect(func() -> void:
			ui_sound.emit("ui_click")
			if OS.has_feature("rumblefield_mac"):
				var contents := OS.get_executable_path().get_base_dir().get_base_dir()
				var helper := contents.path_join("Helpers/Adventure.app")
				if not FileAccess.file_exists(helper.path_join("Contents/MacOS/Adventure")) or OS.create_process("/usr/bin/open", [helper]) < 0:
					OS.shell_open(AppSettings.configured_site_url() + "/prologue/")
				return
			JavaScriptBridge.eval(story_url_script(WebBridge.new().get_origin()), true))
	if OS.has_feature("rumblefield_mac"):
		var contents := OS.get_executable_path().get_base_dir().get_base_dir()
		var helper := contents.path_join("Helpers/Adventure.app")
		if DirAccess.dir_exists_absolute(helper.path_join("Contents/Resources/embedded")):
			var couch_button := _entry(col, "LocalCoop", "menu.local_coop", "menu.local_coop.hint", UiStyle.PLAYER_ACCENT)
			couch_button.pressed.connect(func() -> void:
				ui_sound.emit("ui_click")
				OS.create_process("/usr/bin/open", ["-a", helper, "rumblefield-adventure://local/couch"]))
	var training_button := _entry(col, "Training", "menu.training", "menu.training.hint", UiStyle.GREEN)
	training_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		training_requested.emit())
	friend_button = _entry(col, "PlayWithAFriend", "menu.friend", "menu.friend.hint", UiStyle.RIVAL_ACCENT)
	friend_button.visible = not developer_mode
	friend_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		friend_requested.emit())
	resume_button = _entry(col, "ResumeRoom", "menu.resume", "menu.resume.hint", UiStyle.LINK_ACCENT)
	resume_button.visible = false
	resume_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		resume_requested.emit())
	var links := UiStyle.make_hbox(12)
	col.add_child(links)
	eggs_button = UiStyle.make_button("", UiStyle.GOLD, 30, 96)
	eggs_button.name = "Eggs"
	eggs_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var egg_icon = EggUi.EggIcon.new("common", Vector2(48, 58))
	egg_icon.position = Vector2(10, 18)
	eggs_button.add_child(egg_icon)
	eggs_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		eggs_requested.emit())
	links.add_child(eggs_button)
	pokedex_button = UiStyle.make_button("", UiStyle.GREEN, 30, 96)
	pokedex_button.name = "Pokedex"
	pokedex_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pokedex_button.icon = DEX_ICON
	pokedex_button.add_theme_constant_override("icon_max_width", 46)
	pokedex_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		pokedex_requested.emit())
	links.add_child(pokedex_button)
	var save_row := UiStyle.make_hbox(12)
	col.add_child(save_row)
	saves_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 30, 96)
	saves_button.name = "SaveManagement"
	saves_button.visible = not developer_mode
	saves_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	saves_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		saves_requested.emit())
	save_row.add_child(saves_button)
	if OS.has_feature("web") or OS.has_feature("rumblefield_mac"):
		move_gallery_button = UiStyle.make_button("", UiStyle.GREEN, 30, 96)
		move_gallery_button.name = "MoveGallery"
		move_gallery_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		move_gallery_button.pressed.connect(func() -> void:
			var url := "move-gallery/?lang=en" if Loc.get_locale() == "en" else "move-gallery/"
			if OS.has_feature("rumblefield_mac"):
				OS.shell_open(AppSettings.configured_site_url() + "/" + url)
				return
			JavaScriptBridge.eval("window.location.assign(%s)" % JSON.stringify(url), true))
		save_row.add_child(move_gallery_button)
	coop_notice_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	coop_notice_label.name = "CoopNotice"
	coop_notice_label.visible = false
	col.add_child(coop_notice_label)
	var help_row := UiStyle.make_hbox(12)
	col.add_child(help_row)
	guide_button = UiStyle.make_button("", UiStyle.GOLD, 30, 80.0)
	guide_button.name = "HowToPlay"
	guide_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		guide_overlay.visible = true)
	help_row.add_child(guide_button)
	settings_button = UiStyle.make_button("", UiStyle.DIM, 30, 80.0)
	settings_button.name = "Settings"
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.icon = SETTINGS_ICON
	settings_button.add_theme_constant_override("icon_max_width", 40)
	settings_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		settings_requested.emit())
	help_row.add_child(settings_button)
	_build_guide_overlay()
	refresh_texts()


func _build_guide_overlay() -> void:
	guide_overlay = ColorRect.new()
	guide_overlay.name = "GuideOverlay"
	guide_overlay.color = Color(0.02, 0.05, 0.07, 0.9)
	guide_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	guide_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide_overlay.visible = false
	add_child(guide_overlay)
	guide_panel = UiStyle.make_panel()
	guide_panel.name = "GuidePanel"
	guide_overlay.add_child(guide_panel)
	var guide_scroll := ScrollContainer.new()
	guide_scroll.name = "GuideScroll"
	guide_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	guide_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide_panel.add_child(guide_scroll)
	var v := UiStyle.make_vbox(20)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_scroll.add_child(v)
	guide_title = UiStyle.make_label("", 42, UiStyle.WHITE)
	v.add_child(guide_title)
	guide_body = UiStyle.make_label("", 30, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(guide_body)
	guide_start_button = UiStyle.make_button("", UiStyle.GREEN, 32, 102.0)
	guide_start_button.pressed.connect(func() -> void:
		guide_overlay.visible = false
		ui_sound.emit("ui_click")
		solo_requested.emit())
	v.add_child(guide_start_button)
	guide_close_button = UiStyle.make_button("", UiStyle.DIM, 30, 80.0)
	guide_close_button.pressed.connect(func() -> void:
		guide_overlay.visible = false
		ui_sound.emit("ui_click"))
	v.add_child(guide_close_button)
	guide_overlay.resized.connect(_fit_guide)
	_fit_guide()


func _fit_guide() -> void:
	if guide_panel == null:
		return
	var area := guide_overlay.size
	guide_panel.size = Vector2(minf(620.0, area.x - 40.0), minf(700.0, area.y - 80.0))
	guide_panel.position = (area - guide_panel.size) * 0.5


func set_resume_available(on: bool) -> void:
	if resume_button != null:
		resume_button.visible = on


func set_egg_summary(marks: int, ready: int) -> void:
	_egg_marks = marks
	_egg_ready = ready
	refresh_texts()


# An empty key hides the line.
func set_coop_notice(key: String, params: Dictionary = {}) -> void:
	_coop_notice_key = key
	_coop_notice_params = params.duplicate()
	refresh_texts()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("menu.title")
	subtitle_label.text = Loc.t("menu.subtitle")
	for b in _entry_labels:
		var parts: Array = _entry_labels[b]
		(parts[0] as Label).text = Loc.t(str(parts[2]))
		(parts[1] as Label).text = Loc.t(str(parts[3]))
	settings_button.text = Loc.t("menu.settings")
	guide_button.text = Loc.t("menu.guide")
	guide_title.text = Loc.t("menu.guide.title")
	guide_body.text = Loc.t("menu.guide.body")
	guide_start_button.text = Loc.t("menu.guide.start")
	guide_close_button.text = Loc.t("menu.guide.close")
	pokedex_button.text = Loc.t("menu.pokedex")
	eggs_button.text = Loc.t("menu.eggs_ready", {"count": _egg_ready}) if _egg_ready > 0 else Loc.t("menu.eggs", {"marks": _egg_marks})
	saves_button.text = Loc.t("menu.saves")
	if move_gallery_button != null:
		move_gallery_button.text = Loc.t("menu.move_gallery")
	coop_notice_label.visible = _coop_notice_key != ""
	coop_notice_label.text = Loc.t(_coop_notice_key, _coop_notice_params) if _coop_notice_key != "" else ""


func _on_locale_changed(_locale: String) -> void:
	if developer_label != null:
		developer_label.text = Loc.t("menu.developer_mode")
	refresh_texts()


func _entry(col: VBoxContainer, node_name: String, title_key: String, hint_key: String, accent: Color) -> Button:
	# Both entries have the same size. Their labels ignore clicks.
	var b := UiStyle.make_button("", accent, 40, 150.0)
	b.name = node_name
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(8)
	center.add_child(v)
	var labels: Array = []
	for pair in [[42, UiStyle.WHITE], [26, accent]]:
		var l := UiStyle.make_label("", int(pair[0]), pair[1])
		# A CenterContainer sizes to its content, so wrapping would collapse the label.
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		v.add_child(l)
		labels.append(l)
	_entry_labels[b] = [labels[0], labels[1], title_key, hint_key]
	col.add_child(b)
	return b


# JavaScript that opens the story. An empty origin falls back to a relative address.
static func story_url_script(origin: String) -> String:
	if origin == "":
		return "window.location.assign('prologue/')"
	var url := origin.trim_suffix("/") + "/prologue/"
	return "(function(u){if(u.indexOf(window.location.origin+'/')===0)window.location.assign(u);else window.open(u,'_blank','noopener');})(%s)" % JSON.stringify(url)
