extends RefCounted

# Single-player save storage: write order, corruption fallback, multi-tab protection, loading, and export / import.
# The document itself (fields, validation, migrations, merging) is defined in save_document.gd.
#
# MAIN_KEY holds the save and BACKUP_KEY the latest copy that passed validation.
# Writing (transact):
# Read the main save. If another tab changed it (higher revision, or same revision with an unknown write_id), merge within
# the same lineage or adopt it if the lineage differs. If it is our own unconfirmed write, continue from it.
# -> If memory holds a new save that was never written and the main save is missing or corrupt, check the backup first; a
# valid backup wins and is never overwritten by a new save.
# -> Apply the change to a copy -> serialize -> write the main key -> read back (text, parse, fields, revision).
# -> Before the backup is written, read it: if another writer committed meanwhile, include that and redo the transaction.
# -> Write the backup and read it back -> only then update memory and return success.
# Main key fails: try to restore the previous text, return an error and keep the last confirmed state in memory.
# Backup fails: roll back the main key and return an error. If that fails too, the main save already holds the new content,
# which counts as committed with the warning backup_failed (see exclusive_writer).
# Reading (load_save):
# Main save valid -> use it and repair an outdated backup. Main missing or corrupt with a valid backup -> use the backup
# (restored_from_backup). Backup unreadable -> read-only, never reset. Both corrupt -> quarantine the originals under
# CORRUPT_KEY and, only once that is confirmed, start anew (reset_corrupt). Neither exists -> new save, migrating version 0
# data if present. A newer schema_version -> read-only: no overwriting, no export.
# Times are stored in UTC (with Z) and the clock can be injected.

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const SaveDocument := preload("res://scripts/progress/save_document.gd")

const SCHEMA_VERSION := SaveDocument.SCHEMA_VERSION
const UNKNOWN_TIME := SaveDocument.UNKNOWN_TIME
const DOC_KEYS := SaveDocument.DOC_KEYS

const EXPORT_FORMAT := "creature-arena-save-export"
const MAIN_KEY := "creature_arena.save.v1"
const BACKUP_KEY := "creature_arena.save.v1.backup"
const CORRUPT_KEY := "creature_arena.save.v1.corrupt"
const PROBE_KEY := "creature_arena.save.probe"
# Data of the roster preview (version 0): one team and the settings.
const LEGACY_TEAM_KEY := "creature_arena.solo_team"
const LEGACY_TEAM_PATH := "user://solo_team.json"
const LEGACY_SETTINGS_KEY := "creature_arena.settings"
const MAX_IMPORT_BYTES := 1024 * 1024  # history grows with play time and is not cut, so allow 1 MB
const MAX_TRANSACT_ATTEMPTS := 3
const MAX_QUARANTINE_ENTRIES := 4

# Kinds of notices (UI text: progress.notice.<kind>).
const NOTICE_RESTORED := "restored_from_backup"
const NOTICE_RESET := "reset_corrupt"
const NOTICE_UNAVAILABLE := "storage_unavailable"
const NOTICE_NEWER := "newer_version"
const NOTICE_MIGRATED := "migrated_legacy"
const NOTICE_MERGED := "merged"
const NOTICE_REPLACED := "replaced"
const NOTICE_SAVE_FAILED := "save_failed"
const NOTICE_BACKUP_FAILED := "backup_failed"
const NOTICES: Array[String] = [NOTICE_RESTORED, NOTICE_RESET, NOTICE_UNAVAILABLE, NOTICE_NEWER, NOTICE_MIGRATED, NOTICE_MERGED, NOTICE_REPLACED, NOTICE_SAVE_FAILED, NOTICE_BACKUP_FAILED]

# Write errors (UI text: progress.save.error.<code>).
const ERR_UNAVAILABLE := "unavailable"
const ERR_WRITE := "write_failed"
const ERR_QUOTA := "quota_exceeded"
const ERR_VERIFY := "verify_failed"
const ERR_BACKUP := "backup_failed"
const ERR_NEWER := "newer_version"
const ERR_REPLACED := "save_replaced"
const ERR_CONFLICT := "write_conflict"  # concurrent write detected and no attempts left; can be retried
const ERR_OTHER_TAB := "other_tab_active"  # another tab is the writer; this one neither reads nor writes the main and backup keys
const WRITE_ERRORS: Array[String] = [ERR_UNAVAILABLE, ERR_WRITE, ERR_QUOTA, ERR_VERIFY, ERR_BACKUP, ERR_NEWER, ERR_REPLACED, ERR_CONFLICT, ERR_OTHER_TAB]
# Import errors (progress.import.error.<code>).
const IMPORT_ERRORS: Array[String] = ["empty", "too_large", "bad_json", "bad_format", "version_too_new", "bad_version", "checksum_mismatch", "bad_payload"]

