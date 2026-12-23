extends RefCounted

# Moves that are not a plain attack: healing, buffs, statuses, fields and follow-up setups, and the one skill a partner uses
# during its visit.
const UnitTargeting := preload("res://scripts/battle/unit_targeting.gd")
const UnitSteering := preload("res://scripts/battle/unit_steering.gd")
const SkillReactions := preload("res://scripts/battle/skill_reactions.gd")

const TIME_EPSILON := 0.000001

# Support and partner skill thresholds (HP ratio / seconds / pixels).
const SELF_HEAL_HP := 0.6
const ALLY_HEAL_HP := 0.7
const GUARD_ALLY_HP := 0.75
const PARTNER_LAST_CALL := 2.0
# Margin between the end of a partner's windup and its departure: 2 ticks + this many seconds. Field time and windup
# both count down in ticks and can be off by two in the worst case, at any tick_rate.
const PARTNER_RESOLVE_EPSILON := 0.01
const ENGAGED_RANGE := 300.0
const DASH_MIN_EDGE := 30.0

# Which moves try_utility considers: all, only those with an Adventure setup status, or only the others.
enum UtilityMoves { ALL, ADVENTURE, STANDARD }


static func try_followup_setup(ai, sim, u, target: Dictionary) -> bool:
	var tuning: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	if tuning.is_empty() or not bool(target.get("attackable", false)):
		return false
	var enemy = target.get("unit")
	if enemy == null or sim.is_protected(enemy):
		return false
	var source_id := String(tuning["source"])
	var move_id := String(tuning["move"])
	if not u.move_ids.has(source_id) or ai._cooldown_left(u, source_id) > TIME_EPSILON 			or ai._cooldown_left(u, move_id) > 1.1:
		return false
	# Keep the five-second rush window clear of a ready third-slot bark.
	if tuning["style"] == "pounce" and u.move_ids.has("adventure_warning_bark") 			and ai._cooldown_left(u, "adventure_warning_bark") <= 2.8:
		return false
	var source: Dictionary = sim.config.move(source_id)
	var status := String(source.get("status", ""))
	if status != "" and not status_useful(sim, u, status, false):
		return false
	var followup: Dictionary = sim.config.move(move_id)
	var distance: float = u.position.distance_to(enemy.position)
	if followup["kind"] == "dash":
		distance -= u.radius + enemy.radius
		if distance < float(followup.get("dash_min_edge", 0.0)):
			return false
	if distance > float(followup["range"]) or sim.estimate_damage(u, enemy, move_id, false) <= 0.0:
		return false
	ai._start_skill(sim, u, source_id, u.id, u.position, false)
	return true


static func try_utility(ai, sim, u, scope: UtilityMoves) -> bool:
	var followup: Dictionary = sim.config.section("adventure_followups").get(u.form_id, {})
	for move_id in u.move_ids:
		if followup.get("style") == "pounce" and move_id == followup["source"]:
			continue # Howl needs to start near enough for both rushes.
		if ai._cooldown_left(u, move_id) > 0.0:
			continue
		var mv: Dictionary = sim.config.move(move_id)
		var setup_status := str(mv.get("adventure_setup_status", "")) if scope == UtilityMoves.ADVENTURE else ""
		if setup_status == "" and scope != UtilityMoves.ALL and String(move_id).begins_with("adventure_") != (scope == UtilityMoves.ADVENTURE):
			continue
		match String(mv.get("kind", "")):
			"heal":
				var tgt = _heal_target(sim, u, mv, SELF_HEAL_HP if String(mv.get("target", "self")) == "self" else ALLY_HEAL_HP)
				if tgt != null:
					ai._start_skill(sim, u, move_id, tgt.id, tgt.position, false)
					return true
			"status":
				var st = status_target(ai, sim, u, mv, setup_status)
				if st != null:
					ai._start_skill(sim, u, move_id, st.id, st.position, false)
					return true
			"melee", "projectile":
				# A shot or melee move without damage only carries its status: use it only on a target that can receive it.
				if float(mv.get("power", 0.0)) > 0.0 or String(mv.get("status", "")) == "":
					continue
				var e = _status_enemy_in_reach(sim, u, mv, String(mv["status"]))
				if e != null:
					ai._start_attack(sim, u, UnitTargeting.target_info(sim, e.id), move_id)
					return true
			"field":
				var tid := String(mv.get("terrain", ""))
				if tid == "" or tid == sim.terrain or sim.config.terrain(tid).is_empty():
					continue
				if not _engaged(sim, u):
					continue
				var tcfg: Dictionary = sim.config.terrain(tid)
				var good: bool = sim.config.terrain_type_multiplier(tid, u.type) > 1.0 or float(tcfg.get("heal_per_second_pct", 0.0)) > 0.0
				if good:
					ai._start_skill(sim, u, move_id, u.id, u.position, false)
					return true
	return false


