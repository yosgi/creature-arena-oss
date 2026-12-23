extends RefCounted

# Answers an enemy move with a move: beam against beam, evasion skills, cutting shots, breaking a hold, protecting, and the
# counterattack that a clean defence opens.
const ThreatDodging := preload("res://scripts/battle/threat_dodging.gd")
const UnitSteering := preload("res://scripts/battle/unit_steering.gd")
const UnitTargeting := preload("res://scripts/battle/unit_targeting.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")

const TIME_EPSILON := 0.000001

const SKILL_EVADE_LEAD := 0.19
const SKILL_EVADE_GRACE := 0.22
const DEFENSE_REPLY_WINDOW := 0.85
const DEFENSE_REPLY_PAUSE := 0.15
const DEFENSE_REPLY_STEP := 28.0
const DASH_COUNTER_GRACE := 0.65
# Protect when the threat lands within the protect windup + this many seconds.
const PROTECT_MARGIN := 0.2
# Ignore enemy moves weaker than this power, so protection is not wasted on light attacks.
const PROTECT_MIN_POWER := 12.0


# A beam user can challenge another beam during its visible windup, when the
# two lanes and release timings will meet. Slow beams still need an early read.
static func try_beam_reply(ai, sim, u) -> bool:
	var lanes: Array = []
	for move_id in u.move_ids:
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		if profile.get("kind") != "beam" or ai._cooldown_left(u, move_id) > TIME_EPSILON:
			continue
		if lanes.is_empty():
			lanes = _incoming_beams(sim, u)
			if lanes.is_empty():
				return false
		var move: Dictionary = sim.config.move(move_id)
		var release := float(move.get("windup", 0.0)) + float(profile["delay"])
		for opposing in lanes:
			if absf(release - float(opposing["time_left"])) > AttackPatterns.BEAM_CLASH_WINDOW:
				continue
			var enemy = sim.units.get(opposing["unit_id"])
			if enemy == null or not enemy.is_targetable() or sim.is_incapacitated(enemy):
				continue
			var lane := AttackPatterns.beam_lane(sim, u, u.position.direction_to(enemy.position), move, profile)
			if AttackPatterns.beam_contact(lane, opposing).x < 0.0:
				continue
			ai._start_attack(sim, u, UnitTargeting.target_info(sim, enemy.id), move_id, true)
			return true
	return false


static func _incoming_beams(sim, u) -> Array:
	var lanes: Array = []
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id:
			continue
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		if profile.get("kind") != "beam":
			continue
		var beam := AttackPatterns.beam_lane(sim, enemy, enemy.facing, sim.config.move(enemy.current_move_id), profile)
		if sim.telegraph_depth(beam, u.position, u.radius) > 0.0:
			beam["time_left"] = enemy.action_time_left + float(profile["delay"])
			beam["unit_id"] = enemy.id
			beam["move_id"] = enemy.current_move_id
			lanes.append(beam)
	for tele in sim.telegraphs:
		if sim.same_team(u.side, tele["side"]) or (tele.get("pattern") != "beam" and not sim._is_guardable_beam(tele)):
			continue
		if sim.telegraph_depth(tele, u.position, u.radius) > 0.0:
			lanes.append(tele)
	return lanes


