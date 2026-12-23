extends SceneTree

# Sound effect scheduling, with the Dummy audio driver:
# - every sfx id used by data/sfx_config.json exists and loads, and every required event is mapped;
# - mapping rules: own events only, ball gains, light and heavy hits, results, quieter opponent
#   events;
# - throttling per sound, per category and in total, with priorities;
# - mute and volume persist through settings_store, and losing focus stops everything;
# - on the web, sounds before the first gesture are dropped, not queued;
# - view cues (ArenaView.sfx_cue) are timed to the evolution, ball and recall animations.

const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const SettingsStore := preload("res://scripts/app/settings_store.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const UiMock := preload("res://tests/support/ui_mock_sim.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const REQUIRED_EVENTS: Array[String] = [
	"card_drawn", "card_played", "pokeballs_changed", "signature_ready", "signature_telegraph",
	"signature_resolved", "evolved", "partner_summoned", "partner_skill_used", "shield_applied", "heal", "damage",
	"barrel_landed", "barrel_broken", "unit_fainted", "unit_swapped", "battle_ended",
	"status_applied", "status_stacks_changed", "protect_blocked", "status_no_effect", "attack_started",
	"view_evolution_burst", "view_ball_open", "view_ball_recall",
]
# Largest combat sound for mobile, in bytes; WAV files are not shipped
const MAX_SFX_BYTES := 40000
const REQUIRED_UI: Array[String] = ["ui_click", "card_pick", "card_drop", "card_reject", "card_return"]


class FakeWebBridge extends RefCounted:
	var local: Dictionary = {}

	func is_web() -> bool:
		return true

	func get_browser_language() -> String:
		return "en-US"

	func local_get(key: String) -> String:
		return str(local.get(key, ""))

	func local_set(key: String, value: String) -> void:
		local[key] = value


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run.call_deferred()


