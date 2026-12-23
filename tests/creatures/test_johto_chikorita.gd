extends SceneTree

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const BU := preload("res://scripts/battle/battle_unit.gd")
const CI := preload("res://scripts/progress/content_index.gd")
const Catalog := preload("res://scripts/battle/roster_catalog.gd")
const Store := preload("res://scripts/progress/save_store.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Sprites := preload("res://scripts/view/sprite_library.gd")
const Vfx := preload("res://scripts/view/vfx_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Text := preload("res://scripts/ui/battle_text.gd")
var cfg
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	cfg = BC.load_default()
	check(cfg.merge_issues.is_empty(), "content merge is complete: %s" % [cfg.merge_issues])
	_test_catalog_and_assets()
	_test_saves()
	_test_leaf_care()
	_test_evolution_and_ultimate()
	_test_natural_combat()
	if failures.is_empty():
		print("PASS test_johto_chikorita: %d checks" % checks)
		quit(0)
	else:
		for why in failures: printerr("FAIL: ", why)
		quit(1)

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok: failures.append(why)

func _duel():
	var sim = BS.new(cfg, 15201, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["chikorita", "charmander", "squirtle"]},
		{"side": "opponent", "roster": ["squirtle", "bulbasaur", "charmander"]}]})
	for side in sim.sides: sim.set_tactics(side, false)
	return sim

func _test_catalog_and_assets() -> void:
	var idx = CI.load_default()
	check(idx.validate().is_empty(), "expanded collection and unlock sources validate")
	var coop := CoopCatalog.new()
	check(coop.load_default() and coop.families.has("chikorita"), "online co-op accepts the new starter line")
	var sprite_library := Sprites.new()
	for i in 3:
		var id: String = ["chikorita", "bayleef", "meganium"][i]
		var form: Dictionary = idx.form(id)
		check(int(form.get("dex", 0)) == 152 + i and int(form.get("stage", 0)) == i + 1, "%s has its actual dex and stage" % id)
		check(form.get("family_id") == "chikorita" and idx.form_role(id) == "supporter", "%s remains in the authored supporter line" % id)
		var sprite = sprite_library.get_sprite_set(str(form.get("sprite_dir", "")), Color.WHITE)
		check(not sprite.is_placeholder, "%s uses its own real sprite" % id)
		for action in Sprites.ANIM_NAMES:
			var animation = sprite.get_anim(action)
			check(animation != null and animation.frame_count > 0 and animation.frames.size() == (1 if action == "faint" else 8), "%s has the expected directions for %s" % [id, action])
		var unit = BU.new()
		unit.setup("probe", "player", 0, "chikorita", cfg.creature("chikorita"))
		unit.apply_stage(cfg.creature("chikorita"), i + 1)
		check(unit.move_ids.size() == 2 and not unit.identity_key.is_empty(), "%s has exactly two regular moves and an implemented identity" % id)
		check(not cfg.partner_profile(id).is_empty(), "%s has a working partner profile" % id)
		for locale in Loc.LOCALES:
			Loc.set_locale(locale)
			check(not idx.form_name(id).is_empty(), "%s has a %s name" % [id, locale])
			for mid in unit.move_ids + [unit.signature_move_id, unit.partner_skill_id]:
				check(Loc.has_key("move." + mid) and Loc.has_key("move." + mid + ".desc"), "%s move %s is explained in both languages" % [id, mid])
	var vfx := Vfx.new()
	var signature: Dictionary = cfg.move("johto_meganium_synthesis")
	check(vfx.resolve_id("johto_meganium_synthesis", signature) == "johto_bloom", "the custom ultimate VFX resolves without a generic fallback")
	check(not vfx.profile("johto_bloom").get("low", {}).is_empty(), "ultimate has a bounded low-effects presentation")
	check(signature.get("ultimate_pattern") == "healing", "ultimate mechanic is actually connected")

func _test_saves() -> void:
	var idx = CI.load_default()
	var old_idx = CI.from_dicts(Catalog.read_json(Catalog.BASE), Catalog.read_json(CI.EGG_POOLS_PATH))
	var mem = Backends.MemoryBackend.new()
	var old = Store.new(mem, old_idx, func(): return 1793840000, func(): return "15".repeat(16))
	check(old.load_save().get("ok", false), "legacy Gen 1 save creates successfully")
	old.transact(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = ["pikachu", "charmander", "squirtle"]
		doc["team"] = ["pikachu", "charmander", "squirtle"]
		return {})
	var upgraded = Store.new(mem, idx, func(): return 1793840001, func(): return "16".repeat(16))
	check(upgraded.load_save().get("ok", false), "old save loads into the expanded catalog")
	check(upgraded.data.unlocked.has("chikorita") and upgraded.data.unlocked.has("pikachu"), "new starter is granted without losing earned Pokémon")
	check(upgraded.data.team == ["pikachu", "charmander", "squirtle"], "starter grant preserves the existing team")
	var fresh = Store.new(Backends.MemoryBackend.new(), idx, func(): return 1793840002, func(): return "17".repeat(16))
	fresh.load_save()
	check(fresh.data.unlocked.is_empty() and fresh.data.team.is_empty() and idx.automatic_unlocks.has("chikorita"),
		"new save waits for initial team setup before the automatic grant")
	for tier in idx.egg_tier_order:
		check(not idx.egg_tier_families(tier).has("chikorita"), "free starter is excluded from the %s egg pool" % tier)

