extends RefCounted

# 卡牌规则（v5）：精灵球、抽牌进度、按资格加权抽牌、废牌回收、专属绝招蓄力（含手动优先窗口计时）、
# 出牌校验与生效、卡牌目标查询。
# v5 常驻换人牌：每席位一张固定实例 "<side>_swap"，总在手牌首位；打出扣球但不移除，不在抽牌池、不回收、
# 不计入随机手牌上限（resources.draw.hand_max 只限护盾 / 伙伴 / 进化）；同席位两次手动换人最短间隔
# cards.swap.min_interval（swap_cooldown）。所有状态按席位（sim.sides）独立；伙伴上限按队伍（sim.partner_of_team）。状态归本对象所有，由 battle_sim 每 tick 调用；生效时回调 sim 的公开辅助方法
#（swap_in / apply_shield / summon_partner / evolve_unit / start_signature）。sim 参数无类型，避免循环 preload。
# 抽牌只用本方的 sim.draw_rng[side]（与公开流 sim.rng 隔离，输出不影响任何公开随机数），
# 保证同种子同输入逐 tick 一致，且对手无法从公开快照 / 伤害数值反推本方手牌。

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TIME_EPSILON := 0.000001
const KINDS: Array[String] = ["swap", "shield", "partner", "evolve", "signature"]

# side -> { pokeballs: int, pokeball_progress: float, draw_progress: float,
#           hand: Array[卡牌实例], next_card: int, draw_reason: String, swap_cd_left: float }
var sides: Dictionary = {}
# 客户端镜像：看不到的手牌只记张数。side -> int，-1 表示手牌内容已知。
var hidden_hand_count: Dictionary = {}
var hidden_random_count: Dictionary = {}


func setup(sim) -> void:
	sides = {}
	hidden_hand_count = {}
	ensure_sides(sim)


# 按 sim.sides 补齐 / 删除席位状态（构造与镜像重建席位时调用）；新席位为开局初始状态。
func ensure_sides(sim) -> void:
	var pb := _res(sim, "pokeballs")
	var start_balls := clampi(int(pb.get("start", 0)), 0, maxi(0, int(pb.get("max", 0))))
	for side in sides.keys():
		if not sim.sides.has(side):
			sides.erase(side)
			hidden_hand_count.erase(side)
			hidden_random_count.erase(side)
	for side in sim.sides:
		if sides.has(side):
			continue
		sides[side] = {
			"pokeballs": start_balls,
			"pokeball_progress": 0.0,
			"draw_progress": 0.0,
			"hand": [],
			"next_card": 0,
			"draw_reason": "natural",
			"swap_cd_left": 0.0,
		}
		hidden_hand_count[side] = -1
		hidden_random_count[side] = -1
		ensure_fixed_cards(sim, side)


# 本局是否发伙伴牌（battle_sim.partner_cards_enabled；没有这个字段的旧核心 / 测试桩按开启）。
static func partner_cards_on(sim) -> bool:
	var v: Variant = sim.get("partner_cards_enabled") if sim is Object else null
	return v == null or bool(v)


# 常驻换人牌实例 id（固定，跨快照 / 重连不变）。
static func swap_card_id(side: String) -> String:
	return "%s_swap" % side


