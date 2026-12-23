extends SceneTree

# Whose creature it is, and how far the energy has charged: names of the trainers on tags, messages
# and markers, treated as plain text, and balls that never look full before they are.

const MockSim := preload("res://tests/support/ui_mock_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const DrawnGlyphs := preload("res://scripts/i18n/drawn_glyphs.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TRAINERS := {"a1": {"name": "Mia", "mark": 1}, "a2": {"name": "小明", "mark": 2}, "b1": {"name": "海音", "mark": 0}}

# Records how full each ball is drawn.
class CountingHud extends BattleHud:
	var levels: Array[float] = []
	func _draw_ball_charge(c: Vector2, r: float, level: float, a: float, flash: bool) -> void:
		levels.append(level)
		super._draw_ball_charge(c, r, level, a, flash)

var failures: Array[String] = []


func _initialize() -> void:
	Loc.warn_missing = false
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	root.size = Vector2i(720, 1280)   # a real size, or the smallest allowed text is as tall as the field
	_test_plain_names()
	_test_glyphs()
	await _test_tags()
	await _test_messages()
	await _test_energy()
	for failure in failures:
		printerr("  " + failure)
	print("test_battle_owners: %s" % ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)


func _test_plain_names() -> void:
	_check(TeamView.plain_name(" a\nb\t{name}\u202e ") == "abname", "control characters and braces are removed: '%s'" % TeamView.plain_name(" a\nb\t{name}\u202e "))
	_check(TeamView.plain_name("[b]x[/b]") == "[b]x[/b]", "markup stays text")
	_check(TeamView.plain_name("x".repeat(500)).length() == TeamView.MAX_NAME, "names are limited")
	var sim = MockSim.new(1, 0.0, {}, {})
	TeamView.set_trainers(sim, {"player": "no entry", "opponent": {"mark": 99}})
	_check(TeamView.trainer_name(sim, "player") == "" and TeamView.mark(sim, "player", "opponent") == 2, "malformed entries are harmless")


# A bitmap for a character the font lacks makes it available at its width.
func _test_glyphs() -> void:
	var odd := "\u9e4f\u6dfc"      # characters no text of the game uses
	var missing := DrawnGlyphs.missing("ok" + odd)
	if missing == "":
		return      # the font has them after all
	_check(DrawnGlyphs.missing(missing) == "", "each character is asked for once")
	var image := Image.create(50, 68, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var png := Marshalls.raw_to_base64(image.save_png_to_buffer())
	DrawnGlyphs.add([{"char": missing[0], "width": 50, "png": png}, {"char": "", "png": ""}, "junk"])
	_check(Loc.font().get_string_size(missing[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x > 20.0, "drawn character has a width")


func _view(sim, viewer: String) -> Node2D:
	var view := ArenaView.new()
	root.add_child(view)
	view.setup(sim, null)
	view.set_viewer_side(viewer)
	view.set_field_rect(Rect2(0, 90, 720, 878))
	return view


func _test_tags() -> void:
	Loc.set_locale("en")
	var sim = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
	TeamView.set_trainers(sim, TRAINERS)
	var view := _view(sim, "a1")
	for i in 3:
		await process_frame
	var tags: Dictionary = {}
	for tag in view._labels_view.name_tags.shown():
		tags[tag.side] = tag
	_check(tags.size() == 4, "every active creature has a tag (%d)" % tags.size())
	_check(tags["a1"].name == "Mia" and tags["a1"].mark == 1 and tags["a2"].mark == 2 and tags["b1"].name == "海音" and tags["b1"].mark == 0, "names and marks")
	_check(tags["b2"].name == "" and tags["b2"].width > 30.0, "nobody known: the creature's name")
	_check(tags["a1"].color != tags["a2"].color and tags["a1"].color != tags["b1"].color, "distinct colours")
	var line = tags["a1"].line
	for side in ["a1", "a2", "b1", "b2"]:
		sim.get_active_unit(side).position = Vector2(300, 400)
	await create_timer(0.3).timeout
	var rects: Array = view._labels_view.name_tags.shown().map(func(t): return t.rect)
	for i in rects.size():
		for j in i:
			_check(not (rects[i] as Rect2).intersects(rects[j]), "tags do not cover each other")
	_check(view._labels_view.name_tags.shown().any(func(t): return t.line == line), "text is laid out once")
	# Rows of status icons (a raised shield, for example) and tags leave each other room, alone and in a crowd, also at
	# the top of the field.
	for place in [Vector2(300, 400), Vector2(200, 40), Vector2(300, 560)]:
		for spread in [0.0, 24.0, 160.0]:
			for i in 4:
				var u = sim.get_active_unit(["a1", "a2", "b1", "b2"][i])
				u.position = place + Vector2(spread * (i % 2), spread * 0.4 * (i / 2))
				u.statuses = {"protect": {"time_left": 3.0, "stacks": 1}, "atk_up": {"time_left": 5.0, "stacks": 2}}
			await create_timer(0.7).timeout
			var shown: Array = view._labels_view.name_tags.shown().map(func(t): return t.rect)
			_check(view._status_rows.size() == 4, "every creature shows its row (%d)" % view._status_rows.size())
			for i in shown.size():
				for j in i:
					_check(not (shown[i] as Rect2).intersects(shown[j]), "tags stay apart at %s, %s" % [place, spread])
				for row in view._status_rows:
					_check(not (shown[i] as Rect2).intersects(row["rect"]), "no tag under a status row at %s, %s: %s %s" % [place, spread, shown[i], view._status_rows.map(func(r): return r["rect"])])
	# The same people keep their colours for the other player.
	var second = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
	TeamView.set_trainers(second, TRAINERS)
	_check(TeamView.side_color(second, "a2", "a1") == tags["a1"].color, "colour does not depend on the viewer")
	view.free()
	# Without trainers everything stays as it was.
	var plain = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
	_check(BattleText.resolve(TeamView.tag_ref(plain, "a1", "a2")) == Loc.t("battle.tag.mate"), "arena wording without names")
	_check(TeamView.side_color(plain, "a1", "a2") == TeamView.MATE, "arena colours without names")


func _test_messages() -> void:
	var sim = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
	var hud := BattleHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	hud.setup(sim, "a1")
	var foe := str(sim.active["b1"])
	hud.handle_event({"type": "unit_fainted", "side": "b1", "unit_id": foe})
	_check(hud.get_feedback_text().begins_with("Rival"), "unknown opponents stay the rival: " + hud.get_feedback_text())
	TeamView.set_trainers(sim, TRAINERS)
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		hud.handle_event({"type": "unit_fainted", "side": "b1", "unit_id": foe})
		_check(hud.get_feedback_text().begins_with("海音"), "message names the opponent: " + hud.get_feedback_text())
		hud._feedback_until = -1.0
		hud.handle_event({"type": "barrel_broken", "side": "a2"})
		_check(hud.get_feedback_text().begins_with("小明"), "message names the friend: " + hud.get_feedback_text())
		hud._feedback_until = -1.0
	for table in Loc._tables.values():
		for key in table:
			if str(key).begins_with("battle.feed.rival_") or str(key).begins_with("battle.feed.mate_"):
				_check("{who}" in str(table[key]), "%s names its subject" % key)
	Loc.set_locale("en")
	hud.free()
	await process_frame


func _test_energy() -> void:
	var sim = MockSim.new(1, 0.0, {}, {})
	var hud := CountingHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	sim.set_pokeballs("player", 1)
	hud.setup(sim, "player")
	hud._shown_energy = 1.0
	for step in [[1.0, 0.4], [1.4, 0.4], [1.98, 0.4]]:
		hud._shown_energy = step[0]
		hud.draw.connect(func(): hud.levels.clear(); hud._draw_cost(Vector2(50, 50), 2, 1.0, 1.0, 200.0, step[0]), CONNECT_ONE_SHOT)
		hud.queue_redraw()
		await process_frame
		await process_frame
		_check(hud.levels[0] == 1.0 and hud.levels[1] < 1.0, "first ball full, second charging at %s" % step[0])
	_check(hud._cost_text(2, 1.98) == "1/2" and hud._cost_text(2, 0.5) == "0/2" and hud._cost_text(2, 3.2) == "2/2", "partner call counts whole balls")
	# The drawn value rises smoothly, never passes the real one and falls at once when energy is spent.
	hud._shown_energy = 0.0
	hud._process_frame(0.1)
	_check(hud._shown_energy > 0.0 and hud._shown_energy < 1.0, "rises over several frames")
	for i in 30:
		hud._process_frame(0.1)
	_check(is_equal_approx(hud._shown_energy, hud._energy()), "reaches the real value")
	sim.set_pokeballs("player", 0)
	hud._process_frame(0.001)
	_check(hud._shown_energy <= hud._energy() and hud._shown_energy < 1.0, "falls at once")
	hud.free()
	await process_frame
