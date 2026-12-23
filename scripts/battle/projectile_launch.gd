extends RefCounted

# Creates projectiles: aimed shots, scattered volleys, timed bubble bursts and sketched copies of an enemy's shot.
# Their flight and impacts are in projectile_flight.gd.
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")


static func scatter_profile(sim, profile: Dictionary) -> Dictionary:
	var shot := profile.duplicate()
	shot["scatter_id"] = str(sim._next_projectile_id)
	return shot


# Projectiles do not home: the direction is set at launch from the aim point led by aim_lead (plus angle_offset radians)
# and the shot flies straight. Being a partner is recorded at launch, so hits keep the partner multiplier after it leaves.
static func launch_projectile(sim, u, aim_pos: Vector2, aim_vel: Vector2, target_id: String, move_id: String, mv: Dictionary, angle_offset: float = 0.0, damage_scale: float = 1.0, hit_radius: float = 0.0, signature_cast_id: String = "", profile: Dictionary = {}, spawn: Variant = null) -> void:
	var pattern := String(profile.get("kind", ""))
	var speed: float = maxf(1.0, float(profile.get("speed", mv.get("projectile_speed", 300.0))))
	var travel: float = float(profile.get("travel", AttackPatterns.reach(profile, mv) * sim.config.get_float("projectiles", "max_travel_factor", 1.0)))
	if pattern == "return":
		travel *= 2.0
	if pattern == "fox_fire":
		travel *= 1.5
	var lead: float = clampf(sim.config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var aim: Vector2 = aim_pos
	if lead > 0.0:
		var flight: float = u.position.distance_to(aim_pos) / speed
		aim = aim_pos + aim_vel * flight * lead
	var dir: Vector2 = aim - (spawn if spawn is Vector2 else u.position)
	dir = dir.normalized() if dir.length_squared() > 0.000001 else u.facing
	if angle_offset != 0.0:
		dir = dir.rotated(angle_offset)
		aim = u.position + dir * u.position.distance_to(aim)
	var from: Vector2 = spawn if spawn is Vector2 else u.position + dir * u.radius
	var pid := "proj_%d" % sim._next_projectile_id
	sim._next_projectile_id += 1
	var vel: Vector2 = dir * speed
	sim.projectiles.append({
		"id": pid,
		"move_id": move_id,
		"owner_id": u.id,
		"side": u.side,
		"scatter_id": profile.get("scatter_id", ""),
		"position": from,
		"velocity": vel,
		"travel_left": travel,
		"target_id": target_id,
		"ended": false,
		"partner": bool(u.is_partner),
		"damage_scale": damage_scale,
		"hit_radius": hit_radius,
		"signature_cast_id": signature_cast_id,
		"pattern": pattern,
		"form": u.form_id if pattern != "" else "",
		"shape": String(profile.get("shape", "")),
		"hold_seconds": float(profile.get("hold_seconds", 0.14 if pattern == "fox_fire" else 0.0)),
		"followup_style": String(profile.get("followup_style", "")),
		"age": 0.0,
		"weight": int(profile.get("weight", 1)),
		"bounces": int(profile.get("bounces", 0)),
		"return_origin": u.position,
	})
	if profile.get("pierce_units", false):
		sim.projectiles.back()["pierced_units"] = {}
	if profile.has("chime_beat"):
		sim.projectiles.back()["chime_beat"] = profile["chime_beat"]
	sim._emit("projectile_launched", {
		"projectile_id": pid,
		"unit_id": u.id,
		"target_id": target_id,
		"move_id": move_id,
		"side": u.side,
		"from": from,
		"to": aim,
		"velocity": vel,
		"pattern": pattern,
		"followup_style": String(profile.get("followup_style", "")),
	})


static func _is_sketchable_projectile(mv: Dictionary) -> bool:
	return String(mv.get("kind", "")) == "projectile" and float(mv.get("power", 0.0)) > 0.0 \
		and int(mv.get("burst_count", 1)) == 1 and not mv.has("ultimate_pattern") \
		and String(mv.get("status", "")).is_empty() and not mv.has("status_options") and not mv.has("sketch_power_cap")


static func observe_sketch_projectile(sim, shooter, target, move_id: String, mv: Dictionary) -> void:
	if target == null or target.is_partner or shooter.is_partner or not shooter.move_ids.has(move_id):
		return
	if sim.same_team(shooter.side, target.side) or target.move_ids.has(move_id) or not _is_sketchable_projectile(mv):
		return
	for candidate in target.move_ids:
		if sim.config.move(candidate).has("sketch_power_cap"):
			target.identity_state["sketch"] = {"move": move_id}
			return


# The same release and range rules apply to the ink shot and the observed shot.
static func sketch_projectile_id(sim, u, move_id: String, target) -> String:
	if target == null or u.is_partner or not sim.config.move(move_id).has("sketch_power_cap"):
		return move_id
	var copied_id := String(u.identity_state.get("sketch", {}).get("move", ""))
	if copied_id.is_empty():
		return move_id
	var copied: Dictionary = sim.config.move(copied_id)
	if not _is_sketchable_projectile(copied):
		return move_id
	return copied_id


static func sketch_power_scale(sketch: Dictionary, copied: Dictionary) -> float:
	return minf(0.86, float(sketch["sketch_power_cap"]) / maxf(1.0, float(copied["power"])))


static func start_bubble_burst(sim, u, aim: Vector2, target, move_id: String, mv: Dictionary, profile: Dictionary = {}) -> void:
	var spread := float(profile.get("spread", mv.get("burst_step_deg", 12.0) if profile.is_empty() else 0.0))
	var burst := {"owner_id": u.id, "move_id": move_id, "target_id": u.target_id,
		"scatter_id": str(sim._next_projectile_id) if spread != 0.0 else "",
		"target_unit": target != null, "aim": aim, "shot": 0,
		"form": u.form_id if not profile.is_empty() else "",
		"count": maxi(2, int(profile.get("count", mv.get("burst_count", 4)))),
		"interval": maxf(sim.tick_delta, float(profile.get("interval", mv.get("burst_interval", 0.24)))), "time_left": 0.0}
	_fire_bubble_shot(sim, burst, u, mv)
	if int(burst["shot"]) < int(burst["count"]):
		burst["time_left"] = burst["interval"]
		sim.bubble_bursts.append(burst)


static func tick_bubble_bursts(sim) -> void:
	for i in range(sim.bubble_bursts.size() - 1, -1, -1):
		var burst: Dictionary = sim.bubble_bursts[i]
		var caster = sim.units.get(String(burst["owner_id"]))
		if caster == null or not caster.is_alive() or not caster.is_on_field() or sim.is_incapacitated(caster) \
				or (String(burst.get("form", "")) != "" and caster.form_id != burst["form"]):
			sim.bubble_bursts.remove_at(i)
			continue
		burst["time_left"] = float(burst["time_left"]) - sim.tick_delta
		if float(burst["time_left"]) > 0.000001:
			continue
		var mv: Dictionary = sim.config.move(String(burst["move_id"]))
		_fire_bubble_shot(sim, burst, caster, mv)
		if int(burst["shot"]) >= int(burst["count"]):
			sim.bubble_bursts.remove_at(i)
		else:
			burst["time_left"] = float(burst["time_left"]) + float(burst["interval"])


static func _fire_bubble_shot(sim, burst: Dictionary, caster, mv: Dictionary) -> void:
	var aim: Vector2 = burst["aim"]
	var velocity := Vector2.ZERO
	var target_id: String = String(burst["target_id"])
	var profile: Dictionary = sim.config.attack_pattern(String(burst.get("form", "")), String(burst["move_id"]))
	var stagger := String(profile.get("kind", "")) == "stagger"
	if bool(burst["target_unit"]) and not stagger:
		var target = sim.units.get(target_id)
		if target == null or not target.is_targetable():
			target = null
			var nearest := INF
			for enemy in sim.enemy_on_field_units(caster.side):
				if enemy.is_targetable() and caster.position.distance_squared_to(enemy.position) < nearest:
					nearest = caster.position.distance_squared_to(enemy.position)
					target = enemy
		if target != null:
			target_id = target.id
			aim = target.position
			velocity = target.velocity
	var shot: int = int(burst["shot"])
	var count: int = int(burst["count"])
	var step_deg: float = float(mv.get("burst_step_deg", 12.0))
	var angle := deg_to_rad((float(shot) - float(count - 1) * 0.5) * step_deg) if bool(burst["target_unit"]) else 0.0
	if not profile.is_empty():
		angle = 0.0
		if stagger and bool(burst["target_unit"]) and shot > 0:
			var side_offset := -1.0 if shot % 2 == 1 else 1.0
			angle = deg_to_rad(float(profile["spread"]) * side_offset * float((shot + 1) >> 1) / float(count - 1))
	profile = profile.duplicate()
	profile["scatter_id"] = burst.get("scatter_id", "")
	if profile.get("harmony", false):
		profile["chime_beat"] = shot
	if burst["move_id"] == "canon_thunderbolt@jolteon":
		profile["shape"] = "jolteon_volt_%d" % shot
	launch_projectile(sim, caster, aim, velocity, target_id, String(burst["move_id"]), mv, angle,
		float(profile.get("scale", mv.get("burst_damage_scale", 0.45))),
		float(profile.get("hit_radius", mv.get("projectile_hit_radius", 0.0))), "", profile)
	burst["shot"] = shot + 1
