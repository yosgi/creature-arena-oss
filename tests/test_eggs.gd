extends SceneTree

# 孵蛋养成的 headless 测试（docs/egg_hatching_progression.md 第 6 节验收 1–5；界面验收 6 见 test_eggs_ui.gd）：
# 1. 新档前三个不同剧情关各 +1 印记、第三个恰得 1 蛋；同关重复胜利 / 失败 / 练习（无结算入口）不加；第 14 关后 4 蛋 + 2/3。
# 2. 每日 3 个不同挑战（稳定种子、至少一个初始三只可挑战）各首通后恰得 1 蛋；同日重打不计；UTC 换日出新 ID；刷新 / 双标签不重发。
# 3. 41 个非初始家族恰在一个池；所中池空 → 循环找有内容的池；全拥有 → 纪念蛋（可正常孵化）；稀有保底；抽蛋确定性复现。
# 4. 1/2/4 小时蛋离线计时；回拨不倒退、异常前跳只记录；关闭标签 / 导出导入 / 重复点击不重置或重复解锁；背包 > 9 颗完整保留。
# 5. 老档升级不丢解锁 / 队伍 / 首通 / 已遇见、不补印记、首次加载提示规则变化；合作各自结算、单人与合作同关不重复。
# 另：多标签（Web Locks 单写者；无锁兜底的合并重放）、存储失败不给假成功；全程零引擎 error / warning。
# 运行：godot --headless --path . -s res://tests/test_eggs.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const DailyRules := preload("res://scripts/progress/daily_rules.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const STORY_ORDER := ["stage_01", "stage_02", "stage_03", "stage_04", "stage_05", "stage_06", "stage_07", "stage_08", "stage_09", "stage_10", "stage_11", "stage_12", "stage_13", "stage_14"]


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"
	var winner := "player"

	func advance(_dt: float) -> void:
		pass

	func drain_events() -> Array:
		return []


class FakeLocks extends RefCounted:
	var holder := ""
	var queue: Array = []

	func acquire(tab: String) -> void:
		if holder == "":
			holder = tab
		elif holder != tab and not queue.has(tab):
			queue.append(tab)

	func close(tab: String) -> void:
		queue.erase(tab)
		if holder == tab:
			holder = str(queue.pop_front()) if not queue.is_empty() else ""


class FakeLock extends RefCounted:
	var browser: FakeLocks
	var tab := ""
	var started := false

	func _init(p_browser: FakeLocks, p_tab: String) -> void:
		browser = p_browser
		tab = p_tab

	func start() -> void:
		if not started:
			started = true
			browser.acquire(tab)

	func state() -> String:
		if not started:
			return "pending"
		return "writer" if browser.holder == tab else "waiting"

	func is_soft() -> bool:
		return false


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0
var now := 0                 # 注入的 UTC 时钟（Unix 秒）
var tick_ms := 0             # 注入的单调时钟（毫秒）
var content = null
var _sims: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	Loc.set_locale("en")
	content = ContentIndex.load_default()
	now = _unix("2026-10-20T10:00:00Z")
	_test_content_and_pools()
	_test_story_marks()
	_test_daily()
	_test_draw_rules()
	_test_hatching_and_time()
	_test_clock_correction()
	_test_export_import_and_bag()
	_test_legacy_upgrade()
	_test_coop()
	_test_multitab()
	_test_storage_failures()
	_test_session_banners()
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_eggs: %d checks" % checks)
		quit(0)
	else:
		printerr("test_eggs: %d/%d failed" % [failures.size(), checks])
		quit(1)


static func _unix(iso: String) -> int:
	return EggRules.unix_of(iso)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _clock() -> int:
	return now


func _ticks() -> int:
	return tick_ms


func _service(mem = null, p_lock = null):
	var backend = mem if mem != null else Backends.MemoryBackend.new()
	var svc = ProgressService.new(backend, content, _clock, _next_id, p_lock)
	svc.ticks = _ticks
	svc.accepted_sim_scripts.append(OutcomeSim)
	svc.load_progress()
	return svc


func _win(svc, sid: String, team: String = "A") -> Dictionary:
	var b: Dictionary = svc.begin_stage(sid)
	if not bool(b.get("ok", false)):
		return {"ok": false, "error": b.get("error", ""), "mark_gained": false}
	var sim := OutcomeSim.new()
	sim.winner_team = team
	sim.winner = "player" if team == "A" else "opponent"
	_sims.append(sim)
	svc.bind_battle(str(b["battle_id"]), sim)
	return svc.settle(sid, str(b["battle_id"]), sim)


func _sources(svc) -> Array:
	return svc.data()["claimed_egg_sources"]


func _eggs(svc) -> Array:
	return svc.data()["eggs"]


# 存档不变量：每个奖励源恰好 1 枚印记 → 已领取源数 = 3 × 获得蛋数 + 当前印记
func _invariant(doc: Dictionary) -> bool:
	return (doc["claimed_egg_sources"] as Array).size() == 3 * int(doc["egg_awards_count"]) + int(doc["egg_marks"]) and (doc["eggs"] as Array).size() == int(doc["egg_awards_count"])


# ---------------------------------------------------------------- 内容与分池

func _test_content_and_pools() -> void:
	_check(content.validate().is_empty(), "content validates: %s" % [content.validate()])
	_check(content.starter_families == ["bulbasaur", "charmander", "squirtle"], "starters are Bulbasaur / Charmander / Squirtle (%s)" % [content.starter_families])
	var counted := {}
	for tier in content.egg_tier_order:
		for fam in content.egg_tier_families(tier):
			counted[str(fam)] = int(counted.get(str(fam), 0)) + 1
	var non_starters := 0
	var exactly_one := true
	for fam in content.families:
		if content.starter_families.has(fam):
			_check(not counted.has(fam), "starter %s not in any egg pool" % fam)
			continue
		non_starters += 1
		if int(counted.get(fam, 0)) != 1:
			exactly_one = false
	_check(non_starters == 41 and exactly_one and counted.size() == 41, "each of the 41 non-starter families is in exactly one pool (%d)" % counted.size())
	_check(content.egg_tier_families("common").size() == 17 and content.egg_tier_families("uncommon").size() == 19 and content.egg_tier_families("rare").size() == 5, "pool sizes 17 / 19 / 5")
	_check(is_equal_approx(content.egg_tier_weight("common"), 0.70) and is_equal_approx(content.egg_tier_weight("uncommon"), 0.25) and is_equal_approx(content.egg_tier_weight("rare"), 0.05) and content.egg_tier_weight("legendary") == 0.0, "weights 70 / 25 / 5 / legendary 0")
	_check(content.egg_tier_hatch_sec("common") == 3600 and content.egg_tier_hatch_sec("uncommon") == 7200 and content.egg_tier_hatch_sec("rare") == 14400 and content.commemorative_hatch_sec == 3600, "hatch 1 h / 2 h / 4 h, keepsake 1 h")
	_check(content.rare_pity == 10 and content.egg_empty_cycle == ["rare", "uncommon", "common"], "pity 10, empty-pool cycle rare → uncommon → common")
	for sid in content.stage_ids():
		_check(content.stage_reward_families(sid).is_empty() and content.stage_egg_marks(sid) == 1, "%s rewards 1 egg mark, no direct unlock" % sid)
		var coop: Array = content.coop_enemy_teams(sid)
		_check(coop.size() == 2 and (coop[0] as Array).size() == 3 and (coop[1] as Array).size() == 3 and content.coop_profiles(sid).size() == 2, "%s has 2 complete coop AI teams + profiles" % sid)
	# 校验器自检
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_100.json"))
	var stages: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npc_stages.json"))
	var pools: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/egg_pools.json"))
	var cases := {
		"direct unlock kept": func(s: Dictionary, _p: Dictionary) -> void: ((s["stages"] as Array)[0] as Dictionary)["first_clear_reward"] = {"unlock": ["caterpie"]},
		"family in two pools": func(_s: Dictionary, p: Dictionary) -> void: ((p["tiers"] as Dictionary)["rare"]["families"] as Array).append("caterpie"),
		"starter in pool": func(_s: Dictionary, p: Dictionary) -> void: ((p["tiers"] as Dictionary)["common"]["families"] as Array).append("bulbasaur"),
		"family in no pool": func(_s: Dictionary, p: Dictionary) -> void: ((p["tiers"] as Dictionary)["rare"]["families"] as Array).erase("onix"),
		"coop team of two": func(s: Dictionary, _p: Dictionary) -> void: ((s["stages"] as Array)[0] as Dictionary)["coop_enemy_teams"] = [["caterpie", "weedle"], ["paras", "rattata", "pidgey"]],
		"hard daily as easy": func(s: Dictionary, _p: Dictionary) -> void: ((s["daily_templates"] as Array)[0] as Dictionary)["power"] = 7,
	}
	for name in cases:
		var s: Dictionary = (stages as Dictionary).duplicate(true)
		var p: Dictionary = (pools as Dictionary).duplicate(true)
		(cases[name] as Callable).call(s, p)
		var idx = ContentIndex.from_dicts(roster, s, p)
		_check(not idx.validate().is_empty(), "validator catches: %s" % name)