var backend = null  # an implementation from storage_backends.gd or a test stand-in
var content = null                 # content_index.gd
var clock: Callable  # () -> int Unix seconds (UTC); system time if invalid
var id_source: Callable  # () -> String of 32 hex digits; Crypto random if invalid
var data: Dictionary = {}  # last confirmed or freshly loaded save
var baseline_revision := -1  # revision this tab loaded or last wrote successfully
var writable := true
var readonly_reason := ""
var last_error := ""
var notices: Array[String] = []  # notices since loading; the UI clears them after showing
var pending_import: Dictionary = {}
var _fresh_unpersisted := false  # `data` is a new save that was never written and must not replace a valid backup
var _last_attempt_write_id := ""  # write_id of this tab's last attempt on the main key, possibly unconfirmed
var _quarantined: Dictionary = {}  # corrupt texts already quarantined in this session (SHA-256 -> true)
var _failed_write_ids: Dictionary = {}  # write_ids this tab wrote and then judged failed; not another writer's commit when found in the backup
var _absorbed_write_ids: Dictionary = {}  # other writers' commits already merged into this tab; no need to merge again
var _max_seen_revision := -1  # highest revision ever read; new writes never go below it
# Single-writer gate: when it returns false, transact returns other_tab_active without touching the main and backup keys
# (see writer_lock.gd).
var writer_gate: Callable
# Whether a lock guarantees that this is the only writer (Web Locks or desktop). Only then may "backup and rollback both
# failed" count as committed. With several possible writers nobody else could notice that state, so it must be a retryable
# error rather than a success that gets silently overwritten.
var exclusive_writer := true


func _init(p_backend = null, p_content = null, p_clock: Callable = Callable(), p_id_source: Callable = Callable()) -> void:
	backend = p_backend
	content = p_content if p_content != null else ContentIndex.load_default()
	clock = p_clock
	id_source = p_id_source


# ---------------------------------------------------------------- time and ids

func now_unix() -> int:
	return int(clock.call()) if clock.is_valid() else int(Time.get_unix_time_from_system())


func now_iso() -> String:
	return iso_utc(now_unix())


static func iso_utc(unix: int) -> String:
	return SaveDocument.iso_utc(unix)


static func is_utc_iso(text: String) -> bool:
	return SaveDocument.is_utc_iso(text)


static func earlier_time(a: String, b: String) -> String:
	return SaveDocument.earlier_time(a, b)


static func too_deep(v: Variant, limit: int = SaveDocument.MAX_DOC_DEPTH) -> bool:
	return SaveDocument.too_deep(v, limit)


func new_id() -> String:
	if id_source.is_valid():
		return str(id_source.call())
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func sha256_hex(text: String) -> String:
	return SaveDocument.sha256_hex(text)


static func is_hex(text: String, length: int) -> bool:
	return SaveDocument.is_hex(text, length)


# ---------------------------------------------------------------- document: create, validate, migrate, sanitize, serialize

func fresh_doc() -> Dictionary:
	var pid := new_id()
	return sanitize({
		"format": SaveDocument.FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": pid,
		"lineage": new_id(),
		"write_id": "",
		"revision": 0,
		"updated_at": now_iso(),
		"unlocked": [],
		"seen": [],
		"stage_clears": {},
		"claimed_rewards": [],
		"settled_battles": [],
		"unannounced_rewards": [],
		"team": [],
		"online_team": [],
		"settings": {},
		"egg_marks": 0,
		"egg_awards_count": 0,
		"eggs": [],
		"claimed_egg_sources": [],
		"incubator_egg_id": null,
		"rare_drought": 0,
		"time_floor_utc": now_iso(),
		"time_anomalies": [],
		"pending_coop_results": [],
		"tips_shown": [],
		"legacy_v1": false,
		"pending_win_quality": [],
		"pending_encounter_families": [],
		"pve_run_seq": 0,
		"pve_settled_seq": 0,
		"active_run": null,
		"last_template": {},
		"rewarded_run_ids": [],
		"rewarded_difficulty": {},
		"pve_stats": {},
		"legacy_v2": false,
	}, content)


static func validate(doc: Variant) -> String:
	return SaveDocument.validate(doc)


