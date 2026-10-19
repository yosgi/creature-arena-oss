extends RefCounted

# 卡牌规则：精灵球、抽牌进度、加权抽牌、专属绝招蓄力、出牌校验与生效。
# 状态归本对象所有，由 battle_sim 每 tick 调用；生效时回调 sim 的公开辅助方法（swap_in / apply_shield /
# set_terrain / start_signature）。sim 参数无类型，避免循环 preload。
# 抽牌只用本方的 sim.draw_rng[side]（与公开流 sim.rng 隔离，输出不影响任何公开状态），
# 保证同种子同输入逐 tick 一致，且对手无法从公开快照 / 伤害数值反推本方手牌。

const TIME_EPSILON := 0.000001
const SIDES: Array[String] = ["player", "opponent"]
const KINDS: Array[String] = ["swap", "shield", "terrain", "signature"]

# side -> { pokeballs: int, pokeball_progress: float, draw_progress: float,
#           hand: Array[卡牌实例], next_card: int, draw_reason: String }
var sides: Dictionary = {}
# 客户端镜像：看不到的手牌只记张数。side -> int，-1 表示手牌内容已知。
var hidden_hand_count: Dictionary = {}


func setup(sim) -> void:
	var pb := _res(sim, "pokeballs")
	var start_balls := clampi(int(pb.get("start", 0)), 0, maxi(0, int(pb.get("max", 0))))
	for side in SIDES:
		sides[side] = {
			"pokeballs": start_balls,
			"pokeball_progress": 0.0,
			"draw_progress": 0.0,
			"hand": [],
			"next_card": 0,
			"draw_reason": "natural",
		}
		hidden_hand_count[side] = -1


# 开局发手牌（reason=start）。需在双方首发单位派出之后调用（swap 权重依赖后备情况）。
func deal_start_hands(sim) -> void:
	var dr := _res(sim, "draw")
	var n := mini(int(dr.get("start_hand", 0)), int(dr.get("hand_max", 0)))
	for side in SIDES:
		for i in n:
			var def_id := _pick_draw(sim, side)
			if def_id == "":
				break
			add_card(sim, side, def_id, "start")


# ---------------------------------------------------------------- 每 tick

func tick(sim, dt: float) -> void:
	for side in SIDES:
		_tick_pokeballs(sim, side, dt)
		_tick_draw(sim, side, dt)
		_tick_signature(sim, side, dt)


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


func _tick_draw(sim, side: String, dt: float) -> void:
	var interval: float = float(_res(sim, "draw").get("natural_interval", 0.0))
	if interval > 0.0:
		_add_draw_progress(sim, side, dt / interval, "natural")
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


# 进度满且手牌有空位时立即抽一张。
func _settle_draw(sim, side: String) -> void:
	var st: Dictionary = sides[side]
	var hand_max: int = int(_res(sim, "draw").get("hand_max", 0))
	while float(st["draw_progress"]) >= 1.0 - TIME_EPSILON and normal_hand_count(side) < hand_max:
		var def_id := _pick_draw(sim, side)
		if def_id == "":
			break
		st["draw_progress"] = maxf(0.0, float(st["draw_progress"]) - 1.0)
		add_card(sim, side, def_id, String(st["draw_reason"]))
	if normal_hand_count(side) >= hand_max:
		st["draw_progress"] = minf(1.0, float(st["draw_progress"]))


# 在场且非 entering 的单位蓄力；下场保留暂停；满后生成专属牌并停在 1.0。
func _tick_signature(sim, side: String, dt: float) -> void:
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field() or u.state == "entering":
		return
	if u.signature_move_id == "" or sim.config.move(u.signature_move_id).is_empty():
		return
	if u.signature_cooldown > TIME_EPSILON:
		var rest: float = u.signature_cooldown - dt
		u.signature_cooldown = rest if rest > TIME_EPSILON else 0.0
		return
	if find_signature_card(side, u.id).is_empty():
		var secs: float = float(sim.config.card("signature").get("charge_seconds", 0.0))
		if secs > 0.0:
			u.signature_charge = minf(1.0, u.signature_charge + dt / secs)
	_check_signature_ready(sim, u)


func _check_signature_ready(sim, u) -> void:
	if u.signature_charge < 1.0 - TIME_EPSILON:
		return
	u.signature_charge = 1.0
	if not find_signature_card(u.side, u.id).is_empty():
		return
	var card := add_card(sim, u.side, "signature", "", u.id, u.signature_move_id)
	sim.emit_event("signature_ready", {"side": u.side, "unit_id": u.id, "card": card.duplicate()})


# ---------------------------------------------------------------- 战斗事件

