extends Control

# 主菜单：单人（solo_requested → app_main.show_solo_hub：单人中心，随机 AI 挑战（简单 / 普通 / 困难）/ 孵蛋 / 图鉴 / 练习；
# 单人中心缺失时回退到立即练习）与好友对战（friend_requested → 模式选择页 1v1 / 2v2 / 双人合作挑战 → 建房）两个同等大小的入口，
# 下方设置入口。
# 本机有未过期的房间恢复票据时显示"回到房间"（resume_requested）：不在启动时自动恢复，
# 以免新开标签页把正在对战的旧标签页顶下线。编队在单人中心内完成（受解锁限制）。
# 合作结算补领提示（set_coop_notice，app_main 启动补领后设置）：入口下方一行小字，无提示时隐藏。
# 文案经 Loc，语言切换后即时刷新；按钮点击发 ui_sound("ui_click")，由 app_main 接到播放层。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal solo_requested()
signal friend_requested()
signal resume_requested()
signal settings_requested()
signal ui_sound(ui_id: String)

var solo_button: Button
var friend_button: Button
var resume_button: Button
var settings_button: Button
var title_label: Label
var subtitle_label: Label
var coop_notice_label: Label
var _coop_notice_key := ""
var _coop_notice_params: Dictionary = {}
var _entry_labels: Dictionary = {}   # Button -> [title Label, hint Label, title key, hint key]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UiStyle.make_screen_column(self, 28)
	title_label = UiStyle.make_label("", 64, UiStyle.WHITE)
	col.add_child(title_label)
	subtitle_label = UiStyle.make_label("", 28, UiStyle.MUTED)
	col.add_child(subtitle_label)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 60)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	solo_button = _entry(col, "SoloPractice", "menu.solo", "menu.solo.hint", UiStyle.PLAYER_ACCENT)
	solo_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		solo_requested.emit())
	friend_button = _entry(col, "PlayWithAFriend", "menu.friend", "menu.friend.hint", UiStyle.RIVAL_ACCENT)
	friend_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		friend_requested.emit())
	resume_button = _entry(col, "ResumeRoom", "menu.resume", "menu.resume.hint", UiStyle.LINK_ACCENT)
	resume_button.visible = false
	resume_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		resume_requested.emit())
	coop_notice_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	coop_notice_label.name = "CoopNotice"
	coop_notice_label.visible = false
	col.add_child(coop_notice_label)
	settings_button = UiStyle.make_button("", UiStyle.DIM, 32, 96.0)
	settings_button.name = "Settings"
	settings_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		settings_requested.emit())
	col.add_child(settings_button)
	refresh_texts()


func set_resume_available(on: bool) -> void:
	if resume_button != null:
		resume_button.visible = on


# key 为 "" 时隐藏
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
	coop_notice_label.visible = _coop_notice_key != ""
	coop_notice_label.text = Loc.t(_coop_notice_key, _coop_notice_params) if _coop_notice_key != "" else ""


func _on_locale_changed(_locale: String) -> void:
	refresh_texts()


func _entry(col: VBoxContainer, node_name: String, title_key: String, hint_key: String, accent: Color) -> Button:
	# 两个入口完全同尺寸；标题大字、说明小字，标签不拦截点击
	var b := UiStyle.make_button("", accent, 40, 176.0)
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
		# CenterContainer 内按内容宽度排版，不自动换行
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		v.add_child(l)
		labels.append(l)
	_entry_labels[b] = [labels[0], labels[1], title_key, hint_key]
	col.add_child(b)
	return b