func _run() -> void:
	_test_config_integrity()
	_test_mapping()
	_test_v5_mapping()
	_test_sound_design_mapping()
	_test_signature_stages()
	_test_type_sounds()
	_test_attribution()
	await _test_v5_throttle()
	await _test_cast_throttle()
	await _test_interrupted_cast()
	await _test_projectile_rhythm()
	await _test_view_cues()
	await _test_throttle_and_concurrency()
	await _test_ducking_and_opponent_volume()
	await _test_mute_volume_persistence()
	await _test_unlock_and_background()
	# The audio server frees stopped playbacks on its mixing thread; wait so that exit reports no
	# leaks
	await create_timer(0.2).timeout
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_audio_sfx: %d checks" % checks)
		quit(0)
	else:
		printerr("test_audio_sfx: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _player() -> Node:
	var p = SfxPlayer.new()
	p.unlocked = true
	root.add_child(p)
	return p


func _ids(p) -> Array:
	var out: Array = []
	for h in p.history:
		out.append(str(h[0]))
	return out


# --- Config

func _test_config_integrity() -> void:
	var cfg := SfxPlayer.read_config_file()
	_check(not cfg.is_empty(), "sfx_config.json parses")
	var sounds: Dictionary = cfg.get("sounds", {})
	var events: Dictionary = cfg.get("events", {})
	var ui: Dictionary = cfg.get("ui", {})
	for sfx_id in sounds:
		var def: Dictionary = sounds[sfx_id]
		var path: String = str(def.get("path", ""))
		_check(path.begins_with("res://assets/audio/") and FileAccess.file_exists(path), "sound %s file exists (%s)" % [sfx_id, path])
		_check(not path.ends_with(".wav"), "sound %s is compressed, not WAV (%s)" % [sfx_id, path])
		var f := FileAccess.open(path, FileAccess.READ)
		_check(f != null and f.get_length() <= MAX_SFX_BYTES, "sound %s file small for mobile (%s)" % [sfx_id, path])
		_check(ResourceLoader.exists(path) and load(path) is AudioStream, "sound %s loads as AudioStream" % sfx_id)
		for field in ["volume_db", "pitch_jitter", "min_interval", "max_concurrent", "priority"]:
			_check(def.has(field), "sound %s has %s" % [sfx_id, field])
		_check(int(def.get("max_concurrent", 0)) >= 1 and int(def.get("priority", 0)) in [1, 2, 3], "sound %s limits sane" % sfx_id)
	for ev in REQUIRED_EVENTS:
		_check(events.has(ev), "event %s mapped" % ev)
	for u in REQUIRED_UI:
		_check(ui.has(u), "ui %s mapped" % u)
	# Every sfx id used in a mapping exists
	var referenced: Array = []
	for ev in events:
		var entry: Variant = events[ev]
		if entry is String:
			referenced.append(str(entry))
		elif entry is Dictionary:
			var d: Dictionary = entry
			if str(d.get("sfx", "")) != "":
				referenced.append(str(d["sfx"]))
			for c in (d.get("cases", []) as Array):
				var sfx_id := str((c as Dictionary)["sfx"])
				if sfx_id != "":
					referenced.append(sfx_id)
	for u in ui:
		referenced.append(str(ui[u]))
	for move_id in cfg.get("move_sounds", {}):
		for stage in (cfg["move_sounds"][move_id] as Dictionary):
			var sound_id := str(cfg["move_sounds"][move_id][stage])
			if sound_id != "":
				referenced.append(sound_id)
	var profiled_moves := {}
	for profile: Dictionary in cfg["signature_sounds"].values():
		for move_id: String in profile["moves"]:
			_check(not profiled_moves.has(move_id), "signature sound has one profile for %s" % move_id)
			profiled_moves[move_id] = true
		for stage in ["cast", "resolve", "start", "pulse"]:
			var sound_id := str(profile.get(stage, ""))
			if sound_id != "":
				referenced.append(sound_id)
	_check(cfg.get("type_sounds", null) is Dictionary, "type_sounds table present")
	for t in (cfg.get("type_sounds", {}) as Dictionary):
		for stage in (cfg["type_sounds"][t] as Dictionary):
			var sound_id := str(cfg["type_sounds"][t][stage])
			if sound_id != "":
				referenced.append(sound_id)
	for sfx_id in referenced:
		_check(sounds.has(sfx_id), "referenced sfx id %s defined in sounds" % sfx_id)
	# The error, card drop and evolution sounds are only for their own situations
	var path_of := func(id: String) -> String: return str((sounds.get(id, {}) as Dictionary).get("path", ""))
	_check(path_of.call("status_control") != path_of.call("card_reject"), "control landing no longer uses the error beep")
	for id in ["shield", "protect"]:
		_check(path_of.call(id) != path_of.call("card_play"), "%s no longer uses the card drop" % id)
	var hit_paths := [path_of.call("hit_heavy"), path_of.call("hit_light")]
	_check(not hit_paths.has(path_of.call("faint")) and not hit_paths.has(path_of.call("critical")) and path_of.call("faint") != path_of.call("critical"), "faint and critical have their own distinct files")
	_check(path_of.call("partner_summon") != path_of.call("evolution"), "evolution file only used for the reveal")
	for gone in ["battle_win", "battle_end", "swap", "evolution_charge"]:
		_check(not sounds.has(gone), "retired sfx id %s removed" % gone)
	# Audio paths live only in sfx_config.json, not in app, ui or view scripts
	for dir in ["res://scripts/app", "res://scripts/ui", "res://scripts/view", "res://scripts/audio"]:
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for f in d.get_files():
			if f.ends_with(".gd"):
				var src := FileAccess.get_file_as_string(dir + "/" + f)
				_check(not src.contains("assets/audio/") and not src.contains(".ogg\""), "no audio paths in %s/%s" % [dir, f])


func _test_mapping() -> void:
	var p = SfxPlayer.new()
	_check(p.resolve_event({"type": "card_drawn", "side": "player"}, "player") == "card_draw", "own card_drawn -> card_draw")
	_check(p.resolve_event({"type": "card_drawn", "side": "opponent"}, "player") == "", "rival card_drawn silent")
	# The HUD plays the refusal through ui_sound(card_reject), so the event itself stays silent
	_check(p.resolve_event({"type": "card_rejected", "side": "opponent"}, "opponent") == "", "card_rejected event silent (HUD plays card_reject)")
	_check(p.resolve_event({"type": "signature_ready", "side": "opponent"}, "player") == "", "rival signature_ready silent")
	_check(p.resolve_event({"type": "pokeballs_changed", "side": "player", "delta": 1}, "player") == "resource_gain", "pokeball gain")
	_check(p.resolve_event({"type": "pokeballs_changed", "side": "player", "delta": -2}, "player") == "", "pokeball spend silent")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 6, "effectiveness": 1.0}, "player") == "hit_light", "small hit -> light")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 30, "effectiveness": 1.0}, "player") == "hit_heavy", "big hit -> heavy")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 7, "effectiveness": 2.0}, "player") == "hit_heavy", "super effective -> heavy")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 1, "status": "poisoned", "periodic": true}, "player") == "", "poison tick has no repeated hit sound")
	_check(p.resolve_event({"type": "heal", "unit_id": "player_0", "amount": 1, "periodic": true}, "player") == "", "terrain and regen ticks have no repeated heal sound")
	_check(p.resolve_event({"type": "heal", "unit_id": "player_0", "amount": 20}, "player") == "heal", "direct heal still sounds")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "speed_up", "refreshed": true}, "player") == "", "duration refresh has no repeated status sound")
	_check(p.resolve_event({"type": "signature_resolved", "side": "player", "hit_ids": ["opponent_0"]}, "player") == "signature_hit", "signature hit")
	_check(p.resolve_event({"type": "signature_resolved", "side": "player", "hit_ids": []}, "player") == "signature_miss", "signature miss")
	_check(p.resolve_event({"type": "signature_resolved", "side": "player", "move_id": "canon_earthquake", "hit_ids": []}, "player") == "", "quake resolution waits for audible pulses")
	_check(p.resolve_event({"type": "ultimate_pulse", "side": "player", "move_id": "canon_earthquake"}, "player") == "quake_step", "quake pulse has an earth impact")
	_check(p.resolve_event({"type": "signature_telegraph", "side": "player", "move_id": "canon_solar_beam"}, "player") == "move_beam_charge", "solar beam charges audibly")
	_check(p.resolve_event({"type": "signature_resolved", "side": "player", "move_id": "canon_solar_beam"}, "player") == "move_beam_fire", "solar beam fires audibly")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "canon_bubble_beam", "amount": 9}, "player") == "move_water_hit", "bubble beam uses a water impact")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "canon_bubble_beam", "periodic": true, "amount": 2}, "player") == "", "periodic move damage remains silent")
	_check(p.resolve_event({"type": "identity_proc", "family": "bulbasaur", "rule_id": "leech_drain", "unit_id": "player_0"}, "player") == "move_drain", "Bulbasaur leech drain has a distinct sound")
	_check(p.resolve_event({"type": "signature_telegraph", "side": "player", "move_id": "curated_hyper_beam"}, "player") == "move_beam_charge", "curated Hyper Beam uses the beam charge")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": "seeded", "move_id": "curated_leech_seed"}, "player") == "move_drain", "Leech Seed landing plays the drain cue")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": "seeded", "move_id": "curated_leech_seed", "refreshed": true}, "player") == "", "Leech Seed refresh stays silent")
	_check(p.resolve_event({"type": "card_played", "side": "player", "kind": "signature"}, "player") == "signature_cast", "signature card cast")
	_check(p.resolve_event({"type": "card_played", "side": "player", "kind": "evolve"}, "player") == "card_play", "normal card play")
	# The result music starts on the same frame, so no extra sound; a draw has no music and gets a
	# bell
	_check(p.resolve_event({"type": "battle_ended", "winner": "opponent"}, "opponent") == "", "guest wins -> victory music only")
	_check(p.resolve_event({"type": "battle_ended", "winner": "player"}, "opponent") == "", "guest loses -> defeat music only")
	_check(p.resolve_event({"type": "battle_ended", "winner": "draw"}, "player") == "battle_draw", "draw -> draw bell")
	_check(p.resolve_event({"type": "battle_ended"}, "player") == "battle_draw", "no winner -> draw bell")
	# View cues play the evolution sound; the sim event is silent
	_check(p.resolve_event({"type": "evolved", "side": "player", "unit_id": "player_0"}, "player") == "", "evolved sim event silent (view cues carry the sound)")
	_check(p.resolve_event({"type": "partner_summoned", "side": "player"}, "player") == "partner_summon", "partner summoned")
	_check(p.resolve_event({"type": "ai_state_changed"}, "player") == "", "unmapped event silent")
	_check(p.event_side({"type": "damage", "target_id": "opponent_1"}) == "opponent" and p.event_side({"type": "heal", "unit_id": "player_2"}) == "player", "side derived from unit ids")
	p.free()


