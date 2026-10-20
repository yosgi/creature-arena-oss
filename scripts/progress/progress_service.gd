extends RefCounted

# 单人进度服务：关卡解锁链、战斗结算（幂等）、孵蛋印记 / 蛋 / 孵化、每日挑战、合作奖励结算、图鉴三态、编队限制、
# 存档导出 / 导入。存储细节见 save_store.gd；孵蛋规则见 egg_rules.gd；每日挑战见 daily_rules.gd；
# 内容见 content_index.gd 与 data/npc_stages.json、data/egg_pools.json。
#
# 对外接口（app_main / 单人中心 / solo_session / 房间客户端使用）：
#   load_progress(keep_battles = false) -> {ok, notices}
#   begin_stage(id) -> {ok, error, battle_id, stage_id, kind, opponent_team, profile, tactics_enabled, player_team, power, terrain}
#     id 为剧情关卡 id（stage_01…）或当天的每日挑战奖励源 id（daily:<UTC 日期>:<slot>）
#   bind_battle(battle_id, sim) -> bool            —— solo_session 构造本地 BattleSim 后登记（每个 battle_id 只能登记一次）
#   settle(id, battle_id, sim) -> {ok, rewards, already_settled, first_clear, mark_gained, egg_marks, egg, source_id, error, retryable}
#   retry_save() / has_unsettled()                  —— 写入失败后重试（已核验的胜利，不需要再传 sim）
#   take_unshown_rewards() -> [{source_id, kind, stage_id, date, slot, egg}] —— 已写入但尚未展示的印记 / 蛋奖励；取走即确认
#   孵蛋：egg_summary / bag / incubator / start_incubation(egg_id) / hatch_egg(egg_id) / pity_remaining / next_challenge
#   每日：daily_unlocked / daily_date / daily_reset_unix / daily_challenges
#   合作（房间客户端调用，HTTP 由房间客户端发起）：
#     coop_eligible(stage_id) -> {ok, reason, first_clear}   —— ready 时上报 eligible（按本机进度）
#     remember_coop_claim({room_id, stage_id, battle_id?, seat, claim_token}) —— 收到 start 的 claim_token 后立即保存
#     settle_coop(coop_result) -> {ok, rewards, error, …}    —— 收到 / 取回 coop_result 后结算（幂等：player_id + battle_id）
#     pending_coop_claims() -> [{claim_token, room_id, stage_id, battle_id, seat, settled}] —— 启动时补领 / 补 ack
#     ack_coop_claim(claim_token)                            —— 服务端 /api/coop/ack 成功（或凭据已失效）后删除本地凭据
#   提示：pending_tips() / ack_tip(id)（老档规则变化说明、孵化器提示）
#   record_seen(form_ids) / stage_state / stage_info / dex_state / dex_entries / team_choices / get_team / set_team
#   unlock_source(family) -> "starter" | "egg" | "" / family_tier(family)
#   update_settings(settings) / export_text / preview_import / confirm_import / cancel_import
# 结算规则：
# - 单人 battle_id 只由 begin_stage 签发（内存），且必须与 bind_battle 登记的本地战斗核心实例绑定；
#   settle 直接读该实例的 is_over / winner_team（winner），UI 无法凭参数伪造胜利或凭空发放奖励。刷新后旧 battle_id 失效。
# - 孵蛋印记只按奖励源计一次：剧情 stage:<id>:first_clear（单人与合作共用同一玩家的首通记录）、每日 daily:<日期>:<slot>；
#   第三枚印记在同一事务中扣 3、抽蛋、计数、更新保底并记录源（egg_rules.award_source）。已首通的关卡（含 v1 老档）不再计印记。
# - 写入时在最新存档上重新核对前置关卡；存档已被其他标签替换（导入了别的谱系）→ 放弃本局结果（save_replaced，提示刷新）。
# - 顺序：在副本上记录结果（含待展示奖励）→ 写主存档 → 读回校验 → 写备份 → 才返回结果（UI 只在此后展示印记 / 蛋）。
# - 可重试的写入失败：记入待重试列表（同一 battle_id 重试，不会重复发放）；不可重试的错误（RETRYABLE_ERRORS 之外）不提示重试。
# 时间：存储一律 UTC；孵化剩余时间与每日换日按 now_floor = max(本机时间, 存档时间下限)，本机时间回拨不会让已孵好的蛋
# 变回未完成；异常前跳只记录（time_anomalies），不删除蛋、不扣奖励。纯离线单人依赖设备时间，不当作可信资产。

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const WriterLock := preload("res://scripts/progress/writer_lock.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const DailyRules := preload("res://scripts/progress/daily_rules.gd")

signal changed()
signal notice(kind: String)

const MAX_PENDING_BATTLES := 32
const DEX_UNSEEN := "unseen"
const DEX_SEEN := "seen"
const DEX_UNLOCKED := "unlocked"
const STAGE_LOCKED := "locked"
const STAGE_AVAILABLE := "available"
const STAGE_CLEARED := "cleared"
const KIND_STAGE := "stage"
const KIND_DAILY := "daily"

# 结算 / 编队错误码（UI：progress.save.error.<code> 或 progress.team.error.<code>）
const ERR_STAGE_LOCKED := "stage_locked"
const ERR_UNKNOWN_STAGE := "unknown_stage"
const ERR_UNKNOWN_BATTLE := "unknown_battle"
const ERR_NOT_VERIFIED := "not_verified"
const ERR_NOT_WON := "not_won"
const ERR_BAD_REQUEST := "bad_request"
const ERR_DAILY_LOCKED := "daily_locked"
const ERR_DAILY_EXPIRED := "daily_expired"
const ERR_NOT_ELIGIBLE := "not_eligible"
const SETTLE_ERRORS: Array[String] = [ERR_STAGE_LOCKED, ERR_UNKNOWN_STAGE, ERR_UNKNOWN_BATTLE, ERR_NOT_VERIFIED, ERR_NOT_WON, ERR_BAD_REQUEST, ERR_DAILY_LOCKED, ERR_DAILY_EXPIRED, ERR_NOT_ELIGIBLE]
const TEAM_ERRORS: Array[String] = ["team_size", "unknown_family", "duplicate", "locked"]
# 可以"稍后重试"的写入错误
const RETRYABLE_ERRORS: Array[String] = ["unavailable", "write_failed", "quota_exceeded", "verify_failed", "backup_failed", "write_conflict"]
# 单写者状态提示（progress.notice.<kind>）
const NOTICE_OTHER_TAB := "other_tab_active"
const NOTICE_NO_PROTECTION := "no_tab_protection"
const SERVICE_NOTICES: Array[String] = [NOTICE_OTHER_TAB, NOTICE_NO_PROTECTION]
const READONLY_REFRESH_SECONDS := 3.0
# 时钟：回拨超过该秒数记一次异常；本次运行内墙钟比单调时钟多走超过该秒数记一次"异常前跳"
const ROLLBACK_TOLERANCE_SEC := 120
const FORWARD_JUMP_TOLERANCE_SEC := 600
# 时间下限持久化：至少间隔这么久（或有蛋刚到时间）才单独写一次
const FLOOR_PERSIST_SEC := 300
# 本机时间比存档下限落后超过此值：视为时钟已被纠正（之前曾误设到未来），写者把孵化计时整体平移后以本机时间为准，
# 避免下限停在未来、孵化与每日换日长时间冻结
const CLOCK_REBASE_SEC := 86400
const REBASE_RETRY_MS := 30000

var content = null
var store = null
var notices: Array[String] = []        # 待 UI 展示的提示（kind），展示后 clear_notices()
var _pending: Dictionary = {}          # battle_id -> {stage_id, sim: WeakRef 或 null, lineage}：本标签已开战、尚未成功结算
var _pending_order: Array = []
var _unsettled: Dictionary = {}        # battle_id -> stage_id：已核验的玩家胜利，写入失败，等待重试
var _seen_backlog: Array = []          # 写入失败时暂存的"已遇见"，随下一次成功写入落盘
# bind_battle 只接受这些脚本的实例（默认只有本地战斗核心 battle_sim.gd；测试替身需显式加入）
var accepted_sim_scripts: Array = [BattleSim]
# 单写者锁（writer_lock.gd 或测试替身：start() / state() / is_soft()）；lock_state 为最近一次轮询结果
var lock = null
var lock_state := "writer"
# 浏览器不支持 Web Locks 时自动改用存储租约软锁（writer_lock.gd LeaseLock）；lease_ticks 供测试注入毫秒时钟
var lease = null
var lease_ticks: Callable
var _readonly_timer := 0.0
# 单调毫秒时钟（异常前跳检测；测试可注入）
var ticks: Callable
var _mem_floor := -1                   # 本次运行的时间下限（未落盘也不倒退；本机时间落后时按单调时钟继续走）
var _mem_floor_ms := 0                 # 下限的毫秒余数（单调时钟推进时累计，避免取整漂移）
var _seen_saved_floor := -1            # 上次观察到的存档下限（检测被平移回落）
var _rebase_failed_at := -1            # 时钟平移写入失败的单调时刻（毫秒），用于节流重试
var _last_wall := -1
var _last_ticks := -1
var _anomaly_backlog: Array = []       # 待写入的时钟异常记录
var _rollback_noted := false
var _floor_persist_at := -1            # 上次尝试单独写时间下限的墙钟


# 按平台选择存储：Web → localStorage（经 web_bridge），桌面 → user://progress/
static func create_default(bridge) -> RefCounted:
	var backend = null
	var writer_lock = null
	if bridge != null and bridge.is_web():
		backend = Backends.BridgeBackend.new(bridge)
		writer_lock = WriterLock.WebLock.new()
	else:
		backend = Backends.FileBackend.new("user://progress", {SaveStore.LEGACY_TEAM_KEY: SaveStore.LEGACY_TEAM_PATH})
		writer_lock = WriterLock.AlwaysWriter.new()
	var svc = new(backend)
	svc.lock = writer_lock
	return svc


func _init(p_backend = null, p_content = null, p_clock: Callable = Callable(), p_id_source: Callable = Callable(), p_lock = null) -> void:
	content = p_content if p_content != null else ContentIndex.load_default()
	store = SaveStore.new(p_backend, content, p_clock, p_id_source)
	lock = p_lock if p_lock != null else WriterLock.AlwaysWriter.new()
	store.writer_gate = _live_writer


# 本标签能否写单人进度：拿到 Web Locks（或退路的存储租约）的唯一写者
func is_writer() -> bool:
	return lock_state == WriterLock.WRITER


# 是否只是软保护（存储租约）：此时仍可能出现两个写者，写入冲突检测兜底、并提示只开一个页面
func is_soft_protection() -> bool:
	return lease != null


func _effective_state() -> String:
	if lock == null:
		return WriterLock.WRITER
	var st: String = str(lock.state())
	if st == WriterLock.UNSUPPORTED:
		if lease == null:
			lease = WriterLock.LeaseLock.new(store.backend, store.new_id(), store.clock, lease_ticks)
		st = str(lease.state())
	return st


# 写入前的门：租约模式下每次写入都重新确认租约仍在自己手里（丢了就立刻变只读，等 poll 重新加载后再写）
func _live_writer() -> bool:
	if lease != null and is_writer():
		var st: String = str(lease.state())
		if st != WriterLock.WRITER:
			lock_state = st
			store.exclusive_writer = false
			_push_notice(NOTICE_OTHER_TAB)
			return false
	return is_writer()


func is_waiting_for_other_tab() -> bool:
	return lock_state == WriterLock.WAITING


# 只有写者能挑战关卡（非写者打完也无法结算）
func can_play_stages() -> bool:
	return is_writer()


func can_import() -> bool:
	return is_writer() and can_save()


# keep_battles：重新成为写者时（租约软锁下短暂丢失租约后拿回）保留本标签进行中 / 待重试的胜局（P-7）。
# 只保留开战时存档 lineage 与重新加载后相同的战斗：期间另一页导入了别的存档（lineage 变了）时照旧作废。
func load_progress(keep_battles: bool = false) -> Dictionary:
	var kept_pending: Dictionary = _pending.duplicate() if keep_battles else {}
	var kept_order: Array = _pending_order.duplicate() if keep_battles else []
	var kept_unsettled: Dictionary = _unsettled.duplicate() if keep_battles else {}
	# 重新加载存档：内存里的时间下限以新存档为准（避免旧标签停在未来的下限把已平移的计时再推一次）
	_mem_floor = -1
	_mem_floor_ms = 0
	_seen_saved_floor = -1
	_last_wall = -1
	_last_ticks = -1
	_pending.clear()
	_pending_order.clear()
	_unsettled.clear()
	_seen_backlog.clear()
	_readonly_timer = 0.0
	if lock != null:
		lock.start()
	lock_state = _effective_state()
	# 只有 Web Locks / 桌面的唯一写者才是"独占写者"；租约软锁下仍按多写者处理（备份 + 回滚都失败时不报成功）
	store.exclusive_writer = is_writer() and not is_soft_protection()
	# 非写者只读加载：不探测、不修复、不写任何键
	var res: Dictionary = store.load_save(not is_writer())
	if is_writer() and not kept_pending.is_empty():
		var lin := _lineage()
		for bid in kept_pending:
			var entry: Variant = kept_pending[bid]
			if entry is Dictionary and lin != "" and str((entry as Dictionary).get("lineage", "")) == lin:
				_pending[bid] = entry
				if kept_unsettled.has(bid):
					_unsettled[bid] = kept_unsettled[bid]
		for bid in kept_order:
			if _pending.has(bid):
				_pending_order.append(bid)
	notices.clear()
	for kind in store.notices:
		_push_notice(str(kind))
	if lock_state == WriterLock.WAITING:
		_push_notice(NOTICE_OTHER_TAB)
	if is_soft_protection():
		_push_notice(NOTICE_NO_PROTECTION)
	_maybe_rebase_clock()
	changed.emit()
	return res


# 每帧（或定时）调用：轮询单写者锁。成为写者时重新加载存档（另一页的最新进度）再允许写；
# 非写者每隔几秒只读刷新一次，界面跟上写者页面的进度。写者顺带维护时间下限。返回状态是否变化。
func poll(delta: float = 0.0) -> bool:
	if lock == null:
		return false
	var st: String = _effective_state()
	if st != lock_state:
		var was_writer := is_writer()
		lock_state = st
		store.exclusive_writer = is_writer() and not is_soft_protection()
		if is_writer() and not was_writer:
			load_progress(true)
		else:
			notices.erase(NOTICE_OTHER_TAB)
			if lock_state == WriterLock.WAITING:
				_push_notice(NOTICE_OTHER_TAB)
			changed.emit()
		return true
	if not is_writer():
		_readonly_timer += delta
		if _readonly_timer >= READONLY_REFRESH_SECONDS:
			_readonly_timer = 0.0
			var before: Dictionary = store.data
			store.load_save(true)
			if store.data != before:
				changed.emit()
		return false
	_maybe_rebase_clock()
	_maintain_floor()
	return false


func data() -> Dictionary:
	return store.data


func save_ok() -> bool:
	return str(store.last_error) == ""


func can_save() -> bool:
	return bool(store.writable)


func can_export() -> bool:
	return store.can_export()


func last_error() -> String:
	return str(store.last_error)


static func is_retryable(code: String) -> bool:
	return RETRYABLE_ERRORS.has(code)


static func is_team_error(code: String) -> bool:
	return TEAM_ERRORS.has(code)


func clear_notices() -> void:
	notices.clear()


func _push_notice(kind: String) -> void:
	if not notices.has(kind):
		notices.append(kind)
	notice.emit(kind)


# 所有写入的统一入口：附带暂存的"已遇见"与时钟记录（时间下限、异常），并处理合并 / 替换 / 失败提示
func _commit(mutator: Callable, allow_merge: bool = true, abort_on_replace: bool = false) -> Dictionary:
	var backlog: Array = _seen_backlog.duplicate()
	var anomalies: Array = _anomaly_backlog.duplicate()
	var floor_unix: int = _observed_floor()
	var wrapped := func(doc: Dictionary) -> Dictionary:
		var r: Dictionary = {}
		if mutator.is_valid():
			var v: Variant = mutator.call(doc)
			if v is Dictionary:
				r = v
		if r.has("abort"):
			return r
		var seen: Array = doc["seen"]
		var added := false
		for fid in backlog:
			if not seen.has(fid):
				seen.append(fid)
				added = true
		if not anomalies.is_empty():
			var list: Array = doc["time_anomalies"]
			for a in anomalies:
				if not list.has(a):
					list.append(a)
					added = true
		if added and bool(r.get("skip_write", false)):
			r.erase("skip_write")
		if floor_unix > EggRules.unix_of(doc.get("time_floor_utc", "")):
			doc["time_floor_utc"] = EggRules.iso_utc(floor_unix)
		return r
	var res: Dictionary = store.transact(wrapped, allow_merge, abort_on_replace)
	if bool(res.get("merged", false)):
		_push_notice(SaveStore.NOTICE_MERGED)
	if bool(res.get("replaced", false)):
		_push_notice(SaveStore.NOTICE_REPLACED)
	if bool(res.get("restored", false)):
		_push_notice(SaveStore.NOTICE_RESTORED)
	if bool(res["ok"]):
		_seen_backlog.clear()
		for a in anomalies:
			_anomaly_backlog.erase(a)
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		if str(res.get("warning", "")) == SaveStore.ERR_BACKUP:
			_push_notice(SaveStore.NOTICE_BACKUP_FAILED)
		changed.emit()
	elif bool(res.get("aborted", false)):
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return res


# 失败后重试：先重试待结算的战斗，再写一次当前状态
func retry_save() -> Dictionary:
	var results := retry_unsettled()
	for r in results:
		if not bool((r as Dictionary)["ok"]):
			return {"ok": false, "error": str((r as Dictionary)["error"])}
	var res := _commit(Callable())
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- 时间（UTC；回拨保护）

func now_unix() -> int:
	return store.now_unix()


func _ticks_ms() -> int:
	return int(ticks.call()) if ticks.is_valid() else Time.get_ticks_msec()


# 观察一次墙钟：维护本次运行的最大值，检测回拨 / 本次运行内的异常前跳（只记录）
func _observed_floor() -> int:
	var wall: int = now_unix()
	var t: int = _ticks_ms()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	# 存档下限被（本页或另一页的写者）平移回落：丢弃内存里停在未来的旧下限，否则只读页显示错误、接手写者会再平移一次
	if _seen_saved_floor >= 0 and saved >= 0 and saved < _seen_saved_floor - CLOCK_REBASE_SEC:
		_mem_floor = -1
		_mem_floor_ms = 0
		_rollback_noted = false
	_seen_saved_floor = saved
	if saved >= 0 and wall < saved - ROLLBACK_TOLERANCE_SEC and not _rollback_noted:
		_rollback_noted = true
		_note_anomaly(EggRules.ANOMALY_ROLLBACK, wall - saved, maxi(saved, wall))
	if _last_wall >= 0:
		var jump: int = (wall - _last_wall) - int(floor(float(t - _last_ticks) / 1000.0))
		if jump > FORWARD_JUMP_TOLERANCE_SEC:
			_note_anomaly(EggRules.ANOMALY_FORWARD, jump, wall)
	# 本机时间落后于下限时，下限按真实流逝（单调时钟）继续推进，计时与换日不会冻结
	if _mem_floor >= 0 and _last_ticks >= 0 and t > _last_ticks:
		_mem_floor_ms += t - _last_ticks
		_mem_floor += _mem_floor_ms / 1000
		_mem_floor_ms %= 1000
	_last_wall = wall
	_last_ticks = t
	var target: int = maxi(wall, saved)
	if target > _mem_floor:
		_mem_floor = target
		_mem_floor_ms = 0
	return _mem_floor


# 本机时间比存档下限落后超过 CLOCK_REBASE_SEC：视为时钟已被纠正。写者在一次事务中把"开始时间晚于本机时间"的孵化中的蛋
# 平移（剩余时间不变；已到时间的蛋仍可孵化），并把下限重置为本机时间。只平移开始时间在未来的蛋，所以重复执行
#（另一页接手、旧备份合并后下限又回到未来）不会把同一颗蛋平移两次。非写者不处理（等写者处理后刷新）。
# 写入失败时至少隔 REBASE_RETRY_MS 再试，不每帧发起事务。
func _maybe_rebase_clock() -> void:
	if not is_writer() or not store.writable:
		return
	var wall: int = now_unix()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	if saved < 0 or wall >= saved - CLOCK_REBASE_SEC:
		return
	var t: int = _ticks_ms()
	if _rebase_failed_at >= 0 and t - _rebase_failed_at < REBASE_RETRY_MS:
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
				continue   # 已按本机时间开始（或已平移过）：保持原计时
			var d: int = mini(shift, wall - st)   # 平移量取下限偏差；保证平移后开始时间不晚于现在
			egg["started_at_utc"] = EggRules.iso_utc(maxi(0, st + d))
			if rd >= 0:
				egg["ready_at_utc"] = EggRules.iso_utc(maxi(0, rd + d))
		# 合作凭据的暂存时间停在未来会让"过久丢弃"永远不触发：夹到本机时间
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
	var res: Dictionary = store.transact(rebase)
	if bool(res.get("ok", false)):
		_rebase_failed_at = -1
		_mem_floor = wall
		_mem_floor_ms = 0
		_seen_saved_floor = EggRules.unix_of(store.data.get("time_floor_utc", ""))
		_rollback_noted = false
		changed.emit()
	else:
		_rebase_failed_at = t


func _note_anomaly(kind: String, delta_sec: int, at_unix: int) -> void:
	_anomaly_backlog.append({"kind": kind, "at_utc": EggRules.iso_utc(at_unix), "delta_sec": delta_sec})
	while _anomaly_backlog.size() > EggRules.MAX_ANOMALIES:
		_anomaly_backlog.pop_front()


# 孵化与每日换日使用的"现在"：max(本机时间, 存档时间下限, 本次运行见过的最大时间)
func now_floor() -> int:
	return _observed_floor()


# 写者定期把时间下限落盘（有蛋刚到时间时立即写），刷新 / 回拨后已孵好的蛋不会变回未完成。失败不打扰玩家（下次再试）。
func _maintain_floor() -> void:
	if not is_writer() or not store.writable:
		return
	var now: int = now_floor()
	var saved: int = EggRules.unix_of(store.data.get("time_floor_utc", ""))
	var due: bool = now - saved >= FLOOR_PERSIST_SEC
	if not due:
		for egg in EggRules.incubating(store.data):
			var ready: int = EggRules.unix_of((egg as Dictionary).get("ready_at_utc", ""))
			if ready > saved and ready <= now:
				due = true
	if not due or (_floor_persist_at >= 0 and now - _floor_persist_at < 30):
		return
	_floor_persist_at = now
	var anomalies: Array = _anomaly_backlog.duplicate()
	var res: Dictionary = store.transact(func(doc: Dictionary) -> Dictionary:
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
			_anomaly_backlog.erase(a)


# ---------------------------------------------------------------- 关卡

func stage_ids() -> Array[String]:
	return content.stage_ids()


func is_stage_cleared(stage_id: String) -> bool:
	return (store.data.get("stage_clears", {}) as Dictionary).has(stage_id)


func missing_requires(stage_id: String) -> Array:
	var out: Array = []
	for req in content.stage_requires(stage_id):
		if not is_stage_cleared(str(req)):
			out.append(str(req))
	return out


func stage_state(stage_id: String) -> String:
	if not content.has_stage(stage_id):
		return STAGE_LOCKED
	if is_stage_cleared(stage_id):
		return STAGE_CLEARED
	return STAGE_AVAILABLE if missing_requires(stage_id).is_empty() else STAGE_LOCKED


func is_source_claimed(source_id: String) -> bool:
	return (store.data.get("claimed_egg_sources", []) as Array).has(source_id)


# 剧情首通奖励（孵蛋印记）是否已不可再得：已首通（含 v1 老档的首通）或该源已领取
func is_reward_claimed(stage_id: String) -> bool:
	return is_stage_cleared(stage_id) or is_source_claimed(ContentIndex.reward_id(stage_id))


func stage_info(stage_id: String) -> Dictionary:
	var sd: Dictionary = content.stage(stage_id)
	return {
		"id": stage_id,
		"name_key": str(sd.get("name_key", "")),
		"npc_name_key": str(sd.get("npc_name_key", "")),
		"team": content.stage_team(stage_id),
		"power": content.stage_power(stage_id),
		"profile": content.stage_profile(stage_id),
		"state": stage_state(stage_id),
		"missing_requires": missing_requires(stage_id),
		"reward_families": [],                       # v5 起首通不再直接解锁（保留键供旧界面兼容）
		"reward_claimed": is_reward_claimed(stage_id),
		"egg_mark": content.stage_egg_marks(stage_id),  # 首通给的孵蛋印记数（1）
		"counts_for_mark": not is_reward_claimed(stage_id),
		"source_id": ContentIndex.reward_id(stage_id),
	}


# 开战：签发 battle_id（128 位随机 hex），返回对手队伍与战术画像。id 可为剧情关卡或当天的每日挑战
func begin_stage(stage_id: String) -> Dictionary:
	if not is_writer():
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB}
	var spec := _battle_spec(stage_id)
	if not bool(spec["ok"]):
		return spec
	var bid: String = store.new_id()
	_pending[bid] = {"stage_id": stage_id, "sim": null, "lineage": _lineage()}
	_pending_order.append(bid)
	while _pending_order.size() > MAX_PENDING_BATTLES:
		var old: String = str(_pending_order.pop_front())
		if not _unsettled.has(old):
			_pending.erase(old)
	spec["battle_id"] = bid
	spec["player_team"] = get_team()
	return spec


func _battle_spec(stage_id: String) -> Dictionary:
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	if str(parsed["kind"]) == KIND_DAILY:
		if not daily_unlocked():
			return {"ok": false, "error": ERR_DAILY_LOCKED}
		var ch: Dictionary = daily_challenge(stage_id)
		if ch.is_empty():
			return {"ok": false, "error": ERR_DAILY_EXPIRED}
		return {"ok": true, "error": "", "stage_id": stage_id, "kind": KIND_DAILY, "opponent_team": (ch["team"] as Array).duplicate(),
			"profile": str(ch["tactics_profile"]), "tactics_enabled": bool(ch["tactics_enabled"]), "power": int(ch["power"]), "terrain": str(ch["terrain"])}
	if not content.has_stage(stage_id):
		return {"ok": false, "error": ERR_UNKNOWN_STAGE}
	if stage_state(stage_id) == STAGE_LOCKED:
		return {"ok": false, "error": ERR_STAGE_LOCKED}
	return {"ok": true, "error": "", "stage_id": stage_id, "kind": KIND_STAGE, "opponent_team": content.stage_team(stage_id),
		"profile": content.stage_profile(stage_id), "tactics_enabled": content.stage_tactics_enabled(stage_id), "power": content.stage_power(stage_id), "terrain": ""}


# 登记本局的本地战斗核心实例（只能登记一次）；settle 只认这个实例的结局
func bind_battle(battle_id: String, sim: Object) -> bool:
	if not _pending.has(battle_id) or sim == null or not accepted_sim_scripts.has(sim.get_script()):
		return false
	var entry: Dictionary = _pending[battle_id]
	if entry["sim"] != null:
		return false
	entry["sim"] = weakref(sim)
	return true


# 战斗核心的结局：1v1 玩家席位属于 A 队；旧核心没有 winner_team 时看 winner
static func is_player_win(sim: Object) -> bool:
	if sim == null or not ("is_over" in sim) or not bool(sim.get("is_over")):
		return false
	if "winner_team" in sim and str(sim.get("winner_team")) != "":
		return str(sim.get("winner_team")) == "A"
	return "winner" in sim and str(sim.get("winner")) == "player"


func settle(stage_id: String, battle_id: String, sim: Object) -> Dictionary:
	var out := _settle_result(stage_id, battle_id)
	if stage_id == "" or battle_id == "":
		out["error"] = ERR_BAD_REQUEST
		return out
	if (store.data.get("settled_battles", []) as Array).has(battle_id):
		_pending.erase(battle_id)
		_unsettled.erase(battle_id)
		out["ok"] = true
		out["already_settled"] = true
		return out
	var entry: Variant = _pending.get(battle_id, null)
	if not entry is Dictionary or str((entry as Dictionary)["stage_id"]) != stage_id:
		out["error"] = ERR_UNKNOWN_BATTLE
		return out
	var ref: Variant = (entry as Dictionary)["sim"]
	if not ref is WeakRef or (ref as WeakRef).get_ref() != sim or sim == null:
		out["error"] = ERR_NOT_VERIFIED
		return out
	if not is_player_win(sim):
		out["error"] = ERR_NOT_WON
		return out
	return _settle_verified(stage_id, battle_id)


func _settle_result(stage_id: String, battle_id: String) -> Dictionary:
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	var kind: String = KIND_DAILY if str(parsed["kind"]) == KIND_DAILY else KIND_STAGE
	return {"ok": false, "rewards": [], "already_settled": false, "first_clear": false, "mark_gained": false, "egg_marks": egg_marks(), "egg": {},
		"source_id": stage_id if kind == KIND_DAILY else ContentIndex.reward_id(stage_id), "kind": kind,
		"error": "", "retryable": false, "stage_id": stage_id, "battle_id": battle_id}


# 在存档副本上记录一场已确认的胜利（单人与合作共用）：首通 / 奖励源 / 印记 / 蛋；返回结果字段。
# eligible = false 时只记录对局（不首通、不发印记）。
func _apply_win(doc: Dictionary, stage_id: String, battle_id: String, at: String, eligible: bool) -> Dictionary:
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	var is_daily: bool = str(parsed["kind"]) == KIND_DAILY
	var source: String = stage_id if is_daily else ContentIndex.reward_id(stage_id)
	(doc["settled_battles"] as Array).append(battle_id)
	var first := false
	var award: Dictionary = {}
	if eligible:
		if is_daily:
			if not (doc["claimed_egg_sources"] as Array).has(source):
				first = true
				award = EggRules.award_source(doc, source, content, at)
		else:
			var clears: Dictionary = doc["stage_clears"]
			if not clears.has(stage_id):
				clears[stage_id] = {"first_clear_at": at}
				first = true
				var claimed: Array = doc["claimed_rewards"]
				if not claimed.has(source):
					claimed.append(source)
				award = EggRules.award_source(doc, source, content, at)
	var gained: bool = bool(award.get("claimed", false))
	if gained:
		var pending: Array = doc["unannounced_rewards"]
		if not pending.has(source):
			pending.append(source)
	return {"already": false, "first_clear": first, "mark_gained": gained, "egg_marks": int(doc["egg_marks"]), "egg": award.get("egg", {}), "source_id": source}


# 存储里已有本 battle_id（本标签上一次写入已落盘但未确认）：按最近一次确认的状态补算结果，保证"写入成功后展示且只展示一次"
func _replayed_result(doc: Dictionary, confirmed: Dictionary, stage_id: String) -> Dictionary:
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	var is_daily: bool = str(parsed["kind"]) == KIND_DAILY
	var source: String = stage_id if is_daily else ContentIndex.reward_id(stage_id)
	var gained: bool = (doc["claimed_egg_sources"] as Array).has(source) and not (confirmed.get("claimed_egg_sources", []) as Array).has(source)
	var first: bool = gained if is_daily else (not (confirmed.get("stage_clears", {}) as Dictionary).has(stage_id) and (doc["stage_clears"] as Dictionary).has(stage_id))
	return {"already": false, "first_clear": first, "mark_gained": gained, "egg_marks": int(doc["egg_marks"]), "egg": EggRules.egg_for_source(doc, source).duplicate() if gained else {}, "source_id": source}


# 胜利是否在最新存档上仍然合格（剧情：前置关卡；每日：已开放）
func _eligible_in(doc: Dictionary, stage_id: String) -> String:
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	var clears: Dictionary = doc["stage_clears"]
	if str(parsed["kind"]) == KIND_DAILY:
		return "" if clears.has(content.daily_unlock_stage) else ERR_DAILY_LOCKED
	if not content.has_stage(stage_id):
		return ERR_UNKNOWN_STAGE
	for req in content.stage_requires(stage_id):
		if not clears.has(req):
			return ERR_STAGE_LOCKED
	return ""


# 已核验的玩家胜利 → 写入结算
func _settle_verified(stage_id: String, battle_id: String) -> Dictionary:
	var out := _settle_result(stage_id, battle_id)
	var at: String = EggRules.iso_utc(now_floor())
	var confirmed: Dictionary = store.data
	var mutate := func(doc: Dictionary) -> Dictionary:
		if (doc["settled_battles"] as Array).has(battle_id):
			return _replayed_result(doc, confirmed, stage_id)
		# 在最新存档上重新核对前置关卡（合并 / 替换后可能已不满足）
		var why := _eligible_in(doc, stage_id)
		if why != "":
			return {"abort": why}
		return _apply_win(doc, stage_id, battle_id, at, true)
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code)
		if out["retryable"]:
			_unsettled[battle_id] = stage_id
		else:
			# 不可重试（存档被替换、前置关卡不满足、更新版本只读）：本局结果作废
			_unsettled.erase(battle_id)
			_pending.erase(battle_id)
			_pending_order.erase(battle_id)
		return out
	_pending.erase(battle_id)
	_pending_order.erase(battle_id)
	_unsettled.erase(battle_id)
	_fill_outcome(out, res["result"])
	return out


