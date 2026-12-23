extends RefCounted

# Single-player save: format, validation, migration, write order, corruption fallback, multi-tab merge and export / import.
# Save document (JSON; key names are fixed, and only whitelisted fields are ever written, so session tokens or resume tickets
# cannot end up in a save or an export):
# {format: "creature-arena-save", schema_version, player_id: 32 hex, revision: integer,
# updated_at: "YYYY-MM-DDTHH:MM:SSZ" (UTC), unlocked: [family], seen: [form], team: [3 families],
# settings: {language?, sfx_volume?, muted?},
# stage_clears, claimed_rewards, settled_battles,   (history of the removed fixed stages; no longer used for rewards)
# lineage: 32 hex, rotated by an import; saves of different lineages are never merged,
# write_id: 32 hex, new for every write; tells another writer's change at the same revision from this tab's own
# unconfirmed write,
# unannounced_rewards: [source id], saved but not shown to the player yet}
# Added by schema_version 2 (eggs):
# egg_marks: 0..2, egg_awards_count, rare_drought,
# eggs: [{egg_id, seq, source_reward_id, tier, family_id ("" if commemorative), commemorative, duration_sec,
# awarded_at_utc, started_at_utc|null, ready_at_utc|null, hatched_at_utc|null}],
# claimed_egg_sources: [source id], incubator_egg_id: egg_id|null,
# time_floor_utc: latest trusted time, protects against setting the clock back,
# time_anomalies: [{kind, at_utc, delta_sec}], recorded without any penalty,
# pending_coop_results: [{claim_token, room_id, stage_id, battle_id, seat, difficulty, created_at_utc, settled}],
# deleted once claimed,
# tips_shown: [tip id], legacy_v1: bool, upgraded from version 1.
# Added by schema_version 3 (random AI challenges):
# pending_win_quality: [0..2] with exactly egg_marks entries, pve_run_seq: last issued run,
# pve_settled_seq: highest settled run (runs up to it are never rewarded again),
# active_run: {run_id, seq, difficulty, seed (decimal string), template_id, started_at_utc} | null,
# last_template: {difficulty: template_id}, rewarded_run_ids: [latest 256 of pve:<run_id> / coop:<battle_id>],
# rewarded_difficulty: {source_id: difficulty}, used when a merge replays wins,
# pve_stats: {difficulty: {wins, losses, abandons}}, legacy_v2: bool, upgraded from version 1 or 2.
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

const FORMAT := "creature-arena-save"
const EXPORT_FORMAT := "creature-arena-save-export"
const SCHEMA_VERSION := 3
const MAIN_KEY := "creature_arena.save.v1"
const BACKUP_KEY := "creature_arena.save.v1.backup"
const CORRUPT_KEY := "creature_arena.save.v1.corrupt"
const PROBE_KEY := "creature_arena.save.probe"
# Data of the roster preview (version 0): one team and the settings.
const LEGACY_TEAM_KEY := "creature_arena.solo_team"
const LEGACY_TEAM_PATH := "user://solo_team.json"
const LEGACY_SETTINGS_KEY := "creature_arena.settings"
const MAX_SETTLED := 64
const MAX_ID_LENGTH := 64
const MAX_IMPORT_BYTES := 1024 * 1024  # history grows with play time and is not cut, so allow 1 MB
const MAX_TRANSACT_ATTEMPTS := 3
const UNKNOWN_TIME := "1970-01-01T00:00:00Z"
const MAX_DOC_DEPTH := 8  # maximum nesting of a save or import; normal saves have 3 levels
const MAX_QUARANTINE_ENTRIES := 4
const DOC_KEYS: Array[String] = ["format", "schema_version", "player_id", "lineage", "write_id", "revision", "updated_at", "unlocked", "seen", "stage_clears", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team", "settings",
	"egg_marks", "egg_awards_count", "eggs", "claimed_egg_sources", "incubator_egg_id", "rare_drought", "time_floor_utc", "time_anomalies", "pending_coop_results", "tips_shown", "legacy_v1",
	"pending_win_quality", "pending_encounter_families", "pve_run_seq", "pve_settled_seq", "active_run", "last_template", "rewarded_run_ids", "rewarded_difficulty", "rewarded_pve_results", "pve_stats", "legacy_v2"]