# 保证某席位手里有且只有一张常驻换人牌且在首位（配置没有 swap 定义时不建）。返回该实例（或 {}）。
func ensure_swap(sim, side: String) -> Dictionary:
	if not sides.has(side) or sim.config.card("swap").is_empty():
		return {}
	var hand: Array = sides[side]["hand"]
	var found := {}
	for i in range(hand.size() - 1, -1, -1):
		var c: Dictionary = hand[i]
		if String(c.get("kind", "")) == "swap":
			if found.is_empty() and String(c.get("card_id", "")) == swap_card_id(side):
				found = c
			hand.remove_at(i)
	if found.is_empty():
		found = {"card_id": swap_card_id(side), "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "move_id": ""}
	hand.insert(0, found)
	return found


# 固定操作按席位唯一，旧存档里的随机牌在这里清理；绝招仍按自身 CD 生成。
func ensure_fixed_cards(sim, side: String) -> void:
	if not sides.has(side):
		return
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		if String((hand[i] as Dictionary).get("kind", "")) != "signature":
			hand.remove_at(i)
	# 固定操作排在绝招牌之前，与开局发牌顺序一致（快照载入后手牌顺序不变）
	var at := 0
	for kind in ["swap", "shield", "partner", "evolve"]:
		if sim.config.card(kind).is_empty():
			continue
		if kind == "partner" and not partner_cards_on(sim):
			continue
		hand.insert(at, {
			"card_id": "%s_%s" % [side, kind], "def_id": kind, "kind": kind,
			"arg": "", "unit_id": "", "move_id": ""})
		at += 1


func deal_start_hands(sim) -> void:
	for side in sim.sides:
		ensure_fixed_cards(sim, side)
		ensure_signature_cards(sim, side)


func ensure_signature_cards(sim, side: String) -> void:
	# 旧存档可能带着幼体绝招牌；恢复时清掉，保留其蓄力值。
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		var existing: Dictionary = hand[i]
		if String(existing.get("kind", "")) != "signature":
			continue
		var owner = sim.units.get(String(existing.get("unit_id", "")))
		if owner == null or not owner.is_final_stage() or owner.signature_move_id == "":
			hand.remove_at(i)
		else:
			existing["move_id"] = owner.signature_move_id
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u == null or u.signature_move_id == "" or not u.is_alive() or not u.is_final_stage():
			continue
		if not find_signature_card(side, u.id).is_empty():
			continue
		(sides[side]["hand"] as Array).append({
			"card_id": "%s_sig_%s" % [side, u.id], "def_id": "signature",
			"kind": "signature", "arg": "", "unit_id": u.id, "move_id": u.signature_move_id})


# ---------------------------------------------------------------- 每 tick

func tick(sim, dt: float) -> void:
	for side in sim.sides:
		if side_out(sim, side):
			continue
		var cd: float = float(sides[side].get("swap_cd_left", 0.0))
		if cd > 0.0:
			sides[side]["swap_cd_left"] = cd - dt if cd - dt > TIME_EPSILON else 0.0
		_tick_pokeballs(sim, side, dt)
		_tick_signature(sim, side, dt)
		_tick_signature_ready_time(sim, side, dt)


func _tick_pokeballs(sim, side: String, dt: float) -> void:
	var st: Dictionary = sides[side]
	var pb := _res(sim, "pokeballs")
	if int(st["pokeballs"]) >= int(pb.get("max", 0)):
		st["pokeball_progress"] = 0.0
		return
	var interval: float = float(pb.get("natural_interval", 0.0))
	if interval > 0.0:
		st["pokeball_progress"] = float(st["pokeball_progress"]) + dt / interval
	_settle_pokeballs(sim, side, "natural")


# 进度满 1.0 换成精灵球；到上限后进度归 0 不再累积。
func _settle_pokeballs(sim, side: String, reason: String) -> void:
	var st: Dictionary = sides[side]
	var max_balls: int = int(_res(sim, "pokeballs").get("max", 0))
	while float(st["pokeball_progress"]) >= 1.0 - TIME_EPSILON and int(st["pokeballs"]) < max_balls:
		st["pokeball_progress"] = maxf(0.0, float(st["pokeball_progress"]) - 1.0)
		st["pokeballs"] = int(st["pokeballs"]) + 1
		sim.emit_event("pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"]), "delta": 1, "reason": reason})
	if int(st["pokeballs"]) >= max_balls:
		st["pokeball_progress"] = 0.0


# 木桶奖励等外部来源推进精灵球进度（到上限时不累积）。
func add_pokeball_progress(sim, side: String, amount: float, reason: String) -> void:
	var st: Dictionary = sides[side]
	if int(st["pokeballs"]) >= int(_res(sim, "pokeballs").get("max", 0)):
		return
	st["pokeball_progress"] = float(st["pokeball_progress"]) + maxf(0.0, amount)
	_settle_pokeballs(sim, side, reason)


func _tick_draw(sim, side: String, dt: float) -> void:
	var interval: float = float(_res(sim, "draw").get("natural_interval", 0.0))
	if interval > 0.0:
		_add_draw_progress(sim, side, dt / interval, "natural")
	_settle_draw(sim, side)


# 推进抽牌进度并立即结算（木桶奖励、废牌回收返还用）。
func add_draw_progress(sim, side: String, amount: float, reason: String) -> void:
	_add_draw_progress(sim, side, maxf(0.0, amount), reason)
	_settle_draw(sim, side)


# 推进抽牌进度（手牌满时封顶 1.0）；记录让进度跨过 1.0 的来源作为抽牌 reason。
func _add_draw_progress(sim, side: String, amount: float, reason: String) -> void:
	var st: Dictionary = sides[side]
	var before: float = float(st["draw_progress"])
	var after := before + amount
	if normal_hand_count(side) >= int(_res(sim, "draw").get("hand_max", 0)):
		after = minf(1.0, after)
	if before < 1.0 - TIME_EPSILON and after >= 1.0 - TIME_EPSILON:
		st["draw_reason"] = reason
	st["draw_progress"] = after


