extends RefCounted

# Serializes a battle for clients and restores a mirror from it, and computes the state hash that verifies local co-op lanes.
# The snapshot is a public network format: keep its keys, types and key order.
const MatchSetup := preload("res://scripts/battle/match_setup.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")


# Read-only fingerprint used to verify local co-op matches: public and hidden state that affects the result, encoded
# bit for bit, first 16 hex digits of its SHA-256. The same constructor arguments and inputs must give the same
# value on every platform.
static func state_hash(sim) -> String:
	var parts: Array = [sim.tick, sim.is_over, sim.winner, sim.terrain, sim.terrain_time_left, sim.rng.state, sim._barrel_timer]
	for side in sim.draw_rng:
		parts.append((sim.draw_rng[side] as RandomNumberGenerator).state)
	for side in sim.sides:
		var st: Dictionary = sim.get_side_state(side)
		parts.append([side, st, sim.get_hand(side), String(sim.partner.get(side, "")), sim.support.get(side, {})])
	for uid in sim.units:
		var u = sim.units[uid]
		parts.append([u.id, u.hp, u.max_hp, u.state, u.position, u.velocity, u.facing, u.target_id, u.current_move_id,
			u.action_time_left, u.action_cooldown, u.move_cooldowns, u.shield_time_left, u.signature_charge,
			u.signature_cooldown, u.evolution_stage, u.partner_time_left, u.status_view(), u.status_immune, u.identity_state])
	for p in sim.projectiles:
		parts.append([p["id"], p["position"], p["velocity"], p["travel_left"], p.get("weight", 1),
			p.get("age", 0.0), p.get("bounces", 0), p.get("damage_scale", 1.0), p["owner_id"], p.get("deflected", false)])
		if p.has("pierced_units"):
			parts.append(p["pierced_units"])
		if p.has("crosswind_fields"):
			parts.append(p["crosswind_fields"])
		if p.has("chime_beat"):
			parts.append(p["chime_beat"])
		if p.has("return_pass"):
			parts.append(p["return_pass"])
	parts.append([sim.telegraphs, sim.barrels, sim.bubble_bursts, sim.ultimate_effects, sim.field_zones, sim.battle_clashes])
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(parts))
	return ctx.finish().hex_encode().substr(0, 16)


