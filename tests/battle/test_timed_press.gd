extends SceneTree

# The timed press (scripts/battle/timed_press.gd): prompts only at real attacks and only for people, the windows, what a
# press gives, everything that must give nothing, and the ring on the field.

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const TimedPress := preload("res://scripts/battle/timed_press.gd")
const Comeback := preload("res://scripts/battle/comeback.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const JourneyHud := preload("res://adventure/battle/battle_client.gd").JourneyHud
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const DamageRules := preload("res://scripts/battle/damage_rules.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const StoryStand := preload("res://scripts/battle/story_stand.gd")

var failures: Array[String] = []
var checks := 0
var config


func _initialize() -> void:
	Loc.set_locale("en")
	config = BC.load_default().for_adventure()
	_run.call_deferred()


func _run() -> void:
	_test_windows()
	_test_claims()
	_test_rewards()
	_test_guard()
	_test_told_is_true()
	_test_quiet_ends()
	_test_evolution_answers()
	_test_who_is_asked()
	_test_two_seats()
	_test_first_prompts()
	_test_whole_battles()
	await _test_view()
	await _test_missed_ring_is_gone()
	await _test_two_on_one_spot()
	await _test_touch()
	await _test_card_first()
	for f in failures:
		printerr("FAIL ", f)
	if failures.is_empty():
		print("PASS timed press: %d checks" % checks)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)


func _sim(sides := ["player"], mode := "on", known := true, seed := 41):
	var sim = BS.new(config, seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["charmander", "squirtle"]}, {"side": "opponent", "roster": ["squirtle", "bulbasaur"]}]})
	sim.timed = TimedPress.new()
	for side in sides:
		sim.timed.seat(side, mode, known)
	return sim


# An open GUARD prompt whose moment is `left` seconds away: the opponent winds up its first attacking move.
func _guard(left := 0.6, mode := "on", known := true):
	var sim = _sim(["player"], mode, known)
	while sim.elapsed < TimedPress.OPENING + 1.0:
		sim.step()
	sim.timed._open.clear()
	sim.timed._last.clear()
	sim.timed.known.clear()
	sim.telegraphs.clear()
	sim.projectiles.clear()
	var foe = sim.units["opponent_0"]
	var mine = sim.units["player_0"]
	foe.position = mine.position + Vector2(0, 70)
	foe.state = "attacking"
	foe.target_id = mine.id
	foe.current_move_id = foe.move_ids[0]
	foe.action_time_left = left
	sim.timed._start(sim, "player", mine, {"kind": "guard", "foe": foe.id, "move": foe.current_move_id, "left": left, "tele": ""})
	sim.drain_events()
	return sim


func _grade_at(off: float, mode := "on", known := true) -> String:
	var sim = _guard(0.6, mode, known)
	sim.elapsed += 0.6 + off
	return sim.timed.press(sim, "player", sim.timed._open["player"]["id"], off)


func _test_windows() -> void:
	for row in [[-0.2, "early"], [-0.165, "good"], [-0.08, "good"], [-0.06, "perfect"], [0.0, "perfect"], [0.06, "perfect"],
			[0.08, "good"], [0.165, "good"], [0.18, "late"]]:
		_check(_grade_at(row[0]) == row[1], "%s s is %s, got %s" % [row[0], row[1], _grade_at(row[0])])
	_check(_grade_at(0.28, "wide") == "good" and _grade_at(-0.12, "wide") == "perfect", "the wider setting forgives more")
	_check(_grade_at(0.28, "on", false) == "good", "a trainer who has not managed one yet gets the wide window")
	_check(_grade_at(0.32, "wide") == "late", "the wide window ends too")


func _test_claims() -> void:
	var sim = _guard()
	var id: int = sim.timed._open["player"]["id"]
	_check(sim.timed.press(sim, "player", id + 1, 0.0) == "", "another number is ignored")
	_check(sim.timed.press(sim, "opponent", id, 0.0) == "", "another seat cannot answer")
	_check(sim.timed.press(sim, "player", "x", 0.0) == "" and sim.timed.press(sim, "player", null, null) == "", "nonsense is ignored")
	_check(sim.timed._open["player"]["grade"] == "", "none of that uses the prompt up")
	# 0.6 s before the moment nobody can claim to have hit it.
	var charge: float = sim.rules.sides["player"]["pokeball_progress"]
	_check(sim.timed.press(sim, "player", id, 0.0) == "early", "a claim far from its arrival is not believed")
	_check(sim.timed.press(sim, "player", id, 0.0) == "", "an early press uses the prompt up")
	_check(is_equal_approx(sim.rules.sides["player"]["pokeball_progress"], charge), "an early press gives nothing and costs nothing")
	sim = _guard()
	id = sim.timed._open["player"]["id"]
	sim.elapsed += 0.6 + 0.1
	_check(sim.timed.press(sim, "player", id, 0.0) == "perfect", "an honest press may arrive a little late")
	charge = sim.rules.sides["player"]["pokeball_progress"]
	_check(sim.timed.press(sim, "player", id, 0.0) == "" and sim.rules.sides["player"]["pokeball_progress"] == charge, "a repeated press gives nothing")
	sim = _guard()
	sim.elapsed += 0.6 + TimedPress.GOOD * TimedPress.WIDE + TimedPress.LATENCY + 0.1
	_check(sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0) == "late", "a held-back press is late whatever it claims")
	sim = _guard()
	sim.elapsed += 0.6
	_check(sim.timed.press(sim, "player", sim.timed._open["player"]["id"], NAN) == "perfect", "without a usable claim the arrival counts")


