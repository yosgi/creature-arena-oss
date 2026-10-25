extends RefCounted

# 入站 WS 消息的字段类型校验（Serde 解码之后、交给 Room 之前）。
# 返回 "" 表示类型全部正确；否则返回英文说明，由 ws_server 走统一的 bad_message 路径：
# 鉴权前回 error bad_message 并关闭；鉴权后（已计入限流）带合法 seq 的意图回 ack{ok:false, reason:"bad_message"}，
# 其余回 error bad_message。语义校验（状态、卡牌是否在手、目标是否在场内）仍由 Room / BattleSim 负责。

const INTENTS: Array[String] = ["ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping"]
const MAX_TEAM_ITEMS := 8
const MAX_TYPE_LEN := 32
const MAX_ID_LEN := 128
const MAX_TS_LEN := 64
const MAX_SEQ := 9007199254740991.0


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
		"ping":
			if msg.has("ts"):
				var ts: Variant = msg["ts"]
				if not (ts == null or _is_finite_number(ts) or _is_short_string(ts, MAX_TS_LEN)):
					return "ping.ts must be a number or short string."
		"ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping":
			if parse_seq(msg.get("seq", null)) < 1:
				return "Missing or invalid seq."
			# v5：ready 只看 ready；v4 的 eligible 字段被忽略（不校验类型）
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
				var problem := _target_problem(msg.get("target", null))
				if problem != "":
					return problem
		_:
			return "Unknown message type."
	return ""


# 合法 seq 返回正整数，否则 -1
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
