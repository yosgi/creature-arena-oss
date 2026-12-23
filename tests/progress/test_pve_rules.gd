extends SceneTree

# Rules of the random challenges (docs/v6_contract.md, section 2): content of pve_encounters.json,
# run_seed, pick (deterministic, avoids repeats, weighted), quality sums and seat bonuses. Every
# encounter must build a battle without match_issues.
#   godot --headless --path . -s res://tests/progress/test_pve_rules.gd
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")

const CONTRACT_ROWS := [
	{"min": 0, "max": 1, "weights": {"common": 0.70, "uncommon": 0.25, "rare": 0.05}},
	{"min": 2, "max": 3, "weights": {"common": 0.60, "uncommon": 0.30, "rare": 0.10}},
	{"min": 4, "max": 5, "weights": {"common": 0.50, "uncommon": 0.35, "rare": 0.15}},
	{"min": 6, "max": 6, "weights": {"common": 0.40, "uncommon": 0.40, "rare": 0.20}},
]

var _passes := 0
var _failures: Array[String] = []
var _current := ""
var _cfg
var _known := {}
var _data := {}


func _initialize() -> void:
	_cfg = BattleConfig.load_default()
	for cid in (_cfg.data["creatures"] as Dictionary):
		_known[String(cid)] = true
	_run("constants", _test_constants)
	_run("load_data", _test_load)
	_run("validate_real_data", _test_validate_real)
	_run("validate_rejects_bad_content", _test_validate_bad)
	_run("counter_check", _test_counter)
	_run("run_seed", _test_run_seed)
	_run("pick_deterministic_and_shape", _test_pick_shape)
	_run("procedural_rosters", _test_procedural)
	_run("procedural_server_catalog", _test_procedural_catalog)
	_run("expanded_opponents", _test_expanded_opponents)
	_run("procedural_mode_overrides", _test_mode_overrides)
	_run("pick_avoid", _test_pick_avoid)
	_run("pick_weights", _test_pick_weights)
	_run("pick_no_global_rng", _test_pick_global_rng)
	_run("quality_sum_weights", _test_quality_rows)
	_run("seat_fields", _test_seat_fields)
	_run("encounters_build_battles", _test_build_battles)
	_run("npc_names_localized", _test_npc_names)
	if _failures.is_empty():
		print("PASS test_pve_rules: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_pve_rules: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _run(name: String, fn: Callable) -> void:
	_current = name
	var before := _failures.size()
	fn.call()
	print("%s %s" % ["ok  " if _failures.size() == before else "FAIL", name])


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current, msg])
	return cond


func _has_issue(issues: Array, needle: String) -> bool:
	for i in issues:
		if String(i).contains(needle):
			return true
	return false


# Smallest valid data: per difficulty 4 solo templates, 3 of them shared with co-op.
func _synthetic(weights: Array = [1, 1, 1, 1]) -> Dictionary:
	var templates: Array = []
	for d in PveRules.DIFFICULTIES:
		for i in 4:
			var t := {
				"id": "%s_%d" % [d, i], "difficulty": d, "npc_name_key": "progress.npc.youngster",
				"team": ["rattata", "caterpie", "oddish"], "tactics_profile": "default", "tactics_enabled": true, "terrain": "",
				"seat_bonus": {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}},
				"weight_solo": weights[i], "weight_coop": 1 if i < 3 else 0,
			}
			if i < 3:
				t["coop"] = [{"roster": ["rattata", "caterpie", "oddish"], "profile": "default"}, {"roster": ["pidgey", "weedle", "zubat"], "profile": "aggressive"}]
				t["coop_seat_bonus"] = {"start_stage": 2, "stat_mult": {"hp": 1.1, "attack": 1.0, "defense": 1.0}}
			templates.append(t)
	return {"schema_version": 1, "content_version": "test",
		"difficulties": {"easy": {"quality": 0, "power": 1}, "normal": {"quality": 1, "power": 3}, "hard": {"quality": 2, "power": 5}},
		"templates": templates}


