extends RefCounted

# 画面 / HUD 开发用的 v2 mock sim：鸭子类型模拟 docs/battle_contract.md（v2）中 BattleSim 的公开字段与方法。
# 不是战斗规则实现：单位按路点走位、用小技能互相攻击（非追踪投射物，真实碰撞障碍 / 边界 / 敌方单位），
# 精灵球 / 抽牌 / 绝招蓄力按配置粗略推进，出牌走契约中的校验、拒绝原因与事件。
# 开关：
#   auto_battle       单位自动走位与攻击（false 时只推进时间、资源与预警）
#   scripted          演示脚本：双方每 demo_cycle 秒按时间点出牌（地形 / 护盾 / 绝招 / 换人 / 取消）
#   natural_resources 精灵球与抽牌自然增长、绝招自然蓄力
#   opponent_script   [{time, def_id, target}]：相对开局秒数，对手按时打出（缺卡缺球时自动补齐）
# 测试辅助：give_card / grant_signature / set_pokeballs / force_end。

const TICK_RATE := 30
const ROAM_SPEED := 95.0
const ON_FIELD := ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt", "channeling"]
const SIDES: Array[String] = ["player", "opponent"]

var config = null
var arena = null
var tick_rate: int = TICK_RATE
var tick: int = 0
var elapsed: float = 0.0
var units: Dictionary = {}
var teams: Dictionary = {"player": [], "opponent": []}
var active: Dictionary = {"player": "", "opponent": ""}
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
var projectiles: Array = []
var telegraphs: Array = []
var is_over: bool = false
var winner: String = ""
var end_reason: String = ""

var auto_battle: bool = true
var scripted: bool = true
var natural_resources: bool = true
var damage_scale: float = 0.1       # 小技能每击约扣目标最大 HP 的比例
var signature_damage_scale: float = 0.3
var demo_cycle: float = 16.0
var opponent_script: Array = []

var _events: Array = []
var _acc: float = 0.0
var _start_elapsed: float = 0.0
var _next_projectile: int = 1
var _next_telegraph: int = 1
var _brains: Dictionary = {}
var _script_done: Dictionary = {}
var _heal_acc: float = 0.0
var _pending_swaps: Array = []
var _cancel_swap_at: float = -1.0
var _sides: Dictionary = {}          # side -> {pokeballs, pokeball_progress, draw_progress, hand, next_card, tactics}
var _rng := RandomNumberGenerator.new()


class MockConfig extends RefCounted:
	var data: Dictionary = {}

	func section(name: String) -> Dictionary:
		var v: Variant = data.get(name, {})
		return v as Dictionary if v is Dictionary else {}

	func creature(id: String) -> Dictionary:
		var v: Variant = section("creatures").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func move(id: String) -> Dictionary:
		var v: Variant = section("moves").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func terrain(id: String) -> Dictionary:
		var v: Variant = section("terrains").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func card(id: String) -> Dictionary:
		var v: Variant = section("cards").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func type_multiplier(atk: String, def: String) -> float:
		var row: Variant = section("type_chart").get(atk, {})
		if row is Dictionary:
			return float((row as Dictionary).get(def, 1.0))
		return 1.0


class MockUnit extends RefCounted:
	var id: String = ""
	var side: String = ""
	var slot: int = 0
	var creature_id: String = ""
	var display_name: String = ""
	var type: String = "normal"
	var max_hp: int = 100
	var hp: int = 100
	var attack: float = 10.0
	var defense: float = 10.0
	var speed: float = 80.0
	var radius: float = 18.0
	var preferred_range: float = 140.0
	var move_ids: Array[String] = []
	var position: Vector2 = Vector2.ZERO
	var facing: Vector2 = Vector2.DOWN
	var velocity: Vector2 = Vector2.ZERO
	var state: String = "benched"
	var target_id: String = ""
	var current_move_id: String = ""
	var action_time_left: float = 0.0
	var move_cooldowns: Dictionary = {}
	var signature_move_id: String = ""
	var signature_charge: float = 0.0
	var signature_cooldown: float = 0.0
	var shield_time_left: float = 0.0

	func is_alive() -> bool:
		return hp > 0

	func is_on_field() -> bool:
		return ON_FIELD.has(state)

	func is_targetable() -> bool:
		return is_alive() and is_on_field() and state != "entering"

	func hp_ratio() -> float:
		return float(hp) / float(maxi(1, max_hp))


