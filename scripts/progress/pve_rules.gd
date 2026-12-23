extends RefCounted

const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")

# Random AI challenges: reads, validates and deterministically draws opponent templates. Static, without class_name or scene
# tree, and shared by single player and the co-op server. Randomness comes only from the caller's seed, hashed with a
# domain label into a private RandomNumberGenerator; the global RNG is never touched.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")

const DEFAULT_PATH := "res://data/pve_encounters.json"
const SCHEMA_VERSION := 1
# Fixed order; the quality score is easy 0 / normal 1 / hard 2.
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const QUALITY := {"easy": 0, "normal": 1, "hard": 2}
const MODES: Array[String] = ["solo", "coop"]
# Opening terrain: "" = none; otherwise the opponent sets it at the start.
const TERRAINS: Array[String] = ["", "grass", "water", "electric", "sand", "ice", "lava"]
# Range of a seat stat multiplier; same as battle_sim.SEAT_STAT_MULT_*.
const STAT_MULT_MIN := 1.0
const STAT_MULT_MAX := 1.25
const STAT_KEYS: Array[String] = ["hp", "attack", "defense"]
# Minimum content: templates per difficulty for solo and co-op; every team has 3 members of at least 2 types.
const MIN_SOLO_PER_DIFFICULTY := 4
const MIN_COOP_PER_DIFFICULTY := 3
const TEAM_SIZE := 3
const MIN_TEAM_TYPES := 2
# The three starters; the data may override them with starter_families.
const STARTERS: Array[String] = ["bulbasaur", "charmander", "squirtle"]
# Hard counter: the enemy's type multiplier on the starter is at least this, and the starter's in return at most
# HARD_COUNTER_BACK.
const HARD_COUNTER_ATTACK := 2.0
const HARD_COUNTER_BACK := 1.0
# Precision used when turning weights, which may be fractional, into integers.
const WEIGHT_SCALE := 1000
# Parameters that procedural.mode_overrides.<mode> may replace per difficulty; other difficulties use the shared row.
const OVERRIDE_FIELDS: Array[String] = ["tier_weights", "terrains", "profiles"]

# Cached type information for validate, from the default battle config.
static var _type_cache: Dictionary = {}


# ---------------------------------------------------------------- reading

# Reads the file and checks its structure only; families and matchups are checked by validate.
# Returns {ok, data, issues}.
static func load_data(path: String = DEFAULT_PATH) -> Dictionary:
	var issues: Array[String] = []
	if not FileAccess.file_exists(path):
		issues.append("pve encounters file missing: %s" % path)
		return {"ok": false, "data": {}, "issues": issues}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text) if text != "" else null
	if not parsed is Dictionary:
		issues.append("pve encounters file is not a JSON object: %s" % path)
		return {"ok": false, "data": {}, "issues": issues}
	var data: Dictionary = parsed
	if path == DEFAULT_PATH or path.simplify_path() == ProjectSettings.globalize_path(DEFAULT_PATH).simplify_path():
		data = RosterCatalog.extend_encounters(data)
		if data.get("procedural") is Dictionary:
			data["procedural"]["adventure_roster"] = ContentIndex.load_adventure_roster()
	issues.append_array(_structure_issues(data))
	return {"ok": issues.is_empty(), "data": data, "issues": issues}


