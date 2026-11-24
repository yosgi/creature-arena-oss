extends SceneTree

const Config := preload("res://scripts/battle/battle_config.gd")
const Sim := preload("res://scripts/battle/battle_sim.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")

var config = Config.load_default().for_adventure()
var failures := 0


func _initialize() -> void:
	_test_toss()
	_test_sweeping_beam()
	_test_split_and_bounced_paths()
	_test_close_clash()
	if failures == 0:
		print("PASS test_adventure_ultimates")
	quit(failures)


func _check(condition: bool, why: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", why)


func _duel(player: String, opponent: String, a_pos: Vector2, b_pos: Vector2):
	var sim := Sim.new(config, 380, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [player], "start_stage": 3},
		{"side": "opponent", "roster": [opponent], "start_stage": 3},
	]})
	sim.set_tactics("opponent", false)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.state = "idle"
	b.state = "idle"
	a.position = a_pos
	b.position = b_pos
	return sim


func _test_toss() -> void:
	for evades in [false, true]:
		var sim = _duel("charmander", "squirtle", Vector2(240, 340), Vector2(240, 243))
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		var hp: int = b.hp
		_check(a.signature_move_id == "adventure_seismic_toss", "adventure Charizard has Seismic Toss")
		sim.start_signature(a, a.signature_move_id, b.position)
		if evades:
			b.position.x += 90.0
		for i in 23:
			sim._update_telegraphs()
		_check(b.hp == hp and sim.is_held_by_toss(b.id) != evades, "the grab can miss and does no upfront damage")
		for i in 9:
			Ultimate.tick(sim)
		_check(b.hp == hp, "the target takes damage at landing only")
		for i in 19:
			Ultimate.tick(sim)
		_check((b.hp < hp) != evades and not sim.is_held_by_toss(b.id) and a.state == "idle", "landing hits only a captured target and releases both fighters")


func _test_sweeping_beam() -> void:
	var sim = _duel("psyduck", "squirtle", Vector2(150, 290), Vector2(270, 290))
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var mid: String = a.signature_move_id
	var move: Dictionary = config.move(mid)
	sim.start_signature(a, mid, b.position)
	for i in 38:
		sim._update_telegraphs()
	_check(sim.ultimate_effects.size() == 1, "Hydro Pump starts a sustained effect")
	var beam: Dictionary = sim.ultimate_effects[0]
	b.position = a.position + Vector2(110, 125)
	var before: Vector2 = beam["direction"]
	Ultimate.tick(sim)
	var direction: Vector2 = beam["direction"]
	var limit := deg_to_rad(float(move["beam_turn_deg"])) * float(sim.tick_delta)
	_check(before.angle_to(direction) > 0.01 and before.angle_to(direction) <= limit + 0.00001, "Hydro Pump turns at a capped speed")
	var paths := Ultimate.beam_paths(Ultimate.beam_geometry(beam), move, sim.arena.size)
	_check(not Ultimate.beams_reach(sim, paths, b.position, b.radius), "a fast sidestep outruns the beam")
	var hp: int = b.hp
	for i in 22:
		Ultimate.tick(sim)
	_check(b.hp < hp, "the sweeping beam catches a target that stays in its arc")
	b.position = a.position + Vector2(-125, 0)
	hp = b.hp
	for i in 35:
		Ultimate.tick(sim)
	_check(b.hp == hp and absf(Vector2(beam["direction"]).angle()) <= deg_to_rad(float(move["beam_sweep_deg"])) + 0.00001,
		"Hydro Pump cannot turn around to hit a target behind it")


func _test_split_and_bounced_paths() -> void:
	var sim = _duel("squirtle", "lugia", Vector2(150, 260), Vector2(280, 260))
	var beam := {"shape": "line", "origin": Vector2(150, 260), "direction": Vector2.RIGHT, "width": 72.0, "length": 260.0}
	var twin := Ultimate.beam_paths(beam, config.move("canon_hydro_cannon"), sim.arena.size)
	var fan_move: Dictionary = config.move("johto_ampharos_zap_cannon")
	var fan := Ultimate.beam_paths(beam, fan_move, sim.arena.size)
	_check(twin.size() == 2 and twin[0]["origin"] != twin[1]["origin"], "Blastoise uses two parallel lanes")
	_check(fan.size() == 3 and fan[0]["direction"] != fan[2]["direction"] and float(fan_move["beam_burst_seconds"]) < 0.35,
		"Ampharos uses three separate rays and visible rests")
	beam["origin"] = Vector2(420, 225)
	beam["direction"] = Vector2(1.0, 0.4).normalized()
	var bounce := Ultimate.beam_paths(beam, config.move("johto_lugia_aeroblast"), sim.arena.size)
	var point: Vector2 = bounce[1]["origin"] + bounce[1]["direction"] * 115.0
	_check(bounce.size() == 2 and is_equal_approx(Vector2(bounce[1]["origin"]).x, sim.arena.size.x) \
		and Vector2(bounce[1]["direction"]).x < 0.0 and Ultimate.beams_reach(sim, bounce, point, 1.0),
		"Aeroblast turns at the wall and hits on the reflected path")


func _test_close_clash() -> void:
	var sim = _duel("squirtle", "psyduck", Vector2(220, 260), Vector2(306, 260))
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var hp_a: int = a.hp
	var hp_b: int = b.hp
	var first: Dictionary = sim.start_signature(a, a.signature_move_id, b.position)
	var second: Dictionary = sim.start_signature(b, b.signature_move_id, a.position)
	second["time_left"] = first["time_left"]
	for i in 48:
		sim._update_telegraphs()
	var clash: Dictionary = {}
	for ev in sim.drain_events():
		if ev["type"] == "beam_clash":
			clash = ev
	_check(float(clash.get("hold", 0.0)) >= 0.8 and clash.get("caster_id", "") != "", "nearby ultimates lock together for the extended hold")
	for i in 23:
		Ultimate.tick(sim)
		sim.identity.tick(sim, sim.tick_delta)
	_check(a.position.x < 220.0 and b.position.x > 306.0 and is_equal_approx(a.position.distance_to(b.position), 210.0),
		"both casters recoil to the configured gap")
	_check(a.hp == hp_a and b.hp == hp_b, "locked beams cannot damage either caster through the contact")
