extends RefCounted

# Local co-op lanes (docs/coop_local_lanes.md): with LANE_CAP in hello.caps, a client runs its own duel and the server replays the
# inputs up to the reported tick and compares hashes. A mismatch, too much lag or a reconnect returns the lane to server
# snapshots (lane_mode server). Also queues the support that the eliminated player sends in the decider.
const Seat := preload("res://server/room_seat.gd")
const Secure := preload("res://server/secure.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")

const LANE_CAP := "coop_local_v1"
const LANE_SLACK_TICKS := 15  # ticks the client may be ahead of the lane's server clock (one-way delay of the start message)
const LANE_MAX_LAG := 4.0  # seconds behind the server clock before falling back (frozen, in the background or too slow)
const LANE_MAX_STEPS := 30  # ticks replayed per lane and server frame, so catching up cannot stall the process
const LANE_MAX_INPUTS := 32  # received plays that have not reached their tick yet
const LANE_MAX_AHEAD := 600  # ticks a play may lie ahead of the lane's confirmed progress
const LANE_MAX_HASHES := 8
const SUPPORT_LEAD_TICKS := 30  # ticks after the confirmed progress / server clock at which support takes effect, leaving time to forward it
const SUPPORT_MAX_QUEUED := 8


# Local lane state of a human's own duel (coop_pve only).
class LaneSync:
	extends RefCounted
	var local := false
	var spec: Dictionary = {}
	var confirmed := -1  # last tick reported by the client; -1 = none yet, and the lane does not advance
	var clock := 0.0  # server time this lane has run, without the intro and pauses
	var inputs: Dictionary = {}   # tick -> Array[{seq, card_id, target}]
	var input_count := 0
	var hashes: Dictionary = {}  # tick -> client hash for ticks the replay has not reached
	var queued_seqs: Dictionary = {}  # queued plays without an ack; a resend of the same seq is ignored
	var supports: Dictionary = {}  # tick -> Array[{kind, unit_id}]: support, applied before plays of the same tick
	var support_count := 0
	var checked_through := -1  # highest tick reached and compared
	var client_over_tick := -1


# guests: in the decider, the loser's roster as guest units on the survivor's side (docs/coop_duel_adventure.md).
static func prepare_coop_runner(room, seat_name: String, bot_index: int, guests: Array = []) -> void:
	var b: Dictionary = room.encounter["bots"][bot_index]
	var human: Seat = room.seats[seat_name]
	var bot_entry := {"side": "opponent", "team": "B", "roster": (b["roster"] as Array).duplicate()}
	for k in (b.get("seat_bonus", {}) as Dictionary):
		bot_entry[k] = b["seat_bonus"][k]
	var player_entry := {"side": "player", "team": "A", "roster": human.roster.duplicate()}
	if not guests.is_empty():
		player_entry["guests"] = guests.duplicate()
	var match_info := {"mode": "1v1", "seats": [player_entry, bot_entry]}
	var spec := CoopLane.make_spec(Secure.random_seed(), {"player": Secure.random_seed(), "opponent": Secure.random_seed()}, match_info,
		str(b.get("profile", "")), str(room.encounter.get("terrain", "")))
	var lane = BattleRunner.new(room._coop_sim_factory)
	lane.prepare(int(spec["seed"]), spec["draw_seeds"], spec["match"])
	lane.enable_tactics("opponent", str(spec["profile"]))
	lane.apply_opening_terrain(str(spec["terrain"]), "opponent")
	room.coop_runners[seat_name] = lane
	var ls := LaneSync.new()
	ls.spec = spec
	ls.local = human.connected and human.caps.has(LANE_CAP) and lane.supports_local()
	room.lanes[seat_name] = ls


# Whether this seat runs its own duel locally; a decider's spectator does not.
static func lane_is_local(room, seat_name: String) -> bool:
	var ls: LaneSync = room.lanes.get(seat_name)
	return ls != null and ls.local and room.coop_active.has(seat_name)


# Client progress {tick, hash_tick?, hash?, over?}. Only recorded here; tick() advances the lane after all messages of the frame,
# which keeps the input order.
static func on_lane_progress(room, seat: Seat, msg: Dictionary) -> void:
	if not room.is_coop() or room.state != "playing" or not lane_is_local(room, seat.name):
		return
	# Progress of an earlier battle, e.g. the round before a decider, may arrive late.
	if not msg.has("match_seq") or int(msg["match_seq"]) != room.match_seq:
		return
	var ls: LaneSync = room.lanes[seat.name]
	var lane: BattleRunner = room.coop_runners[seat.name]
	if bool(msg.get("decline", false)):
		lane_fallback(room, seat.name, "declined")
		return
	var t := int(msg["tick"])
	if t > ls.confirmed:
		ls.confirmed = t
	if msg.has("hash"):
		var ht := int(msg["hash_tick"])
		if ht >= lane.tick() and ht > ls.checked_through and ls.hashes.size() < LANE_MAX_HASHES:
			ls.hashes[ht] = str(msg["hash"])
	if bool(msg.get("over", false)) and ls.client_over_tick < 0:
		ls.client_over_tick = t