# Contains only JSON types and Vector2. `hand` holds viewer_side's cards only (empty for "" or an unknown side; the
# standing swap card comes first), and viewer_side tells load_snapshot whose hand it is.
# units.*.statuses is {status_id: {time_left, stacks}}; immunities maps immune tag -> seconds left.
static func snapshot(sim, viewer_side: String) -> Dictionary:
	var us := {}
	for uid in sim.units:
		var u = sim.units[uid]
		us[uid] = {
			"id": u.id,
			"side": u.side,
			"team": u.team,
			"slot": u.slot,
			"creature_id": u.creature_id,
			"hp": u.hp,
			"max_hp": u.max_hp,
			"position": u.position,
			"facing": u.facing,
			"velocity": u.velocity,
			"state": u.state,
			"target_id": u.target_id,
			"current_move_id": u.current_move_id,
			"action_time_left": u.action_time_left,
			"action_cooldown": u.action_cooldown,
			"last_direct_hit_tick": u.last_direct_hit_tick,
			"move_cooldowns": u.move_cooldowns.duplicate(),
			"shield_time_left": u.shield_time_left,
			"shield_move_id": u.shield_move_id,
			"shield_reduction": u.shield_reduction if u.has_shield() else 0.0,
			"signature_charge": u.signature_charge,
			"signature_cooldown": u.signature_cooldown,
			"role": u.role,
			"evolution_stage": u.evolution_stage,
			"max_evolution_stage": u.max_evolution_stage,
			"is_partner": u.is_partner,
			"partner_time_left": u.partner_time_left,
			"partner_skill_used": u.partner_skill_used,
			"partner_cooldown": u.partner_cooldown,
			"statuses": u.status_view(),
			"immunities": u.status_immune.duplicate(),
			"signature_ready_time": u.signature_ready_time,
			"visual_scale": u.visual_scale,
			"radius": u.radius,
			# Role, stance, movement style, form and identity runtime state.
			"stance": u.stance,
			"move_style": u.move_style,
			"form": u.form_id,
			"identity_key": u.identity_key,
			"identity_state": u.identity_state.duplicate(true),
		}
		# Written only when a multiplier differs from 1, so default snapshots stay byte-identical. hp / max_hp are already
		# final values.
		if u.has_stat_bonus():
			us[uid]["stat_mult"] = u.stat_bonus_view()
	var teams_out := {}
	for side in sim.teams:
		var roster: Array = []
		for uid in sim.teams[side]:
			roster.append(String(uid))
		teams_out[side] = roster
	var projs: Array = []
	for p in sim.projectiles:
		projs.append({
			"id": String(p["id"]),
			"move_id": String(p["move_id"]),
			"owner_id": String(p["owner_id"]),
			"side": String(p["side"]),
			"position": p["position"],
			"velocity": p["velocity"],
			"travel_left": float(p["travel_left"]),
			# Lets hits resolve the same after a reconnect (partner multiplier, intended target).
			"target_id": String(p.get("target_id", "")),
			"partner": bool(p.get("partner", false)),
			"damage_scale": float(p.get("damage_scale", 1.0)),
			"hit_radius": float(p.get("hit_radius", 0.0)),
			"split_child": bool(p.get("split_child", false)),
			"split_center": bool(p.get("split_center", false)),
			"signature_cast_id": String(p.get("signature_cast_id", "")),
			"pattern": String(p.get("pattern", "")),
			"form": String(p.get("form", "")),
			"shape": String(p.get("shape", "")),
			"hold_seconds": float(p.get("hold_seconds", 0.14 if p.get("pattern") == "fox_fire" else 0.0)),
			"followup_style": String(p.get("followup_style", "")),
			"age": float(p.get("age", 0.0)),
			"weight": int(p.get("weight", 1)),
			"bounces": int(p.get("bounces", 0)),
			"deflected": bool(p.get("deflected", false)),
			"scatter_id": String(p.get("scatter_id", "")),
			"reflect_count": int(p.get("reflect_count", int(bool(p.get("deflected", false))))),
			"return_origin": p.get("return_origin", Vector2.ZERO),
		})
		if p.has("pierced_units"):
			projs.back()["pierced_units"] = p["pierced_units"].duplicate()
		if p.has("crosswind_fields"):
			projs.back()["crosswind_fields"] = p["crosswind_fields"].duplicate()
		if p.has("chime_beat"):
			projs.back()["chime_beat"] = p["chime_beat"]
		if p.has("return_pass"):
			projs.back()["return_pass"] = p["return_pass"]
	var teles: Array = []
	for t in sim.telegraphs:
		teles.append((t as Dictionary).duplicate())
	var bars: Array = []
	for b in sim.barrels:
		bars.append((b as Dictionary).duplicate())
	var sides_out := {}
	for side in sim.sides:
		sides_out[side] = sim.get_side_state(side)
	var viewer := viewer_side if sim.sides.has(viewer_side) else ""
	var order: Array = []
	for side in sim.sides:
		order.append(side)
	var out := {
		"mode": sim.mode,
		"side_order": order,
		"side_teams": sim.side_teams.duplicate(),
		"tick": sim.tick,
		"elapsed": sim.elapsed,
		"terrain": sim.terrain,
		"terrain_time_left": sim.terrain_time_left,
		"is_over": sim.is_over,
		"winner": sim.winner,
		"winner_team": sim.winner_team,
		"end_reason": sim.end_reason,
		"battle_report": sim.battle_report.snapshot(),
		"teams": teams_out,
		"active": sim.active.duplicate(),
		"partner": sim.partner.duplicate(),
		"guests": sim.guests.duplicate(true),
		"support": sim.support.duplicate(true),
		"units": us,
		"projectiles": projs,
		"scatter_hits": sim._scatter_hits.duplicate(true),
		"next_projectile_id": sim._next_projectile_id,
		"next_telegraph_id": sim._next_telegraph_id,
		"bubble_bursts": sim.bubble_bursts.duplicate(true),
		"telegraphs": teles,
		"barrels": bars,
		"zones": sim.identity.zones_view(sim),
		"ultimate_effects": sim.ultimate_effects.duplicate(true),
		"battle_clashes": sim.battle_clashes.duplicate(true),
		"field_zones": sim.field_zones.duplicate(true),
		"zones_next_id": sim.identity.next_zone_id,
		"sides": sides_out,
		"hand": sim.rules.get_hand(viewer) if viewer != "" else [],
		"viewer_side": viewer,
		"partner_cards": sim.partner_cards_enabled,
	}
	# Only story battles carry this field; other snapshots stay byte-identical.
	if sim.story != null:
		out["story"] = sim.story.view(sim)
	if sim.gym != null:
		out["gym"] = sim.gym.view(sim)
	return out