func _fill_outcome(out: Dictionary, r: Dictionary) -> void:
	out["ok"] = true
	out["already_settled"] = bool(r.get("already", false))
	out["first_clear"] = bool(r.get("first_clear", false))
	out["mark_gained"] = bool(r.get("mark_gained", false))
	out["egg_marks"] = int(r.get("egg_marks", egg_marks()))
	var egg: Dictionary = r.get("egg", {})
	out["egg"] = EggRules.public_egg(egg, now_floor())
	out["source_id"] = str(r.get("source_id", out.get("source_id", "")))
	out["rewards"] = [{"source_id": out["source_id"], "mark": 1, "egg": out["egg"]}] if out["mark_gained"] else []


# 当前存档的 lineage（导入 / 新建存档时换新）；用于判断重新加载后是否仍是同一份进度
func _lineage() -> String:
	var v: Variant = store.data.get("lineage", "")
	return str(v) if v is String else ""


func has_unsettled() -> bool:
	return not _unsettled.is_empty()


func retry_unsettled() -> Array:
	var results: Array = []
	for bid in _unsettled.keys():
		var sid: String = str(_unsettled[bid])
		if (store.data.get("settled_battles", []) as Array).has(bid):
			_unsettled.erase(bid)
			continue
		results.append(_settle_verified(sid, str(bid)))
	return results


