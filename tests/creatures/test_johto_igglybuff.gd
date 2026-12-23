extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and idx.validate().is_empty(), "new opening resolves through shared content")
	check(idx.forms_of_family("jigglypuff") == ["igglybuff","jigglypuff","wigglytuff"], "Igglybuff starts the existing family")
	var old := {"unlocked":["jigglypuff","bulbasaur","charmander","squirtle"],"team":["jigglypuff","charmander","squirtle"],"online_team":["squirtle","jigglypuff","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(old, idx)
	check(clean.unlocked.has("jigglypuff") and clean.team == old.team and clean.online_team == old.online_team, "old saves preserve the family and both teams")
	var sprite = SpriteLibrary.new().get_sprite_set(String(idx.form("igglybuff").sprite_dir), Color.WHITE)
	check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "Igglybuff uses its own sprites")
	_test_battle(cfg)
	if failures == 0:
		print("PASS test_johto_igglybuff")
	quit(failures)

func _test_battle(cfg) -> void:
	var sim = BattleSim.new(cfg, 17403, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["jigglypuff","clefairy","pikachu"]},
		{"side":"a2","team":"A","roster":["sentret","jigglypuff","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["bulbasaur","chinchou","cyndaquil"]}]})
	var unit = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	for side in sim.sides:
		sim.set_tactics(side, false)
		sim.get_active_unit(side).state = "idle"
	unit.position = Vector2(220,400)
	ally.position = Vector2(260,400)
	near.position = Vector2(220,335)
	far.position = Vector2(420,120)
	ally.hp = int(ally.max_hp * .6)
	check(unit.form_id == "igglybuff" and unit.type == "normal" and unit.secondary_type == "fairy" and unit.move_ids.size() == 2, "baby has two ordinary moves and both types")
	unit.current_move_id = unit.move_ids[1]
	sim.resolve_attack(unit)
	check(near.has_status("sleep") and not far.has_status("sleep") and not ally.has_status("sleep"), "Sing applies to nearby enemies only")
	check(ally.has_status("partner_guard") and not unit.has_status("partner_guard"), "a successful Sing briefly protects the weakest ally")
	unit.current_move_id = unit.move_ids[0]
	unit.target_id = near.id
	sim.resolve_attack(unit)
	check(sim.projectiles.size() == 3, "Dazzling Gleam sends out a real three-shot fan")
	sim.summon_partner("a2","a2_1",5.0)
	check(near.has_status("exposed") and not far.has_status("exposed") and not ally.has_status("exposed"), "Fake Tears marks the nearest enemy, not friendly units")
	unit.signature_charge = 1.0
	sim.evolve_unit(unit)
	check(unit.form_id == "jigglypuff" and unit.move_ids.has("canon_sing@jigglypuff"), "Jigglypuff keeps the aimed Sing kit")
	check(sim.rules.find_signature_card("a1", unit.id).is_empty() and unit.signature_charge == 1.0, "middle stage keeps the banked ultimate locked")
	sim.evolve_unit(unit)
	check(unit.form_id == "wigglytuff" and unit.move_ids.has("canon_echoed_voice@wigglytuff"), "Wigglytuff keeps its tuned Echoed Voice")
	check(sim.rules.find_signature_card("a1", unit.id).get("move_id") == "canon_play_rough", "Wigglytuff unlocks Play Rough")
