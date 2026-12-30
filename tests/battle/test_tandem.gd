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
	_test_one_cue()
	_test_one_cue_has_an_end()
	_test_a_blow_takes_nothing()
	_test_nobody_goes_unasked()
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


# An attack on the creature of this side that lands in `left` seconds and has lit the card of its trainer. It is far from
# beating anybody.
func _light(sim, side: String, kind: String, left: float) -> int:
	if sim.timed == null:
		sim.timed = TimedPress.new()
		for each in US:
			sim.timed.seat(each, "on", true)
	var mine = sim.get_active_unit(side)
	var foe = sim.units["b1_0"]
	foe.position = mine.position + Vector2(0, 60)
	foe.state = "attacking"
	foe.target_id = mine.id
	foe.current_move_id = foe.move_ids[0]
	foe.action_time_left = left
	sim.timed._open.clear()
	sim.timed._start(sim, side, mine, {"kind": kind, "foe": foe.id, "move": foe.current_move_id, "left": left, "tele": "", "cast": false})
	sim.rules.sides[side]["pokeballs"] = 5
	sim.rules.sides[side]["swap_cd_left"] = 0.0
	return sim.timed._open[side]["id"]


func _answer(sim, side: String, kind: String, id: int) -> String:
	var mine: String = sim.active[side]
	var target: String = mine if kind == "guard" else side + "_1"
	var card: String = {"guard": "shield", "dodge": "swap"}[kind]
	_check(sim.play_card(side, side + "_" + card, {"unit_id": target}), "%s: the %s can be played" % [side, card])
	return sim.timed.played(sim, side, card, mine, {"prompt": id, "off": 0.0})


# a1 waits for a2, whose own card is lit against an attack. presses: what a2 does and when, seconds from the press of a1.
# opens: when the card lights. Every step is the referee's: tick, then the cards, then the battle, then what the hands show.
func _cue(kind: String, opens: float, presses: Dictionary, lit_side := "a2") -> Dictionary:
	var sim = _sim(1.0, 0.4) if lit_side == "a2" else _sim(0.4, 1.0)   # the charge is with the one who stays
	var tandem = Tandem.new()
	var id := 0
	if opens < 0.0:
		id = _light(sim, lit_side, kind, 0.8)
		while sim.elapsed < float(sim.timed._open[lit_side]["moment"]) - 0.8 - opens:
			sim.step()
	sim.drain_events()
	var out := {"both": INF, "alone": INF, "called": [], "clash": 0, "over": INF, "arrived": INF, "went": [], "grade": ""}
	var began: float = sim.elapsed
	_check(tandem.press(sim, US, "a1"), "the first press waits")
	var todo := presses.duplicate()
	while sim.elapsed < began + 6.0 and (not todo.is_empty() or sim.elapsed < began + out["alone"] + 0.5):
		tandem.tick(sim, US)
		var now: float = sim.elapsed - began
		if id == 0 and opens >= 0.0 and now >= opens:
			id = _light(sim, lit_side, kind, 0.8)
		for what in todo.keys():
			if now >= todo[what]:
				todo.erase(what)
				if what == "ult":
					_check(tandem.press(sim, US, "a2"), "%s %s: the press of the friend counts" % [kind, presses])
				else:
					out["grade"] = _answer(sim, lit_side, kind, id)
		sim.step()
		now = sim.elapsed - began
		for ev in sim.drain_events():
			if ev.type == "tandem_started":
				out["both"] = minf(out["both"], now)
				out["units"] = ev.units
			if ev.type == "card_played" and ev.kind == "signature":
				out["went"].append(ev.side)
				out["alone"] = minf(out["alone"], now)
		var shown: Dictionary = tandem.state(sim, US)
		var lit: bool = sim.timed != null and sim.timed.lit(sim, "a2")
		if id != 0 and not (sim.timed != null and sim.timed.lit(sim, lit_side)):
			out["over"] = minf(out["over"], now)
		if sim.active["a2"] == "a2_1" and sim.units["a2_1"].state != "entering":
			out["arrived"] = minf(out["arrived"], now)
		if shown.on and shown.first == "a1" and not shown.answered and not "a2" in shown.busy:
			out["called"].append([now, shown.left])
			out["clash"] += int(lit)
		_check(not lit or "a2" in shown.busy, "a lit card makes its trainer busy")
	_check(sim.held_ultimates.is_empty(), "%s %s: nothing is held afterwards" % [kind, presses])
	return out


