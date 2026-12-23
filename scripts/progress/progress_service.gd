extends RefCounted

# Single-player progress service: random AI challenges (issue, resume, abandon, settle), egg marks and hatching, co-op
# rewards, the Pokedex, team limits, and save export / import. Storage is in save_store.gd, egg rules in egg_rules.gd,
# opponents in pve_rules.gd and content in content_index.gd.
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
# Co-op claim inbox. A read-only tab cannot write the save, so it stores claims under separate keys; the writing tab merges
# them into the save and deletes them. The keys sit in the same localStorage as the save, which already holds
# pending_coop_results, so tokens are not exposed any further. Exports leave the inbox out.
const COOP_INBOX_PREFIX := "creature_arena.coop_inbox."
const COOP_INBOX_SLOTS := 16
const COOP_INBOX_POLL_SECONDS := 3.0
const ERR_UNSETTLED_PENDING := "unsettled_pending"  # a verified result is not on disk yet: retry saving before resuming, abandoning or switching difficulty
const SETTLE_ERRORS: Array[String] = [ERR_BAD_DIFFICULTY, ERR_NO_ENCOUNTER, ERR_SAVE_FAILED, ERR_UNKNOWN_BATTLE, ERR_NOT_VERIFIED, ERR_NOT_FINISHED, ERR_RUN_CLOSED, ERR_NOT_WON, ERR_NOT_REWARDABLE, ERR_BAD_REQUEST]
const TEAM_ERRORS: Array[String] = ["team_size", "unknown_family", "duplicate", "locked", "outside_adventure"]
# Write errors that can be retried later.
const RETRYABLE_ERRORS: Array[String] = ["unavailable", "write_failed", "quota_exceeded", "verify_failed", "backup_failed", "write_conflict"]
# Ways a seat can end that count as playing to the end.
const COOP_REWARD_REASONS: Array[String] = ["knockout", "time_limit"]
# Notices about the single writer (progress.notice.<kind>).
const NOTICE_OTHER_TAB := "other_tab_active"
const NOTICE_NO_PROTECTION := "no_tab_protection"
const SERVICE_NOTICES: Array[String] = [NOTICE_OTHER_TAB, NOTICE_NO_PROTECTION]
const READONLY_REFRESH_SECONDS := 3.0
# Clock: a step back larger than this many seconds is recorded once, as is wall time running ahead of monotonic time by more.
const ROLLBACK_TOLERANCE_SEC := 120
const FORWARD_JUMP_TOLERANCE_SEC := 600
# Minimum seconds between writes made only for the time floor, unless an egg has just finished.
const FLOOR_PERSIST_SEC := 300
# Local time this far behind the save's floor means the clock was corrected after being set to the future. The writer shifts
# hatch timers and continues with local time, instead of freezing them until the floor is reached.
const CLOCK_REBASE_SEC := 86400
const REBASE_RETRY_MS := 30000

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
	_maybe_rebase_clock()
	_drain_inbox()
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
	_maybe_rebase_clock()
	_maintain_floor()
	_inbox_timer += delta
	if _inbox_timer >= COOP_INBOX_POLL_SECONDS:
		_inbox_timer = 0.0
		_drain_inbox()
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
	var floor_unix: int = _observed_floor()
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


# ---------------------------------------------------------------- time (UTC, protected against stepping back)

func now_unix() -> int:
	return store.now_unix()


func _ticks_ms() -> int:
	return int(ticks.call()) if ticks.is_valid() else Time.get_ticks_msec()


# Reads the wall clock once, keeps the session maximum and records steps back or forward jumps.
func _observed_floor() -> int:
	var wall: int = now_unix()
	var t: int = _ticks_ms()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	# The writer shifted the save's floor back: drop our own future floor. Otherwise a read-only tab would show wrong times and a
	# tab that takes over would shift again.
	if _seen_saved_floor >= 0 and saved >= 0 and saved < _seen_saved_floor - CLOCK_REBASE_SEC:
		_mem_floor = -1
		_mem_floor_ms = 0
		_rollback_noted = false
	_seen_saved_floor = saved
	if saved >= 0 and wall < saved - ROLLBACK_TOLERANCE_SEC and not _rollback_noted:
		_rollback_noted = true
		_note_anomaly(EggRules.ANOMALY_ROLLBACK, wall - saved, maxi(saved, wall))
	if _last_wall >= 0:
		var jump: int = (wall - _last_wall) - int(floor(float(t - _last_ticks) / 1000.0))
		if jump > FORWARD_JUMP_TOLERANCE_SEC:
			_note_anomaly(EggRules.ANOMALY_FORWARD, jump, wall)
	# While local time is behind the floor, advance the floor by elapsed monotonic time so that timers do not freeze.
	if _mem_floor >= 0 and _last_ticks >= 0 and t > _last_ticks:
		_mem_floor_ms += t - _last_ticks
		_mem_floor += _mem_floor_ms / 1000
		_mem_floor_ms %= 1000
	_last_wall = wall
	_last_ticks = t
	var target: int = maxi(wall, saved)
	if target > _mem_floor:
		_mem_floor = target
		_mem_floor_ms = 0
	return _mem_floor


