extends SceneTree

# App sessions and screens without a real server: solo_session with a real battle, remote_session
# (create, join, resume, snapshots, plays and their refusals, disconnects, replaced seats), battle,
# room and menu screens, mode choice, four-seat lobbies, start-up routing (join link, then
# sessionStorage, then resume ticket, then menu), ticket rotation and removal, server draining, and
# the solo hub with its random challenges. Tickets never reach a URL, log, save or network message.

const Serde := preload("res://scripts/net/serde.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const AppMain := preload("res://scripts/app/app_main.gd")

const TOKEN := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const TICKET := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
const TICKET2 := "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
const NOW := 1_800_000_000.0
const SOLO_SAVE_KEY := "creature_arena.save.v1"
const FAKE_HUB_PATH := "user://test_fake_solo_hub.gd"
const FAKE_BAD_HUB_PATH := "user://test_fake_solo_hub_bad.gd"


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


class FakeTransport extends RefCounted:
	var url := ""
	var ready_state := 0
	var sent: Array[String] = []
	var inbox: Array[String] = []
	var close_code := -1

	func connect_to_url(u: String) -> int:
		url = u
		return OK

	func get_close_code() -> int:
		return close_code

	func poll() -> void:
		pass

	func get_ready_state() -> int:
		return ready_state

	func send_text(text: String) -> int:
		if ready_state != 1:
			return ERR_UNAVAILABLE
		sent.append(text)
		return OK

	func get_available_packet_count() -> int:
		return inbox.size()

	func get_packet_text() -> String:
		return inbox.pop_front()

	func close(_code: int, _reason: String) -> void:
		ready_state = 3

	func push(msg: Dictionary) -> void:
		inbox.append(Serde.to_json(msg))

	func sent_of_type(t: String) -> Array:
		var out: Array = []
		for text in sent:
			var m: Dictionary = Serde.from_json(text)
			if str(m.get("t", "")) == t:
				out.append(m)
		return out


# Another tab has already exchanged the same ticket when this tab receives ticket_invalid
class RaceApi extends RefCounted:
	var calls: Array = []
	var bridge = null

	func resume_room(ticket: String, room_id: String, cb: Callable) -> void:
		calls.append(["resume", ticket, room_id])
		AppSettings.save_resume_ticket(bridge, {"room_id": room_id, "resume_ticket": "ab".repeat(32), "ws_url": "ws://h", "expires_at": 1_800_000_600.0})
		cb.call({"ok": false, "status": 401, "error": "ticket_invalid", "message": "", "data": {}})

	func leave_room(_room_id: String, _token: String, _cb: Callable) -> void:
		pass


# Room API stand-in: calls back at once with preset results and records the calls
class FakeApi extends RefCounted:
	var calls: Array = []
	var result: Dictionary = {}

	var create_extra: Array = []
	var join_teams: Array = []

	func create_room(mode: String, cb: Callable, extra: Dictionary = {}) -> void:
		calls.append(["create", mode])
		create_extra.append(extra.duplicate(true))
		cb.call(result)

	func resume_room(ticket: String, room_id: String, cb: Callable) -> void:
		calls.append(["resume", ticket, room_id])
		cb.call(result)

	func join_room(token: String, cb: Callable, team: Array = []) -> void:
		calls.append(["join", token])
		join_teams.append(team.duplicate())
		cb.call(result)

	func leave_room(room_id: String, _token: String, _cb: Callable) -> void:
		calls.append(["leave", room_id])


# Web bridge stand-in that pretends to run in a browser
class FakeBridge extends RefCounted:
	signal copy_finished(ok: bool)
	signal share_finished(ok: bool)
	var storage: Dictionary = {}
	var local: Dictionary = {}
	var path := "/join/" + "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var replaced: Array = []
	var copied: Array = []

	func get_browser_language() -> String:
		return "en-US"

	func local_get(key: String) -> String:
		return str(local.get(key, ""))

	func local_set(key: String, value: String) -> void:
		local[key] = value

	func local_remove(key: String) -> void:
		local.erase(key)

	func is_web() -> bool:
		return true

	func get_pathname() -> String:
		return path

	func get_origin() -> String:
		return "https://arena.test"

	func replace_path(p: String) -> void:
		replaced.append(p)
		path = p

	func session_get(key: String) -> String:
		return str(storage.get(key, ""))

	func session_set(key: String, value: String) -> void:
		storage[key] = value

	func session_remove(key: String) -> void:
		storage.erase(key)

	func can_share() -> bool:
		return true

	func copy_to_clipboard(text: String) -> void:
		copied.append(text)
		copy_finished.emit(true)

	func share_link(_title: String, _url: String) -> void:
		share_finished.emit(false)


# Sim stand-in for remote mirrors and solo
class MockSim extends RefCounted:
	var loaded: Array = []
	var played: Array = []
	var advanced := 0.0
	var tick := 0
	var elapsed := 0.0
	var is_over := false
	var winner := ""
	var end_reason := ""
	var winner_team := ""
	var pending_events: Array = [{"type": "mirror_noise", "time": 0.0, "tick": 0}]

	func load_snapshot(snap: Dictionary) -> void:
		loaded.append(snap)
		tick = int(snap.get("tick", 0))
		elapsed = float(snap.get("elapsed", 0.0))
		is_over = bool(snap.get("is_over", false))
		winner = str(snap.get("winner", ""))
		end_reason = str(snap.get("end_reason", ""))
		winner_team = str(snap.get("winner_team", ""))
		pending_events.append({"type": "mirror_noise", "time": elapsed, "tick": tick})

	func advance(delta: float) -> void:
		advanced += delta
		elapsed += delta
		pending_events.append({"type": "tick_event", "time": elapsed, "tick": tick})

	func drain_events() -> Array:
		var out := pending_events
		pending_events = []
		return out

	func play_card(side: String, card_id: String, target: Dictionary) -> bool:
		played.append([side, card_id, target])
		pending_events.append({"type": "card_played", "side": side, "card_id": card_id})
		return true


class MockView extends Node2D:
	signal sfx_cue(ev: Dictionary)
	var calls: Array = []
	var events: Array = []

	func set_viewer_side(side: String) -> void:
		calls.append(["set_viewer_side", side])

	func set_remote_mode(on: bool) -> void:
		calls.append(["set_remote_mode", on])

	func setup(sim, _sprites) -> void:
		calls.append(["setup", sim])

	func set_field_rect(_rect: Rect2) -> void:
		pass

	func handle_event(ev: Dictionary) -> void:
		events.append(ev)


class MockHud extends Control:
	signal card_play_requested(card_id: String, target: Dictionary)
	signal restart_requested()
	signal exit_requested()
	signal layout_changed(field_rect: Rect2)
	signal ui_sound(ui_id: String)
	signal settings_requested()
	var setups: Array = []
	var events: Array = []
	var result_actions: Array = []

	func set_result_actions(m: String) -> void:
		result_actions.append(m)
	var banner := ""
	var arena_view = null

	func setup(sim, viewer_side: String) -> void:
		setups.append([sim, viewer_side])

	func set_arena_view(view) -> void:
		arena_view = view

	func get_field_rect() -> Rect2:
		return Rect2(0, 200, 720, 860)

	func set_status_banner(text: String) -> void:
		banner = text

	func handle_event(ev: Dictionary) -> void:
		events.append(ev)

	func emit_layout() -> void:
		layout_changed.emit(get_field_rect())


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var transports: Array = []
var mirrors: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	# Assertions use the English texts; test_app_settings covers language switching
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_solo_real_core()
	_test_solo_mock()
	_test_remote_create_flow()
	_test_remote_guest_battle()
	_test_remote_join_errors()
	_test_remote_resume()
	_test_remote_reject_feedback()
	_test_remote_play_card_timeout()
	await _test_remote_session_replaced()
	await _test_battle_screen()
	await _test_room_screen()
	await _test_menu_screen()
	await _test_battle_screen_v3_signals()
	await _test_remote_resync_no_sfx_replay()
	await _test_language_switch_keeps_session()
	_test_remote_mirror_v3_snapshot()
	# Modes, four seats, resume tickets, restarts and draining, solo entry
	await _test_mode_select()
	await _test_lobby_2v2_host()
	await _test_2v2_guest_team_b()
	await _test_resume_ticket_failures()
	await _test_room_not_found_ends()
	await _test_draining()
	_test_ticket_privacy()
	await _test_startup_routing()
	await _test_solo_hub_entry()
	# Results that arrive late, or without battle_ended
	await _test_forfeit_result_overlay()
	await _test_resync_after_match_ended()
	_test_host_refresh_keeps_invite()
	_test_leave_keeps_other_seat_ticket()
	_test_malformed_server_messages()
	await _test_rematch_rejected_resets_hud()
	_test_draining_and_host_left_texts()
	# Tickets per seat, new match detection and malformed results
	await _test_tickets_per_seat()
	_test_new_match_detection()
	await _test_malformed_result_texts()
	await _test_team_victory_sfx()
	# The audio server frees stopped playbacks on its mixing thread; wait so that exit reports no
	# leaks
	await create_timer(0.2).timeout
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_app_sessions: %d checks" % checks)
		quit(0)
	else:
		printerr("test_app_sessions: %d/%d failed" % [failures.size(), checks])
		quit(1)


# --- Solo

func _test_solo_real_core() -> void:
	var solo = SoloSession.new()
	solo.fixed_seed = 7
	solo.start()
	_check(solo.sim != null and not solo.is_remote() and solo.viewer_side == "player", "solo session creates a local sim")
	var event_count := 0
	for i in 150:
		solo.update(1.0 / 30.0)
		event_count += solo.drain_events().size()
	_check(float(solo.sim.elapsed) >= 4.9, "solo sim advanced ~5 seconds (elapsed %.2f)" % float(solo.sim.elapsed))
	_check(event_count > 0, "solo sim produced events")
	var first = solo.sim
	var changed := [0]
	solo.sim_changed.connect(func() -> void: changed[0] += 1)
	solo.rematch()
	_check(solo.sim != first and changed[0] == 1, "rematch builds a new sim")


func _test_solo_mock() -> void:
	var made: Array = []
	var solo = SoloSession.new({"fake": true}, func(cfg, rng_seed: int) -> RefCounted:
		var s := MockSim.new()
		made.append([cfg, rng_seed, s])
		return s)
	solo.fixed_seed = 100
	solo.start()
	_check(made.size() == 1 and int(made[0][1]) == 101, "factory receives config and seed")
	var start_events: Array = solo.drain_events()
	_check(start_events.size() == 1, "initial sim events queued for dispatch")
	solo.update(0.5)
	var sim: MockSim = made[0][2]
	_check(is_equal_approx(sim.advanced, 0.5), "update advances the local sim")
	solo.play_card("player_c3", {"unit_id": "player_1"})
	_check(sim.played.size() == 1 and sim.played[0][0] == "player" and sim.played[0][1] == "player_c3", "card_play_requested -> sim.play_card(\"player\", ...)")
	var evs: Array = solo.drain_events()
	_check(not evs.is_empty() and str(evs[-1]["type"]) == "card_played", "play_card events collected immediately")
	var ended := [0]
	solo.ended.connect(func() -> void: ended[0] += 1)
	solo.leave()
	_check(ended[0] == 1, "solo leave -> ended")


# --- Remote

func _new_fake_socket() -> RefCounted:
	var socket = BattleSocket.new()
	socket.backoff_jitter = 0.0
	socket.transport_factory = func() -> RefCounted:
		var t := FakeTransport.new()
		transports.append(t)
		return t
	return socket


func _make_remote(api: FakeApi, bridge: FakeBridge) -> RefCounted:
	transports.clear()
	mirrors.clear()
	var socket = _new_fake_socket()
	var factory := func() -> RefCounted:
		var m := MockSim.new()
		mirrors.append(m)
		return m
	var remote = RemoteSession.new(api, socket, bridge, "http://localhost:8080", 3, factory)
	remote.clock_unix = func() -> float: return NOW
	return remote


func _cur() -> FakeTransport:
	return transports[-1]


# 1v1 RoomState with seats s0 and s1.
func _room(state: String, extra: Dictionary = {}) -> Dictionary:
	var waiting := state == "waiting_for_guest" or state == "waiting_for_players"
	var r := {"room_id": "r1", "mode": "1v1", "state": state, "protocol_version": 3,
		"seats": {"s0": {"joined": true, "connected": true, "ready": false, "side": "player", "team": "A", "is_host": true, "pauses_used": 0},
			"s1": {"joined": not waiting, "connected": not waiting, "ready": false, "side": "opponent", "team": "B", "is_host": false, "pauses_used": 0}},
		"paused": false, "pause_seat": "", "grace_left": 0, "result": {}, "rematch": {"s0": false, "s1": false}, "draining": false}
	r.merge(extra, true)
	return r


# 2v2 RoomState; seats not in joined are empty.
func _room4(state: String, joined: Array = ["s0", "s1", "s2", "s3"], extra: Dictionary = {}) -> Dictionary:
	var seats := {}
	for sid in ["s0", "s1", "s2", "s3"]:
		var j: bool = joined.has(sid)
		seats[sid] = {"joined": j, "connected": j, "ready": false, "side": AppSettings.side_for_seat(sid, "2v2"),
			"team": AppSettings.team_for_seat(sid, "2v2"), "is_host": sid == "s0", "pauses_used": 0}
	var r := {"room_id": "r4v", "mode": "2v2", "state": state, "protocol_version": 3, "seats": seats,
		"paused": false, "pause_seat": "", "grace_left": 0, "result": {},
		"rematch": {"s0": false, "s1": false, "s2": false, "s3": false}, "draining": false}
	r.merge(extra, true)
	return r


func _welcome(remote: RefCounted, seat: String, room: Dictionary, last_seq: int = 0) -> void:
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "welcome", "seat": seat, "side": AppSettings.side_for_seat(seat, str(room.get("mode", "1v1"))), "last_seq": last_seq, "room": room})
	remote.update(0.016)


func _ok(data: Dictionary, status: int = 200) -> Dictionary:
	var d := data.duplicate(true)
	d["protocol_version"] = 3
	return {"ok": true, "status": status, "error": "", "message": "", "data": d}


func _err(code: String, status: int = 0) -> Dictionary:
	return {"ok": false, "status": status, "error": code, "message": "", "data": {}}