func _test_rewards() -> void:
	var sim = _guard()
	var u = sim.units["player_0"]
	_check(not u.is_final_stage(), "the starter has no ultimate yet")
	sim.rules.sides["player"]["pokeballs"] = 2
	sim.rules.sides["player"]["pokeball_progress"] = 0.95
	var before: float = u.signature_charge
	sim.elapsed += 0.6
	sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0)
	_check(sim.rules.sides["player"]["pokeballs"] == 3 and u.signature_charge == before, "without an ultimate the energy ball fills")
	sim = _guard()
	u = sim.units["player_0"]
	u.evolution_stage = u.max_evolution_stage
	u.signature_charge = 0.5
	var progress: float = sim.rules.sides["player"]["pokeball_progress"]
	sim.elapsed += 0.6
	sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.1)
	_check(is_equal_approx(u.signature_charge, 0.5 + TimedPress.CHARGE["good"]), "with an ultimate its charge grows")
	_check(is_equal_approx(sim.rules.sides["player"]["pokeball_progress"], progress), "and the ball does not")
	sim = _guard()
	sim.rules.sides["player"]["pokeballs"] = 5
	sim.elapsed += 0.6
	sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0)
	var result: Dictionary = sim.drain_events().filter(func(ev): return ev.type == "timing_result")[0]
	_check(result["reward"] == "" and result["grade"] == "perfect", "full energy promises nothing")


func _test_guard() -> void:
	var sim = _guard()
	var mine = sim.units["player_0"]
	var foe = sim.units["opponent_0"]
	var prompt: Dictionary = sim.timed._open["player"]
	_check(sim.timed.soften(sim, foe, mine, prompt["move"], 40) == 40, "an unanswered attack hits as usual")
	sim.elapsed += 0.6
	mine.hp = 50
	sim.timed.press(sim, "player", prompt["id"], 0.0)
	var told: Array = sim.drain_events().filter(func(ev): return ev.type == "timing_guarded")
	_check(told.size() == 1 and told[0]["amount"] == 12, "the picture hears what the guard kept off")
	_check(mine.hp == 62, "a press just after the hit gives back what the guard keeps, got %d" % mine.hp)
	_check(sim.timed.soften(sim, foe, mine, prompt["move"], 40) == 28, "later hits of that attack are softer")
	_check(sim.timed.soften(sim, foe, mine, "other", 40) == 40 and sim.timed.soften(sim, null, mine, prompt["move"], 40) == 40, "nothing else is")
	_check(sim.timed.soften(sim, foe, mine, prompt["move"], 1) == 1, "a hit never becomes nothing")
	for n in 25:
		sim.timed.tick(sim)
		sim.elapsed += 1.0 / 30.0
	_check(sim.timed.soften(sim, foe, mine, prompt["move"], 40) == 40, "the guard ends")
	sim = _guard()
	mine = sim.units["player_0"]
	sim.timed.soften(sim, sim.units["opponent_0"], mine, sim.timed._open["player"]["move"], 40)
	mine.hp = 0
	sim.elapsed += 0.6
	sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0)
	_check(mine.hp == 0, "a fainted creature stays down")


# HP lost to one real hit, and what the picture was told: when "" no press, "before" or "after" the hit.
func _one_hit(when: String, setup: Callable) -> Dictionary:
	var sim = _guard()
	var mine = sim.units["player_0"]
	var foe = sim.units["opponent_0"]
	var prompt: Dictionary = sim.timed._open["player"]
	setup.call(sim, mine)
	var before: int = mine.hp
	sim.elapsed += 0.6
	sim.rng.seed = 5
	if when == "before":
		sim.timed.press(sim, "player", prompt["id"], 0.0)
	DamageRules.apply_hit(sim, foe, mine, prompt["move"])
	if when == "after":
		sim.timed.press(sim, "player", prompt["id"], 0.0)
	var told: Array = sim.drain_events().filter(func(ev): return ev.type == "timing_guarded")
	return {"lost": before - mine.hp, "told": told.reduce(func(sum, ev): return sum + int(ev["amount"]), 0), "events": told.size(), "hp": mine.hp}