# Local time is more than CLOCK_REBASE_SEC behind the save's floor, so the clock was corrected. In one transaction the writer
# shifts eggs whose start lies in the future (keeping the time left; finished eggs stay finished) and resets the floor to
# local time. Only eggs with a future start move, so repeating this, after a takeover or a merge with an old backup, cannot
# shift an egg twice. Other tabs wait for the writer. A failed write is retried after REBASE_RETRY_MS, not every frame.
func _maybe_rebase_clock() -> void:
	if not is_writer() or not store.writable:
		return
	var wall: int = now_unix()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	if saved < 0 or wall >= saved - CLOCK_REBASE_SEC:
		return
	var t: int = _ticks_ms()
	if _rebase_failed_at >= 0 and t - _rebase_failed_at < REBASE_RETRY_MS:
		return
	var rebase := func(doc: Dictionary) -> Dictionary:
		var fl: int = EggRules.unix_of(doc.get("time_floor_utc", ""))
		if fl < 0 or wall >= fl - CLOCK_REBASE_SEC:
			return {"skip_write": true}
		var shift: int = wall - fl
		for e in EggRules.incubating(doc):
			var egg: Dictionary = e
			var st: int = EggRules.unix_of(egg.get("started_at_utc", ""))
			var rd: int = EggRules.unix_of(egg.get("ready_at_utc", ""))
			if st <= wall:
				continue  # already started by local time, or shifted before: keep the timer
			var d: int = mini(shift, wall - st)  # shift by the floor's error, but never past the present
			egg["started_at_utc"] = EggRules.iso_utc(maxi(0, st + d))
			if rd >= 0:
				egg["ready_at_utc"] = EggRules.iso_utc(maxi(0, rd + d))
		# A claim saved with a future time would never expire: clamp it to local time.
		var claims: Variant = doc.get("pending_coop_results", [])
		if claims is Array:
			for c in claims:
				if c is Dictionary and EggRules.unix_of((c as Dictionary).get("created_at_utc", "")) > wall:
					(c as Dictionary)["created_at_utc"] = EggRules.iso_utc(wall)
		doc["time_floor_utc"] = EggRules.iso_utc(wall)
		var list: Array = doc["time_anomalies"]
		list.append({"kind": EggRules.ANOMALY_REBASE, "at_utc": EggRules.iso_utc(wall), "delta_sec": shift})
		while list.size() > EggRules.MAX_ANOMALIES:
			list.pop_front()
		return {}
	var res: Dictionary = store.transact(rebase)
	if bool(res.get("ok", false)):
		_rebase_failed_at = -1
		_mem_floor = wall
		_mem_floor_ms = 0
		_seen_saved_floor = EggRules.unix_of(store.data.get("time_floor_utc", ""))
		_rollback_noted = false
		changed.emit()
	else:
		_rebase_failed_at = t


func _note_anomaly(kind: String, delta_sec: int, at_unix: int) -> void:
	_anomaly_backlog.append({"kind": kind, "at_utc": EggRules.iso_utc(at_unix), "delta_sec": delta_sec})
	while _anomaly_backlog.size() > EggRules.MAX_ANOMALIES:
		_anomaly_backlog.pop_front()


# "Now" for hatching: the latest of local time, the save's floor and the highest time seen in this session.
func now_floor() -> int:
	return _observed_floor()


# The writer saves the time floor now and then, and at once when an egg finishes, so a reload or a clock change cannot undo
# it. Failures are silent and retried later.
func _maintain_floor() -> void:
	if not is_writer() or not store.writable:
		return
	var now: int = now_floor()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	var due: bool = now - saved >= FLOOR_PERSIST_SEC
	if not due:
		for egg in EggRules.incubating(store.data):
			var ready: int = EggRules.unix_of((egg as Dictionary).get("ready_at_utc", ""))
			if ready > saved and ready <= now:
				due = true
	if not due or (_floor_persist_at >= 0 and now - _floor_persist_at < 30):
		return
	_floor_persist_at = now
	var anomalies: Array = _anomaly_backlog.duplicate()
	var res: Dictionary = store.transact(func(doc: Dictionary) -> Dictionary:
		if now <= EggRules.unix_of(doc.get("time_floor_utc", "")) and anomalies.is_empty():
			return {"skip_write": true}
		doc["time_floor_utc"] = EggRules.iso_utc(maxi(now, EggRules.unix_of(doc.get("time_floor_utc", ""))))
		var list: Array = doc["time_anomalies"]
		for a in anomalies:
			if not list.has(a):
				list.append(a)
		return {})
	if bool(res.get("ok", false)):
		for a in anomalies:
			_anomaly_backlog.erase(a)


# ---------------------------------------------------------------- AI challenges: difficulty and odds

func pve_difficulties() -> Array[String]:
	return EggRules.DIFFICULTIES.duplicate()


func quality_of(difficulty: String) -> int:
	return EggRules.quality_of(difficulty)


# Quality scores of the battles counted towards the next egg (length = egg_marks).
func pending_win_quality() -> Array:
	return EggRules.pending_quality_of(store.data).duplicate()


