extends RefCounted

# Which enemy or barrel a unit attacks. A target is described by the dictionary that target_info returns.

# Target scoring: distance scale, stickiness of the current target, entry protection penalty and taunt bonus.
const TARGET_DIST_NORM := 300.0
const TARGET_STICKY := 0.25
const TARGET_ENTERING_PENALTY := 5.0
const TARGET_TAUNT_BONUS := 10.0
# Barrels: "near" distance, maximum distance when no enemy can be hit, focus limit and cooldown after giving up (s).
const BARREL_NEAR := 110.0
const BARREL_IDLE_RANGE := 320.0
const BARREL_FOCUS_MAX := 5.0
const BARREL_GIVEUP := 8.0


# Target description {id, pos, radius, unit (or null), barrel (or {}), attackable}, or {} if there is none.
static func target_info(sim, target_id: String) -> Dictionary:
	if target_id == "":
		return {}
	var b: Dictionary = sim.find_barrel(target_id)
	if not b.is_empty():
		if String(b["state"]) != "landed":
			return {}
		return {"id": target_id, "pos": b["position"], "radius": sim.barrel_radius(), "unit": null, "barrel": b, "attackable": true}
	var t = sim.units.get(target_id)
	if t == null or not t.is_alive() or not t.is_on_field():
		return {}
	return {"id": target_id, "pos": t.position, "radius": t.radius, "unit": t, "barrel": {}, "attackable": t.is_targetable()}


static func target_pos(sim, target_id: String) -> Vector2:
	var t := target_info(sim, target_id)
	return Vector2(t["pos"]) if not t.is_empty() else Vector2(-9999, -9999)


static func current_target(ai, sim, u, dt: float) -> Dictionary:
	var mem: Dictionary = ai._mem(u)
	var cur := target_info(sim, String(mem["target"]))
	var is_barrel := not cur.is_empty() and not (cur["barrel"] as Dictionary).is_empty()
	if is_barrel:
		mem["barrel_focus"] = float(mem["barrel_focus"]) + dt
		if float(mem["barrel_focus"]) > BARREL_FOCUS_MAX:
			mem["barrel_giveup"] = BARREL_GIVEUP
			cur = {}
	else:
		mem["barrel_focus"] = 0.0
	# Switch to a taunting unit immediately.
	var taunter = _taunting_enemy(sim, u)
	if taunter != null and (cur.is_empty() or String(cur["id"]) != taunter.id):
		cur = {}
	var need := cur.is_empty() or not bool(cur["attackable"]) or int(sim.tick) >= int(mem["retarget_tick"])
	if need:
		var picked := _pick_target(ai, sim, u)
		if String(picked.get("id", "")) != String(mem["target"]):
			mem["barrel_focus"] = 0.0
		cur = picked
		mem["target"] = String(cur.get("id", ""))
		# Next routine re-pick, at the middle of the profile's decision interval so that no extra random number is drawn.
		var interval: Array = ai._profile(sim, u).get("decision_interval", [1.0, 1.0]) if ai._profile(sim, u).get("decision_interval", [1.0, 1.0]) is Array else [1.0, 1.0]
		var secs: float = (float(interval[0]) + float(interval[interval.size() - 1])) * 0.5
		mem["retarget_tick"] = int(sim.tick) + maxi(1, int(round(secs * float(sim.tick_rate))))
	return cur


static func _taunting_enemy(sim, u):
	var best = null
	for e in sim.targetable_enemies(u.side):
		if sim.is_taunting(e) and (best == null or u.position.distance_to(e.position) < u.position.distance_to(best.position)):
			best = e
	return best


# Scores targets by distance, low HP, tank guarding, taunt and stickiness. Barrels are considered through
# barrel_interest.
static func _pick_target(ai, sim, u) -> Dictionary:
	var mem: Dictionary = ai._mem(u)
	var prof: Dictionary = ai._profile(sim, u)
	var chase: float = float(prof.get("chase_low_hp_weight", 0.0))
	var guard: float = float(prof.get("guard_ally_weight", 0.0))
	var ally = ai._ally(sim, u)
	var best = null
	var best_score := -INF
	var any_attackable := false
	for e in sim.enemy_on_field_units(u.side):
		if not e.is_alive():
			continue
		var score: float = -u.position.distance_to(e.position) / TARGET_DIST_NORM + chase * (1.0 - e.hp_ratio())
		score -= sim.field_target_penalty(e, e.id != String(mem["target"]))
		if ally != null and guard > 0.0:
			score += guard * (1.0 - clampf(ally.position.distance_to(e.position) / TARGET_DIST_NORM, 0.0, 1.0)) * 0.5
		if e.id == String(mem["target"]):
			score += TARGET_STICKY
		if not e.is_targetable():
			score -= TARGET_ENTERING_PENALTY
		else:
			any_attackable = true
			if sim.is_taunting(e):
				score += TARGET_TAUNT_BONUS
		if score > best_score:
			best_score = score
			best = e
	var barrel := _barrel_choice(ai, sim, u, any_attackable, prof)
	if not barrel.is_empty():
		return target_info(sim, String(barrel["id"]))
	if best == null:
		return {}
	return target_info(sim, best.id)


# Barrel choice: when no enemy can be hit and one is not too far, or when one is close or nearly broken, rolled against
# barrel_interest. Not during the give-up cooldown.
static func _barrel_choice(ai, sim, u, any_attackable: bool, prof: Dictionary) -> Dictionary:
	var mem: Dictionary = ai._mem(u)
	if float(mem["barrel_giveup"]) > 0.0:
		return {}
	var interest: float = float(prof.get("barrel_interest", 0.0))
	if interest <= 0.0:
		return {}
	var nearest := {}
	var nd := INF
	for b in sim.barrels:
		if String(b["state"]) != "landed":
			continue
		var d: float = u.position.distance_to(b["position"])
		if d < nd:
			nd = d
			nearest = b
	if nearest.is_empty():
		return {}
	if String(mem["target"]) == String(nearest["id"]):
		return nearest
	if _taunting_enemy(sim, u) != null:
		return {}
	if not any_attackable and nd < BARREL_IDLE_RANGE:
		return nearest
	if nd < BARREL_NEAR and sim.rng.randf() < interest:
		return nearest
	var quick: bool = int(nearest["hp"]) <= int(nearest["max_hp"]) / 3
	if quick and nd < BARREL_NEAR * 2.0 and sim.rng.randf() < interest:
		return nearest
	return {}
