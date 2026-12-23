extends SceneTree

# Determinism contract of locally simulated co-op lanes (docs/coop_local_lanes.md):
# - the server path (BattleRunner and battle_sim_factory) and the client path (CoopLane built from
#   the spec after a JSON round trip) have the same state fingerprint every second until the end;
# - an input takes effect after tick T and before T+1, whether steps come one by one or per frame;
# - malformed specs are rejected.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const BattleSimFactory := preload("res://server/battle_sim_factory.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")
const Serde := preload("res://scripts/net/serde.gd")
const Room := preload("res://server/room.gd")


class Conn:
	extends RefCounted
	var sent: Array = []
	func send(message: Dictionary) -> void:
		# A JSON round trip as on a real connection: integers become floats and keys are sorted
		sent.append(Serde.decode(JSON.parse_string(Serde.to_json(message))))
	func close_with(_code: int, _reason: String) -> void:
		pass
	func of_type(t: String) -> Array:
		return sent.filter(func(m): return str(m.get("t", "")) == t)


class Catalog:
	extends RefCounted
	func pick_encounter(_difficulty: String, _seed: int, _avoid: String) -> Dictionary:
		return {"template_id": "pair", "difficulty": "normal", "npc_name_key": "progress.npc.youngster", "terrain": "neutral", "bots": [
			{"side": "b1", "roster": ["rattata", "spearow", "sandshrew"], "profile": "default", "seat_bonus": {}},
			{"side": "b2", "roster": ["meowth", "jigglypuff", "diglett"], "profile": "default", "seat_bonus": {}}]}


# A client running its lane locally: steps in real time, reports progress and fingerprints, and
# stamps plays with their tick.
class FakeClient:
	extends RefCounted
	var room
	var name := ""
	var sim = null
	var acc := 0.0
	var seq := 10
	var progress_left := 0.0
	var hash_tick := -1
	var hash := ""
	var tamper := false
	var silent := false
	var match_seq := 0
	func _init(p_room, p_name: String, cfg, wire: Variant) -> void:
		room = p_room
		name = p_name
		sim = CoopLane.build(cfg, CoopLane.from_wire(wire))
		match_seq = int(p_room.match_seq)
		hash_tick = 0
		hash = sim.state_hash()
	func frame(delta: float, now: float) -> void:
		acc += delta
		while acc >= sim.tick_delta and not sim.is_over:
			sim.step()
			acc -= sim.tick_delta
			if sim.tick % 30 == 0 or sim.is_over:
				hash_tick = sim.tick
				hash = "0000000000000000" if tamper else sim.state_hash()
		progress_left -= delta
		if progress_left <= 0.0 and not silent:
			progress_left = 0.2
			var msg := {"t": "lane", "tick": sim.tick, "match_seq": match_seq}
			if hash_tick >= 0:
				msg["hash_tick"] = hash_tick
				msg["hash"] = hash
				hash_tick = -1
			if sim.is_over:
				msg["over"] = true
			room.handle_message(name, msg, now)
	func play(now: float) -> bool:
		var foe = sim.get_active_unit("opponent")
		for card in sim.get_hand("player"):
			var cid := str((card as Dictionary).get("card_id", ""))
			for target in [{}, {"point": foe.position} if foe != null else {}]:
				if bool(sim.can_play_card("player", cid, target).get("ok", false)):
					var at: int = sim.tick
					sim.play_card("player", cid, target)
					seq += 1
					room.handle_message(name, {"t": "play_card", "seq": seq, "card_id": cid, "target": target, "tick": at, "match_seq": match_seq}, now)
					return true
		return false

var failures: Array[String] = []


