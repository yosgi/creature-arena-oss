extends Control

# 好友房间页（协议 v4）：
# - 模式选择（未传会话时）：显式三个入口"1v1 好友对战""2v2 四人对战""双人合作剧情" + 返回 → mode_chosen(mode) / menu_requested。
#   服务器协议低于 v4 时合作入口禁用并说明（set_coop_supported）。
# - 合作选关（setup_coop_select(progress)）：列出本机进度下的 NPC 关卡（coop_eligible；进度服务缺少该接口时降级为
#   "已首通 + 下一关"并标注），不满足的写明原因并禁用；显示本机编队；选中 → coop_stage_chosen(stage_id)；返回 → mode_select_requested。
# - 合作大厅：关卡名、"按本机进度"说明、两名真人（队伍、准备、前置是否满足）与两个 AI 席位；本机不满足前置时禁用准备并写明原因；
#   队友不满足时提示房主改选较早关卡：房主点"改选关卡"→ 本页内列出本机可挑战的关卡 → session.change_stage（服务端 set_stage，
#   双方取消准备并按新关卡重新上报资格）；服务端拒绝 / 未送达时提供"离开并重新开房"（restage_requested → 离开、回到选关、重新邀请）。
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
# 可滚动列表的"轻点 vs 滑动"判定（v5 第 3 节）：合作选关列表登记条目；大厅滚动区只接管拖动
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")

signal menu_requested()
signal mode_chosen(mode: String)
signal recreate_requested(mode: String)
signal coop_stage_chosen(stage_id: String)
signal mode_select_requested()
signal restage_requested()
signal ui_sound(ui_id: String)

const COPY_RESULT_SECONDS := 4.0
const NL := "\n"   # 多行文案的换行（文字本身都来自 Loc）
const DOT := " · "  # 同一行内的分隔
# 竖屏逻辑高度（720×1280；360×640 时等比缩小）：大厅内容超出时在 lobby_scroll 内滚动，标题区保持可见
const LOGICAL_HEIGHT := 1280.0
const SCREEN_MARGIN := 48.0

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
var seat_rows: Dictionary = {}      # seat -> {row: HBoxContainer, name: Label, detail: Label, status: Label}
var draining_label: Label
var invite_panel: PanelContainer
var link_label: Label
var copy_button: Button
var share_button: Button
var copy_result_label: Label
var countdown_label: Label
var ready_button: Button
var rematch_button: Button
var leave_button: Button
var cancel_button: Button
var error_title_label: Label
var error_message_label: Label
var recreate_button: Button
var menu_button: Button

var invite_title_label: Label
# 合作
var coop_supported := true
var coop_progress = null        # 合作选关用的进度服务（setup_coop_select）
var coop_select_mode := false
var coop_notice_key := ""
var coop_box: VBoxContainer
var coop_note_label: Label
var coop_team_label: Label
var coop_notice_label: Label
var coop_list: VBoxContainer
var coop_scroll: ScrollContainer
var coop_touch = null       # touch_list.gd（合作选关列表）
var coop_stage_buttons: Dictionary = {}   # stage_id -> Button
var coop_back_button: Button
var coop_panel: PanelContainer
var coop_rule_label: Label
var coop_elig_label: Label
var restage_button: Button
var leave_restage_button: Button
var _restage_picking := false     # 大厅内房主正在改选关卡（复用合作选关列表）
var _restage_failed := ""         # 最近一次改选被拒的原因（"" 表示无）
var _last_stage := ""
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
func setup_coop_select(p_progress, notice_key: String = "") -> void:
	coop_select_mode = true
	coop_progress = p_progress
	coop_notice_key = notice_key
	refresh()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if session != null:
		session.phase_changed.connect(_on_session_changed)
		session.room_changed.connect(_on_session_changed)
		if session.has_signal("stage_change_rejected"):
			session.stage_change_rejected.connect(_on_stage_change_rejected)
	if bridge != null:
		bridge.copy_finished.connect(_on_copy_finished)
		bridge.share_finished.connect(_on_share_finished)
	refresh()


