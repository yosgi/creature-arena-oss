extends "res://tests/server/test_server_v3.gd"

# Co-op adventure rooms (docs/v6_contract.md, section 7) on the stub battle core; the real core runs
# in test_server_real_core.gd. The test writes its own opponents to user:// and passes them through
# pve_encounters_path, while PveRules draws them. Covers the opponent catalogue and its failures,
# the claim store, creating and joining, set_difficulty and set_team, start, disconnects, results
# and their privacy, /api/coop/result, rematches with new opponents, draining, restarts and
# retention, and rooms of other modes side by side. Logs never contain a token. Ports: 18100 to
# 18105.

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
const FIXTURE := "user://test_server_pve_encounters.json"
const BAD_FIXTURE := "user://test_server_pve_bad.json"
const TEAM_HOST := ["bulbasaur", "charmander", "squirtle"]
const TEAM_GUEST := ["sentret", "weedle", "meowth"]
const NEXT_TEAM := ["abra", "machop", "onix"]
const DAY := 86400.0
const HARD_BONUS := {"start_stage": 2, "stat_mult": {"hp": 1.1, "attack": 1.05, "defense": 1.0}}
const PUBLIC_ENCOUNTER_KEYS := ["npc_name_key", "template_id", "terrain"]
const RESULT_KEYS := ["battle_id", "battle_reason", "difficulty", "finished_at_utc", "match_seq", "reason", "rewardable", "room_id", "seat", "side", "template_id", "winner_team"]

var wall_offset: float = 0.0
var claim_tokens: Array[String] = []
var catalog = null
var fixture: Dictionary = {}
var keeper: Dictionary = {}  # record fetched after the restart {token, battle_id, seat}


func _run() -> void:
	suite_name = "test_server_coop"
	fixture = _fixture_data()
	_write_json(FIXTURE, fixture)
	catalog = CoopCatalog.new()
	_check(catalog.load_from(FIXTURE) and catalog.is_ready(), "coop catalog loads the fixture encounters (%s %s)" % [catalog.error, catalog.issues])
	if catalog.is_ready():
		_unit_catalog()
	_unit_fail_closed()
	_unit_store()
	for p in [STORE_X, STORE_Z]:
		_remove_file(p)
	await _test_unavailable_server()
	fake_wall_clock = func() -> float: return Time.get_unix_time_from_system() + wall_offset
	var base := {
		"countdown_seconds": 0.3, "coop_intro_seconds": 0.0, "reconnect_grace": GRACE, "max_pauses_per_seat": 1,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "web_root": "user://does_not_exist_dir", "max_coop_claims_per_ip_per_minute": 1000,
		"pve_encounters_path": FIXTURE,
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
	if x != null and z != null and catalog.is_ready():
		_check(x.manager.modes.has("coop_pve") and not x.manager.modes.has("coop_story"), "coop_pve mode available with stub core + fixture; coop_story gone")
		await _test_create_validation()
		await _test_coop_win_rematch_leave(x)
		await _test_rematch_rotation()
		await _test_coop_loss()
		await _test_coop_disconnect_forfeit()
		await _test_coop_offline_at_finish()
		await _test_set_difficulty_team()
		await _test_guest_leaves_planning()
		await _test_encounter_unavailable(x)
		await _test_coexist()
		await _test_drain_coop(x)
		await _test_capacity_and_claim_api()
		await _test_restart_and_ttl(x)
		_test_logs_coop()
	for p in [STORE_X, STORE_Z, STORE_UNIT, FIXTURE, BAD_FIXTURE]:
		_remove_file(p)
	_finish()


# --- Fixtures

# Small opponent file: per difficulty 4 templates, one of them solo only, without Grass or Electric
# types so no team beats all starters. Hard ones have bonuses and terrain, to check that they
# arrive.
static func _fixture_data() -> Dictionary:
	var templates: Array = []
	var specs := {
		"easy": [
			["t_easy_forest", "progress.npc.bug_catcher", "", [["sentret", "weedle", "meowth"], ["jigglypuff", "zubat", "machop"]], "default"],
			["t_easy_field", "progress.npc.youngster", "", [["jigglypuff", "zubat", "rhyhorn"], ["meowth", "sentret", "larvitar"]], "default"],
			["t_easy_cave", "progress.npc.hiker", "", [["zubat", "onix", "larvitar"], ["mareep", "rhyhorn", "gastly"]], "defensive"],
			["t_easy_solo", "progress.npc.lass", "", [], "default"],
		],
		"normal": [
			["t_normal_beach", "progress.npc.swimmer", "water", [["psyduck", "squirtle", "meowth"], ["lapras", "shellder", "mankey"]], "aggressive"],
			["t_normal_dojo", "progress.npc.black_belt", "", [["mankey", "machop", "onix"], ["growlithe", "vulpix", "sentret"]], "aggressive"],
			["t_normal_lab", "progress.npc.psychic", "", [["abra", "espeon", "gastly"], ["zubat", "weedle", "meowth"]], "evolver"],
			["t_normal_solo", "progress.npc.picnicker", "", [], "default"],
		],
		"hard": [
			["t_hard_volcano", "progress.npc.fire_breather", "grass", [["growlithe", "vulpix", "rhyhorn"], ["larvitar", "onix", "machop"]], "aggressive"],
			["t_hard_sea", "progress.npc.sailor", "water", [["psyduck", "wooper", "mankey"], ["squirtle", "shellder", "sentret"]], "evolver"],
			["t_hard_tower", "progress.npc.rival", "", [["gastly", "abra", "espeon"], ["nidoran-m", "hitmonchan", "machop"]], "evolver"],
			["t_hard_solo", "progress.npc.engineer", "", [], "default"],
		],
	}
	for diff in specs:
		for spec in specs[diff]:
			var coop: Array = spec[3]
			var t := {
				"id": spec[0], "difficulty": diff, "npc_name_key": spec[1],
				"team": (coop[0] as Array).duplicate() if not coop.is_empty() else ["gastly", "meowth", "mankey"],
				"tactics_profile": spec[4], "tactics_enabled": true, "terrain": spec[2],
				"seat_bonus": {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}},
				"weight_solo": 1, "weight_coop": 1 if not coop.is_empty() else 0,
			}
			if not coop.is_empty():
				t["coop"] = [{"roster": coop[0], "profile": spec[4]}, {"roster": coop[1], "profile": "default"}]
				t["coop_seat_bonus"] = HARD_BONUS.duplicate(true) if diff == "hard" else {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}}
			templates.append(t)
	return {
		"schema_version": 1, "content_version": "test-fixture",
		"difficulties": {"easy": {"quality": 0, "power": 1}, "normal": {"quality": 1, "power": 3}, "hard": {"quality": 2, "power": 5}},
		"templates": templates,
	}


func _template(tid: String) -> Dictionary:
	for t in fixture["templates"]:
		if str((t as Dictionary)["id"]) == tid:
			return t
	return {}


func _coop_pool(diff: String) -> Array:
	var out: Array = []
	for t in fixture["templates"]:
		var d: Dictionary = t
		if str(d["difficulty"]) == diff and d.has("coop"):
			out.append(str(d["id"]))
	return out


func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _remove_file(p: String) -> void:
	var abs_path := ProjectSettings.globalize_path(p)
	for f in [abs_path, abs_path + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)


func _create_coop(port: int, difficulty: Variant, team: Variant, extra: Dictionary = {}, proto: int = PROTO, mode: String = "coop_pve") -> Dictionary:
	var body := {"protocol_version": proto, "mode": mode}
	if difficulty != null:
		body["difficulty"] = difficulty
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


# Creates a co-op room with both players connected, and optionally starts it. Returns {room_id,
# invite, seats: {s0: {w, token, ticket, start}, s1: {...}}}.
func _setup_coop(http_port: int, ws_port: int, play: bool, difficulty: String = "hard") -> Dictionary:
	var created := await _create_coop(http_port, difficulty, TEAM_HOST)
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
		_intent(s0["w"], {"t": "ready", "ready": true})
		_intent(s1["w"], {"t": "ready", "ready": true})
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


static func _sorted_keys(d: Dictionary) -> Array:
	var keys: Array = d.keys()
	keys.sort()
	return keys


# When the preparation starts, both trainers' teams are public.
static func _countdown_hides_encounter(w: WsClient) -> bool:
	var seen := false
	for m in w.received:
		var msg: Dictionary = m
		if str(msg.get("t", "")) != "room":
			continue
		var room: Dictionary = msg["room"]
		if str(room.get("state", "")) != "planning" and str(room.get("state", "")) != "countdown":
			continue
		seen = true
		var seats: Dictionary = room.get("seats", {})
		if not room.get("encounter", null) is Dictionary or (seats.get("b1", {}).get("roster", []) as Array).is_empty() or (seats.get("b2", {}).get("roster", []) as Array).is_empty():
			return false
	return seen


