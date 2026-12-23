extends SceneTree

# Every branch of the solo save (scripts/progress/save_store.gd): new saves, write order,
# migrations, field cleaning, broken saves and backups, failed or silently lost writes, unavailable
# storage, saves from newer versions, conflicts between tabs, export and import. Tokens and tickets
# are never saved. No error or warning may appear.

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")


# Backend with programmable faults: before_write runs once before the next write, like another tab
# writing in between; main_write_budget >= 0 limits successful writes of the main key, so a rollback
# can fail too; read_fail_keys makes reads fail
class HookBackend extends "res://scripts/progress/storage_backends.gd".MemoryBackend:
	var before_write: Callable
	var every_write: Callable  # called with (key) before every write
	var hook_key := ""  # when set, before_write runs only for this key
	var main_write_budget := -1
	var read_fail_keys: Dictionary = {}

	func write(key: String, text: String) -> String:
		if every_write.is_valid():
			every_write.call(key)
		if before_write.is_valid() and (hook_key == "" or hook_key == key):
			var cb := before_write
			before_write = Callable()
			cb.call(key)
		if key == "creature_arena.save.v1" and main_write_budget >= 0:
			if main_write_budget == 0:
				return "write_failed"
			main_write_budget -= 1
		return super.write(key, text)

	func read(key: String) -> Dictionary:
		if read_fail_keys.has(key):
			return {"ok": false, "text": "", "error": "unavailable"}
		return super.read(key)


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var content = null
var clock_now := 1760000000
var id_counter := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = false
	content = ContentIndex.load_default()
	_test_new_save_and_write_order()
	_test_v0_migration()
	_test_corrupt_main_uses_backup()
	_test_both_corrupt()
	_test_write_failures()
	_test_storage_unavailable()
	_test_newer_version_read_only()
	_test_multi_tab_merge()
	_test_multi_tab_replaced()
	_test_export_import()
	_test_tokens_never_saved()
	_test_sanitize()
	_test_file_backend()
	_test_review_b1_backup_failure()
	_test_review_b2_never_destroy_backup()
	_test_review_n1_equal_revision_race()
	_test_review_n2_lineage()
	_test_review_n4_n11_n5_n6()
	_test_final_b5_interleaved_tabs()
	_test_final_b6_deep_nesting()
	_test_final_s_items()
	_test_round3_b6_every_field()
	_test_round3_x8()
	_test_round3_writer_defense()
	_test_round3_gate()
	_test_v3_migration()
	_test_v3_sanitize()
	_test_v3_merge()
	_test_v3_export_import()
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_progress_save: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_save: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _clock() -> int:
	clock_now += 1
	return clock_now


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _store(backend):
	return SaveStore.new(backend, content, _clock, _next_id)


# Turns the quarantine record {entries: [{slot, text, at}]} into {slot: latest text}, plus the time.
func _quarantined(mem) -> Dictionary:
	var v: Variant = _parse(str(mem.data.get(SaveStore.CORRUPT_KEY, "")))
	var out := {}
	if v is Dictionary and (v as Dictionary).get("entries") is Array:
		for e in (v as Dictionary)["entries"]:
			out[str((e as Dictionary)["slot"])] = str((e as Dictionary)["text"])
			out["quarantined_at"] = str((e as Dictionary)["at"])
	return out


func _parse(text: String) -> Variant:
	var j := JSON.new()
	return j.data if j.parse(text) == OK else null


func _unlock(store, family: String) -> Dictionary:
	return store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append(family)
		return {})


# --- New saves and write order

func _test_new_save_and_write_order() -> void:
	var mem = Backends.MemoryBackend.new()
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	_check(bool(res["ok"]) and (res["notices"] as Array).is_empty(), "new save loads without notices (%s)" % [res])
	var d: Dictionary = store.data
	_check((d["unlocked"] as Array).is_empty(), "new save awaits starter choice (%s)" % [d["unlocked"]])
	_check((d["team"] as Array).is_empty(), "new save team awaits egg hatches (%s)" % [d["team"]])
	_check(SaveStore.is_hex(str(d["player_id"]), 32), "player_id is 128-bit hex")
	_check(str(d["updated_at"]).ends_with("Z") and str(d["updated_at"]).length() == 20, "updated_at is UTC ISO8601 with Z (%s)" % d["updated_at"])
	_check(int(d["revision"]) == 1 and store.baseline_revision == 1, "creation write -> revision 1")
	var main_text: String = str(mem.data.get(SaveStore.MAIN_KEY, ""))
	_check(main_text != "" and main_text == str(mem.data.get(SaveStore.BACKUP_KEY, "")), "main and backup written and identical")
	var parsed: Variant = _parse(main_text)
	var keys: Array = (parsed as Dictionary).keys() if parsed is Dictionary else []
	keys.sort()
	var want: Array = []
	for k in SaveStore.DOC_KEYS:
		want.append(k)
	want.sort()
	_check(keys == want and keys.has("eggs") and keys.has("claimed_egg_sources") and keys.has("time_floor_utc"), "save has exactly the v3 contract keys + internal fields (%s)" % [keys])
	_check(SaveStore.is_hex(str((parsed as Dictionary)["write_id"]), 32) and SaveStore.is_hex(str((parsed as Dictionary)["lineage"]), 32), "write_id and lineage are 128-bit hex")
	_check(str((parsed as Dictionary)["format"]) == "creature-arena-save" and main_text.contains("\"schema_version\":3") and main_text.contains("\"active_run\":null") and main_text.contains("\"pending_win_quality\":[]"), "format / schema_version written as integers")
	_check(not mem.data.has(SaveStore.PROBE_KEY), "storage probe key cleaned up")
	# Write order: read main, write main, read it back, read backup to find conflicts, write backup,
	# read it back
	mem.ops.clear()
	var r2: Dictionary = _unlock(store, "caterpie")
	_check(bool(r2["ok"]), "transact ok")
	var seq: Array = []
	for op in mem.ops:
		seq.append("%s:%s" % [op[0], str(op[1]).trim_prefix("creature_arena.save.v1")])
	_check(seq == ["read:", "write:", "read:", "read:.backup", "write:.backup", "read:.backup", "read:"], "write order: read-main, write-main, read-back, check-backup, write-backup, read-back, re-check main (%s)" % [seq])
	_check(int(store.data["revision"]) == 2 and (store.data["unlocked"] as Array).has("caterpie"), "memory updated after verified write")
	# Reloading gives the same content
	var again = _store(mem)
	again.load_save()
	_check(again.data == store.data, "reload returns identical save")


# --- Migration from v0 to v1

func _test_v0_migration() -> void:
	var mem = Backends.MemoryBackend.new()
	mem.data[SaveStore.LEGACY_TEAM_KEY] = JSON.stringify(["vulpix", "squirtle", "charmander"])
	mem.data[SaveStore.LEGACY_SETTINGS_KEY] = JSON.stringify({"language": "zh_CN", "sfx_volume": 0.3, "muted": true})
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	_check((res["notices"] as Array).has("migrated_legacy"), "legacy team -> migrated_legacy notice")
	_check(store.data["team"] == ["squirtle", "charmander", "bulbasaur"], "legacy team keeps unlocked members in order, fills with starters (%s)" % [store.data["team"]])
	_check(not (store.data["unlocked"] as Array).has("vulpix"), "legacy preview pick is not a permanent unlock")
	var s: Dictionary = store.data["settings"]
	_check(str(s["language"]) == "zh_CN" and is_equal_approx(float(s["sfx_volume"]), 0.3) and bool(s["muted"]), "legacy settings merged into save (%s)" % [s])
	_check(int(store.data["schema_version"]) == 3 and mem.data.has(SaveStore.MAIN_KEY), "migrated save persisted as v3")
	# The second load finds a v1 save and migrates nothing
	var again = _store(mem)
	var r2: Dictionary = again.load_save()
	_check(not (r2["notices"] as Array).has("migrated_legacy") and again.data["team"] == store.data["team"], "v1 save takes precedence over legacy keys")
	# Call the migration chain directly
	var mig: Dictionary = SaveStore.migrate({"schema_version": 0, "team": ["charmander"]}, {"content": content, "player_id": "%032x" % 7, "now": "2026-10-20T00:00:00Z"})
	_check(bool(mig["ok"]) and int(mig["from_version"]) == 0 and SaveStore.validate(mig["doc"]) == "" and not bool((mig["doc"] as Dictionary)["legacy_v1"]) and not bool((mig["doc"] as Dictionary)["legacy_v2"]), "migrate v0 -> v1 -> v2 -> valid v3 doc (no v1 rule-change tip)")
	var bad: Dictionary = SaveStore.migrate({"schema_version": "x"}, {"content": content})
	_check(not bool(bad["ok"]), "migrate rejects bad schema_version")
	# A stored v0 document without format is migrated too
	var mem2 = Backends.MemoryBackend.new()
	mem2.data[SaveStore.MAIN_KEY] = JSON.stringify({"schema_version": 0, "team": ["bulbasaur", "charmander", "squirtle"]})
	var st2 = _store(mem2)
	st2.load_save()
	_check(st2.data["team"] == ["bulbasaur", "charmander", "squirtle"] and str(_parse(str(mem2.data[SaveStore.MAIN_KEY])).get("format", "")) == "creature-arena-save", "stored v0 doc migrated and rewritten as v1")
	# A garbage team in the old format falls back to the starters
	var mem3 = Backends.MemoryBackend.new()
	mem3.data[SaveStore.LEGACY_TEAM_KEY] = "{not json"
	var st3 = _store(mem3)
	var r3: Dictionary = st3.load_save()
	_check((r3["notices"] as Array).is_empty() and (st3.data["team"] as Array).is_empty(), "unreadable legacy team ignored")


# --- Fallback from corruption

func _progressed_backend():
	var mem = Backends.MemoryBackend.new()
	var store = _store(mem)
	store.load_save()
	_unlock(store, "caterpie")
	_unlock(store, "weedle")
	return [mem, store]


func _test_corrupt_main_uses_backup() -> void:
	for corruption in ["{\"format\": \"creature-arena-save\", \"schema", "garbage", "{\"format\":\"creature-arena-save\",\"schema_version\":1,\"unlocked\":\"oops\"}", "[]"]:
		var pair: Array = _progressed_backend()
		var mem = pair[0]
		var before: Dictionary = (pair[1]).data
		mem.data[SaveStore.MAIN_KEY] = corruption
		var store = _store(mem)
		var res: Dictionary = store.load_save()
		_check((res["notices"] as Array).has("restored_from_backup"), "corrupt main (%s) -> restored_from_backup notice" % corruption.left(20))
		_check(store.data["unlocked"] == before["unlocked"] and store.data["player_id"] == before["player_id"], "backup progress restored")
		_check(str(_quarantined(mem).get("main", "")) == corruption, "corrupt main quarantined")
		var repaired: Variant = _parse(str(mem.data[SaveStore.MAIN_KEY]))
		_check(repaired is Dictionary and int((repaired as Dictionary)["revision"]) == int(before["revision"]) + 1, "main repaired from backup with a higher revision")
		_check(bool(res["ok"]), "load ok after repair")
	# Main save missing, backup present: fall back as well
	var pair2: Array = _progressed_backend()
	var mem2 = pair2[0]
	mem2.data.erase(SaveStore.MAIN_KEY)
	var st2 = _store(mem2)
	var r2: Dictionary = st2.load_save()
	_check((r2["notices"] as Array).has("restored_from_backup") and (st2.data["unlocked"] as Array).has("weedle"), "missing main + valid backup -> restored")