func _init(rng_seed: int = 1, start_elapsed: float = 0.0, config_data: Dictionary = {}) -> void:
	_rng.seed = rng_seed
	config = MockConfig.new()
	var d: Dictionary = config_data
	if d.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_config.json"))
		if parsed is Dictionary:
			d = parsed
	config.data = d
	elapsed = start_elapsed
	_start_elapsed = start_elapsed
	var team_cfg: Dictionary = config.section("teams")
	var spawns: Dictionary = config.section("arena").get("spawns", {})
	var balls: Dictionary = config.section("resources").get("pokeballs", {})
	for side: String in SIDES:
		_sides[side] = {
			"pokeballs": int(balls.get("start", 2)), "pokeball_progress": 0.0, "draw_progress": 0.0,
			"hand": [], "next_card": 1, "tactics": true,
		}
		var roster: Array = team_cfg.get(side, [])
		var sp: Array = spawns.get(side, [240, 300])
		for i in roster.size():
			var cid: String = str(roster[i])
			var c: Dictionary = config.creature(cid)
			var u := MockUnit.new()
			u.id = "%s_%d" % [side, i]
			u.side = side
			u.slot = i
			u.creature_id = cid
			u.display_name = str(c.get("display_name", cid))
			u.type = str(c.get("type", "normal"))
			u.max_hp = int(c.get("max_hp", 100))
			u.hp = u.max_hp
			u.attack = float(c.get("attack", 10))
			u.defense = float(c.get("defense", 10))
			u.speed = float(c.get("speed", 80))
			u.radius = float(c.get("radius", 18))
			u.preferred_range = float(c.get("preferred_range", 140))
			u.signature_move_id = str(c.get("signature", ""))
			for m in c.get("moves", []):
				u.move_ids.append(str(m))
			u.position = Vector2(float(sp[0]), float(sp[1]))
			u.facing = Vector2.UP if side == "player" else Vector2.DOWN
			units[u.id] = u
			(teams[side] as Array).append(u.id)
			_brains[u.id] = {"mode": "roam", "timer": 0.6 + 0.3 * i + (0.0 if side == "player" else 0.5), "wp": i * 2, "move_idx": 0}
	_emit({"type": "battle_started"})
	for side: String in SIDES:
		_send_in(side, str((teams[side] as Array)[0]))
	var draw_cfg: Dictionary = config.section("resources").get("draw", {})
	for side: String in SIDES:
		for _k in int(draw_cfg.get("start_hand", 2)):
			_draw_card(side, "start")


# ---------------------------------------------------------------- 契约接口

func advance(delta: float) -> void:
	_acc += delta
	var step_dt := 1.0 / float(tick_rate)
	var n := 0
	while _acc >= step_dt and n < 10:
		_acc -= step_dt
		step()
		n += 1
	if n >= 10:
		_acc = 0.0


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func get_active_unit(side: String):
	var uid: String = str(active.get(side, ""))
	return units.get(uid) if uid != "" else null


func get_bench_units(side: String) -> Array:
	var out: Array = []
	for uid in teams.get(side, []):
		var u: MockUnit = units[uid]
		if str(uid) != str(active.get(side, "")) and u.is_alive() and u.state == "benched":
			out.append(u)
	return out


func other_side(side: String) -> String:
	return "opponent" if side == "player" else "player"


func get_swap_target(side: String) -> String:
	var bench := get_bench_units(side)
	return (bench[0] as MockUnit).id if not bench.is_empty() else ""


func set_tactics_enabled(side: String, enabled: bool) -> void:
	(_sides[side] as Dictionary)["tactics"] = enabled


func get_side_state(side: String) -> Dictionary:
	var s: Dictionary = _sides.get(side, {})
	return {
		"pokeballs": int(s.get("pokeballs", 0)),
		"pokeball_progress": float(s.get("pokeball_progress", 0.0)),
		"draw_progress": float(s.get("draw_progress", 0.0)),
		"hand_count": _normal_count(side),
	}


func get_hand(side: String) -> Array:
	var s: Dictionary = _sides.get(side, {})
	var hand: Array = s.get("hand", [])
	return hand.duplicate(true)


func get_card_cost(card_id: String, side: String) -> int:
	var c := _find_card(side, card_id)
	if c.is_empty():
		return 0
	return int(config.card(str(c["def_id"])).get("cost", 0))


func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	var cost := get_card_cost(card_id, side)
	var res := {"ok": false, "reason": "", "cost": cost}
	if is_over:
		res["reason"] = "battle_over"
		return res
	var c := _find_card(side, card_id)
	if c.is_empty():
		res["reason"] = "card_not_in_hand"
		return res
	if config.card(str(c["def_id"])).is_empty():
		res["reason"] = "unknown_card"
		return res
	var reason := ""
	match str(c["kind"]):
		"swap":
			if _swap_in_progress(side):
				reason = "swap_in_progress"
			elif get_bench_units(side).is_empty():
				reason = "no_bench"
			elif target.has("unit_id"):
				var tu = units.get(str(target["unit_id"]))
				if tu == null or tu.side != side or tu.state != "benched" or not tu.is_alive():
					reason = "invalid_target"
		"shield":
			var act = get_active_unit(side)
			if act == null or not act.is_on_field():
				reason = "invalid_target"
			elif target.has("unit_id") and str(target["unit_id"]) != act.id:
				reason = "invalid_target"
		"terrain":
			if str(c["arg"]) == terrain:
				reason = "same_terrain"
		"signature":
			var owner: MockUnit = units.get(str(c["unit_id"]))
			if owner == null or str(active.get(side, "")) != owner.id or not owner.is_on_field():
				reason = "owner_not_active"
			elif owner.state == "entering" or owner.state == "channeling":
				reason = "unit_busy"
			elif owner.signature_cooldown > 0.0:
				reason = "signature_cooldown"
			elif not (target.get("point") is Vector2):
				reason = "invalid_target"
	if reason == "" and int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		reason = "insufficient_pokeballs"
	res["reason"] = reason
	res["ok"] = reason == ""
	return res


