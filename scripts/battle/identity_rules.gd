extends RefCounted

# Rule engine of combat identities. Field semantics are described in docs/v7_unite_contract.md, section 3.
# Rules come from config.identity.families[<family>].identities[<identity_key>]:
# {counters: {id: {max, decay_seconds, decay_step, keep_on_evolve, keep_on_swap}}, rules: [...]}, where a rule is
# {id, trigger: {on, moves?, require?, interval? / distance? / radius? / min_power?}, chance?, icd?, icd_scope?,
# effects: [...], decision?, vfx?, sfx?}.
# battle_sim reports hit / damaged / cast / dash_end / status_applied / enter / evolve / kill / signature_hit /
# enemy_windup. tick() handles periodic / moved / ally_low, counter decay, internal cooldowns (ICD), temporary stances,
# forced movement, damage redirection and lasting areas (sim.zones).
# Invariants:
# - Randomness only from sim.rng; time advances by ticks.
# - Identity damage uses the pseudo-move identity:<family>:<rule>. It goes through compute_damage and rules.on_damage, so
# it advances draws but not signatures and ignores basic_attack_damage_mult.
# - While effects run (_depth > 0) no rule fires, so rules never recurse. hit / status_applied / damaged rules have an
# ICD of at least limits.min_hit_icd.
# - A partner's healing, shielding and redirection are scaled by support_mult and capped per use.
# - Rules never change terrain or create colliders.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const TIME_EPSILON := 0.000001
const TRIGGERS: Array[String] = ["hit", "cast", "damaged", "dash_end", "status_applied", "ally_low", "periodic", "moved",
	"enter", "evolve", "kill", "signature_hit", "enemy_windup"]
const HIT_TRIGGERS: Array[String] = ["hit", "status_applied", "damaged"]
const MOVE_FILTERS: Array[String] = ["basic", "signature", "partner", "any"]
const REQUIRE_KEYS: Array[String] = ["move_type", "target_status", "target_status_not", "target_status_stacks", "self_status", "self_status_not",
	"counter", "counter_below", "target_hp_below", "target_hp_above", "self_hp_below", "self_hp_above", "distance_min", "distance_max",
	"dash_hit", "target_is_active", "ally_present", "alone", "stance_temp", "ally_hp_below", "self_is_partner"]
const EFFECTS: Array[String] = ["bonus_damage", "chain", "apply_status", "knockback", "self_dash", "blink", "zone", "shield", "heal",
	"counter_add", "counter_set", "counter_consume", "buff", "cooldown", "temp_stance", "redirect", "reflect", "grab"]
const TEMP_FLAGS: Array[String] = ["immobile", "no_attack", "untargetable", "damage_taken_mult", "front_arc_deg"]
# Limits used when the config has no identity.limits; same values as data/identity/roles.json.
const DEFAULT_LIMITS := {
	"min_hit_icd": 0.5, "partner_support_cap": 0.12, "partner_shield_cap": 0.35, "untargetable_max": 1.2, "untargetable_immune": 3.0,
	"temp_stance_max": 3.0, "temp_damage_taken_min": 0.3, "max_zones_per_unit": 3, "zone_radius_max": 180.0, "zone_duration_max": 6.0,
	"zone_interval_min": 0.25, "knockback_max": 160.0, "motion_duration_max": 0.6, "blink_max": 220.0, "self_dash_max": 200.0,
	"chain_count_max": 4, "chain_radius_max": 220.0, "redirect_fraction_max": 0.5, "redirect_duration_max": 4.0,
	"reflect_fraction_max": 0.4, "grab_max": 1.0, "bonus_power_max": 30.0, "heal_pct_max": 0.15, "shield_reduction_max": 0.6,
	"cooldown_reduce_max": 3.0, "ally_low_interval": 0.5, "periodic_interval_min": 0.5, "moved_distance_min": 60.0,
}
# `moved` trigger: a larger one-tick step in pixels is a blink or a field entry and is not counted.
const TELEPORT_GUARD := 60.0
# Pixel gap between bodies when grab or behind_target places a unit.
const CONTACT_GAP := 4.0
# Default radius of enemy_windup.
const DEFAULT_WINDUP_RADIUS := 200.0
const ALLY_LOW_TIMER := "@ally_low"

var _depth: int = 0  # > 0 while rule effects run; no further rule fires
var next_zone_id: int = 1  # Saved in snapshots (zones_next_id) so area ids stay the same after a reconnect
var _last_pos: Dictionary = {}  # unit_id -> position at the end of the last tick, for `moved`; reset when a snapshot is loaded


# ---------------------------------------------------------------- queries

func lim(sim, key: String) -> float:
	return sim.config.identity_limit(key, float(DEFAULT_LIMITS.get(key, 0.0)))


func identity_of(sim, u) -> Dictionary:
	if u == null or u.identity_key == "":
		return {}
	return sim.config.identity_def(u.creature_id, u.identity_key)


func is_running() -> bool:
	return _depth > 0


# Current temporary stance with its merged flags, or {}.
func temp_flags(u) -> Dictionary:
	var t: Dictionary = _st(u, "temp")
	return t if float(t.get("t", 0.0)) > TIME_EPSILON else {}


# Being knocked back or carried by its own burst; the unit AI neither turns nor moves it.
func is_displaced(u) -> bool:
	return float(_st(u, "motion").get("t", 0.0)) > TIME_EPSILON


func blocks_movement(u) -> bool:
	return bool(temp_flags(u).get("immobile", false)) or is_displaced(u)


func blocks_attack(u) -> bool:
	return bool(temp_flags(u).get("no_attack", false))


# Identity part of the damage taken: the temporary stance's damage_taken_mult. With front_arc_deg > 0 it only applies to
# attackers within +-arc/2 of the front, so flanking bypasses it.
func damage_taken_mult(u, attacker) -> float:
	var t := temp_flags(u)
	if t.is_empty() or not t.has("damage_taken_mult"):
		return 1.0
	var arc := float(t.get("front_arc_deg", 0.0))
	if arc > 0.0 and arc < 360.0 and attacker != null:
		var to_a: Vector2 = attacker.position - u.position
		if to_a.length_squared() > 0.0001 and u.facing.length_squared() > 0.0001:
			if rad_to_deg(absf(u.facing.angle_to(to_a))) > arc * 0.5:
				return 1.0
	return float(t["damage_taken_mult"])


func _st(u, key: String) -> Dictionary:
	if u == null:
		return {}
	if not u.identity_state is Dictionary or u.identity_state.is_empty():
		u.identity_state = BattleUnit.empty_identity_state()
	var v: Variant = u.identity_state.get(key)
	if not v is Dictionary:
		v = {}
		u.identity_state[key] = v
	return v


# ---------------------------------------------------------------- per tick

func tick(sim, dt: float) -> void:
	for u in sim.all_on_field_units():
		if sim.is_over:
			return
		_tick_unit(sim, u, dt)
	_tick_zones(sim, dt)
	sim._process_faints()


