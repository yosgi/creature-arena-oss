extends SceneTree
const Awards := preload("res://scripts/ui/battle_awards.gd")
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _row(id: String, damage: int, healing: int, taken: int) -> Dictionary:
	return {"unit_id": id, "damage": damage, "healing": healing, "received": taken}

func _run() -> void:
	var rows := [_row("dps", 900, 0, 100), _row("healer", 100, 1000, 100), _row("tank", 100, 0, 800)]
	var original := rows.duplicate(true)
	var awards := Awards.select(rows)
	_check(awards.mvp == "dps", "strong damage contribution earns MVP")
	_check(awards.leaders.damage.unit_id == "dps" and awards.leaders.healing.unit_id == "healer" and awards.leaders.received.unit_id == "tank", "three contribution awards can recognize different Pokémon")
	_check(rows == original, "award selection never mutates the underlying counters")
	awards = Awards.select([_row("dps", 500, 0, 100), _row("healer", 200, 1000, 500)])
	_check(awards.mvp == "healer", "effective healing contribution can earn MVP")
	awards = Awards.select([_row("dps", 500, 0, 100), _row("tank", 400, 0, 1900)])
	_check(awards.mvp == "tank", "a tank can earn MVP through output and damage taken")
	_check(not awards.leaders.has("healing"), "no zero-healing consolation award is fabricated")
	_check(Awards.select([_row("a", 0, 0, 0)]).is_empty() and Awards.select([]).is_empty(), "no contribution means no invented MVP")
	var tied := [_row("b", 10, 0, 10), _row("a", 10, 0, 10)]
	_check(Awards.select(tied).mvp == "a", "stable IDs break MVP ties")
	tied.reverse()
	_check(Awards.select(tied).mvp == "a", "list order cannot change tied team MVP")
	await _test_team_and_layout()
	Loc.set_locale("en")
	if failures.is_empty():
		print("PASS test_battle_awards: %d checks" % checks)
		quit(0)
	else:
		for message in failures: printerr("FAIL: ", message)
		quit(1)

func _test_team_and_layout() -> void:
	var cfg = BC.load_default()
	var sim = BS.new(cfg, 8404, {}, BS.default_match(cfg, "2v2"))
	sim.battle_report.rows.a1_0.damage = 500
	sim.battle_report.rows.a1_0.received = 100
	sim.battle_report.rows.a2_0.damage = 200
	sim.battle_report.rows.a2_0.healing = 1000
	sim.battle_report.rows.a2_0.received = 500
	sim.battle_report.rows.b1_0.damage = 99999
	sim.battle_report.rows.b1_0.healing = 99999
	sim.battle_report.rows.b1_0.received = 99999
	sim.is_over = true
	sim.winner = "A"
	sim.winner_team = "A"
	sim.end_reason = "knockout"
	var snapshot: Dictionary = sim.snapshot("a1")
	var rng: int = sim.rng.state
	for viewport in [Vector2i(360, 640), Vector2i(390, 669), Vector2i(720, 1280)]:
		for locale in ["en", "zh_CN"]:
			Loc.set_locale(locale)
			var vp := SubViewport.new()
			vp.size = viewport
			root.add_child(vp)
			var hud = HUD.new()
			vp.add_child(hud)
			await process_frame
			hud.setup(sim, "a1")
			hud.set_process(false)
			_check(hud.get_result_awards().get("mvp") == "a2_0", "teammate can be the team's MVP; enemy stats are excluded")
			_check(is_equal_approx(hud.get_award_reveal_progress(), 1.0), "reconnect shows settled awards without replaying the ceremony")
			hud._show_result("A", "knockout", 83.0, "A", true)
			_check(hud.get_award_reveal_progress() == 0.0, "new victory begins before the award reveal")
			hud.skip_result_intro()
			_check(hud.get_result_intro_progress() == 1.0 and hud.get_award_reveal_progress() == 1.0, "tap skips both intro and award reveal")
			var panel: Rect2 = hud._award_panel_rect()
			_check(Rect2(Vector2.ZERO, Vector2(viewport)).encloses(panel), "ceremony fits viewport %s" % viewport)
			_check(panel.encloses(hud.get_result_details_rect()), "data button remains within ceremony")
			for id in ["rematch", "exit"]:
				_check(panel.encloses(hud.get_result_button_rect(id)), "ceremony keeps result actions on screen")
			_check(not hud.get_result_details_rect().intersects(hud.get_result_button_rect("rematch")), "data and rematch touch targets do not overlap")
			hud.take_overflow_count()
			hud.take_min_font_px()
			hud.queue_redraw()
			await process_frame
			await process_frame
			var overflow: int = hud.take_overflow_count()
			var minimum: int = hud.take_min_font_px()
			_check(overflow == 0 and minimum >= 10 and minimum < 9999, "English/Chinese ceremony respects text bounds and minimum size (%s/%s: %d/%d)" % [locale, viewport, overflow, minimum])
			hud._press_result_button(hud.get_result_details_rect().get_center())
			_check(bool(hud.get("_report_open")), "full battle data remains accessible")
			hud._press_result_button(hud.get_result_details_rect().get_center())
			_check(not bool(hud.get("_report_open")), "can return from data to the ceremony")
			hud.setup(sim, "a2")
			_check(hud.get_result_awards().get("mvp") == "a2_0", "both allies see the same team MVP")
			hud.setup(sim, "b1")
			_check(hud.get_result_text().begins_with(Loc.t("battle.result.defeat")), "losing side retains defeat framing")
			hud._show_result("draw", "time_limit", 480.0, "draw", false)
			_check(hud.get_result_awards().is_empty(), "draw has no victory MVP")
			hud._show_result("", "aborted", 10.0, "none", false)
			_check(hud.get_result_awards().is_empty(), "aborted match has no award ceremony")
			vp.queue_free()
			await process_frame
	_check(sim.snapshot("a1") == snapshot and sim.rng.state == rng, "awards and their animation leave simulation and RNG untouched")
	var old = BS.new(cfg)
	var legacy: Dictionary = old.snapshot("player")
	legacy.erase("battle_report")
	old.load_snapshot(legacy)
	old.is_over = true
	old.winner = "player"
	var hud = HUD.new()
	hud.setup(old, "player")
	_check(hud.get_result_awards().is_empty(), "missing counters never produce a fake award")
	hud.free()

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures.append(label)
