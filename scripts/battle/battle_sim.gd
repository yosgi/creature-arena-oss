extends RefCounted

# 战斗模拟核心（v2）：固定步长推进、伤害/倒地/胜负、手牌与精灵球（委托 card_rules）、
# 非追踪投射物、专属绝招预警与结算、护盾、地形、事件队列与快照。
# 不依赖任何 Node / 场景树 / 贴图 / 输入 / 网络，可 headless 运行；服务端与单人共用。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const CardRules := preload("res://scripts/battle/card_rules.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")

const SIDES: Array[String] = ["player", "opponent"]
# 单次 advance 最多补的 tick 数，防止卡顿后追帧爆炸。
const MAX_CATCHUP_STEPS := 10
# 浮点累减的残差容差：低于此值的剩余时间视为 0，避免计时多出 1 tick
const TIME_EPSILON := 0.000001
# 近战结算时允许目标比出手时稍远（前摇期间目标可能移动）。
const MELEE_REACH_TOLERANCE := 1.5

var config
var arena
# 随机流（N2：隐藏信息不可由公开量推算）：
# - rng：公开流，只用于伤害浮动与单位 AI 走位，其输出体现在公开快照 / 伤害数值里。
# - draw_rng[side]：每方独立的抽牌流，输出只决定该方手牌内容，不影响任何公开状态。
# 三条流的种子都在构造时确定，且都不进入快照。
var rng := RandomNumberGenerator.new()
var draw_rng: Dictionary = {}       # side -> RandomNumberGenerator
var rules                           # CardRules：精灵球、手牌、绝招蓄力
var tick_rate: int = 30
var tick_delta: float = 1.0 / 30.0
var tick: int = 0
var elapsed: float = 0.0
var units: Dictionary = {}          # unit_id -> BattleUnit
var teams: Dictionary = {}          # side -> Array[String]（roster 顺序）
var active: Dictionary = {}         # side -> unit_id，无在场单位为 ""
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
# Dictionary: id, move_id, owner_id, side, position, velocity, travel_left（+ 内部 target_id、ended）
var projectiles: Array = []
# Dictionary: id, unit_id, side, move_id, shape, center, origin, direction, radius, length, width, time_left, windup
var telegraphs: Array = []
var is_over: bool = false
var winner: String = ""
var end_reason: String = ""

var _events: Array = []
var _accumulator: float = 0.0
var _next_projectile_id: int = 1
var _next_telegraph_id: int = 1
var _unit_ai
var _tactics: Dictionary = {}           # side -> TacticsAI
var _tactics_enabled: Dictionary = {}   # side -> bool
var _prev_positions: Dictionary = {}    # unit_id -> 上一 tick 结束时的位置


# draw_seeds：可选 {side: int}。服务端应为每方传入独立的 64 位密码学随机种子；缺省的一方用主种子派生
#（单人 / 测试，保持确定性）。所有种子都经 SHA-256 加域分隔标签派生：已知公开流种子推不出主种子，
# 也就推不出抽牌流种子。
func _init(p_config = null, rng_seed: int = 1, draw_seeds: Dictionary = {}) -> void:
	config = p_config if p_config != null else BattleConfig.load_default()
	rng.seed = derive_seed(rng_seed, "public")
	for side in SIDES:
		var r := RandomNumberGenerator.new()
		var src: Variant = draw_seeds.get(side)
		if typeof(src) == TYPE_INT:
			r.seed = derive_seed(int(src), "draw:" + side)
		else:
			if src != null:
				push_error("BattleSim: draw_seeds.%s must be int, got %s; falling back to master seed" % [side, type_string(typeof(src))])
			r.seed = derive_seed(rng_seed, "draw:" + side)
		draw_rng[side] = r
	tick_rate = maxi(1, config.get_int("sim", "tick_rate", 30))
	tick_delta = 1.0 / float(tick_rate)
	arena = BattleArena.new()
	arena.setup(config.section("arena"))
	rules = CardRules.new()
	rules.setup(self)
	_unit_ai = UnitAI.new()
	for side in SIDES:
		_tactics[side] = TacticsAI.new(side)
	_tactics_enabled["player"] = false
	_tactics_enabled["opponent"] = bool(config.section("tactics").get("opponent_enabled", true))
	var team_cfg: Dictionary = config.section("teams")
	for side in SIDES:
		active[side] = ""
		var roster: Array[String] = []
		var ids: Variant = team_cfg.get(side, [])
		if ids is Array:
			var slot := 0
			for creature_id in ids:
				var cid := String(creature_id)
				var u := BattleUnit.new()
				u.setup("%s_%d" % [side, slot], side, slot, cid, config.creature(cid))
				u.position = arena.push_out(arena.spawn_point(side), u.radius)
				units[u.id] = u
				_prev_positions[u.id] = u.position
				roster.append(u.id)
				slot += 1
		teams[side] = roster
	_emit("battle_started", {})
	for side in SIDES:
		var first := pick_swap_target(side, "")
		if first != "":
			_send_in(side, first)
	rules.deal_start_hands(self)
	# 开局就有一方无可用单位时直接结算
	_check_end()