func _tick_unit(sim, u, dt: float) -> void:
	var icd := _st(u, "icd")
	for k in icd.keys():
		var rest: float = float(icd[k]) - dt
		if rest <= TIME_EPSILON:
			icd.erase(k)
		else:
			icd[k] = rest
	var ident := identity_of(sim, u)
	var cdefs: Dictionary = ident.get("counters", {}) if ident.get("counters", {}) is Dictionary else {}
	var counters := _st(u, "counters")
	for cid in counters.keys():
		var c: Dictionary = counters[cid]
		if float(c.get("t", 0.0)) <= 0.0:
			continue
		c["t"] = float(c["t"]) - dt
		if float(c["t"]) <= TIME_EPSILON:
			var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
			if bool(cdef.get("decay_step", false)) and int(c.get("n", 0)) > 1:
				c["n"] = int(c["n"]) - 1
				c["t"] = float(cdef.get("decay_seconds", 0.0))
			else:
				counters.erase(cid)
	var temp := _st(u, "temp")
	if not temp.is_empty():
		temp["t"] = float(temp.get("t", 0.0)) - dt
		if float(temp["t"]) <= TIME_EPSILON:
			u.identity_state["temp"] = {}
	var red := _st(u, "redirect")
	if not red.is_empty():
		red["t"] = float(red.get("t", 0.0)) - dt
		if float(red["t"]) <= TIME_EPSILON:
			u.identity_state["redirect"] = {}
	# `moved`: count last tick's walking and separation first, then advance forced movement, which does not count.
	var last: Vector2 = _last_pos.get(u.id, u.position)
	var step_d: float = u.position.distance_to(last)
	var rules: Array = ident.get("rules", []) if ident.get("rules", []) is Array else []
	if not rules.is_empty() and u.state != "entering" and u.is_alive():
		var moved := _st(u, "moved")
		var timers := _st(u, "timers")
		for r in rules:
			if not r is Dictionary:
				continue
			var rule: Dictionary = r
			var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
			var rid := String(rule.get("id", ""))
			match String(trig.get("on", "")):
				"moved":
					if step_d < TELEPORT_GUARD:
						moved[rid] = float(moved.get(rid, 0.0)) + step_d
					var need := maxf(lim(sim, "moved_distance_min"), float(trig.get("distance", 0.0)))
					if float(moved.get(rid, 0.0)) >= need:
						moved[rid] = 0.0
						_try_rule(sim, u, rule, "moved", {})
				"periodic":
					timers[rid] = float(timers.get(rid, 0.0)) + dt
					var every := maxf(lim(sim, "periodic_interval_min"), float(trig.get("interval", 0.0)))
					if float(timers[rid]) >= every - TIME_EPSILON:
						timers[rid] = float(timers[rid]) - every
						_try_rule(sim, u, rule, "periodic", {})
		if _has_trigger(rules, "ally_low"):
			timers[ALLY_LOW_TIMER] = float(timers.get(ALLY_LOW_TIMER, 0.0)) + dt
			var iv := maxf(0.1, lim(sim, "ally_low_interval"))
			if float(timers[ALLY_LOW_TIMER]) >= iv - TIME_EPSILON:
				timers[ALLY_LOW_TIMER] = float(timers[ALLY_LOW_TIMER]) - iv
				_check_ally_low(sim, u, rules)
	_tick_motion(sim, u, dt)
	_last_pos[u.id] = u.position


func _has_trigger(rules: Array, on: String) -> bool:
	for r in rules:
		if r is Dictionary and String(((r as Dictionary).get("trigger", {}) as Dictionary).get("on", "")) == on:
			return true
	return false


# ally_low: fires when the other teammate with the lowest HP ratio is below require.ally_hp_below (default 0.5).
# ctx.ally is that teammate and ctx.target the nearest targetable enemy to it, i.e. the threat.
func _check_ally_low(sim, u, rules: Array) -> void:
	for r in rules:
		if not r is Dictionary:
			continue
		var rule: Dictionary = r
		var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
		if String(trig.get("on", "")) != "ally_low":
			continue
		var req: Dictionary = trig.get("require", {}) if trig.get("require", {}) is Dictionary else {}
		var below := float(req.get("ally_hp_below", 0.5))
		var low = null
		for a in sim.allied_on_field_units(u.side):
			if a == u or not a.is_alive() or a.state == "entering":
				continue
			if a.hp_ratio() < below and (low == null or a.hp_ratio() < low.hp_ratio()):
				low = a
		if low == null:
			continue
		_try_rule(sim, u, rule, "ally_low", {"ally": low, "target": _nearest_enemy(sim, low, INF)})


func _tick_motion(sim, u, dt: float) -> void:
	var m := _st(u, "motion")
	if m.is_empty():
		return
	if (u.state == "channeling" and m.get("kind") != "beam_recoil") or not u.is_on_field() or sim.is_held_by_toss(u.id):
		u.identity_state["motion"] = {}
		return
	if String(m.get("kind", "")) == "self_dash" and u.has_status("rooted"):
		u.identity_state["motion"] = {}
		return
	var remaining := float(m.get("t", 0.0))
	var velocity := Vector2(float(m.get("vx", 0.0)), float(m.get("vy", 0.0)))
	var delay := float(m.get("delay", 0.0))
	if delay > 0.0:
		if delay - dt > TIME_EPSILON:
			m["delay"] = delay - dt
			return
		m.erase("delay")
		dt = maxf(0.0, dt - delay)
		_emit_knockback(sim, u, str(m["source_id"]), velocity * remaining, remaining, str(m["kind"]), str(m.get("move_id", "")))
	u.position = sim.arena.clamp_unit(u.position + velocity * minf(dt, remaining), u.radius)
	m["t"] = remaining - dt
	if float(m["t"]) <= TIME_EPSILON:
		u.identity_state["motion"] = {}


# ---------------------------------------------------------------- areas (sim.zones)

func _tick_zones(sim, dt: float) -> void:
	if sim.zones.is_empty():
		return
	var keep: Array = []
	for z in sim.zones:
		var owner = sim.units.get(String(z["owner"]))
		if owner == null or not owner.is_alive() or not owner.is_on_field():
			_emit_zone_expired(sim, z, "owner_left")
			continue
		if bool(z.get("follow", false)):
			z["position"] = owner.position
		z["tick_left"] = float(z["tick_left"]) - dt
		if float(z["tick_left"]) <= TIME_EPSILON:
			z["tick_left"] = float(z["tick_left"]) + maxf(lim(sim, "zone_interval_min"), float(z["interval"]))
			_pulse(sim, z, owner)
		z["time_left"] = float(z["time_left"]) - dt
		if float(z["time_left"]) <= TIME_EPSILON:
			z["time_left"] = 0.0
			_emit_zone_expired(sim, z, "expired")
			continue
		keep.append(z)
	sim.zones = keep


