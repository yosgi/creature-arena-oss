extends RefCounted

# What the client knows about its room: the last room state from the server and this seat, with questions about seats, teams,
# readiness, votes and the result. Sends nothing and changes nothing; remote_session.gd extends it and keeps the state up to date.
#
# Side and team come from the server and fall back to AppSettings.

const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

# Includes the names used by older servers.
const WAITING_STATES: Array[String] = ["waiting_for_guest", "waiting_for_players", "waiting"]
const FULL_STATES: Array[String] = ["both_joined", "all_joined", "full"]

var mode := AppSettings.MODE_1V1
var seat := ""
var side := ""
var team := ""
var room: Dictionary = {}
var local_team: Array = []   # team sent when creating or joining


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
