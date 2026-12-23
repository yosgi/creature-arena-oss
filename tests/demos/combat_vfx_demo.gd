extends SceneTree

# Render representative battle effects with the real ArenaView.
# godot --path . -s res://tests/demos/combat_vfx_demo.gd -- --out=/tmp/combat-vfx
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UiMock := preload("res://tests/support/ui_mock_sim.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := "/tmp/combat-vfx"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(720, 864)
	root.content_scale_size = Vector2i(720, 864)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	for scene in ["fire", "water", "electric", "contact", "support"]:
		var sim = UiMock.new()
		sim.drain_events()
		var player = sim.units["player_0"]
		var opponent = sim.units["opponent_0"]
		player.position = Vector2(240, 400 if scene in ["fire", "water", "electric"] else 230)
		opponent.position = Vector2(240, 180)
		player.state = "idle"
		opponent.state = "idle"
		var view := ArenaView.new()
		root.add_child(view)
		view.setup(sim, SpriteLibrary.new())
		view.set_field_rect(Rect2(0, 0, 720, 864))
		view.set_process(false)
		var layers := [view.get_effect_layer(), view.get_pixel_effect_layer(), view.get("_ground_assets")]
		for layer in layers:
			layer.set_process(false)
		view._process(1.0 / 30.0)
		if scene in ["fire", "water", "electric"]:
			var mid: String = {"fire": "ember", "water": "water_gun", "electric": "thunder_shock"}[scene]
			sim.projectiles.append({"id": "preview", "owner_id": "player_0", "move_id": mid,
				"position": Vector2(240, 290), "velocity": Vector2.UP * 300.0})
		elif scene == "contact":
			view.handle_event({"type": "damage", "source_id": "player_0", "target_id": "opponent_0",
				"move_id": "tackle", "amount": 18, "max_hp": 100, "effectiveness": 1.0})
		else:
			view.handle_event({"type": "skill_used", "unit_id": "player_0", "target_id": "player_0",
				"move_id": "agility", "kind": "status"})
		view._process(1.0 / 30.0)
		for layer in layers:
			layer._process(1.0 / 30.0)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join(scene + ".png"))
		if scene == "contact":
			for i in 8:
				view._process(1.0 / 30.0)
				for layer in layers:
					layer._process(1.0 / 30.0)
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("contact_followthrough.png"))
		view.free()
		await process_frame
	print("Rendered battle effects to ", out)
	quit()