func _test_leaf_care() -> void:
	for stage in 3:
		var sim = _duel()
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		me.apply_stage(cfg.creature("chikorita"), stage + 1)
		me.state = "idle"
		enemy.state = "idle"
		enemy.hp = 10000
		enemy.max_hp = 10000
		me.hp = me.max_hp - 50
		var hp: int = me.hp
		var attack: String = me.move_ids[0]
		for hit in 2:
			sim.apply_hit(me, enemy, attack)
			sim.identity.tick(sim, 0.6)
		check(me.hp == hp, "stage %d does not heal on every leaf hit" % [stage + 1])
		sim.apply_hit(me, enemy, attack)
		check(me.hp > hp, "stage %d cashes in its three-hit recovery" % [stage + 1])
		check(me.counter("leaf") == 0, "three hits are consumed without shortening the next cycle")
		if stage == 1: check(enemy.has_status("slow"), "Bayleef's third leaf actually slows its target")
		if stage > 0:
			sim.identity.on_cast(sim, me, me.move_ids[1])
			check(me.has_status("regen"), "evolved Reflect gives real regeneration")

func _test_evolution_and_ultimate() -> void:
	var sim = _duel()
	var me = sim.get_active_unit("player")
	check(me.evolution_stage == 1, "normal battle starts at stage one")
	me.signature_charge = 1.0
	check(not sim.play_card_auto("player", str(sim.rules.find_signature_card("player", me.id).get("card_id", "")), {"point": me.position}), "charged stage-one starter cannot release an ultimate")
	me.apply_stage(cfg.creature("chikorita"), 3)
	me.state = "idle"
	me.hp = me.max_hp
	check(sim.best_signature_aim(me, me.signature_move_id).is_empty(), "recovery AI does not waste its ultimate at full health")
	me.hp = int(me.max_hp * 0.5)
	check(int(sim.best_signature_aim(me, me.signature_move_id).get("hits", 0)) == 1, "recovery ultimate can target a wounded ally without an enemy aim")
	var before: int = me.hp
	sim.start_signature(me, me.signature_move_id, me.position)
	for tick in 40: sim.step()
	check(me.hp > before and me.shield_time_left > 0, "final-form Synthesis actually heals and protects")
	check(me.form_id == "meganium" and str(BU.stage_entry(cfg.creature("chikorita"), 3).get("sprite_dir", "")).ends_with("meganium"), "final evolution switches the actual sprite")
	var protected = _duel()
	var ally = protected.get_active_unit("player")
	ally.apply_stage(cfg.creature("chikorita"), 3)
	protected.apply_shield(ally, 3.0, 0.4)
	preload("res://scripts/battle/ultimate_patterns.gd").activate(protected, ally,
		{"move_id": ally.signature_move_id, "center": ally.position, "direction": Vector2.UP})
	check(is_equal_approx(ally.shield_reduction, 0.4), "Synthesis never replaces a stronger shield card with weaker protection")
	protected.apply_shield(ally, 0.2, 0.25)
	preload("res://scripts/battle/ultimate_patterns.gd").activate(protected, ally,
		{"move_id": ally.signature_move_id, "center": ally.position, "direction": Vector2.UP})
	check(is_equal_approx(ally.shield_time_left, 1.6), "an expiring equal-strength shield refreshes to the promised duration")
	var hud := HUD.new()
	hud.setup(protected, "player")
	for locale in Loc.LOCALES:
		Loc.set_locale(locale)
		hud.handle_event({"type": "signature_resolved", "side": "player", "move_id": ally.signature_move_id, "hit_ids": []})
		check(hud.get_feedback_text() == Loc.t("battle.feed.support_sig", {"move": Loc.move_name(ally.signature_move_id)}), "recovery does not report a false miss in %s" % locale)
		check(Text.resolve(hud._card_effect_ref({"kind": "signature", "move_id": ally.signature_move_id})) == Loc.t("battle.card.effect.signature_healing"), "the recovery card explains healing, not area damage")
	hud.free()

func _test_natural_combat() -> void:
	var sim = _duel()
	var me = sim.get_active_unit("player")
	var attacks := 0
	for tick in 900:
		if sim.is_over: break
		sim.step()
		for event in sim.drain_events():
			if event.type == "attack_started" and event.unit_id == me.id: attacks += 1
	check(attacks > 2, "real stage-one Chikorita moves into range and attacks naturally")
