extends SceneTree

# Cards played at the right moment (scripts/battle/timed_press.gd): prompts only at real attacks, only for people and only
# when the card can be played, the windows, what the moment adds to a shield, everything that must give nothing, and the light on the field.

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
var _blow_seed := 41
var _lights := {"dodge": [], "guard": []}   # ultimates by what they light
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
	_test_the_card_must_be_there()
	_test_slow_blows()
	_test_the_last_blow()
	_test_no_press_said()
	_test_the_last_blow_of_all()
	_test_saved_after_all()
	_test_nobody_else_counts()
	_test_put_back()
	_test_ultimates()
	_test_dodge()
	_test_whole_battles()
	root.size = Vector2i(1400, 1100)   # headless starts with a tiny window, where all text would be far too large
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	await _test_view()
	await _test_missed()
	await _test_two_on_one_spot()
	await _test_card_on_a_phone()
	for f in failures:
		printerr("FAIL ", f)
	if failures.is_empty():
		print("PASS timed press: %d checks" % checks)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)


func _sim(sides := ["player"], mode := "on", known := true, seed := 41, own := ["charmander", "squirtle"], foes := ["squirtle", "bulbasaur"]):
	var sim = BS.new(config, seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": own}, {"side": "opponent", "roster": foes}]})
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
	sim.timed._start(sim, "player", mine, {"kind": "guard", "foe": foe.id, "move": foe.current_move_id, "left": left, "tele": "", "cast": false})
	sim.drain_events()
	return sim


# The trainer plays the shield: the card first, as the referee does it, then its moment. The energy is always there, and
# what the card costs is not counted, so that only the reward shows.
func _play(sim, side: String, off: Variant, id: Variant = "open") -> String:
	var claim := {"prompt": sim.timed._open.get(side, {}).get("id", 0) if id is String and id == "open" else id, "off": off}
	var st: Dictionary = sim.rules.sides[side]
	st["pokeballs"] = int(st["pokeballs"]) + 1
	var unit: String = sim.active[side]
	if sim.units[unit].is_alive():
		_check(sim.play_card(side, side + "_shield", {"unit_id": unit}), "the shield can be played")
	else:
		st["pokeballs"] = int(st["pokeballs"]) - 1
	return sim.timed.played(sim, side, "shield", unit, claim)


func _grade_at(off: float, mode := "on", known := true) -> String:
	var sim = _guard(0.6, mode, known)
	sim.elapsed += 0.6 + off
	return _play(sim, "player", off)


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
	_check(_play(sim, "player", 0.0, id + 1) == "", "another number is ignored")
	_check(_play(sim, "opponent", 0.0, id) == "", "another seat cannot answer")
	_check(_play(sim, "player", 0.0, "x") == "" and _play(sim, "player", 0.0, null) == "", "nonsense is ignored")
	_check(sim.timed._open["player"]["grade"] == "", "none of that uses the prompt up")
	# 0.6 s before the moment nobody can claim to have hit it.
	var charge: float = sim.rules.sides["player"]["pokeball_progress"]
	_check(_play(sim, "player", 0.0, id) == "early", "a claim far from its arrival is not believed")
	_check(_play(sim, "player", 0.0, id) == "", "an early press uses the prompt up")
	_check(is_equal_approx(sim.rules.sides["player"]["pokeball_progress"], charge), "an early press gives nothing and costs nothing")
	sim = _guard()
	id = sim.timed._open["player"]["id"]
	sim.elapsed += 0.6 + 0.1
	_check(_play(sim, "player", 0.0, id) == "perfect", "an honest press may arrive a little late")
	charge = sim.rules.sides["player"]["pokeball_progress"]
	_check(_play(sim, "player", 0.0, id) == "" and sim.rules.sides["player"]["pokeball_progress"] == charge, "a repeated press gives nothing")
	sim = _guard()
	sim.elapsed += 0.6 + TimedPress.GOOD * TimedPress.WIDE + TimedPress.LATENCY + 0.1
	_check(_play(sim, "player", 0.0) == "late", "a held-back press is late whatever it claims")
	sim = _guard()
	sim.elapsed += 0.6
	_check(_play(sim, "player", NAN) == "perfect", "without a usable claim the arrival counts")


func _test_rewards() -> void:
	var sim = _guard()
	var u = sim.units["player_0"]
	sim.rules.sides["player"]["pokeballs"] = 2
	sim.rules.sides["player"]["pokeball_progress"] = 0.95
	var before: float = u.signature_charge
	sim.elapsed += 0.6
	_play(sim, "player", 0.0)
	_check(sim.rules.sides["player"]["pokeballs"] == 3 and u.signature_charge == before, "a part of the energy comes back")
	sim = _guard()
	u = sim.units["player_0"]
	var progress: float = sim.rules.sides["player"]["pokeball_progress"]
	sim.elapsed += 0.6
	_play(sim, "player", 0.1)
	_check(is_equal_approx(sim.rules.sides["player"]["pokeball_progress"], progress + TimedPress.BACK["good"]), "less for a good moment than for a perfect one")
	sim = _guard()
	sim.rules.sides["player"]["pokeballs"] = 5
	sim.elapsed += 0.6
	_play(sim, "player", 0.0)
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
	_play(sim, "player", 0.0, prompt["id"])
	var told: Array = sim.drain_events().filter(func(ev): return ev.type == "timing_guarded")
	_check(told.size() == 1 and told[0]["amount"] == 28, "the picture hears what the shield kept off: %s" % [told])
	_check(mine.hp == 78, "a shield just after the hit gives back what it would have kept, got %d" % mine.hp)
	_check(sim.timed.soften(sim, foe, mine, prompt["move"], 40) == 20, "later hits of that attack are softer")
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
	_play(sim, "player", 0.0)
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
		_play(sim, "player", 0.0, prompt["id"])
	DamageRules.apply_hit(sim, foe, mine, prompt["move"])
	if when == "after":
		_play(sim, "player", 0.0, prompt["id"])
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
		"one HP": func(_sim, mine): mine.hp = 1, "few HP": func(_sim, mine): mine.hp = 12}
	for name in cases:
		var bare := _one_hit("", cases[name])
		_check(bare["events"] == 0, "%s: nobody pressed, nothing is said" % name)
		for when in ["before", "after"]:
			var got := _one_hit(when, cases[name])
			_check(absi(got["told"] - (bare["lost"] - got["lost"])) <= 1 and (got["events"] > 0) == (got["told"] > 0),
				"%s, pressed %s the hit: told %d, really saved %d" % [name, when, got["told"], bare["lost"] - got["lost"]])
		_check(absi(_one_hit("before", cases[name])["hp"] - _one_hit("after", cases[name])["hp"]) <= 1 or bare["hp"] == 0, "%s: just before or just after the hit is worth the same" % name)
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
	_check(_play(sim, "player", 0.0) == "perfect", "and a press then counts")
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
				var spared: int = got["hit"] - _shielded(got["hit"], quality)
				_check(got["told"] == spared and spared > 0, "%s: told %d, the guard is worth %d" % [name, got["told"], spared])
				_check(got["hp"] == got["expected"], "%s: %d HP after it evolved, by the rule %d" % [name, got["hp"], got["expected"]])
	var none := _evolution(INF, 0.0, false)
	_check(none["order"] == ["comeback_started", "timing_closed", "evolved"] and none["told"] == 0 and none["hp"] == none["expected"], "without a press only the evolution: %s" % [none["order"]])
	var held := _evolution(0.0, 0.75, false)
	_check(held["grade"] in ["", "late"] and held["told"] == 0, "a press held back too long gives nothing")
	# The friend's prompt is answered as well, and the press that comes twice counts once.
	var sim = _guard()
	sim.timed.seat("opponent", "on", true)
	sim.timed._start(sim, "opponent", sim.units["opponent_0"], {"kind": "guard", "foe": "player_0", "move": sim.units["opponent_0"].current_move_id, "left": 0.6, "tele": "", "cast": false})
	var two: int = sim.timed._open["opponent"]["id"]
	sim.elapsed += 0.6
	_stand_still(sim)
	sim.step()
	_check(_play(sim, "opponent", 0.0, two) == "perfect" and _play(sim, "opponent", 0.0, two) == "", "the other trainer is answered too, once")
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
	_play(sim, "player", 0.0)
	_check(mine.hp - before == roundi(12.0 * mine.max_hp / small), "given back in the measure of the new form: %d" % (mine.hp - before))


