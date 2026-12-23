extends RefCounted

# Construction of a co-op lane, a 1v1 that the client simulates locally (docs/coop_local_lanes.md). The client plays it
# without waiting for the network; the server replays the same inputs at the reported ticks, compares state hashes and
# stays authoritative. The steps must match server/battle_runner.gd (prepare + enable_tactics + apply_opening_terrain)
# exactly; tests/battle/test_coop_local_lanes.gd checks both paths tick by tick.
# spec: {seed: int, draw_seeds: {player: int, opponent: int}, match: {mode, seats}, profile: String, terrain: String}

const BattleSim := preload("res://scripts/battle/battle_sim.gd")

const SIDES: Array[String] = ["player", "opponent"]
const MAX_STR := 128


static func make_spec(rng_seed: int, draw_seeds: Dictionary, match_info: Dictionary, profile: String, terrain: String) -> Dictionary:
	return {"seed": rng_seed, "draw_seeds": draw_seeds.duplicate(), "match": match_info.duplicate(true), "profile": profile, "terrain": terrain}


# Wire format. Seeds are decimal strings because JSON numbers are doubles and would lose bits of a 63-bit seed.
static func to_wire(spec: Dictionary) -> Dictionary:
	var seeds := {}
	for side in SIDES:
		seeds[side] = str(int((spec["draw_seeds"] as Dictionary).get(side, 0)))
	return {"seed": str(int(spec["seed"])), "draw_seeds": seeds, "match": (spec["match"] as Dictionary).duplicate(true),
		"profile": str(spec.get("profile", "")), "terrain": str(spec.get("terrain", ""))}


# Parses start.lane from the server. Returns {} if anything is invalid, and the client falls back to server snapshots.
# draw_seeds is rebuilt in SIDES order because JSON sorts keys; match.seats keeps only what the two seats need.
static func from_wire(v: Variant) -> Dictionary:
	if not v is Dictionary:
		return {}
	var d: Dictionary = v
	var rng_seed: Variant = _parse_seed(d.get("seed", null))
	var seeds_v: Variant = d.get("draw_seeds", null)
	var match_v: Variant = d.get("match", null)
	if rng_seed == null or not seeds_v is Dictionary or not match_v is Dictionary:
		return {}
	var seeds := {}
	for side in SIDES:
		var sv: Variant = _parse_seed((seeds_v as Dictionary).get(side, null))
		if sv == null:
			return {}
		seeds[side] = sv
	var seats_v: Variant = (match_v as Dictionary).get("seats", null)
	if str((match_v as Dictionary).get("mode", "")) != "1v1" or not seats_v is Array or (seats_v as Array).size() != 2:
		return {}
	var seats: Array = []
	for i in 2:
		var sv: Variant = (seats_v as Array)[i]
		if not sv is Dictionary or str((sv as Dictionary).get("side", "")) != SIDES[i]:
			return {}
		var seat: Dictionary = (sv as Dictionary).duplicate(true)
		var roster: Variant = seat.get("roster", null)
		if not roster is Array or (roster as Array).is_empty() or (roster as Array).size() > 6:
			return {}
		for id in roster:
			if not id is String or str(id).length() > MAX_STR:
				return {}
		seats.append(seat)
	var profile: Variant = d.get("profile", "")
	var terrain: Variant = d.get("terrain", "")
	if not profile is String or not terrain is String or str(profile).length() > MAX_STR or str(terrain).length() > MAX_STR:
		return {}
	return make_spec(int(rng_seed), seeds, {"mode": "1v1", "seats": seats}, str(profile), str(terrain))


# Builds the same battle as the server's BattleRunner: tactics off on both sides, the opponent on with its profile, then the
# opening terrain set by the opponent. Construction events (battle_started, opening hands) stay in the sim for the
# caller to drain.
static func build(cfg, spec: Dictionary):
	var sim = BattleSim.new(cfg, int(spec["seed"]), spec["draw_seeds"], spec["match"])
	for side in (spec["draw_seeds"] as Dictionary):
		sim.set_tactics(str(side), false)
	sim.set_tactics("opponent", true, str(spec.get("profile", "")))
	var terrain := str(spec.get("terrain", ""))
	if terrain != "" and terrain != "neutral":
		sim.set_terrain(terrain, "opponent")
	return sim


static func _parse_seed(v: Variant) -> Variant:
	if not v is String:
		return null
	var s := str(v)
	if s.is_empty() or s.length() > 20 or not s.is_valid_int():
		return null
	return s.to_int()
