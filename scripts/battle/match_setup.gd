extends RefCounted

# Turns a match description into seats, teams, rosters and seat bonuses, and builds default and co-op matches.
# Invalid input never fails a battle: it is recorded in sim.match_issues and replaced by a default.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

# Seat order per mode. Events and resolution follow this order, so it must stay fixed for determinism.
const SIDES: Array[String] = ["player", "opponent"]
const SIDES_2V2: Array[String] = ["a1", "a2", "b1", "b2"]
# Two trainers (a1, a2) against one boss (b1); rules match 2v2 apart from the missing b2 seat.
const SIDES_2V1: Array[String] = ["a1", "a2", "b1"]
const TEAM_IDS: Array[String] = ["A", "B"]
const MODES: Array[String] = ["1v1", "2v2", "2v1"]

# Allowed range of a seat stat multiplier.
const SEAT_STAT_MULT_MIN := 1.0
const SEAT_STAT_MULT_MAX := 1.25
const SEAT_STAT_KEYS: Array[String] = ["hp", "attack", "defense"]


# Sets mode, sides and side_teams from the match and returns side -> array of creature ids.
# Invalid input is recorded in match_issues and falls back: unknown mode -> 1v1; bad seat or team -> ignored or the
# canonical team; unknown creature ids -> skipped; an empty or missing roster -> default_roster, never an empty seat.
static func setup_match(sim, p_match: Dictionary) -> Dictionary:
	var rosters := {}
	if p_match.is_empty():
		sim.mode = "1v1"
		sim.sides = SIDES.duplicate()
		for side in sim.sides:
			sim.side_teams[side] = canonical_team(side)
			var ids: Variant = sim.config.section("teams").get(side, [])
			rosters[side] = ids if ids is Array else []
		return rosters
	sim.mode = String(p_match.get("mode", "1v1"))
	sim.partner_cards_enabled = bool(p_match.get("partner_cards", true))
	if not MODES.has(sim.mode):
		_match_issue(sim, "unknown match mode '%s'; falling back to 1v1" % sim.mode, true)
		sim.mode = "1v1"
	sim.sides = canonical_sides(sim.mode)
	for side in sim.sides:
		sim.side_teams[side] = canonical_team(side)
	var seats: Variant = p_match.get("seats", [])
	if seats is Array:
		for seat in seats:
			if not seat is Dictionary:
				_match_issue(sim, "match seat must be a Dictionary", true)
				continue
			var side := String((seat as Dictionary).get("side", ""))
			if not sim.sides.has(side):
				_match_issue(sim, "seat side '%s' is not valid in %s" % [side, sim.mode], true)
				continue
			if rosters.has(side):
				_match_issue(sim, "duplicate seat '%s'" % side, true)
				continue
			var team := String((seat as Dictionary).get("team", sim.side_teams[side]))
			if team != String(sim.side_teams[side]):
				_match_issue(sim, "seat %s must be on team %s, got '%s'" % [side, sim.side_teams[side], team], true)
			var src: Variant = (seat as Dictionary).get("roster", [])
			if not src is Array:
				_match_issue(sim, "seat %s roster must be an Array" % side, true)
				src = []
			var roster := _known_creatures(sim, src as Array, "seat " + side)
			if roster.is_empty():
				_match_issue(sim, "seat %s has no valid creatures; using default roster" % side, false)
				continue
			rosters[side] = roster
			var bonus := _parse_seat_bonus(sim, seat as Dictionary, side)
			if not bonus.is_empty():
				sim.seat_bonus[side] = bonus
	elif seats != null:
		_match_issue(sim, "match.seats must be an Array", true)
	for side in sim.sides:
		if not rosters.has(side):
			rosters[side] = _known_creatures(sim, default_roster(sim.config, sim.mode, side), "default roster of " + side)
			if (rosters[side] as Array).is_empty():
				_match_issue(sim, "default roster for %s is empty (check config.room_rosters / teams)" % side, true)
	return rosters


