extends SceneTree

# The co-op adventure in the client (docs/v6_contract.md, section 7), with fake transport, API and
# progress service. Covers the mode entry and its protocol requirement, difficulty page, lobby,
# local lane, battle, results and repeated adventures. Rewards go through the progress service: the
# claim token is stored, settled, acknowledged and only then removed. It never appears in a URL,
# log, sessionStorage, resume ticket or WebSocket message.

const Serde := preload("res://scripts/net/serde.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const CoopLane := preload("res://scripts/battle/coop_lane.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const AppMain := preload("res://scripts/app/app_main.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")

const NOW := 1_800_000_000.0
# Room protocol; co-op itself needs at least COOP_MIN_PROTOCOL
const PROTO := 6
const INVITE := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const TICKET := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
const CLAIM := "c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1"
const CLAIM2 := "d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2"
const TEAM := ["bulbasaur", "charmander", "squirtle"]
const FRIEND_TEAM := ["pikachu", "eevee", "meowth"]
const ENCOUNTER := {"template_id": "forest_swarm", "npc_name_key": "progress.npc.bug_catcher", "terrain": "grass"}
const BOT1 := ["caterpie", "weedle", "paras"]
const BOT2 := ["pidgey", "rattata", "spearow"]


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var all: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		mutex.lock()
		all.append(message)
		if error:
			lines.append(message)
		mutex.unlock()


class FakeTransport extends RefCounted:
	var url := ""
	var ready_state := 0
	var sent: Array[String] = []
	var inbox: Array[String] = []

	func connect_to_url(u: String) -> int:
		url = u
		return OK

	func get_close_code() -> int:
		return -1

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


class FakeApi extends RefCounted:
	var calls: Array = []
	var result: Dictionary = {}
	var create_extra: Array = []
	var join_teams: Array = []
	var coop_results: Dictionary = {}  # claim_token -> response
	var ack_result: Dictionary = {"ok": true, "status": 200, "error": "", "message": "", "data": {"acked": true}}
	var acks: Array = []
	var fetches: Array = []

	func create_room(mode: String, cb: Callable, extra: Dictionary = {}) -> void:
		calls.append(["create", mode])
		create_extra.append(extra.duplicate(true))
		cb.call(result)

	func join_room(token: String, cb: Callable, team: Array = []) -> void:
		calls.append(["join", token])
		join_teams.append(team.duplicate())
		cb.call(result)

	func resume_room(ticket: String, room_id: String, cb: Callable) -> void:
		calls.append(["resume", ticket, room_id])
		cb.call(result)

	func leave_room(room_id: String, _token: String, _cb: Callable) -> void:
		calls.append(["leave", room_id])

	func coop_result(token: String, cb: Callable) -> void:
		fetches.append(token)
		cb.call(coop_results.get(token, {"ok": false, "status": 0, "error": "network_error", "message": "", "data": {}}))

	func coop_ack(token: String, cb: Callable) -> void:
		acks.append(token)
		cb.call(ack_result)


class FakeBridge extends RefCounted:
	signal copy_finished(ok: bool)
	signal share_finished(ok: bool)
	var storage: Dictionary = {}
	var local: Dictionary = {}
	var path := "/"
	var replaced: Array = []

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
		return false

	func copy_to_clipboard(_text: String) -> void:
		copy_finished.emit(true)

	func share_link(_title: String, _url: String) -> void:
		share_finished.emit(false)


# Progress service stand-in (docs/v6_contract.md, section 5): stores claims, and settle_coop rewards
# only a rewardable win of team A by knockout or time_limit at a valid difficulty.
class FakeProgress extends RefCounted:
	var team: Array = ["bulbasaur", "charmander", "squirtle"]
	var settle_calls: Array = []
	var settle_fail := 0
	var settled: Dictionary = {}
	var stashed: Array = []
	var dropped: Array = []
	var pending: Array = []
	var marks := 0
	var next_egg: Dictionary = {"egg_id": "egg-1", "tier": "rare", "duration_sec": 14400}
	var writer := true
	var polls := 0
	var online_team: Array = []
	var content = null  # the online team page needs a content index; loaded on demand

	func get_team() -> Array:
		return team.duplicate()

	func get_online_team() -> Array:
		return (online_team if not online_team.is_empty() else team).duplicate()

	var fail_online_team := false

	func set_online_team(t: Array) -> Dictionary:
		if fail_online_team:
			return {"ok": false, "error": "write_failed"}
		online_team = t.duplicate()
		return {"ok": true, "error": ""}

	func is_team_error(_code: String) -> bool:
		return false

	func is_family_unlocked(_f: String) -> bool:
		return true

	func family_display_name(f: String) -> String:
		return f.capitalize()

	func is_writer() -> bool:
		return writer

	func poll(_delta: float) -> bool:
		polls += 1
		return false

	func settle_coop(result: Dictionary) -> Dictionary:
		settle_calls.append(result.duplicate(true))
		if settle_fail > 0:
			settle_fail -= 1
			return {"ok": false, "error": "save_failed", "retryable": true}
		var bid := str(result.get("battle_id", ""))
		var tok := str(result.get("claim_token", ""))
		for p in pending:
			if str((p as Dictionary).get("claim_token", "")) == tok and tok != "":
				(p as Dictionary)["settled"] = true
		var win: bool = str(result.get("winner_team", "")) == "A" and str(result.get("reason", "")) in ["knockout", "time_limit"] \
			and result.get("rewardable", false) == true and str(result.get("difficulty", "")) in ["easy", "normal", "hard"]
		if settled.has(bid):
			return {"ok": true, "error": "", "won": win, "already": true, "mark_gained": false, "egg_marks": marks, "egg": {}, "reason": ""}
		settled[bid] = true
		if not win:
			return {"ok": true, "error": "", "won": false, "already": false, "mark_gained": false, "egg_marks": marks, "egg": {}, "reason": "not_won"}
		marks += 1
		var egg := {}
		if marks >= 3:
			marks = 0
			egg = next_egg.duplicate()
		return {"ok": true, "error": "", "won": true, "already": false, "mark_gained": true, "egg_marks": marks, "pending_quality": [],
			"quality": 1, "egg": egg, "source_id": "coop:" + bid, "reason": ""}

	func remember_coop_claim(rec: Dictionary) -> Dictionary:
		if not writer:
			return {"ok": false, "error": "other_tab_active"}
		stashed.append(rec.duplicate(true))
		var r := rec.duplicate(true)
		r["settled"] = false
		r["created_at_utc"] = "2027-01-15T07:00:00Z"
		pending.append(r)
		return {"ok": true, "error": ""}

	func pending_coop_claims() -> Array:
		return pending.duplicate(true)

	func ack_coop_claim(token: String) -> Dictionary:
		dropped.append(token)
		pending = pending.filter(func(r) -> bool: return str((r as Dictionary).get("claim_token", "")) != token)
		return {"ok": true, "error": ""}


class MockSim extends RefCounted:
	var tick := 0
	var elapsed := 0.0
	var is_over := false
	var winner := ""
	var end_reason := ""
	var winner_team := ""
	var alive := {"a1": true, "a2": true, "b1": true, "b2": true}

	func load_snapshot(snap: Dictionary) -> void:
		tick = int(snap.get("tick", 0))
		elapsed = float(snap.get("elapsed", 0.0))
		is_over = bool(snap.get("is_over", false))
		var al: Variant = snap.get("alive", null)
		if al is Dictionary:
			alive = (al as Dictionary).duplicate()

	func drain_events() -> Array:
		return []

	func side_has_alive(side: String) -> bool:
		return bool(alive.get(side, true))

	func team_of(side: String) -> String:
		return "A" if side.begins_with("a") else "B"


class MockView extends Node2D:
	func set_viewer_side(_side: String) -> void:
		pass

	func set_remote_mode(_on: bool) -> void:
		pass

	func setup(_sim, _sprites) -> void:
		pass

	func set_field_rect(_rect: Rect2) -> void:
		pass

	func handle_event(_ev: Dictionary) -> void:
		pass


class MockHud extends Control:
	signal card_play_requested(card_id: String, target: Dictionary)
	signal restart_requested()
	signal exit_requested()
	signal layout_changed(field_rect: Rect2)
	var banner := ""

	func set_result_actions(_m: String) -> void:
		pass

	func setup(_sim, _viewer_side: String) -> void:
		pass

	func set_arena_view(_view) -> void:
		pass

	func get_field_rect() -> Rect2:
		return Rect2(0, 200, 720, 860)

	func set_status_banner(text: String) -> void:
		banner = text

	func handle_event(_ev: Dictionary) -> void:
		pass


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
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_api_bodies()
	await _test_mode_entries()
	await _test_version_gating()
	await _test_difficulty_page()
	await _test_create_coop_from_app()
	await _test_lobby_host_view()
	await _test_lobby_change_difficulty()
	await _test_guest_lobby()
	_test_ready_plain()
	_test_coop_result_settles_once()
	_test_settle_retry()
	_test_no_reward_results()
	_test_egg_reward_text()
	_test_pvp_ignores_coop_result()
	await _test_startup_reclaim()
	await _test_writer_reclaim()
	await _test_readonly_tab_claim_survives()
	await _test_encounter_unavailable_notice()
	_test_claim_token_privacy()
	await _test_battle_ui_and_spectate()
	_test_vs_intro()
	_test_local_lane()
	_test_support_relay()
	_test_match_seq_new_match()
	await _test_next_adventure_reteam()
	await _test_coop_room_states_ui()
	_test_real_progress_service()
	_test_texts_and_errors()
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_app_coop: %d checks" % checks)
		quit(0)
	else:
		printerr("test_app_coop: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _new_fake_socket() -> RefCounted:
	var socket = BattleSocket.new()
	socket.backoff_jitter = 0.0
	socket.transport_factory = func() -> RefCounted:
		var t := FakeTransport.new()
		transports.append(t)
		return t
	return socket


func _make_remote(api: FakeApi, bridge: FakeBridge, progress = null) -> RefCounted:
	transports.clear()
	mirrors.clear()
	var factory := func() -> RefCounted:
		var m := MockSim.new()
		mirrors.append(m)
		return m
	var remote = RemoteSession.new(api, _new_fake_socket(), bridge, "http://localhost:8080", PROTO, factory)
	remote.clock_unix = func() -> float: return NOW
	remote.progress = progress
	return remote


func _cur() -> FakeTransport:
	return transports[-1]


func _ok(data: Dictionary, status: int = 200) -> Dictionary:
	var d := data.duplicate(true)
	d["protocol_version"] = PROTO
	return {"ok": true, "status": status, "error": "", "message": "", "data": d}


func _err(code: String, status: int = 0) -> Dictionary:
	return {"ok": false, "status": status, "error": code, "message": "", "data": {}}


# Co-op RoomState: players s0 and s1 on team A, AI seats b1 and b2 with bot: true. Before the start
# the encounter is null and the AI rosters are empty; started fills them in.
func _coop_room(state: String, extra_seats: Dictionary = {}, extra: Dictionary = {}, started: bool = false) -> Dictionary:
	var waiting := state == "waiting_for_guest"
	var seats := {
		"s0": {"joined": true, "connected": true, "ready": false, "side": "a1", "team": "A", "is_host": true, "pauses_used": 0, "bot": false, "roster": TEAM.duplicate()},
		"s1": {"joined": not waiting, "connected": not waiting, "ready": false, "side": "a2", "team": "A", "is_host": false, "pauses_used": 0, "bot": false, "roster": [] if waiting else FRIEND_TEAM.duplicate()},
		"b1": {"joined": true, "connected": true, "ready": true, "side": "b1", "team": "B", "is_host": false, "pauses_used": 0, "bot": true, "roster": BOT1.duplicate() if started else [], "profile": "default" if started else ""},
		"b2": {"joined": true, "connected": true, "ready": true, "side": "b2", "team": "B", "is_host": false, "pauses_used": 0, "bot": true, "roster": BOT2.duplicate() if started else [], "profile": "default" if started else ""},
	}
	for k in extra_seats:
		(seats[k] as Dictionary).merge(extra_seats[k], true)
	var r := {"room_id": "rc", "mode": "coop_pve", "state": state, "protocol_version": PROTO, "difficulty": "normal", "encounter": ENCOUNTER.duplicate() if started else null,
		"match_seq": 1 if started else 0, "seats": seats, "paused": false, "pause_seat": "", "grace_left": 0, "result": {}, "rematch": {"s0": false, "s1": false}, "draining": false}
	r.merge(extra, true)
	return r


func _welcome(remote: RefCounted, seat: String, room: Dictionary) -> void:
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "welcome", "seat": seat, "side": "a1" if seat == "s0" else "a2", "team": "A", "mode": str(room.get("mode", "")), "last_seq": 0, "room": room})
	remote.update(0.016)