func _test_remote_create_flow() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = _ok({"room_id": "r1", "mode": "1v1", "seat": "s0", "side": "player", "team": "A",
		"session_token": "host-secret", "resume_ticket": TICKET, "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "wss://arena.test/ws"}, 201)
	var remote := _make_remote(api, bridge)
	var phases: Array = []
	remote.phase_changed.connect(func(p: String) -> void: phases.append(p))
	remote.start_create("1v1")
	_check(api.calls == [["create", "1v1"]], "create_room called with mode 1v1")
	_check(transports.size() == 1 and _cur().url == "wss://arena.test/ws", "socket opened with ws_url from response")
	var stored := AppSettings.load_credentials(bridge)
	_check(str(stored.get("session_token", "")) == "host-secret" and str(stored.get("seat", "")) == "s0", "host credentials stored in sessionStorage")
	var ticket_rec := AppSettings.load_resume_ticket(bridge, NOW)
	_check(str(ticket_rec.get("resume_ticket", "")) == TICKET and str(ticket_rec.get("room_id", "")) == "r1" and int(ticket_rec.get("expires_at", 0)) == int(NOW + 900.0), "resume ticket stored in localStorage with expiry")
	_check(not bridge.storage.values().any(func(v) -> bool: return str(v).contains(TOKEN)), "invite token not persisted")
	_check(remote.get_invite_url() == "https://arena.test/join/" + TOKEN, "invite url uses page origin")
	_check(remote.mode == "1v1" and remote.team == "A", "mode / team from response")
	_welcome(remote, "s0", _room("waiting_for_guest"))
	_check(remote.phase == "lobby" and phases == ["connecting", "lobby"], "welcome -> lobby")
	_check(remote.viewer_side == "player", "host views as player")
	_cur().push({"t": "room", "room": _room("both_joined")})
	remote.update(0.016)
	_check(remote.get_room_state() == "both_joined", "room updates tracked")
	_check(remote.set_ready(true), "ready intent sent")
	var ready_msgs := _cur().sent_of_type("ready")
	_check(ready_msgs.size() == 1 and bool(ready_msgs[0]["ready"]) and int(ready_msgs[0]["seq"]) == 1, "ready message with seq 1")
	_cur().push({"t": "room", "room": _room("countdown", {"countdown_left": 3.0})})
	remote.update(0.016)
	remote.update(1.0)
	_check(remote.get_countdown_left() > 1.5 and remote.get_countdown_left() < 2.1, "countdown ticks down locally")
	# start plus snapshot begin the battle
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "events", "tick": 0, "events": [{"type": "before_snapshot"}]})
	_cur().push({"t": "snapshot", "tick": 5, "state": {"tick": 5, "elapsed": 0.2, "units": {"player_1": {"position": {"__v2": [10.0, 20.0]}}}}})
	remote.update(0.016)
	_check(remote.phase == "battle" and mirrors.size() == 1 and remote.sim == mirrors[0], "first snapshot -> battle with a mirror sim")
	var mirror: MockSim = mirrors[0]
	_check(mirror.loaded.size() == 1 and int(mirror.loaded[0]["tick"]) == 5, "load_snapshot called with snapshot state")
	var pos: Variant = (mirror.loaded[0]["units"] as Dictionary)["player_1"]["position"]
	_check(pos is Vector2 and (pos as Vector2).is_equal_approx(Vector2(10, 20)), "snapshot Vector2 decoded before load_snapshot")
	_check(remote.drain_events().is_empty(), "mirror's own events discarded, pre-snapshot events dropped")
	# config_hash: missing means no verdict, a different one sets config_mismatch, an equal one
	# clears it
	_check(not remote.config_mismatch, "start without config_hash -> no mismatch claimed")
	remote._check_config_hash("0000000000000000")
	_check(remote.config_mismatch, "server config_hash differs from local -> config_mismatch")
	var mismatch_warns := 0
	for i in range(logger.lines.size() - 1, -1, -1):
		if str(logger.lines[i]).contains("battle config differs from server"):
			logger.lines.remove_at(i)
			mismatch_warns += 1
	_check(mismatch_warns == 1, "config mismatch warned once (%d)" % mismatch_warns)
	remote._check_config_hash(BattleConfig.load_default().for_adventure().fingerprint())
	_check(not remote.config_mismatch, "matching config_hash -> no mismatch")
	_cur().push({"t": "events", "tick": 6, "events": [{"type": "projectile_launched", "tick": 6}, {"type": "unit_damaged", "tick": 6}]})
	_cur().push({"t": "snapshot", "tick": 7, "state": {"tick": 7}})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(evs.size() == 2 and str(evs[0]["type"]) == "projectile_launched", "server events forwarded in order")
	_check(mirror.loaded.size() == 2 and mirrors.size() == 1, "later snapshots reuse the same mirror")
	# Finished: rematch vote
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "A", "reason": "knockout"}})})
	remote.update(0.016)
	_check(remote.get_outcome() == "win", "winner_team A -> host wins")
	remote.rematch()
	_check(_cur().sent_of_type("rematch").size() == 1, "rematch intent sent")
	_cur().push({"t": "room", "room": _room("finished", {"rematch": {"s0": true, "s1": false}})})
	remote.update(0.016)
	_check(remote.get_banner() == Loc.t("banner.waiting_rematch") and remote.get_banner_key() == "banner.waiting_rematch", "rematch vote banner")
	var replaced := [0]
	remote.sim_changed.connect(func() -> void: replaced[0] += 1)
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 1, "state": {"tick": 1}})
	remote.update(0.016)
	_check(mirrors.size() == 2 and remote.sim == mirrors[1] and replaced[0] == 1, "rematch start -> new mirror + sim_changed")
	# Leave
	var ended := [0]
	remote.ended.connect(func() -> void: ended[0] += 1)
	remote.leave()
	_check(_cur().sent_of_type("leave").size() == 1, "WS leave sent")
	_check(api.calls.has(["leave", "r1"]), "HTTP leave sent as fallback")
	_check(AppSettings.load_credentials(bridge).is_empty(), "credentials cleared on leave")
	_check(AppSettings.peek_resume_ticket(bridge).is_empty(), "resume ticket deleted on leave")
	_check(ended[0] == 1 and remote.phase == "ended", "leave -> ended")


func _test_remote_guest_battle() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	api.result = _ok({"room_id": "r2", "mode": "1v1", "seat": "s1", "side": "opponent", "team": "B",
		"session_token": "guest-secret", "resume_ticket": TICKET, "ws_url": "ws://localhost:8081"})
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	_check(api.calls == [["join", TOKEN]], "join_room called with invite token")
	_check(str(AppSettings.load_credentials(bridge).get("seat", "")) == "s1", "guest credentials stored before address reset")
	_check(bridge.replaced == ["/"], "address replaced with / after join")
	_check(remote.viewer_side == "opponent" and remote.get_invite_url() == "", "guest views as opponent, no invite link")
	_welcome(remote, "s1", _room("playing"))
	_check(remote.phase == "lobby", "playing room waits for snapshot")
	_cur().push({"t": "snapshot", "tick": 30, "state": {"tick": 30, "elapsed": 1.0}})
	remote.update(0.016)
	_check(remote.phase == "battle", "snapshot -> battle")
	# A play sends a play_card message
	remote.play_card("opponent_c4", {"point": Vector2(240.0, 100.0)})
	var plays := _cur().sent_of_type("play_card")
	_check(plays.size() == 1, "play_card message sent")
	var msg: Dictionary = plays[0]
	_check(int(msg["seq"]) == 1 and str(msg["card_id"]) == "opponent_c4", "play_card seq/card_id")
	_check((msg["target"] as Dictionary)["point"] is Vector2 and ((msg["target"] as Dictionary)["point"] as Vector2).is_equal_approx(Vector2(240, 100)), "play_card target point in world coordinates")
	# A rule refusal arrives only as ack ok:false, so the client creates card_rejected itself
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "insufficient_pokeballs"})
	remote.update(0.016)
	var rule_evs: Array = remote.drain_events()
	_check(rule_evs.size() == 1 and str(rule_evs[0]["type"]) == "card_rejected" and str(rule_evs[0]["reason"]) == "insufficient_pokeballs" and str(rule_evs[0]["card_id"]) == "opponent_c4" and str(rule_evs[0]["side"]) == "opponent", "rule-level ack rejection -> local card_rejected event")
	# A protocol refusal (paused) does the same
	remote.play_card("opponent_c5", {})
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "paused"})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(evs.size() == 1 and str(evs[0]["type"]) == "card_rejected" and str(evs[0]["reason"]) == "paused" and str(evs[0]["card_id"]) == "opponent_c5" and str(evs[0]["side"]) == "opponent", "protocol rejection -> local card_rejected event")
	# The opponent disconnects: a banner with the grace countdown
	_cur().push({"t": "paused", "seat": "s0", "grace_left": 30.0})
	remote.update(0.016)
	_check(remote.get_banner() == Loc.t("banner.opponent_disconnected_grace", {"seconds": 30}) and remote.get_banner().contains("30"), "opponent disconnect banner with grace (%s)" % remote.get_banner())
	remote.update(5.0)
	_check(remote.get_banner() == Loc.t("banner.opponent_disconnected_grace", {"seconds": 25}), "grace counts down (%s)" % remote.get_banner())
	_cur().push({"t": "resumed"})
	remote.update(0.016)
	_check(remote.get_banner() == "", "resumed clears banner")
	# The own connection drops: RECONNECTING
	_cur().ready_state = 3
	remote.update(0.016)
	_check(remote.get_banner_key() == "banner.reconnecting" and remote.get_banner() == Loc.t("banner.reconnecting"), "own disconnect -> RECONNECTING banner")
	remote.play_card("opponent_c6", {})
	var local_evs: Array = remote.drain_events()
	_check(local_evs.size() == 1 and str(local_evs[0]["reason"]) == "disconnected", "play while offline rejected locally")
	remote.update(1.0)
	_welcome(remote, "s1", _room("playing"), 2)
	_check(remote.get_banner_key() == "banner.syncing", "waiting for resync snapshot")
	# start and snapshot after a reconnect belong to the same match, so the mirror is kept
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 90, "state": {"tick": 90}})
	remote.update(0.016)
	_check(remote.get_banner() == "" and mirrors.size() == 1 and (mirrors[0] as MockSim).loaded.size() == 2, "resync snapshot loaded into the same mirror")
	remote.play_card("opponent_c7", {})
	_check(int(_cur().sent_of_type("play_card")[-1]["seq"]) == 3, "seq continues after reconnect")
	# A fatal error shows the error page and clears the credentials
	var failed: Array = []
	remote.failed.connect(func(code: String, _m: String) -> void: failed.append(code))
	_cur().push({"t": "error", "code": "room_closed", "message": "closed"})
	remote.update(0.016)
	_check(failed == ["room_closed"] and remote.phase == "error", "fatal WS error -> error phase")
	_check(AppSettings.load_credentials(bridge).is_empty(), "dead seat credentials cleared")
	_check(AppSettings.peek_resume_ticket(bridge).is_empty(), "closed room -> resume ticket deleted")


func _test_remote_join_errors() -> void:
	for pair in [["invite_not_found", true], ["room_full", true], ["room_closed", true], ["version_mismatch", true], ["room_not_found", true],
			["server_draining", true], ["network_error", false], ["rate_limited", false]]:
		var code: String = pair[0]
		var api := FakeApi.new()
		var bridge := FakeBridge.new()
		api.result = {"ok": false, "status": 0, "error": code, "message": "", "data": {}}
		var remote := _make_remote(api, bridge)
		remote.start_join(TOKEN)
		_check(remote.phase == "error" and remote.error_code == code, "join failure %s -> error phase" % code)
		_check((bridge.replaced == ["/"]) == bool(pair[1]), "address reset only for dead invites (%s)" % code)
		_check(transports.is_empty(), "no socket after failed join (%s)" % code)


func _test_remote_resume() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var creds := {"room_id": "r3", "seat": "s0", "session_token": "tok3", "ws_url": "ws://localhost:8081"}
	AppSettings.save_credentials(bridge, creds)
	var remote := _make_remote(api, bridge)
	remote.start_reconnect(AppSettings.load_credentials(bridge))
	_check(api.calls.is_empty() and transports.size() == 1, "resume goes straight to WS without HTTP")
	_cur().ready_state = 1
	remote.update(0.016)
	var hello: Dictionary = Serde.from_json(_cur().sent[0])
	_check(str(hello["t"]) == "hello" and str(hello["room_id"]) == "r3" and str(hello["session_token"]) == "tok3", "hello uses stored credentials")
	_cur().push({"t": "error", "code": "unauthorized", "message": ""})
	remote.update(0.016)
	_check(remote.phase == "error" and remote.error_code == "unauthorized", "expired seat -> error page")
	_check(AppSettings.load_credentials(bridge).is_empty(), "expired credentials cleared")


# --- Screens

func _test_battle_screen() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	api.result = _ok({"room_id": "r4", "mode": "1v1", "seat": "s1", "side": "opponent", "team": "B",
		"session_token": "t4", "ws_url": "ws://localhost:8081"})
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	_welcome(remote, "s1", _room("playing"))
	_cur().push({"t": "snapshot", "tick": 3, "state": {"tick": 3}})
	remote.update(0.016)
	var screen = BattleScreen.new()
	var view := MockView.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return view
	screen.hud_factory = func() -> Control: return hud
	root.add_child(screen)
	screen.setup(remote, null)
	await process_frame
	_check(view.calls.has(["set_viewer_side", "opponent"]), "guest view flipped to opponent")
	_check(view.calls.has(["set_remote_mode", true]), "remote mode enabled on view")
	_check(hud.setups.size() == 1 and hud.setups[0][0] == remote.sim and hud.setups[0][1] == "opponent", "hud.setup(sim, \"opponent\")")
	_check(hud.arena_view == view, "hud.set_arena_view(view)")
	hud.card_play_requested.emit("opponent_c2", {"point": Vector2(50, 60)})
	var plays := _cur().sent_of_type("play_card")
	_check(plays.size() == 1 and str(plays[0]["card_id"]) == "opponent_c2", "HUD card_play_requested -> play_card message")
	_cur().push({"t": "events", "tick": 4, "events": [{"type": "unit_damaged", "tick": 4}]})
	remote.update(0.016)
	await process_frame
	_check(view.events.size() == 1 and hud.events.size() == 1, "events dispatched to view and hud")
	_cur().push({"t": "paused", "seat": "s0", "grace_left": 12.0})
	remote.update(0.016)
	_check(hud.banner == Loc.t("banner.opponent_disconnected_grace", {"seconds": 12}), "banner forwarded to hud (%s)" % hud.banner)
	hud.restart_requested.emit()
	_check(_cur().sent_of_type("rematch").size() == 1, "HUD restart -> rematch vote")
	hud.exit_requested.emit()
	_check(remote.phase == "ended" and _cur().sent_of_type("leave").size() == 1, "HUD exit -> leave")
	var remote_binding: Callable = screen._bind_sim
	screen.queue_free()
	await process_frame
	_check(not remote.is_connected("sim_changed", remote_binding), "finished battle releases its long-lived session callbacks")

	# Solo: player perspective, not remote
	var solo = SoloSession.new({}, func(_cfg, _seed: int) -> RefCounted: return MockSim.new())
	solo.start()
	var screen2 = BattleScreen.new()
	var view2 := MockView.new()
	var hud2 := MockHud.new()
	screen2.view_factory = func() -> Node: return view2
	screen2.hud_factory = func() -> Control: return hud2
	root.add_child(screen2)
	screen2.setup(solo, null)
	_check(view2.calls.has(["set_viewer_side", "player"]) and view2.calls.has(["set_remote_mode", false]), "solo view: player side, local mode")
	hud2.card_play_requested.emit("player_c1", {})
	_check((solo.sim as MockSim).played.size() == 1 and (solo.sim as MockSim).played[0][0] == "player", "solo HUD play -> sim.play_card(player)")
	var first = solo.sim
	hud2.restart_requested.emit()
	_check(solo.sim != first and hud2.setups.size() == 2 and hud2.setups[1][0] == solo.sim, "solo rematch rebinds view/hud to the new sim")
	screen2.queue_free()
	await process_frame


