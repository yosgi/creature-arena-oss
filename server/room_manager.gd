extends RefCounted

# 房间集合：创建 / 加入 / 恢复 / 鉴权 / 限流 / 排空 / 超时清理。
# 邀请令牌与恢复票据的索引都以 SHA-256 摘要为键，内存中不保存任何明文令牌。

const Room := preload("res://server/room.gd")
const Secure := preload("res://server/secure.gd")

const RATE_WINDOW := 60.0
# 已关闭房间保留时长（返回 410）后清除；没有单独配置项，沿用 room_idle_timeout
# 已关闭房间总数上限 = max_rooms × 该倍数，超出时提前清除最早关闭的
const CLOSED_RETENTION_FACTOR := 2

var config: Dictionary = {}
var log = null
var sim_factory: Callable
var modes: Array[String] = ["1v1", "2v2"]   # 战斗核心支持的模式（核心未实现 match 参数时只有 1v1）
var draining: bool = false
var drain_expires_at: float = 0.0   # 排空自动失效时刻（单调时钟）
var rooms: Dictionary = {}          # room_id -> Room
var _invites: Dictionary = {}       # sha256(invite_token).hex -> room_id
var _tickets: Dictionary = {}       # sha256(resume_ticket).hex -> room_id（以房间内席位摘要为准，索引只做定位）
var _create_hist: Dictionary = {}   # ip -> Array[float]
var _join_hist: Dictionary = {}     # ip -> Array[float]
var _resume_hist: Dictionary = {}   # ip -> Array[float]
var _gc_acc: float = 0.0


func _init(p_config: Dictionary, p_log, p_sim_factory: Callable) -> void:
	config = p_config
	log = p_log
	sim_factory = p_sim_factory


func live_count() -> int:
	var n := 0
	for id in rooms:
		var r: Room = rooms[id]
		if not r.is_closed():
			n += 1
	return n


# 按容量权重计的存活房间负载（2v2 计 room_weight_2v2），与 max_rooms 比较
func live_load() -> int:
	var n := 0
	for id in rooms:
		var r: Room = rooms[id]
		if not r.is_closed():
			n += r.weight()
	return n


func live_count_for_ip(ip: String) -> int:
	var n := 0
	for id in rooms:
		var r: Room = rooms[id]
		if not r.is_closed() and r.creator_ip == ip:
			n += 1
	return n


# 进行中的对局数（playing + countdown），/healthz 与排空脚本据此判断能否重启
func active_matches() -> int:
	var n := 0
	for id in rooms:
		var r: Room = rooms[id]
		if r.is_active_match():
			n += 1
	return n


