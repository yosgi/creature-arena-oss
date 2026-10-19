extends SceneTree

# 战斗核心 headless 测试：
#   godot --headless --path . -s res://tests/test_battle_core.gd
# 失败时 printerr 并以 1 退出；全部通过打印 PASS 汇总并以 0 退出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")

# 契约事件表：type -> 必填字段（type、time 另行检查）
const EVENT_FIELDS := {
	"battle_started": [],
	"unit_spawned": ["unit_id", "side", "creature_id", "position"],
	"ai_state_changed": ["unit_id", "state", "target_id"],
	"attack_started": ["unit_id", "target_id", "move_id", "windup"],
	"projectile_launched": ["projectile_id", "unit_id", "target_id", "move_id", "from", "to"],
	"projectile_ended": ["projectile_id", "position", "hit"],
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier"],
	"heal": ["unit_id", "amount", "hp", "max_hp"],
	"unit_fainted": ["unit_id", "side"],
	"unit_swapped": ["side", "out_id", "in_id", "forced"],
	"energy_changed": ["side", "energy", "delta", "reason"],
	"command_executed": ["side", "command", "arg", "cost"],
	"command_rejected": ["side", "command", "arg", "reason"],
	"terrain_changed": ["terrain", "duration", "by_side"],
	"terrain_expired": ["terrain"],
	"battle_ended": ["winner", "reason"],
}
const UNIT_STATES := ["benched", "entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt", "fainted"]
const ENERGY_REASONS := ["hit_dealt", "hit_taken", "ally_fainted", "command"]
const REJECT_REASONS := ["battle_over", "insufficient_energy", "cooldown", "no_bench", "swap_in_progress", "same_terrain", "unknown_command"]

const BALANCE_SEEDS := 20
const MIN_MATCH_SECONDS := 45.0
const MAX_MATCH_SECONDS := 150.0
const BOT_SWAP_HP := 0.4
const BOT_DEADLINE := 60.0

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _seen_types: Dictionary = {}
var _last_state: Dictionary = {}     # "<sim id>/<unit id>" -> "state|target"
var _current_test: String = ""


func _initialize() -> void:
	_base = BattleConfig.load_default().data
	_check(not _base.is_empty(), "config loads")
	_run("fixed_step_and_catchup_cap", _test_fixed_step)
	_run("config_accessors", _test_config_accessors)
	_run("arena_geometry", _test_arena_geometry)
	_run("insufficient_energy_rejected", _test_insufficient_energy)
	_run("swap_changes_active_and_cooldown", _test_swap_and_cooldown)
	_run("swap_in_progress_rejected", _test_swap_in_progress)
	_run("no_bench_rejected", _test_no_bench)
	_run("same_terrain_and_unknown", _test_same_terrain)
	_run("faint_auto_swap_and_knockout", _test_faint_flow)
	_run("time_limit_and_battle_over", _test_time_limit)
	_run("terrain_damage_multipliers", _test_terrain_damage)
	_run("water_slows_movement", _test_water_speed)
	_run("grass_heals", _test_grass_heal)
	_run("terrain_expires", _test_terrain_expiry)
	_run("projectile_cancel_on_swap", _test_projectile_cancel)
	_run("obstacle_not_stuck", _test_obstacle_navigation)
	_run("energy_only_from_events", _test_energy_sources)
	_run("determinism", _test_determinism)
	_run("opponent_tactics", _test_opponent_tactics)
	_run("balance", _test_balance)
	_run("all_event_types_seen", _test_all_events_seen)
	if _failures.is_empty():
		print("PASS test_battle_core: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_battle_core: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


# ---------------------------------------------------------------- 工具

func _run(name: String, fn: Callable) -> void:
	_current_test = name
	var before := _failures.size()
	fn.call()
	print("%s %s" % ["ok  " if _failures.size() == before else "FAIL", name])


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current_test, msg])
	return cond


func _cfg(mutate: Callable = Callable()):
	var d: Dictionary = _base.duplicate(true)
	if mutate.is_valid():
		mutate.call(d)
	return BattleConfig.from_dict(d)


func _new_sim(rng_seed: int = 1, mutate: Callable = Callable()):
	return BattleSim.new(_cfg(mutate), rng_seed)


# 取出事件并逐条校验字段；记录出现过的类型。
func _drain(sim) -> Array:
	var evs: Array = sim.drain_events()
	for ev in evs:
		_validate_event(sim, ev)
	return evs


