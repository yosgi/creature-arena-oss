extends RefCounted

# WebSocket client for battles (see docs/net_protocol.md). Independent of the scene tree: the owner calls update(delta),
# which also drives the clock, and the transport can be replaced.
#
# Intents and acks
#   Every intent carries a seq that starts at 1, only grows and gets exactly one ack.
#   ready, rematch and leave are idempotent: they are sent again with the same seq after a timeout, and the server answers a
#   repeated seq from its cache.
#   play_card expires instead, after play_card_timeout or on a rate_limited error: a late play would act on an old situation.
#   It is reported as ack_received(seq, false, "timeout", "play_card"), and a late ack for it is swallowed.
#
# Reconnecting (exponential backoff)
#   welcome.last_seq is the highest seq the server has processed. Unacked intents up to it are sent again to fetch the
#   cached ack; later ones never arrived and fail with "disconnected". A seq is never reused, because an old message still in
#   flight could be executed under it.
#   Events are dropped until the first full snapshot.
#
# Fatal, no reconnect: close code 4000 (the seat was opened elsewhere; retrying would make both clients push each other out),
# room_not_found, and the other FATAL_CODES. fatal_reason keeps the reason sent with room_closed.
#
# Fields are read defensively, so malformed messages cause no script errors. Tokens are never logged.

const Serde := preload("res://scripts/net/serde.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")

signal state_changed(state: int)
signal welcomed(seat: String, side: String, room: Dictionary, reconnected: bool)
signal room_updated(room: Dictionary)
signal match_started(info: Dictionary)
signal snapshot_received(tick: int, state: Dictionary)
signal events_received(tick: int, events: Array)
signal ack_received(seq: int, ok: bool, reason: String, intent: String)
signal peer_paused(seat: String, grace_left: float)
signal peer_resumed()
signal server_error(code: String, message: String)
signal fatal_error(code: String, message: String)
signal reconnecting(attempt: int, delay: float)
signal connection_lost()
signal coop_result_received(result: Dictionary, claim_token: String)
signal team_ping_received(seat: String, kind: String)
# The server took a co-op lane back; it now follows snapshots (docs/coop_local_lanes.md).
signal lane_mode_changed(mode: String, reason: String, match_seq: int)
# Deciding battle: support from the eliminated teammate, to be applied at this lane tick.
signal lane_support_received(tick: int, kind: String, unit_id: String, match_seq: int)

enum State { IDLE, CONNECTING, AUTHENTICATING, ONLINE, WAITING_RETRY, CLOSED }

# Same values as WebSocketPeer.State.
const T_CONNECTING := 0
const T_OPEN := 1
const T_CLOSING := 2
const T_CLOSED := 3

# Never reconnect after these errors.
const FATAL_CODES: Array[String] = ["unauthorized", "version_mismatch", "room_closed", "room_not_found"]
# Sent when a newer connection takes over the seat; same value as CLOSE_REPLACED in server/room.gd.
const CLOSE_REPLACED := 4000
const SESSION_REPLACED_CODE := "session_replaced"
const PLAY_CARD_TIMEOUT_REASON := "timeout"
const MAX_VOIDED_SEQS := 64
const DRAIN_SECONDS := 2.0


# Default transport, wrapping WebSocketPeer.
class WebSocketTransport extends RefCounted:
	var peer := WebSocketPeer.new()

	func _init() -> void:
		peer.inbound_buffer_size = 1 << 20
		peer.outbound_buffer_size = 1 << 18

	func connect_to_url(url: String) -> int:
		return peer.connect_to_url(url)

	func poll() -> void:
		peer.poll()

	func get_ready_state() -> int:
		return peer.get_ready_state()

	func send_text(text: String) -> int:
		if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return ERR_UNAVAILABLE
		return peer.send_text(text)

	func get_available_packet_count() -> int:
		return peer.get_available_packet_count()

	func get_packet_text() -> String:
		return peer.get_packet().get_string_from_utf8()

	# -1 when the connection was not closed properly.
	func get_close_code() -> int:
		return peer.get_close_code()

	func close(code: int, reason: String) -> void:
		var s := peer.get_ready_state()
		if s == WebSocketPeer.STATE_OPEN or s == WebSocketPeer.STATE_CONNECTING:
			peer.close(code, reason)