# One trainer is asked for one thing at a time, and whatever they press counts.
func _test_one_cue() -> void:
	for opens in [-0.2, 0.0, 0.5]:
		# Nobody presses anything more: the card first, then the whole time for the friend, then it goes alone.
		var got := _cue("guard", opens, {})
		var after: Array = got["called"].filter(func(row): return row[0] >= got["over"])
		_check(got["clash"] == 0, "lit at %s: never called beside a lit card" % opens)
		_check(not after.is_empty() and after[0][0] - got["over"] < 0.05 and after[0][1] > Tandem.WAIT - 0.1, "lit at %s: called as soon as the card is over, with the whole time: %s" % [opens, after.slice(0, 1)])
		_check(got["went"] == ["a1"] and absf(got["alone"] - got["over"] - Tandem.WAIT - Tandem.ON_THE_WAY) < 0.1, "lit at %s: unanswered it goes alone after that, once: %s, %s after %s" % [opens, got["went"], got["alone"], got["over"]])
		# The card, then the ultimate; and both keys at once, in either order.
		got = _cue("guard", opens, {"card": maxf(opens, 0.0) + 0.3, "ult": maxf(opens, 0.0) + 0.5})
		_check(got["both"] < maxf(opens, 0.0) + 0.6 and got["went"].size() == 2, "lit at %s: after the shield the answer sets both off at once: %s" % [opens, got["both"]])
		got = _cue("guard", opens, {"ult": maxf(opens, 0.0) + 0.1, "card": maxf(opens, 0.0) + 0.3})
		_check(got["both"] < maxf(opens, 0.0) + 0.2 and got["went"].size() == 2, "lit at %s: pressed before the shield both go at once: %s" % [opens, got["both"]])
		got = _cue("guard", opens, {"ult": maxf(opens, 0.0) + 0.1, "card": opens + 0.8})
		_check(got["went"].size() == 2 and got["grade"] == "perfect", "lit at %s: and the shield after it still counts: %s" % [opens, got["grade"]])
		_check(got["called"].all(func(row): return row[0] < maxf(opens, 0.0) + 0.1), "lit at %s: who has answered is not called again" % opens)
		got = _cue("guard", opens, {"ult": maxf(opens, 0.0) + 0.1})
		_check(got["both"] < maxf(opens, 0.0) + 0.2, "lit at %s: without a shield both go at once as well: %s" % [opens, got["both"]])
	# The switch: whoever comes in goes along.
	var got := _cue("dodge", 0.0, {"card": 0.4})
	_check(got["clash"] == 0 and got["arrived"] < INF and got["called"].any(func(row): return row[0] >= got["arrived"] and row[1] > Tandem.WAIT - 0.1), "after a switch the friend is called when the new one is there: %s" % got["arrived"])
	_check(got["went"] == ["a1"] and got["alone"] > got["arrived"] + 0.8, "and has the whole time")
	got = _cue("dodge", 0.0, {"card": 0.4, "ult": 0.5})
	_check(got["both"] < got["arrived"] + 0.1 and got.get("units", []).has("a2_1"), "pressed after the switch both go with the one who came in: %s, %s" % [got["both"], got.get("units")])
	got = _cue("dodge", 0.0, {"ult": 0.3, "card": 0.4})
	_check(got["both"] < 0.4 and got.get("units", []).has("a2_0"), "pressed before the switch both go at once: %s, %s" % [got["both"], got.get("units")])
	# The card of the one who waits: the friend is called as always, and their press sets both off.
	got = _cue("dodge", 0.0, {"ult": 0.2, "card": 0.4}, "a1")
	_check(got["both"] < 0.3 and got.get("units", []).has("a1_0"), "a lit card of the one who waits holds nothing up: %s, %s" % [got["both"], got.get("units")])
	got = _cue("dodge", 0.0, {"card": 0.2, "ult": 0.4}, "a1")
	_check(got["both"] < INF and got.get("units", []).has("a1_1"), "after a switch of the one who waits both go with the new one: %s, %s" % [got["both"], got.get("units")])


