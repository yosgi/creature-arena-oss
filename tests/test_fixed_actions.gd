extends SceneTree

const BattleSim := preload("res://scripts/battle/battle_sim.gd")

func _initialize() -> void:
	var sim = BattleSim.new()
	sim.set_tactics_enabled("opponent", false)
	for side in sim.sides:
		var hand: Array = sim.get_hand(side)
		for i in 4:
			assert(String(hand[i]["kind"]) == ["swap", "shield", "partner", "evolve"][i])
		assert(float(sim.get_side_state(side)["draw_progress"]) == 0.0)
	var shield_id := "player_shield"
	var before := sim.get_hand("player").size()
	assert(sim.play_card("player", shield_id, {}))
	assert(sim.get_hand("player").size() == before)
	assert(not sim.rules.find_card("player", shield_id).is_empty())
	for i in 300:
		sim.step()
	assert(float(sim.get_side_state("player")["draw_progress"]) == 0.0)
	print("PASS fixed actions and no draw")
	quit()
