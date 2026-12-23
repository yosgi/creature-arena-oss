extends SceneTree

# 多写者兜底模式（浏览器不支持 Web Locks 时两个标签都自认为写者）的交错写入测试：
# 两个标签各自的存档对象跑在独立线程里，每一次存储读 / 写 / 删都在"闸门"处停下，由调度器（随机种子，可复现）
# 决定下一步放行哪个标签，从而枚举大量交错顺序；另有故障注入（某次写备份失败、某次写主键失败）。
# 断言（对每一种交错；标 measure_only 的场景——三个写者、两个标签都有写入故障——只统计不判失败，
# 因为 localStorage 没有原子比较写入，多写者在这些情况下无法根除丢写；正常运行由 Web Locks 或存储租约保证单写者）：
#   - 任何返回 ok 的修改，在全部结束后重新加载的存档里都还在（不允许"报成功后静默丢失"）；
#   - 无法保证时只能返回失败（可重试错误），不能返回 ok；
#   - （统计）重新加载后的 revision 低于某次成功写入的 revision 的次数——兜底模式下允许，冲突检测不依赖 revision 顺序；
#   - 孵蛋场景（v3 胜场）：报 ok 的胜场都在；印记不相加、蛋不重复（已发奖胜场 = 3 × 蛋数 + 印记，待计品质分长度 = 印记，蛋 id 唯一）；
#   - 单人对局场景：一个标签结算进行中的一场、另一个标签换难度签发新的一场：这一场最多发一次奖，报"已发奖"的一定在，
#     已结算 / 已放弃的序号永不重开（进行中对局的序号 > pve_settled_seq），对局序号单调；
#   - 全程零引擎 error / warning，线程不死锁。
# 运行：godot --headless --path . -s res://tests/progress/test_progress_interleave.gd

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")

const RUNS_PER_SCENARIO := 300
const GATE_TIMEOUT_MS := 3000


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


# 调度器：同一时刻只有一个标签线程在运行（其余停在闸门或尚未开始）
class Harness extends RefCounted:
	var enabled := false
	var go: Dictionary = {}          # tab -> Semaphore（放行）
	var arrived := Semaphore.new()   # 某个标签到达下一个闸门或结束
	var done: Dictionary = {}        # tab -> bool
	var trace: Array = []

	func gate(tab: String, label: String) -> void:
		if not enabled:
			return
		trace.append("%s.%s" % [tab, label])
		arrived.post()
		(go[tab] as Semaphore).wait()