# What a hit leaves when the shield of the cards (40 %) and its moment meet it.
func _shielded(hit: int, grade: String) -> int:
	return TimedPress._softer(maxi(1, roundi(hit * 0.6)), grade)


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
			grade = _play(sim, "player", off, prompt["id"])
		sim.step()
		waited += sim.tick_delta
	var events: Array = sim.drain_events()
	var told: int = events.filter(func(ev): return ev.type == "timing_guarded").reduce(func(sum, ev): return sum + int(ev["amount"]), 0)
	var order: Array = events.map(func(ev): return ev.type).filter(func(type): return type in ["comeback_started", "timing_result", "timing_guarded", "timing_closed", "evolved"])
	var share := minf(1.0, float(hurt + (0 if grade not in ["good", "perfect"] else hit - _shielded(hit, grade))) / old_max + Comeback.HEAL)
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
	var asked := _prompts(_hard())
	_check(asked.size() >= 1, "a person is asked during a battle: %d" % asked.size())
	var last := -INF
	for ev in asked:
		_check(ev["side"] == "player" and ev["left"] >= TimedPress.MIN_LEAD - 0.001 and ev["left"] <= (TimedPress.LEAD_ULTIMATE if ev["ultimate"] else TimedPress.LEAD) + 0.001, "there is time to react")
		_check(ev["ultimate"] or ev["time"] - last >= TimedPress.GAP - 0.04, "prompts keep their distance")
		last = ev["time"]
	var rivals = _sim(["player", "opponent"], "on", true, 41, ["bulbasaur"], ["bulbasaur"])
	rivals.set_tactics("opponent", false)
	for u in rivals.units.values():
		rivals._apply_seat_bonus(u, config.creature(u.creature_id), {"start_stage": 1, "stat_mult": {"hp": 3.0, "attack": 4.0, "defense": 1.0}})
	var duel := _prompts(rivals).map(func(ev): return ev["side"])
	_check(duel.has("player") and duel.has("opponent"), "in a duel both are asked: %s" % [duel])


func _test_two_seats() -> void:
	var sim = _guard()
	sim.timed.seat("opponent", "on", true)
	sim.timed._start(sim, "opponent", sim.units["opponent_0"], {"kind": "guard", "foe": "player_0", "move": sim.units["opponent_0"].current_move_id, "left": 0.6, "tele": "", "cast": false})
	sim.elapsed += 0.6
	var one: int = sim.timed._open["player"]["id"]
	var two: int = sim.timed._open["opponent"]["id"]
	_check(one != two and _play(sim, "opponent", 0.0, one) == "", "one trainer cannot answer for the other")
	_check(_play(sim, "player", 0.0, one) == "perfect" and _play(sim, "opponent", 0.1, two) == "good", "both may press in the same step")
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


# A battle whose blows are worth a shield: grass against water.
func _hard():
	return _sim(["player"], "on", true, 41, ["squirtle"], ["bulbasaur"])


func _hash(attached: bool, presses: bool) -> String:
	var sim = _hard()
	if not attached:
		sim.timed = null
	while sim.elapsed < 50.0 and not sim.is_over:
		sim.step()
		if presses and sim.timed._open.has("player") and sim.timed._open["player"]["grade"] == "" and sim.elapsed >= float(sim.timed._open["player"]["moment"]):
			_play(sim, "player", 0.0)
	return str(sim.state_hash())


