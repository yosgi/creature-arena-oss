extends SceneTree

# Mobile music must recover after a missed focus-in event without overriding
# the player's mute/volume preferences or restarting a healthy loop.
const MusicPlayer := preload("res://scripts/audio/music_player.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func tap(music, pressed: bool = true) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = pressed
	music._input(touch)

func run() -> void:
	var music = MusicPlayer.new()
	music.unlocked = false
	root.add_child(music)
	music.set_track("menu")
	check(music._active == -1, "music waits for the first gesture")
	tap(music)
	check(music.unlocked and music._active >= 0, "first touch starts requested music")
	var loop: AudioStreamPlayer = music._players[music._active]
	tap(music)
	check(music._players[music._active] == loop and loop.playing, "ordinary touches keep the same playback")
	music._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(loop.stream_paused, "backgrounding pauses music")
	tap(music, false)
	check(music._backgrounded and loop.stream_paused, "release alone does not recover music")
	tap(music)
	check(not music._backgrounded and not loop.stream_paused and music._players[music._active] == loop, "touch recovers missing focus-in without replacing the loop")
	music._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	music.set_volume(0.6)
	check(loop.stream_paused, "volume change does not unpause music in background")
	music.set_muted(true)
	music._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	tap(music)
	check(music.muted and loop.stream_paused, "foreground and touch respect stored mute")
	music.set_muted(false)
	check(not loop.stream_paused and music._players[music._active] == loop, "unmute resumes the existing loop")
	music.set_volume(0.0)
	music._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	tap(music)
	check(loop.stream_paused and music.volume == 0.0, "recovery respects zero music volume")
	music.set_volume(0.45)
	loop.stop()
	music.set_track("menu")
	check(music._players[music._active].playing, "same-track request retries an unexpectedly stopped loop")
	music.set_track("battle")
	music._process(0.6)
	music.battle_cue("charge")
	music._process(0.2)
	check(music._cue_db < -2.0, "signature charge opens space in the music")
	music.battle_cue("impact")
	music._process(0.2)
	check(music._cue_db > 0.5, "signature impact brings the music forward")
	music._process(1.0)
	check(absf(music._cue_db) < 0.01, "battle music settles after the hit")
	music.battle_cue("charge")
	music.battle_cue("cancel")
	check(music._cue_target_db == 0.0 and music._cue_hold == 0.0, "cancelled signature releases the music duck")
	music.play_result(true)
	check(music._cue_db == 0.0, "result music starts at its original level")
	var result = music._result
	music._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	tap(music)
	check(music._active == -1 and music._result == result and music._result_played and not result.stream_paused, "result cue resumes without spawning a loop or replaying the cue")
	music.stop()
	music.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	if failures.is_empty():
		print("PASS test_music_recovery: %d checks" % checks)
		quit(0)
	else:
		for message in failures:
			printerr("FAIL: ", message)
		quit(1)
