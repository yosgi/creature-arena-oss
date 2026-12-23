extends SceneTree

# Real loadout regression: Pidgeotto must use Gust while circling and attack on its dive.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")


func _initialize() -> void:
	var config = BattleConfig.load_default()
	var match_data := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["pidgey"], "start_stage": 2},
		{"side": "opponent", "roster": ["pikachu"], "start_stage": 2},
	]}
	var sim = BattleSim.new(config, 42, {}, match_data)
	var bird = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	enemy.max_hp = 100000
	enemy.hp = enemy.max_hp
	enemy.speed = 0.0
	enemy.base_speed = 0.0
	enemy.action_cooldown = 100000.0
	var gusts := 0
	var dives := 0
	var hits := 0
	for i in 40 * sim.tick_rate:
		sim.step()
		for event in sim.drain_events():
			if str(event.get("unit_id", "")) == bird.id and str(event.get("type", "")) == "attack_started":
				# #61（1319b3d）给比比鸟的阵风加了 move_tuning，招式 id 变成派生的 canon_gust@pidgeotto
				if str(event.get("move_id", "")).begins_with("canon_gust"):
					gusts += 1
				elif str(event.get("move_id", "")).begins_with("canon_quick_attack"):
					dives += 1
			if str(event.get("source_id", "")) == bird.id and str(event.get("type", "")) == "damage":
				hits += 1
	if bird.form_id == "pidgeotto" and gusts >= 2 and dives >= 1 and hits >= 3:
		print("PASS test_pidgeotto_combat: Gust %d, Quick Attack %d, hits %d" % [gusts, dives, hits])
		quit(0)
	else:
		printerr("FAIL test_pidgeotto_combat: form %s, Gust %d, Quick Attack %d, hits %d" % [bird.form_id, gusts, dives, hits])
		quit(1)
