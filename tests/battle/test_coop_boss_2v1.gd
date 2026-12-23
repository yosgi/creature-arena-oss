extends SceneTree

# A 2v1 boss fight (trainers a1 and a2 against boss b1) and the match.partner_cards switch:
# - mode 2v1 has exactly three seats, settles by team, and other_side always points at b1;
# - with partner cards off no seat holds, draws or plays one, and a snapshot mirror adds none back;
# by default they exist;
# - under tactics AI each seat has at most one unit on the field;
# - each viewer's HUD offers only the own team for swaps, three status cards and no partner card.
#   godot --headless --path . -s res://tests/battle/test_coop_boss_2v1.gd

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Runner := preload("res://server/battle_runner.gd")
const Factory := preload("res://server/battle_sim_factory.gd")
const Hud := preload("res://scripts/ui/battle_hud.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Serde := preload("res://scripts/net/serde.gd")

const A1 := ["charmander", "pikachu", "gastly"]
const A2 := ["squirtle", "dratini", "zubat"]

var failures: Array[String] = []
var cfg = null


func _initialize() -> void:
	cfg = BattleConfig.load_default().for_adventure()
	_test_seats()
	_test_partner_switch()
	_test_field_cap()
	await _test_hud()
	if failures.is_empty():
		print("PASS test_coop_boss_2v1")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		quit(1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _runner(partner_cards = null):
	var seats := [{"side": "a1", "roster": A1}, {"side": "a2", "roster": A2}, {"side": "b1", "roster": ["mareep"]}]
	var setup := {"mode": "2v1", "seats": seats}
	if partner_cards != null:
		setup.partner_cards = partner_cards
	var runner = Runner.new(Factory.create)
	runner.prepare(11, {"a1": 1, "a2": 2, "b1": 3}, setup)
	return runner


func _kinds(sim, side: String) -> Array:
	return sim.get_hand(side).map(func(c): return str(c.kind))


func _test_seats() -> void:
	var sim = _runner(false).sim
	_check(sim.match_issues.is_empty(), "2v1 has no match issues: %s" % [sim.match_issues])
	_check(sim.mode == "2v1", "mode is 2v1")
	_check(sim.sides == ["a1", "a2", "b1"], "2v1 sides: %s" % [sim.sides])
	_check(sim.is_team_mode(), "2v1 is a team mode")
	_check(sim.teams["b1"].size() == 1, "boss seat has one unit")
	_check(sim.other_side("a1") == "b1" and sim.other_side("a2") == "b1" and sim.other_side("b1") == "a1", "other_side points at the boss")
	_check(sim.enemy_sides("b1") == ["a1", "a2"], "boss fights both trainers")
	_check(TeamView.is_team_mode(sim), "TeamView treats 2v1 as team mode")
	# 1v1 and 2v2 are unaffected
	var old = BattleSim.new(cfg, 1)
	_check(not old.is_team_mode() and old.partner_cards_enabled, "1v1 default unchanged")


func _test_partner_switch() -> void:
	var off = _runner(false)
	for side in ["a1", "a2", "b1"]:
		_check(not _kinds(off.sim, side).has("partner"), "no partner card for %s when disabled" % side)
		_check(off.sim.rules.draw_weight(off.sim, side, "partner") == 0.0, "partner never drawn for %s" % side)
	var target: String = off.sim.get_bench_units("a1")[0].id
	var check: Dictionary = off.sim.can_play_card("a1", "a1_partner", {"unit_id": target})
	_check(not bool(check.ok), "partner card rejected when disabled")
	# The switch travels with the snapshot, so the mirror adds no partner card
	for side in ["a1", "a2"]:
		var snap = Serde.from_json(Serde.to_json(off.snapshot_for(side)))
		_check(snap.get("partner_cards", true) == false, "snapshot carries partner_cards=false")
		var mirror = BattleSim.new(cfg)
		mirror.load_snapshot(snap)
		_check(not mirror.partner_cards_enabled, "mirror keeps the switch")
		_check(not _kinds(mirror, side).has("partner"), "mirror hand for %s has no partner card" % side)
		_check(_kinds(mirror, side).has("swap"), "mirror hand for %s keeps swap" % side)
	# By default partner cards exist
	var on = _runner()
	_check(_kinds(on.sim, "a1").has("partner"), "partner card present by default")


func _test_field_cap() -> void:
	var runner = _runner(false)
	for side in ["a1", "a2", "b1"]:
		runner.enable_tactics(side, "default")
	var most := 0
	var summoned := false
	var t := 0.0
	while not runner.is_over() and t < 120.0:
		runner.advance(0.075)
		for ev in runner.drain():
			if str(ev.get("type", "")) == "partner_summoned":
				summoned = true
		for side in ["a1", "a2", "b1"]:
			most = maxi(most, runner.sim.get_on_field_units(side).size())
		t += 0.075
	_check(most == 1, "at most one unit per seat on the field (got %d)" % most)
	_check(not summoned, "nobody summons a partner")
	_check(runner.sim.partner.values().all(func(p): return str(p) == ""), "no partner slot used")
	if runner.is_over():
		_check(runner.winner_team() in ["A", "B", "draw"], "2v1 ends by team")


func _test_hud() -> void:
	var runner = _runner(false)
	for i in 40:
		runner.advance(0.075)
	runner.drain()
	for side in ["a1", "a2"]:
		var mirror = BattleSim.new(cfg)
		mirror.load_snapshot(Serde.from_json(Serde.to_json(runner.snapshot_for(side))))
		var hud = Hud.new()
		root.add_child(hud)
		hud.setup(mirror, side)
		await process_frame
		var own: Array = mirror.teams[side]
		for u in hud._bench_units():
			_check(own.has(u.id), "%s bench only lists own units (%s)" % [side, u.id])
		_check(own.has(hud._swap_default()), "%s swap default is own" % side)
		for card in hud._hand():
			_check(str(card.kind) != "partner", "%s HUD hand has no partner card" % side)
			if str(card.kind) == "swap":
				for e in hud._face_targets(card):
					_check(own.has(str(e.unit_id)), "%s swap face only shows own units" % side)
		_check(hud._player_cards().size() == 3, "%s sees three status cards" % side)
		hud.queue_free()
		await process_frame