# Checks RoomState, start and match parameters against the fixture's template.
func _encounter_matches(room: Dictionary, sim, start: Dictionary) -> String:
	var enc: Variant = room.get("encounter", null)
	if not enc is Dictionary:
		return "encounter missing"
	var e: Dictionary = enc
	if _sorted_keys(e) != PUBLIC_ENCOUNTER_KEYS:
		return "encounter keys %s" % [e.keys()]
	var t := _template(str(e["template_id"]))
	if t.is_empty() or not t.has("coop"):
		return "template %s not in coop pool" % e["template_id"]
	if str(t["difficulty"]) != str(room.get("difficulty", "")) or str(e["npc_name_key"]) != str(t["npc_name_key"]) or str(e["terrain"]) != str(t["terrain"]):
		return "encounter fields differ from template %s" % [e]
	if start.get("encounter", null) != e or str(start.get("difficulty", "")) != str(t["difficulty"]):
		return "start.encounter / difficulty differ (%s)" % [start]
	var seats: Dictionary = room.get("seats", {})
	var params := {}
	for s in sim.match_param.get("seats", []):
		params[str(s["side"])] = s
	var bonus: Dictionary = CoopCatalog.sanitize_seat_bonus(t["coop_seat_bonus"])
	var matched_bot := -1
	for i in 2:
		var side := "b1" if i == 0 else "b2"
		var entry: Dictionary = (t["coop"] as Array)[i]
		var st: Dictionary = seats.get(side, {})
		if st.get("roster", []) != entry["roster"] or str(st.get("profile", "")) != str(entry["profile"]) or not bool(st.get("bot", false)):
			return "RoomState %s %s" % [side, st]
		if params.get("opponent", {}).get("roster", []) == entry["roster"]:
			matched_bot = i
	if matched_bot < 0 or str(sim.match_param.get("mode", "")) != "1v1":
		return "1v1 opponent roster missing %s" % [params]
	var opponent: Dictionary = params.get("opponent", {})
	if opponent.get("start_stage", null) != bonus.get("start_stage", null) or opponent.get("stat_mult", null) != bonus.get("stat_mult", null):
		return "opponent bonus %s (want %s)" % [opponent, bonus]
	if not bool(sim.tactics_enabled["opponent"]) or str(sim.tactics_profiles.get("opponent", "")) != str(((t["coop"] as Array)[matched_bot] as Dictionary)["profile"]):
		return "opponent tactics"
	if bool(sim.tactics_enabled["player"]) or (params.get("player", {}) as Dictionary).has("start_stage"):
		return "human got AI / bonus"
	var want_terrain := str(t["terrain"]) if str(t["terrain"]) != "" else "neutral"
	if str(sim.terrain) != want_terrain or (want_terrain != "neutral" and str(sim.terrain_by) != "opponent"):
		return "terrain %s by %s (want %s)" % [sim.terrain, sim.terrain_by, want_terrain]
	return ""


# --- Unit checks