# The light means: this card can be played now and will help.
func _test_the_card_must_be_there() -> void:
	var asked := func(setup: Callable) -> bool:
		var sim = _guard(0.8)
		sim.timed._open.clear()
		sim.timed._last.clear()
		sim.rules.sides["player"]["pokeballs"] = 2
		setup.call(sim, sim.units["player_0"])
		sim.timed.tick(sim)
		return sim.timed._open.has("player")
	_check(asked.call(func(_sim, _mine): pass), "with energy and a shield in hand the card lights up")
	_check(not asked.call(func(sim, _mine): sim.rules.sides["player"]["pokeballs"] = 0), "not without energy")
	_check(not asked.call(func(sim, mine): sim.apply_shield(mine, 2.0, 0.4)), "not under a shield that lasts")
	_check(asked.call(func(sim, mine): sim.apply_shield(mine, 0.3, 0.4)), "but under one that ends before the hit")
	_check(not asked.call(func(_sim, mine): mine.max_hp = 100000), "not for a small hit")
	# The light goes out when the energy goes elsewhere.
	var sim = _guard(0.8)
	sim.rules.sides["player"]["pokeballs"] = 0
	_check(_closed(sim), "and it goes out when the energy is spent")
	# A shield in the battle's own way, without any prompt, is worth what it always was.
	sim = _guard()
	sim.timed._open.clear()
	_check(_play(sim, "player", 0.0) == "" and is_equal_approx(sim.units["player_0"].shield_reduction, 0.4), "a shield without a light is the usual one")
	sim = _guard()
	_check(sim.timed.played(sim, "player", "swap", "player_0", {"prompt": sim.timed._open["player"]["id"], "off": 0.0}) == "", "another card is no answer")
	_check(sim.timed.played(sim, "player", "shield", "player_1", {"prompt": sim.timed._open["player"]["id"], "off": 0.0}) == "", "nor a shield for somebody else")
	_check(sim.timed.answers("player", "shield") and not sim.timed.answers("player", "swap") and not sim.timed.answers("opponent", "shield"), "only the answer may be played in a standstill")


# An ultimate lights the card in time for its first real hit, wherever that comes from, and does not wait for the gap.
# Attacks that hurt a beat after their windup: the card lights at once, stays lit until the blow, and the moment is right.
# A real blow of a real battle that is more than the lit creature has left. press: seconds after the moment, or INF; late: how
# long that press is on its way; hp: what the creature has left, as a share of the blow.
func _last_blow(press: float, late := 0.0, share := 0.9, kind := "guard", bare := false, pass_at := INF, setup := Callable()) -> Dictionary:
	var sim = _sim(["player"], "on", true, _blow_seed, ["squirtle", "charmander"], ["bulbasaur", "charmander"])
	var twin = _sim([], "on", true, _blow_seed, ["squirtle", "charmander"], ["bulbasaur", "charmander"])
	for each in [sim, twin]:
		for side in each.sides:
			each.set_tactics(side, false)
	var prompt := {}
	var hit := 0
	var full := 0
	while hit == 0 and sim.active.get("player", "") == "player_0" and not sim.is_over:
		sim.step()
		twin.step()
		prompt = sim.timed._open.get("player", {})
		if prompt.is_empty() or prompt["kind"] != "guard" or prompt["cast"] or prompt.has("seen") or prompt["unit_id"] != "player_0":
			continue
		prompt["seen"] = true
		# What this blow does, from a battle that goes on by itself; one that misses is no use here.
		var ahead := preload("res://scripts/battle/battle_rewind.gd").take(sim)
		var look: Dictionary = prompt
		full = sim.units["player_0"].hp
		while sim.timed._open.get("player", {}).get("id") == look["id"] and hit == 0 and not sim.is_over:
			sim.step()
			hit = look["taken"]
		ahead.put_back()
	if hit == 0:   # no such blow before the first creature fell: another battle
		_blow_seed += 1
		return _last_blow(press, late, share, kind, bare, pass_at, setup)
	prompt = sim.timed._open["player"]
	prompt["kind"] = kind
	var id: int = prompt["id"]
	var mine = sim.units["player_0"]
	for each in [sim, twin]:
		each.units["player_0"].hp = maxi(1, roundi(hit * share))
		each.rules.sides["player"]["pokeballs"] = 3
		each.rules.sides["player"]["pokeball_progress"] = 0.0
		each.rules.sides["player"]["swap_cd_left"] = 0.0
	if setup.is_valid():
		setup.call(sim)
		setup.call(twin)
	sim.drain_events()
	var out := {"hit": hit, "full": full, "grade": "", "still": 0, "same": true, "events": [], "played": false, "refused": false, "paid": 0.0, "heard": true, "start_energy": 3.0}
	var clock := 0.0
	var due: float = prompt["moment"] - sim.elapsed + press + late
	var word: float = prompt["moment"] - sim.elapsed + pass_at
	for n in 90:
		if clock >= word:
			word = INF   # a page says it once
			sim.timed.let_go(sim, "player", id)
		if not out["played"] and clock >= due:
			out["played"] = true
			var claim: Variant = null if bare else {"prompt": id, "off": press}
			if sim.timed.missed("player", claim):
				out["refused"] = true
			else:
				var card := "swap" if kind == "dodge" else "shield"
				if sim.timed.is_standing():
					out["heard"] = sim.timed.answers("player", card) and not sim.timed.answers("player", "partner")
				var energy: float = sim.rules.sides["player"]["pokeballs"] + sim.rules.sides["player"]["pokeball_progress"]
				if sim.play_card("player", "player_" + card, {"unit_id": "player_1" if kind == "dodge" else sim.active["player"]}):
					out["grade"] = sim.timed.played(sim, "player", card, "player_0", claim)
				out["paid"] = energy - sim.rules.sides["player"]["pokeballs"] - sim.rules.sides["player"]["pokeball_progress"]
		var tick: int = sim.tick
		sim.step()
		clock += sim.tick_delta
		if sim.tick == tick:
			out["still"] += 1
		elif not out["played"]:
			twin.step()
			out["same"] = out["same"] and sim.state_hash() == twin.state_hash()
		out["events"].append_array(sim.drain_events())
		if out["played"] and sim.elapsed > float(prompt["moment"]) + 0.3:
			break
	out["alive"] = mine.is_alive()
	out["end_energy"] = sim.rules.sides["player"]["pokeballs"] + sim.rules.sides["player"]["pokeball_progress"]
	out["hp"] = mine.hp
	out["active"] = sim.active["player"]
	out["newcomer_shield"] = sim.units["player_1"].has_shield()
	return out