func _template(data: Dictionary, tid: String) -> Dictionary:
	for t in data["templates"]:
		if String(t["id"]) == tid:
			return t
	return {}


# --- Cases

func _test_constants() -> void:
	_check(PveRules.DIFFICULTIES == ["easy", "normal", "hard"], "difficulty order")
	_check(int(PveRules.QUALITY["easy"]) == 0 and int(PveRules.QUALITY["normal"]) == 1 and int(PveRules.QUALITY["hard"]) == 2, "quality points")


func _test_load() -> void:
	var r := PveRules.load_data()
	_check(bool(r["ok"]) and (r["issues"] as Array).is_empty(), "default file loads (%s)" % str(r["issues"]))
	_data = r["data"]
	var absolute := PveRules.load_data(ProjectSettings.globalize_path(PveRules.DEFAULT_PATH))
	_check(bool(absolute["ok"]) and absolute["data"] == _data, "absolute default path includes exactly the same expansion pools")
	_check(int(_data.get("schema_version", 0)) == 1 and String(_data.get("content_version", "")) != "", "schema / content version")
	var missing := PveRules.load_data("res://data/__no_such_file__.json")
	_check(not bool(missing["ok"]) and not (missing["issues"] as Array).is_empty() and (missing["data"] as Dictionary).is_empty(), "missing file -> not ok")


func _test_validate_real() -> void:
	var issues := PveRules.validate(_data, _known)
	_check(issues.is_empty(), "real data validates: %s" % str(issues))
	# Per difficulty at least 4 solo and 3 co-op templates
	for d in PveRules.DIFFICULTIES:
		_check(PveRules.candidates(_data, d, "solo").size() >= 4, "%s has >= 4 solo templates" % d)
		_check(PveRules.candidates(_data, d, "coop").size() >= 3, "%s has >= 3 coop templates" % d)
	# Each team has at least 2 types and does not beat all starters; bonuses are in range and
	# profiles exist
	var types := {}
	for cid in (_cfg.data["creatures"] as Dictionary):
		types[String(cid)] = String(_cfg.data["creatures"][cid].get("type", "normal"))
	var chart: Dictionary = _cfg.section("type_chart")
	var profiles: Dictionary = _cfg.section("tactics_profiles")
	for t in _data["templates"]:
		var enc := PveRules.encounter_of(_data, t)
		var teams: Array = [enc["solo"]["team"]]
		var profs: Array = [enc["solo"]["profile"]]
		var bonuses: Array = [enc["solo"]["seat_bonus"]]
		for c in enc["coop"]:
			teams.append(c["roster"])
			profs.append(c["profile"])
			bonuses.append(c["seat_bonus"])
		for team in teams:
			var ts := {}
			for f in team:
				ts[types[f]] = true
			_check(ts.size() >= 2, "%s team %s covers >= 2 types" % [t["id"], str(team)])
			_check(not PveRules.counters_all_starters(team, types, chart, PveRules.STARTERS), "%s team %s does not hard-counter all starters" % [t["id"], str(team)])
		for p in profs:
			_check(String(p) == "default" or profiles.has(String(p)), "%s profile %s exists" % [t["id"], p])
		for b in bonuses:
			_check(int(b["start_stage"]) >= 1, "%s start_stage >= 1" % t["id"])
			for k in ["hp", "attack", "defense"]:
				var v := float(b["stat_mult"][k])
				_check(v >= 1.0 and v <= 1.25, "%s stat_mult.%s in [1, 1.25]" % [t["id"], k])
	# The synthetic data is valid, as the base of the later cases
	_check(PveRules.validate(_synthetic(), _known).is_empty(), "synthetic baseline validates: %s" % str(PveRules.validate(_synthetic(), _known)))


