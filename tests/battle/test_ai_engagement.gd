extends SceneTree

# Closing in must not use up a speedster's damage window, and a self buff must be timed for real
# contact.
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UA := preload("res://scripts/battle/unit_ai.gd")
const RT := preload("res://scripts/battle/role_tactics.gd")
var cfg
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	cfg = BC.load_default()
	cfg.data["barrels"]["interval"] = 0.0
	_test_approach_and_attack_window()
	_test_haste_follow_through_and_escape()
	_test_natural_speedster_cycle()
	_test_buff_preparation()
	_test_agility_before_contact()
	if failures.is_empty():
		print("PASS test_ai_engagement: %d checks" % checks)
		quit(0)
	else:
		for message in failures:
			printerr("FAIL: ", message)
		quit(1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func duel(family: String):
	var sim = BS.new(cfg, 4102, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [family]}, {"side": "opponent", "roster": ["squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var u = sim.get_active_unit(side)
		u.state = "idle"
		u.position = Vector2(240, 460 if side == "player" else 200)
	sim.drain_events()
	return sim

func close_to(sim, me, enemy, extra: float = 0.0) -> void:
	me.position = enemy.position + Vector2(0, me.radius + enemy.radius + 10.0 + extra)

func _test_approach_and_attack_window() -> void:
	var sim = duel("weedle")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var ai := UA.new()
	var prof := RT.profile(sim, me)
	ai.roles._begin_speedster_commit(sim, me, enemy, prof)
	# Still closing in past two seconds, but within the bounded chase budget.
	sim.tick += 90
	var intent: Dictionary = ai.roles._speedster(sim, me, ai, enemy, prof)
	check(intent.get("mode") == "flank_commit", "distant speedster continues approaching beyond the old two-second window")
	check(not bool(ai.roles._m(me)["commit_attacked"]), "approach has not consumed a damage attack window")
	close_to(sim, me, enemy)
	check(ai._try_attack(sim, me, ai._target_info(sim, enemy.id)), "speedster starts its actual melee attack")
	check(bool(ai.roles._m(me)["commit_attacked"]), "real attack starts the commitment window")
	check(float(ai.roles._m(me)["commit_until"] - sim.tick) / sim.tick_rate > me.action_cooldown, "window leaves room for the next normal attack opportunity")
	# When contact is impossible the chase still ends instead of locking on forever.
	var blocked = duel("weedle")
	var b = blocked.get_active_unit("player")
	var e = blocked.get_active_unit("opponent")
	b.speed = 0.0
	var b_ai := UA.new()
	b_ai.roles._begin_speedster_commit(blocked, b, e, RT.profile(blocked, b))
	blocked.tick += int((RT.COMMIT_APPROACH_MAX + 1.0) * blocked.tick_rate)
	var retreat: Dictionary = b_ai.roles._speedster(blocked, b, b_ai, e, RT.profile(blocked, b))
	check(retreat.get("mode") == "disengage", "unreachable target eventually triggers a bounded disengage")
	check(not bool(retreat.get("hold_fire", false)), "healthy retreat allows an opportunity attack")

func _test_haste_follow_through_and_escape() -> void:
	var sim = duel("ponyta")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var ai := UA.new()
	close_to(sim, me, enemy)
	var prof := RT.profile(sim, me)
	ai.roles._begin_speedster_commit(sim, me, enemy, prof)
	ai._try_attack(sim, me, ai._target_info(sim, enemy.id))
	sim.apply_status(me, "speed_up_2", 5.0, me.id)
	sim.tick += 150
	ai.roles._speedster(sim, me, ai, enemy, prof)
	sim.remove_status(me, "speed_up_2", "test_expired")
	sim.tick += 1
	var follow: Dictionary = ai.roles._speedster(sim, me, ai, enemy, prof)
	check(follow.get("mode") == "flank_commit", "Agility expiring does not immediately cancel follow-through")
	me.hp = 1
	var escape: Dictionary = ai.roles._speedster(sim, me, ai, enemy, prof)
	check(escape.get("mode") == "disengage" and bool(escape.get("hold_fire", false)), "critical-health escape still takes priority over attacking")

func _test_natural_speedster_cycle() -> void:
	var sim = duel("weedle")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	# A durable dummy checks only the engagement loop; other suites measure win rates.
	me.hp = 10000
	me.max_hp = 10000
	enemy.hp = 10000
	enemy.max_hp = 10000
	enemy.speed = 0.0
	enemy.move_ids.clear()
	var commits := 0
	var empty_commits := 0
	var attempts := 0
	var in_commit := false
	var commit_attempts := 0
	for i in 30 * 36:
		sim.step()
		for ev in sim.drain_events():
			if ev.get("unit_id", "") != me.id:
				continue
			if ev.get("type") == "ai_decision":
				if in_commit and ev.get("decision") != "flank_commit":
					empty_commits += 1 if commit_attempts == 0 else 0
				in_commit = ev.get("decision") == "flank_commit"
				if in_commit:
					commits += 1
					commit_attempts = 0
			if ev.get("type") == "attack_started":
				attempts += 1
				if in_commit:
					commit_attempts += 1
	check(me.evolution_stage == 1, "natural engagement regression starts and stays at stage one")
	check(commits >= 2 and empty_commits == 0, "reachable target has no empty completed commitment (%d commits, %d empty)" % [commits, empty_commits])
	check(attempts >= 8, "stage-one Weedle produces damage attacks through repeated engagement (%d in 36s)" % attempts)

func _test_buff_preparation() -> void:
	var sim = duel("snorlax")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var ai := UA.new()
	var move: Dictionary = cfg.move("canon_defense_curl")
	check(not ai._self_buff_ready(sim, me, move), "slow Snorlax does not spend Defense Curl while far from contact")
	me.position = enemy.position + Vector2(0, me.radius + enemy.radius + 48.0 + sim.effective_speed(me) * 1.2)
	check(ai._self_buff_ready(sim, me, move), "Snorlax prepares Defense Curl about one action before contact")
	var r = duel("rattata")
	var rat = r.get_active_unit("player")
	close_to(r, rat, r.get_active_unit("opponent"))
	check(ai._self_buff_ready(r, rat, cfg.move("canon_focus_energy")), "offensive critical-rate buff remains available during combat")

func _test_agility_before_contact() -> void:
	var sim = duel("ponyta")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var ai := UA.new()
	var agility: Dictionary = cfg.move("canon_agility")
	close_to(sim, me, enemy)
	check(not ai._self_buff_ready(sim, me, agility), "healthy Ponyta with an immediately usable attack does not waste it on Agility")
	ai.update(sim, me, sim.tick_delta)
	var attacks := 0
	for ev in sim.drain_events():
		if ev.get("type") == "attack_started" and ev.get("unit_id") == me.id:
			attacks += 1
	check(attacks == 1, "Ponyta actually chooses its ready contact attack instead of a movement buff")
	me.state = "idle"
	me.action_cooldown = 0.0
	me.current_move_id = ""
	me.position = enemy.position + Vector2(0, me.radius + enemy.radius + 60.0 + sim.effective_speed(me) * 1.2)
	check(ai._self_buff_ready(sim, me, agility), "Agility is available to help the approach")
	ai._start_skill(sim, me, "canon_agility", me.id, me.position, false)
	var normal_beat: float = cfg.get_float("combat", "action_start_interval", 2.35) * sim.action_interval_multiplier(me)
	check(is_equal_approx(me.action_cooldown, normal_beat), "self-buff retains its full configured action cost")