var ping_interval := 5.0
var idle_timeout := 15.0
var connect_timeout := 10.0
var ack_timeout := 3.0
var play_card_timeout := 1.5       # seconds until an unacknowledged play_card expires; same as PENDING_SECONDS in the HUD
var backoff_base := 0.5
var backoff_max := 8.0
var backoff_jitter := 0.2          # random share of the backoff delay
var max_reconnect_attempts := 10   # failed attempts in a row before connection_lost
var transport_factory: Callable    # () -> transport; WebSocketTransport when not set

var state: int = State.IDLE
var url := ""
var room_id := ""
var session_token := ""
var protocol_version := 1
var caps: Array = []   # client capabilities sent in hello, such as "coop_local_v1"
var seat := ""
var side := ""
var team := ""                     # from welcome; "" with older servers
var mode := ""                     # from welcome; "" with older servers
var next_seq := 1
var last_server_seq := 0
var awaiting_snapshot := false
var attempt := 0
var rtt_ms := -1
var fatal_code := ""
var fatal_reason := ""             # reason sent with a fatal error, such as server_update

var _transport = null
var _draining: Array = []          # [{transport, until}]: closed, but still polled to flush the last messages
var _clock := 0.0
var _phase_started := 0.0
var _last_rx := 0.0
var _last_ping := 0.0
var _retry_at := 0.0
var _welcomed_once := false
var _pending: Dictionary = {}      # seq -> {msg, intent, sent_at, first_sent_at}
var _voided: Dictionary = {}       # seq -> true for expired plays the server may still have executed
var _rng := RandomNumberGenerator.new()


func open(p_url: String, p_room_id: String, p_session_token: String, p_protocol_version: int) -> void:
	url = p_url
	room_id = p_room_id
	session_token = p_session_token
	protocol_version = p_protocol_version
	attempt = 0
	next_seq = 1
	last_server_seq = 0
	awaiting_snapshot = false
	fatal_code = ""
	fatal_reason = ""
	_welcomed_once = false
	_pending.clear()
	_voided.clear()
	_connect()


# Closes for good and drops unacknowledged intents.
func close() -> void:
	_close_transport(1000, "client_close")
	_pending.clear()
	if state != State.CLOSED:
		_set_state(State.CLOSED)


func is_online() -> bool:
	return state == State.ONLINE


func is_reconnecting() -> bool:
	return state == State.WAITING_RETRY or (_welcomed_once and (state == State.CONNECTING or state == State.AUTHENTICATING))


func now() -> float:
	return _clock


func pending_seqs() -> Array:
	var keys := _pending.keys()
	keys.sort()
	return keys


func voided_seqs() -> Array:
	var keys := _voided.keys()
	keys.sort()
	return keys


# extra never overrides ready, t or seq.
func send_ready(ready: bool, extra: Dictionary = {}) -> int:
	var fields := extra.duplicate()
	fields["ready"] = ready
	return _send_intent("ready", fields)


func send_play_card(card_id: String, target: Dictionary) -> int:
	return _send_intent("play_card", {"card_id": card_id, "target": target})


# The play already took effect locally. The server acks only when it replays the lane up to the same tick, which may take longer
# than play_card_timeout, so this never expires and is never sent again.
func send_lane_input(card_id: String, target: Dictionary, at_tick: int, match_seq: int) -> int:
	return _send_intent("lane_input", {"card_id": card_id, "target": target, "tick": at_tick, "match_seq": match_seq}, "play_card")


# No seq and no ack: {match_seq, tick, hash_tick?, hash?, over?, decline?}
func send_lane_progress(fields: Dictionary) -> bool:
	if state != State.ONLINE:
		return false
	var msg := fields.duplicate()
	msg["t"] = "lane"
	_send_raw(msg)
	return true