func _pulse(sim, z: Dictionary, owner) -> void:
	var pos: Vector2 = z["position"]
	var r := float(z["radius"])
	var pid := String(z["move_id"])
	var fp := bool(z.get("partner", false))
	_depth += 1
	if String(z["affects"]) == "ally":
		for a in sim.allied_on_field_units(owner.side):
			if not a.is_alive() or a.state == "entering" or a.position.distance_to(pos) > r + a.radius:
				continue
			if float(z.get("heal_pct", 0.0)) > 0.0:
				_heal(sim, owner, a, float(z["heal_pct"]), pid, fp, true)
			if String(z.get("status", "")) != "":
				sim.apply_status(a, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	else:
		for e in sim.targetable_enemies(owner.side):
			if e.position.distance_to(pos) > r + e.radius:
				continue
			if float(z.get("power", 0.0)) > 0.0:
				deal_damage(sim, owner, e, pid, float(z["power"]), String(z.get("type", "")), fp, true)
			if float(z.get("dot_pct", 0.0)) > 0.0 and e.is_targetable():
				deal_fixed(sim, owner, e, pid, maxi(1, int(round(float(e.max_hp) * float(z["dot_pct"])))), fp, true)
			if String(z.get("status", "")) != "" and e.is_alive():
				sim.apply_status(e, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	_depth -= 1


func _emit_zone_expired(sim, z: Dictionary, reason: String) -> void:
	sim.emit_event("zone_expired", {"zone_id": String(z["id"]), "def_id": String(z["def_id"]), "unit_id": String(z["owner"]),
		"side": String(z["side"]), "position": z["position"], "reason": reason})


func expire_zones_of(sim, unit_id: String, reason: String) -> void:
	if sim.zones.is_empty():
		return
	var keep: Array = []
	for z in sim.zones:
		if String(z["owner"]) == unit_id:
			_emit_zone_expired(sim, z, reason)
		else:
			keep.append(z)
	sim.zones = keep


# Areas for snapshots, using only JSON types and Vector2.
func zones_view(sim) -> Array:
	var out: Array = []
	for z in sim.zones:
		out.append((z as Dictionary).duplicate(true))
	return out


func load_zones(sim, arr: Variant, next_id: int) -> void:
	sim.zones = []
	if arr is Array:
		for item in arr:
			if not item is Dictionary:
				continue
			var d: Dictionary = item
			sim.zones.append({
				"id": String(d.get("id", "")), "def_id": String(d.get("def_id", "")), "owner": String(d.get("owner", "")),
				"side": String(d.get("side", "")), "position": sim._vec(d.get("position")), "radius": float(d.get("radius", 0.0)),
				"time_left": float(d.get("time_left", 0.0)), "interval": float(d.get("interval", 0.5)), "tick_left": float(d.get("tick_left", 0.0)),
				"affects": String(d.get("affects", "enemy")), "vfx": String(d.get("vfx", "")), "follow": bool(d.get("follow", false)),
				"power": float(d.get("power", 0.0)), "type": String(d.get("type", "")), "dot_pct": float(d.get("dot_pct", 0.0)),
				"status": String(d.get("status", "")), "status_duration": float(d.get("status_duration", 0.0)),
				"heal_pct": float(d.get("heal_pct", 0.0)), "move_id": String(d.get("move_id", "")), "rule_id": String(d.get("rule_id", "")),
				"partner": bool(d.get("partner", false)),
			})
	next_zone_id = maxi(1, next_id)
	for z in sim.zones:
		var n := int(String(z["id"]).trim_prefix("zone_"))
		next_zone_id = maxi(next_zone_id, n + 1)


# After loading a snapshot, `moved` measures from the current positions.
func reset_positions(sim) -> void:
	_last_pos = {}
	for uid in sim.units:
		_last_pos[uid] = sim.units[uid].position


# Normalizes identity_state from a snapshot, where JSON turned integers into floats.
static func normalize_state(v: Variant) -> Dictionary:
	var out := BattleUnit.empty_identity_state()
	if not v is Dictionary:
		return out
	var d: Dictionary = v
	for key in out:
		if d.get(key) is Dictionary:
			out[key] = (d[key] as Dictionary).duplicate(true)
	if d.get("sketch") is Dictionary:
		var move: Variant = d["sketch"].get("move")
		if move is String and not move.is_empty():
			out["sketch"] = {"move": move}
	if d.get("appearance") is Dictionary and d["appearance"].get("sprite") is String:
		out["appearance"] = d["appearance"].duplicate()

	var counters: Dictionary = out["counters"]
	for cid in counters.keys():
		var c: Variant = counters[cid]
		if not c is Dictionary:
			counters.erase(cid)
			continue
		counters[cid] = {"n": int((c as Dictionary).get("n", 0)), "t": float((c as Dictionary).get("t", 0.0))}
	return out


# ---------------------------------------------------------------- triggers (called by battle_sim / unit_ai)

# This unit's move damaged an enemy (amount > 0). Pseudo-move damage does not count.
func on_hit(sim, attacker, target, move_id: String, amount: int) -> void:
	if attacker == null or amount <= 0 or _is_identity_move(sim, move_id):
		return
	fire(sim, attacker, "hit", {"target": target, "move_id": move_id, "amount": amount})


# Damaged by an enemy move; ctx.target is the attacker.
func on_damaged(sim, target, attacker, move_id: String, amount: int) -> void:
	if target == null or amount <= 0 or _is_identity_move(sim, move_id):
		return
	fire(sim, target, "damaged", {"target": attacker, "move_id": move_id, "amount": amount})


func on_kill(sim, attacker, target, move_id: String) -> void:
	if attacker == null or _is_identity_move(sim, move_id):
		return
	fire(sim, attacker, "kill", {"target": target, "move_id": move_id})


# A move resolves: start of resolve_attack, of a dash or of a signature's resolution.
func on_cast(sim, u, move_id: String) -> void:
	var t = sim.units.get(u.target_id)
	if t != null and (sim.same_team(t.side, u.side) or not t.is_alive()):
		t = null
	fire(sim, u, "cast", {"target": t, "move_id": move_id})


func on_dash_end(sim, u, target, move_id: String, hit: bool) -> void:
	fire(sim, u, "dash_end", {"target": target, "move_id": move_id, "dash_hit": hit})


# source applied a status to an enemy target. Statuses applied by rules do not count.
func on_status_applied(sim, source, target, status_id: String, move_id: String) -> void:
	if source == null or target == null or sim.same_team(source.side, target.side):
		return
	fire(sim, source, "status_applied", {"target": target, "move_id": move_id, "status": status_id})


func on_enter(sim, u) -> void:
	_last_pos[u.id] = u.position
	fire(sim, u, "enter", {})


func on_signature_hit(sim, u, target, move_id: String) -> void:
	fire(sim, u, "signature_hit", {"target": target, "move_id": move_id})


# u starts a windup (regular, utility or partner move, or a signature warning): notify enemies in radius that have an
# enemy_windup rule.
func on_windup(sim, u, move_id: String) -> void:
	if _depth > 0:
		return
	var power := float(sim.config.move(move_id).get("power", 0.0))
	for e in sim.enemy_on_field_units(u.side):
		if not e.is_alive() or e.state == "entering":
			continue
		var ident := identity_of(sim, e)
		if ident.is_empty():
			continue
		for r in (ident.get("rules", []) if ident.get("rules", []) is Array else []):
			if not r is Dictionary:
				continue
			var trig: Dictionary = (r as Dictionary).get("trigger", {}) if (r as Dictionary).get("trigger", {}) is Dictionary else {}
			if String(trig.get("on", "")) != "enemy_windup":
				continue
			if power < float(trig.get("min_power", 0.0)):
				continue
			if e.position.distance_to(u.position) > float(trig.get("radius", DEFAULT_WINDUP_RADIUS)) + u.radius + e.radius:
				continue
			_try_rule(sim, e, r, "enemy_windup", {"target": u, "move_id": move_id})


# After evolving (and apply_stage): counters are kept or cleared by the old definition's keep_on_evolve; temporary stance,
# timers and forced movement are cleared; ICDs stay. Then `evolve` fires.
func on_evolve(sim, u, prev_family: String, prev_key: String) -> void:
	var old_def: Dictionary = sim.config.identity_def(prev_family, prev_key)
	_filter_counters(u, old_def, "keep_on_evolve")
	u.identity_state["temp"] = {}
	u.identity_state["timers"] = {}
	u.identity_state["moved"] = {}
	u.identity_state["move_followup"] = {}
	fire(sim, u, "evolve", {})


# Leaving the field (swap = swapped out or partner leaving, faint): counters follow keep_on_swap and are all cleared on
# faint. Temporary stance, forced movement, redirection and timers are cleared, and the unit's areas end
# (zone_expired, reason owner_left).
func on_leave(sim, u, reason: String) -> void:
	if reason == "faint":
		u.identity_state["counters"] = {}
		u.identity_state["icd"] = {}
	else:
		_filter_counters(u, identity_of(sim, u), "keep_on_swap")
	for k in ["temp", "motion", "redirect", "timers", "moved", "move_followup"]:
		u.identity_state[k] = {}
	u.identity_state.erase("sketch")
	expire_zones_of(sim, u.id, "owner_left")
	_last_pos.erase(u.id)


func _filter_counters(u, def: Dictionary, flag: String) -> void:
	var cdefs: Dictionary = def.get("counters", {}) if def.get("counters", {}) is Dictionary else {}
	var counters := _st(u, "counters")
	for cid in counters.keys():
		var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
		if not bool(cdef.get(flag, false)):
			counters.erase(cid)


func _is_identity_move(sim, move_id: String) -> bool:
	return move_id != "" and String(sim.config.move(move_id).get("kind", "")) == "identity"


# ---------------------------------------------------------------- matching and running rules

func fire(sim, u, trigger: String, ctx: Dictionary) -> void:
	if _depth > 0 or u == null or sim.is_over or not u.is_alive() or not u.is_on_field():
		return
	var ident := identity_of(sim, u)
	if ident.is_empty():
		return
	for r in (ident.get("rules", []) if ident.get("rules", []) is Array else []):
		if not r is Dictionary:
			continue
		var trig: Dictionary = (r as Dictionary).get("trigger", {}) if (r as Dictionary).get("trigger", {}) is Dictionary else {}
		if String(trig.get("on", "")) != trigger:
			continue
		_try_rule(sim, u, r, trigger, ctx)
		if sim.is_over or not u.is_alive():
			return


func _try_rule(sim, u, rule: Dictionary, trigger: String, ctx: Dictionary) -> bool:
	if _depth > 0 or sim.is_over or sim.training_actions_disabled(u):
		return false
	var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
	var filter_owner = ctx.get("target") if trigger == "enemy_windup" else u
	if ctx.has("move_id") and not moves_match(sim, filter_owner, trig.get("moves", null), String(ctx["move_id"])):
		return false
	# status_applied may list trigger.statuses to react only to those ids.
	if trigger == "status_applied" and trig.get("statuses") is Array and not (trig["statuses"] as Array).is_empty():
		if not (trig["statuses"] as Array).has(String(ctx.get("status", ""))):
			return false
	var req: Dictionary = trig.get("require", {}) if trig.get("require", {}) is Dictionary else {}
	if not requires_ok(sim, u, req, ctx):
		return false
	var rid := String(rule.get("id", ""))
	var target = ctx.get("target")
	var icd_key := rid
	if String(rule.get("icd_scope", "self")) == "target" and target != null:
		icd_key = "%s|%s" % [rid, String(target.id)]
	var icd := _st(u, "icd")
	if float(icd.get(icd_key, 0.0)) > TIME_EPSILON:
		return false
	var chance := float(rule.get("chance", 1.0))
	if chance <= 0.0:
		return false
	if chance < 1.0 and sim.rng.randf() >= chance:
		return false
	var secs := float(rule.get("icd", 0.0))
	if HIT_TRIGGERS.has(trigger):
		secs = maxf(secs, lim(sim, "min_hit_icd"))
	if secs > TIME_EPSILON:
		icd[icd_key] = secs
	var pid: String = sim.config.identity_move_id(u.creature_id, rid)
	var out := {"to": null, "target_id": String(target.id) if target != null else "", "hops": []}
	var names: Array = []
	_depth += 1
	var effects: Array = rule.get("effects", []) if rule.get("effects", []) is Array else []
	var max_n := int(lim(sim, "max_effects_per_rule")) if lim(sim, "max_effects_per_rule") > 0.0 else effects.size()
	for i in mini(effects.size(), max_n):
		if not effects[i] is Dictionary:
			continue
		var ef: Dictionary = effects[i]
		names.append(String(ef.get("do", "")))
		_run_effect(sim, u, rule, ef, ctx, pid, out)
		if sim.is_over:
			break
	_depth -= 1
	var ev := {
		"unit_id": u.id, "side": u.side, "family": u.creature_id, "form": u.form_id, "identity_key": u.identity_key,
		"rule_id": rid, "trigger": trigger, "effects": names, "target_id": String(out["target_id"]), "position": u.position,
		"vfx": String(rule.get("vfx", u.identity_vfx)), "sfx": String(rule.get("sfx", u.identity_sfx)), "move_id": pid,
	}
	if out["to"] != null:
		ev["to"] = out["to"]
	if not (out["hops"] as Array).is_empty():
		ev["hops"] = out["hops"]
	if out.has("cooldown_reduced"):
		ev["cooldown_reduced"] = out["cooldown_reduced"]
	if rule.has("decision"):
		ev["decision"] = String(rule["decision"])
	sim.emit_event("identity_proc", ev)
	return true


# trigger.moves: null means any. A string or array of basic (the two regular moves) / signature / partner / any, or
# specific move ids (a base_id also matches).
func moves_match(sim, owner, filter: Variant, move_id: String) -> bool:
	if filter == null:
		return true
	var items: Array = filter if filter is Array else [filter]
	if items.is_empty():
		return true
	var base: String = sim.config.base_move_id(move_id)
	for it in items:
		var f := String(it)
		match f:
			"any":
				return true
			"basic":
				if owner != null and owner.move_ids.has(move_id):
					return true
			"signature":
				if String(sim.config.move(move_id).get("kind", "")) == "signature" or (owner != null and owner.signature_move_id == move_id):
					return true
			"partner":
				if owner != null and owner.partner_skill_id == move_id and move_id != "":
					return true
			_:
				if f == move_id or f == base:
					return true
	return false


# All conditions of `require` must hold; an unknown key counts as not met (the validator reports it). Distances are
# measured between the units' edges.
func requires_ok(sim, u, req: Dictionary, ctx: Dictionary) -> bool:
	var t = ctx.get("target")
	for k in req:
		var v: Variant = req[k]
		match String(k):
			"move_type":
				var move: Dictionary = sim.config.move(String(ctx.get("move_id", "")))
				if String(move.get("type", "")) != String(v):
					return false
			"target_status":
				if t == null or not t.has_status(String(v)):
					return false
			"target_status_not":
				if t == null or t.has_status(String(v)):
					return false
			"target_status_stacks":
				var d: Dictionary = v if v is Dictionary else {}
				if t == null or t.stacks_of(String(d.get("status", ""))) < int(d.get("min", 1)):
					return false
			"self_status":
				if not u.has_status(String(v)):
					return false
			"self_status_not":
				if u.has_status(String(v)):
					return false
			"counter":
				var c: Dictionary = v if v is Dictionary else {}
				if u.counter(String(c.get("id", ""))) < int(c.get("min", 1)):
					return false
			"counter_below":
				var c2: Dictionary = v if v is Dictionary else {}
				if u.counter(String(c2.get("id", ""))) >= int(c2.get("max", 1)):
					return false
			"target_hp_below":
				if t == null or t.hp_ratio() >= float(v):
					return false
			"target_hp_above":
				if t == null or t.hp_ratio() <= float(v):
					return false
			"self_hp_below":
				if u.hp_ratio() >= float(v):
					return false
			"self_hp_above":
				if u.hp_ratio() <= float(v):
					return false
			"distance_min":
				if t == null or u.position.distance_to(t.position) - u.radius - t.radius < float(v):
					return false
			"distance_max":
				if t == null or u.position.distance_to(t.position) - u.radius - t.radius > float(v):
					return false
			"dash_hit":
				if bool(ctx.get("dash_hit", false)) != bool(v):
					return false
			"target_is_active":
				var act: bool = t != null and String(sim.active.get(t.side, "")) == t.id
				if act != bool(v):
					return false
			"ally_present", "alone":
				var has_ally := false
				for a in sim.allied_on_field_units(u.side):
					if a != u and a.is_alive():
						has_ally = true
				var want: bool = bool(v) if String(k) == "ally_present" else not bool(v)
				if has_ally != want:
					return false
			"stance_temp":
				if u.temp_stance() != String(v):
					return false
			"ally_hp_below":
				var al = ctx.get("ally")
				if al == null or al.hp_ratio() >= float(v):
					return false
			"self_is_partner":
				if bool(u.is_partner) != bool(v):
					return false
			_:
				return false
	return true


# ---------------------------------------------------------------- effects

func _run_effect(sim, u, rule: Dictionary, ef: Dictionary, ctx: Dictionary, pid: String, out: Dictionary) -> void:
	var fp: bool = u.is_partner
	match String(ef.get("do", "")):
		"bonus_damage":
			var power := minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max"))
			var t = _ctx_target(sim, u, ctx)
			if String(ef.get("to", "target")) == "area":
				var center: Vector2 = u.position if (t == null or String(ef.get("at", "target")) == "self") else t.position
				var r := minf(float(ef.get("radius", 60.0)), lim(sim, "zone_radius_max"))
				for e in sim.targetable_enemies(u.side):
					if e.position.distance_to(center) <= r + e.radius:
						deal_damage(sim, u, e, pid, power, String(ef.get("type", "")), fp)
				out["to"] = center
			elif t != null:
				deal_damage(sim, u, t, pid, power, String(ef.get("type", "")), fp)
				out["target_id"] = t.id
		"chain":
			_chain(sim, u, ef, ctx, pid, fp, out)
		"apply_status":
			var sid := String(ef.get("status", ""))
			if sim.config.status_def(sid).is_empty():
				return
			var dur := float(ef.get("duration", 0.0))
			for o in _status_targets(sim, u, ef, ctx):
				sim.apply_status(o, sid, dur, u.id, pid)
		"knockback":
			var t2 = _ctx_target(sim, u, ctx)
			if t2 != null:
				var dir: Vector2 = t2.position - u.position
				dir = dir.normalized() if dir.length_squared() > 0.0001 else u.facing
				push(sim, t2, u, dir, minf(float(ef.get("distance", 0.0)), lim(sim, "knockback_max")), float(ef.get("duration", 0.2)), "knockback")
				out["target_id"] = t2.id
		"self_dash":
			_self_dash(sim, u, ef, ctx, out)
		"blink":
			_blink(sim, u, ef, ctx, out)
		"zone":
			_spawn_zone(sim, u, rule, ef, ctx, pid, fp, out)
		"shield":
			var tgt = _friendly_target(sim, u, String(ef.get("to", "self")), ctx)
			if tgt != null:
				var redu := minf(float(ef.get("reduction", 0.0)), lim(sim, "shield_reduction_max"))
				if tgt != u and fp:
					redu = minf(redu * sim.partner_mult("support_mult"), lim(sim, "partner_shield_cap"))
				if redu > 0.0:
					sim.apply_shield(tgt, maxf(0.1, float(ef.get("duration", 1.0))), redu)
		"heal":
			var tgt2 = _friendly_target(sim, u, String(ef.get("to", "self")), ctx)
			if tgt2 != null:
				_heal(sim, u, tgt2, minf(float(ef.get("pct", 0.0)), lim(sim, "heal_pct_max")), pid, fp and tgt2 != u)
		"counter_add":
			counter_change(sim, u, String(ef.get("id", "")), int(ef.get("n", 1)), false)
		"counter_set":
			counter_change(sim, u, String(ef.get("id", "")), int(ef.get("n", 0)), true)
		"counter_consume":
			var cid := String(ef.get("id", ""))
			var have: int = u.counter(cid)
			var take: int = have if int(ef.get("n", 0)) <= 0 else mini(have, int(ef.get("n", 0)))
			if take <= 0:
				return
			counter_change(sim, u, cid, have - take, true)
			var per := float(ef.get("per_stack_power", 0.0))
			var t3 = _ctx_target(sim, u, ctx)
			if per > 0.0 and t3 != null:
				deal_damage(sim, u, t3, pid, minf(per * float(take), lim(sim, "bonus_power_max")), String(ef.get("type", "")), fp)
				out["target_id"] = t3.id
		"buff":
			var bs := String(ef.get("status", ""))
			if not sim.config.status_def(bs).is_empty():
				sim.apply_status(u, bs, float(ef.get("duration", 0.0)), u.id, pid)
		"cooldown":
			out["cooldown_reduced"] = float(out.get("cooldown_reduced", 0.0)) + _cooldown(sim, u, ef)
		"temp_stance":
			_temp_stance(sim, u, ef, pid)
		"redirect":
			u.identity_state["redirect"] = {
				"fraction": clampf(float(ef.get("fraction", 0.0)), 0.0, lim(sim, "redirect_fraction_max")),
				"t": clampf(float(ef.get("duration", 0.0)), 0.0, lim(sim, "redirect_duration_max")),
				"radius": maxf(0.0, float(ef.get("radius", 120.0))),
			}
		"reflect":
			var src = ctx.get("target")
			var amt := int(ctx.get("amount", 0))
			if src != null and amt > 0:
				var back := int(round(float(amt) * clampf(float(ef.get("fraction", 0.0)), 0.0, lim(sim, "reflect_fraction_max"))))
				if back >= 1:
					deal_fixed(sim, u, src, pid, back, fp)
					out["target_id"] = src.id
		"grab":
			var t4 = _ctx_target(sim, u, ctx)
			if t4 != null and t4.is_targetable():
				var dur2 := clampf(float(ef.get("duration", 0.5)), 0.1, lim(sim, "grab_max"))
				if sim.apply_status(t4, "stun", dur2, u.id, pid) and t4.state != "channeling":
					var d2: Vector2 = t4.position - u.position
					d2 = d2.normalized() if d2.length_squared() > 0.0001 else u.facing
					var from: Vector2 = t4.position
					t4.position = sim.arena.clamp_unit(u.position + d2 * (u.radius + t4.radius + CONTACT_GAP), t4.radius)
					t4.identity_state["motion"] = {}
					sim.emit_event("knockback", {"unit_id": t4.id, "side": t4.side, "source_id": u.id, "from": from, "to": t4.position,
						"distance": from.distance_to(t4.position), "duration": 0.0, "kind": "grab"})
				out["target_id"] = t4.id


# Enemy target of an effect: ctx.target, else the unit's current enemy target, else the nearest targetable enemy.
func _ctx_target(sim, u, ctx: Dictionary):
	var t = ctx.get("target")
	if t != null and t.is_alive() and not sim.same_team(t.side, u.side):
		return t
	var cur = sim.units.get(u.target_id)
	if cur != null and not sim.same_team(cur.side, u.side) and cur.is_targetable():
		return cur
	return _nearest_enemy(sim, u, INF)


func _nearest_enemy(sim, u, reach: float):
	var best = null
	var bd := INF
	for e in sim.targetable_enemies(u.side):
		var d: float = u.position.distance_to(e.position)
		if d <= reach and d < bd:
			bd = d
			best = e
	return best


# Friendly target: self / ally (ctx.ally, else the nearest other teammate on the field) / active_ally (the side's active
# unit) / lowest_ally (lowest HP ratio on the team, including itself).
func _friendly_target(sim, u, to: String, ctx: Dictionary):
	match to:
		"self":
			return u
		"active_ally":
			var a = sim.get_active_unit(u.side)
			return a if a != null and a.is_alive() and a.is_on_field() else null
		"ally":
			var al = ctx.get("ally")
			if al != null and al.is_alive() and al.is_on_field():
				return al
			var best = null
			for o in sim.allied_on_field_units(u.side):
				if o == u or not o.is_alive():
					continue
				if best == null or u.position.distance_to(o.position) < u.position.distance_to(best.position):
					best = o
			return best
		"lowest_ally":
			var low = u
			for o in sim.allied_on_field_units(u.side):
				if o.is_alive() and o.state != "entering" and o.hp_ratio() < low.hp_ratio():
					low = o
			return low
	return null


func _status_targets(sim, u, ef: Dictionary, ctx: Dictionary) -> Array:
	var out: Array = []
	var to := String(ef.get("to", "target"))
	match to:
		"target":
			var t = _ctx_target(sim, u, ctx)
			if t != null and t.is_targetable():
				out.append(t)
		"self", "ally", "active_ally", "lowest_ally":
			var f = _friendly_target(sim, u, to, ctx)
			if f != null:
				out.append(f)
		"area_enemy", "area_ally":
			var r := minf(float(ef.get("radius", 80.0)), lim(sim, "zone_radius_max"))
			var pool: Array = sim.targetable_enemies(u.side) if to == "area_enemy" else sim.allied_on_field_units(u.side)
			for o in pool:
				if o.is_alive() and o.state != "entering" and (o == u or u.position.distance_to(o.position) <= r + o.radius):
					out.append(o)
	return out


func _chain(sim, u, ef: Dictionary, ctx: Dictionary, pid: String, fp: bool, out: Dictionary) -> void:
	var t = _ctx_target(sim, u, ctx)
	if t == null:
		return
	var count := mini(int(ef.get("count", 1)), int(lim(sim, "chain_count_max")))
	var radius := minf(float(ef.get("radius", 120.0)), lim(sim, "chain_radius_max"))
	var falloff := clampf(float(ef.get("falloff", 1.0)), 0.0, 1.0)
	var power := minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max"))
	var visited := {t.id: true}
	var cur: Vector2 = t.position
	var hops: Array = out["hops"]
	for i in count:
		var best_unit = null
		var best_barrel := {}
		var bd := INF
		for e in sim.targetable_enemies(u.side):
			if visited.has(e.id):
				continue
			var d: float = cur.distance_to(e.position) - e.radius
			if d <= radius and d < bd:
				bd = d
				best_unit = e
				best_barrel = {}
		for b in sim.barrels:
			if String(b["state"]) != "landed" or visited.has(String(b["id"])):
				continue
			var d2: float = cur.distance_to(b["position"]) - sim.barrel_radius()
			if d2 <= radius and d2 < bd:
				bd = d2
				best_unit = null
				best_barrel = b
		var p := power * pow(falloff, float(i))
		if best_unit != null:
			visited[best_unit.id] = true
			hops.append({"id": best_unit.id, "position": best_unit.position})
			cur = best_unit.position
			deal_damage(sim, u, best_unit, pid, p, String(ef.get("type", "")), fp)
		elif not best_barrel.is_empty():
			visited[String(best_barrel["id"])] = true
			hops.append({"id": String(best_barrel["id"]), "position": best_barrel["position"]})
			cur = best_barrel["position"]
			var def: float = maxf(0.01, float(sim.config.section("barrels").get("defense", 10.0)))
			var pm: float = sim.partner_mult("attack_mult") if fp else 1.0
			var amount := maxi(sim.config.get_int("damage", "min", 1), int(round(p * sim.effective_attack(u) * pm / def)))
			if p > 0.0:
				sim.damage_barrel(best_barrel, amount, u)
		else:
			break


# Forced movement (knockback or own burst): `distance` pixels along dir at constant speed over `duration` seconds, at most
# motion_duration_max; 0 = instant. Clamped to the border every tick. Channelling units are not knocked back, and a
# dashing target loses its dash unresolved. Emits knockback.
func push(sim, target, source, dir: Vector2, distance: float, duration: float, kind: String, delay: float = 0.0, move_id := "") -> void:
	if target == null or distance <= 0.0 or not target.is_on_field() or not target.is_alive():
		return
	if target.state == "channeling" and kind != "beam_recoil":
		return
	var dur := clampf(duration, 0.0, lim(sim, "motion_duration_max"))
	var offset := dir * distance
	var source_id: String = source.id if source != null else ""
	sim.cancel_dash(target)
	if dur > TIME_EPSILON:
		var velocity := offset / dur
		var motion := {"vx": velocity.x, "vy": velocity.y, "t": dur, "kind": kind}
		if delay > 0.0:
			motion["delay"] = delay
			motion["source_id"] = source_id
			if not move_id.is_empty():
				motion["move_id"] = move_id
		target.identity_state["motion"] = motion
		if delay > 0.0:
			return
	var destination := _emit_knockback(sim, target, source_id, offset, dur, kind, move_id)
	if dur <= TIME_EPSILON:
		target.position = destination
		target.identity_state["motion"] = {}


func _emit_knockback(sim, target, source_id: String, offset: Vector2, duration: float, kind: String, move_id := "") -> Vector2:
	var from: Vector2 = target.position
	var to: Vector2 = sim.arena.clamp_unit(from + offset, target.radius)
	var event := {"unit_id": target.id, "side": target.side, "source_id": source_id,
		"from": from, "to": to, "distance": from.distance_to(to), "duration": duration, "kind": kind}
	if not move_id.is_empty():
		event["move_id"] = move_id
	sim.emit_event("knockback", event)
	return to


# Self movement (self_dash / blink) cannot bypass control: no effect while asleep, stunned, in a paralysis stop or rooted
# (effective speed 0).
func can_self_move(sim, u) -> bool:
	return not sim.is_incapacitated(u) and sim.effective_speed(u) > 0.01 and u.state != "channeling"


func _self_dash(sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = _ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), lim(sim, "self_dash_max"))
	var to_t: Vector2 = (t.position - u.position) if t != null else u.facing
	var fwd: Vector2 = to_t.normalized() if to_t.length_squared() > 0.0001 else u.facing
	var dir := fwd
	match String(ef.get("dir", "toward")):
		"away":
			dir = -fwd
		"strafe":
			dir = _side_dir(sim, u, fwd, dist)
		"behind_target":
			if t == null:
				return
			var dest: Vector2 = t.position + fwd * (t.radius + u.radius + CONTACT_GAP)
			dist = minf(u.position.distance_to(dest), lim(sim, "self_dash_max"))
			var dv: Vector2 = dest - u.position
			dir = dv.normalized() if dv.length_squared() > 0.0001 else fwd
		_:
			if t != null:
				dist = minf(dist, maxf(0.0, u.position.distance_to(t.position) - u.radius - t.radius - CONTACT_GAP))
	push(sim, u, u, dir, dist, float(ef.get("duration", 0.25)), "self_dash")
	out["to"] = sim.arena.clamp_unit(u.position + dir * dist, u.radius)


# Sidestep direction, perpendicular to fwd: the side that ends farther from a wall, alternating on a tie (strafe_sign in
# identity_state).
func _side_dir(sim, u, fwd: Vector2, dist: float) -> Vector2:
	var perp := Vector2(-fwd.y, fwd.x)
	var sign := float(_st(u, "timers").get("@strafe_sign", 1.0))
	var a: Vector2 = u.position + perp * sign * dist
	var b: Vector2 = u.position - perp * sign * dist
	var ca: Vector2 = sim.arena.clamp_unit(a, u.radius)
	var cb: Vector2 = sim.arena.clamp_unit(b, u.radius)
	var la: float = ca.distance_to(u.position)
	var lb: float = cb.distance_to(u.position)
	var pick := sign
	if lb > la + 1.0:
		pick = -sign
	_st(u, "timers")["@strafe_sign"] = -pick
	return perp * pick


func _blink(sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = _ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), lim(sim, "blink_max"))
	var mode := String(ef.get("to", "away"))
	var from: Vector2 = u.position
	var dest: Vector2 = from
	var fwd: Vector2 = (t.position - from).normalized() if t != null and t.position.distance_squared_to(from) > 0.0001 else u.facing
	match mode:
		"away":
			dest = from - fwd * dist
		"flank":
			if t == null:
				return
			var perp: Vector2 = _side_dir(sim, u, fwd, dist)
			dest = t.position + perp * maxf(dist, t.radius + u.radius + CONTACT_GAP)
		"behind_target":
			if t == null:
				return
			dest = t.position + fwd * (t.radius + u.radius + CONTACT_GAP)
			if from.distance_to(dest) > lim(sim, "blink_max"):
				return
		"line_of_fire":
			if t == null:
				return
			dest = _line_of_fire_point(sim, u, t, dist)
		_:
			return
	out["to"] = blink_to(sim, u, dest, mode)


