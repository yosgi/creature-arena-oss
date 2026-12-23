extends SceneTree

const Config := preload("res://scripts/battle/battle_config.gd")
const Sim := preload("res://scripts/battle/battle_sim.gd")
const Attacks := preload("res://scripts/battle/attack_patterns.gd")
const Effects := preload("res://scripts/battle/ultimate_patterns.gd")
const Serde := preload("res://scripts/net/serde.gd")
const MAGNET := "hoenn_magnetic_grip"
const STITCH := "adventure_hoenn_ghost_stitch"
const SAND := "adventure_hoenn_dune_crosswind"
const TOSS := "hoenn_iron_pivot"
const DASH := "hoenn_rampart_ram"
const CHIMES := "hoenn_cloud_chimes"
const CLAMP := "adventure_hoenn_iron_clamp"

var cfg = Config.load_default().for_adventure()
var failures := 0


func _initialize() -> void:
	_tether()
	_toss()
	_crosswind()
	_magnet()
	_chime_interrupt()
	_spore_patch()
	_plate_sweep()
	_tide_arc()
	_fault_lock()
	_tornadoes()
	_sky_flight()
	_wishfall()
	_rain_bands()
	_wing_laser()
	if failures == 0:
		print("PASS test_hoenn_interactions")
	quit(1 if failures else 0)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func _duel(first: String, second: String, stages: Vector2i):
	return Sim.new(cfg, 212, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [first], "start_stage": stages.x},
		{"side": "opponent", "roster": [second], "start_stage": stages.y},
	]})


func _position(u, point: Vector2, facing: Vector2) -> void:
	u.position = point
	u.facing = facing
	u.state = "idle"


func _resolve(sim, caster, target, mid: String) -> void:
	caster.target_id = target.id
	Attacks.resolve(sim, caster, mid, cfg.move(mid), cfg.attack_pattern(caster.form_id, mid))


func _count(sim, type: String, move_id := "") -> int:
	return sim.drain_events().filter(func(e: Dictionary) -> bool:
		return e["type"] == type and (move_id.is_empty() or e.get("move_id") == move_id)).size()


func _tether() -> void:
	for ending in ["hit", "cut", "ai_cut", "escape", "protected"]:
		var sim = _duel("shuppet", "aron", Vector2i(2, 3))
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		_position(a, Vector2(170, 260), Vector2.RIGHT)
		_position(b, Vector2(248, 260), Vector2.LEFT)
		_resolve(sim, a, b, STITCH)
		_check(sim.ultimate_effects.size() == 1 and not sim.identity.is_displaced(b), "stitch waits before pulling")
		var after_poke: int = b.hp
		if ending in ["cut", "ai_cut"]:
			for i in ceili(0.70 / sim.tick_delta):
				Effects.tick(sim)
			_check(b.hp == after_poke and not sim.ultimate_effects.is_empty(), "the old deadline still leaves the thread open to a counter")
		if ending == "cut":
			_resolve(sim, b, a, "hoenn_plate_backhand")
		elif ending == "ai_cut":
			sim._unit_ai.update(sim, b, sim.tick_delta)
			_check(b.current_move_id == "hoenn_plate_backhand", "AI chooses a ready melee attack to cut the tether")
			for i in 10:
				Effects.tick(sim)
				if not b.current_move_id.is_empty():
					sim._unit_ai.update(sim, b, sim.tick_delta)
		elif ending == "escape":
			b.position += Vector2(105, 0)
		elif ending == "protected":
			sim.apply_status(b, "protect", 1.4, b.id)
		if ending == "hit":
			for i in ceili(0.92 / sim.tick_delta):
				Effects.tick(sim)
			_check(b.hp == after_poke, "the delayed hit waits through the longer setup")
		var duration: float = cfg.attack_pattern(a.form_id, STITCH)["tether_seconds"]
		for i in ceili(duration / sim.tick_delta) + 1:
			Effects.tick(sim)
		var pulled := _count(sim, "tether_retracted", STITCH)
		_check(pulled == int(ending == "hit") and (b.hp < after_poke) == (ending == "hit"),
			"tether result is correct for %s" % ending)
		_check(sim.ultimate_effects.is_empty(), "spent tether is cleared")