static func migrate(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	return SaveDocument.migrate(doc, ctx)


static func project_known(doc: Dictionary) -> Dictionary:
	return SaveDocument.project_known(doc)


static func sanitize(doc: Dictionary, idx) -> Dictionary:
	return SaveDocument.sanitize(doc, idx)


static func repair_team(team: Array, unlocked: Array, idx) -> Array:
	return SaveDocument.repair_team(team, unlocked, idx)


static func sanitize_settings(raw: Variant) -> Dictionary:
	return SaveDocument.sanitize_settings(raw)


static func serialize(doc: Dictionary) -> String:
	return SaveDocument.serialize(doc)


# Parses stored text: {ok, doc, error, from_version}, error being missing / corrupt / newer_version.
func decode(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {"ok": false, "doc": {}, "error": "missing", "from_version": -1}
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	var raw: Dictionary = json.data
	var ver: Variant = raw.get("schema_version", null)
	if not SaveDocument.is_uint(ver):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	if int(ver) > SCHEMA_VERSION:
		return {"ok": false, "doc": {}, "error": ERR_NEWER, "from_version": int(ver)}
	var fmt: Variant = raw.get("format", "")
	if int(ver) >= 1 and not (fmt is String and fmt == SaveDocument.FORMAT):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	var mig := migrate(raw, _migration_ctx())
	if not bool(mig["ok"]):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	var doc: Dictionary = mig["doc"]
	if validate(doc) != "":
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	return {"ok": true, "doc": sanitize(doc, content), "error": "", "from_version": int(mig["from_version"])}


func _migration_ctx() -> Dictionary:
	return {"content": content, "player_id": new_id(), "now": now_iso()}


static func merge(stored: Dictionary, mine: Dictionary, idx = null) -> Dictionary:
	return SaveDocument.merge(stored, mine, idx)


# ---------------------------------------------------------------- reading and writing storage

# Reads a slot; state is ok / missing / corrupt / newer / error.
func _read_slot(key: String) -> Dictionary:
	var res: Dictionary = backend.read(key) if backend != null else {"ok": false, "text": "", "error": ERR_UNAVAILABLE}
	if not bool(res.get("ok", false)):
		return {"state": "error", "doc": {}, "text": "", "from_version": -1}
	var text: String = str(res.get("text", ""))
	var dec := decode(text)
	if bool(dec["ok"]):
		return {"state": "ok", "doc": dec["doc"], "text": text, "from_version": int(dec["from_version"])}
	var err: String = str(dec["error"])
	var state := "missing" if err == "missing" else ("newer" if err == ERR_NEWER else "corrupt")
	return {"state": state, "doc": {}, "text": text, "from_version": int(dec["from_version"])}


func _write_checked(key: String, text: String, revision: int) -> String:
	var err: String = str(backend.write(key, text))
	if err != "":
		return err
	var back: Dictionary = backend.read(key)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != text:
		return ERR_VERIFY
	var dec := decode(text)
	if not bool(dec["ok"]) or int((dec["doc"] as Dictionary)["revision"]) != revision:
		return ERR_VERIFY
	return ""


# Rolls back the main key, only if it still holds our write (write_id = wid). Restores the union of all trusted snapshots
# (main save before the write, current backup; never our failed write) under a new write_id. With several writers a single
# snapshot could be outdated and erase someone else's commit. If the backup holds our failed write, it is rewritten as
# well so that the next load does not merge it back.
# Returns rolled_back / not_ours (no longer our write, unreadable, or no trusted snapshot) / stuck (cannot be rewritten).
func _rollback(our_text: String, wid: String, prev_text: String) -> String:
	var cur: Dictionary = backend.read(MAIN_KEY)
	if not bool(cur.get("ok", false)) or str(cur.get("text", "")) != our_text:
		return "not_ours"
	var snapshots: Array = []
	if prev_text != "":
		var pd := decode(prev_text)
		if bool(pd["ok"]) and not _is_own_failed(str((pd["doc"] as Dictionary).get("write_id", "")), wid):
			snapshots.append(pd["doc"])
	var bk := _read_slot(BACKUP_KEY)
	var backup_is_ours := false
	if bk["state"] == "ok":
		var bdoc: Dictionary = bk["doc"]
		backup_is_ours = _is_own_failed(str(bdoc.get("write_id", "")), wid)
		if not backup_is_ours:
			snapshots.append(bdoc)
	var target := ""
	if snapshots.is_empty():
		if prev_text != "":
			# Only our own failed write is left: leave it and report the failure.
			return "not_ours"
	else:
		snapshots.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["revision"]) > int(y["revision"]))
		var union: Dictionary = snapshots[0]
		for i in range(1, snapshots.size()):
			var other: Dictionary = snapshots[i]
			if str(other.get("lineage", "")) == str(union.get("lineage", "")):
				union = merge(union, other, content)
		union = sanitize(union, content)
		var rid := new_id()
		union["write_id"] = rid
		union["revision"] = _max_seen_revision + 1
		_note_revision(union)
		target = serialize(union)
	if _restore_raw(MAIN_KEY, target):
		if backup_is_ours and target != "":
			_restore_raw(BACKUP_KEY, target)
		return "rolled_back"
	var again: Dictionary = backend.read(MAIN_KEY)
	return "stuck" if bool(again.get("ok", false)) and str(again.get("text", "")) == our_text else "not_ours"


func _is_own_failed(write_id: String, current_wid: String) -> bool:
	return write_id != "" and (write_id == current_wid or _failed_write_ids.has(write_id))


func _note_revision(doc: Dictionary) -> void:
	_max_seen_revision = maxi(_max_seen_revision, int(doc.get("revision", 0)))


# Writes raw text back and confirms it by reading; prev_text = "" deletes the key.
func _restore_raw(key: String, prev_text: String) -> bool:
	if prev_text == "":
		backend.remove(key)
	elif str(backend.write(key, prev_text)) != "":
		return false
	var back: Dictionary = backend.read(key)
	return bool(back.get("ok", false)) and str(back.get("text", "")) == prev_text


# Writes a random value and reads it back. On the web this is the only way to notice disabled storage.
func probe() -> bool:
	if backend == null:
		return false
	var token := new_id()
	if str(backend.write(PROBE_KEY, token)) != "":
		return false
	var back: Dictionary = backend.read(PROBE_KEY)
	backend.remove(PROBE_KEY)
	return bool(back.get("ok", false)) and str(back.get("text", "")) == token