func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	var check := can_play_card(side, card_id, target)
	if not bool(check["ok"]):
		_emit({"type": "card_rejected", "side": side, "card_id": card_id, "reason": str(check["reason"])})
		return false
	var c := _find_card(side, card_id)
	var s: Dictionary = _sides[side]
	var cost: int = int(check["cost"])
	(s["hand"] as Array).erase(c)
	if cost > 0:
		s["pokeballs"] = int(s["pokeballs"]) - cost
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": int(s["pokeballs"]), "delta": -cost, "reason": "card"})
	var kind: String = str(c["kind"])
	var tgt := target.duplicate()
	if kind == "swap" and not tgt.has("unit_id"):
		tgt["unit_id"] = get_swap_target(side)
	if kind == "shield" and not tgt.has("unit_id"):
		tgt["unit_id"] = str(active.get(side, ""))
	_emit({"type": "card_played", "side": side, "card_id": card_id, "def_id": str(c["def_id"]), "kind": kind,
		"arg": str(c["arg"]), "unit_id": str(c["unit_id"]), "target": tgt, "cost": cost})
	match kind:
		"swap":
			_voluntary_swap(side, str(tgt["unit_id"]))
		"shield":
			var u: MockUnit = units[str(tgt["unit_id"])]
			var def: Dictionary = config.card("shield")
			u.shield_time_left = float(def.get("duration", 2.0))
			_emit({"type": "shield_applied", "unit_id": u.id, "side": side, "duration": u.shield_time_left, "reduction": float(def.get("damage_reduction", 0.4))})
		"terrain":
			var tdef: Dictionary = config.terrain(str(c["arg"]))
			_set_terrain(str(c["arg"]), side, float(tdef.get("duration", 15.0)))
		"signature":
			_start_signature(units[str(c["unit_id"])], str(c["move_id"]), tgt["point"])
	return true


# ---------------------------------------------------------------- 测试辅助

