extends RefCounted

# UI 测试 / 演示用的 BattleSim 替身。鸭子类型实现 docs/battle_contract.md 中 BattleSim 的公开字段与方法，
# 行为是脚本化的简化版：双方在场单位按固定间隔互相扣血、按配置获得能量，命令走与契约相同的校验与事件。
# 不依赖 scripts/battle/*（并行开发中），只读取 data/battle_config.json。

const CONFIG_PATH := "res://data/battle_config.json"


class MockConfig:
	extends RefCounted
	var data: Dictionary = {}

	func _init(d: Dictionary) -> void:
		data = d

	func command(id: String) -> Dictionary:
		var d: Dictionary = data.get("commands", {}).get(id, {})
		return d

	func terrain(id: String) -> Dictionary:
		var d: Dictionary = data.get("terrains", {}).get(id, {})
		return d

	func creature(id: String) -> Dictionary:
		var d: Dictionary = data.get("creatures", {}).get(id, {})
		return d


class MockUnit:
	extends RefCounted
	var id := ""
	var side := ""
	var slot := 0
	var creature_id := ""
	var display_name := ""
	var type := ""
	var max_hp := 1
	var hp := 1
	var state := "benched"
	var position := Vector2.ZERO
	var facing := Vector2.DOWN

	func is_alive() -> bool:
		return hp > 0 and state != "fainted"

	func is_on_field() -> bool:
		return state in ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt"]

	func hp_ratio() -> float:
		return float(hp) / float(maxi(1, max_hp))


# ---- 契约公开字段
var config: MockConfig
var arena = null
var tick_rate := 30
var elapsed := 0.0
var units: Dictionary = {}
var teams: Dictionary = {}
var active: Dictionary = {}
var energy: Dictionary = {}
var cooldowns: Dictionary = {}
var terrain := "neutral"
var terrain_time_left := 0.0
var projectiles: Array = []
var is_over := false
var winner := ""

# ---- 演示参数（测试可改）
var hit_interval := 0.8
var damage_taken: Dictionary = {"player": 7, "opponent": 7}   # 每次互击时该方在场单位受到的伤害
var opponent_script: Array = []                                   # [{time, command, arg}]，time 为相对开局秒数
var auto_battle := true                                          # false 时只推进时间与冷却，不自动互击

var _events: Array = []
var _hit_timer := 0.0
var _start_elapsed := 0.0
var _rng := RandomNumberGenerator.new()


func _init(config_data: Dictionary = {}, rng_seed: int = 1, start_elapsed: float = 0.0) -> void:
	var d: Dictionary = config_data
	if d.is_empty():
		var text: String = FileAccess.get_file_as_string(CONFIG_PATH)
		var parsed = JSON.parse_string(text)
		if parsed is Dictionary:
			d = parsed
	config = MockConfig.new(d)
	_rng.seed = rng_seed
	var sim_cfg: Dictionary = d.get("sim", {})
	tick_rate = int(sim_cfg.get("tick_rate", 30))
	elapsed = start_elapsed
	_start_elapsed = start_elapsed
	var energy_cfg: Dictionary = d.get("energy", {})
	var team_cfg: Dictionary = d.get("teams", {})
	for side in ["player", "opponent"]:
		var ids: Array[String] = []
		var roster: Array = team_cfg.get(side, [])
		for i in roster.size():
			var cid: String = str(roster[i])
			var cdef: Dictionary = config.creature(cid)
			var u := MockUnit.new()
			u.id = "%s_%d" % [side, i]
			u.side = side
			u.slot = i
			u.creature_id = cid
			u.display_name = str(cdef.get("display_name", cid.to_upper()))
			u.type = str(cdef.get("type", "normal"))
			u.max_hp = int(cdef.get("max_hp", 100))
			u.hp = u.max_hp
			u.state = "idle" if i == 0 else "benched"
			units[u.id] = u
			ids.append(u.id)
		teams[side] = ids
		active[side] = ids[0] if ids.size() > 0 else ""
		energy[side] = int(energy_cfg.get("start", 0))
		cooldowns[side] = {"swap": 0.0, "terrain": 0.0}
	_emit({"type": "battle_started"})


# ---- 契约方法

func advance(delta: float) -> void:
	if is_over:
		return
	elapsed += delta
	var rel: float = elapsed - _start_elapsed
	for side in ["player", "opponent"]:
		var cds: Dictionary = cooldowns[side]
		for key in cds.keys():
			cds[key] = maxf(0.0, float(cds[key]) - delta)
	if terrain != "neutral":
		terrain_time_left -= delta
		if terrain_time_left <= 0.0:
			var old: String = terrain
			terrain = "neutral"
			terrain_time_left = 0.0
			_emit({"type": "terrain_expired", "terrain": old})
	for item in opponent_script:
		var entry: Dictionary = item
		if not bool(entry.get("done", false)) and rel >= float(entry.get("time", 0.0)):
			entry["done"] = true
			execute_command("opponent", str(entry.get("command", "")), str(entry.get("arg", "")))
	if auto_battle:
		_hit_timer += delta
		while _hit_timer >= hit_interval and not is_over:
			_hit_timer -= hit_interval
			_exchange_hits()
	var limit: float = float(config.data.get("sim", {}).get("match_time_limit", 0.0))
	if not is_over and limit > 0.0 and elapsed >= limit:
		var p: float = _team_hp_ratio("player")
		var o: float = _team_hp_ratio("opponent")
		_end("player" if p > o else ("opponent" if o > p else "draw"), "time_limit")