# ---------------------------------------------------------------- 1. 剧情首通印记

func _test_story_marks() -> void:
	var svc = _service()
	_check(svc.egg_marks() == 0 and _eggs(svc).is_empty() and svc.data()["unlocked"] == ["bulbasaur", "charmander", "squirtle"], "new save: 0 marks, no eggs, 3 starters")
	var r1: Dictionary = _win(svc, "stage_01")
	_check(bool(r1["ok"]) and bool(r1["mark_gained"]) and int(r1["egg_marks"]) == 1 and (r1["egg"] as Dictionary).is_empty() and bool(r1["first_clear"]), "stage_01 first clear: +1 mark (%s)" % [r1])
	_check(svc.data()["unlocked"].size() == 3, "first clear no longer unlocks families directly")
	var shown: Array = svc.take_unshown_rewards()
	_check(shown.size() == 1 and str((shown[0] as Dictionary)["source_id"]) == "stage:stage_01:first_clear", "mark queued for the hub after the write (%s)" % [shown])
	var again: Dictionary = _win(svc, "stage_01")
	_check(bool(again["ok"]) and not bool(again["mark_gained"]) and svc.egg_marks() == 1, "same stage again: no mark")
	var loss: Dictionary = _win(svc, "stage_02", "B")
	_check(not bool(loss["ok"]) and str(loss["error"]) == "not_won" and svc.egg_marks() == 1, "loss: no mark")
	_check(str(svc.begin_stage("stage_05")["error"]) == "stage_locked", "locked stage cannot be started")
	var r2: Dictionary = _win(svc, "stage_02")
	_check(int(r2["egg_marks"]) == 2 and (r2["egg"] as Dictionary).is_empty(), "stage_02: 2/3")
	var r3: Dictionary = _win(svc, "stage_03")
	var egg: Dictionary = r3["egg"]
	_check(bool(r3["mark_gained"]) and int(r3["egg_marks"]) == 0 and not egg.is_empty() and _eggs(svc).size() == 1, "stage_03: third mark → exactly 1 egg, marks reset (%s)" % [r3])
	_check(not egg.has("family_id") and str(egg["tier"]) in ["common", "uncommon", "rare"] and int(egg["duration_sec"]) == content.egg_tier_hatch_sec(str(egg["tier"])), "egg result shows tier / time but never the family before hatching")
	_check(int(svc.data()["egg_awards_count"]) == 1 and _invariant(svc.data()), "awards count and invariant after the first egg")
	# 练习 / 好友 PvP / 房间重赛不经过进度结算：只有 settle / settle_coop 能发印记
	var practice = SoloSession.new(BattleConfig.load_default())
	practice.setup_practice(["bulbasaur", "charmander", "squirtle"])
	_check(not practice.is_stage(), "practice session is not a stage (cannot settle)")
	for sid in STORY_ORDER:
		if not svc.is_stage_cleared(sid):
			_check(bool(_win(svc, sid)["ok"]), "%s cleared" % sid)
	_check(_eggs(svc).size() == 4 and svc.egg_marks() == 2, "after all 14 stages: 4 eggs + 2/3 marks (%d eggs, %d marks)" % [_eggs(svc).size(), svc.egg_marks()])
	_check(_sources(svc).size() == 14 and _invariant(svc.data()), "14 story sources, invariant holds")
	var fams := {}
	for e in _eggs(svc):
		fams[str((e as Dictionary)["family_id"])] = true
	_check(fams.size() == 4, "4 eggs are 4 different families")
	# 刷新后旧 battle_id 无效、进度保留
	var fresh = _service(svc.store.backend)
	_check(fresh.egg_marks() == 2 and _eggs(fresh).size() == 4, "progress survives refresh")
	_check(fresh.next_challenge().get("kind", "") == "daily", "after the story, the next challenge is a daily one")


# ---------------------------------------------------------------- 2. 每日挑战

func _test_daily() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var svc = _service()
	_check(not svc.daily_unlocked() and svc.daily_challenges().is_empty(), "daily locked before stage_03")
	_check(str(svc.begin_stage("daily:2026-10-20:0")["error"]) == "daily_locked", "daily battle refused while locked")
	for sid in ["stage_01", "stage_02", "stage_03"]:
		_win(svc, sid)
	_check(svc.daily_unlocked() and _eggs(svc).size() == 1 and svc.egg_marks() == 0, "stage_03 opens dailies (1 egg, 0 marks)")
	var list: Array = svc.daily_challenges()
	_check(list.size() == 3, "3 daily challenges")
	var ids: Array = []
	var templates := {}
	for ch in list:
		var c: Dictionary = ch
		ids.append(str(c["id"]))
		templates[str(c["template_id"])] = true
		_check(Loc.has_key(str(c["name_key"])) and (c["team"] as Array).size() == 3 and int(c["power"]) >= 1 and not bool(c["claimed"]), "%s has name, enemy team, strength, unclaimed" % c["id"])
	_check(ids == ["daily:2026-10-20:0", "daily:2026-10-20:1", "daily:2026-10-20:2"] and templates.size() == 3, "ids daily:<UTC date>:<slot>, 3 distinct challenges (%s)" % [ids])
	_check(str((list[0] as Dictionary)["band"]) == "easy" and int((list[0] as Dictionary)["power"]) <= 2, "slot 0 is a starter-friendly challenge")
	_check(svc.daily_reset_unix() == _unix("2026-10-21T00:00:00Z") and svc.daily_date() == "2026-10-20", "UTC 00:00 reset")
	# 同一天、同一进度的两个玩家看到相同挑战（稳定种子）
	var other = _service()
	for sid in ["stage_01", "stage_02", "stage_03"]:
		_win(other, sid)
	_check(other.daily_challenges() == list, "same date + progress → same challenges for every player")
	# 全部章节通关后仍至少有一个初始三只可挑战的组合
	var cleared_all := {}
	for sid in STORY_ORDER:
		cleared_all[sid] = true
	for d in ["2026-10-20", "2026-11-01", "2027-02-28"]:
		var full: Array = DailyRules.challenges(content, d, cleared_all)
		var bands := {}
		for ch in full:
			bands[str((ch as Dictionary)["band"])] = true
		_check(full.size() == 3 and bands.has("easy") and bands.has("hard"), "%s: easy slot kept, harder slots unlock with chapters (%s)" % [d, bands.keys()])
	# 各首通一次恰得 1 蛋；同日重打不计
	var r0: Dictionary = _win(svc, ids[0])
	var r1: Dictionary = _win(svc, ids[1])
	_check(bool(r0["mark_gained"]) and int(r1["egg_marks"]) == 2, "two dailies: 2/3")
	var replay: Dictionary = _win(svc, ids[0])
	_check(bool(replay["ok"]) and not bool(replay["mark_gained"]) and svc.egg_marks() == 2, "same-day replay does not count")
	var r2: Dictionary = _win(svc, ids[2])
	_check(not (r2["egg"] as Dictionary).is_empty() and _eggs(svc).size() == 2 and svc.egg_marks() == 0, "third daily → exactly 1 egg")
	for ch in svc.daily_challenges():
		_check(bool((ch as Dictionary)["claimed"]), "%s shows claimed" % (ch as Dictionary)["id"])
	# 刷新 / 另一个标签（只读）都不会重发
	var reloaded = _service(svc.store.backend)
	_check(not bool(_win(reloaded, ids[1])["mark_gained"]) and reloaded.egg_marks() == 0 and _eggs(reloaded).size() == 2, "after refresh the same daily does not count again")
	# UTC 换日：新 ID；旧 ID 不能再开战
	now = _unix("2026-10-21T00:00:05Z")
	var next: Array = reloaded.daily_challenges()
	_check(str((next[0] as Dictionary)["id"]) == "daily:2026-10-21:0" and not bool((next[0] as Dictionary)["claimed"]), "UTC day change → new ids, unclaimed")
	_check(str(reloaded.begin_stage(ids[0])["error"]) == "daily_expired", "yesterday's challenge cannot be started")
	_check(bool(_win(reloaded, str((next[0] as Dictionary)["id"]))["mark_gained"]), "new day's challenge gives a mark")
	# 内容版本只影响挑战内容，不改 ID
	_check(DailyRules.seed_index("2026-10-20", 1, "v-a", 4) >= 0 and EggRules.daily_source("2026-10-20", 1) == "daily:2026-10-20:1", "reward id independent of content_version")
	now = _unix("2026-10-20T10:00:00Z")