func _initialize() -> void:
	var cfg = BattleConfig.load_default().for_adventure()
	_test_wire()
	_test_room_local(cfg)
	_test_room_fallbacks(cfg)
	_test_room_review_cases(cfg)
	_test_room_review2(cfg)
	for case in [
		{"seed": 9123456789012345678, "player": ["charmander", "squirtle", "pikachu"], "bot": ["rattata", "spearow", "sandshrew"], "bonus": {}, "profile": "default", "terrain": ""},
		{"seed": 4242, "player": ["bulbasaur", "geodude", "abra"], "bot": ["oddish", "paras", "venonat"], "bonus": {"start_stage": 2, "stat_mult": {"hp": 1.1, "attack": 1.05}}, "profile": "aggressive", "terrain": "grass"},
	]:
		_test_lockstep(cfg, case)
	if failures.is_empty():
		print("PASS test_coop_local_lanes")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		quit(1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _spec(case: Dictionary) -> Dictionary:
	var bot := {"side": "opponent", "team": "B", "roster": (case["bot"] as Array).duplicate()}
	bot.merge(case["bonus"], true)
	var match_info := {"mode": "1v1", "seats": [{"side": "player", "team": "A", "roster": (case["player"] as Array).duplicate()}, bot]}
	return CoopLane.make_spec(int(case["seed"]), {"player": int(case["seed"]) ^ 0x5555, "opponent": int(case["seed"]) ^ 0x7777}, match_info, str(case["profile"]), str(case["terrain"]))


func _test_lockstep(cfg, case: Dictionary) -> void:
	var spec := _spec(case)
	# Server: built like room._prepare_coop_runner; _replay repeats these steps
	var lane = BattleRunner.new(BattleSimFactory.create)
	lane.prepare(int(spec["seed"]), spec["draw_seeds"], spec["match"])
	lane.enable_tactics("opponent", str(spec["profile"]))
	lane.apply_opening_terrain(str(spec["terrain"]), "opponent")
	# Client: the spec goes through JSON
	var wire: Variant = Serde.decode(JSON.parse_string(Serde.to_json(CoopLane.to_wire(spec))))
	var parsed := CoopLane.from_wire(wire)
	_check(not parsed.is_empty(), "wire spec parses")
	if parsed.is_empty():
		return
	_check(int(parsed["seed"]) == int(spec["seed"]), "63-bit seed survives JSON")
	var client = CoopLane.build(cfg, parsed)
	_check(lane.sim.state_hash() == client.state_hash(), "tick 0 hash matches (%s)" % case["profile"])
	# The client steps in uneven frames and plays between them; the server applies each input on the
	# same tick
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var inputs: Dictionary = {}   # tick -> [card_id, target]
	var acc := 0.0
	var client_hashes := {}
	var guard := 0
	while not client.is_over and guard < 20000:
		guard += 1
		acc += rng.randf_range(0.004, 0.09)
		while acc >= client.tick_delta and not client.is_over:
			client.step()
			acc -= client.tick_delta
			if client.tick % 30 == 0:
				client_hashes[client.tick] = client.state_hash()
		if client.tick % 40 < 3 and not inputs.has(client.tick):
			var play := _pick_play(client)
			if not play.is_empty() and client.play_card("player", play[0], play[1]):
				inputs[client.tick] = play
	_check(client.is_over, "client lane finishes (%s)" % case["profile"])
	_check(inputs.size() >= 5, "client played several cards (%d)" % inputs.size())
	var r := _replay(spec, inputs, client_hashes, client.tick, 0)
	_check(int(r["mismatch"]) < 0, "server replay diverged at tick %d (%s)" % [r["mismatch"], case["profile"]])
	_check(bool(r["over"]) and int(r["tick"]) == client.tick and str(r["winner"]) == str(client.winner), "same end tick and winner (%s)" % case["profile"])
	_check(int(r["compared"]) >= 30, "compared %d hashes" % r["compared"])
	# The fingerprint must notice a first card that lands one tick late
	var shifted := _replay(spec, inputs, client_hashes, client.tick, 1)
	_check(int(shifted["mismatch"]) >= 0, "one-tick input shift is detected (%s)" % case["profile"])


# Replays on the server tick by tick, applying each input after its tick. shift_first delays the
# first card.
func _replay(spec: Dictionary, inputs: Dictionary, client_hashes: Dictionary, end_tick: int, shift_first: int) -> Dictionary:
	var lane = BattleRunner.new(BattleSimFactory.create)
	lane.prepare(int(spec["seed"]), spec["draw_seeds"], spec["match"])
	lane.enable_tactics("opponent", str(spec["profile"]))
	lane.apply_opening_terrain(str(spec["terrain"]), "opponent")
	var server = lane.sim
	var plan := {}
	var ticks := inputs.keys()
	ticks.sort()
	for i in ticks.size():
		plan[int(ticks[i]) + (shift_first if i == 0 else 0)] = inputs[ticks[i]]
	var compared := 0
	var mismatch := -1
	while true:
		if plan.has(server.tick):
			var r: Dictionary = lane.try_play("player", str(plan[server.tick][0]), plan[server.tick][1])
			if not bool(r["ok"]):
				mismatch = server.tick
				break
		if server.is_over or server.tick >= end_tick:
			break
		server.step()
		if client_hashes.has(server.tick):
			compared += 1
			if client_hashes[server.tick] != server.state_hash():
				mismatch = server.tick
				break
	return {"mismatch": mismatch, "compared": compared, "over": server.is_over, "tick": server.tick, "winner": server.winner}


# The first card playable on its default target or on the enemy position.
func _pick_play(sim) -> Array:
	var foe = sim.get_active_unit("opponent")
	for card in sim.get_hand("player"):
		var cid := str((card as Dictionary).get("card_id", ""))
		for target in [{}, {"point": foe.position} if foe != null else {}]:
			if bool(sim.can_play_card("player", cid, target).get("ok", false)):
				return [cid, target]
	return []


func _test_wire() -> void:
	var spec := _spec({"seed": 1, "player": ["pikachu"], "bot": ["rattata"], "bonus": {}, "profile": "default", "terrain": ""})
	var good := CoopLane.to_wire(spec)
	_check(not CoopLane.from_wire(good).is_empty(), "round trip")
	for bad in [null, "x", {}, {"seed": 1}, _with(good, "seed", 12), _with(good, "seed", "12x"), _with(good, "draw_seeds", {"player": "1"}),
		_with(good, "match", {"mode": "2v2", "seats": []}), _with(good, "profile", 3)]:
		_check(CoopLane.from_wire(bad).is_empty(), "rejects malformed spec %s" % str(bad))


func _with(d: Dictionary, k: String, v: Variant) -> Dictionary:
	var out := d.duplicate(true)
	out[k] = v
	return out


func _make_room(caps0: Array, caps1: Array) -> Dictionary:
	var room = Room.new("lane", {"countdown_seconds": 0.1, "coop_intro_seconds": 0.0}, null, BattleSimFactory.create, 0.0, "coop_pve")
	room.catalog = Catalog.new()
	room.setup_coop("normal", ["charmander", "squirtle", "pikachu"])
	room.open_for_host(0.0)
	room.join_next(0.0, ["bulbasaur", "geodude", "abra"])
	var c0 := Conn.new()
	var c1 := Conn.new()
	room.attach("s0", c0, 0.0, caps0)
	room.attach("s1", c1, 0.0, caps1)
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.0)
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.0)
	var at := 0.0
	while room.state != "playing" and at < 2.0:
		at += 0.05
		room.tick(0.05, at)
	return {"room": room, "c0": c0, "c1": c1, "now": at}


