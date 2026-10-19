extends RefCounted

# 应用层设置：协议版本、服务器地址解析、命令行参数、席位凭证的存取。
# 凭证 {room_id, seat, session_token, ws_url}：Web 版存 sessionStorage（每标签页独立、刷新保留），
# 桌面版由 WebBridge 降级为内存存储。日志中不得输出 session_token / invite_token。

const SERVER_CONFIG_PATH := "res://data/server_config.json"
# 客户端部署配置：api_base_url 为空时 Web 版用 location.origin（与服务端同域部署）；
# 静态托管（如 Cloudflare Pages）与房间服务分域部署时，填房间服务的 https 地址。
const CLIENT_CONFIG_PATH := "res://data/client_config.json"
const DESKTOP_DEFAULT_SERVER := "http://localhost:8080"
const CREDENTIALS_KEY := "creature_arena.session"
const CREDENTIAL_FIELDS: Array[String] = ["room_id", "seat", "session_token", "ws_url"]
const SEAT_SIDES := {"host": "player", "guest": "opponent"}


# 解析 JSON；失败返回 null 且不输出引擎错误（JSON.parse_string 失败会打印 ERROR）。
static func parse_json_quiet(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# 读取 data/server_config.json 的 protocol_version，缺失时为 1。
static func protocol_version() -> int:
	var text := FileAccess.get_file_as_string(SERVER_CONFIG_PATH)
	if text.is_empty():
		return 1
	var parsed: Variant = parse_json_quiet(text)
	if not parsed is Dictionary:
		return 1
	var d: Dictionary = parsed
	return int(d.get("protocol_version", 1))


# 取 `-- --name=value` 形式的用户参数；不存在返回 ""。
static func cmdline_value(args: PackedStringArray, arg_name: String) -> String:
	var prefix := "--%s=" % arg_name
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	return ""


# 读取 data/client_config.json 的 api_base_url；缺失或解析失败为 ""。
static func configured_api_base_url() -> String:
	var text := FileAccess.get_file_as_string(CLIENT_CONFIG_PATH)
	if text.is_empty():
		return ""
	var parsed: Variant = parse_json_quiet(text)
	if not parsed is Dictionary:
		return ""
	var d: Dictionary = parsed
	return str(d.get("api_base_url", "")).strip_edges()


# 服务器地址：--server 覆盖 > client_config.api_base_url > Web 版 location.origin > 桌面默认 localhost:8080；去掉末尾斜杠。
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


static func side_for_seat(seat: String) -> String:
	return str(SEAT_SIDES.get(seat, ""))


static func other_seat(seat: String) -> String:
	return "guest" if seat == "host" else "host"


# 校验并规整凭证；任一字段缺失或席位非法时返回 {}。
static func normalize_credentials(raw: Dictionary) -> Dictionary:
	var out := {}
	for f in CREDENTIAL_FIELDS:
		var v: String = str(raw.get(f, "")).strip_edges()
		if v == "":
			return {}
		out[f] = v
	if not SEAT_SIDES.has(str(out["seat"])):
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