func _validate_event(sim, ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if not EVENT_FIELDS.has(type):
		_check(false, "unknown event type %s" % type)
		return
	_seen_types[type] = true
	if not ev.has("time") or typeof(ev["time"]) != TYPE_FLOAT:
		_check(false, "%s missing float time" % type)
	for field in EVENT_FIELDS[type]:
		if not ev.has(field):
			_check(false, "%s missing field %s" % [type, field])
	match type:
		"projectile_ended":
			if typeof(ev.get("hit")) != TYPE_BOOL:
				_check(false, "projectile_ended.hit not bool")
		"unit_swapped":
			if typeof(ev.get("forced")) != TYPE_BOOL:
				_check(false, "unit_swapped.forced not bool")
		"energy_changed":
			if not ENERGY_REASONS.has(String(ev.get("reason"))):
				_check(false, "energy_changed bad reason %s" % ev.get("reason"))
			var e: int = int(ev.get("energy", -1))
			if e < 0 or e > int(sim.config.get_int("energy", "max", 100)):
				_check(false, "energy out of range %d" % e)
		"command_rejected":
			if not REJECT_REASONS.has(String(ev.get("reason"))):
				_check(false, "command_rejected bad reason %s" % ev.get("reason"))
		"ai_state_changed":
			var st := String(ev.get("state"))
			if not UNIT_STATES.has(st):
				_check(false, "bad unit state %s" % st)
			var key := "%d/%s" % [sim.get_instance_id(), String(ev.get("unit_id"))]
			var sig := "%s|%s" % [st, String(ev.get("target_id"))]
			if _last_state.get(key, "benched|") == sig:
				_check(false, "ai_state_changed emitted without change: %s %s" % [key, sig])
			_last_state[key] = sig
		"unit_spawned", "projectile_launched":
			var pos_field := "position" if type == "unit_spawned" else "from"
			if typeof(ev.get(pos_field)) != TYPE_VECTOR2:
				_check(false, "%s.%s not Vector2" % [type, pos_field])


func _step_seconds(sim, seconds: float, sink: Array = []) -> void:
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		sim.step()
		sink.append_array(_drain(sim))


# 推进直到双方在场单位都结束入场。
func _settle(sim, sink: Array = []) -> void:
	for i in 600:
		var p = sim.get_active_unit("player")
		var o = sim.get_active_unit("opponent")
		if p != null and o != null and p.state != "entering" and o.state != "entering":
			return
		sim.step()
		sink.append_array(_drain(sim))


func _find(evs: Array, type: String, filter: Dictionary = {}) -> Array:
	var out: Array = []
	for ev in evs:
		if String(ev["type"]) != type:
			continue
		var ok := true
		for k in filter:
			if ev.get(k) != filter[k]:
				ok = false
				break
		if ok:
			out.append(ev)
	return out


func _no_tactics(d: Dictionary) -> void:
	(d["tactics"] as Dictionary)["opponent_enabled"] = false


# ---------------------------------------------------------------- 测试

func _test_fixed_step() -> void:
	var sim = _new_sim(1, _no_tactics)
	_check(sim.tick_rate == int(_base["sim"]["tick_rate"]), "tick_rate from config")
	sim.advance(0.0)
	_check(is_zero_approx(sim.elapsed), "advance(0) does nothing")
	sim.advance(1.0 / float(sim.tick_rate) * 3.0 + 0.0001)
	_check(is_equal_approx(sim.elapsed, 3.0 / float(sim.tick_rate)), "advance runs whole ticks only")
	var before: float = sim.elapsed
	sim.advance(10.0)
	var ticks := int(round((sim.elapsed - before) * float(sim.tick_rate)))
	_check(ticks == 10, "advance catches up at most 10 ticks (got %d)" % ticks)
	sim.advance(0.5 / float(sim.tick_rate))
	_check(is_equal_approx(sim.elapsed, before + 10.0 / float(sim.tick_rate)), "excess backlog dropped")
	var evs := _drain(sim)
	_check(not _find(evs, "battle_started").is_empty(), "battle_started emitted")
	_check(_find(evs, "unit_spawned").size() == 2, "two unit_spawned at start")


func _test_config_accessors() -> void:
	var cfg = _cfg()
	_check(not cfg.creature("pikachu").is_empty(), "creature accessor")
	_check(String(cfg.move("ember").get("kind")) == "projectile", "move accessor")
	_check(float(cfg.terrain("water").get("speed_multiplier")) < 1.0, "terrain accessor")
	_check(int(cfg.command("swap").get("cost")) > 0, "command accessor")
	_check(is_equal_approx(cfg.type_multiplier("water", "fire"), 2.0), "type multiplier")
	_check(is_equal_approx(cfg.type_multiplier("normal", "fire"), 1.0), "type multiplier default")
	var sim = BattleSim.new(cfg, 1)
	_check(sim.get_command_cost("swap") == int(_base["commands"]["swap"]["cost"]), "swap cost")
	_check(sim.get_command_cost("terrain", "grass") == int(_base["commands"]["terrain"]["cost"]), "terrain cost")
	_check(sim.other_side("player") == "opponent" and sim.other_side("opponent") == "player", "other_side")


func _test_arena_geometry() -> void:
	var arena := BattleArena.new()
	arena.setup(_base["arena"])
	var obs: Rect2 = arena.obstacles[0]
	var above := Vector2(obs.get_center().x, obs.position.y - 40.0)
	var below := Vector2(obs.get_center().x, obs.end.y + 40.0)
	_check(not arena.has_line_of_sight(above, below), "obstacle blocks LOS")
	_check(arena.has_line_of_sight(Vector2(240, 100), Vector2(240, 500)), "center lane clear")
	# 直线撞向障碍：停在障碍外
	var p := above
	for i in 60:
		p = arena.resolve_move(p, p + Vector2(0, 3), 18.0)
	_check(not arena.is_blocked(p, 18.0), "resolve_move keeps unit outside obstacle")
	_check(p.y < obs.position.y, "unit stopped above obstacle")
	# 斜向撞向障碍：沿边滑动
	var q := Vector2(obs.position.x + 10.0, obs.position.y - 19.0)
	var q2: Vector2 = arena.resolve_move(q, q + Vector2(3, 3), 18.0)
	_check(q2.x > q.x and not arena.is_blocked(q2, 18.0), "resolve_move slides along obstacle")
	# 边界
	var b: Vector2 = arena.resolve_move(Vector2(20, 20), Vector2(-50, -50), 18.0)
	_check(b.x >= 18.0 and b.y >= 18.0, "resolve_move clamps to bounds")
	# 绕行路点不在障碍内，且从起点可直达
	var wp: Vector2 = arena.next_waypoint(above, below, 18.0)
	_check(wp != below and not arena.is_blocked(wp, 18.0), "waypoint is a free corner")
	_check(arena.has_line_of_sight(above, wp), "waypoint reachable")
	_check(arena.is_blocked(obs.get_center(), 1.0), "is_blocked inside obstacle")


func _test_insufficient_energy() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 0
		_no_tactics(d))
	_settle(sim)
	_drain(sim)
	var active_before: String = sim.active["player"]
	var check: Dictionary = sim.can_execute("player", "swap")
	_check(not bool(check["ok"]) and String(check["reason"]) == "insufficient_energy", "can_execute reports insufficient_energy")
	_check(int(check["cost"]) == sim.get_command_cost("swap"), "can_execute reports cost")
	_check(not sim.execute_command("player", "swap"), "swap rejected")
	_check(not sim.execute_command("player", "terrain", "water"), "terrain rejected")
	var evs := _drain(sim)
	_check(_find(evs, "command_rejected", {"reason": "insufficient_energy"}).size() == 2, "two command_rejected insufficient_energy")
	_check(_find(evs, "energy_changed").is_empty() and _find(evs, "command_executed").is_empty(), "no energy change on reject")
	_check(int(sim.energy["player"]) == 0, "energy unchanged")
	_check(sim.active["player"] == active_before and sim.terrain == "neutral", "state unchanged")
	_check(is_zero_approx(float(sim.cooldowns["player"]["swap"])) and is_zero_approx(float(sim.cooldowns["player"]["terrain"])), "no cooldown on reject")


