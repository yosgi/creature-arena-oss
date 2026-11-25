extends RefCounted

# 单人进度服务：随机 AI 挑战（三档难度、对局签发 / 恢复 / 放弃 / 结算，幂等）、孵蛋印记 / 品质分 / 蛋 / 孵化、
# 合作奖励结算、图鉴三态、编队限制、存档导出 / 导入。存储细节见 save_store.gd；孵蛋规则见 egg_rules.gd；
# 随机对手见 pve_rules.gd（data/pve_encounters.json）；内容见 content_index.gd（roster + data/egg_pools.json）。
#
# 对外接口（docs/v6_contract.md 第 5 节；app_main / 单人中心 / solo_session / 房间客户端使用）：
#   load_progress() -> {ok, notices}；poll(delta)
#   can_play_pve() -> bool；pve_difficulties() -> Array[String]；quality_of(difficulty) -> int
#   pending_win_quality() -> Array；egg_odds(quality_sum) -> {common, uncommon, rare}；next_egg_odds(difficulty) -> {common, uncommon, rare}
#   active_run() -> {} | {run_id, difficulty, template_id, started_at_utc, encounter, seq, seed}
#   begin_pve(difficulty) -> {ok, error, run_id, battle_id, difficulty, seed, encounter, player_team, resumed}
#   abandon_pve() -> {ok, error}
#   bind_battle(run_id, sim) -> bool            —— solo_session 构造本地 BattleSim 后登记
#   settle_pve(run_id, sim) -> {ok, error, retryable, won, already, mark_gained, egg_marks, pending_quality, quality, egg, source_id}
#   retry_save() / retry_unsettled() / has_unsettled() —— 写入失败后重试（已核验的结局，不需要再传 sim）
#   take_unshown_rewards() -> [{source_id, kind: "pve" | "coop", difficulty, quality, mark_gained, egg}]
#   pve_stats() -> {difficulty: {wins, losses, abandons}}
#   孵蛋：egg_summary / bag / incubator / start_incubation(egg_id) / hatch_egg(egg_id) / pity_remaining
#   合作（房间客户端调用，HTTP 由房间客户端发起）：
#     remember_coop_claim({room_id, battle_id, seat, difficulty, claim_token}) —— 收到 start 的 claim_token 后立即保存
#     settle_coop(coop_result + claim_token) -> {ok, error, retryable, won, already, mark_gained, egg_marks, pending_quality, quality, egg, source_id, reason, …}
#     pending_coop_claims() / ack_coop_claim(claim_token)
#   提示：pending_tips() / ack_tip(id)（规则变化说明、孵化器提示、AI 挑战改为难度随机）
#   record_seen(form_ids) / dex_state / dex_entries / team_choices / get_team / set_team / unlock_source / family_tier
#   update_settings(settings) / export_text / preview_import / confirm_import / cancel_import
# 结算规则：
# - 单人对局由 begin_pve 签发并先写盘（active_run + pve_run_seq）；run_id 与本地战斗核心实例绑定（bind_battle），
#   settle_pve 直接读该实例的 is_over / winner_team，UI 无法凭参数伪造胜利。刷新后 begin_pve 同难度恢复同一场（同种子 / 敌队）。
# - 幂等：只有存档里的 active_run.run_id 能结算；结算事务内清空 active_run、把 pve_settled_seq 设为该 seq；
#   seq <= pve_settled_seq 的对局永不再发奖。合作以 coop:<battle_id> 为奖励源，pending_coop_results[].settled + 服务端 ack 为准，
#   rewarded_run_ids 兜底。
# - 顺序：在副本上记录结果（含待展示奖励）→ 写主存档 → 读回校验 → 写备份 → 才返回结果（UI 只在此后展示印记 / 蛋）。
# - 可重试的写入失败：记入待重试列表（同一 run_id 重试只发一次）；租约模式下暂时失去写者身份（other_tab_active）也保留待重试，
#   重新成为写者时自动补结算。
# 时间：存储一律 UTC；孵化剩余时间按 now_floor = max(本机时间, 存档时间下限)，本机时间回拨不会让已孵好的蛋
# 变回未完成；异常前跳只记录（time_anomalies），不删除蛋、不扣奖励。纯离线单人依赖设备时间，不当作可信资产。

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const WriterLock := preload("res://scripts/progress/writer_lock.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
# 随机对手生成（docs/v6_contract.md 第 2 节）：运行时加载，脚本缺失 / 未就绪时 begin_pve 返回 no_encounter（测试可注入替身）
const PVE_RULES_PATH := "res://scripts/progress/pve_rules.gd"

signal changed()
signal notice(kind: String)

const DEX_UNSEEN := "unseen"
const DEX_SEEN := "seen"
const DEX_UNLOCKED := "unlocked"
const KIND_PVE := EggRules.KIND_PVE
const KIND_COOP := EggRules.KIND_COOP
const MAX_SETTLED_MEMO := 64

# 对局 / 结算 / 编队错误码（UI：progress.save.error.<code> 或 progress.team.error.<code>）
const ERR_BAD_DIFFICULTY := "bad_difficulty"
const ERR_NO_ENCOUNTER := "no_encounter"
const ERR_SAVE_FAILED := "save_failed"
const ERR_UNKNOWN_BATTLE := "unknown_battle"
const ERR_NOT_VERIFIED := "not_verified"
const ERR_NOT_FINISHED := "not_finished"
const ERR_RUN_CLOSED := "run_closed"          # 这一场已被放弃 / 已由其他页面结束或替换（不可重试）
const ERR_NOT_WON := "not_won"
const ERR_NOT_REWARDABLE := "not_rewardable"  # 合作：A 队赢但本席位不是正常打完 / 服务端判定不发奖
const ERR_BAD_REQUEST := "bad_request"
# 合作凭据收件箱：只读标签页（另一页持有写锁）不能写存档，把凭据写进单独的槽位键；写者标签页合并进存档后删除槽位。
# 键与存档同在 localStorage（存档本身也含 pending_coop_results），不扩大令牌暴露面；导出不含收件箱。
const COOP_INBOX_PREFIX := "creature_arena.coop_inbox."
const COOP_INBOX_SLOTS := 16
const COOP_INBOX_POLL_SECONDS := 3.0
const ERR_UNSETTLED_PENDING := "unsettled_pending"  # 已核验的结局还没写盘成功：先重试保存，不能恢复 / 放弃 / 换难度
const SETTLE_ERRORS: Array[String] = [ERR_BAD_DIFFICULTY, ERR_NO_ENCOUNTER, ERR_SAVE_FAILED, ERR_UNKNOWN_BATTLE, ERR_NOT_VERIFIED, ERR_NOT_FINISHED, ERR_RUN_CLOSED, ERR_NOT_WON, ERR_NOT_REWARDABLE, ERR_BAD_REQUEST]
const TEAM_ERRORS: Array[String] = ["team_size", "unknown_family", "duplicate", "locked", "outside_adventure"]
# 可以"稍后重试"的写入错误
const RETRYABLE_ERRORS: Array[String] = ["unavailable", "write_failed", "quota_exceeded", "verify_failed", "backup_failed", "write_conflict"]
# 合作结果中视为"正常打完"的席位结束原因
const COOP_REWARD_REASONS: Array[String] = ["knockout", "time_limit"]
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
# 避免下限停在未来、孵化长时间冻结
const CLOCK_REBASE_SEC := 86400
const REBASE_RETRY_MS := 30000

var content = null
var store = null
var notices: Array[String] = []        # 待 UI 展示的提示（kind），展示后 clear_notices()
var _pending: Dictionary = {}          # run_id -> {difficulty, sim: WeakRef 或 null}：本标签已签发 / 恢复、尚未成功结算
var _unsettled: Dictionary = {}        # run_id -> {won, difficulty}：已核验的结局，写入失败，等待重试
var _settled_memo: Dictionary = {}     # run_id -> 本次运行内已成功结算的结果（重复调用 settle_pve 返回 already）
var _settled_order: Array = []
var _coop_attempted: Dictionary = {}   # battle_id -> true：合作结算写入失败过（重试时识别本标签未确认的写入）
var _seen_backlog: Array = []          # 写入失败时暂存的"已遇见"，随下一次成功写入落盘
# bind_battle 只接受这些脚本的实例（默认只有本地战斗核心 battle_sim.gd；测试替身需显式加入）
var accepted_sim_scripts: Array = [BattleSim]
# 随机对手：pve_rules 为脚本（静态接口 run_seed / pick / load_data），pve_data 为 load_data 的 data；测试可直接注入
var pve_rules = null
var pve_data: Dictionary = {}
var _pve_rules_tried := false
var _pve_data_tried := false
var _encounter_cache: Dictionary = {}  # "run_id:template_id" -> encounter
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


# An isolated playtest session starts with every route and never opens the player save.
static func create_developer() -> RefCounted:
	var index = ContentIndex.load_default()
	index.developer_mode = true
	var svc := new(Backends.MemoryBackend.new(), index)
	svc.load_progress()
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = Array(index.families)
		doc["team"] = index.starter_families.slice(0, ContentIndex.TEAM_SIZE)
		return {})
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
			if store.backend != null and store.backend.has_method("set_exclusive_cache"):
				store.backend.set_exclusive_cache(false)
			_push_notice(NOTICE_OTHER_TAB)
			return false
	return is_writer()


