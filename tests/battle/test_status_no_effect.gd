extends SceneTree

# Feedback for type immunity, using Leech Seed from Ivysaur on Grass types:
# - core: a status move refused by immunity emits exactly one complete status_no_effect and no
# status_applied; other targets are seeded as usual. Sources other than a status move (no move_id,
# identity rules, damage moves, signatures) emit nothing; a protected immune target still does.
# The AI never picks such a move, so the test calls the resolver directly;
# - network: the event survives JSON and the per-seat filter, and both viewers get it;
# - view: floating text, a HUD line and a sound, in Chinese and English.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Serde := preload("res://scripts/net/serde.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const MOVE := "curated_leech_seed"
const FIELDS := ["unit_id", "side", "status", "source_id", "move_id"]

var failures: Array[String] = []
var checks := 0
var cfg


func _initialize() -> void:
	cfg = BattleConfig.load_default()
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_sim()
	_test_non_move_sources()
	_test_secondary_status()
	_test_protected_target()
	_test_determinism()
	_test_wire()
	await _test_view_hud_sound()
	Loc.set_locale("en")
	if failures.is_empty():
		print("PASS test_status_no_effect (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL ", f)
		printerr("%d / %d checks failed" % [failures.size(), checks])
		quit(1)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures.append(msg)


# Ivysaur (stage 2, with Leech Seed) against a family, both standing still, events cleared
func _duel(target_family: String, seed: int = 935):
	var sim = BattleSim.new(cfg, seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["bulbasaur"], "start_stage": 2},
		{"side": "opponent", "roster": [target_family], "start_stage": 1}]})
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	seeder.state = "idle"
	victim.state = "idle"
	victim.position = seeder.position + Vector2(120, 0)
	seeder.target_id = victim.id
	sim.drain_events()
	return sim


# Uses resolve_attack, the path taken when a windup ends, including cast rules
func _cast_seed(sim) -> Array:
	var seeder = sim.get_active_unit("player")
	seeder.current_move_id = MOVE
	sim.resolve_attack(seeder)
	seeder.current_move_id = ""
	return sim.drain_events()


func _of(evs: Array, type: String) -> Array:
	var out: Array = []
	for ev in evs:
		if String((ev as Dictionary).get("type", "")) == type:
			out.append(ev)
	return out


func _test_sim() -> void:
	_check(not cfg.move(MOVE).is_empty() and String(cfg.move(MOVE).get("status", "")) == "seeded", "leech seed move present")
	for fam in ["oddish", "paras"]:
		var sim = _duel(fam)
		var seeder = sim.get_active_unit("player")
		var victim = sim.get_active_unit("opponent")
		var evs := _cast_seed(sim)
		var imm := _of(evs, "status_no_effect")
		_check(imm.size() == 1, "%s: exactly one status_no_effect (got %d)" % [fam, imm.size()])
		_check(_of(evs, "status_applied").is_empty() and not victim.has_status("seeded"), "%s: not seeded" % fam)
		if imm.size() == 1:
			var e: Dictionary = imm[0]
			for f in FIELDS:
				_check(e.has(f), "%s: status_no_effect has %s" % [fam, f])
			_check(String(e["unit_id"]) == victim.id and String(e["side"]) == victim.side and String(e["status"]) == "seeded"
				and String(e["source_id"]) == seeder.id and String(e["move_id"]) == MOVE, "%s: status_no_effect fields (%s)" % [fam, str(e)])
			_check(typeof(e.get("time")) == TYPE_FLOAT and typeof(e.get("tick")) == TYPE_INT, "%s: time / tick stamped" % fam)
		# The AI still does not waste the seed on Grass types
		_check(not sim._unit_ai._status_useful(sim, victim, "seeded", true), "%s: AI still skips grass targets" % fam)
	# Other types are seeded without status_no_effect
	var tested := 0
	for fam in ["charmander", "squirtle", "pidgey"]:
		var sim = _duel(fam)
		var victim = sim.get_active_unit("opponent")
		if victim.type == "grass" or victim.secondary_type == "grass":
			continue
		tested += 1
		var evs := _cast_seed(sim)
		_check(_of(evs, "status_no_effect").is_empty(), "%s: no status_no_effect on non-immune target" % fam)
		_check(_of(evs, "status_applied").size() == 1 and victim.has_status("seeded"), "%s: seeded normally" % fam)
		# Reapplying refreshes (status_applied with refreshed) and still emits nothing
		evs = _cast_seed(sim)
		_check(_of(evs, "status_no_effect").is_empty(), "%s: refresh does not emit status_no_effect" % fam)
	_check(tested == 3, "non-grass controls all ran (%d)" % tested)
	# Other refusals (unknown status, fainted target) emit no status_no_effect
	var sim2 = _duel("oddish")
	var v2 = sim2.get_active_unit("opponent")
	sim2.apply_status(v2, "no_such_status", 1.0, sim2.get_active_unit("player").id, MOVE)
	v2.hp = 0
	sim2.apply_status(v2, "seeded", 0.0, sim2.get_active_unit("player").id, MOVE)
	_check(_of(sim2.drain_events(), "status_no_effect").is_empty(), "other rejections stay silent")


