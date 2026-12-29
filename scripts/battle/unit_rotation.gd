extends RefCounted

# Which units are on the field: swapping, entering, partners, evolution and the replacement of fainted units.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const PartnerSupport := preload("res://scripts/battle/partner_support.gd")

const TIME_EPSILON := 0.000001


# Empty arg: the first living benched unit after the active one in roster order. A unit id: must be a living benched
# unit of this side (a partner is not benched). Returns "" if there is none.
static func pick_swap_target(sim, side: String, arg: String) -> String:
	var roster: Array = sim.teams.get(side, [])
	var cur_id := String(sim.active.get(side, ""))
	if arg != "":
		if not sim.units.has(arg):
			return ""
		var u = sim.units[arg]
		# Only roster members may be swapped in; the guests of a decider duel are not in `teams`.
		if u.side == side and roster.has(arg) and arg != cur_id and u.state == "benched" and u.is_alive():
			return arg
		return ""
	if roster.is_empty():
		return ""
	var start := roster.find(cur_id) + 1
	for i in roster.size():
		var uid: String = roster[(start + i) % roster.size()]
		if uid == cur_id:
			continue
		var c = sim.units[uid]
		if c.state == "benched" and c.is_alive():
			return uid
	return ""


# Swaps units. The outgoing unit loses its pending signature, shield and swap-cleared statuses, and returns to the
# bench with its HP, stage and signature charge.
static func swap_in(sim, side: String, in_id: String, forced: bool) -> void:
	var out_id := String(sim.active.get(side, ""))
	var out_u = sim.units.get(out_id) if out_id != "" else null
	if out_u != null and out_u.is_alive():
		sim._cancel_unit_telegraphs(out_u, "swapped", true)
		sim._clear_shield(out_u)
		sim.clear_statuses(out_u, "swap")
		sim.identity.on_leave(sim, out_u, "swap")
		out_u.current_move_id = ""
		out_u.action_time_left = 0.0
		out_u.heal_carry = 0.0
		out_u.velocity = Vector2.ZERO
		sim.set_unit_state(out_u, "benched", "")
	if out_id != "":
		sim._unit_ai.forget(out_id)
	sim._emit("unit_swapped", {"side": side, "out_id": out_id, "in_id": in_id, "forced": forced})
	send_in(sim, side, in_id)


# The unit enters at its side's spawn point and is `entering` for enter_delay seconds: it cannot act or be hit.
static func send_in(sim, side: String, unit_id: String) -> void:
	var u = sim.units[unit_id]
	u.last_direct_hit_tick = -1
	sim.active[side] = unit_id
	sim._unit_ai.forget(unit_id)
	u.is_partner = false
	u.partner_time_left = 0.0
	u.position = _free_spawn_point(sim, u, sim.arena.clamp_unit(sim.arena.spawn_point(side), u.radius))
	sim._prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = sim._forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(sim.config.card("swap").get("enter_delay", 0.0))
	sim._emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": false})
	sim.set_unit_state(u, "entering", "")


# A partner enters beside its side's spawn point and acts on its own after `entering`, for `duration` seconds.
static func summon_partner(sim, side: String, unit_id: String, duration: float) -> void:
	var u = sim.units[unit_id]
	u.last_direct_hit_tick = -1
	sim.partner[side] = unit_id
	sim._unit_ai.forget(unit_id)
	u.is_partner = true
	u.partner_time_left = duration
	u.partner_skill_used = false
	u.partner_cooldown = 0.0
	u.position = _free_spawn_point(sim, u, sim.arena.clamp_unit(sim.arena.partner_spawn_point(side), u.radius))
	sim._prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = sim._forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(sim.config.card("swap").get("enter_delay", 0.0))
	sim._emit("partner_summoned", {"side": side, "unit_id": unit_id, "duration": duration})
	sim._emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": true})
	sim.set_unit_state(u, "entering", "")
	PartnerSupport.apply(sim, u)


