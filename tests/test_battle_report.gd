extends SceneTree
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UP := preload("res://scripts/battle/ultimate_patterns.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _sim():
	var cfg = BC.load_default()
	cfg.data.moves.report_hit = {"kind": "melee", "power": 200.0, "range": 80.0, "type": "normal"}
	for pattern in ["plain", "quake", "orbit", "healing"]:
		cfg.data.moves["report_" + pattern] = {"kind": "signature", "power": 30.0, "range": 300.0, "radius": 110.0, "shape": "circle", "windup": 0.2, "type": "normal", "ultimate_pattern": pattern, "projectile_speed": 400.0}
	var sim = BS.new(cfg, 4101)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var u = sim.get_active_unit(side)
		u.state = "idle"
		u.max_hp = 1000
		u.hp = 1000
	sim.get_active_unit("player").position = Vector2(240, 300)
	sim.get_active_unit("opponent").position = Vector2(240, 220)
	sim.drain_events()
	return sim

func _run() -> void:
	Loc.set_locale("en")
	var sim = _sim()
	var u = sim.get_active_unit("player")
	var e = sim.get_active_unit("opponent")
	e.hp = 9
	var actual: int = sim.apply_hit(u, e, "report_hit", true)
	_check(actual == 9 and sim.battle_report.rows[u.id].damage == 9 and sim.battle_report.rows[e.id].received == 9, "damage is actual HP lost, excluding overkill")
	u.hp = 980
	sim.heal_unit(u, 500, e.id, "heal")
	_check(sim.battle_report.rows[e.id].healing == 20 and sim.battle_report.rows[u.id].healing == 0 and sim.battle_report.rows[u.id].received_healing == 20, "effective healing belongs to the source, not its recipient")
	u.hp = 990
	sim.heal_unit(u, 10, "", "", true)
	_check(sim.battle_report.rows[u.id].healing == 0 and sim.battle_report.rows[u.id].received_healing == 30, "unattributed terrain healing does not inflate personal healing output")
	u.hp = 990
	sim._status_damage(u, "poisoned", 3, e.id)
	_check(sim.battle_report.rows[e.id].periodic_damage == 3 and sim.battle_report.rows[e.id].damage == 3, "periodic damage is included in full contribution totals")
	var snapshot: Dictionary = sim.snapshot("player")
	var mirror = BS.new(sim.config)
	mirror.load_snapshot(JSON.parse_string(JSON.stringify(snapshot)))
	_check(mirror.battle_report.snapshot() == sim.battle_report.snapshot(), "JSON reconnect restores whole-match counters")
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.erase("battle_report")
	mirror.load_snapshot(legacy)
	_check(not mirror.battle_report.available and mirror.battle_report.rows[u.id].damage == 0, "legacy snapshots clear stale data and say unavailable")
	var legacy_hud = HUD.new()
	legacy_hud.setup(mirror, "player")
	legacy_hud.handle_event({"type": "damage", "source_id": u.id, "target_id": e.id, "amount": 777})
	_check(legacy_hud.get_result_report_text() == Loc.t("battle.result.data_unavailable"), "partial events after a legacy reconnect are not presented as full-match totals")
	legacy_hud.handle_event({"type": "battle_ended", "winner": "opponent", "battle_report": sim.battle_report.summary().duplicate(true)})
	_check(not (legacy_hud.get("_final_report") as Dictionary).is_empty(), "final event data can replace missing snapshot totals")
	legacy_hud.handle_event({"type": "battle_started"})
	_check((legacy_hud.get("_final_report") as Dictionary).is_empty() and not bool(legacy_hud.get("_report_open")), "a new battle clears the previous final report")
	legacy_hud.free()
	mirror.load_snapshot(snapshot)
	_check(mirror.battle_report.available, "a current snapshot restores data after legacy fallback")
	for pattern in ["plain", "quake", "orbit"]:
		sim = _sim()
		u = sim.get_active_unit("player")
		e = sim.get_active_unit("opponent")
		var move: String = "report_" + str(pattern)
		var tele: Dictionary = sim.start_signature(u, move, e.position)
		_check(sim.battle_report.rows[u.id].casts == 1 and sim.battle_report.rows[u.id].attempts == 1, "%s records one cast at start" % pattern)
		if pattern == "quake":
			# Quake has no initial hit: only a later landing can turn it into a hit.
			sim._resolve_signature(tele)
			_check(sim.battle_report.rows[u.id].hit_casts == 0, "quake launch alone does not count as a hit")
			for i in 3: UP.pulse(sim, u, sim.ultimate_effects[0])
		elif pattern == "orbit":
			e.position = Vector2(240, 40)
			tele.center = Vector2(20, 500)
			sim._resolve_signature(tele)
			_check(sim.battle_report.rows[u.id].hit_casts == 0, "orbit cast without contact is not a hit")
			UP.pulse(sim, u, sim.ultimate_effects[0])
			var p: Dictionary = sim.projectiles[-1]
			_check(p.get("signature_cast_id") == tele.id, "orbit projectile retains the originating cast")
			mirror = BS.new(sim.config)
			mirror.load_snapshot(JSON.parse_string(JSON.stringify(sim.snapshot("player"))))
			_check(mirror.projectiles[-1].get("signature_cast_id") == tele.id, "orbit cast identity survives JSON reconnect")
			for i in 30: sim._update_projectiles()
		else:
			sim._resolve_signature(tele)
			sim.apply_hit(u, e, move, true, -1, 0.2, true, tele.id)
		_check(sim.battle_report.rows[u.id].hit_casts == 1, "%s counts a damaging cast once, including multi-hit followups" % pattern)
		_check(sim.battle_report.rows[u.id].signature_damage > 0, "%s records actual ultimate damage" % pattern)
		# The same move from a previous cast must not mark the next cast as hit.
		var next: Dictionary = sim.start_signature(u, move, Vector2(20, 500))
		sim.apply_hit(u, e, move, true, -1, 0.1, true, tele.id)
		_check(sim.battle_report.rows[u.id].hit_casts == 1 and sim.battle_report.rows[u.id].attempts == 2, "%s late old hit does not mark the new cast" % pattern)
		sim.cancel_signature(u, "test")
		_check(sim.battle_report.rows[u.id].cancelled >= 1, "%s cancellation is recorded" % pattern)
		_check(next.id != tele.id, "cast identifiers are distinct")
	sim = _sim()
	u = sim.get_active_unit("player")
	e = sim.get_active_unit("opponent")
	e.position = Vector2(470, 570)
	var missed: Dictionary = sim.start_signature(u, "report_plain", Vector2(30, 30))
	sim._resolve_signature(missed)
	_check(sim.battle_report.rows[u.id].hit_casts == 0, "a genuine miss remains zero hits")
	var heal: Dictionary = sim.start_signature(u, "report_healing", u.position)
	sim._resolve_signature(heal)
	_check(sim.battle_report.rows[u.id].attempts == 1 and sim.battle_report.rows[u.id].casts == 2, "healing ultimate does not inflate the damage-ultimate denominator")
	var guest_cfg = BC.load_default()
	var duo = BS.new(guest_cfg, 821, {}, BS.default_match(guest_cfg, "2v2"))
	for side in duo.sides:
		_check(duo.battle_report.rows.has(str(duo.active[side])), "report initializes every 2v2 seat")
	# Full post-match event must carry counters even before the last snapshot.
	sim._emit("battle_ended", {"winner": "player", "reason": "time_limit"})
	var end_report := {}
	for ev in sim.drain_events():
		if ev.type == "battle_ended": end_report = ev.battle_report
	_check(bool(end_report.get("available", false)) and not end_report.has("casts"), "final event carries complete counters without the internal cast tracker")
	var guest_sim = BS.new(guest_cfg, 828, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["pikachu", "eevee", "squirtle"], "guests": ["bulbasaur", "charmander", "rattata"]},
		{"side": "opponent", "roster": ["snorlax", "gastly", "pidgey"]}]})
	await _test_hud(guest_sim)
	await _test_hud(duo)
	await _test_hud(sim)
	if failures.is_empty():
		print("PASS test_battle_report: %d checks" % checks)
		quit(0)
	else:
		for message in failures: printerr("FAIL: ", message)
		quit(1)