# ---------------------------------------------------------------- 3. 抽蛋规则

func _doc(pid: String = "ab".repeat(16)) -> Dictionary:
	return {"player_id": pid, "unlocked": content.starter_families.duplicate(), "eggs": [], "claimed_egg_sources": [], "egg_marks": 0, "egg_awards_count": 0, "rare_drought": 0}


func _test_draw_rules() -> void:
	# 确定性：同一档同一序号结果唯一；重放不变
	var d1 := _doc()
	var a: Dictionary = EggRules.draw_egg(d1, content, "stage:stage_03:first_clear", "2026-10-20T00:00:00Z")
	var b: Dictionary = EggRules.draw_egg(d1, content, "stage:stage_03:first_clear", "2026-10-20T00:00:00Z")
	_check(a == b, "same player + index → same egg")
	var rng := EggRules.rng_for(str(d1["player_id"]), 0)
	var expect_u := float(rng.next_u32()) / 4294967296.0
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("%s:0" % d1["player_id"]).to_utf8_buffer())
	var digest := ctx.finish()
	var manual: int = (int(digest[0]) << 24) | (int(digest[1]) << 16) | (int(digest[2]) << 8) | int(digest[3])
	_check(is_equal_approx(expect_u, float(manual) / 4294967296.0), "RNG = SHA-256(player_id:egg_awards_count)")
	# 整个获取序列可复现：两份同 player_id 的模拟结果完全相同
	var seq_a := _simulate("cd".repeat(16), 60)
	var seq_b := _simulate("cd".repeat(16), 60)
	_check(seq_a == seq_b, "full egg sequence reproducible")
	# 模拟到全部拥有：41 条各得一次、保底从不超过 9 颗非稀有、之后发纪念蛋
	for pid in ["01".repeat(16), "fe".repeat(16), "7a".repeat(16)]:
		var eggs := _simulate(pid, 50)
		var fams := {}
		var dup := false
		var drought := 0
		var max_drought := 0
		var rare_seen := 0
		for e in eggs:
			var egg: Dictionary = e
			if bool(egg["commemorative"]):
				continue
			if fams.has(egg["family_id"]):
				dup = true
			fams[egg["family_id"]] = true
			if str(egg["tier"]) == "rare":
				rare_seen += 1
				drought = 0
			elif rare_seen < 5:
				drought += 1
				max_drought = maxi(max_drought, drought)
		_check(fams.size() == 41 and not dup, "%s: 41 families, no duplicates" % pid.substr(0, 4))
		_check(max_drought <= 9, "%s: never more than 9 non-rare eggs while rare lines remain (max %d)" % [pid.substr(0, 4), max_drought])
		var last: Dictionary = eggs[eggs.size() - 1]
		_check(bool(last["commemorative"]) and str(last["family_id"]) == "" and str(last["tier"]) == "commemorative" and int(last["duration_sec"]) == 3600, "%s: everything owned → keepsake egg" % pid.substr(0, 4))
	# 保底：第 10 颗必为稀有；稀有池已空时保底清零
	var p := _doc()
	p["rare_drought"] = 9
	var forced: Dictionary = EggRules.draw_egg(p, content, "daily:2026-10-20:0", "")
	_check(str((forced["egg"] as Dictionary)["tier"]) == "rare" and bool(forced["pity"]) and int(forced["drought_after"]) == 0, "10th egg after 9 non-rare is rare")
	var no_rare := _doc()
	no_rare["rare_drought"] = 9
	(no_rare["unlocked"] as Array).append_array(content.egg_tier_families("rare"))
	var nr: Dictionary = EggRules.draw_egg(no_rare, content, "daily:2026-10-20:0", "")
	_check(str((nr["egg"] as Dictionary)["tier"]) != "rare" and int(nr["drought_after"]) == 0, "rare pool empty → pity reset, other pools unaffected")
	_check(EggRules.pity_remaining(no_rare, content) == -1 and EggRules.pity_remaining(p, content) == 1, "pity countdown: 'at most N' / done")
	# 空池循环：常见空 → 稀有；稀有空 → 珍稀；珍稀空 → 常见
	var cases := [["common", "rare"], ["rare", "uncommon"], ["uncommon", "common"]]
	for c in cases:
		var empty_tier: String = c[0]
		var want: String = c[1]
		var found := false
		for seq in 400:
			var probe := _doc("%032x" % (seq + 1000))
			var u: float = EggRules.rng_for(str(probe["player_id"]), 0).next_unit()
			if EggRules._weighted_tier(content, u) != empty_tier:
				continue
			(probe["unlocked"] as Array).append_array(content.egg_tier_families(empty_tier))
			var drawn: Dictionary = EggRules.draw_egg(probe, content, "daily:2026-10-20:0", "")
			_check(str((drawn["egg"] as Dictionary)["tier"]) == want and not (probe["unlocked"] as Array).has(str((drawn["egg"] as Dictionary)["family_id"])), "drawn %s pool empty → %s (unowned family)" % [empty_tier, want])
			found = true
			break
		_check(found, "found a seed that draws %s" % empty_tier)
	# 拥有 = 已解锁 + 待孵化的蛋：不会抽到已有蛋的进化线
	var pend := _doc()
	for fam in content.egg_tier_families("common"):
		if fam != "krabby":
			(pend["unlocked"] as Array).append(fam)
	pend["eggs"] = [{"egg_id": "0".repeat(32), "family_id": "krabby", "commemorative": false}]
	var avail: Dictionary = EggRules.available_by_tier(pend, content)
	_check((avail["common"] as Array).is_empty(), "families inside unhatched eggs count as owned")
	# 获得序号由 award_source 递增（同一事务）
	var aw := _doc()
	for i in 3:
		EggRules.award_source(aw, "daily:2026-10-2%d:0" % i, content, "2026-10-20T00:00:00Z")
	_check(int(aw["egg_awards_count"]) == 1 and int(aw["egg_marks"]) == 0 and (aw["eggs"] as Array).size() == 1 and int(((aw["eggs"] as Array)[0] as Dictionary)["seq"]) == 0, "award_source: −3 marks, +1 egg, +1 count in one call")
	var dup_src: Dictionary = EggRules.award_source(aw, "daily:2026-10-20:0", content, "")
	_check(bool(dup_src["already"]) and (aw["claimed_egg_sources"] as Array).size() == 3, "same source never counts twice")


