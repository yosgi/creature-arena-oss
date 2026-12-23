extends RefCounted

# HTTP routes: room API (/api/*), co-op results (/api/coop/result, /api/coop/ack), draining (/api/admin/drain), health
# (/healthz) and the web client's static files, with /join/* falling back to index.html.
# The access log hides secrets: /join/<invite_token> becomes /join/[redacted], and query strings, Authorization headers and
# request bodies (resume tickets, claim tokens, drain signatures) are never logged.

const Secure := preload("res://server/secure.gd")
const Wire := preload("res://server/wire.gd")
const DrainAuth := preload("res://server/drain_auth.gd")

const MIME := {
	"html": "text/html; charset=utf-8",
	"js": "application/javascript",
	"mjs": "application/javascript",
	"wasm": "application/wasm",
	"pck": "application/octet-stream",
	"png": "image/png",
	"svg": "image/svg+xml",
	"ico": "image/x-icon",
	"json": "application/json",
	"css": "text/css; charset=utf-8",
	"txt": "text/plain; charset=utf-8",
}
const NO_WEB_ROOT_PAGE := "<!doctype html><html><head><meta charset=\"utf-8\"><title>Pokémon Rumblefield server</title></head><body><h1>Pokémon Rumblefield server</h1><p>The room API is running, but the web build was not found. Export the Web build to the configured web_root (default build/web) and restart.</p></body></html>"

var config: Dictionary = {}
var config_hash: String = ""  # battle content fingerprint set by game_server ("" = unknown); /healthz returns it for deployment smoke tests
var log = null
var manager = null
var clock: Callable
var web_root: String = ""  # absolute path; empty if there is none
var drain_auth = null
var cloud_saves = null
var _save_rate: Dictionary = {}
var _ws_port: int = 0


func _init(p_config: Dictionary, p_log, p_manager, p_clock: Callable, p_wall_clock: Callable = Callable()) -> void:
	config = p_config
	log = p_log
	manager = p_manager
	clock = p_clock
	_ws_port = int(config.get("ws_port", 8081))
	web_root = resolve_web_root(str(config.get("web_root", "")))
	drain_auth = DrainAuth.new(config, log, p_wall_clock)
	# Takes effect once verified, whether or not the requesting connection is still open.
	drain_auth.on_accepted = func(action: String, at: float) -> void: manager.set_draining(action == "drain", at)


# res:// and user:// -> absolute path; relative paths start at the project directory. "" if the directory does not exist.
static func resolve_web_root(raw: String) -> String:
	if raw.is_empty():
		return ""
	var path := raw
	if raw.begins_with("res://") or raw.begins_with("user://"):
		path = ProjectSettings.globalize_path(raw)
	elif not raw.is_absolute_path():
		path = ProjectSettings.globalize_path("res://").path_join(raw)
	path = path.simplify_path()
	if not DirAccess.dir_exists_absolute(path):
		return ""
	return path


# ---------------------------------------------------------------- entry points

func handle_request(req: Dictionary) -> Dictionary:
	var method := str(req.get("method", ""))
	var target := str(req.get("target", ""))
	var path := _strip_query(target)
	if path == "/healthz":
		if method != "GET" and method != "HEAD":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		# The deployment script waits on draining / active_matches (rooms in playing + countdown).
		var health := {"ok": true, "rooms": manager.live_count(), "draining": manager.draining, "active_matches": manager.active_matches()}
		if config_hash != "":
			health["config_hash"] = config_hash
		return _json(200, health, false)
	if path == "/api" or path.begins_with("/api/"):
		return _handle_api(method, path, req)
	if method != "GET" and method != "HEAD":
		return error_response(405, "method_not_allowed", "Method not allowed.")
	return _handle_static(path)


func error_response(status: int, code: String, message: String) -> Dictionary:
	return _json(status, {"error": code, "message": message}, true)


func on_request_logged(req: Dictionary, status: int, ms: float) -> void:
	log.info("http_request", "", {
		"method": str(req.get("method", "")),
		"path": redact_path(_strip_query(str(req.get("target", "")))),
		"status": status,
		"ip": str(req.get("ip", "")),
		"ms": snappedf(ms, 0.1),
	})


static func redact_path(path: String) -> String:
	if path.begins_with("/join/"):
		return "/join/[redacted]"
	if path.length() > 200:
		return path.substr(0, 200) + "..."
	return path


static func _strip_query(target: String) -> String:
	var q := target.find("?")
	if q >= 0:
		target = target.substr(0, q)
	var h := target.find("#")
	if h >= 0:
		target = target.substr(0, h)
	return target


# ---------------------------------------------------------------- API

