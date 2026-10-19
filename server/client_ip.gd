extends RefCounted

# 客户端 IP 判定（HTTP 与 WS 共用，规则一致）：
# - 对端不是回环地址、也不在 trusted_proxies 中 → 一律用 TCP 对端地址，忽略任何转发头（防伪造）。
# - 对端可信（同机反向代理 / 配置的可信代理）→ 依次取：
#   1) trusted_client_ip_header 指定的头（如 Cloudflare 的 CF-Connecting-IP）；
#   2) X-Forwarded-For 最右一项（离本服务最近的代理追加的那一项）；
#   3) X-Real-IP；
#   都没有或格式不合法 → 对端地址。
# 头的值只接受 IP 字符（hex 数字、'.'、':'），长度 ≤ 45，避免任意字符串进入限流表与日志。


static func is_loopback(ip: String) -> bool:
	return ip.begins_with("127.") or ip == "::1" or ip.begins_with("::ffff:127.")


# "a, b ,c" → ["a", "b", "c"]
static func parse_list(text: String) -> Array[String]:
	var out: Array[String] = []
	for item in text.split(",", false):
		var s := item.strip_edges()
		if not s.is_empty():
			out.append(s)
	return out


static func is_trusted_peer(peer_ip: String, trusted_proxies: Array[String]) -> bool:
	return is_loopback(peer_ip) or trusted_proxies.has(peer_ip)


static func is_ip_text(s: String) -> bool:
	if s.length() < 2 or s.length() > 45:
		return false
	var has_sep := false
	for i in s.length():
		var c := s.unicode_at(i)
		var digit := c >= 48 and c <= 57
		var hex := (c >= 97 and c <= 102) or (c >= 65 and c <= 70)
		if c == 46 or c == 58:
			has_sep = true
		elif not (digit or hex):
			return false
	return has_sep


# headers：键为小写头名
static func effective(peer_ip: String, headers: Dictionary, trusted_header: String, trusted_proxies: Array[String]) -> String:
	if not is_trusted_peer(peer_ip, trusted_proxies):
		return peer_ip
	var custom := trusted_header.strip_edges().to_lower()
	if not custom.is_empty() and headers.has(custom):
		var v := str(headers[custom]).strip_edges()
		if is_ip_text(v):
			return v
	if headers.has("x-forwarded-for"):
		var items := str(headers["x-forwarded-for"]).split(",", false)
		if not items.is_empty():
			var last := items[items.size() - 1].strip_edges()
			if is_ip_text(last):
				return last
	if headers.has("x-real-ip"):
		var real := str(headers["x-real-ip"]).strip_edges()
		if is_ip_text(real):
			return real
	return peer_ip