# Sources that are not real moves, such as zone pulses, would repeat the message every pulse.
func _test_non_move_sources() -> void:
	var sim = _duel("oddish")
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	_check(not sim.apply_status(victim, "seeded", 0.0, seeder.id, ""), "no move: still rejected")
	_check(not sim.apply_status(victim, "seeded", 0.0, seeder.id, BattleConfig.identity_move_id("bulbasaur", "leech_drain")), "identity pseudo move: still rejected")
	_check(_of(sim.drain_events(), "status_no_effect").is_empty(), "non-move sources emit no status_no_effect")


# A secondary status must not show "no effect" on every hit once burn or freeze get immune_types.
func _test_secondary_status() -> void:
	var cfg2 = BattleConfig.load_default()
	var moves: Dictionary = cfg2.data["moves"]
	var base: Dictionary = (moves[MOVE] as Dictionary).duplicate(true)
	base["kind"] = "projectile"
	base["power"] = 40
	base["status_chance"] = 1.0
	moves["test_seed_shot"] = base
	var sim = BattleSim.new(cfg2, 77, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["bulbasaur"], "start_stage": 2},
		{"side": "opponent", "roster": ["oddish"], "start_stage": 1}]})
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	seeder.state = "idle"
	victim.state = "idle"
	sim.drain_events()
	var dealt: int = sim.apply_hit(seeder, victim, "test_seed_shot")
	var evs: Array = sim.drain_events()
	_check(dealt > 0 and not _of(evs, "damage").is_empty(), "secondary: damaging hit landed")
	_check(not victim.has_status("seeded"), "secondary: still immune")
	_check(_of(evs, "status_no_effect").is_empty(), "secondary: damaging move's status roll emits no status_no_effect")
	# Applied with a damaging signature's id, as an ultimate_patterns storm pulse does
	_check(float(cfg2.move(seeder.signature_move_id).get("power", 0.0)) > 0.0, "secondary: signature is damaging")
	sim.apply_status(victim, "seeded", 1.0, seeder.id, seeder.signature_move_id)
	_check(_of(sim.drain_events(), "status_no_effect").is_empty(), "secondary: ultimate-style application emits nothing")


# Type immunity is checked before Protect, so a protected Grass type still reports no effect.
func _test_protected_target() -> void:
	var sim = _duel("paras")
	var victim = sim.get_active_unit("opponent")
	_check(sim.apply_status(victim, "protect", 3.0, victim.id, ""), "protected: protect applied")
	sim.drain_events()
	var evs := _cast_seed(sim)
	_check(_of(evs, "status_no_effect").size() == 1 and _of(evs, "protect_blocked").is_empty(), "protected: immunity reported once, no protect_blocked")
	_check(not victim.has_status("seeded") and victim.has_status("protect"), "protected: not seeded, still protected")


func _test_determinism() -> void:
	var a := _cast_seed(_duel("paras", 4242))
	var b := _cast_seed(_duel("paras", 4242))
	_check(a == b and not _of(a, "status_no_effect").is_empty(), "same seed -> same status_no_effect events")


