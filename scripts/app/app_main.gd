extends Control

# 应用壳：scenes/main.tscn 的根节点，管理屏幕切换与当前会话。
# 启动路由（协议 v3，docs/progression_2v2_contract.md 第 3 节），按优先级：
#   1. Web 版路径 /join/<token>（或桌面 `-- --join=<token>`）→ 加入流程；
#   2. sessionStorage 中有席位凭证（同一标签页刷新）→ WS 直接重连原席位；
#   3. localStorage 中有未过期的恢复票据（关闭标签后重开）→ POST /api/rooms/resume 换新会话与新票据后连接；
#      已过期的票据直接删除、不使用；
#   4. 主菜单。
# 屏幕：MenuScreen → 单人挑战（难度选择 + 开始）、孵蛋、存档管理、好友对战。
#                    → start_pve(difficulty) → progress.begin_pve → 对手预览页（pve_preview_screen.gd）
#                      → 开战：SoloSession.setup_pve(progress, begin_result) → BattleScreen → 结束回单人中心；预览页返回 → 单人中心（不放弃本场）
#                  → 好友：RoomScreen 模式选择（1v1 好友对战 / 双人合作挑战；四人 PvP 暂停开放）
#                    → 1v1 / 2v2：RoomScreen(RemoteSession) 大厅 → BattleScreen(RemoteSession) → 结果 / 离开
#                    → 合作：RoomScreen 合作难度选择 → 建房（difficulty + 本机队伍）→ 大厅（难度、随机对手、两名真人、两个 AI；
#                      房主可改难度）→ BattleScreen（合作条、奖励领取面板）
#                    错误页"重新开房" → 模式选择（合作房间 → 合作难度选择）；"返回主菜单" → 菜单
# 合作结算补领（协议 v5）：启动时与本标签成为存档写者时，对进度服务 pending_coop_claims() 中未领取的凭据逐个 POST /api/coop/result，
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
const PICKER_ERROR_HOLD := 4.0   # 在线编队页：保存失败提示保留的秒数，之后恢复显示合作准备计时
const SOLO_TEAM_KEY := "creature_arena.solo_team"
const SOLO_TEAM_PATH := "user://solo_team.json"
# 单人中心（单人界面方提供；信号 start_pve(difficulty)、start_practice(team)、back_requested；docs/v6_contract.md 第 6 节）
const SOLO_HUB_PATH := "res://scripts/app/solo_hub_screen.gd"
const SOLO_HUB_SIGNALS: Array[String] = ["start_pve", "start_practice", "back_requested"]
# 随机 AI 挑战的对手预览页（单人界面方提供；运行时 load。约定见 _show_pve_preview）
const PVE_PREVIEW_PATH := "res://scripts/app/pve_preview_screen.gd"
const PVE_PREVIEW_START_SIGNALS: Array[String] = ["fight_requested", "start_requested"]
const PVE_PREVIEW_BACK_SIGNALS: Array[String] = ["back_requested"]
# 单人中心内置预览时的"开战"信号（begin_result）：已连接时单人中心自己 begin_pve + 预览，不再发 start_pve
const SOLO_HUB_READY_SIGNAL := "battle_ready"
# 单人进度服务（单人进度方提供；运行时 load，不 preload：并行开发期间该文件不可用时不影响本脚本编译）
const PROGRESS_SERVICE_PATH := "res://scripts/progress/progress_service.gd"