# "Blocked, N less" is the HP really saved, whatever else limits the hit, and nothing saved is not called a block.
func _test_told_is_true() -> void:
	var story := func(phase: String, at: float, hp := 1.0):
		return func(sim, mine):
			sim.story = StoryStand.new("player", "opponent", {})
			sim.story.phase = phase
			sim.elapsed = at
			sim.timed._open["player"]["moment"] = at + 0.6
			mine.hp = maxi(1, roundi(mine.max_hp * hp))
	var cases := {"plain": func(_sim, _mine): pass, "story hold": story.call("hold", 12.0), "story call": story.call("call", 30.0),
		"story helper": story.call("helper", 40.0), "story helper at its floor": story.call("helper", 40.0, 0.11), "story leave": story.call("leave", 50.0),
		"shield": func(sim, mine): sim.apply_shield(mine, 3.0, 0.4), "one HP": func(_sim, mine): mine.hp = 1, "few HP": func(_sim, mine): mine.hp = 12}
	for name in cases:
		var bare := _one_hit("", cases[name])
		_check(bare["events"] == 0, "%s: nobody pressed, nothing is said" % name)
		for when in ["before", "after"]:
			var got := _one_hit(when, cases[name])
			_check(got["told"] == bare["lost"] - got["lost"] and (got["events"] > 0) == (got["told"] > 0),
				"%s, pressed %s the hit: told %d, really saved %d" % [name, when, got["told"], bare["lost"] - got["lost"]])
		_check(_one_hit("before", cases[name])["hp"] == _one_hit("after", cases[name])["hp"] or bare["hp"] == 0, "%s: just before or just after the hit is worth the same" % name)
	_check(_one_hit("before", cases["plain"])["told"] > 0, "an ordinary guard keeps something off")


func _closed(sim) -> bool:
	sim.timed.tick(sim)
	return not sim.timed._open.has("player") and sim.drain_events().any(func(ev): return ev.type == "timing_closed")


func _test_quiet_ends() -> void:
	var sim = _guard()
	_check(not _closed(sim), "the prompt stays while the attack comes")
	sim.units["opponent_0"].state = "idle"
	_check(_closed(sim), "a cancelled attack takes the prompt back")
	# Once a press would count, an attack that ends early or misses takes nothing away.
	sim = _guard()
	sim.elapsed += 0.6 - TimedPress.GOOD + 0.01
	sim.units["opponent_0"].state = "idle"
	_check(not _closed(sim), "the prompt stays in the last moment")
	sim.elapsed += TimedPress.GOOD - 0.01
	_check(sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0) == "perfect", "and a press then counts")
	var said: Array = sim.drain_events().map(func(ev): return ev.type)
	_check(said.has("timing_result") and not said.has("timing_guarded"), "but nothing claims that a missed attack was blocked")
	sim = _guard()
	sim.elapsed += 0.6 - TimedPress.GOOD - 0.05
	sim.units["opponent_0"].state = "idle"
	_check(_closed(sim), "before that it is still taken back")
	sim = _guard()
	sim.units["opponent_0"].hp = 0
	_check(_closed(sim), "so does a fainted attacker")
	sim = _guard()
	sim.active["player"] = "player_1"
	_check(_closed(sim), "and a switch")
	sim = _guard()
	sim.timed.leave("player")
	_check(_closed(sim), "and a trainer who drops out")
	sim = _guard()
	sim.comeback = Comeback.new()
	sim.comeback.unit_id = "player_0"
	_check(_closed(sim), "and a field that stands still")
	sim = _guard()
	sim.elapsed += 0.6 + TimedPress.GOOD * TimedPress.WIDE + TimedPress.LATENCY + 0.1
	_check(_closed(sim), "an unanswered prompt ends without a word")


