extends RefCounted

# 应用层设置：协议版本、服务器地址解析、命令行参数、席位凭证与恢复票据的存取、席位 → side / team 映射。
# - 席位凭证 {room_id, seat, session_token, ws_url}：Web 版存 sessionStorage（每标签页独立、刷新保留），
#   桌面版由 WebBridge 降级为内存存储。
# - 恢复票据（协议 v3，见 docs/progression_2v2_contract.md 第 3 节）：每条 {room_id, seat, resume_ticket, expires_at, ws_url, invite_path?}，
#   存 localStorage 键 RESUME_KEY（跨标签页 / 关闭后重开仍在），值为 {"tickets": [记录…]}，按 room_id + seat 区分
#  （同一浏览器可同时持有多个席位的票据，最多 RESUME_MAX_RECORDS 条）；旧版单条记录格式仍可读。
#   expires_at 为 Unix 秒（UTC）；"最近一条" = expires_at 最大（在线期间会顺延）。
#   票据只用于 POST /api/rooms/resume 的请求体；不进 URL、日志、单人存档或导出文件。
# 日志中不得输出 session_token / invite_token / resume_ticket。

const SERVER_CONFIG_PATH := "res://data/server_config.json"
# 客户端部署配置：api_base_url 为空时 Web 版用 location.origin（与服务端同域部署）；
# 静态托管（如 Cloudflare Pages）与房间服务分域部署时，填房间服务的 https 地址。
const CLIENT_CONFIG_PATH := "res://data/client_config.json"
const DESKTOP_DEFAULT_SERVER := "http://localhost:8080"
const CREDENTIALS_KEY := "creature_arena.session"
const CREDENTIAL_FIELDS: Array[String] = ["room_id", "seat", "session_token", "ws_url"]
const RESUME_KEY := "creature_arena.resume"
const RESUME_FIELDS: Array[String] = ["room_id", "resume_ticket", "ws_url"]
# 服务端未给出票据有效期时的默认值（与服务端 resume_ticket_ttl 默认 15 分钟一致）；上限防止异常值让票据长期留存
const RESUME_DEFAULT_TTL := 900.0
const RESUME_MAX_TTL := 86400.0
const RESUME_MAX_RECORDS := 8

const MODE_1V1 := "1v1"
const MODE_2V2 := "2v2"
# 协议 v5：双人合作随机挑战（两名真人 s0→a1、s1→a2 同在 A 队；B 队 b1 / b2 为服务端 AI 伪席位，不占邀请位）。
# v4 的 coop_story（按关卡）已删除（docs/v6_contract.md 第 7 节）。
const MODE_COOP := "coop_pve"
const MODES: Array[String] = ["1v1", "2v2", "coop_pve"]
# 合作模式需要的最低房间协议版本（docs/v6_contract.md 第 7 节）；服务器协议低于此值时合作入口禁用并说明
const COOP_MIN_PROTOCOL := 5
# 合作难度（顺序固定，docs/v6_contract.md 第 1 节）与品质分（只用于显示；发奖只由进度服务决定）
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const DIFFICULTY_QUALITY := {"easy": 0, "normal": 1, "hard": 2}
const DEFAULT_DIFFICULTY := "easy"
# 合作队伍大小（3 个阶段 1 family_id）
const COOP_TEAM_SIZE := 3
# 协议 v3 席位：s0 为房主，按加入顺序依次填空位；host / guest 为 v1/v2 旧席位名，仍可解析
const SEAT_IDS: Array[String] = ["s0", "s1", "s2", "s3"]
const LEGACY_SEATS: Array[String] = ["host", "guest"]
const SEAT_MAP := {
	"1v1": {"s0": ["player", "A"], "s1": ["opponent", "B"]},
	"2v2": {"s0": ["a1", "A"], "s1": ["b1", "B"], "s2": ["a2", "A"], "s3": ["b2", "B"]},
	"coop_pve": {"s0": ["a1", "A"], "s1": ["a2", "A"]},
	"legacy": {"host": ["player", "A"], "guest": ["opponent", "B"]},
}


# 解析 JSON；失败返回 null 且不输出引擎错误（JSON.parse_string 失败会打印 ERROR）。
static func parse_json_quiet(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# 服务端消息字段的安全转换：类型不符（畸形 / 恶意消息）时返回默认值，不产生脚本错误。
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


# 字符串字段：只接受 String / StringName，其余（null、数字、容器）视为 ""，避免显示 "<null>" / "5.0"
static func str_of(v: Variant) -> String:
	if v is String or v is StringName:
		return str(v)
	return ""


# 结果 / 关闭原因这类词条 id：只接受短的小写标识符，否则 ""（界面改用通用文案）
static func reason_of(v: Variant) -> String:
	var t := str_of(v).strip_edges()
	if t == "" or t.length() > 32:
		return ""
	for i in t.length():
		var c := t[i]
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return ""
	return t


# 队伍结果：只接受 "A" / "B" / "draw"
static func team_of_result(v: Variant) -> String:
	var t := str_of(v)
	return t if t in ["A", "B", "draw"] else ""


static func to_bool(v: Variant, default: bool = false) -> bool:
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v) != 0.0
	return default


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


# ---------------------------------------------------------------- 模式与席位

static func normalize_mode(mode: String) -> String:
	return mode if MODES.has(mode) else MODE_1V1


# 真人席位数（合作模式的 AI 席位不计入）
static func seat_count(mode: String) -> int:
	return 4 if mode == MODE_2V2 else 2


static func is_coop(mode: String) -> bool:
	return mode == MODE_COOP


# 队伍模式（2v2 PvP 与合作挑战都用四 side 的 2v2 match）
static func is_team_mode(mode: String) -> bool:
	return mode == MODE_2V2 or mode == MODE_COOP