func _test_swap_and_cooldown() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d))
	_settle(sim)
	_drain(sim)
	var old_id: String = sim.active["player"]
	var old_unit = sim.units[old_id]
	old_unit.hp = old_unit.max_hp - 7
	var cost: int = sim.get_command_cost("swap")
	_check(sim.execute_command("player", "swap"), "swap executes")
	var evs := _drain(sim)
	var new_id: String = sim.active["player"]
	var new_unit = sim.get_active_unit("player")
	_check(new_id != old_id and new_id != "", "active changed")
	_check(old_unit.state == "benched" and old_unit.hp == old_unit.max_hp - 7, "benched unit keeps HP")
	_check(new_unit.state == "entering", "new unit entering")
	_check(new_unit.position.distance_to(sim.arena.spawn_point("player")) < 1.0, "new unit at spawn")
	_check(int(sim.energy["player"]) == 100 - cost, "energy deducted")
	_check(is_equal_approx(float(sim.cooldowns["player"]["swap"]), float(_base["commands"]["swap"]["cooldown"])), "swap cooldown started")
	var sw := _find(evs, "unit_swapped")
	_check(sw.size() == 1 and String(sw[0]["out_id"]) == old_id and String(sw[0]["in_id"]) == new_id and not bool(sw[0]["forced"]), "unit_swapped fields")
	_check(_find(evs, "command_executed", {"command": "swap", "cost": cost}).size() == 1, "command_executed")
	_check(_find(evs, "energy_changed", {"side": "player", "delta": -cost, "reason": "command"}).size() == 1, "energy_changed command")
	_check(_find(evs, "unit_spawned", {"unit_id": new_id}).size() == 1, "unit_spawned for new unit")
	# 入场期间不可行动、不可被打
	var enter_delay: float = float(_base["commands"]["swap"]["enter_delay"])
	var during: Array = []
	_step_seconds(sim, enter_delay * 0.8, during)
	_check(_find(during, "damage", {"target_id": new_id}).is_empty(), "entering unit not damaged")
	_check(_find(during, "attack_started", {"unit_id": new_id}).is_empty(), "entering unit does not act")
	_step_seconds(sim, enter_delay * 0.4)
	_check(new_unit.state != "entering", "entering ends after enter_delay")
	# 冷却中再换：拒绝且不扣
	var e_before: int = int(sim.energy["player"])
	_check(not sim.execute_command("player", "swap"), "swap during cooldown rejected")
	evs = _drain(sim)
	_check(_find(evs, "command_rejected", {"reason": "cooldown", "command": "swap"}).size() == 1, "reason cooldown")
	_check(int(sim.energy["player"]) == e_before and sim.active["player"] == new_id, "cooldown reject keeps state")
	# 冷却结束后可再换回
	_step_seconds(sim, float(_base["commands"]["swap"]["cooldown"]))
	if not sim.is_over:
		sim.energy["player"] = 100
		_check(sim.execute_command("player", "swap"), "swap after cooldown")
		_check(sim.active["player"] == old_id, "swapped back to original")


