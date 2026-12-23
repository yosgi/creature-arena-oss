extends RefCounted

# Authenticates POST /api/admin/drain:
# {action: "drain" | "undrain", ts: Unix seconds, nonce: 32 hex, signature: armored SSH signature}
# The signed message is "creature-arena-drain\n" + action + "\n" + ts + "\n" + nonce + "\n" in the namespace
# creature-arena-drain. Message and signature go to temporary files and are checked by a child process that must exit 0:
# ssh-keygen -Y verify -f <deploy_signers> -I creature-arena-ci -n creature-arena-drain -s <sig> < <msg>
# Requires |now - ts| <= 300 and a nonce not used in the last 10 minutes (also reserved while being verified), with a rate limit
# per IP. A missing signers file, bad signature, ts out of range or replayed nonce all return 401 unauthorized; the actual
# reason only goes to the server log.
# Verification is asynchronous: submit() checks format, ts and nonce and queues the job; poll() runs at most MAX_ACTIVE child
# processes and never blocks the main loop. There is no global quota that unauthenticated requests could use up: at MAX_QUEUED
# only new requests get 429, and drain_server.sh retries with backoff.
# Child processes are started with OS.create_process and a literal argv. OS.execute would pass arguments through a shell and
# expand $ and `. Client content only goes to temporary files, never to a command line, and the child's output is discarded
# so that it cannot break the server's one-line JSON logs.

const NAMESPACE := "creature-arena-drain"
const PRINCIPAL := "creature-arena-ci"
const ACTIONS: Array[String] = ["drain", "undrain"]
const TS_WINDOW := 300.0
const NONCE_TTL := 600.0
const RATE_WINDOW := 60.0
const MAX_SIGNATURE_LEN := 4096
const MAX_NONCES := 4096
const SIG_BEGIN := "-----BEGIN SSH SIGNATURE-----"
const SIG_END := "-----END SSH SIGNATURE-----"
# Positional parameters $0..$5: keygen, signers, principal, namespace, signature file, message file (read from stdin).
const VERIFY_SCRIPT := "exec \"$0\" -Y verify -f \"$1\" -I \"$2\" -n \"$3\" -s \"$4\" < \"$5\" > /dev/null 2>&1"
const MAX_ACTIVE := 2  # child processes running at the same time
const MAX_QUEUED := 16  # limit on waiting + running verifications; above it new requests get 429
const VERIFY_TIMEOUT := 2.0  # seconds before a child process is killed and counts as failed
const QUEUE_TIMEOUT := 8.0  # longest wait in the queue in seconds before 429; the HTTP read timeout is 10 seconds


class Job:
	extends RefCounted
	var action: String = ""
	var nonce: String = ""
	var ip: String = ""
	var message: String = ""
	var signature: String = ""
	var submitted: float = 0.0
	var started: float = -1.0
	var pid: int = 0
	var msg_path: String = ""
	var sig_path: String = ""
	var done: bool = false
	var status: int = 0            # 200 | 401 | 429


var log = null
var signers_path: String = ""  # absolute path
var keygen: String = "ssh-keygen"
var per_ip_limit: int = 10
var wall_clock: Callable  # returns Unix seconds (float)
var on_accepted: Callable = Callable()  # func(action: String, now: float), called once verified even if the client has gone
var _nonces: Dictionary = {}  # nonce -> Unix seconds at which it expires
var _inflight: Dictionary = {}  # nonces being queued or verified
var _hist: Dictionary = {}  # ip -> Array[float] (monotonic clock)
var _queue: Array = []  # waiting jobs
var _active: Array = []  # running jobs
var _reaping: Array = []  # killed pids still to be reaped
var _tmp_dir: String = ""


func _init(config: Dictionary, p_log, p_wall_clock: Callable = Callable()) -> void:
	log = p_log
	signers_path = resolve_path(str(config.get("deploy_signers_path", "tools/ci/deploy_signers")))
	keygen = str(config.get("ssh_keygen_path", "ssh-keygen"))
	per_ip_limit = maxi(1, int(config.get("max_admin_requests_per_ip_per_minute", 10)))
	wall_clock = p_wall_clock if p_wall_clock.is_valid() else Callable(self, "_system_time")
	_tmp_dir = OS.get_user_data_dir().path_join("drain_verify")


func _system_time() -> float:
	return Time.get_unix_time_from_system()