# Only the capable seat gets a lane. The room follows its progress, sends it no snapshots or events,
# stays in sync through many plays and ends with the same result.
func _test_room_local(cfg) -> void:
	var p := _make_room([Room.LANE_CAP], [])
	var room = p.room
	_check(room.state == "playing", "room starts playing")
	var start0: Array = p.c0.of_type("start")
	var start1: Array = p.c1.of_type("start")
	_check(start0.size() == 1 and (start0[0] as Dictionary).has("lane"), "capable client receives the lane spec")
	_check(start1.size() == 1 and not (start1[0] as Dictionary).has("lane"), "old client stays on server snapshots")
	_check(p.c0.of_type("snapshot").is_empty() and not p.c1.of_type("snapshot").is_empty(), "no initial snapshot for the local lane")
	var client := FakeClient.new(room, "s0", cfg, start0[0]["lane"])
	# A split result may install the next decider runner before this loop exits.
	# Retain the exact replay whose inputs/end tick this client is reporting.
	var replay_runner = room.coop_runners["s0"]
	var replay_lane = room.lanes["s0"]
	var now: float = p.now
	var plays := 0
	var frames := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	while room.state == "playing" and frames < 30000:
		frames += 1
		var dt := rng.randf_range(0.01, 0.05)
		now += dt
		client.frame(dt, now)
		if frames % 37 == 0 and client.play(now):
			plays += 1
		room.tick(dt, now)
		if not room.lanes.has("s0") or not (room.lanes["s0"]).local:
			break
		if client.sim.is_over and room.coop_outcomes.has("s0"):
			break
	print("local lane: plays=%d end_tick=%d server_tick=%d outcome=%s" % [plays, client.sim.tick, replay_runner.tick(), str(room.coop_outcomes.get("s0", ""))])
	_check(replay_lane.local, "initial lane stays local through its match (plays %d)" % plays)
	_check(plays >= 5, "client played several cards (%d)" % plays)
	_check(client.sim.is_over and room.coop_outcomes.has("s0"), "server finished the replayed lane")
	_check(str(room.coop_outcomes.get("s0", "")) == ("win" if str(client.sim.winner_team) == "A" else "lose"), "server outcome matches the client")
	_check(replay_runner.is_over() and replay_runner.tick() == client.sim.tick, "server ended on the client's end tick")
	var acks: Array = p.c0.of_type("ack").filter(func(a): return int(a["seq"]) > 10)
	_check(acks.size() == plays and acks.all(func(a): return bool(a["ok"])), "every local input acked ok (%d/%d)" % [acks.size(), plays])
	var lane_events := 0
	for message in p.c0.sent:
		var kind := str(message.get("t", ""))
		if kind == "start" and int(message.get("match_seq", 0)) != client.match_seq:
			break # The next lane can send events to this seat as a spectator.
		if kind == "events":
			lane_events += 1
	_check(lane_events == 0, "no events sent while the initial lane is local (%d)" % lane_events)
	_check(p.c0.of_type("lane_mode").is_empty(), "no fallback")