# Criticals, Protect, control statuses, buffs, and the seat derived from a 2v2 unit id.
func _test_v5_mapping() -> void:
	var p = SfxPlayer.new()
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 6, "effectiveness": 1.0, "critical": true}, "player") == "critical", "critical hit -> critical")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 30, "effectiveness": 1.0, "critical": false}, "player") == "hit_heavy", "non-crit big hit still heavy")
	var kick := {"type": "damage", "move_id": "hoenn_flame_kick", "move_type": "fire", "amount": 12}
	_check(p.resolve_event(kick, "player") == "combo_tap", "Flame Kick keeps its light cue below the damage cutoff")
	kick["move_id"] = "hoenn_flame_return"
	_check(p.resolve_event(kick, "player") == "combo_finish", "Flame Kick follow-up has its own finisher cue")
	kick["protected"] = true
	_check(p.resolve_event(kick, "player") == "protect_block", "A blocked follow-up keeps the guard cue")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 0, "protected": true}, "player") == "protect_block", "protected hit -> protect_block")
	_check(p.resolve_event({"type": "protect_blocked", "unit_id": "opponent_0", "source_id": "player_0"}, "player") == "protect_block", "protect_blocked event -> protect_block")
	# Type immunity has a soft low sound and skips the move override; move_drain is only for a seed
	# that lands
	var immune_ev := {"type": "status_no_effect", "unit_id": "opponent_0", "side": "opponent", "status": "seeded", "source_id": "player_0", "move_id": "curated_leech_seed"}
	_check(p.resolve_event(immune_ev, "player") == "no_effect", "status_no_effect -> no_effect (%s)" % p.resolve_event(immune_ev, "player"))
	_check(p.event_side({"type": "status_no_effect", "unit_id": "b1_0"}) == "b1", "status_no_effect side from target unit")
	var soft: Dictionary = (SfxPlayer.read_config_file()["sounds"] as Dictionary)["no_effect"]
	var miss: Dictionary = (SfxPlayer.read_config_file()["sounds"] as Dictionary)["signature_miss"]
	_check(float(soft["volume_db"]) <= float(miss["volume_db"]) and int(soft["max_concurrent"]) == 1 and float(soft["min_interval"]) >= 0.3 and int(soft["priority"]) == 1, "no-effect cue is soft and capped")
	for sid in ["paralysis", "stun"]:
		_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": sid}, "player") == "status_control", "control %s -> status_control" % sid)
	_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": "sleep"}, "player") == "status_sleep", "sleep -> its own lullaby cue")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": "freeze_x", "control": "stun"}, "player") == "status_control", "unknown id with control field -> status_control")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "protect"}, "player") == "protect", "protect -> protect")
	for sid in ["speed_up", "attack_up", "crit_up"]:
		_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": sid}, "player") == "buff", "buff %s -> buff" % sid)
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "mark"}, "player") == "", "other status silent")
	_check(p.resolve_event({"type": "status_stacks_changed", "unit_id": "player_0", "status": "attack_up", "stacks": 2}, "player") == "buff", "stacks changed -> buff")
	_check(p.event_side({"type": "status_applied", "unit_id": "b2_1"}) == "b2" and p.event_side({"type": "damage", "target_id": "a1_0"}) == "a1", "2v2 unit ids -> seat")
	_check(p.event_side({"type": "status_applied", "unit_id": "weird"}) == "", "unparseable unit id -> no side")
	p.free()


# The same throttling applies: repeated criticals sound again only after min_interval.
func _test_v5_throttle() -> void:
	var p = _player()
	await process_frame
	var crit_ev := {"type": "damage", "target_id": "opponent_0", "amount": 9, "critical": true}
	_check(p.play_event(crit_ev, "player"), "first crit plays")
	_check(not p.play_event(crit_ev, "player"), "second crit within min_interval dropped")
	p.advance(0.2)
	_check(p.play_event(crit_ev, "player"), "crit after interval plays")
	var ctrl := {"type": "status_applied", "unit_id": "opponent_0", "status": "sleep"}
	_check(p.play_event(ctrl, "player") and not p.play_event(ctrl, "player"), "control sound throttled")
	p.stop_all()
	p.reset_throttle()
	_check(p.play_sfx("move_earth_hit"), "earth pulse plays")
	p.advance(0.65)
	_check(p.count_active("move_earth_hit") == 0, "earth pulse voice ends before next impact")
	p.queue_free()
	await process_frame


