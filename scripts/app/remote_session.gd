extends RefCounted

# Session for a room on the server: create, join, reconnect or resume, then lobby, battle and result.
#
# The server decides everything. `sim` is a mirror that is never stepped here: it only loads snapshots, and the view and HUD
# get their events from the server, never from the mirror. The exception is a co-op lane (docs/coop_local_lanes.md): the
# player's own battle is stepped locally for smoothness while the server replays and checks it.
#
# Seats are s0 to s3 with s0 as host (host and guest on older servers). Side and team come from the server and fall back to
# AppSettings. viewer_side is the side of this seat.
#
# Credentials
#   sessionStorage holds the seat credentials, for reloading the same tab.
#   localStorage holds a single-use resume ticket, for coming back after closing the tab. It is deleted when the player leaves
#   or the room has ended.
#
# Co-op (mode "coop_pve", docs/coop_duel_adventure.md)
#   Two players each fight one AI trainer; if only one of them wins, that player fights a deciding battle while the other
#   supports. Every further battle raises match_seq.
#   get_seat_ids() lists human seats only; get_display_seat_ids() adds the AI seats.
#   The claim_token of this seat goes to the progress service and nowhere else. CoopClaims turns a coop_result into rewards.
#
# Interface shared with solo_session.gd and used by battle_screen.gd:
#   sim, viewer_side, sim_changed, banner_changed(text), ended
#   is_remote, update, drain_events, play_card, rematch, leave, get_banner, dispose

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")

# Co-op lane (docs/coop_local_lanes.md).
const LANE_CAP := "coop_local_v1"
const LANE_PROGRESS_INTERVAL := 0.2   # seconds between progress reports
const LANE_OVER_RESEND := 1.0         # seconds between repeated "over" reports once the lane has ended
const LANE_HASH_EVERY := 30           # ticks between state hashes
const LANE_MAX_STEPS := 8             # per frame; the rest is caught up later, which is safe because the server waits for the reports
const LANE_MAX_BACKLOG := 5.0         # seconds; beyond this the server has long taken the lane back

signal phase_changed(phase: String)
signal room_changed(room: Dictionary)
signal sim_changed()
signal banner_changed(text: String)
signal failed(code: String, message: String)
signal ended()
# The rematch vote failed, so the HUD should enable its button again.
signal rematch_rejected(reason: String)
signal team_ping_received(seat: String, kind: String)
signal reconnect_summary(info: Dictionary)
# coop_claims.state changed.
signal coop_reward_changed()
# The reason is one from BattleSim.can_support, not_supporting or disconnected.
signal support_rejected(reason: String)
# set_difficulty was refused or never sent.
signal difficulty_change_rejected(reason: String)
signal team_change_rejected(reason: String)
# select_opponent was refused or never sent, so "continue" should be enabled again.
signal opponent_select_rejected(reason: String)

# Code of a non-fatal server error for the co-op lobby, e.g. encounter_unavailable. Cleared when the countdown or battle starts.
var coop_notice := ""
# seq of an unanswered select_opponent or rematch. "Continue" stays disabled meanwhile, so it is not sent twice.
var _continue_seq := -1

const PHASE_IDLE := "idle"
const PHASE_CONNECTING := "connecting"
const PHASE_LOBBY := "lobby"
const PHASE_BATTLE := "battle"
const PHASE_ERROR := "error"
const PHASE_ENDED := "ended"

# Local code: the room was closed for a server update.
const SERVER_UPDATE_CODE := "server_update"
const SERVER_UPDATE_REASON := "server_update"
# Local code: the room closed because the host left.
const HOST_LEFT_CODE := "host_left"
const HOST_LEFT_REASON := "host_left"

# The invitation is useless after these: change the address back to / so that a reload does not try again.
const DEAD_INVITE_CODES: Array[String] = ["invite_not_found", "room_full", "room_closed", "version_mismatch", "room_not_found", "server_draining",
	"server_update", "host_left"]
# The seat credentials of this tab are useless after these. session_replaced is included, because a reload would otherwise push
# out the tab that has taken over.
const DEAD_SEAT_CODES: Array[String] = ["unauthorized", "room_closed", "room_not_found", "version_mismatch", "session_replaced",
	"ticket_invalid", "server_draining", "server_update", "host_left"]
# The room is gone, so delete its resume ticket. Not included: session_replaced and unauthorized, where another tab may be using
# the seat with a newer ticket, and version_mismatch, where the ticket still works after loading the new client.
const ROOM_ENDED_CODES: Array[String] = ["room_closed", "room_not_found", "ticket_invalid", "server_draining", "server_update", "host_left"]
# The error page offers a new room for these.
const RECREATE_CODES: Array[String] = ["room_not_found", "ticket_invalid", "room_closed", "host_left", "invalid_difficulty", "invalid_team"]
# Another client has the seat. Send nothing more for it, not even an HTTP leave, which would forfeit that player's battle.
const SEAT_TAKEN_CODES: Array[String] = ["session_replaced"]
# Includes the names used by older servers.
const WAITING_STATES: Array[String] = ["waiting_for_guest", "waiting_for_players", "waiting"]
const FULL_STATES: Array[String] = ["both_joined", "all_joined", "full"]
# A local and a server card_rejected for the same card within this many seconds count as one.
const REJECT_DEDUPE_SECONDS := 2.0
# While the seat is online its ticket stays valid, and its lifetime starts again on disconnect. The local expiry is therefore
# moved forward at this interval and is at most this many seconds early.
const TICKET_REFRESH_SECONDS := 30.0

var api            # room_api.gd or a stand-in
var socket         # battle_socket.gd
var bridge         # web_bridge.gd or a stand-in
var sim_factory: Callable   # () -> mirror BattleSim; built from the default config when not set
var clock_unix: Callable    # () -> Unix seconds (UTC) for ticket expiry
var server_url := ""
var protocol_version := 1

var phase := PHASE_IDLE
var busy_key := ""           # text key shown while connecting, e.g. room.busy.creating
var mode := AppSettings.MODE_1V1
var room_id := ""
var seat := ""
var side := ""
var team := ""
var viewer_side := "player"
var session_token := ""
var ws_url := ""
var invite_path := ""
var room: Dictionary = {}
var sim = null
var error_code := ""
var error_message := ""
var last_reject_reason := ""
# Co-op.
var progress = null          # progress_service.gd, set by app_main
var difficulty := ""         # from the room creator or the server
var encounter: Dictionary = {}   # {template_id, npc_name_key, terrain}; {} before the battle
var difficulty_pending := ""  # sent by the host and not confirmed yet; cleared by the ack or RoomState
var local_team: Array = []   # team sent when creating or joining
var _team_pending: Array = []
var join_team: Array = []    # team to send when joining, set by app_main; left out when empty
var coop_claims = null       # CoopClaims of this session
var _claim_token := ""       # of this seat and battle; kept in memory and by the progress service only

var _events: Array = []
var _ticket_used := ""         # ticket used by start_resume_ticket; on failure only this one is deleted
var _ticket_seat := ""         # seat recorded with that ticket
var _ticket := ""              # current resume ticket of this seat, from the last HTTP response
var _ticket_ttl := AppSettings.RESUME_DEFAULT_TTL
var _ticket_refresh_left := 0.0
var _result_shown := false     # battle_ended was already delivered, from the server or made up locally, never both
var _resyncing := false        # reconnected, first snapshot still missing
var _show_reconnect_summary := false
var _synth_result: Dictionary = {}   # result made up locally: {winner, end_reason, winner_team}
var _match_seq := -1           # battle number from the server, -1 when unknown
var _last_snapshot_tick := -1  # tick of the last snapshot; a lower one means a new battle
var _new_match_pending := false
var _resync_same_match := false   # reconnected during a battle: the server repeats start and snapshot for the same one
var _peer_grace := -1.0        # seconds left for a disconnected seat to return, < 0 when none
var _pause_seat := ""          # seat whose disconnect paused the battle
var _countdown_left := -1.0
var _planning_left := -1.0
var _coop_spectating := false
# The player's own battle runs here and the server replays it. False again once the server has taken it back.
var _lane_local := false
var _lane_acc := 0.0
var _lane_progress_left := 0.0
var _lane_hash_tick := -1        # tick of a hash not reported yet
var _lane_hash := ""
var _lane_over_sent := false
var lane_fallback_reason := ""   # why the server last took the lane back
var _pending_supports: Dictionary = {}   # tick -> Array[{kind, unit_id}]: teammate support to apply when the lane reaches that tick
var _support_seqs: Dictionary = {}       # seqs of support requests, to report refusals
var _intro_left := 0.0           # seconds left of the VS intro; does not run while paused or offline
var _banner_key := ""         # "" for no banner; get_banner() translates it
var _banner_params: Dictionary = {}
var _card_by_seq: Dictionary = {}
var _local_rejects: Dictionary = {}    # card_id -> socket clock of a card_rejected made up here
var _server_rejects: Dictionary = {}   # card_id -> socket clock of a card_rejected from the server
var _config = null
var config_mismatch: bool = false   # the last start had another config hash than the local battle config


func _init(p_api, p_socket, p_bridge, p_server_url: String = "", p_protocol_version: int = 1, p_sim_factory: Callable = Callable()) -> void:
	api = p_api
	socket = p_socket if p_socket != null else BattleSocket.new()
	bridge = p_bridge
	server_url = p_server_url
	protocol_version = p_protocol_version
	sim_factory = p_sim_factory
	socket.welcomed.connect(_on_welcomed)
	socket.room_updated.connect(_on_room_updated)
	socket.match_started.connect(_on_match_started)
	socket.snapshot_received.connect(_on_snapshot)
	if socket.has_signal("lane_mode_changed"):
		socket.lane_mode_changed.connect(_on_lane_mode_changed)
	if socket.has_signal("lane_support_received"):
		socket.lane_support_received.connect(_on_lane_support)
	if "caps" in socket:
		socket.caps = [LANE_CAP]
	socket.events_received.connect(_on_events)
	socket.ack_received.connect(_on_ack)
	socket.peer_paused.connect(_on_peer_paused)
	socket.peer_resumed.connect(_on_peer_resumed)
	if socket.has_signal("team_ping_received"):
		socket.team_ping_received.connect(_on_team_ping)
	socket.fatal_error.connect(_on_fatal_error)
	socket.connection_lost.connect(_on_connection_lost)
	socket.state_changed.connect(_on_socket_state)
	if socket.has_signal("coop_result_received"):
		socket.coop_result_received.connect(_on_coop_result)
	if socket.has_signal("server_error"):
		socket.server_error.connect(_on_server_error)
	coop_claims = CoopClaims.new(api, null)
	# A method instead of a lambda: a lambda would hold the session and create a reference cycle.
	coop_claims.changed.connect(_on_coop_claims_changed)


