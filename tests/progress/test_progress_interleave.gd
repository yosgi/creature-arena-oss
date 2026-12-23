extends SceneTree
# suite: slow

# Interleaved writes of two tabs that both believe to be the writer, as in browsers without Web
# Locks. Each tab's store runs in its own thread and stops at a gate before every storage operation;
# a seeded scheduler picks who continues, and some runs inject write faults. After a reload:
# - every change reported as ok is still there; otherwise it must have returned a retryable error;
# - egg wins keep the invariant: rewarded wins = 3 x eggs + marks, with unique egg ids;
# - a match settled in one tab and replaced in the other is rewarded at most once and never
#   reopened;
# - no engine error, warning or deadlock.
# Scenarios with measure_only (three writers, or faults in both tabs) are only counted: localStorage
# has no atomic compare and write, so losses cannot be ruled out there. Web Locks or a storage lease
# ensure a single writer in normal use. Revisions may go back, since conflicts are found by
# write_id.

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const RUNS_PER_SCENARIO := 300
const GATE_TIMEOUT_MS := 3000


# Scheduler: only one tab thread runs at a time, the others wait at a gate
class Harness extends RefCounted:
	var enabled := false
	var go: Dictionary = {}  # tab -> Semaphore that releases it
	var arrived := Semaphore.new()  # a tab has reached its next gate or finished
	var done: Dictionary = {}        # tab -> bool
	var trace: Array = []

	func gate(tab: String, label: String) -> void:
		if not enabled:
			return
		trace.append("%s.%s" % [tab, label])
		arrived.post()
		(go[tab] as Semaphore).wait()


# One view per tab on the same storage. faults: "<op>#<n>" -> error code for that tab's n-th
# operation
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


# Runs one interleaving. Returns false on a deadlock, which ends the scenario.
func _run_once(sc: Dictionary, seed_value: int) -> bool:
	counters["runs"] = int(counters["runs"]) + 1
	var shared := {}
	var harness := Harness.new()
	var stores := {}
	var jobs: Dictionary = sc["jobs"]
	var faults: Dictionary = sc["faults"]
	# Prepare: the first tab creates the save and both load it
	for tab in jobs:
		var be := SteppedBackend.new(shared, str(tab), harness)
		be.faults = (faults.get(tab, {}) as Dictionary).duplicate()
		var st = SaveStore.new(be, content, _clock, _next_id)
		st.exclusive_writer = false  # no lock protects the store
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
	# Reload: every change reported as ok must be there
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
	# Both tabs may report the reward; storage records it once, so only count the duplicate display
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
						present = false  # a settled match became the current one again
				elif not (job.begins_with("begin:") or job.begins_with("settle:")):
					present = final_unlocked.has(job)
				if not present:
					if bool(sc.get("measure_only", false)):
						# Losses cannot be ruled out here without compare-and-swap, so only count
						# them
						var key := "lost_" + str(sc["name"])
						counters[key] = int(counters.get(key, 0)) + 1
						return true
					_check(false, "%s seed %d: %s.%s reported ok but was lost (trace %s)" % [sc["name"], seed_value, tab, rd["family"], " ".join(harness.trace)])
					return true
				if final_rev < int(rd["rev"]):
					# Rollbacks and slow writers may lower the revision; conflicts use write_id, so
					# only count this
					counters["rev_regressions"] = int(counters.get("rev_regressions", 0)) + 1
			else:
				counters["failed_writes"] = int(counters["failed_writes"]) + 1
				_check(str(rd["error"]) != "", "%s seed %d: failures carry an error code" % [sc["name"], seed_value])
	checks += 1
	return true


static func _source_of(job: String) -> String:
	return "pve:%032x" % int(job.split(":")[1])


# Jobs: a family name unlocks it; win:<n>:<difficulty> records a win; begin:<n>:<difficulty>
# abandons the current match and starts a new one; settle:<n> settles only if n is the current
# match.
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
