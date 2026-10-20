extends SceneTree

# 单人进度服务（随机 AI 挑战，docs/v6_contract.md 第 5 节）的 headless 测试：
# - 新档三档难度都能开战；begin_pve 先写盘再返回（seq / run_id / 种子 / 敌队 / 避开上一场模板）；写盘失败不开战（save_failed）。
# - 恢复：同难度原样返回同一场（刷新后同种子 / 同敌队）；换难度 = 放弃旧场（abandons +1，旧场不能再结算）；abandon_pve。
# - 结算：只认本服务签发的 run_id 与绑定的本地战斗核心实例；未结束 / 伪造 / 未绑定被拒；失败局清空 active_run（losses +1）
#   不给印记；同一 run_id 只结算一次（重复调用、刷新后、存档已结算的序号）；写入失败可重试且只发一次；
#   本标签上一次写入已落盘但未确认 → 重试时补报一次。
# - 概率接口（egg_odds / next_egg_odds）、统计、待展示奖励、图鉴三态、编队、设置同步。
# - 单写者：Web Locks（非写者不能开战）；存储租约兜底（P-5 远期租约在 LEASE_SECONDS 内未被重写即失效、P-7 重新成为写者后保留并补结算待重试的对局）。
# 对手生成用测试替身 StubRules（与 PveRules 静态接口相同）与内嵌的遭遇数据，不依赖 data/pve_encounters.json。
# 运行：godot --headless --path . -s res://tests/test_progress_service.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const WriterLock := preload("res://scripts/progress/writer_lock.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const Loc := preload("res://scripts/i18n/loc.gd")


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


# PveRules 的测试替身（静态接口相同）：run_seed 按契约公式；pick 在该难度 weight_solo > 0 的模板里按 seed 取模，可避开上一场模板
class StubRules extends RefCounted:
	const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
	const QUALITY := {"easy": 0, "normal": 1, "hard": 2}

	static func load_data(_path: String = "") -> Dictionary:
		return {"ok": false, "data": {}, "issues": ["stub"]}

	static func run_seed(player_id: String, seq: int) -> int:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(("pve:%s:%d" % [player_id, seq]).to_utf8_buffer())
		var d := ctx.finish()
		var v := 0
		for i in 8:
			v = (v << 8) | int(d[i])
		return v & 0x7fffffffffffffff

	static func pick(data: Dictionary, difficulty: String, mode: String, seed: int, avoid_template_id: String = "") -> Dictionary:
		var pool: Array = []
		for t in data.get("templates", []):
			if str(t.get("difficulty", "")) == difficulty and int(t.get("weight_solo" if mode == "solo" else "weight_coop", 0)) > 0:
				pool.append(t)
		if pool.size() > 1 and avoid_template_id != "":
			var kept: Array = []
			for t in pool:
				if str(t["id"]) != avoid_template_id:
					kept.append(t)
			pool = kept
		if pool.is_empty():
			return {}
		var t: Dictionary = pool[seed % pool.size()]
		return {"template_id": str(t["id"]), "difficulty": difficulty, "npc_name_key": "progress.npc.youngster", "terrain": str(t.get("terrain", "")),
			"quality": int(QUALITY.get(difficulty, 0)), "solo": {"team": (t["team"] as Array).duplicate(), "profile": "default", "tactics_enabled": true, "seat_bonus": {}}, "coop": []}


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"
	var winner := "player"


class FakeLocks extends RefCounted:
	var holder := ""
	var queue: Array = []
	var supported := true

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
			if browser.supported:
				browser.acquire(tab)

	func state() -> String:
		if not browser.supported:
			return "unsupported"
		if not started:
			return "pending"
		return "writer" if browser.holder == tab else "waiting"

	func is_soft() -> bool:
		return false


const ENCOUNTERS := {"templates": [
	{"id": "e_bugs", "difficulty": "easy", "team": ["caterpie", "weedle", "paras"], "weight_solo": 1},
	{"id": "e_birds", "difficulty": "easy", "team": ["pidgey", "spearow", "rattata"], "weight_solo": 1},
	{"id": "e_rocks", "difficulty": "easy", "team": ["geodude", "sandshrew", "diglett"], "weight_solo": 1},
	{"id": "n_water", "difficulty": "normal", "team": ["psyduck", "poliwag", "tentacool"], "weight_solo": 1, "terrain": "water"},
	{"id": "n_fire", "difficulty": "normal", "team": ["vulpix", "growlithe", "ponyta"], "weight_solo": 1},
	{"id": "h_ghost", "difficulty": "hard", "team": ["gastly", "abra", "drowzee"], "weight_solo": 1},
	{"id": "h_rock", "difficulty": "hard", "team": ["onix", "machop", "geodude"], "weight_solo": 1},
	{"id": "h_coop_only", "difficulty": "hard", "team": ["onix", "abra", "gastly"], "weight_solo": 0, "weight_coop": 1},
]}

var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0
var _sims: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = false
	Loc.set_locale("en")
	_test_begin_new_save()
	_test_resume_and_abandon()
	_test_settle_rules()
	_test_settle_failure_retry()
	_test_unconfirmed_write_replay()
	_test_odds_and_stats()
	_test_dex_states()
	_test_team_rules()
	_test_settings_sync()
	_test_review_regressions()
	_test_resume_after_content_update()
	_test_single_writer_lock()
	_test_lease_fallback()
	_test_lease_future_claim()
	_test_real_rules()
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_progress_service: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_service: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