# When the spawn point is occupied (a swap can happen after this tick's battle_sim._separate_units), tries nearby points: sideways,
# then back, then diagonal, in steps of the unit's own radius. Deterministic and uses no random stream. If all are
# taken, keeps the original point and lets the next tick separate the units.
static func _free_spawn_point(sim, u, base: Vector2) -> Vector2:
	if _spawn_clear(sim, u, base):
		return base
	var fwd: Vector2 = sim._forward(u.side)
	var lateral := Vector2(-fwd.y, fwd.x)
	var dirs := [lateral, -lateral, -fwd, (lateral - fwd).normalized(), (-lateral - fwd).normalized(), fwd,
		(lateral + fwd).normalized(), (-lateral + fwd).normalized()]
	for step in range(1, 7):
		for dir in dirs:
			var cand: Vector2 = sim.arena.clamp_unit(base + dir * u.radius * float(step), u.radius)
			if _spawn_clear(sim, u, cand):
				return cand
	return base


static func _spawn_clear(sim, u, pos: Vector2) -> bool:
	for o in sim.all_on_field_units():
		if o.id != u.id and o.position.distance_to(pos) < o.radius + u.radius:
			return false
	return true


# A partner leaves. timeout / battle_over: back to benched with its HP, without shield or statuses (timeout also
# starts the recall cooldown). fainted: only ends the partner role. promoted: ends the role, and the caller then makes
# it the active unit.
static func return_partner(sim, side: String, reason: String) -> void:
	var pid := String(sim.partner.get(side, ""))
	if pid == "":
		return
	var u = sim.units[pid]
	sim.partner[side] = ""
	u.is_partner = false
	u.partner_time_left = 0.0
	if reason == "fainted" or reason == "promoted":
		sim._emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
		return
	sim._cancel_unit_telegraphs(u, reason, true)
	sim._clear_shield(u)
	sim.clear_statuses(u, "swap")
	sim.identity.on_leave(sim, u, "swap")
	u.current_move_id = ""
	u.action_time_left = 0.0
	u.heal_carry = 0.0
	u.velocity = Vector2.ZERO
	if reason == "timeout":
		u.partner_cooldown = float(sim.config.card("partner").get("recall_cooldown", 0.0))
	sim._unit_ai.forget(pid)
	sim._emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
	sim.set_unit_state(u, "benched", "")


static func tick_partners(sim) -> void:
	for side in sim.sides:
		var p = sim.get_partner_unit(side)
		if p == null:
			continue
		p.partner_time_left -= sim.tick_delta
		if p.partner_time_left <= TIME_EPSILON:
			p.partner_time_left = 0.0
			return_partner(sim, side, "timeout")
	for uid in sim.units:
		var u = sim.units[uid]
		if u.partner_cooldown > 0.0 and not u.is_partner:
			var rest: float = u.partner_cooldown - sim.tick_delta
			u.partner_cooldown = rest if rest > TIME_EPSILON else 0.0


# Evolves one stage. Stats are recomputed from the base form and lost HP is kept:
# new_hp = clamp(new_max_hp - (old_max_hp - old_hp), 1, new_max_hp); living units only.
# Shield, statuses and signature cooldown carry over. Moves and body size are replaced (the position is clamped again
# because the radius may grow), and a held signature card becomes the new signature.
static func evolve_unit(sim, u) -> void:
	if u.is_final_stage() or not u.is_alive() or u.evolution_lock() > 0:
		return
	var lost: int = u.max_hp - u.hp
	var prev_key: String = u.identity_key
	sim._cancel_unit_telegraphs(u, "evolved", false)
	u.apply_stage(sim.config.creature(u.creature_id), u.evolution_stage + 1)
	u.hp = clampi(u.max_hp - lost, 1, u.max_hp)
	_announce_evolution(sim, u, u.creature_id, prev_key)


