extends RefCounted

# Client IP detection, shared by HTTP and WebSocket.
# - A peer that is neither loopback nor in trusted_proxies: always the TCP peer address; forwarded headers are ignored, as they
# can be forged.
# - A trusted peer: the first of
# 1) the header named by trusted_client_ip_header (e.g. Cloudflare's CF-Connecting-IP),
# 2) the rightmost entry of X-Forwarded-For, added by the proxy nearest to this server,
# 3) X-Real-IP;
# otherwise the peer address.
# Values may only contain hex digits, '.' and ':' and at most 45 characters, which keeps arbitrary text out of the rate
# limit tables and logs.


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


# headers has lower-case names as keys.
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
