extends SceneTree
# Exports the merged moves of every form (kind, power, range, status) for offline analysis.
#   godot --headless --path . -s res://tools/ai_audit/dump_kits.gd -- <out.json>
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_path: String = args[0] if args.size() > 0 else "user://kits.json"
	var cfg = BattleConfig.load_default()
	var out := {"creatures": {}, "moves": cfg.data["moves"], "statuses": cfg.data["statuses"], "move_styles": cfg.data["move_styles"]}
	for fid in (cfg.data["creatures"] as Dictionary).keys():
		var cr: Dictionary = cfg.creature(fid)
		var rows := []
		for st in range(1, BattleUnit.max_stage_of(cr) + 1):
			var u = BattleUnit.new()
			u.setup("x", "player", 0, fid, cr)
			u.apply_stage(cr, st)
			rows.append({"stage": st, "form": u.form_id, "role": u.role, "move_style": u.move_style, "moves": Array(u.move_ids),
				"partner_skill": u.partner_skill_id, "signature": u.signature_move_id, "speed": u.speed,
				"preferred_range": u.preferred_range, "radius": u.radius, "type": u.type})
		out["creatures"][fid] = rows
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()
