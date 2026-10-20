extends Control

# 关卡列表：每关一张卡片，直接显示 NPC 名字、关卡名、对手队伍头像与名字、建议强度、首通奖励、完成状态与锁定原因。
# 可挑战 / 已通关的关卡点"挑战 / 再次挑战"发 start_stage(stage_id)；锁定关卡按钮禁用并写出需先通过的关卡。
# 头像经 form_icons.gd 按需加载（每帧少量），不一次性解码全部动画。
# 列表手势：scripts/ui_kit/touch_list.gd（从卡片任意位置起滑都滚动列表，只有短点"挑战"按钮才开战）。
# 首通奖励：旧内容显示解锁的进化线；v5 内容（first_clear_reward.egg_mark）显示孵蛋印记。
# v5 进度服务提供 egg_marks() / daily_challenges() 时：标题下显示当前孵蛋印记 x/3，列表顶部显示"每日挑战"
#（未开放时写明开放条件；开放后 3 张挑战卡，挑战发 start_stage(<daily 源 id>)，换日时间按本地时间显示）。

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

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
var touch = null
var marks_label: Label
var daily_box: VBoxContainer = null
var daily_title: Label
var daily_info: Label
var daily_reset: Label
var daily_cards: Array = []    # [{panel, button, id}]
var _daily_ids: Array = []
var _clock_acc := 0.0
var _clock_ticks := 0
var cards: Dictionary = {}     # stage_id -> {npc, stage, status, power, reward, lock, button, team_names: Array[Label]}


# focus："next" 打开时滚到第一个可挑战的剧情关卡；"daily" 停在列表顶部的每日挑战区
var focus := "next"


