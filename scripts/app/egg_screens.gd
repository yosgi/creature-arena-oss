extends Control

# Egg page: egg progress and a bag with up to 9 unhatched eggs; any more wait in a queue.
# Hatching takes two steps, select and then hatch, so scrolling cannot trigger it. The reveal plays only after the save was
# written. Unhatched eggs never tell which creature is inside.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")
const EggReveal := preload("res://scripts/app/egg_reveal.gd")

signal back_requested()
signal ui_sound(ui_id: String)
signal team_requested()
signal dex_requested(form_id: String)
signal challenge_requested()

const COLUMNS := 3
const NEWLINE := "\n"
const CELL_SIZE := Vector2(200, 214)

var progress = null
var icons = null
var title_label: Label
var marks_label: Label
var marks_hint: Label
var counted_label: Label
var pity_label: Label
var memorial_label: Label
var inc_panel: PanelContainer
var inc_icon = null                 # EggUi.EggIcon
var inc_title: Label
var inc_detail: Label
var inc_time: Label
var hatch_button: Button
var bag_title: Label
var bag_hint: Label
var bag_more: Label
var bag_empty: Label
var empty_illustration = null
var next_button: Button
var scroll: ScrollContainer
var grid: GridContainer
var touch = null
var place_button: Button
var back_button: Button
var status_label: Label
var clock_note: Label
var cells: Dictionary = {}          # egg_id -> {panel, icon, tier, stars, time}
var selected := ""
var reveal: Control = null
var _acc := 0.0
var _last_ready := false


