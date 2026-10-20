extends "res://tests/test_server_v3.gd"

# 房间协议 v4：双人合作剧情 coop_story（docs/v5_contract.md 第 5 节、docs/next_combat_mobile_handoff.md 第 8 节）。
# 战斗核心用 tests/server_stub_sim.gd 桩（真实核心的 coop 流程见 test_server_real_core.gd）。覆盖：
# - 单元：内容目录（关卡 / 阶段 1 队伍校验 / coop_enemy_teams 与回落）、结算凭据存储（原子写、重载、过期、上限、损坏文件）。
# - 建房校验（非法 stage / team 拒绝、v3 客户端拒绝）→ 加入（s0→a1/A、s1→a2/A，b1/b2 为 bot 伪席位）→
#   eligible 准备（任一 false 不倒计时）→ 开战（match 参数、只开 AI 席位战术、start 带 match_seq / battle_id / 本席位 claim_token）
#   → 胜利 / 失败 / 断线判负 / 结束时离线 / 房主离开 → coop_result 字段与隐私 → /api/coop/result 取回 → 重赛新凭据。
# - 房主改关卡 / 改队伍（set_stage / set_team）、排空、容量权重、claim 接口限频与错误码。
# - 进程重启后仍可取回（含进行中被关闭的 aborted 记录）→ ack 删除 → 保留期过期清理。
# - 与 1v1、四人 2v2 房间并存回归；日志不含任何令牌。
# 端口：18100–18105。运行：godot --headless --path . -s res://tests/test_server_coop.gd

const CoopCatalog := preload("res://server/coop_catalog.gd")
const CoopResults := preload("res://server/coop_results.gd")
const Secure := preload("res://server/secure.gd")

const HTTP_X := 18100
const WS_X := 18101
const HTTP_Y := 18102
const WS_Y := 18103
const HTTP_Z := 18104
const WS_Z := 18105
const STORE_X := "user://test_coop_store_x.json"
const STORE_Z := "user://test_coop_store_z.json"
const STORE_UNIT := "user://test_coop_store_unit.json"
const STAGES_UNIT := "user://test_coop_stages_unit.json"
const TEAM_HOST := ["bulbasaur", "charmander", "squirtle"]
const TEAM_GUEST := ["caterpie", "weedle", "pidgey"]
const STAGE := "stage_03"
const DAY := 86400.0

var wall_offset: float = 0.0
var claim_tokens: Array[String] = []
var catalog = null
var keeper: Dictionary = {}       # 留到重启后取回的记录 {token, battle_id, seat}


func _run() -> void:
	suite_name = "test_server_coop"
	catalog = CoopCatalog.new()
	_check(catalog.load_default() and catalog.is_ready(), "coop catalog loads from data files (%s)" % catalog.error)
	_unit_catalog()
	_unit_store()
	for p in [STORE_X, STORE_Z]:
		_remove_file(p)
	fake_wall_clock = func() -> float: return Time.get_unix_time_from_system() + wall_offset
	var base := {
		"countdown_seconds": 0.3, "reconnect_grace": GRACE, "max_pauses_per_seat": 1,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "web_root": "user://does_not_exist_dir", "max_coop_claims_per_ip_per_minute": 1000,
	}
	var xo: Dictionary = base.duplicate()
	xo["coop_results_path"] = STORE_X
	var x = _start_server(HTTP_X, WS_X, xo)
	var zo: Dictionary = base.duplicate()
	zo["coop_results_path"] = STORE_Z
	zo["max_rooms"] = 6
	zo["room_weight_2v2"] = 3
	zo["max_coop_claims_per_ip_per_minute"] = 3
	var z = _start_server(HTTP_Z, WS_Z, zo)
	_check(x != null and z != null, "coop servers started")
	if x != null and z != null:
		_check(x.manager.modes.has("coop_story"), "coop_story mode available with stub core + catalog")
		await _test_create_validation()
		await _test_coop_win_rematch_leave(x)
		await _test_coop_loss()
		await _test_coop_disconnect_forfeit()
		await _test_coop_offline_at_finish()
		await _test_set_stage_team()
		await _test_coexist()
		await _test_drain_coop(x)
		await _test_capacity_and_claim_api()
		await _test_restart_and_ttl(x)
		_test_logs_coop()
	for p in [STORE_X, STORE_Z, STORE_UNIT, STAGES_UNIT]:
		_remove_file(p)
	_finish()


# ---------------------------------------------------------------- 工具

func _remove_file(p: String) -> void:
	var abs_path := ProjectSettings.globalize_path(p)
	for f in [abs_path, abs_path + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)


func _create_coop(port: int, stage: Variant, team: Variant, extra: Dictionary = {}, proto: int = PROTO) -> Dictionary:
	var body := {"protocol_version": proto, "mode": "coop_story"}
	if stage != null:
		body["stage_id"] = stage
	if team != null:
		body["team"] = team
	return await _api(port, "POST", "/api/rooms", body, "", extra)


func _join_coop(port: int, invite: String, team: Variant) -> Dictionary:
	var body := {"protocol_version": PROTO, "invite_token": invite}
	if team != null:
		body["team"] = team
	return await _api(port, "POST", "/api/rooms/join", body)


func _claim(port: int, path: String, token: Variant, extra: Dictionary = {}, proto: int = PROTO) -> Dictionary:
	var body := {"protocol_version": proto}
	if token != null:
		body["claim_token"] = token
	return await _api(port, "POST", path, body, "", extra)


