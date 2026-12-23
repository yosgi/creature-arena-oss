extends RefCounted

# Turns error codes into localised titles and messages. Codes come from the room service (docs/rooms_and_protocol.md) or from the
# client itself: network_error, connection_lost, bad_response, http_error, service_unavailable, session_replaced (the seat was
# opened in another tab), server_update and host_left (why a room was closed).
# Texts are error.<code>.title and error.<code>, with error.unknown for anything else. Program logic must compare codes only.

const Loc := preload("res://scripts/i18n/loc.gd")

# Every known code; a test checks that each one has its texts.
const CODES: Array[String] = [
	"invite_not_found", "room_full", "room_closed", "version_mismatch", "network_error", "connection_lost",
	"unauthorized", "session_replaced", "room_not_found", "rate_limited", "server_full", "bad_response",
	"http_error", "service_unavailable", "hello_timeout", "bad_message", "bad_request", "not_found",
	"invalid_state", "opponent_left", "not_playing", "paused", "stale_seq",
	"ticket_invalid", "server_draining", "server_update", "mode_unavailable", "host_left",
	"invalid_difficulty", "not_host", "encounter_unavailable", "invalid_team", "claim_not_found", "store_unavailable",
]


# {code, title, message}
static func describe(code: String) -> Dictionary:
	return {"code": code, "title": Loc.error_title(code), "message": Loc.error_text(code)}


static func is_known(code: String) -> bool:
	return CODES.has(code) and Loc.has_key("error.%s.title" % code)
