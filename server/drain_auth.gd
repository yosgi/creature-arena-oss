extends RefCounted

# POST /api/admin/drain 的请求校验（契约 4 节）：
#   {action: "drain" | "undrain", ts: Unix 秒, nonce: 32 hex, signature: SSH 签名（armored）}
# 签名消息 = "creature-arena-drain\n" + action + "\n" + ts + "\n" + nonce + "\n"，命名空间 creature-arena-drain。
# 验签：消息与签名写入临时文件，以子进程执行
#   ssh-keygen -Y verify -f <deploy_signers> -I creature-arena-ci -n creature-arena-drain -s <sig> < <msg>
# 返回 0 才接受。|now − ts| ≤ 300；nonce 10 分钟内不可重用（验签中的 nonce 也占位，验签通过后登记）；每 IP 限频。
# signers 文件不存在、验签失败、ts 越界、nonce 重放一律 401 unauthorized，不向客户端泄露具体原因（原因只进服务端日志）。
#
# 验签是异步的：submit() 只做格式 / ts / nonce 检查并入队，poll()（每帧）最多同时运行 MAX_ACTIVE 个 ssh-keygen 子进程，
# 不阻塞主循环。没有全局配额（未鉴权请求不能耗尽合法 CI 的额度）：
# 排队数达到 MAX_QUEUED 时只对**新来的**请求回 429，已在排队的不受影响；客户端（drain_server.sh）对 429 退避重试。
# 子进程经 OS.create_process 原样 argv 启动（不用 OS.execute：它会把参数拼给 shell，$ / ` 会被展开），
# 任何客户端内容都只写进临时文件，不进命令行；子进程输出在脚本内丢弃，不污染服务端单行 JSON 日志。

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
# 子进程脚本：位置参数 $0..$5 = keygen、signers、principal、namespace、签名文件、消息文件（消息经 stdin）
const VERIFY_SCRIPT := "exec \"$0\" -Y verify -f \"$1\" -I \"$2\" -n \"$3\" -s \"$4\" < \"$5\" > /dev/null 2>&1"
const MAX_ACTIVE := 2              # 同时运行的验签子进程数
const MAX_QUEUED := 16             # 等待 + 运行中的验签总数上限，满了新请求回 429
const VERIFY_TIMEOUT := 2.0        # 单个子进程最长运行秒数，超时杀掉判失败
const QUEUE_TIMEOUT := 8.0         # 排队等待上限（秒），超过回 429（HTTP 读取超时为 10 秒）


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
var signers_path: String = ""      # 绝对路径
var keygen: String = "ssh-keygen"
var per_ip_limit: int = 10
var wall_clock: Callable           # 返回 Unix 秒（float）
var on_accepted: Callable = Callable()   # func(action: String, now: float)：验签通过时调用（与客户端是否还在线无关）
var _nonces: Dictionary = {}       # nonce -> 过期的 Unix 秒
var _inflight: Dictionary = {}     # 正在排队 / 验签的 nonce
var _hist: Dictionary = {}         # ip -> Array[float]（单调时钟）
var _queue: Array = []             # 等待中的 Job
var _active: Array = []            # 运行中的 Job
var _reaping: Array = []           # 已 kill、待回收的 pid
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


# res:// / user:// 转绝对路径；相对路径相对项目目录（生产即发布目录，签名公钥随提交部署）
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


# 受理一次请求。立即可判定的返回 {status: 400 | 401 | 429}；否则返回 {job: Job}，由 poll() 完成后 job.done = true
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


# 每帧调用：启动排队的验签、检查运行中的子进程、处理超时与回收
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


# 写临时文件并启动 ssh-keygen 子进程；返回 "" 表示已启动，否则为失败原因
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
		_nonces.clear()   # 不可达（限频远低于此）；兜底防内存增长，ts 窗口仍限制重放
	_nonces[job.nonce] = float(wall_clock.call()) + NONCE_TTL
	job.status = 200
	log.warn("admin_drain_accepted", "", {"ip": job.ip, "action": job.action})
	if on_accepted.is_valid():
		on_accepted.call(job.action, now)


# 关闭时杀掉仍在运行的子进程并清理临时文件
func shutdown() -> void:
	for j in _active:
		var job: Job = j
		OS.kill(job.pid)
		_cleanup([job.msg_path, job.sig_path])
	_active.clear()
	_queue.clear()
	_inflight.clear()
	on_accepted = Callable()   # 断开 router ↔ drain_auth 的引用环，避免退出时泄漏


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


# 以原样 argv 启动子进程并等待退出（阻塞，最多 timeout_ms，超时杀掉）；返回退出码，失败 / 超时返回 -1。
# 只给测试 / 工具用；服务端验签走 submit / poll 的异步路径。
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


# armored SSH 签名：BEGIN / END 行之间只有 base64 字符与换行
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
