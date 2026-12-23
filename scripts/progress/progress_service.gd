extends RefCounted

# Single-player progress service, the entry point for the UI. It owns the store, the writer role, retries and notices, and
# answers questions about eggs, the Pokedex and teams. Its parts take the service as first argument: pve_runs.gd (AI
# challenges), coop_rewards.gd (co-op claims) and progress_clock.gd (trusted time).
# Storage is in save_store.gd, egg rules in egg_rules.gd, opponents in pve_rules.gd and content in content_index.gd.
# Settlement rules:
# - begin_pve writes the run to disk (active_run + pve_run_seq) before returning. bind_battle ties run_id to the local battle
# core, and settle_pve reads the result from that instance, so the UI cannot claim a win through arguments. After a reload,
# begin_pve with the same difficulty resumes the same battle (same seed and enemy team).
# - Idempotent: only the save's active_run can settle. The transaction clears it and moves pve_settled_seq forward; a run with
# seq <= pve_settled_seq is never rewarded again. Co-op uses coop:<battle_id> with pending_coop_results[].settled and the
# server's ack, plus rewarded_run_ids as a second check.
# - Order: change a copy (including rewards to announce) -> write the main save -> read back -> write the backup -> return.
# Marks and eggs are shown only after that.
# - Retryable write failures are queued; retrying a run_id rewards it once. If the writer role is lost for a moment in lease
# mode (other_tab_active), the result stays queued and settles automatically when the role returns.
# Time is stored in UTC. Hatching uses now_floor = max(local time, the save's floor), so setting the clock back cannot undo a
# finished egg. Forward jumps are only recorded (time_anomalies) and never cost eggs or rewards. Offline play trusts the
# device clock, so progress is not a trusted asset.

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const WriterLock := preload("res://scripts/progress/writer_lock.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const ProgressClock := preload("res://scripts/progress/progress_clock.gd")
const PveRuns := preload("res://scripts/progress/pve_runs.gd")
const CoopRewards := preload("res://scripts/progress/coop_rewards.gd")
# Loaded at run time. If the script is missing or not ready, begin_pve returns no_encounter; tests can inject a stand-in.
const PVE_RULES_PATH := "res://scripts/progress/pve_rules.gd"

signal changed()
signal notice(kind: String)

const DEX_UNSEEN := "unseen"
const DEX_SEEN := "seen"
const DEX_UNLOCKED := "unlocked"
const KIND_PVE := EggRules.KIND_PVE
const KIND_COOP := EggRules.KIND_COOP
const MAX_SETTLED_MEMO := 64

# Error codes of runs, settlement and teams (UI text: progress.save.error.<code> or progress.team.error.<code>)
const ERR_BAD_DIFFICULTY := "bad_difficulty"
const ERR_NO_ENCOUNTER := "no_encounter"
const ERR_SAVE_FAILED := "save_failed"
const ERR_UNKNOWN_BATTLE := "unknown_battle"
const ERR_NOT_VERIFIED := "not_verified"
const ERR_NOT_FINISHED := "not_finished"
const ERR_RUN_CLOSED := "run_closed"  # this run was abandoned, or ended or replaced by another tab; not retryable
const ERR_NOT_WON := "not_won"
const ERR_NOT_REWARDABLE := "not_rewardable"  # co-op: team A won, but this seat did not finish normally or the server refused the reward
const ERR_BAD_REQUEST := "bad_request"
const COOP_INBOX_POLL_SECONDS := 3.0
const ERR_UNSETTLED_PENDING := "unsettled_pending"  # a verified result is not on disk yet: retry saving before resuming, abandoning or switching difficulty
const SETTLE_ERRORS: Array[String] = [ERR_BAD_DIFFICULTY, ERR_NO_ENCOUNTER, ERR_SAVE_FAILED, ERR_UNKNOWN_BATTLE, ERR_NOT_VERIFIED, ERR_NOT_FINISHED, ERR_RUN_CLOSED, ERR_NOT_WON, ERR_NOT_REWARDABLE, ERR_BAD_REQUEST]
const TEAM_ERRORS: Array[String] = ["team_size", "unknown_family", "duplicate", "locked", "outside_adventure"]
# Write errors that can be retried later.
const RETRYABLE_ERRORS: Array[String] = ["unavailable", "write_failed", "quota_exceeded", "verify_failed", "backup_failed", "write_conflict"]
# Notices about the single writer (progress.notice.<kind>).
const NOTICE_OTHER_TAB := "other_tab_active"
const NOTICE_NO_PROTECTION := "no_tab_protection"
const SERVICE_NOTICES: Array[String] = [NOTICE_OTHER_TAB, NOTICE_NO_PROTECTION]
const READONLY_REFRESH_SECONDS := 3.0

var content = null
var store = null
var notices: Array[String] = []  # notices (kinds) waiting for the UI, which calls clear_notices() after showing them
var _pending: Dictionary = {}  # run_id -> {difficulty, sim: WeakRef or null}: issued or resumed by this tab and not settled
var _unsettled: Dictionary = {}  # run_id -> {won, difficulty}: verified results whose write failed, waiting for a retry
var _settled_memo: Dictionary = {}  # run_id -> result settled in this session; calling settle_pve again returns `already`
var _settled_order: Array = []
var _coop_attempted: Dictionary = {}  # battle_id -> true: a co-op write failed, so a retry can recognise this tab's own unconfirmed write
var _seen_backlog: Array = []  # forms seen while writing failed; saved with the next successful write
# bind_battle accepts only instances of these scripts, by default the local battle core; tests add their stand-ins.
var accepted_sim_scripts: Array = [BattleSim]
# pve_rules is a script (static run_seed / pick / load_data) and pve_data the `data` of load_data; tests can inject both.
var pve_rules = null
var pve_data: Dictionary = {}
var _pve_rules_tried := false
var _pve_data_tried := false
var _encounter_cache: Dictionary = {}  # "run_id:template_id" -> encounter
# Single-writer lock (writer_lock.gd or a stand-in with start() / state() / is_soft()); lock_state is the last polled value.
var lock = null
var lock_state := "writer"
# Lease used when the browser has no Web Locks (LeaseLock); lease_ticks lets tests inject a millisecond clock.
var lease = null
var lease_ticks: Callable
var _readonly_timer := 0.0
# Monotonic milliseconds for detecting forward jumps; tests can inject it.
var ticks: Callable
var _mem_floor := -1  # time floor of this session: never goes back even if not saved, and follows the monotonic clock when local time lags
var _mem_floor_ms := 0  # milliseconds carried over while following the monotonic clock, to avoid rounding drift
var _seen_saved_floor := -1  # last floor seen in the save, to notice when it was shifted back
var _rebase_failed_at := -1  # monotonic time (ms) of a failed clock shift, to pace retries
var _last_wall := -1
var _last_ticks := -1
var _anomaly_backlog: Array = []  # clock anomalies waiting to be saved
var _rollback_noted := false
var _floor_persist_at := -1  # wall time of the last attempt to save only the time floor


# Storage per platform: web -> localStorage through web_bridge, desktop -> user://progress/.
static func create_default(bridge) -> RefCounted:
	var backend = null
	var writer_lock = null
	if bridge != null and bridge.is_web():
		backend = Backends.BridgeBackend.new(bridge)
		writer_lock = WriterLock.WebLock.new()
	else:
		backend = Backends.FileBackend.new("user://progress", {SaveStore.LEGACY_TEAM_KEY: SaveStore.LEGACY_TEAM_PATH})
		writer_lock = WriterLock.AlwaysWriter.new()
	var svc = new(backend)
	svc.lock = writer_lock
	return svc


# An isolated playtest session starts with every route and never opens the player save.
static func create_developer() -> RefCounted:
	var index = ContentIndex.load_default()
	index.developer_mode = true
	var svc := new(Backends.MemoryBackend.new(), index)
	svc.load_progress()
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = Array(index.families)
		doc["team"] = index.starter_families.slice(0, ContentIndex.TEAM_SIZE)
		return {})
	return svc