func is_waiting_for_other_tab() -> bool:
	return lock_state == WriterLock.WAITING


# 只有写者能开始随机挑战（非写者打完也无法结算），且存档必须可写
func can_play_pve() -> bool:
	return is_writer() and can_save() and get_team().size() == ContentIndex.TEAM_SIZE


# 新档选择一只初始伙伴，并一次发放五颗可立即孵化的入门蛋。
func choose_starter(family_id: String) -> Dictionary:
	if not content.starter_families.has(family_id) or content.automatic_unlocks.has(family_id):
		return {"ok": false, "error": "unknown_family"}
	var at: String = EggRules.iso_utc(now_floor())
	var mutate := func(doc: Dictionary) -> Dictionary:
		if not (doc.get("unlocked", []) as Array).is_empty() or not (doc.get("eggs", []) as Array).is_empty():
			return {"abort": "already_started"}
		doc["unlocked"] = [family_id]
		doc["team"] = [family_id]
		doc["online_team"] = [family_id]
		var pid: String = str(doc["player_id"])
		var rng := EggRules.DigestRng.new(pid + ":starter_eggs")
		var reserved := {}
		reserved[family_id] = true
		for tier in ["rare", "common", "common", "common", "common"]:
			var choices: Array = []
			for fam in content.adventure_families_from(content.egg_tier_families(tier)):
				if not reserved.has(str(fam)):
					choices.append(str(fam))
			if choices.is_empty():
				return {"abort": "no_encounter"}
			var fam: String = str(choices[EggRules.pick_index(rng.next_unit(), choices.size())])
			reserved[fam] = true
			var seq: int = (doc["eggs"] as Array).size()
			(doc["eggs"] as Array).append({"egg_id": EggRules.egg_id_for(pid, seq), "seq": seq,
				"source_reward_id": "stage:starter_bonus_%d:first_clear" % seq, "tier": tier,
				"family_id": fam, "commemorative": false, "duration_sec": int(content.egg_tier_hatch_sec(tier)),
				"awarded_at_utc": at, "started_at_utc": null, "ready_at_utc": null, "hatched_at_utc": null})
		doc["egg_awards_count"] = 5
		return {}
	var res := _commit(mutate)
	return {"ok": bool(res["ok"]), "error": str(res.get("error", ""))}


func can_import() -> bool:
	return not content.developer_mode and is_writer() and can_save()


# keep_battles：重新成为写者时保留本标签已签发 / 待重试的对局（P-7：租约短暂丢失后仍能结算与重试）
func load_progress(keep_battles: bool = false) -> Dictionary:
	if store.backend != null and store.backend.has_method("set_exclusive_cache"):
		store.backend.set_exclusive_cache(false)
	# 重新加载存档：内存里的时间下限以新存档为准（避免旧标签停在未来的下限把已平移的计时再推一次）
	_mem_floor = -1
	_mem_floor_ms = 0
	_seen_saved_floor = -1
	_last_wall = -1
	_last_ticks = -1
	if not keep_battles:
		_pending.clear()
		_unsettled.clear()
		_coop_attempted.clear()
		_settled_memo.clear()
		_settled_order.clear()
		_seen_backlog.clear()
	_encounter_cache.clear()
	_readonly_timer = 0.0
	if lock != null:
		lock.start()
	lock_state = _effective_state()
	# 只有 Web Locks / 桌面的唯一写者才是"独占写者"；租约软锁下仍按多写者处理（备份 + 回滚都失败时不报成功）
	store.exclusive_writer = is_writer() and not is_soft_protection()
	# 非写者只读加载：不探测、不修复、不写任何键
	var res: Dictionary = store.load_save(not is_writer())
	if store.backend != null and store.backend.has_method("set_exclusive_cache"):
		store.backend.set_exclusive_cache(store.exclusive_writer)
	notices.clear()
	for kind in store.notices:
		_push_notice(str(kind))
	if lock_state == WriterLock.WAITING:
		_push_notice(NOTICE_OTHER_TAB)
	if is_soft_protection():
		_push_notice(NOTICE_NO_PROTECTION)
	_maybe_rebase_clock()
	_drain_inbox()
	changed.emit()
	return res


