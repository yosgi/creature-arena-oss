extends SceneTree
## Writes the localized effect text shown when the player selects a move.

const Config := preload("res://scripts/battle/battle_config.gd")
const Content := preload("res://scripts/progress/content_index.gd")
const Unit := preload("res://scripts/battle/battle_unit.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const Details := preload("res://tools/move_gallery/details.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var training_preview := not args.is_empty() and args[0] == "--training-preview"
	var output := "res://tools/cloudflare/move-gallery/effects.json"
	if training_preview:
		if args.size() < 3 or not args[1].is_absolute_path():
			push_error("Pass an absolute output file and final forms after --training-preview")
			quit(1)
			return
		output = args[1]
	var config = Config.load_default().for_adventure(training_preview)
	var content = Content.load_default()
	var catalog := {}
	var families: Array = content.adventure_roster
	if training_preview:
		families = []
		for id in args.slice(2):
			var family: String = content.family_of(id)
			if family.is_empty() or content.forms_of_family(family).back() != id:
				push_error("Unknown final form for training preview: " + id)
				quit(1)
				return
			families.append(family)
	for family in families:
		var creature: Dictionary = config.creature(family)
		var unit := Unit.new()
		unit.setup("preview", "player", 0, family, creature)
		unit.apply_stage(creature, Unit.max_stage_of(creature))
		var descriptions := {}
		var signature_effect := Details.signature_effect(config, family, unit.evolution_stage)
		for move_id in Array(unit.move_ids) + [unit.signature_move_id]:
			var move: Dictionary = config.move(move_id)
			var profile: Dictionary = config.attack_pattern(unit.form_id, move_id)
			var effect := signature_effect if move_id == unit.signature_move_id else {}
			descriptions[move_id] = {
				"name": _describe(move_id, move, profile, false),
				"english": _describe(move_id, move, profile, true),
				"details": {
					"name": Details.build(config, unit, move_id, move, profile, effect, false),
					"english": Details.build(config, unit, move_id, move, profile, effect, true),
				},
			}
		catalog[unit.form_id] = descriptions
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(catalog, "  ") + "\n")
	quit()


func _describe(move_id: String, move: Dictionary, profile: Dictionary, english: bool) -> String:
	Loc.set_locale("en" if english else "zh_CN")
	var locale_key := "move." + move_id + ".adventure_desc"
	if Loc.has_key(locale_key):
		return Loc.t(locale_key)
	var base_id := Loc.base_move_id(move_id)
	var key := "move.%s.desc" % move_id
	if move_id != base_id and Loc.has_key(key):
		return Loc.t(key)
	key = "move.%s.desc" % base_id
	var text := Loc.t(key) if Loc.has_key(key) else ""
	if move_id.begins_with("hoenn_") or move_id.begins_with("adventure_hoenn_"):
		return text
	if profile.has("lob_spacing"):
		return "Lobs three rocks that land in separately marked areas. Extra hits on the same target deal less damage." if english else "抛出三块岩石，各自在标记区落地。落点重叠时，同一目标受到的后续伤害递减。"
	if profile.get("kind") == "ward" and move_id == "canon_life_dew":
		return "Restores HP and grants a brief ward." if english else "回复生命值，并给予短暂减伤护盾。"
	if move_id == "canon_aqua_ring@vaporeon":
		return "Restores HP immediately and adds regeneration." if english else "回复生命值，并附加持续回复。"
	var hits := int(profile.get("count", 1))
	match String(profile.get("kind", "")):
		"fan":
			if move_id == "adventure_rolling_boulder":
				return text
			return ("Fires %d shots in a fan. Extra hits on the same target deal progressively less damage." if english else "扇形打出 %d 发。同一轮里打中同一目标的后续弹道伤害递减。") % hits
		"stagger":
			return ("Fires %d staggered shots. Extra hits on the same target deal less damage." if english else "错开节拍发射 %d 发。同一轮后续命中同一目标时伤害递减。") % hits
		"fork":
			return "Splits mid-flight. Extra hits on the same target deal less damage." if english else "弹道半途分叉。同一轮后续命中同一目标时伤害递减。"
		"combo":
			if move_id == "adventure_alternating_jabs":
				return text
			return ("Strikes %d times. Each beat checks whether the target is still in reach." if english else "连续攻击 %d 次，每一击单独判定，对手可以走出下一击的范围。") % hits
		"beam":
			return "Fires a short beam along the marked line. Can clash with another beam." if english else "沿预警线发射短光束，可以和其他光束对波。"
		"homing":
			return "Fires a projectile that turns toward the target in flight." if english else "发射会在飞行途中转向追踪的弹道。"
		"ricochet":
			return "Fires a projectile that bounces off the arena edge." if english else "弹道碰到场边后折返。"
		"return":
			return "Fires a projectile that arcs back toward its launch point." if english else "弹道飞出后转弯，返回发射点。"
		"breath":
			return "Sweeps a sustained breath attack that hits enemies in its path repeatedly." if english else "持续扫射吐息，范围内的敌人会受到多次伤害。"
	if move.has("beam_style") and float(move.get("beam_turn_deg", 0.0)) > 0.0:
		return "Sweeps a beam toward a moving target at a limited turn rate." if english else "持续扫射，光束以有限速度转向追踪移动中的对手。"
	return text if not text.is_empty() else ("Deals damage when it connects." if english else "命中时造成伤害。")
