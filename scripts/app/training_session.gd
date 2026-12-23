extends "res://scripts/app/solo_session.gd"

# Free training: a local 1v1 battle between two chosen creatures at any stage. The opponent moves, fights or stands still.
# Changing a creature or the opponent's behaviour restarts the battle.

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

var content = null
var chosen: Dictionary = {"player": "charizard", "opponent": "blastoise"}
var opponent_mode := BattleSim.TrainingOpponent.MOVE_ONLY


func _init(base_config, index = null) -> void:
	super(base_config.for_adventure(true))
	content = index if index != null else ContentIndex.load_default()


func is_training() -> bool:
	return true


func match_spec() -> Dictionary:
	var seats: Array = []
	for side in chosen:
		var form: String = chosen[side]
		seats.append({"side": side, "roster": [content.family_of(form)], "start_stage": content.form_stage(form)})
	return {"mode": "1v1", "seats": seats}


func _make_sim(rng_seed: int, match_config):
	var battle = super._make_sim(rng_seed, match_config)
	battle.training_mode = true
	battle.training_opponent = opponent_mode
	battle.set_tactics("opponent", false)
	return battle


func can_select_form(form_id: String) -> bool:
	var creature: Dictionary = config.creature(content.family_of(form_id))
	var stage: int = content.form_stage(form_id)
	return not creature.is_empty() and stage > 0 and BattleUnit.stage_entry(creature, stage).get("form_id") == form_id


func set_fighter(side: String, form_id: String) -> bool:
	if not chosen.has(side) or not can_select_form(form_id):
		return false
	if chosen[side] != form_id:
		chosen[side] = form_id
		rematch()
	return true


func set_opponent_mode(mode: BattleSim.TrainingOpponent) -> void:
	if opponent_mode != mode:
		opponent_mode = mode
		rematch()


func cycle_opponent_mode() -> void:
	match opponent_mode:
		BattleSim.TrainingOpponent.MOVE_ONLY:
			set_opponent_mode(BattleSim.TrainingOpponent.FIGHT)
		BattleSim.TrainingOpponent.FIGHT:
			set_opponent_mode(BattleSim.TrainingOpponent.STATIONARY)
		BattleSim.TrainingOpponent.STATIONARY:
			set_opponent_mode(BattleSim.TrainingOpponent.MOVE_ONLY)


func can_cast_ultimate() -> bool:
	var unit = sim.get_active_unit("player") if sim != null else null
	return unit != null and unit.is_targetable() and not sim.is_incapacitated(unit) \
		and unit.state != "channeling" and not sim.is_held_by_toss(unit.id) and not unit.signature_move_id.is_empty()


func cast_ultimate() -> void:
	if not can_cast_ultimate():
		return
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	if target != null:
		sim.start_signature(unit, unit.signature_move_id, target.position)
		_collect()
