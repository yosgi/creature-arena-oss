extends SceneTree

# Two ultimates at once (scripts/battle/tandem.gd): when it is offered, what the first press waits for, and that one pair of
# presses gives one pair of ultimates and one emptied charge each.

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const Tandem := preload("res://scripts/battle/tandem.gd")
const TimedPress := preload("res://scripts/battle/timed_press.gd")
const US := ["a1", "a2"]

var failures := 0
var checks := 0
var config


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", what)


# Two trainers against one, everybody fully grown, no AI plays cards; charges of a1 and a2 as given.
func _sim(one := 1.0, two := 0.4):
	var sim = BS.new(config, 9, {}, {"mode": "2v1", "seats": [{"side": "a1", "roster": ["charmander", "squirtle"]}, {"side": "b1", "roster": ["bulbasaur", "squirtle"]},
		{"side": "a2", "roster": ["squirtle", "bulbasaur"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		for uid in sim.teams[side]:
			var u = sim.units[uid]
			sim._apply_seat_bonus(u, sim.config.creature(u.creature_id), {"start_stage": 3, "stat_mult": {"hp": 40.0, "attack": 0.1, "defense": 1.0}})
	for n in 40:
		sim.step()
	sim.units["a1_0"].signature_charge = one
	sim.units["a2_0"].signature_charge = two
	for side in US:
		sim.rules.ensure_signature_cards(sim, side)
	for uid in ["a1_0", "a2_0"]:
		sim.units[uid].signature_cooldown = 0.0
	sim.drain_events()
	return sim


func _went(sim) -> Array:
	return sim.drain_events().filter(func(ev): return ev.type == "card_played" and ev.kind == "signature").map(func(ev): return ev.side)


# Goes on until the waiting is over, and says who used their ultimate.
func _wait(sim, tandem, people := US, seconds := 1.5) -> Array:
	var out := []
	var end: float = sim.elapsed + seconds
	while sim.elapsed < end:
		tandem.tick(sim, people)
		out.append_array(_went(sim))
		sim.step()
	return out


func _initialize() -> void:
	config = BC.load_default().for_adventure()
	_test_offer()
	_test_together()
	_test_alone()
	_test_in_the_wait()
	_test_messages()
	_test_nobody_presses()
	_test_against_the_clock()
	_test_a_last_blow_in_the_wait()
	if failures == 0:
		print("PASS tandem: %d checks" % checks)
	quit(1 if failures else 0)


func _test_offer() -> void:
	_check(Tandem.offered(_sim(), US) and Tandem.offered(_sim(0.1, 1.0), US), "one charged ultimate is enough, whoever has it")
	_check(not Tandem.offered(_sim(0.9, 0.9), US), "none is not")
	_check(not Tandem.offered(_sim(), ["a1"]) and not Tandem.offered(_sim(), []), "alone, or with a friend who is away, there is none")
	_check(not Tandem.offered(_sim(), ["a1", "b1"]), "nor with an opponent")
	var sim = _sim()
	sim.units["a2_0"].evolution_stage = 2
	_check(not Tandem.offered(sim, US), "nor with a partner that has no ultimate")
	sim = _sim()
	sim.units["a1_0"].hp = 0
	_check(not Tandem.offered(sim, US), "nor when the leader has fainted")
	sim = _sim()
	sim.units["a2_0"].state = "entering"
	_check(not Tandem.offered(sim, US), "nor while the partner is coming in")
	sim = _sim()
	sim.units["a1_1"].evolution_stage = 2
	sim.rules.sides["a1"]["pokeballs"] = 5
	_check(sim.play_card("a1", "a1_swap", {"unit_id": "a1_1"}) and not Tandem.offered(sim, US), "when the leader is swapped out the offer ends")
	for n in 120:
		sim.step()
	sim.rules.sides["a1"]["pokeballs"] = 5
	_check(not Tandem.offered(sim, US) and sim.play_card("a1", "a1_swap", {"unit_id": "a1_0"}), "it stays away with a creature that is not grown")
	for n in 40:
		sim.step()
	sim.units["a1_0"].signature_charge = 1.0
	_check(Tandem.offered(sim, US), "and is there again when the leader is back")


func _test_together() -> void:
	for row in [[1.0, 0.4, "a1"], [1.0, 0.4, "a2"], [1.0, 1.0, "a1"], [0.0, 1.0, "a1"]]:
		for gap in [0.0, 0.5]:
			var sim = _sim(row[0], row[1])
			var tandem = Tandem.new()
			var second: String = "a2" if row[2] == "a1" else "a1"
			_check(tandem.press(sim, US, row[2]) and _went(sim).is_empty(), "the first press waits")
			var shown: Dictionary = tandem.state(sim, US)
			_check(shown.on and shown.first == row[2] and absf(shown.left - Tandem.WAIT) < 0.01, "and both see who waits and how long: %s" % [shown])
			var early := _wait(sim, tandem, US, gap)
			_check(early.is_empty() and tandem.press(sim, US, second), "the second answers after %s s" % gap)
			var went := _went(sim)
			went.sort()
			_check(went == US, "both go in the same step, %s: %s" % [row, went])
			_check(sim.units["a1_0"].signature_charge == 0.0 and sim.units["a2_0"].signature_charge == 0.0, "both begin from nothing")
			var casts: Array = sim.telegraphs.filter(func(t): return str(t.unit_id) in ["a1_0", "a2_0"] and not t.has("pattern"))
			_check(casts.size() == 2, "both are on the field at once: %d" % casts.size())
			_check(not tandem.state(sim, US).on and _wait(sim, tandem, US, 3.0).is_empty(), "and nothing goes twice")


func _test_alone() -> void:
	var sim = _sim(1.0, 0.4)
	var tandem = Tandem.new()
	tandem.press(sim, US, "a1")
	var began: float = sim.elapsed
	while sim.elapsed < began + 2.0 and _went(sim).is_empty():
		tandem.tick(sim, US)
		if not sim.telegraphs.is_empty() and sim.telegraphs.any(func(t): return str(t.unit_id) == "a1_0"):
			break
		sim.step()
	_check(absf(sim.elapsed - began - Tandem.WAIT - Tandem.ON_THE_WAY) < 0.05, "a charged one goes alone when the time is over: after %s s" % (sim.elapsed - began))
	_check(sim.units["a1_0"].signature_charge == 0.0 and sim.units["a2_0"].signature_charge >= 0.4, "the friend keeps their charge")
	sim = _sim(1.0, 0.4)
	tandem = Tandem.new()
	tandem.press(sim, US, "a2")
	_check(_wait(sim, tandem).is_empty(), "one that was not charged does not go")
	_check(sim.units["a2_0"].signature_charge >= 0.4 and sim.units["a1_0"].signature_charge >= 1.0, "and nobody loses anything")


func _test_in_the_wait() -> void:
	# What happens to the friend or to the first one while the press waits -> who goes.
	var cases := {
		"the friend faints": [func(sim): sim.units["a2_0"].hp = 0, US, ["a1"]],
		"the friend swaps": [func(sim): sim.rules.sides["a2"]["pokeballs"] = 5; sim.play_card("a2", "a2_swap", {"unit_id": "a2_1"}), US, ["a1"]],
		"the friend drops out": [func(_sim): pass, ["a1"], ["a1"]],
		"the first one faints": [func(sim): sim.units["a1_0"].hp = 0, US, []],
		"the first one drops out": [func(_sim): pass, ["a2"], ["a1"]],
	}
	for name in cases:
		var sim = _sim(1.0, 0.4)
		var tandem = Tandem.new()
		tandem.press(sim, US, "a1")
		_wait(sim, tandem, US, 0.3)
		cases[name][0].call(sim)
		var began: float = sim.elapsed
		var went := _wait(sim, tandem, cases[name][1], 0.1)
		_check(went == cases[name][2], "%s: %s goes, not %s" % [name, cases[name][2], went])
		_check(not tandem.state(sim, cases[name][1]).on, "%s: the offer is gone at once" % name)
		tandem.press(sim, cases[name][1], "a2")
		_check(not "a2" in _went(sim), "%s: a late answer of the friend sets nothing off" % name)
	# Uncharged, and the friend who had the charge goes away: nothing.
	var sim = _sim(1.0, 0.4)
	var tandem = Tandem.new()
	tandem.press(sim, US, "a2")
	_check(_wait(sim, tandem, ["a2"], 0.3).is_empty() and sim.units["a2_0"].signature_charge >= 0.4, "the uncharged one alone does nothing")


func _test_messages() -> void:
	var sim = _sim(1.0, 0.4)
	var tandem = Tandem.new()
	tandem.press(sim, US, "a1")
	var until: float = tandem._first["until"]
	_wait(sim, tandem, US, 0.4)
	_check(tandem.press(sim, US, "a1") and tandem._first["until"] == until and _went(sim).is_empty(), "the same press again waits no longer and sets nothing off")
	tandem.press(sim, US, "a2")
	_check(_went(sim).size() == 2, "the friend's press sets both off")
	_check(not tandem.press(sim, US, "a2") and not tandem.press(sim, US, "a1") and _went(sim).is_empty(), "both presses again are nothing")
	sim = _sim(1.0, 0.4)
	tandem = Tandem.new()
	tandem.press(sim, US, "a1")
	_check(_wait(sim, tandem, US, 1.3) == ["a1"], "the time is over")
	_check(not tandem.press(sim, US, "a2") and _went(sim).is_empty() and sim.units["a2_0"].signature_charge > 0.0, "an answer that comes too late costs nothing")


func _test_nobody_presses() -> void:
	var one = _sim()
	var two = _sim()
	var tandem = Tandem.new()
	var same := true
	for n in 600:
		tandem.state(two, US)
		tandem.tick(two, US)
		one.step()
		two.step()
		same = same and one.state_hash() == two.state_hash()
	_check(same, "without a press every step is the same")


# A charged ultimate goes off by itself after some seconds. Whenever the first one presses while the offer is lit, both go
# together if the friend answers; nobody can press on a lit card in vain.
func _test_against_the_clock() -> void:
	var window: float = config.card("signature")["manual_priority_window"]
	for first in US:
		var second: String = "a2" if first == "a1" else "a1"
		for gap in [0.05, 0.3, 0.6, 0.85]:
			for n in 41:
				var sim = _sim(1.0, 0.4)
				var tandem = Tandem.new()
				var end: float = sim.elapsed + n * 0.1
				var alone := []
				while sim.elapsed < end:
					sim.step()
					alone.append_array(_went(sim))
				var name := "%s presses %s s after the charge, the friend %s s later" % [first, n * 0.1, gap]
				if not tandem.state(sim, US).on:
					_check(n * 0.1 > window - Tandem.NOTICE - 0.1, "%s: dark only just before it goes by itself" % name)
					continue
				_check(alone.is_empty(), "%s: lit, so nothing has gone" % name)
				tandem.press(sim, US, first)
				var went := _wait(sim, tandem, US, gap)
				_check(went.is_empty(), "%s: nothing goes in the wait: %s" % [name, went])
				_check(tandem.press(sim, US, second), "%s: the friend is heard" % name)
				went = _went(sim)
				went.sort()
				_check(went == US, "%s: both go: %s" % [name, went])
				_check(sim.held_ultimates.is_empty(), "%s: nothing is held afterwards" % name)
	# A press on its way while the light goes out, in the very step before it would go by itself.
	var sim = _sim(1.0, 0.4)
	var tandem = Tandem.new()
	while sim.units["a1_0"].signature_ready_time < window - 1.5 * sim.tick_delta:
		sim.step()
	_check(not tandem.state(sim, US).on and _went(sim).is_empty(), "just before it goes the offer is dark")
	_check(tandem.press(sim, US, "a2") and _wait(sim, tandem, US, 0.5).is_empty() and tandem.press(sim, US, "a1") and _went(sim).size() == 2, "and a press on its way still counts")
	# It should have gone by itself but found nobody to hit: a press is an ordinary one, it does not wait for a friend who sees nothing.
	sim = _sim(1.0, 0.4)
	tandem = Tandem.new()
	sim.units["a1_0"].signature_ready_time = window + 1.0
	_check(not tandem.state(sim, US).on and not tandem.press(sim, US, "a1") and sim.held_ultimates.is_empty(), "after that time a press is an ordinary one")
	# Nobody answers: the charged one goes alone, once.
	for n in [0, 20, 36]:
		sim = _sim(1.0, 0.4)
		tandem = Tandem.new()
		_wait(sim, tandem, US, n * 0.1)
		tandem.press(sim, US, "a1")
		_check(_wait(sim, tandem, US, 3.0) == ["a1"] and sim.held_ultimates.is_empty(), "unanswered after %s s it goes alone, once" % (n * 0.1))


# One waits for the friend, and just then a blow that would beat the friend makes the field stand still. The order of the
# steps is the referee's: while the field stands still the waiting stands still as well.
func _test_a_last_blow_in_the_wait() -> void:
	for answer in ["", "shield", "word"]:
		var sim = _sim(1.0, 0.4)
		sim.timed = TimedPress.new()
		for side in US:
			sim.timed.seat(side, "on", true)
		var tandem = Tandem.new()
		var mine = sim.units["a2_0"]
		var foe = sim.units["b1_0"]
		foe.position = mine.position + Vector2(0, 60)
		foe.state = "attacking"
		foe.target_id = mine.id
		foe.current_move_id = foe.move_ids[0]
		foe.action_time_left = 0.6
		mine.hp = 1
		sim.rules.sides["a2"]["pokeballs"] = 3
		sim.timed._open.clear()
		sim.timed._start(sim, "a2", mine, {"kind": "guard", "foe": foe.id, "move": foe.current_move_id, "left": 0.6, "tele": "", "cast": false})
		var id: int = sim.timed._open["a2"]["id"]
		for n in 9:
			sim.step()
		_check(tandem.press(sim, US, "a1"), "%s: the first press waits" % answer)
		sim.drain_events()
		var went := []
		var still := 0
		var fell := 0
		for n in 75:
			if not sim.timed.is_standing():
				tandem.tick(sim, US)
			else:
				still += 1
				if still == 3 and answer == "shield":
					mine.hp = 400   # what a shield can save
					sim.play_card("a2", "a2_shield", {"unit_id": mine.id})
					sim.timed.played(sim, "a2", "shield", mine.id, {"prompt": id, "off": 0.0})
				if still == 6 and answer == "word":   # said when the time for a press is over
					sim.timed.let_go(sim, "a2", id)
			for ev in sim.drain_events():
				if ev.type == "card_played" and ev.kind == "signature":
					went.append(ev.side)
				fell += int(ev.type == "unit_fainted" and ev.unit_id == mine.id)
			sim.step()
		_check(still > 0 and (answer != "word" or still <= 7), "%s: the field stood still in the wait, %d steps" % [answer, still])
		_check(went == ["a1"], "%s: the one who waited goes alone, once: %s" % [answer, went])
		_check(fell == int(answer != "shield"), "%s: the friend falls once, or not at all: %d" % [answer, fell])
		_check(sim.held_ultimates.is_empty() and not tandem.state(sim, US).first == "a1", "%s: nothing is held afterwards" % answer)