# The hit that a press answers may bring the creature to half its HP, and it evolves before the press arrives: the press
# still counts, for exactly what it would have been worth, and nobody gains anything by not pressing.
func _test_evolution_answers() -> void:
	for wide in [false, true]:
		for late in [0.0, 0.15, 0.3]:
			for quality in ["perfect", "good"]:
				var off := 0.0 if quality == "perfect" else (0.2 if wide else 0.12)
				var name := "%s %s, %s s on the way" % ["wide" if wide else "usual", quality, late]
				var got := _evolution(off, late, wide)
				_check(got["grade"] == quality, "%s: answered with %s" % [name, got["grade"]])
				_check(got["order"] == ["comeback_started", "timing_result", "timing_guarded", "evolved"], "%s: first the answer, then the evolution: %s" % [name, got["order"]])
				_check(got["energy"] > 0.0, "%s: it gives its energy" % name)
				var spared: int = got["hit"] - TimedPress._softer(got["hit"], quality)
				_check(got["told"] == spared and spared > 0, "%s: told %d, the guard is worth %d" % [name, got["told"], spared])
				_check(got["hp"] == got["expected"], "%s: %d HP after it evolved, by the rule %d" % [name, got["hp"], got["expected"]])
	var none := _evolution(INF, 0.0, false)
	_check(none["order"] == ["comeback_started", "timing_closed", "evolved"] and none["told"] == 0 and none["hp"] == none["expected"], "without a press only the evolution: %s" % [none["order"]])
	var held := _evolution(0.0, 0.75, false)
	_check(held["grade"] in ["", "late"] and held["told"] == 0, "a press held back too long gives nothing")
	# The friend's prompt is answered as well, and the press that comes twice counts once.
	var sim = _guard()
	sim.timed.seat("opponent", "on", true)
	sim.timed._start(sim, "opponent", sim.units["opponent_0"], {"kind": "follow", "foe": "player_0", "move": sim.units["opponent_0"].current_move_id, "left": 0.6, "tele": ""})
	var two: int = sim.timed._open["opponent"]["id"]
	sim.elapsed += 0.6
	_stand_still(sim)
	sim.step()
	_check(sim.timed.press(sim, "opponent", two, 0.0) == "perfect" and sim.timed.press(sim, "opponent", two, 0.0) == "", "the other trainer is answered too, once")
	# A ring that was still far from its moment is taken back at once, as before.
	sim = _guard()
	_stand_still(sim)
	_check(_closed(sim), "a prompt nobody could have answered yet ends with the standstill")
	# After the new form has appeared the same share of the larger HP is given back, not more.
	sim = _guard()
	var mine = sim.units["player_0"]
	mine.hp = roundi(mine.max_hp * 0.4)
	sim.elapsed += 0.6
	sim.timed._open["player"]["taken"] = 40
	sim.timed._open["player"]["spare"] = {"good": 6, "perfect": 12}
	var small: int = mine.max_hp
	_stand_still(sim)
	sim.comeback._evolve(sim, mine)
	var before: int = mine.hp
	sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0)
	_check(mine.hp - before == roundi(12.0 * mine.max_hp / small), "given back in the measure of the new form: %d" % (mine.hp - before))


func _stand_still(sim) -> void:
	sim.comeback = Comeback.new()
	sim.comeback.allow("player", [{"comeback": {"family": "charmander", "stage": 2}}, {}])
	sim.units["player_0"].hp = floori(sim.units["player_0"].max_hp * 0.5)
	sim.comeback.watch(sim)
	sim.timed.tick(sim)


# One hit that brings the creature to half its HP, and a press made `off` after the moment that is `late` on its way.
func _evolution(off: float, late: float, wide: bool) -> Dictionary:
	var sim = _guard(0.6, "wide" if wide else "on")
	var mine = sim.units["player_0"]
	var prompt: Dictionary = sim.timed._open["player"]
	sim.elapsed += 0.6
	mine.hp = floori(mine.max_hp * 0.55)
	sim.rng.seed = 5
	var full: int = mine.hp
	DamageRules.apply_hit(sim, sim.units["opponent_0"], mine, prompt["move"])
	var hit: int = full - mine.hp
	mine.hp = mini(mine.hp, floori(mine.max_hp * 0.5))
	var hurt: int = mine.hp
	sim.comeback = Comeback.new()
	sim.comeback.allow("player", [{"comeback": {"family": "charmander", "stage": 2}}, {}])
	sim.drain_events()
	sim.comeback.watch(sim)
	sim.timed.tick(sim)
	var energy: float = sim.rules.sides["player"]["pokeball_progress"] + sim.rules.sides["player"]["pokeballs"]
	var old_max: int = mine.max_hp
	var waited := 0.0
	var grade := ""
	var pressed := false
	while sim.comeback.frozen():
		if not pressed and waited >= off + late - 0.0001:
			pressed = true
			grade = sim.timed.press(sim, "player", prompt["id"], off)
		sim.step()
		waited += sim.tick_delta
	var events: Array = sim.drain_events()
	var told: int = events.filter(func(ev): return ev.type == "timing_guarded").reduce(func(sum, ev): return sum + int(ev["amount"]), 0)
	var order: Array = events.map(func(ev): return ev.type).filter(func(type): return type in ["comeback_started", "timing_result", "timing_guarded", "timing_closed", "evolved"])
	var share := minf(1.0, float(hurt + (0 if grade not in ["good", "perfect"] else hit - TimedPress._softer(hit, grade))) / old_max + Comeback.HEAL)
	return {"grade": grade, "order": order, "told": told, "hit": hit, "hp": mine.hp, "expected": clampi(roundi(mine.max_hp * share), 1, mine.max_hp),
		"energy": sim.rules.sides["player"]["pokeball_progress"] + sim.rules.sides["player"]["pokeballs"] - energy}