# Active dodges choose a reachable side of the incoming line before committing.
static func try_skill_evasion(ai, sim, u) -> bool:
	for move_id in u.move_ids:
		var move: Dictionary = sim.config.move(move_id)
		var distance := float(move.get("evade_distance", 0.0))
		if distance <= 0.0 or ai._cooldown_left(u, move_id) > TIME_EPSILON or not sim.identity.can_self_move(sim, u):
			continue
		if u.action_cooldown > float(move.get("evade_action_grace", SKILL_EVADE_GRACE)):
			continue
		var windup := float(move["windup"])
		var slide := 0.0 if bool(move.get("evade_blink", false)) else float(move.get("evade_slide_seconds", ai.SKILL_EVADE_SLIDE))
		var ready: float = windup + slide + sim.tick_delta
		var horizon := ready + SKILL_EVADE_LEAD
		for lane in _incoming_beams(sim, u):
			var time_left := float(lane["time_left"])
			if time_left > horizon or time_left < ready:
				continue
			var landing := _evasion_landing(sim, u, lane, distance)
			if landing != u.position:
				remember_evasion(ai, sim, u, move_id, move, String(lane["unit_id"]), String(lane["move_id"]))
				ai._start_skill(sim, u, move_id, u.id, landing, false)
				return true
		for warning in sim.telegraphs:
			if warning.get("shape") != "circle" or sim.same_team(u.side, warning["side"]):
				continue
			var time_left := float(warning["time_left"])
			if time_left < ready or time_left > horizon or sim.telegraph_depth(warning, u.position, u.radius) <= 0.0:
				continue
			var threat: Dictionary = sim.config.move(warning["move_id"])
			if float(threat.get("power", 0.0)) <= 0.0:
				continue
			var landing := _evasion_landing(sim, u, warning, distance)
			if landing != u.position:
				ai._start_skill(sim, u, move_id, u.id, landing, false)
				return true
		var contact_landing := _evade_contact_windup(ai, sim, u, distance, ready, horizon)
		if contact_landing != u.position:
			ai._start_skill(sim, u, move_id, u.id, contact_landing, false)
			return true
		for shot in sim.projectiles:
			if shot["ended"] or sim.same_team(u.side, shot["side"]):
				continue
			var velocity: Vector2 = shot["velocity"]
			var speed := velocity.length()
			if speed < 1.0:
				continue
			var from: Vector2 = shot["position"]
			var direction := velocity / speed
			var length := minf(float(shot["travel_left"]), speed * horizon)
			var padding := float(shot.get("hit_radius", 0.0))
			var time_hit: float = sim._segment_circle_t(from, from + direction * length, u.position, u.radius + padding) * length / speed
			if time_hit < ready:
				continue
			var lane := {"shape": "line", "origin": from, "direction": direction, "length": length, "width": padding * 2.0}
			var landing := _evasion_landing(sim, u, lane, distance)
			if landing == u.position:
				continue
			var origins: Dictionary = shot.get("dodge_origins", {})
			origins[u.id] = u.position
			shot["dodge_origins"] = origins
			remember_evasion(ai, sim, u, move_id, move, String(shot["owner_id"]), String(shot["id"]))
			ai._start_skill(sim, u, move_id, u.id, landing, false)
			return true
	return false


# A committed charge or a close swing can give a short-ranged fighter an
# escape window, even in a duel with no incoming projectiles.
static func _evade_contact_windup(ai, sim, u, distance: float, ready: float, horizon: float) -> Vector2:
	for enemy in sim.targetable_enemies(u.side):
		if enemy.state != "attacking" or enemy.target_id != u.id or enemy.action_time_left <= TIME_EPSILON:
			continue
		var threat: Dictionary = sim.config.move(enemy.current_move_id)
		if float(threat.get("power", 0.0)) < PROTECT_MIN_POWER:
			continue
		var profile: Dictionary = sim.config.attack_pattern(enemy.form_id, enemy.current_move_id)
		var time_left: float = enemy.action_time_left
		var warning := {}
		match String(threat.get("kind", "")):
			"melee":
				if profile.is_empty():
					warning = {"shape": "circle", "center": enemy.position, "radius": sim.melee_reach(threat) + enemy.radius}
				elif profile.get("kind") in AttackPatterns.CONTACT:
					warning = AttackPatterns.area(enemy.position, enemy.facing, enemy.radius, threat, profile)
			"dash":
				if float(profile.get("recovery", threat.get("dash_miss_recovery", 0.0))) <= 0.0:
					continue
				var offset: Vector2 = u.position - enemy.position
				var clearance: float = enemy.radius + ai.DASH_HIT_EDGE * 0.5
				var gap: float = offset.dot(enemy.facing) - clearance - u.radius
				var speed: float = float(threat.get("dash_speed", 400.0))
				time_left += maxf(0.0, gap) / maxf(1.0, speed)
				warning = {"shape": "line", "origin": enemy.position, "direction": enemy.facing,
					"length": float(profile.get("distance", threat["range"])), "width": clearance * 2.0}
		if warning.is_empty() or time_left < ready or time_left > horizon or sim.telegraph_depth(warning, u.position, u.radius) <= 0.0:
			continue
		var landing := _evasion_landing(sim, u, warning, distance)
		if landing != u.position:
			return landing
	return u.position


static func _evasion_landing(sim, u, lane: Dictionary, distance: float) -> Vector2:
	var headings: Array[Vector2] = []
	if lane.get("shape") in ["circle", "cone"]:
		var away: Vector2 = Vector2(lane["center"]).direction_to(u.position)
		if away.is_zero_approx():
			away = -u.facing
		headings = [away, away.rotated(PI / 3.0), away.rotated(-PI / 3.0)]
	else:
		var sideways := Vector2(lane["direction"]).orthogonal()
		if (u.position - lane["origin"]).dot(sideways) < 0.0:
			sideways = -sideways
		headings = [sideways, -sideways]
	for heading in headings:
		var stop: Vector2 = sim.arena.clamp_unit(u.position + heading * distance, u.radius)
		if u.position.distance_to(stop) > 1.0 and sim.telegraph_depth(lane, stop, u.radius) < -2.0 \
				and not sim.arena.is_unit_blocked(stop, u.radius):
			return stop
	return u.position