# 建一个合作房间并让两个真人席位连上（可选准备开战）。返回 {room_id, invite, s0: {w, token, ticket}, s1: {...}}
func _setup_coop(http_port: int, ws_port: int, play: bool, stage: String = STAGE) -> Dictionary:
	var created := await _create_coop(http_port, stage, TEAM_HOST)
	var cj: Dictionary = created.get("json", {})
	var room_id := str(cj.get("room_id", ""))
	var invite := str(cj.get("invite_token", ""))
	var joined := await _join_coop(http_port, invite, TEAM_GUEST)
	var jj: Dictionary = joined.get("json", {})
	var s0 := {"token": str(cj.get("session_token", "")), "ticket": str(cj.get("resume_ticket", ""))}
	var s1 := {"token": str(jj.get("session_token", "")), "ticket": str(jj.get("resume_ticket", ""))}
	s0["w"] = await _ws_hello(ws_port, room_id, str(s0["token"]))
	s1["w"] = await _ws_hello(ws_port, room_id, str(s1["token"]))
	var r := {"room_id": room_id, "invite": invite, "seats": {"s0": s0, "s1": s1}}
	if play:
		_intent(s0["w"], {"t": "ready", "ready": true, "eligible": true})
		_intent(s1["w"], {"t": "ready", "ready": true, "eligible": true})
		var ok := await _wait(func() -> bool: return (s0["w"] as WsClient).has("start") and (s1["w"] as WsClient).has("start"), 4.0)
		_check(ok, "coop room reaches playing")
		for n in ["s0", "s1"]:
			var st: Dictionary = _client(r, n).take("start")
			(r["seats"][n] as Dictionary)["start"] = st
			var tok := str(st.get("claim_token", ""))
			if not tok.is_empty():
				claim_tokens.append(tok)
	return r


func _last_start(w: WsClient) -> Dictionary:
	for i in range(w.received.size() - 1, -1, -1):
		var m: Dictionary = w.received[i]
		if str(m.get("t", "")) == "start":
			return m
	return {}


func _last_coop_result(w: WsClient) -> Dictionary:
	for i in range(w.received.size() - 1, -1, -1):
		var m: Dictionary = w.received[i]
		if str(m.get("t", "")) == "coop_result":
			return m
	return {}


static func _received_text(w: WsClient) -> String:
	return JSON.stringify(Serde.encode(w.received))


static func _is_utc_z(s: String) -> bool:
	var re := RegEx.new()
	re.compile("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$")
	return re.search(s) != null


func _state_of(w: WsClient) -> String:
	return str(w.last_room().get("state", ""))


# ---------------------------------------------------------------- 单元

func _unit_catalog() -> void:
	_check(catalog.has_stage(STAGE) and not catalog.has_stage("stage_99") and not catalog.has_stage(3) and not catalog.has_stage(""), "catalog: has_stage only for known string ids")
	_check(catalog.families.size() == 44 and catalog.families.has("bulbasaur") and not catalog.families.has("ivysaur"), "catalog: 44 stage-1 families, evolved forms excluded")
	var cases := [
		[TEAM_HOST, true], [["bulbasaur", "charmander"], false], [["bulbasaur", "charmander", "squirtle", "pikachu"], false],
		[["bulbasaur", "bulbasaur", "squirtle"], false], [["bulbasaur", "ivysaur", "squirtle"], false],
		[["bulbasaur", "agumon", "squirtle"], false], [["bulbasaur", 3, "squirtle"], false], ["bulbasaur", false], [null, false],
	]
	var ok := true
	for c in cases:
		var res: Dictionary = catalog.validate_team(c[0])
		if bool(res["ok"]) != bool(c[1]):
			ok = false
			printerr("team case failed: ", c)
	_check(ok, "catalog: team must be 3 different legal stage-1 family ids")
	var es: Dictionary = catalog.enemy_setup(STAGE)
	var teams: Array = es["teams"]
	_check(teams.size() == 2 and (teams[0] as Array).size() == 3 and (teams[1] as Array).size() == 3, "catalog: two full AI teams for %s (%s)" % [STAGE, es])
	# 未配置 coop_enemy_teams 的关卡：两个 AI 各用完整的单人阵容；未知画像回落 default
	var f := FileAccess.open(STAGES_UNIT, FileAccess.WRITE)
	f.store_string(JSON.stringify({"schema_version": 1, "stages": [
		{"id": "solo_only", "team": ["rattata", "spearow", "pidgey"], "tactics_profile": "aggressive"},
		{"id": "bad_coop", "team": ["rattata", "spearow", "pidgey"], "tactics_profile": "nope", "coop_enemy_teams": [["rattata"], ["x", "y", "z"]], "coop_profiles": ["evolver", "zzz"]},
	]}))
	f.close()
	var c2 = CoopCatalog.new()
	_check(c2.load_from(STAGES_UNIT, CoopCatalog.ROSTER_PATH, CoopCatalog.BATTLE_CONFIG_PATH), "catalog: loads alternative stages file")
	var fb: Dictionary = c2.enemy_setup("solo_only")
	_check(str(fb["source"]) == "stage_team_fallback" and fb["teams"] == [["rattata", "spearow", "pidgey"], ["rattata", "spearow", "pidgey"]] and fb["profiles"] == ["aggressive", "aggressive"], "catalog: fallback = two full copies of the solo team (%s)" % [fb])
	var bad: Dictionary = c2.enemy_setup("bad_coop")
	_check(str(bad["source"]) == "stage_team_fallback" and bad["profiles"] == ["evolver", "default"], "catalog: malformed coop teams fall back; unknown profile -> default (%s)" % [bad])
	var c3 = CoopCatalog.new()
	_check(not c3.load_from("user://no_such_stages.json", CoopCatalog.ROSTER_PATH, CoopCatalog.BATTLE_CONFIG_PATH) and not c3.is_ready() and not c3.error.is_empty(), "catalog: missing stages file -> not ready")
	var cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	_check(int(cfg["protocol_version"]) == 4 and is_equal_approx(float(cfg["coop_result_ttl"]), 7.0 * DAY) and str(cfg["coop_results_path"]) == "user://coop_results.json", "server_config: protocol 4, coop_result_ttl 7 days, user://coop_results.json")


