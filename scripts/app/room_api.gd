extends Node

# 房间 HTTP API 客户端（HTTPRequest 封装）。每个请求一个临时 HTTPRequest 子节点，
# 完成后回调 cb.call(result)，result 统一为：
#   {ok: bool, status: int, error: String, message: String, data: Dictionary}
# 错误码直接取服务端 {"error": code}（协议 v3 新增 server_draining 503、ticket_invalid 401、room_not_found 404）；
# 本地码：network_error（不可达 / 超时）、bad_response、http_error、service_unavailable，
# 以及响应 protocol_version 与本地不一致时的 version_mismatch。
# 协议 v5（docs/v6_contract.md 第 7 节）：合作随机挑战建房 {mode: "coop_pve", difficulty, team}；join 带本机 team；
# POST /api/coop/result、/api/coop/ack（请求体 protocol_version 5）用 claim_token 取回 / 确认合作结算（服务器重启后仍可取回）。
# 建房错误：invalid_difficulty、invalid_team、room_full、mode_unavailable（原样作为错误码交给会话，界面经 AppErrors 显示）。
# 注意：不得记录 session_token / invite_token / resume_ticket / claim_token；这些只放在 POST 请求体中，不进 URL。

const AppSettings := preload("res://scripts/app/app_settings.gd")

const REQUEST_TIMEOUT := 10.0
const CLOUD_REQUEST_TIMEOUT := 40.0
const CLOUD_UPLOAD_MAX_BYTES := 900000  # Stay below the production reverse proxy's 1 MB body limit.

var base_url := "http://localhost:8080"
var protocol_version := 1


# mode："1v1"（2 席位）、"2v2"（4 席位）或 "coop_pve"（2 真人 + 2 AI）。
# extra：合作模式的 {difficulty, team: [3 family_id]}；其他模式为空。只合并这两个字段，不允许覆盖协议字段。
func create_room(mode: String, cb: Callable, extra: Dictionary = {}) -> void:
	_request(HTTPClient.METHOD_POST, "/api/rooms", build_create_body(protocol_version, mode, extra), "", cb)


# team：本机编队（3 个 family_id）；为空时不带该字段（旧模式不需要）
func join_room(invite_token: String, cb: Callable, team: Array = []) -> void:
	var body := {"protocol_version": protocol_version, "invite_token": invite_token}
	if not team.is_empty():
		body["team"] = team.duplicate()
	_request(HTTPClient.METHOD_POST, "/api/rooms/join", body, "", cb)


# 取回本席位的合作结算：{protocol_version, claim_token} → 结果（{result: {...}} 或扁平字段）
func coop_result(claim_token: String, cb: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/coop/result", {"protocol_version": protocol_version, "claim_token": claim_token}, "", cb)


# 确认已领取：服务端删除该席位的结算记录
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


# 建房请求体（纯函数，便于测试）
static func build_create_body(version: int, mode: String, extra: Dictionary = {}) -> Dictionary:
	var body := {"protocol_version": version, "mode": mode}
	var difficulty := AppSettings.difficulty_of(extra.get("difficulty", ""))
	if difficulty != "":
		body["difficulty"] = difficulty
	if extra.get("team", null) is Array:
		body["team"] = (extra["team"] as Array).duplicate()
	return body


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
		if status == 413:
			out["error"] = "too_large"
			out["message"] = "Cloud save exceeds upload limit."
			return out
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
