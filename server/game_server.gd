extends RefCounted

# 服务端总装：配置、日志、房间管理、HTTP（API + 静态）、WebSocket。
# 不依赖场景树：由 server_main.gd（生产）或测试脚本每帧调用 poll()。
# 时钟可注入（clock: 返回单调秒数的 Callable），sim 工厂可注入（测试用桩）。

const ServerLog := preload("res://server/server_log.gd")
const RoomManager := preload("res://server/room_manager.gd")
const HttpServer := preload("res://server/http_server.gd")
const HttpRouter := preload("res://server/http_router.gd")
const WsServer := preload("res://server/ws_server.gd")
const ClientIp := preload("res://server/client_ip.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const CoopResults := preload("res://server/coop_results.gd")
const CloudSaves := preload("res://server/cloud_saves.gd")

const SIM_FACTORY_PATH := "res://server/battle_sim_factory.gd"

var config: Dictionary = {}
var bind_address: String = "*"
var log = null
var clock: Callable
var sim_factory: Callable
var manager = null
var router = null
var http = null
var ws = null
var running: bool = false
var modes: Array[String] = ["1v1", "2v2", "coop_pve"]
var wall_clock: Callable = Callable()   # Unix 秒；排空签名的 ts 窗口、coop_result 的 finished_at_utc 与保留期（测试可注入）
var catalog = null                       # 合作随机挑战内容目录（server/coop_catalog.gd）
var results = null                       # 合作随机挑战结算凭据存储（server/coop_results.gd）
var cloud_saves = null
var config_hash: String = ""             # 战斗内容指纹（真实核心启动探测时得到；注入桩时为 ""）
var _last_now: float = -1.0


# options: {sim_factory: Callable, clock: Callable, wall_clock: Callable, bind: String, log_sink: Callable,
#           log_echo: bool, modes: Array（注入桩时支持的模式，默认 1v1 + 2v2 + coop_pve）}
func _init(p_config: Dictionary, options: Dictionary = {}) -> void:
	config = p_config
	bind_address = str(options.get("bind", "*"))
	log = ServerLog.new()
	log.echo = bool(options.get("log_echo", true))
	var sink: Variant = options.get("log_sink", null)
	if sink is Callable:
		log.sink = sink
	var c: Variant = options.get("clock", null)
	clock = c if c is Callable else Callable(self, "_default_clock")
	var wc: Variant = options.get("wall_clock", null)
	if wc is Callable:
		wall_clock = wc
	var f: Variant = options.get("sim_factory", null)
	if f is Callable:
		sim_factory = f
	var m: Variant = options.get("modes", null)
	if m is Array:
		modes = []
		for x in m:
			modes.append(str(x))


func _default_clock() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


# 返回 OK 或错误码；失败时已记录日志并释放已打开的端口
func start() -> Error:
	if not sim_factory.is_valid():
		var err := _load_real_sim_factory()
		if err != OK:
			return err
	# 合作随机挑战：对手素材（pve_encounters_path）或 PveRules 不可用时只停用 coop_pve（fail closed，
	# 建房回 mode_unavailable），1v1 / 2v2 照常；结算凭据存储在启动时加载（服务重启后仍可取回）
	catalog = CoopCatalog.new()
	var enc_path := str(config.get("pve_encounters_path", CoopCatalog.DEFAULT_ENCOUNTERS_PATH))
	if catalog.load_from(enc_path):
		log.info("coop_pve_ready", "", {"path": enc_path, "content_version": catalog.content_version, "templates": catalog.coop_templates})
	elif modes.has("coop_pve"):
		log.warn("coop_pve_unavailable", "", {"path": enc_path, "reason": catalog.error, "issues": catalog.issues.size(), "first_issues": catalog.issues.slice(0, 5)})
		var kept: Array[String] = []
		for m in modes:
			if m != "coop_pve":
				kept.append(m)
		modes = kept
	results = CoopResults.new(str(config.get("coop_results_path", "user://coop_results.json")),
		float(config.get("coop_result_ttl", 604800.0)), int(config.get("coop_result_max_records", 2000)),
		wall_clock, log)
	results.load_file()
	manager = RoomManager.new(config, log, sim_factory)
	manager.modes = modes
	manager.catalog = catalog
	manager.results_store = results
	router = HttpRouter.new(config, log, manager, clock, wall_clock)
	cloud_saves = CloudSaves.new(str(config.get("cloud_saves_path", "user://cloud_saves")))
	router.cloud_saves = cloud_saves
	router.config_hash = config_hash
	http = HttpServer.new()
	http.handler = router
	http.trusted_header = str(config.get("trusted_client_ip_header", ""))
	http.trusted_proxies = ClientIp.parse_list(str(config.get("trusted_proxies", "")))
	ws = WsServer.new(config, log, manager)
	var http_port := int(config.get("http_port", 8080))
	var ws_port := int(config.get("ws_port", 8081))
	var e1: Error = http.start(http_port, bind_address)
	if e1 != OK:
		log.error("listen_failed", "", {"port": http_port, "kind": "http", "code": e1})
		http.stop()
		return e1
	var e2: Error = ws.start(ws_port, bind_address)
	if e2 != OK:
		log.error("listen_failed", "", {"port": ws_port, "kind": "ws", "code": e2})
		http.stop()
		ws.stop()
		return e2
	running = true
	_last_now = clock.call()
	log.info("server_started", "", {
		"http_port": http_port, "ws_port": ws_port, "bind": bind_address,
		"web_root": router.web_root if router.web_root != "" else "(missing)",
		"protocol_version": int(config.get("protocol_version", 1)),
		"public_ws_url": str(config.get("public_ws_url", "")),
		"modes": modes,
		"config_hash": config_hash,
		"coop_results": results.count(),
		"coop_results_path": results.absolute_path(),
	})
	return OK


# 生产：使用真实 BattleSim；启动时实例化一次校验 v2 接口，缺失则拒绝启动（fail fast）
func _load_real_sim_factory() -> Error:
	var script: Variant = load(SIM_FACTORY_PATH)
	if script == null:
		log.error("battle_core_unavailable", "", {"reason": "cannot load battle core"})
		return ERR_CANT_OPEN
	var probe = script.create(1)
	var missing: Array[String] = script.missing_methods(probe)
	if not missing.is_empty():
		log.error("battle_core_unavailable", "", {"reason": "battle core lacks v2 interface", "missing": missing})
		return ERR_UNAVAILABLE
	var pcfg: Variant = probe.get("config")
	if pcfg is Object and (pcfg as Object).has_method("fingerprint"):
		config_hash = str(pcfg.fingerprint())
	# 2v2 需要核心实现契约 1 节的 match 参数；未实现时服务照常启动，只是拒绝创建 2v2 房间（mode_unavailable）
	if bool(script.supports_match()):
		modes = ["1v1", "2v2", "coop_pve"]
	else:
		modes = ["1v1"]
		log.warn("battle_core_2v2_unavailable", "", {"reason": "battle core lacks match/team API; 2v2 and coop_pve rooms disabled"})
	sim_factory = func(rng_seed: int, draw_seeds: Dictionary, match: Dictionary): return script.create(rng_seed, draw_seeds, match)
	return OK


func poll() -> void:
	if not running:
		return
	var now: float = clock.call()
	var delta := maxf(0.0, now - _last_now)
	_last_now = now
	router.drain_auth.poll(now)
	http.poll(now)
	ws.poll(now)
	manager.tick(delta, now)
	# 本帧房间推进产生的快照 / 事件立即写出（不等下一帧）
	ws.flush(now)


func stop() -> void:
	if not running:
		return
	running = false
	var now: float = clock.call()
	manager.close_all(now)
	router.drain_auth.shutdown()
	# 让关闭帧有机会发出
	ws.poll(now)
	http.stop()
	ws.stop()
	log.info("server_stopped", "", {})