func _count(got: Dictionary, type: String) -> int:
	return got["events"].filter(func(ev): return ev.type == type).size()


# Pressing at the moment is never worth less than pressing early, not even when the blow would beat the creature.
func _test_the_last_blow() -> void:
	var early := _last_blow(-0.3)
	_check(not early.is_empty() and early["hit"] > 0 and early["alive"], "a shield before the blow keeps the creature up")
	for late in [0.0, 0.1, 0.2, 0.29]:
		for off in [-0.1, 0.0, 0.05, 0.12]:
			var got := _last_blow(off, late)
			var name := "pressed %s s off, %s s on the way" % [off, late]
			_check(got["grade"] == ("perfect" if absf(off) <= TimedPress.PERFECT else "good"), "%s: %s" % [name, got["grade"]])
			_check(got["alive"] and got["active"] == "player_0" and got["hp"] >= early["hp"], "%s: it stands, with %d HP, early %d" % [name, got["hp"], early["hp"]])
			_check(_count(got, "unit_fainted") == 0 and _count(got, "timing_guarded") >= 1, "%s: it never fell, and the picture hears what was kept off" % name)
			_check(got["still"] <= ceili((TimedPress.GOOD + TimedPress.LATENCY + TimedPress.STEP) * 30.0) + 1, "%s: the field stands still for %d steps at most" % [name, got["still"]])
	# Nobody presses: the same battle tick by tick, only a moment later.
	var none := _last_blow(INF)
	_check(none["same"] and none["still"] > 0 and not none["alive"], "without a press every tick is the one of a battle without prompts")
	_check(_count(none, "unit_fainted") == 1, "and it falls once: %d" % _count(none, "unit_fainted"))
	# More than any shield can keep off.
	for off in [-0.1, 0.0, 0.1]:
		for late in [0.0, 0.2]:
			var got := _last_blow(off, late, 0.05)
			var name := "beyond any shield, %s s off, %s s on the way" % [off, late]
			_check(not got["alive"] and _count(got, "unit_fainted") == 1, "%s: it falls, once" % name)
			_check(not got["newcomer_shield"], "%s: whoever comes in has no shield from it" % name)
			_check(got["grade"] == "" and _count(got, "timing_result") == 0 and _count(got, "timing_guarded") == 0, "%s: no praise for a fall: %s" % [name, got["grade"]])
			_check(got["end_energy"] >= got["start_energy"] - 0.001, "%s: and it cost nothing: %s to %s" % [name, got["start_energy"], got["end_energy"]])
	# Too late, even for the standstill.
	var missed := _last_blow(0.0, 0.8)
	var falls: Array = missed["events"].filter(func(ev): return ev.type in ["timing_result", "timing_guarded"])
	_check(falls.is_empty(), "and nothing is praised")
	_check(missed["refused"] and not missed["alive"] and not missed["newcomer_shield"], "a press that comes after the fall is refused and shields nobody")
	# The switch.
	for late in [0.0, 0.2]:
		var got := _last_blow(0.0, late, 0.9, "dodge")
		_check(got["grade"] == "perfect" and got["alive"] and got["active"] == "player_1" and _count(got, "unit_fainted") == 0, "the switch gets it out in time, %s s on the way: %s" % [late, got["grade"]])
		_check(got["heard"] and (late == 0.0 or got["still"] > 0), "the referee plays that card while the field stands still, and no other")


# The page says that nobody pressed: the field goes on at once. It speaks only for its own seat and its own prompt.
func _test_no_press_said() -> void:
	var cap := _last_blow(INF)
	for at in [0.2, 0.25, 0.3]:
		var got := _last_blow(INF, 0.0, 0.9, "guard", false, at)
		_check(not got["alive"] and got["same"] and got["still"] < cap["still"], "said after %s s: %d steps instead of %d, and every tick the same" % [at, got["still"], cap["still"]])
	# The page runs on while the referee is held up for a moment, and says it too early by the clock of the battle: not heard.
	for at in [-0.4, -0.1, 0.0, 0.05]:
		var early := _last_blow(INF, 0.0, 0.9, "guard", false, at)
		_check(early["still"] == cap["still"] and early["same"] and not early["alive"], "said %s s from the blow the field waits as if nothing was said: %d steps" % [at, early["still"]])
		for late in [0.0, 0.1, 0.25]:
			var pressed := _last_blow(0.0, late, 0.9, "guard", false, at)
			_check(pressed["grade"] == "perfect" and pressed["alive"] and not pressed["refused"], "and a press at the moment, %s s on the way, is perfect and saves it: %s" % [late, pressed["grade"]])
	var after := _last_blow(0.0, 0.3, 0.9, "guard", false, 0.2)
	_check(not after["alive"] and _count(after, "timing_guarded") == 0 and not after["newcomer_shield"], "a press that comes after the word does not count")
	var sim = _guard()
	var its: int = sim.timed._open["player"]["id"]
	sim.elapsed = float(sim.timed._open["player"]["moment"]) + TimedPress.GOOD - 0.1
	sim.timed.let_go(sim, "player", its)
	_check(not sim.timed._open["player"].get("passed", false), "a press could still be good: the word is not heard yet")
	sim.elapsed += 0.03   # the page counts on from the last state, which may be a step old
	sim.timed.let_go(sim, "opponent", its)
	sim.timed.let_go(sim, "player", 999)
	_check(not sim.timed._open["player"].get("passed", false), "neither another seat nor another number ends this prompt")
	sim.timed.let_go(sim, "player", its)
	_check(sim.timed._open["player"].get("passed", false), "less than a step before the end it is heard")
	_check(_play(sim, "player", 0.0) == "late", "after the word even a claimed good moment is late")