func _push(msg: Dictionary, remote: RefCounted) -> void:
	_cur().push(msg)
	remote.update(0.016)


func _create_ok(seat: String = "s0", difficulty: String = "normal") -> Dictionary:
	return _ok({"room_id": "rc", "mode": "coop_pve", "seat": seat, "side": "a1" if seat == "s0" else "a2", "team": "A", "difficulty": difficulty,
		"roster": TEAM.duplicate(), "session_token": "sess-" + seat, "resume_ticket": TICKET, "invite_token": INVITE, "invite_path": "/join/" + INVITE, "ws_url": "wss://arena.test/ws"}, 201)


func _start_msg(seq: int = 1, battle_id: String = "bat1", token: String = CLAIM, encounter: Dictionary = ENCOUNTER) -> Dictionary:
	return {"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30, "mode": "coop_pve", "match_seq": seq,
		"battle_id": battle_id, "claim_token": token, "difficulty": "normal", "encounter": encounter.duplicate()}


# Puts the co-op host into a battle on a mock mirror and returns the session.
func _coop_host_in_battle(api: FakeApi, bridge: FakeBridge, progress) -> RefCounted:
	api.result = _create_ok()
	var remote := _make_remote(api, bridge, progress)
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	_push(_start_msg(), remote)
	_push({"t": "snapshot", "tick": 10, "state": {"tick": 10, "elapsed": 0.3}}, remote)
	return remote


func _result(winner_team: String, reason: String, battle_id: String = "bat1", seat: String = "s0", extra: Dictionary = {}) -> Dictionary:
	var r := {"room_id": "rc", "battle_id": battle_id, "match_seq": 1, "difficulty": "normal", "template_id": "forest_swarm", "winner_team": winner_team, "seat": seat,
		"side": "a1", "reason": reason, "battle_reason": reason, "rewardable": winner_team == "A" and (reason == "knockout" or reason == "time_limit"),
		"finished_at_utc": "2027-01-15T08:00:00Z"}
	r.merge(extra, true)
	return r


func _make_app(bridge: FakeBridge, api: FakeApi, progress) -> Control:
	transports.clear()
	var app = AppMain.new()
	app.bridge = bridge
	app.api = api
	app.progress = progress
	app.clock_unix = func() -> float: return NOW
	app.socket_factory = _new_fake_socket
	root.add_child(app)
	return app


func _row_text(screen, seat: String, part: String) -> String:
	return (screen.seat_rows[seat][part] as Label).text


# --- Request bodies and settings

func _test_api_bodies() -> void:
	var body := RoomApi.build_create_body(PROTO, "coop_pve", {"difficulty": "hard", "team": TEAM.duplicate()})
	_check(body == {"protocol_version": PROTO, "mode": "coop_pve", "difficulty": "hard", "team": TEAM}, "coop create body carries difficulty + team (%s)" % [body])
	var bad := RoomApi.build_create_body(PROTO, "coop_pve", {"difficulty": "nightmare", "team": TEAM.duplicate(), "stage_id": "stage_01", "protocol_version": 9})
	_check(not bad.has("difficulty") and not bad.has("stage_id") and int(bad["protocol_version"]) == PROTO, "unknown difficulty / stage_id / protocol override dropped (%s)" % [bad])
	_check(RoomApi.build_create_body(PROTO, "1v1") == {"protocol_version": PROTO, "mode": "1v1"}, "1v1 create body unchanged")
	_check(AppSettings.MODE_COOP == "coop_pve" and AppSettings.MODES == ["1v1", "2v2", "coop_pve"] and not AppSettings.MODES.has("coop_story"), "mode list: coop_story replaced by coop_pve")
	_check(AppSettings.COOP_MIN_PROTOCOL == 5, "co-op needs protocol 5")
	_check(AppSettings.DIFFICULTIES == ["easy", "normal", "hard"] and AppSettings.difficulty_of("hard") == "hard" and AppSettings.difficulty_of("HARD") == "" and AppSettings.difficulty_of(2) == "", "difficulty ids")
	_check(AppSettings.normalize_coop_team(["a", "b", "a"]).is_empty() and AppSettings.normalize_coop_team(["a", "b"]).is_empty() and AppSettings.normalize_coop_team(TEAM) == TEAM, "coop team: 3 distinct ids")
	_check(AppSettings.side_for_seat("s1", "coop_pve") == "a2" and AppSettings.team_for_seat("s1", "coop_pve") == "A", "coop s1 -> a2 / A (not b1)")
	_check(AppSettings.claim_token_of(CLAIM) == CLAIM and AppSettings.claim_token_of("bad token!") == "" and AppSettings.claim_token_of(5) == "", "claim token shape check")
	# An answer from protocol 4 gives version_mismatch
	var v4 := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 201, JSON.stringify({"room_id": "r", "protocol_version": 4}).to_utf8_buffer(), PROTO)
	_check(not bool(v4["ok"]) and str(v4["error"]) == "version_mismatch", "v4 server response -> version_mismatch")
	# Wire format of the set_difficulty intent
	transports.clear()
	var sock = _new_fake_socket()
	sock.open("wss://arena.test/ws", "rc", "sess", PROTO)
	(transports[-1] as FakeTransport).ready_state = 1
	sock.update(0.016)
	(transports[-1] as FakeTransport).push({"t": "welcome", "seat": "s0", "side": "a1", "team": "A", "mode": "coop_pve", "last_seq": 0, "room": {}})
	sock.update(0.016)
	var seq: int = sock.send_set_difficulty("hard")
	var sd: Array = (transports[-1] as FakeTransport).sent_of_type("set_difficulty")
	_check(seq > 0 and sd.size() == 1 and str(sd[0]["difficulty"]) == "hard" and int(sd[0]["seq"]) == seq and not sock.has_method("send_set_stage"), "set_difficulty {difficulty, seq} (%s)" % [sd])
	var hello: Array = (transports[-1] as FakeTransport).sent_of_type("hello")
	_check(hello.size() == 1 and int(hello[0]["v"]) == PROTO, "hello carries protocol %d" % PROTO)
	sock.close()


# --- Mode entry and version gate

func _test_mode_entries() -> void:
	var screen = RoomScreen.new()
	screen.setup(null, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	var ids: Array = screen.mode_buttons.keys()
	_check(ids == ["1v1", "coop_pve"], "four-player PvP has no public entry (%s)" % [ids])
	var titles: Array = []
	for m in ids:
		titles.append((screen._mode_labels[m][0] as Label).text)
	_check(titles == [Loc.t("room.mode.1v1"), Loc.t("room.mode.coop_pve")], "entry titles")
	Loc.set_locale("zh_CN")
	var zh: Array = []
	for m in ids:
		zh.append((screen._mode_labels[m][0] as Label).text)
	_check(zh == ["1v1 好友对战", "双人合作挑战"], "entries in Chinese (%s)" % [zh])
	Loc.set_locale("en")
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0 and col.size.x <= 720.0, "mode select fits 720x1280 (%s)" % col.size)
	var chosen: Array = []
	screen.mode_chosen.connect(func(m: String) -> void: chosen.append(m))
	(screen.mode_buttons["coop_pve"] as Button).pressed.emit()
	_check(chosen == ["coop_pve"], "coop entry emits coop_pve")
	screen.set_coop_supported(false)
	var hint: String = (screen._mode_labels["coop_pve"][1] as Label).text
	_check((screen.mode_buttons["coop_pve"] as Button).disabled and hint == Loc.t("room.mode.coop_pve.unsupported"), "protocol < 5 disables co-op with a reason (%s)" % hint)
	Loc.set_locale("zh_CN")
	_check((screen._mode_labels["coop_pve"][1] as Label).text == "服务器版本暂不支持合作挑战", "unsupported reason in Chinese")
	Loc.set_locale("en")
	screen.queue_free()
	await process_frame


func _test_version_gating() -> void:
	var api := FakeApi.new()
	var app := _make_app(FakeBridge.new(), api, FakeProgress.new())
	await process_frame
	_check(int(app.protocol_version) == PROTO, "client protocol %d from server_config.json (%d)" % [PROTO, int(app.protocol_version)])
	app.protocol_version = 4
	app.show_mode_select()
	await process_frame
	_check((app.screen.mode_buttons["coop_pve"] as Button).disabled, "server protocol 4 -> co-op entry disabled")
	app.show_coop_select()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.mode_box.visible and not app.screen.coop_box.visible and api.calls.is_empty(), "protocol 4: no difficulty page / no room")
	app.protocol_version = 5
	app.show_mode_select()
	await process_frame
	_check(not (app.screen.mode_buttons["coop_pve"] as Button).disabled, "protocol 5 -> co-op entry enabled")
	app.queue_free()
	await process_frame


# --- Difficulty page

func _test_difficulty_page() -> void:
	var p := FakeProgress.new()
	var screen = RoomScreen.new()
	screen.setup(null, FakeBridge.new())
	screen.setup_coop_select(p)
	root.add_child(screen)
	await process_frame
	_check(screen.coop_box.visible and not screen.mode_box.visible, "difficulty page shown")
	_check(screen.coop_difficulty_selector.item_count == 3 and screen.coop_selected_difficulty == "normal", "compact difficulty selector defaults to normal")
	screen.refresh()
	_check(screen.coop_difficulty_selector.item_count == 3, "refresh does not duplicate difficulty options")
	for i in 3:
		var d: String = ["easy", "normal", "hard"][i]
		_check(screen.coop_difficulty_selector.get_item_text(i) == Loc.t("room.coop.difficulty." + d), "%s difficulty option" % d)
	_check(screen.coop_note_label.text == Loc.t("room.coop.odds_hint"), "harder = rarer eggs explained")
	_check(screen.coop_team_label.text.contains("Bulbasaur") and screen.coop_team_label.text.contains("Squirtle"), "local team shown")
	_check(screen.status_label.text == Loc.t("room.coop.select_title"), "page title")
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0, "difficulty page fits 720x1280 (%s)" % col.size)
	Loc.set_locale("zh_CN")
	var zh: Array = []
	for i in 3:
		zh.append(screen.coop_difficulty_selector.get_item_text(i))
	_check(zh == ["简单", "普通", "困难"], "difficulties in Chinese (%s)" % [zh])
	_check(col.size.y <= 1280.0, "difficulty page in Chinese fits (%s)" % col.size)
	Loc.set_locale("en")
	var picked: Array = []
	screen.coop_difficulty_chosen.connect(func(d: String) -> void: picked.append(d))
	var back := [0]
	screen.mode_select_requested.connect(func() -> void: back[0] += 1)
	screen.coop_difficulty_selector.select(2)
	screen.coop_difficulty_selector.item_selected.emit(2)
	screen.coop_create_button.pressed.emit()
	screen.coop_back_button.pressed.emit()
	_check(picked == ["hard"] and back[0] == 1, "difficulty pick / back signals")
	# An incomplete team disables everything and says why
	p.team = ["bulbasaur"]
	screen.refresh()
	_check(screen.coop_create_button.disabled and screen.coop_team_label.text == Loc.t("room.coop.reason.team_invalid"), "invalid local team blocks creation")
	screen.queue_free()
	# Without a progress service
	var s3 = RoomScreen.new()
	s3.setup(null, FakeBridge.new())
	s3.setup_coop_select(null)
	root.add_child(s3)
	await process_frame
	_check(s3.coop_create_button.disabled and s3.coop_team_label.text == Loc.t("room.coop.reason.progress_unavailable"), "no progress service -> explained")
	s3.queue_free()
	await process_frame


