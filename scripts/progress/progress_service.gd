extends RefCounted

# 单人进度服务：关卡解锁链、战斗结算（幂等）、图鉴三态、编队限制、存档导出 / 导入。
# 存储细节见 save_store.gd；内容见 content_index.gd 与 data/npc_stages.json。
#
# 对外接口（app_main / 单人中心 / solo_session 使用）：
#   load_progress() -> {ok, notices}
#   begin_stage(stage_id) -> {ok, error, battle_id, stage_id, opponent_team, profile, tactics_enabled, player_team, power}
#   bind_battle(battle_id, sim) -> bool            —— solo_session 构造本地 BattleSim 后登记（每个 battle_id 只能登记一次）
#   settle(stage_id, battle_id, sim) -> {ok, rewards: [family], already_settled, first_clear, error, retryable}
#   retry_save() / has_unsettled()                  —— 写入失败后重试（已核验的胜利，不需要再传 sim）
#   take_unshown_rewards() -> [{stage_id, families}] —— 已写入但尚未展示的首通奖励（持久化，刷新后仍在）；取走即确认
#   record_seen(form_ids) -> {ok, added, error}
#   stage_state / stage_info / dex_state / dex_entries / team_choices / get_team / set_team
#   update_settings(settings) —— app_main 在本机设置变化时调用，随存档保存并随导出带走
#   export_text / preview_import / confirm_import / cancel_import
# 结算规则：
# - battle_id 只由 begin_stage 签发（内存），且必须与 bind_battle 登记的本地战斗核心实例绑定；
#   settle 直接读该实例的 is_over / winner_team（winner），UI 无法凭参数伪造胜利或凭空发放奖励。刷新后旧 battle_id 失效。
# - battle_id 已在 settled_battles、或该关首通奖励已在 claimed_rewards → 不重复发放。
# - 写入时在最新存档上重新核对前置关卡；存档已被其他标签替换（导入了别的谱系）→ 放弃本局结果（save_replaced，提示刷新）。
# - 顺序：在副本上记录结果（含待展示奖励）→ 写主存档 → 读回校验 → 写备份 → 才返回 rewards（UI 只在此后展示奖励）。
# - 可重试的写入失败：记入待重试列表（同一 battle_id 重试，不会重复发放）；不可重试的错误（RETRYABLE_ERRORS 之外）不提示重试。

const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const WriterLock := preload("res://scripts/progress/writer_lock.gd")

signal changed()
signal notice(kind: String)

const MAX_PENDING_BATTLES := 32
const DEX_UNSEEN := "unseen"
const DEX_SEEN := "seen"
const DEX_UNLOCKED := "unlocked"
const STAGE_LOCKED := "locked"
const STAGE_AVAILABLE := "available"
const STAGE_CLEARED := "cleared"

# 结算 / 编队错误码（UI：progress.save.error.<code> 或 progress.team.error.<code>）
const ERR_STAGE_LOCKED := "stage_locked"
const ERR_UNKNOWN_STAGE := "unknown_stage"
const ERR_UNKNOWN_BATTLE := "unknown_battle"
const ERR_NOT_VERIFIED := "not_verified"
const ERR_NOT_WON := "not_won"
const ERR_BAD_REQUEST := "bad_request"
const SETTLE_ERRORS: Array[String] = [ERR_STAGE_LOCKED, ERR_UNKNOWN_STAGE, ERR_UNKNOWN_BATTLE, ERR_NOT_VERIFIED, ERR_NOT_WON, ERR_BAD_REQUEST]
const TEAM_ERRORS: Array[String] = ["team_size", "unknown_family", "duplicate", "locked"]
# 可以"稍后重试"的写入错误
const RETRYABLE_ERRORS: Array[String] = ["unavailable", "write_failed", "quota_exceeded", "verify_failed", "backup_failed", "write_conflict"]
# 单写者状态提示（progress.notice.<kind>）
const NOTICE_OTHER_TAB := "other_tab_active"
const NOTICE_NO_PROTECTION := "no_tab_protection"
const SERVICE_NOTICES: Array[String] = [NOTICE_OTHER_TAB, NOTICE_NO_PROTECTION]
const READONLY_REFRESH_SECONDS := 3.0

var content = null
var store = null
var notices: Array[String] = []        # 待 UI 展示的提示（kind），展示后 clear_notices()
var _pending: Dictionary = {}          # battle_id -> {stage_id, sim: WeakRef 或 null}：本标签已开战、尚未成功结算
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


func load_progress() -> Dictionary:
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
	notices.clear()
	for kind in store.notices:
		_push_notice(str(kind))
	if lock_state == WriterLock.WAITING:
		_push_notice(NOTICE_OTHER_TAB)
	if is_soft_protection():
		_push_notice(NOTICE_NO_PROTECTION)
	changed.emit()
	return res


# 每帧（或定时）调用：轮询单写者锁。成为写者时重新加载存档（另一页的最新进度）再允许写；
# 非写者每隔几秒只读刷新一次，界面跟上写者页面的进度。返回状态是否变化。
func poll(delta: float = 0.0) -> bool:
	if lock == null:
		return false
	var st: String = _effective_state()
	if st != lock_state:
		var was_writer := is_writer()
		lock_state = st
		store.exclusive_writer = is_writer() and not is_soft_protection()
		if is_writer() and not was_writer:
			load_progress()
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