func _process(delta: float) -> void:
	if _copy_result_left > 0.0:
		_copy_result_left -= delta
		if _copy_result_left <= 0.0:
			_copy_result_key = ""
			copy_result_label.text = " "
	if session != null and session.get_room_state() == "countdown":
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
	for pair in [[AppSettings.MODE_1V1, UiStyle.PLAYER_ACCENT], [AppSettings.MODE_2V2, UiStyle.LINK_ACCENT], [AppSettings.MODE_COOP, UiStyle.GREEN]]:
		var m: String = pair[0]
		var b := _mode_entry(m, pair[1])
		b.pressed.connect(_on_mode_pressed.bind(m))
		mode_box.add_child(b)
		mode_buttons[m] = b
	mode_back_button = UiStyle.make_button("", UiStyle.DIM, 34, 100.0)
	mode_back_button.pressed.connect(_on_menu_pressed)
	mode_box.add_child(mode_back_button)

	# 合作选关
	coop_box = UiStyle.make_vbox(16)
	col.add_child(coop_box)
	coop_notice_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	coop_box.add_child(coop_notice_label)
	coop_note_label = UiStyle.make_label("", 26, UiStyle.MUTED)
	coop_box.add_child(coop_note_label)
	coop_team_label = UiStyle.make_label("", 26, UiStyle.PLAYER_ACCENT)
	coop_box.add_child(coop_team_label)
	coop_scroll = ScrollContainer.new()
	coop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	coop_scroll.custom_minimum_size = Vector2(0, 600)
	coop_box.add_child(coop_scroll)
	coop_list = UiStyle.make_vbox(12)
	coop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coop_scroll.add_child(coop_list)
	coop_touch = TouchList.attach(coop_scroll)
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
	lobby_box = UiStyle.make_vbox(22)
	lobby_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_scroll.add_child(lobby_box)
	# 大厅超出一屏时可拖动滚动；大厅里的按钮都登记到 touch_list（纵向滑动不会误触"离开"等按钮）
	lobby_touch = TouchList.attach(lobby_scroll)
	# 合作大厅：关卡、"按本机进度"说明、资格提示、房主改选
	coop_panel = UiStyle.make_panel()
	lobby_box.add_child(coop_panel)
	var coop_col := UiStyle.make_vbox(8)
	coop_panel.add_child(coop_col)
	coop_rule_label = UiStyle.make_label("", 24, UiStyle.DIM)
	coop_col.add_child(coop_rule_label)
	coop_elig_label = UiStyle.make_label("", 26, UiStyle.MUTED)
	coop_col.add_child(coop_elig_label)
	restage_button = UiStyle.make_button("", UiStyle.GOLD, 28, 84.0)
	restage_button.pressed.connect(_on_restage_pressed)
	coop_col.add_child(restage_button)
	leave_restage_button = UiStyle.make_button("", UiStyle.RED, 28, 84.0)
	leave_restage_button.pressed.connect(_on_leave_restage_pressed)
	coop_col.add_child(leave_restage_button)
	var seats_panel := UiStyle.make_panel()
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
	copy_result_label = UiStyle.make_label(" ", 26, UiStyle.GREEN)
	invite_col.add_child(copy_result_label)

	countdown_label = UiStyle.make_label("", 120, UiStyle.GOLD)
	lobby_box.add_child(countdown_label)
	ready_button = UiStyle.make_button("", UiStyle.GREEN, 40)
	ready_button.pressed.connect(_on_ready_pressed)
	lobby_box.add_child(ready_button)
	rematch_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 40)
	rematch_button.pressed.connect(_on_rematch_pressed)
	lobby_box.add_child(rematch_button)
	leave_button = UiStyle.make_button("", UiStyle.RED, 36)
	leave_button.pressed.connect(_on_leave_pressed)
	lobby_box.add_child(leave_button)
	for b in [restage_button, leave_restage_button, copy_button, share_button, ready_button, rematch_button, leave_button]:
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
	restage_button.text = Loc.t("room.coop.restage")
	leave_restage_button.text = Loc.t("room.coop.restage_leave")
	coop_rule_label.text = Loc.t("room.coop.rule_local")
	for m in _mode_labels:
		var parts: Array = _mode_labels[m]
		(parts[0] as Label).text = Loc.t("room.mode." + str(m))
		(parts[1] as Label).text = Loc.t("room.mode.%s.hint" % str(m))
	var coop_b: Button = mode_buttons.get(AppSettings.MODE_COOP, null)
	if coop_b != null:
		coop_b.disabled = not coop_supported
		if not coop_supported:
			(_mode_labels[AppSettings.MODE_COOP][1] as Label).text = Loc.t("room.mode.coop_story.unsupported")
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
			if _restage_picking and phase == "lobby" and _can_restage():
				_show_only(coop_box)
				_refresh_coop_select()
				return
			_restage_picking = false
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
	var avail := maxf(320.0, LOGICAL_HEIGHT - SCREEN_MARGIN - header)
	lobby_scroll.custom_minimum_size = Vector2(0, minf(lobby_box.get_combined_minimum_size().y, avail))


