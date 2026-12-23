extends RefCounted

# Storage backends of the single-player save. Common duck-typed interface, so tests can inject any implementation:
# read(key) -> {"ok": bool, "text": String, "error": String}   a missing key gives ok and text == ""
# write(key, text) -> String   "" when the storage reports success, else write_failed / quota_exceeded / unavailable
# remove(key) -> void
# kind() -> String
# A reported success does not prove that the data was stored, so save_store reads back after every write.
# - BridgeBackend: web, localStorage through web_bridge.gd.
# - FileBackend: desktop, user://progress/<key>.json, written to a temporary file and renamed.
# - MemoryBackend: tests, with fault injection.

const QUOTA_EXCEEDED := "quota_exceeded"
const WRITE_FAILED := "write_failed"
const UNAVAILABLE := "unavailable"


# ---------------------------------------------------------------- memory (tests)

class MemoryBackend extends RefCounted:
	var data: Dictionary = {}            # key -> text
	var fail_writes := ""  # not empty: every write returns this error code
	var fail_reads := false  # every read fails (storage disabled)
	var fail_keys: Dictionary = {}  # key -> error code: writing just this key fails
	var silent_drop_keys: Dictionary = {}  # key -> true: reports success without storing (like a local_set that swallows an exception)
	var quota_bytes := -1  # >= 0: a write that would exceed this total is refused with quota_exceeded
	var tamper_reads: Callable  # (key, text) -> String: alters what is read, to simulate a failed read-back
	var writes: Array = []  # writes as [key, error]
	var ops: Array = []  # operations in order as ["read" | "write", key]

	func kind() -> String:
		return "memory"

	func read(key: String) -> Dictionary:
		ops.append(["read", key])
		if fail_reads:
			return {"ok": false, "text": "", "error": UNAVAILABLE}
		var text: String = str(data.get(key, ""))
		if tamper_reads.is_valid():
			text = str(tamper_reads.call(key, text))
		return {"ok": true, "text": text, "error": ""}

	func write(key: String, text: String) -> String:
		ops.append(["write", key])
		var err := fail_writes
		if err == "" and fail_keys.has(key):
			err = str(fail_keys[key])
		if err == "" and quota_bytes >= 0:
			var total := text.to_utf8_buffer().size()
			for k in data:
				if k != key:
					total += str(data[k]).to_utf8_buffer().size()
			if total > quota_bytes:
				err = QUOTA_EXCEEDED
		writes.append([key, err])
		if err != "":
			return err
		if not silent_drop_keys.has(key):
			data[key] = text
		return ""

	func remove(key: String) -> void:
		data.erase(key)


# ---------------------------------------------------------------- web (localStorage through web_bridge)

class BridgeBackend extends RefCounted:
	var bridge = null
	var cache_enabled := false
	var _cache: Dictionary = {}

	func _init(p_bridge = null) -> void:
		bridge = p_bridge

	func kind() -> String:
		return "web"

	func set_exclusive_cache(enabled: bool) -> void:
		if cache_enabled != enabled:
			_cache.clear()
		cache_enabled = enabled

	func read(key: String) -> Dictionary:
		if bridge == null:
			return {"ok": false, "text": "", "error": UNAVAILABLE}
		if cache_enabled and _cache.has(key):
			return {"ok": true, "text": str(_cache[key]), "error": ""}
		# local_get_checked, if the bridge has it, returns {ok, value} and so tells a missing key from disabled storage.
		if bridge.has_method("local_get_checked"):
			var res: Variant = bridge.call("local_get_checked", key)
			if res is Dictionary:
				var d: Dictionary = res
				var checked := {"ok": bool(d.get("ok", false)), "text": str(d.get("value", "")), "error": "" if bool(d.get("ok", false)) else UNAVAILABLE}
				if cache_enabled and bool(checked["ok"]):
					_cache[key] = checked["text"]
				return checked
		var text := str(bridge.local_get(key))
		if cache_enabled:
			_cache[key] = text
		return {"ok": true, "text": text, "error": ""}

	func write(key: String, text: String) -> String:
		if bridge == null:
			return UNAVAILABLE
		# local_set swallows setItem exceptions (quota, private mode), which only the read-back can detect. local_set_checked, if
		# available, returns "" / "quota_exceeded" / "unavailable".
		if bridge.has_method("local_set_checked"):
			var err := str(bridge.call("local_set_checked", key, text))
			if err == "" and cache_enabled:
				_cache[key] = text
			return err
		bridge.local_set(key, text)
		# Older bridges have no truthful write result; keep reading actual storage.
		_cache.erase(key)
		return ""

	func remove(key: String) -> void:
		_cache.erase(key)
		if bridge != null:
			bridge.local_remove(key)


# ---------------------------------------------------------------- desktop (user://)

class FileBackend extends RefCounted:
	var base_dir := "user://progress"
	var key_paths: Dictionary = {}  # fixed paths of some keys, such as the older user://solo_team.json

	func _init(p_base_dir: String = "user://progress", p_key_paths: Dictionary = {}) -> void:
		base_dir = p_base_dir.trim_suffix("/")
		key_paths = p_key_paths

	func kind() -> String:
		return "file"

	func path_for(key: String) -> String:
		if key_paths.has(key):
			return str(key_paths[key])
		return "%s/%s.json" % [base_dir, key]

	func read(key: String) -> Dictionary:
		var path := path_for(key)
		if not FileAccess.file_exists(path):
			return {"ok": true, "text": "", "error": ""}
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return {"ok": false, "text": "", "error": UNAVAILABLE}
		var text := f.get_as_text()
		f.close()
		return {"ok": true, "text": text, "error": ""}

	func write(key: String, text: String) -> String:
		var path := path_for(key)
		var dir_path := path.get_base_dir()
		if not DirAccess.dir_exists_absolute(dir_path):
			if DirAccess.make_dir_recursive_absolute(dir_path) != OK:
				return UNAVAILABLE
		# Write a temporary file and rename it, so a crash cannot leave half a save.
		var tmp := path + ".tmp"
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		if f == null:
			return WRITE_FAILED
		var ok := f.store_string(text)
		f.flush()
		var err := f.get_error()
		f.close()
		if not ok or err != OK:
			DirAccess.remove_absolute(tmp)
			return WRITE_FAILED
		if DirAccess.rename_absolute(tmp, path) != OK:
			DirAccess.remove_absolute(tmp)
			return WRITE_FAILED
		return ""

	func remove(key: String) -> void:
		var path := path_for(key)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