func step() -> void:
	advance(1.0 / float(tick_rate))


func drain_events() -> Array:
	var out: Array = _events
	_events = []
	return out


func can_execute(side: String, command: String, arg: String = "") -> Dictionary:
	var cost: int = get_command_cost(command, arg)
	var result := {"ok": false, "reason": "", "cost": cost}
	if is_over:
		result["reason"] = "battle_over"
	elif command != "swap" and command != "terrain":
		result["reason"] = "unknown_command"
	elif command == "terrain" and arg != "grass" and arg != "water":
		result["reason"] = "unknown_command"
	elif float(cooldowns[side].get(command, 0.0)) > 0.0:
		result["reason"] = "cooldown"
	elif command == "swap" and _alive_bench(side).is_empty():
		result["reason"] = "no_bench"
	elif command == "terrain" and arg == terrain:
		result["reason"] = "same_terrain"
	elif int(energy[side]) < cost:
		result["reason"] = "insufficient_energy"
	else:
		result["ok"] = true
	return result


func execute_command(side: String, command: String, arg: String = "") -> bool:
	var check: Dictionary = can_execute(side, command, arg)
	if not bool(check["ok"]):
		_emit({"type": "command_rejected", "side": side, "command": command, "arg": arg, "reason": str(check["reason"])})
		return false
	var cost: int = int(check["cost"])
	_add_energy(side, -cost, "command")
	cooldowns[side][command] = float(config.command(command).get("cooldown", 0.0))
	_emit({"type": "command_executed", "side": side, "command": command, "arg": arg, "cost": cost})
	if command == "swap":
		var next_unit: MockUnit = _alive_bench(side)[0]
		_swap_to(side, next_unit, false)
	else:
		terrain = arg
		terrain_time_left = float(config.terrain(arg).get("duration", 0.0))
		_emit({"type": "terrain_changed", "terrain": arg, "duration": terrain_time_left, "by_side": side})
	return true


func get_command_cost(command: String, _arg: String = "") -> int:
	return int(config.command(command).get("cost", 0))


func get_active_unit(side: String):
	var uid: String = str(active.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


func get_bench_units(side: String) -> Array:
	# 契约未规定是否包含已倒地单位；替身返回全部非在场单位，促使 HUD 自行过滤
	var out: Array = []
	for uid in teams.get(side, []):
		if str(uid) != str(active.get(side, "")):
			out.append(units[uid])
	return out


func other_side(side: String) -> String:
	return "opponent" if side == "player" else "player"


# ---- 内部

func _emit(ev: Dictionary) -> void:
	ev["time"] = elapsed
	_events.append(ev)


func _alive_bench(side: String) -> Array:
	var out: Array = []
	for u in get_bench_units(side):
		var unit: MockUnit = u
		if unit.is_alive():
			out.append(unit)
	return out


func _add_energy(side: String, delta: int, reason: String) -> void:
	var emax: int = int(config.data.get("energy", {}).get("max", 100))
	var before: int = int(energy[side])
	var after: int = clampi(before + delta, 0, emax)
	energy[side] = after
	if after != before:
		_emit({"type": "energy_changed", "side": side, "energy": after, "delta": after - before, "reason": reason})


func _swap_to(side: String, next_unit: MockUnit, forced: bool) -> void:
	var out_id: String = str(active.get(side, ""))
	var out_unit = units.get(out_id)
	if out_unit != null and out_unit.state != "fainted":
		out_unit.state = "benched"
	next_unit.state = "idle"
	active[side] = next_unit.id
	_emit({"type": "unit_swapped", "side": side, "out_id": out_id, "in_id": next_unit.id, "forced": forced})


func _exchange_hits() -> void:
	var energy_cfg: Dictionary = config.data.get("energy", {})
	for side in ["player", "opponent"]:
		var target = get_active_unit(side)
		var attacker = get_active_unit(other_side(side))
		if target == null or attacker == null or is_over:
			continue
		var amount: int = int(damage_taken.get(side, 5))
		target.hp = maxi(0, target.hp - amount)
		_emit({"type": "damage", "source_id": attacker.id, "target_id": target.id, "move_id": "tackle",
			"amount": amount, "hp": target.hp, "max_hp": target.max_hp, "effectiveness": 1.0, "terrain_multiplier": 1.0})
		_add_energy(other_side(side), int(energy_cfg.get("per_hit_dealt", 0)), "hit_dealt")
		_add_energy(side, int(energy_cfg.get("per_hit_taken", 0)), "hit_taken")
		if target.hp <= 0:
			_faint(side, target)


func _faint(side: String, unit: MockUnit) -> void:
	unit.state = "fainted"
	_emit({"type": "unit_fainted", "unit_id": unit.id, "side": side})
	var bench: Array = _alive_bench(side)
	if bench.is_empty():
		active[side] = ""
		_end(other_side(side), "knockout")
		return
	_add_energy(side, int(config.data.get("energy", {}).get("on_ally_fainted", 0)), "ally_fainted")
	_swap_to(side, bench[0], true)


func _team_hp_ratio(side: String) -> float:
	var total := 0.0
	for uid in teams.get(side, []):
		var u: MockUnit = units[uid]
		total += u.hp_ratio()
	return total


func _end(win: String, reason: String) -> void:
	is_over = true
	winner = win
	_emit({"type": "battle_ended", "winner": win, "reason": reason})
