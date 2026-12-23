extends SceneTree

# Support in the deciding co-op duel (docs/coop_duel_adventure.md):
# - core: guests are not members of the seat, support costs the supporter's own balls, is refused
#   when a partner is out, cooling down, fainted or too expensive, and a guest is never promoted;
# - determinism: client and server fingerprints agree when support lands on the same tick;
# - room: the loser's team joins as guests, and support is scheduled and relayed to the survivor. It
#   applies at once in server mode; a relay that comes too late returns the lane to the server.
# Neither the survivor nor a round 1 player can send support.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const BattleSimFactory := preload("res://server/battle_sim_factory.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")
const Serde := preload("res://scripts/net/serde.gd")
const Room := preload("res://server/room.gd")

const SURVIVOR := ["charmander", "squirtle", "pikachu"]
const LOSER := ["bulbasaur", "geodude", "abra"]
const BOT := ["rattata", "spearow", "sandshrew"]

var failures: Array[String] = []
var cfg = null


class Conn:
	extends RefCounted
	var sent: Array = []
	func send(message: Dictionary) -> void:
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


func _initialize() -> void:
	cfg = BattleConfig.load_default().for_adventure()
	_test_core()
	_test_lockstep()
	_test_room()
	if failures.is_empty():
		print("PASS test_coop_support")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		quit(1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _match(guests: Array = LOSER) -> Dictionary:
	return {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": SURVIVOR.duplicate(), "guests": guests.duplicate()},
		{"side": "opponent", "team": "B", "roster": BOT.duplicate()}]}


func _until(sim, cond: Callable, max_ticks: int = 600) -> bool:
	for i in max_ticks:
		if cond.call():
			return true
		sim.step()
	return cond.call()


func _test_core() -> void:
	var sim = BattleSim.new(cfg, 5, {"player": 1, "opponent": 2}, _match())
	var guests: Array = sim.guests.get("player", [])
	_check(guests.size() == 3 and not (sim.teams["player"] as Array).has(guests[0]), "guests are built but not team members")
	_check(sim.support.has("player") and not sim.support.has("opponent"), "only the supported side has a support meter")
	_check(sim.get_bench_units("player").all(func(u): return not guests.has(u.id)), "guests are not swappable bench units")
	# A swap card must not bring a guest onto the field
	var swap_seen := false
	for card in sim.get_hand("player"):
		if str((card as Dictionary).get("kind", "")) == "swap":
			swap_seen = true
			var r: Dictionary = sim.can_play_card("player", str(card["card_id"]), {"unit_id": guests[0]})
			_check(not bool(r.get("ok", true)), "swap card cannot bring a guest in (%s)" % str(r))
	_check(swap_seen, "the persistent swap card is in hand")
	_check(sim.pick_swap_target("player", guests[0]) == "", "pick_swap_target refuses guests")
	var no_guest = BattleSim.new(cfg, 5, {"player": 1, "opponent": 2}, _match([]))
	_check(no_guest.guests.is_empty() and no_guest.support.is_empty(), "no guests -> no support")
	_until(sim, func(): return sim.get_active_unit("player") != null and sim.get_active_unit("player").is_on_field() and sim.get_active_unit("player").state != "entering")
	var balls_before: int = int(sim.get_side_state("player")["pokeballs"])
	var start_support: int = int(sim.support["player"]["pokeballs"])
	_check(sim.play_support("player", "shield"), "support shield plays")
	_check(sim.get_active_unit("player").has_shield() and int(sim.support["player"]["pokeballs"]) == start_support - 1, "shield applied and paid from the support meter")
	_check(int(sim.get_side_state("player")["pokeballs"]) == balls_before, "survivor's own balls untouched")
	_check(not sim.play_support("player", "partner", "player_0"), "a team member is not a guest")
	_check(int(sim.support["player"]["pokeballs"]) >= 2 or str(sim.can_support("player", "partner", guests[0])["reason"]) == "insufficient_pokeballs", "partner needs 2 balls")
	_until(sim, func(): return int(sim.support["player"]["pokeballs"]) >= 2, 2000)
	_check(sim.play_support("player", "partner", guests[0]) and str(sim.partner["player"]) == guests[0], "guest summoned as partner")
	_check(str(sim.can_support("player", "partner", guests[1])["reason"]) == "partner_active", "one partner at a time")
	sim.partner["player"] = ""
	_check(str(sim.can_support("player", "partner", guests[0])["reason"]) == "on_field", "a guest already on the field cannot be summoned again")
	sim.partner["player"] = guests[0]
	sim.drain_events()
	_until(sim, func(): return str(sim.partner["player"]) == "", 400)
	_check(sim.units[guests[0]].partner_cooldown > 0.0 and str(sim.can_support("player", "partner", guests[0])["reason"]) in ["cooldown", "insufficient_pokeballs"], "guest goes on recall cooldown")
	# Snapshot round trip
	var mirror = BattleSim.new(cfg, 1)
	mirror.load_snapshot(Serde.decode(JSON.parse_string(Serde.to_json(sim.snapshot("")))))
	_check((mirror.guests.get("player", []) as Array) == guests and int(mirror.support["player"]["pokeballs"]) == int(sim.support["player"]["pokeballs"]) and mirror.units.has(guests[2]), "snapshot keeps guests and the support meter")
	# When the survivor's team falls, a guest partner does not take over and the match ends
	var end_sim = BattleSim.new(cfg, 6, {"player": 1, "opponent": 2}, _match())
	_until(end_sim, func(): return end_sim.get_active_unit("player") != null and end_sim.get_active_unit("player").state != "entering")
	end_sim.support["player"]["pokeballs"] = 5
	_check(end_sim.play_support("player", "partner", end_sim.guests["player"][0]), "partner out before the wipe")
	for uid in end_sim.teams["player"]:
		end_sim.units[uid].hp = 0
	end_sim.step()
	end_sim.step()
	_check(end_sim.is_over and end_sim.winner_team == "B", "a guest partner does not keep a wiped team alive")