func _run_frames(p: Dictionary, client: FakeClient, seconds: float, also: Array = []) -> void:
	var t := 0.0
	while t < seconds:
		t += 0.05
		p["now"] = float(p["now"]) + 0.05
		if client != null:
			client.frame(0.05, p["now"])
		for c in also:
			(c as FakeClient).frame(0.05, p["now"])
		p.room.tick(0.05, p["now"])


func _fallback_reason(c: Conn) -> String:
	var m: Array = c.of_type("lane_mode")
	return "" if m.is_empty() else str(m[-1].get("reason", ""))


func _test_room_fallbacks(cfg) -> void:
	# A fingerprint mismatch returns the lane to the server, which sends a snapshot and resumes real
	# time
	var p := _make_room([Room.LANE_CAP], [Room.LANE_CAP])
	var client := FakeClient.new(p.room, "s0", cfg, p.c0.of_type("start")[0]["lane"])
	var other := FakeClient.new(p.room, "s1", cfg, p.c1.of_type("start")[0]["lane"])
	_run_frames(p, client, 2.0, [other])
	_check(p.room.lanes["s0"].local and p.room.coop_runners["s0"].tick() >= 40, "lane follows client progress")
	client.tamper = true
	_run_frames(p, client, 1.5, [other])
	_check(not p.room.lanes["s0"].local and _fallback_reason(p.c0) == "desync", "tampered hash -> desync fallback (%s)" % _fallback_reason(p.c0))
	var snaps_before: int = p.c0.of_type("snapshot").size()
	var tick_before: int = p.room.coop_runners["s0"].tick()
	_run_frames(p, null, 1.0, [other])
	_check(p.c0.of_type("snapshot").size() > snaps_before + 3 and p.room.coop_runners["s0"].tick() >= tick_before + 25, "fallback lane runs on server time with snapshots")
	_check(p.room.lanes["s1"].local, "teammate's lane unaffected")
	# A silent client falls too far behind and is dropped for lag
	other.silent = true
	_run_frames(p, null, Room.LANE_MAX_LAG + 1.0)
	_check(not p.room.lanes["s1"].local and _fallback_reason(p.c1) == "lag", "stalled client -> lag fallback (%s)" % _fallback_reason(p.c1))

	# A reconnected client's start carries no lane
	p = _make_room([Room.LANE_CAP], [])
	client = FakeClient.new(p.room, "s0", cfg, p.c0.of_type("start")[0]["lane"])
	_run_frames(p, client, 1.0)
	var c2 := Conn.new()
	p.room.attach("s0", c2, p["now"], [Room.LANE_CAP])
	var restart: Array = c2.of_type("start")
	_check(not p.room.lanes["s0"].local and restart.size() == 1 and not (restart[0] as Dictionary).has("lane") and not c2.of_type("snapshot").is_empty(), "reconnect -> server lane, start without lane + snapshot")

	# An input for a tick already passed is rejected and returns the lane to the server
	p = _make_room([Room.LANE_CAP], [])
	client = FakeClient.new(p.room, "s0", cfg, p.c0.of_type("start")[0]["lane"])
	_run_frames(p, client, 1.0)
	p.room.handle_message("s0", {"t": "play_card", "seq": 50, "card_id": "x", "target": {}, "tick": 1, "match_seq": p.room.match_seq}, p["now"])
	_check(not p.room.lanes["s0"].local and _fallback_reason(p.c0) == "late_input", "late input -> fallback (%s)" % _fallback_reason(p.c0))
	var late_ack: Array = p.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 50)
	_check(late_ack.size() == 1 and not bool(late_ack[0]["ok"]), "late input acked once, not ok")

	# A client that refuses to run locally (other config, invalid spec) returns the lane at once
	p = _make_room([Room.LANE_CAP], [])
	p.room.handle_message("s0", {"t": "lane", "tick": 0, "decline": true, "match_seq": p.room.match_seq}, p["now"])
	_check(not p.room.lanes["s0"].local and _fallback_reason(p.c0) == "declined", "decline -> fallback")

	# During the intro the lane waits, whatever progress the client reports
	var room = Room.new("lane", {"countdown_seconds": 0.1, "coop_intro_seconds": 1.0}, null, BattleSimFactory.create, 0.0, "coop_pve")
	room.catalog = Catalog.new()
	room.setup_coop("normal", ["charmander", "squirtle", "pikachu"])
	room.open_for_host(0.0)
	room.join_next(0.0, ["bulbasaur", "geodude", "abra"])
	var c0 := Conn.new()
	room.attach("s0", c0, 0.0, [Room.LANE_CAP])
	room.attach("s1", Conn.new(), 0.0, [])
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.0)
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.0)
	room.tick(0.2, 0.2)
	room.handle_message("s0", {"t": "lane", "tick": 200, "match_seq": room.match_seq}, 0.3)
	room.tick(0.5, 0.8)
	_check(room.state == "playing" and room.coop_runners["s0"].tick() == 0, "no lane progress during the intro")
	room.tick(0.6, 1.4)
	room.tick(0.1, 1.5)
	var t0: int = room.coop_runners["s0"].tick()
	_check(t0 > 0 and t0 <= Room.LANE_SLACK_TICKS + 6, "after intro the lane is capped by server time (%d)" % t0)