# 返回 {status, body}；body 不含 protocol_version / ws_url（由 HTTP 层统一追加）
func create_room(ip: String, now: float, mode: String = "1v1") -> Dictionary:
	if draining:
		return _draining_err()
	if not Room.MODES.has(mode):
		return _err(400, "bad_request", "mode must be \"1v1\" or \"2v2\".")
	if not modes.has(mode):
		return _err(400, "mode_unavailable", "This server does not support that mode yet.")
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_create_hist, ip, now) >= limit:
		log.warn("room_create_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many rooms created from this address; try again later.")
	var probe_weight := maxi(1, int(config.get("room_weight_2v2", 3))) if mode == "2v2" else 1
	if live_load() + probe_weight > int(config.get("max_rooms", 30)):
		log.warn("server_full", "", {"ip": ip, "mode": mode})
		return _err(503, "server_full", "Server is at room capacity; try again later.")
	# 同一 IP 同时存活（未关闭）的房间数上限：防止单个来源占满容量
	if live_count_for_ip(ip) >= int(config.get("max_live_rooms_per_ip", 3)):
		log.warn("room_create_ip_cap", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many open rooms from this address; close one or try again later.")
	var room_id := Secure.random_hex(16)
	while rooms.has(room_id):
		room_id = Secure.random_hex(16)
	var room := Room.new(room_id, config, log, sim_factory, now, mode)
	room.creator_ip = ip
	var creds: Dictionary = room.open_for_host(now)
	rooms[room_id] = room
	var invite_token: String = creds["invite_token"]
	_invites[room.invite_digest.hex_encode()] = room_id
	_index_ticket(str(creds["resume_ticket"]), room_id)
	_record(_create_hist, ip, now)
	log.info("room_created", room_id, {"ip": ip, "mode": mode, "rooms": live_count(), "load": live_load()})
	var body := room.seat_info(Room.HOST_SEAT)
	body["session_token"] = creds["session_token"]
	body["resume_ticket"] = creds["resume_ticket"]
	body["invite_token"] = invite_token
	body["invite_path"] = "/join/" + invite_token
	return {"status": 201, "body": body}


func join_room(ip: String, invite_token: String, now: float) -> Dictionary:
	# 加入尝试与创建共用同一个每 IP 每分钟上限（各自计数），限制对邀请令牌的穷举
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_join_hist, ip, now) >= limit:
		log.warn("room_join_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many join attempts from this address; try again later.")
	_record(_join_hist, ip, now)
	if draining:
		return _draining_err()
	if not Secure.is_hex_token(invite_token, 64):
		return _err(404, "invite_not_found", "Invite link is unknown or has expired.")
	var key := Secure.sha256(invite_token).hex_encode()
	if not _invites.has(key):
		return _err(404, "invite_not_found", "Invite link is unknown or has expired.")
	var room_id: String = _invites[key]
	if not rooms.has(room_id):
		return _err(404, "invite_not_found", "Invite link is unknown or has expired.")
	var room: Room = rooms[room_id]
	if not room.invite_matches(invite_token):
		return _err(404, "invite_not_found", "Invite link is unknown or has expired.")
	match room.join_status():
		"closed":
			# reason：host_left（房主离开）/ idle_timeout / server_update / … 供客户端给出明确提示
			var closed := _err(410, "room_closed", "Room is closed.")
			(closed["body"] as Dictionary)["reason"] = room.close_reason
			return closed
		"full":
			log.info("room_join_rejected_full", room_id, {"ip": ip})
			return _err(409, "room_full", "All seats in this room are taken.")
	var creds: Dictionary = room.join_next(now)
	var seat := str(creds["seat"])
	_index_ticket(str(creds["resume_ticket"]), room_id)
	log.info("room_joined", room_id, {"ip": ip, "seat": seat})
	var body := room.seat_info(seat)
	body["session_token"] = creds["session_token"]
	body["resume_ticket"] = creds["resume_ticket"]
	return {"status": 200, "body": body}


# /api/rooms/resume：用恢复票据换取原席位的新会话凭证与新票据（单次使用，成功即轮换）。
# room_id_hint：客户端本地保存的 room_id（可选），票据未知且该房间不存在时回 room_not_found（服务器重启后的明确提示）。
func resume(ip: String, ticket: String, room_id_hint: String, now: float) -> Dictionary:
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_resume_hist, ip, now) >= limit:
		log.warn("room_resume_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many resume attempts from this address; try again later.")
	_record(_resume_hist, ip, now)
	# room_id 提示指向不存在或已结束的房间：票据无论如何都不可用，明确回 room_not_found（"房间已结束"）
	var hint_missing := Secure.is_hex_token(room_id_hint, 32) and (not rooms.has(room_id_hint) or (rooms[room_id_hint] as Room).is_closed())
	if not Secure.is_hex_token(ticket, 64):
		return _resume_unknown(hint_missing)
	var digest := Secure.sha256(ticket)
	var key := digest.hex_encode()
	if not _tickets.has(key):
		return _resume_unknown(hint_missing)
	var room_id: String = _tickets[key]
	if not rooms.has(room_id):
		_tickets.erase(key)
		return _err(404, "room_not_found", "Room no longer exists (the server may have restarted).")
	var room: Room = rooms[room_id]
	if room.is_closed():
		_tickets.erase(key)
		# reason（如 server_update = 排空关闭）供客户端区分"服务器即将更新"与普通结束
		var ended := _err(404, "room_not_found", "Room has ended.")
		(ended["body"] as Dictionary)["reason"] = room.close_reason
		return ended
	var seat := room.seat_for_ticket_digest(digest)
	if seat == "":
		_tickets.erase(key)
		return _ticket_invalid()
	if not room.ticket_alive(seat, now):
		room.revoke_ticket(seat)
		_tickets.erase(key)
		log.info("resume_ticket_expired", room_id, {"seat": seat})
		return _ticket_invalid()
	if draining and room.state != "playing" and room.state != "finished":
		return _draining_err()
	var creds: Dictionary = room.resume_seat(seat, now)
	_tickets.erase(key)
	_index_ticket(str(creds["resume_ticket"]), room_id)
	log.info("room_resumed", room_id, {"ip": ip, "seat": seat})
	var body := room.seat_info(seat)
	body["session_token"] = creds["session_token"]
	body["resume_ticket"] = creds["resume_ticket"]
	return {"status": 200, "body": body}


func _resume_unknown(hint_missing: bool) -> Dictionary:
	if hint_missing:
		return _err(404, "room_not_found", "Room no longer exists (the server may have restarted).")
	return _ticket_invalid()


