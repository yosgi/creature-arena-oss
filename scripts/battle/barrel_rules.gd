extends RefCounted

# Supply barrels: spawning in the neutral zone, landing, damage and the bonus for the last hit.

const TIME_EPSILON := 0.000001

# Minimum pixel gap between a barrel spawn point and units or other barrels, measured outside both radii.
# BARREL_RETRY_SECONDS is the wait after no free point was found.
const BARREL_UNIT_GAP := 24.0
const BARREL_SPAWN_ATTEMPTS := 16
const BARREL_RETRY_SECONDS := 1.0


static func barrel_radius(sim) -> float:
	return float(sim.config.section("barrels").get("radius", 16.0))


# Damage to a barrel, without variance, type effectiveness or crits: power x effective attack / barrels.defense (partners
# x attack_mult), at least damage.min. Moves with power <= 0 do nothing.
static func barrel_damage(sim, attacker, move_id: String, from_partner: int = -1) -> int:
	var move: Dictionary = sim.config.move(move_id)
	var power: float = float(move.get("power", 0.0))
	if power <= 0.0:
		return 0
	var fp: bool = (attacker != null and attacker.is_partner) if from_partner < 0 else from_partner == 1
	var def: float = maxf(0.01, float(sim.config.section("barrels").get("defense", 10.0)))
	var pmult: float = sim.partner_mult("attack_mult") if fp else 1.0
	return maxi(sim.config.get_int("damage", "min", 1), int(round(power * sim._move_offense(attacker, move) * pmult / def)))


# Barrel damage gives no draw progress. When its HP reaches zero, the last hitter gains a bonus rolled on sim.rng.
static func damage_barrel(sim, barrel: Dictionary, amount: int, attacker) -> void:
	if barrel.is_empty() or String(barrel["state"]) != "landed" or int(barrel["hp"]) <= 0 or attacker == null or amount <= 0:
		return
	barrel["hp"] = maxi(0, int(barrel["hp"]) - amount)
	sim._emit("barrel_damaged", {"barrel_id": String(barrel["id"]), "hp": int(barrel["hp"]), "max_hp": int(barrel["max_hp"]),
		"amount": amount, "source_id": attacker.id, "side": attacker.side})
	if int(barrel["hp"]) > 0:
		return
	sim.barrels.erase(barrel)
	var reward: Dictionary = sim.config.section("barrels").get("reward", {}) if sim.config.section("barrels").get("reward", {}) is Dictionary else {}
	var kind := "pokeball"
	var amount_r: float = float(reward.get("amount", 0.0))
	sim._emit("barrel_broken", {"barrel_id": String(barrel["id"]), "position": barrel["position"], "side": attacker.side,
		"reward_kind": kind, "amount": amount_r})
	sim.rules.add_pokeball_progress(sim, attacker.side, amount_r, "barrel")


static func update_barrels(sim) -> void:
	var cfg: Dictionary = sim.config.section("barrels")
	if cfg.is_empty():
		return
	for b in sim.barrels:
		if String(b["state"]) != "warning":
			continue
		var left: float = float(b["time_left"]) - sim.tick_delta
		if left <= TIME_EPSILON:
			b["time_left"] = 0.0
			b["state"] = "landed"
			sim._emit("barrel_landed", {"barrel_id": String(b["id"]), "position": b["position"], "hp": int(b["hp"])})
		else:
			b["time_left"] = left
	var interval: float = float(cfg.get("interval", 0.0))
	if interval <= 0.0 or sim.barrels.size() >= int(cfg.get("max_active", 0)):
		return
	sim._barrel_timer += sim.tick_delta
	if sim._barrel_timer < interval - TIME_EPSILON:
		return
	var pos := _pick_barrel_position(sim, cfg)
	if pos.x < 0.0:
		sim._barrel_timer = maxf(0.0, interval - BARREL_RETRY_SECONDS)
		return
	sim._barrel_timer = 0.0
	var hp := maxi(1, int(cfg.get("hp", 1)))
	var warning: float = maxf(0.0, float(cfg.get("warning", 0.0)))
	var b := {"id": "barrel_%d" % sim._next_barrel_id, "position": pos, "hp": hp, "max_hp": hp, "state": "warning", "time_left": warning}
	sim._next_barrel_id += 1
	sim.barrels.append(b)
	sim._emit("barrel_warning", {"barrel_id": String(b["id"]), "position": pos, "land_in": warning})
	if warning <= TIME_EPSILON:
		b["state"] = "landed"
		b["time_left"] = 0.0
		sim._emit("barrel_landed", {"barrel_id": String(b["id"]), "position": pos, "hp": hp})


# Random point in the neutral zone away from both spawn points (including partner spots), units on the field, other
# barrels and warned signature areas. Returns (-1, -1) when none is found.
static func _pick_barrel_position(sim, cfg: Dictionary) -> Vector2:
	var margin: float = float(cfg.get("spawn_margin", 0.0))
	var avoid: float = float(cfg.get("avoid_spawn_radius", 0.0))
	var r := barrel_radius(sim)
	var lo := Vector2(margin, margin)
	var hi: Vector2 = sim.arena.size - lo
	if hi.x <= lo.x or hi.y <= lo.y:
		return Vector2(-1, -1)
	for attempt in BARREL_SPAWN_ATTEMPTS:
		var p := Vector2(sim.rng.randf_range(lo.x, hi.x), sim.rng.randf_range(lo.y, hi.y))
		var ok := true
		for side in sim.sides:
			if p.distance_to(sim.arena.spawn_point(side)) < avoid or p.distance_to(sim.arena.partner_spawn_point(side)) < avoid:
				ok = false
		for u in sim.all_on_field_units():
			if p.distance_to(u.position) < u.radius + r + BARREL_UNIT_GAP:
				ok = false
		for b in sim.barrels:
			if p.distance_to(Vector2(b["position"])) < r * 2.0 + BARREL_UNIT_GAP:
				ok = false
		for t in sim.telegraphs:
			if sim.telegraph_depth(t, p, r) > 0.0:
				ok = false
		if ok:
			return p
	return Vector2(-1, -1)