func _test_create_coop_from_app() -> void:
	var bridge := FakeBridge.new()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var app := _make_app(bridge, api, p)
	await process_frame
	app.screen.friend_button.pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and not (app.screen.mode_buttons["coop_pve"] as Button).disabled, "protocol 5: co-op entry enabled")
	(app.screen.mode_buttons["coop_pve"] as Button).pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.coop_box.visible and api.calls.is_empty(), "co-op entry -> difficulty page, no room yet")
	api.result = _create_ok("s0", "hard")
	app.screen.coop_difficulty_selector.select(2)
	app.screen.coop_difficulty_selector.item_selected.emit(2)
	app.screen.coop_create_button.pressed.emit()
	await process_frame
	_check(api.calls == [["create", "coop_pve"]], "create request mode coop_pve")
	_check(api.create_extra.size() == 1 and api.create_extra[0] == {"difficulty": "hard", "team": TEAM}, "create carries difficulty + local team (%s)" % [api.create_extra])
	_check(app.session != null and app.session.is_coop() and app.session.get_difficulty() == "hard" and app.session.viewer_side == "a1", "coop session as a1, hard")
	# Back from the difficulty page to the mode choice
	app.show_coop_select()
	await process_frame
	app.screen.coop_back_button.pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.mode_box.visible, "difficulty page back -> mode select")
	# "New room" on the error page returns to the co-op difficulty page
	api.result = _err("invalid_difficulty", 400)
	app.start_create_coop("normal")
	await process_frame
	_check(app.session.phase == "error" and app.screen.recreate_button.visible and app.screen.error_title_label.text == Loc.t("error.invalid_difficulty.title"), "invalid_difficulty -> error page with recreate")
	app.screen.recreate_button.pressed.emit()
	await process_frame
	_check(app.session == null and app.screen.coop_box.visible, "recreate -> difficulty page")
	app.queue_free()
	await process_frame
	# Joining by link sends the local team
	var b2 := FakeBridge.new()
	b2.path = "/join/" + INVITE
	var api2 := FakeApi.new()
	api2.result = _create_ok("s1")
	var app2 := _make_app(b2, api2, FakeProgress.new())
	await process_frame
	_check(api2.calls == [["join", INVITE]] and api2.join_teams == [TEAM], "join carries the local team (%s)" % [api2.join_teams])
	app2.queue_free()
	await process_frame


# --- Lobby

func _test_lobby_host_view() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var p := FakeProgress.new()
	var remote := _make_remote(api, FakeBridge.new(), p)
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("waiting_for_guest"))
	_check(_cur().sent_of_type("ready").is_empty(), "no eligibility report on lobby entry (v5 has no requirements)")
	_push({"t": "room", "room": _coop_room("both_joined")}, remote)
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	_check(screen.title_label.text == Loc.t("room.title.coop_pve", {"title": Loc.t("room.coop.difficulty.normal")}), "lobby title has the difficulty (%s)" % screen.title_label.text)
	_check(screen.coop_panel.visible and screen.coop_diff_label.text == Loc.t("room.coop.difficulty_line", {"difficulty": Loc.t("room.coop.difficulty.normal"), "quality": 1}), "difficulty line (%s)" % screen.coop_diff_label.text)
	_check(screen.coop_enc_label.text == Loc.t("room.coop.encounter_on_ready"), "both here, no opponent yet -> drawn on Ready (%s)" % screen.coop_enc_label.text)
	_check(screen.seat_rows.keys() == ["s0", "s1", "b1", "b2"], "two humans then two AI rows (%s)" % [screen.seat_rows.keys()])
	_check(_row_text(screen, "b1", "name").contains(Loc.t("room.coop.trainer_lane", {"number": "1"})) and _row_text(screen, "b2", "name").contains(Loc.t("room.coop.trainer_lane", {"number": "2"})) and _row_text(screen, "b1", "status") == Loc.t("room.coop.ai_status"), "computer seats rendered")
	_check(_row_text(screen, "b1", "detail").contains(Loc.t("room.coop.random_opponent")) and not _row_text(screen, "b1", "detail").contains("Caterpie"), "AI shown as random opponent before start (%s)" % _row_text(screen, "b1", "detail"))
	_check(_row_text(screen, "s0", "detail").contains("Bulbasaur") and _row_text(screen, "s1", "detail").contains("Pikachu"), "human rosters shown")
	_check(not screen.ready_button.disabled and screen.ready_button.visible, "both joined -> can ready (no requirement checks)")
	_push({"t": "room", "room": _coop_room("planning", {}, {"planning_left": 60, "match_seq": 0, "coop_round": 0}, true)}, remote)
	await process_frame
	_check(screen.ready_button.visible and screen.quick_team_button.visible and screen.countdown_label.text == Loc.t("room.coop.planning.timer", {"seconds": 60}), "planning shows ready, team editor and 60-second timer")
	_check(not (screen.seat_rows["s0"]["row"] as Control).visible and not (screen.seat_rows["s1"]["row"] as Control).visible and (screen.seat_rows["b1"]["row"] as Control).visible and (screen.seat_rows["b2"]["row"] as Control).visible, "planning shows both opponents without duplicate player rows")
	_check(_row_text(screen, "b1", "detail").contains("Caterpie") and _row_text(screen, "b2", "detail").contains("Pidgey"), "both AI rosters visible before battle")
	var team_edits := [0]
	screen.team_requested.connect(func() -> void: team_edits[0] += 1)
	_check(screen.quick_team_button.visible and screen.quick_team_button.text == Loc.t("room.team.edit"), "online team editor is in the room lobby")
	screen.quick_team_button.pressed.emit()
	_check(team_edits[0] == 1, "room team editor emits a selection request")
	await process_frame
	_check(not screen.lobby_scroll.get_v_scroll_bar().visible, "planning lobby fits without a scrollbar")
	var outer_scroll := screen.status_label.get_parent().get_parent().get_parent() as ScrollContainer
	_check(not outer_scroll.get_v_scroll_bar().visible, "planning screen fits without an outer scrollbar")
	_check(screen.lobby_diff_row.visible and (screen.lobby_diff_buttons["normal"] as Button).text == Loc.t("room.coop.difficulty.current", {"name": Loc.t("room.coop.difficulty.normal")}), "host sees difficulty buttons, current marked")
	_check(remote.count_joined() == 2 and remote.get_seat_ids() == ["s0", "s1"], "AI seats don't count as players")
	var touch = screen.lobby_touch
	_check(touch != null and touch.item_count() >= 5, "visible lobby buttons registered with touch_list (%d)" % (touch.item_count() if touch != null else -1))
	var all_text := ""
	for l in [screen.status_label, screen.sub_label, screen.coop_diff_label, screen.coop_enc_label, screen.coop_rule_label, screen.coop_change_label]:
		all_text += (l as Label).text + "\n"
	_check(not all_text.to_lower().contains("requirement") and not all_text.to_lower().contains("eligib"), "no requirement texts in the lobby (%s)" % all_text)
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0, "coop lobby (all joined) fits 720x1280 (%s)" % col.size)
	_push({"t": "room", "room": _coop_room("waiting_for_guest")}, remote)
	await process_frame
	_check(screen.invite_panel.visible and col.size.y <= 1280.0, "coop lobby (waiting + invite) fits 720x1280 (%s)" % col.size)
	Loc.set_locale("zh_CN")
	await process_frame
	_check(screen.coop_enc_label.text == Loc.t("room.coop.encounter_random") and col.size.y <= 1280.0, "coop lobby in Chinese (%s / %s)" % [screen.coop_enc_label.text, col.size])
	Loc.set_locale("en")
	# At the start RoomState carries the encounter and AI teams, which the lobby shows after a
	# reconnect
	_push({"t": "room", "room": _coop_room("playing", {}, {}, true)}, remote)
	await process_frame
	_check(remote.has_encounter() and remote.get_encounter() == ENCOUNTER, "encounter from RoomState (%s)" % [remote.get_encounter()])
	var npc := Loc.t("progress.npc.bug_catcher")
	_check(screen.coop_enc_label.text == Loc.t("room.coop.encounter_terrain", {"npc": npc, "terrain": Loc.terrain_name("grass")}), "encounter NPC + terrain shown (%s)" % screen.coop_enc_label.text)
	_check(screen.title_label.text.contains(npc) and _row_text(screen, "b1", "detail").contains("Caterpie") and _row_text(screen, "b2", "detail").contains("Pidgey"), "AI rosters after start")
	_check(not screen.lobby_diff_row.visible, "no difficulty change after start")
	var info: Dictionary = remote.build_match_info()
	var sides: Array = []
	for s in info.get("seats", []):
		sides.append(str((s as Dictionary)["side"]))
	_check(str(info.get("mode", "")) == "2v2" and sides == ["a1", "a2", "b1", "b2"], "mirror match: a1 a2 b1 b2 (%s)" % [sides])
	# Before a rematch the encounter is null again, so it says random opponents
	_push({"t": "room", "room": _coop_room("finished")}, remote)
	_check(not remote.has_encounter(), "encounter cleared when the server says null")
	# A malformed encounter never shows raw strings
	_push({"t": "room", "room": _coop_room("both_joined", {}, {"encounter": {"template_id": 5, "npc_name_key": "evil.key", "terrain": "lava"}})}, remote)
	_check(not remote.has_encounter(), "malformed encounter ignored")
	screen.queue_free()
	await process_frame


func _test_lobby_change_difficulty() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined", {"s0": {"ready": true}}))
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	_check(remote.can_change_difficulty(), "host can change before start")
	(screen.lobby_diff_buttons["normal"] as Button).pressed.emit()
	_check(_cur().sent_of_type("set_difficulty").is_empty(), "same difficulty -> no message")
	(screen.lobby_diff_buttons["hard"] as Button).pressed.emit()
	var sd := _cur().sent_of_type("set_difficulty")
	_check(sd.size() == 1 and str(sd[0]["difficulty"]) == "hard", "set_difficulty sent (%s)" % [sd])
	_check(screen.coop_change_label.text == Loc.t("room.coop.difficulty_changing") and (screen.lobby_diff_buttons["hard"] as Button).text.begins_with("✓"), "pending change shown")
	_push({"t": "ack", "seq": int(sd[0]["seq"]), "ok": true}, remote)
	_push({"t": "room", "room": _coop_room("both_joined", {}, {"difficulty": "hard"})}, remote)
	await process_frame
	_check(remote.get_difficulty() == "hard" and remote.difficulty_pending == "" and screen.coop_diff_label.text.contains(Loc.t("room.coop.difficulty.hard")), "new difficulty from RoomState")
	_check(not remote.is_my_ready() and screen.ready_button.text == Loc.t("room.ready"), "ready cleared after the change")
	# A refusal, for example after the countdown, shows a hint
	(screen.lobby_diff_buttons["easy"] as Button).pressed.emit()
	var sd2 := _cur().sent_of_type("set_difficulty")
	_push({"t": "ack", "seq": int(sd2[-1]["seq"]), "ok": false, "reason": "invalid_state"}, remote)
	await process_frame
	_check(remote.get_difficulty() == "hard" and screen.coop_change_label.text == Loc.t("room.coop.difficulty_failed.invalid_state"), "rejected change explained (%s)" % screen.coop_change_label.text)
	# It can still change during the countdown, which the server then cancels
	_push({"t": "room", "room": _coop_room("countdown", {}, {"difficulty": "hard", "countdown_left": 2.0})}, remote)
	_check(remote.can_change_difficulty(), "can change during countdown")
	# Offline: not delivered, so the hint comes at once
	var rejected: Array = []
	remote.difficulty_change_rejected.connect(func(r: String) -> void: rejected.append(r))
	_cur().ready_state = 3
	remote.update(0.016)
	_check(not remote.change_difficulty("easy") and rejected == ["disconnected"], "offline change -> rejected (%s)" % [rejected])
	_check(not remote.change_difficulty("bogus"), "invalid difficulty refused locally")
	screen.queue_free()
	await process_frame


func _test_guest_lobby() -> void:
	var api := FakeApi.new()
	api.result = _create_ok("s1")
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.join_team = FRIEND_TEAM.duplicate()
	remote.start_join(INVITE)
	_check(api.join_teams == [FRIEND_TEAM], "join request carries team")
	_welcome(remote, "s1", _coop_room("both_joined"))
	_check(_cur().sent_of_type("ready").is_empty(), "guest sends no eligibility report")
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	_check(not screen.lobby_diff_row.visible and not remote.can_change_difficulty(), "guest cannot change difficulty")
	_check(screen.coop_change_label.text == "", "guest sees uncluttered lobby")
	_check(not remote.change_difficulty("hard") and _cur().sent_of_type("set_difficulty").is_empty(), "guest change_difficulty sends nothing")
	_check(not screen.ready_button.disabled, "guest can ready right away")
	screen.ready_button.pressed.emit()
	var rd := _cur().sent_of_type("ready")
	_check(rd.size() == 1 and bool(rd[0]["ready"]) and not (rd[0] as Dictionary).has("eligible"), "ready has no eligible field (%s)" % [rd])
	screen.queue_free()
	await process_frame