# Parses a seat bonus; empty result = no bonus. Every correction below is recorded in match_issues.
# start_stage: integer >= 1 (whole floats from JSON are accepted); non-numbers are ignored, values below 1 become 1.
# Values above a unit's max_stage are clamped per unit in _apply_seat_bonus and are not a problem.
# stat_mult: any subset of {hp, attack, defense}; non-numbers and NaN count as 1.0, values are clamped to the allowed
# range and unknown keys are ignored.
static func _parse_seat_bonus(sim, seat: Dictionary, side: String) -> Dictionary:
	if not seat.has("start_stage") and not seat.has("stat_mult"):
		return {}
	var start_stage := 1
	if seat.has("start_stage"):
		var raw: Variant = seat["start_stage"]
		if typeof(raw) == TYPE_INT or (typeof(raw) == TYPE_FLOAT and is_finite(float(raw)) and float(raw) == floorf(float(raw))):
			start_stage = int(raw)
			if start_stage < 1:
				_match_issue(sim, "seat %s start_stage %d < 1; clamped to 1" % [side, start_stage], false)
				start_stage = 1
		else:
			_match_issue(sim, "seat %s start_stage must be an integer; ignored" % side, false)
	var mult := {"hp": 1.0, "attack": 1.0, "defense": 1.0}
	if seat.has("stat_mult"):
		var sm: Variant = seat["stat_mult"]
		if sm is Dictionary:
			for k in sm:
				var key := String(k)
				if not SEAT_STAT_KEYS.has(key):
					_match_issue(sim, "seat %s stat_mult has unknown key '%s'; ignored" % [side, key], false)
					continue
				var v: Variant = (sm as Dictionary)[k]
				if (typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT) or not is_finite(float(v)):
					_match_issue(sim, "seat %s stat_mult.%s must be a number; ignored" % [side, key], false)
					continue
				var f := float(v)
				if f < SEAT_STAT_MULT_MIN or f > SEAT_STAT_MULT_MAX:
					_match_issue(sim, "seat %s stat_mult.%s %.4f outside [%.2f, %.2f]; clamped" % [side, key, f, SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX], false)
					f = clampf(f, SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX)
				mult[key] = f
		else:
			_match_issue(sim, "seat %s stat_mult must be a Dictionary; ignored" % side, false)
	if start_stage == 1 and float(mult["hp"]) == 1.0 and float(mult["attack"]) == 1.0 and float(mult["defense"]) == 1.0:
		return {}
	return {"start_stage": start_stage, "stat_mult": mult}


# Applies a seat bonus to a freshly set up unit, recomputes its stage stats, moves and size, and fills its HP.
static func apply_seat_bonus(u, creature: Dictionary, bonus: Dictionary) -> void:
	var sm: Dictionary = bonus.get("stat_mult", {})
	u.bonus_hp_mult = float(sm.get("hp", 1.0))
	u.bonus_attack_mult = float(sm.get("attack", 1.0))
	u.bonus_defense_mult = float(sm.get("defense", 1.0))
	u.apply_stage(creature, clampi(int(bonus.get("start_stage", 1)), 1, BattleUnit.max_stage_of(creature)))
	u.hp = u.max_hp


# Keeps only creature ids that exist in the config; unknown ones go to match_issues.
static func _known_creatures(sim, src: Array, where: String) -> Array:
	var out: Array = []
	for cid in src:
		if sim.config.creature(String(cid)).is_empty():
			_match_issue(sim, "unknown creature '%s' in %s" % [String(cid), where], true)
			continue
		out.append(String(cid))
	return out


# Records a match problem and also logs it unless report_match_issues is off.
static func _match_issue(sim, msg: String, is_error: bool) -> void:
	sim.match_issues.append(msg)
	if not sim.report_match_issues:
		return
	if is_error:
		push_error("BattleSim: " + msg)
	else:
		push_warning("BattleSim: " + msg)


