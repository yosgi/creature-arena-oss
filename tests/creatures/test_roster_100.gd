extends SceneTree

const IdentityData := preload("res://scripts/battle/identity_data.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_151.json"))
	_check(catalog is Dictionary, "catalog parses")
	if not catalog is Dictionary:
		quit(1)
		return
	var forms: Array = catalog.get("forms", [])
	var first100: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_100.json"))
	var config = BattleConfig.load_default()
	var creatures: Dictionary = config.section("creatures")
	var idx = ContentIndex.load_default()
	_check(forms.size() == 151, "151 numbered forms")
	_check(catalog.forms.filter(func(f): return f.stage == 1).size() == 81, "81 playable families")
	var sprites := SpriteLibrary.new()
	var seen: Dictionary = {}
	for form in forms:
		var f: Dictionary = form
		var dex: int = int(f.get("dex", 0))
		var fid: String = str(f.get("id", ""))
		var family: String = str(f.get("family_id", ""))
		var stage: int = idx.form_stage(fid)
		_check(dex >= 1 and dex <= 151 and not seen.has(dex), "unique dex %d" % dex)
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
			_check(str(stage_info.get("sprite_dir", creature.get("sprite_dir", ""))) == sprite_dir, "%s stage sprite" % fid)
	var initial_sizes := {}
	var initial_speeds := {}
	for family: String in creatures:
		var unit := BattleUnit.new()
		var creature: Dictionary = config.creature(family)
		unit.setup("test_0", "player", 0, family, creature)
		initial_sizes[str(unit.visual_scale)] = true
		initial_speeds[str(unit.speed)] = true
		_check(unit.visual_scale > 0.0 and unit.radius > 0.0 and unit.speed > 0.0, "%s initial body and speed" % family)
		_check(unit.move_ids.size() == 2, "%s two normal moves" % family)
		for stage in range(1, unit.max_evolution_stage + 1):
			unit.apply_stage(creature, stage)
			# v7：个性层的 move_speed_mult 乘进速度（stat_mult.speed 已乘进阶段 speed_mult）
			var se: Dictionary = BattleUnit.stage_entry(creature, stage)
			_check(is_equal_approx(unit.speed, float(creature["speed"]) * float(se.get("speed_mult", 1.0)) * float(se.get("move_speed_mult", 1.0))), "%s stage %d speed" % [family, stage])
			var radius_mult := float(se.get("radius_mult", unit.visual_scale / float(creature["visual_scale"])))
			_check(is_equal_approx(unit.radius, float(creature["radius"]) * radius_mult), "%s stage %d collision size" % [family, stage])
			# v7：共享移动画像 = 阶段 move_style（个性层按姿态写入，配招不匹配时回退旧职业），缺省旧职业；u.role 是五定位
			var stage_role: String = str(se.get("move_style", se.get("role", creature.get("role", ""))))
			_check(unit.move_style == stage_role, "%s stage %d role" % [family, stage])
			var route: Dictionary = idx.evolution_routes.get(family, {})
			var role_family := str(route.source) if not route.is_empty() and stage < int(route.stage) else family
			_check(unit.role == idx.family_role(role_family), "%s stage %d uses its route's UNITE role" % [family, stage])
			_check(unit.preferred_range > 0.0, "%s stage %d preferred range" % [family, stage])
			_check(unit.move_ids[0] != unit.move_ids[1], "%s stage %d distinct skills" % [family, stage])
			for move_id: String in unit.move_ids:
				_check(not config.move(move_id).is_empty(), "%s stage %d move %s" % [family, stage, move_id])
			_check(not config.move(unit.signature_move_id).is_empty(), "%s stage %d signature" % [family, stage])
			_check(not config.move(unit.partner_skill_id).is_empty(), "%s stage %d partner skill" % [family, stage])
	_check(initial_sizes.size() >= 20 and initial_speeds.size() >= 25, "species have varied initial sizes and movement speeds")
	# 原作招式库合并后，蛹类的「变硬」为 canon_harden（未合并时回退到模板 roster_harden）
	var canon_merged: bool = not config.move("canon_tackle").is_empty()
	var harden_id: String = "canon_harden" if canon_merged else "roster_harden"
	var weedle := BattleUnit.new()
	weedle.setup("weedle_test", "player", 0, "weedle", config.creature("weedle"))
	_check(weedle.move_style == "melee", "Weedle enters as melee")
	weedle.apply_stage(config.creature("weedle"), 2)
	_check(weedle.move_style == "tank" and weedle.move_ids.has(harden_id), "Kakuna becomes defensive tank")
	weedle.apply_stage(config.creature("weedle"), 3)
	_check(weedle.move_style == "melee" and not weedle.move_ids.has(harden_id), "Beedrill becomes melee attacker")
	# 合法招式只有近战 / 变化的形态改为近战职业（绿毛虫、烈雀线），保证 AI 能贴身出手
	var caterpie := BattleUnit.new()
	caterpie.setup("caterpie_test", "player", 0, "caterpie", config.creature("caterpie"))
	_check(caterpie.move_style == "melee", "Caterpie enters as melee (only contact moves are legal)")
	var spearow := BattleUnit.new()
	spearow.setup("spearow_test", "player", 0, "spearow", config.creature("spearow"))
	_check(spearow.move_style == "melee", "Spearow is melee")
	spearow.apply_stage(config.creature("spearow"), 2)
	_check(spearow.move_style == "melee", "Fearow is melee")
	# 每条 roster 进化线：合并后各阶段配招等于 moves_canon.json 的 learnset，且每次进化都有变化
	if canon_merged:
		var canon_v: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
		var learnsets: Dictionary = (canon_v as Dictionary).get("learnsets", {}) if canon_v is Dictionary else {}
		for family: String in (catalog as Dictionary).get("creatures", {}):
			# New 101–151 families use battle templates until their canon move pass.
			if not (first100.get("creatures", {}) as Dictionary).has(family):
				continue
			_check(learnsets.has(family), "%s has canon learnset" % family)
			if not learnsets.has(family):
				continue
			var cu := BattleUnit.new()
			var cc: Dictionary = config.creature(family)
			cu.setup("canon_" + family, "player", 0, family, cc)
			var prev_sig := ""
			var original_count: int = forms.filter(func(f): return str(f.family_id) == family).size()
			var offset: int = idx.form_stage(family) - 1
			for stage in range(offset + 1, offset + original_count + 1):
				var entry: Dictionary = (learnsets[family] as Dictionary).get(str(stage - offset), {})
				if entry.is_empty():
					continue
				cu.apply_stage(cc, stage)
				var got: Array = []
				for mid: String in cu.move_ids:
					got.append(config.base_move_id(mid))
				# v7：战斗个性可按形态换成该形态可学的其他招式（可学性由 test_identity_data 校验），
				# 也可派生 <move>@<form> 调参变体；按基础招式比较，期望值优先取个性数据的覆盖。
				var ident: Dictionary = IdentityData.form_entry(family, stage)
				var want_moves: Array = ident.get("moves", entry.get("moves", []))
				var want_sig := str(ident.get("signature", entry.get("signature", "")))
				var want_partner := str(ident.get("partner_skill", entry.get("partner_skill", "")))
				_check(got == want_moves, "%s stage %d uses canon learnset / identity moves (%s vs %s)" % [family, stage, got, want_moves])
				_check(config.base_move_id(cu.signature_move_id) == want_sig and config.base_move_id(cu.partner_skill_id) == want_partner, "%s stage %d canon signature / partner" % [family, stage])
				# v7：进化的玩法变化可以来自配招，也可以来自战斗个性（identity_key / 姿态）
				var sig_now := "%s|%s|%s|%s|%s" % [",".join(got), cu.signature_move_id, cu.partner_skill_id, cu.identity_key, cu.stance]
				if not prev_sig.is_empty():
					_check(sig_now != prev_sig, "%s stage %d evolution changes loadout or identity" % [family, stage])
				prev_sig = sig_now
	else:
		print("test_roster_100: moves_canon.json 未合并，跳过原作配招检查")
	# 单人进度：每条进化线都有解锁来源（起始或某关首通），每条进化线均有可用的第一阶段
	_check(idx.validate().is_empty(), "npc stages validate: %s" % [idx.validate()])
	# v7：图鉴定位按进化线固定（UNITE 五定位），姿态随形态变化
	_check(idx.form_role("weedle") == "speedster" and idx.form_role("kakuna") == "speedster" and idx.form_role("beedrill") == "speedster", "dex shows the Weedle line role on every stage")
	_check(idx.form_stance("kakuna") != "" and idx.form_stance("kakuna") != idx.form_stance("beedrill"), "Kakuna stance differs from Beedrill (%s / %s)" % [idx.form_stance("kakuna"), idx.form_stance("beedrill")])
	_check(idx.forms.size() == preload("res://scripts/battle/roster_catalog.gd").load_default().forms.size() and idx.families.size() == config.data.creatures.size(), "content index matches roster (%d forms, %d families)" % [idx.forms.size(), idx.families.size()])
	for family: String in creatures:
		_check(idx.starter_families.has(family) or idx.reward_source.has(family), "%s unlockable through NPC stages" % family)
		var route: Dictionary = idx.evolution_routes.get(family, {})
		_check(idx.family_of(idx.stage1_form(family)) == str(route.get("source", family)), "%s opening form belongs to its source family" % family)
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