func _test_ready_plain() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), null)
	remote.start_create_coop("easy", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	_check(remote.set_ready(true), "coop ready without progress service")
	var rd := _cur().sent_of_type("ready")
	_check(rd.size() == 1 and (rd[0] as Dictionary).keys().size() == 3 and bool(rd[0]["ready"]), "ready message is just {t, seq, ready} (%s)" % [rd])
	# The 1v1 ready message is unchanged
	var api1 := FakeApi.new()
	api1.result = _ok({"room_id": "r1", "mode": "1v1", "seat": "s0", "side": "player", "team": "A", "session_token": "t", "resume_ticket": TICKET, "ws_url": "ws://h"})
	var r1 := _make_remote(api1, FakeBridge.new(), FakeProgress.new())
	r1.start_create("1v1")
	_check(api1.create_extra == [{}], "1v1 create has no coop fields")
	_welcome(r1, "s0", {"room_id": "r1", "mode": "1v1", "state": "both_joined", "seats": {"s0": {"joined": true, "connected": true, "side": "player", "team": "A"}, "s1": {"joined": true, "connected": true, "side": "opponent", "team": "B"}}})
	r1.set_ready(true)
	_check(_cur().sent_of_type("ready").size() == 1 and not r1.change_difficulty("hard"), "1v1 ready unchanged, no difficulty change")


# --- Settlement

func _test_coop_result_settles_once() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_check(p.stashed.size() == 1 and p.stashed[0] == {"room_id": "rc", "battle_id": "bat1", "seat": "s0", "difficulty": "normal", "claim_token": CLAIM}, "claim stashed as {room_id, battle_id, seat, difficulty, claim_token} (%s)" % [p.stashed])
	_check(remote.get_encounter() == ENCOUNTER and remote.get_encounter_title() == Loc.t("room.coop.encounter_title", {"difficulty": Loc.t("room.coop.difficulty.normal"), "npc": Loc.t("progress.npc.bug_catcher")}), "start carries the encounter")
	var changes := [0]
	remote.coop_reward_changed.connect(func() -> void: changes[0] += 1)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(p.settle_calls.size() == 1 and str(p.settle_calls[0]["battle_id"]) == "bat1" and str(p.settle_calls[0]["claim_token"]) == CLAIM and str(p.settle_calls[0]["difficulty"]) == "normal", "coop_result -> settle_coop(result + claim_token)")
	_check(str(remote.coop_claims.state) == "settled" and changes[0] >= 1, "state settled after save")
	_check(remote.get_coop_reward_text() == Loc.t("room.coop.reward.settled", {"items": Loc.t("room.coop.reward.progress", {"marks": 1, "total": 3, "left": 2})}), "egg progress 1/3 shown (%s)" % remote.get_coop_reward_text())
	_check(api.acks == [CLAIM] and p.dropped == [CLAIM], "ack after settle, stash removed")
	# A repeat after a reconnect is neither settled nor acknowledged again
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(p.settle_calls.size() == 1 and api.acks.size() == 1, "duplicate coop_result settles only once")
	# Results of another seat or room are ignored
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat9", "s1"), "claim_token": CLAIM2}, remote)
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat8", "s0", {"room_id": "other"}), "claim_token": CLAIM2}, remote)
	_check(p.settle_calls.size() == 1, "other seat / room results ignored")
	Loc.set_locale("zh_CN")
	_check(remote.get_coop_reward_text().contains("孵蛋进度 1/3"), "Chinese egg progress (%s)" % remote.get_coop_reward_text())
	Loc.set_locale("en")


func _test_settle_retry() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.settle_fail = 1
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "coop_result", "result": _result("A", "time_limit"), "claim_token": CLAIM}, remote)
	_check(str(remote.coop_claims.state) == "retry" and remote.coop_claims.can_retry() and api.acks.is_empty() and p.dropped.is_empty(), "write failure -> retry, no ack, stash kept")
	_check(remote.get_coop_reward_text() == Loc.t("room.coop.reward.retry"), "retry text")
	remote.retry_coop_reward()
	_check(p.settle_calls.size() == 2 and str(remote.coop_claims.state) == "settled" and api.acks == [CLAIM], "retry settles and acks")
	# A failed ack keeps the stored claim for the next start
	var api2 := FakeApi.new()
	api2.ack_result = _err("network_error")
	var p2 := FakeProgress.new()
	var r2 := _coop_host_in_battle(api2, FakeBridge.new(), p2)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, r2)
	_check(str(r2.coop_claims.state) == "settled" and p2.dropped.is_empty() and p2.pending.size() == 1 and bool(p2.pending[0]["settled"]), "ack failure keeps the (settled) stash for later")


func _test_no_reward_results() -> void:
	for c in [["B", "disconnected", "forfeit"], ["B", "teammate_forfeit", "forfeit"], ["A", "left", "forfeit"], ["B", "knockout", "lost"], ["none", "aborted", "aborted"]]:
		var api := FakeApi.new()
		var p := FakeProgress.new()
		var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
		_push({"t": "coop_result", "result": _result(str(c[0]), str(c[1])), "claim_token": CLAIM}, remote)
		_check(p.settle_calls.size() == 1 and p.marks == 0 and str(remote.coop_claims.state) == str(c[2]), "%s/%s -> progress records it, no mark, state %s (%s)" % [c[0], c[1], c[2], remote.coop_claims.state])
		_check(api.acks == [CLAIM] and p.dropped == [CLAIM], "%s still acked" % c[1])
	# rewardable false (team A won but this seat did not finish properly) does not count
	var api3 := FakeApi.new()
	var p3 := FakeProgress.new()
	var r3 := _coop_host_in_battle(api3, FakeBridge.new(), p3)
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat1", "s0", {"rewardable": false}), "claim_token": CLAIM}, r3)
	_check(p3.marks == 0 and str(r3.coop_claims.state) == "ineligible" and r3.get_coop_reward_text() == Loc.t("room.coop.reward.ineligible"), "rewardable:false -> no mark")
	# An invalid difficulty is refused by the progress service, not judged by the client
	var api4 := FakeApi.new()
	var p4 := FakeProgress.new()
	var r4 := _coop_host_in_battle(api4, FakeBridge.new(), p4)
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat1", "s0", {"difficulty": "nightmare"}), "claim_token": CLAIM}, r4)
	_check(p4.settle_calls.size() == 1 and p4.marks == 0 and str(r4.coop_claims.state) == "ineligible", "bad difficulty -> progress refuses, shown as not counted")
	# Defeat with a failed write, as when another tab owns the save: show the defeat and do not ack
	# yet
	var api5 := FakeApi.new()
	var p5 := FakeProgress.new()
	p5.settle_fail = 1
	var r5 := _coop_host_in_battle(api5, FakeBridge.new(), p5)
	_push({"t": "coop_result", "result": _result("B", "knockout"), "claim_token": CLAIM}, r5)
	_check(str(r5.coop_claims.state) == "lost" and api5.acks.is_empty() and p5.pending.size() == 1, "lost + write failure -> no ack, claim kept")
	# Without a progress service a win is unavailable and not acknowledged; a defeat is shown and
	# acknowledged
	var api6 := FakeApi.new()
	var r6 := _coop_host_in_battle(api6, FakeBridge.new(), null)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, r6)
	_check(str(r6.coop_claims.state) == "unavailable" and api6.acks.is_empty(), "win without progress -> unavailable, not acked")


func _test_egg_reward_text() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.marks = 2
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	var want := Loc.t("room.coop.reward.egg", {"marks": 3, "total": 3, "tier": Loc.t("room.coop.reward.tier.rare"), "stars": "★★★", "hours": "4"})
	_check(str(remote.coop_claims.state) == "settled" and remote.get_coop_reward_text().contains(want), "third win -> egg with tier, stars and hatch time (%s)" % remote.get_coop_reward_text())
	var sm: Dictionary = RemoteSession.CoopClaims.reward_summary(remote.coop_claims.rewards)
	_check(int(sm["marks"]) == 1 and int(sm["eggs"]) == 1 and str(sm["egg_tier"]) == "rare" and int(sm["egg_marks"]) == 0, "reward summary (%s)" % [sm])
	Loc.set_locale("zh_CN")
	_check(remote.get_coop_reward_text().contains("孵蛋进度 3/3：获得一颗稀有蛋（★★★），现在就能孵化！"), "Chinese egg text (%s)" % remote.get_coop_reward_text())
	Loc.set_locale("en")


func _test_pvp_ignores_coop_result() -> void:
	for m in ["1v1", "2v2"]:
		var api := FakeApi.new()
		var p := FakeProgress.new()
		api.result = _ok({"room_id": "rp", "mode": m, "seat": "s0", "side": "player" if m == "1v1" else "a1", "team": "A", "session_token": "t", "resume_ticket": TICKET, "ws_url": "ws://h"})
		var remote := _make_remote(api, FakeBridge.new(), p)
		remote.start_create(m)
		_welcome(remote, "s0", {"room_id": "rp", "mode": m, "state": "playing", "seats": {}})
		_push({"t": "start", "seed_hidden": true, "match_seq": 1, "claim_token": CLAIM}, remote)
		_push({"t": "snapshot", "tick": 1, "state": {"tick": 1}}, remote)
		_push({"t": "coop_result", "result": _result("A", "knockout", "rp1"), "claim_token": CLAIM}, remote)
		_check(p.settle_calls.is_empty() and p.stashed.is_empty() and api.acks.is_empty() and str(remote.coop_claims.state) == "", "%s: no coop settle / stash / ack" % m)
		_check(_cur().sent_of_type("ready").is_empty(), "%s: no ready sent automatically" % m)


func _test_startup_reclaim() -> void:
	var bridge := FakeBridge.new()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var old_at := AppSettings.utc_iso(NOW - 3 * 3600.0)
	p.pending = [{"claim_token": CLAIM, "room_id": "rc", "battle_id": "bat1", "seat": "s0", "difficulty": "normal", "created_at_utc": old_at, "settled": false},
		{"claim_token": CLAIM2, "room_id": "rd", "battle_id": "bat2", "seat": "s1", "difficulty": "easy", "created_at_utc": old_at, "settled": false}]
	api.coop_results[CLAIM] = _ok({"result": _result("A", "knockout")})
	api.coop_results[CLAIM2] = _err("claim_not_found", 404)
	var app := _make_app(bridge, api, p)
	await process_frame
	_check(api.fetches == [CLAIM, CLAIM2], "startup fetches every pending claim (%d)" % api.fetches.size())
	_check(p.settle_calls.size() == 1 and str(p.settle_calls[0]["battle_id"]) == "bat1" and str(p.settle_calls[0]["claim_token"]) == CLAIM, "reclaimed result settled with its claim_token")
	_check(api.acks == [CLAIM] and p.dropped.has(CLAIM) and p.dropped.has(CLAIM2) and p.pending.is_empty(), "acked; old 404 claim given up")
	var menu = app.screen
	_check(menu.get_script() == MenuScreen and menu.coop_notice_label.visible and menu.coop_notice_label.text == Loc.t("menu.coop_reclaimed", {"count": 1}), "menu shows reclaim notice")
	app.queue_free()
	await process_frame
	# A 404 for a fresh claim keeps it, since the result may not exist yet. A settled claim is only
	# acknowledged again
	var p3 := FakeProgress.new()
	p3.pending = [{"claim_token": CLAIM, "created_at_utc": AppSettings.utc_iso(NOW - 60.0), "settled": false},
		{"claim_token": CLAIM2, "created_at_utc": AppSettings.utc_iso(NOW - 60.0), "settled": true}]
	var api3 := FakeApi.new()
	api3.coop_results[CLAIM] = _err("claim_not_found", 404)
	var app3 := _make_app(FakeBridge.new(), api3, p3)
	await process_frame
	_check(api3.fetches == [CLAIM] and api3.acks == [CLAIM2] and p3.settle_calls.is_empty(), "settled claim only acked, fetched once (%d fetches / %d acks)" % [api3.fetches.size(), api3.acks.size()])
	app3._process(0.1)
	_check(api3.fetches.size() == 1, "first frame as writer does not re-fetch the startup claims")
	_check(p3.pending.size() == 1 and str(p3.pending[0]["claim_token"]) == CLAIM, "fresh 404 claim kept for a later retry")
	app3.queue_free()
	await process_frame
	# Network unreachable: keep it and suggest trying later
	var p2 := FakeProgress.new()
	p2.pending = [{"claim_token": CLAIM, "room_id": "rc", "battle_id": "bat1", "seat": "s0", "difficulty": "normal"}]
	var api2 := FakeApi.new()
	var app2 := _make_app(FakeBridge.new(), api2, p2)
	await process_frame
	_check(p2.pending.size() == 1 and app2.screen.coop_notice_label.text == Loc.t("menu.coop_reclaim_pending"), "unreachable server keeps the claim")
	app2.queue_free()
	await process_frame