# The look ahead says that the creature falls all the same, and then a friend stops the next blow: what the press was worth
# comes in full, the HP as well as the praise, as if nobody had expected a fall.
func _test_saved_after_all() -> void:
	var rows := []
	for doomed in [false, true]:
		var sim = _guard()
		for side in sim.sides:
			sim.set_tactics(side, false)
		var foe = sim.units["opponent_0"]
		var mine = sim.units["player_0"]
		var prompt: Dictionary = sim.timed._open["player"]
		sim.elapsed = float(prompt["moment"])
		sim.rules.sides["player"]["pokeballs"] = 2
		sim.timed.soften(sim, foe, mine, prompt["move"], 40)
		mine.hp = 1
		foe.attack *= 30.0
		foe.action_time_left = 0.2
		var far: Vector2 = foe.position + Vector2(0, 400)
		if not doomed:
			foe.position = far
			foe.state = "idle"
		var grade := _play(sim, "player", 0.0)
		_check(grade == ("" if doomed else "perfect"), "the look ahead %s a fall: %s" % ["expects" if doomed else "does not expect", grade])
		var events := []
		for n in 24:
			foe.position = far
			foe.state = "idle"
			sim.step()
			events.append_array(sim.drain_events())
		rows.append([mine.hp, _count({"events": events}, "timing_result"), events.filter(func(ev): return ev.type == "timing_guarded").map(func(ev): return ev.amount),
			snappedf(sim.rules.sides["player"]["pokeballs"] + sim.rules.sides["player"]["pokeball_progress"], 0.001)])
	_check(rows[0] == rows[1] and rows[0][0] > 20, "saved after all it has the same HP, praise and energy: %s" % [rows])


# The last creature of a trainer, and one that would evolve from the same blow.
func _test_the_last_blow_of_all() -> void:
	var alone := func(sim): sim.units["player_1"].hp = 0; sim.units["player_1"].state = "fainted"
	var none := _last_blow(INF, 0.0, 0.9, "guard", false, INF, alone)
	_check(none["same"] and none["still"] > 0 and _count(none, "unit_fainted") == 1 and _count(none, "battle_ended") == 1, "the last blow of a battle waits, then ends it once")
	var saved := _last_blow(0.0, 0.2, 0.9, "guard", false, INF, alone)
	_check(saved["alive"] and saved["grade"] == "perfect" and _count(saved, "battle_ended") == 0, "answered in time the battle goes on")
	var lost := _last_blow(0.0, 0.2, 0.05, "guard", false, INF, alone)
	_check(not lost["alive"] and _count(lost, "timing_result") == 0 and _count(lost, "battle_ended") == 1, "beyond any shield it ends, once and without praise")
	var grows := func(sim):
		sim.comeback = Comeback.new()
		sim.comeback.allow("player", [{"comeback": {"family": "squirtle", "stage": 2}}, {}])
		sim.units["player_0"].max_hp = roundi(sim.units["player_0"].hp * 1.5)   # above half before the blow, below it after a shield
	none = _last_blow(INF, 0.0, 0.9, "guard", false, INF, grows)
	_check(none["same"] and none["still"] > 0 and _count(none, "comeback_started") == 0 and _count(none, "unit_fainted") == 1 and not none["alive"], "unanswered it falls before it can evolve, once")
	saved = _last_blow(0.0, 0.2, 0.9, "guard", false, INF, grows)
	_check(saved["alive"] and saved["grade"] == "perfect" and saved["still"] > 0 and _count(saved, "comeback_started") == 1 and _count(saved, "unit_fainted") == 0, "saved in time, it lives to evolve")


# Only the blow that lit the card is the answered one.
func _test_nobody_else_counts() -> void:
	var sim = BS.new(config, 9, {}, {"mode": "2v1", "seats": [{"side": "a1", "roster": ["charmander"]}, {"side": "b1", "roster": ["bulbasaur"]}, {"side": "a2", "roster": ["squirtle"]}]})
	sim.timed = TimedPress.new()
	sim.timed.seat("b1", "on", true)
	var move: String = sim.units["a1_0"].move_ids[0]
	var mine = sim.units["b1_0"]
	sim.timed._start(sim, "b1", mine, {"kind": "guard", "foe": "a1_0", "move": move, "left": 0.6, "tele": "", "cast": false})
	var prompt: Dictionary = sim.timed._open["b1"]
	prompt["grade"] = "perfect"
	_check(sim.timed.soften(sim, sim.units["a1_0"], mine, move, 40) == 20, "the blow that lit the card is softer")
	_check(sim.timed.soften(sim, sim.units["a2_0"], mine, move, 40) == 40, "the same move of another foe is not")
	prompt["grade"] = ""
	sim.timed.soften(sim, sim.units["a2_0"], mine, move, 40)
	_check(int(prompt["taken"]) == 0, "and is not given back afterwards")


# Remembering a battle, going a tick on and putting it back leaves no trace: the look ahead before a last blow rests on it.
func _test_put_back() -> void:
	var one = _hard()
	var two = _hard()
	var same := true
	while not one.is_over and one.elapsed < 60.0:
		one.step()
		var before := preload("res://scripts/battle/battle_rewind.gd").take(two)
		two.step()
		before.put_back()
		two.step()
		same = same and one.state_hash() == two.state_hash() and str(one.drain_events()) == str(two.drain_events())
	_check(same, "a battle put back every tick is the same battle, events and all")