# 模拟连续获得 n 颗蛋（每颗立刻孵出解锁，模拟玩家把蛋都孵完）
func _simulate(pid: String, n: int) -> Array:
	var d := _doc(pid)
	var out: Array = []
	for i in n:
		var r: Dictionary = EggRules.draw_egg(d, content, "daily:2026-01-01:0", "2026-01-01T00:00:00Z")
		var egg: Dictionary = r["egg"]
		out.append(egg)
		d["egg_awards_count"] = int(d["egg_awards_count"]) + 1
		d["rare_drought"] = int(r["drought_after"])
		if not bool(egg["commemorative"]):
			(d["unlocked"] as Array).append(str(egg["family_id"]))
	return out


# ---------------------------------------------------------------- 4. 孵化与时间

# 直接在存档里放入指定稀有度的蛋（测试准备数据；仍走正常写入顺序与规范化）
func _give_eggs(svc, tiers: Array) -> Array:
	var ids: Array = []
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		for t in tiers:
			var seq: int = int(doc["egg_awards_count"])
			var fam := ""
			var tier: String = str(t)
			if tier != "commemorative":
				for f in content.egg_tier_families(tier):
					if not EggRules.owned_families(doc).has(str(f)):
						fam = str(f)
						break
			var egg := {"egg_id": EggRules.egg_id_for(str(doc["player_id"]), seq), "seq": seq, "source_reward_id": "daily:2026-01-%02d:0" % (seq % 28 + 1),
				"tier": tier, "family_id": fam, "commemorative": tier == "commemorative", "duration_sec": content.egg_tier_hatch_sec(tier),
				"awarded_at_utc": "2026-10-20T00:00:00Z", "started_at_utc": null, "ready_at_utc": null, "hatched_at_utc": null}
			(doc["eggs"] as Array).append(egg)
			doc["egg_awards_count"] = seq + 1
			ids.append(egg["egg_id"])
		return {})
	return ids


func _test_hatching_and_time() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	tick_ms = 0
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var ids := _give_eggs(svc, ["common", "uncommon", "rare"])
	for i in 3:
		var tier: String = ["common", "uncommon", "rare"][i]
		var hours: int = [1, 2, 4][i]
		var eid: String = ids[i]
		var st: Dictionary = svc.start_incubation(eid)
		_check(bool(st["ok"]), "%s egg placed in the incubator" % tier)
		var egg: Dictionary = EggRules.find_egg(svc.data(), eid)
		_check(str(egg["started_at_utc"]) == "2026-10-20T%02d:00:00Z" % (10 + [0, 1, 3][i]) or EggRules.unix_of(egg["ready_at_utc"]) - EggRules.unix_of(egg["started_at_utc"]) == hours * 3600, "%s: absolute ready time = start + %d h" % [tier, hours])
		_check(str(svc.start_incubation(eid)["error"]) == "egg_started", "%s: repeated tap does not restart the timer" % tier)
		var other := ""
		for j in 3:
			if j != i and not EggRules.is_started(EggRules.find_egg(svc.data(), ids[j])):
				other = ids[j]
		if other != "":
			_check(str(svc.start_incubation(other)["error"]) == "incubator_busy", "%s: only 1 incubator slot" % tier)
		_check(str(svc.hatch_egg(eid)["error"]) == "egg_not_ready", "%s: cannot hatch early" % tier)
		# 关闭页面（新服务实例 = 刷新 / 关闭标签后重开），离线时间流逝
		now += hours * 3600 - 60
		var mid = _service(mem)
		_check(int(mid.incubator()["remaining_sec"]) == 60 and not bool(mid.incubator()["ready"]), "%s: offline progress counts down (60 s left)" % tier)
		now += 61
		var back = _service(mem)
		var inc: Dictionary = back.incubator()
		_check(bool(inc["ready"]) and int(inc["remaining_sec"]) == 0 and not inc.has("family_id"), "%s: ready after %d h offline, family still hidden" % [tier, hours])
		var unlocked_before: int = (back.data()["unlocked"] as Array).size()
		var h: Dictionary = back.hatch_egg(eid)
		_check(bool(h["ok"]) and bool(h["newly_unlocked"]) and back.is_family_unlocked(str(h["family_id"])) and (back.data()["unlocked"] as Array).size() == unlocked_before + 1, "%s: hatch unlocks its family in the same write (%s)" % [tier, h])
		var rev: int = int(back.data()["revision"])
		var h2: Dictionary = back.hatch_egg(eid)
		_check(bool(h2["ok"]) and bool(h2["already"]) and int(back.data()["revision"]) == rev and (back.data()["unlocked"] as Array).size() == unlocked_before + 1, "%s: repeated hatch tap: no re-unlock, no write" % tier)
		svc = back
	# 回拨：已孵好的蛋不会变回未完成
	var rid: Array = _give_eggs(svc, ["common"])
	svc.start_incubation(str(rid[0]))
	now += 3600 + 5
	tick_ms += (3600 + 5) * 1000
	svc.poll(0.1)          # 写者：有蛋刚到时间 → 时间下限落盘
	_check(EggRules.unix_of(svc.data()["time_floor_utc"]) >= now - 1, "time floor persisted when an egg became ready")
	now -= 2 * 3600        # 设备时间回拨 2 小时
	var rolled = _service(mem)
	_check(bool(rolled.incubator()["ready"]), "clock rolled back: finished egg stays finished")
	_check(rolled.daily_date() == EggRules.utc_date(EggRules.unix_of(rolled.data()["time_floor_utc"])), "daily date never goes back with the clock")
	rolled.set_team(["bulbasaur", "squirtle", "charmander"])
	var kinds: Array = []
	for a in rolled.data()["time_anomalies"]:
		kinds.append(str((a as Dictionary)["kind"]))
	_check(kinds.has("rollback"), "rollback recorded as an anomaly (%s)" % [kinds])
	# 异常前跳：只记录，不删除蛋、不扣奖励
	var eggs_before: int = _eggs(rolled).size()
	var marks_before: int = rolled.egg_marks()
	rolled.now_floor()
	now += 3 * 86400       # 墙钟跳 3 天，单调时钟只走 1 秒
	tick_ms += 1000
	rolled.now_floor()
	rolled.record_seen(["pidgey"])
	kinds.clear()
	for a in rolled.data()["time_anomalies"]:
		kinds.append(str((a as Dictionary)["kind"]))
	_check(kinds.has("forward_jump") and _eggs(rolled).size() == eggs_before and rolled.egg_marks() == marks_before, "forward jump recorded, eggs / marks untouched")
	var h3: Dictionary = rolled.hatch_egg(str(rid[0]))
	_check(bool(h3["ok"]), "egg hatches after the jump")
	# 服务端部署 / 房间关闭：本地孵化不受影响（合作结算失败或房间结束都不碰蛋）
	var ids2: Array = _give_eggs(rolled, ["uncommon"])
	rolled.start_incubation(str(ids2[0]))
	var started_at: String = str(EggRules.find_egg(rolled.data(), str(ids2[0]))["started_at_utc"])
	rolled.settle_coop({"room_id": "r1", "stage_id": "stage_01", "battle_id": "closed-room-1", "winner_team": "B", "seat": "s0", "reason": "server_update", "finished_at_utc": EggRules.iso_utc(now), "eligible": true})
	var after_deploy = _service(mem)
	_check(str(EggRules.find_egg(after_deploy.data(), str(ids2[0]))["started_at_utc"]) == started_at and not after_deploy.incubator().is_empty(), "room closed / server redeploy: local incubation keeps its timer")