# 合作选关：每次刷新按当前语言与本机进度重建列表（关卡数少，直接重建）
func _refresh_coop_select() -> void:
	var p = coop_progress
	var notice := coop_notice_key
	if session != null:
		# 大厅内改选：用会话的进度服务；提示"改选后双方需重新准备"
		p = session.progress
		notice = "room.coop.restage_hint"
	status_label.text = Loc.t("room.coop.select_title")
	sub_label.text = Loc.t("room.coop.select_hint")
	coop_notice_label.visible = notice != ""
	coop_notice_label.text = Loc.t(notice) if notice != "" else ""
	coop_touch.clear_items()
	for c in coop_list.get_children():
		coop_list.remove_child(c)
		c.queue_free()
	coop_stage_buttons.clear()
	var options: Array = RemoteSession.CoopClaims.stage_options(p)
	var team: Array = RemoteSession.CoopClaims.local_team(p)
	var fallback := false
	for o in options:
		fallback = fallback or bool((o as Dictionary).get("fallback", false))
	coop_note_label.text = Loc.t("room.coop.rule_local") + (NL + Loc.t("room.coop.fallback_note") if fallback else "")
	if p == null or options.is_empty():
		coop_team_label.text = Loc.t("room.coop.reason.progress_unavailable")
		coop_team_label.add_theme_color_override("font_color", UiStyle.RED)
		return
	if team.is_empty():
		coop_team_label.text = Loc.t("room.coop.reason.team_invalid")
		coop_team_label.add_theme_color_override("font_color", UiStyle.RED)
	else:
		coop_team_label.text = Loc.t("room.coop.your_team", {"team": RemoteSession.CoopClaims.family_names(p, team)})
		coop_team_label.add_theme_color_override("font_color", UiStyle.PLAYER_ACCENT)
	for o in options:
		var d: Dictionary = o
		var sid := str(d["id"])
		var eligible := bool(d["eligible"])
		var state_text := ""
		if eligible:
			state_text = Loc.t("room.coop.stage.cleared" if str(d.get("state", "")) == "cleared" else "room.coop.stage.available")
		else:
			state_text = RemoteSession.CoopClaims.eligibility_text(p, d)
		var b := UiStyle.make_button(str(d["name"]) + NL + state_text, UiStyle.GREEN if eligible else UiStyle.DIM, 28, 110.0)
		b.name = "Stage_" + sid
		b.disabled = not eligible or team.is_empty()
		b.pressed.connect(_on_coop_stage_pressed.bind(sid))
		coop_list.add_child(b)
		coop_stage_buttons[sid] = b
		# 轻点触发 pressed（禁用的条目不触发）；从条目上起滑则滚动列表
		coop_touch.add_item(b)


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
		title_label.text = Loc.t("room.title.coop_story", {"stage": session.get_stage_name()})
	var rs: String = session.get_room_state()
	var my_seat: String = str(session.seat)
	var online: bool = session.is_online()
	var team_mode: bool = session.is_two_vs_two()
	var ids: Array[String] = session.get_display_seat_ids()
	_ensure_seat_rows(ids)
	var votes: Dictionary = session.get_rematch_votes()
	for which in ids:
		_refresh_seat_row(which, rs, votes)

	var my_ready: bool = session.is_my_ready()
	var invite_url: String = session.get_invite_url()
	var waiting: bool = session.is_waiting_state(rs)
	var full: bool = session.is_full_state(rs)
	var draining: bool = session.is_draining()
	draining_label.visible = draining
	# 邀请面板只对房主显示（邀请链接只随房主席位保存）
	invite_panel.visible = waiting and invite_url != "" and not draining and session.is_host_seat(my_seat)
	link_label.text = invite_url
	share_button.visible = bridge != null and bridge.can_share()
	countdown_label.visible = rs == "countdown" or rs == "ready"
	ready_button.visible = full or rs == "ready" or rs == "countdown"
	ready_button.disabled = not online
	ready_button.text = Loc.t("room.cancel_ready" if my_ready else "room.ready")
	coop_panel.visible = coop
	var my_elig: Dictionary = session.get_my_eligibility() if coop else {}
	if coop:
		_refresh_coop_panel(rs, my_elig)
		# 本机不满足前置：不能准备（已准备时仍可取消）
		if not bool(my_elig.get("eligible", false)) and not my_ready:
			ready_button.disabled = true
			ready_button.text = Loc.t("room.coop.ready_blocked")
	rematch_button.visible = rs == "finished"
	var voted := AppSettings.to_bool(votes.get(my_seat, false), false)
	rematch_button.disabled = not online or voted or draining
	rematch_button.text = Loc.t("room.rematch_requested" if voted else "room.rematch")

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
		if coop:
			status = Loc.t("room.state.all_joined")
			sub = Loc.t("room.state.all_joined.wait_others", {"ready": session.count_ready(), "total": total}) if my_ready else Loc.t("room.state.both_joined.tap_ready")
			if not bool(my_elig.get("eligible", false)):
				sub = Loc.t("room.coop.you_blocked")
			elif _friend_blocked():
				sub = Loc.t("room.coop.friend_blocked_host" if session.is_host_seat(my_seat) else "room.coop.friend_blocked")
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
				if team_mode and count > 0:
					var votes_text := Loc.t("room.state.finished.votes", {"votes": count, "total": total})
					sub = votes_text if sub == "" else sub + "\n" + votes_text
			"":
				status = Loc.t("room.state.connecting")
	if not online:
		status = Loc.t("room.state.offline")
		sub = Loc.t("room.state.offline.sub")
	status_label.text = status
	sub_label.text = sub
	_update_countdown()


