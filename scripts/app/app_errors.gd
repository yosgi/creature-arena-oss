extends RefCounted

# 错误码 → 错误页文案（经 Loc，按当前语言）。错误码来自 HTTP API / WS error 消息（见 docs/net_protocol.md），
# 另有客户端本地码：network_error（服务器不可达）、connection_lost（重连失败）、bad_response、http_error、
# service_unavailable（站点没有房间服务）、session_replaced（服务端以关闭码 4000 关闭：同一席位凭证已在另一个标签页 / 窗口上线）、
# server_update（房间因服务器更新被关闭：room_closed + reason server_update）、host_left（房主离开导致房间关闭：reason host_left）。
# 协议 v3 新增服务端码：room_not_found（服务器重启后房间不存在）、ticket_invalid（恢复票据未知 / 过期 / 已用 / 已撤销）、
# server_draining（503，服务器即将更新，暂停开房）。
# 协议 v4（合作剧情，以 server/room_manager.gd 为准）新增：invalid_stage（400，关卡不存在）、invalid_team（400，队伍不是 3 个
# 不同的合法阶段 1 family_id）、claim_not_found（404，合作结算未知 / 已确认 / 已过期）、store_unavailable（503，结算存储不可用）。
# 词表 common.json：error.<code>.title（错误页标题）与 error.<code>（说明）；未知码用 error.unknown。
# 文案只用于显示，逻辑判断一律用错误码。

const Loc := preload("res://scripts/i18n/loc.gd")

# 所有已知错误码（服务端 HTTP / WS / ack 与客户端本地码）；测试校验每个都有词条
const CODES: Array[String] = [
	"invite_not_found", "room_full", "room_closed", "version_mismatch", "network_error", "connection_lost",
	"unauthorized", "session_replaced", "room_not_found", "rate_limited", "server_full", "bad_response",
	"http_error", "service_unavailable", "hello_timeout", "bad_message", "bad_request", "not_found",
	"invalid_state", "opponent_left", "not_playing", "paused", "stale_seq",
	"ticket_invalid", "server_draining", "server_update", "mode_unavailable", "host_left",
	"invalid_stage", "invalid_team", "claim_not_found", "store_unavailable",
]


# 返回 {code, title, message}，按当前语言。
static func describe(code: String) -> Dictionary:
	return {"code": code, "title": Loc.error_title(code), "message": Loc.error_text(code)}


static func is_known(code: String) -> bool:
	return CODES.has(code) and Loc.has_key("error.%s.title" % code)