func _toss() -> void:
	for rescue in ["none", "manual", "auto"]:
		var sim = Sim.new(cfg, 212, {}, {"mode": "2v2", "seats": [
			{"side": "a1", "roster": ["mawile"]}, {"side": "a2", "roster": ["snorlax"]},
			{"side": "b1", "roster": ["lapras"]}, {"side": "b2", "roster": ["aron"], "start_stage": 3},
		]})
		var caster = sim.get_active_unit("a1")
		var ally = sim.get_active_unit("a2")
		var victim = sim.get_active_unit("b1")
		var helper = sim.get_active_unit("b2")
		_position(caster, Vector2(170, 260), Vector2.RIGHT)
		_position(victim, Vector2(226, 260), Vector2.LEFT)
		_position(ally, Vector2(145, 365), Vector2.UP)
		_position(helper, Vector2(153, 185), Vector2.DOWN)
		sim.start_signature(caster, TOSS, victim.position)
		for i in 30:
			sim._update_telegraphs()
		_check(sim.is_held_by_toss(victim.id), "Mawile holds the intended victim")
		var hp: int = victim.hp
		for i in ceili(0.86 / sim.tick_delta):
			Effects.tick(sim)
		_check(sim.is_held_by_toss(victim.id) and victim.hp == hp, "the hold remains interruptible after the previous rescue window")
		if rescue != "none":
			if rescue == "manual":
				_resolve(sim, helper, caster, "hoenn_plate_backhand")
			else:
				sim._unit_ai.update(sim, helper, sim.tick_delta)
				_check(not helper.current_move_id.is_empty(), "teammate AI targets the grabber while release is possible")
				for i in 15:
					Effects.tick(sim)
					if not helper.current_move_id.is_empty():
						sim._unit_ai.update(sim, helper, sim.tick_delta)
			_check(_count(sim, "toss_rescued", TOSS) == 1 and not sim.is_held_by_toss(victim.id), "teammate's direct hit releases the victim immediately")
		for i in 30:
			Effects.tick(sim)
		_check((victim.hp < hp) == (rescue == "none"), "rescued toss skips damage")
		_check(not sim.is_held_by_toss(victim.id), "throw releases its victim when it ends")


func _crosswind() -> void:
	for weight in [1, 2]:
		for from_player in [false, true]:
			var sim = _duel("trapinch", "latios", Vector2i(3, 1))
			var a = sim.get_active_unit("player")
			var b = sim.get_active_unit("opponent")
			_position(a, Vector2(100, 230), Vector2.RIGHT)
			_position(b, Vector2(295, 100), Vector2.DOWN)
			var duration: float = cfg.attack_pattern(a.form_id, SAND)["field_duration"]
			Effects.add_field(sim, "sand_trap", a, Vector2(220, 230), 63.0, duration, SAND)
			for i in ceili(4.0 / sim.tick_delta):
				Effects.tick(sim)
			_check(sim.field_zones.size() == 1, "the sand continues to affect projectiles after four seconds")
			var owner = a if from_player else b
			var shot := "hoenn_blue_tracer"
			sim._launch_projectile(owner, Vector2(450, 230), Vector2.ZERO, "", shot, cfg.move(shot), 0.0, 1.0, 3.0, "",
				{"weight": weight, "speed": 375.0}, Vector2(135, 230))
			for i in 7:
				sim._update_projectiles()
			_check(sim.projectiles.size() == 1, "no unit stands in the wind test path")
			if sim.projectiles.is_empty():
				continue
			var p: Dictionary = sim.projectiles[0]
			_check(p["owner_id"] == owner.id and p["side"] == owner.side, "sand keeps projectile ownership")
			_check((absf(Vector2(p["velocity"]).y) > 1.0) == (weight == 1), "only light shots bend, from both teams")
			_check(_count(sim, "projectile_wind_bent") == int(weight == 1), "one turn per light shot per sand field")
			var clone = _duel("trapinch", "latios", Vector2i(3, 1))
			var encoded: Variant = Serde.from_json(Serde.to_json(sim.snapshot("player")))
			clone.load_snapshot(encoded)
			var same_wind: bool = clone.field_zones[0]["crosswind_axis"].is_equal_approx(sim.field_zones[0]["crosswind_axis"])
			_check(same_wind, "crosswind direction survives JSON snapshots")
			clone._update_projectiles()
			_check(_count(clone, "projectile_wind_bent") == 0, "restored light shot does not turn a second time")
			for i in ceili(1.25 / sim.tick_delta):
				Effects.tick(sim)
			_check(sim.field_zones.is_empty(), "the sand expires after its longer duration")


