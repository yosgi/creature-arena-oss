extends SceneTree

# Gym field rules (scripts/battle/gym_rules.gd, scripts/view/gym_view.gd):
#   godot --headless --path . -s res://tests/battle/test_gym_rules.gd
# normal matches have no gym field, equal seeds match exactly, every rule is announced before it
# acts, both sides are treated alike, high tide never leaves a creature in the water, and the view
# can draw a whole match from snapshots without errors.

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const Rules := preload("res://scripts/battle/gym_rules.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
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
	_check(Rules.create("") == null and Rules.create("lava") == null, "unknown rule gives null")
	_test_symmetry()
	for kind in Rules.KINDS:
		_test_rule(kind)
		await _test_screen(kind)
	var plain = _sim("", 3)
	_check(not plain.snapshot("player").has("gym"), "plain battle carries no gym field")
	_check(logger.lines.is_empty(), "no errors: %s" % [logger.lines.slice(0, 4)])
	if failures.is_empty():
		print("PASS gym rules: %d checks" % checks)
		quit(0)
		return
	for f in failures:
		printerr("FAIL ", f)
	quit(1)


func _sim(kind: String, seed_no: int):
	var sim = BS.new(BC.load_default().for_adventure(), 900 + seed_no)
	sim.gym = Rules.create(kind)
	return sim


func _test_symmetry() -> void:
	for points in [Rules.ROCKS, Rules.BENTO_SPOTS]:
		var sum := Vector2.ZERO
		for p in points:
			sum += p
		_check(sum == Vector2.ZERO, "devices balance around the centre")
	var rule = Rules.create("wind")
	rule._flip = 1
	var total := Vector2.ZERO
	for n in 4:
		total += rule.wind_at(n)
	_check(total == Vector2.ZERO, "one round of wind favours nobody")


func _test_rule(kind: String) -> void:
	var a = _sim(kind, 1)
	var b = _sim(kind, 1)
	var beats: Array = []
	for n in 1500:
		a.advance(DT)
		b.advance(DT)
		for ev in a.drain_events():
			if str(ev.get("type", "")) == "gym_beat":
				beats.append(str(ev["phase"]))
		b.drain_events()
		if a.is_over:
			break
		if kind == "tide" and str(a.gym.phase) == "high":
			for u in a.all_on_field_units():
				if a.arena.clamp_unit(u.position, u.radius).distance_to(u.position) > 1.0:
					_check(false, "tide: %s stands in the water at %s" % [u.id, u.position])
					return
	_check(var_to_str(a.snapshot("player")) == var_to_str(b.snapshot("player")), kind + ": same seed, same battle")
	var order: Array = {"tide": ["bell", "rise", "high", "wave_warn", "wave"], "wind": ["warn", "blow"], "bento": ["warn", "out"]}[kind]
	var at := -1
	for phase in order:
		var next := beats.find(phase, at + 1)
		_check(next > at, "%s: %s comes in order (%s)" % [kind, phase, beats.slice(0, 8)])
		at = next


# A mirror draws the whole match from snapshots and events alone, from both perspectives.
func _test_screen(kind: String) -> void:
	var host = _sim(kind, 2)
	var mirror = BS.new(host.config)
	mirror.load_snapshot(JSON.parse_string(JSON.stringify(host.snapshot("player"))))
	for side in ["player", "opponent"]:
		var vp := SubViewport.new()
		vp.size = Vector2i(720, 1280)
		root.add_child(vp)
		var view: Node2D = ArenaView.new()
		vp.add_child(view)
		view.setup(mirror, SpriteLibrary.new())
		for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
			n.set_process(false)
		view.set_viewer_side(side)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		var lines := {}
		var until: float = host.elapsed + 32.0
		var frames := 0
		while not host.is_over and host.elapsed < until:
			host.advance(DT * 3.0)
			mirror.load_snapshot(JSON.parse_string(JSON.stringify(host.snapshot("player"))))
			for ev in host.drain_events():
				view.handle_event(ev)
			view._process(DT * 3.0)
			lines[String(mirror.gym_view.get("line", ""))] = true
			frames += 1
			if frames % 6 == 0:
				await process_frame
		lines.erase("")
		for key in lines:
			_check(Loc.t(key) != key, "line has a translation: " + key)
		if side == "player":
			_check(not lines.is_empty(), kind + ": says what is coming")
		vp.queue_free()
		await process_frame


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)