func _test_room_screen() -> void:
	# Error code -> error page
	for code in ["invite_not_found", "room_full", "room_closed", "version_mismatch", "network_error"]:
		var api := FakeApi.new()
		var bridge := FakeBridge.new()
		api.result = {"ok": false, "status": 0, "error": code, "message": "", "data": {}}
		var remote := _make_remote(api, bridge)
		var screen = RoomScreen.new()
		screen.setup(remote, bridge)
		root.add_child(screen)
		remote.start_join(TOKEN)
		var info := AppErrors.describe(code)
		_check(screen.error_box.visible and not screen.lobby_box.visible, "error view visible for %s" % code)
		_check(screen.error_title_label.text == str(info["title"]) and screen.error_message_label.text == str(info["message"]), "error page text for %s" % code)
		var menu := [0]
		screen.menu_requested.connect(func() -> void: menu[0] += 1)
		screen.menu_button.pressed.emit()
		_check(menu[0] == 1, "error page BACK TO MENU for %s" % code)
		screen.queue_free()
	await process_frame

	# Lobby: seats, ready, copy link
	var api2 := FakeApi.new()
	var bridge2 := FakeBridge.new()
	api2.result = _ok({"room_id": "r5", "mode": "1v1", "seat": "s0", "side": "player", "team": "A",
		"session_token": "t5", "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://localhost:8081"}, 201)
	var remote2 := _make_remote(api2, bridge2)
	var room_screen = RoomScreen.new()
	room_screen.setup(remote2, bridge2)
	root.add_child(room_screen)
	remote2.start_create("1v1")
	_check(room_screen.busy_box.visible and room_screen.status_label.text == Loc.t("room.busy", {"action": Loc.t("room.busy.creating")}), "busy view while connecting")
	_welcome(remote2, "s0", _room("waiting_for_guest"))
	_check(room_screen.lobby_box.visible and room_screen.status_label.text == Loc.t("room.state.waiting"), "waiting page status")
	_check(room_screen.title_label.text == Loc.t("room.title.1v1"), "lobby title shows the 1v1 mode")
	_check(room_screen.invite_panel.visible and room_screen.link_label.text == "https://arena.test/join/" + TOKEN, "invite link shown")
	_check(not room_screen.ready_button.visible, "no READY before guest joins")
	_check(room_screen.seat_rows.size() == 2 and room_screen.seats_col.get_child_count() == 2, "1v1 lobby shows two seats")
	var guest_status: Label = room_screen.seat_rows["s1"]["status"]
	_check(guest_status.text == Loc.t("room.seat.empty"), "guest seat empty")
	_check((room_screen.seat_rows["s0"]["name"] as Label).text.contains(Loc.t("room.seat.you")) and (room_screen.seat_rows["s1"]["name"] as Label).text.contains(Loc.t("room.seat.rival")), "you / rival markers")
	_check((room_screen.seat_rows["s0"]["detail"] as Label).text == Loc.t("room.seat.detail_host", {"team": Loc.t("room.team.A")}), "host badge and team on seat 1")
	var invite_height_before: float = room_screen.invite_panel.get_combined_minimum_size().y
	room_screen.copy_button.pressed.emit()
	_check(bridge2.copied == ["https://arena.test/join/" + TOKEN] and room_screen.copy_result_label.text == Loc.t("room.link_copied"), "COPY LINK shows result")
	_check(room_screen.invite_panel.get_combined_minimum_size().y == invite_height_before, "copy feedback keeps invitation layout stable")
	room_screen.share_button.pressed.emit()
	_check(room_screen.copy_result_label.text == Loc.t("room.share_cancelled"), "SHARE shows result")
	_check(room_screen.invite_panel.get_combined_minimum_size().y == invite_height_before, "share feedback keeps invitation layout stable")
	var joined := _room("both_joined")
	(joined["seats"] as Dictionary)["s1"]["ready"] = true
	_cur().push({"t": "room", "room": joined})
	remote2.update(0.016)
	_check(guest_status.text == Loc.t("room.seat.ready") and room_screen.ready_button.visible and room_screen.ready_button.text == Loc.t("room.ready"), "guest ready shown, READY button available")
	await process_frame
	var col: Control = room_screen.status_label.get_parent()
	_check(col.size.y <= 1280.0 and col.size.x <= 720.0, "lobby fits the 720x1280 portrait base (%s)" % col.size)
	room_screen.ready_button.pressed.emit()
	var readies := _cur().sent_of_type("ready")
	_check(readies.size() == 1 and bool(readies[0]["ready"]), "READY toggles to true")
	var both := _room("countdown", {"countdown_left": 3.0})
	(both["seats"] as Dictionary)["s0"]["ready"] = true
	(both["seats"] as Dictionary)["s1"]["ready"] = true
	_cur().push({"t": "room", "room": both})
	remote2.update(0.016)
	_check(room_screen.countdown_label.visible and room_screen.countdown_label.text == "3", "countdown shown")
	_check(room_screen.ready_button.text == Loc.t("room.cancel_ready") and not room_screen.invite_panel.visible, "cancel ready offered, invite hidden during countdown")
	_cur().ready_state = 3
	remote2.update(0.016)
	_check(room_screen.status_label.text == Loc.t("room.state.offline") and room_screen.ready_button.disabled, "lobby shows RECONNECTING when offline")
	room_screen.leave_button.pressed.emit()
	_check(remote2.phase == "ended" and api2.calls.has(["leave", "r5"]), "LEAVE leaves the room")
	room_screen.queue_free()
	await process_frame


func _test_menu_screen() -> void:
	var menu = MenuScreen.new()
	root.add_child(menu)
	await process_frame
	var hits: Array = []
	menu.solo_requested.connect(func() -> void: hits.append("solo"))
	menu.friend_requested.connect(func() -> void: hits.append("friend"))
	menu.solo_button.pressed.emit()
	menu.friend_button.pressed.emit()
	_check(hits == ["solo", "friend"], "menu entries emit their signals")
	_check(menu.solo_button.size.is_equal_approx(menu.friend_button.size) and menu.solo_button.size.y >= 110.0, "two equal, large entries (%s / %s)" % [menu.solo_button.size, menu.friend_button.size])
	menu.queue_free()
	await process_frame


# Enters a battle as the guest and returns the session.
func _remote_in_battle(api: FakeApi, bridge: FakeBridge) -> RefCounted:
	bridge.path = "/"
	var creds := {"room_id": "r6", "seat": "s1", "session_token": "tok6", "ws_url": "ws://localhost:8081"}
	AppSettings.save_credentials(bridge, creds)
	var remote := _make_remote(api, bridge)
	remote.start_reconnect(AppSettings.load_credentials(bridge))
	_welcome(remote, "s1", _room("playing"))
	_cur().push({"t": "snapshot", "tick": 30, "state": {"tick": 30, "elapsed": 1.0}})
	remote.update(0.016)
	remote.drain_events()
	return remote


func _rejects(evs: Array) -> Array:
	var out: Array = []
	for ev in evs:
		if str((ev as Dictionary).get("type", "")) == "card_rejected":
			out.append([str(ev["card_id"]), str(ev["reason"])])
	return out


# Every refused play_card creates one card_rejected per seq, merged with a server event for the same
# card.
func _test_remote_reject_feedback() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_check(remote.phase == "battle", "in battle for reject tests")
	# A refusal with a repeated cached ack is reported once
	remote.play_card("opponent_c1", {})
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "signature_cooldown"})
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "signature_cooldown"})
	remote.update(0.016)
	remote._on_ack(1, false, "signature_cooldown", "play_card")
	_check(_rejects(remote.drain_events()) == [["opponent_c1", "signature_cooldown"]], "one card_rejected per seq")
	_check(remote.last_reject_reason == "signature_cooldown", "last reject reason recorded")
	# ok:true reports nothing
	remote.play_card("opponent_c2", {})
	_cur().push({"t": "ack", "seq": 2, "ok": true, "reason": ""})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()).is_empty(), "accepted play -> no rejection")
	# Server event first, ack later: only the server's event is forwarded
	remote.play_card("opponent_c3", {})
	_cur().push({"t": "events", "tick": 31, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c3", "reason": "unit_busy"}]})
	_cur().push({"t": "ack", "seq": 3, "ok": false, "reason": "unit_busy"})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c3", "unit_busy"]], "server card_rejected first -> ack does not duplicate it")
	# Ack first, server event later: only the local one remains
	remote.play_card("opponent_c4", {})
	_cur().push({"t": "ack", "seq": 4, "ok": false, "reason": "invalid_target"})
	remote.update(0.016)
	_cur().push({"t": "events", "tick": 32, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c4", "reason": "invalid_target"}, {"type": "unit_damaged", "tick": 32}]})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(_rejects(evs) == [["opponent_c4", "invalid_target"]] and evs.size() == 2, "ack first -> later server card_rejected suppressed, other events kept")
	# Merging has a time window: a much later refusal of the same card is reported
	remote.update(remote.REJECT_DEDUPE_SECONDS + 1.0)
	_cur().push({"t": "events", "tick": 90, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c4", "reason": "card_not_in_hand"}]})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c4", "card_not_in_hand"]], "dedupe window expires")
	# Protocol reasons also create the event
	remote.play_card("opponent_c5", {})
	_cur().push({"t": "ack", "seq": 5, "ok": false, "reason": "stale_seq"})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c5", "stale_seq"]], "protocol-level rejection still synthesized")


# A play that times out or is rate limited expires with card_rejected(timeout). A late ack is not
# reported and nothing is resent.
func _test_remote_play_card_timeout() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	remote.play_card("opponent_c1", {})
	remote.update(1.0)
	_check(_rejects(remote.drain_events()).is_empty(), "no feedback before 1.5s")
	remote.update(0.6)
	_check(_rejects(remote.drain_events()) == [["opponent_c1", "timeout"]], "unacked play_card -> card_rejected(timeout) after 1.5s")
	remote.update(3.5)
	_check(_cur().sent_of_type("play_card").size() == 1, "voided play_card never resent")
	# The server did execute it: the late ok reports nothing and the snapshot corrects the hand
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	_cur().push({"t": "snapshot", "tick": 40, "state": {"tick": 40, "elapsed": 2.0}})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()).is_empty(), "late ok ack after timeout -> no second feedback")
	_check((remote.sim as MockSim).loaded.size() == 2, "following snapshot loaded to correct the UI")
	# Rate limited: expires at once
	remote.play_card("opponent_c2", {})
	remote.play_card("opponent_c3", {})
	_cur().push({"t": "error", "code": "rate_limited", "message": "Too many messages."})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c2", "timeout"], ["opponent_c3", "timeout"]], "rate_limited -> pending plays rejected immediately")
	_cur().push({"t": "ack", "seq": 3, "ok": false, "reason": "insufficient_pokeballs"})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()).is_empty(), "late ok:false ack after rate-limit void -> no second feedback")
	remote.update(5.0)
	_check(_cur().sent_of_type("play_card").size() == 3 and remote.phase == "battle", "rate-limited plays not resent, session continues")
	remote.play_card("opponent_c4", {})
	_check(int(_cur().sent_of_type("play_card")[-1]["seq"]) == 4, "new play uses a fresh seq")


# A duplicated tab uses the same credentials and the server closes this one with 4000: an error page
# and no reconnect. Returning to the menu clears only this tab's storage and sends no leave, which
# would make the other tab forfeit.
func _test_remote_session_replaced() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	var remote := _remote_in_battle(api, bridge)
	# The other tab may have exchanged the ticket, so this tab must not delete it from localStorage
	AppSettings.save_resume_ticket(bridge, {"room_id": "r6", "resume_ticket": TICKET2, "ws_url": "ws://localhost:8081", "expires_at": NOW + 600.0})
	# A duplicated tab copies sessionStorage with the same credentials
	var other_tab := FakeBridge.new()
	other_tab.storage = bridge.storage.duplicate(true)
	var failed: Array = []
	remote.failed.connect(func(code: String, _m: String) -> void: failed.append(code))
	var screen = RoomScreen.new()
	screen.setup(remote, bridge)
	root.add_child(screen)
	_cur().close_code = 4000
	_cur().ready_state = 3
	remote.update(0.016)
	_check(failed == ["session_replaced"] and remote.phase == "error" and remote.error_code == "session_replaced", "4000 close -> session_replaced error phase")
	_check(AppSettings.load_credentials(bridge).is_empty(), "this tab's credentials cleared (refresh will not fight again)")
	_check(not AppSettings.load_credentials(other_tab).is_empty(), "other tab's credentials untouched")
	_check(str(AppSettings.peek_resume_ticket(bridge).get("resume_ticket", "")) == TICKET2, "replaced seat keeps the shared resume ticket")
	remote.update(60.0)
	_check(transports.size() == 1, "no reconnect after replaced")
	_check(screen.error_box.visible and screen.error_title_label.text == Loc.t("error.session_replaced.title"), "error page shows OPENED IN ANOTHER TAB (%s)" % screen.error_title_label.text)
	_check(screen.menu_button.text == Loc.t("error_page.back_to_menu"), "error page offers BACK TO MENU")
	var menu := [0]
	screen.menu_requested.connect(func() -> void: menu[0] += 1)
	screen.menu_button.pressed.emit()
	_check(menu[0] == 1, "BACK TO MENU requested")
	remote.dispose()
	# Even leave(), for example from the HUD, must not send a leave for that seat
	var remote2 := _remote_in_battle(api, FakeBridge.new())
	var ended := [0]
	remote2.ended.connect(func() -> void: ended[0] += 1)
	_cur().close_code = 4000
	_cur().ready_state = 3
	remote2.update(0.016)
	remote2.leave()
	_check(ended[0] == 1 and remote2.phase == "ended", "leave after replaced still returns to menu")
	_check(not api.calls.has(["leave", "r6"]), "no HTTP leave for a seat owned by another tab")
	_check(not AppSettings.peek_resume_ticket(bridge).is_empty(), "leave after replaced keeps the other tab's ticket")
	_check(_cur().sent_of_type("leave").is_empty(), "no WS leave for a seat owned by another tab")
	screen.queue_free()
	await process_frame


# --- HUD signals, sound and language switching

func _new_sfx() -> Node:
	var sfx = SfxPlayer.new()
	sfx.unlocked = true
	root.add_child(sfx)
	return sfx


# HUD ui_sound reaches the player, settings_requested is forwarded to app_main, battle events go to
# play_event.
func _test_battle_screen_v3_signals() -> void:
	var solo = SoloSession.new({}, func(_cfg, _seed: int) -> RefCounted: return MockSim.new())
	solo.start()
	var sfx = _new_sfx()
	var screen = BattleScreen.new()
	var view := MockView.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return view
	screen.hud_factory = func() -> Control: return hud
	screen.sfx = sfx
	root.add_child(screen)
	screen.setup(solo, null)
	var asked := [0]
	screen.settings_requested.connect(func() -> void: asked[0] += 1)
	hud.settings_requested.emit()
	_check(asked[0] == 1, "HUD settings_requested -> battle screen settings_requested")
	hud.ui_sound.emit("card_pick")
	_check(sfx.history.size() == 1 and str(sfx.history[0][0]) == "card_pick", "HUD ui_sound -> sfx.play_ui (%s)" % [sfx.history])
	# A solo play creates card_played, which plays its sound on the same frame
	hud.card_play_requested.emit("player_c1", {})
	_check(str(sfx.history[-1][0]) == "card_play", "dispatched card_played plays card_play (%s)" % [sfx.history])
	_check(hud.events.size() >= 1 and str(hud.events[-1].get("type", "")) == "card_played", "event still dispatched to HUD")
	screen.queue_free()
	sfx.queue_free()
	await process_frame