func _prompts(sim, seconds := 60.0) -> Array:
	var out := []
	while sim.elapsed < seconds and not sim.is_over:
		sim.step()
		out.append_array(sim.drain_events().filter(func(ev): return ev.type == "timing_open"))
	return out


func _test_who_is_asked() -> void:
	_check(_prompts(_sim([])).is_empty(), "no prompts for the AI")
	_check(_prompts(_sim(["player"], "off")).is_empty(), "none with the setting off")
	var asked := _prompts(_sim())
	_check(asked.size() >= 2, "a person is asked during a battle: %d" % asked.size())
	var last := -INF
	for ev in asked:
		_check(ev["side"] == "player" and ev["left"] >= TimedPress.MIN_LEAD - 0.001 and ev["left"] <= TimedPress.LEAD + 0.001, "there is time to react")
		_check(ev["time"] - last >= TimedPress.GAP - 0.04, "prompts keep their distance")
		last = ev["time"]
	_check(_prompts(_sim(["player", "opponent"])).any(func(ev): return ev["side"] == "opponent"), "in a duel both are asked")


func _test_two_seats() -> void:
	var sim = _guard()
	sim.timed.seat("opponent", "on", true)
	sim.timed._start(sim, "opponent", sim.units["opponent_0"], {"kind": "follow", "foe": "player_0", "move": sim.units["opponent_0"].current_move_id, "left": 0.6, "tele": ""})
	sim.elapsed += 0.6
	var one: int = sim.timed._open["player"]["id"]
	var two: int = sim.timed._open["opponent"]["id"]
	_check(one != two and sim.timed.press(sim, "opponent", one, 0.0) == "", "one trainer cannot answer for the other")
	_check(sim.timed.press(sim, "player", one, 0.0) == "perfect" and sim.timed.press(sim, "opponent", two, 0.1) == "good", "both may press in the same step")
	_check(not sim.drain_events().any(func(ev): return ev.type == "timing_together"), "rivals share no moment")
	for row in [[0.0, 1], [TimedPress.TOGETHER - 0.1, 1], [TimedPress.TOGETHER + 0.1, 0]]:
		sim = _guard()
		sim.side_teams["opponent"] = sim.side_teams["player"]
		sim.timed.seat("opponent", "on", true)
		sim.timed._hits.clear()
		sim.timed._together(sim, "opponent")
		sim.elapsed += row[0]
		sim.timed._together(sim, "player")
		var shared: Array = sim.drain_events().filter(func(ev): return ev.type == "timing_together")
		_check(shared.size() == row[1], "two partners in time within a short while: %s s" % row[0])


func _test_first_prompts() -> void:
	for row in [[false, TimedPress.FIRST_LEAD], [true, TimedPress.MIN_LEAD]]:
		for ev in _prompts(_sim(["player"], "on", row[0])):
			_check(ev["left"] >= row[1] - 0.001, "a new trainer is asked only when there is time: %s" % ev["left"])


func _hash(attached: bool, presses: bool) -> String:
	var sim = _sim()
	if not attached:
		sim.timed = null
	while sim.elapsed < 50.0 and not sim.is_over:
		sim.step()
		if presses and sim.timed._open.has("player") and sim.elapsed >= float(sim.timed._open["player"]["moment"]):
			sim.timed.press(sim, "player", sim.timed._open["player"]["id"], 0.0)
	return str(sim.state_hash())


func _test_whole_battles() -> void:
	var plain := _hash(false, false)
	_check(plain == _hash(true, false), "without presses the battle is exactly the same")
	var pressed := _hash(true, true)
	_check(pressed != plain, "presses change it")
	_check(pressed == _hash(true, true), "the same presses give the same battle again")