func give_card(side: String, def_id: String) -> Dictionary:
	var c := _make_card(side, def_id)
	((_sides[side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "card_drawn", "side": side, "card": c.duplicate(), "reason": "natural"})
	return c


func grant_signature(unit_id: String) -> Dictionary:
	var u: MockUnit = units[unit_id]
	u.signature_charge = 1.0
	u.signature_cooldown = 0.0
	var existing := _signature_card(u)
	if not existing.is_empty():
		return existing
	var c := _make_card(u.side, "signature", u)
	((_sides[u.side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "signature_ready", "side": u.side, "unit_id": u.id, "card": c.duplicate()})
	return c


func set_pokeballs(side: String, n: int) -> void:
	var s: Dictionary = _sides[side]
	var before: int = int(s["pokeballs"])
	s["pokeballs"] = n
	if n != before:
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": n, "delta": n - before, "reason": "natural"})


func clear_hand(side: String) -> void:
	((_sides[side] as Dictionary)["hand"] as Array).clear()


func force_end(win: String, reason: String = "knockout") -> void:
	_end(win, reason)


# 跳过入场：在场单位立即可行动（测试用）
func settle() -> void:
	for side: String in SIDES:
		var u = get_active_unit(side)
		if u != null and u.state == "entering":
			u.state = "idle"
			var b: Dictionary = _brains[u.id]
			b["mode"] = "roam"
			b["timer"] = 0.5


# ---------------------------------------------------------------- 每 tick

func step() -> void:
	if is_over:
		return
	var dt := 1.0 / float(tick_rate)
	tick += 1
	elapsed += dt
	var prev: Dictionary = {}
	for uid in units:
		prev[uid] = (units[uid] as MockUnit).position
	if scripted:
		_run_demo_script()
	_run_opponent_script()
	_step_terrain(dt)
	_step_resources(dt)
	_step_telegraphs(dt)
	for uid in units:
		var u: MockUnit = units[uid]
		if u.shield_time_left > 0.0:
			u.shield_time_left = maxf(0.0, u.shield_time_left - dt)
			if u.shield_time_left <= 0.0:
				_emit({"type": "shield_expired", "unit_id": u.id, "side": u.side})
		_step_unit(u, dt)
	_step_projectiles(dt)
	var i := 0
	while i < _pending_swaps.size():
		var ps: Dictionary = _pending_swaps[i]
		if elapsed >= float(ps["time"]):
			_pending_swaps.remove_at(i)
			_forced_swap(str(ps["side"]))
		else:
			i += 1
	for uid in units:
		var u: MockUnit = units[uid]
		var p0: Vector2 = prev[uid]
		u.velocity = (u.position - p0) / dt if u.position.distance_to(p0) < 60.0 else Vector2.ZERO
	var limit: float = float(config.section("sim").get("match_time_limit", 0.0))
	if limit > 0.0 and elapsed >= limit:
		_end("draw", "time_limit")


func _emit(ev: Dictionary) -> void:
	ev["time"] = elapsed
	ev["tick"] = tick
	_events.append(ev)


# ---------------------------------------------------------------- 卡牌与资源

func _make_card(side: String, def_id: String, owner: MockUnit = null) -> Dictionary:
	var s: Dictionary = _sides[side]
	var n: int = int(s["next_card"])
	s["next_card"] = n + 1
	var def: Dictionary = config.card(def_id)
	var kind: String = str(def.get("kind", def_id))
	return {
		"card_id": "%s_c%d" % [side, n], "def_id": def_id, "kind": kind, "arg": str(def.get("arg", "")),
		"unit_id": owner.id if owner != null else "", "move_id": owner.signature_move_id if owner != null else "",
	}


func _find_card(side: String, card_id: String) -> Dictionary:
	var s: Dictionary = _sides.get(side, {})
	for c in s.get("hand", []):
		if str((c as Dictionary)["card_id"]) == card_id:
			return c
	return {}


func _signature_card(u: MockUnit) -> Dictionary:
	for c in (_sides[u.side] as Dictionary)["hand"]:
		var cd: Dictionary = c
		if str(cd["kind"]) == "signature" and str(cd["unit_id"]) == u.id:
			return cd
	return {}


func _normal_count(side: String) -> int:
	var n := 0
	for c in (_sides[side] as Dictionary)["hand"]:
		if str((c as Dictionary)["kind"]) != "signature":
			n += 1
	return n


func _draw_card(side: String, reason: String) -> void:
	var pool: Array[String] = []
	var weights: Array[float] = []
	var total := 0.0
	for def_id: String in config.section("cards"):
		var def: Dictionary = config.card(def_id)
		if not def.has("weight"):
			continue
		var w := float(def["weight"])
		if def_id == "swap" and get_bench_units(side).is_empty():
			w = 0.0
		if w <= 0.0:
			continue
		pool.append(def_id)
		weights.append(w)
		total += w
	if pool.is_empty():
		return
	var r := _rng.randf() * total
	var pick := pool[pool.size() - 1]
	for k in pool.size():
		r -= weights[k]
		if r <= 0.0:
			pick = pool[k]
			break
	var c := _make_card(side, pick)
	((_sides[side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "card_drawn", "side": side, "card": c.duplicate(), "reason": reason})


func _step_resources(dt: float) -> void:
	var res: Dictionary = config.section("resources")
	var bcfg: Dictionary = res.get("pokeballs", {})
	var dcfg: Dictionary = res.get("draw", {})
	var scfg: Dictionary = config.card("signature")
	for side: String in SIDES:
		if natural_resources:
			_add_ball_progress(side, dt / maxf(0.1, float(bcfg.get("natural_interval", 12.0))), "natural")
			_add_draw_progress(side, dt / maxf(0.1, float(dcfg.get("natural_interval", 15.0))), "natural")
		var u = get_active_unit(side)
		if u == null:
			continue
		var unit: MockUnit = u
		if unit.signature_cooldown > 0.0:
			unit.signature_cooldown = maxf(0.0, unit.signature_cooldown - dt)
		elif natural_resources and unit.is_on_field() and unit.state != "entering" and unit.signature_charge < 1.0:
			_add_signature_charge(unit, dt / maxf(0.1, float(scfg.get("charge_seconds", 30.0))))


func _add_ball_progress(side: String, amount: float, reason: String) -> void:
	var s: Dictionary = _sides[side]
	var mx: int = int(config.section("resources").get("pokeballs", {}).get("max", 5))
	if int(s["pokeballs"]) >= mx:
		s["pokeball_progress"] = 0.0
		return
	var p: float = float(s["pokeball_progress"]) + amount
	if p >= 1.0:
		p -= 1.0
		s["pokeballs"] = int(s["pokeballs"]) + 1
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": int(s["pokeballs"]), "delta": 1, "reason": reason})
		if int(s["pokeballs"]) >= mx:
			p = 0.0
	s["pokeball_progress"] = p


func _add_draw_progress(side: String, amount: float, reason: String) -> void:
	var s: Dictionary = _sides[side]
	var mx: int = int(config.section("resources").get("draw", {}).get("hand_max", 4))
	var p: float = float(s["draw_progress"]) + amount
	if p >= 1.0 and _normal_count(side) < mx:
		p -= 1.0
		_draw_card(side, reason)
	s["draw_progress"] = minf(p, 1.0)


func _add_signature_charge(u: MockUnit, amount: float) -> void:
	if u.signature_charge >= 1.0 or u.signature_move_id == "":
		return
	u.signature_charge = minf(1.0, u.signature_charge + amount)
	if u.signature_charge >= 1.0 and _signature_card(u).is_empty():
		grant_signature(u.id)


func _swap_in_progress(side: String) -> bool:
	var a = get_active_unit(side)
	return a == null or a.state == "entering"


# ---------------------------------------------------------------- 演示脚本

func _run_demo_script() -> void:
	var cycle := fmod(elapsed - _start_elapsed, demo_cycle)
	var r := int((elapsed - _start_elapsed) / demo_cycle)
	_once("p_grass_%d" % r, cycle >= 1.0, func() -> void: _force_play("player", "terrain_grass", {}))
	_once("o_shield_%d" % r, cycle >= 2.4, func() -> void: _force_play("opponent", "shield", {}))
	_once("o_sig_%d" % r, cycle >= 3.2, func() -> void: _force_signature("opponent"))
	_once("p_sig_%d" % r, cycle >= 6.0, func() -> void: _force_signature("player"))
	_once("p_swap_%d" % r, cycle >= 8.2, func() -> void: _force_play("player", "swap", {}))
	_once("o_water_%d" % r, cycle >= 9.4, func() -> void: _force_play("opponent", "terrain_water", {}))
	# 对手起手绝招后 0.6 秒换人 → 绝招取消（施放者不可行动时顺延重试到 13 秒）
	if cycle >= 10.6 and cycle < 13.0 and not _script_done.has("o_sig2_%d" % r):
		if _force_signature("opponent"):
			_script_done["o_sig2_%d" % r] = true
			_cancel_swap_at = elapsed + 0.6
	if _cancel_swap_at > 0.0 and elapsed >= _cancel_swap_at:
		_cancel_swap_at = -1.0
		var caster = get_active_unit("opponent")
		if not get_bench_units("opponent").is_empty() or caster == null or caster.state != "channeling":
			_force_play("opponent", "swap", {})
		else:
			# 没有后备可换：演示"施放者倒地 → 取消"
			var foe = get_active_unit("player")
			if foe != null:
				_apply_damage(foe, caster, "tackle", 10.0)
	_once("p_sig2_%d" % r, cycle >= 12.6, func() -> void: _force_signature("player"))
	_once("p_shield_%d" % r, cycle >= 14.2, func() -> void: _force_play("player", "shield", {}))


func _run_opponent_script() -> void:
	var rel := elapsed - _start_elapsed
	for item in opponent_script:
		var e: Dictionary = item
		if bool(e.get("done", false)) or rel < float(e.get("time", 0.0)):
			continue
		e["done"] = true
		var def_id: String = str(e.get("def_id", ""))
		if def_id == "signature":
			var _ok := _force_signature("opponent")
		else:
			var tgt: Dictionary = e.get("target", {})
			_force_play("opponent", def_id, tgt)


func _once(key: String, cond: bool, fn: Callable) -> void:
	if cond and not _script_done.has(key):
		_script_done[key] = true
		fn.call()


# 补齐卡与球后打出（演示用）
func _force_play(side: String, def_id: String, target: Dictionary) -> void:
	var card: Dictionary = {}
	for c in (_sides[side] as Dictionary)["hand"]:
		if str((c as Dictionary)["def_id"]) == def_id:
			card = c
			break
	if card.is_empty():
		card = give_card(side, def_id)
	var cost := get_card_cost(str(card["card_id"]), side)
	if int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		set_pokeballs(side, cost)
	play_card(side, str(card["card_id"]), target)


func _force_signature(side: String) -> bool:
	var u = get_active_unit(side)
	var foe = get_active_unit(other_side(side))
	if u == null or foe == null or not u.is_targetable() or u.state == "channeling" or not foe.is_on_field():
		return false
	var card := grant_signature(u.id)
	var cost := get_card_cost(str(card["card_id"]), side)
	if int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		set_pokeballs(side, cost)
	return play_card(side, str(card["card_id"]), {"point": foe.position})


# ---------------------------------------------------------------- 绝招

# 契约：circle 中心 = 目标点（超出 range 截到 range）；line 起点 = 施放者位置，方向指向目标点，长度 = range。
func _start_signature(u: MockUnit, move_id: String, point: Vector2) -> void:
	var m: Dictionary = config.move(move_id)
	var shape: String = str(m.get("shape", "circle"))
	var rng: float = float(m.get("range", 200.0))
	var to := point - u.position
	var dir := to.normalized() if to.length() > 0.001 else u.facing.normalized()
	var center := point if to.length() <= rng else u.position + dir * rng
	var windup: float = float(m.get("windup", 1.0))
	var tg := {
		"id": "t%d" % _next_telegraph, "unit_id": u.id, "side": u.side, "move_id": move_id, "shape": shape,
		"center": center if shape == "circle" else u.position + dir * rng * 0.5,
		"origin": u.position, "direction": dir,
		"radius": float(m.get("radius", 0.0)) if shape == "circle" else 0.0,
		"length": rng if shape == "line" else 0.0,
		"width": float(m.get("width", 0.0)) if shape == "line" else 0.0,
		"time_left": windup, "windup": windup,
	}
	_next_telegraph += 1
	telegraphs.append(tg)
	u.state = "channeling"
	u.facing = dir
	u.signature_charge = 0.0
	u.signature_cooldown = float(config.card("signature").get("cooldown_after_play", 0.0))
	(_brains[u.id] as Dictionary)["mode"] = "channeling"
	var ev := {"type": "signature_telegraph", "telegraph_id": tg["id"]}
	for k in ["unit_id", "side", "move_id", "shape", "center", "origin", "direction", "radius", "length", "width", "windup"]:
		ev[k] = tg[k]
	_emit(ev)


func _step_telegraphs(dt: float) -> void:
	var i := 0
	while i < telegraphs.size():
		var tg: Dictionary = telegraphs[i]
		tg["time_left"] = float(tg["time_left"]) - dt
		if float(tg["time_left"]) <= 0.0:
			telegraphs.remove_at(i)
			_resolve_signature(tg)
		else:
			i += 1


func _resolve_signature(tg: Dictionary) -> void:
	var caster: MockUnit = units[str(tg["unit_id"])]
	var hit_ids: Array = []
	for uid in units:
		var u: MockUnit = units[uid]
		if u.side == caster.side or not u.is_targetable():
			continue
		if in_telegraph(tg, u.position, u.radius):
			hit_ids.append(u.id)
	_emit({"type": "signature_resolved", "telegraph_id": tg["id"], "unit_id": caster.id, "side": caster.side, "move_id": tg["move_id"], "hit_ids": hit_ids})
	for hid in hit_ids:
		_apply_damage(caster, units[hid], str(tg["move_id"]), signature_damage_scale)
	if caster.state == "channeling":
		caster.state = "seeking"
		(_brains[caster.id] as Dictionary)["mode"] = "roam"
		(_brains[caster.id] as Dictionary)["timer"] = 0.8


func _cancel_telegraphs_of(unit_id: String, reason: String) -> void:
	var i := 0
	while i < telegraphs.size():
		var tg: Dictionary = telegraphs[i]
		if str(tg["unit_id"]) == unit_id:
			telegraphs.remove_at(i)
			_emit({"type": "signature_cancelled", "telegraph_id": tg["id"], "unit_id": unit_id, "side": tg["side"], "reason": reason})
		else:
			i += 1


static func in_telegraph(tg: Dictionary, p: Vector2, r: float) -> bool:
	if str(tg["shape"]) == "circle":
		var c: Vector2 = tg["center"]
		return p.distance_to(c) <= float(tg["radius"]) + r
	var o: Vector2 = tg["origin"]
	var d: Vector2 = tg["direction"]
	var along := (p - o).dot(d)
	if along < -r or along > float(tg["length"]) + r:
		return false
	var perp := absf((p - o).cross(d))
	return perp <= float(tg["width"]) * 0.5 + r


func _enemy_telegraph_at(u: MockUnit) -> Dictionary:
	for t in telegraphs:
		var tg: Dictionary = t
		if str(tg["side"]) != u.side and in_telegraph(tg, u.position, u.radius):
			return tg
	return {}


# ---------------------------------------------------------------- 单位

func _set_terrain(t: String, by_side: String, duration: float) -> void:
	terrain = t
	terrain_time_left = duration
	_heal_acc = 0.0
	_emit({"type": "terrain_changed", "terrain": t, "duration": duration, "by_side": by_side})


func _step_terrain(dt: float) -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= dt
	if terrain_time_left <= 0.0:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit({"type": "terrain_expired", "terrain": old})
		return
	if terrain == "grass":
		_heal_acc += dt
		if _heal_acc >= 1.0:
			_heal_acc -= 1.0
			for side: String in SIDES:
				var u = get_active_unit(side)
				if u != null and u.is_on_field() and u.hp < u.max_hp:
					var amt: int = maxi(1, roundi(u.max_hp * 0.02))
					u.hp = mini(u.max_hp, u.hp + amt)
					_emit({"type": "heal", "unit_id": u.id, "amount": amt, "hp": u.hp, "max_hp": u.max_hp})


func _send_in(side: String, uid: String) -> void:
	var u: MockUnit = units[uid]
	var spawn: Array = config.section("arena").get("spawns", {}).get(side, [240, 300])
	u.position = Vector2(float(spawn[0]), float(spawn[1]))
	u.state = "entering"
	u.action_time_left = 0.6
	u.target_id = ""
	active[side] = uid
	var b: Dictionary = _brains[uid]
	b["mode"] = "entering"
	b["timer"] = float(config.card("swap").get("enter_delay", 0.6))
	_emit({"type": "unit_spawned", "unit_id": uid, "side": side, "creature_id": u.creature_id, "position": u.position})


func _voluntary_swap(side: String, in_id: String) -> void:
	var cur: String = str(active[side])
	if in_id == "" or in_id == cur:
		return
	_cancel_telegraphs_of(cur, "swapped")
	var out: MockUnit = units[cur]
	out.state = "benched"
	out.shield_time_left = 0.0
	_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": in_id, "forced": false})
	_send_in(side, in_id)


func _forced_swap(side: String) -> void:
	var cur: String = str(active[side])
	var next := get_swap_target(side)
	if next == "":
		# 演示循环：全队倒下后复活全部
		for uid in teams[side]:
			var u: MockUnit = units[uid]
			u.hp = u.max_hp
			u.state = "benched"
		next = str((teams[side] as Array)[0])
	_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": next, "forced": true})
	_send_in(side, next)


func _waypoints(side: String) -> Array:
	if side == "player":
		return [Vector2(150, 440), Vector2(330, 400), Vector2(250, 360), Vector2(380, 470), Vector2(110, 380)]
	return [Vector2(320, 150), Vector2(150, 190), Vector2(240, 220), Vector2(100, 120), Vector2(370, 200)]


func _step_unit(u: MockUnit, dt: float) -> void:
	if not u.is_on_field():
		return
	var b: Dictionary = _brains[u.id]
	var foe = get_active_unit(other_side(u.side))
	var mode: String = str(b["mode"])
	b["timer"] = float(b["timer"]) - dt
	if foe != null and foe.is_on_field():
		u.target_id = foe.id
	if mode == "entering":
		if float(b["timer"]) <= 0.0:
			u.state = "idle"
			b["mode"] = "roam"
			b["timer"] = 0.5
			_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "idle", "target_id": u.target_id})
		return
	if mode == "channeling" or u.state == "channeling":
		return
	if not auto_battle:
		return
	# 位于敌方绝招预警内：优先移出
	var tg := _enemy_telegraph_at(u)
	if not tg.is_empty() and mode != "attacking":
		var away: Vector2
		if str(tg["shape"]) == "circle":
			away = (u.position - (tg["center"] as Vector2)).normalized()
		else:
			var d: Vector2 = tg["direction"]
			away = Vector2(-d.y, d.x)
			if (u.position - (tg["origin"] as Vector2)).dot(away) < 0.0:
				away = -away
		if away.length() < 0.1:
			away = Vector2.RIGHT
		u.position = _clamp_arena(u.position + away * ROAM_SPEED * 1.3 * dt)
		u.facing = away
		u.state = "retreating"
		return
	match mode:
		"hurt":
			if float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 0.3
				u.state = "seeking"
		"roam":
			var wps := _waypoints(u.side)
			var wp: Vector2 = wps[int(b["wp"]) % wps.size()]
			var spd := ROAM_SPEED * (0.8 if terrain == "water" else 1.0)
			var to := wp - u.position
			if to.length() < 6.0:
				b["wp"] = int(b["wp"]) + 1
			else:
				u.position += to.normalized() * minf(spd * dt, to.length())
				u.facing = to.normalized()
			u.state = "retreating" if (u.side == "player" and to.y > 0) or (u.side == "opponent" and to.y < 0) else "seeking"
			if float(b["timer"]) <= 0.0 and foe != null and foe.is_targetable():
				var mid: String = u.move_ids[int(b["move_idx"]) % u.move_ids.size()]
				b["move_idx"] = int(b["move_idx"]) + 1
				b["move"] = mid
				if str(config.move(mid).get("kind", "")) == "melee":
					b["mode"] = "approach"
					b["timer"] = 2.0
					u.state = "approaching"
				else:
					_start_attack(u, foe, mid)
		"approach":
			var m2: Dictionary = config.move(str(b["move"]))
			if foe == null or not foe.is_targetable():
				b["mode"] = "roam"
				return
			var to2: Vector2 = foe.position - u.position
			var reach: float = float(m2.get("range", 44)) + float(foe.radius) * 0.5
			u.facing = to2.normalized()
			if to2.length() <= reach or float(b["timer"]) <= 0.0:
				_start_attack(u, foe, str(b["move"]))
			else:
				u.position += to2.normalized() * ROAM_SPEED * 1.4 * dt
				u.state = "approaching"
		"attacking":
			if foe != null:
				var to3: Vector2 = foe.position - u.position
				if to3.length() > 1.0:
					u.facing = to3.normalized()
			u.action_time_left = maxf(0.0, u.action_time_left - dt)
			if float(b["timer"]) <= 0.0 and not bool(b.get("fired", false)):
				b["fired"] = true
				_resolve_attack(u, foe, str(b["move"]))
				b["timer"] = 0.25
			elif bool(b.get("fired", false)) and float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 0.6 + 0.15 * float(u.slot)
				u.state = "seeking"
				u.current_move_id = ""


func _clamp_arena(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 40.0, 440.0), clampf(p.y, 40.0, 536.0))


