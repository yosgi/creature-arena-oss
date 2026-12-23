extends SceneTree

const UnitView := preload("res://scripts/view/unit_view.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")

func _initialize() -> void:
	var view := UnitView.new()
	view.state = "idle"
	view.on_damaged(false)
	if view.hurt_timer != 0.0 or view.shake_timer != 0.0 or view.anim_name == "hurt" or view.flash_timer <= 0.0:
		printerr("FAIL light hit played hurt animation")
		quit(1)
		return
	view.on_damaged(true)
	if view.hurt_timer <= 0.0 or view.shake_timer <= 0.0 or view.anim_name != "hurt":
		printerr("FAIL heavy hit did not play hurt animation")
		quit(1)
		return
	if ArenaView.is_heavy_hit({"amount": 10, "max_hp": 100, "move_id": "tackle"}) \
			or not ArenaView.is_heavy_hit({"amount": 18, "max_hp": 100, "move_id": "tackle"}) \
			or not ArenaView.is_heavy_hit({"amount": 10, "max_hp": 100, "move_id": "tackle", "critical": true}) \
			or ArenaView.is_heavy_hit({"amount": 30, "max_hp": 100, "move_id": ""}):
		printerr("FAIL heavy hit classification")
		quit(1)
		return
	# Only heavy, critical and signature hits stop the frame, scaled by damage share between two
	# limits
	var light := ArenaView.hit_stop_time({"amount": 10, "max_hp": 100, "move_id": "tackle"}, "melee")
	var heavy := ArenaView.hit_stop_time({"amount": 20, "max_hp": 100, "move_id": "tackle"}, "melee")
	var huge := ArenaView.hit_stop_time({"amount": 90, "max_hp": 100, "move_id": "tackle"}, "melee")
	var crit := ArenaView.hit_stop_time({"amount": 5, "max_hp": 100, "move_id": "tackle", "critical": true}, "melee")
	var sig := ArenaView.hit_stop_time({"amount": 5, "max_hp": 100, "move_id": "close_combat"}, "signature")
	var tick := ArenaView.hit_stop_time({"amount": 40, "max_hp": 100, "move_id": "toxic", "periodic": true}, "status")
	if light != 0.0 or tick != 0.0 or heavy < ArenaView.HIT_STOP_MIN or huge <= heavy or huge > UnitView.HIT_STOP_MAX \
			or crit < 0.065 or sig < 0.065:
		printerr("FAIL hit-stop durations light=%s heavy=%s huge=%s crit=%s sig=%s tick=%s" % [light, heavy, huge, crit, sig, tick])
		quit(1)
		return
	# Limit per request
	var once := UnitView.new()
	if absf(once.hit_stop(5.0) - UnitView.HIT_STOP_MAX) > 0.0001:
		printerr("FAIL single hit-stop is not capped")
		quit(1)
		return
	# The heaviest hit on every frame: the stop stays within the chain limit and the picture mostly
	# moves
	var dt := 1.0 / 60.0
	var spam := UnitView.new()
	var run := 0.0
	var longest := 0.0
	var frozen := 0.0
	for f in 240:
		spam.hit_stop(UnitView.HIT_STOP_MAX)
		var vd := spam.tick_hit_stop(dt)
		frozen += dt - vd
		if vd < dt - 0.00001:
			run += dt - vd
		else:
			longest = maxf(longest, run)
			run = 0.0
	longest = maxf(longest, run)
	var bound := 4.0 * UnitView.HIT_STOP_CHAIN / (UnitView.HIT_STOP_CHAIN + UnitView.HIT_STOP_RECOVER) + UnitView.HIT_STOP_CHAIN
	if longest > UnitView.HIT_STOP_CHAIN + 0.0001 or frozen > bound or frozen <= 0.0:
		printerr("FAIL repeated hits stack hit-stop: longest=%.3f frozen=%.3f bound=%.3f" % [longest, frozen, bound])
		quit(1)
		return
	# Two heavy hits far apart each stop in full
	var spaced := UnitView.new()
	var granted: Array[float] = []
	for hit in 3:
		granted.append(spaced.hit_stop(0.07))
		for f in 30:
			spaced.tick_hit_stop(dt)
	for g in granted:
		if absf(g - 0.07) > 0.0001:
			printerr("FAIL spaced heavy hits lost their hit-stop: %s" % str(granted))
			quit(1)
			return
	print("PASS test_combat_feel: light and heavy hits are distinct")
	quit(0)