func _test_swap_in_progress() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		(d["commands"]["swap"] as Dictionary)["cooldown"] = 0.0
		_no_tactics(d))
	var check: Dictionary = sim.can_execute("player", "swap")
	_check(String(check["reason"]) == "swap_in_progress", "swap while entering -> swap_in_progress")
	_check(not sim.execute_command("player", "swap"), "rejected")
	_check(int(sim.energy["player"]) == 100, "energy kept")
	_check(not _find(_drain(sim), "command_rejected", {"reason": "swap_in_progress"}).is_empty(), "rejected event")


func _test_no_bench() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		d["teams"] = {"player": ["pikachu"], "opponent": ["charmander"]}
		_no_tactics(d))
	_settle(sim)
	_check(String(sim.can_execute("player", "swap")["reason"]) == "no_bench", "no_bench reason")
	_check(not sim.execute_command("player", "swap"), "swap rejected")
	_check(int(sim.energy["player"]) == 100, "energy kept")
	_check(sim.get_bench_units("player").is_empty(), "bench empty")
	# 后备已倒地也算 no_bench
	var sim2 = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d))
	_settle(sim2)
	var bench = sim2.get_bench_units("player")[0]
	bench.hp = 0
	bench.state = "fainted"
	_check(String(sim2.can_execute("player", "swap")["reason"]) == "no_bench", "fainted bench -> no_bench")


func _test_same_terrain() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		(d["commands"]["terrain"] as Dictionary)["cooldown"] = 0.0
		_no_tactics(d))
	_drain(sim)
	var cost: int = sim.get_command_cost("terrain", "water")
	_check(sim.execute_command("player", "terrain", "water"), "water executes")
	_check(sim.terrain == "water" and is_equal_approx(sim.terrain_time_left, float(_base["terrains"]["water"]["duration"])), "terrain set with duration")
	var evs := _drain(sim)
	_check(_find(evs, "terrain_changed", {"terrain": "water", "by_side": "player"}).size() == 1, "terrain_changed")
	_check(int(sim.energy["player"]) == 100 - cost, "terrain cost deducted")
	_check(String(sim.can_execute("player", "terrain", "water")["reason"]) == "same_terrain", "same_terrain reason")
	_check(not sim.execute_command("player", "terrain", "water"), "same terrain rejected")
	_check(int(sim.energy["player"]) == 100 - cost, "energy kept on same_terrain")
	_check(not sim.execute_command("player", "terrain", "lava"), "unknown terrain rejected")
	_check(not sim.execute_command("player", "terrain", "neutral"), "neutral not a command")
	_check(not sim.execute_command("player", "dance"), "unknown command rejected")
	evs = _drain(sim)
	_check(_find(evs, "command_rejected", {"reason": "same_terrain"}).size() == 1, "same_terrain event")
	_check(_find(evs, "command_rejected", {"reason": "unknown_command"}).size() == 3, "unknown_command events")
	# 切换到另一种地形可以
	_check(sim.execute_command("player", "terrain", "grass") and sim.terrain == "grass", "switch water -> grass")


func _test_faint_flow() -> void:
	var sim = _new_sim(3, _no_tactics)
	_settle(sim)
	_drain(sim)
	var first_id: String = sim.active["opponent"]
	sim.units[first_id].hp = 1
	var evs: Array = []
	for i in 30 * 30:
		sim.step()
		evs.append_array(_drain(sim))
		if not _find(evs, "unit_fainted", {"unit_id": first_id}).is_empty():
			break
	var fainted := _find(evs, "unit_fainted", {"unit_id": first_id})
	_check(fainted.size() == 1, "unit_fainted emitted")
	_check(sim.units[first_id].state == "fainted" and not sim.units[first_id].is_alive(), "fainted state")
	var swapped := _find(evs, "unit_swapped", {"side": "opponent", "forced": true})
	_check(swapped.size() == 1 and String(swapped[0]["out_id"]) == first_id, "forced swap after faint")
	var second_id: String = sim.active["opponent"]
	_check(second_id != first_id and second_id != "", "replacement active")
	_check(_find(evs, "energy_changed", {"side": "opponent", "reason": "command"}).is_empty(), "forced swap costs no energy")
	_check(_find(evs, "energy_changed", {"side": "opponent", "reason": "ally_fainted"}).size() == 1, "ally_fainted energy")
	_check(not sim.is_over, "battle continues with bench")
	# 最后一只倒地 -> 判负
	_settle(sim, evs)
	sim.units[second_id].hp = 1
	for i in 30 * 30:
		sim.step()
		evs.append_array(_drain(sim))
		if sim.is_over:
			break
	_check(sim.is_over and sim.winner == "player" and sim.end_reason == "knockout", "knockout win")
	_check(sim.active["opponent"] == "", "no active after wipe")
	var ended := _find(evs, "battle_ended")
	_check(ended.size() == 1 and String(ended[0]["winner"]) == "player" and String(ended[0]["reason"]) == "knockout", "battle_ended knockout")
	_check(sim.projectiles.is_empty(), "projectiles cleared at end")
	# 结束后不再推进
	var t: float = sim.elapsed
	sim.advance(1.0)
	_check(is_equal_approx(sim.elapsed, t) and _drain(sim).is_empty(), "no ticks after battle end")
	var rej: Dictionary = sim.can_execute("player", "terrain", "water")
	_check(String(rej["reason"]) == "battle_over", "battle_over reason")