func _start_attack(u: MockUnit, foe, mid: String) -> void:
	var m: Dictionary = config.move(mid)
	var windup := float(m.get("windup", 0.4))
	var b: Dictionary = _brains[u.id]
	b["mode"] = "attacking"
	b["move"] = mid
	b["timer"] = windup
	b["fired"] = false
	u.state = "attacking"
	u.current_move_id = mid
	u.action_time_left = windup
	_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "attacking", "target_id": foe.id})
	_emit({"type": "attack_started", "unit_id": u.id, "target_id": foe.id, "move_id": mid, "windup": windup})


func _resolve_attack(u: MockUnit, foe, mid: String) -> void:
	if foe == null or not foe.is_targetable():
		return
	var m: Dictionary = config.move(mid)
	if str(m.get("kind", "")) == "projectile":
		# 非追踪：发射瞬间按目标位置定方向，此后不转向
		var spd := float(m.get("projectile_speed", 340))
		var dirv: Vector2 = (foe.position - u.position).normalized()
		var travel: float = float(m.get("range", 200)) * float(config.section("projectiles").get("max_travel_factor", 1.4))
		var p := {
			"id": "p%d" % _next_projectile, "move_id": mid, "owner_id": u.id, "side": u.side,
			"position": u.position + dirv * u.radius, "velocity": dirv * spd, "travel_left": travel,
		}
		_next_projectile += 1
		projectiles.append(p)
		_emit({"type": "projectile_launched", "projectile_id": p["id"], "unit_id": u.id, "target_id": foe.id, "move_id": mid,
			"side": u.side, "from": p["position"], "to": foe.position, "velocity": p["velocity"]})
	elif u.position.distance_to(foe.position) <= float(m.get("range", 44)) + foe.radius + 8.0:
		_apply_damage(u, foe, mid, damage_scale)


