extends SceneTree
# 1v1 最终形态循环赛的一个分片（由 round_robin.py 并行启动）。
# 环境变量：RR_SHARD / RR_SHARDS（分片序号 / 总数）、RR_SEEDS（每个对局每个座位的种子数）、RR_OUT（结果 JSON 路径）。
# 每对宝可梦按种子 × 交换座位各打一场，双方都开战术 AI；结果按对局逐条写出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

const TIME_CAP := 200.0


func _initialize() -> void:
	var shard := int(OS.get_environment("RR_SHARD"))
	var shards := maxi(1, int(OS.get_environment("RR_SHARDS")))
	var seeds := maxi(1, int(OS.get_environment("RR_SEEDS")))
	var out_path := OS.get_environment("RR_OUT")
	var cfg = BattleConfig.load_default()
	var fams: Array = (cfg.data["creatures"] as Dictionary).keys()
	fams.sort()
	var results: Array = []
	var index := 0
	for i in fams.size():
		for j in range(i + 1, fams.size()):
			index += 1
			if index % shards != shard:
				continue
			for s in seeds:
				for flip in 2:
					var a: String = fams[j] if flip == 1 else fams[i]
					var b: String = fams[i] if flip == 1 else fams[j]
					results.append({"a": a, "b": b, "seed": s, "winner": _play(cfg, a, b, 9000 + s * 101 + flip)})
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(results))
	f.close()
	quit()


# 返回 "a" / "b" / "draw"
func _play(cfg, a: String, b: String, rng_seed: int) -> String:
	var m := {"mode": "1v1", "seats": [
		{"side": "player", "roster": [a], "start_stage": int(cfg.data["creatures"][a]["evolution"]["max_stage"])},
		{"side": "opponent", "roster": [b], "start_stage": int(cfg.data["creatures"][b]["evolution"]["max_stage"])}]}
	var sim = BattleSim.new(cfg, rng_seed, {}, m)
	sim.set_tactics("player", true)
	sim.set_tactics("opponent", true)
	while not sim.is_over and sim.elapsed < TIME_CAP:
		sim.step()
		sim.drain_events()
	if sim.winner == "player":
		return "a"
	if sim.winner == "opponent":
		return "b"
	return "draw"
