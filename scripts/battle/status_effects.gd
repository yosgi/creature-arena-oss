extends RefCounted

# Statuses and the stats they change: applying, removing and ticking statuses, control and immunity windows, stat
# stages, crit chance and movement speed. State lives in BattleUnit; every function takes the BattleSim it works on.
#
# Status definition (config.statuses.<id>):
#   stat (attack / defense / speed / crit_stage) + mult (per stack) or stage_delta (stat stages per stack),
#   duration (used when the move gives none), max_stacks (default 1),
#   refresh (refresh_duration by default | add_stack | ignore), clear_on (default ["swap", "faint"]; faint always clears),
#   control (paralysis | sleep | stun), priority (which control wins, as only one can be active),
#   dot_pct / heal_pct (fraction of max HP per second, per stack), protect (blocks direct damage and enemy statuses),
#   immune_tag + immune_duration (immunity window after it ends, is woken or is replaced), crit_immune, taunt,
#   immune_types (units with one of these types cannot receive it, e.g. leech seed on grass).
# The older keys attack_mult / defense_mult / speed_mult / damage_taken_mult / heal_pct_per_second /
# damage_pct_per_second still work.
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")
const SignatureMoves := preload("res://scripts/battle/signature_moves.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const TIME_EPSILON := 0.000001

# Older status definitions put the multiplier under these keys; the newer form uses `stat` + `mult`.
const LEGACY_STAT_KEYS := {"attack": "attack_mult", "defense": "defense_mult", "speed": "speed_mult"}
# When a status is cleared by default: on swap (including a partner leaving) and on faint.
const DEFAULT_CLEAR_ON := ["swap", "faint"]


# key is attack_mult / defense_mult / speed_mult / damage_taken_mult.
static func status_mult(sim, u, key: String) -> float:
	match key:
		"attack_mult":
			return stat_mult(sim, u, "attack")
		"defense_mult":
			return stat_mult(sim, u, "defense")
		"speed_mult":
			return stat_mult(sim, u, "speed")
	var m := 1.0
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON:
			var def: Dictionary = sim.config.status_def(String(sid))
			if def.has(key):
				m *= pow(float(def[key]), u.stacks_of(String(sid)))
	return m


# Combined status multiplier of attack / defense / speed: older keys x mult^stacks x stat stages (sum clamped to
# +-stat_stage_max).
static func stat_mult(sim, u, stat: String) -> float:
	var m := 1.0
	var stage := 0
	var legacy: String = String(LEGACY_STAT_KEYS.get(stat, ""))
	for sid in u.statuses:
		if float(u.statuses[sid]) <= TIME_EPSILON:
			continue
		var def: Dictionary = sim.config.status_def(String(sid))
		var n: int = u.stacks_of(String(sid))
		if legacy != "" and def.has(legacy):
			m *= pow(float(def[legacy]), n)
		if String(def.get("stat", "")) == stat:
			if def.has("mult"):
				m *= pow(float(def["mult"]), n)
			stage += int(def.get("stage_delta", 0)) * n
	if stage != 0:
		m *= stage_multiplier(sim, stat, stage)
	return m


# Stat stage -> multiplier: +n gives 1 + step x n, -n gives 1 / (1 + step x n); step is per stat.
static func stage_multiplier(sim, stat: String, stage: int) -> float:
	var cap := maxi(0, sim.config.get_int("combat", "stat_stage_max", 6))
	var st := clampi(stage, -cap, cap)
	var steps: Variant = sim.config.section("combat").get("stat_stage_step", 0.5)
	var step := 0.5
	if steps is Dictionary:
		step = float((steps as Dictionary).get(stat, 0.5))
	elif typeof(steps) == TYPE_FLOAT or typeof(steps) == TYPE_INT:
		step = float(steps)
	if st >= 0:
		return 1.0 + step * float(st)
	return 1.0 / (1.0 + step * float(-st))


static func effective_attack(sim, u) -> float:
	return float(u.attack) * stat_mult(sim, u, "attack")


static func effective_defense(sim, u) -> float:
	return maxf(0.01, float(u.defense) * stat_mult(sim, u, "defense"))


# Movement speed: base x status x terrain.
static func effective_speed(sim, u) -> float:
	return u.speed * sim.config.get_float("sim", "movement_speed_multiplier", 1.0) * stat_mult(sim, u, "speed") * sim.terrain_speed_multiplier() * UltimatePatterns.speed_mult(sim, u)


static func is_taunting(sim, u) -> bool:
	return _has_flag(sim, u, "taunt")


# Under a protect status: immune to direct damage and new enemy statuses.
static func is_protected(sim, u) -> bool:
	return _has_flag(sim, u, "protect")


static func crit_immune(sim, u) -> bool:
	return _has_flag(sim, u, "crit_immune")


static func _has_flag(sim, u, key: String) -> bool:
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON and bool(sim.config.status_def(String(sid)).get(key, false)):
			return true
	return false


# Id of the current control status (at most one at a time), or "".
static func control_status(sim, u) -> String:
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON and String(sim.config.status_def(String(sid)).get("control", "")) != "":
			return String(sid)
	return ""


static func control_kind(sim, u) -> String:
	var sid := control_status(sim, u)
	return "" if sid == "" else String(sim.config.status_def(sid).get("control", ""))


# Cannot act: asleep, stunned or in a paralysis stop. A signature that is already channelling is not affected.
static func is_incapacitated(sim, u) -> bool:
	var k := control_kind(sim, u)
	return k == "sleep" or k == "stun" or u.control_stop_left > TIME_EPSILON


# Sum of crit_stage stage_delta x stacks over all statuses, not clamped.
static func crit_stage(sim, u) -> int:
	var stage := 0
	for sid in u.statuses:
		if float(u.statuses[sid]) <= TIME_EPSILON:
			continue
		var def: Dictionary = sim.config.status_def(String(sid))
		if String(def.get("stat", "")) == "crit_stage":
			stage += int(def.get("stage_delta", 0)) * u.stacks_of(String(sid))
	return stage


# Crit chance of this hit: combat.crit.stage_rates[stage], where stage = attacker's crit stage + the move's
# crit_stage, clamped to 0..max_stage. Zero against crit-immune targets, and always zero without combat.crit, in which
# case no random number is consumed.
static func crit_rate(sim, attacker, target, move_id: String) -> float:
	var crit: Dictionary = sim.config.section("combat").get("crit", {}) if sim.config.section("combat").get("crit", {}) is Dictionary else {}
	if crit.is_empty() or attacker == null:
		return 0.0
	if target != null and crit_immune(sim, target):
		return 0.0
	var max_stage := maxi(0, int(crit.get("max_stage", 3)))
	var stage := clampi(crit_stage(sim, attacker) + int(sim.config.move(move_id).get("crit_stage", 0)), 0, max_stage)
	var rates: Variant = crit.get("stage_rates", [])
	if rates is Array and not (rates as Array).is_empty():
		return clampf(float((rates as Array)[mini(stage, (rates as Array).size() - 1)]), 0.0, 1.0)
	return clampf(float(crit.get("base_rate", 0.0)), 0.0, 1.0)


# Type immunity, or mist protection, which only blocks new negative stat stages.
static func status_application_immune(sim, u, status_id: String) -> bool:
	if u == null:
		return false
	var def: Dictionary = sim.config.status_def(status_id)
	if u.has_status("mist_ward") and int(def.get("stage_delta", 0)) < 0:
		return true
	# A malformed (non-array) value counts as no immunity rather than failing mid-battle.
	var raw: Variant = def.get("immune_types", [])
	if not raw is Array:
		return false
	var types: Array = raw
	return types.has(u.type) or (u.secondary_type != "" and types.has(u.secondary_type))


# Applies a status and returns whether it took effect. duration <= 0 uses the definition's duration; control
# statuses are capped at combat.control_max_duration.
# Rejected when: undefined; the unit is type-immune (moves also emit status_no_effect); the unit has fainted; it is in
# the immunity window of the same immune_tag; it is protected and the source is an enemy; another control of equal or
# higher priority is active; or refresh=ignore and it already has the status.
# refresh_duration resets the time and keeps stacks (status_applied); add_stack adds one up to the cap, then only
# refreshes the time (status_stacks_changed when the count changes). Sleep and stun interrupt a windup but not a
# signature that is already channelling.
static func apply_status(sim, u, status_id: String, duration: float, source_id: String, move_id: String = "") -> bool:
	if u == null or not u.is_alive() or status_id == "":
		return false
	var def: Dictionary = sim.config.status_def(status_id)
	if def.is_empty():
		return false
	if status_application_immune(sim, u, status_id):
		# Announce "no effect" only when the status is the move's main effect. Side effects of damaging moves,
		# ultimate pulses, identity pseudo-moves (kind identity, including area pulses) and applications without a move_id
		# stay silent, otherwise every hit would spam the message. This check comes before protection, so a protected but
		# immune target still reports it. The AI also skips immune targets (unit_ai._status_useful).
		if _status_is_main_effect(sim, move_id):
			sim._emit("status_no_effect", {"unit_id": u.id, "side": u.side, "status": status_id, "source_id": source_id, "move_id": move_id})
		return false
	var dur := duration if duration > TIME_EPSILON else float(def.get("duration", 0.0))
	dur *= UltimatePatterns.status_duration_mult(sim, u, status_id)
	if dur <= TIME_EPSILON:
		return false
	var control := String(def.get("control", ""))
	if control != "":
		dur = minf(dur, maxf(0.1, sim.config.get_float("combat", "control_max_duration", 4.0)))
	# Untargetable statuses are capped by the identity limit untargetable_max.
	if bool(def.get("untargetable", false)):
		dur = minf(dur, sim.identity.lim(sim, "untargetable_max"))
	var src = sim.units.get(source_id)
	if src != null and not sim.same_team(src.side, u.side) and is_protected(sim, u):
		return false
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and float(u.status_immune.get(tag, 0.0)) > TIME_EPSILON:
		return false
	if control != "":
		var cur := control_status(sim, u)
		if cur != "" and cur != status_id:
			if int(sim.config.status_def(cur).get("priority", 0)) >= int(def.get("priority", 0)):
				return false
			remove_status(sim, u, cur, "replaced")
	var max_stacks := maxi(1, int(def.get("max_stacks", 1)))
	var refresh := String(def.get("refresh", "refresh_duration"))
	if u.has_status(status_id):
		var n: int = u.stacks_of(status_id)
		# Never extend an active control status; alternating hits could otherwise lock a unit forever and bypass
		# control_max_duration and the immunity window.
		if refresh == "ignore" or control != "":
			return false
		# A refresh may lengthen the time but never shorten it.
		u.statuses[status_id] = maxf(dur, float(u.statuses[status_id]))
		u.status_sources[status_id] = _status_source(src, source_id, move_id)
		if refresh == "add_stack" and n < max_stacks:
			u.status_stacks[status_id] = n + 1
			sim._emit("status_stacks_changed", {"unit_id": u.id, "side": u.side, "status": status_id, "stacks": n + 1,
				"duration": float(u.statuses[status_id]), "source_id": source_id, "move_id": move_id})
			sim.identity.on_status_applied(sim, src, u, status_id, move_id)
			return true
		sim._emit("status_applied", {"unit_id": u.id, "side": u.side, "status": status_id, "duration": float(u.statuses[status_id]),
			"source_id": source_id, "stacks": n, "move_id": move_id, "refreshed": true})
		sim.identity.on_status_applied(sim, src, u, status_id, move_id)
		return true
	u.statuses[status_id] = dur
	u.status_stacks[status_id] = 1
	u.status_sources[status_id] = _status_source(src, source_id, move_id)
	u.status_carry[status_id] = 0.0
	if status_id == "rooted":
		sim.cancel_dash(u)
		if String(u.identity_state.get("motion", {}).get("kind", "")) == "self_dash":
			u.identity_state["motion"] = {}
	if control == "paralysis":
		u.para_check_left = maxf(0.1, float(def.get("check_interval", 1.0)))
	sim._emit("status_applied", {"unit_id": u.id, "side": u.side, "status": status_id, "duration": dur, "source_id": source_id, "stacks": 1, "move_id": move_id})
	if control == "sleep" or control == "stun":
		interrupt(sim, u)
	# Fires the source's status_applied identity rules. Statuses applied by rules do not fire them again (identity._depth).
	sim.identity.on_status_applied(sim, src, u, status_id, move_id)
	return true


# Whether applying the status is the move's main effect: kind status, or power <= 0, excluding identity pseudo-moves.
static func _status_is_main_effect(sim, move_id: String) -> bool:
	if move_id == "":
		return false
	var mv: Dictionary = sim.config.move(move_id)
	if mv.is_empty():
		return false
	var kind := String(mv.get("kind", ""))
	if kind == "identity":
		return false
	return kind == "status" or float(mv.get("power", 0.0)) <= 0.0


# Source record of a status. by_partner is fixed when applied because the effect can outlast the partner: damage
# over time from a partner is scaled by cards.partner.attack_mult, healing over time by support_mult and draw progress
# by draw_progress_mult.
static func _status_source(src, source_id: String, move_id: String) -> Dictionary:
	return {"source_id": source_id, "move_id": move_id, "by_partner": src != null and bool(src.is_partner)}


# Cancels a windup or dash without resolving it. A channelling signature and field entry are not affected.
static func interrupt(sim, u) -> void:
	SignatureMoves.cancel_unit_telegraphs(sim, u, "interrupted", false)
	if u.state != "attacking":
		return
	u.current_move_id = ""
	u.action_time_left = 0.0
	sim._unit_ai.interrupt(u)
	sim.set_unit_state(u, "idle", u.target_id)


# Removes a status and emits status_expired (reason: expired / woke / replaced / swap / faint). Ending naturally,
# being woken or being replaced opens the immune_tag window (immune_duration; control statuses default to
# combat.control_immune_seconds).
static func remove_status(sim, u, status_id: String, reason: String) -> void:
	if not u.statuses.has(status_id):
		return
	var def: Dictionary = sim.config.status_def(status_id)
	var old_move: String = str(u.status_sources.get(status_id, {}).get("move_id", ""))
	u.statuses.erase(status_id)
	u.status_sources.erase(status_id)
	u.status_carry.erase(status_id)
	u.status_stacks.erase(status_id)
	if String(def.get("control", "")) == "paralysis":
		u.control_stop_left = 0.0
	sim._emit("status_expired", {"unit_id": u.id, "side": u.side, "status": status_id, "reason": reason, "move_id": old_move})
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and (reason == "expired" or reason == "woke" or reason == "replaced"):
		var fallback: float = sim.config.get_float("combat", "control_immune_seconds", 3.0) if String(def.get("control", "")) != "" else 0.0
		var secs := float(def.get("immune_duration", fallback))
		if secs > TIME_EPSILON:
			u.status_immune[tag] = secs


# Control cleanse also releases movement-only roots. Rooted units can still
# attack, so rooted intentionally remains separate from control_status().
static func clear_crowd_control(sim, u, reason: String) -> bool:
	var cleared := false
	var control := control_status(sim, u)
	if control != "":
		remove_status(sim, u, control, reason)
		cleared = true
	if u.has_status("rooted"):
		remove_status(sim, u, "rooted", reason)
		cleared = true
	return cleared


static func clear_positive_stages(sim, target) -> bool:
	var cleared := false
	for status_id in target.statuses.keys():
		var definition: Dictionary = sim.config.status_def(str(status_id))
		if not str(definition.get("stat", "")).is_empty() and int(definition.get("stage_delta", 0)) > 0:
			remove_status(sim, target, str(status_id), "haze")
			cleared = true
	return cleared


# Clears statuses when a unit leaves or faints, one status_expired each. "swap" (also a partner leaving) only
# removes statuses whose clear_on contains swap; "faint" removes everything, including immunity windows.
static func clear_statuses(sim, u, reason: String = "faint") -> void:
	for sid in u.statuses.keys():
		var clear_on: Variant = sim.config.status_def(String(sid)).get("clear_on", DEFAULT_CLEAR_ON)
		if reason == "faint" or not clear_on is Array or (clear_on as Array).has(reason):
			remove_status(sim, u, String(sid), reason)
	if reason == "faint":
		u.status_immune.clear()
	u.control_stop_left = 0.0


# Settles per-second effects (x stacks) in whole HP, then counts down; expiry emits status_expired and opens the
# immunity window. Every check_interval, paralysis rolls sim.rng for a short stop (stop_chance -> stop_seconds).
# Immunity windows and stops only count down while the unit is on the field.
static func tick_statuses(sim) -> void:
	for u in sim.all_on_field_units():
		if not u.status_immune.is_empty():
			for tag in u.status_immune.keys():
				var rest: float = float(u.status_immune[tag]) - sim.tick_delta
				if rest <= TIME_EPSILON:
					u.status_immune.erase(tag)
				else:
					u.status_immune[tag] = rest
		if u.control_stop_left > 0.0:
			var stop_rest: float = u.control_stop_left - sim.tick_delta
			u.control_stop_left = stop_rest if stop_rest > TIME_EPSILON else 0.0
		if u.statuses.is_empty() or not u.is_alive():
			continue
		for sid in u.statuses.keys():
			var status_id := String(sid)
			if not u.statuses.has(status_id):
				continue
			var def: Dictionary = sim.config.status_def(status_id)
			var src: Dictionary = u.status_sources.get(status_id, {})
			var n: int = u.stacks_of(status_id)
			var by_partner := bool(src.get("by_partner", false))
			var heal_pct: float = float(def.get("heal_pct_per_second", def.get("heal_pct", 0.0))) * float(n)
			var dmg_pct: float = float(def.get("damage_pct_per_second", def.get("dot_pct", 0.0))) * float(n)
			if by_partner:
				heal_pct *= sim.partner_mult("support_mult")
				dmg_pct *= sim.partner_mult("attack_mult")
			if heal_pct > 0.0 or dmg_pct > 0.0:
				var carry: float = float(u.status_carry.get(status_id, 0.0)) + float(u.max_hp) * (heal_pct + dmg_pct) * sim.tick_delta
				var amount := int(floor(carry))
				u.status_carry[status_id] = carry - float(amount)
				if amount >= 1 and u.is_alive():
					if heal_pct > 0.0:
						sim.heal_unit(u, amount, String(src.get("source_id", "")), String(src.get("move_id", "")), true)
					else:
						var dealt := status_damage(sim, u, status_id, amount, String(src.get("source_id", "")), by_partner)
						if dealt > 0 and bool(def.get("drain_to_source", false)):
							var seed_owner = sim.units.get(String(src.get("source_id", "")))
							if seed_owner != null:
								var beneficiary = sim.get_active_unit(seed_owner.side)
								if beneficiary != null and beneficiary.is_on_field():
									sim.heal_unit(beneficiary, dealt, seed_owner.id, String(src.get("move_id", "")), true)
			if String(def.get("control", "")) == "paralysis":
				u.para_check_left -= sim.tick_delta
				if u.para_check_left <= TIME_EPSILON:
					u.para_check_left += maxf(0.1, float(def.get("check_interval", 1.0)))
					if sim.rng.randf() < float(def.get("stop_chance", 0.0)):
						u.control_stop_left = maxf(u.control_stop_left, float(def.get("stop_seconds", 0.0)))
			if not u.statuses.has(status_id):
				continue
			var left: float = float(u.statuses.get(status_id, 0.0)) - sim.tick_delta
			if left <= TIME_EPSILON:
				remove_status(sim, u, status_id, "expired")
			else:
				u.statuses[status_id] = left
	UnitRotation.process_faints(sim)


# Damage over time such as burn. Its damage event has an empty move_id, a status field and critical = false. The
# source still gains draw progress (scaled by draw_progress_mult for a partner, as recorded when applied).
# Protection does not block it and it does not wake a sleeper.
static func status_damage(sim, u, status_id: String, amount: int, source_id: String, by_partner: bool = false) -> int:
	if sim.is_over or not u.is_targetable():
		return 0
	amount = sim.take_damage_hp(u, amount)
	if amount <= 0:
		return 0
	sim._emit("damage", {
		"source_id": source_id,
		"target_id": u.id,
		"move_id": "",
		"amount": amount,
		"hp": u.hp,
		"max_hp": u.max_hp,
		"effectiveness": 1.0,
		"terrain_multiplier": 1.0,
		"shielded": false,
		"critical": false,
		"by_partner": by_partner,
		"status": status_id,
		"periodic": true,
	})
	var src = sim.units.get(source_id)
	sim.rules.on_damage(sim, src, u, amount, "", by_partner)
	return amount