# Client path (spec through JSON) and server path apply support on the same tick and agree every
# second.
func _test_lockstep() -> void:
	var spec := CoopLane.make_spec(424242, {"player": 11, "opponent": 12}, _match(), "default", "")
	var lane = BattleRunner.new(BattleSimFactory.create)
	lane.prepare(int(spec["seed"]), spec["draw_seeds"], spec["match"])
	lane.enable_tactics("opponent", "default")
	var client = CoopLane.build(cfg, CoopLane.from_wire(Serde.decode(JSON.parse_string(Serde.to_json(CoopLane.to_wire(spec))))))
	var server = lane.sim
	var plan := {}   # tick -> [kind, unit_id]
	var hashes := {}
	var guests: Array = client.guests["player"]
	var used := 0
	while not client.is_over and client.tick < 6000:
		client.step()
		if client.tick % 30 == 0:
			hashes[client.tick] = client.state_hash()
		if plan.has(client.tick):
			client.play_support("player", plan[client.tick][0], plan[client.tick][1])
		# Supporter: summon when possible, else shield a low ally; takes effect 30 ticks later
		if client.tick % 20 == 0:
			var want: Array = []
			for g in guests:
				if bool(client.can_support("player", "partner", g)["ok"]):
					want = ["partner", g]
					break
			if want.is_empty() and bool(client.can_support("player", "shield")["ok"]):
				want = ["shield", ""]
			if not want.is_empty() and not plan.has(client.tick + 30):
				plan[client.tick + 30] = want
				used += 1
	var mismatch := -1
	while server.tick < client.tick and not server.is_over:
		server.step()
		if hashes.has(server.tick) and hashes[server.tick] != server.state_hash():
			mismatch = server.tick
			break
		if plan.has(server.tick):
			server.play_support("player", plan[server.tick][0], plan[server.tick][1])
	_check(used >= 4, "lockstep exercised several supports (%d)" % used)
	_check(mismatch < 0, "support lockstep diverged at tick %d" % mismatch)
	_check(server.is_over == client.is_over and server.winner == client.winner, "same result with supports")


# --- Room

func _make_decider(caps0: Array) -> Dictionary:
	var room = Room.new("sup", {"countdown_seconds": 0.1, "coop_intro_seconds": 0.0}, null, BattleSimFactory.create, 0.0, "coop_pve")
	room.catalog = Catalog.new()
	room.setup_coop("normal", SURVIVOR.duplicate())
	room.open_for_host(0.0)
	room.join_next(0.0, LOSER.duplicate())
	var c0 := Conn.new()
	var c1 := Conn.new()
	room.attach("s0", c0, 0.0, caps0)
	room.attach("s1", c1, 0.0, [Room.LANE_CAP])
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.0)
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.0)
	var at := 0.0
	while room.state != "playing" and at < 2.0:
		at += 0.05
		room.tick(0.05, at)
	# A split first round (s0 wins, s1 loses) leads to the deciding duel
	room.coop_outcomes = {"s0": "win", "s1": "lose"}
	room.coop_active.clear()
	room._check_coop_round(at)
	return {"room": room, "c0": c0, "c1": c1, "now": at}


func _last_start(c: Conn) -> Dictionary:
	var starts: Array = c.of_type("start")
	return starts[-1] if not starts.is_empty() else {}


func _test_room() -> void:
	var p := _make_decider([Room.LANE_CAP])
	var room = p.room
	_check(room.coop_round == 2 and room.coop_survivor == "s0", "split result starts the decider")
	var lane_sim = room.coop_runners["s0"].sim
	var guest_species: Array = []
	for g in lane_sim.guests.get("player", []):
		guest_species.append(str(lane_sim.units[g].creature_id))
	_check(guest_species == LOSER, "decider lane carries the loser's team as guests (%s)" % str(guest_species))
	var start0 := _last_start(p.c0)
	var start1 := _last_start(p.c1)
	_check(start0.has("lane") and not start1.has("lane") and bool(start1.get("spectating", false)), "survivor runs locally, loser watches")
	var wire: Dictionary = start0["lane"]
	_check(((wire["match"]["seats"][0] as Dictionary).get("guests", []) as Array) == LOSER, "lane spec carries the guests")
	# The survivor's client
	var client = CoopLane.build(cfg, CoopLane.from_wire(wire))
	var pending := {}
	var now: float = p.now
	var progress_left := 0.0
	var mseq: int = room.match_seq
	var send_progress := func(h_tick: int, h: String) -> void:
		var msg := {"t": "lane", "tick": client.tick, "match_seq": mseq}
		if h_tick >= 0:
			msg["hash_tick"] = h_tick
			msg["hash"] = h
		room.handle_message("s0", msg, now)
	send_progress.call(0, client.state_hash())
	var seen_relays := 0
	var sent_support := false
	for frame in 200:
		now += 0.05
		var h_tick := -1
		var h := ""
		for k in 2:  # 0.05 s is about 1.5 ticks, so a frame steps 1 or 2
			if k == 1 and frame % 2 == 0:
				break
			client.step()
			if client.tick % 30 == 0:
				h_tick = client.tick
				h = client.state_hash()
			if pending.has(client.tick):
				for item in pending[client.tick]:
					client.play_support("player", item[0], item[1])
				pending.erase(client.tick)
		send_progress.call(h_tick, h)
		room.tick(0.05, now)
		var relays: Array = p.c0.of_type("lane_support")
		while seen_relays < relays.size():
			var r: Dictionary = relays[seen_relays]
			seen_relays += 1
			_check(int(r["tick"]) > client.tick, "relay arrives before its tick")
			if not pending.has(int(r["tick"])):
				pending[int(r["tick"])] = []
			(pending[int(r["tick"])] as Array).append([str(r["kind"]), str(r["unit_id"])])
		if frame == 40 and not sent_support:
			sent_support = true
			room.handle_message("s1", {"t": "support", "seq": 5, "kind": "shield"}, now)
	var ack5: Array = p.c1.of_type("ack").filter(func(a): return int(a["seq"]) == 5)
	_check(ack5.size() == 1 and bool(ack5[0]["ok"]), "loser's support acked")
	_check(seen_relays == 1, "support relayed to the survivor once")
	_check(room.lanes["s0"].local, "lane stays local through the support (no desync)")
	_check(int(lane_sim.support["player"]["pokeballs"]) == int(client.support["player"]["pokeballs"]), "both sides spent the same support balls")
	var used_events: Array = []
	for m in p.c1.of_type("events"):
		for e in m["events"]:
			if str(e.get("type", "")) == "support_used":
				used_events.append(e)
	_check(used_events.size() == 1, "loser sees the support take effect")
	# The survivor cannot send support
	room.handle_message("s0", {"t": "support", "seq": 6, "kind": "shield"}, now)
	_check(str(p.c0.of_type("ack").filter(func(a): return int(a["seq"]) == 6)[0]["reason"]) == "not_supporting", "survivor cannot support itself")
	room.handle_message("s1", {"t": "support", "seq": 7, "kind": "partner", "unit_id": "player_0"}, now)
	_check(str(p.c1.of_type("ack").filter(func(a): return int(a["seq"]) == 7)[0]["reason"]) == "not_guest", "support can only send the loser's own Pokémon")
	# A relay past its tick is refused by the survivor; the server takes over and applies the
	# support
	var balls_before: int = int(lane_sim.support["player"]["pokeballs"])
	lane_sim.support["player"]["pokeballs"] = maxi(balls_before, 2)
	room.handle_message("s1", {"t": "support", "seq": 8, "kind": "shield"}, now)
	var before_decline: int = p.c0.sent.size()
	room.handle_message("s0", {"t": "lane", "tick": client.tick, "decline": true, "match_seq": mseq}, now)
	_check(not room.lanes["s0"].local and room.lanes["s0"].supports.is_empty(), "late relay -> decline -> server mode with the support applied")
	room.tick(0.05, now + 0.05)
	var after: Array = p.c0.sent.slice(before_decline)
	var dup := 0
	for m in after:
		if str(m.get("t", "")) == "events":
			for e in m["events"]:
				if str(e.get("type", "")) == "support_used":
					dup += 1
	_check(dup == 0, "support applied on fallback is not re-sent after the snapshot (%d)" % dup)

	# Without a local lane, support applies on the server at once
	var q := _make_decider([])
	var qroom = q.room
	var qnow: float = q.now
	for i in 20:
		qnow += 0.05
		qroom.tick(0.05, qnow)
	qroom.paused = true
	qroom.handle_message("s1", {"t": "support", "seq": 4, "kind": "shield"}, qnow)
	_check(str(q.c1.of_type("ack").filter(func(a): return int(a["seq"]) == 4)[0]["reason"]) == "not_playing", "no support while paused")
	qroom.paused = false
	qroom.handle_message("s1", {"t": "support", "seq": 5, "kind": "shield"}, qnow)
	var qsim = qroom.coop_runners["s0"].sim
	_check(qsim.get_active_unit("player") != null and qsim.get_active_unit("player").has_shield(), "server-mode lane applies support at once")

	# No support in round 1
	var r_room = Room.new("sup2", {"countdown_seconds": 0.1, "coop_intro_seconds": 0.0}, null, BattleSimFactory.create, 0.0, "coop_pve")
	r_room.catalog = Catalog.new()
	r_room.setup_coop("normal", SURVIVOR.duplicate())
	r_room.open_for_host(0.0)
	r_room.join_next(0.0, LOSER.duplicate())
	var rc := Conn.new()
	r_room.attach("s0", Conn.new(), 0.0, [])
	r_room.attach("s1", rc, 0.0, [])
	r_room._on_ready(r_room.seats.s0, 1, {"ready": true}, 0.0)
	r_room._on_ready(r_room.seats.s1, 1, {"ready": true}, 0.0)
	r_room.tick(0.2, 0.2)
	r_room.handle_message("s1", {"t": "support", "seq": 5, "kind": "shield"}, 0.3)
	var ra: Array = rc.of_type("ack").filter(func(a): return int(a["seq"]) == 5)
	_check(ra.size() == 1 and str(ra[0]["reason"]) == "not_supporting", "no support in round 1")