# 已写入成功、尚未在单人中心展示的印记 / 蛋奖励（存于存档 unannounced_rewards，刷新后仍在）。
# 取走即确认：写入"已展示"；写入失败时下次仍会展示（只会重复展示，不会重复发放）。
func take_unshown_rewards() -> Array:
	var ids: Array = (store.data.get("unannounced_rewards", []) as Array).duplicate()
	if ids.is_empty():
		return []
	var out: Array = []
	var now := now_floor()
	for rid in ids:
		var parsed: Dictionary = EggRules.parse_source(str(rid))
		out.append({"source_id": str(rid), "kind": str(parsed["kind"]), "stage_id": str(parsed["stage_id"]), "date": str(parsed["date"]), "slot": int(parsed["slot"]),
			"egg": EggRules.public_egg(EggRules.egg_for_source(store.data, str(rid)), now)})
	var ack := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["unannounced_rewards"]
		for rid in ids:
			list.erase(rid)
		return {}
	_commit(ack)
	return out


# 下一个能获得印记的挑战：未首通且可挑战的剧情关 → 当天未领取的每日挑战；都没有时返回 {}
func next_challenge() -> Dictionary:
	for sid in stage_ids():
		if stage_state(sid) == STAGE_AVAILABLE:
			return {"kind": KIND_STAGE, "id": sid, "name": content.stage_name(sid), "npc": content.npc_name(sid)}
	for ch in daily_challenges():
		var c: Dictionary = ch
		if not bool(c["claimed"]):
			return {"kind": KIND_DAILY, "id": str(c["id"]), "name": Loc.t(str(c["name_key"])), "npc": Loc.t(str(c["npc_name_key"]))}
	return {}


