extends Control

# 双人房间页：连接中（创建 / 加入 / 重连）、大厅（房间状态、双方席位与准备、邀请链接复制 / 分享、
# READY 切换、倒计时、LEAVE）与错误页（链接失效、房间已满、房间关闭、版本不匹配、网络断开）。
# 用法：先 setup(session, bridge) 再加入场景树。session 为 remote_session.gd。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")

signal menu_requested()

const COPY_RESULT_SECONDS := 4.0

var session = null
var bridge = null

var title_label: Label
var status_label: Label
var sub_label: Label
var busy_box: VBoxContainer
var lobby_box: VBoxContainer
var error_box: VBoxContainer
var seat_rows: Dictionary = {}      # seat -> {name: Label, status: Label}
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
var menu_button: Button

var _copy_result_left := 0.0


func setup(p_session, p_bridge) -> void:
	session = p_session
	bridge = p_bridge


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if session != null:
		session.phase_changed.connect(_on_session_changed)
		session.room_changed.connect(_on_session_changed)
	if bridge != null:
		bridge.copy_finished.connect(_on_copy_finished)
		bridge.share_finished.connect(_on_share_finished)
	refresh()


func _process(delta: float) -> void:
	if _copy_result_left > 0.0:
		_copy_result_left -= delta
		if _copy_result_left <= 0.0:
			copy_result_label.text = " "
	if session != null and session.get_room_state() == "countdown":
		_update_countdown()


# ---------------------------------------------------------------- 构建

