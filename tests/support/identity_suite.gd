extends SceneTree

# Shared base of the identity suites: check bookkeeping and scripted, noise-free battles.

#   godot --headless --path . -s res://tests/creatures/test_identity_a_ref.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _run(name: String, fn: Callable) -> void:
	_current = name
	var before := _failures.size()
	fn.call()
	print(("ok   " if _failures.size() == before else "FAIL ") + name)


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current, label])
	return ok


func _cfg(mutate: Callable = Callable()):
	var cfg = BattleConfig.load_default()
	var d: Dictionary = cfg.data
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	# Fixed actions removed resources.draw; writing to a missing key would abort this override.
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = [100000.0, 100000.0, 100000.0]
	(d["barrels"] as Dictionary)["interval"] = 0.0
	(d["tactics"] as Dictionary)["opponent_enabled"] = false
	(d["damage"] as Dictionary)["variance"] = 0.0
	((d["combat"] as Dictionary)["crit"] as Dictionary)["stage_rates"] = [0.0, 0.0, 0.0, 0.0]
	if mutate.is_valid():
		mutate.call(d)
	return cfg


func _sim(cfg, rng_seed: int = 1, p_match: Dictionary = {}):
	var sim = BattleSim.new(cfg, rng_seed, {}, p_match)
	for i in 600:
		var busy := false
		for u in sim.all_on_field_units():
			if u.state == "entering":
				busy = true
		if not busy:
			break
		sim.step()
	sim.drain_events()
	return sim


func _match(a_roster: Array, b_roster: Array, a_stage: int = 1, b_stage: int = 1) -> Dictionary:
	return {"mode": "1v1", "seats": [{"side": "player", "roster": a_roster, "start_stage": a_stage}, {"side": "opponent", "roster": b_roster, "start_stage": b_stage}]}


func _freeze(sim) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		u.base_speed = 0.0
		u.speed = 0.0
		u.action_cooldown = 1.0e6


func _steps(sim, secs: float, sink: Array = []) -> void:
	for i in int(round(secs * float(sim.tick_rate))):
		sim.step()
		sink.append_array(sim.drain_events())


func _find(evs: Array, type: String, filter: Dictionary = {}) -> Array:
	var out: Array = []
	for ev in evs:
		if String(ev.get("type", "")) != type:
			continue
		var ok := true
		for k in filter:
			if not ev.has(k) or ev[k] != filter[k]:
				ok = false
				break
		if ok:
			out.append(ev)
	return out


func _finish(suite: String) -> void:
	if _failures.is_empty():
		print("PASS %s: %d checks, 0 failures" % [suite, _passes])
		quit(0)
		return
	for failure in _failures:
		printerr("FAIL ", failure)
	printerr("%s: %d checks passed, %d FAILED" % [suite, _passes, _failures.size()])
	quit(1)