# Rarity odds for a quality sum of three battles (quality_weights), without the pity or empty-pool rules.
func egg_odds(quality_sum: int) -> Dictionary:
	return EggRules.odds_for(content, quality_sum)


# Odds if the next battle is won at this difficulty. With fewer than three battles, assumes the remaining ones are won at the
# same difficulty.
func next_egg_odds(difficulty: String) -> Dictionary:
	var pending: Array = pending_win_quality()
	var left: int = maxi(1, EggRules.MARKS_PER_EGG - pending.size())
	return egg_odds(EggRules.quality_sum(pending) + quality_of(difficulty) * left)


func pve_stats() -> Dictionary:
	var out := {}
	var stats: Variant = store.data.get("pve_stats", {})
	for d in EggRules.DIFFICULTIES:
		var e: Variant = (stats as Dictionary).get(d, {}) if stats is Dictionary else {}
		out[d] = {
			"wins": int((e as Dictionary).get("wins", 0)) if e is Dictionary else 0,
			"losses": int((e as Dictionary).get("losses", 0)) if e is Dictionary else 0,
			"abandons": int((e as Dictionary).get("abandons", 0)) if e is Dictionary else 0,
		}
	return out


# ---------------------------------------------------------------- AI challenges: opponents (PveRules)

func _rules():
	if pve_rules == null and not _pve_rules_tried:
		_pve_rules_tried = true
		if ResourceLoader.exists(PVE_RULES_PATH):
			pve_rules = load(PVE_RULES_PATH)
	return pve_rules


func _encounters() -> Dictionary:
	if pve_data.is_empty() and not _pve_data_tried:
		_pve_data_tried = true
		var r = _rules()
		if r != null:
			var res: Variant = r.load_data()
			if res is Dictionary and bool((res as Dictionary).get("ok", false)) and (res as Dictionary).get("data") is Dictionary:
				pve_data = (res as Dictionary)["data"]
				if content.developer_mode and pve_data.get("procedural") is Dictionary:
					pve_data["procedural"]["adventure_roster"] = Array(content.families)
	return pve_data


# Run seed from PveRules.run_seed. Equals the seed text in the save without depending on JSON number precision.
func _run_seed(player_id: String, seq: int) -> int:
	var r = _rules()
	return int(r.run_seed(player_id, seq)) if r != null else 0


# Seed text written when the run was issued. If missing or damaged, derives it again from player_id + seq.
func _seed_of(run: Dictionary) -> int:
	var t: String = str(run.get("seed", ""))
	if t != "" and t.is_valid_int():
		return int(t)
	return _run_seed(str(store.data.get("player_id", "")), int(run.get("seq", 0)))


# Rebuilds the opponent of a run. PveRules.pick is deterministic, so redraws with each possible avoided template until the
# template matches the issued one. If that template no longer exists after a content update, draws without avoiding any.
func _encounter_for(run: Dictionary) -> Dictionary:
	var r = _rules()
	var pdata := _encounters()
	if r == null or pdata.is_empty():
		return {}
	var rid: String = str(run.get("run_id", ""))
	var want: String = str(run.get("template_id", ""))
	var key := "%s:%s" % [rid, want]
	if _encounter_cache.has(key):
		return (_encounter_cache[key] as Dictionary).duplicate(true)
	var packed := str(run.get("encounter_json", ""))
	if packed != "":
		var saved: Variant = JSON.parse_string(packed)
		if saved is Dictionary and str(saved.get("template_id", "")) == want \
				and str(saved.get("difficulty", "")) == str(run.get("difficulty", "")):
			var solo: Variant = saved.get("solo", {})
			if solo is Dictionary and (solo as Dictionary).get("team", null) is Array \
					and ((solo as Dictionary)["team"] as Array).size() == 3 \
					and content.adventure_families_from(solo["team"]).size() == 3:
				_encounter_cache[key] = (saved as Dictionary).duplicate(true)
				return (saved as Dictionary).duplicate(true)
	var d: String = str(run.get("difficulty", ""))
	var seed_value: int = _seed_of(run)
	# The issued template still exists: rebuild from it directly, so changed weights or templates cannot replace the opponent.
	if want != "" and r.has_method("candidates") and r.has_method("encounter_for_template"):
		for t in r.candidates(pdata, d, "solo"):
			if t is Dictionary and str((t as Dictionary).get("id", "")) == want:
				var direct: Variant = r.encounter_for_template(pdata, t, "solo", seed_value)
				if direct is Dictionary and not (direct as Dictionary).is_empty():
					_encounter_cache[key] = (direct as Dictionary).duplicate(true)
					return (direct as Dictionary).duplicate(true)
	var avoid_list: Array = [""]
	var templates: Variant = pdata.get("templates", [])
	if templates is Array:
		for t in templates:
			if t is Dictionary and str((t as Dictionary).get("difficulty", "")) == d:
				avoid_list.append(str((t as Dictionary).get("id", "")))
	var found: Dictionary = {}
	for avoid in avoid_list:
		var enc: Variant = r.pick(pdata, d, "solo", seed_value, str(avoid))
		if enc is Dictionary and not (enc as Dictionary).is_empty():
			if found.is_empty():
				found = enc
			if want == "" or str((enc as Dictionary).get("template_id", "")) == want:
				found = enc
				break
	_encounter_cache[key] = found.duplicate(true)
	return found.duplicate(true)