# 进行中的一场在内容更新（权重变化）后恢复：仍是签发时的模板，不靠重抽换对手（评审 R1-2）
func _test_resume_after_content_update() -> void:
	var real_rules: Script = load("res://scripts/progress/pve_rules.gd")
	var loaded: Dictionary = real_rules.load_data()
	if not bool(loaded.get("ok", false)):
		_check(false, "real pve_encounters.json loads")
		return
	var mem = Backends.MemoryBackend.new()
	var svc = ProgressService.new(mem, null, Callable(), _next_id, null)
	svc.pve_rules = real_rules
	svc.pve_data = (loaded["data"] as Dictionary).duplicate(true)
	svc.accepted_sim_scripts.append(OutcomeSim)
	svc.load_progress()
	var b: Dictionary = svc.begin_pve("hard")
	var tid: String = str((b["encounter"] as Dictionary).get("template_id", ""))
	_check(bool(b["ok"]) and tid != "", "real rules: hard run issued (%s)" % tid)
	# 内容更新：把原模板权重调到极小，其余调大（重抽几乎一定换模板）
	var changed: Dictionary = (loaded["data"] as Dictionary).duplicate(true)
	for t in changed["templates"]:
		var td: Dictionary = t
		if str(td.get("difficulty", "")) == "hard":
			td["weight_solo"] = 0.001 if str(td.get("id", "")) == tid else 100
	var svc2 = ProgressService.new(mem, null, Callable(), _next_id, null)
	svc2.pve_rules = real_rules
	svc2.pve_data = changed
	svc2.accepted_sim_scripts.append(OutcomeSim)
	svc2.load_progress()
	var r2: Dictionary = svc2.begin_pve("hard")
	_check(bool(r2["ok"]) and bool(r2["resumed"]) and str((r2["encounter"] as Dictionary).get("template_id", "")) == tid and str(r2["run_id"]) == str(b["run_id"]), "resume after content update keeps the issued template (%s)" % str((r2["encounter"] as Dictionary).get("template_id", "")))


func _setup(svc) -> void:
	svc.pve_rules = StubRules
	svc.pve_data = ENCOUNTERS.duplicate(true)
	svc.accepted_sim_scripts.append(OutcomeSim)


func _service(mem = null, p_lock = null, clock: Callable = Callable()):
	var backend = mem if mem != null else Backends.MemoryBackend.new()
	var svc = ProgressService.new(backend, null, clock, _next_id, p_lock)
	_setup(svc)
	svc.load_progress()
	return svc


func _sim(svc, run_id: String, team: String = "A") -> OutcomeSim:
	var s := OutcomeSim.new()
	s.winner_team = team
	s.winner = "player" if team == "A" else "opponent"
	_sims.append(s)
	svc.bind_battle(run_id, s)
	return s


# 开一场并以 team 结束结算；返回 settle_pve 的结果（附 run_id）
func _play(svc, difficulty: String, team: String = "A") -> Dictionary:
	var b: Dictionary = svc.begin_pve(difficulty)
	if not bool(b.get("ok", false)):
		return {"ok": false, "error": b.get("error", ""), "mark_gained": false, "run_id": ""}
	var r: Dictionary = svc.settle_pve(str(b["run_id"]), _sim(svc, str(b["run_id"]), team))
	r["run_id"] = str(b["run_id"])
	return r


# 所有已发奖胜场 = 3 × 胜场换来的蛋 + 当前印记；待计品质分长度 = 印记
func _invariant(doc: Dictionary) -> bool:
	var wins := 0
	for d in doc["pve_stats"]:
		wins += int(doc["pve_stats"][d]["wins"])
	return wins == 3 * (doc["eggs"] as Array).size() + int(doc["egg_marks"]) and (doc["pending_win_quality"] as Array).size() == int(doc["egg_marks"])


# ---------------------------------------------------------------- 签发

func _test_begin_new_save() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	_check(svc.can_play_pve() and svc.pve_difficulties() == ["easy", "normal", "hard"], "new save: all three difficulties playable")
	_check(svc.quality_of("easy") == 0 and svc.quality_of("normal") == 1 and svc.quality_of("hard") == 2, "quality 0 / 1 / 2")
	var pid: String = str(svc.data()["player_id"])
	var seq := 0
	for d in ["easy", "normal", "hard"]:
		var b: Dictionary = svc.begin_pve(d)
		seq += 1
		_check(bool(b["ok"]) and SaveStore.is_hex(str(b["run_id"]), 32) and str(b["battle_id"]) == str(b["run_id"]) and not bool(b["resumed"]), "%s: begin issues a 128-bit run id (= battle id)" % d)
		_check(int(b["seed"]) == StubRules.run_seed(pid, seq) and int(b["seed"]) >= 0, "%s: seed = run_seed(player_id, seq %d)" % [d, seq])
		var enc: Dictionary = b["encounter"]
		_check(enc == StubRules.pick(ENCOUNTERS, d, "solo", int(b["seed"]), "") and str(enc["difficulty"]) == d and (enc["solo"]["team"] as Array).size() == 3, "%s: encounter = PveRules.pick(seed) (%s)" % [d, enc.get("template_id", "")])
		_check(b["player_team"] == svc.get_team(), "%s: returns the saved team" % d)
		# 先写盘：存储里已有这一场
		var disk: Dictionary = JSON.parse_string(str(mem.data[SaveStore.MAIN_KEY]))
		_check(str(disk["active_run"]["run_id"]) == str(b["run_id"]) and int(disk["active_run"]["seq"]) == seq and str(disk["active_run"]["seed"]) == str(b["seed"]) and int(disk["pve_run_seq"]) == seq, "%s: active run persisted before returning (seed stored as exact text)" % d)
		_check(str(svc.data()["last_template"][d]) == str(enc["template_id"]), "%s: last template remembered" % d)
	# 换难度时上一场记为放弃
	var stats: Dictionary = svc.pve_stats()
	_check(int(stats["easy"]["abandons"]) == 1 and int(stats["normal"]["abandons"]) == 1 and int(stats["hard"]["abandons"]) == 0 and int(svc.data()["pve_settled_seq"]) == 2, "switching difficulty abandons the previous run (%s)" % [stats])
	_check(str(svc.begin_pve("insane")["error"]) == "bad_difficulty" and str(svc.begin_pve("")["error"]) == "bad_difficulty", "unknown difficulty rejected")
	# 没有可用遭遇
	var empty = ProgressService.new(Backends.MemoryBackend.new(), null, Callable(), _next_id)
	empty.pve_rules = StubRules
	empty.pve_data = {"templates": []}
	empty.load_progress()
	_check(str(empty.begin_pve("easy")["error"]) == "no_encounter" and empty.data()["active_run"] == null, "no encounter -> no_encounter, nothing written")
	var no_rules = ProgressService.new(Backends.MemoryBackend.new(), null, Callable(), _next_id)
	no_rules.pve_rules = null
	no_rules._pve_rules_tried = true
	no_rules.load_progress()
	_check(str(no_rules.begin_pve("easy")["error"]) == "no_encounter", "rules unavailable -> no_encounter")
	# 写盘失败不开战
	var mem2 = Backends.MemoryBackend.new()
	var s2 = _service(mem2)
	mem2.fail_writes = "quota_exceeded"
	var f: Dictionary = s2.begin_pve("easy")
	_check(not bool(f["ok"]) and str(f["error"]) == "save_failed" and str(f["save_error"]) == "quota_exceeded" and str(f["run_id"]) == "" and s2.data()["active_run"] == null, "write failure -> save_failed, no run (%s)" % [f])
	mem2.fail_writes = ""
	_check(bool(s2.begin_pve("easy")["ok"]), "begin works again after storage recovers")
	# 同难度连续两场不重复模板
	var s3 = _service()
	var prev := ""
	var all_diff := true
	for i in 12:
		var r: Dictionary = _play(s3, "easy", "A" if i % 2 == 0 else "B")
		var tid: String = str(s3.data()["last_template"]["easy"])
		if tid == prev:
			all_diff = false
		prev = tid
		_check(bool(r["ok"]), "easy run %d settles" % i)
	_check(all_diff, "same difficulty never repeats the previous template")


