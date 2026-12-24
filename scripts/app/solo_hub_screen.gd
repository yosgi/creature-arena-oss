extends Control

# Solo hub: difficulty choice, egg progress, team and Pokédex. Sub-pages open inside this screen.
#
# When battle_ready(begin_result) is connected, the hub calls begin_pve and shows the preview itself. Otherwise it only emits
# start_pve(difficulty) and leaves both to the caller.
# On entry it shows stored rewards that were not displayed yet, notices about the save and one-time tips.
# Rewards only ever come from the progress service.
# Usage: hub = SoloHubScreen.new(); hub.setup(progress_service, bridge); add_child(hub)

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")
const EggScreens := preload("res://scripts/app/egg_screens.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")
const PvePreviewScreen := preload("res://scripts/app/pve_preview_screen.gd")

signal start_pve(difficulty: String)
signal battle_ready(begin_result: Dictionary)
signal start_practice(team: Array)
signal back_requested()
signal ui_sound(ui_id: String)
signal settings_imported(settings: Dictionary)

const NEWLINE := "\n"
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const DIFFICULTY_COLORS := PvePreviewScreen.DIFFICULTY_COLORS
const ODDS_TIERS: Array[String] = ["common", "uncommon", "rare"]

var progress = null
var bridge = null
var icons = null
var home: Control
var page: Control = null           # null = home page
var dialog: Control = null
var title_label: Label
var summary_label: Label
var notice_panel: PanelContainer
var notice_label: Label
var retry_button: Button
var dismiss_button: Button
# Egg progress.
var egg_progress_label: Label
var slot_chips: Array[Label] = []
var quality_label: Label
var odds_button: Button
var odds_panel: VBoxContainer
var odds_title: Label
var odds_rows: Dictionary = {}     # difficulty -> Label
var odds_note: Label
var odds_open := false
# Difficulty.
var diff_selector: OptionButton
var challenge_button: Button
var diff_hint: Label
var selected_difficulty := "normal"
var _difficulty_initialized := false
var preferences = null
var abandon_button: Button
# Scroll area.
var scroll: ScrollContainer
var touch = null
var entries: Dictionary = {}       # name -> {button, title, hint}
var back_button: Button
var eggs_from_menu := false


func setup(p_progress, p_bridge = null, p_icons = null) -> void:
	progress = p_progress
	bridge = p_bridge
	icons = p_icons if p_icons != null else FormIcons.new()


func set_preferences(p_preferences) -> void:
	preferences = p_preferences
	if preferences != null and str(preferences.preferred_difficulty) in DIFFICULTIES:
		selected_difficulty = str(preferences.preferred_difficulty)
		_difficulty_initialized = true


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	home = Control.new()
	home.name = "Home"
	home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(home)
	var bg := ColorRect.new()
	bg.color = UiStyle.BASE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	home.add_child(margin)
	UiStyle.center_content(self, margin)
	var fit := func() -> void: margin.add_theme_constant_override("margin_top", 160 if UiStyle.is_wide(size) else 18)
	resized.connect(fit)
	fit.call()
	var col := UiStyle.make_vbox(10)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44, UiStyle.WHITE)
	col.add_child(title_label)
	summary_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(summary_label)
	_build_notice(col)
	var halves := UiStyle.make_halves(self, 10)
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(halves)
	var challenge := UiStyle.make_vbox(10)
	challenge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	halves.add_child(challenge)
	_build_egg_progress(challenge)
	_build_difficulties(challenge)
	abandon_button = UiStyle.make_button("", UiStyle.RED, 24, 68)
	abandon_button.name = "Abandon"
	abandon_button.pressed.connect(confirm_abandon)
	challenge.add_child(abandon_button)
	_build_scroll(halves)
	back_button = UiStyle.make_button("", UiStyle.DIM, 28, 80)
	back_button.name = "Back"
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	if progress.has_signal("changed"):
		progress.changed.connect(refresh)
	refresh()
	_show_pending_rewards()
	if progress.unlocked_families().is_empty():
		_show_starter_choice.call_deferred()