# 所有写入的统一入口：附带暂存的"已遇见"，并处理合并 / 替换 / 失败提示
func _commit(mutator: Callable, allow_merge: bool = true, abort_on_replace: bool = false) -> Dictionary:
	var backlog: Array = _seen_backlog.duplicate()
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
		if added and bool(r.get("skip_write", false)):
			r.erase("skip_write")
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


func is_reward_claimed(stage_id: String) -> bool:
	return (store.data.get("claimed_rewards", []) as Array).has(ContentIndex.reward_id(stage_id))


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
		"reward_families": content.stage_reward_families(stage_id),
		"reward_claimed": is_reward_claimed(stage_id),
	}


# 开战：签发 battle_id（128 位随机 hex），返回对手队伍与战术画像
func begin_stage(stage_id: String) -> Dictionary:
	if not is_writer():
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB}
	if not content.has_stage(stage_id):
		return {"ok": false, "error": ERR_UNKNOWN_STAGE}
	if stage_state(stage_id) == STAGE_LOCKED:
		return {"ok": false, "error": ERR_STAGE_LOCKED}
	var bid: String = store.new_id()
	_pending[bid] = {"stage_id": stage_id, "sim": null}
	_pending_order.append(bid)
	while _pending_order.size() > MAX_PENDING_BATTLES:
		var old: String = str(_pending_order.pop_front())
		if not _unsettled.has(old):
			_pending.erase(old)
	return {
		"ok": true,
		"error": "",
		"battle_id": bid,
		"stage_id": stage_id,
		"opponent_team": content.stage_team(stage_id),
		"profile": content.stage_profile(stage_id),
		"tactics_enabled": content.stage_tactics_enabled(stage_id),
		"player_team": get_team(),
		"power": content.stage_power(stage_id),
	}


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
	return {"ok": false, "rewards": [], "already_settled": false, "first_clear": false, "error": "", "retryable": false, "stage_id": stage_id, "battle_id": battle_id}


# 已核验的玩家胜利 → 写入结算
func _settle_verified(stage_id: String, battle_id: String) -> Dictionary:
	var out := _settle_result(stage_id, battle_id)
	var reward_families: Array = content.stage_reward_families(stage_id)
	var requires: Array = content.stage_requires(stage_id)
	var rid: String = ContentIndex.reward_id(stage_id)
	var at: String = store.now_iso()
	var confirmed: Dictionary = store.data
	var mutate := func(doc: Dictionary) -> Dictionary:
		var settled: Array = doc["settled_battles"]
		var clears: Dictionary = doc["stage_clears"]
		if settled.has(battle_id):
			# battle_id 只由本标签签发：存储里已有它，说明本标签上一次结算已落盘但未确认。
			# 按本标签最近一次确认的状态补算奖励，保证"写入成功后展示且只展示一次"。
			var granted_before: Array = []
			if not (confirmed.get("claimed_rewards", []) as Array).has(rid) and (doc["claimed_rewards"] as Array).has(rid):
				for fam in reward_families:
					if not (confirmed.get("unlocked", []) as Array).has(fam):
						granted_before.append(fam)
			return {"already": false, "rewards": granted_before, "first_clear": not (confirmed.get("stage_clears", {}) as Dictionary).has(stage_id)}
		# 在最新存档上重新核对前置关卡（合并 / 替换后可能已不满足）
		for req in requires:
			if not clears.has(req):
				return {"abort": ERR_STAGE_LOCKED}
		settled.append(battle_id)
		var first := false
		if not clears.has(stage_id):
			clears[stage_id] = {"first_clear_at": at}
			first = true
		var granted: Array = []
		var claimed: Array = doc["claimed_rewards"]
		if not claimed.has(rid):
			claimed.append(rid)
			var unlocked: Array = doc["unlocked"]
			for fam in reward_families:
				if not unlocked.has(fam):
					unlocked.append(fam)
					granted.append(fam)
			if not granted.is_empty():
				(doc["unannounced_rewards"] as Array).append(rid)
		return {"already": false, "rewards": granted, "first_clear": first}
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
	var r: Dictionary = res["result"]
	out["ok"] = true
	out["already_settled"] = bool(r.get("already", false))
	out["rewards"] = r.get("rewards", [])
	out["first_clear"] = bool(r.get("first_clear", false))
	return out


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


# 已写入成功、尚未在单人中心展示的首通奖励（存于存档 unannounced_rewards，刷新后仍在）。
# 取走即确认：写入"已展示"；写入失败时下次仍会展示（只会重复展示，不会重复发放）。
func take_unshown_rewards() -> Array:
	var ids: Array = (store.data.get("unannounced_rewards", []) as Array).duplicate()
	if ids.is_empty():
		return []
	var out: Array = []
	for rid in ids:
		var sid: String = SaveStore._reward_stage(str(rid))
		out.append({"stage_id": sid, "families": content.stage_reward_families(sid)})
	var ack := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["unannounced_rewards"]
		for rid in ids:
			list.erase(rid)
		return {}
	_commit(ack)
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


# 三态：所属进化线已解锁 → unlocked；对战中出现过 → seen；否则 unseen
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


# 图鉴详情里的"解锁方式"：起始进化线返回 "starter"，否则返回奖励它的关卡 id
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
		notices.erase(SaveStore.NOTICE_SAVE_FAILED)
		changed.emit()
	else:
		_push_notice(SaveStore.NOTICE_SAVE_FAILED)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


func cancel_import() -> void:
	store.cancel_import()