# Another tab owns the save at startup: settling fails and the claim stays, then is retried on
# becoming the writer.
func _test_writer_reclaim() -> void:
	RemoteSession.CoopClaims.clear_unsaved()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.writer = false
	p.settle_fail = 1
	p.pending = [{"claim_token": CLAIM, "room_id": "rc", "battle_id": "bat1", "seat": "s0", "difficulty": "normal", "created_at_utc": AppSettings.utc_iso(NOW - 60.0), "settled": false}]
	api.coop_results[CLAIM] = _ok({"result": _result("A", "knockout")})
	var app := _make_app(FakeBridge.new(), api, p)
	await process_frame
	_check(api.fetches == [CLAIM] and api.acks.is_empty() and p.pending.size() == 1, "read-only tab: settle failed, claim kept")
	_check(app.screen.coop_notice_label.text == Loc.t("menu.coop_reclaim_pending"), "menu says it will retry")
	p.writer = true
	app._process(0.1)
	await process_frame
	_check(api.fetches == [CLAIM, CLAIM] and p.settle_calls.size() == 2 and api.acks == [CLAIM] and p.pending.is_empty(), "became writer -> reclaimed and acked (%d fetches / %d acks)" % [api.fetches.size(), api.acks.size()])
	_check(p.polls >= 1, "progress polled every frame")
	app.queue_free()
	await process_frame


# A win in a read-only tab must not be lost although its claim could not be stored. After a rematch
# cleared the session view, becoming the writer first saves the claim from memory, then settles it.
func _test_readonly_tab_claim_survives() -> void:
	RemoteSession.CoopClaims.clear_unsaved()
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	var p := FakeProgress.new()
	p.writer = false
	p.settle_fail = 1
	var remote := _coop_host_in_battle(api, bridge, p)
	_check(p.pending.is_empty() and RemoteSession.CoopClaims.unsaved_count() == 1, "read-only tab: claim kept in memory when it cannot be saved")
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(api.acks.is_empty(), "read-only tab: win not acked while unsaved")
	remote.coop_claims.reset_view()  # rematch or leave clears the session's retry state
	api.coop_results[CLAIM] = _ok({"result": _result("A", "knockout")})
	var app := _make_app(FakeBridge.new(), api, p)
	await process_frame
	p.writer = true
	app._process(0.1)
	await process_frame
	var has_claim := false
	for rec in p.stashed:
		if str((rec as Dictionary).get("claim_token", "")) == CLAIM:
			has_claim = true
	_check(has_claim and RemoteSession.CoopClaims.unsaved_count() == 0, "became writer: in-memory claim written to the save")
	_check(api.fetches.has(CLAIM) and api.acks.has(CLAIM), "became writer: result reclaimed and acked (%d fetches / %d acks)" % [api.fetches.size(), api.acks.size()])
	app.queue_free()
	await process_frame


# No valid opponent (encounter_unavailable): the lobby shows a localised notice until the countdown.
func _test_encounter_unavailable_notice() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	var p := FakeProgress.new()
	api.result = _create_ok()
	var remote := _make_remote(api, bridge, p)
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	_push({"t": "error", "code": "encounter_unavailable"}, remote)
	_check(str(remote.coop_notice) == "encounter_unavailable", "encounter_unavailable kept as a lobby notice")
	_push({"t": "room", "room": _coop_room("countdown")}, remote)
	_check(str(remote.coop_notice) == "", "notice cleared when the countdown starts")


func _test_claim_token_privacy() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	var p := FakeProgress.new()
	var remote := _coop_host_in_battle(api, bridge, p)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	var leaks: Array = []
	for k in bridge.storage:
		if str(bridge.storage[k]).contains(CLAIM):
			leaks.append("session:" + str(k))
	for k in bridge.local:
		if str(bridge.local[k]).contains(CLAIM):
			leaks.append("local:" + str(k))
	for path in bridge.replaced:
		if str(path).contains(CLAIM):
			leaks.append("url")
	for text in _cur().sent:
		if text.contains(CLAIM):
			leaks.append("ws")
	for line in logger.all:
		# Skip this test's own FAIL lines, so only the tested code's output counts
		if line.contains(CLAIM) and not line.begins_with("FAIL"):
			leaks.append("log")
	var rec := AppSettings.peek_resume_ticket(bridge)
	if JSON.stringify(rec).contains(CLAIM):
		leaks.append("resume record")
	_check(leaks.is_empty(), "claim_token only in memory / progress stash (%s)" % [leaks])
	_check(not rec.is_empty(), "resume ticket record exists (checked)")
	# The token travels only in POST bodies; no API method builds it into a URL
	_check(not RoomApi.build_create_body(PROTO, "coop_pve", {"claim_token": CLAIM}).has("claim_token"), "create body never carries a claim token")


# --- Battle

func _test_battle_ui_and_spectate() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.settle_fail = 1
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "room", "room": _coop_room("playing", {}, {}, true)}, remote)
	var screen = BattleScreen.new()
	screen.view_factory = func() -> Node2D: return MockView.new()
	screen.hud_factory = func() -> Control: return MockHud.new()
	root.add_child(screen)
	screen.setup(remote, null)
	await process_frame
	_check(screen.coop_strip == null, "battle has no encounter strip over the field")
	_check(not screen.reward_panel.visible, "no reward panel before the result")
	# The own seat is eliminated and the teammate fights on: a banner, and the view goes on
	_push({"t": "snapshot", "tick": 40, "state": {"tick": 40, "elapsed": 1.3, "alive": {"a1": false, "a2": true, "b1": true, "b2": true}}}, remote)
	_check(remote.get_banner_key() == "banner.coop_spectating" and (screen.hud as MockHud).banner == Loc.t("banner.coop_spectating"), "teammate-still-fighting banner")
	_check(remote.phase == "battle", "spectating keeps the battle screen")
	_push({"t": "room", "room": _coop_room("playing", {}, {"match_seq": 2, "coop_round": 2, "coop_survivor": "s1"}, true)}, remote)
	var second_start: Dictionary = _start_msg(2)
	second_start.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 2, "spectating": true}, true)
	_push(second_start, remote)
	_push({"t": "snapshot", "tick": 1, "state": {"tick": 1, "elapsed": 0.1, "hand": []}}, remote)
	var before_cards: int = _cur().sent_of_type("play_card").size()
	remote.play_card("player_shield", {})
	_check(remote.is_spectating() and remote.viewer_side == "player" and _cur().sent_of_type("play_card").size() == before_cards, "losing player watches survivor's second 1v1 without card control")
	# A failed settlement shows a retry button, and a successful retry the reward
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(screen.reward_panel.visible and screen.reward_retry_button.visible and screen.reward_label.text == Loc.t("room.coop.reward.retry"), "write failure shows retry")
	screen.reward_retry_button.pressed.emit()
	_check(not screen.reward_retry_button.visible and screen.reward_panel.visible and screen.reward_label.text != "" and str(remote.coop_claims.state) == "settled", "retry -> rewards shown (%s)" % screen.reward_label.text)
	Loc.set_locale("zh_CN")
	_check(screen.coop_strip == null, "language switch does not restore encounter strip")
	Loc.set_locale("en")
	screen.queue_free()
	await process_frame


# The versus intro follows start.intro_left and stops while disconnected. It names the AI trainer
# and you, or the teammate when watching a deciding duel.
func _test_vs_intro() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	var start := _start_msg()
	start["intro_left"] = 2.0
	_push(start, remote)
	_push({"t": "snapshot", "tick": 0, "state": {"tick": 0, "elapsed": 0.0}}, remote)
	_check(absf(remote.get_intro_left() - 2.0) < 0.05, "start intro_left starts the VS timer")
	var info: Dictionary = remote.get_vs_info()
	_check(info.get("bottom", "") == Loc.t("battle.vs.you") and info.get("top_sub", "") == Loc.t("battle.vs.trainer", {"number": "1"}), "VS: you against trainer 1 (%s)" % str(info))
	remote.update(0.5)
	_check(absf(remote.get_intro_left() - 1.5) < 0.06, "VS timer counts down")
	remote.update(3.0)
	_check(remote.get_intro_left() == 0.0, "VS timer ends")
	_push({"t": "room", "room": _coop_room("playing", {}, {"match_seq": 2, "coop_round": 2, "coop_survivor": "s1"}, true)}, remote)
	var second := _start_msg(2)
	second.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 2, "spectating": true, "intro_left": 2.5}, true)
	_push(second, remote)
	_push({"t": "snapshot", "tick": 0, "state": {"tick": 0, "elapsed": 0.0, "hand": []}}, remote)
	info = remote.get_vs_info()
	_check(remote.get_intro_left() > 2.0 and info.get("bottom", "") == Loc.t("battle.vs.mate") and info.get("top_sub", "") == Loc.t("battle.vs.trainer", {"number": "1"}) and info.get("caption", "") == Loc.t("battle.vs.caption_watch"), "decider VS for the spectator (%s)" % str(info))
	var bad := _start_msg(3)
	bad["intro_left"] = "soon"
	_push(bad, remote)
	_check(remote.get_intro_left() == 0.0, "malformed intro_left is ignored")
	# The HUD swallows pointer input during the intro
	var hud = BattleHud.new()
	hud.set_vs_intro(info, 1.0)
	_check(hud.get_vs_intro_left() == 1.0, "HUD shows VS")
	hud.set_vs_intro({}, 0.0)
	_check(hud.get_vs_intro_left() == 0.0, "HUD hides VS")
	hud.free()


# A locally run lane (docs/coop_local_lanes.md): start.lane builds the same match here and steps it
# after the intro, with regular progress and fingerprint reports. Plays apply at once and carry
# their tick. Server snapshots are ignored until lane_mode returns the lane to the server.
func _test_local_lane() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	var hellos: Array = _cur().sent_of_type("hello")
	_check(not hellos.is_empty() and (hellos[-1].get("caps", []) as Array).has("coop_local_v1"), "hello advertises local lanes")
	_push({"t": "room", "room": _coop_room("playing", {}, {"match_seq": 1, "coop_round": 1}, true)}, remote)
	var spec := CoopLane.make_spec(77, {"player": 5, "opponent": 6}, {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": ["charmander", "squirtle", "pikachu"]},
		{"side": "opponent", "team": "B", "roster": ["rattata", "spearow", "sandshrew"]}]}, "default", "")
	var start := _start_msg()
	start.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 1, "intro_left": 0.5, "lane": CoopLane.to_wire(spec)}, true)
	_push(start, remote)
	_check(remote.is_lane_local() and remote.sim is BattleSim and remote.phase == "battle", "start.lane builds a local sim")
	var reference = CoopLane.build(BattleConfig.load_default().for_adventure(), spec)
	var first: Array = _cur().sent_of_type("lane")
	_check(first.size() == 1 and int(first[0].get("hash_tick", -1)) == 0 and str(first[0].get("hash", "")) == reference.state_hash(), "first progress carries the tick-0 hash")
	_check(int(remote.sim.tick) == 0, "intro holds the local lane")
	for i in 40:
		remote.update(0.05)
	_check(int(remote.sim.tick) >= 40 and int(remote.sim.tick) <= 46, "local lane advances on frame time after the intro (%d)" % int(remote.sim.tick))
	var progress: Array = _cur().sent_of_type("lane")
	_check(progress.size() >= 5 and progress.any(func(m): return int(m.get("hash_tick", -1)) == 30), "progress reports tick and the tick-30 hash")
	# A local play applies at once and is sent with its tick
	var hand: Array = remote.sim.get_hand("player")
	var played := ""
	var at := int(remote.sim.tick)
	for card in hand:
		var cid := str(card.get("card_id", ""))
		if bool(remote.sim.can_play_card("player", cid, {}).get("ok", false)):
			played = cid
			break
	if played != "":
		remote.play_card(played, {})
		var sent: Array = _cur().sent_of_type("play_card")
		_check(not sent.is_empty() and str(sent[-1]["card_id"]) == played and int(sent[-1]["tick"]) == at, "local card is sent with its tick")
		_check(remote.drain_events().any(func(e): return str(e.get("type", "")) == "card_played"), "local card plays immediately")
	else:
		_check(false, "a playable card exists")
	_check(progress.all(func(m): return int(m.get("match_seq", -1)) == 1), "progress is labelled with match_seq")
	# Paused for a disconnected teammate: no steps and no plays
	remote._peer_grace = 10.0
	var paused_tick := int(remote.sim.tick)
	var sent_before: int = _cur().sent_of_type("play_card").size()
	remote.update(0.5)
	remote.play_card(played, {})
	_check(int(remote.sim.tick) == paused_tick and _cur().sent_of_type("play_card").size() == sent_before and remote.last_reject_reason == "paused", "paused lane neither steps nor plays")
	remote._peer_grace = -1.0
		# A server snapshot does not overwrite the local lane
	var tick_now := int(remote.sim.tick)
	_push({"t": "snapshot", "tick": 3, "state": {"tick": 3, "elapsed": 0.1}}, remote)
	_check(remote.is_lane_local() and int(remote.sim.tick) >= tick_now, "snapshots ignored while local")
	# Once the server takes over, stepping stops and snapshots apply
	_push({"t": "lane_mode", "mode": "server", "reason": "desync", "match_seq": 1}, remote)
	_check(not remote.is_lane_local() and remote.lane_fallback_reason == "desync", "lane_mode server stops local play")
	var frozen := int(remote.sim.tick)
	remote.update(0.5)
	_check(int(remote.sim.tick) == frozen, "fallback lane no longer advances locally")
	# The same match's start after a reconnect no longer runs locally
	var resync := _start_msg()
	resync.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 1, "lane": CoopLane.to_wire(spec)}, true)
	remote._resync_same_match = true
	_push(resync, remote)
	_check(not remote.is_lane_local(), "a resync start does not restart a local lane")
	# With a config other than the server's it refuses to run locally
	var api2 := FakeApi.new()
	api2.result = _create_ok()
	var r2 := _make_remote(api2, FakeBridge.new(), FakeProgress.new())
	r2.start_create_coop("normal", TEAM)
	_welcome(r2, "s0", _coop_room("both_joined"))
	_push({"t": "room", "room": _coop_room("playing", {}, {"match_seq": 1, "coop_round": 1}, true)}, r2)
	var bad := _start_msg()
	bad.merge({"battle_mode": "1v1", "battle_side": "player", "lane": CoopLane.to_wire(spec)}, true)
	r2.config_mismatch = true  # as if start.config_hash differed; the real path calls push_warning, which this suite counts as a failure
	_push(bad, r2)
	var declines: Array = _cur().sent_of_type("lane").filter(func(m): return bool(m.get("decline", false)))
	_check(not r2.is_lane_local() and declines.size() == 1, "config mismatch declines the local lane")


