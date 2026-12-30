extends SceneTree

const GroundFx := preload("res://scripts/view/ground_fx.gd")
const EggReveal := preload("res://scripts/app/egg_reveal.gd")

class MovingView extends RefCounted:
	var position := Vector2(100, 100)
	var faint_time := -1.0
	var scale_shown := 1.0
	func is_drawable() -> bool:
		return true


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var ground := GroundFx.new()
	root.add_child(ground)
	var v := MovingView.new()
	ground.track({"a": v}, "sand", 0.016, false)
	for i in 10:
		v.position.x += 8
		ground.track({"a": v}, "sand", 0.08, false)
	assert(ground.marks.size() > 0, "walking leaves a mark")
	var count := ground.marks.size()
	v.position = Vector2(400, 400)
	ground.track({"a": v}, "sand", 0.1, false)
	assert(ground.marks.size() == count, "teleport does not paint a trail")
	for i in 50:
		ground.impact(Vector2(i, i), 1.0)
	assert(ground.marks.size() <= GroundFx.MAX_MARKS, "marks stay bounded")
	ground.impact(Vector2(200, 200), 1.0, "electric")
	assert(str(ground.marks[-1]["element"]) == "electric", "move element is retained for its ground mark")
	ground.clear()
	ground.landing(Vector2(120, 150), 52.0)
	ground.fissure(Vector2(200, 230), Vector2.RIGHT, 34.0)
	ground.wake(Vector2(100, 300), Vector2(220, 300), 42.0)
	assert(ground.marks.size() == 3 and ground.marks.back()["to"] == Vector2(220, 300), "heavy footprints follow the authored impact and path")
	_check_meshes("res://scripts")
	ground._process(1.6)
	assert(ground.marks.size() == 2, "the water trail recedes before the ground impact marks")
	ground._process(0.5)
	assert(ground.marks.is_empty(), "impact marks expire before the next exchange")
	ground.clear()
	assert(ground.marks.is_empty() and ground.tracks.is_empty(), "room reset clears marks")
	var reveal := EggReveal.new()
	reveal.tier = "rare"
	reveal.set_process(false)
	root.add_child(reveal)
	assert(reveal.ceremony_stage != null and reveal.egg_icon != null, "ceremony is built")
	reveal.advance(1.4)
	assert(reveal.egg_icon.crack > 0.0 and reveal.egg_icon.glow > 0.0, "egg cracks and glows")
	var egg: Control = reveal.egg_icon
	for dimensions in [Vector2(200, 250), Vector2(240, 300)]:
		egg.size = dimensions
		var outline: PackedVector2Array = egg._outline(dimensions * 0.5, dimensions.x * 0.4, dimensions.y * 0.44)
		var bottom: Vector2 = outline[20]
		var top: Vector2 = outline[0]
		for angle in [-0.18, 0.0, 0.18]:
			egg.wobble = angle
			var motion: Transform2D = egg.shell_transform()
			assert((motion * bottom).distance_to(bottom) < 0.001, "hatch shell keeps its bottom planted after resizing")
			assert(is_zero_approx(egg.rotation), "hatch does not rotate its layout or ground shadow")
			if angle != 0.0:
				assert(absf((motion * top).x - top.x) > 20.0, "hatch still visibly rocks its upper shell")
	print("PASS test_visual_polish")
	quit(0)


# The engine leaves the transform of draw_mesh out when it asks whether a node is on the picture: whatever is placed with it is
# gone once the origin is off screen, and no test without a real picture sees that. Place it with draw_set_transform.
func _check_meshes(folder: String) -> void:
	for sub in DirAccess.get_directories_at(folder):
		_check_meshes(folder.path_join(sub))
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".gd"):
			for call in FileAccess.get_file_as_string(folder.path_join(file)).split("draw_mesh(").slice(1):
				assert("Transform2D.IDENTITY" in call.get_slice("\n", 0), "%s: draw_mesh gets no transform but Transform2D.IDENTITY" % file)