# 设备时间曾误设到未来、之后被改正：计时与每日换日不能冻结（回拨小于 1 天按单调时钟继续走；超过 1 天整体平移）
func _test_clock_correction() -> void:
	var start := now
	# 小回拨（2 小时）后继续运行：剩余时间随真实流逝减少
	var mem_a = Backends.MemoryBackend.new()
	var a = _service(mem_a)
	var ids_a: Array = _give_eggs(a, ["rare"])
	a.start_incubation(str(ids_a[0]))
	now += 600
	tick_ms += 600 * 1000
	a.poll(0.1)
	now -= 2 * 3600
	var a2 = _service(mem_a)
	var r0: int = int(a2.incubator()["remaining_sec"])
	now += 1800
	tick_ms += 1800 * 1000
	var r1: int = int(a2.incubator()["remaining_sec"])
	_check(r0 > 0 and r1 == r0 - 1800, "clock behind floor: incubation keeps counting down with real time (%d -> %d)" % [r0, r1])
	# 大回拨（设备曾快了 1 年）：重开时平移孵化计时，剩余时间不变、已到时间的蛋仍可孵化、每日按改正后的日期
	now = start + 10 * 86400
	var mem_b = Backends.MemoryBackend.new()
	var b = _service(mem_b)
	var ids_b: Array = _give_eggs(b, ["common"])
	now += 365 * 86400
	tick_ms += 1000
	b.start_incubation(str(ids_b[0]))
	now += 3600 + 5
	tick_ms += (3600 + 5) * 1000
	b.poll(0.1)
	_check(bool(b.incubator()["ready"]), "future clock: egg ready")
	now -= 365 * 86400
	var b2 = _service(mem_b)
	var floor_b: int = EggRules.unix_of(b2.data()["time_floor_utc"])
	_check(floor_b <= now + 1 and b2.daily_date() == EggRules.utc_date(now), "clock corrected by a year: floor and daily date follow the device clock (%s)" % b2.daily_date())
	_check(bool(b2.incubator()["ready"]) and bool(b2.hatch_egg(str(ids_b[0]))["ok"]), "clock corrected: finished egg stays ready and hatches")
	var ids_c: Array = _give_eggs(b2, ["uncommon"])
	b2.start_incubation(str(ids_c[0]))
	var rc0: int = int(b2.incubator()["remaining_sec"])
	now += 2 * 86400
	var b3 = _service(mem_b)
	_check(rc0 == 7200 and bool(b3.incubator()["ready"]), "after correction new eggs hatch on real time (%d s)" % rc0)
	var kinds: Array = []
	for an in b2.data()["time_anomalies"]:
		kinds.append(str((an as Dictionary)["kind"]))
	_check(kinds.has(EggRules.ANOMALY_REBASE), "clock correction recorded as an anomaly (%s)" % [kinds])
	# 未孵完的蛋：平移后剩余时间不变
	var mem_d = Backends.MemoryBackend.new()
	var d = _service(mem_d)
	var ids_d: Array = _give_eggs(d, ["rare"])
	now += 30 * 86400
	tick_ms += 1000
	d.start_incubation(str(ids_d[0]))
	now += 3600
	tick_ms += 3600 * 1000
	d.poll(0.1)
	var rd0: int = int(d.incubator()["remaining_sec"])
	d.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["time_floor_utc"] = EggRules.iso_utc(now)
		return {})
	now -= 30 * 86400
	var d2 = _service(mem_d)
	_check(rd0 == 3 * 3600 and int(d2.incubator()["remaining_sec"]) == rd0, "clock corrected: unfinished egg keeps its remaining time (%d -> %d)" % [rd0, int(d2.incubator()["remaining_sec"])])
	# 平移幂等：旧备份 / 另一页把下限又带回未来，再平移一次也不会动已平移过的蛋
	var stale_floor: int = now + 30 * 86400
	d2.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["time_floor_utc"] = EggRules.iso_utc(stale_floor)
		return {})
	var d3 = _service(mem_d)
	_check(int(d3.incubator()["remaining_sec"]) == rd0 and not bool(d3.incubator()["ready"]), "second rebase with a stale future floor does not shift the egg again (%d)" % int(d3.incubator()["remaining_sec"]))
	_check(EggRules.unix_of(d3.data()["time_floor_utc"]) <= now + 1, "stale future floor reset to the device clock")
	now = start + 400 * 86400


func _test_export_import_and_bag() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	for sid in ["stage_01", "stage_02", "stage_03", "stage_04"]:
		_win(svc, sid)
	var ids: Array = _give_eggs(svc, ["common", "common", "uncommon", "uncommon", "rare", "common", "common", "uncommon", "common", "common", "uncommon"])
	_check(EggRules.queued(svc.data()).size() == 12, "12 eggs waiting")
	var bag: Dictionary = svc.bag()
	_check((bag["visible"] as Array).size() == 9 and int(bag["hidden"]) == 3, "bag shows 9 eggs, keeps 3 in the queue")
	svc.start_incubation(str(ids[0]))
	bag = svc.bag()
	_check((bag["visible"] as Array).size() == 9 and int(bag["hidden"]) == 2, "next egg appears when one moves to the incubator")
	var reload = _service(mem)
	_check(_eggs(reload).size() == 12, "more than 9 eggs fully kept after reload")
	# 合作凭据与额外字段不进存档 / 导出
	svc.remember_coop_claim({"room_id": "room1", "stage_id": "stage_05", "seat": "s0", "claim_token": "c".repeat(64), "session_token": "SESSIONSECRET", "resume_ticket": "RESUMESECRET"})
	var ex: Dictionary = svc.export_text()
	_check(bool(ex["ok"]), "export ok")
	var text: String = str(ex["text"])
	_check(text.contains("egg_marks") and text.contains("claimed_egg_sources") and text.contains(str(ids[0])) and text.contains("started_at_utc"), "export carries eggs, timers and reward sources")
	_check(not text.contains("c".repeat(64)) and not text.contains("SESSIONSECRET") and not text.contains("RESUMESECRET"), "export has no claim token / session token / resume ticket")
	for k in mem.data:
		_check(not str(mem.data[k]).contains("SESSIONSECRET") and not str(mem.data[k]).contains("RESUMESECRET"), "storage key %s holds no room token" % k)
	var started: String = str(EggRules.find_egg(svc.data(), str(ids[0]))["started_at_utc"])
	now += 1800
	var dst = _service()
	var pv: Dictionary = dst.preview_import(text)
	_check(bool(pv["ok"]) and int((pv["summary"] as Dictionary)["eggs"]) == 12, "import preview shows eggs (%s)" % [pv.get("summary", {})])
	_check(bool(dst.confirm_import()["ok"]), "import confirmed")
	_check(str(EggRules.find_egg(dst.data(), str(ids[0]))["started_at_utc"]) == started and int(dst.incubator()["remaining_sec"]) == 1800, "import keeps the absolute timer (30 min left, not reset)")
	_check(dst.data()["claimed_egg_sources"] == svc.data()["claimed_egg_sources"] and dst.egg_marks() == svc.egg_marks() and int(dst.data()["egg_awards_count"]) == int(svc.data()["egg_awards_count"]), "import keeps sources, marks and award count")
	_check((dst.data()["pending_coop_results"] as Array).is_empty(), "imported save has no coop claim tokens")
	# 本机未领取的合作凭据在导入后保留（属于本机席位，不随存档覆盖）
	var keep_tok := "d".repeat(64)
	dst.remember_coop_claim({"room_id": "room9", "stage_id": "stage_05", "seat": "s0", "claim_token": keep_tok})
	_check(bool(dst.preview_import(text)["ok"]) and bool(dst.confirm_import()["ok"]), "second import confirmed")
	var kept := false
	for c in dst.pending_coop_claims():
		if str((c as Dictionary).get("claim_token", "")) == keep_tok:
			kept = true
	_check(kept, "import keeps this device's pending coop claim")
	# 导入后同一源仍不能重复计
	var dup: Dictionary = _win(dst, "stage_02")
	_check(not bool(dup["mark_gained"]), "imported first clears are not counted again")