func _magnet() -> void:
	for dashing in [false, true]:
		var sim = _duel("beldum", "aron", Vector2i(3, 3))
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		_position(a, Vector2(187, 240), Vector2.RIGHT)
		_position(b, Vector2(288, 240), Vector2.LEFT)
		var start: Vector2 = b.position
		if dashing:
			b.current_move_id = DASH
			b.target_id = a.id
			b.state = "attacking"
			sim._unit_ai._start_dash(sim, b, cfg.move(DASH))
		_resolve(sim, a, b, MAGNET)
		if dashing:
			_check(_count(sim, "dash_bent", MAGNET) == 1, "magnetic hit bends an active dash")
			_check(not sim._unit_ai._mem(b)["dash"].is_empty(), "magnetic hit preserves the remaining dash")
			sim._unit_ai._dash_step(sim, b, sim.tick_delta)
			_check(absf(b.position.y - start.y) > 1.0, "dash continues along the bent trajectory")
		else:
			var pulls: Array = sim.drain_events().filter(func(e: Dictionary) -> bool:
				return e["type"] == "knockback" and e.get("kind") == "pull")
			_check(pulls.size() == 1 and is_equal_approx(float(pulls[0]["duration"]), 0.36),
				"the ordinary magnetic pull is held for longer")


func _chime_interrupt() -> void:
	for scenario in ["natural_release", "cancel", "protect", "restored"]:
		var sim = _duel("swablu", "beldum", Vector2i(2, 3))
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		_position(a, Vector2(150, 260), Vector2.RIGHT)
		_position(b, Vector2(236, 260), Vector2.LEFT)
		sim._unit_ai._start_attack(sim, b, sim._unit_ai._target_info(sim, a.id), CLAMP)
		sim.drain_events()
		var group := "test_chimes"
		var second := {"scatter_id": group, "chime_beat": 1, "speed": 300.0}
		var third := {"scatter_id": group, "chime_beat": 2, "speed": 300.0}
		var third_origin: Vector2 = b.position - Vector2(54, 0)
		if scenario == "natural_release":
			third_origin += Vector2(0, 55)
		sim._launch_projectile(a, b.position, Vector2.ZERO, b.id,
			CHIMES, cfg.move(CHIMES), 0.0, 1.0, 4.0, "", third, third_origin)
		if scenario == "natural_release":
			sim.projectiles.back()["velocity"] = Vector2.RIGHT * 300.0
		sim._launch_projectile(a, b.position, Vector2.ZERO, b.id, CHIMES, cfg.move(CHIMES), 0.0, 1.0, 4.0, "",
			second, b.position - Vector2(18, 0))
		sim._update_projectiles()
		_check(_count(sim, "chime_interrupted") == 0 and b.current_move_id == CLAMP, "one late note alone does not cut the cast")
		if scenario == "protect":
			sim.apply_status(b, "protect", 1.0, b.id)
		if scenario == "restored":
			var restored = _duel("swablu", "beldum", Vector2i(2, 3))
			restored.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
			sim = restored
			b = sim.get_active_unit("opponent")
		for i in 5:
			sim._update_projectiles()
		var interrupted: bool = scenario in ["cancel", "restored"]
		_check(_count(sim, "chime_interrupted", CHIMES) == int(interrupted), "late notes interrupt only on real contact: " + scenario)
		_check(b.current_move_id.is_empty() == interrupted, "cancelled windup clears its pending move: " + scenario)
		for i in 16:
			if not b.current_move_id.is_empty():
				sim._unit_ai.update(sim, b, sim.tick_delta)
		_check(_count(sim, "attack_pattern_resolved", CLAMP) == int(not interrupted), "only the uninterrupted attack releases: " + scenario)