func setup(p_progress, p_icons = null, p_focus: String = "next") -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()
	focus = p_focus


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
	marks_label = UiStyle.make_label("", 26, UiStyle.GOLD)
	marks_label.name = "Marks"
	marks_label.visible = progress.has_method("egg_marks")
	col.add_child(marks_label)
	scroll = ScrollContainer.new()
	scroll.name = "StageScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	touch = TouchList.attach(scroll)
	touch.item_rejected.connect(func(_item: Control) -> void: ui_sound.emit("card_reject"))
	var list := UiStyle.make_vbox(14)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	if progress.has_method("daily_challenges") and progress.has_method("daily_unlocked"):
		daily_box = UiStyle.make_vbox(10)
		daily_box.name = "Daily"
		daily_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(daily_box)
		daily_title = UiStyle.make_label("", 32, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
		daily_box.add_child(daily_title)
		daily_info = UiStyle.make_label("", 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
		daily_box.add_child(daily_info)
		daily_reset = UiStyle.make_label("", 22, UiStyle.DIM, HORIZONTAL_ALIGNMENT_LEFT)
		daily_box.add_child(daily_reset)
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


func _process(delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()
	# 每日挑战：每秒检查换日，倒计时文字每 30 秒更新
	if daily_box != null:
		_clock_acc += delta
		if _clock_acc >= 1.0:
			_clock_acc = 0.0
			_clock_ticks += 1
			if progress.daily_unlocked() and _daily_ids != _current_daily_ids():
				refresh()
			elif _clock_ticks % 30 == 0:
				_refresh_daily_reset()


# 返回 / Esc
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		back_requested.emit()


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
	touch.add_item(button)
	TouchList.enable_keyboard_focus(button)
	cards[sid] = {"npc": npc, "status": status, "stage": stage_label, "power": power, "reward": reward, "lock": lock, "button": button, "team_names": team_names, "team_icons": team_icons}
	return panel


# ---------------------------------------------------------------- 每日挑战

func _current_daily_ids() -> Array:
	var out: Array = []
	for ch in progress.daily_challenges():
		out.append(str((ch as Dictionary).get("id", "")))
	return out


func _refresh_daily() -> void:
	if daily_box == null:
		return
	daily_title.text = Loc.t("progress.daily.title")
	for c in daily_cards:
		var d: Dictionary = c
		touch.remove_item(d["button"])
		(d["panel"] as Control).queue_free()
		daily_box.remove_child(d["panel"])
	daily_cards.clear()
	_daily_ids.clear()
	if not progress.daily_unlocked():
		var gate: String = str(progress.content.daily_unlock_stage) if "daily_unlock_stage" in progress.content else ""
		daily_info.text = Loc.t("progress.daily.locked", {"stage": progress.content.stage_name(gate) if gate != "" else ""})
		daily_reset.visible = false
		return
	daily_info.text = Loc.t("progress.daily.hint")
	daily_reset.visible = progress.has_method("daily_reset_unix") and progress.has_method("now_floor")
	_refresh_daily_reset()
	for raw in progress.daily_challenges():
		var ch: Dictionary = raw
		_daily_ids.append(str(ch.get("id", "")))
		daily_box.add_child(_make_daily_card(ch))


func _refresh_daily_reset() -> void:
	if daily_reset == null or not daily_reset.visible:
		return
	var reset_unix: int = int(progress.daily_reset_unix())
	daily_reset.text = Loc.t("progress.daily.reset", {"local": EggUi.local_clock(reset_unix), "left": EggUi.duration_text(reset_unix - int(progress.now_floor()))})


func _make_daily_card(ch: Dictionary) -> Control:
	var id: String = str(ch.get("id", ""))
	var claimed := bool(ch.get("claimed", false))
	var panel := UiStyle.make_panel()
	panel.name = "Daily_%d" % int(ch.get("slot", daily_cards.size()))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiStyle.make_vbox(8)
	panel.add_child(v)
	var band: String = str(ch.get("band", ""))
	var band_text := Loc.t("progress.daily.band." + band) if band != "" and Loc.has_key("progress.daily.band." + band) else ""
	v.add_child(UiStyle.make_label(Loc.t("progress.daily.card_title", {"band": band_text, "name": Loc.t(str(ch.get("name_key", "")))}), 30, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UiStyle.make_label(Loc.t("progress.daily.enemy", {"npc": Loc.t(str(ch.get("npc_name_key", ""))), "names": progress.family_list_display(ch.get("team", []))}), 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UiStyle.make_label(Loc.t("progress.stage.power", {"power": int(ch.get("power", 1))}), 24, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	var terrain: String = str(ch.get("terrain", ""))
	var terrain_text := Loc.t("progress.daily.terrain_none")
	if terrain != "" and terrain != "neutral" and Loc.has_key("terrain." + terrain):
		terrain_text = Loc.t("progress.daily.terrain", {"terrain": Loc.terrain_name(terrain)})
	v.add_child(UiStyle.make_label(terrain_text, 22, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UiStyle.make_label(Loc.t("progress.daily.claimed" if claimed else "progress.daily.reward"), 24, UiStyle.DIM if claimed else UiStyle.GREEN, HORIZONTAL_ALIGNMENT_LEFT))
	var button := UiStyle.make_button(Loc.t("progress.daily.button_again" if claimed else "progress.daily.button"), UiStyle.GOLD, 30, 88)
	button.name = "Start"
	button.pressed.connect(_on_start_daily.bind(id))
	v.add_child(button)
	touch.add_item(button)
	TouchList.enable_keyboard_focus(button)
	daily_cards.append({"panel": panel, "button": button, "id": id})
	return panel


func _on_start_daily(id: String) -> void:
	ui_sound.emit("ui_click")
	start_stage.emit(id)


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
	if marks_label.visible:
		marks_label.text = Loc.t("progress.egg.marks", {"marks": int(progress.egg_marks())})
	_refresh_daily()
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
		var mark := _egg_mark(sid, info)
		if (info["reward_families"] as Array).is_empty() and mark > 0:
			var claimed := bool(info["reward_claimed"])
			reward.text = _mark_text(claimed, mark)
			reward.add_theme_color_override("font_color", UiStyle.DIM if claimed else UiStyle.GREEN)
		elif bool(info["reward_claimed"]):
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


# 首通印记文案：优先用进度方的 progress.stage.reward_mark*，缺失时用图鉴自带文案
static func _mark_text(claimed: bool, mark: int) -> String:
	var key := "progress.stage.reward_mark_claimed" if claimed else "progress.stage.reward_mark"
	if Loc.has_key(key):
		return Loc.t(key, {"count": mark})
	return Loc.t("pokedex.stage.reward_mark_claimed") if claimed else Loc.t("pokedex.stage.reward_mark", {"count": mark})


# 首通孵蛋印记数：优先用进度服务给的 stage_info.egg_mark，否则读关卡数据 first_clear_reward.egg_mark
func _egg_mark(sid: String, info: Dictionary) -> int:
	if info.has("egg_mark"):
		return int(info["egg_mark"])
	var reward: Variant = progress.content.stage(sid).get("first_clear_reward", {})
	if reward is Dictionary:
		return int((reward as Dictionary).get("egg_mark", 0))
	return 0


# 打开时滚到第一个可挑战的关卡（等容器完成布局后按卡片在列表中的位置设置滚动）
func _scroll_to_next() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree() or focus == "daily":
		return
	for sid in cards:
		if progress.stage_state(sid) == "available":
			var panel: Control = ((cards[sid] as Dictionary)["button"] as Control).get_parent().get_parent()
			scroll.scroll_vertical = maxi(0, int(panel.position.y) - 8)
			return


func _on_locale_changed(_locale: String) -> void:
	refresh()
