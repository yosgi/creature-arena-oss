extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var index = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and index.validate().is_empty(), "baby form merges into the shared roster")
	check(index.forms_of_family("pikachu") == ["pichu", "pikachu", "raichu"], "dex forms stay in evolution order within the same family")
	check(int(index.form("pichu").dex) == 172 and index.tier_of_family("pikachu") == "uncommon", "Pichu is dex 172 and uses the family's existing egg tier")
	check(not index.has_family("pichu"), "Pichu is a form, not another team or egg entry")
	check(Loc.pokemon_name("pikachu", 1) == Loc.t("pokemon.pikachu.stage1") and index.form_name("raichu") == Loc.t("pokemon.pikachu.stage3"), "name lookups agree with shifted stages")
	var sprite = SpriteLibrary.new().get_sprite_set(String(index.form("pichu").sprite_dir), Color.WHITE)
	check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "Pichu has its own walk animation")
	var old := {"unlocked":["pikachu","bulbasaur","charmander","squirtle"],"team":["pikachu","charmander","squirtle"],"online_team":["squirtle","pikachu","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(old, index)
	check(clean.unlocked.has("pikachu") and clean.team == old.team and clean.online_team == old.online_team, "old saves preserve both team orders and the existing family unlock")
	var coop := CoopCatalog.new()
	check(coop.load_default() and coop.families.has("pikachu") and not coop.families.has("pichu"), "online roster accepts the existing family ID")
	_test_battle(cfg)
	if failures == 0:
		print("PASS test_johto_pichu")
	quit(failures)

func _test_battle(cfg) -> void:
	var sim = BattleSim.new(cfg, 17207, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["pikachu","totodile","sentret"]},
		{"side":"opponent","roster":["charmander","bulbasaur","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var unit = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	unit.state = "idle"
	enemy.state = "idle"
	check(unit.form_id == "pichu" and unit.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["johto_pichu_thunder_shock","johto_pichu_fake_out"], "opening uses the authored baby kit")
	sim.apply_hit(unit, enemy, unit.move_ids[0])
	check(not unit.has_status("haste") and unit.counter("sparks") == 1, "one electric hit only stores one spark")
	sim.identity.tick(sim, 0.7)
	sim.apply_hit(unit, enemy, unit.move_ids[0])
	check(unit.has_status("haste") and unit.counter("sparks") == 0, "the second hit spends both sparks for a short boost")
	sim.apply_hit(unit, enemy, unit.move_ids[1])
	check(enemy.has_status("stun"), "Fake Out can interrupt a close enemy")
	sim.remove_status(enemy, "stun", "test")
	enemy.status_immune.clear()
	sim.apply_hit(unit, enemy, unit.move_ids[1])
	check(not enemy.has_status("stun"), "Fake Out cannot keep interrupting on every hit")
	unit.signature_charge = 1.0
	var prior_hp: int = unit.max_hp
	sim.evolve_unit(unit)
	check(unit.form_id == "pikachu" and unit.max_hp > prior_hp and is_equal_approx(unit.visual_scale, .88), "Pikachu retains its original scale after the extra stage")
	check(unit.move_ids.map(func(mid: String) -> String: return cfg.base_move_id(mid)) == ["canon_quick_attack","canon_thunder_shock"], "Pikachu keeps its ordinary moves")
	check(unit.signature_charge == 1.0 and sim.rules.find_signature_card("player", unit.id).is_empty(), "Pikachu banks the ultimate charge for Raichu")
	var hud := BattleHud.new()
	hud.setup(sim)
	hud._show_charge_tip()
	var tip: Dictionary = hud.get("_tip")
	check(BattleText.resolve(tip.get("body", {})) == Loc.t("battle.tip.charge_locked", {"pct": 100}), "the HUD explains why full charge is still locked")
	check(BattleText.resolve(tip.get("title", {})).contains(Loc.move_name("canon_thunder")), "the HUD previews Raichu's actual ultimate")
	hud.free()
	sim.evolve_unit(unit)
	check(unit.form_id == "raichu" and unit.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_quick_attack","canon_thunderbolt"], "Raichu keeps its final move set")
	check(unit.signature_charge == 1.0 and sim.rules.find_signature_card("player", unit.id).get("move_id") == "canon_thunder", "Raichu receives the already charged ultimate")
	var stage: Dictionary = BattleUnit.stage_entry(cfg.creature("pikachu"), 3)
	check(stage.get("sprite_dir") == "res://assets/pokemon/raichu", "Raichu retains its own sprite after stage renumbering")
