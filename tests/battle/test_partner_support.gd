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
	_check(forms.size() == preload("res://scripts/battle/roster_catalog.gd").load_default().forms.size(), "all catalog forms have a support profile")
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
				"clear_positive_stages":
					_check(str(effect.get("target", "")) == "enemy", "%s stage cleanse targets an enemy" % form_id)
				"shorten_shield":
					_check(str(effect.get("target", "")) == "enemy" and float(effect.get("seconds", 0.0)) > 0.0, "%s shield shortening targets an enemy with a positive duration" % form_id)
				"extend_cooldown":
					_check(str(effect.get("target", "")) == "enemy" and float(effect.get("seconds", 0.0)) > 0.0, "%s cooldown delay has an enemy target and positive duration" % form_id)
				"advance_cooldown":
					_check(str(effect.get("target", "ally")) in ["ally", "weakest_ally"] and float(effect.get("seconds", 0.0)) > 0.0, "%s cooldown advance has an allied target and positive duration" % form_id)
				"clear_control":
					_check(str(effect.get("target", "ally")) in ["ally", "weakest_ally"], "%s control cleanse targets an ally" % form_id)
				"clear_status":
					_check(str(effect.get("target", "ally")) in ["ally", "weakest_ally"] and not cfg.status_def(str(effect.get("status", ""))).is_empty(), "%s targeted cleanse names an allied status" % form_id)
				"heal", "shield":
					pass
				_:
					_check(false, "%s effect kind exists" % form_id)
	var sim = _sim(cfg, "pikachu")
	var ally = sim.units["player_0"]
	var enemy = sim.units["opponent_0"]
	sim.summon_partner("player", "player_1", 5.0)
	_check(ally.has_status("partner_haste") and ally.has_status("partner_guard"), "Pichu helps the main battler act faster and take less damage")
	sim = _sim(cfg, "pikachu")
	ally = sim.units["player_0"]
	enemy = sim.units["opponent_0"]
	sim.evolve_unit(sim.units["player_1"])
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
	sim.apply_status(ally, "stun", 0.8, sim.units["opponent_0"].id)
	sim.apply_status(ally, "rooted", 0.9, sim.units["opponent_0"].id)
	sim.apply_status(ally, "burn", 2.0, sim.units["opponent_0"].id)
	sim.summon_partner("player", "player_1", 5.0)
	_check(ally.hp > before, "healing support restores HP")
	_check(ally.has_status("partner_speed"), "healing support also speeds weakest ally")
	_check(not ally.has_status("stun") and not ally.has_status("rooted") and ally.has_status("burn"), "vital pulse clears control and root while retaining burn")
	sim = _sim(cfg, "paras")
	ally = sim.units["player_0"]
	sim.apply_status(ally, "sleep", 1.5, sim.units["opponent_0"].id)
	sim.apply_status(ally, "rooted", 0.9, sim.units["opponent_0"].id)
	sim.summon_partner("player", "player_1", 5.0)
	_check(not ally.has_status("sleep") and not ally.has_status("rooted") and ally.has_status("partner_guard"), "safe haven frees the ally and grants cover")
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

	var d10: Dictionary = cfg.data.duplicate(true)
	d10["sim"]["tick_rate"] = 10
	var cfg10 = BattleConfig.from_dict(d10)
	_test_guard_lands_at_full_hp(cfg, 30)
	_test_guard_lands_at_full_hp(cfg10, 10)
	_test_last_call_margin_scales_with_tick(cfg, cfg10)
	_test_guard_waits_for_entering_main(cfg)
	_test_last_chance_heal_and_dash(cfg)

	var renderer = TerrainRenderer.new()
	root.add_child(renderer)
	renderer.use_atlas = false
	renderer.setup(Vector2(480, 576), 32.0)
	for terrain_id in ["electric", "sand", "ice", "lava"]:
		_check(renderer.get_terrain_texture(terrain_id) != null, "%s has a terrain texture" % terrain_id)
	# Grounds of the adventure that are only drawn: baked when first needed, and known to no rule.
	for look in TerrainRenderer.LOOKS:
		_check(renderer.get_terrain_texture(look) == null, "%s costs nothing before it is needed" % look)
		renderer.set_terrain(look, false)
		_check(renderer.get_terrain() == look and renderer.get_terrain_texture(look) != null, "%s is drawn" % look)
		_check(not cfg.data["terrains"].has(look), "%s is no terrain of the rules" % look)
	# Baking takes hundreds of milliseconds in the browser: the next battle must reuse the pictures.
	var second = TerrainRenderer.new()
	second.use_atlas = false
	second.setup(Vector2(480, 576), 32.0)
	_check(second.get_terrain_texture("lava") == renderer.get_terrain_texture("lava"), "battles share the baked terrain")
	second.setup(Vector2(320, 320), 32.0)
	_check(second.get_terrain_texture("lava") != renderer.get_terrain_texture("lava"), "another arena size is baked anew")
	_check(renderer.get_terrain_texture("lava") != null, "the first battle keeps its own terrain")
	second.free()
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