func _handle_api(method: String, path: String, req: Dictionary) -> Dictionary:
	if method == "OPTIONS":
		return {"status": 204, "headers": _cors_headers(), "body": PackedByteArray()}
	var segs := path.substr(1).split("/", false)   # ["api", "rooms", ...]
	var now: float = clock.call()
	var ip := str(req.get("ip", ""))
	if segs.size() == 3 and segs[1] == "admin" and segs[2] == "drain":
		return _handle_drain(method, req, ip, now)
	if segs.size() == 3 and segs[1] == "saves" and segs[2] in ["create", "read", "update"]:
		return _handle_cloud_save(method, segs[2], req, ip, now)
	if segs.size() == 2 and segs[1] == "rooms":
		if method != "POST":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		var body := _parse_body(req)
		if body.has("__bad"):
			return error_response(400, "bad_request", "Request body must be a JSON object.")
		if not _version_ok(body):
			return error_response(400, "version_mismatch", "Client protocol version does not match the server.")
		var mode_v: Variant = body.get("mode", "1v1")
		var mode := str(mode_v) if mode_v is String else ""
		var r: Dictionary = manager.create_room(ip, now, mode, {"difficulty": body.get("difficulty", null), "team": body.get("team", null)})
		var out: Dictionary = r["body"]
		if int(r["status"]) == 201:
			out["ws_url"] = _ws_url(req)
		return _json(int(r["status"]), out, true)
	if segs.size() == 3 and segs[1] == "coop" and (segs[2] == "result" or segs[2] == "ack"):
		if method != "POST":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		var body := _parse_body(req)
		if body.has("__bad"):
			return error_response(400, "bad_request", "Request body must be a JSON object.")
		if not _version_ok(body):
			return error_response(400, "version_mismatch", "Client protocol version does not match the server.")
		var tok: Variant = body.get("claim_token", "")
		var r: Dictionary = manager.coop_claim(ip, str(tok) if tok is String else "", now, segs[2] == "ack")
		return _json(int(r["status"]), r["body"], true)
	if segs.size() == 3 and segs[1] == "rooms" and (segs[2] == "join" or segs[2] == "resume"):
		if method != "POST":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		var body := _parse_body(req)
		if body.has("__bad"):
			return error_response(400, "bad_request", "Request body must be a JSON object.")
		if not _version_ok(body):
			return error_response(400, "version_mismatch", "Client protocol version does not match the server.")
		var r: Dictionary = {}
		if segs[2] == "join":
			var invite: Variant = body.get("invite_token", "")
			r = manager.join_room(ip, str(invite) if invite is String else "", now, body.get("team", null))
		else:
			var ticket: Variant = body.get("resume_ticket", "")
			var hint: Variant = body.get("room_id", "")
			r = manager.resume(ip, str(ticket) if ticket is String else "", str(hint) if hint is String else "", now)
		var out: Dictionary = r["body"]
		if int(r["status"]) == 200:
			out["ws_url"] = _ws_url(req)
		return _json(int(r["status"]), out, true)
	if segs.size() >= 3 and segs.size() <= 4 and segs[1] == "rooms":
		var is_leave := segs.size() == 4 and segs[3] == "leave"
		if segs.size() == 4 and not is_leave:
			return error_response(404, "not_found", "Not found.")
		if is_leave and method != "POST":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		if not is_leave and method != "GET" and method != "HEAD":
			return error_response(405, "method_not_allowed", "Method not allowed.")
		var auth: Dictionary = manager.authorize(segs[2], _bearer(req))
		var st := int(auth.get("status", 401))
		if st == 404:
			return error_response(404, "room_not_found", "Room not found.")
		if st != 200:
			return error_response(401, "unauthorized", "Missing or invalid session token.")
		var room = auth["room"]
		if is_leave:
			room.leave(str(auth["seat"]), now, "http")
		return _json(200, {"room": room.room_state()}, true)
	return error_response(404, "not_found", "Not found.")