const EGG_KEYS: Array[String] = ["egg_id", "seq", "source_reward_id", "tier", "family_id", "commemorative", "duration_sec", "awarded_at_utc", "started_at_utc", "ready_at_utc", "hatched_at_utc"]
const COOP_KEYS: Array[String] = ["claim_token", "room_id", "stage_id", "battle_id", "seat", "difficulty", "created_at_utc", "settled"]
const ACTIVE_RUN_KEYS: Array[String] = ["run_id", "seq", "difficulty", "seed", "template_id", "started_at_utc", "encounter_json"]
const STAT_KEYS: Array[String] = ["wins", "losses", "abandons"]
const ANOMALY_KEYS: Array[String] = ["kind", "at_utc", "delta_sec"]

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
	return Time.get_datetime_string_from_unix_time(unix, false) + "Z"


# Strict UTC format: YYYY-MM-DDTHH:MM:SSZ.
static func is_utc_iso(text: String) -> bool:
	if text.length() != 20 or not text.ends_with("Z") or text[10] != "T":
		return false
	for i in [4, 7]:
		if text[i] != "-":
			return false
	for i in [13, 16]:
		if text[i] != ":":
			return false
	for i in 19:
		if i in [4, 7, 10, 13, 16]:
			continue
		if not "0123456789".contains(text[i]):
			return false
	# Validate the date by hand, including leap years, because the engine's conversion logs errors for invalid values.
	var y := int(text.substr(0, 4))
	var mo := int(text.substr(5, 2))
	var dd := int(text.substr(8, 2))
	var hh := int(text.substr(11, 2))
	var mi := int(text.substr(14, 2))
	var ss := int(text.substr(17, 2))
	if mo < 1 or mo > 12 or dd < 1 or hh > 23 or mi > 59 or ss > 59:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var leap := (y % 4 == 0 and y % 100 != 0) or y % 400 == 0
	var max_day: int = 29 if mo == 2 and leap else int(days[mo - 1])
	return dd <= max_day


# The earlier of two first-clear times. The 1970 placeholder means unknown and never replaces a real time.
static func earlier_time(a: String, b: String) -> String:
	if a == UNKNOWN_TIME or a == "":
		return b if b != "" else a
	if b == UNKNOWN_TIME or b == "":
		return a
	return a if a < b else b