# Client mirror: overwrites the state from a snapshot without advancing, and drops events created during construction.
# JSON turns integers into floats, so every value is converted here. Stage-dependent stats and moves are rebuilt from
# the config. Seats follow the snapshot, so a mirror built as 1v1 can load a 2v2 match; snapshots without seats are 1v1.
static func load_snapshot(sim, snap: Dictionary) -> void:
	# Must precede the seats: dealing standing cards to a new seat depends on it.
	sim.partner_cards_enabled = bool(snap.get("partner_cards", true))
	_load_seats(sim, snap)
	sim.tick = int(snap.get("tick", 0))
	sim.elapsed = float(snap.get("elapsed", 0.0))
	sim.terrain = String(snap.get("terrain", "neutral"))
	sim.terrain_time_left = float(snap.get("terrain_time_left", 0.0))
	sim.is_over = bool(snap.get("is_over", false))
	sim.winner = String(snap.get("winner", ""))
	sim.end_reason = String(snap.get("end_reason", ""))
	sim.story_view = snap["story"] if snap.get("story") is Dictionary else {}
	sim.gym_view = snap["gym"] if snap.get("gym") is Dictionary else {}
	sim.winner_team = String(snap.get("winner_team", ""))
	if sim.winner_team == "" and sim.winner != "":
		sim.winner_team = sim.winner if sim.winner == "draw" or MatchSetup.TEAM_IDS.has(sim.winner) else sim.team_of(sim.winner)
	var teams_snap: Dictionary = snap.get("teams", {}) if snap.get("teams", {}) is Dictionary else {}
	sim.teams = {}
	for side in sim.sides:
		var roster: Array[String] = []
		var ids: Variant = teams_snap.get(side, [])
		if ids is Array:
			for uid in ids:
				roster.append(String(uid))
		sim.teams[side] = roster
	var active_snap: Dictionary = snap.get("active", {}) if snap.get("active", {}) is Dictionary else {}
	var partner_snap: Dictionary = snap.get("partner", {}) if snap.get("partner", {}) is Dictionary else {}
	sim.active = {}
	sim.partner = {}
	for side in sim.sides:
		sim.active[side] = String(active_snap.get(side, ""))
		sim.partner[side] = String(partner_snap.get(side, ""))
	sim.guests = {}
	sim.support = {}
	var guests_snap: Dictionary = snap.get("guests", {}) if snap.get("guests", {}) is Dictionary else {}
	var support_snap: Dictionary = snap.get("support", {}) if snap.get("support", {}) is Dictionary else {}
	for side in sim.sides:
		if guests_snap.get(side, null) is Array:
			var ids: Array[String] = []
			for gid in guests_snap[side]:
				ids.append(String(gid))
			sim.guests[side] = ids
		if support_snap.get(side, null) is Dictionary:
			var sp: Dictionary = support_snap[side]
			sim.support[side] = {"pokeballs": int(sp.get("pokeballs", 0)), "progress": float(sp.get("progress", 0.0))}
	var units_snap: Dictionary = snap.get("units", {}) if snap.get("units", {}) is Dictionary else {}
	var shield_cut: float = float(sim.config.card("shield").get("damage_reduction", 0.0))
	for uid in sim.units.keys():
		if not units_snap.has(uid):
			sim.units.erase(uid)
			sim._prev_positions.erase(uid)
			sim._unit_ai.forget(uid)
	for key in units_snap:
		var uid := String(key)
		var d: Dictionary = units_snap[key]
		var u = sim.units.get(uid)
		var cid := String(d.get("creature_id", ""))
		if u == null or u.creature_id != cid:
			u = BattleUnit.new()
			u.setup(uid, String(d.get("side", "")), int(d.get("slot", 0)), cid, sim.config.creature(cid), sim._scale_defaults())
			sim.units[uid] = u
		u.side = String(d.get("side", u.side))
		u.team = String(d.get("team", sim.team_of(u.side)))
		u.slot = int(d.get("slot", u.slot))
		# Restore the seat bonus (attack and defense follow from it), or reset it when absent.
		var sm_snap: Dictionary = d.get("stat_mult", {}) if d.get("stat_mult", {}) is Dictionary else {}
		u.bonus_hp_mult = clampf(float(sm_snap.get("hp", 1.0)), MatchSetup.SEAT_STAT_MULT_MIN, MatchSetup.SEAT_STAT_MULT_MAX)
		u.bonus_attack_mult = clampf(float(sm_snap.get("attack", 1.0)), MatchSetup.SEAT_STAT_MULT_MIN, MatchSetup.SEAT_STAT_MULT_MAX)
		u.bonus_defense_mult = clampf(float(sm_snap.get("defense", 1.0)), MatchSetup.SEAT_STAT_MULT_MIN, MatchSetup.SEAT_STAT_MULT_MAX)
		u.apply_stage(sim.config.creature(cid), int(d.get("evolution_stage", 1)))
		u.max_evolution_stage = int(d.get("max_evolution_stage", u.max_evolution_stage))
		if d.has("radius"):
			u.radius = float(d["radius"])
		if d.has("visual_scale"):
			u.visual_scale = float(d["visual_scale"])
		u.role = String(d.get("role", u.role))
		u.stance = String(d.get("stance", u.stance))
		u.move_style = String(d.get("move_style", u.move_style))
		u.identity_state = IdentityRules.normalize_state(d.get("identity_state", {}))
		u.hp = int(d.get("hp", u.hp))
		u.max_hp = int(d.get("max_hp", u.max_hp))
		u.position = vec(d.get("position"))
		u.facing = vec(d.get("facing"))
		u.velocity = vec(d.get("velocity"))
		u.state = String(d.get("state", u.state))
		u.target_id = String(d.get("target_id", ""))
		u.current_move_id = String(d.get("current_move_id", ""))
		u.action_time_left = float(d.get("action_time_left", 0.0))
		u.action_cooldown = maxf(0.0, float(d.get("action_cooldown", 0.0)))
		u.last_direct_hit_tick = clampi(int(d.get("last_direct_hit_tick", -1)), -1, sim.tick)
		var move_cds: Variant = d.get("move_cooldowns", {})
		if move_cds is Dictionary:
			for move_id in u.move_ids:
				u.move_cooldowns[move_id] = maxf(0.0, float((move_cds as Dictionary).get(move_id, 0.0)))
		u.shield_time_left = float(d.get("shield_time_left", 0.0))
		u.shield_move_id = String(d.get("shield_move_id", "")) if u.has_shield() else ""
		# Actual reduction, since guard and identity shields differ from the shield card; older snapshots imply the card's.
		u.shield_reduction = (float(d.get("shield_reduction", shield_cut)) if u.shield_time_left > 0.0 else 0.0)
		u.signature_charge = float(d.get("signature_charge", 0.0))
		u.signature_cooldown = float(d.get("signature_cooldown", 0.0))
		u.is_partner = bool(d.get("is_partner", false))
		u.partner_time_left = float(d.get("partner_time_left", 0.0))
		u.partner_skill_used = bool(d.get("partner_skill_used", false))
		u.partner_cooldown = float(d.get("partner_cooldown", 0.0))
		u.signature_ready_time = float(d.get("signature_ready_time", 0.0))
		u.statuses.clear()
		u.status_sources.clear()
		u.status_carry.clear()
		u.status_stacks.clear()
		u.status_immune.clear()
		u.control_stop_left = 0.0
		var st_snap: Variant = d.get("statuses", {})
		if st_snap is Dictionary:
			for sid in st_snap:
				var sv: Variant = (st_snap as Dictionary)[sid]
				# {time_left, stacks}; older snapshots hold the remaining seconds.
				if sv is Dictionary:
					u.statuses[String(sid)] = float((sv as Dictionary).get("time_left", 0.0))
					u.status_stacks[String(sid)] = maxi(1, int((sv as Dictionary).get("stacks", 1)))
					# `source` is the move id, which views use to restore per-move effects. source_id is "" in older snapshots.
					# by_partner is present only when true and keeps the partner multiplier on lasting effects.
					u.status_sources[String(sid)] = {"source_id": String((sv as Dictionary).get("source_id", "")), "move_id": String((sv as Dictionary).get("source", "")),
						"by_partner": bool((sv as Dictionary).get("by_partner", false))}
				else:
					u.statuses[String(sid)] = float(sv)
					u.status_stacks[String(sid)] = 1
		var im_snap: Variant = d.get("immunities", {})
		if im_snap is Dictionary:
			for tag in im_snap:
				u.status_immune[String(tag)] = float((im_snap as Dictionary)[tag])
		sim._prev_positions[uid] = u.position
	sim.projectiles = []
	sim._scatter_hits = Dictionary(snap.get("scatter_hits", {})).duplicate(true)
	sim._next_projectile_id = int(snap.get("next_projectile_id", 1))
	sim._next_telegraph_id = int(snap.get("next_telegraph_id", 1))
	sim.bubble_bursts = []
	for item in snap.get("bubble_bursts", []):
		if item is Dictionary:
			var burst: Dictionary = item
			sim.bubble_bursts.append({"owner_id": String(burst.get("owner_id", "")), "move_id": String(burst.get("move_id", "")),
				"target_id": String(burst.get("target_id", "")), "target_unit": bool(burst.get("target_unit", true)),
				"aim": vec(burst.get("aim")), "shot": int(burst.get("shot", 0)), "form": String(burst.get("form", "")), "scatter_id": String(burst.get("scatter_id", "")),
				"count": int(burst.get("count", 4)), "interval": float(burst.get("interval", 0.24)),
				"time_left": float(burst.get("time_left", 0.0))})
	for item in snap.get("projectiles", []):
		var p: Dictionary = item
		sim._next_projectile_id = maxi(sim._next_projectile_id, String(p.get("id", "")).get_slice("_", 1).to_int() + 1)
		sim.projectiles.append({
			"id": String(p.get("id", "")),
			"move_id": String(p.get("move_id", "")),
			"owner_id": String(p.get("owner_id", "")),
			"side": String(p.get("side", "")),
			"position": vec(p.get("position")),
			"velocity": vec(p.get("velocity")),
			"travel_left": float(p.get("travel_left", 0.0)),
			"target_id": String(p.get("target_id", "")),
			"ended": false,
			"partner": bool(p.get("partner", false)),
			"damage_scale": float(p.get("damage_scale", 1.0)),
			"hit_radius": float(p.get("hit_radius", 0.0)),
			"split_child": bool(p.get("split_child", false)),
			"split_center": bool(p.get("split_center", false)),
			"signature_cast_id": String(p.get("signature_cast_id", "")),
			"pattern": String(p.get("pattern", "")),
			"form": String(p.get("form", "")),
			"shape": String(p.get("shape", "")),
			"hold_seconds": float(p.get("hold_seconds", 0.14 if p.get("pattern") == "fox_fire" else 0.0)),
			"followup_style": String(p.get("followup_style", "")),
			"age": float(p.get("age", 0.0)),
			"weight": int(p.get("weight", 1)),
			"bounces": int(p.get("bounces", 0)),
			"deflected": bool(p.get("deflected", false)),
			"scatter_id": String(p.get("scatter_id", "")),
			"reflect_count": int(p.get("reflect_count", int(bool(p.get("deflected", false))))),
			"return_origin": vec(p.get("return_origin")),
		})
		if p.get("pierced_units") is Dictionary:
			sim.projectiles.back()["pierced_units"] = p["pierced_units"].duplicate()
		if p.get("crosswind_fields") is Array:
			sim.projectiles.back()["crosswind_fields"] = p["crosswind_fields"].duplicate()
		if p.has("chime_beat"):
			sim.projectiles.back()["chime_beat"] = int(p["chime_beat"])
		if p.has("return_pass"):
			sim.projectiles.back()["return_pass"] = bool(p["return_pass"])
	sim.telegraphs = []
	for item in snap.get("telegraphs", []):
		var t: Dictionary = item
		var restored := {
			"id": String(t.get("id", "")),
			"unit_id": String(t.get("unit_id", "")),
			"side": String(t.get("side", "")),
			"move_id": String(t.get("move_id", "")),
			"shape": String(t.get("shape", "circle")),
			"center": vec(t.get("center")),
			"origin": vec(t.get("origin")),
			"direction": vec(t.get("direction")),
			"radius": float(t.get("radius", 0.0)),
			"length": float(t.get("length", 0.0)),
			"width": float(t.get("width", 0.0)),
			"time_left": float(t.get("time_left", 0.0)),
			"windup": float(t.get("windup", 0.0)),
		}
		if t.has("pattern"):
			restored["pattern"] = String(t["pattern"])
			restored["form"] = String(t.get("form", ""))
			restored["partner"] = bool(t.get("partner", false))
			restored["half_angle"] = float(t.get("half_angle", 0.0))
		if t.has("beat"):
			restored["beat"] = int(t["beat"])
		if t.has("spore_pop"):
			restored["spore_pop"] = bool(t["spore_pop"])
		if t.has("lob_spacing"):
			restored["lob_spacing"] = float(t["lob_spacing"])
			restored["lob_bounds"] = sim.arena.size
		sim.telegraphs.append(restored)
		sim._next_telegraph_id = maxi(sim._next_telegraph_id, String(restored["id"]).get_slice("_", 1).to_int() + 1)
	sim.barrels = []
	for item in snap.get("barrels", []):
		var b: Dictionary = item
		sim.barrels.append({
			"id": String(b.get("id", "")),
			"position": vec(b.get("position")),
			"hp": int(b.get("hp", 0)),
			"max_hp": int(b.get("max_hp", 0)),
			"state": String(b.get("state", "warning")),
			"time_left": float(b.get("time_left", 0.0)),
		})
	sim.identity.load_zones(sim, snap.get("zones", []), int(snap.get("zones_next_id", 1)))
	sim.ultimate_effects = UltimatePatterns.restore_effects(snap.get("ultimate_effects", []))
	var pending_clashes: Variant = snap.get("battle_clashes", [])
	sim.battle_clashes = pending_clashes.duplicate(true) if pending_clashes is Array else []
	sim.field_zones = MoveFields.restore_fields(snap.get("field_zones", []))
	sim.identity.reset_positions(sim)
	var hand_snap: Array = snap.get("hand", []) if snap.get("hand", []) is Array else []
	var viewer := String(snap.get("viewer_side", ""))
	if viewer == "" and not hand_snap.is_empty():
		# Without viewer_side, infer it from the card instance id "<side>_c<n>".
		var first_id := String((hand_snap[0] as Dictionary).get("card_id", ""))
		for side in sim.sides:
			if first_id.begins_with(side + "_"):
				viewer = side
	if not sim.sides.has(viewer):
		viewer = ""
	var sides_snap: Dictionary = snap.get("sides", {}) if snap.get("sides", {}) is Dictionary else {}
	sim.battle_report.restore(snap.get("battle_report"), sim.units, sim.sides)
	sim.rules.load_snapshot(sim, sides_snap, viewer, hand_snap)
	sim._events = []
	sim._accumulator = 0.0