func _test_view() -> void:
	var view := ArenaView.new()
	root.add_child(view)
	var sim = _guard(0.5)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_field_rect(Rect2(0, 206, 720, 758))
	await process_frame
	var ring = view._timing
	var open := {"type": "timing_open", "side": "player", "unit_id": "player_0", "prompt": 1, "kind": "guard", "left": 0.5, "good": 0.17,
		"perfect": 0.07, "first": true, "time": sim.elapsed}
	view.handle_event(open)
	_check(ring._prompts.is_empty(), "rings of other screens are not drawn")
	ring.set_keys({"player": {"key": "RB", "x": 0.5, "y": 1.0}})
	view.handle_event(open)
	view._process(0.016)
	await process_frame
	await process_frame
	var p = ring._prompts["player"]
	_check(p.at != Vector2.ZERO and ring.tapped(p.at) and not ring.tapped(p.at + Vector2(0, 500)), "the ring is on the creature and can be tapped there")
	_check(ring._size(p, p.moment) == 1.0 and ring._size(p, p.moment - 0.5) > 1.5, "it closes at the moment")
	# Snapshots that came late and all at once: the ring closes when the attack hits, whatever the way took.
	for late in [0.1, 0.4, 1.0]:
		var began: float = sim.elapsed
		sim.elapsed += late
		ring.handle(open.merged({"time": began}, true))
		_check(absf(p.moment - ring._now() - (0.5 - late)) < 0.01, "an event %s s older than its state closes in time" % late)
	ring.handle(open.merged({"time": sim.elapsed}, true))
	sim.elapsed += 0.3
	ring._settle(p, ring._now())
	_check(absf(p.moment - ring._now() - 0.2) < 0.01, "a later state that came through faster corrects it")
	var set_to: float = p.moment
	sim.elapsed -= 0.2
	ring._settle(p, ring._now())
	_check(p.moment == set_to, "a slower one does not")
	for n in ring.RECENT:
		sim.elapsed += 0.001
		ring._settle(p, ring._now())
	_check(p.moment > set_to + 0.15, "but a referee that stood still moves the moment")
	ring.handle(open.merged({"time": sim.elapsed}, true))
	ring.stop({"side": "player", "prompt": 9, "off": 0.0})
	_check(p.stopped_at < 0.0, "a stop for another prompt is ignored")
	ring.stop({"side": "player", "prompt": 1, "off": 0.1})
	var size: float = p.press_r
	_check(p.stopped_at >= 0.0 and size < 1.0 and p.grade == "" and p.word.get_size().x == 0.0 and not ring.tapped(p.at), "the ring stops at once and says nothing")
	await process_frame
	view.handle_event({"type": "timing_result", "side": "player", "unit_id": "player_0", "prompt": 1, "kind": "guard", "grade": "perfect",
		"reward": "energy", "amount": 0.2, "time": sim.elapsed})
	await process_frame
	_check(p.grade == "perfect" and p.word.get_size().x > 0.0 and p.gain.get_size().x > 0.0 and not ring.tapped(p.at), "the result is written once")
	_check(p.press_r == size, "the ring stays where it was stopped")
	view.handle_event({"type": "timing_guarded", "side": "player", "unit_id": "player_0", "prompt": 1, "amount": 7, "time": sim.elapsed})
	view.handle_event({"type": "timing_together", "sides": ["player", "other"], "time": sim.elapsed})
	await process_frame
	_check(p.kept == 7 and p.both_at >= 0.0, "a real block and a shared moment are shown")
	_check(p.gain.get_size().x > 0.0 and p.guarded.get_size().x > 0.0, "the block does not hide what the press gave")
	view.queue_free()


# The referee takes an unanswered prompt back about 0.4 s after its ring has faded on the screen. That word must not
# light the ring up again.
func _test_missed_ring_is_gone() -> void:
	var view := ArenaView.new()
	root.add_child(view)
	var sim = _guard(0.5)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	var ring = view._timing
	ring.set_keys({"player": {"key": "RB", "x": 0.5, "y": 1.0}})
	ring.handle({"type": "timing_open", "side": "player", "unit_id": "player_0", "prompt": 1, "kind": "guard", "left": 0.5, "good": 0.17,
		"perfect": 0.07, "first": false, "time": sim.elapsed})
	var p = ring._prompts["player"]
	p.moment = ring._now() - p.good - TimedPress.LATENCY - TimedPress.STEP
	_check(ring._seen(p, ring._now()) == 0.0, "a missed ring has faded")
	ring.handle({"type": "timing_closed", "side": "player", "unit_id": "player_0", "prompt": 1, "time": sim.elapsed})
	_check(ring._seen(p, p.closed_at) == 0.0 and ring._seen(p, p.closed_at + 0.05) == 0.0, "and stays gone when the referee takes it back: %s" % ring._seen(p, p.closed_at))
	# Taken back while it is fading it goes on from there; taken back early it fades from full.
	p.moment = p.closed_at - p.good - ring.FADE * 0.5
	_check(ring._seen(p, p.closed_at) <= 0.51, "it does not get brighter on the way")
	_check(ring._glow() == 1.0, "a good press shines")
	ring.quiet = true
	_check(ring._glow() < 0.5, "and is only a faint light on a sad day")
	p.moment = p.closed_at + 0.4
	# The real clock has no round numbers: at the very end 1e-14 may be left, so "gone" is asked a millisecond later.
	_check(ring._seen(p, p.closed_at) == 1.0 and absf(ring._seen(p, p.closed_at + ring.FADE * 0.5) - 0.5) < 0.001
		and ring._seen(p, p.closed_at + ring.FADE) < 0.001 and ring._seen(p, p.closed_at + ring.FADE + 0.001) == 0.0, "a prompt taken back early fades")
	view.queue_free()