# ---------------------------------------------------------------- 孵蛋

func egg_marks() -> int:
	return int(store.data.get("egg_marks", 0))


func pity_remaining() -> int:
	return EggRules.pity_remaining(store.data, content)


func family_tier(family_id: String) -> String:
	return content.tier_of_family(family_id)


func incubator() -> Dictionary:
	var list := EggRules.incubating(store.data)
	if list.is_empty():
		return {}
	var inc: Variant = store.data.get("incubator_egg_id", null)
	var egg: Dictionary = list[0]
	for e in list:
		if inc is String and str((e as Dictionary)["egg_id"]) == str(inc):
			egg = e
	return EggRules.public_egg(egg, now_floor())


# 背包：等待放入孵化器的蛋，最多显示 BAG_VISIBLE 颗，其余保留在队列（hidden）
func bag(limit: int = EggRules.BAG_VISIBLE) -> Dictionary:
	var q := EggRules.queued(store.data)
	var now := now_floor()
	var shown: Array = []
	for i in mini(limit, q.size()):
		shown.append(EggRules.public_egg(q[i], now))
	return {"visible": shown, "hidden": maxi(0, q.size() - limit), "total": q.size()}


# 单人中心入口用的汇总：印记 x/3、孵化中剩余时间、可领取（可孵化）蛋数、背包蛋数、稀有保底、纪念标记
func egg_summary() -> Dictionary:
	var now := now_floor()
	var inc := incubator()
	var ready := 0
	for e in EggRules.incubating(store.data):
		if EggRules.remaining_sec(e, now) == 0:
			ready += 1
	var memorials := 0
	for e in EggRules.eggs_of(store.data):
		if EggRules.is_commemorative(e) and EggRules.is_hatched(e):
			memorials += 1
	return {
		"marks": egg_marks(),
		"marks_needed": EggRules.MARKS_PER_EGG,
		"incubating": inc,
		"ready": ready,
		"queued": EggRules.queued(store.data).size(),
		"pity_remaining": pity_remaining(),
		"memorials": memorials,
		"awards": int(store.data.get("egg_awards_count", 0)),
	}


