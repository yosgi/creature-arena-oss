extends SceneTree

# 应用层会话与屏幕的 headless 测试（不依赖真实服务器）：
# - solo_session：真实战斗核心跑若干秒；mock sim 验证出牌 / 重赛 / 离开。
# - remote_session：创建 / 加入 / 恢复流程、凭证与地址改写、快照 → load_snapshot、事件转发（丢弃镜像自身事件）、
#   card_play_requested → play_card 消息、出牌拒绝反馈（规则层 / 协议层 / 超时作废，与服务端 card_rejected 去重）、
#   断线横幅、离开、席位被另一标签页顶替（4000）。
# - battle_screen：guest 视角翻转、远程模式、HUD 信号接线（mock 画面 / HUD）。
# - room_screen / menu_screen：错误码 → 错误页文案、大厅席位与准备、菜单两个入口。
# 运行：godot --headless --path . -s res://tests/test_app_sessions.gd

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

const TOKEN := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"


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


# 房间 API 替身：同步回调预设结果，记录调用
class FakeApi extends RefCounted:
	var calls: Array = []
	var result: Dictionary = {}

	func create_room(cb: Callable) -> void:
		calls.append(["create"])
		cb.call(result)

	func join_room(token: String, cb: Callable) -> void:
		calls.append(["join", token])
		cb.call(result)

	func leave_room(room_id: String, _token: String, _cb: Callable) -> void:
		calls.append(["leave", room_id])


# Web 桥替身：假装运行在浏览器里
class FakeBridge extends RefCounted:
	signal copy_finished(ok: bool)
	signal share_finished(ok: bool)
	var storage: Dictionary = {}
	var path := "/join/" + "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var replaced: Array = []
	var copied: Array = []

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


# 远程镜像 / 单人用的 sim 替身
class MockSim extends RefCounted:
	var loaded: Array = []
	var played: Array = []
	var advanced := 0.0
	var tick := 0
	var elapsed := 0.0
	var is_over := false
	var pending_events: Array = [{"type": "mirror_noise", "time": 0.0, "tick": 0}]

	func load_snapshot(snap: Dictionary) -> void:
		loaded.append(snap)
		tick = int(snap.get("tick", 0))
		elapsed = float(snap.get("elapsed", 0.0))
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
	# 断言按英文词表比较；语言切换另有 test_app_settings.gd 覆盖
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
	# 音频服务器在混音线程里回收已停止的播放实例：留一点时间，避免退出时报资源仍在使用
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


# ---------------------------------------------------------------- 单人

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


# ---------------------------------------------------------------- 远程

func _make_remote(api: FakeApi, bridge: FakeBridge) -> RefCounted:
	transports.clear()
	mirrors.clear()
	var socket = BattleSocket.new()
	socket.backoff_jitter = 0.0
	socket.transport_factory = func() -> RefCounted:
		var t := FakeTransport.new()
		transports.append(t)
		return t
	var factory := func() -> RefCounted:
		var m := MockSim.new()
		mirrors.append(m)
		return m
	return RemoteSession.new(api, socket, bridge, "http://localhost:8080", 1, factory)


func _cur() -> FakeTransport:
	return transports[-1]


func _room(state: String, extra: Dictionary = {}) -> Dictionary:
	var r := {"room_id": "r1", "state": state, "protocol_version": 1,
		"seats": {"host": {"joined": true, "connected": true, "ready": false, "side": "player", "pauses_used": 0},
			"guest": {"joined": state != "waiting_for_guest", "connected": state != "waiting_for_guest", "ready": false, "side": "opponent", "pauses_used": 0}},
		"paused": false, "pause_seat": "", "grace_left": 0, "result": {}, "rematch": {"host": false, "guest": false}}
	r.merge(extra, true)
	return r


func _welcome(remote: RefCounted, seat: String, room: Dictionary, last_seq: int = 0) -> void:
	_cur().ready_state = 1
	remote.update(0.016)
	_cur().push({"t": "welcome", "seat": seat, "side": AppSettings.side_for_seat(seat), "last_seq": last_seq, "room": room})
	remote.update(0.016)