func _test_validate_bad() -> void:
	var cases := [
		["unknown family", func(d): _template(d, "easy_0")["team"] = ["rattata", "caterpie", "missingno"], "unknown family"],
		["one type", func(d): _template(d, "easy_0")["team"] = ["rattata", "pidgey", "meowth"], "covers 1 type"],
		["counters all starters", func(d): _template(d, "easy_0")["team"] = ["growlithe", "psyduck", "oddish"], "hard-countered"],
		["counters via coop roster", func(d): _template(d, "easy_0")["coop"][1]["roster"] = ["vulpix", "poliwag", "pikachu"], "hard-countered"],
		["team size", func(d): _template(d, "easy_0")["team"] = ["rattata", "caterpie"], "exactly 3"],
		["duplicate family", func(d): _template(d, "easy_0")["team"] = ["rattata", "rattata", "oddish"], "duplicate family"],
		["mult above cap", func(d): _template(d, "hard_0")["seat_bonus"]["stat_mult"]["hp"] = 1.3, "stat_mult.hp"],
		["mult below 1", func(d): _template(d, "hard_0")["coop_seat_bonus"]["stat_mult"]["attack"] = 0.9, "stat_mult.attack"],
		["start_stage 0", func(d): _template(d, "hard_0")["seat_bonus"]["start_stage"] = 0, "start_stage"],
		["bad terrain", func(d): _template(d, "normal_0")["terrain"] = "void", "bad terrain"],
		["bad difficulty", func(d): _template(d, "normal_0")["difficulty"] = "insane", "bad difficulty"],
		["duplicate id", func(d): _template(d, "normal_1")["id"] = "normal_0", "duplicate id"],
		["coop needs 2", func(d): (_template(d, "normal_0")["coop"] as Array).pop_back(), "exactly 2"],
		["too few solo", func(d): _template(d, "hard_3")["weight_solo"] = 0, "solo templates"],
		["too few coop", func(d): _template(d, "hard_2")["weight_coop"] = 0, "coop templates"],
		["negative weight", func(d): _template(d, "easy_1")["weight_solo"] = -1, "non-negative"],
		["schema", func(d): d["schema_version"] = 2, "schema_version"],
		["quality", func(d): d["difficulties"]["hard"]["quality"] = 1, "quality"],
	]
	for c in cases:
		var d := _synthetic()
		(c[1] as Callable).call(d)
		var issues := PveRules.validate(d, _known)
		_check(_has_issue(issues, String(c[2])), "%s detected (%s)" % [c[0], str(issues)])
	# Types come from the values of known_families, not from the battle config
	var typed := {}
	for f in _known:
		typed[f] = {"type": String(_cfg.data["creatures"][f].get("type", "normal"))}
	typed["rattata"] = {"type": "normal"}
	typed["caterpie"] = {"type": "normal"}
	typed["oddish"] = {"type": "normal"}
	_check(_has_issue(PveRules.validate(_synthetic(), typed), "covers 1 type"), "types from known_families values are used")


func _test_counter() -> void:
	var types := {"bulbasaur": "grass", "charmander": "fire", "squirtle": "water",
		"growlithe": "fire", "psyduck": "water", "oddish": "grass", "pikachu": "electric", "rattata": "normal"}
	var chart: Dictionary = _cfg.section("type_chart")
	var st := PveRules.STARTERS
	_check(PveRules.counters_all_starters(["growlithe", "psyduck", "oddish"], types, chart, st), "fire + water + grass counters all")
	_check(PveRules.counters_all_starters(["growlithe", "psyduck", "pikachu"], types, chart, st), "fire + water + electric counters all")
	_check(not PveRules.counters_all_starters(["growlithe", "psyduck", "rattata"], types, chart, st), "fire + water without grass / electric: squirtle not countered")
	_check(not PveRules.counters_all_starters(["growlithe", "pikachu", "rattata"], types, chart, st), "nothing counters charmander")
	_check(not PveRules.counters_all_starters(["rattata", "rattata", "rattata"], types, chart, st), "neutral team")