func _init(p_backend = null, p_content = null, p_clock: Callable = Callable(), p_id_source: Callable = Callable(), p_lock = null) -> void:
	content = p_content if p_content != null else ContentIndex.load_default()
	store = SaveStore.new(p_backend, content, p_clock, p_id_source)
	lock = p_lock if p_lock != null else WriterLock.AlwaysWriter.new()
	store.writer_gate = _live_writer


# Whether this tab may write the save: sole holder of the Web Lock, or of the storage lease as fallback.
func is_writer() -> bool:
	return lock_state == WriterLock.WRITER


# Whether protection is only a lease. Two writers are then still possible, so conflict detection stays on and the player is
# asked to keep one page open.
func is_soft_protection() -> bool:
	return lease != null


func _effective_state() -> String:
	if lock == null:
		return WriterLock.WRITER
	var st: String = str(lock.state())
	if st == WriterLock.UNSUPPORTED:
		if lease == null:
			lease = WriterLock.LeaseLock.new(store.backend, store.new_id(), store.clock, lease_ticks)
		st = str(lease.state())
	return st


# Gate before every write. In lease mode it confirms the lease each time; if it is lost, the tab becomes read-only until poll
# has reloaded the save.
func _live_writer() -> bool:
	if lease != null and is_writer():
		var st: String = str(lease.state())
		if st != WriterLock.WRITER:
			lock_state = st
			store.exclusive_writer = false
			if store.backend != null and store.backend.has_method("set_exclusive_cache"):
				store.backend.set_exclusive_cache(false)
			_push_notice(NOTICE_OTHER_TAB)
			return false
	return is_writer()


