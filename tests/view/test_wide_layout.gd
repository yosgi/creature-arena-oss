extends SceneTree

# Computer windows: the battle puts its cards beside the arena and answers to number keys, screens use the width, and a
# portrait window keeps the phone layout.

class KeyHud extends "res://scripts/ui/pad_battle_hud.gd":
	func press(key: int) -> void:
		var event := InputEventKey.new()
		event.physical_keycode = key as Key
		event.pressed = true
		_unhandled_key_input(event)

class SupportScreen extends "res://scripts/app/battle_screen.gd":
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _process(_delta: float) -> void:
		pass

class SupportSession extends RefCounted:
	var sim = null
	func is_supporting() -> bool: return true
	func get_support_state() -> Dictionary: return {"pokeballs": 3, "max": 5}
	func can_send_support(_kind: String, _unit := "") -> Dictionary: return {"ok": true}
	func roster_text(ids: Array) -> String: return str(ids[0])
	func get_support_guests() -> Array:
		return range(3).map(func(i): return {"unit_id": "u%d" % i, "creature_id": "bulbasaur", "alive": true, "on_field": false, "cooldown": 0.0})

const MockSim := preload("res://tests/support/ui_mock_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
var failures: Array[String] = []
var requests: Array = []
var allowed := true


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1782, 1280)
	root.add_child(vp)
	var arena := ArenaView.new()
	var hud := KeyHud.new()
	hud.keyboard = func() -> bool: return allowed
	vp.add_child(arena)
	vp.add_child(hud)
	await process_frame
	var sim = MockSim.new(1, 0.0, {}, {})
	sim.drain_events()
	arena.setup(sim, null)
	arena.set_viewer_side("player")
	hud.setup(sim, "player")
	hud.set_arena_view(arena)
	hud.card_play_requested.connect(func(cid, target): requests.append([cid, target]))
	sim.set_pokeballs("player", 5)
	for view in [Vector2i(1782, 1280), Vector2i(2276, 1280), Vector2i(1540, 1280)]:
		vp.size = view
		await process_frame
		await process_frame
		_check_wide(hud, view)
	_check_keys(hud)

	vp.size = Vector2i(720, 1280)
	await process_frame
	await process_frame
	var field: Rect2 = hud.get_field_rect()
	_check(field.size.x == 720.0 and is_equal_approx(field.end.y, 1280.0 - 316.0), "portrait keeps the cards below the arena")
	_check(is_equal_approx(hud.get_hand_slot_rect(0).position.y, hud.get_hand_slot_rect(3).position.y), "portrait cards share a row")
	hud.side_cards = false
	vp.size = Vector2i(1782, 1280)
	await process_frame
	await process_frame
	_check(hud.get_field_rect().size.x == 1782.0, "the adventure can keep the cards below the arena")

	var menu := MenuScreen.new()
	vp.add_child(menu)
	for i in 3:
		await process_frame
	var halves: BoxContainer = menu.find_child("Halves", true, false)
	_check(not halves.vertical, "menu halves side by side in a wide window")
	vp.size = Vector2i(720, 1280)
	for i in 3:
		await process_frame
	_check(halves.vertical, "menu halves stacked on a phone")
	_check(menu.settings_button.get_global_rect().end.x <= 720.0, "menu fits a phone")
	_check(not UiStyle.is_wide(Vector2(720, 1280)) and not UiStyle.is_wide(Vector2(1200, 1280)), "portrait is not wide")

	await _check_support(vp)

	for f in failures:
		printerr("FAIL: ", f)
	if failures.is_empty():
		print("PASS test_wide_layout")
	quit(1 if not failures.is_empty() else 0)


# The buttons of the support panel must keep room for a name and a state in the card column.
func _check_support(vp: SubViewport) -> void:
	for view in [Vector2i(1782, 1280), Vector2i(720, 1280)]:
		vp.size = view
		var screen := SupportScreen.new()
		vp.add_child(screen)
		await process_frame
		screen.hud = KeyHud.new()
		screen.add_child(screen.hud)
		screen.session = SupportSession.new()
		screen.hud.setup(MockSim.new(1, 0.0, {}, {}), "player")
		screen._build_support_panel()
		screen._update_support_panel(1.0)
		for i in 3:
			await process_frame
		_check(screen.support_guest_buttons.size() == 3, "three partners to send")
		for b in screen.support_guest_buttons:
			_check(b.size.x >= 150.0, "support button %.0f wide at %s" % [b.size.x, view])
			_check(Rect2(Vector2.ZERO, view).encloses(b.get_global_rect()), "support button on screen at %s" % view)
		screen.free()


func _check_wide(hud: Control, view: Vector2i) -> void:
	var where := " at %s" % view
	var hand: Rect2 = hud.get_hand_area()
	var field: Rect2 = hud.get_field_rect()
	_check(not hand.intersects(field), "cards do not cover the arena" + where)
	_check(field.end.y == view.y and field.size.y > 1100.0, "the arena uses the whole height" + where)
	_check(is_equal_approx(hand.end.x, view.x), "cards end at the edge" + where)
	var slots: Array = [hud.get_signature_slot_rect()]
	for i in 4:
		slots.append(hud.get_hand_slot_rect(i))
	for i in slots.size():
		_check(hand.encloses(slots[i]), "slot %d inside the card area%s" % [i, where])
		for j in i:
			_check(not (slots[i] as Rect2).intersects(slots[j]), "slots %d and %d apart%s" % [i, j, where])
	_check(hand.encloses(hud.get_settings_button_rect()), "settings button in the card area" + where)
	_check(hud._has_point(hud.get_hand_slot_rect(2).get_center()), "cards take clicks" + where)
	_check(not hud._has_point(field.get_center()), "the arena stays free of the display" + where)
	for chip in hud.get_drop_chips("swap"):
		_check(field.encloses(chip["rect"]), "swap targets lie over the arena" + where)


func _check_keys(hud: KeyHud) -> void:
	var slots: Array = hud._pad_slots()
	for i in slots.size() - 1:
		_check(slots[i]["rect"].position.y < slots[i + 1]["rect"].position.y, "keys count the cards from the top")
	var swap := -1
	var shield := -1
	for i in slots.size():
		match str(slots[i]["card"]["kind"]):
			"swap": swap = i
			"shield": shield = i
	_check(swap >= 0 and shield >= 0, "swap and shield are in the hand")
	allowed = false
	hud.press(KEY_1 + shield)
	_check(requests.is_empty(), "keys do nothing while settings are open")
	allowed = true
	hud.press(KEY_1 + swap)
	_check(hud._pad_swap_open() and requests.is_empty(), "the swap key opens the choices")
	hud.press(KEY_ESCAPE)
	_check(not hud._pad_swap_open(), "Escape closes the choices")
	hud.press(KEY_1 + swap)
	hud.press(KEY_2)
	_check(requests.size() == 1 and requests[0][1] == {"unit_id": "player_2"}, "2 swaps in the second reserve")
	hud.press(KEY_1 + shield)
	_check(requests.size() == 2 and str(requests[1][0]) == str(slots[shield]["card"]["card_id"]), "a number key plays its card")