# --- Starting ---

# p_mode: "1v1" or "2v2".
func start_create(p_mode: String = AppSettings.MODE_1V1) -> void:
	mode = AppSettings.normalize_mode(p_mode)
	local_team = AppSettings.normalize_coop_team(join_team)
	_set_busy("room.busy.creating")
	if local_team.is_empty():
		api.create_room(mode, _on_create_done)
	else:
		api.create_room(mode, _on_create_done, {"team": local_team.duplicate()})


# team_ids: three family ids. An invalid difficulty is sent as it is, so the server's error explains it.
func start_create_coop(p_difficulty: String, team_ids: Array) -> void:
	mode = AppSettings.MODE_COOP
	difficulty = AppSettings.difficulty_of(p_difficulty)
	encounter = {}
	local_team = AppSettings.normalize_coop_team(team_ids)
	_set_busy("room.busy.creating")
	api.create_room(mode, _on_create_done, {"difficulty": p_difficulty, "team": local_team.duplicate()})


func start_join(invite_token: String) -> void:
	_set_busy("room.busy.joining")
	var t := AppSettings.normalize_coop_team(join_team)
	if t.is_empty():
		api.join_room(invite_token, _on_join_done)
	else:
		local_team = t
		api.join_room(invite_token, _on_join_done, t.duplicate())


# After a reload of the same tab: connects straight away with the credentials from sessionStorage.
func start_reconnect(creds: Dictionary) -> void:
	_show_reconnect_summary = true
	_set_busy("room.busy.reconnecting")
	_adopt({"room_id": creds.get("room_id", ""), "seat": creds.get("seat", ""), "session_token": creds.get("session_token", ""), "ws_url": creds.get("ws_url", "")})
	# Keep extending the ticket this tab had before the reload. Matching room and seat avoids picking up a ticket, or the host's
	# invitation, that belongs to another seat in this browser.
	var rec := AppSettings.peek_resume_ticket(bridge, room_id, seat) if seat != "" and room_id != "" else {}
	if not rec.is_empty():
		_ticket = str(rec["resume_ticket"])
		# The server does not send the invitation again, so take it from the ticket record.
		if str(rec.get("invite_path", "")) != "" and _seat_is_host_id(seat):
			invite_path = str(rec["invite_path"])
	_open_socket()


# Older name of start_reconnect.
func start_resume(creds: Dictionary) -> void:
	start_reconnect(creds)


# After the tab was closed: trades the ticket for a new session. See AppSettings.load_resume_ticket for the record.
func start_resume_ticket(record: Dictionary) -> void:
	_show_reconnect_summary = true
	_ticket_used = str(record.get("resume_ticket", ""))
	room_id = str(record.get("room_id", ""))
	ws_url = str(record.get("ws_url", ""))
	_ticket_seat = str(record.get("seat", ""))
	if str(record.get("invite_path", "")) != "" and _seat_is_host_id(_ticket_seat):
		invite_path = str(record.get("invite_path", ""))
	_set_busy("room.busy.resuming")
	if _ticket_used == "":
		_fail("ticket_invalid", "missing resume ticket")
		return
	api.resume_room(_ticket_used, room_id, _on_resume_done)


# --- Session interface ---

func is_remote() -> bool:
	return true


func update(delta: float) -> void:
	socket.update(delta)
	_ticket_refresh_left -= delta
	if _ticket_refresh_left <= 0.0 and socket.is_online():
		_touch_ticket()
	if _countdown_left > 0.0:
		_countdown_left = maxf(0.0, _countdown_left - delta)
	if _planning_left > 0.0:
		_planning_left = maxf(0.0, _planning_left - delta)
	if _peer_grace > 0.0:
		_peer_grace = maxf(0.0, _peer_grace - delta)
	if _intro_left > 0.0 and _peer_grace < 0.0 and socket.is_online():
		_intro_left = maxf(0.0, _intro_left - delta)
	if _lane_local:
		_update_local_lane(delta)
	_refresh_banner()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func play_card(card_id: String, target: Dictionary) -> void:
	if phase != PHASE_BATTLE:
		return
	if is_coop() and _coop_spectating:
		_push_reject(card_id, "spectating")
		return
	if _lane_local:
		_play_local_card(card_id, target)
		return
	var seq: int = socket.send_play_card(card_id, target)
	if seq < 0:
		_push_reject(card_id, "disconnected")
		return
	_card_by_seq[seq] = card_id


func rematch() -> void:
	var seq: int = socket.send_rematch()
	if seq < 0:
		rematch_rejected.emit("disconnected")
		return
	if is_coop():
		_continue_seq = seq


func select_opponent(template_id: String) -> bool:
	if not is_coop():
		return false
	var seq: int = socket.send_select_opponent(template_id)
	if seq <= 0:
		opponent_select_rejected.emit("disconnected")
		return false
	_continue_seq = seq
	return true


# Sent and not answered yet; intents dropped by a disconnect do not count.
func is_continue_pending() -> bool:
	return _continue_seq > 0 and socket.pending_seqs().has(_continue_seq)


func send_team_ping(kind: String) -> bool:
	return phase == PHASE_BATTLE and socket.send_team_ping(kind) > 0


# Returns false when it could not be sent.
func set_ready(ready: bool) -> bool:
	return socket.send_ready(ready) > 0


# Leaves over WebSocket with HTTP as a fallback, and deletes the credentials and ticket.
# Sends and deletes nothing when another tab has taken the seat, because both now belong to that tab.
func leave() -> void:
	if phase == PHASE_ENDED:
		return
	var seat_taken := error_code in SEAT_TAKEN_CODES
	if socket.is_online() and not seat_taken:
		socket.send_leave()
	if api != null and room_id != "" and session_token != "" and not seat_taken:
		api.leave_room(room_id, session_token, Callable())
	if not seat_taken:
		_clear_ticket(true)
	_shutdown()
	_set_phase(PHASE_ENDED)
	ended.emit()


# Closes the connection without giving up the seat, e.g. from the error page. The ticket stays, since the room may still exist;
# _fail has already deleted it when the room has ended.
func dispose() -> void:
	if phase == PHASE_ENDED:
		return
	_shutdown()
	phase = PHASE_ENDED


# In the current language; ask again after a language change.
func get_banner() -> String:
	if _banner_key == "":
		return ""
	var params := _banner_params.duplicate()
	if params.has("who_seat"):
		params["who"] = who_text(str(params["who_seat"]))
	return Loc.t(_banner_key, params)


func get_banner_key() -> String:
	return _banner_key


# --- Lobby ---

func get_room_state() -> String:
	return str(room.get("state", ""))


func is_two_vs_two() -> bool:
	return mode == AppSettings.MODE_2V2


func is_coop() -> bool:
	return mode == AppSettings.MODE_COOP


# 2v2 and co-op, which both have four sides.
func is_team_mode() -> bool:
	return AppSettings.is_team_mode(mode)


func is_draining() -> bool:
	return AppSettings.to_bool(room.get("draining", false), false)


func is_waiting_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in WAITING_STATES


func is_full_state(rs: String = "") -> bool:
	return (rs if rs != "" else get_room_state()) in FULL_STATES or (is_coop() and (rs if rs != "" else get_room_state()) == "planning")


func get_seat_info(which_seat: String) -> Dictionary:
	var seats: Dictionary = room.get("seats", {}) if room.get("seats", {}) is Dictionary else {}
	var v: Variant = seats.get(which_seat, {})
	return v as Dictionary if v is Dictionary else {}


# Older servers with host and guest seats.
func is_legacy_room() -> bool:
	if AppSettings.LEGACY_SEATS.has(seat):
		return true
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		for k in (seats as Dictionary).keys():
			if AppSettings.LEGACY_SEATS.has(str(k)):
				return true
	return false


# Human seats in seat order, including extra valid seats the server reports.
func get_seat_ids() -> Array[String]:
	if is_legacy_room():
		return AppSettings.seat_ids_for(mode, true)
	var ids: Array[String] = []
	for k in AppSettings.seat_ids_for(mode):
		if not is_bot_seat(k):
			ids.append(k)
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		for k in AppSettings.SEAT_IDS:
			if (seats as Dictionary).has(k) and not ids.has(k) and not is_bot_seat(k):
				ids.append(k)
	return ids


# Co-op AI seats (bot: true). Placeholders b1 and b2 until the server sends them.
func get_bot_seat_ids() -> Array[String]:
	var out: Array[String] = []
	if not is_coop():
		return out
	var seats: Variant = room.get("seats", {})
	if seats is Dictionary:
		var keys: Array = (seats as Dictionary).keys()
		keys.sort()
		for k in keys:
			if is_bot_seat(str(k)):
				out.append(str(k))
	if out.is_empty():
		out.append("b1")
		out.append("b2")
	return out


func is_bot_seat(which_seat: String) -> bool:
	var info := get_seat_info(which_seat)
	if info.has("bot"):
		return AppSettings.to_bool(info["bot"])
	return is_coop() and (which_seat == "b1" or which_seat == "b2")


# Own team first, then by seat number, with the co-op AI seats last.
func get_display_seat_ids() -> Array[String]:
	var mine := get_my_team()
	var out: Array[String] = []
	var rest: Array[String] = []
	for s in get_seat_ids():
		if get_seat_team(s) == mine:
			out.append(s)
		else:
			rest.append(s)
	out.append_array(rest)
	out.append_array(get_bot_seat_ids())
	return out


func get_seat_team(which_seat: String) -> String:
	var t: String = AppSettings.team_letter(get_seat_info(which_seat).get("team", ""))
	if t == "" and which_seat == seat and team != "":
		return team
	if t == "" and is_bot_seat(which_seat):
		return "B"
	return t if t != "" else AppSettings.team_for_seat(which_seat, mode)


func get_seat_side(which_seat: String) -> String:
	var s: String = AppSettings.str_of(get_seat_info(which_seat).get("side", ""))
	if s == "" and which_seat == seat and side != "":
		return side
	if s == "" and is_bot_seat(which_seat):
		var bots := get_bot_seat_ids()
		return "b2" if bots.find(which_seat) == 1 else "b1"
	return s if s != "" else AppSettings.side_for_seat(which_seat, mode)


func get_my_team() -> String:
	return team if team != "" else get_seat_team(seat)


