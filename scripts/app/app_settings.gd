extends RefCounted

# Application constants and helpers: protocol version, server address, command line, seat rules, safe conversion of
# server fields, and storage of seat credentials and resume tickets.
#
# Credentials {room_id, seat, session_token, ws_url} live in sessionStorage: one set per tab, kept over a reload.
# Resume tickets live in localStorage under RESUME_KEY as {"tickets": [...]}, so they survive closing the tab. Each record is
# {room_id, seat, resume_ticket, expires_at (Unix seconds, UTC), ws_url, invite_path?}. One browser may hold tickets for
# several seats, up to RESUME_MAX_RECORDS. The newest is the one with the largest expires_at.
# Never log session_token, invite_token or resume_ticket, and never put them in URLs, saves or exports.

const SERVER_CONFIG_PATH := "res://data/server_config.json"
# An empty api_base_url means location.origin on the web (client and server on one domain). Set it to the https address of
# the room service when the client is hosted elsewhere.
const CLIENT_CONFIG_PATH := "res://data/client_config.json"
const DESKTOP_DEFAULT_SERVER := "http://localhost:8080"
const CREDENTIALS_KEY := "creature_arena.session"
const CREDENTIAL_FIELDS: Array[String] = ["room_id", "seat", "session_token", "ws_url"]
const RESUME_KEY := "creature_arena.resume"
const RESUME_FIELDS: Array[String] = ["room_id", "resume_ticket", "ws_url"]
# Used when the server gives no lifetime; same as its default of 15 minutes. The maximum guards against absurd values.
const RESUME_DEFAULT_TTL := 900.0
const RESUME_MAX_TTL := 86400.0
const RESUME_MAX_RECORDS := 8

const MODE_1V1 := "1v1"
const MODE_2V2 := "2v2"
# Co-op against random opponents: players s0 and s1 are a1 and a2 on team A. b1 and b2 are AI seats run by the server.
const MODE_COOP := "coop_pve"
const MODES: Array[String] = ["1v1", "2v2", "coop_pve"]
# Lowest protocol version with co-op rooms.
const COOP_MIN_PROTOCOL := 5
# Fixed order. The scores are for display only; the progress service decides rewards.
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const DIFFICULTY_QUALITY := {"easy": 0, "normal": 1, "hard": 2}
const DEFAULT_DIFFICULTY := "easy"
# Different family ids of first-stage creatures.
const COOP_TEAM_SIZE := 3
# s0 is the host and seats fill in order. host and guest are the names used by older servers.
const SEAT_IDS: Array[String] = ["s0", "s1", "s2", "s3"]
const LEGACY_SEATS: Array[String] = ["host", "guest"]
const SEAT_MAP := {
	"1v1": {"s0": ["player", "A"], "s1": ["opponent", "B"]},
	"2v2": {"s0": ["a1", "A"], "s1": ["b1", "B"], "s2": ["a2", "A"], "s3": ["b2", "B"]},
	"coop_pve": {"s0": ["a1", "A"], "s1": ["a2", "A"]},
	"legacy": {"host": ["player", "A"], "guest": ["opponent", "B"]},
}


# Returns null on failure without the engine error that JSON.parse_string prints.
static func parse_json_quiet(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# Safe conversion of server fields: a value of the wrong type becomes the default instead of a script error.
static func to_float(v: Variant, default: float = 0.0) -> float:
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		var f := float(v)
		return f if is_finite(f) else default
	return default


static func to_int(v: Variant, default: int = 0) -> int:
	if typeof(v) == TYPE_INT:
		return int(v)
	if typeof(v) == TYPE_FLOAT and is_finite(float(v)) and absf(float(v)) < 9.0e15:
		return int(v)
	return default


# Anything but a string becomes "", so the interface never shows "<null>" or "5.0".
static func str_of(v: Variant) -> String:
	if v is String or v is StringName:
		return str(v)
	return ""


# Accepts short lower-case identifiers only; otherwise "", and the interface uses a general text.
static func reason_of(v: Variant) -> String:
	var t := str_of(v).strip_edges()
	if t == "" or t.length() > 32:
		return ""
	for i in t.length():
		var c := t[i]
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return ""
	return t


# "A", "B" or "draw", otherwise "".
static func team_of_result(v: Variant) -> String:
	var t := str_of(v)
	return t if t in ["A", "B", "draw"] else ""


static func to_bool(v: Variant, default: bool = false) -> bool:
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v) != 0.0
	return default


