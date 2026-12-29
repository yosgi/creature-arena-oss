extends "res://scripts/ui/battle_hud.gd"

# Gamepad and shared-screen HUD. A swap first opens a list of candidates and ultimates aim at the opposing active unit;
# every other card is played at once.
# Buttons follow the kind of card, not its position: A swap, B shield, LB ultimate. The rest use X and Y from left to
# right, paged with left and right. A and B stay empty when there is no swap or shield card.
const PAD_FIXED := {"swap": "a", "shield": "b"}
const PAD_FREE := ["x", "y"]
var pad_page := 0
var pad_color := Color("ffe27a")
var pad_hint := ""
# Key names to print when two players share a keyboard, e.g. {"a": "F"}. Empty with gamepads.
var pad_names := {}
var pad_flash_rect := Rect2()
var pad_flash_until := 0
# Set by the desktop app: returns whether number keys and Space may play cards now.
var keyboard: Callable
const SWAP_KEYS := ["a", "x", "y"]
var pad_swap_ids: Array[String] = []
var pad_swap_card_id := ""
var pad_swap_active_id := ""

func _pad_swap_open() -> bool:
	return not pad_swap_ids.is_empty() and str(_armed_card.get("card_id", "")) == pad_swap_card_id and _active_id(viewer_side) == pad_swap_active_id

func _close_pad_swap() -> void:
	if str(_armed_card.get("card_id", "")) == pad_swap_card_id:
		_armed_card = {}
		_clear_preview()
	pad_swap_ids.clear()
	pad_swap_card_id = ""
	pad_swap_active_id = ""
	queue_redraw()

func _open_pad_swap(card: Dictionary) -> void:
	var chips := _strip_chips(card)
	if chips.is_empty():
		_show_card_tip(card)
		ui_sound.emit("card_reject")
		return
	pad_swap_ids.clear()
	for chip in chips:
		pad_swap_ids.append(str(chip["unit_id"]))
	pad_swap_card_id = str(card["card_id"])
	pad_swap_active_id = _active_id(viewer_side)
	_armed_card = card
	_tip = {}
	ui_sound.emit("ui_click")
	queue_redraw()

func _choose_pad_swap(cmd: Dictionary) -> void:
	if bool(cmd.get("b", false)):
		_close_pad_swap()
		ui_sound.emit("card_return")
		return
	for i in mini(pad_swap_ids.size(), SWAP_KEYS.size()):
		if not bool(cmd.get(SWAP_KEYS[i], false)):
			continue
		var card := _armed_card
		var uid := pad_swap_ids[i]
		var target := {"unit_id": uid}
		var check := _can_play(card, target)
		if bool(check.get("ok", false)):
			var pos := get_card_rect(pad_swap_card_id).get_center()
			_close_pad_swap()
			_request_card(card, target, pos)
		else:
			_feed("battle.hint.blocked", {"reason": _target_block_ref(card, uid, str(check.get("reason", "")))}, RED, 1.5, 2, true)
			ui_sound.emit("card_reject")
		return

func _process(delta: float) -> void:
	super._process(delta)
	if not pad_swap_ids.is_empty() and (not _pad_swap_open() or _overlay_visible):
		_close_pad_swap()


func _pad_slots() -> Array:
	var slots := _card_slots().filter(func(slot): return not bool(slot.get("mini", false)) and not bool(slot.get("sig", false)))
	slots.sort_custom(func(p, q):
		var a: Vector2 = (p["rect"] as Rect2).position
		var b: Vector2 = (q["rect"] as Rect2).position
		return a.y < b.y if _wide() else a.x < b.x)
	return slots

func _pad_signature() -> Dictionary:
	for slot in _card_slots():
		if bool(slot.get("sig", false)) and not bool(slot.get("mini", false)):
			return slot
	return {}

func _pad_play(slot: Dictionary) -> void:
	var card: Dictionary = slot["card"]
	if _pending.has(str(card.get("card_id", ""))):
		return
	if str(card.get("kind", "")) == "swap":
		_open_pad_swap(card)
		return
	var target := _pad_target(card)
	pad_flash_rect = slot["rect"]
	pad_flash_until = Time.get_ticks_msec() + 220
	if not target.is_empty() and bool(_can_play(card, target).get("ok", false)):
		_request_card(card, target, (slot["rect"] as Rect2).get_center())
	else:
		_show_card_tip(card)
		ui_sound.emit("card_reject")

