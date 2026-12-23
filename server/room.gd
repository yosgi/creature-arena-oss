extends RefCounted

# One invite room: 1v1, 2v2 PvP, or coop_pve, where two humans each fight an AI opponent.
# Owns the state machine, seats and teams, session credentials and resume tickets, seq / ack idempotency, rate limits, pausing and
# reconnecting, draining and the battles. Co-op rules live in coop_match.gd and coop_lanes.gd, which act on this room's state.
# States: waiting_for_guest (a seat is free) -> both_joined (all seats taken; co-op: planning) -> countdown -> playing ->
# finished. See docs/net_protocol.md and docs/progression_2v2_contract.md.
# Every `now` is the server's monotonic clock in seconds and can be injected.

const Seat := preload("res://server/room_seat.gd")
const Secure := preload("res://server/secure.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const WsSchema := preload("res://server/ws_schema.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")
const CoopLanes := preload("res://server/coop_lanes.gd")
const CoopMatch := preload("res://server/coop_match.gd")

const LANE_CAP := CoopLanes.LANE_CAP
const LANE_SLACK_TICKS := CoopLanes.LANE_SLACK_TICKS
const LANE_MAX_LAG := CoopLanes.LANE_MAX_LAG
const LANE_MAX_STEPS := CoopLanes.LANE_MAX_STEPS

const ACK_CACHE_SIZE := 64
# Disconnect when a window holds more than max_messages_per_second x this factor.
const RATE_HARD_FACTOR := 5
const MODES: Array[String] = ["1v1", "2v2", "coop_pve"]
const COOP := "coop_pve"
const HOST_SEAT := "s0"
# Seat -> battle side and team. Free seats are filled in array order.
const SEAT_LAYOUT := {
	"1v1": [
		{"seat": "s0", "side": "player", "team": "A"},
		{"seat": "s1", "side": "opponent", "team": "B"},
	],
	"2v2": [
		{"seat": "s0", "side": "a1", "team": "A"},
		{"seat": "s1", "side": "b1", "team": "B"},
		{"seat": "s2", "side": "a2", "team": "A"},
		{"seat": "s3", "side": "b2", "team": "B"},
	],
	# In co-op both humans are on team A, unlike 2v2 PvP where s1 is b1. The server's AI on b1 / b2 takes no invite.
	"coop_pve": [
		{"seat": "s0", "side": "a1", "team": "A"},
		{"seat": "s1", "side": "a2", "team": "A"},
	],
}
const PRE_GAME_STATES: Array[String] = ["waiting_for_guest", "both_joined", "planning", "ready", "countdown"]
# WebSocket close codes.
const CLOSE_NORMAL := 1000
const CLOSE_POLICY := 1008
const CLOSE_REPLACED := 4000


var room_id: String = ""
var mode: String = "1v1"
var state: String = "created"
var config: Dictionary = {}
var log = null
var runner = null
var seat_order: Array[String] = []
var seats: Dictionary = {}  # seat name -> Seat
var invite_digest: PackedByteArray = PackedByteArray()
var countdown_left: float = 0.0
var paused: bool = false
var pause_seat: String = ""
var grace_left: float = 0.0
var result: Dictionary = {}
var state_since: float = 0.0
var last_activity: float = 0.0
var closed_at: float = 0.0
var close_reason: String = ""
var creator_ip: String = ""
var draining: bool = false
var drain_close_at: float = -1.0  # when a finished room closes while draining, after showing the result
var _snap_acc: float = 0.0
var _now: float = 0.0  # latest clock seen, for grace_left in RoomState
var match_seq: int = 0  # +1 for every battle or rematch that starts; sent in start and RoomState
# ---- coop_pve
var difficulty: String = ""  # easy / normal / hard, chosen by the host and changeable before the start
var catalog = null  # server/coop_catalog.gd: checks difficulty and teams, draws opponents
var results_store = null  # server/coop_results.gd: persists claimable results; null = only sent over WebSocket
# AI pseudo-seats [{side, team, roster, profile, seat_bonus}]; roster [] and profile "" until the opponents are drawn.
var bots: Array = []
var encounter: Dictionary = {}  # opponents of this battle from catalog.pick_encounter, or {}
var last_template_id: String = ""  # template of the last battle that started; avoided by the next draw
var next_opponents: Array[Dictionary] = []  # candidates offered after a battle; kept across reconnects so that they cannot be rerolled
var selected_next_opponent := ""
var _pending_encounter: Dictionary = {}  # opponents fixed during planning; kept if the countdown is cancelled
var battle_id: String = ""  # 16 bytes as hex; identifies the battle in coop_result and for idempotent settlement
var _claims: Dictionary = {}  # seat -> {digest: PackedByteArray, token: String (memory only, for reconnects), side}
var _coop_results: Dictionary = {}  # seat -> coop_result of this battle, sent again on reconnect
var planning_left: float = 0.0
var planning_deadline: float = 0.0
var coop_runners: Dictionary = {}        # seat -> independent 1v1 BattleRunner
var coop_active: Array[String] = []
var coop_outcomes: Dictionary = {}       # seat -> win / lose / draw
var coop_round: int = 0                 # 1 = two lanes; 2 = survivor versus other AI
var coop_survivor: String = ""
var coop_forfeits: Dictionary = {}       # seat -> left / disconnected, retained until shared result
var lanes: Dictionary = {}  # seat -> LaneSync of its own duel; in the decider only the survivor has one
var intro_left: float = 0.0  # co-op opening screen: no duel advances or accepts plays meanwhile; also frozen while paused
var _coop_sim_factory: Callable


func _init(p_room_id: String, p_config: Dictionary, p_log, sim_factory: Callable, now: float, p_mode: String = "1v1") -> void:
	room_id = p_room_id
	config = p_config
	log = p_log
	mode = p_mode if MODES.has(p_mode) else "1v1"
	runner = BattleRunner.new(sim_factory)
	_coop_sim_factory = sim_factory
	var layout: Array = SEAT_LAYOUT[mode]
	for entry in layout:
		var e: Dictionary = entry
		var seat_name := str(e["seat"])
		seat_order.append(seat_name)
		seats[seat_name] = Seat.new(seat_name, str(e["side"]), str(e["team"]))
	state_since = now
	last_activity = now


# Capacity weight. Co-op runs two 1v1 battles at once and is counted like a 2v2.
func weight() -> int:
	return weight_for(mode, config)


static func weight_for(p_mode: String, p_config: Dictionary) -> int:
	if p_mode == "2v2" or p_mode == COOP:
		return maxi(1, int(p_config.get("room_weight_2v2", 3)))
	return 1


func is_coop() -> bool:
	return mode == COOP


func setup_coop(p_difficulty: String, host_team: Array) -> void:
	CoopMatch.setup_coop(self, p_difficulty, host_team)


func public_encounter() -> Variant:
	return CoopMatch.public_encounter(self)


# ---------------------------------------------------------------- credentials and joining

# Creates the host's session token, resume ticket and invite token. Returned once; only digests stay in memory.
func open_for_host(now: float) -> Dictionary:
	var host: Seat = seats[HOST_SEAT]
	var session_token := Secure.random_hex(32)
	var invite_token := Secure.random_hex(32)
	host.token_digest = Secure.sha256(session_token)
	host.joined = true
	host.joined_at = now
	host.offline_since = now
	var ticket := _issue_ticket(host, now)
	invite_digest = Secure.sha256(invite_token)
	_set_state("waiting_for_guest", now, "created")
	return {"seat": HOST_SEAT, "session_token": session_token, "invite_token": invite_token, "resume_ticket": ticket}


# Whether the invite can take a seat: "ok" | "full" | "closed".
func join_status() -> String:
	if state == "closed":
		return "closed"
	if state == "waiting_for_guest" and next_free_seat() != "":
		return "ok"
	return "full"


# First free seat in joining order, or "".
func next_free_seat() -> String:
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			return n
	return ""


func invite_matches(invite_token: String) -> bool:
	return Secure.token_matches(invite_token, invite_digest)


# Takes the next free seat and returns {seat, session_token, resume_ticket}. For coop_pve, team holds 3 validated family ids.
func join_next(now: float, team: Array = []) -> Dictionary:
	var seat_name := next_free_seat()
	var seat: Seat = seats[seat_name]
	seat.reset_session()
	if is_coop():
		seat.roster = team.duplicate()
	elif not team.is_empty():
		seat.roster = team.duplicate()
	var session_token := Secure.random_hex(32)
	seat.token_digest = Secure.sha256(session_token)
	seat.joined = true
	seat.joined_at = now
	seat.offline_since = now
	var ticket := _issue_ticket(seat, now)
	last_activity = now
	_log_info("seat_joined", {"seat": seat_name})
	if _all_joined():
		_set_state("both_joined", now, "all_joined")
	_broadcast_room()
	return {"seat": seat_name, "session_token": session_token, "resume_ticket": ticket}


func _issue_ticket(seat: Seat, now: float) -> String:
	var ticket := Secure.random_hex(32)
	seat.ticket_digest = Secure.sha256(ticket)
	seat.ticket_anchor = now
	return ticket


# Seat for a session token, or "". Constant-time comparison against every seat.
func seat_for_token(session_token: String) -> String:
	var found := ""
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		if Secure.token_matches(session_token, seat.token_digest) and found == "":
			found = seat_name
	return found


# Seat for a resume ticket digest, or "". Constant-time comparison.
func seat_for_ticket_digest(digest: PackedByteArray) -> String:
	var found := ""
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		if not seat.ticket_digest.is_empty() and Secure.digest_equals(digest, seat.ticket_digest) and found == "":
			found = seat_name
	return found


# A ticket is valid while its seat is online, and offline for resume_ticket_ttl after the later of issue / use and disconnect.
func ticket_alive(seat_name: String, now: float) -> bool:
	var seat: Seat = seats[seat_name]
	if seat.ticket_digest.is_empty() or not seat.joined or state == "closed":
		return false
	if seat.connected:
		return true
	return now - seat.ticket_anchor <= float(config.get("resume_ticket_ttl", 900.0))


func revoke_ticket(seat_name: String) -> void:
	var seat: Seat = seats[seat_name]
	seat.ticket_digest = PackedByteArray()


# Digests (hex) of all valid tickets, for RoomManager's index.
func ticket_digests_hex() -> Array[String]:
	var out: Array[String] = []
	if state == "closed":
		return out
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.ticket_digest.is_empty():
			out.append(s.ticket_digest.hex_encode())
	return out


# After /resume: replaces the session token and the single-use ticket. The old token stops working at once, and its connection is
# closed with 4000, on which the client stops instead of reconnecting. Returns {session_token, resume_ticket}.
func resume_seat(seat_name: String, now: float) -> Dictionary:
	var seat: Seat = seats[seat_name]
	var session_token := Secure.random_hex(32)
	seat.token_digest = Secure.sha256(session_token)
	var ticket := _issue_ticket(seat, now)
	# Do not refresh last_activity / offline_since; only a hello counts as activity. Otherwise calling /resume without ever
	# connecting would keep the seat and room alive forever (seat_connect_timeout / room_idle_timeout).
	_log_info("seat_resumed", {"seat": seat_name, "state": state, "had_conn": seat.conn != null})
	var old = seat.conn
	if old != null:
		seat.conn = null
		old.close_with(CLOSE_REPLACED, "replaced")
		# An online seat replaced through /resume is no real disconnect: no pause and no pauses_used, or /resume could pause without
		# limit. The grace period runs as usual.
		seat.no_pause = true
		_seat_offline(seat, now, "replaced_by_resume")
	return {"session_token": session_token, "resume_ticket": ticket}


func is_closed() -> bool:
	return state == "closed"


# Response body of create / join / resume. coop_pve adds difficulty and this seat's roster (the `team` array of the request);
# `team` in the response is the team letter A / B as in the other modes.
func seat_info(seat_name: String) -> Dictionary:
	var s: Seat = seats[seat_name]
	var d := {"room_id": room_id, "mode": mode, "seat": seat_name, "side": s.side, "team": s.team}
	if is_coop():
		d["difficulty"] = difficulty
		d["roster"] = s.roster.duplicate()
	elif not s.roster.is_empty():
		d["roster"] = s.roster.duplicate()
	return d


# ---------------------------------------------------------------- RoomState

func room_state() -> Dictionary:
	var seat_states := {}
	var rematch := {}
	for seat_name in seat_order:
		var seat: Seat = seats[seat_name]
		var st: Dictionary = seat.to_state(_now)
		if is_coop() or not seat.roster.is_empty():
			st["roster"] = seat.roster.duplicate()
		seat_states[seat_name] = st
		rematch[seat_name] = seat.rematch
	# AI pseudo-seats need no invite, do not vote, and always count as joined, online and ready. Their roster is [] and profile ""
	# until the opponents are drawn.
	for b in bots:
		var bot: Dictionary = b
		seat_states[str(bot["side"])] = {
			"joined": true, "connected": true, "ready": true, "side": bot["side"], "team": bot["team"],
			"is_host": false, "pauses_used": 0, "grace_left": 0.0, "bot": true,
			"roster": (bot["roster"] as Array).duplicate(), "profile": str(bot["profile"]),
		}
	var d := {
		"room_id": room_id,
		"mode": mode,
		"state": state,
		"protocol_version": int(config.get("protocol_version", 6)),
		"difficulty": difficulty,
		"encounter": public_encounter(),
		"match_seq": match_seq,
		"seats": seat_states,
		"paused": paused,
		"pause_seat": pause_seat,
		"grace_left": snappedf(maxf(0.0, grace_left), 0.01) if paused else 0.0,
		"result": result.duplicate(true),
		"rematch": rematch,
		"next_opponents": CoopMatch.public_next_opponents(self) if is_coop() and state == "finished" else [],
		"selected_next_opponent": selected_next_opponent if is_coop() and state == "finished" else "",
		"draining": draining,
	}
	if state == "countdown":
		d["countdown_left"] = snappedf(maxf(0.0, countdown_left), 0.01)
	if state == "planning":
		d["planning_left"] = snappedf(maxf(0.0, planning_left), 0.01)
	if is_coop():
		d["coop_round"] = coop_round
		d["coop_outcomes"] = coop_outcomes.duplicate()
		d["coop_survivor"] = coop_survivor
	if state == "closed":
		d["close_reason"] = close_reason
	return d


# ---------------------------------------------------------------- connections

# Attaches a connection after hello: sends welcome; during a battle also start and a full snapshot, and resumes a pause caused by
# this seat.
func attach(seat_name: String, conn, now: float, caps: Array = []) -> void:
	var seat: Seat = seats[seat_name]
	_now = now
	var old = seat.conn
	seat.conn = conn
	seat.caps = [LANE_CAP] if caps.has(LANE_CAP) else []
	seat.connected = true
	seat.ever_connected = true
	seat.grace_deadline = -1.0
	seat.no_pause = false
	last_activity = now
	if old != null and old != conn:
		# A new connection with the same credentials (reload, second tab) replaces the old one, whose closing then has no effect.
		old.close_with(CLOSE_REPLACED, "replaced")
	_log_info("seat_connected", {"seat": seat_name, "replaced": old != null and old != conn})
	# Resume before sending welcome, so that its RoomState is current.
	var resumed := false
	if state == "playing" and paused and pause_seat == seat_name:
		_resume_state(now)
		resumed = true
	conn.send({
		"t": "welcome", "seat": seat_name, "side": seat.side, "team": seat.team, "mode": mode,
		"room": room_state(), "last_seq": seat.last_seq,
	})
	if is_coop() and state == "both_joined" and _all_connected() and encounter.is_empty():
		CoopMatch.start_planning(self, now)
	if is_coop() and state == "playing" and not coop_runners.is_empty():
		# A reconnected client has no trustworthy local duel: the server advances this lane from now on.
		CoopLanes.lane_fallback(self, seat_name, "reconnect", false)
		_send_start(seat)
		_send_snapshot(seat)
	elif state == "playing" and runner.has_sim():
		_send_start(seat)
		_send_snapshot(seat)
	elif state == "finished" and runner.has_sim():
		_send_snapshot(seat)
	if state == "finished" and _coop_results.has(seat_name):
		CoopMatch.send_coop_result(self, seat_name)
	if resumed:
		_announce_resumed(now)
	elif state == "playing" and paused:
		conn.send({"t": "paused", "seat": pause_seat, "grace_left": snappedf(maxf(0.0, grace_left), 0.01)})
	_broadcast_room()


# The connection closed without leave.
func on_conn_closed(conn, now: float) -> void:
	var seat_name := ""
	for n in seat_order:
		var s: Seat = seats[n]
		if s.conn == conn:
			seat_name = n
	if seat_name == "":
		return
	var seat: Seat = seats[seat_name]
	seat.conn = null
	_seat_offline(seat, now, "disconnect")


# The seat went offline (disconnect, or replaced through /resume).
func _seat_offline(seat: Seat, now: float, why: String) -> void:
	_now = now
	seat.connected = false
	seat.offline_since = now
	# The ticket's lifetime starts at the disconnect; it does not expire while online.
	seat.ticket_anchor = maxf(seat.ticket_anchor, now)
	_log_info("seat_disconnected", {"seat": seat.name, "state": state, "why": why})
	if state in PRE_GAME_STATES:
		# An offline seat cannot stay ready, and cancels a countdown. tick() frees it after seat_connect_timeout.
		seat.is_ready = false
		if state == "countdown" or state == "ready":
			_cancel_countdown(now, "disconnect")
	elif state == "playing":
		seat.grace_deadline = now + float(config.get("reconnect_grace", 30.0)) if not is_coop() or coop_active.has(seat.name) else -1.0
		if seat.grace_deadline >= 0.0:
			_maybe_pause(seat, now)
	elif state == "finished":
		# An offline seat loses its ready state and rematch vote and has to vote again.
		seat.is_ready = false
		seat.rematch = false
	_broadcast_room()


# A disconnect pauses the whole room, up to a limit per seat. Beyond it there is no pause, but the grace period still runs and the
# team loses when it ends.
func _maybe_pause(seat: Seat, now: float) -> void:
	if paused:
		return  # Already paused for another seat; this one gets its turn when that seat is back.
	if seat.no_pause:
		return
	var max_pauses := int(config.get("max_pauses_per_seat", 3))
	if seat.pauses_used >= max_pauses:
		_log_info("pause_skipped", {"seat": seat.name, "pauses_used": seat.pauses_used})
		return
	seat.pauses_used += 1
	paused = true
	pause_seat = seat.name
	grace_left = maxf(0.0, seat.grace_deadline - now)
	last_activity = now
	_log_info("battle_paused", {"seat": seat.name, "pauses_used": seat.pauses_used, "grace": snappedf(grace_left, 0.01)})
	for n in seat_order:
		if n != seat.name:
			_send(n, {"t": "paused", "seat": seat.name, "grace_left": snappedf(grace_left, 0.01)})


func _resume_state(now: float) -> void:
	_log_info("battle_resumed", {"seat": pause_seat})
	paused = false
	pause_seat = ""
	grace_left = 0.0
	last_activity = now


func _announce_resumed(now: float) -> void:
	for n in seat_order:
		_send(n, {"t": "resumed"})
	# If another seat is offline, pause for it next, within its limit.
	for n in seat_order:
		var s: Seat = seats[n]
		if s.joined and not s.connected and s.grace_deadline >= 0.0:
			_maybe_pause(s, now)
			if paused:
				return


# ---------------------------------------------------------------- messages

# One message from an authenticated connection. ws_server has already applied admit_message and checked field types with
# WsSchema; wrong types go to handle_bad_message instead.
func handle_message(seat_name: String, msg: Dictionary, now: float) -> void:
	var seat: Seat = seats[seat_name]
	if state == "closed":
		_send(seat_name, {"t": "error", "code": "room_closed", "reason": close_reason, "message": "Room is closed."})
		if seat.conn != null:
			seat.conn.close_with(CLOSE_NORMAL, "room_closed")
		return
	var t := str(msg.get("t", ""))
	match t:
		"ping":
			var ts: Variant = msg.get("ts", null)
			if not (ts is float or ts is int or ts is String):
				ts = null
			_send(seat_name, {"t": "pong", "ts": ts})
			return
		"ready", "play_card", "rematch", "leave", "set_difficulty", "set_team", "select_opponent", "team_ping", "support":
			pass
		"lane":
			CoopLanes.on_lane_progress(self, seat, msg)
			return
		"hello":
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Already authenticated."})
			return
		_:
			_send(seat_name, {"t": "error", "code": "bad_message", "message": "Unknown message type."})
			return
	var seq := WsSchema.parse_seq(msg.get("seq", null))
	if seq < 1:
		_send(seat_name, {"t": "error", "code": "bad_message", "message": "Missing or invalid seq."})
		return
	if seq <= seat.last_seq:
		_replay_ack(seat, seq)
		return
	seat.last_seq = seq
	match t:
		"ready":
			_on_ready(seat, seq, msg, now)
		"play_card":
			_on_play_card(seat, seq, msg, now)
		"rematch":
			_on_rematch(seat, seq, now)
		"select_opponent":
			CoopMatch.on_select_opponent(self, seat, seq, msg, now)
		"team_ping":
			_on_team_ping(seat, seq, msg, now)
		"support":
			CoopLanes.on_support(self, seat, seq, msg, now)
		"set_difficulty":
			CoopMatch.on_set_difficulty(self, seat, seq, msg, now)
		"set_team":
			CoopMatch.on_set_team(self, seat, seq, msg, now)
		"leave":
			_commit_ack(seat, seq, true, "")
			leave(seat_name, now, "ws")


# Replay: executes nothing and sends the stored ack again, or stale_seq if it is no longer stored.
func _replay_ack(seat: Seat, seq: int) -> void:
	var ls: CoopLanes.LaneSync = lanes.get(seat.name)
	if ls != null and ls.queued_seqs.has(seq):
		return  # a queued play of a local lane gets its only ack when it takes effect
	if seat.acks.has(seq):
		var cached: Dictionary = seat.acks[seq]
		_send(seat.name, cached.duplicate(true))
	else:
		_send(seat.name, {"t": "ack", "seq": seq, "ok": false, "reason": "stale_seq"})


# A bad message on an authenticated connection (unparsable, not an object or wrong types), already counted by the limits. For an
# intent with a valid seq (ready / play_card / rematch / leave): resend the stored ack if the seq was handled, otherwise use
# up the seq and answer ack{ok: false, reason: "bad_message"}, so every seq gets exactly one ack. Anything else: an error.
func handle_bad_message(seat_name: String, msg: Variant, message: String, now: float) -> void:
	var seat: Seat = seats[seat_name]
	if state == "closed":
		handle_message(seat_name, {}, now)
		return
	if msg is Dictionary:
		var d: Dictionary = msg
		var t: Variant = d.get("t", null)
		var seq := WsSchema.parse_seq(d.get("seq", null))
		if t is String and WsSchema.INTENTS.has(str(t)) and seq >= 1:
			if seq <= seat.last_seq:
				_replay_ack(seat, seq)
				return
			seat.last_seq = seq
			_commit_ack(seat, seq, false, "bad_message")
			return
	_send(seat_name, {"t": "error", "code": "bad_message", "message": message})


# Called by ws_server before decoding every complete message, even broken ones. false = drop it.
func admit_message(seat_name: String, now: float) -> bool:
	return _rate_ok(seats[seat_name], now)


# At most max_messages_per_second per seat. Excess messages are dropped with one rate_limited per window: they are not executed, get
# no ack and use no seq (only seq > last_seq is required).
func _rate_ok(seat: Seat, now: float) -> bool:
	var limit := int(config.get("max_messages_per_second", 20))
	if seat.rate_window_start < 0.0 or now - seat.rate_window_start >= 1.0:
		seat.rate_window_start = now
		seat.rate_count = 0
		seat.rate_notified = false
	seat.rate_count += 1
	if seat.rate_count <= limit:
		return true
	if seat.rate_count > limit * RATE_HARD_FACTOR and seat.conn != null:
		_log_warn("rate_limit_disconnect", {"seat": seat.name, "count": seat.rate_count})
		seat.conn.close_with(CLOSE_POLICY, "rate_limited")
		return false
	if not seat.rate_notified:
		seat.rate_notified = true
		_log_warn("rate_limited", {"seat": seat.name})
		_send(seat.name, {"t": "error", "code": "rate_limited", "message": "Too many messages."})
	return false


func _commit_ack(seat: Seat, seq: int, ok: bool, reason: String) -> void:
	var ack := {"t": "ack", "seq": seq, "ok": ok, "reason": reason}
	seat.acks[seq] = ack
	seat.ack_order.append(seq)
	while seat.ack_order.size() > ACK_CACHE_SIZE:
		var old: int = seat.ack_order.pop_front()
		seat.acks.erase(old)
	_send(seat.name, ack.duplicate(true))


func _on_ready(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	var v: Variant = msg.get("ready", null)
	if not v is bool:
		_commit_ack(seat, seq, false, "bad_message")
		return
	if is_coop() and state == "both_joined" and encounter.is_empty() and _all_connected():
		CoopMatch.start_planning(self, now)
	var want: bool = v
	# Co-op has no entry requirement; `eligible` from older clients is ignored. Players may get ready while seats are free; the
	# countdown needs every seat taken, online and ready.
	if state != "waiting_for_guest" and state != "both_joined" and state != "planning" and state != "countdown":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if is_coop() and state != "planning" and state != "countdown":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	if seat.is_ready == want:
		return
	seat.is_ready = want
	_log_info("seat_ready", {"seat": seat.name, "ready": want})
	if state == "countdown" and not _all_ready():
		_cancel_countdown(now, "unready")
	elif (state == "both_joined" or state == "planning") and _all_ready():
		_set_state("ready", now, "all_ready")
		_start_countdown(now)
		return
	_broadcast_room()


# Every seat is taken, online and ready.
func _all_ready() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.joined and s.connected and s.is_ready):
			return false
	return true


func _all_joined() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			return false
	return true


func _all_connected() -> bool:
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.joined and s.connected):
			return false
	return true


