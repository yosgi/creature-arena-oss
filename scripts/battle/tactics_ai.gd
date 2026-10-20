extends RefCounted

# 战术 AI（v4）：每 decision_interval 秒按手牌评估一次，最多打出一张牌。
# 只通过 sim.can_play_card / sim.play_card 出牌，与玩家走同一条校验路径（不会产生 card_rejected）。
# 是否启用与出牌画像由 sim.set_tactics(side, enabled, profile_id) 控制（set_tactics_enabled 为旧别名）。
# 优先级：被敌方绝招预警覆盖 → 护盾；低血有更健康后备 → 换人；低血受压 → 护盾；
# 之后按画像的 priority 依次尝试 进化 / 伙伴 / 手动绝招（default：进化 → 伙伴 → 绝招）。
# 画像（config.tactics_profiles）只调参数与顺序，不复制逻辑；参数缺省 = 下方常量 + config.tactics 的旧键。
# 2v2：只针对敌队（主要敌人 = 最近的敌方主战），卡牌只打本席位的宝可梦。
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

# 画像参数缺省值（default 画像 = 旧版行为）。
const DEFAULT_PARAMS := {
	"decision_interval": 1.0,
	"swap_hp_threshold": 0.35,
	"shield_hp_threshold": 0.5,
	"evolve_min_hp": EVOLVE_MIN_HP,
	"engaged_range": ENGAGED_RANGE,
	"partner_defensive_hp": PARTNER_DEFENSIVE_HP,
	"manual_multi_hits": MANUAL_MULTI_HITS,
	"matchup_swap": true,
	"evolve_swap_cards": EVOLVE_SWAP_CARDS,
	"evolve_swap_min_hp": EVOLVE_SWAP_MIN_HP,
	"pokeball_reserve": 0,
	"priority": ["evolve", "partner", "signature"],
}
# config.tactics 中可被画像覆盖的旧键（default 画像沿用 config.tactics 的值）。
const LEGACY_KEYS := ["decision_interval", "swap_hp_threshold", "shield_hp_threshold"]
const PRIORITY_STEPS := ["evolve", "partner", "signature"]

var side: String = "opponent"
var profile_id: String = "default"
var _params: Dictionary = {}
var _timer: float = 0.0
var _last_matchup_swap: float = -INF


func _init(p_side: String = "opponent") -> void:
	side = p_side


# 合并参数：DEFAULT_PARAMS ← config.tactics 旧键 ← config.tactics_profiles[profile]。
static func resolve_params(config, p_profile: String) -> Dictionary:
	var out := DEFAULT_PARAMS.duplicate(true)
	var legacy: Dictionary = config.section("tactics")
	for k in LEGACY_KEYS:
		if legacy.has(k):
			out[k] = legacy[k]
	var prof: Variant = config.section("tactics_profiles").get(p_profile, {})
	if prof is Dictionary:
		for k in prof:
			if out.has(String(k)):
				out[String(k)] = (prof as Dictionary)[k]
	var pri: Array = []
	if out["priority"] is Array:
		for s in out["priority"]:
			if PRIORITY_STEPS.has(String(s)) and not pri.has(String(s)):
				pri.append(String(s))
	out["priority"] = pri
	return out


func set_profile(config, p_profile: String) -> void:
	profile_id = p_profile
	_params = resolve_params(config, p_profile)


func params(sim) -> Dictionary:
	if _params.is_empty():
		_params = resolve_params(sim.config, profile_id)
	return _params


func update(sim, dt: float) -> void:
	var interval: float = maxf(0.0001, float(params(sim).get("decision_interval", 1.0)))
	_timer += dt
	if _timer + TIME_EPSILON < interval:
		return
	_timer -= interval
	decide(sim)