func _test_remote_create_flow() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	bridge.path = "/"
	api.result = {"ok": true, "status": 201, "error": "", "message": "", "data": {"room_id": "r1", "seat": "host", "side": "player",
		"session_token": "host-secret", "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "wss://arena.test/ws", "protocol_version": 1}}
	var remote := _make_remote(api, bridge)
	var phases: Array = []
	remote.phase_changed.connect(func(p: String) -> void: phases.append(p))
	remote.start_create()
	_check(api.calls == [["create"]], "create_room called")
	_check(transports.size() == 1 and _cur().url == "wss://arena.test/ws", "socket opened with ws_url from response")
	var stored := AppSettings.load_credentials(bridge)
	_check(str(stored.get("session_token", "")) == "host-secret" and str(stored.get("seat", "")) == "host", "host credentials stored in sessionStorage")
	_check(not bridge.storage.values().any(func(v) -> bool: return str(v).contains(TOKEN)), "invite token not persisted")
	_check(remote.get_invite_url() == "https://arena.test/join/" + TOKEN, "invite url uses page origin")
	_welcome(remote, "host", _room("waiting_for_guest"))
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
	# 开战：start + snapshot → battle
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
	_cur().push({"t": "events", "tick": 6, "events": [{"type": "projectile_launched", "tick": 6}, {"type": "unit_damaged", "tick": 6}]})
	_cur().push({"t": "snapshot", "tick": 7, "state": {"tick": 7}})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(evs.size() == 2 and str(evs[0]["type"]) == "projectile_launched", "server events forwarded in order")
	_check(mirror.loaded.size() == 2 and mirrors.size() == 1, "later snapshots reuse the same mirror")
	# 结束 → 重赛投票
	_cur().push({"t": "room", "room": _room("finished", {"result": {"winner_side": "player", "winner_seat": "host", "reason": "knockout"}})})
	remote.update(0.016)
	remote.rematch()
	_check(_cur().sent_of_type("rematch").size() == 1, "rematch intent sent")
	_cur().push({"t": "room", "room": _room("finished", {"rematch": {"host": true, "guest": false}})})
	remote.update(0.016)
	_check(remote.get_banner() == Loc.t("banner.waiting_rematch") and remote.get_banner_key() == "banner.waiting_rematch", "rematch vote banner")
	var replaced := [0]
	remote.sim_changed.connect(func() -> void: replaced[0] += 1)
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 1, "state": {"tick": 1}})
	remote.update(0.016)
	_check(mirrors.size() == 2 and remote.sim == mirrors[1] and replaced[0] == 1, "rematch start -> new mirror + sim_changed")
	# 离开
	var ended := [0]
	remote.ended.connect(func() -> void: ended[0] += 1)
	remote.leave()
	_check(_cur().sent_of_type("leave").size() == 1, "WS leave sent")
	_check(api.calls.has(["leave", "r1"]), "HTTP leave sent as fallback")
	_check(AppSettings.load_credentials(bridge).is_empty(), "credentials cleared on leave")
	_check(ended[0] == 1 and remote.phase == "ended", "leave -> ended")