func is_host_seat(which_seat: String) -> bool:
	var info := get_seat_info(which_seat)
	if info.has("is_host"):
		return AppSettings.to_bool(info["is_host"])
	return which_seat == "s0" or which_seat == "host"


# "you", "teammate", "rival" or "ai".
func relation_of(which_seat: String) -> String:
	if which_seat == seat:
		return "you"
	if is_bot_seat(which_seat):
		return "ai"
	return "teammate" if get_seat_team(which_seat) == get_my_team() else "rival"


# Counts from 1; host and guest are 1 and 2.
func seat_number(which_seat: String) -> int:
	var i := AppSettings.SEAT_IDS.find(which_seat)
	if i < 0:
		i = AppSettings.LEGACY_SEATS.find(which_seat)
	return i + 1 if i >= 0 else 0


func seat_label(which_seat: String) -> String:
	if is_bot_seat(which_seat):
		return Loc.t("room.coop.ai_n", {"n": get_bot_seat_ids().find(which_seat) + 1})
	return Loc.t("room.seat.n", {"n": seat_number(which_seat)})


# For banners: "Teammate (Player 3)", "Opponent (Player 2)".
func who_text(which_seat: String) -> String:
	var rel := relation_of(which_seat)
	var rel_key := "room.relation.teammate" if rel == "teammate" else "room.relation.rival"
	return Loc.t("room.who", {"relation": Loc.t(rel_key), "seat": seat_label(which_seat)})


func count_joined() -> int:
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(get_seat_info(s).get("joined", false), false):
			n += 1
	return n


func count_ready() -> int:
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(get_seat_info(s).get("ready", false), false):
			n += 1
	return n


func get_rematch_votes() -> Dictionary:
	var v: Variant = room.get("rematch", {})
	return v as Dictionary if v is Dictionary else {}


func get_next_opponents() -> Array:
	var v: Variant = room.get("next_opponents", [])
	return v as Array if v is Array else []


func get_selected_next_opponent() -> String:
	return str(room.get("selected_next_opponent", ""))


func count_rematch_votes() -> int:
	var votes := get_rematch_votes()
	var n := 0
	for s in get_seat_ids():
		if AppSettings.to_bool(votes.get(s, false), false):
			n += 1
	return n


func is_my_ready() -> bool:
	return AppSettings.to_bool(get_seat_info(seat).get("ready", false), false)


func get_countdown_left() -> float:
	return _countdown_left


func get_planning_left() -> float:
	return _planning_left


func is_online() -> bool:
	return socket.is_online()


func is_reconnecting() -> bool:
	return socket.is_reconnecting()


# Co-op: this player's team has fainted and the battle goes on.
func is_spectating() -> bool:
	if is_coop() and _coop_spectating:
		return true
	if not is_coop() or sim == null or _sim_over() or not sim.has_method("side_has_alive"):
		return false
	return not bool(sim.side_has_alive(viewer_side))


func can_recreate() -> bool:
	return error_code in RECREATE_CODES


# Uses the page origin on the web and the server address on desktop; the server answers /join/* with index.html.
func get_invite_url() -> String:
	if invite_path == "":
		return ""
	var base := ""
	if bridge != null and bridge.is_web():
		base = str(bridge.get_origin())
	if base == "":
		base = server_url
	return base + invite_path


func get_result() -> Dictionary:
	var v: Variant = room.get("result", {})
	return v as Dictionary if v is Dictionary else {}


# "win", "lose", "draw", or "" without a result.
func get_outcome() -> String:
	var r := get_result()
	if r.is_empty():
		return ""
	var wt: String = AppSettings.team_of_result(r.get("winner_team", ""))
	if wt != "":
		if wt == "draw":
			return "draw"
		return "win" if wt == get_my_team() else "lose"
	var ws: String = AppSettings.str_of(r.get("winner_seat", ""))
	if ws == "":
		return "draw"
	return "win" if ws == seat else "lose"


# --- HTTP callbacks ---

func _on_create_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return   # cancelled
	if not bool(res.get("ok", false)):
		_fail(str(res.get("error", "")), str(res.get("message", "")))
		return
	var data: Dictionary = res.get("data", {})
	_adopt(data)
	invite_path = str(data.get("invite_path", ""))
	_open_socket()


func _on_join_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return
	if not bool(res.get("ok", false)):
		var code: String = str(res.get("error", ""))
		if code in DEAD_INVITE_CODES:
			_reset_address()
		var body: Variant = res.get("data", {})
		if code == "room_closed" and body is Dictionary:
			code = _closed_code(_close_reason(body as Dictionary))
		_fail_keep_ticket(code, str(res.get("message", "")))
		return
	_adopt(res.get("data", {}))
	# Only after the credentials are stored: a reload then returns to the seat instead of joining again.
	_reset_address()
	_open_socket()


func _on_resume_done(res: Dictionary) -> void:
	if phase != PHASE_CONNECTING:
		return
	if not bool(res.get("ok", false)):
		var code: String = str(res.get("error", ""))
		# Delete only the ticket that was used, since another tab may already have a newer one. After network errors it stays.
		if code in ROOM_ENDED_CODES:
			AppSettings.clear_resume_ticket(bridge, "", _ticket_used)
		_fail_keep_ticket(code, str(res.get("message", "")))
		return
	var data: Dictionary = res.get("data", {})
	if str(data.get("ws_url", "")) == "" and ws_url != "":
		data = data.duplicate()
		data["ws_url"] = ws_url
	_adopt(data)
	_open_socket()


func _adopt(data: Dictionary) -> void:
	if str(data.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(data.get("mode", "")))
	room_id = str(data.get("room_id", ""))
	seat = str(data.get("seat", ""))
	session_token = str(data.get("session_token", ""))
	ws_url = str(data.get("ws_url", ""))
	side = AppSettings.str_of(data.get("side", ""))
	if side == "":
		side = AppSettings.side_for_seat(seat, mode)
	# In requests `team` is a list of families; in responses it is the team letter.
	team = AppSettings.team_letter(data.get("team", ""))
	if team == "":
		team = AppSettings.team_for_seat(seat, mode)
	var diff: String = AppSettings.difficulty_of(data.get("difficulty", ""))
	if diff != "":
		difficulty = diff
	viewer_side = side if side != "" else "player"
	AppSettings.save_credentials(bridge, {"room_id": room_id, "seat": seat, "session_token": session_token, "ws_url": ws_url})
	var ticket: String = str(data.get("resume_ticket", ""))
	if ticket != "":
		var now := _now_unix()
		var expires := AppSettings.resume_expiry_from_response(data, now)
		_ticket = ticket
		_ticket_ttl = maxf(1.0, expires - now)
		_ticket_refresh_left = TICKET_REFRESH_SECONDS
		var rec := {"room_id": room_id, "seat": seat, "resume_ticket": ticket, "ws_url": ws_url, "expires_at": expires}
		# Stored for the host only, so another seat in this browser does not see the invitation panel after a reload.
		var inv: String = str(data.get("invite_path", ""))
		if inv == "":
			inv = invite_path
		if inv != "" and _seat_is_host_id(seat):
			rec["invite_path"] = inv
		AppSettings.save_resume_ticket(bridge, rec)


func _open_socket() -> void:
	if room_id == "" or session_token == "" or ws_url == "":
		_fail("bad_response", "missing room credentials")
		return
	socket.open(ws_url, room_id, session_token, protocol_version)


func _reset_address() -> void:
	if bridge != null and bridge.is_web():
		bridge.replace_path("/")


# --- WebSocket callbacks ---

func _on_welcomed(p_seat: String, p_side: String, p_room: Dictionary, reconnected: bool) -> void:
	# room still has its state from before the disconnect; room_updated follows welcomed.
	_resync_same_match = reconnected and sim != null and get_room_state() == "playing"
	_resyncing = reconnected and sim != null
	_show_reconnect_summary = _show_reconnect_summary or (reconnected and str(p_room.get("state", "")) == "playing")
	if str(p_room.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(p_room.get("mode", "")))
	elif str(socket.mode) != "":
		mode = AppSettings.normalize_mode(str(socket.mode))
	if p_seat != "":
		seat = p_seat
	if p_side != "":
		side = p_side
		viewer_side = p_side
	if str(socket.team) != "":
		team = str(socket.team)
	elif team == "":
		team = AppSettings.team_for_seat(seat, mode)
	_touch_ticket()
	if phase == PHASE_CONNECTING:
		_set_phase(PHASE_LOBBY)
	# If a co-op battle ended while offline, the server sends its coop_result again and _on_coop_result handles it. Results still
	# unclaimed after leaving the room are collected by app_main at the next start.


func _on_room_updated(p_room: Dictionary) -> void:
	if p_room.is_empty():
		return
	room = p_room
	if str(room.get("mode", "")) != "":
		mode = AppSettings.normalize_mode(str(room.get("mode", "")))
	var mine := get_seat_info(seat)
	if AppSettings.team_letter(mine.get("team", "")) != "":
		team = AppSettings.team_letter(mine.get("team", ""))
	if is_coop():
		_note_coop_fields(room)
	var rs := get_room_state()
	if rs != "playing" and rs != "countdown":
		_show_reconnect_summary = false
	if coop_notice != "" and (rs == "countdown" or rs == "playing"):
		coop_notice = ""
	_countdown_left = maxf(0.0, AppSettings.to_float(room.get("countdown_left", 0.0))) if rs == "countdown" else -1.0
	_planning_left = maxf(0.0, AppSettings.to_float(room.get("planning_left", 0.0))) if rs == "planning" else -1.0
	_coop_spectating = is_coop() and int(room.get("coop_round", 0)) == 2 and str(room.get("coop_survivor", "")) != seat
	var room_pause_seat: String = str(room.get("pause_seat", ""))
	if AppSettings.to_bool(room.get("paused", false), false) and room_pause_seat != seat:
		_peer_grace = maxf(0.0, AppSettings.to_float(room.get("grace_left", 0.0)))
		_pause_seat = room_pause_seat
	elif not AppSettings.to_bool(room.get("paused", false), false):
		_peer_grace = -1.0
		_pause_seat = ""
	if _note_match_seq(room.get("match_seq", null)) and sim != null:
		_resync_same_match = false
		_begin_new_match()
	# Co-op: the next opponent is chosen and the room is back before the battle, so return to the lobby phase. Staying in "battle"
	# would block team and difficulty changes and keep the app from opening the next battle. ready and countdown count too, in
	# case the planning message was missed while offline.
	if is_coop() and phase == PHASE_BATTLE and (rs == "planning" or rs == "ready" or rs == "countdown" or is_waiting_state(rs) or rs in FULL_STATES):
		_set_phase(PHASE_LOBBY)
	room_changed.emit(room)
	if rs == "closed":
		# The room has ended; neither the ticket nor the credentials work any more.
		_clear_ticket()
		AppSettings.clear_credentials(bridge)
		if phase == PHASE_CONNECTING or phase == PHASE_LOBBY:
			_fail(_closed_code(_close_reason(room)), "room closed")
			return
	if rs == "finished":
		_synth_result_from_room()
	_refresh_banner()


