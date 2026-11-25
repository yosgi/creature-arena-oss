extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const VOLT := "johto_raikou_volt_switch"
const RUSH := "johto_raikou_extreme_speed"
const THUNDER := "johto_raikou_thunder"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("raikou") == "legendary" and not content.starter_families.has("raikou"), "Raikou uses the legendary unlock pool")
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["raikou", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 24317, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var cat = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	rival.speed = 0
	rival.max_hp = 5000
	rival.hp = 5000
	cat.position = Vector2(220, 480)
	rival.position = Vector2(220, 400)
	check(cat.is_final_stage() and cat.type == "electric" and cat.move_ids == [VOLT, RUSH], "Raikou's independent Electric form uses the authored kit")
	rival.secondary_type = "ground"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(cat, rival, VOLT) == 0 and cat.identity_state.motion.is_empty(), "Protect stops Volt Switch without triggering a retreat")
	sim.remove_status(rival, "protect", "test")
	check(sim.apply_hit(cat, rival, RUSH) > 0, "Extreme Speed is a non-electric contact option")
	rival.secondary_type = ""
	sim.apply_hit(cat, rival, VOLT)
	check(not cat.identity_state.motion.is_empty(), "a nearby damaging Volt Switch triggers a retreat")
	cat.move_cooldowns[RUSH] = 2.0
	sim.identity.on_windup(sim, rival, "canon_helping_hand")
	check(is_equal_approx(cat.move_cooldowns[RUSH], 2.0), "harmless nearby casts do not trigger Pressure")
	sim.identity.on_windup(sim, rival, rival.move_ids[1])
	sim.identity.on_windup(sim, rival, rival.move_ids[1])
	check(is_equal_approx(cat.move_cooldowns[RUSH], 1.05), "a nearby heavy windup advances Extreme Speed once")

	cat.identity_state["motion"] = {}
	cat.position = Vector2(220, 480)
	cat.speed = 0
	rival.position = Vector2(220, 441)
	rival.secondary_type = "ground"
	var hp: int = rival.hp
	sim.start_signature(cat, THUNDER, Vector2(220, 280))
	for i in 40:
		sim.step()
	check(rival.hp == hp and not sim.ultimate_effects.is_empty() and int(sim.ultimate_effects[0].pulse) == 0, "the lane has no upfront damage")
	for i in 18:
		sim.step()
	check(rival.hp < hp, "the central lightning strike chips a Ground target")
	var centers: Array[Vector2] = []
	collect_strikes(sim, centers)
	var mirror = BattleSim.new(cfg, 24317, {}, match_spec)
	mirror.load_snapshot(sim.snapshot("player"))
	rival = mirror.get_active_unit("opponent")
	rival.secondary_type = ""
	rival.speed = 0
	rival.position = Vector2(220, 363)
	for i in 18:
		mirror.step()
	check(rival.hp < hp, "the second circle hits a vulnerable target")
	hp = rival.hp
	rival.position = Vector2(340, 285)
	for i in 22:
		mirror.step()
	check(rival.hp == hp, "sidestepping the final mark avoids its hit")
	collect_strikes(mirror, centers)
	check(centers.size() == 3 and centers[0].is_equal_approx(Vector2(220, 441))
		and centers[1].is_equal_approx(Vector2(220, 363)) and centers[2].is_equal_approx(Vector2(220, 285)), "all three strikes use their original positions through snapshot restoration")

	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", cat.id, 5.0)
	check(sim.terrain == "water" and is_equal_approx(sim.terrain_time_left, 3.8)
		and sim.get_active_unit("player").has_status("partner_haste"), "Rain Dance grants bounded water terrain and allied action speed")
	if failures == 0:
		print("PASS test_johto_raikou")
	quit(failures)


func collect_strikes(sim, centers: Array[Vector2]) -> void:
	for event in sim.drain_events():
		if event.type == "ultimate_pulse" and event.get("move_id") == THUNDER:
			centers.append(event.center)
