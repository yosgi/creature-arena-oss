extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ROLL := "johto_miltank_rollout"
const MILK := "johto_miltank_milk_drink"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func duel(cfg):
	var sim = BattleSim.new(cfg, 24111, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["miltank", "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "squirtle", "charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var rival = sim.get_active_unit("opponent")
	rival.max_hp = 5000
	rival.hp = 5000
	return sim


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = duel(cfg)
	var tank = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(tank.is_final_stage() and tank.type == "normal" and tank.move_ids.size() == 2, "Miltank is a standalone Normal form with two ordinary moves")
	tank.move_cooldowns[MILK] = 5.0
	sim.apply_hit(tank, rival, tank.move_ids[0])
	check(is_equal_approx(tank.move_cooldowns[MILK], 5.0), "healthy Miltank does not accelerate healing")
	tank.hp = tank.max_hp / 2
	sim.apply_hit(tank, rival, tank.move_ids[0])
	check(tank.has_status("partner_guard") and is_equal_approx(tank.move_cooldowns[MILK], 3.65), "a low-health hit opens the short recovery window")
	var before: int = tank.hp
	tank.current_move_id = MILK
	sim.resolve_attack(tank)
	check(tank.hp - before == roundi(tank.max_hp * .085), "Milk Drink heals a bounded percentage of the caster's HP")

	tank.position = Vector2(220, 448)
	rival.position = Vector2(260, 341)
	sim.apply_status(rival, "crit_guard", 8.0, rival.id)
	var preview: Dictionary = sim.start_signature(tank, ROLL, Vector2(220, 276))
	check(preview.shape == "line" and is_equal_approx(preview.length, 172.0), "Rollout warns the full lane")
	before = rival.hp
	for i in 42:
		sim.step()
	check(rival.hp == before, "the rollout windup deals no damage")
	var resumed = duel(cfg)
	resumed.load_snapshot(sim.snapshot("player"))
	var centers: Array[Vector2] = []
	for i in 75:
		resumed.step()
		for event in resumed.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == ROLL:
				centers.append(event.center)
	check(centers.size() == 4 and centers[0].y > centers[1].y and centers[1].y > centers[2].y
		and centers[2].y > centers[3].y and is_equal_approx(centers[3].y, 276.0), "four distinct pulses advance to the warned endpoint after snapshot restore")
	check(resumed.get_active_unit("opponent").hp < before, "the actual roll hits enemies on the path")
	var scales: Array = cfg.move(ROLL).get("pulse_damage_scales")
	check(scales.size() == 4 and scales[0] < scales[1] and scales[1] < scales[2] and scales[2] < scales[3], "Rollout scales each successive hit")
	var sidestepped = duel(cfg)
	var roller = sidestepped.get_active_unit("player")
	var dodger = sidestepped.get_active_unit("opponent")
	roller.position = Vector2(220, 448)
	dodger.position = Vector2(350, 341)
	sidestepped.start_signature(roller, ROLL, Vector2(220, 276))
	for i in 112:
		sidestepped.step()
	check(dodger.hp == dodger.max_hp, "a sidestep clears the entire Rollout lane")

	tank.position = Vector2(220, 448)
	rival.position = Vector2(350, 341)
	sim.apply_status(tank, "stun", 1.0, rival.id)
	sim.step()
	check(sim.ultimate_effects.is_empty(), "hard control stops an active Rollout")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.apply_status(ally, "burn", 3.0, rival.id)
	sim.apply_status(ally, "poisoned", 3.0, rival.id)
	sim.apply_status(ally, "slow", 3.0, rival.id)
	sim.apply_status(rival, "poisoned", 3.0, ally.id)
	sim.summon_partner("player", tank.id, 5.0)
	check(not ally.has_status("burn") and not ally.has_status("poisoned") and ally.has_status("crit_guard"), "Heal Bell removes both damage-over-time ailments and grants critical protection")
	check(ally.has_status("slow") and rival.has_status("poisoned"), "Heal Bell leaves the ally's slow and opposing statuses in place")
	if failures == 0:
		print("PASS test_johto_miltank")
	quit(failures)