# ---------------------------------------------------------------- 5. 老档升级

func _v1_doc() -> Dictionary:
	return {
		"format": "creature-arena-save", "schema_version": 1, "player_id": "12".repeat(16), "lineage": "34".repeat(16), "write_id": "56".repeat(16),
		"revision": 7, "updated_at": "2026-10-19T08:00:00Z",
		"unlocked": ["bulbasaur", "squirtle", "pikachu", "caterpie", "weedle", "venonat", "rattata", "spearow", "pidgey"],
		"seen": ["caterpie", "metapod", "rattata", "onix"],
		"stage_clears": {"stage_01": {"first_clear_at": "2026-10-18T01:00:00Z"}, "stage_02": {"first_clear_at": "2026-10-18T02:00:00Z"}},
		"claimed_rewards": ["stage:stage_01:first_clear", "stage:stage_02:first_clear"],
		"settled_battles": ["b1", "b2"], "unannounced_rewards": ["stage:stage_02:first_clear"],
		"team": ["caterpie", "pikachu", "squirtle"], "settings": {"language": "zh_CN"},
	}


func _test_legacy_upgrade() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var v1 := JSON.stringify(_v1_doc())
	mem.data[SaveStore.MAIN_KEY] = v1
	mem.data[SaveStore.BACKUP_KEY] = v1
	var svc = _service(mem)
	var d: Dictionary = svc.data()
	_check(int(d["schema_version"]) == 2 and str(JSON.parse_string(str(mem.data[SaveStore.MAIN_KEY]))["schema_version"]) in ["2", "2.0"], "v1 save migrated and rewritten as v2")
	var keep_ok := true
	for fam in _v1_doc()["unlocked"]:
		if not (d["unlocked"] as Array).has(fam):
			keep_ok = false
	_check(keep_ok and (d["unlocked"] as Array).has("pikachu") and (d["unlocked"] as Array).has("charmander"), "all old unlocks kept (incl. old starter Pikachu), new starter added (%s)" % [d["unlocked"]])
	_check(d["team"] == ["caterpie", "pikachu", "squirtle"] and (d["stage_clears"] as Dictionary).size() == 2 and (d["seen"] as Array).has("onix") and str(d["player_id"]) == "12".repeat(16), "team, first clears, seen and player id kept")
	_check(int(d["egg_marks"]) == 0 and (d["eggs"] as Array).is_empty() and (d["claimed_egg_sources"] as Array).is_empty() and str(d["time_floor_utc"]) == "2026-10-19T08:00:00Z", "no marks granted for old clears; time floor = last save")
	_check((d["unannounced_rewards"] as Array).is_empty() and svc.take_unshown_rewards().is_empty(), "old unannounced unlock rewards dropped")
	_check(svc.pending_tips() == ["egg_rules"], "first load explains the rule change")
	_check(not bool(_win(svc, "stage_01")["mark_gained"]) and not bool(_win(svc, "stage_02")["mark_gained"]), "old first clears never give marks")
	_check(bool(_win(svc, "stage_03")["mark_gained"]) and svc.egg_marks() == 1, "next new stage gives the first mark")
	_check(bool(svc.ack_tip("egg_rules")["ok"]) and _service(mem).pending_tips().is_empty(), "rule-change tip shown once")
	_check(svc.unlock_source("pikachu") == "egg" and svc.unlock_source("charmander") == "starter" and svc.family_tier("pikachu") == "uncommon", "Pikachu now comes from eggs (old unlock kept)")
	# v1 导出的文件仍可导入
	var payload := JSON.stringify(_v1_doc())
	var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": 1, "exported_at": "2026-10-19T08:00:00Z", "checksum": SaveStore.sha256_hex(payload), "payload": payload}
	var dst = _service()
	_check(bool(dst.preview_import(JSON.stringify(env))["ok"]) and bool(dst.confirm_import()["ok"]) and (dst.data()["unlocked"] as Array).has("pikachu") and dst.egg_marks() == 0, "v1 export imports into v2")
	# 新档不提示规则变化
	_check(_service().pending_tips().is_empty(), "new save: no rule-change tip")


# ---------------------------------------------------------------- 合作

func _coop(stage_id: String, battle_id: String, extra: Dictionary = {}) -> Dictionary:
	var r := {"room_id": "room-1", "stage_id": stage_id, "battle_id": battle_id, "winner_team": "A", "seat": "s0", "reason": "knockout", "rewardable": true, "finished_at_utc": EggRules.iso_utc(now), "eligible": true}
	r.merge(extra, true)
	return r