func is_waiting_for_other_tab() -> bool:
	return lock_state == WriterLock.WAITING


# Only the writer can start a challenge, since others could not settle it; the save must also be writable.
func can_play_pve() -> bool:
	return is_writer() and can_save() and get_team().size() == ContentIndex.TEAM_SIZE


# A new save picks one starter and receives five eggs that can be hatched at once.
func choose_starter(family_id: String) -> Dictionary:
	if not content.starter_families.has(family_id) or content.automatic_unlocks.has(family_id):
		return {"ok": false, "error": "unknown_family"}
	var at: String = EggRules.iso_utc(now_floor())
	var mutate := func(doc: Dictionary) -> Dictionary:
		if not (doc.get("unlocked", []) as Array).is_empty() or not (doc.get("eggs", []) as Array).is_empty():
			return {"abort": "already_started"}
		doc["unlocked"] = [family_id]
		doc["team"] = [family_id]
		doc["online_team"] = [family_id]
		var pid: String = str(doc["player_id"])
		var rng := EggRules.DigestRng.new(pid + ":starter_eggs")
		var reserved := {}
		reserved[family_id] = true
		for tier in ["rare", "common", "common", "common", "common"]:
			var choices: Array = []
			for fam in content.adventure_families_from(content.egg_tier_families(tier)):
				if not reserved.has(str(fam)):
					choices.append(str(fam))
			if choices.is_empty():
				return {"abort": "no_encounter"}
			var fam: String = str(choices[EggRules.pick_index(rng.next_unit(), choices.size())])
			reserved[fam] = true
			var seq: int = (doc["eggs"] as Array).size()
			(doc["eggs"] as Array).append({"egg_id": EggRules.egg_id_for(pid, seq), "seq": seq,
				"source_reward_id": "stage:starter_bonus_%d:first_clear" % seq, "tier": tier,
				"family_id": fam, "commemorative": false, "duration_sec": int(content.egg_tier_hatch_sec(tier)),
				"awarded_at_utc": at, "started_at_utc": null, "ready_at_utc": null, "hatched_at_utc": null})
		doc["egg_awards_count"] = 5
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res.get("error", ""))}


func can_import() -> bool:
	return not content.developer_mode and is_writer() and can_save()


# keep_battles: on becoming the writer again, keep the runs this tab issued or still has to retry, so that a short loss of the
# lease does not lose their results.
func load_progress(keep_battles: bool = false) -> Dictionary:
	if store.backend != null and store.backend.has_method("set_exclusive_cache"):
		store.backend.set_exclusive_cache(false)
	# Take the time floor from the loaded save; an old tab's future floor would otherwise shift the timers again.
	_mem_floor = -1
	_mem_floor_ms = 0
	_seen_saved_floor = -1
	_last_wall = -1
	_last_ticks = -1
	if not keep_battles:
		_pending.clear()
		_unsettled.clear()
		_coop_attempted.clear()
		_settled_memo.clear()
		_settled_order.clear()
		_seen_backlog.clear()
	_encounter_cache.clear()
	_readonly_timer = 0.0
	if lock != null:
		lock.start()
	lock_state = _effective_state()
	# Only a Web Lock or desktop writer is exclusive. A lease counts as several writers, so a failed backup plus failed rollback
	# is not reported as success.
	store.exclusive_writer = is_writer() and not is_soft_protection()
	# Without the writer role, load without probing, repairing or writing any key.
	var res: Dictionary = store.load_save(not is_writer())
	if store.backend != null and store.backend.has_method("set_exclusive_cache"):
		store.backend.set_exclusive_cache(store.exclusive_writer)
	notices.clear()
	for kind in store.notices:
		_push_notice(str(kind))
	if lock_state == WriterLock.WAITING:
		_push_notice(NOTICE_OTHER_TAB)
	if is_soft_protection():
		_push_notice(NOTICE_NO_PROTECTION)
	ProgressClock.maybe_rebase_clock(self)
	CoopRewards.drain_inbox(self)
	changed.emit()
	return res


