extends RefCounted

# Draws the player status cards at the top, the 2v2 details drawer, team dots, status icons and role badges.

const HudLayout := preload("res://scripts/ui/hud_layout.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")

const BASE := Color("102225")
const BAND := Color("0d1c20")

var _hud: HudLayout


func _init(p_hud: HudLayout) -> void:
	_hud = p_hud


func draw_top(w: float) -> void:
	var k: float = _hud._scale
	var ticker_height := BattleTicker.height_for(_hud.size)
	var band := Rect2(0.0, ticker_height, w, _hud._field_rect.position.y - ticker_height)
	_hud.draw_rect(band, BAND)
	_hud.draw_line(Vector2(0.0, band.end.y), Vector2(w, band.end.y), HudLayout.PANEL_EDGE, 2.0 * k)
	if _hud._team_mode():
		var alive := _hud._alive_by_relation()
		for group in 2:
			var count: int = alive.x if group == 0 else alive.y
			var x: float = 32.0 * k if group == 0 else w - 130.0 * k
			for i in mini(count, 6):
				_hud._draw_ball(Vector2(x + float(i) * 19.0 * k, ticker_height + 27.0 * k), 7.0 * k, 1.0, false)
			if count > 6:
				_hud._text(str(count), Vector2(x + 113.0 * k, ticker_height + 34.0 * k), 18.0 * k, HudLayout.WHITE, 0, 24.0 * k)
	else:
		var cards := _hud._player_cards()
		for side in cards:
			var r: Rect2 = cards[side]
			var rel := _hud._rel(str(side))
			var accent: Color = TeamView.side_color(_hud.sim, _hud.viewer_side, str(side))
			var tag := BattleText.resolve(TeamView.tag_ref(_hud.sim, _hud.viewer_side, str(side)))
			_hud._text(tag, Vector2(r.position.x + 6.0 * k, r.position.y + 25.0 * k), 20.0 * k, accent, 0, r.size.x * 0.45)
			for e in _hud._team_dot_centers(str(side), r):
				if rel == "enemy":
					var unit = _hud._units().get(str(e["unit_id"]))
					_hud._draw_ball(e["center"], 8.5 * k, 1.0 if unit != null and unit.is_alive() else 0.0, false)
				else:
					_draw_team_dot(e, str(side), accent)
	var limit: float = _hud._time_limit()
	var elapsed: float = _hud._sim_elapsed()
	var remaining: float = maxf(0.0, limit - elapsed) if limit > 0.0 else elapsed
	var shown_sec: int = ceili(remaining) if limit > 0.0 else int(elapsed)
	var timer_rect := _hud._top_timer_rect()
	_hud.draw_rect(timer_rect, BASE)
	_hud.draw_rect(timer_rect, HudLayout.PANEL_EDGE, false, 2.0 * k)
	_hud._text("%02d:%02d" % [int(shown_sec / 60.0), shown_sec % 60], Vector2(timer_rect.get_center().x, timer_rect.end.y - 8.0 * k), 22.0 * k, HudLayout.GOLD if limit > 0.0 and remaining <= 30.0 else HudLayout.WHITE, 1, timer_rect.size.x - 6.0 * k)