func _test_time_limit() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["sim"] as Dictionary)["match_time_limit"] = 3.0
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d))
	var evs: Array = []
	_settle(sim, evs)
	sim.units[sim.active["opponent"]].hp -= 30
	_step_seconds(sim, 4.0, evs)
	_check(sim.is_over and sim.end_reason == "time_limit", "time limit ends match")
	_check(sim.winner == "player", "higher HP ratio wins on time")
	_check(_find(evs, "battle_ended", {"reason": "time_limit", "winner": "player"}).size() == 1, "battle_ended time_limit")
	_check(not sim.execute_command("player", "terrain", "water"), "command after end rejected")
	_check(not _find(_drain(sim), "command_rejected", {"reason": "battle_over"}).is_empty(), "battle_over event")
	_check(int(sim.energy["player"]) <= 100 and sim.terrain == "neutral", "state unchanged after battle_over")


func _test_terrain_damage() -> void:
	# 同种子同状态的两个 sim，只差地形；同一招对同一目标伤害不同
	var cases := [
		["water", "player", "water_gun", 1.5],
		["water", "opponent", "ember", 0.5],
		["grass", "opponent", "razor_leaf", 1.5],
	]
	for c in cases:
		var terrain_id: String = c[0]
		var atk_side: String = c[1]
		var move_id: String = c[2]
		var expected: float = c[3]
		var mutate := func(d: Dictionary) -> void:
			(d["energy"] as Dictionary)["start"] = 100
			_no_tactics(d)
			# 放大威力，让取整误差可以忽略
			(d["moves"][move_id] as Dictionary)["power"] = 60
		var a = _new_sim(11, mutate)
		var b = _new_sim(11, mutate)
		_settle(a)
		_settle(b)
		_check(b.execute_command("player", "terrain", terrain_id), "set %s" % terrain_id)
		_drain(a)
		_drain(b)
		var atk_a = a.get_active_unit(atk_side)
		var tgt_a = a.get_active_unit(a.other_side(atk_side))
		var atk_b = b.get_active_unit(atk_side)
		var tgt_b = b.get_active_unit(b.other_side(atk_side))
		tgt_a.max_hp = 100000
		tgt_a.hp = 100000
		tgt_b.max_hp = 100000
		tgt_b.hp = 100000
		a.apply_hit(atk_a, tgt_a, move_id)
		b.apply_hit(atk_b, tgt_b, move_id)
		var da := _find(_drain(a), "damage")
		var db := _find(_drain(b), "damage")
		if not _check(da.size() == 1 and db.size() == 1, "damage events for %s" % move_id):
			continue
		var na: int = int(da[0]["amount"])
		var nb: int = int(db[0]["amount"])
		_check(na != nb, "%s damage differs neutral %d vs %s %d" % [move_id, na, terrain_id, nb])
		_check(absf(float(nb) / float(na) - expected) < 0.05, "%s ratio %.3f ~ %.2f" % [move_id, float(nb) / float(na), expected])
		_check(is_equal_approx(float(db[0]["terrain_multiplier"]), expected) and is_equal_approx(float(da[0]["terrain_multiplier"]), 1.0), "terrain_multiplier field")
		_check(tgt_b.hp == 100000 - nb, "damage applied to hp")


func _setup_far_apart(sim) -> void:
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 550)
	o.position = Vector2(240, 26)


func _test_water_speed() -> void:
	var mutate := func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d)
	var a = _new_sim(5, mutate)
	var b = _new_sim(5, mutate)
	_setup_far_apart(a)
	_setup_far_apart(b)
	_check(b.execute_command("player", "terrain", "water"), "water set")
	_check(is_equal_approx(b.terrain_speed_multiplier(), float(_base["terrains"]["water"]["speed_multiplier"])), "speed multiplier")
	var pa: Vector2 = a.get_active_unit("player").position
	var pb: Vector2 = b.get_active_unit("player").position
	_step_seconds(a, 0.5)
	_step_seconds(b, 0.5)
	var ma: float = a.get_active_unit("player").position.distance_to(pa)
	var mb: float = b.get_active_unit("player").position.distance_to(pb)
	_check(ma > 1.0, "unit moves in neutral (%.1f)" % ma)
	_check(mb < ma * 0.9, "unit slower in water (%.1f vs %.1f)" % [mb, ma])
	_check(absf(mb / ma - b.terrain_speed_multiplier()) < 0.05, "water slowdown ratio %.3f" % (mb / ma))


func _test_grass_heal() -> void:
	var mutate := func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d)
	var a = _new_sim(5, mutate)
	var b = _new_sim(5, mutate)
	_setup_far_apart(a)
	_setup_far_apart(b)
	for s in [a, b]:
		for side in ["player", "opponent"]:
			var u = s.get_active_unit(side)
			u.hp = u.max_hp / 2
	_check(b.execute_command("player", "terrain", "grass"), "grass set")
	_drain(a)
	_drain(b)
	var evs_a: Array = []
	var evs_b: Array = []
	_step_seconds(a, 1.0, evs_a)
	_step_seconds(b, 1.0, evs_b)
	for side in ["player", "opponent"]:
		var ua = a.get_active_unit(side)
		var ub = b.get_active_unit(side)
		var expected: int = int(floor(float(ub.max_hp) * float(_base["terrains"]["grass"]["heal_per_second_pct"]) * 1.0))
		_check(ua.hp == ua.max_hp / 2, "%s no heal in neutral" % side)
		_check(ub.hp >= ub.max_hp / 2 + maxi(1, expected - 1), "%s heals on grass (%d -> %d)" % [side, ub.max_hp / 2, ub.hp])
		_check(not _find(evs_b, "heal", {"unit_id": ub.id}).is_empty(), "%s heal event" % side)
	_check(_find(evs_a, "heal").is_empty(), "no heal events in neutral")