# After a reconnect, events before the snapshot are dropped, and older ones after it update the view
# without sound.
func _test_remote_resync_no_sfx_replay() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	var sfx = _new_sfx()
	var screen = BattleScreen.new()
	var view := MockView.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return view
	screen.hud_factory = func() -> Control: return hud
	screen.sfx = sfx
	root.add_child(screen)
	screen.setup(remote, null)
	# Current events are heard
	_cur().push({"t": "events", "tick": 31, "events": [{"type": "barrel_landed", "barrel_id": "b1", "time": 1.0, "tick": 31}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(sfx.history.size() == 1 and str(sfx.history[0][0]) == "barrel_land", "live event plays its sound")
	# Events between reconnect and snapshot are not forwarded
	_cur().ready_state = 3
	remote.update(0.016)
	remote.update(1.0)
	_welcome(remote, "s1", _room("playing"), 0)
	_check(_cur().inbox.is_empty(), "reconnected")
	_cur().push({"t": "events", "tick": 40, "events": [{"type": "signature_resolved", "side": "player", "hit_ids": ["opponent_0"], "time": 1.3, "tick": 40}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(hud.events.size() == 1 and sfx.history.size() == 1, "events before resync snapshot are dropped (no replay)")
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 270, "state": {"tick": 270, "elapsed": 9.0}})
	# After the snapshot: one event much older than it, and a current one
	_cur().push({"t": "events", "tick": 41, "events": [{"type": "barrel_broken", "barrel_id": "b1", "side": "player", "time": 1.4, "tick": 41}]})
	_cur().push({"t": "events", "tick": 271, "events": [{"type": "partner_summoned", "side": "player", "unit_id": "player_1", "time": 9.0, "tick": 271}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(hud.events.size() == 3, "post-snapshot events still reach the HUD (%d)" % hud.events.size())
	# View cues follow the same rule
	view.sfx_cue.emit({"type": "view_evolution_burst", "unit_id": "player_0", "side": "player", "time": 1.4})
	view.sfx_cue.emit({"type": "view_evolution_burst", "unit_id": "player_0", "side": "player", "time": 9.0})
	var ids: Array = []
	for h in sfx.history:
		ids.append(str(h[0]))
	_check(ids == ["barrel_land", "partner_summon", "evolution"], "stale event / cue not replayed, fresh ones played (%s)" % [ids])
	screen.queue_free()
	sfx.queue_free()
	await process_frame


# Switching the language changes only local texts, not the session, mirror, credentials, pending
# plays or messages.
func _test_language_switch_keeps_session() -> void:
	var bridge := FakeBridge.new()
	var remote := _remote_in_battle(FakeApi.new(), bridge)
	var screen = RoomScreen.new()
	screen.setup(remote, bridge)
	root.add_child(screen)
	var battle = BattleScreen.new()
	var hud := MockHud.new()
	battle.view_factory = func() -> Node: return MockView.new()
	battle.hud_factory = func() -> Control: return hud
	root.add_child(battle)
	battle.setup(remote, null)
	remote.play_card("opponent_c1", {"point": Vector2(10, 20)})
	_cur().push({"t": "paused", "seat": "s0", "grace_left": 20.0})
	remote.update(0.016)
	var sent_before := _cur().sent.size()
	var creds_before := AppSettings.load_credentials(bridge)
	var sim_before = remote.sim
	var loaded_before := (remote.sim as MockSim).loaded.size()
	var phase_before: String = remote.phase
	var en_banner: String = hud.banner
	Loc.set_locale("zh_CN")
	_check(remote.phase == phase_before and remote.sim == sim_before and (remote.sim as MockSim).loaded.size() == loaded_before, "language switch keeps phase and mirror sim")
	_check(AppSettings.load_credentials(bridge) == creds_before and not creds_before.is_empty(), "language switch keeps seat credentials")
	_check(_cur().sent.size() == sent_before, "language switch sends no network message")
	_check(hud.banner == "对手已断线 · 20 秒" and hud.banner != en_banner, "battle banner re-rendered in Chinese (%s)" % hud.banner)
	_check(screen.title_label.text == "好友房间 · 1v1", "room screen refreshed in Chinese (%s)" % screen.title_label.text)
	for text in _cur().sent:
		_check(not text.contains("zh_CN") and not text.contains("locale") and not text.contains("language"), "no locale in network messages")
	# A pending play is unaffected: its ack still matches by seq
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "insufficient_pokeballs"})
	remote.update(0.016)
	var evs := _rejects(remote.drain_events())
	_check(evs == [["opponent_c1", "insufficient_pokeballs"]], "pending play still resolved after switch (%s)" % [evs])
	Loc.set_locale("en")
	_check(screen.title_label.text == Loc.t("room.title.1v1") and screen.title_label.text == "Friend Room · 1v1", "room screen back to English")
	screen.queue_free()
	battle.queue_free()
	await process_frame


# A mirror (a real BattleSim that is never stepped) restores an encoded snapshot. Its own snapshot
# equals the server's, including partners, barrels, evolution stages, roles and statuses.
func _test_remote_mirror_v3_snapshot() -> void:
	var config = BattleConfig.load_default().for_adventure()
	var server_sim = BattleSim.new(config, 4242)
	server_sim.set_tactics_enabled("player", true)
	server_sim.set_tactics_enabled("opponent", true)
	for i in 30 * 40:
		server_sim.advance(1.0 / 30.0)
		server_sim.drain_events()
		if server_sim.is_over:
			break
	transports.clear()
	var socket = BattleSocket.new()
	socket.backoff_jitter = 0.0
	socket.transport_factory = func() -> RefCounted:
		var t := FakeTransport.new()
		transports.append(t)
		return t
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var remote = RemoteSession.new(FakeApi.new(), socket, bridge, "http://localhost:8080", 2)
	remote.start_reconnect({"room_id": "r9", "seat": "s1", "session_token": "tok9", "ws_url": "ws://localhost:8081"})
	_welcome(remote, "s1", _room("playing"))
	var snap: Dictionary = server_sim.snapshot("opponent")
	_cur().push({"t": "snapshot", "tick": int(snap.get("tick", 0)), "state": snap})
	remote.update(0.016)
	_check(remote.phase == "battle" and remote.sim != null, "real mirror built from v3 snapshot")
	if remote.sim == null:
		return
	var expected: String = JSON.stringify(Serde.from_json(Serde.to_json(snap)), "", true)
	var mirrored: String = JSON.stringify(Serde.from_json(Serde.to_json(remote.sim.snapshot("opponent"))), "", true)
	_check(expected == mirrored, "mirror re-exports the same snapshot (v3 fields restored)")
	_check(snap.has("partner") and snap.has("barrels"), "v3 snapshot has partner and barrels")
	var units: Dictionary = snap.get("units", {})
	var fields_ok := not units.is_empty()
	for uid in units:
		var u: Dictionary = units[uid]
		for f in ["role", "evolution_stage", "max_evolution_stage", "is_partner", "partner_time_left", "statuses", "signature_ready_time"]:
			if not u.has(f):
				fields_ok = false
	_check(fields_ok, "v3 unit fields present in snapshot")
	_check(remote.drain_events().is_empty(), "mirror's own events discarded")
	# The mirror predicts playable cards as the server does
	for card in server_sim.get_hand("opponent"):
		var cid: String = str((card as Dictionary).get("card_id", ""))
		var a: Dictionary = server_sim.can_play_card("opponent", cid, {})
		var b: Dictionary = remote.sim.can_play_card("opponent", cid, {})
		_check(bool(a.get("ok", false)) == bool(b.get("ok", false)) and str(a.get("reason", "")) == str(b.get("reason", "")), "mirror can_play_card matches server for %s (%s / %s)" % [cid, a, b])
	remote.dispose()


# --- Mode selection

func _test_mode_select() -> void:
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var screen = RoomScreen.new()
	screen.setup(null, bridge)
	root.add_child(screen)
	await process_frame
	_check(screen.mode_box.visible and not screen.lobby_box.visible and not screen.busy_box.visible and not screen.error_box.visible, "no session -> mode select page")
	_check(screen.status_label.text == Loc.t("room.mode.title"), "mode select heading")
	var b1: Button = screen.mode_buttons["1v1"]
	var b3: Button = screen.mode_buttons["coop_pve"]
	_check(b1.size.is_equal_approx(b3.size) and b1.size.y >= 110.0 and not screen.mode_buttons.has("2v2"), "only 1v1 and co-op are available")
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0 and col.size.x <= 720.0, "mode select fits 720x1280 (%s)" % col.size)
	var chosen: Array = []
	screen.mode_chosen.connect(func(m: String) -> void: chosen.append(m))
	var back := [0]
	screen.menu_requested.connect(func() -> void: back[0] += 1)
	b3.pressed.emit()
	b1.pressed.emit()
	screen.mode_back_button.pressed.emit()
	_check(chosen == ["coop_pve", "1v1"] and back[0] == 1, "mode entries emit mode_chosen, back returns to menu")
	Loc.set_locale("zh_CN")
	_check(screen.status_label.text == "选择对战模式", "mode page in Chinese")
	_check((screen._mode_labels["1v1"][0] as Label).text == "1v1 好友对战" and (screen._mode_labels["coop_pve"][0] as Label).text == "双人合作挑战", "two explicit entries in Chinese")
	Loc.set_locale("en")
	screen.queue_free()
	# The create request carries the mode
	for m in ["2v2", "1v1", "bogus"]:
		var api := FakeApi.new()
		api.result = _err("network_error")
		var remote := _make_remote(api, bridge)
		remote.start_create(m)
		var want: String = "1v1" if m == "bogus" else m
		_check(api.calls == [["create", want]] and remote.mode == want, "create request carries mode %s" % want)
	await process_frame


# --- Four-seat lobby (host s0, team A)

func _status_of(screen, seat_id: String) -> String:
	return (screen.seat_rows[seat_id]["status"] as Label).text


func _name_of(screen, seat_id: String) -> String:
	return (screen.seat_rows[seat_id]["name"] as Label).text


func _test_lobby_2v2_host() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = _ok({"room_id": "r4v", "mode": "2v2", "seat": "s0", "side": "a1", "team": "A", "session_token": "t4v",
		"resume_ticket": TICKET, "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://localhost:8081"}, 201)
	var remote := _make_remote(api, bridge)
	var screen = RoomScreen.new()
	screen.setup(remote, bridge)
	root.add_child(screen)
	remote.start_create("2v2")
	_check(api.calls == [["create", "2v2"]] and remote.viewer_side == "a1" and remote.team == "A", "2v2 host is a1 on team A")
	var waiting := _room4("waiting_for_guest", ["s0", "s1", "s2"])
	(waiting["seats"] as Dictionary)["s0"]["ready"] = true
	(waiting["seats"] as Dictionary)["s1"]["connected"] = false
	_welcome(remote, "s0", waiting)
	_check(screen.title_label.text == Loc.t("room.title.2v2"), "lobby title shows 2v2")
	_check(screen.seat_rows.size() == 4, "four seat rows")
	var order: Array = []
	for c in screen.seats_col.get_children():
		order.append(str(c.name))
	_check(order == ["Seat_s0", "Seat_s2", "Seat_s1", "Seat_s3"], "own team listed first (%s)" % [order])
	_check(_name_of(screen, "s0") == Loc.t("room.seat.label", {"seat": "Player 1", "who": Loc.t("room.seat.you")}), "seat 1 is you (%s)" % _name_of(screen, "s0"))
	_check(_name_of(screen, "s2").contains("Player 3") and _name_of(screen, "s2").contains(Loc.t("room.seat.teammate")), "seat 3 is your teammate")
	_check(_name_of(screen, "s1").contains("Player 2") and _name_of(screen, "s1").contains(Loc.t("room.seat.rival")), "seat 2 is a rival")
	_check(_name_of(screen, "s3").contains(Loc.t("room.seat.rival")), "seat 4 is a rival")
	_check((screen.seat_rows["s0"]["detail"] as Label).text == "Team A · Host" and (screen.seat_rows["s2"]["detail"] as Label).text == "Team A" and (screen.seat_rows["s1"]["detail"] as Label).text == "Team B", "team and host badge per seat")
	_check(_status_of(screen, "s0") == Loc.t("room.seat.ready") and _status_of(screen, "s1") == Loc.t("room.seat.offline") and _status_of(screen, "s2") == Loc.t("room.seat.not_ready") and _status_of(screen, "s3") == Loc.t("room.seat.empty"), "ready / disconnected / online / empty statuses")
	_check(screen.status_label.text == "Waiting for players (3/4)", "waiting status counts all seats (%s)" % screen.status_label.text)
	_check(screen.sub_label.text == Loc.t("room.state.waiting.host_more", {"open": 1}), "host told how many seats are open")
	_check(screen.invite_panel.visible and not screen.ready_button.visible, "invite shown while seats are open")
	await process_frame
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0 and col.size.x <= 720.0, "2v2 waiting lobby fits 720x1280 (%s)" % col.size)
	# Everybody has joined
	var full := _room4("both_joined")
	_cur().push({"t": "room", "room": full})
	remote.update(0.016)
	_check(screen.status_label.text == Loc.t("room.state.all_joined") and screen.ready_button.visible and not screen.invite_panel.visible, "all seats joined -> READY")
	screen.ready_button.pressed.emit()
	_check(_cur().sent_of_type("ready").size() == 1, "READY sent")
	var mine_ready := _room4("both_joined")
	(mine_ready["seats"] as Dictionary)["s0"]["ready"] = true
	(mine_ready["seats"] as Dictionary)["s3"]["ready"] = true
	_cur().push({"t": "room", "room": mine_ready})
	remote.update(0.016)
	_check(screen.sub_label.text == "Waiting for others to get ready (2/4)", "ready count across all seats (%s)" % screen.sub_label.text)
	var cd := _room4("countdown", ["s0", "s1", "s2", "s3"], {"countdown_left": 3.0})
	for sid in ["s0", "s1", "s2", "s3"]:
		(cd["seats"] as Dictionary)[sid]["ready"] = true
	_cur().push({"t": "room", "room": cd})
	remote.update(0.016)
	_check(screen.countdown_label.visible and screen.countdown_label.text == "3", "countdown for all seats")
	_check(_status_of(screen, "s1") == Loc.t("room.seat.ready") and _status_of(screen, "s3") == Loc.t("room.seat.ready"), "every seat shows ready during countdown")
	await process_frame
	_check(col.size.y <= 1280.0, "2v2 countdown lobby fits 720x1280 (%s)" % col.size)
	# In battle the disconnect banner names the seat
	_cur().push({"t": "room", "room": _room4("playing")})
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30, "mode": "2v2"})
	_cur().push({"t": "snapshot", "tick": 1, "state": {"tick": 1}})
	remote.update(0.016)
	_check(remote.phase == "battle", "2v2 battle starts")
	_cur().push({"t": "paused", "seat": "s1", "grace_left": 20.0})
	remote.update(0.016)
	_check(remote.get_banner() == "Rival (Player 2) disconnected · 20s", "rival disconnect banner names the seat (%s)" % remote.get_banner())
	_cur().push({"t": "paused", "seat": "s2", "grace_left": 9.0})
	remote.update(0.016)
	_check(remote.get_banner() == "Teammate (Player 3) disconnected · 9s", "teammate disconnect banner (%s)" % remote.get_banner())
	Loc.set_locale("zh_CN")
	_check(remote.get_banner() == "队友（玩家 3）已断线 · 9 秒", "banner re-rendered in Chinese (%s)" % remote.get_banner())
	Loc.set_locale("en")
	_cur().push({"t": "resumed"})
	var off := _room4("playing")
	(off["seats"] as Dictionary)["s3"]["connected"] = false
	_cur().push({"t": "room", "room": off})
	remote.update(0.016)
	_check(remote.get_banner() == "Rival (Player 4) disconnected", "offline seat without pause (%s)" % remote.get_banner())
	# Finished: result by team, rematch vote by everybody
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2", "s3"], {"result": {"winner_team": "B", "reason": "knockout"}, "rematch": {"s0": true, "s1": false, "s2": true, "s3": false}})})
	remote.update(0.016)
	_check(remote.get_outcome() == "lose", "team B won -> host loses")
	_check(_status_of(screen, "s0") == Loc.t("room.seat.wants_rematch") and _status_of(screen, "s2") == Loc.t("room.seat.wants_rematch") and _status_of(screen, "s1") == Loc.t("room.seat.online"), "rematch votes per seat")
	_check(screen.sub_label.text.contains("Rematch: 2/4 agreed") and screen.sub_label.text.contains(Loc.t("result.lose")), "result and vote count (%s)" % screen.sub_label.text)
	_check(remote.get_banner() == "Waiting for everyone to agree (2/4)", "rematch banner counts all seats (%s)" % remote.get_banner())
	_check(screen.rematch_button.visible and screen.rematch_button.disabled, "already voted")
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2", "s3"], {"result": {"winner_team": "A", "reason": "knockout"}, "rematch": {"s1": true}})})
	remote.update(0.016)
	_check(remote.get_outcome() == "win" and remote.get_banner() == "1/4 want a rematch", "others want rematch (%s)" % remote.get_banner())
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2"], {"result": {"winner_team": "draw", "reason": "time_limit"}, "draining": true})})
	remote.update(0.016)
	_check(remote.get_outcome() == "draw" and remote.get_banner() == Loc.t("banner.player_left"), "a player left -> banner")
	_check(_status_of(screen, "s3") == Loc.t("room.seat.left"), "left seat shown")
	_check(screen.draining_label.visible and screen.rematch_button.disabled, "draining: notice shown, rematch disabled")
	screen.queue_free()
	await process_frame


# A 2v2 guest on team B (s3): the server provides the side, team B is listed first, and the mirror
# knows the match.
func _test_2v2_guest_team_b() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	api.result = _ok({"room_id": "r4v", "mode": "2v2", "seat": "s3", "side": "b2", "team": "B", "session_token": "t-s3",
		"resume_ticket": TICKET, "ws_url": "ws://localhost:8081"})
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	_check(remote.mode == "2v2" and remote.seat == "s3" and remote.viewer_side == "b2" and remote.team == "B", "guest s3 is b2 on team B")
	_welcome(remote, "s3", _room4("both_joined"))
	_check(remote.get_display_seat_ids() == ["s1", "s3", "s0", "s2"], "team B listed first for a team B player (%s)" % [remote.get_display_seat_ids()])
	_check(remote.relation_of("s1") == "teammate" and remote.relation_of("s0") == "rival" and remote.relation_of("s3") == "you", "relations from team B")
	_check(not remote.is_host_seat("s3") and remote.is_host_seat("s0"), "host flag")
	var info: Dictionary = remote.build_match_info()
	var sides: Array = []
	var teams: Array = []
	var rosters_ok := true
	for e in info.get("seats", []):
		sides.append(str(e["side"]))
		teams.append(str(e["team"]))
		rosters_ok = rosters_ok and (e["roster"] as Array).size() == 3
	_check(str(info.get("mode", "")) == "2v2" and sides == ["a1", "b1", "a2", "b2"] and teams == ["A", "B", "A", "B"] and rosters_ok, "mirror match info for 2v2 (%s)" % [info])
	_cur().push({"t": "room", "room": _room4("playing")})
	_cur().push({"t": "snapshot", "tick": 3, "state": {"tick": 3}})
	remote.update(0.016)
	var screen = BattleScreen.new()
	var view := MockView.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return view
	screen.hud_factory = func() -> Control: return hud
	root.add_child(screen)
	screen.setup(remote, null)
	_check(view.calls.has(["set_viewer_side", "b2"]) and hud.setups[0][1] == "b2", "battle view and HUD get viewer_side b2")
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2", "s3"], {"result": {"winner_team": "B", "reason": "forfeit"}})})
	remote.update(0.016)
	_check(remote.get_outcome() == "win", "team B win -> guest wins")
	# A 1v1 mirror needs no match
	var r1 := _make_remote(FakeApi.new(), FakeBridge.new())
	_check(r1.build_match_info().is_empty(), "1v1 mirror uses the default constructor")
	screen.queue_free()
	await process_frame


# --- Resume ticket failures

func _ticket_record(ticket: String = TICKET, room_id: String = "r7", expires: float = NOW + 600.0) -> Dictionary:
	return {"room_id": room_id, "resume_ticket": ticket, "ws_url": "ws://localhost:8081", "expires_at": expires}


func _test_resume_ticket_failures() -> void:
	for spec in [["ticket_invalid", true, true], ["room_not_found", true, true], ["server_draining", true, false], ["version_mismatch", false, false],
			["network_error", false, false], ["rate_limited", false, false]]:
		var code: String = spec[0]
		var api := FakeApi.new()
		var bridge := FakeBridge.new()
		bridge.path = "/"
		AppSettings.save_resume_ticket(bridge, _ticket_record())
		api.result = _err(code)
		var remote := _make_remote(api, bridge)
		remote.start_resume_ticket(AppSettings.load_resume_ticket(bridge, NOW))
		_check(api.calls == [["resume", TICKET, "r7"]], "resume request carries the ticket and room hint (%s)" % code)
		_check(remote.phase == "error" and remote.error_code == code and transports.is_empty(), "resume failure %s -> error page, no socket" % code)
		_check(AppSettings.peek_resume_ticket(bridge).is_empty() == bool(spec[1]), "ticket %s after %s" % ["cleared" if bool(spec[1]) else "kept", code])
		_check(remote.can_recreate() == bool(spec[2]), "recreate offered for %s: %s" % [code, spec[2]])
	# Error page: room ended, new room, back to the menu
	var api2 := FakeApi.new()
	var bridge2 := FakeBridge.new()
	AppSettings.save_resume_ticket(bridge2, _ticket_record())
	api2.result = _err("ticket_invalid", 401)
	var remote2 := _make_remote(api2, bridge2)
	var screen = RoomScreen.new()
	screen.setup(remote2, bridge2)
	root.add_child(screen)
	remote2.start_resume_ticket(_ticket_record())
	var info := AppErrors.describe("ticket_invalid")
	_check(screen.error_box.visible and screen.error_title_label.text == str(info["title"]) and screen.error_message_label.text == str(info["message"]), "ticket_invalid error page")
	_check(screen.recreate_button.visible and screen.recreate_button.text == Loc.t("room.recreate") and screen.menu_button.visible, "NEW ROOM and BACK TO MENU offered")
	var recreated: Array = []
	screen.recreate_requested.connect(func(m: String) -> void: recreated.append(m))
	screen.recreate_button.pressed.emit()
	_check(recreated.size() == 1, "NEW ROOM requested")
	screen.queue_free()
	# Another tab already exchanged the ticket: ticket_invalid must not delete the new one
	var race := RaceApi.new()
	var bridge3 := FakeBridge.new()
	race.bridge = bridge3
	AppSettings.save_resume_ticket(bridge3, _ticket_record())
	transports.clear()
	var remote3 = RemoteSession.new(race, _new_fake_socket(), bridge3, "http://localhost:8080", 3)
	remote3.clock_unix = func() -> float: return NOW
	remote3.start_resume_ticket(_ticket_record())
	_check(remote3.phase == "error" and str(AppSettings.peek_resume_ticket(bridge3).get("resume_ticket", "")) == "ab".repeat(32), "failed resume keeps the ticket another tab just rotated")
	await process_frame


# --- Server restart (room_not_found)

func _test_room_not_found_ends() -> void:
	# Resuming from sessionStorage and getting room_not_found ends without a reconnect
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	AppSettings.save_credentials(bridge, {"room_id": "r7", "seat": "s0", "session_token": "tok7", "ws_url": "ws://localhost:8081"})
	AppSettings.save_resume_ticket(bridge, _ticket_record())
	var remote := _make_remote(api, bridge)
	var screen = RoomScreen.new()
	screen.setup(remote, bridge)
	root.add_child(screen)
	remote.start_reconnect(AppSettings.load_credentials(bridge))
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "error", "code": "room_not_found", "message": "Room not found."})
	remote.update(0.016)
	remote.update(120.0)
	remote.update(120.0)
	_check(remote.phase == "error" and remote.error_code == "room_not_found" and transports.size() == 1, "room_not_found at hello -> error, no reconnect loop")
	_check(AppSettings.load_credentials(bridge).is_empty() and AppSettings.peek_resume_ticket(bridge).is_empty(), "session and ticket cleared")
	_check(screen.error_title_label.text == Loc.t("error.room_not_found.title") and screen.recreate_button.visible, "room ended page with NEW ROOM")
	screen.queue_free()
	# Server restart during a battle: reconnect, room_not_found, end
	var bridge2 := FakeBridge.new()
	var remote2 := _remote_in_battle(FakeApi.new(), bridge2)
	AppSettings.save_resume_ticket(bridge2, _ticket_record(TICKET, "r6"))
	_cur().close_code = 1001
	_cur().ready_state = 3
	remote2.update(0.016)
	_check(remote2.get_banner_key() == "banner.reconnecting", "server gone -> reconnecting banner")
	remote2.update(1.0)
	_check(transports.size() == 2, "one reconnect attempt")
	_cur().ready_state = 1
	remote2.update(0.016)
	_cur().push({"t": "error", "code": "room_not_found", "message": "Room not found."})
	remote2.update(0.016)
	for i in 5:
		remote2.update(60.0)
	_check(remote2.phase == "error" and remote2.error_code == "room_not_found" and transports.size() == 2, "restart mid-match ends without endless reconnecting")
	_check(AppSettings.peek_resume_ticket(bridge2).is_empty(), "ticket of the vanished room cleared")
	# An unacknowledged play while offline does not count as a success
	var remote3 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	remote3.play_card("opponent_c1", {})
	_cur().ready_state = 3
	remote3.update(0.016)
	remote3.update(2.0)
	_check(_rejects(remote3.drain_events()) == [["opponent_c1", "timeout"]], "unacked play while disconnected is reported as not played")
	await process_frame