# Two partners on one spot: both buttons can be read, and the shared word covers no name.
func _test_two_on_one_spot() -> void:
	root.size = Vector2i(1400, 1100)   # headless starts with a tiny window, where all text would be far too large
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for apart in [Vector2.ZERO, Vector2(26, 8), Vector2(-30, -6), Vector2(4, 40)]:
		for corner in [Vector2(0.5, 0.5), Vector2(0.06, 0.5), Vector2(0.94, 0.5), Vector2(0.5, 0.06), Vector2(0.5, 0.95), Vector2(0.94, 0.95)]:
			var view := ArenaView.new()
			root.add_child(view)
			var sim = _guard(0.5)
			sim.side_teams["opponent"] = sim.side_teams["player"]
			TeamView.set_trainers(sim, {"player": {"name": "Ayao", "player": 0, "mark": 1}, "opponent": {"name": "Xiaowei", "player": 1, "mark": 2}})
			view.setup(sim, SpriteLibrary.new())
			view.set_viewer_side("player")
			view.set_field_rect(Rect2(0, 206, 720, 758))
			var mine = sim.units["player_0"]
			mine.position = sim.arena.clamp_unit(sim.arena.size * corner, mine.radius)
			sim.units["opponent_0"].position = sim.arena.clamp_unit(mine.position + apart, mine.radius)
			for n in 3:
				view._process(0.016)
			var ring = view._timing
			ring.set_keys({"player": {"key": "E", "seat": 1, "x": 0.1, "y": 1.0}, "opponent": {"key": "P", "seat": 2, "x": 0.9, "y": 1.0}})
			for row in [["player", "player_0", 1], ["opponent", "opponent_0", 2]]:
				ring.handle({"type": "timing_open", "side": row[0], "unit_id": row[1], "prompt": row[2], "kind": "guard", "left": 0.5, "good": 0.17,
					"perfect": 0.07, "first": false, "time": sim.elapsed})
			view._process(0.016)
			await process_frame
			await process_frame
			var one = ring._prompts["player"]
			var two = ring._prompts["opponent"]
			var where := "%s apart at %s" % [apart, corner]
			_check(one.button.has_area() and two.button.has_area() and not one.button.intersects(two.button), "both buttons can be read, %s: %s %s" % [where, one.button, two.button])
			for p in [one, two]:
				_check(view.field_rect.grow(1.0).encloses(p.button), "the button stays on the field, %s" % where)
			for row in [["player", "player_0", 1], ["opponent", "opponent_0", 2]]:
				ring.handle({"type": "timing_result", "side": row[0], "unit_id": row[1], "prompt": row[2], "kind": "guard", "grade": "good", "reward": "", "amount": 0.0, "time": sim.elapsed})
			ring.handle({"type": "timing_together", "sides": ["player", "opponent"], "time": sim.elapsed})
			view._process(0.016)
			await process_frame
			await process_frame
			var words: Array = [one.both_box, two.both_box].filter(func(box): return box.has_area())
			_check(not words.is_empty(), "the shared word is shown, %s" % where)
			for box in words:
				for tag in view._labels_view.name_tags.shown():
					_check(not box.intersects(tag.rect), "it covers no name, %s: %s %s" % [where, box, tag.rect])
			_check(words.size() < 2 or not words[0].intersects(words[1]), "it is not written over itself, %s" % where)
			view.queue_free()


# Whatever says "tap here" can be tapped, all of it, wherever the creature stands and however narrow the screen is.
func _test_touch() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED   # one unit is one pixel, as in a page of this size
	root.size = Vector2i(1400, 1100)
	for locale in ["zh", "en"]:
		Loc.set_locale(locale)
		for field in [Rect2(0, 206, 720, 758), Rect2(0, 100, 360, 420), Rect2(300, 40, 640, 640), Rect2(0, 0, 1280, 900)]:
			for big in [1.0, 1.6]:
				await _touch(field, big, "点这里" if locale == "zh" else "Tap here", false)
		await _touch(Rect2(0, 206, 720, 758), 1.0, "点这里" if locale == "zh" else "Tap here", true)
	Loc.set_locale("en")