# match_seq tells whether this is a new battle. Without it a falling snapshot tick does, because every battle starts at tick 0.
# So a start repeated after a reconnect is not mistaken for the old battle if a new one has begun.
func _on_match_started(info: Dictionary) -> void:
	_check_config_hash(info.get("config_hash", null))
	if is_coop() and str(info.get("battle_mode", "")) == "1v1":
		viewer_side = str(info.get("battle_side", "player"))
		_coop_spectating = AppSettings.to_bool(info.get("spectating", false), false)
	var seq_changed := _note_match_seq(info.get("match_seq", null))
	# Repeated start: keep the mirror and wait for the snapshot. A falling tick still reveals a new battle.
	var resync := _resync_same_match and not seq_changed
	_resync_same_match = false
	if not resync:
		_begin_new_match()
	if is_coop():
		_note_coop_fields(info)
		_take_claim_token(info)
		var intro: Variant = info.get("intro_left", 0.0)
		_intro_left = clampf(float(intro), 0.0, 10.0) if (intro is float or intro is int) else 0.0
	else:
		_intro_left = 0.0
	_lane_local = false
	if is_coop() and info.has("lane") and not resync:
		_start_local_lane(info.get("lane", null))


# A different hash means that this client has other moves or numbers than the server, usually an outdated cached page. Warn once
# and continue, since the server decides anyway. Older servers send no hash.
func _check_config_hash(v: Variant) -> void:
	if not v is String or str(v) == "":
		return
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	if not _config.has_method("fingerprint"):
		return
	var local: String = str(_config.fingerprint())
	var mismatch: bool = local != str(v)
	if mismatch and not config_mismatch:
		push_warning("RemoteSession: battle config differs from server (local %s, server %s); reload to update" % [local, str(v)])
	config_mismatch = mismatch


# Stores the claim once per token. The record is {room_id, battle_id, seat, difficulty, claim_token}.
# Never write the token to logs, sessionStorage, URLs or ticket records.
func _take_claim_token(info: Dictionary) -> void:
	var token := AppSettings.claim_token_of(info.get("claim_token", ""))
	if token == "" or token == _claim_token:
		return
	_claim_token = token
	var d := AppSettings.difficulty_of(info.get("difficulty", ""))
	if d != "":
		difficulty = d
	var rec := {"room_id": room_id, "battle_id": AppSettings.str_of(info.get("battle_id", "")), "seat": seat,
		"difficulty": difficulty, "claim_token": token}
	CoopClaims.stash_claim(progress, rec)


# When `encounter` is present it wins, and null clears it. When it is missing the known value stays, because some servers send
# it only with start.
func _note_coop_fields(src: Dictionary) -> void:
	var d := AppSettings.difficulty_of(src.get("difficulty", ""))
	if d != "":
		difficulty = d
		if difficulty_pending == d:
			difficulty_pending = ""
	if src.has("encounter"):
		encounter = CoopClaims.sanitize_encounter(src.get("encounter", null))


# Co-op rooms only, and only for this room and seat. After a reconnect the result carries the token, as start may have been
# missed.
func _on_coop_result(result: Dictionary, token: String = "") -> void:
	if not is_coop():
		return
	var rid: String = AppSettings.str_of(result.get("room_id", ""))
	if rid != "" and room_id != "" and rid != room_id:
		return
	var rseat: String = AppSettings.str_of(result.get("seat", ""))
	if rseat != "" and seat != "" and rseat != seat:
		return
	if AppSettings.claim_token_of(token) != "" and token != _claim_token:
		_take_claim_token({"claim_token": token, "difficulty": result.get("difficulty", ""), "battle_id": result.get("battle_id", "")})
	coop_claims.api = api
	coop_claims.progress = progress
	coop_claims.handle_result(result, _claim_token)


func _on_server_error(code: String, _message: String = "") -> void:
	if is_coop() and AppSettings.reason_of(code) == "encounter_unavailable":
		coop_notice = "encounter_unavailable"
		room_changed.emit(room)


# Host only, before the battle. Sends nothing when the difficulty is unchanged. Returns false when it could not be sent.
func change_difficulty(new_difficulty: String) -> bool:
	var d := AppSettings.difficulty_of(new_difficulty)
	if not is_coop() or not is_host_seat(seat) or d == "":
		return false
	if d == difficulty and difficulty_pending == "":
		return true
	if not socket.has_method("send_set_difficulty") or socket.send_set_difficulty(d) < 0:
		difficulty_change_rejected.emit("disconnected")
		return false
	difficulty_pending = d
	room_changed.emit(room)
	return true


func change_team(team_ids: Array) -> bool:
	var checked := AppSettings.normalize_coop_team(team_ids)
	if checked.is_empty() or phase != PHASE_LOBBY or not socket.has_method("send_set_team"):
		return false
	if socket.send_set_team(checked) < 0:
		return false
	_team_pending = checked.duplicate()
	return true


# Host only, before a battle or after one has finished; the server then draws new opponents.
func can_change_difficulty() -> bool:
	if not is_coop() or not is_host_seat(seat):
		return false
	var rs := get_room_state()
	if rs == "finished":
		# Without the teammate there will be no further battle in this room.
		for s in get_seat_ids():
			if not AppSettings.to_bool(get_seat_info(s).get("joined", true), true):
				return false
		return (phase == PHASE_BATTLE or phase == PHASE_LOBBY) and not is_draining()
	return phase == PHASE_LOBBY and (is_waiting_state(rs) or is_full_state(rs) or rs == "ready" or rs == "countdown")


func _on_coop_claims_changed() -> void:
	coop_reward_changed.emit()


# For the retry button after a failed write.
func retry_coop_reward() -> void:
	coop_claims.progress = progress
	coop_claims.retry()


# Egg progress or the egg received, in the current language.
func get_coop_reward_text() -> String:
	return CoopClaims.state_text(coop_claims)


# --- Co-op lane (docs/coop_local_lanes.md) ---

func is_lane_local() -> bool:
	return _lane_local


# Builds the battle from the server's seed and parameters. If they are invalid or the local battle config differs, declines, and
# the server returns to snapshots at once.
func _start_local_lane(wire: Variant) -> void:
	var spec := CoopLane.from_wire(wire)
	if spec.is_empty() or config_mismatch or _coop_spectating:
		socket.send_lane_progress({"tick": 0, "decline": true, "match_seq": maxi(0, _match_seq)})
		return
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	sim = CoopLane.build(_config, spec)
	_lane_local = true
	_lane_acc = 0.0
	_lane_progress_left = 0.0
	_lane_over_sent = false
	lane_fallback_reason = ""
	_pending_supports.clear()
	_new_match_pending = false
	_last_snapshot_tick = 0
	socket.awaiting_snapshot = false
	_events.clear()
	_collect_lane_events()
	_lane_hash_tick = 0
	_lane_hash = sim.state_hash()
	_send_lane_progress()
	if phase != PHASE_BATTLE:
		_set_phase(PHASE_BATTLE)
	else:
		sim_changed.emit()


# Stands still during the VS intro, while a seat is disconnected and while offline, just as on the server.
func _update_local_lane(delta: float) -> void:
	if sim == null or phase != PHASE_BATTLE:
		return
	var frozen: bool = _intro_left > 0.0 or _peer_grace >= 0.0 or not socket.is_online()
	if not frozen and not bool(sim.is_over):
		_lane_acc += delta
		var steps := 0
		_lane_acc = minf(_lane_acc, LANE_MAX_BACKLOG)
		while _lane_acc >= sim.tick_delta and steps < LANE_MAX_STEPS and not bool(sim.is_over):
			sim.step()
			_lane_acc -= sim.tick_delta
			steps += 1
			if int(sim.tick) % LANE_HASH_EVERY == 0 or bool(sim.is_over):
				_lane_hash_tick = int(sim.tick)
				_lane_hash = sim.state_hash()
			# Same order as on the server: hash, then the teammate's support, then the player's own cards (played after the step).
			if _pending_supports.has(int(sim.tick)):
				for item in _pending_supports[int(sim.tick)]:
					sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
				_pending_supports.erase(int(sim.tick))
		_collect_lane_events()
	_lane_progress_left -= delta
	if _lane_progress_left <= 0.0 or (bool(sim.is_over) and not _lane_over_sent):
		_send_lane_progress()


func _send_lane_progress() -> void:
	var msg := {"tick": int(sim.tick), "match_seq": maxi(0, _match_seq)}
	if _lane_hash_tick >= 0:
		msg["hash_tick"] = _lane_hash_tick
		msg["hash"] = _lane_hash
	if bool(sim.is_over):
		msg["over"] = true
	if socket.send_lane_progress(msg):
		# Repeat "over" every second in case one is rate-limited. match_seq keeps a late one away from the next battle.
		_lane_progress_left = LANE_OVER_RESEND if bool(sim.is_over) else LANE_PROGRESS_INTERVAL
		_lane_hash_tick = -1
		if bool(sim.is_over):
			_lane_over_sent = true


# Applies the card at once, as in solo play (the core reports a refusal itself), then sends it with its tick for the replay.
# Not possible offline: the server would miss the input and the two battles would diverge.
func _play_local_card(card_id: String, target: Dictionary) -> void:
	if not socket.is_online():
		_push_reject(card_id, "disconnected")
		return
	if _peer_grace >= 0.0:
		_push_reject(card_id, "paused")   # the lane stands still, on the server too
		return
	if _intro_left > 0.0 or bool(sim.is_over):
		return
	var at_tick := int(sim.tick)
	if sim.play_card(viewer_side, card_id, target):
		socket.send_lane_input(card_id, target, at_tick, maxi(0, _match_seq))
	_collect_lane_events()


func _collect_lane_events() -> void:
	for ev in sim.drain_events():
		var e: Dictionary = ev
		# One finished lane does not end the co-op battle; the room state "finished" does.
		if str(e.get("type", "")) == "battle_ended" and is_coop() and get_room_state() == "playing":
			continue
		_events.append(e)


