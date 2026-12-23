extends SceneTree

# Evolution under pressure (scripts/battle/comeback.gd): only marked units, only at half HP, once, with the whole field
# standing still meanwhile, and the same battle again from the same input.

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const Comeback := preload("res://scripts/battle/comeback.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const DT := 1.0 / 30.0

var failures: Array[String] = []
var checks := 0
var config


func _initialize() -> void:
	Loc.set_locale("en")
	config = BC.load_default().for_adventure()
	_run.call_deferred()


func _run() -> void:
	_test_moment()
	_test_not_eligible()
	_test_waits_for_trainer()
	_test_both_players()
	_test_other_family()
	_test_same_again()
	await _test_view()
	for form in ["jolteon", "espeon", "umbreon", "eevee"]:
		await _test_family_view(form)
	for f in failures:
		printerr("FAIL ", f)
	if failures.is_empty():
		print("PASS comeback: %d checks" % checks)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)


func _sim(side := "player", into := {"family": "charmander", "stage": 2}):
	var sim = BS.new(config, 41, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["charmander", "squirtle"]}, {"side": "opponent", "roster": ["squirtle", "bulbasaur"]}]})
	sim.comeback = Comeback.new()
	if not into.is_empty():
		sim.comeback.allow(side, [{"comeback": into}, {}])
	for n in 90:
		sim.step()
	sim.drain_events()
	return sim


func _types(events: Array) -> Array:
	return events.map(func(ev): return ev.type)


func _test_moment() -> void:
	var sim = _sim()
	var u = sim.units["player_0"]
	var foe = sim.units["opponent_0"]
	u.hp = ceili(u.max_hp * 0.52)
	sim.comeback.watch(sim)
	_check(not sim.comeback.frozen(), "nothing happens above half HP")
	u.hp = floori(u.max_hp * 0.4)
	var share: float = u.hp_ratio()
	var old_max: int = u.max_hp
	sim.comeback.watch(sim)
	_check(sim.comeback.frozen(), "the moment starts at half HP")
	var tick: int = sim.tick
	var clock: float = sim.elapsed
	var still := [foe.hp, foe.position, foe.action_cooldown, sim.projectiles.size()]
	var steps := 0
	while sim.comeback.frozen() and steps < 200:
		sim.step()
		steps += 1
	_check(absf(steps * sim.tick_delta - Comeback.TIME) < 0.1, "it lasts %.2f s" % (steps * sim.tick_delta))
	_check(sim.tick == tick and sim.elapsed == clock, "both clocks wait")
	_check(still == [foe.hp, foe.position, foe.action_cooldown, sim.projectiles.size()], "the field stands still")
	_check(u.evolution_stage == 2 and u.max_hp > old_max, "the new form has its own HP")
	_check(absf(u.hp_ratio() - share - Comeback.HEAL) < 0.01, "the HP share is kept, plus a modest heal")
	var events: Array = _types(sim.drain_events())
	_check(events.count("comeback_started") == 1 and events.count("evolved") == 1, "one start and one evolution")
	u.hp = 1
	sim.comeback.watch(sim)
	_check(not sim.comeback.frozen() and sim.comeback.done == ["player_0"], "only once per battle")
	sim.step()
	_check(sim.tick == tick + 1, "the battle goes on")


func _test_not_eligible() -> void:
	var sim = _sim("player", {})
	sim.units["player_0"].hp = 1
	sim.units["opponent_0"].hp = 1
	sim.comeback.watch(sim)
	_check(not sim.comeback.frozen(), "units without the entry never evolve")
	sim = _sim()
	sim.units["player_0"].hp = 0
	sim.comeback.watch(sim)
	_check(not sim.comeback.frozen(), "a knocked out partner does not come back")


func _test_waits_for_trainer() -> void:
	var sim = _sim()
	sim.comeback.absent["player"] = true
	sim.units["player_0"].hp = 5
	sim.comeback.watch(sim)
	_check(not sim.comeback.frozen(), "it waits while the AI plays for the trainer")
	sim.comeback.absent.erase("player")
	sim.comeback.watch(sim)
	_check(sim.comeback.frozen(), "and happens once the trainer is back")


