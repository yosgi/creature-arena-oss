extends SceneTree

# 精灵库测试：godot --headless --path . -s res://tests/view/test_view_sprites.gd
# 覆盖：PMD 素材解析（本地存在 assets/pokemon/ 时）、CopyOf 展开、占位退回且无 error/warning、dir_index 八方向。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

# 期望值来自 SpriteCollab d7bec27 的 AnimData.xml：[帧宽, 帧高, 帧数, 方向数]
const EXPECTED := {
	"pikachu": {
		"walk": [32, 40, 4, 8], "idle": [40, 56, 6, 8], "attack": [80, 80, 10, 8],
		"hurt": [40, 48, 12, 8], "faint": [40, 40, 8, 1],
	},
	"squirtle": {
		"walk": [32, 32, 4, 8], "idle": [32, 32, 8, 8], "attack": [64, 72, 10, 8],
		"hurt": [32, 40, 12, 8], "faint": [40, 32, 8, 1],
	},
	"charmander": {
		"walk": [32, 32, 4, 8], "idle": [32, 40, 4, 8], "attack": [64, 64, 11, 8],
		"hurt": [40, 40, 12, 8], "faint": [40, 32, 8, 1],
	},
	"bulbasaur": {
		"walk": [40, 40, 6, 8], "idle": [32, 40, 3, 8], "attack": [64, 72, 11, 8],
		"hurt": [24, 40, 12, 8], "faint": [32, 32, 8, 1],
	},
}


# 捕获引擎 error / warning 输出，用于断言“占位退回不产生任何报错”
class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var failures: Array[String] = []
var checks := 0
var logger := CaptureLogger.new()