# ---------------------------------------------------------------- AI challenges: issue / resume / abandon

func _active_run_raw() -> Dictionary:
	var v: Variant = store.data.get("active_run", null)
	return v if v is Dictionary else {}


# Active solo run, which survives a reload: {} or {run_id, difficulty, template_id, started_at_utc, encounter, seq, seed}.
func active_run() -> Dictionary:
	var run := _active_run_raw()
	if run.is_empty():
		return {}
	return {"run_id": str(run["run_id"]), "difficulty": str(run["difficulty"]), "template_id": str(run["template_id"]),
		"started_at_utc": str(run["started_at_utc"]), "encounter": _encounter_for(run), "seq": int(run["seq"]), "seed": _seed_of(run)}


func _begin_result(run: Dictionary, encounter: Dictionary, resumed: bool) -> Dictionary:
	var rid: String = str(run["run_id"])
	return {"ok": true, "error": "", "run_id": rid, "battle_id": rid, "difficulty": str(run["difficulty"]), "seed": _seed_of(run),
		"encounter": encounter, "player_team": get_team(), "resumed": resumed}


# Marks a run as one this tab can settle. Resuming clears the old binding so that a new battle core can be bound.
func _register(run: Dictionary) -> void:
	_pending[str(run["run_id"])] = {"difficulty": str(run["difficulty"]), "sim": null}


# Marks the active run as abandoned on a copy of the save, without a reward.
static func _abandon_in(doc: Dictionary) -> void:
	var ar: Variant = doc.get("active_run", null)
	if not ar is Dictionary:
		return
	var run: Dictionary = ar
	doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run.get("seq", 0)))
	doc["active_run"] = null
	_bump_stat(doc, str(run.get("difficulty", "")), "abandons")


static func _bump_stat(doc: Dictionary, difficulty: String, field: String) -> void:
	if not EggRules.is_difficulty(difficulty):
		return
	if not doc.get("pve_stats") is Dictionary:
		doc["pve_stats"] = {}
	var stats: Dictionary = doc["pve_stats"]
	if not stats.get(difficulty) is Dictionary:
		stats[difficulty] = {"wins": 0, "losses": 0, "abandons": 0}
	var e: Dictionary = stats[difficulty]
	e[field] = int(e.get(field, 0)) + 1


# Starts or resumes a challenge. An active run of the same difficulty is returned as is (resumed); one of another difficulty
# is abandoned first. A new run gets seq = pve_run_seq + 1, a random run_id, seed = PveRules.run_seed(player_id, seq), avoids
# the last template of that difficulty, and is saved before returning.
func begin_pve(difficulty: String) -> Dictionary:
	var fail := func(code: String) -> Dictionary:
		return {"ok": false, "error": code, "run_id": "", "battle_id": "", "difficulty": difficulty, "seed": 0, "encounter": {}, "player_team": get_team(), "resumed": false}
	if not is_writer():
		return fail.call(SaveStore.ERR_OTHER_TAB)
	if not EggRules.is_difficulty(difficulty):
		return fail.call(ERR_BAD_DIFFICULTY)
	var r = _rules()
	var pdata := _encounters()
	if r == null or pdata.is_empty():
		return fail.call(ERR_NO_ENCOUNTER)
	if get_team().size() != ContentIndex.TEAM_SIZE:
		return fail.call("team_size")
	if not _flush_unsettled():
		return fail.call(ERR_UNSETTLED_PENDING)
	var cur := _active_run_raw()
	if not cur.is_empty() and str(cur["difficulty"]) == difficulty:
		var enc := _encounter_for(cur)
		if not enc.is_empty():
			_register(cur)
			return _begin_result(cur, enc, true)
	var new_run_id: String = store.new_id()
	var started: String = EggRules.iso_utc(now_floor())
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("difficulty", "")) == difficulty and not _encounter_for(ar).is_empty():
			# A run of the same difficulty was merged in, just issued by another tab: resume it.
			return {"skip_write": true, "run": (ar as Dictionary).duplicate(true), "resumed": true}
		_abandon_in(doc)
		var seq: int = int(doc.get("pve_run_seq", 0)) + 1
		var pid: String = str(doc.get("player_id", ""))
		var seed_value: int = int(r.run_seed(pid, seq))
		var last: Dictionary = doc["last_template"]
		var enc: Variant = r.pick(pdata, difficulty, "solo", seed_value, str(last.get(difficulty, "")))
		if not enc is Dictionary or (enc as Dictionary).is_empty():
			return {"abort": ERR_NO_ENCOUNTER}
		var tid: String = str((enc as Dictionary).get("template_id", ""))
		var run := {"run_id": new_run_id, "seq": seq, "difficulty": difficulty, "seed": str(seed_value), "template_id": tid, "started_at_utc": started}
		if pdata.has("procedural"):
			run["encounter_json"] = JSON.stringify(enc)
		doc["active_run"] = run
		doc["pve_run_seq"] = seq
		if EggRules.is_safe_id(tid):
			last[difficulty] = tid
		return {"run": run.duplicate(true), "resumed": false, "encounter": (enc as Dictionary).duplicate(true)}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		if code == SaveStore.ERR_OTHER_TAB or code == ERR_NO_ENCOUNTER:
			return fail.call(code)
		var out: Dictionary = fail.call(ERR_SAVE_FAILED)
		out["save_error"] = code
		out["retryable"] = is_retryable(code)
		return out
	var rr: Dictionary = res["result"]
	var run_out: Dictionary = rr["run"]
	var enc_out: Dictionary = rr["encounter"] if rr.has("encounter") else _encounter_for(run_out)
	_encounter_cache["%s:%s" % [str(run_out["run_id"]), str(run_out["template_id"])]] = enc_out.duplicate(true)
	# Runs abandoned by switching difficulty can no longer settle.
	for rid in _pending.keys():
		if str(rid) != str(run_out["run_id"]) and not _unsettled.has(rid):
			_pending.erase(rid)
	_register(run_out)
	return _begin_result(run_out, enc_out, bool(rr.get("resumed", false)))


