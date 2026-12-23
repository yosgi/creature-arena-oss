extends "res://scripts/ui/hud_canvas.gd"

# What the battle HUD reads from the simulation: sides and relations, units, cards with their legal targets and texts, and the
# battle report. Knows no positions; those are in hud_layout.gd, which extends this class.
# The simulation is read and never changed.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const BattleAwards := preload("res://scripts/ui/battle_awards.gd")

const TERRAIN_COLORS := {
	"neutral": Color("c4ced5"),
	"grass": Color("7ed39c"),
	"water": Color("83c5df"),
}

# Every reject reason. battle.short.<reason> is the text on the card, reject.<reason> the long one.
const REASONS: Array[String] = ["battle_over", "card_not_in_hand", "unknown_card", "insufficient_pokeballs", "invalid_target",
	"swap_in_progress", "no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown",
	"max_stage", "partner_active", "partner_cooldown", "swap_cooldown"]
# Reasons that stop a drop on a target. Others (not enough balls, busy) are temporary: the drop goes through and the
# authority decides. fainted comes from card_targets and is not a reject reason.
const BLOCKING_REASONS: Array[String] = ["max_stage", "partner_active", "partner_cooldown", "invalid_target", "no_bench",
	"battle_over", "card_not_in_hand", "unknown_card", "owner_not_active", "fainted"]

var viewer_side := "player"
var _frame_cache: Dictionary = {}       # hand and card targets while _process or _draw runs ("hand", "targets:<card_id>")
var _frame_cache_on := false
var _last_active_id: Dictionary = {"player": "", "opponent": ""}
var _result_title := ""                 # victory / defeat / draw
var _final_report: Dictionary = {}


# --- Sides and teams ---

func _sim_get(key: String, fallback = null):
	if sim == null:
		return fallback
	var v = sim.get(key)
	return v if v != null else fallback


# In 2v2 the first enemy side.
func _rival_side() -> String:
	var e := _enemies()
	if not e.is_empty():
		return str(e[0])
	return "opponent" if viewer_side == "player" else "player"


func _all_sides() -> Array:
	return TeamView.sides(sim)


func _team_mode() -> bool:
	return sim != null and TeamView.is_team_mode(sim)


func _rel(side: String) -> String:
	return TeamView.relation(sim, viewer_side, side)


func _enemies() -> Array:
	return TeamView.enemy_sides(sim, viewer_side) if sim != null else []


func _mates() -> Array:
	return TeamView.teammates(sim, viewer_side) if sim != null else []


func _team_ids(side: String) -> Array:
	var teams = _sim_get("teams", {})
	return (teams as Dictionary).get(side, []) if teams is Dictionary else []