# Call every frame or on a timer. Polls the lock. On becoming the writer, reloads the save before allowing writes and settles
# queued results. Otherwise re-reads the save every few seconds to follow the writing tab. The writer also maintains the
# time floor. Returns whether the state changed.
func poll(delta: float = 0.0) -> bool:
	if lock == null:
		return false
	var st: String = _effective_state()
	if st != lock_state:
		var was_writer := is_writer()
		lock_state = st
		store.exclusive_writer = is_writer() and not is_soft_protection()
		if store.backend != null and store.backend.has_method("set_exclusive_cache"):
			store.backend.set_exclusive_cache(store.exclusive_writer)
		if is_writer() and not was_writer:
			load_progress(true)
			if not _unsettled.is_empty():
				retry_unsettled()
		else:
			notices.erase(NOTICE_OTHER_TAB)
			if lock_state == WriterLock.WAITING:
				_push_notice(NOTICE_OTHER_TAB)
			changed.emit()
		return true
	if not is_writer():
		_readonly_timer += delta
		if _readonly_timer >= READONLY_REFRESH_SECONDS:
			_readonly_timer = 0.0
			var before: Dictionary = store.data
			store.load_save(true)
			if store.data != before:
				changed.emit()
		return false
	ProgressClock.maybe_rebase_clock(self)
	ProgressClock.maintain_floor(self)
	_inbox_timer += delta
	if _inbox_timer >= COOP_INBOX_POLL_SECONDS:
		_inbox_timer = 0.0
		CoopRewards.drain_inbox(self)
	return false


func data() -> Dictionary:
	return store.data


func save_ok() -> bool:
	return str(store.last_error) == ""


func can_save() -> bool:
	return bool(store.writable)


func can_export() -> bool:
	return not content.developer_mode and store.can_export()


func last_error() -> String:
	return str(store.last_error)


static func is_retryable(code: String) -> bool:
	return RETRYABLE_ERRORS.has(code)


static func is_team_error(code: String) -> bool:
	return TEAM_ERRORS.has(code)


func clear_notices() -> void:
	notices.clear()


func _push_notice(kind: String) -> void:
	if not notices.has(kind):
		notices.append(kind)
	notice.emit(kind)


# Every write goes through here. It adds queued "seen" forms and clock records, and reports merges, replacements and failures.
func _commit(mutator: Callable, allow_merge: bool = true, abort_on_replace: bool = false) -> Dictionary:
	var backlog: Array = _seen_backlog.duplicate()
	var anomalies: Array = _anomaly_backlog.duplicate()
	var floor_unix: int = ProgressClock.observed_floor(self)
	var wrapped := func(doc: Dictionary) -> Dictionary:
		var r: Dictionary = {}
		if mutator.is_valid():
			var v: Variant = mutator.call(doc)
			if v is Dictionary:
				r = v
		if r.has("abort"):
			return r
		var seen: Array = doc["seen"]
		var added := false
		for fid in backlog:
			if not seen.has(fid):
				seen.append(fid)
				added = true
		if not anomalies.is_empty():
			var list: Array = doc["time_anomalies"]
			for a in anomalies:
				if not list.has(a):
					list.append(a)
					added = true
		if added and bool(r.get("skip_write", false)):
			r.erase("skip_write")
		if floor_unix > EggRules.unix_of(doc.get("time_floor_utc", "")):
			doc["time_floor_utc"] = EggRules.iso_utc(floor_unix)
		return r
	var res: Dictionary = store.transact(wrapped, allow_merge, abort_on_replace)
	if bool(res.get("merged", false)):
		_push_notice(SaveStore.NOTICE_MERGED)
	if bool(res.get("replaced", false)):
		_push_notice(SaveStore.NOTICE_REPLACED)
	if bool(res.get("restored", false)):
		_push_notice(SaveStore.NOTICE_RESTORED)
	if bool(res["ok"]):
		_seen_backlog.clear()
		for a in anomalies:
			_anomaly_backlog.erase(a)
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		if str(res.get("warning", "")) == SaveStore.ERR_BACKUP:
			_push_notice(SaveStore.NOTICE_BACKUP_FAILED)
		changed.emit()
	elif bool(res.get("aborted", false)):
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return res