# kind is shield or partner; unit_id is one of the supporter's own guest units.
func send_support(kind: String, unit_id: String = "") -> int:
	var fields := {"kind": kind}
	if unit_id != "":
		fields["unit_id"] = unit_id
	return _send_intent("support", fields)


# Host only and before the battle. Success clears both ready flags and cancels a running countdown.
func send_set_difficulty(difficulty: String) -> int:
	return _send_intent("set_difficulty", {"difficulty": difficulty})


func send_set_team(team: Array) -> int:
	return _send_intent("set_team", {"team": team.duplicate()})


func send_rematch() -> int:
	return _send_intent("rematch", {})


func send_select_opponent(template_id: String) -> int:
	return _send_intent("select_opponent", {"template_id": template_id})


func send_team_ping(kind: String) -> int:
	if kind not in ["focus", "shield"]:
		return -1
	return _send_intent("team_ping", {"kind": kind})


func send_leave() -> int:
	return _send_intent("leave", {})


func update(delta: float) -> void:
	_clock += delta
	_poll_draining()
	# Plays also expire while disconnected, so none is sent after reconnecting.
	if state != State.IDLE and state != State.CLOSED:
		_expire_play_cards()
	match state:
		State.WAITING_RETRY:
			if _clock >= _retry_at:
				_connect()
		State.CONNECTING, State.AUTHENTICATING, State.ONLINE:
			_poll_transport()


# --- Connection ---

func _connect() -> void:
	_close_transport(1000, "reconnect")
	_transport = transport_factory.call() if transport_factory.is_valid() else WebSocketTransport.new()
	_phase_started = _clock
	_set_state(State.CONNECTING)
	var err: int = _transport.connect_to_url(url)
	if err != OK:
		_connection_dropped()


func _poll_transport() -> void:
	var t = _transport
	if t == null:
		return
	t.poll()
	var rs: int = t.get_ready_state()
	if rs == T_OPEN and state == State.CONNECTING:
		_set_state(State.AUTHENTICATING)
		_phase_started = _clock
		_last_rx = _clock
		var hello := {"t": "hello", "v": protocol_version, "room_id": room_id, "session_token": session_token}
		if not caps.is_empty():
			hello["caps"] = caps.duplicate()
		_send_raw(hello)
	while t == _transport and t.get_available_packet_count() > 0:
		_handle_text(t.get_packet_text())
	# Handling a message may close the connection or replace the transport.
	if t != _transport:
		return
	if rs == T_CLOSED:
		if _close_code_of(t) == CLOSE_REPLACED:
			_on_replaced()
		else:
			_connection_dropped()
		return
	match state:
		State.CONNECTING, State.AUTHENTICATING:
			if _clock - _phase_started > connect_timeout:
				_connection_dropped()
		State.ONLINE:
			if _clock - _last_rx > idle_timeout:
				_connection_dropped()
				return
			if _clock - _last_ping >= ping_interval:
				_last_ping = _clock
				_send_raw({"t": "ping", "ts": int(_clock * 1000.0)})
			_retransmit_overdue()


func _connection_dropped() -> void:
	_close_transport(1000, "drop")
	attempt += 1
	if attempt > max_reconnect_attempts:
		_fail_pending("disconnected", -1)
		_set_state(State.CLOSED)
		connection_lost.emit()
		return
	var delay := minf(backoff_base * pow(2.0, float(attempt - 1)), backoff_max)
	if backoff_jitter > 0.0:
		delay *= 1.0 + _rng.randf_range(-backoff_jitter, backoff_jitter)
	_retry_at = _clock + delay
	_set_state(State.WAITING_RETRY)
	reconnecting.emit(attempt, delay)


func _on_replaced() -> void:
	_terminate(SESSION_REPLACED_CODE, "This seat was opened in another tab or window.")


func _terminate(code: String, message: String) -> void:
	fatal_code = code
	_close_transport(1000, code)
	_pending.clear()
	_set_state(State.CLOSED)
	fatal_error.emit(code, message)


static func _close_code_of(t) -> int:
	if t != null and t.has_method("get_close_code"):
		return int(t.get_close_code())
	return -1


