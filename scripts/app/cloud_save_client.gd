extends Node

# Small local link record; the actual save remains in the regular save store and on the server.
signal state_changed()

const LINK_KEY := "creature_arena.cloud_link"
const SecureCodeLength := 32
const SYNC_DELAY := 2.0

var api = null
var bridge = null
var progress = null
var code := ""
var generation := 0
var status := "unlinked"
var busy := false
var _dirty := false
var _sync_timer := 0.0


func setup(p_api, p_bridge) -> void:
	api = p_api
	bridge = p_bridge
	var raw := str(bridge.local_get(LINK_KEY))
	var parsed: Variant = null
	if raw != "":
		var json := JSON.new()
		if json.parse(raw) == OK:
			parsed = json.data
	if parsed is Dictionary:
		var candidate := str(parsed.get("code", ""))
		var gen := int(parsed.get("generation", 0))
		if _valid_code(candidate) and gen > 0:
			code = candidate
			generation = gen
			status = "linked"


func set_progress(p_progress) -> void:
	if progress == p_progress:
		return
	if progress != null and progress.has_signal("changed") and progress.changed.is_connected(_on_progress_changed):
		progress.changed.disconnect(_on_progress_changed)
	progress = p_progress
	if progress != null and progress.has_signal("changed"):
		progress.changed.connect(_on_progress_changed)
	if code != "":
		_dirty = true
		_sync_timer = SYNC_DELAY


func create(cb: Callable) -> void:
	if busy or progress == null:
		cb.call({"ok": false, "error": "unavailable"})
		return
	var exported: Dictionary = progress.export_text()
	if str(exported.get("error", "")) == "no_data" and progress.has_method("retry_save") and progress.is_writer():
		var saved: Dictionary = progress.retry_save()
		if not bool(saved.get("ok", false)):
			cb.call({"ok": false, "error": str(saved.get("error", "unavailable"))})
			return
		exported = progress.export_text()
	if not bool(exported.get("ok", false)):
		cb.call({"ok": false, "error": str(exported.get("error", "unavailable"))})
		return
	busy = true
	status = "syncing"
	state_changed.emit()
	api.cloud_create(str(exported["text"]), func(result: Dictionary) -> void:
		busy = false
		if bool(result.get("ok", false)) and _valid_code(str((result["data"] as Dictionary).get("code", ""))):
			link(str(result["data"]["code"]), int(result["data"].get("generation", 1)))
			cb.call({"ok": true, "code": code})
		else:
			status = "error"
			state_changed.emit()
			cb.call({"ok": false, "error": str(result.get("error", "network_error"))}))


func fetch(recovery_code: String, cb: Callable) -> void:
	var normalized := recovery_code.to_lower().replace("-", "").replace(" ", "").strip_edges()
	if not _valid_code(normalized):
		cb.call({"ok": false, "error": "invalid_code"})
		return
	if busy:
		return
	busy = true
	var prior_status := status
	status = "syncing"
	state_changed.emit()
	api.cloud_read(normalized, func(result: Dictionary) -> void:
		busy = false
		status = prior_status
		state_changed.emit()
		if bool(result.get("ok", false)):
			var data: Dictionary = result["data"]
			cb.call({"ok": true, "code": normalized, "generation": int(data.get("generation", 0)), "save": str(data.get("save", ""))})
		else:
			cb.call({"ok": false, "error": str(result.get("error", "network_error"))}))


func link(recovery_code: String, remote_generation: int) -> void:
	if not _valid_code(recovery_code) or remote_generation < 1:
		return
	code = recovery_code
	generation = remote_generation
	status = "linked"
	_persist()
	_dirty = false
	state_changed.emit()


func unlink() -> void:
	code = ""
	generation = 0
	status = "unlinked"
	_dirty = false
	bridge.local_remove(LINK_KEY)
	state_changed.emit()


func _on_progress_changed() -> void:
	if code == "" or progress == null or not progress.save_ok():
		return
	_dirty = true
	_sync_timer = SYNC_DELAY


func _process(delta: float) -> void:
	if not _dirty or busy or status == "conflict" or code == "":
		return
	_sync_timer -= delta
	if _sync_timer > 0:
		return
	_dirty = false
	if progress == null or not progress.save_ok() or not progress.is_writer():
		return
	var exported: Dictionary = progress.export_text()
	if not bool(exported.get("ok", false)):
		return
	busy = true
	status = "syncing"
	state_changed.emit()
	api.cloud_update(code, generation, str(exported["text"]), func(result: Dictionary) -> void:
		busy = false
		if bool(result.get("ok", false)):
			generation = int((result["data"] as Dictionary).get("generation", generation))
			status = "linked"
			_persist()
		elif str(result.get("error", "")) == "save_conflict":
			status = "conflict"
		else:
			status = "error"
			_dirty = true
			_sync_timer = 30.0
		state_changed.emit())


func _persist() -> void:
	bridge.local_set(LINK_KEY, JSON.stringify({"code": code, "generation": generation}))


static func _valid_code(value: String) -> bool:
	if value.length() != SecureCodeLength:
		return false
	for i in value.length():
		if not "0123456789abcdef".contains(value[i]):
			return false
	return true