func blink_to(sim, u, point: Vector2, mode: String) -> Vector2:
	var from: Vector2 = u.position
	var dest: Vector2 = sim.arena.clamp_unit(point, u.radius)
	if from.distance_to(dest) > lim(sim, "blink_max") + 0.5:
		dest = from + (dest - from).normalized() * lim(sim, "blink_max")
	sim.cancel_dash(u)
	u.position = dest
	u.identity_state["motion"] = {}
	_last_pos[u.id] = dest
	sim.emit_event("blink", {"unit_id": u.id, "side": u.side, "from": from, "to": dest, "mode": mode})
	return dest


# Best of 12 points on a circle of radius dist around the unit: no other enemy body between it and the target, and an edge
# distance closest to preferred_range.
func _line_of_fire_point(sim, u, t, dist: float) -> Vector2:
	var best: Vector2 = u.position
	var best_cost := INF
	for i in 12:
		var p: Vector2 = sim.arena.clamp_unit(u.position + Vector2.RIGHT.rotated(TAU * float(i) / 12.0) * dist, u.radius)
		var cost: float = absf(p.distance_to(t.position) - t.radius - u.radius - u.preferred_range)
		if line_blocked(sim, u, p, t):
			cost += 1000.0
		if cost < best_cost:
			best_cost = cost
			best = p
	return best


