extends RefCounted

# 对手战术 AI：按 config.tactics 每 decision_interval 秒评估一次换人 / 改场地。
# 只通过 sim.can_execute / sim.execute_command 下指令，与玩家走同一条校验路径。

var side: String = "opponent"
var _timer: float = 0.0


func _init(p_side: String = "opponent") -> void:
	side = p_side


func update(sim, dt: float) -> void:
	var cfg: Dictionary = sim.config.section("tactics")
	if not bool(cfg.get("opponent_enabled", true)):
		return
	var interval: float = maxf(0.0001, float(cfg.get("decision_interval", 1.0)))
	_timer += dt
	if _timer + 0.000001 < interval:
		return
	_timer -= interval
	decide(sim)


# 一次决策：先考虑换人，再考虑改地形；每次最多下一条指令。返回是否执行了指令。
func decide(sim) -> bool:
	if sim.is_over:
		return false
	var cfg: Dictionary = sim.config.section("tactics")
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive():
		return false
	# 1) 在场 HP 低于阈值且有更健康的存活后备：换人
	var threshold: float = float(cfg.get("swap_hp_threshold", 0.35))
	if u.hp_ratio() < threshold:
		var best_id := ""
		var best_ratio: float = u.hp_ratio()
		for b in sim.get_bench_units(side):
			if b.is_alive() and b.hp_ratio() > best_ratio:
				best_ratio = b.hp_ratio()
				best_id = b.id
		if best_id != "" and bool(sim.can_execute(side, "swap", best_id).get("ok", false)):
			return sim.execute_command(side, "swap", best_id)
	# 2) 当前中性且存在对在场单位属性有利的地形：改地形
	if sim.terrain == "neutral":
		var terrains: Dictionary = sim.config.section("terrains")
		for terrain_id in terrains.keys():
			var tid := String(terrain_id)
			if tid == "neutral":
				continue
			if sim.config.terrain_type_multiplier(tid, u.type) > 1.0:
				if bool(sim.can_execute(side, "terrain", tid).get("ok", false)):
					return sim.execute_command(side, "terrain", tid)
	return false
