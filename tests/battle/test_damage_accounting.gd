extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

func _initialize() -> void:
	var sim = BattleSim.new(BattleConfig.load_default(), 17)
	var attacker = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	sim.drain_events()
	attacker.state = "idle"
	target.state = "idle"
	target.hp = 2
	var dealt: int = sim.apply_hit(attacker, target, "quick_attack")
	var observed := -1
	for ev in sim.drain_events():
		if str(ev.get("type", "")) == "damage" and str(ev.get("target_id", "")) == target.id:
			observed = int(ev["amount"])
	if dealt != 2 or observed != 2 or target.hp != 0:
		printerr("damage accounting: expected 2 HP lost, got return=%d event=%d hp=%d" % [dealt, observed, target.hp])
		quit(1)
		return
	print("PASS damage accounting: overkill counts only actual HP lost")
	quit(0)
