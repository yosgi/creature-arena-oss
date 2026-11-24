extends SceneTree

const Training := preload("res://scripts/app/training_session.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const Arena := preload("res://scripts/view/arena_view.gd")
const Sprites := preload("res://scripts/view/sprite_library.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FRAME := Vector2i(440, 530)
const FRAME_STRIDE := 2

var output: String

var training: Training
var view
var layers: Array
var sim
var caster
var target
var rows: Array = []
var failed: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path():
		push_error("Pass an absolute output directory after --")
		quit(1)
		return
	output = args[0]
	var preview := args.slice(1)
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("Cannot create output directory " + output)
		quit(1)
		return
	root.size = FRAME
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	Loc.set_locale("zh_CN")
	training = Training.new(Config.load_default())
	training.fixed_seed = 212
	training.start()
	var sprites := Sprites.new()
	view = Arena.new()
	root.add_child(view)
	var bg := ColorRect.new()
	bg.color = Color("111e21")
	bg.size = Vector2(FRAME)
	bg.z_index = -100
	root.add_child(bg)
	for entry in training.content.forms:
		var id := String(entry["id"])
		if not training.can_select_form(id) or not training.content.adventure_allows(training.content.family_of(id)) \
				or (not preview.is_empty() and id not in preview):
			continue
		var row := await _capture(entry, sprites)
		if row.is_empty():
			failed.append(id)
		else:
			rows.append(row)
			print("%03d %s %s [%s] %d images" % [row["dex"], id, row["move"], row["pattern"], row["frames"]])
		if rows.size() % 12 == 0:
			await process_frame
	var file := FileAccess.open(output.path_join("render-manifest.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"rows": rows, "failed": failed}, "\t"))
	file.close()
	print("Captured ", rows.size(), " cases; failed: ", failed)
	training.dispose()
	quit(0 if failed.is_empty() and not rows.is_empty() else 1)


func _capture(entry: Dictionary, sprites) -> Dictionary:
	var id := String(entry["id"])
	training.set_fighter("opponent", "blastoise" if id == "lapras" else "lapras")
	training.set_fighter("player", id)
	sim = training.sim
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	var mid := String(caster.signature_move_id)
	var move: Dictionary = training.config.move(mid)
	if mid.is_empty() or move.is_empty():
		return {}
	var pattern := String(move.get("ultimate_pattern", ""))
	var direction := Vector2(0.24, -0.97).normalized()
	var distance := clampf(float(move.get("range", 150.0)) * 0.71, 86.0, 186.0)
	if pattern in ["clones", "aura", "counter", "ring", "orbit"]:
		distance = minf(distance, 89.0)
	if pattern == "healing":
		# The restorative animation needs missing HP, while still using training damage protection.
		caster.hp = int(caster.max_hp * 0.60)
	caster.position = Vector2(264, 340) if id == "lugia" else Vector2(193, 403)
	if id == "lugia":
		direction = Vector2(0.96, -0.28).normalized()
	if id == "venusaur":
		distance = float(move.get("range", 250.0)) * 0.80
		direction = Vector2(0.42, -0.91).normalized()
	target.position = caster.position + direction * distance
	caster.facing = direction
	target.facing = -direction
	caster.state = "idle"
	target.state = "idle"
	sprites.clear_cache()
	view.setup(sim, sprites)
	view.set_field_rect(Rect2(0, 0, FRAME.x, FRAME.y))
	view.set_effect_density(0.73)
	view.set_process(false)
	layers = [view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer(), view.get("_ground_assets")]
	for layer in layers:
		layer.set_process(false)
	sim.drain_events()
	var case_dir := output.path_join(id)
	if DirAccess.make_dir_recursive_absolute(case_dir) != OK:
		return {}
	var frame := 0
	if not await _photo(case_dir, frame):
		return {}

	var point: Vector2 = caster.position if move.get("ultimate_target", "") in ["self_buff", "time_room"] or pattern == "healing" else target.position
	var windup := float(move.get("windup", 1.0))
	sim.start_signature(caster, mid, point)
	_dispatch()
	var impact_tick := -1
	var last_pulse := -1
	var max_ticks := int(ceil((windup + 6.8) / sim.tick_delta))
	for step in range(1, max_ticks + 1):
		sim.tick += 1
		sim.elapsed += sim.tick_delta
		Ultimate.tick(sim)
		sim.identity.tick(sim, sim.tick_delta)
		sim._update_projectiles()
		sim._update_telegraphs()
		for event in _dispatch():
			if event["type"] == "signature_resolved" and event.get("move_id") == mid:
				impact_tick = step
			elif event["type"] == "ultimate_pulse" and event.get("move_id") == mid:
				last_pulse = step
		if step == impact_tick and pattern == "counter":
			sim.apply_hit(target, caster, String(target.move_ids[0]))
			_dispatch()
		_update_view()
		if step % FRAME_STRIDE == 0:
			frame += 1
			if not await _photo(case_dir, frame):
				return {}
		if impact_tick > 0 and sim.ultimate_effects.is_empty() \
				and step - maxi(impact_tick, last_pulse) > 22:
			break
	if impact_tick == -1:
		return {}
	var name_zh: String = training.content.form_name(id)
	var move_zh := Loc.move_name(mid)
	Loc.set_locale("en")
	var name_en: String = training.content.form_name(id)
	var move_en := Loc.move_name(mid)
	Loc.set_locale("zh_CN")
	return {"id": id, "dex": int(entry["dex"]), "name": name_zh, "english": name_en, "move": move_zh,
		"move_en": move_en, "move_id": mid, "pattern": pattern, "frames": frame + 1,
		"frame_seconds": sim.tick_delta * float(FRAME_STRIDE)}


func _dispatch() -> Array:
	var events: Array = sim.drain_events()
	for event in events:
		view.handle_event(event)
	return events


func _update_view() -> void:
	for layer in layers:
		layer._process(sim.tick_delta)
	view._process(sim.tick_delta)


func _photo(case_dir: String, frame: int) -> bool:
	await process_frame
	await RenderingServer.frame_post_draw
	var pic := root.get_texture().get_image()
	if pic == null or pic.is_empty():
		push_error("No image for " + case_dir)
		return false
	var result := pic.save_png(case_dir.path_join("%03d.png" % frame))
	if result != OK:
		push_error("Unable to save frame in " + case_dir)
	return result == OK