func _obstacle_hit(p: Vector2) -> bool:
	for o in config.section("arena").get("obstacles", []):
		var r: Array = (o as Dictionary).get("rect", [])
		if r.size() >= 4 and Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])).has_point(p):
			return true
	return false


func _step_projectiles(dt: float) -> void:
	var i := 0
	while i < projectiles.size():
		var p: Dictionary = projectiles[i]
		var vel: Vector2 = p["velocity"]
		var pos: Vector2 = (p["position"] as Vector2) + vel * dt
		p["position"] = pos
		p["travel_left"] = float(p["travel_left"]) - vel.length() * dt
		var reason := ""
		var hit_id := ""
		for uid in units:
			var u: MockUnit = units[uid]
			if u.side != str(p["side"]) and u.is_targetable() and pos.distance_to(u.position) <= u.radius + 6.0:
				reason = "unit"
				hit_id = u.id
				break
		if reason == "":
			if _obstacle_hit(pos):
				reason = "obstacle"
			elif pos.x < 0.0 or pos.y < 0.0 or pos.x > 480.0 or pos.y > 576.0:
				reason = "bounds"
			elif float(p["travel_left"]) <= 0.0:
				reason = "range"
		if reason == "":
			i += 1
			continue
		projectiles.remove_at(i)
		var ev := {"type": "projectile_ended", "projectile_id": p["id"], "position": pos, "hit": reason == "unit", "reason": reason, "move_id": p["move_id"]}
		if hit_id != "":
			ev["unit_id"] = hit_id
		_emit(ev)
		if hit_id != "":
			_apply_damage(units[str(p["owner_id"])], units[hit_id], str(p["move_id"]), damage_scale)