# SHA-256("creature-arena/rng/v1" | label | seed 的 8 字节小端) 取前 8 字节作为 64 位种子。
static func derive_seed(seed_value: int, label: String) -> int:
	var buf := PackedByteArray()
	buf.append_array(("creature-arena/rng/v1|%s|" % label).to_utf8_buffer())
	var tail := PackedByteArray()
	tail.resize(8)
	tail.encode_s64(0, seed_value)
	buf.append_array(tail)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf)
	var digest := ctx.finish()
	return digest.decode_s64(0)


# ---------------------------------------------------------------- 时间推进

func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= tick_delta and steps < MAX_CATCHUP_STEPS:
		step()
		_accumulator -= tick_delta
		steps += 1
	if _accumulator >= tick_delta:
		# 超过追帧上限：丢弃积压时间
		_accumulator = 0.0


func step() -> void:
	if is_over:
		return
	tick += 1
	elapsed += tick_delta
	_tick_terrain()
	_tick_shields()
	rules.tick(self, tick_delta)
	for side in SIDES:
		if bool(_tactics_enabled.get(side, false)) and not is_over:
			_tactics[side].update(self, tick_delta)
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_on_field() and not is_over:
			_unit_ai.update(self, u, tick_delta)
	_separate_units()
	_update_projectiles()
	_update_telegraphs()
	_apply_terrain_heal()
	_update_velocities()
	_check_end()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


# ---------------------------------------------------------------- 查询

func get_active_unit(side: String):
	var uid: String = String(active.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


# 本方可换上的后备：非在场且处于 benched（存活）的单位，按 roster 顺序。
func get_bench_units(side: String) -> Array:
	var out: Array = []
	var roster: Array = teams.get(side, [])
	for uid in roster:
		if uid == String(active.get(side, "")):
			continue
		var u = units.get(uid)
		if u != null and u.state == "benched" and u.is_alive():
			out.append(u)
	return out


func other_side(side: String) -> String:
	return "opponent" if side == "player" else "player"


func terrain_speed_multiplier() -> float:
	return float(config.terrain(terrain).get("speed_multiplier", 1.0))


# 不带目标的 swap 将换上的单位 id（HUD 预告用）；无可换时返回 ""。
func get_swap_target(side: String) -> String:
	return pick_swap_target(side, "")


func side_has_alive(side: String) -> bool:
	for uid in teams.get(side, []):
		var u = units.get(uid)
		if u != null and u.is_alive():
			return true
	return false


# 战术 AI 开关：默认 player 关、opponent 按 tactics.opponent_enabled；双人模式由调用方关闭两侧。
func set_tactics_enabled(side: String, enabled: bool) -> void:
	if SIDES.has(side):
		_tactics_enabled[side] = enabled


func is_tactics_enabled(side: String) -> bool:
	return bool(_tactics_enabled.get(side, false))


# ---------------------------------------------------------------- 手牌（委托 card_rules）

func get_side_state(side: String) -> Dictionary:
	return rules.get_side_state(side)


func get_hand(side: String) -> Array:
	return rules.get_hand(side)


func get_card_cost(card_id: String, side: String) -> int:
	return rules.get_card_cost(self, card_id, side)


func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	return rules.can_play(self, side, card_id, target)


# 校验通过才扣球并生效；失败发 card_rejected，状态不变。
func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	return rules.play(self, side, card_id, target)


# ---------------------------------------------------------------- 卡牌生效（供 card_rules 调用）

# arg 为空：按 roster 顺序从当前在场的下一个开始找第一个存活后备；
# arg 为单位 id：必须是本方存活后备。找不到返回 ""。
func pick_swap_target(side: String, arg: String) -> String:
	var roster: Array = teams.get(side, [])
	var cur_id := String(active.get(side, ""))
	if arg != "":
		if not units.has(arg):
			return ""
		var u = units[arg]
		if u.side == side and arg != cur_id and u.state == "benched" and u.is_alive():
			return arg
		return ""
	if roster.is_empty():
		return ""
	var start := roster.find(cur_id) + 1
	for i in roster.size():
		var uid: String = roster[(start + i) % roster.size()]
		if uid == cur_id:
			continue
		var c = units[uid]
		if c.state == "benched" and c.is_alive():
			return uid
	return ""


# 换人：换下的单位取消正在施放的绝招、清护盾、回到后备（保留 HP 与绝招蓄力）。
func swap_in(side: String, in_id: String, forced: bool) -> void:
	var out_id := String(active.get(side, ""))
	var out_u = units.get(out_id) if out_id != "" else null
	if out_u != null and out_u.is_alive():
		if out_u.state == "channeling":
			cancel_signature(out_u, "swapped")
		_clear_shield(out_u)
		out_u.current_move_id = ""
		out_u.action_time_left = 0.0
		out_u.heal_carry = 0.0
		out_u.velocity = Vector2.ZERO
		set_unit_state(out_u, "benched", "")
	if out_id != "":
		_unit_ai.forget(out_id)
	_emit("unit_swapped", {"side": side, "out_id": out_id, "in_id": in_id, "forced": forced})
	_send_in(side, in_id)


# 新单位在本方出生点入场，enter_delay 秒内为 entering（不可行动、不可被打）。
func _send_in(side: String, unit_id: String) -> void:
	var u = units[unit_id]
	active[side] = unit_id
	u.position = arena.push_out(arena.spawn_point(side), u.radius)
	_prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = Vector2.UP if side == "player" else Vector2.DOWN
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.card("swap").get("enter_delay", 0.0))
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position})
	set_unit_state(u, "entering", "")