func _spore_patch() -> void:
	var sim = _duel("shroomish", "lapras", Vector2i(2, 1))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var move := "hoenn_spore_patch"
	_position(caster, Vector2(142, 240), Vector2.RIGHT)
	_position(target, Vector2(237, 240), Vector2.LEFT)
	_resolve(sim, caster, target, move)
	for i in 14:
		sim._update_telegraphs()
	_check(sim.ultimate_effects.size() == 5, "spore patch places five independent pods")
	if sim.ultimate_effects.size() != 5:
		return
	var start: Vector2 = sim.ultimate_effects[0]["center"]
	var far: Vector2 = sim.ultimate_effects[1]["center"]
	_position(target, start - Vector2(0, 106), Vector2.RIGHT)
	for i in 10:
		Effects.tick(sim)
	var before: int = target.hp
	target.position = start
	Effects.tick(sim)
	_check(target.hp < before and target.has_status("slow") and not target.has_status("rooted"), "stepping on one pod deals light damage and slows")
	target.position = far
	Effects.tick(sim)
	_check(_count(sim, "spore_stepped", move) == 2, "two separate pods can trigger on two separate steps")
	target.position = start - Vector2(0, 106)
	for i in ceili(5.0 / sim.tick_delta):
		Effects.tick(sim)
	_check(sim.ultimate_effects.is_empty() and _count(sim, "spore_stepped", move) == 0, "untriggered pods expire quietly")


func _plate_sweep() -> void:
	var sim = _duel("aron", "lapras", Vector2i(3, 1))
	var caster = sim.get_active_unit("player")
	var move: Dictionary = cfg.move("hoenn_plate_backhand")
	var profile: Dictionary = cfg.attack_pattern(caster.form_id, "hoenn_plate_backhand")
	var area := Attacks.area(Vector2(180, 240), Vector2.RIGHT, caster.radius, move, profile)
	var origin: Vector2 = area["origin"]
	_check(area["shape"] == "rect" and sim.telegraph_depth(area, origin + Vector2(5, 49), 2.0) > 0.0,
		"front-side corner belongs to the flat steel sweep")
	_check(sim.telegraph_depth(area, origin + Vector2(48, 61), 2.0) <= 0.0
		and sim.telegraph_depth(area, origin + Vector2(76, 0), 2.0) <= 0.0, "lateral and far edges of steel sweep stay square")


func _tide_arc() -> void:
	var sim = _duel("feebas", "lapras", Vector2i(2, 1))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var move := "hoenn_tide_arc"
	_position(caster, Vector2(140, 250), Vector2.RIGHT)
	_position(target, Vector2(248, 250), Vector2.LEFT)
	_resolve(sim, caster, target, move)
	for i in 18:
		sim._update_projectiles()
	_check(not sim.projectiles.is_empty() and bool(sim.projectiles[0].get("return_pass", false)), "tide crescent turns back")
	var mirror = _duel("feebas", "lapras", Vector2i(2, 1))
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	var first_hits := _count(sim, "damage", move)
	for i in 20:
		sim._update_projectiles()
		mirror._update_projectiles()
	_check(first_hits + _count(sim, "damage", move) == 2, "stationary target is hit once per pass")
	_check(mirror.get_active_unit("opponent").hp == target.hp, "return hit ledger survives JSON snapshot")