# Status sounds, silent refreshes and the generic cast sound.
func _test_sound_design_mapping() -> void:
	var p = SfxPlayer.new()
	var st := func(sid: String, extra: Dictionary = {}) -> String:
		var ev := {"type": "status_applied", "unit_id": "opponent_0", "status": sid}
		ev.merge(extra, true)
		return p.resolve_event(ev, "player")
	for sid in ["paralysis", "stun", "freeze"]:
		_check(st.call(sid) == "status_control", "control %s -> status_control" % sid)
	for sid in ["sleep", "asleep"]:
		_check(st.call(sid) == "status_sleep", "%s -> status_sleep" % sid)
	_check(st.call("burn") == "status_burn", "burn -> crackle")
	for sid in ["poisoned", "toxic", "poison", "seeded"]:
		_check(st.call(sid) == "status_poison", "%s -> poison bubble" % sid)
	for sid in ["attack_down_1", "defense_down_1", "speed_down_1", "attack_down", "slow"]:
		_check(st.call(sid) == "status_debuff", "%s -> debuff down-tone" % sid)
	for sid in ["attack_up_1", "defense_up_2", "speed_up_2", "crit_up_2"]:
		_check(st.call(sid) == "buff", "tiered buff %s -> buff" % sid)
	# A refresh of the same status is always silent
	for sid in ["burn", "poisoned", "toxic", "seeded", "slow", "attack_down_1", "paralysis", "protect"]:
		_check(st.call(sid, {"refreshed": true}) == "", "%s refresh silent" % sid)
	_check(st.call("seeded", {"move_id": "curated_leech_seed"}) == "move_drain", "Leech Seed keeps its own move sound over the poison cue")
	_check(st.call("mark") == "" and st.call("exposed") == "", "neutral statuses stay silent")
	# Moves without a move_sounds entry use a light swing; the others keep their own cast sound
	_check(p.resolve_event({"type": "attack_started", "unit_id": "player_0", "move_id": "tackle"}, "player") == "cast_light", "basic move cast -> light swish")
	_check(p.resolve_event({"type": "attack_started", "unit_id": "player_0", "move_id": "canon_surf@blastoise"}, "player") == "move_water_cast", "move with own cast keeps it")
	_check(p.event_side({"type": "attack_started", "unit_id": "b1_0"}) == "b1", "cast side from unit id (opponent cast quieter)")
	# View cues and their sim events
	_check(p.resolve_event({"type": "view_evolution_burst", "unit_id": "player_0"}, "player") == "evolution", "reveal burst -> evolution reveal")
	_check(p.resolve_event({"type": "view_ball_open", "unit_id": "player_0"}, "player") == "ball_open", "ball opening -> pop")
	_check(p.resolve_event({"type": "view_ball_recall", "unit_id": "player_0"}, "player") == "ball_recall", "recall -> zap")
	_check(p.resolve_event({"type": "unit_swapped", "side": "player", "out_id": "player_0", "in_id": "player_1"}, "player") == "", "unit_swapped sim event silent (view cues carry the sound)")
	_check(p.resolve_event({"type": "unit_spawned", "side": "player", "unit_id": "player_1"}, "player") == "", "unit_spawned sim event silent")
	_check(p.resolve_event({"type": "unit_fainted", "unit_id": "player_0"}, "player") == "faint", "faint")
	_check(p.resolve_event({"type": "shield_applied", "side": "player"}, "player") == "shield", "shield")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "protect"}, "player") == "protect", "protect")
	var clash_cues := {"projectile_cut": "projectile_cut", "projectile_deflected": "projectile_return",
		"projectile_clash": "clash", "projectile_dodged": "dodge", "melee_clash": "blade_lock", "beam_clash": "beam_pressure"}
	_check(p.resolve_event({"type": "projectile_launched", "pattern": "burst"}, "player") == "burst_shot", "each burst shot has its own beat")
	_check(p.resolve_event({"type": "projectile_launched", "pattern": "fan"}, "player") == "fan_shot", "spread uses a single fan sound")
	_check(p.resolve_event({"type": "attack_pattern_resolved", "pattern": "combo", "finisher": true}, "player") == "combo_finish", "combo finisher has a heavier sound")
	_check(p.resolve_event({"type": "damage", "amount": 8, "shielded": true, "critical": true, "move_id": "canon_surf", "followup_style": "claw"}, "player") == "shield_contact", "shield absorbs the hit sound even for typed critical followups")
	_check(p.resolve_event({"type": "damage", "amount": 0}, "player") == "", "zero damage without a block is silent")
	_check(p.resolve_event({"type": "shield_expired", "broken": true}, "player") == "shield_break", "breaking a shield plays a crack")
	_check(p.resolve_event({"type": "shield_expired"}, "player") == "", "an expired shield is silent")
	_check(p.resolve_event({"type": "signature_resolved", "move_id": "canon_hydro_cannon", "deferred_impact": true}, "player") == "water_twin", "Hydro Cannon has a release even when damage comes later")
	_check(p.resolve_event({"type": "signature_resolved", "move_id": "canon_blizzard", "deferred_impact": true}, "player") == "", "deferred damage has no early impact when there is no release cue")
	_check(p.resolve_event({"type": "beam_clash", "hold": 0.95}, "player") == "beam_pressure_long", "extended beam clashes sustain their audio")
	_check(p.resolve_event({"type": "attack_pattern_resolved", "pattern": "beam"}, "player") == "beam_release", "a regular beam has its own release cue")
	_check(p.resolve_event({"type": "attack_pattern_resolved", "pattern": "beam", "clash_point": Vector2.ZERO}, "player") == "", "regular beams in a clash leave space for the clash cue")
	_check(p.resolve_event({"type": "signature_resolved", "move_id": "canon_hydro_cannon", "geometry": {"clash_point": Vector2.ZERO}}, "player") == "", "ultimate beams in a clash also leave space for the clash cue")
	for event in clash_cues:
		var cue: String = clash_cues[event]
		_check(p.resolve_event({"type": event, "unit_id": "player_0"}, "player") == cue, "%s has its own cue" % event)
		_check(load(p.sounds[cue]["path"]) is AudioStream, "%s audio is imported" % cue)
	p.free()