func _show_starter_choice() -> void:
	if not is_inside_tree() or not progress.unlocked_families().is_empty():
		return
	var choices: Array = []
	for fam in progress.content.starter_families:
		if progress.content.automatic_unlocks.has(fam):
			continue
		choices.append({"name": str(fam), "text": progress.content.family_name(str(fam)),
			"accent": UiStyle.GREEN, "action": _choose_starter.bind(str(fam))})
	_open_dialog().show_message(Loc.t("progress.starter.title"), Loc.t("progress.starter.body"), choices)


func _choose_starter(fam: String) -> void:
	var result: Dictionary = progress.choose_starter(fam)
	if bool(result.get("ok", false)):
		show_eggs.call_deferred()
	else:
		_open_dialog().show_message(Loc.t("progress.save.failed"), error_text(str(result.get("error", "write_failed"))))


func _build_notice(col: VBoxContainer) -> void:
	notice_panel = UiStyle.make_panel()
	notice_panel.name = "Notice"
	col.add_child(notice_panel)
	var nv := UiStyle.make_vbox(8)
	notice_panel.add_child(nv)
	notice_label = UiStyle.make_label("", 22, UiStyle.GOLD)
	notice_label.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 40.0, 0)
	nv.add_child(notice_label)
	var nrow := UiStyle.make_hbox(10)
	nv.add_child(nrow)
	retry_button = UiStyle.make_button("", UiStyle.GOLD, 24, 68)
	retry_button.name = "Retry"
	retry_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	retry_button.pressed.connect(retry_save)
	nrow.add_child(retry_button)
	dismiss_button = UiStyle.make_button("", UiStyle.DIM, 24, 68)
	dismiss_button.name = "Dismiss"
	dismiss_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dismiss_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		progress.clear_notices()
		refresh())
	nrow.add_child(dismiss_button)


# Three boxes with the difficulty of each counted win, a short explanation and a switch for the odds.
func _build_egg_progress(col: VBoxContainer) -> void:
	var panel := UiStyle.make_panel()
	panel.name = "EggProgress"
	col.add_child(panel)
	var v := UiStyle.make_vbox(8)
	panel.add_child(v)
	var row := UiStyle.make_hbox(10)
	v.add_child(row)
	egg_progress_label = UiStyle.make_label("", 30, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	egg_progress_label.name = "EggProgressLabel"
	egg_progress_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	egg_progress_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(egg_progress_label)
	var chips := UiStyle.make_hbox(6)
	chips.name = "Slots"
	row.add_child(chips)
	for i in 3:
		var chip := UiStyle.make_label("", 22, UiStyle.BASE)
		chip.name = "Slot%d" % i
		chip.autowrap_mode = TextServer.AUTOWRAP_OFF
		chip.custom_minimum_size = Vector2(88, 40)
		chips.add_child(chip)
		slot_chips.append(chip)
	var row2 := UiStyle.make_hbox(10)
	v.add_child(row2)
	quality_label = UiStyle.make_label("", 22, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	quality_label.name = "QualityLine"
	quality_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(quality_label)
	odds_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 22, 56)
	odds_button.name = "OddsToggle"
	odds_button.custom_minimum_size.x = 150
	odds_button.pressed.connect(toggle_odds)
	row2.add_child(odds_button)
	odds_panel = UiStyle.make_vbox(4)
	odds_panel.name = "Odds"
	odds_panel.visible = false
	v.add_child(odds_panel)
	odds_title = UiStyle.make_label("", 20, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	odds_title.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 40.0, 0)
	odds_panel.add_child(odds_title)
	for d in DIFFICULTIES:
		var l := UiStyle.make_label("", 22, DIFFICULTY_COLORS[d], HORIZONTAL_ALIGNMENT_LEFT)
		l.name = "Odds_" + d
		l.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 40.0, 0)
		odds_panel.add_child(l)
		odds_rows[d] = l
	odds_note = UiStyle.make_label("", 20, UiStyle.DIM, HORIZONTAL_ALIGNMENT_LEFT)
	odds_note.custom_minimum_size = Vector2(UiStyle.CONTENT_WIDTH - 40.0, 0)
	odds_panel.add_child(odds_note)