func draw_info_drawer() -> void:
	var s: float = _hud._scale
	if _hud._info_open:
		var panel := _hud._info_panel_rect()
		_hud.draw_rect(panel, Color(0.04, 0.09, 0.11, 0.94))
		_hud.draw_rect(panel, HudLayout.PANEL_EDGE, false, 2.0 * s)
		var cards := _hud._player_cards()
		for side in cards:
			_draw_compact_card(cards[side], str(side))
		for ping_kind in _hud._team_ping_rects():
			var ping_rect: Rect2 = _hud._team_ping_rects()[ping_kind]
			_hud.draw_rect(ping_rect, HudLayout.BUTTON_BG)
			_hud.draw_rect(ping_rect, TeamView.MATE, false, 2.0 * s)
			_hud._text(Loc.t("battle.ping." + str(ping_kind)), Vector2(ping_rect.get_center().x, ping_rect.end.y - 14.0 * s), 22.0 * s, HudLayout.WHITE, 1, ping_rect.size.x - 8.0 * s)
	var button := _hud._info_toggle_rect()
	if not _hud._info_open:
		_hud.draw_rect(button, Color(0.04, 0.09, 0.11, 0.88))
		_hud.draw_rect(button, HudLayout.PANEL_EDGE, false, 2.0 * s)
	var cy := button.get_center()
	var dir := -1.0 if _hud._info_open else 1.0
	var arrow := PackedVector2Array([cy + Vector2(-5.0 * dir, -10.0) * s, cy + Vector2(6.0 * dir, 0.0), cy + Vector2(-5.0 * dir, 10.0) * s])
	for i in 2:
		_hud.draw_line(arrow[i], arrow[i + 1], HudLayout.GOLD, 3.0 * s, true)