func _test_signature_stages() -> void:
	var p = SfxPlayer.new()
	var cue := func(event_type: String, id: String, extra: Dictionary = {}) -> String:
		var event := {"type": event_type, "move_id": id}
		event.merge(extra)
		return p.resolve_event(event, "player")
	_check(cue.call("signature_telegraph", "canon_thunder@raichu") == "electric_charge", "Thunder warns with a quiet electrical build")
	_check(cue.call("signature_resolved", "canon_thunder@raichu") == "" and cue.call("ultimate_pulse", "canon_thunder@raichu") == "thunder_strike", "the lightning crack plays when the bolt lands")
	_check(cue.call("signature_resolved", "canon_hydro_pump@vaporeon") == "water_sweep", "Hydro Pump sounds different from the twin Hydro Cannon")
	_check(cue.call("ultimate_pulse", "canon_hydro_cannon") == "", "sustained water audio does not restart at damage ticks")
	_check(cue.call("ultimate_pattern_started", "adventure_seismic_toss", {"duration": 0.84}) == "ultimate_lift", "a successful toss has a lift cue")
	_check(cue.call("ultimate_pattern_started", "adventure_seismic_toss", {"duration": 0.0}) == "" and cue.call("ultimate_pulse", "adventure_seismic_toss") == "ultimate_slam", "a failed grab cannot play the toss cue and a completed throw has a landing cue")
	_check(cue.call("ultimate_pulse", "canon_future_sight", {"form": "mew"}) != cue.call("ultimate_pulse", "canon_future_sight", {"form": "mewtwo"}), "the two Future Sight variants retain distinct impacts")
	_check(cue.call("signature_resolved", "johto_feraligatr_thrash") == "feral_roar", "the rage-only ultimate sounds on activation")
	_check(cue.call("signature_resolved", "johto_scizor_x_scissor@scizor") == "cross_cut", "the one-shot X-Scissor sounds on release")
	p.free()


func _test_projectile_rhythm() -> void:
	var p = _player()
	var fan := {"type": "projectile_launched", "pattern": "fan", "side": "player"}
	for i in 5:
		p.play_event(fan, "player")
	_check(_ids(p) == ["fan_shot"], "five simultaneous pellets play one fan cue")
	var burst := {"type": "projectile_launched", "pattern": "stagger", "side": "player"}
	for i in 5:
		p.advance(0.075)
		p.play_event(burst, "player")
	_check(_ids(p).count("burst_shot") == 5, "each timed shot in a quick burst is audible")
	p.queue_free()
	await process_frame


# The leohpaz sounds are CC-BY 4.0: while the config uses them, the in-game credits must name the
# author in both languages.
func _test_attribution() -> void:
	var cfg: Dictionary = SfxPlayer.read_config_file()
	var cc_by := ["types/hit_poison.ogg", "types/hit_ground.ogg", "types/hit_flying.ogg", "evolution_charge.ogg",
		"status_buff.ogg", "status_debuff.ogg", "status_sleep.ogg", "heal.ogg"]
	var used := false
	for sid in cfg.get("sounds", {}):
		for f in cc_by:
			used = used or str(cfg["sounds"][sid].get("path", "")).ends_with("/" + f)
	var app: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/app.json"))
	for locale in ["en", "zh_CN"]:
		var credits := str((app.get(locale, {}) as Dictionary).get("settings.credits", ""))
		_check(not used or credits.contains("leohpaz"), "%s credits name leohpaz while CC-BY sounds ship" % locale)