func _touch(field: Rect2, big: float, label: String, both: bool) -> void:
	var view := ArenaView.new()
	root.add_child(view)
	var sim = _guard(0.8)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_field_rect(field)
	var ring = view._timing
	var keys := {"player": {"key": label, "tap": true, "x": 0.5, "y": 1.0}}
	if both:   # two seats share the picture: the button leans to its player's side
		keys = {"player": {"key": label, "tap": true, "x": 0.1, "y": 1.0, "seat": 1}, "opponent": {"key": "P", "x": 0.9, "y": 1.0, "seat": 2}}
	ring.set_keys(keys)
	var mine = sim.units["player_0"]
	mine.radius *= big
	var where := "%s %s x%.1f%s" % [label, field.size, big, " two seats" if both else ""]
	for at in [Vector2(0.5, 0.5), Vector2(0.0, 0.5), Vector2(1.0, 0.5), Vector2(0.5, 0.0), Vector2(0.5, 1.0), Vector2(1.0, 1.0), Vector2(0.0, 0.0)]:
		mine.position = sim.arena.clamp_unit(sim.arena.size * at, mine.radius)
		view.handle_event({"type": "timing_open", "side": "player", "unit_id": "player_0", "prompt": 1, "kind": "guard", "left": 0.8, "good": 0.17,
			"perfect": 0.07, "first": true, "time": sim.elapsed})
		for n in 3:
			view._process(0.5)
			await process_frame
		var p = ring._prompts["player"]
		_check(p.button.has_area() and field.grow(1.0).encloses(p.button), "%s at %s: the button is in the field %s %s" % [where, at, p.button, ring._stage.field_rect])
		_check(_all_tapped(ring, p.button), "%s at %s: the whole button can be tapped" % [where, at])
		_check(p.lesson.has_area() and _all_tapped(ring, p.lesson), "%s at %s: so can the lesson that says so" % [where, at])
		_check(ring.tapped(p.at), "%s at %s: and the ring" % [where, at])
		var seen: Rect2 = p.button
		var way: Vector2 = Vector2(0.0, 1.0 if at.y < 0.5 else -1.0) * 100.0
		mine.position = sim.arena.clamp_unit(mine.position + way, mine.radius)
		view._views["player_0"].snap_to(mine.position)
		view._process(0.0)
		await process_frame
		_check(p.button.position.distance_to(seen.position) > 10.0, "%s at %s: the creature walked on" % [where, at])
		_check(_all_tapped(ring, seen) and _all_tapped(ring, p.button), "%s at %s: the finger lands where the button just was" % [where, at])
		var small: Vector2 = p.button.size.max(Vector2.ONE * ring.FINGER / view._phys)
		_check(ring._reach(p.button).size >= small.min(field.size) - Vector2.ONE, "%s at %s: a finger has room" % [where, at])
		_check(not ring.tapped(Vector2(field.get_center().x, field.end.y + 30.0)), "%s at %s: the cards below keep their taps" % [where, at])
		ring.handle({"type": "timing_closed", "side": "player", "unit_id": "player_0", "prompt": 1, "time": sim.elapsed})
		_check(not ring.tapped(p.button.get_center()) and not ring.tapped(p.lesson.get_center()), "%s at %s: later nothing answers" % [where, at])
	view.queue_free()
	await process_frame


func _all_tapped(ring, box: Rect2) -> bool:
	for x in [0.02, 0.5, 0.98]:
		for y in [0.02, 0.5, 0.98]:
			if not ring.tapped(box.position + box.size * Vector2(x, y)):
				return false
	return true


# With a card in hand that waits for its target, a tap belongs to the card, even on the ring. The prompt just runs on.
func _test_card_first() -> void:
	var sim = _guard(0.8)
	sim.rules.sides["player"]["pokeballs"] = 5
	var hud := JourneyHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	hud.setup(sim, "player")
	await process_frame
	var taps := [0]
	var played: Array = []
	hud.ring_at = func(_point): return true   # the prompt is wherever the finger lands
	hud.ring_tap = func(): taps[0] += 1
	hud.card_play_requested.connect(func(_id, target): played.append(target))
	var card: Dictionary = hud._hand().filter(func(c): return c["kind"] == "swap")[0]
	var spot: Vector2 = (hud._strip_chips(card)[0]["rect"] as Rect2).get_center()
	hud._armed_card = card
	_check(hud._has_point(spot), "a card that waits for its target hears the tap")
	hud._on_pointer_down("touch", 0, spot)
	_check(taps[0] == 0 and played.size() == 1 and hud._armed_card.is_empty(), "a target on the ring is a target: taps %d, cards %d" % [taps[0], played.size()])
	_check(String(sim.timed._open["player"]["grade"]) == "", "the prompt runs on and is not answered")
	hud._armed_card = card
	hud._on_pointer_down("touch", 0, hud._field_rect.get_center())
	_check(taps[0] == 0, "nor does a tap beside the targets answer the prompt")
	hud._armed_card = {}
	hud._on_pointer_down("touch", 0, hud._field_rect.get_center())
	_check(taps[0] == 1, "without a card it does, as before")
	hud.queue_free()