func _test_slow_blows() -> void:
	for row in [["squirtle", 3, "canon_aqua_tail@blastoise"], ["squirtle", 1, "adventure_shell_sweep"], ["charmander", 3, "ember@charizard"],
			["snorlax", 1, "canon_body_slam@snorlax"], ["sentret", 2, "johto_furret_u_turn"], ["geodude", 3, "canon_heavy_slam@golem"]]:
		var sim = _sim(["player"], "on", true, 41, ["bulbasaur", "squirtle"], [row[0], "bulbasaur"])
		for side in sim.sides:
			sim.set_tactics(side, false)
		var foe = sim.units["opponent_0"]
		var mine = sim.units["player_0"]
		sim._apply_seat_bonus(foe, sim.config.creature(foe.creature_id), {"start_stage": row[1], "stat_mult": {"hp": 50.0, "attack": 3.0, "defense": 1.0}})
		while sim.elapsed < TimedPress.OPENING + 0.2:
			sim.step()
		sim.timed._open.clear()
		sim.timed._last.clear()
		for list in [sim.telegraphs, sim.projectiles, sim.ultimate_effects, sim.field_zones]:
			list.clear()
		sim.rules.sides["player"]["pokeballs"] = 3
		var spot := Vector2(240, 400)
		sim.drain_events()
		foe.position = spot - Vector2(0, mine.radius + foe.radius + 12.0)
		foe.facing = Vector2.DOWN
		foe.state = "attacking"
		foe.target_id = mine.id
		foe.current_move_id = row[2]
		foe.action_time_left = 0.5
		var due := -INF
		var hit := INF
		var closed := false
		var end: float = sim.elapsed + 1.6
		while sim.elapsed < end and hit == INF:
			mine.position = spot
			mine.state = "idle"
			mine.hp = mine.max_hp
			sim.step()
			for ev in sim.drain_events():
				if ev.type == "timing_open" and due == -INF:
					due = float(ev.time) + float(ev.left)
				elif ev.type == "timing_closed" and hit == INF:
					closed = true
				elif ev.type == "damage" and ev.target_id == mine.id and ev.move_id == row[2]:
					hit = float(ev.time)
		_check(absf(hit - due) <= TimedPress.PERFECT and not closed, "%s lights until it hits: due %s, hit %s, closed %s" % [row[2], due, hit, closed])


func _test_ultimates() -> void:
	var asked := 0
	var ids: Array = config.data.moves.keys().filter(func(move): return String(config.move(move).get("ultimate_pattern", "")) != "" and float(config.move(move).get("power", 0.0)) > 0.0)
	_check(ids.size() > 100, "all ultimates are tried: %d" % ids.size())
	for id in ids:
		var sim = _guard()
		sim.timed._open.clear()
		sim.timed._last["player"] = sim.elapsed
		var mine = sim.units["player_0"]
		var foe = sim.units["opponent_0"]
		foe.state = "idle"
		sim.start_signature(foe, id, mine.position)
		var spot: Vector2 = mine.position
		var moment := -1.0
		var hit := -1.0
		var ultimate := false
		for _n in 90:
			mine.position = spot
			mine.state = "recovering"
			mine.action_time_left = 9.0
			sim.rules.sides["player"]["pokeballs"] = 2
			sim.step()
			for ev in sim.drain_events():
				if ev.type == "timing_open" and moment < 0.0:
					moment = float(ev.time) + float(ev.left)
					ultimate = ev.ultimate
					_lights[ev.kind].append(id)
				elif ev.type == "timing_moved":
					moment = float(ev.time) + float(ev.left)
				elif ev.type == "damage" and ev.target_id == mine.id and ev.move_id == id and hit < 0.0 and moment >= 0.0:   # a weak first blow may land before a harder one lights the card
					hit = ev.time
			if hit >= 0.0:
				break
		_check(hit < 0.0 or moment < 0.0 or ultimate and absf(hit - moment) < TimedPress.PERFECT, "%s: lit for %s s, hit at %s s" % [id, moment, hit])
		asked += int(moment >= 0.0)
	_check(asked > ids.size() / 2, "most of them light the shield: %d of %d" % [asked, ids.size()])
	_check(_lights["dodge"].size() > 20 and _lights["guard"].size() > 20, "some light the switch, others the shield: %d and %d" % [_lights["dodge"].size(), _lights["guard"].size()])
	print("of %d ultimates %d light the switch and %d the shield" % [ids.size(), _lights["dodge"].size(), _lights["guard"].size()])


