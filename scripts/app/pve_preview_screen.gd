extends Control

# Shows the random opponent of a solo challenge before the battle: name, difficulty, team, terrain and reward.
# Going back keeps the run. The preview does not mark creatures as seen, and families never met appear as silhouettes.
# Usage: s = PvePreviewScreen.new(); s.setup(progress, icons, begin_result); add_child(s)

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamRecommendation := preload("res://scripts/app/team_recommendation.gd")

signal fight_requested(begin_result: Dictionary)
signal back_requested()
signal team_requested()
signal ui_sound(ui_id: String)

const ICON_SIZE := 120.0
const SILHOUETTE := Color(0.05, 0.07, 0.1, 1.0)
const DIFFICULTY_COLORS := {"easy": Color("60df85"), "normal": Color("83c5df"), "hard": Color("ee965d")}
const ENCOUNTERS_PATH := "res://data/pve_encounters.json"
const FALLBACK_POWER := {"easy": 1, "normal": 3, "hard": 5}

var progress = null
var icons = null
var begin: Dictionary = {}
var title_label: Label
var npc_label: Label
var difficulty_label: Label
var resumed_label: Label
var team_title: Label
var team_names: Array[Label] = []
var team_icons: Array[TextureRect] = []
var own_team_title: Label
var own_team_names: Array[Label] = []
var own_team_icons: Array[TextureRect] = []
var terrain_label: Label
var reward_label: Label
var back_note: Label
var fight_button: Button
var edit_button: Button
var recommend_button: Button
var recommendation_status: Label
var recommendation_status_key := ""
var _recommendation_error_key := ""
var _recommendation_pool: Array = []
var _recommended_teams: Array = []
var _recommendation_index := 0
var back_button: Button
var _fired := false


func setup(p_progress, p_icons, p_begin: Dictionary) -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()
	begin = p_begin.duplicate(true)


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func difficulty() -> String:
	return str(begin.get("difficulty", ""))


func encounter() -> Dictionary:
	var enc: Variant = begin.get("encounter", {})
	return enc if enc is Dictionary else {}