func _test_run_seed() -> void:
	var a := PveRules.run_seed("player-1", 1)
	_check(a == PveRules.run_seed("player-1", 1), "deterministic")
	_check(a >= 0, "non-negative")
	_check(a != PveRules.run_seed("player-1", 2) and a != PveRules.run_seed("player-2", 1), "depends on player and seq")
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update("pve:player-1:1".to_utf8_buffer())
	var d := ctx.finish()
	var hex := d.slice(0, 8).hex_encode()
	var want := 0
	for i in 8:
		want = (want << 8) | int(d[i])
	want = want & 0x7fffffffffffffff
	_check(a == want, "SHA-256 first 8 bytes big-endian with top bit cleared (%s)" % hex)
	var neg_found := false
	for i in 200:
		if PveRules.run_seed("p", i) < 0:
			neg_found = true
	_check(not neg_found, "always 63-bit positive")


func _test_pick_shape() -> void:
	for d in PveRules.DIFFICULTIES:
		for mode in ["solo", "coop"]:
			for s in [1, 2, 99, 123456789]:
				var a := PveRules.pick(_data, d, mode, s)
				var b := PveRules.pick(_data, d, mode, s)
				_check(not a.is_empty() and a == b, "%s %s seed %d deterministic" % [d, mode, s])
				_check(String(a["difficulty"]) == d and int(a["quality"]) == int(PveRules.QUALITY[d]), "%s %s difficulty / quality" % [d, mode])
				for k in ["template_id", "difficulty", "npc_name_key", "terrain", "quality", "solo", "coop"]:
					_check(a.has(k), "%s %s has %s" % [d, mode, k])
				for k in ["team", "profile", "tactics_enabled", "seat_bonus"]:
					_check((a["solo"] as Dictionary).has(k), "solo has %s" % k)
				_check(PveRules.TERRAINS.has(String(a["terrain"])), "terrain valid")
				if mode == "coop":
					_check((a["coop"] as Array).size() == 2, "coop has two seats")
					for c in a["coop"]:
						_check((c["roster"] as Array).size() == 3 and String(c["profile"]) != "" and (c["seat_bonus"] as Dictionary).has("stat_mult"), "coop seat shape")


func _test_procedural() -> void:
	var types := {}
	var roles := {}
	for family in _known:
		var cr: Dictionary = _cfg.data["creatures"][family]
		types[family] = str(cr.get("type", "normal"))
		roles[family] = str(cr.get("unite_role", cr.get("role", "")))
	var chart: Dictionary = _cfg.section("type_chart")
	var pool: Dictionary = _data["procedural"]["pools"]
	var common: Array = pool["common"]
	var uncommon: Array = pool["uncommon"]
	var rare: Array = pool["rare"]
	var legendary: Array = pool["legendary"]
	var observed := {}
	for difficulty in PveRules.DIFFICULTIES:
		for mode in ["solo", "coop"]:
			var teams_seen := {}
			for seed in 100:
				var enc := PveRules.pick(_data, difficulty, mode, seed)
				_check(not enc.is_empty(), "%s %s seed %d generated" % [difficulty, mode, seed])
				if enc.is_empty():
					continue
				var teams: Array = [enc["solo"]["team"]] if mode == "solo" else [enc["coop"][0]["roster"], enc["coop"][1]["roster"]]
				var all: Array = []
				for team in teams:
					all.append_array(team)
					var team_types := {}
					var team_roles := {}
					for family in team:
						observed[str(family)] = true
						team_types[str(types.get(family, ""))] = true
						team_roles[str(roles.get(family, ""))] = true
					_check(team_types.size() >= 2 and team_roles.size() >= 2, "generated team has varied types and roles")
					_check(not PveRules.counters_all_starters(team, types, chart, PveRules.STARTERS), "generated team avoids starter hard counter")
					var unique := {}
					for family in all:
						unique[str(family)] = true
					_check(unique.size() == all.size(), "generated teams have no duplicate species")
				var allowed: Array = common + uncommon
				allowed += PveRules.STARTERS
				if difficulty == "normal":
					allowed += rare
				elif difficulty == "hard":
					allowed += rare + legendary
				_check(all.all(func(f): return allowed.has(f)), "difficulty pool respected")
				_check((all.filter(func(f): return legendary.has(f))).size() <= 1, "at most one legendary")
				teams_seen[JSON.stringify(teams)] = true
			_check(teams_seen.size() >= 15, "%s %s has varied generated teams (%d)" % [difficulty, mode, teams_seen.size()])
	var curated: Array = _data["procedural"]["adventure_roster"]
	_check(observed.size() >= 45 and observed.keys().all(func(f): return curated.has(f)),
		"generation covers the curated roster (%d families seen)" % observed.size())