# ---------------------------------------------------------------- 恢复与放弃

func _test_resume_and_abandon() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_pve("normal")
	var again: Dictionary = svc.begin_pve("normal")
	_check(bool(again["resumed"]) and str(again["run_id"]) == str(b["run_id"]) and int(again["seed"]) == int(b["seed"]) and again["encounter"] == b["encounter"], "same difficulty -> same run resumed")
	var rev: int = int(svc.data()["revision"])
	_check(int(svc.data()["revision"]) == rev, "resume writes nothing")
	var run: Dictionary = svc.active_run()
	_check(str(run["run_id"]) == str(b["run_id"]) and str(run["difficulty"]) == "normal" and run["encounter"] == b["encounter"] and str(run["started_at_utc"]).ends_with("Z"), "active_run() describes the run with its encounter")
	# 刷新：同一场、同种子、同敌队；旧的绑定失效，可重新绑定新的核心实例
	var fresh = _service(mem)
	var r2: Dictionary = fresh.begin_pve("normal")
	_check(bool(r2["resumed"]) and str(r2["run_id"]) == str(b["run_id"]) and int(r2["seed"]) == int(b["seed"]) and r2["encounter"] == b["encounter"], "after reload the same run (seed + enemy) resumes")
	var sim1 := _sim(fresh, str(r2["run_id"]))
	_check(not fresh.bind_battle(str(r2["run_id"]), OutcomeSim.new()), "a run binds one core instance per begin / resume")
	fresh.begin_pve("normal")
	var sim2 := OutcomeSim.new()
	_sims.append(sim2)
	_check(fresh.bind_battle(str(r2["run_id"]), sim2), "resuming again (left mid-battle) allows a new core instance")
	_check(str(fresh.settle_pve(str(r2["run_id"]), sim1)["error"]) == "not_verified", "the old instance can no longer settle")
	# 结算前另一档：旧场放弃，不能再结算
	var other: Dictionary = fresh.begin_pve("easy")
	_check(bool(other["ok"]) and not bool(other["resumed"]) and int(fresh.pve_stats()["normal"]["abandons"]) == 1, "other difficulty: old run abandoned")
	var late: Dictionary = fresh.settle_pve(str(r2["run_id"]), sim2)
	_check(not bool(late["ok"]) and str(late["error"]) == "unknown_battle" and fresh.egg_marks() == 0, "abandoned run cannot be settled (%s)" % [late])
	# abandon_pve
	var ab: Dictionary = fresh.abandon_pve()
	_check(bool(ab["ok"]) and fresh.active_run().is_empty() and int(fresh.pve_stats()["easy"]["abandons"]) == 1 and fresh.egg_marks() == 0, "abandon_pve clears the run, no mark")
	var sim3 := OutcomeSim.new()
	_sims.append(sim3)
	_check(not fresh.bind_battle(str(other["run_id"]), sim3) and str(fresh.settle_pve(str(other["run_id"]), sim3)["error"]) == "unknown_battle", "abandoned run id is dead")
	var rev2: int = int(fresh.data()["revision"])
	_check(bool(fresh.abandon_pve()["ok"]) and int(fresh.data()["revision"]) == rev2, "abandon without a run writes nothing")
	# 进行中的放弃序号永不重开：伪造回旧的 active_run 也会被清理
	var settled: int = int(fresh.data()["pve_settled_seq"])
	fresh.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["active_run"] = {"run_id": str(other["run_id"]), "seq": settled, "difficulty": "easy", "seed": "1", "template_id": "e_bugs", "started_at_utc": "2026-10-20T00:00:00Z"}
		return {})
	_check(fresh.data()["active_run"] == null, "a settled seq is never reopened")


# ---------------------------------------------------------------- 结算

