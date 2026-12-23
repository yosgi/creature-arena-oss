extends SceneTree

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const MockSim := preload("res://tests/support/ui_mock_sim.gd")

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _tap(hud, pos: Vector2) -> void:
	hud.call("_on_pointer_down", "touch", 0, pos)
	hud.call("_on_pointer_up", "touch", 0, pos)


func _run() -> void:
	var solo = MockSim.new()
	solo.clear_hand("player")
	solo.set_pokeballs("player", 5)
	var shield: Dictionary = solo.give_card("player", "shield")
	var hud = BattleHud.new()
	hud.size = Vector2(720, 1280)
	hud.setup(solo, "player")
	hud.set_tutorial_steps(0, true)
	_check(str(hud.call("_tutorial_card").get("kind", "")) == "shield", "solo tutorial points to a playable shield")
	var tutorial_bits: Array[int] = []
	hud.tutorial_step_completed.connect(func(bit: int) -> void: tutorial_bits.append(bit))
	var requests: Array = []
	hud.card_play_requested.connect(func(id: String, target: Dictionary) -> void: requests.append([id, target]))
	_tap(hud, hud.get_card_rect(str(shield["card_id"])).get_center())
	_check(requests == [[str(shield["card_id"]), {"unit_id": str(solo.active["player"])}]], "solo shield tap plays on active")
	hud.handle_event({"type": "card_played", "side": "player", "kind": "shield", "card_id": shield["card_id"]})
	_check(tutorial_bits == [1] and hud.get_result_report_text().contains("Cards 1"), "successful card updates first-use tip and report")
	hud.handle_event({"type": "battle_ended", "winner": "opponent", "reason": "knockout", "time": 80.0})
	_check(hud.get_result_advice_text().contains("cards sooner"), "defeat report offers a contextual suggestion")
	_check(is_equal_approx(hud.get_field_rect().position.y, 96.0), "solo compact scoreboard and ticker")

	var duo = MockSim.new(1, 0.0, {}, MockSim.default_match_2v2())
	duo.clear_hand("a1")
	duo.set_pokeballs("a1", 5)
	var duo_shield: Dictionary = duo.give_card("a1", "shield")
	var duo_hud = BattleHud.new()
	duo_hud.size = Vector2(360, 640)
	duo_hud.setup(duo, "a1")
	var duo_requests: Array = []
	duo_hud.card_play_requested.connect(func(id: String, target: Dictionary) -> void: duo_requests.append([id, target]))
	_check(is_equal_approx(duo_hud.get_field_rect().position.y, 48.0), "2v2 scoreboard and ticker fit on phone")
	_tap(duo_hud, duo_hud.call("_info_toggle_rect").get_center())
	_check(bool(duo_hud.get("_info_open")), "left drawer opens")
	var pings: Array[String] = []
	duo_hud.team_ping_requested.connect(func(kind: String) -> void: pings.append(kind))
	_tap(duo_hud, (duo_hud.call("_team_ping_rects")["focus"] as Rect2).get_center())
	_tap(duo_hud, (duo_hud.call("_team_ping_rects")["focus"] as Rect2).get_center())
	_check(pings == ["focus"], "team ping button has local cooldown")
	var mate_rect: Rect2 = duo_hud.get_status_card_rect("mate")
	_check(mate_rect.end.x <= 360.0 and mate_rect.end.y < duo_hud.get_field_rect().end.y, "drawer cards fit field")
	_tap(duo_hud, duo_hud.get_card_rect(str(duo_shield["card_id"])).get_center())
	_check(duo_requests.is_empty() and not (duo_hud.get("_armed_card") as Dictionary).is_empty(), "2v2 shield tap selects target")
	_tap(duo_hud, mate_rect.get_center())
	_check(duo_requests == [[str(duo_shield["card_id"]), {"unit_id": str(duo.active["a2"])}]], "2v2 shield targets teammate active")
	_tap(duo_hud, duo_hud.call("_info_toggle_rect").get_center())
	_check(not bool(duo_hud.get("_info_open")), "left drawer closes")
	hud.free()
	duo_hud.free()

	if failures.is_empty():
		print("PASS test_mobile_battle_hud")
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL ", failure)
		quit(1)