func _unit_catalog() -> void:
	_check(catalog.families.size() == preload("res://scripts/progress/content_index.gd").load_default().families.size() and catalog.families.has("bulbasaur") and catalog.families.has("mew") and not catalog.families.has("ivysaur"), "catalog: 81 stage-1 families, evolved forms excluded")
	_check(str(catalog.difficulties) == str(["easy", "normal", "hard"]) and catalog.content_version == "test-fixture", "catalog: three difficulties, content_version from file")
	var dcases := [["easy", true], ["normal", true], ["hard", true], ["EASY", false], ["extreme", false], ["", false], [1, false], [null, false], [["hard"], false]]
	var dok := true
	for c in dcases:
		if catalog.has_difficulty(c[0]) != bool(c[1]):
			dok = false
			printerr("difficulty case failed: ", c)
	_check(dok, "catalog: difficulty must be one of easy / normal / hard (string)")
	var cases := [
		[TEAM_HOST, true], [["bulbasaur", "charmander"], false], [["bulbasaur", "charmander", "squirtle", "pikachu"], false],
		[["bulbasaur", "bulbasaur", "squirtle"], false], [["bulbasaur", "ivysaur", "squirtle"], false],
		[["bulbasaur", "agumon", "squirtle"], false], [["bulbasaur", "rattata", "squirtle"], false], [["bulbasaur", 3, "squirtle"], false], ["bulbasaur", false], [null, false],
	]
	var ok := true
	for c in cases:
		var res: Dictionary = catalog.validate_team(c[0])
		if bool(res["ok"]) != bool(c[1]):
			ok = false
			printerr("team case failed: ", c)
	_check(ok, "catalog: team must be 3 different legal stage-1 family ids")
	# Only templates of the difficulty's co-op pool, deterministic per seed, avoiding the last one
	var pool_ok := true
	var seen := {}
	var avoid_ok := true
	for diff in ["easy", "normal", "hard"]:
		var pool := _coop_pool(diff)
		for i in 40:
			var seed := 1000 + i * 7919
			var e: Dictionary = catalog.pick_encounter(diff, seed)
			var tid := str(e.get("template_id", ""))
			seen[tid] = true
			var t := _template(tid)
			if not pool.has(tid) or str(e.get("difficulty", "")) != diff or (e["bots"] as Array).size() != 2:
				pool_ok = false
				printerr("pick out of pool: ", diff, " ", e)
				continue
			for k in 2:
				var bot: Dictionary = (e["bots"] as Array)[k]
				var entry: Dictionary = (t["coop"] as Array)[k]
				if str(bot["side"]) != ("b1" if k == 0 else "b2") or bot["roster"] != entry["roster"] or str(bot["profile"]) != str(entry["profile"]):
					pool_ok = false
					printerr("pick bot mismatch: ", e)
			var again: Dictionary = catalog.pick_encounter(diff, seed, tid)
			if str(again.get("template_id", "")) == tid or again.is_empty():
				avoid_ok = false
				printerr("avoid failed: ", diff, " ", tid)
	_check(pool_ok, "catalog: picks only coop-pool templates of the difficulty, AI rosters / profiles from the template")
	_check(not seen.has("t_easy_solo") and not seen.has("t_normal_solo") and not seen.has("t_hard_solo") and seen.size() >= 6, "catalog: solo-only templates never picked for coop (%s)" % [seen.keys()])
	_check(avoid_ok, "catalog: pick avoids the previous template id")
	var a: Dictionary = catalog.pick_encounter("hard", 4242)
	var b: Dictionary = catalog.pick_encounter("hard", 4242)
	_check(a == b and not a.is_empty(), "catalog: same seed -> same encounter")
	var hb: Dictionary = (a["bots"] as Array)[0]
	_check(hb["seat_bonus"] == {"start_stage": 2, "stat_mult": {"hp": 1.1, "attack": 1.05, "defense": 1.0}}, "catalog: hard AI seats carry the coop seat bonus (%s)" % [hb["seat_bonus"]])
	_check(catalog.pick_encounter("extreme", 1).is_empty(), "catalog: unknown difficulty -> no encounter")
	var clamp := CoopCatalog.sanitize_seat_bonus({"start_stage": 0, "stat_mult": {"hp": 2.0, "attack": 0.5, "defense": "x", "speed": 1.2}, "other": 1})
	_check(clamp == {"stat_mult": {"hp": 1.25, "attack": 1.0}}, "catalog: seat bonus clamped to contract ranges, unknown keys dropped (%s)" % [clamp])
	_check(CoopCatalog.sanitize_seat_bonus({"start_stage": 3.0, "stat_mult": {"hp": 1.3}}) == {"start_stage": 3, "stat_mult": {"hp": 1.25}}, "catalog: start_stage int, stat_mult capped at 1.25")
	_check(CoopCatalog.sanitize_seat_bonus("x") == {} and CoopCatalog.sanitize_seat_bonus({"start_stage": INF}) == {} and CoopCatalog.sanitize_seat_bonus({"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1, "defense": 1.0}}) == {}, "catalog: malformed or default seat bonus -> {} (match seat unchanged)")
	var easy: Dictionary = catalog.pick_encounter("easy", 4242)
	_check(((easy["bots"] as Array)[0] as Dictionary)["seat_bonus"] == {}, "catalog: default coop bonus adds nothing to the match seat")
	# An unknown creature, empty team or unknown terrain yields no opponent, so the room refuses to
	# start
	var c2 = CoopCatalog.new()
	c2.load_from(FIXTURE)
	var bad: Dictionary = fixture.duplicate(true)
	for t in bad["templates"]:
		if (t as Dictionary).has("coop"):
			((t as Dictionary)["coop"] as Array)[1]["roster"] = ["agumon", "pidgey", "rattata"]
	c2.data = bad
	_check(c2.pick_encounter("easy", 7).is_empty() and c2.pick_encounter("hard", 7).is_empty(), "catalog: unknown creature in an AI roster -> no encounter")
	var empty: Dictionary = fixture.duplicate(true)
	for t in empty["templates"]:
		if (t as Dictionary).has("coop"):
			((t as Dictionary)["coop"] as Array)[0]["roster"] = []
	c2.data = empty
	_check(c2.pick_encounter("normal", 7).is_empty(), "catalog: empty AI roster -> no encounter")
	var ter: Dictionary = fixture.duplicate(true)
	for t in ter["templates"]:
		(t as Dictionary)["terrain"] = "unknown_test_terrain"
	c2.data = ter
	_check(c2.pick_encounter("easy", 7).is_empty(), "catalog: unknown terrain -> no encounter")
	var cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	_check(int(cfg["protocol_version"]) == PROTO and str(cfg["pve_encounters_path"]) == "res://data/pve_encounters.json" and str(ServerConfig.DEFAULTS["pve_encounters_path"]) == "res://data/pve_encounters.json", "server_config: protocol 6, pve_encounters_path default res://data/pve_encounters.json")
	_check(is_equal_approx(float(cfg["coop_result_ttl"]), 7.0 * DAY) and str(cfg["coop_results_path"]) == "user://coop_results.json", "server_config: coop_result_ttl 7 days, user://coop_results.json")


# Missing or broken content or rules disable the catalogue, and so coop_pve, without engine errors.
func _unit_fail_closed() -> void:
	var c = CoopCatalog.new()
	_check(not c.load_from("user://no_such_pve_encounters.json") and not c.is_ready() and c.error.contains("cannot read"), "fail closed: missing encounters file (%s)" % c.error)
	_write_text(BAD_FIXTURE, "{not json")
	_check(not c.load_from(BAD_FIXTURE) and not c.is_ready(), "fail closed: encounters file is not JSON")
	_write_text(BAD_FIXTURE, "[1, 2]")
	_check(not c.load_from(BAD_FIXTURE) and not c.is_ready() and c.error.contains("not a JSON object"), "fail closed: encounters file is not an object")
	_check(not c.load_from(FIXTURE, CoopCatalog.ROSTER_PATH, CoopCatalog.BATTLE_CONFIG_PATH, "res://scripts/progress/no_such_rules.gd") and not c.is_ready() and c.error.contains("missing"), "fail closed: PveRules script missing")
	_check(not c.load_from(FIXTURE, "user://no_roster.json") and not c.is_ready(), "fail closed: roster missing")
	_check(c.pick_encounter("easy", 1).is_empty(), "fail closed: unavailable catalog picks nothing")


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
	# At most 3 records: entries without a reward go first, then the earliest to expire
	var many: Array[String] = []
	for i in 5:
		clock["t"] = 2000000.0 + float(i)
		var t := Secure.random_hex(32)
		many.append(t)
		st4.put_many([{"digest": Secure.sha256(t), "result": {"seat": "s0", "i": i, "rewardable": i == 0}}])
	_check(st4.count() == 3 and not st4.find(many[0]).is_empty() and st4.find(many[1]).is_empty() and st4.find(many[2]).is_empty() and not st4.find(many[4]).is_empty(), "store: capped at max_records, non-rewardable evicted first, then oldest")
	# A broken file is kept under another name and the store starts empty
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
	# Loading only reads: expired records are not written back, so a candidate process of a
	# deployment does not compete with the live one
	var before := FileAccess.get_modified_time(abs_path)
	var saves: int = st6.save_count
	clock["t"] = float(clock["t"]) + 1000.0
	var st7 = CoopResults.new(STORE_UNIT, 100.0, 3, wc, null)
	st7.load_file()
	_check(st7.count() == 0 and st7.save_count == 0 and saves == 0 and FileAccess.get_modified_time(abs_path) == before and FileAccess.get_file_as_string(STORE_UNIT).contains(Secure.sha256(keep).hex_encode()), "store: load purges expired records in memory only (no write)")
	_check(CoopResults.utc_iso(0.0) == "1970-01-01T00:00:00Z", "store: UTC timestamps end with Z")


# --- Server without encounter content

func _test_unavailable_server() -> void:
	var lines_before := log_lines.size()
	var u = _start_server(HTTP_Y, WS_Y, {"pve_encounters_path": "user://no_such_pve_encounters.json", "web_root": "user://does_not_exist_dir", "max_rooms_per_ip_per_minute": 1000, "max_live_rooms_per_ip": 1000})
	_check(u != null, "server starts even when pve encounters are missing")
	if u == null:
		return
	_check(not u.manager.modes.has("coop_pve") and u.manager.modes.has("1v1") and u.manager.modes.has("2v2"), "missing encounters -> only coop_pve disabled (%s)" % [u.manager.modes])
	var warned := false
	for i in range(lines_before, log_lines.size()):
		var l: String = log_lines[i]
		if l.contains("\"coop_pve_unavailable\"") and l.contains("cannot read"):
			warned = true
	_check(warned, "structured log coop_pve_unavailable with reason")
	var r := await _create_coop(HTTP_Y, "easy", TEAM_HOST)
	_check(int(r["status"]) == 400 and _err_of(r) == "mode_unavailable", "coop_pve create -> 400 mode_unavailable when encounters are unavailable")
	var one := await _api(HTTP_Y, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "1v1"})
	var four := await _api(HTTP_Y, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "2v2"})
	_check(int(one["status"]) == 201 and int(four["status"]) == 201, "1v1 / 2v2 unaffected")
	u.stop()
	servers.erase(u)
	await _sleep(0.1)


# --- Create and join validation

func _test_create_validation() -> void:
	var v4 := await _create_coop(HTTP_X, "hard", TEAM_HOST, {}, 4)
	_check(int(v4["status"]) == 400 and _err_of(v4) == "version_mismatch" and int(v4.get("json", {}).get("protocol_version", 0)) == PROTO, "protocol v4 client -> version_mismatch (server says %d)" % PROTO)
	var story := await _create_coop(HTTP_X, "hard", TEAM_HOST, {}, PROTO, "coop_story")
	_check(int(story["status"]) == 400 and _err_of(story) == "bad_request", "removed mode coop_story -> bad_request")
	var cases := [
		[null, TEAM_HOST, "invalid_difficulty"], ["extreme", TEAM_HOST, "invalid_difficulty"], [3, TEAM_HOST, "invalid_difficulty"],
		["", TEAM_HOST, "invalid_difficulty"], ["Hard", TEAM_HOST, "invalid_difficulty"],
		["hard", null, "invalid_team"], ["hard", ["bulbasaur", "charmander"], "invalid_team"],
		["hard", ["bulbasaur", "bulbasaur", "squirtle"], "invalid_team"], ["hard", ["ivysaur", "charmander", "squirtle"], "invalid_team"],
		["hard", "bulbasaur", "invalid_team"],
	]
	var all_ok := true
	for c in cases:
		var r := await _create_coop(HTTP_X, c[0], c[1])
		if int(r["status"]) != 400 or _err_of(r) != str(c[2]):
			all_ok = false
			printerr("create case failed: ", c, " -> ", r.get("json", {}))
	_check(all_ok, "invalid difficulty / team rejected with 400 invalid_difficulty / invalid_team")
	var unknown := await _api(HTTP_X, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "coop"})
	_check(int(unknown["status"]) == 400 and _err_of(unknown) == "bad_request", "unknown mode -> bad_request")
	var created := await _create_coop(HTTP_X, "normal", TEAM_HOST)
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201 and str(cj.get("seat", "")) == "s0" and str(cj.get("side", "")) == "a1" and str(cj.get("team", "")) == "A" and str(cj.get("mode", "")) == "coop_pve" and str(cj.get("difficulty", "")) == "normal" and cj.get("roster", []) == TEAM_HOST and int(cj.get("protocol_version", 0)) == PROTO and not cj.has("stage_id"), "coop create -> s0 / a1 / A with difficulty and roster (%s)" % [cj])
	var invite := str(cj.get("invite_token", ""))
	var no_team := await _join_coop(HTTP_X, invite, null)
	_check(int(no_team["status"]) == 400 and _err_of(no_team) == "invalid_team", "join without team -> invalid_team")
	var bad_team := await _join_coop(HTTP_X, invite, ["bulbasaur", "ivysaur", "pidgey"])
	_check(int(bad_team["status"]) == 400 and _err_of(bad_team) == "invalid_team", "join with evolved form -> invalid_team")
	var joined := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	var jj: Dictionary = joined.get("json", {})
	_check(int(joined["status"]) == 200 and str(jj.get("seat", "")) == "s1" and str(jj.get("side", "")) == "a2" and str(jj.get("team", "")) == "A" and jj.get("roster", []) == TEAM_GUEST and str(jj.get("difficulty", "")) == "normal", "coop join -> s1 / a2 / A (both humans on team A) with difficulty")
	var third := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	_check(int(third["status"]) == 409 and _err_of(third) == "room_full", "AI seats take no invite slot: 3rd human -> room_full")
	var st := await _api(HTTP_X, "GET", "/api/rooms/" + str(cj.get("room_id", "")), null, str(cj.get("session_token", "")))
	var room: Dictionary = st.get("json", {}).get("room", {})
	var seats: Dictionary = room.get("seats", {})
	var b1: Dictionary = seats.get("b1", {})
	var b2: Dictionary = seats.get("b2", {})
	var s0: Dictionary = seats.get("s0", {})
	_check(seats.size() == 4 and bool(b1.get("bot", false)) and not bool(s0.get("bot", true)) and str(b1.get("team", "")) == "B" and b1.get("roster", null) == [] and b1.has("profile") and str(b1.get("profile", "x")) == "" and b2.get("roster", null) == [], "RoomState: b1 / b2 bot pseudo-seats with empty roster / profile before the battle (%s)" % [b1])
	_check(str(room.get("difficulty", "")) == "normal" and room.has("encounter") and room["encounter"] == null and not room.has("stage_id") and not s0.has("eligible") and not b1.has("eligible"), "RoomState: difficulty, encounter null before start, no stage_id / eligible")
	_check(int(room.get("match_seq", -1)) == 0 and (room.get("rematch", {}) as Dictionary).size() == 2 and s0.get("roster", []) == TEAM_HOST, "RoomState: match_seq 0, rematch only for humans, seat roster")
	var ws := await _ws_open(WS_X)
	ws.send({"t": "hello", "v": 4, "room_id": str(cj.get("room_id", "")), "session_token": str(cj.get("session_token", ""))})
	await _wait(func() -> bool: return ws.closed, 2.0)
	_check(str(ws.take("error").get("code", "")) == "version_mismatch", "protocol v4 WS hello -> version_mismatch")
	var cv4 := await _claim(HTTP_X, "/api/coop/result", "ab".repeat(32), {}, 4)
	var av4 := await _claim(HTTP_X, "/api/coop/ack", "ab".repeat(32), {}, 4)
	_check(int(cv4["status"]) == 400 and _err_of(cv4) == "version_mismatch" and int(av4["status"]) == 400 and _err_of(av4) == "version_mismatch", "protocol v4 claim / ack -> version_mismatch")
	# The host leaves before the start: the room closes
	var lv := await _api(HTTP_X, "POST", "/api/rooms/%s/leave" % str(cj.get("room_id", "")), null, str(cj.get("session_token", "")))
	_check(str(lv.get("json", {}).get("room", {}).get("close_reason", "")) == "host_left", "host leaves before battle -> room closed host_left")
	var closed := await _join_coop(HTTP_X, invite, TEAM_GUEST)
	_check(int(closed["status"]) == 410, "invite after host left -> 410")