# Abandons the active run: no reward, abandons +1.
func abandon_pve() -> Dictionary:
	if not is_writer():
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB}
	if not _flush_unsettled():
		return {"ok": false, "error": ERR_UNSETTLED_PENDING}
	var rid: String = str(_active_run_raw().get("run_id", ""))
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		if not doc.get("active_run", null) is Dictionary:
			return {"skip_write": true}
		_abandon_in(doc)
		return {})
	if bool(res["ok"]) and rid != "":
		_pending.erase(rid)
		_unsettled.erase(rid)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- AI challenges: settlement

# Registers the local battle core of a run, once per issue or resume. settle_pve accepts only this instance's result.
func bind_battle(run_id: String, sim: Object) -> bool:
	if not _pending.has(run_id) or sim == null or not accepted_sim_scripts.has(sim.get_script()):
		return false
	var entry: Dictionary = _pending[run_id]
	if entry["sim"] != null:
		return false
	entry["sim"] = weakref(sim)
	return true


# Result of the battle core. The 1v1 player seat is on team A; cores without winner_team report `winner`.
static func is_player_win(sim: Object) -> bool:
	if sim == null or not ("is_over" in sim) or not bool(sim.get("is_over")):
		return false
	if "winner_team" in sim and str(sim.get("winner_team")) != "":
		return str(sim.get("winner_team")) == "A"
	return "winner" in sim and str(sim.get("winner")) == "player"


func _settle_result(run_id: String, difficulty: String) -> Dictionary:
	return {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "mark_gained": false, "egg_marks": egg_marks(),
		"pending_quality": pending_win_quality(), "quality": quality_of(difficulty) if EggRules.is_difficulty(difficulty) else 0, "egg": {},
		"source_id": EggRules.pve_source(run_id) if run_id != "" else "", "kind": KIND_PVE, "difficulty": difficulty, "run_id": run_id, "battle_id": run_id,
		"already_settled": false, "dex_form": "", "dex_complete": false, "rewards": []}


# Settles a challenge from the core registered with bind_battle. A loss also clears active_run (losses +1). If saving fails,
# returns retryable = true and queues the result (retry_unsettled / retry_save); retries reward it only once.
func settle_pve(run_id: String, sim: Object) -> Dictionary:
	var diff: String = str((_pending.get(run_id, {}) as Dictionary).get("difficulty", "")) if _pending.get(run_id, null) is Dictionary else ""
	var out := _settle_result(run_id, diff)
	if run_id == "":
		out["error"] = ERR_BAD_REQUEST
		return out
	if _settled_memo.has(run_id):
		var memo: Dictionary = (_settled_memo[run_id] as Dictionary).duplicate(true)
		memo["already"] = true
		memo["already_settled"] = true
		memo["mark_gained"] = false
		memo["dex_form"] = ""
		memo["dex_complete"] = false
		memo["rewards"] = []
		return memo
	var entry: Variant = _pending.get(run_id, null)
	if not entry is Dictionary:
		var src := EggRules.pve_source(run_id)
		if EggRules.is_rewarded(store.data, src):
			# A win settled before the reload: report it, do not reward again.
			_fill_already(out, store.data, src)
			return out
		out["error"] = ERR_UNKNOWN_BATTLE
		return out
	var ref: Variant = (entry as Dictionary)["sim"]
	if not ref is WeakRef or (ref as WeakRef).get_ref() != sim or sim == null:
		out["error"] = ERR_NOT_VERIFIED
		return out
	if not ("is_over" in sim) or not bool(sim.get("is_over")):
		out["error"] = ERR_NOT_FINISHED
		return out
	return _settle_verified(run_id, is_player_win(sim), diff)


func _fill_already(out: Dictionary, doc: Dictionary, src: String) -> void:
	var diffs: Variant = doc.get("rewarded_difficulty", {})
	var d: String = str((diffs as Dictionary).get(src, out.get("difficulty", ""))) if diffs is Dictionary else str(out.get("difficulty", ""))
	var reward := _pve_reward_record(doc, src)
	out["ok"] = true
	out["won"] = bool(reward.get("won", true))
	out["already"] = true
	out["already_settled"] = true
	out["difficulty"] = d
	out["quality"] = quality_of(d) if out["won"] else 0
	out["egg"] = EggRules.public_egg(EggRules.egg_for_source(doc, src), now_floor())