func _draw_status_card(rect: Rect2, side: String, label: String, accent: Color) -> void:
	var s: float = _hud._scale
	_hud.draw_rect(rect, HudLayout.CARD)
	var hit: bool = _hud._clock < float(_hud._hit_flash_until.get(side, -1.0))
	var edge := HudLayout.RED if hit else HudLayout.PANEL_EDGE
	var alert: bool = _hud._clock < float(_hud._alert_until.get(side, -1.0))
	if alert and int(_hud._clock * 8.0) % 2 == 0:
		edge = HudLayout.ALERT
	# The YOU card is a drop target too, so highlight it.
	if side == _hud.viewer_side and _hud.is_dragging():
		var kind: String = str((_hud._press["card"] as Dictionary)["kind"])
		if kind != "signature":
			var over := str(_hud._hover_target.get("where", "")) == "status"
			edge = HudLayout.KIND_COLORS.get(kind, HudLayout.WHITE) if not over else HudLayout.WHITE
	_hud.draw_rect(rect, edge, false, 2.0 * s if edge == HudLayout.PANEL_EDGE else 4.0 * s)
	_hud.draw_rect(Rect2(rect.position, Vector2(8.0 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 20.0 * s
	var y: float = rect.position.y
	var inner_w: float = rect.size.x - 36.0 * s
	var dots := _hud._team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 20.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 14.0 * s
	_hud._text(label, Vector2(x, y + 24.0 * s), 21.0 * s, accent, 0, maxf(10.0, dots_left - x - 4.0 * s))
	for e in dots:
		_draw_team_dot(e, side, accent)

	var unit = _hud._display_unit(side)
	var name_text := "---"
	var hp := 0
	var max_hp := 1
	if unit != null:
		name_text = BattleText.resolve(_hud._unit_ref(str(unit.id)))
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	# Status icons of the active unit, to the right of its name.
	var strips: Dictionary = {"active": [], "partner": []}
	var strip_w: float = 0.0
	if unit != null:
		strip_w = _draw_status_strip(rect.end.x - 12.0 * s, y + 47.0 * s, unit, inner_w * 0.5, Color(0, 0, 0, 0), strips["active"])
	_hud._text(name_text, Vector2(x, y + 56.0 * s), 27.0 * s, HudLayout.WHITE, 0, inner_w - strip_w - 6.0 * s)

	var bar := Rect2(x, y + 66.0 * s, inner_w, 18.0 * s)
	_hud.draw_rect(bar, HudLayout.BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_hud._shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		_hud.draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(HudLayout.WHITE, 0.55))
	var hp_color := HudLayout.GREEN
	if actual <= 0.2:
		hp_color = HudLayout.RED
	elif actual <= 0.5:
		hp_color = HudLayout.GOLD
	_hud.draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color)
	if unit != null and float(_hud._ug(unit, "shield_time_left", 0.0)) > 0.0:
		_hud.draw_rect(bar.grow(2.0 * s), HudLayout.KIND_COLORS["shield"], false, 2.0 * s)
	# Bottom row: HP on the left, partner time on the right.
	var pid := _hud._partner_id(side)
	var pu = _hud._units().get(pid) if pid != "" else null
	var right_w := 0.0
	if pu != null:
		var ptxt := Loc.t("battle.hud.partner_time", {"seconds": ceili(float(_hud._ug(pu, "partner_time_left", 0.0)))})
		right_w = _hud._text(ptxt, Vector2(rect.end.x - 12.0 * s, y + 106.0 * s), 20.0 * s, HudLayout.PARTNER_COLOR, 2, inner_w * 0.55)
		# The partner's own statuses, outlined in the partner colour.
		right_w += _draw_status_strip(rect.end.x - 12.0 * s - right_w - 6.0 * s, y + 99.0 * s, pu, inner_w * 0.22, HudLayout.PARTNER_COLOR, strips["partner"]) + 6.0 * s
	_hud._status_strips[side] = strips
	_hud._text(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(x, y + 106.0 * s), 21.0 * s, HudLayout.WHITE, 0, inner_w - right_w - 8.0 * s)


# 2v2 card: relation bar, portrait with player tag, name and stage stars, team dots, HP bar, and the ball count for others.
func _draw_compact_card(rect: Rect2, side: String) -> void:
	var s: float = _hud._scale
	var rel := _hud._rel(side)
	var accent := TeamView.side_color(_hud.sim, _hud.viewer_side, side)
	_hud.draw_rect(rect, HudLayout.CARD)
	var edge := HudLayout.PANEL_EDGE
	if _hud._clock < float(_hud._hit_flash_until.get(side, -1.0)):
		edge = HudLayout.RED
	if _hud._clock < float(_hud._alert_until.get(side, -1.0)) and int(_hud._clock * 8.0) % 2 == 0:
		edge = HudLayout.ALERT
	if _hud.is_dragging() and str((_hud._press["card"] as Dictionary)["kind"]) != "signature":
		if rel == "self":
			edge = HudLayout.KIND_COLORS.get(str((_hud._press["card"] as Dictionary)["kind"]), HudLayout.WHITE) if str(_hud._hover_target.get("where", "")) != "status" else HudLayout.WHITE
		elif rel == "mate" and str(_hud._hover_target.get("where", "")) == "mate" and rect.has_point(_hud._press["pos"]):
			edge = HudLayout.RED
	_hud.draw_rect(rect, edge, false, 2.0 * s if edge == HudLayout.PANEL_EDGE else 4.0 * s)
	_hud.draw_rect(Rect2(rect.position, Vector2(6.0 * s, rect.size.y)), accent)
	var unit = _hud._display_unit(side)
	var alive: bool = unit != null and unit.is_alive()
	var st := _hud._unit_stage(unit)
	var av_r: float = 20.0 * s
	var av_c := Vector2(rect.position.x + 34.0 * s, rect.position.y + 25.0 * s)
	if unit != null:
		_hud._draw_avatar(av_c, av_r, str(unit.creature_id), st.x, accent, not alive)
	else:
		_hud.draw_circle(av_c, av_r, HudLayout.BAR_BG)
	# The player tag overlaps the bottom of the portrait. A trainer's name is too long for it and stands before the
	# creature's name instead.
	var trainer := TeamView.trainer_name(_hud.sim, side)
	if not TeamView.has_trainers(_hud.sim):
		var tag := BattleText.resolve(TeamView.tag_ref(_hud.sim, _hud.viewer_side, side))
		var tag_h: float = 22.0 * s
		var tag_w: float = 58.0 * s
		var tag_r := Rect2(av_c.x - tag_w * 0.5, rect.end.y - tag_h - 2.0 * s, tag_w, tag_h)
		_hud.draw_rect(tag_r, Color(accent.darkened(0.55), 0.95))
		_hud.draw_rect(tag_r, accent, false, 1.5 * s)
		_hud._text(tag, Vector2(tag_r.get_center().x, tag_r.end.y - 5.0 * s), 20.0 * s, accent.lightened(0.4), 1, tag_w - 4.0 * s)
	var dots := _hud._team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 12.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 12.0 * s
	for e in dots:
		_draw_team_dot(e, side, accent)
	var x: float = rect.position.x + 62.0 * s
	var name_text := BattleText.resolve(_hud._unit_ref(str(unit.id))) if unit != null else "---"
	if trainer != "":
		name_text = "%s · %s" % [trainer, name_text]
	_hud._text(name_text, Vector2(x, rect.position.y + 24.0 * s), 22.0 * s, HudLayout.WHITE if alive else HudLayout.MUTED, 0, maxf(10.0, dots_left - x - 6.0 * s))
	# Other players' ball counts are public.
	var res_w: float = 0.0
	if rel != "self":
		var balls: int = int(_hud._side_state(side).get("pokeballs", 0))
		res_w = 50.0 * s
		var bc := Vector2(rect.end.x - res_w + 10.0 * s, rect.position.y + 48.0 * s)
		_hud._draw_ball(bc, 8.0 * s, 1.0, false)
		_hud._text(str(balls), Vector2(bc.x + 13.0 * s, bc.y + 7.0 * s), 20.0 * s, HudLayout.GOLD, 0, res_w - 26.0 * s)
	var hp := 0
	var max_hp := 1
	if unit != null:
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	var bar := Rect2(x, rect.position.y + 36.0 * s, rect.end.x - x - res_w - 10.0 * s, 24.0 * s)
	_hud.draw_rect(bar, HudLayout.BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_hud._shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		_hud.draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(HudLayout.WHITE, 0.45))
	# White numbers go on top, so darken the fill for contrast.
	var hp_color := HudLayout.GREEN if actual > 0.5 else (HudLayout.GOLD if actual > 0.2 else HudLayout.RED)
	var shielded := unit != null and float(_hud._ug(unit, "shield_time_left", 0.0)) > 0.0
	if shielded:
		hp_color = HudLayout.KIND_COLORS["shield"]
	_hud.draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color.darkened(0.45))
	_hud.draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), 3.0 * s)), hp_color)
	if shielded:
		_hud.draw_rect(bar.grow(2.0 * s), HudLayout.KIND_COLORS["shield"], false, 2.0 * s)
	_hud._text_outlined(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(bar.get_center().x, bar.end.y - 5.0 * s), 20.0 * s, HudLayout.WHITE, bar.size.x - 8.0 * s)


