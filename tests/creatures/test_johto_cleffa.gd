extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and idx.validate().is_empty(), "baby form merges into the roster")
	check(idx.forms_of_family("clefairy") == ["cleffa","clefairy","clefable"], "Cleffa is the opening form of the original line")
	check(int(idx.form("cleffa").dex) == 173 and idx.tier_of_family("clefairy") == "rare", "original egg tier is unchanged")
	var sprite = SpriteLibrary.new().get_sprite_set(String(idx.form("cleffa").sprite_dir), Color.WHITE)
	check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "Cleffa uses its own animation")
	var old := {"unlocked":["clefairy","bulbasaur","charmander","squirtle"],"team":["clefairy","charmander","squirtle"],"online_team":["squirtle","clefairy","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(old, idx)
	check(clean.unlocked.has("clefairy") and clean.team == old.team and clean.online_team == old.online_team, "existing saves keep the family and both team slots")
	var coop := CoopCatalog.new()
	check(coop.load_default() and coop.families.has("clefairy") and not coop.families.has("cleffa"), "room accepts the existing family ID")
	_test_kit(cfg)
	if failures == 0:
		print("PASS test_johto_cleffa")
	quit(failures)

func _test_kit(cfg) -> void:
	var sim = BattleSim.new(cfg, 17310, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["clefairy","pikachu","totodile"]},
		{"side":"a2","team":"A","roster":["sentret","spinarak","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["bulbasaur","chinchou","cyndaquil"]}]})
	var unit = sim.get_active_unit("a1")
	var mate = sim.get_active_unit("a2")
	var enemy = sim.get_active_unit("b1")
	for side in sim.sides:
		sim.set_tactics(side, false)
		var active = sim.get_active_unit(side)
		active.state = "idle"
		active.speed = 0
		active.action_cooldown = 120
	unit.position = Vector2(220,400)
	mate.position = Vector2(270,400)
	enemy.position = Vector2(220,280)
	mate.hp = roundi(mate.max_hp * .55)
	check(unit.form_id == "cleffa" and unit.move_ids == ["johto_cleffa_disarming_voice","johto_cleffa_wish"], "Cleffa enters with its own two skills")
	var wish: String = unit.move_ids[1]
	var health: int = mate.hp
	var ai := UnitAI.new()
	ai._start_skill(sim, unit, wish, mate.id, mate.position, false)
	for i in 15:
		sim.step()
	check(mate.hp == health, "Wish does not heal before the windup ends")
	for i in 17:
		sim.step()
	check(mate.hp == health + roundi(mate.max_hp * .10) and unit.hp == unit.max_hp, "Wish heals its selected teammate once")
	health = mate.hp
	unit.current_move_id = wish
	unit.target_id = mate.id
	mate.position = Vector2(420,120)
	sim.resolve_attack(unit)
	check(mate.hp == health, "Wish does not heal a teammate who has left range")
	unit.hp = int(unit.max_hp * .42)
	sim.apply_hit(unit, enemy, unit.move_ids[0])
	check(unit.has_status("partner_guard"), "voice hits briefly protect injured Cleffa")
	unit.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", unit.id).is_empty(), "Cleffa may charge but cannot cast")
	sim.evolve_unit(unit)
	check(unit.form_id == "clefairy" and unit.move_ids == ["canon_disarming_voice@clefairy","canon_moonlight@clefairy"], "Clefairy retains the Moonlight kit")
	check(unit.signature_charge == 1.0 and sim.rules.find_signature_card("a1", unit.id).is_empty(), "Clefairy retains charge without an ultimate card")
	sim.evolve_unit(unit)
	check(unit.form_id == "clefable" and unit.move_ids == ["canon_dazzling_gleam@clefable","canon_moonlight@clefable"], "Clefable retains its previous skills")
	check(sim.rules.find_signature_card("a1", unit.id).get("move_id") == "canon_moonblast", "Clefable unlocks the already charged Moonblast")
