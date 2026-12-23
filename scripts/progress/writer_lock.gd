extends RefCounted

# Single-writer lock: only one tab per browser profile (same origin and storage partition) may write the save.
# localStorage has no atomic compare-and-swap, so conflict detection in each tab cannot fully prevent lost writes. The web
# build uses the Web Locks API: navigator.locks.request(LOCK_NAME, {mode: "exclusive", ifAvailable: true}, cb).
# - Granted: cb returns a promise that never resolves, so the lock is held until the tab closes or reloads.
# - Not granted: a normal request is queued and is granted automatically when the writing tab closes.
# Godot polls window.__caSaveLockState through state(). On becoming the writer, the progress service reloads the save before
# it allows writes.
# States:
# "writer"      - this tab is the only writer (always the case on desktop);
# "waiting"     - another tab holds the lock, progress is read-only;
# "pending"     - requested but the callback has not run yet; treated as read-only;
# "unsupported" - no navigator.locks (old browser or plain http://): the progress service uses LeaseLock below and keeps
# write conflict detection as a safety net.
# Web Locks need a secure context (HTTPS or localhost): Chrome / Edge 69+, Firefox 96+, Safari 15.4+.
# The lock is released when the tab closes, reloads or crashes. Private windows have their own storage and lock.

const LOCK_NAME := "creature-arena-save-writer"
const WRITER := "writer"
const WAITING := "waiting"
const PENDING := "pending"
const UNSUPPORTED := "unsupported"


# Desktop: a single process, always the writer.
class AlwaysWriter extends RefCounted:
	func start() -> void:
		pass

	func is_soft() -> bool:
		return false

	func state() -> String:
		return "writer"


# Web: uses JavaScriptBridge directly, not web_bridge.gd. Counts as the writer on other platforms.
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


# Fallback without Web Locks: a lease kept in storage.
# LEASE_KEY = {"tab": random id of this tab, "until": expiry in Unix seconds}. The holder renews it while polling once less
# than RENEW_BELOW seconds remain. Without a valid lease, a tab writes its claim and becomes the writer only if the claim
# is still there at least CONFIRM_DELAY_MSEC later, which makes a double claim unlikely. Another tab's valid lease means
# waiting. When the holder closes or is suspended, others take over after at most LEASE_SECONDS.
# A lease is valid if it expires in the future but no later than now + LEASE_SECONDS + SKEW_TOLERANCE_SEC.
# Two writers remain possible in rare timings, so the progress service keeps detecting conflicts in this mode and asks the
# player to keep only one page open.
class LeaseLock extends RefCounted:
	const LEASE_KEY := "creature_arena.save.writer_lease"
	const LEASE_SECONDS := 8
	const RENEW_BELOW := 4
	const CONFIRM_DELAY_MSEC := 150
	# Slack on top of LEASE_SECONDS for a valid expiry. Without the limit, a lease written by a tab with a fast clock, or a
	# tampered one, could lock out other tabs forever.
	const SKEW_TOLERANCE_SEC := 2

	var backend = null
	var tab_id := ""
	var clock: Callable  # () -> Unix seconds
	var ticks: Callable  # () -> monotonic milliseconds; tests can inject it
	var _claimed_at := -1
	var _was_writer := false  # this tab was the writer: renew at once if the lease expired and nobody took it (e.g. no polling during a long battle)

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
			return "writer"  # Storage cannot be read: every write will fail visibly anyway, so do not block.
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
		var alive := holder != "" and until > now and until - now <= LEASE_SECONDS + SKEW_TOLERANCE_SEC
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
			# Our own lease expired and nobody took it: renew without waiting for confirmation.
			return "writer"
		_claimed_at = _ms()
		return "pending"
