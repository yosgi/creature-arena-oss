extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const Serde := preload("res://scripts/net/serde.gd")

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var seen := {}
	var count := 0
	for move_id in cfg.section("moves"):
		var mv: Dictionary = cfg.move(String(move_id))
		if String(mv.get("kind", "")) == "signature":
			count += 1
			var pattern := String(mv.get("ultimate_pattern", ""))
			if not UltimatePatterns.PATTERNS.has(pattern):
				_fail("unmapped signature: " + String(move_id))
				return
			# Grab and rescue require a separate fixture with both teams on the field.
			if pattern != "toss":
				seen[pattern] = true
	# Keep the reusable flight behavior covered even without a released fighter using it.
	if not seen.has("sky_flight"):
		var moves: Dictionary = cfg.section("moves")
		moves["test_sky_flight"] = {
			"kind": "signature", "type": "dragon", "power": 54, "ultimate_pattern": "sky_flight",
			"phase_only": true, "flight_seconds": 10.0, "flight_speed": 2.65,
			"flight_pulse_interval": 1.15, "flight_first_pulse": 0.66, "flight_pulse_scale": 0.29,
			"flight_ray_range": 275.0, "flight_ray_width": 29.0,
		}
		seen["sky_flight"] = true
	if seen.size() != UltimatePatterns.PATTERNS.size() - 1:
		_fail("missing default pattern archetypes")
		return
	var forms := 0
	for creature_id in cfg.section("creatures"):
		var creature: Dictionary = cfg.creature(String(creature_id))
		var unit = BattleUnit.new()
		unit.setup("audit_0", "player", 0, String(creature_id), creature, {})
		for stage in range(1, unit.max_evolution_stage + 1):
			unit.apply_stage(creature, stage)
			forms += 1
			if not UltimatePatterns.PATTERNS.has(String(cfg.move(unit.signature_move_id).get("ultimate_pattern", ""))):
				_fail("creature stage missing ultimate: %s stage %d" % [creature_id, stage])
				return
	var sim = BattleSim.new(cfg, 44)
	sim.set_tactics_enabled("opponent", false)
	var caster = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	caster.position = Vector2(240, 340)
	enemy.position = Vector2(240, 240)
	var tele := {"unit_id": caster.id, "side": caster.side, "move_id": "thunderbolt", "center": enemy.position,
		"direction": Vector2.UP, "origin": caster.position, "radius": 80.0, "length": 200.0, "width": 70.0}
	UltimatePatterns.activate(sim, caster, tele)
	if sim.field_zones.size() != 1 or String(sim.field_zones[0]["kind"]) != "electric":
		_fail("electric terrain was not created")
		return
	if sim.ultimate_effects.size() != 1 or String(sim.ultimate_effects[0]["pattern"]) != "orbit":
		_fail("orbit effect was not created")
		return
	var json := Serde.to_json(sim.snapshot("player"))
	var snap: Dictionary = Serde.from_json(json)
	var mirror = BattleSim.new(cfg, 44)
	mirror.load_snapshot(snap)
	if mirror.ultimate_effects.size() != 1 or mirror.field_zones.size() != 1:
		_fail("effect snapshot was not restored")
		return
	for i in 20:
		UltimatePatterns.tick(sim)
	if sim.projectiles.is_empty():
		_fail("orbit did not launch projectile")
		return
	for pattern in UltimatePatterns.PATTERNS:
		if not seen.has(pattern):
			continue
		var move_id := ""
		for key in cfg.section("moves"):
			if String(cfg.move(String(key)).get("ultimate_pattern", "")) == pattern:
				move_id = String(key)
				break
		var trial = BattleSim.new(cfg, 50)
		trial.set_tactics_enabled("opponent", false)
		var unit = trial.get_active_unit("player")
		var opponent = trial.get_active_unit("opponent")
		unit.position = Vector2(240, 350)
		opponent.position = Vector2(240, 260)
		trial.set_unit_state(unit, "idle", "")
		trial.set_unit_state(opponent, "idle", "")
		if pattern == "healing":
			unit.hp -= 40
		var hp_before: int = unit.hp
		var position_before: Vector2 = unit.position
		var template := {"unit_id": unit.id, "side": unit.side, "move_id": move_id, "center": opponent.position,
			"direction": Vector2.UP, "origin": unit.position, "radius": 80.0, "length": 160.0, "width": 80.0}
		UltimatePatterns.activate(trial, unit, template)
		if pattern == "healing" and unit.hp <= hp_before:
			_fail("healing pattern did not heal")
			return
		if pattern == "rage" and not unit.has_status("attack_up_2"):
			_fail("rage pattern did not grant attack")
			return
		if pattern == "status" and not opponent.has_status("slow"):
			_fail("status pattern did not slow")
			return
		for i in 100:
			UltimatePatterns.tick(trial)
		if ["dash", "ricochet", "slam", "sky_flight"].has(pattern) and unit.position == position_before:
			_fail("movement pattern did not move: " + pattern)
			return
		var events := trial.drain_events()
		var activated := false
		var pulsed := false
		var froze := false
		for ev in events:
			if String(ev.get("type", "")) == "ultimate_pattern_started" and String(ev.get("pattern", "")) == pattern:
				activated = true
			if String(ev.get("type", "")) == "ultimate_pulse" and String(ev.get("pattern", "")) == pattern:
				pulsed = true
			if pattern == "sky_flight" and ev.get("type") == "sky_flight_ray":
				pulsed = true
			if String(ev.get("type", "")) == "status_applied" and String(ev.get("status", "")) == "freeze":
				froze = true
		if not activated:
			_fail("pattern did not activate: " + pattern)
			return
		if not ["status", "healing", "rage"].has(pattern) and not pulsed:
			_fail("pattern did not pulse: " + pattern)
			return
		if pattern == "storm" and not froze:
			_fail("ice storm did not freeze")
			return
	var wired = BattleSim.new(cfg, 102)
	wired.set_tactics_enabled("opponent", false)
	var player = wired.get_active_unit("player")
	var rival = wired.get_active_unit("opponent")
	wired.set_unit_state(rival, "channeling", "")
	wired.start_signature(player, "thunderbolt", rival.position)
	for i in 40:
		wired.step()
	var resolved := false
	var patterned := false
	for ev in wired.drain_events():
		if String(ev.get("type", "")) == "signature_resolved": resolved = true
		if String(ev.get("type", "")) == "ultimate_pattern_started": patterned = true
	if not resolved or not patterned:
		_fail("normal signature resolution was not wired to patterns")
		return
	print("PASS test_ultimate_patterns: %d signature moves, %d patterns, %d creature stages, terrain and snapshot" % [count, seen.size(), forms])
	quit(0)

func _fail(message: String) -> void:
	printerr("FAIL test_ultimate_patterns: " + message)
	quit(1)
