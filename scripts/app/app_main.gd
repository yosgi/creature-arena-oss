extends Control

# 应用壳：scenes/main.tscn 的根节点，管理屏幕切换与当前会话。
# 启动路由（协议 v3，docs/progression_2v2_contract.md 第 3 节），按优先级：
#   1. Web 版路径 /join/<token>（或桌面 `-- --join=<token>`）→ 加入流程；
#   2. sessionStorage 中有席位凭证（同一标签页刷新）→ WS 直接重连原席位；
#   3. localStorage 中有未过期的恢复票据（关闭标签后重开）→ POST /api/rooms/resume 换新会话与新票据后连接；
#      已过期的票据直接删除、不使用；
#   4. 主菜单。
# 屏幕：MenuScreen → 单人：show_solo_hub()（单人中心 solo_hub_screen.gd；缺失时回退为立即练习 BattleScreen(SoloSession)）
#                  → 好友：RoomScreen 模式选择（1v1 好友对战 / 2v2 四人对战 / 双人合作剧情）
#                    → 1v1 / 2v2：RoomScreen(RemoteSession) 大厅 → BattleScreen(RemoteSession) → 结果 / 离开
#                    → 合作：RoomScreen 合作选关（本机进度）→ 建房（stage_id + 本机队伍）→ 大厅（关卡、两名真人、两个 AI、资格）
#                      → BattleScreen（合作关卡条、奖励领取面板）；房主"改选关卡" → 离开本房间 → 选关（需重新邀请）
#                    错误页"重新开房" → 模式选择（合作房间 → 合作选关）；"返回主菜单" → 菜单
# 合作结算补领（协议 v4）：启动时对进度服务 pending_coop_claims() 中未领取的凭据逐个 POST /api/coop/result，
# 取回后按会话内同一流程结算（settle_coop 幂等）并 ack；结果在主菜单以一行提示展示。加入房间时带本机队伍（进度服务当前队伍）。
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
# 单人中心（单人进度方提供；信号 start_stage(stage_id)、start_practice(team)、back_requested）
const SOLO_HUB_PATH := "res://scripts/app/solo_hub_screen.gd"
const SOLO_HUB_SIGNALS: Array[String] = ["start_stage", "start_practice", "back_requested"]
# 单人进度服务（单人进度方提供；运行时 load，不 preload：并行开发期间该文件不可用时不影响本脚本编译）
const PROGRESS_SERVICE_PATH := "res://scripts/progress/progress_service.gd"

# 以下可在加入场景树前注入（测试 / 集成）：
var bridge = null            # web_bridge.gd 或替身
var api = null               # room_api.gd（Node）或替身：create_room / join_room / resume_room / leave_room
var socket_factory: Callable # () -> battle_socket.gd 实例；无效时 BattleSocket.new()
var clock_unix: Callable     # () -> Unix 秒（UTC）；恢复票据到期判断，无效时用系统时间
var solo_hub_path := SOLO_HUB_PATH
var stage_session_factory: Callable  # (stage_id: String) -> 单人关卡会话（solo_session 接口）或 null；无效时用 SoloSession.setup_stage
var progress = null          # progress_service.gd（懒加载，单人中心与关卡共用）；测试可注入
var sprites = null
var server_url := ""
var protocol_version := 1
var session = null
var screen: Control = null
var settings = null          # settings_store.gd；测试可在加入场景树前注入
var sfx = null               # sfx_player.gd
var settings_panel: Control = null
var coop_reclaim = null      # RemoteSession.CoopClaims：启动补领（可空）
var _was_progress_writer := false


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
	if not settings.changed.is_connected(_sync_settings_to_progress):
		settings.changed.connect(_sync_settings_to_progress)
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
	if api == null:
		var room_api: Node = RoomApi.new()
		room_api.name = "RoomApi"
		room_api.base_url = server_url
		room_api.protocol_version = protocol_version
		add_child(room_api)
		api = room_api
	_route_startup(args)
	_reclaim_coop_claims()


func _process(delta: float) -> void:
	# 单人进度写者锁：在任何屏幕都轮询，保证另一页关闭后及时接手、租约及时续期
	if progress != null and (progress as Object).has_method("poll"):
		(progress as Object).call("poll", delta)
		# 本标签刚成为存档写者（另一标签关闭 / 让出）：重试启动时因只读而没能结算的合作凭据
		var writer_now: bool = (progress as Object).has_method("is_writer") and bool((progress as Object).call("is_writer"))
		if writer_now and not _was_progress_writer:
			_reclaim_coop_claims()
		_was_progress_writer = writer_now
	if session != null:
		session.update(delta)


