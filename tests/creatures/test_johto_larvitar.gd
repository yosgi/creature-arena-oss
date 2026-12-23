extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const BITE := "johto_larvitar_bite"
const THROW := "johto_larvitar_rock_throw"
const SLIDE := "johto_pupitar_rock_slide"
const THRASH := "johto_pupitar_thrash"
const PULSE := "johto_tyranitar_dark_pulse"
const TOMB := "johto_tyranitar_sand_tomb"
const EDGE := "johto_tyranitar_stone_edge"

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("larvitar") == "rare" and content.form_for("larvitar", 3) == "tyranitar", "the rare family maps to three playable stages")
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["larvitar", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 24816, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	freeze_position(unit, Vector2(220, 455))
	freeze_position(rival, Vector2(220, 366))
	rival.max_hp = 5000
	rival.hp = 5000

	unit.signature_charge = 1.0
	var start_radius: float = unit.radius
	check(unit.move_ids == [BITE, THROW] and unit.secondary_type == "ground", "Larvitar begins as Rock/Ground with its own slots")
	check(cfg.type_multiplier("electric", unit.type, unit.secondary_type) == 0.5, "Larvitar takes half damage from Electric attacks")
	sim.apply_hit(rival, unit, THROW)
	check(not unit.has_status("attack_up_1"), "Guts does not trigger at high health")
	unit.hp = 85
	sim.apply_hit(rival, unit, THROW)
	check(unit.has_status("attack_up_1"), "low-HP direct damage triggers Guts")
	sim.remove_status(unit, "attack_up_1", "test")
	sim.apply_hit(rival, unit, THROW)
	check(not unit.has_status("attack_up_1"), "Guts respects its internal cooldown")
	check(sim.rules.find_signature_card("player", unit.id).is_empty(), "Larvitar banks its charge without a usable signature")

	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	var enemy_move: String = rival.move_ids[0]
	rival.move_cooldowns[enemy_move] = 2.0
	sim.summon_partner("player", unit.id, 5.0)
	check(rival.has_status("defense_down_1") and not ally.has_status("defense_down_1") and is_equal_approx(rival.move_cooldowns[enemy_move], 2.55), "Screech exposes the nearest opponent and delays its longest active cooldown")
	sim.return_partner("player", "timeout")
	var missing_hp: int = unit.max_hp - unit.hp
	sim.evolve_unit(unit)
	check(unit.form_id == "pupitar" and unit.move_ids == [SLIDE, THRASH] and unit.radius > start_radius, "Pupitar replaces both attacks and grows")
	check(unit.max_hp - unit.hp == missing_hp and is_equal_approx(unit.signature_charge, 1.0) and sim.rules.find_signature_card("player", unit.id).is_empty(), "the intermediate evolution preserves missing HP and still banks the signature")

	sim.summon_partner("player", unit.id, 5.0)
	check(ally.has_status("defense_up_1") and ally.has_status("crit_guard"), "Iron Defense protects the active ally")
	sim.return_partner("player", "timeout")
	sim.swap_in("player", unit.id, false)
	freeze_position(unit, Vector2(220, 455))
	rival.position = Vector2(220, 366)
	rival.type = "ghost"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(unit, rival, THRASH)
	check(not unit.has_status("partner_guard"), "Protect blocks Thrash so Pupitar cannot brace")
	sim.remove_status(rival, "protect", "test")
	rival.type = "normal"
	sim._unit_ai._start_attack(sim, unit, {"id": rival.id, "pos": rival.position}, THRASH)
	for i in 28:
		sim.step()
	check(unit.has_status("partner_guard"), "real Thrash contact gives Pupitar a guard window")
	var previous_cd: float = unit.move_cooldowns[THRASH]
	sim.apply_hit(unit, rival, SLIDE)
	check(is_equal_approx(unit.move_cooldowns[THRASH], previous_cd - .65), "Rock Slide advances Thrash while guarded")

	sim.evolve_unit(unit)
	check(unit.form_id == "tyranitar" and unit.move_ids == [PULSE, TOMB] and unit.secondary_type == "dark", "Tyranitar changes to Rock/Dark and its own kit")
	check(unit.max_hp - unit.hp == missing_hp and cfg.type_multiplier("psychic", unit.type, unit.secondary_type) == 0.5 and cfg.type_multiplier("fighting", unit.type, unit.secondary_type) == 4.0, "final evolution preserves missing HP and correctly changes type matchups")
	freeze_position(unit, Vector2(220, 455))
	rival.position = Vector2(220, 370)
	rival.secondary_type = "flying"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(unit, rival, TOMB)
	check(sim.zones.is_empty(), "Sand Tomb leaves no trap when Protect stops the hit")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	sim._unit_ai._start_attack(sim, unit, {"id": rival.id, "pos": rival.position}, TOMB)
	for i in 28:
		sim.step()
	check(sim.zones.size() == 1 and rival.has_status("slow"), "real Sand Tomb contact leaves one slowing sand patch")
	var zone_position: Vector2 = sim.zones[0].position if not sim.zones.is_empty() else rival.position
	unit.position = Vector2(220, 455)
	var tomb_cd: float = unit.move_cooldowns[TOMB]
	sim.apply_hit(unit, rival, PULSE)
	check(is_equal_approx(unit.move_cooldowns[TOMB], tomb_cd - .85), "close Dark Pulse advances Sand Tomb")
	rival.position = Vector2(340, 420)
	for i in 26:
		sim.step()
	check(not rival.has_status("slow") and not sim.zones.is_empty() and sim.zones[0].position.is_equal_approx(zone_position), "stepping out of the fixed sand patch lets the slow wear off")

	var origin := Vector2(220, 455)
	var aim := Vector2(220, 240)
	freeze_position(unit, origin)
	rival.position = Vector2(220, 413)
	sim.drain_events()
	var card: Dictionary = sim.rules.find_signature_card("player", unit.id)
	check(not card.is_empty() and sim.play_card("player", str(card.get("card_id", "")), {"point": aim}), "the stored charge powers Stone Edge at final evolution")
	for i in 56:
		sim.step()
	var first := pulses(sim)
	check(first.size() == 1 and first[0].hit_ids.has(rival.id), "the first Stone Edge strikes the nearest marked point")

	var resumed = BattleSim.new(cfg, 24816, {}, match_spec)
	resumed.load_snapshot(sim.snapshot("player"))
	unit = resumed.get_active_unit("player")
	rival = resumed.get_active_unit("opponent")
	freeze_position(unit, Vector2(360, 440))
	freeze_position(rival, Vector2(295, 328))
	for i in 18:
		resumed.step()
	var second := pulses(resumed)
	check(second.size() == 1 and second[0].hit_ids.is_empty() and second[0].center.is_equal_approx(Vector2(220, 327.5)), "the middle mark stays on the original lane and a sidestep avoids it")
	rival.position = Vector2(220, 242.5)
	for i in 18:
		resumed.step()
	var third := pulses(resumed)
	check(third.size() == 1 and third[0].hit_ids.has(rival.id), "Stone Edge finishes at its farthest point")
	resumed.swap_in("player", ally.id, false)
	resumed.summon_partner("player", unit.id, 5.0)
	check(resumed.terrain == "sand" and is_equal_approx(resumed.terrain_time_left, 3.6) and resumed.get_active_unit("player").has_status("partner_guard"), "Sandstorm changes the terrain and protects the active ally")

	if failures == 0:
		print("PASS test_johto_larvitar")
	quit(failures)


func freeze_position(unit, point: Vector2) -> void:
	unit.position = point
	unit.state = "idle"
	unit.speed = 0
	unit.action_cooldown = 120.0


func pulses(sim) -> Array:
	var found := []
	for event in sim.drain_events():
		if event.type == "ultimate_pulse" and event.move_id == EDGE:
			found.append(event)
	return found
