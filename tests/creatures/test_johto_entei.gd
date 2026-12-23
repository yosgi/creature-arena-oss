extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const FANG := "johto_entei_fire_fang"
const STOMP := "johto_entei_stomping_tantrum"
const FIRE := "johto_entei_sacred_fire"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("entei") == "legendary" and not content.starter_families.has("entei"), "Entei is in the legendary unlock pool")
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["entei", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 24417, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var beast = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(beast.is_final_stage() and beast.type == "fire" and beast.move_ids == [FANG, STOMP], "Entei uses its standalone Fire kit")
	beast.position = Vector2(220, 480)
	rival.position = Vector2(220, 377)
	rival.max_hp = 5000
	rival.hp = 5000
	sim._unit_ai._start_attack(sim, beast, {"id": rival.id, "pos": rival.position}, FANG)
	rival.position = Vector2(420, 320)
	for i in 31:
		sim.step()
	check(rival.hp == 5000 and beast.counter("temper") == 1, "an actual missed dash stores one retaliation charge")
	rival.position = beast.position + Vector2(0, -53)
	rival.secondary_type = "flying"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(beast, rival, STOMP) == 0 and beast.counter("temper") == 1, "Protect blocks Stomp without spending the retaliation charge")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	var hp: int = rival.hp
	var base_damage: int = sim.apply_hit(beast, rival, STOMP)
	check(rival.hp < hp - base_damage and rival.has_status("slow") and beast.counter("temper") == 0, "the next damaging stomp spends the charge for bonus damage and slow")
	sim.apply_hit(beast, rival, FANG)
	check(beast.has_status("partner_guard"), "a damaging bite opens brief protection")

	var aim := Vector2(220, 320)
	beast.position = Vector2(220, 455)
	rival.position = aim
	beast.action_cooldown = 120.0
	sim.drain_events()
	sim.start_signature(beast, FIRE, aim)
	for i in 42:
		sim.step()
	check(direct_hits(sim) == 1 and rival.has_status("burn"), "the initial core erupts once and applies the signature burn")
	check(sim.field_zones.is_empty(), "a persistent lava field does not occupy the safe center")
	for i in 17:
		sim.step()
	check(direct_hits(sim) == 0, "the central target avoids the first annulus")
	var resumed = BattleSim.new(cfg, 24417, {}, match_spec)
	resumed.load_snapshot(sim.snapshot("player"))
	var resumed_caster = resumed.get_active_unit("player")
	resumed_caster.position = Vector2(400, 450)
	resumed_caster.action_cooldown = 120.0
	var target = resumed.get_active_unit("opponent")
	target.speed = 0
	target.position = aim + Vector2(85, 0)
	for i in 18:
		resumed.step()
	check(direct_hits(resumed) == 1, "the second ring stays on the original point after snapshot restore and hits a target in its band")
	target.position = aim
	for i in 18:
		resumed.step()
	check(direct_hits(resumed) == 0 and resumed.ultimate_effects.is_empty(), "returning to the core avoids the final ring")

	sim.swap_in("player", "player_1", false)
	sim.apply_shield(rival, 2.0, .4)
	sim.summon_partner("player", beast.id, 5.0)
	check(rival.has_status("gaze_lock") and is_equal_approx(rival.shield_time_left, 1.2), "Scary Face slows the enemy and shortens an existing shield")
	if failures == 0:
		print("PASS test_johto_entei")
	quit(failures)


func direct_hits(sim) -> int:
	var count := 0
	for event in sim.drain_events():
		if event.type == "damage" and event.get("move_id") == FIRE:
			count += 1
	return count