func _unit_store() -> void:
	_remove_file(STORE_UNIT)
	var clock := {"t": 1000000.0}
	var wc := func() -> float: return float(clock["t"])
	var st = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st.load_file()
	_check(st.count() == 0, "store: empty when file missing")
	var toks: Array[String] = []
	var entries: Array = []
	for i in 2:
		var t := Secure.random_hex(32)
		toks.append(t)
		entries.append({"digest": Secure.sha256(t), "result": {"seat": "s%d" % i, "match_seq": 1, "battle_id": "b"}})
	_check(st.put_many(entries) and st.save_count == 1, "store: two seats written in one atomic save")
	var abs_path := ProjectSettings.globalize_path(STORE_UNIT)
	_check(FileAccess.file_exists(abs_path) and not FileAccess.file_exists(abs_path + ".tmp"), "store: file renamed into place, no temp file left")
	var text := FileAccess.get_file_as_string(abs_path)
	_check(not text.contains(toks[0]) and text.contains(Secure.sha256(toks[0]).hex_encode()), "store: file holds SHA-256 keys, never the token")
	_check(str(st.find(toks[1]).get("seat", "")) == "s1" and st.find(Secure.random_hex(32)).is_empty() and st.find("xyz").is_empty(), "store: find by token; unknown / malformed -> {}")
	var st2 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st2.load_file()
	var r0: Dictionary = st2.find(toks[0])
	_check(st2.count() == 2 and str(r0.get("seat", "")) == "s0" and r0.get("match_seq", null) is int, "store: reload keeps records (ints restored)")
	_check(st2.remove(toks[0]) and not st2.remove(toks[0]), "store: remove once")
	var st3 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st3.load_file()
	_check(st3.count() == 1 and st3.find(toks[0]).is_empty(), "store: removal persisted")
	clock["t"] = 1000000.0 + 101.0
	_check(st3.find(toks[1]).is_empty(), "store: expired record not returned")
	var st4 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st4.load_file()
	_check(st4.count() == 0, "store: expired records purged on load")
	# 上限：最多 3 条，超出时先清最早过期的
	var many: Array[String] = []
	for i in 5:
		clock["t"] = 2000000.0 + float(i)
		var t := Secure.random_hex(32)
		many.append(t)
		st4.put_many([{"digest": Secure.sha256(t), "result": {"seat": "s0", "i": i}}])
	_check(st4.count() == 3 and st4.find(many[0]).is_empty() and st4.find(many[1]).is_empty() and not st4.find(many[4]).is_empty(), "store: capped at max_records, oldest evicted")
	# 损坏文件：改名保留，从空开始
	var f := FileAccess.open(STORE_UNIT, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	var st5 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st5.load_file()
	_check(st5.count() == 0 and FileAccess.get_file_as_string(STORE_UNIT) == "{not json", "store: corrupt file -> empty set, load does not touch the file")
	var keep := Secure.random_hex(32)
	st5.put_many([{"digest": Secure.sha256(keep), "result": {"seat": "s0"}}])
	var aside := false
	var dir := DirAccess.open(abs_path.get_base_dir())
	for name in dir.get_files():
		if name.begins_with(STORE_UNIT.get_file() + ".corrupt-"):
			aside = true
			DirAccess.remove_absolute(abs_path.get_base_dir().path_join(name))
	var st6 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st6.load_file()
	_check(aside and st6.count() == 1 and not st6.find(keep).is_empty(), "store: corrupt file moved aside before the first write, new file valid")
	# 加载只读：文件中有过期记录时加载不写盘（部署试启动的候选进程不与在线进程争写）
	var before := FileAccess.get_modified_time(abs_path)
	var saves: int = st6.save_count
	clock["t"] = float(clock["t"]) + 1000.0
	var st7 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st7.load_file()
	_check(st7.count() == 0 and st7.save_count == 0 and saves == 0 and FileAccess.get_modified_time(abs_path) == before and FileAccess.get_file_as_string(STORE_UNIT).contains(Secure.sha256(keep).hex_encode()), "store: load purges expired records in memory only (no write)")
	_check(CoopResults.utc_iso(0.0) == "1970-01-01T00:00:00Z", "store: UTC timestamps end with Z")


# ---------------------------------------------------------------- 建房与加入校验

func _test_create_validation() -> void:
	var v3 := await _create_coop(HTTP_X, STAGE, TEAM_HOST, {}, 3)
	_check(int(v3["status"]) == 400 and _err_of(v3) == "version_mismatch", "protocol v3 client -> version_mismatch")
	var cases := [
		[null, TEAM_HOST, "invalid_stage"], ["stage_99", TEAM_HOST, "invalid_stage"], [3, TEAM_HOST, "invalid_stage"],
		[STAGE, null, "invalid_team"], [STAGE, ["bulbasaur", "charmander"], "invalid_team"],
		[STAGE, ["bulbasaur", "bulbasaur", "squirtle"], "invalid_team"], [STAGE, ["ivysaur", "charmander", "squirtle"], "invalid_team"],
		[STAGE, "bulbasaur", "invalid_team"],
	]
	var all_ok := true
	for c in cases:
		var r := await _create_coop(HTTP_X, c[0], c[1])
		if int(r["status"]) != 400 or _err_of(r) != str(c[2]):
			all_ok = false
			printerr("create case failed: ", c, " -> ", r.get("json", {}))
	_check(all_ok, "invalid stage / team rejected with 400 invalid_stage / invalid_team")
	var unknown := await _api(HTTP_X, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "coop"})
	_check(int(unknown["status"]) == 400 and _err_of(unknown) == "bad_request", "unknown mode -> bad_request")
	var created := await _create_coop(HTTP_X, STAGE, TEAM_HOST)
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201 and str(cj.get("seat", "")) == "s0" and str(cj.get("side", "")) == "a1" and str(cj.get("team", "")) == "A" and str(cj.get("mode", "")) == "coop_story" and str(cj.get("stage_id", "")) == STAGE and cj.get("roster", []) == TEAM_HOST and int(cj.get("protocol_version", 0)) == 4, "coop create -> s0 / a1 / A with stage and roster (%s)" % [cj])
	var invite := str(cj.get("invite_token", ""))
	var no_team := await _join_coop(HTTP_X, invite, null)
	_check(int(no_team["status"]) == 400 and _err_of(no_team) == "invalid_team", "join without team -> invalid_team")
	var bad_team := await _join_coop(HTTP_X, invite, ["bulbasaur", "ivysaur", "pidgey"])
	_check(int(bad_team["status"]) == 400 and _err_of(bad_team) == "invalid_team", "join with evolved form -> invalid_team")
	var joined := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	var jj: Dictionary = joined.get("json", {})
	_check(int(joined["status"]) == 200 and str(jj.get("seat", "")) == "s1" and str(jj.get("side", "")) == "a2" and str(jj.get("team", "")) == "A" and jj.get("roster", []) == TEAM_GUEST, "coop join -> s1 / a2 / A (both humans on team A)")
	var third := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	_check(int(third["status"]) == 409 and _err_of(third) == "room_full", "AI seats take no invite slot: 3rd human -> room_full")
	var st := await _api(HTTP_X, "GET", "/api/rooms/" + str(cj.get("room_id", "")), null, str(cj.get("session_token", "")))
	var room: Dictionary = st.get("json", {}).get("room", {})
	var seats: Dictionary = room.get("seats", {})
	var b1: Dictionary = seats.get("b1", {})
	var es: Dictionary = catalog.enemy_setup(STAGE)
	_check(seats.size() == 4 and bool(b1.get("bot", false)) and not bool((seats.get("s0", {}) as Dictionary).get("bot", true)) and str(b1.get("team", "")) == "B" and b1.get("roster", []) == (es["teams"] as Array)[0] and str(b1.get("profile", "")) == str((es["profiles"] as Array)[0]), "RoomState: b1 / b2 bot pseudo-seats with stage rosters and profiles")
	_check(str(room.get("stage_id", "")) == STAGE and int(room.get("match_seq", -1)) == 0 and (room.get("rematch", {}) as Dictionary).size() == 2, "RoomState: stage_id, match_seq 0, rematch only for humans")
	var ws := await _ws_open(WS_X)
	ws.send({"t": "hello", "v": 3, "room_id": str(cj.get("room_id", "")), "session_token": str(cj.get("session_token", ""))})
	await _wait(func() -> bool: return ws.closed, 2.0)
	_check(str(ws.take("error").get("code", "")) == "version_mismatch", "protocol v3 WS hello -> version_mismatch")
	var cv3 := await _claim(HTTP_X, "/api/coop/result", "ab".repeat(32), {}, 3)
	_check(int(cv3["status"]) == 400 and _err_of(cv3) == "version_mismatch", "protocol v3 claim -> version_mismatch")
	# 开战前房主离开 → 房间关闭
	var lv := await _api(HTTP_X, "POST", "/api/rooms/%s/leave" % str(cj.get("room_id", "")), null, str(cj.get("session_token", "")))
	_check(str(lv.get("json", {}).get("room", {}).get("close_reason", "")) == "host_left", "host leaves before battle -> room closed host_left")
	var closed := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	_check(int(closed["status"]) == 410, "invite after host left -> 410")