# Must lie after the current tick: a card may already have been played on this one, in a different order than on the server.
# When it is too late, decline the lane, and the server takes over and applies the support itself.
func _on_lane_support(at_tick: int, kind: String, unit_id: String, seq: int) -> void:
	if not _lane_local or sim == null or (seq >= 0 and _match_seq >= 0 and seq != _match_seq):
		return
	if at_tick <= int(sim.tick):
		socket.send_lane_progress({"tick": int(sim.tick), "decline": true, "match_seq": maxi(0, _match_seq)})
		return
	if not _pending_supports.has(at_tick):
		_pending_supports[at_tick] = []
	(_pending_supports[at_tick] as Array).append({"kind": kind, "unit_id": unit_id})


# --- Co-op support in a deciding battle ---

# This player lost the first round and is watching the teammate's deciding battle.
func is_supporting() -> bool:
	return is_coop() and phase == PHASE_BATTLE and _coop_spectating and int(room.get("coop_round", 0)) == 2 \
		and get_room_state() == "playing" and sim != null and "support" in sim and (sim.support as Dictionary).has("player")


# {pokeballs, progress, max} or {}
func get_support_state() -> Dictionary:
	if not is_supporting():
		return {}
	var st: Dictionary = sim.support["player"]
	var pb: Dictionary = sim.config.section("resources").get("pokeballs", {}) if sim.config != null else {}
	return {"pokeballs": int(st.get("pokeballs", 0)), "progress": float(st.get("progress", 0.0)), "max": int(pb.get("max", 5))}


# [{unit_id, creature_id, alive, cooldown, on_field}]
func get_support_guests() -> Array:
	var out: Array = []
	if not is_supporting():
		return out
	for uid in (sim.guests.get("player", []) as Array):
		var u = sim.units.get(str(uid))
		if u == null:
			continue
		out.append({"unit_id": str(uid), "creature_id": str(u.creature_id), "alive": bool(u.is_alive()),
			"cooldown": float(u.partner_cooldown), "on_field": bool(u.is_on_field())})
	return out


# {ok, reason}. A first check on the mirror; the server decides on the real state of the lane.
func can_send_support(kind: String, unit_id: String = "") -> Dictionary:
	if not is_supporting():
		return {"ok": false, "reason": "not_supporting"}
	if not socket.is_online():
		return {"ok": false, "reason": "disconnected"}
	if _intro_left > 0.0 or _peer_grace >= 0.0:
		return {"ok": false, "reason": "not_playing"}
	return sim.can_support("player", kind, unit_id)


func send_support(kind: String, unit_id: String = "") -> bool:
	var check := can_send_support(kind, unit_id)
	if not bool(check.get("ok", false)):
		support_rejected.emit(str(check.get("reason", "rejected")))
		return false
	var seq: int = socket.send_support(kind, unit_id)
	if seq < 0:
		support_rejected.emit("disconnected")
		return false
	_support_seqs[seq] = true
	return true


# The server took the lane back because of a differing hash, too much delay or a refused input. Follow snapshots from here.
func _on_lane_mode_changed(mode_name: String, reason: String, seq: int) -> void:
	if mode_name != "server" or not _lane_local or (seq >= 0 and _match_seq >= 0 and seq != _match_seq):
		return
	_lane_local = false
	lane_fallback_reason = reason
	_pending_supports.clear()
	_discard_sim_events()
	_events.clear()


# --- Co-op VS intro ---

func get_intro_left() -> float:
	return _intro_left if phase == PHASE_BATTLE else 0.0


# For battle_hud.set_vs_intro: AI trainer at the top, the player who fights at the bottom.
func get_vs_info() -> Dictionary:
	if not is_coop():
		return {}
	var rnd := int(room.get("coop_round", 0))
	var lane_seat := str(room.get("coop_survivor", "")) if rnd == 2 else seat
	var trainer := "2" if (rnd == 2 and lane_seat == "s0") or (rnd != 2 and lane_seat == "s1") else "1"
	var caption := Loc.t("battle.vs.caption", {"difficulty": CoopClaims.difficulty_name(difficulty)})
	if rnd == 2:
		caption = Loc.t("battle.vs.caption_watch" if _coop_spectating else "battle.vs.caption_decider")
	return {"top": CoopClaims.encounter_npc(encounter), "top_sub": Loc.t("battle.vs.trainer", {"number": trainer}),
		"bottom": Loc.t("battle.vs.mate" if lane_seat != seat else "battle.vs.you"), "bottom_sub": "", "caption": caption}


# --- Co-op difficulty and encounter ---

func get_difficulty() -> String:
	return difficulty


# {} before the battle.
func get_encounter() -> Dictionary:
	return encounter.duplicate()


func has_encounter() -> bool:
	return not encounter.is_empty()


# Difficulty, plus the trainer's name once known.
func get_encounter_title() -> String:
	return CoopClaims.encounter_title(difficulty, encounter)


# Used by battle_screen; get_stage_name is the older name.
func get_encounter_name() -> String:
	return get_encounter_title()


func get_stage_name() -> String:
	return get_encounter_title()


# Family ids. Falls back to the local team for this seat.
# The AI teams are public during planning, once both players are in the room.
func get_seat_roster(which_seat: String) -> Array:
	var info := get_seat_info(which_seat)
	for k in ["roster", "team"]:
		var v: Variant = info.get(k, null)
		if v is Array:
			var out: Array = []
			for item in v as Array:
				var id := AppSettings.str_of(item)
				if id != "":
					out.append(id)
			return out
	if which_seat == seat:
		return local_team.duplicate()
	return []


func roster_text(roster: Array) -> String:
	return CoopClaims.family_names(progress, roster)


func _begin_new_match() -> void:
	_new_match_pending = true
	_result_shown = false
	_claim_token = ""
	if coop_claims != null:
		coop_claims.reset_view()
	_synth_result = {}
	_card_by_seq.clear()
	_local_rejects.clear()
	_server_rejects.clear()


# Returns true when the number changed. Ignores missing or malformed values.
func _note_match_seq(v: Variant) -> bool:
	if not (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT):
		return false
	var n := AppSettings.to_int(v, -1)
	if n < 0:
		return false
	var changed := _match_seq >= 0 and n != _match_seq
	_match_seq = n
	return changed


func _on_snapshot(tick: int, state: Dictionary) -> void:
	if phase == PHASE_ERROR or phase == PHASE_ENDED:
		return
	if _lane_local:
		return   # the lane runs here; lane_mode arrives before snapshots matter again
	_resync_same_match = false
	var resync := _resyncing
	_resyncing = false
	var before := _team_total_hp() if _show_reconnect_summary and sim != null else Vector2i(-1, -1)
	# The tick went back, so this is a new battle whose start was missed or taken for a repeated one.
	if sim != null and not _new_match_pending and _last_snapshot_tick >= 0 and tick < _last_snapshot_tick:
		_begin_new_match()
	_last_snapshot_tick = tick
	var started_new := _new_match_pending   # the room may still say finished from the last battle
	if sim == null or _new_match_pending:
		sim = _make_sim()
		_discard_sim_events()
		sim.load_snapshot(state)
		_discard_sim_events()
		_events.clear()
		_new_match_pending = false
		if phase != PHASE_BATTLE:
			_set_phase(PHASE_BATTLE)
		else:
			sim_changed.emit()
	else:
		var was_over := _sim_over()
		sim.load_snapshot(state)
		_discard_sim_events()
		# The battle ended while offline and its event came before the snapshot, so it was dropped. Make one up for the result panel.
		if resync and not was_over and _sim_over():
			_synth_battle_ended(AppSettings.str_of(_sim_field("winner", "")), AppSettings.reason_of(_sim_field("end_reason", "")), AppSettings.team_of_result(_sim_field("winner_team", "")))
	# After a forfeit the server's snapshot still says not over. Keep the mirror's end state.
	if _result_shown and not _synth_result.is_empty() and not _sim_over():
		_apply_result_to_mirror(_synth_result)
	# The room is finished but the snapshot is not, e.g. after a forfeit: use the room's result.
	if get_room_state() == "finished" and not started_new:
		_synth_result_from_room()
	if _show_reconnect_summary and phase == PHASE_BATTLE and get_room_state() == "playing":
		_show_reconnect_summary = false
		var after := _team_total_hp()
		reconnect_summary.emit({"seconds": int(_sim_field("elapsed", 0.0)),
			"our_loss": maxi(0, before.x - after.x) if before.x >= 0 else -1,
			"their_loss": maxi(0, before.y - after.y) if before.y >= 0 else -1})
	_refresh_banner()


func _team_total_hp() -> Vector2i:
	if not sim is BattleSim:
		return Vector2i(-1, -1)
	var mine := get_my_team()
	var ours := 0
	var theirs := 0
	for unit in sim.units.values():
		if "guests" in sim and sim.is_guest(str(unit.id)):
			continue   # guest units of a deciding battle are not team members
		var hp := maxi(0, int(unit.hp))
		if str(unit.team) == mine:
			ours += hp
		else:
			theirs += hp
	return Vector2i(ours, theirs)


func _on_events(_tick: int, events: Array) -> void:
	if sim == null or phase != PHASE_BATTLE or _lane_local:
		return
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		if str(e.get("type", "")) == "battle_ended":
			if is_coop() and get_room_state() == "playing":
				continue # A lane is complete; the shared challenge is not settled yet.
			if _result_shown:
				continue   # already made up from the room result or a snapshot
			_result_shown = true
		if str(e.get("type", "")) == "card_rejected" and str(e.get("side", "")) == viewer_side:
			var cid: String = str(e.get("card_id", ""))
			# The ack came first and has already produced this rejection.
			if _recent(_local_rejects, cid):
				_local_rejects.erase(cid)
				continue
			_server_rejects[cid] = socket.now()
			last_reject_reason = str(e.get("reason", ""))
		_events.append(e)