func start_incubation(egg_id: String) -> Dictionary:
	var now := now_floor()
	var mutate := func(doc: Dictionary) -> Dictionary:
		var probe: Dictionary = EggRules.find_egg(doc, egg_id)
		if probe.is_empty():
			return {"abort": EggRules.ERR_EGG_UNKNOWN}
		if EggRules.is_started(probe):
			return {"abort": EggRules.ERR_EGG_STARTED}
		if not EggRules.incubating(doc).is_empty():
			return {"abort": EggRules.ERR_INCUBATOR_BUSY}
		return EggRules.start_incubation(doc, egg_id, now)
	var res := _commit(mutate)
	var code: String = str(res.get("error", ""))
	return {"ok": bool(res["ok"]), "error": code, "retryable": is_retryable(code)}


# 轻点孵化：同一事务写 hatched_at 并解锁进化线；已孵出 → already（不重复解锁、不写入）
func hatch_egg(egg_id: String) -> Dictionary:
	var now := now_floor()
	var mutate := func(doc: Dictionary) -> Dictionary:
		var probe: Dictionary = EggRules.find_egg(doc, egg_id)
		if probe.is_empty():
			return {"abort": EggRules.ERR_EGG_UNKNOWN}
		if EggRules.is_hatched(probe):
			return {"skip_write": true, "already": true, "family_id": str(probe.get("family_id", "")), "newly_unlocked": false}
		if not EggRules.is_started(probe):
			return {"abort": EggRules.ERR_EGG_NOT_STARTED}
		if EggRules.remaining_sec(probe, now) > 0:
			return {"abort": EggRules.ERR_EGG_NOT_READY}
		return EggRules.hatch(doc, egg_id, now)
	var res := _commit(mutate)
	var code: String = str(res.get("error", ""))
	var r: Dictionary = res.get("result", {})
	var fam: String = str(r.get("family_id", ""))
	return {"ok": bool(res["ok"]), "error": code, "retryable": is_retryable(code), "already": bool(r.get("already", false)),
		"family_id": fam, "form_id": content.stage1_form(fam) if fam != "" else "", "newly_unlocked": bool(r.get("newly_unlocked", false)),
		"commemorative": fam == "" and bool(res["ok"])}