# --- Deployment drain

func _test_draining() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = _err("server_draining", 503)
	var remote := _make_remote(api, bridge)
	var screen = RoomScreen.new()
	screen.setup(remote, bridge)
	root.add_child(screen)
	remote.start_create("2v2")
	_check(remote.error_code == "server_draining" and screen.error_title_label.text == "Server Updating Soon", "draining create -> update notice")
	_check(screen.error_message_label.text == Loc.t("error.server_draining") and not screen.recreate_button.visible, "draining page asks to try later, no NEW ROOM")
	screen.queue_free()
	# Draining in the lobby: room_closed with reason server_update
	api.result = _ok({"room_id": "r8", "mode": "1v1", "seat": "s0", "side": "player", "team": "A", "session_token": "t8",
		"resume_ticket": TICKET, "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://localhost:8081"}, 201)
	var remote2 := _make_remote(api, bridge)
	var screen2 = RoomScreen.new()
	screen2.setup(remote2, bridge)
	root.add_child(screen2)
	remote2.start_create("1v1")
	_welcome(remote2, "s0", _room("waiting_for_guest", {"room_id": "r8", "draining": true}))
	_check(screen2.draining_label.visible and not screen2.invite_panel.visible, "draining lobby: notice shown, invite hidden")
	_cur().push({"t": "error", "code": "room_closed", "reason": "server_update", "message": "Room is closed."})
	remote2.update(0.016)
	_check(remote2.error_code == "server_update" and screen2.error_title_label.text == Loc.t("error.server_update.title"), "room closed for update -> update notice (%s)" % remote2.error_code)
	_check(AppSettings.peek_resume_ticket(bridge).is_empty() and AppSettings.load_credentials(bridge).is_empty(), "closed-for-update room clears ticket and session")
	screen2.queue_free()
	# RoomState closed + close_reason server_update
	var remote3 := _make_remote(api, bridge)
	remote3.start_create("1v1")
	_welcome(remote3, "s0", _room("waiting_for_guest", {"room_id": "r8"}))
	_cur().push({"t": "room", "room": _room("closed", {"room_id": "r8", "close_reason": "server_update"})})
	remote3.update(0.016)
	_check(remote3.error_code == "server_update", "closed room state with reason server_update")
	# Joining a room closed for an update
	var api4 := FakeApi.new()
	api4.result = {"ok": false, "status": 410, "error": "room_closed", "message": "", "data": {"error": "room_closed", "reason": "server_update"}}
	var remote4 := _make_remote(api4, FakeBridge.new())
	remote4.start_join(TOKEN)
	_check(remote4.error_code == "server_update", "join a room closed for update -> update notice")
	await process_frame


# --- Tickets never leak