# --- Win, claims, rematch and host leaving

func _test_coop_win_rematch_leave(x) -> void:
	stub_time_limit = 1.0
	var sims_before := sims.size()
	var r := await _setup_coop(HTTP_X, WS_X, false, "hard")
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	# No entry requirement: two ready messages, even with an old eligible: false, start the
	# countdown and the battle
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true, "eligible": false})
	var started := await _wait(func() -> bool: return s0.has("start") and s1.has("start"), 3.0)
	_check(started and sims.size() == sims_before + 2, "both ready -> two 1v1 matches")
	_check(_countdown_hides_encounter(s0), "planning RoomState reveals both AI rosters")
	var st0: Dictionary = s0.take("start")
	var st1: Dictionary = s1.take("start")
	var t0 := str(st0.get("claim_token", ""))
	var t1 := str(st1.get("claim_token", ""))
	claim_tokens.append_array([t0, t1])
	_check(_is_hex(t0, 64) and _is_hex(t1, 64) and t0 != t1, "start carries a 32-byte claim_token per seat")
	_check(int(st0.get("match_seq", 0)) == 1 and _is_hex(str(st0.get("battle_id", "")), 32) and str(st0.get("battle_id", "")) == str(st1.get("battle_id", "")) and str(st0.get("difficulty", "")) == "hard" and not st0.has("stage_id"), "start: match_seq 1, shared battle_id, difficulty, no stage_id")
	_check(st0.get("encounter", null) is Dictionary and st0.get("encounter") == st1.get("encounter") and not st0.has("seed") and bool(st0.get("seed_hidden", false)), "start: same encounter for both seats, seed hidden")
	var sim = sims[sims.size() - 2]
	var guest_sim = sims[sims.size() - 1]
	var mp: Dictionary = sim.match_param
	var rosters := {}
	for s in mp.get("seats", []):
		rosters[str(s["side"])] = s["roster"]
	_check(str(mp.get("mode", "")) == "1v1" and rosters.get("player", []) == TEAM_HOST and guest_sim.match_param.seats[0].roster == TEAM_GUEST, "coop matches use each player's own roster")
	await _wait(func() -> bool: return s0.last_room().get("encounter", null) is Dictionary, 1.0)
	var room0: Dictionary = s0.last_room()
	var why := _encounter_matches(room0, sim, st0)
	_check(why == "", "encounter: RoomState / start / match params / tactics / terrain follow the picked template (%s)" % why)
	var tid1 := str((room0["encounter"] as Dictionary).get("template_id", ""))
	_check(_coop_pool("hard").has(tid1), "hard room picks a hard coop template (%s)" % tid1)
	_check(sim.draw_seeds.size() == 2 and int(sim.draw_seeds["opponent"]) != int(sim.draw_seeds["player"]), "independent draw seeds in each lane")
	var fin := await _wait(func() -> bool: return _state_of(s0) == "finished" and s0.has("coop_result") and s1.has("coop_result"), 4.0)
	var res0: Dictionary = _last_coop_result(s0)
	var res1: Dictionary = _last_coop_result(s1)
	var c0: Dictionary = res0.get("result", {})
	var c1: Dictionary = res1.get("result", {})
	_check(fin, "battle finished and both seats got coop_result")
	_check(_sorted_keys(c0) == RESULT_KEYS and _sorted_keys(c1) == RESULT_KEYS, "coop_result has exactly the v5 contract fields (%s)" % [_sorted_keys(c0)])
	_check(str(c0["room_id"]) == str(r["room_id"]) and str(c0["difficulty"]) == "hard" and str(c0["template_id"]) == tid1 and str(c0["battle_id"]) == str(st0["battle_id"]) and str(c0["winner_team"]) == "A" and str(c0["seat"]) == "s0" and str(c1["seat"]) == "s1" and str(c0["side"]) == "a1" and str(c1["side"]) == "a2" and str(c0["reason"]) == "time_limit" and int(c0["match_seq"]) == 1, "coop_result: room / difficulty / template / battle / winner A / per-seat")
	_check(bool(c0["rewardable"]) and bool(c1["rewardable"]), "win with both online -> rewardable for both")
	_check(_is_utc_z(str(c0["finished_at_utc"])), "finished_at_utc is UTC with Z (%s)" % str(c0["finished_at_utc"]))
	_check(str(res0.get("claim_token", "")) == t0 and str(res1.get("claim_token", "")) == t1, "WS coop_result carries only the seat's own claim_token")
	_check(not _received_text(s0).contains(t1) and not _received_text(s1).contains(t0), "privacy: a seat never receives the other seat's claim_token")
	# The stored file has two records and only digests
	var text := FileAccess.get_file_as_string(STORE_X)
	_check(x.results.count() >= 2 and not text.contains(t0) and not text.contains(t1) and text.contains(Secure.sha256(t0).hex_encode()), "results persisted atomically with SHA-256 keys only")
	var g0 := await _claim(HTTP_X, "/api/coop/result", t0)
	var gr0: Dictionary = g0.get("json", {}).get("result", {})
	_check(int(g0["status"]) == 200 and str(gr0.get("seat", "")) == "s0" and str(gr0.get("battle_id", "")) == str(c0["battle_id"]) and str(gr0.get("difficulty", "")) == "hard" and str(gr0.get("template_id", "")) == tid1 and bool(gr0.get("rewardable", false)) and int(g0.get("json", {}).get("protocol_version", 0)) == PROTO, "POST /api/coop/result returns the seat's result")
	var g1 := await _claim(HTTP_X, "/api/coop/result", t1)
	_check(str(g1.get("json", {}).get("result", {}).get("seat", "")) == "s1", "s1's token returns s1's result")
	var unk := await _claim(HTTP_X, "/api/coop/result", Secure.random_hex(32))
	var mal := await _claim(HTTP_X, "/api/coop/result", "zz")
	var none := await _claim(HTTP_X, "/api/coop/result", null)
	_check(int(unk["status"]) == 404 and _err_of(unk) == "claim_not_found" and int(mal["status"]) == 404 and int(none["status"]) == 404, "unknown / malformed / missing claim_token -> 404 claim_not_found")
	keeper = {"token": t1, "battle_id": str(c1["battle_id"]), "seat": "s1"}
	# Reconnecting to a finished room delivers the seat's coop_result again, and RoomState still
	# shows the opponent
	var s1_token := str((r["seats"]["s1"] as Dictionary)["token"])
	await _drop(s1)
	s1 = await _ws_hello(WS_X, str(r["room_id"]), s1_token)
	(r["seats"]["s1"] as Dictionary)["w"] = s1
	await _wait(func() -> bool: return s1.has("coop_result"), 2.0)
	_check(str(_last_coop_result(s1).get("claim_token", "")) == t1 and str(s1.last_room().get("encounter", {}).get("template_id", "")) == tid1, "reconnect in finished -> own coop_result re-sent, encounter still shown")
	# Next match: fixed candidates that survive a reconnect; the host chooses, the teammate
	# confirms, the room stays
	stub_time_limit = 600.0
	var choices: Array = s0.last_room().get("next_opponents", [])
	_check(choices.size() >= 1 and str((choices[0] as Dictionary).get("template_id", "")) != tid1,
		"finished coop room offers a different next opponent")
	var choice_id := str((choices[0] as Dictionary).get("template_id", "")) if not choices.is_empty() else ""
	var guest_select := _intent(s1, {"t": "select_opponent", "template_id": choice_id})
	await _wait(func() -> bool: return s1.has_ack(guest_select), 2.0)
	_check(str(s1.take_ack(guest_select).get("reason", "")) == "not_host", "only host selects next opponent")
	var choose := _intent(s0, {"t": "select_opponent", "template_id": choice_id})
	await _wait(func() -> bool: return s0.has_ack(choose) and str(s1.last_room().get("selected_next_opponent", "")) == choice_id, 2.0)
	_check(bool(s0.take_ack(choose).get("ok", false)) and bool(s1.last_room().get("rematch", {}).get("s0", false)),
		"host choice is shared and counts as host vote")
	await _sleep(0.2)
	_check(_state_of(s0) == "finished", "host choice waits for guest confirmation")
	# A finished room refuses team changes; the preparation of the next match allows and validates
	# them
	var early_team := _intent(s1, {"t": "set_team", "team": NEXT_TEAM})
	await _wait(func() -> bool: return s1.has_ack(early_team), 2.0)
	_check(str(s1.take_ack(early_team).get("reason", "")) == "invalid_state", "set_team while finished -> invalid_state")
	_intent(s1, {"t": "rematch"})
	await _wait(func() -> bool: return _state_of(s0) == "planning" and str(s0.last_room().get("encounter", {}).get("template_id", "")) == choice_id, 2.0)
	var planning_room: Dictionary = s0.last_room()
	_check(int(planning_room.get("coop_round", -1)) == 0 and (planning_room.get("coop_outcomes", {1: 1}) as Dictionary).is_empty() and str(planning_room.get("coop_survivor", "x")) == "",
		"next planning clears the previous duel's round / outcomes / survivor (%s)" % [planning_room])
	var bad_team := _intent(s1, {"t": "set_team", "team": ["bulbasaur", "bulbasaur", "pidgey"]})
	await _wait(func() -> bool: return s1.has_ack(bad_team), 2.0)
	_check(str(s1.take_ack(bad_team).get("reason", "")) == "invalid_team", "second planning still validates the team")
	var short_team := _intent(s1, {"t": "set_team", "team": ["abra", "machop"]})
	await _wait(func() -> bool: return s1.has_ack(short_team), 2.0)
	_check(str(s1.take_ack(short_team).get("reason", "")) == "invalid_team", "second planning rejects a two-member team")
	_intent(s1, {"t": "ready", "ready": true})
	await _wait(func() -> bool: return bool(s0.last_room().get("seats", {}).get("s1", {}).get("ready", false)), 2.0)
	var re_team := _intent(s1, {"t": "set_team", "team": NEXT_TEAM})
	await _wait(func() -> bool: return s1.has_ack(re_team) and s0.last_room().get("seats", {}).get("s1", {}).get("roster", []) == NEXT_TEAM, 2.0)
	var re_room: Dictionary = s0.last_room()
	_check(bool(s1.take_ack(re_team).get("ok", false)) and not bool(re_room.get("seats", {}).get("s1", {}).get("ready", true)) and _state_of(s0) == "planning",
		"second planning accepts a new team and clears that seat's ready")
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true})
	var again := await _wait(func() -> bool: return s0.has("start") and s1.has("start"), 3.0)
	_check(sims[sims.size() - 1].match_param.seats[0].roster == NEXT_TEAM and sims[sims.size() - 2].match_param.seats[0].roster == TEAM_HOST,
		"second duel uses the re-formed guest team and the host's unchanged team")
	var late_team := _intent(s1, {"t": "set_team", "team": TEAM_GUEST})
	await _wait(func() -> bool: return s1.has_ack(late_team), 2.0)
	_check(str(s1.take_ack(late_team).get("reason", "")) == "invalid_state", "set_team during the duel -> invalid_state")
	var rs0: Dictionary = s0.take("start")
	var rs1: Dictionary = s1.take("start")
	var n0 := str(rs0.get("claim_token", ""))
	var n1 := str(rs1.get("claim_token", ""))
	claim_tokens.append_array([n0, n1])
	_check(again and int(rs0.get("match_seq", 0)) == 2 and str(rs0.get("battle_id", "")) != str(st0.get("battle_id", "")), "rematch -> match_seq 2 and a new battle_id")
	_check(_is_hex(n0, 64) and n0 != t0 and n1 != t1 and n0 != n1, "rematch -> new claim tokens")
	await _wait(func() -> bool: return int(s0.last_room().get("match_seq", 0)) == 2 and _state_of(s0) == "playing", 1.0)
	var sim2 = sims[sims.size() - 2]
	var room2: Dictionary = s0.last_room()
	var why2 := _encounter_matches(room2, sim2, rs0)
	var tid2 := str(room2.get("encounter", {}).get("template_id", ""))
	_check(why2 == "" and tid2 == choice_id and _coop_pool("hard").has(tid2), "next match uses selected opponent (%s -> %s %s)" % [tid1, tid2, why2])
	var ping_seq := _intent(s0, {"t": "team_ping", "kind": "focus"})
	await _wait(func() -> bool: return s0.has_ack(ping_seq) and s1.has("team_ping"), 2.0)
	_check(bool(s0.take_ack(ping_seq).get("ok", false)) and str(s1.take("team_ping").get("kind", "")) == "focus",
		"co-op focus signal reaches teammate")
	var spam_seq := _intent(s0, {"t": "team_ping", "kind": "focus"})
	await _wait(func() -> bool: return s0.has_ack(spam_seq), 2.0)
	_check(str(s0.take_ack(spam_seq).get("reason", "")) == "cooldown", "team signals are rate limited")
	# Reconnecting during the battle: start repeats the claim_token and the encounter
	await _drop(s1)
	await _wait(func() -> bool: return s0.has("paused"), 2.0)
	s1 = await _ws_hello(WS_X, str(r["room_id"]), s1_token)
	(r["seats"]["s1"] as Dictionary)["w"] = s1
	await _wait(func() -> bool: return s1.has("start"), 2.0)
	_check(str(_last_start(s1).get("claim_token", "")) == n1 and int(_last_start(s1).get("match_seq", 0)) == 2 and str(_last_start(s1).get("encounter", {}).get("template_id", "")) == tid2, "reconnect mid-battle -> start re-sends the same claim_token and encounter")
	await _wait(func() -> bool: return s0.has("resumed"), 2.0)
	# The difficulty cannot change during a battle
	var sd := _intent(s0, {"t": "set_difficulty", "difficulty": "easy"})
	await _wait(func() -> bool: return s0.has_ack(sd), 2.0)
	_check(str(s0.take_ack(sd).get("reason", "")) == "invalid_state", "set_difficulty while playing -> invalid_state")
	# A leaving host loses only the own lane; the other player finishes theirs
	var guest_lane = sims[sims.size() - 1]
	guest_lane.drain_a = 0.4
	guest_lane.drain_b = 0.01
	guest_lane.time_limit = guest_lane.elapsed + 0.3
	_intent(s0, {"t": "leave"})
	var ff := await _wait(func() -> bool: return _state_of(s1) == "finished" and str(_last_coop_result(s1).get("result", {}).get("battle_id", "")) == str(rs1.get("battle_id", "")), 3.0)
	var fr: Dictionary = s1.last_room().get("result", {})
	var cr1: Dictionary = _last_coop_result(s1).get("result", {})
	_check(ff and str(fr.get("winner_team", "")) == "B" and str(fr.get("reason", "")) == "forfeit" and str(fr.get("forfeit_seat", "")) == "s0", "host leaves mid-battle -> team A forfeits")
	_check(str(cr1.get("reason", "")) == "knockout" and str(cr1.get("winner_team", "")) == "B" and str(cr1.get("template_id", "")) == tid2 and not bool(cr1.get("rewardable", true)), "partner finishes own lane after host leaves")
	var hl := await _claim(HTTP_X, "/api/coop/result", n0)
	var hr: Dictionary = hl.get("json", {}).get("result", {})
	_check(int(hl["status"]) == 200 and str(hr.get("reason", "")) == "left" and not bool(hr.get("rewardable", true)), "leaving seat's result retrievable: reason left, not rewardable")
	var rem := _intent(s1, {"t": "rematch"})
	await _wait(func() -> bool: return s1.has_ack(rem), 2.0)
	_check(str(s1.take_ack(rem).get("reason", "")) == "opponent_left", "rematch needs both humans")
	await _leave_all(r)