# 以下可在加入场景树前注入（测试 / 集成）：
var bridge = null            # web_bridge.gd 或替身
var api = null               # room_api.gd（Node）或替身：create_room / join_room / resume_room / leave_room
var socket_factory: Callable # () -> battle_socket.gd 实例；无效时 BattleSocket.new()
var clock_unix: Callable     # () -> Unix 秒（UTC）；恢复票据到期判断，无效时用系统时间
var solo_hub_path := SOLO_HUB_PATH
var pve_preview_path := PVE_PREVIEW_PATH
var pve_session_factory: Callable  # (begin_result: Dictionary) -> 单人随机挑战会话（solo_session 接口）或 null；无效时用 SoloSession.setup_pve
var developer_mode := false
var progress = null          # progress_service.gd（懒加载，单人中心与关卡共用）；测试可注入
var cloud_save = null
var sprites = null
var server_url := ""
var protocol_version := 1
var session = null
var screen: Control = null
var settings = null          # settings_store.gd；测试可在加入场景树前注入
var sfx = null               # sfx_player.gd
var music = null             # music_player.gd
var _battle_music_climax := false
var settings_panel: Control = null
var coop_reclaim = null      # RemoteSession.CoopClaims：启动补领（可空）
var _pve_begin: Dictionary = {}   # 预览页等待"开战"时的 begin_pve 结果
var _was_progress_writer := false
var _seen_inbox_imported := 0
var _reclaim_timer := 0.0
var _web_diag_timer := 0.0
const RECLAIM_RETRY_SECONDS := 120.0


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
	var command_dev := OS.is_debug_build() and "--dev" in args
	var browser_dev: bool = bridge.has_method("developer_mode_requested") and bridge.developer_mode_requested()
	developer_mode = developer_mode or command_dev or browser_dev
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
	# 开发用：有本地素材时预览无素材画面
	sprites.force_placeholders = "--placeholders" in args
	if not developer_mode:
		if api == null:
			var room_api: Node = RoomApi.new()
			room_api.name = "RoomApi"
			room_api.base_url = server_url
			room_api.protocol_version = protocol_version
			add_child(room_api)
			api = room_api
		cloud_save = CloudSaveClient.new()
		cloud_save.name = "CloudSaveClient"
		add_child(cloud_save)
		cloud_save.setup(api, bridge)
		if progress != null:
			cloud_save.set_progress(progress)
	_route_startup(args)
	if OS.has_feature("rumblefield_mac"):
		var pad = preload("res://scripts/app/desktop_pad.gd").new()
		pad.name = "DesktopPad"
		add_child(pad)
	_reclaim_coop_claims()
	# 启动时已是写者：上面已补领过，首帧不再因"刚成为写者"重复取回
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
	# 单人进度写者锁：在任何屏幕都轮询，保证另一页关闭后及时接手、租约及时续期
	if progress != null and (progress as Object).has_method("poll"):
		(progress as Object).call("poll", delta)
		# 本标签刚成为存档写者（另一标签关闭 / 让出）：重试启动时因只读而没能结算的合作凭据
		var writer_now := _progress_is_writer()
		if writer_now and not _was_progress_writer:
			_reclaim_coop_claims()
		_was_progress_writer = writer_now
		# 写者从合作凭据收件箱补存了凭据（另一只读标签页打的合作局）：补领
		var imported: int = int((progress as Object).get("coop_inbox_imported")) if "coop_inbox_imported" in progress else 0
		if imported != _seen_inbox_imported:
			_seen_inbox_imported = imported
			_reclaim_coop_claims()
		# 还有暂未取回的合作结果（如对局当时尚未结束）：写者每 2 分钟再补领一次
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


# 返回所走的路由："join" | "reconnect" | "resume" | "menu"（测试用）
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
		# 不自动恢复：由玩家在菜单点"回到房间"，避免新标签页顶掉正在对战的旧标签页
		return "menu_resume"
	return "menu"


func _now_unix() -> float:
	return float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()


# ---------------------------------------------------------------- 屏幕

func show_menu() -> void:
	_end_session()
	# 邀请链接加入失败后回菜单：把地址改回 /，避免刷新再次加入
	if not developer_mode and bridge.is_web() and WebBridge.parse_join_token(bridge.get_pathname()) != "":
		bridge.replace_path("/")
	var menu: Control = MenuScreen.new()
	menu.name = "MenuScreen"
	menu.developer_mode = developer_mode
	menu.solo_requested.connect(show_solo_hub)
	menu.training_requested.connect(start_training)
	menu.resume_requested.connect(resume_room_from_ticket)
	menu.friend_requested.connect(show_mode_select)
	menu.pokedex_requested.connect(show_pokedex_home)
	menu.eggs_requested.connect(show_eggs_home)
	menu.saves_requested.connect(show_save_management)
	menu.settings_requested.connect(open_settings)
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
	# 合作准备阶段计时在服务端继续走：编队页底部显示剩余时间。
	# 出错提示先保留 ERROR_HOLD 秒（failed[0] 为剩余秒数），之后恢复计时；再次保存成功时立即清零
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


# 设置变化同步进单人存档（存档 settings 字段）；进度服务尚未加载时跳过，加载后的首次写入会带上当前设置
func _sync_settings_to_progress() -> void:
	_sync_web_update_menu()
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


# ---------------------------------------------------------------- 单人随机 AI 挑战（docs/v6_contract.md 第 5–6 节）
# 接线集中在 start_pve / _show_pve_preview / _start_pve_battle / _make_pve_session，便于与单人界面方的最终接口对齐。

# 单人中心的随机挑战接线：契约信号 start_pve(difficulty) → start_pve；单人中心若提供 battle_ready(begin_result)
#（自己完成 begin_pve + 对手预览）则直接开战。两种都接上，单人中心按 battle_ready 是否有连接决定走哪条，不会重复预览。
func _wire_hub_pve(hub: Control) -> void:
	hub.connect("start_pve", start_pve)
	if hub.has_signal(SOLO_HUB_READY_SIGNAL):
		hub.connect(SOLO_HUB_READY_SIGNAL, _on_pve_ready)


# 单人中心 / 预览页确认开战：信号可带 begin_result（缺省时用本次 start_pve 得到的结果）
func _on_pve_ready(begin_result: Variant = null) -> void:
	var res: Dictionary = begin_result if begin_result is Dictionary and not (begin_result as Dictionary).is_empty() else _pve_begin
	_pve_begin = {}
	if not AppSettings.to_bool(res.get("ok", false)):
		_pve_begin_failed("save_failed")
		return
	_start_pve_battle(res)


