extends SceneTree

const Client := preload("res://scripts/app/cloud_save_client.gd")
const CloudSaves := preload("res://server/cloud_saves.gd")
const Secure := preload("res://server/secure.gd")

class FakeBridge:
	extends RefCounted
	var data: Dictionary = {}
	func local_get(key: String) -> String:
		return str(data.get(key, ""))
	func local_set(key: String, value: String) -> void:
		data[key] = value
	func local_remove(key: String) -> void:
		data.erase(key)

class FakeProgress:
	extends RefCounted
	signal changed()
	var save := ""
	var persisted := true
	func can_export() -> bool:
		return persisted
	func export_text() -> Dictionary:
		if not persisted:
			return {"ok": false, "error": "no_data"}
		return {"ok": true, "text": save}
	func retry_save() -> Dictionary:
		persisted = true
		return {"ok": true, "error": ""}
	func save_ok() -> bool:
		return true
	func is_writer() -> bool:
		return true

class FakeApi:
	extends RefCounted
	var store
	func _init(p_store) -> void:
		store = p_store
	func _result(r: Dictionary) -> Dictionary:
		return {"ok": int(r["status"]) < 300, "error": str(r["body"].get("error", "")), "data": r["body"]}
	func cloud_create(save: String, cb: Callable) -> void:
		cb.call(_result(store.create(save)))
	func cloud_read(code: String, cb: Callable) -> void:
		cb.call(_result(store.read(code)))
	func cloud_update(code: String, generation: int, save: String, cb: Callable) -> void:
		cb.call(_result(store.update(code, generation, save)))

var failed := 0


func _initialize() -> void:
	var dir := "/tmp/creature-arena-client-test-%d" % OS.get_process_id()
	var store = CloudSaves.new(dir)
	var api = FakeApi.new(store)
	var bridge = FakeBridge.new()
	var progress = FakeProgress.new()
	progress.save = make_save("en")
	var client = Client.new()
	client.setup(api, bridge)
	client.set_progress(progress)
	var creation: Dictionary = {}
	client.create(func(r: Dictionary) -> void: creation.merge(r, true))
	check(bool(creation.get("ok", false)) and client.code.length() == 32, "create and link")
	check(client.generation == 1 and bridge.local_get(Client.LINK_KEY) != "", "persist small link")
	progress.save = make_save("zh_CN")
	progress.changed.emit()
	client._process(3.0)
	check(client.generation == 2 and str(store.read(client.code)["body"]["save"]) == progress.save, "automatic sync")
	var second = Client.new()
	second.setup(api, FakeBridge.new())
	var fetched: Dictionary = {}
	second.fetch(client.code, func(r: Dictionary) -> void: fetched.merge(r, true))
	check(bool(fetched.get("ok", false)) and fetched.get("save") == progress.save, "cross device fetch")
	second.link(client.code, int(fetched.get("generation", 0)))
	check(second.generation == 2, "cross device link")
	var remote := store.update(client.code, 2, make_save("fr"))
	check(int(remote["status"]) == 200, "remote device changes save")
	progress.changed.emit()
	client._process(3.0)
	check(client.status == "conflict" and client.generation == 2, "stale device cannot overwrite")
	var first_save = FakeProgress.new()
	first_save.persisted = false
	first_save.save = make_save("en")
	var fresh_client = Client.new()
	fresh_client.setup(api, FakeBridge.new())
	fresh_client.set_progress(first_save)
	var fresh_created: Dictionary = {}
	fresh_client.create(func(r: Dictionary) -> void: fresh_created.merge(r, true))
	check(bool(fresh_created.get("ok", false)) and first_save.persisted, "first cloud backup persists new local save")
	DirAccess.remove_absolute(store._path(fresh_client.code))
	var path: String = store._path(client.code)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)
	client.free()
	second.free()
	fresh_client.free()
	if failed == 0:
		print("PASS test_cloud_save_client")
	quit(1 if failed > 0 else 0)


func make_save(locale: String) -> String:
	var payload := JSON.stringify({"schema_version": 6, "settings": {"locale": locale}})
	return JSON.stringify({"format": "creature-arena-save-export", "schema_version": 6, "checksum": Secure.sha256(payload).hex_encode(), "payload": payload})


func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL: ", label)