# Each rematch draws again with another template, and a new difficulty applies to the next result.
func _test_rematch_rotation() -> void:
	stub_time_limit = 0.4
	var r := await _setup_coop(HTTP_X, WS_X, true, "easy")
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	var ids: Array = []
	var ok := true
	for round in 4:
		var fin := await _wait(func() -> bool: return _state_of(s0) == "finished" and int(_last_coop_result(s0).get("result", {}).get("match_seq", 0)) == round + 1, 3.0)
		var res: Dictionary = _last_coop_result(s0).get("result", {})
		ids.append(str(res.get("template_id", "")))
		claim_tokens.append(str(_last_coop_result(s0).get("claim_token", "")))
		claim_tokens.append(str(_last_coop_result(s1).get("claim_token", "")))
		if not fin or str(res.get("difficulty", "")) != "easy":
			ok = false
		if round == 3:
			break
		_intent(s0, {"t": "rematch"})
		_intent(s1, {"t": "rematch"})
		await _wait(func() -> bool: return _state_of(s0) == "planning", 2.0)
		_intent(s0, {"t": "ready", "ready": true})
		_intent(s1, {"t": "ready", "ready": true})
		await _wait(func() -> bool: return int(s0.last_room().get("match_seq", 0)) == round + 2, 3.0)
	var adjacent_ok := true
	for i in range(1, ids.size()):
		if ids[i] == ids[i - 1] or not _coop_pool("easy").has(ids[i]):
			adjacent_ok = false
	_check(ok and ids.size() == 4 and adjacent_ok and _coop_pool("easy").has(ids[0]), "4 rematches: every match regenerated, no template twice in a row (%s)" % [ids])
	# A new difficulty in a finished room clears votes and opponent and applies to the next match
	_intent(s0, {"t": "rematch"})
	await _wait(func() -> bool: return bool(s1.last_room().get("rematch", {}).get("s0", false)), 2.0)
	var guest_try := _intent(s1, {"t": "set_difficulty", "difficulty": "hard"})
	await _wait(func() -> bool: return s1.has_ack(guest_try), 2.0)
	_check(str(s1.take_ack(guest_try).get("reason", "")) == "not_host", "guest cannot change difficulty after a match")
	var ch := _intent(s0, {"t": "set_difficulty", "difficulty": "normal"})
	await _wait(func() -> bool: return s0.has_ack(ch) and str(s1.last_room().get("difficulty", "")) == "normal", 2.0)
	var rm: Dictionary = s1.last_room()
	_check(bool(s0.take_ack(ch).get("ok", false)) and _state_of(s1) == "finished" and not bool(rm.get("rematch", {}).get("s0", true)) and rm.get("encounter", "x") == null and (rm.get("seats", {}).get("b1", {}).get("roster", [1]) as Array).is_empty(), "set_difficulty in finished -> rematch votes cleared, previous encounter cleared")
	_intent(s0, {"t": "rematch"})
	_intent(s1, {"t": "rematch"})
	await _wait(func() -> bool: return _state_of(s0) == "planning", 2.0)
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true})
	var fin5 := await _wait(func() -> bool: return int(_last_coop_result(s0).get("result", {}).get("match_seq", 0)) == 5, 4.0)
	var r5: Dictionary = _last_coop_result(s0).get("result", {})
	claim_tokens.append(str(_last_coop_result(s0).get("claim_token", "")))
	claim_tokens.append(str(_last_coop_result(s1).get("claim_token", "")))
	_check(fin5 and str(r5.get("difficulty", "")) == "normal" and _coop_pool("normal").has(str(r5.get("template_id", ""))), "next match uses the new difficulty (%s)" % [r5])
	stub_time_limit = 600.0
	await _leave_all(r)