func _test_expanded_opponents() -> void:
	var expansion: Array = _data["procedural"].get("expansion_families", [])
	_check(expansion.size() >= 40, "complete Johto lines are registered for encounter diversity")
	for form in RosterCatalog.battle_forms(RosterCatalog.load_default()):
		if expansion.has(str(form.family_id)):
			_check(int(form.dex) > 151, "expansion guarantee remains visible at every evolution stage")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PveRules.DEFAULT_PATH))
	_check(not raw["procedural"].has("expansion_families"), "catalog augmentation does not mutate raw encounter data")
	for mode in ["solo", "coop"]:
		var effective := PveRules._mode_procedural(_data["procedural"], mode)
		_check(int(effective["tier_weights"]["easy"].get("uncommon", 0)) > 0, "%s easy can encounter Johto starters and uncommon lines" % mode)
		for difficulty in PveRules.DIFFICULTIES:
			for seed in 100:
				var enc := PveRules.pick(_data, difficulty, mode, seed)
				_check(not enc.is_empty(), "expanded encounter is available")
				if enc.is_empty():
					continue
				var teams: Array = [enc["solo"]["team"]] if mode == "solo" else [enc["coop"][0]["roster"], enc["coop"][1]["roster"]]
				for team in teams:
					_check(team.any(func(f): return expansion.has(f)), "%s %s seed%d contains a Johto line" % [mode, difficulty, seed])
	# Legacy/custom pools without any eligible expansion must still generate.
	var legacy := _data.duplicate(true)
	for tier in legacy["procedural"]["pools"]:
		legacy["procedural"]["pools"][tier] = legacy["procedural"]["pools"][tier].filter(func(f): return not expansion.has(f))
	_check(not PveRules.pick(legacy, "easy", "solo", 7).is_empty(), "no expansion available does not block a custom pool")
	var absolute_catalog := CoopCatalog.new()
	_check(absolute_catalog.load_from(ProjectSettings.globalize_path(PveRules.DEFAULT_PATH)), "co-op absolute-path catalog loads")
	for difficulty in PveRules.DIFFICULTIES:
		for seed in 20:
			var enc := absolute_catalog.pick_encounter(difficulty, seed)
			_check(not enc.is_empty(), "co-op expanded encounter passes server validation")
			if not enc.is_empty():
				for bot in enc["bots"]:
					_check(bot["roster"].any(func(f): return expansion.has(f)), "server co-op bot includes a Johto line")


func _test_procedural_catalog() -> void:
	var catalog = CoopCatalog.new()
	_check(catalog.load_default() and catalog.is_ready(), "server accepts procedural content (%s)" % catalog.error)
	if not catalog.is_ready():
		return
	for difficulty in PveRules.DIFFICULTIES:
		for seed in 60:
			var enc := catalog.pick_encounter(difficulty, seed)
			_check(not enc.is_empty(), "%s seed %d passes server validation" % [difficulty, seed])
			if not enc.is_empty():
				_check((enc["bots"] as Array).size() == 2 and (enc["bots"][0]["roster"] as Array).size() == 3, "server receives two full AI teams")
	_check(PveRules.pick(_data, "insane", "solo", 1).is_empty(), "bad difficulty -> {}")
	_check(PveRules.pick(_data, "easy", "ranked", 1).is_empty(), "bad mode -> {}")
	_check(PveRules.pick({}, "easy", "solo", 1).is_empty(), "no data -> {}")
	# Different seeds reach several templates
	var seen := {}
	for s in 200:
		seen[String(PveRules.pick(_data, "normal", "solo", s)["template_id"])] = true
	_check(seen.size() == PveRules.candidates(_data, "normal", "solo").size(), "all normal solo templates reachable (%d)" % seen.size())