# Progress of an earlier match is ignored, a repeated seq gets one ack, plays queue while paused,
# and the replay work per frame is bounded.
func _test_room_review_cases(cfg) -> void:
	var p := _make_room([Room.LANE_CAP], [])
	var room = p.room
	var client := FakeClient.new(room, "s0", cfg, p.c0.of_type("start")[0]["lane"])
	_run_frames(p, client, 1.0)
	var ls = room.lanes["s0"]
	var before: int = ls.confirmed
	room.handle_message("s0", {"t": "lane", "tick": 3054, "over": true, "match_seq": room.match_seq - 1}, p["now"])
	room.handle_message("s0", {"t": "lane", "tick": 3054, "over": true}, p["now"])
	_check(ls.confirmed == before and ls.client_over_tick < 0, "stale or unlabelled progress is ignored")
	# A repeated queued seq stays silent and gets exactly one ack when it takes effect
	var future: int = client.sim.tick + 20
	var hand: Array = client.sim.get_hand("player")
	room.handle_message("s0", {"t": "play_card", "seq": 90, "card_id": str(hand[0]["card_id"]), "target": {}, "tick": future, "match_seq": room.match_seq}, p["now"])
	room.handle_message("s0", {"t": "play_card", "seq": 90, "card_id": str(hand[0]["card_id"]), "target": {}, "tick": future, "match_seq": room.match_seq}, p["now"])
	_check(p.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 90).is_empty(), "queued seq: no premature stale_seq")
	_run_frames(p, client, 1.5)
	_check(p.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 90).size() == 1, "queued seq acked exactly once")
	# A late play from the previous match does not enter this lane
	var p2 := _make_room([Room.LANE_CAP], [])
	p2.room.handle_message("s0", {"t": "play_card", "seq": 91, "card_id": "x", "target": {}, "tick": 5, "match_seq": p2.room.match_seq - 1}, p2["now"])
	var a91: Array = p2.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 91)
	_check(a91.size() == 1 and str(a91[0]["reason"]) == "not_playing" and p2.room.lanes["s0"].local, "previous-match card is refused without fallback")
	# While paused, a local play queues instead of being refused
	p2.room.paused = true
	p2.room.handle_message("s0", {"t": "play_card", "seq": 92, "card_id": "y", "target": {}, "tick": 10, "match_seq": p2.room.match_seq}, p2["now"])
	_check(p2.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 92).is_empty() and p2.room.lanes["s0"].input_count == 1, "local card during pause is queued")
	p2.room.paused = false
	# Replay limit per frame
	var p3 := _make_room([Room.LANE_CAP], [])
	var ls3 = p3.room.lanes["s0"]
	ls3.clock = 10.0
	p3.room.handle_message("s0", {"t": "lane", "tick": 300, "match_seq": p3.room.match_seq}, p3["now"])
	p3.room.tick(0.01, float(p3["now"]) + 0.01)
	_check(p3.room.coop_runners["s0"].tick() <= Room.LANE_MAX_STEPS, "replay per frame is capped (%d)" % p3.room.coop_runners["s0"].tick())
	# Falling back to the server acknowledges every queued play once
	var p4 := _make_room([Room.LANE_CAP], [])
	p4.room.handle_message("s0", {"t": "play_card", "seq": 93, "card_id": "z", "target": {}, "tick": 40, "match_seq": p4.room.match_seq}, p4["now"])
	p4.room.handle_message("s0", {"t": "lane", "tick": 0, "decline": true, "match_seq": p4.room.match_seq}, p4["now"])
	var a93: Array = p4.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 93)
	_check(a93.size() == 1 and not bool(a93[0]["ok"]), "queued input acked on fallback")


# A stalled server that catches up over several frames is not client lag; a tick-stamped play needs
# match_seq.
func _test_room_review2(cfg) -> void:
	var p := _make_room([Room.LANE_CAP], [])
	var client := FakeClient.new(p.room, "s0", cfg, p.c0.of_type("start")[0]["lane"])
	_run_frames(p, client, 1.0)
	# The server stalls for 6 s: the client keeps reporting while the server gets the whole time in
	# one frame
	for i in 120:
		client.frame(0.05, float(p["now"]) + 0.05 * float(i + 1))
	p["now"] = float(p["now"]) + 6.0
	p.room.tick(6.0, p["now"])
	_check(p.room.lanes["s0"].local, "server stall does not count as client lag")
	_run_frames(p, client, 1.0)
	_check(p.room.lanes["s0"].local and p.room.coop_runners["s0"].tick() >= client.sim.tick - 20, "server catches up after its stall")
	p.room.handle_message("s0", {"t": "play_card", "seq": 95, "card_id": "z", "target": {}, "tick": client.sim.tick + 5}, p["now"])
	var a95: Array = p.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 95)
	_check(a95.size() == 1 and str(a95[0]["reason"]) == "not_playing" and p.room.lanes["s0"].local, "tick without match_seq is refused")