# Seat order of a mode.
static func canonical_sides(p_mode: String) -> Array[String]:
	if p_mode == "2v2":
		return SIDES_2V2.duplicate()
	if p_mode == "2v1":
		return SIDES_2V1.duplicate()
	return SIDES.duplicate()


# Team of a seat: player / a1 / a2 -> A, opponent / b1 / b2 -> B.
static func canonical_team(side: String) -> String:
	match side:
		"player", "a1", "a2":
			return "A"
		"opponent", "b1", "b2":
			return "B"
	return ""


# Default roster of a seat: config.room_rosters[mode][side], else config.teams of the 1v1 side on the same team.
static func default_roster(cfg, p_mode: String, side: String) -> Array:
	var rr: Variant = cfg.section("room_rosters").get(p_mode, {})
	if rr is Dictionary and (rr as Dictionary).get(side, []) is Array and not ((rr as Dictionary).get(side, []) as Array).is_empty():
		return ((rr as Dictionary)[side] as Array).duplicate()
	var key := side
	if p_mode != "1v1":
		key = "player" if canonical_team(side) == "A" else "opponent"
	var ids: Variant = cfg.section("teams").get(key, [])
	return (ids as Array).duplicate() if ids is Array else []


# A complete match built from default rosters, for the server and tests.
static func default_match(cfg, p_mode: String) -> Dictionary:
	var seats: Array = []
	for side in canonical_sides(p_mode):
		seats.append({"side": side, "team": canonical_team(side), "roster": default_roster(cfg, p_mode, side)})
	return {"mode": p_mode, "seats": seats}


# Co-op story battle: humans a1 / a2 (team A) against AI b1 / b2 (team B), played as a 2v2 match.
# stage_def is an entry of data/npc_stages.json: coop_enemy_teams = two rosters of 3 families, coop_profiles = the
# b1 and b2 profiles (default: the stage's tactics_profile, then "default"). team_a1 / team_a2 are family ids the
# server has already validated. Returns {match, profiles: {b1, b2}, tactics: {side: bool}, issues}.
# Without valid coop_enemy_teams the b seats are left out, so BattleSim falls back to default_roster, and issues says so.
static func coop_match(stage_def: Dictionary, team_a1: Array, team_a2: Array) -> Dictionary:
	var issues: Array[String] = []
	var sid := String(stage_def.get("id", "?"))
	var seats: Array = [
		{"side": "a1", "team": "A", "roster": team_a1.duplicate()},
		{"side": "a2", "team": "A", "roster": team_a2.duplicate()},
	]
	var enemy: Variant = stage_def.get("coop_enemy_teams", [])
	if enemy is Array and (enemy as Array).size() >= 2 and (enemy as Array)[0] is Array and (enemy as Array)[1] is Array \
			and not ((enemy as Array)[0] as Array).is_empty() and not ((enemy as Array)[1] as Array).is_empty():
		seats.append({"side": "b1", "team": "B", "roster": ((enemy as Array)[0] as Array).duplicate()})
		seats.append({"side": "b2", "team": "B", "roster": ((enemy as Array)[1] as Array).duplicate()})
	else:
		issues.append("stage %s has no valid coop_enemy_teams" % sid)
	var fallback := String(stage_def.get("tactics_profile", "default"))
	if fallback == "":
		fallback = "default"
	var profiles := {"b1": fallback, "b2": fallback}
	var cp: Variant = stage_def.get("coop_profiles", [])
	if cp is Array:
		for i in mini(2, (cp as Array).size()):
			if String((cp as Array)[i]) != "":
				profiles["b1" if i == 0 else "b2"] = String((cp as Array)[i])
	elif cp != null:
		issues.append("stage %s coop_profiles must be an Array" % sid)
	return {
		"match": {"mode": "2v2", "seats": seats},
		"profiles": profiles,
		"tactics": {"a1": false, "a2": false, "b1": true, "b2": true},
		"issues": issues,
	}
