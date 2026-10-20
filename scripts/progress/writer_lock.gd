extends RefCounted

# 单人进度的"单写者"锁：同一浏览器配置（同源、同存储分区）只允许一个标签写单人存档。
# localStorage 没有原子比较写入，多标签各自检测冲突无法根除丢写，所以 Web 端用 Web Locks API：
#   启动时 navigator.locks.request(LOCK_NAME, {mode: "exclusive", ifAvailable: true}, cb)：
#   - 拿到锁：cb 返回一个永不 resolve 的 Promise，锁一直持有到标签关闭 / 刷新，状态 "writer"；
#   - 没拿到：状态 "waiting"，并排队一个普通 request，写者标签关闭后自动拿到锁 → 状态变为 "writer"。
#   Godot 侧每帧（或定时）调用 state() 轮询 window.__caSaveLockState，进度服务发现变为 writer 时重新加载存档再允许写。
# 状态：
#   "writer"      —— 本标签是唯一写者（桌面端恒为 writer）；
#   "waiting"     —— 另一个标签持有锁：本标签进度只读；
#   "pending"     —— 刚发起请求、回调尚未执行（极短）：按只读处理；
#   "unsupported" —— 浏览器没有 navigator.locks（旧浏览器或非安全上下文 http://）：进度服务改用下面的 LeaseLock（存储租约软锁），
#                    并保留写入冲突检测兜底。
# 浏览器兼容：Web Locks API 需要安全上下文（HTTPS 或 localhost）；Chrome / Edge 69+、Firefox 96+、Safari 15.4+（iOS 15.4+）。
# 锁随标签关闭、刷新、崩溃自动释放；同一浏览器的隐私窗口与普通窗口存储分区不同，互不影响（各自也有独立的 localStorage）。

const LOCK_NAME := "creature-arena-save-writer"
const WRITER := "writer"
const WAITING := "waiting"
const PENDING := "pending"
const UNSUPPORTED := "unsupported"


# 桌面端：单进程，恒为写者
class AlwaysWriter extends RefCounted:
	func start() -> void:
		pass

	func is_soft() -> bool:
		return false

	func state() -> String:
		return "writer"


# Web 端：JavaScriptBridge 实现（不依赖 web_bridge.gd）；非 Web 平台降级为写者
class WebLock extends RefCounted:
	var _started := false

	func is_soft() -> bool:
		return false

	func start() -> void:
		if _started or not OS.has_feature("web"):
			return
		_started = true
		var js := """(function(name){
			if (window.__caSaveLockStarted) { return; }
			window.__caSaveLockStarted = true;
			window.__caSaveLockState = 'pending';
			try {
				if (!(navigator.locks && typeof navigator.locks.request === 'function')) {
					window.__caSaveLockState = 'unsupported';
					return;
				}
				var hold = function () { window.__caSaveLockState = 'writer'; return new Promise(function () {}); };
				navigator.locks.request(name, {mode: 'exclusive', ifAvailable: true}, function (lock) {
					if (lock) { return hold(); }
					window.__caSaveLockState = 'waiting';
					navigator.locks.request(name, {mode: 'exclusive'}, function () { return hold(); })
						.catch(function () { window.__caSaveLockState = 'unsupported'; });
					return null;
				}).catch(function () { window.__caSaveLockState = 'unsupported'; });
			} catch (e) {
				window.__caSaveLockState = 'unsupported';
			}
		})(%s)""" % JSON.stringify(LOCK_NAME)
		JavaScriptBridge.eval(js, true)

	func state() -> String:
		if not OS.has_feature("web"):
			return "writer"
		if not _started:
			start()
		var v: Variant = JavaScriptBridge.eval("String(window.__caSaveLockState || 'pending')", true)
		var s: String = str(v) if v is String else "pending"
		return s if s in ["writer", "waiting", "pending", "unsupported"] else "unsupported"