# 单人中心的难度按钮：progress.begin_pve(difficulty)（已有同难度进行中的一场时原样恢复）→ 对手预览页。
# begin_pve 失败（other_tab_active / bad_difficulty / no_encounter / save_failed）时不开战，留在单人中心并交给它显示原因。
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


# 开战前失败：回到 / 留在单人中心；单人中心若提供 show_pve_error(code) 则由它显示原因（文案在 progress.json）
func _pve_begin_failed(code: String) -> void:
	if screen == null or str(screen.name) != "SoloHubScreen":
		show_solo_hub()
	if screen != null and screen.has_method("show_pve_error"):
		screen.call("show_pve_error", code)


# 对手预览页（pve_preview_screen.gd）：setup 按参数名传 progress / begin_result（icons 传 null 由预览页自建）；
# 信号 fight_requested(begin_result)（或 start_requested）→ 开战，back_requested → 单人中心（不放弃，active_run 保留）。
# 预览页脚本缺失 / 不合约定时直接开战（并行开发期间的安全回退）。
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


# 开战：pve_session_factory（若注入）或 SoloSession.setup_pve(progress, begin_result)；结束回单人中心。
# 会话构造失败时回到单人中心（不改用练习，避免把计入进度的一场悄悄换成不计进度的练习）。
func _start_pve_battle(begin_result: Dictionary) -> void:
	_end_session()
	var pve_session = pve_session_factory.call(begin_result) if pve_session_factory.is_valid() else _make_pve_session(begin_result)
	if pve_session == null:
		_pve_begin_failed("session_unavailable")
		return
	pve_session.ended.connect(show_solo_hub)
	session = pve_session
	# 约定：工厂返回尚未开局的会话，由这里 start()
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
	# setup_pve 可返回 bool 或 {ok}；明确失败时不开战
	if (typeof(ok) == TYPE_BOOL and not bool(ok)) or (ok is Dictionary and not AppSettings.to_bool((ok as Dictionary).get("ok", true))):
		return null
	return solo


# 按路径实例化一个 Control 屏幕（脚本缺失 / 不可实例化 / 不是 Control 时返回 null）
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


# 按脚本方法的参数名传参：参数名含 by_name 的某个键（如 "progress"、"begin"）时传对应值，其余传 null
#（预览页 setup(p_progress, p_icons, p_begin) 的 icons 为 null 时自建）。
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


# 菜单"回到房间"：用本机未过期的恢复票据换取原席位（票据已过期则回菜单）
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
	# 服务器（同一部署的 server_config.protocol_version）低于 v5 时合作入口禁用并说明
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


# 合作难度选择（简单 / 普通 / 困难）；notice_key 为顶部提示（可空）。服务器协议 < 5 时回到模式选择（入口禁用并说明）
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


# 合作建房：难度 + 在线编队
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
	# 合作：资格 / 结算 / 凭据暂存走进度服务；加入时带本机队伍（不知道房间模式，队伍合法时总是带上）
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
		battle.hud_factory = func(): return preload("res://scripts/ui/pad_battle_hud.gd").new()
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


# 远程会话开了新的一局（新镜像）但 phase 已是 battle（如断线错过了准备 / 倒计时的广播）：
# phase_changed 不会再触发，这里补切回战斗屏；已在战斗屏时由战斗屏自己重新装配
func _on_remote_sim_changed(remote) -> void:
	if remote != session or str(remote.phase) != "battle":
		return
	if screen == null or screen.get_script() != BattleScreen:
		# 延迟到本次信号分发之后再建战斗屏（战斗屏会自己连接 sim_changed）
		_show_battle_if_still_needed.call_deferred(remote)


func _show_battle_if_still_needed(remote) -> void:
	if remote == session and str(remote.phase) == "battle" and (screen == null or screen.get_script() != BattleScreen):
		_show_battle()


# 旧屏幕可能正处于自身的输入回调中（如 HUD 的 LEAVE），只隐藏、停止处理并延迟释放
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
	# 设置覆盖层始终在最上层
	if settings_panel != null and is_instance_valid(settings_panel):
		move_child(settings_panel, get_child_count() - 1)


func _sync_web_update_menu() -> void:
	if OS.has_feature("web"):
		var on_menu: bool = screen != null and screen.get_script() == MenuScreen
		JavaScriptBridge.eval("window.__creatureArenaUpdates?.setMenu(%s, %s)" % [
			JSON.stringify(on_menu), JSON.stringify(Loc.get_locale()),
		], true)


# ---------------------------------------------------------------- 设置

# 打开设置覆盖层（已打开则不重复）；in_battle 时显示"对战不会暂停"提示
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


# send_leave：主动离开房间；否则只关闭连接（dispose）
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
	if developer_mode:
		return
	var svc = progress
	if svc == null:
		if not _progress_script_has(RemoteSession.CoopClaims.PENDING_METHODS):
			return
		svc = _get_progress()
	if svc == null or not RemoteSession.CoopClaims.supports_claims(svc):
		return
	# 之前只读时没能落盘的凭据先补写（房间会话可能早已结束），再按存档里的凭据补领
	RemoteSession.CoopClaims.flush_unsaved(svc)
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