func _test_both_players() -> void:
	var sim = BS.new(config, 5, {}, {"mode": "2v1", "seats": [{"side": "a1", "roster": ["charmander"]},
		{"side": "a2", "roster": ["bulbasaur"]}, {"side": "b1", "roster": ["squirtle"]}]})
	sim.comeback = Comeback.new()
	sim.comeback.allow("a1", [{"comeback": {"family": "charmander", "stage": 2}}])
	sim.comeback.allow("a2", [{"comeback": {"family": "bulbasaur", "stage": 2}}])
	for n in 90:
		sim.step()
	for uid in ["a1_0", "a2_0"]:
		sim.units[uid].hp = floori(sim.units[uid].max_hp * 0.3)
	sim.comeback.watch(sim)
	var tick: int = sim.tick
	for n in 200:
		if not sim.comeback.frozen():
			break
		sim.step()
	_check(sim.comeback.done == ["a1_0", "a2_0"], "both evolve, one after the other: %s" % [sim.comeback.done])
	_check(sim.tick == tick, "nobody is hit between the two")


# Some final forms of Eevee are families of their own in the battle data.
func _test_other_family() -> void:
	var sim = BS.new(config, 9, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": ["eevee"]}, {"side": "opponent", "roster": ["squirtle"]}]})
	sim.comeback = Comeback.new()
	var stages: Array = config.creature("jolteon").get("evolution", {}).get("stages", [])
	sim.comeback.allow("player", [{"comeback": {"family": "jolteon", "stage": maxi(1, stages.size())}}])
	for n in 90:
		sim.step()
	sim.units["player_0"].hp = 20
	for n in 60:
		sim.step()
	var u = sim.units["player_0"]
	_check(u.creature_id == "jolteon" and u.type == "electric", "Eevee becomes %s (%s)" % [u.creature_id, u.type])
	var mirror = BS.new(config)
	mirror.load_snapshot(sim.snapshot("player"))
	_check(mirror.units["player_0"].creature_id == "jolteon" and mirror.units["player_0"].move_ids == u.move_ids, "a client shows the new form and moves")
	for n in 300:
		sim.step()
	_check(sim.tick > 300, "the battle goes on with the new family")


func _test_same_again() -> void:
	var seen := []
	for n in 2:
		var sim = _sim()
		sim.units["player_0"].hp = floori(sim.units["player_0"].max_hp * 0.4)
		for k in 600:
			sim.step()
		seen.append(sim.state_hash())
	_check(seen[0] == seen[1], "the same input gives the same battle")


# Another family brings its own pictures, also into a view that exists already.
func _test_family_view(form: String) -> void:
	var library := SpriteLibrary.new()
	var view := ArenaView.new()
	root.add_child(view)
	var sim = BS.new(config, 41, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["eevee", "squirtle"]}, {"side": "opponent", "roster": ["squirtle", "bulbasaur"]}]})
	sim.comeback = Comeback.new()
	var stage := 1 if form == "jolteon" else 2
	sim.comeback.allow("player", [{"comeback": {"family": form, "stage": stage}}, {}])
	view.setup(sim, library)
	view.set_viewer_side("player")
	view.set_field_rect(Rect2(0, 206, 720, 758))
	for n in 170:
		if n == 90:
			sim.units["player_0"].hp = floori(sim.units["player_0"].max_hp * 0.4)
		sim.step()
		for ev in sim.drain_events():
			view.handle_event(ev)
		view._process(DT)
	var u = sim.units["player_0"]
	var creature: Dictionary = view._creatures.get(str(u.creature_id), {})
	var want: String = str(creature.get("sprite_dir", ""))
	for st in creature.get("evolution", {}).get("stages", []):
		if int(st["stage"]) == int(u.evolution_stage) and str(st.get("sprite_dir", "")) != "":
			want = str(st["sprite_dir"])
	var v = view._views["player_0"]
	_check(v.creature_id == str(u.creature_id) and v.evolution_stage == int(u.evolution_stage), "%s: the view follows the new family" % form)
	_check(form == "jolteon" or str(v.stage_sprite_dirs.get(stage, "")) == want, "%s: the pictures of this family are registered" % form)
	_check(v.sprites == library.get_sprite_set(want, v.placeholder_color) or v.sprites.is_placeholder, "%s: its own pictures, %s" % [form, want])
	view.queue_free()
	await process_frame


func _test_view() -> void:
	var view := ArenaView.new()
	root.add_child(view)
	var sim = _sim()
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_field_rect(Rect2(0, 206, 720, 758))
	await process_frame
	sim.units["player_0"].hp = floori(sim.units["player_0"].max_hp * 0.4)
	var lines := {}
	for n in 80:
		sim.step()
		for ev in sim.drain_events():
			view.handle_event(ev)
		view._process(DT)
		await process_frame
		lines[view._comeback._line] = true
	_check(lines.has("Charmander refuses to lose!") and lines.has("It evolved into Charmeleon!"), "both lines are shown: %s" % [lines.keys()])
	_check(not view._comeback.active() and view._views["player_0"].radiance == 0.0, "nothing is left over")
	view.queue_free()