func _test_ticket_privacy() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var save_text := JSON.stringify({"format": "creature-arena-save", "schema_version": 1, "unlocked": ["pikachu"]})
	bridge.local[SOLO_SAVE_KEY] = save_text
	bridge.local["creature_arena.settings"] = "{\"language\":\"en\"}"
	api.result = _ok({"room_id": "r9", "mode": "2v2", "seat": "s0", "side": "a1", "team": "A", "session_token": "t9",
		"resume_ticket": TICKET, "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://localhost:8081"}, 201)
	var remote := _make_remote(api, bridge)
	remote.start_create("2v2")
	_welcome(remote, "s0", _room4("waiting_for_guest", ["s0"]))
	var sent_all: Array = []
	sent_all.append_array(_cur().sent)
	# A reopened tab exchanges the ticket for a new session and ticket
	var bridge_b := FakeBridge.new()
	bridge_b.path = "/"
	bridge_b.local = bridge.local
	var api_b := FakeApi.new()
	api_b.result = _ok({"room_id": "r9", "mode": "2v2", "seat": "s0", "side": "a1", "team": "A", "session_token": "t9-new",
		"resume_ticket": TICKET2, "ws_url": "ws://localhost:8081"})
	var remote_b := _make_remote(api_b, bridge_b)
	remote_b.start_resume_ticket(AppSettings.load_resume_ticket(bridge_b, NOW))
	_welcome(remote_b, "s0", _room4("waiting_for_guest", ["s0"]))
	sent_all.append_array(_cur().sent)
	_check(str(AppSettings.peek_resume_ticket(bridge_b).get("resume_ticket", "")) == TICKET2 and not str(bridge.local.get(AppSettings.RESUME_KEY, "")).contains(TICKET), "ticket rotated, old one gone")
	for t in [TICKET, TICKET2]:
		var leaks: Array = []
		for k in bridge.local:
			if k != AppSettings.RESUME_KEY and str(bridge.local[k]).contains(t):
				leaks.append(k)
		for st in [bridge.storage, bridge_b.storage]:
			for k in st:
				if str(st[k]).contains(t):
					leaks.append("session:" + str(k))
		for p in bridge.replaced + bridge_b.replaced:
			if str(p).contains(t):
				leaks.append("url:" + str(p))
		if remote.get_invite_url().contains(t):
			leaks.append("invite")
		for text in sent_all:
			if str(text).contains(t):
				leaks.append("ws")
		for line in logger.lines:
			if line.contains(t):
				leaks.append("log")
		_check(leaks.is_empty(), "resume ticket only in creature_arena.resume (%s)" % [leaks])
	_check(str(bridge.local[SOLO_SAVE_KEY]) == save_text, "solo save untouched by room flows")
	_check(str(AppSettings.load_credentials(bridge_b).get("session_token", "")) == "t9-new", "resume stores the new session token")
	# While online the local expiry moves on, as the server keeps the ticket valid
	var clock := [NOW]
	remote_b.clock_unix = func() -> float: return float(clock[0])
	clock[0] = NOW + 1200.0
	for i in 3:
		_cur().push({"t": "pong", "ts": 0})
		remote_b.update(20.0)
	_check(not AppSettings.load_resume_ticket(bridge_b, NOW + 1500.0).is_empty(), "ticket expiry slides while online")
	# Leaving deletes the ticket at once
	remote_b.leave()
	_check(AppSettings.peek_resume_ticket(bridge_b).is_empty() and str(bridge.local[SOLO_SAVE_KEY]) == save_text, "leave deletes the ticket only")


# --- Startup routing

func _make_app(bridge: FakeBridge, api) -> Control:
	transports.clear()
	var app = AppMain.new()
	app.bridge = bridge
	app.api = api
	app.clock_unix = func() -> float: return NOW
	app.socket_factory = _new_fake_socket
	# Use a stand-in for the progress service, which startup claims and joining would otherwise load
	app.progress = StubProgress.new()
	root.add_child(app)
	return app


func _test_startup_routing() -> void:
	var resume_ok := _ok({"room_id": "r7", "mode": "2v2", "seat": "s2", "side": "a2", "team": "A", "session_token": "fresh-session",
		"resume_ticket": TICKET2, "ws_url": "wss://arena.test/ws"})
	# 1. /join/<token> beats sessionStorage and the resume ticket
	var b1 := FakeBridge.new()
	AppSettings.save_credentials(b1, {"room_id": "r6", "seat": "s1", "session_token": "old", "ws_url": "ws://h"})
	AppSettings.save_resume_ticket(b1, _ticket_record())
	var api1 := FakeApi.new()
	api1.result = _ok({"room_id": "r10", "mode": "1v1", "seat": "s1", "side": "opponent", "team": "B", "session_token": "joined", "resume_ticket": TICKET2, "ws_url": "ws://h"})
	var app1 := _make_app(b1, api1)
	await process_frame
	_check(api1.calls == [["join", TOKEN]] and str(app1.session.busy_key) == "room.busy.joining", "route 1: invite path joins first")
	_check(str(AppSettings.peek_resume_ticket(b1).get("room_id", "")) == "r10", "joining replaces the ticket with the new room's")
	app1.queue_free()
	await process_frame
	# 2. A sessionStorage session beats the resume ticket
	var b2 := FakeBridge.new()
	b2.path = "/"
	AppSettings.save_credentials(b2, {"room_id": "r6", "seat": "s1", "session_token": "tab-session", "ws_url": "ws://h"})
	AppSettings.save_resume_ticket(b2, _ticket_record())
	var api2 := FakeApi.new()
	var app2 := _make_app(b2, api2)
	await process_frame
	_cur().ready_state = 1
	app2._process(0.016)
	var hello: Dictionary = Serde.from_json(_cur().sent[0])
	_check(api2.calls.is_empty() and str(app2.session.busy_key) == "room.busy.reconnecting" and str(hello.get("session_token", "")) == "tab-session", "route 2: session storage reconnects without HTTP")
	_check(str(AppSettings.peek_resume_ticket(b2).get("resume_ticket", "")) == TICKET, "reconnect leaves the ticket alone")
	app2.queue_free()
	await process_frame
	# 3. An unexpired ticket gives a new session and ticket, and the old ticket becomes invalid
	var b3 := FakeBridge.new()
	b3.path = "/"
	AppSettings.save_resume_ticket(b3, _ticket_record())
	var api3 := FakeApi.new()
	api3.result = resume_ok
	var app3 := _make_app(b3, api3)
	await process_frame
	# Not automatically: only "back to room" calls /resume, so a new tab cannot push out one that is
	# playing
	_check(api3.calls.is_empty() and app3.get_node_or_null("MenuScreen") != null, "route 3: unexpired ticket shows menu without auto resume")
	var menu3 = app3.get_node_or_null("MenuScreen")
	_check(menu3 != null and menu3.resume_button.visible, "route 3: menu offers Back to Your Room")
	app3.resume_room_from_ticket()
	await process_frame
	_check(api3.calls == [["resume", TICKET, "r7"]] and str(app3.session.busy_key) == "room.busy.resuming", "route 3: resume after player confirms")
	var creds := AppSettings.load_credentials(b3)
	_check(str(creds.get("session_token", "")) == "fresh-session" and str(creds.get("seat", "")) == "s2", "new session stored for refreshes")
	_check(str(AppSettings.peek_resume_ticket(b3).get("resume_ticket", "")) == TICKET2, "ticket rotated")
	_check(app3.session.viewer_side == "a2" and app3.session.mode == "2v2", "seat side / mode from the resume response")
	_cur().ready_state = 1
	app3._process(0.016)
	var hello3: Dictionary = Serde.from_json(_cur().sent[0])
	_check(_cur().url == "wss://arena.test/ws" and str(hello3.get("session_token", "")) == "fresh-session" and str(hello3.get("room_id", "")) == "r7", "socket uses the new session")
	app3.queue_free()
	await process_frame
	# 4. An expired ticket is deleted and the menu opens
	var b4 := FakeBridge.new()
	b4.path = "/"
	AppSettings.save_resume_ticket(b4, _ticket_record(TICKET, "r7", NOW - 1.0))
	var api4 := FakeApi.new()
	var app4 := _make_app(b4, api4)
	await process_frame
	_check(api4.calls.is_empty() and app4.session == null and app4.screen != null and app4.screen.get_script() == MenuScreen, "route 4: expired ticket ignored -> menu")
	_check(b4.local_get(AppSettings.RESUME_KEY) == "", "expired ticket deleted")
	# Menu, friend battle, mode choice, 1v1 room
	api4.result = _err("network_error")
	app4.screen.friend_button.pressed.emit()
	await process_frame
	_check(app4.screen.get_script() == RoomScreen and app4.screen.mode_box.visible, "friend entry opens the mode select page")
	app4.screen.mode_buttons["1v1"].pressed.emit()
	await process_frame
	_check(api4.calls == [["create", "1v1"]], "mode select -> create 1v1")
	app4.queue_free()
	await process_frame
	# 5. A failed resume (server restart) shows the room ended page, then new room, then mode choice
	var b5 := FakeBridge.new()
	b5.path = "/"
	AppSettings.save_resume_ticket(b5, _ticket_record())
	var api5 := FakeApi.new()
	api5.result = _err("room_not_found", 404)
	var app5 := _make_app(b5, api5)
	await process_frame
	app5.resume_room_from_ticket()  # the player presses "back to room"
	await process_frame
	var room_screen = app5.screen
	_check(room_screen.get_script() == RoomScreen and room_screen.error_box.visible and room_screen.recreate_button.visible, "resume room_not_found -> room ended page")
	_check(b5.local_get(AppSettings.RESUME_KEY) == "", "dead ticket deleted")
	room_screen.recreate_button.pressed.emit()
	await process_frame
	_check(app5.session == null and app5.screen.get_script() == RoomScreen and app5.screen.mode_box.visible, "NEW ROOM -> mode select")
	app5.screen.mode_back_button.pressed.emit()
	await process_frame
	_check(app5.screen.get_script() == MenuScreen, "mode select back -> menu")
	app5.queue_free()
	await process_frame
	# 6. Nothing stored: the menu
	var b6 := FakeBridge.new()
	b6.path = "/"
	var api6 := FakeApi.new()
	var app6 := _make_app(b6, api6)
	await process_frame
	_check(api6.calls.is_empty() and app6.screen.get_script() == MenuScreen and transports.is_empty(), "route 5: nothing stored -> menu")
	app6.queue_free()
	await process_frame


# --- Solo entry

class StubProgress extends RefCounted:
	var loaded := 0
	var settings_written: Array = []
	var begin_calls: Array = []
	var abandons := 0
	var fail_code := ""

	func update_settings(d: Dictionary) -> void:
		settings_written.append(d.duplicate())

	func load_progress() -> Dictionary:
		loaded += 1
		return {"ok": true, "notices": []}

	# Same shape as progress_service.begin_pve (docs/v6_contract.md, section 5).
	func begin_pve(d: String) -> Dictionary:
		begin_calls.append(d)
		if fail_code != "":
			return {"ok": false, "error": fail_code}
		return {"ok": true, "error": "", "run_id": "run-%d" % begin_calls.size(), "battle_id": "run-%d" % begin_calls.size(), "difficulty": d,
			"seed": 42, "encounter": {"template_id": "forest_swarm", "npc_name_key": "progress.npc.bug_catcher", "terrain": "grass",
			"solo": {"team": ["caterpie", "weedle", "paras"], "profile": "default", "tactics_enabled": true, "seat_bonus": {}}},
			"player_team": ["bulbasaur", "charmander", "squirtle"], "resumed": false}

	func abandon_pve() -> Dictionary:
		abandons += 1
		return {"ok": true, "error": ""}


const FAKE_PREVIEW_PATH := "user://test_fake_pve_preview.gd"
# A second path, because a cached script is not reloaded after rewriting it
const FAKE_READY_HUB_PATH := "user://test_fake_solo_hub_ready.gd"


# with_signals adds start_pve, start_practice and back_requested; with_ready adds
# battle_ready(begin_result) of a hub with its own preview.
func _write_fake_hub(with_signals: bool, path: String = FAKE_HUB_PATH, with_ready: bool = false) -> void:
	var src := "extends Control\n"
	if with_signals:
		src += "signal start_pve(difficulty: String)\nsignal start_practice(team: Array)\nsignal back_requested()\nsignal settings_imported(settings: Dictionary)\n"
		src += "var setup_args: Array = []\nvar errors: Array = []\nfunc setup(p, b = null, _i = null) -> void:\n\tsetup_args = [p, b]\n"
		src += "func show_pve_error(code: String) -> void:\n\terrors.append(code)\n"
	if with_ready:
		src += "signal battle_ready(begin_result: Dictionary)\n"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(src)
	f.close()


# Preview page stand-in with the interface of pve_preview_screen.gd.
func _write_fake_preview() -> void:
	var src := "extends Control\nsignal fight_requested(begin_result: Dictionary)\nsignal back_requested()\nsignal ui_sound(ui_id: String)\n"
	src += "var setup_args: Array = []\nfunc setup(p_progress, p_icons, p_begin: Dictionary) -> void:\n\tsetup_args = [p_progress, p_icons, p_begin]\n"
	var f := FileAccess.open(FAKE_PREVIEW_PATH, FileAccess.WRITE)
	f.store_string(src)
	f.close()


