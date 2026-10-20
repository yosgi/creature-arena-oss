extends SceneTree

# NPC 关卡内容校验（data/npc_stages.json schema 2 + data/egg_pools.json + data/roster_001_100.json）：
# id 唯一、引用的进化线都存在于 roster、每关 3 只、首通奖励固定为 1 枚孵蛋印记（不再直接解锁）、每关有双语关卡名与 NPC 名、
# 强度不低于前置关卡、战术画像存在于战斗配置（或为 default）、每关两个完整的合作 AI 队伍、每日挑战模板、
# 全新玩家沿 requires BFS 可到达全部关卡、44 条进化线 = 3 条初始 + 41 条恰在一个蛋池。
# 另有校验器自检：故意构造的坏内容必须被发现。
# 运行：godot --headless --path . -s res://tests/test_progress_content.gd

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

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
	_check(idx.forms.size() == 100 and idx.families.size() == 44, "100 forms in 44 families")
	_check(idx.starter_families.size() == 3, "3 starter families")
	var ids: Array[String] = idx.stage_ids()
	_check(ids.size() == idx.stages.size() and ids.size() >= 10, "unique stage ids (%d)" % ids.size())
	var profiles: Dictionary = _config_profiles()
	for sid in ids:
		var team: Array = idx.stage_team(sid)
		_check(team.size() == 3, "%s has 3 NPC members" % sid)
		for fam in team:
			_check(idx.has_family(str(fam)) and idx.stage1_form(str(fam)) == str(fam), "%s member %s is a roster stage-1 family" % [sid, fam])
		_check(idx.stage_reward_families(sid).is_empty() and idx.stage_egg_marks(sid) == 1, "%s first clear gives exactly 1 egg mark (no direct unlock)" % sid)
		var coop: Array = idx.coop_enemy_teams(sid)
		_check(coop.size() == 2, "%s has 2 coop AI teams" % sid)
		for t in coop:
			_check((t as Array).size() == 3, "%s coop team has 3 members" % sid)
			for fam in t:
				_check(idx.has_family(str(fam)) and idx.stage1_form(str(fam)) == str(fam), "%s coop member %s is a stage-1 family" % [sid, fam])
		for cp in idx.coop_profiles(sid):
			_check(profiles.is_empty() or profiles.has(str(cp)), "%s coop profile %s exists in battle config" % [sid, cp])
		for key_field in ["name_key", "npc_name_key"]:
			var key: String = str(idx.stage(sid).get(key_field, ""))
			_check(key.begins_with("progress.") and Loc.table("en").has(key) and Loc.table("zh_CN").has(key), "%s %s bilingual" % [sid, key_field])
		var profile: String = idx.stage_profile(sid)
		_check(profile == "default" or profiles.is_empty() or profiles.has(profile), "%s tactics_profile %s exists in battle config" % [sid, profile])
		_check(["default", "aggressive", "defensive", "evolver"].has(profile), "%s profile is a contract profile name" % sid)
		var reward_value: Variant = idx.stage(sid).get("first_clear_reward", {})
		_check(reward_value is Dictionary and (reward_value as Dictionary).keys() == ["egg_mark"], "%s reward is {egg_mark} only" % sid)
	var pooled := 0
	for tier in idx.egg_tier_order:
		pooled += idx.egg_tier_families(tier).size()
	_check(pooled + 3 == 44, "egg pools + starters cover exactly 44 families (%d + 3)" % pooled)
	for t in idx.daily_templates:
		var td: Dictionary = t
		_check(profiles.is_empty() or profiles.has(str(td["tactics_profile"])), "daily %s profile exists in battle config" % td["id"])
	var reach: Dictionary = idx.reachability()
	_check((reach["stages"] as Array).size() == ids.size(), "BFS reaches every stage")
	_check((reach["families"] as Array).size() == 44, "all 44 families obtainable (starters + egg pools)")
	# 强度递增：首关最弱、最后一关最强，沿 requires 不下降
	var first: String = ids[0]
	var last: String = ids[ids.size() - 1]
	_check(idx.stage_requires(first).is_empty() and idx.stage_power(first) == 1, "first stage has no prerequisite and power 1")
	for sid in ids:
		_check(idx.stage_power(sid) <= idx.stage_power(last), "%s not stronger than the final stage" % sid)
	_check(not idx.stage_tactics_enabled(first) and idx.stage_tactics_enabled(last), "tutorial stage plays no cards, final stage uses tactics")
	# 每条进化线都有解锁来源（起始或孵蛋）
	for fam in idx.families:
		_check(idx.starter_families.has(fam) or str(idx.reward_source.get(fam, "")) == "egg", "%s has an unlock source" % fam)
	_test_validator_catches_problems()
	if failures.is_empty():
		print("PASS test_progress_content: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_content: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _config_profiles() -> Dictionary:
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string("res://data/battle_config.json")) != OK or not j.data is Dictionary:
		return {}
	var v: Variant = (j.data as Dictionary).get("tactics_profiles", {})
	return v if v is Dictionary else {}


func _test_validator_catches_problems() -> void:
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_100.json"))
	var stages: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npc_stages.json"))
	var cases := {
		"duplicate id": func(d: Dictionary) -> void: ((d["stages"] as Array)[1] as Dictionary)["id"] = "stage_01",
		"unknown family": func(d: Dictionary) -> void: ((d["stages"] as Array)[0] as Dictionary)["team"] = ["caterpie", "weedle", "missingno"],
		"two members": func(d: Dictionary) -> void: ((d["stages"] as Array)[0] as Dictionary)["team"] = ["caterpie", "weedle"],
		"direct unlock reward": func(d: Dictionary) -> void: ((d["stages"] as Array)[1] as Dictionary)["first_clear_reward"] = {"unlock": ["caterpie"]},
		"two egg marks": func(d: Dictionary) -> void: ((d["stages"] as Array)[1] as Dictionary)["first_clear_reward"] = {"egg_mark": 2},
		"missing coop team": func(d: Dictionary) -> void: ((d["stages"] as Array)[2] as Dictionary).erase("coop_enemy_teams"),
		"unknown daily band": func(d: Dictionary) -> void: ((d["daily_templates"] as Array)[0] as Dictionary)["band"] = "insane",
		"missing name key": func(d: Dictionary) -> void: ((d["stages"] as Array)[0] as Dictionary)["name_key"] = "progress.stage.nope",
		"cycle": func(d: Dictionary) -> void: ((d["stages"] as Array)[0] as Dictionary)["requires"] = ["stage_02"],
		"dropped stage": func(d: Dictionary) -> void: (d["stages"] as Array).pop_back(),
		"bad starter": func(d: Dictionary) -> void: d["starter_families"] = ["bulbasaur", "charmander", "missingno"],
	}
	for name in cases:
		var d: Dictionary = (stages as Dictionary).duplicate(true)
		(cases[name] as Callable).call(d)
		var idx = ContentIndex.from_dicts(roster, d)
		_check(not idx.validate().is_empty(), "validator catches: %s" % name)