func _test_remote_guest_battle() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	api.result = {"ok": true, "status": 200, "error": "", "message": "", "data": {"room_id": "r2", "seat": "guest", "side": "opponent",
		"session_token": "guest-secret", "ws_url": "ws://localhost:8081", "protocol_version": 1}}
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	_check(api.calls == [["join", TOKEN]], "join_room called with invite token")
	_check(str(AppSettings.load_credentials(bridge).get("seat", "")) == "guest", "guest credentials stored before address reset")
	_check(bridge.replaced == ["/"], "address replaced with / after join")
	_check(remote.viewer_side == "opponent" and remote.get_invite_url() == "", "guest views as opponent, no invite link")
	_welcome(remote, "guest", _room("playing"))
	_check(remote.phase == "lobby", "playing room waits for snapshot")
	_cur().push({"t": "snapshot", "tick": 30, "state": {"tick": 30, "elapsed": 1.0}})
	remote.update(0.016)
	_check(remote.phase == "battle", "snapshot -> battle")
	# 出牌 → play_card 消息
	remote.play_card("opponent_c4", {"point": Vector2(240.0, 100.0)})
	var plays := _cur().sent_of_type("play_card")
	_check(plays.size() == 1, "play_card message sent")
	var msg: Dictionary = plays[0]
	_check(int(msg["seq"]) == 1 and str(msg["card_id"]) == "opponent_c4", "play_card seq/card_id")
	_check((msg["target"] as Dictionary)["point"] is Vector2 and ((msg["target"] as Dictionary)["point"] as Vector2).is_equal_approx(Vector2(240, 100)), "play_card target point in world coordinates")
	# 规则层拒绝：服务端只回 ack ok:false（不发 card_rejected 事件）→ 本地合成 card_rejected
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "insufficient_pokeballs"})
	remote.update(0.016)
	var rule_evs: Array = remote.drain_events()
	_check(rule_evs.size() == 1 and str(rule_evs[0]["type"]) == "card_rejected" and str(rule_evs[0]["reason"]) == "insufficient_pokeballs" and str(rule_evs[0]["card_id"]) == "opponent_c4" and str(rule_evs[0]["side"]) == "opponent", "rule-level ack rejection -> local card_rejected event")
	# 协议层拒绝（暂停中）→ 合成 card_rejected 事件
	remote.play_card("opponent_c5", {})
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "paused"})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(evs.size() == 1 and str(evs[0]["type"]) == "card_rejected" and str(evs[0]["reason"]) == "paused" and str(evs[0]["card_id"]) == "opponent_c5" and str(evs[0]["side"]) == "opponent", "protocol rejection -> local card_rejected event")
	# 对方断线：横幅带宽限倒计时
	_cur().push({"t": "paused", "seat": "host", "grace_left": 30.0})
	remote.update(0.016)
	_check(remote.get_banner() == Loc.t("banner.opponent_disconnected_grace", {"seconds": 30}) and remote.get_banner().contains("30"), "opponent disconnect banner with grace (%s)" % remote.get_banner())
	remote.update(5.0)
	_check(remote.get_banner() == Loc.t("banner.opponent_disconnected_grace", {"seconds": 25}), "grace counts down (%s)" % remote.get_banner())
	_cur().push({"t": "resumed"})
	remote.update(0.016)
	_check(remote.get_banner() == "", "resumed clears banner")
	# 自己断线：RECONNECTING
	_cur().ready_state = 3
	remote.update(0.016)
	_check(remote.get_banner_key() == "banner.reconnecting" and remote.get_banner() == Loc.t("banner.reconnecting"), "own disconnect -> RECONNECTING banner")
	remote.play_card("opponent_c6", {})
	var local_evs: Array = remote.drain_events()
	_check(local_evs.size() == 1 and str(local_evs[0]["reason"]) == "disconnected", "play while offline rejected locally")
	remote.update(1.0)
	_welcome(remote, "guest", _room("playing"), 2)
	_check(remote.get_banner_key() == "banner.syncing", "waiting for resync snapshot")
	# 服务端在重连时补发 start + snapshot：同一局，不重建镜像
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 90, "state": {"tick": 90}})
	remote.update(0.016)
	_check(remote.get_banner() == "" and mirrors.size() == 1 and (mirrors[0] as MockSim).loaded.size() == 2, "resync snapshot loaded into the same mirror")
	remote.play_card("opponent_c7", {})
	_check(int(_cur().sent_of_type("play_card")[-1]["seq"]) == 3, "seq continues after reconnect")
	# 致命错误 → 错误页、凭证清除
	var failed: Array = []
	remote.failed.connect(func(code: String, _m: String) -> void: failed.append(code))
	_cur().push({"t": "error", "code": "room_closed", "message": "closed"})
	remote.update(0.016)
	_check(failed == ["room_closed"] and remote.phase == "error", "fatal WS error -> error phase")
	_check(AppSettings.load_credentials(bridge).is_empty(), "dead seat credentials cleared")


