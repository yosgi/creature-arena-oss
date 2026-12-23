extends RefCounted

# Turns battle events into HUD feedback: feedback line, banners, flashes, card animations and the result.

const HudLayout := preload("res://scripts/ui/hud_layout.gd")
const HudResult := preload("res://scripts/ui/hud_result.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")

const RIVAL_ACCENT := Color("ee965d")

var _hud: HudLayout
var _result: HudResult

var _terrain_pulse_until := -1.0


func _init(p_hud: HudLayout, result: HudResult) -> void:
	_hud = p_hud
	_result = result


func handle_event(ev: Dictionary) -> void:
	var type: String = str(ev.get("type", ""))
	var side: String = str(ev.get("side", ""))
	var rel: String = _hud._rel(side)
	var mine := rel == "self"
	var mate := rel == "mate"     # teammates get friendly wording, not the rival's
	_hud._feed_side = side        # sentences about another side begin with its trainer
	if type == "damage":
		_hud._feed_side = _hud._side_of(str(ev.get("source_id", "")))
	elif type == "terrain_changed":
		_hud._feed_side = str(ev.get("by_side", side))
	_result.track_battle_stats(ev, type)
	match type:
		"battle_started":
			_hud._final_report = {}
			_hud._report_open = false
			_hud._report_side = _hud.viewer_side
			_hud._overlay_visible = false
			_hud._set_feedback({}, HudLayout.MUTED, 0.0, 0, true)
		"card_played":
			_on_card_played(ev, rel)
		"card_rejected":
			if mine:
				_on_rejected(str(ev.get("card_id", "")), str(ev.get("reason", "")))
		"card_recycled":
			if mine:
				_on_recycled(ev)
		"card_drawn":
			if mine:
				var card: Dictionary = ev.get("card", {})
				var cid: String = str(card.get("card_id", ""))
				if cid != "" and not _hud._is_fixed_swap(card):
					_hud._drawn_at[cid] = _hud._clock   # the permanent swap card never plays the draw animation
				if str(ev.get("reason", "")) != "start" and not card.is_empty():
					_hud._feed("battle.feed.drew", {"card": _hud._card_title_ref(card)}, HudLayout.MUTED, 1.6, 0)
		"pokeballs_changed":
			if mine and int(ev.get("delta", 0)) > 0:
				_hud._ball_flash_until = _hud._clock + 0.5
				if str(ev.get("reason", "")) == "damage_taken":
					_hud._feed("battle.feed.ball_from_damage", {}, HudLayout.GOLD, 1.4, 0)
		"signature_ready":
			if mine:
				_hud._sig_ready_at = _hud._clock
				var uid: String = str(ev.get("unit_id", ""))
				_hud._feed("battle.feed.sig_ready", {"move": _hud._move_ref(_hud._unit_signature_move(uid))}, HudLayout.GOLD, 2.2, 1)
		"signature_telegraph":
			var mref := _hud._move_ref(str(ev.get("move_id", "")))
			if mine:
				_hud._feed("battle.feed.sig_charging", {"name": _hud._unit_ref(str(ev.get("unit_id", ""))), "move": mref}, HudLayout.GOLD, 2.0, 2)
			elif mate:
				_hud._feed("battle.feed.mate_sig_charging", {"move": mref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), 2.0, 1)
			else:
				_hud._feed("battle.feed.rival_sig_charging", {"move": mref}, HudLayout.ALERT, maxf(1.6, float(ev.get("windup", 1.0)) + 0.4), 3)
		"signature_resolved":
			_on_signature_resolved(ev, rel)
		"signature_cancelled":
			var cref := _hud._move_ref(_hud._unit_signature_move(str(ev.get("unit_id", ""))))
			if mine:
				_hud._feed("battle.feed.sig_interrupted", {"move": cref}, HudLayout.RED, HudLayout.FEEDBACK_SECONDS, 2, true)
			elif not mate:
				_hud._feed("battle.feed.rival_sig_cancelled", {"move": cref}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 2, true)
		"shield_applied":
			var red_pct: int = roundi(float(ev.get("reduction", 0.4)) * 100.0)
			if mine:
				_hud._feed("battle.feed.shield_up", {"pct": red_pct, "seconds": roundi(float(ev.get("duration", 2.0)))}, HudLayout.KIND_COLORS["shield"], HudLayout.FEEDBACK_SECONDS, 1)
			elif not mate:
				_hud._feed("battle.feed.rival_shield", {"name": _hud._unit_ref(str(ev.get("unit_id", "")))}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)
		"shield_expired":
			if mine and _hud._side_of(str(ev.get("unit_id", ""))) == _hud.viewer_side:
				_hud._feed("battle.feed.shield_faded", {}, HudLayout.MUTED, 1.2, 0)
		"unit_fainted":
			var unit_id: String = str(ev.get("unit_id", ""))
			if mine:
				_hud._feed("battle.feed.fainted", {"name": _hud._unit_ref(unit_id)}, HudLayout.RED, HudLayout.FEEDBACK_SECONDS, 2, true)
			elif mate:
				_hud._feed("battle.feed.mate_fainted", {"name": _hud._unit_ref(unit_id)}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
			else:
				_hud._feed("battle.feed.rival_fainted", {"name": _hud._unit_ref(unit_id)}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 2, true)
		"unit_swapped":
			_on_unit_swapped(ev, rel)
		"partner_summoned":
			var pref := _hud._unit_ref(str(ev.get("unit_id", "")))
			if mine:
				_hud._feed("battle.feed.partner_in", {"name": pref}, HudLayout.PARTNER_COLOR, HudLayout.FEEDBACK_SECONDS, 1)
			elif mate:
				_hud._feed("battle.feed.mate_partner_in", {"name": pref}, HudLayout.PARTNER_COLOR, HudLayout.FEEDBACK_SECONDS, 1)
			else:
				_hud._feed("battle.feed.rival_partner_in", {"name": pref}, HudLayout.ALERT, HudLayout.FEEDBACK_SECONDS + 0.4, 3)
				_hud._alert_until[side] = _hud._clock + 1.6
		"partner_skill_used":
			var sref := _hud._move_ref(str(ev.get("move_id", "")))
			if mine or mate:
				_hud._feed("battle.feed.partner_skill", {"name": _hud._unit_ref(str(ev.get("unit_id", ""))), "move": sref}, HudLayout.PARTNER_COLOR, HudLayout.FEEDBACK_SECONDS, 1 if mine else 0)
			else:
				_hud._feed("battle.feed.rival_partner_skill", {"move": sref}, HudLayout.ALERT, HudLayout.FEEDBACK_SECONDS, 2)
		"partner_returned":
			var reason: String = str(ev.get("reason", ""))
			if reason == "timeout":
				if mine:
					_hud._feed("battle.feed.partner_back", {"name": _hud._unit_ref(str(ev.get("unit_id", "")))}, HudLayout.MUTED, 1.8, 1)
				elif not mate:
					_hud._feed("battle.feed.rival_partner_back", {}, HudLayout.GREEN, 1.8, 1)
		"evolved":
			_on_evolved(ev, rel)
		"status_applied":
			if not bool(ev.get("refreshed", false)):
				var stref := BattleText.status_ref(str(ev.get("status", "")))
				var tname := _hud._unit_ref(str(ev.get("unit_id", "")))
				var sdef: Dictionary = (_hud._cfg_section("statuses").get(str(ev.get("status", "")), {}) as Dictionary)
				var importance := 2 if str(sdef.get("control", "")) != "" else 0
				if mine or mate:
					_hud._feed("battle.feed.status", {"name": tname, "status": stref}, HudLayout.MUTED, 1.4, importance)
				else:
					_hud._feed("battle.feed.rival_status", {"name": tname, "status": stref}, HudLayout.MUTED, 1.4, importance)
		"status_no_effect":
			# The target is immune to the status: say so, or the caster may think the move never fired.
			var iref := _hud._move_ref(str(ev.get("move_id", "")))
			var iname := _hud._unit_ref(str(ev.get("unit_id", "")))
			# Raise the priority of the player's own misses so card draws do not hide them.
			var ipri := 1 if _hud._rel(_hud._side_of(str(ev.get("source_id", "")))) == "self" else 0
			if mine or mate:
				_hud._feed("battle.feed.status_no_effect", {"name": iname, "move": iref}, HudLayout.MUTED, 1.6, ipri)
			else:
				_hud._feed("battle.feed.rival_status_no_effect", {"name": iname, "move": iref}, HudLayout.MUTED, 1.6, ipri)
		"skill_used":
			if str(ev.get("kind", "")) != "field":
				var kref := _hud._move_ref(str(ev.get("move_id", "")))
				if mine or mate:
					_hud._feed("battle.feed.skill", {"name": _hud._unit_ref(str(ev.get("unit_id", ""))), "move": kref}, HudLayout.MUTED, 1.6, 0)
				else:
					_hud._feed("battle.feed.rival_skill", {"name": _hud._unit_ref(str(ev.get("unit_id", ""))), "move": kref}, RIVAL_ACCENT, 1.6, 0)
		"terrain_changed":
			_terrain_pulse_until = _hud._clock + 0.8
			var tid: String = str(ev.get("terrain", ""))
			if tid != "" and tid != "neutral":
				var by_rel: String = _hud._rel(str(ev.get("by_side", side)))
				var fref := BattleText.terrain_ref(tid, _hud._cfg())
				if by_rel == "self":
					_hud._feed("battle.feed.field_set", {"name": _hud._unit_ref(str(ev.get("by_unit", ""))), "field": fref}, _hud._terrain_color(tid), HudLayout.FEEDBACK_SECONDS, 1)
				elif by_rel == "mate":
					_hud._feed("battle.feed.mate_field_set", {"field": fref}, _hud._terrain_color(tid), HudLayout.FEEDBACK_SECONDS, 1)
				else:
					_hud._feed("battle.feed.rival_field_set", {"field": fref}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)
		"terrain_expired":
			var expired: String = str(ev.get("terrain", ""))
			_hud._feed("battle.feed.field_expired", {"field": BattleText.terrain_ref(expired, _hud._cfg())}, HudLayout.MUTED, HudLayout.FEEDBACK_SECONDS, 1)
			_terrain_pulse_until = _hud._clock + 0.8
		"barrel_warning":
			_hud._feed("battle.feed.barrel_incoming", {}, Color("ffd23f"), 1.6, 0)
		"barrel_broken":
			var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
			if mine:
				var key := "battle.feed.barrel_reward_ball"
				_hud._feed(key, {"percent": pct}, HudLayout.GOLD, HudLayout.FEEDBACK_SECONDS, 1)
				_hud._ball_flash_until = _hud._clock + 0.5
			elif mate:
				_hud._feed("battle.feed.mate_barrel", {}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), 1.8, 1)
		"protect_blocked":
			_hud._feed("battle.feed.protected", {"name": _hud._unit_ref(str(ev.get("unit_id", "")))}, HudLayout.KIND_COLORS["shield"], 1.4, 0)
		"damage":
			var target_side: String = _hud._side_of(str(ev.get("target_id", "")))
			if target_side != "" and int(ev.get("amount", 1)) > 0 and not bool(ev.get("periodic", false)):
				_hud._hit_flash_until[target_side] = _hud._clock + 0.25
			var src_id: String = str(ev.get("source_id", ""))
			if bool(ev.get("critical", false)) and src_id != "":
				var src_rel := _hud._rel(_hud._side_of(src_id))
				if src_rel == "self" or src_rel == "mate":
					_hud._feed("battle.feed.crit", {"name": _hud._unit_ref(src_id)}, HudLayout.GOLD, 1.6, 1)
				elif src_rel == "enemy":
					_hud._feed("battle.feed.rival_crit", {"name": _hud._unit_ref(src_id)}, RIVAL_ACCENT, 1.6, 1)
			elif int(ev.get("amount", 1)) <= 0 and bool(ev.get("protected", ev.get("blocked", false))):
				_hud._feed("battle.feed.protected", {"name": _hud._unit_ref(str(ev.get("target_id", "")))}, HudLayout.KIND_COLORS["shield"], 1.4, 0)
		"battle_ended":
			if ev.get("battle_report") is Dictionary:
				_hud._final_report = ev["battle_report"].duplicate(true)
			_hud._show_result(str(ev.get("winner", "")), str(ev.get("reason", "")), float(ev.get("time", _hud._sim_elapsed())), str(ev.get("winner_team", "")))
	_hud.queue_redraw()