func _side_of(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	return str(unit.side) if unit != null else ""


func _active_map() -> Dictionary:
	var a = _sim_get("active", {})
	return a if a is Dictionary else {}


func _active_id(side: String) -> String:
	return str(_active_map().get(side, ""))


func _partner_id(side: String) -> String:
	var p = _sim_get("partner", {})
	if p is Dictionary:
		return str((p as Dictionary).get(side, ""))
	return str(_side_state(side).get("partner_unit_id", ""))


# (own team alive, enemy team alive)
func _alive_by_relation() -> Vector2i:
	var ours := 0
	var theirs := 0
	for side in _all_sides():
		var enemy := _rel(str(side)) == "enemy"
		for uid in _team_ids(str(side)):
			var u = _units().get(str(uid))
			if u != null and u.is_alive():
				if enemy:
					theirs += 1
				else:
					ours += 1
	return Vector2i(ours, theirs)


# --- Units ---

func _units() -> Dictionary:
	var u = _sim_get("units", {})
	return u if u is Dictionary else {}


func _unit_ref(unit_id: String) -> Dictionary:
	if sim == null or unit_id == "":
		return BattleText.content_ref("", "---")
	var unit = _units().get(unit_id)
	if unit == null:
		return BattleText.content_ref("", unit_id)
	return BattleText.unit_ref(unit, _cfg())


func _ug(unit, key: String, fallback):
	if unit == null:
		return fallback
	var v = unit.get(key)
	return v if v != null else fallback


# (current stage, final stage)
func _unit_stage(unit) -> Vector2i:
	if unit == null:
		return Vector2i(1, 1)
	var st: int = maxi(1, int(_ug(unit, "evolution_stage", 1)))
	return Vector2i(st, maxi(st, int(_ug(unit, "max_evolution_stage", 1))))


# Falls back to the last unit on the field while a swap is in progress.
func _display_unit(side: String):
	if sim == null:
		return null
	var unit = sim.get_active_unit(side)
	if unit != null:
		_last_active_id[side] = str(unit.id)
		return unit
	var last_id: String = str(_last_active_id.get(side, ""))
	if last_id == "":
		return null
	return _units().get(last_id)


func _bench_units() -> Array:
	var out: Array = []
	if sim == null:
		return out
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive() and not bool(_ug(unit, "is_partner", false)):
			out.append(unit)
	return out


func _swap_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_swap_target"):
		return str(sim.get_swap_target(viewer_side))
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive():
			return str(unit.id)
	return ""


func _partner_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_partner_targets"):
		var t = sim.get_partner_targets(viewer_side)
		if t is Array and not (t as Array).is_empty():
			return str((t as Array)[0])
	return ""


func _unit_signature_move(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	if unit == null:
		return ""
	var sm = unit.get("signature_move_id")
	if sm != null and str(sm) != "":
		return str(sm)
	var cr = _cfg_section("creatures").get(str(unit.creature_id), {})
	return str((cr as Dictionary).get("signature", "")) if cr is Dictionary else ""


func _unit_charge(unit) -> float:
	var c = unit.get("signature_charge")
	return clampf(float(c), 0.0, 1.0) if c != null else 0.0


func _charging_signature_move(unit, stage: Vector2i) -> String:
	if stage.x < stage.y:
		var creature: Dictionary = _cfg_section("creatures").get(str(unit.creature_id), {})
		var evolution: Dictionary = creature.get("evolution", {})
		for form in evolution.get("stages", []):
			if int(form.get("stage", 0)) == stage.y and str(form.get("signature", "")) != "":
				return str(form["signature"])
	return _unit_signature_move(str(unit.id))


func _signature_cycle_seconds(unit) -> float:
	var sig: Dictionary = _cfg_section("cards").get("signature", {"charge_seconds": 30.0})
	var stage := int(_ug(unit, "evolution_stage", 1))
	var speed := float(_ug(unit, "speed", 0.0))
	var move: Dictionary = _cfg_section("moves").get(_unit_signature_move(str(unit.id)), {})
	var secs := BattleConfig.signature_charge_seconds(sig, _cfg_section("combat"), stage, speed, move)
	return maxf(0.1, secs)


func _auto_window() -> float:
	return float((_cfg_section("cards").get("signature", {}) as Dictionary).get("manual_priority_window", 4.0))


func _auto_unlocked(unit_id: String) -> bool:
	var st := _unit_stage(_units().get(unit_id))
	return st.y > 1 and st.x >= st.y


# Seconds until the ultimate fires by itself, -1 when not applicable. The view's clock is continuous, so prefer it.
func _auto_left(unit_id: String) -> float:
	if not _auto_unlocked(unit_id) or _active_id(viewer_side) != unit_id:
		return -1.0
	if _arena_view != null and _arena_view.has_method("get_auto_countdown"):
		return float(_arena_view.get_auto_countdown(unit_id))
	var u = _units().get(unit_id)
	return maxf(0.0, _auto_window() - float(_ug(u, "signature_ready_time", 0.0)))


# --- Clock and config ---

func _sim_elapsed() -> float:
	return float(_sim_get("elapsed", 0.0))


func _time_limit() -> float:
	return float(_cfg_section("sim").get("match_time_limit", 0.0))


func _terrain_color(id: String) -> Color:
	var c: Color = TERRAIN_COLORS.get(id, MUTED)
	return c


func _move_def(move_id: String) -> Dictionary:
	return BattleText.move_def(move_id, _cfg())


func _move_ref(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg())


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# --- Cards ---

func _side_state(side: String) -> Dictionary:
	if sim == null or not sim.has_method("get_side_state"):
		return {}
	var d = sim.get_side_state(side)
	return d if d is Dictionary else {}


func _hand() -> Array:
	if sim == null or not sim.has_method("get_hand"):
		return []
	if _frame_cache_on and _frame_cache.has("hand"):
		return _frame_cache["hand"]
	var h = sim.get_hand(viewer_side)
	var out: Array = h if h is Array else []
	if _frame_cache_on:
		_frame_cache["hand"] = out
	return out


func _can_play(card: Dictionary, target: Dictionary) -> Dictionary:
	if sim == null or str(card.get("card_id", "")) == "":
		return {"ok": false, "reason": ""}
	var r = sim.can_play_card(viewer_side, str(card["card_id"]), target)
	return r if r is Dictionary else {"ok": false, "reason": ""}


func _cost_of(card: Dictionary) -> int:
	if sim != null and sim.has_method("get_card_cost") and str(card.get("card_id", "")) != "":
		return int(sim.get_card_cost(str(card["card_id"]), viewer_side))
	var def: Dictionary = _cfg_section("cards").get(str(card.get("def_id", "")), {})
	return int(def.get("cost", 0))


# Playability is tested with a probe target: an opposing unit's position for ultimates, the default target otherwise.
func _card_info(card: Dictionary) -> Dictionary:
	var probe: Dictionary = {}
	var kind: String = str(card["kind"])
	if kind == "signature":
		var foe = sim.get_active_unit(_rival_side()) if sim != null else null
		var me = _units().get(str(card.get("unit_id", "")))
		var pt: Vector2 = Vector2(240, 288)
		if foe != null:
			pt = _vec(foe.position)
		elif me != null:
			pt = _vec(me.position)
		probe = {"point": pt}
	var check := _can_play(card, probe)
	var reason: String = str(check.get("reason", ""))
	var ok: bool = bool(check.get("ok", false))
	var status_ref: Dictionary = {}
	if kind == "signature" and _auto_unlocked(str(card.get("unit_id", ""))):
		var left := _auto_left(str(card.get("unit_id", "")))
		if left > 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto_in", {"seconds": "%.1f" % left})
		elif left == 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto")
	var short_ref := _short_ref(reason)
	if reason == "insufficient_pokeballs":
		var missing := maxi(1, _cost_of(card) - int(_side_state(viewer_side).get("pokeballs", 0)))
		short_ref = BattleText.loc_ref("battle.short.need_balls", {"count": missing})
	return {"ok": ok, "reason": reason, "short_ref": short_ref, "cost": _cost_of(card), "status_ref": status_ref}


# The core names it "<side>_swap".
func _is_fixed_swap_id(card_id: String) -> bool:
	return card_id == "%s_swap" % viewer_side


func _is_fixed_swap(card: Dictionary) -> bool:
	return str(card.get("kind", "")) == "swap" and str(card.get("card_id", "")) == "%s_swap" % viewer_side


func _has_fixed_swap(hand: Array) -> bool:
	for c in hand:
		if _is_fixed_swap(c as Dictionary):
			return true
	return false


# Without the permanent swap card and ultimates.
func _random_hand_count() -> int:
	var st := _side_state(viewer_side)
	if st.has("random_hand_count"):
		return int(st["random_hand_count"])
	var n := 0
	for c in _hand():
		var cd: Dictionary = c
		if str(cd.get("kind", "")) != "signature" and not _is_fixed_swap(cd):
			n += 1
	return n


func _swap_cooldown_left() -> float:
	var st := _side_state(viewer_side)
	return float(st.get("swap_cooldown", st.get("swap_cooldown_left", 0.0)))


func _min_partner_cooldown() -> float:
	var best := 0.0
	for uid in _team_ids(viewer_side):
		var u = _units().get(uid)
		if u == null or not u.is_alive():
			continue
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0 and (best <= 0.0 or cd < best):
			best = cd
	return best


# [{unit_id, creature_id, stage, ok, reason, next_stage?, move_id?}] from sim.card_targets.
# Without that method: swap lists living bench members, partner every non-active member, shield and evolve the active unit,
# signature its owner.
func _card_targets(card: Dictionary) -> Array:
	var cid: String = str(card.get("card_id", ""))
	var kind: String = str(card.get("kind", ""))
	var cache_key := "targets:" + cid
	if _frame_cache_on and cid != "" and _frame_cache.has(cache_key):
		return _frame_cache[cache_key]
	var out := _card_targets_uncached(card, cid, kind)
	if _frame_cache_on and cid != "":
		_frame_cache[cache_key] = out
	return out


func _card_targets_uncached(card: Dictionary, cid: String, kind: String) -> Array:
	if sim != null and cid != "" and sim.has_method("card_targets"):
		var t = sim.card_targets(viewer_side, cid)
		if t is Array:
			return t
	var units_list: Array = []
	match kind:
		"swap":
			units_list = _bench_units()
		"partner":
			for uid in _team_ids(viewer_side):
				if str(uid) == _active_id(viewer_side):
					continue
				var u = _units().get(str(uid))
				if u != null:
					units_list.append(u)
		"shield", "evolve":
			var a = sim.get_active_unit(viewer_side) if sim != null else null
			if a != null:
				units_list = [a]
		"signature":
			var o = _units().get(str(card.get("unit_id", "")))
			if o != null:
				units_list = [o]
	var out: Array = []
	for u in units_list:
		var uid: String = str(u.id)
		var check := {"ok": true, "reason": ""}
		if cid != "":
			check = _can_play(card, {"point": _vec(u.position)} if kind == "signature" else {"unit_id": uid})
		var st := _unit_stage(u)
		var e := {"unit_id": uid, "creature_id": str(u.creature_id), "stage": st.x, "ok": bool(check.get("ok", false)), "reason": str(check.get("reason", ""))}
		if kind == "evolve":
			e["next_stage"] = mini(st.x + 1, st.y)
		if kind == "signature":
			e["move_id"] = str(card.get("move_id", ""))
		out.append(e)
	return out


# Portraits on the card: bench members for swap and partner, the active unit for shield and evolve.
func _face_targets(card: Dictionary) -> Array:
	var kind: String = str(card.get("kind", ""))
	var out: Array = []
	for t in _card_targets(card):
		var e: Dictionary = t
		match kind:
			"swap", "partner":
				var u = _units().get(str(e["unit_id"]))
				if u != null and u.is_alive() and not BLOCKING_REASONS.has(str(e.get("reason", ""))):
					out.append(e)
			"shield", "evolve":
				out.append(e)
	return out


# --- Card texts ---

func _card_title_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_ref(str(card.get("def_id", "")), _cfg())


func _card_face_name_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_short_ref(str(card.get("def_id", card.get("kind", ""))), _cfg())


func _card_effect_ref(card: Dictionary) -> Dictionary:
	var cards := _cfg_section("cards")
	match str(card.get("kind", "")):
		"swap":
			if _is_fixed_swap(card):
				return BattleText.loc_ref("battle.card.effect.swap_fixed", {"cost": _cost_of(card)})
			return BattleText.loc_ref("battle.card.effect.swap")
		"shield":
			var def: Dictionary = cards.get("shield", {})
			return BattleText.loc_ref("battle.card.effect.shield", {"pct": roundi(float(def.get("damage_reduction", 0.4)) * 100.0), "seconds": roundi(float(def.get("duration", 2.0)))})
		"partner":
			var pdef: Dictionary = cards.get("partner", {})
			return BattleText.loc_ref("battle.card.effect.partner", {"seconds": roundi(float(pdef.get("duration", 5.0)))})
		"evolve":
			return BattleText.loc_ref("battle.card.effect.evolve")
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			if str(m.get("ultimate_pattern", "")) == "healing":
				return BattleText.loc_ref("battle.card.effect.signature_healing")
			if str(m.get("ultimate_pattern", "")) == "rage":
				return BattleText.loc_ref("battle.card.effect.signature_rage")
			return BattleText.loc_ref("battle.card.effect.signature_line" if str(m.get("shape", "")) == "line" else "battle.card.effect.signature_circle")
	return {}


# Partner cooldowns include the shortest time left.
func _short_ref(reason: String) -> Dictionary:
	if reason == "":
		return {}
	if reason == "partner_cooldown":
		return BattleText.loc_ref("battle.short.partner_cooldown", {"seconds": ceili(_min_partner_cooldown())})
	if reason == "swap_cooldown":
		return BattleText.loc_ref("battle.short.swap_cooldown", {"seconds": maxi(1, ceili(_swap_cooldown_left()))})
	if reason == "fainted":
		return BattleText.loc_ref("battle.chip.fainted")
	if REASONS.has(reason):
		return BattleText.loc_ref("battle.short.%s" % reason)
	return BattleText.loc_ref("battle.short.unavailable")


func _target_block_ref(card: Dictionary, unit_id: String, reason: String) -> Dictionary:
	var u = _units().get(unit_id)
	if u != null and not u.is_alive():
		return BattleText.loc_ref("battle.chip.fainted")
	if u != null and bool(_ug(u, "is_partner", false)):
		return BattleText.loc_ref("battle.chip.assisting")
	if str(card["kind"]) == "partner":
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0:
			return BattleText.loc_ref("battle.chip.cooldown", {"seconds": ceili(cd)})
	if reason == "max_stage":
		return BattleText.loc_ref("battle.chip.max")
	return _short_ref(reason)


func _target_names_ref(card: Dictionary) -> Dictionary:
	var parts: Array = []
	for t in _face_targets(card):
		var uid := str((t as Dictionary)["unit_id"])
		var name := BattleText.resolve(_unit_ref(uid))
		if str(card.get("kind", "")) == "partner":
			var effect := _partner_profile_ref(uid)
			if not effect.is_empty():
				name += " · " + BattleText.resolve(effect)
		parts.append(name)
	if parts.is_empty():
		return BattleText.loc_ref("battle.tip.no_names")
	return {"content": "", "fb": Loc.t("battle.tip.list_sep").join(PackedStringArray(parts))}


# Names the outcome of dropping on this target.
func _target_text_ref(card: Dictionary, uid: String) -> Dictionary:
	match str(card.get("kind", "")):
		"swap":
			return BattleText.loc_ref("battle.hint.swap_to", {"name": _unit_ref(uid)})
		"partner":
			var effect := _partner_profile_desc_ref(uid)
			if not effect.is_empty():
				return BattleText.loc_ref("battle.hint.partner_profile_to", {"name": _unit_ref(uid), "effect": effect})
			return BattleText.loc_ref("battle.hint.partner_to", {"name": _unit_ref(uid)})
		"evolve":
			return BattleText.loc_ref("battle.hint.evolve_to", {"from": _unit_ref(uid), "to": BattleText.next_form_ref(_units().get(uid), _cfg())})
		"shield":
			return BattleText.loc_ref("battle.hint.shield_to", {"card": BattleText.card_ref("shield", _cfg()), "name": _unit_ref(uid)})
	return {}


func _partner_profile_ref(uid: String) -> Dictionary:
	var unit = _units().get(uid)
	if unit == null:
		return {}
	var support := _cfg_section("partner_support")
	var forms: Dictionary = support.get("forms", {})
	var profile_id := str(forms.get(str(_ug(unit, "form_id", "")), ""))
	return BattleText.loc_ref("partner.%s" % profile_id) if profile_id != "" else {}


func _partner_profile_desc_ref(uid: String) -> Dictionary:
	var profile := _partner_profile_ref(uid)
	if profile.is_empty():
		return {}
	return BattleText.loc_ref(str(profile["loc"]) + ".desc")


# --- Battle report ---

func _authoritative_report() -> Dictionary:
	if not _final_report.is_empty():
		return _final_report
	var report = _sim_get("battle_report")
	return report.summary() if report != null and report.has_method("summary") else {}


# Each evolution line retains one row; guest partners get their own row. This
# reads the current snapshot, not HUD event history, so reconnects are complete.
func get_result_unit_rows(side: String = "") -> Array:
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return []
	var wanted := side if side != "" else viewer_side
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in _units():
		var u = _units()[uid]
		if str(u.side) != wanted or not counters.has(str(uid)):
			continue
		var row: Dictionary = counters[str(uid)].duplicate()
		row["unit_id"] = str(uid)
		row["name"] = BattleText.resolve(_unit_ref(str(uid)))
		row["ultimate"] = Loc.t("battle.result.hit_casts", {"hits": int(row.get("hit_casts", 0)), "casts": int(row.get("attempts", 0))}) if int(row.get("attempts", 0)) > 0 else Loc.t("battle.result.no_offensive_casts", {"casts": int(row.get("casts", 0))})
		rows.append(row)
	return rows


# Award only the viewer's team; defeat uses "team standout", never a victory
# MVP label. Draw/aborted or incomplete data cannot fabricate an award.
func get_result_awards() -> Dictionary:
	if _result_title not in ["victory", "defeat"]:
		return {}
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return {}
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in counters:
		var u = _units().get(str(uid))
		if u == null or TeamView.team_of(sim, str(u.side)) != TeamView.team_of(sim, viewer_side):
			continue
		var row: Dictionary = counters[uid].duplicate()
		row["unit_id"] = str(uid)
		rows.append(row)
	return BattleAwards.select(rows)
