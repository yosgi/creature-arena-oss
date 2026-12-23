extends RefCounted

# Safe parsing of client input (WebSocket frames, HTTP bodies, URL paths). No client bytes may make the engine print an ERROR
# or WARNING, which spans several lines and bypasses the structured log. Cases found in Godot 4.7:
# - get_string_from_utf8() prints one error per invalid byte. The protocol is ASCII only, so input with non-ASCII bytes or NUL
# is rejected; it is decoded as latin-1 and compared by its UTF-8 length.
# - A \u0000 escape in a JSON string prints "Unexpected NUL character": rejected.
# - An exponent above 511 prints "Exponent too high": three or more exponent digits outside strings are rejected, as real clients
# never send them.
# Every failure returns null, which callers handle as bad_message.

static var _exp_re: RegEx = null


static func _exponent_re() -> RegEx:
	if _exp_re == null:
		_exp_re = RegEx.new()
		# Consume whole JSON strings first (possessive quantifiers, so no catastrophic backtracking), else match a long exponent.
		_exp_re.compile("\"(?:[^\"\\\\]++|\\\\.)*+\"|[eE][+-]?[0-9]{3,}")
	return _exp_re


# The text if it is pure ASCII without NUL, otherwise null.
static func ascii_text(bytes: PackedByteArray) -> Variant:
	if bytes.is_empty():
		return ""
	var text := bytes.get_string_from_ascii()  # latin-1: prints no errors and stops at NUL
	if text.to_utf8_buffer().size() != bytes.size():
		return null
	return text


# Parses a JSON object; null for anything else. Does not apply Serde decoding.
static func parse_json_object(bytes: PackedByteArray) -> Variant:
	var text: Variant = ascii_text(bytes)
	if text == null:
		return null
	var s: String = text
	if s.contains("\\u0000"):
		return null
	for m in _exponent_re().search_all(s):
		var match_text: String = (m as RegExMatch).get_string()
		if not match_text.begins_with("\""):
			return null
	var json := JSON.new()
	if json.parse(s) != OK:
		return null
	if not json.data is Dictionary:
		return null
	return json.data


static func is_finite_number(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return is_finite(float(v))
	return false
