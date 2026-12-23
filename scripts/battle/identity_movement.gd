extends RefCounted

# Forced and special movement of combat identities: knockback, bursts, side steps, blinks, and the line-of-fire checks they need.
# The motion in progress is stored in the unit's identity_state.

const TIME_EPSILON := 0.000001


static func tick_motion(identity, sim, u, dt: float) -> void:
	var m: Dictionary = identity._st(u, "motion")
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


# Forced movement (knockback or own burst): `distance` pixels along dir at constant speed over `duration` seconds, at most
# motion_duration_max; 0 = instant. Clamped to the border every tick. Channelling units are not knocked back, and a
# dashing target loses its dash unresolved. Emits knockback.
static func push(identity, sim, target, source, dir: Vector2, distance: float, duration: float, kind: String, delay: float = 0.0, move_id := "") -> void:
	if target == null or distance <= 0.0 or not target.is_on_field() or not target.is_alive():
		return
	if target.state == "channeling" and kind != "beam_recoil":
		return
	var dur := clampf(duration, 0.0, identity.lim(sim, "motion_duration_max"))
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


static func _emit_knockback(sim, target, source_id: String, offset: Vector2, duration: float, kind: String, move_id := "") -> Vector2:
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
static func can_self_move(sim, u) -> bool:
	return not sim.is_incapacitated(u) and sim.effective_speed(u) > 0.01 and u.state != "channeling"


static func self_dash(identity, sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = identity._ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), identity.lim(sim, "self_dash_max"))
	var to_t: Vector2 = (t.position - u.position) if t != null else u.facing
	var fwd: Vector2 = to_t.normalized() if to_t.length_squared() > 0.0001 else u.facing
	var dir := fwd
	match String(ef.get("dir", "toward")):
		"away":
			dir = -fwd
		"strafe":
			dir = _side_dir(identity, sim, u, fwd, dist)
		"behind_target":
			if t == null:
				return
			var dest: Vector2 = t.position + fwd * (t.radius + u.radius + identity.CONTACT_GAP)
			dist = minf(u.position.distance_to(dest), identity.lim(sim, "self_dash_max"))
			var dv: Vector2 = dest - u.position
			dir = dv.normalized() if dv.length_squared() > 0.0001 else fwd
		_:
			if t != null:
				dist = minf(dist, maxf(0.0, u.position.distance_to(t.position) - u.radius - t.radius - identity.CONTACT_GAP))
	push(identity, sim, u, u, dir, dist, float(ef.get("duration", 0.25)), "self_dash")
	out["to"] = sim.arena.clamp_unit(u.position + dir * dist, u.radius)


# Sidestep direction, perpendicular to fwd: the side that ends farther from a wall, alternating on a tie (strafe_sign in
# identity_state).
static func _side_dir(identity, sim, u, fwd: Vector2, dist: float) -> Vector2:
	var perp := Vector2(-fwd.y, fwd.x)
	var sign := float(identity._st(u, "timers").get("@strafe_sign", 1.0))
	var a: Vector2 = u.position + perp * sign * dist
	var b: Vector2 = u.position - perp * sign * dist
	var ca: Vector2 = sim.arena.clamp_unit(a, u.radius)
	var cb: Vector2 = sim.arena.clamp_unit(b, u.radius)
	var la: float = ca.distance_to(u.position)
	var lb: float = cb.distance_to(u.position)
	var pick := sign
	if lb > la + 1.0:
		pick = -sign
	identity._st(u, "timers")["@strafe_sign"] = -pick
	return perp * pick


static func blink(identity, sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = identity._ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), identity.lim(sim, "blink_max"))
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
			var perp: Vector2 = _side_dir(identity, sim, u, fwd, dist)
			dest = t.position + perp * maxf(dist, t.radius + u.radius + identity.CONTACT_GAP)
		"behind_target":
			if t == null:
				return
			dest = t.position + fwd * (t.radius + u.radius + identity.CONTACT_GAP)
			if from.distance_to(dest) > identity.lim(sim, "blink_max"):
				return
		"line_of_fire":
			if t == null:
				return
			dest = _line_of_fire_point(sim, u, t, dist)
		_:
			return
	out["to"] = blink_to(identity, sim, u, dest, mode)


static func blink_to(identity, sim, u, point: Vector2, mode: String) -> Vector2:
	var from: Vector2 = u.position
	var dest: Vector2 = sim.arena.clamp_unit(point, u.radius)
	if from.distance_to(dest) > identity.lim(sim, "blink_max") + 0.5:
		dest = from + (dest - from).normalized() * identity.lim(sim, "blink_max")
	sim.cancel_dash(u)
	u.position = dest
	u.identity_state["motion"] = {}
	identity._last_pos[u.id] = dest
	sim.emit_event("blink", {"unit_id": u.id, "side": u.side, "from": from, "to": dest, "mode": mode})
	return dest


# Best of 12 points on a circle of radius dist around the unit: no other enemy body between it and the target, and an edge
# distance closest to preferred_range.
static func _line_of_fire_point(sim, u, t, dist: float) -> Vector2:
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
