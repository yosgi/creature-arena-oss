extends Control

# 应用壳：scenes/main.tscn 的根节点，管理屏幕切换与当前会话。
# 启动路由：Web 版路径 /join/<token>（或桌面 `-- --join=<token>`）→ 加入流程；
# sessionStorage 中有席位凭证 → 重连原席位；否则主菜单。
# 屏幕：MenuScreen → SOLO：BattleScreen(SoloSession)
#                  → FRIEND：RoomScreen(RemoteSession) → BattleScreen(RemoteSession) → 结果 / 离开
# 命令行（`godot --path . -- ...`）：--server=<url> 覆盖服务器地址；--placeholders 强制占位角色；--join=<token>。
# 设置（settings_store.gd）：启动时读取并应用语言与音量；设置覆盖层可从主菜单与战斗 HUD 打开，
# 只是叠在当前屏幕上的 Control，不暂停会话（单人 sim 与远程会话照常 update）。
# 音效（sfx_player.gd）：全局一个，跨屏幕保留；菜单 / 房间 / HUD 的 ui_sound 与战斗事件都交给它。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const WebBridge := preload("res://scripts/app/web_bridge.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamPickerScreen := preload("res://scripts/app/team_picker_screen.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")
const SettingsStore := preload("res://scripts/app/settings_store.gd")
const SettingsPanel := preload("res://scripts/app/settings_panel.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const BACKGROUND := Color("17232f")
const SOLO_TEAM_KEY := "creature_arena.solo_team"
const SOLO_TEAM_PATH := "user://solo_team.json"

var bridge = null
var api: Node = null
var sprites = null
var server_url := ""
var protocol_version := 1
var session = null
var screen: Control = null
var settings = null          # settings_store.gd；测试可在加入场景树前注入
var sfx = null               # sfx_player.gd
var settings_panel: Control = null


func _ready() -> void:
	get_viewport().transparent_bg = false
	# 中文字体只在客户端运行时设置：项目级 gui/theme/custom_font 会让不做资源导入的
	# headless 服务端（CI 部署）启动时报引擎错误（评审 B3）。
	var cjk: Font = Loc.font()
	ThemeDB.fallback_font = cjk
	var app_theme := Theme.new()
	app_theme.default_font = cjk
	theme = app_theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var args := OS.get_cmdline_user_args()
	if bridge == null:
		bridge = WebBridge.new()
	if settings == null:
		settings = SettingsStore.new(bridge)
		settings.load_settings()
	settings.apply_locale()
	sfx = SfxPlayer.new()
	sfx.name = "SfxPlayer"
	sfx.set_volume(float(settings.sfx_volume))
	sfx.set_muted(bool(settings.muted))
	add_child(sfx)
	protocol_version = AppSettings.protocol_version()
	server_url = AppSettings.resolve_server_url(bridge, args)
	sprites = SpriteLibrary.new()
	# 开发用：有本地素材时预览无素材画面
	sprites.force_placeholders = "--placeholders" in args
	api = RoomApi.new()
	api.name = "RoomApi"
	api.base_url = server_url
	api.protocol_version = protocol_version
	add_child(api)
	_route_startup(args)


func _process(delta: float) -> void:
	if session != null:
		session.update(delta)


func _route_startup(args: PackedStringArray) -> void:
	var token := ""
	if bridge.is_web():
		token = WebBridge.parse_join_token(bridge.get_pathname())
	if token == "":
		token = AppSettings.cmdline_value(args, "join")
	if token != "":
		_start_remote().start_join(token)
		return
	var creds := AppSettings.load_credentials(bridge)
	if not creds.is_empty():
		_start_remote().start_resume(creds)
		return
	show_menu()


# ---------------------------------------------------------------- 屏幕

func show_menu() -> void:
	_end_session()
	# 邀请链接加入失败后回菜单：把地址改回 /，避免刷新再次加入
	if bridge.is_web() and WebBridge.parse_join_token(bridge.get_pathname()) != "":
		bridge.replace_path("/")
	var menu: Control = MenuScreen.new()
	menu.name = "MenuScreen"
	menu.solo_requested.connect(start_solo)
	menu.team_requested.connect(show_team_picker)
	menu.friend_requested.connect(func() -> void: _start_remote().start_create())
	menu.settings_requested.connect(open_settings)
	menu.ui_sound.connect(_on_ui_sound)
	_set_screen(menu)


func start_solo() -> void:
	_end_session()
	var cfg = BattleConfig.load_default()
	var team := _load_solo_team(cfg)
	var teams: Dictionary = cfg.section("teams")
	teams["player"] = team
	cfg.data["teams"] = teams
	var solo = SoloSession.new(cfg)
	solo.ended.connect(show_menu)
	session = solo
	solo.start()
	_show_battle()


func show_team_picker() -> void:
	_end_session()
	var cfg = BattleConfig.load_default()
	var picker: Control = TeamPickerScreen.new()
	picker.name = "TeamPickerScreen"
	picker.setup(sprites, _load_solo_team(cfg))
	picker.team_confirmed.connect(func(team: Array) -> void:
		_save_solo_team(team)
		show_menu())
	picker.back_requested.connect(show_menu)
	picker.ui_sound.connect(_on_ui_sound)
	_set_screen(picker)


func _load_solo_team(cfg) -> Array:
	var raw := ""
	if bridge != null and bridge.is_web():
		raw = str(bridge.local_get(SOLO_TEAM_KEY))
	elif FileAccess.file_exists(SOLO_TEAM_PATH):
		raw = FileAccess.get_file_as_string(SOLO_TEAM_PATH)
	var parsed: Variant = JSON.parse_string(raw) if raw != "" else null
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


func _save_solo_team(team: Array) -> void:
	var text := JSON.stringify(team)
	if bridge != null and bridge.is_web():
		bridge.local_set(SOLO_TEAM_KEY, text)
	else:
		var file := FileAccess.open(SOLO_TEAM_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(text)


func _start_remote():
	_end_session()
	var remote = RemoteSession.new(api, BattleSocket.new(), bridge, server_url, protocol_version)
	remote.phase_changed.connect(_on_remote_phase)
	remote.ended.connect(show_menu)
	session = remote
	_show_room()
	return remote


func _show_room() -> void:
	var room: Control = RoomScreen.new()
	room.name = "RoomScreen"
	room.setup(session, bridge)
	room.menu_requested.connect(show_menu)
	room.ui_sound.connect(_on_ui_sound)
	_set_screen(room)


func _show_battle() -> void:
	var battle: Control = BattleScreen.new()
	battle.name = "BattleScreen"
	battle.sfx = sfx
	battle.settings_requested.connect(open_settings.bind(true))
	_set_screen(battle)
	battle.setup(session, sprites)


func _on_remote_phase(phase: String) -> void:
	match phase:
		"battle":
			_show_battle()
		"error", "lobby", "connecting":
			if screen == null or screen.get_script() != RoomScreen:
				_show_room()


# 旧屏幕可能正处于自身的输入回调中（如 HUD 的 LEAVE），只隐藏、停止处理并延迟释放
func _set_screen(next: Control) -> void:
	if screen != null:
		screen.visible = false
		screen.process_mode = Node.PROCESS_MODE_DISABLED
		screen.queue_free()
	screen = next
	add_child(screen)
	# 设置覆盖层始终在最上层
	if settings_panel != null and is_instance_valid(settings_panel):
		move_child(settings_panel, get_child_count() - 1)


# ---------------------------------------------------------------- 设置

# 打开设置覆盖层（已打开则不重复）；in_battle 时显示"对战不会暂停"提示
func open_settings(in_battle: bool = false) -> void:
	if settings_panel != null and is_instance_valid(settings_panel):
		return
	var panel: Control = SettingsPanel.new()
	panel.name = "SettingsPanel"
	panel.setup(settings, sfx, in_battle)
	panel.closed.connect(func() -> void: settings_panel = null)
	settings_panel = panel
	add_child(panel)


func _on_ui_sound(ui_id: String) -> void:
	if sfx != null:
		sfx.play_ui(ui_id)


func _end_session() -> void:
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
	old.dispose()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