# With the active unit at full HP and no pressure, Squirtle's guard must still resolve before it
# leaves. A water gun fired first would push the guard's windup past the exit. Runs at 30 and 10 Hz,
# because the safety margin depends on tick_delta.
func _test_guard_lands_at_full_hp(cfg, hz: int) -> void:
	var guard_red: float = float(cfg.move("shell_guard").get("shield_reduction", 0.0)) * float(cfg.section("cards")["partner"]["support_mult"])
	var duration: float = float(cfg.section("cards")["partner"]["duration"])
	var landed := 0
	var seeds := [3, 11, 19, 23, 29, 31]
	for rng_seed in seeds:
		var sim = _partner_sim(cfg, rng_seed, ["pikachu", "squirtle", "bulbasaur"])
		sim.summon_partner("player", "player_1", duration)
		var evs := _step_collect(sim, duration + 1.0)
		var used_tick := _first_tick(evs, "partner_skill_used", {"unit_id": "player_1", "move_id": "shell_guard"})
		var shield_tick := _first_tick(evs, "shield_applied", {"unit_id": "player_0", "reduction": guard_red})
		var return_tick := _first_tick(evs, "partner_returned", {"unit_id": "player_1"})
		var ok: bool = used_tick >= 0 and shield_tick >= used_tick and return_tick > shield_tick
		_check(ok, "%d Hz seed %d: full-HP guard resolves before the partner leaves (used %d, shield %d, returned %d)" % [hz, rng_seed, used_tick, shield_tick, return_tick])
		if ok:
			landed += 1
	_check(landed == seeds.size(), "%d Hz: guard lands in every full-HP case (%d/%d)" % [hz, landed, seeds.size()])


# With action interval + windup + 0.15 s left, 10 Hz (a margin of two ticks, 0.2 s) is at its last
# chance and 30 Hz is not yet.
func _test_last_call_margin_scales_with_tick(cfg30, cfg10) -> void:
	for pair in [[cfg30, false], [cfg10, true]]:
		var sim = _partner_sim(pair[0], 3, ["pikachu", "squirtle", "bulbasaur"])
		sim.summon_partner("player", "player_1", 5.0)
		var p = sim.units["player_1"]
		var mv: Dictionary = sim.config.move("shell_guard")
		var interval: float = float(sim.config.section("combat").get("action_start_interval", 0.0))
		for move_id in p.move_ids:
			interval = maxf(interval, float(sim.config.move(move_id).get("action_start_interval", 0.0)))
		p.partner_time_left = interval * sim.action_interval_multiplier(p) + float(mv.get("windup", 0.0)) + 0.15
		_check(bool(sim._unit_ai._partner_last_call(sim, p, mv)) == bool(pair[1]), "%d Hz: last call at windup + 0.15 s spare is %s" % [sim.tick_rate, str(pair[1])])


# When the guard's last chance comes while the active unit is still entering, the partner must not
# attack first; it waits and guards after the entrance.
func _test_guard_waits_for_entering_main(cfg) -> void:
	var sim = _partner_sim(cfg, 3, ["pikachu", "squirtle", "bulbasaur"])
	sim.summon_partner("player", "player_1", 5.0)
	_step_collect(sim, 0.0, func() -> bool: return sim.units["player_1"].state != "entering")
	var p = sim.units["player_1"]
	var enemy = sim.get_active_unit("opponent")
	enemy.position = p.position + Vector2(0, -120)  # Within water gun range
	sim.swap_in("player", "player_2", false)
	var mv: Dictionary = sim.config.move("shell_guard")
	p.partner_time_left = 2.6  # More than 2 s, but one more water gun (about 2.35 s) would leave no time for the guard
	p.action_cooldown = 0.0
	_check(bool(sim._unit_ai._partner_last_call(sim, p, mv)), "setup: guard is at its last chance")
	var evs := _step_collect(sim, 3.5)
	var enter_end := _first_tick(evs, "ai_state_changed", {"unit_id": "player_2", "state": "seeking"})
	var attack_tick := _first_tick(evs, "attack_started", {"unit_id": "player_1"})
	var used_tick := _first_tick(evs, "partner_skill_used", {"unit_id": "player_1", "move_id": "shell_guard"})
	var guard_red: float = float(mv.get("shield_reduction", 0.0)) * float(cfg.section("cards")["partner"]["support_mult"])
	var shield_tick := _first_tick(evs, "shield_applied", {"unit_id": "player_2", "reduction": guard_red})
	var return_tick := _first_tick(evs, "partner_returned", {"unit_id": "player_1"})
	_check(used_tick >= 0 and (attack_tick < 0 or attack_tick > used_tick), "partner holds its attack until the guard is used (attack %d, guard %d, main state change %d)" % [attack_tick, used_tick, enter_end])
	_check(shield_tick >= 0 and return_tick > shield_tick, "guard shields the swapped-in main before the partner leaves (shield %d, returned %d)" % [shield_tick, return_tick])