# 返回所走的路由："join" | "reconnect" | "resume" | "menu"（测试用）
func _route_startup(args: PackedStringArray) -> String:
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
		# 不自动恢复：由玩家在菜单点"回到房间"，避免新标签页顶掉正在对战的旧标签页
		return "menu_resume"
	return "menu"


func _now_unix() -> float:
	return float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()


# ---------------------------------------------------------------- 屏幕

func show_menu() -> void:
	_end_session()
	# 邀请链接加入失败后回菜单：把地址改回 /，避免刷新再次加入
	if bridge.is_web() and WebBridge.parse_join_token(bridge.get_pathname()) != "":
		bridge.replace_path("/")
	var menu: Control = MenuScreen.new()
	menu.name = "MenuScreen"
	menu.solo_requested.connect(show_solo_hub)
	menu.resume_requested.connect(resume_room_from_ticket)
	menu.friend_requested.connect(show_mode_select)
	menu.settings_requested.connect(open_settings)
	menu.ui_sound.connect(_on_ui_sound)
	_set_screen(menu)
	menu.set_resume_available(not AppSettings.load_resume_ticket(bridge, _now_unix()).is_empty())
	_update_menu_coop_notice()


# 立即练习（旧入口，也是单人中心缺失时的回退）：已保存队伍对战术 AI，结束回主菜单
func start_solo() -> void:
	_start_practice_with(_load_solo_team(BattleConfig.load_default()), show_menu)


# ---------------------------------------------------------------- 单人中心

# 单人中心：脚本存在且具备约定信号时实例化并接线，否则安全回退到立即练习。
func show_solo_hub() -> void:
	_end_session()
	var hub := _make_solo_hub()
	if hub == null:
		start_solo()
		return
	hub.name = "SoloHubScreen"
	if hub.has_method("setup"):
		hub.call("setup", _get_progress(), bridge)
	if hub.has_signal("settings_imported"):
		hub.connect("settings_imported", _on_settings_imported)
	hub.connect("start_stage", start_stage)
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
	# 单人中心需要进度服务（setup(progress, bridge)）：服务不可用时回退
	if hub.has_method("setup") and _get_progress() == null:
		hub.free()
		return null
	return hub


# 进度服务：progress_service.gd 的 create_default(bridge) + load_progress()；不可用时返回 null
func _get_progress():
	if progress != null:
		return progress
	if not ResourceLoader.exists(PROGRESS_SERVICE_PATH):
		return null
	var res: Resource = load(PROGRESS_SERVICE_PATH)
	if not res is Script or not (res as Script).can_instantiate():
		return null
	var svc: Variant = (res as Script).call("create_default", bridge)
	if not svc is Object:
		return null
	if (svc as Object).has_method("load_progress"):
		(svc as Object).call("load_progress")
	progress = svc
	_sync_settings_to_progress()
	return progress


# 设置变化同步进单人存档（存档 settings 字段）；进度服务尚未加载时跳过，加载后的首次写入会带上当前设置
func _sync_settings_to_progress() -> void:
	if progress != null and (progress as Object).has_method("update_settings"):
		(progress as Object).call("update_settings", settings.to_dict())


# 单人中心导入存档后带出的设置：不覆盖本机设置（音量 / 静音 / 语言属于这台设备，换设备导入不应改变）。
# 存档仍保存 settings 字段以满足契约：把本机当前设置写回进度服务，使导入后的存档与本机一致。
func _on_settings_imported(_d: Dictionary) -> void:
	if settings == null:
		return
	_sync_settings_to_progress()


# 单人中心的自由练习：指定队伍（3 只合法且不重复，否则用已保存队伍），结束回单人中心
func start_practice(team: Array) -> void:
	var cfg = BattleConfig.load_default()
	var valid := _valid_team(cfg, team)
	_start_practice_with(valid if not valid.is_empty() else _load_solo_team(cfg), show_solo_hub)


# NPC 关卡：stage_session_factory（若注入）或 SoloSession.setup_stage(progress, stage_id) 构造关卡会话；
# 都不可用时回退为自由练习。结束回单人中心。
func start_stage(stage_id: String) -> void:
	_end_session()
	var stage_session = stage_session_factory.call(stage_id) if stage_session_factory.is_valid() else _default_stage_session(stage_id)
	if stage_session == null:
		start_practice([])
		return
	stage_session.ended.connect(show_solo_hub)
	session = stage_session
	# 约定：工厂返回尚未开局的会话，由这里 start()
	if stage_session.has_method("start"):
		stage_session.start()
	_show_battle()


