extends SceneTree

# The story battle "hold on until help arrives" (scripts/battle/story_stand.gd). Normal matches have
# no story field and normal damage. However hard either side is hit, it reaches the same ending: the
# last unit of each seat never falls, and the helpers stay out of the rosters. A mirror restores
# what the view needs, view and HUD can draw it all, and the result reads "driven off".

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const Stand := preload("res://scripts/battle/story_stand.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const DT := 1.0 / 30.0


class CaptureLogger extends Logger:
	var lines: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		lines.append("%s %s (%s:%d %s)" % [code, rationale, file, line, function])


var failures: Array[String] = []
var checks := 0
var logger := CaptureLogger.new()


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.set_locale("zh_CN")
	_run.call_deferred()


func _run() -> void:
	_test_plain_battle()
	for seed_no in 3:
		_test_extremes(seed_no, 99999, 0)
		_test_extremes(seed_no, 0, 99999)
		_test_extremes(seed_no, 99999, 99999)
		_test_extremes(seed_no, 0, 0)
	_test_late_damage()
	await _test_screen()
	_check(logger.lines.is_empty(), "no errors: %s" % [logger.lines.slice(0, 4)])
	if failures.is_empty():
		print("PASS story stand: %d checks" % checks)
		quit(0)
		return
	for f in failures:
		printerr("FAIL ", f)
	quit(1)


func _sim(seed_no: int, stand := true):
	var sim = BS.new(BC.load_default().for_adventure(), 700 + seed_no)
	if stand:
		sim.story = Stand.new("player", "opponent", {"family": "mareep", "stage": 3, "mult": 1.2})
	return sim


func _test_plain_battle() -> void:
	var sim = _sim(0, false)
	_check(not sim.snapshot("player").has("story"), "ordinary battles carry no story field")
	var u = sim.get_active_unit("player")
	sim.take_damage_hp(u, 99999)
	_check(u.hp == 0, "ordinary battles still knock out")


# Adds fixed damage to both sides every 0.5 s (0 is normal combat) and checks the ending.
func _test_extremes(seed_no: int, to_party: int, to_foe: int) -> void:
	var sim = _sim(seed_no)
	var label := "seed %d party-%d foe-%d" % [seed_no, to_party, to_foe]
	var seen: Array[String] = []
	var mends := 0
	var helper_lines := 0
	var worst_foe := 1.0
	var always_standing := true
	while not sim.is_over and sim.elapsed < 90.0:
		sim.advance(DT)
		if sim.tick % 15 == 0 and not sim.is_over:
			var mine = sim.get_active_unit("player")
			if mine != null and to_party > 0:
				sim.take_damage_hp(mine, to_party)
			var foe = sim.get_active_unit("opponent")
			if foe != null and to_foe > 0:
				sim.take_damage_hp(foe, to_foe)
		if not seen.has(sim.story.phase):
			seen.append(sim.story.phase)
		worst_foe = minf(worst_foe, sim.units[sim.teams["opponent"][0]].hp_ratio())
		always_standing = always_standing and sim.teams["player"].any(func(uid): return sim.units[uid].hp > 0)
		for ev in sim.drain_events():
			if ev["type"] == "story_beat" and ev["phase"] == "mend":
				mends += 1
			if ev["type"] == "partner_summoned" and String(ev["unit_id"]) == "player_story":
				helper_lines += 1
	_check(sim.is_over and sim.winner_team == "A" and sim.end_reason == Stand.REASON, label + ": driven off (%s)" % sim.end_reason)
	_check(seen == ["hold", "call", "helper", "leave"], label + ": phases %s" % [seen])
	_check(sim.elapsed >= 40.0 and sim.elapsed <= 75.0, label + ": lasts %.1f s" % sim.elapsed)
	_check(always_standing, label + ": someone is always standing")
	_check(worst_foe > 0.15, label + ": Suicune is never beaten (%.2f)" % worst_foe)
	_check(helper_lines == 1 and sim.units.has("player_story"), label + ": Ampharos joins once")
	_check(not sim.teams["player"].has("player_story"), label + ": Ampharos is not on the roster")
	if to_foe > 0:
		_check(mends >= 2, label + ": wounds close again (%d)" % mends)


# Damage arriving during the retreat no longer changes the result.
func _test_late_damage() -> void:
	var sim = _sim(9)
	while sim.story.phase != "leave" and sim.elapsed < 90.0:
		sim.advance(DT)
	var before := {}
	for uid in sim.units:
		before[uid] = sim.units[uid].hp
		sim.take_damage_hp(sim.units[uid], 5000)
	for uid in sim.units:
		_check(sim.units[uid].hp == before[uid], "nobody is hurt while Suicune leaves")


# A mirror, like the browser's, draws the whole battle from snapshots and events.
func _test_screen() -> void:
	var sim = _sim(4)
	var mirror = BS.new(sim.config)
	mirror.load_snapshot(JSON.parse_string(JSON.stringify(sim.snapshot("player"))))
	var vp := SubViewport.new()
	vp.size = Vector2i(720, 1280)
	root.add_child(vp)
	var view: Node2D = ArenaView.new()
	vp.add_child(view)
	view.setup(mirror, SpriteLibrary.new())
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.set_viewer_side("player")
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var hud = HUD.new()
	hud.size = Vector2(720, 1280)
	vp.add_child(hud)
	hud.setup(mirror, "player")
	var lines := {}
	var helper_seen := false
	var veil := 1.0
	var frames := 0
	while not sim.is_over and sim.elapsed < 90.0:
		sim.advance(DT * 3.0)
		mirror.load_snapshot(JSON.parse_string(JSON.stringify(sim.snapshot("player"))))
		for ev in sim.drain_events():
			view.handle_event(ev)
			hud.handle_event(ev)
		view._process(DT * 3.0)
		lines[String(mirror.story_view.get("line", ""))] = true
		var units: Dictionary = view.get("_views")
		helper_seen = helper_seen or (units.has("player_story") and units["player_story"].is_drawable())
		veil = minf(veil, units[String(sim.active["opponent"])].veil) if units.has(String(sim.active["opponent"])) else veil
		frames += 1
		if frames % 6 == 0:
			await process_frame
	for key in ["mend1", "spent", "helper", "push", "leave", "gone"]:
		var id: String = "battle.story.stand." + key
		_check(lines.has(id) and Loc.t(id) != id, "line shown: " + key)
	_check(helper_seen, "Ampharos is on screen")
	_check(veil < 0.05, "Suicune fades into the mist (%.2f)" % veil)
	_check(view.get_end_outcome() != "" and not view.get_end_beat().has("ko") and (view.get_end_beat()["winners"] as Array).is_empty(), "no K.O. and no victory show")
	hud.skip_result_intro()
	_check(hud.get_result_text() == "%s|%s" % [Loc.t("battle.result.driven_off"), Loc.t("battle.result.reason.driven_off")], "result reads as driven off (%s)" % hud.get_result_text())
	vp.queue_free()
	await process_frame


func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures.append(label)
