extends RefCounted

# 单人存档的存储后端。统一接口（鸭子类型，测试可注入任意实现）：
#   read(key) -> {"ok": bool, "text": String, "error": String}   键不存在：ok 且 text == ""
#   write(key, text) -> String   "" 表示存储层报告成功；否则错误码（write_failed / quota_exceeded / unavailable）
#   remove(key) -> void
#   kind() -> String
# 存储层"报告成功"不等于真的写进去了：save_store 每次写后都读回比对。
# - BridgeBackend：Web，经 web_bridge.gd 的 local_get / local_set（localStorage）。
# - FileBackend：桌面，user://progress/<key>.json，先写临时文件再改名。
# - MemoryBackend：测试，带故障注入（写失败、配额、静默丢写、读回篡改、读失败）。

const QUOTA_EXCEEDED := "quota_exceeded"
const WRITE_FAILED := "write_failed"
const UNAVAILABLE := "unavailable"


# ---------------------------------------------------------------- 内存（测试）

class MemoryBackend extends RefCounted:
	var data: Dictionary = {}            # key -> text
	var fail_writes := ""                # 非空：所有写入返回该错误码
	var fail_reads := false              # 所有读取失败（存储被禁用）
	var fail_keys: Dictionary = {}       # key -> 错误码：只让某个键写失败
	var silent_drop_keys: Dictionary = {}  # key -> true：报告成功但没写进去（模拟 local_set 吞掉异常）
	var quota_bytes := -1                # >= 0：写入后总字节数超出即 quota_exceeded（不写入）
	var tamper_reads: Callable           # (key, text) -> String：读取时篡改（模拟读回不一致）
	var writes: Array = []               # 写入记录 [key, error]
	var ops: Array = []                  # 操作顺序 ["read" | "write", key]（测试写入顺序）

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


# ---------------------------------------------------------------- Web（localStorage 经 web_bridge）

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
		# 兼容：若 web_bridge 提供 local_get_checked（返回 {ok, value}），可区分"无此键"与"存储被禁用"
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
		# 兼容：web_bridge 现有 local_set 吞掉 setItem 异常（配额满、隐私模式），只能靠读回比对发现；
		# 若桥提供 local_set_checked（返回 "" / "quota_exceeded" / "unavailable"），直接用它的错误码。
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


# ---------------------------------------------------------------- 桌面（user://）

class FileBackend extends RefCounted:
	var base_dir := "user://progress"
	var key_paths: Dictionary = {}       # 个别键的固定路径（如旧版 user://solo_team.json）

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
		# 先写临时文件再改名，避免写到一半崩溃留下半截主存档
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
