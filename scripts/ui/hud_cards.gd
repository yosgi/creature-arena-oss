extends RefCounted

# Draws hand cards in every state: normal, ultimate, charging, small, empty slot, and the portraits of their targets.

const HudLayout := preload("res://scripts/ui/hud_layout.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var _hud: HudLayout


func _init(p_hud: HudLayout) -> void:
	_hud = p_hud


func draw_empty_slot(r: Rect2, next: bool, prog: float) -> void:
	var s: float = _hud._scale
	_hud.draw_rect(r, HudLayout.CARD_DARK)
	var col := Color(HudLayout.DIM, 0.6)
	var dash: float = 12.0 * s
	var x: float = r.position.x
	while x < r.end.x:
		var x1: float = minf(x + dash, r.end.x)
		_hud.draw_line(Vector2(x, r.position.y), Vector2(x1, r.position.y), col, 2.0 * s)
		_hud.draw_line(Vector2(x, r.end.y), Vector2(x1, r.end.y), col, 2.0 * s)
		x += dash * 2.0
	if next and prog > 0.0:
		# The next card fills from the bottom as it is drawn.
		var fh: float = r.size.y * prog
		_hud.draw_rect(Rect2(r.position.x, r.end.y - fh, r.size.x, fh), Color("8fd3ff", 0.12))
		_hud._text("%d%%" % roundi(prog * 100.0), Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, Color(HudLayout.MUTED, 0.8), 1, r.size.x - 8.0 * s)


func draw_slot_hole(r: Rect2) -> void:
	_hud.draw_rect(r, HudLayout.CARD_DARK)
	_hud.draw_rect(r, Color(HudLayout.DIM, 0.5), false, 2.0 * _hud._scale)


func _card_accent(card: Dictionary) -> Color:
	var c: Color = HudLayout.KIND_COLORS.get(str(card["kind"]), HudLayout.MUTED)
	return c


# Rows on a base height of 180: cost and type icon, short name, one-line effect, target portraits.
# The last row shows the reason instead when the card cannot be played.
func draw_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / HudLayout.CARD_H
	var info := _hud._card_info(card)
	var ok: bool = bool(info["ok"])
	var accent := _card_accent(card)
	var a: float = alpha * (1.0 if ok else 0.55)
	var cid: String = str(card["card_id"])
	_hud.draw_rect(rect, Color(HudLayout.CARD, alpha))
	var edge := Color(accent, a)
	if _hud._shake_start.has(cid):
		edge = HudLayout.RED
	_hud.draw_rect(rect, edge, false, 3.0 * s)
	_hud.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(accent, a))
	var fixed := str(card.get("kind", "")) != "signature"
	if fixed:
		# Permanent card: inner frame and a pin on the top bar.
		_hud.draw_rect(rect.grow(-6.0 * s), Color(accent, a * 0.6), false, 1.5 * s)
		_hud.draw_circle(Vector2(rect.get_center().x, rect.position.y + 4.0 * s), 4.0 * s, Color(HudLayout.WHITE, a))
	var icon_r: float = 15.0 * s
	_hud._draw_cost(Vector2(rect.position.x + 16.0 * s + _hud._cost_inset, rect.position.y + 27.0 * s), int(info["cost"]), s,
		alpha if str(info["reason"]) == "insufficient_pokeballs" else a, rect.size.x - 24.0 * s - icon_r * 2.0 - _hud._cost_inset, _hud._shown_energy)
	_hud._draw_glyph(str(card["kind"]), Vector2(rect.end.x - icon_r - 8.0 * s, rect.position.y + 28.0 * s), icon_r, Color(accent, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 10.0 * s
	_hud._text(BattleText.resolve(_hud._card_face_name_ref(card)), Vector2(cx, rect.position.y + 66.0 * s), 24.0 * s, Color(HudLayout.WHITE, maxf(a, 0.7)), 1, mw)
	_hud._text_box(BattleText.resolve(_hud._card_effect_ref(card)), cx, rect.position.y + 72.0 * s, 50.0 * s, 20.0 * s, Color(HudLayout.PARTNER_COLOR if fixed else HudLayout.MUTED, maxf(a, 0.7)), mw)
	if not ok:
		var reason_text := BattleText.resolve(info["short_ref"])
		# "Need N more" does not fit in English on narrow screens. Use the short form; the tip still says how many are missing.
		if str(info["reason"]) == "insufficient_pokeballs" and not _hud._fits_line(reason_text, mw):
			reason_text = BattleText.resolve(_hud._short_ref("insufficient_pokeballs"))
		_hud._text(reason_text, Vector2(cx, rect.position.y + 160.0 * s), 20.0 * s, HudLayout.RED if _hud._shake_start.has(cid) else HudLayout.ORANGE, 1, mw)
	else:
		_draw_face_targets(Rect2(rect.position.x, rect.position.y + 124.0 * s, rect.size.x, 52.0 * s), card, s, a)


# At most two portraits; evolution shows current -> next form.
func _draw_face_targets(row: Rect2, card: Dictionary, s: float, a: float) -> void:
	var targets := _hud._face_targets(card)
	if targets.is_empty():
		return
	var cy: float = row.get_center().y
	var cx: float = row.get_center().x
	var kind: String = str(card.get("kind", ""))
	var ring: Color = Color(_card_accent(card), a)
	if kind == "evolve":
		var e: Dictionary = targets[0]
		var r: float = 17.0 * s
		var st: int = int(e.get("stage", 1))
		var nxt: int = int(e.get("next_stage", st + 1))
		_hud._draw_avatar(Vector2(cx - r - 9.0 * s, cy), r, str(e["creature_id"]), st, ring, false, a)
		BattleText.draw_arrow(_hud, Vector2(cx, cy), 14.0 * s, 20.0 * s, Color(HudLayout.WHITE, a))
		_hud._draw_avatar(Vector2(cx + r + 9.0 * s, cy), r, str(e["creature_id"]), nxt, Color(HudLayout.GOLD, a), false, a)
		return
	var n: int = mini(2, targets.size())
	var r2: float = 19.0 * s
	var gap: float = 8.0 * s
	var total: float = r2 * 2.0 * float(n) + gap * float(n - 1)
	for i in n:
		var t: Dictionary = targets[i]
		var c := Vector2(cx - total * 0.5 + r2 + float(i) * (r2 * 2.0 + gap), cy)
		_hud._draw_avatar(c, r2, str(t["creature_id"]), int(t.get("stage", 1)), ring, false, a)
		if kind == "swap" or kind == "partner":
			_hud._draw_unit_badge("card_" + kind, _hud._units().get(str(t.get("unit_id", ""))), c + Vector2(r2 * 0.74, r2 * 0.7), 7.0 * s, a)


# Ready ultimate: owner, ready ring (a countdown ring once it fires by itself), move name, effect and status line.
func draw_signature_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / HudLayout.CARD_H
	var info := _hud._card_info(card)
	var ok: bool = bool(info["ok"])
	var status_ref: Dictionary = info["status_ref"]
	var auto_on: bool = not status_ref.is_empty()
	# Automatic casts are free, so a lack of balls does not dim the card.
	var lively: bool = ok or (auto_on and str(info["reason"]) == "insufficient_pokeballs")
	var a: float = alpha * (1.0 if lively else 0.6)
	var cid: String = str(card["card_id"])
	if lively:
		var pulse: float = 0.5 + 0.5 * sin(_hud._clock * (10.0 if auto_on else 6.0))
		for k in 3:
			_hud.draw_rect(rect.grow((4.0 + 4.0 * float(k)) * s), Color(HudLayout.GOLD, (0.35 - 0.1 * float(k)) * (0.5 + 0.5 * pulse) * alpha), false, 3.0 * s)
		var fresh: float = clampf(1.0 - (_hud._clock - _hud._sig_ready_at) / 0.6, 0.0, 1.0)
		if fresh > 0.0:
			_hud.draw_rect(rect.grow(16.0 * s * fresh), Color(HudLayout.WHITE, 0.6 * fresh), false, 4.0 * s)
	_hud.draw_rect(rect, Color(Color("332c18"), alpha))
	_hud.draw_rect(rect, HudLayout.RED if _hud._shake_start.has(cid) else Color(HudLayout.GOLD, a), false, 3.0 * s)
	_hud.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(HudLayout.GOLD, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	var cost_w := _hud._draw_cost_right(Vector2(rect.end.x - 12.0 * s, rect.position.y + 26.0 * s), int(info["cost"]), s * 0.9, a)
	_hud._text(BattleText.resolve(_hud._unit_ref(str(card.get("unit_id", "")))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, Color(HudLayout.MUTED, maxf(a, 0.7)), 0, rect.size.x - 26.0 * s - cost_w)
	var rc := Vector2(cx, rect.position.y + 70.0 * s)
	var ring_r: float = 26.0 * s
	if auto_on:
		var left := _hud._auto_left(str(card.get("unit_id", "")))
		var frac: float = clampf(left / maxf(0.1, _hud._auto_window()), 0.0, 1.0)
		_hud.draw_arc(rc, ring_r, 0.0, TAU, 40, Color(HudLayout.GOLD, 0.35 * a), 6.0 * s, true)
		_hud.draw_arc(rc, ring_r, -PI * 0.5, -PI * 0.5 + TAU * frac, 40, Color(HudLayout.WHITE, a), 6.0 * s, false)
	else:
		_hud.draw_arc(rc, ring_r, 0.0, TAU, 40, Color(HudLayout.GOLD, a), 6.0 * s, true)
	_hud._draw_glyph("signature", rc, 16.0 * s, Color(HudLayout.WHITE, a))
	_hud._text(BattleText.resolve(_hud._move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 124.0 * s), 22.0 * s, Color(HudLayout.GOLD.lightened(0.3), maxf(a, 0.75)), 1, mw)
	_hud._text(BattleText.resolve(_hud._card_effect_ref(card)), Vector2(cx, rect.position.y + 149.0 * s), 20.0 * s, Color(HudLayout.MUTED, maxf(a, 0.7)), 1, mw)
	if auto_on:
		var blink := int(_hud._clock * 4.0) % 2 == 0
		_hud._text(BattleText.resolve(status_ref), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, HudLayout.WHITE if blink else HudLayout.GOLD, 1, mw)
	elif ok:
		_hud._text(Loc.t("battle.sig.ready"), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, HudLayout.GREEN, 1, mw)
	else:
		_hud._text(BattleText.resolve(info["short_ref"]), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, HudLayout.RED if _hud._shake_start.has(cid) else HudLayout.ORANGE, 1, mw)


# The ultimate is still charging: active creature, move name, progress ring and seconds left.
func draw_signature_charging(rect: Rect2) -> void:
	var s: float = rect.size.y / HudLayout.CARD_H
	_hud.draw_rect(rect, HudLayout.CARD_DARK)
	_hud.draw_rect(rect, Color(HudLayout.GOLD, 0.45), false, 2.0 * s)
	var u = _hud._display_unit(_hud.viewer_side)
	if u == null:
		return
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	_hud._text(BattleText.resolve(_hud._unit_ref(str(u.id))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, HudLayout.MUTED, 0, rect.size.x - 20.0 * s)
	var charge := _hud._unit_charge(u)
	var rc := Vector2(cx, rect.position.y + 82.0 * s)
	_hud.draw_arc(rc, 34.0 * s, 0.0, TAU, 40, HudLayout.BAR_BG, 7.0 * s, true)
	if charge > 0.0:
		_hud.draw_arc(rc, 34.0 * s, -PI * 0.5, -PI * 0.5 + TAU * charge, 40, Color(HudLayout.GOLD, 0.85), 7.0 * s, false)
	var cd: float = float(_hud._ug(u, "signature_cooldown", 0.0))
	var remaining := cd + (1.0 - charge) * _hud._signature_cycle_seconds(u)
	var stage := _hud._unit_stage(u)
	var locked := stage.x < stage.y
	var center_text := "%d%%" % roundi(charge * 100.0) if locked else Loc.t("battle.sig.seconds", {"seconds": ceili(remaining)})
	_hud._text(center_text, Vector2(cx, rc.y + 8.0 * s), 23.0 * s, HudLayout.WHITE, 1, 60.0 * s)
	_hud._text_box(BattleText.resolve(_hud._move_ref(_hud._charging_signature_move(u, stage))), cx, rect.position.y + 122.0 * s, 32.0 * s, 22.0 * s, Color(HudLayout.GOLD, 0.7), mw)
	_hud._text(Loc.t("battle.sig.evolve" if locked else "battle.sig.cooldown"), Vector2(cx, rect.position.y + 171.0 * s), 20.0 * s, HudLayout.DIM.lightened(0.2), 1, mw)


# Ready ultimate of a benched creature; it cannot be played.
func draw_mini_card(rect: Rect2, card: Dictionary) -> void:
	var s: float = _hud._scale
	_hud.draw_rect(rect, Color("2a2618"))
	_hud.draw_rect(rect, Color(HudLayout.GOLD, 0.5), false, 2.0 * s)
	var cx: float = rect.get_center().x
	_hud._text(BattleText.resolve(_hud._move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 22.0 * s), 20.0 * s, Color(HudLayout.GOLD, 0.8), 1, rect.size.x - 10.0 * s)
	_hud._text(Loc.t("battle.short.owner_not_active"), Vector2(cx, rect.position.y + 44.0 * s), 20.0 * s, HudLayout.ORANGE, 1, rect.size.x - 10.0 * s)