func _test_coop_loss() -> void:
	stub_time_limit = 1.0
	stub_hook = func(s) -> void:
		s.drain_a = 0.3
		s.drain_b = 0.01
	var r := await _setup_coop(HTTP_X, WS_X, true, "normal")
	stub_hook = Callable()
	var s0 := _client(r, "s0")
	var fin := await _wait(func() -> bool: return s0.has("coop_result"), 4.0)
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(c0.get("winner_team", "")) == "B" and str(c0.get("reason", "")) == "time_limit" and str(c0.get("difficulty", "")) == "normal" and not bool(c0.get("rewardable", true)), "AI team wins -> winner_team B, not rewardable (%s)" % [c0])
	stub_time_limit = 600.0
	await _leave_all(r)


# A disconnect pauses the whole match, and after the grace period team A loses; no AI wins in the
# player's place.
func _test_coop_disconnect_forfeit() -> void:
	stub_time_limit = 600.0
	var r := await _setup_coop(HTTP_X, WS_X, true)
	var s0 := _client(r, "s0")
	var t1 := str(((r["seats"]["s1"] as Dictionary)["start"] as Dictionary).get("claim_token", ""))
	var host_lane = sims[sims.size() - 2]
	host_lane.drain_a = 0.4
	host_lane.drain_b = 0.01
	host_lane.time_limit = host_lane.elapsed + 0.2
	await _drop(_client(r, "s1"))
	var paused := await _wait(func() -> bool: return s0.has("paused"), 2.0)
	_check(paused and bool(s0.last_room().get("paused", false)), "human disconnect -> battle paused")
	var fin := await _wait(func() -> bool: return _state_of(s0) == "finished", GRACE + 2.0)
	var res: Dictionary = s0.last_room().get("result", {})
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(res.get("winner_team", "")) == "B" and str(res.get("forfeit_seat", "")) == "s1", "grace expired -> team A forfeits")
	_check(str(c0.get("reason", "")) == "knockout" and not bool(c0.get("rewardable", true)), "online partner completes own lane without reward")
	var g := await _claim(HTTP_X, "/api/coop/result", t1)
	_check(str(g.get("json", {}).get("result", {}).get("reason", "")) == "disconnected", "disconnected seat's stored result: reason disconnected")
	_intent(s0, {"t": "leave"})
	await _wait(func() -> bool: return s0.closed, 2.0)


