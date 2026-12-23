extends RefCounted

# The result overlay: outcome, awards, report table and buttons, with their entrance animation.
# Numbers come from the battle report of the simulation, or from locally counted events without one.

const HudLayout := preload("res://scripts/ui/hud_layout.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const BattleAwards := preload("res://scripts/ui/battle_awards.gd")

var _hud: HudLayout


func _init(p_hud: HudLayout) -> void:
	_hud = p_hud


func track_battle_stats(ev: Dictionary, type: String) -> void:
	if type == "battle_started":
		_hud._battle_stats = {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		_hud._stats_seen = true
	elif type == "damage" and _hud._rel(_hud._side_of(str(ev.get("source_id", "")))) == "self":
		_hud._battle_stats["damage"] += maxi(0, int(ev.get("amount", 0)))
		_hud._stats_seen = true
	elif type == "heal" and _hud._rel(_hud._side_of(str(ev.get("unit_id", "")))) == "self":
		_hud._battle_stats["healing"] += maxi(0, int(ev.get("amount", 0)))
		_hud._stats_seen = true
	elif type == "card_played" and str(ev.get("side", "")) == _hud.viewer_side and not bool(ev.get("auto", false)):
		_hud._battle_stats["cards"] += 1
		_hud._stats_seen = true
		var step: int = int({"shield": 1, "evolve": 2, "signature": 4}.get(str(ev.get("kind", "")), 0))
		if step != 0 and (_hud._tutorial_steps & step) == 0:
			_hud._tutorial_steps |= step
			_hud.tutorial_step_completed.emit(step)
	elif type == "evolved" and str(ev.get("side", "")) == _hud.viewer_side:
		_hud._battle_stats["evolutions"] += 1
		_hud._stats_seen = true


func get_result_report_text() -> String:
	var report := _hud._authoritative_report()
	if report.has("available") and not bool(report.available):
		return Loc.t("battle.result.data_unavailable")
	if bool(report.get("available", false)):
		var totals := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		for row in _hud.get_result_unit_rows(_hud.viewer_side):
			totals.damage += int(row.damage)
			totals.healing += int(row.healing)
		var seat: Dictionary = report.get("seats", {}).get(_hud.viewer_side, {})
		totals.cards = int(seat.get("cards", 0))
		totals.evolutions = int(seat.get("evolutions", 0))
		return Loc.t("battle.result.report", totals)
	if not _hud._stats_seen:
		return ""
	return Loc.t("battle.result.report", _hud._battle_stats)


func get_result_advice_text() -> String:
	var report := _hud._authoritative_report()
	if report.has("available") and not bool(report.available):
		return ""
	if (not _hud._stats_seen and not bool(report.get("available", false))) or _hud._result_title != "defeat":
		return ""
	var stats: Dictionary = report.get("seats", {}).get(_hud.viewer_side, _hud._battle_stats) if bool(report.get("available", false)) else _hud._battle_stats
	if int(stats.get("cards", 0)) <= 1:
		return Loc.t("battle.result.tip.cards")
	if int(stats.get("evolutions", 0)) == 0:
		return Loc.t("battle.result.tip.evolve")
	return Loc.t("battle.result.tip.swap")


func get_award_reveal_progress() -> float:
	return 1.0 if _hud._skip_award_animation else clampf((_hud._clock - _hud._result_at - HudLayout.RESULT_INTRO - 0.08) / 0.55, 0.0, 1.0)


# "title|reason"
func get_result_text() -> String:
	return "%s|%s" % [_result_title_text(), _result_reason_text()]


# Team result line in 2v2, "" in 1v1.
func get_result_team_text() -> String:
	if _hud._result_team == "" or not _hud._overlay_visible:
		return ""
	var alive := _hud._alive_by_relation()
	return BattleText.t("battle.result.team_line", {"result": BattleText.loc_ref("battle.result.team_%s" % _hud._result_team), "ours": alive.x, "theirs": alive.y})


func _result_title_text() -> String:
	if _hud._result_title == "":
		return ""
	return Loc.t("battle.result.%s" % _hud._result_title)


func _result_reason_text() -> String:
	if _hud._result_reason == "":
		return ""
	if HudLayout.RESULT_REASONS.has(_hud._result_reason):
		return Loc.t("battle.result.reason.%s" % _hud._result_reason)
	return ""   # never show an unknown code to the player


func _draw_report_data(panel: Rect2) -> void:
	var s := _hud._scale
	var cx := panel.get_center().x
	_hud._text(Loc.t("battle.result.details"), Vector2(cx + 50.0 * s, panel.position.y + 62.0 * s), 32.0 * s, HudLayout.WHITE, 1, 380.0 * s)
	for side in _hud._report_seat_rects():
		var r: Rect2 = _hud._report_seat_rects()[side]
		var selected: bool = str(side) == _hud._report_side
		_hud.draw_rect(r, HudLayout.BUTTON_BG)
		_hud.draw_rect(r, HudLayout.GOLD if selected else HudLayout.DIM, false, 2.0 * s)
		var relation := _hud._rel(str(side))
		var key := "battle.result.seat_self" if relation == "self" else "battle.result.seat_mate" if relation == "mate" else "battle.result.seat_enemy"
		var enemies := _hud._enemies()
		var label := TeamView.trainer_name(_hud.sim, str(side))
		if label == "":
			label = Loc.t(key, {"n": enemies.find(str(side)) + 1})
		_hud._text_box(label, r.get_center().x, r.position.y + 12.0 * s, 46.0 * s, 24.0 * s, HudLayout.GOLD if selected else HudLayout.WHITE, r.size.x - 10.0 * s)
	var left := panel.position.x
	for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
		_hud._text(Loc.t("battle.result.column." + str(col[0])), Vector2(left + float(col[1]) * s, panel.position.y + 209.0 * s), 23.0 * s, HudLayout.MUTED, 1, 110.0 * s)
	var rows := _hud.get_result_unit_rows(_hud._report_side)
	if rows.is_empty():
		_hud._text_box(Loc.t("battle.result.data_unavailable"), cx, panel.position.y + 260.0 * s, 220.0 * s, 28.0 * s, HudLayout.MUTED, panel.size.x - 60.0 * s)
	for i in mini(rows.size(), 6):
		var row: Dictionary = rows[i]
		var y: float = panel.position.y + (252.0 + 96.0 * i) * s
		var u = _hud._units().get(str(row.unit_id))
		if u != null:
			var st := _hud._unit_stage(u)
			_hud._draw_avatar(Vector2(left + 44.0 * s, y + 6.0 * s), 21.0 * s, str(u.creature_id), st.x, HudLayout.GOLD, false)
		_hud._text(str(row.name), Vector2(left + 76.0 * s, y + 12.0 * s), 24.0 * s, HudLayout.WHITE, 0, 180.0 * s)
		for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
			_hud._text(str(int(row.get(col[0], 0))), Vector2(left + float(col[1]) * s, y + 12.0 * s), 27.0 * s, HudLayout.WHITE, 1, 110.0 * s)
		_hud._text(str(row.ultimate), Vector2(left + 76.0 * s, y + 47.0 * s), 22.0 * s, HudLayout.GOLD, 0, 540.0 * s)
		_hud.draw_line(Vector2(left + 22.0 * s, y + 65.0 * s), Vector2(panel.end.x - 22.0 * s, y + 65.0 * s), HudLayout.DIM, 1.0)
	_hud._text_box(Loc.t("battle.result.data_note"), cx, panel.end.y - 186.0 * s, 58.0 * s, 21.0 * s, HudLayout.MUTED, panel.size.x - 44.0 * s)


func _draw_award_overview(panel: Rect2, intro: float) -> void:
	var s := _hud._scale
	var cx := panel.get_center().x
	var victory := _hud._result_title == "victory"
	var awards := _hud.get_result_awards()
	var uid := str(awards.get("mvp", ""))
	var u = _hud._units().get(uid)
	if u == null:
		return
	_hud._text(_result_title_text(), Vector2(cx, panel.position.y + 82.0 * s), 62.0 * s * (1.0 + 0.1 * (1.0 - intro)), _hud._result_color, 1, panel.size.x - 36.0 * s)
	_hud._text(_result_reason_text(), Vector2(cx, panel.position.y + 125.0 * s), 26.0 * s, HudLayout.WHITE, 1, panel.size.x - 40.0 * s)
	var seconds := maxi(0, int(_hud._result_time))
	_hud._text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [seconds / 60, seconds % 60]}), Vector2(cx, panel.position.y + 164.0 * s), 23.0 * s, HudLayout.MUTED, 1, panel.size.x - 40.0 * s)
	_hud._text(get_result_team_text(), Vector2(cx, panel.position.y + 185.0 * s), 24.0 * s, HudLayout.WHITE, 1, panel.size.x - 40.0 * s)
	var reveal := get_award_reveal_progress()
	var ease := 1.0 - pow(1.0 - reveal, 3.0)
	var center := Vector2(cx, panel.position.y + (342.0 + 12.0 * (1.0 - ease)) * s)
	var low: bool = _hud._arena_view != null and _hud._arena_view.has_method("is_low_effects") and bool(_hud._arena_view.is_low_effects())
	var color := HudLayout.GOLD if victory else HudLayout.MUTED
	# Fixed geometry, no particle nodes or new texture sheets. Rays settle after
	# the reveal; low effects draws only the static halo.
	if victory and not low:
		var turn := 0.12 * minf(1.0, maxf(0.0, _hud._clock - _hud._result_at - HudLayout.RESULT_INTRO)) if not _hud._skip_award_animation else 0.12
		for i in 8:
			var angle := TAU * float(i) / 8.0 + turn
			var points := PackedVector2Array([center + Vector2.RIGHT.rotated(angle - 0.05) * 82.0 * s,
				center + Vector2.RIGHT.rotated(angle - 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.05) * 82.0 * s])
			_hud.draw_colored_polygon(points, Color(HudLayout.GOLD, 0.11 * ease))
	_hud.draw_circle(center, (82.0 + 5.0 * ease) * s, Color(color, 0.08 * ease))
	_hud.draw_arc(center, 80.0 * s, 0, TAU, 40, Color(color, 0.65 * ease), 2.5 * s, true)
	_hud._text(Loc.t("battle.result.mvp" if victory else "battle.result.standout"), Vector2(cx, panel.position.y + 228.0 * s), 30.0 * s, Color(color, maxf(0.2, ease)), 1, panel.size.x - 60.0 * s)
	var stage := _hud._unit_stage(u)
	_hud._draw_avatar(center, (52.0 + 18.0 * ease) * s, str(u.creature_id), stage.x, color, false, maxf(0.15, ease))
	if victory:
		var crown := PackedVector2Array([Vector2(-18, 0), Vector2(-23, -23), Vector2(-9, -13), Vector2(0, -30), Vector2(9, -13), Vector2(23, -23), Vector2(18, 0)])
		for i in crown.size(): crown[i] = center + (crown[i] + Vector2(0, -80)) * s
		_hud.draw_colored_polygon(crown, Color(HudLayout.GOLD, ease))
	_hud._text(BattleText.resolve(_hud._unit_ref(uid)), Vector2(cx, panel.position.y + 453.0 * s), 35.0 * s, Color(HudLayout.WHITE, maxf(0.2, ease)), 1, panel.size.x - 46.0 * s)
	var own := str(u.side) == _hud.viewer_side
	var owner := TeamView.trainer_name(_hud.sim, str(u.side))
	if owner == "":
		owner = Loc.t("battle.result.seat_self" if own else "battle.result.seat_mate")
	_hud._text(owner, Vector2(cx, panel.position.y + 484.0 * s), 22.0 * s, HudLayout.MUTED, 1, panel.size.x - 40.0 * s)
	var row: Dictionary = _hud._authoritative_report().get("units", {}).get(uid, {})
	_hud._text(Loc.t("battle.result.mvp_stats", {"damage": int(row.get("damage", 0)), "healing": int(row.get("healing", 0)), "taken": int(row.get("received", 0))}), Vector2(cx, panel.position.y + 520.0 * s), 24.0 * s, HudLayout.WHITE, 1, panel.size.x - 40.0 * s)
	var leaders: Dictionary = awards.get("leaders", {})
	var categories: Array = []
	for metric in BattleAwards.WEIGHTS:
		if leaders.has(metric): categories.append(metric)
	var chip_width := (panel.size.x - 40.0 * s) / maxf(1.0, categories.size())
	for i in categories.size():
		var metric: String = str(categories[i])
		var leader: Dictionary = leaders[metric]
		var chip := Rect2(panel.position.x + 20.0 * s + i * chip_width, panel.position.y + 548.0 * s, chip_width - 6.0 * s, 102.0 * s)
		_hud.draw_rect(chip, HudLayout.BUTTON_BG)
		_hud.draw_rect(chip, Color(color, 0.5), false, 1.5 * s)
		_hud._text(Loc.t("battle.result.award." + metric), Vector2(chip.get_center().x, chip.position.y + 27.0 * s), 22.0 * s, color, 1, chip.size.x - 12.0 * s)
		_hud._text(BattleText.resolve(_hud._unit_ref(str(leader.unit_id))), Vector2(chip.get_center().x, chip.position.y + 59.0 * s), 22.0 * s, HudLayout.WHITE, 1, chip.size.x - 12.0 * s)
		_hud._text(str(int(leader.amount)), Vector2(chip.get_center().x, chip.position.y + 88.0 * s), 23.0 * s, HudLayout.MUTED, 1, chip.size.x - 12.0 * s)
	_hud._text_box(Loc.t("battle.result.mvp_basis"), cx, panel.position.y + 670.0 * s, 52.0 * s, 21.0 * s, HudLayout.MUTED, panel.size.x - 46.0 * s)
	# Keep the advice concise; the complete team totals are in Battle data.
	_hud._text(get_result_advice_text(), Vector2(cx, panel.position.y + 741.0 * s), 22.0 * s, HudLayout.GOLD, 1, panel.size.x - 40.0 * s)


