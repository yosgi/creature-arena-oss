extends RefCounted

# Storage of co-op challenge results that clients can still claim.
# - Each human seat gets a claim_token (32 random bytes as hex) at the start. Only its SHA-256 is stored, as the key.
# - At the end of a battle each seat's coop_result is saved atomically to coop_results_path: write <path>.tmp in the same
# directory, flush and close, then rename over the file.
# - Loaded at startup, so results survive a restart, and removed after coop_result_ttl. Loading never writes: expired entries are
# only dropped in memory and a corrupt file is renamed just before the first write. A candidate process started on a private
# port during deployment therefore never competes with the live one.
# - Above coop_result_max_records, records without a reward are removed first, then the earliest to expire. This bounds disk
# use and rewrite time.
# - Lookups compare digests in constant time. Plain tokens never reach the disk or the logs.
# expires_unix and created_unix are Unix seconds (UTC) from an injectable wall clock.

const Secure := preload("res://server/secure.gd")

const FORMAT := "creature-arena-coop-results"
const SCHEMA_VERSION := 1
const INT_FIELDS: Array[String] = ["match_seq"]

var path: String = ""  # user:// / res:// / absolute path
var ttl: float = 604800.0
var max_records: int = 2000
var wall_clock: Callable = Callable()
var log = null
var records: Dictionary = {}     # sha256(claim_token).hex -> {"result": Dictionary, "created_unix": float, "expires_unix": float}
var save_count: int = 0  # successful writes, for tests and monitoring
var last_error: String = ""
var _corrupt_pending: bool = false  # the loaded file was corrupt: rename it before the first write


func _init(p_path: String, p_ttl: float, p_max_records: int, p_wall_clock: Callable = Callable(), p_log = null) -> void:
	path = p_path
	ttl = maxf(1.0, p_ttl)
	max_records = maxi(1, p_max_records)
	wall_clock = p_wall_clock
	log = p_log


func now_unix() -> float:
	if wall_clock.is_valid():
		return float(wall_clock.call())
	return Time.get_unix_time_from_system()


# Unix seconds -> "YYYY-MM-DDTHH:MM:SSZ" (UTC).
static func utc_iso(unix: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(floor(unix)), false) + "Z"


func absolute_path() -> String:
	if path.begins_with("user://") or path.begins_with("res://"):
		return ProjectSettings.globalize_path(path)
	if not path.is_absolute_path():
		return ProjectSettings.globalize_path("res://").path_join(path)
	return path


func count() -> int:
	return records.size()


# Loads at startup, read-only. A corrupt file starts an empty set and is kept as <path>.corrupt-<unix> before the first write.
func load_file() -> void:
	records = {}
	_corrupt_pending = false
	var abs_path := absolute_path()
	if not FileAccess.file_exists(abs_path):
		return
	var text := FileAccess.get_file_as_string(abs_path)
	var json := JSON.new()
	var ok := json.parse(text) == OK and json.data is Dictionary
	var data: Dictionary = json.data if ok else {}
	if ok and (str(data.get("format", "")) != FORMAT or not data.get("records", null) is Dictionary):
		ok = false
	if not ok:
		_corrupt_pending = true
		_log_error("coop_results_corrupt", {"file": abs_path.get_file(), "action": "kept; moved aside before the next write"})
		return
	var raw: Dictionary = data["records"]
	var dropped := 0
	for k in raw:
		var key := str(k)
		var rec: Variant = raw[k]
		if not Secure.is_hex_token(key, 64) or not rec is Dictionary:
			dropped += 1
			continue
		var r: Dictionary = rec
		if not r.get("result", null) is Dictionary or not _is_number(r.get("expires_unix", null)):
			dropped += 1
			continue
		var result: Dictionary = r["result"]
		for f in INT_FIELDS:
			if _is_number(result.get(f, null)):
				result[f] = int(result[f])
		records[key] = {
			"result": result,
			"created_unix": float(r.get("created_unix", 0.0)) if _is_number(r.get("created_unix", null)) else 0.0,
			"expires_unix": float(r["expires_unix"]),
		}
	var expired := _purge_expired(now_unix())
	_log_info("coop_results_loaded", {"records": records.size(), "dropped": dropped, "expired": expired})


static func _is_number(v: Variant) -> bool:
	return (v is int) or (v is float and is_finite(float(v)))