func _test_terrain_expiry() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		(d["terrains"]["water"] as Dictionary)["duration"] = 2.0
		_no_tactics(d))
	_drain(sim)
	_check(sim.execute_command("player", "terrain", "water"), "water set")
	var t0: float = sim.elapsed
	var evs: Array = []
	_step_seconds(sim, 1.9, evs)
	_check(sim.terrain == "water", "still water before duration")
	_step_seconds(sim, 0.2, evs)
	_check(sim.terrain == "neutral" and is_zero_approx(sim.terrain_time_left), "back to neutral")
	var expired := _find(evs, "terrain_expired")
	_check(expired.size() == 1 and String(expired[0]["terrain"]) == "water", "terrain_expired water")
	if expired.size() == 1:
		_check(absf(float(expired[0]["time"]) - t0 - 2.0) <= 1.5 / float(sim.tick_rate), "expires after duration")
	_check(is_equal_approx(sim.terrain_speed_multiplier(), 1.0), "speed effect removed")


func _test_projectile_cancel() -> void:
	var sim = _new_sim(4, _no_tactics)
	var evs: Array = []
	var launched: Dictionary = {}
	for i in 30 * 60:
		sim.step()
		var batch := _drain(sim)
		evs.append_array(batch)
		var l := _find(batch, "projectile_launched")
		for ev in l:
			if String(ev["unit_id"]).begins_with("player"):
				launched = ev
		if not launched.is_empty():
			break
	if not _check(not launched.is_empty(), "player launched a projectile"):
		return
	var pid := String(launched["projectile_id"])
	_check(sim.projectiles.size() >= 1, "projectile in flight")
	var proj: Dictionary = {}
	for p in sim.projectiles:
		if String(p["id"]) == pid:
			proj = p
	_check(not proj.is_empty() and proj.has("velocity") and proj.has("position") and proj.has("owner_id") and proj.has("move_id") and proj.has("target_id"), "projectile dict fields")
	sim.energy["opponent"] = 100
	_check(sim.execute_command("opponent", "swap"), "opponent swaps mid-flight")
	var after := _drain(sim)
	var ended := _find(after, "projectile_ended", {"projectile_id": pid})
	_check(ended.size() == 1 and not bool(ended[0]["hit"]), "projectile ended hit=false after target swapped out")
	for p in sim.projectiles:
		_check(String(p["id"]) != pid, "cancelled projectile removed")


func _test_obstacle_navigation() -> void:
	# 双方隔着障碍：远程不能穿墙发射，但必须能绕开并最终打到对方
	var sim = _new_sim(6, _no_tactics)
	_settle(sim)
	var obs: Rect2 = sim.arena.obstacles[0]
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(obs.get_center().x, obs.end.y + p.radius + 4.0)
	o.position = Vector2(obs.get_center().x, obs.position.y - o.radius - 4.0)
	_check(not sim.arena.has_line_of_sight(p.position, o.position), "setup: no LOS")
	var evs: Array = []
	var first_damage := -1.0
	for i in 30 * 8:
		sim.step()
		var batch := _drain(sim)
		evs.append_array(batch)
		for side in ["player", "opponent"]:
			var u = sim.get_active_unit(side)
			if u != null:
				if sim.arena.is_blocked(u.position, u.radius - 0.05):
					_check(false, "%s inside obstacle at %s" % [u.id, u.position])
		if first_damage < 0.0 and not _find(batch, "damage").is_empty():
			first_damage = sim.elapsed
		if sim.is_over:
			break
	_check(first_damage > 0.0, "units find a way around obstacle and land a hit")
	for ev in _find(evs, "projectile_launched"):
		_check(sim.arena.has_line_of_sight(ev["from"], ev["to"]), "projectile launched only with LOS")


func _test_energy_sources() -> void:
	var sim = _new_sim(8, _no_tactics)
	var start: int = int(sim.energy["player"])
	var evs: Array = []
	_step_seconds(sim, 20.0, evs)
	var total := 0
	for ev in _find(evs, "energy_changed", {"side": "player"}):
		total += int(ev["delta"])
	_check(total > 0, "energy gained from combat")
	_check(start + total == int(sim.energy["player"]), "energy_changed deltas sum to energy")
	_check(not _find(evs, "energy_changed", {"reason": "hit_dealt"}).is_empty(), "hit_dealt energy")
	_check(not _find(evs, "energy_changed", {"reason": "hit_taken"}).is_empty(), "hit_taken energy")
	# 能量不会超过上限
	var sim2 = _new_sim(8, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = int(d["energy"]["max"])
		_no_tactics(d))
	_step_seconds(sim2, 10.0)
	_check(int(sim2.energy["player"]) == int(_base["energy"]["max"]), "energy capped at max")
	# windup 结束才发射：projectile_launched 时间 >= attack_started + windup
	var starts: Dictionary = {}
	for ev in evs:
		if String(ev["type"]) == "attack_started":
			starts[String(ev["unit_id"])] = ev
		elif String(ev["type"]) == "projectile_launched":
			var st: Dictionary = starts.get(String(ev["unit_id"]), {})
			if _check(not st.is_empty(), "launch preceded by attack_started"):
				_check(float(ev["time"]) - float(st["time"]) >= float(st["windup"]) - 0.5 / float(sim.tick_rate), "launch after windup")