# 一次伤害结算后：受击方推进精灵球进度，攻击方推进抽牌进度与在场攻击者的绝招蓄力。
func on_damage(sim, attacker, target, amount: int, move_id: String) -> void:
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
	if attacker == null or attacker.side == target.side:
		return
	var dr := _res(sim, "draw")
	var draw_gain := minf(float(dr.get("per_hit_cap", 0.0)), ratio * float(dr.get("on_damage_dealt_per_hp_ratio", 0.0)))
	if draw_gain > 0.0:
		_add_draw_progress(sim, attacker.side, draw_gain, "hit")
		_settle_draw(sim, attacker.side)
	# 绝招蓄力：只给在场（非 entering）且正在蓄力的攻击者；绝招本身的伤害不给自己充能
	if String(sim.config.move(move_id).get("kind", "")) == "signature":
		return
	if String(sim.active.get(attacker.side, "")) != attacker.id or not attacker.is_on_field() or attacker.state == "entering":
		return
	if attacker.signature_move_id == "" or attacker.signature_cooldown > TIME_EPSILON:
		return
	if not find_signature_card(attacker.side, attacker.id).is_empty():
		return
	var sig: Dictionary = sim.config.card("signature")
	var sig_gain := minf(float(sig.get("per_hit_cap", 0.0)), ratio * float(sig.get("on_damage_dealt_per_hp_ratio", 0.0)))
	if sig_gain > 0.0:
		attacker.signature_charge = minf(1.0, attacker.signature_charge + sig_gain)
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


# ---------------------------------------------------------------- 手牌

func add_card(sim, side: String, def_id: String, reason: String, unit_id: String = "", move_id: String = "") -> Dictionary:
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


# 加权抽牌：signature 不在池中；本方没有存活后备时 swap 权重为 0。按定义 id 排序遍历，结果只取决于 sim.draw_rng[side]。
func _pick_draw(sim, side: String) -> String:
	var defs: Dictionary = sim.config.section("cards")
	var ids: Array = defs.keys()
	ids.sort()
	var no_bench: bool = sim.get_bench_units(side).is_empty()
	var pool: Array[String] = []
	var weights: Array[float] = []
	var total := 0.0
	for id in ids:
		var def_id := String(id)
		var kind: String = sim.config.card_kind(def_id)
		if kind == "signature" or not KINDS.has(kind):
			continue
		var w := float((defs[id] as Dictionary).get("weight", 0.0))
		if kind == "swap" and no_bench:
			w = 0.0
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


func normal_hand_count(side: String) -> int:
	var n := 0
	for c in sides[side]["hand"]:
		if String((c as Dictionary)["kind"]) != "signature":
			n += 1
	return n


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
		return {"pokeballs": 0, "pokeball_progress": 0.0, "draw_progress": 0.0, "hand_count": 0}
	var st: Dictionary = sides[side]
	var hidden: int = int(hidden_hand_count.get(side, -1))
	return {
		"pokeballs": int(st["pokeballs"]),
		"pokeball_progress": float(st["pokeball_progress"]),
		"draw_progress": float(st["draw_progress"]),
		"hand_count": hidden if hidden >= 0 else (st["hand"] as Array).size(),
	}


# card_id 可以是手牌实例 id，也可以直接是卡牌定义 id；都找不到返回 0。
func get_card_cost(sim, card_id: String, side: String) -> int:
	var card := find_card(side, card_id)
	var def_id: String = String(card["def_id"]) if not card.is_empty() else card_id
	return int(sim.config.card(def_id).get("cost", 0))


# ---------------------------------------------------------------- 出牌

func can_play(sim, side: String, card_id: String, target: Dictionary) -> Dictionary:
	var card := find_card(side, card_id)
	var cost := 0
	if not card.is_empty():
		cost = int(sim.config.card(String(card["def_id"])).get("cost", 0))
	var reason := _check(sim, side, card, target, cost)
	return {"ok": reason == "", "reason": reason, "cost": cost}


# 校验顺序：对战状态 → 手牌 → 卡牌定义 → 场上状态 → 费用 → 目标。
func _check(sim, side: String, card: Dictionary, target: Dictionary, cost: int) -> String:
	if sim.is_over:
		return "battle_over"
	if not SIDES.has(side):
		return "card_not_in_hand"
	# 最后一只倒地到本 tick 结算 is_over 之间也视为对战结束
	if not sim.side_has_alive(side) or not sim.side_has_alive(sim.other_side(side)):
		return "battle_over"
	if card.is_empty():
		return "card_not_in_hand"
	var def_id := String(card["def_id"])
	var kind := String(card["kind"])
	if sim.config.card(def_id).is_empty() or not KINDS.has(kind):
		return "unknown_card"
	var st: Dictionary = sides[side]
	match kind:
		"swap":
			var cur = sim.get_active_unit(side)
			if cur != null and cur.state == "entering":
				return "swap_in_progress"
			if sim.get_bench_units(side).is_empty():
				return "no_bench"
		"terrain":
			var arg := String(card["arg"])
			if arg == "" or arg == "neutral" or sim.config.terrain(arg).is_empty():
				return "unknown_card"
			if arg == sim.terrain:
				return "same_terrain"
		"signature":
			if sim.config.move(String(card["move_id"])).is_empty():
				return "unknown_card"
			var owner = sim.units.get(String(card["unit_id"]))
			if owner == null or String(sim.active.get(side, "")) != owner.id or not owner.is_alive() or not owner.is_on_field():
				return "owner_not_active"
			if owner.state == "entering" or owner.state == "channeling":
				return "unit_busy"
			if owner.signature_cooldown > TIME_EPSILON:
				return "signature_cooldown"
	if int(st["pokeballs"]) < cost:
		return "insufficient_pokeballs"
	if resolve_target(sim, side, card, target).is_empty():
		return "invalid_target"
	return ""