static func _engaged(sim, u) -> bool:
	for e in sim.targetable_enemies(u.side):
		if u.position.distance_to(e.position) < ENGAGED_RANGE:
			return true
	return false


# Heal target: HP ratio below the threshold and within range.
static func _heal_target(sim, u, mv: Dictionary, threshold: float):
	var cand = null
	match String(mv.get("target", mv.get("status_target", "self"))):
		"self":
			cand = u
		"active_ally":
			cand = sim.get_active_unit(u.side)
		"ally":
			# Lowest HP ratio among itself and allies on the field; a teammate side's unit only counts within range.
			cand = u
			for a in sim.allied_on_field_units(u.side):
				if a.id == u.id:
					continue
				if a.side != u.side and u.position.distance_to(a.position) > float(mv.get("range", 0.0)) + a.radius + u.radius:
					continue
				if a.hp_ratio() < cand.hp_ratio():
					cand = a
	if cand == null or not cand.is_alive() or not cand.is_on_field() or cand.state == "entering":
		return null
	if cand.hp_ratio() >= threshold:
		return null
	if cand != u and u.position.distance_to(cand.position) > float(mv.get("range", 0.0)) + cand.radius + u.radius:
		return null
	return cand


# Whether a status would help: not present (or stacks left to add), no immunity and no immunity window. For hostile
# statuses the target must not be protected, and control never goes on top of another control.
static func status_useful(sim, o, sid: String, hostile: bool) -> bool:
	var def: Dictionary = sim.config.status_def(sid)
	if def.is_empty() or o == null or not o.is_alive() or sim.status_application_immune(o, sid):
		return false
	if o.has_status(sid):
		if String(def.get("refresh", "refresh_duration")) != "add_stack" or o.stacks_of(sid) >= maxi(1, int(def.get("max_stacks", 1))):
			return false
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and float(o.status_immune.get(tag, 0.0)) > TIME_EPSILON:
		return false
	if hostile and sim.is_protected(o):
		return false
	if hostile and String(def.get("control", "")) != "" and sim.control_status(o) != "":
		return false
	return true


# Nearest enemy in reach that the status would affect, for damage-free shots and melee moves.
static func _status_enemy_in_reach(sim, u, mv: Dictionary, sid: String):
	var best = null
	for e in sim.targetable_enemies(u.side):
		if not status_useful(sim, e, sid, true):
			continue
		var d: float = u.position.distance_to(e.position)
		if d - e.radius - u.radius <= float(mv.get("range", 0.0)) and (best == null or d < u.position.distance_to(best.position)):
			best = e
	return best