# 1 when the file or field is missing.
static func protocol_version() -> int:
	var text := FileAccess.get_file_as_string(SERVER_CONFIG_PATH)
	if text.is_empty():
		return 1
	var parsed: Variant = parse_json_quiet(text)
	if not parsed is Dictionary:
		return 1
	var d: Dictionary = parsed
	return int(d.get("protocol_version", 1))


# Value of `--name=value`, or "".
static func cmdline_value(args: PackedStringArray, arg_name: String) -> String:
	var prefix := "--%s=" % arg_name
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	return ""


# "" when the file is missing or invalid.
static func configured_api_base_url() -> String:
	return _client_config_value("api_base_url")


# Site that hosts /prologue/ and /move-gallery/, used when the desktop app opens a browser.
static func configured_site_url() -> String:
	var url := _client_config_value("site_url").trim_suffix("/")
	return url if url != "" else DESKTOP_DEFAULT_SERVER


static func _client_config_value(key: String) -> String:
	var text := FileAccess.get_file_as_string(CLIENT_CONFIG_PATH)
	if text.is_empty():
		return ""
	var parsed: Variant = parse_json_quiet(text)
	if not parsed is Dictionary:
		return ""
	var d: Dictionary = parsed
	return str(d.get(key, "")).strip_edges()


# Order: --server, api_base_url, location.origin on the web, localhost:8080 on desktop. No trailing slash.
static func resolve_server_url(bridge, args: PackedStringArray) -> String:
	var url := cmdline_value(args, "server")
	if url == "":
		url = configured_api_base_url()
	if url == "" and bridge != null and bridge.is_web():
		url = str(bridge.get_origin())
	if url == "":
		url = DESKTOP_DEFAULT_SERVER
	while url.ends_with("/"):
		url = url.substr(0, url.length() - 1)
	return url


# --- Modes and seats ---

static func normalize_mode(mode: String) -> String:
	return mode if MODES.has(mode) else MODE_1V1


# Human seats only.
static func seat_count(mode: String) -> int:
	return 4 if mode == MODE_2V2 else 2


static func is_coop(mode: String) -> bool:
	return mode == MODE_COOP


# 2v2 and co-op both use four sides.
static func is_team_mode(mode: String) -> bool:
	return mode == MODE_2V2 or mode == MODE_COOP


# easy, normal or hard, otherwise "".
static func difficulty_of(v: Variant) -> String:
	var d := str_of(v)
	return d if DIFFICULTIES.has(d) else ""


# "A" or "B", otherwise "".
static func team_letter(v: Variant) -> String:
	var t := str_of(v)
	return t if t == "A" or t == "B" else ""


# Three different non-empty family ids, otherwise [].
static func normalize_coop_team(v: Variant) -> Array:
	if not v is Array:
		return []
	var out: Array = []
	for item in v as Array:
		var id := str_of(item).strip_edges()
		if id == "" or id.length() > 64 or out.has(id):
			return []
		out.append(id)
	return out if out.size() == COOP_TEAM_SIZE else []