# ---------------------------------------------------------------- 胜利、凭据、重赛、房主离开

func _test_coop_win_rematch_leave(x) -> void:
	stub_time_limit = 1.0
	var sims_before := sims.size()
	var r := await _setup_coop(HTTP_X, WS_X, false)
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	# 资格：s1 上报 eligible false → 两人都准备也不倒计时
	_intent(s0, {"t": "ready", "ready": true, "eligible": true})
	_intent(s1, {"t": "ready", "ready": true, "eligible": false})
	await _wait(func() -> bool: return bool(s0.last_room().get("seats", {}).get("s1", {}).get("ready", false)), 2.0)
	await _sleep(0.4)
	var seats: Dictionary = s0.last_room().get("seats", {})
	_check(_state_of(s0) == "both_joined" and not bool((seats["s1"] as Dictionary).get("eligible", true)) and bool((seats["s0"] as Dictionary).get("eligible", false)), "both ready but s1 not eligible -> no countdown")
	_intent(s1, {"t": "ready", "ready": true, "eligible": true})
	var started := await _wait(func() -> bool: return s0.has("start") and s1.has("start"), 3.0)
	_check(started and sims.size() == sims_before + 1, "both eligible and ready -> countdown -> start")
	var st0: Dictionary = s0.take("start")
	var st1: Dictionary = s1.take("start")
	var t0 := str(st0.get("claim_token", ""))
	var t1 := str(st1.get("claim_token", ""))
	claim_tokens.append_array([t0, t1])
	_check(_is_hex(t0, 64) and _is_hex(t1, 64) and t0 != t1, "start carries a 32-byte claim_token per seat")
	_check(int(st0.get("match_seq", 0)) == 1 and _is_hex(str(st0.get("battle_id", "")), 32) and str(st0.get("battle_id", "")) == str(st1.get("battle_id", "")) and str(st0.get("stage_id", "")) == STAGE, "start: match_seq 1, shared battle_id, stage_id")
	var sim = sims[sims.size() - 1]
	var mp: Dictionary = sim.match_param
	var rosters := {}
	for s in mp.get("seats", []):
		rosters[str(s["side"])] = s["roster"]
	var es: Dictionary = catalog.enemy_setup(STAGE)
	_check(str(mp.get("mode", "")) == "2v2" and rosters.get("a1", []) == TEAM_HOST and rosters.get("a2", []) == TEAM_GUEST and rosters.get("b1", []) == (es["teams"] as Array)[0] and rosters.get("b2", []) == (es["teams"] as Array)[1], "coop match: a1 / a2 from submitted teams, b1 / b2 from stage coop teams (%s)" % [rosters])
	_check(not bool(sim.tactics_enabled["a1"]) and not bool(sim.tactics_enabled["a2"]) and bool(sim.tactics_enabled["b1"]) and bool(sim.tactics_enabled["b2"]), "tactics AI on for b1 / b2 only (humans off)")
	_check(str(sim.tactics_profiles.get("b1", "")) == str((es["profiles"] as Array)[0]) and str(sim.tactics_profiles.get("b2", "")) == str((es["profiles"] as Array)[1]), "AI seats use stage coop profiles")
	_check(sim.draw_seeds.size() == 4 and int(sim.draw_seeds["b1"]) != int(sim.draw_seeds["a1"]), "independent draw seeds for all four sides")
	var fin := await _wait(func() -> bool: return _state_of(s0) == "finished" and s0.has("coop_result") and s1.has("coop_result"), 4.0)
	var res0: Dictionary = _last_coop_result(s0)
	var res1: Dictionary = _last_coop_result(s1)
	var c0: Dictionary = res0.get("result", {})
	var c1: Dictionary = res1.get("result", {})
	_check(fin, "battle finished and both seats got coop_result")
	var fields_ok := true
	for k in ["room_id", "stage_id", "battle_id", "winner_team", "seat", "reason", "finished_at_utc", "match_seq", "eligible", "rewardable"]:
		fields_ok = fields_ok and c0.has(k) and c1.has(k)
	_check(fields_ok, "coop_result has contract fields (%s)" % [c0])
	_check(str(c0["room_id"]) == str(r["room_id"]) and str(c0["stage_id"]) == STAGE and str(c0["battle_id"]) == str(st0["battle_id"]) and str(c0["winner_team"]) == "A" and str(c0["seat"]) == "s0" and str(c1["seat"]) == "s1" and str(c0["reason"]) == "time_limit", "coop_result: room / stage / battle / winner A / per-seat")
	_check(bool(c0["rewardable"]) and bool(c1["rewardable"]) and bool(c0["eligible"]), "win with both online and eligible -> rewardable for both")
	_check(_is_utc_z(str(c0["finished_at_utc"])), "finished_at_utc is UTC with Z (%s)" % str(c0["finished_at_utc"]))
	_check(str(res0.get("claim_token", "")) == t0 and str(res1.get("claim_token", "")) == t1, "WS coop_result carries only the seat's own claim_token")
	_check(not _received_text(s0).contains(t1) and not _received_text(s1).contains(t0), "privacy: a seat never receives the other seat's claim_token")
	# 持久化文件：两条记录，只有摘要
	var text := FileAccess.get_file_as_string(STORE_X)
	_check(x.results.count() >= 2 and not text.contains(t0) and not text.contains(t1) and text.contains(Secure.sha256(t0).hex_encode()), "results persisted atomically with SHA-256 keys only")
	var g0 := await _claim(HTTP_X, "/api/coop/result", t0)
	var gr0: Dictionary = g0.get("json", {}).get("result", {})
	_check(int(g0["status"]) == 200 and str(gr0.get("seat", "")) == "s0" and str(gr0.get("battle_id", "")) == str(c0["battle_id"]) and str(gr0.get("reason", "")) == "time_limit" and bool(gr0.get("rewardable", false)), "POST /api/coop/result returns the seat's result")
	var g1 := await _claim(HTTP_X, "/api/coop/result", t1)
	_check(str(g1.get("json", {}).get("result", {}).get("seat", "")) == "s1", "s1's token returns s1's result")
	var unk := await _claim(HTTP_X, "/api/coop/result", Secure.random_hex(32))
	var mal := await _claim(HTTP_X, "/api/coop/result", "zz")
	var none := await _claim(HTTP_X, "/api/coop/result", null)
	_check(int(unk["status"]) == 404 and _err_of(unk) == "claim_not_found" and int(mal["status"]) == 404 and int(none["status"]) == 404, "unknown / malformed / missing claim_token -> 404 claim_not_found")
	keeper = {"token": t1, "battle_id": str(c1["battle_id"]), "seat": "s1"}
	# 重连到 finished：补发本席位 coop_result
	var s1_token := str((r["seats"]["s1"] as Dictionary)["token"])
	await _drop(s1)
	s1 = await _ws_hello(WS_X, str(r["room_id"]), s1_token)
	(r["seats"]["s1"] as Dictionary)["w"] = s1
	await _wait(func() -> bool: return s1.has("coop_result"), 2.0)
	_check(str(_last_coop_result(s1).get("claim_token", "")) == t1, "reconnect in finished -> own coop_result re-sent")
	# 重赛：两人同意 → 新 battle_id、新 claim_token、match_seq 2
	stub_time_limit = 600.0
	_intent(s0, {"t": "rematch"})
	await _sleep(0.2)
	_check(_state_of(s0) == "finished", "one rematch vote -> still finished")
	_intent(s1, {"t": "rematch"})
	var again := await _wait(func() -> bool: return s0.has("start") and s1.has("start"), 3.0)
	var rs0: Dictionary = s0.take("start")
	var rs1: Dictionary = s1.take("start")
	var n0 := str(rs0.get("claim_token", ""))
	var n1 := str(rs1.get("claim_token", ""))
	claim_tokens.append_array([n0, n1])
	_check(again and int(rs0.get("match_seq", 0)) == 2 and int(s0.last_room().get("match_seq", 0)) == 2 and str(rs0.get("battle_id", "")) != str(st0.get("battle_id", "")), "rematch -> match_seq 2 and a new battle_id")
	_check(_is_hex(n0, 64) and n0 != t0 and n1 != t1 and n0 != n1, "rematch -> new claim tokens")
	# 对战中断线重连：start 补发同一个 claim_token
	await _drop(s1)
	await _wait(func() -> bool: return s0.has("paused"), 2.0)
	s1 = await _ws_hello(WS_X, str(r["room_id"]), s1_token)
	(r["seats"]["s1"] as Dictionary)["w"] = s1
	await _wait(func() -> bool: return s1.has("start"), 2.0)
	_check(str(_last_start(s1).get("claim_token", "")) == n1 and int(_last_start(s1).get("match_seq", 0)) == 2, "reconnect mid-battle -> start re-sends the same claim_token")
	await _wait(func() -> bool: return s0.has("resumed"), 2.0)
	# 房主对战中离开 → A 队判负；离开的席位 reason left，队友 teammate_forfeit
	_intent(s0, {"t": "leave"})
	var ff := await _wait(func() -> bool: return _state_of(s1) == "finished" and str(_last_coop_result(s1).get("result", {}).get("battle_id", "")) == str(rs1.get("battle_id", "")), 3.0)
	var fr: Dictionary = s1.last_room().get("result", {})
	var cr1: Dictionary = _last_coop_result(s1).get("result", {})
	_check(ff and str(fr.get("winner_team", "")) == "B" and str(fr.get("reason", "")) == "forfeit" and str(fr.get("forfeit_seat", "")) == "s0", "host leaves mid-battle -> team A forfeits")
	_check(str(cr1.get("reason", "")) == "teammate_forfeit" and str(cr1.get("winner_team", "")) == "B" and not bool(cr1.get("rewardable", true)), "teammate's coop_result: teammate_forfeit, not rewardable")
	var hl := await _claim(HTTP_X, "/api/coop/result", n0)
	var hr: Dictionary = hl.get("json", {}).get("result", {})
	_check(int(hl["status"]) == 200 and str(hr.get("reason", "")) == "left" and not bool(hr.get("rewardable", true)), "leaving seat's result retrievable: reason left, not rewardable")
	var rem := _intent(s1, {"t": "rematch"})
	await _wait(func() -> bool: return s1.has_ack(rem), 2.0)
	_check(str(s1.take_ack(rem).get("reason", "")) == "opponent_left", "rematch needs both humans")
	await _leave_all(r)