# 每帧（或定时）调用：轮询单写者锁。成为写者时重新加载存档（另一页的最新进度）再允许写，并补结算本标签待重试的对局；
# 非写者每隔几秒只读刷新一次，界面跟上写者页面的进度。写者顺带维护时间下限。返回状态是否变化。
func poll(delta: float = 0.0) -> bool:
	if lock == null:
		return false
	var st: String = _effective_state()
	if st != lock_state:
		var was_writer := is_writer()
		lock_state = st
		store.exclusive_writer = is_writer() and not is_soft_protection()
		if store.backend != null and store.backend.has_method("set_exclusive_cache"):
			store.backend.set_exclusive_cache(store.exclusive_writer)
		if is_writer() and not was_writer:
			load_progress(true)
			if not _unsettled.is_empty():
				retry_unsettled()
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
	_inbox_timer += delta
	if _inbox_timer >= COOP_INBOX_POLL_SECONDS:
		_inbox_timer = 0.0
		_drain_inbox()
	return false


func data() -> Dictionary:
	return store.data


func save_ok() -> bool:
	return str(store.last_error) == ""


func can_save() -> bool:
	return bool(store.writable)


func can_export() -> bool:
	return not content.developer_mode and store.can_export()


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


# 失败后重试：先重试待结算的对局，再写一次当前状态
func retry_save() -> Dictionary:
	var results := retry_unsettled()
	for r in results:
		if not bool((r as Dictionary)["ok"]) and bool((r as Dictionary).get("retryable", false)):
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


# 孵化使用的"现在"：max(本机时间, 存档时间下限, 本次运行见过的最大时间)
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


# ---------------------------------------------------------------- 随机 AI 挑战：难度与概率

func pve_difficulties() -> Array[String]:
	return EggRules.DIFFICULTIES.duplicate()


func quality_of(difficulty: String) -> int:
	return EggRules.quality_of(difficulty)


# 已计入当前 0/3 进度的各场品质分（长度 = egg_marks）
func pending_win_quality() -> Array:
	return EggRules.pending_quality_of(store.data).duplicate()


# 三场品质分之和对应的稀有度概率（来自 data/egg_pools.json quality_weights；不含保底 / 空池循环）
func egg_odds(quality_sum: int) -> Dictionary:
	return EggRules.odds_for(content, quality_sum)


# 若下一场以该难度获胜：凑满 3 场时的概率；不足 3 场时按"剩余场次都以该难度获胜"估算
func next_egg_odds(difficulty: String) -> Dictionary:
	var pending: Array = pending_win_quality()
	var left: int = maxi(1, EggRules.MARKS_PER_EGG - pending.size())
	return egg_odds(EggRules.quality_sum(pending) + quality_of(difficulty) * left)


func pve_stats() -> Dictionary:
	var out := {}
	var stats: Variant = store.data.get("pve_stats", {})
	for d in EggRules.DIFFICULTIES:
		var e: Variant = (stats as Dictionary).get(d, {}) if stats is Dictionary else {}
		out[d] = {
			"wins": int((e as Dictionary).get("wins", 0)) if e is Dictionary else 0,
			"losses": int((e as Dictionary).get("losses", 0)) if e is Dictionary else 0,
			"abandons": int((e as Dictionary).get("abandons", 0)) if e is Dictionary else 0,
		}
	return out


# ---------------------------------------------------------------- 随机 AI 挑战：对手生成（PveRules）

func _rules():
	if pve_rules == null and not _pve_rules_tried:
		_pve_rules_tried = true
		if ResourceLoader.exists(PVE_RULES_PATH):
			pve_rules = load(PVE_RULES_PATH)
	return pve_rules


func _encounters() -> Dictionary:
	if pve_data.is_empty() and not _pve_data_tried:
		_pve_data_tried = true
		var r = _rules()
		if r != null:
			var res: Variant = r.load_data()
			if res is Dictionary and bool((res as Dictionary).get("ok", false)) and (res as Dictionary).get("data") is Dictionary:
				pve_data = (res as Dictionary)["data"]
				if content.developer_mode and pve_data.get("procedural") is Dictionary:
					pve_data["procedural"]["adventure_roster"] = Array(content.families)
	return pve_data


# 对局种子：SHA-256("pve:<player_id>:<seq>")（PveRules.run_seed）；与存档里的 seed 文本相同，但不依赖 JSON 数字精度
func _run_seed(player_id: String, seq: int) -> int:
	var r = _rules()
	return int(r.run_seed(player_id, seq)) if r != null else 0


# 存档里的种子文本（签发时写入）；缺失 / 损坏时按 player_id + seq 重新推导（同一公式，结果相同）
func _seed_of(run: Dictionary) -> int:
	var t: String = str(run.get("seed", ""))
	if t != "" and t.is_valid_int():
		return int(t)
	return _run_seed(str(store.data.get("player_id", "")), int(run.get("seq", 0)))