func _apply_damage(src: MockUnit, dst: MockUnit, mid: String, scale: float) -> void:
	if not dst.is_targetable():
		return
	var m: Dictionary = config.move(mid)
	var mtype := str(m.get("type", "normal"))
	var eff: float = config.type_multiplier(mtype, dst.type)
	var tmul: float = float(config.terrain(terrain).get("type_multiplier", {}).get(mtype, 1.0))
	var shield: float = float(config.card("shield").get("damage_reduction", 0.4)) if dst.shield_time_left > 0.0 else 0.0
	var amount: int = maxi(1, roundi(float(dst.max_hp) * scale * eff * tmul * (1.0 - shield)))
	dst.hp = maxi(0, dst.hp - amount)
	_emit({"type": "damage", "source_id": src.id, "target_id": dst.id, "move_id": mid, "amount": amount, "hp": dst.hp,
		"max_hp": dst.max_hp, "effectiveness": eff, "terrain_multiplier": tmul, "shielded": shield > 0.0})
	var bcfg: Dictionary = config.section("resources").get("pokeballs", {})
	var dcfg: Dictionary = config.section("resources").get("draw", {})
	var ratio := float(amount) / float(maxi(1, dst.max_hp))
	_add_ball_progress(dst.side, minf(float(bcfg.get("per_hit_cap", 0.35)), ratio * float(bcfg.get("on_damage_taken_per_hp_ratio", 2.0))), "damage_taken")
	_add_draw_progress(src.side, minf(float(dcfg.get("per_hit_cap", 0.35)), ratio * float(dcfg.get("on_damage_dealt_per_hp_ratio", 2.5))), "hit")
	if src.is_on_field() and str(active.get(src.side, "")) == src.id:
		var scfg: Dictionary = config.card("signature")
		_add_signature_charge(src, minf(float(scfg.get("per_hit_cap", 0.08)), ratio * float(scfg.get("on_damage_dealt_per_hp_ratio", 0.6))))
	if dst.hp <= 0:
		dst.state = "fainted"
		dst.shield_time_left = 0.0
		_cancel_telegraphs_of(dst.id, "fainted")
		_emit({"type": "unit_fainted", "unit_id": dst.id, "side": dst.side})
		_pending_swaps.append({"time": elapsed + 1.6, "side": dst.side})
	elif str((_brains[dst.id] as Dictionary)["mode"]) in ["roam", "approach"]:
		dst.state = "hurt"
		(_brains[dst.id] as Dictionary)["mode"] = "hurt"
		(_brains[dst.id] as Dictionary)["timer"] = 0.3


func _end(win: String, reason: String) -> void:
	if is_over:
		return
	is_over = true
	winner = win
	end_reason = reason
	_emit({"type": "battle_ended", "winner": win, "reason": reason})