func _test_both_corrupt() -> void:
	var pair: Array = _progressed_backend()
	var mem = pair[0]
	mem.data[SaveStore.MAIN_KEY] = "broken-main"
	mem.data[SaveStore.BACKUP_KEY] = "broken-backup"
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	_check((res["notices"] as Array).has("reset_corrupt"), "both corrupt -> reset_corrupt notice (not silent)")
	_check((store.data["unlocked"] as Array).is_empty(), "both corrupt -> fresh save")
	var q := _quarantined(mem)
	_check(str(q.get("main", "")) == "broken-main" and str(q.get("backup", "")) == "broken-backup" and str(q.get("quarantined_at", "")).ends_with("Z"), "damaged main and backup both kept aside (%s)" % [q])
	_check(_parse(str(mem.data[SaveStore.MAIN_KEY])) is Dictionary, "fresh save written")
	# Main save broken and no backup
	var mem2 = Backends.MemoryBackend.new()
	mem2.data[SaveStore.MAIN_KEY] = "{}"
	var st2 = _store(mem2)
	var r2: Dictionary = st2.load_save()
	_check((r2["notices"] as Array).has("reset_corrupt"), "corrupt main without backup -> reset_corrupt")


# --- Write failures

func _test_write_failures() -> void:
	var cases := [
		["write_failed", func(m) -> void: m.fail_writes = "write_failed", "write_failed"],
		["quota", func(m) -> void: m.quota_bytes = 10, "quota_exceeded"],
		["silent drop", func(m) -> void: m.silent_drop_keys[SaveStore.MAIN_KEY] = true, "verify_failed"],
		["readback mismatch", func(m) -> void: m.tamper_reads = func(key: String, text: String) -> String: return text.replace("caterpie", "weedle") if key == SaveStore.MAIN_KEY else text, "verify_failed"],
		["backup fails", func(m) -> void: m.fail_keys[SaveStore.BACKUP_KEY] = "write_failed", "write_failed"],
		["backup silently dropped", func(m) -> void: m.silent_drop_keys[SaveStore.BACKUP_KEY] = true, "backup_failed"],
	]
	for c in cases:
		var mem = Backends.MemoryBackend.new()
		var store = _store(mem)
		store.load_save()
		var before: Dictionary = store.data.duplicate(true)
		var main_before: String = str(mem.data[SaveStore.MAIN_KEY])
		(c[1] as Callable).call(mem)
		var res: Dictionary = _unlock(store, "caterpie")
		_check(not bool(res["ok"]) and str(res["error"]) == str(c[2]), "%s -> error %s (got %s)" % [c[0], c[2], res["error"]])
		_check(store.data == before, "%s -> memory keeps last confirmed save" % c[0])
		_check(store.last_error == str(c[2]), "%s -> last_error recorded" % c[0])
		if str(c[0]) != "backup fails" and str(c[0]) != "backup silently dropped" and str(c[0]) != "readback mismatch" and str(c[0]) != "silent drop":
			_check(str(mem.data[SaveStore.MAIN_KEY]) == main_before, "%s -> main untouched" % c[0])
		# A retry works after recovery
		mem.fail_writes = ""
		mem.quota_bytes = -1
		mem.silent_drop_keys.clear()
		mem.fail_keys.clear()
		mem.tamper_reads = Callable()
		var retry: Dictionary = _unlock(store, "caterpie")
		_check(bool(retry["ok"]) and (store.data["unlocked"] as Array).has("caterpie") and store.last_error == "", "%s -> retry succeeds" % c[0])


func _test_storage_unavailable() -> void:
	var mem = Backends.MemoryBackend.new()
	mem.fail_reads = true
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	_check(not bool(res["ok"]) and (res["notices"] as Array).has("storage_unavailable"), "unreadable storage -> storage_unavailable")
	_check(store.data["team"].size() == 0, "unavailable storage keeps the new-player state")
	var w: Dictionary = _unlock(store, "caterpie")
	_check(not bool(w["ok"]) and str(w["error"]) == "unavailable", "writes fail honestly when storage unavailable")
	# Web: local_set swallows the exception in private mode, so the probe cannot be read back
	var mem2 = Backends.MemoryBackend.new()
	mem2.silent_drop_keys[SaveStore.PROBE_KEY] = true
	var st2 = _store(mem2)
	var r2: Dictionary = st2.load_save()
	_check((r2["notices"] as Array).has("storage_unavailable"), "silently failing storage detected by probe")
	# Storage full: even the probe fails
	var mem3 = Backends.MemoryBackend.new()
	mem3.quota_bytes = 0
	var st3 = _store(mem3)
	var r3: Dictionary = st3.load_save()
	_check(not bool(r3["ok"]) and (r3["notices"] as Array).has("storage_unavailable"), "quota 0 -> cannot save notice")
	# BridgeBackend outside the web (memory localStorage): basic reads and writes
	var WebBridge := load("res://scripts/app/web_bridge.gd")
	var bb = Backends.BridgeBackend.new(WebBridge.new())
	var st4 = _store(bb)
	var r4: Dictionary = st4.load_save()
	_check(bool(r4["ok"]) and bool(_unlock(st4, "caterpie")["ok"]), "BridgeBackend round-trips via web_bridge local_get/local_set")
	var none = _store(Backends.BridgeBackend.new(null))
	_check((none.load_save()["notices"] as Array).has("storage_unavailable"), "BridgeBackend without bridge -> unavailable")


func _test_newer_version_read_only() -> void:
	var mem = Backends.MemoryBackend.new()
	var future := JSON.stringify({"format": "creature-arena-save", "schema_version": 4, "player_id": "%032x" % 99, "revision": 9})
	mem.data[SaveStore.MAIN_KEY] = future
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	_check((res["notices"] as Array).has("newer_version") and not store.writable, "newer schema -> read-only with notice")
	var w: Dictionary = _unlock(store, "caterpie")
	_check(not bool(w["ok"]) and str(w["error"]) == "newer_version", "read-only store refuses writes")
	_check(str(mem.data[SaveStore.MAIN_KEY]) == future, "newer save never overwritten")
	# Another tab upgraded the save: this tab notices when writing and stops
	var mem2 = Backends.MemoryBackend.new()
	var st2 = _store(mem2)
	st2.load_save()
	mem2.data[SaveStore.MAIN_KEY] = future
	var w2: Dictionary = _unlock(st2, "caterpie")
	_check(not bool(w2["ok"]) and str(w2["error"]) == "newer_version" and str(mem2.data[SaveStore.MAIN_KEY]) == future, "stale tab does not overwrite newer-version save")


# --- Multiple tabs

func _test_multi_tab_merge() -> void:
	var mem = Backends.MemoryBackend.new()
	var a = _store(mem)
	a.load_save()
	var b = _store(mem)
	b.load_save()
	_check(bool(_unlock(a, "caterpie")["ok"]), "tab A writes")
	var a_rev: int = int(a.data["revision"])
	var rb: Dictionary = b.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("weedle")
		(doc["seen"] as Array).append("metapod")
		(doc["stage_clears"] as Dictionary)["stage_01"] = {"first_clear_at": "2026-10-20T00:00:00Z"}
		return {})
	_check(bool(rb["ok"]) and bool(rb["merged"]), "stale tab B detects revision conflict and merges")
	var u: Array = b.data["unlocked"]
	_check(u.has("caterpie") and u.has("weedle"), "merge keeps both tabs' unlocks (%s)" % [u])
	_check(int(b.data["revision"]) == a_rev + 1, "merged revision = max + 1")
	# A changes the team later; B's outdated team must not overwrite it
	var ra: Dictionary = a.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("weedle")
		doc["team"] = ["weedle", "charmander", "squirtle"]
		return {})
	_check(bool(ra["ok"]) and bool(ra["merged"]) and (a.data["seen"] as Array).has("metapod"), "tab A merges B's seen forms")
	var rb2: Dictionary = b.transact(func(doc: Dictionary) -> Dictionary:
		(doc["seen"] as Array).append("kakuna")
		return {})
	_check(bool(rb2["ok"]) and b.data["team"] == ["weedle", "caterpie"], "team taken from the newer save on merge (%s)" % [b.data["team"]])
	_check((b.data["stage_clears"] as Dictionary).has("stage_01") and (b.data["seen"] as Array).has("kakuna"), "stage clears and local change kept")
	# Merging never lowers the settled set
	var rset: Dictionary = a.transact(func(doc: Dictionary) -> Dictionary:
		(doc["settled_battles"] as Array).append("battle_a")
		return {})
	var rset2: Dictionary = b.transact(func(doc: Dictionary) -> Dictionary:
		(doc["settled_battles"] as Array).append("battle_b")
		return {})
	_check(bool(rset["ok"]) and bool(rset2["ok"]) and (b.data["settled_battles"] as Array).has("battle_a") and (b.data["settled_battles"] as Array).has("battle_b"), "settled battle ids unioned across tabs")
	# skip_write still writes when a merge is needed
	var rc: Dictionary = a.transact(func(_doc: Dictionary) -> Dictionary: return {"skip_write": true})
	_check(bool(rc["ok"]) and bool(rc["merged"]) and (a.data["settled_battles"] as Array).has("battle_b"), "no-op write still adopts merged progress")


func _test_multi_tab_replaced() -> void:
	var mem = Backends.MemoryBackend.new()
	var a = _store(mem)
	a.load_save()
	var b = _store(mem)
	b.load_save()
	# A imports another player's save
	var other_mem = Backends.MemoryBackend.new()
	var other = _store(other_mem)
	other.load_save()
	_unlock(other, "onix")
	var exported: Dictionary = other.export_text()
	_check(bool(a.preview_import(str(exported["text"]))["ok"]) and bool(a.confirm_import()["ok"]), "tab A imports another save")
	var rb: Dictionary = _unlock(b, "caterpie")
	_check(bool(rb["ok"]) and bool(rb["replaced"]) and not bool(rb["merged"]), "tab B sees a different player_id -> replaced, not merged")
	_check(str(b.data["player_id"]) == str(other.data["player_id"]) and (b.data["unlocked"] as Array).has("onix"), "tab B adopts imported save")


# --- Export and import