static func _pve_reward_record(doc: Dictionary, source: String) -> Dictionary:
	return (doc.get("rewarded_pve_results", {}) as Dictionary).get(source, {})


func _reveal_dex_entry(doc: Dictionary, source: String) -> String:
	var known := {}
	for fid in doc["seen"] + _seen_backlog:
		known[fid] = true
	for family in doc["unlocked"]:
		for fid in content.forms_of_family(family):
			known[fid] = true
	var missing: Array[String] = []
	for form in content.forms:
		var id: String = form["id"]
		if not known.has(id):
			missing.append(id)
	if missing.is_empty():
		return ""
	var rng := EggRules.DigestRng.new("%s:dex:%s" % [doc["player_id"], source])
	var revealed := missing[EggRules.pick_index(rng.next_unit(), missing.size())]
	(doc["seen"] as Array).append(revealed)
	return revealed


# Writes a verified result to the latest save. Only active_run can settle; if this tab's unconfirmed write did reach the disk,
# its result is reported now.
func _settle_verified(run_id: String, won: bool, difficulty: String) -> Dictionary:
	var out := _settle_result(run_id, difficulty)
	out["won"] = won
	var src := EggRules.pve_source(run_id)
	var at: String = EggRules.iso_utc(now_floor())
	var confirmed: Dictionary = store.data
	# This tab tried to save this run before. A reward found in storage is then our own unconfirmed write: report it once.
	var attempted: bool = _unsettled.has(run_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("run_id", "")) == run_id:
			var run: Dictionary = ar
			var d: String = str(run["difficulty"])
			doc["active_run"] = null
			doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run["seq"]))
			_bump_stat(doc, d, "wins" if won else "losses")
			var encounter := _encounter_for(run)
			var solo: Variant = encounter.get("solo", {})
			var opponents: Array = (solo as Dictionary).get("team", []) if solo is Dictionary else []
			var aw: Dictionary = EggRules.award_win(doc, src, d, content, at, opponents, won)
			var dex_form := ""
			if bool(aw["gained"]):
				dex_form = _reveal_dex_entry(doc, src)
				(doc["rewarded_pve_results"] as Dictionary)[src] = {"won": won, "dex_form": dex_form}
				var show: Array = doc["unannounced_rewards"]
				if not show.has(src):
					show.append(src)
			return {"won": won, "difficulty": d, "mark_gained": bool(aw["gained"]), "egg_marks": int(aw["egg_marks"]),
				"dex_form": dex_form, "dex_complete": dex_form.is_empty(),
				"pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
		if EggRules.is_rewarded(doc, src):
			# Already rewarded: either our unconfirmed write, reported now once, or a repeated settlement (possibly by another tab).
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var result := _pve_reward_record(doc, src)
			var recorded_win := bool(result.get("won", true))
			var dex_form := str(result.get("dex_form", ""))
			var r := {"won": recorded_win, "difficulty": dd, "already": not ours, "mark_gained": ours, "egg_marks": int(doc.get("egg_marks", 0)),
				"dex_form": dex_form if ours else "", "dex_complete": ours and not result.is_empty() and dex_form.is_empty(),
				"pending_quality": EggRules.pending_quality_of(doc).duplicate(), "quality": quality_of(dd) if recorded_win else 0, "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours:
				r["skip_write"] = true
			return r
		if not won:
			# A loss whose run is no longer active (recorded, abandoned or replaced): nothing left to record.
			return {"skip_write": true, "won": false, "difficulty": difficulty}
		return {"abort": ERR_RUN_CLOSED}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		if out["retryable"]:
			_unsettled[run_id] = {"won": won, "difficulty": difficulty}
		else:
			# Not retryable (run closed, save replaced or read-only because it is newer): this result is void.
			_unsettled.erase(run_id)
			_pending.erase(run_id)
		return out
	_pending.erase(run_id)
	_unsettled.erase(run_id)
	var r2: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r2.get("won", won))
	out["already"] = bool(r2.get("already", false))
	out["already_settled"] = out["already"]
	out["difficulty"] = str(r2.get("difficulty", difficulty))
	out["quality"] = int(r2.get("quality", quality_of(str(out["difficulty"]))))
	out["mark_gained"] = bool(r2.get("mark_gained", false))
	out["egg_marks"] = int(r2.get("egg_marks", egg_marks()))
	out["pending_quality"] = (r2.get("pending_quality", pending_win_quality()) as Array).duplicate()
	var egg: Dictionary = r2.get("egg", {})
	out["egg"] = EggRules.public_egg(egg, now_floor())
	out["dex_form"] = str(r2.get("dex_form", ""))
	out["dex_complete"] = bool(r2.get("dex_complete", false))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"], "dex_form": out["dex_form"]}] if out["mark_gained"] else []
	_remember_settled(run_id, out)
	return out


func _remember_settled(run_id: String, out: Dictionary) -> void:
	_settled_memo[run_id] = out.duplicate(true)
	_settled_order.append(run_id)
	while _settled_order.size() > MAX_SETTLED_MEMO:
		_settled_memo.erase(_settled_order.pop_front())


func has_unsettled() -> bool:
	return not _unsettled.is_empty()


# Retries verified results that are not saved yet; returns false if any remain. Until then, resuming, abandoning or
# switching difficulty would overwrite or lose a verified result.
func _flush_unsettled() -> bool:
	if _unsettled.is_empty():
		return true
	retry_unsettled()
	return _unsettled.is_empty()


func retry_unsettled() -> Array:
	var results: Array = []
	for rid in _unsettled.keys():
		var u: Dictionary = _unsettled[rid]
		results.append(_settle_verified(str(rid), bool(u["won"]), str(u["difficulty"])))
	return results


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
		var result := _pve_reward_record(store.data, str(rid))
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


# ---------------------------------------------------------------- co-op rewards (client side)

func _coop_id(v: Variant) -> String:
	return str(v) if v is String and EggRules.is_safe_id(str(v)) else ""


# Saves the claim as soon as `start` arrives, so the result can be fetched after a reload or crash.
# info: {room_id, battle_id, seat, difficulty, claim_token}; any other field, such as a session token, is ignored.
var coop_inbox_imported := 0  # claims the writer has imported from the inbox so far; app_main uses it to trigger fetching them
var _inbox_timer := 0.0


func remember_coop_claim(info: Dictionary) -> Dictionary:
	var token: Variant = info.get("claim_token", "")
	if not (token is String and EggRules.is_claim_token(str(token))):
		return {"ok": false, "error": ERR_BAD_REQUEST}
	if not is_writer():
		# Read-only tab: leave the claim for the writing tab, so it survives closing this page.
		var boxed := _inbox_write(info)
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB, "inboxed": boxed}
	for p in store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == str(token):
			return {"ok": true, "error": ""}
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": str(token), "room_id": _coop_id(info.get("room_id", "")), "stage_id": "", "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else "", "created_at_utc": EggRules.iso_utc(now_floor()), "settled": false}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for p in list:
			if str((p as Dictionary).get("claim_token", "")) == str(token):
				return {"skip_write": true}
		list.append(entry.duplicate())
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func _inbox_key(i: int) -> String:
	return "%s%d" % [COOP_INBOX_PREFIX, i]


