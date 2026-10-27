extends SceneTree

# 音效播放层的 headless 测试（音频驱动为 Dummy，只验证调度逻辑）：
# - data/sfx_config.json：事件 / UI 映射中的每个 sfx id 都在 sounds 中，且音频文件存在、可加载；必需事件全部映射。
# - 映射：仅本方事件、得球只在增加时、伤害轻 / 重、绝招命中 / 落空、胜负、对方事件降低音量。
# - 节流：同类最小间隔、同类并发上限、全局声部上限；高优先级短时压低普通命中。
# - 静音 / 音量 0 不发声并停止正在播放的声音；音量与静音经 settings_store 持久化后重新应用。
# - Web 首个手势前丢弃（不排队补播），手势后正常；切后台（失去焦点）停止全部声音。
# 运行：godot --headless --path . -s res://tests/test_audio_sfx.gd

const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const SettingsStore := preload("res://scripts/app/settings_store.gd")

const REQUIRED_EVENTS: Array[String] = [
	"card_drawn", "card_played", "pokeballs_changed", "signature_ready", "signature_telegraph",
	"signature_resolved", "evolved", "partner_summoned", "partner_skill_used", "shield_applied", "heal", "damage",
	"barrel_landed", "barrel_broken", "unit_fainted", "unit_swapped", "battle_ended",
	"status_applied", "status_stacks_changed", "protect_blocked",
]
const REQUIRED_UI: Array[String] = ["ui_click", "card_pick", "card_drop", "card_reject", "card_return"]


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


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
	await _test_v5_throttle()
	await _test_throttle_and_concurrency()
	await _test_ducking_and_opponent_volume()
	await _test_mute_volume_persistence()
	await _test_unlock_and_background()
	# 音频服务器在混音线程里回收已停止的播放实例：留一点时间，避免退出时报资源仍在使用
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


# ---------------------------------------------------------------- 配置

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
		_check(ResourceLoader.exists(path) and load(path) is AudioStream, "sound %s loads as AudioStream" % sfx_id)
		for field in ["volume_db", "pitch_jitter", "min_interval", "max_concurrent", "priority"]:
			_check(def.has(field), "sound %s has %s" % [sfx_id, field])
		_check(int(def.get("max_concurrent", 0)) >= 1 and int(def.get("priority", 0)) in [1, 2, 3], "sound %s limits sane" % sfx_id)
	for ev in REQUIRED_EVENTS:
		_check(events.has(ev), "event %s mapped" % ev)
	for u in REQUIRED_UI:
		_check(ui.has(u), "ui %s mapped" % u)
	# 映射中引用的每个 sfx id 都存在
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
				referenced.append(str((c as Dictionary).get("sfx", "")))
	for u in ui:
		referenced.append(str(ui[u]))
	for move_id in cfg.get("move_sounds", {}):
		for stage in (cfg["move_sounds"][move_id] as Dictionary):
			var sound_id := str(cfg["move_sounds"][move_id][stage])
			if sound_id != "":
				referenced.append(sound_id)
	for sfx_id in referenced:
		_check(sounds.has(sfx_id), "referenced sfx id %s defined in sounds" % sfx_id)
	# 路径只出现在 sfx_config.json：音频路径不写在 app / ui / view 脚本里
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
	# 被拒音由 HUD 的 ui_sound(card_reject) 发出，事件层不再配音，避免重复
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
	_check(p.resolve_event({"type": "ultimate_pulse", "side": "player", "move_id": "canon_earthquake"}, "player") == "move_earth_hit", "quake pulse has an earth impact")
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
	_check(p.resolve_event({"type": "battle_ended", "winner": "opponent"}, "opponent") == "battle_win", "guest wins -> win sting")
	_check(p.resolve_event({"type": "battle_ended", "winner": "player"}, "opponent") == "battle_end", "guest loses -> end sting")
	_check(p.resolve_event({"type": "evolved", "side": "player"}, "player") == "evolution", "evolved")
	_check(p.resolve_event({"type": "partner_summoned", "side": "player"}, "player") == "partner_summon", "partner summoned")
	_check(p.resolve_event({"type": "ai_state_changed"}, "player") == "", "unmapped event silent")
	_check(p.event_side({"type": "damage", "target_id": "opponent_1"}) == "opponent" and p.event_side({"type": "heal", "unit_id": "player_2"}) == "player", "side derived from unit ids")
	p.free()