# Retry after a failure: queued results first, then the current state.
func retry_save() -> Dictionary:
	var results := retry_unsettled()
	for r in results:
		if not bool((r as Dictionary)["ok"]) and bool((r as Dictionary).get("retryable", false)):
			return {"ok": false, "error": str((r as Dictionary)["error"])}
	var res := _commit(Callable())
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- time (UTC; rules in progress_clock.gd)

func now_unix() -> int:
	return store.now_unix()


func _ticks_ms() -> int:
	return int(ticks.call()) if ticks.is_valid() else Time.get_ticks_msec()


func now_floor() -> int:
	return ProgressClock.now_floor(self)


# ---------------------------------------------------------------- AI challenges (rules in pve_runs.gd)

func pve_difficulties() -> Array[String]:
	return PveRuns.pve_difficulties()


func quality_of(difficulty: String) -> int:
	return PveRuns.quality_of(difficulty)


func pending_win_quality() -> Array:
	return PveRuns.pending_win_quality(self)


func egg_odds(quality_sum: int) -> Dictionary:
	return PveRuns.egg_odds(self, quality_sum)


func next_egg_odds(difficulty: String) -> Dictionary:
	return PveRuns.next_egg_odds(self, difficulty)


func pve_stats() -> Dictionary:
	return PveRuns.pve_stats(self)


func _encounters() -> Dictionary:
	return PveRuns.encounters(self)


func active_run() -> Dictionary:
	return PveRuns.active_run(self)


func begin_pve(difficulty: String) -> Dictionary:
	return PveRuns.begin_pve(self, difficulty)


func abandon_pve() -> Dictionary:
	return PveRuns.abandon_pve(self)


func bind_battle(run_id: String, sim: Object) -> bool:
	return PveRuns.bind_battle(self, run_id, sim)


static func is_player_win(sim: Object) -> bool:
	return PveRuns.is_player_win(sim)


func settle_pve(run_id: String, sim: Object) -> Dictionary:
	return PveRuns.settle_pve(self, run_id, sim)


func has_unsettled() -> bool:
	return PveRuns.has_unsettled(self)


func retry_unsettled() -> Array:
	return PveRuns.retry_unsettled(self)


# Rewards that are saved but not shown yet (unannounced_rewards, which survives a reload). Taking them marks them as shown; if
# that write fails they are shown again, but never rewarded again.
func take_unshown_rewards() -> Array:
	var ids: Array = (store.data.get("unannounced_rewards", []) as Array).duplicate()
	if ids.is_empty():
		return []
	var out: Array = []
	var now := now_floor()
	var diffs: Variant = store.data.get("rewarded_difficulty", {})
	for rid in ids:
		var parsed: Dictionary = EggRules.parse_source(str(rid))
		var d: String = str((diffs as Dictionary).get(str(rid), "")) if diffs is Dictionary else ""
		var result := PveRuns.pve_reward_record(store.data, str(rid))
		var won := bool(result.get("won", true))
		out.append({"source_id": str(rid), "kind": str(parsed["kind"]), "difficulty": d, "won": won,
			"quality": quality_of(d) if won else 0, "mark_gained": true, "dex_form": str(result.get("dex_form", "")),
			"dex_complete": not result.is_empty() and str(result.get("dex_form", "")) == "",
			"egg": EggRules.public_egg(EggRules.egg_for_source(store.data, str(rid)), now)})
	acknowledge_rewards(ids)
	return out


func acknowledge_rewards(ids: Array) -> void:
	_commit(func(doc: Dictionary) -> Dictionary:
		var pending: Array = doc["unannounced_rewards"]
		for id in ids:
			pending.erase(id)
		return {})


