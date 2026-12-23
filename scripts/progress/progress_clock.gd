extends RefCounted

# Trusted time for incubation (UTC): a floor that never goes back when the local clock is changed, detection of jumps, and
# the shift of stored times after a large permanent correction.
const EggRules := preload("res://scripts/progress/egg_rules.gd")

# Clock: a step back larger than this many seconds is recorded once, as is wall time running ahead of monotonic time by more.
const ROLLBACK_TOLERANCE_SEC := 120
const FORWARD_JUMP_TOLERANCE_SEC := 600
# Minimum seconds between writes made only for the time floor, unless an egg has just finished.
const FLOOR_PERSIST_SEC := 300
# Local time this far behind the save's floor means the clock was corrected after being set to the future. The writer shifts
# hatch timers and continues with local time, instead of freezing them until the floor is reached.
const CLOCK_REBASE_SEC := 86400
const REBASE_RETRY_MS := 30000


# Reads the wall clock once, keeps the session maximum and records steps back or forward jumps.
static func observed_floor(service) -> int:
	var wall: int = service.now_unix()
	var t: int = service._ticks_ms()
	var saved: int = EggRules.unix_of(service.store.data.get("time_floor_utc", ""))
	# The writer shifted the save's floor back: drop our own future floor. Otherwise a read-only tab would show wrong times and a
	# tab that takes over would shift again.
	if service._seen_saved_floor >= 0 and saved >= 0 and saved < service._seen_saved_floor - CLOCK_REBASE_SEC:
		service._mem_floor = -1
		service._mem_floor_ms = 0
		service._rollback_noted = false
	service._seen_saved_floor = saved
	if saved >= 0 and wall < saved - ROLLBACK_TOLERANCE_SEC and not service._rollback_noted:
		service._rollback_noted = true
		_note_anomaly(service, EggRules.ANOMALY_ROLLBACK, wall - saved, maxi(saved, wall))
	if service._last_wall >= 0:
		var jump: int = (wall - service._last_wall) - int(floor(float(t - service._last_ticks) / 1000.0))
		if jump > FORWARD_JUMP_TOLERANCE_SEC:
			_note_anomaly(service, EggRules.ANOMALY_FORWARD, jump, wall)
	# While local time is behind the floor, advance the floor by elapsed monotonic time so that timers do not freeze.
	if service._mem_floor >= 0 and service._last_ticks >= 0 and t > service._last_ticks:
		service._mem_floor_ms += t - service._last_ticks
		service._mem_floor += service._mem_floor_ms / 1000
		service._mem_floor_ms %= 1000
	service._last_wall = wall
	service._last_ticks = t
	var target: int = maxi(wall, saved)
	if target > service._mem_floor:
		service._mem_floor = target
		service._mem_floor_ms = 0
	return service._mem_floor


