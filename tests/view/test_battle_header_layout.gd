extends SceneTree

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const MockSim := preload("res://tests/support/ui_mock_sim.gd")

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for dimensions in [Vector2(720, 1280), Vector2(360, 640)]:
		_check_layout(dimensions, "1v1")
		_check_layout(dimensions, "2v2")
	if not failed:
		print("PASS test_battle_header_layout")
	quit(1 if failed else 0)


func _check_layout(dimensions: Vector2, mode: String) -> void:
	var hud := BattleHud.new()
	hud.size = dimensions
	var sim = MockSim.new(1, 0.0, {}, MockSim.default_match_2v2()) if mode == "2v2" else MockSim.new()
	hud.setup(sim, "a1" if mode == "2v2" else "player")
	var timer: Rect2 = hud._top_timer_rect()
	var field: Rect2 = hud.get_field_rect()
	var expected_top: float = (BattleHud.TOP_H_2V2 if mode == "2v2" else BattleHud.TOP_H) * minf(dimensions.x / BattleHud.BASE_W, dimensions.y / BattleHud.BASE_H) + BattleTicker.height_for(dimensions)
	_assert(is_equal_approx(field.position.y, expected_top), "%s %s: field top" % [mode, dimensions])
	for side in sim.sides:
		var card: Rect2 = hud.get_player_card_rect(str(side))
		_assert(card.size.x > 0.0 and card.position.x >= 0.0 and card.end.x <= dimensions.x,
			"%s %s: %s card fits width" % [mode, dimensions, side])
		_assert(not card.intersects(timer), "%s %s: %s stays clear of timer" % [mode, dimensions, side])
		if mode == "2v2":
			# The four status cards open from the left edge, below the header and inside the arena
			_assert(card.position.y >= field.position.y and card.end.y <= field.end.y,
				"%s %s: %s card sits inside the field below the header" % [mode, dimensions, side])
		else:
			_assert(card.end.y <= field.position.y, "%s %s: %s card stays in the header" % [mode, dimensions, side])
		for unit_id in sim.teams[side]:
			_assert(card.has_point(hud.get_team_dot_center(str(unit_id))),
				"%s %s: %s ball stays in its card" % [mode, dimensions, unit_id])
	hud.free()


func _assert(ok: bool, label: String) -> void:
	if not ok:
		printerr(label)
		failed = true
