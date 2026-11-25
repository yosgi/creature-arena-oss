extends SceneTree

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const RoomManager := preload("res://server/room_manager.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const ServerConfig := preload("res://server/server_config.gd")
const ServerLog := preload("res://server/server_log.gd")

var failures: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	var idx = ContentIndex.load_default()
	var store = SaveStore.new(null, idx)
	var doc: Dictionary = store.fresh_doc()
	_check(doc.has("online_team") and (doc["online_team"] as Array).is_empty(), "new save waits for starter and egg hatches")
	var solo := ["bulbasaur", "charmander", "squirtle"]
	var online := ["squirtle", "bulbasaur", "charmander"]
	doc["unlocked"] = solo.duplicate()
	doc["team"] = solo
	doc["online_team"] = online
	var normalized: Dictionary = SaveStore.sanitize(doc, idx)
	_check(normalized["team"] == solo and normalized["online_team"] == online, "solo and online teams stay independent")
	doc.erase("online_team")
	_check(SaveStore.sanitize(doc, idx)["online_team"] == solo, "old save initializes online team from solo team")

	var catalog = CoopCatalog.new()
	_check(catalog.load_default(), "catalog loads")
	var log = ServerLog.new()
	log.echo = false
	var cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	cfg["pvp_2v2_enabled"] = true # Legacy four-player roster protocol remains covered while public creation is paused.
	var mgr = RoomManager.new(cfg, log, func(_seed: int, _draw: Dictionary, _match: Dictionary): return null)
	mgr.catalog = catalog
	var host := ["bulbasaur", "charmander", "squirtle"]
	var guest := ["sentret", "weedle", "meowth"]
	var created: Dictionary = mgr.create_room("127.0.0.1", 1.0, "1v1", {"team": host})
	_check(int(created.get("status", 0)) == 201, "PvP host can create with online team")
	if int(created.get("status", 0)) == 201:
		var body: Dictionary = created["body"]
		var excluded: Dictionary = mgr.join_room("127.0.0.2", str(body["invite_token"]), 1.5, ["caterpie", "weedle", "meowth"])
		_check(int(excluded.get("status", 0)) == 400, "PvP guest cannot submit a catalog-only route")
		var joined: Dictionary = mgr.join_room("127.0.0.2", str(body["invite_token"]), 2.0, guest)
		_check(int(joined.get("status", 0)) == 200, "PvP guest can join with online team")
		var room = mgr.rooms[str(body["room_id"])]
		var seats: Array = room._build_match()["seats"]
		_check((seats[0] as Dictionary).get("roster", []) == host and (seats[1] as Dictionary).get("roster", []) == guest, "battle receives both chosen rosters")
		_check((room.room_state()["seats"] as Dictionary)["s1"].get("roster", []) == guest, "lobby shows selected roster")
	var invalid: Dictionary = mgr.create_room("127.0.0.3", 3.0, "1v1", {"team": ["pikachu", "pikachu", "squirtle"]})
	_check(int(invalid.get("status", 0)) == 400, "duplicate team rejected")
	var four: Dictionary = mgr.create_room("127.0.0.4", 4.0, "2v2", {"team": host})
	_check(int(four.get("status", 0)) == 201, "2v2 host can create with online team")
	if int(four.get("status", 0)) == 201:
		var body: Dictionary = four["body"]
		for i in 3:
			var joined: Dictionary = mgr.join_room("127.0.0.%d" % (5 + i), str(body["invite_token"]), 5.0 + i, guest)
			_check(int(joined.get("status", 0)) == 200, "2v2 player %d joins with online team" % (i + 2))
		var room = mgr.rooms[str(body["room_id"])]
		var seats: Array = room._build_match()["seats"]
		_check(seats.size() == 4 and (seats[0] as Dictionary).get("roster", []) == host and (seats[3] as Dictionary).get("roster", []) == guest, "2v2 battle receives per-seat rosters")

	if failures.is_empty():
		print("PASS test_online_teams")
		quit(0)
	else:
		printerr("test_online_teams: %d failures" % failures.size())
		quit(1)