func _test_hud(sim) -> void:
	var side: String = sim.sides[0]
	var u = sim.get_active_unit(side)
	sim.battle_report.rows[u.id].damage = 123
	sim.battle_report.seats[side].cards = 4
	sim.is_over = true
	sim.winner = "player"
	sim.end_reason = "knockout"
	for viewport in [Vector2(360, 640), Vector2(390, 669), Vector2(720, 1280)]:
		for locale in ["en", "zh_CN"]:
			Loc.set_locale(locale)
			var vp := SubViewport.new()
			vp.size = Vector2i(viewport)
			root.add_child(vp)
			var hud = HUD.new()
			vp.add_child(hud)
			await process_frame
			hud.size = viewport
			hud.setup(sim, side)
			hud.set_process(false)
			hud.skip_result_intro()
			_check(hud.get_result_report_text().contains("123") and hud.get_result_report_text().contains("4"), "reconnected summary reads complete counters")
			_check(hud.get_result_unit_rows().size() == sim.teams[side].size() + sim.guests.get(side, []).size(), "report preserves all roster rows")
			hud._press_result_button(hud.get_result_details_rect().get_center())
			_check(bool(hud.get("_report_open")), "details opens via touch target")
			var panel: Rect2 = hud._report_panel_rect()
			_check(Rect2(Vector2.ZERO, viewport).encloses(panel), "data panel fits phone viewport %s" % viewport)
			for inspected_side in hud._report_seat_rects():
				var r: Rect2 = hud._report_seat_rects()[inspected_side]
				_check(panel.encloses(r), "seat selector remains inside panel")
				hud._press_result_button(r.get_center())
				_check(hud.get("_report_side") == inspected_side, "seat selector changes the inspected roster")
			for id in ["rematch", "exit"]:
				_check(panel.encloses(hud.get_result_button_rect(id)), "result action fits the data panel")
			hud.take_min_font_px()
			hud.take_overflow_count()
			hud.queue_redraw()
			await process_frame
			await process_frame
			var overflow: int = hud.take_overflow_count()
			var minimum: int = hud.take_min_font_px()
			_check(overflow == 0 and minimum >= 10 and minimum < 9999, "translated report respects text bounds and minimum size (%s %s: overflow=%d, min=%d)" % [viewport, locale, overflow, minimum])
			hud._press_result_button(hud.get_result_details_rect().get_center())
			_check(not bool(hud.get("_report_open")), "overview remains accessible")
			vp.queue_free()
			await process_frame
	Loc.set_locale("en")

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures.append(label)