# ---------------------------------------------------------------- 提示

func pending_tips() -> Array:
	var shown: Array = store.data.get("tips_shown", [])
	var out: Array = []
	if bool(store.data.get("legacy_v1", false)) and not shown.has(EggRules.TIP_EGG_RULES):
		out.append(EggRules.TIP_EGG_RULES)
	if int(store.data.get("egg_awards_count", 0)) > 0 and not shown.has(EggRules.TIP_INCUBATOR):
		out.append(EggRules.TIP_INCUBATOR)
	return out


func ack_tip(tip_id: String) -> Dictionary:
	if not EggRules.TIPS.has(tip_id) or (store.data.get("tips_shown", []) as Array).has(tip_id):
		return {"ok": true, "error": ""}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["tips_shown"]
		if list.has(tip_id):
			return {"skip_write": true}
		list.append(tip_id)
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- 每日挑战

func daily_unlocked() -> bool:
	return is_stage_cleared(content.daily_unlock_stage)


# 当前的每日日期（UTC，按回拨保护后的时间）
func daily_date() -> String:
	return EggRules.utc_date(now_floor())


# 下次换日（UTC 00:00）的 Unix 秒
func daily_reset_unix() -> int:
	return EggRules.next_utc_midnight(now_floor())


# 当天的 3 个挑战，附已领奖状态 claimed；未开放时返回 []
func daily_challenges() -> Array:
	if not daily_unlocked():
		return []
	var out: Array = []
	for ch in DailyRules.challenges(content, daily_date(), store.data.get("stage_clears", {})):
		var c: Dictionary = ch
		c["claimed"] = is_source_claimed(str(c["id"]))
		out.append(c)
	return out


func daily_challenge(source_id: String) -> Dictionary:
	for ch in daily_challenges():
		if str((ch as Dictionary)["id"]) == source_id:
			return ch
	return {}


# ---------------------------------------------------------------- 合作奖励（客户端侧）