# 测试用玩家 bot：能量够时在场 HP<40% 就换人；否则若 neutral 就改 water。
func _player_bot(sim) -> void:
	var u = sim.get_active_unit("player")
	if u == null or sim.is_over:
		return
	if u.hp_ratio() < BOT_SWAP_HP and not sim.get_bench_units("player").is_empty():
		if bool(sim.can_execute("player", "swap")["ok"]):
			sim.execute_command("player", "swap")
		return
	if sim.terrain == "neutral" and bool(sim.can_execute("player", "terrain", "water")["ok"]):
		sim.execute_command("player", "terrain", "water")


# 跑完整场，返回统计；同时做逐 tick 不变量检查。
func _play_match(rng_seed: int, use_bot: bool, cfg = null) -> Dictionary:
	var sim = BattleSim.new(cfg if cfg != null else _cfg(), rng_seed)
	var ev_log: Array = []
	var first_swap := -1.0
	var first_terrain := -1.0
	var limit := MAX_MATCH_SECONDS * 3.0
	while not sim.is_over and sim.elapsed < limit:
		if use_bot:
			_player_bot(sim)
		sim.step()
		var batch := _drain(sim)
		for ev in batch:
			ev_log.append(var_to_str(ev))
			if String(ev["type"]) == "command_executed" and String(ev["side"]) == "player":
				if String(ev["command"]) == "swap" and first_swap < 0.0:
					first_swap = float(ev["time"])
				elif String(ev["command"]) == "terrain" and first_terrain < 0.0:
					first_terrain = float(ev["time"])
			elif String(ev["type"]) == "projectile_launched":
				if not sim.arena.has_line_of_sight(ev["from"], ev["to"]):
					_check(false, "seed %d: projectile without LOS" % rng_seed)
		# 不重叠（简单分离，允许小误差）
		var p = sim.get_active_unit("player")
		var o = sim.get_active_unit("opponent")
		if p != null and o != null and p.is_on_field() and o.is_on_field():
			if p.position.distance_to(o.position) < p.radius + o.radius - 2.0:
				_check(false, "seed %d: units overlap at t=%.2f" % [rng_seed, sim.elapsed])
	var final := []
	for uid in sim.units:
		var u = sim.units[uid]
		final.append("%s:%d:%s:%s" % [uid, u.hp, u.state, u.position])
	return {
		"sim": sim,
		"over": sim.is_over,
		"winner": sim.winner,
		"reason": sim.end_reason,
		"time": sim.elapsed,
		"first_swap": first_swap,
		"first_terrain": first_terrain,
		"log": ev_log,
		"final": final,
		"energy": [sim.energy["player"], sim.energy["opponent"]],
	}


func _test_determinism() -> void:
	var a := _play_match(7, true)
	var b := _play_match(7, true)
	_check(a["log"].size() > 100, "match produced events")
	var same: bool = a["log"] == b["log"]
	if not same:
		var n: int = mini(a["log"].size(), b["log"].size())
		for i in n:
			if a["log"][i] != b["log"][i]:
				printerr("first divergence at %d:\n  %s\n  %s" % [i, a["log"][i], b["log"][i]])
				break
	_check(same, "same seed -> identical event sequence")
	_check(a["final"] == b["final"] and a["energy"] == b["energy"] and is_equal_approx(float(a["time"]), float(b["time"])), "same seed -> identical final state")
	var c := _play_match(8, true)
	_check(c["log"] != a["log"], "different seed -> different sequence")
	# advance 分帧方式不同但 tick 相同 -> 结果一致
	var s1 = BattleSim.new(_cfg(), 9)
	var s2 = BattleSim.new(_cfg(), 9)
	for i in 300:
		s1.advance(1.0 / 60.0)
	var ticks := int(round(s1.elapsed * float(s1.tick_rate)))
	_check(absi(ticks - 150) <= 1, "advance(1/60) x300 ~ 150 ticks (%d)" % ticks)
	for i in ticks:
		s2.step()
	var l1: Array = []
	var l2: Array = []
	for ev in s1.drain_events():
		l1.append(var_to_str(ev))
	for ev in s2.drain_events():
		l2.append(var_to_str(ev))
	_check(l1 == l2, "advance() and step() give identical events for same tick count")