func _fault_lock() -> void:
	var sim = _duel("groudon", "lapras", Vector2i(1, 1))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_position(caster, Vector2(180, 240), Vector2.RIGHT)
	_position(target, Vector2(236, 240), Vector2.LEFT)
	_resolve(sim, caster, target, "hoenn_fault_heave")
	_check(target.has_status("rooted") and _count(sim, "knockback", "hoenn_fault_heave") == 0, "Fault Lock holds the enemy in melee range")
	var sword := "hoenn_fault_march"
	var landing: Vector2 = target.position
	sim.start_signature(caster, sword, landing)
	for i in 25:
		sim._update_telegraphs()
	_check(_count(sim, "damage", sword) == 0, "raised sword waits for impact")
	for i in 24:
		Effects.tick(sim)
	var events: Array = sim.drain_events()
	_check(events.any(func(e: Dictionary) -> bool:
		return e["type"] == "ultimate_pulse" and e.get("move_id") == sword \
			and Vector2(e["center"]).is_equal_approx(landing) and target.id in e["hit_ids"]),
		"the sword damage lands once at the marked ground point")


func _tornadoes() -> void:
	var sim = _duel("swablu", "lapras", Vector2i(2, 1))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var mid := "hoenn_cloud_hymn"
	var move: Dictionary = cfg.move(mid)
	_position(caster, Vector2(225, 280), Vector2.RIGHT)
	caster.hp -= 24
	sim.start_signature(caster, mid, caster.position)
	for i in 22:
		sim._update_telegraphs()
	var sites := Effects.wind_funnel_sites(caster.position, float(move["radius"]), move, 0.8)
	_check(sites.size() == 4 and sites[0].distance_to(sites[1]) > 40.0, "Cloud Hymn has four distinct funnels")
	_position(target, sites[1], Vector2.RIGHT)
	for i in 25:
		Effects.tick(sim)
	var events: Array = sim.drain_events()
	_check(events.any(func(e: Dictionary) -> bool:
		return e["type"] == "damage" and e.get("move_id") == mid)
		and events.any(func(e: Dictionary) -> bool: return e["type"] == "heal" and e.get("move_id") == mid),
		"an occupied tornado damages the enemy and the pulse still heals allies")
	_check(events.any(func(e: Dictionary) -> bool:
		return e["type"] == "ultimate_pulse" and e.get("move_id") == mid and e.get("funnel_centers", []).size() == 4 \
			and caster.id in e.get("healed_ids", []) and target.id in e.get("hit_ids", [])),
		"the echo reports four contact locations and the ally who actually healed")


func _sky_flight() -> void:
	var sim = _duel("rayquaza", "lapras", Vector2i(1, 1))
	sim.training_mode = true
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_position(caster, Vector2(161, 390), Vector2.UP)
	_position(target, Vector2(227, 260), Vector2.DOWN)
	var flight := "hoenn_skybreak"
	sim.start_signature(caster, flight, caster.position)
	for i in 25:
		sim._update_telegraphs()
	_check(Effects.sky_flight_active(sim, caster), "Dragon Ascent activates a separate ten-second flight")
	var total := 0.0
	var previous: Vector2 = caster.position
	var normal_speed: float = sim.effective_speed(caster)
	var ray_times: Array[int] = []
	var hit_rays := 0
	var steps := roundi(10.0 / sim.tick_delta)
	for i in steps:
		Effects.tick(sim)
		sim._unit_ai.update(sim, caster, sim.tick_delta)
		total += previous.distance_to(caster.position)
		previous = caster.position
		for event in sim.drain_events():
			if event["type"] == "sky_flight_ray":
				ray_times.append(i)
				if target.id in event["hit_ids"]:
					hit_rays += 1
	_check(total > normal_speed * 21.0 and not Effects.sky_flight_active(sim, caster), "flight moves rapidly and ends after ten seconds")
	_check(ray_times.size() == 9 and hit_rays > 0, "nine spaced eye rays are emitted and can hit")
	for i in range(1, ray_times.size()):
		_check(absf(float(ray_times[i] - ray_times[i - 1]) * sim.tick_delta - 1.15) <= sim.tick_delta, "eye pulses are separated by the tuned interval")


