extends SceneTree

const Catalog := preload("res://scripts/battle/roster_catalog.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	var authored := Catalog.extend_section({}, "loadouts")
	var vfx := VfxLibrary.new()
	var move_pairs := {}
	var identities := {}
	var support_families := {}
	check(cfg.merge_issues.is_empty() and idx.validate().is_empty(), "shared runtime catalog validates")
	var next := 152
	for form in idx.forms:
		var dex := int(form.dex)
		if dex < 152:
			continue
		if dex > 251:
			break
		var id := str(form.id)
		var family := str(form.family_id)
		check(dex == next, "%s is next in National Dex order (%d)" % [id, next])
		next += 1
		check(idx.form_for(family, int(form.stage)) == id, "%s has a unique stage in its family" % id)
		var unit := BattleUnit.new()
		var creature: Dictionary = cfg.creature(family)
		unit.setup("audit", "player", 0, family, creature)
		unit.apply_stage(creature, int(form.stage))
		check(unit.form_id == id and unit.max_evolution_stage == int(form.max_stage), "%s resolves to the right battle form" % id)
		check(unit.move_ids.size() == 2 and unit.move_ids[0] != unit.move_ids[1], "%s has two distinct ordinary slots" % id)
		var loadout: Dictionary = authored.get(id, {})
		var source: Dictionary = loadout.get("source", {})
		check(str(source.get("api", "")).begins_with("https://") and not source.get("methods", {}).is_empty(), "%s records a learnset source" % id)
		var runtime_moves := []
		for move_id in unit.move_ids:
			runtime_moves.append(cfg.base_move_id(move_id))
		check(runtime_moves == loadout.get("moves", []), "%s uses its two sourced moves" % id)
		var pair := JSON.stringify(runtime_moves)
		check(not move_pairs.has(pair), "%s has a distinct ordinary move pair" % id)
		move_pairs[pair] = id
		check(cfg.base_move_id(unit.partner_skill_id) == loadout.get("partner_skill", ""), "%s uses its sourced partner move" % id)
		if unit.is_final_stage():
			check(cfg.base_move_id(unit.signature_move_id) == loadout.get("signature", ""), "%s uses its sourced final signature" % id)
		check(not IdentityData.form(id).is_empty() and unit.identity_key != "", "%s has a battle identity" % id)
		var identity := "%s:%s" % [family, unit.identity_key]
		check(not identities.has(identity), "%s has a distinct battle identity within its family" % id)
		identities[identity] = id
		var support: Dictionary = cfg.partner_profile(id)
		var effects: Array = support.get("effects", [])
		check(not effects.is_empty(), "%s has a working support profile" % id)
		var recipe := JSON.stringify(effects)
		check(support_families.get(recipe, family) == family, "%s does not duplicate an unrelated family's support effects" % id)
		support_families[recipe] = family
		check(UltimatePatterns.PATTERNS.has(str(cfg.move(unit.signature_move_id).get("ultimate_pattern", ""))), "%s has a mapped signature" % id)
		var sprites := SpriteLibrary.new()
		var sprite = sprites.get_sprite_set(str(form.sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder, "%s uses a real sprite" % id)
		check(FileAccess.file_exists(str(form.sprite_dir) + "/credits.txt"), "%s retains attribution" % id)
		for action in SpriteLibrary.ANIM_NAMES:
			var animation = sprite.get_anim(action)
			check(animation != null and animation.frame_count > 0, "%s has %s frames" % [id, action])
		for locale in ["en", "zh_CN"]:
			Loc.set_locale(locale)
			check(Loc.has_key("pokemon.%s.stage%d" % [family, int(form.stage)]), "%s has a %s name" % [id, locale])
			for mid in unit.move_ids + [unit.signature_move_id, unit.partner_skill_id]:
				var move: Dictionary = cfg.move(mid)
				check(not move.is_empty() and vfx.resolve_id(mid, move) != "", "%s move %s has config and effects" % [id, mid])
				if mid.begins_with("johto_"):
					check(Loc.has_key("move." + mid + ".desc"), "%s has %s text" % [mid, locale])
	check(next == 252, "every Johto form through #251 is present")
	if failures == 0:
		print("PASS Johto roster audit: %d forms, through #%d" % [next - 152, next - 1])
	quit(0 if failures == 0 else 1)