# Saves the results of one battle in a single atomic write; entries: [{digest: PackedByteArray, result: Dictionary}].
func put_many(entries: Array) -> bool:
	if entries.is_empty():
		return true
	var now := now_unix()
	for e in entries:
		var entry: Dictionary = e
		var digest: PackedByteArray = entry["digest"]
		if digest.size() != 32:
			continue
		var result: Dictionary = entry["result"]
		records[digest.hex_encode()] = {"result": result.duplicate(true), "created_unix": now, "expires_unix": now + ttl}
	_purge_expired(now)
	_enforce_cap()
	return save()


# Result for a claim_token; {} if unknown, malformed or expired.
func find(token: String) -> Dictionary:
	var key := _key_for(token)
	if key.is_empty():
		return {}
	var rec: Dictionary = records[key]
	if float(rec["expires_unix"]) <= now_unix():
		records.erase(key)
		save()
		return {}
	var result: Dictionary = rec["result"]
	return result.duplicate(true)


# Confirms a claim: deletes the record and saves. Returns whether there was one.
func remove(token: String) -> bool:
	var key := _key_for(token)
	if key.is_empty():
		return false
	records.erase(key)
	save()
	return true


# After the index lookup, compares the computed digest with the one decoded from the key in constant time.
func _key_for(token: String) -> String:
	if not Secure.is_hex_token(token, 64):
		return ""
	var digest := Secure.sha256(token)
	var key := digest.hex_encode()
	if not records.has(key):
		return ""
	if not Secure.digest_equals(digest, key.hex_decode()):
		return ""
	return key


# Removes expired records (at startup and regularly), saves if any were removed and returns how many.
func purge() -> int:
	var n := _purge_expired(now_unix())
	if n > 0:
		_log_info("coop_results_purged", {"removed": n, "records": records.size()})
		save()
	return n


func _purge_expired(now: float) -> int:
	var n := 0
	for key in records.keys():
		var rec: Dictionary = records[key]
		if float(rec["expires_unix"]) <= now:
			records.erase(key)
			n += 1
	return n


# Above the limit: remove records without a reward first, then by expires_unix, earliest first.
func _enforce_cap() -> void:
	if records.size() <= max_records:
		return
	var keys: Array = records.keys()
	# Records without a reward go first, so that mass-created rooms cannot push out wins that players have not claimed.
	keys.sort_custom(func(a, b):
		var ra: Dictionary = records[a]
		var rb: Dictionary = records[b]
		var wa := bool((ra.get("result", {}) as Dictionary).get("rewardable", false))
		var wb := bool((rb.get("result", {}) as Dictionary).get("rewardable", false))
		if wa != wb:
			return not wa
		return float(ra["expires_unix"]) < float(rb["expires_unix"]))
	var excess := records.size() - max_records
	for i in excess:
		records.erase(keys[i])
	_log_warn("coop_results_capped", {"evicted": excess, "max_records": max_records})


# Atomic write: <path>.tmp -> flush and close -> rename.
func save() -> bool:
	var abs_path := absolute_path()
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	if _corrupt_pending and FileAccess.file_exists(abs_path):
		var aside := "%s.corrupt-%d" % [abs_path, int(now_unix())]
		if DirAccess.rename_absolute(abs_path, aside) != OK:
			return _save_failed("corrupt_move_failed")
		_log_warn("coop_results_corrupt_moved", {"moved_to": aside.get_file()})
	_corrupt_pending = false
	var tmp := abs_path + ".tmp"
	var text := JSON.stringify({"format": FORMAT, "schema_version": SCHEMA_VERSION, "records": records})
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return _save_failed("open_failed")
	f.store_string(text)
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return _save_failed("write_failed")
	if DirAccess.rename_absolute(tmp, abs_path) != OK:
		DirAccess.remove_absolute(tmp)
		return _save_failed("rename_failed")
	save_count += 1
	last_error = ""
	return true


func _save_failed(why: String) -> bool:
	last_error = why
	_log_error("coop_results_save_failed", {"reason": why})
	return false


func disk_bytes() -> int:
	var abs_path := absolute_path()
	if not FileAccess.file_exists(abs_path):
		return 0
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


func _log_info(event: String, fields: Dictionary) -> void:
	if log != null:
		log.info(event, "", fields)


func _log_warn(event: String, fields: Dictionary) -> void:
	if log != null:
		log.warn(event, "", fields)


func _log_error(event: String, fields: Dictionary) -> void:
	if log != null:
		log.error(event, "", fields)
