extends SceneTree

# 协议 v4 双人合作剧情（房间客户端）的 headless 测试（假传输 / 假 API / 假进度服务，不依赖真实服务器）：
# - 模式入口三项（1v1 好友对战 / 2v2 四人对战 / 双人合作剧情）；协议 < 4 时合作入口禁用；选合作 → 合作选关页。
# - 合作选关：按本机进度（coop_eligible）列出关卡，不满足前置写明原因并禁用；缺少 coop_eligible 时降级并标注；
#   选关建房带 stage_id + 本机队伍；加入带本机队伍。
# - 大厅：关卡名、两名真人与两个 AI 席位、队伍、准备与 eligible；本机不满足 → 不能准备并自动上报 eligible:false；
#   ready 带 eligible；队友不满足 → 房主看到原因与"改选关卡"（set_stage；被拒时"离开并重新开房"）。
# - 结算：start 的 claim_token 交给进度服务暂存；coop_result → settle_coop 只结算一次 → ack → 删除暂存；
#   写入失败可重试；断线判负 / 败北不发奖（仍 ack）；1v1 / 2v2 不调用 settle_coop；启动补领；
#   claim_token 不出现在 URL / 日志 / sessionStorage / 恢复票据记录 / 发往服务器的 WS 消息中。
# - 战斗：合作关卡条、AI 名称、奖励面板（重试按钮）；本席位全灭 → "队友仍在作战"横幅；match_seq 换局清除上一局凭据。
# 运行：godot --headless --path . -s res://tests/test_app_coop.gd

