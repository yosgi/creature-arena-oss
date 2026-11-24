extends SceneTree

const Index := preload("res://scripts/progress/content_index.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Progress := preload("res://scripts/progress/progress_service.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")

var content = Index.load_default()
var config = Config.load_default()
var failures := 0


func _initialize() -> void:
	_check(content.adventure_roster.size() == 36, "36 adventure routes")
	_check(content.adventure_families_from(content.families).size() == 36, "all 36 are unique playable routes")
	_check(config.section("creatures").keys().size() > content.adventure_roster.size(), "full roster includes further families")
	_test_adventure_content()
	_test_saved_teams()
	_test_random()
	if failures == 0:
		print("PASS test_adventure_modes")
	quit(failures)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _test_adventure_content() -> void:
	var data: Dictionary = PveRules.load_data()["data"]
	var foes := {}
	for difficulty in PveRules.DIFFICULTIES:
		# Legendaries have a low selection weight, so cover the whole hard pool.
		for seed in (2200 if difficulty == "hard" else 100):
			var encounter := PveRules.pick(data, difficulty, "solo", seed)
			if encounter.is_empty():
				_check(false, "adventure can build every encounter")
				break
			for family in encounter["solo"]["team"]:
				foes[family] = true
	_check(foes.size() == 36 and content.adventure_families_from(foes.keys()).size() == 36,
		"all 36 routes appear across adventure difficulties (got %s)" % foes.size())
	var coop_has_outsider := false
	for seed in 15:
		var encounter := PveRules.pick(data, "normal", "coop", seed)
		for seat in encounter.get("coop", []):
			coop_has_outsider = coop_has_outsider or seat["roster"].any(func(family): return not content.adventure_allows(family))
	_check(coop_has_outsider, "co-op opponents retain the expanded roster")
	var eggs: Dictionary = EggRules.available_by_tier({}, content)
	var unlockable := {}
	for family in content.starter_families:
		unlockable[family] = true
	for tier in eggs:
		for family in eggs[tier]:
			unlockable[family] = true
	_check(unlockable.size() == 36 and content.adventure_families_from(unlockable.keys()).size() == 36,
		"starters and all current egg tiers unlock exactly the adventure roster")
	var profiles: Dictionary = config.section("attack_patterns")
	var kinds := {}
	var beam_routes := {}
	for family in content.adventure_roster:
		var forms: Array = content.forms_of_family(family)
		_check(profiles.has(forms[0]), "opening form has its own attack profile: %s" % family)
		for form in forms:
			for profile in profiles.get(form, {}).values():
				kinds[profile["kind"]] = true
				if profile["kind"] == "beam":
					beam_routes[family] = true
	_check(beam_routes.size() >= 10, "at least ten adventure routes can answer a beam")
	for kind in ["fan", "homing", "ricochet", "fork", "wave", "beam", "bomb", "combo", "spin", "ward"]:
		_check(kinds.has(kind), "adventure keeps combat pattern: %s" % kind)


func _test_saved_teams() -> void:
	var legacy := ["caterpie", "venonat", "abra"]
	var migrated := SaveStore.sanitize({"unlocked": legacy, "team": legacy}, content)
	_check(migrated["online_team"] == legacy, "legacy online roster survives")
	_check(migrated["team"] == legacy, "legacy saved roster survives migration")
	for family in legacy:
		_check(migrated["unlocked"].has(family), "legacy family stays unlocked")
	_check(SaveStore.sanitize(migrated, content) == migrated, "save migration is idempotent")
	var old_egg := {
		"egg_id": "bc".repeat(16), "seq": 0, "source_reward_id": "stage:starter_bonus_0:first_clear",
		"tier": content.tier_of_family("caterpie"), "family_id": "caterpie", "commemorative": false,
	}
	var partial := SaveStore.sanitize({"unlocked": ["bulbasaur"], "team": ["bulbasaur"], "eggs": [old_egg]}, content)
	_check(partial["eggs"].size() == 1 and partial["eggs"][0]["family_id"] == "caterpie", "older starter eggs stay in the bag")
	_check(content.adventure_families_from(partial["unlocked"]).size() >= 3, "an old starter save can finish onboarding")
	var svc = Progress.new(Backends.MemoryBackend.new())
	svc.load_progress()
	svc._commit(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = legacy.duplicate()
		doc["team"] = legacy.duplicate()
		return {})
	_check(svc.set_team(legacy)["error"] == "outside_adventure", "adventure rejects unrestricted team")
	_check(svc.set_online_team(legacy)["ok"], "online allows unrestricted unlocked team")
	var begin: Dictionary = svc.begin_pve("normal")
	_check(begin["ok"] and content.adventure_families_from(begin["player_team"]).size() == 3,
		"old save starts adventure with the migrated party")
	var encounter: Dictionary = begin.get("encounter", {}).duplicate(true)
	if encounter.has("solo"):
		encounter["solo"]["team"] = legacy.duplicate()
		svc._commit(func(doc: Dictionary) -> Dictionary:
			doc["active_run"]["encounter_json"] = JSON.stringify(encounter)
			return {})
		svc._encounter_cache.clear()
		var resumed: Dictionary = svc.begin_pve("normal")
		_check(resumed["ok"] and resumed["run_id"] == begin["run_id"]
			and content.adventure_families_from(resumed["encounter"]["solo"]["team"]).size() == 3,
			"legacy encounter is rebuilt in the same run")


func _test_random() -> void:
	var random = SoloSession.new(config)
	random.fixed_seed = 91762
	random.setup_random()
	random.start()
	_check(not random.is_pve() and random.progress == null and random.run_id == "", "random battle opens without a save")
	_check(random.sim.match_issues.is_empty() and random.sim.is_tactics_enabled("opponent"), "random battle builds against active AI")
	var first: Array = random.player_team + random.opponent_team
	random.rematch()
	_check(first != random.player_team + random.opponent_team, "rematch rerolls the teams")
	var drawn := {}
	for match_no in 220:
		var seats: Array = random.match_spec()["seats"]
		var combined: Array = seats[0]["roster"] + seats[1]["roster"]
		var unique := {}
		for family in combined:
			unique[family] = true
			drawn[family] = true
		_check(combined.size() == 6 and unique.size() == 6, "each random match has six distinct routes")
		random.rematch()
	_check(drawn.size() == content.families.size(), "random battles cover the full catalog")
