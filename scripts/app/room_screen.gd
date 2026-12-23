extends Control

# Everything about online rooms outside the battle: choosing a mode, choosing the co-op difficulty, connecting, the lobby and
# the error page. Call setup(session, bridge) before adding it to the tree; without a session it shows the mode choice.
#
# In the co-op lobby the AI teams become public once both players are in. The host may change the difficulty, which clears both
# ready flags. Errors that mean the room has ended also offer a new room.
# refresh() rebuilds all texts from the session, so a language change never touches the room.
# Sizes are for 720x1280 and shrink to half on 360x640: body text at least 26, buttons at least 100 high.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
# Tells taps from scrolling; every lobby button is registered with it.
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")

signal menu_requested()
signal mode_chosen(mode: String)
signal recreate_requested(mode: String)
signal coop_difficulty_chosen(difficulty: String)
signal mode_select_requested()
signal team_requested()
signal ui_sound(ui_id: String)

const COPY_RESULT_SECONDS := 4.0
const NL := "\n"   # line break; the texts themselves come from Loc
const DOT := " · "  # separator within a line
# Portrait height in logical pixels. A longer lobby scrolls while its title stays visible.
const LOGICAL_HEIGHT := 1280.0
const SCREEN_MARGIN := 64.0 # make_screen_column: 28 top + 36 bottom

var session = null
var bridge = null

var title_label: Label
var status_label: Label
var sub_label: Label
var mode_box: VBoxContainer
var mode_buttons: Dictionary = {}    # mode -> Button
var mode_back_button: Button
var busy_box: VBoxContainer
var lobby_box: VBoxContainer
var lobby_scroll: ScrollContainer
var lobby_touch = null                  # touch_list of the lobby's scroll area
var error_box: VBoxContainer
var seats_col: VBoxContainer
var seats_panel: PanelContainer
var seat_rows: Dictionary = {}      # seat -> {row: HBoxContainer, name: Label, detail: Label, status: Label}
var draining_label: Label
var invite_panel: PanelContainer
var link_label: Label
var copy_button: Button
var share_button: Button
var copy_result_label: Label
var countdown_label: Label
var ready_button: Button
var team_button: Button
var quick_team_button: Button
var rematch_button: Button
var next_opponents_box: VBoxContainer
var next_opponents_title: Label
var continue_button: Button # co-op, after a battle: host continues with the next opponent, who is revealed during planning
var _continue_failed := "" # why "continue" was refused; cleared when leaving the finished state
var leave_button: Button
var cancel_button: Button
var error_title_label: Label
var error_message_label: Label
var recreate_button: Button
var menu_button: Button

var invite_title_label: Label
# Co-op.
var coop_supported := true
var coop_progress = null        # progress service of the difficulty page
var coop_select_mode := false
var coop_notice_key := ""
var coop_box: VBoxContainer
var coop_note_label: Label
var coop_team_label: Label
var coop_notice_label: Label
var coop_difficulty_selector: OptionButton
var coop_create_button: Button
var coop_selected_difficulty := "normal"
var coop_back_button: Button
var coop_panel: PanelContainer
var coop_diff_label: Label
var coop_enc_label: Label
var coop_rule_label: Label
var coop_change_label: Label
var lobby_diff_row: HBoxContainer
var lobby_diff_buttons: Dictionary = {}   # difficulty -> Button for the host in the lobby
var options_button: Button
var options_overlay: ColorRect
var options_panel: PanelContainer
var options_close_button: Button
var options_title_label: Label
var _diff_failed := ""          # why the last difficulty change was refused, "" for none
var _team_failed := false
var _last_difficulty := ""
var _seat_order: Array[String] = []
var _mode_labels: Dictionary = {}   # mode -> [title Label, hint Label]
var _copy_result_left := 0.0
var _copy_result_key := ""     # text key of the last copy or share result


func setup(p_session, p_bridge) -> void:
	session = p_session
	bridge = p_bridge


# For servers without co-op support. Works before and after entering the tree.
func set_coop_supported(on: bool) -> void:
	coop_supported = on
	refresh()


# p_progress may be null (progress unavailable). notice_key is an optional message at the top.
func setup_coop_select(p_progress, notice_key: String = "", preferred_difficulty: String = "normal") -> void:
	coop_select_mode = true
	coop_progress = p_progress
	coop_notice_key = notice_key
	coop_selected_difficulty = preferred_difficulty if preferred_difficulty in ["easy", "normal", "hard"] else "normal"
	refresh()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if session != null:
		session.phase_changed.connect(_on_session_changed)
		session.room_changed.connect(_on_session_changed)
		if session.has_signal("difficulty_change_rejected"):
			session.difficulty_change_rejected.connect(_on_difficulty_change_rejected)
		# "Continue" was refused: enable the button and say why.
		if session.has_signal("opponent_select_rejected"):
			session.opponent_select_rejected.connect(_on_continue_rejected)
		if session.has_signal("rematch_rejected"):
			session.rematch_rejected.connect(_on_continue_rejected)
		if session.has_signal("team_change_rejected"):
			session.team_change_rejected.connect(func(_reason: String) -> void:
				_team_failed = true
				refresh())
	if bridge != null:
		bridge.copy_finished.connect(_on_copy_finished)
		bridge.share_finished.connect(_on_share_finished)
	refresh()


func _process(delta: float) -> void:
	if _copy_result_left > 0.0:
		_copy_result_left -= delta
		if _copy_result_left <= 0.0:
			_copy_result_key = ""
			copy_result_label.text = ""
	if session != null and session.get_room_state() in ["countdown", "planning"]:
		_update_countdown()


# --- Building ---

