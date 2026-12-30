extends SceneTree

# End to end solo play from the main scene: menu, practice, every kind of card through the HUD, a
# refusal, the result, a rematch and back to the menu. Runs once with local sprites and once with
# forced placeholders.
const MAIN_SCENE := "res://scenes/main.tscn"
const CaptureLogger := preload("res://tests/support/capture_logger.gd")
const OwnSaves := preload("res://tests/support/own_saves.gd")
const DT := 1.0 / 30.0
const MAX_SECONDS := 300.0


# The main scene saves like the real game.
var saves := OwnSaves.new()
var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var seen_events: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		print("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run_all.call_deferred()


func _run_all() -> void:
	await _run_match(false)
	await _run_match(true)
	# The audio thread frees playbacks later; wait some frames so that exit reports no resources in
	# use
	for i in 10:
		await process_frame
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_integration: %d checks" % checks)
		quit(0)
	else:
		printerr("test_integration: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _battle(main: Node) -> Node:
	return main.get_node_or_null("BattleScreen")


# Steps session, battle screen and animations by hand, and records the event types.
func _tick(main: Node, seconds: float) -> void:
	var steps := int(round(seconds / DT))
	for i in steps:
		var battle := _battle(main)
		if battle == null:
			return
		main._process(DT)
		var sim = main.session.sim
		# battle_screen would drain the events in _process, so drain and dispatch them here
		var events: Array = main.session.drain_events()
		for ev in events:
			seen_events[str(ev.get("type", ""))] = true
			battle.arena_view.handle_event(ev)
			battle.hud.handle_event(ev)
		battle.arena_view._process(DT)
		battle.hud._process(DT)
		if sim != main.session.sim:
			return


func _wait_for(main: Node, cond: Callable, max_seconds: float) -> bool:
	var waited := 0.0
	while waited < max_seconds and not cond.call():
		_tick(main, 0.5)
		waited += 0.5
	return cond.call()


func _find_card(sim, kind: String) -> Dictionary:
	for c in sim.get_hand("player"):
		var card: Dictionary = c
		if str(card.get("kind", "")) == kind:
			return card
	return {}


func _balls(sim) -> int:
	return int(sim.get_side_state("player")["pokeballs"])


# Makes a card of this kind playable, waiting if needed. Returns the card or {}.
func _ready_card(main: Node, kind: String, max_seconds: float) -> Dictionary:
	var sim = main.session.sim
	var ok := _wait_for(main, func(): return sim.is_over or (not _find_card(sim, kind).is_empty()), max_seconds)
	if not ok or sim.is_over:
		return {}
	var card := _find_card(sim, kind)
	var cost: int = sim.get_card_cost(str(card["card_id"]), "player")
	# Top up the balls instead of waiting for them; this only speeds up the test
	var st: Dictionary = sim.rules.sides["player"]
	if int(st["pokeballs"]) < cost:
		st["pokeballs"] = cost
	return card


func _run_match(placeholders: bool) -> void:
	var tag := "placeholders" if placeholders else "local_assets"
	seen_events.clear()
	var main: Control = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main.get_node_or_null("MenuScreen") != null, tag + ": starts on menu")
	main.sprites.force_placeholders = placeholders
	main.start_solo()
	await process_frame
	await process_frame
	var battle := _battle(main)
	_check(battle != null, tag + ": solo opens battle screen")
	if battle == null:
		main.queue_free()
		return
	var hud: Control = battle.hud
	var sim = main.session.sim
	_check(sim != null and not main.session.is_remote(), tag + ": local sim")
	var field: Rect2 = hud.get_field_rect()
	# The arena starts below the slim header (timer and team dots)
	_check(field.size.y > hud.size.y * 0.5 and field.position.y > 0.0 and field.end.y < hud.size.y, tag + ": field rect sane %s" % field)

	# Without input the battle still causes damage and resources
	_tick(main, 12.0)
	_check(sim.elapsed > 11.0, tag + ": battle advances without input")
	var dmg := 0
	for id in sim.units:
		dmg += sim.units[id].max_hp - sim.units[id].hp
	_check(dmg > 0, tag + ": units deal damage automatically")
	# Nothing is drawn: the hand holds swap, shield, partner and evolve
	_check(not seen_events.has("card_drawn"), tag + ": no natural card draws")
	var kinds: Array = []
	for c in sim.get_hand("player"):
		kinds.append(str((c as Dictionary).get("kind", "")))
	for kind in ["swap", "shield", "partner", "evolve"]:
		_check(kinds.has(kind), tag + ": persistent %s action in hand" % kind)
	_check(seen_events.has("projectile_launched"), tag + ": projectiles fired")

	# A card not in hand is rejected and changes nothing
	var balls_before := _balls(sim)
	var hand_before: int = sim.get_hand("player").size()
	var feedback_before: String = hud.get_feedback_text()
	hud.card_play_requested.emit("player_c99999", {})
	# Refusals are immediate; check before time passes, so balls regained meanwhile do not interfere
	_check(_balls(sim) == balls_before and sim.get_hand("player").size() == hand_before, tag + ": bogus card rejected without side effects")
	_tick(main, DT)
	# The screen dispatches events on the frame of the play, so the HUD already shows the refusal
	_check(hud.get_feedback_text() != feedback_before, tag + ": rejection shown in HUD (%s)" % hud.get_feedback_text())

	# Too few balls: refused, and the card stays
	var any_card: Dictionary = {}
	for c in sim.get_hand("player"):
		if str((c as Dictionary).get("kind", "")) != "signature":
			any_card = c
			break
	if not any_card.is_empty():
		var st: Dictionary = sim.rules.sides["player"]
		var saved := int(st["pokeballs"])
		st["pokeballs"] = 0
		hud.card_play_requested.emit(str(any_card["card_id"]), {})
		_check(not _find_card_id(sim, str(any_card["card_id"])).is_empty(), tag + ": card stays in hand with no pokeballs")
		st["pokeballs"] = saved

	# Shield
	var shield := _ready_card(main, "shield", 60.0)
	if not shield.is_empty():
		var active = sim.get_active_unit("player")
		var b := _balls(sim)
		hud.card_play_requested.emit(str(shield["card_id"]), {"unit_id": active.id})
		_check(active.shield_time_left > 0.0, tag + ": shield applied")
		_check(_balls(sim) == b - sim.config.card("shield").get("cost", 1), tag + ": shield spends pokeballs")

	# Swap
	var swap := _ready_card(main, "swap", 90.0)
	# Wait until the active unit is neither entering nor channeling, to avoid swap_in_progress
	_wait_for(main, func():
		var a = sim.get_active_unit("player")
		return sim.is_over or (a != null and a.state != "entering" and a.state != "channeling"), 10.0)
	if not swap.is_empty() and not _find_card_id(sim, str(swap["card_id"])).is_empty() and sim.get_swap_target("player") != "" and not sim.is_over:
		var before: String = sim.active["player"]
		hud.card_play_requested.emit(str(swap["card_id"]), {"unit_id": sim.get_swap_target("player")})
		_check(sim.active["player"] != before, tag + ": swap card changes active unit")

	# Terrain
	var terrain := _ready_card(main, "terrain", 90.0)
	if not terrain.is_empty():
		var arg: String = str(terrain["arg"])
		if sim.terrain != arg:
			hud.card_play_requested.emit(str(terrain["card_id"]), {"point": Vector2(240, 300)})
			_check(sim.terrain == arg, tag + ": terrain card changes field to " + arg)
			_tick(main, 1.0)
			_check(battle.arena_view.get_terrain_renderer() != null, tag + ": terrain renderer exists")

	# Signature: wait for a full charge and aim at the enemy
	var sig_ok := _wait_for(main, func():
		if sim.is_over:
			return true
		var a = sim.get_active_unit("player")
		for c in sim.get_hand("player"):
			var card: Dictionary = c
			if str(card.get("kind", "")) == "signature" and a != null and str(card.get("unit_id", "")) == a.id and a.state != "entering":
				return true
		return false, 90.0)
	if sig_ok and not sim.is_over:
		var a = sim.get_active_unit("player")
		var foe = sim.get_active_unit("opponent")
		var sig_card: Dictionary = {}
		for c in sim.get_hand("player"):
			if str((c as Dictionary).get("kind", "")) == "signature" and str((c as Dictionary).get("unit_id", "")) == a.id:
				sig_card = c
		var st2: Dictionary = sim.rules.sides["player"]
		st2["pokeballs"] = maxi(int(st2["pokeballs"]), sim.get_card_cost(str(sig_card["card_id"]), "player"))
		var aim: Vector2 = foe.position if foe != null else Vector2(240, 120)
		hud.card_play_requested.emit(str(sig_card["card_id"]), {"point": aim})
		_check(sim.telegraphs.size() > 0, tag + ": signature telegraph appears")
		_check(a.state == "channeling", tag + ": caster channels")
		_wait_for(main, func(): return seen_events.has("signature_resolved") or seen_events.has("signature_cancelled"), 5.0)
		_check(seen_events.has("signature_resolved") or seen_events.has("signature_cancelled"), tag + ": signature resolves")
	else:
		_check(sim.is_over, tag + ": signature became ready before battle end")

	# Play to the end and the result overlay
	_wait_for(main, func(): return sim.is_over, MAX_SECONDS)
	_check(sim.is_over, tag + ": battle ends")
	_check(sim.winner in ["player", "opponent", "draw"], tag + ": winner decided (%s)" % sim.winner)
	_tick(main, 1.0)
	_check(hud.is_overlay_visible(), tag + ": result overlay shown")

	# Rematch creates a new sim; then back to the menu
	var old_sim = sim
	hud.restart_requested.emit()
	await process_frame
	_check(main.session != null and main.session.sim != old_sim and not main.session.sim.is_over, tag + ": rematch creates fresh sim")
	var battle2 := _battle(main)
	if battle2 != null:
		battle2.hud.exit_requested.emit()
	await process_frame
	await process_frame
	_check(main.get_node_or_null("MenuScreen") != null, tag + ": exit returns to menu")

	print("%s: winner=%s elapsed=%.1fs events=%d types" % [tag, old_sim.winner, old_sim.elapsed, seen_events.size()])
	main.queue_free()
	await process_frame


func _find_card_id(sim, card_id: String) -> Dictionary:
	for c in sim.get_hand("player"):
		if str((c as Dictionary).get("card_id", "")) == card_id:
			return c
	return {}