func _on_card_played(ev: Dictionary, rel: String) -> void:
	var side: String = str(ev.get("side", ""))
	var cid: String = str(ev.get("card_id", ""))
	if rel == "self":
		_hud._pending.erase(cid)
	var kind: String = str(ev.get("kind", ""))
	var target: Dictionary = ev.get("target", {})
	match kind:
		"swap":
			var in_ref := _hud._unit_ref(str(target.get("unit_id", "")))
			if rel == "self":
				_hud._feed("battle.feed.go", {"name": in_ref}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 1)
			elif rel == "mate":
				_hud._feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
			else:
				_hud._feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)
		"shield":
			if rel == "enemy":
				_hud._feed("battle.feed.rival_shield", {"name": _hud._unit_ref(str(target.get("unit_id", _hud._active_id(str(ev.get("side", ""))))))}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)
		"signature":
			if bool(ev.get("auto", false)):
				var mref := _hud._move_ref(_hud._unit_signature_move(str(ev.get("unit_id", ""))))
				if rel == "self":
					_hud._feed("battle.feed.auto_cast", {"move": mref}, HudLayout.GOLD, HudLayout.FEEDBACK_SECONDS, 2, true)
				elif rel == "mate":
					_hud._feed("battle.feed.mate_auto_cast", {"move": mref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
				else:
					_hud._feed("battle.feed.rival_auto_cast", {"move": mref}, HudLayout.ALERT, HudLayout.FEEDBACK_SECONDS, 3, true)
					_hud._alert_until[str(ev.get("side", ""))] = _hud._clock + 1.6
		_:
			pass   # partner_summoned or evolved follows with the specific text


func _on_rejected(card_id: String, reason: String) -> void:
	var p: Dictionary = _hud._pending.get(card_id, {})
	_hud._pending.erase(card_id)
	if not p.is_empty() and not card_id.begins_with("%s_" % _hud.viewer_side):
		_hud._flyback[card_id] = {"from": p["pos"], "t0": _hud._clock}
	_hud._shake_start[card_id] = _hud._clock
	_hud._feed_ref(BattleText.reject_ref(reason), HudLayout.RED, HudLayout.FEEDBACK_SECONDS, 2, true)
	_hud.ui_sound.emit("card_reject")


func _on_recycled(ev: Dictionary) -> void:
	var cid: String = str(ev.get("card_id", ""))
	if str(_hud._armed_card.get("card_id", "")) == cid:
		_hud._armed_card = {}
	var cached: Dictionary = _hud._slot_cache.get(cid, {})
	var def_id: String = str(ev.get("def_id", ""))
	var card: Dictionary = cached.get("card", {"card_id": cid, "def_id": def_id, "kind": def_id, "arg": "", "unit_id": "", "move_id": ""})
	if not cached.is_empty():
		_hud._recycling[cid] = {"card": card, "rect": cached["rect"], "t0": _hud._clock, "sig": bool(cached["sig"]), "mini": bool(cached["mini"])}
	_hud._pending.erase(cid)
	_hud._flyback.erase(cid)
	var pct: int = roundi(float(ev.get("refund", 0.0)) * 100.0)
	_hud._feed("battle.feed.recycled", {"card": BattleText.card_ref(def_id if def_id != "" else str(card.get("def_id", "")), _hud._cfg()), "percent": pct}, HudLayout.ORANGE, HudLayout.FEEDBACK_SECONDS, 1)


func _on_signature_resolved(ev: Dictionary, rel: String) -> void:
	var side: String = str(ev.get("side", ""))
	if bool(ev.get("deferred_impact", false)):
		return
	var mref := _hud._move_ref(str(ev.get("move_id", "")))
	var hits: Array = ev.get("hit_ids", [])
	var move := _hud._move_def(str(ev.get("move_id", "")))
	if float(move.get("power", 1.0)) <= 0.0 or (str(move.get("ultimate_pattern", "")) == "rage" and hits.is_empty()):
		var friendly := rel in ["self", "mate"]
		_hud._feed("battle.feed.support_sig" if friendly else "battle.feed.rival_support_sig", {"move": mref}, HudLayout.GREEN if friendly else RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 2, true)
		return
	if rel == "mate":
		_hud._feed("battle.feed.mate_sig_miss" if hits.is_empty() else "battle.feed.mate_sig_hit", {"move": mref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
		return
	if rel == "self":
		if hits.is_empty():
			_hud._feed("battle.feed.sig_miss", {"move": mref}, HudLayout.MUTED, HudLayout.FEEDBACK_SECONDS, 2, true)
		else:
			_hud._feed("battle.feed.sig_hit", {"move": mref}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 2, true)
	else:
		if hits.is_empty():
			_hud._feed("battle.feed.dodged", {"move": mref}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 2, true)
		else:
			_hud._feed("battle.feed.rival_sig_hit", {"move": mref}, HudLayout.RED, HudLayout.FEEDBACK_SECONDS, 2, true)


func _on_unit_swapped(ev: Dictionary, rel: String) -> void:
	var side: String = str(ev.get("side", ""))
	var in_ref := _hud._unit_ref(str(ev.get("in_id", "")))
	var out_ref := _hud._unit_ref(str(ev.get("out_id", "")))
	var forced: bool = bool(ev.get("forced", false))
	var mine := rel == "self"
	if rel == "mate":
		_hud._feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
		return
	if forced:
		if mine:
			_hud._feed("battle.feed.forced_swap", {"out": out_ref, "in": in_ref}, HudLayout.WHITE, HudLayout.FEEDBACK_SECONDS, 2, true)
		else:
			_hud._feed("battle.feed.rival_sent_out", {"name": in_ref}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)
	elif mine:
		_hud._feed("battle.feed.go", {"name": in_ref}, HudLayout.GREEN, HudLayout.FEEDBACK_SECONDS, 1)
	else:
		_hud._feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, HudLayout.FEEDBACK_SECONDS, 1)


func _on_evolved(ev: Dictionary, rel: String) -> void:
	var side: String = str(ev.get("side", ""))
	var mine := rel == "self"
	var uid: String = str(ev.get("unit_id", ""))
	var u = _hud._units().get(uid)
	var stage: int = int(ev.get("stage", 2))
	var name_ref := BattleText.creature_ref(str(u.creature_id) if u != null else "", stage, _hud._cfg())
	if str(ev.get("name_key", "")) != "":
		name_ref = BattleText.content_ref(str(ev["name_key"]), str(name_ref.get("fb", "")))
	if mine:
		_hud._feed("battle.feed.evolved", {"name": name_ref, "stage": stage}, HudLayout.GOLD, HudLayout.FEEDBACK_SECONDS, 2, true)
	elif rel == "mate":
		_hud._feed("battle.feed.mate_evolved", {"name": name_ref}, TeamView.side_color(_hud.sim, _hud.viewer_side, side), HudLayout.FEEDBACK_SECONDS, 1)
	else:
		_hud._feed("battle.feed.rival_evolved", {"name": name_ref, "stage": stage}, HudLayout.ALERT, HudLayout.FEEDBACK_SECONDS + 0.4, 3)
		_hud._alert_until[str(ev.get("side", ""))] = _hud._clock + 1.6