func _close_transport(code: int, reason: String) -> void:
	if _transport == null:
		return
	var t = _transport
	_transport = null
	t.close(code, reason)
	# Keep polling briefly so that a queued leave and the close frame go out.
	_draining.append({"transport": t, "until": _clock + DRAIN_SECONDS})


func _poll_draining() -> void:
	if _draining.is_empty():
		return
	var keep: Array = []
	for d in _draining:
		var t = d["transport"]
		t.poll()
		if t.get_ready_state() != T_CLOSED and _clock < float(d["until"]):
			keep.append(d)
	_draining = keep


func _set_state(s: int) -> void:
	if state == s:
		return
	state = s
	state_changed.emit(s)


# --- Sending and receiving ---

func _send_raw(msg: Dictionary) -> void:
	if _transport != null:
		_transport.send_text(Serde.to_json(msg))


# wire_type is the message type on the wire, the same as intent by default. intent is only used locally.
func _send_intent(intent: String, fields: Dictionary, wire_type: String = "") -> int:
	if state != State.ONLINE:
		return -1
	var seq := next_seq
	next_seq += 1
	var msg := fields.duplicate(true)
	msg["t"] = intent if wire_type == "" else wire_type
	msg["seq"] = seq
	_pending[seq] = {"msg": msg, "intent": intent, "sent_at": _clock, "first_sent_at": _clock}
	_send_raw(msg)
	return seq


func _retransmit_overdue() -> void:
	for seq in pending_seqs():
		var p: Dictionary = _pending[seq]
		if str(p["intent"]) == "play_card" or str(p["intent"]) == "lane_input":
			continue   # plays expire instead of being sent again; lane plays just wait for their ack
		if _clock - float(p["sent_at"]) >= ack_timeout:
			p["sent_at"] = _clock
			_send_raw(p["msg"])


func _expire_play_cards() -> void:
	for seq in pending_seqs():
		var p: Dictionary = _pending.get(seq, {})
		if str(p.get("intent", "")) == "play_card" and _clock - float(p["first_sent_at"]) >= play_card_timeout:
			_void_play_card(int(seq))


# rate_limited does not say which message was dropped, so expire them all.
func _void_all_play_cards() -> void:
	for seq in pending_seqs():
		if str((_pending[seq] as Dictionary)["intent"]) == "play_card":
			_void_play_card(int(seq))


# The seq stays reserved. If the server did execute the play, _on_ack swallows the late ack.
func _void_play_card(seq: int) -> void:
	if not _pending.has(seq):
		return
	_pending.erase(seq)
	_voided[seq] = true
	while _voided.size() > MAX_VOIDED_SEQS:
		_voided.erase(voided_seqs()[0])
	ack_received.emit(seq, false, PLAY_CARD_TIMEOUT_REASON, "play_card")


# Fails unacknowledged intents with a seq above `above`; a negative value means all of them.
func _fail_pending(reason: String, above: int) -> void:
	for seq in pending_seqs():
		if above >= 0 and int(seq) <= above:
			continue
		var p: Dictionary = _pending[seq]
		_pending.erase(seq)
		ack_received.emit(int(seq), false, reason, str(p["intent"]))


