extends SceneTree
# Simulates many battles and reports win rate and length. Uses the seat bonus, arena and
# half-health rules of referee.gd with the tactics AI on both sides. Input comes from
# balance_report.py.
# godot --headless --path . -s adventure/tools/balance_probe.gd -- <cases.json> <out.json>
#
# Numbers measured up to 2026-12-29 cannot be compared with later ones wherever a creature begins fully grown (from level 5
# or 10 on, by its kind): the probe did not deal it its ultimate card, so neither side had one in those battles.
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const Comeback = preload("res://scripts/battle/comeback.gd")
const TimedPress = preload("res://scripts/battle/timed_press.gd")
const GymRules = preload("res://scripts/battle/gym_rules.gd")

const STEP := 0.075
const LIMIT := 480.0


# Plays everything but the shield, which the simulated person plays when it is lit.
class OthersShield extends "res://scripts/battle/tactics_ai.gd":
	func _try_kind(sim, hand: Array, kind: String, target: Dictionary, reserve: int = 0) -> bool:
		return false if kind == "shield" else super(sim, hand, kind, target, reserve)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var cases = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out := []
	for c in cases:
		var wins := 0
		var draws := 0
		var total := 0.0
		var left := 0.0
		var issues := ""
		var hands := {}
		var evolved := 0
		var asked := 0
		var charged := 0.0
		var charges := 0
		for n in int(c.get("seeds", 8)):
			var r := _run(c, 1000 + n * 7919)
			if r.has("issue"):
				issues = r.issue
				break
			hands = r.hands
			wins += int(r.winner == "A")
			draws += int(r.winner == "draw")
			total += float(r.time)
			left += float(r.left)
			evolved += int(r.evolved > 0)
			asked += int(r.asked)
			if r.charged > 0.0:
				charged += float(r.charged)
				charges += 1
		var played := maxi(1, int(c.get("seeds", 8)))
		out.append({"name": c.name, "wins": wins, "draws": draws, "games": played,
			"mean_time": total / played, "hp_left": left / played, "evolved": evolved, "asked": asked, "charged": charged, "charges": charges, "hands": hands, "issue": issues})
		print("PROBE %s %d/%d draws=%d t=%.1f hp_left=%.2f %s" % [c.name, wins, played, draws, total / played, left / played, issues])
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()


