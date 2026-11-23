extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const BEAM := "johto_suicune_aurora_beam"
const WATER := "johto_suicune_water_pulse"
const BLIZZARD := "johto_suicune_blizzard"

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("suicune") == "legendary" and not content.starter_families.has("suicune"), "Suicune is in the legendary unlock pool")
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["suicune", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 24517, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var beast = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(beast.is_final_stage() and beast.type == "water" and beast.move_ids == [BEAM, WATER], "Suicune starts with its complete Water kit")
	beast.position = Vector2(220, 480)
	rival.position = beast.position + Vector2(0, -95)
	rival.max_hp = 5000
	rival.hp = 5000
	sim.apply_hit(beast, rival, BEAM)
	check(not rival.has_status("attack_down_1"), "Aurora Beam at short distance does not reduce Attack")
	rival.position = beast.position + Vector2(0, -143)
	sim.apply_hit(beast, rival, BEAM)
	check(rival.has_status("attack_down_1"), "Aurora Beam at long distance reduces Attack")
	beast.move_cooldowns[BEAM] = 2.0
	sim.apply_hit(beast, rival, WATER)
	check(is_equal_approx(beast.move_cooldowns[BEAM], 1.35) and beast.has_status("partner_speed"), "Water Pulse converts an active Attack drop into mobility and a shorter beam cooldown")

	var aim := Vector2(220, 320)
	rival.position = aim + Vector2(157, 0)
	sim.apply_status(beast, "stun", 2.0, rival.id)
	sim.apply_status(beast, "rooted", 2.0, rival.id)
	sim.apply_status(beast, "poisoned", 4.0, rival.id)
	beast.signature_charge = 1.0
	var card: Dictionary = sim.rules.find_signature_card("player", beast.id)
	check(not card.is_empty() and sim.play_card("player", str(card.get("card_id", "")), {"point": aim}), "the actual signature card is playable while stunned")
	check(beast.state == "channeling" and not beast.has_status("stun") and not beast.has_status("rooted") and beast.has_status("poisoned"), "Blizzard cleanses stun and root on cast and leaves independent statuses")
	var rival_hp: int = rival.hp
	for i in 56:
		sim.step()
	check(rival.hp == rival_hp, "an enemy outside the fixed zone avoids the warning burst and first pulse")
	beast.position = Vector2(390, 445)
	rival.position = aim
	for i in 70:
		sim.step()
	var pulses := 0
	var freezes := 0
	for ev in sim.drain_events():
		if ev.type == "ultimate_pulse" and ev.move_id == BLIZZARD:
			pulses += 1
			check(ev.center.is_equal_approx(aim), "the storm stays at the selected point after the caster moves")
			if ev.pulse == 0:
				check(ev.hit_ids.is_empty(), "the first pulse misses outside the zone")
		elif ev.type == "status_applied" and ev.status == "freeze" and ev.get("move_id") == BLIZZARD:
			freezes += 1
	check(pulses == 5 and freezes == 1 and rival.hp < rival_hp, "the storm emits five pulses and freezes on the third damaging pulse")
	check(sim.field_zones.size() == 1 and sim.field_zones[0].kind == "ice", "Blizzard leaves an ice field")

	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.state = "idle"
	ally.action_cooldown = 120.0
	sim.apply_status(ally, "speed_down_1", 5.0, rival.id)
	sim.apply_status(ally, "attack_down_1", 5.0, rival.id)
	sim.summon_partner("player", beast.id, 5.0)
	check(ally.has_status("mist_ward") and not ally.has_status("speed_down_1") and ally.has_status("attack_down_1"), "Mist clears Speed Down and retains an existing Attack drop")
	check(not sim.apply_status(ally, "defense_down_1", 3.0, rival.id), "Mist prevents new negative stat stages")
	check(sim.apply_status(ally, "slow", 2.0, rival.id) and sim.apply_status(ally, "poisoned", 2.0, rival.id), "Mist leaves non-stage slow and poison rules intact")
	for i in 65:
		sim.step()
	check(not ally.has_status("mist_ward") and sim.apply_status(ally, "defense_down_1", 3.0, rival.id), "new negative stages apply after the brief ward expires")

	if failures == 0:
		print("PASS test_johto_suicune")
	quit(failures)