func _wishfall() -> void:
	var mid := "hoenn_wish_fall"
	var center := Vector2(250, 260)
	for sample in ["edge", "gap"]:
		var sim = _duel("jirachi", "squirtle", Vector2i(1, 1))
		var caster = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		_position(caster, Vector2(150, 260), Vector2.RIGHT)
		var spot := Vector2(70, 0) if sample == "edge" else Vector2(34, 34)
		_position(target, center + spot, Vector2.LEFT)
		sim.start_signature(caster, mid, center)
		for i in 24:
			sim._update_telegraphs()
		_check(sim.ultimate_effects.size() == 1, "Wish Fall becomes a delayed effect")
		if sim.ultimate_effects.is_empty():
			continue
		var effect: Dictionary = sim.ultimate_effects[0]
		caster.position = center + Vector2(0, 58)
		caster.hp -= 40
		var prior_hp: int = caster.hp
		var hp: int = target.hp
		Effects.pulse(sim, caster, effect)
		_check((target.hp < hp) == (sample == "edge") and caster.hp > prior_hp,
			"Wish Fall small stars hit marked sites, skip gaps, and heal allies in those sites")
		hp = target.hp
		effect["pulse"] = 1
		Effects.pulse(sim, caster, effect)
		_check((target.hp < hp) == (sample == "gap"), "The heavy star hits only the tighter center")


func _rain_bands() -> void:
	var mid := "hoenn_pressure_rain"
	var aim := Vector2(250, 260)
	for sample in ["center", "gap"]:
		var sim = _duel("kyogre", "squirtle", Vector2i(1, 1))
		var caster = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		_position(caster, Vector2(132, 260), Vector2.RIGHT)
		_position(target, aim, Vector2.LEFT)
		_resolve(sim, caster, target, mid)
		var bands: Array = sim.telegraphs
		_check(bands.size() == 3 and bands[0]["time_left"] < bands[1]["time_left"] and bands[1]["time_left"] < bands[2]["time_left"],
			"Pressure Rain telegraphs three bands with independent deadlines")
		if bands.size() != 3:
			continue
		var mirror = _duel("kyogre", "squirtle", Vector2i(1, 1))
		mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
		_check(mirror.telegraphs.size() == 3 and mirror.telegraphs[2]["beat"] == 2
			and mirror.telegraphs[2]["shape"] == "rect" and mirror.telegraphs[2]["width"] == 30.0,
			"Rain lane geometry and timing survive a room snapshot")
		if sample == "gap":
			target.position += Vector2(0, 34)
		sim.drain_events()
		for i in 40:
			sim._update_telegraphs()
		_check(_count(sim, "damage", mid) == int(sample == "center"),
			"Standing in the gap avoids all three rain checks")


func _wing_laser() -> void:
	var mid := "hoenn_wing_laser"
	var sim = _duel("latios", "celebi", Vector2i(1, 1))
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_position(caster, Vector2(150, 260), Vector2.RIGHT)
	_position(target, Vector2(278, 260), Vector2.LEFT)
	var shot := "johto_celebi_ancient_power"
	for lane in [Vector2(230, 260), Vector2(244, 260), Vector2(235, 284), Vector2(215, 260)]:
		var weight := 2 if lane.x == 215 else 1
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, shot, cfg.move(shot),
			0.0, 1.0, 3.0, "", {"weight": weight}, lane)
	_resolve(sim, caster, target, mid)
	for i in 8:
		sim._update_telegraphs()
	_check(sim.projectiles[0]["ended"] and not sim.projectiles[1]["ended"] and not sim.projectiles[2]["ended"]
		and not sim.projectiles[3]["ended"], "Wing Laser cuts only the closest light shot inside its narrow lane")
	_check(_count(sim, "projectile_cut", mid) == 1, "Wing Laser publishes one contact cue")
