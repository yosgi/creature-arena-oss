extends SceneTree
# 1v1 进化线循环赛的一个分片（由 round_robin.py 并行启动）。
# 默认第 1 阶段开局，进化由真实手牌和战术 AI 决定；RR_START_STAGE=max 仅用于最终形态专项对照。
# 环境变量：RR_SHARD / RR_SHARDS（分片序号 / 总数）、RR_SEEDS（每个对局每个座位的种子数）、RR_OUT（结果 JSON 路径）。
# RR_SEED_OFFSET 指定种子区段（默认 0）；RR_RNG_BASE + seed * 101 + flip，与 Python 保存的 seed 一致。
# RR_ADVENTURE=1 只选择公开冒险路线，加载该模式的实际招式和数值。
# 旁路 .meta.json 记录配置指纹、开局阶段、宝可梦池及种子参数。
# RR_FAMS 可限制为涉及指定进化线的对局，适合做局部改动的快速回归。
# 每对宝可梦按种子 × 交换座位各打一场，双方都开战术 AI；结果按对局逐条写出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")

func _initialize() -> void:
	var shard := int(OS.get_environment("RR_SHARD"))
	var shards := maxi(1, int(OS.get_environment("RR_SHARDS")))
	var seeds := maxi(1, int(OS.get_environment("RR_SEEDS")))
	var seed_offset := maxi(0, int(OS.get_environment("RR_SEED_OFFSET")))
	var rng_base := int(OS.get_environment("RR_RNG_BASE")) if OS.has_environment("RR_RNG_BASE") else 9000
	var adventure := OS.get_environment("RR_ADVENTURE") == "1"
	var out_path := OS.get_environment("RR_OUT")
	var opening_stage := OS.get_environment("RR_START_STAGE")
	var focus: Array = OS.get_environment("RR_FAMS").split(",", false)
	var cfg = BattleConfig.load_default()
	var fams: Array = cfg.section("creatures").keys()
	if adventure:
		cfg = cfg.for_adventure()
		fams = ContentIndex.load_adventure_roster()
	fams.sort()
	var results: Array = []
	var index := 0
	for i in fams.size():
		for j in range(i + 1, fams.size()):
			if not focus.is_empty() and not focus.has(fams[i]) and not focus.has(fams[j]):
				continue
			index += 1
			if index % shards != shard:
				continue
			for s in seeds:
				for flip in 2:
					var a: String = fams[j] if flip == 1 else fams[i]
					var b: String = fams[i] if flip == 1 else fams[j]
					var result := _play(cfg, a, b, rng_base + (s + seed_offset) * 101 + flip, opening_stage)
					result.merge({"a": a, "b": b, "seed": s + seed_offset}, true)
					results.append(result)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(results))
	f.close()
	var meta := FileAccess.open(out_path + ".meta.json", FileAccess.WRITE)
	meta.store_string(JSON.stringify({"config_hash": cfg.fingerprint(), "families": fams, "start_stage": opening_stage,
		"seed_offset": seed_offset, "seeds": seeds, "adventure": adventure, "rng_base": rng_base}))
	meta.close()
	quit()


# 返回胜负及双方实际达到的最高进化阶段，用于发现“开局第 1 阶段，但从未进化”的假测试。
func _play(cfg, a: String, b: String, rng_seed: int, opening_stage: String) -> Dictionary:
	var a_stage := int(cfg.data["creatures"][a]["evolution"]["max_stage"]) if opening_stage == "max" else 1
	var b_stage := int(cfg.data["creatures"][b]["evolution"]["max_stage"]) if opening_stage == "max" else 1
	var m := {"mode": "1v1", "seats": [
		{"side": "player", "roster": [a], "start_stage": a_stage},
		{"side": "opponent", "roster": [b], "start_stage": b_stage}]}
	var sim = BattleSim.new(cfg, rng_seed, {}, m)
	sim.set_tactics("player", true)
	sim.set_tactics("opponent", true)
	var a_peak := a_stage
	var b_peak := b_stage
	var a_evolutions := 0
	var b_evolutions := 0
	# 正式对局的时限来自配置（目前 480 秒）；留一秒兜底，避免脚本错误造成无限循环。
	var time_cap: float = cfg.get_float("sim", "match_time_limit", 480.0) + 1.0
	while not sim.is_over and sim.elapsed < time_cap:
		sim.step()
		for ev in sim.drain_events():
			if String(ev.get("type", "")) != "evolved":
				continue
			if String(ev.get("side", "")) == "player":
				a_peak = maxi(a_peak, int(ev.get("stage", 1)))
				a_evolutions += 1
			elif String(ev.get("side", "")) == "opponent":
				b_peak = maxi(b_peak, int(ev.get("stage", 1)))
				b_evolutions += 1
	var winner := "draw"
	if sim.winner == "player":
		winner = "a"
	elif sim.winner == "opponent":
		winner = "b"
	return {"winner": winner, "seconds": sim.elapsed, "a_peak_stage": a_peak, "b_peak_stage": b_peak,
		"a_evolutions": a_evolutions, "b_evolutions": b_evolutions}