func _test_type_sounds() -> void:
	var shipped = SfxPlayer.new()
	# Each type with a sound has its own, ground and rock share one, and types without a sound are
	# not listed
	for t in ["electric", "fire", "ice", "water", "poison", "ground", "rock", "flying"]:
		var sid := str((shipped.type_sounds.get(t, {}) as Dictionary).get("impact", ""))
		_check(sid != "" and shipped.sounds.has(sid), "shipped type_sounds %s impact -> %s" % [t, sid])
	for t in ["normal", "grass", "psychic", "ghost"]:
		_check(not shipped.type_sounds.has(t), "%s keeps the generic hit" % t)
	_check(shipped.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "thunderbolt", "move_type": "electric", "amount": 5}, "player") == "hit_electric", "electric hit uses its own sound")
	_check(shipped.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "thunderbolt", "move_type": "electric", "amount": 30}, "player") == "hit_heavy", "heavy typed hit keeps hit_heavy")
	_check(shipped.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "thunderbolt", "move_type": "electric", "amount": 5, "effectiveness": 2.0}, "player") == "hit_heavy", "super-effective typed hit keeps hit_heavy")
	_check(shipped.resolve_event({"type": "signature_resolved", "unit_id": "player_0", "move_id": "canon_thunder", "move_type": "electric", "hit_ids": []}, "player") == "signature_miss", "missed typed ultimate stays a miss")
	_check(shipped.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "thunderbolt", "move_type": "electric", "amount": 5, "critical": true}, "player") == "critical", "crit keeps its own sound")
	shipped.free()
	var empty_cfg: Dictionary = SfxPlayer.read_config_file().duplicate(true)
	empty_cfg["type_sounds"] = {}
	var empty = SfxPlayer.new()
	empty.load_config(empty_cfg)
	var asked := [0]
	empty.move_type_provider = func(_mid: String) -> String:
		asked[0] += 1
		return "electric"
	empty.resolve_event({"type": "damage", "target_id": "opponent_0", "move_id": "thunderbolt", "amount": 5}, "player")
	_check(asked[0] == 0, "empty type_sounds never asks for the move type")
	empty.free()
	var cfg: Dictionary = SfxPlayer.read_config_file().duplicate(true)
	cfg["type_sounds"] = {"electric": {"impact": "hit_heavy", "cast": "signature_ready"}, "water": {"impact": "hit_heavy"}}
	var p = SfxPlayer.new(cfg)
	var types := {"thunderbolt": "electric", "surf": "water", "canon_surf": "water", "tackle": "normal"}
	var calls: Array = []
	p.move_type_provider = func(mid: String) -> String:
		calls.append(mid)
		return str(types.get(mid, ""))
	var dmg := func(mid: String, extra: Dictionary = {}) -> String:
		var ev := {"type": "damage", "target_id": "opponent_0", "move_id": mid, "amount": 5, "effectiveness": 1.0}
		ev.merge(extra, true)
		return p.resolve_event(ev, "player")
	_check(dmg.call("thunderbolt") == "hit_heavy", "type impact used before the generic light hit")
	_check(calls == ["thunderbolt"], "provider asked with the raw move id (%s)" % [calls])
	_check(dmg.call("canon_surf") == "move_water_hit", "move_sounds wins over type_sounds")
	_check(dmg.call("tackle") == "hit_light", "type without entry falls back to the generic case")
	_check(dmg.call("thunderbolt", {"critical": true}) == "critical", "critical still uses the crit cue")
	_check(dmg.call("thunderbolt", {"protected": true}) == "protect_block", "protected hit still uses the block cue")
	_check(dmg.call("thunderbolt", {"periodic": true}) == "", "periodic damage stays silent")
	calls.clear()
	_check(dmg.call("mystery", {"move_type": "electric"}) == "hit_heavy" and calls.is_empty(), "event move_type used without asking the provider")
	_check(p.resolve_event({"type": "attack_started", "unit_id": "player_0", "move_id": "thunderbolt"}, "player") == "signature_ready", "type cast stage overrides the light swish")
	_check(p.resolve_event({"type": "attack_started", "unit_id": "player_0", "move_id": "tackle"}, "player") == "cast_light", "untyped cast keeps the light swish")
	p.move_type_provider = Callable()
	_check(dmg.call("thunderbolt") == "hit_light", "no provider and no move_type -> generic")
	p.free()


# Four units casting at once in 2v2 still leave only sparse, quiet sounds.
func _test_cast_throttle() -> void:
	var p = _player()
	var def: Dictionary = p.sounds["cast_light"]
	_check(int(def["max_concurrent"]) == 1 and float(def["min_interval"]) >= 0.12 and int(def["priority"]) == 1, "cast cue tightly capped (%s)" % [def])
	_check(float(def["volume_db"]) <= -14.0 and float(def.get("max_duration", 0.0)) > 0.0, "cast cue quiet and short")
	var n := 0
	var peak := 0
	var units := ["a1_0", "a2_0", "b1_0", "b2_0"]
	for i in 40:
		if p.play_event({"type": "attack_started", "unit_id": units[i % 4], "move_id": "tackle"}, "a1"):
			n += 1
		peak = maxi(peak, p.count_active("cast_light"))
		p.advance(0.025)
	_check(n >= 2 and n <= ceili(1.0 / float(def["min_interval"])) + 1, "40 casts in 1 s thinned to %d" % n)
	_check(peak <= 1, "cast cue never overlaps itself (peak %d)" % peak)
	# Opponent casts are quieter
	p.stop_all()
	p.reset_throttle()
	p.play_event({"type": "attack_started", "unit_id": "a1_0", "move_id": "tackle"}, "a1")
	var own_db: float = float(p.history[-1][1])
	p.stop_all()
	p.reset_throttle()
	p.play_event({"type": "attack_started", "unit_id": "b1_0", "move_id": "tackle"}, "a1")
	_check(float(p.history[-1][1]) < own_db - 1.0, "rival cast quieter")
	p.queue_free()
	await process_frame


func _test_interrupted_cast() -> void:
	var p = _player()
	var move := "adventure_hoenn_iron_clamp"
	p.move_sounds[move] = {"cast": "move_earth_cast"}
	p.play_event({"type": "attack_started", "unit_id": "b1_0", "move_id": move}, "a1")
	p.play_event({"type": "attack_started", "unit_id": "b2_0", "move_id": "tackle"}, "a1")
	_check(p.count_active("move_earth_cast") == 1 and p.count_active("cast_light") == 1, "both rival casts can play")
	var played: bool = p.play_event({"type": "chime_interrupted", "unit_id": "a1_0", "target_id": "b1_0",
		"move_id": "hoenn_cloud_chimes", "interrupted_move_id": move}, "a1")
	_check(p.count_active("move_earth_cast") == 0 and p.count_active("cast_light") == 1, "only the interrupted cast voice stops")
	_check(played and p.count_active("projectile_cut") == 1, "the break cue plays at the interruption")
	p.queue_free()
	await process_frame