func _build() -> void:
	var col := UiStyle.make_screen_column(self, 22)
	title_label = UiStyle.make_label("", 36, UiStyle.MUTED)
	col.add_child(title_label)
	status_label = UiStyle.make_label("", 46, UiStyle.WHITE)
	col.add_child(status_label)
	sub_label = UiStyle.make_label("", 28, UiStyle.MUTED)
	col.add_child(sub_label)

	mode_box = UiStyle.make_vbox(28)
	col.add_child(mode_box)
	for pair in [[AppSettings.MODE_1V1, UiStyle.PLAYER_ACCENT], [AppSettings.MODE_COOP, UiStyle.GREEN]]:
		var m: String = pair[0]
		var b := _mode_entry(m, pair[1])
		b.pressed.connect(_on_mode_pressed.bind(m))
		mode_box.add_child(b)
		mode_buttons[m] = b
	mode_back_button = UiStyle.make_button("", UiStyle.DIM, 34, 100.0)
	mode_back_button.pressed.connect(_on_menu_pressed)
	mode_box.add_child(mode_back_button)

	# Creating a room needs only a difficulty and one button; everything else is in the room settings.
	coop_box = UiStyle.make_vbox(16)
	col.add_child(coop_box)
	coop_notice_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	coop_box.add_child(coop_notice_label)
	coop_note_label = UiStyle.make_label("", 26, UiStyle.MUTED)
	coop_box.add_child(coop_note_label)
	coop_team_label = UiStyle.make_label("", 26, UiStyle.PLAYER_ACCENT)
	coop_box.add_child(coop_team_label)
	coop_difficulty_selector = OptionButton.new()
	coop_difficulty_selector.name = "CoopDifficulty"
	coop_difficulty_selector.custom_minimum_size = Vector2(0, 100)
	coop_difficulty_selector.add_theme_font_override("font", Loc.font())
	coop_difficulty_selector.add_theme_font_size_override("font_size", 32)
	coop_difficulty_selector.add_theme_stylebox_override("normal", UiStyle._box(UiStyle.BUTTON_BG, UiStyle.PANEL_EDGE, UiStyle.GOLD, 3))
	coop_difficulty_selector.get_popup().add_theme_font_override("font", Loc.font())
	coop_difficulty_selector.get_popup().add_theme_font_size_override("font_size", 30)
	coop_difficulty_selector.item_selected.connect(func(index: int) -> void:
		coop_selected_difficulty = ["easy", "normal", "hard"][index]
		ui_sound.emit("ui_click"))
	coop_box.add_child(coop_difficulty_selector)
	coop_create_button = UiStyle.make_button("", UiStyle.GREEN, 38, 116.0)
	coop_create_button.name = "CreateCoopRoom"
	coop_create_button.pressed.connect(func() -> void: _on_coop_difficulty_pressed(coop_selected_difficulty))
	coop_box.add_child(coop_create_button)
	coop_back_button = UiStyle.make_button("", UiStyle.DIM, 34, 100.0)
	coop_back_button.pressed.connect(_on_coop_back_pressed)
	coop_box.add_child(coop_back_button)

	busy_box = UiStyle.make_vbox(22)
	col.add_child(busy_box)
	cancel_button = UiStyle.make_button("", UiStyle.DIM)
	cancel_button.pressed.connect(_on_leave_pressed)
	busy_box.add_child(cancel_button)

	lobby_scroll = ScrollContainer.new()
	lobby_scroll.name = "LobbyScroll"
	lobby_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(lobby_scroll)
	lobby_box = UiStyle.make_vbox(14)
	lobby_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_scroll.add_child(lobby_box)
	# Rows that appear or disappear change the height. Fit the scroll area again, or it stays short and clips its content.
	lobby_box.minimum_size_changed.connect(func() -> void: _fit_lobby_scroll.call_deferred())
	# Dragging over a button scrolls instead of pressing it.
	lobby_touch = TouchList.attach(lobby_scroll)
	# Co-op lobby: difficulty, the trainers' teams and rules.
	coop_panel = UiStyle.make_panel()
	lobby_box.add_child(coop_panel)
	var coop_col := UiStyle.make_vbox(8)
	coop_panel.add_child(coop_col)
	coop_diff_label = UiStyle.make_label("", 28, UiStyle.WHITE)
	coop_col.add_child(coop_diff_label)
	coop_enc_label = UiStyle.make_label("", 26, UiStyle.RIVAL_ACCENT)
	coop_col.add_child(coop_enc_label)
	coop_rule_label = UiStyle.make_label("", 24, UiStyle.DIM)
	coop_rule_label.visible = false
	lobby_diff_row = UiStyle.make_hbox(10)
	lobby_diff_row.visible = false
	for pair in [["easy", UiStyle.GREEN], ["normal", UiStyle.GOLD], ["hard", UiStyle.RED]]:
		var d: String = pair[0]
		var b := UiStyle.make_button("", pair[1], 28, 84.0)
		b.name = "LobbyDifficulty_" + d
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_lobby_difficulty_pressed.bind(d))
		lobby_diff_row.add_child(b)
		lobby_diff_buttons[d] = b
	coop_change_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	coop_col.add_child(coop_change_label)
	seats_panel = UiStyle.make_panel()
	lobby_box.add_child(seats_panel)
	seats_col = UiStyle.make_vbox(12)
	seats_panel.add_child(seats_col)
	draining_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	lobby_box.add_child(draining_label)

	invite_panel = UiStyle.make_panel()
	lobby_box.add_child(invite_panel)
	var invite_col := UiStyle.make_vbox(14)
	invite_panel.add_child(invite_col)
	invite_title_label = UiStyle.make_label("", 26, UiStyle.DIM)
	invite_col.add_child(invite_title_label)
	link_label = UiStyle.make_label("", 24, UiStyle.LINK_ACCENT)
	# A link has no spaces, so break it anywhere.
	link_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	invite_col.add_child(link_label)
	var link_buttons := UiStyle.make_hbox(16)
	invite_col.add_child(link_buttons)
	copy_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 32, 100.0)
	copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_button.pressed.connect(_on_copy_pressed)
	link_buttons.add_child(copy_button)
	share_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 32, 100.0)
	share_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	share_button.pressed.connect(_on_share_pressed)
	link_buttons.add_child(share_button)
	# Reserve one line so a copy/share result cannot resize the lobby or reveal a scrollbar.
	copy_result_label = UiStyle.make_label("", 26, UiStyle.GREEN)
	copy_result_label.custom_minimum_size.y = 40.0
	copy_result_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	copy_result_label.clip_contents = true
	invite_col.add_child(copy_result_label)
	options_button = UiStyle.make_button("", UiStyle.DIM, 30, 88.0)
	options_button.name = "RoomOptions"
	options_button.pressed.connect(_open_options)

	countdown_label = UiStyle.make_label("", 58, UiStyle.GOLD)
	lobby_box.add_child(countdown_label)
	team_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 32, 96)
	team_button.name = "RoomTeam"
	team_button.pressed.connect(_on_team_pressed)
	quick_team_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 32, 92)
	quick_team_button.name = "QuickRoomTeam"
	quick_team_button.pressed.connect(_on_team_pressed)
	lobby_box.add_child(quick_team_button)
	# Team, difficulty and leaving are in the settings dialog.
	ready_button = UiStyle.make_button("", UiStyle.GREEN, 40)
	ready_button.pressed.connect(_on_ready_pressed)
	var action_row := UiStyle.make_hbox(12)
	lobby_box.add_child(action_row)
	ready_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(ready_button)
	options_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(options_button)
	next_opponents_box = UiStyle.make_vbox(10)
	next_opponents_box.name = "NextOpponents"
	lobby_box.add_child(next_opponents_box)
	next_opponents_title = UiStyle.make_label("", 27, UiStyle.GOLD)
	next_opponents_box.add_child(next_opponents_title)
	continue_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 40)
	continue_button.name = "CoopContinue"
	continue_button.pressed.connect(_on_continue_pressed)
	next_opponents_box.add_child(continue_button)
	rematch_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 40)
	rematch_button.pressed.connect(_on_rematch_pressed)
	lobby_box.add_child(rematch_button)
	leave_button = UiStyle.make_button("", UiStyle.RED, 36)
	leave_button.pressed.connect(_on_leave_pressed)
	_build_options_overlay()
	# Register every lobby button, including the difficulty buttons.
	var lobby_buttons: Array = [copy_button, share_button, quick_team_button, options_button, continue_button, ready_button, rematch_button]
	for b in lobby_buttons:
		lobby_touch.add_item(b)
		TouchList.enable_keyboard_focus(b)

	error_box = UiStyle.make_vbox(26)
	col.add_child(error_box)
	error_title_label = UiStyle.make_label("", 52, UiStyle.RED)
	error_box.add_child(error_title_label)
	error_message_label = UiStyle.make_label("", 30, UiStyle.MUTED)
	error_box.add_child(error_message_label)
	recreate_button = UiStyle.make_button("", UiStyle.GREEN, 38)
	recreate_button.pressed.connect(_on_recreate_pressed)
	error_box.add_child(recreate_button)
	menu_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 38)
	menu_button.pressed.connect(_on_menu_pressed)
	error_box.add_child(menu_button)