# Heal and dash become ready with about 2.05 s left; the partner uses them instead of a basic attack
# that would delay them past its exit.
func _test_last_chance_heal_and_dash(cfg) -> void:
	# Bulbasaur's heal_pulse: at 90% HP, above ALLY_HEAL_HP, only a last chance heals
	var sim = _partner_sim(cfg, 5, ["pikachu", "bulbasaur", "squirtle"])
	sim.summon_partner("player", "player_1", 5.0)
	_step_collect(sim, 0.0, func() -> bool: return sim.units["player_1"].state != "entering")
	var p = sim.units["player_1"]
	var main = sim.get_active_unit("player")
	main.hp = int(main.max_hp * 0.9)
	sim.get_active_unit("opponent").position = p.position + Vector2(0, -140)
	p.partner_time_left = 2.05
	p.action_cooldown = 0.0
	var heal_id: String = p.partner_skill_id
	var evs := _step_collect(sim, 3.0)
	var heal_tick := _first_tick(evs, "heal", {"unit_id": main.id, "source_id": "player_1", "move_id": heal_id})
	var return_tick := _first_tick(evs, "partner_returned", {"unit_id": "player_1"})
	_check(String(cfg.move(heal_id).get("kind", "")) == "heal", "setup: bulbasaur partner skill is a heal (%s)" % heal_id)
	_check(heal_tick >= 0 and return_tick > heal_tick, "heal partner heals before leaving when ready at 2.05 s (heal %d, returned %d)" % [heal_tick, return_tick])
	# Charmander's flame_dash: at contact, below DASH_MIN_EDGE, only a last chance dashes
	sim = _partner_sim(cfg, 5, ["pikachu", "charmander", "squirtle"])
	sim.summon_partner("player", "player_1", 5.0)
	_step_collect(sim, 0.0, func() -> bool: return sim.units["player_1"].state != "entering")
	p = sim.units["player_1"]
	var enemy = sim.get_active_unit("opponent")
	enemy.position = p.position + Vector2(0, -(p.radius + enemy.radius + 10.0))
	p.partner_time_left = 2.05
	p.action_cooldown = 0.0
	var dash_id: String = p.partner_skill_id
	evs = _step_collect(sim, 3.0)
	var used_tick := _first_tick(evs, "partner_skill_used", {"unit_id": "player_1", "move_id": dash_id})
	return_tick = _first_tick(evs, "partner_returned", {"unit_id": "player_1"})
	var hit_tick := _first_tick(evs, "damage", {"source_id": "player_1", "move_id": dash_id})
	_check(String(cfg.move(dash_id).get("kind", "")) == "dash", "setup: charmander partner skill is a dash (%s)" % dash_id)
	_check(used_tick >= 0 and hit_tick >= used_tick and return_tick > hit_tick, "dash partner dashes before leaving when ready at 2.05 s (used %d, hit %d, returned %d)" % [used_tick, hit_tick, return_tick])


# 1v1 against a fixed team, without tactics AI, after the entrance, with units that cannot faint and
# an active unit at about full HP.
func _partner_sim(cfg, rng_seed: int, roster: Array):
	var sim = BattleSim.new(cfg, rng_seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": roster},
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
	for uid in sim.units:
		sim.units[uid].max_hp = 100000
		sim.units[uid].hp = 100000
	sim.drain_events()
	return sim


# Steps for some seconds, or up to 10 s until the callable returns true. Returns the events.
func _step_collect(sim, seconds: float, until: Callable = Callable()) -> Array:
	var evs: Array = []
	var n := int(round((seconds if not until.is_valid() else 10.0) * float(sim.tick_rate)))
	for i in n:
		if until.is_valid() and bool(until.call()):
			break
		sim.step()
		evs.append_array(sim.drain_events())
	return evs


func _first_tick(evs: Array, event_type: String, filter: Dictionary) -> int:
	for ev in evs:
		if str(ev.get("type", "")) != event_type:
			continue
		var ok := true
		for k in filter:
			var v: Variant = filter[k]
			if (v is float and not is_equal_approx(float(ev.get(k, -1.0)), v)) or (not v is float and ev.get(k) != v):
				ok = false
				break
		if ok:
			return int(ev.get("tick", -1))
	return -1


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
