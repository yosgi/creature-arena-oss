extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const Serde := preload("res://scripts/net/serde.gd")


func _initialize() -> void:
	_run.call_deferred()


func _fail(message: String) -> void:
	printerr("FAIL test_quake_bubble: ", message)
	quit(1)


func _run() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 419)
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	caster.position = Vector2(240, 420)
	target.position = Vector2(240, 300)
	target.max_hp = 1000
	target.hp = 1000
	sim.set_unit_state(caster, "idle", "")
	sim.set_unit_state(target, "idle", "")
	sim.drain_events()
	var tele := {"id": "quake_test", "unit_id": caster.id, "side": caster.side,
		"move_id": "canon_earthquake", "center": Vector2(240, 240),
		"origin": caster.position, "direction": Vector2.UP, "radius": 100.0,
		"length": 180.0, "width": 0.0}
	sim._resolve_signature(tele)
	if target.hp != 1000 or sim.ultimate_effects.size() != 1 or caster.state != "channeling":
		_fail("quake must start without one large upfront hit")
		return
	var positions: Array[Vector2] = [caster.position]
	var quake_hits: Array[int] = []
	var pulses := 0
	var pulse_hits: Array = []
	for _i in 82:
		UltimatePatterns.tick(sim)
		positions.append(caster.position)
		for ev in sim.drain_events():
			if str(ev.get("type", "")) == "ultimate_pulse" and str(ev.get("pattern", "")) == "quake":
				pulses += 1
				pulse_hits.append(ev.get("hit_ids", []))
			if str(ev.get("type", "")) == "damage" and str(ev.get("move_id", "")) == "canon_earthquake":
				quake_hits.append(int(ev.get("amount", 0)))
	var largest_step := 0.0
	for i in range(1, positions.size()):
		largest_step = maxf(largest_step, positions[i - 1].distance_to(positions[i]))
	if pulses != 3 or quake_hits.size() != 3 or largest_step > 16.0 or caster.position.distance_to(Vector2(240, 240)) > 1.0 or caster.state != "idle":
		_fail("quake needs three separated damaging landings and smooth movement: pulses=%d hits=%s pulse_hits=%s foe=%s step=%.1f pos=%s state=%s" % [pulses, quake_hits, pulse_hits, target.form_id, largest_step, caster.position, caster.state])
		return
	if quake_hits.max() > 30:
		_fail("quake landing damage remains too concentrated: %s" % [quake_hits])
		return

	var bubbles = BattleSim.new(cfg, 420)
	var shooter = bubbles.get_active_unit("player")
	var foe = bubbles.get_active_unit("opponent")
	shooter.position = Vector2(240, 500)
	foe.position = Vector2(240, 350)
	shooter.target_id = foe.id
	shooter.velocity = Vector2.ZERO
	foe.velocity = Vector2.ZERO
	bubbles.set_unit_state(shooter, "idle", "")
	bubbles.set_unit_state(foe, "idle", "")
	shooter.target_id = foe.id
	bubbles.drain_events()
	shooter.current_move_id = "canon_bubble_beam"
	bubbles.resolve_attack(shooter)
	if bubbles.projectiles.size() != 1 or bubbles.bubble_bursts.size() != 1 or shooter.state == "channeling":
		_fail("bubble sweep must fire first shot and leave the caster free to move: projectiles=%d bursts=%d state=%s target=%s" % [bubbles.projectiles.size(), bubbles.bubble_bursts.size(), shooter.state, shooter.target_id])
		return
	var first: Dictionary = bubbles.projectiles[0]
	shooter.position = Vector2(250, 500)
	foe.position = Vector2(300, 350)
	for _i in 8:
		bubbles._tick_bubble_bursts()
	if bubbles.projectiles.size() < 2:
		_fail("bubble sweep did not fire its next delayed shot")
		return
	var second: Dictionary = bubbles.projectiles[1]
	var expected: float = (foe.position - shooter.position).angle() + deg_to_rad(-6.0)
	if absf(wrapf((second["velocity"] as Vector2).angle() - expected, -PI, PI)) > 0.01 or (first["velocity"] as Vector2).is_equal_approx(second["velocity"]):
		_fail("second bubble did not re-aim around the moved target")
		return
	var saved: Dictionary = Serde.from_json(Serde.to_json(bubbles.snapshot("player")))
	var mirror = BattleSim.new(cfg, 420)
	mirror.load_snapshot(saved)
	if mirror.bubble_bursts.size() != 1 or float(mirror.projectiles[0].get("hit_radius", 0.0)) != 8.0:
		_fail("bubble sweep is not preserved in a reconnect snapshot")
		return
	for _i in 24:
		bubbles._tick_bubble_bursts()
	if bubbles.projectiles.size() != 4 or not bubbles.bubble_bursts.is_empty():
		_fail("bubble sweep must finish at four shots")
		return
	foe.max_hp = 1000
	foe.hp = 1000
	bubbles.drain_events()
	for _i in 30:
		bubbles._update_projectiles()
	var bubble_hits := 0
	for ev in bubbles.drain_events():
		if str(ev.get("type", "")) == "damage" and str(ev.get("move_id", "")) == "canon_bubble_beam":
			bubble_hits += 1
	if bubble_hits < 1 or bubble_hits >= 4:
		_fail("bubble sweep should connect some shots but leave dodgeable gaps: %d" % bubble_hits)
		return
	print("PASS test_quake_bubble: three quake landings, four re-aimed bubbles, snapshot")
	quit(0)