func _test_remote_join_errors() -> void:
	for pair in [["invite_not_found", true], ["room_full", true], ["room_closed", true], ["version_mismatch", true], ["network_error", false], ["rate_limited", false]]:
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
	var creds := {"room_id": "r3", "seat": "host", "session_token": "tok3", "ws_url": "ws://localhost:8081"}
	AppSettings.save_credentials(bridge, creds)
	var remote := _make_remote(api, bridge)
	remote.start_resume(AppSettings.load_credentials(bridge))
	_check(api.calls.is_empty() and transports.size() == 1, "resume goes straight to WS without HTTP")
	_cur().ready_state = 1
	remote.update(0.016)
	var hello: Dictionary = Serde.from_json(_cur().sent[0])
	_check(str(hello["t"]) == "hello" and str(hello["room_id"]) == "r3" and str(hello["session_token"]) == "tok3", "hello uses stored credentials")
	_cur().push({"t": "error", "code": "unauthorized", "message": ""})
	remote.update(0.016)
	_check(remote.phase == "error" and remote.error_code == "unauthorized", "expired seat -> error page")
	_check(AppSettings.load_credentials(bridge).is_empty(), "expired credentials cleared")


# ---------------------------------------------------------------- 屏幕

func _test_battle_screen() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	api.result = {"ok": true, "status": 200, "error": "", "message": "", "data": {"room_id": "r4", "seat": "guest", "side": "opponent",
		"session_token": "t4", "ws_url": "ws://localhost:8081", "protocol_version": 1}}
	var remote := _make_remote(api, bridge)
	remote.start_join(TOKEN)
	_welcome(remote, "guest", _room("playing"))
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
	_cur().push({"t": "paused", "seat": "host", "grace_left": 12.0})
	remote.update(0.016)
	_check(hud.banner == Loc.t("banner.opponent_disconnected_grace", {"seconds": 12}), "banner forwarded to hud (%s)" % hud.banner)
	hud.restart_requested.emit()
	_check(_cur().sent_of_type("rematch").size() == 1, "HUD restart -> rematch vote")
	hud.exit_requested.emit()
	_check(remote.phase == "ended" and _cur().sent_of_type("leave").size() == 1, "HUD exit -> leave")
	screen.queue_free()
	await process_frame

	# 单人：player 视角、非远程模式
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
	# 错误码 → 错误页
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

	# 大厅：席位、准备、复制链接
	var api2 := FakeApi.new()
	var bridge2 := FakeBridge.new()
	api2.result = {"ok": true, "status": 201, "error": "", "message": "", "data": {"room_id": "r5", "seat": "host", "side": "player",
		"session_token": "t5", "invite_token": TOKEN, "invite_path": "/join/" + TOKEN, "ws_url": "ws://localhost:8081", "protocol_version": 1}}
	var remote2 := _make_remote(api2, bridge2)
	var room_screen = RoomScreen.new()
	room_screen.setup(remote2, bridge2)
	root.add_child(room_screen)
	remote2.start_create()
	_check(room_screen.busy_box.visible and room_screen.status_label.text == Loc.t("room.busy", {"action": Loc.t("room.busy.creating")}), "busy view while connecting")
	_welcome(remote2, "host", _room("waiting_for_guest"))
	_check(room_screen.lobby_box.visible and room_screen.status_label.text == Loc.t("room.state.waiting"), "waiting page status")
	_check(room_screen.invite_panel.visible and room_screen.link_label.text == "https://arena.test/join/" + TOKEN, "invite link shown")
	_check(not room_screen.ready_button.visible, "no READY before guest joins")
	var guest_status: Label = room_screen.seat_rows["guest"]["status"]
	_check(guest_status.text == Loc.t("room.seat.empty"), "guest seat empty")
	room_screen.copy_button.pressed.emit()
	_check(bridge2.copied == ["https://arena.test/join/" + TOKEN] and room_screen.copy_result_label.text == Loc.t("room.link_copied"), "COPY LINK shows result")
	room_screen.share_button.pressed.emit()
	_check(room_screen.copy_result_label.text == Loc.t("room.share_cancelled"), "SHARE shows result")
	var joined := _room("both_joined")
	(joined["seats"] as Dictionary)["guest"]["ready"] = true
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
	(both["seats"] as Dictionary)["host"]["ready"] = true
	(both["seats"] as Dictionary)["guest"]["ready"] = true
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


