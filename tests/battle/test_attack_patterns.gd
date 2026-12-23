extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Pattern := preload("res://scripts/battle/attack_patterns.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFollowups := preload("res://scripts/battle/move_followups.gd")
const Serde := preload("res://scripts/net/serde.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

var cfg = BattleConfig.load_default()
var index = ContentIndex.load_default()
var failures := 0


func _initialize() -> void:
	_test_roster()
	_test_clashes()
	_test_cut()
	_test_fork_and_reflection()
	_test_mew_fork()
	_test_stagger_and_steering()
	_test_beams_and_bombs()
	_test_grounded_rock_patterns()
	_test_continuous_regular_moves()
	_test_ferry_wake_pacing()
	_test_reflect_wall()
	_test_net_and_fox_fire()
	_test_mirror_transform_cadence()
	_test_beam_reply()
	_test_hydro_guard()
	_test_reactive_cut()
	_test_combo_and_ward()
	_test_dodge_cue()
	_test_dash_followup()
	_test_empowered_dashes()
	_test_empowered_bite()
	_test_empowered_projectiles()
	_test_adventure_bank_and_reflect()
	_test_feather_wall()
	_test_new_contact_replies()
	_test_powder_setup()
	_test_ribbon_and_time_echo()
	_test_legendary_move_timing()
	_test_scatter_and_repeat_reflection()
	_test_unit_boundary()
	_test_frenzy_plant_lane()
	if failures == 0:
		print("PASS test_attack_patterns")
	quit(failures)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", problem)


func _duel(first: String, second: String, distance: float = 145.0, config = null):
	var sim = BattleSim.new(cfg if config == null else config, 81, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [index.family_of(first)], "start_stage": index.form_stage(first)},
		{"side": "opponent", "roster": [index.family_of(second)], "start_stage": index.form_stage(second)},
	]})
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.position = Vector2(100, 200)
	b.position = Vector2(100 + distance, 200)
	sim.set_unit_state(a, "idle", b.id)
	sim.set_unit_state(b, "idle", a.id)
	a.facing = Vector2.RIGHT
	b.facing = Vector2.LEFT
	sim.drain_events()
	return sim


func _cast(sim, u, move_id: String) -> void:
	u.state = "attacking"
	u.current_move_id = move_id
	sim.resolve_attack(u)
	u.current_move_id = ""


func _events(sim, type: String) -> Array:
	return sim.drain_events().filter(func(ev: Dictionary) -> bool: return ev["type"] == type)


func _test_roster() -> void:
	var forms: Dictionary = cfg.section("attack_patterns")
	_check(forms.size() >= 88, "two waves cover at least 88 forms")
	var count := 0
	var distinct := {}
	for form in forms:
		var sim = _duel(form, "snorlax", 68)
		var unit = sim.get_active_unit("player")
		var foe = sim.get_active_unit("opponent")
		_check(unit.form_id == form, "stage resolves to %s" % form)
		for move_id in forms[form]:
			count += 1
			var profile: Dictionary = forms[form][move_id]
			var kind: String = profile["kind"]
			distinct[JSON.stringify(profile, "", true)] = true
			_check(unit.move_ids.has(move_id), "%s can equip %s" % [form, move_id])
			unit.target_id = unit.id if kind == "ward" else foe.id
			_cast(sim, unit, move_id)
			if kind in Pattern.SHOTS:
				_check(not sim.projectiles.is_empty(), "%s creates a projectile" % move_id)
			elif kind in ["beam", "bomb", "combo", "ribbon"]:
				_check(not sim.telegraphs.is_empty(), "%s creates a timed strike" % move_id)
			elif kind == "breath":
				_check(sim.ultimate_effects.size() == 1 and unit.state == "recovering", "%s starts a continuous breath" % move_id)
				sim.ultimate_effects.clear()
			elif kind in Pattern.CONTACT:
				_check(not _events(sim, "attack_pattern_resolved").is_empty(), "%s releases an area attack" % move_id)
			elif kind == "ward":
				_check(unit.has_shield(), "%s grants a shield" % move_id)
			elif kind == "dash":
				unit.current_move_id = move_id
				sim._unit_ai._start_dash(sim, unit, cfg.move(move_id))
				_check(not sim._unit_ai._mem(unit)["dash"].is_empty(), "%s starts its dash" % move_id)
			else:
				_check(false, "unknown pattern %s" % kind)
			sim.telegraphs.clear()
			sim.projectiles.clear()
			sim.bubble_bursts.clear()
	_check(distinct.size() >= 100, "at least 100 distinct authored profiles across evolution stages")
	print("Attack patterns: %d forms, %d variants" % [forms.size(), count])


func _shot(id: String, owner, origin: Vector2, velocity: Vector2, weight: int = 1) -> Dictionary:
	return {"id": id, "owner_id": owner.id, "side": owner.side, "move_id": owner.move_ids[0], "position": origin,
		"velocity": velocity, "travel_left": 280.0, "target_id": "", "pattern": "dart", "weight": weight, "ended": false}


func _test_clashes() -> void:
	var sim = _duel("pikachu", "raichu", 240)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var left := Vector2(180, 200)
	var right := Vector2(220, 200)
	var speed := Vector2(1350, 0)
	sim.projectiles = [_shot("p1", a, left, speed), _shot("p2", b, right, -speed)]
	sim._update_projectiles()
	_check(sim.projectiles.is_empty() and _events(sim, "projectile_clash").size() == 1, "swept opposing light shots cancel")
	sim.projectiles = [_shot("p3", a, left, speed, 3), _shot("p4", b, right, -speed)]
	sim._update_projectiles()
	_check(sim.projectiles.size() == 1 and sim.projectiles[0]["weight"] == 2
		and is_equal_approx(sim.projectiles[0]["damage_scale"], 0.72), "heavy shot continues with reduced damage")
	sim.projectiles = [_shot("p5", a, left, speed), _shot("p6", a, right, -speed)]
	sim._update_projectiles()
	_check(sim.projectiles.size() == 2 and _events(sim, "projectile_clash").size() == 1, "friendly shots pass (only previous clash logged)")
	b.position = Vector2(220, 200)
	sim.projectiles = [_shot("p7", a, left, speed), _shot("p8", b, right + Vector2(25, 0), -speed)]
	sim._update_projectiles()
	_check(_events(sim, "projectile_clash").is_empty(), "body impact beats a later crossing")


func _test_cut() -> void:
	var sim = _duel("charizard", "cloyster", 166)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	sim.projectiles = [
		_shot("light", b, a.position + Vector2(44, 0), Vector2.LEFT * 200),
		_shot("light2", b, a.position + Vector2(47, -12), Vector2.LEFT * 200),
		_shot("heavy", b, a.position + Vector2(50, 12), Vector2.LEFT * 200, 2),
		_shot("rear", b, a.position + Vector2(-46, 0), Vector2.RIGHT * 200),
		_shot("friendly", a, a.position + Vector2(35, 0), Vector2.RIGHT * 200),
	]
	_cast(sim, a, "slash@charizard")
	var events: Array = sim.drain_events()
	var ends := events.filter(func(ev): return ev["type"] == "projectile_ended" and ev["reason"] == "cut")
	_check(ends.map(func(ev): return ev["projectile_id"]) == ["light", "light2"],
		"blade clears only light hostile shots inside its cone")
	var cuts := events.filter(func(ev): return ev["type"] == "projectile_cut")
	_check(cuts.size() == 1 and cuts[0]["count"] == 2 and cuts[0]["direction"] == Vector2.RIGHT,
		"one swing emits one cut cue for all cleared shots")
	var dodge_hp: int = b.hp
	b.position = a.position + Vector2(-48, 0)
	_cast(sim, a, "slash@charizard")
	_check(b.hp == dodge_hp, "target can evade to the rear of a locked swing")


