extends Node

# HTTP client for the room service. Each request uses its own temporary HTTPRequest node and ends in cb.call(result):
#   {ok: bool, status: int, error: String, message: String, data: Dictionary}
# `error` is the server's code or a local one: network_error, bad_response, http_error, service_unavailable, or
# version_mismatch when the protocol versions differ.
# Tokens (session, invite, resume, claim) travel only in POST bodies. Never log them or put them in a URL.

const AppSettings := preload("res://scripts/app/app_settings.gd")

const REQUEST_TIMEOUT := 10.0
const CLOUD_REQUEST_TIMEOUT := 40.0
const CLOUD_UPLOAD_MAX_BYTES := 900000  # Stay below the production reverse proxy's 1 MB body limit.

var base_url := "http://localhost:8080"
var protocol_version := 1


# mode: "1v1", "2v2" or "coop_pve". extra may hold difficulty and team; only these two are copied, so it cannot override
# protocol fields.
func create_room(mode: String, cb: Callable, extra: Dictionary = {}) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms", build_create_body(protocol_version, mode, extra), "", cb)


# team: three family ids, left out of the request when empty.
func join_room(invite_token: String, cb: Callable, team: Array = []) -> void:
	var body := {"protocol_version": protocol_version, "invite_token": invite_token}
	if not team.is_empty():
		body["team"] = team.duplicate()
	_request(HTTPClient.METHOD_POST, "/api/rooms/join", body, "", cb)


# Fetches this seat's settlement: {result: {...}} or the same fields at the top level.
func coop_result(claim_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/coop/result", {"protocol_version": protocol_version, "claim_token": claim_token}, "", cb)


# The server then deletes the settlement record of this seat.
func coop_ack(claim_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/coop/ack", {"protocol_version": protocol_version, "claim_token": claim_token}, "", cb)


func cloud_create(save_text: String, cb: Callable) -> void:
	_cloud_upload("/api/saves/create", save_text, "", 0, cb)


func cloud_read(code: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/saves/read", {"code": code}, "", cb, CLOUD_REQUEST_TIMEOUT)


func cloud_update(code: String, generation: int, save_text: String, cb: Callable) -> void:
	_cloud_upload("/api/saves/update", save_text, code, generation, cb)


static func cloud_upload_body(save_text: String, code: String = "", generation: int = 0) -> Dictionary:
	var packed := save_text.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	var body := {"save_gzip": Marshalls.raw_to_base64(packed)}
	if code != "":
		body["code"] = code
		body["generation"] = generation
	return body


func _cloud_upload(path: String, save_text: String, code: String, generation: int, cb: Callable) -> void:
	var body := cloud_upload_body(save_text, code, generation)
	if JSON.stringify(body).to_utf8_buffer().size() > CLOUD_UPLOAD_MAX_BYTES:
		cb.call_deferred({"ok": false, "status": 413, "error": "too_large", "message": "Cloud save exceeds upload limit.", "data": {}})
		return
	_request(HTTPClient.METHOD_POST, path, body, "", cb, CLOUD_REQUEST_TIMEOUT)


static func build_create_body(version: int, mode: String, extra: Dictionary = {}) -> Dictionary:
	var body := {"protocol_version": version, "mode": mode}
	var difficulty := AppSettings.difficulty_of(extra.get("difficulty", ""))
	if difficulty != "":
		body["difficulty"] = difficulty
	if extra.get("team", null) is Array:
		body["team"] = (extra["team"] as Array).duplicate()
	return body


# Exchanges the ticket for a new session and a new ticket; the old ticket stops working.
# room_id is a hint that lets the server answer room_not_found instead of ticket_invalid when the room is gone.
func resume_room(resume_ticket: String, room_id: String, cb: Callable) -> void:
	var body := {"protocol_version": protocol_version, "resume_ticket": resume_ticket}
	if room_id != "":
		body["room_id"] = room_id
	_request(HTTPClient.METHOD_POST, "/api/rooms/resume", body, "", cb)


func get_room(room_id: String, session_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/rooms/%s" % room_id.uri_encode(), {}, session_token, cb)


func leave_room(room_id: String, session_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms/%s/leave" % room_id.uri_encode(), {}, session_token, cb)


static func parse_response(result: int, status: int, body: PackedByteArray, expected_version: int) -> Dictionary:
	var out := {"ok": false, "status": status, "error": "", "message": "", "data": {}}
	if result != HTTPRequest.RESULT_SUCCESS:
		out["error"] = "network_error"
		out["message"] = "request failed (result %d)" % result
		return out
	var parsed: Variant = null
	if not body.is_empty():
		parsed = AppSettings.parse_json_quiet(body.get_string_from_utf8())
	var data: Dictionary = parsed if parsed is Dictionary else {}
	out["data"] = data
	if status < 200 or status >= 300:
		if status == 413:
			out["error"] = "too_large"
			out["message"] = "Cloud save exceeds upload limit."
			return out
		var code: String = str(data.get("error", ""))
		# A static host answered (404, 405, 501 without our JSON): there is no room service here.
		out["error"] = code if code != "" else "service_unavailable"
		out["message"] = str(data.get("message", "HTTP %d" % status))
		return out
	if not parsed is Dictionary:
		# 2xx without JSON, for example a static host serving index.html for /api: no room service either.
		out["error"] = "service_unavailable"
		out["message"] = "response is not a JSON object"
		return out
	if data.has("protocol_version") and int(data.get("protocol_version", 0)) != expected_version:
		out["error"] = "version_mismatch"
		out["message"] = "server protocol %d, client %d" % [int(data.get("protocol_version", 0)), expected_version]
		return out
	out["ok"] = true
	return out


func _request(method: int, path: String, body: Dictionary, bearer: String, cb: Callable, timeout: float = REQUEST_TIMEOUT) -> void:
	var req := HTTPRequest.new()
	req.timeout = timeout
	add_child(req)
	var headers := PackedStringArray(["Accept: application/json"])
	var payload := ""
	if method != HTTPClient.METHOD_GET:
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	if bearer != "":
		headers.append("Authorization: Bearer %s" % bearer)
	var expected := protocol_version
	req.request_completed.connect(func(result: int, status: int, _headers: PackedStringArray, response: PackedByteArray) -> void:
		req.queue_free()
		if cb.is_valid():
			cb.call(parse_response(result, status, response, expected))
	)
	var err := req.request(base_url + path, headers, method, payload)
	if err != OK:
		req.queue_free()
		if cb.is_valid():
			cb.call_deferred(parse_response(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedByteArray(), expected))