# 按 active_run 重建本场对手（PveRules.pick 是确定性的）：依次以 ""、各同难度模板为 avoid 重抽，直到模板与签发时一致；
# 内容更新导致原模板不存在时，回落为不避开任何模板的抽取（只在内容版本变化时发生）
func _encounter_for(run: Dictionary) -> Dictionary:
	var r = _rules()
	var pdata := _encounters()
	if r == null or pdata.is_empty():
		return {}
	var rid: String = str(run.get("run_id", ""))
	var want: String = str(run.get("template_id", ""))
	var key := "%s:%s" % [rid, want]
	if _encounter_cache.has(key):
		return (_encounter_cache[key] as Dictionary).duplicate(true)
	var packed := str(run.get("encounter_json", ""))
	if packed != "":
		var saved: Variant = JSON.parse_string(packed)
		if saved is Dictionary and str(saved.get("template_id", "")) == want \
				and str(saved.get("difficulty", "")) == str(run.get("difficulty", "")):
			var solo: Variant = saved.get("solo", {})
			if solo is Dictionary and (solo as Dictionary).get("team", null) is Array \
					and ((solo as Dictionary)["team"] as Array).size() == 3 \
					and content.adventure_families_from(solo["team"]).size() == 3:
				_encounter_cache[key] = (saved as Dictionary).duplicate(true)
				return (saved as Dictionary).duplicate(true)
	var d: String = str(run.get("difficulty", ""))
	var seed_value: int = _seed_of(run)
	# 签发时记下的模板仍在（同难度、单人可用）：直接按模板重建，不靠重抽碰运气（内容更新改了权重 / 增删模板也不换对手）
	if want != "" and r.has_method("candidates") and r.has_method("encounter_for_template"):
		for t in r.candidates(pdata, d, "solo"):
			if t is Dictionary and str((t as Dictionary).get("id", "")) == want:
				var direct: Variant = r.encounter_for_template(pdata, t, "solo", seed_value)
				if direct is Dictionary and not (direct as Dictionary).is_empty():
					_encounter_cache[key] = (direct as Dictionary).duplicate(true)
					return (direct as Dictionary).duplicate(true)
	var avoid_list: Array = [""]
	var templates: Variant = pdata.get("templates", [])
	if templates is Array:
		for t in templates:
			if t is Dictionary and str((t as Dictionary).get("difficulty", "")) == d:
				avoid_list.append(str((t as Dictionary).get("id", "")))
	var found: Dictionary = {}
	for avoid in avoid_list:
		var enc: Variant = r.pick(pdata, d, "solo", seed_value, str(avoid))
		if enc is Dictionary and not (enc as Dictionary).is_empty():
			if found.is_empty():
				found = enc
			if want == "" or str((enc as Dictionary).get("template_id", "")) == want:
				found = enc
				break
	_encounter_cache[key] = found.duplicate(true)
	return found.duplicate(true)


# ---------------------------------------------------------------- 随机 AI 挑战：签发 / 恢复 / 放弃

func _active_run_raw() -> Dictionary:
	var v: Variant = store.data.get("active_run", null)
	return v if v is Dictionary else {}


# 进行中的单人对局（刷新后仍在）：空或 {run_id, difficulty, template_id, started_at_utc, encounter, seq, seed}
func active_run() -> Dictionary:
	var run := _active_run_raw()
	if run.is_empty():
		return {}
	return {"run_id": str(run["run_id"]), "difficulty": str(run["difficulty"]), "template_id": str(run["template_id"]),
		"started_at_utc": str(run["started_at_utc"]), "encounter": _encounter_for(run), "seq": int(run["seq"]), "seed": _seed_of(run)}


func _begin_result(run: Dictionary, encounter: Dictionary, resumed: bool) -> Dictionary:
	var rid: String = str(run["run_id"])
	return {"ok": true, "error": "", "run_id": rid, "battle_id": rid, "difficulty": str(run["difficulty"]), "seed": _seed_of(run),
		"encounter": encounter, "player_team": get_team(), "resumed": resumed}


# 登记本标签可结算的对局（恢复时清掉旧的实例绑定：同一场可用新的战斗核心重新开打）
func _register(run: Dictionary) -> void:
	_pending[str(run["run_id"])] = {"difficulty": str(run["difficulty"]), "sim": null}


# 在存档副本上把进行中的对局记为放弃（不发奖）
static func _abandon_in(doc: Dictionary) -> void:
	var ar: Variant = doc.get("active_run", null)
	if not ar is Dictionary:
		return
	var run: Dictionary = ar
	doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run.get("seq", 0)))
	doc["active_run"] = null
	_bump_stat(doc, str(run.get("difficulty", "")), "abandons")


static func _bump_stat(doc: Dictionary, difficulty: String, field: String) -> void:
	if not EggRules.is_difficulty(difficulty):
		return
	if not doc.get("pve_stats") is Dictionary:
		doc["pve_stats"] = {}
	var stats: Dictionary = doc["pve_stats"]
	if not stats.get(difficulty) is Dictionary:
		stats[difficulty] = {"wins": 0, "losses": 0, "abandons": 0}
	var e: Dictionary = stats[difficulty]
	e[field] = int(e.get(field, 0)) + 1


# 开始（或恢复）一场随机挑战。同难度已有进行中的一场 → 原样返回（resumed）；其他难度的 → 记为放弃后签发新的。
# 新签发：seq = pve_run_seq + 1、run_id 随机、seed = PveRules.run_seed(player_id, seq)、避开该难度上一场模板；先写盘再返回。
func begin_pve(difficulty: String) -> Dictionary:
	var fail := func(code: String) -> Dictionary:
		return {"ok": false, "error": code, "run_id": "", "battle_id": "", "difficulty": difficulty, "seed": 0, "encounter": {}, "player_team": get_team(), "resumed": false}
	if not is_writer():
		return fail.call(SaveStore.ERR_OTHER_TAB)
	if not EggRules.is_difficulty(difficulty):
		return fail.call(ERR_BAD_DIFFICULTY)
	var r = _rules()
	var pdata := _encounters()
	if r == null or pdata.is_empty():
		return fail.call(ERR_NO_ENCOUNTER)
	if get_team().size() != ContentIndex.TEAM_SIZE:
		return fail.call("team_size")
	if not _flush_unsettled():
		return fail.call(ERR_UNSETTLED_PENDING)
	var cur := _active_run_raw()
	if not cur.is_empty() and str(cur["difficulty"]) == difficulty:
		var enc := _encounter_for(cur)
		if not enc.is_empty():
			_register(cur)
			return _begin_result(cur, enc, true)
	var new_run_id: String = store.new_id()
	var started: String = EggRules.iso_utc(now_floor())
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("difficulty", "")) == difficulty and not _encounter_for(ar).is_empty():
			# 合并进来的同难度对局（另一页刚签发）：恢复它
			return {"skip_write": true, "run": (ar as Dictionary).duplicate(true), "resumed": true}
		_abandon_in(doc)
		var seq: int = int(doc.get("pve_run_seq", 0)) + 1
		var pid: String = str(doc.get("player_id", ""))
		var seed_value: int = int(r.run_seed(pid, seq))
		var last: Dictionary = doc["last_template"]
		var enc: Variant = r.pick(pdata, difficulty, "solo", seed_value, str(last.get(difficulty, "")))
		if not enc is Dictionary or (enc as Dictionary).is_empty():
			return {"abort": ERR_NO_ENCOUNTER}
		var tid: String = str((enc as Dictionary).get("template_id", ""))
		var run := {"run_id": new_run_id, "seq": seq, "difficulty": difficulty, "seed": str(seed_value), "template_id": tid, "started_at_utc": started}
		if pdata.has("procedural"):
			run["encounter_json"] = JSON.stringify(enc)
		doc["active_run"] = run
		doc["pve_run_seq"] = seq
		if EggRules.is_safe_id(tid):
			last[difficulty] = tid
		return {"run": run.duplicate(true), "resumed": false, "encounter": (enc as Dictionary).duplicate(true)}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		if code == SaveStore.ERR_OTHER_TAB or code == ERR_NO_ENCOUNTER:
			return fail.call(code)
		var out: Dictionary = fail.call(ERR_SAVE_FAILED)
		out["save_error"] = code
		out["retryable"] = is_retryable(code)
		return out
	var rr: Dictionary = res["result"]
	var run_out: Dictionary = rr["run"]
	var enc_out: Dictionary = rr["encounter"] if rr.has("encounter") else _encounter_for(run_out)
	_encounter_cache["%s:%s" % [str(run_out["run_id"]), str(run_out["template_id"])]] = enc_out.duplicate(true)
	# 换难度时被放弃的旧对局不能再结算
	for rid in _pending.keys():
		if str(rid) != str(run_out["run_id"]) and not _unsettled.has(rid):
			_pending.erase(rid)
	_register(run_out)
	return _begin_result(run_out, enc_out, bool(rr.get("resumed", false)))