func _test_coop() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem_a = Backends.MemoryBackend.new()
	var mem_b = Backends.MemoryBackend.new()
	var a = _service(mem_a)
	var b = _service(mem_b)
	for sid in ["stage_01", "stage_02"]:
		_win(a, sid)
		_win(b, sid)
	_check(bool(a.coop_eligible("stage_03")["ok"]) and bool(a.coop_eligible("stage_03")["first_clear"]), "coop_eligible: stage_03 ok for A")
	_check(str(a.coop_eligible("stage_05")["reason"]) == "stage_locked" and str(a.coop_eligible("nope")["reason"]) == "unknown_stage", "coop_eligible: locked / unknown stage")
	# 两人各自结算：各得自己的印记 / 蛋
	var ra: Dictionary = a.settle_coop(_coop("stage_03", "coop-1", {"seat": "s0"}))
	var rb: Dictionary = b.settle_coop(_coop("stage_03", "coop-1", {"seat": "s1"}))
	_check(bool(ra["ok"]) and bool(ra["mark_gained"]) and not (ra["egg"] as Dictionary).is_empty() and bool(rb["mark_gained"]) and not (rb["egg"] as Dictionary).is_empty(), "both coop players settle separately (each gets their own egg)")
	_check(a.is_stage_cleared("stage_03") and b.is_stage_cleared("stage_03") and (ra["rewards"] as Array).size() == 1, "coop win records each player's first clear")
	var rev: int = int(a.data()["revision"])
	var again: Dictionary = a.settle_coop(_coop("stage_03", "coop-1"))
	_check(bool(again["ok"]) and bool(again["already_settled"]) and not bool(again["mark_gained"]) and int(a.data()["revision"]) == rev and _eggs(a).size() == 1, "same battle_id again (reconnect): written once")
	# 单人先打、再合作同关：不重复
	_win(a, "stage_04")
	var marks: int = a.egg_marks()
	var ca: Dictionary = a.settle_coop(_coop("stage_04", "coop-2"))
	_check(bool(ca["ok"]) and not bool(ca["mark_gained"]) and a.egg_marks() == marks, "solo then coop same stage: no second mark")
	# 合作先打、再单人同关：不重复
	var cb: Dictionary = b.settle_coop(_coop("stage_04", "coop-2", {"seat": "s1"}))
	var sb: Dictionary = _win(b, "stage_04")
	_check(bool(cb["mark_gained"]) and bool(sb["ok"]) and not bool(sb["mark_gained"]), "coop then solo same stage: no second mark")
	# 不发奖的结果
	var lost: Dictionary = a.settle_coop(_coop("stage_05", "coop-3", {"winner_team": "B"}))
	_check(bool(lost["ok"]) and str(lost["reason"]) == "not_won" and not bool(lost["mark_gained"]) and not a.is_stage_cleared("stage_05"), "coop loss: no reward")
	var forfeit: Dictionary = a.settle_coop(_coop("stage_05", "coop-4", {"forfeited": true}))
	_check(not bool(forfeit["mark_gained"]) and str(forfeit["reason"]) == "not_won", "disconnect forfeit: no reward")
	# 服务端 v4 真实形态：A 队赢，但本席位断线 / 队友判负 / 离开，rewardable=false
	for why in ["disconnected", "teammate_forfeit", "left"]:
		var dc: Dictionary = a.settle_coop(_coop("stage_05", "coop-dc-" + why, {"reason": why, "rewardable": false}))
		_check(bool(dc["ok"]) and not bool(dc["mark_gained"]) and not a.is_stage_cleared("stage_05"), "A wins but seat %s: no reward" % why)
	var unrew: Dictionary = a.settle_coop(_coop("stage_05", "coop-unrew", {"rewardable": false}))
	_check(not bool(unrew["mark_gained"]) and not a.is_stage_cleared("stage_05"), "server rewardable=false: no reward")
	var inel: Dictionary = a.settle_coop(_coop("stage_05", "coop-5", {"eligible": false, "rewardable": false}))
	_check(not bool(inel["mark_gained"]) and str(inel["reason"]) == "not_eligible", "server eligible=false: no reward")
	var locked: Dictionary = a.settle_coop(_coop("stage_09", "coop-6"))
	_check(bool(locked["ok"]) and not bool(locked["mark_gained"]) and str(locked["reason"]) == "stage_locked" and not a.is_stage_cleared("stage_09"), "local prerequisites re-checked: no reward")
	var bad: Dictionary = a.settle_coop({"stage_id": "stage_05"})
	_check(not bool(bad["ok"]) and str(bad["error"]) == "bad_request", "malformed result rejected")
	# 领取凭据：开战保存 → 结算后标记 → ack 后删除
	var token := "t0Ken_".repeat(8)
	_check(bool(a.remember_coop_claim({"room_id": "room-2", "stage_id": "stage_05", "seat": "s0", "claim_token": token})["ok"]), "claim token remembered at battle start")
	var pend: Array = a.pending_coop_claims()
	_check(pend.size() == 1 and str((pend[0] as Dictionary)["claim_token"]) == token and not bool((pend[0] as Dictionary)["settled"]), "pending claim listed for startup recovery")
	var rel = _service(mem_a)
	_check(rel.pending_coop_claims().size() == 1, "pending claim survives refresh")
	var w: Dictionary = rel.settle_coop(_coop("stage_05", "coop-7", {"claim_token": token}))
	_check(bool(w["mark_gained"]) and bool((rel.pending_coop_claims()[0] as Dictionary)["settled"]), "settled claim kept until ack")
	_check(bool(rel.ack_coop_claim(token)["ok"]) and rel.pending_coop_claims().is_empty(), "ack removes the claim")
	# 写入失败：不发奖、凭据保留、重试只发一次
	var tok2 := "Z".repeat(43)
	rel.remember_coop_claim({"room_id": "room-3", "stage_id": "stage_06", "seat": "s0", "claim_token": tok2})
	var marks2: int = rel.egg_marks()
	mem_a.fail_writes = "quota_exceeded"
	var fail: Dictionary = rel.settle_coop(_coop("stage_06", "coop-8", {"claim_token": tok2}))
	_check(not bool(fail["ok"]) and bool(fail["retryable"]) and rel.egg_marks() == marks2 and not rel.is_stage_cleared("stage_06") and not bool((rel.pending_coop_claims()[0] as Dictionary)["settled"]), "coop write failure: nothing shown, claim kept")
	mem_a.fail_writes = ""
	var ok2: Dictionary = rel.settle_coop(_coop("stage_06", "coop-8", {"claim_token": tok2}))
	var ok3: Dictionary = rel.settle_coop(_coop("stage_06", "coop-8", {"claim_token": tok2}))
	_check(bool(ok2["mark_gained"]) and bool(ok3["already_settled"]) and not bool(ok3["mark_gained"]), "retry after failure grants once")
	# 每日挑战的合作入口：与单人同一源
	var daily_id: String = str((rel.daily_challenges()[0] as Dictionary)["id"])
	var cd: Dictionary = rel.settle_coop(_coop(daily_id, "coop-9"))
	var sd: Dictionary = _win(rel, daily_id)
	_check(bool(cd["mark_gained"]) and not bool(sd["mark_gained"]), "daily: coop then solo same challenge counts once")
	var stale: Dictionary = rel.settle_coop(_coop("daily:2026-10-10:1", "coop-10"))
	_check(bool(stale["ok"]) and not bool(stale["mark_gained"]) and str(stale["reason"]) == "daily_expired", "coop daily result from another day not counted")
	_check(_invariant(rel.data()) and _invariant(b.data()), "invariant holds after coop")
	# 非写者标签：资格查询如实返回
	var browser := FakeLocks.new()
	var w1 = _service(Backends.MemoryBackend.new(), FakeLock.new(browser, "w1"))
	var w2 = _service(w1.store.backend, FakeLock.new(browser, "w2"))
	_check(bool(w1.coop_eligible("stage_01")["ok"]) and str(w2.coop_eligible("stage_01")["reason"]) == "other_tab_active", "read-only tab reports other_tab_active")


# ---------------------------------------------------------------- 多标签

func _test_multitab() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	# Web Locks 单写者：非写者不能开战 / 孵化，不碰存储
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	var a = _service(mem, FakeLock.new(browser, "a"))
	var b = _service(mem, FakeLock.new(browser, "b"))
	for sid in ["stage_01", "stage_02", "stage_03"]:
		_win(a, sid)
	var eid: String = str((_eggs(a)[0] as Dictionary)["egg_id"])
	mem.ops.clear()
	_check(str(b.start_incubation(eid)["error"]) == "other_tab_active" and str(b.begin_stage("stage_04")["error"]) == "other_tab_active", "read-only tab cannot incubate or battle")
	var writes := 0
	for op in mem.ops:
		if str((op as Array)[0]) == "write":
			writes += 1
	_check(writes == 0, "read-only tab wrote nothing")
	_check(bool(a.start_incubation(eid)["ok"]), "writer tab incubates")
	browser.close("a")
	b.poll(0.1)
	_check(b.is_writer() and _eggs(b).size() == 1 and EggRules.is_started(EggRules.find_egg(b.data(), eid)), "after the writer closes, the other tab takes over with the latest eggs")
	# 无锁兜底（两个写者）：印记不相加、蛋不取并集，未领取的源重放；已开始的孵化不被旧标签覆盖
	var shared = Backends.MemoryBackend.new()
	var s1 = SaveStore.new(shared, content, _clock, _next_id)
	s1.exclusive_writer = false
	s1.load_save()
	var s2 = SaveStore.new(shared, content, _clock, _next_id)
	s2.exclusive_writer = false
	s2.load_save()
	for src in ["daily:2026-10-01:0", "daily:2026-10-01:1"]:
		s1.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_source(doc, src, content, "2026-10-01T00:00:00Z")
			return {})
	var stale: Dictionary = s2.transact(func(doc: Dictionary) -> Dictionary:
		EggRules.award_source(doc, "daily:2026-10-01:2", content, "2026-10-01T00:00:00Z")
		return {})
	_check(bool(stale["ok"]) and bool(stale["merged"]), "stale tab write merges")
	_check((s2.data["claimed_egg_sources"] as Array).size() == 3 and int(s2.data["egg_marks"]) == 0 and (s2.data["eggs"] as Array).size() == 1 and _invariant(s2.data), "merge replays the unclaimed source: 3 sources → 1 egg, 0 marks (not 2 + 1)")
	var replayed_egg: Dictionary = (s2.data["eggs"] as Array)[0]
	var expect: Dictionary = EggRules.draw_egg({"player_id": s2.data["player_id"], "unlocked": content.starter_families.duplicate(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, content, "daily:2026-10-01:2", "")
	_check(str(replayed_egg["family_id"]) == str((expect["egg"] as Dictionary)["family_id"]) and int(replayed_egg["seq"]) == 0, "replayed draw uses the current egg index")
	# s1（旧状态）开始孵化 → s2（旧状态）随后写别的东西：已开始的孵化不被覆盖
	var egg_id: String = str(replayed_egg["egg_id"])
	s1.transact(func(doc: Dictionary) -> Dictionary:
		return EggRules.start_incubation(doc, egg_id, now))
	var s2w: Dictionary = s2.transact(func(doc: Dictionary) -> Dictionary:
		(doc["seen"] as Array).append("pidgey")
		return {})
	var final = SaveStore.new(shared, content, _clock, _next_id)
	final.load_save()
	_check(bool(s2w["ok"]) and EggRules.is_started(EggRules.find_egg(final.data, egg_id)) and (final.data["seen"] as Array).has("pidgey"), "started incubation survives a stale tab's write")
	# 两个旧标签各自凑满第三枚印记：结果仍满足不变量，没有重复的源或蛋
	var t1 = SaveStore.new(shared, content, _clock, _next_id)
	t1.exclusive_writer = false
	t1.load_save()
	var t2 = SaveStore.new(shared, content, _clock, _next_id)
	t2.exclusive_writer = false
	t2.load_save()
	for src in ["daily:2026-10-02:0", "daily:2026-10-02:1", "daily:2026-10-02:2"]:
		t1.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_source(doc, src, content, "")
			return {})
	for src in ["daily:2026-10-03:0", "daily:2026-10-03:1", "daily:2026-10-03:2"]:
		t2.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_source(doc, src, content, "")
			return {})
	var fin = SaveStore.new(shared, content, _clock, _next_id)
	fin.load_save()
	var egg_ids := {}
	for e in fin.data["eggs"]:
		egg_ids[str((e as Dictionary)["egg_id"])] = true
	_check((fin.data["claimed_egg_sources"] as Array).size() == 9 and (fin.data["eggs"] as Array).size() == 3 and egg_ids.size() == 3 and _invariant(fin.data), "two stale tabs: 9 sources → 3 distinct eggs (%d eggs)" % (fin.data["eggs"] as Array).size())