# Right-aligned status icons. A transparent ring marks the active unit; partners pass their colour.
# Statuses that do not fit are left out here, because the row over the unit's head shows them all.
# Drawn items are appended to `out`. Returns the width used.
func _draw_status_strip(right_x: float, cy: float, unit, max_w: float, ring: Color, out: Array) -> float:
	var raw = _hud._ug(unit, "statuses", {})
	var sts := VfxLibrary.normalize_statuses(raw, _hud._ug(unit, "status_stacks", null))
	if sts.is_empty():
		return 0.0
	var entries: Array = VfxLibrary.status_entries(sts, _hud._cfg_section("statuses"))
	var s: float = _hud._scale
	var r: float = 9.0 * s
	var px: int = maxi(_hud._min_local_px(), roundi(18.0 * s))
	var gap: float = 5.0 * s
	var x: float = right_x
	var used := 0.0
	for e in entries:
		var ed: Dictionary = e
		var secs: int = ceili(maxf(0.0, float(ed["time_left"])))
		var st: int = int(ed["stacks"])
		var txt := ("×%d " % st if st > 1 else "") + str(secs)
		var tw: float = _hud._font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var w: float = r * 2.0 + 2.0 * s + tw
		if used + w > max_w:
			break
		var left: float = x - w
		var ic := Vector2(left + r, cy)
		if ring.a > 0.0:
			_hud.draw_arc(ic, r + 2.5 * s, 0.0, TAU, 20, ring, 2.0 * s, true)
		UnitView.draw_status_icon(_hud, ic, str(ed["category"]), r, 1.0, float(ed["time_left"]))
		_hud._note_px(px)
		var col: Color = UnitView.CATEGORY_COLORS.get(str(ed["category"]), HudLayout.WHITE)
		BattleText.draw_text(_hud, _hud._font, Vector2(left + r * 2.0 + 2.0 * s, cy + float(px) * 0.36), txt, px, col.lightened(0.3))
		out.append({"id": str(ed["id"]), "category": str(ed["category"]), "stacks": st, "seconds": secs, "text": txt, "rect": Rect2(left, cy - r, w, r * 2.0)})
		used += w + gap
		x = left - gap
	return maxf(0.0, used - gap)