static func try_break_enemy_hold(ai, sim, u) -> bool:
	for effect: Dictionary in sim.ultimate_effects:
		var tether: bool = effect.get("pattern") == ReactionObjects.TETHER
		if tether:
			if effect.get("cut", false) or effect["target_id"] != u.id:
				continue
		elif effect.get("pattern") != "toss" or effect.get("rescued", false) \
				or not sim.config.move(effect["move_id"]).get("ally_can_break_grab", false):
			continue
		else:
			var victim = sim.units.get(effect.get("grabbed_id", ""))
			if victim == null or victim.id == u.id or not sim.same_team(u.side, victim.side):
				continue
		var owner = sim.units.get(effect["owner_id"])
		if owner == null or not owner.is_targetable() or sim.is_protected(owner) or sim.same_team(u.side, owner.side):
			continue
		var time_left: float = float(effect["duration"]) - float(effect["age"]) - sim.tick_delta
		var target: Dictionary = UnitTargeting.target_info(sim, owner.id)
		var move: String = ai._attack_choice(sim, u, target, time_left, tether)
		if not move.is_empty():
			ai._start_attack(sim, u, target, move, true, "cut_tether" if tether else "rescue")
			return true
	return false


# Use a committed swing when a light shot will be inside its blade arc at
# release and would otherwise reach this unit. The same cooldown pays for it.
static func try_cut_projectiles(ai, sim, u) -> bool:
	if sim.projectiles.is_empty():
		return false
	var parries: Array = u.move_ids.duplicate()
	for mid in u.move_ids:
		var follow := String(sim.config.move(mid).get("defense_followup", ""))
		if follow != "" and u.move_ids.has(follow) and ai._cooldown_left(u, follow) <= DEFENSE_REPLY_WINDOW:
			parries.erase(mid)
			parries.push_front(mid)
			break
	for move_id in parries:
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		if int(profile.get("clear", 0)) <= 0 or ai._cooldown_left(u, move_id) > TIME_EPSILON:
			continue
		var move: Dictionary = sim.config.move(move_id)
		var windup := float(move.get("windup", 0.0))
		for p in sim.projectiles:
			if p["ended"] or sim.same_team(u.side, p["side"]) or int(p.get("weight", 1)) != 1 or p.get("signature_cast_id", "") != "":
				continue
			var velocity: Vector2 = p["velocity"]
			if velocity.length_squared() < 1.0:
				continue
			var start: Vector2 = p["position"]
			var remaining: float = minf(float(p["travel_left"]), velocity.length() * (windup + 0.32))
			var to := start + velocity.normalized() * remaining
			var hit_radius: float = u.radius + float(p.get("hit_radius", 0.0))
			var guard_margin := 11.0 if int(profile["clear"]) >= 3 else 4.0
			var t_hit: float = sim._segment_circle_t(start, to, u.position, hit_radius)
			if t_hit >= 0.0 and t_hit * remaining < velocity.length() * windup:
				continue
			if (u.position - start).dot(velocity) <= 0.0 or sim._segment_circle_t(start, to, u.position, hit_radius + guard_margin) < 0.0:
				continue
			var aim := start + velocity * windup
			var heading: Vector2 = u.position.direction_to(aim)
			var area := AttackPatterns.area(u.position, heading, u.radius, move, profile)
			if sim.telegraph_depth(area, aim, 2.0) <= 0.0:
				continue
			ai._start_attack(sim, u, {"id": u.target_id, "pos": aim}, move_id)
			return true
	return false


# A follow-up spends its own move cooldown. The defensive action earns one
# earlier decision only after the cut or dodge has actually succeeded.
static func remember_evasion(ai, sim, u, move_id: String, move: Dictionary, enemy_id: String, threat: String) -> void:
	if not move.has("defense_followup"):
		return
	ai._mem(u)["skill_evasion"] = {"source": enemy_id, "threat": threat, "origin": u.position,
		"move": String(move["defense_followup"]), "evade_move": move_id, "expires": sim.elapsed + 0.8,
		"cooldown_reduction": float(move.get("dodge_reply_cooldown_reduction", 0.0))}


static func note_skill_evasion_moved(ai, u) -> void:
	var attempt: Dictionary = ai._mem(u).get("skill_evasion", {})
	if not attempt.is_empty():
		attempt["moved"] = true


