extends Control

# 好友房间页（协议 v5，docs/v6_contract.md 第 7 节）：
# - 模式选择（未传会话时）：1v1 好友对战与双人合作挑战；四人 PvP 暂停开放。
#   服务器协议低于 v5 时合作入口禁用并说明（set_coop_supported）。
# - 合作建房：一个难度选择器和一个创建房间按钮；沿用本机编队。
#   创建 → coop_difficulty_chosen(difficulty)；返回 → mode_select_requested。
# - 合作大厅：两名真人进入后公开两个 AI 阵容；60 秒内各自编队、准备；房主可改难度重新抽取对手。
#   改难度后双方重新准备；错误在面板里说明。
# - 连接中（创建 / 加入 / 刷新重连 / 用恢复票据回到房间）。
# - 大厅：房间模式标题、全部席位（1v1 两个、2v2 四个；本方队伍在前）——席位号、你 / 队友 / 对手、队伍 A / B、房主、
#   在线 / 已准备 / 已断线 / 空位 状态（结束后显示想再来一局 / 已离开）；邀请链接复制 / 分享；准备、倒计时、再来一局（全员同意）、离开；
#   服务器排空时显示"本局结束后房间会关闭"并禁用再来一局。
# - 错误页：错误码 → 标题与说明（AppErrors）；房间已结束类错误（room_not_found / ticket_invalid / room_closed）
#   额外提供"重新开房"（recreate_requested(mode) → app_main 回到模式选择）；始终提供"返回主菜单"。
# 用法：先 setup(session, bridge) 再加入场景树；session 为 remote_session.gd，为 null 时显示模式选择。
# 文案全部经 Loc；语言切换时 refresh() 重新生成当前页文字（不改会话 / 房间状态）。按钮点击发 ui_sound("ui_click")。
# 竖屏 720×1280 逻辑像素（360×640 时字号减半）：正文 >= 26，按钮高 >= 100。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
# 可滚动列表的"轻点 vs 滑动"判定（v5 第 3 节）：大厅里的按钮登记为条目
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")

signal menu_requested()
signal mode_chosen(mode: String)
signal recreate_requested(mode: String)
signal coop_difficulty_chosen(difficulty: String)
signal mode_select_requested()
signal team_requested()
signal ui_sound(ui_id: String)

const COPY_RESULT_SECONDS := 4.0
const NL := "\n"   # 多行文案的换行（文字本身都来自 Loc）
const DOT := " · "  # 同一行内的分隔
# 竖屏逻辑高度（720×1280；360×640 时等比缩小）：大厅内容超出时在 lobby_scroll 内滚动，标题区保持可见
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
var lobby_touch = null                  # 大厅滚动区的 touch_list（滑动与轻点区分）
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
var continue_button: Button # 合作结束：房主的"继续"（服务端候选取第一位，对手在下一场准备阶段揭晓）
var _continue_failed := "" # "继续"被拒的原因；离开 finished 时清除
var leave_button: Button
var cancel_button: Button
var error_title_label: Label
var error_message_label: Label
var recreate_button: Button
var menu_button: Button

var invite_title_label: Label
# 合作
var coop_supported := true
var coop_progress = null        # 合作难度页用的进度服务（setup_coop_select；本机编队）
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
var lobby_diff_buttons: Dictionary = {}   # difficulty -> Button（大厅内房主改难度）
var options_button: Button
var options_overlay: ColorRect
var options_panel: PanelContainer
var options_close_button: Button
var options_title_label: Label
var _diff_failed := ""          # 最近一次改难度被拒的原因（"" 表示无）
var _team_failed := false
var _last_difficulty := ""
var _seat_order: Array[String] = []
var _mode_labels: Dictionary = {}   # mode -> [title Label, hint Label]
var _copy_result_left := 0.0
var _copy_result_key := ""     # 当前复制 / 分享结果提示的词条 key


func setup(p_session, p_bridge) -> void:
	session = p_session
	bridge = p_bridge


# 服务器协议低于 v4：合作入口禁用（加入场景树前后均可调用）
func set_coop_supported(on: bool) -> void:
	coop_supported = on
	refresh()


# 合作选关页（无会话）：progress 为进度服务（可空：显示"本机进度不可用"）；notice_key 为顶部提示（如改选后需重新邀请）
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
		# 合作"继续"被拒（select_opponent / rematch）：恢复按钮并提示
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


# ---------------------------------------------------------------- 构建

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

	# 建房只需要选难度和一个主要操作；其他规则留给房间设置。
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
	# 行显隐变化（如准备 → 倒计时多出席位行）后内容变高：按新的最小高度重新适配，否则滚动区停在旧高度、内容被裁掉
	lobby_box.minimum_size_changed.connect(func() -> void: _fit_lobby_scroll.call_deferred())
	# 大厅超出一屏时可拖动滚动；大厅里的按钮都登记到 touch_list（纵向滑动不会误触"离开"等按钮）
	lobby_touch = TouchList.attach(lobby_scroll)
	# 合作大厅：难度、两名训练家的阵容、规则。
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
	# 链接没有空格，允许任意位置折行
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
	# 编队、改难度、离开房间统一放进设置弹窗。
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
	# U-1：大厅里所有按钮都登记到 touch_list（含房主改难度的三个按钮）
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


# 模式入口：大字标题 + 小字说明，标签不拦截点击（同主菜单入口）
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


# 席位行：左侧"玩家 n（你 / 队友 / 对手）"与"A 队 · 房主"，右侧状态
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


# 席位集合或顺序变化时重建行（1v1 ↔ 2v2、队伍信息到达后重排）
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


# ---------------------------------------------------------------- 刷新

func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _on_locale_changed(_locale: String) -> void:
	refresh()