func _test_export_import() -> void:
	var pair: Array = _progressed_backend()
	var src = pair[1]
	src.transact(func(doc: Dictionary) -> Dictionary:
		(doc["stage_clears"] as Dictionary)["stage_01"] = {"first_clear_at": "2026-10-20T01:02:03Z"}
		(doc["claimed_rewards"] as Array).append("stage:stage_01:first_clear")
		doc["team"] = ["caterpie", "weedle", "charmander"]
		return {})
	var ex: Dictionary = src.export_text()
	_check(bool(ex["ok"]), "export ok")
	var env: Variant = _parse(str(ex["text"]))
	_check(env is Dictionary, "export is JSON")
	var e: Dictionary = env if env is Dictionary else {}
	_check(str(e.get("format", "")) == "creature-arena-save-export" and int(e.get("schema_version", 0)) == 3 and str(e.get("exported_at", "")).ends_with("Z"), "export envelope fields")
	_check(str(e.get("checksum", "")) == SaveStore.sha256_hex(str(e.get("payload", ""))) and str(e["checksum"]).length() == 64, "checksum = SHA-256(payload)")
	# Import on another device
	var mem = Backends.MemoryBackend.new()
	var dst = _store(mem)
	dst.load_save()
	var before_rev: int = int(dst.data["revision"])
	var pv: Dictionary = dst.preview_import(str(ex["text"]))
	_check(bool(pv["ok"]) and int((pv["summary"] as Dictionary)["unlocked"]) == 2 and int((pv["summary"] as Dictionary)["cleared"]) == 1, "preview shows summary (%s)" % [pv])
	_check(not (dst.data["unlocked"] as Array).has("caterpie"), "preview does not change progress before confirmation")
	var cf: Dictionary = dst.confirm_import()
	_check(bool(cf["ok"]), "confirm import writes")
	_check(dst.data["unlocked"] == src.data["unlocked"] and dst.data["team"] == src.data["team"] and dst.data["player_id"] == src.data["player_id"], "imported progress matches export")
	_check(int(dst.data["revision"]) > before_rev, "import revision above local baseline")
	_check(not bool(dst.confirm_import()["ok"]), "confirm without a pending preview fails")
	var reload = _store(mem)
	reload.load_save()
	_check(reload.data["unlocked"] == src.data["unlocked"], "imported save persisted")
	# Tampered and mismatching files
	var text: String = str(ex["text"])
	var payload: String = str(e["payload"])
	var tampered: Dictionary = e.duplicate()
	tampered["payload"] = payload.replace("weedle", "onix")
	_check(str(dst.preview_import(JSON.stringify(tampered))["error"]) == "checksum_mismatch", "tampered payload -> checksum_mismatch")
	var bad_sum: Dictionary = e.duplicate()
	bad_sum["checksum"] = "0".repeat(64)
	_check(str(dst.preview_import(JSON.stringify(bad_sum))["error"]) == "checksum_mismatch", "wrong checksum -> checksum_mismatch")
	var newer: Dictionary = e.duplicate()
	newer["schema_version"] = 4
	_check(str(dst.preview_import(JSON.stringify(newer))["error"]) == "version_too_new", "newer export version rejected")
	var mismatch: Dictionary = e.duplicate()
	var p2: String = payload.replace("\"schema_version\":3", "\"schema_version\":4")
	mismatch["payload"] = p2
	mismatch["checksum"] = SaveStore.sha256_hex(p2)
	_check(str(dst.preview_import(JSON.stringify(mismatch))["error"]) in ["bad_version", "version_too_new"], "payload / envelope version mismatch rejected")
	var zero: Dictionary = e.duplicate()
	zero["schema_version"] = 0
	_check(str(dst.preview_import(JSON.stringify(zero))["error"]) == "bad_version", "unsupported export version rejected")
	var wrong_fmt: Dictionary = e.duplicate()
	wrong_fmt["format"] = "something-else"
	_check(str(dst.preview_import(JSON.stringify(wrong_fmt))["error"]) == "bad_format", "wrong format rejected")
	_check(str(dst.preview_import("not json at all")["error"]) == "bad_json", "garbage rejected")
	_check(str(dst.preview_import("   ")["error"]) == "empty", "empty input rejected")
	_check(str(dst.preview_import(text.substr(0, text.length() / 2))["error"]) == "bad_json", "truncated export rejected")
	var broken_payload: Dictionary = e.duplicate()
	broken_payload["payload"] = "{\"format\":\"creature-arena-save\",\"schema_version\":3}"
	broken_payload["checksum"] = SaveStore.sha256_hex(str(broken_payload["payload"]))
	_check(str(dst.preview_import(JSON.stringify(broken_payload))["error"]) == "bad_payload", "structurally invalid payload rejected")
	_check(dst.data["unlocked"] == src.data["unlocked"] and dst.pending_import.is_empty(), "failed previews leave progress and pending import untouched")


func _test_tokens_never_saved() -> void:
	var mem = Backends.MemoryBackend.new()
	mem.data["creature_arena.session"] = JSON.stringify({"session_token": "SESSIONSECRET0123456789abcdef"})
	mem.data["creature_arena.resume"] = JSON.stringify({"resume_ticket": "RESUMESECRET0123456789abcdef", "room_id": "r1"})
	var store = _store(mem)
	store.load_save()
	var r: Dictionary = store.transact(func(doc: Dictionary) -> Dictionary:
		doc["session_token"] = "SESSIONSECRET0123456789abcdef"
		doc["resume_ticket"] = "RESUMESECRET0123456789abcdef"
		(doc["settings"] as Dictionary)["session_token"] = "SESSIONSECRET0123456789abcdef"
		return {})
	_check(bool(r["ok"]), "write with injected token fields succeeds")
	for key in [SaveStore.MAIN_KEY, SaveStore.BACKUP_KEY]:
		var t: String = str(mem.data[key])
		_check(not t.contains("SECRET") and not t.contains("session_token") and not t.contains("resume_ticket"), "%s contains no session token / resume ticket" % key)
	var ex: String = str(store.export_text()["text"])
	_check(not ex.contains("SECRET") and not ex.contains("token") and not ex.contains("ticket"), "export contains no token / ticket")
	# Token fields smuggled into an import file are dropped
	var payload := SaveStore.serialize(store.data).replace("\"format\":", "\"resume_ticket\":\"RESUMESECRET0123456789abcdef\",\"format\":")
	var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": SaveStore.SCHEMA_VERSION, "exported_at": "2026-10-20T00:00:00Z", "checksum": SaveStore.sha256_hex(payload), "payload": payload}
	var pv: Dictionary = store.preview_import(JSON.stringify(env))
	_check(bool(pv["ok"]) and bool(store.confirm_import()["ok"]), "import with extra token field accepted (field dropped)")
	_check(not str(mem.data[SaveStore.MAIN_KEY]).contains("SECRET"), "imported token field never written")


func _test_sanitize() -> void:
	var doc := {
		"format": "creature-arena-save", "schema_version": 1, "player_id": "%032x" % 5, "revision": 3, "updated_at": "2026-10-20T00:00:00Z",
		"unlocked": ["missingno", "caterpie", "caterpie"], "seen": ["bogus", "metapod", "metapod"],
		"stage_clears": {"stage_02": {"first_clear_at": "2026-10-20T00:00:00Z"}, "removed_stage": {"first_clear_at": "2026-10-20T00:00:00Z"}},
		"claimed_rewards": ["stage:stage_02:first_clear", "stage:removed_stage:first_clear", "nonsense"],
		"settled_battles": [], "team": ["missingno", "onix", "caterpie"], "settings": {"language": 5, "sfx_volume": "loud", "muted": "yes"},
	}
	var ids: Array = []
	for i in 80:
		ids.append("b%02d" % i)
	doc["settled_battles"] = ids
	var mig: Dictionary = SaveStore.migrate(doc, {"content": content, "player_id": "%032x" % 9, "now": "2026-10-20T00:00:00Z"})
	_check(bool(mig["ok"]) and SaveStore.validate(mig["doc"]) == "", "sample v1 doc migrates to a valid v3 doc")
	doc = mig["doc"]
	var s: Dictionary = SaveStore.sanitize(doc, content)
	_check(not (s["unlocked"] as Array).has("missingno") and (s["unlocked"] as Array).count("caterpie") == 1, "unknown family dropped, duplicates removed")
	_check(not (s["unlocked"] as Array).has("rattata") and (s["claimed_egg_sources"] as Array).is_empty() and int(s["egg_marks"]) == 0, "v5: old claimed stage rewards neither unlock families nor grant egg marks")
	_check(s["seen"] == ["metapod"], "unknown forms dropped (%s)" % [s["seen"]])
	_check((s["stage_clears"] as Dictionary).has("stage_02") and (s["stage_clears"] as Dictionary).has("removed_stage") and s["claimed_rewards"] == ["stage:stage_02:first_clear", "stage:removed_stage:first_clear"], "v6: old stage clears / claimed rewards kept as history, malformed entries dropped (%s)" % [s["claimed_rewards"]])
	_check(s["team"] == ["caterpie"], "team keeps only unlocked members (%s)" % [s["team"]])
	_check((s["settled_battles"] as Array).size() == 64 and str((s["settled_battles"] as Array)[0]) == "b16", "settled battles keep the latest 64")
	var st: Dictionary = s["settings"]
	_check(st.is_empty(), "invalid settings fields dropped, no defaults injected (%s)" % [st])
	var st2: Dictionary = SaveStore.sanitize_settings({"sfx_volume": 2, "language": "en"})
	_check(st2 == {"sfx_volume": 1.0, "language": "en"}, "only explicitly saved setting fields kept (%s)" % [st2])
	_check(SaveStore.validate({"format": "creature-arena-save"}) != "", "incomplete doc fails validation")


func _test_file_backend() -> void:
	var dir := "user://test_progress_save_%d" % OS.get_process_id()
	var fb = Backends.FileBackend.new(dir, {SaveStore.LEGACY_TEAM_KEY: dir + "/solo_team.json"})
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir + "/solo_team.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(["bulbasaur", "squirtle", "charmander"]))
	f.close()
	var store = _store(fb)
	var res: Dictionary = store.load_save()
	_check(bool(res["ok"]) and (res["notices"] as Array).has("migrated_legacy"), "desktop: legacy user://solo_team.json migrated")
	_check(FileAccess.file_exists(dir + "/creature_arena.save.v1.json") and FileAccess.file_exists(dir + "/creature_arena.save.v1.backup.json"), "desktop: main and backup files written")
	_check(not FileAccess.file_exists(dir + "/creature_arena.save.v1.json.tmp"), "desktop: temp file renamed away")
	_check(bool(_unlock(store, "caterpie")["ok"]) and bool(_unlock(store, "weedle")["ok"]), "desktop: repeated writes replace files via temp + rename")
	var again = _store(fb)
	again.load_save()
	_check(again.data == store.data and (again.data["unlocked"] as Array).has("weedle"), "desktop: reload identical")
	_check(FileAccess.get_file_as_string(dir + "/creature_arena.save.v1.json").length() > 0 and not FileAccess.file_exists(dir + "/creature_arena.save.v1.backup.json.tmp"), "desktop: no empty main file, no leftover temp")
	for name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + name)
	DirAccess.remove_absolute(dir)


