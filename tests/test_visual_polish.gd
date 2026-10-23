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
	assert(ground.marks.is_empty() and ground.tracks.is_empty(), "room reset clears marks")
	var reveal := EggReveal.new()
	reveal.tier = "rare"
	reveal.set_process(false)
	root.add_child(reveal)
	assert(reveal.ceremony_stage != null and reveal.egg_icon != null, "ceremony is built")
	reveal.advance(1.4)
	assert(reveal.egg_icon.crack > 0.0 and reveal.egg_icon.glow > 0.0, "egg cracks and glows")
	print("test_visual_polish: OK")
	quit(0)
