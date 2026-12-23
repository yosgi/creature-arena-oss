extends RefCounted

# The set of rooms: create, join, resume, authenticate, rate limits, draining, cleanup, and claiming co-op results.
# Invite tokens, resume tickets and claim tokens are indexed by their SHA-256; plain tokens are kept neither in memory nor on
# disk, except that a room keeps its claim tokens in memory while it exists, to send them again when a seat reconnects.

const Room := preload("res://server/room.gd")
const Secure := preload("res://server/secure.gd")

const RATE_WINDOW := 60.0
# Closed rooms are kept for room_idle_timeout (returning 410) and then removed. At most max_rooms x this factor are kept;
# the oldest go first.
const CLOSED_RETENTION_FACTOR := 2

var config: Dictionary = {}
var log = null
var sim_factory: Callable
var modes: Array[String] = ["1v1", "2v2", "coop_pve"]  # modes that can be created; only 1v1 if the core has no match parameter
var catalog = null  # server/coop_catalog.gd; without it coop_pve gives mode_unavailable
var results_store = null            # server/coop_results.gd
var prologue_matches := 0
var draining: bool = false
var drain_expires_at: float = 0.0  # monotonic time at which draining ends by itself
var rooms: Dictionary = {}          # room_id -> Room
var _invites: Dictionary = {}       # sha256(invite_token).hex -> room_id
var _tickets: Dictionary = {}  # sha256(resume_ticket) as hex -> room_id; only locates the room, whose seat digests decide
var _create_hist: Dictionary = {}   # ip -> Array[float]
var _join_hist: Dictionary = {}     # ip -> Array[float]
var _resume_hist: Dictionary = {}   # ip -> Array[float]
var _claim_hist: Dictionary = {}  # ip -> Array[float], shared by /api/coop/result and /api/coop/ack
var _gc_acc: float = 0.0
var _purge_acc: float = 0.0
const COOP_PURGE_INTERVAL := 60.0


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


# Load of open rooms, weighted by capacity (room_weight_2v2 for 2v2), compared with max_rooms.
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


# Running battles (playing + countdown); /healthz and the drain script use it to decide when a restart is safe.
func active_matches() -> int:
	var n := prologue_matches
	for id in rooms:
		var r: Room = rooms[id]
		if r.is_active_match():
			n += 1
	return n