# The server answers a refused card only with ok: false, so make up a card_rejected for the HUD: it shows the reason and returns
# the card. At most one per seq, and none if the server sent its own for that card. Expired ("timeout") and undelivered
# ("disconnected") plays come through here too; the socket swallows their late acks.
func _on_ack(seq: int, ok: bool, reason: String, intent: String) -> void:
	if intent == "lane_input":
		return   # already applied locally; a failed replay arrives as lane_mode
	if intent == "support":
		if _support_seqs.has(seq):
			_support_seqs.erase(seq)
			if not ok:
				support_rejected.emit(reason if reason != "" else "rejected")
		return
	# Refresh after clearing the pending mark. An ack repeated after a reconnect is not followed by a room message, and the button
	# would stay disabled.
	if intent == "rematch":
		var was_continue: bool = seq == _continue_seq
		if was_continue:
			_continue_seq = -1
		if not ok:
			rematch_rejected.emit(reason)
		if was_continue:
			room_changed.emit(room)
		return
	if intent == "select_opponent":
		if seq == _continue_seq:
			_continue_seq = -1
		if not ok:
			opponent_select_rejected.emit(reason if reason != "" else "rejected")
		room_changed.emit(room)
		return
	if intent == "set_difficulty":
		difficulty_pending = ""
		if not ok:
			difficulty_change_rejected.emit(reason if reason != "" else "rejected")
		room_changed.emit(room)
		return
	if intent == "set_team":
		if ok:
			local_team = _team_pending.duplicate()
		else:
			team_change_rejected.emit(reason if reason != "" else "rejected")
		_team_pending.clear()
		return
	if intent != "play_card" or not _card_by_seq.has(seq):
		return
	var card_id: String = str(_card_by_seq[seq])
	_card_by_seq.erase(seq)
	if ok:
		return
	last_reject_reason = reason
	if _recent(_server_rejects, card_id):
		_server_rejects.erase(card_id)
		return
	_push_reject(card_id, reason)


func _on_peer_paused(p_seat: String, grace_left: float) -> void:
	if p_seat != seat:
		_peer_grace = grace_left
		_pause_seat = p_seat
		_refresh_banner()


func _on_peer_resumed() -> void:
	_peer_grace = -1.0
	_pause_seat = ""
	_refresh_banner()


func _on_fatal_error(code: String, message: String) -> void:
	_continue_seq = -1
	if code == "room_closed":
		_fail(_closed_code(str(socket.fatal_reason)), message)
		return
	_fail(code, message)


func _on_connection_lost() -> void:
	_continue_seq = -1
	_fail("connection_lost", "could not reconnect")


func _on_team_ping(sender: String, kind: String) -> void:
	team_ping_received.emit(sender, kind)


func _on_socket_state(_state: int) -> void:
	_refresh_banner()
	room_changed.emit(room)


# --- Internals ---

func _set_busy(key: String) -> void:
	busy_key = key
	error_code = ""
	error_message = ""
	_set_phase(PHASE_CONNECTING)


func _set_phase(p: String) -> void:
	if phase == p:
		return
	phase = p
	phase_changed.emit(p)


func _fail(code: String, message: String) -> void:
	if phase == PHASE_ENDED or phase == PHASE_ERROR:
		return
	var c: String = code if code != "" else "http_error"
	if c in ROOM_ENDED_CODES:
		_clear_ticket()
	_fail_keep_ticket(c, message)


func _fail_keep_ticket(code: String, message: String) -> void:
	if phase == PHASE_ENDED or phase == PHASE_ERROR:
		return
	error_code = code if code != "" else "http_error"
	error_message = message
	socket.close()
	if error_code in DEAD_SEAT_CODES:
		AppSettings.clear_credentials(bridge)
	_set_phase(PHASE_ERROR)
	failed.emit(error_code, message)


# Sets the local expiry to now + ttl, but only while the record holds this seat's ticket.
func _touch_ticket() -> void:
	_ticket_refresh_left = TICKET_REFRESH_SECONDS
	if _ticket == "":
		return
	var rec := AppSettings.peek_resume_ticket(bridge, room_id, seat)
	if rec.is_empty() or str(rec["resume_ticket"]) != _ticket:
		return
	rec["expires_at"] = _now_unix() + _ticket_ttl
	AppSettings.save_resume_ticket(bridge, rec)


# Deletes tickets of this room. seat_only limits it to this seat's own ticket, for leaving; when the room has ended all of
# them are void.
func _clear_ticket(seat_only: bool = false) -> void:
	if room_id != "":
		if seat_only:
			# Without a known ticket, room and seat decide.
			AppSettings.clear_resume_ticket(bridge, room_id, _ticket, seat if seat != "" else _ticket_seat)
		else:
			AppSettings.clear_resume_ticket(bridge, room_id)
	elif _ticket_used != "":
		AppSettings.clear_resume_ticket(bridge, "", _ticket_used)


func _shutdown() -> void:
	socket.close()
	AppSettings.clear_credentials(bridge)
	_events.clear()


func _now_unix() -> float:
	if clock_unix.is_valid():
		return float(clock_unix.call())
	return AppSettings.unix_now()


# server_update and host_left have texts of their own; everything else is room_closed.
static func _closed_code(reason: String) -> String:
	match reason:
		SERVER_UPDATE_REASON:
			return SERVER_UPDATE_CODE
		HOST_LEFT_REASON:
			return HOST_LEFT_CODE
	return "room_closed"


func _sim_over() -> bool:
	return sim != null and AppSettings.to_bool(_sim_field("is_over", false))


func _sim_field(field: String, default: Variant) -> Variant:
	if sim == null or not (field in sim):
		return default
	return sim.get(field)


# After a forfeit the server sends no battle_ended, so the mirror never ends. Use room.result.
func _synth_result_from_room() -> void:
	if _result_shown or phase != PHASE_BATTLE or sim == null or (_sim_over() and not is_coop()):
		return
	var r := get_result()
	if r.is_empty():
		return
	var wt: String = AppSettings.team_of_result(r.get("winner_team", ""))
	var winner: String = AppSettings.str_of(r.get("winner_side", ""))
	if is_team_mode() and wt != "":
		winner = wt
	elif winner == "":
		if wt == "draw":
			winner = "draw"
		elif wt != "":
			for s in get_seat_ids():
				if get_seat_team(s) == wt:
					winner = get_seat_side(s)
					break
		else:
			var ws: String = AppSettings.str_of(r.get("winner_seat", ""))
			winner = get_seat_side(ws) if ws != "" else "draw"
	_synth_battle_ended(winner, AppSettings.reason_of(r.get("reason", "")), wt)


# Also written to the mirror, so that a HUD bound later shows the result as well.
func _synth_battle_ended(winner: String, reason: String, winner_team: String) -> void:
	if _result_shown or sim == null:
		return
	_result_shown = true
	_synth_result = {"winner": winner, "end_reason": reason, "winner_team": winner_team}
	_apply_result_to_mirror(_synth_result)
	var ev := {"type": "battle_ended", "winner": winner, "reason": reason, "winner_team": winner_team,
		"time": AppSettings.to_float(_sim_field("elapsed", 0.0)), "tick": AppSettings.to_int(_sim_field("tick", 0)), "synthetic": true}
	_events.append(ev)


func _apply_result_to_mirror(r: Dictionary) -> void:
	if sim == null:
		return
	for pair in [["is_over", true], ["winner", r.get("winner", "")], ["end_reason", r.get("end_reason", "")], ["winner_team", r.get("winner_team", "")]]:
		if str(pair[0]) in sim:
			sim.set(str(pair[0]), pair[1])


# is_host in the room state wins over the seat name.
func _seat_is_host_id(which_seat: String) -> bool:
	if which_seat == "":
		return false
	var info := get_seat_info(which_seat)
	if info.has("is_host"):
		return AppSettings.to_bool(info["is_host"])
	return which_seat == "s0" or which_seat == "host"


static func _close_reason(r: Dictionary) -> String:
	for k in ["close_reason", "closed_reason", "reason"]:
		var v: String = AppSettings.reason_of(r.get(k, ""))
		if v != "":
			return v
	return ""


func _make_sim():
	if sim_factory.is_valid():
		return sim_factory.call()
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	var match_info := build_match_info()
	if match_info.is_empty() or not _sim_accepts_match():
		return BattleSim.new(_config, 1)
	return BattleSim.new(_config, 1, {}, match_info)


# `match` argument for the mirror. {} for 1v1. 2v2 lists side, team and roster per seat; the next snapshot replaces the units.
# Co-op mirrors the 1v1 battle this client is watching.
func build_match_info() -> Dictionary:
	if not is_team_mode():
		return {}
	if is_coop() and int(room.get("coop_round", 0)) > 0:
		var lane_seat := str(room.get("coop_survivor", "")) if int(room.get("coop_round", 0)) == 2 else seat
		var bot_seat := "b2" if (int(room.get("coop_round", 0)) == 2 and lane_seat == "s0") or (int(room.get("coop_round", 0)) == 1 and lane_seat == "s1") else "b1"
		return {"mode": "1v1", "seats": [
			{"side": "player", "team": "A", "roster": get_seat_roster(lane_seat)},
			{"side": "opponent", "team": "B", "roster": get_seat_roster(bot_seat)}]}
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	var rosters: Dictionary = _config.section("room_rosters")
	var teams_cfg: Dictionary = _config.section("teams")
	var seats_out: Array = []
	var ids: Array[String] = get_seat_ids()
	ids.append_array(get_bot_seat_ids())
	for s in ids:
		var s_side := get_seat_side(s)
		var s_team := get_seat_team(s)
		var roster: Variant = _known_roster(get_seat_roster(s))
		if (roster as Array).is_empty():
			roster = rosters.get(s_side, rosters.get(s_team, null))
		if not roster is Array:
			roster = teams_cfg.get(s_side, teams_cfg.get("player" if s_team == "A" else "opponent", []))
		seats_out.append({"side": s_side, "team": s_team, "roster": (roster as Array).duplicate()})
	return {"mode": AppSettings.MODE_2V2, "seats": seats_out}


