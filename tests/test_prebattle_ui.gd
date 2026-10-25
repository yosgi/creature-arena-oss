extends SceneTree

const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(720, 1280)
	root.add_child(vp)
	var menu := MenuScreen.new()
	vp.add_child(menu)
	await process_frame
	_check(menu.guide_button.visible and not menu.guide_overlay.visible, "guide entry visible, dialog initially closed")
	menu.guide_button.pressed.emit()
	_check(menu.guide_overlay.visible and menu.guide_body.text.contains("Pokémon"), "guide explains autonomous battle")
	Loc.set_locale("zh_CN")
	_check(menu.guide_body.text.contains("精灵球"), "guide translates while open")
	var starts := [0]
	menu.solo_requested.connect(func() -> void: starts[0] += 1)
	menu.guide_start_button.pressed.emit()
	_check(starts[0] == 1 and not menu.guide_overlay.visible, "guide starts solo adventure once")
	Loc.set_locale("en")
	menu.queue_free()
	await process_frame

	var room := RoomScreen.new()
	room.setup(null, null)
	room.setup_coop_select(null, "", "hard")
	vp.add_child(room)
	await process_frame
	_check(room.coop_difficulty_selector.item_count == 3 and room.coop_selected_difficulty == "hard", "co-op selector keeps preferred difficulty")
	_check(room.coop_create_button.disabled, "creation requires a valid local team")
	room._show_only(room.lobby_box)
	room.options_button.pressed.emit()
	_check(room.options_overlay.visible and room.team_button.get_parent() != room.lobby_box, "advanced room controls open in dialog")
	room.options_close_button.pressed.emit()
	_check(not room.options_overlay.visible, "room dialog closes")
	room.queue_free()
	vp.queue_free()
	await process_frame
	if failures.is_empty():
		print("PASS test_prebattle_ui")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL ", f)
		quit(1)