func _on_play_card(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if state != "playing":
		_commit_ack(seat, seq, false, "not_playing")
		return
	# A play from a local lane names its tick. Queue it even during a pause or the intro, since the client may have played it before
	# learning about the pause.
	var local_lane := CoopLanes.lane_is_local(self, seat.name) and msg.has("tick")
	if paused and not local_lane:
		_commit_ack(seat, seq, false, "paused")
		return
	if intro_left > 0.0 and not local_lane:
		_commit_ack(seat, seq, false, "not_playing")
		return
	var card_v: Variant = msg.get("card_id", null)
	if not card_v is String or str(card_v).is_empty() or str(card_v).length() > 64:
		_commit_ack(seat, seq, false, "card_not_in_hand")
		return
	var target := _sanitize_target(msg.get("target", {}))
	if target.has("__invalid"):
		_commit_ack(seat, seq, false, "invalid_target")
		return
	last_activity = now
	# The side comes from the authenticated seat, never from the message.
	if is_coop() and (not coop_active.has(seat.name) or (coop_round == 2 and seat.name != coop_survivor)):
		_commit_ack(seat, seq, false, "spectating")
		return
	# A lane play must carry this battle's match_seq, whether or not the lane has fallen back; late plays of the last battle are
	# refused.
	if is_coop() and msg.has("tick") and (not msg.has("match_seq") or int(msg["match_seq"]) != match_seq):
		_commit_ack(seat, seq, false, "not_playing")
		return
	if CoopLanes.lane_is_local(self, seat.name):
		CoopLanes.queue_lane_input(self, seat, seq, str(card_v), target, msg.get("tick", null))
		return
	var active_runner = _runner_for(seat.name) if is_coop() else runner
	var r: Dictionary = active_runner.try_play("player" if is_coop() else seat.side, str(card_v), target)
	_commit_ack(seat, seq, bool(r["ok"]), str(r["reason"]))
	_flush_events()
	_check_battle_over(now)


# Keeps only unit_id (String) and point (finite Vector2); a wrong type makes the target invalid.
static func _sanitize_target(v: Variant) -> Dictionary:
	if v == null:
		return {}
	if not v is Dictionary:
		return {"__invalid": true}
	var d: Dictionary = v
	var out := {}
	if d.has("unit_id"):
		var u: Variant = d["unit_id"]
		if not u is String or str(u).length() > 64:
			return {"__invalid": true}
		out["unit_id"] = str(u)
	if d.has("point"):
		var p: Variant = d["point"]
		if not p is Vector2:
			return {"__invalid": true}
		var pv: Vector2 = p
		if not pv.is_finite():
			return {"__invalid": true}
		out["point"] = pv
	return out


# A rematch needs every seat online and in favour, and is not possible while draining.
func _on_rematch(seat: Seat, seq: int, now: float) -> void:
	if state != "finished":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if draining:
		_commit_ack(seat, seq, false, "server_draining")
		return
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined:
			_commit_ack(seat, seq, false, "opponent_left")
			return
	_commit_ack(seat, seq, true, "")
	last_activity = now
	seat.rematch = true
	_log_info("rematch_requested", {"seat": seat.name})
	var all_in := true
	for n in seat_order:
		var s: Seat = seats[n]
		if not (s.rematch and s.connected):
			all_in = false
	if all_in:
		if is_coop():
			CoopMatch.start_planning(self, now)
		else:
			_start_countdown(now)
		return
	_broadcast_room()


func _on_team_ping(seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if state != "playing" or mode == "1v1":
		_commit_ack(seat, seq, false, "invalid_state")
		return
	if now - seat.last_team_ping_at < 4.0:
		_commit_ack(seat, seq, false, "cooldown")
		return
	seat.last_team_ping_at = now
	_commit_ack(seat, seq, true, "")
	for n in seat_order:
		var teammate: Seat = seats[n]
		if teammate.team == seat.team and teammate.name != seat.name:
			_send(n, {"t": "team_ping", "seat": seat.name, "kind": str(msg.get("kind", ""))})


# Leaves on purpose (WebSocket or HTTP): credentials and ticket become invalid, and in battle the team forfeits at once.
func leave(seat_name: String, now: float, via: String) -> void:
	var seat: Seat = seats[seat_name]
	if not seat.joined or state == "closed":
		return
	_log_info("seat_left", {"seat": seat_name, "state": state, "via": via})
	var conn = seat.conn
	var team := seat.team
	match state:
		"waiting_for_guest", "both_joined", "planning", "ready", "countdown":
			# planning is also before the battle: free the seat now instead of waiting for a timeout.
			seat.reset_session()
			_close_conn(conn, CLOSE_NORMAL, "left")
			if seat.is_host:
				close(now, "host_left")
				return
			# The same invite can fill this seat again, and the others have to get ready for the new line-up.
			_vacate_pre_game(now, "seat_left")
			_broadcast_room()
			return
		"playing":
			seat.reset_session()
			_close_conn(conn, CLOSE_NORMAL, "left")
			_forfeit(team, seat_name, now, "left")
			return
		"finished":
			seat.reset_session()
	_close_conn(conn, CLOSE_NORMAL, "left")
	var any_joined := false
	for n in seat_order:
		var s: Seat = seats[n]
		any_joined = any_joined or s.joined
	if state == "finished" and not any_joined:
		close(now, "all_left")
		return
	_broadcast_room()


# A seat became free before the battle: clear ready states and the countdown and return to waiting_for_guest.
func _vacate_pre_game(now: float, reason: String) -> void:
	for n in seat_order:
		var s: Seat = seats[n]
		s.is_ready = false
	runner.discard()
	coop_runners.clear()
	_pending_encounter = {}
	if is_coop():
		CoopMatch.clear_bots(self)
	planning_left = 0.0
	planning_deadline = 0.0
	countdown_left = 0.0
	_set_state("waiting_for_guest", now, reason)


func _close_conn(conn, code: int, reason: String) -> void:
	if conn != null:
		conn.close_with(code, reason)


# ---------------------------------------------------------------- draining

# Draining starts: rooms before a battle close (server_update), finished ones close after showing the result, and running battles
# continue to the end.
func on_drain(now: float) -> void:
	if state == "closed":
		return
	draining = true
	if state in PRE_GAME_STATES:
		close(now, "server_update")
		return
	if state == "finished":
		drain_close_at = now + float(config.get("drain_result_linger", 30.0))
	_broadcast_room()


func on_undrain(_t: float) -> void:
	if state == "closed":
		return
	draining = false
	drain_close_at = -1.0
	_broadcast_room()


func is_active_match() -> bool:
	return state == "playing" or state == "countdown"


# ---------------------------------------------------------------- battle flow

func _start_countdown(now: float) -> void:
	if is_coop():
		if not CoopMatch.encounter_ok(_pending_encounter):
			CoopMatch.encounter_failed(self, now)
			return
	else:
		var draw_seeds := {}
		for n in seat_order:
			var s: Seat = seats[n]
			draw_seeds[s.side] = Secure.random_seed()
		runner.prepare(Secure.random_seed(), draw_seeds, _build_match())
	result = {}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	for n in seat_order:
		var s: Seat = seats[n]
		s.rematch = false
		s.pauses_used = 0
		s.is_ready = true
		s.grace_deadline = -1.0
	countdown_left = float(config.get("countdown_seconds", 3.0))
	_set_state("countdown", now, "start")
	_broadcast_room()


# Match parameter for PvP. Co-op builds two separate 1v1 battles in _prepare_coop_runner.
func _build_match() -> Dictionary:
	if mode == "1v1" and (seats["s0"] as Seat).roster.is_empty() and (seats["s1"] as Seat).roster.is_empty():
		return {}
	var list: Array = []
	for n in seat_order:
		var s: Seat = seats[n]
		var entry := {"side": s.side, "team": s.team}
		if not s.roster.is_empty():
			entry["roster"] = s.roster.duplicate()
		list.append(entry)
	return {"mode": mode, "seats": list}


func _cancel_countdown(now: float, reason: String) -> void:
	runner.discard()
	countdown_left = 0.0
	if is_coop() and not _pending_encounter.is_empty():
		planning_left = maxf(10.0, planning_left)
		planning_deadline = now + planning_left
		_set_state("planning", now, reason)
	else:
		_pending_encounter = {}
		_set_state("both_joined", now, reason)


func _begin_battle(now: float) -> void:
	match_seq += 1
	_coop_results = {}
	_claims = {}
	if is_coop():
		last_template_id = str(encounter.get("template_id", ""))
		CoopMatch.issue_claims(self)
		coop_round = 1
		coop_outcomes.clear()
		coop_forfeits.clear()
		coop_survivor = ""
		coop_active = seat_order.duplicate()
		CoopLanes.retire_lanes(self)
		for n in seat_order:
			_prepare_coop_runner(n, 0 if n == "s0" else 1)
		_pending_encounter = {}
		intro_left = CoopMatch.coop_intro_seconds(self)
	_set_state("playing", now, "countdown_done")
	_snap_acc = 0.0
	var main_runner = _runner_for("s0") if is_coop() else runner
	var fields := {"mode": mode, "tick_rate": main_runner.tick_rate(), "config_version": main_runner.config_version(), "config_hash": main_runner.config_hash(), "match_seq": match_seq}
	if is_coop():
		fields["battle_id"] = battle_id
		fields["difficulty"] = match_difficulty()
		fields["template_id"] = last_template_id
	_log_info("battle_started", fields)
	_broadcast_room()
	for n in seat_order:
		var s: Seat = seats[n]
		if s.connected:
			_send_start(s)
			if not CoopLanes.lane_is_local(self, n):
				_send_snapshot(s)
	_flush_events()


func _prepare_coop_runner(seat_name: String, bot_index: int, guests: Array = []) -> void:
	CoopLanes.prepare_coop_runner(self, seat_name, bot_index, guests)


# ---------------------------------------------------------------- local co-op lanes

func _runner_for(seat_name: String):
	if not is_coop():
		return runner
	var viewed := coop_survivor if coop_round == 2 else seat_name
	return coop_runners.get(viewed, runner)


func match_difficulty() -> String:
	return CoopMatch.match_difficulty(self)


# Forfeit: loser_team loses (why = "disconnected" after the grace period, "left" on purpose).
func _forfeit(loser_team: String, loser_seat: String, now: float, why: String = "disconnected") -> void:
	if is_coop():
		if not coop_active.has(loser_seat):
			(seats[loser_seat] as Seat).grace_deadline = -1.0
			return
		coop_forfeits[loser_seat] = why
		paused = false
		pause_seat = ""
		grace_left = 0.0
		if coop_round == 2 and loser_seat == coop_survivor:
			result = {"winner_team": "B", "winner_side": "B", "reason": "forfeit", "forfeit_seat": loser_seat}
			_finish(now, loser_seat, why)
			return
		coop_outcomes[loser_seat] = "lose"
		coop_active.erase(loser_seat)
		CoopLanes.drop_lane_inputs(self, loser_seat)
		_check_coop_round(now, loser_seat, why)
		return
	var winner_team := "B" if loser_team == "A" else "A"
	result = {"winner_team": winner_team, "winner_side": _winner_side_for_team(winner_team), "reason": "forfeit", "forfeit_seat": loser_seat}
	paused = false
	pause_seat = ""
	grace_left = 0.0
	_finish(now, loser_seat, why)


# Compatibility field winner_side: the winner's side in 1v1, winner_team in 2v2 (same as the core's winner).
func _winner_side_for_team(team: String) -> String:
	if mode != "1v1" or team == "draw":
		return team
	for n in seat_order:
		var s: Seat = seats[n]
		if s.team == team:
			return s.side
	return ""


func _check_battle_over(now: float) -> void:
	if is_coop():
		for n in coop_active.duplicate():
			var lane = coop_runners.get(n)
			if lane == null or not lane.is_over():
				continue
			_send_snapshot(seats[n])
			if coop_round == 2:
				result = {"winner_team": "A" if lane.winner_team() == "A" else "B", "winner_side": lane.winner(), "reason": lane.end_reason()}
				_finish(now)
				return
			coop_outcomes[n] = "win" if lane.winner_team() == "A" else "lose"
			coop_active.erase(n)
			CoopLanes.drop_lane_inputs(self, n)
			_broadcast_room()
		_check_coop_round(now)
		return
	if state != "playing" or not runner.is_over():
		return
	var w: String = runner.winner()
	var wt: String = runner.winner_team()
	result = {"winner_team": wt, "winner_side": w, "reason": runner.end_reason()}
	for n in seat_order:
		var s: Seat = seats[n]
		if s.connected:
			_send_snapshot(s)
	_finish(now)


func _check_coop_round(now: float, forfeit_seat: String = "", forfeit_why: String = "") -> void:
	CoopMatch.check_coop_round(self, now, forfeit_seat, forfeit_why)


func _finish(now: float, forfeit_seat: String = "", forfeit_why: String = "") -> void:
	# coop_pve: each seat's reason depends on who is online right now, so decide it before the cleanup below.
	if is_coop():
		for n in lanes:
			CoopLanes.drop_lane_inputs(self, str(n))
		CoopMatch.record_coop_results(self, forfeit_seat, forfeit_why)
		CoopMatch.roll_next_opponents(self)
	for n in seat_order:
		var s: Seat = seats[n]
		s.rematch = false
		s.grace_deadline = -1.0
		if not s.connected:
			s.is_ready = false
	if draining:
		drain_close_at = now + float(config.get("drain_result_linger", 30.0))
	_set_state("finished", now, str(result.get("reason", "")))
	var final_runner = _runner_for("s0") if is_coop() else runner
	_log_info("battle_finished", {"winner_team": result.get("winner_team", ""), "reason": result.get("reason", ""), "tick": final_runner.tick(), "match_seq": match_seq, "battle_id": battle_id})
	_broadcast_room()
	for n in seat_order:
		if _coop_results.has(n):
			CoopMatch.send_coop_result(self, n)


func _team_of_seat(seat_name: String) -> String:
	if seats.has(seat_name):
		return (seats[seat_name] as Seat).team
	return ""


func close(now: float, reason: String) -> void:
	if state == "closed":
		return
	# A co-op battle is closed while running (e.g. shutdown): record `aborted`, so clients drop their claim. No reward.
	if is_coop() and state == "playing":
		result = {"winner_team": "none", "winner_side": "none", "reason": "aborted"}
		CoopMatch.record_coop_results(self, "", "")
		for n in seat_order:
			CoopMatch.send_coop_result(self, n)
	close_reason = reason
	closed_at = now
	paused = false
	pause_seat = ""
	grace_left = 0.0
	drain_close_at = -1.0
	runner.discard()
	coop_runners.clear()
	_set_state("closed", now, reason)
	for n in seat_order:
		var s: Seat = seats[n]
		# Resume tickets end with the room. Session tokens stay until removal, so that GET can still report `closed`.
		s.ticket_digest = PackedByteArray()
		if s.conn != null:
			s.conn.send({"t": "room", "room": room_state()})
			s.conn.send({"t": "error", "code": "room_closed", "reason": reason, "message": "Room is closed."})
			s.conn.close_with(CLOSE_NORMAL, "room_closed")
			s.conn = null
		s.connected = false
	# Nothing needs to be sent again: forget the plain claim tokens. Stored records only have digests.
	for n in _claims:
		(_claims[n] as Dictionary)["token"] = ""


# Every frame: countdown, battles, pauses and grace periods, freeing seats, idle timeout and closing while draining.
func tick(delta: float, now: float) -> void:
	_now = now
	var idle := float(config.get("room_idle_timeout", 600.0))
	match state:
		"planning":
			if _release_offline_seats(now):
				return
			if _all_connected():
				planning_left = maxf(0.0, planning_deadline - now)
				if planning_left <= 0.0:
					for n in seat_order:
						(seats[n] as Seat).is_ready = true
					_start_countdown(now)
			else:
				planning_deadline += delta
				if now - last_activity > idle:
					close(now, "idle_timeout")
		"countdown":
			countdown_left -= delta
			if countdown_left <= 0.0:
				countdown_left = 0.0
				# A seat is offline at the end of the countdown: cancel instead of pausing, and clear the offline seat's ready state.
				if not _all_connected():
					for n in seat_order:
						var s: Seat = seats[n]
						if not s.connected:
							s.is_ready = false
					_cancel_countdown(now, "seat_offline")
					_broadcast_room()
				else:
					_begin_battle(now)
		"playing":
			# A grace period ended, for the paused seat or one without pauses left: its team loses. With several, the earliest counts.
			var expired: Seat = null
			for n in seat_order:
				var s: Seat = seats[n]
				if s.joined and not s.connected and s.grace_deadline >= 0.0 and now >= s.grace_deadline:
					if expired == null or s.grace_deadline < expired.grace_deadline:
						expired = s
			if expired != null:
				_log_info("grace_expired", {"seat": expired.name, "team": expired.team})
				_forfeit(expired.team, expired.name, now, "disconnected")
				return
			if paused:
				var ps: Seat = seats[pause_seat]
				grace_left = maxf(0.0, ps.grace_deadline - now)
				return
			if intro_left > 0.0:
				intro_left = maxf(0.0, intro_left - delta)
				return
			if is_coop():
				for n in coop_active.duplicate():
					var ls: CoopLanes.LaneSync = lanes.get(n)
					if ls != null and ls.local:
						ls.clock += delta
						CoopLanes.run_local_lane(self, n)
					else:
						(coop_runners[n] as BattleRunner).advance(delta)
			else:
				runner.advance(delta)
			_flush_events()
			_check_battle_over(now)
			if state != "playing":
				return
			var hz := 8.0 if is_coop() else maxf(1.0, float(config.get("snapshot_hz", 15)))
			_snap_acc += delta
			if _snap_acc >= 1.0 / hz:
				_snap_acc = fmod(_snap_acc, 1.0 / hz)
				for n in seat_order:
					var s: Seat = seats[n]
					if s.connected and not CoopLanes.lane_is_local(self, n):
						_send_snapshot(s)
		"waiting_for_guest", "both_joined":
			if _release_offline_seats(now):
				return
			if now - last_activity > idle:
				close(now, "idle_timeout")
		"finished":
			if draining and drain_close_at >= 0.0 and now >= drain_close_at:
				close(now, "server_update")
			elif now - last_activity > idle:
				close(now, "idle_timeout")


# Seats offline for seat_connect_timeout before the battle, never connected or not back. The host's closes the room; another seat
# is freed, so the same invite can fill it again. Returns true if the room was closed.
func _release_offline_seats(now: float) -> bool:
	var timeout := float(config.get("seat_connect_timeout", 60.0))
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.joined or s.connected or now - s.offline_since <= timeout:
			continue
		if s.is_host:
			close(now, "host_never_connected" if not s.ever_connected else "host_left")
			return true
		_release_seat(s, now, "guest_never_connected" if not s.ever_connected else "seat_disconnected")
	return false


func _release_seat(seat: Seat, now: float, reason: String) -> void:
	_log_info("seat_released", {"seat": seat.name, "reason": reason})
	_close_conn(seat.conn, CLOSE_NORMAL, "seat_released")
	seat.reset_session()
	_vacate_pre_game(now, reason)
	_broadcast_room()


# ---------------------------------------------------------------- sending

func _flush_events() -> void:
	if is_coop():
		for lane_name in coop_active:
			var lane: BattleRunner = coop_runners[lane_name]
			var raw_lane: Array = lane.drain()
			if raw_lane.is_empty():
				continue
			for n in seat_order:
				if _runner_for(n) != lane or not (seats[n] as Seat).connected or CoopLanes.lane_is_local(self, n):
					continue
				var filtered_lane := BattleRunner.filter_events(raw_lane, "" if coop_round == 2 and n != coop_survivor else "player")
				for g in BattleRunner.group_by_tick(filtered_lane, lane.tick()):
					_send(n, {"t": "events", "tick": g["tick"], "events": g["events"]})
		return
	var raw: Array = runner.drain()
	if raw.is_empty():
		return
	for n in seat_order:
		var s: Seat = seats[n]
		if not s.connected:
			continue
		var filtered := BattleRunner.filter_events(raw, s.side)
		for g in BattleRunner.group_by_tick(filtered, runner.tick()):
			var group: Dictionary = g
			_send(n, {"t": "events", "tick": group["tick"], "events": group["events"]})


# start: match_seq in every mode; coop_pve adds battle_id, this seat's own claim_token, difficulty and encounter.
func _send_start(seat: Seat) -> void:
	var active_runner = _runner_for(seat.name)
	var msg := {"t": "start", "seed_hidden": true, "config_version": active_runner.config_version(), "tick_rate": active_runner.tick_rate(), "mode": mode, "match_seq": match_seq}
	var chash: String = active_runner.config_hash()
	if chash != "":
		msg["config_hash"] = chash
	if is_coop():
		msg["battle_mode"] = "1v1"
		msg["battle_side"] = "player"
		msg["coop_round"] = coop_round
		msg["spectating"] = coop_round == 2 and seat.name != coop_survivor
		msg["difficulty"] = match_difficulty()
		msg["encounter"] = public_encounter()
		msg["battle_id"] = battle_id
		msg["intro_left"] = snappedf(intro_left, 0.01)
		if CoopLanes.lane_is_local(self, seat.name):
			msg["lane"] = CoopLane.to_wire((lanes[seat.name] as CoopLanes.LaneSync).spec)
		var claim: Dictionary = _claims.get(seat.name, {})
		msg["claim_token"] = str(claim.get("token", ""))
	_send(seat.name, msg)


func _send_snapshot(seat: Seat) -> void:
	var active_runner = _runner_for(seat.name)
	var view_side := "" if is_coop() and coop_round == 2 and seat.name != coop_survivor else ("player" if is_coop() else seat.side)
	_send(seat.name, {"t": "snapshot", "tick": active_runner.tick(), "state": active_runner.snapshot_for(view_side)})


func _broadcast_room() -> void:
	var rs := room_state()
	for n in seat_order:
		_send(n, {"t": "room", "room": rs})


func _send(seat_name: String, msg: Dictionary) -> void:
	var seat: Seat = seats[seat_name]
	if seat.conn != null:
		seat.conn.send(msg)


func _set_state(new_state: String, now: float, reason: String) -> void:
	if new_state == state:
		return
	_log_info("room_state", {"from": state, "to": new_state, "reason": reason})
	state = new_state
	state_since = now
	last_activity = now


func _log_info(event: String, fields: Dictionary) -> void:
	if log != null:
		log.info(event, room_id, fields)


func _log_warn(event: String, fields: Dictionary) -> void:
	if log != null:
		log.warn(event, room_id, fields)
