extends RefCounted

# Match flow of coop_pve: difficulty and teams, drawing the AI opponents, the two parallel duels and the decider, and the
# claimable results. The room owns the state, seats and connections; coop_lanes.gd runs the duels.
const Seat := preload("res://server/room_seat.gd")
const Secure := preload("res://server/secure.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const CoopLanes := preload("res://server/coop_lanes.gd")

# AI pseudo-seats of coop_pve, shown in RoomState.seats with bot: true; the key is the side.
const BOT_SIDES: Array[String] = ["b1", "b2"]


# coop_pve: sets difficulty and the host's team. Opponents are drawn and shown once both players are in.
static func setup_coop(room, p_difficulty: String, host_team: Array) -> void:
	var host: Seat = room.seats[room.HOST_SEAT]
	host.roster = host_team.duplicate()
	room.difficulty = p_difficulty
	clear_bots(room)


# Clears the AI rosters and the current encounter.
static func clear_bots(room) -> void:
	room.bots = []
	for side in BOT_SIDES:
		room.bots.append({"side": side, "team": "B", "roster": [], "profile": "", "seat_bonus": {}})
	room.encounter = {}


# Turns the encounter into AI seats, during planning.
static func _apply_encounter(room, enc: Dictionary) -> void:
	room.encounter = enc.duplicate(true)
	room.bots = []
	for b in enc.get("bots", []):
		var bot: Dictionary = b
		room.bots.append({"side": str(bot["side"]), "team": "B", "roster": (bot["roster"] as Array).duplicate(), "profile": str(bot["profile"]), "seat_bonus": (bot.get("seat_bonus", {}) as Dictionary).duplicate(true)})


# Opponent template data shown in RoomState and start.
static func public_encounter(room) -> Variant:
	if room.encounter.is_empty():
		return null
	return {"template_id": str(room.encounter.get("template_id", "")), "npc_name_key": str(room.encounter.get("npc_name_key", "")), "terrain": str(room.encounter.get("terrain", ""))}


static func public_next_opponents(room) -> Array[Dictionary]:
	var result_list: Array[Dictionary] = []
	for candidate in room.next_opponents:
		result_list.append({"template_id": str(candidate.get("template_id", "")),
			"npc_name_key": str(candidate.get("npc_name_key", "")),
			"terrain": str(candidate.get("terrain", ""))})
	return result_list


static func roll_next_opponents(room) -> void:
	room.next_opponents.clear()
	room.selected_next_opponent = ""
	if room.catalog == null:
		return
	var avoid: String = room.last_template_id
	for _i in 2:
		var picked: Dictionary = {}
		for _attempt in 8:
			var roll: Dictionary = room.catalog.pick_encounter(room.difficulty, Secure.random_seed(), avoid)
			var roll_id := str(roll.get("template_id", ""))
			if encounter_ok(roll) and roll_id != room.last_template_id and not room.next_opponents.any(func(c: Dictionary) -> bool: return str(c.get("template_id", "")) == roll_id):
				picked = roll
				break
		if picked.is_empty():
			break
		var id := str(picked.get("template_id", ""))
		room.next_opponents.append(picked)
		avoid = id


static func on_select_opponent(room, seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not room.is_coop() or room.state != "finished" or room.draining:
		room._commit_ack(seat, seq, false, "invalid_state")
		return
	if not seat.is_host:
		room._commit_ack(seat, seq, false, "not_host")
		return
	var template_id := str(msg.get("template_id", ""))
	var found := false
	for candidate in room.next_opponents:
		if str(candidate.get("template_id", "")) == template_id:
			found = true
			break
	if not found:
		room._commit_ack(seat, seq, false, "invalid_opponent")
		return
	room._commit_ack(seat, seq, true, "")
	room.last_activity = now
	room.selected_next_opponent = template_id
	for n in room.seat_order:
		(room.seats[n] as Seat).rematch = false
	seat.rematch = true
	room._broadcast_room()


# coop_pve: the host changes the difficulty, before the start or after a battle. A change clears ready states and rematch votes,
# cancels a countdown and clears the last encounter. The same difficulty is acknowledged without any change.
# Refusals: invalid_state (not co-op, in battle or closed), not_host, invalid_difficulty.
static func on_set_difficulty(room, seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not room.is_coop() or not (room.state in ["waiting_for_guest", "both_joined", "planning", "countdown", "finished"]):
		room._commit_ack(seat, seq, false, "invalid_state")
		return
	if not seat.is_host:
		room._commit_ack(seat, seq, false, "not_host")
		return
	var v: Variant = msg.get("difficulty", null)
	if room.catalog == null or not room.catalog.has_difficulty(v):
		room._commit_ack(seat, seq, false, "invalid_difficulty")
		return
	room._commit_ack(seat, seq, true, "")
	room.last_activity = now
	var new_difficulty: String = v
	if new_difficulty == room.difficulty:
		return
	room.difficulty = new_difficulty
	if room.state == "finished":
		roll_next_opponents(room)
	for n in room.seat_order:
		var s: Seat = room.seats[n]
		s.is_ready = false
		s.rematch = false
	room._log_info("difficulty_changed", {"difficulty": room.difficulty})
	if room.state == "countdown":
		room._cancel_countdown(now, "difficulty_changed")
	clear_bots(room)
	if room.state == "planning":
		start_planning(room, now)
	room._broadcast_room()


# A seat changes its team before the battle and is no longer ready. Refusals: invalid_state, invalid_team.
static func on_set_team(room, seat: Seat, seq: int, msg: Dictionary, now: float) -> void:
	if not room.PRE_GAME_STATES.has(room.state):
		room._commit_ack(seat, seq, false, "invalid_state")
		return
	var checked: Dictionary = room.catalog.validate_team(msg.get("team", null)) if room.catalog != null else {"ok": false}
	if not bool(checked.get("ok", false)):
		room._commit_ack(seat, seq, false, "invalid_team")
		return
	room._commit_ack(seat, seq, true, "")
	room.last_activity = now
	var team: Array = checked["team"]
	if str(team) == str(seat.roster):
		return
	seat.roster = team.duplicate()
	seat.is_ready = false
	room._log_info("team_changed", {"seat": seat.name})
	if room.state == "countdown":
		room._cancel_countdown(now, "team_changed")
	room._broadcast_room()


static func start_planning(room, now: float) -> void:
	if not room.is_coop() or not room._all_joined():
		return
	var picked: Dictionary = {}
	for candidate in room.next_opponents:
		if str(candidate.get("template_id", "")) == room.selected_next_opponent:
			picked = candidate.duplicate(true)
			break
	if picked.is_empty():
		picked = room.catalog.pick_encounter(room.difficulty, Secure.random_seed(), room.last_template_id) if room.catalog != null else {}
	if not encounter_ok(picked):
		encounter_failed(room, now)
		return
	_apply_encounter(room, picked)
	room._pending_encounter = picked.duplicate(true)
	room.next_opponents.clear()
	room.selected_next_opponent = ""
	# Round, results and survivor belong to the last battle. If coop_round stayed 2 during planning, clients would still show the
	# last decider's spectator as watching.
	room.coop_round = 0
	room.coop_outcomes.clear()
	room.coop_forfeits.clear()
	room.coop_survivor = ""
	room.planning_left = 60.0
	room.planning_deadline = now + 60.0
	for n in room.seat_order:
		(room.seats[n] as Seat).is_ready = false
	room._set_state("planning", now, "opponents_revealed")
	room._broadcast_room()


# Final check that both AI seats have a roster: an empty team B would give team A an instant win.
static func encounter_ok(enc: Dictionary) -> bool:
	if enc.is_empty() or str(enc.get("template_id", "")).is_empty():
		return false
	var list: Variant = enc.get("bots", [])
	if not list is Array or (list as Array).size() != BOT_SIDES.size():
		return false
	for i in BOT_SIDES.size():
		var b: Variant = (list as Array)[i]
		if not b is Dictionary or str((b as Dictionary).get("side", "")) != BOT_SIDES[i]:
			return false
		var roster: Variant = (b as Dictionary).get("roster", [])
		if not roster is Array or (roster as Array).is_empty():
			return false
	return true


# No valid opponent (broken content): do not start; clear ready states and votes and send encounter_unavailable to both players.
static func encounter_failed(room, now: float) -> void:
	room._log_warn("encounter_unavailable", {"difficulty": room.difficulty})
	room._pending_encounter = {}
	if room.is_coop():
		clear_bots(room)
	for n in room.seat_order:
		var s: Seat = room.seats[n]
		s.is_ready = false
		s.rematch = false
	if room.state == "ready" or room.state == "countdown" or room.state == "planning":
		room.runner.discard()
		room.countdown_left = 0.0
		room._set_state("both_joined", now, "encounter_unavailable")
	for n in room.seat_order:
		room._send(n, {"t": "error", "code": "encounter_unavailable", "message": "No opponent could be generated for this difficulty."})
	room._broadcast_room()


static func coop_intro_seconds(room) -> float:
	return clampf(float(room.config.get("coop_intro_seconds", 0.0)), 0.0, 10.0)


# Difficulty of the current or finished battle, from its encounter; the host may already have changed it for the next one.
static func match_difficulty(room) -> String:
	return str(room.encounter.get("difficulty", room.difficulty))


# Start of a co-op battle: a new battle_id and one claim_token (32 random bytes) per human seat. Only the SHA-256 is persisted. The
# token stays in this room's memory until it closes, to be sent again when its own seat reconnects.
static func issue_claims(room) -> void:
	room.battle_id = Secure.random_hex(16)
	for n in room.seat_order:
		var s: Seat = room.seats[n]
		var token := Secure.random_hex(32)
		room._claims[n] = {"digest": Secure.sha256(token), "token": token, "side": s.side}


# tests/support/coop_duel_proxy.gd play() repeats these round and decider rules offline for balance statistics. Change it together with
# this function and room._check_battle_over.
static func check_coop_round(room, now: float, forfeit_seat: String = "", forfeit_why: String = "") -> void:
	if room.state != "playing" or room.coop_round != 1 or not room.coop_active.is_empty():
		return
	var a := str(room.coop_outcomes.get("s0", "lose"))
	var b := str(room.coop_outcomes.get("s1", "lose"))
	if a == b:
		var both_timed := (room.coop_runners["s0"] as BattleRunner).end_reason() == "time_limit" and (room.coop_runners["s1"] as BattleRunner).end_reason() == "time_limit"
		var final_reason := "forfeit" if not room.coop_forfeits.is_empty() else ("time_limit" if both_timed else "knockout")
		room.result = {"winner_team": "A" if a == "win" else "B", "winner_side": "A" if a == "win" else "B", "reason": final_reason}
		if not room.coop_forfeits.is_empty():
			room.result["forfeit_seat"] = str(room.coop_forfeits.keys()[0])
		room._finish(now, forfeit_seat, forfeit_why)
		return
	room.coop_survivor = "s0" if a == "win" else "s1"
	room.coop_round = 2
	var active: Array[String] = [room.coop_survivor]
	room.coop_active = active
	CoopLanes.retire_lanes(room)
	# The other trainer takes the defeated partner's lane as a fresh 1v1.
	var loser := "s1" if room.coop_survivor == "s0" else "s0"
	CoopLanes.prepare_coop_runner(room, room.coop_survivor, 1 if room.coop_survivor == "s0" else 0, (room.seats[loser] as Seat).roster)
	room.match_seq += 1
	room.intro_left = coop_intro_seconds(room)
	room._snap_acc = 0.0
	room._broadcast_room()
	for n in room.seat_order:
		var s: Seat = room.seats[n]
		if s.connected:
			room._send_start(s)
			if not CoopLanes.lane_is_local(room, n):
				room._send_snapshot(s)
	room._flush_events()


# coop_result of each human seat:
# {room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable,
# finished_at_utc}
# reason, from the seat's view: knockout / time_limit (online at the end); left (left on purpose); disconnected (grace period over,
# or offline at the end, so the AI cannot win for an absent player); teammate_forfeit; aborted (server shutdown, winner_team
# "none"). rewardable = team A won and the reason is knockout or time_limit.
# difficulty and template_id are those at the start of the battle. Results are saved atomically under the SHA-256 of the
# claim_token and then sent to online seats, each with only its own token.
static func record_coop_results(room, forfeit_seat: String, forfeit_why: String) -> void:
	if room._claims.is_empty():
		return
	var wt := str(room.result.get("winner_team", ""))
	var battle_reason := str(room.result.get("reason", ""))
	var finished_unix: float = room.results_store.now_unix() if room.results_store != null else Time.get_unix_time_from_system()
	var finished_at := Time.get_datetime_string_from_unix_time(int(floor(finished_unix)), false) + "Z"
	var entries: Array = []
	for n in room.seat_order:
		if not room._claims.has(n):
			continue
		var claim: Dictionary = room._claims[n]
		var s: Seat = room.seats[n]
		var seat_reason := battle_reason
		if battle_reason == "aborted":
			seat_reason = "aborted"
		elif room.is_coop() and room.coop_forfeits.has(n):
			seat_reason = str(room.coop_forfeits[n])
		elif n == forfeit_seat:
			seat_reason = forfeit_why if not forfeit_why.is_empty() else "disconnected"
		elif room.is_coop() and battle_reason == "forfeit":
			seat_reason = "disconnected" if not s.connected else "knockout"
		elif battle_reason == "forfeit":
			seat_reason = "teammate_forfeit" if s.team == room._team_of_seat(forfeit_seat) else "opponent_forfeit"
		elif not s.connected:
			seat_reason = "disconnected"
		var completed := seat_reason == "knockout" or seat_reason == "time_limit"
		var res := {
			"room_id": room.room_id, "battle_id": room.battle_id, "match_seq": room.match_seq,
			"difficulty": match_difficulty(room), "template_id": str(room.encounter.get("template_id", "")),
			"winner_team": wt, "seat": n, "side": str(claim["side"]), "reason": seat_reason,
			"battle_reason": battle_reason,
			"rewardable": wt == "A" and completed,
			"finished_at_utc": finished_at,
		}
		room._coop_results[n] = res
		entries.append({"digest": claim["digest"], "result": res})
	var saved := true
	if room.results_store != null:
		saved = room.results_store.put_many(entries)
	room._log_info("coop_result_recorded", {"battle_id": room.battle_id, "difficulty": match_difficulty(room), "template_id": str(room.encounter.get("template_id", "")), "winner_team": wt, "reason": battle_reason, "seats": entries.size(), "persisted": saved})


static func send_coop_result(room, seat_name: String) -> void:
	var claim: Dictionary = room._claims.get(seat_name, {})
	var res: Dictionary = room._coop_results.get(seat_name, {})
	if claim.is_empty() or res.is_empty():
		return
	room._send(seat_name, {"t": "coop_result", "result": res.duplicate(true), "claim_token": str(claim["token"])})
