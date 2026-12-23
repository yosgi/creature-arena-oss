extends RefCounted

# One seat of a room: who holds it, its credentials, connection, message bookkeeping and pause state.
var name: String = ""
var side: String = ""
var team: String = ""
var is_host: bool = false
var joined: bool = false
var connected: bool = false
var is_ready: bool = false
var pauses_used: int = 0
var rematch: bool = false
var token_digest: PackedByteArray = PackedByteArray()
var ticket_digest: PackedByteArray = PackedByteArray()
var ticket_anchor: float = 0.0  # start of the ticket's lifetime: issue or last use, moved to the moment of disconnecting
var conn = null
var last_seq: int = 0
var acks: Dictionary = {}  # seq -> ack message
var ack_order: Array[int] = []
var rate_window_start: float = -1.0
var rate_count: int = 0
var rate_notified: bool = false
var joined_at: float = 0.0  # when the seat was taken
var ever_connected: bool = false  # whether a WebSocket has connected since the seat was taken
var offline_since: float = 0.0  # start of the latest offline period (= joined_at when the seat is taken)
var grace_deadline: float = -1.0  # end of the grace period after a disconnect in battle; -1 = none
var no_pause: bool = false  # offline because /resume replaced the connection: no pause and no pauses_used, but the grace period runs
var roster: Array = []  # this seat's 3 validated family ids; may be empty for older PvP clients
var caps: Array = []  # capabilities in hello.caps that the server knows, updated on every attach
var last_team_ping_at: float = -100.0


func _init(p_name: String, p_side: String, p_team: String) -> void:
	name = p_name
	side = p_side
	team = p_team
	is_host = p_name == "s0"


# Frees the seat: credentials and ticket become invalid and the seq state is cleared.
func reset_session() -> void:
	token_digest = PackedByteArray()
	ticket_digest = PackedByteArray()
	ticket_anchor = 0.0
	conn = null
	joined = false
	connected = false
	is_ready = false
	rematch = false
	pauses_used = 0
	last_seq = 0
	acks = {}
	ack_order = []
	rate_window_start = -1.0
	rate_count = 0
	rate_notified = false
	joined_at = 0.0
	ever_connected = false
	offline_since = 0.0
	grace_deadline = -1.0
	no_pause = false
	roster = []
	last_team_ping_at = -100.0


# grace_left: seconds until this seat's team loses because it is offline in battle, also when no pause was granted; else 0.
func to_state(now: float) -> Dictionary:
	var gl := 0.0
	if joined and not connected and grace_deadline >= 0.0:
		gl = snappedf(maxf(0.0, grace_deadline - now), 0.01)
	return {
		"joined": joined, "connected": connected, "ready": is_ready, "side": side, "team": team,
		"is_host": is_host, "pauses_used": pauses_used, "grace_left": gl, "bot": false,
	}