# res:// and user:// -> absolute path. Relative paths start at the project directory, which in production is the release
# directory, so the signers file ships with the deployed commit.
static func resolve_path(raw: String) -> String:
	if raw.is_empty():
		return ""
	if raw.begins_with("res://") or raw.begins_with("user://"):
		return ProjectSettings.globalize_path(raw)
	if raw.is_absolute_path():
		return raw.simplify_path()
	return ProjectSettings.globalize_path("res://").path_join(raw).simplify_path()


func pending_count() -> int:
	return _queue.size() + _active.size()


# Accepts a request. Returns {status: 400 | 401 | 429} if it can be decided now, else {job: Job}; poll() sets job.done.
func submit(body: Dictionary, ip: String, now: float) -> Dictionary:
	if not _rate_ok(ip, now):
		log.warn("admin_drain_rate_limited", "", {"ip": ip, "scope": "ip"})
		return {"status": 429}
	var action: Variant = body.get("action", null)
	var ts: Variant = body.get("ts", null)
	var nonce: Variant = body.get("nonce", null)
	var sig: Variant = body.get("signature", null)
	if not (action is String and ACTIONS.has(str(action))):
		return _reject(400, ip, "bad_action")
	if not ((ts is int or ts is float) and is_finite(float(ts)) and float(ts) == floorf(float(ts)) and float(ts) > 0.0 and float(ts) < 1.0e11):
		return _reject(400, ip, "bad_ts")
	if not (nonce is String and _is_lower_hex(str(nonce), 32)):
		return _reject(400, ip, "bad_nonce")
	if not (sig is String and _signature_shape_ok(str(sig))):
		return _reject(400, ip, "bad_signature_format")
	var ts_i := int(float(ts))
	var wall: float = wall_clock.call()
	_prune_nonces(wall)
	if absf(wall - float(ts_i)) > TS_WINDOW:
		return _reject(401, ip, "stale_ts")
	if _nonces.has(str(nonce)) or _inflight.has(str(nonce)):
		return _reject(401, ip, "nonce_replayed")
	if pending_count() >= MAX_QUEUED:
		log.warn("admin_drain_rate_limited", "", {"ip": ip, "scope": "queue_full"})
		return {"status": 429}
	var job := Job.new()
	job.action = str(action)
	job.nonce = str(nonce)
	job.ip = ip
	job.message = "%s\n%s\n%d\n%s\n" % [NAMESPACE, str(action), ts_i, str(nonce)]
	job.signature = str(sig)
	job.submitted = now
	_inflight[job.nonce] = true
	_queue.append(job)
	poll(now)
	return {"job": job}


# Call every frame: starts queued jobs, checks running processes, and handles timeouts and reaping.
func poll(now: float) -> void:
	for pid in _reaping.duplicate():
		if not OS.is_process_running(int(pid)):
			_reaping.erase(pid)
	for j in _active.duplicate():
		var job: Job = j
		if not OS.is_process_running(job.pid):
			var code := OS.get_process_exit_code(job.pid)
			_finish(job, "" if code == 0 else "verify_failed", now)
		elif now - job.started > VERIFY_TIMEOUT:
			OS.kill(job.pid)
			_reaping.append(job.pid)
			_finish(job, "verify_timeout", now)
	for j in _queue.duplicate():
		var job: Job = j
		if now - job.submitted > QUEUE_TIMEOUT:
			_queue.erase(job)
			_inflight.erase(job.nonce)
			job.status = 429
			job.done = true
			log.warn("admin_drain_rate_limited", "", {"ip": job.ip, "scope": "queue_timeout"})
	while not _queue.is_empty() and _active.size() < MAX_ACTIVE:
		var job: Job = _queue.pop_front()
		var why := _start(job, now)
		if why != "":
			_finish(job, why, now)


# Writes the temporary files and starts ssh-keygen. Returns "" if started, else the reason.
func _start(job: Job, now: float) -> String:
	if signers_path.is_empty() or not FileAccess.file_exists(signers_path):
		return "signers_missing"
	if DirAccess.make_dir_recursive_absolute(_tmp_dir) != OK:
		return "tmp_unavailable"
	var stem := _tmp_dir.path_join("v_" + _random_hex(8))
	job.msg_path = stem + ".msg"
	job.sig_path = stem + ".sig"
	if not _write(job.msg_path, job.message) or not _write(job.sig_path, job.signature):
		return "tmp_unavailable"
	job.pid = OS.create_process("/bin/sh", ["-c", VERIFY_SCRIPT, keygen, signers_path, PRINCIPAL, NAMESPACE, job.sig_path, job.msg_path])
	if job.pid <= 0:
		return "keygen_unavailable"
	job.started = now
	_active.append(job)
	return ""