# Writes to the inbox: the token's hash picks a slot, then linear probing. The same token already there counts as success.
func _inbox_write(info: Dictionary) -> bool:
	var backend = store.backend
	if backend == null:
		return false
	var token := str(info.get("claim_token", ""))
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": token, "room_id": _coop_id(info.get("room_id", "")), "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else ""}
	var start: int = absi(token.hash()) % COOP_INBOX_SLOTS
	for k in COOP_INBOX_SLOTS:
		var key := _inbox_key((start + k) % COOP_INBOX_SLOTS)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)):
			return false
		var text: String = str(r.get("text", ""))
		if text.contains(token):
			return true
		if text == "":
			return str(backend.write(key, JSON.stringify(entry))) == ""
	return false


# Writer: merges inbox claims into the save (remember_coop_claim is idempotent), deletes their slots and returns the count.
func _drain_inbox() -> int:
	var backend = store.backend
	if backend == null or not is_writer() or not store.writable:
		return 0
	var n := 0
	for i in COOP_INBOX_SLOTS:
		var key := _inbox_key(i)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)) or str(r.get("text", "")) == "":
			continue
		var parsed: Variant = JSON.parse_string(str(r.get("text", "")))
		if not parsed is Dictionary or not EggRules.is_claim_token(str((parsed as Dictionary).get("claim_token", ""))):
			backend.remove(key)
			continue
		if bool(remember_coop_claim(parsed as Dictionary).get("ok", false)):
			backend.remove(key)
			n += 1
	if n > 0:
		coop_inbox_imported += n
	return n


# Locally saved co-op claims. At startup, settled = false ones are fetched with POST /api/coop/result and passed to
# settle_coop; settled = true ones only need POST /api/coop/ack and then ack_coop_claim. No session tokens or tickets.
func pending_coop_claims() -> Array:
	var out: Array = []
	for p in store.data.get("pending_coop_results", []):
		out.append((p as Dictionary).duplicate())
	return out