# Returns {status, body}; the HTTP layer adds protocol_version and ws_url to the body. coop: {difficulty, team} for coop_pve,
# raw from the request and validated here.
func create_room(ip: String, now: float, mode: String = "1v1", coop: Dictionary = {}) -> Dictionary:
	if draining:
		return _draining_err()
	if not Room.MODES.has(mode):
		return _err(400, "bad_request", "mode must be \"1v1\", \"2v2\" or \"coop_pve\".")
	if mode == "2v2" and not bool(config.get("pvp_2v2_enabled", false)):
		return _err(400, "mode_unavailable", "Four-player PvP rooms are temporarily unavailable.")
	if not modes.has(mode) or (mode == Room.COOP and (catalog == null or not catalog.is_ready())):
		return _err(400, "mode_unavailable", "This server does not support that mode yet.")
	var host_team: Array = []
	var difficulty := ""
	if mode == Room.COOP:
		# Only checks that the values exist and are well-formed: co-op has no entry requirement, and clients settle their own rewards.
		if not catalog.has_difficulty(coop.get("difficulty", null)):
			return _err(400, "invalid_difficulty", "difficulty must be \"easy\", \"normal\" or \"hard\".")
		difficulty = str(coop["difficulty"])
		var checked: Dictionary = catalog.validate_team(coop.get("team", null))
		if not bool(checked["ok"]):
			return _err(400, "invalid_team", "team must be 3 different stage-1 family ids.")
		host_team = checked["team"]
	elif coop.get("team", null) != null:
		var checked: Dictionary = catalog.validate_team(coop["team"]) if catalog != null else {"ok": false}
		if not bool(checked.get("ok", false)):
			return _err(400, "invalid_team", "team must be 3 different stage-1 family ids.")
		host_team = checked["team"]
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_create_hist, ip, now) >= limit:
		log.warn("room_create_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many rooms created from this address; try again later.")
	var probe_weight := Room.weight_for(mode, config)
	if live_load() + probe_weight > int(config.get("max_rooms", 30)):
		log.warn("server_full", "", {"ip": ip, "mode": mode})
		return _err(503, "server_full", "Server is at room capacity; try again later.")
	# Limit on open rooms per IP, so that one source cannot take all capacity.
	if live_count_for_ip(ip) >= int(config.get("max_live_rooms_per_ip", 3)):
		log.warn("room_create_ip_cap", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many open rooms from this address; close one or try again later.")
	var room_id := Secure.random_hex(16)
	while rooms.has(room_id):
		room_id = Secure.random_hex(16)
	var room := Room.new(room_id, config, log, sim_factory, now, mode)
	room.creator_ip = ip
	room.catalog = catalog
	if mode == Room.COOP:
		room.results_store = results_store
		room.setup_coop(difficulty, host_team)
	elif not host_team.is_empty():
		room.seats[Room.HOST_SEAT].roster = host_team.duplicate()
	var creds: Dictionary = room.open_for_host(now)
	rooms[room_id] = room
	var invite_token: String = creds["invite_token"]
	_invites[room.invite_digest.hex_encode()] = room_id
	_index_ticket(str(creds["resume_ticket"]), room_id)
	_record(_create_hist, ip, now)
	log.info("room_created", room_id, {"ip": ip, "mode": mode, "rooms": live_count(), "load": live_load(), "difficulty": room.difficulty})
	var body := room.seat_info(Room.HOST_SEAT)
	body["session_token"] = creds["session_token"]
	body["resume_ticket"] = creds["resume_ticket"]
	body["invite_token"] = invite_token
	body["invite_path"] = "/join/" + invite_token
	return {"status": 201, "body": body}


# team_v is required for coop_pve and optional in PvP, where older clients without one get the default team.
func join_room(ip: String, invite_token: String, now: float, team_v: Variant = null) -> Dictionary:
	# Same per-minute limit as creating rooms, counted separately; slows down guessing of invite tokens.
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
			# reason (host_left / idle_timeout / server_update / ...) lets the client explain what happened.
			var closed := _err(410, "room_closed", "Room is closed.")
			(closed["body"] as Dictionary)["reason"] = room.close_reason
			return closed
		"full":
			log.info("room_join_rejected_full", room_id, {"ip": ip})
			return _err(409, "room_full", "All seats in this room are taken.")
	var team: Array = []
	if room.is_coop():
		var checked: Dictionary = catalog.validate_team(team_v) if catalog != null else {"ok": false}
		if not bool(checked.get("ok", false)):
			return _err(400, "invalid_team", "team must be 3 different stage-1 family ids.")
		team = checked["team"]
	elif team_v != null:
		var checked: Dictionary = catalog.validate_team(team_v) if catalog != null else {"ok": false}
		if not bool(checked.get("ok", false)):
			return _err(400, "invalid_team", "team must be 3 different stage-1 family ids.")
		team = checked["team"]
	var creds: Dictionary = room.join_next(now, team)
	var seat := str(creds["seat"])
	_index_ticket(str(creds["resume_ticket"]), room_id)
	log.info("room_joined", room_id, {"ip": ip, "seat": seat})
	var body := room.seat_info(seat)
	body["session_token"] = creds["session_token"]
	body["resume_ticket"] = creds["resume_ticket"]
	return {"status": 200, "body": body}


# /api/rooms/resume: exchanges a resume ticket for new credentials of the same seat. Tickets are single-use and rotate on success.
# room_id_hint is the client's stored room id (optional): with an unknown ticket and no such room, the answer is
# room_not_found, which explains a server restart.
func resume(ip: String, ticket: String, room_id_hint: String, now: float) -> Dictionary:
	var limit := int(config.get("max_rooms_per_ip_per_minute", 10))
	if _recent_count(_resume_hist, ip, now) >= limit:
		log.warn("room_resume_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many resume attempts from this address; try again later.")
	_record(_resume_hist, ip, now)
	# The hint names a missing or ended room, so no ticket can work: answer room_not_found.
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
		# reason (e.g. server_update after draining) lets the client tell an update from a normal end.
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


# POST /api/coop/result (ack = false) and POST /api/coop/ack (ack = true).
# result: 200 {result} | 404 claim_not_found (unknown, confirmed, expired or malformed) | 429 | 503 store_unavailable.
# ack: 200 {acked: true, removed: bool}, also when repeated | 400 bad_request (malformed token) | 429.
# Both share max_coop_claims_per_ip_per_minute. Tokens are never logged.
func coop_claim(ip: String, token: String, now: float, ack: bool) -> Dictionary:
	var limit := int(config.get("max_coop_claims_per_ip_per_minute", 30))
	if _recent_count(_claim_hist, ip, now) >= limit:
		log.warn("coop_claim_rate_limited", "", {"ip": ip})
		return _err(429, "rate_limited", "Too many result requests from this address; try again later.")
	_record(_claim_hist, ip, now)
	if results_store == null:
		return _err(503, "store_unavailable", "Result store is not available.")
	if ack:
		if not Secure.is_hex_token(token, 64):
			return _err(400, "bad_request", "claim_token must be 64 lowercase hex characters.")
		var res: Dictionary = results_store.find(token)
		var removed: bool = results_store.remove(token)
		if removed:
			log.info("coop_result_acked", str(res.get("room_id", "")), {"seat": str(res.get("seat", "")), "battle_id": str(res.get("battle_id", "")), "ip": ip})
		return {"status": 200, "body": {"acked": true, "removed": removed}}
	var found: Dictionary = results_store.find(token)
	if found.is_empty():
		return _err(404, "claim_not_found", "Result is unknown, already acknowledged or expired.")
	log.info("coop_result_fetched", str(found.get("room_id", "")), {"seat": str(found.get("seat", "")), "battle_id": str(found.get("battle_id", "")), "ip": ip})
	return {"status": 200, "body": {"result": found}}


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


# Bearer authentication: returns {status, room, seat}. 404 for a missing room, 401 for wrong credentials.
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


# Draining switch; never persisted, so a new process is not draining. As a dead man's switch every drain request sets an expiry of
# now + drain_max_seconds, so that an interrupted CI job, a failed undrain or a replayed request cannot keep production from
# opening rooms.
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
	_purge_acc += delta
	if _purge_acc >= COOP_PURGE_INTERVAL:
		_purge_acc = 0.0
		if results_store != null:
			results_store.purge()


# Removes closed rooms past their retention, dead ticket entries and old rate limit records.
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
	# Ticket index: keep only digests that are still valid in a room, dropping revoked, rotated and closed ones.
	var live := {}
	for id in rooms:
		var r: Room = rooms[id]
		for h in r.ticket_digests_hex():
			live[h] = true
	for key in _tickets.keys():
		if not live.has(key):
			_tickets.erase(key)
	for hist in [_create_hist, _join_hist, _resume_hist, _claim_hist]:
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