# 放弃进行中的一场（不发奖；abandons +1）
func abandon_pve() -> Dictionary:
	if not is_writer():
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB}
	if not _flush_unsettled():
		return {"ok": false, "error": ERR_UNSETTLED_PENDING}
	var rid: String = str(_active_run_raw().get("run_id", ""))
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		if not doc.get("active_run", null) is Dictionary:
			return {"skip_write": true}
		_abandon_in(doc)
		return {})
	if bool(res["ok"]) and rid != "":
		_pending.erase(rid)
		_unsettled.erase(rid)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# ---------------------------------------------------------------- 随机 AI 挑战：结算

# 登记本局的本地战斗核心实例（每次签发 / 恢复只能登记一次）；settle_pve 只认这个实例的结局
func bind_battle(run_id: String, sim: Object) -> bool:
	if not _pending.has(run_id) or sim == null or not accepted_sim_scripts.has(sim.get_script()):
		return false
	var entry: Dictionary = _pending[run_id]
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


func _settle_result(run_id: String, difficulty: String) -> Dictionary:
	return {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "mark_gained": false, "egg_marks": egg_marks(),
		"pending_quality": pending_win_quality(), "quality": quality_of(difficulty) if EggRules.is_difficulty(difficulty) else 0, "egg": {},
		"source_id": EggRules.pve_source(run_id) if run_id != "" else "", "kind": KIND_PVE, "difficulty": difficulty, "run_id": run_id, "battle_id": run_id,
		"already_settled": false, "dex_form": "", "dex_complete": false, "rewards": []}


# 结算一场随机挑战：胜负以 bind_battle 登记的本地战斗核心为准；失败也清空 active_run（losses +1）。
# 写盘失败 retryable: true，保留待重试（retry_unsettled / retry_save），重试只发一次。
func settle_pve(run_id: String, sim: Object) -> Dictionary:
	var diff: String = str((_pending.get(run_id, {}) as Dictionary).get("difficulty", "")) if _pending.get(run_id, null) is Dictionary else ""
	var out := _settle_result(run_id, diff)
	if run_id == "":
		out["error"] = ERR_BAD_REQUEST
		return out
	if _settled_memo.has(run_id):
		var memo: Dictionary = (_settled_memo[run_id] as Dictionary).duplicate(true)
		memo["already"] = true
		memo["already_settled"] = true
		memo["mark_gained"] = false
		memo["dex_form"] = ""
		memo["dex_complete"] = false
		memo["rewards"] = []
		return memo
	var entry: Variant = _pending.get(run_id, null)
	if not entry is Dictionary:
		var src := EggRules.pve_source(run_id)
		if EggRules.is_rewarded(store.data, src):
			# 刷新前已结算的胜利：只报告，不重复发放
			_fill_already(out, store.data, src)
			return out
		out["error"] = ERR_UNKNOWN_BATTLE
		return out
	var ref: Variant = (entry as Dictionary)["sim"]
	if not ref is WeakRef or (ref as WeakRef).get_ref() != sim or sim == null:
		out["error"] = ERR_NOT_VERIFIED
		return out
	if not ("is_over" in sim) or not bool(sim.get("is_over")):
		out["error"] = ERR_NOT_FINISHED
		return out
	return _settle_verified(run_id, is_player_win(sim), diff)


func _fill_already(out: Dictionary, doc: Dictionary, src: String) -> void:
	var diffs: Variant = doc.get("rewarded_difficulty", {})
	var d: String = str((diffs as Dictionary).get(src, out.get("difficulty", ""))) if diffs is Dictionary else str(out.get("difficulty", ""))
	var reward := _pve_reward_record(doc, src)
	out["ok"] = true
	out["won"] = bool(reward.get("won", true))
	out["already"] = true
	out["already_settled"] = true
	out["difficulty"] = d
	out["quality"] = quality_of(d) if out["won"] else 0
	out["egg"] = EggRules.public_egg(EggRules.egg_for_source(doc, src), now_floor())


static func _pve_reward_record(doc: Dictionary, source: String) -> Dictionary:
	return (doc.get("rewarded_pve_results", {}) as Dictionary).get(source, {})


func _reveal_dex_entry(doc: Dictionary, source: String) -> String:
	var known := {}
	for fid in doc["seen"] + _seen_backlog:
		known[fid] = true
	for family in doc["unlocked"]:
		for fid in content.forms_of_family(family):
			known[fid] = true
	var missing: Array[String] = []
	for form in content.forms:
		var id: String = form["id"]
		if not known.has(id):
			missing.append(id)
	if missing.is_empty():
		return ""
	var rng := EggRules.DigestRng.new("%s:dex:%s" % [doc["player_id"], source])
	var revealed := missing[EggRules.pick_index(rng.next_unit(), missing.size())]
	(doc["seen"] as Array).append(revealed)
	return revealed