# A lane play already took effect on the client after `tick` and before `tick + 1`. Queue it, apply it when the replay reaches that
# tick, and then send the ack.
static func queue_lane_input(room, seat: Seat, seq: int, card_id: String, target: Dictionary, tick_v: Variant) -> void:
	var ls: LaneSync = room.lanes[seat.name]
	var lane: BattleRunner = room.coop_runners[seat.name]
	var t := int(tick_v) if (tick_v is int or tick_v is float) else -1
	if t < lane.tick() or t > maxi(ls.confirmed, lane.tick()) + LANE_MAX_AHEAD or ls.input_count >= LANE_MAX_INPUTS:
		room._commit_ack(seat, seq, false, "invalid_tick")
		lane_fallback(room, seat.name, "late_input" if t >= 0 and t < lane.tick() else "bad_input")
		return
	if not ls.inputs.has(t):
		ls.inputs[t] = []
	(ls.inputs[t] as Array).append({"seq": seq, "card_id": card_id, "target": target})
	ls.input_count += 1
	ls.queued_seqs[seq] = true


# Replays the lane tick by tick. At each tick it compares the hash first and then applies the inputs. Never passes the client's
# progress or the lane's server clock.
static func run_local_lane(room, seat_name: String) -> void:
	var ls: LaneSync = room.lanes[seat_name]
	var lane: BattleRunner = room.coop_runners[seat_name]
	var rate := maxi(1, lane.tick_rate())
	var clock_tick := int(ls.clock * float(rate))
	if ls.confirmed >= 0:
		var target := mini(mini(ls.confirmed, clock_tick + LANE_SLACK_TICKS), lane.tick() + LANE_MAX_STEPS)
		while true:
			var t := lane.tick()
			if ls.checked_through < t:
				ls.checked_through = t
				if ls.hashes.has(t):
					var expected := str(ls.hashes[t])
					ls.hashes.erase(t)
					if expected != lane.state_hash():
						lane_fallback(room, seat_name, "desync")
						return
				_apply_lane_supports(room, seat_name, t)
			if not _apply_lane_inputs(room, seat_name, t):
				return
			if t >= target or lane.is_over():
				break
			lane.step_tick()
	if lane.is_over():
		return
	if ls.client_over_tick >= 0 and lane.tick() >= ls.client_over_tick:
		lane_fallback(room, seat_name, "desync_end")
	elif clock_tick - ls.confirmed > int(LANE_MAX_LAG * float(rate)):
		# Judge lag by the client's reported progress, since a server stall that is being caught up is not the client's fault.
		lane_fallback(room, seat_name, "lag")


static func _apply_lane_inputs(room, seat_name: String, t: int) -> bool:
	var ls: LaneSync = room.lanes[seat_name]
	if not ls.inputs.has(t):
		return true
	var seat: Seat = room.seats[seat_name]
	var lane: BattleRunner = room.coop_runners[seat_name]
	var queued: Array = ls.inputs[t]
	ls.inputs.erase(t)
	ls.input_count -= queued.size()
	for i in queued.size():
		var item: Dictionary = queued[i]
		ls.queued_seqs.erase(int(item["seq"]))
		var r: Dictionary = lane.try_play("player", str(item["card_id"]), item["target"])
		room._commit_ack(seat, int(item["seq"]), bool(r["ok"]), str(r["reason"]))
		if not bool(r["ok"]):
			# The client already treated it as played, so both sides differ from here on. Later plays of this tick do not take effect and get
			# one ack each.
			for rest in queued.slice(i + 1):
				ls.queued_seqs.erase(int(rest["seq"]))
				room._commit_ack(seat, int(rest["seq"]), false, "not_playing")
			lane_fallback(room, seat_name, "rejected_input")
			return false
	return true


