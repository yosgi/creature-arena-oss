extends RefCounted

# 服务端结构化日志：每条一行 JSON {"ts": UTC ISO8601, "level", "event", "room_id", ...}。
# 红线：绝不记录 invite_token / session_token / resume_ticket。调用方本就不应传入令牌，这里再兜底两层：
# 1) 丢弃名字含 token / ticket / authorization / secret / signature / nonce 的字段；
# 2) 任意字符串中 64 位 hex（令牌长度）的片段替换为 [redacted]。room_id 为 32 位 hex，不受影响。

const REDACTED := "[redacted]"
const SECRET_KEY_PARTS: Array[String] = ["token", "ticket", "authorization", "secret", "password", "signature", "nonce"]

var echo: bool = true            # 是否 print 到 stdout
var sink: Callable = Callable()  # 可选：func(line: String)，测试用来捕获输出
var _token_re := RegEx.new()


func _init() -> void:
	_token_re.compile("[0-9a-fA-F]{64}")


func info(event: String, room_id: String = "", fields: Dictionary = {}) -> void:
	write("info", event, room_id, fields)


func warn(event: String, room_id: String = "", fields: Dictionary = {}) -> void:
	write("warn", event, room_id, fields)


func error(event: String, room_id: String = "", fields: Dictionary = {}) -> void:
	write("error", event, room_id, fields)


func write(level: String, event: String, room_id: String, fields: Dictionary) -> void:
	var rec := {"ts": utc_now_iso(), "level": level, "event": event, "room_id": scrub(room_id)}
	for k in fields:
		var key := str(k)
		if is_secret_key(key) or rec.has(key):
			continue
		rec[key] = scrub(fields[k])
	var line := JSON.stringify(rec)
	if echo:
		print(line)
	if sink.is_valid():
		sink.call(line)


static func is_secret_key(key: String) -> bool:
	var lower := key.to_lower()
	for part in SECRET_KEY_PARTS:
		if lower.contains(part):
			return true
	return false


# 递归清洗：字符串中的令牌形片段替换掉；字典中的敏感键丢弃
func scrub(value: Variant) -> Variant:
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME:
			return _token_re.sub(String(value), REDACTED, true)
		TYPE_DICTIONARY:
			var out := {}
			var d: Dictionary = value
			for k in d:
				if is_secret_key(str(k)):
					continue
				out[str(k)] = scrub(d[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for item in value:
				arr.append(scrub(item))
			return arr
		_:
			return value


static func utc_now_iso() -> String:
	var t := Time.get_unix_time_from_system()
	var whole := int(floor(t))
	var ms := int((t - float(whole)) * 1000.0)
	return "%s.%03dZ" % [Time.get_datetime_string_from_unix_time(whole, false), clampi(ms, 0, 999)]