# 进入对战（guest 视角）并返回会话
func _remote_in_battle(api: FakeApi, bridge: FakeBridge) -> RefCounted:
	bridge.path = "/"
	var creds := {"room_id": "r6", "seat": "guest", "session_token": "tok6", "ws_url": "ws://localhost:8081"}
	AppSettings.save_credentials(bridge, creds)
	var remote := _make_remote(api, bridge)
	remote.start_resume(AppSettings.load_credentials(bridge))
	_welcome(remote, "guest", _room("playing"))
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


# N4：任何 play_card 的 ack ok:false 都合成 card_rejected；同一 seq 只合成一次；与服务端同 card_id 的 card_rejected 去重。
func _test_remote_reject_feedback() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	_check(remote.phase == "battle", "in battle for reject tests")
	# 规则层拒绝 + 重复 ack（服务端缓存 ack 重发）→ 只提示一次
	remote.play_card("opponent_c1", {})
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "signature_cooldown"})
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "signature_cooldown"})
	remote.update(0.016)
	remote._on_ack(1, false, "signature_cooldown", "play_card")
	_check(_rejects(remote.drain_events()) == [["opponent_c1", "signature_cooldown"]], "one card_rejected per seq")
	_check(remote.last_reject_reason == "signature_cooldown", "last reject reason recorded")
	# ack ok:true → 无提示
	remote.play_card("opponent_c2", {})
	_cur().push({"t": "ack", "seq": 2, "ok": true, "reason": ""})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()).is_empty(), "accepted play -> no rejection")
	# 服务端先发 card_rejected 事件、ack 后到 → 只转发服务端事件
	remote.play_card("opponent_c3", {})
	_cur().push({"t": "events", "tick": 31, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c3", "reason": "unit_busy"}]})
	_cur().push({"t": "ack", "seq": 3, "ok": false, "reason": "unit_busy"})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c3", "unit_busy"]], "server card_rejected first -> ack does not duplicate it")
	# ack 先到、服务端 card_rejected 后到（同一帧或下一帧）→ 只保留本地合成的一条
	remote.play_card("opponent_c4", {})
	_cur().push({"t": "ack", "seq": 4, "ok": false, "reason": "invalid_target"})
	remote.update(0.016)
	_cur().push({"t": "events", "tick": 32, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c4", "reason": "invalid_target"}, {"type": "unit_damaged", "tick": 32}]})
	remote.update(0.016)
	var evs: Array = remote.drain_events()
	_check(_rejects(evs) == [["opponent_c4", "invalid_target"]] and evs.size() == 2, "ack first -> later server card_rejected suppressed, other events kept")
	# 去重有时间窗口：很久以后同一张卡再被服务端拒绝，照常提示
	remote.update(remote.REJECT_DEDUPE_SECONDS + 1.0)
	_cur().push({"t": "events", "tick": 90, "events": [{"type": "card_rejected", "side": "opponent", "card_id": "opponent_c4", "reason": "card_not_in_hand"}]})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c4", "card_not_in_hand"]], "dedupe window expires")
	# 协议层原因同样合成
	remote.play_card("opponent_c5", {})
	_cur().push({"t": "ack", "seq": 5, "ok": false, "reason": "stale_seq"})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()) == [["opponent_c5", "stale_seq"]], "protocol-level rejection still synthesized")


# N7：出牌超时 / 被限流 → 作废并合成 card_rejected(timeout)；迟到的 ack 不二次提示；不重发。
func _test_remote_play_card_timeout() -> void:
	var remote := _remote_in_battle(FakeApi.new(), FakeBridge.new())
	remote.play_card("opponent_c1", {})
	remote.update(1.0)
	_check(_rejects(remote.drain_events()).is_empty(), "no feedback before 1.5s")
	remote.update(0.6)
	_check(_rejects(remote.drain_events()) == [["opponent_c1", "timeout"]], "unacked play_card -> card_rejected(timeout) after 1.5s")
	remote.update(3.5)
	_check(_cur().sent_of_type("play_card").size() == 1, "voided play_card never resent")
	# 服务端其实执行了：ack ok:true 迟到 → 以服务端为准，不再提示；快照修正手牌
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	_cur().push({"t": "snapshot", "tick": 40, "state": {"tick": 40, "elapsed": 2.0}})
	remote.update(0.016)
	_check(_rejects(remote.drain_events()).is_empty(), "late ok ack after timeout -> no second feedback")
	_check((remote.sim as MockSim).loaded.size() == 2, "following snapshot loaded to correct the UI")
	# 被限流：立即作废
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


# N5：同一凭证被复制的标签页使用 → 服务端 4000 关闭旧连接 → 错误页 OPENED IN ANOTHER TAB，不重连；
# 回菜单只清本标签页 sessionStorage，不发 WS / HTTP leave（不得让另一标签页弃权）。
func _test_remote_session_replaced() -> void:
	var api := FakeApi.new()
	var bridge := FakeBridge.new()
	var remote := _remote_in_battle(api, bridge)
	# "复制标签页"：另一个标签页的 sessionStorage 是同一凭证的副本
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
	remote.update(60.0)
	_check(transports.size() == 1, "no reconnect after replaced")
	_check(screen.error_box.visible and screen.error_title_label.text == Loc.t("error.session_replaced.title"), "error page shows OPENED IN ANOTHER TAB (%s)" % screen.error_title_label.text)
	_check(screen.menu_button.text == Loc.t("error_page.back_to_menu"), "error page offers BACK TO MENU")
	var menu := [0]
	screen.menu_requested.connect(func() -> void: menu[0] += 1)
	screen.menu_button.pressed.emit()
	_check(menu[0] == 1, "BACK TO MENU requested")
	remote.dispose()
	# 即使走 leave()（如 HUD 退出），也不得以该席位发 leave
	var remote2 := _remote_in_battle(api, FakeBridge.new())
	var ended := [0]
	remote2.ended.connect(func() -> void: ended[0] += 1)
	_cur().close_code = 4000
	_cur().ready_state = 3
	remote2.update(0.016)
	remote2.leave()
	_check(ended[0] == 1 and remote2.phase == "ended", "leave after replaced still returns to menu")
	_check(not api.calls.has(["leave", "r6"]), "no HTTP leave for a seat owned by another tab")
	_check(_cur().sent_of_type("leave").is_empty(), "no WS leave for a seat owned by another tab")
	screen.queue_free()
	await process_frame


# ---------------------------------------------------------------- v3：HUD 新信号、音效、语言切换

func _new_sfx() -> Node:
	var sfx = SfxPlayer.new()
	sfx.unlocked = true
	root.add_child(sfx)
	return sfx


# HUD ui_sound → 播放层；settings_requested → 战斗屏转发（由 app_main 弹设置层）；战斗事件 → play_event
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
	# 单人出牌产生 card_played（MockSim）→ 同帧分发并播放出牌音
	hud.card_play_requested.emit("player_c1", {})
	_check(str(sfx.history[-1][0]) == "card_play", "dispatched card_played plays card_play (%s)" % [sfx.history])
	_check(hud.events.size() >= 1 and str(hud.events[-1].get("type", "")) == "card_played", "event still dispatched to HUD")
	screen.queue_free()
	sfx.queue_free()
	await process_frame


# 断线重连：同步快照前的 events 被丢弃（不转发、不发声）；快照后迟到的旧事件只更新画面不补播声音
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
	# 正常：当前时间的事件发声
	_cur().push({"t": "events", "tick": 31, "events": [{"type": "barrel_landed", "barrel_id": "b1", "time": 1.0, "tick": 31}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(sfx.history.size() == 1 and str(sfx.history[0][0]) == "barrel_land", "live event plays its sound")
	# 断线 → 重连，快照前收到的事件（服务端补发 / 旧连接残留）不转发
	_cur().ready_state = 3
	remote.update(0.016)
	remote.update(1.0)
	_welcome(remote, "guest", _room("playing"), 0)
	_check(_cur().inbox.is_empty(), "reconnected")
	_cur().push({"t": "events", "tick": 40, "events": [{"type": "signature_resolved", "side": "player", "hit_ids": ["opponent_0"], "time": 1.3, "tick": 40}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(hud.events.size() == 1 and sfx.history.size() == 1, "events before resync snapshot are dropped (no replay)")
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "snapshot", "tick": 270, "state": {"tick": 270, "elapsed": 9.0}})
	# 快照之后：一条迟到的旧事件（时间远早于快照）与一条当前事件
	_cur().push({"t": "events", "tick": 41, "events": [{"type": "barrel_broken", "barrel_id": "b1", "side": "player", "time": 1.4, "tick": 41}]})
	_cur().push({"t": "events", "tick": 271, "events": [{"type": "evolved", "side": "player", "unit_id": "player_0", "time": 9.0, "tick": 271}]})
	remote.update(0.016)
	screen._dispatch_events()
	_check(hud.events.size() == 3, "post-snapshot events still reach the HUD (%d)" % hud.events.size())
	var ids: Array = []
	for h in sfx.history:
		ids.append(str(h[0]))
	_check(ids == ["barrel_land", "evolution"], "stale event not replayed, fresh event played (%s)" % [ids])
	screen.queue_free()
	sfx.queue_free()
	await process_frame


# 切换语言：只改本地文案；会话阶段、镜像 sim、席位凭证、待确认出牌与网络消息都不受影响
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
	_cur().push({"t": "paused", "seat": "host", "grace_left": 20.0})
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
	_check(screen.title_label.text == "好友对战", "room screen refreshed in Chinese (%s)" % screen.title_label.text)
	for text in _cur().sent:
		_check(not text.contains("zh_CN") and not text.contains("locale") and not text.contains("language"), "no locale in network messages")
	# 待确认的出牌不受影响：ack 仍按 seq 匹配
	_cur().push({"t": "ack", "seq": 1, "ok": false, "reason": "insufficient_pokeballs"})
	remote.update(0.016)
	var evs := _rejects(remote.drain_events())
	_check(evs == [["opponent_c1", "insufficient_pokeballs"]], "pending play still resolved after switch (%s)" % [evs])
	Loc.set_locale("en")
	_check(screen.title_label.text == Loc.t("room.title"), "room screen back to English")
	screen.queue_free()
	battle.queue_free()
	await process_frame


# v3 快照经网络编码后由远程镜像（真实 BattleSim，不推进）还原：镜像再导出的快照与服务端快照一致，
# 且包含 v3 字段（伙伴、木桶、进化阶段、职业、状态）。
func _test_remote_mirror_v3_snapshot() -> void:
	var config = BattleConfig.load_default()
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
	remote.start_resume({"room_id": "r9", "seat": "guest", "session_token": "tok9", "ws_url": "ws://localhost:8081"})
	_welcome(remote, "guest", _room("playing"))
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
	# 镜像的出牌预判与服务端一致
	for card in server_sim.get_hand("opponent"):
		var cid: String = str((card as Dictionary).get("card_id", ""))
		var a: Dictionary = server_sim.can_play_card("opponent", cid, {})
		var b: Dictionary = remote.sim.can_play_card("opponent", cid, {})
		_check(bool(a.get("ok", false)) == bool(b.get("ok", false)) and str(a.get("reason", "")) == str(b.get("reason", "")), "mirror can_play_card matches server for %s (%s / %s)" % [cid, a, b])
	remote.dispose()
