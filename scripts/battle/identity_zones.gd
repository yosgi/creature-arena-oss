extends RefCounted

# Lasting areas of combat identities (sim.zones): spawning, following their owner, pulsing, expiring and their snapshot form.
# Areas are not solid. Every function takes the IdentityRules instance, which owns the next area id.

const TIME_EPSILON := 0.000001


static func tick_zones(identity, sim, dt: float) -> void:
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
			z["tick_left"] = float(z["tick_left"]) + maxf(identity.lim(sim, "zone_interval_min"), float(z["interval"]))
			pulse(identity, sim, z, owner)
		z["time_left"] = float(z["time_left"]) - dt
		if float(z["time_left"]) <= TIME_EPSILON:
			z["time_left"] = 0.0
			_emit_zone_expired(sim, z, "expired")
			continue
		keep.append(z)
	sim.zones = keep


static func pulse(identity, sim, z: Dictionary, owner) -> void:
	var pos: Vector2 = z["position"]
	var r := float(z["radius"])
	var pid := String(z["move_id"])
	var fp := bool(z.get("partner", false))
	identity._depth += 1
	if String(z["affects"]) == "ally":
		for a in sim.allied_on_field_units(owner.side):
			if not a.is_alive() or a.state == "entering" or a.position.distance_to(pos) > r + a.radius:
				continue
			if float(z.get("heal_pct", 0.0)) > 0.0:
				identity._heal(sim, owner, a, float(z["heal_pct"]), pid, fp, true)
			if String(z.get("status", "")) != "":
				sim.apply_status(a, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	else:
		for e in sim.targetable_enemies(owner.side):
			if e.position.distance_to(pos) > r + e.radius:
				continue
			if float(z.get("power", 0.0)) > 0.0:
				identity.deal_damage(sim, owner, e, pid, float(z["power"]), String(z.get("type", "")), fp, true)
			if float(z.get("dot_pct", 0.0)) > 0.0 and e.is_targetable():
				identity.deal_fixed(sim, owner, e, pid, maxi(1, int(round(float(e.max_hp) * float(z["dot_pct"])))), fp, true)
			if String(z.get("status", "")) != "" and e.is_alive():
				sim.apply_status(e, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	identity._depth -= 1


static func _emit_zone_expired(sim, z: Dictionary, reason: String) -> void:
	sim.emit_event("zone_expired", {"zone_id": String(z["id"]), "def_id": String(z["def_id"]), "unit_id": String(z["owner"]),
		"side": String(z["side"]), "position": z["position"], "reason": reason})


static func expire_zones_of(sim, unit_id: String, reason: String) -> void:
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
static func zones_view(sim) -> Array:
	var out: Array = []
	for z in sim.zones:
		out.append((z as Dictionary).duplicate(true))
	return out


static func load_zones(identity, sim, arr: Variant, next_id: int) -> void:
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
	identity.next_zone_id = maxi(1, next_id)
	for z in sim.zones:
		var n := int(String(z["id"]).trim_prefix("zone_"))
		identity.next_zone_id = maxi(identity.next_zone_id, n + 1)


static func spawn_zone(identity, sim, u, rule: Dictionary, ef: Dictionary, ctx: Dictionary, pid: String, fp: bool, out: Dictionary) -> void:
	var at := String(ef.get("at", "target"))
	var pos: Vector2 = u.position
	var follow := false
	match at:
		"target":
			var t = identity._ctx_target(sim, u, ctx)
			if t != null:
				pos = t.position
		"self":
			follow = true
		_:
			pass  # trail: stays where the unit is now, does not follow
	var affects := "ally" if String(ef.get("affects", "enemy")) == "ally" else "enemy"
	var cap := maxi(1, int(identity.lim(sim, "max_zones_per_unit")))
	var mine: Array = []
	for z in sim.zones:
		if String(z["owner"]) == u.id:
			mine.append(z)
	while mine.size() >= cap:
		var old: Dictionary = mine.pop_front()
		sim.zones.erase(old)
		_emit_zone_expired(sim, old, "replaced")
	var zid := "zone_%d" % identity.next_zone_id
	identity.next_zone_id += 1
	var z := {
		"id": zid, "def_id": String(ef.get("id", rule.get("id", ""))), "owner": u.id, "side": u.side, "position": pos,
		"radius": clampf(float(ef.get("radius", 60.0)), 8.0, identity.lim(sim, "zone_radius_max")),
		"time_left": clampf(float(ef.get("duration", 2.0)), 0.1, identity.lim(sim, "zone_duration_max")),
		"interval": maxf(identity.lim(sim, "zone_interval_min"), float(ef.get("interval", 0.5))), "tick_left": 0.0,
		"affects": affects, "vfx": String(ef.get("vfx", rule.get("vfx", u.identity_vfx))), "follow": follow,
		"power": minf(float(ef.get("power", 0.0)), identity.lim(sim, "bonus_power_max")), "type": String(ef.get("type", "")),
		"dot_pct": clampf(float(ef.get("dot_pct", 0.0)), 0.0, 0.1), "status": String(ef.get("status", "")),
		"status_duration": float(ef.get("status_duration", 0.0)), "heal_pct": clampf(float(ef.get("heal_pct", 0.0)), 0.0, identity.lim(sim, "heal_pct_max")),
		"move_id": pid, "rule_id": String(rule.get("id", "")), "partner": fp,
	}
	sim.zones.append(z)
	out["to"] = pos
	sim.emit_event("zone_spawned", {"zone_id": zid, "def_id": String(z["def_id"]), "unit_id": u.id, "side": u.side, "position": pos,
		"radius": float(z["radius"]), "duration": float(z["time_left"]), "affects": affects, "vfx": String(z["vfx"]), "follow": follow})