# With no pauses left the battle goes on: a seat offline at the win gets reason disconnected and no
# reward, the teammate gets theirs.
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
	for i in 2:
		var sim = sims[sims.size() - 1 - i]
		sim.time_limit = sim.elapsed + 0.2
	var fin := await _wait(func() -> bool: return s0.has("coop_result"), 1.2)
	var c0: Dictionary = _last_coop_result(s0).get("result", {})
	_check(fin and str(c0.get("winner_team", "")) == "A" and bool(c0.get("rewardable", false)), "online seat wins -> rewardable")
	var g := await _claim(HTTP_X, "/api/coop/result", t1)
	var c1: Dictionary = g.get("json", {}).get("result", {})
	_check(str(c1.get("winner_team", "")) == "A" and str(c1.get("reason", "")) == "disconnected" and not bool(c1.get("rewardable", true)), "seat offline at the end -> disconnected, not rewardable (%s)" % [c1])
	_intent(s0, {"t": "leave"})
	await _wait(func() -> bool: return s0.closed, 2.0)


# --- Changing difficulty and team

func _test_set_difficulty_team() -> void:
	var r := await _setup_coop(HTTP_X, WS_X, false, "easy")
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	_intent(s0, {"t": "ready", "ready": true})
	await _wait(func() -> bool: return bool(s1.last_room().get("seats", {}).get("s0", {}).get("ready", false)), 2.0)
	var a := _intent(s1, {"t": "set_difficulty", "difficulty": "hard"})
	await _wait(func() -> bool: return s1.has_ack(a), 2.0)
	_check(str(s1.take_ack(a).get("reason", "")) == "not_host", "guest cannot change difficulty")
	var b := _intent(s0, {"t": "set_difficulty", "difficulty": "extreme"})
	await _wait(func() -> bool: return s0.has_ack(b), 2.0)
	_check(str(s0.take_ack(b).get("reason", "")) == "invalid_difficulty", "unknown difficulty -> invalid_difficulty")
	var nb := _intent(s0, {"t": "set_difficulty", "difficulty": 2})
	await _wait(func() -> bool: return s0.has_ack(nb), 2.0)
	_check(str(s0.take_ack(nb).get("reason", "")) == "bad_message", "non-string difficulty -> bad_message")
	var same := _intent(s0, {"t": "set_difficulty", "difficulty": "easy"})
	await _wait(func() -> bool: return s0.has_ack(same), 2.0)
	await _sleep(0.1)
	_check(bool(s0.take_ack(same).get("ok", false)) and bool(s1.last_room().get("seats", {}).get("s0", {}).get("ready", false)), "same difficulty -> ok, readiness kept")
	var c := _intent(s0, {"t": "set_difficulty", "difficulty": "hard"})
	await _wait(func() -> bool: return s0.has_ack(c) and str(s1.last_room().get("difficulty", "")) == "hard", 2.0)
	var room: Dictionary = s1.last_room()
	var changed: Dictionary = s0.take_ack(c)
	_check(bool(changed.get("ok", false)) and not bool(room.get("seats", {}).get("s0", {}).get("ready", true)) and room.get("encounter", null) is Dictionary and _state_of(s1) == "planning", "host changes difficulty -> new opponent preview and readiness reset (%s / %s)" % [changed, room])
	# A new difficulty during the countdown cancels it and restarts the 60 s preparation
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true})
	await _wait(func() -> bool: return _state_of(s1) == "countdown", 2.0)
	var d := _intent(s0, {"t": "set_difficulty", "difficulty": "normal"})
	await _wait(func() -> bool: return s0.has_ack(d) and _state_of(s1) == "planning", 2.0)
	var rd: Dictionary = s1.last_room()
	_check(bool(s0.take_ack(d).get("ok", false)) and _state_of(s1) == "planning" and str(rd.get("difficulty", "")) == "normal" and not bool(rd.get("seats", {}).get("s0", {}).get("ready", true)) and not bool(rd.get("seats", {}).get("s1", {}).get("ready", true)) and not s0.has("start"), "set_difficulty during countdown -> planning, both unready")
	var e := _intent(s1, {"t": "set_team", "team": ["bulbasaur", "ivysaur", "pidgey"]})
	await _wait(func() -> bool: return s1.has_ack(e), 2.0)
	_check(str(s1.take_ack(e).get("reason", "")) == "invalid_team", "set_team with evolved form -> invalid_team")
	var f := _intent(s1, {"t": "set_team", "team": ["abra", "machop", "onix"]})
	await _wait(func() -> bool: return s1.has_ack(f) and s0.last_room().get("seats", {}).get("s1", {}).get("roster", []) == ["abra", "machop", "onix"], 2.0)
	_check(bool(s1.take_ack(f).get("ok", false)), "set_team updates the seat roster")
	# The old eligible field is ignored, whatever its type
	var el := _intent(s1, {"t": "ready", "ready": true, "eligible": "yes"})
	await _wait(func() -> bool: return s1.has_ack(el), 2.0)
	_check(bool(s1.take_ack(el).get("ok", false)), "v4 eligible field is ignored on ready")
	# The removed set_stage is an unknown message type
	var ss := _intent(s0, {"t": "set_stage", "stage_id": "stage_01"})
	await _wait(func() -> bool: return s0.has("error"), 2.0)
	_check(str(s0.take("error").get("code", "")) == "bad_message" and not s0.has_ack(ss), "removed set_stage -> error bad_message")
	await _leave_all(r)
	# Other rooms refuse set_difficulty
	var one := await _setup_1v1(HTTP_X, WS_X, false)
	var h: WsClient = one["host"]
	var g := _intent(h, {"t": "set_difficulty", "difficulty": "easy"})
	await _wait(func() -> bool: return h.has_ack(g), 2.0)
	_check(str(h.take_ack(g).get("reason", "")) == "invalid_state", "set_difficulty in a 1v1 room -> invalid_state")
	var change := _intent(h, {"t": "set_team", "team": ["abra", "machop", "onix"]})
	await _wait(func() -> bool: return h.has_ack(change) and h.last_room().get("seats", {}).get("s0", {}).get("roster", []) == ["abra", "machop", "onix"], 2.0)
	var changed_ack: Dictionary = h.take_ack(change)
	_check(bool(changed_ack.get("ok", false)), "1v1 room accepts a team change before battle (%s, state %s)" % [changed_ack, _state_of(h)])
	_intent(one["guest"], {"t": "leave"})
	_intent(h, {"t": "leave"})
	await _wait(func() -> bool: return h.closed, 2.0)


# A teammate leaving the preparation frees the seat at once; the room waits, and the same invite
# works again.
func _test_guest_leaves_planning() -> void:
	var r := await _setup_coop(HTTP_X, WS_X, false, "hard")
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	await _wait(func() -> bool: return _state_of(s0) == "planning", 2.0)
	_check(_state_of(s0) == "planning", "both joined -> planning")
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "leave"})
	var vacated := await _wait(func() -> bool: return s1.closed and _state_of(s0) == "waiting_for_guest" and not bool(s0.last_room().get("seats", {}).get("s1", {}).get("joined", true)), 2.0)
	var room: Dictionary = s0.last_room()
	_check(vacated and s1.closed and not bool(room.get("seats", {}).get("s0", {}).get("ready", true)) and (room.get("seats", {}).get("b1", {}).get("roster", [1]) as Array).is_empty(),
		"guest leaving during planning frees the seat at once, host back to waiting (%s)" % [room.get("state", "")])
	var again := await _join_coop(HTTP_X, str(r["invite"]), TEAM_GUEST)
	_check(int(again["status"]) == 200 or int(again["status"]) == 201, "same invite can be used again after leaving in planning (%s)" % again["status"])
	var tok := str(again.get("json", {}).get("session_token", ""))
	var s1b: WsClient = await _ws_hello(WS_X, str(r["room_id"]), tok)
	(r["seats"]["s1"] as Dictionary)["w"] = s1b
	var replanned := await _wait(func() -> bool: return _state_of(s0) == "planning", 2.0)
	_check(replanned, "rejoined guest -> planning again")
	await _leave_all(r)


# No valid opponent: no start, preparation cancelled, encounter_unavailable sent; it works again
# after a repair.
func _test_encounter_unavailable(x) -> void:
	var saved: Dictionary = x.catalog.data
	var bad: Dictionary = fixture.duplicate(true)
	for t in bad["templates"]:
		if (t as Dictionary).has("coop"):
			((t as Dictionary)["coop"] as Array)[0]["roster"] = ["agumon", "gabumon", "patamon"]
	x.catalog.data = bad
	var sims_before := sims.size()
	var r := await _setup_coop(HTTP_X, WS_X, false, "hard")
	var s0 := _client(r, "s0")
	var s1 := _client(r, "s1")
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true})
	var got := await _wait(func() -> bool: return s0.has("error") and s1.has("error"), 2.0)
	await _sleep(0.4)
	var room: Dictionary = s0.last_room()
	_check(got and str(s0.take("error").get("code", "")) == "encounter_unavailable" and _state_of(s0) == "both_joined" and not bool(room.get("seats", {}).get("s0", {}).get("ready", true)) and not s0.has("start") and sims.size() == sims_before, "unknown creature in AI roster -> no battle, encounter_unavailable, readiness reset")
	x.catalog.data = saved
	_intent(s0, {"t": "ready", "ready": true})
	_intent(s1, {"t": "ready", "ready": true})
	var ok := await _wait(func() -> bool: return s0.has("start") and s1.has("start"), 3.0)
	_check(ok, "valid encounters again -> battle starts")
	claim_tokens.append(str(s0.take("start").get("claim_token", "")))
	claim_tokens.append(str(s1.take("start").get("claim_token", "")))
	await _leave_all(r)


