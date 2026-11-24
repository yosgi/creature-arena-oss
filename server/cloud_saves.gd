extends RefCounted

# Recovery codes are bearer secrets. Only their SHA-256 digests appear on disk.
const Secure := preload("res://server/secure.gd")
const MAX_SAVE_BYTES := 1024 * 1024
const CODE_BYTES := 16

var base_dir := "user://cloud_saves"


func _init(path: String = "user://cloud_saves") -> void:
	base_dir = path


func create(save_text: String) -> Dictionary:
	if not _valid_save(save_text):
		return {"status": 400, "body": {"error": "invalid_save"}}
	if DirAccess.make_dir_recursive_absolute(base_dir) != OK:
		return {"status": 503, "body": {"error": "storage_unavailable"}}
	for _attempt in 4:
		var code := Secure.random_hex(CODE_BYTES)
		var path := _path(code)
		if FileAccess.file_exists(path):
			continue
		if not _write(path, {"generation": 1, "save": save_text}):
			return {"status": 503, "body": {"error": "storage_unavailable"}}
		return {"status": 201, "body": {"code": code, "generation": 1}}
	return {"status": 503, "body": {"error": "storage_unavailable"}}


func read(code: String) -> Dictionary:
	if not Secure.is_hex_token(code, CODE_BYTES * 2):
		return {"status": 400, "body": {"error": "invalid_code"}}
	var record := _read(_path(code))
	if record.is_empty():
		return {"status": 404, "body": {"error": "save_not_found"}}
	return {"status": 200, "body": {"generation": int(record["generation"]), "save": str(record["save"])}}


func update(code: String, generation: int, save_text: String) -> Dictionary:
	if not Secure.is_hex_token(code, CODE_BYTES * 2):
		return {"status": 400, "body": {"error": "invalid_code"}}
	if not _valid_save(save_text):
		return {"status": 400, "body": {"error": "invalid_save"}}
	var path := _path(code)
	var record := _read(path)
	if record.is_empty():
		return {"status": 404, "body": {"error": "save_not_found"}}
	var current := int(record["generation"])
	if generation != current:
		return {"status": 409, "body": {"error": "save_conflict", "generation": current}}
	if str(record["save"]) == save_text:
		return {"status": 200, "body": {"generation": current}}
	if not _write(path, {"generation": current + 1, "save": save_text}):
		return {"status": 503, "body": {"error": "storage_unavailable"}}
	return {"status": 200, "body": {"generation": current + 1}}


func _path(code: String) -> String:
	return base_dir.path_join(Secure.sha256(code).hex_encode() + ".json")


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	var parsed: Variant = null
	if json.parse(file.get_as_text()) == OK:
		parsed = json.data
	file.close()
	if not parsed is Dictionary:
		return {}
	var gen: Variant = parsed.get("generation")
	if not (gen is int or gen is float) or not is_finite(float(gen)) or float(gen) != float(int(gen)) or int(gen) < 1 or not parsed.get("save") is String:
		return {}
	return parsed


func _write(path: String, record: Dictionary) -> bool:
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(record))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(tmp)
		return false
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true


func _valid_save(save_text: String) -> bool:
	if save_text.is_empty() or save_text.to_utf8_buffer().size() > MAX_SAVE_BYTES:
		return false
	var json := JSON.new()
	if json.parse(save_text) != OK:
		return false
	var env: Variant = json.data
	if not env is Dictionary:
		return false
	if env.get("format") != "creature-arena-save-export" or not env.get("payload") is String or not env.get("checksum") is String:
		return false
	var payload: String = env["payload"]
	return Secure.sha256(payload).hex_encode() == str(env["checksum"]).to_lower()
