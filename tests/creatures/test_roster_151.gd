extends SceneTree
# suite: needs-art

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var failures: Array[String] = []

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures.append(why)

func _initialize() -> void:
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_151.json"))
	var forms: Array = roster.get("forms", [])
	var cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	var sprites = SpriteLibrary.new()
	_check(forms.size() == 151, "151 forms")
	_check(idx.forms.filter(func(f): return int(f.dex) <= 151).size() == 151, "151 dex entries")
	var original_families := {}
	for form in forms:
		original_families[str(form["family_id"])] = true
	_check(original_families.size() == 81 and original_families.keys().all(func(f): return idx.has_family(f)), "81 original families remain playable")
	_check(idx.validate().is_empty(), "content and egg pools: %s" % [idx.validate()])
	_check(cfg.merge_issues.is_empty(), "battle merge: %s" % [cfg.merge_issues])
	var seen := {}
	for f in forms:
		var dex := int(f.get("dex", 0))
		var fid := String(f.get("id", ""))
		var family := String(f.get("family_id", ""))
		var stage: int = idx.form_stage(fid)
		_check(dex >= 1 and dex <= 151 and not seen.has(dex), "unique dex %s" % dex)
		seen[dex] = true
		_check(not cfg.creature(family).is_empty(), "%s family exists" % fid)
		_check(not idx.form(fid).is_empty(), "%s in dex" % fid)
		_check(String(f.get("name_en", "")) != "" and String(f.get("name_zh", "")) != "", "%s bilingual" % fid)
		var creature: Dictionary = cfg.creature(family)
		var entry: Dictionary = BattleUnit.stage_entry(creature, stage)
		_check(not entry.is_empty(), "%s evolution stage" % fid)
		if stage > 1:
			_check(String(entry.get("sprite_dir", creature.get("sprite_dir", ""))) == String(f.get("sprite_dir", "")), "%s evolution sprite" % fid)
		var ss = sprites.get_sprite_set(String(f.get("sprite_dir", "")), Color.WHITE)
		_check(not ss.is_placeholder, "%s sprite" % fid)
		for action in SpriteLibrary.ANIM_NAMES:
			var anim = ss.get_anim(action)
			_check(anim != null and anim.frame_count > 0, "%s %s" % [fid, action])
	for family in idx.families:
		var creature: Dictionary = cfg.creature(family)
		var unit = BattleUnit.new()
		unit.setup("test", "player", 0, family, creature)
		_check(idx.starter_families.has(family) or idx.reward_source.has(family), "%s can be obtained" % family)
		for stage in range(1, unit.max_evolution_stage + 1):
			unit.apply_stage(creature, stage)
			_check(unit.move_ids.size() == 2, "%s stage %d small skills" % [family, stage])
			for mid in unit.move_ids:
				_check(not cfg.move(mid).is_empty(), "%s move %s" % [family, mid])
			_check(not cfg.move(unit.signature_move_id).is_empty(), "%s signature" % family)
			_check(not cfg.move(unit.partner_skill_id).is_empty(), "%s partner" % family)
	if failures.is_empty():
		print("PASS test_roster_151: 151 forms, 81 families")
		quit(0)
	else:
		for why in failures:
			printerr("FAIL: " + why)
		quit(1)