# 护盾不叠加：再次施加只刷新剩余时间与减伤比例。
func apply_shield(u, duration: float, reduction: float) -> void:
	u.shield_time_left = duration
	u.shield_reduction = clampf(reduction, 0.0, 1.0)
	_emit("shield_applied", {"unit_id": u.id, "side": u.side, "duration": duration, "reduction": u.shield_reduction})


func _clear_shield(u) -> void:
	if not u.has_shield():
		u.shield_time_left = 0.0
		return
	u.shield_time_left = 0.0
	_emit("shield_expired", {"unit_id": u.id, "side": u.side})


func set_terrain(terrain_id: String, by_side: String) -> void:
	terrain = terrain_id
	terrain_time_left = float(config.terrain(terrain_id).get("duration", 0.0))
	for uid in units:
		units[uid].heal_carry = 0.0
	_emit("terrain_changed", {"terrain": terrain, "duration": terrain_time_left, "by_side": by_side})


# 打出绝招：以目标点确定预警区域（打出瞬间固定），施放者进入 channeling（打断进行中的前摇）。
func start_signature(u, move_id: String, point: Vector2) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var shape := String(mv.get("shape", "circle"))
	var max_range: float = float(mv.get("range", 0.0))
	var windup: float = float(mv.get("windup", 0.0))
	var origin: Vector2 = u.position
	var to_point: Vector2 = point - origin
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	var center: Vector2
	var radius := 0.0
	var length := 0.0
	var width := 0.0
	if shape == "line":
		length = max_range
		width = float(mv.get("width", 0.0))
		center = origin + dir * length * 0.5
	else:
		shape = "circle"
		radius = float(mv.get("radius", 0.0))
		length = minf(to_point.length(), max_range)
		center = origin + dir * length
	var tid := "tele_%d" % _next_telegraph_id
	_next_telegraph_id += 1
	var tele := {
		"id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"time_left": windup,
		"windup": windup,
	}
	telegraphs.append(tele)
	u.current_move_id = move_id
	u.action_time_left = windup
	u.facing = dir
	set_unit_state(u, "channeling", "")
	_emit("signature_telegraph", {
		"telegraph_id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"windup": windup,
	})
	return tele


# 施放者倒地 / 下场：取消其预警（卡已消耗）。
func cancel_signature(u, reason: String) -> void:
	var keep: Array = []
	for t in telegraphs:
		if String(t["unit_id"]) == u.id:
			_emit("signature_cancelled", {"telegraph_id": String(t["id"]), "unit_id": u.id, "side": u.side, "reason": reason})
		else:
			keep.append(t)
	telegraphs = keep
	u.current_move_id = ""
	u.action_time_left = 0.0