# A real ArenaView emits sfx_cue, mapped by the player.
func _test_view_cues() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view = ArenaView.new()
	root.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	view.set_process(false)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var cues: Array = []
	view.sfx_cue.connect(func(ev: Dictionary) -> void: cues.append(ev))
	var p = SfxPlayer.new()
	var ids := func() -> Array:
		var out: Array = []
		for c in cues:
			out.append(p.resolve_event(c, "player"))
		return out
	view._process(1.0 / 30.0)
	_check(view.get_unit_view("player_0") != null and view.get_unit_view("opponent_0") != null, "view cues: units present")
	var dt := 1.0 / 30.0
	# Evolution cues once, when the form changes, with full and reduced effects
	cues.clear()
	view.handle_event({"type": "evolved", "unit_id": "player_0", "side": "player", "stage": 2, "time": 5.0})
	_check(ids.call() == ["evolution"], "evolution has one quiet cue at the event")
	_check(cues.size() == 1 and float(cues[0].get("time", -1.0)) == 5.0 and str(cues[0]["unit_id"]) == "player_0"
		and str(cues[0]["side"]) == "player", "cue keeps unit, side and source time")
	for i in 40:
		view._process(dt)
	_check(ids.call() == ["evolution"], "no delayed cue after evolution")
	view.set_effect_density(0.3)
	cues.clear()
	view.handle_event({"type": "evolved", "unit_id": "opponent_0", "side": "opponent", "stage": 2})
	_check(ids.call() == ["evolution"], "low effects: one immediate cue")
	_check(cues.size() == 1 and not cues[0].has("time"), "cue without source time stays untimed")
	view.set_effect_density(1.0)
	# Recall sounds on the same frame; the entrance ball sounds when it opens (ENTER_BALL_TIME), a
	# partner's does not
	var bench: Array = sim.get_bench_units("player")
	_check(not bench.is_empty(), "view cues: player has a bench unit")
	var in_id: String = str(bench[0].id) if not bench.is_empty() else "player_1"
	cues.clear()
	view.handle_event({"type": "unit_swapped", "side": "player", "out_id": "player_0", "in_id": in_id, "time": 7.0})
	_check(ids.call() == ["ball_recall"], "swap out -> recall zap at once (%s)" % [ids.call()])
	view.handle_event({"type": "unit_spawned", "side": "player", "unit_id": in_id, "is_partner": false, "position": Vector2(240, 480), "time": 7.0})
	_check(ids.call() == ["ball_recall"], "ball still in flight: no pop yet")
	var open_t := 0.0
	while cues.size() < 2 and open_t < 1.0:
		view._process(dt)
		open_t += dt
	_check(ids.call() == ["ball_recall", "ball_open"], "ball lands -> pop (%s)" % [ids.call()])
	_check(open_t >= UnitView.ENTER_BALL_TIME - 0.001 and open_t <= UnitView.ENTER_BALL_TIME + dt + 0.001, "pop at the ball opening (%.3f s)" % open_t)
	_check(cues.size() > 1 and is_equal_approx(float(cues[1]["time"]), 7.0 + UnitView.ENTER_BALL_TIME), "pop cue time = spawn time + flight")
	cues.clear()
	view.handle_event({"type": "unit_spawned", "side": "opponent", "unit_id": "opponent_0", "is_partner": true, "position": Vector2(240, 120)})
	for i in 15:
		view._process(dt)
	_check(ids.call().is_empty(), "partner entry has no ball pop (%s)" % [ids.call()])
	# With reduced effects no ball is thrown, so it sounds at once
	view.set_effect_density(0.3)
	cues.clear()
	view.handle_event({"type": "unit_spawned", "side": "opponent", "unit_id": "opponent_0", "is_partner": false, "position": Vector2(240, 120)})
	_check(ids.call() == ["ball_open"], "low effects: pop at once (%s)" % [ids.call()])
	# Replacing a fainted unit shows and plays no recall
	view.set_effect_density(1.0)
	var fv = view.get_unit_view(in_id)
	_check(fv != null, "view cues: swapped-in unit has a view")
	if fv != null:
		fv.start_faint()
	cues.clear()
	view.handle_event({"type": "unit_swapped", "side": "player", "out_id": in_id, "in_id": "player_0", "forced": true})
	_check(not ids.call().has("ball_recall"), "fainted unit swapped out: no recall zap")
	p.free()
	view.queue_free()
	await process_frame


# --- Throttling

