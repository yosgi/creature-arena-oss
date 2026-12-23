extends SceneTree

# 设置存储、语言自动检测与持久化、设置覆盖层与即时刷新的 headless 测试。
# - Web：经 web_bridge 的 localStorage（假桥）；首次按 navigator.language 选择，刷新（新建 store）后保留。
# - 桌面：user:// 下临时 cfg 文件；首次按 OS 语言（可注入）选择。
# - 设置覆盖层：切换语言 / 音量 / 静音 → 写入存储、Loc 与播放层；菜单 / 设置层文案即时刷新。
# - app_main：主菜单设置入口与战斗设置请求打开同一个覆盖层，会话继续推进（不暂停）。
# 运行：godot --headless --path . -s res://tests/app/test_app_settings.gd

const Loc := preload("res://scripts/i18n/loc.gd")
const SettingsStore := preload("res://scripts/app/settings_store.gd")
const SettingsPanel := preload("res://scripts/app/settings_panel.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const MusicPlayer := preload("res://scripts/audio/music_player.gd")
const AppMain := preload("res://scripts/app/app_main.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")

const TEMP_CFG := "user://test_settings_tmp.cfg"
const TEMP_CFG_APP := "user://test_settings_app_tmp.cfg"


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


# Web 桥替身：假装运行在浏览器里，localStorage 存在字典中（多个实例共享同一字典 = 同一浏览器刷新）
class FakeWebBridge extends RefCounted:
	signal copy_finished(ok: bool)
	signal share_finished(ok: bool)
	var local: Dictionary = {}
	var session: Dictionary = {}
	var browser_language := "zh-CN"
	var web := true
	var copied_text := ""
	var diagnostic_lines: Array[String] = []

	func log_diagnostic(kind: String, detail: String = "") -> void:
		diagnostic_lines.append(kind + " " + detail)

	func diagnostic_text() -> String:
		return "DIAGNOSTIC MARKER\n" + "\n".join(diagnostic_lines)

	func copy_to_clipboard(value: String) -> void:
		copied_text = value
		copy_finished.emit(true)

	func is_web() -> bool:
		return web

	func get_pathname() -> String:
		return "/"

	func get_origin() -> String:
		return "https://arena.test"

	func replace_path(_p: String) -> void:
		pass

	func get_browser_language() -> String:
		return browser_language

	func local_get(key: String) -> String:
		return str(local.get(key, ""))

	func local_set(key: String, value: String) -> void:
		local[key] = value

	func local_remove(key: String) -> void:
		local.erase(key)

	func session_get(key: String) -> String:
		return str(session.get(key, ""))

	func session_set(key: String, value: String) -> void:
		session[key] = value

	func session_remove(key: String) -> void:
		session.erase(key)

	func can_share() -> bool:
		return false


class MockSim extends RefCounted:
	var elapsed := 0.0
	var tick := 0

	func advance(delta: float) -> void:
		elapsed += delta

	func drain_events() -> Array:
		return []

	func play_card(_side: String, _card_id: String, _target: Dictionary) -> bool:
		return true


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run.call_deferred()


func _run() -> void:
	_cleanup_files()
	_test_web_detection_and_persistence()
	_test_desktop_detection_and_persistence()
	_test_store_does_not_touch_session_storage()
	await _test_settings_panel()
	await _test_menu_live_refresh()
	await _test_app_main_settings()
	_cleanup_files()
	Loc.set_locale("en")
	await create_timer(0.2).timeout
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_app_settings: %d checks" % checks)
		quit(0)
	else:
		printerr("test_app_settings: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _cleanup_files() -> void:
	for p in [TEMP_CFG, TEMP_CFG_APP]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


# ---------------------------------------------------------------- 存储

func _test_web_detection_and_persistence() -> void:
	var bridge := FakeWebBridge.new()
	bridge.browser_language = "zh-TW"
	var store = SettingsStore.new(bridge)
	store.load_settings()
	_check(store.language == "zh_CN" and store.language_was_detected, "web: navigator zh-TW -> zh_CN (detected)")
	_check(is_equal_approx(store.sfx_volume, SettingsStore.DEFAULT_VOLUME) and not store.muted, "web: default volume, not muted")
	var fr := FakeWebBridge.new()
	fr.browser_language = "fr-FR"
	var store_fr = SettingsStore.new(fr)
	store_fr.load_settings()
	_check(store_fr.language == "en", "web: other browser language -> en")
	# 保存后"刷新"（新 store、同一 localStorage）保留
	store.set_language("en")
	store.set_sfx_volume(0.35)
	store.set_music_volume(0.25)
	store.set_muted(true)
	store.set_preferred_difficulty("hard")
	_check(bridge.local.has(SettingsStore.STORAGE_KEY), "web: saved to localStorage")
	bridge.browser_language = "zh-CN"
	var reloaded = SettingsStore.new(bridge)
	reloaded.load_settings()
	_check(reloaded.language == "en" and not reloaded.language_was_detected, "web: saved language survives refresh (beats browser language)")
	_check(is_equal_approx(reloaded.sfx_volume, 0.35) and reloaded.muted, "web: volume and mute survive refresh")
	_check(is_equal_approx(reloaded.music_volume, 0.25), "web: music volume survives refresh")
	_check(reloaded.preferred_difficulty == "hard", "web: chosen solo difficulty survives refresh")
	reloaded.set_preferred_difficulty("invalid")
	_check(reloaded.preferred_difficulty == "hard", "web: invalid solo difficulty is ignored")
	# 损坏的存储 → 默认值 + 自动检测
	bridge.local[SettingsStore.STORAGE_KEY] = "{not json"
	var broken = SettingsStore.new(bridge)
	broken.load_settings()
	_check(broken.language == "zh_CN" and is_equal_approx(broken.sfx_volume, SettingsStore.DEFAULT_VOLUME), "web: corrupt storage falls back to detection/defaults")
	# 评审 B2：字段类型错误（null / 数组 / 字符串 / 对象）→ 该字段用默认值、其余字段照常读取，且不产生脚本错误
	var bad_values := [
		{"sfx_volume": null, "muted": true},
		{"sfx_volume": [1], "muted": true},
		{"sfx_volume": "loud", "muted": true},
		{"sfx_volume": 0.4, "muted": "yes"},
		{"sfx_volume": 0.4, "muted": {}},
		{"language": 5, "sfx_volume": 0.4, "muted": true},
	]
	for bad in bad_values:
		bridge.local[SettingsStore.STORAGE_KEY] = JSON.stringify(bad)
		var st = SettingsStore.new(bridge)
		st.load_settings()
		var want_vol: float = 0.4 if typeof(bad.get("sfx_volume")) == TYPE_FLOAT else SettingsStore.DEFAULT_VOLUME
		var want_mute: bool = typeof(bad.get("muted")) == TYPE_BOOL and bool(bad.get("muted"))
		_check(is_equal_approx(st.sfx_volume, want_vol) and st.muted == want_mute and st.language in ["en", "zh_CN"], "web: typed read of %s" % JSON.stringify(bad))
	Loc.set_locale("en")


func _test_desktop_detection_and_persistence() -> void:
	var store = SettingsStore.new(null, TEMP_CFG)
	store.system_locale_override = "zh_Hans_CN"
	store.load_settings()
	_check(store.language == "zh_CN" and store.language_was_detected, "desktop: OS locale zh_Hans -> zh_CN")
	var store2 = SettingsStore.new(null, TEMP_CFG)
	store2.system_locale_override = "de_DE"
	store2.load_settings()
	_check(store2.language == "en", "desktop: OS locale de -> en")
	store.set_language("zh_CN")
	store.set_sfx_volume(0.9)
	_check(FileAccess.file_exists(TEMP_CFG), "desktop: settings.cfg written")
	var again = SettingsStore.new(null, TEMP_CFG)
	again.system_locale_override = "en_US"
	again.load_settings()
	_check(again.language == "zh_CN" and is_equal_approx(again.sfx_volume, 0.9) and not again.muted, "desktop: settings survive restart")
	again.apply_locale()
	_check(Loc.get_locale() == "zh_CN", "apply_locale sets Loc")
	Loc.set_locale("en")
	_check(SettingsStore.DEFAULT_PATH == "user://settings.cfg", "desktop default path user://settings.cfg")


# 设置只写 localStorage，不碰 sessionStorage 里的席位凭证
func _test_store_does_not_touch_session_storage() -> void:
	var bridge := FakeWebBridge.new()
	bridge.session["creature_arena.session"] = "{\"room_id\":\"r\"}"
	var store = SettingsStore.new(bridge)
	store.load_settings()
	store.set_language("zh_CN")
	store.set_muted(true)
	_check(bridge.session == {"creature_arena.session": "{\"room_id\":\"r\"}"}, "settings never touch session credentials")
	var stored: String = str(bridge.local.get(SettingsStore.STORAGE_KEY, ""))
	_check(not stored.contains("token") and stored.contains("zh_CN"), "settings payload only has local preferences")
	Loc.set_locale("en")


# ---------------------------------------------------------------- 覆盖层与刷新

func _test_settings_panel() -> void:
	var bridge := FakeWebBridge.new()
	bridge.browser_language = "en-US"
	var store = SettingsStore.new(bridge)
	store.load_settings()
	store.apply_locale()
	var sfx = SfxPlayer.new()
	sfx.unlocked = true
	root.add_child(sfx)
	var music = MusicPlayer.new()
	music.unlocked = true
	root.add_child(music)
	music.set_track("menu")
	_check(music.current_track == "menu" and music._players[music._active].playing, "menu music starts")
	var menu_player: AudioStreamPlayer = music._players[music._active]
	music.set_track("menu")
	_check(music._players[music._active] == menu_player, "requesting same track does not restart it")
	music.set_track("battle")
	_check(music.current_track == "battle" and music._players[music._active].playing, "battle music replaces menu music")
	music.play_result(true)
	_check(music.current_track == "victory" and music._result.playing and music._players[0].stream == null and music._players[1].stream == null, "victory cue releases battle loop data")
	music.set_track("menu")
	_check(music.current_track == "menu" and music._players[music._active].playing and not music._result.playing, "returning to menu stops result cue")
	var panel = SettingsPanel.new()
	bridge.log_diagnostic("viewport", "390x700")
	panel.setup(store, sfx, true, false, music, bridge)
	root.add_child(panel)
	await process_frame
	panel.log_button.pressed.emit()
	_check(panel.log_overlay.visible and panel.log_text.text.contains("DIAGNOSTIC MARKER") and panel.log_text.text.contains("390x700"), "settings opens current diagnostic log")
	panel.log_copy_button.pressed.emit()
	_check(bridge.copied_text == panel.log_text.text and panel.log_status.text == "Log copied", "diagnostic log can be copied")
	panel.log_back_button.pressed.emit()
	_check(not panel.log_overlay.visible and is_instance_valid(panel), "back closes log but keeps settings open")
	_check(panel.title_label.text == "Settings" and panel.note_label.visible, "panel in English, battle note shown")
	_check((panel.lang_buttons["en"] as Button).button_pressed and not (panel.lang_buttons["zh_CN"] as Button).button_pressed, "current language highlighted")
	_check((panel.lang_buttons["zh_CN"] as Button).text == "中文" and (panel.lang_buttons["en"] as Button).text == "English", "language buttons named in their own script")
	(panel.lang_buttons["zh_CN"] as Button).pressed.emit()
	_check(Loc.get_locale() == "zh_CN" and store.language == "zh_CN", "pressing 中文 switches language")
	_check(panel.title_label.text == "设置" and panel.close_button.text == "完成", "panel refreshed in Chinese immediately")
	_check(str(bridge.local.get(SettingsStore.STORAGE_KEY, "")).contains("zh_CN"), "language choice persisted")
	panel.volume_slider.value = 40
	panel.music_slider.value = 20
	_check(is_equal_approx(store.sfx_volume, 0.4) and is_equal_approx(sfx.volume, 0.4), "slider updates store and player volume")
	_check(is_equal_approx(store.music_volume, 0.2) and is_equal_approx(music.volume, 0.2), "music slider updates store and player")
	_check(panel.volume_value_label.text == "40%", "volume value label")
	panel.mute_check.button_pressed = true
	_check(store.muted and sfx.muted, "mute toggle updates store and player")
	_check(music.muted and music._players[music._active].stream_paused, "mute pauses music")
	_check(not sfx.play_ui("ui_click"), "muted player stays silent")
	var reloaded = SettingsStore.new(bridge)
	reloaded.load_settings()
	_check(reloaded.language == "zh_CN" and is_equal_approx(reloaded.sfx_volume, 0.4) and is_equal_approx(reloaded.music_volume, 0.2) and reloaded.muted, "audio settings persisted")
	var closed := [0]
	panel.closed.connect(func() -> void: closed[0] += 1)
	panel.close_button.pressed.emit()
	_check(closed[0] == 1, "close emits closed")
	await process_frame
	_check(not is_instance_valid(panel), "panel freed on close")
	var solo_panel = SettingsPanel.new()
	solo_panel.setup(store, sfx, true, true)
	root.add_child(solo_panel)
	await process_frame
	var quits := [0]
	solo_panel.quit_solo_requested.connect(func() -> void: quits[0] += 1)
	_check(solo_panel.quit_solo_button.visible and solo_panel.quit_solo_button.text == "退出对战", "solo settings show leave battle")
	solo_panel.quit_solo_button.pressed.emit()
	_check(quits[0] == 1, "solo leave button requests exit")
	await process_frame
	sfx.queue_free()
	music.queue_free()
	Loc.set_locale("en")
	await process_frame


func _test_menu_live_refresh() -> void:
	Loc.set_locale("en")
	var menu = MenuScreen.new()
	root.add_child(menu)
	await process_frame
	var title_en: String = menu.title_label.text
	var solo_label: Label = (menu._entry_labels[menu.solo_button] as Array)[0]
	_check(title_en == Loc.t("menu.title") and solo_label.text == "Solo Adventure" and not menu.title_label.visible, "menu in English without header")
	_check(menu.solo_button.get_index() < menu.friend_button.get_index() and menu.pokedex_button != null and menu.find_child("OnlineTeam", true, false) == null, "solo adventure first, room second, Pokédex on home")
	_check(menu.settings_button.text == "Settings", "menu settings entry")
	var sounds: Array = []
	menu.ui_sound.connect(func(id: String) -> void: sounds.append(id))
	var asked := [0]
	menu.settings_requested.connect(func() -> void: asked[0] += 1)
	menu.settings_button.pressed.emit()
	_check(asked[0] == 1 and sounds == ["ui_click"], "settings entry requests settings with a click sound")
	Loc.set_locale("zh_CN")
	_check(solo_label.text == "单人冒险" and menu.settings_button.text == "设置" and not menu.title_label.visible, "menu refreshed in Chinese without rebuilding")
	_check(menu.solo_button.get_theme_font("font") == Loc.font(), "menu buttons use Loc.font()")
	menu.queue_free()
	await process_frame
	var before := Loc.listener_count()
	Loc.set_locale("en")
	_check(before == Loc.listener_count(), "freed screens unsubscribed")


func _test_app_main_settings() -> void:
	Loc.set_locale("en")
	var store = SettingsStore.new(null, TEMP_CFG_APP)
	store.system_locale_override = "zh_CN"
	store.load_settings()
	var app = AppMain.new()
	app.settings = store
	# 不加载真实进度服务（避免启动补领读写 user://progress）
	app.progress = RefCounted.new()
	root.add_child(app)
	await process_frame
	_check(Loc.get_locale() == "zh_CN", "app applies detected language at startup")
	_check(app.screen != null and app.screen.get_script() == MenuScreen, "app starts at the menu")
	_check(app.sfx != null and is_equal_approx(app.sfx.volume, store.sfx_volume), "app sfx player uses stored volume")
	_check(app.music != null and app.music.current_track == "menu", "app starts menu music")
	app.screen.settings_button.pressed.emit()
	await process_frame
	_check(app.settings_panel != null and is_instance_valid(app.settings_panel), "menu settings entry opens overlay")
	_check(app.get_child(app.get_child_count() - 1) == app.settings_panel, "overlay on top")
	app.open_settings()
	_check(app.get_children().filter(func(c: Node) -> bool: return c.get_script() == SettingsPanel).size() == 1, "overlay not duplicated")
	(app.settings_panel.lang_buttons["en"] as Button).pressed.emit()
	var menu_now = app.screen
	_check(Loc.get_locale() == "en" and str(menu_now.title_label.text) == "Pokémon Rumblefield", "language switch refreshes the menu behind the overlay")
	app.settings_panel.close_button.pressed.emit()
	await process_frame
	_check(app.settings_panel == null, "overlay closed")
	# 战斗中打开设置不暂停会话：会话照常推进
	var solo = SoloSession.new({}, func(_cfg, _seed: int) -> RefCounted: return MockSim.new())
	solo.start()
	app.session = solo
	app.open_settings(true)
	var t0: float = solo.sim.elapsed
	app._process(0.5)
	_check(is_equal_approx(float(solo.sim.elapsed) - t0, 0.5), "session keeps running while settings are open")
	_check(app.settings_panel.note_label.visible, "battle overlay shows not-paused note")
	app.session = null
	app.queue_free()
	await process_frame
	var check_store = SettingsStore.new(null, TEMP_CFG_APP)
	check_store.load_settings()
	_check(check_store.language == "en" and not check_store.language_was_detected, "app persisted the language choice")