# Whether the segment from -> target crosses another enemy's body. Also used by role_tactics.
static func line_blocked(sim, u, from: Vector2, target) -> bool:
	var seg: Vector2 = target.position - from
	var len2 := seg.length_squared()
	if len2 < 0.0001:
		return false
	for e in sim.enemy_on_field_units(u.side):
		if e == target or not e.is_alive():
			continue
		var s := clampf((e.position - from).dot(seg) / len2, 0.0, 1.0)
		if (from + seg * s).distance_to(e.position) < e.radius + 4.0:
			return true
	return false


func _spawn_zone(sim, u, rule: Dictionary, ef: Dictionary, ctx: Dictionary, pid: String, fp: bool, out: Dictionary) -> void:
	var at := String(ef.get("at", "target"))
	var pos: Vector2 = u.position
	var follow := false
	match at:
		"target":
			var t = _ctx_target(sim, u, ctx)
			if t != null:
				pos = t.position
		"self":
			follow = true
		_:
			pass  # trail: stays where the unit is now, does not follow
	var affects := "ally" if String(ef.get("affects", "enemy")) == "ally" else "enemy"
	var cap := maxi(1, int(lim(sim, "max_zones_per_unit")))
	var mine: Array = []
	for z in sim.zones:
		if String(z["owner"]) == u.id:
			mine.append(z)
	while mine.size() >= cap:
		var old: Dictionary = mine.pop_front()
		sim.zones.erase(old)
		_emit_zone_expired(sim, old, "replaced")
	var zid := "zone_%d" % next_zone_id
	next_zone_id += 1
	var z := {
		"id": zid, "def_id": String(ef.get("id", rule.get("id", ""))), "owner": u.id, "side": u.side, "position": pos,
		"radius": clampf(float(ef.get("radius", 60.0)), 8.0, lim(sim, "zone_radius_max")),
		"time_left": clampf(float(ef.get("duration", 2.0)), 0.1, lim(sim, "zone_duration_max")),
		"interval": maxf(lim(sim, "zone_interval_min"), float(ef.get("interval", 0.5))), "tick_left": 0.0,
		"affects": affects, "vfx": String(ef.get("vfx", rule.get("vfx", u.identity_vfx))), "follow": follow,
		"power": minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max")), "type": String(ef.get("type", "")),
		"dot_pct": clampf(float(ef.get("dot_pct", 0.0)), 0.0, 0.1), "status": String(ef.get("status", "")),
		"status_duration": float(ef.get("status_duration", 0.0)), "heal_pct": clampf(float(ef.get("heal_pct", 0.0)), 0.0, lim(sim, "heal_pct_max")),
		"move_id": pid, "rule_id": String(rule.get("id", "")), "partner": fp,
	}
	sim.zones.append(z)
	out["to"] = pos
	sim.emit_event("zone_spawned", {"zone_id": zid, "def_id": String(z["def_id"]), "unit_id": u.id, "side": u.side, "position": pos,
		"radius": float(z["radius"]), "duration": float(z["time_left"]), "affects": affects, "vfx": String(z["vfx"]), "follow": follow})