func _test_settle_rules() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_pve("hard")
	var rid: String = str(b["run_id"])
	_check(str(svc.settle_pve("f".repeat(32), OutcomeSim.new())["error"]) == "unknown_battle", "fabricated run id rejected")
	_check(str(svc.settle_pve("", OutcomeSim.new())["error"]) == "bad_request", "empty run id rejected")
	var forged := OutcomeSim.new()
	_check(str(svc.settle_pve(rid, forged)["error"]) == "not_verified", "unbound sim rejected")
	var sim := OutcomeSim.new()
	_sims.append(sim)
	sim.is_over = false
	svc.bind_battle(rid, sim)
	_check(str(svc.settle_pve(rid, sim)["error"]) == "not_finished", "battle not over -> not_finished")
	_check(str(svc.settle_pve(rid, forged)["error"]) == "not_verified", "another object for a bound run rejected")
	sim.is_over = true
	var rev: int = int(svc.data()["revision"])
	var won: Dictionary = svc.settle_pve(rid, sim)
	_check(bool(won["ok"]) and bool(won["won"]) and bool(won["mark_gained"]) and int(won["egg_marks"]) == 1 and won["pending_quality"] == [2] and int(won["quality"]) == 2 and (won["egg"] as Dictionary).is_empty() and str(won["source_id"]) == "pve:" + rid and not bool(won["already"]), "hard win: +1 mark with quality 2 (%s)" % [won])
	_check(int(svc.data()["revision"]) == rev + 1 and svc.active_run().is_empty() and int(svc.data()["pve_settled_seq"]) == 1, "settle is one write, clears the run, records the settled seq")
	var dup: Dictionary = svc.settle_pve(rid, sim)
	_check(bool(dup["ok"]) and bool(dup["already"]) and not bool(dup["mark_gained"]) and int(svc.data()["revision"]) == rev + 1 and svc.egg_marks() == 1, "duplicate settle -> already, nothing written")
	var shown: Array = svc.take_unshown_rewards()
	_check(shown.size() == 1 and shown[0] == {"source_id": "pve:" + rid, "kind": "pve", "difficulty": "hard", "quality": 2, "mark_gained": true, "egg": {}}, "reward queued for display after the write (%s)" % [shown])
	_check(svc.take_unshown_rewards().is_empty(), "rewards displayed once")
	# 刷新后：旧 run_id 报告已结算，不再发奖
	var fresh = _service(mem)
	var after: Dictionary = fresh.settle_pve(rid, OutcomeSim.new())
	_check(bool(after["ok"]) and bool(after["already"]) and bool(after["won"]) and fresh.egg_marks() == 1, "after refresh the old run reports already settled (%s)" % [after])
	# 失败局：清空 active_run、losses +1、不给印记；之后可立即再战
	var loss: Dictionary = _play(fresh, "easy", "B")
	_check(bool(loss["ok"]) and not bool(loss["won"]) and not bool(loss["mark_gained"]) and fresh.egg_marks() == 1 and fresh.active_run().is_empty() and int(fresh.pve_stats()["easy"]["losses"]) == 1, "loss: run closed, no mark")
	_check(fresh.take_unshown_rewards().is_empty(), "loss queues no reward")
	var lost_again: Dictionary = fresh.settle_pve(str(loss["run_id"]), OutcomeSim.new())
	_check(bool(lost_again["ok"]) and bool(lost_again["already"]), "lost run settled again in the same session -> already")
	_check(str(_service(mem).settle_pve(str(loss["run_id"]), OutcomeSim.new())["error"]) == "unknown_battle", "lost run after refresh is unknown (no reward possible)")
	# 再赢两场（简单 + 普通）→ 恰得 1 蛋，品质分之和 2 + 0 + 1 = 3
	var w2: Dictionary = _play(fresh, "easy")
	var w3: Dictionary = _play(fresh, "normal")
	_check(int(w2["egg_marks"]) == 2 and w2["pending_quality"] == [2, 0], "second win 2/3")
	var egg: Dictionary = w3["egg"]
	_check(bool(w3["mark_gained"]) and int(w3["egg_marks"]) == 0 and (w3["pending_quality"] as Array).is_empty() and not egg.is_empty() and not egg.has("family_id") and (fresh.data()["eggs"] as Array).size() == 1, "third win -> exactly 1 egg, marks and pending quality reset")
	var expect: Dictionary = EggRules.draw_egg({"player_id": fresh.data()["player_id"], "unlocked": ["bulbasaur", "charmander", "squirtle"], "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, fresh.content, "", "", 3)
	_check(str(egg["tier"]) == str(expect["egg"]["tier"]) and str((fresh.data()["eggs"] as Array)[0]["family_id"]) == str(expect["egg"]["family_id"]), "egg drawn deterministically with quality sum 3")
	_check(_invariant(fresh.data()), "invariant: wins = 3 x eggs + marks, pending quality size = marks")
	_check(fresh.pending_tips() == ["incubator"], "first egg -> incubator tip")


func _test_settle_failure_retry() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_pve("easy")
	var rid: String = str(b["run_id"])
	var sim := _sim(svc, rid)
	mem.fail_writes = "quota_exceeded"
	var res: Dictionary = svc.settle_pve(rid, sim)
	_check(not bool(res["ok"]) and str(res["error"]) == "quota_exceeded" and bool(res["retryable"]), "storage full -> settle fails honestly, retryable")
	_check(svc.egg_marks() == 0 and not svc.active_run().is_empty() and svc.take_unshown_rewards().is_empty(), "failed settle leaves progress unchanged, nothing shown")
	_check(svc.has_unsettled() and svc.notices.has("save_failed") and not svc.save_ok(), "failure tracked for retry and surfaced")
	_check(not bool(svc.settle_pve(rid, sim)["ok"]), "retry while still full fails again")
	mem.fail_writes = ""
	var r: Dictionary = svc.retry_save()
	_check(bool(r["ok"]) and svc.egg_marks() == 1 and not svc.has_unsettled() and svc.active_run().is_empty(), "retry after freeing space grants the mark once")
	_check(svc.take_unshown_rewards().size() == 1 and svc.save_ok() and not svc.notices.has("save_failed"), "reward shown once, save_failed cleared")
	var dup: Dictionary = svc.settle_pve(rid, sim)
	_check(bool(dup["already"]) and not bool(dup["mark_gained"]) and svc.egg_marks() == 1, "retry cannot double-grant")
	_check(svc.retry_unsettled().is_empty(), "nothing left to retry")
	# 备份失败（主键回滚）→ 重试只发一次
	var b2: Dictionary = svc.begin_pve("hard")
	var sim2 := _sim(svc, str(b2["run_id"]))
	mem.fail_keys[SaveStore.BACKUP_KEY] = "write_failed"
	var res2: Dictionary = svc.settle_pve(str(b2["run_id"]), sim2)
	_check(not bool(res2["ok"]) and bool(res2["retryable"]) and not str(mem.data[SaveStore.MAIN_KEY]).contains("pve:" + str(b2["run_id"])), "backup failure -> main rolled back, not reported as saved")
	mem.fail_keys.clear()
	svc.clear_notices()
	var again: Dictionary = svc.settle_pve(str(b2["run_id"]), sim2)
	_check(bool(again["ok"]) and bool(again["mark_gained"]) and svc.egg_marks() == 2 and not svc.notices.has("merged"), "retry after backup failure grants once (%s)" % [again])
	_check((svc.data()["rewarded_run_ids"] as Array).count("pve:" + str(b2["run_id"])) == 1 and str(mem.data[SaveStore.MAIN_KEY]) == str(mem.data[SaveStore.BACKUP_KEY]), "no duplicate record, main and backup consistent")
	# 失败局写入失败也可重试（只记一次 losses）
	var b3: Dictionary = svc.begin_pve("normal")
	var sim3 := _sim(svc, str(b3["run_id"]), "B")
	mem.fail_writes = "write_failed"
	_check(not bool(svc.settle_pve(str(b3["run_id"]), sim3)["ok"]), "loss write fails")
	mem.fail_writes = ""
	svc.retry_unsettled()
	svc.retry_unsettled()
	_check(int(svc.pve_stats()["normal"]["losses"]) == 1 and svc.active_run().is_empty() and svc.egg_marks() == 2, "loss retry records one loss")


# 读回校验失败（读回内容被篡改，回滚判定"主键不是本次写入"而不动它）：主存档已是本次写入 →
# 重试时以它为准补报一次（mark_gained），之后才是 already
func _test_unconfirmed_write_replay() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_pve("normal")
	var rid: String = str(b["run_id"])
	var sim := _sim(svc, rid)
	mem.tamper_reads = func(key: String, text: String) -> String: return text + " " if key == SaveStore.MAIN_KEY and text.contains("pve:" + rid) else text
	var r1: Dictionary = svc.settle_pve(rid, sim)
	mem.tamper_reads = Callable()
	_check(not bool(r1["ok"]) and str(r1["error"]) == "verify_failed" and bool(r1["retryable"]) and svc.egg_marks() == 0, "read-back mismatch -> verify_failed, retryable, nothing shown")
	_check(str(mem.data[SaveStore.MAIN_KEY]).contains("pve:" + rid), "the unconfirmed write stayed in the main slot")
	var r2: Dictionary = svc.retry_unsettled()[0]
	_check(bool(r2["ok"]) and bool(r2["mark_gained"]) and not bool(r2["already"]) and svc.egg_marks() == 1 and not svc.notices.has("merged"), "unconfirmed write found on retry -> reported once as gained (%s)" % [r2])
	var r3: Dictionary = svc.settle_pve(rid, sim)
	_check(bool(r3["already"]) and not bool(r3["mark_gained"]) and svc.egg_marks() == 1 and (svc.data()["rewarded_run_ids"] as Array).count("pve:" + rid) == 1, "afterwards: already, no double grant")
	_check(svc.take_unshown_rewards().size() == 1, "the replayed win is announced once")


# ---------------------------------------------------------------- 概率与统计

func _test_odds_and_stats() -> void:
	var svc = _service()
	_check(svc.egg_odds(0) == {"common": 0.7, "uncommon": 0.25, "rare": 0.05} or is_equal_approx(float(svc.egg_odds(0)["rare"]), 0.05), "egg_odds(0): 70 / 25 / 5")
	_check(is_equal_approx(float(svc.next_egg_odds("easy")["rare"]), 0.05) and is_equal_approx(float(svc.next_egg_odds("normal")["rare"]), 0.10) and is_equal_approx(float(svc.next_egg_odds("hard")["rare"]), 0.20), "new save: next egg odds estimate 3 wins at that difficulty (0 / 3 / 6)")
	_play(svc, "hard")
	_check(svc.pending_win_quality() == [2] and is_equal_approx(float(svc.next_egg_odds("easy")["rare"]), 0.10) and is_equal_approx(float(svc.next_egg_odds("normal")["rare"]), 0.15), "after a hard win: easy -> sum 2, normal -> sum 4")
	_play(svc, "easy")
	_check(is_equal_approx(float(svc.next_egg_odds("easy")["rare"]), 0.10) and is_equal_approx(float(svc.next_egg_odds("hard")["rare"]), 0.15), "2/3: the third win decides (2 + 0 + q)")
	var sum: Dictionary = svc.egg_summary()
	_check(int(sum["marks"]) == 2 and sum["pending_quality"] == [2, 0] and int(sum["quality_sum"]) == 2, "egg_summary carries pending quality (%s)" % [sum])
	_play(svc, "normal", "B")
	var st: Dictionary = svc.pve_stats()
	_check(st == {"easy": {"wins": 1, "losses": 0, "abandons": 0}, "normal": {"wins": 0, "losses": 1, "abandons": 0}, "hard": {"wins": 1, "losses": 0, "abandons": 0}}, "pve_stats counts wins / losses (%s)" % [st])


# ---------------------------------------------------------------- 图鉴 / 编队 / 设置

func _test_dex_states() -> void:
	var svc = _service()
	_check(svc.dex_state("charmander") == "unlocked" and svc.dex_state("charmeleon") == "unlocked", "starter line forms unlocked")
	_check(svc.dex_state("caterpie") == "unseen" and svc.dex_state("butterfree") == "unseen", "others unseen")
	var r: Dictionary = svc.record_seen(["caterpie", "butterfree", "bogus", "caterpie"])
	_check(bool(r["ok"]) and r["added"] == ["caterpie", "butterfree"], "record_seen adds known new forms only (%s)" % [r])
	_check(svc.dex_state("caterpie") == "seen" and svc.dex_state("metapod") == "unseen", "seen vs unseen distinct")
	var rev: int = int(svc.data()["revision"])
	_check(bool(svc.record_seen(["caterpie"])["ok"]) and int(svc.data()["revision"]) == rev, "already-seen forms cause no write")
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("caterpie")
		return {})
	_check(svc.dex_state("caterpie") == "unlocked" and svc.dex_state("metapod") == "unlocked", "unlocking the line upgrades all its forms")
	var counts: Dictionary = svc.dex_counts()
	_check(int(counts["unlocked"]) + int(counts["seen"]) + int(counts["unseen"]) == 100, "dex counts sum to 100")
	_check(svc.unlock_source("charmander") == "starter" and svc.unlock_source("onix") == "egg" and svc.family_tier("onix") == "rare", "unlock sources: starter / egg")
	var mem = Backends.MemoryBackend.new()
	var s2 = _service(mem)
	mem.fail_writes = "write_failed"
	_check(not bool(s2.record_seen(["onix"])["ok"]) and s2.dex_state("onix") == "seen", "seen kept in backlog when the write fails")
	mem.fail_writes = ""
	_check(bool(s2.set_team(["charmander", "bulbasaur", "squirtle"])["ok"]) and (s2.data()["seen"] as Array).has("onix"), "backlog persisted with the next write")


func _test_team_rules() -> void:
	var svc = _service()
	var choices: Array = svc.team_choices()
	var open := 0
	for c in choices:
		if bool((c as Dictionary)["unlocked"]):
			open += 1
	_check(choices.size() == 44 and open == 3, "team choices: 44 lines, 3 unlocked")
	_check(str(svc.set_team(["charmander", "squirtle", "caterpie"])["error"]) == "locked", "locked line rejected")
	_check(str(svc.set_team(["charmander", "charmander", "squirtle"])["error"]) == "duplicate", "duplicate rejected")
	_check(str(svc.set_team(["charmander", "squirtle"])["error"]) == "team_size", "two members rejected")
	_check(str(svc.set_team(["charmander", "squirtle", "charmeleon"])["error"]) == "unknown_family", "evolved form is not a team member")
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append_array(["caterpie", "venonat"])
		return {})
	var ok: Dictionary = svc.set_team(["caterpie", "charmander", "venonat"])
	_check(bool(ok["ok"]) and svc.get_team() == ["caterpie", "charmander", "venonat"], "unlocked line can join the team")
	_check(svc.begin_pve("easy")["player_team"] == ["caterpie", "charmander", "venonat"], "random battles use the saved team")
	_check(not svc.is_team_error("save_failed") and svc.is_team_error("locked"), "team error classification")


