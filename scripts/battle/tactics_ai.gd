extends RefCounted

# 战术 AI（v2）：每 decision_interval 秒按手牌评估一次，最多打出一张牌。
# 只通过 sim.can_play_card / sim.play_card 出牌，与玩家走同一条校验路径（不会产生 card_rejected）。
# 是否启用由 sim.set_tactics_enabled 控制。
const TIME_EPSILON := 0.000001

var side: String = "opponent"
var _timer: float = 0.0


func _init(p_side: String = "opponent") -> void:
	side = p_side


func update(sim, dt: float) -> void:
	var cfg: Dictionary = sim.config.section("tactics")
	var interval: float = maxf(0.0001, float(cfg.get("decision_interval", 1.0)))
	_timer += dt
	if _timer + TIME_EPSILON < interval:
		return
	_timer -= interval
	decide(sim)


# 一次决策，返回是否打出了牌。优先级：
# 敌方绝招预警覆盖己方 → 护盾；低血有后备 → 换人；低血受压 → 护盾；有利地形 → 地形；绝招就绪且敌在射程 → 绝招。
func decide(sim) -> bool:
	if sim.is_over:
		return false
	var cfg: Dictionary = sim.config.section("tactics")
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field():
		return false
	var enemy = sim.get_active_unit(sim.other_side(side))
	var hand: Array = sim.get_hand(side)
	# 1) 敌方绝招预警覆盖在场单位：护盾
	if not u.has_shield() and _under_telegraph(sim, u):
		if _try_kind(sim, hand, "shield", {"unit_id": u.id}):
			return true
	# 2) HP 低于阈值且有更健康的存活后备：换人（施放绝招时不换，免得自己取消）
	if u.state != "channeling" and u.hp_ratio() < float(cfg.get("swap_hp_threshold", 0.35)):
		var best_id := ""
		var best_ratio: float = u.hp_ratio()
		for b in sim.get_bench_units(side):
			if b.hp_ratio() > best_ratio:
				best_ratio = b.hp_ratio()
				best_id = b.id
		if best_id != "" and _try_kind(sim, hand, "swap", {"unit_id": best_id}):
			return true
	# 3) HP 低于护盾阈值且正受压（敌方前摇 / 施放中 / 有敌方投射物在飞）：护盾
	if not u.has_shield() and u.hp_ratio() < float(cfg.get("shield_hp_threshold", 0.5)) and _under_pressure(sim, enemy):
		if _try_kind(sim, hand, "shield", {"unit_id": u.id}):
			return true
	# 4) 对己方在场单位有利、且当前地形对己方不利或中性：地形
	if sim.config.terrain_type_multiplier(sim.terrain, u.type) <= 1.0:
		for c in hand:
			var card: Dictionary = c
			if String(card["kind"]) != "terrain" or String(card["arg"]) == sim.terrain:
				continue
			if sim.config.terrain_type_multiplier(String(card["arg"]), u.type) > 1.0 and _try(sim, card, {}):
				return true
	# 5) 绝招就绪且敌方在射程内：瞄准敌方位置（按 aim_lead 预判）
	if enemy != null and enemy.is_targetable():
		for c in hand:
			var card: Dictionary = c
			if String(card["kind"]) != "signature" or String(card["unit_id"]) != u.id:
				continue
			var aim := aim_signature(sim, u, enemy, String(card["move_id"]))
			if aim.x >= 0.0 and _try(sim, card, {"point": aim}):
				return true
	return false


# 绝招瞄准点：敌方在射程内时返回预判位置，否则返回 (-1, -1)。
static func aim_signature(sim, u, enemy, move_id: String) -> Vector2:
	var mv: Dictionary = sim.config.move(move_id)
	var reach: float = float(mv.get("range", 0.0))
	if String(mv.get("shape", "circle")) == "line":
		reach += float(mv.get("width", 0.0)) * 0.5
	else:
		reach += float(mv.get("radius", 0.0)) * 0.5
	if u.position.distance_to(enemy.position) > reach:
		return Vector2(-1, -1)
	var lead: float = clampf(sim.config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var aim: Vector2 = enemy.position + enemy.velocity * float(mv.get("windup", 0.0)) * lead
	return sim.arena.clamp_to_bounds(aim, 0.0)


func _under_telegraph(sim, u) -> bool:
	for t in sim.telegraphs:
		if String(t["side"]) != side and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	return false


func _under_pressure(sim, enemy) -> bool:
	if enemy != null and (enemy.state == "attacking" or enemy.state == "channeling"):
		return true
	for p in sim.projectiles:
		if String(p["side"]) != side:
			return true
	return false


func _try_kind(sim, hand: Array, kind: String, target: Dictionary) -> bool:
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) == kind:
			return _try(sim, card, target)
	return false


func _try(sim, card: Dictionary, target: Dictionary) -> bool:
	var card_id := String(card["card_id"])
	if not bool(sim.can_play_card(side, card_id, target).get("ok", false)):
		return false
	return sim.play_card(side, card_id, target)
