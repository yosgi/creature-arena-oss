extends SceneTree

# Run with the packaged binary, never export the test driver with the game.
func _initialize() -> void:
	check_desktop.call_deferred()

func capture(label: String) -> void:
	for frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := OS.get_environment("RUMBLEFIELD_SHOTS").path_join(label + ".png")
	if root.get_texture().get_image().save_png(path) != OK:
		quit(2)

func check_desktop() -> void:
	var app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	await capture("menu")
	for control in ["StoryAdventure","SoloPractice","Training","MoveGallery","PlayWithAFriend"]:
		var button := root.find_child(control, true, false)
		if not button or not button.is_visible_in_tree():
			printerr("Missing button ", control)
			quit(1)
			return
	root.find_child("Training",true,false).pressed.emit()
	await create_timer(1.5).timeout
	await capture("training")
	if not app.session or not app.session.sim:
		quit(1)
		return
	print("PASS: desktop menu and training")
	quit()
