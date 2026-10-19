extends RefCounted

# 战术 AI（v3）：每 decision_interval 秒按手牌评估一次，最多打出一张牌。
# 只通过 sim.can_play_card / sim.play_card 出牌，与玩家走同一条校验路径（不会产生 card_rejected）。
# 是否启用由 sim.set_tactics_enabled 控制。
# 优先级：被敌方绝招预警覆盖 → 护盾；低血有更健康后备 → 换人；低血受压 → 护盾；
# 未到最终阶段且状态尚可 → 进化；交战中且有可召队员 → 伙伴；专属牌（未到最终阶段，或满级时抢在自动之前有多目标）→ 手动绝招。
const TIME_EPSILON := 0.000001
# 进化：在场单位 HP 比例低于此值时不投资进化（更可能被换下或倒地）。
const EVOLVE_MIN_HP := 0.35
# 伙伴：敌我距离小于此值视为交战；在场单位 HP 比例低于此值时优先召肉盾 / 辅助。
const ENGAGED_RANGE := 320.0
const PARTNER_DEFENSIVE_HP := 0.5
# 手动绝招在满级时只在能命中此数量以上敌人时抢先（否则交给自动释放）。
const MANUAL_MULTI_HITS := 2
# 属性克制换人：在场单位对敌方主战的克制比（攻击倍率 / 受击倍率）不高于 BAD_MATCHUP、
# 后备不低于 GOOD_MATCHUP 且 HP 比例不低于 MATCHUP_SWAP_MIN_HP 时换上；两次克制换人至少间隔 MATCHUP_SWAP_GAP 秒。
const BAD_MATCHUP := 0.5
const GOOD_MATCHUP := 1.0
const MATCHUP_SWAP_MIN_HP := 0.5
const MATCHUP_SWAP_GAP := 10.0
# 进化换人：在场单位已是最终阶段、手里至少 EVOLVE_SWAP_CARDS 张进化牌时，换上未满级且健康（HP 比例不低于
# EVOLVE_SWAP_MIN_HP）、不被克制的后备来用掉进化牌。
const EVOLVE_SWAP_CARDS := 2
const EVOLVE_SWAP_MIN_HP := 0.6

var side: String = "opponent"
var _timer: float = 0.0
var _last_matchup_swap: float = -INF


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


# 一次决策，返回是否打出了牌。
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
		var best_id := low_hp_swap_target(sim, side, u, enemy)
		if best_id != "" and _try_kind(sim, hand, "swap", {"unit_id": best_id}):
			return true
	# 2b) 属性被克制且有克制对手的健康后备：换人
	if u.state != "channeling" and enemy != null and enemy.is_alive() and sim.elapsed - _last_matchup_swap >= MATCHUP_SWAP_GAP:
		var swap_id := matchup_swap_target(sim, side, u, enemy)
		if swap_id != "" and _try_kind(sim, hand, "swap", {"unit_id": swap_id}):
			_last_matchup_swap = sim.elapsed
			return true
	# 3) HP 低于护盾阈值且正受压（敌方前摇 / 施放中 / 有敌方投射物在飞）：护盾
	if not u.has_shield() and u.hp_ratio() < float(cfg.get("shield_hp_threshold", 0.5)) and _under_pressure(sim):
		if _try_kind(sim, hand, "shield", {"unit_id": u.id}):
			return true
	# 3b) 满级在场且进化牌积压：换上可进化的后备
	if u.state != "channeling" and sim.elapsed - _last_matchup_swap >= MATCHUP_SWAP_GAP:
		var evo_id := evolve_swap_target(sim, side, u, enemy, hand)
		if evo_id != "" and _try_kind(sim, hand, "swap", {"unit_id": evo_id}):
			_last_matchup_swap = sim.elapsed
			return true
	# 4) 进化：未到最终阶段、不在入场 / 施法、HP 尚可
	if not u.is_final_stage() and u.hp_ratio() >= EVOLVE_MIN_HP:
		if _try_kind(sim, hand, "evolve", {"unit_id": u.id}):
			return true
	# 5) 伙伴：交战中、本方无伙伴，按局势挑选队员
	if enemy != null and enemy.is_alive() and u.position.distance_to(enemy.position) < ENGAGED_RANGE:
		var pid := pick_partner(sim, side, u)
		if pid != "" and _try_kind(sim, hand, "partner", {"unit_id": pid}):
			return true
	# 6) 专属绝招：未到最终阶段时手动打出；满级时多目标才抢先，否则交给单位 AI 自动释放
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) != "signature" or String(card["unit_id"]) != u.id:
			continue
		var aim: Dictionary = sim.best_signature_aim(u, String(card["move_id"]))
		if aim.is_empty() or int(aim["hits"]) <= 0:
			continue
		if u.is_final_stage() and int(aim["hits"]) < MANUAL_MULTI_HITS:
			continue
		if _try(sim, card, {"point": aim["point"]}):
			return true
	return false