func _initialize() -> void:
	OS.add_logger(logger)
	_test_dir_index()
	_test_parse_copy_of()
	_test_real_assets()
	_test_placeholders()
	_test_missing_paths()
	_test_cache()
	_test_trim_inactive_animations()
	OS.remove_logger(logger)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("test_view_sprites: OK (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: " + f)
		print("test_view_sprites: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures.append(msg)


func _test_dir_index() -> void:
	var cases := [
		[Vector2(0, 1), 0], [Vector2(1, 1), 1], [Vector2(1, 0), 2], [Vector2(1, -1), 3],
		[Vector2(0, -1), 4], [Vector2(-1, -1), 5], [Vector2(-1, 0), 6], [Vector2(-1, 1), 7],
		[Vector2(0.1, 1), 0], [Vector2(5, 0.3), 2], [Vector2(-0.2, -3), 4], [Vector2.ZERO, 0],
		[Vector2(-1, 0.05), 6], [Vector2(-1, -0.05), 6],
	]
	for c: Array in cases:
		var v: Vector2 = c[0]
		var want: int = c[1]
		var got: int = SpriteLibrary.dir_index(v)
		_check(got == want, "dir_index(%s) = %d, want %d" % [v, got, want])
	# dir_vector 与 dir_index 互逆
	for i in 8:
		_check(SpriteLibrary.dir_index(SpriteLibrary.dir_vector(i)) == i, "dir_vector/dir_index roundtrip %d" % i)


func _test_parse_copy_of() -> void:
	var xml := """<?xml version="1.0" ?>
<AnimData>
	<ShadowSize>1</ShadowSize>
	<Anims>
		<Anim>
			<Name>Walk</Name>
			<Index>0</Index>
			<FrameWidth>24</FrameWidth>
			<FrameHeight>32</FrameHeight>
			<Durations>
				<Duration>8</Duration>
				<Duration>10</Duration>
			</Durations>
		</Anim>
		<Anim>
			<Name>Strike</Name>
			<Index>2</Index>
			<CopyOf>Attack</CopyOf>
		</Anim>
		<Anim>
			<Name>Attack</Name>
			<Index>1</Index>
			<FrameWidth>48</FrameWidth>
			<FrameHeight>56</FrameHeight>
			<RushFrame>0</RushFrame>
			<HitFrame>1</HitFrame>
			<ReturnFrame>1</ReturnFrame>
			<Durations>
				<Duration>2</Duration>
				<Duration>4</Duration>
				<Duration>6</Duration>
			</Durations>
		</Anim>
		<Anim>
			<Name>Broken</Name>
			<CopyOf>Missing</CopyOf>
		</Anim>
	</Anims>
</AnimData>
"""
	var path := "user://test_view_animdata.xml"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(xml)
	f.close()
	var info := SpriteLibrary.parse_anim_data(path)
	_check(info.has("Walk") and info.has("Attack") and info.has("Strike"), "parse: has anims %s" % [info.keys()])
	_check(not info.has("Broken"), "parse: broken CopyOf dropped")
	if info.has("Strike"):
		var s: Dictionary = info["Strike"]
		_check(int(s["frame_width"]) == 48 and int(s["frame_height"]) == 56, "parse: CopyOf frame size")
		_check(str(s["source"]) == "Attack", "parse: CopyOf source = Attack")
		_check(int(s["hit_frame"]) == 1 and int(s["rush_frame"]) == 0 and int(s["return_frame"]) == 1, "parse: CopyOf carries attack timing markers")
		var d: PackedInt32Array = s["durations"]
		_check(d.size() == 3 and d[2] == 6, "parse: CopyOf durations %s" % [d])
	if info.has("Walk"):
		var w: Dictionary = info["Walk"]
		var wd: PackedInt32Array = w["durations"]
		_check(wd == PackedInt32Array([8, 10]), "parse: walk durations %s" % [wd])
	_check(SpriteLibrary.parse_anim_data("user://no_such_file.xml").is_empty(), "parse: missing file -> empty")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_real_assets() -> void:
	if not FileAccess.file_exists("res://assets/pokemon/pikachu/AnimData.xml"):
		print("test_view_sprites: SKIP real asset checks (assets/pokemon/ not present)")
		return
	var lib := SpriteLibrary.new()
	for creature: String in EXPECTED:
		var sset = lib.get_sprite_set("res://assets/pokemon/" + creature, Color.RED)
		_check(not sset.is_placeholder, "%s should load real sprites" % creature)
		_check(sset.anims.size() == 1 and sset.anims.has("idle"), "%s starts with only idle atlas decoded" % creature)
		var expected: Dictionary = EXPECTED[creature]
		for anim_name: String in expected:
			var want: Array = expected[anim_name]
			var anim = sset.get_anim(anim_name)
			_check(anim != null, "%s/%s exists" % [creature, anim_name])
			_check(sset.anims.has(anim_name) and not sset.lazy_anims.has(anim_name), "%s/%s decodes on first use" % [creature, anim_name])
			if anim == null:
				continue
			var tag := "%s/%s" % [creature, anim_name]
			_check(anim.frame_size == Vector2i(int(want[0]), int(want[1])), "%s frame size %s want %s" % [tag, anim.frame_size, want])
			_check(anim.frame_count == int(want[2]), "%s frame count %d want %d" % [tag, anim.frame_count, int(want[2])])
			_check(anim.dir_count == int(want[3]), "%s dir count %d want %d" % [tag, anim.dir_count, int(want[3])])
			_check(anim.durations.size() == anim.frame_count and anim.total_time > 0.0, "%s durations" % tag)
			for dir in 8:
				var tex: Texture2D = anim.get_frame(dir, 0.0, true)
				_check(tex != null and Vector2i(tex.get_size()) == anim.frame_size, "%s dir %d frame texture" % [tag, dir])
			# 第 dir 行的区域
			if anim.dir_count == 8:
				var at := anim.frames[5][1] as AtlasTexture
				_check(at != null and at.region.position == Vector2(anim.frame_size.x, anim.frame_size.y * 5), "%s atlas region row 5" % tag)
	# 进化形态必须用自己的图；Hurt/Faint/Sleep 别名不得导致整只退回占位图。
	for evolved: String in ["raichu", "wartortle", "blastoise", "charmeleon", "charizard", "ivysaur", "venusaur"]:
		var stage_set = lib.get_sprite_set("res://assets/pokemon/" + evolved, Color.RED)
		_check(not stage_set.is_placeholder, "%s should load evolved sprites" % evolved)
		for action: String in SpriteLibrary.ANIM_NAMES:
			var stage_anim = stage_set.get_anim(action)
			_check(stage_anim != null and stage_anim.get_frame(0, 0.0, stage_anim.loop) != null, "%s/%s should have a frame" % [evolved, action])
	# 时长：pikachu walk 8,10,8,10 tick
	var walk = lib.get_sprite_set("res://assets/pokemon/pikachu", Color.RED).get_anim("walk")
	_check(absf(walk.total_time - 36.0 / 60.0) < 0.0001, "pikachu walk total 36 ticks")
	_check(walk.frame_at(0.0, true) == 0 and walk.frame_at(9.0 / 60.0, true) == 1 and walk.frame_at(0.6 + 1.0 / 60.0, true) == 0, "frame_at loop")
	var faint = lib.get_sprite_set("res://assets/pokemon/pikachu", Color.RED).get_anim("faint")
	_check(faint.frame_at(100.0, false) == faint.frame_count - 1 and faint.is_finished(100.0), "faint holds last frame")


func _check_placeholder_set(sset, tag: String) -> void:
	_check(sset != null and sset.is_placeholder, "%s is placeholder" % tag)
	if sset == null:
		return
	for anim_name: String in SpriteLibrary.ANIM_NAMES:
		var anim = sset.get_anim(anim_name)
		_check(anim != null and anim.name == anim_name, "%s has %s" % [tag, anim_name])
		if anim == null:
			continue
		_check(anim.dir_count == 8, "%s/%s 8 dirs" % [tag, anim_name])
		_check(anim.frame_count >= 2, "%s/%s has animation frames" % [tag, anim_name])
		for dir in 8:
			_check(anim.get_frame(dir, 0.05, anim.loop) != null, "%s/%s dir %d frame" % [tag, anim_name, dir])


func _test_placeholders() -> void:
	var lib := SpriteLibrary.new()
	lib.force_placeholders = true
	var cfg := _load_config()
	var creatures: Dictionary = cfg.get("creatures", {})
	_check(creatures.size() >= 4, "config has creatures")
	for cid: String in creatures:
		var c: Dictionary = creatures[cid]
		var sset = lib.get_for_creature(c)
		_check_placeholder_set(sset, "forced " + cid)
		_check(sset.color.is_equal_approx(Color(str(c["placeholder_color"]))), "%s placeholder color" % cid)
	# 占位图各方向的像素确实不同（能分辨朝向）
	var sset = lib.get_sprite_set("res://assets/pokemon/pikachu", Color("f3d15c"))
	var walk = sset.get_anim("walk")
	var atlas_tex: Texture2D = (walk.frames[0][0] as AtlasTexture).atlas
	var img: Image = atlas_tex.get_image()
	if img != null and not img.is_empty():
		var down := img.get_region(Rect2i(0, 0, 32, 32))
		var up := img.get_region(Rect2i(0, 32 * 4, 32, 32))
		var right := img.get_region(Rect2i(0, 32 * 2, 32, 32))
		_check(down.get_data() != up.get_data(), "placeholder down != up")
		_check(down.get_data() != right.get_data(), "placeholder down != right")
		_check(down.get_pixel(16, 12).a > 0.5, "placeholder body is opaque at center")
	else:
		print("test_view_sprites: SKIP placeholder pixel checks (texture image unavailable)")


func _test_missing_paths() -> void:
	var lib := SpriteLibrary.new()
	_check_placeholder_set(lib.get_sprite_set("res://assets/pokemon/does_not_exist", Color.ORANGE), "missing dir")
	_check_placeholder_set(lib.get_sprite_set("", Color.ORANGE), "empty dir")
	_check_placeholder_set(lib.get_for_creature({}), "empty creature dict")
	_check_placeholder_set(lib.get_for_creature({"sprite_dir": "res://nowhere", "placeholder_color": "zz-not-a-color"}), "bad color")
	# XML 存在但 PNG 缺失
	var dir := "user://test_view_sprite_dir"
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir + "/AnimData.xml", FileAccess.WRITE)
	f.store_string("<AnimData><Anims><Anim><Name>Walk</Name><FrameWidth>32</FrameWidth><FrameHeight>32</FrameHeight><Durations><Duration>4</Duration></Durations></Anim></Anims></AnimData>")
	f.close()
	_check_placeholder_set(lib.get_sprite_set(dir, Color.ORANGE), "xml without png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/AnimData.xml"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _test_cache() -> void:
	var lib := SpriteLibrary.new()
	var a = lib.get_sprite_set("res://assets/pokemon/charmander", Color("ee9d5a"))
	var b = lib.get_sprite_set("res://assets/pokemon/charmander", Color("ee9d5a"))
	_check(a == b, "sprite set cached")
	var p1 = lib.get_placeholder(Color("7ed39c"))
	var p2 = lib.get_placeholder(Color("7ed39c"))
	_check(p1 == p2, "placeholder cached")


func _test_trim_inactive_animations() -> void:
	var lib := SpriteLibrary.new()
	var active = lib.get_sprite_set("res://assets/pokemon/pikachu", Color.YELLOW)
	var bench = lib.get_sprite_set("res://assets/pokemon/charizard", Color.RED)
	if active.is_placeholder or bench.is_placeholder:
		return
	var active_attack = active.get_anim("attack")
	var bench_attack = bench.get_anim("attack")
	_check(active_attack != null and bench_attack != null, "trim setup loads attacks")
	lib.trim_inactive_animations([active])
	_check(active.anims.has("attack"), "active attack remains loaded")
	_check(not bench.anims.has("attack") and bench.lazy_anims.has("attack"), "bench attack atlas released")
	var restored = bench.get_anim("attack")
	_check(restored != null and restored.frame_size == bench_attack.frame_size and restored.frame_count == bench_attack.frame_count,
		"bench attack reloads with original frame layout")


func _load_config() -> Dictionary:
	var text := FileAccess.get_file_as_string("res://data/battle_config.json")
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}