# Self-buffs are timed by the expected contact, so that the windup happens while approaching and most of the duration
# remains for the fight. Heals, taunts and other effects keep their usual conditions. Action pace and cooldowns are
# unchanged.
static func self_buff_ready(ai, sim, u, mv: Dictionary) -> bool:
	if not _engaged(sim, u):
		return false
	var def: Dictionary = sim.config.status_def(String(mv.get("status", "")))
	var stat := String(def.get("stat", ""))
	var stages := int(def.get("stage_delta", 0))
	var speed_buff: bool = (stat == "speed" and stages > 0) or float(def.get("speed_mult", 1.0)) > 1.0
	var defense_buff: bool = (stat == "defense" and stages > 0) or float(def.get("defense_mult", 1.0)) > 1.0 or float(def.get("damage_taken_mult", 1.0)) < 1.0
	var offensive_buff: bool = (stat in ["attack", "crit_stage"] and stages > 0) or float(def.get("attack_mult", 1.0)) > 1.0
	if not speed_buff and not defense_buff and not offensive_buff:
		return true
	var windup := maxf(0.0, float(mv.get("windup", 0.0)))
	if defense_buff and SkillReactions.protect_threat(sim, u, windup + 0.6):
		return true
	var eta := INF
	var speed: float = sim.effective_speed(u)
	if speed_buff:
		# A speed buff itself shortens the approach, so estimate with the boosted speed without touching the unit.
		speed *= maxf(float(def.get("speed_mult", 1.0)), 1.0 + float(maxi(0, stages)) * float((sim.config.section("combat").get("stat_stage_step", {}) as Dictionary).get("speed", 0.2)))
	for enemy in sim.targetable_enemies(u.side):
		var direction: Vector2 = (enemy.position - u.position).normalized()
		var closing: float = maxf(1.0, speed - enemy.velocity.dot(direction))
		for mid in u.move_ids:
			var attack: Dictionary = sim.config.move(mid)
			var kind := String(attack.get("kind", ""))
			if float(attack.get("power", 0.0)) <= 0.0 or kind not in ["melee", "dash", "projectile", "volley"]:
				continue
			if ai._movement_style(sim, u) in ["melee", "tank"] and ai._pick_move(sim, u, "melee") != "" and kind in ["projectile", "volley"]:
				continue
			var distance: float = u.position.distance_to(enemy.position)
			if kind in ["melee", "dash"]:
				distance -= u.radius + enemy.radius
			eta = minf(eta, maxf(0.0, distance - float(attack.get("range", 0.0))) / closing)
	if eta == INF:
		return false
	var beat: float = float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 2.35))) * sim.action_interval_multiplier(u)
	var duration: float = float(mv.get("duration", def.get("duration", 5.0)))
	if speed_buff and eta <= TIME_EPSILON:
		# Already in contact and able to attack: do not spend an action on a movement buff, except to escape at low HP or while
		# damaging moves are on a long cooldown.
		return u.hp_ratio() < float(u.ai_profile.get("retreat_hp_ratio", 0.3)) or UnitSteering.attack_wait(ai, sim, u) > beat
	return eta <= minf(beat, duration * 0.4) + windup


static func status_target(ai, sim, u, mv: Dictionary, setup_status: String = ""):
	var sid := String(mv.get("status", ""))
	match sim.status_target_type(mv):
		"enemy":
			var best = null
			for e in sim.targetable_enemies(u.side):
				if setup_status != "" and not e.has_status(setup_status):
					continue
				if not status_useful(sim, e, sid, true):
					continue
				if u.position.distance_to(e.position) <= float(mv.get("range", 0.0)) + e.radius + u.radius:
					if best == null or u.position.distance_to(e.position) < u.position.distance_to(best.position):
						best = e
			return best
		"self":
			return u if status_useful(sim, u, sid, false) and self_buff_ready(ai, sim, u, mv) else null
		"area_enemy":
			# Centred on the caster: use only if at least one enemy in range would be affected.
			var r: float = sim.status_area_radius(mv)
			for e in sim.targetable_enemies(u.side):
				if u.position.distance_to(e.position) <= r + e.radius + u.radius and status_useful(sim, e, sid, true):
					return u
			return null
		"area_ally":
			if not _engaged(sim, u):
				return null
			var r2: float = sim.status_area_radius(mv)
			for a in sim.allied_on_field_units(u.side):
				if a.state == "entering":
					continue
				if (a == u or u.position.distance_to(a.position) <= r2 + a.radius + u.radius) and status_useful(sim, a, sid, false):
					return u
			return null
		"ally":
			# Own side's ally first; without one, the nearest teammate side's unit in range.
			if not _engaged(sim, u):
				return null
			var own = null
			var mate = null
			for a in sim.allied_on_field_units(u.side):
				if a.id == u.id:
					continue
				if a.side == u.side:
					own = a
					break
				if u.position.distance_to(a.position) > float(mv.get("range", 0.0)) + a.radius + u.radius:
					continue
				if mate == null or u.position.distance_to(a.position) < u.position.distance_to(mate.position):
					mate = a
			var pick = own if own != null else mate
			if pick != null and status_useful(sim, pick, sid, false) and pick.state != "entering":
				return pick
	return null


