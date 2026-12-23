extends SceneTree

const Attacks := preload("res://scripts/battle/attack_patterns.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const Sim := preload("res://scripts/battle/battle_sim.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")

var config = Config.load_default().for_adventure()
var failures := 0


func _initialize() -> void:
	_test_toss()
	_test_heavy_slam()
	_test_distinct_hydro_pumps()
	_test_sweeping_beam()
	_test_split_and_bounced_paths()
	_test_close_clash()
	_test_surround()
	_test_body_drop()
	_test_sand_trap()
	_test_ditto_copy()
	_test_other_reworked_moves()
	_test_eruption_columns()
	_test_fire_vortex()
	_test_flare_charge()
	_test_crests_and_tail_contact()
	_test_delayed_impacts_and_sunlight()
	_test_expanded_adventure_strikes()
	_test_released_roster_patterns()
	_test_defense_on_contact()
	_test_time_room_cooldowns_and_ticks()
	_test_marked_hex()
	_test_wake_wall_split()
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

func _test_heavy_slam() -> void:
	var origin := Vector2(150, 280)
	var sim = _duel("onix", "squirtle", origin, Vector2(323, 280))
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var hp: int = b.hp
	var cast: Dictionary = sim.start_signature(a, a.signature_move_id, b.position)
	for i in ceili(float(cast["time_left"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(a.position == origin and b.hp == hp, "Heavy Slam waits for the charge and does no windup damage")
	var previous: Vector2 = origin
	for i in 26:
		Ultimate.tick(sim)
		var pos: Vector2 = a.position
		_check(pos.x >= previous.x and is_equal_approx(pos.y, origin.y) and pos.distance_to(previous) < 10.0,
			"Heavy Slam moves continuously along one announced line")
		previous = pos
	var pulses := 0
	for ev in sim.drain_events():
		if ev.type == "ultimate_pulse":
			pulses += 1
	_check(pulses == 1 and b.hp < hp, "Heavy Slam hits once at the end of its lane")


func _test_distinct_hydro_pumps() -> void:
	var sim = _duel("magikarp", "squirtle", Vector2(100, 240), Vector2(250, 240))
	var user = sim.get_active_unit("player")
	var move: Dictionary = config.move(user.signature_move_id)
	var lane := {"shape": "line", "origin": Vector2(100, 240), "direction": Vector2.RIGHT, "width": 50.0, "length": 300.0}
	var paths := Ultimate.beam_paths(lane, move, sim.arena.size)
	_check(paths.size() == 3 and not Ultimate.beams_reach(sim, paths, Vector2(198, 240), 0.4),
		"Gyarados uses three detached water segments with real gaps")
	var burst: Dictionary = config.move("canon_hydro_pump@vaporeon")
	_check(float(burst.get("beam_burst_seconds", 0.0)) > 0.0 and Ultimate.base_damage_scale(burst) == 0.0,
		"Vaporeon does no hidden damage before its first burst")
	_check(not Ultimate.beam_visible({"age": 0.1}, burst) and Ultimate.beam_visible({"age": 0.60, "last_beam_pulse": 0.52}, burst)
		and not Ultimate.beam_visible({"age": 0.86, "last_beam_pulse": 0.52}, burst),
		"Vaporeon's beam is dark between damage pulses")

func _test_surround() -> void:
	var sim = _duel("jigglypuff", "squirtle", Vector2(150, 270), Vector2(245, 270))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var hp: int = target.hp
	var cast: Dictionary = sim.start_signature(unit, unit.signature_move_id, target.position)
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(target.hp == hp and sim.ultimate_effects.size() == 1
		and bool(sim.ultimate_effects[0].get("surround", false)), "Play Rough starts a ring without upfront damage")
	for i in 11:
		Ultimate.tick(sim)
	_check(target.hp < hp and unit.position == Vector2(150, 270), "the first surround strike does damage without relocating the caster")
	hp = target.hp
	target.position = Vector2(420, 410)
	for i in 42:
		Ultimate.tick(sim)
	var pulses := 0
	for ev in sim.drain_events():
		if ev.type == "ultimate_pulse":
			pulses += 1
	_check(target.hp == hp and pulses == 5 and sim.ultimate_effects.is_empty(), "escaping the surround avoids the remaining four strikes")


func _regular(sim, unit, target, move: String) -> void:
	unit.state = "attacking"
	unit.current_move_id = move
	unit.target_id = target.id
	unit.facing = unit.position.direction_to(target.position)
	sim.resolve_attack(unit)


func _test_body_drop() -> void:
	var sim = _duel("snorlax", "squirtle", Vector2(150, 240), Vector2(216, 240))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var hp: int = target.hp
	_regular(sim, unit, target, "canon_body_slam@snorlax")
	for i in 20:
		Ultimate.tick(sim)
	_check(target.hp == hp and unit.position.x > 150.0 and unit.position.x < 216.0,
		"Body Slam travels during the jump and saves all damage for the ground impact")
	for i in 11:
		Ultimate.tick(sim)
	_check(target.hp < hp and sim.ultimate_effects.is_empty(), "Body Slam lands and ends")


func _test_sand_trap() -> void:
	var sim = _duel("larvitar", "squirtle", Vector2(130, 250), Vector2(260, 250))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var move_id := "johto_tyranitar_sand_tomb"
	var hp: int = target.hp
	_regular(sim, unit, target, move_id)
	_check(sim.telegraphs[0]["center"] == unit.position, "Sand Tomb warns at Tyranitar's own feet")
	for i in 12:
		sim._update_telegraphs()
	_check(hp == target.hp and sim.field_zones.size() == 1 and is_equal_approx(Ultimate.speed_mult(sim, target), 1.0),
		"a distant enemy is not slowed by a newly placed sand ring")
	var field: Dictionary = sim.field_zones.front()
	_check(field["center"] == unit.position and field["follow_id"] == unit.id, "the ring is attached to its caster")
	unit.position = Vector2(222, 250)
	for i in 25:
		Ultimate.tick(sim)
	_check(field["center"] == unit.position and target.hp < hp and is_equal_approx(Ultimate.speed_mult(sim, target), 0.63),
		"moving into range brings the ring and its damage and slow to the enemy")
	_check(sim.zones.is_empty() and is_equal_approx(Ultimate.speed_mult(sim, unit), 1.0),
		"the aura neither creates another enemy-centered patch nor slows Tyranitar")
	hp = target.hp
	target.position = Vector2(430, 250)
	for i in 30:
		Ultimate.tick(sim)
	_check(field["center"] == unit.position and target.hp == hp and is_equal_approx(Ultimate.speed_mult(sim, target), 1.0),
		"escaping the ring stops both the damage and slow")

	_regular(sim, unit, target, move_id)
	for i in 12:
		sim._update_telegraphs()
	_check(sim.field_zones.size() == 1, "a recast refreshes rather than stacking another ring")
	unit.state = "benched"
	Ultimate.tick(sim)
	_check(sim.field_zones.is_empty(), "switching Tyranitar out ends the sand ring")

	unit.state = "idle"
	_regular(sim, unit, target, move_id)
	for i in 12:
		sim._update_telegraphs()
	for i in ceili(5.5 / sim.tick_delta) + 1:
		Ultimate.tick(sim)
	_check(sim.field_zones.is_empty() and target.hp == hp, "the ring expires after 5.5 seconds")

func _test_ditto_copy() -> void:
	var sim = _duel("ditto", "squirtle", Vector2(150, 240), Vector2(213, 240))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_regular(sim, unit, target, "curated_transform")
	var look: Dictionary = unit.identity_state.get("appearance", {})
	_check(str(look.get("sprite", "")).begins_with("res://") and "ditto" not in str(look.get("sprite", "")),
		"Ditto picks another real sprite until its next attack")
	_regular(sim, unit, target, "curated_copy_strike")
	var echo: Dictionary = sim.ultimate_effects.back()
	_check(not str(echo.get("echo_sprite", "")).is_empty(), "Copy Strike chooses an independent random echo")
	for i in 20:
		Ultimate.tick(sim)
		sim.tick += 1
		sim._tick_appearance(unit)
	var attacks := 0
	for ev in sim.drain_events():
		if ev.type == "attack_pattern_resolved" and ev.move_id == "curated_copy_strike":
			attacks += 1
	_check(attacks == 3 and not unit.identity_state.has("appearance") and sim.ultimate_effects.is_empty(),
		"the original hit and two echo hits play once, and both appearances expire")


func _test_other_reworked_moves() -> void:
	var lapras := config.move("canon_ice_beam@lapras") as Dictionary
	_check(lapras.get("beam_style") == "ice" and config.attack_pattern("lapras", "curated_lapras_ice_beam").get("kind") == "beam",
		"Lapras has a sweeping ice ultimate and a separate short beam")
	var sim = _duel("magnemite", "squirtle", Vector2(120, 260), Vector2(270, 260))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var cast: Dictionary = sim.start_signature(unit, unit.signature_move_id, target.position)
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(sim.projectiles.size() == 1 and sim.ultimate_effects.is_empty(),
		"Magneton launches one charged electric projectile")
	sim = _duel("sentret", "squirtle", Vector2(150, 230), Vector2(213, 230))
	unit = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	_regular(sim, unit, target, "johto_furret_u_turn")
	var effect: Dictionary = sim.ultimate_effects.back()
	var count := int(effect["count"])
	for i in 38:
		Ultimate.tick(sim)
	var centers: Array[Vector2] = []
	for ev in sim.drain_events():
		if ev.type == "attack_pattern_resolved":
			centers.append(ev.center)
	_check(count >= 3 and count <= 5 and centers.size() == count and centers[0].x > centers[1].x and centers[2].x > centers[1].x,
		"U-turn alternates the fighter's position on each of the three to five hits")

func _test_eruption_columns() -> void:
	var sim = _duel("cyndaquil", "squirtle", Vector2(140, 300), Vector2(280, 300))
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var hp: int = target.hp
	var cast: Dictionary = sim.start_signature(unit, unit.signature_move_id, target.position)
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(target.hp == hp and sim.ultimate_effects.size() == 1, "Eruption has no damage before the columns rise")
	var effect: Dictionary = sim.ultimate_effects.front()
	for i in 12:
		Ultimate.tick(sim)
	_check(target.hp < hp, "Eruption damages a target in its central column")
	hp = target.hp
	target.position += Vector2(95, 0)
	for i in 42:
		Ultimate.tick(sim)
	var sites := []
	for ev in sim.drain_events():
		if ev.type == "ultimate_pulse":
			_check(ev.center.is_equal_approx(Ultimate.eruption_site(effect, sites.size(), sim.arena.size)),
				"each Eruption hit uses the column's advertised site")
			sites.append(ev.center)
	_check(target.hp == hp and sites.size() == 5, "five columns have distinct, dodgeable ground impacts")


func _test_fire_vortex() -> void:
	for caught in [true, false]:
		var sim = _duel("vulpix", "squirtle", Vector2(125, 240), Vector2(247, 240))
		var unit = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		var marked: Vector2 = target.position
		var hp: int = target.hp
		_regular(sim, unit, target, "canon_fire_spin@ninetales")
		if not caught:
			target.position += Vector2(0, 105)
		for i in 12:
			sim._update_telegraphs()
		_check(sim.field_zones.size() == 1 and hp == target.hp, "Fire Spin starts a timed vortex without upfront damage")
		var field: Dictionary = sim.field_zones.front()
		target.position += Vector2(62, 0)
		for i in 15:
			Ultimate.tick(sim)
		_check(field["center"] == (target.position if caught else marked) and (target.hp < hp) == caught,
			"Fire Spin only follows and burns a target it caught when the warning resolved")
		for i in range(15, ceili(1.7 / sim.tick_delta) + 1):
			Ultimate.tick(sim)
		var pulses := 0
		for event in sim.drain_events():
			if event.get("type") == "damage" and event.get("move_id") == "canon_fire_spin@ninetales":
				pulses += 1
		_check(sim.field_zones.is_empty() and pulses == (4 if caught else 0),
			"Fire Spin ends after 1.7 seconds, with four damage pulses on a caught target")


func _test_flare_charge() -> void:
	for dodges in [false, true]:
		var start := Vector2(100, 265)
		var sim = _duel("growlithe", "squirtle", start, Vector2(282, 265))
		var unit = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		var hp: int = target.hp
		var cast: Dictionary = sim.start_signature(unit, unit.signature_move_id, target.position)
		if dodges:
			target.position += Vector2(0, 90)
		for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
			sim._update_telegraphs()
		_check(unit.position == start and target.hp == hp, "Flare Blitz has no teleport or line-wide damage at release")
		var previous := start
		for i in 22:
			Ultimate.tick(sim)
			var pos: Vector2 = unit.position
			_check(pos.x >= previous.x and is_equal_approx(pos.y, start.y) and pos.distance_to(previous) < 16.0,
				"Flare Blitz moves continuously in the announced direction")
			previous = pos
			if i < 8:
				_check(target.hp == hp, "Flare Blitz does not hit a distant target ahead of the charge")
		var hits := 0
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.pattern == "dash":
				hits += 1
		_check((target.hp < hp) != dodges and hits == (0 if dodges else 1) and sim.ultimate_effects.is_empty(),
			"Flare Blitz only hits a target in the swept path once")

func _test_crests_and_tail_contact() -> void:
	var sim = _duel("gastly", "squirtle", Vector2(160, 300), Vector2(269, 300))
	var actor = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var hp: int = target.hp
	var cast: Dictionary = sim.start_signature(actor, actor.signature_move_id, target.position)
	_check(cast["center"] == actor.position, "Sludge Wave always starts at Gengar even when given a target point")
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	for i in 4:
		Ultimate.tick(sim)
	_check(target.hp == hp, "Sludge Wave cannot damage an enemy before the leading edge reaches it")
	for i in ceili(1.2 / sim.tick_delta):
		Ultimate.tick(sim)
	var contacts := 0
	for ev in sim.drain_events():
		if ev.type == "damage" and ev.move_id == actor.signature_move_id:
			contacts += 1
	_check(contacts == 1 and target.hp < hp, "an expanding crest deals one hit when it crosses the target")

	for kit in [["squirtle", "canon_aqua_tail@blastoise"], ["magikarp", "canon_aqua_tail@gyarados"], ["totodile", "adventure_tail_rake"]]:
		sim = _duel(kit[0], "charmander", Vector2(150, 230), Vector2(210, 230))
		actor = sim.get_active_unit("player")
		target = sim.get_active_unit("opponent")
		hp = target.hp
		_regular(sim, actor, target, kit[1])
		_check(not sim.ultimate_effects.is_empty() and target.hp == hp, "a water tail winds up before dealing any damage")
		for i in ceili(0.8 / sim.tick_delta):
			Ultimate.tick(sim)
		_check(target.hp < hp and sim.ultimate_effects.is_empty(), "the water tail hits once with its crashing sweep")


func _test_delayed_impacts_and_sunlight() -> void:
	for family in ["wooper", "ho-oh", "espeon"]:
		var sim = _duel(family, "squirtle", Vector2(160, 300), Vector2(260, 300))
		var actor = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		var hp: int = target.hp
		var cast: Dictionary = sim.start_signature(actor, actor.signature_move_id, target.position)
		for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
			sim._update_telegraphs()
		_check(target.hp == hp, family + " waits for the authored delayed impact")
		for i in ceili(1.1 / sim.tick_delta):
			Ultimate.tick(sim)
		_check(target.hp < hp, family + " damages the target at the authored impact")

	var sim = _duel("chikorita", "squirtle", Vector2(160, 300), Vector2(240, 300))
	var actor = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	actor.hp = roundi(actor.max_hp * 0.5)
	var wounded: int = actor.hp
	var enemy_hp: int = target.hp
	var cast: Dictionary = sim.start_signature(actor, actor.signature_move_id, target.position)
	_check(cast["center"] == actor.position, "Synthesis warning is centered on Meganium even when aimed at the enemy")
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(target.hp == enemy_hp and actor.hp == wounded, "Synthesis has no damage or healing before the first pulse")
	for i in ceili(0.64 / sim.tick_delta):
		Ultimate.tick(sim)
	var first_hit_hp: int = target.hp
	_check(first_hit_hp < enemy_hp and actor.has_shield(), "the first pulse chips enemies and keeps the allied shield")
	target.position = Vector2(420, 300)
	for i in ceili(0.64 / sim.tick_delta):
		Ultimate.tick(sim)
	_check(target.hp == first_hit_hp, "an enemy outside the aura takes no damage")
	target.position = actor.position + Vector2(70, 0)
	for i in ceili(1.48 / sim.tick_delta):
		Ultimate.tick(sim)
	var pulses := 0
	var damage_pulses := 0
	for ev in sim.drain_events():
		if ev.get("move_id") != actor.signature_move_id:
			continue
		if ev.type == "ultimate_pulse":
			pulses += 1
		elif ev.type == "damage" and ev.get("periodic", false) and ev.get("target_id") == target.id:
			damage_pulses += 1
	_check(pulses == 4 and damage_pulses == 3 and target.hp < first_hit_hp,
		"four pulses resolve and the three inside the area take periodic damage")
	_check(actor.hp - wounded == 4 * roundi(actor.max_hp * 0.021),
		"four healing pulses restore about eight percent of maximum HP and never hurt allies")
	actor.hp = actor.max_hp
	_check(not sim.best_signature_aim(actor, actor.signature_move_id).is_empty(),
		"full health still allows an offensive Synthesis cast in range")
	target.position = Vector2(420, 300)
	_check(sim.best_signature_aim(actor, actor.signature_move_id).is_empty(),
		"full health and no targets in range do not waste the cast")


func _test_expanded_adventure_strikes() -> void:
	var sim = _duel("machop", "squirtle", Vector2(160, 250), Vector2(228, 250))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_regular(sim, caster, target, "adventure_cross_jabs")
	for i in 20:
		sim._update_telegraphs()
	var amounts: Array[int] = []
	for event in sim.drain_events():
		if event["type"] == "damage" and event.get("move_id") == "adventure_cross_jabs":
			amounts.append(event["amount"])
	_check(amounts.size() == 4 and amounts[3] > amounts[0] and amounts[3] > amounts[1] and amounts[3] > amounts[2],
		"Machamp lands four distinct punches and the fourth is strongest")

	for escaped in [false, true]:
		sim = _duel("skarmory", "squirtle", Vector2(130, 250), Vector2(258, 250))
		caster = sim.get_active_unit("player")
		target = sim.get_active_unit("opponent")
		var hp: int = target.hp
		var cast: Dictionary = sim.start_signature(caster, caster.signature_move_id, target.position)
		if escaped:
			target.position.y += 109.0
		for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
			sim._update_telegraphs()
		_check(caster.position == cast["origin"] and target.hp == hp, "Brave Bird does not teleport or hit at the warning")
		for i in ceili(0.60 / sim.tick_delta):
			Ultimate.tick(sim)
		var hit_count := 0
		for event in sim.drain_events():
			if event["type"] == "damage" and event.get("move_id") == caster.signature_move_id:
				hit_count += 1
		_check(caster.position.is_equal_approx(Vector2(317, 250)) and hit_count == (0 if escaped else 1),
			"Brave Bird follows one committed lane and only hits a target still in it")

	sim = _duel("houndour", "squirtle", Vector2(100, 250), Vector2(277, 250))
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	var cast: Dictionary = sim.start_signature(caster, caster.signature_move_id, target.position)
	var before: int = target.hp
	for i in ceili(float(cast["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(target.hp == before, "Inferno has no invisible upfront damage")
	for i in ceili(1.0 / sim.tick_delta):
		Ultimate.tick(sim)
	var index := 0
	for event in sim.drain_events():
		if event.get("move_id") == caster.signature_move_id and event["type"] == "ultimate_pulse":
			var spot := Ultimate.lane_strike_center(cast["origin"], cast["direction"], cast["length"], index, 3)
			_check(Vector2(event["center"]).is_equal_approx(spot) and event["hit_ids"].has(target.id) == (index == 2),
				"Inferno damage matches the three advertised ground markers")
			index += 1
	_check(index == 3 and target.hp < before, "Inferno resolves exactly three pillars")


func _test_released_roster_patterns() -> void:
	for row in [
		["caterpie", "silver_wingbeat", 3], ["geodude", "boulder_roll", 1], ["farfetchd", "leek_dive", 1],
		["ponyta", "galloping_fire", 3], ["magmar", "fire_glyph", 3], ["pinsir", "pincer_toss", 1],
		["kabuto", "tidal_crest", 1], ["articuno", "whiteout", 4], ["zapdos", "wing_lightning", 3],
		["moltres", "phoenix_crest", 1], ["sneasel", "ice_skater", 3], ["heracross", "horn_charge", 1],
		["teddiursa", "paw_crescendo", 3], ["raikou", "thunder_crown", 3], ["entei", "magma_pillars", 3],
	]:
		var sim = _duel(row[0], "squirtle", Vector2(160, 280), Vector2(224, 280))
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		sim.training_mode = true
		var mid: String = a.signature_move_id
		var tuning: Dictionary = config.move(mid)
		_check(tuning.get("pulse_fx") == row[1], "%s equips its distinct ultimate" % a.form_id)
		sim.start_signature(a, mid, b.position)
		for i in 34:
			sim._update_telegraphs()
		for i in 86:
			Ultimate.tick(sim)
		var pulses: Array = []
		for event in sim.drain_events():
			if event["type"] == "ultimate_pulse" and event["move_id"] == mid:
				pulses.append(event)
		_check(pulses.size() == row[2], "%s resolves %s signature beats" % [a.form_id, row[2]])
		if pulses.size() == row[2] and tuning.has("pulse_radius_growth"):
			var before := float(pulses.front()["radius"])
			var after := float(pulses.back()["radius"])
			_check(is_equal_approx(after - before, float(tuning["pulse_radius_growth"]) * (pulses.size() - 1)),
				"%s uses the authored radius per pulse" % a.form_id)

	var sim = _duel("entei", "squirtle", Vector2(160, 280), Vector2(224, 280))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var mid := "adventure_magma_stamp"
	var point: Vector2 = target.position
	sim.set_unit_state(caster, "idle", target.id)
	var move: Dictionary = config.move(mid)
	var profile: Dictionary = config.attack_pattern("entei", mid)
	Attacks.resolve(sim, caster, mid, move, profile)
	for i in 17:
		sim._update_telegraphs()
	_check(sim.field_zones.size() == 1 and sim.field_zones[0]["center"].is_equal_approx(point),
		"Entei leaves a fixed ember field at the staged impact point")
	if sim.field_zones.is_empty():
		return
	var hp: int = target.hp
	for i in 15:
		Ultimate.tick(sim)
	_check(target.hp < hp, "staying in the ember field takes periodic damage")
	target.position += Vector2(0, 130)
	hp = target.hp
	for i in 17:
		Ultimate.tick(sim)
	_check(target.hp == hp and sim.field_zones[0]["center"].is_equal_approx(point),
		"leaving the field avoids further ticks")

func _test_defense_on_contact() -> void:
	var sim = _duel("ditto", "skarmory", Vector2(220.0, 300.0), Vector2(220.0, 250.0))
	var ditto = sim.get_active_unit("player")
	var bird = sim.get_active_unit("opponent")
	ditto.max_hp = 5000
	ditto.hp = ditto.max_hp
	bird.max_hp = 5000
	bird.hp = bird.max_hp
	sim.apply_hit(ditto, bird, "adventure_elastic_snap")
	_check(ditto.stacks_of("defense_up_1") == 1 and bird.stacks_of("defense_down_1") == 1,
		"Ditto takes one Defense stage from a foe on contact")
	sim.apply_status(bird, "protect", 1.0, bird.id)
	sim.apply_hit(ditto, bird, "adventure_elastic_snap")
	_check(ditto.stacks_of("defense_up_1") == 1 and bird.stacks_of("defense_down_1") == 1,
		"a blocked strike does not steal Defense")
	var before := Config.signature_charge_seconds(config.card("signature"), config.section("combat"), 1, ditto.speed)
	var after := Config.signature_charge_seconds(config.card("signature"), config.section("combat"), 1, ditto.speed, config.move(ditto.signature_move_id))
	_check(is_equal_approx(after, before * 0.75), "Ditto's ultimate charge takes 25 percent less time")
	sim.remove_status(bird, "defense_down_1", "cleansed")
	sim.drain_events()
	sim.apply_hit(bird, ditto, "johto_skarmory_steel_wing")
	_check(bird.stacks_of("defense_up_1") == 1, "Steel Wing adds one stage without a duplicate legacy proc")
	sim.apply_hit(bird, ditto, "johto_skarmory_body_press")
	sim.apply_hit(bird, ditto, "adventure_feather_barricade")
	sim.apply_hit(bird, ditto, "adventure_feather_barricade")
	_check(bird.stacks_of("defense_up_2") == 3, "Body Press and each damaging feather contribute two stages")
	sim.apply_hit(bird, ditto, "johto_skarmory_body_press")
	var additions: Array = []
	for event in sim.drain_events():
		if event.get("type") == "defense_gain":
			additions.append(event["stages"])
	_check(additions == [1, 2, 2, 1, 0], "Steel armor feedback reports effective stage gain after the shared cap")


func _test_time_room_cooldowns_and_ticks() -> void:
	var sim = _duel("celebi", "snorlax", Vector2(220.0, 380.0), Vector2(220.0, 230.0))
	var celebi = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	enemy.max_hp = 5000
	enemy.hp = enemy.max_hp
	var speed: float = sim.effective_speed(celebi)
	var aim: Dictionary = sim.best_signature_aim(celebi, celebi.signature_move_id)
	_check(not aim.is_empty(), "Celebi can aim its field at a slower foe")
	if aim.is_empty():
		return
	sim.start_signature(celebi, celebi.signature_move_id, aim["point"])
	for i in 40:
		sim._update_telegraphs()
	_check(sim.field_zones.size() == 1, "the clock field activates")
	if sim.field_zones.is_empty():
		return
	_check(is_equal_approx(sim.move_cooldown_time_multiplier(celebi), 0.6)
		and is_equal_approx(sim.move_cooldown_time_multiplier(enemy), 1.4)
		and is_equal_approx(sim.effective_speed(celebi), speed),
		"the clock field shortens allied cooldowns, lengthens enemy cooldowns and preserves movement speed")
	var move: String = enemy.move_ids[0]
	enemy.move_cooldowns[move] = 5.0
	enemy.action_cooldown = 100.0
	sim._unit_ai.update(sim, enemy, sim.tick_delta)
	_check(is_equal_approx(enemy.move_cooldowns[move], 5.0 - sim.tick_delta / 1.4), "a live move cooldown runs at the enemy field rate")
	sim.drain_events()
	for i in 181:
		Ultimate.tick(sim)
	var damage_ticks := 0
	for ev in sim.drain_events():
		if ev["type"] == "damage" and ev.get("move_id") == celebi.signature_move_id:
			damage_ticks += 1
	_check(damage_ticks == 12 and sim.field_zones.is_empty(), "the dial deals damage once per step for a full rotation")


func _test_marked_hex() -> void:
	var sim = _duel("misdreavus", "lapras", Vector2(240.0, 340.0), Vector2(240.0, 215.0))
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.target_id = b.id
	var mid := "johto_misdreavus_hex"
	var move: Dictionary = config.move(mid)
	var profile: Dictionary = config.attack_pattern(a.form_id, mid)
	Attacks.resolve(sim, a, mid, move, profile)
	_check(sim.projectiles.size() == 2, "Hex launches two wisps against an unmarked foe")
	sim.projectiles.clear()
	sim.apply_status(b, "attack_down_1", 4.0, a.id, "adventure_dread_seal")
	Attacks.resolve(sim, a, mid, move, profile)
	_check(sim.projectiles.size() == 4, "Hex launches four wisps against a marked foe")


func _test_wake_wall_split() -> void:
	var sim = _duel("lapras", "snorlax", Vector2(215.0, 288.0), Vector2(340.0, 288.0))
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.target_id = b.id
	var mid := "adventure_ferry_wake"
	var move: Dictionary = config.move(mid)
	var profile: Dictionary = config.attack_pattern(a.form_id, mid)
	Attacks.resolve(sim, a, mid, move, profile)
	for i in 23:
		sim._update_projectiles()
	_check(sim.projectiles.size() == 1 and sim.projectiles[0].get("pierced_units", {}).has(b.id),
		"the main wave continues after touching an opponent")
	var snapshot: Dictionary = sim.snapshot("player")
	sim.load_snapshot(snapshot)
	_check(sim.projectiles[0].get("pierced_units", {}).has(b.id), "a restored wave remembers which foes it already hit")
	var split := false
	for i in 45:
		sim._update_projectiles()
		if sim.projectiles.size() == 2:
			var left: Dictionary = sim.projectiles[0]
			var right: Dictionary = sim.projectiles[1]
			split = left["split_child"] and right["split_child"] and float(left["hit_radius"]) < float(profile["hit_radius"]) 				and left["velocity"].x < 0.0 and right["velocity"].x < 0.0 and left["velocity"] != right["velocity"]
			break
	_check(split, "the wall splits the wave into two narrower and distinct reflected paths")
