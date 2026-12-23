extends Node

# Menu/battle loops and one-shot result cues. Kept separate from SFX so music
# can be quiet or disabled without losing combat feedback.
const CONFIG_PATH := "res://data/music_config.json"
const BASE_DB := -9.0
const FADE_SECONDS := 0.55
const SILENT_DB := -80.0
const CUE_RECOVERY_SPEED := 7.0

var volume := 0.45
var muted := false
var unlocked := true
var parent_controlled := false
var current_track := ""
var _players: Array[AudioStreamPlayer] = []
var _active := -1
var _fade_elapsed := 0.0
var _fading := false
var _result: AudioStreamPlayer
var _result_played := false
var _backgrounded := false
var _tracks: Dictionary = {}
var _cue_db := 0.0
var _cue_target_db := 0.0
var _cue_hold := 0.0


func _init() -> void:
	unlocked = not OS.has_feature("web")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	_tracks = parsed if parsed is Dictionary else {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		var player := AudioStreamPlayer.new()
		player.name = "Loop%d" % i
		if OS.has_feature("web"):
			player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(player)
		_players.append(player)
	_result = AudioStreamPlayer.new()
	_result.name = "Result"
	if OS.has_feature("web"):
		_result.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_result)
	_apply_volume()
	_start_requested()


func _input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey) and event.is_pressed():
		# iOS can return from an interruption without a matching focus-in event.
		# An input on the visible game is also a foreground recovery opportunity.
		if OS.has_feature("web") and not bool(JavaScriptBridge.eval("document.visibilityState === 'visible'", true)):
			return
		var recovering := not unlocked or _backgrounded or (not muted and volume > 0.0 and _active >= 0 and _players[_active].stream_paused)
		unlocked = true
		_backgrounded = false
		_update_output()
		if recovering:
			_log_state("gesture")


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			# On the web the battle runs in an iframe; focus on the surrounding page still counts as playing.
			if parent_controlled and OS.has_feature("web") and bool(JavaScriptBridge.eval("document.visibilityState === 'visible'", true)):
				return
			_backgrounded = true
			_pause_players(true)
			_log_state("background")
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_backgrounded = false
			_update_output()
			_log_state("foreground")


func _process(delta: float) -> void:
	if _cue_hold > 0.0:
		_cue_hold = maxf(0.0, _cue_hold - delta)
		if _cue_hold <= 0.0:
			_cue_target_db = 0.0
	_cue_db = lerpf(_cue_db, _cue_target_db, 1.0 - exp(-CUE_RECOVERY_SPEED * delta))
	if not _fading or _active < 0:
		_apply_volume()
		return
	_fade_elapsed += delta
	var t := minf(_fade_elapsed / FADE_SECONDS, 1.0)
	var old := 1 - _active
	_players[_active].volume_db = _db() + linear_to_db(maxf(t, 0.0001))
	_players[old].volume_db = _db() + linear_to_db(maxf(1.0 - t, 0.0001))
	if t >= 1.0:
		_players[old].stop()
		_players[old].stream = null
		_fading = false
		_apply_volume()


func set_track(key: String) -> void:
	if not _tracks.has(key) or key in ["victory", "defeat"]:
		return
	if key == current_track:
		_start_requested()
		return
	current_track = key
	if not key.begins_with("battle"):
		_reset_cue()
	_result_played = false
	if _result != null:
		_result.stop()
		_result.stream = null
	_start_requested()


func play_result(won: bool) -> void:
	_reset_cue()
	current_track = "victory" if won else "defeat"
	_result_played = false
	for player in _players:
		player.stop()
		player.stream = null
	_active = -1
	_fading = false
	_start_requested()


func stop() -> void:
	_reset_cue()
	current_track = ""
	_result_played = false
	_fading = false
	_active = -1
	for player in _players:
		player.stop()
		player.stream = null
	if _result != null:
		_result.stop()
		_result.stream = null


func unlock_from_parent() -> void:
	unlocked = true
	_backgrounded = false
	_update_output()


func set_volume(linear: float) -> void:
	volume = clampf(linear, 0.0, 1.0)
	_update_output()


func set_muted(on: bool) -> void:
	muted = on
	_update_output()


func battle_cue(kind: String) -> void:
	if not current_track.begins_with("battle"):
		return
	match kind:
		"charge":
			_cue_target_db = -3.5
			_cue_hold = 1.25
		"impact":
			_cue_target_db = 2.5
			_cue_hold = 0.24
		"cancel":
			_cue_target_db = 0.0
			_cue_hold = 0.0


func _reset_cue() -> void:
	_cue_db = 0.0
	_cue_target_db = 0.0
	_cue_hold = 0.0


func _update_output() -> void:
	if not unlocked or _backgrounded or muted or volume <= 0.0:
		_pause_players(true)
	else:
		_pause_players(false)
		_start_requested()
	_apply_volume()


func _start_requested() -> void:
	if not is_inside_tree() or not unlocked or muted or volume <= 0.0 or _backgrounded or current_track == "":
		return
	if current_track in ["victory", "defeat"]:
		if _result_played:
			return
		_result.stream = _load_stream(current_track, false)
		_result.volume_db = _db()
		_result.play()
		_result_played = true
		return
	if _active >= 0 and _players[_active].playing and _players[_active].get_meta("track", "") == current_track:
		return
	var next := 0 if _active != 0 else 1
	if _fading:
		_players[next].stop()
	var player := _players[next]
	player.stream = _load_stream(current_track, true)
	player.set_meta("track", current_track)
	player.volume_db = SILENT_DB if _active >= 0 and _players[_active].playing else _db()
	player.play()
	_fading = _active >= 0 and _players[_active].playing
	_fade_elapsed = 0.0
	_active = next


func _load_stream(key: String, loop: bool) -> AudioStream:
	var stream: AudioStream = load(str(_tracks[key])).duplicate()
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = loop
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop
	return stream


func _db() -> float:
	return BASE_DB + linear_to_db(maxf(volume, 0.0001)) + _cue_db


func _apply_volume() -> void:
	if _result != null:
		_result.volume_db = _db()
	if _active >= 0 and not _fading:
		_players[_active].volume_db = _db()


func _pause_players(paused: bool) -> void:
	for player in _players:
		player.stream_paused = paused
	if _result != null:
		_result.stream_paused = paused


func _log_state(reason: String) -> void:
	if not OS.has_feature("web"):
		return
	var detail := "%s; track %s; volume %.2f; muted %s; unlocked %s; background %s; playing %s; paused %s" % [
		reason, current_track, volume, muted, unlocked, _backgrounded,
		_active >= 0 and _players[_active].playing, _active >= 0 and _players[_active].stream_paused]
	JavaScriptBridge.eval("if (window.__creatureArenaLog) window.__creatureArenaLog('music', %s)" % JSON.stringify(detail), true)