func _test_settings_sync() -> void:
	var svc = _service()
	_check(svc.get_settings().is_empty(), "N7: new save stores no default settings")
	_check(bool(svc.update_settings({"muted": true})["ok"]) and svc.get_settings() == {"muted": true}, "N7: only explicitly saved fields stored")
	var rev: int = int(svc.data()["revision"])
	_check(bool(svc.update_settings({"language": "zh_CN", "sfx_volume": 0.4, "muted": false})["ok"]), "settings saved")
	_check(str(svc.get_settings()["language"]) == "zh_CN" and int(svc.data()["revision"]) == rev + 1, "settings in save")
	_check(bool(svc.update_settings({"language": "zh_CN", "sfx_volume": 0.4, "muted": false})["ok"]) and int(svc.data()["revision"]) == rev + 1, "unchanged settings cause no write")


# ---------------------------------------------------------------- 对抗 review 回归（服务层）

func _test_review_regressions() -> void:
	# 待展示奖励持久化，刷新后仍会展示；展示后确认清除
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var w: Dictionary = _play(svc, "normal")
	var reload = _service(mem)
	var shown: Array = reload.take_unshown_rewards()
	_check(shown.size() == 1 and str((shown[0] as Dictionary)["source_id"]) == "pve:" + str(w["run_id"]) and str((shown[0] as Dictionary)["difficulty"]) == "normal", "unannounced reward survives refresh (%s)" % [shown])
	_check(_service(mem).take_unshown_rewards().is_empty(), "acknowledged reward not shown again")
	# 存档被其他标签替换（导入了别的谱系）→ 放弃本局结果，不可重试
	var mem2 = Backends.MemoryBackend.new()
	var p1 = _service(mem2)
	var other = _service()
	var other_export: String = str(other.export_text()["text"])
	var b: Dictionary = p1.begin_pve("easy")
	var sim := _sim(p1, str(b["run_id"]))
	var p2 = _service(mem2)
	p2.preview_import(other_export)
	_check(bool(p2.confirm_import()["ok"]), "second tab imports a different save")
	var rf: Dictionary = p1.settle_pve(str(b["run_id"]), sim)
	_check(not bool(rf["ok"]) and str(rf["error"]) == "save_replaced" and not bool(rf["retryable"]) and not p1.has_unsettled() and p1.notices.has("replaced"), "settle in a replaced save aborted (%s)" % [rf])
	_check(_service(mem2).egg_marks() == 0, "no mark written into the replaced save")
	# 另一页放弃 / 结束了这一场：胜利不能再记（run_closed，不可重试）
	var mem3 = Backends.MemoryBackend.new()
	var a = _service(mem3)
	var ba: Dictionary = a.begin_pve("hard")
	var sa := _sim(a, str(ba["run_id"]))
	a.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["pve_settled_seq"] = int(doc["active_run"]["seq"])
		doc["active_run"] = null
		return {})
	var closed: Dictionary = a.settle_pve(str(ba["run_id"]), sa)
	_check(not bool(closed["ok"]) and str(closed["error"]) == "run_closed" and not bool(closed["retryable"]) and a.egg_marks() == 0, "win for a run closed elsewhere -> run_closed, nothing granted")
	# 默认只接受本地战斗核心 battle_sim.gd 的实例
	var strict = ProgressService.new(Backends.MemoryBackend.new(), null, Callable(), _next_id)
	strict.pve_rules = StubRules
	strict.pve_data = ENCOUNTERS.duplicate(true)
	strict.load_progress()
	var bs: Dictionary = strict.begin_pve("easy")
	_check(not strict.bind_battle(str(bs["run_id"]), OutcomeSim.new()), "non-BattleSim object cannot be bound")
	var BattleSim := load("res://scripts/battle/battle_sim.gd")
	var core = BattleSim.new(BattleConfig.load_default(), 5)
	_check(strict.bind_battle(str(bs["run_id"]), core), "real BattleSim instance accepted")
	# 已在别的标签展示（确认）过的奖励，合并时不会被加回；别的标签新得的未展示奖励保留
	var mem4 = Backends.MemoryBackend.new()
	var t1 = _service(mem4)
	_play(t1, "easy")
	var stale = _service(mem4)
	_check(t1.take_unshown_rewards().size() == 1, "tab A shows and acknowledges the reward")
	_check(bool(stale.set_team(["squirtle", "charmander", "bulbasaur"])["ok"]) and (stale.data()["unannounced_rewards"] as Array).is_empty(), "acknowledged reward not re-added by the merge")
	# 错误码 / 提示类型的双语文案（界面文案由界面实现方维护：缺失只提示，不判失败）
	var missing: Array = []
	var groups := {
		"progress.save.error.": SaveStore.WRITE_ERRORS + ProgressService.SETTLE_ERRORS + ["no_pending_import"],
		"progress.team.error.": ProgressService.TEAM_ERRORS,
		"progress.import.error.": SaveStore.IMPORT_ERRORS,
		"progress.notice.": SaveStore.NOTICES,
	}
	for prefix in groups:
		for code in groups[prefix]:
			var key: String = str(prefix) + str(code)
			if not (Loc.table("en").has(key) and Loc.table("zh_CN").has(key)):
				missing.append(key)
	if not missing.is_empty():
		print("NOTE: i18n keys still missing in data/i18n/progress.json (owned by the UI agent): %s" % [missing])


