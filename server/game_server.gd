extends RefCounted

# Assembles the server: config, log, rooms, HTTP (API and static files) and WebSocket. Independent of the scene tree;
# server_main.gd or a test calls poll() every frame. The clock (a Callable returning monotonic seconds) and the sim factory
# can be injected.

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
var wall_clock: Callable = Callable()  # Unix seconds, for the drain signature window and for finished_at_utc and expiry of co-op results; injectable
var catalog = null  # co-op challenge content (server/coop_catalog.gd)
var results = null  # claimable co-op results (server/coop_results.gd)
var cloud_saves = null
var config_hash: String = ""  # battle content fingerprint, probed from the real core at startup; "" with a stub
var _last_now: float = -1.0


# options: {sim_factory: Callable, clock: Callable, wall_clock: Callable, bind: String, log_sink: Callable,
# log_echo: bool, modes: Array (modes offered with an injected stub; default 1v1 + 2v2 + coop_pve)}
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


# Returns OK or an error code; on failure the reason is logged and any opened port is released.
func start() -> Error:
	if not sim_factory.is_valid():
		var err := _load_real_sim_factory()
		if err != OK:
			return err
	# If the co-op material or PveRules is unusable, only coop_pve is disabled (creating such a room gives mode_unavailable).
	# Claimable results are loaded at startup, so they survive a restart.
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


# Production: creates one real BattleSim at startup to check its interface and refuses to start if something is missing.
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
	# 2v2 needs the core's match parameter. Without it the server still starts but refuses 2v2 rooms (mode_unavailable).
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
	# Send this frame's snapshots and events now instead of on the next frame.
	ws.flush(now)


func stop() -> void:
	if not running:
		return
	running = false
	var now: float = clock.call()
	manager.close_all(now)
	router.drain_auth.shutdown()
	# Give close frames a chance to go out.
	ws.poll(now)
	http.stop()
	ws.stop()
	log.info("server_stopped", "", {})