func _cooldown(sim, u, ef: Dictionary) -> float:
	var total := 0.0
	var which: Variant = ef.get("moves", "basic")
	var items: Array = which if which is Array else [which]
	var reduce := clampf(float(ef.get("reduce", 0.0)), 0.0, lim(sim, "cooldown_reduce_max"))
	var reset := bool(ef.get("reset", false))
	for mid in u.move_ids:
		if String(sim.config.move(mid).get("kind", "")) == "signature":
			continue
		var hit := false
		for it in items:
			var f := String(it)
			if f == "basic" or f == mid or f == sim.config.base_move_id(mid):
				hit = true
		if not hit:
			continue
		var cd := float(u.move_cooldowns.get(mid, 0.0))
		var remaining := 0.0 if reset else maxf(0.0, cd - reduce)
		u.move_cooldowns[mid] = remaining
		total += cd - remaining
	return total


# Temporary stance: roles.json temp_stances[id] merged with the same fields of the effect, at most temp_stance_max long.
# Untargetability uses the `untargetable` status (at most untargetable_max, then an immunity window); if that is
# refused, the whole stance has no effect. no_attack interrupts a windup or dash but not a channelling signature.
func _temp_stance(sim, u, ef: Dictionary, pid: String) -> void:
	var id := String(ef.get("id", ""))
	if id == "":
		return
	var defs: Dictionary = sim.config.identity_section().get("temp_stances", {}) if sim.config.identity_section().get("temp_stances", {}) is Dictionary else {}
	var flags: Dictionary = (defs.get(id, {}) as Dictionary).duplicate() if defs.get(id, {}) is Dictionary else {}
	for k in TEMP_FLAGS:
		if ef.has(k):
			flags[k] = ef[k]
	var dur := clampf(float(ef.get("duration", 1.0)), 0.1, lim(sim, "temp_stance_max"))
	if bool(flags.get("untargetable", false)):
		# An untargetable stance is capped as a whole, so stance and status end together.
		dur = minf(dur, lim(sim, "untargetable_max"))
		if not sim.apply_status(u, BattleUnit.UNTARGETABLE_STATUS, dur, u.id, pid):
			return
	if flags.has("damage_taken_mult"):
		flags["damage_taken_mult"] = maxf(lim(sim, "temp_damage_taken_min"), float(flags["damage_taken_mult"]))
	var temp := {"id": id, "t": dur}
	temp.merge(flags)
	u.identity_state["temp"] = temp
	if bool(flags.get("no_attack", false)) and u.state == "attacking":
		sim._interrupt(u)


