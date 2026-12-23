extends SceneTree

# Long local battle with real sprites and effects. Run manually with:
# godot --headless --path . -s res://tests/view/test_battle_soak.gd -- --mode=2v2

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

const DT := 1.0 / 30.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var cfg = BattleConfig.load_default()
	var mode := "2v2" if OS.get_cmdline_user_args().has("--mode=2v2") else "1v1"
	var match_data := {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": ["onix", "magikarp", "lapras"]},
		{"side": "opponent", "team": "B", "roster": ["moltres", "articuno", "weedle"]},
	]}
	if mode == "2v2":
		match_data = {"mode": "2v2", "seats": [
			{"side": "a1", "team": "A", "roster": ["onix", "magikarp", "lapras"]},
			{"side": "a2", "team": "A", "roster": ["pikachu", "charmander", "bulbasaur"]},
			{"side": "b1", "team": "B", "roster": ["moltres", "articuno", "weedle"]},
			{"side": "b2", "team": "B", "roster": ["snorlax", "zapdos", "squirtle"]},
		]}
	var sim = BattleSim.new(cfg, 2206, {}, match_data)
	if not sim.match_issues.is_empty() or sim.sides.size() != (4 if mode == "2v2" else 2):
		printerr("battle soak: invalid roster or seat count: %s" % [sim.match_issues])
		quit(1)
		return
	for unit in sim.units.values():
		unit.max_hp = 1000000
		unit.hp = unit.max_hp
	var view := ArenaView.new()
	root.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	var samples: Array[int] = []
	for frame in 30 * 480:
		sim.advance(DT)
		for ev in sim.drain_events():
			view.handle_event(ev)
		view._process(DT)
		view.get_terrain_renderer()._process(DT)
		view.get_effect_layer()._process(DT)
		view.get_pixel_effect_layer()._process(DT)
		if frame % (30 * 60) == 0:
			samples.append(int(Performance.get_monitor(Performance.MEMORY_STATIC)))
			if view.get_effect_layer().effect_count() > 64 or view.get_pixel_effect_layer().effect_count() > 64:
				printerr("battle soak: effect cap exceeded")
				quit(1)
				return
	if not sim.is_over:
		printerr("battle soak: 8-minute time limit did not end the match")
		quit(1)
		return
	print("PASS battle soak %s: memory MiB at each minute: %s" % [mode, samples.map(func(x: int) -> int: return x / 1048576)])
	quit(0)