# ---------------------------------------------------------------- eggs

func egg_marks() -> int:
	return int(store.data.get("egg_marks", 0))


func pity_remaining() -> int:
	return EggRules.pity_remaining(store.data, content)


func family_tier(family_id: String) -> String:
	return content.tier_of_family(family_id)


func incubator() -> Dictionary:
	var list := EggRules.incubating(store.data)
	if list.is_empty():
		return {}
	var inc: Variant = store.data.get("incubator_egg_id", null)
	var egg: Dictionary = list[0]
	for e in list:
		if inc is String and str((e as Dictionary)["egg_id"]) == str(inc):
			egg = e
	return EggRules.public_egg(egg, now_floor())


# The bag: unhatched eggs, at most `limit` visible; the rest are counted in `hidden`.
func bag(limit: int = EggRules.BAG_VISIBLE) -> Dictionary:
	var q := EggRules.queued(store.data)
	var now := now_floor()
	var shown: Array = []
	for i in mini(limit, q.size()):
		shown.append(EggRules.public_egg(q[i], now))
	return {"visible": shown, "hidden": maxi(0, q.size() - limit), "total": q.size()}


# Summary for the hub: marks out of 3, time left, eggs ready to hatch, eggs in the bag, rare pity and commemorative marks.
func egg_summary() -> Dictionary:
	var now := now_floor()
	var inc := incubator()
	var ready: int = EggRules.queued(store.data).size()
	var memorials := 0
	for e in EggRules.eggs_of(store.data):
		if EggRules.is_commemorative(e) and EggRules.is_hatched(e):
			memorials += 1
	return {
		"marks": egg_marks(),
		"marks_needed": EggRules.MARKS_PER_EGG,
		"incubating": inc,
		"ready": ready,
		"queued": EggRules.queued(store.data).size(),
		"pity_remaining": pity_remaining(),
		"memorials": memorials,
		"awards": int(store.data.get("egg_awards_count", 0)),
		"pending_quality": pending_win_quality(),
		"quality_sum": EggRules.quality_sum(pending_win_quality()),
	}


func start_incubation(egg_id: String) -> Dictionary:
	var now := now_floor()
	var mutate := func(doc: Dictionary) -> Dictionary:
		var probe: Dictionary = EggRules.find_egg(doc, egg_id)
		if probe.is_empty():
			return {"abort": EggRules.ERR_EGG_UNKNOWN}
		if EggRules.is_started(probe):
			return {"abort": EggRules.ERR_EGG_STARTED}
		if not EggRules.incubating(doc).is_empty():
			return {"abort": EggRules.ERR_INCUBATOR_BUSY}
		return EggRules.start_incubation(doc, egg_id, now)
	var res := _commit(mutate)
	var code: String = str(res.get("error", ""))
	return {"ok": bool(res["ok"]), "error": code, "retryable": is_retryable(code)}


# Hatches an egg: writes hatched_at and unlocks the line in one transaction. Already hatched -> already, nothing is written.
func hatch_egg(egg_id: String) -> Dictionary:
	var now := now_floor()
	var mutate := func(doc: Dictionary) -> Dictionary:
		var probe: Dictionary = EggRules.find_egg(doc, egg_id)
		if probe.is_empty():
			return {"abort": EggRules.ERR_EGG_UNKNOWN}
		if EggRules.is_hatched(probe):
			return {"skip_write": true, "already": true, "family_id": str(probe.get("family_id", "")), "newly_unlocked": false}
		return EggRules.hatch(doc, egg_id, now)
	var res := _commit(mutate)
	var code: String = str(res.get("error", ""))
	var r: Dictionary = res.get("result", {})
	var fam: String = str(r.get("family_id", ""))
	return {"ok": bool(res["ok"]), "error": code, "retryable": is_retryable(code), "already": bool(r.get("already", false)),
		"family_id": fam, "form_id": content.team_form(fam) if fam != "" else "", "newly_unlocked": bool(r.get("newly_unlocked", false)),
		"commemorative": fam == "" and bool(res["ok"])}


# ---------------------------------------------------------------- tips