# 已核验的结局 → 写入结算（在最新存档上：只有 active_run 能结算；本标签上一次未确认的写入已落盘时补报结果）
func _settle_verified(run_id: String, won: bool, difficulty: String) -> Dictionary:
	var out := _settle_result(run_id, difficulty)
	out["won"] = won
	var src := EggRules.pve_source(run_id)
	var at: String = EggRules.iso_utc(now_floor())
	var confirmed: Dictionary = store.data
	# 本标签之前尝试写过这一场（写入失败待重试）：存储里若已有它的奖励，那是本标签未确认的写入，补报一次
	var attempted: bool = _unsettled.has(run_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("run_id", "")) == run_id:
			var run: Dictionary = ar
			var d: String = str(run["difficulty"])
			doc["active_run"] = null
			doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run["seq"]))
			_bump_stat(doc, d, "wins" if won else "losses")
			var encounter := _encounter_for(run)
			var solo: Variant = encounter.get("solo", {})
			var opponents: Array = (solo as Dictionary).get("team", []) if solo is Dictionary else []
			var aw: Dictionary = EggRules.award_win(doc, src, d, content, at, opponents, won)
			var dex_form := ""
			if bool(aw["gained"]):
				dex_form = _reveal_dex_entry(doc, src)
				(doc["rewarded_pve_results"] as Dictionary)[src] = {"won": won, "dex_form": dex_form}
				var show: Array = doc["unannounced_rewards"]
				if not show.has(src):
					show.append(src)
			return {"won": won, "difficulty": d, "mark_gained": bool(aw["gained"]), "egg_marks": int(aw["egg_marks"]),
				"dex_form": dex_form, "dex_complete": dex_form.is_empty(),
				"pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
		if EggRules.is_rewarded(doc, src):
			# 已发过奖：本标签上一次写入已落盘但未确认 → 这次补报（只展示一次）；否则为重复结算（含另一页已结算）
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var result := _pve_reward_record(doc, src)
			var recorded_win := bool(result.get("won", true))
			var dex_form := str(result.get("dex_form", ""))
			var r := {"won": recorded_win, "difficulty": dd, "already": not ours, "mark_gained": ours, "egg_marks": int(doc.get("egg_marks", 0)),
				"dex_form": dex_form if ours else "", "dex_complete": ours and not result.is_empty() and dex_form.is_empty(),
				"pending_quality": EggRules.pending_quality_of(doc).duplicate(), "quality": quality_of(dd) if recorded_win else 0, "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours:
				r["skip_write"] = true
			return r
		if not won:
			# 失败局：这一场已不在进行中（已记过 / 已放弃 / 被替换）——无需再记
			return {"skip_write": true, "won": false, "difficulty": difficulty}
		return {"abort": ERR_RUN_CLOSED}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		if out["retryable"]:
			_unsettled[run_id] = {"won": won, "difficulty": difficulty}
		else:
			# 不可重试（这一场已关闭、存档被替换、更新版本只读）：本局结果作废
			_unsettled.erase(run_id)
			_pending.erase(run_id)
		return out
	_pending.erase(run_id)
	_unsettled.erase(run_id)
	var r2: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r2.get("won", won))
	out["already"] = bool(r2.get("already", false))
	out["already_settled"] = out["already"]
	out["difficulty"] = str(r2.get("difficulty", difficulty))
	out["quality"] = int(r2.get("quality", quality_of(str(out["difficulty"]))))
	out["mark_gained"] = bool(r2.get("mark_gained", false))
	out["egg_marks"] = int(r2.get("egg_marks", egg_marks()))
	out["pending_quality"] = (r2.get("pending_quality", pending_win_quality()) as Array).duplicate()
	var egg: Dictionary = r2.get("egg", {})
	out["egg"] = EggRules.public_egg(egg, now_floor())
	out["dex_form"] = str(r2.get("dex_form", ""))
	out["dex_complete"] = bool(r2.get("dex_complete", false))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"], "dex_form": out["dex_form"]}] if out["mark_gained"] else []
	_remember_settled(run_id, out)
	return out


func _remember_settled(run_id: String, out: Dictionary) -> void:
	_settled_memo[run_id] = out.duplicate(true)
	_settled_order.append(run_id)
	while _settled_order.size() > MAX_SETTLED_MEMO:
		_settled_memo.erase(_settled_order.pop_front())


func has_unsettled() -> bool:
	return not _unsettled.is_empty()


# 有写盘失败、待重试的已核验结局时先重试；仍有未写入的返回 false。
# 否则恢复同一场再打一次、放弃或换难度都会改写 / 丢掉已核验的胜负（契约 v6 第 5 节：重试只发一次，结局以绑定的 sim 为准）。
func _flush_unsettled() -> bool:
	if _unsettled.is_empty():
		return true
	retry_unsettled()
	return _unsettled.is_empty()


func retry_unsettled() -> Array:
	var results: Array = []
	for rid in _unsettled.keys():
		var u: Dictionary = _unsettled[rid]
		results.append(_settle_verified(str(rid), bool(u["won"]), str(u["difficulty"])))
	return results


# 已写入成功、尚未在单人中心展示的印记 / 蛋奖励（存于存档 unannounced_rewards，刷新后仍在）。
# 取走即确认：写入"已展示"；写入失败时下次仍会展示（只会重复展示，不会重复发放）。
func take_unshown_rewards() -> Array:
	var ids: Array = (store.data.get("unannounced_rewards", []) as Array).duplicate()
	if ids.is_empty():
		return []
	var out: Array = []
	var now := now_floor()
	var diffs: Variant = store.data.get("rewarded_difficulty", {})
	for rid in ids:
		var parsed: Dictionary = EggRules.parse_source(str(rid))
		var d: String = str((diffs as Dictionary).get(str(rid), "")) if diffs is Dictionary else ""
		var result := _pve_reward_record(store.data, str(rid))
		var won := bool(result.get("won", true))
		out.append({"source_id": str(rid), "kind": str(parsed["kind"]), "difficulty": d, "won": won,
			"quality": quality_of(d) if won else 0, "mark_gained": true, "dex_form": str(result.get("dex_form", "")),
			"dex_complete": not result.is_empty() and str(result.get("dex_form", "")) == "",
			"egg": EggRules.public_egg(EggRules.egg_for_source(store.data, str(rid)), now)})
	acknowledge_rewards(ids)
	return out


func acknowledge_rewards(ids: Array) -> void:
	_commit(func(doc: Dictionary) -> Dictionary:
		var pending: Array = doc["unannounced_rewards"]
		for id in ids:
			pending.erase(id)
		return {})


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


# 背包：所有未孵化的蛋，最多显示 BAG_VISIBLE 颗，其余保留在队列（hidden）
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
	var ready: int = EggRules.queued(store.data).size()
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
		"pending_quality": pending_win_quality(),
		"quality_sum": EggRules.quality_sum(pending_win_quality()),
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
		return EggRules.hatch(doc, egg_id, now)
	var res := _commit(mutate)
	var code: String = str(res.get("error", ""))
	var r: Dictionary = res.get("result", {})
	var fam: String = str(r.get("family_id", ""))
	return {"ok": bool(res["ok"]), "error": code, "retryable": is_retryable(code), "already": bool(r.get("already", false)),
		"family_id": fam, "form_id": content.team_form(fam) if fam != "" else "", "newly_unlocked": bool(r.get("newly_unlocked", false)),
		"commemorative": fam == "" and bool(res["ok"])}


# ---------------------------------------------------------------- 提示

func pending_tips() -> Array:
	var shown: Array = store.data.get("tips_shown", [])
	var out: Array = []
	if bool(store.data.get("legacy_v1", false)) and not shown.has(EggRules.TIP_EGG_RULES):
		out.append(EggRules.TIP_EGG_RULES)
	if bool(store.data.get("legacy_v2", false)) and not shown.has(EggRules.TIP_PVE_INTRO):
		out.append(EggRules.TIP_PVE_INTRO)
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


# ---------------------------------------------------------------- 合作奖励（客户端侧）

func _coop_id(v: Variant) -> String:
	return str(v) if v is String and EggRules.is_safe_id(str(v)) else ""


# 收到 start（含本席位 claim_token）后立即保存凭据：刷新 / 崩溃后可用它向服务端取回结果。
# info：{room_id, battle_id, seat, difficulty, claim_token}（会话令牌 / 恢复票据等其他字段一律忽略）
var coop_inbox_imported := 0   # 写者从收件箱补存的凭据累计条数（app_main 据此触发补领）
var _inbox_timer := 0.0


func remember_coop_claim(info: Dictionary) -> Dictionary:
	var token: Variant = info.get("claim_token", "")
	if not (token is String and EggRules.is_claim_token(str(token))):
		return {"ok": false, "error": ERR_BAD_REQUEST}
	if not is_writer():
		# 只读标签页：交给持有写锁的标签页保存（本页关闭后凭据也不丢）
		var boxed := _inbox_write(info)
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB, "inboxed": boxed}
	for p in store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == str(token):
			return {"ok": true, "error": ""}
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": str(token), "room_id": _coop_id(info.get("room_id", "")), "stage_id": "", "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else "", "created_at_utc": EggRules.iso_utc(now_floor()), "settled": false}
	var res := _commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for p in list:
			if str((p as Dictionary).get("claim_token", "")) == str(token):
				return {"skip_write": true}
		list.append(entry.duplicate())
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func _inbox_key(i: int) -> String:
	return "%s%d" % [COOP_INBOX_PREFIX, i]