static func try_partner_skill(ai, sim, u) -> bool:
	var move_id: String = u.partner_skill_id
	var mv: Dictionary = sim.config.move(move_id)
	if mv.is_empty():
		return false
	var last_call: bool = partner_last_call(sim, u, mv)
	var rng_px: float = float(mv.get("range", 0.0))
	match String(mv.get("kind", "")):
		"volley":
			var tgt = _nearest_enemy_within(sim, u, rng_px)
			if tgt != null:
				ai._start_skill(sim, u, move_id, tgt.id, tgt.position, true)
				return true
		"dash":
			var tgt2 = _preferred_enemy(ai, sim, u)
			if tgt2 != null:
				var edge: float = u.position.distance_to(tgt2.position) - u.radius - tgt2.radius
				if edge <= rng_px and (edge >= DASH_MIN_EDGE or last_call):
					ai._start_skill(sim, u, move_id, tgt2.id, tgt2.position, true)
					return true
		"guard":
			var a = sim.get_active_unit(u.side)
			if a != null and a.is_alive() and a.is_on_field() and a.state != "entering":
				if last_call or a.hp_ratio() < GUARD_ALLY_HP or _ally_under_pressure(sim, a):
					ai._start_skill(sim, u, move_id, a.id, a.position, true)
					return true
		"heal":
			var threshold := 1.0 if last_call else ALLY_HEAL_HP
			var h = _heal_target(sim, u, mv, threshold)
			if h != null:
				ai._start_skill(sim, u, move_id, h.id, h.position, true)
				return true
		"status":
			var s = status_target(ai, sim, u, mv)
			if s != null:
				ai._start_skill(sim, u, move_id, s.id, s.position, true)
				return true
		"field":
			var tid := String(mv.get("terrain", ""))
			if tid != "" and tid != sim.terrain and (last_call or _engaged(sim, u)):
				ai._start_skill(sim, u, move_id, u.id, u.position, true)
				return true
		"protect":
			var a2 = sim.get_active_unit(u.side)
			if last_call or SkillReactions.protect_threat(sim, u, float(mv.get("windup", 0.0)) + SkillReactions.PROTECT_MARGIN) \
					or (a2 != null and a2.is_on_field() and _ally_under_pressure(sim, a2)):
				ai._start_skill(sim, u, move_id, u.id, u.position, true)
				return true
		"melee", "projectile":
			# Damaging partner skill: nearest enemy in range.
			var tgt3 = _nearest_enemy_within(sim, u, rng_px + u.radius + 24.0)
			if tgt3 != null:
				ai._start_skill(sim, u, move_id, tgt3.id, tgt3.position, true)
				return true
	return false


# Last chance for the partner skill: little time left on the field, or not enough left to resolve it after one more
# regular action (windup + dash flight + margin). The skill can be used once and only resolves while the partner is
# on the field, so a badly timed regular attack would otherwise waste it.
static func partner_last_call(sim, u, mv: Dictionary) -> bool:
	if u.partner_time_left < PARTNER_LAST_CALL:
		return true
	var interval := 0.0
	for move_id in u.move_ids:
		var m: Dictionary = sim.config.move(move_id)
		interval = maxf(interval, float(m.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0))))
	interval *= sim.action_interval_multiplier(u)
	var need: float = float(mv.get("windup", 0.0)) + 2.0 * sim.tick_delta + PARTNER_RESOLVE_EPSILON
	if String(mv.get("kind", "")) == "dash":
		need += float(mv.get("range", 0.0)) / maxf(1.0, float(mv.get("dash_speed", 400.0)))
	return u.partner_time_left - interval < need


# The last chance for a guard has come but the active unit is still entering. Do not start a regular action now, as its
# interval could outlast the partner; guard as soon as the entry ends.
static func partner_holding_for_guard(sim, u) -> bool:
	if not u.is_partner or u.partner_skill_used:
		return false
	var mv: Dictionary = sim.config.move(u.partner_skill_id)
	if String(mv.get("kind", "")) != "guard" or not partner_last_call(sim, u, mv):
		return false
	var a = sim.get_active_unit(u.side)
	return a != null and a.is_alive() and a.state == "entering"


static func _nearest_enemy_within(sim, u, reach: float):
	var best = null
	var bd := INF
	for e in sim.targetable_enemies(u.side):
		var d: float = u.position.distance_to(e.position)
		if d <= reach and (d < bd or (sim.is_taunting(e) and best != null and not sim.is_taunting(best))):
			bd = d
			best = e
	return best


static func _preferred_enemy(ai, sim, u):
	var t: Dictionary = UnitTargeting.target_info(sim, String(ai._mem(u)["target"]))
	if not t.is_empty() and t["unit"] != null and bool(t["attackable"]):
		return t["unit"]
	return _nearest_enemy_within(sim, u, INF)


# An enemy is winding up or channelling a signature, a projectile is flying at the ally, or an enemy is close.
static func _ally_under_pressure(sim, a) -> bool:
	for e in sim.targetable_enemies(a.side):
		if e.state == "channeling" or (e.state == "attacking" and e.target_id == a.id):
			return true
		if e.position.distance_to(a.position) < a.radius + e.radius + 60.0:
			return true
	for p in sim.projectiles:
		if not sim.same_team(String(p["side"]), a.side) and String(p.get("target_id", "")) == a.id:
			return true
	return false
