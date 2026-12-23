extends SceneTree

class PadHud extends "res://scripts/ui/pad_battle_hud.gd":
	var fake_hand = null
	func _hand() -> Array:
		return super._hand() if fake_hand == null else fake_hand

const MockSim := preload("res://tests/support/ui_mock_sim.gd")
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
	# With a shared keyboard the cards show the real keys; back on a pad they show A, B, X, Y.
	hud.pad_input({"hint": "", "names": {"a": "K", "lb": "U"}})
	_check(hud._pad_name("a") == "K" and hud._pad_name("lb") == "U" and hud._pad_name("x") == "X", "keyboard key names")
	hud.pad_input({"hint": "", "names": {}})
	_check(hud._pad_name("a") == "A" and hud._pad_name("lb") == "LB", "pad key names")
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
	# Buttons follow the kind of card, whatever its slot: a lone shield stays on B and leaves A
	# empty.
	var cards := func(kinds: Array) -> Dictionary:
		hud.fake_hand = []
		for i in kinds.size():
			hud.fake_hand.append({"card_id": "c%d" % i, "def_id": kinds[i], "kind": kinds[i], "arg": "", "unit_id": "", "move_id": ""})
		var out := {}
		var keys: Dictionary = hud._pad_layout()["keys"]
		for key in keys:
			out[key] = str(keys[key]["card"]["kind"])
		return out
	_check(cards.call(["shield"]) == {"b": "shield"}, "a lone shield stays on B and A stays empty")
	_check(cards.call(["swap", "partner", "shield"]) == {"a": "swap", "b": "shield", "x": "partner"}, "shield keeps B in any position")
	_check(cards.call(["evolve", "swap", "shield", "partner"]) == {"a": "swap", "b": "shield", "x": "evolve", "y": "partner"}, "swap keeps A in any position")
	_check(cards.call(["swap", "shield", "shield"]) == {"a": "swap", "b": "shield", "x": "shield"}, "a second shield moves to X")
	_check(cards.call(["partner", "partner", "shield", "partner"]) == {"b": "shield", "x": "partner", "y": "partner"}, "fixed keys are kept beside a paged group")
	_check(hud._pad_layout()["pages"] == 2, "extra cards open a second group")
	hud.pad_input({"nav": "right"})
	_check(hud._pad_layout()["keys"].keys() == ["b", "x"], "second group keeps the shield on B")
	hud.fake_hand = null
	for message in failures:
		printerr("FAIL: ", message)
	if failures.is_empty():
		print("PASS: pad swap menu, cancel, 1 → 2 → 3, keys follow card kinds")
	vp.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