# --- Concurrency and recovery regressions

# A failed backup rolls the main save back. If that fails too, the write counts as committed with a
# warning, and loading repairs the backup.
func _test_review_b1_backup_failure() -> void:
	var mem = HookBackend.new()
	var store = _store(mem)
	store.load_save()
	var main_before: String = str(mem.data[SaveStore.MAIN_KEY])
	var before: Dictionary = store.data.duplicate(true)
	mem.fail_keys[SaveStore.BACKUP_KEY] = "quota_exceeded"
	var r: Dictionary = _unlock(store, "caterpie")
	_check(not bool(r["ok"]) and str(r["error"]) == "quota_exceeded", "B1: backup failure reported")
	var rolled: Variant = _parse(str(mem.data[SaveStore.MAIN_KEY]))
	var before_doc: Variant = _parse(main_before)
	_check(rolled is Dictionary and before_doc is Dictionary and (rolled as Dictionary)["unlocked"] == (before_doc as Dictionary)["unlocked"] and not str(mem.data[SaveStore.MAIN_KEY]).contains("caterpie") and store.data == before, "B1: main rolled back to the last confirmed content, memory unchanged")
	mem.fail_keys.clear()
	var fresh = _store(mem)
	fresh.load_save()
	_check(not (fresh.data["unlocked"] as Array).has("caterpie"), "B1: refresh after rollback shows no phantom progress")
	# The rollback fails too: the main save is new, so it is committed with backup_failed
	var mem2 = HookBackend.new()
	var st2 = _store(mem2)
	st2.load_save()
	mem2.fail_keys[SaveStore.BACKUP_KEY] = "write_failed"
	mem2.main_write_budget = 1
	var r2: Dictionary = _unlock(st2, "caterpie")
	_check(bool(r2["ok"]) and str(r2["warning"]) == "backup_failed" and st2.notices.has("backup_failed"), "B1: rollback failure -> committed with backup_failed warning (%s)" % [r2])
	_check((st2.data["unlocked"] as Array).has("caterpie") and str(mem2.data[SaveStore.MAIN_KEY]).contains("caterpie"), "B1: memory matches what is on disk")
	# The next load finds a newer main save and rewrites the backup
	mem2.fail_keys.clear()
	mem2.main_write_budget = -1
	var st3 = _store(mem2)
	var r3: Dictionary = st3.load_save()
	_check(bool(r3["ok"]) and str(mem2.data[SaveStore.BACKUP_KEY]) == str(mem2.data[SaveStore.MAIN_KEY]), "B1: stale backup repaired on load")
	# An unconfirmed write of this tab is not a merge at the next write
	var mem4 = HookBackend.new()
	var st4 = _store(mem4)
	st4.load_save()
	mem4.tamper_reads = func(key: String, text: String) -> String: return text + " " if key == SaveStore.MAIN_KEY and text.contains("caterpie") else text
	mem4.main_write_budget = 1
	var r4: Dictionary = _unlock(st4, "caterpie")
	_check(not bool(r4["ok"]) and str(r4["error"]) == "verify_failed", "B1: read-back mismatch -> verify_failed")
	mem4.tamper_reads = Callable()
	mem4.main_write_budget = -1
	var r5: Dictionary = _unlock(st4, "weedle")
	_check(bool(r5["ok"]) and not bool(r5["merged"]) and (st4.data["unlocked"] as Array).has("caterpie") and (st4.data["unlocked"] as Array).has("weedle"), "B1: own unconfirmed write adopted without a 'merged' notice (%s)" % [r5])


# A valid backup is never overwritten while storage is unavailable, its state unknown or the
# quarantine failed.
func _test_review_b2_never_destroy_backup() -> void:
	var good: Array = _progressed_backend()
	var mem = HookBackend.new()
	mem.data = (good[0]).data.duplicate()
	var backup_text: String = str(mem.data[SaveStore.BACKUP_KEY])
	# Broken main save and unwritable storage: use the backup, and do not replace it with a new save
	# after recovery
	mem.data[SaveStore.MAIN_KEY] = "{garbage"
	mem.fail_writes = "quota_exceeded"
	var st = _store(mem)
	var r: Dictionary = st.load_save()
	_check((r["notices"] as Array).has("storage_unavailable") and (st.data["unlocked"] as Array).has("weedle"), "B2: unavailable storage still loads the valid backup into memory")
	mem.fail_writes = ""
	var w: Dictionary = st.transact()
	_check(bool(w["ok"]) and str(mem.data[SaveStore.BACKUP_KEY]).contains("weedle"), "B2: later write keeps backup progress")
	_check(str(_quarantined(mem).get("main", "")) == "{garbage", "B2: corrupt main quarantined before being overwritten")
	# Broken main save and unreadable backup: read-only, no reset
	var mem2 = HookBackend.new()
	mem2.data = (good[0]).data.duplicate()
	mem2.data[SaveStore.MAIN_KEY] = "{garbage"
	mem2.read_fail_keys[SaveStore.BACKUP_KEY] = true
	var st2 = _store(mem2)
	var r2: Dictionary = st2.load_save()
	_check(not bool(r2["ok"]) and not st2.writable and (r2["notices"] as Array).has("storage_unavailable") and not (r2["notices"] as Array).has("reset_corrupt"), "B2: unreadable backup -> read-only, not reset (%s)" % [r2])
	mem2.read_fail_keys.clear()
	_check(str(mem2.data[SaveStore.BACKUP_KEY]) == backup_text, "B2: backup untouched")
	# Failed quarantine: the broken main save stays
	var mem3 = HookBackend.new()
	mem3.data = (good[0]).data.duplicate()
	mem3.data[SaveStore.MAIN_KEY] = "{garbage"
	mem3.fail_keys[SaveStore.CORRUPT_KEY] = "quota_exceeded"
	var st3 = _store(mem3)
	var r3: Dictionary = st3.load_save()
	_check(not st3.writable and (r3["notices"] as Array).has("restored_from_backup") and str(mem3.data[SaveStore.MAIN_KEY]) == "{garbage", "B2: quarantine failure -> no overwrite, read-only with backup in memory")
	var mem4 = HookBackend.new()
	mem4.data[SaveStore.MAIN_KEY] = "broken-main"
	mem4.data[SaveStore.BACKUP_KEY] = "broken-backup"
	mem4.fail_keys[SaveStore.CORRUPT_KEY] = "quota_exceeded"
	var st4 = _store(mem4)
	var r4: Dictionary = st4.load_save()
	_check(not (r4["notices"] as Array).has("reset_corrupt") and str(mem4.data[SaveStore.MAIN_KEY]) == "broken-main" and str(mem4.data[SaveStore.BACKUP_KEY]) == "broken-backup", "B2: both corrupt + quarantine failure -> nothing overwritten")
	# A new save that was never stored, no main save and a valid backup: adopt the backup before
	# writing
	var mem5 = HookBackend.new()
	mem5.data = (good[0]).data.duplicate()
	mem5.data.erase(SaveStore.MAIN_KEY)
	mem5.fail_reads = true
	var st5 = _store(mem5)
	st5.load_save()
	mem5.fail_reads = false
	var w5: Dictionary = st5.transact()
	_check(bool(w5["ok"]) and bool(w5["restored"]) and (st5.data["unlocked"] as Array).has("weedle") and str(mem5.data[SaveStore.BACKUP_KEY]).contains("weedle"), "B2: fresh in-memory save never overwrites a valid backup (%s)" % [w5])


# Two tabs at the same revision: B commits between A's read and write; A notices before the backup,
# merges and retries.
func _test_review_n1_equal_revision_race() -> void:
	var mem = HookBackend.new()
	var a = _store(mem)
	a.load_save()
	var b = _store(mem)
	b.load_save()
	mem.before_write = func(_key: String) -> void:
		_unlock(b, "onix")
	var ra: Dictionary = _unlock(a, "caterpie")
	_check(bool(ra["ok"]) and bool(ra["merged"]), "N1: concurrent commit detected during write (%s)" % [ra])
	for key in [SaveStore.MAIN_KEY, SaveStore.BACKUP_KEY]:
		var t: String = str(mem.data[key])
		_check(t.contains("onix") and t.contains("caterpie"), "N1: %s keeps both tabs' unlocks" % key)
	# Same revision but another write_id (overwritten): the next write merges this tab's progress
	# back
	var mem2 = HookBackend.new()
	var c = _store(mem2)
	c.load_save()
	var d = _store(mem2)
	d.load_save()
	_unlock(c, "caterpie")
	var overwrite: Dictionary = c.data.duplicate(true)
	_unlock(d, "onix")
	# c unknowingly overwrote d: main and backup are c's version with d's revision
	overwrite["revision"] = int(d.data["revision"])
	overwrite["write_id"] = "%032x" % 9999
	var txt := SaveStore.serialize(overwrite)
	mem2.data[SaveStore.MAIN_KEY] = txt
	mem2.data[SaveStore.BACKUP_KEY] = txt
	var rd: Dictionary = d.transact(func(doc: Dictionary) -> Dictionary:
		(doc["seen"] as Array).append("geodude")
		return {})
	_check(bool(rd["ok"]) and str(mem2.data[SaveStore.MAIN_KEY]).contains("onix") and str(mem2.data[SaveStore.MAIN_KEY]).contains("caterpie") and str(mem2.data[SaveStore.MAIN_KEY]).contains("geodude"), "N1: same revision but foreign write_id -> merge restores lost progress")


# An import starts a new lineage, and tabs of the old one no longer merge into it, which would undo
# the import.
func _test_review_n2_lineage() -> void:
	var mem = HookBackend.new()
	var x = _store(mem)
	x.load_save()
	var exported: String = str(x.export_text()["text"])
	_unlock(x, "caterpie")
	_unlock(x, "onix")
	var y = _store(mem)
	y.load_save()
	var lineage_before: String = str(x.data["lineage"])
	_check(bool(x.preview_import(exported)["ok"]) and bool(x.confirm_import()["ok"]), "N2: same-player rollback import")
	_check(str(x.data["lineage"]) != lineage_before and str(x.data["player_id"]) == str(y.data["player_id"]), "N2: import rotates lineage, keeps player_id")
	var ry: Dictionary = _unlock(y, "weedle")
	_check(bool(ry["replaced"]) and not bool(ry["merged"]), "N2: stale tab with old lineage is replaced, not merged")
	var z = _store(mem)
	z.load_save()
	_check(not (z.data["unlocked"] as Array).has("onix"), "N2: stale tab did not undo the import")


