extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const TrainingSession := preload("res://scripts/app/training_session.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _run() -> void:
	var config = BattleConfig.load_default()
	var training := TrainingSession.new(config)
	training.fixed_seed = 101
	training.start()
	_test_roster(training)
	_test_movement(training)
	_test_battle(training)
	await _test_screen(training)
	_test_linked_ranged_moves(training)
	training.dispose()
	if failures == 0:
		print("PASS test_training_mode")
	quit(failures)


func _test_roster(training: TrainingSession) -> void:
	for entry in training.content.forms:
		var id: String = entry["id"]
		var creature: Dictionary = training.config.creature(training.content.family_of(id))
		var stage: int = training.content.form_stage(id)
		var resolved := String(BattleUnit.stage_entry(creature, stage).get("form_id", ""))
		_check(not creature.is_empty() and stage > 0 and resolved == id and training.can_select_form(id),
			"%s can be selected as its exact form" % id)
	_check(training.sim.match_issues.is_empty() and training.sim.get_active_unit("player").form_id == "charizard",
		"training starts with the selected final form")
	_check(training.sim.get_active_unit("player").move_ids.has("adventure_flame_pounce"), "training includes adventure's third skill")
	_check(training.set_fighter("opponent", "articuno") and training.sim.get_active_unit("opponent").form_id == "articuno",
		"training accepts a catalog-only form without a save")
	_check(training.set_fighter("player", "pichu") and training.sim.get_active_unit("player").form_id == "pichu",
		"training spawns the precise early-stage form")
	_check(training.set_fighter("player", "pikachu") and training.sim.get_active_unit("player").form_id == "pikachu"
		and training.sim.get_active_unit("opponent").form_id == "articuno", "both seats can independently pick any evolution stage")
	for form in ["vaporeon", "jolteon", "flareon", "espeon", "umbreon", "scizor"]:
		_check(training.can_select_form(form), "%s stays available for training" % form)
	_check(not training.set_fighter("player", "invalid"), "invalid form leaves match intact")


func _test_movement(training: TrainingSession) -> void:
	_check(training.opponent_mode == BattleSim.TrainingOpponent.MOVE_ONLY, "the default opponent moves without attacking")
	var sim = training.sim
	var player = sim.get_active_unit("player")
	var opponent = sim.get_active_unit("opponent")
	var player_origin: Vector2 = player.position
	var opponent_origin: Vector2 = opponent.position
	var enemy_offense := false
	for i in 240:
		sim.step()
		for event in sim.drain_events():
			if event["type"] in ["attack_started", "skill_used", "signature_telegraph"] and event.get("unit_id") == opponent.id:
				enemy_offense = true
			if event["type"] == "damage" and event.get("source_id") == opponent.id:
				enemy_offense = true
	_check(player.position.distance_to(player_origin) > 30.0 and opponent.position.distance_to(opponent_origin) > 30.0,
		"both fighters use their normal movement AI")
	_check(not enemy_offense, "move-only opponent does not attack or cast offensive effects")
	_check(player.hp == player.max_hp and opponent.hp == opponent.max_hp, "movement practice keeps both fighters at full HP")


func _test_battle(training: TrainingSession) -> void:
	training.set_fighter("player", "charizard")
	training.set_fighter("opponent", "blastoise")
	training.set_opponent_mode(BattleSim.TrainingOpponent.STATIONARY)
	var sim = training.sim
	var dummy = sim.get_active_unit("opponent")
	var player = sim.get_active_unit("player")
	for i in 40:
		sim.step()
	var position: Vector2 = dummy.position
	player.position = position + Vector2(0, 100)
	var saw_player_hit := false
	for i in 180:
		sim.step()
		for event in sim.drain_events():
			_check(not (event["type"] == "attack_started" and event.get("unit_id") == dummy.id), "idle dummy does not attack")
			if event["type"] == "damage" and event["target_id"] == dummy.id:
				saw_player_hit = saw_player_hit or int(event["amount"]) > 0
				_check(int(event["hp"]) == int(event["max_hp"]), "hit event keeps full HP")
	_check(dummy.position == position and saw_player_hit, "stationary dummy can be hit while keeping its position in this ranged fixture")

	training.set_opponent_mode(BattleSim.TrainingOpponent.FIGHT)
	sim = training.sim
	dummy = sim.get_active_unit("opponent")
	player = sim.get_active_unit("player")
	for i in 40:
		sim.step()
	dummy.position = player.position + Vector2(0, -85)
	var saw_opponent_hit := false
	for i in 270:
		sim.step()
		for event in sim.drain_events():
			if event["type"] == "damage" and event["target_id"] == player.id:
				saw_opponent_hit = saw_opponent_hit or int(event["amount"]) > 0
	_check(saw_opponent_hit, "active opponent lands real hits")
	_check(player.hp == player.max_hp and dummy.hp == dummy.max_hp, "both sides retain full HP while attacking")
	_check(sim._status_damage(player, "burn", 50, dummy.id) == 50 and player.hp == player.max_hp, "periodic damage never drains health")
	_check(sim.identity.deal_fixed(sim, player, dummy, "", 1000, false) > 0 and dummy.hp == dummy.max_hp,
		"identity damage uses the same lock")
	training.cast_ultimate()
	_check(player.state == "channeling", "training ultimate launches an actual windup")
	sim.elapsed = 10000.0
	sim._check_end()
	_check(not sim.is_over, "training never times out")


func _test_linked_ranged_moves(training: TrainingSession) -> void:
	training.fixed_seed = 81
	training.set_fighter("opponent", "lapras")
	training.set_opponent_mode(BattleSim.TrainingOpponent.STATIONARY)
	for form in ["vaporeon", "ninetales"]:
		training.set_fighter("player", form)
		var sim = training.sim
		var player = sim.get_active_unit("player")
		var opponent = sim.get_active_unit("opponent")
		var flank_shots := 0
		for i in 420:
			sim.step()
			for ev in sim.drain_events():
				if ev.get("unit_id") != player.id:
					continue
				if ev["type"] == "projectile_launched" and ev.get("followup_style") == "water_flank":
					flank_shots += 1
				elif ev["type"] == "fox_flame_released":
					flank_shots += 1
		_check(flank_shots >= (4 if form == "vaporeon" else 3),
			"%s AI uses its full projectile follow-up against a stationary target" % form)
		_check(player.hp == player.max_hp and opponent.hp == opponent.max_hp,
			"linked ranged moves leave both training HP bars full")


func _test_screen(training: TrainingSession) -> void:
	var menu := MenuScreen.new()
	root.add_child(menu)
	_check(menu.find_child("Training", true, false) is Button, "training is reachable from the main menu")
	menu.free()
	var screen := BattleScreen.new()
	root.add_child(screen)
	screen.setup(training, null)
	await process_frame
	await process_frame
	var controls = screen.training_controls
	_check(controls != null and controls.field_rect().size.y > 300.0, "training fits the arena independently of the ordinary HUD")
	var ticker := screen.ticker
	_check(ticker.size.y > 0.0 and ticker.size.y < controls.field_rect().position.y, "training reserves space for the top skill ticker")
	training.sim.drain_events()
	ticker.clear()
	var fighter = training.sim.get_active_unit("player")
	training.sim.emit_event("status_applied", {"unit_id": fighter.id, "status": "haste"})
	training.update(0.0)
	screen.call("_dispatch_events")
	ticker.call("_process", 0.05)
	var line := ticker.get_child(0) as Label
	_check(line.text.contains(BattleText.resolve(BattleText.status_ref("haste"))), "status feedback appears in the top ticker")
	ticker.call("handle_combat_event", {"type": "beam_clash"}, training.sim, "player")
	ticker.call("_process", 0.7)
	_check(line.text == Loc.t("battle.ticker.beam_clash"), "beam clashes take priority in the ticker")
	ticker.clear()
	ticker.handle_combat_event({"type": "attack_started", "unit_id": fighter.id, "move_id": fighter.move_ids[0]}, training.sim, "player")
	ticker.call("_process", 0.05)
	var adventure_move := "adventure_flame_pounce"
	ticker.handle_combat_event({"type": "attack_started", "unit_id": fighter.id, "move_id": adventure_move}, training.sim, "player")
	ticker.call("_process", 0.7)
	_check(line.text.contains(Loc.move_name(adventure_move)), "the named Adventure skill takes precedence over a basic attack in the ticker")
	controls.player_button.pressed.emit()
	var picker = controls.picker
	await process_frame
	_check(picker.cells.size() == training.content.forms.size() and picker.cells.has("charizard")
		and picker.cells.has("charmander") and picker.cells.has("articuno"), "the dex picker lists every playable form")
	_check(picker.scroll.get_v_scroll_bar().max_value > picker.scroll.get_v_scroll_bar().page, "the grid has a scrollable viewport")
	picker.scroll.scroll_vertical = 600
	await process_frame
	_check(picker.scroll.scroll_vertical > 0, "the picker reaches later rows")
	picker.search_edit.text = "mewtwo"
	picker.search_edit.text_changed.emit("mewtwo")
	_check(picker.visible_ids == ["mewtwo"], "the shared Pokédex search filters available training forms")
	var row: Button = picker.cells["mewtwo"]["button"]
	row.pressed.emit()
	_check(controls.picker == null and training.sim.get_active_unit("player").form_id == "mewtwo",
		"picking from the active screen swaps the correct side immediately")
	controls.opponent_button.pressed.emit()
	var rival_picker = controls.picker
	rival_picker.search_edit.text = "#144"
	rival_picker.search_edit.text_changed.emit("#144")
	_check(rival_picker.visible_ids == ["articuno"], "the opponent picker can find a catalog-only form by number")
	(rival_picker.cells["articuno"]["button"] as Button).pressed.emit()
	_check(controls.picker == null and training.sim.get_active_unit("opponent").form_id == "articuno"
		and training.sim.get_active_unit("player").form_id == "mewtwo", "picking a new opponent preserves the player's choice")
	controls.behavior_button.pressed.emit()
	_check(training.opponent_mode == BattleSim.TrainingOpponent.STATIONARY and controls.behavior_button.text == Loc.t(
		"training.behavior.stationary"), "the button can select a fixed target")
	controls.behavior_button.pressed.emit()
	_check(training.opponent_mode == BattleSim.TrainingOpponent.MOVE_ONLY and controls.behavior_button.text == Loc.t(
		"training.behavior.move"), "the button can return to movement practice")
	controls.behavior_button.pressed.emit()
	_check(training.opponent_mode == BattleSim.TrainingOpponent.FIGHT and controls.behavior_button.text == Loc.t(
		"training.behavior.fight"), "the button can return to sparring")
	screen.free()
