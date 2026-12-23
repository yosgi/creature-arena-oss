extends SceneTree

const CloudSaves := preload("res://server/cloud_saves.gd")
const Secure := preload("res://server/secure.gd")
const HttpRouter := preload("res://server/http_router.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")

var failed := 0


func _initialize() -> void:
	var dir := "/tmp/creature-arena-cloud-test-%d" % OS.get_process_id()
	var store = CloudSaves.new(dir)
	var payload := JSON.stringify({"schema_version": 6, "settings": {"locale": "zh_CN"}})
	var save := JSON.stringify({"format": "creature-arena-save-export", "schema_version": 6, "checksum": Secure.sha256(payload).hex_encode(), "payload": payload})
	var created: Dictionary = store.create(save)
	check(int(created["status"]) == 201, "create")
	if int(created["status"]) != 201:
		quit(1)
		return
	var code: String = created["body"]["code"]
	check(code.length() == 32, "random recovery code")
	var path: String = store._path(code)
	check(not path.contains(code), "code absent from filename")
	check(not FileAccess.get_file_as_string(path).contains(code), "code absent from stored file")
	var read: Dictionary = store.read(code)
	check(int(read["status"]) == 200 and read["body"]["save"] == save, "read save")
	check(int(store.update(code, 0, save)["status"]) == 409, "stale generation refused")
	var changed := save.replace("zh_CN", "en")
	check(int(store.update(code, 1, changed)["status"]) == 400, "tampered checksum refused")
	check(int(store.update(code, 1, save)["body"]["generation"]) == 1, "identical save does not advance")
	check(int(store.read("0".repeat(32))["status"]) == 404, "unknown code not found")
	check(int(store.read("bad")["status"]) == 400, "bad code refused")
	check(int(store.create("x")["status"]) == 400, "invalid save refused")
	var router = HttpRouter.new({"protocol_version": 5}, null, null, func() -> float: return 10.0)
	router.cloud_saves = store
	var response: Dictionary = router.handle_request({"method": "POST", "target": "/api/saves/create", "ip": "127.0.0.1", "body": JSON.stringify({"save": save}).to_utf8_buffer()})
	check(int(response["status"]) == 201, "cloud HTTP create route")
	var route_body: Dictionary = JSON.parse_string(response["body"].get_string_from_utf8())
	var route_code: String = str(route_body.get("code", ""))
	var unicode_payload := JSON.stringify({"schema_version": 6, "note": "中文"})
	var unicode_save := JSON.stringify({"format": "creature-arena-save-export", "schema_version": 6, "checksum": Secure.sha256(unicode_payload).hex_encode(), "payload": unicode_payload})
	var compressed_body := RoomApi.cloud_upload_body(unicode_save)
	check(not JSON.stringify(compressed_body).contains("中文"), "compressed request is ASCII-safe")
	check(JSON.stringify(compressed_body).to_utf8_buffer().size() < RoomApi.CLOUD_UPLOAD_MAX_BYTES, "compressed request fits reverse proxy")
	check(str(RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 413, "<html>too large</html>".to_utf8_buffer(), 6)["error"]) == "too_large", "proxy 413 maps to visible upload error")
	response = router.handle_request({"method": "POST", "target": "/api/saves/create", "ip": "127.0.0.1", "body": JSON.stringify(compressed_body).to_utf8_buffer()})
	check(int(response["status"]) == 201, "compressed Unicode save accepted")
	var compressed_created: Dictionary = JSON.parse_string(response["body"].get_string_from_utf8())
	var compressed_code: String = str(compressed_created.get("code", ""))
	response = router.handle_request({"method": "POST", "target": "/api/saves/create", "ip": "127.0.0.1", "body": JSON.stringify({"save_gzip": Marshalls.raw_to_base64(PackedByteArray([1, 2, 3, 4]))}).to_utf8_buffer()})
	check(int(response["status"]) == 400, "malformed compressed save refused before decompression")
	check(str(store.read(compressed_code)["body"].get("save", "")) == unicode_save, "compressed save restores original bytes")
	response = router.handle_request({"method": "POST", "target": "/api/saves/read", "ip": "127.0.0.1", "body": JSON.stringify({"code": route_code}).to_utf8_buffer()})
	check(int(response["status"]) == 200, "cloud HTTP read route")
	response = router.handle_request({"method": "POST", "target": "/api/saves/update", "ip": "127.0.0.1", "body": JSON.stringify({"code": route_code, "generation": 1, "save": save}).to_utf8_buffer()})
	check(int(response["status"]) == 200, "cloud HTTP update route")
	DirAccess.remove_absolute(store._path(route_code))
	DirAccess.remove_absolute(store._path(compressed_code))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)
	# The router and its drain callback refer to each other, which would be reported as a leak at exit.
	router.drain_auth.on_accepted = Callable()
	if failed == 0:
		print("PASS test_server_cloud_saves")
	quit(1 if failed > 0 else 0)


func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL: ", label)
