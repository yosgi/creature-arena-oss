extends SceneTree

# Shared base of the suites that prove one creature family: check bookkeeping and the exit code.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var checks := 0
var failures := 0


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func finish(suite: String) -> void:
	if failures == 0:
		print("PASS %s: %d checks" % [suite, checks])
	quit(mini(failures, 1))