# Changes a counter: adds n (clamped to [0, max]) or, with set_value, sets it. A change restarts its decay timer; a counter
# at 0 is removed.
func counter_change(sim, u, cid: String, n: int, set_value: bool) -> void:
	if cid == "":
		return
	var ident := identity_of(sim, u)
	var cdefs: Dictionary = ident.get("counters", {}) if ident.get("counters", {}) is Dictionary else {}
	var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
	var mx := maxi(1, int(cdef.get("max", 99)))
	var counters := _st(u, "counters")
	var cur: int = u.counter(cid)
	var nv := clampi(n if set_value else cur + n, 0, mx)
	if nv <= 0:
		counters.erase(cid)
		return
	counters[cid] = {"n": nv, "t": float(cdef.get("decay_seconds", 0.0))}


func _heal(sim, src, tgt, pct: float, pid: String, partner_other: bool, periodic: bool = false) -> void:
	var amount := float(tgt.max_hp) * pct
	if partner_other:
		amount = minf(amount * sim.partner_mult("support_mult"), float(tgt.max_hp) * lim(sim, "partner_support_cap"))
	var n := int(round(amount))
	if n >= 1:
		sim.heal_unit(tgt, n, src.id, pid, periodic)


# ---------------------------------------------------------------- damage

# Identity damage of pseudo-move pid, whose power and type the effect may override. Uses compute_damage (type, terrain,
# shield, damage taken, partner, variance, crit) and rules.on_damage (the defender gains pokeball progress, the attacker
# draw progress for the actual damage). Emits protect_blocked when protection stops it.
func deal_damage(sim, src, target, pid: String, power: float, mtype: String, fp: bool, periodic: bool = false) -> int:
	if sim.is_over or src == null or target == null or not target.is_targetable() or sim.same_team(src.side, target.side) or power <= 0.0:
		return 0
	if sim.is_protected(target):
		sim.emit_event("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": src.id, "move_id": pid})
		return 0
	var over := {"power": power}
	if mtype != "":
		over["type"] = mtype
	var dmg: Dictionary = sim.compute_damage(src, target, pid, fp, over)
	return _apply(sim, src, target, pid, int(dmg["amount"]), float(dmg["effectiveness"]), float(dmg["terrain_multiplier"]),
		float(dmg["shield_multiplier"]) < 1.0, bool(dmg["critical"]), fp, periodic)