# 房间准备时上报的资格（按本机进度）：剧情关前置都已首通；每日挑战已开放且是当天的挑战
func coop_eligible(stage_id: String) -> Dictionary:
	if not is_writer():
		return {"ok": false, "reason": SaveStore.ERR_OTHER_TAB, "first_clear": false}
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	if str(parsed["kind"]) == KIND_DAILY:
		if not daily_unlocked():
			return {"ok": false, "reason": ERR_DAILY_LOCKED, "first_clear": false}
		if daily_challenge(stage_id).is_empty():
			return {"ok": false, "reason": ERR_DAILY_EXPIRED, "first_clear": false}
		return {"ok": true, "reason": "", "first_clear": not is_source_claimed(stage_id)}
	if not content.has_stage(stage_id):
		return {"ok": false, "reason": ERR_UNKNOWN_STAGE, "first_clear": false}
	if not missing_requires(stage_id).is_empty():
		return {"ok": false, "reason": ERR_STAGE_LOCKED, "first_clear": false}
	return {"ok": true, "reason": "", "first_clear": not is_reward_claimed(stage_id)}


func _coop_id(v: Variant) -> String:
	return str(v) if v is String and EggRules.is_safe_id(str(v)) else ""


# 收到 start（含本席位 claim_token）后立即保存凭据：刷新 / 崩溃后可用它向服务端取回结果
func remember_coop_claim(info: Dictionary) -> Dictionary:
	var token: Variant = info.get("claim_token", "")
	if not (token is String and EggRules.is_claim_token(str(token))):
		return {"ok": false, "error": ERR_BAD_REQUEST}
	for p in store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == str(token):
			return {"ok": true, "error": ""}
	var entry := {"claim_token": str(token), "room_id": _coop_id(info.get("room_id", "")), "stage_id": _coop_field(info.get("stage_id", "")),
		"battle_id": _coop_id(info.get("battle_id", "")), "seat": _coop_id(info.get("seat", "")), "created_at_utc": EggRules.iso_utc(now_floor()), "settled": false}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for p in list:
			if str((p as Dictionary).get("claim_token", "")) == str(token):
				return {"skip_write": true}
		list.append(entry.duplicate())
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func _coop_field(v: Variant) -> String:
	if not v is String:
		return ""
	var s: String = str(v)
	return s if EggRules.is_source_id(s) or EggRules.is_safe_id(s) else ""


# 本机保存的合作领取凭据（启动时：settled = false 的向服务端 POST /api/coop/result 取回后 settle_coop；
# settled = true 的只需 POST /api/coop/ack，成功后 ack_coop_claim）。不含会话令牌 / 恢复票据。
func pending_coop_claims() -> Array:
	var out: Array = []
	for p in store.data.get("pending_coop_results", []):
		out.append((p as Dictionary).duplicate())
	return out


# 服务端确认已删除该席位的结果（或返回凭据无效 / 已过期）后，删除本地凭据
func ack_coop_claim(claim_token: String) -> Dictionary:
	var has := false
	for p in store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == claim_token:
			has = true
	if not has:
		return {"ok": true, "error": ""}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for i in range(list.size() - 1, -1, -1):
			if str((list[i] as Dictionary).get("claim_token", "")) == claim_token:
				list.remove_at(i)
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# 合作剧情（两名真人 + 两名 AI）结算：result 来自服务端 coop_result
#   {room_id, stage_id, battle_id, winner_team, seat, reason, finished_at_utc, eligible, claim_token?, forfeited? / disconnected?}
# 幂等键 player_id + battle_id（battle_id 记入 settled_battles；奖励源记入持久的 claimed_egg_sources，单人与合作同一源只计一次）。
# 发印记条件：winner_team == "A"、本席位不是断线判负、服务端 eligible == true、本机存档前置仍满足（在最新存档上复核）。
# 不发奖的结果也返回 ok（reason 说明原因），本地凭据标记已结算，房间客户端随后 ack。写入失败 → retryable，凭据保留。
# 返回 {ok, rewards: [{source_id, mark, egg}], error, retryable, already_settled, first_clear, mark_gained, egg_marks, egg, reason}
func settle_coop(result: Dictionary) -> Dictionary:
	var stage_id: String = _coop_field(result.get("stage_id", ""))
	var battle_id: String = _coop_id(result.get("battle_id", ""))
	var out := _settle_result(stage_id, battle_id)
	out["reason"] = ""
	if stage_id == "" or battle_id == "" or not result.get("winner_team", "") is String:
		out["error"] = ERR_BAD_REQUEST
		return out
	var parsed: Dictionary = EggRules.parse_source(stage_id)
	if str(parsed["kind"]) != KIND_DAILY and not content.has_stage(stage_id):
		out["error"] = ERR_UNKNOWN_STAGE
		return out
	var token: String = str(result.get("claim_token", "")) if result.get("claim_token", "") is String and EggRules.is_claim_token(str(result.get("claim_token", ""))) else ""
	var forfeited := false
	for key in ["forfeited", "disconnected", "seat_forfeited"]:
		if result.get(key, false) is bool and bool(result.get(key, false)):
			forfeited = true
	# 服务端结果（协议 v4）：本席位 reason 不是正常打完（knockout / time_limit）或 rewardable 为 false 时一律不发奖，
	# 防止断线 / 离开 / 队友判负的席位因 A 队获胜而领到印记
	var seat_reason: Variant = result.get("reason", "")
	if seat_reason is String and str(seat_reason) != "" and not (str(seat_reason) in ["knockout", "time_limit"]):
		forfeited = true
	if result.has("rewardable") and not (result["rewardable"] is bool and bool(result["rewardable"])):
		forfeited = true
	var won: bool = str(result["winner_team"]) == "A" and not forfeited
	var server_ok: bool = result.get("eligible", false) is bool and bool(result.get("eligible", false))
	var finished: Variant = result.get("finished_at_utc", "")
	var finished_unix: int = EggRules.unix_of(finished)
	var at: String = str(finished) if finished_unix >= 0 and finished_unix <= now_floor() + 86400 else EggRules.iso_utc(now_floor())
	# 每日挑战：只认结束时间所在 UTC 日（或跨零点开打的前一日）的挑战
	var daily_date_ok := true
	if str(parsed["kind"]) == KIND_DAILY:
		var ref_unix: int = finished_unix if finished_unix >= 0 else now_floor()
		daily_date_ok = str(parsed["date"]) == EggRules.utc_date(ref_unix) or str(parsed["date"]) == EggRules.utc_date(ref_unix - 86400)
	var confirmed: Dictionary = store.data
	var reason := ""
	if not server_ok and str(result["winner_team"]) == "A":
		reason = ERR_NOT_ELIGIBLE
	elif not won:
		reason = ERR_NOT_WON
	elif not server_ok:
		reason = ERR_NOT_ELIGIBLE
	elif not daily_date_ok:
		reason = ERR_DAILY_EXPIRED
	var pre_reason := reason
	var mutate := func(doc: Dictionary) -> Dictionary:
		var r: Dictionary
		var list: Array = doc["pending_coop_results"]
		var marked := false
		var touched := false
		for p in list:
			var pd: Dictionary = p
			if (token != "" and str(pd.get("claim_token", "")) == token) or (str(pd.get("battle_id", "")) == battle_id and battle_id != ""):
				if not bool(pd.get("settled", false)):
					touched = true
				pd["settled"] = true
				marked = true
		if not marked and token != "":
			touched = true
			list.append({"claim_token": token, "room_id": _coop_id(result.get("room_id", "")), "stage_id": stage_id, "battle_id": battle_id,
				"seat": _coop_id(result.get("seat", "")), "created_at_utc": at, "settled": true})
		if (doc["settled_battles"] as Array).has(battle_id):
			r = _replayed_result(doc, confirmed, stage_id)
			r["already"] = (confirmed.get("settled_battles", []) as Array).has(battle_id)
			r["reason"] = pre_reason
			if not touched and bool(r["already"]):
				r["skip_write"] = true
			return r
		var why := pre_reason
		if why == "":
			why = _eligible_in(doc, stage_id)
		r = _apply_win(doc, stage_id, battle_id, at, why == "")
		r["reason"] = why
		return r
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code)
		return out
	var r2: Dictionary = res["result"]
	_fill_outcome(out, r2)
	out["reason"] = str(r2.get("reason", reason))
	return out