func _build_difficulties(col: VBoxContainer) -> void:
	var row := UiStyle.make_hbox(12)
	row.name = "DifficultyAndChallenge"
	col.add_child(row)
	diff_selector = OptionButton.new()
	diff_selector.name = "Difficulty"
	diff_selector.custom_minimum_size = Vector2(236, 92)
	diff_selector.add_theme_font_override("font", Loc.font())
	diff_selector.add_theme_font_size_override("font_size", 30)
	diff_selector.add_theme_color_override("font_color", UiStyle.WHITE)
	diff_selector.add_theme_stylebox_override("normal", UiStyle._box(UiStyle.BUTTON_BG, UiStyle.PANEL_EDGE, UiStyle.LINK_ACCENT, 3))
	diff_selector.add_theme_stylebox_override("hover", UiStyle._box(UiStyle.BUTTON_BG.lightened(0.06), UiStyle.PANEL_EDGE, UiStyle.LINK_ACCENT, 3))
	diff_selector.add_theme_stylebox_override("pressed", UiStyle._box(UiStyle.BUTTON_PRESSED, UiStyle.PANEL_EDGE, UiStyle.LINK_ACCENT, 3))
	diff_selector.get_popup().add_theme_font_override("font", Loc.font())
	diff_selector.get_popup().add_theme_font_size_override("font_size", 30)
	diff_selector.get_popup().add_theme_constant_override("v_separation", 44)
	for d in DIFFICULTIES:
		diff_selector.add_item(difficulty_name(d))
	diff_selector.item_selected.connect(func(index: int) -> void:
		selected_difficulty = DIFFICULTIES[index]
		if preferences != null:
			preferences.set_preferred_difficulty(selected_difficulty)
		_refresh_difficulties())
	row.add_child(diff_selector)
	challenge_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 32, 92)
	challenge_button.name = "StartChallenge"
	challenge_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	challenge_button.pressed.connect(func() -> void: choose_difficulty(selected_difficulty))
	row.add_child(challenge_button)
	diff_hint = UiStyle.make_label("", 22, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(diff_hint)


# Dragging over a button scrolls instead of pressing it.
func _build_scroll(col: BoxContainer) -> void:
	scroll = ScrollContainer.new()
	scroll.name = "HubScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	touch = TouchList.attach(scroll)
	touch.item_rejected.connect(func(_item: Control) -> void: ui_sound.emit("card_reject"))
	var list := UiStyle.make_vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_entry(list, "Team", UiStyle.GREEN, show_team, 112.0)
	_entry(list, "Eggs", UiStyle.GOLD, show_eggs, 112.0)
	_entry(list, "Pokedex", UiStyle.LINK_ACCENT, show_pokedex, 112.0)


func _process(delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()
	# Takes over the save soon after another tab closes; the service then reloads it and emits changed.
	if progress != null and progress.has_method("poll"):
		progress.poll(delta)


func _entry(parent: BoxContainer, id: String, accent: Color, action: Callable, height: float, half: bool = false) -> void:
	var b := UiStyle.make_button("", accent, 32, height)
	b.name = id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(4)
	center.add_child(v)
	var t := UiStyle.make_label("", 30 if half else 32, UiStyle.WHITE)
	t.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(t)
	var h := UiStyle.make_label("", 22, accent)
	h.custom_minimum_size = Vector2((UiStyle.CONTENT_WIDTH - 12.0) * 0.5 - 30.0 if half else UiStyle.CONTENT_WIDTH - 60.0, 0)
	v.add_child(h)
	b.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		action.call())
	parent.add_child(b)
	touch.add_item(b)
	TouchList.enable_keyboard_focus(b)
	entries[id] = {"button": b, "title": t, "hint": h}


# --- Texts and state ---

static func difficulty_name(d: String) -> String:
	return Loc.t("progress.difficulty." + d) if Loc.has_key("progress.difficulty." + d) else d


static func difficulty_power(d: String) -> int:
	return PvePreviewScreen.difficulty_power(d)


func _quality(d: String) -> int:
	return int(progress.quality_of(d))


func _difficulty_of_quality(q: int) -> String:
	for d in DIFFICULTIES:
		if _quality(d) == q:
			return d
	return ""


func _active_run() -> Dictionary:
	var run: Variant = progress.active_run()
	return run if run is Dictionary else {}


static func encounter_npc(enc: Variant) -> String:
	if not enc is Dictionary:
		return ""
	var key: String = str((enc as Dictionary).get("npc_name_key", ""))
	return Loc.t(key) if key != "" and Loc.has_key(key) else ""


static func percent(v: float) -> int:
	return int(round(v * 100.0))


static func odds_text(odds: Dictionary) -> String:
	var parts: Array[String] = []
	for tier in ODDS_TIERS:
		parts.append(Loc.t("progress.hub.odds_item", {"tier": EggUi.tier_name(tier), "percent": percent(float(odds.get(tier, 0.0)))}))
	return Loc.t("progress.hub.sep").join(parts)


func refresh() -> void:
	if title_label == null:
		return
	var content = progress.content
	var unlocked: int = content.adventure_families_from(progress.unlocked_families()).size()
	var counts: Dictionary = progress.dex_counts()
	title_label.text = Loc.t("progress.hub.title")
	summary_label.text = Loc.t("progress.hub.summary", {"unlocked": unlocked, "families": content.adventure_families_from(content.families).size(), "wins": _total_wins()})
	_refresh_egg_progress()
	_refresh_difficulties()
	_set_entry("Pokedex", Loc.t("progress.hub.dex"), Loc.t("progress.hub.dex_hint", {"unlocked": int(counts["unlocked"]), "seen": int(counts["seen"]), "total": content.forms.size()}))
	_set_entry("Team", Loc.t("progress.hub.team"), Loc.t("progress.hub.team_hint", {"names": content.family_list_text(progress.get_team())}))
	_set_entry("Eggs", Loc.t("progress.hub.eggs"), Loc.t("progress.hub.eggs_bag", {"count": int(progress.egg_summary().get("queued", 0))}))
	back_button.text = Loc.t("progress.hub.back")
	retry_button.text = Loc.t("progress.save.retry")
	dismiss_button.text = Loc.t("progress.dialog.dismiss")
	_refresh_notice()
	if page != null and is_instance_valid(page):
		if page.has_method("refresh"):
			page.call("refresh")
		elif page.has_method("refresh_texts"):
			page.call("refresh_texts")


func _total_wins() -> int:
	if not progress.has_method("pve_stats"):
		return 0
	var wins := 0
	var stats: Variant = progress.pve_stats()
	if stats is Dictionary:
		for k in stats:
			var s: Variant = (stats as Dictionary)[k]
			if s is Dictionary:
				wins += int((s as Dictionary).get("wins", 0))
	return wins


func _refresh_egg_progress() -> void:
	var pending: Array = progress.pending_win_quality()
	var marks: int = mini(3, maxi(int(progress.egg_marks()), pending.size()))
	egg_progress_label.text = Loc.t("progress.hub.egg_progress", {"marks": marks})
	for i in 3:
		var chip: Label = slot_chips[i]
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		if i < pending.size():
			var diff := _difficulty_of_quality(int(pending[i]))
			chip.text = difficulty_name(diff) if diff != "" else "+%d" % int(pending[i])
			sb.bg_color = DIFFICULTY_COLORS.get(diff, UiStyle.GOLD)
			chip.add_theme_color_override("font_color", UiStyle.BASE)
		elif i < marks:
			# Migrated saves do not know the difficulty of older marks; they count as easy.
			chip.text = difficulty_name("easy")
			sb.bg_color = DIFFICULTY_COLORS["easy"]
			chip.add_theme_color_override("font_color", UiStyle.BASE)
		else:
			chip.text = "○"
			sb.bg_color = UiStyle.BUTTON_BG
			sb.border_color = UiStyle.PANEL_EDGE
			sb.set_border_width_all(2)
			chip.add_theme_color_override("font_color", UiStyle.DIM)
		chip.add_theme_stylebox_override("normal", sb)
	quality_label.text = Loc.t("progress.hub.quality_line")
	odds_button.text = Loc.t("progress.hub.odds_hide" if odds_open else "progress.hub.odds_show")
	odds_panel.visible = odds_open
	if odds_open:
		odds_title.text = Loc.t("progress.hub.odds_title")
		for d in DIFFICULTIES:
			(odds_rows[d] as Label).text = Loc.t("progress.hub.odds_row", {"difficulty": difficulty_name(d), "odds": odds_text(progress.next_egg_odds(d))})
		odds_note.text = Loc.t("progress.hub.odds_note")


func toggle_odds() -> void:
	ui_sound.emit("ui_click")
	odds_open = not odds_open
	_refresh_egg_progress()


func _refresh_difficulties() -> void:
	var can_play: bool = progress.can_play_pve()
	var run := _active_run()
	var run_diff: String = str(run.get("difficulty", ""))
	if not _difficulty_initialized:
		selected_difficulty = run_diff if DIFFICULTIES.has(run_diff) else "normal"
		_difficulty_initialized = true
	for i in DIFFICULTIES.size():
		diff_selector.set_item_text(i, difficulty_name(DIFFICULTIES[i]))
	diff_selector.select(DIFFICULTIES.find(selected_difficulty))
	diff_selector.disabled = not can_play
	challenge_button.disabled = not can_play
	challenge_button.text = Loc.t("progress.hub.challenge_resume" if selected_difficulty == run_diff else "progress.hub.challenge_start")
	if not can_play:
		diff_hint.text = Loc.t("progress.starter.hatch_hint") if progress.get_team().size() < 3 else Loc.t("progress.hub.pve_readonly")
	elif selected_difficulty == run_diff:
		diff_hint.text = Loc.t("progress.hub.diff_resume", {"npc": encounter_npc(run.get("encounter", {}))})
	else:
		diff_hint.text = Loc.t("progress.hub.diff_hint", {"power": difficulty_power(selected_difficulty), "quality": _quality(selected_difficulty)})
	abandon_button.visible = can_play and run_diff != ""
	abandon_button.text = Loc.t("progress.hub.abandon", {"difficulty": difficulty_name(run_diff)}) if run_diff != "" else ""


func _set_entry(id: String, title: String, hint: String) -> void:
	var e: Dictionary = entries[id]
	(e["title"] as Label).text = title
	(e["hint"] as Label).text = hint


# A failed write comes first, because it can be retried. Then recovery, merge and storage notices.
func _refresh_notice() -> void:
	var kinds: Array = progress.notices.duplicate()
	var failed: bool = not progress.save_ok() or progress.has_unsettled()
	if failed and not kinds.has("save_failed"):
		kinds.push_front("save_failed")
	notice_panel.visible = not kinds.is_empty()
	var lines: Array[String] = []
	for k in kinds:
		var kind: String = str(k)
		if kind == "save_failed":
			lines.append(Loc.t("progress.save.failed"))
			var err: String = progress.last_error()
			if err != "":
				lines.append(error_text(err))
		else:
			lines.append(Loc.t("progress.notice." + kind))
	notice_label.text = NEWLINE.join(lines)
	notice_label.add_theme_color_override("font_color", UiStyle.RED if failed else UiStyle.GOLD)
	retry_button.visible = failed and progress.can_save() and (progress.has_unsettled() or progress.is_retryable(progress.last_error()))
	dismiss_button.visible = not failed


static func error_text(code: String) -> String:
	if Loc.has_key("progress.save.error." + code):
		return Loc.t("progress.save.error." + code)
	return Loc.t("progress.save.error.write_failed")


func retry_save() -> void:
	ui_sound.emit("ui_click")
	progress.retry_save()
	refresh()
	_show_pending_rewards()


func _show_pending_rewards() -> void:
	var rewards: Array = progress.take_unshown_rewards()
	if rewards.is_empty():
		_show_pending_tip()
		return
	var dlg := _open_dialog()
	var reward: Dictionary = rewards[0]
	if rewards.size() == 1 and (not str(reward.get("dex_form", "")).is_empty() or reward.get("dex_complete", false)):
		dlg.show_adventure_reward(progress, icons, reward)
	else:
		dlg.show_rewards(progress, icons, rewards)
	dlg.eggs_requested.connect(show_eggs)
	dlg.closed.connect(_show_pending_tip.call_deferred)


# One at a time, and never again once acknowledged.
func _show_pending_tip() -> void:
	if not is_inside_tree() or (dialog != null and is_instance_valid(dialog) and not dialog.is_queued_for_deletion()):
		return
	var tips: Array = progress.pending_tips()
	if tips.is_empty():
		return
	var dlg := _open_dialog()
	dlg.show_tip(str(tips[0]))
	dlg.tip_acknowledged.connect(func(tip_id: String) -> void:
		progress.ack_tip(tip_id)
		_show_pending_tip.call_deferred())


# --- Solo challenge ---

# Asks before giving up an unfinished run of another difficulty. The same difficulty continues it.
func choose_difficulty(d: String) -> void:
	if not progress.can_play_pve() or not DIFFICULTIES.has(d):
		return
	ui_sound.emit("ui_click")
	# Nobody handles battle_ready, so the caller does begin_pve and the preview.
	if get_signal_connection_list("battle_ready").is_empty():
		start_pve.emit(d)
		return
	var run_diff: String = str(_active_run().get("difficulty", ""))
	if run_diff != "" and run_diff != d:
		_open_dialog().show_message(Loc.t("progress.hub.switch_title"),
			Loc.t("progress.hub.switch_body", {"old": difficulty_name(run_diff), "new": difficulty_name(d)}), [
				{"name": "Confirm", "text": Loc.t("progress.hub.switch_yes", {"new": difficulty_name(d)}), "accent": DIFFICULTY_COLORS[d], "action": open_pve.bind(d)},
				{"name": "Close", "text": Loc.t("progress.dialog.cancel"), "accent": UiStyle.DIM},
			])
		return
	open_pve(d)


# begin_pve writes the run before it returns.
func open_pve(d: String) -> void:
	var res: Dictionary = progress.begin_pve(d)
	if not bool(res.get("ok", false)):
		refresh()
		_open_dialog().show_message(Loc.t("progress.pve.start_failed"), error_text(str(res.get("error", "write_failed"))))
		return
	show_preview(res)


func show_preview(begin_result: Dictionary) -> void:
	var s: Control = PvePreviewScreen.new()
	s.name = "PvePreview"
	s.setup(progress, icons, begin_result)
	s.fight_requested.connect(_on_fight_requested)
	s.team_requested.connect(func() -> void: show_team(begin_result))
	# Going back keeps the run; the home page then offers to continue it.
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func _on_fight_requested(begin_result: Dictionary) -> void:
	battle_ready.emit(begin_result)


func confirm_abandon() -> void:
	if _active_run().is_empty():
		return
	ui_sound.emit("ui_click")
	_open_dialog().show_message(Loc.t("progress.hub.abandon_title"), Loc.t("progress.hub.abandon_body"), [
		{"name": "Confirm", "text": Loc.t("progress.hub.abandon_yes"), "accent": UiStyle.RED, "action": abandon_run},
		{"name": "Close", "text": Loc.t("progress.dialog.cancel"), "accent": UiStyle.DIM},
	])


func abandon_run() -> void:
	var res: Dictionary = progress.abandon_pve()
	refresh()
	if not bool(res.get("ok", false)):
		_open_dialog().show_message(Loc.t("progress.save.failed"), error_text(str(res.get("error", "write_failed"))))


# --- Sub-pages ---

func _open_page(next: Control) -> void:
	_close_page()
	page = next
	home.visible = false
	add_child(next)
	if dialog != null and is_instance_valid(dialog):
		move_child(dialog, get_child_count() - 1)


func _close_page() -> void:
	if page != null and is_instance_valid(page):
		page.queue_free()
		remove_child(page)
	page = null
	icons.clear_queue()
	home.visible = true
	refresh()


func show_eggs() -> void:
	var s: Control = EggScreens.new()
	s.setup(progress, icons)
	s.back_requested.connect(func() -> void:
		if eggs_from_menu:
			back_requested.emit()
		else:
			_close_page())
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	s.team_requested.connect(show_team)
	s.dex_requested.connect(func(form_id: String) -> void:
		show_pokedex()
		if page != null and page.has_method("open_detail"):
			page.call("open_detail", form_id, false))
	# Without eggs, "go to a challenge" returns to the difficulty choice.
	s.challenge_requested.connect(_close_page)
	_open_page(s)


func show_pokedex() -> void:
	var s: Control = PokedexScreen.new()
	s.name = "Pokedex"
	s.setup(progress, icons)
	s.back_requested.connect(_close_page)
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func show_team(return_to_preview: Dictionary = {}) -> void:
	var s: Control = TeamPickerScreen.new()
	s.name = "TeamPicker"
	s.setup(icons, progress.get_team(), progress, true)
	s.team_confirmed.connect(_on_team_confirmed.bind(s, return_to_preview))
	s.back_requested.connect(func() -> void:
		if return_to_preview.is_empty():
			_close_page()
		else:
			show_preview(return_to_preview))
	s.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	_open_page(s)


func _on_team_confirmed(team: Array, picker: Control, return_to_preview: Dictionary = {}) -> void:
	var res: Dictionary = progress.set_team(team)
	if bool(res.get("ok", false)):
		if return_to_preview.is_empty():
			_close_page()
		else:
			show_preview(return_to_preview)
		return
	var code: String = str(res.get("error", "write_failed"))
	if progress.is_team_error(code):
		# The team itself is not legal, so do not blame the save.
		picker.call("set_status", Loc.t("progress.team.error." + code))
		return
	# The write failed: stay on the page and say so. The team in memory is unchanged.
	picker.call("set_status", Loc.t("progress.save.failed") + NEWLINE + error_text(code))


# --- Export and import ---

func _open_dialog() -> Control:
	if dialog != null and is_instance_valid(dialog):
		dialog.queue_free()
		remove_child(dialog)
	var dlg: Control = SaveDialogs.new()
	dlg.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	dlg.closed.connect(func() -> void:
		if dialog == dlg:
			dialog = null
		refresh())
	add_child(dlg)
	dialog = dlg
	return dlg


func open_export() -> void:
	if not progress.can_export():
		return
	ui_sound.emit("ui_click")
	_open_dialog().show_export(progress, bridge)


func open_import() -> void:
	if not progress.can_import():
		return
	ui_sound.emit("ui_click")
	var dlg := _open_dialog()
	dlg.show_import(progress, bridge)
	dlg.imported.connect(func() -> void:
		refresh()
		settings_imported.emit(progress.get_settings()))


func _on_locale_changed(_locale: String) -> void:
	refresh()