static func _ticket_invalid() -> Dictionary:
	return _err(401, "ticket_invalid", "Resume ticket is unknown, expired, used or revoked.")


static func _draining_err() -> Dictionary:
	return _err(503, "server_draining", "Server is about to update; try again shortly.")


func _index_ticket(ticket: String, room_id: String) -> void:
	_tickets[Secure.sha256(ticket).hex_encode()] = room_id


# Bearer 鉴权：返回 {status, room, seat}。房间不存在 404；凭证不符 401
func authorize(room_id: String, session_token: String) -> Dictionary:
	if not Secure.is_hex_token(room_id, 32) or not rooms.has(room_id):
		return {"status": 404}
	var room: Room = rooms[room_id]
	if not Secure.is_hex_token(session_token, 64):
		return {"status": 401}
	var seat := room.seat_for_token(session_token)
	if seat == "":
		return {"status": 401}
	return {"status": 200, "room": room, "seat": seat}


func get_room(room_id: String) -> Room:
	if rooms.has(room_id):
		return rooms[room_id]
	return null


# 排空开关：新进程总是非排空（不持久化）。
# 自动失效（dead-man switch）：每次 drain 把截止时刻设为 now + drain_max_seconds，到期自动恢复开房，
# 防止 CI 中断 / undrain 请求失败 / 重放的旧 drain 请求让生产长期拒绝开房。
func set_draining(flag: bool, now: float) -> void:
	if flag:
		drain_expires_at = now + float(config.get("drain_max_seconds", 2700.0))
	if draining == flag:
		return
	draining = flag
	log.warn("server_draining" if flag else "server_undrained", "", {"rooms": live_count(), "active_matches": active_matches()})
	for id in rooms.keys():
		var r: Room = rooms[id]
		if flag:
			r.on_drain(now)
		else:
			r.on_undrain(now)


func tick(delta: float, now: float) -> void:
	if draining and now >= drain_expires_at:
		log.warn("drain_expired", "", {"active_matches": active_matches()})
		set_draining(false, now)
	for id in rooms.keys():
		var r: Room = rooms[id]
		r.tick(delta, now)
	_gc_acc += delta
	if _gc_acc >= 1.0:
		_gc_acc = 0.0
		_collect(now)


# 清除超过保留期的已关闭房间、失效的票据索引与过期限流记录
func _collect(now: float) -> void:
	var retention := float(config.get("room_idle_timeout", 600.0))
	var closed: Array = []
	for id in rooms.keys():
		var r: Room = rooms[id]
		if r.is_closed():
			if now - r.closed_at > retention:
				_purge(r)
			else:
				closed.append(r)
	var cap := int(config.get("max_rooms", 30)) * CLOSED_RETENTION_FACTOR
	if closed.size() > cap:
		closed.sort_custom(func(a, b): return a.closed_at < b.closed_at)
		for i in closed.size() - cap:
			_purge(closed[i])
	# 票据索引：只保留房间内仍有效的摘要（撤销 / 轮换 / 房间关闭后的条目在这里清掉）
	var live := {}
	for id in rooms:
		var r: Room = rooms[id]
		for h in r.ticket_digests_hex():
			live[h] = true
	for key in _tickets.keys():
		if not live.has(key):
			_tickets.erase(key)
	for hist in [_create_hist, _join_hist, _resume_hist]:
		var h: Dictionary = hist
		for ip in h.keys():
			_recent_count(h, ip, now)
			var list: Array = h[ip]
			if list.is_empty():
				h.erase(ip)


func ticket_index_size() -> int:
	return _tickets.size()


func _purge(r: Room) -> void:
	_invites.erase(r.invite_digest.hex_encode())
	rooms.erase(r.room_id)
	log.info("room_purged", r.room_id, {})


func close_all(now: float) -> void:
	for id in rooms.keys():
		var r: Room = rooms[id]
		r.close(now, "server_shutdown")


func _recent_count(hist: Dictionary, ip: String, now: float) -> int:
	if not hist.has(ip):
		return 0
	var list: Array = hist[ip]
	while not list.is_empty() and now - float(list[0]) >= RATE_WINDOW:
		list.pop_front()
	return list.size()


func _record(hist: Dictionary, ip: String, now: float) -> void:
	if not hist.has(ip):
		hist[ip] = []
	var list: Array = hist[ip]
	list.append(now)


static func _err(status: int, code: String, message: String) -> Dictionary:
	return {"status": status, "body": {"error": code, "message": message}}