# 半径为 r 的圆与预警区域的重叠深度：> 0 表示在区域内（line 视为两端圆头的胶囊）。
static func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
	if String(tele.get("shape", "circle")) == "line":
		var origin: Vector2 = tele["origin"]
		var dir: Vector2 = tele["direction"]
		var s := clampf((pos - origin).dot(dir), 0.0, float(tele["length"]))
		var closest: Vector2 = origin + dir * s
		return float(tele["width"]) * 0.5 + r - pos.distance_to(closest)
	var center: Vector2 = tele["center"]
	return float(tele["radius"]) + r - pos.distance_to(center)


# ---------------------------------------------------------------- 供 AI 调用

# 状态或目标变化时才发 ai_state_changed。
func set_unit_state(u, new_state: String, target_id: String) -> void:
	if u.state == new_state and u.target_id == target_id:
		return
	u.state = new_state
	u.target_id = target_id
	_emit("ai_state_changed", {"unit_id": u.id, "state": new_state, "target_id": target_id})


func emit_event(type: String, fields: Dictionary) -> void:
	_emit(type, fields)


# 前摇结束：近战直接结算，远程发射投射物。目标已离场/倒地/入场保护则落空。
func resolve_attack(u) -> void:
	var move_id: String = u.current_move_id
	if move_id == "":
		return
	var mv: Dictionary = config.move(move_id)
	var target = units.get(u.target_id) if u.target_id != "" else null
	if target == null or not target.is_targetable():
		return
	if String(mv.get("kind", "melee")) == "projectile":
		_launch_projectile(u, target, move_id, mv)
	else:
		var edge: float = u.position.distance_to(target.position) - u.radius - target.radius
		if edge <= float(mv.get("range", 0.0)) * MELEE_REACH_TOLERANCE:
			apply_hit(u, target, move_id)


