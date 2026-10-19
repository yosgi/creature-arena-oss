extends Control

# 主菜单：SOLO PRACTICE 与 PLAY WITH A FRIEND 两个同等大小的入口。

const UiStyle := preload("res://scripts/app/ui_style.gd")

signal solo_requested()
signal friend_requested()

var solo_button: Button
var friend_button: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UiStyle.make_screen_column(self, 28)
	var title := UiStyle.make_label("CREATURE ARENA", 64, UiStyle.WHITE)
	col.add_child(title)
	col.add_child(UiStyle.make_label("COMMAND YOUR TEAM WITH CARDS", 28, UiStyle.MUTED))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 60)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	solo_button = _entry(col, "SOLO PRACTICE", "BATTLE THE AI ON THIS DEVICE", UiStyle.PLAYER_ACCENT)
	solo_button.pressed.connect(func() -> void: solo_requested.emit())
	friend_button = _entry(col, "PLAY WITH A FRIEND", "CREATE A ROOM AND SHARE THE LINK", UiStyle.RIVAL_ACCENT)
	friend_button.pressed.connect(func() -> void: friend_requested.emit())


func _entry(col: VBoxContainer, title: String, hint: String, accent: Color) -> Button:
	# 两个入口完全同尺寸；标题大字、说明小字，标签不拦截点击
	var b := UiStyle.make_button("", accent, 40, 176.0)
	b.name = title.replace(" ", "")
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(center)
	var v := UiStyle.make_vbox(8)
	center.add_child(v)
	for pair in [[title, 42, UiStyle.WHITE], [hint, 26, accent]]:
		var l := UiStyle.make_label(str(pair[0]), int(pair[1]), pair[2])
		# CenterContainer 内按内容宽度排版，不自动换行
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		v.add_child(l)
	col.add_child(b)
	return b
