extends SceneTree

const UnitView := preload("res://scripts/view/unit_view.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")

func _initialize() -> void:
	var view := UnitView.new()
	view.state = "idle"
	view.on_damaged(false)
	if view.hurt_timer != 0.0 or view.shake_timer != 0.0 or view.anim_name == "hurt" or view.flash_timer <= 0.0:
		printerr("FAIL light hit played hurt animation")
		quit(1)
		return
	view.on_damaged(true)
	if view.hurt_timer <= 0.0 or view.shake_timer <= 0.0 or view.anim_name != "hurt":
		printerr("FAIL heavy hit did not play hurt animation")
		quit(1)
		return
	if ArenaView.is_heavy_hit({"amount": 10, "max_hp": 100, "move_id": "tackle"}) \
			or not ArenaView.is_heavy_hit({"amount": 18, "max_hp": 100, "move_id": "tackle"}) \
			or not ArenaView.is_heavy_hit({"amount": 10, "max_hp": 100, "move_id": "tackle", "critical": true}) \
			or ArenaView.is_heavy_hit({"amount": 30, "max_hp": 100, "move_id": ""}):
		printerr("FAIL heavy hit classification")
		quit(1)
		return
	print("PASS test_combat_feel: light and heavy hits are distinct")
	quit(0)
