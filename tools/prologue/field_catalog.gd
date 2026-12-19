extends SceneTree
# Export the same localized, per-stage loadout the referee actually uses.
const Factory = preload("res://server/battle_sim_factory.gd")
const Text = preload("res://scripts/ui/battle_text.gd")
const Loc = preload("res://scripts/i18n/loc.gd")

func _initialize():
	Loc.set_locale("zh_CN")
	var cfg = Factory._get_config()
	var out := {}
	for family in cfg.section("creatures"):
		var creature = cfg.creature(family)
		var unit = preload("res://scripts/battle/battle_unit.gd").new()
		unit.setup("player_0","player",0,family,creature,{})
		for stage in range(1,unit.max_evolution_stage+1):
			unit.apply_stage(creature,stage)
			var moves := []
			for id in unit.move_ids:
				moves.append(Text.resolve(Text.move_ref(id,cfg.data)))
			var ult := Text.resolve(Text.move_ref(unit.signature_move_id,cfg.data)) if unit.is_final_stage() else ""
			var entry: Dictionary = unit.stage_entry(creature, stage)
			var raw := [unit.base_max_hp * float(entry.get("hp_mult", 1.0)),
				unit.base_attack * float(entry.get("attack_mult", 1.0)),
				unit.base_defense * float(entry.get("defense_mult", 1.0))]
			out[unit.form_id] = [unit.type,moves,ult,unit.max_hp,unit.attack,unit.defense,unit.secondary_type,raw]
	var path := "res://tools/prologue/field_catalog.json"
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(out,"",true)+"\n")
	file.close()
	print("Field forms: ",out.size())
	quit()