# 合作大厅面板：关卡名、规则说明、本机 / 队友资格、房主改选
func _refresh_coop_panel(rs: String, my_elig: Dictionary) -> void:
	var lines: Array[String] = []
	var mine := Loc.t("room.coop.you_status", {"status": RemoteSession.CoopClaims.eligibility_text(session.progress, my_elig)})
	if bool(my_elig.get("fallback", false)):
		mine += NL + Loc.t("room.coop.fallback_note")
	lines.append(mine)
	var color := UiStyle.GREEN if bool(my_elig.get("eligible", false)) else UiStyle.RED
	if _friend_blocked():
		lines.append(Loc.t("room.coop.friend_status_no"))
		color = UiStyle.RED
	coop_elig_label.text = NL.join(lines)
	coop_elig_label.add_theme_color_override("font_color", color)
	# 房主改选：房内 set_stage；被拒时另给"离开并重新开房"（需重新邀请）
	var stage_now: String = str(session.stage_id)
	if stage_now != _last_stage:
		_last_stage = stage_now
		_restage_failed = ""
	if _restage_failed != "":
		lines.append(Loc.t("room.coop.restage_failed"))
		coop_elig_label.text = NL.join(lines)
		coop_elig_label.add_theme_color_override("font_color", UiStyle.RED)
	restage_button.visible = _can_restage()
	leave_restage_button.visible = _restage_failed != "" and session.is_host_seat(str(session.seat))