# 进度满且手牌有空位时立即抽一张；当前没有可抽的牌（资格全为 0）时进度停在 1.0。
func _settle_draw(sim, side: String) -> void:
	var st: Dictionary = sides[side]
	var hand_max: int = int(_res(sim, "draw").get("hand_max", 0))
	while float(st["draw_progress"]) >= 1.0 - TIME_EPSILON and normal_hand_count(side) < hand_max:
		var def_id := _pick_draw(sim, side)
		if def_id == "":
			st["draw_progress"] = minf(1.0, float(st["draw_progress"]))
			break
		st["draw_progress"] = maxf(0.0, float(st["draw_progress"]) - 1.0)
		add_card(sim, side, def_id, String(st["draw_reason"]))
	if normal_hand_count(side) >= hand_max:
		st["draw_progress"] = minf(1.0, float(st["draw_progress"]))


# 在场主战（非 entering）按阶段 CD 计时；下场暂停；转好后生成免费专属牌。伙伴不计时。
func _tick_signature(sim, side: String, dt: float) -> void:
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field() or u.state == "entering":
		return
	if u.signature_move_id == "" or sim.config.move(u.signature_move_id).is_empty():
		return
	var cooldown_tick: float = dt / sim.move_cooldown_time_multiplier(u)
	if u.signature_cooldown > TIME_EPSILON:
		var rest: float = u.signature_cooldown - cooldown_tick
		u.signature_cooldown = rest if rest > TIME_EPSILON else 0.0
		return
	var was_ready: bool = u.signature_charge >= 1.0 - TIME_EPSILON
	if not was_ready:
		var secs := BattleConfig.signature_charge_seconds(sim.config.card("signature"), sim.config.section("combat"), u.evolution_stage, u.speed, sim.config.move(u.signature_move_id))
		if secs > 0.0:
			u.signature_charge = minf(1.0, u.signature_charge + cooldown_tick / secs)
		_check_signature_ready(sim, u)


# 手动优先窗口计时：只在"专属牌在手 + 已解锁自动绝招（最终阶段）+ 作为主战在场且已完成入场"时累计。
# 下场、入场中或尚未满级时归零，保证每次满级 / 换回场后玩家都有完整的手动优先窗口（评审 N3）。
func _tick_signature_ready_time(sim, side: String, dt: float) -> void:
	var active_id := str(sim.active.get(side, ""))
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u == null:
			continue
		var counting: bool = u.signature_charge >= 1.0 - TIME_EPSILON and not find_signature_card(side, u.id).is_empty() \
			and u.id == active_id and u.state != "entering" and u.is_alive() \
			and int(u.evolution_stage) >= int(u.max_evolution_stage)
		if counting:
			u.signature_ready_time += dt
		else:
			u.signature_ready_time = 0.0


func _check_signature_ready(sim, u) -> void:
	if u.signature_charge < 1.0 - TIME_EPSILON:
		return
	u.signature_charge = 1.0
	if not u.is_final_stage():
		return
	var card := find_signature_card(u.side, u.id)
	if card.is_empty():
		return
	u.signature_ready_time = 0.0
	sim.emit_event("signature_ready", {"side": u.side, "unit_id": u.id, "card": card.duplicate()})


# 未进化到最终形态时照常蓄力，但不会生成或使用绝招牌。满级时补牌，已蓄满则立刻就绪。
func unlock_signature_card(sim, u) -> void:
	if not u.is_final_stage() or u.signature_move_id == "" or not u.is_alive():
		return
	var card := find_signature_card(u.side, u.id)
	if card.is_empty():
		card = {"card_id": "%s_sig_%s" % [u.side, u.id], "def_id": "signature",
			"kind": "signature", "arg": "", "unit_id": u.id, "move_id": u.signature_move_id}
		(sides[u.side]["hand"] as Array).append(card)
	else:
		card["move_id"] = u.signature_move_id
	if u.signature_charge >= 1.0 - TIME_EPSILON:
		_check_signature_ready(sim, u)


# ---------------------------------------------------------------- 战斗事件

# 一次伤害结算后：受击方推进精灵球进度，攻击方推进抽牌进度（主战与伙伴都算；伙伴造成的伤害 ×
# cards.partner.draw_progress_mult）；命中加速大招 CD 默认为 0，且只对主战生效（伙伴不加速自身绝招）。
func on_damage(sim, attacker, target, amount: int, move_id: String, from_partner: bool = false) -> void:
	if target == null or amount <= 0:
		return
	var ratio: float = float(amount) / float(maxi(1, target.max_hp))
	var pb := _res(sim, "pokeballs")
	var st_t: Dictionary = sides[target.side]
	if int(st_t["pokeballs"]) < int(pb.get("max", 0)):
		var gain := minf(float(pb.get("per_hit_cap", 0.0)), ratio * float(pb.get("on_damage_taken_per_hp_ratio", 0.0)))
		if gain > 0.0:
			st_t["pokeball_progress"] = float(st_t["pokeball_progress"]) + gain
			_settle_pokeballs(sim, target.side, "damage_taken")
	if attacker == null or sim.same_team(attacker.side, target.side):
		return
	# 可选的命中加速：默认配置为 0，保留字段供特殊技能使用；绝招自身与 v7 个性伪招式（kind identity）不加速 CD
	var dmg_kind := String(sim.config.move(move_id).get("kind", "")) if move_id != "" else ""
	if move_id == "" or dmg_kind == "signature" or dmg_kind == "identity":
		return
	if from_partner or String(sim.active.get(attacker.side, "")) != attacker.id or not attacker.is_on_field() or attacker.state == "entering":
		return
	if attacker.signature_move_id == "" or attacker.signature_cooldown > TIME_EPSILON:
		return
	var sig: Dictionary = sim.config.card("signature")
	var sig_gain := minf(float(sig.get("per_hit_cap", 0.0)), ratio * float(sig.get("on_damage_dealt_per_hp_ratio", 0.0)))
	if sig_gain > 0.0:
		var was_ready: bool = attacker.signature_charge >= 1.0 - TIME_EPSILON
		attacker.signature_charge = minf(1.0, attacker.signature_charge + sig_gain)
		if not was_ready:
			_check_signature_ready(sim, attacker)


