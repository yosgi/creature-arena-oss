extends RefCounted

# Bounded, deterministic planning from visible positions/velocities and warnings.
# No RNG, damage rolls, card use, or new persistent simulation state here.
const PROFILES := {
	"attacker": {"notice": 0.92, "react_min": 0.30, "react_max": 0.65, "lead": 0.45},
	"speedster": {"notice": 0.96, "react_min": 0.22, "react_max": 0.48, "lead": 0.80},
	"all_rounder": {"notice": 0.86, "react_min": 0.38, "react_max": 0.75, "lead": 0.65},
	"defender": {"notice": 0.82, "react_min": 0.48, "react_max": 0.85, "lead": 0.40},
	"supporter": {"notice": 0.92, "react_min": 0.34, "react_max": 0.68, "lead": 0.35},
}
const PLAN_SECONDS := 0.24
const MAX_LEAD_PX := 85.0
const MAX_ZONES := 8
const MAX_SHOTS := 12

static func profile(u) -> Dictionary:
	var p: Dictionary = PROFILES.get(u.role, PROFILES["all_rounder"]).duplicate()
	# Existing individual mobility tendencies influence warning response too.
	var agility: float = clampf(float(u.ai_profile.get("strafe_bias", 0.4)), 0.0, 1.0)
	p["react_min"] = maxf(0.15, float(p["react_min"]) - (agility - 0.4) * 0.12)
	p["react_max"] = maxf(float(p["react_min"]), float(p["react_max"]) - (agility - 0.4) * 0.12)
	return p

static func observed_position(sim, enemy, seconds: float) -> Vector2:
	var velocity: Vector2 = enemy.velocity.limit_length(sim.effective_speed(enemy))
	if enemy.state in ["attacking", "recovering", "channeling", "hurt", "entering"] or sim.is_incapacitated(enemy):
		velocity = Vector2.ZERO
	var delta: Vector2 = (velocity * maxf(0.0, seconds)).limit_length(MAX_LEAD_PX)
	return sim.arena.clamp_to_bounds(enemy.position + delta, enemy.radius)

static func intercept_position(sim, u, enemy, reach: float) -> Vector2:
	var relative: Vector2 = enemy.position - u.position
	if relative.length() <= reach + 10.0:
		return enemy.position # Never abandon an available contact attack to lead.
	var speed: float = sim.effective_speed(u)
	if speed <= 0.001:
		return enemy.position
	var velocity: Vector2 = enemy.velocity.limit_length(sim.effective_speed(enemy))
	var a := velocity.length_squared() - speed * speed
	var b := 2.0 * (relative.dot(velocity) - speed * reach)
	var c := relative.length_squared() - reach * reach
	var seconds := maxf(0.0, relative.length() - reach) / speed
	# Earliest positive solution of |relative + velocity*t| = reach + speed*t.
	if absf(a) < 0.001:
		if b < -0.001:
			seconds = -c / b
	else:
		var discriminant := b * b - 4.0 * a * c
		if discriminant >= 0.0:
			var t1 := (-b - sqrt(discriminant)) / (2.0 * a)
			var t2 := (-b + sqrt(discriminant)) / (2.0 * a)
			if t1 > 0.0 and t2 > 0.0:
				seconds = minf(t1, t2)
			elif maxf(t1, t2) > 0.0:
				seconds = maxf(t1, t2)
	return observed_position(sim, enemy, minf(seconds, float(profile(u)["lead"])))