func _test_throttle_and_concurrency() -> void:
	var p = _player()
	# Minimum interval: 0.06 for hit_light
	_check(p.play_sfx("hit_light"), "first hit plays")
	_check(not p.play_sfx("hit_light"), "same-frame repeat throttled")
	p.advance(0.03)
	_check(not p.play_sfx("hit_light"), "within min_interval throttled")
	p.advance(0.04)
	_check(p.play_sfx("hit_light"), "after min_interval plays")
	# Concurrency limit: two short heavy hits may overlap, a third is limited
	p.advance(0.11)
	_check(p.play_sfx("hit_heavy"), "heavy hit 1")
	p.advance(0.11)
	_check(p.play_sfx("hit_heavy"), "heavy hit 2 overlaps")
	p.advance(0.11)
	var max_c: int = int((p.sounds["hit_heavy"] as Dictionary)["max_concurrent"])
	_check(p.count_active("hit_heavy") == max_c, "reached concurrency cap %d" % max_c)
	_check(not p.play_sfx("hit_heavy"), "concurrency cap drops extra heavy hits")
	# 40 light hits in 0.5 s are limited by interval and concurrency together
	p.stop_all()
	p.reset_throttle()
	var n := 0
	var peak := 0
	var light_cap: int = int((p.sounds["hit_light"] as Dictionary)["max_concurrent"])
	var light_gap: float = float((p.sounds["hit_light"] as Dictionary)["min_interval"])
	for i in 40:
		if p.play_event({"type": "damage", "target_id": "opponent_0", "amount": 5, "effectiveness": 1.0}, "player"):
			n += 1
		peak = maxi(peak, p.count_active("hit_light"))
		p.advance(0.0125)
	_check(n <= ceili(0.5 / light_gap) + 1 and n >= 2, "burst of 40 hits thinned to %d plays" % n)
	_check(peak <= light_cap, "burst never exceeds %d simultaneous hits (peak %d)" % [light_cap, peak])
	# Playable again after the sound ends
	p.advance(5.0)
	_check(p.count_active() == 0 and p.play_sfx("hit_light"), "voices recycled after they end")
	# Total voice limit
	p.stop_all()
	p.reset_throttle()
	p._max_voices = 2
	_check(p.play_sfx("card_draw") and p.play_sfx("hit_light"), "two voices")
	_check(p.play_sfx("evolution") and p.count_active() == 2, "high priority steals the oldest voice when full")
	p.queue_free()
	await process_frame


func _test_ducking_and_opponent_volume() -> void:
	var p = _player()
	var normal_db: float = p.effective_db("hit_light")
	_check(not p.is_ducking(), "not ducking initially")
	_check(p.play_event({"type": "signature_resolved", "side": "player", "hit_ids": ["opponent_0"]}, "player"), "signature hit plays")
	_check(p.is_ducking(), "high priority starts ducking")
	_check(p.effective_db("hit_light") < normal_db - 3.0, "normal hits ducked (%.1f < %.1f)" % [p.effective_db("hit_light"), normal_db])
	_check(is_equal_approx(p.effective_db("hit_heavy"), (p.sounds["hit_heavy"] as Dictionary)["volume_db"] + linear_to_db(p.volume)), "mid priority not ducked")
	p.play_sfx("hit_light")
	var ducked_db: float = float(p.history[-1][1])
	p.advance(1.0)
	_check(not p.is_ducking() and is_equal_approx(p.effective_db("hit_light"), normal_db), "duck releases after duration")
	# Opponent events are quieter
	p.stop_all()
	p.reset_throttle()
	p.play_event({"type": "shield_applied", "side": "player", "unit_id": "player_0"}, "player")
	var own_db: float = float(p.history[-1][1])
	p.reset_throttle()
	p.stop_all()
	p.play_event({"type": "shield_applied", "side": "opponent", "unit_id": "opponent_0"}, "player")
	var rival_db: float = float(p.history[-1][1])
	_check(rival_db < own_db - 1.0, "rival event quieter (%.1f < %.1f)" % [rival_db, own_db])
	_check(ducked_db < normal_db, "hit played during duck was quieter")
	p.queue_free()
	await process_frame


func _test_mute_volume_persistence() -> void:
	var bridge := FakeWebBridge.new()
	var store = SettingsStore.new(bridge)
	store.load_settings()
	var p = _player()
	p.set_volume(store.sfx_volume)
	_check(p.play_ui("ui_click"), "click plays at default volume")
	p.advance(1.0)
	store.set_muted(true)
	p.set_muted(store.muted)
	_check(p.count_active() == 0, "mute stops playing sounds")
	_check(not p.play_ui("ui_click") and not p.play_event({"type": "view_evolution_burst", "side": "player"}, "player"), "muted: nothing plays")
	store.set_muted(false)
	store.set_sfx_volume(0.0)
	p.set_muted(store.muted)
	p.set_volume(store.sfx_volume)
	_check(not p.play_ui("ui_click"), "volume 0: nothing plays")
	store.set_sfx_volume(0.5)
	p.set_volume(store.sfx_volume)
	_check(p.play_ui("ui_click"), "volume restored: plays")
	_check(is_equal_approx(float(p.history[-1][1]), float((p.sounds["ui_click"] as Dictionary)["volume_db"]) + linear_to_db(0.5)), "volume applied in dB")
	_check(not p.play_ui("no_such_ui"), "unknown ui id silent")
	# Like a page reload: a new store reads volume and mute, and a new player applies them
	store.set_muted(true)
	var reloaded = SettingsStore.new(bridge)
	reloaded.load_settings()
	_check(is_equal_approx(reloaded.sfx_volume, 0.5) and reloaded.muted, "volume and mute persisted")
	var p2 = _player()
	p2.set_volume(reloaded.sfx_volume)
	p2.set_muted(reloaded.muted)
	_check(not p2.play_ui("ui_click"), "restored mute applies after refresh")
	p.queue_free()
	p2.queue_free()
	await process_frame


func _test_unlock_and_background() -> void:
	var p = _player()
	p.unlocked = false
	_check(not p.play_event({"type": "view_evolution_burst", "side": "player"}, "player"), "before first gesture: dropped, not blocking")
	_check(p.history.is_empty() and p.count_active() == 0, "nothing queued before unlock")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	p._input(touch)
	_check(p.unlocked, "first touch unlocks audio")
	_check(p.history.is_empty(), "no backlog replay after unlock")
	_check(p.play_event({"type": "barrel_broken", "side": "player"}, "player"), "plays after unlock")
	p._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(p.count_active() == 0, "focus out (background) stops all sounds")
	# A missing file or unknown id causes no error
	_check(not p.play_sfx("does_not_exist"), "unknown sfx id ignored")
	p.queue_free()
	await process_frame