static func note_beam_passed(ai, sim, u, lane: Dictionary) -> void:
	var attempt: Dictionary = ai._mem(u).get("skill_evasion", {})
	if attempt.is_empty() or attempt["source"] != lane["unit_id"] or attempt["threat"] != lane["move_id"]:
		return
	if sim.telegraph_depth(lane, Vector2(attempt["origin"]), u.radius) > 0.0 \
			and sim.telegraph_depth(lane, u.position, u.radius) <= 0.0:
		note_skill_dodge(ai, sim, u, String(lane["unit_id"]), String(lane["move_id"]), lane["direction"])


static func note_skill_dodge(ai, sim, u, enemy_id: String, threat: String, direction := Vector2.ZERO) -> void:
	var attempt: Dictionary = ai._mem(u).get("skill_evasion", {})
	if attempt.is_empty() or attempt["source"] != enemy_id or attempt["threat"] != threat:
		return
	ai._mem(u).erase("skill_evasion")
	if bool(attempt.get("moved", false)) and sim.elapsed <= float(attempt["expires"]) and u.position.distance_to(attempt["origin"]) >= 20.0:
		var move_id := String(attempt["move"])
		var reduction := float(attempt.get("cooldown_reduction", 0.0))
		if reduction > 0.0 and u.move_ids.has(move_id):
			u.move_cooldowns[move_id] = maxf(0.0, ai._cooldown_left(u, move_id) - reduction)
		note_defense_followup(ai, sim, u, enemy_id, move_id, "sidestep")
		sim.emit_event("skill_dodge_confirmed", {"unit_id": u.id, "side": u.side, "move_id": attempt["evade_move"],
			"position": attempt["origin"], "landing": u.position, "direction": direction, "reply_move_id": move_id})


static func note_defense_followup(ai, sim, u, enemy_id: String, move_id: String, reason: String) -> void:
	if not u.move_ids.has(move_id):
		return
	ai._mem(u)["defense_followup"] = {"target": enemy_id, "move": move_id, "reason": reason,
		"ready": sim.elapsed + DEFENSE_REPLY_PAUSE, "expires": sim.elapsed + DEFENSE_REPLY_WINDOW}


static func try_defense_followup(ai, sim, u, dt: float, can_move: bool) -> bool:
	var mem: Dictionary = ai._mem(u)
	var follow: Dictionary = mem.get("defense_followup", {})
	if follow.is_empty():
		return false
	var mid := String(follow["move"])
	var enemy = sim.units.get(follow["target"])
	if sim.elapsed > float(follow["expires"]) or not u.move_ids.has(mid) or enemy == null \
			or not enemy.is_targetable() or sim.same_team(u.side, enemy.side) or sim.is_protected(enemy):
		mem.erase("defense_followup")
		return false
	if sim.elapsed < float(follow["ready"]) or ai._cooldown_left(u, mid) > TIME_EPSILON or not can_move:
		return false
	if sim.estimate_damage(u, enemy, mid, u.is_partner) <= 0.0:
		mem.erase("defense_followup")
		return false
	var move: Dictionary = sim.config.move(mid)
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, mid)
	var offset: Vector2 = enemy.position - u.position
	var distance := offset.length()
	var melee: bool = move.get("kind") == "melee"
	if melee:
		distance -= u.radius + enemy.radius
	var gap := distance - AttackPatterns.reach(profile, move)
	if gap <= 0.0:
		mem.erase("defense_followup")
		ai._start_attack(sim, u, UnitTargeting.target_info(sim, enemy.id), mid, true, String(follow["reason"]))
		return true
	var step := gap + 2.0
	if melee and step <= DEFENSE_REPLY_STEP and sim.effective_speed(u) * (float(follow["expires"]) - sim.elapsed) >= step \
			and not UnitSteering.goal_in_telegraph(ai, sim, u, u.position + offset.normalized() * step):
		sim.set_unit_state(u, "approaching", enemy.id)
		UnitSteering.steer(ai, sim, u, offset.normalized(), 1.2, step, dt)
		return true
	return false


static func note_melee_miss(ai, defender, attacker) -> void:
	var mem: Dictionary = ai._mem(defender)
	var slip: Dictionary = mem["seen"].get("melee:" + attacker.id, {})
	if bool(slip.get("used", false)):
		mem["riposte"] = attacker.id


static func try_riposte(ai, sim, u, dt: float, can_move: bool) -> bool:
	var mem: Dictionary = ai._mem(u)
	var enemy_id := str(mem["riposte"])
	if enemy_id == "":
		return false
	var enemy = sim.units.get(enemy_id)
	if enemy == null or not enemy.is_targetable() or enemy.state != "recovering":
		mem["riposte"] = ""
		return false
	return try_counter(ai, sim, u, UnitTargeting.target_info(sim, enemy_id), dt, can_move, true)