# ---------------------------------------------------------------- 存储失败不给假成功

func _test_storage_failures() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	_win(svc, "stage_01")
	_win(svc, "stage_02")
	svc.take_unshown_rewards()
	for fault in [["quota", "fail_writes", "quota_exceeded"], ["backup", "fail_keys", {SaveStore.BACKUP_KEY: "write_failed"}], ["silent drop", "silent_drop_keys", {SaveStore.MAIN_KEY: true}]]:
		mem.set(str(fault[1]), fault[2])
		var r: Dictionary = _win(svc, "stage_03")
		_check(not bool(r["ok"]) and (r["egg"] as Dictionary).is_empty() and svc.egg_marks() == 2 and _eggs(svc).is_empty() and not svc.is_stage_cleared("stage_03"), "%s: third mark not shown, no egg in memory (%s)" % [fault[0], r])
		_check(svc.take_unshown_rewards().is_empty() and svc.has_unsettled(), "%s: nothing to show, retry offered" % fault[0])
		mem.fail_writes = ""
		mem.fail_keys = {}
		mem.silent_drop_keys = {}
		var reload = _service(mem)
		_check(_eggs(reload).is_empty() and reload.egg_marks() == 2, "%s: storage holds no phantom egg" % fault[0])
	var retry: Array = svc.retry_unsettled()
	var with_egg := 0
	var all_ok := true
	for rr in retry:
		all_ok = all_ok and bool((rr as Dictionary)["ok"])
		if not ((rr as Dictionary)["egg"] as Dictionary).is_empty():
			with_egg += 1
	_check(retry.size() == 3 and all_ok and with_egg == 1 and _eggs(svc).size() == 1, "retrying the 3 failed wins grants exactly 1 egg")
	_check(svc.retry_unsettled().is_empty() and _eggs(svc).size() == 1 and _invariant(svc.data()), "no second egg on further retries")
	var eid: String = str((_eggs(svc)[0] as Dictionary)["egg_id"])
	mem.fail_writes = "write_failed"
	_check(not bool(svc.start_incubation(eid)["ok"]) and svc.incubator().is_empty(), "incubation not started when the write fails")
	mem.fail_writes = ""
	svc.start_incubation(eid)
	now += 4 * 3600 + 10
	mem.fail_writes = "quota_exceeded"
	var unlocked: int = (svc.data()["unlocked"] as Array).size()
	var h: Dictionary = svc.hatch_egg(eid)
	_check(not bool(h["ok"]) and bool(h["retryable"]) and (svc.data()["unlocked"] as Array).size() == unlocked and not EggRules.is_hatched(EggRules.find_egg(svc.data(), eid)), "hatch write failure: nothing unlocked, egg not hatched")
	mem.fail_writes = ""
	var h2: Dictionary = svc.hatch_egg(eid)
	_check(bool(h2["ok"]) and (svc.data()["unlocked"] as Array).size() == unlocked + 1, "hatch retry unlocks once")
	# 读回校验失败
	mem.tamper_reads = func(key: String, text: String) -> String: return text.replace("\"egg_marks\":", "\"egg_marks\" :") if key == SaveStore.MAIN_KEY else text
	var marks_before: int = svc.egg_marks()
	var v: Dictionary = _win(svc, "stage_04")
	_check(not bool(v["ok"]) and svc.egg_marks() == marks_before, "read-back mismatch: not reported as saved")
	mem.tamper_reads = Callable()


# ---------------------------------------------------------------- 结算横幅（solo_session）

func _test_session_banners() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var svc = _service()
	var solo = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted: return OutcomeSim.new())
	svc.accepted_sim_scripts.append(OutcomeSim)
	for i in 3:
		var sid: String = STORY_ORDER[i]
		solo.setup_stage(svc, sid)
		solo.start()
		var sim: OutcomeSim = solo.sim
		sim.is_over = true
		solo._on_battle_ended({"type": "battle_ended", "winner_team": "A", "winner": "player"})
		var banner: String = solo.get_banner()
		if i < 2:
			_check(banner == Loc.t("progress.battle.mark", {"marks": i + 1, "left": 2 - i}), "banner after %s: '%s'" % [sid, banner])
		else:
			var egg: Dictionary = solo.last_outcome["egg"]
			_check(not egg.is_empty() and banner.contains(Loc.t("progress.egg.tier." + str(egg["tier"]))) and banner.contains(Loc.t("progress.egg.stars." + str(egg["tier"]))), "egg banner shows tier text + stars + time: '%s'" % banner)
			Loc.set_locale("zh_CN")
			_check(solo.get_banner().contains("孵化需"), "egg banner re-localizes: '%s'" % solo.get_banner())
			Loc.set_locale("en")
	solo.setup_stage(svc, "stage_01")
	solo.start()
	(solo.sim as OutcomeSim).is_over = true
	solo._on_battle_ended({"type": "battle_ended", "winner_team": "A", "winner": "player"})
	_check(solo.get_banner() == Loc.t("progress.battle.replay_cleared"), "replay banner says it already counted")
	# 每日挑战会话：开场地形与横幅
	var daily: Dictionary = svc.daily_challenges()[0]
	solo.setup_stage(svc, str(daily["id"]))
	solo.start()
	_check(solo.opponent_team == daily["team"] and solo.opening_terrain == str(daily["terrain"]), "daily session uses the template team and terrain")
	(solo.sim as OutcomeSim).is_over = true
	solo._on_battle_ended({"type": "battle_ended", "winner_team": "A", "winner": "player"})
	_check(solo.get_banner() == Loc.t("progress.battle.daily_mark", {"marks": 1, "left": 2}), "daily banner: '%s'" % solo.get_banner())
	solo.dispose()
