extends SceneTree

# 权威服务端入口（headless）：
#   godot --headless --path . -s res://server/server_main.gd -- [--http-port=8080] [--ws-port=8081]
#     [--web-root=build/web] [--public-ws-url=wss://example/ws] [--config=res://data/server_config.json]
# 命令行参数覆盖配置文件；每帧轮询 HTTP / WS 并推进各房间。

const ServerConfig := preload("res://server/server_config.gd")
const GameServer := preload("res://server/game_server.gd")
const ServerLog := preload("res://server/server_log.gd")

# 主循环帧率上限：足够低延迟（sim 30 Hz），又不空转占满 CPU
const MAX_FPS := 120

var _server = null


func _initialize() -> void:
	var boot_log := ServerLog.new()
	var parsed := ServerConfig.parse_args(OS.get_cmdline_user_args())
	var errors: Array = parsed["errors"]
	if not errors.is_empty():
		boot_log.error("bad_arguments", "", {"errors": errors})
		quit(2)
		return
	var base := ServerConfig.load_file(str(parsed["config_path"]))
	if base.has("error"):
		boot_log.error("config_error", "", {"reason": base["error"]})
		quit(2)
		return
	var overrides: Dictionary = parsed["overrides"]
	var cfg := ServerConfig.merged(base, overrides)
	Engine.max_fps = MAX_FPS
	_server = GameServer.new(cfg, {"bind": str(parsed["bind"])})
	if _server.start() != OK:
		quit(1)
		return


func _process(_delta: float) -> bool:
	if _server != null:
		_server.poll()
	return false


func _finalize() -> void:
	if _server != null:
		_server.stop()
		_server = null