func _build_options_overlay() -> void:
	options_overlay = ColorRect.new()
	options_overlay.name = "RoomOptionsOverlay"
	options_overlay.color = Color(0.02, 0.05, 0.07, 0.88)
	options_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	options_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	options_overlay.visible = false
	add_child(options_overlay)
	options_panel = UiStyle.make_panel()
	options_panel.name = "RoomOptionsPanel"
	options_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	options_panel.position = Vector2(-310, -360)
	options_panel.size = Vector2(620, 720)
	options_overlay.add_child(options_panel)
	var scroll := ScrollContainer.new()
	scroll.name = "OptionsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	options_panel.add_child(scroll)
	var content := UiStyle.make_vbox(16)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	options_title_label = UiStyle.make_label("", 38, UiStyle.WHITE)
	content.add_child(options_title_label)
	content.add_child(team_button)
	content.add_child(coop_rule_label)
	content.add_child(lobby_diff_row)
	content.add_child(leave_button)
	options_close_button = UiStyle.make_button("", UiStyle.GOLD, 32, 88.0)
	options_close_button.name = "RoomOptionsClose"
	options_close_button.pressed.connect(_close_options)
	content.add_child(options_close_button)
	options_overlay.resized.connect(_fit_options_overlay)
	_fit_options_overlay()


func _fit_options_overlay() -> void:
	if options_panel == null:
		return
	var logical := options_overlay.size
	options_panel.size = Vector2(minf(620.0, logical.x - 40.0), minf(720.0, logical.y - 80.0))
	options_panel.position = (logical - options_panel.size) * 0.5


func _open_options() -> void:
	ui_sound.emit("ui_click")
	options_overlay.visible = true
	_fit_options_overlay()


func _close_options() -> void:
	ui_sound.emit("ui_click")
	options_overlay.visible = false


