extends Control

# 应用壳：scenes/main.tscn 的根节点，管理屏幕切换与当前会话。
# 启动路由：Web 版路径 /join/<token>（或桌面 `-- --join=<token>`）→ 加入流程；
# sessionStorage 中有席位凭证 → 重连原席位；否则主菜单。
# 屏幕：MenuScreen → SOLO：BattleScreen(SoloSession)
#                  → FRIEND：RoomScreen(RemoteSession) → BattleScreen(RemoteSession) → 结果 / 离开
# 命令行（`godot --path . -- ...`）：--server=<url> 覆盖服务器地址；--placeholders 强制占位角色；--join=<token>。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const WebBridge := preload("res://scripts/app/web_bridge.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")
const RoomScreen := preload("res://scripts/app/room_screen.gd")
const BattleScreen := preload("res://scripts/app/battle_screen.gd")

const BACKGROUND := Color("17232f")

var bridge = null
var api: Node = null
var sprites = null
var server_url := ""
var protocol_version := 1
var session = null
var screen: Control = null


func _ready() -> void:
	get_viewport().transparent_bg = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var args := OS.get_cmdline_user_args()
	bridge = WebBridge.new()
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
	menu.friend_requested.connect(func() -> void: _start_remote().start_create())
	_set_screen(menu)


func start_solo() -> void:
	_end_session()
	var solo = SoloSession.new()
	solo.ended.connect(show_menu)
	session = solo
	solo.start()
	_show_battle()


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
	_set_screen(room)


func _show_battle() -> void:
	var battle: Control = BattleScreen.new()
	battle.name = "BattleScreen"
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
