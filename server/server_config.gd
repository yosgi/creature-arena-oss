extends RefCounted

# Server configuration: data/server_config.json, overridden by command line arguments:
# --http-port --ws-port --web-root --public-ws-url --config, any existing key as --<key-with-dashes>=value, and
# --bind=<address> for the listening address (default * = all interfaces; use 127.0.0.1 behind a proxy on the same host).

const DEFAULT_PATH := "res://data/server_config.json"

# Fallbacks for a missing file or key; same values as data/server_config.json.
const DEFAULTS := {
	"protocol_version": 6,
	"http_port": 8080,
	"ws_port": 8081,
	"web_root": "build/web",
	"public_ws_url": "",
	"snapshot_hz": 15,
	"countdown_seconds": 3.0,
	"coop_intro_seconds": 2.5,
	"room_idle_timeout": 600.0,
	"reconnect_grace": 30.0,
	"max_pauses_per_seat": 3,
	"max_messages_per_second": 20,
	"max_rooms_per_ip_per_minute": 10,
	"max_rooms": 30,
	"max_live_rooms_per_ip": 3,
	"seat_connect_timeout": 60.0,
	"max_ws_connections": 512,
	"max_pending_ws": 64,
	"max_ws_per_ip": 8,
	"ws_hello_timeout": 3.0,
	"ws_auth_timeout": 10.0,
	"ws_preauth_max_frames": 4,
	"ws_idle_timeout": 30.0,
	"trusted_client_ip_header": "",
	"trusted_proxies": "",
	"resume_ticket_ttl": 900.0,
	"room_weight_2v2": 3,
	"pvp_2v2_enabled": false,
	"drain_result_linger": 30.0,
	"drain_max_seconds": 2700.0,
	"deploy_signers_path": "tools/ci/deploy_signers",
	"ssh_keygen_path": "ssh-keygen",
	"max_admin_requests_per_ip_per_minute": 10,
	"coop_results_path": "user://coop_results.json",
	"coop_result_ttl": 604800.0,
	"coop_result_max_records": 2000,
	"max_coop_claims_per_ip_per_minute": 30,
	"pve_encounters_path": "res://data/pve_encounters.json",
}


# Reads the file and merges it with the defaults; {"error": text} on failure.
static func load_file(path: String) -> Dictionary:
	var cfg: Dictionary = DEFAULTS.duplicate(true)
	if not FileAccess.file_exists(path):
		return {"error": "config file not found: %s" % path}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"error": "invalid JSON in %s" % path}
	var data: Dictionary = json.data
	for k in data:
		var key := str(k)
		if DEFAULTS.has(key):
			cfg[key] = coerce(data[k], DEFAULTS[key])
	return cfg


# Converts a JSON or command line value to the type of its default (JSON integers arrive as floats).
static func coerce(value: Variant, template: Variant) -> Variant:
	match typeof(template):
		TYPE_INT:
			return int(float(str(value))) if typeof(value) == TYPE_STRING else int(value)
		TYPE_FLOAT:
			return float(str(value)) if typeof(value) == TYPE_STRING else float(value)
		TYPE_BOOL:
			return str(value).to_lower() in ["true", "1", "yes"] if value is String else bool(value)
		_:
			return str(value)


# Parses the user arguments after `--`. Returns {config_path, overrides, bind, errors}.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out := {"config_path": DEFAULT_PATH, "overrides": {}, "bind": "*", "errors": []}
	var overrides: Dictionary = out["overrides"]
	var errors: Array = out["errors"]
	for raw in args:
		var arg := String(raw)
		if not arg.begins_with("--") or not arg.contains("="):
			errors.append("unrecognized argument: %s" % arg)
			continue
		var eq := arg.find("=")
		var name := arg.substr(2, eq - 2)
		var value := arg.substr(eq + 1)
		if name == "config":
			out["config_path"] = value
		elif name == "bind":
			out["bind"] = value
		else:
			var key := name.replace("-", "_")
			if not DEFAULTS.has(key) or key == "protocol_version":
				errors.append("unknown option: --%s" % name)
				continue
			if typeof(DEFAULTS[key]) == TYPE_BOOL and not value.to_lower() in ["true", "false", "1", "0", "yes", "no"]:
				errors.append("option --%s expects a boolean" % name)
				continue
			if typeof(DEFAULTS[key]) in [TYPE_INT, TYPE_FLOAT] and not value.is_valid_float():
				errors.append("option --%s expects a number" % name)
				continue
			overrides[key] = coerce(value, DEFAULTS[key])
	return out


# File config + overrides, which already have the right types.
static func merged(base: Dictionary, overrides: Dictionary) -> Dictionary:
	var cfg: Dictionary = base.duplicate(true)
	for k in overrides:
		var key := str(k)
		if DEFAULTS.has(key):
			cfg[key] = coerce(overrides[k], DEFAULTS[key])
	return cfg