# v5：暴击、守住挡下、控制状态、守住、增益；2v2 单位 id 的席位推断
func _test_v5_mapping() -> void:
	var p = SfxPlayer.new()
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 6, "effectiveness": 1.0, "critical": true}, "player") == "critical", "critical hit -> critical")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 30, "effectiveness": 1.0, "critical": false}, "player") == "hit_heavy", "non-crit big hit still heavy")
	_check(p.resolve_event({"type": "damage", "target_id": "opponent_0", "amount": 0, "protected": true}, "player") == "protect_block", "protected hit -> protect_block")
	_check(p.resolve_event({"type": "protect_blocked", "unit_id": "opponent_0", "source_id": "player_0"}, "player") == "protect_block", "protect_blocked event -> protect_block")
	for sid in ["paralysis", "sleep", "stun"]:
		_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": sid}, "player") == "status_control", "control %s -> status_control" % sid)
	_check(p.resolve_event({"type": "status_applied", "unit_id": "opponent_0", "status": "freeze_x", "control": "stun"}, "player") == "status_control", "unknown id with control field -> status_control")
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "protect"}, "player") == "protect", "protect -> protect")
	for sid in ["speed_up", "attack_up", "crit_up"]:
		_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": sid}, "player") == "buff", "buff %s -> buff" % sid)
	_check(p.resolve_event({"type": "status_applied", "unit_id": "player_0", "status": "mark"}, "player") == "", "other status silent")
	_check(p.resolve_event({"type": "status_stacks_changed", "unit_id": "player_0", "status": "attack_up", "stacks": 2}, "player") == "buff", "stacks changed -> buff")
	_check(p.event_side({"type": "status_applied", "unit_id": "b2_1"}) == "b2" and p.event_side({"type": "damage", "target_id": "a1_0"}) == "a1", "2v2 unit ids -> seat")
	_check(p.event_side({"type": "status_applied", "unit_id": "weird"}) == "", "unparseable unit id -> no side")
	p.free()


# 新音效同样受节流：连续暴击只发一次，间隔超过 min_interval 后再发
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


# ---------------------------------------------------------------- 节流

func _test_throttle_and_concurrency() -> void:
	var p = _player()
	# 最小间隔：hit_light min_interval 0.06
	_check(p.play_sfx("hit_light"), "first hit plays")
	_check(not p.play_sfx("hit_light"), "same-frame repeat throttled")
	p.advance(0.03)
	_check(not p.play_sfx("hit_light"), "within min_interval throttled")
	p.advance(0.04)
	_check(p.play_sfx("hit_light"), "after min_interval plays")
	# 并发上限：hit_heavy 长约 0.65 秒、min_interval 0.1、max_concurrent 2
	p.advance(0.11)
	_check(p.play_sfx("hit_heavy"), "heavy hit 1")
	p.advance(0.11)
	_check(p.play_sfx("hit_heavy"), "heavy hit 2 overlaps")
	p.advance(0.11)
	var max_c: int = int((p.sounds["hit_heavy"] as Dictionary)["max_concurrent"])
	_check(p.count_active("hit_heavy") == max_c, "reached concurrency cap %d" % max_c)
	_check(not p.play_sfx("hit_heavy"), "concurrency cap drops extra heavy hits")
	# 连续投射物 / 伙伴同时攻击：40 次轻命中在 0.5 秒内，被最小间隔与并发上限共同限制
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
	# 声音结束后可再次播放
	p.advance(5.0)
	_check(p.count_active() == 0 and p.play_sfx("hit_light"), "voices recycled after they end")
	# 全局声部上限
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
	# 对方事件更轻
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
	_check(not p.play_ui("ui_click") and not p.play_event({"type": "evolved", "side": "player"}, "player"), "muted: nothing plays")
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
	# "刷新"：新 store 读回音量与静音，新播放层按其设置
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
	_check(not p.play_event({"type": "evolved", "side": "player"}, "player"), "before first gesture: dropped, not blocking")
	_check(p.history.is_empty() and p.count_active() == 0, "nothing queued before unlock")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	p._input(touch)
	_check(p.unlocked, "first touch unlocks audio")
	_check(p.history.is_empty(), "no backlog replay after unlock")
	_check(p.play_event({"type": "barrel_broken", "side": "player"}, "player"), "plays after unlock")
	p._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(p.count_active() == 0, "focus out (background) stops all sounds")
	# 无音频文件 / 未知 id 不报错
	_check(not p.play_sfx("does_not_exist"), "unknown sfx id ignored")
	p.queue_free()
	await process_frame
