extends RefCounted

# Structured server log, one JSON object per line: {"ts": UTC ISO 8601, "level", "event", "room_id", ...}.
# Invite tokens, session tokens and resume tickets must never be logged. Callers should not pass them, and as a safety net:
# 1) fields whose name contains token / ticket / authorization / secret / signature / nonce are dropped;
# 2) any 64-digit hex sequence (a token's length) in a string becomes [redacted]. A room_id has 32 digits and is kept.

const REDACTED := "[redacted]"
const SECRET_KEY_PARTS: Array[String] = ["token", "ticket", "authorization", "secret", "password", "signature", "nonce"]

var echo: bool = true  # print to stdout
var sink: Callable = Callable()  # optional func(line: String), used by tests to capture output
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


# Cleans recursively: redacts token-like parts of strings and drops sensitive keys of dictionaries.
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