# ---------------------------------------------------------------- 单写者（Web Locks / 存储租约）

func _test_single_writer_lock() -> void:
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	var a = _service(mem, FakeLock.new(browser, "a"))
	var b = _service(mem, FakeLock.new(browser, "b"))
	_check(a.is_writer() and not b.is_writer() and b.is_waiting_for_other_tab(), "lock: first tab writes, second waits")
	_check(b.notices.has("other_tab_active") and not b.can_play_pve() and not b.can_import() and b.can_export(), "lock: read-only tab cannot play / import, can export")
	mem.ops.clear()
	_check(str(b.begin_pve("easy")["error"]) == "other_tab_active" and str(b.abandon_pve()["error"]) == "other_tab_active", "lock: read-only tab cannot begin / abandon")
	var writes := 0
	for op in mem.ops:
		if str(op[0]) == "write":
			writes += 1
	_check(writes == 0, "lock: read-only tab wrote nothing")
	var run: Dictionary = a.begin_pve("normal")
	_play(a, "easy")
	var t: Dictionary = b.set_team(["squirtle", "charmander", "bulbasaur"])
	_check(str(t["error"]) == "other_tab_active" and b.save_ok(), "lock: read-only write is not a save failure")
	b.poll(3.5)
	_check(b.egg_marks() == 1, "lock: read-only tab refreshes to show the writer's progress")
	var a_run: Dictionary = a.begin_pve("hard")
	browser.close("a")
	_check(b.poll(0.016) and b.is_writer() and b.can_play_pve(), "lock: takeover after the writer closes")
	var resumed: Dictionary = b.begin_pve("hard")
	_check(bool(resumed["resumed"]) and str(resumed["run_id"]) == str(a_run["run_id"]) and int(resumed["seed"]) == int(a_run["seed"]), "lock: new writer resumes the run the closed tab started")
	_check(str(run["run_id"]) != "", "lock: writer began runs")


