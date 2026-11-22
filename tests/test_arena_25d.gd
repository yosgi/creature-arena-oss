extends SceneTree

const Preview := preload("res://scripts/app/arena_25d_screen.gd")
const Menu := preload("res://scripts/app/menu_screen.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)


func _run() -> void:
	Loc.set_locale("en")
	var menu := Menu.new()
	root.add_child(menu)
	var opened := [false]
	menu.arena25d_requested.connect(func() -> void: opened[0] = true)
	menu.arena25d_button.pressed.emit()
	var title: Label = menu._entry_labels[menu.arena25d_button][0]
	_check(opened[0] and title.text == "2.5D Battle Preview", "main menu opens the opt-in 2.5D preview")
	menu.queue_free()
	await process_frame
	var screen := Preview.new()
	root.add_child(screen)
	screen.setup()
	_check(screen.sim != null and screen.sim.mode == "1v1", "preview runs the real 1v1 simulation")
	_check(screen.sim.teams["player"].size() == 1 and screen.sim.teams["opponent"].size() == 1, "one creature per side")
	var me = screen.sim.get_active_unit("player")
	var enemy = screen.sim.get_active_unit("opponent")
	_check(me != null and enemy != null and me.is_final_stage() and enemy.is_final_stage(), "final forms are ready")
	_check(me.signature_charge >= 1.0 and enemy.signature_charge <= 0.0, "player can lead with an ultimate before the opponent charges one")
	_check(screen.arena_view.camera is Camera3D and screen.arena_view.world is Node3D, "battle is rendered in a 3D viewport")
	_check(screen.arena_view._viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "3D viewport updates during the duel")
	_check(screen.arena_view.world_point(Vector2(240, 288)) == Vector3.ZERO, "2D simulation center maps to the 3D floor center")
	_check(screen.arena_view._units.size() == 2, "both on-field sprites have billboards and ground shadows")
	var card: Dictionary = screen.sim.rules.find_signature_card("player", me.id)
	_check(not card.is_empty() and not screen.signature_button.disabled, "ultimate can be tried immediately")
	screen.signature_button.pressed.emit()
	_check(screen.sim.telegraphs.size() > 0, "ultimate button uses the real card rule")
	for event in screen.sim.drain_events():
		screen.arena_view.handle_event(event)
	_check(screen.arena_view._bursts.size() > 0, "ultimate charge creates 3D effects")
	_check(screen.arena_view._signature_charge_left > 0.0 and screen.arena_view._camera_zoom_target < 1.0,
		"ultimate charge moves the 3D camera")
	screen._on_angle_pressed()
	_check(screen.arena_view.is_alt_angle(), "angle button changes the 3D camera")
	screen.restart_button.pressed.emit()
	_check(screen.sim != null and not screen.sim.is_over and screen.sim.teams["player"].size() == 1, "new duel resets the prototype")
	screen.queue_free()
	await process_frame
	if failures.is_empty():
		print("PASS test_arena_25d: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		quit(1)