func _finish(job: Job, why: String, now: float) -> void:
	_active.erase(job)
	_cleanup([job.msg_path, job.sig_path])
	_inflight.erase(job.nonce)
	job.done = true
	if why != "":
		job.status = 401
		log.warn("admin_drain_rejected", "", {"ip": job.ip, "reason": why})
		return
	if _nonces.size() >= MAX_NONCES:
		_nonces.clear()  # far beyond what the rate limit allows; bounds memory, while the ts window still limits replays
	_nonces[job.nonce] = float(wall_clock.call()) + NONCE_TTL
	job.status = 200
	log.warn("admin_drain_accepted", "", {"ip": job.ip, "action": job.action})
	if on_accepted.is_valid():
		on_accepted.call(job.action, now)


# On shutdown: kills running processes and removes temporary files.
func shutdown() -> void:
	for j in _active:
		var job: Job = j
		OS.kill(job.pid)
		_cleanup([job.msg_path, job.sig_path])
	_active.clear()
	_queue.clear()
	_inflight.clear()
	on_accepted = Callable()  # break the reference cycle router <-> drain_auth, which would leak at exit


func _reject(status: int, ip: String, why: String) -> Dictionary:
	log.warn("admin_drain_rejected", "", {"ip": ip, "reason": why})
	return {"status": status}


static func _write(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


static func _cleanup(paths: Array) -> void:
	for p in paths:
		if not str(p).is_empty() and FileAccess.file_exists(str(p)):
			DirAccess.remove_absolute(str(p))


static func _random_hex(n: int) -> String:
	return Crypto.new().generate_random_bytes(n).hex_encode()


# Runs a process with a literal argv and blocks for at most timeout_ms. Returns its exit code, or -1 on failure or timeout.
# Only for tests and tools; the server uses submit / poll.
static func run_argv(path: String, args: PackedStringArray, timeout_ms: int) -> int:
	var pid := OS.create_process(path, args)
	if pid <= 0:
		return -1
	var t0 := Time.get_ticks_msec()
	while OS.is_process_running(pid):
		if Time.get_ticks_msec() - t0 > timeout_ms:
			OS.kill(pid)
			var k0 := Time.get_ticks_msec()
			while OS.is_process_running(pid) and Time.get_ticks_msec() - k0 < 200:
				OS.delay_usec(500)
			return -1
		OS.delay_usec(500)
	return OS.get_process_exit_code(pid)


func _rate_ok(ip: String, now: float) -> bool:
	for key in _hist.keys():
		var l: Array = _hist[key]
		while not l.is_empty() and now - float(l[0]) >= RATE_WINDOW:
			l.pop_front()
		if l.is_empty():
			_hist.erase(key)
	var list: Array = _hist.get(ip, [])
	if list.size() >= per_ip_limit:
		return false
	list.append(now)
	_hist[ip] = list
	return true


func _prune_nonces(wall: float) -> void:
	for n in _nonces.keys():
		if float(_nonces[n]) < wall:
			_nonces.erase(n)


static func _is_lower_hex(text: String, n: int) -> bool:
	if text.length() != n:
		return false
	for i in n:
		var c := text.unicode_at(i)
		if not ((c >= 48 and c <= 57) or (c >= 97 and c <= 102)):
			return false
	return true


# Armored SSH signature: only base64 characters and newlines between the BEGIN and END lines.
static func _signature_shape_ok(sig: String) -> bool:
	if sig.length() < 64 or sig.length() > MAX_SIGNATURE_LEN:
		return false
	var t := sig.strip_edges()
	if not t.begins_with(SIG_BEGIN) or not t.ends_with(SIG_END):
		return false
	var inner := t.substr(SIG_BEGIN.length(), t.length() - SIG_BEGIN.length() - SIG_END.length())
	for i in inner.length():
		var c := inner.unicode_at(i)
		var ok := (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c in [43, 47, 61, 10, 13]
		if not ok:
			return false
	return true