func _test_review_n4_n11_n5_n6() -> void:
	# A read-only save of a newer version is not exported
	var mem = HookBackend.new()
	mem.data[SaveStore.MAIN_KEY] = JSON.stringify({"format": "creature-arena-save", "schema_version": 4, "player_id": "ab".repeat(16), "revision": 9})
	var n = _store(mem)
	n.load_save()
	var ex: Dictionary = n.export_text()
	_check(not bool(ex["ok"]) and str(ex["error"]) == "newer_version", "N4: export refused while read-only for a newer save")
	# Import size limit
	var big := "{\"x\": \"" + "a".repeat(SaveStore.MAX_IMPORT_BYTES) + "\"}"
	_check(str(_store(Backends.MemoryBackend.new()).preview_import(big)["error"]) == "too_large", "N11: oversized import rejected")
	# Single elements of a wrong type are dropped without rejecting the save
	var good: Array = _progressed_backend()
	var mem2 = HookBackend.new()
	mem2.data = (good[0]).data.duplicate()
	for k in [SaveStore.MAIN_KEY, SaveStore.BACKUP_KEY]:
		var j: Dictionary = JSON.parse_string(str(mem2.data[k]))
		(j["seen"] as Array).append(25)
		(j["unlocked"] as Array).append({"x": 1})
		(j["stage_clears"] as Dictionary)["stage_01"] = "not-an-object"
		mem2.data[k] = JSON.stringify(j)
	var g = _store(mem2)
	var rg: Dictionary = g.load_save()
	_check(bool(rg["ok"]) and (rg["notices"] as Array).is_empty() and (g.data["unlocked"] as Array).has("weedle"), "N5: bad elements dropped, save kept (%s)" % [rg])
	# Times must be UTC with Z; invalid ones are replaced
	var mem3 = HookBackend.new()
	var t = _store(mem3)
	t.load_save()
	var jd: Dictionary = JSON.parse_string(str(mem3.data[SaveStore.MAIN_KEY]))
	jd["updated_at"] = "2026-10-20 08:00:00+08:00"
	jd["stage_clears"] = {"stage_01": {"first_clear_at": "yesterday"}, "stage_02": {"first_clear_at": "2026-10-20T01:02:03Z"}}
	mem3.data[SaveStore.MAIN_KEY] = JSON.stringify(jd)
	var t2 = _store(mem3)
	t2.load_save()
	var clears: Dictionary = t2.data["stage_clears"]
	_check(str(clears["stage_01"]["first_clear_at"]) == SaveStore.UNKNOWN_TIME and str(clears["stage_02"]["first_clear_at"]) == "2026-10-20T01:02:03Z", "N6: invalid first_clear_at replaced, valid kept (%s)" % [clears])
	_check(SaveStore.is_utc_iso(str(t2.data["updated_at"])), "N6: updated_at always UTC Z")
	_check(SaveStore.is_utc_iso("2026-10-20T01:02:03Z") and not SaveStore.is_utc_iso("2026-10-20T01:02:03") and not SaveStore.is_utc_iso("2026-13-20T01:02:03Z") and not SaveStore.is_utc_iso("2026-10-20 01:02:03Z"), "N6: UTC format checker")


# --- Import and lock regressions

func _doc_text(base: Dictionary, rev: int, family: String) -> String:
	var d: Dictionary = base.duplicate(true)
	(d["unlocked"] as Array).append(family)
	d["revision"] = rev
	d["write_id"] = "%032x" % (90000 + rev)
	return SaveStore.serialize(SaveStore.sanitize(d, content))


# With interleaved writes, progress reported as saved must not be lost silently.
func _test_final_b5_interleaved_tabs() -> void:
	# After A wrote and checked the main key and saw no conflict, B commits fully, then A writes the
	# backup
	var mem = HookBackend.new()
	var a = _store(mem)
	a.load_save()
	var b_state: Dictionary = a.data.duplicate(true)
	var rev0: int = int(a.data["revision"])
	mem.hook_key = SaveStore.BACKUP_KEY
	mem.before_write = func(_key: String) -> void:
		mem.data[SaveStore.MAIN_KEY] = _doc_text(b_state, rev0 + 1, "onix")
	var ra: Dictionary = _unlock(a, "caterpie")
	_check(bool(ra["ok"]) and bool(ra["merged"]), "B-5 probe A: main re-checked after backup write, conflict merged (%s)" % [ra])
	for key in [SaveStore.MAIN_KEY, SaveStore.BACKUP_KEY]:
		_check(str(mem.data[key]).contains("caterpie") and str(mem.data[key]).contains("onix"), "B-5 probe A: %s keeps both tabs' progress" % key)
	# If A closed before retrying, loading finds a newer backup of the same lineage and merges it
	# instead of overwriting it
	var mem2 = HookBackend.new()
	var c = _store(mem2)
	c.load_save()
	var base2: Dictionary = c.data.duplicate(true)
	var r0: int = int(c.data["revision"])
	mem2.data[SaveStore.MAIN_KEY] = _doc_text(base2, r0 + 1, "onix")
	mem2.data[SaveStore.BACKUP_KEY] = _doc_text(base2, r0 + 1, "caterpie").replace("%032x" % (90000 + r0 + 1), "%032x" % 77)
	var reload = _store(mem2)
	var rl: Dictionary = reload.load_save()
	_check((rl["notices"] as Array).has("merged") and (reload.data["unlocked"] as Array).has("onix") and (reload.data["unlocked"] as Array).has("caterpie"), "B-5: diverged main / backup (same rev, different write_id) merged on load (%s)" % [rl])
	_check(str(mem2.data[SaveStore.MAIN_KEY]).contains("caterpie") and str(mem2.data[SaveStore.BACKUP_KEY]).contains("onix"), "B-5: merged result written to main and backup")
	var mem3 = HookBackend.new()
	var d3 = _store(mem3)
	d3.load_save()
	var base3: Dictionary = d3.data.duplicate(true)
	var r3: int = int(d3.data["revision"])
	mem3.data[SaveStore.BACKUP_KEY] = _doc_text(base3, r3 + 2, "caterpie")
	var reload3 = _store(mem3)
	reload3.load_save()
	_check((reload3.data["unlocked"] as Array).has("caterpie") and str(mem3.data[SaveStore.MAIN_KEY]).contains("caterpie"), "B-5: newer same-lineage backup merged on load, not overwritten")
	# A writes the main key, B merges and commits, A's backup fails: A must not roll the main key
	# back
	var mem4 = HookBackend.new()
	var e = _store(mem4)
	e.load_save()
	var f = _store(mem4)
	f.load_save()
	mem4.hook_key = SaveStore.BACKUP_KEY
	mem4.before_write = func(_key: String) -> void:
		_unlock(f, "onix")
		mem4.fail_keys[SaveStore.BACKUP_KEY] = "quota_exceeded"
	var re: Dictionary = _unlock(e, "caterpie")
	mem4.fail_keys.clear()
	_check(not bool(re["ok"]), "B-5 probe E: A's backup failure reported")
	_check(str(mem4.data[SaveStore.MAIN_KEY]).contains("onix") and str(mem4.data[SaveStore.MAIN_KEY]).contains("caterpie"), "B-5 probe E: B's merged commit not rolled back by A")
	var re2: Dictionary = _unlock(e, "caterpie")
	_check(bool(re2["ok"]) and str(mem4.data[SaveStore.BACKUP_KEY]).contains("onix") and str(mem4.data[SaveStore.BACKUP_KEY]).contains("caterpie"), "B-5 probe E: A's retry merges and completes")


# Very deep nesting in known or unknown fields must not cause engine errors.
func _test_final_b6_deep_nesting() -> void:
	for depth in [150, 3000]:
		var deep := "[".repeat(depth) + "]".repeat(depth)
		var good: Array = _progressed_backend()
		var mem = HookBackend.new()
		mem.data = (good[0]).data.duplicate()
		var main_doc: Dictionary = JSON.parse_string(str(mem.data[SaveStore.MAIN_KEY]))
		var text := JSON.stringify(main_doc).replace("\"format\":", "\"junk\":" + deep + ",\"format\":")
		mem.data[SaveStore.MAIN_KEY] = text
		var st = _store(mem)
		var r: Dictionary = st.load_save()
		_check((st.data["unlocked"] as Array).has("weedle"), "B-6: depth %d unknown field ignored or fallen back, progress kept (%s)" % [depth, r])
		var text2 := JSON.stringify(main_doc).replace("\"seen\":[", "\"seen\":[" + deep + ",")
		mem.data[SaveStore.MAIN_KEY] = text2
		var st2 = _store(mem)
		st2.load_save()
		_check((st2.data["unlocked"] as Array).has("weedle"), "B-6: depth %d inside a known field -> falls back to backup" % depth)
		var payload := text2
		var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": SaveStore.SCHEMA_VERSION, "exported_at": "2026-10-20T00:00:00Z", "checksum": SaveStore.sha256_hex(payload), "payload": payload}
		# Deep elements of a known array are dropped and the import continues
		var pv: Dictionary = st2.preview_import(JSON.stringify(env))
		# Beyond the JSON parser's own limit (about 1024 levels) the whole text is unreadable:
		# bad_payload
		if depth < 1000:
			_check(bool(pv["ok"]) and int((pv["summary"] as Dictionary)["unlocked"]) == 2, "B-6 / X-8: depth %d element inside a known array dropped, import ok (%s)" % [depth, pv])
		else:
			_check(str(pv["error"]) == "bad_payload", "B-6: depth %d beyond the JSON parser limit -> bad_payload" % depth)
		var legacy = HookBackend.new()
		legacy.data[SaveStore.LEGACY_TEAM_KEY] = "[" + deep + "]"
		var st3 = _store(legacy)
		_check(bool(st3.load_save()["ok"]) and st3.data["team"].size() == (3 if depth < 1000 else 0), "B-6: depth %d legacy team ignored safely" % depth)
	_check(SaveStore.too_deep([[[[[[[[[1]]]]]]]]]) and not SaveStore.too_deep({"a": {"b": [1]}}), "B-6: depth checker")


