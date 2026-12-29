extends SceneTree

# The hand on a phone held upright (JourneyHud): the switch is one press and brings in the framed reserve.

const MockSim := preload("res://tests/support/ui_mock_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const JourneyHud := preload("res://adventure/battle/battle_client.gd").JourneyHud
const BattleText := preload("res://scripts/ui/battle_text.gd")

var failures := 0
var checks := 0
var played: Array = []
var told: Array = []


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_run.call_deferred()


func _tap(hud, at: Vector2) -> void:
	hud._on_pointer_down("touch", 0, at)
	hud._on_pointer_up("touch", 0, at)


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(720, 1280)
	root.add_child(vp)
	var arena := ArenaView.new()
	var hud := JourneyHud.new()
	vp.add_child(arena)
	vp.add_child(hud)
	await process_frame
	var sim = MockSim.new(1, 0.0, {}, {})
	sim.drain_events()
	arena.setup(sim, null)
	arena.set_viewer_side("player")
	hud.setup(sim, "player")
	hud.set_arena_view(arena)
	hud.tell = func(uid): told.append(uid)
	hud.card_play_requested.connect(func(_id, target): played.append(target))
	sim.set_pokeballs("player", 5)
	await process_frame
	await process_frame
	var card: Dictionary = hud._hand().filter(func(c): return c["kind"] == "swap")[0]
	_check(hud.framed == "player_1" and not hud.chosen and told.is_empty(), "it opens on the next in the team and tells nobody")
	_check(hud.tabs().keys() == ["player_1", "player_2"], "both reserves can be tapped: %s" % [hud.tabs().keys()])
	for box in hud.tabs().values():
		_check(hud._has_point(box.get_center()) and not hud.get_hand_area().intersects(box), "a reserve stands above the hand and hears the finger")
	_check(BattleText.resolve(hud._card_face_name_ref(card)).contains(BattleText.resolve(hud._unit_ref("player_1"))), "the card names who comes")
	hud.pad_input({"nav": "right"})
	_check(hud.framed == "player_2" and told == ["player_2"] and played.is_empty(), "right frames the other one")
	hud.pad_input({"nav": "right"})
	_check(hud.framed == "player_1", "and comes round again")
	_tap(hud, hud.tabs()["player_2"].get_center())
	_check(hud.framed == "player_2" and hud.chosen and played.is_empty(), "a tap on a reserve frames it and plays nothing")
	_check(hud._face_targets(card).map(func(e): return e["unit_id"]) == ["player_2"], "the card shows this one alone")
	_tap(hud, hud.lit_slot("swap").get_center())
	_check(played == [{"unit_id": "player_2"}], "one tap on the card brings it in: %s" % [played])
	hud._pending.clear()
	played.clear()
	hud.pad_input({"a": true})
	_check(played == [{"unit_id": "player_2"}] and not hud._pad_swap_open(), "so does one press")
	# The framed one is on the field now: the frame goes on, and the page hears it.
	sim.active["player"] = "player_2"
	sim.units["player_2"].state = "idle"
	sim.units["player_0"].state = "benched"
	told.clear()
	hud.follow()
	_check(hud.framed == "player_0" and told == ["player_0"], "after the switch the next one is framed: %s %s" % [hud.framed, told])
	# What the referee remembers after a reload.
	hud._picked_at = -INF
	hud.known({"unit": "player_1", "n": 4})
	_check(hud.framed == "player_1" and hud.chosen, "a remembered choice is taken up")
	hud.known({"unit": "player_0", "n": 3})
	_check(hud.framed == "player_1", "an older word is not")
	hud.choose("player_0")
	hud.known({"unit": "player_1", "n": 5})
	_check(hud.framed == "player_0", "nor an answer that was on its way while the player chose")
	# On a wide screen the page has the hand: nothing of it lies on the field.
	_check(not hud.tabs().is_empty(), "upright the reserves are there")
	hud.page_hand = true
	_check(hud.tabs().is_empty(), "beside a hand in the page they are not")
	hud.tandem = {"on": true, "first": "", "left": 0.0}
	_check(not hud._tandem_on(), "nor the frame of the double ultimate")
	hud.tandem = {}
	hud.page_hand = false
	# Both ultimates at once: the slot can be pressed although it is not charged, but only with the offer and once.
	var ids := []
	var note := func(id, _target): ids.append(id)
	hud.card_play_requested.connect(note)
	for _n in 3:
		sim.evolve_unit("player_2")
	sim.grant_signature("player_2")
	sim.units["player_2"].signature_charge = 0.3
	sim.units["player_2"].signature_cooldown = 60.0
	await process_frame
	var slot: Vector2 = hud.get_signature_slot_rect().get_center()
	hud.tandem = {"on": false, "first": "", "left": 0.0}
	_tap(hud, slot)
	hud.pad_input({"lb": true})
	_check(ids.is_empty(), "without the offer an uncharged one does nothing: %s" % [ids])
	hud.tandem = {"on": true, "first": "", "left": 0.0}
	_tap(hud, slot)
	_check(ids.size() == 1, "a tap answers the offer: %s" % [ids])
	hud.tandem = {"on": true, "first": "friend", "left": 0.5}
	hud.pad_input({"lb": true})
	_check(ids.size() == 2, "so does the controller")
	hud.tandem = {"on": true, "first": "me", "left": 0.5}
	_tap(hud, slot)
	hud.pad_input({"lb": true})
	_check(ids.size() == 2, "whoever waits already presses nothing more")
	hud.tandem = {}
	hud.card_play_requested.disconnect(note)
	hud._pending.clear()
	# One reserve left, then none.
	sim.units["player_0"].hp = 0
	sim.units["player_0"].state = "fainted"
	hud.follow()
	_check(hud.framed == "player_1" and hud.tabs().is_empty(), "with one reserve there is nothing to choose")
	sim.units["player_1"].hp = 0
	sim.units["player_1"].state = "fainted"
	hud.follow()
	played.clear()
	hud._pending.clear()
	_tap(hud, hud.lit_slot("swap").get_center())
	_check(hud.framed == "" and played.is_empty() and not hud._tip.is_empty(), "without one the card says why")
	if failures == 0:
		print("PASS journey swap: %d checks" % checks)
	vp.queue_free()
	await process_frame
	quit(1 if failures else 0)