# Accepts short tokens of [0-9A-Za-z_-] only, otherwise "". The token goes to the progress service and nowhere else: not into
# URLs, logs, sessionStorage or resume tickets.
static func claim_token_of(v: Variant) -> String:
	var t := str_of(v)
	if t.length() < 16 or t.length() > 128:
		return ""
	for i in t.length():
		var c := t[i]
		if not ((c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_" or c == "-"):
			return ""
	return t


# ISO 8601 with a trailing Z; stored times are always UTC.
static func utc_iso(unix: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(unix)) + "Z"


static func is_valid_seat(seat: String) -> bool:
	return SEAT_IDS.has(seat) or LEGACY_SEATS.has(seat)


# Fallback for servers that do not send a side.
static func side_for_seat(seat: String, mode: String = MODE_1V1) -> String:
	var entry: Array = _seat_entry(seat, mode)
	return str(entry[0]) if not entry.is_empty() else ""


# Fallback for servers that do not send a team, as above.
static func team_for_seat(seat: String, mode: String = MODE_1V1) -> String:
	var entry: Array = _seat_entry(seat, mode)
	return str(entry[1]) if not entry.is_empty() else ""


static func _seat_entry(seat: String, mode: String) -> Array:
	var table: Dictionary = SEAT_MAP["legacy"] if LEGACY_SEATS.has(seat) else SEAT_MAP.get(normalize_mode(mode), {})
	var v: Variant = table.get(seat, [])
	return v as Array if v is Array else []


# In display order.
static func seat_ids_for(mode: String, legacy: bool = false) -> Array[String]:
	if legacy:
		return LEGACY_SEATS.duplicate()
	var out: Array[String] = []
	for i in seat_count(normalize_mode(mode)):
		out.append(SEAT_IDS[i])
	return out


# 1v1 only; in 2v2 decide by team.
static func other_seat(seat: String) -> String:
	match seat:
		"host":
			return "guest"
		"guest":
			return "host"
		"s0":
			return "s1"
		"s1":
			return "s0"
	return ""


# --- Seat credentials (sessionStorage) ---

# {} when a field is missing or the seat is invalid.
static func normalize_credentials(raw: Dictionary) -> Dictionary:
	var out := {}
	for f in CREDENTIAL_FIELDS:
		var v: String = str(raw.get(f, "")).strip_edges()
		if v == "":
			return {}
		out[f] = v
	if not is_valid_seat(str(out["seat"])):
		return {}
	return out


static func decode_credentials(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {}
	var parsed: Variant = parse_json_quiet(text)
	if not parsed is Dictionary:
		return {}
	return normalize_credentials(parsed as Dictionary)


static func load_credentials(bridge) -> Dictionary:
	if bridge == null:
		return {}
	return decode_credentials(str(bridge.session_get(CREDENTIALS_KEY)))


static func save_credentials(bridge, creds: Dictionary) -> void:
	var c := normalize_credentials(creds)
	if bridge == null or c.is_empty():
		return
	bridge.session_set(CREDENTIALS_KEY, JSON.stringify(c))


static func clear_credentials(bridge) -> void:
	if bridge != null:
		bridge.session_remove(CREDENTIALS_KEY)


# --- Resume tickets (localStorage) ---

static func unix_now() -> float:
	return Time.get_unix_time_from_system()


# Uses resume_ticket_expires_at (Unix seconds) or resume_ticket_ttl (seconds), otherwise the default lifetime.
static func resume_expiry_from_response(data: Dictionary, now_unix: float) -> float:
	var at: Variant = data.get("resume_ticket_expires_at", null)
	if (typeof(at) == TYPE_FLOAT or typeof(at) == TYPE_INT) and float(at) > now_unix:
		return minf(float(at), now_unix + RESUME_MAX_TTL)
	var ttl: Variant = data.get("resume_ticket_ttl", null)
	if (typeof(ttl) == TYPE_FLOAT or typeof(ttl) == TYPE_INT) and float(ttl) > 0.0:
		return now_unix + minf(float(ttl), RESUME_MAX_TTL)
	return now_unix + RESUME_DEFAULT_TTL


# {} when a field is missing or invalid. Does not check expiry. Older records have no seat; those are found only by queries
# that do not name one.
static func normalize_resume(raw: Dictionary) -> Dictionary:
	var out := {}
	for f in RESUME_FIELDS:
		var rv: Variant = raw.get(f, "")
		if not rv is String:
			return {}
		var v: String = str(rv).strip_edges()
		if v == "":
			return {}
		out[f] = v
	var seat_v: Variant = raw.get("seat", "")
	if not seat_v is String:
		return {}
	var seat_s: String = str(seat_v).strip_edges()
	if seat_s != "" and not is_valid_seat(seat_s):
		return {}
	out["seat"] = seat_s
	# Host only: the server does not return the invitation again on resume. Accepts nothing but /join/<hex>.
	var inv_v: Variant = raw.get("invite_path", "")
	var inv: String = str(inv_v).strip_edges() if inv_v is String else ""
	if inv.begins_with("/join/") and inv.length() <= 200 and inv.substr(6).is_valid_hex_number(false):
		out["invite_path"] = inv
	var expiry: Variant = raw.get("expires_at", null)
	if not (typeof(expiry) == TYPE_FLOAT or typeof(expiry) == TYPE_INT) or not is_finite(float(expiry)):
		return {}
	out["expires_at"] = int(expiry)
	return out


# All valid records, newest first, expired ones included.
static func list_resume_records(bridge) -> Array:
	var out: Array = []
	if bridge == null:
		return out
	var text: String = str(bridge.local_get(RESUME_KEY))
	if text.strip_edges() == "":
		return out
	var parsed: Variant = parse_json_quiet(text)
	var raw_list: Array = []
	if parsed is Dictionary:
		var d: Dictionary = parsed
		if d.get("tickets", null) is Array:
			raw_list = d["tickets"]
		else:
			raw_list = [d]   # older format with a single record
	for item in raw_list:
		if item is Dictionary:
			var r := normalize_resume(item as Dictionary)
			if not r.is_empty():
				out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["expires_at"]) > int(b["expires_at"]))
	return out


static func _write_resume_records(bridge, records: Array) -> void:
	if records.is_empty():
		if str(bridge.local_get(RESUME_KEY)) != "":
			bridge.local_remove(RESUME_KEY)
		return
	bridge.local_set(RESUME_KEY, JSON.stringify({"tickets": records}))


static func _record_matches(r: Dictionary, room: String, seat: String, ticket: String) -> bool:
	if room != "" and str(r["room_id"]) != room:
		return false
	if seat != "" and str(r["seat"]) != seat:
		return false
	if ticket != "" and str(r["resume_ticket"]) != ticket:
		return false
	return true


# Keeps one record per room and seat.
static func save_resume_ticket(bridge, record: Dictionary) -> void:
	var r := normalize_resume(record)
	if bridge == null or r.is_empty():
		return
	var keep: Array = [r]
	for old in list_resume_records(bridge):
		var o: Dictionary = old
		if str(o["room_id"]) == str(r["room_id"]) and str(o["seat"]) == str(r["seat"]):
			continue
		if str(o["resume_ticket"]) == str(r["resume_ticket"]):
			continue
		keep.append(o)
	keep.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["expires_at"]) > int(b["expires_at"]))
	_write_resume_records(bridge, keep.slice(0, RESUME_MAX_RECORDS))