# Support in the deciding duel applies in the survivor's lane on the relayed tick; when too late,
# the lane is refused.
func _test_support_relay() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("normal", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	_push({"t": "room", "room": _coop_room("playing", {}, {"match_seq": 2, "coop_round": 2, "coop_survivor": "s0"}, true)}, remote)
	var spec := CoopLane.make_spec(91, {"player": 3, "opponent": 4}, {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": ["charmander", "squirtle", "pikachu"], "guests": ["bulbasaur", "geodude", "abra"]},
		{"side": "opponent", "team": "B", "roster": ["rattata", "spearow", "sandshrew"]}]}, "default", "")
	var start := _start_msg(2)
	start.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 2, "lane": CoopLane.to_wire(spec)}, true)
	_push(start, remote)
	_check(remote.is_lane_local() and (remote.sim.guests.get("player", []) as Array).size() == 3, "decider lane builds the loser's guests")
	for i in 20:
		remote.update(0.05)
	remote.drain_events()
	var at := int(remote.sim.tick) + 10
	_push({"t": "lane_support", "tick": at, "kind": "shield", "unit_id": "", "match_seq": 2}, remote)
	for i in 10:
		remote.update(0.05)
	var used: Array = remote.drain_events().filter(func(e): return str(e.get("type", "")) == "support_used")
	_check(used.size() == 1 and int(used[0].get("tick", -1)) == at, "relayed support applies at its tick (%s)" % str(used))
	var declines_before: int = _cur().sent_of_type("lane").filter(func(m): return bool(m.get("decline", false))).size()
	_push({"t": "lane_support", "tick": int(remote.sim.tick), "kind": "shield", "unit_id": "", "match_seq": 2}, remote)
	var declines: Array = _cur().sent_of_type("lane").filter(func(m): return bool(m.get("decline", false)))
	_check(declines.size() == declines_before + 1, "a relay for a passed tick declines the local lane")
	_push({"t": "lane_support", "tick": int(remote.sim.tick) + 50, "kind": "shield", "unit_id": "", "match_seq": 1}, remote)
	_check(remote._pending_supports.is_empty(), "relay from another match is ignored")


func _test_match_seq_new_match() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(str(remote.coop_claims.state) == "settled", "first match settled")
	# A higher match_seq means a new match even if ticks did not go back: old result cleared, new
	# claim stored, new encounter
	var enc2 := {"template_id": "cave_rocks", "npc_name_key": "progress.npc.hiker", "terrain": ""}
	_push(_start_msg(2, "bat2", CLAIM2, enc2), remote)
	_push({"t": "snapshot", "tick": 50, "state": {"tick": 50, "elapsed": 0.1}}, remote)
	_check(mirrors.size() == 2 and remote.sim == mirrors[1], "match_seq change -> new mirror even without tick rewind")
	_check(str(remote.coop_claims.state) == "" and p.stashed.size() == 2 and str(p.stashed[1]["claim_token"]) == CLAIM2 and str(p.stashed[1]["battle_id"]) == "bat2", "new match: reward view reset, new claim stashed")
	_check(remote.get_encounter() == enc2, "rematch re-drawn encounter (%s)" % [remote.get_encounter()])
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat2"), "claim_token": CLAIM2}, remote)
	_check(p.settle_calls.size() == 2 and api.acks == [CLAIM, CLAIM2] and p.marks == 2, "second match settled with its own claim")


# A second adventure in the same session: teams and difficulty can change again, and the next start
# returns to the battle screen. Uses the real screen, real mirror snapshots and app_main.
func _real_snapshot(roster: Array, foe: Array) -> Dictionary:
	var sim := BattleSim.new(BattleConfig.load_default(), 7, {}, {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": roster.duplicate()}, {"side": "opponent", "team": "B", "roster": foe.duplicate()}]})
	return sim.snapshot("player")


func _coop_start(seq: int, battle_id: String, token: String, enc: Dictionary) -> Dictionary:
	var m := _start_msg(seq, battle_id, token, enc)
	m.merge({"battle_mode": "1v1", "battle_side": "player", "coop_round": 1, "spectating": false}, true)
	return m


func _test_next_adventure_reteam() -> void:
	var bridge := FakeBridge.new()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.content = ContentIndex.load_default()
	var app := _make_app(bridge, api, p)
	await process_frame
	api.result = _create_ok()
	app.start_create_coop("normal")
	await process_frame
	var remote = app.session
	_welcome(remote, "s0", _coop_room("planning", {}, {"planning_left": 60, "coop_round": 0}, true))
	await process_frame
	# First match
	_push({"t": "room", "room": _coop_room("playing", {}, {"coop_round": 1}, true)}, remote)
	_push(_coop_start(1, "bat1", CLAIM, ENCOUNTER), remote)
	var snap := _real_snapshot(TEAM, BOT1)
	_push({"t": "snapshot", "tick": int(snap.get("tick", 0)), "state": snap}, remote)
	await process_frame
	_check(app.screen.get_script() == BattleScreen, "first duel -> battle screen")
	var outcomes := {"s0": "won", "s1": "won"}
	var cands := [{"template_id": "cave_rocks", "npc_name_key": "progress.npc.hiker", "terrain": ""}, {"template_id": "sea_side", "npc_name_key": "progress.npc.swimmer", "terrain": "water"}]
	_push({"t": "room", "room": _coop_room("finished", {}, {"coop_round": 1, "coop_outcomes": outcomes, "next_opponents": cands,
		"result": {"winner_team": "A", "reason": "knockout"}}, true)}, remote)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	# "Continue" on the result leads to the room, which has one Continue button and no candidate
	# list
	_check((app.screen as BattleScreen).hud._result_button_label("rematch") == Loc.t("battle.result.next_opponent") and Loc.t("battle.result.next_opponent") == "CONTINUE", "co-op result card says Continue")
	(app.screen as BattleScreen).next_opponent_requested.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.next_opponents_box.visible and app.screen.continue_button.visible, "continue -> room with the host's Continue")
	_check(remote.can_change_difficulty() and app.screen.lobby_diff_row.visible, "host can change difficulty before continuing")
	app.screen.continue_button.pressed.emit()
	var picks := _cur().sent_of_type("select_opponent")
	_check(picks.size() == 1 and str(picks[0].get("template_id", "")) == "cave_rocks", "host Continue sends the first candidate (%s)" % [picks])
	# The host has continued while this player is still at the result: the banner says so, not
	# "rematch"
	_push({"t": "room", "room": _coop_room("finished", {}, {"coop_round": 1, "coop_outcomes": outcomes, "next_opponents": cands, "selected_next_opponent": "cave_rocks",
		"rematch": {"s0": true, "s1": false}, "result": {"winner_team": "A", "reason": "knockout"}}, true)}, remote)
	_check(remote.phase == "battle" and remote.get_banner_key() == "banner.coop_waiting_continue", "host waiting banner speaks of continuing (%s)" % remote.get_banner_key())
	_check(not app.screen.continue_button.visible and app.screen.next_opponents_title.text == Loc.t("room.coop.next.host_waiting"), "host sees the waiting state after Continue")
	_push({"t": "room", "room": _coop_room("finished", {}, {"coop_round": 1, "coop_outcomes": outcomes, "next_opponents": cands, "selected_next_opponent": "cave_rocks",
		"rematch": {"s0": false, "s1": true}, "result": {"winner_team": "A", "reason": "knockout"}}, true)}, remote)
	_check(remote.get_banner_key() == "banner.coop_partner_continue", "partner vote banner speaks of continuing (%s)" % remote.get_banner_key())
	var enc2 := {"template_id": "cave_rocks", "npc_name_key": "progress.npc.hiker", "terrain": ""}
	var planning2 := _coop_room("planning", {}, {"planning_left": 60, "coop_round": 0, "match_seq": 1, "encounter": enc2}, true)
	_push({"t": "room", "room": planning2}, remote)
	await process_frame
	var room_screen = app.screen
	_check(room_screen.get_script() == RoomScreen and room_screen.quick_team_button.visible and not room_screen.quick_team_button.disabled, "second planning: team editor visible")
	_check(remote.can_change_difficulty() and room_screen.lobby_diff_row.visible, "second planning: host can still change difficulty")
	room_screen.quick_team_button.pressed.emit()
	await process_frame
	_check(app.screen.get_script() == TeamPickerScreen, "team editor opens the online team picker")
	if app.screen.get_script() == TeamPickerScreen:
		var st: Label = app.screen.status_label
		_check(st.text == Loc.t("room.coop.picker_timer", {"seconds": 60}), "team picker shows the planning time left (%s)" % st.text)
		# A failed save shows an error for a few seconds, then the timer again
		p.fail_online_team = true
		app.screen.team_confirmed.emit(["pikachu", "squirtle", "bulbasaur"])
		_check(st.text == Loc.t("progress.save.failed"), "failed save shows the error (%s)" % st.text)
		var tick: Timer = null
		for c in app.screen.get_children():
			if c is Timer:
				tick = c
		for i in 20:
			tick.timeout.emit()
		_check(st.text == Loc.t("room.coop.picker_timer", {"seconds": 60}), "planning timer comes back after the error (%s)" % st.text)
		p.fail_online_team = false
	var new_team := ["pikachu", "squirtle", "bulbasaur"]
	if app.screen.get_script() == TeamPickerScreen:
		app.screen.team_confirmed.emit(new_team)
		await process_frame
	var sets := _cur().sent_of_type("set_team")
	_check(sets.size() == 1 and sets[0]["team"] == new_team, "second planning: set_team sent (%s)" % [sets])
	_check(app.screen.get_script() == RoomScreen and not str(app.screen.sub_label.text).contains(Loc.t("room.team.update_failed")), "back to the room without a failure note")
	_check(p.online_team == new_team, "online team saved locally")
	if sets.size() == 1:
		_push({"t": "ack", "seq": int(sets[0]["seq"]), "ok": true}, remote)
	_check(remote.local_team == new_team, "acked team becomes the local team")
	# The second start returns to the battle screen
	_push({"t": "room", "room": _coop_room("playing", {"s0": {"roster": new_team}}, {"coop_round": 1, "match_seq": 2, "encounter": enc2}, true)}, remote)
	_push(_coop_start(2, "bat2", CLAIM2, enc2), remote)
	var snap2 := _real_snapshot(new_team, BOT1)
	_push({"t": "snapshot", "tick": int(snap2.get("tick", 0)), "state": snap2}, remote)
	await process_frame
	_check(app.screen.get_script() == BattleScreen and remote.phase == "battle", "second adventure starts -> battle screen (%s / %s)" % [app.screen.name, remote.phase])
	# A client that missed the preparation broadcasts gets playing, start and snapshot at once and
	# still switches
	_push({"t": "room", "room": _coop_room("finished", {}, {"coop_round": 1, "match_seq": 2, "encounter": enc2, "next_opponents": cands, "result": {"winner_team": "A", "reason": "knockout"}}, true)}, remote)
	(app.screen as BattleScreen).next_opponent_requested.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and remote.phase == "battle", "back on the room screen, session still in battle phase")
	_push({"t": "room", "room": _coop_room("playing", {}, {"coop_round": 1, "match_seq": 3, "encounter": enc2}, true)}, remote)
	_push(_coop_start(3, "bat3", CLAIM, enc2), remote)
	var snap3 := _real_snapshot(new_team, BOT1)
	_push({"t": "snapshot", "tick": int(snap3.get("tick", 0)), "state": snap3}, remote)
	await process_frame
	await process_frame
	_check(app.screen.get_script() == BattleScreen, "new match after missed planning -> battle screen (%s)" % app.screen.name)
	# Reconnecting during the countdown returns the session to the lobby stage
	_push({"t": "room", "room": _coop_room("finished", {}, {"coop_round": 1, "match_seq": 3, "encounter": enc2, "next_opponents": cands, "result": {"winner_team": "A", "reason": "knockout"}}, true)}, remote)
	_push({"t": "room", "room": _coop_room("countdown", {"s0": {"ready": true}, "s1": {"ready": true}}, {"countdown_left": 2.0, "match_seq": 3, "encounter": enc2}, true)}, remote)
	await process_frame
	_check(remote.phase == "lobby" and app.screen.get_script() == RoomScreen, "countdown seen from battle phase -> lobby phase and room screen (%s)" % remote.phase)
	app.queue_free()
	await process_frame


