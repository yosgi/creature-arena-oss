extends Control

# 关卡列表：每关一张卡片，直接显示 NPC 名字、关卡名、对手队伍头像与名字、建议强度、首通奖励、完成状态与锁定原因。
# 可挑战 / 已通关的关卡点"挑战 / 再次挑战"发 start_stage(stage_id)；锁定关卡按钮禁用并写出需先通过的关卡。
# 头像经 form_icons.gd 按需加载（每帧少量），不一次性解码全部动画。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")

signal start_stage(stage_id: String)
signal back_requested()
signal ui_sound(ui_id: String)

const ICON_SIZE := 72.0
const SILHOUETTE := Color(0.05, 0.07, 0.1, 1.0)

var progress = null
var icons = null
var title_label: Label
var hint_label: Label
var back_button: Button
var scroll: ScrollContainer
var cards: Dictionary = {}     # stage_id -> {npc, stage, status, power, reward, lock, button, team_names: Array[Label]}


func setup(p_progress, p_icons = null) -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UiStyle.BASE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	add_child(margin)
	var col := UiStyle.make_vbox(12)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44)
	col.add_child(title_label)
	hint_label = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(hint_label)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := UiStyle.make_vbox(14)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for sid in progress.stage_ids():
		list.add_child(_make_card(sid))
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 88)
	back_button.name = "Back"
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	refresh()
	_scroll_to_next.call_deferred()


func _process(_delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()


func _make_card(sid: String) -> Control:
	var panel := UiStyle.make_panel()
	panel.name = "Stage_" + sid
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiStyle.make_vbox(8)
	panel.add_child(v)
	var head := UiStyle.make_hbox(10)
	v.add_child(head)
	var npc := UiStyle.make_label("", 32, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	npc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(npc)
	var status := UiStyle.make_label("", 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(status)
	var stage_label := UiStyle.make_label("", 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(stage_label)
	var team_row := UiStyle.make_hbox(8)
	v.add_child(team_row)
	var team_names: Array[Label] = []
	var team_icons: Array[TextureRect] = []
	for fam in progress.content.stage_team(sid):
		var cell := UiStyle.make_vbox(2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(icon)
		icons.request(icon, str(progress.content.form(progress.content.stage1_form(str(fam))).get("sprite_dir", "")))
		icon.set_meta("family", str(fam))
		team_icons.append(icon)
		var name_label := UiStyle.make_label("", 22, UiStyle.WHITE)
		name_label.set_meta("family", str(fam))
		cell.add_child(name_label)
		team_names.append(name_label)
		team_row.add_child(cell)
	var power := UiStyle.make_label("", 24, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(power)
	var reward := UiStyle.make_label("", 24, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(reward)
	var lock := UiStyle.make_label("", 24, UiStyle.RED, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(lock)
	var button := UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 30, 88)
	button.name = "Start"
	button.pressed.connect(_on_start.bind(sid))
	v.add_child(button)
	cards[sid] = {"npc": npc, "status": status, "stage": stage_label, "power": power, "reward": reward, "lock": lock, "button": button, "team_names": team_names, "team_icons": team_icons}
	return panel


func _on_start(sid: String) -> void:
	if progress.stage_state(sid) == "locked":
		return
	ui_sound.emit("ui_click")
	start_stage.emit(sid)


func refresh() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("progress.stages.title")
	hint_label.text = Loc.t("progress.stages.hint")
	back_button.text = Loc.t("progress.back")
	var content = progress.content
	for sid in cards:
		var c: Dictionary = cards[sid]
		var info: Dictionary = progress.stage_info(sid)
		var state: String = str(info["state"])
		(c["npc"] as Label).text = content.npc_name(sid)
		(c["stage"] as Label).text = content.stage_name(sid)
		var status: Label = c["status"]
		status.text = Loc.t("progress.stage.state." + state)
		status.add_theme_color_override("font_color", UiStyle.GREEN if state == "cleared" else (UiStyle.PLAYER_ACCENT if state == "available" else UiStyle.DIM))
		# 未遇见过的进化线不剧透：剪影 + ???（对战中见过或解锁后才显示）
		for l in c["team_names"]:
			var nl: Label = l
			nl.text = progress.family_display_name(str(nl.get_meta("family")))
		for ic in c["team_icons"]:
			var tr: TextureRect = ic
			tr.modulate = Color.WHITE if progress.is_family_known(str(tr.get_meta("family"))) else SILHOUETTE
		(c["power"] as Label).text = Loc.t("progress.stage.power", {"power": int(info["power"])})
		var reward: Label = c["reward"]
		if bool(info["reward_claimed"]):
			reward.text = Loc.t("progress.stage.reward_claimed", {"names": progress.family_list_display(info["reward_families"])})
			reward.add_theme_color_override("font_color", UiStyle.DIM)
		else:
			reward.text = Loc.t("progress.stage.reward", {"names": progress.family_list_display(info["reward_families"])})
			reward.add_theme_color_override("font_color", UiStyle.GREEN)
		var lock: Label = c["lock"]
		var missing: Array = info["missing_requires"]
		lock.visible = state == "locked"
		if state == "locked":
			var names: Array[String] = []
			for req in missing:
				names.append(content.npc_name(str(req)))
			lock.text = Loc.t("progress.stage.locked_reason", {"stages": Loc.t("progress.list_sep").join(names)})
		var button: Button = c["button"]
		button.disabled = state == "locked"
		button.text = Loc.t("progress.stage.button." + state)


# 打开时滚到第一个可挑战的关卡（等容器完成布局后按卡片在列表中的位置设置滚动）
func _scroll_to_next() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	for sid in cards:
		if progress.stage_state(sid) == "available":
			var panel: Control = ((cards[sid] as Dictionary)["button"] as Control).get_parent().get_parent()
			scroll.scroll_vertical = maxi(0, int(panel.position.y) - 8)
			return


func _on_locale_changed(_locale: String) -> void:
	refresh()