func _test_coop_loss() -> void:
	stub_time_limit = 1.0
	stub_hook = func(s) -> void:
		s.drain_a = 0.3
		s.drain_b = 0.01
	var r := await _setup_coop(HTTP_X, WS_X, true)
	stub_hook = Callable()
	var s0 := _client(r, "s0")
	var fin := await _wait(func() -> bool: return s0.has("coop_result"), 4.0)
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(c0.get("winner_team", "")) == "B" and str(c0.get("reason", "")) == "time_limit" and not bool(c0.get("rewardable", true)), "AI team wins -> winner_team B, not rewardable (%s)" % [c0])
	stub_time_limit = 600.0
	await _leave_all(r)


# 对战中真人断线：全场暂停，宽限到期 A 队判负（不让 AI 替掉线玩家赢关）
func _test_coop_disconnect_forfeit() -> void:
	stub_time_limit = 600.0
	var r := await _setup_coop(HTTP_X, WS_X, true)
	var s0 := _client(r, "s0")
	var t1 := str(((r["seats"]["s1"] as Dictionary)["start"] as Dictionary).get("claim_token", ""))
	await _drop(_client(r, "s1"))
	var paused := await _wait(func() -> bool: return s0.has("paused"), 2.0)
	_check(paused and bool(s0.last_room().get("paused", false)), "human disconnect -> battle paused")
	var fin := await _wait(func() -> bool: return _state_of(s0) == "finished", GRACE + 2.0)
	var res: Dictionary = s0.last_room().get("result", {})
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(res.get("winner_team", "")) == "B" and str(res.get("forfeit_seat", "")) == "s1", "grace expired -> team A forfeits")
	_check(str(c0.get("reason", "")) == "teammate_forfeit" and not bool(c0.get("rewardable", true)), "online teammate: teammate_forfeit")
	var g := await _claim(HTTP_X, "/api/coop/result", t1)
	_check(str(g.get("json", {}).get("result", {}).get("reason", "")) == "disconnected", "disconnected seat's stored result: reason disconnected")
	_intent(s0, {"t": "leave"})
	await _wait(func() -> bool: return s0.closed, 2.0)