func _handle_cloud_save(method: String, action: String, req: Dictionary, ip: String, now: float) -> Dictionary:
	if method != "POST":
		return error_response(405, "method_not_allowed", "Method not allowed.")
	if cloud_saves == null:
		return error_response(503, "storage_unavailable", "Cloud saves unavailable.")
	# Limit unauthenticated creates and code guesses per IP without retaining secrets.
	var bucket: Dictionary = _save_rate.get(ip, {"start": now, "count": 0})
	if now - float(bucket["start"]) >= 60.0:
		bucket = {"start": now, "count": 0}
	bucket["count"] = int(bucket["count"]) + 1
	_save_rate[ip] = bucket
	if int(bucket["count"]) > 30:
		return error_response(429, "rate_limited", "Too many save requests.")
	if _save_rate.size() > 4096:
		for key in _save_rate.keys():
			if now - float((_save_rate[key] as Dictionary).get("start", now)) > 60.0:
				_save_rate.erase(key)
	var body := _parse_body(req)
	if body.has("__bad"):
		return error_response(400, "bad_request", "Request body must be a JSON object.")
	var result: Dictionary
	match action:
		"create":
			result = cloud_saves.create(_cloud_save_text(body))
		"read":
			result = cloud_saves.read(str(body.get("code", "")) if body.get("code") is String else "")
		"update":
			var gen: Variant = body.get("generation", -1)
			var safe_gen := int(gen) if (gen is int or gen is float) and is_finite(float(gen)) and float(gen) == float(int(gen)) else -1
			result = cloud_saves.update(str(body.get("code", "")) if body.get("code") is String else "", safe_gen, _cloud_save_text(body))
	return _json(int(result["status"]), result["body"], true)


static func _cloud_save_text(body: Dictionary) -> String:
	var encoded: Variant = body.get("save_gzip", null)
	if encoded is String:
		var b64: String = encoded
		if b64.is_empty() or b64.length() > 1500000 or b64.length() % 4 != 0:
			return ""
		var packed := Marshalls.base64_to_raw(b64)
		if packed.size() < 18 or packed.size() > 1100000 or packed[0] != 31 or packed[1] != 139:
			return ""
		var expected_size := packed.decode_u32(packed.size() - 4)
		if expected_size < 1 or expected_size > 1048576:
			return ""
		var raw := packed.decompress_dynamic(1048576, FileAccess.COMPRESSION_GZIP)
		if raw.is_empty():
			return ""
		return raw.get_string_from_utf8()
	var plain: Variant = body.get("save", "")
	return plain if plain is String else ""


# POST /api/admin/drain: switches draining after SSH signature authentication. No CORS, as only CI calls it.
func _handle_drain(method: String, req: Dictionary, ip: String, now: float) -> Dictionary:
	if method != "POST":
		return _json(405, {"error": "method_not_allowed", "message": "Method not allowed."}, false)
	var body := _parse_body(req)
	if body.has("__bad"):
		return _json(400, {"error": "bad_request", "message": "Malformed drain request."}, false)
	var r: Dictionary = drain_auth.submit(body, ip, now)
	if not r.has("job"):
		return _drain_response(int(r["status"]))
	# Asynchronous: the HTTP layer calls `deferred` every frame; {} means not finished.
	var job = r["job"]
	return {"deferred": func(_at: float) -> Dictionary:
		if not job.done:
			return {}
		return _drain_response(int(job.status))}


func _drain_response(status: int) -> Dictionary:
	match status:
		200:
			return _json(200, {"ok": true, "draining": manager.draining, "active_matches": manager.active_matches()}, false)
		400:
			return _json(400, {"error": "bad_request", "message": "Malformed drain request."}, false)
		429:
			return _json(429, {"error": "rate_limited", "message": "Too many requests; retry later."}, false)
	return _json(401, {"error": "unauthorized", "message": "Unauthorized."}, false)


func _version_ok(body: Dictionary) -> bool:
	var v: Variant = body.get("protocol_version", null)
	if not (v is int or v is float):
		return false
	return float(v) == float(int(config.get("protocol_version", 1)))


static func _parse_body(req: Dictionary) -> Dictionary:
	var raw: PackedByteArray = req.get("body", PackedByteArray())
	if raw.is_empty():
		return {}
	# Wire rejects input that would make the engine print errors: non-ASCII, \u0000 or huge exponents.
	var parsed: Variant = Wire.parse_json_object(raw)
	if parsed == null:
		return {"__bad": true}
	var d: Dictionary = parsed
	return d


static func _bearer(req: Dictionary) -> String:
	var headers: Dictionary = req.get("headers", {})
	var v := str(headers.get("authorization", "")).strip_edges()
	if v.length() > 7 and v.substr(0, 7).to_lower() == "bearer ":
		return v.substr(7).strip_edges()
	return ""


# public_ws_url if set, otherwise ws://<host name of the request>:<ws_port>.
func _ws_url(req: Dictionary) -> String:
	var pub := str(config.get("public_ws_url", ""))
	if not pub.is_empty():
		return pub
	var headers: Dictionary = req.get("headers", {})
	var host := str(headers.get("host", "")).strip_edges()
	var hostname := "localhost"
	if host.begins_with("["):
		var end := host.find("]")
		if end > 0:
			hostname = host.substr(0, end + 1)
	elif not host.is_empty():
		hostname = host.split(":")[0]
	if not _is_safe_hostname(hostname):
		hostname = "localhost"
	return "ws://%s:%d" % [hostname, _ws_port]