# 一次决策，返回是否打出了牌。
func decide(sim) -> bool:
	if sim.is_over:
		return false
	var cfg := params(sim)
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field():
		return false
	var enemy = sim.primary_enemy(side, u.position)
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
	if bool(cfg.get("matchup_swap", true)) and u.state != "channeling" and enemy != null and enemy.is_alive() and sim.elapsed - _last_matchup_swap >= MATCHUP_SWAP_GAP:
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
		var evo_id := evolve_swap_target(sim, side, u, enemy, hand, int(cfg["evolve_swap_cards"]), float(cfg["evolve_swap_min_hp"]))
		if evo_id != "" and _try_kind(sim, hand, "swap", {"unit_id": evo_id}):
			_last_matchup_swap = sim.elapsed
			return true
	# 4–6) 按画像顺序：进化 / 伙伴 / 手动绝招
	for step in cfg["priority"]:
		match String(step):
			"evolve":
				if _step_evolve(sim, u, hand, cfg):
					return true
			"partner":
				if _step_partner(sim, u, enemy, hand, cfg):
					return true
			"signature":
				if _step_signature(sim, u, hand, cfg):
					return true
	return false


# 进化：未到最终阶段、不在入场 / 施法、HP 尚可。
func _step_evolve(sim, u, hand: Array, cfg: Dictionary) -> bool:
	if u.is_final_stage() or u.hp_ratio() < float(cfg["evolve_min_hp"]):
		return false
	return _try_kind(sim, hand, "evolve", {"unit_id": u.id}, int(cfg["pokeball_reserve"]))


# 伙伴：交战中、本队无伙伴，按局势挑选队员。
func _step_partner(sim, u, enemy, hand: Array, cfg: Dictionary) -> bool:
	if enemy == null or not enemy.is_alive() or u.position.distance_to(enemy.position) >= float(cfg["engaged_range"]):
		return false
	var pid := pick_partner(sim, side, u, float(cfg["partner_defensive_hp"]))
	return pid != "" and _try_kind(sim, hand, "partner", {"unit_id": pid}, int(cfg["pokeball_reserve"]))


# 专属绝招：未到最终阶段时手动打出；满级时命中数达到 manual_multi_hits 才抢先，否则交给单位 AI 自动释放。
func _step_signature(sim, u, hand: Array, cfg: Dictionary) -> bool:
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) != "signature" or String(card["unit_id"]) != u.id:
			continue
		var aim: Dictionary = sim.best_signature_aim(u, String(card["move_id"]))
		if aim.is_empty() or int(aim["hits"]) <= 0:
			continue
		if u.is_final_stage() and int(aim["hits"]) < int(cfg["manual_multi_hits"]):
			continue
		if _try(sim, card, {"point": aim["point"]}, int(cfg["pokeball_reserve"])):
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
static func evolve_swap_target(sim, p_side: String, u, enemy, hand: Array, min_cards: int = EVOLVE_SWAP_CARDS, min_hp: float = EVOLVE_SWAP_MIN_HP) -> String:
	if not u.is_final_stage():
		return ""
	var n := 0
	for c in hand:
		if String((c as Dictionary)["kind"]) == "evolve":
			n += 1
	if n < min_cards:
		return ""
	var best := ""
	var best_score := -INF
	for b in sim.get_bench_units(p_side):
		if b.is_final_stage() or b.hp_ratio() < min_hp:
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
static func pick_partner(sim, p_side: String, active_unit, defensive_hp: float = PARTNER_DEFENSIVE_HP) -> String:
	var defensive: bool = active_unit.hp_ratio() < defensive_hp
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
		if not sim.same_team(String(t["side"]), side) and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	return false


func _under_pressure(sim) -> bool:
	for e in sim.enemy_on_field_units(side):
		if e.state == "attacking" or e.state == "channeling":
			return true
	for p in sim.projectiles:
		if not sim.same_team(String(p["side"]), side):
			return true
	return false


# reserve：打出后至少留下的精灵球数（defensive 画像为护盾留球；0 = 不限制）。
func _try_kind(sim, hand: Array, kind: String, target: Dictionary, reserve: int = 0) -> bool:
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) == kind:
			return _try(sim, card, target, reserve)
	return false


func _try(sim, card: Dictionary, target: Dictionary, reserve: int = 0) -> bool:
	var card_id := String(card["card_id"])
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	if not bool(check.get("ok", false)):
		return false
	if reserve > 0 and int(sim.get_side_state(side)["pokeballs"]) - int(check.get("cost", 0)) < reserve:
		return false
	return sim.play_card(side, card_id, target)
