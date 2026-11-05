extends RefCounted

const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

# Some engine tests intentionally use a two-form progression and Pikachu's
# actual kit. Give that fixture the selected form as its opening stage.
static func begin_at_form(config, family: String, first_form: String) -> void:
	var creature: Dictionary = config.creature(family)
	var evolution: Dictionary = creature["evolution"]
	var stages: Array = evolution["stages"]
	var first := 0
	for row in stages:
		if str(row.get("form_id", "")) == first_form:
			first = int(row["stage"])
			break
	assert(first > 0, "fixture form not found")
	if first == 1:
		return
	var unit := BattleUnit.new()
	unit.setup("fixture", "player", 0, family, creature)
	unit.apply_stage(creature, first)
	var moves := unit.move_ids.duplicate()
	var signature := unit.signature_move_id
	var partner := unit.partner_skill_id
	var remaining: Array = []
	for stage in range(first, int(evolution["max_stage"]) + 1):
		unit.apply_stage(creature, stage)
		var row := BattleUnit.stage_entry(creature, stage).duplicate(true)
		row["stage"] = stage - first + 1
		row["signature"] = unit.signature_move_id
		row["partner_skill"] = unit.partner_skill_id
		var overrides := {}
		for i in moves.size():
			overrides[moves[i]] = unit.move_ids[i]
		row["move_overrides"] = overrides
		remaining.append(row)
	evolution["stages"] = remaining
	evolution["max_stage"] = remaining.size()
	creature["moves"] = moves
	creature["signature"] = signature
	creature["partner_skill"] = partner