# A switch at the moment an ultimate lands: whoever leaves is not hit, and the newcomer is spared from the rest of it.
func _test_dodge() -> void:
	var asked := func(setup: Callable, wide := true) -> String:
		var sim = _guard()
		sim.timed._open.clear()
		sim.timed._looked.clear()
		sim.rules.sides["player"]["pokeballs"] = 3
		var mine = sim.units["player_0"]
		var foe = sim.units["opponent_0"]
		foe.state = "idle"
		setup.call(sim, mine)
		sim.start_signature(foe, _ultimate(wide), mine.position)
		for n in 40:
			mine.state = "recovering"
			mine.action_time_left = 9.0
			sim.step()
			if sim.timed._open.has("player"):
				return sim.timed._open["player"]["kind"]
		return ""
	_check(asked.call(func(_sim, _mine): pass) == "dodge", "an ultimate nobody walks out of lights the switch")
	_check(asked.call(func(_sim, _mine): pass, false) == "guard", "a narrow one lights the shield")
	_check(asked.call(func(sim, _mine): sim.rules.sides["player"]["swap_cd_left"] = 9.0) == "guard", "so does a wide one while the switch is resting")
	_check(asked.call(func(sim, _mine): sim.units["player_1"].hp = 0) == "guard", "and one without a reserve")
	for when in ["before", "after"]:
		var sim = _dodge()
		var foe = sim.units["opponent_0"]
		var out = sim.units["player_0"]
		var hp: int = out.hp
		var move: String = sim.timed._open["player"]["move"]
		sim.elapsed += 0.6
		if when == "after":
			DamageRules.apply_hit(sim, foe, out, move)
			_check(out.hp < hp, "the blow lands")
		var energy: float = sim.rules.sides["player"]["pokeballs"] + sim.rules.sides["player"]["pokeball_progress"]
		_check(_swap(sim, 0.0) == "perfect", "the switch %s the blow counts" % when)
		_check(out.hp == hp, "whoever left keeps their HP, %s the blow: %d of %d" % [when, out.hp, hp])
		_check(is_equal_approx(sim.rules.sides["player"]["pokeballs"] + sim.rules.sides["player"]["pokeball_progress"], energy - 1.0 + TimedPress.BACK["perfect"]), "a part of the price comes back")
		_check(sim.timed.soften(sim, foe, sim.units["player_1"], move, 40) == 20, "the newcomer is spared from the rest")
		_check(sim.timed.soften(sim, foe, sim.units["player_1"], "other", 40) == 40, "but from nothing else")
		sim.elapsed += TimedPress.COVER + 0.1
		sim.timed.tick(sim)
		_check(sim.timed.soften(sim, foe, sim.units["player_1"], move, 40) == 40, "and not for long")
	var early = _dodge()
	_check(_swap(early, -0.6) == "early" and early.active["player"] == "player_1", "too early it is an ordinary switch")
	_check(early.timed.soften(early, early.units["opponent_0"], early.units["player_1"], early.timed._open["player"]["move"], 40) == 40, "which adds nothing")
	var still = _dodge()
	_check(not still.timed.answers("player", "swap") and not still.timed.answers("player", "shield"), "nobody is switched while a partner evolves")


func _ultimate(wide: bool) -> String:
	return _lights["dodge" if wide else "guard"][0]


func _dodge():
	var sim = _guard()
	sim.rules.sides["player"]["pokeballs"] = 3
	sim.timed._open["player"]["kind"] = "dodge"
	return sim


func _swap(sim, off: float) -> String:
	var claim := {"prompt": sim.timed._open["player"]["id"], "off": off}
	_check(sim.play_card("player", "player_swap", {"unit_id": "player_1"}), "the switch can be played")
	return sim.timed.played(sim, "player", "swap", "player_0", claim)


func _test_whole_battles() -> void:
	var plain := _hash(false, false)
	_check(plain == _hash(true, false), "without presses the battle is exactly the same")
	var pressed := _hash(true, true)
	_check(pressed != plain, "presses change it")
	_check(pressed == _hash(true, true), "the same presses give the same battle again")


func _event(sim, type: String, more := {}) -> Dictionary:
	return {"type": type, "side": "player", "unit_id": "player_0", "prompt": 1, "time": sim.elapsed}.merged(more, true)


func _opening(sim, more := {}) -> Dictionary:
	return _event(sim, "timing_open", {"kind": "guard", "card": "shield", "foe": "opponent_0", "left": 0.5, "good": 0.17, "perfect": 0.07, "first": false}).merged(more, true)


func _view(sim, field := Rect2(0, 206, 720, 758)):
	var view := ArenaView.new()
	root.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_field_rect(field)
	return view


func _test_view() -> void:
	var sim = _guard(0.5)
	var view = _view(sim)
	await process_frame
	var cards = view._timing
	view.handle_event(_opening(sim))
	_check(cards._prompts.is_empty() and cards.lit("player").is_empty(), "cards of other screens are not lit")
	cards.set_keys({"player": {"x": 0.5, "y": 1.0, "seat": 1}})
	view.handle_event(_opening(sim))
	for n in 3:
		view._process(0.05)
	await process_frame
	var p = cards._prompts["player"]
	var now: Dictionary = cards.lit("player")
	_check(now.get("card") == "shield" and now.share < 0.6 and not now.hot, "the shield is lit: %s" % [now])
	_check(cards._dim.visible and cards._dark > 0.0, "the rest of the field goes dark")
	_check(p.at != Vector2.ZERO and p.from != Vector2.ZERO and p.at != p.from, "both creatures stay bright")
	# Snapshots that came late and all at once: the moment is when the attack hits, whatever the way took.
	for late in [0.1, 0.4, 1.0]:
		var began: float = sim.elapsed
		sim.elapsed += late
		cards.handle(_opening(sim, {"time": began}))
		_check(absf(cards._prompts["player"].moment - cards._now() - (0.5 - late)) < 0.01, "an event %s s older than its state is on time" % late)
	cards.handle(_opening(sim))
	p = cards._prompts["player"]
	sim.elapsed += 0.3
	cards._settle(p, cards._now())
	_check(absf(p.moment - cards._now() - 0.2) < 0.01, "a later state that came through faster corrects it")
	var set_to: float = p.moment
	sim.elapsed -= 0.2
	cards._settle(p, cards._now())
	_check(p.moment == set_to, "a slower one does not")
	for n in cards.RECENT:
		sim.elapsed += 0.001
		cards._settle(p, cards._now())
	_check(p.moment > set_to + 0.15, "but a referee that stood still moves the moment")
	cards.handle(_event(sim, "timing_moved", {"left": 1.2}))
	_check(absf(p.moment - cards._now() - 1.2) < 0.01, "an ultimate that comes later moves it too")
	cards.handle(_opening(sim))
	p = cards._prompts["player"]
	cards.stop({"side": "player", "prompt": 9})
	_check(p.played_at < 0.0 and not cards.lit("player").is_empty(), "a card for another prompt is ignored")
	cards.stop({"side": "player", "prompt": 1})
	_check(p.played_at >= 0.0 and cards.lit("player").is_empty() and p.grade == "" and p.word.get_size().x == 0.0, "the played card is dark at once and nothing is said yet")
	for n in 12:
		view._process(0.05)
	_check(not cards._dim.visible, "and the field is bright again")
	view.handle_event(_event(sim, "timing_result", {"kind": "guard", "grade": "perfect", "reward": "energy", "amount": 0.4}))
	_check(p.grade == "perfect" and p.word.get_size().x > 0.0 and p.more.get_size().x > 0.0, "the result is written")
	view.handle_event(_event(sim, "timing_guarded", {"amount": 7}))
	view.handle_event(_event(sim, "timing_guarded", {"amount": 5}))
	view.handle_event({"type": "timing_together", "sides": ["player", "other"], "time": sim.elapsed})
	view._process(0.016)
	await process_frame
	await process_frame
	_check(p.kept == 12 and p.both_at >= 0.0, "a real block and a shared moment are shown")
	_check(p.box.has_area() and view.field_rect.grow(1.0).encloses(p.box), "the words stand in the field: %s" % p.box)
	view.queue_free()
	await process_frame


