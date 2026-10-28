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

	_test_guard_lands_at_full_hp(cfg)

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


# 主战满血、没有压力时，杰尼龟伙伴的护卫（shell_guard）也必须在伙伴退场前结算：
# 以前满血只在最后 2 秒才放，伙伴先打一发水枪（行动间隔 ≈2.35 秒）就把护卫拖到退场前，前摇结算不了。
func _test_guard_lands_at_full_hp(cfg) -> void:
	var guard_red: float = float(cfg.move("shell_guard").get("shield_reduction", 0.0)) * float(cfg.section("cards")["partner"]["support_mult"])
	var duration: float = float(cfg.section("cards")["partner"]["duration"])
	var landed := 0
	var seeds := [3, 11, 19, 23, 29, 31]
	for rng_seed in seeds:
		var sim = BattleSim.new(cfg, rng_seed, {}, {"mode": "1v1", "seats": [
			{"side": "player", "team": "A", "roster": ["pikachu", "squirtle", "bulbasaur"]},
			{"side": "opponent", "team": "B", "roster": ["charmander", "squirtle", "bulbasaur"]}
		]})
		sim.set_tactics_enabled("opponent", false)
		for i in 600:
			var busy := false
			for u in sim.all_on_field_units():
				busy = busy or u.state == "entering"
			if not busy:
				break
			sim.step()
		# 双方不死，主战血量比例始终 ≈1（低于 GUARD_ALLY_HP 的触发条件永远不成立）：护卫只能靠时机判断出手
		for uid in sim.units:
			sim.units[uid].max_hp = 100000
			sim.units[uid].hp = 100000
		sim.drain_events()
		sim.summon_partner("player", "player_1", duration)
		var used_tick := -1
		var shield_tick := -1
		var return_tick := -1
		for i in int(round((duration + 1.0) * float(sim.tick_rate))):
			sim.step()
			for ev in sim.drain_events():
				match str(ev.get("type", "")):
					"partner_skill_used":
						if str(ev.get("unit_id", "")) == "player_1" and str(ev.get("move_id", "")) == "shell_guard":
							used_tick = int(ev.get("tick", -1))
					"shield_applied":
						if str(ev.get("unit_id", "")) == "player_0" and is_equal_approx(float(ev.get("reduction", 0.0)), guard_red) and shield_tick < 0:
							shield_tick = int(ev.get("tick", -1))
					"partner_returned":
						if str(ev.get("unit_id", "")) == "player_1" and return_tick < 0:
							return_tick = int(ev.get("tick", -1))
		var ok: bool = used_tick >= 0 and shield_tick >= used_tick and return_tick > shield_tick
		_check(ok, "seed %d: full-HP guard resolves before the partner leaves (used %d, shield %d, returned %d)" % [rng_seed, used_tick, shield_tick, return_tick])
		if ok:
			landed += 1
	_check(landed == seeds.size(), "guard lands in every full-HP case (%d/%d)" % [landed, seeds.size()])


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
