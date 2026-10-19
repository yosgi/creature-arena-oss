extends RefCounted

# 房间集合：创建 / 加入 / 鉴权 / 限流 / 超时清理。
# 邀请令牌索引以 SHA-256 摘要为键，内存中不保存任何明文令牌。

const Room := preload("res://server/room.gd")
const Secure := preload("res://server/secure.gd")

const RATE_WINDOW := 60.0
# 已关闭房间保留时长（返回 410）后清除；没有单独配置项，沿用 room_idle_timeout
# 已关闭房间总数上限 = max_rooms × 该倍数，超出时提前清除最早关闭的
const CLOSED_RETENTION_FACTOR := 2

var config: Dictionary = {}
var log = null
var sim_factory: Callable
var rooms: Dictionary = {}          # room_id -> Room
var _invites: Dictionary = {}       # sha256(invite_token).hex -> room_id
var _create_hist: Dictionary = {}   # ip -> Array[float]
var _join_hist: Dictionary = {}     # ip -> Array[float]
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


func live_count_for_ip(ip: String) -> int:
	var n := 0
	for id in rooms:
		var r: Room = rooms[id]
		if not r.is_closed() and r.creator_ip == ip:
			n += 1
	return n


# 返回 {status, body}；body 不含 protocol_version（由 HTTP 层统一追加）
func create_room(ip: String, now: float) -> Dictionary:
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_create_hist, ip, now) >= limit:
		log.warn("room_create_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many rooms created from this address; try again later.")
	if live_count() >= int(config.get("max_rooms", 60)):
		log.warn("server_full", "", {"ip": ip})
		return _err(503, "server_full", "Server is at room capacity; try again later.")
	# 同一 IP 同时存活（未关闭）的房间数上限：防止单个来源占满容量
	if live_count_for_ip(ip) >= int(config.get("max_live_rooms_per_ip", 3)):
		log.warn("room_create_ip_cap", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many open rooms from this address; close one or try again later.")
	var room_id := Secure.random_hex(16)
	while rooms.has(room_id):
		room_id = Secure.random_hex(16)
	var room := Room.new(room_id, config, log, sim_factory, now)
	room.creator_ip = ip
	var creds: Dictionary = room.open_for_host(now)
	rooms[room_id] = room
	var invite_token: String = creds["invite_token"]
	_invites[room.invite_digest.hex_encode()] = room_id
	_record(_create_hist, ip, now)
	log.info("room_created", room_id, {"ip": ip, "rooms": live_count()})
	return {"status": 201, "body": {
		"room_id": room_id, "seat": "host", "side": "player",
		"session_token": creds["session_token"], "invite_token": invite_token,
		"invite_path": "/join/" + invite_token,
	}}


func join_room(ip: String, invite_token: String, now: float) -> Dictionary:
	# 加入尝试与创建共用同一个每 IP 每分钟上限（各自计数），限制对邀请令牌的穷举
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_join_hist, ip, now) >= limit:
		log.warn("room_join_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many join attempts from this address; try again later.")
	_record(_join_hist, ip, now)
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
			return _err(410, "room_closed", "Room is closed.")
		"full":
			log.info("room_join_rejected_full", room_id, {"ip": ip})
			return _err(409, "room_full", "Room already has two players.")
	var session_token := room.join_guest(now)
	log.info("room_joined", room_id, {"ip": ip, "seat": "guest"})
	return {"status": 200, "body": {"room_id": room_id, "seat": "guest", "side": "opponent", "session_token": session_token}}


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


func tick(delta: float, now: float) -> void:
	for id in rooms.keys():
		var r: Room = rooms[id]
		r.tick(delta, now)
	_gc_acc += delta
	if _gc_acc >= 1.0:
		_gc_acc = 0.0
		_collect(now)


# 清除超过保留期的已关闭房间与过期限流记录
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
	var cap := int(config.get("max_rooms", 60)) * CLOSED_RETENTION_FACTOR
	if closed.size() > cap:
		closed.sort_custom(func(a, b): return a.closed_at < b.closed_at)
		for i in closed.size() - cap:
			_purge(closed[i])
	for hist in [_create_hist, _join_hist]:
		var h: Dictionary = hist
		for ip in h.keys():
			_recent_count(h, ip, now)
			var list: Array = h[ip]
			if list.is_empty():
				h.erase(ip)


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
