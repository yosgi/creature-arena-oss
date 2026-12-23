extends RefCounted

# Support in a co-op decider duel: the eliminated trainer sends shields or guest partners to the survivor, paid from their
# own pokeballs (docs/coop_duel_adventure.md). State lives in sim.guests and sim.support.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const TIME_EPSILON := 0.000001


# Builds this side's guest units and support pool from match seat `guests` (at most 3 creature ids, unknown skipped).
static func setup_guests(sim, p_match: Dictionary) -> void:
	var seats: Variant = p_match.get("seats", [])
	if not seats is Array:
		return
	var pb: Dictionary = sim.config.section("resources").get("pokeballs", {})
	for seat in seats:
		if not seat is Dictionary or not sim.sides.has(String((seat as Dictionary).get("side", ""))):
			continue
		var side := String(seat["side"])
		var raw: Variant = (seat as Dictionary).get("guests", [])
		if not raw is Array or (raw as Array).is_empty():
			continue
		var ids: Array[String] = []
		for creature_id in raw:
			var cid := String(creature_id)
			if ids.size() >= 3 or sim.config.creature(cid).is_empty():
				continue
			var u := BattleUnit.new()
			u.setup("%s_g%d" % [side, ids.size()], side, 100 + ids.size(), cid, sim.config.creature(cid), sim._scale_defaults())
			u.team = sim.team_of(side)
			u.facing = sim._forward(side)
			u.position = sim.arena.clamp_unit(sim.arena.spawn_point(side), u.radius)
			sim.units[u.id] = u
			sim._prev_positions[u.id] = u.position
			ids.append(u.id)
		if not ids.is_empty():
			sim.guests[side] = ids
			sim.support[side] = {"pokeballs": int(pb.get("start", 0)), "progress": 0.0}


static func is_guest(sim, unit_id: String) -> bool:
	for side in sim.guests:
		if (sim.guests[side] as Array).has(unit_id):
			return true
	return false


static func tick_support(sim) -> void:
	var pb: Dictionary = sim.config.section("resources").get("pokeballs", {})
	var max_balls := int(pb.get("max", 0))
	var interval := float(pb.get("natural_interval", 0.0))
	for side in sim.support:
		var st: Dictionary = sim.support[side]
		if int(st["pokeballs"]) >= max_balls or interval <= 0.0:
			st["progress"] = 0.0
			continue
		st["progress"] = float(st["progress"]) + sim.tick_delta / interval
		if float(st["progress"]) >= 1.0 - TIME_EPSILON:
			st["progress"] = maxf(0.0, float(st["progress"]) - 1.0)
			st["pokeballs"] = int(st["pokeballs"]) + 1
			sim._emit("support_pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"])})


# Whether support can act now. kind is "shield" (shields this side's active unit) or "partner" (calls in a guest);
# cost and duration match the card of the same name. Returns {ok, reason}; reasons are checked in this order:
# no_support / battle_over / bad_kind / no_target / not_guest / partner_active / fainted / on_field / cooldown /
# insufficient_pokeballs
static func can_support(sim, side: String, kind: String, unit_id: String = "") -> Dictionary:
	if not sim.support.has(side):
		return {"ok": false, "reason": "no_support"}
	if sim.is_over:
		return {"ok": false, "reason": "battle_over"}
	if kind != "shield" and kind != "partner":
		return {"ok": false, "reason": "bad_kind"}
	var act = sim.get_active_unit(side)
	if act == null or not act.is_alive() or not act.is_on_field():
		return {"ok": false, "reason": "no_target"}
	if kind == "partner":
		if not (sim.guests.get(side, []) as Array).has(unit_id):
			return {"ok": false, "reason": "not_guest"}
		if String(sim.partner.get(side, "")) != "":
			return {"ok": false, "reason": "partner_active"}
		var g = sim.units[unit_id]
		if not g.is_alive():
			return {"ok": false, "reason": "fainted"}
		if g.state != "benched" or unit_id == String(sim.active.get(side, "")):
			return {"ok": false, "reason": "on_field"}
		if g.partner_cooldown > 0.0:
			return {"ok": false, "reason": "cooldown"}
	if int(sim.support[side]["pokeballs"]) < int(sim.config.card(kind).get("cost", 0)):
		return {"ok": false, "reason": "insufficient_pokeballs"}
	return {"ok": true, "reason": ""}


# Uses support. Called on the same tick by the server replay and the client, so it must be deterministic. When it
# cannot act it changes nothing and emits support_failed.
static func play_support(sim, side: String, kind: String, unit_id: String = "") -> bool:
	var check := can_support(sim, side, kind, unit_id)
	if not bool(check["ok"]):
		sim._emit("support_failed", {"side": side, "kind": kind, "unit_id": unit_id, "reason": String(check["reason"])})
		return false
	var def: Dictionary = sim.config.card(kind)
	sim.support[side]["pokeballs"] = int(sim.support[side]["pokeballs"]) - int(def.get("cost", 0))
	sim._emit("support_used", {"side": side, "kind": kind, "unit_id": unit_id, "pokeballs": int(sim.support[side]["pokeballs"])})
	if kind == "shield":
		sim.apply_shield(sim.get_active_unit(side), float(def.get("duration", 0.0)), float(def.get("damage_reduction", 0.0)))
	else:
		sim.summon_partner(side, unit_id, float(def.get("duration", 0.0)))
	return true
