extends Node

# 房间 HTTP API 客户端（HTTPRequest 封装）。每个请求一个临时 HTTPRequest 子节点，
# 完成后回调 cb.call(result)，result 统一为：
#   {ok: bool, status: int, error: String, message: String, data: Dictionary}
# 错误码直接取服务端 {"error": code}（协议 v3 新增 server_draining 503、ticket_invalid 401、room_not_found 404）；
# 本地码：network_error（不可达 / 超时）、bad_response、http_error、service_unavailable，
# 以及响应 protocol_version 与本地不一致时的 version_mismatch。
# 注意：不得记录 session_token / invite_token / resume_ticket；票据只放在 POST 请求体中，不进 URL。

const AppSettings := preload("res://scripts/app/app_settings.gd")

const REQUEST_TIMEOUT := 10.0

var base_url := "http://localhost:8080"
var protocol_version := 1


# mode："1v1"（2 席位）或 "2v2"（4 席位）
func create_room(mode: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms", {"protocol_version": protocol_version, "mode": mode}, "", cb)


func join_room(invite_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms/join", {"protocol_version": protocol_version, "invite_token": invite_token}, "", cb)


# 用恢复票据换取原席位的新会话凭证与新票据（旧票据随即失效）。
# room_id：本地记录的房间（可选提示；票据未知且房间已不存在时服务端据此回 room_not_found 而不是 ticket_invalid）
func resume_room(resume_ticket: String, room_id: String, cb: Callable) -> void:
	var body := {"protocol_version": protocol_version, "resume_ticket": resume_ticket}
	if room_id != "":
		body["room_id"] = room_id
	_request(HTTPClient.METHOD_POST, "/api/rooms/resume", body, "", cb)


func get_room(room_id: String, session_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/rooms/%s" % room_id.uri_encode(), {}, session_token, cb)


func leave_room(room_id: String, session_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms/%s/leave" % room_id.uri_encode(), {}, session_token, cb)


# 把 HTTPRequest 的完成结果规整为统一结构（纯函数，便于测试）。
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
		var code: String = str(data.get("error", ""))
		# 非房间服务的响应（静态托管返回 404/405/501 等且不是我们的 JSON 错误）→ 房间服务不可用
		out["error"] = code if code != "" else "service_unavailable"
		out["message"] = str(data.get("message", "HTTP %d" % status))
		return out
	if not parsed is Dictionary:
		# 2xx 但不是 JSON（如静态托管把 /api 回落到 index.html）同样说明这里没有房间服务
		out["error"] = "service_unavailable"
		out["message"] = "response is not a JSON object"
		return out
	if data.has("protocol_version") and int(data.get("protocol_version", 0)) != expected_version:
		out["error"] = "version_mismatch"
		out["message"] = "server protocol %d, client %d" % [int(data.get("protocol_version", 0)), expected_version]
		return out
	out["ok"] = true
	return out


func _request(method: int, path: String, body: Dictionary, bearer: String, cb: Callable) -> void:
	var req := HTTPRequest.new()
	req.timeout = REQUEST_TIMEOUT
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