# 难度 id：只接受 easy / normal / hard，否则 ""（服务端 / 本地畸形值不显示原样字符串）
static func difficulty_of(v: Variant) -> String:
	var d := str_of(v)
	return d if DIFFICULTIES.has(d) else ""


# 队伍字母：只接受 "A" / "B"（RoomState 的 seats.*.team；畸形值视为 ""）
static func team_letter(v: Variant) -> String:
	var t := str_of(v)
	return t if t == "A" or t == "B" else ""


# 合作队伍（3 个不同的非空 family_id 字符串）；不合法返回 []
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


# 合作领取凭据（claim_token）只接受短的 [0-9A-Za-z_-] 串；否则 ""。凭据只交给进度服务暂存，
# 不进 URL / 日志 / sessionStorage / 恢复票据记录。
static func claim_token_of(v: Variant) -> String:
	var t := str_of(v)
	if t.length() < 16 or t.length() > 128:
		return ""
	for i in t.length():
		var c := t[i]
		if not ((c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_" or c == "-"):
			return ""
	return t


# Unix 秒 → UTC ISO 字符串（带 Z）；存储 / 记录一律 UTC
static func utc_iso(unix: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(unix)) + "Z"


static func is_valid_seat(seat: String) -> bool:
	return SEAT_IDS.has(seat) or LEGACY_SEATS.has(seat)


# 席位 → 战斗 side（服务端未给出 side 时的回退；以服务端为准）
static func side_for_seat(seat: String, mode: String = MODE_1V1) -> String:
	var entry: Array = _seat_entry(seat, mode)
	return str(entry[0]) if not entry.is_empty() else ""


# 席位 → 队伍 "A" | "B"（同上，仅作回退）
static func team_for_seat(seat: String, mode: String = MODE_1V1) -> String:
	var entry: Array = _seat_entry(seat, mode)
	return str(entry[1]) if not entry.is_empty() else ""


static func _seat_entry(seat: String, mode: String) -> Array:
	var table: Dictionary = SEAT_MAP["legacy"] if LEGACY_SEATS.has(seat) else SEAT_MAP.get(normalize_mode(mode), {})
	var v: Variant = table.get(seat, [])
	return v as Array if v is Array else []


# 某模式下的全部席位 id（显示顺序）；旧版 host / guest 房间保持原顺序
static func seat_ids_for(mode: String, legacy: bool = false) -> Array[String]:
	if legacy:
		return LEGACY_SEATS.duplicate()
	var out: Array[String] = []
	for i in seat_count(normalize_mode(mode)):
		out.append(SEAT_IDS[i])
	return out


# 1v1 的另一席位（旧接口；2v2 请按队伍判断）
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


# ---------------------------------------------------------------- 席位凭证（sessionStorage）

# 校验并规整凭证；任一字段缺失或席位非法时返回 {}。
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


# ---------------------------------------------------------------- 恢复票据（localStorage）

static func unix_now() -> float:
	return Time.get_unix_time_from_system()


# 票据有效期（秒）：服务端给出 resume_ticket_expires_at（Unix 秒）或 resume_ticket_ttl（秒）时用之，否则默认 15 分钟
static func resume_expiry_from_response(data: Dictionary, now_unix: float) -> float:
	var at: Variant = data.get("resume_ticket_expires_at", null)
	if (typeof(at) == TYPE_FLOAT or typeof(at) == TYPE_INT) and float(at) > now_unix:
		return minf(float(at), now_unix + RESUME_MAX_TTL)
	var ttl: Variant = data.get("resume_ticket_ttl", null)
	if (typeof(ttl) == TYPE_FLOAT or typeof(ttl) == TYPE_INT) and float(ttl) > 0.0:
		return now_unix + minf(float(ttl), RESUME_MAX_TTL)
	return now_unix + RESUME_DEFAULT_TTL


# 校验并规整票据记录；字段缺失、席位非法或 expires_at 非数字时返回 {}（不判断是否过期）。
# seat 可缺省（旧版记录），缺省为 ""：只会被"不限定席位"的查询取到。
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
	# 可选：房主的邀请路径（服务端恢复时不再返回邀请令牌，只能本地保存），只接受 /join/<hex>
	var inv_v: Variant = raw.get("invite_path", "")
	var inv: String = str(inv_v).strip_edges() if inv_v is String else ""
	if inv.begins_with("/join/") and inv.length() <= 200 and inv.substr(6).is_valid_hex_number(false):
		out["invite_path"] = inv
	var expiry: Variant = raw.get("expires_at", null)
	if not (typeof(expiry) == TYPE_FLOAT or typeof(expiry) == TYPE_INT) or not is_finite(float(expiry)):
		return {}
	out["expires_at"] = int(expiry)
	return out


# 存储中的全部合法记录（不判断过期），按 expires_at 从新到旧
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
			raw_list = [d]   # 旧版：单条记录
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


# 保存（或替换）一条票据：同一 room_id + seat 只保留最新一条；同一票据串不重复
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


# 读取最近一条匹配的票据记录（不判断过期）；room / seat 为空表示不限定。没有返回 {}
static func peek_resume_ticket(bridge, room: String = "", seat: String = "") -> Dictionary:
	for r in list_resume_records(bridge):
		if _record_matches(r, room, seat, ""):
			return r
	return {}


# 读取最近一条未过期且匹配的票据；所有已过期 / 损坏的记录顺带删除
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


# 删除票据。不带条件 = 全部删除；带条件时只删同时满足 room / ticket / seat 的记录：
# localStorage 跨标签页共享，不能误删另一标签页刚换到的新票据、同一浏览器其他席位或其他房间的票据。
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