static func try_counter(ai, sim, u, t: Dictionary, dt: float, can_move: bool, riposte: bool = false) -> bool:
	var enemy = t.get("unit")
	if enemy == null or enemy.state != "recovering":
		return false
	var speed_role: bool = u.role in ["speedster", "attacker"]
	var close_duel: bool = sim.is_close_melee_duel(u, enemy)
	if not speed_role and not close_duel:
		return false
	# Faster roles can answer their own evasion a little early. Move-specific
	# cooldowns still apply, and other roles can answer with ready attacks.
	var grace := DASH_COUNTER_GRACE if enemy.target_id == u.id and (speed_role or (close_duel and u.move_style == "melee")) else TIME_EPSILON
	if riposte:
		grace = maxf(grace, 0.9)
	if u.action_cooldown > grace or sim.is_protected(enemy):
		return false
	var mid: String = ai._attack_choice(sim, u, t, enemy.action_time_left, riposte)
	if mid != "":
		ai._mem(u)["riposte"] = ""
		ai._start_attack(sim, u, t, mid, true)
		return true
	if not can_move or not close_duel or enemy.target_id != u.id:
		return false
	var offset: Vector2 = enemy.position - u.position
	var gap: float = offset.length() - enemy.radius - u.radius
	var speed: float = sim.effective_speed(u) * 1.28
	if speed <= TIME_EPSILON or gap <= 0.0:
		return false
	for move_id in u.move_ids:
		var move: Dictionary = sim.config.move(move_id)
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
		var reach: float = sim.melee_reach(move) if profile.is_empty() else AttackPatterns.reach(profile, move)
		var step: float = gap - reach + 2.0
		var time := step / speed + float(move.get("windup", 0.0)) + dt
		if String(move.get("kind", "")) != "melee" or (not profile.is_empty() and profile.get("kind") not in AttackPatterns.CONTACT) or step <= 0.0 or time > enemy.action_time_left:
			continue
		if ai._cooldown_left(u, move_id) > step / speed or sim.estimate_damage(u, enemy, move_id, u.is_partner) <= 0.0:
			continue
		sim.set_unit_state(u, "approaching", enemy.id)
		UnitSteering.steer(ai, sim, u, offset.normalized(), 1.28, step, dt)
		return true
	return false


# Uses a ready protect move when a threat lands within its windup + PROTECT_MARGIN seconds: a warned signature area over
# this unit, the end of an enemy melee or dash windup aimed at it, or a projectile about to hit.
static func try_protect(ai, sim, u) -> bool:
	if u.is_partner:
		return false
	for move_id in u.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		if String(mv.get("kind", "")) != "protect" or ai._cooldown_left(u, move_id) > 0.0:
			continue
		if not ai._status_useful(sim, u, String(mv.get("status", "protect")), false):
			continue
		if protect_threat(sim, u, float(mv.get("windup", 0.0)) + PROTECT_MARGIN):
			ai._start_skill(sim, u, move_id, u.id, u.position, false)
			return true
	return false


static func protect_threat(sim, u, lead: float) -> bool:
	for t in sim.telegraphs:
		if sim.same_team(String(t["side"]), u.side):
			continue
		if String(sim.config.move(String(t["move_id"])).get("ultimate_target", "")) == "time_room":
			continue
		if float(t["time_left"]) <= lead and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	for e in sim.targetable_enemies(u.side):
		if e.state != "attacking" or e.target_id != u.id or e.current_move_id == "":
			continue
		var mv: Dictionary = sim.config.move(e.current_move_id)
		if float(mv.get("power", 0.0)) < PROTECT_MIN_POWER:
			continue
		var k := String(mv.get("kind", ""))
		if (k == "melee" or k == "dash") and e.action_time_left <= lead:
			return true
	for p in sim.projectiles:
		if sim.same_team(String(p["side"]), u.side):
			continue
		var v: Vector2 = p["velocity"]
		var vv: float = v.length_squared()
		if vv < 0.000001:
			continue
		var rel: Vector2 = u.position - Vector2(p["position"])
		var tt: float = rel.dot(v) / vv
		if tt < 0.0 or tt > lead:
			continue
		if (rel - v * tt).length() <= u.radius + ThreatDodging.DODGE_MARGIN and float(sim.config.move(String(p["move_id"])).get("power", 0.0)) >= PROTECT_MIN_POWER:
			return true
	return false