# 克制比：u 的伤害招式对 enemy 的最大属性倍率 / enemy 伤害招式对 u 的最大属性倍率。
static func matchup(sim, u, enemy) -> float:
	return _best_multiplier(sim, u, enemy) / maxf(0.01, _best_multiplier(sim, enemy, u))


static func _best_multiplier(sim, attacker, defender) -> float:
	var best := 0.0
	for move_id in attacker.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		var kind := String(mv.get("kind", ""))
		if kind != "melee" and kind != "projectile":
			continue
		best = maxf(best, sim.config.type_multiplier(String(mv.get("type", "normal")), defender.type))
	return maxf(best, 0.01)


# 在场单位被克制（克制比或攻击倍率不高于 BAD_MATCHUP）时可换上的后备：攻击倍率与克制比都不低于
# GOOD_MATCHUP、足够健康，取克制比最高者；没有返回 ""。
static func matchup_swap_target(sim, p_side: String, u, enemy) -> String:
	if enemy == null or (matchup(sim, u, enemy) > BAD_MATCHUP and _best_multiplier(sim, u, enemy) > BAD_MATCHUP):
		return ""
	var best := ""
	var best_score := GOOD_MATCHUP - 0.0001
	for b in sim.get_bench_units(p_side):
		if b.hp_ratio() < MATCHUP_SWAP_MIN_HP or _best_multiplier(sim, b, enemy) < GOOD_MATCHUP:
			continue
		var score := matchup(sim, b, enemy)
		if score > best_score:
			best_score = score
			best = b.id
	return best


# 进化换人目标：在场单位满级且手里进化牌积压时，选未满级、健康、不被克制的后备；没有返回 ""。
static func evolve_swap_target(sim, p_side: String, u, enemy, hand: Array) -> String:
	if not u.is_final_stage():
		return ""
	var n := 0
	for c in hand:
		if String((c as Dictionary)["kind"]) == "evolve":
			n += 1
	if n < EVOLVE_SWAP_CARDS:
		return ""
	var best := ""
	var best_score := -INF
	for b in sim.get_bench_units(p_side):
		if b.is_final_stage() or b.hp_ratio() < EVOLVE_SWAP_MIN_HP:
			continue
		var score: float = b.hp_ratio()
		if enemy != null and enemy.is_alive():
			var m := matchup(sim, b, enemy)
			if m < GOOD_MATCHUP:
				continue
			score += m
		if score > best_score:
			best_score = score
			best = b.id
	return best


# 低血换人目标：比在场单位健康的后备中，按"HP 比例 + 克制加成"选最优；没有返回 ""。
static func low_hp_swap_target(sim, p_side: String, u, enemy) -> String:
	var best := ""
	var best_score := -INF
	for b in sim.get_bench_units(p_side):
		if b.hp_ratio() <= u.hp_ratio():
			continue
		var score: float = b.hp_ratio()
		if enemy != null and enemy.is_alive():
			score += 0.25 * clampf(log(matchup(sim, b, enemy)) / log(2.0), -2.0, 2.0)
		if score > best_score:
			best_score = score
			best = b.id
	return best


# 伙伴人选：在场单位低血时优先辅助 / 肉盾，否则优先输出；同类按 HP 比例。无可召返回 ""。
static func pick_partner(sim, p_side: String, active_unit) -> String:
	var defensive: bool = active_unit.hp_ratio() < PARTNER_DEFENSIVE_HP
	var best := ""
	var best_score := -INF
	for uid in sim.get_partner_targets(p_side):
		var b = sim.units[uid]
		var score: float = b.hp_ratio()
		var support_like: bool = b.role == "support" or b.role == "tank"
		if defensive == support_like:
			score += 1.0
		if score > best_score:
			best_score = score
			best = uid
	return best


func _under_telegraph(sim, u) -> bool:
	for t in sim.telegraphs:
		if String(t["side"]) != side and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	return false


func _under_pressure(sim) -> bool:
	for e in sim.get_on_field_units(sim.other_side(side)):
		if e.state == "attacking" or e.state == "channeling":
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