# 非追踪：发射瞬间按 aim_lead 预判瞄准点定方向，之后直线飞行。
func _launch_projectile(u, target, move_id: String, mv: Dictionary) -> void:
	var speed: float = maxf(1.0, float(mv.get("projectile_speed", 300.0)))
	var lead: float = clampf(config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var aim: Vector2 = target.position
	if lead > 0.0:
		var flight: float = u.position.distance_to(target.position) / speed
		aim = target.position + target.velocity * flight * lead
	var dir: Vector2 = aim - u.position
	dir = dir.normalized() if dir.length_squared() > 0.000001 else u.facing
	var from: Vector2 = u.position + dir * u.radius
	var pid := "proj_%d" % _next_projectile_id
	_next_projectile_id += 1
	var vel: Vector2 = dir * speed
	projectiles.append({
		"id": pid,
		"move_id": move_id,
		"owner_id": u.id,
		"side": u.side,
		"position": from,
		"velocity": vel,
		"travel_left": float(mv.get("range", 0.0)) * config.get_float("projectiles", "max_travel_factor", 1.0),
		"target_id": target.id,
		"ended": false,
	})
	_emit("projectile_launched", {
		"projectile_id": pid,
		"unit_id": u.id,
		"target_id": target.id,
		"move_id": move_id,
		"side": u.side,
		"from": from,
		"to": aim,
		"velocity": vel,
	})


# 伤害公式：power × attack / defense × 属性相克 × 地形倍率 × (1 − 护盾) × rng(1 ± variance)，取整，下限 damage.min。
func compute_damage(attacker, target, move_id: String) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var mtype := String(mv.get("type", "normal"))
	var effectiveness: float = config.type_multiplier(mtype, target.type)
	var terrain_mult: float = config.terrain_type_multiplier(terrain, mtype)
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var variance: float = config.get_float("damage", "variance", 0.0)
	var roll: float = rng.randf_range(1.0 - variance, 1.0 + variance)
	var raw: float = float(mv.get("power", 0.0)) * float(attacker.attack) / float(target.defense) * effectiveness * terrain_mult * shield_mult * roll
	var amount := maxi(config.get_int("damage", "min", 1), int(round(raw)))
	return {"amount": amount, "effectiveness": effectiveness, "terrain_multiplier": terrain_mult, "shield_multiplier": shield_mult}


func apply_hit(attacker, target, move_id: String) -> void:
	if is_over or target == null or not target.is_targetable():
		return
	var dmg := compute_damage(attacker, target, move_id)
	var amount: int = int(dmg["amount"])
	target.hp = maxi(0, target.hp - amount)
	_emit("damage", {
		"source_id": attacker.id,
		"target_id": target.id,
		"move_id": move_id,
		"amount": amount,
		"hp": target.hp,
		"max_hp": target.max_hp,
		"effectiveness": float(dmg["effectiveness"]),
		"terrain_multiplier": float(dmg["terrain_multiplier"]),
		"shielded": float(dmg["shield_multiplier"]) < 1.0,
	})
	rules.on_damage(self, attacker, target, amount, move_id)
	if target.hp <= 0:
		_on_fainted(target)


# ---------------------------------------------------------------- 内部

func _on_fainted(u) -> void:
	if u.state == "channeling":
		cancel_signature(u, "fainted")
	_clear_shield(u)
	u.current_move_id = ""
	u.action_time_left = 0.0
	u.velocity = Vector2.ZERO
	_emit("unit_fainted", {"unit_id": u.id, "side": u.side})
	set_unit_state(u, "fainted", "")
	_unit_ai.forget(u.id)
	rules.remove_signature_cards(u.side, u.id)
	var next_id := pick_swap_target(u.side, "")
	if next_id != "":
		swap_in(u.side, next_id, true)
	else:
		active[u.side] = ""


func _tick_terrain() -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= tick_delta
	if terrain_time_left <= TIME_EPSILON:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit("terrain_expired", {"terrain": old})


func _tick_shields() -> void:
	for side in SIDES:
		var u = get_active_unit(side)
		if u == null or not u.has_shield():
			continue
		u.shield_time_left -= tick_delta
		if u.shield_time_left <= TIME_EPSILON:
			u.shield_time_left = 0.0
			_emit("shield_expired", {"unit_id": u.id, "side": u.side})


# 简单分离：重叠的在场单位各退一半；施放绝招（channeling）的一方不动，由另一方让开。
func _separate_units() -> void:
	var on_field: Array = []
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_on_field():
			on_field.append(u)
	for i in on_field.size():
		for j in range(i + 1, on_field.size()):
			var a = on_field[i]
			var b = on_field[j]
			var diff: Vector2 = b.position - a.position
			var min_d: float = a.radius + b.radius
			var dist: float = diff.length()
			if dist >= min_d:
				continue
			var n: Vector2 = diff / dist if dist > 0.0001 else Vector2.RIGHT
			var overlap: float = min_d - dist
			var share_a := 0.5
			if a.state == "channeling" and b.state != "channeling":
				share_a = 0.0
			elif b.state == "channeling" and a.state != "channeling":
				share_a = 1.0
			if share_a > 0.0:
				a.position = arena.resolve_move(a.position, a.position - n * overlap * share_a, a.radius)
			if share_a < 1.0:
				b.position = arena.resolve_move(b.position, b.position + n * overlap * (1.0 - share_a), b.radius)


# 非追踪投射物：直线推进，取本 tick 路径上最早的碰撞（敌方单位 / 障碍 / 边界），否则超过最大飞行距离消失。
func _update_projectiles() -> void:
	var hit_any := bool(config.section("projectiles").get("hit_any_enemy", true))
	for p in projectiles.duplicate():
		if bool(p["ended"]):
			continue
		var pos: Vector2 = p["position"]
		var vel: Vector2 = p["velocity"]
		var speed: float = vel.length()
		var left: float = float(p["travel_left"])
		var seg_len: float = minf(speed * tick_delta, maxf(left, 0.0))
		var dir: Vector2 = vel / speed if speed > 0.000001 else Vector2.ZERO
		var next: Vector2 = pos + dir * seg_len
		var best_t := INF
		var best_reason := ""
		var best_unit = null
		for side in SIDES:
			if side == String(p["side"]):
				continue
			var cand = get_active_unit(side)
			if cand == null or not cand.is_targetable():
				continue
			if not hit_any and cand.id != String(p["target_id"]):
				continue
			var t := _segment_circle_t(pos, next, cand.position, cand.radius)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_reason = "unit"
				best_unit = cand
		for r in arena.obstacles:
			var t := 0.0 if r.has_point(pos) else BattleArena.segment_enter_t(pos, next, r)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_reason = "obstacle"
				best_unit = null
		var tb := _segment_exit_bounds_t(pos, next)
		if tb >= 0.0 and tb < best_t:
			best_t = tb
			best_reason = "bounds"
			best_unit = null
		if best_reason != "":
			_end_projectile(p, pos.lerp(next, best_t), best_reason, best_unit.id if best_unit != null else "")
			if best_unit != null:
				var owner = units.get(String(p["owner_id"]))
				if owner != null:
					apply_hit(owner, best_unit, String(p["move_id"]))
			continue
		p["position"] = next
		p["travel_left"] = left - seg_len
		if float(p["travel_left"]) <= TIME_EPSILON:
			p["travel_left"] = 0.0
			_end_projectile(p, next, "range", "")
	_prune_projectiles()


# 线段 a→b 与圆的最早相交参数（0..1），起点已在圆内返回 0，不相交返回 -1。
static func _segment_circle_t(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	var d: Vector2 = b - a
	var f: Vector2 = a - c
	var cc: float = f.dot(f) - r * r
	if cc <= 0.0:
		return 0.0
	var aa: float = d.dot(d)
	if aa < 0.000001:
		return -1.0
	var bb: float = 2.0 * f.dot(d)
	var disc: float = bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return -1.0
	var t: float = (-bb - sqrt(disc)) / (2.0 * aa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


# 线段 a→b 离开战场边界的参数（0..1），不离开返回 -1。
func _segment_exit_bounds_t(a: Vector2, b: Vector2) -> float:
	var best := INF
	for axis in 2:
		var lo := 0.0
		var hi: float = arena.size[axis]
		var pa: float = a[axis]
		var pb: float = b[axis]
		if pb < lo and pb < pa:
			best = minf(best, (lo - pa) / (pb - pa))
		elif pb > hi and pb > pa:
			best = minf(best, (hi - pa) / (pb - pa))
	return clampf(best, 0.0, 1.0) if best != INF else -1.0


func _end_projectile(p: Dictionary, pos: Vector2, reason: String, unit_id: String) -> void:
	if bool(p["ended"]):
		return
	p["ended"] = true
	p["position"] = pos
	_emit("projectile_ended", {
		"projectile_id": String(p["id"]),
		"move_id": String(p["move_id"]),
		"position": pos,
		"hit": reason == "unit",
		"reason": reason,
		"unit_id": unit_id,
	})


func _prune_projectiles() -> void:
	var keep: Array = []
	for p in projectiles:
		if not bool(p["ended"]):
			keep.append(p)
	projectiles = keep


# 预警倒计时结束：对区域内所有可被攻击的敌方单位结算（区域在打出时已固定）。
func _update_telegraphs() -> void:
	if telegraphs.is_empty():
		return
	var due: Array = []
	var keep: Array = []
	for t in telegraphs:
		var left: float = float(t["time_left"]) - tick_delta
		t["time_left"] = left if left > TIME_EPSILON else 0.0
		if left <= TIME_EPSILON:
			due.append(t)
		else:
			keep.append(t)
	telegraphs = keep
	for t in due:
		if is_over:
			return
		_resolve_signature(t)


func _resolve_signature(t: Dictionary) -> void:
	var caster = units.get(String(t["unit_id"]))
	var hits: Array = []
	for side in SIDES:
		if side == String(t["side"]):
			continue
		var target = get_active_unit(side)
		if target != null and target.is_targetable() and telegraph_depth(t, target.position, target.radius) > 0.0:
			hits.append(target)
	var hit_ids: Array = []
	for h in hits:
		hit_ids.append(h.id)
	if caster != null and caster.state == "channeling":
		caster.current_move_id = ""
		caster.action_time_left = 0.0
		set_unit_state(caster, "idle", "")
	_emit("signature_resolved", {
		"telegraph_id": String(t["id"]),
		"unit_id": String(t["unit_id"]),
		"side": String(t["side"]),
		"move_id": String(t["move_id"]),
		"hit_ids": hit_ids,
	})
	if caster == null:
		return
	for h in hits:
		apply_hit(caster, h, String(t["move_id"]))


func _apply_terrain_heal() -> void:
	var pct: float = float(config.terrain(terrain).get("heal_per_second_pct", 0.0))
	if pct <= 0.0:
		return
	for side in SIDES:
		var u = get_active_unit(side)
		if u == null or not u.is_alive() or not u.is_on_field():
			continue
		if u.hp >= u.max_hp:
			u.heal_carry = 0.0
			continue
		u.heal_carry += float(u.max_hp) * pct * tick_delta
		var amount := int(floor(u.heal_carry))
		if amount < 1:
			continue
		u.heal_carry -= float(amount)
		amount = mini(amount, u.max_hp - u.hp)
		u.hp += amount
		_emit("heal", {"unit_id": u.id, "amount": amount, "hp": u.hp, "max_hp": u.max_hp})


# velocity = 上一 tick 位移 / dt；不在场的单位为零。
func _update_velocities() -> void:
	for uid in units:
		var u = units[uid]
		var prev: Vector2 = _prev_positions.get(uid, u.position)
		u.velocity = (u.position - prev) / tick_delta if u.is_on_field() else Vector2.ZERO
		_prev_positions[uid] = u.position


func _check_end() -> void:
	if is_over:
		return
	var alive := {}
	for side in SIDES:
		alive[side] = side_has_alive(side)
	if not alive["player"] and not alive["opponent"]:
		_end("draw", "knockout")
	elif not alive["player"]:
		_end("opponent", "knockout")
	elif not alive["opponent"]:
		_end("player", "knockout")
	elif elapsed >= config.get_float("sim", "match_time_limit", 180.0) - TIME_EPSILON:
		var score := {}
		for side in SIDES:
			var total := 0.0
			for uid in teams[side]:
				total += units[uid].hp_ratio()
			score[side] = total
		var diff: float = float(score["player"]) - float(score["opponent"])
		if absf(diff) < 0.000001:
			_end("draw", "time_limit")
		else:
			_end("player" if diff > 0.0 else "opponent", "time_limit")


func _end(p_winner: String, reason: String) -> void:
	is_over = true
	winner = p_winner
	end_reason = reason
	for p in projectiles:
		_end_projectile(p, p["position"], "range", "")
	_prune_projectiles()
	telegraphs = []
	# 场上存活单位停手
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_alive() and u.is_on_field():
			u.current_move_id = ""
			u.action_time_left = 0.0
			u.velocity = Vector2.ZERO
			set_unit_state(u, "idle", "")
	_emit("battle_ended", {"winner": winner, "reason": reason})


func _emit(type: String, fields: Dictionary) -> void:
	var ev := {"type": type, "time": elapsed, "tick": tick}
	ev.merge(fields)
	_events.append(ev)


# ---------------------------------------------------------------- 快照

# 只含 JSON 基础类型与 Vector2。hand 仅含 viewer_side 的手牌（"" 时为空）。
# 额外字段 viewer_side 供 load_snapshot 判断 hand 属于哪一方。
func snapshot(viewer_side: String) -> Dictionary:
	var us := {}
	for uid in units:
		var u = units[uid]
		us[uid] = {
			"id": u.id,
			"side": u.side,
			"slot": u.slot,
			"creature_id": u.creature_id,
			"hp": u.hp,
			"max_hp": u.max_hp,
			"position": u.position,
			"facing": u.facing,
			"velocity": u.velocity,
			"state": u.state,
			"target_id": u.target_id,
			"current_move_id": u.current_move_id,
			"action_time_left": u.action_time_left,
			"shield_time_left": u.shield_time_left,
			"signature_charge": u.signature_charge,
			"signature_cooldown": u.signature_cooldown,
		}
	var teams_out := {}
	for side in teams:
		var roster: Array = []
		for uid in teams[side]:
			roster.append(String(uid))
		teams_out[side] = roster
	var projs: Array = []
	for p in projectiles:
		projs.append({
			"id": String(p["id"]),
			"move_id": String(p["move_id"]),
			"owner_id": String(p["owner_id"]),
			"side": String(p["side"]),
			"position": p["position"],
			"velocity": p["velocity"],
			"travel_left": float(p["travel_left"]),
		})
	var teles: Array = []
	for t in telegraphs:
		teles.append((t as Dictionary).duplicate())
	var viewer := viewer_side if SIDES.has(viewer_side) else ""
	return {
		"tick": tick,
		"elapsed": elapsed,
		"terrain": terrain,
		"terrain_time_left": terrain_time_left,
		"is_over": is_over,
		"winner": winner,
		"end_reason": end_reason,
		"teams": teams_out,
		"active": active.duplicate(),
		"units": us,
		"projectiles": projs,
		"telegraphs": teles,
		"sides": rules.snapshot_sides(),
		"hand": rules.get_hand(viewer) if viewer != "" else [],
		"viewer_side": viewer,
	}


# 客户端镜像：用快照覆盖状态，不推进；丢弃本地构造时产生的事件。
# JSON 往返后整数变成 float，这里统一转换。
func load_snapshot(snap: Dictionary) -> void:
	tick = int(snap.get("tick", 0))
	elapsed = float(snap.get("elapsed", 0.0))
	terrain = String(snap.get("terrain", "neutral"))
	terrain_time_left = float(snap.get("terrain_time_left", 0.0))
	is_over = bool(snap.get("is_over", false))
	winner = String(snap.get("winner", ""))
	end_reason = String(snap.get("end_reason", ""))
	var teams_snap: Dictionary = snap.get("teams", {}) if snap.get("teams", {}) is Dictionary else {}
	for side in teams_snap:
		var roster: Array[String] = []
		for uid in teams_snap[side]:
			roster.append(String(uid))
		teams[String(side)] = roster
	var active_snap: Dictionary = snap.get("active", {}) if snap.get("active", {}) is Dictionary else {}
	for side in SIDES:
		active[side] = String(active_snap.get(side, ""))
	var units_snap: Dictionary = snap.get("units", {}) if snap.get("units", {}) is Dictionary else {}
	var shield_cut: float = float(config.card("shield").get("damage_reduction", 0.0))
	for uid in units.keys():
		if not units_snap.has(uid):
			units.erase(uid)
	for key in units_snap:
		var uid := String(key)
		var d: Dictionary = units_snap[key]
		var u = units.get(uid)
		var cid := String(d.get("creature_id", ""))
		if u == null or u.creature_id != cid:
			u = BattleUnit.new()
			u.setup(uid, String(d.get("side", "")), int(d.get("slot", 0)), cid, config.creature(cid))
			units[uid] = u
		u.side = String(d.get("side", u.side))
		u.slot = int(d.get("slot", u.slot))
		u.hp = int(d.get("hp", u.hp))
		u.max_hp = int(d.get("max_hp", u.max_hp))
		u.position = _vec(d.get("position"))
		u.facing = _vec(d.get("facing"))
		u.velocity = _vec(d.get("velocity"))
		u.state = String(d.get("state", u.state))
		u.target_id = String(d.get("target_id", ""))
		u.current_move_id = String(d.get("current_move_id", ""))
		u.action_time_left = float(d.get("action_time_left", 0.0))
		u.shield_time_left = float(d.get("shield_time_left", 0.0))
		u.shield_reduction = shield_cut if u.shield_time_left > 0.0 else 0.0
		u.signature_charge = float(d.get("signature_charge", 0.0))
		u.signature_cooldown = float(d.get("signature_cooldown", 0.0))
		_prev_positions[uid] = u.position
	projectiles = []
	for item in snap.get("projectiles", []):
		var p: Dictionary = item
		projectiles.append({
			"id": String(p.get("id", "")),
			"move_id": String(p.get("move_id", "")),
			"owner_id": String(p.get("owner_id", "")),
			"side": String(p.get("side", "")),
			"position": _vec(p.get("position")),
			"velocity": _vec(p.get("velocity")),
			"travel_left": float(p.get("travel_left", 0.0)),
			"target_id": "",
			"ended": false,
		})
	telegraphs = []
	for item in snap.get("telegraphs", []):
		var t: Dictionary = item
		telegraphs.append({
			"id": String(t.get("id", "")),
			"unit_id": String(t.get("unit_id", "")),
			"side": String(t.get("side", "")),
			"move_id": String(t.get("move_id", "")),
			"shape": String(t.get("shape", "circle")),
			"center": _vec(t.get("center")),
			"origin": _vec(t.get("origin")),
			"direction": _vec(t.get("direction")),
			"radius": float(t.get("radius", 0.0)),
			"length": float(t.get("length", 0.0)),
			"width": float(t.get("width", 0.0)),
			"time_left": float(t.get("time_left", 0.0)),
			"windup": float(t.get("windup", 0.0)),
		})
	var hand_snap: Array = snap.get("hand", []) if snap.get("hand", []) is Array else []
	var viewer := String(snap.get("viewer_side", ""))
	if viewer == "" and not hand_snap.is_empty():
		# 兼容不带 viewer_side 的快照：从实例 id（"<side>_c<n>"）推断
		var first_id := String((hand_snap[0] as Dictionary).get("card_id", ""))
		for side in SIDES:
			if first_id.begins_with(side + "_"):
				viewer = side
	var sides_snap: Dictionary = snap.get("sides", {}) if snap.get("sides", {}) is Dictionary else {}
	rules.load_snapshot(sides_snap, viewer, hand_snap)
	_events = []
	_accumulator = 0.0


static func _vec(v: Variant) -> Vector2:
	match typeof(v):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return Vector2(v)
		TYPE_ARRAY:
			var a: Array = v
			if a.size() >= 2:
				return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO
