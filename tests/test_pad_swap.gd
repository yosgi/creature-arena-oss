extends SceneTree

const PadHud := preload("res://scripts/ui/pad_battle_hud.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
var failures: Array[String] = []
var requests: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(720, 1280)
	root.add_child(vp)
	var arena := ArenaView.new()
	var hud := PadHud.new()
	vp.add_child(arena)
	vp.add_child(hud)
	await process_frame
	var sim = MockSim.new(1, 0.0, {}, {})
	sim.drain_events()
	arena.setup(sim, null)
	arena.set_viewer_side("player")
	hud.setup(sim, "player")
	hud.set_arena_view(arena)
	hud.card_play_requested.connect(func(cid, target):
		requests.append([cid, target])
		sim.play_card("player", cid, target)
		for ev in sim.drain_events():
			hud.handle_event(ev)
			arena.handle_event(ev))
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	await process_frame
	_check(not hud.signature_slot_unlocked(), "unevolved starter has no signature slot")
	sim.evolve_unit("player_0")
	for ev in sim.drain_events():
		hud.handle_event(ev)
		arena.handle_event(ev)
	await process_frame
	_check(hud.signature_slot_unlocked(), "final form unlocks signature slot")

	hud.pad_input({"a": true})
	_check(hud._pad_swap_open(), "swap opens target choices")
	_check(hud.pad_swap_ids == ["player_1", "player_2"], "both reserves are selectable")
	_check(requests.is_empty(), "opening menu cannot spend energy")
	hud.pad_input({"b": true})
	_check(not hud._pad_swap_open() and requests.is_empty(), "B cancels without swapping")

	hud.pad_input({"a": true})
	hud.pad_input({"a": true})
	_check(requests.size() == 1 and requests[0][1] == {"unit_id":"player_1"}, "choose teammate two")
	_check(str(sim.active["player"]) == "player_1", "teammate two enters")
	sim.settle()
	for i in 100:
		sim.advance(1.0 / 30.0)
	for ev in sim.drain_events():
		hud.handle_event(ev)
		arena.handle_event(ev)
	sim.settle()
	await process_frame
	hud.pad_input({"a": true})
	_check(hud.pad_swap_ids == ["player_0", "player_2"], "while two is active, one and three are shown")
	hud.pad_input({"x": true})
	_check(requests.size() == 2 and requests[1][1] == {"unit_id":"player_2"}, "X explicitly selects teammate three")
	_check(str(sim.active["player"]) == "player_2", "teammate three enters instead of one")
	_check(not hud._pad_swap_open(), "selection menu closes after success")
	for message in failures:
		printerr("FAIL: ", message)
	if failures.is_empty():
		print("PASS: pad swap menu, cancel, 1 → 2 → 3")
	vp.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
