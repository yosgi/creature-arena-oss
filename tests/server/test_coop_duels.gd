extends SceneTree

const Room := preload("res://server/room.gd")
const StubSim := preload("res://tests/support/server_stub_sim.gd")

class Conn:
	extends RefCounted
	var sent: Array = []
	func send(message: Dictionary) -> void:
		sent.append(message)
	func close_with(_code: int, _reason: String) -> void:
		pass

class Catalog:
	extends RefCounted
	func pick_encounter(_difficulty: String, _seed: int, _avoid: String) -> Dictionary:
		return {"template_id": "pair", "difficulty": "normal", "npc_name_key": "progress.npc.youngster", "terrain": "neutral", "bots": [
			{"side": "b1", "roster": ["rattata", "spearow", "sandshrew"], "profile": "default", "seat_bonus": {}},
			{"side": "b2", "roster": ["meowth", "jigglypuff", "diglett"], "profile": "default", "seat_bonus": {}}]}

var failures: Array[String] = []

func _initialize() -> void:
	_run()
	if failures.is_empty():
		print("test_coop_duels: passed")
		quit(0)
	else:
		for item in failures:
			printerr("FAIL: ", item)
		quit(1)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)

func _make_room(outcomes: Array[String], extra_config: Dictionary = {}) -> Dictionary:
	var made: Array = []
	var factory := func(seed: int, draw_seeds: Dictionary, match_info: Dictionary):
		var sim = StubSim.new(seed, draw_seeds, match_info)
		sim.time_limit = 0.4
		var desired := outcomes[mini(made.size(), outcomes.size() - 1)]
		sim.drain_a = 0.01 if desired == "win" else 0.4
		sim.drain_b = 0.4 if desired == "win" else 0.01
		made.append(sim)
		return sim
	var config := {"countdown_seconds": 0.1, "snapshot_hz": 8}
	config.merge(extra_config, true)
	var room = Room.new("test", config, null, factory, 0.0, "coop_pve")
	room.catalog = Catalog.new()
	room.setup_coop("normal", ["bulbasaur", "charmander", "squirtle"])
	room.open_for_host(0.0)
	room.join_next(0.0, ["caterpie", "weedle", "pidgey"])
	var c0 := Conn.new()
	var c1 := Conn.new()
	room.attach("s0", c0, 0.0)
	room.attach("s1", c1, 0.0)
	return {"room": room, "sims": made, "c0": c0, "c1": c1}

func _advance(room, seconds: float) -> void:
	var at: float = float(room._now)
	var steps := int(ceil(seconds / 0.1))
	for i in steps:
		at += 0.1
		room.tick(0.1, at)

func _run() -> void:
	var p := _make_room(["win", "win"])
	var room = p.room
	_check(room.state == "planning" and room.planning_left == 60.0, "both players receive 60 seconds")
	_check(room.room_state().seats.b1.roster.size() == 3 and room.room_state().seats.b2.roster.size() == 3, "both opposing lineups visible before ready")
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.1)
	_check(room.state == "planning", "one ready player still has planning time")
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.2)
	_advance(room, 0.2)
	_check(room.state == "playing" and p.sims.size() == 2, "two independent 1v1 simulations start")
	_check(p.sims[0].mode == "1v1" and p.sims[1].mode == "1v1" and p.sims[0].match_param.seats[0].roster != p.sims[1].match_param.seats[0].roster, "each player uses own lineup")
	_advance(room, 1.0)
	_check(room.state == "finished" and room.result.winner_team == "A", "two wins advance")

	p = _make_room(["lose", "lose"])
	room = p.room
	_advance(room, 60.2)
	_check(room.state != "planning" and p.sims.size() == 2, "planning timeout auto readies both players")
	_advance(room, 1.0)
	_check(room.state == "finished" and room.result.winner_team == "B", "two losses fail")

	p = _make_room(["win", "lose", "win"])
	room = p.room
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.1)
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.1)
	_advance(room, 0.5)
	_check(room.state == "playing" and room.coop_round == 2 and room.coop_survivor == "s0" and p.sims.size() == 3, "split result starts survivor against other trainer")
	var spectator_snapshot: Dictionary = room._runner_for("s1").snapshot_for("")
	_check((spectator_snapshot.get("hand", []) as Array).is_empty(), "spectator receives no survivor hand")
	room._on_play_card(room.seats.s1, 2, {"card_id": "player_c1"}, room._now)
	_check((p.c1.sent.back() as Dictionary).get("reason", "") == "spectating", "spectator cannot play cards")
	_advance(room, 1.0)
	_check(room.state == "finished" and room.result.winner_team == "A", "survivor win completes challenge")
	_test_intro()


# Every round starts with the versus intro: neither lane steps nor accepts plays, and start carries
# the seconds left.
func _test_intro() -> void:
	var p := _make_room(["win", "lose", "win"], {"coop_intro_seconds": 1.0})
	var room = p.room
	room._on_ready(room.seats.s0, 1, {"ready": true}, 0.1)
	room._on_ready(room.seats.s1, 1, {"ready": true}, 0.1)
	_advance(room, 0.2)
	_check(room.state == "playing" and room.intro_left > 0.0, "intro holds the first round")
	var start: Dictionary = {}
	for m in p.c0.sent:
		if str((m as Dictionary).get("t", "")) == "start":
			start = m
	_check(float(start.get("intro_left", 0.0)) > 0.5, "start carries intro_left")
	_advance(room, 0.6)
	_check(p.sims[0].tick == 0 and p.sims[1].tick == 0, "lanes do not advance during intro")
	room._on_play_card(room.seats.s0, 2, {"card_id": "player_c1"}, room._now)
	_check((p.c0.sent.back() as Dictionary).get("reason", "") == "not_playing", "cards rejected during intro")
	_advance(room, 0.6)
	_check(room.intro_left == 0.0 and p.sims[0].tick > 0, "lanes start after intro")
	_advance(room, 1.0)
	_check(room.coop_round == 2 and room.intro_left > 0.0 and p.sims[2].tick == 0, "decider round gets its own intro")
	_advance(room, 2.0)
	_check(room.state == "finished" and room.result.winner_team == "A", "decider finishes after intro")