static func _structure_issues(data: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	if int(data.get("schema_version", 0)) != SCHEMA_VERSION:
		issues.append("schema_version must be %d" % SCHEMA_VERSION)
	var diffs: Variant = data.get("difficulties", null)
	if not diffs is Dictionary:
		issues.append("difficulties must be an object")
	else:
		for d in DIFFICULTIES:
			if not (diffs as Dictionary).get(d, null) is Dictionary:
				issues.append("difficulties.%s missing" % d)
			elif int(((diffs as Dictionary)[d] as Dictionary).get("quality", -1)) != int(QUALITY[d]):
				issues.append("difficulties.%s.quality must be %d" % [d, int(QUALITY[d])])
	if not data.get("templates", null) is Array:
		issues.append("templates must be an array")
	return issues


# ---------------------------------------------------------------- validation

# Full content check; returns the problems (empty = valid).
# known_families: family_id -> any value; a Dictionary value with "type" supplies the family's type.
# type_info (optional): {"types": {family: type}, "type_chart": {attack: {defense: multiplier}}}; defaults to the battle
# config.
static func validate(data: Dictionary, known_families: Dictionary, type_info: Dictionary = {}) -> Array[String]:
	var issues: Array[String] = _structure_issues(data)
	var templates: Variant = data.get("templates", [])
	if not templates is Array:
		return issues
	var ctx := _type_context(known_families, type_info)
	var types: Dictionary = ctx["types"]
	var chart: Dictionary = ctx["type_chart"]
	var starters := starter_families(data)
	for s in starters:
		if not types.has(s):
			issues.append("starter %s has no known type" % s)
	var seen := {}
	var solo_count := {}
	var coop_count := {}
	for d in DIFFICULTIES:
		solo_count[d] = 0
		coop_count[d] = 0
	var idx := 0
	for raw in templates:
		idx += 1
		if not raw is Dictionary:
			issues.append("template #%d must be an object" % idx)
			continue
		var t: Dictionary = raw
		var tid := String(t.get("id", ""))
		var where := "template %s" % (tid if tid != "" else "#%d" % idx)
		if tid == "":
			issues.append("%s: missing id" % where)
		elif seen.has(tid):
			issues.append("%s: duplicate id" % where)
		seen[tid] = true
		var diff := String(t.get("difficulty", ""))
		if not DIFFICULTIES.has(diff):
			issues.append("%s: bad difficulty '%s'" % [where, diff])
		if String(t.get("npc_name_key", "")) == "":
			issues.append("%s: missing npc_name_key" % where)
		if not TERRAINS.has(String(t.get("terrain", ""))):
			issues.append("%s: bad terrain '%s'" % [where, String(t.get("terrain", ""))])
		if String(t.get("tactics_profile", "")) == "":
			issues.append("%s: missing tactics_profile" % where)
		issues.append_array(_bonus_issues(t.get("seat_bonus", {}), where + " seat_bonus"))
		var ws := _weight(t.get("weight_solo", 0))
		var wc := _weight(t.get("weight_coop", 0))
		if ws < 0 or wc < 0:
			issues.append("%s: weights must be non-negative numbers" % where)
		issues.append_array(_team_issues(t.get("team", []), where + " team", known_families, types, chart, starters))
		if ws > 0 and DIFFICULTIES.has(diff):
			solo_count[diff] = int(solo_count[diff]) + 1
		if t.has("coop") or wc > 0:
			var coop: Variant = t.get("coop", [])
			if not coop is Array or (coop as Array).size() != 2:
				issues.append("%s: coop must have exactly 2 entries" % where)
			else:
				var ci := 0
				for entry in coop:
					ci += 1
					if not entry is Dictionary:
						issues.append("%s coop[%d]: must be an object" % [where, ci])
						continue
					issues.append_array(_team_issues((entry as Dictionary).get("roster", []), "%s coop[%d] roster" % [where, ci], known_families, types, chart, starters))
					if String((entry as Dictionary).get("profile", "")) == "":
						issues.append("%s coop[%d]: missing profile" % [where, ci])
					if (entry as Dictionary).has("seat_bonus"):
						issues.append_array(_bonus_issues((entry as Dictionary)["seat_bonus"], "%s coop[%d] seat_bonus" % [where, ci]))
				if wc > 0 and DIFFICULTIES.has(diff):
					coop_count[diff] = int(coop_count[diff]) + 1
			issues.append_array(_bonus_issues(t.get("coop_seat_bonus", {}), where + " coop_seat_bonus"))
	for d in DIFFICULTIES:
		if int(solo_count[d]) < MIN_SOLO_PER_DIFFICULTY:
			issues.append("difficulty %s has %d solo templates (< %d)" % [d, int(solo_count[d]), MIN_SOLO_PER_DIFFICULTY])
		if int(coop_count[d]) < MIN_COOP_PER_DIFFICULTY:
			issues.append("difficulty %s has %d coop templates (< %d)" % [d, int(coop_count[d]), MIN_COOP_PER_DIFFICULTY])
	issues.append_array(_procedural_issues(data, known_families))
	return issues


static func _procedural_issues(data: Dictionary, known: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	if not data.has("procedural"):
		return issues
	var p: Variant = data["procedural"]
	if not p is Dictionary:
		return ["procedural must be an object"]
	var pools: Variant = (p as Dictionary).get("pools", {})
	var weights: Variant = (p as Dictionary).get("tier_weights", {})
	var terrains: Variant = (p as Dictionary).get("terrains", {})
	var profiles: Variant = (p as Dictionary).get("profiles", {})
	if not pools is Dictionary or not weights is Dictionary or not terrains is Dictionary or not profiles is Dictionary:
		return ["procedural pools, tier_weights, terrains and profiles must be objects"]
	var seen := {}
	for tier in pools:
		var members: Variant = pools[tier]
		if not members is Array or (members as Array).is_empty():
			issues.append("procedural pool %s is empty" % tier)
			continue
		for family in members:
			if not family is String or not known.has(String(family)):
				issues.append("procedural pool %s has unknown family %s" % [tier, family])
			elif seen.has(String(family)):
				issues.append("procedural family %s is duplicated" % family)
			else:
				seen[String(family)] = true
	if p.has("expansion_families"):
		var expansion: Variant = p["expansion_families"]
		if not expansion is Array:
			issues.append("procedural expansion_families must be an array")
		else:
			for family in expansion:
				if not family is String or not seen.has(String(family)):
					issues.append("procedural expansion family %s is not in the pools" % str(family))
	var cfg = BattleConfig.load_default()
	for d in DIFFICULTIES:
		issues.append_array(_procedural_row_issues(p, d, "procedural %s" % d, cfg))
	# Overrides per mode (mode_overrides.<mode>.<tier_weights|terrains|profiles>.<difficulty>): the structure must be valid and
	# the resulting row must pass the same checks.
	var overrides: Variant = (p as Dictionary).get("mode_overrides", {})
	if not overrides is Dictionary:
		issues.append("procedural mode_overrides must be an object")
	else:
		for mode in overrides:
			var ov: Variant = (overrides as Dictionary)[mode]
			if not MODES.has(String(mode)) or not ov is Dictionary:
				issues.append("procedural mode_overrides bad mode %s" % mode)
				continue
			var touched := {}
			for field in ov:
				var rows: Variant = (ov as Dictionary)[field]
				if not OVERRIDE_FIELDS.has(String(field)) or not rows is Dictionary:
					issues.append("procedural mode_overrides %s bad field %s" % [mode, field])
					continue
				for d in rows:
					if not DIFFICULTIES.has(String(d)):
						issues.append("procedural mode_overrides %s %s bad difficulty %s" % [mode, field, d])
					else:
						touched[String(d)] = true
			var view := _mode_procedural(p, String(mode))
			for d in DIFFICULTIES:
				if touched.has(d):
					issues.append_array(_procedural_row_issues(view, d, "procedural mode_overrides %s %s" % [mode, d], cfg))
	var floors: Variant = (p as Dictionary).get("bonus_floor", {})
	if floors is Dictionary:
		for mode in floors:
			if not MODES.has(String(mode)) or not (floors as Dictionary)[mode] is Dictionary:
				issues.append("procedural bonus_floor bad mode %s" % mode)
				continue
			for difficulty in (floors as Dictionary)[mode]:
				if not DIFFICULTIES.has(String(difficulty)):
					issues.append("procedural bonus_floor bad difficulty %s" % difficulty)
				else:
					issues.append_array(_bonus_issues({"stat_mult": (floors as Dictionary)[mode][difficulty]}, "procedural bonus_floor %s %s" % [mode, difficulty]))
	# Once every row is valid, check that each mode and difficulty can really produce an encounter (for example, the weights may
	# leave only the legendary pool, or a pool too small for two teams). Otherwise the server's coop_catalog refuses to load
	# and single player never finds an opponent for that difficulty.
	if issues.is_empty():
		for mode in MODES:
			for d in DIFFICULTIES:
				var generated := false
				for s in range(1, 9):
					if not pick(data, d, mode, s).is_empty():
						generated = true
						break
				if not generated:
					issues.append("procedural %s %s cannot generate an encounter (pool too small for the tier weights?)" % [mode, d])
	return issues


# Checks one difficulty's parameters (rarity weights, terrains, profiles); p is `procedural` or its view for one mode.
static func _procedural_row_issues(p: Dictionary, d: String, where: String, cfg) -> Array[String]:
	var issues: Array[String] = []
	var pools: Dictionary = p.get("pools", {})
	var row: Variant = (p.get("tier_weights", {}) as Dictionary).get(d, {})
	var total := 0
	if row is Dictionary:
		for tier in row:
			if not pools.has(tier) or (typeof(row[tier]) != TYPE_INT and typeof(row[tier]) != TYPE_FLOAT) or int(row[tier]) < 0:
				issues.append("%s has bad tier weight %s" % [where, tier])
			else:
				total += int(row[tier])
	if total <= 0:
		issues.append("%s has no positive tier weights" % where)
	for field in ["terrains", "profiles"]:
		var choices: Variant = (p.get(field, {}) as Dictionary).get(d, [])
		if not choices is Array or (choices as Array).is_empty():
			issues.append("%s %s is empty" % [where, field])
			continue
		for choice in choices:
			if not choice is String:
				issues.append("%s %s has non-string entry %s" % [where, field, str(choice)])
				continue
			var id := str(choice)
			if field == "terrains" and id != "" and cfg.terrain(id).is_empty():
				issues.append("%s unknown terrain %s" % [where, id])
			elif field == "profiles" and id != "default" and cfg.section("tactics_profiles").get(id, {}).is_empty():
				issues.append("%s unknown profile %s" % [where, id])
	return issues


static func _team_issues(raw: Variant, where: String, known: Dictionary, types: Dictionary, chart: Dictionary, starters: Array) -> Array[String]:
	var issues: Array[String] = []
	if not raw is Array or (raw as Array).size() != TEAM_SIZE:
		issues.append("%s: must list exactly %d families" % [where, TEAM_SIZE])
		return issues
	var team: Array = []
	var team_types := {}
	for f in raw:
		var fid := String(f)
		if not known.has(fid):
			issues.append("%s: unknown family '%s'" % [where, fid])
			continue
		if team.has(fid):
			issues.append("%s: duplicate family '%s'" % [where, fid])
		team.append(fid)
		if types.has(fid):
			team_types[String(types[fid])] = true
		else:
			issues.append("%s: family '%s' has no known type" % [where, fid])
	if team_types.size() < MIN_TEAM_TYPES:
		issues.append("%s: covers %d type(s), needs >= %d" % [where, team_types.size(), MIN_TEAM_TYPES])
	if counters_all_starters(team, types, chart, starters):
		issues.append("%s: every starter is hard-countered by this team" % where)
	return issues


static func _bonus_issues(raw: Variant, where: String) -> Array[String]:
	var issues: Array[String] = []
	if raw == null:
		return issues
	if not raw is Dictionary:
		issues.append("%s: must be an object" % where)
		return issues
	var b: Dictionary = raw
	if b.has("start_stage"):
		var s: Variant = b["start_stage"]
		if (typeof(s) != TYPE_INT and typeof(s) != TYPE_FLOAT) or float(s) != floorf(float(s)) or int(s) < 1:
			issues.append("%s: start_stage must be an integer >= 1" % where)
	if b.has("stat_mult"):
		var sm: Variant = b["stat_mult"]
		if not sm is Dictionary:
			issues.append("%s: stat_mult must be an object" % where)
		else:
			for k in sm:
				if not STAT_KEYS.has(String(k)):
					issues.append("%s: unknown stat_mult key '%s'" % [where, String(k)])
					continue
				var v: Variant = (sm as Dictionary)[k]
				if (typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT) or float(v) < STAT_MULT_MIN or float(v) > STAT_MULT_MAX:
					issues.append("%s: stat_mult.%s must be within [%.2f, %.2f]" % [where, String(k), STAT_MULT_MIN, STAT_MULT_MAX])
	return issues


# Whether every starter is hard-countered by at least one team member: it takes >= 2x and deals <= 1x.
static func counters_all_starters(team: Array, types: Dictionary, chart: Dictionary, starters: Array) -> bool:
	if starters.is_empty():
		return false
	for s in starters:
		var st := String(types.get(String(s), ""))
		if st == "":
			return false
		var countered := false
		for f in team:
			var et := String(types.get(String(f), ""))
			if et == "":
				continue
			if type_mult(chart, et, st) >= HARD_COUNTER_ATTACK and type_mult(chart, st, et) <= HARD_COUNTER_BACK:
				countered = true
				break
		if not countered:
			return false
	return true


static func type_mult(chart: Dictionary, attacker: String, defender: String) -> float:
	var row: Variant = chart.get(attacker, {})
	if row is Dictionary:
		return float((row as Dictionary).get(defender, 1.0))
	return 1.0


static func starter_families(data: Dictionary) -> Array:
	var raw: Variant = data.get("starter_families", null)
	if raw is Array and not (raw as Array).is_empty():
		var out: Array = []
		for s in raw:
			out.append(String(s))
		return out
	return STARTERS.duplicate()


# Types and type chart. Types: known_families values, then type_info.types, then the battle config. Chart: type_info, then
# the battle config.
static func _type_context(known: Dictionary, type_info: Dictionary) -> Dictionary:
	var types := {}
	var chart: Dictionary = type_info.get("type_chart", {}) if type_info.get("type_chart", {}) is Dictionary else {}
	var given: Dictionary = type_info.get("types", {}) if type_info.get("types", {}) is Dictionary else {}
	var need_default := chart.is_empty()
	for f in known:
		var v: Variant = known[f]
		if v is Dictionary and (v as Dictionary).has("type"):
			types[String(f)] = String((v as Dictionary)["type"])
		elif given.has(f):
			types[String(f)] = String(given[f])
		else:
			need_default = true
	for s in STARTERS:
		if not types.has(s) and given.has(s):
			types[s] = String(given[s])
	if need_default:
		var dflt := _default_types()
		if chart.is_empty():
			chart = dflt["type_chart"]
		var dt: Dictionary = dflt["types"]
		for f in dt:
			if not types.has(f):
				types[f] = dt[f]
	return {"types": types, "type_chart": chart}


static func _default_types() -> Dictionary:
	if _type_cache.is_empty():
		var cfg = BattleConfig.load_default()
		var types := {}
		var roles := {}
		var cr: Variant = cfg.data.get("creatures", {})
		if cr is Dictionary:
			for cid in cr:
				if (cr as Dictionary)[cid] is Dictionary:
					var creature: Dictionary = (cr as Dictionary)[cid]
					types[String(cid)] = String(creature.get("type", "normal"))
					roles[String(cid)] = String(creature.get("unite_role", creature.get("role", "")))
		_type_cache = {"types": types, "roles": roles, "type_chart": cfg.section("type_chart").duplicate(true)}
	return _type_cache


# ---------------------------------------------------------------- seeds and drawing

# First 8 bytes (big-endian) of SHA-256("pve:<player_id>:<seq>") with the top bit cleared: a non-negative 63-bit integer.
static func run_seed(player_id: String, seq: int) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("pve:%s:%d" % [player_id, seq]).to_utf8_buffer())
	var d := ctx.finish()
	var v := 0
	for i in 8:
		v = (v << 8) | int(d[i])
	return v & 0x7fffffffffffffff


# Templates that can be drawn, in file order. solo: weight_solo > 0; coop: weight_coop > 0 and exactly 2 coop entries.
static func candidates(data: Dictionary, difficulty: String, mode: String) -> Array:
	var out: Array = []
	var templates: Variant = data.get("templates", [])
	if not templates is Array or not DIFFICULTIES.has(difficulty) or not MODES.has(mode):
		return out
	for raw in templates:
		if not raw is Dictionary:
			continue
		var t: Dictionary = raw
		if String(t.get("difficulty", "")) != difficulty or String(t.get("id", "")) == "":
			continue
		if mode == "solo":
			if _weight(t.get("weight_solo", 0)) > 0:
				out.append(t)
		elif _weight(t.get("weight_coop", 0)) > 0 and t.get("coop", null) is Array and (t["coop"] as Array).size() == 2:
			out.append(t)
	return out


# Deterministic weighted draw. Excludes avoid_template_id when there is an alternative; {} if there is no template.
static func pick(data: Dictionary, difficulty: String, mode: String, seed: int, avoid_template_id: String = "") -> Dictionary:
	var pool := candidates(data, difficulty, mode)
	if pool.size() > 1 and avoid_template_id != "":
		var kept: Array = []
		for t in pool:
			if String((t as Dictionary).get("id", "")) != avoid_template_id:
				kept.append(t)
		if not kept.is_empty():
			pool = kept
	if pool.is_empty():
		return {}
	var key := "weight_solo" if mode == "solo" else "weight_coop"
	var total := 0
	for t in pool:
		total += _weight((t as Dictionary).get(key, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = _pick_seed(seed, difficulty, mode)
	var roll := rng.randi_range(0, total - 1)
	var chosen: Dictionary = pool[pool.size() - 1]
	for t in pool:
		roll -= _weight((t as Dictionary).get(key, 0))
		if roll < 0:
			chosen = t
			break
	return encounter_for_template(data, chosen, mode, seed)


# The template supplies the NPC, difficulty bonus and co-op AI settings, while team, tactics and terrain are generated.
# They use a random stream separate from the template draw, so template_id + seed always rebuilds the same encounter.
static func encounter_for_template(data: Dictionary, template: Dictionary, mode: String, seed: int) -> Dictionary:
	var result := encounter_of(data, template)
	var procedural: Variant = data.get("procedural", null)
	if not procedural is Dictionary:
		return result
	procedural = _mode_procedural(procedural, mode)
	var difficulty := String(result.get("difficulty", ""))
	var rng := RandomNumberGenerator.new()
	rng.seed = _generation_seed(seed, difficulty, mode, String(template.get("id", "")))
	var used: Array = []
	var team_count := 2 if mode == "coop" else 1
	var teams: Array = []
	for i in team_count:
		var team := _random_team(procedural, difficulty, rng, used)
		if team.is_empty():
			return {}  # No valid combination: refuse to start instead of silently using a fixed template.
		teams.append(team)
		used.append_array(team)
	var terrain_choices: Array = (procedural as Dictionary).get("terrains", {}).get(difficulty, [])
	var profile_choices: Array = (procedural as Dictionary).get("profiles", {}).get(difficulty, [])
	if terrain_choices.is_empty() or profile_choices.is_empty():
		return {}
	result["terrain"] = String(terrain_choices[rng.randi_range(0, terrain_choices.size() - 1)])
	if mode == "coop":
		var coop: Array = result["coop"]
		if coop.size() < 2:
			return {}
		for i in 2:
			(coop[i] as Dictionary)["roster"] = teams[i]
			(coop[i] as Dictionary)["profile"] = String(profile_choices[rng.randi_range(0, profile_choices.size() - 1)])
			(coop[i] as Dictionary)["seat_bonus"] = _floor_bonus((coop[i] as Dictionary)["seat_bonus"], procedural, mode, difficulty)
	else:
		(result["solo"] as Dictionary)["team"] = teams[0]
		(result["solo"] as Dictionary)["profile"] = String(profile_choices[rng.randi_range(0, profile_choices.size() - 1)])
		(result["solo"] as Dictionary)["tactics_enabled"] = true
		(result["solo"] as Dictionary)["seat_bonus"] = _floor_bonus((result["solo"] as Dictionary)["seat_bonus"], procedural, mode, difficulty)
	return result


# Generation parameters of a mode: rows present in procedural.mode_overrides.<mode> replace the shared rows as a whole; other
# fields (pools, bonus_floor, ...) are shared. Returns the original dictionary without overrides. Malformed overrides
# are ignored here and reported by validate.
static func _mode_procedural(procedural: Dictionary, mode: String) -> Dictionary:
	var overrides: Variant = procedural.get("mode_overrides", {})
	var raw_mode: Variant = overrides.get(mode, {}) if overrides is Dictionary else {}
	var ov: Dictionary = raw_mode if raw_mode is Dictionary else {}
	var roster: Array = procedural.get("adventure_roster", [])
	var restrict_roster := not roster.is_empty()
	if ov.is_empty() and not restrict_roster:
		return procedural
	var out := procedural.duplicate()
	if restrict_roster:
		var shared_pools: Variant = procedural.get("pools", {})
		var pools: Dictionary = shared_pools.duplicate(true) if shared_pools is Dictionary else {}
		var assigned := {}
		for tier in pools:
			if not pools[tier] is Array:
				continue
			pools[tier] = (pools[tier] as Array).filter(func(family): return roster.has(family))
			for family in pools[tier]:
				assigned[family] = true
		# The original Kanto starters were absent from opponents' pools.
		if pools.get("common") is Array:
			for family in roster:
				if not assigned.has(family):
					pools["common"].append(family)
		out["pools"] = pools
	for field in OVERRIDE_FIELDS:
		var rows: Variant = ov.get(field, null)
		var shared: Variant = procedural.get(field, {})
		if not rows is Dictionary or (rows as Dictionary).is_empty() or not shared is Dictionary:
			continue
		var merged: Dictionary = (shared as Dictionary).duplicate()
		for d in rows:
			merged[d] = (rows as Dictionary)[d]
		out[field] = merged
	return out


static func _floor_bonus(raw: Dictionary, procedural: Dictionary, mode: String, difficulty: String) -> Dictionary:
	var out := raw.duplicate(true)
	var row: Dictionary = procedural.get("bonus_floor", {}).get(mode, {}).get(difficulty, {})
	if row.is_empty():
		return out
	var mult: Dictionary = out.get("stat_mult", {})
	for stat in STAT_KEYS:
		mult[stat] = maxf(float(mult.get(stat, 1.0)), float(row.get(stat, 1.0)))
	out["stat_mult"] = mult
	return out


static func _random_team(procedural: Dictionary, difficulty: String, rng: RandomNumberGenerator, used: Array) -> Array:
	var pools: Dictionary = procedural.get("pools", {})
	var weights: Dictionary = procedural.get("tier_weights", {}).get(difficulty, {})
	var ctx := _default_types()
	var types: Dictionary = ctx["types"]
	var roles: Dictionary = ctx["roles"]
	var chart: Dictionary = ctx["type_chart"]
	var all_used := used.duplicate()
	# Require one full expansion line when the current difficulty still has one
	# available. Custom/legacy pools with no eligible expansion keep working.
	var expansion_available := {}
	var expansion: Variant = procedural.get("expansion_families", [])
	if expansion is Array:
		for tier in weights:
			if int(weights[tier]) <= 0:
				continue
			for family in pools.get(tier, []):
				if expansion.has(family) and not all_used.has(family):
					expansion_available[family] = true
	for attempt in 128:
		var team: Array = []
		for slot in TEAM_SIZE:
			var options: Array = []
			var option_weights: Array[int] = []
			var total := 0
			for tier in weights:
				if String(tier) == "legendary":
					var legendaries: Array = pools.get("legendary", [])
					var already_legendary := false
					for family in all_used + team:
						if legendaries.has(family):
							already_legendary = true
							break
					if already_legendary:
						continue
				var available: Array = []
				for family in pools.get(tier, []):
					if not all_used.has(family) and not team.has(family):
						available.append(family)
				var weight := int(weights[tier])
				if not available.is_empty() and weight > 0:
					options.append(available)
					option_weights.append(weight)
					total += weight
			if total <= 0:
				break
			var roll := rng.randi_range(0, total - 1)
			var chosen: Array = options[options.size() - 1]
			for i in options.size():
				roll -= option_weights[i]
				if roll < 0:
					chosen = options[i]
					break
			team.append(chosen[rng.randi_range(0, chosen.size() - 1)])
		if team.size() != TEAM_SIZE:
			continue
		var team_types := {}
		var team_roles := {}
		for family in team:
			team_types[String(types.get(String(family), ""))] = true
			team_roles[String(roles.get(String(family), ""))] = true
		var includes_expansion := expansion_available.is_empty() or team.any(func(f): return expansion_available.has(f))
		if includes_expansion and team_types.size() >= MIN_TEAM_TYPES and team_roles.size() >= 2 \
				and not counters_all_starters(team, types, chart, STARTERS):
			return team
	return []


static func _generation_seed(seed: int, difficulty: String, mode: String, template_id: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("creature-arena/pve-generate/v1|%s|%s|%s|%d" % [difficulty, mode, template_id, seed]).to_utf8_buffer())
	var bytes := ctx.finish()
	var value := 0
	for i in 8:
		value = (value << 8) | int(bytes[i])
	return value


# Template -> encounter, in the format returned by pick.
static func encounter_of(data: Dictionary, t: Dictionary) -> Dictionary:
	var diff := String(t.get("difficulty", ""))
	var solo_bonus := normalize_bonus(t.get("seat_bonus", {}))
	var coop_default: Variant = t.get("coop_seat_bonus", t.get("seat_bonus", {}))
	var coop: Array = []
	var raw_coop: Variant = t.get("coop", [])
	if raw_coop is Array:
		for entry in raw_coop:
			if not entry is Dictionary:
				continue
			var e: Dictionary = entry
			coop.append({
				"roster": _strings(e.get("roster", [])),
				"profile": String(e.get("profile", t.get("tactics_profile", "default"))),
				"seat_bonus": normalize_bonus(e.get("seat_bonus", coop_default)),
			})
	var power := 0
	var diffs: Variant = data.get("difficulties", {})
	if diffs is Dictionary and (diffs as Dictionary).get(diff, null) is Dictionary:
		power = int(((diffs as Dictionary)[diff] as Dictionary).get("power", 0))
	return {
		"template_id": String(t.get("id", "")),
		"difficulty": diff,
		"npc_name_key": String(t.get("npc_name_key", "")),
		"terrain": String(t.get("terrain", "")),
		"quality": int(QUALITY.get(diff, 0)),
		"power": power,
		"solo": {
			"team": _strings(t.get("team", [])),
			"profile": String(t.get("tactics_profile", "default")),
			"tactics_enabled": bool(t.get("tactics_enabled", true)),
			"seat_bonus": solo_bonus,
		},
		"coop": coop,
	}


# Normalized seat bonus {start_stage: int >= 1, stat_mult: {hp, attack, defense} within [1.0, 1.25]}; invalid parts use the
# default.
static func normalize_bonus(raw: Variant) -> Dictionary:
	var out := {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}}
	if not raw is Dictionary:
		return out
	var s: Variant = (raw as Dictionary).get("start_stage", 1)
	if typeof(s) == TYPE_INT or typeof(s) == TYPE_FLOAT:
		out["start_stage"] = maxi(1, int(s))
	var sm: Variant = (raw as Dictionary).get("stat_mult", {})
	if sm is Dictionary:
		for k in STAT_KEYS:
			var v: Variant = (sm as Dictionary).get(k, 1.0)
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				(out["stat_mult"] as Dictionary)[k] = clampf(float(v), STAT_MULT_MIN, STAT_MULT_MAX)
	return out


# Fields to add to match.seats[i]: only non-default parts, so {} without a bonus.
static func seat_fields(bonus: Dictionary) -> Dictionary:
	var b := normalize_bonus(bonus)
	var out := {}
	if int(b["start_stage"]) > 1:
		out["start_stage"] = int(b["start_stage"])
	var sm: Dictionary = b["stat_mult"]
	if float(sm["hp"]) != 1.0 or float(sm["attack"]) != 1.0 or float(sm["defense"]) != 1.0:
		out["stat_mult"] = sm.duplicate()
	return out


# Copy of the weights in the first quality_weights row with min <= quality_sum <= max, or {}.
static func quality_sum_weights(pools_quality_weights: Array, quality_sum: int) -> Dictionary:
	for row in pools_quality_weights:
		if not row is Dictionary:
			continue
		var r: Dictionary = row
		if quality_sum >= int(r.get("min", 0)) and quality_sum <= int(r.get("max", -1)):
			var w: Variant = r.get("weights", {})
			return (w as Dictionary).duplicate(true) if w is Dictionary else {}
	return {}


# Weight -> non-negative integer (x WEIGHT_SCALE, rounded); -1 for non-numbers and negative values.
static func _weight(v: Variant) -> int:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return -1 if v != null else 0
	var f := float(v)
	if not is_finite(f) or f < 0.0:
		return -1
	return int(round(f * WEIGHT_SCALE))


# Draw seed: first 8 bytes (big-endian) of SHA-256("creature-arena/pve-pick/v1|<difficulty>|<mode>|<seed>").
static func _pick_seed(seed: int, difficulty: String, mode: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("creature-arena/pve-pick/v1|%s|%s|%d" % [difficulty, mode, seed]).to_utf8_buffer())
	var d := ctx.finish()
	var v := 0
	for i in 8:
		v = (v << 8) | int(d[i])
	return v


static func _strings(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for x in raw:
			out.append(String(x))
	return out
