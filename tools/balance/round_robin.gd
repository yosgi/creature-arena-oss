extends SceneTree
# One shard of the 1v1 round robin, started by round_robin.py. Every pair plays each seed from both
# seats with the tactics AI on both sides. Environment:
#   RR_SHARD, RR_SHARDS   shard number and count
#   RR_SEEDS              seeds per pair and seat; RR_SEED_OFFSET skips the first ones
#   RR_RNG_BASE           a match uses base + seed * 101 + flip
#   RR_START_STAGE=max    start at the final form instead of stage 1
#   RR_ADVENTURE=1        only public adventure families, with adventure moves and numbers
#   RR_FAMS               only pairs with one of these families
#   RR_OUT                result path; .meta.json beside it records config fingerprint and settings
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


# Returns the result and the highest stage each side reached, to reveal matches that never evolved.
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
	# The config sets the time limit; one more second avoids an endless loop after a script error.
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