# --- Coexistence with other modes

func _test_coexist() -> void:
	stub_time_limit = 600.0
	var one := await _setup_1v1(HTTP_X, WS_X, true)
	var four := await _setup_2v2(HTTP_X, WS_X, true)
	var co := await _setup_coop(HTTP_X, WS_X, true)
	var h: WsClient = one["host"]
	var rs: Dictionary = h.last_room()
	var hs: Dictionary = rs.get("seats", {}).get("s0", {})
	_check(str(rs.get("difficulty", "?")) == "" and rs.has("encounter") and rs["encounter"] == null and not rs.has("stage_id") and hs.has("bot") and not bool(hs["bot"]) and not hs.has("eligible") and int(rs.get("match_seq", 0)) == 1 and (rs.get("seats", {}) as Dictionary).size() == 2, "1v1 RoomState: empty difficulty, encounter null, bot false, match_seq 1")
	var hst := _last_start(h)
	_check(int(hst.get("match_seq", 0)) == 1 and not hst.has("claim_token") and not hst.has("battle_id") and not hst.has("encounter"), "1v1 start: match_seq, no claim_token / encounter")
	var fs := _last_start(_client(four, "s1"))
	var frs: Dictionary = _client(four, "s1").last_room()
	_check(int(fs.get("match_seq", 0)) == 1 and not fs.has("claim_token") and str(_client(four, "s1").last_room().get("seats", {}).get("s1", {}).get("side", "")) == "b1" and (frs.get("seats", {}) as Dictionary).size() == 4, "2v2 PvP unchanged: s1 -> b1, no claim_token")
	var four_sim = null
	for s in sims:
		if str(s.mode) == "2v2" and not (s.match_param.get("seats", []) as Array).is_empty() and not ((s.match_param["seats"] as Array)[0] as Dictionary).has("roster"):
			four_sim = s
	_check(four_sim != null and str(four_sim.terrain) == "neutral", "2v2 PvP: no seat bonus / opening terrain from the server")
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


# --- Drain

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
	var refused := await _create_coop(HTTP_X, "hard", TEAM_HOST)
	_check(int(refused["status"]) == 503 and _err_of(refused) == "server_draining", "draining -> coop create 503")
	for i in 2:
		var sim = sims[sims.size() - 1 - i]
		sim.time_limit = sim.elapsed + 0.1
	await _wait(func() -> bool: return p0.has("coop_result"), 2.0)
	var rem := _intent(p0, {"t": "rematch"})
	await _wait(func() -> bool: return p0.has_ack(rem), 2.0)
	_check(_state_of(p0) == "finished" and str(p0.take_ack(rem).get("reason", "")) == "server_draining", "coop battle finished under drain; rematch refused")
	x.manager.set_draining(false, x.clock.call())
	await _leave_all(playing)


# --- Capacity and the claim endpoint

func _test_capacity_and_claim_api() -> void:
	var a := await _create_coop(HTTP_Z, "hard", TEAM_HOST)
	var b := await _create_coop(HTTP_Z, "easy", TEAM_HOST)
	_check(int(a["status"]) == 201 and int(b["status"]) == 201, "capacity: two coop rooms (weight 3) fit in max_rooms 6")
	var c := await _create_coop(HTTP_Z, "normal", TEAM_HOST)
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


# --- Restart, acknowledgement and expiry

func _test_restart_and_ttl(x) -> void:
	# A process exit during a match leaves an aborted record with difficulty and template
	stub_time_limit = 600.0
	var live := await _setup_coop(HTTP_X, WS_X, true, "normal")
	var aborted_token := str(((live["seats"]["s0"] as Dictionary)["start"] as Dictionary).get("claim_token", ""))
	var live_tid := str(((live["seats"]["s0"] as Dictionary)["start"] as Dictionary).get("encounter", {}).get("template_id", ""))
	x.stop()
	servers.erase(x)
	for n in ["s0", "s1"]:
		clients.erase(_client(live, n))
	await _sleep(0.1)
	var y = _start_server(HTTP_Y, WS_Y, {"coop_results_path": STORE_X, "web_root": "user://does_not_exist_dir", "max_coop_claims_per_ip_per_minute": 1000, "pve_encounters_path": FIXTURE})
	_check(y != null and y.results.count() >= 2, "new process loads persisted coop results (%d)" % (y.results.count() if y != null else -1))
	if y == null:
		return
	var g := await _claim(HTTP_Y, "/api/coop/result", str(keeper.get("token", "")))
	var gr: Dictionary = g.get("json", {}).get("result", {})
	_check(int(g["status"]) == 200 and str(gr.get("battle_id", "")) == str(keeper.get("battle_id", "")) and str(gr.get("seat", "")) == "s1" and str(gr.get("difficulty", "")) == "hard" and bool(gr.get("rewardable", false)), "after restart: /api/coop/result still returns the result")
	var ab := await _claim(HTTP_Y, "/api/coop/result", aborted_token)
	var abr: Dictionary = ab.get("json", {}).get("result", {})
	_check(int(ab["status"]) == 200 and str(abr.get("reason", "")) == "aborted" and str(abr.get("winner_team", "")) == "none" and str(abr.get("difficulty", "")) == "normal" and str(abr.get("template_id", "")) == live_tid and not live_tid.is_empty() and not bool(abr.get("rewardable", true)), "battle cut by shutdown -> aborted result with difficulty / template, not rewardable (%s)" % [abr])
	var ack := await _claim(HTTP_Y, "/api/coop/ack", str(keeper.get("token", "")))
	_check(int(ack["status"]) == 200 and bool(ack.get("json", {}).get("removed", false)), "ack removes the seat's record")
	var after := await _claim(HTTP_Y, "/api/coop/result", str(keeper.get("token", "")))
	_check(int(after["status"]) == 404, "after ack -> 404")
	var ack2 := await _claim(HTTP_Y, "/api/coop/ack", str(keeper.get("token", "")))
	_check(int(ack2["status"]) == 200 and not bool(ack2.get("json", {}).get("removed", true)), "second ack -> 200 removed false")
	_check(not FileAccess.get_file_as_string(STORE_X).contains(Secure.sha256(str(keeper.get("token", ""))).hex_encode()), "acked record removed from disk")
	# Default retention is 7 days: 5 s later fetching gives 404, and loading after a restart removes
	# it
	wall_offset = 7.0 * DAY + 5.0
	var expired := await _claim(HTTP_Y, "/api/coop/result", aborted_token)
	_check(int(expired["status"]) == 404, "older than coop_result_ttl (7 days) -> 404")
	y.stop()
	servers.erase(y)
	var w = _start_server(HTTP_Y, WS_Y, {"coop_results_path": STORE_X, "web_root": "user://does_not_exist_dir", "pve_encounters_path": FIXTURE})
	_check(w != null and w.results.count() == 0, "expired records purged at startup")
	wall_offset = 0.0


func _test_logs_coop() -> void:
	_check(claim_tokens.size() >= 20, "claim tokens were issued (%d)" % claim_tokens.size())
	var leaks := 0
	for line in log_lines:
		for tok in claim_tokens:
			if not tok.is_empty() and line.contains(tok):
				leaks += 1
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no claim / session / invite / resume token in %d log lines" % log_lines.size())
	_check(log_lines.any(func(l: String) -> bool: return l.contains("\"coop_result_recorded\"") and l.contains("\"template_id\"")) and log_lines.any(func(l: String) -> bool: return l.contains("\"coop_result_acked\"")), "coop result lifecycle logged (with template_id)")
	_check(log_lines.any(func(l: String) -> bool: return l.contains("\"battle_started\"") and l.contains("\"difficulty\"")) and log_lines.any(func(l: String) -> bool: return l.contains("\"coop_pve_ready\"")), "battle_started logs difficulty; coop_pve_ready logged at startup")
