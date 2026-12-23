extends SceneTree

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")


func _initialize() -> void:
	var backend := Backends.MemoryBackend.new()
	var svc := ProgressService.new(backend)
	svc.load_progress()
	assert(svc.unlocked_families().is_empty())
	assert(not svc.can_play_pve())
	assert(not bool(svc.choose_starter("chikorita").get("ok", false)))
	assert(bool(svc.choose_starter("squirtle").get("ok", false)))
	assert(svc.unlocked_families() == ["squirtle"])
	assert(svc.get_team() == ["squirtle"])
	assert(not svc.can_play_pve())
	var eggs: Array = svc.data()["eggs"]
	assert(eggs.size() == 5)
	var rare := 0
	var common := 0
	var families := {}
	for egg in eggs:
		var e: Dictionary = egg
		rare += 1 if e["tier"] == "rare" else 0
		common += 1 if e["tier"] == "common" else 0
		families[str(e["family_id"])] = true
	assert(rare == 1 and common == 4 and families.size() == 5)
	assert(not bool(svc.choose_starter("bulbasaur").get("ok", false)))
	for i in 2:
		assert(bool(svc.hatch_egg(str((eggs[i] as Dictionary)["egg_id"])).get("ok", false)))
		if i == 0:
			assert(svc.unlocked_families().size() == 2)
			assert(not svc.can_play_pve())
	assert(svc.get_team().size() == 3)
	assert(svc.can_play_pve())
	var reloaded := ProgressService.new(backend)
	reloaded.load_progress()
	assert(reloaded.unlocked_families().size() == 6)
	for family in ["chikorita", "cyndaquil", "totodile"]:
		assert(reloaded.unlocked_families().has(family))
	assert(reloaded.get_team().size() == 3)
	var old: Dictionary = SaveStore.sanitize({"unlocked": ["pikachu", "squirtle", "bulbasaur"],
		"team": ["pikachu", "squirtle", "bulbasaur"], "online_team": ["squirtle", "pikachu", "bulbasaur"]}, svc.content)
	assert(old.unlocked.size() == 6)
	assert(old.team == ["pikachu", "squirtle", "bulbasaur"])
	assert(old.online_team == ["squirtle", "pikachu", "bulbasaur"])
	var doc: Dictionary = reloaded.data().duplicate(true)
	var first := EggRules.draw_egg(doc, reloaded.content, "pve:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "2026-11-06T00:00:00Z", 0, ["mewtwo"])
	var second := EggRules.draw_egg(doc, reloaded.content, "pve:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "2026-11-06T00:00:00Z", 0, ["mewtwo"])
	assert(first == second)
	var boosted := 0
	var baseline := 0
	for n in 100:
		var trial: Dictionary = {"player_id": "%032x" % (n + 100), "unlocked": ["squirtle"],
			"eggs": [], "egg_awards_count": 5, "rare_drought": 0}
		if str(EggRules.draw_egg(trial, reloaded.content, "", "", 0, ["mewtwo"])["egg"]["family_id"]) == "mewtwo":
			boosted += 1
		if str(EggRules.draw_egg(trial, reloaded.content, "", "", 0)["egg"]["family_id"]) == "mewtwo":
			baseline += 1
	assert(boosted > baseline + 15)
	var pending_doc: Dictionary = {"player_id": "b".repeat(32), "unlocked": ["squirtle"], "eggs": [],
		"egg_awards_count": 0, "rare_drought": 0, "egg_marks": 0, "pending_win_quality": [],
		"pending_encounter_families": [], "rewarded_run_ids": [], "rewarded_difficulty": {}}
	for n in 3:
		EggRules.award_win(pending_doc, "pve:%032x" % n, "easy", reloaded.content,
			"2026-11-06T00:00:00Z", ["mewtwo"] if n == 0 else [])
		if n == 0:
			assert((pending_doc["pending_encounter_families"] as Array).has("mewtwo"))
	assert((pending_doc["pending_encounter_families"] as Array).is_empty())
	print("PASS test_starter_onboarding")
	quit()