# Local time is more than CLOCK_REBASE_SEC behind the save's floor, so the clock was corrected. In one transaction the writer
# shifts eggs whose start lies in the future (keeping the time left; finished eggs stay finished) and resets the floor to
# local time. Only eggs with a future start move, so repeating this, after a takeover or a merge with an old backup, cannot
# shift an egg twice. Other tabs wait for the writer. A failed write is retried after REBASE_RETRY_MS, not every frame.
static func maybe_rebase_clock(service) -> void:
	if not service.is_writer() or not service.store.writable:
		return
	var wall: int = service.now_unix()
	var saved: int = EggRules.unix_of(service.store.data.get("time_floor_utc", ""))
	if saved < 0 or wall >= saved - CLOCK_REBASE_SEC:
		return
	var t: int = service._ticks_ms()
	if service._rebase_failed_at >= 0 and t - service._rebase_failed_at < REBASE_RETRY_MS:
		return
	var rebase := func(doc: Dictionary) -> Dictionary:
		var fl: int = EggRules.unix_of(doc.get("time_floor_utc", ""))
		if fl < 0 or wall >= fl - CLOCK_REBASE_SEC:
			return {"skip_write": true}
		var shift: int = wall - fl
		for e in EggRules.incubating(doc):
			var egg: Dictionary = e
			var st: int = EggRules.unix_of(egg.get("started_at_utc", ""))
			var rd: int = EggRules.unix_of(egg.get("ready_at_utc", ""))
			if st <= wall:
				continue  # already started by local time, or shifted before: keep the timer
			var d: int = mini(shift, wall - st)  # shift by the floor's error, but never past the present
			egg["started_at_utc"] = EggRules.iso_utc(maxi(0, st + d))
			if rd >= 0:
				egg["ready_at_utc"] = EggRules.iso_utc(maxi(0, rd + d))
		# A claim saved with a future time would never expire: clamp it to local time.
		var claims: Variant = doc.get("pending_coop_results", [])
		if claims is Array:
			for c in claims:
				if c is Dictionary and EggRules.unix_of((c as Dictionary).get("created_at_utc", "")) > wall:
					(c as Dictionary)["created_at_utc"] = EggRules.iso_utc(wall)
		doc["time_floor_utc"] = EggRules.iso_utc(wall)
		var list: Array = doc["time_anomalies"]
		list.append({"kind": EggRules.ANOMALY_REBASE, "at_utc": EggRules.iso_utc(wall), "delta_sec": shift})
		while list.size() > EggRules.MAX_ANOMALIES:
			list.pop_front()
		return {}
	var res: Dictionary = service.store.transact(rebase)
	if bool(res.get("ok", false)):
		service._rebase_failed_at = -1
		service._mem_floor = wall
		service._mem_floor_ms = 0
		service._seen_saved_floor = EggRules.unix_of(service.store.data.get("time_floor_utc", ""))
		service._rollback_noted = false
		service.changed.emit()
	else:
		service._rebase_failed_at = t


static func _note_anomaly(service, kind: String, delta_sec: int, at_unix: int) -> void:
	service._anomaly_backlog.append({"kind": kind, "at_utc": EggRules.iso_utc(at_unix), "delta_sec": delta_sec})
	while service._anomaly_backlog.size() > EggRules.MAX_ANOMALIES:
		service._anomaly_backlog.pop_front()


# "Now" for hatching: the latest of local time, the save's floor and the highest time seen in this session.
static func now_floor(service) -> int:
	return observed_floor(service)


# The writer saves the time floor now and then, and at once when an egg finishes, so a reload or a clock change cannot undo
# it. Failures are silent and retried later.
static func maintain_floor(service) -> void:
	if not service.is_writer() or not service.store.writable:
		return
	var now: int = now_floor(service)
	var saved: int = EggRules.unix_of(service.store.data.get("time_floor_utc", ""))
	var due: bool = now - saved >= FLOOR_PERSIST_SEC
	if not due:
		for egg in EggRules.incubating(service.store.data):
			var ready: int = EggRules.unix_of((egg as Dictionary).get("ready_at_utc", ""))
			if ready > saved and ready <= now:
				due = true
	if not due or (service._floor_persist_at >= 0 and now - service._floor_persist_at < 30):
		return
	service._floor_persist_at = now
	var anomalies: Array = service._anomaly_backlog.duplicate()
	var res: Dictionary = service.store.transact(func(doc: Dictionary) -> Dictionary:
		if now <= EggRules.unix_of(doc.get("time_floor_utc", "")) and anomalies.is_empty():
			return {"skip_write": true}
		doc["time_floor_utc"] = EggRules.iso_utc(maxi(now, EggRules.unix_of(doc.get("time_floor_utc", ""))))
		var list: Array = doc["time_anomalies"]
		for a in anomalies:
			if not list.has(a):
				list.append(a)
		return {})
	if bool(res.get("ok", false)):
		for a in anomalies:
			service._anomaly_backlog.erase(a)