func _test_fork_and_reflection() -> void:
	var sim = _duel("golbat", "farfetchd", 210.0)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	_cast(sim, a, "canon_air_slash@golbat")
	var original: Vector2 = sim.projectiles[0]["velocity"]
	for _i in 8:
		sim._update_projectiles()
	_check(sim.projectiles.size() == 2, "a mature center shot is replaced by two branches")
	if sim.projectiles.size() != 2:
		return
	var left: Vector2 = sim.projectiles[0]["velocity"]
	var right: Vector2 = sim.projectiles[1]["velocity"]
	_check(left.angle_to(original) > 0.2 and original.angle_to(right) > 0.2 and _events(sim, "projectile_split").size() == 1,
		"split branches open independent flanking lanes")
	var light := _shot("light", a, b.position - Vector2(44, 0), Vector2.RIGHT * 360.0)
	var heavy := _shot("heavy", a, b.position - Vector2(38, 20), Vector2.RIGHT * 360.0, 2)
	sim.projectiles = [light, heavy]
	_cast(sim, b, "canon_leaf_blade@farfetchd")
	_check(light["owner_id"] == b.id and light["velocity"].x < 0.0 and not light["ended"]
		and not heavy["ended"] and heavy["owner_id"] == a.id, "reflecting cut returns one light shot and leaves heavy shots intact")
	var deflection: Array = sim.drain_events()
	var kinds := deflection.map(func(ev: Dictionary) -> String: return ev["type"])
	_check(kinds.count("projectile_deflected") == 1 and not kinds.has("melee_missed"),
		"a successful parry announces the redirected shot without a miss")
	var restored = BattleSim.new(cfg)
	restored.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	_check(restored.projectiles[0]["deflected"] and restored.projectiles[0]["side"] == b.side, "reflection ownership survives snapshot transport")
	var shooter_hp: int = a.hp
	var defender_hp: int = b.hp
	sim.projectiles = [light]
	for _i in 16:
		sim._update_projectiles()
	_check(a.hp < shooter_hp and b.hp == defender_hp, "reflected shot can hit its previous owner")
	sim.projectiles = [_shot("other", b, a.position + Vector2(52, 0), Vector2.LEFT * 360.0)]
	_cast(sim, a, "canon_air_slash@golbat")
	for _i in 10:
		sim._update_projectiles()
	_check(_events(sim, "projectile_split").is_empty(), "intercepting the center shot prevents the fork")


func _test_mew_fork() -> void:
	for lane in 3:
		var sim = _duel("mew", "pichu", 190.0)
		var caster = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		_cast(sim, caster, "canon_psyshock")
		var first: Dictionary = sim.projectiles[0]
		var center_id := str(first["id"])
		for _tick in 10:
			sim._update_projectiles()
		_check(sim.projectiles.size() == 3, "Mew's split opens three lanes")
		if sim.projectiles.size() != 3:
			return
		var replica := BattleSim.new(cfg)
		replica.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
		_check(replica.projectiles[0]["split_center"] and replica.projectiles[1]["split_child"] and replica.projectiles[2]["split_child"],
			"the primary and wings keep their visual roles after snapshot transport")
		_check(str(sim.projectiles[0]["id"]) == center_id and str(sim.projectiles[0]["pattern"]) == "dart",
			"Mew's center projectile keeps its original trajectory and only splits once")
		var shot: Dictionary = sim.projectiles[lane]
		if lane > 0:
			# Dodge from the initial aim into one of the side lanes after the split.
			target.position = Vector2(shot["position"]) + Vector2(shot["velocity"]).normalized() * 96.0
		var hp: int = target.hp
		sim.drain_events()
		for _tick in 30:
			sim._update_projectiles()
		var hits: Array = _events(sim, "projectile_ended").filter(func(ev): return ev.get("reason") == "unit")
		_check(target.hp < hp and hits.size() == 1 and hits[0]["projectile_id"] == shot["id"],
			"Mew can connect on lane %d, even after the split" % lane)


func _test_stagger_and_steering() -> void:
	var sim = _duel("pikachu", "alakazam")
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	_cast(sim, a, "canon_thunder_shock@pikachu")
	b.position += Vector2(0, 90)
	for _i in 10:
		sim._tick_bubble_bursts()
	_check(sim.projectiles.size() == 3 and Vector2(sim.projectiles[0]["velocity"]).angle_to(sim.projectiles[1]["velocity"]) > 0.17,
		"three-shot burst re-aims between beats")
	sim.projectiles.clear()
	b.facing = b.position.direction_to(a.position)
	_cast(sim, b, "canon_psyshock@alakazam")
	var original: Vector2 = sim.projectiles[0]["velocity"]
	a.position += Vector2(0, 80)
	sim._update_projectiles()
	var direction: Vector2 = sim.projectiles[0]["velocity"]
	_check(absf(original.angle_to(direction)) > 0.02 and absf(original.angle_to(direction)) < 0.16, "homing turns at a bounded rate")
	var mirror = BattleSim.new(cfg)
	var snap: Dictionary = Serde.from_json(Serde.to_json(sim.snapshot("player")))
	mirror.load_snapshot(snap)
	_check(mirror.projectiles.size() == 1 and mirror.projectiles[0]["pattern"] == "homing"
		and is_equal_approx(mirror.projectiles[0]["age"], sim.projectiles[0]["age"]), "wire snapshot keeps steering state")