# 写入收件箱：按令牌哈希选起始槽位，线性探测空槽；已有同一令牌视为成功
func _inbox_write(info: Dictionary) -> bool:
	var backend = store.backend
	if backend == null:
		return false
	var token := str(info.get("claim_token", ""))
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": token, "room_id": _coop_id(info.get("room_id", "")), "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else ""}
	var start: int = absi(token.hash()) % COOP_INBOX_SLOTS
	for k in COOP_INBOX_SLOTS:
		var key := _inbox_key((start + k) % COOP_INBOX_SLOTS)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)):
			return false
		var text: String = str(r.get("text", ""))
		if text.contains(token):
			return true
		if text == "":
			return str(backend.write(key, JSON.stringify(entry))) == ""
	return false


# 写者：把收件箱里的凭据并入存档（remember_coop_claim 幂等），成功后删除槽位；返回补存条数
func _drain_inbox() -> int:
	var backend = store.backend
	if backend == null or not is_writer() or not store.writable:
		return 0
	var n := 0
	for i in COOP_INBOX_SLOTS:
		var key := _inbox_key(i)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)) or str(r.get("text", "")) == "":
			continue
		var parsed: Variant = JSON.parse_string(str(r.get("text", "")))
		if not parsed is Dictionary or not EggRules.is_claim_token(str((parsed as Dictionary).get("claim_token", ""))):
			backend.remove(key)
			continue
		if bool(remember_coop_claim(parsed as Dictionary).get("ok", false)):
			backend.remove(key)
			n += 1
	if n > 0:
		coop_inbox_imported += n
	return n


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