# 把请求的 target 解析为实际生效目标；非法返回 {}。terrain 无目标时返回 {"field": true} 以区分非法。
func resolve_target(sim, side: String, card: Dictionary, target: Dictionary) -> Dictionary:
	match String(card["kind"]):
		"swap":
			if target.has("unit_id"):
				var uid := String(target["unit_id"])
				if uid == "" or sim.pick_swap_target(side, uid) == "":
					return {}
				return {"unit_id": uid}
			var auto: String = sim.get_swap_target(side)
			return {"unit_id": auto} if auto != "" else {}
		"shield":
			var cur = sim.get_active_unit(side)
			if cur == null or not cur.is_alive() or not cur.is_on_field():
				return {}
			if target.has("unit_id") and String(target["unit_id"]) != cur.id:
				return {}
			return {"unit_id": cur.id}
		"terrain":
			if not target.has("point"):
				return {"field": true}
			var p: Variant = target["point"]
			if not _is_vec(p) or not _in_arena(sim, Vector2(p)):
				return {}
			return {"point": Vector2(p)}
		"signature":
			if not target.has("point"):
				return {}
			var sp: Variant = target["point"]
			if not _is_vec(sp) or not _in_arena(sim, Vector2(sp)):
				return {}
			return {"point": Vector2(sp)}
	return {}


func play(sim, side: String, card_id: String, target: Dictionary) -> bool:
	var check := can_play(sim, side, card_id, target)
	if not bool(check["ok"]):
		sim.emit_event("card_rejected", {"side": side, "card_id": card_id, "reason": String(check["reason"])})
		return false
	var card := find_card(side, card_id)
	var cost: int = int(check["cost"])
	var resolved := resolve_target(sim, side, card, target)
	if resolved.has("field"):
		resolved = {}
	var st: Dictionary = sides[side]
	var hand: Array = st["hand"]
	for i in hand.size():
		if String((hand[i] as Dictionary)["card_id"]) == card_id:
			hand.remove_at(i)
			break
	sim.emit_event("card_played", {
		"side": side,
		"card_id": card_id,
		"def_id": String(card["def_id"]),
		"kind": String(card["kind"]),
		"arg": String(card["arg"]),
		"unit_id": String(card["unit_id"]),
		"target": resolved.duplicate(),
		"cost": cost,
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
		"terrain":
			sim.set_terrain(String(card["arg"]), side)
		"signature":
			var owner = sim.units[String(card["unit_id"])]
			owner.signature_charge = 0.0
			owner.signature_cooldown = maxf(0.0, float(def.get("cooldown_after_play", 0.0)))
			sim.start_signature(owner, String(card["move_id"]), Vector2(resolved["point"]))
	# 手牌满时停在 1.0 的抽牌进度：空出位置后立即抽
	_settle_draw(sim, side)
	return true


# ---------------------------------------------------------------- 快照

func snapshot_sides() -> Dictionary:
	var out := {}
	for side in SIDES:
		out[side] = get_side_state(side)
	return out


# viewer_side 为 "" 时双方手牌都不可见。
func load_snapshot(sides_snap: Dictionary, viewer_side: String, hand_snap: Array) -> void:
	for side in SIDES:
		var src: Dictionary = sides_snap.get(side, {}) if sides_snap.get(side, {}) is Dictionary else {}
		var st: Dictionary = sides.get(side, {})
		st["pokeballs"] = int(src.get("pokeballs", 0))
		st["pokeball_progress"] = float(src.get("pokeball_progress", 0.0))
		st["draw_progress"] = float(src.get("draw_progress", 0.0))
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
		else:
			hidden_hand_count[side] = int(src.get("hand_count", 0))
		st["hand"] = hand
		sides[side] = st


# ---------------------------------------------------------------- 工具

static func _res(sim, group: String) -> Dictionary:
	var v: Variant = sim.config.section("resources").get(group, {})
	return v as Dictionary if v is Dictionary else {}


static func _is_vec(v: Variant) -> bool:
	return typeof(v) == TYPE_VECTOR2 or typeof(v) == TYPE_VECTOR2I


static func _in_arena(sim, p: Vector2) -> bool:
	return p.x >= 0.0 and p.y >= 0.0 and p.x <= sim.arena.size.x and p.y <= sim.arena.size.y