# Deletes a claim after the server confirms it removed the result, or says the claim is invalid or expired.
func ack_coop_claim(claim_token: String) -> Dictionary:
	var has := false
	for p in store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == claim_token:
			has = true
	if not has:
		return {"ok": true, "error": ""}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for i in range(list.size() - 1, -1, -1):
			if str((list[i] as Dictionary).get("claim_token", "")) == claim_token:
				list.remove_at(i)
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# Settles a co-op challenge. result is the server's coop_result plus this seat's claim_token:
# {room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable,
# finished_at_utc, claim_token}
# Rewards only winner_team == "A" with reason knockout or time_limit and rewardable == true; forfeited or disconnected never.
# Quality comes from result.difficulty (invalid -> no reward, reason bad_difficulty). The source is coop:<battle_id> in
# each player's own save.
# Idempotent: a claim marked settled or a rewarded source returns `already`. Results without a reward also return ok with a
# reason and mark the claim settled, after which the room client sends the ack. A failed write is retryable and keeps the
# claim.
# Returns {ok, error, retryable, won, already, already_settled, mark_gained, egg_marks, pending_quality, quality, egg,
# source_id, reason, difficulty, kind, rewards}.
func settle_coop(result: Dictionary) -> Dictionary:
	var battle_id: String = _coop_id(result.get("battle_id", ""))
	var diff_raw: Variant = result.get("difficulty", "")
	var difficulty: String = str(diff_raw) if EggRules.is_difficulty(diff_raw) else ""
	var src: String = EggRules.coop_source(battle_id) if battle_id != "" else ""
	var out := {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "already_settled": false, "mark_gained": false,
		"egg_marks": egg_marks(), "pending_quality": pending_win_quality(), "quality": quality_of(difficulty), "egg": {}, "source_id": src,
		"reason": "", "difficulty": difficulty, "kind": KIND_COOP, "rewards": [], "battle_id": battle_id, "first_clear": false}
	if battle_id == "" or not result.get("winner_team", "") is String:
		out["error"] = ERR_BAD_REQUEST
		return out
	var token: String = str(result.get("claim_token", "")) if result.get("claim_token", "") is String and EggRules.is_claim_token(str(result.get("claim_token", ""))) else ""
	var forfeited := false
	for key in ["forfeited", "disconnected", "seat_forfeited"]:
		if result.get(key, false) is bool and bool(result.get(key, false)):
			forfeited = true
	var seat_reason: Variant = result.get("reason", "")
	var rewardable: bool = result.get("rewardable", false) is bool and bool(result.get("rewardable", false))
	var won: bool = str(result["winner_team"]) == "A"
	var reason := ""
	if not won:
		reason = ERR_NOT_WON
	elif forfeited or not rewardable or not (seat_reason is String and COOP_REWARD_REASONS.has(str(seat_reason))):
		reason = ERR_NOT_REWARDABLE
	elif difficulty == "":
		reason = ERR_BAD_DIFFICULTY
	var finished: Variant = result.get("finished_at_utc", "")
	var finished_unix: int = EggRules.unix_of(finished)
	var at: String = str(finished) if finished_unix >= 0 and finished_unix <= now_floor() + 86400 else EggRules.iso_utc(now_floor())
	var confirmed: Dictionary = store.data
	var attempted: bool = _coop_attempted.has(battle_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		var matched := false
		var was_settled := false
		var touched := false
		for p in list:
			var pd: Dictionary = p
			if (token != "" and str(pd.get("claim_token", "")) == token) or str(pd.get("battle_id", "")) == battle_id:
				matched = true
				if bool(pd.get("settled", false)):
					was_settled = true
				else:
					touched = true
				pd["settled"] = true
				if str(pd.get("battle_id", "")) == "":
					pd["battle_id"] = battle_id
				if str(pd.get("difficulty", "")) == "" and difficulty != "":
					pd["difficulty"] = difficulty
		if not matched and token != "":
			touched = true
			list.append({"claim_token": token, "room_id": _coop_id(result.get("room_id", "")), "stage_id": "", "battle_id": battle_id,
				"seat": _coop_id(result.get("seat", "")), "difficulty": difficulty, "created_at_utc": at, "settled": true})
		if EggRules.is_rewarded(doc, src):
			# Already rewarded: our unconfirmed write, reported now once, or a repeated settlement (reconnect, fetched again).
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var r := {"won": true, "already": not ours, "mark_gained": ours, "difficulty": dd, "quality": quality_of(dd), "reason": "",
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours and not touched:
				r["skip_write"] = true
			return r
		if was_settled:
			# The claim was settled long ago, without a reward or with a record that has left the recent list: do not reward again.
			var r2 := {"won": won and reason == "", "already": true, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r2["skip_write"] = true
			return r2
		if reason != "":
			var r3 := {"won": won and reason == "", "already": false, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r3["skip_write"] = true
			return r3
		var aw: Dictionary = EggRules.award_win(doc, src, difficulty, content, at)
		if bool(aw["gained"]):
			var show: Array = doc["unannounced_rewards"]
			if not show.has(src):
				show.append(src)
		return {"won": true, "already": false, "mark_gained": bool(aw["gained"]), "difficulty": difficulty, "reason": "",
			"egg_marks": int(aw["egg_marks"]), "pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		out["reason"] = reason
		if out["retryable"]:
			_coop_attempted[battle_id] = true
		return out
	_coop_attempted.erase(battle_id)
	var r4: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r4.get("won", false))
	out["already"] = bool(r4.get("already", false))
	out["already_settled"] = out["already"]
	out["mark_gained"] = bool(r4.get("mark_gained", false))
	out["difficulty"] = str(r4.get("difficulty", difficulty))
	out["quality"] = quality_of(str(out["difficulty"]))
	out["egg_marks"] = int(r4.get("egg_marks", egg_marks()))
	out["pending_quality"] = (r4.get("pending_quality", pending_win_quality()) as Array).duplicate()
	out["egg"] = EggRules.public_egg(r4.get("egg", {}), now_floor())
	out["reason"] = str(r4.get("reason", reason))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"]}] if out["mark_gained"] else []
	return out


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