func _test_final_s_items() -> void:
	# Failed probe, no main save and a broken backup: quarantine the backup before the first write
	# after recovery
	var mem = HookBackend.new()
	mem.data[SaveStore.BACKUP_KEY] = "broken-backup"
	mem.silent_drop_keys[SaveStore.PROBE_KEY] = true
	var st = _store(mem)
	_check((st.load_save()["notices"] as Array).has("storage_unavailable"), "S-a: probe failure detected")
	mem.silent_drop_keys.clear()
	var w: Dictionary = st.transact()
	_check(bool(w["ok"]) and str(_quarantined(mem).get("backup", "")) == "broken-backup", "S-a: corrupt backup quarantined before the first write (%s)" % [_quarantined(mem)])
	# Broken main, valid backup and failed probe: also report restored_from_backup
	var good: Array = _progressed_backend()
	var mem2 = HookBackend.new()
	mem2.data = (good[0]).data.duplicate()
	mem2.data[SaveStore.MAIN_KEY] = "{garbage"
	mem2.silent_drop_keys[SaveStore.PROBE_KEY] = true
	var st2 = _store(mem2)
	var n2: Array = st2.load_save()["notices"]
	_check(n2.has("storage_unavailable") and n2.has("restored_from_backup") and (st2.data["unlocked"] as Array).has("weedle"), "S-a: backup used while unavailable is announced (%s)" % [n2])
	_check(bool(st2.export_text()["ok"]), "S-b: real progress (from backup) can still be exported while storage is unavailable")
	# Unavailable storage with only a placeholder save: no export
	var mem3 = HookBackend.new()
	mem3.fail_reads = true
	var st3 = _store(mem3)
	st3.load_save()
	var ex3: Dictionary = st3.export_text()
	_check(not bool(ex3["ok"]) and str(ex3["error"]) == "no_data" and not st3.can_export(), "S-b: placeholder save is not exportable")
	# After a failed backup read-back the next unrelated write does not report merged
	var mem4 = HookBackend.new()
	var st4 = _store(mem4)
	st4.load_save()
	mem4.tamper_reads = func(key: String, text: String) -> String: return "" if key == SaveStore.BACKUP_KEY and text.contains("caterpie") else text
	var r4: Dictionary = _unlock(st4, "caterpie")
	mem4.tamper_reads = Callable()
	_check(not bool(r4["ok"]) and str(mem4.data[SaveStore.BACKUP_KEY]).contains("caterpie"), "S-f: backup holds this tab's failed write")
	var r5: Dictionary = _unlock(st4, "weedle")
	_check(bool(r5["ok"]) and not bool(r5["merged"]), "S-f: next unrelated write not reported as merged (%s)" % [r5])
	# Merging first-clear times ignores the 1970 placeholder and checks dates
	var stored := {"stage_clears": {"stage_01": {"first_clear_at": SaveStore.UNKNOWN_TIME}}}
	var mine := {"stage_clears": {"stage_01": {"first_clear_at": "2026-10-20T01:02:03Z"}}}
	_check(str(((SaveStore.merge(stored, mine)["stage_clears"] as Dictionary)["stage_01"] as Dictionary)["first_clear_at"]) == "2026-10-20T01:02:03Z", "S-g: placeholder time never wins a merge")
	_check(str(((SaveStore.merge(mine, stored)["stage_clears"] as Dictionary)["stage_01"] as Dictionary)["first_clear_at"]) == "2026-10-20T01:02:03Z", "S-g: placeholder time never wins a merge (reverse)")
	_check(not SaveStore.is_utc_iso("2026-02-30T00:00:00Z") and SaveStore.is_utc_iso("2024-02-29T23:59:59Z") and not SaveStore.is_utc_iso("2025-02-29T00:00:00Z") and not SaveStore.is_utc_iso("2026-04-31T00:00:00Z") and not SaveStore.is_utc_iso("2026-10-20T24:00:00Z"), "S-g: calendar-valid dates only")


# --- Lease and migration regressions

func _deep(n: int) -> String:
	return "[".repeat(n) + "]".repeat(n)


# A 150-level array in every top-level field loads and imports without engine errors.
func _test_round3_b6_every_field() -> void:
	var good: Array = _progressed_backend()
	var base_text: String = str((good[0]).data[SaveStore.MAIN_KEY])
	var base_doc: Dictionary = JSON.parse_string(base_text)
	for field in SaveStore.DOC_KEYS:
		var doc := base_doc.duplicate(true)
		doc.erase(field)
		var text := JSON.stringify(doc).trim_suffix("}") + ",\"%s\":%s}" % [field, _deep(150)]
		var mem = HookBackend.new()
		mem.data = (good[0]).data.duplicate()
		mem.data[SaveStore.MAIN_KEY] = text
		var st = _store(mem)
		st.load_save()
		# Scalar or structured fields replaced by deep nesting mean a broken save; array fields lose
		# the element
		if field == "unlocked":
			_check(st.data["team"].is_empty(), "B-6: deep '%s' in main -> loads without engine errors" % field)
		else:
			_check((st.data["unlocked"] as Array).has("weedle"), "B-6: deep '%s' in main -> progress kept (backup or projection)" % field)
		var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": 1, "exported_at": "2026-10-20T00:00:00Z", "checksum": SaveStore.sha256_hex(text), "payload": text}
		var pv: Dictionary = st.preview_import(JSON.stringify(env))
		_check(bool(pv["ok"]) or str(pv["error"]) in ["bad_payload", "bad_version"], "B-6: deep '%s' in import payload handled (%s)" % [field, pv["error"]])
		# Deep nesting in the fields of the export envelope too
		for env_field in ["format", "schema_version", "checksum", "payload"]:
			var env2 := env.duplicate()
			env2.erase(env_field)
			var env_text := JSON.stringify(env2).trim_suffix("}") + ",\"%s\":%s}" % [env_field, _deep(150)]
			var pv2: Dictionary = st.preview_import(env_text)
			_check(not bool(pv2["ok"]), "B-6: deep envelope '%s' rejected" % env_field)


# Unknown harmless subkeys are dropped before judging a field; settings nested too deep are ignored.
func _test_round3_x8() -> void:
	var good: Array = _progressed_backend()
	var mem = HookBackend.new()
	mem.data = (good[0]).data.duplicate()
	for k in [SaveStore.MAIN_KEY, SaveStore.BACKUP_KEY]:
		var j: Dictionary = JSON.parse_string(str(mem.data[k]))
		(j["stage_clears"] as Dictionary)["stage_01"] = {"first_clear_at": "2026-10-20T01:02:03Z", "junk": JSON.parse_string(_deep(150))}
		(j["settings"] as Dictionary)["junk"] = JSON.parse_string(_deep(150))
		(j["settings"] as Dictionary)["muted"] = true
		j["unknown_top"] = JSON.parse_string(_deep(150))
		mem.data[k] = JSON.stringify(j)
	var st = _store(mem)
	var r: Dictionary = st.load_save()
	_check(bool(r["ok"]) and (r["notices"] as Array).is_empty() and (st.data["stage_clears"] as Dictionary).has("stage_01") and bool((st.data["settings"] as Dictionary)["muted"]), "X-8: deep unknown sub-keys dropped, save kept (%s)" % [r])
	var legacy = HookBackend.new()
	legacy.data[SaveStore.LEGACY_TEAM_KEY] = JSON.stringify(["squirtle", "bulbasaur", "charmander"])
	legacy.data[SaveStore.LEGACY_SETTINGS_KEY] = "{\"language\":\"zh_CN\",\"junk\":" + _deep(150) + "}"
	var st2 = _store(legacy)
	var r2: Dictionary = st2.load_save()
	_check((r2["notices"] as Array).has("migrated_legacy") and st2.data["team"] == ["squirtle", "bulbasaur", "charmander"] and str((st2.data["settings"] as Dictionary).get("language", "")) == "zh_CN", "X-8: deep legacy settings junk ignored, team and language kept (%s)" % [st2.data["settings"]])
	var legacy2 = HookBackend.new()
	legacy2.data[SaveStore.LEGACY_TEAM_KEY] = JSON.stringify(["squirtle", "bulbasaur", "charmander"])
	legacy2.data[SaveStore.LEGACY_SETTINGS_KEY] = _deep(150)
	var st3 = _store(legacy2)
	st3.load_save()
	_check(st3.data["team"] == ["squirtle", "bulbasaur", "charmander"], "X-8: unusable legacy settings do not drop the legacy team")


# A conflict that remains after the last retry rolls back with a retryable error; another lineage
# gives save_replaced; a bad read-back fails; and a failed backup plus rollback commits only for a
# sole writer.
func _test_round3_writer_defense() -> void:
	# Another tab commits before every write of the main key, so each retry finds a conflict
	var mem = HookBackend.new()
	var a = _store(mem)
	a.load_save()
	var other: Dictionary = a.data.duplicate(true)
	var counter := [0]
	mem.every_write = func(key: String) -> void:
		if key == SaveStore.MAIN_KEY:
			counter[0] += 1
			var d: Dictionary = other.duplicate(true)
			(d["unlocked"] as Array).append(["onix", "geodude", "diglett", "abra", "gastly", "zubat"][mini(counter[0], 5)])
			d["revision"] = 50 + counter[0]
			d["write_id"] = "%032x" % (5000 + counter[0])
			mem.data[SaveStore.BACKUP_KEY] = SaveStore.serialize(SaveStore.sanitize(d, content))
	var r: Dictionary = _unlock(a, "caterpie")
	mem.every_write = Callable()
	_check(not bool(r["ok"]) and str(r["error"]) == "write_conflict", "defense: persistent conflict -> retryable write_conflict, never ok (%s)" % [r])
	var main_doc: Variant = _parse(str(mem.data[SaveStore.MAIN_KEY]))
	_check(main_doc is Dictionary and not (main_doc["unlocked"] as Array).has("caterpie"), "defense: own conflicting write rolled back")
	_check(main_doc is Dictionary and int(main_doc["revision"]) > 50, "defense: rollback snapshot revision does not go backwards")
	# The backup belongs to another lineage (an import elsewhere): save_replaced, and the main save
	# becomes the imported one
	var mem2 = HookBackend.new()
	var b = _store(mem2)
	b.load_save()
	var imported: Dictionary = b.data.duplicate(true)
	imported["lineage"] = "%032x" % 777
	imported["revision"] = 40
	imported["write_id"] = "%032x" % 778
	(imported["unlocked"] as Array).append("onix")
	var imported_text := SaveStore.serialize(SaveStore.sanitize(imported, content))
	mem2.hook_key = SaveStore.MAIN_KEY
	mem2.before_write = func(_k: String) -> void:
		mem2.data[SaveStore.BACKUP_KEY] = imported_text
	var r2: Dictionary = _unlock(b, "caterpie")
	_check(not bool(r2["ok"]) and str(r2["error"]) == "save_replaced" and str(b.data["lineage"]) == "%032x" % 777, "defense: cross-lineage conflict -> save_replaced, adopt the import (%s)" % [r2])
	_check(str(mem2.data[SaveStore.MAIN_KEY]).contains("onix") and not str(mem2.data[SaveStore.MAIN_KEY]).contains("caterpie"), "defense: main restored to the imported save")
	# A broken main key after writing the backup is a failure
	var mem3 = HookBackend.new()
	var c = _store(mem3)
	c.load_save()
	mem3.hook_key = SaveStore.BACKUP_KEY
	mem3.before_write = func(_k: String) -> void:
		mem3.data[SaveStore.MAIN_KEY] = "{garbage"
	var r3: Dictionary = _unlock(c, "caterpie")
	_check(not bool(r3["ok"]) and str(r3["error"]) == "write_conflict" and not (c.data["unlocked"] as Array).has("caterpie"), "defense: unreadable main after backup write -> failure (%s)" % [r3])
	# Backup and rollback both fail: retryable error with several writers, committed for a sole
	# writer
	for exclusive in [false, true]:
		var mem4 = HookBackend.new()
		var d4 = _store(mem4)
		d4.exclusive_writer = exclusive
		d4.load_save()
		mem4.fail_keys[SaveStore.BACKUP_KEY] = "write_failed"
		mem4.main_write_budget = 1
		var r4: Dictionary = _unlock(d4, "caterpie")
		if exclusive:
			_check(bool(r4["ok"]) and str(r4["warning"]) == "backup_failed", "defense: exclusive writer, backup + rollback failed -> committed with warning")
		else:
			_check(not bool(r4["ok"]) and str(r4["error"]) == "write_failed", "defense: non-exclusive writer, backup + rollback failed -> retryable failure (%s)" % [r4])