# Rebuilds the seats from a snapshot: mode, sides, side_teams and every per-side dictionary, removing keys of seats that
# no longer exist. A mirror never advances, so tactics AI is always turned off for all sides.
static func _load_seats(sim, snap: Dictionary) -> void:
	var new_mode := String(snap.get("mode", "1v1"))
	if not MatchSetup.MODES.has(new_mode):
		new_mode = "1v1"
	var new_sides: Array[String] = []
	var order: Variant = snap.get("side_order", [])
	if order is Array and not (order as Array).is_empty():
		for s in order:
			new_sides.append(String(s))
	else:
		new_sides = sim.canonical_sides(new_mode)
	var st_snap: Dictionary = snap.get("side_teams", {}) if snap.get("side_teams", {}) is Dictionary else {}
	var new_teams := {}
	for s in new_sides:
		new_teams[s] = String(st_snap.get(s, sim.canonical_team(s)))
	sim.mode = new_mode
	sim.side_teams = new_teams
	if new_sides != sim.sides:
		sim.sides = new_sides
		for d in [sim.draw_rng, sim._tactics, sim._tactics_enabled, sim._tactics_profile, sim.arena.flipped_sides]:
			for s in (d as Dictionary).keys():
				if not sim.sides.has(String(s)):
					(d as Dictionary).erase(s)
		for s in sim.sides:
			sim.arena.set_side_flipped(s, sim.team_of(s) == "B")
			if not sim.draw_rng.has(s):
				# A mirror never draws; this only keeps the per-side dictionary complete.
				var r := RandomNumberGenerator.new()
				r.seed = sim.derive_seed(0, "draw:" + s)
				sim.draw_rng[s] = r
			if not sim._tactics.has(s):
				sim._tactics[s] = TacticsAI.new(s)
				sim._tactics_profile[s] = "default"
		sim.rules.ensure_sides(sim)
	for s in sim.sides:
		sim._tactics_enabled[s] = false


static func vec(v: Variant) -> Vector2:
	match typeof(v):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return Vector2(v)
		TYPE_ARRAY:
			var a: Array = v
			if a.size() >= 2:
				return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO
