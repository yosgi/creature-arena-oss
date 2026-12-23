extends RefCounted

# Read-only catalog for co-op random challenges (coop_pve): valid evolution lines, difficulties and opponent material.
# Reads JSON only and does not preload the battle core, so stub tests do not depend on it.
# - Valid team members: lines with a first stage in the shared Pokedex whose family_id exists in the battle config.
# - Opponents: pve_encounters_path, read, validated and drawn by scripts/progress/pve_rules.gd, which single player also uses.
# It is loaded dynamically. If the script, its interface or its data is missing or invalid, or a difficulty yields no co-op
# opponent, `error` is set and coop_pve is disabled (fail closed); 1v1 and 2v2 keep working.
# - pick_encounter() draws with a random server seed and checks the result again: both AI rosters non-empty with known creatures,
# unknown profiles replaced by default, seat bonuses clamped. Returns {} if unfit, and the room then refuses to start.
# Progress reported by clients is not checked: co-op has no entry requirement and each client settles its own rewards.

const ROSTER_PATH := "res://data/roster_001_151.json"
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const BATTLE_CONFIG_PATH := "res://data/battle_config.json"
const DEFAULT_ENCOUNTERS_PATH := "res://data/pve_encounters.json"
const PVE_RULES_PATH := "res://scripts/progress/pve_rules.gd"
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const TEAM_SIZE := 3
const MAX_ID_LEN := 64
const STAT_KEYS: Array[String] = ["hp", "attack", "defense"]
const STAT_MULT_MIN := 1.0
const STAT_MULT_MAX := 1.25
const MAX_START_STAGE := 9
const RULES_METHODS: Array[String] = ["load_data", "validate", "pick"]

var allowed_families: Array = []
var families: Dictionary = {}  # valid stage 1 family_id -> true
var creatures: Dictionary = {}  # every creature id in the battle config -> true
var profiles: Dictionary = {}  # tactics_profiles ids -> true, including default
var terrains: Dictionary = {}  # terrain ids in the battle config -> true; an opening terrain must be one of these, except neutral
var difficulties: Array[String] = []  # available difficulties in the fixed order easy / normal / hard
var data: Dictionary = {}  # `data` returned by PveRules.load_data
var content_version: String = ""
var encounters_path: String = ""
var coop_templates: Dictionary = {}  # difficulty -> number of co-op templates, for the startup log
var error: String = ""  # why loading failed; empty = usable
var issues: Array[String] = []  # problems reported by PveRules; the first few are logged
var rules = null  # PveRules script (static interface)


func load_default() -> bool:
	return load_from(DEFAULT_ENCOUNTERS_PATH, ROSTER_PATH, BATTLE_CONFIG_PATH)


func is_ready() -> bool:
	return error.is_empty() and not families.is_empty() and rules != null and difficulties.size() == DIFFICULTIES.size()


# Reads roster, battle config and opponents. On failure `error` is set: coop_pve is unavailable, other modes are not affected.
func load_from(p_encounters_path: String, roster_path: String = ROSTER_PATH, config_path: String = BATTLE_CONFIG_PATH, rules_path: String = PVE_RULES_PATH) -> bool:
	error = ""
	issues = []
	families = {}
	allowed_families = ContentIndex.load_adventure_roster() if roster_path == ROSTER_PATH else []
	creatures = {}
	profiles = {"default": true}
	terrains = {}
	difficulties = []
	data = {}
	content_version = ""
	coop_templates = {}
	rules = null
	encounters_path = p_encounters_path
	var roster: Variant = _read_json(roster_path)
	if roster_path == ROSTER_PATH and roster is Dictionary:
		roster = RosterCatalog.load_default()
	var cfg: Variant = _read_json(config_path)
	if not roster is Dictionary:
		error = "cannot read %s" % roster_path
		return false
	if not cfg is Dictionary:
		error = "cannot read %s" % config_path
		return false
	var cfg_d: Dictionary = cfg
	var roster_d: Dictionary = roster
	for section in [cfg_d.get("creatures", {}), roster_d.get("creatures", {})]:
		if section is Dictionary:
			for id in section:
				creatures[str(id)] = true
	var prof: Variant = cfg_d.get("tactics_profiles", {})
	if prof is Dictionary:
		for id in prof:
			profiles[str(id)] = true
	var ter: Variant = cfg_d.get("terrains", {})
	if ter is Dictionary:
		for id in ter:
			terrains[str(id)] = true
	var forms: Variant = RosterCatalog.battle_forms(roster_d)
	if forms is Array:
		for f in forms:
			if not f is Dictionary:
				continue
			var form: Dictionary = f
			var family := str(form.get("family_id", ""))
			if str(form.get("id", "")).is_empty() or family.is_empty():
				continue
			if int(form.get("stage", 0)) != 1 or not creatures.has(family):
				continue
			families[family] = true
	if families.is_empty():
		error = "no stage-1 families in %s" % roster_path
		return false
	return _load_encounters(p_encounters_path, rules_path)


func _load_encounters(path: String, rules_path: String) -> bool:
	# Check for a JSON object first, so that a missing or damaged file does not make PveRules log engine errors.
	var raw: Variant = _read_json(path)
	if raw == null:
		error = "cannot read %s" % path
		return false
	if not raw is Dictionary:
		error = "%s is not a JSON object" % path
		return false
	if not ResourceLoader.exists(rules_path):
		error = "pve rules script missing: %s" % rules_path
		return false
	var script: Variant = load(rules_path)
	if script == null or not script is Script:
		error = "cannot load pve rules: %s" % rules_path
		return false
	var names := {}
	for m in (script as Script).get_script_method_list():
		names[str((m as Dictionary).get("name", ""))] = true
	for m in RULES_METHODS:
		if not names.has(m):
			error = "pve rules lack %s()" % m
			return false
	var loaded: Variant = script.load_data(path)
	if not loaded is Dictionary or not bool((loaded as Dictionary).get("ok", false)) or not (loaded as Dictionary).get("data", null) is Dictionary:
		error = "pve encounters invalid: %s" % path
		if loaded is Dictionary:
			_take_issues((loaded as Dictionary).get("issues", []))
		return false
	var d: Dictionary = (loaded as Dictionary)["data"]
	var problems: Variant = script.validate(d, families.duplicate())
	_take_issues(problems)
	if not problems is Array or not (problems as Array).is_empty():
		error = "pve encounters failed validation (%d issues): %s" % [issues.size(), path]
		return false
	rules = script
	data = d
	content_version = str(d.get("content_version", ""))
	var allowed: Array[String] = DIFFICULTIES.duplicate()
	var declared: Variant = (script as Script).get_script_constant_map().get("DIFFICULTIES", null)
	if declared is Array:
		allowed = []
		for x in declared:
			if DIFFICULTIES.has(str(x)):
				allowed.append(str(x))
	# Every difficulty must yield a valid co-op opponent; probed once with a fixed seed.
	for diff in DIFFICULTIES:
		if not allowed.has(diff):
			continue
		coop_templates[diff] = _count_coop_templates(diff)
		if pick_encounter(diff, 1).is_empty():
			error = "no valid coop encounter for difficulty %s in %s" % [diff, path]
			rules = null
			return false
		# Every co-op template must pass the server's own check, or battles would fail with encounter_unavailable at random.
		if (rules as Object).has_method("candidates") and (rules as Object).has_method("encounter_of"):
			for t in rules.candidates(data, diff, "coop"):
				if not t is Dictionary:
					continue
				var encounter: Dictionary = rules.encounter_for_template(data, t, "coop", 1) \
					if (rules as Object).has_method("encounter_for_template") else rules.encounter_of(data, t)
				if _server_encounter(encounter, diff).is_empty():
					error = "coop template %s (%s) fails server checks in %s" % [str((t as Dictionary).get("id", "?")), diff, path]
					rules = null
					return false
		difficulties.append(diff)
	if difficulties.size() != DIFFICULTIES.size():
		error = "pve rules do not declare all difficulties"
		rules = null
		return false
	return true


func _take_issues(v: Variant) -> void:
	if v is Array:
		for x in v:
			issues.append(str(x))


func _count_coop_templates(diff: String) -> int:
	var n := 0
	var list: Variant = data.get("templates", [])
	if list is Array:
		for t in list:
			if t is Dictionary and str((t as Dictionary).get("difficulty", "")) == diff \
					and (t as Dictionary).get("coop", null) is Array and float((t as Dictionary).get("weight_coop", 0)) > 0.0:
				n += 1
	return n


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# Whether a submitted difficulty is valid; wrong types and lengths are invalid.
func has_difficulty(v: Variant) -> bool:
	return v is String and str(v).length() <= MAX_ID_LEN and difficulties.has(str(v))


# Validates a submitted team: exactly 3 different, valid stage 1 family ids.
# Returns {ok: bool, team: Array[String], reason: String}.
func validate_team(v: Variant) -> Dictionary:
	var out := {"ok": false, "team": [], "reason": "invalid_team"}
	if not v is Array:
		return out
	var arr: Array = v
	if arr.size() != TEAM_SIZE:
		return out
	var team: Array[String] = []
	for item in arr:
		if not item is String:
			return out
		var id: String = item
		if id.length() > MAX_ID_LEN or not families.has(id) or team.has(id) or (not allowed_families.is_empty() and not allowed_families.has(id)):
			return out
		team.append(id)
	out["ok"] = true
	out["team"] = team
	out["reason"] = ""
	return out


# Draws a co-op opponent with PveRules.pick(data, difficulty, "coop", seed, avoid) and checks it again. Returns
# {template_id, difficulty, npc_name_key, terrain, quality,
# bots: [{side: "b1", roster, profile, seat_bonus}, {side: "b2", ...}]}, or {} if there is no valid opponent.
func pick_encounter(difficulty: String, rng_seed: int, avoid_template_id: String = "") -> Dictionary:
	if rules == null or data.is_empty():
		return {}
	var picked: Variant = rules.pick(data, difficulty, "coop", rng_seed, avoid_template_id)
	if not picked is Dictionary or (picked as Dictionary).is_empty():
		return {}
	return _server_encounter(picked as Dictionary, difficulty)


# Checks roster, profile, terrain and seat bonus of a drawn encounter; {} if unfit.
func _server_encounter(p: Dictionary, difficulty: String) -> Dictionary:
	var tid: Variant = p.get("template_id", "")
	if not tid is String or str(tid).is_empty() or str(tid).length() > MAX_ID_LEN:
		return {}
	var coop: Variant = p.get("coop", [])
	if not coop is Array or (coop as Array).size() < 2:
		return {}
	var bots: Array = []
	for i in 2:
		var entry: Variant = (coop as Array)[i]
		if not entry is Dictionary:
			return {}
		var roster := _bot_roster((entry as Dictionary).get("roster", []))
		# Both AI seats need a valid roster: an empty team B would hand team A an instant, rewarded win.
		if roster.is_empty():
			return {}
		bots.append({
			"side": "b1" if i == 0 else "b2",
			"roster": roster,
			"profile": _profile_or_default((entry as Dictionary).get("profile", "default")),
			"seat_bonus": sanitize_seat_bonus((entry as Dictionary).get("seat_bonus", {})),
		})
	# "" and neutral set nothing. An unknown terrain is unfit instead of silently ignored, so what is shown matches the battle.
	var terrain := str(p.get("terrain", ""))
	if terrain == "neutral":
		terrain = ""
	if not terrain.is_empty() and not terrains.has(terrain):
		return {}
	return {
		"template_id": str(tid),
		"difficulty": difficulty,
		"npc_name_key": str(p.get("npc_name_key", "")),
		"terrain": terrain,
		"quality": int(p.get("quality", 0)),
		"bots": bots,
	}


# AI roster: 1-3 creature ids from the battle config, or [] if invalid.
func _bot_roster(v: Variant) -> Array:
	if not v is Array:
		return []
	var arr: Array = v
	if arr.is_empty() or arr.size() > TEAM_SIZE:
		return []
	var out: Array = []
	for item in arr:
		if not item is String or not creatures.has(str(item)) or (not allowed_families.is_empty() and not allowed_families.has(str(item))):
			return []
		out.append(str(item))
	return out


func _profile_or_default(v: Variant) -> String:
	if v is String and profiles.has(str(v)):
		return str(v)
	return "default"


# Seat bonus: start_stage is an integer in [1, MAX_START_STAGE] (the core clamps it to the unit's highest stage); stat_mult
# keeps only hp / attack / defense, clamped to [1.0, 1.25]; anything invalid is dropped. Returns only non-default parts, ready
# to merge into match.seats[i].
static func sanitize_seat_bonus(v: Variant) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	var d: Dictionary = v
	var ss: Variant = d.get("start_stage", null)
	if (ss is int or ss is float) and is_finite(float(ss)):
		var stage := clampi(int(ss), 1, MAX_START_STAGE)
		if stage > 1:
			out["start_stage"] = stage
	var sm: Variant = d.get("stat_mult", null)
	if sm is Dictionary:
		var mult := {}
		var boosted := false
		for k in STAT_KEYS:
			var x: Variant = (sm as Dictionary).get(k, null)
			if (x is int or x is float) and is_finite(float(x)):
				mult[k] = clampf(float(x), STAT_MULT_MIN, STAT_MULT_MAX)
				boosted = boosted or float(mult[k]) > STAT_MULT_MIN
		if boosted:
			out["stat_mult"] = mult
	return out