# A transact by a page that is not the writer touches no key.
func _test_round3_gate() -> void:
	var mem = HookBackend.new()
	var st = _store(mem)
	st.load_save()
	var writer := [false]
	st.writer_gate = func() -> bool: return writer[0]
	mem.ops.clear()
	var r: Dictionary = _unlock(st, "caterpie")
	_check(not bool(r["ok"]) and str(r["error"]) == "other_tab_active" and mem.ops.is_empty() and st.last_error == "", "gate: non-writer transact touches no storage and is not a save failure (%s, ops %s)" % [r, mem.ops])
	var ex: Dictionary = st.export_text()
	_check(bool(ex["ok"]) and st.can_export(), "gate: non-writer can export the stored save")
	writer[0] = true
	_check(bool(_unlock(st, "caterpie")["ok"]), "gate: writer writes normally")
	var ro = _store(mem)
	mem.ops.clear()
	var lr: Dictionary = ro.load_save(true)
	var wrote := false
	for op in mem.ops:
		if str(op[0]) == "write":
			wrote = true
	_check(not wrote and (ro.data["unlocked"] as Array).has("caterpie") and not bool(lr["ok"]), "gate: read-only load reads but never writes")


# --- Save v3 (random AI challenges)

func _v2_doc() -> Dictionary:
	return {
		"format": "creature-arena-save", "schema_version": 2, "player_id": "12".repeat(16), "lineage": "34".repeat(16), "write_id": "56".repeat(16),
		"revision": 11, "updated_at": "2026-10-19T08:00:00Z",
		"unlocked": ["bulbasaur", "charmander", "squirtle", "caterpie"], "seen": ["caterpie", "onix"],
		"stage_clears": {"stage_01": {"first_clear_at": "2026-10-18T01:00:00Z"}, "stage_02": {"first_clear_at": "2026-10-18T02:00:00Z"}},
		"claimed_rewards": ["stage:stage_01:first_clear"], "settled_battles": ["b1"],
		"unannounced_rewards": ["stage:stage_02:first_clear"], "team": ["caterpie", "charmander", "squirtle"], "settings": {"language": "zh_CN"},
		"egg_marks": 2, "egg_awards_count": 1, "rare_drought": 1,
		"eggs": [{"egg_id": "a".repeat(32), "seq": 0, "source_reward_id": "stage:stage_03:first_clear", "tier": "uncommon", "family_id": "pikachu", "commemorative": false,
			"duration_sec": 7200, "awarded_at_utc": "2026-10-18T03:00:00Z", "started_at_utc": "2026-10-19T07:00:00Z", "ready_at_utc": "2026-10-19T09:00:00Z", "hatched_at_utc": null}],
		"claimed_egg_sources": ["stage:stage_01:first_clear", "stage:stage_02:first_clear", "stage:stage_03:first_clear", "daily:2026-10-18:0", "daily:2026-10-18:1"],
		"incubator_egg_id": "a".repeat(32), "time_floor_utc": "2026-10-19T08:00:00Z", "time_anomalies": [],
		"pending_coop_results": [{"claim_token": "k".repeat(64), "room_id": "r1", "stage_id": "stage_04", "battle_id": "", "seat": "s0", "created_at_utc": "2026-10-19T07:30:00Z", "settled": false}],
		"tips_shown": ["egg_rules"], "legacy_v1": true,
	}


func _test_v3_migration() -> void:
	var mem = Backends.MemoryBackend.new()
	var v2 := JSON.stringify(_v2_doc())
	mem.data[SaveStore.MAIN_KEY] = v2
	mem.data[SaveStore.BACKUP_KEY] = v2
	var store = _store(mem)
	var res: Dictionary = store.load_save()
	var d: Dictionary = store.data
	_check(bool(res["ok"]) and int(d["schema_version"]) == 3 and str(_parse(str(mem.data[SaveStore.MAIN_KEY])).get("schema_version", "")) in ["3", "3.0"], "v3: v2 save migrated and rewritten as v3")
	_check(int(d["egg_marks"]) == 2 and d["pending_win_quality"] == [0, 0], "v3: marks kept, one 0 quality per existing mark (%s)" % [d["pending_win_quality"]])
	var egg: Dictionary = (d["eggs"] as Array)[0]
	_check((d["eggs"] as Array).size() == 1 and str(egg["family_id"]) == "pikachu" and str(egg["started_at_utc"]) == "2026-10-19T07:00:00Z" and str(egg["ready_at_utc"]) == "2026-10-19T09:00:00Z" and str(d["incubator_egg_id"]) == "a".repeat(32), "v3: eggs, timers and incubator kept")
	_check(int(d["egg_awards_count"]) == 1 and int(d["rare_drought"]) == 1 and d["team"] == ["caterpie", "charmander", "squirtle"] and (d["seen"] as Array).has("onix") and (d["unlocked"] as Array).has("caterpie"), "v3: award count, pity, team, seen, unlocks kept")
	_check((d["stage_clears"] as Dictionary).size() == 2 and (d["claimed_egg_sources"] as Array).size() == 5 and d["claimed_rewards"] == ["stage:stage_01:first_clear"] and d["settled_battles"] == ["b1"], "v3: old clears / sources / settled ids kept as history")
	_check((d["unannounced_rewards"] as Array).is_empty() and (d["rewarded_run_ids"] as Array).is_empty(), "v3: old unannounced stage rewards dropped, no new reward sources")
	_check(int(d["pve_run_seq"]) == 0 and int(d["pve_settled_seq"]) == 0 and d["active_run"] == null and (d["last_template"] as Dictionary).is_empty(), "v3: pve counters zero, no active run")
	_check(bool(d["legacy_v2"]) and bool(d["legacy_v1"]) and d["tips_shown"] == ["egg_rules"], "v3: legacy_v2 flag set for the pve_intro tip")
	_check((d["pending_coop_results"] as Array).size() == 1 and str(((d["pending_coop_results"] as Array)[0] as Dictionary)["stage_id"]) == "stage_04" and str(((d["pending_coop_results"] as Array)[0] as Dictionary)["difficulty"]) == "", "v3: old coop claim kept (stage id as history, no difficulty)")
	# v1 → v2 → v3
	var v1 := {"format": "creature-arena-save", "schema_version": 1, "player_id": "77".repeat(16), "revision": 2, "updated_at": "2026-10-01T00:00:00Z",
		"unlocked": ["pikachu"], "seen": [], "stage_clears": {"stage_01": {"first_clear_at": "2026-10-01T00:00:00Z"}}, "claimed_rewards": [], "settled_battles": [], "team": ["pikachu"], "settings": {}}
	var mig: Dictionary = SaveStore.migrate(v1, {"content": content, "player_id": "%032x" % 3, "now": "2026-10-20T00:00:00Z"})
	_check(bool(mig["ok"]) and int(mig["from_version"]) == 1 and SaveStore.validate(mig["doc"]) == "", "v3: v1 doc migrates through v2 to a valid v3 doc")
	var m: Dictionary = SaveStore.sanitize(mig["doc"], content)
	_check(bool(m["legacy_v1"]) and bool(m["legacy_v2"]) and int(m["egg_marks"]) == 0 and m["pending_win_quality"] == [] and (m["unlocked"] as Array).has("pikachu") and (m["stage_clears"] as Dictionary).has("stage_01"), "v3: v1 doc keeps unlocks and clears, no marks, both rule tips flagged")
	# No repeated migration: loading a v3 save changes nothing
	var again = _store(mem)
	again.load_save()
	_check(again.data == store.data, "v3: reloading a migrated save is stable")
	# An unknown newer version (v4) is read-only
	var mem4 = Backends.MemoryBackend.new()
	var v4 := _v2_doc()
	v4["schema_version"] = 4
	mem4.data[SaveStore.MAIN_KEY] = JSON.stringify(v4)
	var st4 = _store(mem4)
	_check((st4.load_save()["notices"] as Array).has("newer_version") and not st4.writable, "v3: v4 save is read-only")


func _v3_base() -> Dictionary:
	var mem = Backends.MemoryBackend.new()
	var store = _store(mem)
	store.load_save()
	return store.data.duplicate(true)