# {keys: {"a": slot, ...}, pages: number of X / Y pages}
func _pad_layout() -> Dictionary:
	var keys := {}
	var rest: Array = []
	for slot in _pad_slots():
		var key := str(PAD_FIXED.get(str(slot["card"].get("kind", "")), ""))
		if key != "" and not keys.has(key):
			keys[key] = slot
		else:
			rest.append(slot)
	var pages := maxi(1, int(ceil(float(rest.size()) / PAD_FREE.size())))
	pad_page = clampi(pad_page, 0, pages - 1)
	for k in PAD_FREE.size():
		var index: int = pad_page * PAD_FREE.size() + k
		if index < rest.size():
			keys[PAD_FREE[k]] = rest[index]
	return {"keys": keys, "pages": pages}

func _pad_target(card: Dictionary) -> Dictionary:
	match str(card.get("kind", "")):
		"partner":
			return {"unit_id": _partner_default()}
		"signature":
			var foe = _display_unit(_rival_side())
			var own = _display_unit(viewer_side)
			if own != null and sim.has_method("best_signature_aim"):
				var recommended: Dictionary = sim.best_signature_aim(own, str(card.get("move_id", "")))
				if recommended.has("point"):
					return {"point": _vec(recommended["point"])}
			var aim = foe if foe != null else own
			return {"point": _vec(aim.position)} if aim != null else {}
	return {"unit_id": _active_id(viewer_side)}

# 1 to 4 play the cards in order, 5 or Space the ultimate. In the list of candidates 1 to 3 choose and Escape cancels.
func _unhandled_key_input(event: InputEvent) -> void:
	if not keyboard.is_valid() or not keyboard.call() or not event.is_pressed() or event.is_echo():
		return
	if _overlay_visible or get_vs_intro_left() > 0.0:
		return
	var key: int = event.physical_keycode
	var index := key - KEY_1
	if _pad_swap_open():
		if key == KEY_ESCAPE:
			_choose_pad_swap({"b": true})
		elif index >= 0 and index < SWAP_KEYS.size():
			_choose_pad_swap({SWAP_KEYS[index]: true})
		else:
			return
	elif key == KEY_SPACE or index == 4:
		pad_input({"lb": true})
	elif index >= 0 and index < _pad_slots().size():
		_pad_play(_pad_slots()[index])
	elif key == KEY_ESCAPE:
		settings_requested.emit()
	else:
		return
	get_viewport().set_input_as_handled()

# Keys are printed on the cards only in a wide window, which has a keyboard and the room.
func _shows_keys() -> bool:
	return pad_hint == "" and keyboard.is_valid() and _wide()

func _pad_name(key: String) -> String:
	return str(pad_names.get(key, key.to_upper()))

func pad_input(cmd: Dictionary) -> void:
	if cmd.has("color"):
		pad_color = Color(str(cmd.color))
	if cmd.get("names") is Dictionary:
		pad_names = cmd.names
		queue_redraw()
	if cmd.has("hint"):
		pad_hint = str(cmd.hint)
		queue_redraw()
	if _overlay_visible:
		var rects := _result_button_rects()
		# As with a tap, the first press skips the result animation instead of leaving.
		if not bool(cmd.get("a", false)):
			return
		if get_result_intro_progress() < 1.0:
			skip_result_intro()
		else:
			_press_result_button((rects["exit"] as Rect2).get_center())
		return
	if _pad_swap_open() and not bool(cmd.get("lb", false)):
		_choose_pad_swap(cmd)
		return
	if not pad_swap_ids.is_empty():
		_close_pad_swap()
	if bool(cmd.get("lb", false)):
		var sig := _pad_signature()
		if not sig.is_empty():
			_pad_play(sig)
		else:
			var u = _display_unit(viewer_side)
			if u != null:
				var stage := _unit_stage(u)
				_feed("battle.sig.evolve" if stage.x < stage.y else "reject.signature_cooldown", {}, GOLD, 1.5, 2)
			ui_sound.emit("card_reject")
	var pages: int = _pad_layout()["pages"]
	var nav := str(cmd.get("nav", ""))
	if pages > 1 and (nav == "left" or nav == "right"):
		pad_page = (pad_page + (1 if nav == "right" else pages - 1)) % pages
		ui_sound.emit("ui_click")
	var keys: Dictionary = _pad_layout()["keys"]
	for key in ["a", "b", "x", "y"]:
		if bool(cmd.get(key, false)) and keys.has(key):
			_pad_play(keys[key])
			if _pad_swap_open():
				return
	queue_redraw()