func _default_stage_session(stage_id: String):
	var svc = _get_progress()
	if svc == null:
		return null
	var solo = SoloSession.new(BattleConfig.load_default())
	if not solo.has_method("setup_stage"):
		return null
	solo.call("setup_stage", svc, stage_id)
	return solo


func _start_practice_with(team: Array, on_ended: Callable) -> void:
	_end_session()
	var cfg = BattleConfig.load_default()
	var teams: Dictionary = cfg.section("teams")
	teams["player"] = team
	cfg.data["teams"] = teams
	var solo = SoloSession.new(cfg)
	if solo.has_method("setup_practice"):
		solo.call("setup_practice", team)
	solo.ended.connect(on_ended)
	session = solo
	solo.start()
	_show_battle()


static func _valid_team(cfg, team: Array) -> Array:
	var out: Array = []
	for id in team:
		var cid := str(id)
		if cfg.creature(cid).is_empty() or out.has(cid):
			return []
		out.append(cid)
	return out if out.size() == 3 else []


# 菜单"回到房间"：用本机未过期的恢复票据换取原席位（票据已过期则回菜单）
func resume_room_from_ticket() -> void:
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
	_end_session()
	var picker: Control = RoomScreen.new()
	picker.name = "RoomScreen"
	picker.setup(null, bridge)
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
	_start_remote().start_create(mode)


# 合作选关：列出本机进度下可挑战的关卡；notice_key 为顶部提示（如改选后需重新发送邀请）
func show_coop_select(notice_key: String = "") -> void:
	_end_session()
	var picker: Control = RoomScreen.new()
	picker.name = "RoomScreen"
	picker.setup(null, bridge)
	picker.setup_coop_select(_get_progress(), notice_key)
	picker.coop_stage_chosen.connect(start_create_coop)
	picker.mode_select_requested.connect(show_mode_select)
	picker.menu_requested.connect(show_menu)
	picker.ui_sound.connect(_on_ui_sound)
	_set_screen(picker)


# 合作建房：stage_id + 本机编队（进度服务当前队伍）
func start_create_coop(stage_id: String) -> void:
	var team: Array = RemoteSession.CoopClaims.local_team(_get_progress())
	_start_remote().start_create_coop(stage_id, team)


# 房主改选关卡：服务端不支持房内改关 → 离开本房间（关闭房间）→ 回到合作选关，改选后重新邀请
func restage_coop() -> void:
	_end_session(true)
	show_coop_select("room.coop.restage_notice")


func _start_remote():
	_end_session()
	var sock = socket_factory.call() if socket_factory.is_valid() else BattleSocket.new()
	var remote = RemoteSession.new(api, sock, bridge, server_url, protocol_version)
	if clock_unix.is_valid():
		remote.clock_unix = clock_unix
	# 合作：资格 / 结算 / 凭据暂存走进度服务；加入时带本机队伍（不知道房间模式，队伍合法时总是带上）
	remote.progress = _get_progress()
	remote.join_team = RemoteSession.CoopClaims.local_team(remote.progress)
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
	room.recreate_requested.connect(func(mode: String) -> void:
		if mode == AppSettings.MODE_COOP:
			show_coop_select()
		else:
			show_mode_select())
	room.restage_requested.connect(restage_coop)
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


# send_leave：主动离开房间（合作改选关卡）；否则只关闭连接（dispose）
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


# ---------------------------------------------------------------- 合作结算补领

# 启动时补领：进度服务提供 pending_coop_claims() 时，对其中未结算的 claim_token 调用 POST /api/coop/result，
# 取回后按会话内同一流程（settle_coop 幂等 → ack）处理；已结算（上次 ack 失败）的只再 ack。进度服务脚本没有该接口时不加载进度服务。
func _reclaim_coop_claims() -> void:
	var svc = progress
	if svc == null:
		if not _progress_script_has(RemoteSession.CoopClaims.PENDING_METHODS):
			return
		svc = _get_progress()
	if svc == null or not RemoteSession.CoopClaims.supports_claims(svc):
		return
	var claims: Array = RemoteSession.CoopClaims.pending_claims(svc)
	if claims.is_empty():
		return
	# 已有补领器时复用（按 claim_token 去重进行中的请求），不重复连接信号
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


# 主菜单的合作补领提示：已补领 n 场 / 暂未领取（下次启动再试）；无补领时隐藏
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