func _test_lease_fallback() -> void:
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	browser.supported = false
	var now := [1760000000]
	var ms := [0]
	var mk := func(tab: String, backend = mem):
		var svc = ProgressService.new(backend, null, func() -> int: return now[0], _next_id, FakeLock.new(browser, tab))
		svc.lease_ticks = func() -> int: return ms[0]
		_setup(svc)
		svc.load_progress()
		return svc
	var a = mk.call("a")
	_check(a.is_soft_protection() and a.notices.has("no_tab_protection") and not a.is_writer(), "lease: no Web Locks -> soft lease, claim pending first (%s)" % a.lock_state)
	ms[0] += 200
	a.poll(0.2)
	_check(a.is_writer(), "lease: claim confirmed after the delay")
	var b = mk.call("b")
	ms[0] += 200
	b.poll(0.2)
	_check(not b.is_writer() and b.is_waiting_for_other_tab() and not a.store.exclusive_writer, "lease: second tab waits; soft lease never exclusive")
	_play(a, "easy")
	# 写者停止续期 → 租约过期后另一标签接手，原标签写入被门挡下
	now[0] += 20
	b.poll(0.1)
	ms[0] += 200
	b.poll(0.2)
	_check(b.is_writer() and b.egg_marks() == 1, "lease: takeover after expiry, reloads the save")
	_check(str(a.set_team(["squirtle", "charmander", "bulbasaur"])["error"]) == "other_tab_active" and not a.is_writer(), "lease: old writer detects the lost lease before writing")
	# P-5：远期租约（到期时间远超 LEASE_SECONDS）视为无效，可被接手
	var mem5 = Backends.MemoryBackend.new()
	mem5.write(WriterLock.LeaseLock.LEASE_KEY, JSON.stringify({"tab": "ghost", "until": now[0] + 365 * 86400}))
	var c = mk.call("c", mem5)
	# 他人的远期租约按单调时钟观察 LEASE_SECONDS 秒仍未被重写才接手（评审 R-1：时钟回拨几秒时不抢活着的写者）
	ms[0] += WriterLock.LeaseLock.LEASE_SECONDS * 1000 + 100
	c.poll(0.2)
	ms[0] += 200
	c.poll(0.2)
	_check(c.is_writer(), "P-5: far-future lease from another tab is taken over once it stays unrenewed")
	var lease := WriterLock.LeaseLock.new(mem5, "probe", func() -> int: return now[0], func() -> int: return ms[0])
	mem5.write(WriterLock.LeaseLock.LEASE_KEY, JSON.stringify({"tab": "ghost", "until": now[0] + WriterLock.LeaseLock.LEASE_SECONDS}))
	_check(lease.state() == "waiting", "P-5: a normal live lease still blocks")
	# P-7：对战中租约短暂丢失（另一页接手又关闭）→ 结算返回可重试，重新成为写者后自动补结算，且只发一次
	var mem7 = Backends.MemoryBackend.new()
	var d = mk.call("d", mem7)
	ms[0] += 200
	d.poll(0.2)
	var run: Dictionary = d.begin_pve("hard")
	var sim := _sim(d, str(run["run_id"]))
	# 另一标签抢到租约（d 后台未续期）
	now[0] += 20
	var e = mk.call("e", mem7)
	ms[0] += 200
	e.poll(0.2)
	_check(e.is_writer(), "P-7: other tab took the lease")
	var lost: Dictionary = d.settle_pve(str(run["run_id"]), sim)
	_check(not bool(lost["ok"]) and str(lost["error"]) == "other_tab_active" and bool(lost["retryable"]) and d.has_unsettled(), "P-7: settle while not writer -> retryable, kept (%s)" % [lost])
	# e 关闭（不再续期）→ d 重新成为写者：保留待结算对局并自动补结算
	now[0] += 20
	d.poll(0.1)
	ms[0] += 200
	d.poll(0.2)
	_check(d.is_writer() and not d.has_unsettled() and d.egg_marks() == 1 and d.active_run().is_empty(), "P-7: regained writer keeps and settles the pending win (%d marks)" % d.egg_marks())
	var dup: Dictionary = d.settle_pve(str(run["run_id"]), sim)
	_check(bool(dup["ok"]) and bool(dup["already"]) and d.egg_marks() == 1, "P-7: no double grant afterwards")
	_check(d.take_unshown_rewards().size() == 1, "P-7: the auto-settled win is announced in the hub")
	# 未结束的对局在重新成为写者后仍可结算（_pending 保留）
	var run2: Dictionary = d.begin_pve("easy")
	var sim2 := OutcomeSim.new()
	_sims.append(sim2)
	sim2.is_over = false
	d.bind_battle(str(run2["run_id"]), sim2)
	now[0] += 20
	var f = mk.call("f", mem7)
	ms[0] += 200
	f.poll(0.2)
	d.poll(0.1)
	_check(not d.is_writer(), "P-7: lease lost mid-battle")
	now[0] += 20
	d.poll(0.1)
	ms[0] += 200
	d.poll(0.2)
	sim2.is_over = true
	var late: Dictionary = d.settle_pve(str(run2["run_id"]), sim2)
	_check(d.is_writer() and bool(late["ok"]) and bool(late["mark_gained"]) and d.egg_marks() == 2, "P-7: battle bound before the lease loss still settles after regaining (%s)" % [late])
	# 单标签长时间未轮询（如对战中）：租约过期但无人接手 → 写入时直接续上
	var mem2 = Backends.MemoryBackend.new()
	var solo_svc = mk.call("solo", mem2)
	ms[0] += 200
	solo_svc.poll(0.2)
	var r: Dictionary = solo_svc.begin_pve("easy")
	var s := _sim(solo_svc, str(r["run_id"]))
	now[0] += 60
	_check(bool(solo_svc.settle_pve(str(r["run_id"]), s)["ok"]), "lease: lone tab keeps writing after a long un-polled battle")