# Family ids.
func enemy_team() -> Array:
	var solo: Variant = encounter().get("solo", {})
	var team: Variant = (solo as Dictionary).get("team", []) if solo is Dictionary else []
	return (team as Array).duplicate() if team is Array else []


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
		margin.add_theme_constant_override(side, 24)
	add_child(margin)
	UiStyle.center_content(self, margin, 24, 1300.0)
	var col := UiStyle.make_vbox(16)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 40, UiStyle.MUTED)
	col.add_child(title_label)
	npc_label = UiStyle.make_label("", 44, UiStyle.WHITE)
	npc_label.name = "Npc"
	col.add_child(npc_label)
	var d := difficulty()
	difficulty_label = UiStyle.make_label("", 26, DIFFICULTY_COLORS.get(d, UiStyle.GOLD))
	difficulty_label.name = "Difficulty"
	col.add_child(difficulty_label)
	resumed_label = UiStyle.make_label("", 24, UiStyle.GOLD)
	resumed_label.name = "Resumed"
	resumed_label.visible = bool(begin.get("resumed", false))
	col.add_child(resumed_label)
	var team_panel := UiStyle.make_panel()
	team_panel.name = "Team"
	team_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var teams := UiStyle.make_halves(self, 16)
	col.add_child(teams)
	teams.add_child(team_panel)
	var tv := UiStyle.make_vbox(10)
	team_panel.add_child(tv)
	team_title = UiStyle.make_label("", 28, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	tv.add_child(team_title)
	var row := UiStyle.make_hbox(8)
	tv.add_child(row)
	for fam in enemy_team():
		var cell := UiStyle.make_vbox(4)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(cell)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_meta("family", str(fam))
		cell.add_child(icon)
		icons.request(icon, str(progress.content.form(progress.content.stage1_form(str(fam))).get("sprite_dir", "")))
		team_icons.append(icon)
		var name_label := UiStyle.make_label("", 24, UiStyle.WHITE)
		name_label.set_meta("family", str(fam))
		cell.add_child(name_label)
		team_names.append(name_label)
	var own_panel := UiStyle.make_panel()
	own_panel.name = "OwnTeam"
	own_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	teams.add_child(own_panel)
	var own_col := UiStyle.make_vbox(10)
	own_panel.add_child(own_col)
	own_team_title = UiStyle.make_label("", 28, UiStyle.WHITE)
	own_col.add_child(own_team_title)
	var own_row := UiStyle.make_hbox(8)
	own_col.add_child(own_row)
	for fam in progress.get_team():
		var cell := UiStyle.make_vbox(4)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		own_row.add_child(cell)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		cell.add_child(icon)
		icons.request(icon, str(progress.content.form(progress.content.stage1_form(str(fam))).get("sprite_dir", "")))
		own_team_icons.append(icon)
		var label := UiStyle.make_label("", 24, UiStyle.WHITE)
		label.set_meta("family", str(fam))
		cell.add_child(label)
		own_team_names.append(label)
	terrain_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	terrain_label.name = "Terrain"
	col.add_child(terrain_label)
	reward_label = UiStyle.make_label("", 26, UiStyle.GREEN)
	reward_label.name = "Reward"
	col.add_child(reward_label)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)
	fight_button = UiStyle.make_button("", DIFFICULTY_COLORS.get(d, UiStyle.PLAYER_ACCENT), 38, 124)
	fight_button.name = "Fight"
	fight_button.pressed.connect(fight)
	var actions := UiStyle.make_hbox(10)
	col.add_child(actions)
	fight_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(fight_button)
	edit_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 30, 124)
	edit_button.name = "EditTeam"
	edit_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		team_requested.emit())
	var team_actions := UiStyle.make_vbox(6)
	team_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(team_actions)
	edit_button.custom_minimum_size.y = 59
	team_actions.add_child(edit_button)
	recommend_button = UiStyle.make_button("", UiStyle.GREEN, 26, 59)
	recommend_button.name = "RecommendTeam"
	recommend_button.pressed.connect(recommend_team)
	team_actions.add_child(recommend_button)
	recommendation_status = UiStyle.make_label("", 20, UiStyle.GOLD)
	recommendation_status.name = "RecommendationStatus"
	col.add_child(recommendation_status)
	back_note = UiStyle.make_label("", 22, UiStyle.DIM)
	col.add_child(back_note)
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 88)
	back_button.name = "Back"
	back_button.pressed.connect(go_back)
	col.add_child(back_button)
	refresh()


