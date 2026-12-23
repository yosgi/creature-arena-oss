extends SceneTree

# Rendered review of the real sprites, not a new art asset.
# godot --path . -s res://tests/demos/combat_expression_demo.gd -- --out=/tmp/combat-expression
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UV := preload("res://scripts/view/unit_view.gd")
const SL := preload("res://scripts/view/sprite_library.gd")

class Preview extends Node2D:
	var rows: Array = []
	var frame := 0
	var caption := "READY"
	var font: Font = ThemeDB.fallback_font

	func step(index: int) -> void:
		frame = index
		caption = "READY" if index < 24 else ("PREPARE" if index < 42 else ("RELEASE / RECOVER" if index < 54 else ("HEAVY HIT" if index >= 75 and index < 88 else "SETTLE")))
		for row in rows:
			var u = row.unit
			var v = row.view
			u.state = "idle"
			if index >= 24 and index <= 42:
				u.state = "attacking"
			if index == 24:
				v.on_attack_started("preview", "", 0.6, row.kind)
			if index == 42:
				v.on_attack_released("preview")
			if index == 75:
				v.on_damaged(true, Vector2.RIGHT)
				v.hit_stop(0.055)
			if index >= 75 and index < 84:
				u.state = "hurt"
			v.update(1.0 / 30.0, u)
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1120, 620), Color("101e29"))
		draw_string(font, Vector2(36, 49), "POKEMON  /  COMBAT MOTION", HORIZONTAL_ALIGNMENT_LEFT, -1, 27, Color("eceddc"))
		draw_string(font, Vector2(36, 80), "Existing sprites. Four reusable movement templates.", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("8fa9ae"))
		for i in rows.size():
			var x := 20.0 + i * 275.0
			draw_style_box(panel(), Rect2(x, 112, 255, 398))
			draw_string(font, Vector2(x + 18, 145), rows[i].label, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color("e1c378"))
			draw_string(font, Vector2(x + 18, 172), rows[i].family.capitalize(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("9bb5b8"))
			var v = rows[i].view
			draw_line(Vector2(x + 25, 388), Vector2(x + 230, 388), Color("354b50"), 1)
			v.draw_ground(self, Color("6bd7c1"))
			v.draw_sprite(self, float(frame) / 30.0)
			draw_string(font, Vector2(x + 18, 461), rows[i].kind.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("91a7ac"))
			draw_string(font, Vector2(x + 18, 489), "Ground anchor stays fixed", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("728d94"))
		draw_rect(Rect2(36, 543, 1048, 4), Color("263f47"))
		draw_rect(Rect2(36, 543, 1048.0 * float(frame) / 107.0, 4), Color("61d4bd"))
		draw_string(font, Vector2(36, 585), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("eceddc"))
		draw_string(font, Vector2(560, 585), "Pose only / combat timing unchanged", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("8fa9ae"))

	func panel() -> StyleBoxFlat:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("1b303b")
		style.border_color = Color("39505a")
		style.set_border_width_all(1)
		style.set_corner_radius_all(12)
		return style

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := "/tmp/combat-expression"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1120, 620)
	root.content_scale_size = Vector2i(1120, 620)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var preview := Preview.new()
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(preview)
	var cfg = BC.load_default()
	var library = SL.new()
	var families := ["pikachu", "snorlax", "gastly", "pidgey"]
	var labels := ["LIGHT", "HEAVY", "FLOATING", "FLYING"]
	for i in 4:
		var family: String = families[i]
		var sim = BS.new(cfg, 100, {}, {"mode": "1v1", "seats": [
			{"side": "player", "roster": [family]}, {"side": "opponent", "roster": ["squirtle"]}]})
		var unit = sim.get_active_unit("player")
		unit.state = "idle"
		unit.position = Vector2(145 + i * 275, 375)
		unit.facing = Vector2.RIGHT
		var view = UV.new()
		view.init_from_unit(unit, library.get_for_creature(cfg.creature(family)))
		preview.rows.append({"unit": unit, "view": view, "sim": sim, "family": family, "label": labels[i], "kind": "melee" if i < 2 else "projectile"})
	for i in 108:
		preview.step(i)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/frame_%03d.png" % [out, i])
	print("Rendered combat motion frames to ", out)
	quit()