# 暂停次数用尽后断线：战斗继续；在宽限内打赢时离线席位 reason disconnected、不发奖，在线队友照常
func _test_coop_offline_at_finish() -> void:
	stub_time_limit = 600.0
	var r := await _setup_coop(HTTP_X, WS_X, true)
	var s0 := _client(r, "s0")
	var tok1 := str((r["seats"]["s1"] as Dictionary)["token"])
	var t1 := str(((r["seats"]["s1"] as Dictionary)["start"] as Dictionary).get("claim_token", ""))
	await _drop(_client(r, "s1"))
	await _wait(func() -> bool: return s0.has("paused"), 2.0)
	var back := await _ws_hello(WS_X, str(r["room_id"]), tok1)
	await _wait(func() -> bool: return s0.has("resumed"), 2.0)
	await _drop(back)
	await _wait(func() -> bool: return not bool(s0.last_room().get("seats", {}).get("s1", {}).get("connected", true)), 2.0)
	_check(not bool(s0.last_room().get("paused", true)), "pauses used up -> second disconnect does not pause")
	var sim = sims[sims.size() - 1]
	sim.time_limit = sim.elapsed + 0.2
	var fin := await _wait(func() -> bool: return s0.has("coop_result"), 1.2)
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(c0.get("winner_team", "")) == "A" and bool(c0.get("rewardable", false)), "online seat wins -> rewardable")
	var g := await _claim(HTTP_X, "/api/coop/result", t1)
	var c1: Dictionary = g.get("json", {}).get("result", {})
	_check(str(c1.get("winner_team", "")) == "A" and str(c1.get("reason", "")) == "disconnected" and not bool(c1.get("rewardable", true)), "seat offline at the end -> disconnected, not rewardable (%s)" % [c1])
	_intent(s0, {"t": "leave"})
	await _wait(func() -> bool: return s0.closed, 2.0)


# ---------------------------------------------------------------- 改关卡 / 改队伍