func _run(c: Dictionary, seed: int) -> Dictionary:
	var coop: bool = c.parties.size() > 2
	# A shared challenge is two trainers against one boss (3 parties, 2v1). Input with a fourth
	# party still runs as 2v2.
	var duo_foes: bool = c.parties.size() > 3
	var sides := (["a1", "b1", "a2", "b2"] if duo_foes else ["a1", "b1", "a2"]) if coop else ["player", "opponent"]
	# Same order as in trials.py: players first, the opponent third, and its helper fourth.
	var order := ([0, 2, 1, 3] if duo_foes else [0, 2, 1]) if coop else [0, 1]
	var seats := []
	var seeds := {}
	for k in sides.size():
		var party: Array = c.parties[order[k]]
		seats.append({"side": sides[k], "roster": party.map(func(m): return m.family)})
		seeds[sides[k]] = seed + k
	var runner = Runner.new(Factory.create)
	var setup := {"mode": ("2v2" if duo_foes else "2v1") if coop else "1v1", "seats": seats}
	if c.has("partner_cards"):
		setup.partner_cards = bool(c.partner_cards)
	runner.prepare(seed, seeds, setup)
	if not runner.sim.match_issues.is_empty():
		return {"issue": str(runner.sim.match_issues)}
	for k in sides.size():
		var party: Array = c.parties[order[k]]
		var team: Array = runner.sim.teams[sides[k]]
		for j in team.size():
			var unit = runner.sim.units[team[j]]
			var m: Dictionary = party[j]
			# A candidate rule (level_step) comes first, otherwise mult from growth.stat_multiplier, as in
			# referee.gd.
			var boost := 1.0 + (int(m.level) - 1) * float(c.level_step) if c.has("level_step") \
				else float(m.get("mult", 1.0 + (int(m.level) - 1) * 0.02))
			runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id), {
				"start_stage": int(m.stage), "stat_mult": {"hp": boost * float(m.get("health", 1)), "attack": boost * float(m.get("strength", 1)), "defense": boost}})
			unit.evolution_gates = [5, 10]
	# As in referee.gd: the stages are set after the first deal, so a final form gets its ultimate card here.
	for side in sides:
		runner.sim.rules.ensure_signature_cards(runner.sim, side)
	var hands := {}
	for side in sides:
		hands[side] = runner.sim.rules.get_hand(side).size()
	var enemy: String = "b1" if coop else "opponent"
	runner.sim.comeback = Comeback.new()
	for k in sides.size():
		runner.sim.comeback.allow(sides[k], c.parties[order[k]])
	if str(c.get("terrain", "")) != "":
		runner.apply_opening_terrain(c.terrain, enemy)
	if str(c.get("gym", "")) != "":
		runner.sim.gym = GymRules.create(str(c.gym))
	for side in sides:
		# The opponent of a wild battle has no trainer, so no AI plays cards (as in referee.gd).
		if side == enemy and bool(c.get("wild", false)):
			continue
		runner.enable_tactics(side, "default")
	# Simulated people who play their shield whenever it is lit (scripts/battle/timed_press.gd): this share of them in time, half
	# of those perfectly, and the others too early, which is the shield as it always was. So they differ in the timing alone.
	var skill := float(c.get("press", -1.0))
	var hand := RandomNumberGenerator.new()
	hand.seed = seed
	var presses := {}   # side -> {prompt, at, off}
	var asked := 0
	var charged := 0.0
	if skill >= 0.0:
		runner.sim.timed = TimedPress.new()
		for k in int(c.get("people", 1)):
			runner.sim.timed.seat(sides[order.find(k)], "on", true)
			runner.sim._tactics[sides[order.find(k)]] = OthersShield.new(sides[order.find(k)])
	var phased := false
	var t := 0.0
	while not runner.is_over() and t < LIMIT:
		if str(c.get("phase", "")) != "" and not phased:
			var boss = runner.sim.get_active_unit(enemy)
			if boss != null and boss.is_alive() and boss.hp_ratio() <= 0.5:
				phased = true
				runner.apply_opening_terrain(c.phase, enemy)
				runner.sim.apply_shield(boss, 3.0, 0.35)
				boss.signature_charge = 1.0
		for side in presses.keys():
			if runner.sim.elapsed >= float(presses[side].at):
				if runner.try_play(side, side + "_shield", {"unit_id": presses[side].unit}).ok:
					runner.sim.timed.played(runner.sim, side, "shield", presses[side].unit, {"prompt": presses[side].prompt, "off": presses[side].off})
				presses.erase(side)
		runner.advance(STEP)
		for ev in runner.drain():
			match str(ev.type):
				"timing_open":
					asked += 1
					var sharp := hand.randf()
					var off := hand.randf_range(-0.06, 0.06) if sharp < skill * 0.5 else hand.randf_range(0.08, 0.15) * (1 if hand.randf() < 0.5 else -1)
					if sharp >= skill:
						off = 0.25 - float(ev.left)
					presses[ev.side] = {"prompt": ev.prompt, "unit": ev.unit_id, "off": off, "early": sharp >= skill, "at": float(ev.time) + float(ev.left) + off}
				"timing_moved":
					if presses.has(ev.side) and not presses[ev.side].early:
						presses[ev.side].at = float(ev.time) + float(ev.left) + float(presses[ev.side].off)
				"timing_closed":
					presses.erase(ev.side)
				"signature_ready":
					if charged == 0.0 and str(ev.side) != enemy:
						charged = float(ev.time)
		t += STEP
	var hp := 0.0
	var mx := 0.0
	for side in (["a1", "a2"] if coop else ["player"]):
		for uid in runner.sim.teams[side]:
			var u = runner.sim.units[uid]
			hp += maxf(0.0, float(u.hp))
			mx += float(u.max_hp)
	return {"winner": runner.winner_team() if runner.is_over() else "draw", "time": t, "left": hp / maxf(1.0, mx),
		"evolved": runner.sim.comeback.done.size(), "asked": asked, "charged": charged, "hands": hands}