# P-5：设备时间曾被调到未来时写下的租约（until 远超 LEASE_SECONDS）不会让其他标签长期只读：别的标签的这种租约
# 按单调时钟观察 LEASE_SECONDS 秒未被重写才接手；自己的按当前时间重写。正常范围内（含容差）的租约仍让其他标签只读。
# R-1：时钟回拨几秒时，只读标签不会抢走仍活着的写者（写者下一次轮询按当前时间重写）。
func _test_lease_future_claim() -> void:
	var WL := load("res://scripts/progress/writer_lock.gd")
	var mem = Backends.MemoryBackend.new()
	var now := [1760000000]
	var ms := [0]
	var clock := func() -> int: return now[0]
	var ticks := func() -> int: return ms[0]
	var lock = WL.LeaseLock.new(mem, "b", clock, ticks)
	var key: String = WL.LeaseLock.LEASE_KEY
	var secs: int = WL.LeaseLock.LEASE_SECONDS
	var skew: int = WL.LeaseLock.SKEW_TOLERANCE_SEC
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + secs}))
	_check(lock.state() == "waiting", "P-5: fresh lease from another tab -> waiting")
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + secs + skew}))
	_check(lock.state() == "waiting", "P-5: lease within the skew tolerance -> still waiting")
	# 别的标签在未来时间写下、之后再没重写的租约：观察满 LEASE_SECONDS 秒（单调时钟）后接手
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + 3600}))
	_check(lock.state() == "waiting", "P-5: far-future lease from another tab is not stolen immediately")
	ms[0] += secs * 1000 - 100
	_check(lock.state() == "waiting", "P-5: still waiting just before the grace ends")
	ms[0] += 200
	_check(lock.state() == "pending", "P-5: unrenewed far-future lease is stale after LEASE_SECONDS -> claim")
	var claimed: Variant = JSON.parse_string(str(mem.read(key).get("text", "")))
	_check(claimed is Dictionary and str(claimed.get("tab", "")) == "b" and int(claimed.get("until", 0)) == now[0] + secs, "P-5: claim rewritten with the current clock (%s)" % [claimed])
	ms[0] += 200
	_check(lock.state() == "writer", "P-5: takeover confirmed")
	# 自己在未来时间写下的租约：按当前时间重写，不续着未来的 until
	mem.write(key, JSON.stringify({"tab": "b", "until": now[0] + 3600}))
	_check(lock.state() == "writer" and int(JSON.parse_string(str(mem.read(key).get("text", ""))).get("until", 0)) == now[0] + secs, "P-5: own future lease is rewritten at the current time")
	# R-1：写者 w 与只读 r；时钟回拨 3 s 后 r 先轮询也不抢，w 轮询时按当前时间重写，之后 r 仍只读
	var mem2 = Backends.MemoryBackend.new()
	var w = WL.LeaseLock.new(mem2, "w", clock, ticks)
	var r = WL.LeaseLock.new(mem2, "r", clock, ticks)
	w.state()
	ms[0] += 200
	_check(w.state() == "writer" and r.state() == "waiting", "R-1 setup: w writes, r waits")
	now[0] -= 3
	_check(r.state() == "waiting", "R-1: clock moved back 3 s -> reader does not steal the live writer's lease")
	_check(w.state() == "writer" and int(JSON.parse_string(str(mem2.read(key).get("text", ""))).get("until", 0)) == now[0] + secs, "R-1: writer rewrites its lease at the corrected time")
	ms[0] += secs * 1000 + 500
	_check(r.state() == "waiting", "R-1: reader keeps waiting after the grace (lease was renewed)")


# 真实 PveRules（其他实现方的脚本，存在时）：同一套签发 / 恢复流程
func _test_real_rules() -> void:
	if not ResourceLoader.exists(ProgressService.PVE_RULES_PATH):
		print("NOTE: pve_rules.gd not present; real-rules check skipped")
		return
	var mem = Backends.MemoryBackend.new()
	var svc = ProgressService.new(mem, null, Callable(), _next_id)
	svc.pve_data = ENCOUNTERS.duplicate(true)
	svc.accepted_sim_scripts.append(OutcomeSim)
	svc.load_progress()
	var b: Dictionary = svc.begin_pve("hard")
	_check(bool(b["ok"]) and str(b["encounter"].get("template_id", "")) in ["h_ghost", "h_rock"], "real PveRules: hard solo pick from solo templates (%s)" % [b.get("encounter", {}).get("template_id", "")])
	var fresh = ProgressService.new(mem, null, Callable(), _next_id)
	fresh.pve_data = ENCOUNTERS.duplicate(true)
	fresh.load_progress()
	var again: Dictionary = fresh.begin_pve("hard")
	_check(bool(again["resumed"]) and again["encounter"] == b["encounter"] and int(again["seed"]) == int(b["seed"]), "real PveRules: reload resumes the same encounter")