# Evolution decided outside the battle (comeback.gd): no card and no level gate, and the unit goes on with `share` of
# its new HP. Some final forms have a battle setup of their own, so the family may change too.
static func evolve_into(sim, u, family: String, stage: int, share: float) -> void:
	var prev_family: String = u.creature_id
	var prev_key: String = u.identity_key
	sim._cancel_unit_telegraphs(u, "evolved", false)
	if family != u.creature_id:
		u.change_family(family, sim.config.creature(family))
	u.apply_stage(sim.config.creature(family), stage)
	u.hp = clampi(roundi(float(u.max_hp) * share), 1, u.max_hp)
	_announce_evolution(sim, u, prev_family, prev_key)


static func _announce_evolution(sim, u, prev_family: String, prev_key: String) -> void:
	var creature: Dictionary = sim.config.creature(u.creature_id)
	if u.is_on_field():
		u.position = sim.arena.clamp_unit(u.position, u.radius)
	sim.rules.unlock_signature_card(sim, u)
	var entry: Dictionary = BattleUnit.stage_entry(creature, u.evolution_stage)
	sim._emit("evolved", {
		"side": u.side,
		"unit_id": u.id,
		"stage": u.evolution_stage,
		"max_stage": u.max_evolution_stage,
		"name_key": String(entry.get("name_key", "pokemon.%s.stage%d" % [u.creature_id, u.evolution_stage])),
		"auto_signature_unlocked": u.is_final_stage(),
		"max_hp": u.max_hp,
		"hp": u.hp,
		"visual_scale": u.visual_scale,
		"radius": u.radius,
		"role": u.role,
		"stance": u.stance,
		"move_style": u.move_style,
		"form": u.form_id,
		"identity_key": u.identity_key,
	})
	# Stance and identity follow the new form while the role stays. Counters obey keep_on_evolve, then evolve rules fire.
	sim.identity.on_evolve(sim, u, prev_family, prev_key)
	process_faints(sim)


# Faint handling. Event order within a tick: damage (already sent) -> unit_fainted -> partner_returned ->
# unit_swapped(forced). Each phase goes in `sides` order, then roster order, so simultaneous faints are deterministic.
# The result is decided at the end of step. A fainted active unit is replaced by a living benched non-partner; if only
# the partner is left, it is promoted. A side without living units has active "" while its teammate fights on.
static func process_faints(sim) -> void:
	var newly: Array = []
	for side in sim.sides:
		for uid in sim.teams.get(side, []) + sim.guests.get(side, []):
			var u = sim.units[uid]
			if u.hp <= 0 and u.is_on_field():
				newly.append(u)
	if newly.is_empty():
		return
	for u in newly:
		sim._cancel_unit_telegraphs(u, "fainted", true)
		sim._clear_shield(u)
		sim.clear_statuses(u, "faint")
		sim.identity.on_leave(sim, u, "faint")
		u.current_move_id = ""
		u.action_time_left = 0.0
		u.velocity = Vector2.ZERO
		sim._emit("unit_fainted", {"unit_id": u.id, "side": u.side})
		sim.set_unit_state(u, "fainted", "")
		sim._unit_ai.forget(u.id)
		sim.rules.remove_signature_cards(u.side, u.id)
	for side in sim.sides:
		var pid := String(sim.partner.get(side, ""))
		if pid != "" and sim.units[pid].state == "fainted":
			return_partner(sim, side, "fainted")
	for side in sim.sides:
		var aid := String(sim.active.get(side, ""))
		if aid == "" or sim.units[aid].state != "fainted":
			continue
		var chosen := String(sim.next_up.get(side, ""))
		var next_id := pick_swap_target(sim, side, chosen) if chosen != "" else ""
		if next_id == "":
			next_id = pick_swap_target(sim, side, "")
		if next_id != "":
			swap_in(sim, side, next_id, true)
		elif String(sim.partner.get(side, "")) != "" and not sim.is_guest(String(sim.partner[side])):
			var pid := String(sim.partner[side])
			return_partner(sim, side, "promoted")
			swap_in(sim, side, pid, true)
		else:
			sim.active[side] = ""