# Fixed identity damage (reflection, an area's dot_pct): reduced only by the target's shield, without type or crit.
func deal_fixed(sim, src, target, pid: String, amount: int, fp: bool, periodic: bool = false) -> int:
	if sim.is_over or src == null or target == null or not target.is_targetable() or sim.same_team(src.side, target.side) or amount <= 0:
		return 0
	if sim.is_protected(target):
		sim.emit_event("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": src.id, "move_id": pid})
		return 0
	var shielded: bool = target.has_shield()
	var n := maxi(1, int(round(float(amount) * (1.0 - target.shield_reduction if shielded else 1.0))))
	return _apply(sim, src, target, pid, n, 1.0, 1.0, shielded, false, fp, periodic)


func _apply(sim, src, target, pid: String, amount: int, eff: float, terr: float, shielded: bool, crit: bool, fp: bool, periodic: bool = false) -> int:
	amount = sim.take_damage_hp(target, amount)
	if amount <= 0:
		return 0
	var fields := {"source_id": src.id, "target_id": target.id, "move_id": pid, "amount": amount, "hp": target.hp,
		"max_hp": target.max_hp, "effectiveness": eff, "terrain_multiplier": terr, "shielded": shielded, "critical": crit,
		"by_partner": fp, "identity": true}
	if periodic:
		fields["periodic"] = true
	sim.emit_event("damage", fields)
	sim.rules.on_damage(sim, src, target, amount, pid, fp)
	if target.hp > 0 and sim.control_kind(target) == "sleep":
		sim.remove_status(target, sim.control_status(target), "woke")
	return amount


# Redirects direct move hits (not identity damage or damage over time): a teammate in radius with an active redirect takes
# `fraction` of it (a partner's share x support_mult and at most partner_support_cap x the protected unit's max HP).
# Returns the damage left for the protected unit.
func redirect_damage(sim, attacker, target, move_id: String, amount: int, fp: bool) -> int:
	if amount <= 0 or _depth > 0 or target == null:
		return amount
	for g in sim.allied_on_field_units(target.side):
		if g == target or not g.is_targetable():
			continue
		var r: Dictionary = _st(g, "redirect")
		if float(r.get("t", 0.0)) <= TIME_EPSILON:
			continue
		if g.position.distance_to(target.position) > float(r.get("radius", 0.0)) + target.radius + g.radius:
			continue
		var frac := float(r.get("fraction", 0.0))
		var moved := float(amount) * frac
		if g.is_partner:
			moved = minf(moved * sim.partner_mult("support_mult"), float(target.max_hp) * lim(sim, "partner_support_cap"))
		var n: int = sim.take_damage_hp(g, mini(int(round(moved)), amount))
		if n <= 0:
			continue
		sim.emit_event("damage", {"source_id": attacker.id if attacker != null else "", "target_id": g.id, "move_id": move_id, "amount": n,
			"hp": g.hp, "max_hp": g.max_hp, "effectiveness": 1.0, "terrain_multiplier": 1.0, "shielded": false, "critical": false,
			"by_partner": fp, "redirected_from": target.id})
		sim.rules.on_damage(sim, attacker, g, n, move_id, fp)
		return amount - n
	return amount