static func hazards(sim, u, seen: Dictionary, primary_id: String = "") -> Dictionary:
	var zones: Array = []
	for tele in sim.telegraphs:
		if sim.same_team(String(tele["side"]), u.side):
			continue
		var info: Dictionary = seen.get(String(tele["id"]), {})
		if not bool(info.get("react", false)) or sim.tick < int(info.get("at_tick", sim.tick + 1)):
			continue
		var source = sim.units.get(String(tele["unit_id"]))
		var damage: float = sim.estimate_damage(source, u, String(tele["move_id"]), false)
		var mv: Dictionary = sim.config.move(String(tele["move_id"]))
		# Zero-damage hostile controls still matter; harmless support warnings do not.
		if damage <= 0.0 and String(mv.get("status", "")) == "":
			continue
		zones.append({"tele": tele, "weight": maxf(8.0, damage)})
	zones.sort_custom(func(a, b):
		if String(a.tele.id) == primary_id or String(b.tele.id) == primary_id:
			return String(a.tele.id) == primary_id and String(b.tele.id) != primary_id
		return float(a.tele.time_left) < float(b.tele.time_left))
	if zones.size() > MAX_ZONES:
		zones.resize(MAX_ZONES)
	var shots: Array = []
	for shot in sim.projectiles:
		if sim.same_team(String(shot["side"]), u.side):
			continue
		var pos: Vector2 = shot["position"]
		var velocity: Vector2 = shot["velocity"]
		var seconds: float = (u.position - pos).dot(velocity) / maxf(0.001, velocity.length_squared())
		if seconds < 0.0 or seconds > 0.9 or pos.distance_to(u.position) > velocity.length() * 0.9 + u.radius:
			continue
		shots.append({"shot": shot, "arrival": seconds})
	shots.sort_custom(func(a, b): return float(a.arrival) < float(b.arrival))
	if shots.size() > MAX_SHOTS:
		shots.resize(MAX_SHOTS)
	return {"zones": zones, "shots": shots}

static func path_cost(sim, u, goal: Vector2, horizon: float, dangers: Dictionary) -> float:
	var cost := 0.0
	var delta: Vector2 = goal - u.position
	for item in dangers.zones:
		var tele: Dictionary = item.tele
		var left := maxf(0.0, float(tele["time_left"]))
		var point: Vector2 = u.position + delta * clampf(left / maxf(0.001, horizon), 0.0, 1.0)
		if sim.telegraph_depth(tele, point, u.radius + 4.0) > 0.0:
			cost += float(item.weight) * (1.0 if left <= horizon else 0.35)
	for item in dangers.shots:
		var shot: Dictionary = item.shot
		var velocity: Vector2 = shot["velocity"]
		var relative: Vector2 = u.position - Vector2(shot["position"])
		var relative_velocity := delta / maxf(0.001, horizon) - velocity
		var lifetime: float = minf(horizon, float(shot["travel_left"]) / maxf(0.001, velocity.length()))
		var nearest := clampf(-relative.dot(relative_velocity) / maxf(0.001, relative_velocity.length_squared()), 0.0, lifetime)
		var radius: float = u.radius + maxf(4.0, float(shot.get("hit_radius", 0.0)))
		if (relative + relative_velocity * nearest).length() < radius:
			cost += 12.0
	# Penalize a route through a body; actual movement still uses soft separation.
	for other in sim.all_on_field_units():
		if other.id == u.id:
			continue
		var fraction := clampf((other.position - u.position).dot(delta) / maxf(0.001, delta.length_squared()), 0.0, 1.0)
		if (u.position + delta * fraction).distance_to(other.position) < u.radius + other.radius:
			cost += 5.0
	return cost

static func escape_plan(sim, u, primary: Dictionary, seen: Dictionary, heading: Vector2) -> Dictionary:
	var horizon := clampf(float(primary["time_left"]) - 0.04, sim.tick_delta, 2.5)
	var dangers := hazards(sim, u, seen, String(primary["id"]))
	var stay := path_cost(sim, u, u.position, horizon, dangers)
	var best_cost := stay
	var goal: Vector2 = u.position
	var speed: float = sim.effective_speed(u)
	for i in 16:
		var direction := Vector2.RIGHT.rotated(TAU * float(i) / 16.0)
		# Account for turning before promising an escape the unit cannot execute.
		var turn := absf(heading.angle_to(direction)) / deg_to_rad(600.0) if heading.length_squared() > 0.5 else 0.0
		var travel := speed * maxf(0.0, horizon - turn * 0.5)
		var candidate: Vector2 = sim.arena.clamp_to_bounds(u.position + direction * travel, u.radius + 4.0)
		var cost := path_cost(sim, u, candidate, horizon, dangers)
		if candidate.distance_to(u.position) < 5.0:
			continue
		# Tie-break with continuity, without selecting a worse damage outcome.
		cost += (1.0 - heading.dot(direction)) * 0.05
		if cost < best_cost:
			best_cost = cost
			goal = candidate
	var worthwhile: bool = stay - best_cost > maxf(2.0, stay * 0.10)
	# A shielded healthy defender can hold a line through a light hit.
	var brace: bool = u.role == "defender" and u.has_shield() and u.hp_ratio() > 0.35 and stay < u.hp * 0.08
	return {"goal": goal, "evade": worthwhile and not brace, "stay_cost": stay, "move_cost": best_cost}
