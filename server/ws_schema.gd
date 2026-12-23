extends RefCounted

# Type checks of incoming WebSocket messages, after Serde decoding and before Room. Returns "" if all fields have the right type,
# else an English description that ws_server handles as bad_message: before authentication an error and a close; afterwards an
# intent with a valid seq gets ack{ok: false, reason: "bad_message"} and anything else an error. Room and BattleSim check the
# meaning (state, card in hand, target on the field).

const INTENTS: Array[String] = ["ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping", "support"]
const MAX_TEAM_ITEMS := 8
const MAX_TYPE_LEN := 32
const MAX_ID_LEN := 128
const MAX_TS_LEN := 64
const MAX_SEQ := 9007199254740991.0
const MAX_CAPS := 8
const MAX_HASH_LEN := 32
const MAX_TICK := 10000000.0


static func validate(msg: Dictionary) -> String:
	var t: Variant = msg.get("t", null)
	if not t is String or str(t).is_empty() or str(t).length() > MAX_TYPE_LEN:
		return "Missing or invalid message type."
	match str(t):
		"hello":
			if not _is_finite_number(msg.get("v", null)):
				return "hello.v must be a number."
			if not _is_short_string(msg.get("room_id", null), MAX_ID_LEN):
				return "hello.room_id must be a string."
			if not _is_short_string(msg.get("session_token", null), MAX_ID_LEN):
				return "hello.session_token must be a string."
			if msg.has("caps") and not _is_short_string_array(msg["caps"], MAX_CAPS, MAX_TYPE_LEN):
				return "hello.caps must be an array of short strings."
		"lane":
			# Progress of a local co-op lane (docs/coop_local_lanes.md): {match_seq, tick, hash_tick?, hash?, over?, decline?}; hash and
			# hash_tick come together.
			if not _is_tick(msg.get("tick", null)):
				return "lane.tick must be a non-negative integer."
			if msg.has("hash") or msg.has("hash_tick"):
				if not _is_tick(msg.get("hash_tick", null)) or not _is_short_string(msg.get("hash", null), MAX_HASH_LEN):
					return "lane.hash / hash_tick must come together."
				if float(msg["hash_tick"]) > float(msg["tick"]):
					return "lane.hash_tick must not exceed tick."
			if msg.has("over") and not msg["over"] is bool:
				return "lane.over must be a boolean."
			if msg.has("decline") and not msg["decline"] is bool:
				return "lane.decline must be a boolean."
			if msg.has("match_seq") and not _is_tick(msg["match_seq"]):
				return "lane.match_seq must be a non-negative integer."
		"ping":
			if msg.has("ts"):
				var ts: Variant = msg["ts"]
				if not (ts == null or _is_finite_number(ts) or _is_short_string(ts, MAX_TS_LEN)):
					return "ping.ts must be a number or short string."
		"ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping", "support":
			if parse_seq(msg.get("seq", null)) < 1:
				return "Missing or invalid seq."
			if t == "support":
				if msg.get("kind", null) not in ["shield", "partner"]:
					return "support.kind must be shield or partner."
				if msg.has("unit_id") and not _is_short_string(msg["unit_id"], MAX_ID_LEN):
					return "support.unit_id must be a string."
			# Only `ready` matters; the `eligible` field of older clients is ignored.
			if t == "ready" and not msg.get("ready", null) is bool:
				return "ready.ready must be a boolean."
			if t == "set_difficulty" and not _is_short_string(msg.get("difficulty", null), MAX_ID_LEN):
				return "set_difficulty.difficulty must be a string."
			if t == "set_team" and not _is_short_string_array(msg.get("team", null), MAX_TEAM_ITEMS, MAX_ID_LEN):
				return "set_team.team must be an array of strings."
			if t == "select_opponent" and not _is_short_string(msg.get("template_id", null), MAX_ID_LEN):
				return "select_opponent.template_id must be a string."
			if t == "team_ping" and msg.get("kind", null) not in ["focus", "shield"]:
				return "team_ping.kind must be focus or shield."
			if t == "play_card":
				if not _is_short_string(msg.get("card_id", null), MAX_ID_LEN):
					return "play_card.card_id must be a string."
				if msg.has("tick") and not _is_tick(msg["tick"]):
					return "play_card.tick must be a non-negative integer."
				if msg.has("match_seq") and not _is_tick(msg["match_seq"]):
					return "play_card.match_seq must be a non-negative integer."
				var problem := _target_problem(msg.get("target", null))
				if problem != "":
					return problem
		_:
			return "Unknown message type."
	return ""


# A valid seq as a positive integer, otherwise -1.
static func parse_seq(v: Variant) -> int:
	if v is int:
		var i: int = v
		return i if i >= 1 else -1
	if v is float:
		var f: float = v
		if is_finite(f) and f >= 1.0 and f <= MAX_SEQ and f == floorf(f):
			return int(f)
	return -1


static func _target_problem(v: Variant) -> String:
	if v == null:
		return ""
	if not v is Dictionary:
		return "play_card.target must be an object."
	var d: Dictionary = v
	if d.has("unit_id") and not _is_short_string(d["unit_id"], MAX_ID_LEN):
		return "play_card.target.unit_id must be a string."
	if d.has("point"):
		var p: Variant = d["point"]
		if not p is Vector2 or not (p as Vector2).is_finite():
			return "play_card.target.point must be a finite Vector2."
	return ""


static func _is_tick(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0 and float(v) <= MAX_TICK
	if v is float:
		var f: float = v
		return is_finite(f) and f >= 0.0 and f <= MAX_TICK and f == floorf(f)
	return false


static func _is_finite_number(v: Variant) -> bool:
	if v is int:
		return true
	return v is float and is_finite(float(v))


static func _is_short_string_array(v: Variant, max_items: int, max_len: int) -> bool:
	if not v is Array:
		return false
	var arr: Array = v
	if arr.size() > max_items:
		return false
	for item in arr:
		if not _is_short_string(item, max_len):
			return false
	return true


static func _is_short_string(v: Variant, max_len: int) -> bool:
	return v is String and str(v).length() <= max_len