func _test_opponent_tactics() -> void:
	# 低血量换人
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100)
	_settle(sim)
	_drain(sim)
	var o = sim.get_active_unit("opponent")
	var first_id: String = o.id
	o.hp = int(float(o.max_hp) * float(_base["tactics"]["swap_hp_threshold"]) * 0.5)
	var evs: Array = []
	_step_seconds(sim, float(_base["tactics"]["decision_interval"]) + 0.1, evs)
	_check(_find(evs, "command_executed", {"side": "opponent", "command": "swap"}).size() == 1, "opponent swaps at low HP")
	_check(sim.active["opponent"] != first_id, "opponent active changed")
	# 有利地形：bulbasaur 在场时改 grass
	_settle(sim, evs)
	sim.energy["opponent"] = 100
	var active_type: String = sim.get_active_unit("opponent").type
	evs.clear()
	_step_seconds(sim, float(_base["tactics"]["decision_interval"]) + 0.1, evs)
	var tc := _find(evs, "terrain_changed", {"by_side": "opponent"})
	_check(active_type == "grass", "setup: opponent bench is a grass unit")
	_check(tc.size() == 1 and String(tc[0]["terrain"]) == "grass", "opponent picks grass for grass unit")
	# 已不是 neutral 时不再改地形
	evs.clear()
	sim.energy["opponent"] = 100
	_step_seconds(sim, float(_base["tactics"]["decision_interval"]) * 2.0 + 0.1, evs)
	_check(_find(evs, "terrain_changed", {"by_side": "opponent"}).is_empty() or sim.terrain == "neutral", "no terrain spam while non-neutral")
	# 关闭开关后不再下指令
	var sim2 = _new_sim(2, func(d: Dictionary) -> void:
		(d["energy"] as Dictionary)["start"] = 100
		_no_tactics(d))
	var evs2: Array = []
	_step_seconds(sim2, 10.0, evs2)
	_check(_find(evs2, "command_executed", {"side": "opponent"}).is_empty(), "opponent_enabled=false disables tactics")
	_check(_find(evs2, "command_rejected", {"side": "opponent"}).is_empty(), "tactics never spams rejected commands")


func _test_balance() -> void:
	var bot_rows: Array = []
	var idle_rows: Array = []
	for s in range(1, BALANCE_SEEDS + 1):
		bot_rows.append(_play_match(s, true))
		idle_rows.append(_play_match(s, false))
	print("")
	print("BALANCE  seed | bot: time winner reason swap@ terrain@ | no-input: time winner reason")
	var bot_wins := {"player": 0, "opponent": 0, "draw": 0}
	var idle_wins := {"player": 0, "opponent": 0, "draw": 0}
	var bot_both := 0
	var bot_swap := 0
	var bot_terrain := 0
	var times: Array = []
	var idle_times: Array = []
	for i in BALANCE_SEEDS:
		var b: Dictionary = bot_rows[i]
		var n: Dictionary = idle_rows[i]
		print("BALANCE  %4d | %6.1f %-8s %-10s %6.1f %6.1f | %6.1f %-8s %s" % [
			i + 1, b["time"], b["winner"], b["reason"], b["first_swap"], b["first_terrain"],
			n["time"], n["winner"], n["reason"]])
		for row in [b, n]:
			var t: float = row["time"]
			_check(bool(row["over"]), "seed %d ends" % (i + 1))
			_check(t >= MIN_MATCH_SECONDS and t <= MAX_MATCH_SECONDS, "seed %d duration %.1f in [%.0f, %.0f]" % [i + 1, t, MIN_MATCH_SECONDS, MAX_MATCH_SECONDS])
		bot_wins[b["winner"]] = int(bot_wins[b["winner"]]) + 1
		idle_wins[n["winner"]] = int(idle_wins[n["winner"]]) + 1
		times.append(b["time"])
		idle_times.append(n["time"])
		var sw: bool = float(b["first_swap"]) >= 0.0 and float(b["first_swap"]) <= BOT_DEADLINE
		var te: bool = float(b["first_terrain"]) >= 0.0 and float(b["first_terrain"]) <= BOT_DEADLINE
		bot_swap += 1 if sw else 0
		bot_terrain += 1 if te else 0
		bot_both += 1 if (sw and te) else 0
	times.sort()
	idle_times.sort()
	print("BALANCE  bot      : wins P/O/D = %d/%d/%d, duration min/median/max = %.1f/%.1f/%.1f s" % [
		bot_wins["player"], bot_wins["opponent"], bot_wins["draw"], times[0], times[times.size() / 2], times[-1]])
	print("BALANCE  no-input : wins P/O/D = %d/%d/%d, duration min/median/max = %.1f/%.1f/%.1f s" % [
		idle_wins["player"], idle_wins["opponent"], idle_wins["draw"], idle_times[0], idle_times[idle_times.size() / 2], idle_times[-1]])
	print("BALANCE  bot within %.0fs: swap %d/%d, terrain %d/%d, both %d/%d" % [BOT_DEADLINE, bot_swap, BALANCE_SEEDS, bot_terrain, BALANCE_SEEDS, bot_both, BALANCE_SEEDS])
	print("")
	_check(bot_both * 2 > BALANCE_SEEDS, "bot swaps and changes terrain within %ds in most seeds (%d/%d)" % [int(BOT_DEADLINE), bot_both, BALANCE_SEEDS])
	_check(int(bot_wins["player"]) < BALANCE_SEEDS and int(bot_wins["opponent"]) < BALANCE_SEEDS, "bot win rate not one-sided")
	_check(int(bot_wins["player"]) > int(idle_wins["player"]) or int(idle_wins["player"]) == BALANCE_SEEDS, "playing commands helps the player")


func _test_all_events_seen() -> void:
	for type in EVENT_FIELDS:
		_check(_seen_types.has(type), "event type %s observed" % type)