# Disconnect, back off and reconnect; last_seq covers the sent intent, which the socket then sends
# again.
func _drop_and_rewelcome(remote: RefCounted, seat: String, room: Dictionary, last_seq: int) -> void:
	var before := transports.size()
	_cur().ready_state = 3
	remote.update(0.016)
	for i in 20:
		if transports.size() > before:
			break
		remote.update(0.25)
	_check(transports.size() > before, "reconnect opened a new transport")
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "welcome", "seat": seat, "side": "a1" if seat == "s0" else "a2", "team": "A", "mode": str(room.get("mode", "")), "last_seq": last_seq, "room": room})
	remote.update(0.016)
	await process_frame


# True when a candidate's name is on screen; co-op lists no candidates.
func _has_candidate_text(screen: Node, cands: Array) -> bool:
	var names: Array[String] = []
	for c in cands:
		names.append(Loc.t(str((c as Dictionary).get("npc_name_key", ""))))
	var stack: Array[Node] = [screen]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		var t := ""
		if n is Label:
			t = (n as Label).text
		elif n is Button:
			t = (n as Button).text
		for nm in names:
			if t.contains(nm):
				return true
		stack.append_array(n.get_children())
	return false


# The co-op room in every state: both lanes with teams and readiness, countdown, result with actions
# first, and a departed teammate. Texts describe the whole adventure and never use PvP wording.
func _test_coop_room_states_ui() -> void:
	for loc in ["en", "zh_CN"]:
		Loc.set_locale(loc)
		for my_seat in ["s0", "s1"]:
			var api := FakeApi.new()
			api.result = _create_ok(my_seat)
			var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
			if my_seat == "s0":
				remote.start_create_coop("normal", TEAM)
			else:
				remote.join_team = FRIEND_TEAM.duplicate()
				remote.start_join(INVITE)
			var tag := "%s/%s" % [loc, my_seat]
			var mate := "s1" if my_seat == "s0" else "s0"
			var my_lane := "b1" if my_seat == "s0" else "b2"
			var mate_lane := "b2" if my_seat == "s0" else "b1"
			_welcome(remote, my_seat, _coop_room("planning", {mate: {"ready": true}}, {"planning_left": 42}, true))
			var screen = RoomScreen.new()
			screen.setup(remote, FakeBridge.new())
			root.add_child(screen)
			await process_frame
			var mine_txt := (FakeProgress.new() as FakeProgress).family_display_name(TEAM[0] if my_seat == "s0" else FRIEND_TEAM[0])
			_check(_row_text(screen, my_lane, "detail").contains(Loc.t("room.coop.lane_you", {"team": ""}).strip_edges()) and _row_text(screen, my_lane, "detail").contains(mine_txt), "%s: own lane shows your team (%s)" % [tag, _row_text(screen, my_lane, "detail")])
			_check(_row_text(screen, my_lane, "status") == Loc.t("room.coop.lane_not_ready") and _row_text(screen, mate_lane, "status") == Loc.t("room.seat.ready"), "%s: lanes show both players' readiness" % tag)
			_check(screen.sub_label.text == Loc.t("room.coop.planning.edit") and screen.countdown_label.text == Loc.t("room.coop.planning.timer", {"seconds": 42}), "%s: planning hint and auto-start timer (%s / %s)" % [tag, screen.sub_label.text, screen.countdown_label.text])
			var all_rows := ""
			for k in screen.seat_rows:
				all_rows += _row_text(screen, k, "detail") + "|"
			_check(not all_rows.contains(Loc.t("room.team.A")) and not all_rows.contains(Loc.t("room.team.B")), "%s: no PvP team letters in co-op rows (%s)" % [tag, all_rows])
			# The scroll area follows the seat rows, so the countdown number is not cut off
			_push({"t": "room", "room": _coop_room("countdown", {"s0": {"ready": true}, "s1": {"ready": true}}, {"countdown_left": 2.5}, true)}, remote)
			for i in 3:
				await process_frame
			var need: float = screen.lobby_box.get_combined_minimum_size().y
			_check(screen.lobby_scroll.size.y + 1.0 >= minf(need, screen.lobby_scroll.custom_minimum_size.y) and screen.lobby_scroll.custom_minimum_size.y + 1.0 >= minf(need, 900.0), "%s: countdown lobby is not clipped (%s of %s)" % [tag, screen.lobby_scroll.custom_minimum_size.y, need])
			# Finished: actions come before the seat list and the AI rows are hidden
			var cands := [{"template_id": "cave_rocks", "npc_name_key": "progress.npc.hiker", "terrain": ""}, {"template_id": "sea_side", "npc_name_key": "progress.npc.swimmer", "terrain": "water"}]
			var fin := {"match_seq": 1, "coop_round": 1, "coop_outcomes": {"s0": "win", "s1": "win"}, "next_opponents": cands, "result": {"winner_team": "A", "reason": "knockout"}}
			_push({"t": "room", "room": _coop_room("finished", {}, fin, true)}, remote)
			await process_frame
			_check(screen.next_opponents_box.get_index() < screen.seats_panel.get_index() and screen.rematch_button.get_index() < screen.seats_panel.get_index(), "%s: continue actions come before the seat list" % tag)
			var host: bool = my_seat == "s0"
			# No candidates: the host has only Continue and the teammate waits for the host
			_check(not _has_candidate_text(screen, cands), "%s: no candidate list in co-op" % tag)
			_check(screen.continue_button.visible == host and not screen.rematch_button.visible, "%s: only the host has Continue before continuing" % tag)
			_check(screen.continue_button.text == Loc.t("room.coop.continue"), "%s: Continue label (%s)" % [tag, screen.continue_button.text])
			_check(screen.coop_enc_label.text == Loc.t("room.coop.encounter_next"), "%s: the beaten opponent is not shown as if it were next (%s)" % [tag, screen.coop_enc_label.text])
			_check(screen.next_opponents_title.text == Loc.t("room.coop.next.host" if host else "room.coop.next.guest"), "%s: title before continuing (%s)" % [tag, screen.next_opponents_title.text])
			if host:
				screen.continue_button.pressed.emit()
				var picks: Array = _cur().sent_of_type("select_opponent")
				_check(picks.size() == 1 and str(picks[0].get("template_id", "")) == "cave_rocks", "%s: Continue picks the first candidate (%s)" % [tag, picks])
				# The button stays disabled until the server answers, so repeated taps send one
				# message
				_check(screen.continue_button.disabled, "%s: Continue disabled until the server answers" % tag)
				screen.continue_button.pressed.emit()
				_check(_cur().sent_of_type("select_opponent").size() == 1, "%s: double tap sends one select_opponent" % tag)
				# A refusal enables it again with a hint
				_push({"t": "ack", "seq": int(picks[0]["seq"]), "ok": false, "reason": "invalid_state"}, remote)
				_check(not screen.continue_button.disabled and screen.sub_label.text.contains(Loc.t("room.coop.continue_failed")), "%s: rejected Continue is surfaced and can be retried (%s)" % [tag, screen.sub_label.text])
				screen.continue_button.pressed.emit()
				var picks2: Array = _cur().sent_of_type("select_opponent")
				_check(picks2.size() == 2 and not screen.sub_label.text.contains(Loc.t("room.coop.continue_failed")), "%s: retry clears the failure note" % tag)
				_push({"t": "ack", "seq": int(picks2[1]["seq"]), "ok": true}, remote)
			_check(not (screen.seat_rows["b1"]["row"] as Control).visible and (screen.seat_rows["s0"]["row"] as Control).visible, "%s: finished shows players, not the past AI lanes" % tag)
			_check(screen.sub_label.text == Loc.t("room.coop.result.win"), "%s: co-op result text (%s)" % [tag, screen.sub_label.text])
			# A new difficulty clears the previous opponent, so the row says it is revealed on
			# continue
			var redrawn := fin.duplicate(true)
			redrawn["encounter"] = null
			redrawn["next_opponents"] = [{"template_id": "odd", "npc_name_key": "progress.npc.not_a_key", "terrain": ""}, cands[1]]
			_push({"t": "room", "room": _coop_room("finished", {}, redrawn, false)}, remote)
			await process_frame
			_check(screen.coop_enc_label.text == Loc.t("room.coop.encounter_next"), "%s: finished without opponent says it is revealed on continue (%s)" % [tag, screen.coop_enc_label.text])
			var sel := fin.duplicate(true)
			sel["selected_next_opponent"] = "cave_rocks"
			sel["rematch"] = {"s0": true, "s1": false}
			_push({"t": "room", "room": _coop_room("finished", {}, sel, true)}, remote)
			await process_frame
			_check(screen.next_opponents_box.get_index() < screen.seats_panel.get_index(), "%s: order stays stable across refreshes" % tag)
			_check(not screen.continue_button.visible and not _has_candidate_text(screen, cands), "%s: no Continue or candidates after the host continued" % tag)
			var title_key := "room.coop.next.host_waiting" if host else "room.coop.next.guest_chosen"
			_check(screen.next_opponents_title.text == Loc.t(title_key), "%s: title follows the host's Continue (%s)" % [tag, screen.next_opponents_title.text])
			_check(_row_text(screen, "s0", "status") == Loc.t("room.coop.seat.next_ready"), "%s: co-op vote reads as ready to continue, not rematch" % tag)
			_check(screen.rematch_button.visible == (not host), "%s: only the guest confirms the host's Continue" % tag)
			if not host:
				_check(screen.rematch_button.text == Loc.t("room.coop.next.accept") and not screen.rematch_button.disabled, "%s: guest gets Ready to continue (%s)" % [tag, screen.rematch_button.text])
				screen.rematch_button.pressed.emit()
				var votes_sent: Array = _cur().sent_of_type("rematch")
				_check(votes_sent.size() == 1 and screen.rematch_button.disabled, "%s: guest Ready sends the continue vote once" % tag)
				screen.rematch_button.pressed.emit()
				_check(_cur().sent_of_type("rematch").size() == 1, "%s: guest double tap sends one vote" % tag)
				_push({"t": "ack", "seq": int(votes_sent[0]["seq"]), "ok": true}, remote)
			# After the host reconnects, the server keeps the choice but clears the votes: the host
			# can press Continue again
			var revote := fin.duplicate(true)
			revote["selected_next_opponent"] = "cave_rocks"
			revote["rematch"] = {"s0": false, "s1": false}
			_push({"t": "room", "room": _coop_room("finished", {}, revote, true)}, remote)
			await process_frame
			if host:
				_check(screen.continue_button.visible and not screen.continue_button.disabled and screen.continue_button.text == Loc.t("room.coop.continue"), "%s: host can continue again after the vote was cleared" % tag)
				_check(screen.next_opponents_title.text == Loc.t("room.coop.next.host"), "%s: host is not told to wait while unvoted (%s)" % [tag, screen.next_opponents_title.text])
				var before_sel: int = _cur().sent_of_type("select_opponent").size()
				screen.continue_button.pressed.emit()
				var revotes: Array = _cur().sent_of_type("rematch")
				_check(revotes.size() == 1 and _cur().sent_of_type("select_opponent").size() == before_sel, "%s: re-continue sends rematch, not another pick" % tag)
				_check(screen.continue_button.disabled, "%s: re-continue disabled until acked" % tag)
				if revotes.size() == 1:
					_push({"t": "ack", "seq": int(revotes[0]["seq"]), "ok": true}, remote)
			else:
				_check(not screen.continue_button.visible and screen.rematch_button.visible and not screen.rematch_button.disabled and screen.rematch_button.text == Loc.t("room.coop.next.accept"), "%s: guest still gets Ready to continue" % tag)
				_check(screen.next_opponents_title.text == Loc.t("room.coop.next.guest_chosen"), "%s: guest title while the host re-votes (%s)" % [tag, screen.next_opponents_title.text])
			# The server handled Continue but the connection dropped before the ack. The socket
			# resends and gets a cached ack without a room broadcast, so the ack itself must refresh
			# the screen.
			if host:
				var start_room := fin.duplicate(true)
				_push({"t": "room", "room": _coop_room("finished", {}, start_room, true)}, remote)
				await process_frame
				screen.continue_button.pressed.emit()
				var sel_sent: Array = _cur().sent_of_type("select_opponent")
				var pending_seq: int = int(sel_sent[-1]["seq"]) if not sel_sent.is_empty() else -1
				_check(pending_seq > 0 and screen.continue_button.disabled, "%s: replay: Continue sent and pending" % tag)
				# The server had chosen, then cleared the host's vote on disconnect
				await _drop_and_rewelcome(remote, my_seat, _coop_room("finished", {}, revote, true), pending_seq)
				_check(_cur().sent_of_type("select_opponent").size() == 1 and screen.continue_button.disabled, "%s: replay: intent resent after welcome, still pending" % tag)
				_push({"t": "ack", "seq": pending_seq, "ok": true}, remote)
				_check(not remote.is_continue_pending() and screen.continue_button.visible and not screen.continue_button.disabled, "%s: replayed ack re-enables Continue without a room message" % tag)
				_check(screen.next_opponents_title.text == Loc.t("room.coop.next.host"), "%s: replay: host title (%s)" % [tag, screen.next_opponents_title.text])
			else:
				var guest_room := revote.duplicate(true)
				guest_room["rematch"] = {"s0": true, "s1": false}
				_push({"t": "room", "room": _coop_room("finished", {}, guest_room, true)}, remote)
				await process_frame
				screen.rematch_button.pressed.emit()
				var vote_sent: Array = _cur().sent_of_type("rematch")
				var pending_seq: int = int(vote_sent[-1]["seq"]) if not vote_sent.is_empty() else -1
				_check(pending_seq > 0 and screen.rematch_button.disabled, "%s: replay: Ready sent and pending" % tag)
				# The server had counted the vote, then cleared it when the teammate disconnected
				await _drop_and_rewelcome(remote, my_seat, _coop_room("finished", {}, guest_room, true), pending_seq)
				_check(_cur().sent_of_type("rematch").size() == 1 and screen.rematch_button.disabled, "%s: replay: vote resent after welcome, still pending" % tag)
				_push({"t": "ack", "seq": pending_seq, "ok": true}, remote)
				_check(not remote.is_continue_pending() and screen.rematch_button.visible and not screen.rematch_button.disabled and screen.rematch_button.text == Loc.t("room.coop.next.accept"), "%s: replayed ack re-enables Ready to continue without a room message" % tag)
			# Without candidates (the draw failed) both press Continue
			var none := fin.duplicate(true)
			none["next_opponents"] = []
			_push({"t": "room", "room": _coop_room("finished", {}, none, true)}, remote)
			await process_frame
			_check(not screen.continue_button.visible and screen.rematch_button.visible and screen.rematch_button.text == Loc.t("room.coop.continue"), "%s: no candidates -> shared Continue vote (%s)" % [tag, screen.rematch_button.text])
			# A defeat by leaving, and a departed teammate
			var lost := fin.duplicate(true)
			lost["result"] = {"winner_team": "B", "reason": "forfeit", "forfeit_seat": mate}
			lost["seats_extra"] = null
			_push({"t": "room", "room": _coop_room("finished", {mate: {"joined": false, "connected": false}}, lost, true)}, remote)
			await process_frame
			_check(screen.sub_label.text.contains(Loc.t("room.coop.result.left")) and screen.sub_label.text.contains(Loc.t("room.coop.partner_left")), "%s: partner left explained (%s)" % [tag, screen.sub_label.text])
			_check(not screen.next_opponents_box.visible and not screen.rematch_button.visible and not screen.continue_button.is_visible_in_tree(), "%s: no Continue once the partner left" % tag)
			_check(not remote.can_change_difficulty() and not screen.lobby_diff_row.visible, "%s: no difficulty change once the partner left" % tag)
			_check(screen.coop_enc_label.text != Loc.t("room.coop.encounter_next"), "%s: no reveal-on-continue hint once the partner left (%s)" % [tag, screen.coop_enc_label.text])
			var col: Control = screen.status_label.get_parent()
			_check(col.size.y <= 1280.0, "%s: finished screen fits 720x1280" % tag)
			screen.queue_free()
			await process_frame
	Loc.set_locale("en")