func _test_wire() -> void:
	var sim = _duel("oddish")
	var evs := _of(_cast_seed(sim), "status_no_effect")
	if evs.is_empty():
		_check(false, "wire: no event to serialise")
		return
	var ev: Dictionary = evs[0]
	var back: Variant = Serde.from_json(Serde.to_json(ev))
	_check(back is Dictionary, "wire: json round trip parses")
	if back is Dictionary:
		for f in FIELDS + ["type"]:
			_check(str((back as Dictionary).get(f, "")) == str(ev[f]), "wire: %s survives round trip" % f)
		_check(int((back as Dictionary)["tick"]) == int(ev["tick"]), "wire: tick survives round trip")
	# A public event: both viewers get it unchanged
	for viewer in ["player", "opponent"]:
		var out: Array = BattleRunner.filter_events([ev], viewer)
		_check(out.size() == 1 and (out[0] as Dictionary) == ev, "wire: %s receives status_no_effect unchanged" % viewer)


func _test_view_hud_sound() -> void:
	var sim = _duel("oddish")
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_process(false)
	var hud = BattleHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	await process_frame
	hud.setup(sim, "player")
	await process_frame
	var evs := _cast_seed(sim)
	var imm := _of(evs, "status_no_effect")
	if imm.is_empty():
		_check(false, "view: no event")
		return
	var ev: Dictionary = Serde.from_json(Serde.to_json(imm[0]))
	# "No effect" floats above the target
	view._process(1.0 / 30.0)
	var before: int = view.floating_text_count()
	view.handle_event(ev)
	var texts: Array = view.get_floating_texts()
	_check(view.floating_text_count() == before + 1, "view: one floating text spawned")
	_check(texts.has(Loc.t("battle.fx.no_effect")) and Loc.t("battle.fx.no_effect") == "NO EFFECT", "view: NO EFFECT shown (%s)" % str(texts))
	Loc.set_locale("zh_CN")
	view._process(1.0 / 30.0)
	_check(view.get_floating_texts().has("没有效果"), "view: zh_CN text (%s)" % str(view.get_floating_texts()))
	Loc.set_locale("en")
	# An unknown unit causes no error and no text
	var n: int = view.floating_text_count()
	view.handle_event({"type": "status_no_effect", "unit_id": "ghost_9", "side": "opponent", "status": "seeded", "source_id": "", "move_id": MOVE})
	_check(view.floating_text_count() == n, "view: unknown unit ignored")
	# The caster's HUD says the move does nothing to the opponent
	hud.handle_event(ev)
	var victim = sim.get_active_unit("opponent")
	var expect := BattleText.t("battle.feed.rival_status_no_effect", {"who": Loc.t("battle.who.rival"),
		"move": BattleText.move_ref(MOVE, sim.config.data), "name": BattleText.unit_ref(victim, sim.config.data)})
	_check(hud.get_feedback_text() == expect, "hud: rival target line (got %s, expect %s)" % [hud.get_feedback_text(), expect])
	_check(hud.get_feedback_text().contains("doesn't affect"), "hud: readable text (%s)" % hud.get_feedback_text())
	# From the other side, the own Grass type is immune
	var hud2 = BattleHud.new()
	hud2.size = Vector2(720, 1280)
	root.add_child(hud2)
	await process_frame
	hud2.setup(sim, "opponent")
	await process_frame
	hud2.handle_event(ev)
	var expect2 := BattleText.t("battle.feed.status_no_effect", {
		"move": BattleText.move_ref(MOVE, sim.config.data), "name": BattleText.unit_ref(victim, sim.config.data)})
	_check(hud2.get_feedback_text() == expect2, "hud: own target line (got %s)" % hud2.get_feedback_text())
	# Sound
	var p = SfxPlayer.new()
	_check(p.resolve_event(ev, "player") == "no_effect", "sound: status_no_effect -> no_effect")
	_check(p.resolve_event(ev, "opponent") == "no_effect", "sound: heard by the immune side too")
	p.free()
	view.queue_free()
	hud.queue_free()
	hud2.queue_free()
	await process_frame