func _test_beams_and_bombs() -> void:
	var sim = _duel("venusaur", "magneton", 210)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	_cast(sim, a, "razor_leaf@venusaur")
	_cast(sim, b, "canon_flash_cannon@magneton")
	var mirror = BattleSim.new(cfg)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	_check(mirror.telegraphs.size() == 2 and mirror.telegraphs[0]["pattern"] == "beam", "wire snapshot keeps beam warnings")
	for _i in 15:
		sim._update_telegraphs()
	var events: Array = sim.drain_events()
	var clashes := events.filter(func(ev): return ev["type"] == "beam_clash")
	_check(clashes.size() == 1 and a.hp == a.max_hp and b.hp == b.max_hp,
		"overlapping opposing beams meet short of each caster")
	if clashes.size() == 1:
		var hold := float(clashes[0]["hold"])
		_check(hold >= 0.4 and a.state == "recovering" and b.state == "recovering"
			and a.action_time_left >= hold and b.action_time_left >= hold, "beam casters stay in place for the clash")
		var beams := events.filter(func(ev): return ev["type"] == "attack_pattern_resolved" and ev["pattern"] == "beam")
		_check(beams.size() == 2 and beams.all(func(ev): return ev["clash_point"] == clashes[0]["position"] and ev["clash_hold"] == hold),
			"both beams persist to the same contact point")
	sim = _duel("venusaur", "magneton", 210)
	a = sim.get_active_unit("player")
	b = sim.get_active_unit("opponent")
	_cast(sim, a, "razor_leaf@venusaur")
	_cast(sim, b, "canon_flash_cannon@magneton")
	sim.start_signature(a, "frenzy_plant", b.position)
	for _i in 15:
		sim._update_telegraphs()
	_check(_events(sim, "beam_clash").size() == 1 and a.state == "channeling" and a.current_move_id == "frenzy_plant",
		"a queued beam clash preserves a signature already in progress")
	sim = _duel("slugma", "pikachu", 100)
	a = sim.get_active_unit("player")
	b = sim.get_active_unit("opponent")
	var point: Vector2 = b.position
	_cast(sim, a, "johto_slugma_flame_burst")
	b.position += Vector2(0, 105)
	sim._cancel_unit_telegraphs(a, "swapped", true)
	for _i in 18:
		sim._update_telegraphs()
	_check(b.hp == b.max_hp and sim.field_zones.size() == 1 and sim.field_zones[0]["center"] == point,
		"bomb uses the original marked point, survives the cast and leaves lava")


func _test_grounded_rock_patterns() -> void:
	var adventure = cfg.for_adventure()
	var damage_by_site: Array[int] = []
	for site in [0, 1, -1]:
		var sim = _duel("golem", "squirtle", 130.0, adventure)
		var attacker = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		_cast(sim, attacker, "canon_rock_throw@golem")
		_check(sim.telegraphs.size() == 1 and sim.projectiles.is_empty() and target.hp == target.max_hp,
			"Rock Throw lobs three rocks with one timed warning and no early damage")
		if sim.telegraphs.is_empty():
			return
		var shape: Dictionary = sim.telegraphs[0]
		var points := Pattern.rock_lob_points(shape)
		var mirror = BattleSim.new(adventure)
		mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
		_check(mirror.telegraphs.size() == 1 and Pattern.rock_lob_points(mirror.telegraphs[0]) == points,
			"Rock Throw keeps all three impact points through the wire snapshot")
		target.position = points[site] if site >= 0 else points[0] + Vector2.DOWN * 132.0
		while not sim.telegraphs.is_empty():
			sim._update_telegraphs()
		damage_by_site.append(target.max_hp - target.hp)
	_check(damage_by_site[0] > damage_by_site[1] and damage_by_site[1] > 0 and damage_by_site[2] == 0,
		"Rock Throw lands harder in the middle, hits on either side and misses outside the circles")

	var sim = _duel("steelix", "squirtle", 115.0, adventure)
	var attacker = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var first: Vector2 = attacker.position + Vector2(36, -15)
	var second: Vector2 = attacker.position + Vector2(43, 17)
	sim.projectiles = [
		_shot("left", target, first, Vector2.LEFT * 130),
		_shot("right", target, second, Vector2.LEFT * 130),
		_shot("heavy", target, attacker.position + Vector2(53, 0), Vector2.LEFT * 130, 2),
	]
	_cast(sim, attacker, "adventure_stone_barricade")
	var cuts := _events(sim, "projectile_cut")
	_check(cuts.size() == 1 and cuts[0]["cut_points"] == PackedVector2Array([first, second])
		and not sim.projectiles[2]["ended"], "Stone Barricade reports the real contact points and leaves heavy fire flying")


func _test_continuous_regular_moves() -> void:
	var sim = _duel("charizard", "snorlax", 128.0)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	_cast(sim, a, "ember@charizard")
	var initial: int = b.hp
	for tick in 7:
		Ultimate.tick(sim)
	_check(b.hp < initial and sim.ultimate_effects.size() == 1, "breath hits during its visible stream")
	var effect: Dictionary = sim.ultimate_effects[0]
	var mirror = BattleSim.new(cfg)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	_check(mirror.ultimate_effects.size() == 1 and mirror.ultimate_effects[0]["origin"] == effect["origin"], "wire snapshot preserves active breath")
	initial = b.hp
	b.position = a.position + Vector2(0, 135)
	for tick in 24:
		Ultimate.tick(sim)
	_check(b.hp == initial and sim.ultimate_effects.is_empty(), "a target outside the sweep stops taking damage and breath expires")
	_cast(sim, a, "ember@charizard")
	sim.set_unit_state(a, "idle", b.id)
	Ultimate.tick(sim)
	_check(sim.ultimate_effects.is_empty(), "an interrupted cast cannot leave its breath behind")

	sim = _duel("flareon", "snorlax", 128.0, cfg.for_adventure())
	a = sim.get_active_unit("player")
	b = sim.get_active_unit("opponent")
	_cast(sim, a, "adventure_ember_breath")
	b.position += Vector2(0.0, 52.0)
	initial = b.hp
	for _i in 23:
		Ultimate.tick(sim)
	_check(b.hp < initial, "Flareon's short breath turns partway to follow a moving target")

	for row in [["blastoise", "adventure_shell_sweep"], ["mew", "adventure_mirror_petal"]]:
		sim = _duel(row[0], "snorlax", 63.0)
		sim.config = cfg.for_adventure()
		a = sim.get_active_unit("player")
		b = sim.get_active_unit("opponent")
		_cast(sim, a, row[1])
		for tick in 28:
			Ultimate.tick(sim)
		_check(_events(sim, "attack_pattern_resolved").size() >= 2, "%s applies repeated area hits" % row[1])
		if row[0] == "mew":
			var hp: int = b.hp
			a.position += Vector2(0, 200)
			for tick in 12:
				Ultimate.tick(sim)
			_check(b.hp == hp, "Mew carries the ring when it moves out of range")


func _test_ferry_wake_pacing() -> void:
	var sim = _duel("lapras", "snorlax", 165.0)
	sim.config = cfg.for_adventure()
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var initial: int = b.hp
	_cast(sim, a, "adventure_ferry_wake")
	_check(sim.projectiles.size() == 1 and sim.projectiles[0]["shape"] == "water_wall", "Ferry Wake launches a broad water wall")
	for tick in 13:
		sim._update_projectiles()
	_check(sim.projectiles.size() == 1 and b.hp == initial, "Ferry Wake takes time to cross open water")
	for tick in 23:
		sim._update_projectiles()
	_check(sim.projectiles.size() == 1 and b.hp < initial and b.has_status("slow"), "Ferry Wake applies its slow and keeps rolling")
	var impacts := _events(sim, "projectile_pierced")
	_check(impacts.size() == 1 and Vector2(impacts[0]["direction"]).dot(Vector2.RIGHT) > 0.0,
		"the splash uses the true direction while the wave travels past the target")


func _test_reflect_wall() -> void:
	var sim = _duel("meganium", "celebi", 105.0)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.target_id = a.id
	_cast(sim, a, "johto_chikorita_reflect")
	_cast(sim, b, "johto_celebi_ancient_power")
	for tick in 30:
		sim._update_projectiles()
	_check(a.has_status("mirror_wall") and a.hp == a.max_hp and b.hp < b.max_hp,
		"Reflect sends an incoming projectile back to its owner")
	_check(_events(sim, "projectile_deflected").size() == 1, "Reflect flips each projectile once")