# Support in the decider, only from the eliminated player: {kind: shield | partner, unit_id?}. ack ok means scheduled; whether it
# works is decided when the lane reaches the tick, with the same result on server and client (support_failed otherwise).
# Support scheduled past the end of the lane is dropped silently.
static func on_support(room, seat: Seat, seq: int, msg: Dictionary, _now: float) -> void:
	if not room.is_coop() or room.state != "playing" or room.coop_round != 2 or seat.name == room.coop_survivor:
		room._commit_ack(seat, seq, false, "not_supporting")
		return
	if room.intro_left > 0.0 or room.paused:
		room._commit_ack(seat, seq, false, "not_playing")
		return
	var lane: BattleRunner = room.coop_runners.get(room.coop_survivor)
	if lane == null or not room.coop_active.has(room.coop_survivor) or lane.is_over() or not lane.sim.has_method("can_support"):
		room._commit_ack(seat, seq, false, "not_supporting")
		return
	var kind := str(msg.get("kind", ""))
	var unit_id := str(msg.get("unit_id", ""))
	var check: Dictionary = lane.sim.can_support("player", kind, unit_id)
	if not bool(check["ok"]):
		room._commit_ack(seat, seq, false, str(check["reason"]))
		return
	var ls: LaneSync = room.lanes.get(room.coop_survivor)
	if ls != null and ls.local:
		if ls.support_count >= SUPPORT_MAX_QUEUED:
			room._commit_ack(seat, seq, false, "rate_limited")
			return
		var rate := maxi(1, lane.tick_rate())
		var t := maxi(maxi(ls.confirmed, lane.tick()), int(ls.clock * float(rate))) + SUPPORT_LEAD_TICKS
		if not ls.supports.has(t):
			ls.supports[t] = []
		(ls.supports[t] as Array).append({"kind": kind, "unit_id": unit_id})
		ls.support_count += 1
		room._commit_ack(seat, seq, true, "")
		room._send(room.coop_survivor, {"t": "lane_support", "tick": t, "kind": kind, "unit_id": unit_id, "match_seq": room.match_seq})
		return
	lane.sim.play_support("player", kind, unit_id)
	room._commit_ack(seat, seq, true, "")
	room._flush_events()


static func _apply_lane_supports(room, seat_name: String, t: int) -> void:
	var ls: LaneSync = room.lanes[seat_name]
	if not ls.supports.has(t):
		return
	var lane: BattleRunner = room.coop_runners[seat_name]
	for item in ls.supports[t]:
		lane.sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
	ls.support_count -= (ls.supports[t] as Array).size()
	ls.supports.erase(t)


# The replay has stopped: each queued play gets its ack without taking effect.
static func drop_lane_inputs(room, seat_name: String) -> void:
	var ls: LaneSync = room.lanes.get(seat_name)
	if ls == null:
		return
	var seat: Seat = room.seats[seat_name]
	var ticks := ls.inputs.keys()
	ticks.sort()
	for t in ticks:
		for item in ls.inputs[t]:
			room._commit_ack(seat, int(item["seq"]), false, "not_playing")
	ls.inputs.clear()
	ls.input_count = 0
	ls.queued_seqs.clear()


static func retire_lanes(room) -> void:
	for n in room.lanes:
		drop_lane_inputs(room, str(n))
	room.lanes.clear()


# Returns the lane to the server's authority: it then runs in real time and sends events and snapshots to this seat. With
# notify = false the caller sends start and a snapshot itself (reconnect).
static func lane_fallback(room, seat_name: String, reason: String, notify: bool = true) -> void:
	var ls: LaneSync = room.lanes.get(seat_name)
	if ls == null or not ls.local:
		return
	# Queued support takes effect now. Do this before the flush below, because the following snapshot already includes these events for
	# this seat.
	var support_ticks := ls.supports.keys()
	support_ticks.sort()
	for t in support_ticks:
		for item in ls.supports[t]:
			(room.coop_runners[seat_name] as BattleRunner).sim.play_support("player", str(item["kind"]), str(item["unit_id"]))
	ls.supports.clear()
	ls.support_count = 0
	# Send replayed events to the other viewers first (this seat still counts as local), or it would get them again after the
	# snapshot.
	room._flush_events()
	ls.local = false
	var seat: Seat = room.seats[seat_name]
	drop_lane_inputs(room, seat_name)
	ls.hashes.clear()
	var lane: BattleRunner = room.coop_runners.get(seat_name)
	room._log_info("coop_lane_fallback", {"seat": seat_name, "reason": reason, "tick": lane.tick() if lane != null else -1, "match_seq": room.match_seq})
	if notify and seat.connected:
		room._send(seat_name, {"t": "lane_mode", "mode": "server", "reason": reason, "match_seq": room.match_seq})
		room._send_snapshot(seat)
