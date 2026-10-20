extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_100.json"))
	_check(catalog is Dictionary, "catalog parses")
	if not catalog is Dictionary:
		quit(1)
		return
	var forms: Array = catalog.get("forms", [])
	var config = BattleConfig.load_default()
	var creatures: Dictionary = config.section("creatures")
	_check(forms.size() == 100, "100 numbered forms")
	_check(creatures.size() == 44, "44 in-range evolution families")
	var sprites := SpriteLibrary.new()
	var seen: Dictionary = {}
	for form in forms:
		var f: Dictionary = form
		var dex: int = int(f.get("dex", 0))
		var fid: String = str(f.get("id", ""))
		var family: String = str(f.get("family_id", ""))
		var stage: int = int(f.get("stage", 0))
		_check(dex >= 1 and dex <= 100 and not seen.has(dex), "unique dex %d" % dex)
		seen[dex] = true
		_check(str(f.get("name_en", "")) != "" and str(f.get("name_zh", "")) != "", "names %s" % fid)
		var sprite_dir: String = str(f.get("sprite_dir", ""))
		var set = sprites.get_sprite_set(sprite_dir, Color.WHITE)
		_check(not set.is_placeholder, "%s real sprite" % fid)
		for action: String in SpriteLibrary.ANIM_NAMES:
			var anim = set.get_anim(action)
			_check(anim != null and anim.frame_count > 0, "%s %s" % [fid, action])
		var creature: Dictionary = config.creature(family)
		_check(not creature.is_empty(), "%s family config" % fid)
		var stage_info: Dictionary = BattleUnit.stage_entry(creature, stage)
		_check(not stage_info.is_empty(), "%s stage config" % fid)
		if stage > 1:
			_check(str(stage_info.get("sprite_dir", "")) == sprite_dir, "%s stage sprite" % fid)
	for family: String in creatures:
		var unit := BattleUnit.new()
		var creature: Dictionary = config.creature(family)
		unit.setup("test_0", "player", 0, family, creature)
		_check(unit.move_ids.size() == 2, "%s two normal moves" % family)
		for stage in range(1, unit.max_evolution_stage + 1):
			unit.apply_stage(creature, stage)
			var stage_role: String = str(BattleUnit.stage_entry(creature, stage).get("role", creature.get("role", "")))
			_check(unit.role == stage_role, "%s stage %d role" % [family, stage])
			_check(unit.preferred_range > 0.0, "%s stage %d preferred range" % [family, stage])
			_check(unit.move_ids[0] != unit.move_ids[1], "%s stage %d distinct skills" % [family, stage])
			for move_id: String in unit.move_ids:
				_check(not config.move(move_id).is_empty(), "%s stage %d move %s" % [family, stage, move_id])
			_check(not config.move(unit.signature_move_id).is_empty(), "%s stage %d signature" % [family, stage])
			_check(not config.move(unit.partner_skill_id).is_empty(), "%s stage %d partner skill" % [family, stage])
	var weedle := BattleUnit.new()
	weedle.setup("weedle_test", "player", 0, "weedle", config.creature("weedle"))
	_check(weedle.role == "melee", "Weedle enters as melee")
	weedle.apply_stage(config.creature("weedle"), 2)
	_check(weedle.role == "tank" and weedle.move_ids.has("roster_harden"), "Kakuna becomes defensive tank")
	weedle.apply_stage(config.creature("weedle"), 3)
	_check(weedle.role == "melee" and not weedle.move_ids.has("roster_harden"), "Beedrill becomes melee attacker")
	# 单人进度：每条进化线都有解锁来源（起始或某关首通），每个形态都进图鉴且阶段 1 形态 id 即进化线 id
	var idx = ContentIndex.load_default()
	_check(idx.validate().is_empty(), "npc stages validate: %s" % [idx.validate()])
	_check(idx.form_role("weedle") == "melee" and idx.form_role("kakuna") == "tank" and idx.form_role("beedrill") == "melee", "dex shows each Weedle stage role")
	_check(idx.forms.size() == 100 and idx.families.size() == creatures.size(), "content index matches roster (%d forms, %d families)" % [idx.forms.size(), idx.families.size()])
	for family: String in creatures:
		_check(idx.starter_families.has(family) or idx.reward_source.has(family), "%s unlockable through NPC stages" % family)
		_check(idx.stage1_form(family) == family, "%s stage-1 form id equals family id" % family)
	# 通用属性招式不能再是同一组数值和一张贴图的换色版。
	var signatures := {}
	for element: String in ["normal", "fire", "water", "grass", "electric", "bug", "poison", "ground", "rock", "psychic", "ghost", "fairy", "fighting"]:
		var bolt: Dictionary = config.move("roster_%s_bolt" % element)
		var ult: Dictionary = config.move("roster_%s_ultimate" % element)
		var profile := "%s/%s/%s/%s/%s/%s" % [bolt.get("projectile_speed"), bolt.get("range"), bolt.get("cooldown"), ult.get("shape"), ult.get("radius", ult.get("width")), bolt.get("status", "")]
		_check(not signatures.has(profile), "%s has distinct battle profile" % element)
		signatures[profile] = true
		_check(str(bolt.get("vfx", "")) != "" and str(ult.get("vfx", "")) != "", "%s has visual assets" % element)
		var status: String = str(bolt.get("status", ""))
		_check(status == "" or not config.status_def(status).is_empty(), "%s hit status defined" % element)
	if failures.is_empty():
		print("test_roster_100: OK (%d checks)" % checks)
		quit(0)
	else:
		for failure: String in failures:
			printerr("FAIL: " + failure)
		print("test_roster_100: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