func _process(_delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		go_back()


static var _power_cache: Dictionary = {}


# From data/pve_encounters.json, or 1 / 3 / 5 without that file.
static func difficulty_power(d: String) -> int:
	if _power_cache.is_empty():
		var parsed: Variant = null
		if FileAccess.file_exists(ENCOUNTERS_PATH):
			parsed = JSON.parse_string(FileAccess.get_file_as_string(ENCOUNTERS_PATH))
		var diffs: Variant = (parsed as Dictionary).get("difficulties", {}) if parsed is Dictionary else {}
		for k in FALLBACK_POWER:
			var entry: Variant = (diffs as Dictionary).get(k, {}) if diffs is Dictionary else {}
			_power_cache[k] = int((entry as Dictionary).get("power", FALLBACK_POWER[k])) if entry is Dictionary else int(FALLBACK_POWER[k])
	return int(_power_cache.get(d, 1))


func refresh() -> void:
	if title_label == null:
		return
	var d := difficulty()
	var enc := encounter()
	var npc_key: String = str(enc.get("npc_name_key", ""))
	title_label.text = Loc.t("progress.preview.title")
	npc_label.text = Loc.t(npc_key) if npc_key != "" and Loc.has_key(npc_key) else ""
	npc_label.visible = npc_label.text != ""
	var quality: int = int(enc.get("quality", progress.quality_of(d) if d != "" else 0))
	var dname: String = Loc.t("progress.difficulty." + d) if Loc.has_key("progress.difficulty." + d) else d
	var power: int = int(enc["power"]) if int(enc.get("power", 0)) > 0 else difficulty_power(d)
	difficulty_label.text = Loc.t("progress.preview.difficulty", {"difficulty": dname, "power": power, "quality": quality})
	resumed_label.text = Loc.t("progress.preview.resumed")
	team_title.text = Loc.t("progress.preview.team")
	own_team_title.text = Loc.t("progress.preview.own_team")
	_refresh_own_team()
	# Silhouette and ??? for families never met.
	for l in team_names:
		l.text = progress.family_display_name(str(l.get_meta("family")))
	for ic in team_icons:
		ic.modulate = Color.WHITE if progress.is_family_known(str(ic.get_meta("family"))) else SILHOUETTE
	var terrain: String = str(enc.get("terrain", ""))
	if terrain != "" and terrain != "neutral" and Loc.has_key("terrain." + terrain):
		terrain_label.text = Loc.t("progress.preview.terrain", {"terrain": Loc.terrain_name(terrain)})
	else:
		terrain_label.text = Loc.t("progress.preview.terrain_none")
	reward_label.text = Loc.t("progress.preview.reward", {"marks": int(progress.egg_marks())})
	fight_button.text = Loc.t("progress.preview.start")
	edit_button.text = Loc.t("progress.preview.edit_team")
	recommend_button.text = Loc.t("progress.preview.recommend_team")
	_refresh_recommendation_status()
	back_note.text = Loc.t("progress.preview.back_note")
	back_button.text = Loc.t("progress.back")


func _refresh_own_team() -> void:
	var team: Array = progress.get_team()
	for i in mini(team.size(), own_team_names.size()):
		var family := str(team[i])
		own_team_names[i].set_meta("family", family)
		own_team_names[i].text = progress.content.family_name(family)
		own_team_icons[i].set_meta("family", family)
		icons.request(own_team_icons[i], str(progress.content.form(progress.content.team_form(family)).get("sprite_dir", "")))


func recommend_team() -> void:
	ui_sound.emit("ui_click")
	var eligible: Array = progress.content.adventure_families_from(progress.unlocked_families())
	eligible.sort()
	if eligible != _recommendation_pool:
		_recommendation_pool = eligible
		var bonus: Dictionary = encounter().get("solo", {}).get("seat_bonus", {})
		_recommended_teams = TeamRecommendation.ranked_teams(progress.content, eligible, enemy_team(),
			BattleConfig.load_default(), int(bonus.get("start_stage", 1)))
		_recommendation_index = 0
	_recommendation_error_key = ""
	if _recommended_teams.is_empty():
		recommendation_status_key = "progress.preview.recommend_unavailable"
		_refresh_recommendation_status()
		return
	var slot := _recommendation_index % _recommended_teams.size()
	var team: Array = _recommended_teams[slot]
	var saved: Dictionary = progress.set_team(team)
	if not bool(saved.get("ok", false)):
		var error := str(saved.get("error", "write_failed"))
		if progress.is_team_error(error):
			recommendation_status_key = "progress.team.error." + error
		else:
			recommendation_status_key = "progress.save.failed"
			_recommendation_error_key = "progress.save.error." + error
			if not Loc.has_key(_recommendation_error_key):
				_recommendation_error_key = "progress.save.error.write_failed"
		_refresh_recommendation_status()
		return
	_recommendation_index = (slot + 1) % _recommended_teams.size()
	_refresh_own_team()
	recommendation_status_key = "progress.preview.recommend_applied"
	_refresh_recommendation_status()


func _refresh_recommendation_status() -> void:
	if recommendation_status_key == "":
		return
	recommendation_status.text = Loc.t(recommendation_status_key)
	if _recommendation_error_key != "":
		recommendation_status.text += " " + Loc.t(_recommendation_error_key)


# Emits only once, however often the button is pressed.
func fight() -> void:
	if _fired:
		return
	_fired = true
	ui_sound.emit("ui_click")
	var result := begin.duplicate(true)
	result["player_team"] = progress.get_team()
	fight_requested.emit(result)


func go_back() -> void:
	ui_sound.emit("ui_click")
	back_requested.emit()


func _on_locale_changed(_locale: String) -> void:
	refresh()
