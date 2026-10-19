extends RefCounted

# 错误码 → 错误页文案。错误码来自 HTTP API / WS error 消息（见 docs/net_protocol.md），
# 另有客户端本地码：network_error（服务器不可达）、connection_lost（重连失败）、bad_response、http_error、
# session_replaced（服务端以关闭码 4000 关闭：同一席位凭证已在另一个标签页 / 窗口上线）。

const TEXTS := {
	"invite_not_found": ["INVITE NOT FOUND", "THIS INVITE LINK IS INVALID OR HAS EXPIRED. ASK YOUR FRIEND FOR A NEW LINK."],
	"room_full": ["ROOM IS FULL", "SOMEONE ELSE HAS ALREADY TAKEN THE SECOND SEAT."],
	"room_closed": ["ROOM CLOSED", "THIS ROOM HAS BEEN CLOSED. CREATE A NEW ROOM TO PLAY AGAIN."],
	"version_mismatch": ["UPDATE REQUIRED", "YOUR GAME VERSION DOES NOT MATCH THE SERVER. RELOAD THE PAGE TO UPDATE."],
	"network_error": ["SERVER UNREACHABLE", "CHECK YOUR CONNECTION AND TRY AGAIN. SOLO PRACTICE STILL WORKS OFFLINE."],
	"connection_lost": ["CONNECTION LOST", "COULD NOT RECONNECT TO THE ROOM. CHECK YOUR CONNECTION."],
	"unauthorized": ["SEAT EXPIRED", "YOUR SEAT IN THIS ROOM IS NO LONGER VALID."],
	"session_replaced": ["OPENED IN ANOTHER TAB", "THIS SEAT IS NOW IN USE IN ANOTHER TAB OR WINDOW. KEEP PLAYING THERE, OR GO BACK TO THE MENU HERE."],
	"room_not_found": ["ROOM NOT FOUND", "THIS ROOM NO LONGER EXISTS."],
	"rate_limited": ["TOO MANY REQUESTS", "PLEASE WAIT A MOMENT AND TRY AGAIN."],
	"server_full": ["SERVER BUSY", "NO ROOMS ARE AVAILABLE RIGHT NOW. TRY AGAIN LATER."],
	"bad_response": ["SERVER ERROR", "THE SERVER SENT AN UNEXPECTED RESPONSE."],
	"http_error": ["SERVER ERROR", "THE SERVER COULD NOT HANDLE THE REQUEST."],
	"service_unavailable": ["ONLINE PLAY UNAVAILABLE", "THIS SITE HAS NO ROOM SERVICE YET. SOLO PRACTICE STILL WORKS."],
}
const DEFAULT_TEXT := ["SOMETHING WENT WRONG", "PLEASE RETURN TO THE MENU AND TRY AGAIN."]


# 返回 {code, title, message}；title / message 均为英文大写。
static func describe(code: String) -> Dictionary:
	var pair: Array = TEXTS.get(code, DEFAULT_TEXT)
	return {"code": code, "title": str(pair[0]), "message": str(pair[1])}


static func is_known(code: String) -> bool:
	return TEXTS.has(code)