func _test_v3_sanitize() -> void:
	var base := _v3_base()
	var d := base.duplicate(true)
	d["egg_marks"] = 2
	d["pending_win_quality"] = [2, 1, 2, 7, "x"]
	var s: Dictionary = SaveStore.sanitize(d, content)
	_check(s["pending_win_quality"] == [2, 2], "sanitize: pending quality trimmed to the latest egg_marks entries and clamped (%s)" % [s["pending_win_quality"]])
	d["pending_win_quality"] = [2]
	s = SaveStore.sanitize(d, content)
	_check(s["pending_win_quality"] == [0, 2], "sanitize: missing pending quality padded with 0 in front (%s)" % [s["pending_win_quality"]])
	d["egg_marks"] = 0
	d["pending_win_quality"] = [1, 1]
	_check((SaveStore.sanitize(d, content)["pending_win_quality"] as Array).is_empty(), "sanitize: no pending quality without marks")
	# Current match
	var run := {"run_id": "b".repeat(32), "seq": 5, "difficulty": "hard", "seed": "9223372036854775807", "template_id": "cave_trio", "started_at_utc": "2026-10-20T00:00:00Z"}
	var r := base.duplicate(true)
	r["active_run"] = run.duplicate()
	r["pve_run_seq"] = 2
	r["pve_settled_seq"] = 4
	s = SaveStore.sanitize(r, content)
	_check(s["active_run"] is Dictionary and str((s["active_run"] as Dictionary)["seed"]) == "9223372036854775807" and int(s["pve_run_seq"]) == 5, "sanitize: valid active run kept, issued seq raised to cover it (%s)" % [s["active_run"]])
	r["pve_settled_seq"] = 5
	s = SaveStore.sanitize(r, content)
	_check(s["active_run"] == null and int(s["pve_run_seq"]) == 5, "sanitize: active run with seq <= settled seq is never reopened")
	r["pve_settled_seq"] = 0
	for bad in [{"run_id": "zz"}, {"seq": 0}, {"difficulty": "insane"}, {"seq": -3}]:
		var br: Dictionary = run.duplicate()
		br.merge(bad, true)
		r["active_run"] = br
		_check(SaveStore.sanitize(r, content)["active_run"] == null, "sanitize: invalid active run dropped (%s)" % [bad])
	var odd: Dictionary = run.duplicate()
	odd["seed"] = "-5"
	odd["template_id"] = "bad id!"
	odd["started_at_utc"] = "yesterday"
	r["active_run"] = odd
	var oa: Variant = SaveStore.sanitize(r, content)["active_run"]
	_check(oa is Dictionary and str((oa as Dictionary)["seed"]) == "" and str((oa as Dictionary)["template_id"]) == "" and str((oa as Dictionary)["started_at_utc"]) == SaveStore.UNKNOWN_TIME, "sanitize: bad seed / template / time fields blanked, run kept (%s)" % [oa])
	# Rewarded sources: only pve and coop, unique, the latest 256, with difficulties only for those
	var w := base.duplicate(true)
	var ids: Array = []
	var diffs := {}
	for i in 300:
		var src := "pve:%032x" % (i + 1)
		ids.append(src)
		diffs[src] = "normal"
	ids.append_array(["stage:stage_01:first_clear", "pve:nothex", "coop:room-1-b1", "coop:room-1-b1"])
	diffs["coop:room-1-b1"] = "insane"
	w["rewarded_run_ids"] = ids
	w["rewarded_difficulty"] = diffs
	s = SaveStore.sanitize(w, content)
	var kept: Array = s["rewarded_run_ids"]
	_check(kept.size() == 256 and str(kept[kept.size() - 1]) == "coop:room-1-b1" and not kept.has("pve:%032x" % 1) and not kept.has("stage:stage_01:first_clear"), "sanitize: rewarded sources capped to the latest 256 valid pve / coop ids")
	_check((s["rewarded_difficulty"] as Dictionary).size() == 256 and str((s["rewarded_difficulty"] as Dictionary)["coop:room-1-b1"]) == "" and str((s["rewarded_difficulty"] as Dictionary)[str(kept[0])]) == "normal", "sanitize: difficulties only for listed sources, invalid -> ''")
	# Statistics and templates
	var t := base.duplicate(true)
	t["pve_stats"] = {"easy": {"wins": 3, "losses": -1, "abandons": "x"}, "weird": {"wins": 9}}
	t["last_template"] = {"easy": "forest_swarm", "hard": "bad id!", "nightmare": "x"}
	s = SaveStore.sanitize(t, content)
	_check((s["pve_stats"] as Dictionary).keys() == ["easy", "normal", "hard"] and s["pve_stats"]["easy"] == {"wins": 3, "losses": 0, "abandons": 0}, "sanitize: stats per difficulty, bad numbers -> 0 (%s)" % [s["pve_stats"]])
	_check(s["last_template"] == {"easy": "forest_swarm"}, "sanitize: last template only for known difficulties and safe ids")
	# A wrong structure means a broken save, so use the backup
	for key in ["pending_win_quality", "rewarded_run_ids", "pve_run_seq", "last_template", "pve_stats", "active_run"]:
		var bad_doc := base.duplicate(true)
		bad_doc[key] = "oops"
		_check(SaveStore.validate(bad_doc) != "", "validate: %s with the wrong type fails" % key)


func _test_v3_merge() -> void:
	var base := _v3_base()
	var run5 := {"run_id": "c".repeat(32), "seq": 5, "difficulty": "easy", "seed": "1", "template_id": "t5", "started_at_utc": "2026-10-20T00:00:00Z"}
	var run6 := {"run_id": "d".repeat(32), "seq": 6, "difficulty": "hard", "seed": "2", "template_id": "t6", "started_at_utc": "2026-10-20T00:00:00Z"}
	# stored has settled 5 and mine still has 5 as current: merging must not reopen it
	var stored := base.duplicate(true)
	stored["pve_run_seq"] = 5
	stored["pve_settled_seq"] = 5
	stored["active_run"] = null
	var mine := base.duplicate(true)
	mine["pve_run_seq"] = 5
	mine["pve_settled_seq"] = 4
	mine["active_run"] = run5.duplicate()
	var m: Dictionary = SaveStore.sanitize(SaveStore.merge(stored, mine, content), content)
	_check(m["active_run"] == null and int(m["pve_settled_seq"]) == 5, "merge: a settled seq is never reopened by a stale tab")
	m = SaveStore.sanitize(SaveStore.merge(mine, stored, content), content)
	_check(m["active_run"] == null and int(m["pve_settled_seq"]) == 5, "merge: same result when the stale side is the newer revision")
	# Both have a current match: the higher number wins
	var other := base.duplicate(true)
	other["pve_run_seq"] = 6
	other["pve_settled_seq"] = 4
	other["active_run"] = run6.duplicate()
	m = SaveStore.sanitize(SaveStore.merge(mine, other, content), content)
	_check(m["active_run"] is Dictionary and str((m["active_run"] as Dictionary)["run_id"]) == "d".repeat(32) and int(m["pve_run_seq"]) == 6 and int(m["pve_settled_seq"]) == 4, "merge: newest active run wins, seq counters monotonic")
	m = SaveStore.sanitize(SaveStore.merge(other, mine, content), content)
	_check(str((m["active_run"] as Dictionary)["run_id"]) == "d".repeat(32), "merge: order-independent choice of active run")
	# Wins of mine are replayed on stored's quality and marks, not added
	var s2 := base.duplicate(true)
	var m2 := base.duplicate(true)
	EggRules.award_win(s2, "pve:%032x" % 101, "hard", content, "2026-10-20T00:00:00Z")
	EggRules.award_win(m2, "pve:%032x" % 102, "normal", content, "2026-10-20T00:00:00Z")
	EggRules.award_win(m2, "pve:%032x" % 103, "easy", content, "2026-10-20T00:00:00Z")
	m = SaveStore.sanitize(SaveStore.merge(s2, m2, content), content)
	_check(int(m["egg_marks"]) == 0 and (m["eggs"] as Array).size() == 1 and (m["rewarded_run_ids"] as Array).size() == 3 and (m["pending_win_quality"] as Array).is_empty(), "merge: 1 + 2 wins from two tabs -> exactly 1 egg, 0 marks")
	var expect := base.duplicate(true)
	EggRules.award_win(expect, "pve:%032x" % 101, "hard", content, "2026-10-20T00:00:00Z")
	EggRules.award_win(expect, "pve:%032x" % 102, "normal", content, "2026-10-20T00:00:00Z")
	EggRules.award_win(expect, "pve:%032x" % 103, "easy", content, "2026-10-20T00:00:00Z")
	_check(EggRules.same_egg((m["eggs"] as Array)[0], (expect["eggs"] as Array)[0]), "merge: replayed egg drawn with the merged quality sum (2 + 1 + 0)")
	# A win both sides recorded is not replayed
	m = SaveStore.sanitize(SaveStore.merge(s2, s2.duplicate(true), content), content)
	_check(int(m["egg_marks"]) == 1 and (m["rewarded_run_ids"] as Array).size() == 1, "merge: a win both sides recorded counts once")
	# stored's list is full and may be cut: replay only wins later than its oldest entry
	var full := base.duplicate(true)
	for i in 256:
		EggRules.award_win(full, "pve:%032x" % (1000 + i), "easy", content, "2026-10-20T00:00:00Z")
	var stale := full.duplicate(true)
	stale["rewarded_run_ids"] = ((full["rewarded_run_ids"] as Array).slice(0, 10)).duplicate()
	(stale["rewarded_run_ids"] as Array).push_front("pve:%032x" % 999)  # an old win that has left stored's list
	(stale["rewarded_difficulty"] as Dictionary)["pve:%032x" % 999] = "easy"
	EggRules.award_win(stale, "pve:%032x" % 5000, "hard", content, "2026-10-20T00:00:00Z")
	var full_marks: int = int(full["egg_marks"])
	m = SaveStore.sanitize(SaveStore.merge(full, stale, content), content)
	_check((m["rewarded_run_ids"] as Array).has("pve:%032x" % 5000) and not (m["rewarded_run_ids"] as Array).has("pve:%032x" % 999), "merge: with a full list only provably new wins replay; truncated old wins never re-granted")
	_check(int(m["egg_marks"]) == (full_marks + 1) % 3 and (m["pending_win_quality"] as Array).size() == int(m["egg_marks"]), "merge: invariant pending quality == marks after capped replay")


func _test_v3_export_import() -> void:
	var mem = Backends.MemoryBackend.new()
	var store = _store(mem)
	store.load_save()
	store.transact(func(doc: Dictionary) -> Dictionary:
		EggRules.award_win(doc, "pve:%032x" % 77, "hard", content, "2026-10-20T00:00:00Z")
		doc["active_run"] = {"run_id": "e".repeat(32), "seq": 3, "difficulty": "normal", "seed": "123", "template_id": "t1", "started_at_utc": "2026-10-20T00:00:00Z"}
		doc["pve_run_seq"] = 3
		doc["pve_settled_seq"] = 2
		(doc["pending_coop_results"] as Array).append({"claim_token": "q".repeat(64), "room_id": "r", "battle_id": "b-1", "seat": "s0", "difficulty": "hard", "created_at_utc": "2026-10-20T00:00:00Z", "settled": false})
		return {})
	var ex: Dictionary = store.export_text()
	var text: String = str(ex["text"])
	_check(bool(ex["ok"]) and text.contains("pending_win_quality") and text.contains("e".repeat(32)) and text.contains("pve:%032x" % 77) and text.contains("pve_settled_seq"), "v3 export carries pending quality, active run and reward records")
	_check(not text.contains("q".repeat(64)), "v3 export has no coop claim token")
	var dst = _store(Backends.MemoryBackend.new())
	dst.load_save()
	_check(bool(dst.preview_import(text)["ok"]) and bool(dst.confirm_import()["ok"]), "v3 export imports")
	_check(dst.data["pending_win_quality"] == [2] and str((dst.data["active_run"] as Dictionary)["run_id"]) == "e".repeat(32) and int(dst.data["pve_settled_seq"]) == 2 and (dst.data["rewarded_run_ids"] as Array).has("pve:%032x" % 77), "v3 import keeps pending quality, active run and settled seq")
	# A v2 export can still be imported and becomes v3
	var payload := JSON.stringify(_v2_doc())
	var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": 2, "exported_at": "2026-10-19T08:00:00Z", "checksum": SaveStore.sha256_hex(payload), "payload": payload}
	_check(bool(dst.preview_import(JSON.stringify(env))["ok"]) and bool(dst.confirm_import()["ok"]) and dst.data["pending_win_quality"] == [0, 0] and int(dst.data["egg_marks"]) == 2, "v2 export imports as v3 (marks + 0 quality placeholders)")