# Both pressed while a card is lit and the blow beats the friend: both ultimates went before it.
func _test_a_blow_takes_nothing() -> void:
	for charge in [0.4, 1.0]:
		for at in [0.1, 0.4]:
			var sim = _sim(1.0, charge)
			var tandem = Tandem.new()
			_light(sim, "a2", "guard", 0.8)
			sim.drain_events()
			var began: float = sim.elapsed
			tandem.press(sim, US, "a1")
			var pressed := false
			var went := []
			while sim.elapsed < began + 2.5:
				tandem.tick(sim, US)
				if not pressed and sim.elapsed >= began + at:
					pressed = true
					tandem.press(sim, US, "a2")
				if sim.elapsed >= began + 0.8:
					sim.units["a2_0"].hp = 0
				went.append_array(_went(sim))
				sim.step()
			went.sort()
			_check(went == US, "charge %s, pressed at %s: both went before the friend fell: %s" % [charge, at, went])


# Nobody answers, and whoever pressed is not on the field any more: the one who came in never pressed, so it keeps its charge.
# If they press again for it, it goes.
func _test_nobody_goes_unasked() -> void:
	for row in [[0.4, false], [1.0, false], [1.0, true]]:
		var charged: float = row[0]
		var again: bool = row[1]
		var sim = _sim(1.0, 0.4)
		var tandem = Tandem.new()
		var id := _light(sim, "a1", "dodge", 0.8)
		sim.units["a1_1"].signature_charge = charged
		sim.drain_events()
		var began: float = sim.elapsed
		tandem.press(sim, US, "a1")
		var swapped := false
		var asked := false
		var went := []
		var over := 0
		while sim.elapsed < began + 4.0:
			tandem.tick(sim, US)
			if not swapped and sim.elapsed >= began + 0.4:
				swapped = true
				_answer(sim, "a1", "dodge", id)
			if again and swapped and not asked and sim.units["a1_1"].state != "entering":
				asked = true
				_check(tandem.press(sim, US, "a1"), "a press for the one who came in belongs to the same waiting")
			for ev in sim.drain_events():
				over += int(ev.type == "tandem_over")
				if ev.type == "card_played" and ev.kind == "signature":
					went.append(ev.side)
			if over > 0:
				break
			sim.step()
		if again:
			_check(asked and over == 1 and went == ["a1"] and sim.active["a1"] == "a1_1", "pressed again for the one who came in: it goes alone, once: %s" % [went])
			continue
		_check(sim.active["a1"] == "a1_1" and over == 1 and went.is_empty(), "charge %s: the one who came in does not go unasked: %s" % [charged, went])
		_check(sim.units["a1_1"].signature_charge >= charged and sim.held_ultimates.is_empty(), "charge %s: and keeps its charge: %s" % [charged, sim.units["a1_1"].signature_charge])


# One card after the other: the first press does not wait for ever, and an answer needs no waiting.
func _test_one_cue_has_an_end() -> void:
	for answered in [false, true]:
		var sim = _sim(1.0, 0.4)
		var tandem = Tandem.new()
		var began: float = sim.elapsed
		_light(sim, "a2", "guard", 0.8)
		tandem.press(sim, US, "a1")
		if answered:
			tandem.press(sim, US, "a2")
		var went := []
		while went.is_empty() and sim.elapsed < began + 8.0:
			_light(sim, "a2", "guard", 0.8)
			tandem.tick(sim, US)
			went = _went(sim)
			sim.step()
		went.sort()
		_check(went == (US if answered else ["a1"]) and sim.elapsed - began <= (0.1 if answered else Tandem.LONGEST + 0.1), "always lit: %s go after %s s" % [went, sim.elapsed - began])