func setup(p_progress, p_icons = null) -> void:
	progress = p_progress
	icons = p_icons if p_icons != null else FormIcons.new()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _ready() -> void:
	name = "Eggs"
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
	UiStyle.center_content(self, margin)
	var col := UiStyle.make_vbox(10)
	margin.add_child(col)
	title_label = UiStyle.make_label("", 44)
	col.add_child(title_label)
	# Marks and the guarantee counter.
	var marks_panel := UiStyle.make_panel()
	marks_panel.name = "Marks"
	col.add_child(marks_panel)
	var mv := UiStyle.make_vbox(4)
	marks_panel.add_child(mv)
	marks_label = UiStyle.make_label("", 34, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	mv.add_child(marks_label)
	marks_hint = UiStyle.make_label("", 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	mv.add_child(marks_hint)
	counted_label = UiStyle.make_label("", 22, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	counted_label.name = "Counted"
	mv.add_child(counted_label)
	pity_label = UiStyle.make_label("", 24, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	pity_label.name = "Pity"
	mv.add_child(pity_label)
	memorial_label = UiStyle.make_label("", 22, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	mv.add_child(memorial_label)
	# Incubator.
	inc_panel = UiStyle.make_panel()
	inc_panel.name = "Incubator"
	col.add_child(inc_panel)
	var ih := UiStyle.make_hbox(16)
	inc_panel.add_child(ih)
	inc_icon = EggUi.EggIcon.new("common", Vector2(120, 150))
	ih.add_child(inc_icon)
	var iv := UiStyle.make_vbox(4)
	iv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ih.add_child(iv)
	inc_title = UiStyle.make_label("", 30, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	iv.add_child(inc_title)
	inc_detail = UiStyle.make_label("", 24, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	iv.add_child(inc_detail)
	inc_time = UiStyle.make_label("", 30, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	inc_time.name = "Remaining"
	iv.add_child(inc_time)
	hatch_button = UiStyle.make_button("", UiStyle.GREEN, 30, 84)
	hatch_button.name = "Hatch"
	hatch_button.pressed.connect(hatch_current)
	iv.add_child(hatch_button)
	# Kept for saves with a running incubator. Eggs are hatched straight from the bag.
	inc_panel.visible = false
	# Bag.
	bag_title = UiStyle.make_label("", 30, UiStyle.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(bag_title)
	bag_hint = UiStyle.make_label("", 22, UiStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(bag_hint)
	scroll = ScrollContainer.new()
	scroll.name = "BagScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	touch = TouchList.attach(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(center)
	grid = GridContainer.new()
	grid.name = "Bag"
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(grid)
	UiStyle.fit_columns(self, scroll, grid, CELL_SIZE.x, COLUMNS)
	empty_illustration = EggUi.EggIcon.new("common", Vector2(150, 172))
	empty_illustration.name = "EmptyEgg"
	empty_illustration.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	empty_illustration.dim = 1.0
	col.add_child(empty_illustration)
	bag_empty = UiStyle.make_label("", 24, UiStyle.MUTED)
	col.add_child(bag_empty)
	next_button = UiStyle.make_button("", UiStyle.PLAYER_ACCENT, 28, 80)
	next_button.name = "Next"
	next_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		challenge_requested.emit())
	col.add_child(next_button)
	bag_more = UiStyle.make_label("", 22, UiStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	bag_more.name = "BagMore"
	col.add_child(bag_more)
	status_label = UiStyle.make_label("", 22, UiStyle.RED, HORIZONTAL_ALIGNMENT_LEFT)
	status_label.name = "Status"
	col.add_child(status_label)
	var row := UiStyle.make_hbox(12)
	col.add_child(row)
	place_button = UiStyle.make_button("", UiStyle.GOLD, 28, 84)
	place_button.name = "Place"
	place_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place_button.pressed.connect(place_selected)
	row.add_child(place_button)
	back_button = UiStyle.make_button("", UiStyle.DIM, 28, 84)
	back_button.name = "Back"
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	row.add_child(back_button)
	clock_note = UiStyle.make_label("", 20, UiStyle.DIM, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(clock_note)
	clock_note.visible = false
	refresh()


func _process(delta: float) -> void:
	if icons != null and icons.pending() > 0:
		icons.pump()
	if progress != null and progress.has_method("poll"):
		progress.poll(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree() and reveal == null:
		get_viewport().set_input_as_handled()
		back_requested.emit()


# --- Texts ---

func refresh() -> void:
	if title_label == null:
		return
	var sum: Dictionary = progress.egg_summary()
	var marks: int = int(sum["marks"])
	title_label.text = Loc.t("progress.egg.title")
	marks_label.text = Loc.t("progress.egg.marks", {"marks": marks}) + "  " + "●".repeat(marks) + "○".repeat(3 - marks)
	marks_hint.text = Loc.t("progress.egg.marks_hint", {"left": 3 - marks})
	counted_label.text = _counted_text()
	counted_label.visible = counted_label.text != ""
	var pity: int = int(sum["pity_remaining"])
	pity_label.text = Loc.t("progress.egg.pity", {"count": pity}) if pity > 0 else Loc.t("progress.egg.pity_done")
	memorial_label.text = Loc.t("progress.egg.memorials", {"count": int(sum["memorials"])})
	memorial_label.visible = int(sum["memorials"]) > 0
	_rebuild_bag()
	place_button.text = Loc.t("progress.egg.hatch")
	back_button.text = Loc.t("progress.back")
	clock_note.text = Loc.t("progress.egg.clock_note")


# Difficulties of the wins counted so far, "" for none.
func _counted_text() -> String:
	var names: Array[String] = []
	for q in progress.pending_win_quality():
		var dname := ""
		for d in progress.pve_difficulties():
			if int(progress.quality_of(str(d))) == int(q):
				var key := "progress.difficulty." + str(d)
				dname = Loc.t(key) if Loc.has_key(key) else str(d)
		names.append(dname if dname != "" else "+%d" % int(q))
	if names.is_empty():
		return ""
	return Loc.t("progress.egg.counted", {"list": Loc.t("progress.hub.sep").join(names)})


func _refresh_incubator(_sum: Dictionary) -> void:
	var inc: Dictionary = progress.incubator()
	_last_ready = bool(inc.get("ready", false))
	hatch_button.text = Loc.t("progress.egg.hatch")
	if inc.is_empty():
		inc_icon.visible = false
		inc_title.text = Loc.t("progress.egg.incubator")
		var has_any: bool = int(progress.bag()["total"]) > 0
		inc_detail.text = Loc.t("progress.egg.incubator_empty" if has_any else "progress.egg.incubator_none")
		inc_time.text = ""
		inc_time.visible = false
		hatch_button.visible = false
		return
	var tier: String = str(inc["tier"])
	inc_icon.visible = true
	inc_icon.set_tier(tier)
	inc_title.text = EggUi.egg_label(tier)
	inc_title.add_theme_color_override("font_color", EggUi.tier_color(tier))
	inc_detail.text = Loc.t("progress.egg.incubator") + Loc.t("progress.hub.sep") + Loc.t("progress.egg.duration", {"time": EggUi.duration_text(int(inc["duration_sec"]))})
	inc_time.visible = true
	hatch_button.visible = true
	_refresh_incubator_time(inc)


func _refresh_incubator_time(inc: Dictionary) -> void:
	if inc.is_empty():
		return
	var ready: bool = bool(inc.get("ready", false))
	hatch_button.disabled = not ready
	if ready:
		inc_time.text = Loc.t("progress.egg.ready")
		inc_time.add_theme_color_override("font_color", UiStyle.GREEN)
	else:
		var ready_at: int = int(progress.now_floor()) + int(inc["remaining_sec"])
		inc_time.text = Loc.t("progress.egg.remaining", {"time": EggUi.duration_text(int(inc["remaining_sec"]))}) + NEWLINE + Loc.t("progress.egg.ready_at", {"time": EggUi.local_datetime(ready_at)})
		inc_time.add_theme_color_override("font_color", UiStyle.GOLD)


func _rebuild_bag() -> void:
	var bag: Dictionary = progress.bag()
	var visible_eggs: Array = bag["visible"]
	touch.clear_items()
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	cells.clear()
	var ids: Array = []
	for e in visible_eggs:
		ids.append(str((e as Dictionary)["egg_id"]))
	if not ids.has(selected):
		selected = ""
	for e in visible_eggs:
		grid.add_child(_make_cell(e))
	bag_title.text = Loc.t("progress.egg.bag", {"count": int(bag["total"])})
	bag_hint.text = Loc.t("progress.egg.select_hint")
	bag_hint.visible = not visible_eggs.is_empty()
	scroll.visible = not visible_eggs.is_empty()
	bag_more.text = Loc.t("progress.egg.bag_more", {"count": int(bag["hidden"])})
	bag_more.visible = int(bag["hidden"]) > 0
	var empty: bool = visible_eggs.is_empty()
	empty_illustration.visible = empty
	bag_empty.visible = empty
	bag_empty.text = Loc.t("progress.egg.bag_empty")
	next_button.visible = empty and progress.can_play_pve()
	next_button.text = Loc.t("progress.egg.go_challenge")
	_refresh_place_button()


func _make_cell(e: Dictionary) -> Control:
	var eid: String = str(e["egg_id"])
	var tier: String = str(e["tier"])
	var panel := UiStyle.make_panel()
	panel.name = "Egg_%d" % int(e.get("seq", cells.size()))
	panel.custom_minimum_size = CELL_SIZE
	_style_cell(panel, tier, eid == selected)
	var v := UiStyle.make_vbox(2)
	panel.add_child(v)
	var icon = EggUi.EggIcon.new(tier, Vector2(90, 100))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.selected = eid == selected
	v.add_child(icon)
	var tl := UiStyle.make_label(Loc.t("progress.egg.name", {"tier": EggUi.tier_name(tier)}), 24, EggUi.tier_color(tier))
	v.add_child(tl)
	var sl := UiStyle.make_label(EggUi.tier_stars(tier), 22, UiStyle.WHITE)
	v.add_child(sl)
	var dl := UiStyle.make_label(Loc.t("progress.egg.ready"), 20, UiStyle.MUTED)
	v.add_child(dl)
	touch.add_item(panel, select_egg.bind(eid))
	cells[eid] = {"panel": panel, "icon": icon, "tier": tl, "tier_id": tier, "stars": sl, "time": dl}
	return panel


func _refresh_place_button() -> void:
	place_button.disabled = selected == ""
	place_button.visible = int(progress.bag()["total"]) > 0


# --- Actions ---

func select_egg(egg_id: String) -> void:
	ui_sound.emit("ui_click")
	selected = egg_id if selected != egg_id else ""
	for eid in cells:
		var cell: Dictionary = cells[eid]
		var icon = cell["icon"]
		icon.selected = str(eid) == selected
		icon.queue_redraw()
		_style_cell(cell["panel"], str(cell["tier_id"]), str(eid) == selected)
	status_label.text = ""
	_refresh_place_button()


func _style_cell(panel: PanelContainer, tier: String, is_selected: bool) -> void:
	var color: Color = EggUi.tier_color(tier)
	var style := UiStyle._box(UiStyle.PANEL.lightened(0.08) if is_selected else UiStyle.PANEL,
		color if is_selected else Color(color, 0.56), Color.TRANSPARENT, 4 if is_selected else 2)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", UiStyle._fantasy(style, color if is_selected else Color(color, 0.66), true))


func place_selected() -> void:
	if selected == "" or place_button.disabled:
		return
	ui_sound.emit("ui_click")
	var egg: Dictionary = {}
	for item in progress.bag()["visible"]:
		if str((item as Dictionary).get("egg_id", "")) == selected:
			egg = item
			break
	if egg.is_empty():
		return
	var res: Dictionary = progress.hatch_egg(selected)
	if bool(res.get("ok", false)):
		selected = ""
		status_label.text = ""
		refresh()
		_open_reveal(str(egg["tier"]), res)
		return
	status_label.text = _error_text(str(res.get("error", "write_failed")))


func hatch_current() -> void:
	var inc: Dictionary = progress.incubator()
	if inc.is_empty() or not bool(inc.get("ready", false)):
		return
	ui_sound.emit("ui_click")
	var eid: String = str(inc["egg_id"])
	var res: Dictionary = progress.hatch_egg(eid)
	if not bool(res.get("ok", false)):
		status_label.text = _error_text(str(res.get("error", "write_failed")))
		return
	status_label.text = ""
	refresh()
	# Only after the save was written.
	_open_reveal(str(inc["tier"]), res)


func _open_reveal(tier: String, res: Dictionary) -> void:
	if reveal != null and is_instance_valid(reveal):
		reveal.queue_free()
	var r: Control = EggReveal.new()
	r.setup(progress, icons, tier, res)
	r.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	r.closed.connect(func() -> void:
		reveal = null
		refresh())
	r.team_requested.connect(func() -> void: team_requested.emit())
	r.dex_requested.connect(func(fid: String) -> void: dex_requested.emit(fid))
	add_child(r)
	reveal = r


func _error_text(code: String) -> String:
	if Loc.has_key("progress.egg.error." + code):
		return Loc.t("progress.egg.error." + code)
	return Loc.t("progress.save.failed") + NEWLINE + Loc.t("progress.save.error." + code)


func _on_locale_changed(_locale: String) -> void:
	refresh()