# 房主、开战前（等待 / 已就位）才能改选关卡
func _can_restage() -> bool:
	if session == null or not session.is_coop() or not session.is_host_seat(str(session.seat)):
		return false
	var rs: String = session.get_room_state()
	return session.is_waiting_state(rs) or session.is_full_state(rs)


# 队友（其他真人席位）已上报不满足前置
func _friend_blocked() -> bool:
	for s in session.get_seat_ids():
		# 空位（队友未加入）不算"未满足前置"
		if s != str(session.seat) and AppSettings.to_bool(session.get_seat_info(s).get("joined", false)) \
				and session.seat_eligible_state(s) == "no":
			return true
	return false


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
	if session.is_coop():
		var roster: Array = session.get_seat_roster(which)
		if not roster.is_empty():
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
		status_text = Loc.t("room.seat.wants_rematch" if wants else "room.seat.online")
		status_color = UiStyle.GOLD if wants else UiStyle.MUTED
	elif session.is_coop() and session.seat_eligible_state(which) == "no":
		status_text = Loc.t("room.coop.seat_blocked")
		status_color = UiStyle.RED
	elif AppSettings.to_bool(info.get("ready", false), false):
		status_text = Loc.t("room.seat.ready")
		status_color = UiStyle.GREEN
	status_l.text = status_text
	status_l.add_theme_color_override("font_color", status_color)


# AI 席位行："AI 1（电脑）"、"B 队 · 关卡 AI"（有阵容时附队伍），状态"电脑控制"
func _refresh_bot_row(which: String, name_l: Label, detail_l: Label, status_l: Label) -> void:
	name_l.text = Loc.t("room.seat.label", {"seat": session.seat_label(which), "who": Loc.t("room.coop.seat.ai")})
	name_l.add_theme_color_override("font_color", UiStyle.RIVAL_ACCENT)
	var team_text := Loc.t("room.team." + str(session.get_seat_team(which)))
	var roster: Array = session.get_seat_roster(which)
	detail_l.text = team_text + DOT + session.roster_text(roster) if not roster.is_empty() else Loc.t("room.coop.ai_detail", {"team": team_text})
	status_l.text = Loc.t("room.coop.ai_status")
	status_l.add_theme_color_override("font_color", UiStyle.DIM)


func _update_countdown() -> void:
	if session == null:
		return
	var left: float = session.get_countdown_left()
	countdown_label.text = str(maxi(1, ceili(left))) if left > 0.0 else Loc.t("room.go")


func _result_text() -> String:
	var outcome: String = session.get_outcome()
	if outcome == "":
		return ""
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


func _on_coop_stage_pressed(stage: String) -> void:
	ui_sound.emit("ui_click")
	if session != null:
		# 大厅内改选：交给服务端 set_stage；结果随 RoomState 到达（被拒时 stage_change_rejected）
		_restage_picking = false
		_restage_failed = ""
		session.change_stage(stage)
		refresh()
		return
	coop_stage_chosen.emit(stage)


func _on_coop_back_pressed() -> void:
	ui_sound.emit("ui_click")
	if session != null:
		_restage_picking = false
		refresh()
		return
	mode_select_requested.emit()


func _on_restage_pressed() -> void:
	ui_sound.emit("ui_click")
	_restage_picking = true
	refresh()


func _on_leave_restage_pressed() -> void:
	ui_sound.emit("ui_click")
	restage_requested.emit()


func _on_stage_change_rejected(reason: String) -> void:
	_restage_failed = reason if reason != "" else "rejected"
	refresh()


func _on_recreate_pressed() -> void:
	ui_sound.emit("ui_click")
	recreate_requested.emit(str(session.mode) if session != null else AppSettings.MODE_1V1)


func _on_ready_pressed() -> void:
	ui_sound.emit("ui_click")
	session.set_ready(not session.is_my_ready())


func _on_rematch_pressed() -> void:
	ui_sound.emit("ui_click")
	session.rematch()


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
	copy_result_label.add_theme_color_override("font_color", UiStyle.GREEN if ok else UiStyle.RED)
	_copy_result_left = COPY_RESULT_SECONDS