func draw_overlay(w: float, h: float) -> void:
	var s: float = _hud._scale
	var p := _hud.get_result_intro_progress()
	if p <= 0.0:
		return   # the arena ending is still playing; the overlay already blocks input
	var e := 1.0 - (1.0 - p) * (1.0 - p)
	var victory := _hud._result_title == "victory"
	_hud.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.07, 0.10, 0.78 * e))
	var panel := _hud._report_panel_rect() if _hud._report_open else _hud._award_panel_rect() if not _hud.get_result_awards().is_empty() else Rect2(w * 0.5 - 300.0 * s, h * 0.5 - 280.0 * s, 600.0 * s, 560.0 * s)
	# Victory grows from 0.86 and overshoots slightly. Other results drop in from above without a bounce.
	var sc := 1.0
	var drop := 0.0
	if p < 1.0:
		if victory:
			var c1 := 1.70158
			var q := p - 1.0
			sc = 0.86 + 0.14 * (1.0 + (c1 + 1.0) * q * q * q + c1 * q * q)
		else:
			sc = 0.97 + 0.03 * e
			drop = -26.0 * s * (1.0 - e)
	var pc := panel.get_center()
	_hud.draw_set_transform(pc * (1.0 - sc) + Vector2(0.0, drop), 0.0, Vector2(sc, sc))
	_hud.draw_rect(panel, HudLayout.PANEL)
	_hud.draw_rect(panel, _hud._result_color, false, 4.0 * s)
	_hud.draw_rect(Rect2(panel.position, Vector2(panel.size.x, 10.0 * s)), _hud._result_color)
	# Victory: a highlight sweeps the top bar once the panel is in place.
	var since := _hud._clock - _hud._result_at - HudLayout.RESULT_INTRO
	if victory and since >= 0.0 and since < 0.6:
		var sx: float = panel.position.x + panel.size.x * (since / 0.6)
		var sw := 70.0 * s
		var band := Rect2(maxf(panel.position.x, sx - sw * 0.5), panel.position.y, 0.0, 10.0 * s)
		band.end = Vector2(minf(panel.end.x, sx + sw * 0.5), panel.position.y + 10.0 * s)
		if band.size.x > 0.0:
			_hud.draw_rect(band, Color(1, 1, 1, 0.75 * (1.0 - since / 0.6)))
	if _hud._report_open:
		_draw_report_data(panel)
	elif not _hud.get_result_awards().is_empty():
		_draw_award_overview(panel, e)
	else:
		var cx: float = w * 0.5
		var title_k := 1.0 + (0.22 * (1.0 - e) if victory else 0.0)
		_hud._text(_result_title_text(), Vector2(cx, panel.position.y + 96.0 * s), 64.0 * s * title_k, _hud._result_color, 1, panel.size.x - 40.0 * s)
		_hud._text(_result_reason_text(), Vector2(cx, panel.position.y + 150.0 * s), 30.0 * s, HudLayout.WHITE, 1, panel.size.x - 40.0 * s)
		var t: int = int(_hud._result_time)
		_hud._text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [int(t / 60.0), t % 60]}), Vector2(cx, panel.position.y + 194.0 * s), 24.0 * s, HudLayout.MUTED, 1, panel.size.x - 40.0 * s)
		# 2v2: team result and creatures left on both sides.
		var team_line := get_result_team_text()
		if team_line != "":
			_hud._text(team_line, Vector2(cx, panel.position.y + 232.0 * s), 26.0 * s, _hud._result_color.lightened(0.25), 1, panel.size.x - 40.0 * s)
		var report := get_result_report_text()
		if report != "":
			_hud._text(report, Vector2(cx, panel.position.y + 282.0 * s), 24.0 * s, HudLayout.WHITE, 1, panel.size.x - 36.0 * s)
		var advice := get_result_advice_text()
		if advice != "":
			_hud._text(advice, Vector2(cx, panel.position.y + 332.0 * s), 23.0 * s, HudLayout.GOLD, 1, panel.size.x - 36.0 * s)
	var details := _hud.get_result_details_rect()
	_hud.draw_rect(details, HudLayout.BUTTON_BG)
	_hud.draw_rect(details, HudLayout.GOLD, false, 2.0 * s)
	_hud._text_box(Loc.t("battle.result.overview" if _hud._report_open else "battle.result.details"), details.get_center().x, details.position.y + 9.0 * s, details.size.y - 14.0 * s, 24.0 * s, HudLayout.GOLD, details.size.x - 16.0 * s)
	var rects := _hud._result_button_rects()
	for id in ["rematch", "exit"]:
		var r: Rect2 = rects[id]
		if _hud._clock < float(_hud._button_press_until.get(id, -1.0)):
			r = r.grow(-4.0 * s)
		var accent: Color = HudLayout.GOLD if id == "rematch" else HudLayout.MUTED
		var waiting: bool = id == "rematch" and _hud._result_mode == "duo" and _hud._rematch_voted
		_hud.draw_rect(r, HudLayout.BUTTON_BG)
		_hud.draw_rect(r, Color(accent, 0.5 if waiting else 1.0), false, 3.0 * s)
		_hud.draw_rect(Rect2(r.position, Vector2(r.size.x, 7.0 * s)), Color(accent, 0.5 if waiting else 1.0))
		var label := _hud._result_button_label(id)
		var fs: float = 24.0 if waiting else 32.0
		var col := HudLayout.WHITE
		if waiting:
			col = Color(HudLayout.GOLD, 0.6 + 0.4 * sin(_hud._clock * 4.0))
		_hud._text_box(label, r.get_center().x, r.position.y + 18.0 * s, r.size.y - 26.0 * s, fs * s, col, r.size.x - 16.0 * s)
	_hud.draw_set_transform_matrix(Transform2D.IDENTITY)
