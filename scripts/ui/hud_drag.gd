extends RefCounted

# Dragging a card: which target lies under the finger, the aim preview in the arena, the target strip and the hint line.
# battle_hud.gd handles the input events and plays the card.

const HudLayout := preload("res://scripts/ui/hud_layout.gd")
const HudCards := preload("res://scripts/ui/hud_cards.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const UNIT_DROP_RADIUS := 110.0    # base pixels around an own unit that count as a hit

var _hud: HudLayout
var _cards: HudCards


func _init(p_hud: HudLayout, cards: HudCards) -> void:
	_hud = p_hud
	_cards = cards


func update_armed_preview() -> void:
	if _hud._arena_view == null:
		return
	if _hud._armed_card.is_empty() or str(_hud._armed_card.get("kind", "")) != "signature":
		_hud._clear_preview()
		return
	var enemies := _hud._enemies()
	var foe = _hud._display_unit(str(enemies[0])) if not enemies.is_empty() else null
	var point := HudLayout._vec(foe.position) if foe != null else Vector2(240, 288)
	_hud._arena_view.set_aim_preview({"kind": "signature", "point": point,
		"unit_id": str(_hud._armed_card.get("unit_id", "")), "move_id": str(_hud._armed_card.get("move_id", "")), "valid": true})


# {legal, target, where, chip_unit, blocked_reason, blocked_ref}
func drop_target(card: Dictionary, pos: Vector2) -> Dictionary:
	var kind: String = str(card["kind"])
	var out := {"legal": false, "target": {}, "where": "none"}
	var on_hand := _hud.get_hand_area().has_point(pos)
	if on_hand and not kind in ["swap", "shield", "partner", "evolve"]:
		out["where"] = "hand"
		return out
	match kind:
		"swap", "shield", "partner", "evolve":
			# First the strip, which lies on the band of the hand when the screen is tall.
			for chip in _hud._strip_chips(card):
				var cd: Dictionary = chip
				if (cd["rect"] as Rect2).has_point(pos):
					if bool(cd["legal"]):
						return {"legal": true, "target": {"unit_id": str(cd["unit_id"])}, "where": "chip", "chip_unit": str(cd["unit_id"])}
					return {"legal": false, "target": {}, "where": "chip", "chip_unit": str(cd["unit_id"]), "blocked_reason": str(cd["reason"]), "blocked_ref": cd["label_ref"]}
			if on_hand:
				out["where"] = "hand"
				return out
			var unit_id := ""
			var you := _hud.get_status_card_rect("you")
			var mate_hit := _teammate_target_at(pos)
			if mate_hit != "" and not you.has_point(pos):
				if kind == "shield" and mate_hit == _hud._active_id(str(_hud._mates()[0])):
					return {"legal": true, "target": {"unit_id": mate_hit}, "where": "mate", "chip_unit": mate_hit}
				# Swap, evolve and partner cards only work on the player's own team.
				return {"legal": false, "target": {}, "where": "mate", "chip_unit": mate_hit, "blocked_reason": "not_yours",
					"blocked_ref": BattleText.loc_ref("battle.hint.not_yours")}
			if (not _hud._team_mode() or _hud._info_open) and you.has_point(pos):
				out["where"] = "status"
				match kind:
					"swap":
						unit_id = _hud._nearest_team_dot(pos, true)
						if unit_id == "":
							unit_id = _hud._swap_default()
					"partner":
						unit_id = _hud._nearest_team_dot(pos, false)
						if unit_id == "":
							unit_id = _hud._partner_default()
					_:
						unit_id = _hud._active_id(_hud.viewer_side)
			elif _hud._field_rect.has_point(pos) and kind != "partner":
				var act_id: String = _hud._active_id(_hud.viewer_side)
				if act_id != "" and pos.distance_to(_hud._unit_screen_pos(act_id)) <= UNIT_DROP_RADIUS * _hud._scale:
					unit_id = _hud._swap_default() if kind == "swap" else act_id
					out["where"] = "unit"
				else:
					out["where"] = "field"
			elif _hud._field_rect.has_point(pos):
				out["where"] = "field"
			if unit_id != "":
				var check := _hud._can_play(card, {"unit_id": unit_id})
				var reason: String = str(check.get("reason", ""))
				if HudLayout.BLOCKING_REASONS.has(reason):
					out["blocked_reason"] = reason
					out["blocked_ref"] = _hud._target_block_ref(card, unit_id, reason)
					out["chip_unit"] = unit_id
				else:
					out["legal"] = true
					out["target"] = {"unit_id": unit_id}
		"signature":
			if _hud._arena_screen_rect().has_point(pos):
				var world := _hud._screen_to_world(pos)
				out["legal"] = true
				out["target"] = {"point": world}
				out["where"] = "field"
			elif _hud._field_rect.has_point(pos):
				out["where"] = "field"
	return out


func update_preview() -> void:
	if _hud._arena_view == null or _hud._press.is_empty():
		return
	var card: Dictionary = _hud._press["card"]
	var kind: String = str(card["kind"])
	var drop := _hud._hover_target
	var preview := {}
	match kind:
		"signature":
			if str(drop.get("where", "")) == "field" and bool(drop.get("legal", false)):
				var target: Dictionary = drop["target"]
				var check := _hud._can_play(card, target)
				preview = {"kind": kind, "point": target["point"], "unit_id": str(card.get("unit_id", "")), "valid": bool(check.get("ok", false)),
					"move_id": str(card.get("move_id", "")), "reason_text": BattleText.resolve(_hud._short_ref(str(check.get("reason", ""))))}
		"swap", "shield", "partner", "evolve":
			var where: String = str(drop.get("where", "none"))
			if where == "mate":
				if kind == "shield" and bool(drop.get("legal", false)):
					preview = {"kind": kind, "unit_id": str(drop.get("chip_unit", "")), "valid": true}
				else:
					preview = {"kind": "blocked", "unit_id": str(drop.get("chip_unit", "")), "valid": false, "reason_text": Loc.t("battle.hint.not_yours")}
			elif where != "hand":
				var target2: Dictionary = drop.get("target", {})
				var uid: String = str(target2.get("unit_id", drop.get("chip_unit", "")))
				if uid == "":
					match kind:
						"swap":
							uid = _hud._swap_default()
						"partner":
							uid = _hud._partner_default()
						_:
							uid = _hud._active_id(_hud.viewer_side)
				var check2 := _hud._can_play(card, {"unit_id": uid} if uid != "" else {})
				preview = {"kind": kind, "unit_id": uid, "valid": bool(check2.get("ok", false)), "reason_text": BattleText.resolve(_hud._short_ref(str(check2.get("reason", ""))))}
	_hud._arena_view.set_aim_preview(preview)


# 2v2: a teammate's status card or a unit of theirs on the field; "" when there is none.
func _teammate_target_at(pos: Vector2) -> String:
	if not _hud._team_mode():
		return ""
	if _hud._info_open:
		var cards := _hud._player_cards()
		for side in _hud._mates():
			var r: Rect2 = cards.get(side, Rect2())
			if r.has_point(pos):
				return _hud._active_id(str(side))
	if not _hud._field_rect.has_point(pos):
		return ""
	var own_id := _hud._active_id(_hud.viewer_side)
	var own_d: float = pos.distance_to(_hud._unit_screen_pos(own_id)) if own_id != "" else INF
	var best := ""
	var best_d := UNIT_DROP_RADIUS * _hud._scale
	for side in _hud._mates():
		for uid in [_hud._active_id(str(side)), _hud._partner_id(str(side))]:
			if str(uid) == "":
				continue
			var u = _hud._units().get(str(uid))
			if u == null or not u.is_alive() or not bool(u.is_on_field()):
				continue
			var d: float = pos.distance_to(_hud._unit_screen_pos(str(uid)))
			if d <= best_d and d < own_d:
				best_d = d
				best = str(uid)
	return best


# Target strip, dragged card and crosshair. The card sits above the finger to keep the drop point visible, and shrinks over
# the arena so it does not hide the preview.
func draw_drag_layer() -> void:
	var s: float = _hud._scale
	var card: Dictionary = _hud._press["card"]
	var kind: String = str(card["kind"])
	var pos: Vector2 = _hud._press["pos"]
	var chips := _hud._strip_chips(card) if kind != "signature" else []
	for chip in chips:
		draw_chip(chip, kind, ((chip as Dictionary)["rect"] as Rect2).has_point(pos))
	if chips.is_empty() and (kind == "swap" or kind == "partner"):
		_draw_strip_notice(Loc.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner"))
	var over_field: bool = _hud._field_rect.has_point(pos)
	var tall: bool = not _hud._wide() and not chips.is_empty()
	var k: float = 0.55 if over_field or tall else 0.85
	var slot: Rect2 = _hud._press["slot"]
	var sz: Vector2 = slot.size * k
	var side_sign: float = -1.0 if pos.x > _hud.size.x * 0.5 else 1.0
	var center := pos + Vector2(side_sign * (sz.x * 0.5 + 26.0 * s), -(sz.y * 0.5 + 26.0 * s))
	center.x = clampf(center.x, sz.x * 0.5 + 4.0 * s, _hud.size.x - sz.x * 0.5 - 4.0 * s)
	# Over the strip, lift the card above the portraits.
	if not chips.is_empty():
		var strip_top: float = _hud._strip_top()
		if pos.y >= strip_top - 8.0 * s and (tall or not _hud.get_hand_area().has_point(pos)):
			center.y = minf(center.y, strip_top - sz.y * 0.5 - 10.0 * s)
	var r := Rect2(center - sz * 0.5, sz)
	var legal: bool = bool(_hud._hover_target.get("legal", false))
	var alpha: float = 0.85 if over_field else 1.0
	if kind == "signature":
		_cards.draw_signature_card(r, card, alpha)
	else:
		_cards.draw_card(r, card, alpha)
	var mark := HudLayout.WHITE if legal else Color(HudLayout.RED, 0.9)
	_hud.draw_rect(r.grow(3.0 * s), mark, false, 3.0 * s)
	_hud.draw_line(pos - Vector2(14.0 * s, 0), pos + Vector2(14.0 * s, 0), mark, 2.0 * s)
	_hud.draw_line(pos - Vector2(0, 14.0 * s), pos + Vector2(0, 14.0 * s), mark, 2.0 * s)
	_hud.draw_arc(pos, 8.0 * s, 0.0, TAU, 16, mark, 2.0 * s, true)


# One target: label or reason, portrait with name and stars, HP. Evolve cards show current -> next form.
func draw_chip(chip: Dictionary, kind: String, hover: bool) -> void:
	var s: float = _hud._scale
	var r: Rect2 = chip["rect"]
	var legal: bool = bool(chip["legal"])
	var accent: Color = HudLayout.KIND_COLORS.get(kind, HudLayout.MUTED)
	if not legal:
		accent = HudLayout.DIM
	var u = _hud._units().get(str(chip["unit_id"]))
	if u == null:
		return
	_hud.draw_rect(r, Color(0.06, 0.09, 0.12, 0.92 if legal else 0.8))
	if hover:
		_hud.draw_rect(r, Color(accent if legal else HudLayout.RED, 0.25))
	_hud.draw_rect(r, (HudLayout.WHITE if legal else HudLayout.RED) if hover else accent, false, (5.0 if hover else 3.0) * s)
	var cx: float = r.get_center().x
	var label_col: Color = accent if legal else HudLayout.ORANGE
	_hud._text(BattleText.resolve(chip["label_ref"]), Vector2(cx, r.position.y + 26.0 * s), 20.0 * s, label_col, 1, r.size.x - 12.0 * s)
	var st := _hud._unit_stage(u)
	var av_r: float = 15.0 * s
	var av_c := Vector2(r.position.x + 12.0 * s + av_r, r.position.y + 52.0 * s)
	var name_x: float = av_c.x + av_r + 8.0 * s
	if kind == "evolve" and legal:
		var nxt: int = int(chip.get("next_stage", mini(st.x + 1, st.y)))
		_hud._draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent, false)
		var c2 := Vector2(av_c.x + av_r * 2.0 + 22.0 * s, av_c.y)
		BattleText.draw_arrow(_hud, Vector2((av_c.x + c2.x) * 0.5, av_c.y), 14.0 * s, 20.0 * s, HudLayout.WHITE)
		_hud._draw_avatar(c2, av_r, str(u.creature_id), nxt, HudLayout.GOLD, false)
		name_x = c2.x + av_r + 8.0 * s
		_hud._text(Loc.t("battle.chip.stage", {"from": st.x, "to": nxt}), Vector2(name_x, r.position.y + 60.0 * s), 20.0 * s, HudLayout.WHITE, 0, r.end.x - name_x - 8.0 * s)
	else:
		_hud._draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent if legal else HudLayout.DIM, not legal)
		var name_w: float = r.end.x - name_x - 8.0 * s
		_hud._text(BattleText.resolve(_hud._unit_ref(str(u.id))), Vector2(name_x, r.position.y + 60.0 * s), 24.0 * s, HudLayout.WHITE if legal else HudLayout.MUTED, 0, name_w)
	var ratio: float = float(u.hp) / float(maxi(1, int(u.max_hp)))
	var bar := Rect2(r.position.x + 14.0 * s, r.position.y + 76.0 * s, r.size.x - 28.0 * s, 12.0 * s)
	_hud.draw_rect(bar, HudLayout.BAR_BG)
	_hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(ratio, 0.0, 1.0), bar.size.y)), (HudLayout.GREEN if ratio > 0.5 else (HudLayout.GOLD if ratio > 0.2 else HudLayout.RED)) if legal else HudLayout.DIM)
	_hud._text(Loc.t("battle.chip.hp", {"hp": int(u.hp), "max": int(u.max_hp)}), Vector2(cx, r.position.y + 110.0 * s), 20.0 * s, HudLayout.MUTED, 1, r.size.x - 12.0 * s)
	if not legal:
		# Unusable: a slash across the card.
		_hud.draw_line(r.position + Vector2(6.0, 6.0) * s, r.end - Vector2(6.0, 6.0) * s, Color(HudLayout.RED, 0.35), 3.0 * s)


# Shown in place of the strip when a swap or partner card has no target.
func _draw_strip_notice(text: String) -> void:
	var s: float = _hud._scale
	var r := Rect2(HudLayout.PAD * s, _hud._strip_top() + HudLayout.CHIP_H * s * 0.3, _hud._strip_right() - HudLayout.PAD * s, HudLayout.CHIP_H * s * 0.5)
	_hud.draw_rect(r, Color(0.06, 0.09, 0.12, 0.9))
	_hud.draw_rect(r, Color(HudLayout.RED, 0.8), false, 3.0 * s)
	_hud._text(text, Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, HudLayout.ORANGE, 1, r.size.x - 20.0 * s)