func _test_net_and_fox_fire() -> void:
	var sim = _duel("raichu", "snorlax", 104.0)
	sim.config = cfg.for_adventure()
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	_cast(sim, a, "adventure_volt_net")
	for tick in 16:
		sim._update_projectiles()
	_check(b.has_status("rooted") and sim.effective_speed(b) <= 0.01, "Volt Net stops the target's movement on hit")
	sim = _duel("ninetales", "snorlax", 134.0)
	sim.config = cfg.for_adventure()
	a = sim.get_active_unit("player")
	b = sim.get_active_unit("opponent")
	_cast(sim, a, "adventure_wandering_ember")
	_check(sim.projectiles.size() == 5, "Fox fire spawns five projectiles")
	var points := {}
	for projectile in sim.projectiles:
		points[projectile["position"]] = true
	_check(points.size() == 5, "Fox flames start at five separate points around their caster")
	for tick in 45:
		sim._update_projectiles()
	_check(b.hp < b.max_hp, "the scattered flames steer back toward the target")


func _test_mirror_transform_cadence() -> void:
	var sim = _duel("ditto", "snorlax", 64.0)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var mid := "curated_copy_strike"
	var old: float = cfg.move(mid)["windup"]
	Ultimate.activate(sim, a, sim.start_signature(a, "curated_mirror_transform", b.position))
	sim._unit_ai._start_attack(sim, a, sim._unit_ai._target_info(sim, b.id), mid)
	var before: float = a.move_cooldowns[mid]
	sim._unit_ai.update(sim, a, sim.tick_delta)
	_check(a.has_status("mirror_transform") and a.statuses["mirror_transform"] >= 7.9, "Mirror Transform lasts about eight seconds")
	_check(is_equal_approx(a.action_time_left + sim.tick_delta, old * 0.5) and is_equal_approx(before - a.move_cooldowns[mid], sim.tick_delta * 2.0),
		"Mirror Transform doubles the windup and cooldown pace")


func _test_beam_reply() -> void:
	var sim = _duel("lapras", "mewtwo", 182.0)
	var lapras = sim.get_active_unit("player")
	var mewtwo = sim.get_active_unit("opponent")
	var ai = sim._unit_ai
	ai._start_attack(sim, lapras, ai._target_info(sim, mewtwo.id), "curated_lapras_ice_beam")
	mewtwo.move_cooldowns["canon_psyshock"] = 0.3
	_check(not ai._try_beam_reply(sim, mewtwo), "a cooling beam cannot be used to answer")
	mewtwo.move_cooldowns["canon_psyshock"] = 0.0
	_check(ai._try_beam_reply(sim, mewtwo) and mewtwo.current_move_id == "canon_psyshock",
		"a ready beam challenges a visible threatening lane")


func _test_hydro_guard() -> void:
	var sim = _duel("venusaur", "blastoise", 210)
	var caster = sim.get_active_unit("player")
	var turtle = sim.get_active_unit("opponent")
	var water: Dictionary = sim.start_signature(turtle, "canon_hydro_cannon", caster.position)
	water["time_left"] = 0.25
	_cast(sim, caster, "razor_leaf@venusaur")
	for i in 12:
		sim._update_telegraphs()
	var clashes := _events(sim, "beam_clash")
	_check(clashes.size() == 1 and clashes[0]["ultimate"] and caster.hp == caster.max_hp,
		"an incoming beam holds the opening Hydro Cannon impact")
	if sim.ultimate_effects.is_empty():
		_check(false, "Hydro Cannon stays active after the clash")
		return
	var effect: Dictionary = sim.ultimate_effects[0]
	_check(Ultimate.beam_guarded(effect) and effect["guard_length"] < effect["length"], "Hydro Cannon stays aimed but is initially shortened")
	var mirror := BattleSim.new(cfg)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	_check(mirror.ultimate_effects.size() == 1 and Ultimate.beam_guarded(mirror.ultimate_effects[0])
		and mirror.ultimate_effects[0]["clash_point"] == effect["clash_point"], "a guarded channel keeps its timing and contact in a snapshot")
	_check(mirror.battle_clashes.size() == 1 and mirror.battle_clashes[0]["position"] == clashes[0]["position"],
		"the pending result survives serialization with the correct contact point")
	for i in floori(2.0 / sim.tick_delta):
		Ultimate.tick(sim)
		sim._update_battle_clashes()
	_check(caster.hp == caster.max_hp and turtle.hp == turtle.max_hp and not sim.battle_clashes.is_empty(),
		"both beams remain harmless during the extra two seconds")
	var rng_state: int = sim.rng.state
	var first: bool = sim.rng.randi_range(0, 1) == 0
	var pending: Dictionary = sim.battle_clashes.front()
	var victor = sim.units[pending["unit_id"] if first else pending["target_id"]]
	var loser = sim.units[pending["target_id"] if first else pending["unit_id"]]
	var move_id := str(pending["move_id"] if first else pending["reply_move_id"])
	var normal_damage: int = sim.compute_damage(victor, loser, move_id, false)["amount"]
	var expected := mini(loser.hp, roundi(float(normal_damage) * float(pending["strike_scales"][0 if first else 1]) * 1.5))
	sim.rng.state = rng_state
	for i in ceili(1.1 / sim.tick_delta):
		Ultimate.tick(sim)
		sim._update_battle_clashes()
	var result := _events(sim, "battle_clash_resolved")
	_check(result.size() == 1 and result[0]["winner_id"] == victor.id and result[0]["amount"] == expected
		and sim.ultimate_effects.is_empty(), "the winning beam deals exactly 1.5× one hit and closes both beams")

	sim = _duel("venusaur", "blastoise", 210)
	caster = sim.get_active_unit("player")
	turtle = sim.get_active_unit("opponent")
	water = sim.start_signature(turtle, "canon_hydro_cannon", caster.position)
	water["time_left"] = sim.tick_delta
	sim._update_telegraphs()
	_cast(sim, caster, "razor_leaf@venusaur")
	for i in 11:
		sim._update_telegraphs()
	clashes = _events(sim, "beam_clash")
	_check(clashes.size() == 1 and clashes[0]["ultimate"], "a reply can also lock a channel already in flight")
	var hp: int = caster.hp
	sim.apply_status(turtle, "stun", 0.7, caster.id)
	sim._update_battle_clashes()
	_check(_events(sim, "battle_clash_cancelled").size() == 1 and sim.ultimate_effects.is_empty() and caster.hp == hp,
		"interrupting a clash removes both channels without a finishing hit")


func _test_reactive_cut() -> void:
	var sim = _duel("charizard", "cloyster", 195)
	var blade = sim.get_active_unit("player")
	var shooter = sim.get_active_unit("opponent")
	var speed := 300.0
	var slash := "slash@charizard"
	var windup := float(cfg.move(slash)["windup"])
	var origin: Vector2 = blade.position + Vector2.RIGHT * (speed * windup + 43.0)
	sim.projectiles = [_shot("heavy", shooter, origin, Vector2.LEFT * speed, 2)]
	_check(not sim._unit_ai._try_cut_projectiles(sim, blade), "a heavy shot does not bait a blade parry")
	sim.projectiles = [_shot("light", shooter, origin, Vector2.LEFT * speed)]
	_check(sim._unit_ai._try_cut_projectiles(sim, blade) and blade.current_move_id == slash, "a blade intercepts a reachable incoming light shot")


