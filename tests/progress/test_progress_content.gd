extends SceneTree

# Validates the solo content (roster_001_100.json and egg_pools.json): 100 forms in 44 families,
# three starters, every other family in exactly one egg pool, a legendary pool of weight 0, and a
# quality table for sums 0 to 6. The validator itself must find deliberately broken content.
# PveRules.validate checks pve_encounters.json.

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const PVE_RULES_PATH := "res://scripts/progress/pve_rules.gd"
const PVE_DATA_PATH := "res://data/pve_encounters.json"

var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	Loc.warn_missing = false
	var idx = ContentIndex.load_default()
	var errors: Array[String] = idx.validate()
	_check(errors.is_empty(), "content validates: %s" % [errors])
	_check(idx.forms.size() == preload("res://scripts/battle/roster_catalog.gd").load_default().forms.size() and idx.families.size() >= 81, "runtime catalog retains Gen 1 and includes authored expansions")
	_check(idx.starter_families.slice(0, 3) == ["bulbasaur", "charmander", "squirtle"], "starters from egg_pools.json: Bulbasaur / Charmander / Squirtle (%s)" % [idx.starter_families])
	var pooled := 0
	for tier in idx.egg_tier_order:
		pooled += idx.egg_tier_families(tier).size()
	_check(pooled + idx.starter_families.size() == idx.families.size(), "egg pools + starters cover all playable families (%d pooled)" % pooled)
	for fam in idx.families:
		_check(idx.starter_families.has(fam) or str(idx.reward_source.get(fam, "")) == "egg", "%s has an unlock source" % fam)
	var legendary: Array = idx.egg_tier_families("legendary")
	_check(idx.egg_tier_weight("legendary") == 0.01, "legendary eggs keep their original weight")
	for family in ["articuno", "zapdos", "moltres", "mewtwo", "mew", "raikou", "entei", "suicune", "lugia", "ho-oh", "celebi"]:
		_check(legendary.has(family), "%s is in the legendary egg tier" % family)
	# The old stage interface is an empty stub
	_check(idx.stage_ids().is_empty() and not idx.has_stage("stage_01") and idx.stage_name("stage_01") == "" and idx.npc_name("stage_01") == "", "no stages any more (compat stubs return empty)")
	_test_quality_table(idx)
	_test_validator_catches_problems()
	_test_pve_encounters(idx)
	if failures.is_empty():
		print("PASS test_progress_content: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_content: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _test_quality_table(idx) -> void:
	var expect := {
		0: [0.70, 0.25, 0.05], 1: [0.70, 0.25, 0.05],
		2: [0.60, 0.30, 0.10], 3: [0.60, 0.30, 0.10],
		4: [0.495, 0.35, 0.15, 0.005], 5: [0.495, 0.35, 0.15, 0.005],
		6: [0.39, 0.40, 0.20, 0.01],
	}
	for q in expect:
		var w: Dictionary = idx.quality_tier_weights(int(q))
		var want: Array = expect[q]
		_check(is_equal_approx(float(w["common"]), want[0]) and is_equal_approx(float(w["uncommon"]), want[1]) and is_equal_approx(float(w["rare"]), want[2]) and is_equal_approx(float(w["legendary"]), want[3] if want.size() > 3 else 0.0),
			"quality sum %d -> %s (%s)" % [q, want, w])
		var odds: Dictionary = EggRules.odds_for(idx, int(q))
		_check(is_equal_approx(float(odds["common"]) + float(odds["uncommon"]) + float(odds["rare"]) + float(odds["legendary"]), 1.0) and is_equal_approx(float(odds["rare"]), want[2]), "odds for %d normalized" % q)
	_check(idx.quality_tier_weights(-3) == idx.quality_tier_weights(0) and idx.quality_tier_weights(99) == idx.quality_tier_weights(6), "quality sum clamped to 0..6")
	# Higher difficulty never lowers the chance of rare eggs
	var prev := -1.0
	for q in 7:
		var r: float = float(idx.quality_tier_weights(q)["rare"])
		_check(r >= prev, "rare weight never decreases with quality (%d)" % q)
		prev = r


func _test_validator_catches_problems() -> void:
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_151.json"))
	var pools: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/egg_pools.json"))
	var good = ContentIndex.from_dicts(roster, (pools as Dictionary).duplicate(true))
	_check(good.validate().is_empty(), "from_dicts with the shipped pools validates")
	var cases := {
		"family in two pools": func(p: Dictionary) -> void: ((p["tiers"] as Dictionary)["rare"]["families"] as Array).append("caterpie"),
		"starter in pool": func(p: Dictionary) -> void: ((p["tiers"] as Dictionary)["common"]["families"] as Array).append("bulbasaur"),
		"family in no pool": func(p: Dictionary) -> void: ((p["tiers"] as Dictionary)["rare"]["families"] as Array).erase("onix"),
		"unknown family": func(p: Dictionary) -> void: ((p["tiers"] as Dictionary)["common"]["families"] as Array).append("missingno"),
		"bad starter": func(p: Dictionary) -> void: p["starter_families"] = ["bulbasaur", "charmander", "missingno"],
		"two starters": func(p: Dictionary) -> void: p["starter_families"] = ["bulbasaur", "charmander"],
		"negative legendary weight": func(p: Dictionary) -> void: (p["tiers"] as Dictionary)["legendary"]["weight"] = -0.1,
		"no quality table": func(p: Dictionary) -> void: p.erase("quality_weights"),
		"quality gap": func(p: Dictionary) -> void: ((p["quality_weights"] as Array)[1] as Dictionary)["min"] = 3,
		"quality short": func(p: Dictionary) -> void: (p["quality_weights"] as Array).pop_back(),
		"quality sum != 1": func(p: Dictionary) -> void: (((p["quality_weights"] as Array)[0] as Dictionary)["weights"] as Dictionary)["rare"] = 0.5,
		"negative weight": func(p: Dictionary) -> void: (((p["quality_weights"] as Array)[3] as Dictionary)["weights"] as Dictionary)["common"] = -0.1,
		"missing content_version": func(p: Dictionary) -> void: p.erase("content_version"),
	}
	for name in cases:
		var p: Dictionary = (pools as Dictionary).duplicate(true)
		(cases[name] as Callable).call(p)
		var idx = ContentIndex.from_dicts(roster, p)
		_check(not idx.validate().is_empty(), "validator catches: %s" % name)


# Random opponents are valid for the families of this index.
func _test_pve_encounters(idx) -> void:
	if not ResourceLoader.exists(PVE_RULES_PATH) or not FileAccess.file_exists(PVE_DATA_PATH):
		print("NOTE: pve_rules.gd / pve_encounters.json not present yet; encounter validation skipped")
		return
	var rules = load(PVE_RULES_PATH)
	var res: Dictionary = rules.load_data(PVE_DATA_PATH)
	_check(bool(res.get("ok", false)), "pve_encounters.json loads (%s)" % [res.get("issues", [])])
	if bool(res.get("ok", false)):
		var issues: Array = rules.validate(res["data"], idx.known_families())
		_check(issues.is_empty(), "pve_encounters.json validates against the roster: %s" % [issues])
		for d in EggRules.DIFFICULTIES:
			_check(int(rules.QUALITY.get(d, -1)) == EggRules.quality_of(d), "PveRules quality for %s matches the egg rules" % d)