# 每个标签一个后端视图，共享同一份存储字典；faults: "<op>#<n>" -> 错误码（该标签第 n 次此类操作失败）
class SteppedBackend extends RefCounted:
	var shared: Dictionary
	var tab := ""
	var harness: Harness
	var faults: Dictionary = {}
	var counts: Dictionary = {}

	func _init(p_shared: Dictionary, p_tab: String, p_harness: Harness) -> void:
		shared = p_shared
		tab = p_tab
		harness = p_harness

	func kind() -> String:
		return "stepped"

	func _label(op: String, key: String) -> String:
		var short := "M" if key == "creature_arena.save.v1" else ("B" if key == "creature_arena.save.v1.backup" else "X")
		var name := op + short
		counts[name] = int(counts.get(name, 0)) + 1
		return "%s%d" % [name, int(counts[name]) - 1]

	func read(key: String) -> Dictionary:
		harness.gate(tab, _label("R", key))
		return {"ok": true, "text": str(shared.get(key, "")), "error": ""}

	func write(key: String, text: String) -> String:
		var label := _label("W", key)
		harness.gate(tab, label)
		if harness.enabled and faults.has(label):
			return str(faults[label])
		shared[key] = text
		return ""

	func remove(key: String) -> void:
		harness.gate(tab, _label("D", key))
		shared.erase(key)


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var content = null
var id_counter := 0
var clock_now := 1760000000
var id_mutex := Mutex.new()
var counters := {"runs": 0, "ok_writes": 0, "failed_writes": 0, "merged": 0}


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = false
	content = ContentIndex.load_default()
	var scenarios := [
		{"name": "A[c,w] B[o]", "jobs": {"A": ["caterpie", "weedle"], "B": ["onix"]}, "faults": {}},
		{"name": "A[c,w] B[o,s]", "jobs": {"A": ["caterpie", "weedle"], "B": ["onix", "spearow"]}, "faults": {}},
		{"name": "A[c,w,p] B[o]", "jobs": {"A": ["caterpie", "weedle", "pidgey"], "B": ["onix"]}, "faults": {}},
		{"name": "A backup fails once", "jobs": {"A": ["caterpie", "weedle"], "B": ["onix"]}, "faults": {"A": {"WB0": "quota_exceeded"}}},
		{"name": "A main + backup fail", "jobs": {"A": ["caterpie", "weedle"], "B": ["onix", "spearow"]}, "faults": {"A": {"WM1": "write_failed", "WB0": "quota_exceeded"}}},
		{"name": "both backups fail", "measure_only": true, "jobs": {"A": ["caterpie", "weedle"], "B": ["onix", "spearow"]}, "faults": {"A": {"WB1": "quota_exceeded"}, "B": {"WB0": "write_failed", "WM2": "write_failed"}}},
		{"name": "three tabs", "measure_only": true, "jobs": {"A": ["caterpie", "weedle"], "B": ["onix"], "C": ["spearow", "pidgey"]}, "faults": {}},
		{"name": "egg wins", "jobs": {"A": ["win:1:hard", "win:2:easy"], "B": ["win:3:normal", "win:4:hard"]}, "faults": {}},
		{"name": "egg wins + backup fault", "jobs": {"A": ["win:1:hard", "win:2:normal", "win:3:easy"], "B": ["win:4:hard"]}, "faults": {"A": {"WB1": "quota_exceeded"}}},
		{"name": "pve settle vs begin", "setup": "run:1:normal", "jobs": {"A": ["settle:1"], "B": ["begin:2:hard", "win:9:easy"]}, "faults": {}},
		{"name": "pve settle in two tabs", "setup": "run:1:normal", "jobs": {"A": ["settle:1", "win:5:hard"], "B": ["settle:1"]}, "faults": {}},
		{"name": "pve settle + backup fault", "setup": "run:1:hard", "jobs": {"A": ["settle:1"], "B": ["begin:2:easy", "settle:2"]}, "faults": {"A": {"WB0": "quota_exceeded"}}},
	]
	for sc in scenarios:
		for i in RUNS_PER_SCENARIO:
			if not _run_once(sc as Dictionary, 1000 + i):
				break
	print("interleave counters: %s" % [counters])
	_check(int(counters["ok_writes"]) > 0 and int(counters["merged"]) > 0, "interleavings actually exercised conflicts (%s)" % [counters])
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines.slice(0, 5)])
	if failures.is_empty():
		print("PASS test_progress_interleave: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_interleave: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _next_id() -> String:
	id_mutex.lock()
	id_counter += 1
	var v := "%032x" % id_counter
	id_mutex.unlock()
	return v


func _clock() -> int:
	clock_now += 1
	return clock_now


# 跑一种交错；返回 false 表示出现死锁（之后不再继续该场景）
func _run_once(sc: Dictionary, seed_value: int) -> bool:
	counters["runs"] = int(counters["runs"]) + 1
	var shared := {}
	var harness := Harness.new()
	var stores := {}
	var jobs: Dictionary = sc["jobs"]
	var faults: Dictionary = sc["faults"]
	# 准备：存档已存在（第一个标签创建），两个标签都已加载
	for tab in jobs:
		var be := SteppedBackend.new(shared, str(tab), harness)
		be.faults = (faults.get(tab, {}) as Dictionary).duplicate()
		var st = SaveStore.new(be, content, _clock, _next_id)
		st.exclusive_writer = false   # 兜底模式：没有锁保护
		st.load_save()
		stores[tab] = st
		harness.go[tab] = Semaphore.new()
		harness.done[tab] = false
	var setup: String = str(sc.get("setup", ""))
	if setup != "":
		var first = stores[jobs.keys()[0]]
		var parts := setup.split(":")
		first.transact(func(doc: Dictionary) -> Dictionary:
			doc["active_run"] = {"run_id": "%032x" % int(parts[1]), "seq": 1, "difficulty": parts[2], "seed": "1", "template_id": "t", "started_at_utc": "2026-10-20T00:00:00Z"}
			doc["pve_run_seq"] = 1
			return {})
	for tab in stores:
		var st2 = stores[tab]
		st2.load_save()
		((st2.backend as SteppedBackend).counts as Dictionary).clear()
	var results := {}
	for tab in jobs:
		results[tab] = []
	harness.enabled = true
	var threads := {}
	for tab in jobs:
		var t := Thread.new()
		t.start(_worker.bind(str(tab), stores[tab], jobs[tab], results[tab], harness))
		threads[tab] = t
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var active: Array = jobs.keys()
	while not active.is_empty():
		var tab: String = str(active[rng.randi_range(0, active.size() - 1)])
		(harness.go[tab] as Semaphore).post()
		if not _wait(harness.arrived):
			_check(false, "%s seed %d: deadlock (trace %s)" % [sc["name"], seed_value, harness.trace])
			return false
		if bool(harness.done[tab]):
			active.erase(tab)
			(threads[tab] as Thread).wait_to_finish()
	harness.enabled = false
	# 重新加载：每个报 ok 的修改都必须还在
	var check_store = SaveStore.new(Backends.MemoryBackend.new(), content, _clock, _next_id)
	(check_store.backend as RefCounted).set("data", shared.duplicate())
	check_store.load_save()
	var final_unlocked: Array = check_store.data["unlocked"]
	var final_sources: Array = check_store.data["rewarded_run_ids"]
	var egg_ids := {}
	for e in check_store.data["eggs"]:
		egg_ids[str((e as Dictionary)["egg_id"])] = true
	var marks: int = int(check_store.data["egg_marks"])
	var consistent: bool = final_sources.size() == 3 * int(check_store.data["egg_awards_count"]) + marks and (check_store.data["pending_win_quality"] as Array).size() == marks \
		and egg_ids.size() == (check_store.data["eggs"] as Array).size() and egg_ids.size() == int(check_store.data["egg_awards_count"])
	if not consistent:
		_check(false, "%s seed %d: egg state inconsistent after merges (%d wins, %d eggs, %d marks)" % [sc["name"], seed_value, final_sources.size(), egg_ids.size(), marks])
		return true
	var ar: Variant = check_store.data["active_run"]
	var settled_seq: int = int(check_store.data["pve_settled_seq"])
	if ar is Dictionary and (int((ar as Dictionary)["seq"]) <= settled_seq or int((ar as Dictionary)["seq"]) > int(check_store.data["pve_run_seq"])):
		_check(false, "%s seed %d: active run seq %d not above settled seq %d" % [sc["name"], seed_value, int((ar as Dictionary)["seq"]), settled_seq])
		return true
	var final_rev: int = int(check_store.data["revision"])
	# 同一场在两个标签都报"已发奖"（兜底模式下可能：存储里仍只记一次，不重复发放；只统计重复展示）
	var granted_by := {}
	for tab in results:
		for r in results[tab]:
			var rd0: Dictionary = r
			if bool(rd0["ok"]) and bool(rd0["granted"]):
				granted_by[str(rd0["family"])] = int(granted_by.get(str(rd0["family"]), 0)) + 1
	for job in granted_by:
		if int(granted_by[job]) > 1:
			counters["double_reported"] = int(counters.get("double_reported", 0)) + 1
	for tab in results:
		for r in results[tab]:
			var rd: Dictionary = r
			if bool(rd["ok"]):
				counters["ok_writes"] = int(counters["ok_writes"]) + 1
				if bool(rd["merged"]):
					counters["merged"] = int(counters["merged"]) + 1
				var job: String = str(rd["family"])
				var present: bool = true
				if job.begins_with("win:") or (job.begins_with("settle:") and bool(rd["granted"])):
					present = final_sources.has(_source_of(job))
					if job.begins_with("settle:") and ar is Dictionary and str((ar as Dictionary)["run_id"]) == "%032x" % int(job.split(":")[1]):
						present = false   # 已结算的一场又成了进行中的对局（重开）
				elif not (job.begins_with("begin:") or job.begins_with("settle:")):
					present = final_unlocked.has(job)
				if not present:
					if bool(sc.get("measure_only", false)):
						# 三个以上写者 / 两个标签都有故障：没有 CAS 时无法根除，只统计（正常运行由 Web Locks / 存储租约保证单写者）
						var key := "lost_" + str(sc["name"])
						counters[key] = int(counters.get(key, 0)) + 1
						return true
					_check(false, "%s seed %d: %s.%s reported ok but was lost (trace %s)" % [sc["name"], seed_value, tab, rd["family"], " ".join(harness.trace)])
					return true
				if final_rev < int(rd["rev"]):
					# 多写者兜底模式下回滚 / 慢写者可能让 revision 回退；冲突检测按 write_id 判断，不依赖 revision，只统计
					counters["rev_regressions"] = int(counters.get("rev_regressions", 0)) + 1
			else:
				counters["failed_writes"] = int(counters["failed_writes"]) + 1
				_check(str(rd["error"]) != "", "%s seed %d: failures carry an error code" % [sc["name"], seed_value])
	checks += 1
	return true


static func _source_of(job: String) -> String:
	return "pve:%032x" % int(job.split(":")[1])


# 任务：家族名 → 解锁；win:<n>:<难度> → 记一场胜利；begin:<n>:<难度> → 放弃进行中的一场并签发新的一场；
# settle:<n> → 只有进行中的那一场是 n 才结算（胜利），否则不记（granted = false）
func _worker(tab: String, store, families: Array, out: Array, harness: Harness) -> void:
	(harness.go[tab] as Semaphore).wait()
	for fam in families:
		var family: String = str(fam)
		var parts := family.split(":")
		var res: Dictionary = store.transact(func(doc: Dictionary) -> Dictionary:
			if family.begins_with("win:"):
				EggRules.award_win(doc, _source_of(family), parts[2], store.content, "2026-10-01T00:00:00Z")
			elif family.begins_with("begin:"):
				var cur: Variant = doc["active_run"]
				if cur is Dictionary:
					doc["pve_settled_seq"] = maxi(int(doc["pve_settled_seq"]), int((cur as Dictionary)["seq"]))
				var seq: int = int(doc["pve_run_seq"]) + 1
				doc["active_run"] = {"run_id": "%032x" % int(parts[1]), "seq": seq, "difficulty": parts[2], "seed": "1", "template_id": "t", "started_at_utc": "2026-10-20T00:00:00Z"}
				doc["pve_run_seq"] = seq
			elif family.begins_with("settle:"):
				var run: Variant = doc["active_run"]
				if not (run is Dictionary and str((run as Dictionary)["run_id"]) == "%032x" % int(parts[1])):
					return {"skip_write": true, "granted": false}
				doc["active_run"] = null
				doc["pve_settled_seq"] = maxi(int(doc["pve_settled_seq"]), int((run as Dictionary)["seq"]))
				var aw: Dictionary = EggRules.award_win(doc, _source_of(family), str((run as Dictionary)["difficulty"]), store.content, "2026-10-01T00:00:00Z")
				return {"granted": bool(aw["gained"])}
			else:
				(doc["unlocked"] as Array).append(family)
			return {})
		var granted: bool = bool((res.get("result", {}) as Dictionary).get("granted", false))
		out.append({"family": family, "ok": bool(res["ok"]), "merged": bool(res.get("merged", false)), "error": str(res.get("error", "")), "rev": int(store.data["revision"]), "granted": granted})
	harness.done[tab] = true
	harness.arrived.post()


func _wait(sem: Semaphore) -> bool:
	var start := Time.get_ticks_msec()
	while not sem.try_wait():
		if Time.get_ticks_msec() - start > GATE_TIMEOUT_MS:
			return false
		OS.delay_usec(50)
	return true