# On the field: solid with a white ring. Partner: partner colour with a time ring. Bench: grey, with a dark sector while
# recalled and cooling down. Fainted: hollow with a slash.
func _draw_team_dot(e: Dictionary, side: String, accent: Color) -> void:
	var s: float = _hud._scale
	var uid: String = str(e["unit_id"])
	var center: Vector2 = e["center"]
	var unit = _hud._units().get(uid)
	var alive: bool = unit != null and unit.is_alive()
	var r: float = (6.5 if _hud._team_mode() else 8.5) * s
	if not alive:
		_hud.draw_arc(center, r, 0.0, TAU, 20, HudLayout.DIM, 2.0 * s, true)
		_hud.draw_line(center - Vector2(5.0, 5.0) * s, center + Vector2(5.0, 5.0) * s, HudLayout.DIM, 2.0 * s)
	elif uid == _hud._active_id(side):
		_hud.draw_circle(center, r, accent)
		_hud.draw_arc(center, r + 2.5 * s, 0.0, TAU, 24, HudLayout.WHITE, 1.5 * s, true)
	elif bool(_hud._ug(unit, "is_partner", false)) or uid == _hud._partner_id(side):
		var total: float = float((_hud._cfg_section("cards").get("partner", {}) as Dictionary).get("duration", 5.0))
		var frac: float = clampf(float(_hud._ug(unit, "partner_time_left", 0.0)) / maxf(0.1, total), 0.0, 1.0)
		_hud.draw_circle(center, r + 4.0 * s, Color(HudLayout.PARTNER_COLOR, 0.2 + 0.1 * sin(_hud._clock * 6.0)))
		_hud.draw_circle(center, r, HudLayout.PARTNER_COLOR)
		_hud.draw_arc(center, r + 3.0 * s, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, HudLayout.WHITE, 2.0 * s, false)
	else:
		_hud.draw_circle(center, r, HudLayout.MUTED)
		var cd: float = float(_hud._ug(unit, "partner_cooldown", 0.0))
		if cd > 0.0:
			var total_cd: float = maxf(0.1, float((_hud._cfg_section("cards").get("partner", {}) as Dictionary).get("recall_cooldown", 18.0)))
			var frac2: float = clampf(cd / total_cd, 0.0, 1.0)
			var pts := PackedVector2Array([center])
			for k in 17:
				var ang := -PI * 0.5 + TAU * frac2 * float(k) / 16.0
				pts.append(center + Vector2(cos(ang), sin(ang)) * r)
			if frac2 > 0.02:
				_hud.draw_colored_polygon(pts, Color(0.1, 0.13, 0.16, 0.75))
		if side == _hud.viewer_side and _hud.is_dragging():
			var kind: String = str((_hud._press["card"] as Dictionary)["kind"])
			if kind == "swap" or kind == "partner":
				_hud.draw_arc(center, r + 3.5 * s, 0.0, TAU, 24, HudLayout.KIND_COLORS[kind], 2.5 * s, true)