const Serde := preload("res://scripts/net/serde.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const AppMain := preload("res://scripts/app/app_main.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const NOW := 1_800_000_000.0
const INVITE := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const TICKET := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
const CLAIM := "c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1c1a1"
const CLAIM2 := "d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2d2"
const TEAM := ["bulbasaur", "charmander", "squirtle"]
const FRIEND_TEAM := ["pikachu", "eevee", "meowth"]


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
	var coop_results: Dictionary = {}   # claim_token -> 响应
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


# 进度服务替身（无 coop_eligible：验证降级）
class FakeProgressBase extends RefCounted:
	var stages: Array[String] = ["stage_01", "stage_02", "stage_03"]
	var cleared: Dictionary = {"stage_01": true}
	var requires: Dictionary = {"stage_01": [], "stage_02": ["stage_01"], "stage_03": ["stage_02"]}
	var team: Array = ["bulbasaur", "charmander", "squirtle"]
	var settle_calls: Array = []
	var settle_fail := 0
	var settled: Dictionary = {}
	var stashed: Array = []
	var dropped: Array = []
	var pending: Array = []

	func stage_ids() -> Array[String]:
		return stages

	func missing_requires(stage_id: String) -> Array:
		var out: Array = []
		for r in requires.get(stage_id, []):
			if not cleared.has(r):
				out.append(r)
		return out

	func stage_state(stage_id: String) -> String:
		if cleared.has(stage_id):
			return "cleared"
		return "available" if missing_requires(stage_id).is_empty() else "locked"

	func stage_info(stage_id: String) -> Dictionary:
		return {"id": stage_id, "name_key": "progress.stage.%s.name" % stage_id}

	func get_team() -> Array:
		return team.duplicate()

	func family_display_name(f: String) -> String:
		return f.capitalize()

	# 形状同 progress_service.settle_coop
	func settle_coop(result: Dictionary) -> Dictionary:
		settle_calls.append(result.duplicate(true))
		if settle_fail > 0:
			settle_fail -= 1
			return {"ok": false, "rewards": [], "error": "write_failed", "retryable": true}
		var bid := str(result.get("battle_id", ""))
		if settled.has(bid):
			return {"ok": true, "rewards": [], "error": "", "already_settled": true, "first_clear": false, "mark_gained": false, "egg": {}, "reason": ""}
		settled[bid] = true
		return {"ok": true, "rewards": [{"source_id": "stage:stage_02:first_clear", "mark": 1, "egg": {}}], "error": "", "already_settled": false,
			"first_clear": true, "mark_gained": true, "egg_marks": 1, "egg": {}, "reason": ""}

	func remember_coop_claim(rec: Dictionary) -> Dictionary:
		stashed.append(rec.duplicate(true))
		var r := rec.duplicate(true)
		r["settled"] = false
		pending.append(r)
		return {"ok": true, "error": ""}

	func pending_coop_claims() -> Array:
		return pending.duplicate(true)

	func ack_coop_claim(token: String) -> Dictionary:
		dropped.append(token)
		pending = pending.filter(func(r) -> bool: return str((r as Dictionary).get("claim_token", "")) != token)
		return {"ok": true, "error": ""}


class FakeProgress extends FakeProgressBase:
	var elig_override: Dictionary = {}   # stage_id -> 返回值

	func coop_eligible(stage_id: String) -> Variant:
		if elig_override.has(stage_id):
			return elig_override[stage_id]
		var miss := missing_requires(stage_id)
		return {"eligible": miss.is_empty(), "reason": "" if miss.is_empty() else "missing_requires", "missing": miss}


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
	await _test_coop_select_page()
	await _test_create_coop_from_app()
	await _test_lobby_host_view()
	_test_guest_join_not_eligible()
	_test_ready_carries_eligible()
	await _test_restage()
	_test_coop_result_settles_once()
	_test_settle_retry()
	_test_forfeit_no_reward()
	_test_pvp_ignores_coop_result()
	await _test_startup_reclaim()
	_test_claim_token_privacy()
	await _test_battle_ui_and_spectate()
	_test_match_seq_new_match()
	_test_real_shape_eligibility()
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


# ---------------------------------------------------------------- 辅助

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
	var remote = RemoteSession.new(api, _new_fake_socket(), bridge, "http://localhost:8080", 4, factory)
	remote.clock_unix = func() -> float: return NOW
	remote.progress = progress
	return remote


func _cur() -> FakeTransport:
	return transports[-1]


func _ok(data: Dictionary, status: int = 200) -> Dictionary:
	var d := data.duplicate(true)
	d["protocol_version"] = 4
	return {"ok": true, "status": status, "error": "", "message": "", "data": d}


func _err(code: String, status: int = 0) -> Dictionary:
	return {"ok": false, "status": status, "error": code, "message": "", "data": {}}


# 合作 RoomState：真人 s0 / s1（A 队）+ AI 伪席位 b1 / b2（bot: true，按 server/room.gd）
func _coop_room(state: String, extra_seats: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	var waiting := state == "waiting_for_guest"
	var seats := {
		"s0": {"joined": true, "connected": true, "ready": false, "side": "a1", "team": "A", "is_host": true, "pauses_used": 0, "bot": false, "eligible": false, "roster": TEAM.duplicate()},
		"s1": {"joined": not waiting, "connected": not waiting, "ready": false, "side": "a2", "team": "A", "is_host": false, "pauses_used": 0, "bot": false, "eligible": false, "roster": [] if waiting else FRIEND_TEAM.duplicate()},
		"b1": {"joined": true, "connected": true, "ready": true, "side": "b1", "team": "B", "is_host": false, "pauses_used": 0, "bot": true, "eligible": true, "roster": ["rattata", "pidgey", "spearow"], "profile": "default"},
		"b2": {"joined": true, "connected": true, "ready": true, "side": "b2", "team": "B", "is_host": false, "pauses_used": 0, "bot": true, "eligible": true, "roster": ["zubat", "ekans", "sandshrew"], "profile": "default"},
	}
	for k in extra_seats:
		(seats[k] as Dictionary).merge(extra_seats[k], true)
	var r := {"room_id": "rc", "mode": "coop_story", "state": state, "protocol_version": 4, "stage_id": "stage_02", "match_seq": 0,
		"seats": seats, "paused": false, "pause_seat": "", "grace_left": 0, "result": {}, "rematch": {"s0": false, "s1": false}, "draining": false}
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


func _create_ok(seat: String = "s0") -> Dictionary:
	return _ok({"room_id": "rc", "mode": "coop_story", "seat": seat, "side": "a1" if seat == "s0" else "a2", "team": "A", "stage_id": "stage_02",
		"roster": TEAM.duplicate(), "session_token": "sess-" + seat, "resume_ticket": TICKET, "invite_token": INVITE, "invite_path": "/join/" + INVITE, "ws_url": "wss://arena.test/ws"}, 201)


# 合作房主进入对战（mock 镜像），返回会话
func _coop_host_in_battle(api: FakeApi, bridge: FakeBridge, progress) -> RefCounted:
	api.result = _create_ok()
	var remote := _make_remote(api, bridge, progress)
	remote.start_create_coop("stage_02", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined"))
	_push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30, "mode": "coop_story", "match_seq": 1,
		"stage_id": "stage_02", "battle_id": "bat1", "claim_token": CLAIM}, remote)
	_push({"t": "snapshot", "tick": 10, "state": {"tick": 10, "elapsed": 0.3}}, remote)
	return remote


func _result(winner_team: String, reason: String, battle_id: String = "bat1", seat: String = "s0", extra: Dictionary = {}) -> Dictionary:
	var r := {"room_id": "rc", "stage_id": "stage_02", "battle_id": battle_id, "match_seq": 1, "winner_team": winner_team, "seat": seat,
		"side": "a1", "reason": reason, "battle_reason": reason, "eligible": true, "rewardable": winner_team == "A" and (reason == "knockout" or reason == "time_limit"),
		"finished_at_utc": "2027-01-15T08:00:00Z"}
	r.merge(extra, true)
	return r


# ---------------------------------------------------------------- 请求体

func _test_api_bodies() -> void:
	var body := RoomApi.build_create_body(4, "coop_story", {"stage_id": "stage_02", "team": TEAM.duplicate()})
	_check(body == {"protocol_version": 4, "mode": "coop_story", "stage_id": "stage_02", "team": TEAM}, "coop create body carries stage_id + team (%s)" % [body])
	_check(RoomApi.build_create_body(4, "1v1") == {"protocol_version": 4, "mode": "1v1"}, "1v1 create body unchanged")
	_check(AppSettings.normalize_coop_team(["a", "b", "a"]).is_empty() and AppSettings.normalize_coop_team(["a", "b"]).is_empty() and AppSettings.normalize_coop_team(TEAM) == TEAM, "coop team: 3 distinct ids")
	_check(AppSettings.side_for_seat("s1", "coop_story") == "a2" and AppSettings.team_for_seat("s1", "coop_story") == "A", "coop s1 -> a2 / A (not b1)")
	_check(AppSettings.claim_token_of(CLAIM) == CLAIM and AppSettings.claim_token_of("bad token!") == "" and AppSettings.claim_token_of(5) == "", "claim token shape check")


# ---------------------------------------------------------------- 模式入口

func _test_mode_entries() -> void:
	var screen = RoomScreen.new()
	screen.setup(null, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	var ids: Array = screen.mode_buttons.keys()
	_check(ids == ["1v1", "2v2", "coop_story"], "three mode entries in order (%s)" % [ids])
	var titles: Array = []
	for m in ids:
		titles.append((screen._mode_labels[m][0] as Label).text)
	_check(titles == [Loc.t("room.mode.1v1"), Loc.t("room.mode.2v2"), Loc.t("room.mode.coop_story")], "entry titles")
	Loc.set_locale("zh_CN")
	var zh: Array = []
	for m in ids:
		zh.append((screen._mode_labels[m][0] as Label).text)
	_check(zh == ["1v1 好友对战", "2v2 四人对战", "双人合作剧情"], "entries in Chinese (%s)" % [zh])
	Loc.set_locale("en")
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0 and col.size.x <= 720.0, "mode select fits 720x1280 (%s)" % col.size)
	var chosen: Array = []
	screen.mode_chosen.connect(func(m: String) -> void: chosen.append(m))
	(screen.mode_buttons["coop_story"] as Button).pressed.emit()
	_check(chosen == ["coop_story"], "coop entry emits coop_story")
	screen.set_coop_supported(false)
	_check((screen.mode_buttons["coop_story"] as Button).disabled and (screen._mode_labels["coop_story"][1] as Label).text == Loc.t("room.mode.coop_story.unsupported"), "protocol < 4 disables co-op with a reason")
	screen.queue_free()
	await process_frame


# ---------------------------------------------------------------- 合作选关

func _stage_text(screen, sid: String) -> String:
	return (screen.coop_stage_buttons[sid] as Button).text


func _test_coop_select_page() -> void:
	var p := FakeProgress.new()
	var screen = RoomScreen.new()
	screen.setup(null, FakeBridge.new())
	screen.setup_coop_select(p)
	root.add_child(screen)
	await process_frame
	_check(screen.coop_box.visible and not screen.mode_box.visible, "coop select page shown")
	_check(screen.coop_stage_buttons.size() == 3, "all stages listed")
	_check(screen.coop_touch != null and screen.coop_touch.item_count() == 3, "stage list registered with touch_list (tap vs scroll)")
	screen.refresh()
	_check(screen.coop_touch.item_count() == 3, "list rebuild re-registers items without duplicates")
	_check(not (screen.coop_stage_buttons["stage_01"] as Button).disabled and _stage_text(screen, "stage_01").contains(Loc.t("room.coop.stage.cleared")), "cleared stage selectable")
	_check(not (screen.coop_stage_buttons["stage_02"] as Button).disabled and _stage_text(screen, "stage_02").contains(Loc.t("room.coop.stage.available")), "next stage selectable")
	var s3: Button = screen.coop_stage_buttons["stage_03"]
	var need := Loc.t("room.coop.reason.missing_requires", {"stages": Loc.t("progress.stage.stage_02.name")})
	_check(s3.disabled and s3.text.contains(need), "locked stage disabled with reason (%s)" % s3.text)
	_check(screen.coop_note_label.text.contains(Loc.t("room.coop.rule_local")) and not screen.coop_note_label.text.contains(Loc.t("room.coop.fallback_note")), "rule says 'by local progress', no fallback note")
	_check(screen.coop_team_label.text.contains("Bulbasaur") and screen.coop_team_label.text.contains("Squirtle"), "local team shown")
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0, "coop select fits 720x1280 (%s)" % col.size)
	var picked: Array = []
	screen.coop_stage_chosen.connect(func(s: String) -> void: picked.append(s))
	var back := [0]
	screen.mode_select_requested.connect(func() -> void: back[0] += 1)
	(screen.coop_stage_buttons["stage_02"] as Button).pressed.emit()
	screen.coop_back_button.pressed.emit()
	_check(picked == ["stage_02"] and back[0] == 1, "stage pick / back signals")
	screen.queue_free()
	# 降级：进度服务没有 coop_eligible → 已首通 + 下一关，并标注
	var pb := FakeProgressBase.new()
	var s2 = RoomScreen.new()
	s2.setup(null, FakeBridge.new())
	s2.setup_coop_select(pb)
	root.add_child(s2)
	await process_frame
	_check(not (s2.coop_stage_buttons["stage_02"] as Button).disabled and (s2.coop_stage_buttons["stage_03"] as Button).disabled, "fallback: cleared + next stage allowed")
	_check(s2.coop_note_label.text.contains(Loc.t("room.coop.fallback_note")), "fallback is labelled")
	# 队伍不完整 → 全部禁用并说明
	pb.team = ["bulbasaur"]
	s2.refresh()
	_check((s2.coop_stage_buttons["stage_01"] as Button).disabled and s2.coop_team_label.text == Loc.t("room.coop.reason.team_invalid"), "invalid local team blocks creation")
	s2.queue_free()
	# 无进度服务
	var s3s = RoomScreen.new()
	s3s.setup(null, FakeBridge.new())
	s3s.setup_coop_select(null)
	root.add_child(s3s)
	await process_frame
	_check(s3s.coop_stage_buttons.is_empty() and s3s.coop_team_label.text == Loc.t("room.coop.reason.progress_unavailable"), "no progress service -> explained")
	s3s.queue_free()
	await process_frame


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