func _build() -> void:
	var col := UiStyle.make_screen_column(self, 22)
	title_label = UiStyle.make_label("PLAY WITH A FRIEND", 36, UiStyle.MUTED)
	col.add_child(title_label)
	status_label = UiStyle.make_label("", 46, UiStyle.WHITE)
	col.add_child(status_label)
	sub_label = UiStyle.make_label("", 28, UiStyle.MUTED)
	col.add_child(sub_label)

	busy_box = UiStyle.make_vbox(22)
	col.add_child(busy_box)
	cancel_button = UiStyle.make_button("CANCEL", UiStyle.DIM)
	cancel_button.pressed.connect(_on_leave_pressed)
	busy_box.add_child(cancel_button)

	lobby_box = UiStyle.make_vbox(22)
	col.add_child(lobby_box)
	var seats_panel := UiStyle.make_panel()
	lobby_box.add_child(seats_panel)
	var seats_col := UiStyle.make_vbox(14)
	seats_panel.add_child(seats_col)
	for which in ["host", "guest"]:
		var row := UiStyle.make_hbox(12)
		var name_l := UiStyle.make_label("", 30, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var status_l := UiStyle.make_label("", 30, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		status_l.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(name_l)
		row.add_child(status_l)
		seats_col.add_child(row)
		seat_rows[which] = {"name": name_l, "status": status_l}

	invite_panel = UiStyle.make_panel()
	lobby_box.add_child(invite_panel)
	var invite_col := UiStyle.make_vbox(14)
	invite_panel.add_child(invite_col)
	invite_col.add_child(UiStyle.make_label("INVITE LINK", 26, UiStyle.DIM))
	link_label = UiStyle.make_label("", 24, UiStyle.LINK_ACCENT)
	# 链接没有空格，允许任意位置折行
	link_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	invite_col.add_child(link_label)
	var link_buttons := UiStyle.make_hbox(16)
	invite_col.add_child(link_buttons)
	copy_button = UiStyle.make_button("COPY LINK", UiStyle.LINK_ACCENT, 32, 100.0)
	copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_button.pressed.connect(_on_copy_pressed)
	link_buttons.add_child(copy_button)
	share_button = UiStyle.make_button("SHARE", UiStyle.LINK_ACCENT, 32, 100.0)
	share_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	share_button.pressed.connect(_on_share_pressed)
	link_buttons.add_child(share_button)
	copy_result_label = UiStyle.make_label(" ", 26, UiStyle.GREEN)
	invite_col.add_child(copy_result_label)

	countdown_label = UiStyle.make_label("", 120, UiStyle.GOLD)
	lobby_box.add_child(countdown_label)
	ready_button = UiStyle.make_button("READY", UiStyle.GREEN, 40)
	ready_button.pressed.connect(_on_ready_pressed)
	lobby_box.add_child(ready_button)
	rematch_button = UiStyle.make_button("REMATCH", UiStyle.PLAYER_ACCENT, 40)
	rematch_button.pressed.connect(_on_rematch_pressed)
	lobby_box.add_child(rematch_button)
	leave_button = UiStyle.make_button("LEAVE", UiStyle.RED, 36)
	leave_button.pressed.connect(_on_leave_pressed)
	lobby_box.add_child(leave_button)

	error_box = UiStyle.make_vbox(26)
	col.add_child(error_box)
	error_title_label = UiStyle.make_label("", 52, UiStyle.RED)
	error_box.add_child(error_title_label)
	error_message_label = UiStyle.make_label("", 30, UiStyle.MUTED)
	error_box.add_child(error_message_label)
	menu_button = UiStyle.make_button("BACK TO MENU", UiStyle.PLAYER_ACCENT, 38)
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	error_box.add_child(menu_button)


# ---------------------------------------------------------------- 刷新

func refresh() -> void:
	if status_label == null or session == null:
		return
	var phase: String = str(session.phase)
	busy_box.visible = phase == "connecting" or phase == "idle"
	lobby_box.visible = phase == "lobby" or phase == "battle"
	error_box.visible = phase == "error"
	match phase:
		"error":
			_refresh_error()
		"lobby", "battle":
			_refresh_lobby()
		_:
			title_label.visible = true
			status_label.text = "%s..." % str(session.busy_text)
			sub_label.text = "PLEASE WAIT"


func _refresh_error() -> void:
	var info := AppErrors.describe(str(session.error_code))
	title_label.visible = false
	status_label.text = ""
	sub_label.text = ""
	error_title_label.text = str(info["title"])
	error_message_label.text = str(info["message"])


func _refresh_lobby() -> void:
	title_label.visible = true
	var rs: String = session.get_room_state()
	var my_seat: String = str(session.seat)
	var online: bool = session.is_online()
	for which in ["host", "guest"]:
		var row: Dictionary = seat_rows[which]
		var info: Dictionary = session.get_seat_info(which)
		var name_l: Label = row["name"]
		var status_l: Label = row["status"]
		name_l.text = "%s  %s" % ["HOST" if which == "host" else "GUEST", "(YOU)" if which == my_seat else "(FRIEND)"]
		name_l.add_theme_color_override("font_color", UiStyle.PLAYER_ACCENT if which == my_seat else UiStyle.RIVAL_ACCENT)
		var status_text := "NOT READY"
		var status_color := UiStyle.MUTED
		if not bool(info.get("joined", false)):
			status_text = "EMPTY"
			status_color = UiStyle.DIM
		elif not bool(info.get("connected", false)):
			status_text = "OFFLINE"
			status_color = UiStyle.RED
		elif bool(info.get("ready", false)):
			status_text = "READY"
			status_color = UiStyle.GREEN
		status_l.text = status_text
		status_l.add_theme_color_override("font_color", status_color)

	var my_ready: bool = session.is_my_ready()
	var invite_url: String = session.get_invite_url()
	var lobby_open := rs == "waiting_for_guest" or rs == "both_joined"
	invite_panel.visible = lobby_open and invite_url != ""
	link_label.text = invite_url
	share_button.visible = bridge != null and bridge.can_share()
	countdown_label.visible = rs == "countdown" or rs == "ready"
	ready_button.visible = rs == "both_joined" or rs == "ready" or rs == "countdown"
	ready_button.disabled = not online
	ready_button.text = "CANCEL READY" if my_ready else "READY"
	rematch_button.visible = rs == "finished"
	var votes: Dictionary = session.room.get("rematch", {}) if session.room.get("rematch", {}) is Dictionary else {}
	var voted := bool(votes.get(my_seat, false))
	rematch_button.disabled = not online or voted
	rematch_button.text = "REMATCH REQUESTED" if voted else "REMATCH"

	var status := ""
	var sub := ""
	match rs:
		"waiting_for_guest":
			status = "WAITING FOR YOUR FRIEND"
			if my_seat == "host":
				sub = "SEND THEM THE INVITE LINK" if invite_url != "" else "INVITE LINK IS NOT SHOWN AFTER A RELOAD. LEAVE AND CREATE A NEW ROOM TO GET A LINK."
			else:
				sub = "WAITING FOR THE HOST"
		"both_joined":
			status = "BOTH PLAYERS ARE HERE"
			sub = "WAITING FOR YOUR FRIEND TO GET READY" if my_ready else "TAP READY WHEN YOU ARE SET"
		"ready", "countdown":
			status = "GET READY!"
			sub = "THE MATCH IS ABOUT TO START"
		"playing":
			status = "MATCH IN PROGRESS"
			sub = "SYNCING BATTLE..."
		"finished":
			status = "MATCH FINISHED"
			sub = _result_text()
		"":
			status = "CONNECTING..."
	if not online:
		status = "RECONNECTING..."
		sub = "HOLD ON, TRYING TO GET YOU BACK IN"
	status_label.text = status
	sub_label.text = sub
	_update_countdown()


func _update_countdown() -> void:
	var left: float = session.get_countdown_left()
	countdown_label.text = str(maxi(1, ceili(left))) if left > 0.0 else "GO"


func _result_text() -> String:
	var result: Dictionary = session.get_result()
	if result.is_empty():
		return ""
	var winner_seat: String = str(result.get("winner_seat", ""))
	var reason: String = str(result.get("reason", "")).to_upper().replace("_", " ")
	var head := "DRAW"
	if winner_seat == str(session.seat):
		head = "YOU WON"
	elif winner_seat != "":
		head = "YOU LOST"
	return "%s (%s)" % [head, reason] if reason != "" else head


# ---------------------------------------------------------------- 输入

func _on_session_changed(_arg = null) -> void:
	refresh()


func _on_ready_pressed() -> void:
	session.set_ready(not session.is_my_ready())


func _on_rematch_pressed() -> void:
	session.rematch()


func _on_leave_pressed() -> void:
	session.leave()


func _on_copy_pressed() -> void:
	var url: String = session.get_invite_url()
	if url == "" or bridge == null:
		return
	bridge.copy_to_clipboard(url)


func _on_share_pressed() -> void:
	var url: String = session.get_invite_url()
	if url == "" or bridge == null:
		return
	bridge.share_link("CREATURE ARENA", url)


func _on_copy_finished(ok: bool) -> void:
	_show_copy_result("LINK COPIED" if ok else "COPY FAILED. SHARE THE LINK SHOWN ABOVE.", ok)


func _on_share_finished(ok: bool) -> void:
	_show_copy_result("LINK SHARED" if ok else "SHARE CANCELLED", ok)


func _show_copy_result(text: String, ok: bool) -> void:
	if copy_result_label == null:
		return
	copy_result_label.text = text
	copy_result_label.add_theme_color_override("font_color", UiStyle.GREEN if ok else UiStyle.RED)
	_copy_result_left = COPY_RESULT_SECONDS