# 单位倒地后，它的专属牌永远无法打出：从手牌移除。
func remove_signature_cards(side: String, unit_id: String) -> void:
	if not sides.has(side):
		return
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		var c: Dictionary = hand[i]
		if String(c["kind"]) == "signature" and String(c["unit_id"]) == unit_id:
			hand.remove_at(i)


# 进化替换了绝招：手中该单位的专属牌改为新招式。
func update_signature_card(side: String, unit_id: String, move_id: String) -> void:
	var card := find_signature_card(side, unit_id)
	if not card.is_empty():
		card["move_id"] = move_id


# 2v2 中席位已全灭而队友仍在作战：该席位资源与手牌冻结（不再蓄球 / 抽牌）。1v1 中此时对战已结束，恒为 false。
static func side_out(sim, side: String) -> bool:
	return not sim.side_has_alive(side) and sim.team_has_alive(sim.team_of(side))


# ---------------------------------------------------------------- 抽牌资格与废牌回收

# 存活且不在场的本方队员数（含正在助战的伙伴：它会回到后备）。
static func alive_reserve_count(sim, side: String) -> int:
	var n := 0
	var cur := String(sim.active.get(side, ""))
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u != null and u.id != cur and u.is_alive():
			n += 1
	return n


# 全队存活队员都已到最终阶段。
static func team_fully_evolved(sim, side: String) -> bool:
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u != null and u.is_alive() and not u.is_final_stage():
			return false
	return true


# 手牌是否永久失效，返回回收原因（"" 表示仍可能打出）。
static func dead_card_reason(sim, side: String, card: Dictionary) -> String:
	match String(card.get("kind", "")):
		"partner":
			if alive_reserve_count(sim, side) == 0:
				return "no_bench"
		"evolve":
			if team_fully_evolved(sim, side):
				return "max_stage"
	return ""


# 永久失效的普通牌立即回收：移出手牌、返还抽牌进度，发 card_recycled（私有）。常驻换人牌永不回收（只置灰）。
func recycle_dead_cards(sim, side: String) -> void:
	if not sides.has(side) or int(hidden_hand_count.get(side, -1)) >= 0:
		return
	var hand: Array = sides[side]["hand"]
	var refund: float = float(sim.config.card("draw_rules").get("recycle_draw_progress", 0.0))
	var i := 0
	while i < hand.size():
		var card: Dictionary = hand[i]
		var reason := dead_card_reason(sim, side, card)
		if reason == "":
			i += 1
			continue
		hand.remove_at(i)
		sim.emit_event("card_recycled", {"side": side, "card_id": String(card["card_id"]), "def_id": String(card["def_id"]), "reason": reason, "refund": refund})
		if refund > 0.0:
			add_draw_progress(sim, side, refund, "natural")


# 当前抽牌资格下某普通牌定义的权重。
func draw_weight(sim, side: String, def_id: String) -> float:
	var kind: String = sim.config.card_kind(def_id)
	# 常驻换人牌与绝招不在抽牌池（cards.swap.weight 已废弃）
	if kind == "signature" or kind == "swap" or not KINDS.has(kind):
		return 0.0
	var w := float(sim.config.card(def_id).get("weight", 0.0))
	match kind:
		"partner":
			if not partner_cards_on(sim) or sim.get_bench_units(side).is_empty():
				w = 0.0
			elif sim.partner_of_team(sim.team_of(side)) != "":
				w *= float(sim.config.card("draw_rules").get("partner_weight_when_active", 0.0))
		"evolve":
			if team_fully_evolved(sim, side):
				w = 0.0
			else:
				# 在场主战已是最终阶段时进化牌暂时打不出：降低权重，避免同类废牌堆满手牌
				var a = sim.get_active_unit(side)
				if a != null and a.is_final_stage():
					w *= float(sim.config.card("draw_rules").get("evolve_weight_when_active_final", 1.0))
	return maxf(0.0, w)