# Overrides of one mode affect only that mode; bad overrides are refused.
func _test_mode_overrides() -> void:
	var proc: Dictionary = _data["procedural"]
	var pools: Dictionary = proc["pools"]
	for mode in ["coop", "solo"]:
		_check(proc.get("mode_overrides", {}) is Dictionary and proc["mode_overrides"].has(mode), "real data has %s overrides" % mode)
		var plain: Dictionary = _data.duplicate(true)
		plain["procedural"]["mode_overrides"].erase(mode)
		_check(PveRules.validate(plain, _known).is_empty(), "data without %s override still validates" % mode)
		var own: Dictionary = proc["mode_overrides"][mode]
		var other := "solo" if mode == "coop" else "coop"
		for d in PveRules.DIFFICULTIES:
			var other_same := true
			var own_diff := false
			for seed in 60:
				other_same = other_same and PveRules.pick(_data, d, other, seed) == PveRules.pick(plain, d, other, seed)
				var enc := PveRules.pick(_data, d, mode, seed)
				own_diff = own_diff or enc != PveRules.pick(plain, d, mode, seed)
				var profiles: Array = own.get("profiles", {}).get(d, proc["profiles"][d])
				var weights: Dictionary = own.get("tier_weights", {}).get(d, proc["tier_weights"][d])
				var allowed: Array = []
				for tier in weights:
					if int(weights[tier]) > 0:
						allowed.append_array(pools[tier])
						if tier == "common":
							allowed.append_array(PveRules.STARTERS)
				var lines: Array = enc["coop"] if mode == "coop" else [enc["solo"]]
				for line in lines:
					var roster: Array = line.get("roster", line.get("team", []))
					_check(profiles.has(String(line["profile"])), "%s %s seed %d profile from its own override" % [d, mode, seed])
					_check(roster.all(func(f): return allowed.has(f)), "%s %s seed %d roster within its own tiers" % [d, mode, seed])
			_check(other_same, "%s: %s generation unchanged when removing %s override" % [d, other, mode])
			var touched := false
			for field in own:
				touched = touched or (own[field] as Dictionary).has(d)
			if touched:
				_check(own_diff, "%s: %s override changes its own generation" % [d, mode])
	var cases := [
		["bad mode", func(o): o["ranked"] = {}, "bad mode ranked"],
		["bad field", func(o): o["coop"]["pools"] = {"easy": {}}, "bad field pools"],
		["bad difficulty", func(o): o["coop"]["profiles"]["insane"] = ["default"], "bad difficulty insane"],
		["unknown profile", func(o): o["coop"]["profiles"]["easy"] = ["sleepy"], "unknown profile sleepy"],
		["empty profiles", func(o): o["coop"]["profiles"]["normal"] = [], "profiles is empty"],
		["unknown terrain", func(o): o["coop"]["terrains"] = {"hard": ["void"]}, "unknown terrain void"],
		["unknown tier", func(o): o["coop"]["tier_weights"]["hard"] = {"mythic": 5}, "bad tier weight mythic"],
		["zero weights", func(o): o["coop"]["tier_weights"]["easy"] = {"common": 0}, "no positive tier weights"],
		["non-string profile", func(o): o["coop"]["profiles"]["easy"] = [5], "non-string entry"],
		["legendary-only coop", func(o): o["coop"]["tier_weights"]["easy"] = {"legendary": 100}, "coop easy cannot generate"],
		["legendary-only solo", func(o): o["solo"] = {"tier_weights": {"easy": {"legendary": 100}}}, "solo easy cannot generate"],
	]
	for c in cases:
		var d: Dictionary = _data.duplicate(true)
		(c[1] as Callable).call(d["procedural"]["mode_overrides"])
		var issues := PveRules.validate(d, _known)
		_check(_has_issue(issues, String(c[2])), "override %s detected (%s)" % [c[0], str(issues)])
	var bad: Dictionary = _data.duplicate(true)
	bad["procedural"]["mode_overrides"] = []
	_check(_has_issue(PveRules.validate(bad, _known), "mode_overrides must be an object"), "non-object mode_overrides detected")


func _test_pick_avoid() -> void:
	for d in PveRules.DIFFICULTIES:
		for mode in ["solo", "coop"]:
			var pool := PveRules.candidates(_data, d, mode)
			for t in pool:
				var avoid := String(t["id"])
				var hit := false
				for s in 300:
					if String(PveRules.pick(_data, d, mode, s, avoid)["template_id"]) == avoid:
						hit = true
				_check(not hit, "%s %s never repeats %s when avoided" % [d, mode, avoid])
	# A single possible template is still returned
	var single := _synthetic([1, 0, 0, 0])
	_check(String(PveRules.pick(single, "easy", "solo", 5, "easy_0")["template_id"]) == "easy_0", "single candidate returned even if avoided")
	# An unknown avoid changes nothing
	_check(PveRules.pick(_data, "easy", "solo", 77, "nope") == PveRules.pick(_data, "easy", "solo", 77), "unknown avoid id is a no-op")


func _test_pick_weights() -> void:
	var data := _synthetic([3, 1, 0, 0])
	var counts := {}
	var n := 4000
	for s in n:
		var id := String(PveRules.pick(data, "easy", "solo", s)["template_id"])
		counts[id] = int(counts.get(id, 0)) + 1
	_check(not counts.has("easy_2") and not counts.has("easy_3"), "weight 0 never picked")
	var share := float(counts.get("easy_0", 0)) / float(n)
	_check(absf(share - 0.75) < 0.03, "3:1 weights -> ~75%% (got %.3f)" % share)
	# The co-op pool has only templates with weight_coop > 0 and two co-op teams
	var coop_seen := {}
	for s in 500:
		coop_seen[String(PveRules.pick(_synthetic(), "hard", "coop", s)["template_id"])] = true
	_check(not coop_seen.has("hard_3") and coop_seen.size() == 3, "coop pool excludes templates without coop")
	# Co-op seats use coop_seat_bonus
	var enc := PveRules.pick(_synthetic(), "hard", "coop", 3)
	_check(int(enc["coop"][0]["seat_bonus"]["start_stage"]) == 2 and is_equal_approx(float(enc["coop"][1]["seat_bonus"]["stat_mult"]["hp"]), 1.1), "coop_seat_bonus applied to both coop seats")
	_check(int(enc["solo"]["seat_bonus"]["start_stage"]) == 1, "solo uses seat_bonus")


func _test_pick_global_rng() -> void:
	seed(4242)
	var expect: Array = []
	for i in 5:
		expect.append(randi())
	seed(4242)
	var got: Array = []
	for i in 5:
		PveRules.pick(_data, "normal", "solo", i * 31)
		got.append(randi())
	_check(got == expect, "pick does not consume the global RNG")


func _test_quality_rows() -> void:
	var expect := {0: 0.05, 1: 0.05, 2: 0.10, 3: 0.10, 4: 0.15, 5: 0.15, 6: 0.20}
	for q in expect:
		var w := PveRules.quality_sum_weights(CONTRACT_ROWS, int(q))
		_check(is_equal_approx(float(w.get("rare", -1.0)), float(expect[q])), "quality %d -> rare %.2f" % [int(q), float(expect[q])])
	_check(is_equal_approx(float(PveRules.quality_sum_weights(CONTRACT_ROWS, 6)["common"]), 0.40), "quality 6 common 0.40")
	_check(PveRules.quality_sum_weights(CONTRACT_ROWS, 7).is_empty() and PveRules.quality_sum_weights(CONTRACT_ROWS, -1).is_empty(), "out of table -> {}")
	_check(PveRules.quality_sum_weights([], 0).is_empty(), "empty table -> {}")
	var w0 := PveRules.quality_sum_weights(CONTRACT_ROWS, 0)
	w0["rare"] = 1.0
	_check(is_equal_approx(float(CONTRACT_ROWS[0]["weights"]["rare"]), 0.05), "returns a copy")
	# quality_weights in egg_pools.json has a row for each sum 0 to 6, adding up to 1
	var pools: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/egg_pools.json"))
	if pools is Dictionary and (pools as Dictionary).get("quality_weights", null) is Array:
		for q in 7:
			var row := PveRules.quality_sum_weights(pools["quality_weights"], q)
			var total := 0.0
			for k in row:
				total += float(row[k])
			_check(not row.is_empty() and absf(total - 1.0) < 0.0001, "egg_pools quality %d row sums to 1" % q)


func _test_seat_fields() -> void:
	_check(PveRules.seat_fields({}).is_empty(), "empty bonus -> no seat fields")
	_check(PveRules.seat_fields({"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}}).is_empty(), "identity bonus -> no seat fields")
	var f := PveRules.seat_fields({"start_stage": 2, "stat_mult": {"hp": 1.5, "attack": 1.1}})
	_check(int(f["start_stage"]) == 2 and is_equal_approx(float(f["stat_mult"]["hp"]), 1.25) and is_equal_approx(float(f["stat_mult"]["defense"]), 1.0), "normalized and clamped")
	var n := PveRules.normalize_bonus({"start_stage": 0, "stat_mult": {"hp": 0.5}})
	_check(int(n["start_stage"]) == 1 and is_equal_approx(float(n["stat_mult"]["hp"]), 1.0), "normalize clamps low values")


# Every solo and co-op template builds a BattleSim without match_issues, with its bonuses applied.
func _test_build_battles() -> void:
	var starters := ["bulbasaur", "charmander", "squirtle"]
	for t in _data["templates"]:
		var enc := PveRules.encounter_of(_data, t)
		var solo: Dictionary = enc["solo"]
		var opp := {"side": "opponent", "team": "B", "roster": solo["team"]}
		opp.merge(PveRules.seat_fields(solo["seat_bonus"]))
		var sim = BattleSim.new(_cfg, 1, {}, {"mode": "1v1", "seats": [{"side": "player", "team": "A", "roster": starters}, opp]})
		_check(sim.match_issues.is_empty(), "%s solo battle builds (%s)" % [t["id"], str(sim.match_issues)])
		var stage := int(solo["seat_bonus"]["start_stage"])
		for uid in sim.teams["opponent"]:
			var u = sim.units[uid]
			_check(u.evolution_stage == mini(stage, u.max_evolution_stage) and u.hp == u.max_hp, "%s %s starts at stage %d full HP" % [t["id"], u.creature_id, u.evolution_stage])
		if (enc["coop"] as Array).size() == 2:
			var seats: Array = [{"side": "a1", "team": "A", "roster": starters}, {"side": "a2", "team": "A", "roster": starters}]
			for i in 2:
				var seat := {"side": "b%d" % (i + 1), "team": "B", "roster": enc["coop"][i]["roster"]}
				seat.merge(PveRules.seat_fields(enc["coop"][i]["seat_bonus"]))
				seats.append(seat)
			var duo = BattleSim.new(_cfg, 1, {}, {"mode": "2v2", "seats": seats})
			_check(duo.match_issues.is_empty(), "%s coop battle builds (%s)" % [t["id"], str(duo.match_issues)])


# Every npc_name_key has a text in both languages.
func _test_npc_names() -> void:
	var tables := {"en": {}, "zh_CN": {}}
	var dir := DirAccess.open("res://data/i18n")
	_check(dir != null, "i18n dir opens")
	if dir == null:
		return
	for f in dir.get_files():
		if not f.ends_with(".json"):
			continue
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/" + f))
		if not doc is Dictionary:
			continue
		for lang in tables:
			if (doc as Dictionary).get(lang, null) is Dictionary:
				(tables[lang] as Dictionary).merge((doc as Dictionary)[lang])
	for t in _data["templates"]:
		var key := String(t["npc_name_key"])
		for lang in tables:
			_check(String((tables[lang] as Dictionary).get(key, "")) != "", "%s npc %s has %s text" % [t["id"], key, lang])