func _test_solo_hub_entry() -> void:
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var app := _make_app(bridge, FakeApi.new())
	await process_frame
	_write_fake_hub(true)
	_write_fake_preview()
	var stub := StubProgress.new()
	app.progress = stub
	app.solo_hub_path = FAKE_HUB_PATH
	app.pve_preview_path = FAKE_PREVIEW_PATH
	var factory_calls: Array = []
	app.pve_session_factory = func(begin: Dictionary):
		factory_calls.append(begin.duplicate(true))
		var cfg = BattleConfig.load_default()
		var s = SoloSession.new(cfg)
		s.setup_practice(cfg.section("teams").get("player", []))
		return s
	app.screen.solo_button.pressed.emit()
	await process_frame
	_check(app.screen != null and str(app.screen.name) == "SoloHubScreen" and app.session == null, "solo entry opens the solo hub")
	_check(app.screen.setup_args.size() == 2 and app.screen.setup_args[0] == stub and app.screen.setup_args[1] == bridge, "hub.setup(progress, bridge)")
	# An imported save has another device's settings: the local ones stay and replace those in the
	# save
	var before: Dictionary = app.settings.to_dict()
	var lang_before := Loc.get_locale()
	var written_before: int = stub.settings_written.size()
	app.screen.emit_signal("settings_imported", {"language": "zh_CN" if lang_before == "en" else "en", "muted": not bool(before["muted"]), "sfx_volume": 0.05})
	_check(app.settings.to_dict() == before and Loc.get_locale() == lang_before and app.sfx.muted == bool(before["muted"]), "imported save does not override this device's settings (%s)" % [app.settings.to_dict()])
	_check(stub.settings_written.size() == written_before + 1 and stub.settings_written[-1] == before, "save's settings rewritten with this device's values")
	app.screen.emit_signal("back_requested")
	await process_frame
	_check(app.screen.get_script() == MenuScreen, "hub back -> menu")
	_check(app.screen.find_child("RandomBattle", true, false) == null, "retired random battle has no menu entry")
	# Free practice uses the chosen team and returns to the hub
	app.show_solo_hub()
	app.screen.emit_signal("start_practice", ["bulbasaur", "pikachu", "squirtle"])
	await process_frame
	_check(app.session != null and not app.session.is_remote() and app.screen.get_script() == BattleScreen, "start_practice -> local battle")
	_check(app.screen.sprites != app.sprites, "battle owns a disposable sprite atlas cache")
	if app.session != null and app.session.config != null:
		_check(app.session.config.section("teams").get("player", []) == ["bulbasaur", "pikachu", "squirtle"], "practice uses the chosen team")
		app.session.leave()
		await process_frame
		_check(str(app.screen.name) == "SoloHubScreen", "practice end -> back to the hub")
	# Random challenge: start_pve, begin_pve, then a preview whose setup is called by parameter name
	app.show_solo_hub()
	app.screen.emit_signal("start_pve", "normal")
	await process_frame
	_check(stub.begin_calls == ["normal"], "start_pve -> progress.begin_pve(difficulty) (%s)" % [stub.begin_calls])
	_check(str(app.screen.name) == "PvePreviewScreen" and app.session == null and factory_calls.is_empty(), "begin_pve ok -> opponent preview, no battle yet")
	var args: Array = app.screen.setup_args
	_check(args.size() == 3 and args[0] == stub and args[1] == null and str((args[2] as Dictionary).get("run_id", "")) == "run-1", "preview.setup(progress, null icons, begin_result) (%s)" % [args])
	# Back returns to the hub and keeps active_run
	app.screen.emit_signal("back_requested")
	await process_frame
	_check(str(app.screen.name) == "SoloHubScreen" and stub.abandons == 0 and app.session == null, "preview back -> hub, run not abandoned")
	# Fight: SoloSession is built from begin_result, then returns to the hub
	app.screen.emit_signal("start_pve", "hard")
	await process_frame
	var begin2: Dictionary = (app.screen.setup_args[2] as Dictionary).duplicate(true)
	app.screen.emit_signal("fight_requested", begin2)
	await process_frame
	_check(factory_calls.size() == 1 and str(factory_calls[0].get("run_id", "")) == "run-2" and str(factory_calls[0].get("difficulty", "")) == "hard", "fight -> session built from begin_result (%s)" % [factory_calls])
	_check(app.session != null and not app.session.is_remote() and app.screen.get_script() == BattleScreen, "fight -> local battle screen")
	if app.session != null:
		app.session.leave()
		await process_frame
	_check(str(app.screen.name) == "SoloHubScreen", "pve battle end -> back to the hub")
	# When begin_pve fails there is no battle; the hub stays and explains why
	stub.fail_code = "other_tab_active"
	app.screen.emit_signal("start_pve", "easy")
	await process_frame
	_check(str(app.screen.name) == "SoloHubScreen" and app.session == null and app.screen.errors == ["other_tab_active"], "begin_pve failure -> stay on hub with the reason (%s)" % [app.screen.errors])
	stub.fail_code = ""
	# When the session cannot be built, the hub explains it instead of starting a practice
	app.pve_session_factory = func(_b: Dictionary): return null
	app.screen.emit_signal("start_pve", "easy")
	await process_frame
	app.screen.emit_signal("fight_requested", (app.screen.setup_args[2] as Dictionary).duplicate(true))
	await process_frame
	_check(str(app.screen.name) == "SoloHubScreen" and app.session == null and app.screen.errors.has("session_unavailable"), "no pve session -> hub, not a silent practice")
	# Without a preview page the battle starts directly
	app.pve_preview_path = "res://scripts/app/__missing_preview__.gd"
	var direct: Array = []
	app.pve_session_factory = func(begin: Dictionary):
		direct.append(str(begin.get("difficulty", "")))
		var s = SoloSession.new(BattleConfig.load_default())
		s.setup_practice([])
		return s
	app.screen.emit_signal("start_pve", "easy")
	await process_frame
	_check(direct == ["easy"] and app.screen.get_script() == BattleScreen, "missing preview script -> battle starts directly")
	app.show_menu()
	await process_frame
	# A hub with its own preview (battle_ready) starts directly, without one from app_main
	_write_fake_hub(true, FAKE_READY_HUB_PATH, true)
	app.solo_hub_path = FAKE_READY_HUB_PATH
	app.pve_preview_path = FAKE_PREVIEW_PATH
	direct.clear()
	app.show_solo_hub()
	await process_frame
	_check(app.screen.get_signal_connection_list("battle_ready").size() == 1 and app.screen.get_signal_connection_list("start_pve").size() == 1, "hub battle_ready and start_pve both wired")
	app.screen.emit_signal("battle_ready", stub.begin_pve("normal"))
	await process_frame
	_check(direct == ["normal"] and app.screen.get_script() == BattleScreen, "hub battle_ready(begin_result) -> battle")
	# A missing or unsuitable hub starts a practice
	app.solo_hub_path = "res://scripts/app/__missing_hub__.gd"
	app.show_solo_hub()
	await process_frame
	_check(app.session != null and app.screen.get_script() == BattleScreen, "missing hub -> immediate practice")
	_write_fake_hub(false, FAKE_BAD_HUB_PATH)
	app.solo_hub_path = FAKE_BAD_HUB_PATH
	app.show_menu()
	app.show_solo_hub()
	await process_frame
	_check(app.session != null and app.screen.get_script() == BattleScreen, "hub without the agreed signals -> immediate practice")
	app.show_menu()
	app.queue_free()
	await process_frame
	for path in [FAKE_HUB_PATH, FAKE_BAD_HUB_PATH, FAKE_PREVIEW_PATH, FAKE_READY_HUB_PATH]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- Lifecycle and recovery regressions

func _types(evs: Array) -> Array:
	var out: Array = []
	for e in evs:
		out.append(str((e as Dictionary).get("type", "")))
	return out


func _ended_events(evs: Array) -> Array:
	return evs.filter(func(e) -> bool: return str((e as Dictionary).get("type", "")) == "battle_ended")


# Puts a 2v2 host into a battle on a mock mirror.
func _remote_2v2_in_battle(bridge: FakeBridge) -> RefCounted:
	bridge.path = "/"
	AppSettings.save_credentials(bridge, {"room_id": "r4v", "seat": "s0", "session_token": "t4v", "ws_url": "ws://localhost:8081"})
	var remote := _make_remote(FakeApi.new(), bridge)
	remote.start_reconnect(AppSettings.load_credentials(bridge))
	_welcome(remote, "s0", _room4("playing"))
	_cur().push({"t": "snapshot", "tick": 30, "state": {"tick": 30, "elapsed": 1.0}})
	remote.update(0.016)
	remote.drain_events()
	return remote


# A forfeit has no battle_ended and its snapshot is not over, so room.result creates the event and
# the HUD shows the result.
func _test_forfeit_result_overlay() -> void:
	var remote := _remote_2v2_in_battle(FakeBridge.new())
	var screen = BattleScreen.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return MockView.new()
	screen.hud_factory = func() -> Control: return hud
	root.add_child(screen)
	screen.setup(remote, null)
	var left := _room4("finished", ["s0", "s2", "s3"], {"result": {"winner_team": "B", "reason": "forfeit"}})
	_cur().push({"t": "room", "room": left})
	_cur().push({"t": "snapshot", "tick": 31, "state": {"tick": 31, "elapsed": 1.1, "is_over": false}})
	remote.update(0.016)
	await process_frame
	var ended := _ended_events(hud.events)
	_check(ended.size() == 1 and str(ended[0]["winner_team"]) == "B" and str(ended[0]["winner"]) == "B" and str(ended[0]["reason"]) == "forfeit", "forfeit (player left) -> synthesized battle_ended reaches the HUD (%s)" % [ended])
	var mirror: MockSim = remote.sim
	_check(mirror.is_over and mirror.winner_team == "B" and mirror.end_reason == "forfeit", "mirror marked over so a re-bind still shows the result")
	# A later battle_ended or room update does not repeat it
	_cur().push({"t": "events", "tick": 32, "events": [{"type": "battle_ended", "winner": "B", "winner_team": "B", "reason": "forfeit"}]})
	_cur().push({"t": "room", "room": left})
	remote.update(0.016)
	await process_frame
	_check(_ended_events(hud.events).size() == 1, "result shown once")
	# A forfeit in the rematch creates it again
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 1, "state": {"tick": 1}})
	_cur().push({"t": "room", "room": _room4("playing")})
	remote.update(0.016)
	await process_frame
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2", "s3"], {"result": {"winner_team": "A", "reason": "forfeit"}})})
	remote.update(0.016)
	await process_frame
	_check(_ended_events(hud.events).size() == 2 and str(_ended_events(hud.events)[-1]["winner_team"]) == "A", "next match's forfeit shown again")
	screen.queue_free()
	await process_frame
	# In 1v1 the winner is the winning seat's side
	var r1 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "A", "reason": "forfeit"}})})
	remote_update_all(r1)
	var e1 := _ended_events(r1.drain_events())
	_check(e1.size() == 1 and str(e1[0]["winner"]) == "player" and str(e1[0]["winner_team"]) == "A", "1v1 forfeit -> winner player (%s)" % [e1])
	# A normal knockout forwards the server's event and creates no second one
	var r2 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "events", "tick": 40, "events": [{"type": "battle_ended", "winner": "opponent", "winner_team": "B", "reason": "knockout"}]})
	_cur().push({"t": "snapshot", "tick": 41, "state": {"tick": 41, "is_over": true, "winner": "opponent", "end_reason": "knockout"}})
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "B", "reason": "knockout"}})})
	remote_update_all(r2)
	var e2 := _ended_events(r2.drain_events())
	_check(e2.size() == 1 and not e2[0].has("synthetic"), "knockout: only the server's battle_ended")
	# Reloading into a finished room shows the result, rematch and leave in the lobby
	var bridge3 := FakeBridge.new()
	bridge3.path = "/"
	var r3 := _make_remote(FakeApi.new(), bridge3)
	var rs = RoomScreen.new()
	rs.setup(r3, bridge3)
	root.add_child(rs)
	r3.start_reconnect({"room_id": "r1", "seat": "s1", "session_token": "tk", "ws_url": "ws://h"})
	_welcome(r3, "s1", _room("finished", {"result": {"winner_team": "A", "reason": "forfeit"}}))
	_check(rs.lobby_box.visible and rs.status_label.text == Loc.t("room.state.finished") and rs.sub_label.text.contains(Loc.t("result.lose")) and rs.rematch_button.visible and rs.leave_button.visible, "refresh into a finished room shows the result with rematch / leave")
	# A snapshot of a finished room that is not over opens the battle with a created result
	_cur().push({"t": "snapshot", "tick": 50, "state": {"tick": 50, "is_over": false}})
	r3.update(0.016)
	var e3 := _ended_events(r3.drain_events())
	_check(r3.phase == "battle" and e3.size() == 1 and str(e3[0]["winner"]) == "player", "finished room + snapshot -> result overlay event")
	rs.queue_free()
	await process_frame


func remote_update_all(r: RefCounted) -> void:
	r.update(0.016)


# The match ended while offline and its event was dropped before the snapshot, so the snapshot
# creates battle_ended.
func _test_resync_after_match_ended() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().ready_state = 3
	remote.update(0.016)
	remote.update(1.0)
	_welcome(remote, "s1", _room("playing"))
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "events", "tick": 99, "events": [{"type": "battle_ended", "winner": "opponent", "reason": "knockout"}]})
	_cur().push({"t": "snapshot", "tick": 100, "state": {"tick": 100, "elapsed": 9.0, "is_over": true, "winner": "opponent", "end_reason": "knockout", "winner_team": "B"}})
	remote.update(0.016)
	var e := _ended_events(remote.drain_events())
	_check(e.size() == 1 and str(e[0]["winner"]) == "opponent" and str(e[0]["reason"]) == "knockout" and str(e[0]["winner_team"]) == "B", "resync into an ended match -> battle_ended (%s)" % [e])
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "B", "reason": "knockout"}})})
	remote.update(0.016)
	_check(_ended_events(remote.drain_events()).is_empty(), "no duplicate after the room update")
	# Room finished by forfeit and the snapshot not over: use the room's result
	var r2 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().ready_state = 3
	r2.update(0.016)
	r2.update(1.0)
	_welcome(r2, "s1", _room("finished", {"result": {"winner_team": "B", "reason": "forfeit"}}))
	var e2 := _ended_events(r2.drain_events())
	_check(e2.size() == 1 and str(e2[0]["winner"]) == "opponent" and str(e2[0]["reason"]) == "forfeit", "reconnect into a finished room -> result shown (%s)" % [e2])
	# Without a reconnect a change of is_over creates nothing, because the server's event will
	# arrive
	var r3 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "snapshot", "tick": 60, "state": {"tick": 60, "is_over": true, "winner": "player"}})
	r3.update(0.016)
	_check(_ended_events(r3.drain_events()).is_empty(), "live snapshot ending waits for the server event")
	await process_frame


# After a reload in the same tab the host gets the invite path back from the ticket record.
func _test_host_refresh_keeps_invite() -> void:
	var bridge := FakeBridge.new()
	bridge.path = "/"
	AppSettings.save_credentials(bridge, {"room_id": "r4v", "seat": "s0", "session_token": "t4v", "ws_url": "ws://h"})
	AppSettings.save_resume_ticket(bridge, {"room_id": "r4v", "seat": "s0", "resume_ticket": TICKET, "ws_url": "ws://h", "expires_at": NOW + 600.0, "invite_path": "/join/" + TOKEN})
	var remote := _make_remote(FakeApi.new(), bridge)
	remote.start_reconnect(AppSettings.load_credentials(bridge))
	_check(remote.get_invite_url() == "https://arena.test/join/" + TOKEN, "host refresh restores the invite link (%s)" % remote.get_invite_url())
	# Another room's record is not used
	var bridge2 := FakeBridge.new()
	AppSettings.save_credentials(bridge2, {"room_id": "r4v", "seat": "s0", "session_token": "t4v", "ws_url": "ws://h"})
	AppSettings.save_resume_ticket(bridge2, {"room_id": "other", "resume_ticket": TICKET, "ws_url": "ws://h", "expires_at": NOW + 600.0, "invite_path": "/join/" + TOKEN})
	var remote2 := _make_remote(FakeApi.new(), bridge2)
	remote2.start_reconnect(AppSettings.load_credentials(bridge2))
	_check(remote2.get_invite_url() == "", "invite path of another room not used")


# Leaving keeps the ticket of another seat of the room in the same browser.
func _test_leave_keeps_other_seat_ticket() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = _ok({"room_id": "r4v", "mode": "2v2", "seat": "s1", "side": "b1", "team": "B", "session_token": "ts1", "resume_ticket": TICKET, "ws_url": "ws://h"})
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	# Another tab of this browser joined as s2 and stored its own ticket
	AppSettings.save_resume_ticket(bridge, {"room_id": "r4v", "resume_ticket": TICKET2, "ws_url": "ws://h", "expires_at": NOW + 600.0})
	remote.leave()
	_check(str(AppSettings.peek_resume_ticket(bridge).get("resume_ticket", "")) == TICKET2, "leaving keeps another seat's ticket")