# 与状态无关的固定文案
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
			# 自动换行的标签在排版后才有准确高度：下一帧再校正一次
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


# 大厅滚动区高度：内容高度与（逻辑屏高 − 标题区）取小；内容放得下时与不滚动时外观一致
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


# 合作建房：刷新难度选择器的翻译；本机编队来自进度服务。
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
	# 改队失败提示只属于这一次开战前；开战 / 结束后清掉，下一场准备时不再残留
	if rs == "playing" or rs == "finished" or rs == "closed":
		_team_failed = false
	# "继续"失败提示只属于这一次结束页
	if rs != "finished":
		_continue_failed = ""
	var team_mode: bool = session.is_two_vs_two()
	var ids: Array[String] = session.get_display_seat_ids()
	_ensure_seat_rows(ids)
	var votes: Dictionary = session.get_rematch_votes()
	# 合作：准备 / 倒计时只显示两条对战线（训练家 + 对应玩家的队伍与准备状态）；结束后只显示两名玩家（上一场的 AI 阵容已无用）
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
	# 邀请面板只对房主显示（邀请链接只随房主席位保存）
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
	# 合作：队友已离开时无法继续（服务端拒绝 rematch: opponent_left），不再显示"继续"
	var partner_left: bool = coop and rs == "finished" and _partner_left(my_seat)
	if partner_left:
		rematch_button.visible = false
	next_opponents_box.visible = coop and rs == "finished" and not draining and not partner_left
	if next_opponents_box.visible:
		# 合作不列候选：房主点"继续"（发 select_opponent，取第一位候选，同时记房主的继续票），
		# 队友等房主继续后点"准备继续"（rematch）；对手在下一场准备阶段揭晓。
		var candidates: Array = session.get_next_opponents()
		var selected: String = session.get_selected_next_opponent()
		var host: bool = session.is_host_seat(my_seat)
		# 房主已选定但票被清掉（房主在 finished 断线重连，服务端清投票、保留选定）：仍给"继续"，改发 rematch 重新投票
		var host_revote: bool = host and selected != "" and not voted
		var next_key := "room.coop.next.host" if host else "room.coop.next.guest"
		if selected != "" and not host_revote:
			next_key = "room.coop.next.host_waiting" if host else "room.coop.next.guest_chosen"
		elif candidates.is_empty():
			# 没有候选（抽取失败）：两人各自点"继续"，服务端开准备时再抽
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

	# 合作模式下 ids 含 AI 伪席位；人数 / 准备数只算真人席位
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


# 合作大厅面板：难度、对手、房主改难度按钮与结果提示。
func _refresh_coop_panel() -> void:
	var d: String = session.get_difficulty()
	if d != _last_difficulty:
		_last_difficulty = d
		_diff_failed = ""
	coop_diff_label.text = Loc.t("room.coop.difficulty_line", {"difficulty": RemoteSession.CoopClaims.difficulty_name(d),
		"quality": int(AppSettings.DIFFICULTY_QUALITY.get(d, 0))}) if d != "" else Loc.t("room.coop.difficulty.unknown")
	# 合作结束、可以继续时不再显示刚打完的对手（看起来像要再打一遍），下一位在准备阶段揭晓
	var rs_now: String = session.get_room_state()
	var continue_pending: bool = rs_now == "finished" and not session.get_next_opponents().is_empty() and not session.is_draining() and not _partner_left(str(session.seat))
	if session.has_encounter() and not continue_pending:
		var enc: Dictionary = session.get_encounter()
		var terr: String = RemoteSession.CoopClaims.encounter_terrain(enc)
		var npc: String = RemoteSession.CoopClaims.encounter_npc(enc)
		coop_enc_label.text = Loc.t("room.coop.encounter_terrain", {"npc": npc, "terrain": terr}) if terr != "" else Loc.t("room.coop.encounter", {"npc": npc})
	else:
		# 还没有对手 / 等着继续：等人时"队友加入后抽取"；结束后有候选时"继续后揭晓"；其余（抽取失败后两人都在等）"点准备后抽取"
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
		# 已开战（invalid_state）时不提示"请重试"
		note = Loc.t("room.coop.difficulty_failed.invalid_state" if _diff_failed == "invalid_state" else "room.coop.difficulty_failed")
		color = UiStyle.RED
	elif pending != "":
		note = Loc.t("room.coop.difficulty_changing")
	# 一般操作说明放在设置弹窗；主屏只显示等待、错误与状态变化。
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
		# 合作两名玩家同队，A / B 队只对 PvP 有意义：只写房主与队伍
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


# AI 席位行 = 一条对战线：训练家 1/2 分别对应玩家 1/2。
# 准备 / 倒计时：第二行写出该玩家当前队伍（改队后能看到），右侧是该玩家的准备状态；其他状态右侧为"电脑控制"。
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


# 合作结束后：另一名真人已离开房间（joined false）
func _partner_left(my_seat: String) -> bool:
	for which in session.get_seat_ids():
		if which != my_seat and not AppSettings.to_bool(session.get_seat_info(which).get("joined", true), true):
			return true
	return false


# 合作结束："继续"与确认按钮放在难度面板下方（不用先滚过席位列表）；其他状态放回操作行之后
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
		# 合作：结果属于两人整场挑战，不是"你赢了 / 对手弃权"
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


# ---------------------------------------------------------------- 输入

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


# 大厅内房主改难度：交给服务端 set_difficulty；结果随 RoomState 到达（被拒时 difficulty_change_rejected）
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


# 房主"继续"：沿用 select_opponent 协议，取服务端候选的第一位（候选本身已由服务端随机抽取）；
# 已选定但房主的票被清掉（断线重连）时改发 rematch 重新投票。发出后到服务端确认前按钮保持禁用。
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
