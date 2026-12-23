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
		for uid in sim.teams[side]:
			var unit = sim.units[String(uid)]
			assert(sim.rules.find_signature_card(side, String(uid)).is_empty() != unit.is_final_stage())
	var shield_id := "player_shield"
	var before := sim.get_hand("player").size()
	assert(sim.play_card("player", shield_id, {}))
	assert(sim.get_hand("player").size() == before)
	assert(not sim.rules.find_card("player", shield_id).is_empty())
	var active = sim.get_active_unit("player")
	active.signature_charge = 1.0
	assert(sim.rules.find_signature_card("player", active.id).is_empty())
	while not active.is_final_stage():
		assert(sim.rules.find_signature_card("player", active.id).is_empty())
		sim.evolve_unit(active)
	var sig_id: String = String(sim.rules.find_signature_card("player", active.id)["card_id"])
	assert(not sig_id.is_empty())
	for i in 40:
		sim.step()
	assert(sim.play_card("player", sig_id, {"point": Vector2(240, 288)}))
	assert(not sim.rules.find_signature_card("player", active.id).is_empty())
	assert(active.signature_charge == 0.0)
	for i in 300:
		sim.step()
	assert(float(sim.get_side_state("player")["draw_progress"]) == 0.0)
	print("PASS fixed actions and no draw")
	quit()