static func _is_safe_hostname(h: String) -> bool:
	if h.is_empty() or h.length() > 253:
		return false
	for i in h.length():
		var c := h.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c in [45, 46, 58, 91, 93]
		if not ok:
			return false
	return true


func _cors_headers() -> Dictionary:
	return {
		"Access-Control-Allow-Origin": "*",
		"Access-Control-Allow-Methods": "GET, POST, OPTIONS",
		"Access-Control-Allow-Headers": "Authorization, Content-Type",
		"Access-Control-Max-Age": "600",
	}


func _json(status: int, body: Dictionary, cors: bool) -> Dictionary:
	var payload := body.duplicate(true)
	payload["protocol_version"] = int(config.get("protocol_version", 1))
	var headers := {
		"Content-Type": "application/json",
		"Cache-Control": "no-store",
		"X-Content-Type-Options": "nosniff",
	}
	if cors:
		headers.merge(_cors_headers())
	return {"status": status, "headers": headers, "body": JSON.stringify(payload).to_utf8_buffer()}


# ---------------------------------------------------------------- static files

func _handle_static(path: String) -> Dictionary:
	var rel := normalize_static_path(path)
	if rel == null_path():
		return _text(404, "Not found.")
	var is_index := rel == "" or rel == "index.html" or path.begins_with("/join/")
	if web_root.is_empty():
		if is_index:
			return {"status": 200, "headers": _static_headers("html"), "body": NO_WEB_ROOT_PAGE.to_utf8_buffer()}
		return _text(404, "Not found.")
	if is_index:
		rel = "index.html"
	var full := web_root.path_join(rel)
	if DirAccess.dir_exists_absolute(full) or not FileAccess.file_exists(full):
		return _text(404, "Not found.")
	return {"status": 200, "headers": _static_headers(rel.get_extension().to_lower()), "file_path": full}


# Marker for an invalid path: a control character, which no valid decoded path can equal.
static func null_path() -> String:
	return "\u0001"


# Decodes %xx and rejects backslashes, NUL, control characters, ".." and hidden segments. Returns a path relative to web_root,
# or null_path(). Only validates and does not touch the disk; the caller maps /join/* to index.html.
static func normalize_static_path(path: String) -> String:
	if path.begins_with("/join/"):
		return "join"
	var decoded := percent_decode(path)
	if decoded == null_path() or decoded.contains("\\"):
		return null_path()
	var parts: Array[String] = []
	for seg in decoded.split("/", false):
		if seg == ".":
			continue
		if seg == ".." or seg.begins_with("."):
			return null_path()
		for i in seg.length():
			if seg.unicode_at(i) < 32:
				return null_path()
		if seg.contains(":"):
			return null_path()
		parts.append(seg)
	return "/".join(parts)


# Percent decoding for upper- and lower-case hex; Godot 4.7's uri_decode does not decode lower-case hex. "+" is not a space.
# Returns null_path() for malformed input or a decoded NUL.
static func percent_decode(text: String) -> String:
	var src := text.to_utf8_buffer()
	var out := PackedByteArray()
	var i := 0
	while i < src.size():
		var b := src[i]
		if b == 37:  # '%'
			if i + 2 >= src.size():
				return null_path()
			var hi := _hex_val(src[i + 1])
			var lo := _hex_val(src[i + 2])
			if hi < 0 or lo < 0:
				return null_path()
			var v := hi * 16 + lo
			if v == 0:
				return null_path()
			out.append(v)
			i += 3
		else:
			out.append(b)
			i += 1
	# ASCII only: get_string_from_utf8 logs engine errors for invalid UTF-8, and all web file names are ASCII.
	var decoded: Variant = Wire.ascii_text(out)
	return null_path() if decoded == null else str(decoded)


static func _hex_val(c: int) -> int:
	if c >= 48 and c <= 57:
		return c - 48
	if c >= 97 and c <= 102:
		return c - 87
	if c >= 65 and c <= 70:
		return c - 55
	return -1


func _static_headers(ext: String) -> Dictionary:
	return {
		"Content-Type": str(MIME.get(ext, "application/octet-stream")),
		"Cache-Control": "no-cache",
		"X-Content-Type-Options": "nosniff",
		# The invite link /join/<token> must not leak to third parties through Referer.
		"Referrer-Policy": "no-referrer",
	}


func _text(status: int, text: String) -> Dictionary:
	return {"status": status, "headers": _static_headers("txt"), "body": text.to_utf8_buffer()}
