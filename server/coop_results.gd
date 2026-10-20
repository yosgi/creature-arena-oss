extends RefCounted

# 合作随机挑战（coop_pve）结算凭据存储（docs/v6_contract.md 第 7 节；格式与 v4 相同）：
# - 开战时每个真人席位一个 claim_token（32 字节 CSPRNG hex），这里只存其 SHA-256（hex 作键）；
# - 对局结束写入该席位的 coop_result，原子持久化到 coop_results_path（默认 user://coop_results.json）：
#   先写同目录临时文件 <path>.tmp，flush / close 成功后 rename 覆盖正式文件（POSIX rename 原子）；
# - 进程启动时加载（服务重启后仍可用 claim_token 取回）；按 coop_result_ttl（默认 7 天）过期清理；
#   加载本身从不写盘（过期只在内存中剔除、损坏文件推迟到第一次写盘前才改名保留），因此部署脚本在私有端口上
#   试启动的候选进程只读这个文件，不会与正在服务的进程争写；
#   记录数超过 coop_result_max_records 时先清除最早过期的（限定磁盘占用与每次重写的耗时）；
# - 取回 / 确认：定长比较（摘要索引命中后再对两边摘要做与内容无关的比较）；令牌明文从不落盘、不进日志。
# 时间：expires_unix / created_unix 为 Unix 秒（UTC），由可注入的墙钟提供。

const Secure := preload("res://server/secure.gd")

const FORMAT := "creature-arena-coop-results"
const SCHEMA_VERSION := 1
const INT_FIELDS: Array[String] = ["match_seq"]

var path: String = ""            # user:// / res:// / 绝对路径
var ttl: float = 604800.0
var max_records: int = 2000
var wall_clock: Callable = Callable()
var log = null
var records: Dictionary = {}     # sha256(claim_token).hex -> {"result": Dictionary, "created_unix": float, "expires_unix": float}
var save_count: int = 0          # 成功写盘次数（测试 / 运维观察）
var last_error: String = ""
var _corrupt_pending: bool = false   # 加载时发现文件损坏：第一次写盘前先把原文件改名保留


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


# Unix 秒 → "YYYY-MM-DDTHH:MM:SSZ"（UTC）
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


# 启动时加载（只读）。文件损坏时从空集合开始，第一次写盘前把原文件改名为 <path>.corrupt-<unix> 保留现场（不静默覆盖）。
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


# 一次对局结束：写入各席位的结果（entries: [{digest: PackedByteArray, result: Dictionary}]），一次原子写盘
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


# 用 claim_token 取结果；未知 / 格式不符 / 已过期返回 {}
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


# 确认领取：删除该席位记录并写盘。返回是否删除了记录
func remove(token: String) -> bool:
	var key := _key_for(token)
	if key.is_empty():
		return false
	records.erase(key)
	save()
	return true


# 定长比较：摘要索引命中后，再对计算出的摘要与存储键解出的摘要做与内容无关的比较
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


# 清除过期记录（启动时与定期调用）；有删除时写盘。返回删除条数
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


# 超过上限：按 expires_unix 从早到晚清除
func _enforce_cap() -> void:
	if records.size() <= max_records:
		return
	var keys: Array = records.keys()
	# 先淘汰不可领奖的记录，再按到期先后淘汰，避免刷房挤掉玩家未领取的胜利记录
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


# 原子写：<path>.tmp → flush / close → rename 覆盖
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