func _test_combo_and_ward() -> void:
	var sim = _duel("hitmonchan", "snorlax", 64)
	var a = sim.get_active_unit("player")
	_cast(sim, a, "canon_low_kick@hitmonchan")
	for _i in 10:
		sim._update_telegraphs()
	var beats := _events(sim, "attack_pattern_resolved")
	_check(beats.size() == 3, "three-part combo uses three separate impact timings")
	if beats.size() == 3:
		_check(beats.map(func(e): return e["beat"]) == [0, 1, 2] and not beats[1]["finisher"] and beats[2]["finisher"],
			"the final beat is marked for different animation and audio")
	_cast(sim, a, "canon_low_kick@hitmonchan")
	sim._interrupt(a)
	for _i in 10:
		sim._update_telegraphs()
	_check(_events(sim, "attack_pattern_resolved").size() == 1, "interrupt cancels the remaining combo beats")
	sim = _duel("togepi", "pikachu")
	a = sim.get_active_unit("player")
	a.target_id = a.id
	sim.apply_shield(a, 3.0, 0.65)
	_cast(sim, a, "johto_togepi_safeguard")
	_check(is_equal_approx(a.shield_reduction, 0.65), "ward does not replace an existing stronger shield")


func _test_dodge_cue() -> void:
	var sim = _duel("pikachu", "raichu", 160)
	var defender = sim.get_active_unit("player")
	var shooter = sim.get_active_unit("opponent")
	var start: Vector2 = defender.position
	for avoids in [true, false]:
		defender.position = start + Vector2.DOWN * 25.0 if avoids else start
		var shot := _shot("incoming", shooter, start + Vector2.RIGHT * 30.0, Vector2.LEFT * 480.0)
		shot["dodge_origins"] = {defender.id: start}
		sim.projectiles = [shot]
		for i in 8:
			sim._update_projectiles()
		var cues := _events(sim, "projectile_dodged")
		_check(cues.size() == int(avoids), "a graze cue plays once and only if the shot cleared the original position")
		if not cues.is_empty():
			_check(cues[0]["position"] == start, "the graze is pinned to the old position")


func _test_frenzy_plant_lane() -> void:
	var sim = _duel("venusaur", "snorlax", 170)
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var initial_hp: int = target.hp
	var warning: Dictionary = sim.start_signature(caster, "frenzy_plant", target.position)
	var move: Dictionary = cfg.move("frenzy_plant")
	for i in int(ceil(float(move["windup"]) / sim.tick_delta)) + 1:
		sim._update_telegraphs()
	_check(warning["shape"] == "line" and target.hp == initial_hp, "Frenzy Plant warns along its lane before damage starts")
	sim.drain_events()
	var frenzy_marks := 0
	for beat in 3:
		var spot := Ultimate.lane_strike_center(warning["origin"], warning["direction"], warning["length"], beat, 3)
		var radius := Ultimate.lane_strike_radius(float(warning["width"]))
		target.position = spot + Vector2.DOWN * (radius + target.radius + 2.0) if beat == 1 else spot
		var pulses: Array = []
		for i in int(round(0.6 / sim.tick_delta)):
			Ultimate.tick(sim)
			sim.identity.tick(sim, sim.tick_delta)
			for event in sim.drain_events():
				if event["type"] == "ultimate_pulse":
					pulses.append(event)
				elif event["type"] == "identity_proc" and event["rule_id"] == "frenzy_mark":
					frenzy_marks += 1
		_check(pulses.size() == 1 and pulses[0]["center"].is_equal_approx(spot) and pulses[0]["radius"] == radius,
			"each root erupts in the marked area")
		if pulses.size() == 1:
			_check(pulses[0]["hit_ids"].has(target.id) == (beat != 1), "the space immediately outside a root stays safe")

	_check(frenzy_marks == 1, "the first and last root can hit the same target without granting the mark twice")

func _test_dash_followup() -> void:
	for dodges in [false, true]:
		var sim = _duel("charizard", "lapras", 110.0, cfg.for_adventure())
		var unit = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		var ai = sim._unit_ai
		var rush := "adventure_flame_pounce"
		var basic := "slash"
		unit.move_ids.assign([basic, rush])
		unit.move_cooldowns[basic] = 5.0
		ai._start_attack(sim, unit, ai._target_info(sim, target.id), rush)
		unit.action_time_left = 0.0
		ai.update(sim, unit, sim.tick_delta)
		if dodges:
			target.position += Vector2(0, 125)
		sim.drain_events()
		var followed := 0
		var missed := false
		for i in range(24):
			ai.update(sim, unit, sim.tick_delta)
			for ev in sim.drain_events():
				if ev.type == "dash_missed":
					missed = true
				if ev.type == "attack_started" and ev.get("reason") == "dash_followup":
					followed += 1
					_check(ev.move_id == basic and ev.target_id == target.id, "dash chains the cooling basic attack against the same opponent")
		_check(followed == (0 if dodges else 1), "a finished dash grants exactly one basic attack if it reaches the target")
		_check(missed == dodges, "a dodged committed dash retains its miss and recovery")
		_check(unit.move_cooldowns[rush] > 0.0, "dash follow-up never refreshes the dash")


func _release_followup(sim, unit) -> void:
	var pending: Dictionary = unit.identity_state["move_followup"].get("pending", {})
	if not pending.is_empty():
		sim.tick = int(pending["tick"])
		MoveFollowups.tick(sim, unit)


func _test_empowered_dashes() -> void:
	for spec in [
		["arcanine", "canon_howl@arcanine", "canon_extreme_speed@arcanine", "canon_extreme_speed@arcanine", 2],
		["dragonite", "canon_agility", "adventure_wing_rush", "canon_dragon_claw@dragonite", 1],
	]:
		for dodges in [false, true]:
			var sim = _duel(spec[0], "lapras", 112.0, cfg.for_adventure())
			var unit = sim.get_active_unit("player")
			var target = sim.get_active_unit("opponent")
			_cast(sim, unit, spec[1])
			_check(unit.identity_state["move_followup"].get("charges") == spec[4], "casting the buff arms the dash")
			var ai = sim._unit_ai
			ai._start_attack(sim, unit, ai._target_info(sim, target.id), spec[2])
			unit.action_time_left = 0.0
			ai.update(sim, unit, sim.tick_delta)
			if dodges:
				target.position.y += 160.0
			var missed := false
			for i in 24:
				ai.update(sim, unit, sim.tick_delta)
				var events: Array = _events(sim, "dash_missed")
				missed = missed or not events.is_empty()
				if unit.state == "recovering":
					break
			var state: Dictionary = unit.identity_state["move_followup"]
			_check(missed == dodges and state["charges"] == int(spec[4]) - (0 if dodges else 1),
				"a dodge preserves the charge and the committed miss recovery")
			var hp: int = target.hp
			_release_followup(sim, unit)
			var strikes := _events(sim, "move_followup_strike")
			_check(strikes.size() == (0 if dodges else 1) and (target.hp < hp) != dodges,
				"only a successful dash adds a real second hit")
			if not strikes.is_empty():
				_check(strikes[0]["move_id"] == spec[3], "the dash uses its own follow-through move")