func _test_set_stage_team() -> void:
	var r := await _setup_coop(HTTP_X, WS_X, false)
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	_intent(s0, {"t": "ready", "ready": true, "eligible": true})
	await _wait(func() -> bool: return bool(s1.last_room().get("seats", {}).get("s0", {}).get("ready", false)), 2.0)
	var a := _intent(s1, {"t": "set_stage", "stage_id": "stage_01"})
	await _wait(func() -> bool: return s1.has_ack(a), 2.0)
	_check(str(s1.take_ack(a).get("reason", "")) == "not_host", "guest cannot change stage")
	var b := _intent(s0, {"t": "set_stage", "stage_id": "stage_99"})
	await _wait(func() -> bool: return s0.has_ack(b), 2.0)
	_check(str(s0.take_ack(b).get("reason", "")) == "invalid_stage", "unknown stage -> invalid_stage")
	var c := _intent(s0, {"t": "set_stage", "stage_id": "stage_01"})
	await _wait(func() -> bool: return s0.has_ack(c) and str(s1.last_room().get("stage_id", "")) == "stage_01", 2.0)
	var room: Dictionary = s1.last_room()
	var es: Dictionary = catalog.enemy_setup("stage_01")
	_check(bool(s0.take_ack(c).get("ok", false)) and not bool(room.get("seats", {}).get("s0", {}).get("ready", true)) and not bool(room.get("seats", {}).get("s0", {}).get("eligible", true)) and room.get("seats", {}).get("b1", {}).get("roster", []) == (es["teams"] as Array)[0], "host changes stage -> readiness / eligibility reset, AI rosters follow the stage")
	var d := _intent(s1, {"t": "set_team", "team": ["bulbasaur", "ivysaur", "pidgey"]})
	await _wait(func() -> bool: return s1.has_ack(d), 2.0)
	_check(str(s1.take_ack(d).get("reason", "")) == "invalid_team", "set_team with evolved form -> invalid_team")
	var e := _intent(s1, {"t": "set_team", "team": ["abra", "machop", "geodude"]})
	await _wait(func() -> bool: return s1.has_ack(e) and s0.last_room().get("seats", {}).get("s1", {}).get("roster", []) == ["abra", "machop", "geodude"], 2.0)
	_check(bool(s1.take_ack(e).get("ok", false)), "set_team updates the seat roster")
	s1.send({"t": "ready", "seq": 9000, "ready": true, "eligible": "yes"})
	await _wait(func() -> bool: return s1.has_ack(9000), 2.0)
	_check(str(s1.take_ack(9000).get("reason", "")) == "bad_message", "non-boolean eligible -> bad_message")
	await _leave_all(r)
	# 非合作房间不接受 set_stage
	var one := await _setup_1v1(HTTP_X, WS_X, false)
	var h: WsClient = one["host"]
	var f := _intent(h, {"t": "set_stage", "stage_id": "stage_01"})
	await _wait(func() -> bool: return h.has_ack(f), 2.0)
	_check(str(h.take_ack(f).get("reason", "")) == "invalid_state", "set_stage in a 1v1 room -> invalid_state")
	_intent(one["guest"], {"t": "leave"})
	_intent(h, {"t": "leave"})
	await _wait(func() -> bool: return h.closed, 2.0)


# ---------------------------------------------------------------- 并存回归

func _test_coexist() -> void:
	stub_time_limit = 600.0
	var one := await _setup_1v1(HTTP_X, WS_X, true)
	var four := await _setup_2v2(HTTP_X, WS_X, true)
	var co := await _setup_coop(HTTP_X, WS_X, true)
	var h: WsClient = one["host"]
	var rs: Dictionary = h.last_room()
	var hs: Dictionary = rs.get("seats", {}).get("s0", {})
	_check(str(rs.get("stage_id", "?")) == "" and hs.has("bot") and not bool(hs["bot"]) and not bool(hs.get("eligible", true)) and int(rs.get("match_seq", 0)) == 1 and (rs.get("seats", {}) as Dictionary).size() == 2, "1v1 RoomState: empty stage_id, bot / eligible false, match_seq 1")
	var hst := _last_start(h)
	_check(int(hst.get("match_seq", 0)) == 1 and not hst.has("claim_token") and not hst.has("battle_id"), "1v1 start: match_seq, no claim_token")
	var fs := _last_start(_client(four, "s1"))
	var frs: Dictionary = _client(four, "s1").last_room()
	_check(int(fs.get("match_seq", 0)) == 1 and not fs.has("claim_token") and str(_client(four, "s1").last_room().get("seats", {}).get("s1", {}).get("side", "")) == "b1" and (frs.get("seats", {}) as Dictionary).size() == 4, "2v2 PvP unchanged: s1 -> b1, no claim_token")
	await _sleep(0.5)
	var ticks_ok := int(h.last_snapshot().get("tick", 0)) > 0 and int(_client(four, "s3").last_snapshot().get("tick", 0)) > 0 and int(_client(co, "s1").last_snapshot().get("tick", 0)) > 0
	_check(ticks_ok and _state_of(h) == "playing" and _state_of(_client(four, "s0")) == "playing" and _state_of(_client(co, "s0")) == "playing", "1v1, 2v2 and coop battles run side by side")
	var played := _intent(_client(four, "s2"), {"t": "play_card", "card_id": "a2_c1", "target": {}})
	await _wait(func() -> bool: return _client(four, "s2").has_ack(played), 2.0)
	_check(bool(_client(four, "s2").take_ack(played).get("ok", false)), "2v2 play still works alongside coop")
	_intent(one["guest"], {"t": "leave"})
	await _wait(func() -> bool: return _state_of(h) == "finished", 2.0)
	_check(str(h.last_room().get("result", {}).get("winner_side", "")) == "player" and not h.has("coop_result"), "1v1 forfeit unchanged, no coop_result")
	_intent(h, {"t": "leave"})
	await _leave_all(four)
	await _leave_all(co)


# ---------------------------------------------------------------- 排空

func _test_drain_coop(x) -> void:
	stub_time_limit = 600.0
	var waiting := await _setup_coop(HTTP_X, WS_X, false)
	var playing := await _setup_coop(HTTP_X, WS_X, true)
	x.manager.set_draining(true, x.clock.call())
	var w0 := _client(waiting, "s0")
	await _wait(func() -> bool: return w0.closed, 2.0)
	_check(str(w0.take("error").get("reason", "")) == "server_update", "drain closes a coop room that has not started")
	var p0 := _client(playing, "s0")
	await _sleep(0.3)
	_check(_state_of(p0) == "playing" and bool(p0.last_room().get("draining", false)), "drain lets a playing coop battle continue")
	var refused := await _create_coop(HTTP_X, STAGE, TEAM_HOST)
	_check(int(refused["status"]) == 503 and _err_of(refused) == "server_draining", "draining -> coop create 503")
	var sim = sims[sims.size() - 1]
	sim.time_limit = sim.elapsed + 0.1
	await _wait(func() -> bool: return p0.has("coop_result"), 2.0)
	var rem := _intent(p0, {"t": "rematch"})
	await _wait(func() -> bool: return p0.has_ack(rem), 2.0)
	_check(_state_of(p0) == "finished" and str(p0.take_ack(rem).get("reason", "")) == "server_draining", "coop battle finished under drain; rematch refused")
	x.manager.set_draining(false, x.clock.call())
	await _leave_all(playing)


