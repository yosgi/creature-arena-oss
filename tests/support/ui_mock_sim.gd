extends "res://tests/support/view_mock_sim.gd"

# Quiet variant of view_mock_sim.gd for HUD tests and demos: no auto battle, script, natural
# resources, barrels or partner AI, so nothing happens unless the test asks. Build states with
# give_card, grant_signature, set_pokeballs, summon_partner, evolve_unit and spawn_barrel.


func _init(rng_seed: int = 1, start_elapsed: float = 0.0, config_data: Dictionary = {}, p_match: Dictionary = {}) -> void:
	super(rng_seed, start_elapsed, config_data, p_match)
	auto_battle = false
	scripted = false
	natural_resources = false
	barrels_enabled = false
	partner_ai = false
	crit_enabled = false  # Criticals appear only through force_crit_next
	settle()


# The HUD must not query the hand and card targets more than once per frame
var call_counts := {"get_hand": 0, "card_targets": 0}


func get_hand(side: String) -> Array:
	call_counts["get_hand"] = int(call_counts["get_hand"]) + 1
	return super.get_hand(side)


func card_targets(side: String, card_id: String) -> Array:
	call_counts["card_targets"] = int(call_counts["card_targets"]) + 1
	return super.card_targets(side, card_id)