func _test_create_coop_from_app() -> void:
	var bridge := FakeBridge.new()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var app := _make_app(bridge, api, p)
	await process_frame
	app.screen.friend_button.pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and not (app.screen.mode_buttons["coop_story"] as Button).disabled, "protocol 4: co-op entry enabled")
	(app.screen.mode_buttons["coop_story"] as Button).pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.coop_box.visible and api.calls.is_empty(), "co-op entry -> stage select, no room yet")
	api.result = _create_ok()
	(app.screen.coop_stage_buttons["stage_02"] as Button).pressed.emit()
	await process_frame
	_check(api.calls == [["create", "coop_story"]], "create request mode coop_story")
	_check(api.create_extra.size() == 1 and api.create_extra[0] == {"stage_id": "stage_02", "team": TEAM}, "create carries stage_id + local team (%s)" % [api.create_extra])
	_check(app.session != null and app.session.is_coop() and app.session.stage_id == "stage_02" and app.session.viewer_side == "a1", "coop session as a1")
	# 返回选关
	app.show_coop_select()
	await process_frame
	app.screen.coop_back_button.pressed.emit()
	await process_frame
	_check(app.screen.get_script() == RoomScreen and app.screen.mode_box.visible, "stage select back -> mode select")
	app.queue_free()
	await process_frame
	# 邀请链接加入：带本机队伍
	var b2 := FakeBridge.new()
	b2.path = "/join/" + INVITE
	var api2 := FakeApi.new()
	api2.result = _create_ok("s1")
	var app2 := _make_app(b2, api2, FakeProgress.new())
	await process_frame
	_check(api2.calls == [["join", INVITE]] and api2.join_teams == [TEAM], "join carries the local team (%s)" % [api2.join_teams])
	app2.queue_free()
	await process_frame


# ---------------------------------------------------------------- 大厅

func _row_text(screen, seat: String, part: String) -> String:
	return (screen.seat_rows[seat][part] as Label).text


func _test_lobby_host_view() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var p := FakeProgress.new()
	var remote := _make_remote(api, FakeBridge.new(), p)
	remote.start_create_coop("stage_02", TEAM)
	_welcome(remote, "s0", _coop_room("waiting_for_guest"))
	# 进入大厅即上报本机资格（ready:false + eligible:true）
	var rd := _cur().sent_of_type("ready")
	_check(rd.size() == 1 and not bool(rd[0]["ready"]) and bool(rd[0]["eligible"]), "lobby entry reports eligibility (%s)" % [rd])
	_push({"t": "room", "room": _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": false}})}, remote)
	_check(_cur().sent_of_type("ready").size() == 1, "no repeat report once the server agrees")
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	_check(screen.title_label.text == Loc.t("room.title.coop_story", {"stage": Loc.t("progress.stage.stage_02.name")}), "lobby title has the stage name (%s)" % screen.title_label.text)
	_check(screen.coop_panel.visible, "coop panel shown")
	_check(screen.coop_rule_label.text == Loc.t("room.coop.rule_local"), "lobby explains 'by local progress'")
	_check(screen.seat_rows.keys() == ["s0", "s1", "b1", "b2"], "two humans then two AI rows (%s)" % [screen.seat_rows.keys()])
	_check(_row_text(screen, "b1", "name").contains("AI 1") and _row_text(screen, "b2", "name").contains("AI 2") and _row_text(screen, "b1", "status") == Loc.t("room.coop.ai_status"), "AI seats rendered")
	_check(_row_text(screen, "b1", "detail").contains("Rattata"), "AI roster shown")
	_check(_row_text(screen, "s0", "detail").contains("Bulbasaur") and _row_text(screen, "s1", "detail").contains("Pikachu"), "human rosters shown")
	_check(_row_text(screen, "s1", "status") == Loc.t("room.coop.seat_blocked"), "friend not eligible shown on the seat")
	_check(screen.sub_label.text == Loc.t("room.coop.friend_blocked_host"), "host told to pick an earlier stage (%s)" % screen.sub_label.text)
	_check(screen.coop_elig_label.text.contains(Loc.t("room.coop.friend_status_no")), "friend status line")
	_check(screen.restage_button.visible and not screen.leave_restage_button.visible, "host can change stage")
	_check(not screen.ready_button.disabled, "host eligible -> can ready")
	_check(remote.count_joined() == 2 and remote.get_seat_ids() == ["s0", "s1"], "AI seats don't count as players")
	# 竖屏 720×1280 逻辑像素（360×640 时等比缩小）：已就位与等待邀请两种大厅都放得下
	var col: Control = screen.status_label.get_parent()
	_check(col.size.y <= 1280.0, "coop lobby (all joined) fits 720x1280 (%s)" % col.size)
	_push({"t": "room", "room": _coop_room("waiting_for_guest", {"s0": {"eligible": true}})}, remote)
	await process_frame
	_check(screen.invite_panel.visible and col.size.y <= 1280.0, "coop lobby (waiting + invite) fits 720x1280 (%s)" % col.size)
	Loc.set_locale("zh_CN")
	await process_frame
	_check(col.size.y <= 1280.0, "coop lobby in Chinese fits (%s)" % col.size)
	Loc.set_locale("en")
	_push({"t": "room", "room": _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": false}})}, remote)
	var info: Dictionary = remote.build_match_info()
	var sides: Array = []
	for s in info.get("seats", []):
		sides.append(str((s as Dictionary)["side"]))
	_check(str(info.get("mode", "")) == "2v2" and sides == ["a1", "a2", "b1", "b2"], "mirror match: a1 a2 b1 b2 (%s)" % [sides])
	screen.queue_free()
	await process_frame


func _test_guest_join_not_eligible() -> void:
	var api := FakeApi.new()
	api.result = _create_ok("s1")
	var p := FakeProgress.new()
	p.cleared = {}   # 朋友还没通关 stage_01
	var remote := _make_remote(api, FakeBridge.new(), p)
	remote.join_team = FRIEND_TEAM.duplicate()
	remote.start_join(INVITE)
	_check(api.join_teams == [FRIEND_TEAM], "join request carries team")
	# 服务端记录的 eligible 与本机不一致（此前上报过 true，本机进度已变）→ 上报 eligible:false，房主据此看到原因
	_welcome(remote, "s1", _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": true}}))
	var e: Dictionary = remote.get_my_eligibility()
	_check(not bool(e["eligible"]) and str(e["reason"]) == "missing_requires" and e["missing"] == ["stage_01"], "guest local eligibility false with missing stage")
	var rd := _cur().sent_of_type("ready")
	_check(rd.size() == 1 and not bool(rd[0]["ready"]) and not bool(rd[0]["eligible"]), "guest reports eligible:false so the host can see it")
	_push({"t": "room", "room": _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": false}})}, remote)
	_check(_cur().sent_of_type("ready").size() == 1, "no repeat once the server shows eligible:false")
	_check(not remote.set_ready(true) and _cur().sent_of_type("ready").size() == 1, "ineligible guest cannot ready")
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	_check(screen.ready_button.disabled and screen.ready_button.text == Loc.t("room.coop.ready_blocked"), "ready button blocked")
	_check(screen.sub_label.text == Loc.t("room.coop.you_blocked"), "guest told to ask for an earlier stage")
	var need := Loc.t("room.coop.reason.missing_requires", {"stages": Loc.t("progress.stage.stage_01.name")})
	_check(screen.coop_elig_label.text.contains(need), "guest sees which stage is missing (%s)" % screen.coop_elig_label.text)
	_check(not screen.restage_button.visible, "guest cannot change stage")
	screen.free()


func _test_ready_carries_eligible() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("stage_02", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": true}}))
	_check(remote.coop_all_eligible(), "both eligible")
	_check(remote.set_ready(true), "eligible host readies")
	var rd := _cur().sent_of_type("ready")
	_check(rd.size() == 1 and bool(rd[-1]["ready"]) and bool(rd[-1]["eligible"]), "ready carries eligible:true (%s)" % [rd])
	# 1v1 的 ready 不带 eligible
	var api1 := FakeApi.new()
	api1.result = _ok({"room_id": "r1", "mode": "1v1", "seat": "s0", "side": "player", "team": "A", "session_token": "t", "resume_ticket": TICKET, "ws_url": "ws://h"})
	var r1 := _make_remote(api1, FakeBridge.new(), FakeProgress.new())
	r1.start_create("1v1")
	_check(api1.create_extra == [{}], "1v1 create has no coop fields")
	_welcome(r1, "s0", {"room_id": "r1", "mode": "1v1", "state": "both_joined", "seats": {"s0": {"joined": true, "connected": true, "side": "player", "team": "A"}, "s1": {"joined": true, "connected": true, "side": "opponent", "team": "B"}}})
	r1.set_ready(true)
	var r1d := _cur().sent_of_type("ready")
	_check(r1d.size() == 1 and not (r1d[0] as Dictionary).has("eligible"), "1v1 ready unchanged")


func _test_restage() -> void:
	var api := FakeApi.new()
	api.result = _create_ok()
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("stage_02", TEAM)
	_welcome(remote, "s0", _coop_room("both_joined", {"s0": {"eligible": true}, "s1": {"eligible": false}}))
	var screen = RoomScreen.new()
	screen.setup(remote, FakeBridge.new())
	root.add_child(screen)
	await process_frame
	screen.restage_button.pressed.emit()
	_check(screen.coop_box.visible and not screen.lobby_box.visible and screen.coop_notice_label.text == Loc.t("room.coop.restage_hint"), "in-room stage picker")
	(screen.coop_stage_buttons["stage_01"] as Button).pressed.emit()
	var ss := _cur().sent_of_type("set_stage")
	_check(ss.size() == 1 and str(ss[0]["stage_id"]) == "stage_01", "set_stage sent (%s)" % [ss])
	_check(screen.lobby_box.visible, "back to the lobby")
	# 服务端接受：新关卡，全部 eligible 清空 → 按新关卡重新上报
	var before := _cur().sent_of_type("ready").size()
	_push({"t": "room", "room": _coop_room("both_joined", {}, {"stage_id": "stage_01"})}, remote)
	_check(remote.stage_id == "stage_01" and _cur().sent_of_type("ready").size() == before + 1, "new stage -> eligibility re-reported")
	# 服务端拒绝 → 提供"离开并重新开房"
	_push({"t": "ack", "seq": int(ss[0]["seq"]), "ok": false, "reason": "invalid_stage"}, remote)
	screen.restage_button.pressed.emit()
	(screen.coop_stage_buttons["stage_02"] as Button).pressed.emit()
	var ss2 := _cur().sent_of_type("set_stage")
	_push({"t": "ack", "seq": int(ss2[-1]["seq"]), "ok": false, "reason": "invalid_stage"}, remote)
	_check(screen.leave_restage_button.visible and screen.coop_elig_label.text.contains(Loc.t("room.coop.restage_failed")), "rejected change -> leave & re-create offered")
	var asked := [0]
	screen.restage_requested.connect(func() -> void: asked[0] += 1)
	screen.leave_restage_button.pressed.emit()
	_check(asked[0] == 1, "restage_requested emitted")
	screen.queue_free()
	await process_frame
	# app_main：离开房间并回到选关（提示需重新邀请）
	var bridge := FakeBridge.new()
	var api2 := FakeApi.new()
	var app := _make_app(bridge, api2, FakeProgress.new())
	await process_frame
	api2.result = _create_ok()
	app.start_create_coop("stage_02")
	_welcome(app.session, "s0", _coop_room("waiting_for_guest"))
	var t: FakeTransport = _cur()
	app.restage_coop()
	await process_frame
	_check(t.sent_of_type("leave").size() == 1 and api2.calls.has(["leave", "rc"]), "restage leaves the old room")
	_check(app.session == null and app.screen.get_script() == RoomScreen and app.screen.coop_box.visible and app.screen.coop_notice_label.text == Loc.t("room.coop.restage_notice"), "back to stage select with re-invite note")
	app.queue_free()
	await process_frame


# ---------------------------------------------------------------- 结算

func _test_coop_result_settles_once() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_check(p.stashed.size() == 1 and str(p.stashed[0]["claim_token"]) == CLAIM and str(p.stashed[0]["battle_id"]) == "bat1" and str(p.stashed[0]["stage_id"]) == "stage_02", "claim token stashed with progress (%s)" % [p.stashed])
	_check(str(p.stashed[0]["created_at_utc"]).ends_with("Z"), "stash time is UTC")
	var changes := [0]
	remote.coop_reward_changed.connect(func() -> void: changes[0] += 1)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(p.settle_calls.size() == 1 and str(p.settle_calls[0]["battle_id"]) == "bat1", "coop_result -> settle_coop")
	_check(str(remote.coop_claims.state) == "settled" and changes[0] >= 1, "rewards shown only after settle succeeded")
	_check(api.acks == [CLAIM] and p.dropped == [CLAIM], "ack after settle, stash removed")
	# 重复收到（重连补发）：不再结算、不再 ack
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(p.settle_calls.size() == 1 and api.acks.size() == 1, "duplicate coop_result settles only once")
	# 别的席位的结果不处理
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat9", "s1"), "claim_token": CLAIM2}, remote)
	_check(p.settle_calls.size() == 1, "other seat's result ignored")


func _test_settle_retry() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.settle_fail = 1
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "coop_result", "result": _result("A", "time_limit"), "claim_token": CLAIM}, remote)
	_check(str(remote.coop_claims.state) == "retry" and remote.coop_claims.can_retry() and api.acks.is_empty() and p.dropped.is_empty(), "write failure -> retry, no ack, stash kept")
	remote.retry_coop_reward()
	_check(p.settle_calls.size() == 2 and str(remote.coop_claims.state) == "settled" and api.acks == [CLAIM], "retry settles and acks")
	# ack 失败：暂存保留（下次启动补领）
	var api2 := FakeApi.new()
	api2.ack_result = _err("network_error")
	var p2 := FakeProgress.new()
	var r2 := _coop_host_in_battle(api2, FakeBridge.new(), p2)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, r2)
	_check(str(r2.coop_claims.state) == "settled" and p2.dropped.is_empty() and p2.pending.size() == 1, "ack failure keeps the stash for later")


func _test_forfeit_no_reward() -> void:
	for c in [["B", "disconnected", "forfeit"], ["B", "teammate_forfeit", "forfeit"], ["A", "left", "forfeit"], ["B", "knockout", "lost"], ["none", "aborted", "aborted"]]:
		var api := FakeApi.new()
		var p := FakeProgress.new()
		var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
		_push({"t": "coop_result", "result": _result(str(c[0]), str(c[1])), "claim_token": CLAIM}, remote)
		_check(p.settle_calls.is_empty() and str(remote.coop_claims.state) == str(c[2]), "%s/%s -> no settle, state %s (%s)" % [c[0], c[1], c[2], remote.coop_claims.state])
		_check(api.acks == [CLAIM] and p.dropped == [CLAIM], "%s still acked" % c[1])
	# 资格不满足（服务端结果 eligible:false）→ 不发奖
	var api3 := FakeApi.new()
	var p3 := FakeProgress.new()
	var r3 := _coop_host_in_battle(api3, FakeBridge.new(), p3)
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat1", "s0", {"eligible": false, "rewardable": false})}, r3)
	_check(p3.settle_calls.is_empty() and str(r3.coop_claims.state) == "ineligible", "ineligible result -> no reward")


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
		_check(_cur().sent_of_type("ready").is_empty(), "%s: no eligibility report" % m)


func _test_startup_reclaim() -> void:
	var bridge := FakeBridge.new()
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var old_at := AppSettings.utc_iso(NOW - 3 * 3600.0)
	p.pending = [{"claim_token": CLAIM, "room_id": "rc", "stage_id": "stage_02", "battle_id": "bat1", "seat": "s0", "created_at_utc": old_at, "settled": false},
		{"claim_token": CLAIM2, "room_id": "rd", "stage_id": "stage_01", "battle_id": "bat2", "seat": "s1", "created_at_utc": old_at, "settled": false}]
	api.coop_results[CLAIM] = _ok({"result": _result("A", "knockout")})
	api.coop_results[CLAIM2] = _err("claim_not_found", 404)
	var app := _make_app(bridge, api, p)
	await process_frame
	_check(api.fetches == [CLAIM, CLAIM2], "startup fetches every pending claim (%s)" % [api.fetches])
	_check(p.settle_calls.size() == 1 and str(p.settle_calls[0]["battle_id"]) == "bat1", "reclaimed result settled")
	_check(api.acks == [CLAIM] and p.dropped.has(CLAIM) and p.dropped.has(CLAIM2) and p.pending.is_empty(), "acked; old 404 claim given up")
	var menu = app.screen
	_check(menu.get_script() == MenuScreen and menu.coop_notice_label.visible and menu.coop_notice_label.text == Loc.t("menu.coop_reclaimed", {"count": 1}), "menu shows reclaim notice")
	app.queue_free()
	await process_frame
	# 404 但凭据很新（对战中刷新，结果尚未产生）→ 保留；已结算（上次 ack 失败）→ 只 ack，不再取回 / 结算
	var p3 := FakeProgress.new()
	p3.pending = [{"claim_token": CLAIM, "created_at_utc": AppSettings.utc_iso(NOW - 60.0), "settled": false},
		{"claim_token": CLAIM2, "created_at_utc": AppSettings.utc_iso(NOW - 60.0), "settled": true}]
	var api3 := FakeApi.new()
	api3.coop_results[CLAIM] = _err("claim_not_found", 404)
	var app3 := _make_app(FakeBridge.new(), api3, p3)
	await process_frame
	_check(api3.fetches == [CLAIM] and api3.acks == [CLAIM2] and p3.settle_calls.is_empty(), "settled claim only acked (%s / %s)" % [api3.fetches, api3.acks])
	_check(p3.pending.size() == 1 and str(p3.pending[0]["claim_token"]) == CLAIM, "fresh 404 claim kept for a later retry")
	app3.queue_free()
	await process_frame
	# 网络不可达：保留，提示稍后再试
	var p2 := FakeProgress.new()
	p2.pending = [{"claim_token": CLAIM, "room_id": "rc", "stage_id": "stage_02", "battle_id": "bat1", "seat": "s0"}]
	var api2 := FakeApi.new()
	var app2 := _make_app(FakeBridge.new(), api2, p2)
	await process_frame
	_check(p2.pending.size() == 1 and app2.screen.coop_notice_label.text == Loc.t("menu.coop_reclaim_pending"), "unreachable server keeps the claim")
	app2.queue_free()
	await process_frame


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
		if line.contains(CLAIM):
			leaks.append("log")
	var rec := AppSettings.peek_resume_ticket(bridge)
	if JSON.stringify(rec).contains(CLAIM):
		leaks.append("resume record")
	_check(leaks.is_empty(), "claim_token only in memory / progress stash (%s)" % [leaks])
	_check(not rec.is_empty(), "resume ticket record exists (checked)")


# ---------------------------------------------------------------- 战斗

func _test_battle_ui_and_spectate() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	p.settle_fail = 1
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "room", "room": _coop_room("playing", {"s0": {"eligible": true}, "s1": {"eligible": true}}, {"match_seq": 1})}, remote)
	var screen = BattleScreen.new()
	screen.view_factory = func() -> Node2D: return MockView.new()
	screen.hud_factory = func() -> Control: return MockHud.new()
	root.add_child(screen)
	screen.setup(remote, null)
	await process_frame
	var strip_text: String = screen.coop_strip.text
	_check(strip_text.contains(Loc.t("progress.stage.stage_02.name")) and strip_text.contains("AI 1") and strip_text.contains("AI 2"), "battle strip names the stage and both AI (%s)" % strip_text)
	_check(not screen.reward_panel.visible, "no reward panel before the result")
	# 本席位全灭、队友仍在作战 → 横幅，画面照常
	_push({"t": "snapshot", "tick": 40, "state": {"tick": 40, "elapsed": 1.3, "alive": {"a1": false, "a2": true, "b1": true, "b2": true}}}, remote)
	_check(remote.get_banner_key() == "banner.coop_spectating" and (screen.hud as MockHud).banner == Loc.t("banner.coop_spectating"), "teammate-still-fighting banner")
	_check(remote.phase == "battle", "spectating keeps the battle screen")
	# 结算失败 → 重试按钮；重试成功 → 奖励条目
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(screen.reward_panel.visible and screen.reward_retry_button.visible and screen.reward_label.text == Loc.t("room.coop.reward.retry"), "write failure shows retry")
	screen.reward_retry_button.pressed.emit()
	_check(not screen.reward_retry_button.visible and screen.reward_label.text.contains(Loc.t("room.coop.reward.item.marks", {"count": 1})), "retry -> rewards listed (%s)" % screen.reward_label.text)
	Loc.set_locale("zh_CN")
	_check(screen.reward_label.text.contains("孵蛋印记 +1") and screen.coop_strip.text.begins_with("合作"), "reward / strip follow language")
	Loc.set_locale("en")
	screen.queue_free()
	await process_frame


func _test_match_seq_new_match() -> void:
	var api := FakeApi.new()
	var p := FakeProgress.new()
	var remote := _coop_host_in_battle(api, FakeBridge.new(), p)
	_push({"t": "coop_result", "result": _result("A", "knockout"), "claim_token": CLAIM}, remote)
	_check(str(remote.coop_claims.state) == "settled", "first match settled")
	# 重赛：match_seq +1（tick 未回退）→ 新的一局，上一局展示清除，新凭据暂存
	_push({"t": "start", "seed_hidden": true, "match_seq": 2, "stage_id": "stage_02", "battle_id": "bat2", "claim_token": CLAIM2}, remote)
	_push({"t": "snapshot", "tick": 50, "state": {"tick": 50, "elapsed": 0.1}}, remote)
	_check(mirrors.size() == 2 and remote.sim == mirrors[1], "match_seq change -> new mirror even without tick rewind")
	_check(str(remote.coop_claims.state) == "" and p.stashed.size() == 2 and str(p.stashed[1]["claim_token"]) == CLAIM2, "new match: reward view reset, new claim stashed")
	_push({"t": "coop_result", "result": _result("A", "knockout", "bat2"), "claim_token": CLAIM2}, remote)
	_check(p.settle_calls.size() == 2 and api.acks == [CLAIM, CLAIM2], "second match settled with its own claim")


func _test_real_shape_eligibility() -> void:
	var p := FakeProgress.new()
	p.elig_override["stage_03"] = {"ok": false, "reason": "stage_locked", "first_clear": true}
	p.elig_override["stage_02"] = {"ok": true, "reason": "", "first_clear": true}
	var e3: Dictionary = RemoteSession.CoopClaims.coop_eligibility(p, "stage_03")
	_check(not bool(e3["eligible"]) and e3["missing"] == ["stage_02"], "progress {ok:false, stage_locked} -> missing stages filled (%s)" % [e3])
	_check(RemoteSession.CoopClaims.eligibility_text(p, e3) == Loc.t("room.coop.reason.missing_requires", {"stages": Loc.t("progress.stage.stage_02.name")}), "missing stages named")
	_check(bool(RemoteSession.CoopClaims.coop_eligibility(p, "stage_02")["eligible"]), "progress {ok:true} -> eligible")
	p.elig_override["stage_01"] = {"ok": false, "reason": "other_tab_active"}
	var e1: Dictionary = RemoteSession.CoopClaims.coop_eligibility(p, "stage_01")
	_check(RemoteSession.CoopClaims.eligibility_text(p, e1) == Loc.t("room.coop.reason.other_tab_active"), "other tab reason explained")


# 与真实进度服务（内存存储）对接：资格、本机队伍、凭据暂存 → 结算 → 删除。进度服务尚未提供这些接口时跳过。
func _test_real_progress_service() -> void:
	var script: Script = load("res://scripts/progress/progress_service.gd")
	var backends: Script = load("res://scripts/progress/storage_backends.gd")
	var svc = script.new(backends.MemoryBackend.new())
	for m in ["coop_eligible", "remember_coop_claim", "pending_coop_claims", "ack_coop_claim", "settle_coop"]:
		if not svc.has_method(m):
			print("skip real progress coop check: missing ", m)
			return
	svc.load_progress()
	var C = RemoteSession.CoopClaims
	var first: String = str(svc.stage_ids()[0])
	var second: String = str(svc.stage_ids()[1])
	_check(bool(C.coop_eligibility(svc, first)["eligible"]), "real: first stage eligible")
	var e2: Dictionary = C.coop_eligibility(svc, second)
	_check(not bool(e2["eligible"]) and (e2["missing"] as Array).has(first), "real: second stage blocked, missing first (%s)" % [e2])
	_check(C.local_team(svc).size() == 3, "real: local team from progress")
	C.stash_claim(svc, {"claim_token": CLAIM, "room_id": "rc", "stage_id": first, "seat": "s0", "battle_id": "b0123456789abcdef", "created_at_utc": AppSettings.utc_iso(AppSettings.unix_now())})
	var pend: Array = C.pending_claims(svc)
	_check(pend.size() == 1 and str(pend[0]["claim_token"]) == CLAIM and not bool(pend[0]["settled"]), "real: claim stashed (%s)" % [pend])
	var claims = C.new(FakeApi.new(), svc)
	claims.handle_result({"room_id": "rc", "stage_id": first, "battle_id": "b0123456789abcdef", "winner_team": "A", "seat": "s0", "reason": "knockout",
		"eligible": true, "rewardable": true, "finished_at_utc": AppSettings.utc_iso(AppSettings.unix_now())}, CLAIM)
	_check(str(claims.state) == "settled" and int(C.reward_summary(claims.rewards)["marks"]) == 1, "real: settle gives a mark (%s / %s)" % [claims.state, claims.error])
	_check(C.pending_claims(svc).is_empty(), "real: claim removed after ack")


func _test_texts_and_errors() -> void:
	for code in ["invalid_stage", "invalid_team", "claim_not_found", "store_unavailable"]:
		_check(AppErrors.is_known(code), "error code %s has texts" % code)
	for lang in ["en", "zh_CN"]:
		Loc.set_locale(lang)
		for st in ["settling", "already", "retry", "lost", "forfeit", "ineligible", "unavailable", "aborted"]:
			_check(Loc.has_key("room.coop.reward." + st), "%s reward text %s" % [lang, st])
	Loc.set_locale("en")
	# 建房错误（服务端校验）→ 错误页提供返回改选
	var api := FakeApi.new()
	api.result = _err("invalid_team", 400)
	var remote := _make_remote(api, FakeBridge.new(), FakeProgress.new())
	remote.start_create_coop("stage_02", TEAM)
	_check(remote.phase == "error" and remote.error_code == "invalid_team" and remote.can_recreate(), "invalid_team -> error page with re-pick")