func pending_tips() -> Array:
	var shown: Array = store.data.get("tips_shown", [])
	var out: Array = []
	if bool(store.data.get("legacy_v1", false)) and not shown.has(EggRules.TIP_EGG_RULES):
		out.append(EggRules.TIP_EGG_RULES)
	if bool(store.data.get("legacy_v2", false)) and not shown.has(EggRules.TIP_PVE_INTRO):
		out.append(EggRules.TIP_PVE_INTRO)
	if int(store.data.get("egg_awards_count", 0)) > 0 and not shown.has(EggRules.TIP_INCUBATOR):
		out.append(EggRules.TIP_INCUBATOR)
	return out


func ack_tip(tip_id: String) -> Dictionary:
	if not EggRules.TIPS.has(tip_id) or (store.data.get("tips_shown", []) as Array).has(tip_id):
		return {"ok": true, "error": ""}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["tips_shown"]
		if list.has(tip_id):
			return {"skip_write": true}
		list.append(tip_id)
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- co-op rewards (rules in coop_rewards.gd)


# Saves the claim as soon as `start` arrives, so the result can be fetched after a reload or crash.
# info: {room_id, battle_id, seat, difficulty, claim_token}; any other field, such as a session token, is ignored.
var coop_inbox_imported := 0  # claims the writer has imported from the inbox so far; app_main uses it to trigger fetching them
var _inbox_timer := 0.0


func remember_coop_claim(info: Dictionary) -> Dictionary:
	return CoopRewards.remember_coop_claim(self, info)


func pending_coop_claims() -> Array:
	return CoopRewards.pending_coop_claims(self)


func ack_coop_claim(claim_token: String) -> Dictionary:
	return CoopRewards.ack_coop_claim(self, claim_token)


func settle_coop(result: Dictionary) -> Dictionary:
	return CoopRewards.settle_coop(self, result)


# ---------------------------------------------------------------- Pokedex

func record_seen(form_ids: Array) -> Dictionary:
	var have := {}
	for fid in store.data.get("seen", []):
		have[str(fid)] = true
	var add: Array = []
	for raw in form_ids:
		var fid: String = content.map_form(str(raw))
		if content.has_form(fid) and not have.has(fid):
			have[fid] = true
			add.append(fid)
	if add.is_empty():
		return {"ok": true, "added": [], "error": ""}
	var mutate := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["seen"]
		for fid in add:
			if not list.has(fid):
				list.append(fid)
		return {}
	var res := _commit(mutate)
	if not bool(res["ok"]):
		for fid in add:
			if not _seen_backlog.has(fid):
				_seen_backlog.append(fid)
		return {"ok": false, "added": [], "error": str(res["error"])}
	return {"ok": true, "added": add, "error": ""}


# Whether a line is known: unlocked, or any of its forms met in battle. Others appear as a silhouette named ???.
func is_family_known(family_id: String) -> bool:
	if is_family_unlocked(family_id):
		return true
	if content.evolution_routes.has(family_id):
		return is_form_seen(content.team_form(family_id))
	for fid in content.forms_of_family(family_id):
		if is_form_seen(str(fid)):
			return true
	return false


# Name shown in lists; ??? for unknown lines.
func family_display_name(family_id: String) -> String:
	return content.family_name(family_id) if is_family_known(family_id) else Loc.t("progress.dex.unknown_name")


func family_list_display(family_ids: Array) -> String:
	var names: Array[String] = []
	for fam in family_ids:
		names.append(family_display_name(str(fam)))
	return Loc.t("progress.list_sep").join(names)


func is_family_unlocked(family_id: String) -> bool:
	return (store.data.get("unlocked", []) as Array).has(family_id)


func is_form_seen(form_id: String) -> bool:
	return (store.data.get("seen", []) as Array).has(form_id) or _seen_backlog.has(form_id)


# unlocked if the line is unlocked, seen if met in battle, otherwise unseen. An unhatched egg reveals nothing.
func dex_state(form_id: String) -> String:
	if not content.has_form(form_id):
		return DEX_UNSEEN
	if is_family_unlocked(content.family_of(form_id)):
		return DEX_UNLOCKED
	for route in content.evolution_routes:
		if is_family_unlocked(str(route)) and content.forms_of_family(str(route)).has(form_id):
			return DEX_UNLOCKED
	return DEX_SEEN if is_form_seen(form_id) else DEX_UNSEEN


