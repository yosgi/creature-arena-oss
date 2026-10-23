extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var support: Dictionary = cfg.section("partner_support")
	var forms: Dictionary = support.get("forms", {})
	var profiles: Dictionary = support.get("profiles", {})
	_check(forms.size() == 151, "all 151 forms have a support profile")
	_check(profiles.size() >= 25, "support profiles are varied")
	for form_id in forms:
		var profile: Dictionary = cfg.partner_profile(str(form_id))
		_check(not profile.is_empty(), "%s profile exists" % form_id)
		for effect in profile.get("effects", []):
			match str(effect.get("kind", "")):
				"terrain":
					_check(not cfg.terrain(str(effect.get("terrain", ""))).is_empty(), "%s terrain exists" % form_id)
				"status":
					_check(not cfg.status_def(str(effect.get("status", ""))).is_empty(), "%s status exists" % form_id)
				"heal", "shield":
					pass
				_:
					_check(false, "%s effect kind exists" % form_id)
	var sim = _sim(cfg, "pikachu")
	var ally = sim.units["player_0"]
	var enemy = sim.units["opponent_0"]
	sim.drain_events()
	sim.summon_partner("player", "player_1", 5.0)
	_check(sim.terrain == "electric", "Pikachu changes electric field")
	_check(sim.terrain_time_left <= 4.0, "partner field lasts at most four seconds")
	_check(enemy.has_status("slow"), "Pikachu slows an enemy")
	_check(_has_event(sim.drain_events(), "partner_support_triggered"), "support event emitted")
	_check(not ally.has_status("slow"), "enemy effect does not hit ally")

	sim = _sim(cfg, "oddish")
	enemy = sim.units["opponent_0"]
	sim.summon_partner("player", "player_1", 5.0)
	_check(enemy.has_status("sleep"), "Oddish sleeps enemy")
	_check(sim.units["player_0"].has_status("partner_speed"), "Oddish speeds ally")

	sim = _sim(cfg, "magnemite")
	ally = sim.units["player_0"]
	sim.apply_shield(ally, 2.0, 0.4)
	sim.summon_partner("player", "player_1", 5.0)
	_check(is_equal_approx(ally.shield_reduction, 0.4), "support does not replace stronger shield card")
	_check(ally.has_status("crit_guard"), "screen adds critical protection")

	sim = _sim(cfg, "slowpoke")
	ally = sim.units["player_0"]
	ally.hp -= 40
	var before: int = ally.hp
	sim.summon_partner("player", "player_1", 5.0)
	_check(ally.hp > before, "healing support restores HP")
	_check(ally.has_status("partner_speed"), "healing support also speeds weakest ally")
	var match_2v2 := {"mode": "2v2", "seats": [
		{"side": "a1", "team": "A", "roster": ["charmander", "slowpoke", "squirtle"]},
		{"side": "a2", "team": "A", "roster": ["bulbasaur", "pikachu", "squirtle"]},
		{"side": "b1", "team": "B", "roster": ["squirtle", "charmander", "bulbasaur"]},
		{"side": "b2", "team": "B", "roster": ["pikachu", "charmander", "bulbasaur"]}
	]}
	sim = BattleSim.new(cfg, 7, {}, match_2v2)
	var teammate = sim.units["a2_0"]
	teammate.hp -= 80
	before = teammate.hp
	sim.summon_partner("a1", "a1_1", 5.0)
	_check(teammate.hp > before and teammate.has_status("partner_speed"), "2v2 heal and speed reach weakest teammate")
	_check(not sim.units["a1_0"].has_status("partner_speed"), "2v2 support uses selected teammate")

	var renderer = TerrainRenderer.new()
	root.add_child(renderer)
	renderer.use_atlas = false
	renderer.setup(Vector2(480, 576), 32.0)
	for terrain_id in ["electric", "sand", "ice", "lava"]:
		_check(renderer.get_terrain_texture(terrain_id) != null, "%s has a terrain texture" % terrain_id)
	renderer.free()
	# Force UI scripts to parse with the new event and tooltip paths.
	_check(ArenaView != null and BattleHud != null, "view and HUD scripts load")
	if failures.is_empty():
		print("PASS test_partner_support")
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL ", failure)
		quit(1)


func _sim(cfg, reserve: String):
	var match := {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": ["charmander", reserve, "squirtle"]},
		{"side": "opponent", "team": "B", "roster": ["squirtle", "charmander", "bulbasaur"]}
	]}
	return BattleSim.new(cfg, 7, {}, match)


func _has_event(events: Array, event_type: String) -> bool:
	for event in events:
		if str(event.get("type", "")) == event_type:
			return true
	return false


func _check(value: bool, message: String) -> void:
	if not value:
		failures.append(message)