# 合作随机挑战（两名真人 + 两名 AI）结算：result 为服务端 coop_result（协议 v5）加本席位 claim_token
#   {room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable, finished_at_utc, claim_token}
# 只在 winner_team == "A"、reason ∈ {knockout, time_limit}、rewardable == true 时发奖（另有 forfeited / disconnected 标记一律不发）；
# 品质分取 result.difficulty（非法 → 不发奖，reason bad_difficulty）。奖励源 coop:<battle_id>（每个玩家自己的存档，席位隐含）。
# 幂等：本地凭据已标记 settled 或该源已发过奖 → already；不发奖的结果也返回 ok（reason 说明原因），凭据标记已结算，房间客户端随后 ack。
# 写入失败 → retryable，凭据保留。
# 返回 {ok, error, retryable, won, already, already_settled, mark_gained, egg_marks, pending_quality, quality, egg, source_id, reason, difficulty, kind, rewards}
func settle_coop(result: Dictionary) -> Dictionary:
	var battle_id: String = _coop_id(result.get("battle_id", ""))
	var diff_raw: Variant = result.get("difficulty", "")
	var difficulty: String = str(diff_raw) if EggRules.is_difficulty(diff_raw) else ""
	var src: String = EggRules.coop_source(battle_id) if battle_id != "" else ""
	var out := {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "already_settled": false, "mark_gained": false,
		"egg_marks": egg_marks(), "pending_quality": pending_win_quality(), "quality": quality_of(difficulty), "egg": {}, "source_id": src,
		"reason": "", "difficulty": difficulty, "kind": KIND_COOP, "rewards": [], "battle_id": battle_id, "first_clear": false}
	if battle_id == "" or not result.get("winner_team", "") is String:
		out["error"] = ERR_BAD_REQUEST
		return out
	var token: String = str(result.get("claim_token", "")) if result.get("claim_token", "") is String and EggRules.is_claim_token(str(result.get("claim_token", ""))) else ""
	var forfeited := false
	for key in ["forfeited", "disconnected", "seat_forfeited"]:
		if result.get(key, false) is bool and bool(result.get(key, false)):
			forfeited = true
	var seat_reason: Variant = result.get("reason", "")
	var rewardable: bool = result.get("rewardable", false) is bool and bool(result.get("rewardable", false))
	var won: bool = str(result["winner_team"]) == "A"
	var reason := ""
	if not won:
		reason = ERR_NOT_WON
	elif forfeited or not rewardable or not (seat_reason is String and COOP_REWARD_REASONS.has(str(seat_reason))):
		reason = ERR_NOT_REWARDABLE
	elif difficulty == "":
		reason = ERR_BAD_DIFFICULTY
	var finished: Variant = result.get("finished_at_utc", "")
	var finished_unix: int = EggRules.unix_of(finished)
	var at: String = str(finished) if finished_unix >= 0 and finished_unix <= now_floor() + 86400 else EggRules.iso_utc(now_floor())
	var confirmed: Dictionary = store.data
	var attempted: bool = _coop_attempted.has(battle_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		var matched := false
		var was_settled := false
		var touched := false
		for p in list:
			var pd: Dictionary = p
			if (token != "" and str(pd.get("claim_token", "")) == token) or str(pd.get("battle_id", "")) == battle_id:
				matched = true
				if bool(pd.get("settled", false)):
					was_settled = true
				else:
					touched = true
				pd["settled"] = true
				if str(pd.get("battle_id", "")) == "":
					pd["battle_id"] = battle_id
				if str(pd.get("difficulty", "")) == "" and difficulty != "":
					pd["difficulty"] = difficulty
		if not matched and token != "":
			touched = true
			list.append({"claim_token": token, "room_id": _coop_id(result.get("room_id", "")), "stage_id": "", "battle_id": battle_id,
				"seat": _coop_id(result.get("seat", "")), "difficulty": difficulty, "created_at_utc": at, "settled": true})
		if EggRules.is_rewarded(doc, src):
			# 已发过奖：本标签上一次写入已落盘但未确认 → 补报一次；否则为重复结算（重连 / 再次取回结果）
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var r := {"won": true, "already": not ours, "mark_gained": ours, "difficulty": dd, "quality": quality_of(dd), "reason": "",
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours and not touched:
				r["skip_write"] = true
			return r
		if was_settled:
			# 凭据早已结算（之前的结果不发奖，或奖励记录已滚出最近 256 条）：不再发奖
			var r2 := {"won": won and reason == "", "already": true, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r2["skip_write"] = true
			return r2
		if reason != "":
			var r3 := {"won": won and reason == "", "already": false, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r3["skip_write"] = true
			return r3
		var aw: Dictionary = EggRules.award_win(doc, src, difficulty, content, at)
		if bool(aw["gained"]):
			var show: Array = doc["unannounced_rewards"]
			if not show.has(src):
				show.append(src)
		return {"won": true, "already": false, "mark_gained": bool(aw["gained"]), "difficulty": difficulty, "reason": "",
			"egg_marks": int(aw["egg_marks"]), "pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
	var res := _commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		out["reason"] = reason
		if out["retryable"]:
			_coop_attempted[battle_id] = true
		return out
	_coop_attempted.erase(battle_id)
	var r4: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r4.get("won", false))
	out["already"] = bool(r4.get("already", false))
	out["already_settled"] = out["already"]
	out["mark_gained"] = bool(r4.get("mark_gained", false))
	out["difficulty"] = str(r4.get("difficulty", difficulty))
	out["quality"] = quality_of(str(out["difficulty"]))
	out["egg_marks"] = int(r4.get("egg_marks", egg_marks()))
	out["pending_quality"] = (r4.get("pending_quality", pending_win_quality()) as Array).duplicate()
	out["egg"] = EggRules.public_egg(r4.get("egg", {}), now_floor())
	out["reason"] = str(r4.get("reason", reason))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"]}] if out["mark_gained"] else []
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
	if content.evolution_routes.has(family_id):
		return is_form_seen(content.team_form(family_id))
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
	for route in content.evolution_routes:
		if is_family_unlocked(str(route)) and content.forms_of_family(str(route)).has(form_id):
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
		out.append({"family": fam, "form_id": content.team_form(fam), "unlocked": is_family_unlocked(fam), "source": unlock_source(fam)})
	return out


func get_team() -> Array:
	var saved: Array = store.data.get("team", [])
	return SaveStore.repair_team(saved, content.adventure_families_from(unlocked_families()), content)


func get_online_team() -> Array:
	var saved: Array = store.data.get("online_team", store.data.get("team", []))
	return SaveStore.repair_team(saved, content.adventure_families_from(unlocked_families()), content)


# 只允许 3 只、互不重复、所属进化线已解锁的阶段 1 形态（family id）
func validate_team(team: Array, adventure_only: bool = false) -> String:
	if team.size() != ContentIndex.TEAM_SIZE:
		return "team_size"
	var seen := {}
	for raw in team:
		var fam: String = str(raw)
		if not content.has_family(fam):
			return "unknown_family"
		if adventure_only and not content.adventure_allows(fam):
			return "outside_adventure"
		if seen.has(fam):
			return "duplicate"
		if not is_family_unlocked(fam):
			return "locked"
		seen[fam] = true
	return ""


func set_team(team: Array) -> Dictionary:
	return _set_saved_team("team", team)


func set_online_team(team: Array) -> Dictionary:
	return _set_saved_team("online_team", team)


func _set_saved_team(key: String, team: Array) -> Dictionary:
	var err := validate_team(team, true)
	if err != "":
		return {"ok": false, "error": err, "retryable": false}
	var next: Array = []
	for fam in team:
		next.append(str(fam))
	if next == (store.data.get(key, []) as Array):
		return {"ok": true, "error": "", "retryable": false}
	var mutate := func(doc: Dictionary) -> Dictionary:
		doc[key] = next.duplicate()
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
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	return store.export_text()


func preview_import(text: String) -> Dictionary:
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	return store.preview_import(text)


# 确认覆盖后写入；本标签未结算的对局作废（导入的存档是另一份进度，其 active_run 以导入内容为准）
func confirm_import() -> Dictionary:
	if content.developer_mode:
		return {"ok": false, "error": SaveStore.ERR_UNAVAILABLE}
	var res: Dictionary = store.confirm_import()
	if bool(res["ok"]):
		_pending.clear()
		_unsettled.clear()
		_settled_memo.clear()
		_settled_order.clear()
		_seen_backlog.clear()
		_encounter_cache.clear()
		_mem_floor = -1
		_mem_floor_ms = 0
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func cancel_import() -> void:
	store.cancel_import()
