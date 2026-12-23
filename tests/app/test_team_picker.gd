extends SceneTree

# The team page: with a progress service only unlocked families can be chosen, and unseen ones do
# not reveal their name; without one everything can. The chosen team can fight. Swipes from the list
# or across cards select nothing, a tap selects once, a locked entry only plays the refusal sound,
# and the mouse works. Layout and text size are checked at 720x1280 in both languages.

const TeamPicker := preload("res://scripts/app/team_picker_screen.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const TouchList := preload("res://scripts/ui_kit/touch_list.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const VIEW := Vector2(720, 1280)
const MIN_FONT := 20


var failures: Array[String] = []
var checks := 0
var vp: SubViewport
var now_ms := 100000


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(VIEW)
	vp.gui_disable_input = false
	root.add_child(vp)
	# Preview without progress, through setup(sprites, team)
	var preview := TeamPicker.new()
	preview.setup(SpriteLibrary.new(), ["pikachu", "squirtle", "bulbasaur"])
	vp.add_child(preview)
	await process_frame
	_check(preview.entries.size() == preload("res://scripts/progress/content_index.gd").load_default().families.size() and preview.entry_buttons.size() == preview.entries.size(), "picker lists every catalog family")
	preview._select_species("vulpix")
	_check(preview.selected[0] == "vulpix", "preview mode: any family selectable")
	preview.queue_free()

	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		await _test_progress_mode(locale)
	Loc.set_locale("en")
	vp.queue_free()
	await process_frame
	if failures.is_empty():
		print("test_team_picker: OK (%d checks)" % checks)
		quit(0)
	else:
		print("test_team_picker: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)


func _test_progress_mode(locale: String) -> void:
	# With progress only the three starters can be chosen
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.load_progress()
	svc._commit(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = Array(svc.content.starter_families)
		doc["team"] = Array(svc.content.starter_families)
		doc["online_team"] = Array(svc.content.starter_families)
		return {})
	var picker := TeamPicker.new()
	picker.setup(null, [], svc)
	vp.add_child(picker)
	await _frames(3)
	_check(picker.selected == svc.get_team(), "[%s] progress mode starts from the saved team" % locale)
	# The line below the team is about its composition, not about roles
	var advice: String = picker.team_advice_label.text
	var duty_shown := false
	for fam in picker.selected:
		var role := str(picker.content.family_role(fam))
		if Loc.has_key("role.%s.desc" % role) and advice.contains(Loc.t("role.%s.desc" % role)):
			duty_shown = true
	var gap_ok := false
	for gap in ["defender", "supporter", "balanced"]:
		gap_ok = gap_ok or advice == Loc.t("progress.team.gap." + gap)
	_check(not duty_shown and gap_ok, "[%s] team advice is only the composition tip (%s)" % [locale, advice])
	# A long press opens the dex details, without design text, stance, role source or canon
	# reference
	picker._open_detail(picker.selected[0], false)
	await _frames(2)
	var dtext := _detail_texts(picker.detail)
	var leaked: Array[String] = []
	for b in ["招牌特性", "打法", "设计卡", "姿态", "官方", "原作", "本游戏", "Signature trait", "Playstyle", "Design card", "Stance", "Official", "Original game", "this game"]:
		if dtext.contains(b):
			leaked.append(b)
	_check(picker.detail != null and picker.detail.find_child("Stat_hp", true, false) != null and leaked.is_empty(), "[%s] team detail keeps stats, hides design / source notes (%s)" % [locale, leaked])
	picker._close_detail()
	var enabled := 0
	for fam in picker.entry_buttons:
		if not (picker.entry_buttons[fam] as Button).disabled:
			enabled += 1
	_check(enabled == svc.content.starter_families.size(), "[%s] only auto-unlocked starter lines enabled (%d)" % [locale, enabled])
	_check(picker.filter_state == "unlocked" and picker.filter_count.text.begins_with("%d/" % svc.content.starter_families.size()), "[%s] unlocked roster is visible first" % locale)
	picker.filter_state = "all"
	picker._apply_filters()
	var vulpix: Button = picker.entry_buttons["vulpix"]
	_check(vulpix.disabled and vulpix.text.contains(Loc.t("progress.dex.unknown_name")) and not vulpix.text.contains(Loc.pokemon_name("vulpix")), "[%s] unseen locked line hides its name (%s)" % [locale, vulpix.text])
	_check(vulpix.text == Loc.t("pokedex.team.entry_locked", {"dex": "037", "name": Loc.t("progress.dex.unknown_name")}), "[%s] locked entry says it hatches from an egg" % locale)
	picker._select_species("vulpix")
	_check(not picker.selected.has("vulpix"), "[%s] locked Vulpix cannot join" % locale)
	_check_layout(picker, "[%s] team picker" % locale)
	_check_entry_text_fits(picker, locale)

	var touch = TouchList.of(picker.scroll)
	_check(touch != null and touch.item_count() == picker.entries.size(), "[%s] list registers one tile per family" % locale)
	touch.clock_msec = func() -> int: return now_ms
	var sounds: Array = []
	picker.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	# Swiping from the middle to the bottom selects nothing
	var before: Array = picker.selected.duplicate()
	var last: Button = picker.entry_buttons[str((picker.entries[picker.entries.size() - 1] as Dictionary)["family_id"])]
	var guard := 0
	while not picker.scroll.get_global_rect().encloses(last.get_global_rect()) and guard < 30:
		var mid := picker.scroll.get_global_rect().get_center()
		_drag(mid, mid - Vector2(0, 400), "touch")
		await process_frame
		guard += 1
	_check(picker.scroll.get_global_rect().encloses(last.get_global_rect()), "[%s] dragging from the middle reaches the last line (%d drags)" % [locale, guard])
	_check(picker.selected == before and sounds.is_empty(), "[%s] scrolling selects nothing (%s)" % [locale, sounds])
	# Tapping a locked entry plays the refusal and changes nothing
	await _settle(touch, sounds)
	var locked: Button = _visible_entry(picker, true)
	_tap(locked.get_global_rect().get_center(), "touch")
	_check(sounds == ["card_reject"] and picker.selected == before, "[%s] tapping a locked line only plays the reject sound (%s)" % [locale, sounds])
	# Unlock Vulpix directly in memory, as hatching would, and choose it
	(svc.store.data["unlocked"] as Array).append("vulpix")
	picker.refresh_texts()
	picker.scroll.scroll_vertical = 0
	await _frames(2)
	picker._choose_slot(0)
	await _settle(touch, sounds)
	vulpix = picker.entry_buttons["vulpix"]
	picker.scroll.ensure_control_visible(vulpix)
	await _frames(2)
	var vc := vulpix.get_global_rect().get_center()
	if not picker.scroll.get_global_rect().has_point(vc):
		picker.scroll.ensure_control_visible(vulpix)
		await _frames(2)
		vc = vulpix.get_global_rect().get_center()
	_tap(vc, "touch")
	_check(picker.selected[0] == "vulpix" and sounds == ["ui_click"], "[%s] one touch tap selects Vulpix once (%s)" % [locale, sounds])
	await _settle(touch, sounds)
	_press(vc, true, "touch")
	now_ms += TouchList.LONG_PRESS_MS + 1
	touch.poll_long_press()
	_press(vc, false, "touch")
	_check(picker.detail != null and picker.selected[0] == "vulpix", "[%s] holding a tile opens details without changing team" % locale)
	picker._close_detail()
	# Filter combinations keep the team fixed and only change the candidate list.
	picker.filter_state = "unlocked"
	picker.filter_type = "fire"
	picker._apply_filters()
	_check(vulpix.visible and not picker.entry_buttons["squirtle"].visible, "[%s] team type filter narrows unlocked candidates" % locale)
	picker.filter_type = ""
	picker.filter_role = str(picker.content.family_role("vulpix"))
	picker._apply_filters()
	_check(vulpix.visible and picker.selected[0] == "vulpix", "[%s] team role filter preserves selection" % locale)
	picker.filter_role = ""
	picker.filter_query = "vulpix" if locale == "en" else "六尾"
	picker._apply_filters()
	_check(vulpix.visible and not picker.entry_buttons["squirtle"].visible, "[%s] team name search works" % locale)
	picker.filter_query = ""
	picker._apply_filters()
	# Reorder the three active Pokémon by dragging the portrait from slot one to slot three.
	picker.slot_clock_msec = func() -> int: return now_ms
	var slot_from: Vector2 = picker.slot_buttons[0].get_global_rect().get_center()
	var slot_to: Vector2 = picker.slot_buttons[2].get_global_rect().get_center()
	var first: String = picker.selected[0]
	var third: String = picker.selected[2]
	_drag(slot_from, slot_to, "touch")
	_check(picker.selected[0] == third and picker.selected[2] == first and picker.slot_index == 2, "[%s] dragging swaps team slots" % locale)
	_drag(slot_to, slot_from, "touch")
	_check(picker.selected[0] == first and picker.selected[2] == third, "[%s] dragging back restores order" % locale)
	# An unlocked list tile can be dragged upward onto any team slot.
	picker._begin_entry_drag(picker.entry_buttons["charmander"], picker.entry_buttons["charmander"].get_global_rect().get_center())
	picker._end_entry_drag(slot_to)
	_check(picker.selected[2] == "charmander", "[%s] list-to-slot drag replaces target" % locale)
	# Drag a team member down onto a different unlocked tile to replace its slot.
	picker.scroll.ensure_control_visible(picker.entry_buttons["squirtle"])
	await _frames(2)
	var squirtle_drop: Vector2 = picker.entry_buttons["squirtle"].get_global_rect().get_center()
	now_ms += 800
	picker._slot_down("touch", 0, slot_from)
	picker._slot_move("touch", 0, squirtle_drop)
	picker._slot_end("touch", 0, squirtle_drop)
	_check(picker.selected[0] == "squirtle", "[%s] slot-to-list drag replaces source" % locale)
	picker.slot_index = 0
	picker._select_species(first)
	# The visible grip must work through actual touch dispatch, including leaving the scroll area.
	picker.scroll.ensure_control_visible(picker.entry_buttons["squirtle"])
	await _frames(2)
	now_ms += 800
	touch.reset_dedupe()
	var grip_pos: Vector2 = picker.entry_grips["squirtle"].get_global_rect().get_center()
	_drag(grip_pos, slot_to, "touch")
	_check(picker.selected[2] == "squirtle", "[%s] touch grip drag reaches team slot across scroll boundary" % locale)
	_check(touch.phase == TouchList.Phase.IDLE, "[%s] list accepts new gestures after an external drop" % locale)
	picker.slot_index = 2
	picker._select_species("charmander")
	_press(slot_from, true, "touch")
	now_ms += picker.SLOT_LONG_PRESS_MS + 1
	picker._poll_slot_long_press()
	_press(slot_from, false, "touch")
	_check(picker.detail != null and picker.selected[0] == first, "[%s] holding a team slot opens details without swapping" % locale)
	picker._close_detail()
	# Swiping across two cards selects neither
	await _settle(touch, sounds)
	var row := _row_pair(picker)
	if row.size() == 2:
		var sel_before: Array = picker.selected.duplicate()
		_drag((row[0] as Button).get_global_rect().get_center(), (row[1] as Button).get_global_rect().get_center(), "touch")
		_check(picker.selected == sel_before and sounds.is_empty(), "[%s] horizontal swipe across two cards selects nothing" % locale)
	# The mouse still works
	await _settle(touch, sounds)
	picker._choose_slot(2)
	var starter: Button = picker.entry_buttons["charmander"]
	picker.scroll.scroll_vertical = int(starter.position.y)
	await _frames(2)
	sounds.clear()
	_tap(starter.get_global_rect().get_center(), "mouse")
	_check(picker.selected[2] == "charmander", "[%s] mouse click selects (%s)" % [locale, picker.selected])
	_check_layout(picker, "[%s] team picker after selection" % locale)

	var confirmed: Array = []
	picker.team_confirmed.connect(func(team: Array) -> void: confirmed.append(team))
	(picker.find_child("Save", true, false) as Button).pressed.emit()
	_check(confirmed.size() == 1 and (confirmed[0] as Array)[0] == "vulpix", "[%s] team_confirmed emits the chosen team" % locale)
	_check(bool(svc.set_team(confirmed[0])["ok"]), "[%s] chosen team accepted by progress" % locale)
	if locale == "en":
		# The chosen team can fight a 1v1
		var solo = SoloSession.new(BattleConfig.load_default())
		solo.setup_practice(confirmed[0])
		solo.fixed_seed = 3
		solo.start()
		_check(solo.sim != null and solo.sim.get_active_unit("player") != null and solo.sim.get_active_unit("player").creature_id == "vulpix", "selected team starts a battle")
	var scizor: Button = picker.entry_buttons["scizor"]
	(svc.store.data["seen"] as Array).append("scizor")
	picker.refresh_texts()
	var scizor_name: String = svc.content.form_name("scizor")
	_check(scizor.disabled and scizor.text == Loc.t("pokedex.team.entry_locked", {"dex": "212", "name": scizor_name}),
		"[%s] a known locked branch only shows Scizor and how to obtain it" % locale)
	(svc.store.data["unlocked"] as Array).append("scizor")
	picker._choose_slot(0)
	picker._select_species("scizor")
	_check(scizor.text == Loc.t("progress.team.entry", {"dex": "212", "name": scizor_name})
		and picker.slot_buttons[0].text == Loc.t("progress.team.slot", {"number": 1, "name": scizor_name}),
		"[%s] the unlocked card and selected slot both show the pictured form" % locale)
	picker.queue_free()
	await _frames(2)


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


func _settle(touch, sounds: Array) -> void:
	now_ms += 5000
	touch.reset_dedupe()
	sounds.clear()
	await process_frame


func _visible_entry(picker, want_disabled: bool) -> Button:
	var s: Rect2 = picker.scroll.get_global_rect()
	for fam in picker.entry_buttons:
		var b: Button = picker.entry_buttons[fam]
		if b.disabled == want_disabled and s.encloses(b.get_global_rect()):
			return b
	return null


# Two visible cards of one row, for sideways swipes.
func _row_pair(picker) -> Array:
	var s: Rect2 = picker.scroll.get_global_rect()
	var vis: Array = []
	for fam in picker.entry_buttons:
		var b: Button = picker.entry_buttons[fam]
		if s.encloses(b.get_global_rect()):
			vis.append(b)
	for a in vis:
		for b in vis:
			if a != b and is_equal_approx((a as Button).get_global_rect().position.y, (b as Button).get_global_rect().position.y) and (a as Button).get_global_rect().position.x < (b as Button).get_global_rect().position.x:
				return [a, b]
	return []


func _mouse(pos: Vector2, pressed: bool, device: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = device
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)


func _move(pos: Vector2, rel: Vector2, mode: String) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = InputEvent.DEVICE_ID_EMULATION if mode == "touch" else 0
	mm.position = pos
	mm.global_position = pos
	mm.relative = rel
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(mm, true)
	if mode == "touch":
		var ev := InputEventScreenDrag.new()
		ev.index = 0
		ev.position = pos
		ev.relative = rel
		vp.push_input(ev, true)


func _press(pos: Vector2, pressed: bool, mode: String) -> void:
	if mode == "touch":
		_mouse(pos, pressed, InputEvent.DEVICE_ID_EMULATION)
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.pressed = pressed
		ev.position = pos
		vp.push_input(ev, true)
	else:
		_mouse(pos, pressed, 0)


func _tap(pos: Vector2, mode: String) -> void:
	_press(pos, true, mode)
	now_ms += 60
	_press(pos, false, mode)


func _drag(from: Vector2, to: Vector2, mode: String) -> void:
	_press(from, true, mode)
	var prev := from
	for i in range(1, 9):
		now_ms += 150
		var p := from.lerp(to, float(i) / 8.0)
		_move(p, p - prev, mode)
		prev = p
	now_ms += 150
	_press(to, false, mode)


# Entry text wraps only between words: every word, including the longest unlocked name, must fit.
func _check_entry_text_fits(picker, locale: String) -> void:
	var any: Button = picker.entry_buttons[picker.entry_buttons.keys()[0]]
	var font: Font = any.get_theme_font("font")
	var fs: int = any.get_theme_font_size("font_size")
	var tight: Array = []
	for fam in picker.entry_buttons:
		var b: Button = picker.entry_buttons[fam]
		var sb: StyleBox = b.get_theme_stylebox("disabled" if b.disabled else "normal")
		var avail: float = b.size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT) \
			- float(b.get_theme_constant("icon_max_width")) - float(b.get_theme_constant("h_separation"))
		# Also measure the real name of locked entries, which show only ??? now
		var texts: Array = [b.text, Loc.t("progress.team.entry", {"dex": "000", "name": picker._name(fam)})]
		for t in texts:
			for word in String(t).split(" ", false):
				var w: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if w > avail:
					tight.append("%s %.0f>%.0f" % [word, w, avail])
	_check(tight.is_empty(), "[%s] no team entry word is wider than its text area (%s)" % [locale, tight.slice(0, 5)])


func _check_layout(node: Node, where: String) -> void:
	var bad_font: Array = []
	var overflow: Array = []
	_walk(node, bad_font, overflow)
	_check(bad_font.is_empty(), "%s: all text >= %d logical px (%s)" % [where, MIN_FONT, bad_font.slice(0, 5)])
	_check(overflow.is_empty(), "%s: nothing overflows the 720 px width (%s)" % [where, overflow.slice(0, 5)])


func _walk(node: Node, bad_font: Array, overflow: Array) -> void:
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Control:
		var c: Control = node
		var has_text := (c is Label and (c as Label).text != "") or (c is Button and (c as Button).text != "")
		if has_text and c.get_theme_font_size("font_size") < MIN_FONT:
			bad_font.append("%s=%d" % [c.name, c.get_theme_font_size("font_size")])
		var r := c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > VIEW.x + 1.0:
			overflow.append("%s x[%d,%d]" % [c.get_path(), int(r.position.x), int(r.end.x)])
	for child in node.get_children():
		_walk(child, bad_font, overflow)


func _detail_texts(node: Node) -> String:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for c in node.get_children():
		out.append(_detail_texts(c))
	return "\n".join(out)
