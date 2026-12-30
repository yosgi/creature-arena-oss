extends SceneTree
# Runs every suite (tests/*/test_*.gd) one after another in its own process and exits non-zero if
# one fails. It needs only Godot; tools/ci/run_tests.sh runs the same suites in parallel and
# documents the "# suite:" comments that both read. Files after "--" run only those suites.
# Every suite gets an empty save folder of its own.

# A script error after an await leaves a suite in its main loop, so limit its frames.
const MAX_FRAMES := "8000"
const ERROR_MARKERS := ["SCRIPT ERROR", "ERROR:", "Parse Error"]
# A suite stopped by --quit-after also exits with 0, so it must have printed that it passed.
const PASS_MARKERS := ["PASS", ": OK (", ": passed", ": 0 failures"]
const ART_SAMPLE := "res://assets/pokemon/pikachu/AnimData.xml"
const TAG := "# suite: "
const OwnSaves := preload("res://tests/support/own_saves.gd")


func _init() -> void:
	var failed: Array[String] = []
	var ran := 0
	var skipped := 0
	var has_art := FileAccess.file_exists(ART_SAMPLE)
	var chosen := OS.get_cmdline_user_args()
	for test_path in _find_suites() if chosen.is_empty() else Array(chosen):
		var tags := _tags(test_path)
		if tags.has("needs-art") and not has_art:
			print("SKIP %s (art package not installed, see tools/install_art.py)" % test_path)
			skipped += 1
			continue
		ran += 1
		if not _run_suite(test_path, tags):
			failed.append(test_path)
	if ran == 0:
		printerr("No test suites found")
		quit(1)
	elif failed.is_empty():
		print("ALL TESTS PASSED (%d suites, %d skipped)" % [ran, skipped])
		quit(0)
	else:
		printerr("FAILED: ", ", ".join(failed))
		quit(1)


func _find_suites() -> Array[String]:
	var suites: Array[String] = []
	for area in DirAccess.get_directories_at("res://tests"):
		for file in DirAccess.get_files_at("res://tests/" + area):
			if file.begins_with("test_") and file.ends_with(".gd"):
				suites.append("res://tests/%s/%s" % [area, file])
	return suites


func _tags(test_path: String) -> PackedStringArray:
	var tags := PackedStringArray()
	for line in FileAccess.get_file_as_string(test_path).split("\n"):
		if line.begins_with(TAG):
			tags.append(line.trim_prefix(TAG).strip_edges())
	return tags


func _run_suite(test_path: String, tags: PackedStringArray) -> bool:
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--quit-after", MAX_FRAMES, "-s", test_path]
	if OS.get_environment("FULL_BALANCE") != "1":
		for tag in tags:
			if tag.begins_with("quick-args "):
				args.append("--")
				args.append_array(tag.trim_prefix("quick-args ").split(" ", false))
	var saves := OwnSaves.new()
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	saves = null
	var text := "\n".join(PackedStringArray(output))
	print(text)
	var has_error := ERROR_MARKERS.any(func(marker: String) -> bool: return text.contains(marker))
	var has_pass := PASS_MARKERS.any(func(marker: String) -> bool: return text.contains(marker))
	var note := " (errors in output)" if has_error else ("" if has_pass else " (no pass marker)")
	print("%s -> exit %d%s" % [test_path, code, note])
	return code == 0 and has_pass and not has_error