# 浏览器不支持 Web Locks 时的退路：存储租约（软锁）。
# 租约键 LEASE_KEY = {"tab": 本标签随机 id, "until": 到期 Unix 秒}；持有者每次轮询时在剩余不足 RENEW_BELOW 秒时续期。
# 没有有效租约时写入自己的声明，至少 CONFIRM_DELAY_MSEC 毫秒后再读一次仍是自己才成为写者（降低两个标签同时抢到的概率）；
# 看到别的标签的有效租约 → waiting（只读）。标签关闭 / 进入后台停止续期后，最多 LEASE_SECONDS 秒由其他标签接手。
# 这是软保护（没有原子比较写入，极端时序下仍可能两个写者），因此进度服务在此模式下仍保留写入冲突检测，并提示玩家只开一个页面。
# 设备时间曾被调到未来时写下的租约（until − now > LEASE_SECONDS + SKEW_TOLERANCE_SEC）不能让其他标签在时间改回后长期只读（P-5）：
# - 自己的这种租约：按当前时间重写（不续着未来的 until）；
# - 别的标签的：不立刻判失效（时钟回拨几秒时，活着的写者下一次轮询就会按当前时间重写），而是按单调时钟观察，
#   同一份 (holder, until) 持续 LEASE_SECONDS 秒没被重写才视为失效、接手。
class LeaseLock extends RefCounted:
	const LEASE_KEY := "creature_arena.save.writer_lease"
	const LEASE_SECONDS := 8
	const RENEW_BELOW := 4
	const CONFIRM_DELAY_MSEC := 150
	# 有效租约的到期时间最多只能比现在晚 LEASE_SECONDS + 此容差（P-5）。超出时：自己的租约按当前时间重写；
	# 别的标签的租约按单调时钟观察 LEASE_SECONDS 秒仍未被重写才视为失效（时钟回拨几秒时不抢活着的写者，评审 R-1）
	const SKEW_TOLERANCE_SEC := 2

	var backend = null
	var tab_id := ""
	var clock: Callable          # () -> Unix 秒
	var ticks: Callable          # () -> 毫秒（单调）；测试可注入
	var _claimed_at := -1
	var _was_writer := false     # 本标签曾是写者：租约过期且无人接手时直接续上（如长时间对战期间未轮询）
	var _far_key := ""           # 最近看到的"until 远在未来"的他人租约 (holder|until)
	var _far_since_ms := -1      # 首次看到它的单调时刻

	func _init(p_backend, p_tab_id: String, p_clock: Callable = Callable(), p_ticks: Callable = Callable()) -> void:
		backend = p_backend
		tab_id = p_tab_id
		clock = p_clock
		ticks = p_ticks

	func start() -> void:
		pass

	func is_soft() -> bool:
		return true

	func _now() -> int:
		return int(clock.call()) if clock.is_valid() else int(Time.get_unix_time_from_system())

	func _ms() -> int:
		return int(ticks.call()) if ticks.is_valid() else Time.get_ticks_msec()

	func _write_claim() -> void:
		backend.write(LEASE_KEY, JSON.stringify({"tab": tab_id, "until": _now() + LEASE_SECONDS}))

	func state() -> String:
		if backend == null:
			return "writer"
		var res: Dictionary = backend.read(LEASE_KEY)
		if not bool(res.get("ok", false)):
			return "writer"   # 存储读不出：任何写入都会如实失败，无需再挡
		var holder := ""
		var until := 0
		var j := JSON.new()
		if j.parse(str(res.get("text", ""))) == OK and j.data is Dictionary:
			var d: Dictionary = j.data
			var t: Variant = d.get("tab", "")
			var u: Variant = d.get("until", 0)
			holder = str(t) if t is String else ""
			until = int(u) if (u is int or u is float) else 0
		var now := _now()
		var alive := holder != "" and until > now
		if alive and until - now > LEASE_SECONDS + SKEW_TOLERANCE_SEC:
			if holder == tab_id:
				alive = false
			else:
				var key := "%s|%d" % [holder, until]
				if key != _far_key:
					_far_key = key
					_far_since_ms = _ms()
				if _ms() - _far_since_ms >= LEASE_SECONDS * 1000:
					alive = false
		if alive and holder != tab_id:
			_claimed_at = -1
			_was_writer = false
			return "waiting"
		if alive and holder == tab_id:
			if _claimed_at >= 0 and _ms() - _claimed_at < CONFIRM_DELAY_MSEC:
				return "pending"
			_claimed_at = -1
			_was_writer = true
			if until - now < RENEW_BELOW:
				_write_claim()
			return "writer"
		_write_claim()
		if _was_writer and holder in ["", tab_id]:
			# 自己的租约过期、期间没有别的标签接手：直接续上，不需要再等确认
			return "writer"
		_claimed_at = _ms()
		return "pending"
