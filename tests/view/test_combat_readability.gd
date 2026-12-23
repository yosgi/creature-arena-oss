extends SceneTree
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const AV := preload("res://scripts/view/arena_view.gd")
const HUD := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Loc.set_locale("en")
	var sim = BS.new(BC.load_default(), 3205)
	var view = AV.new()
	root.add_child(view)
	view.setup(sim, null)
	view.set_process(false)
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var before: Dictionary = sim.snapshot("player")
	for i in 10:
		view.handle_event({"type": "damage", "target_id": u.id, "source_id": enemy.id, "amount": 1, "periodic": true})
		view.handle_event({"type": "heal", "unit_id": u.id, "source_id": u.id, "amount": 2, "periodic": true})
	_check(view.get_floating_texts().is_empty(), "periodic ticks do not spam individual labels")
	view._process(0.71)
	_check("10" in view.get_floating_texts() and "+20" in view.get_floating_texts(), "window displays the full damage/healing totals, not a sampled tick")
	_check((view.get("_periodic_totals") as Dictionary).is_empty(), "flushed buckets are released")
	_check(sim.snapshot("player") == before, "feedback aggregation never alters simulation state")
	view.handle_event({"type": "damage", "target_id": u.id, "source_id": enemy.id, "amount": 3, "periodic": true})
	view.handle_event({"type": "unit_fainted", "unit_id": u.id})
	_check("3" in view.get_floating_texts(), "fainting flushes the final partial window")
	view.handle_event({"type": "heal", "unit_id": enemy.id, "amount": 4, "periodic": true})
	view.handle_event({"type": "battle_ended", "winner": "player", "reason": "time_limit"})
	_check("+4" in view.get_floating_texts(), "battle end flushes the final healing window")
	view.get("_texts").clear()
	for i in AV.MAX_TEXTS:
		view._push_text({"text": "important%d" % i, "priority": 2}, Vector2.ZERO, Color.WHITE, 48.0, 1.0, "")
	var prior: Array = view.get_floating_texts()
	view._push_text({"text": "tick", "priority": 0}, Vector2.ZERO, Color.WHITE, 24.0, 1.0, "")
	_check(view.get_floating_texts() == prior, "low priority ticks cannot evict major combat messages")
	view.get("_texts").clear()
	for i in AV.MAX_TEXTS:
		view._push_text({"text": str(i), "priority": 0}, Vector2.ZERO, Color.WHITE, 24.0, 1.0, "")
	view._push_text({"text": "CONTROL", "priority": 2}, Vector2.ZERO, Color.WHITE, 28.0, 1.0, "")
	_check("CONTROL" in view.get_floating_texts() and view.floating_text_count() <= AV.MAX_TEXTS, "important feedback replaces noise within the existing text budget")
	var hud = HUD.new()
	hud.setup(sim, "player")
	hud._feed("battle.feed.ball_from_damage", {}, Color.WHITE, 2.0, 0)
	var first: String = hud.get_feedback_text()
	hud._feed("battle.feed.shield_faded", {}, Color.WHITE, 2.0, 0)
	_check(hud.get_feedback_text() == first, "routine HUD messages hold long enough to read")
	hud._feed("battle.feed.rival_sig_charging", {"move": "test"}, Color.RED, 2.0, 3)
	_check(hud.get_feedback_text() != first, "an urgent warning can interrupt routine text immediately")
	hud.free()
	view.queue_free()
	await process_frame
	if failures.is_empty():
		print("PASS test_combat_readability")
		quit(0)
	else:
		for message in failures: printerr("FAIL: ", message)
		quit(1)

func _check(value: bool, label: String) -> void:
	if not value: failures.append(label)