# What nobody answered: hit or not hit, never a word about a block; and nothing comes back when the referee ends the prompt.
func _test_missed() -> void:
	var sim = _guard(0.5)
	var view = _view(sim)
	await process_frame
	var cards = view._timing
	cards.set_keys({"player": {"x": 0.5, "y": 1.0, "seat": 1}})
	var hit := {"type": "damage", "source_id": "opponent_0", "target_id": "player_0", "amount": 9, "time": sim.elapsed}
	for landed in [true, false]:
		cards.handle(_opening(sim))
		var p = cards._prompts["player"]
		p.opened = cards._now() - 1.0
		p.moment = cards._now()
		p.told = sim.elapsed
		if landed:
			cards.handle(hit)
		cards.update(0.016)
		_check(not p.hurt, "there is still time for the card")
		p.moment = cards._now() - p.good - 0.01
		cards.update(0.016)
		_check(p.hurt == landed and (p.word.get_size().x > 0.0) == landed, "only a real hit is mentioned: %s" % landed)
		_check(cards.lit("player").is_empty(), "the card is dark")
		cards.handle(_event(sim, "timing_closed"))
		_check((p.closed_at >= 0.0) != landed, "the end of the prompt changes nothing on the screen")
	# Early: one word, no shield around the creature.
	cards.handle(_opening(sim))
	cards.handle(_event(sim, "timing_result", {"kind": "guard", "grade": "early", "reward": "", "amount": 0.0}))
	var q = cards._prompts["player"]
	_check(not cards._won(q) and q.word.get_size().x > 0.0 and q.more.get_size().x == 0.0, "early is said and nothing else")
	view.queue_free()
	await process_frame


# Two partners on one spot: the words of both can be read.
func _test_two_on_one_spot() -> void:
	for calm in [false, true]:
		for apart in [Vector2.ZERO, Vector2(26, 8), Vector2(-30, -6), Vector2(4, 40)]:
			for corner in [Vector2(0.5, 0.5), Vector2(0.06, 0.5), Vector2(0.94, 0.5), Vector2(0.5, 0.06), Vector2(0.5, 0.95), Vector2(0.94, 0.95)]:
				var sim = _guard(0.5)
				sim.side_teams["opponent"] = sim.side_teams["player"]
				TeamView.set_trainers(sim, {"player": {"name": "Ayao", "player": 0, "mark": 1}, "opponent": {"name": "Xiaowei", "player": 1, "mark": 2}})
				var view = _view(sim)
				var mine = sim.units["player_0"]
				mine.position = sim.arena.clamp_unit(sim.arena.size * corner, mine.radius)
				sim.units["opponent_0"].position = sim.arena.clamp_unit(mine.position + apart, mine.radius)
				for n in 3:
					view._process(0.016)
				var cards = view._timing
				cards.calm = calm
				cards.set_keys({"player": {"seat": 1, "x": 0.1, "y": 1.0}, "opponent": {"seat": 2, "x": 0.9, "y": 1.0}})
				for row in [["player", "player_0", 1], ["opponent", "opponent_0", 2]]:
					var who := {"side": row[0], "unit_id": row[1], "prompt": row[2]}
					cards.handle(_opening(sim, who))
					cards.handle(_event(sim, "timing_result", {"kind": "guard", "grade": "perfect", "reward": "", "amount": 0.0}).merged(who, true))
					cards.handle(_event(sim, "timing_guarded", {"amount": 12}).merged(who, true))
				view._process(0.016)
				await process_frame
				await process_frame
				var one: Rect2 = cards._prompts["player"].box
				var two: Rect2 = cards._prompts["opponent"].box
				_check(one.has_area() and two.has_area() and not one.intersects(two), "both can be read, %s apart at %s: %s %s" % [apart, corner, one, two])
				_check(view.field_rect.grow(1.0).encloses(one) and view.field_rect.grow(1.0).encloses(two), "they stay on the field, %s at %s: %s %s" % [apart, corner, one, two])
				view.queue_free()


# On a phone the hand is drawn below the field: the shield there is lit, and playing it is the same tap as always.
func _test_card_on_a_phone() -> void:
	var sim = _guard(0.8)
	sim.rules.sides["player"]["pokeballs"] = 5
	var hud := JourneyHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	hud.setup(sim, "player")
	hud.lit = func(): return {"card": "shield", "share": 0.5, "hot": true}
	await process_frame
	await process_frame
	var spot := hud.lit_slot("shield")
	_check(spot.has_area() and hud._was_lit and not hud.lit_slot("nothing").has_area(), "the shield is found in the hand")
	var played: Array = []
	hud.card_play_requested.connect(func(id, target): played.append([id, target]))
	hud._on_pointer_down("touch", 0, spot.get_center())
	hud._on_pointer_up("touch", 0, spot.get_center())
	_check(played.size() == 1 and played[0][0] == "player_shield", "one tap on it plays it: %s" % [played])
	hud.queue_free()