# [] when any id is unknown, because the core rejects such a match. The snapshot then replaces the default roster.
func _known_roster(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if _config.creature(str(id)).is_empty():
			return []
		out.append(str(id))
	return out


static func _sim_accepts_match() -> bool:
	var script: Script = BattleSim
	for m in script.get_script_method_list():
		if str(m.get("name", "")) == "_init":
			var args: Variant = m.get("args", [])
			return args is Array and (args as Array).size() >= 4
	return false


func _discard_sim_events() -> void:
	if sim != null and sim.has_method("drain_events"):
		sim.drain_events()


func _push_reject(card_id: String, reason: String) -> void:
	last_reject_reason = reason
	if sim == null:
		return
	_local_rejects[card_id] = socket.now()
	_events.append({"type": "card_rejected", "side": viewer_side, "card_id": card_id, "reason": reason,
		"time": float(sim.elapsed), "tick": int(sim.tick)})


# Also drops expired entries.
func _recent(table: Dictionary, card_id: String) -> bool:
	var now: float = socket.now()
	for k in table.keys():
		if now - float(table[k]) > REJECT_DEDUPE_SECONDS:
			table.erase(k)
	return table.has(card_id)


func _refresh_banner() -> void:
	var b := _compute_banner()
	var key: String = str(b[0])
	var params: Dictionary = b[1]
	if key != _banner_key or params != _banner_params:
		_banner_key = key
		_banner_params = params
		banner_changed.emit(get_banner())


# [text key, params]; "" for no banner. get_banner replaces who_seat with a name.
func _compute_banner() -> Array:
	if phase != PHASE_BATTLE:
		return ["", {}]
	if not socket.is_online():
		return ["banner.reconnecting", {}]
	if socket.awaiting_snapshot:
		return ["banner.syncing", {}]
	var team_mode := is_team_mode()
	var rs := get_room_state()
	if _peer_grace >= 0.0:
		if team_mode:
			if _pause_seat != "":
				return ["banner.player_disconnected_grace", {"who_seat": _pause_seat, "seconds": ceili(_peer_grace)}]
			return ["banner.someone_disconnected_grace", {"seconds": ceili(_peer_grace)}]
		return ["banner.opponent_disconnected_grace", {"seconds": ceili(_peer_grace)}]
	var others: Array[String] = []
	for s in get_seat_ids():
		if s != seat:
			others.append(s)
	match rs:
		"playing":
			if is_coop() and int(room.get("coop_round", 0)) == 1 and (room.get("coop_outcomes", {}) as Dictionary).has(seat):
				return ["banner.coop_lane_waiting", {}]
			for s in others:
				if not AppSettings.to_bool(get_seat_info(s).get("connected", true), true):
					if team_mode:
						return ["banner.player_disconnected", {"who_seat": s}]
					return ["banner.opponent_disconnected", {}]
			if is_draining():
				return ["banner.server_update_soon", {}]
			# Own team fainted while the teammate goes on.
			if is_spectating():
				return ["banner.coop_spectating", {}]
		"countdown":
			return ["banner.rematch_in", {"seconds": maxi(1, ceili(_countdown_left))}]
		"closed":
			return ["banner.room_closed", {}]
		"finished":
			for s in others:
				if not AppSettings.to_bool(get_seat_info(s).get("joined", true), true):
					return ["banner.player_left" if team_mode else "banner.rival_left", {}]
			if is_draining():
				return ["banner.server_update_soon", {}]
			var votes := get_rematch_votes()
			var mine := AppSettings.to_bool(votes.get(seat, false), false)
			var total := get_seat_ids().size()
			var count := count_rematch_votes()
			# In co-op this vote means "continue", not "rematch".
			if is_coop():
				if mine and count < total:
					return ["banner.coop_waiting_continue", {}]
				if not mine and count > 0:
					return ["banner.coop_partner_continue", {}]
			elif team_mode:
				if mine and count < total:
					return ["banner.waiting_rematch_all", {"votes": count, "total": total}]
				if not mine and count > 0:
					return ["banner.others_want_rematch", {"votes": count, "total": total}]
			else:
				var theirs := count - (1 if mine else 0) > 0
				if mine and not theirs:
					return ["banner.waiting_rematch", {}]
				if theirs and not mine:
					return ["banner.rival_wants_rematch", {}]
	return ["", {}]


# --- Co-op rewards, shared by the session and the collection at startup ---
# Turns coop_result into rewards: settle through the progress service, then acknowledge to the server.
#
# The progress service alone decides on rewards; its methods are looked up by name:
#   remember_coop_claim(record)       keeps the claim when the battle starts
#   pending_coop_claims()             [{claim_token, settled, created_at_utc}]; settled ones only lack the acknowledgement
#   settle_coop(result + claim_token) idempotent per battle; returns {ok, error, retryable, won, already, mark_gained, egg, ...}
#   ack_coop_claim(claim_token)       deletes the claim after the server has acknowledged
#
# state: "" none; "settling"; "settled" new progress was stored; "already" stored before; "retry" the write failed;
#   "lost"; "forfeit" disconnected or left; "ineligible" does not count; "aborted" by the server; "unavailable" no local progress.
class CoopClaims extends RefCounted:
	signal changed()

	const STASH_METHOD := "remember_coop_claim"
	const PENDING_METHOD := "pending_coop_claims"
	const DROP_METHOD := "ack_coop_claim"
	const SETTLE_METHOD := "settle_coop"
	# Older way for callers to detect support.
	const PENDING_METHODS: Array[String] = ["pending_coop_claims"]
	# Reasons that mean a forfeit by this seat or its teammate. knockout and time_limit are battles fought to the end.
	const FORFEIT_REASONS: Array[String] = ["forfeit", "left", "leave", "disconnected", "teammate_forfeit"]
	# The server has no such claim, so delete it locally.
	const DEAD_CLAIM_CODES: Array[String] = ["claim_not_found", "bad_request"]
	const NO_REWARD_STATES: Array[String] = ["lost", "forfeit", "ineligible", "aborted"]
	# A 404 may only mean that the battle is still running, so the claim is kept this long (seconds). That is longer than any battle,
	# so afterwards the server must have lost it.
	const CLAIM_GIVE_UP_SECONDS := 7200.0
	const MARKS_PER_EGG := 3
	const TIER_STARS := {"common": 1, "uncommon": 2, "rare": 3, "legendary": 4, "commemorative": 1}

	var api = null
	var progress = null
	var state := ""
	var rewards: Variant = null      # return value of settle_coop, for display only
	var error := ""
	var difficulty := ""
	var settled_count := 0       # results that brought new progress
	var waiting_count := 0       # claims that could not be collected yet
	var _retry_result: Dictionary = {}
	var _retry_token := ""
	var _done: Dictionary = {}       # result key -> true once stored
	var _acked: Dictionary = {}      # claim_token -> true once an ack was sent
	var _inflight: Dictionary = {}   # claim_token -> true while its result is being fetched
	var _created: Dictionary = {}    # claim_token -> Unix seconds when it was stored, -1 when unknown
	var clock_unix: Callable         # () -> Unix seconds (UTC); system time when not set

	func _init(p_api = null, p_progress = null) -> void:
		api = p_api
		progress = p_progress

	# Resets the display for a new battle. Stored claims are kept.
	func reset_view() -> void:
		if state == "" and rewards == null:
			return
		state = ""
		rewards = null
		error = ""
		_retry_result = {}
		_retry_token = ""
		changed.emit()

	func can_retry() -> bool:
		return state == "retry" and not _retry_result.is_empty()

	# result comes from the socket or from /api/coop/result; token may be empty. Losses are settled too.
	# Acknowledges only after a successful write.
	func handle_result(result: Dictionary, token: String) -> void:
		var key := result_key(result)
		if key != "" and _done.has(key):
			_ack(token)
			return
		difficulty = AppSettings.difficulty_of(result.get("difficulty", ""))
		var outcome := classify(result)
		if progress == null or not (progress as Object).has_method(SETTLE_METHOD):
			if outcome == "win":
				# No ack: the server keeps the result until it can be stored.
				_set_state("unavailable", null, "progress_unavailable")
				return
			# Nothing to store: explain why and acknowledge.
			if key != "":
				_done[key] = true
			_set_state(outcome, null, "")
			_ack(token)
			return
		_settle(result, token)

	func retry() -> void:
		if not can_retry():
			return
		_settle(_retry_result, _retry_token)

	# claims: tokens or {claim_token, settled}. Fetches and settles open ones; settled ones only need the ack.
	func reclaim(claims: Array) -> void:
		for c in claims:
			var token := AppSettings.claim_token_of((c as Dictionary).get("claim_token", "") if c is Dictionary else c)
			if token == "" or _inflight.has(token):
				continue
			if c is Dictionary and AppSettings.to_bool((c as Dictionary).get("settled", false)):
				_ack(token)
				continue
			_created[token] = _parse_utc((c as Dictionary).get("created_at_utc", "")) if c is Dictionary else -1.0
			if api == null or not api.has_method("coop_result"):
				waiting_count += 1
				continue
			_inflight[token] = true
			api.coop_result(token, _on_reclaimed.bind(token))

	func _on_reclaimed(res: Dictionary, token: String) -> void:
		_inflight.erase(token)
		if bool(res.get("ok", false)):
			var data: Variant = res.get("data", {})
			var d: Dictionary = data if data is Dictionary else {}
			var inner: Variant = d.get("result", null)
			handle_result(inner as Dictionary if inner is Dictionary else d, token)
			return
		var code := str(res.get("error", ""))
		if code == "bad_request" or (code == "claim_not_found" and _claim_too_old(token)):
			drop_claim(progress, token)
			return
		waiting_count += 1
		changed.emit()

	# True when the age is unknown or above CLAIM_GIVE_UP_SECONDS.
	func _claim_too_old(token: String) -> bool:
		var at := float(_created.get(token, -1.0))
		if at < 0.0:
			return true
		var now := float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()
		return now - at >= CLAIM_GIVE_UP_SECONDS

	static func _parse_utc(v: Variant) -> float:
		var t := AppSettings.str_of(v)
		if t.length() < 19:
			return -1.0
		var unix := Time.get_unix_time_from_datetime_string(t.trim_suffix("Z"))
		return float(unix) if unix > 0 else -1.0

	func _settle(result: Dictionary, token: String) -> void:
		var key := result_key(result)
		var outcome := classify(result)
		_set_state("settling", null, "")
		# The token lets the progress service mark its claim as settled. Never log it.
		var payload := result.duplicate(true)
		payload.erase("t")
		if AppSettings.claim_token_of(token) != "":
			payload["claim_token"] = token
		var raw: Variant = (progress as Object).call(SETTLE_METHOD, payload)
		var res: Dictionary = raw if raw is Dictionary else {}
		if not AppSettings.to_bool(res.get("ok", false)):
			var code := AppSettings.reason_of(res.get("error", ""))
			if outcome != "win":
				# No reward was at stake, so only show the result. Without an ack the claim is collected later.
				_set_state(outcome, null, code)
				return
			_retry_result = result.duplicate(true)
			_retry_token = token
			_set_state("retry", null, code if code != "" else "write_failed")
			return
		_retry_result = {}
		_retry_token = ""
		if key != "":
			_done[key] = true
		var why := AppSettings.reason_of(res.get("reason", ""))
		var sm := reward_summary(res)
		var already := AppSettings.to_bool(res.get("already", res.get("already_settled", false)))
		var fresh := (int(sm["marks"]) > 0 or int(sm["eggs"]) > 0) and not already
		var st := ""
		if outcome != "win":
			st = outcome
		elif fresh:
			st = "settled"
			settled_count += 1
		elif already:
			st = "already"
		else:
			st = "ineligible"
		_set_state(st, res.duplicate(true), why)
		_ack(token)

	# Deletes the local claim once the server has acknowledged or no longer knows it.
	func _ack(token: String) -> void:
		if token == "" or _acked.has(token):
			return
		if api == null or not api.has_method("coop_ack"):
			return
		_acked[token] = true
		api.coop_ack(token, func(res: Dictionary) -> void:
			if bool(res.get("ok", false)) or str(res.get("error", "")) in DEAD_CLAIM_CODES:
				drop_claim(progress, token)
			else:
				# Keep the claim; the next start fetches it again, and settling twice is harmless.
				_acked.erase(token))

	func _set_state(s: String, got: Variant, err: String) -> void:
		state = s
		rewards = got
		error = err
		changed.emit()

	# battle_id, or room, seat and end time without one.
	static func result_key(result: Dictionary) -> String:
		var bid := AppSettings.str_of(result.get("battle_id", ""))
		if bid != "":
			return bid
		var parts := PackedStringArray([AppSettings.str_of(result.get("room_id", "")), AppSettings.str_of(result.get("seat", "")), AppSettings.str_of(result.get("finished_at_utc", ""))])
		return "" if (parts[0] == "" and parts[2] == "") else ":".join(parts)

	# For choosing a text only. Never "win" when the server says it is not rewardable.
	static func classify(result: Dictionary) -> String:
		var wt := AppSettings.str_of(result.get("winner_team", ""))
		var reason := AppSettings.reason_of(result.get("reason", ""))
		if reason == "aborted" or wt == "none":
			return "aborted"
		if reason in FORFEIT_REASONS:
			return "forfeit"
		if wt != "A":
			return "lost"
		if result.has("rewardable") and not AppSettings.to_bool(result.get("rewardable", false)):
			return "ineligible"
		return "win"

	# For display: {marks, eggs, first_clear, egg_marks (-1 unknown), egg_tier, egg_duration_sec}.
	# Accepts the result of settle_coop or the older rewards array.
	static func reward_summary(v: Variant) -> Dictionary:
		var out := {"marks": 0, "eggs": 0, "first_clear": false, "egg_marks": -1, "egg_tier": "", "egg_duration_sec": 0}
		var items: Array = []
		if v is Dictionary:
			var d: Dictionary = v
			# Prefer mark_gained and egg over the older rewards array.
			if d.has("mark_gained"):
				if AppSettings.to_bool(d.get("mark_gained", false)):
					items = [{"mark": 1, "egg": d.get("egg", {})}]
			elif d.get("rewards", null) is Array:
				items = d["rewards"]
			var em: Variant = d.get("egg_marks", null)
			if typeof(em) == TYPE_INT or typeof(em) == TYPE_FLOAT:
				out["egg_marks"] = clampi(AppSettings.to_int(em), 0, MARKS_PER_EGG)
		elif v is Array:
			items = v
		for item in items:
			if not item is Dictionary:
				continue
			var it: Dictionary = item
			var mk: Variant = it.get("mark", 0)
			if typeof(mk) == TYPE_BOOL:
				out["marks"] = int(out["marks"]) + (1 if bool(mk) else 0)
			else:
				out["marks"] = int(out["marks"]) + maxi(0, AppSettings.to_int(mk))
			var egg: Variant = it.get("egg", null)
			if egg is Dictionary and not (egg as Dictionary).is_empty():
				out["eggs"] = int(out["eggs"]) + 1
				var tier := AppSettings.reason_of((egg as Dictionary).get("tier", ""))
				if AppSettings.to_bool((egg as Dictionary).get("commemorative", false)):
					tier = "commemorative"
				if tier != "":
					out["egg_tier"] = tier
				out["egg_duration_sec"] = maxi(0, AppSettings.to_int((egg as Dictionary).get("duration_sec", 0)))
		return out

	# The egg received, or the wins still missing for the next one.
	static func reward_text(v: Variant) -> String:
		var sm := reward_summary(v)
		if int(sm["eggs"]) > 0:
			var tier := str(sm["egg_tier"])
			var tier_key := "room.coop.reward.tier." + tier
			var tier_name := Loc.t(tier_key) if tier != "" and Loc.has_key(tier_key) else Loc.t("room.coop.reward.tier.unknown")
			var stars := "★".repeat(int(TIER_STARS.get(tier, 1)))
			return Loc.t("room.coop.reward.egg", {"marks": MARKS_PER_EGG, "total": MARKS_PER_EGG, "tier": tier_name, "stars": stars})
		var marks := int(sm["egg_marks"])
		if int(sm["marks"]) > 0 and marks >= 0:
			return Loc.t("room.coop.reward.progress", {"marks": marks, "total": MARKS_PER_EGG, "left": maxi(1, MARKS_PER_EGG - marks)})
		if int(sm["marks"]) > 0:
			return Loc.t("room.coop.reward.item.marks", {"count": int(sm["marks"])})
		return Loc.t("room.coop.reward.item.saved")

	# One line for the current state, "" for none.
	static func state_text(claims) -> String:
		if claims == null:
			return ""
		var st := str(claims.state)
		match st:
			"":
				return ""
			"settled":
				return Loc.t("room.coop.reward.settled", {"items": reward_text(claims.rewards)})
			_:
				var key := "room.coop.reward." + st
				return Loc.t(key) if Loc.has_key(key) else ""

	# --- Difficulty and encounter texts ---

	static func difficulty_name(d: String) -> String:
		var dd := AppSettings.difficulty_of(d)
		return Loc.t("room.coop.difficulty." + dd) if dd != "" else Loc.t("room.coop.difficulty.unknown")

	# Accepts safe strings only; {} for null or malformed values.
	static func sanitize_encounter(v: Variant) -> Dictionary:
		if not v is Dictionary:
			return {}
		var d: Dictionary = v
		var out := {}
		var tid := AppSettings.str_of(d.get("template_id", "")).strip_edges()
		if tid != "" and tid.length() <= 64:
			out["template_id"] = tid
		var nk := AppSettings.str_of(d.get("npc_name_key", "")).strip_edges()
		if nk != "" and nk.length() <= 96 and (nk.begins_with("progress.npc.") or nk.begins_with("pve.npc.")):
			out["npc_name_key"] = nk
		var terr := AppSettings.reason_of(d.get("terrain", ""))
		out["terrain"] = terr if terr in ["grass", "water"] else ""
		if not out.has("template_id") and not out.has("npc_name_key"):
			return {}
		return out

	# "Random opponent" when the name has no text.
	static func encounter_npc(enc: Dictionary) -> String:
		var nk := str(enc.get("npc_name_key", ""))
		if nk != "" and Loc.has_key(nk):
			return Loc.t(nk)
		return Loc.t("room.coop.random_opponent")

	static func encounter_title(d: String, enc: Dictionary) -> String:
		var dname := difficulty_name(d)
		if enc.is_empty():
			return dname
		return Loc.t("room.coop.encounter_title", {"difficulty": dname, "npc": encounter_npc(enc)})

	# "" without terrain.
	static func encounter_terrain(enc: Dictionary) -> String:
		var terr := str(enc.get("terrain", ""))
		if terr == "":
			return ""
		return Loc.terrain_name(terr)

	# --- Progress service adapter (methods looked up by name) ---

	static func _has(p, m: String) -> bool:
		return p != null and p is Object and (p as Object).has_method(m)

	# claim_token -> record for claims that could not be written because another tab holds the save. Static, so they outlive the
	# session; app_main writes them once this tab becomes the writer. Memory only: never log or store them elsewhere.
	static var _unsaved: Dictionary = {}

	static func stash_claim(p, record: Dictionary) -> bool:
		var token := AppSettings.claim_token_of(record.get("claim_token", ""))
		if not _has(p, STASH_METHOD):
			if token != "":
				_unsaved[token] = record.duplicate(true)
			return false
		var res: Variant = (p as Object).call(STASH_METHOD, record.duplicate(true))
		# In the inbox of the writing tab is safe as well.
		var ok: bool = not (res is Dictionary) or AppSettings.to_bool((res as Dictionary).get("ok", false)) or AppSettings.to_bool((res as Dictionary).get("inboxed", false))
		if token != "":
			if ok:
				_unsaved.erase(token)
			else:
				_unsaved[token] = record.duplicate(true)
		return ok

	# Returns how many are still unwritten.
	static func flush_unsaved(p) -> int:
		for token in _unsaved.keys():
			stash_claim(p, (_unsaved[token] as Dictionary))
		return _unsaved.size()

	static func unsaved_count() -> int:
		return _unsaved.size()

	static func clear_unsaved() -> void:
		_unsaved.clear()

	static func drop_claim(p, token: String) -> void:
		_unsaved.erase(token)
		if _has(p, DROP_METHOD) and token != "":
			(p as Object).call(DROP_METHOD, token)

	static func supports_claims(p) -> bool:
		return _has(p, PENDING_METHOD)

	# [{claim_token, settled, created_at_utc}], each token once. Records may be dictionaries or plain tokens.
	static func pending_claims(p) -> Array:
		var out: Array = []
		if not _has(p, PENDING_METHOD):
			return out
		var raw: Variant = (p as Object).call(PENDING_METHOD)
		var items: Array = []
		if raw is Array:
			items = raw
		elif raw is Dictionary:
			for k in (raw as Dictionary):
				var v: Variant = (raw as Dictionary)[k]
				items.append(v if v is Dictionary else k)
		var seen := {}
		for item in items:
			var token := AppSettings.claim_token_of((item as Dictionary).get("claim_token", "") if item is Dictionary else item)
			if token == "" or seen.has(token):
				continue
			seen[token] = true
			var settled := item is Dictionary and AppSettings.to_bool((item as Dictionary).get("settled", false))
			var created := AppSettings.str_of((item as Dictionary).get("created_at_utc", "")) if item is Dictionary else ""
			out.append({"claim_token": token, "settled": settled, "created_at_utc": created})
		return out

	# Online team; older progress services only have the solo team.
	static func local_team(p) -> Array:
		if _has(p, "get_online_team"):
			return AppSettings.normalize_coop_team((p as Object).call("get_online_team"))
		if not _has(p, "get_team"):
			return []
		return AppSettings.normalize_coop_team((p as Object).call("get_team"))

	static func family_names(p, roster: Array) -> String:
		if roster.is_empty():
			return ""
		var names := PackedStringArray()
		for fam in roster:
			var f := str(fam)
			if _has(p, "family_display_name"):
				names.append(str((p as Object).call("family_display_name", f)))
			else:
				names.append(f)
		return Loc.t("room.coop.list_sep").join(names)