# 加权抽牌：signature 与 draw_rules 不在池中；资格按当前公开状态调整。
# 按定义 id 排序遍历，结果只取决于 sim.draw_rng[side]。
func _pick_draw(sim, side: String) -> String:
	var defs: Dictionary = sim.config.section("cards")
	var ids: Array = defs.keys()
	ids.sort()
	var pool: Array[String] = []
	var weights: Array[float] = []
	var total := 0.0
	for id in ids:
		var def_id := String(id)
		if not defs[id] is Dictionary:
			continue
		var w := draw_weight(sim, side, def_id)
		if w <= 0.0:
			continue
		pool.append(def_id)
		weights.append(w)
		total += w
	if pool.is_empty():
		return ""
	var r: float = (sim.draw_rng[side] as RandomNumberGenerator).randf() * total
	for i in pool.size():
		r -= weights[i]
		if r < 0.0:
			return pool[i]
	return pool[pool.size() - 1]


# ---------------------------------------------------------------- 手牌

# swap 定义不新建实例：返回（必要时补建）该席位唯一的常驻换人牌，不发事件。
func add_card(sim, side: String, def_id: String, reason: String, unit_id: String = "", move_id: String = "") -> Dictionary:
	if ["swap", "shield", "partner", "evolve"].has(sim.config.card_kind(def_id)):
		for c in sides[side]["hand"]:
			if String((c as Dictionary).get("kind", "")) == sim.config.card_kind(def_id):
				return c
		ensure_fixed_cards(sim, side)
		return find_card(side, "%s_%s" % [side, sim.config.card_kind(def_id)])
	var st: Dictionary = sides[side]
	st["next_card"] = int(st["next_card"]) + 1
	var def: Dictionary = sim.config.card(def_id)
	var card := {
		"card_id": "%s_c%d" % [side, int(st["next_card"])],
		"def_id": def_id,
		"kind": sim.config.card_kind(def_id),
		"arg": String(def.get("arg", "")),
		"unit_id": unit_id,
		"move_id": move_id,
	}
	(st["hand"] as Array).append(card)
	if String(card["kind"]) != "signature":
		sim.emit_event("card_drawn", {"side": side, "card": card.duplicate(), "reason": reason})
	return card


# 随机普通牌张数（护盾 / 伙伴 / 进化；不含常驻换人牌与绝招），受 hand_max 限制。
func random_hand_count(side: String) -> int:
	if not sides.has(side):
		return 0
	var n := 0
	for c in sides[side]["hand"]:
		var k := String((c as Dictionary)["kind"])
		if k != "signature" and k != "swap":
			n += 1
	return n


# 旧名（v4 起"普通牌"即受 hand_max 限制的牌）：与 random_hand_count 相同。
func normal_hand_count(side: String) -> int:
	return random_hand_count(side)


func find_card(side: String, card_id: String) -> Dictionary:
	if not sides.has(side):
		return {}
	for c in sides[side]["hand"]:
		if String((c as Dictionary)["card_id"]) == card_id:
			return c
	return {}


func find_signature_card(side: String, unit_id: String) -> Dictionary:
	if not sides.has(side):
		return {}
	for c in sides[side]["hand"]:
		var card: Dictionary = c
		if String(card["kind"]) == "signature" and String(card["unit_id"]) == unit_id:
			return card
	return {}


func get_hand(side: String) -> Array:
	var out: Array = []
	if not sides.has(side):
		return out
	for c in sides[side]["hand"]:
		out.append((c as Dictionary).duplicate())
	return out


func get_side_state(side: String) -> Dictionary:
	if not sides.has(side):
		return {"pokeballs": 0, "pokeball_progress": 0.0, "draw_progress": 0.0, "hand_count": 0, "random_hand_count": 0, "swap_cooldown": 0.0}
	var st: Dictionary = sides[side]
	var hidden: int = int(hidden_hand_count.get(side, -1))
	var hidden_r: int = int(hidden_random_count.get(side, -1))
	return {
		"pokeballs": int(st["pokeballs"]),
		"pokeball_progress": float(st["pokeball_progress"]),
		"draw_progress": float(st["draw_progress"]),
		"hand_count": hidden if hidden >= 0 else (st["hand"] as Array).size(),
		"random_hand_count": hidden_r if hidden >= 0 else random_hand_count(side),
		"swap_cooldown": float(st.get("swap_cd_left", 0.0)),
	}


# card_id 可以是手牌实例 id，也可以直接是卡牌定义 id；都找不到返回 0。
func get_card_cost(sim, card_id: String, side: String) -> int:
	var card := find_card(side, card_id)
	var def_id: String = String(card["def_id"]) if not card.is_empty() else card_id
	return int(sim.config.card(def_id).get("cost", 0))


# ---------------------------------------------------------------- 出牌