# ---------------------------------------------------------------- 图鉴

func record_seen(form_ids: Array) -> Dictionary:
	var have := {}
	for fid in store.data.get("seen", []):
		have[str(fid)] = true
	var add: Array = []
	for raw in form_ids:
		var fid: String = content.map_form(str(raw))
		if content.has_form(fid) and not have.has(fid):
			have[fid] = true
			add.append(fid)
	if add.is_empty():
		return {"ok": true, "added": [], "error": ""}
	var mutate := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["seen"]
		for fid in add:
			if not list.has(fid):
				list.append(fid)
		return {}
	var res := _commit(mutate)
	if not bool(res["ok"]):
		for fid in add:
			if not _seen_backlog.has(fid):
				_seen_backlog.append(fid)
		return {"ok": false, "added": [], "error": str(res["error"])}
	return {"ok": true, "added": add, "error": ""}


# 进化线是否已"见过"：已解锁，或其任一形态在对战中出现过（未见过的进化线在编队页 / 关卡列表只显示剪影与 ???）
func is_family_known(family_id: String) -> bool:
	if is_family_unlocked(family_id):
		return true
	for fid in content.forms_of_family(family_id):
		if is_form_seen(str(fid)):
			return true
	return false


# 列表里显示的进化线名字：未见过的显示 ???
func family_display_name(family_id: String) -> String:
	return content.family_name(family_id) if is_family_known(family_id) else Loc.t("progress.dex.unknown_name")


func family_list_display(family_ids: Array) -> String:
	var names: Array[String] = []
	for fam in family_ids:
		names.append(family_display_name(str(fam)))
	return Loc.t("progress.list_sep").join(names)


func is_family_unlocked(family_id: String) -> bool:
	return (store.data.get("unlocked", []) as Array).has(family_id)


func is_form_seen(form_id: String) -> bool:
	return (store.data.get("seen", []) as Array).has(form_id) or _seen_backlog.has(form_id)


# 三态：所属进化线已解锁 → unlocked；对战中出现过 → seen；否则 unseen（未孵出的蛋不提前点亮）
func dex_state(form_id: String) -> String:
	if not content.has_form(form_id):
		return DEX_UNSEEN
	if is_family_unlocked(content.family_of(form_id)):
		return DEX_UNLOCKED
	return DEX_SEEN if is_form_seen(form_id) else DEX_UNSEEN


func dex_entries() -> Array:
	var out: Array = []
	for f in content.forms:
		var fd: Dictionary = f
		var fid: String = str(fd["id"])
		out.append({"id": fid, "dex": int(fd.get("dex", 0)), "family": str(fd.get("family_id", "")), "stage": int(fd.get("stage", 1)), "state": dex_state(fid)})
	return out


func dex_counts() -> Dictionary:
	var counts := {DEX_UNSEEN: 0, DEX_SEEN: 0, DEX_UNLOCKED: 0}
	for e in dex_entries():
		var st: String = str((e as Dictionary)["state"])
		counts[st] = int(counts[st]) + 1
	return counts


# 图鉴 / 编队里的"解锁方式"：初始进化线 "starter"；蛋池内的进化线 "egg"（孵蛋获得）；其余 ""
func unlock_source(family_id: String) -> String:
	if content.starter_families.has(family_id):
		return "starter"
	return str(content.reward_source.get(family_id, ""))


# ---------------------------------------------------------------- 编队

func unlocked_families() -> Array:
	return (store.data.get("unlocked", []) as Array).duplicate()


func team_choices() -> Array:
	var out: Array = []
	for fam in content.families:
		out.append({"family": fam, "form_id": content.stage1_form(fam), "unlocked": is_family_unlocked(fam), "source": unlock_source(fam)})
	return out


func get_team() -> Array:
	return (store.data.get("team", []) as Array).duplicate()


# 只允许 3 只、互不重复、所属进化线已解锁的阶段 1 形态（family id）
func validate_team(team: Array) -> String:
	if team.size() != ContentIndex.TEAM_SIZE:
		return "team_size"
	var seen := {}
	for raw in team:
		var fam: String = str(raw)
		if not content.has_family(fam):
			return "unknown_family"
		if seen.has(fam):
			return "duplicate"
		if not is_family_unlocked(fam):
			return "locked"
		seen[fam] = true
	return ""


func set_team(team: Array) -> Dictionary:
	var err := validate_team(team)
	if err != "":
		return {"ok": false, "error": err, "retryable": false}
	var next: Array = []
	for fam in team:
		next.append(str(fam))
	if next == get_team():
		return {"ok": true, "error": "", "retryable": false}
	var mutate := func(doc: Dictionary) -> Dictionary:
		doc["team"] = next.duplicate()
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res["error"]), "retryable": is_retryable(str(res["error"]))}


# ---------------------------------------------------------------- 设置与导出 / 导入

# 存档中明确保存过的设置字段（缺失的字段不会出现，导入时不会用默认值覆盖本机设置）
func get_settings() -> Dictionary:
	return (store.data.get("settings", {}) as Dictionary).duplicate()


# 设置随存档保存（导出 / 导入时一起带走）；只记录传入且合法的字段，没有变化时不写。
# app_main 应在本机设置变化（settings_store.changed）时调用：progress.update_settings(settings.to_dict())
func update_settings(settings: Dictionary) -> Dictionary:
	var next: Dictionary = get_settings()
	next.merge(SaveStore.sanitize_settings(settings), true)
	if next == get_settings():
		return {"ok": true, "error": ""}
	var mutate := func(doc: Dictionary) -> Dictionary:
		doc["settings"] = next.duplicate()
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func export_text() -> Dictionary:
	return store.export_text()


func preview_import(text: String) -> Dictionary:
	return store.preview_import(text)


# 确认覆盖后写入；本标签未结算的战斗作废（导入的存档是另一份进度）
func confirm_import() -> Dictionary:
	var res: Dictionary = store.confirm_import()
	if bool(res["ok"]):
		_pending.clear()
		_pending_order.clear()
		_unsettled.clear()
		_seen_backlog.clear()
		_mem_floor = -1
		_mem_floor_ms = 0
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func cancel_import() -> void:
	store.cancel_import()