# With the real progress service on memory storage: store the claim, settle, acknowledge, remove.
func _test_real_progress_service() -> void:
	var script: Script = load("res://scripts/progress/progress_service.gd")
	var backends: Script = load("res://scripts/progress/storage_backends.gd")
	if script == null or backends == null:
		print("skip real progress coop check: scripts missing")
		return
	var svc = script.new(backends.MemoryBackend.new())
	for m in ["begin_pve", "remember_coop_claim", "pending_coop_claims", "ack_coop_claim", "settle_coop"]:
		if not svc.has_method(m):
			print("skip real progress coop check: missing ", m)
			return
	svc.load_progress()
	svc._commit(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = Array(svc.content.starter_families)
		doc["team"] = Array(svc.content.starter_families)
		doc["online_team"] = Array(svc.content.starter_families)
		return {})
	var C = RemoteSession.CoopClaims
	_check(C.local_team(svc).size() == 3, "real: local team from progress")
	var bid := "b0123456789abcdef"
	C.stash_claim(svc, {"room_id": "rc", "battle_id": bid, "seat": "s0", "difficulty": "hard", "claim_token": CLAIM})
	var pend: Array = C.pending_claims(svc)
	_check(pend.size() == 1 and str(pend[0]["claim_token"]) == CLAIM and not bool(pend[0]["settled"]), "real: claim stashed (%s)" % [pend])
	var claims = C.new(FakeApi.new(), svc)
	var res := {"room_id": "rc", "battle_id": bid, "match_seq": 1, "difficulty": "hard", "template_id": "x", "winner_team": "A", "seat": "s0", "side": "a1",
		"reason": "knockout", "battle_reason": "knockout", "rewardable": true, "finished_at_utc": AppSettings.utc_iso(AppSettings.unix_now())}
	claims.handle_result(res, CLAIM)
	_check(str(claims.state) == "settled" and int(C.reward_summary(claims.rewards)["marks"]) == 1, "real: settle gives a mark (%s / %s)" % [claims.state, claims.error])
	_check(C.pending_claims(svc).is_empty(), "real: claim removed after ack")
	# The same battle_id in a new instance, as after a reload, gives no second reward
	var claims2 = C.new(FakeApi.new(), svc)
	claims2.handle_result(res, CLAIM)
	_check(str(claims2.state) == "already", "real: same battle never rewarded twice (%s)" % claims2.state)
	# A defeat is recorded without a reward
	var claims3 = C.new(FakeApi.new(), svc)
	var lost := res.duplicate()
	lost["battle_id"] = "b1123456789abcdef"
	lost["winner_team"] = "B"
	lost["rewardable"] = false
	claims3.handle_result(lost, "")
	_check(str(claims3.state) == "lost", "real: loss recorded without reward (%s / %s)" % [claims3.state, claims3.error])
	# The third win gives an egg, and the text names its rarity and hatching time
	var last = null
	for i in 2:
		var c = C.new(FakeApi.new(), svc)
		var w := res.duplicate()
		w["battle_id"] = "b%d223456789abcdef" % (i + 2)
		c.handle_result(w, "")
		last = c
	var sm: Dictionary = C.reward_summary(last.rewards)
	_check(str(last.state) == "settled" and int(sm["eggs"]) == 1 and str(sm["egg_tier"]) != "" and int(sm["egg_duration_sec"]) > 0 and int(sm["egg_marks"]) == 0, "real: third win -> egg (%s)" % [sm])
	var txt: String = C.state_text(last)
	_check(txt.contains(Loc.t("room.coop.reward.tier." + str(sm["egg_tier"]))) and txt.contains("3/3"), "real: egg text (%s)" % txt)


func _test_texts_and_errors() -> void:
	for code in ["invalid_difficulty", "not_host", "mode_unavailable", "invalid_team", "claim_not_found", "store_unavailable", "version_mismatch"]:
		_check(AppErrors.is_known(code), "error code %s has texts" % code)
	_check(not AppErrors.CODES.has("invalid_stage"), "v4 invalid_stage removed")
	var keys := ["room.mode.coop_pve", "room.mode.coop_pve.hint", "room.mode.coop_pve.unsupported", "room.title.coop_pve", "room.coop.select_title", "room.coop.select_hint",
		"room.coop.odds_hint", "room.coop.difficulty.easy", "room.coop.difficulty.normal", "room.coop.difficulty.hard", "room.coop.difficulty.unknown",
		"room.coop.difficulty.easy.hint", "room.coop.difficulty.normal.hint", "room.coop.difficulty.hard.hint", "room.coop.difficulty.current",
		"room.coop.difficulty_line", "room.coop.encounter_random", "room.coop.encounter_on_ready", "room.coop.encounter_next", "room.coop.continue", "room.coop.next.waiting_friend", "banner.coop_waiting_continue", "banner.coop_partner_continue", "room.coop.encounter", "room.coop.encounter_terrain", "room.coop.encounter_title",
		"room.coop.random_opponent", "room.coop.rule_reward", "room.coop.difficulty_host_hint", "room.coop.difficulty_guest_hint",
		"room.coop.difficulty_changing", "room.coop.difficulty_failed", "room.coop.reward.progress", "room.coop.reward.egg",
		"room.coop.reward.tier.common", "room.coop.reward.tier.uncommon", "room.coop.reward.tier.rare", "room.coop.reward.tier.unknown"]
	for lang in ["en", "zh_CN"]:
		Loc.set_locale(lang)
		for st in ["settling", "settled", "already", "retry", "lost", "forfeit", "ineligible", "unavailable", "aborted"]:
			_check(Loc.has_key("room.coop.reward." + st), "%s reward text %s" % [lang, st])
		var tbl: Dictionary = Loc.table(lang)
		for k in keys:
			_check(tbl.has(k), "%s has %s" % [lang, k])
		for k in tbl:
			var ks := str(k)
			if (ks.begins_with("room.coop") or ks.begins_with("room.mode.coop")) and not ks.begins_with("room.coop.reward."):
				_check(not ks.contains("stage") and not ks.contains("elig") and not ks.contains("requires"), "%s: no stage / eligibility key left (%s)" % [lang, ks])
	Loc.set_locale("en")
	# A server-side error at creation is explained without its raw code
	for code in ["invalid_difficulty", "mode_unavailable", "invalid_team"]:
		var api := FakeApi.new()
		api.result = _err(code, 400)
		var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
		remote.start_create_coop("normal", TEAM)
		var info := AppErrors.describe(str(remote.error_code))
		_check(remote.phase == "error" and remote.error_code == code and str(info["title"]) != code and not str(info["message"]).contains(code), "%s -> localized error page (%s)" % [code, info])
		if code != "mode_unavailable":
			_check(remote.can_recreate(), "%s offers re-create" % code)