# Whether a JSON value is nested deeper than limit. Iterative, so even hostile input cannot hit the engine's recursion limit.
static func too_deep(v: Variant, limit: int = MAX_DOC_DEPTH) -> bool:
	var stack: Array = [[v, 1]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var depth: int = item[1]
		var x: Variant = item[0]
		if x is Dictionary:
			if depth > limit:
				return true
			for k in x:
				stack.append([(x as Dictionary)[k], depth + 1])
		elif x is Array:
			if depth > limit:
				return true
			for e in x:
				stack.append([e, depth + 1])
	return false


func new_id() -> String:
	if id_source.is_valid():
		return str(id_source.call())
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func is_hex(text: String, length: int) -> bool:
	if text.length() != length:
		return false
	for i in text.length():
		if not "0123456789abcdef".contains(text[i]):
			return false
	return true


static func _is_uint(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0
	if v is float:
		var f: float = v
		return is_finite(f) and f >= 0.0 and f == floorf(f) and f < 9.0e15
	return false


# ---------------------------------------------------------------- document: create, validate, migrate, sanitize, serialize

func fresh_doc() -> Dictionary:
	var pid := new_id()
	return sanitize({
		"format": FORMAT,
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


# Validates the top-level structure of a current document; returns "" or the reason it failed. Strict only about container
# types, player_id and revision. Bad elements, entries and times are dropped or replaced by sanitize, so that one bad
# element does not make the whole save count as corrupt.
static func validate(doc: Variant) -> String:
	if not doc is Dictionary:
		return "not_object"
	var d: Dictionary = doc
	if str(d.get("format", "")) != FORMAT:
		return "bad_format"
	if not _is_uint(d.get("schema_version")) or int(d["schema_version"]) != SCHEMA_VERSION:
		return "bad_schema_version"
	if not (d.get("player_id") is String and is_hex(str(d["player_id"]), 32)):
		return "bad_player_id"
	if not _is_uint(d.get("revision")):
		return "bad_revision"
	if not d.get("updated_at") is String:
		return "bad_updated_at"
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "team"]:
		if not d.get(key) is Array:
			return "bad_" + key
	if not d.get("stage_clears") is Dictionary:
		return "bad_stage_clears"
	if not d.get("settings") is Dictionary:
		return "bad_settings"
	for key in ["eggs", "claimed_egg_sources", "time_anomalies", "pending_coop_results", "tips_shown"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if not _is_uint(d.get(key)):
			return "bad_" + key
	if not d.get("time_floor_utc") is String:
		return "bad_time_floor_utc"
	var inc: Variant = d.get("incubator_egg_id", null)
	if inc != null and not inc is String:
		return "bad_incubator_egg_id"
	# Random AI challenge fields.
	for key in ["pending_win_quality", "rewarded_run_ids"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if not _is_uint(d.get(key)):
			return "bad_" + key
	for key in ["last_template", "pve_stats", "rewarded_difficulty"]:
		if not d.get(key) is Dictionary:
			return "bad_" + key
	var ar: Variant = d.get("active_run", null)
	if ar != null and not ar is Dictionary:
		return "bad_active_run"
	return ""


# Migration chain; each step raises schema_version by one. Returns {ok, doc, error, from_version}.
static func migrate(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var from_version := int(doc.get("schema_version", 0)) if _is_uint(doc.get("schema_version", 0)) else -1
	if from_version < 0:
		return {"ok": false, "doc": {}, "error": "bad_schema_version", "from_version": from_version}
	# Project onto the known structure first. That drops unknown fields and wrong types without calling str() or a deep copy on
	# raw values and leaves at most 3 levels; the depth check is only a safety net.
	var cur: Dictionary = project_known(doc)
	if too_deep(cur):
		return {"ok": false, "doc": {}, "error": "too_deep", "from_version": from_version}
	var ver := from_version
	var mctx: Dictionary = ctx.duplicate()
	mctx["from_version"] = from_version
	while ver < SCHEMA_VERSION:
		match ver:
			0:
				cur = _migrate_v0_to_v1(cur, mctx)
			1:
				cur = _migrate_v1_to_v2(cur, mctx)
			2:
				cur = _migrate_v2_to_v3(cur, mctx)
			_:
				return {"ok": false, "doc": {}, "error": "unsupported_version", "from_version": from_version}
		var next := int(cur.get("schema_version", ver + 1))
		if next <= ver:
			return {"ok": false, "doc": {}, "error": "migration_stalled", "from_version": from_version}
		ver = next
	return {"ok": true, "doc": cur, "error": "", "from_version": from_version}


# Projects raw JSON onto the known save structure. Scalars keep only the expected type (otherwise null, which validate then
# judges), string arrays keep strings, stage_clears keeps {first_clear_at} and settings its three known scalars.
# Never calls str() or duplicate(true) on raw values, so deeply nested unknown content is simply dropped.
static func project_known(doc: Dictionary) -> Dictionary:
	var out := {}
	for key in ["format", "player_id", "lineage", "write_id", "updated_at"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if v is String else null
	for key in ["schema_version", "revision"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	if doc.has("stage_clears"):
		var v: Variant = doc["stage_clears"]
		if v is Dictionary:
			var clears := {}
			for k in v:
				var entry: Variant = (v as Dictionary)[k]
				if k is String and entry is Dictionary:
					var at: Variant = (entry as Dictionary).get("first_clear_at", "")
					clears[k] = {"first_clear_at": at if at is String else ""}
			out["stage_clears"] = clears
		else:
			out["stage_clears"] = null
	if doc.has("settings"):
		var v: Variant = doc["settings"]
		out["settings"] = sanitize_settings(v) if v is Dictionary else null
	# Egg fields: scalars of known keys only; a wrong type becomes null for validate to judge.
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("time_floor_utc"):
		var v: Variant = doc["time_floor_utc"]
		out["time_floor_utc"] = v if v is String else null
	if doc.has("incubator_egg_id"):
		var v: Variant = doc["incubator_egg_id"]
		out["incubator_egg_id"] = v if (v is String or v == null) else 0
	if doc.has("legacy_v1"):
		var v: Variant = doc["legacy_v1"]
		out["legacy_v1"] = v if v is bool else false
	for key in ["claimed_egg_sources", "tips_shown"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	for pair in [["eggs", EGG_KEYS], ["pending_coop_results", COOP_KEYS], ["time_anomalies", ANOMALY_KEYS]]:
		var key: String = pair[0]
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = _project_records(v, pair[1]) if v is Array else null
	# Random AI challenge fields.
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("pending_win_quality"):
		var v: Variant = doc["pending_win_quality"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is int or x is float:
					list.append(x)
			out["pending_win_quality"] = list
		else:
			out["pending_win_quality"] = null
	if doc.has("rewarded_run_ids"):
		var v: Variant = doc["rewarded_run_ids"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is String:
					list.append(x)
			out["rewarded_run_ids"] = list
		else:
			out["rewarded_run_ids"] = null
	for key in ["last_template", "rewarded_difficulty"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Dictionary:
				var m := {}
				for k in v:
					if k is String and (v as Dictionary)[k] is String:
						m[k] = (v as Dictionary)[k]
				out[key] = m
			else:
				out[key] = null
	if doc.get("rewarded_pve_results") is Dictionary:
		out["rewarded_pve_results"] = _pve_reward_records(doc["rewarded_pve_results"])
	if doc.has("pve_stats"):
		var v: Variant = doc["pve_stats"]
		if v is Dictionary:
			var m := {}
			for k in v:
				var e: Variant = (v as Dictionary)[k]
				if k is String and e is Dictionary:
					var rec := {}
					for sk in STAT_KEYS:
						var x: Variant = (e as Dictionary).get(sk, 0)
						rec[sk] = x if (x is int or x is float) else 0
					m[k] = rec
			out["pve_stats"] = m
		else:
			out["pve_stats"] = null
	if doc.has("active_run"):
		var v: Variant = doc["active_run"]
		if v == null:
			out["active_run"] = null
		elif v is Dictionary:
			var rec := {}
			for k in ACTIVE_RUN_KEYS:
				if (v as Dictionary).has(k):
					var x: Variant = (v as Dictionary)[k]
					if x is String or x is int or x is float:
						rec[k] = x
			out["active_run"] = rec
		else:
			out["active_run"] = 0
	if doc.has("legacy_v2"):
		var v: Variant = doc["legacy_v2"]
		out["legacy_v2"] = v if v is bool else false
	return out


# Array of records: keeps only scalars (string / number / bool / null) of the known keys.
static func _project_records(list: Array, keys: Array[String]) -> Array:
	var out: Array = []
	for e in list:
		if not e is Dictionary:
			continue
		var rec := {}
		for k in keys:
			if (e as Dictionary).has(k):
				var v: Variant = (e as Dictionary)[k]
				if v == null or v is String or v is bool or v is int or v is float:
					rec[k] = v
		out.append(rec)
	return out


# 0 -> 1: the roster preview stored only a team (creature_arena.solo_team, or user://solo_team.json on desktop) and settings.
# Keeps team members that are starters and fills up with starters, because the preview allowed every line without
# unlocking it. Copies only settings that were explicitly saved. Creates a new player_id.
static func _migrate_v0_to_v1(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var idx = ctx.get("content")
	var starters: Array = []
	if idx != null:
		for fam in idx.starter_families:
			starters.append(str(fam))
	var team: Array = []
	var raw_team: Variant = doc.get("team", [])
	if raw_team is Array:
		for fam in raw_team:
			if fam is String:
				team.append(str(fam))
	var settings := {}
	var raw_settings: Variant = doc.get("settings", {})
	if raw_settings is Dictionary:
		settings = (raw_settings as Dictionary).duplicate(true)
	var pid: String = str(doc.get("player_id", ""))
	if not is_hex(pid, 32):
		pid = str(ctx.get("player_id", ""))
	return {
		"format": FORMAT,
		"schema_version": 1,
		"player_id": pid,
		"lineage": pid,
		"write_id": "",
		"revision": 0,
		"updated_at": str(ctx.get("now", "")),
		"unlocked": starters,
		"seen": [],
		"stage_clears": {},
		"claimed_rewards": [],
		"settled_battles": [],
		"unannounced_rewards": [],
		"team": team,
		"settings": settings,
	}


# 1 -> 2 (eggs): keeps every field and unlock and starts the new fields at their defaults. Earlier first clears give no
# marks. The time floor is the last save time. legacy_v1 triggers the explanation on first load. Pending first-clear
# rewards have no equivalent and are dropped.
static func _migrate_v1_to_v2(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	var updated: Variant = doc.get("updated_at", "")
	out["schema_version"] = 2
	out["egg_marks"] = 0
	out["egg_awards_count"] = 0
	out["eggs"] = []
	out["claimed_egg_sources"] = []
	out["incubator_egg_id"] = null
	out["rare_drought"] = 0
	out["time_floor_utc"] = str(updated) if updated is String and is_utc_iso(str(updated)) else UNKNOWN_TIME
	out["time_anomalies"] = []
	out["pending_coop_results"] = []
	out["tips_shown"] = []
	out["legacy_v1"] = int(ctx.get("from_version", 1)) == 1
	out["unannounced_rewards"] = []
	return out


# 2 -> 3 (random AI challenges): keeps every field; older clears and sources stay as history only and are not turned into
# wins. Existing marks get quality 0. No run is active. Pending rewards of stages and daily challenges are dropped.
# legacy_v2 triggers the explanation on first entry.
static func _migrate_v2_to_v3(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	out["schema_version"] = 3
	var marks: Variant = doc.get("egg_marks", 0)
	var quality: Array = []
	for i in clampi(int(marks) if (marks is int or marks is float) and is_finite(float(marks)) else 0, 0, EggRules.MARKS_PER_EGG - 1):
		quality.append(0)
	out["pending_win_quality"] = quality
	out["pve_run_seq"] = 0
	out["pve_settled_seq"] = 0
	out["active_run"] = null
	out["last_template"] = {}
	out["rewarded_run_ids"] = []
	out["rewarded_difficulty"] = {}
	out["pve_stats"] = {}
	out["unannounced_rewards"] = []
	out["legacy_v2"] = int(ctx.get("from_version", 2)) in [1, 2]
	return out


# Normalizes a document that passed validate: maps renamed ids, drops unknown or wrong elements, removes duplicates in
# content order, adds starters, repairs the team, trims settled battles and fixes times. Older first clears are kept as
# history if well-formed and unlock nothing.
static func sanitize(doc: Dictionary, idx) -> Dictionary:
	var pid: String = str(doc.get("player_id", ""))
	var lineage: String = str(doc.get("lineage", "")) if doc.get("lineage", "") is String else ""
	var wid: String = str(doc.get("write_id", "")) if doc.get("write_id", "") is String else ""
	var updated: String = str(doc.get("updated_at", "")) if doc.get("updated_at", "") is String else ""
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": pid,
		"lineage": lineage if is_hex(lineage, 32) else pid,
		"write_id": wid if is_hex(wid, 32) else "",
		"revision": int(doc.get("revision", 0)) if _is_uint(doc.get("revision", 0)) else 0,
		"updated_at": updated if is_utc_iso(updated) else UNKNOWN_TIME,
	}
	# Older first clears and their claimed rewards (history).
	var claimed_sorted: Array = []
	for rid in _strings(doc.get("claimed_rewards", [])):
		var sid := _reward_stage(rid)
		if EggRules.is_safe_id(sid) and not claimed_sorted.has(rid):
			claimed_sorted.append(rid)
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		var keys: Array = (raw_clears as Dictionary).keys()
		keys.sort()
		for sid_raw in keys:
			if not sid_raw is String or not EggRules.is_safe_id(str(sid_raw)):
				continue
			var sid: String = str(sid_raw)
			var entry: Variant = (raw_clears as Dictionary)[sid_raw]
			if not entry is Dictionary:
				continue
			var at_raw: Variant = (entry as Dictionary).get("first_clear_at", "")
			var at: String = str(at_raw) if at_raw is String and is_utc_iso(str(at_raw)) else UNKNOWN_TIME
			clears[sid] = {"first_clear_at": at}
	# Egg and AI challenge fields. Returns the lines that have hatched.
	var hatched_families: Array = EggRules.sanitize_into(doc, out, idx)
	# Existing saves keep their unlocks; a new save starts by choosing one starter.
	var unlocked_set := {}
	for fam in _strings(doc.get("unlocked", [])):
		var mapped: String = idx.map_family(fam)
		if idx.has_family(mapped):
			unlocked_set[mapped] = true
	for fam in hatched_families:
		unlocked_set[str(fam)] = true
	# Older onboarding saves can have too few eligible starter eggs to field
	# an Adventure party. Completed parties already get the usual Johto starters.
	if not unlocked_set.is_empty() and unlocked_set.size() < ContentIndex.TEAM_SIZE \
			and not idx.adventure_roster.is_empty() and not out["eggs"].is_empty():
		var owned := EggRules.owned_families(out)
		owned.merge(unlocked_set)
		var eligible: Array = idx.adventure_families_from(owned.keys())
		for family in idx.starter_families:
			if eligible.size() >= ContentIndex.TEAM_SIZE:
				break
			if idx.adventure_allows(family) and not eligible.has(family):
				eligible.append(family)
				unlocked_set[family] = true
	# With a full first team, unlock the starters of the newer generations.
	if unlocked_set.size() >= ContentIndex.TEAM_SIZE:
		for fam in idx.automatic_unlocks:
			unlocked_set[fam] = true
	var unlocked: Array = []
	for fam in idx.families:
		if unlocked_set.has(fam):
			unlocked.append(fam)
	out["unlocked"] = unlocked
	var seen_set := {}
	for fid in _strings(doc.get("seen", [])):
		seen_set[idx.map_form(fid)] = true
	var seen: Array = []
	for f in idx.forms:
		var fid: String = str((f as Dictionary)["id"])
		if seen_set.has(fid):
			seen.append(fid)
	out["seen"] = seen
	out["stage_clears"] = clears
	out["claimed_rewards"] = claimed_sorted
	# To announce: only sources that were rewarded, unique, in the order of the rewards.
	var wanted := {}
	for rid in _strings(doc.get("unannounced_rewards", [])):
		wanted[rid] = true
	var unannounced: Array = []
	for src in out["rewarded_run_ids"]:
		if wanted.has(str(src)):
			unannounced.append(str(src))
	out["unannounced_rewards"] = unannounced
	var settled: Array = []
	var settled_set := {}
	for bid in _strings(doc.get("settled_battles", [])):
		if bid != "" and bid.length() <= MAX_ID_LENGTH and not settled_set.has(bid):
			settled_set[bid] = true
			settled.append(bid)
	if settled.size() > MAX_SETTLED:
		settled = settled.slice(settled.size() - MAX_SETTLED)
	out["settled_battles"] = settled
	out["team"] = repair_team(_strings(doc.get("team", [])), unlocked, idx)
	out["online_team"] = repair_team(_strings(doc.get("online_team", doc.get("team", []))), unlocked, idx)
	out["settings"] = sanitize_settings(doc.get("settings", {}))
	var pending_encounters: Array = []
	if int(out.get("egg_marks", 0)) > 0:
		for fam in _strings(doc.get("pending_encounter_families", [])):
			if idx.tier_of_family(fam) != "" and not pending_encounters.has(fam):
				pending_encounters.append(fam)
	out["pending_encounter_families"] = pending_encounters.slice(0, 9)
	return out


# Repairs a team: keeps unlocked, distinct members (after id mapping) and fills up to 3 with starters, then other unlocks.
static func repair_team(team: Array, unlocked: Array, idx) -> Array:
	var open := {}
	for fam in unlocked:
		open[str(fam)] = true
	var out: Array = []
	for raw in team:
		var fam: String = idx.map_family(str(raw))
		if open.has(fam) and not out.has(fam) and out.size() < ContentIndex.TEAM_SIZE:
			out.append(fam)
	var fill: Array = []
	for fam in idx.starter_families:
		fill.append(str(fam))
	fill.append_array(unlocked)
	for fam in fill:
		if out.size() >= ContentIndex.TEAM_SIZE:
			break
		if open.has(fam) and not out.has(fam):
			out.append(fam)
	return out


# Keeps only valid settings that were explicitly saved. No defaults, so an import cannot overwrite local settings with them.
static func sanitize_settings(raw: Variant) -> Dictionary:
	var s: Dictionary = raw if raw is Dictionary else {}
	var out := {}
	var lang: Variant = s.get("language", null)
	if lang is String and str(lang) != "" and str(lang).length() <= 16:
		out["language"] = str(lang)
	var vol: Variant = s.get("sfx_volume", null)
	if (vol is float or vol is int) and is_finite(float(vol)):
		out["sfx_volume"] = clampf(float(vol), 0.0, 1.0)
	var mute: Variant = s.get("muted", null)
	if mute is bool:
		out["muted"] = bool(mute)
	return out


static func _strings(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is String:
				out.append(str(x))
	return out


static func _reward_stage(reward: String) -> String:
	if not (reward.begins_with("stage:") and reward.ends_with(":first_clear")):
		return ""
	return reward.substr(6, reward.length() - 6 - ":first_clear".length())


# Whitelist serialization: save fields only, keys sorted, integers without decimals.
static func serialize(doc: Dictionary) -> String:
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		for sid in raw_clears:
			var entry: Variant = (raw_clears as Dictionary)[sid]
			if entry is Dictionary:
				clears[str(sid)] = {"first_clear_at": str((entry as Dictionary).get("first_clear_at", ""))}
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": str(doc.get("player_id", "")),
		"lineage": str(doc.get("lineage", "")),
		"write_id": str(doc.get("write_id", "")),
		"revision": int(doc.get("revision", 0)),
		"updated_at": str(doc.get("updated_at", "")),
		"unlocked": _strings(doc.get("unlocked", [])),
		"seen": _strings(doc.get("seen", [])),
		"stage_clears": clears,
		"claimed_rewards": _strings(doc.get("claimed_rewards", [])),
		"settled_battles": _strings(doc.get("settled_battles", [])),
		"unannounced_rewards": _strings(doc.get("unannounced_rewards", [])),
		"team": _strings(doc.get("team", [])),
		"online_team": _strings(doc.get("online_team", doc.get("team", []))),
		"settings": sanitize_settings(doc.get("settings", {})),
		"egg_marks": int(doc.get("egg_marks", 0)),
		"egg_awards_count": int(doc.get("egg_awards_count", 0)),
		"rare_drought": int(doc.get("rare_drought", 0)),
		"eggs": _records(doc.get("eggs", []), EGG_KEYS),
		"claimed_egg_sources": _strings(doc.get("claimed_egg_sources", [])),
		"incubator_egg_id": str(doc["incubator_egg_id"]) if doc.get("incubator_egg_id", null) is String else null,
		"time_floor_utc": str(doc.get("time_floor_utc", UNKNOWN_TIME)),
		"time_anomalies": _records(doc.get("time_anomalies", []), ANOMALY_KEYS),
		"pending_coop_results": _records(doc.get("pending_coop_results", []), COOP_KEYS),
		"tips_shown": _strings(doc.get("tips_shown", [])),
		"legacy_v1": bool(doc.get("legacy_v1", false)),
		"pending_win_quality": _ints(doc.get("pending_win_quality", [])),
		"pending_encounter_families": _strings(doc.get("pending_encounter_families", [])),
		"pve_run_seq": int(doc.get("pve_run_seq", 0)),
		"pve_settled_seq": int(doc.get("pve_settled_seq", 0)),
		"active_run": _active_run_out(doc.get("active_run", null)),
		"last_template": _string_map(doc.get("last_template", {})),
		"rewarded_run_ids": _strings(doc.get("rewarded_run_ids", [])),
		"rewarded_difficulty": _string_map(doc.get("rewarded_difficulty", {})),
		"rewarded_pve_results": _pve_reward_records(doc.get("rewarded_pve_results", {})),
		"pve_stats": _stats_out(doc.get("pve_stats", {})),
		"legacy_v2": bool(doc.get("legacy_v2", false)),
	}
	return JSON.stringify(out, "", true)


static func _pve_reward_records(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for source in v:
			var result: Variant = v[source]
			if source is String and result is Dictionary and result.get("won") is bool and result.get("dex_form") is String:
				out[source] = {"won": result["won"], "dex_form": result["dex_form"]}
	return out


static func _ints(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is int or x is float:
				out.append(int(x))
	return out


static func _string_map(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			out[str(k)] = str((v as Dictionary)[k])
	return out


static func _stats_out(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for d in v:
			var e: Variant = (v as Dictionary)[d]
			var rec := {}
			for k in STAT_KEYS:
				rec[k] = int((e as Dictionary).get(k, 0)) if e is Dictionary else 0
			out[str(d)] = rec
	return out


static func _active_run_out(v: Variant) -> Variant:
	if not v is Dictionary:
		return null
	var rec := {}
	for k in ACTIVE_RUN_KEYS:
		var x: Variant = (v as Dictionary).get(k, null)
		if k == "encounter_json" and not x is String:
			continue
		if k == "seq":
			rec[k] = int(x) if (x is int or x is float) else 0
		else:
			rec[k] = str(x) if x is String else ""
	return rec


# Whitelisted records: only the fields in `keys`, null where missing.
static func _records(v: Variant, keys: Array[String]) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is Dictionary:
				var rec := {}
				for k in keys:
					rec[k] = (e as Dictionary).get(k, null)
				out.append(rec)
	return out


# Parses stored text: {ok, doc, error, from_version}, error being missing / corrupt / newer_version.
func decode(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {"ok": false, "doc": {}, "error": "missing", "from_version": -1}
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	var raw: Dictionary = json.data
	var ver: Variant = raw.get("schema_version", null)
	if not _is_uint(ver):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	if int(ver) > SCHEMA_VERSION:
		return {"ok": false, "doc": {}, "error": ERR_NEWER, "from_version": int(ver)}
	var fmt: Variant = raw.get("format", "")
	if int(ver) >= 1 and not (fmt is String and fmt == FORMAT):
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


# Merges a newer save of the same lineage written by another tab (stored) with this tab's state (mine). Unlocks, seen forms,
# clears, claimed, announced and settled lists are united; team, settings, player_id, lineage, revision and write_id come
# from stored. Eggs cannot be added up or united: only wins unknown to `stored` are replayed on it
# (egg_rules.merge_into). An egg keeps the more advanced hatching state, and solo run counters never go back.
static func merge(stored: Dictionary, mine: Dictionary, idx = null) -> Dictionary:
	var out: Dictionary = stored.duplicate(true)
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles"]:
		var list: Array = _strings(out.get(key, []))
		var have := {}
		for x in list:
			have[x] = true
		for x in _strings(mine.get(key, [])):
			if not have.has(x):
				have[x] = true
				list.append(x)
		out[key] = list
	# Rewards to announce: add only wins that `stored` has not rewarded. If it has rewarded one without listing it, another tab
	# has already shown it.
	var stored_rewarded := {}
	for rid in _strings(stored.get("rewarded_run_ids", [])):
		stored_rewarded[rid] = true
	var pending: Array = _strings(stored.get("unannounced_rewards", []))
	for rid in _strings(mine.get("unannounced_rewards", [])):
		if not stored_rewarded.has(rid) and not pending.has(rid):
			pending.append(rid)
	out["unannounced_rewards"] = pending
	var clears: Dictionary = (out.get("stage_clears", {}) as Dictionary).duplicate(true)
	var mine_clears: Variant = mine.get("stage_clears", {})
	if mine_clears is Dictionary:
		for sid in mine_clears:
			var at: String = str(((mine_clears as Dictionary)[sid] as Dictionary).get("first_clear_at", ""))
			clears[sid] = {"first_clear_at": earlier_time(str((clears[sid] as Dictionary).get("first_clear_at", "")), at) if clears.has(sid) else at}
	out["stage_clears"] = clears
	EggRules.merge_into(out, mine, idx if idx != null else ContentIndex.load_default())
	if int(out.get("egg_marks", 0)) > 0:
		var candidates: Array = _strings(out.get("pending_encounter_families", []))
		for fam in _strings(mine.get("pending_encounter_families", [])):
			if not candidates.has(fam):
				candidates.append(fam)
		out["pending_encounter_families"] = candidates.slice(0, 9)
	else:
		out["pending_encounter_families"] = []
	return out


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
	if not _is_uint(ver) or int(ver) < 1:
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
	if not _is_uint((pj.data as Dictionary).get("schema_version")) or int((pj.data as Dictionary)["schema_version"]) != int(ver):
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