func _test_empowered_bite() -> void:
	var sim = _duel("feraligatr", "lapras", 92.0, cfg.for_adventure())
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	sim.training_mode = true
	var tele: Dictionary = sim.start_signature(unit, unit.signature_move_id, target.position)
	for i in ceili(float(tele["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	_check(unit.has_status("haste") and unit.has_status("attack_up_2")
		and unit.identity_state["move_followup"].get("charges") == 2, "Thrash keeps rage and grants two bites")
	for i in 3:
		_cast(sim, unit, "johto_feraligatr_crunch")
		var first: Array = _events(sim, "damage")
		var pending: Dictionary = unit.identity_state["move_followup"].get("pending", {})
		_check(not first.is_empty() and pending.is_empty() == (i == 2), "only the first two hits of Crunch chain")
		if i == 0 and not pending.is_empty():
			_check(float(int(pending["tick"]) - sim.tick) * sim.tick_delta >= 0.16
				and float(int(pending["tick"]) - sim.tick) * sim.tick_delta <= 0.20, "heavy bite keeps the intended interval")
			MoveFollowups.tick(sim, unit)
			_check(_events(sim, "damage").is_empty(), "the second bite waits for its own beat")
		if i == 1:
			target.position.y += 165.0
		_release_followup(sim, unit)
		var damage: Array = _events(sim, "damage")
		_check((damage.size() == 1 and damage[0].get("followup_style") == "bite") == (i == 0),
			"the second bite can hit, and can be escaped before impact")
		target.position = Vector2(192, 200)


func _test_empowered_projectiles() -> void:
	var sim = _duel("vaporeon", "lapras", 165.0, cfg.for_adventure())
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	unit.hp -= 40
	var before: int = unit.hp
	_cast(sim, unit, "canon_aqua_ring@vaporeon")
	_check(unit.hp > before and unit.has_status("regen"), "Aqua Ring still heals and regenerates")
	for i in 3:
		sim.projectiles.clear()
		_cast(sim, unit, "canon_water_pulse@vaporeon")
		_check(sim.projectiles.size() == 1, "only the center projectile releases on the first beat")
		if i == 0:
			var mirror = _duel("vaporeon", "lapras", 165.0, cfg.for_adventure())
			mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
			_release_followup(mirror, mirror.get_active_unit("player"))
			_check(mirror.projectiles.size() == 3, "snapshot preserves the late water shots")
		_release_followup(sim, unit)
		if i < 2 and sim.projectiles.size() == 3:
			var primary: Dictionary = sim.projectiles[0]
			var left: Dictionary = sim.projectiles[1]
			var right: Dictionary = sim.projectiles[2]
			_check(primary["pattern"] == "wave" and Vector2(left["velocity"]).y < 0.0
				and Vector2(right["velocity"]).y > 0.0 and float(left["hit_radius"]) < float(primary["hit_radius"]),
				"the wider center wave is followed by narrower shots on opposite sides")
		else:
			_check(i == 2 and sim.projectiles.size() == 1 and sim.projectiles[0]["pattern"] == "return",
				"spending both charges restores the regular returning shot")

	sim = _duel("vaporeon", "lapras", 165.0, cfg.for_adventure())
	unit = sim.get_active_unit("player")
	_cast(sim, unit, "canon_aqua_ring@vaporeon")
	sim.tick = int(unit.identity_state["move_followup"]["expires"])
	_cast(sim, unit, "canon_water_pulse@vaporeon")
	_check(sim.projectiles.size() == 1 and sim.projectiles[0]["pattern"] == "return", "unused charges expire")

	sim = _duel("ninetales", "lapras", 180.0, cfg.for_adventure())
	unit = sim.get_active_unit("player")
	_cast(sim, unit, "canon_nasty_plot")
	_cast(sim, unit, "adventure_wandering_ember")
	var held: Array = sim.projectiles.filter(func(p: Dictionary) -> bool: return float(p["hold_seconds"]) > 0.14)
	var origin: Vector2 = held[0]["position"] if not held.is_empty() else Vector2.ZERO
	for i in ceili(0.29 / sim.tick_delta):
		sim._update_projectiles()
	_check(sim.projectiles.size() == 5 and held.size() == 3 and held[0]["position"] == origin,
		"Fox Fire releases two front flames and leaves three staged for the flanks")
	for i in ceili(0.25 / sim.tick_delta):
		sim._update_projectiles()
	_check(not held.is_empty() and held[0]["position"] != origin, "staged flames start homing on the later beat")
	sim.projectiles.clear()
	_cast(sim, unit, "adventure_wandering_ember")
	_check(sim.projectiles.size() == 5 and sim.projectiles.all(func(p: Dictionary) -> bool: return p["hold_seconds"] == 0.14),
		"the next unbuffed cast keeps the original five-flame release")

	sim = _duel("arcanine", "lapras")
	_cast(sim, sim.get_active_unit("player"), "canon_howl@arcanine")
	_check(_events(sim, "move_followup_armed").is_empty(), "base and random battle kits do not arm adventure move buffs")


func _test_feather_wall() -> void:
	var sim = _duel("skarmory", "squirtle", 153.0, cfg.for_adventure())
	var caster = sim.get_active_unit("player")
	_cast(sim, caster, "adventure_feather_barricade")
	_check(sim.projectiles.size() == 3, "Feather Barricade fires three separate heavy projectiles")
	if sim.projectiles.size() != 3:
		return
	var center: Vector2 = sim.projectiles[1]["position"]
	var axis: Vector2 = Vector2(sim.projectiles[1]["velocity"]).normalized()
	var group: String = sim.projectiles[1]["scatter_id"]
	for i in 3:
		var pin: Dictionary = sim.projectiles[i]
		_check(is_equal_approx((Vector2(pin["position"]) - center).dot(axis.orthogonal()), float(i - 1) * 24.0)
			and Vector2(pin["velocity"]).normalized().is_equal_approx(axis), "Feather Barricade has parallel lanes and equal spacing")
		_check(pin["weight"] == 2 and not group.is_empty() and pin["scatter_id"] == group,
			"steel feathers can clash as heavy shots and still share repeated-hit scaling")
	var opponent = sim.get_active_unit("opponent")
	var flank: Vector2 = sim.projectiles[0]["position"]
	sim.projectiles.append(_shot("feather_wall_probe", opponent, flank + axis * 55.0, -axis * 470.0))
	for i in 5:
		sim._update_projectiles()
	var catches := _events(sim, "projectile_clash")
	_check(catches.size() == 1 and sim.projectiles.size() == 3,
		"the edge of the feather wall intercepts a light shot without losing the formation")


func _test_adventure_bank_and_reflect() -> void:
	var adventure = cfg.for_adventure()
	var sim = _duel("cloyster", "lapras", 125.0, adventure)
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	unit.position = Vector2(sim.arena.size.x - 63.0, 390.0)
	target.position = unit.position + Vector2.UP * 124.0
	unit.facing = Vector2.UP
	var ice := "adventure_ricochet_icicle"
	var hp: int = target.hp
	_cast(sim, unit, ice)
	var ricochets := 0
	var after_wall := false
	for i in 26:
		sim._update_projectiles()
		for event in sim.drain_events():
			if event["type"] == "projectile_ricochet":
				ricochets += 1
			if event["type"] == "damage" and event.get("move_id") == ice:
				after_wall = ricochets > 0
	_check(ricochets == 1 and after_wall and target.hp < hp, "Cloyster can aim at a wall to hit on the return path")

	sim = _duel("hitmonchan", "lapras", 84.0, adventure)
	unit = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	var counter := "adventure_cross_counter"
	var shot := _shot("reflect_me", target, unit.position + Vector2(31, 10), Vector2.LEFT * 310.0)
	sim.projectiles = [shot]
	_cast(sim, unit, counter)
	_check(shot["owner_id"] == unit.id and shot["velocity"].x > 0.0, "Cross Counter sends an incoming light shot back")
	sim.elapsed += 0.19
	_check(sim._unit_ai._try_defense_followup(sim, unit, sim.tick_delta, true)
		and unit.current_move_id == "adventure_alternating_jabs", "a single reflection opens Hitmonchan's new jabs")

func _advance_reply(sim, caster, seconds: float) -> void:
	for i in ceili(seconds / sim.tick_delta):
		sim.tick += 1
		sim.elapsed += sim.tick_delta
		sim._tick_statuses()
		MoveFollowups.tick(sim, caster)
		sim._update_telegraphs()


func _test_new_contact_replies() -> void:
	var adventure = cfg.for_adventure()
	var sim = _duel("machamp", "lapras", 69.0, adventure)
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_cast(sim, caster, "adventure_four_arm_brace")
	_cast(sim, caster, "canon_vital_throw@machamp")
	_check(target.has_status("stun") and _events(sim, "move_followup_strike").any(func(e): return e["style"] == "throw_grip"),
		"Vital Throw visibly grips a nearby opponent")
	_advance_reply(sim, caster, 0.24)
	var landing := _events(sim, "knockback")
	_check(landing.size() == 1 and absf(landing[0]["to"].y - landing[0]["from"].y) > 54.0,
		"the braced throw sends the opponent sideways and beyond normal throw distance")
	sim = _duel("machamp", "lapras", 220.0, adventure)
	caster = sim.get_active_unit("player")
	_cast(sim, caster, "canon_vital_throw@machamp")
	_check(caster.state == "recovering" and _events(sim, "move_followup_strike").is_empty(),
		"a missed throw gives the defender a recovery window")

	sim = _duel("kangaskhan", "lapras", 58.0, adventure)
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	_cast(sim, caster, "adventure_pouch_guard")
	var hp: int = caster.hp
	_advance_reply(sim, caster, 0.16)
	_check(_events(sim, "move_followup_strike").is_empty(), "Pouch Guard waits for an actual block")
	sim.apply_hit(target, caster, String(target.move_ids[0]))
	_advance_reply(sim, caster, 0.22)
	_check(caster.hp == hp and _events(sim, "move_followup_strike").any(func(e): return e["style"] == "pouch_reply" and e["hit"]),
		"Pouch Guard alone answers one blocked nearby attack")
	sim.apply_hit(target, caster, String(target.move_ids[0]))
	_advance_reply(sim, caster, 0.22)
	_check(_events(sim, "move_followup_strike").is_empty(), "one guard cannot trigger a second counter")

	sim = _duel("hitmonchan", "lapras", 64.0, adventure)
	caster = sim.get_active_unit("player")
	_cast(sim, caster, "adventure_rapid_guard")
	_cast(sim, caster, "adventure_alternating_jabs")
	_check(_events(sim, "move_followup_strike").is_empty() and not caster.identity_state["move_followup"].has("pending"),
		"boxing rhythm waits for the final jab")
	_advance_reply(sim, caster, 0.33)
	_check(_events(sim, "move_followup_strike").is_empty(), "the first two punches cannot trigger the finisher")
	_advance_reply(sim, caster, 0.45)
	_check(_events(sim, "move_followup_strike").any(func(e): return e["style"] == "extra_jab" and e["hit"]),
		"the fourth jab earns a distinct straight punch")

	sim = _duel("gengar", "lapras", 73.0, adventure)
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	var ai = sim._unit_ai
	ai._remember_evasion(sim, caster, "adventure_shadow_slip", adventure.move("adventure_shadow_slip"), target.id, "incoming")
	ai.note_skill_dodge(sim, caster, target.id, "incoming")
	_check(not ai._try_defense_followup(sim, caster, sim.tick_delta, true), "Shadow Slip can only reply after moving")
	ai._remember_evasion(sim, caster, "adventure_shadow_slip", adventure.move("adventure_shadow_slip"), target.id, "incoming")
	caster.position += Vector2(0, 25)
	ai.note_skill_evasion_moved(caster)
	ai.note_skill_dodge(sim, caster, target.id, "incoming")
	sim.elapsed += 0.19
	_check(ai._try_defense_followup(sim, caster, sim.tick_delta, true) and caster.current_move_id == "canon_poison_jab@gengar",
		"Shadow Slip opens Poison Jab after a real dodge")

	sim = _duel("suicune", "lapras", 145.0, adventure)
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	ai = sim._unit_ai
	var aurora := "johto_suicune_aurora_beam"
	var current_step: Dictionary = adventure.move("adventure_current_step")
	caster.move_cooldowns[aurora] = 1.8
	ai._remember_evasion(sim, caster, "adventure_current_step", current_step, target.id, "incoming")
	ai.note_skill_dodge(sim, caster, target.id, "incoming")
	_check(is_equal_approx(float(caster.move_cooldowns[aurora]), 1.8) and _events(sim, "skill_dodge_confirmed").is_empty(),
		"Current Step without movement gives no reward or confirmation cue")
	ai._remember_evasion(sim, caster, "adventure_current_step", current_step, target.id, "incoming")
	caster.position += Vector2(0, 25)
	ai.note_skill_evasion_moved(caster)
	ai.note_skill_dodge(sim, caster, target.id, "incoming")
	ai.note_skill_dodge(sim, caster, target.id, "incoming")
	var confirmations := _events(sim, "skill_dodge_confirmed")
	_check(is_equal_approx(float(caster.move_cooldowns[aurora]), 0.15) and confirmations.size() == 1
		and confirmations[0]["move_id"] == "adventure_current_step" and confirmations[0]["landing"] == caster.position,
		"a confirmed dodge takes 1.65 seconds off Aurora Beam and reports the real landing once")


func _test_powder_setup() -> void:
	var sim = _duel("butterfree", "lapras", 140.0, cfg.for_adventure())
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var ai = sim._unit_ai
	_check(not ai._try_utility(sim, caster, UnitAI.UtilityMoves.ADVENTURE), "Sleep Powder does not take priority without setup")
	sim.apply_status(target, "slow", 2.0, caster.id, "adventure_powder_wake")
	_check(ai._try_utility(sim, caster, UnitAI.UtilityMoves.ADVENTURE) and caster.current_move_id == "canon_sleep_powder@butterfree",
		"Butterfree prioritizes Sleep Powder against a slowed target")
	sim.apply_hit(caster, target, "canon_confusion@butterfree")
	_check(target.has_status("attack_down_1") and _events(sim, "damage").any(func(e): return e["move_id"] == "identity:caterpie:psy_flutter"),
		"Confusion converts the slow into extra damage and an Attack drop")


func _test_ribbon_and_time_echo() -> void:
	var adventure = cfg.for_adventure()
	var sim = _duel("vaporeon", "lapras", 98.0, adventure)
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_cast(sim, caster, "adventure_water_ribbon")
	_advance_reply(sim, caster, 0.24)
	_check(target.has_status("slow") and sim.telegraphs.size() == 1 and sim.telegraphs[0]["finisher"],
		"the outgoing ribbon slows and telegraphs the pull")
	_advance_reply(sim, caster, 0.47)
	var pulled := _events(sim, "knockback")
	_check(pulled.size() == 1 and pulled[0]["kind"] == "water_pull" and pulled[0]["to"].x < pulled[0]["from"].x,
		"the return pulls a target that stays inside the lane")
	_cast(sim, caster, "adventure_water_ribbon")
	_advance_reply(sim, caster, 0.24)
	target.position.y += 84.0
	_advance_reply(sim, caster, 0.47)
	_check(_events(sim, "knockback").is_empty(), "moving out of the ribbon avoids the pull")

	sim = _duel("celebi", "lapras", 128.0, adventure)
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	_cast(sim, caster, "johto_celebi_ancient_power")
	_check(sim.telegraphs.is_empty(), "Ancient Power fires once outside Trick Room")
	Ultimate.add_field(sim, "time_room", caster, caster.position, 106.0, 4.0)
	_cast(sim, caster, "johto_celebi_ancient_power")
	var origin: Vector2 = sim.projectiles.back()["position"]
	var path: Vector2 = sim.projectiles.back()["velocity"]
	_check(sim.telegraphs.size() == 1, "Trick Room schedules one visible replay")
	caster.position.y += 50.0
	_advance_reply(sim, caster, 0.58)
	_check(sim.projectiles.back()["position"] == origin and Vector2(sim.projectiles.back()["velocity"]).is_equal_approx(path)
		and sim.projectiles.back()["followup_style"] == "time_echo",
		"the echo travels the committed path independently of the caster's position")

func _test_scatter_and_repeat_reflection() -> void:
	var sim = _duel("rhydon", "lapras", 94.0, cfg.for_adventure())
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var move_id := "adventure_rolling_boulder"
	_cast(sim, caster, move_id)
	var projectiles: Array = sim.projectiles.duplicate()
	_check(projectiles.size() == 5 and not str(projectiles[0]["scatter_id"]).is_empty(), "five loose rocks share a single blast")
	for tick in 10:
		sim._update_projectiles()
	var hits := _events(sim, "damage").filter(func(e): return e.get("move_id") == move_id)
	_check(hits.size() >= 2 and int(hits[0]["amount"]) > int(hits[-1]["amount"]),
		"additional rocks hitting the same target do less damage than the first")

	sim = _duel("chikorita", "chikorita", 94.0, cfg.for_adventure())
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	sim.apply_status(caster, "mirror_wall", 4.0, caster.id)
	sim.apply_status(target, "mirror_wall", 4.0, target.id)
	sim.projectiles = [_shot("mirror_1", caster, caster.position + Vector2(18, 0), Vector2.RIGHT * 360.0)]
	for tick in 50:
		sim._update_projectiles()
	var returns := _events(sim, "projectile_deflected")
	_check(returns.size() == 3 and returns.map(func(e): return e["reflect_count"]) == [1, 2, 3],
		"one projectile can be reflected twice more, with a finite bounce cap")
	sim.projectiles = [_shot("mirror_2", caster, target.position - Vector2(24, 0), Vector2.RIGHT * 360.0),
		_shot("mirror_3", caster, target.position - Vector2(24, 5), Vector2.RIGHT * 360.0)]
	for tick in 5:
		sim._update_projectiles()
	_check(_events(sim, "projectile_deflected").size() == 2, "one mirror wall can return multiple shots")


func _test_unit_boundary() -> void:
	var sim = _duel("rhydon", "lapras")
	var unit = sim.get_active_unit("player")
	var edge: float = unit.radius * 2.0
	var corner := Vector2(-60.0, -60.0)
	_check(sim.arena.resolve_move(Vector2(80, 80), corner, unit.radius) == Vector2(edge, edge),
		"unit movement leaves one full body width from the rim")
	_check(sim.arena.clamp_to_bounds(corner, 0.0) == Vector2.ZERO,
		"projectile and field bounds still use the visible edge")


func _test_legendary_move_timing() -> void:
	var adventure = cfg.for_adventure()
	var wisps := "adventure_moltres_will_o_wisp"
	var sim = _duel("moltres", "snorlax", 140.0, adventure)
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	_check(caster.move_ids.has(wisps), "Moltres equips the three-projectile Will-O-Wisp in adventure")
	_cast(sim, caster, wisps)
	_check(sim.projectiles.size() == 3 and not target.has_status("burn"), "Will-O-Wisp travels before burning")
	for i in ceili(1.0 / sim.tick_delta):
		sim._update_projectiles()
	_check(target.has_status("burn") and target.hp < target.max_hp, "an actual wisp hit applies burn")

	sim = _duel("celebi", "snorlax", 116.0, adventure)
	caster = sim.get_active_unit("player")
	target = sim.get_active_unit("opponent")
	_cast(sim, caster, "adventure_time_seed")
	for i in floori(0.49 / sim.tick_delta):
		sim._update_telegraphs()
	_check(not target.has_status("rooted") and sim.telegraphs.size() == 1, "Time Seed has a readable rooting window")
	target.position += Vector2(0.0, 105.0)
	for i in ceili(0.30 / sim.tick_delta):
		sim._update_telegraphs()
	_check(sim.telegraphs.is_empty() and target.hp == target.max_hp and not target.has_status("rooted"),
		"leaving the marked seed area avoids root and damage")

	sim = _duel("deoxys", "snorlax", 116.0, adventure)
	caster = sim.get_active_unit("player")
	caster.target_id = caster.id
	var coat := "hoenn_compression_coat"
	_cast(sim, caster, coat)
	var replica = _duel("deoxys", "snorlax", 116.0, adventure)
	replica.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))))
	var mirrored = replica.get_active_unit("player")
	_check(mirrored.has_shield() and mirrored.shield_move_id == coat, "Compression Coat appearance survives a wire snapshot")
	sim.drain_events()
	for i in ceili(1.82 / sim.tick_delta):
		sim._tick_shields()
	var expiry := _events(sim, "shield_expired")
	_check(expiry.size() == 1 and expiry[0].get("move_id") == coat and caster.shield_move_id.is_empty(),
		"Compression Coat expiry releases the source-tagged armor once")