# Transactional write. mutator(doc) -> Dictionary changes a copy and returns its result:
# {"skip_write": true} = nothing to write; {"abort": "<code>"} = give up (return it before changing doc).
# It may run several times after a concurrent write, so it must depend on doc alone.
# abort_on_replace: give up with save_replaced if another lineage (an import in another tab) took over the storage.
# Returns {ok, error, merged, replaced, restored, warning, result}.
func transact(mutator: Callable = Callable(), allow_merge: bool = true, abort_on_replace: bool = false) -> Dictionary:
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		# Not the writer: do not touch storage, and do not treat this as a failed save.
		return {"ok": false, "error": ERR_OTHER_TAB, "aborted": true, "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}
	if not writable:
		return _fail(readonly_reason)
	if backend == null:
		return _fail(ERR_UNAVAILABLE)
	var absorbed_now: Dictionary = {}  # commits included by this transaction; recorded in _absorbed_write_ids only on success
	var forced_base: Dictionary = {}  # merged base to use after a concurrent commit was found
	var forced_rev := -1
	var merged := false
	var replaced := false
	var restored := false
	for attempt in MAX_TRANSACT_ATTEMPTS:
		var last_attempt: bool = attempt + 1 >= MAX_TRANSACT_ATTEMPTS
		var stored := _read_slot(MAIN_KEY)
		var state: String = stored["state"]
		if state == "error":
			return _fail(ERR_UNAVAILABLE)
		if state == "newer":
			_set_readonly(ERR_NEWER)
			return _fail(ERR_NEWER)
		if state == "ok":
			_note_revision(stored["doc"])
		var base: Dictionary = data.duplicate(true)
		var basis_rev := -1
		var basis_wid := ""
		if not forced_base.is_empty():
			base = forced_base.duplicate(true)
			basis_rev = forced_rev
			basis_wid = str(base.get("write_id", ""))
		elif state == "ok":
			var sdoc: Dictionary = stored["doc"]
			basis_rev = int(sdoc["revision"])
			basis_wid = str(sdoc.get("write_id", ""))
			var own_unconfirmed: bool = basis_wid != "" and basis_wid == _last_attempt_write_id and basis_wid != str(data.get("write_id", ""))
			# The main save is not our last confirmed write, so another writer changed it. Revisions can go back with several writers,
			# so comparing numbers alone is not enough.
			var foreign: bool = basis_wid != str(data.get("write_id", "")) and not _absorbed_write_ids.has(basis_wid)
			if own_unconfirmed:
				# Our last write reached the main save but was not confirmed (rollback failed): continue from it, not a merge.
				base = sdoc.duplicate(true)
			elif allow_merge and foreign:
				if str(sdoc.get("lineage", "")) == str(base.get("lineage", "")):
					# Team and settings follow the higher revision, progress is united. Counts as a merge only if progress was added.
					var union: Dictionary = sanitize(merge(sdoc, base, content) if basis_rev >= baseline_revision else merge(base, sdoc, content), content)
					merged = merged or _progress_differs(union, base)
					absorbed_now[basis_wid] = true
					base = union
				else:
					# Another tab imported a different save: adopt it without mixing in our progress.
					base = sdoc.duplicate(true)
					replaced = true
		elif _fresh_unpersisted:
			# The main save is missing or corrupt and memory is a new save: never overwrite a valid backup with it.
			var bk := _read_slot(BACKUP_KEY)
			match str(bk["state"]):
				"ok":
					base = (bk["doc"] as Dictionary).duplicate(true)
					basis_rev = int(base["revision"])
					_note_revision(base)
					restored = true
				"error":
					return _fail(ERR_UNAVAILABLE)
				"newer":
					_set_readonly(ERR_NEWER)
					return _fail(ERR_NEWER)
		if state == "corrupt" and not _quarantine(str(stored["text"]), ""):
			# Keep the corrupt original before overwriting it; if that fails, do not overwrite.
			return _fail(ERR_WRITE)
		if replaced and abort_on_replace:
			_adopt(base, basis_rev)
			return _abort(ERR_REPLACED, merged, replaced, restored)
		var pre: Dictionary = base.duplicate(true)
		var result: Dictionary = {}
		if mutator.is_valid():
			var r: Variant = mutator.call(base)
			if r is Dictionary:
				result = r
		if result.has("abort"):
			if merged or replaced or restored:
				_adopt(pre, basis_rev)
			return _abort(str(result["abort"]), merged, replaced, restored)
		if bool(result.get("skip_write", false)) and not merged and not replaced and not restored:
			return {"ok": true, "error": "", "merged": false, "replaced": false, "restored": false, "warning": "", "result": result}
		base = sanitize(base, content)
		# Revisions never go back: highest one read + 1.
		var rev := maxi(maxi(maxi(basis_rev, baseline_revision), int(data.get("revision", 0))), _max_seen_revision) + 1
		var wid := new_id()
		base["revision"] = rev
		base["write_id"] = wid
		base["updated_at"] = now_iso()
		var text := serialize(base)
		var prev_main: String = str(stored["text"]) if state != "missing" else ""
		_last_attempt_write_id = wid
		_note_revision(base)
		var err: String = str(backend.write(MAIN_KEY, text))
		if err != "":
			_failed_write_ids[wid] = true
			return _fail(err)
		if not _verify(MAIN_KEY, text, rev):
			# Read-back mismatch: roll back only if the main key still holds our write, never someone else's commit.
			_failed_write_ids[wid] = true
			_rollback(text, wid, prev_main)
			return _fail(ERR_VERIFY)
		# Concurrency check 1: another tab committed after we read the main save (writing the backup is its last step).
		var bk2 := _read_slot(BACKUP_KEY)
		if bk2["state"] == "corrupt" and not _quarantine("", str(bk2["text"])):
			_failed_write_ids[wid] = true
			_rollback(text, wid, prev_main)
			return _fail(ERR_WRITE)
		if allow_merge and bk2["state"] == "ok":
			var bdoc: Dictionary = bk2["doc"]
			_note_revision(bdoc)
			var bwid: String = str(bdoc.get("write_id", ""))
			var known: bool = bwid == "" or bwid == basis_wid or bwid == str(data.get("write_id", "")) or _is_own_failed(bwid, wid) or _absorbed_write_ids.has(bwid) or absorbed_now.has(bwid)
			if not known:
				# The backup is a commit we have not seen. Its revision may equal ours.
				if str(bdoc.get("lineage", "")) != str(pre.get("lineage", "")):
					# Another tab imported a different save: restore its commit to the main key, adopt it and drop this change.
					_failed_write_ids[wid] = true
					_rollback(text, wid, prev_main)
					_adopt(bdoc, int(bdoc["revision"]))
					return _abort(ERR_REPLACED, merged, true, restored)
				var newer_backup: bool = int(bdoc["revision"]) >= basis_rev
				var union: Dictionary = sanitize(merge(bdoc, pre, content) if newer_backup else merge(pre, bdoc, content), content)
				absorbed_now[bwid] = true
				if _progress_differs(union, pre):
					_failed_write_ids[wid] = true
					if last_attempt:
						# No attempts left: restore the last confirmed commit and return a retryable error instead of committing a conflict.
						_rollback(text, wid, prev_main)
						return _fail(ERR_CONFLICT)
					forced_base = union
					forced_base["write_id"] = wid
					forced_rev = maxi(rev, int(bdoc["revision"]))
					merged = true
					continue
		err = _write_checked(BACKUP_KEY, text, rev)
		if err != "":
			# Backup failed. Main key still ours -> roll back. Rewritten or unreadable -> do not touch it, report failure.
			# Ours but the rollback failed -> the main save has the new content: committed with backup_failed.
			_failed_write_ids[wid] = true
			if _rollback(text, wid, prev_main) != "stuck" or not exclusive_writer:
				return _fail(ERR_BACKUP if err == ERR_VERIFY else err)
			_failed_write_ids.erase(wid)
			_absorbed_write_ids.merge(absorbed_now)
			_commit_memory(base, rev)
			_notice(NOTICE_BACKUP_FAILED)
			return {"ok": true, "error": "", "merged": merged, "replaced": replaced, "restored": restored, "warning": ERR_BACKUP, "result": result}
		# Concurrency check 2: after the backup, the main key must still hold our write; anything else is not a success.
		var after := _read_slot(MAIN_KEY)
		if after["state"] != "ok":
			_failed_write_ids[wid] = true
			return _fail(ERR_CONFLICT)
		var adoc: Dictionary = after["doc"]
		_note_revision(adoc)
		if str(adoc.get("write_id", "")) != wid:
			_failed_write_ids[wid] = true
			if str(adoc.get("lineage", "")) != str(pre.get("lineage", "")):
				_adopt(adoc, int(adoc["revision"]))
				return _abort(ERR_REPLACED, merged, true, restored)
			if not allow_merge or last_attempt:
				return _fail(ERR_CONFLICT)
			forced_base = sanitize(merge(adoc, pre, content), content)
			absorbed_now[str(adoc.get("write_id", ""))] = true
			forced_base["write_id"] = str(adoc.get("write_id", ""))
			forced_rev = maxi(rev, int(adoc["revision"]))
			merged = true
			continue
		_absorbed_write_ids.merge(absorbed_now)
		_commit_memory(base, rev)
		return {"ok": true, "error": "", "merged": merged, "replaced": replaced, "restored": restored, "warning": "", "result": result}
	return _fail(ERR_CONFLICT)


func _verify(key: String, text: String, revision: int) -> bool:
	var back: Dictionary = backend.read(key)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != text:
		return false
	var dec := decode(text)
	return bool(dec["ok"]) and int((dec["doc"] as Dictionary)["revision"]) == revision


func _commit_memory(doc: Dictionary, rev: int) -> void:
	data = doc
	baseline_revision = rev
	last_error = ""
	_fresh_unpersisted = false


# Gives up writing but adopts the confirmed content in storage (after a merge, replacement or restored backup).
func _adopt(doc: Dictionary, rev: int) -> void:
	data = sanitize(doc, content)
	baseline_revision = rev
	_fresh_unpersisted = false


func _abort(code: String, merged: bool, replaced: bool, restored: bool) -> Dictionary:
	return {"ok": false, "error": code, "aborted": true, "merged": merged, "replaced": replaced, "restored": restored, "warning": "", "result": {}}


func _fail(code: String) -> Dictionary:
	last_error = code if code != "" else ERR_WRITE
	return {"ok": false, "error": last_error, "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}


func _set_readonly(reason: String) -> void:
	writable = false
	readonly_reason = reason


func can_export() -> bool:
	if is_readonly_newer():
		return false
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		return true
	return not _fresh_unpersisted and not data.is_empty()


func is_readonly_newer() -> bool:
	return not writable and readonly_reason == ERR_NEWER


func _notice(kind: String) -> void:
	if not notices.has(kind):
		notices.append(kind)


# ---------------------------------------------------------------- loading

# Returns {ok: whether there is a valid, writable save, notices}.
func load_save(read_only: bool = false) -> Dictionary:
	if read_only:
		return _load_read_only()
	notices.clear()
	writable = true
	readonly_reason = ""
	last_error = ""
	pending_import = {}
	_fresh_unpersisted = false
	_last_attempt_write_id = ""
	_quarantined.clear()
	_failed_write_ids.clear()
	_absorbed_write_ids.clear()
	_max_seen_revision = -1
	var main := _read_slot(MAIN_KEY)
	var backup := _read_slot(BACKUP_KEY)
	for slot in [main, backup]:
		if (slot as Dictionary)["state"] == "ok":
			_note_revision((slot as Dictionary)["doc"])
	if main["state"] == "newer" or (main["state"] != "ok" and backup["state"] == "newer"):
		# A newer client wrote this save: read-only, no overwriting and no export.
		_notice(NOTICE_NEWER)
		_use_fresh()
		_set_readonly(ERR_NEWER)
		last_error = ERR_NEWER
		return _loaded(false)
	if main["state"] == "error" or not probe():
		# Storage does not work: play with whatever valid save can be read, or a new one in memory. Later writes fail visibly, and
		# if storage recovers, transact still checks before replacing a valid save.
		_notice(NOTICE_UNAVAILABLE)
		if main["state"] == "ok":
			_use_doc(main["doc"])
		elif backup["state"] == "ok":
			_use_doc(backup["doc"])
			_notice(NOTICE_RESTORED)
		else:
			_use_fresh()
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	if main["state"] == "ok":
		_use_doc(main["doc"])
		var mdoc: Dictionary = main["doc"]
		if backup["state"] == "ok" and _backup_diverged(mdoc, backup["doc"]):
			# Main save and backup of one lineage differ (interleaved writes, or a failed backup and rollback): merge and rewrite so that
			# neither side is lost.
			var bdoc: Dictionary = backup["doc"]
			var merged_doc: Dictionary = sanitize(merge(mdoc, bdoc, content), content)
			_absorbed_write_ids[str(bdoc.get("write_id", ""))] = true
			data = merged_doc
			baseline_revision = maxi(int(mdoc["revision"]), int(bdoc["revision"]))
			if _progress_differs(merged_doc, mdoc):
				_notice(NOTICE_MERGED)
			_repair_write()
		elif int(main["from_version"]) < SCHEMA_VERSION:
			_repair_write()
		elif backup["state"] != "ok" or int((backup["doc"] as Dictionary)["revision"]) != int(data["revision"]) or str((backup["doc"] as Dictionary).get("write_id", "")) != str(data.get("write_id", "")):
			# The backup is outdated or corrupt: write it again, quarantining a corrupt one first.
			if backup["state"] == "corrupt" and not _quarantine("", str(backup["text"])):
				_notice(NOTICE_BACKUP_FAILED)
			elif backup["state"] != "error" and _write_checked(BACKUP_KEY, str(main["text"]), int(data["revision"])) != "":
				_notice(NOTICE_BACKUP_FAILED)
		return _loaded(last_error == "")
	if backup["state"] == "ok":
		_use_doc(backup["doc"])
		_notice(NOTICE_RESTORED)
		if main["state"] == "corrupt" and not _quarantine(str(main["text"]), ""):
			# Quarantine failed: do not overwrite the corrupt main save, stay read-only.
			_notice(NOTICE_UNAVAILABLE)
			_set_readonly(ERR_UNAVAILABLE)
			last_error = ERR_UNAVAILABLE
			return _loaded(false)
		_repair_write()
		return _loaded(last_error == "")
	if backup["state"] == "error":
		# The main save is unusable and the backup cannot be read: valid progress may still exist, so stay read-only.
		_notice(NOTICE_UNAVAILABLE)
		_use_fresh()
		_set_readonly(ERR_UNAVAILABLE)
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	if main["state"] == "missing" and backup["state"] == "missing":
		var legacy := _read_legacy()
		_use_fresh()
		if not legacy.is_empty():
			var mig := migrate(legacy, _migration_ctx())
			if bool(mig["ok"]) and validate(mig["doc"]) == "":
				data = sanitize(mig["doc"], content)
				_notice(NOTICE_MIGRATED)
		_repair_write()
		return _loaded(last_error == "")
	# Both are unusable: start anew and say so only after both originals are safely quarantined.
	if not _quarantine(str(main["text"]), str(backup["text"])):
		_notice(NOTICE_UNAVAILABLE)
		_use_fresh()
		_set_readonly(ERR_UNAVAILABLE)
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	_use_fresh()
	_notice(NOTICE_RESET)
	_force_fresh_write()
	return _loaded(last_error == "")


static func _backup_diverged(mdoc: Dictionary, bdoc: Dictionary) -> bool:
	return str(bdoc.get("lineage", "")) == str(mdoc.get("lineage", "")) and str(bdoc.get("write_id", "")) != str(mdoc.get("write_id", ""))


# Whether a merge added progress to the main save, i.e. whether to announce it.
static func _progress_differs(a: Dictionary, b: Dictionary) -> bool:
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "unannounced_rewards", "claimed_egg_sources", "eggs", "pending_coop_results", "tips_shown", "rewarded_run_ids", "pending_win_quality"]:
		if (a.get(key, []) as Array).size() != (b.get(key, []) as Array).size():
			return true
	if _egg_progress(a) != _egg_progress(b):
		return true
	for key in ["pve_run_seq", "pve_settled_seq", "egg_marks", "egg_awards_count"]:
		if int(a.get(key, 0)) != int(b.get(key, 0)):
			return true
	var ra: Variant = a.get("active_run", null)
	var rb: Variant = b.get("active_run", null)
	if (str((ra as Dictionary).get("run_id", "")) if ra is Dictionary else "") != (str((rb as Dictionary).get("run_id", "")) if rb is Dictionary else ""):
		return true
	return (a.get("stage_clears", {}) as Dictionary).size() != (b.get("stage_clears", {}) as Dictionary).size()


# Number of placed and hatched eggs, used to detect progress from a merge.
static func _egg_progress(doc: Dictionary) -> Vector2i:
	var started := 0
	var hatched := 0
	var eggs: Variant = doc.get("eggs", [])
	if eggs is Array:
		for e in eggs:
			if e is Dictionary:
				if EggRules.is_started(e):
					started += 1
				if EggRules.is_hatched(e):
					hatched += 1
	return Vector2i(started, hatched)


# Read-only load for tabs without the writer role: no probing, repair, quarantine or writing.
func _load_read_only() -> Dictionary:
	notices.clear()
	writable = true
	readonly_reason = ""
	last_error = ""
	pending_import = {}
	var main := _read_slot(MAIN_KEY)
	var backup := _read_slot(BACKUP_KEY)
	if main["state"] == "newer" or (main["state"] != "ok" and backup["state"] == "newer"):
		_notice(NOTICE_NEWER)
		_use_fresh()
		_set_readonly(ERR_NEWER)
		last_error = ERR_NEWER
	elif main["state"] == "ok":
		_use_doc(main["doc"])
	elif backup["state"] == "ok":
		_use_doc(backup["doc"])
	else:
		_use_fresh()
	return _loaded(false)


# Confirmed save in storage: the main save if valid, else the backup, else empty.
func read_confirmed() -> Dictionary:
	var main := _read_slot(MAIN_KEY)
	if main["state"] == "ok":
		return main["doc"]
	var backup := _read_slot(BACKUP_KEY)
	return backup["doc"] if backup["state"] == "ok" else {}


func _loaded(ok: bool) -> Dictionary:
	return {"ok": ok, "notices": notices.duplicate()}


func _use_doc(doc: Dictionary) -> void:
	data = doc
	baseline_revision = int(doc["revision"])
	_fresh_unpersisted = false


func _use_fresh() -> void:
	data = fresh_doc()
	baseline_revision = -1
	_fresh_unpersisted = true


func _repair_write() -> void:
	var res := transact()
	if not bool(res["ok"]):
		_notice(NOTICE_SAVE_FAILED)
	elif bool(res["merged"]):
		_notice(NOTICE_MERGED)


# Writes a new save after both originals were quarantined; only here may a corrupt backup be overwritten.
func _force_fresh_write() -> void:
	_fresh_unpersisted = false
	_repair_write()


# Appends corrupt originals to CORRUPT_KEY as {entries: [{slot, text, at}]}, keeping the latest few, and reads back.
# A text already quarantined in this session is not written again. Returns whether it is safely stored.
func _quarantine(main_text: String, backup_text: String) -> bool:
	if backend == null:
		return false
	var add: Array = []
	for pair in [["main", main_text], ["backup", backup_text]]:
		var t: String = str(pair[1])
		if t.strip_edges() != "" and not _quarantined.has(sha256_hex(t)):
			add.append({"slot": pair[0], "text": t, "at": now_iso()})
	if add.is_empty():
		return true
	var entries: Array = []
	var old: Dictionary = backend.read(CORRUPT_KEY)
	if bool(old.get("ok", false)):
		var j := JSON.new()
		if j.parse(str(old.get("text", ""))) == OK and j.data is Dictionary and (j.data as Dictionary).get("entries") is Array:
			entries = (j.data as Dictionary)["entries"]
	entries.append_array(add)
	if entries.size() > MAX_QUARANTINE_ENTRIES:
		entries = entries.slice(entries.size() - MAX_QUARANTINE_ENTRIES)
	var blob := JSON.stringify({"entries": entries})
	if str(backend.write(CORRUPT_KEY, blob)) != "":
		return false
	var back: Dictionary = backend.read(CORRUPT_KEY)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != blob:
		return false
	for e in add:
		_quarantined[sha256_hex(str((e as Dictionary)["text"]))] = true
	return true


# Version 0 data: the previewed team (JSON array) and the settings.
func _read_legacy() -> Dictionary:
	if backend == null:
		return {}
	var team_res: Dictionary = backend.read(LEGACY_TEAM_KEY)
	if not bool(team_res.get("ok", false)) or str(team_res.get("text", "")).strip_edges() == "":
		return {}
	var json := JSON.new()
	if json.parse(str(team_res["text"])) != OK or not json.data is Array:
		return {}
	var v0 := {"schema_version": 0, "team": json.data}
	var set_res: Dictionary = backend.read(LEGACY_SETTINGS_KEY)
	if bool(set_res.get("ok", false)) and str(set_res.get("text", "")) != "":
		var sj := JSON.new()
		if sj.parse(str(set_res["text"])) == OK and sj.data is Dictionary:
			v0["settings"] = sj.data
	return v0


# ---------------------------------------------------------------- export and import

# Export: {format, schema_version, exported_at, checksum: SHA-256(payload), payload: save as JSON text}.
# Leaves out co-op claims, session tokens and resume tickets. Refuses when read-only because of a newer save: memory then
# holds only a placeholder.
func export_text() -> Dictionary:
	if is_readonly_newer():
		return {"ok": false, "text": "", "error": ERR_NEWER}
	var doc: Dictionary = data
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		# Not the writer: export the confirmed content in storage, which the writing tab may have advanced.
		doc = read_confirmed()
	elif _fresh_unpersisted:
		# Memory holds only a placeholder that was never written; exporting it would look like the player's progress.
		doc = {}
	if doc.is_empty():
		return {"ok": false, "text": "", "error": "no_data"}
	# Co-op claims (claim_token) never leave this machine.
	var exported: Dictionary = doc.duplicate(true)
	exported["pending_coop_results"] = []
	var payload := serialize(exported)
	var env := {
		"format": EXPORT_FORMAT,
		"schema_version": SCHEMA_VERSION,
		"exported_at": now_iso(),
		"checksum": sha256_hex(payload),
		"payload": payload,
	}
	return {"ok": true, "text": JSON.stringify(env, "\t", false), "error": ""}


# Import step 1: checks size, format, version, checksum and content, then holds the save for confirmation.
# Returns {ok, error, summary}; error is one of IMPORT_ERRORS.
func preview_import(text: String) -> Dictionary:
	pending_import = {}
	if text.length() > MAX_IMPORT_BYTES or text.to_utf8_buffer().size() > MAX_IMPORT_BYTES:
		return {"ok": false, "error": "too_large", "summary": {}}
	if text.strip_edges() == "":
		return {"ok": false, "error": "empty", "summary": {}}
	var json := JSON.new()
	if json.parse(text.strip_edges()) != OK or not json.data is Dictionary:
		return {"ok": false, "error": "bad_json", "summary": {}}
	var env: Dictionary = json.data
	var env_fmt: Variant = env.get("format", "")
	if not (env_fmt is String and env_fmt == EXPORT_FORMAT):
		return {"ok": false, "error": "bad_format", "summary": {}}
	var ver: Variant = env.get("schema_version", null)
	if not SaveDocument.is_uint(ver) or int(ver) < 1:
		return {"ok": false, "error": "bad_version", "summary": {}}
	if int(ver) > SCHEMA_VERSION:
		return {"ok": false, "error": "version_too_new", "summary": {}}
	var payload: Variant = env.get("payload", null)
	var checksum: Variant = env.get("checksum", null)
	if not payload is String or not checksum is String:
		return {"ok": false, "error": "bad_format", "summary": {}}
	if sha256_hex(str(payload)) != str(checksum).to_lower():
		return {"ok": false, "error": "checksum_mismatch", "summary": {}}
	var pj := JSON.new()
	if pj.parse(str(payload)) != OK or not pj.data is Dictionary:
		return {"ok": false, "error": "bad_payload", "summary": {}}
	if not SaveDocument.is_uint((pj.data as Dictionary).get("schema_version")) or int((pj.data as Dictionary)["schema_version"]) != int(ver):
		return {"ok": false, "error": "bad_version", "summary": {}}
	var dec := decode(str(payload))
	if not bool(dec["ok"]):
		return {"ok": false, "error": "version_too_new" if str(dec["error"]) == ERR_NEWER else "bad_payload", "summary": {}}
	pending_import = dec["doc"]
	return {"ok": true, "error": "", "summary": summarize(pending_import)}


# Import step 2, after the player confirmed: replaces everything using the normal write order. Rotates the lineage so that
# other tabs do not merge their older progress into it and undo the import.
func confirm_import() -> Dictionary:
	if pending_import.is_empty():
		return {"ok": false, "error": "no_pending_import", "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}
	var incoming: Dictionary = pending_import.duplicate(true)
	incoming["lineage"] = new_id()
	incoming["unannounced_rewards"] = []
	var replace_all := func(doc: Dictionary) -> Dictionary:
		# Co-op claims belong to this machine and seat, not to the save content: keep the local ones so no reward is lost.
		var keep_claims: Variant = doc.get("pending_coop_results", [])
		doc.clear()
		doc.merge(incoming, true)
		if keep_claims is Array and not (keep_claims as Array).is_empty():
			doc["pending_coop_results"] = (keep_claims as Array).duplicate(true)
		return {}
	var res := transact(replace_all, false)
	if bool(res["ok"]):
		pending_import = {}
	return res


func cancel_import() -> void:
	pending_import = {}


func summarize(doc: Dictionary) -> Dictionary:
	return {
		"unlocked": (doc.get("unlocked", []) as Array).size(),
		"total_families": content.families.size(),
		"cleared": (doc.get("stage_clears", {}) as Dictionary).size(),  # older first clears (history)
		"total_stages": 0,
		"wins": _total_wins(doc),
		"seen": (doc.get("seen", []) as Array).size(),
		"updated_at": str(doc.get("updated_at", "")),
		"team": (doc.get("team", []) as Array).duplicate(),
		"same_player": str(doc.get("player_id", "")) == str(data.get("player_id", "")),
		"eggs": (doc.get("eggs", []) as Array).size(),
		"egg_marks": int(doc.get("egg_marks", 0)),
		"pending_quality": (doc.get("pending_win_quality", []) as Array).duplicate(),
		"active_run": doc.get("active_run", null) is Dictionary,
	}


# Total solo wins, for statistics.
static func _total_wins(doc: Dictionary) -> int:
	var total := 0
	var stats: Variant = doc.get("pve_stats", {})
	if stats is Dictionary:
		for d in stats:
			var e: Variant = (stats as Dictionary)[d]
			if e is Dictionary:
				total += int((e as Dictionary).get("wins", 0))
	return total
