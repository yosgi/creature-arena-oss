extends SceneTree
# Native rendering review of the actual result HUD at phone sizes.
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const AV := preload("res://scripts/view/arena_view.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := "/tmp/arena-report-preview"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	var cfg = BC.load_default()
	var sim = BS.new(cfg, 9907, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["pikachu", "eevee", "squirtle"]},
		{"side": "opponent", "roster": ["bulbasaur", "charmander", "rattata"]}]})
	for side in sim.sides: sim.set_tactics(side, true)
	for tick in 30 * 480:
		if sim.is_over: break
		sim.step()
		sim.drain_events()
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		var vp := SubViewport.new()
		vp.size = Vector2i(390, 669)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var bg := ColorRect.new()
		bg.color = Color("132831")
		bg.size = Vector2(390, 669)
		vp.add_child(bg)
		var arena = AV.new()
		vp.add_child(arena)
		arena.setup(sim, null)
		var hud = HUD.new()
		vp.add_child(hud)
		await process_frame
		hud.setup(sim, "player")
		hud.set_arena_view(arena)
		hud.skip_result_intro()
		hud._press_result_button(hud.get_result_details_rect().get_center())
		for i in 4: await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png(out.path_join("report-" + locale + ".png"))
		hud._press_result_button(hud.get_result_details_rect().get_center())
		for i in 3: await process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(out.path_join("overview-" + locale + ".png"))
		if sim.winner in sim.sides:
			hud.setup(sim, str(sim.winner))
			arena.set_viewer_side(str(sim.winner))
			hud.skip_result_intro()
			for i in 4: await process_frame
			await RenderingServer.frame_post_draw
			vp.get_texture().get_image().save_png(out.path_join("victory-" + locale + ".png"))
		vp.queue_free()
		await process_frame
	print("Saved actual battle reports to ", out)
	quit(0)