func _handle_text(text: String) -> void:
	# Parse quietly, because bad frames must not print engine errors. Then restore Vector2 values.
	var raw: Variant = AppSettings.parse_json_quiet(text)
	if not raw is Dictionary:
		return
	var msg: Dictionary = Serde.decode(raw)
	_last_rx = _clock
	var t: String = str(msg.get("t", ""))
	# Before welcome only welcome and error are accepted.
	if state != State.ONLINE and t != "welcome" and t != "error":
		return
	match t:
		"welcome":
			_on_welcome(msg)
		"room":
			room_updated.emit(_as_dict(msg.get("room", {})))
		"start":
			awaiting_snapshot = true
			match_started.emit(msg)
		"snapshot":
			awaiting_snapshot = false
			snapshot_received.emit(AppSettings.to_int(msg.get("tick", 0)), _as_dict(msg.get("state", {})))
		"events":
			if awaiting_snapshot:
				return
			var evs: Variant = msg.get("events", [])
			events_received.emit(AppSettings.to_int(msg.get("tick", 0)), evs as Array if evs is Array else [])
		"ack":
			_on_ack(msg)
		"paused":
			peer_paused.emit(str(msg.get("seat", "")), maxf(0.0, AppSettings.to_float(msg.get("grace_left", 0.0))))
		"resumed":
			peer_resumed.emit()
		"coop_result":
			var inner: Variant = msg.get("result", null)
			var result: Dictionary = (inner as Dictionary).duplicate() if inner is Dictionary else msg.duplicate()
			result.erase("t")
			result.erase("claim_token")
			coop_result_received.emit(result, AppSettings.str_of(msg.get("claim_token", "")))
		"lane_support":
			lane_support_received.emit(AppSettings.to_int(msg.get("tick", -1), -1), AppSettings.str_of(msg.get("kind", "")), AppSettings.str_of(msg.get("unit_id", "")), AppSettings.to_int(msg.get("match_seq", -1), -1))
		"lane_mode":
			lane_mode_changed.emit(AppSettings.str_of(msg.get("mode", "")), AppSettings.str_of(msg.get("reason", "")), AppSettings.to_int(msg.get("match_seq", -1)))
		"team_ping":
			var kind := AppSettings.str_of(msg.get("kind", ""))
			if kind in ["focus", "shield"]:
				team_ping_received.emit(AppSettings.str_of(msg.get("seat", "")), kind)
		"pong":
			rtt_ms = maxi(0, int(_clock * 1000.0) - AppSettings.to_int(msg.get("ts", 0)))
		"error":
			_on_error(msg)


func _on_welcome(msg: Dictionary) -> void:
	var reconnected := _welcomed_once
	_welcomed_once = true
	attempt = 0
	seat = AppSettings.str_of(msg.get("seat", ""))
	side = AppSettings.str_of(msg.get("side", ""))
	last_server_seq = maxi(0, AppSettings.to_int(msg.get("last_seq", 0)))
	var room := _as_dict(msg.get("room", {}))
	var seat_info := _as_dict(_as_dict(room.get("seats", {})).get(seat, {}))
	team = AppSettings.team_letter(msg.get("team", seat_info.get("team", "")))
	mode = AppSettings.str_of(msg.get("mode", room.get("mode", "")))
	_set_state(State.ONLINE)
	_last_ping = _clock
	# A full snapshot follows; the events before it cannot be used.
	awaiting_snapshot = str(room.get("state", "")) == "playing"
	# Before the callbacks, so that intents sent by listeners already get the right seq.
	next_seq = maxi(next_seq, last_server_seq + 1)
	for seq in pending_seqs():
		if int(seq) <= last_server_seq:
			var p: Dictionary = _pending[seq]
			p["sent_at"] = _clock
			_send_raw(p["msg"])
	_fail_pending("disconnected", last_server_seq)
	welcomed.emit(seat, side, room, reconnected)
	room_updated.emit(room)


func _on_ack(msg: Dictionary) -> void:
	var seq: int = AppSettings.to_int(msg.get("seq", -1), -1)
	if _voided.has(seq):
		# The server did process this expired play. The player has been told otherwise, so the next snapshot settles it.
		_voided.erase(seq)
		return
	if not _pending.has(seq):
		return   # duplicate ack after sending again
	var p: Dictionary = _pending[seq]
	_pending.erase(seq)
	ack_received.emit(seq, AppSettings.to_bool(msg.get("ok", false)), str(msg.get("reason", "")), str(p["intent"]))


func _on_error(msg: Dictionary) -> void:
	var code: String = str(msg.get("code", ""))
	var message: String = str(msg.get("message", ""))
	if code in FATAL_CODES:
		fatal_reason = str(msg.get("reason", ""))
		_terminate(code, message)
		return
	if code == "rate_limited":
		# The server drops rate-limited messages without an ack. Sending a play later would act on an old situation.
		_void_all_play_cards()
	server_error.emit(code, message)


static func _as_dict(v: Variant) -> Dictionary:
	return v as Dictionary if v is Dictionary else {}