func _draw() -> void:
	_cost_inset = 0.0 if pad_hint == "" and not _shows_keys() else maxf(13.0, 17.0 * _scale) * 2.2 - 4.0 * _scale
	super._draw()
	if _shows_keys():
		_draw_keys()
		return
	if pad_hint == "":
		return
	var view := get_viewport_rect().size
	# The canvas is often shrunk to half the screen, so this text is larger than usual.
	var px := maxf(22.0, 26.0 * _scale)
	if _overlay_visible:
		if get_result_intro_progress() >= 1.0:
			var hint := _pad_name("a") + " 继续"
			if OS.has_feature("rumblefield_mac"):
				hint = "A Exit · X Next" if Loc.get_locale()=="en" else "A 返回 · X 继续"
			_pad_hint_line(hint, Vector2(view.x * 0.5, view.y - px * 1.2), px)
		return
	if _pad_swap_open():
		_draw_pad_swap(view, px)
		return
	var layout := _pad_layout()
	var pages: int = layout["pages"]
	var badges: Array = []
	for key in layout["keys"]:
		badges.append([layout["keys"][key]["rect"], _pad_name(str(key))])
	if signature_slot_unlocked():
		badges.append([get_signature_slot_rect(), _pad_name("lb")])
	if badges.is_empty():
		return
	var top := INF
	for b in badges:
		top = minf(top, (b[0] as Rect2).position.y)
	var text := pad_hint if signature_slot_unlocked() else pad_hint.replace(" · %s 绝招" % _pad_name("lb"), "").replace(" · LB Ultimate", "")
	_pad_hint_line(text + (" · 左右 换一组" if pages > 1 else ""), Vector2(_main_w() * 0.5, _field_rect.end.y - px * 0.9 if _wide() else top - px * 0.45 - 4.0 * _scale), px)  # its lower edge above the cards
	_draw_badges(badges)

func _draw_keys() -> void:
	if _overlay_visible:
		return
	if _pad_swap_open():
		_draw_pad_swap(get_viewport_rect().size, maxf(22.0, 26.0 * _scale))
		return
	var badges: Array = []
	var slots := _pad_slots()
	for i in slots.size():
		badges.append([slots[i]["rect"], str(i + 1)])
	if signature_slot_unlocked():
		badges.append([get_signature_slot_rect(), "5"])
	_draw_badges(badges)

# Button name at the top left of the card; the border flashes after a press.
func _draw_badges(badges: Array) -> void:
	var r := maxf(13.0, 17.0 * _scale)
	for b in badges:
		var rect: Rect2 = b[0]
		var label: String = b[1]
		var rw := r * (1.6 if label.length() > 1 else 1.0)
		var box := Rect2(rect.position + Vector2(r * 0.2, r * 0.2), Vector2(rw * 2.0, r * 2.0))
		draw_rect(box, pad_color)
		draw_rect(box, Color(0.05, 0.1, 0.14, 0.9), false, maxf(1.5, 2.0 * _scale))
		_text(label, box.get_center() + Vector2(0, r * 0.38), r * 1.1, Color(0.12, 0.08, 0.02), 1)
	if Time.get_ticks_msec() < pad_flash_until:
		draw_rect(pad_flash_rect.grow(5.0 * _scale), pad_color, false, maxf(2.0, 5.0 * _scale))
		queue_redraw()

# Reuses the swap strip. Buttons are bound to creatures, so they do not shift when one faints.
func _draw_pad_swap(view: Vector2, px: float) -> void:
	var chips := _strip_chips(_armed_card)
	if chips.is_empty():
		return
	var first: Rect2 = chips[0]["rect"]
	var title := ("Select teammate · %s Cancel" if Loc.get_locale() == "en" else "选择换上谁 · %s 取消") % ("Esc" if _shows_keys() else _pad_name("b"))
	_pad_hint_line(title, Vector2(_main_w() * 0.5 if _wide() else view.x * 0.5, first.position.y - px * 0.7), px)
	for chip in chips:
		var index := pad_swap_ids.find(str(chip["unit_id"]))
		if index < 0 or index >= SWAP_KEYS.size():
			continue
		var r: Rect2 = chip["rect"]
		var radius := maxf(11.0, 15.0 * _scale)
		var box := Rect2(r.position + Vector2(5.0, 4.0) * _scale, Vector2(radius * 2.0, radius * 2.0))
		draw_rect(box, pad_color)
		draw_rect(box, Color(0.05, 0.1, 0.14, 0.9), false, 2.0 * _scale)
		_text(str(index + 1) if _shows_keys() else _pad_name(SWAP_KEYS[index]), box.get_center() + Vector2(0, radius * 0.38), radius * 1.1, Color(0.12, 0.08, 0.02), 1)

# Dark rounded backdrop with text in gold (player 1) or blue (player 2). baseline is the centre of the text baseline.
func _pad_hint_line(text: String, baseline: Vector2, px: float) -> void:
	var view_w := get_viewport_rect().size.x
	var w := minf(view_w - 16.0, _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x + px * 1.6)
	var box := Rect2(baseline.x - w * 0.5, baseline.y - px * 1.15, w, px * 1.6)
	draw_rect(box, Color(0.07, 0.17, 0.25, 0.95))
	_text(text, baseline, px, pad_color.lightened(0.35), 1, w - px)