# Large title with a small description. The labels ignore clicks.
func _mode_entry(m: String, accent: Color) -> Button:
	var b := UiStyle.make_button("", accent, 40, 176.0)
	b.name = "Mode" + m
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(8)
	center.add_child(v)
	var labels: Array = []
	for spec in [[42, UiStyle.WHITE], [26, accent]]:
		var l := UiStyle.make_label("", int(spec[0]), spec[1])
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		v.add_child(l)
		labels.append(l)
	_mode_labels[m] = labels
	return b


# Player number, relation and team on the left, status on the right.
func _make_seat_row(which: String) -> Dictionary:
	var row := UiStyle.make_hbox(12)
	row.name = "Seat_" + which
	var left := UiStyle.make_vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var name_l := UiStyle.make_label("", 30, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	left.add_child(name_l)
	var detail_l := UiStyle.make_label("", 26, UiStyle.DIM, HORIZONTAL_ALIGNMENT_LEFT)
	left.add_child(detail_l)
	var status_l := UiStyle.make_label("", 28, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	status_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(status_l)
	return {"row": row, "name": name_l, "detail": detail_l, "status": status_l}


# Rebuilds the rows when the seats or their order change.
func _ensure_seat_rows(order: Array[String]) -> void:
	if order == _seat_order:
		return
	for k in seat_rows:
		var old: HBoxContainer = (seat_rows[k] as Dictionary)["row"]
		seats_col.remove_child(old)
		old.queue_free()
	seat_rows.clear()
	for which in order:
		var r := _make_seat_row(which)
		seats_col.add_child(r["row"])
		seat_rows[which] = r
	_seat_order = order.duplicate()


# --- Refreshing ---

func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _on_locale_changed(_locale: String) -> void:
	refresh()


# Texts that do not depend on the state.
func _refresh_static_texts() -> void:
	title_label.text = Loc.t("room.title")
	cancel_button.text = Loc.t("room.cancel")
	invite_title_label.text = Loc.t("room.invite_link")
	copy_button.text = Loc.t("room.copy_link")
	share_button.text = Loc.t("room.share")
	leave_button.text = Loc.t("room.leave")
	recreate_button.text = Loc.t("room.recreate")
	menu_button.text = Loc.t("error_page.back_to_menu")
	mode_back_button.text = Loc.t("room.mode.back")
	draining_label.text = Loc.t("room.draining_notice")
	coop_back_button.text = Loc.t("room.mode.back")
	coop_rule_label.text = Loc.t("room.coop.rule_reward")
	options_button.text = Loc.t("room.options")
	quick_team_button.text = Loc.t("room.team.edit")
	options_title_label.text = Loc.t("room.options.title")
	options_close_button.text = Loc.t("room.options.close")
	for m in _mode_labels:
		var parts: Array = _mode_labels[m]
		(parts[0] as Label).text = Loc.t("room.mode." + str(m))
		(parts[1] as Label).text = Loc.t("room.mode.%s.hint" % str(m))
	var coop_b: Button = mode_buttons.get(AppSettings.MODE_COOP, null)
	if coop_b != null:
		coop_b.disabled = not coop_supported
		if not coop_supported:
			(_mode_labels[AppSettings.MODE_COOP][1] as Label).text = Loc.t("room.mode.coop_pve.unsupported")
	if _copy_result_key != "":
		copy_result_label.text = Loc.t(_copy_result_key)


func refresh() -> void:
	if status_label == null:
		return
	_refresh_static_texts()
	if session == null:
		title_label.visible = true
		if coop_select_mode:
			_show_only(coop_box)
			_refresh_coop_select()
			return
		_show_only(mode_box)
		status_label.text = Loc.t("room.mode.title")
		sub_label.text = Loc.t("room.mode.hint")
		return
	var phase: String = str(session.phase)
	match phase:
		"error":
			_show_only(error_box)
			_refresh_error()
		"lobby", "battle":
			_show_only(lobby_box)
			_refresh_lobby()
			_fit_lobby_scroll()
			# Wrapping labels know their height only after layout, so fit again in the next frame.
			_fit_lobby_scroll.call_deferred()
		_:
			_show_only(busy_box)
			title_label.visible = true
			var busy: String = str(session.busy_key)
			status_label.text = Loc.t("room.busy", {"action": Loc.t(busy)}) if busy != "" else Loc.t("room.state.connecting")
			sub_label.text = Loc.t("room.please_wait")


func _show_only(box: Control) -> void:
	for b in [mode_box, coop_box, busy_box, lobby_box, error_box]:
		(b as Control).visible = b == box
	lobby_scroll.visible = box == lobby_box
	if box != lobby_box and options_overlay != null:
		options_overlay.visible = false


# The content height, limited to the screen height below the title.
func _fit_lobby_scroll() -> void:
	if lobby_scroll == null or not lobby_scroll.visible:
		return
	var col := lobby_scroll.get_parent() as VBoxContainer
	var sep := float(col.get_theme_constant("separation")) if col != null else 0.0
	var header := 0.0
	for l in [title_label, status_label, sub_label]:
		var c := l as Control
		if c.visible:
			header += c.get_combined_minimum_size().y + sep
	var avail := maxf(240.0, minf(LOGICAL_HEIGHT, size.y) - SCREEN_MARGIN - header - 8.0)
	lobby_scroll.custom_minimum_size = Vector2(0, minf(lobby_box.get_combined_minimum_size().y, avail))


func _refresh_coop_select() -> void:
	var p = coop_progress
	status_label.text = Loc.t("room.coop.select_title")
	sub_label.text = Loc.t("room.coop.select_hint")
	coop_notice_label.visible = coop_notice_key != ""
	coop_notice_label.text = Loc.t(coop_notice_key) if coop_notice_key != "" else ""
	coop_note_label.text = Loc.t("room.coop.odds_hint")
	coop_note_label.visible = false
	coop_difficulty_selector.clear()
	for d in ["easy", "normal", "hard"]:
		coop_difficulty_selector.add_item(Loc.t("room.coop.difficulty." + d))
	coop_difficulty_selector.select(["easy", "normal", "hard"].find(coop_selected_difficulty))
	coop_create_button.text = Loc.t("room.coop.create_room")
	var team: Array = RemoteSession.CoopClaims.local_team(p)
	var blocked_key := ""
	if p == null:
		blocked_key = "room.coop.reason.progress_unavailable"
	elif team.is_empty():
		blocked_key = "room.coop.reason.team_invalid"
	if blocked_key != "":
		coop_team_label.text = Loc.t(blocked_key)
		coop_team_label.add_theme_color_override("font_color", UiStyle.RED)
	else:
		coop_team_label.text = Loc.t("room.coop.your_team", {"team": RemoteSession.CoopClaims.family_names(p, team)})
		coop_team_label.add_theme_color_override("font_color", UiStyle.PLAYER_ACCENT)
	coop_create_button.disabled = blocked_key != ""
	coop_difficulty_selector.disabled = blocked_key != ""


func _refresh_error() -> void:
	var info := AppErrors.describe(str(session.error_code))
	title_label.visible = false
	status_label.text = ""
	sub_label.text = ""
	error_title_label.text = str(info["title"])
	error_message_label.text = str(info["message"])
	recreate_button.visible = bool(session.can_recreate())


func _refresh_lobby() -> void:
	title_label.visible = true
	title_label.text = Loc.t("room.title." + str(session.mode))
	var coop: bool = session.is_coop()
	if coop:
		title_label.text = Loc.t("room.title.coop_pve", {"title": session.get_encounter_title()})
	var rs: String = session.get_room_state()
	var my_seat: String = str(session.seat)
	var online: bool = session.is_online()
	# A failed team change concerns only this planning phase.
	if rs == "playing" or rs == "finished" or rs == "closed":
		_team_failed = false
	# A failed "continue" concerns only this result page.
	if rs != "finished":
		_continue_failed = ""
	var team_mode: bool = session.is_two_vs_two()
	var ids: Array[String] = session.get_display_seat_ids()
	_ensure_seat_rows(ids)
	var votes: Dictionary = session.get_rematch_votes()
	# Co-op planning and countdown: two rows, each with a trainer and the player facing them. After the battle only the two
	# players, because the AI teams no longer matter.
	var lanes_only: bool = coop and (rs == "planning" or rs == "countdown")
	for which in ids:
		_refresh_seat_row(which, rs, votes)
		var ai: bool = coop and session.relation_of(which) == "ai"
		var row_visible: bool = session.has_encounter() if ai else true
		if lanes_only and not ai:
			row_visible = false
		elif coop and rs == "finished" and ai:
			row_visible = false
		(seat_rows[which]["row"] as Control).visible = row_visible
	_place_next_actions(coop and rs == "finished")

	var my_ready: bool = session.is_my_ready()
	var invite_url: String = session.get_invite_url()
	var waiting: bool = session.is_waiting_state(rs)
	var full: bool = session.is_full_state(rs)
	var draining: bool = session.is_draining()
	draining_label.visible = draining
	# Only the host's seat has the invitation link.
	invite_panel.visible = waiting and invite_url != "" and not draining and session.is_host_seat(my_seat)
	link_label.text = invite_url
	link_label.visible = false
	share_button.visible = bridge != null and bridge.can_share()
	copy_result_label.visible = true
	countdown_label.visible = rs == "countdown" or rs == "ready" or rs == "planning"
	quick_team_button.visible = coop and rs == "planning"
	quick_team_button.disabled = not online
	ready_button.visible = full or rs == "ready" or rs == "countdown" or rs == "planning"
	if coop:
		ready_button.visible = rs == "planning" or rs == "countdown" or (rs == "both_joined" and not session.has_encounter())
	ready_button.disabled = not online
	ready_button.text = Loc.t("room.cancel_ready" if my_ready else "room.ready")
	team_button.visible = rs != "playing" and rs != "finished" and rs != "closed" and not (coop and rs == "planning")
	team_button.disabled = not online
	team_button.text = Loc.t("room.team.edit")
	options_button.visible = rs != "playing" and rs != "closed"
	options_button.add_theme_font_size_override("font_size", 26 if coop and rs == "planning" else 30)
	coop_panel.visible = coop
	coop_rule_label.visible = coop
	if not coop:
		lobby_diff_row.visible = false
	if coop:
		_refresh_coop_panel()
	rematch_button.visible = rs == "finished"
	var voted := AppSettings.to_bool(votes.get(my_seat, false), false)
	rematch_button.disabled = not online or voted or draining
	rematch_button.text = Loc.t("room.rematch_requested" if voted else "room.rematch")
	if coop:
		rematch_button.text = Loc.t("room.coop.next.waiting_friend" if voted else "room.coop.continue")
	# The server refuses to continue without the teammate.
	var partner_left: bool = coop and rs == "finished" and _partner_left(my_seat)
	if partner_left:
		rematch_button.visible = false
	next_opponents_box.visible = coop and rs == "finished" and not draining and not partner_left
	if next_opponents_box.visible:
		# The candidates are not listed. The host's "continue" sends select_opponent with the first one, which also counts as the host's
		# vote; the teammate then votes with rematch. The opponent is revealed during planning.
		var candidates: Array = session.get_next_opponents()
		var selected: String = session.get_selected_next_opponent()
		var host: bool = session.is_host_seat(my_seat)
		# The host reconnected after choosing: the server kept the choice but dropped the vote, so vote again with rematch.
		var host_revote: bool = host and selected != "" and not voted
		var next_key := "room.coop.next.host" if host else "room.coop.next.guest"
		if selected != "" and not host_revote:
			next_key = "room.coop.next.host_waiting" if host else "room.coop.next.guest_chosen"
		elif candidates.is_empty():
			# No candidates: both players press "continue" and the server draws when planning starts.
			next_key = "room.coop.next.host"
		next_opponents_title.text = Loc.t(next_key)
		continue_button.visible = host and not candidates.is_empty() and (selected == "" or host_revote)
		continue_button.disabled = not online or session.is_continue_pending()
		continue_button.text = Loc.t("room.coop.continue")
		rematch_button.visible = candidates.is_empty() or (not host and selected != "")
		if session.is_continue_pending():
			rematch_button.disabled = true
		if candidates.is_empty():
			rematch_button.text = Loc.t("room.coop.next.waiting_friend" if voted else "room.coop.continue")
		else:
			rematch_button.text = Loc.t("room.coop.next.waiting" if voted else "room.coop.next.accept")

	# The seat list includes AI seats; count human ones only.
	var total: int = session.get_seat_ids().size()
	var status := ""
	var sub := ""
	if waiting:
		if team_mode:
			var joined: int = session.count_joined()
			status = Loc.t("room.state.waiting.players", {"joined": joined, "total": total})
			if session.is_host_seat(my_seat):
				sub = Loc.t("room.state.waiting.host_more", {"open": maxi(0, total - joined)}) if invite_url != "" else Loc.t("room.state.waiting.host_no_link")
			else:
				sub = Loc.t("room.state.waiting.others")
		else:
			status = Loc.t("room.state.waiting")
			if session.is_host_seat(my_seat):
				sub = Loc.t("room.state.waiting.host" if invite_url != "" else "room.state.waiting.host_no_link")
			else:
				sub = Loc.t("room.state.waiting.guest")
	elif full:
		if coop and rs == "planning":
			status = Loc.t("room.coop.planning.title")
			sub = Loc.t("room.coop.planning.wait" if my_ready else "room.coop.planning.edit")
		elif team_mode:
			status = Loc.t("room.state.all_joined")
			sub = Loc.t("room.state.all_joined.wait_others", {"ready": session.count_ready(), "total": total}) if my_ready else Loc.t("room.state.both_joined.tap_ready")
		else:
			status = Loc.t("room.state.both_joined")
			sub = Loc.t("room.state.both_joined.wait_friend" if my_ready else "room.state.both_joined.tap_ready")
	else:
		match rs:
			"ready", "countdown":
				status = Loc.t("room.state.ready")
				sub = Loc.t("room.state.ready.sub")
			"playing":
				status = Loc.t("room.state.playing")
				sub = Loc.t("room.state.playing.sub")
			"finished":
				status = Loc.t("room.state.finished")
				sub = _result_text()
				var count: int = session.count_rematch_votes()
				if coop and _partner_left(my_seat):
					sub = Loc.t("room.coop.partner_left") if sub == "" else sub + "\n" + Loc.t("room.coop.partner_left")
				elif team_mode and count > 0 and not coop:
					var votes_text := Loc.t("room.state.finished.votes", {"votes": count, "total": total})
					sub = votes_text if sub == "" else sub + "\n" + votes_text
			"":
				status = Loc.t("room.state.connecting")
	if not online:
		status = Loc.t("room.state.offline")
		sub = Loc.t("room.state.offline.sub")
	if _team_failed:
		sub = Loc.t("room.team.update_failed")
	elif coop and _continue_failed != "" and rs == "finished":
		sub = Loc.t("room.coop.continue_failed") if sub == "" else sub + "\n" + Loc.t("room.coop.continue_failed")
	status_label.text = status
	sub_label.text = sub
	title_label.visible = not (coop and rs == "planning")
	sub_label.visible = sub != ""
	_update_countdown()


func _refresh_coop_panel() -> void:
	var d: String = session.get_difficulty()
	if d != _last_difficulty:
		_last_difficulty = d
		_diff_failed = ""
	coop_diff_label.text = Loc.t("room.coop.difficulty_line", {"difficulty": RemoteSession.CoopClaims.difficulty_name(d),
		"quality": int(AppSettings.DIFFICULTY_QUALITY.get(d, 0))}) if d != "" else Loc.t("room.coop.difficulty.unknown")
	# Hide the opponent just beaten, or it looks like the same battle again.
	var rs_now: String = session.get_room_state()
	var continue_pending: bool = rs_now == "finished" and not session.get_next_opponents().is_empty() and not session.is_draining() and not _partner_left(str(session.seat))
	if session.has_encounter() and not continue_pending:
		var enc: Dictionary = session.get_encounter()
		var terr: String = RemoteSession.CoopClaims.encounter_terrain(enc)
		var npc: String = RemoteSession.CoopClaims.encounter_npc(enc)
		coop_enc_label.text = Loc.t("room.coop.encounter_terrain", {"npc": npc, "terrain": terr}) if terr != "" else Loc.t("room.coop.encounter", {"npc": npc})
	else:
		# No opponent yet: drawn when the teammate joins, revealed after "continue", or drawn once both are ready.
		var enc_key := "room.coop.encounter_on_ready"
		if session.is_waiting_state(rs_now):
			enc_key = "room.coop.encounter_random"
		elif rs_now == "finished" and not session.get_next_opponents().is_empty():
			enc_key = "room.coop.encounter_next"
		coop_enc_label.text = Loc.t(enc_key)
	var can_change: bool = session.can_change_difficulty()
	lobby_diff_row.visible = can_change
	var pending: String = str(session.difficulty_pending)
	for k in lobby_diff_buttons:
		var b: Button = lobby_diff_buttons[k]
		var dname := RemoteSession.CoopClaims.difficulty_name(str(k))
		var current := str(k) == (pending if pending != "" else d)
		b.text = Loc.t("room.coop.difficulty.current", {"name": dname}) if current else dname
		b.disabled = not session.is_online()
	var note := ""
	var color := UiStyle.MUTED
	if str(session.coop_notice) != "":
		note = Loc.t("error.%s" % str(session.coop_notice))
		color = UiStyle.RED
	elif _diff_failed != "":
		# Do not suggest trying again when the battle has already started.
		note = Loc.t("room.coop.difficulty_failed.invalid_state" if _diff_failed == "invalid_state" else "room.coop.difficulty_failed")
		color = UiStyle.RED
	elif pending != "":
		note = Loc.t("room.coop.difficulty_changing")
	# General help is in the settings dialog; the main page shows only waiting, errors and changes.
	coop_change_label.visible = note != ""
	coop_change_label.text = note
	coop_change_label.add_theme_color_override("font_color", color)


func _refresh_seat_row(which: String, rs: String, votes: Dictionary) -> void:
	var row: Dictionary = seat_rows[which]
	var info: Dictionary = session.get_seat_info(which)
	var name_l: Label = row["name"]
	var detail_l: Label = row["detail"]
	var status_l: Label = row["status"]
	var rel: String = session.relation_of(which)
	if rel == "ai":
		_refresh_bot_row(which, name_l, detail_l, status_l)
		return
	var who_key := "room.seat.you"
	var color := UiStyle.PLAYER_ACCENT
	if rel == "teammate":
		who_key = "room.seat.teammate"
		color = UiStyle.GREEN
	elif rel == "rival":
		who_key = "room.seat.rival"
		color = UiStyle.RIVAL_ACCENT
	name_l.text = Loc.t("room.seat.label", {"seat": session.seat_label(which), "who": Loc.t(who_key)})
	name_l.add_theme_color_override("font_color", color)
	var team_text := Loc.t("room.team." + str(session.get_seat_team(which)))
	detail_l.text = Loc.t("room.seat.detail_host" if session.is_host_seat(which) else "room.seat.detail", {"team": team_text})
	var roster: Array = session.get_seat_roster(which)
	if session.is_coop():
		# Both players are on the same team, so leave out the team letter.
		var parts := PackedStringArray()
		if session.is_host_seat(which):
			parts.append(Loc.t("room.seat.host"))
		if not roster.is_empty():
			parts.append(session.roster_text(roster))
		detail_l.text = DOT.join(parts)
	elif not roster.is_empty():
		detail_l.text += DOT + session.roster_text(roster)
	var status_text := Loc.t("room.seat.not_ready")
	var status_color := UiStyle.MUTED
	if not AppSettings.to_bool(info.get("joined", false), false):
		status_text = Loc.t("room.seat.left" if rs == "finished" else "room.seat.empty")
		status_color = UiStyle.DIM
	elif not AppSettings.to_bool(info.get("connected", false), false):
		status_text = Loc.t("room.seat.offline")
		status_color = UiStyle.RED
	elif rs == "finished" or rs == "playing":
		var wants := rs == "finished" and AppSettings.to_bool(votes.get(which, false), false)
		status_text = Loc.t(("room.coop.seat.next_ready" if session.is_coop() else "room.seat.wants_rematch") if wants else "room.seat.online")
		status_color = UiStyle.GOLD if wants else UiStyle.MUTED
	elif AppSettings.to_bool(info.get("ready", false), false):
		status_text = Loc.t("room.seat.ready")
		status_color = UiStyle.GREEN
	status_l.text = status_text
	status_l.add_theme_color_override("font_color", status_color)


# One row per lane: trainer 1 or 2 against player 1 or 2. During planning and countdown the second line shows that player's
# current team and the right side whether they are ready.
func _refresh_bot_row(which: String, name_l: Label, detail_l: Label, status_l: Label) -> void:
	var trainer := "1" if which == "b1" else "2"
	var human := "s0" if which == "b1" else "s1"
	var rs: String = session.get_room_state()
	var lane: bool = rs == "planning" or rs == "countdown"
	name_l.text = Loc.t("room.coop.trainer_lane", {"number": trainer})
	var rel: String = session.relation_of(human)
	name_l.add_theme_color_override("font_color", UiStyle.RIVAL_ACCENT)
	var roster: Array = session.get_seat_roster(which)
	detail_l.text = session.roster_text(roster) if not roster.is_empty() else Loc.t("room.coop.random_opponent")
	status_l.text = Loc.t("room.coop.ai_status")
	status_l.add_theme_color_override("font_color", UiStyle.DIM)
	if not lane:
		return
	var team: Array = session.get_seat_roster(human)
	if not team.is_empty():
		detail_l.text += NL + Loc.t("room.coop.lane_you" if rel == "you" else "room.coop.lane_mate", {"team": session.roster_text(team)})
	var info: Dictionary = session.get_seat_info(human)
	if not AppSettings.to_bool(info.get("connected", false), false):
		status_l.text = Loc.t("room.seat.offline")
		status_l.add_theme_color_override("font_color", UiStyle.RED)
	elif AppSettings.to_bool(info.get("ready", false), false):
		status_l.text = Loc.t("room.seat.ready")
		status_l.add_theme_color_override("font_color", UiStyle.GREEN)
	else:
		status_l.text = Loc.t("room.coop.lane_not_ready")
		status_l.add_theme_color_override("font_color", UiStyle.MUTED)


# After a co-op battle: the other player has left the room.
func _partner_left(my_seat: String) -> bool:
	for which in session.get_seat_ids():
		if which != my_seat and not AppSettings.to_bool(session.get_seat_info(which).get("joined", true), true):
			return true
	return false


# After a co-op battle the buttons sit right under the difficulty panel, so no scrolling is needed. Otherwise they go back below
# the action row.
func _place_next_actions(top: bool) -> void:
	if top:
		lobby_box.move_child(next_opponents_box, coop_panel.get_index() + 1)
		lobby_box.move_child(rematch_button, next_opponents_box.get_index() + 1)
	else:
		lobby_box.move_child(next_opponents_box, -1)
		lobby_box.move_child(rematch_button, -1)


func _update_countdown() -> void:
	if session == null:
		return
	if session.get_room_state() == "planning":
		countdown_label.text = Loc.t("room.coop.planning.timer", {"seconds": maxi(0, ceili(session.get_planning_left()))})
		return
	var left: float = session.get_countdown_left()
	countdown_label.text = str(maxi(1, ceili(left))) if left > 0.0 else Loc.t("room.go")


func _result_text() -> String:
	var outcome: String = session.get_outcome()
	if outcome == "":
		return ""
	if session.is_coop():
		# The result belongs to both players and the whole challenge.
		if outcome == "draw":
			return Loc.t("result.draw")
		if outcome == "win":
			return Loc.t("room.coop.result.win")
		var why: String = AppSettings.reason_of(session.get_result().get("reason", ""))
		return Loc.t("room.coop.result.left" if why == "forfeit" else "room.coop.result.lose")
	var head := Loc.t("result." + outcome)
	var reason: String = AppSettings.reason_of(session.get_result().get("reason", ""))
	var reason_key := "result.reason." + reason
	if reason == "" or not Loc.has_key(reason_key):
		return head
	return Loc.t("room.result", {"result": head, "reason": Loc.t(reason_key)})


# --- Input ---

func _on_session_changed(_arg = null) -> void:
	refresh()


func _on_mode_pressed(m: String) -> void:
	ui_sound.emit("ui_click")
	mode_chosen.emit(m)


func _on_menu_pressed() -> void:
	ui_sound.emit("ui_click")
	menu_requested.emit()


func _on_coop_difficulty_pressed(d: String) -> void:
	ui_sound.emit("ui_click")
	coop_difficulty_chosen.emit(d)


func _on_coop_back_pressed() -> void:
	ui_sound.emit("ui_click")
	mode_select_requested.emit()


# The answer arrives with RoomState, or as difficulty_change_rejected.
func _on_lobby_difficulty_pressed(d: String) -> void:
	ui_sound.emit("ui_click")
	if session == null:
		return
	_diff_failed = ""
	session.change_difficulty(d)
	refresh()


func _on_difficulty_change_rejected(reason: String) -> void:
	_diff_failed = reason if reason != "" else "rejected"
	refresh()


func _on_recreate_pressed() -> void:
	ui_sound.emit("ui_click")
	recreate_requested.emit(str(session.mode) if session != null else AppSettings.MODE_1V1)


func _on_ready_pressed() -> void:
	ui_sound.emit("ui_click")
	session.set_ready(not session.is_my_ready())


func _on_team_pressed() -> void:
	ui_sound.emit("ui_click")
	team_requested.emit()


func _on_rematch_pressed() -> void:
	var coop: bool = session.is_coop()
	if coop and session.is_continue_pending():
		return
	ui_sound.emit("ui_click")
	if coop:
		_continue_failed = ""
	session.rematch()
	if coop:
		refresh()


# Sends select_opponent with the first candidate, already drawn at random by the server, or rematch when only the vote was
# lost. The button stays disabled until the server answers.
func _on_continue_pressed() -> void:
	var candidates: Array = session.get_next_opponents()
	if candidates.is_empty() or session.is_continue_pending():
		return
	ui_sound.emit("ui_click")
	_continue_failed = ""
	if session.get_selected_next_opponent() != "":
		session.rematch()
	else:
		session.select_opponent(str((candidates[0] as Dictionary).get("template_id", "")))
	refresh()


func _on_continue_rejected(reason: String) -> void:
	if session == null or not session.is_coop() or session.get_room_state() != "finished":
		return
	_continue_failed = reason if reason != "" else "rejected"
	refresh()


func _on_leave_pressed() -> void:
	ui_sound.emit("ui_click")
	session.leave()


func _on_copy_pressed() -> void:
	ui_sound.emit("ui_click")
	var url: String = session.get_invite_url()
	if url == "" or bridge == null:
		return
	bridge.copy_to_clipboard(url)


func _on_share_pressed() -> void:
	ui_sound.emit("ui_click")
	var url: String = session.get_invite_url()
	if url == "" or bridge == null:
		return
	bridge.share_link(Loc.t("menu.title"), url)


func _on_copy_finished(ok: bool) -> void:
	_show_copy_result("room.link_copied" if ok else "room.copy_failed", ok)


func _on_share_finished(ok: bool) -> void:
	_show_copy_result("room.link_shared" if ok else "room.share_cancelled", ok)


func _show_copy_result(key: String, ok: bool) -> void:
	if copy_result_label == null:
		return
	_copy_result_key = key
	copy_result_label.text = Loc.t(key)
	copy_result_label.visible = true
	copy_result_label.add_theme_color_override("font_color", UiStyle.GREEN if ok else UiStyle.RED)
	_copy_result_left = COPY_RESULT_SECONDS