# auto=true：单位 AI 自动释放专属绝招（auto_costs_pokeballs=false 时费用为 0，不校验精灵球）。
func can_play(sim, side: String, card_id: String, target: Dictionary, auto: bool = false) -> Dictionary:
	var card := find_card(side, card_id)
	var cost := 0
	if not card.is_empty():
		cost = int(sim.config.card(String(card["def_id"])).get("cost", 0))
		if auto and String(card["kind"]) == "signature" and not bool(sim.config.card("signature").get("auto_costs_pokeballs", false)):
			cost = 0
	var reason := _check(sim, side, card, target, cost, auto)
	return {"ok": reason == "", "reason": reason, "cost": cost}


# 校验顺序：对战状态 → 手牌 → 卡牌定义 → 场上状态 → 费用 → 目标。
func _check(sim, side: String, card: Dictionary, target: Dictionary, cost: int, auto: bool) -> String:
	if sim.is_over:
		return "battle_over"
	if not sim.sides.has(side):
		return "card_not_in_hand"
	# 最后一只倒地到本 tick 结算 is_over 之间也视为对战结束（按队伍：本队或敌队已全灭）
	if not sim.team_has_alive(sim.team_of(side)):
		return "battle_over"
	for es in sim.enemy_sides(side):
		if not sim.team_has_alive(sim.team_of(es)):
			return "battle_over"
	if card.is_empty():
		return "card_not_in_hand"
	var def_id := String(card["def_id"])
	var kind := String(card["kind"])
	if sim.config.card(def_id).is_empty() or not KINDS.has(kind):
		return "unknown_card"
	if auto and kind != "signature":
		return "unknown_card"
	# 2v2：本席位已全灭（队友仍在作战）时手里的牌都不能再打
	if not sim.side_has_alive(side):
		return "owner_not_active"
	var st: Dictionary = sides[side]
	match kind:
		"swap":
			var cur = sim.get_active_unit(side)
			if cur != null and cur.state == "entering":
				return "swap_in_progress"
			if sim.get_bench_units(side).is_empty():
				return "no_bench"
			if float(st.get("swap_cd_left", 0.0)) > TIME_EPSILON:
				return "swap_cooldown"
		"partner":
			if not partner_cards_on(sim):
				return "unknown_card"
			# 每队最多 1 只伙伴：队友已召唤伙伴时同样拒绝
			if sim.partner_of_team(sim.team_of(side)) != "":
				return "partner_active"
			var bench: Array = sim.get_bench_units(side)
			if bench.is_empty():
				return "no_bench"
			if target.has("unit_id"):
				var t = sim.units.get(String(target["unit_id"]))
				if t != null and bench.has(t) and t.partner_cooldown > TIME_EPSILON:
					return "partner_cooldown"
			elif sim.get_partner_targets(side).is_empty():
				return "partner_cooldown"
		"evolve":
			var cur = sim.get_active_unit(side)
			if cur == null or not cur.is_alive() or not cur.is_on_field():
				return "owner_not_active"
			if cur.is_final_stage():
				return "max_stage"
			if cur.evolution_lock() > 0:
				return "level_locked"
			if cur.state == "entering" or cur.state == "channeling" or sim.is_clashing(cur.id):
				return "unit_busy"
		"signature":
			if sim.config.move(String(card["move_id"])).is_empty():
				return "unknown_card"
			var owner = sim.units.get(String(card["unit_id"]))
			if owner == null or String(sim.active.get(side, "")) != owner.id or not owner.is_alive() or not owner.is_on_field():
				return "owner_not_active"
			if not owner.is_final_stage():
				return "signature_cooldown"
			if owner.state == "entering" or owner.state == "channeling" or sim.is_held_by_toss(owner.id) or sim.is_clashing(owner.id):
				return "unit_busy"
			if owner.signature_cooldown > TIME_EPSILON or owner.signature_charge < 1.0 - TIME_EPSILON:
				return "signature_cooldown"
	if int(st["pokeballs"]) < cost:
		return "insufficient_pokeballs"
	if resolve_target(sim, side, card, target).is_empty():
		return "invalid_target"
	return ""


