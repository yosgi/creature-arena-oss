extends SceneTree
# One prologue match per child process. No network listener, only stdin/stdout.
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const Schema = preload("res://server/ws_schema.gd")
const Serde = preload("res://scripts/net/serde.gd")


func _initialize():
	var spec = JSON.parse_string(OS.read_string_from_stdin())
	if not spec is Dictionary:
		quit(1)
		return
	var coop: bool = spec.coop
	var sides := ["a1", "a2"] if coop else ["player","opponent"]
	var seats := []
	var seeds := {}
	for i in 2:
		var team = spec.picks[i]
		if not team is Array or team.is_empty() or team.size() > 3:
			quit(1)
			return
		seats.append({"side":sides[i],"roster":team})
		seeds[sides[i]] = randi()
	if coop:
		for side in ["b1","b2"]:
			seeds[side] = randi()
			seats.append({"side":side, "roster":["zubat"] if side == "b1" else ["magikarp"]})
	var runner = Runner.new(Factory.create)
	runner.prepare(randi(), seeds, {"mode":"2v2" if coop else "1v1", "seats":seats})
	if not runner.sim.match_issues.is_empty():
		quit(1)
		return
	# Reject any substitution by the general-purpose simulator's default roster.
	for seat in seats:
		var actual := []
		for uid in runner.sim.teams[seat.side]:
			actual.append(runner.sim.units[uid].creature_id)
		if actual != seat.roster:
			quit(1)
			return
	if spec.get("solo", false):
		runner.enable_tactics(sides[1], "default")
	if coop:
		for side in ["b1","b2"]:
			runner.enable_tactics(side,"default")
	while true:
		var raw := OS.read_string_from_stdin()
		if raw.is_empty():
			break
		var cmd = Serde.from_json(raw)
		if not cmd is Dictionary:
			break
		# Gates come from the room's collection, never from a card or the browser.
		for i in 2:
			for uid in runner.sim.teams[sides[i]]:
				var unit = runner.sim.units[uid]
				unit.evolution_gates = cmd.gates[i][unit.slot]
		var rejections := [[],[]]
		for action in cmd.cards:
			var idx := int(action.seat)
			var card: Dictionary = action.card
			card.t = "play_card"
			card.seq = 1
			if Schema.validate(card) != "" or not card.get("target") is Dictionary:
				continue
			var result = runner.try_play(sides[idx],card.card_id,card.target)
			if not result.ok:
				rejections[idx].append({"type":"card_rejected","card_id":card.card_id,"side":sides[idx],"reason":result.reason})
		runner.advance(float(cmd.delta))
		var events = runner.drain()
		var packets := []
		for i in 2:
			var stream = Runner.filter_events(events,sides[i])
			stream.append_array(rejections[i])
			var state: Dictionary = runner.snapshot_for(sides[i])
			var active = runner.sim.get_active_unit(sides[i])
			if active == null or active.evolution_lock() > 0:
				state.hand = state.hand.filter(func(card): return card.kind != "evolve")
			packets.append({"side":sides[i],"state":state,"events":stream})
		print("@battle",Serde.to_json({"packets":packets,"winner":runner.winner_team()}))
		if runner.is_over():
			break
	quit()
