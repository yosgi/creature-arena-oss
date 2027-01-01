extends Control

# Application shell (root of scenes/main.tscn): switches screens and owns the current session, the settings overlay and
# the shared sound player.
#
# Startup, first match wins:
#   1. /join/<token> on the web, or `-- --join=<token>` on desktop: join that room.
#   2. Seat credentials in sessionStorage (the tab was reloaded): reconnect to the seat.
#   3. A resume ticket in localStorage that has not expired: offer to return to the room.
#   4. The main menu.
#
# The settings overlay is only a Control on top; it never pauses the session.
# Unclaimed co-op rewards are collected at startup and again when this tab becomes the save writer.
# Command line: --server=<url>, --join=<token>, --placeholders (no creature art).

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const WebBridge := preload("res://scripts/app/web_bridge.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const TrainingSession := preload("res://scripts/app/training_session.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const SaveManagementScreen := preload("res://scripts/app/save_management_screen.gd")
const CloudSaveClient := preload("res://scripts/app/cloud_save_client.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const SettingsStore := preload("res://scripts/app/settings_store.gd")
const SettingsPanel := preload("res://scripts/app/settings_panel.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const MusicPlayer := preload("res://scripts/audio/music_player.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")

const BACKGROUND := Color("102225")
const PICKER_ERROR_HOLD := 4.0   # seconds a failed save stays visible on the online team page before the planning timer returns
const SOLO_TEAM_KEY := "creature_arena.solo_team"
const SOLO_TEAM_PATH := "user://solo_team.json"
# Signals: start_pve(difficulty), start_practice(team), back_requested.
const SOLO_HUB_PATH := "res://scripts/app/solo_hub_screen.gd"
const SOLO_HUB_SIGNALS: Array[String] = ["start_pve", "start_practice", "back_requested"]
# See _show_pve_preview for its interface.
const PVE_PREVIEW_PATH := "res://scripts/app/pve_preview_screen.gd"
const PVE_PREVIEW_START_SIGNALS: Array[String] = ["fight_requested", "start_requested"]
const PVE_PREVIEW_BACK_SIGNALS: Array[String] = ["back_requested"]
# Emitted by a hub that shows the preview itself. When it is connected the hub does not emit start_pve.
const SOLO_HUB_READY_SIGNAL := "battle_ready"
# Loaded at runtime, so this script still compiles without it.
const PROGRESS_SERVICE_PATH := "res://scripts/progress/progress_service.gd"

# May be set before the node enters the tree, for tests.
var bridge = null            # web_bridge.gd or a stand-in
var api = null               # room_api.gd or a stand-in with create_room, join_room, resume_room, leave_room
var socket_factory: Callable # () -> battle_socket.gd instance; BattleSocket.new() when not set
var clock_unix: Callable     # () -> Unix seconds (UTC) for ticket expiry; system time when not set
var solo_hub_path := SOLO_HUB_PATH
var pve_preview_path := PVE_PREVIEW_PATH
var pve_session_factory: Callable  # (begin_result) -> solo challenge session or null; SoloSession.setup_pve when not set
var developer_mode := false
var solo_only := false   # the project website: no game server, so no rooms and no cloud saves
var progress = null          # progress_service.gd, loaded on first use and shared by all solo screens
var cloud_save = null
var sprites = null
var server_url := ""
var protocol_version := 1
var session = null
var screen: Control = null
var settings = null          # settings_store.gd
var sfx = null               # sfx_player.gd
var music = null             # music_player.gd
var _battle_music_climax := false
var settings_panel: Control = null
var coop_reclaim = null      # CoopClaims used to collect rewards left over from earlier sessions
var _pve_begin: Dictionary = {}   # begin_pve result while the preview waits for the player
var _was_progress_writer := false
var _seen_inbox_imported := 0
var _reclaim_timer := 0.0
var _web_diag_timer := 0.0
const RECLAIM_RETRY_SECONDS := 120.0
# Tells the Mac app's home window to show itself again (tools/macos/Adventure.swift, which also passes --home-pid).
const HOME_EXIT := 10


func _ready() -> void:
	get_viewport().transparent_bg = false
	# Set at runtime only: a project-wide custom font makes headless servers, which skip the resource import, log engine
	# errors at startup.
	var cjk: Font = Loc.font()
	ThemeDB.fallback_font = cjk
	var app_theme := Theme.new()
	app_theme.default_font = cjk
	theme = app_theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	var args := OS.get_cmdline_user_args()
	if bridge == null:
		bridge = WebBridge.new()
	var command_dev := OS.is_debug_build() and "--dev" in args
	var browser_dev: bool = bridge.has_method("developer_mode_requested") and bridge.developer_mode_requested()
	developer_mode = developer_mode or command_dev or browser_dev
	solo_only = solo_only or (bridge.has_method("solo_only") and bridge.solo_only())
	_diag("app-start", "web" if bridge.is_web() else "desktop")
	if settings == null:
		settings = SettingsStore.new(bridge)
		settings.load_settings()
	settings.apply_locale()
	if not settings.changed.is_connected(_sync_settings_to_progress):
		settings.changed.connect(_sync_settings_to_progress)
	sfx = SfxPlayer.new()
	sfx.name = "SfxPlayer"
	sfx.set_volume(float(settings.sfx_volume))
	sfx.set_muted(bool(settings.muted))
	add_child(sfx)
	music = MusicPlayer.new()
	music.name = "MusicPlayer"
	music.set_volume(float(settings.music_volume))
	music.set_muted(bool(settings.muted))
	add_child(music)
	protocol_version = AppSettings.protocol_version()
	server_url = AppSettings.resolve_server_url(bridge, args)
	sprites = SpriteLibrary.new()
	# Development: show the game as it looks without the art package.
	sprites.force_placeholders = "--placeholders" in args
	if not developer_mode:
		if api == null:
			var room_api: Node = RoomApi.new()
			room_api.name = "RoomApi"
			room_api.base_url = server_url
			room_api.protocol_version = protocol_version
			add_child(room_api)
			api = room_api
	if not developer_mode and not solo_only:
		cloud_save = CloudSaveClient.new()
		cloud_save.name = "CloudSaveClient"
		add_child(cloud_save)
		cloud_save.setup(api, bridge)
		if progress != null:
			cloud_save.set_progress(progress)
	_route_startup(args)
	if OS.has_feature("rumblefield_mac"):
		get_window().min_size = Vector2i(390, 480)
		var pad = preload("res://scripts/app/desktop_pad.gd").new()
		pad.name = "DesktopPad"
		add_child(pad)
	_reclaim_coop_claims()
	# Already the writer at startup and collected above, so the first frame must not collect again.
	_was_progress_writer = _progress_is_writer()


func _process(delta: float) -> void:
	if OS.has_feature("web"):
		_web_diag_timer += delta
		if _web_diag_timer >= 5.0:
			_web_diag_timer = 0.0
			var metrics := {
				"textureMB": roundi(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0),
				"fps": roundi(Performance.get_monitor(Performance.TIME_FPS)),
				"drawCalls": roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			}
			JavaScriptBridge.eval("window.__creatureArenaEngineMetrics = %s" % JSON.stringify(metrics), true)
	# Poll on every screen: it renews the lease and takes over soon after another tab closes.
	if progress != null and (progress as Object).has_method("poll"):
		(progress as Object).call("poll", delta)
		# This tab has just become the writer: retry the co-op claims that failed while the save was read-only.
		var writer_now := _progress_is_writer()
		if writer_now and not _was_progress_writer:
			_reclaim_coop_claims()
		_was_progress_writer = writer_now
		# Another, read-only tab left claims in the inbox and the writer has imported them.
		var imported: int = int((progress as Object).get("coop_inbox_imported")) if "coop_inbox_imported" in progress else 0
		if imported != _seen_inbox_imported:
			_seen_inbox_imported = imported
			_reclaim_coop_claims()
		# Some results were not available yet, for example because their battle was still running. Retry every two minutes.
		_reclaim_timer += delta
		if writer_now and _reclaim_timer >= RECLAIM_RETRY_SECONDS:
			_reclaim_timer = 0.0
			if coop_reclaim != null and int(coop_reclaim.waiting_count) > 0:
				_reclaim_coop_claims()
	if session != null:
		session.update(delta)
		_update_battle_music()


func _update_battle_music() -> void:
	if _battle_music_climax or music == null or music.current_track != "battle" or session == null or session.sim == null:
		return
	var sim = session.sim
	if bool(sim.is_over) or float(sim.elapsed) < 22.0:
		return
	if float(sim.team_hp_score("A")) + float(sim.team_hp_score("B")) <= 2.8:
		_battle_music_climax = true
		music.set_track("battle_hard")


func _progress_is_writer() -> bool:
	return progress != null and (progress as Object).has_method("is_writer") and bool((progress as Object).call("is_writer"))


# The Mac app's home window waits hidden for HOME_EXIT. When it is gone, or the arena was opened by itself, start the app
# that contains this one.
func _back_home() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--home-pid=") and OS.execute("/bin/kill", ["-0", arg.trim_prefix("--home-pid=")]) == 0:
			get_tree().quit(HOME_EXIT)
			return
	var outer := OS.get_executable_path().get_base_dir().path_join("../../../../..").simplify_path()
	if outer.ends_with(".app"):
		OS.create_process("/usr/bin/open", [outer])
	get_tree().quit()


# A portrait window shows the 720x1280 canvas as on a phone. A landscape window keeps the height and adds width, which the
# screens use for more columns (UiStyle.is_wide).
func _fit_window() -> void:
	var window := get_window()
	var aspect := Window.CONTENT_SCALE_ASPECT_EXPAND if window.size.x > window.size.y else Window.CONTENT_SCALE_ASPECT_KEEP
	if window.content_scale_aspect != aspect:
		window.content_scale_aspect = aspect


# Returns the route taken: "join", "reconnect", "resume" or "menu".
func _route_startup(args: PackedStringArray) -> String:
	if developer_mode:
		show_menu()
		return "menu"
	var token := ""
	if bridge.is_web():
		token = WebBridge.parse_join_token(bridge.get_pathname())
	if token == "":
		token = AppSettings.cmdline_value(args, "join")
	if token != "":
		_start_remote().start_join(token)
		return "join"
	var creds := AppSettings.load_credentials(bridge)
	if not creds.is_empty():
		_start_remote().start_reconnect(creds)
		return "reconnect"
	var ticket := AppSettings.load_resume_ticket(bridge, _now_unix())
	show_menu()
	if not ticket.is_empty():
		# Not automatic: resuming in a new tab would push out an old tab that is still playing.
		return "menu_resume"
	return "menu"


func _now_unix() -> float:
	return float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()


# --- Screens ---

func show_menu() -> void:
	_end_session()
	# Change the address back to /, or a reload would try the failed invitation again.
	if not developer_mode and bridge.is_web() and WebBridge.parse_join_token(bridge.get_pathname()) != "":
		bridge.replace_path("/")
	var menu: Control = MenuScreen.new()
	menu.name = "MenuScreen"
	menu.developer_mode = developer_mode
	menu.solo_only = solo_only
	menu.solo_requested.connect(show_solo_hub)
	menu.training_requested.connect(start_training)
	menu.resume_requested.connect(resume_room_from_ticket)
	menu.friend_requested.connect(show_mode_select)
	menu.pokedex_requested.connect(show_pokedex_home)
	menu.eggs_requested.connect(show_eggs_home)
	menu.saves_requested.connect(show_save_management)
	menu.settings_requested.connect(open_settings)
	menu.home_requested.connect(_back_home)
	menu.ui_sound.connect(_on_ui_sound)
	_set_screen(menu)
	menu.set_resume_available(not developer_mode and not AppSettings.load_resume_ticket(bridge, _now_unix()).is_empty())
	var svc = _get_progress()
	if svc != null and (svc as Object).has_method("egg_summary"):
		var eggs: Dictionary = svc.egg_summary()
		menu.set_egg_summary(int(eggs.get("marks", 0)), int(eggs.get("ready", 0)))
	_update_menu_coop_notice()


func show_eggs_home() -> void:
	show_solo_hub()
	if screen != null and screen.has_method("show_eggs"):
		screen.set("eggs_from_menu", true)
		screen.call("show_eggs")


func show_pokedex_home() -> void:
	_end_session()
	var svc = _get_progress()
	if svc == null:
		show_menu()
		return
	var dex := PokedexScreen.new()
	dex.name = "PokedexScreen"
	dex.setup(svc)
	dex.back_requested.connect(show_menu)
	dex.ui_sound.connect(_on_ui_sound)
	_set_screen(dex)


func show_save_management() -> void:
	if developer_mode:
		return
	_end_session()
	var saves := SaveManagementScreen.new()
	saves.name = "SaveManagementScreen"
	saves.setup(_get_progress(), bridge, cloud_save)
	saves.back_requested.connect(show_menu)
	saves.settings_imported.connect(_on_settings_imported)
	saves.ui_sound.connect(_on_ui_sound)
	_set_screen(saves)


func show_online_team() -> void:
	if session == null or session.is_remote() == false:
		show_menu()
		return
	var svc = _get_progress()
	if svc == null:
		show_menu()
		return
	var picker: Control = TeamPickerScreen.new()
	picker.name = "OnlineTeamPicker"
	picker.title_key = "menu.online_team"
	picker.setup(null, svc.get_online_team(), svc, true)
	# The planning timer keeps running on the server, so show it on the team page. An error stays for PICKER_ERROR_HOLD
	# seconds (failed[0] counts down) and a successful save clears it at once.
	var failed := [0.0]
	if session.is_coop():
		var tick := Timer.new()
		tick.wait_time = 0.25
		tick.autostart = true
		picker.add_child(tick)
		var show_left := func() -> void:
			if failed[0] > 0.0:
				failed[0] = maxf(0.0, failed[0] - tick.wait_time)
				return
			if session == null or not session.is_remote():
				return
			match str(session.get_room_state()):
				"planning":
					picker.set_status(Loc.t("room.coop.picker_timer", {"seconds": maxi(0, ceili(session.get_planning_left()))}), UiStyle.GOLD)
				"countdown":
					picker.set_status(Loc.t("room.coop.picker_starting"), UiStyle.GOLD)
				_:
					picker.set_status("")
		tick.timeout.connect(show_left)
		picker.ready.connect(show_left)
	picker.team_confirmed.connect(func(team: Array) -> void:
		failed[0] = 0.0
		var saved: Dictionary = svc.set_online_team(team)
		if bool(saved.get("ok", false)):
			if session.change_team(team):
				_show_room()
			else:
				failed[0] = PICKER_ERROR_HOLD
				picker.set_status(Loc.t("room.team.update_failed"))
		else:
			failed[0] = PICKER_ERROR_HOLD
			var code := str(saved.get("error", "write_failed"))
			picker.set_status(Loc.t("progress.team.error." + code) if svc.is_team_error(code) else Loc.t("progress.save.failed"))
	)
	picker.back_requested.connect(_show_room)
	picker.ui_sound.connect(_on_ui_sound)
	_set_screen(picker)


# Practice with the saved team. Also the fallback when the solo hub is missing.
func start_solo() -> void:
	_start_practice_with(_load_solo_team(BattleConfig.load_default()), show_menu)


# --- Solo hub ---

# Falls back to practice when the script is missing or lacks the expected signals.
func show_solo_hub() -> void:
	_end_session()
	var hub := _make_solo_hub()
	if hub == null:
		start_solo()
		return
	hub.name = "SoloHubScreen"
	if hub.has_method("setup"):
		hub.call("setup", _get_progress(), bridge)
	if hub.has_method("set_preferences"):
		hub.call("set_preferences", settings)
	if hub.has_signal("settings_imported"):
		hub.connect("settings_imported", _on_settings_imported)
	_wire_hub_pve(hub)
	hub.connect("start_practice", start_practice)
	hub.connect("back_requested", show_menu)
	if hub.has_signal("ui_sound"):
		hub.connect("ui_sound", _on_ui_sound)
	if hub.has_signal("settings_requested"):
		hub.connect("settings_requested", open_settings.bind(false))
	_set_screen(hub)


func _make_solo_hub() -> Control:
	if solo_hub_path == "" or not ResourceLoader.exists(solo_hub_path):
		return null
	var res: Resource = load(solo_hub_path)
	if not res is Script or not (res as Script).can_instantiate():
		return null
	var obj: Object = (res as Script).new()
	if not obj is Control:
		if obj is Node:
			(obj as Node).free()
		return null
	var hub: Control = obj
	for sig in SOLO_HUB_SIGNALS:
		if not hub.has_signal(sig):
			hub.free()
			return null
	# A hub with setup() needs the progress service.
	if hub.has_method("setup") and _get_progress() == null:
		hub.free()
		return null
	return hub


# null when the service is unavailable.
func _get_progress():
	if progress != null:
		return progress
	if not ResourceLoader.exists(PROGRESS_SERVICE_PATH):
		return null
	var res: Resource = load(PROGRESS_SERVICE_PATH)
	if not res is Script or not (res as Script).can_instantiate():
		return null
	var svc: Variant = (res as Script).call("create_developer") if developer_mode else (res as Script).call("create_default", bridge)
	if not svc is Object:
		return null
	if not developer_mode and (svc as Object).has_method("load_progress"):
		(svc as Object).call("load_progress")
	progress = svc
	if cloud_save != null:
		cloud_save.set_progress(progress)
	_sync_settings_to_progress()
	return progress


# Mirrors the settings into the save. Skipped until the service is loaded; its first write includes the current settings.
func _sync_settings_to_progress() -> void:
	_sync_web_update_menu()
	if progress != null and (progress as Object).has_method("update_settings"):
		(progress as Object).call("update_settings", settings.to_dict())


# Volume, mute and language belong to this device, so an imported save does not change them. Write this device's settings back
# so that the imported save matches.
func _on_settings_imported(_d: Dictionary) -> void:
	if settings == null:
		return
	_sync_settings_to_progress()


# Needs three different legal creatures; otherwise the saved team is used.
func start_practice(team: Array) -> void:
	var cfg = BattleConfig.load_default()
	var valid := _valid_team(cfg, team)
	_start_practice_with(valid if not valid.is_empty() else _load_solo_team(cfg), show_solo_hub)


# --- Solo challenge against a random opponent ---

# start_pve(difficulty) goes through start_pve; battle_ready(begin_result) means the hub has already shown the preview.
# The hub picks one by checking whether battle_ready is connected, so the preview never appears twice.
func _wire_hub_pve(hub: Control) -> void:
	hub.connect("start_pve", start_pve)
	if hub.has_signal(SOLO_HUB_READY_SIGNAL):
		hub.connect(SOLO_HUB_READY_SIGNAL, _on_pve_ready)


# begin_result may be omitted; the result of the last start_pve is used then.
func _on_pve_ready(begin_result: Variant = null) -> void:
	var res: Dictionary = begin_result if begin_result is Dictionary and not (begin_result as Dictionary).is_empty() else _pve_begin
	_pve_begin = {}
	if not AppSettings.to_bool(res.get("ok", false)):
		_pve_begin_failed("save_failed")
		return
	_start_pve_battle(res)


# begin_pve returns the unfinished run of the same difficulty if there is one.
# When it fails, stay in the hub and let it show the reason.
func start_pve(difficulty: String) -> void:
	var svc = _get_progress()
	if svc == null or not (svc as Object).has_method("begin_pve"):
		_pve_begin_failed("progress_unavailable")
		return
	var raw: Variant = (svc as Object).call("begin_pve", difficulty)
	var res: Dictionary = raw if raw is Dictionary else {}
	if not AppSettings.to_bool(res.get("ok", false)):
		var code := AppSettings.reason_of(res.get("error", ""))
		_pve_begin_failed(code if code != "" else "save_failed")
		return
	_show_pve_preview(res)


# The hub shows the reason when it has show_pve_error(code).
func _pve_begin_failed(code: String) -> void:
	if screen == null or str(screen.name) != "SoloHubScreen":
		show_solo_hub()
	if screen != null and screen.has_method("show_pve_error"):
		screen.call("show_pve_error", code)


# setup receives its arguments by name (progress, begin_result); a null icons argument makes the page create its own.
# fight_requested or start_requested starts the battle. back_requested returns to the hub and keeps the run.
# Without a usable preview script the battle starts directly.
func _show_pve_preview(begin_result: Dictionary) -> void:
	_end_session()
	var preview := _make_screen_from(pve_preview_path)
	if preview == null:
		_start_pve_battle(begin_result)
		return
	var start_sig := _first_signal(preview, PVE_PREVIEW_START_SIGNALS)
	var back_sig := _first_signal(preview, PVE_PREVIEW_BACK_SIGNALS)
	if start_sig == "" or back_sig == "":
		preview.free()
		_start_pve_battle(begin_result)
		return
	preview.name = "PvePreviewScreen"
	if preview.has_method("setup"):
		_call_by_arg_names(preview, "setup", {"progress": _get_progress(), "begin": begin_result.duplicate(true), "sprite": sprites})
	_pve_begin = begin_result.duplicate(true)
	preview.connect(start_sig, _on_pve_ready, CONNECT_ONE_SHOT)
	preview.connect(back_sig, show_solo_hub, CONNECT_ONE_SHOT)
	if preview.has_signal("team_requested"):
		preview.connect("team_requested", func() -> void:
			show_solo_hub()
			if screen != null and screen.has_method("show_team"):
				screen.call("show_team", begin_result))
	if preview.has_signal("ui_sound"):
		preview.connect("ui_sound", _on_ui_sound)
	_set_screen(preview)


# If the session cannot be built, return to the hub. Switching to practice would silently drop a run that counts for progress.
func _start_pve_battle(begin_result: Dictionary) -> void:
	_end_session()
	var pve_session = pve_session_factory.call(begin_result) if pve_session_factory.is_valid() else _make_pve_session(begin_result)
	if pve_session == null:
		_pve_begin_failed("session_unavailable")
		return
	pve_session.ended.connect(show_solo_hub)
	session = pve_session
	# Factories return a session that has not started yet.
	if pve_session.has_method("start"):
		pve_session.start()
	_show_battle()


func _make_pve_session(begin_result: Dictionary):
	var svc = _get_progress()
	if svc == null:
		return null
	var solo = SoloSession.new(BattleConfig.load_default())
	if not solo.has_method("setup_pve"):
		return null
	var ok: Variant = solo.call("setup_pve", svc, begin_result.duplicate(true))
	# setup_pve may return a bool or {ok}.
	if (typeof(ok) == TYPE_BOOL and not bool(ok)) or (ok is Dictionary and not AppSettings.to_bool((ok as Dictionary).get("ok", true))):
		return null
	return solo


# null when the script is missing, cannot be instantiated or is not a Control.
func _make_screen_from(path: String) -> Control:
	if path == "" or not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if not res is Script or not (res as Script).can_instantiate():
		return null
	var obj: Object = (res as Script).new()
	if not obj is Control:
		if obj is Node:
			(obj as Node).free()
		return null
	return obj


static func _first_signal(obj: Object, names: Array[String]) -> String:
	for n in names:
		if obj.has_signal(n):
			return n
	return ""


# Passes each value to the parameter whose name contains its key, and null to the others.
static func _call_by_arg_names(obj: Object, method: String, by_name: Dictionary) -> void:
	var script: Script = obj.get_script()
	var args: Array = []
	if script != null:
		for m in script.get_script_method_list():
			if str(m.get("name", "")) != method:
				continue
			for a in m.get("args", []):
				var arg_name := str((a as Dictionary).get("name", "")).to_lower()
				var v: Variant = null
				for k in by_name:
					if arg_name.contains(str(k)):
						v = by_name[k]
						break
				args.append(v)
			break
	obj.callv(method, args)


func start_training() -> void:
	_end_session()
	var index = _get_progress().content if developer_mode else null
	var training := TrainingSession.new(BattleConfig.load_default(), index)
	training.ended.connect(show_menu)
	session = training
	training.start()
	_show_battle()


func _start_practice_with(team: Array, on_ended: Callable) -> void:
	_end_session()
	var cfg = BattleConfig.load_default().for_adventure(developer_mode)
	var teams: Dictionary = cfg.section("teams")
	var allowed: Array = [] if developer_mode else ContentIndex.load_adventure_roster()
	var selected := _valid_team(cfg, team, allowed)
	teams["player"] = selected if not selected.is_empty() else teams["player"]
	cfg.data["teams"] = teams
	var solo = SoloSession.new(cfg)
	if solo.has_method("setup_practice"):
		solo.call("setup_practice", teams["player"])
	solo.ended.connect(on_ended)
	session = solo
	solo.start()
	_show_battle()


static func _valid_team(cfg, team: Array, allowed: Array = []) -> Array:
	var out: Array = []
	for id in team:
		var cid := str(id)
		if cfg.creature(cid).is_empty() or out.has(cid) or (not allowed.is_empty() and not allowed.has(cid)):
			return []
		out.append(cid)
	return out if out.size() == 3 else []


# Goes back to the menu when the ticket has expired.
func resume_room_from_ticket() -> void:
	if developer_mode:
		return
	var ticket := AppSettings.load_resume_ticket(bridge, _now_unix())
	if ticket.is_empty():
		show_menu()
		return
	_start_remote().start_resume_ticket(ticket)


func _load_solo_team(cfg) -> Array:
	var raw := ""
	if bridge != null and bridge.is_web():
		raw = str(bridge.local_get(SOLO_TEAM_KEY))
	elif FileAccess.file_exists(SOLO_TEAM_PATH):
		raw = FileAccess.get_file_as_string(SOLO_TEAM_PATH)
	var parsed: Variant = AppSettings.parse_json_quiet(raw) if raw != "" else null
	var candidate: Array = parsed if parsed is Array else cfg.section("teams").get("player", [])
	var result: Array = []
	for id in candidate:
		var name := str(id)
		if cfg.creature(name).is_empty() or result.has(name):
			return cfg.section("teams").get("player", []).duplicate()
		result.append(name)
	if result.size() != 3:
		return cfg.section("teams").get("player", []).duplicate()
	return result


func show_mode_select() -> void:
	if developer_mode:
		return
	_end_session()
	var picker: Control = RoomScreen.new()
	picker.name = "RoomScreen"
	picker.setup(null, bridge)
	# Older servers do not support co-op rooms; the entry is disabled with an explanation.
	picker.set_coop_supported(protocol_version >= AppSettings.COOP_MIN_PROTOCOL)
	picker.mode_chosen.connect(_on_mode_chosen)
	picker.menu_requested.connect(show_menu)
	picker.ui_sound.connect(_on_ui_sound)
	_set_screen(picker)


func _on_mode_chosen(mode: String) -> void:
	if mode == AppSettings.MODE_COOP:
		show_coop_select()
	else:
		start_create(mode)


func start_create(mode: String) -> void:
	if developer_mode:
		return
	_start_remote().start_create(mode)


# notice_key is an optional message at the top. Servers without co-op support go back to the mode selection.
func show_coop_select(notice_key: String = "") -> void:
	if developer_mode:
		return
	_end_session()
	if protocol_version < AppSettings.COOP_MIN_PROTOCOL:
		show_mode_select()
		return
	var picker: Control = RoomScreen.new()
	picker.name = "RoomScreen"
	picker.setup(null, bridge)
	picker.setup_coop_select(_get_progress(), notice_key, str(settings.preferred_difficulty))
	picker.coop_difficulty_chosen.connect(start_create_coop)
	picker.mode_select_requested.connect(show_mode_select)
	picker.menu_requested.connect(show_menu)
	picker.ui_sound.connect(_on_ui_sound)
	_set_screen(picker)


func start_create_coop(difficulty: String) -> void:
	if developer_mode:
		return
	settings.set_preferred_difficulty(difficulty)
	var team: Array = RemoteSession.CoopClaims.local_team(_get_progress())
	_start_remote().start_create_coop(difficulty, team)


func _start_remote():
	_end_session()
	var sock = socket_factory.call() if socket_factory.is_valid() else BattleSocket.new()
	var remote = RemoteSession.new(api, sock, bridge, server_url, protocol_version)
	if clock_unix.is_valid():
		remote.clock_unix = clock_unix
	# When joining, the room mode is not known yet, so a legal team is always sent along.
	remote.progress = _get_progress()
	remote.join_team = RemoteSession.CoopClaims.local_team(remote.progress)
	remote.phase_changed.connect(_on_remote_phase)
	remote.sim_changed.connect(_on_remote_sim_changed.bind(remote))
	remote.ended.connect(show_menu)
	session = remote
	_show_room()
	return remote


func _show_room() -> void:
	var room: Control = RoomScreen.new()
	room.name = "RoomScreen"
	room.setup(session, bridge)
	room.menu_requested.connect(show_menu)
	room.team_requested.connect(show_online_team)
	room.recreate_requested.connect(func(mode: String) -> void:
		if mode == AppSettings.MODE_COOP:
			show_coop_select()
		else:
			show_mode_select())
	room.ui_sound.connect(_on_ui_sound)
	_set_screen(room)


func _show_battle() -> void:
	var battle: Control = BattleScreen.new()
	battle.name = "BattleScreen"
	if OS.has_feature("rumblefield_mac"):
		battle.hud_factory = func():
			var hud = preload("res://scripts/ui/pad_battle_hud.gd").new()
			hud.keyboard = func() -> bool: return not is_instance_valid(settings_panel)
			return hud
	battle.sfx = sfx
	battle.diagnostic_sink = Callable(self, "_diag")
	battle.tutorial_steps = int(settings.tutorial_steps) if "tutorial_steps" in settings else 7
	if settings.has_method("mark_tutorial_step"):
		battle.tutorial_step_sink = Callable(settings, "mark_tutorial_step")
	battle.match_started.connect(_on_music_match_started)
	battle.match_result.connect(_on_music_match_result)
	battle.music_cue.connect(_on_music_cue)
	battle.next_opponent_requested.connect(_show_room)
	battle.settings_requested.connect(open_settings.bind(true))
	_set_screen(battle)
	# The app-wide preview library must not retain every animation seen across matches.
	# BattleScreen owns this library; all its atlases can be released with the screen.
	var battle_sprites := SpriteLibrary.new()
	battle_sprites.force_placeholders = sprites.force_placeholders
	battle.setup(session, battle_sprites)


func _on_music_match_started() -> void:
	_diag("battle-start", "online" if session != null and session.is_remote() else "solo")
	_battle_music_climax = false
	if music == null:
		return
	var hard: bool = (session != null and session.is_remote()) or str(settings.preferred_difficulty) == "hard"
	music.set_track("battle_hard" if hard else "battle")


func _on_music_cue(kind: String) -> void:
	if music != null:
		music.battle_cue(kind)


func _on_music_match_result(result: String, fresh: bool) -> void:
	if fresh:
		_diag("battle-result", result)
	if music == null:
		return
	if not fresh or result == "draw":
		music.stop()
	else:
		music.play_result(result == "victory")


func _on_remote_phase(phase: String) -> void:
	_diag("room-phase", phase)
	match phase:
		"battle":
			_show_battle()
		"error", "lobby", "connecting":
			if screen == null or screen.get_script() != RoomScreen:
				_show_room()


# A new battle started while phase was already "battle", for example when a disconnect hid the ready and countdown messages.
# phase_changed does not fire then, so return to the battle screen here. An open battle screen rebinds itself.
func _on_remote_sim_changed(remote) -> void:
	if remote != session or str(remote.phase) != "battle":
		return
	if screen == null or screen.get_script() != BattleScreen:
		# Wait until this signal has reached everyone, because the battle screen connects to sim_changed itself.
		_show_battle_if_still_needed.call_deferred(remote)


func _show_battle_if_still_needed(remote) -> void:
	if remote == session and str(remote.phase) == "battle" and (screen == null or screen.get_script() != BattleScreen):
		_show_battle()


# The old screen may still be inside its own input callback, so hide it and free it later.
func _set_screen(next: Control) -> void:
	_diag("screen", next.name)
	if screen != null:
		screen.visible = false
		screen.process_mode = Node.PROCESS_MODE_DISABLED
		screen.queue_free()
	screen = next
	add_child(screen)
	_sync_web_update_menu()
	if music != null and next.get_script() != BattleScreen:
		music.set_track("menu")
	# Keep the settings overlay on top.
	if settings_panel != null and is_instance_valid(settings_panel):
		move_child(settings_panel, get_child_count() - 1)


func _sync_web_update_menu() -> void:
	if OS.has_feature("web"):
		var on_menu: bool = screen != null and screen.get_script() == MenuScreen
		JavaScriptBridge.eval("window.__creatureArenaUpdates?.setMenu(%s, %s)" % [
			JSON.stringify(on_menu), JSON.stringify(Loc.get_locale()),
		], true)


# --- Settings ---

# in_battle adds the note that the battle does not pause.
func open_settings(in_battle: bool = false) -> void:
	if settings_panel != null and is_instance_valid(settings_panel):
		return
	var panel: Control = SettingsPanel.new()
	panel.name = "SettingsPanel"
	var solo_battle: bool = in_battle and session != null and not session.is_remote()
	panel.setup(settings, sfx, in_battle, solo_battle, music, bridge)
	panel.quit_solo_requested.connect(func() -> void:
		if session != null and not session.is_remote():
			session.leave())
	panel.closed.connect(func() -> void: settings_panel = null)
	settings_panel = panel
	add_child(panel)


func _diag(kind: String, detail: String = "") -> void:
	if bridge != null and bridge.has_method("log_diagnostic"):
		bridge.call("log_diagnostic", kind, detail)


func _on_ui_sound(ui_id: String) -> void:
	if sfx != null:
		sfx.play_ui(ui_id)


# send_leave gives up the seat; otherwise only the connection is closed.
func _end_session(send_leave: bool = false) -> void:
	if session == null:
		return
	var old = session
	session = null
	for sig in ["ended", "phase_changed"]:
		if old.has_signal(sig):
			for c in old.get_signal_connection_list(sig):
				var callable: Callable = c["callable"]
				if callable.get_object() == self:
					old.disconnect(sig, callable)
	if send_leave and old.has_method("leave"):
		old.leave()
	else:
		old.dispose()


# --- Co-op reward claims ---

# Unsettled claims are fetched, settled as in a live session (settle_coop is idempotent) and acknowledged. Settled ones only
# need the acknowledgement that failed before.
func _reclaim_coop_claims() -> void:
	if developer_mode:
		return
	var svc = progress
	if svc == null:
		if not _progress_script_has(RemoteSession.CoopClaims.PENDING_METHODS):
			return
		svc = _get_progress()
	if svc == null or not RemoteSession.CoopClaims.supports_claims(svc):
		return
	# First store claims kept in memory while the save was read-only; their room session may be long gone.
	RemoteSession.CoopClaims.flush_unsaved(svc)
	var claims: Array = RemoteSession.CoopClaims.pending_claims(svc)
	if claims.is_empty():
		return
	# Reuse the collector, which avoids duplicate requests per claim_token, and do not connect its signal twice.
	if coop_reclaim == null:
		coop_reclaim = RemoteSession.CoopClaims.new(api, svc)
		if clock_unix.is_valid():
			coop_reclaim.clock_unix = clock_unix
		coop_reclaim.changed.connect(_update_menu_coop_notice)
	coop_reclaim.reclaim(claims)
	_update_menu_coop_notice()


func _progress_script_has(names: Array[String]) -> bool:
	if not ResourceLoader.exists(PROGRESS_SERVICE_PATH):
		return false
	var res: Resource = load(PROGRESS_SERVICE_PATH)
	if not res is Script:
		return false
	for m in (res as Script).get_script_method_list():
		if names.has(str(m.get("name", ""))):
			return true
	return false


# How many rewards were collected or are still waiting; hidden when there are none.
func _update_menu_coop_notice() -> void:
	if screen == null or screen.get_script() != MenuScreen or not screen.has_method("set_coop_notice"):
		return
	var key := ""
	var params := {}
	if coop_reclaim != null:
		if int(coop_reclaim.settled_count) > 0:
			key = "menu.coop_reclaimed"
			params = {"count": int(coop_reclaim.settled_count)}
		elif str(coop_reclaim.state) == "retry" or int(coop_reclaim.waiting_count) > 0:
			key = "menu.coop_reclaim_pending"
	screen.call("set_coop_notice", key, params)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