# 把请求的 target 解析为实际生效目标；非法返回 {}。
func resolve_target(sim, side: String, card: Dictionary, target: Dictionary) -> Dictionary:
	match String(card["kind"]):
		"swap":
			if target.has("unit_id"):
				var uid := String(target["unit_id"])
				if uid == "" or sim.pick_swap_target(side, uid) == "":
					return {}
				return {"unit_id": uid}
			var auto_id: String = sim.get_swap_target(side)
			return {"unit_id": auto_id} if auto_id != "" else {}
		"shield":
			var uid := String(target.get("unit_id", ""))
			if uid == "":
				uid = String(sim.active.get(side, ""))
			for ally in sim.sides:
				if not sim.same_team(side, String(ally)) or String(sim.active.get(ally, "")) != uid:
					continue
				var protected_unit = sim.get_active_unit(String(ally))
				if protected_unit != null and protected_unit.is_alive() and protected_unit.is_on_field():
					return {"unit_id": uid}
			return {}
		"evolve":
			var cur = sim.get_active_unit(side)
			if cur == null or not cur.is_alive() or not cur.is_on_field():
				return {}
			if target.has("unit_id") and String(target["unit_id"]) != cur.id:
				return {}
			return {"unit_id": cur.id}
		"partner":
			var valid: Array = sim.get_partner_targets(side)
			if target.has("unit_id"):
				var pid := String(target["unit_id"])
				return {"unit_id": pid} if valid.has(pid) else {}
			return {"unit_id": String(valid[0])} if not valid.is_empty() else {}
		"signature":
			if not target.has("point"):
				return {}
			var sp: Variant = target["point"]
			if not _is_vec(sp) or not _in_arena(sim, Vector2(sp)):
				return {}
			return {"point": Vector2(sp)}
	return {}


func play(sim, side: String, card_id: String, target: Dictionary, auto: bool = false) -> bool:
	var check := can_play(sim, side, card_id, target, auto)
	if not bool(check["ok"]):
		if not auto:
			sim.emit_event("card_rejected", {"side": side, "card_id": card_id, "reason": String(check["reason"])})
		return false
	var card := find_card(side, card_id)
	var cost: int = int(check["cost"])
	var resolved := resolve_target(sim, side, card, target)
	var st: Dictionary = sides[side]
	var hand: Array = st["hand"]
	if String(card["kind"]) == "swap":
		# 常驻：不移除，进入最短间隔
		st["swap_cd_left"] = maxf(0.0, float(sim.config.card("swap").get("min_interval", 0.0)))
	sim.emit_event("card_played", {
		"side": side,
		"card_id": card_id,
		"def_id": String(card["def_id"]),
		"kind": String(card["kind"]),
		"arg": String(card["arg"]),
		"unit_id": String(card["unit_id"]),
		"target": resolved.duplicate(),
		"cost": cost,
		"auto": auto,
	})
	if cost != 0:
		st["pokeballs"] = int(st["pokeballs"]) - cost
		sim.emit_event("pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"]), "delta": -cost, "reason": "card"})
	var def: Dictionary = sim.config.card(String(card["def_id"]))
	match String(card["kind"]):
		"swap":
			sim.swap_in(side, String(resolved["unit_id"]), false)
		"shield":
			sim.apply_shield(sim.units[String(resolved["unit_id"])], float(def.get("duration", 0.0)), float(def.get("damage_reduction", 0.0)))
		"partner":
			sim.summon_partner(side, String(resolved["unit_id"]), float(def.get("duration", 0.0)))
		"evolve":
			sim.evolve_unit(sim.units[String(resolved["unit_id"])])
		"signature":
			var owner = sim.units[String(card["unit_id"])]
			owner.signature_charge = 0.0
			owner.signature_ready_time = 0.0
			owner.signature_cooldown = maxf(0.0, float(def.get("cooldown_after_play", 0.0)))
			sim.start_signature(owner, String(card["move_id"]), Vector2(resolved["point"]))
	return true


# ---------------------------------------------------------------- 卡牌目标查询

# 见 battle_sim.card_targets。card_id 不在手牌时按卡牌定义 id 解析目标列表（signature 必须是手牌实例）：
# preview=false 时每个目标的 ok / reason 与 can_play_card 一致（ok=false，reason 为 card_not_in_hand，
# 对战已结束时为 battle_over）；preview=true 时按"假设手里有这张牌"计算（卡面预览用）。
func card_targets(sim, side: String, card_id: String, preview: bool = false) -> Array:
	var out: Array = []
	if not sim.sides.has(side):
		return out
	var card := find_card(side, card_id)
	var held := not card.is_empty()
	if not held:
		var def: Dictionary = sim.config.card(card_id)
		var kind: String = sim.config.card_kind(card_id)
		if def.is_empty() or not KINDS.has(kind) or kind == "signature":
			return out
		card = {"card_id": "", "def_id": card_id, "kind": kind, "arg": String(def.get("arg", "")), "unit_id": "", "move_id": ""}
	var cost := int(sim.config.card(String(card["def_id"])).get("cost", 0))
	match String(card["kind"]):
		"swap", "partner":
			var cur := String(sim.active.get(side, ""))
			for uid in sim.teams.get(side, []):
				if String(uid) == cur:
					continue
				var u = sim.units.get(uid)
				if u == null:
					continue
				var reason := "fainted" if not u.is_alive() else _check(sim, side, card, {"unit_id": u.id}, cost, false)
				out.append(_target_entry(sim, u, reason))
		"evolve", "shield":
			var a = sim.get_active_unit(side)
			if a != null:
				var e := _target_entry(sim, a, _check(sim, side, card, {"unit_id": a.id}, cost, false))
				if String(card["kind"]) == "evolve":
					var nxt: int = mini(a.evolution_stage + 1, a.max_evolution_stage)
					e["next_stage"] = nxt
					e["max_stage"] = a.max_evolution_stage
					e["next_name_key"] = _stage_name_key(sim, a, nxt)
				out.append(e)
			if String(card["kind"]) == "shield":
				for ally in sim.sides:
					if String(ally) == side or not sim.same_team(side, String(ally)):
						continue
					var protected_unit = sim.get_active_unit(String(ally))
					if protected_unit != null:
						out.append(_target_entry(sim, protected_unit, _check(sim, side, card, {"unit_id": protected_unit.id}, cost, false)))
		"signature":
			var owner = sim.units.get(String(card["unit_id"]))
			if owner != null:
				var p: Vector2 = sim.arena.clamp_to_bounds(owner.position, 0.0)
				var e2 := _target_entry(sim, owner, _check(sim, side, card, {"point": p}, cost, false))
				e2["move_id"] = String(card["move_id"])
				out.append(e2)
	if not held and not preview:
		# 不在手中：与 can_play_card 相同的牌级原因覆盖每个目标
		var not_held := _check(sim, side, {}, {}, 0, false)
		for e3 in out:
			e3["ok"] = false
			e3["reason"] = not_held
	return out