# ---------------------------------------------------------------- 容量与 claim 接口

func _test_capacity_and_claim_api() -> void:
	var a := await _create_coop(HTTP_Z, STAGE, TEAM_HOST)
	var b := await _create_coop(HTTP_Z, STAGE, TEAM_HOST)
	_check(int(a["status"]) == 201 and int(b["status"]) == 201, "capacity: two coop rooms (weight 3) fit in max_rooms 6")
	var c := await _create_coop(HTTP_Z, STAGE, TEAM_HOST)
	var d := await _api(HTTP_Z, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "1v1"})
	_check(int(c["status"]) == 503 and _err_of(c) == "server_full" and int(d["status"]) == 503, "capacity: coop counts as a 2v2 room (room_weight_2v2)")
	for x in [a, b]:
		var j: Dictionary = x.get("json", {})
		await _api(HTTP_Z, "POST", "/api/rooms/%s/leave" % str(j.get("room_id", "")), null, str(j.get("session_token", "")))
	var ip := {"X-Forwarded-For": "10.77.0.1"}
	var codes: Array = []
	for i in 4:
		var r := await _claim(HTTP_Z, "/api/coop/result", Secure.random_hex(32), ip)
		codes.append(int(r["status"]))
	_check(codes == [404, 404, 404, 429], "claim endpoints rate-limited per IP (%s)" % [codes])
	var other := await _claim(HTTP_Z, "/api/coop/ack", "nothex", {"X-Forwarded-For": "10.77.0.2"})
	_check(int(other["status"]) == 400 and _err_of(other) == "bad_request", "ack with malformed token -> 400")
	var ack_unknown := await _claim(HTTP_Z, "/api/coop/ack", Secure.random_hex(32), {"X-Forwarded-For": "10.77.0.2"})
	_check(int(ack_unknown["status"]) == 200 and not bool(ack_unknown.get("json", {}).get("removed", true)), "ack is idempotent: unknown token -> 200 removed false")
	var get_res := await _http(HTTP_Z, "GET", "/api/coop/result")
	_check(int(get_res["status"]) == 405, "GET /api/coop/result -> 405")
	var opt := await _http(HTTP_Z, "OPTIONS", "/api/coop/result")
	_check(int(opt["status"]) == 204 and str(opt.get("headers", {}).get("access-control-allow-origin", "")) == "*", "claim endpoints answer CORS preflight")


# ---------------------------------------------------------------- 重启、确认与过期

func _test_restart_and_ttl(x) -> void:
	# 对局进行中进程退出 → aborted 记录
	stub_time_limit = 600.0
	var live := await _setup_coop(HTTP_X, WS_X, true)
	var aborted_token := str(((live["seats"]["s0"] as Dictionary)["start"] as Dictionary).get("claim_token", ""))
	x.stop()
	servers.erase(x)
	for n in ["s0", "s1"]:
		clients.erase(_client(live, n))
	await _sleep(0.1)
	var y = _start_server(HTTP_Y, WS_Y, {"coop_results_path": STORE_X, "web_root": "user://does_not_exist_dir", "max_coop_claims_per_ip_per_minute": 1000})
	_check(y != null and y.results.count() >= 2, "new process loads persisted coop results (%d)" % (y.results.count() if y != null else -1))
	if y == null:
		return
	var g := await _claim(HTTP_Y, "/api/coop/result", str(keeper.get("token", "")))
	var gr: Dictionary = g.get("json", {}).get("result", {})
	_check(int(g["status"]) == 200 and str(gr.get("battle_id", "")) == str(keeper.get("battle_id", "")) and str(gr.get("seat", "")) == "s1" and bool(gr.get("rewardable", false)), "after restart: /api/coop/result still returns the result")
	var ab := await _claim(HTTP_Y, "/api/coop/result", aborted_token)
	var abr: Dictionary = ab.get("json", {}).get("result", {})
	_check(int(ab["status"]) == 200 and str(abr.get("reason", "")) == "aborted" and str(abr.get("winner_team", "")) == "none" and not bool(abr.get("rewardable", true)), "battle cut by shutdown -> aborted result, not rewardable (%s)" % [abr])
	var ack := await _claim(HTTP_Y, "/api/coop/ack", str(keeper.get("token", "")))
	_check(int(ack["status"]) == 200 and bool(ack.get("json", {}).get("removed", false)), "ack removes the seat's record")
	var after := await _claim(HTTP_Y, "/api/coop/result", str(keeper.get("token", "")))
	_check(int(after["status"]) == 404, "after ack -> 404")
	var ack2 := await _claim(HTTP_Y, "/api/coop/ack", str(keeper.get("token", "")))
	_check(int(ack2["status"]) == 200 and not bool(ack2.get("json", {}).get("removed", true)), "second ack -> 200 removed false")
	_check(not FileAccess.get_file_as_string(STORE_X).contains(Secure.sha256(str(keeper.get("token", ""))).hex_encode()), "acked record removed from disk")
	# 保留期：默认 7 天；墙钟前移 7 天 + 5 秒 → 取回 404，重启加载即清除
	wall_offset = 7.0 * DAY + 5.0
	var expired := await _claim(HTTP_Y, "/api/coop/result", aborted_token)
	_check(int(expired["status"]) == 404, "older than coop_result_ttl (7 days) -> 404")
	y.stop()
	servers.erase(y)
	var w = _start_server(HTTP_Y, WS_Y, {"coop_results_path": STORE_X, "web_root": "user://does_not_exist_dir"})
	_check(w != null and w.results.count() == 0, "expired records purged at startup")
	wall_offset = 0.0


func _test_logs_coop() -> void:
	_check(claim_tokens.size() >= 10, "claim tokens were issued (%d)" % claim_tokens.size())
	var leaks := 0
	for line in log_lines:
		for tok in claim_tokens:
			if line.contains(tok):
				leaks += 1
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no claim / session / invite / resume token in %d log lines" % log_lines.size())
	_check(log_lines.any(func(l: String) -> bool: return l.contains("\"coop_result_recorded\"")) and log_lines.any(func(l: String) -> bool: return l.contains("\"coop_result_acked\"")), "coop result lifecycle logged")