# Malformed server messages cause no script error; _finish checks the logger.
func _test_malformed_server_messages() -> void:
	var remote := _remote_2v2_in_battle(FakeBridge.new())
	var bad_room := _room4("countdown", ["s0", "s1", "s2", "s3"], {"countdown_left": "soon", "paused": "yes", "grace_left": [1], "draining": {}})
	(bad_room["seats"] as Dictionary)["s1"]["joined"] = "maybe"
	(bad_room["seats"] as Dictionary)["s1"]["connected"] = [true]
	(bad_room["seats"] as Dictionary)["s2"]["is_host"] = "no"
	_cur().push({"t": "room", "room": bad_room})
	_cur().push({"t": "ack", "seq": "1", "ok": "true"})
	_cur().push({"t": "ack", "seq": {"x": 1}, "ok": [1]})
	_cur().push({"t": "paused", "seat": ["s1"], "grace_left": {"s": 1}})
	_cur().push({"t": "events", "tick": "x", "events": "nope"})
	_cur().push({"t": "snapshot", "tick": [], "state": "bad"})
	_cur().push({"t": "pong", "ts": {"a": 1}})
	remote.update(0.016)
	remote.get_banner()
	remote.count_ready()
	remote.is_host_seat("s2")
	_cur().push({"t": "room", "room": _room4("playing", ["s0", "s1", "s2", "s3"], {"result": "bad", "rematch": [1]})})
	remote.update(0.016)
	var t := _cur()
	t.ready_state = 3
	remote.update(0.016)
	remote.update(1.0)
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "welcome", "seat": "s0", "side": "a1", "last_seq": {"n": 3}, "room": {"state": "playing", "mode": "2v2", "seats": "x"}})
	remote.update(0.016)
	_check(remote.phase == "battle" and remote.is_online(), "session survives malformed messages")
	# A 2v2 pause without pause_seat does not use the 1v1 text about the opponent
	var r2 := _remote_2v2_in_battle(FakeBridge.new())
	_cur().push({"t": "room", "room": _room4("playing", ["s0", "s1", "s2", "s3"], {"paused": true, "pause_seat": "", "grace_left": 12.0})})
	r2.update(0.016)
	_check(r2.get_banner_key() == "banner.someone_disconnected_grace" and r2.get_banner() == "A player disconnected · 12s", "2v2 pause without seat -> generic banner (%s)" % r2.get_banner())


# A rematch that is refused or cannot be sent makes the HUD button usable again.
func _test_rematch_rejected_resets_hud() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	var screen = BattleScreen.new()
	var hud := MockHud.new()
	screen.view_factory = func() -> Node: return MockView.new()
	screen.hud_factory = func() -> Control: return hud
	root.add_child(screen)
	screen.setup(remote, null)
	var rejected: Array = []
	remote.rematch_rejected.connect(func(r: String) -> void: rejected.append(r))
	var base: int = hud.result_actions.size()
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "A", "reason": "knockout"}})})
	remote.update(0.016)
	hud.restart_requested.emit()
	var seq: int = int(_cur().sent_of_type("rematch")[-1]["seq"])
	_cur().push({"t": "ack", "seq": seq, "ok": false, "reason": "invalid_state"})
	remote.update(0.016)
	_check(rejected == ["invalid_state"] and hud.result_actions.size() == base + 1 and hud.result_actions[-1] == "duo", "rejected rematch -> HUD result actions reset (%s)" % [hud.result_actions])
	_cur().ready_state = 3
	remote.update(0.016)
	hud.restart_requested.emit()
	_check(rejected == ["invalid_state", "disconnected"] and hud.result_actions.size() == base + 2, "rematch while offline -> rejected at once")
	screen.queue_free()
	await process_frame


# Draining banner, texts when the host leaves, and version_mismatch keeps the ticket.
func _test_draining_and_host_left_texts() -> void:
	var remote := _remote_2v2_in_battle(FakeBridge.new())
	_cur().push({"t": "room", "room": _room4("playing", ["s0", "s1", "s2", "s3"], {"draining": true})})
	remote.update(0.016)
	_check(remote.get_banner_key() == "banner.server_update_soon", "draining during battle -> banner (%s)" % remote.get_banner())
	_cur().push({"t": "room", "room": _room4("finished", ["s0", "s1", "s2", "s3"], {"draining": true, "result": {"winner_team": "A", "reason": "knockout"}, "rematch": {"s1": true}})})
	remote.update(0.016)
	_check(remote.get_banner_key() == "banner.server_update_soon", "draining after the match -> no-rematch banner")
	Loc.set_locale("zh_CN")
	_check(remote.get_banner() == "服务器即将更新，本局结束后不能再来一局", "draining banner in Chinese")
	Loc.set_locale("en")
	# The host leaving has its own text in the lobby, over WebSocket and when joining
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = _ok({"room_id": "r1", "mode": "1v1", "seat": "s1", "side": "opponent", "team": "B", "session_token": "g", "resume_ticket": TICKET, "ws_url": "ws://h"})
	var r1 := _make_remote(api, bridge)
	r1.start_join(TOKEN)
	_welcome(r1, "s1", _room("both_joined"))
	_cur().push({"t": "room", "room": _room("closed", {"close_reason": "host_left"})})
	r1.update(0.016)
	_check(r1.error_code == "host_left" and r1.can_recreate() and AppErrors.describe("host_left")["title"] == "Host Left", "host left in lobby -> host_left page with NEW ROOM")
	_check(AppSettings.peek_resume_ticket(bridge).is_empty(), "host_left clears the ticket")
	var r2 := _make_remote(api, FakeBridge.new())
	r2.start_join(TOKEN)
	_welcome(r2, "s1", _room("both_joined"))
	_cur().push({"t": "error", "code": "room_closed", "reason": "host_left", "message": ""})
	r2.update(0.016)
	_check(r2.error_code == "host_left", "WS room_closed host_left -> host_left")
	var api3 := FakeApi.new()
	api3.result = {"ok": false, "status": 410, "error": "room_closed", "message": "", "data": {"error": "room_closed", "reason": "host_left"}}
	var r3 := _make_remote(api3, FakeBridge.new())
	r3.start_join(TOKEN)
	_check(r3.error_code == "host_left", "join a room the host left -> host_left")
	# version_mismatch over WebSocket keeps the ticket too, so a reload can return to the seat
	var b4 := FakeBridge.new()
	var r4 := _remote_in_battle(FakeApi.new(), b4)
	AppSettings.save_resume_ticket(b4, _ticket_record(TICKET, "r6"))
	_cur().push({"t": "error", "code": "version_mismatch", "message": ""})
	r4.update(0.016)
	_check(r4.error_code == "version_mismatch" and not AppSettings.peek_resume_ticket(b4).is_empty(), "version_mismatch keeps the ticket")
	# The server's resume_ticket_ttl sets the local expiry
	var api5 := FakeApi.new()
	var b5 := FakeBridge.new()
	api5.result = _ok({"room_id": "r5", "mode": "1v1", "seat": "s1", "side": "opponent", "team": "B", "session_token": "g5", "resume_ticket": TICKET, "resume_ticket_ttl": 60, "ws_url": "ws://h"})
	var r5 := _make_remote(api5, b5)
	r5.start_join(TOKEN)
	_check(int(AppSettings.peek_resume_ticket(b5).get("expires_at", 0)) == int(NOW + 60.0), "server resume_ticket_ttl honoured")


# --- Input and session edge cases

# Tickets of several seats in one browser are kept apart; only the host sees the invite panel.
func _test_tickets_per_seat() -> void:
	var bridge := FakeBridge.new()
	bridge.path = "/"
	# The host creates a 2v2 room and another tab joins as s1
	var api0 := FakeApi.new()
	api0.result = _ok({"room_id": "r4v", "mode": "2v2", "seat": "s0", "side": "a1", "team": "A", "session_token": "h", "resume_ticket": TICKET,
		"invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://h"}, 201)
	var host := _make_remote(api0, bridge)
	host.start_create("2v2")
	var api1 := FakeApi.new()
	api1.result = _ok({"room_id": "r4v", "mode": "2v2", "seat": "s1", "side": "b1", "team": "B", "session_token": "g", "resume_ticket": TICKET2, "ws_url": "ws://h"})
	var guest_bridge := FakeBridge.new()
	guest_bridge.local = bridge.local
	var guest := _make_remote(api1, guest_bridge)
	guest.start_join(TOKEN)
	var recs := AppSettings.list_resume_records(bridge)
	_check(recs.size() == 2 and str(AppSettings.peek_resume_ticket(bridge, "r4v", "s0").get("resume_ticket", "")) == TICKET and str(AppSettings.peek_resume_ticket(bridge, "r4v", "s1").get("resume_ticket", "")) == TICKET2, "one ticket record per seat")
	_check(AppSettings.peek_resume_ticket(bridge, "r4v", "s0").has("invite_path") and not AppSettings.peek_resume_ticket(bridge, "r4v", "s1").has("invite_path"), "invite path stored only with the host seat")
	# On reload the host gets its own ticket and invite path; the guest does not get the host's
	var hb := FakeBridge.new()
	hb.local = bridge.local
	var host_r := _make_remote(FakeApi.new(), hb)
	host_r.start_reconnect({"room_id": "r4v", "seat": "s0", "session_token": "h", "ws_url": "ws://h"})
	_check(host_r._ticket == TICKET and host_r.get_invite_url().ends_with("/join/" + TOKEN), "host refresh picks its own ticket and invite")
	var gb := FakeBridge.new()
	gb.local = bridge.local
	var guest_r := _make_remote(FakeApi.new(), gb)
	var screen = RoomScreen.new()
	screen.setup(guest_r, gb)
	root.add_child(screen)
	guest_r.start_reconnect({"room_id": "r4v", "seat": "s1", "session_token": "g", "ws_url": "ws://h"})
	_check(guest_r._ticket == TICKET2 and guest_r.get_invite_url() == "", "guest refresh picks its own ticket, no invite")
	# Even with an invite path a guest sees no invite panel
	guest_r.invite_path = "/join/" + TOKEN
	_welcome(guest_r, "s1", _room4("waiting_for_guest", ["s0", "s1"]))
	_check(not screen.invite_panel.visible, "invite panel hidden for non-host seats")
	screen.queue_free()
	# The host leaving deletes only its ticket
	host_r.leave()
	_check(AppSettings.peek_resume_ticket(bridge, "r4v", "s0").is_empty() and str(AppSettings.peek_resume_ticket(bridge, "r4v", "s1").get("resume_ticket", "")) == TICKET2, "host leave keeps the guest's ticket")
	# "Back to room" uses the latest record
	AppSettings.save_resume_ticket(bridge, {"room_id": "r9", "seat": "s1", "resume_ticket": "cd".repeat(32), "ws_url": "ws://h", "expires_at": NOW + 5000.0})
	_check(str(AppSettings.load_resume_ticket(bridge, NOW).get("room_id", "")) == "r9", "most recent ticket offered first")
	await process_frame


# A new match is recognised by match_seq or by a snapshot tick that went back.
func _test_new_match_detection() -> void:
	# Offline across two matches: the start looks like the same match, but the tick went back, so
	# the end marker is dropped
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "A", "reason": "forfeit"}})})
	remote.update(0.016)
	remote.drain_events()
	var old_sim = remote.sim
	_check((old_sim as MockSim).is_over, "forfeit marked the mirror over")
	_cur().ready_state = 3
	remote.update(0.016)
	remote.update(1.0)
	_welcome(remote, "s1", _room("playing"))
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 12, "state": {"tick": 12, "elapsed": 0.4}})
	remote.update(0.016)
	_check(remote.sim != old_sim and not (remote.sim as MockSim).is_over, "tick rewind -> new mirror, not marked over (X-2/X-3)")
	_check(_ended_events(remote.drain_events()).is_empty(), "no stale result for the new match")
	# In the same match the tick advances and the mirror is kept
	var r2 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	var keep = r2.sim
	_cur().ready_state = 3
	r2.update(0.016)
	r2.update(1.0)
	_welcome(r2, "s1", _room("playing"))
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 90, "state": {"tick": 90}})
	r2.update(0.016)
	_check(r2.sim == keep, "same match resync keeps the mirror")
	# match_seq decides when present, even if the tick did not go back
	var r3 := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "room", "room": _room("playing", {"match_seq": 1})})
	r3.update(0.016)
	var first = r3.sim
	_cur().ready_state = 3
	r3.update(0.016)
	r3.update(1.0)
	_welcome(r3, "s1", _room("playing", {"match_seq": 1}))
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30, "match_seq": 2})
	_cur().push({"t": "snapshot", "tick": 400, "state": {"tick": 400}})
	r3.update(0.016)
	_check(r3.sim != first, "match_seq change -> new mirror even without tick rewind")


# Malformed result fields never show "<null>" or "5.0".
func _test_malformed_result_texts() -> void:
	var bridge := FakeBridge.new()
	bridge.path = "/"
	var r := _make_remote(FakeApi.new(), bridge)
	var screen = RoomScreen.new()
	screen.setup(r, bridge)
	root.add_child(screen)
	r.start_reconnect({"room_id": "r1", "seat": "s0", "session_token": "tk", "ws_url": "ws://h"})
	for bad in [{"winner_team": "A", "reason": null}, {"winner_team": "A", "reason": 5.0}, {"winner_team": "A", "reason": "Knock Out!"}]:
		_welcome(r, "s0", _room("finished", {"result": bad}))
		_check(screen.sub_label.text == Loc.t("result.win"), "malformed reason -> plain result (%s)" % screen.sub_label.text)
	_welcome(r, "s0", _room("finished", {"result": {"winner_team": null, "reason": "forfeit"}}))
	_check(not screen.sub_label.text.contains("<null>") and not screen.sub_label.text.contains("null"), "null winner_team not shown (%s)" % screen.sub_label.text)
	screen.queue_free()
	var rb := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_team": "B", "reason": 7}})})
	rb.update(0.016)
	var e := _ended_events(rb.drain_events())
	_check(e.size() == 1 and str(e[0]["reason"]) == "" and str(e[0]["winner_team"]) == "B", "synthesized battle_ended drops a non-string reason (%s)" % [e])
	await process_frame


# The 2v2 end sound depends on the viewer's team: win and loss are left to the music, a draw plays a
# bell.
func _test_team_victory_sfx() -> void:
	for spec in [["s0", "A", ""], ["s1", "A", ""], ["s0", "draw", "battle_draw"]]:
		var bridge := FakeBridge.new()
		bridge.path = "/"
		var seat_id: String = spec[0]
		AppSettings.save_credentials(bridge, {"room_id": "r4v", "seat": seat_id, "session_token": "t", "ws_url": "ws://h"})
		var remote := _make_remote(FakeApi.new(), bridge)
		remote.start_reconnect(AppSettings.load_credentials(bridge))
		_welcome(remote, seat_id, _room4("playing"))
		_cur().push({"t": "snapshot", "tick": 30, "state": {"tick": 30, "elapsed": 1.0}})
		remote.update(0.016)
		remote.drain_events()
		var sfx = _new_sfx()
		var screen = BattleScreen.new()
		screen.view_factory = func() -> Node: return MockView.new()
		screen.hud_factory = func() -> Control: return MockHud.new()
		screen.sfx = sfx
		root.add_child(screen)
		screen.setup(remote, null)
		_cur().push({"t": "events", "tick": 31, "events": [{"type": "battle_ended", "winner": spec[1], "winner_team": spec[1], "reason": "knockout", "time": 1.0, "tick": 31}]})
		remote.update(0.016)
		screen._dispatch_events()
		var ids: Array = []
		for h in sfx.history:
			ids.append(str(h[0]))
		var want: String = str(spec[2])
		_check(ids.has("battle_draw") == (want == "battle_draw") and not ids.has("battle_win") and not ids.has("battle_end"), "%s on team %s, winner %s -> %s (%s)" % [seat_id, AppSettings.team_for_seat(seat_id, "2v2"), spec[1], want if want != "" else "result music only", ids])
		screen.queue_free()
		sfx.queue_free()
		await process_frame
