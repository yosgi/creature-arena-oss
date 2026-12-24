extends SceneTree
var failed := false
var app
var pad

func _initialize():
	run.call_deferred()

func check(value, label):
	if not value:
		printerr("FAIL ", label)
		failed = true
	else:
		print("PASS ",label)

func settle():
	# Wait for asynchronous layout changes, including the lazy picker grid.
	for i in 10:
		await process_frame

func tap(button,wake_only=false):
	print("input ",button," ",pad.enabled," ",pad.focused," scope=",pad.scope.name if is_instance_valid(pad.scope) else "-"," selected=",pad.selected.name if is_instance_valid(pad.selected) else "-")
	pad.focused = true
	if not pad.enabled and not wake_only:
		pad._connection(5,true)
	for down in [true,false]:
		var e = InputEventJoypadButton.new()
		e.device = 5
		e.button_index = button
		e.pressed = down
		root.push_input(e, true)
		await process_frame
	await settle()

func axis(a, value):
	pad.focused = true
	var e = InputEventJoypadMotion.new()
	e.device = 5
	e.axis=a
	e.axis_value=value
	root.push_input(e,true)
	await settle()

func shot(name):
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("RUMBLEFIELD_SHOTS").path_join(name+".png"))

func run():
	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	await settle()
	pad=app.get_node("DesktopPad")
	# Headless CI launchers can park the test window behind the editor.
	await create_timer(0.55).timeout
	pad.focused=true
	pad._connection(5,true)
	await settle()
	check(pad.selected != null and pad.selected.name=="SoloPractice","menu focus")
	await axis(JOY_AXIS_LEFT_Y,0.19)
	check(pad.selected.name=="SoloPractice","ignore drift")
	await axis(JOY_AXIS_LEFT_Y,0.86)
	await axis(JOY_AXIS_LEFT_Y,0)
	check(pad.selected.name=="Training","stick selects training")
	await shot("pad-menu")
	await tap(JOY_BUTTON_DPAD_DOWN)
	check(pad.selected.name=="PlayWithAFriend","d-pad")
	await tap(JOY_BUTTON_DPAD_UP)
	await tap(JOY_BUTTON_A)
	if app.session==null or not app.session.has_method("is_training"):
		printerr("failed to enter training")
		quit(1)
		return
	check(pad.selected.name=="ChoosePlayer","training")
	# Below each other in the app's wide window.
	await tap(JOY_BUTTON_DPAD_DOWN)
	check(pad.selected.name=="ChooseOpponent","choose opponent")
	await tap(JOY_BUTTON_A)
	await settle()
	check(pad.scope.name=="TrainingPicker" and str(pad.selected.name).begins_with("Dex_"),"picker")
	if pad.scope.name!="TrainingPicker":
		quit(1)
		return
	await tap(JOY_BUTTON_DPAD_RIGHT)
	await shot("pad-picker")
	var chosen = str(pad.selected.name).trim_prefix("Dex_")
	await tap(JOY_BUTTON_A)
	check(app.session.chosen.opponent==chosen,"swap opponent")
	var mode = app.session.opponent_mode
	await tap(JOY_BUTTON_X)
	check(app.session.opponent_mode!=mode,"change behavior")
	await tap(JOY_BUTTON_B)
	check(app.screen.name=="MenuScreen","back to menu")
	await tap(JOY_BUTTON_START)
	check(app.settings_panel != null,"settings")
	await tap(JOY_BUTTON_B)
	check(app.settings_panel == null,"close settings")
	await axis(JOY_AXIS_LEFT_Y,1)
	pad._connection(5,false)
	await settle()
	check(not pad.ring.visible and pad.direction==Vector2.ZERO,"disconnect")
	await tap(JOY_BUTTON_A,true)
	check(pad.ring.visible and app.screen.name=="MenuScreen","wake only")
	app._start_practice_with([],app.show_menu)
	await settle()
	await create_timer(1.4).timeout
	pad.focused = true
	pad._connection(5,true)
	await settle()
	var hud = app.screen.hud
	check(hud.has_method("pad_input") and hud.pad_hint!="","battle shortcuts")
	var first = hud._pad_slots()[0].card
	await tap(JOY_BUTTON_A)
	if first.kind == "swap":
		check(hud._pad_swap_open() and hud.pad_swap_card_id == first.card_id, "A opens swap choices")
		await tap(JOY_BUTTON_B)
		check(not hud._pad_swap_open(), "B closes swap choices")
		await tap(JOY_BUTTON_B)
	check(hud.pad_flash_until > 0, "face button routed to card")
	await shot("pad-battle")
	await tap(JOY_BUTTON_START)
	check(app.settings_panel != null,"battle options")
	await tap(JOY_BUTTON_B)
	check(app.settings_panel == null,"back to battle")
	if failed:
		quit(1)
		return
	# Ends the program with the code that brings the home window back; check.sh expects it.
	app.show_menu()
	await settle()
	root.find_child("BackHome", true, false).pressed.emit()