func dex_entries() -> Array:
	var out: Array = []
	for f in content.forms:
		var fd: Dictionary = f
		var fid: String = str(fd["id"])
		out.append({"id": fid, "dex": int(fd.get("dex", 0)), "family": str(fd.get("family_id", "")), "stage": int(fd.get("stage", 1)), "state": dex_state(fid)})
	return out


func dex_counts() -> Dictionary:
	var counts := {DEX_UNSEEN: 0, DEX_SEEN: 0, DEX_UNLOCKED: 0}
	for e in dex_entries():
		var st: String = str((e as Dictionary)["state"])
		counts[st] = int(counts[st]) + 1
	return counts


# How a line is unlocked: "starter", "egg" for lines in an egg pool, otherwise "".
func unlock_source(family_id: String) -> String:
	if content.starter_families.has(family_id):
		return "starter"
	return str(content.reward_source.get(family_id, ""))


# ---------------------------------------------------------------- team

func unlocked_families() -> Array:
	return (store.data.get("unlocked", []) as Array).duplicate()


func team_choices() -> Array:
	var out: Array = []
	for fam in content.families:
		out.append({"family": fam, "form_id": content.team_form(fam), "unlocked": is_family_unlocked(fam), "source": unlock_source(fam)})
	return out


func get_team() -> Array:
	var saved: Array = store.data.get("team", [])
	return SaveStore.repair_team(saved, content.adventure_families_from(unlocked_families()), content)


func get_online_team() -> Array:
	var saved: Array = store.data.get("online_team", store.data.get("team", []))
	return SaveStore.repair_team(saved, content.adventure_families_from(unlocked_families()), content)


# Exactly 3 different, unlocked evolution lines, given by their stage 1 form (family id).
func validate_team(team: Array, adventure_only: bool = false) -> String:
	if team.size() != ContentIndex.TEAM_SIZE:
		return "team_size"
	var seen := {}
	for raw in team:
		var fam: String = str(raw)
		if not content.has_family(fam):
			return "unknown_family"
		if adventure_only and not content.adventure_allows(fam):
			return "outside_adventure"
		if seen.has(fam):
			return "duplicate"
		if not is_family_unlocked(fam):
			return "locked"
		seen[fam] = true
	return ""


func set_team(team: Array) -> Dictionary:
	return _set_saved_team("team", team)


func set_online_team(team: Array) -> Dictionary:
	return _set_saved_team("online_team", team)


func _set_saved_team(key: String, team: Array) -> Dictionary:
	var err := validate_team(team, true)
	if err != "":
		return {"ok": false, "error": err, "retryable": false}
	var next: Array = []
	for fam in team:
		next.append(str(fam))
	if next == (store.data.get(key, []) as Array):
		return {"ok": true, "error": "", "retryable": false}
	var mutate := func(doc: Dictionary) -> Dictionary:
		doc[key] = next.duplicate()
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res["error"]), "retryable": is_retryable(str(res["error"]))}


# ---------------------------------------------------------------- settings, export and import

# Only settings that were explicitly saved, so that an import does not overwrite local settings with defaults.
func get_settings() -> Dictionary:
	return (store.data.get("settings", {}) as Dictionary).duplicate()


# Saves settings with the progress so that exports carry them. Records only valid fields that were passed and writes nothing
# if nothing changed. app_main calls it when the local settings change.
func update_settings(settings: Dictionary) -> Dictionary:
	var next: Dictionary = get_settings()
	next.merge(SaveStore.sanitize_settings(settings), true)
	if next == get_settings():
		return {"ok": true, "error": ""}
	var mutate := func(doc: Dictionary) -> Dictionary:
		doc["settings"] = next.duplicate()
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func export_text() -> Dictionary:
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	return store.export_text()


func preview_import(text: String) -> Dictionary:
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	return store.preview_import(text)


# Writes a confirmed import. Unsettled runs of this tab become void, because the imported save is a different progress.
func confirm_import() -> Dictionary:
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	var res: Dictionary = store.confirm_import()
	if bool(res["ok"]):
		_pending.clear()
		_unsettled.clear()
		_settled_memo.clear()
		_settled_order.clear()
		_seen_backlog.clear()
		_encounter_cache.clear()
		_mem_floor = -1
		_mem_floor_ms = 0
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func cancel_import() -> void:
	store.cancel_import()