func _target_entry(sim, u, reason: String) -> Dictionary:
	return {
		"unit_id": u.id,
		"creature_id": u.creature_id,
		"stage": u.evolution_stage,
		"name_key": _stage_name_key(sim, u, u.evolution_stage),
		"ok": reason == "",
		"reason": reason,
	}


static func _stage_name_key(sim, u, stage: int) -> String:
	var creature: Dictionary = sim.config.creature(u.creature_id)
	var evo: Variant = creature.get("evolution", {})
	if evo is Dictionary and (evo as Dictionary).get("stages", []) is Array:
		for s in (evo as Dictionary)["stages"]:
			if s is Dictionary and int((s as Dictionary).get("stage", 0)) == stage:
				return String((s as Dictionary).get("name_key", "pokemon.%s.stage%d" % [u.creature_id, stage]))
	return "pokemon.%s.stage%d" % [u.creature_id, stage]


# ---------------------------------------------------------------- 快照

func snapshot_sides(sim) -> Dictionary:
	var out := {}
	for side in sim.sides:
		out[side] = get_side_state(side)
	return out


# 只有 viewer_side 的手牌可见；viewer_side 为 "" 时所有席位的手牌都不可见（只记张数）。
func load_snapshot(sim, sides_snap: Dictionary, viewer_side: String, hand_snap: Array) -> void:
	ensure_sides(sim)
	for side in sim.sides:
		var src: Dictionary = sides_snap.get(side, {}) if sides_snap.get(side, {}) is Dictionary else {}
		var st: Dictionary = sides.get(side, {})
		st["pokeballs"] = int(src.get("pokeballs", 0))
		st["pokeball_progress"] = float(src.get("pokeball_progress", 0.0))
		st["draw_progress"] = float(src.get("draw_progress", 0.0))
		st["swap_cd_left"] = float(src.get("swap_cooldown", 0.0))
		var hand: Array = []
		if side == viewer_side:
			for c in hand_snap:
				if not c is Dictionary:
					continue
				var d: Dictionary = c
				hand.append({
					"card_id": String(d.get("card_id", "")),
					"def_id": String(d.get("def_id", "")),
					"kind": String(d.get("kind", "")),
					"arg": String(d.get("arg", "")),
					"unit_id": String(d.get("unit_id", "")),
					"move_id": String(d.get("move_id", "")),
				})
			hidden_hand_count[side] = -1
			hidden_random_count[side] = -1
		else:
			hidden_hand_count[side] = int(src.get("hand_count", 0))
			hidden_random_count[side] = int(src.get("random_hand_count", maxi(0, int(src.get("hand_count", 0)) - 1)))
		st["hand"] = hand
		sides[side] = st
		if side == viewer_side:
			# 去重并保证常驻换人牌在首位、ID 不变（旧快照没有时补建）
			ensure_fixed_cards(sim, side)
			ensure_signature_cards(sim, side)


# ---------------------------------------------------------------- 工具

static func _res(sim, group: String) -> Dictionary:
	var v: Variant = sim.config.section("resources").get(group, {})
	return v as Dictionary if v is Dictionary else {}


static func _is_vec(v: Variant) -> bool:
	return typeof(v) == TYPE_VECTOR2 or typeof(v) == TYPE_VECTOR2I


static func _in_arena(sim, p: Vector2) -> bool:
	return p.x >= 0.0 and p.y >= 0.0 and p.x <= sim.arena.size.x and p.y <= sim.arena.size.y