# Newest matching record, expired or not; {} when there is none. An empty room or seat matches any.
static func peek_resume_ticket(bridge, room: String = "", seat: String = "") -> Dictionary:
	for r in list_resume_records(bridge):
		if _record_matches(r, room, seat, ""):
			return r
	return {}


# Newest matching record that has not expired. Also deletes expired and damaged records.
static func load_resume_ticket(bridge, now_unix: float, room: String = "", seat: String = "") -> Dictionary:
	if bridge == null:
		return {}
	var all := list_resume_records(bridge)
	var alive: Array = []
	for r in all:
		if float((r as Dictionary)["expires_at"]) > now_unix:
			alive.append(r)
	if str(bridge.local_get(RESUME_KEY)) != "" and (all.is_empty() or alive.size() != all.size()):
		_write_resume_records(bridge, alive)
	for r in alive:
		if _record_matches(r, room, seat, ""):
			return r
	return {}


# Deletes the records that match every given condition, or all of them without conditions. Tabs share localStorage, so a broad
# delete could remove a ticket that another tab or seat has just received.
static func clear_resume_ticket(bridge, only_room: String = "", only_ticket: String = "", only_seat: String = "") -> void:
	if bridge == null:
		return
	if only_room == "" and only_ticket == "" and only_seat == "":
		_write_resume_records(bridge, [])
		return
	var keep: Array = []
	var changed := false
	for r in list_resume_records(bridge):
		if _record_matches(r, only_room, only_seat, only_ticket):
			changed = true
		else:
			keep.append(r)
	if changed or (keep.is_empty() and str(bridge.local_get(RESUME_KEY)) != ""):
		_write_resume_records(bridge, keep)
