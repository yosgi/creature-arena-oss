extends RefCounted

# 单人存档（docs/progression_2v2_contract.md 第 2 节）：格式、校验、迁移、写入顺序、损坏回退、多标签合并、导出 / 导入。
#
# 存档文档（JSON，键名固定；契约字段之外另有 3 个内部字段，见下）：
#   {format: "creature-arena-save", schema_version: 1, player_id: 32 位 hex, revision: 整数,
#    updated_at: "YYYY-MM-DDTHH:MM:SSZ"（UTC）, unlocked: [family], seen: [form],
#    stage_clears: {stage_id: {first_clear_at: UTC}}, claimed_rewards: ["stage:<id>:first_clear"],
#    settled_battles: [最近 64 个 battle_id], team: [3 个 family], settings: {language?, sfx_volume?, muted?},
#    lineage: 32 位 hex（存档谱系：导入时轮换；谱系不同的两份存档不合并）,
#    write_id: 32 位 hex（每次写入随机生成：识别"同 revision 的他人写入"与"本标签未确认的写入"）,
#    unannounced_rewards: [奖励源 id]（已写入但尚未在单人中心展示的印记 / 蛋奖励，刷新后仍会展示）}
# schema_version 2（docs/v5_contract.md 第 4 节，孵蛋）在 v1 全部字段之外新增：
#   egg_marks: 0..2, egg_awards_count: 整数, rare_drought: 整数,
#   eggs: [{egg_id, seq, source_reward_id, tier, family_id（纪念蛋为 ""）, commemorative, duration_sec,
#           awarded_at_utc, started_at_utc|null, ready_at_utc|null, hatched_at_utc|null}],
#   claimed_egg_sources: [奖励源 id]（持久完整集合，不截断）, incubator_egg_id: egg_id|null,
#   time_floor_utc: UTC（最新可信时间下限，防回拨）, time_anomalies: [{kind, at_utc, delta_sec}]（时钟异常记录，不惩罚）,
#   pending_coop_results: [{claim_token, room_id, stage_id, battle_id, seat, created_at_utc, settled}]
#     （合作结算凭据；不含房间会话令牌 / 恢复票据，领取成功后删除）,
#   tips_shown: [提示 id], legacy_v1: bool（由 v1 升级而来：首次加载说明规则变化）。
# v1 → v2：保留全部 v1 字段与解锁；已有首通不补印记（claimed_egg_sources 为空，首通资格看 stage_clears）。
# schema_version 3（docs/v6_contract.md 第 4 节，随机 AI 挑战）在 v2 全部字段之外新增：
#   pending_win_quality: [0..2]（长度恒等于 egg_marks）, pve_run_seq: 已签发的单人对局序号, pve_settled_seq: 已结算的最大序号
#   （seq <= pve_settled_seq 的对局永不再发奖）, active_run: {run_id, seq, difficulty, seed（十进制字符串）, template_id,
#   started_at_utc} | null, last_template: {difficulty: template_id}, rewarded_run_ids: [最近 256 个 pve:<run_id> / coop:<battle_id>],
#   pve_stats: {difficulty: {wins, losses, abandons}}；内部字段 rewarded_difficulty: {source_id: difficulty}
#   （多标签合并重放胜场时取品质分）、legacy_v2: bool（由 v1 / v2 升级而来：首次进入提示 pve_intro）。
#   pending_coop_results 每条另有 difficulty。
# v2 → v3：保留印记、蛋、计时、保底、解锁、队伍、已遇见；pending_win_quality 补 egg_marks 个 0；stage_clears、claimed_rewards、
#   claimed_egg_sources、settled_battles 原样保留为历史（不再用于资格 / 奖励）；旧待展示奖励清空；pve_* 置 0、active_run null。
# 主键 MAIN_KEY，备份 BACKUP_KEY（最近一次校验通过的副本）。
# 序列化走白名单字段：房间会话令牌、恢复票据等任何额外字段都不可能进入存档或导出文件。
#
# 写入（transact）：
#   读存储中的主存档 → 若它是其他标签写的较新内容（revision 更高，或 revision 相同但 write_id 不是本标签最近确认的那次）
#   则合并（同 lineage：集合取并集，team / settings 取较新）或替换（lineage 不同）；若是本标签上次未确认的写入则直接以它为准
#   → 内存是从未落盘的新档而主存档缺失 / 损坏时，先看备份：备份有效则以备份为准（绝不用新档覆盖有效备份）
#   → 在副本上执行修改 → 序列化 → 写主键 → 读回校验（文本一致 + 解析 + 字段校验 + revision 相等）
#   → 写备份前读备份：若有其他写入者在本次读取之后提交（备份 revision 更高且 write_id 不同），把它并入后重做本事务
#   → 写备份并读回 → 才更新内存并返回成功。
#   失败处理：主键写入 / 读回失败 → 尝试把主键回滚为写入前的原文，返回错误，内存保持上次确认状态；
#   备份失败 → 回滚主键并返回错误；回滚也失败时主存档已是新内容，视为已提交（更新内存、返回成功并附 backup_failed 警告）。
# 读取（load_save）：主存档有效 → 用它（备份落后则补写）；主存档损坏 / 缺失但备份有效 → 用备份并提示 restored_from_backup；
#   备份读不出（存储错误）→ 只读，不重置；两者都坏 → 原文隔离到 CORRUPT_KEY（隔离写入并读回成功后才）提示 reset_corrupt 并开新档；
#   都不存在 → 新档（若有旧版选队预览数据则做 v0→v1 迁移）。schema_version 比本客户端新 → 只读，不覆盖、不导出。
# 时间：存储一律 UTC（带 Z），时钟可注入。

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")

const FORMAT := "creature-arena-save"
const EXPORT_FORMAT := "creature-arena-save-export"
const SCHEMA_VERSION := 3
const MAIN_KEY := "creature_arena.save.v1"
const BACKUP_KEY := "creature_arena.save.v1.backup"
const CORRUPT_KEY := "creature_arena.save.v1.corrupt"
const PROBE_KEY := "creature_arena.save.probe"
# roster 预览阶段（v0）的数据：只有一支队伍与设置
const LEGACY_TEAM_KEY := "creature_arena.solo_team"
const LEGACY_TEAM_PATH := "user://solo_team.json"
const LEGACY_SETTINGS_KEY := "creature_arena.settings"
const MAX_SETTLED := 64
const MAX_ID_LENGTH := 64
const MAX_IMPORT_BYTES := 1024 * 1024   # 奖励源 / 蛋记录随游玩天数增长（不截断），上限放宽到 1 MB
const MAX_TRANSACT_ATTEMPTS := 3
const UNKNOWN_TIME := "1970-01-01T00:00:00Z"
const MAX_DOC_DEPTH := 8            # 存档 / 导入 JSON 的最大嵌套层数（正常存档为 3 层）
const MAX_QUARANTINE_ENTRIES := 4
const DOC_KEYS: Array[String] = ["format", "schema_version", "player_id", "lineage", "write_id", "revision", "updated_at", "unlocked", "seen", "stage_clears", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team", "settings",
	"egg_marks", "egg_awards_count", "eggs", "claimed_egg_sources", "incubator_egg_id", "rare_drought", "time_floor_utc", "time_anomalies", "pending_coop_results", "tips_shown", "legacy_v1",
	"pending_win_quality", "pending_encounter_families", "pve_run_seq", "pve_settled_seq", "active_run", "last_template", "rewarded_run_ids", "rewarded_difficulty", "rewarded_pve_results", "pve_stats", "legacy_v2"]
const EGG_KEYS: Array[String] = ["egg_id", "seq", "source_reward_id", "tier", "family_id", "commemorative", "duration_sec", "awarded_at_utc", "started_at_utc", "ready_at_utc", "hatched_at_utc"]
const COOP_KEYS: Array[String] = ["claim_token", "room_id", "stage_id", "battle_id", "seat", "difficulty", "created_at_utc", "settled"]
const ACTIVE_RUN_KEYS: Array[String] = ["run_id", "seq", "difficulty", "seed", "template_id", "started_at_utc", "encounter_json"]
const STAT_KEYS: Array[String] = ["wins", "losses", "abandons"]
const ANOMALY_KEYS: Array[String] = ["kind", "at_utc", "delta_sec"]

# 提示类型（UI 经 progress.notice.<kind> 取文案）
const NOTICE_RESTORED := "restored_from_backup"
const NOTICE_RESET := "reset_corrupt"
const NOTICE_UNAVAILABLE := "storage_unavailable"
const NOTICE_NEWER := "newer_version"
const NOTICE_MIGRATED := "migrated_legacy"
const NOTICE_MERGED := "merged"
const NOTICE_REPLACED := "replaced"
const NOTICE_SAVE_FAILED := "save_failed"
const NOTICE_BACKUP_FAILED := "backup_failed"
const NOTICES: Array[String] = [NOTICE_RESTORED, NOTICE_RESET, NOTICE_UNAVAILABLE, NOTICE_NEWER, NOTICE_MIGRATED, NOTICE_MERGED, NOTICE_REPLACED, NOTICE_SAVE_FAILED, NOTICE_BACKUP_FAILED]

# 写入错误码（UI 显示"本次进度无法保存" + progress.save.error.<code>）
const ERR_UNAVAILABLE := "unavailable"
const ERR_WRITE := "write_failed"
const ERR_QUOTA := "quota_exceeded"
const ERR_VERIFY := "verify_failed"
const ERR_BACKUP := "backup_failed"
const ERR_NEWER := "newer_version"
const ERR_REPLACED := "save_replaced"
const ERR_CONFLICT := "write_conflict"       # 检测到并发写入且重做次数用尽（可重试）
const ERR_OTHER_TAB := "other_tab_active"    # 另一个标签是单人进度的写者：本标签只读（不读写主键 / 备份）
const WRITE_ERRORS: Array[String] = [ERR_UNAVAILABLE, ERR_WRITE, ERR_QUOTA, ERR_VERIFY, ERR_BACKUP, ERR_NEWER, ERR_REPLACED, ERR_CONFLICT, ERR_OTHER_TAB]
# 导入错误码（progress.import.error.<code>）
const IMPORT_ERRORS: Array[String] = ["empty", "too_large", "bad_json", "bad_format", "version_too_new", "bad_version", "checksum_mismatch", "bad_payload"]

var backend = null                 # storage_backends.gd 中的实现或测试替身
var content = null                 # content_index.gd
var clock: Callable                # () -> int Unix 秒（UTC）；无效时用系统时间
var id_source: Callable            # () -> String 32 位 hex；无效时用 Crypto 随机数
var data: Dictionary = {}          # 最近一次确认写入（或刚加载）的存档
var baseline_revision := -1        # 本标签加载 / 最近一次成功写入时的 revision
var writable := true
var readonly_reason := ""
var last_error := ""
var notices: Array[String] = []    # 本次加载以来的提示（UI 展示后可 clear）
var pending_import: Dictionary = {}
var _fresh_unpersisted := false    # data 是从未落盘的新档（不得覆盖存储中的有效备份）
var _last_attempt_write_id := ""   # 本标签最近一次尝试写入主键的 write_id（可能未确认）
var _quarantined: Dictionary = {}  # 本次运行已隔离过的损坏原文（SHA-256 → true），避免重复隔离
var _failed_write_ids: Dictionary = {}  # 本标签写入后又判定失败的 write_id（备份里出现时不当作他人提交）
var _absorbed_write_ids: Dictionary = {}  # 内容已并入本标签内存的他人提交（备份里出现时无需再合并）
var _max_seen_revision := -1       # 读到过的最大 revision（新写入的 revision 不倒退）
# 单写者门：返回 false 时本标签不是写者，transact 直接返回 other_tab_active，不读写主键 / 备份（见 writer_lock.gd）
var writer_gate: Callable
# 本标签是否为受锁保护的唯一写者（Web Locks 拿到锁 / 桌面）。只有唯一写者才把"备份 + 回滚都失败"当作已提交；
# 多写者兜底模式下这种状态别的标签无从察觉，必须返回可重试错误，避免"报成功后被静默覆盖"。
var exclusive_writer := true


func _init(p_backend = null, p_content = null, p_clock: Callable = Callable(), p_id_source: Callable = Callable()) -> void:
	backend = p_backend
	content = p_content if p_content != null else ContentIndex.load_default()
	clock = p_clock
	id_source = p_id_source


# ---------------------------------------------------------------- 时间与 id

func now_unix() -> int:
	return int(clock.call()) if clock.is_valid() else int(Time.get_unix_time_from_system())


func now_iso() -> String:
	return iso_utc(now_unix())


static func iso_utc(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix, false) + "Z"


# 严格的 UTC 时间格式：YYYY-MM-DDTHH:MM:SSZ
static func is_utc_iso(text: String) -> bool:
	if text.length() != 20 or not text.ends_with("Z") or text[10] != "T":
		return false
	for i in [4, 7]:
		if text[i] != "-":
			return false
	for i in [13, 16]:
		if text[i] != ":":
			return false
	for i in 19:
		if i in [4, 7, 10, 13, 16]:
			continue
		if not "0123456789".contains(text[i]):
			return false
	# 逐字段校验日期合法性（含闰年与每月天数；不调用引擎换算，非法值不会产生引擎错误）
	var y := int(text.substr(0, 4))
	var mo := int(text.substr(5, 2))
	var dd := int(text.substr(8, 2))
	var hh := int(text.substr(11, 2))
	var mi := int(text.substr(14, 2))
	var ss := int(text.substr(17, 2))
	if mo < 1 or mo > 12 or dd < 1 or hh > 23 or mi > 59 or ss > 59:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var leap := (y % 4 == 0 and y % 100 != 0) or y % 400 == 0
	var max_day: int = 29 if mo == 2 and leap else int(days[mo - 1])
	return dd <= max_day


# 两个首通时间取较早者；1970 占位值（未知时间）视为最晚，不覆盖真实时间
static func earlier_time(a: String, b: String) -> String:
	if a == UNKNOWN_TIME or a == "":
		return b if b != "" else a
	if b == UNKNOWN_TIME or b == "":
		return a
	return a if a < b else b


# JSON 值的嵌套层数是否超过 limit（迭代，不递归；超深输入也不会触发引擎递归错误）
static func too_deep(v: Variant, limit: int = MAX_DOC_DEPTH) -> bool:
	var stack: Array = [[v, 1]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var depth: int = item[1]
		var x: Variant = item[0]
		if x is Dictionary:
			if depth > limit:
				return true
			for k in x:
				stack.append([(x as Dictionary)[k], depth + 1])
		elif x is Array:
			if depth > limit:
				return true
			for e in x:
				stack.append([e, depth + 1])
	return false


func new_id() -> String:
	if id_source.is_valid():
		return str(id_source.call())
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func is_hex(text: String, length: int) -> bool:
	if text.length() != length:
		return false
	for i in text.length():
		if not "0123456789abcdef".contains(text[i]):
			return false
	return true


static func _is_uint(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0
	if v is float:
		var f: float = v
		return is_finite(f) and f >= 0.0 and f == floorf(f) and f < 9.0e15
	return false


# ---------------------------------------------------------------- 文档：新建 / 校验 / 迁移 / 清理 / 序列化

func fresh_doc() -> Dictionary:
	var pid := new_id()
	return sanitize({
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": pid,
		"lineage": new_id(),
		"write_id": "",
		"revision": 0,
		"updated_at": now_iso(),
		"unlocked": [],
		"seen": [],
		"stage_clears": {},
		"claimed_rewards": [],
		"settled_battles": [],
		"unannounced_rewards": [],
		"team": [],
		"online_team": [],
		"settings": {},
		"egg_marks": 0,
		"egg_awards_count": 0,
		"eggs": [],
		"claimed_egg_sources": [],
		"incubator_egg_id": null,
		"rare_drought": 0,
		"time_floor_utc": now_iso(),
		"time_anomalies": [],
		"pending_coop_results": [],
		"tips_shown": [],
		"legacy_v1": false,
		"pending_win_quality": [],
		"pending_encounter_families": [],
		"pve_run_seq": 0,
		"pve_settled_seq": 0,
		"active_run": null,
		"last_template": {},
		"rewarded_run_ids": [],
		"rewarded_difficulty": {},
		"pve_stats": {},
		"legacy_v2": false,
	}, content)


# 当前版本（v2）文档的顶层结构校验；返回 "" 表示通过，否则原因。
# 只对顶层结构严格（容器类型、player_id、revision）；数组元素 / 首通条目 / 时间格式的问题由 sanitize 逐项丢弃或替换，
# 不会因一个坏元素判整档损坏。
static func validate(doc: Variant) -> String:
	if not doc is Dictionary:
		return "not_object"
	var d: Dictionary = doc
	if str(d.get("format", "")) != FORMAT:
		return "bad_format"
	if not _is_uint(d.get("schema_version")) or int(d["schema_version"]) != SCHEMA_VERSION:
		return "bad_schema_version"
	if not (d.get("player_id") is String and is_hex(str(d["player_id"]), 32)):
		return "bad_player_id"
	if not _is_uint(d.get("revision")):
		return "bad_revision"
	if not d.get("updated_at") is String:
		return "bad_updated_at"
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "team"]:
		if not d.get(key) is Array:
			return "bad_" + key
	if not d.get("stage_clears") is Dictionary:
		return "bad_stage_clears"
	if not d.get("settings") is Dictionary:
		return "bad_settings"
	for key in ["eggs", "claimed_egg_sources", "time_anomalies", "pending_coop_results", "tips_shown"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if not _is_uint(d.get(key)):
			return "bad_" + key
	if not d.get("time_floor_utc") is String:
		return "bad_time_floor_utc"
	var inc: Variant = d.get("incubator_egg_id", null)
	if inc != null and not inc is String:
		return "bad_incubator_egg_id"
	# v3：随机 AI 挑战字段
	for key in ["pending_win_quality", "rewarded_run_ids"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if not _is_uint(d.get(key)):
			return "bad_" + key
	for key in ["last_template", "pve_stats", "rewarded_difficulty"]:
		if not d.get(key) is Dictionary:
			return "bad_" + key
	var ar: Variant = d.get("active_run", null)
	if ar != null and not ar is Dictionary:
		return "bad_active_run"
	return ""


# schema_version 迁移链：每一步把 n 升到 n + 1。返回 {ok, doc, error, from_version}
static func migrate(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var from_version := int(doc.get("schema_version", 0)) if _is_uint(doc.get("schema_version", 0)) else -1
	if from_version < 0:
		return {"ok": false, "doc": {}, "error": "bad_schema_version", "from_version": from_version}
	# 先按已知结构投影（未知字段、已知字段里的未知子键与类型不对的元素先丢弃，不对原始值做 str / 深拷贝），
	# 投影结果最多 3 层；深度检查只作兜底。任何输入都不会触发引擎递归错误。
	var cur: Dictionary = project_known(doc)
	if too_deep(cur):
		return {"ok": false, "doc": {}, "error": "too_deep", "from_version": from_version}
	var ver := from_version
	var mctx: Dictionary = ctx.duplicate()
	mctx["from_version"] = from_version
	while ver < SCHEMA_VERSION:
		match ver:
			0:
				cur = _migrate_v0_to_v1(cur, mctx)
			1:
				cur = _migrate_v1_to_v2(cur, mctx)
			2:
				cur = _migrate_v2_to_v3(cur, mctx)
			_:
				return {"ok": false, "doc": {}, "error": "unsupported_version", "from_version": from_version}
		var next := int(cur.get("schema_version", ver + 1))
		if next <= ver:
			return {"ok": false, "doc": {}, "error": "migration_stalled", "from_version": from_version}
		ver = next
	return {"ok": true, "doc": cur, "error": "", "from_version": from_version}


# 按存档已知结构投影原始 JSON：标量字段只保留对应类型（类型不对 → null，交给 validate 判定），
# 字符串数组只保留字符串元素，stage_clears 只保留 {first_clear_at}，settings 只保留三个已知标量。
# 不对任何原始值调用 str() / duplicate(true)：深嵌套的未知内容在这里被直接丢弃。
static func project_known(doc: Dictionary) -> Dictionary:
	var out := {}
	for key in ["format", "player_id", "lineage", "write_id", "updated_at"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if v is String else null
	for key in ["schema_version", "revision"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	if doc.has("stage_clears"):
		var v: Variant = doc["stage_clears"]
		if v is Dictionary:
			var clears := {}
			for k in v:
				var entry: Variant = (v as Dictionary)[k]
				if k is String and entry is Dictionary:
					var at: Variant = (entry as Dictionary).get("first_clear_at", "")
					clears[k] = {"first_clear_at": at if at is String else ""}
			out["stage_clears"] = clears
		else:
			out["stage_clears"] = null
	if doc.has("settings"):
		var v: Variant = doc["settings"]
		out["settings"] = sanitize_settings(v) if v is Dictionary else null
	# v2：孵蛋字段（只保留已知键的标量；类型不对 → null，交给 validate 判定）
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("time_floor_utc"):
		var v: Variant = doc["time_floor_utc"]
		out["time_floor_utc"] = v if v is String else null
	if doc.has("incubator_egg_id"):
		var v: Variant = doc["incubator_egg_id"]
		out["incubator_egg_id"] = v if (v is String or v == null) else 0
	if doc.has("legacy_v1"):
		var v: Variant = doc["legacy_v1"]
		out["legacy_v1"] = v if v is bool else false
	for key in ["claimed_egg_sources", "tips_shown"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	for pair in [["eggs", EGG_KEYS], ["pending_coop_results", COOP_KEYS], ["time_anomalies", ANOMALY_KEYS]]:
		var key: String = pair[0]
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = _project_records(v, pair[1]) if v is Array else null
	# v3：随机 AI 挑战字段
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("pending_win_quality"):
		var v: Variant = doc["pending_win_quality"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is int or x is float:
					list.append(x)
			out["pending_win_quality"] = list
		else:
			out["pending_win_quality"] = null
	if doc.has("rewarded_run_ids"):
		var v: Variant = doc["rewarded_run_ids"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is String:
					list.append(x)
			out["rewarded_run_ids"] = list
		else:
			out["rewarded_run_ids"] = null
	for key in ["last_template", "rewarded_difficulty"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Dictionary:
				var m := {}
				for k in v:
					if k is String and (v as Dictionary)[k] is String:
						m[k] = (v as Dictionary)[k]
				out[key] = m
			else:
				out[key] = null
	if doc.get("rewarded_pve_results") is Dictionary:
		out["rewarded_pve_results"] = _pve_reward_records(doc["rewarded_pve_results"])
	if doc.has("pve_stats"):
		var v: Variant = doc["pve_stats"]
		if v is Dictionary:
			var m := {}
			for k in v:
				var e: Variant = (v as Dictionary)[k]
				if k is String and e is Dictionary:
					var rec := {}
					for sk in STAT_KEYS:
						var x: Variant = (e as Dictionary).get(sk, 0)
						rec[sk] = x if (x is int or x is float) else 0
					m[k] = rec
			out["pve_stats"] = m
		else:
			out["pve_stats"] = null
	if doc.has("active_run"):
		var v: Variant = doc["active_run"]
		if v == null:
			out["active_run"] = null
		elif v is Dictionary:
			var rec := {}
			for k in ACTIVE_RUN_KEYS:
				if (v as Dictionary).has(k):
					var x: Variant = (v as Dictionary)[k]
					if x is String or x is int or x is float:
						rec[k] = x
			out["active_run"] = rec
		else:
			out["active_run"] = 0
	if doc.has("legacy_v2"):
		var v: Variant = doc["legacy_v2"]
		out["legacy_v2"] = v if v is bool else false
	return out


# 记录数组：每条只保留已知键的标量（字符串 / 数字 / 布尔 / null）
static func _project_records(list: Array, keys: Array[String]) -> Array:
	var out: Array = []
	for e in list:
		if not e is Dictionary:
			continue
		var rec := {}
		for k in keys:
			if (e as Dictionary).has(k):
				var v: Variant = (e as Dictionary)[k]
				if v == null or v is String or v is bool or v is int or v is float:
					rec[k] = v
		out.append(rec)
	return out


# v0 → v1：roster 预览阶段只在 creature_arena.solo_team（Web）/ user://solo_team.json（桌面）保存了一支队伍，
# 设置在 creature_arena.settings。并入新存档：队伍保留其中已解锁（起始）的进化线、其余用起始进化线补齐
# （预览时可选全部 44 条，不把它们当作永久解锁）；设置只带入明确保存过的字段；生成新的 player_id。
static func _migrate_v0_to_v1(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var idx = ctx.get("content")
	var starters: Array = []
	if idx != null:
		for fam in idx.starter_families:
			starters.append(str(fam))
	var team: Array = []
	var raw_team: Variant = doc.get("team", [])
	if raw_team is Array:
		for fam in raw_team:
			if fam is String:
				team.append(str(fam))
	var settings := {}
	var raw_settings: Variant = doc.get("settings", {})
	if raw_settings is Dictionary:
		settings = (raw_settings as Dictionary).duplicate(true)
	var pid: String = str(doc.get("player_id", ""))
	if not is_hex(pid, 32):
		pid = str(ctx.get("player_id", ""))
	return {
		"format": FORMAT,
		"schema_version": 1,
		"player_id": pid,
		"lineage": pid,
		"write_id": "",
		"revision": 0,
		"updated_at": str(ctx.get("now", "")),
		"unlocked": starters,
		"seen": [],
		"stage_clears": {},
		"claimed_rewards": [],
		"settled_battles": [],
		"unannounced_rewards": [],
		"team": team,
		"settings": settings,
	}


# v1 → v2（孵蛋）：保留全部 v1 字段；新增字段取初始值；已有首通不补印记（claimed_egg_sources 为空，
# 首通资格看 stage_clears）；旧解锁全部保留；时间下限 = 上次保存时间；从 v1 升级的存档标记 legacy_v1（首次加载说明规则变化）。
# 旧版待展示的"首通解锁"奖励在新规则下没有对应内容，清空。
static func _migrate_v1_to_v2(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	var updated: Variant = doc.get("updated_at", "")
	out["schema_version"] = 2
	out["egg_marks"] = 0
	out["egg_awards_count"] = 0
	out["eggs"] = []
	out["claimed_egg_sources"] = []
	out["incubator_egg_id"] = null
	out["rare_drought"] = 0
	out["time_floor_utc"] = str(updated) if updated is String and is_utc_iso(str(updated)) else UNKNOWN_TIME
	out["time_anomalies"] = []
	out["pending_coop_results"] = []
	out["tips_shown"] = []
	out["legacy_v1"] = int(ctx.get("from_version", 1)) == 1
	out["unannounced_rewards"] = []
	return out


# v2 → v3（随机 AI 挑战）：保留全部 v2 字段（旧首通 / 每日 / 奖励源原样留作历史，不再用于资格或奖励）；
# 已有印记补同样多个 0 品质分；单人序号置 0、无进行中对局；旧待展示奖励（关卡 / 每日来源）清空；
# 由 v1 / v2 升级的存档标记 legacy_v2（首次进入提示"AI 挑战改为难度随机"）。旧记录不转换成胜场。
static func _migrate_v2_to_v3(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	out["schema_version"] = 3
	var marks: Variant = doc.get("egg_marks", 0)
	var quality: Array = []
	for i in clampi(int(marks) if (marks is int or marks is float) and is_finite(float(marks)) else 0, 0, EggRules.MARKS_PER_EGG - 1):
		quality.append(0)
	out["pending_win_quality"] = quality
	out["pve_run_seq"] = 0
	out["pve_settled_seq"] = 0
	out["active_run"] = null
	out["last_template"] = {}
	out["rewarded_run_ids"] = []
	out["rewarded_difficulty"] = {}
	out["pve_stats"] = {}
	out["unannounced_rewards"] = []
	out["legacy_v2"] = int(ctx.get("from_version", 2)) in [1, 2]
	return out


# 规范化（假定已通过 validate）：映射改名 id、逐项丢弃类型不对 / 未知的元素、按内容顺序去重、补起始进化线、
# 修复队伍（3 只、已解锁、不重复）、截断已结算列表、修正时间格式。
# v6 起没有关卡内容：旧首通 / 已领取首通奖励只按格式保留为历史（不再按关卡表过滤，也不再据此解锁）。
static func sanitize(doc: Dictionary, idx) -> Dictionary:
	var pid: String = str(doc.get("player_id", ""))
	var lineage: String = str(doc.get("lineage", "")) if doc.get("lineage", "") is String else ""
	var wid: String = str(doc.get("write_id", "")) if doc.get("write_id", "") is String else ""
	var updated: String = str(doc.get("updated_at", "")) if doc.get("updated_at", "") is String else ""
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": pid,
		"lineage": lineage if is_hex(lineage, 32) else pid,
		"write_id": wid if is_hex(wid, 32) else "",
		"revision": int(doc.get("revision", 0)) if _is_uint(doc.get("revision", 0)) else 0,
		"updated_at": updated if is_utc_iso(updated) else UNKNOWN_TIME,
	}
	# 旧首通与已领取首通奖励（历史）
	var claimed_sorted: Array = []
	for rid in _strings(doc.get("claimed_rewards", [])):
		var sid := _reward_stage(rid)
		if EggRules.is_safe_id(sid) and not claimed_sorted.has(rid):
			claimed_sorted.append(rid)
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		var keys: Array = (raw_clears as Dictionary).keys()
		keys.sort()
		for sid_raw in keys:
			if not sid_raw is String or not EggRules.is_safe_id(str(sid_raw)):
				continue
			var sid: String = str(sid_raw)
			var entry: Variant = (raw_clears as Dictionary)[sid_raw]
			if not entry is Dictionary:
				continue
			var at_raw: Variant = (entry as Dictionary).get("first_clear_at", "")
			var at: String = str(at_raw) if at_raw is String and is_utc_iso(str(at_raw)) else UNKNOWN_TIME
			clears[sid] = {"first_clear_at": at}
	# 孵蛋字段（v2）与随机 AI 挑战字段（v3）：蛋、奖励源、印记、品质分、保底、孵化槽、时间下限、合作凭据、单人对局…；
	# 返回已孵出的进化线
	var hatched_families: Array = EggRules.sanitize_into(doc, out, idx)
	# 旧档保留自身解锁；新档从选择一只初始伙伴开始。
	var unlocked_set := {}
	for fam in _strings(doc.get("unlocked", [])):
		var mapped: String = idx.map_family(fam)
		if idx.has_family(mapped):
			unlocked_set[mapped] = true
	for fam in hatched_families:
		unlocked_set[str(fam)] = true
	# Older onboarding saves can have too few eligible starter eggs to field
	# an Adventure party. Completed parties already get the usual Johto starters.
	if not unlocked_set.is_empty() and unlocked_set.size() < ContentIndex.TEAM_SIZE \
			and not idx.adventure_roster.is_empty() and not out["eggs"].is_empty():
		var owned := EggRules.owned_families(out)
		owned.merge(unlocked_set)
		var eligible: Array = idx.adventure_families_from(owned.keys())
		for family in idx.starter_families:
			if eligible.size() >= ContentIndex.TEAM_SIZE:
				break
			if idx.adventure_allows(family) and not eligible.has(family):
				eligible.append(family)
				unlocked_set[family] = true
	# 完成原有的初始编队后，自动解锁新世代的初始伙伴。
	if unlocked_set.size() >= ContentIndex.TEAM_SIZE:
		for fam in idx.automatic_unlocks:
			unlocked_set[fam] = true
	var unlocked: Array = []
	for fam in idx.families:
		if unlocked_set.has(fam):
			unlocked.append(fam)
	out["unlocked"] = unlocked
	var seen_set := {}
	for fid in _strings(doc.get("seen", [])):
		seen_set[idx.map_form(fid)] = true
	var seen: Array = []
	for f in idx.forms:
		var fid: String = str((f as Dictionary)["id"])
		if seen_set.has(fid):
			seen.append(fid)
	out["seen"] = seen
	out["stage_clears"] = clears
	out["claimed_rewards"] = claimed_sorted
	# 待展示：只保留已发奖的胜场源（按发奖顺序、去重）
	var wanted := {}
	for rid in _strings(doc.get("unannounced_rewards", [])):
		wanted[rid] = true
	var unannounced: Array = []
	for src in out["rewarded_run_ids"]:
		if wanted.has(str(src)):
			unannounced.append(str(src))
	out["unannounced_rewards"] = unannounced
	var settled: Array = []
	var settled_set := {}
	for bid in _strings(doc.get("settled_battles", [])):
		if bid != "" and bid.length() <= MAX_ID_LENGTH and not settled_set.has(bid):
			settled_set[bid] = true
			settled.append(bid)
	if settled.size() > MAX_SETTLED:
		settled = settled.slice(settled.size() - MAX_SETTLED)
	out["settled_battles"] = settled
	out["team"] = repair_team(_strings(doc.get("team", [])), unlocked, idx)
	out["online_team"] = repair_team(_strings(doc.get("online_team", doc.get("team", []))), idx.adventure_families_from(unlocked), idx)
	out["settings"] = sanitize_settings(doc.get("settings", {}))
	var pending_encounters: Array = []
	if int(out.get("egg_marks", 0)) > 0:
		for fam in _strings(doc.get("pending_encounter_families", [])):
			if idx.tier_of_family(fam) != "" and not pending_encounters.has(fam):
				pending_encounters.append(fam)
	out["pending_encounter_families"] = pending_encounters.slice(0, 9)
	return out


# 队伍：保留已解锁、未重复的成员（映射改名），不足 3 只时按起始 → 已解锁顺序补齐
static func repair_team(team: Array, unlocked: Array, idx) -> Array:
	var open := {}
	for fam in unlocked:
		open[str(fam)] = true
	var out: Array = []
	for raw in team:
		var fam: String = idx.map_family(str(raw))
		if open.has(fam) and not out.has(fam) and out.size() < ContentIndex.TEAM_SIZE:
			out.append(fam)
	var fill: Array = []
	for fam in idx.starter_families:
		fill.append(str(fam))
	fill.append_array(unlocked)
	for fam in fill:
		if out.size() >= ContentIndex.TEAM_SIZE:
			break
		if open.has(fam) and not out.has(fam):
			out.append(fam)
	return out


# 设置只保留明确保存过且合法的字段（缺失字段不补默认值：导入时不会用默认值覆盖本机设置）
static func sanitize_settings(raw: Variant) -> Dictionary:
	var s: Dictionary = raw if raw is Dictionary else {}
	var out := {}
	var lang: Variant = s.get("language", null)
	if lang is String and str(lang) != "" and str(lang).length() <= 16:
		out["language"] = str(lang)
	var vol: Variant = s.get("sfx_volume", null)
	if (vol is float or vol is int) and is_finite(float(vol)):
		out["sfx_volume"] = clampf(float(vol), 0.0, 1.0)
	var mute: Variant = s.get("muted", null)
	if mute is bool:
		out["muted"] = bool(mute)
	return out


static func _strings(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is String:
				out.append(str(x))
	return out


static func _reward_stage(reward: String) -> String:
	if not (reward.begins_with("stage:") and reward.ends_with(":first_clear")):
		return ""
	return reward.substr(6, reward.length() - 6 - ":first_clear".length())


# 白名单序列化：只输出存档字段（键排序，整数不带小数）
static func serialize(doc: Dictionary) -> String:
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		for sid in raw_clears:
			var entry: Variant = (raw_clears as Dictionary)[sid]
			if entry is Dictionary:
				clears[str(sid)] = {"first_clear_at": str((entry as Dictionary).get("first_clear_at", ""))}
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": str(doc.get("player_id", "")),
		"lineage": str(doc.get("lineage", "")),
		"write_id": str(doc.get("write_id", "")),
		"revision": int(doc.get("revision", 0)),
		"updated_at": str(doc.get("updated_at", "")),
		"unlocked": _strings(doc.get("unlocked", [])),
		"seen": _strings(doc.get("seen", [])),
		"stage_clears": clears,
		"claimed_rewards": _strings(doc.get("claimed_rewards", [])),
		"settled_battles": _strings(doc.get("settled_battles", [])),
		"unannounced_rewards": _strings(doc.get("unannounced_rewards", [])),
		"team": _strings(doc.get("team", [])),
		"online_team": _strings(doc.get("online_team", doc.get("team", []))),
		"settings": sanitize_settings(doc.get("settings", {})),
		"egg_marks": int(doc.get("egg_marks", 0)),
		"egg_awards_count": int(doc.get("egg_awards_count", 0)),
		"rare_drought": int(doc.get("rare_drought", 0)),
		"eggs": _records(doc.get("eggs", []), EGG_KEYS),
		"claimed_egg_sources": _strings(doc.get("claimed_egg_sources", [])),
		"incubator_egg_id": str(doc["incubator_egg_id"]) if doc.get("incubator_egg_id", null) is String else null,
		"time_floor_utc": str(doc.get("time_floor_utc", UNKNOWN_TIME)),
		"time_anomalies": _records(doc.get("time_anomalies", []), ANOMALY_KEYS),
		"pending_coop_results": _records(doc.get("pending_coop_results", []), COOP_KEYS),
		"tips_shown": _strings(doc.get("tips_shown", [])),
		"legacy_v1": bool(doc.get("legacy_v1", false)),
		"pending_win_quality": _ints(doc.get("pending_win_quality", [])),
		"pending_encounter_families": _strings(doc.get("pending_encounter_families", [])),
		"pve_run_seq": int(doc.get("pve_run_seq", 0)),
		"pve_settled_seq": int(doc.get("pve_settled_seq", 0)),
		"active_run": _active_run_out(doc.get("active_run", null)),
		"last_template": _string_map(doc.get("last_template", {})),
		"rewarded_run_ids": _strings(doc.get("rewarded_run_ids", [])),
		"rewarded_difficulty": _string_map(doc.get("rewarded_difficulty", {})),
		"rewarded_pve_results": _pve_reward_records(doc.get("rewarded_pve_results", {})),
		"pve_stats": _stats_out(doc.get("pve_stats", {})),
		"legacy_v2": bool(doc.get("legacy_v2", false)),
	}
	return JSON.stringify(out, "", true)


static func _pve_reward_records(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for source in v:
			var result: Variant = v[source]
			if source is String and result is Dictionary and result.get("won") is bool and result.get("dex_form") is String:
				out[source] = {"won": result["won"], "dex_form": result["dex_form"]}
	return out


static func _ints(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is int or x is float:
				out.append(int(x))
	return out


static func _string_map(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			out[str(k)] = str((v as Dictionary)[k])
	return out


static func _stats_out(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for d in v:
			var e: Variant = (v as Dictionary)[d]
			var rec := {}
			for k in STAT_KEYS:
				rec[k] = int((e as Dictionary).get(k, 0)) if e is Dictionary else 0
			out[str(d)] = rec
	return out


static func _active_run_out(v: Variant) -> Variant:
	if not v is Dictionary:
		return null
	var rec := {}
	for k in ACTIVE_RUN_KEYS:
		var x: Variant = (v as Dictionary).get(k, null)
		if k == "encounter_json" and not x is String:
			continue
		if k == "seq":
			rec[k] = int(x) if (x is int or x is float) else 0
		else:
			rec[k] = str(x) if x is String else ""
	return rec


# 白名单记录：每条只输出 keys 中的字段（缺失的写 null）
static func _records(v: Variant, keys: Array[String]) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is Dictionary:
				var rec := {}
				for k in keys:
					rec[k] = (e as Dictionary).get(k, null)
				out.append(rec)
	return out


# 解析存储文本：{ok, doc, error, from_version}；error ∈ missing / corrupt / newer_version
func decode(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {"ok": false, "doc": {}, "error": "missing", "from_version": -1}
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	var raw: Dictionary = json.data
	var ver: Variant = raw.get("schema_version", null)
	if not _is_uint(ver):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": -1}
	if int(ver) > SCHEMA_VERSION:
		return {"ok": false, "doc": {}, "error": ERR_NEWER, "from_version": int(ver)}
	var fmt: Variant = raw.get("format", "")
	if int(ver) >= 1 and not (fmt is String and fmt == FORMAT):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	var mig := migrate(raw, _migration_ctx())
	if not bool(mig["ok"]):
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	var doc: Dictionary = mig["doc"]
	if validate(doc) != "":
		return {"ok": false, "doc": {}, "error": "corrupt", "from_version": int(ver)}
	return {"ok": true, "doc": sanitize(doc, content), "error": "", "from_version": int(mig["from_version"])}


func _migration_ctx() -> Dictionary:
	return {"content": content, "player_id": new_id(), "now": now_iso()}


# 合并同一谱系、另一标签已写入的较新存档（stored）与本标签的状态（mine）：
# 解锁 / 遇见 / 首通 / 已领取 / 待展示 / 已结算取并集；team 与 settings 以较新（stored）为准；
# player_id / lineage / revision / write_id 取 stored。
# 孵蛋不能简单相加 / 取并集：以 stored 为准，只把 mine 中 stored 尚未记过的胜场按 stored 当前的印记 / 品质分 / 蛋序号重放
# （egg_rules.merge_into）；同一颗蛋的孵化进度取较前进的一边；单人对局序号单调合并，已结算的序号永不重开。
static func merge(stored: Dictionary, mine: Dictionary, idx = null) -> Dictionary:
	var out: Dictionary = stored.duplicate(true)
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles"]:
		var list: Array = _strings(out.get(key, []))
		var have := {}
		for x in list:
			have[x] = true
		for x in _strings(mine.get(key, [])):
			if not have.has(x):
				have[x] = true
				list.append(x)
		out[key] = list
	# 待展示奖励：只并入 stored 里还没发过奖的胜场（stored 已发奖但不在待展示列表 = 已在别处展示过，不再加回）
	var stored_rewarded := {}
	for rid in _strings(stored.get("rewarded_run_ids", [])):
		stored_rewarded[rid] = true
	var pending: Array = _strings(stored.get("unannounced_rewards", []))
	for rid in _strings(mine.get("unannounced_rewards", [])):
		if not stored_rewarded.has(rid) and not pending.has(rid):
			pending.append(rid)
	out["unannounced_rewards"] = pending
	var clears: Dictionary = (out.get("stage_clears", {}) as Dictionary).duplicate(true)
	var mine_clears: Variant = mine.get("stage_clears", {})
	if mine_clears is Dictionary:
		for sid in mine_clears:
			var at: String = str(((mine_clears as Dictionary)[sid] as Dictionary).get("first_clear_at", ""))
			clears[sid] = {"first_clear_at": earlier_time(str((clears[sid] as Dictionary).get("first_clear_at", "")), at) if clears.has(sid) else at}
	out["stage_clears"] = clears
	EggRules.merge_into(out, mine, idx if idx != null else ContentIndex.load_default())
	if int(out.get("egg_marks", 0)) > 0:
		var candidates: Array = _strings(out.get("pending_encounter_families", []))
		for fam in _strings(mine.get("pending_encounter_families", [])):
			if not candidates.has(fam):
				candidates.append(fam)
		out["pending_encounter_families"] = candidates.slice(0, 9)
	else:
		out["pending_encounter_families"] = []
	return out


# ---------------------------------------------------------------- 存储读写

# 读取一个槽位：state ∈ ok / missing / corrupt / newer / error
func _read_slot(key: String) -> Dictionary:
	var res: Dictionary = backend.read(key) if backend != null else {"ok": false, "text": "", "error": ERR_UNAVAILABLE}
	if not bool(res.get("ok", false)):
		return {"state": "error", "doc": {}, "text": "", "from_version": -1}
	var text: String = str(res.get("text", ""))
	var dec := decode(text)
	if bool(dec["ok"]):
		return {"state": "ok", "doc": dec["doc"], "text": text, "from_version": int(dec["from_version"])}
	var err: String = str(dec["error"])
	var state := "missing" if err == "missing" else ("newer" if err == ERR_NEWER else "corrupt")
	return {"state": state, "doc": {}, "text": text, "from_version": int(dec["from_version"])}


func _write_checked(key: String, text: String, revision: int) -> String:
	var err: String = str(backend.write(key, text))
	if err != "":
		return err
	var back: Dictionary = backend.read(key)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != text:
		return ERR_VERIFY
	var dec := decode(text)
	if not bool(dec["ok"]) or int((dec["doc"] as Dictionary)["revision"]) != revision:
		return ERR_VERIFY
	return ""


# 回滚主键：只有它仍是本次写入（write_id = wid）的文本时才回滚。
# 回滚目标 = 所有可信快照（写入前主存档、当前备份；不含本标签失败的写入）的并集，用新的 write_id 写回：
# 多写者兜底模式下 revision 可能回退、备份可能被慢写者写旧，单选一个快照可能抹掉别人的提交，取并集则不会。
# 备份里留着本标签失败的写入时一并改写为同一内容，避免下次加载把失败的写入合并回来。
# 返回 rolled_back / not_ours（主键已不是本次写入、读不出，或没有可信快照）/ stuck（主键仍是本次写入但无法改写）
func _rollback(our_text: String, wid: String, prev_text: String) -> String:
	var cur: Dictionary = backend.read(MAIN_KEY)
	if not bool(cur.get("ok", false)) or str(cur.get("text", "")) != our_text:
		return "not_ours"
	var snapshots: Array = []
	if prev_text != "":
		var pd := decode(prev_text)
		if bool(pd["ok"]) and not _is_own_failed(str((pd["doc"] as Dictionary).get("write_id", "")), wid):
			snapshots.append(pd["doc"])
	var bk := _read_slot(BACKUP_KEY)
	var backup_is_ours := false
	if bk["state"] == "ok":
		var bdoc: Dictionary = bk["doc"]
		backup_is_ours = _is_own_failed(str(bdoc.get("write_id", "")), wid)
		if not backup_is_ours:
			snapshots.append(bdoc)
	var target := ""
	if snapshots.is_empty():
		if prev_text != "":
			# 只剩本标签失败的写入：保持现状，按失败返回
			return "not_ours"
	else:
		snapshots.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["revision"]) > int(y["revision"]))
		var union: Dictionary = snapshots[0]
		for i in range(1, snapshots.size()):
			var other: Dictionary = snapshots[i]
			if str(other.get("lineage", "")) == str(union.get("lineage", "")):
				union = merge(union, other, content)
		union = sanitize(union, content)
		var rid := new_id()
		union["write_id"] = rid
		union["revision"] = _max_seen_revision + 1
		_note_revision(union)
		target = serialize(union)
	if _restore_raw(MAIN_KEY, target):
		if backup_is_ours and target != "":
			_restore_raw(BACKUP_KEY, target)
		return "rolled_back"
	var again: Dictionary = backend.read(MAIN_KEY)
	return "stuck" if bool(again.get("ok", false)) and str(again.get("text", "")) == our_text else "not_ours"


func _is_own_failed(write_id: String, current_wid: String) -> bool:
	return write_id != "" and (write_id == current_wid or _failed_write_ids.has(write_id))


func _note_revision(doc: Dictionary) -> void:
	_max_seen_revision = maxi(_max_seen_revision, int(doc.get("revision", 0)))


# 写入原文并读回确认；prev_text 为 "" 表示删除该键
func _restore_raw(key: String, prev_text: String) -> bool:
	if prev_text == "":
		backend.remove(key)
	elif str(backend.write(key, prev_text)) != "":
		return false
	var back: Dictionary = backend.read(key)
	return bool(back.get("ok", false)) and str(back.get("text", "")) == prev_text


# 存储探测：写入随机值并读回（Web 的 local_set 不报告异常，只能这样发现存储被禁用）
func probe() -> bool:
	if backend == null:
		return false
	var token := new_id()
	if str(backend.write(PROBE_KEY, token)) != "":
		return false
	var back: Dictionary = backend.read(PROBE_KEY)
	backend.remove(PROBE_KEY)
	return bool(back.get("ok", false)) and str(back.get("text", "")) == token


# 事务写入：mutator(doc: Dictionary) -> Dictionary 在副本上修改并返回结果：
#   {"skip_write": true} 表示无需写入；{"abort": "<错误码>"} 表示放弃（mutator 必须在修改 doc 之前返回 abort）。
#   mutator 可能被调用多次（检测到并发写入后重做），必须只依赖传入的 doc。
# abort_on_replace：存储中的存档已被另一谱系替换（其他标签导入）时放弃本次修改，返回 save_replaced。
# 返回 {ok, error, merged, replaced, restored, warning, result}
func transact(mutator: Callable = Callable(), allow_merge: bool = true, abort_on_replace: bool = false) -> Dictionary:
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		# 非写者标签：不读写存储，也不当作存档失败
		return {"ok": false, "error": ERR_OTHER_TAB, "aborted": true, "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}
	if not writable:
		return _fail(readonly_reason)
	if backend == null:
		return _fail(ERR_UNAVAILABLE)
	var absorbed_now: Dictionary = {}    # 本次事务并入的他人提交（只有提交成功后才记入 _absorbed_write_ids）
	var forced_base: Dictionary = {}     # 检测到并发提交后：合并后的新基线
	var forced_rev := -1
	var merged := false
	var replaced := false
	var restored := false
	for attempt in MAX_TRANSACT_ATTEMPTS:
		var last_attempt: bool = attempt + 1 >= MAX_TRANSACT_ATTEMPTS
		var stored := _read_slot(MAIN_KEY)
		var state: String = stored["state"]
		if state == "error":
			return _fail(ERR_UNAVAILABLE)
		if state == "newer":
			_set_readonly(ERR_NEWER)
			return _fail(ERR_NEWER)
		if state == "ok":
			_note_revision(stored["doc"])
		var base: Dictionary = data.duplicate(true)
		var basis_rev := -1
		var basis_wid := ""
		if not forced_base.is_empty():
			base = forced_base.duplicate(true)
			basis_rev = forced_rev
			basis_wid = str(base.get("write_id", ""))
		elif state == "ok":
			var sdoc: Dictionary = stored["doc"]
			basis_rev = int(sdoc["revision"])
			basis_wid = str(sdoc.get("write_id", ""))
			var own_unconfirmed: bool = basis_wid != "" and basis_wid == _last_attempt_write_id and basis_wid != str(data.get("write_id", ""))
			# 主存档不是本标签最近确认的那次写入 → 他人写过（多写者兜底模式下 revision 可能回退，不能只比大小）
			var foreign: bool = basis_wid != str(data.get("write_id", "")) and not _absorbed_write_ids.has(basis_wid)
			if own_unconfirmed:
				# 本标签上一次写入已落到主存档但未确认（回滚失败）：以它为准，不算与他人合并
				base = sdoc.duplicate(true)
			elif allow_merge and foreign:
				if str(sdoc.get("lineage", "")) == str(base.get("lineage", "")):
					# team / settings 取 revision 较新的一边；进度集合取并集。只有确实多出进度时才算"合并"
					var union: Dictionary = sanitize(merge(sdoc, base, content) if basis_rev >= baseline_revision else merge(base, sdoc, content), content)
					merged = merged or _progress_differs(union, base)
					absorbed_now[basis_wid] = true
					base = union
				else:
					# 另一标签导入了别的存档（谱系不同）：以它为准，不把本标签的旧进度混进去
					base = sdoc.duplicate(true)
					replaced = true
		elif _fresh_unpersisted:
			# 主存档缺失 / 损坏而内存是从未落盘的新档：先确认备份不是有效存档，绝不用新档覆盖它
			var bk := _read_slot(BACKUP_KEY)
			match str(bk["state"]):
				"ok":
					base = (bk["doc"] as Dictionary).duplicate(true)
					basis_rev = int(base["revision"])
					_note_revision(base)
					restored = true
				"error":
					return _fail(ERR_UNAVAILABLE)
				"newer":
					_set_readonly(ERR_NEWER)
					return _fail(ERR_NEWER)
		if state == "corrupt" and not _quarantine(str(stored["text"]), ""):
			# 覆盖损坏的主存档前先保留原文；保留失败就不覆盖
			return _fail(ERR_WRITE)
		if replaced and abort_on_replace:
			_adopt(base, basis_rev)
			return _abort(ERR_REPLACED, merged, replaced, restored)
		var pre: Dictionary = base.duplicate(true)
		var result: Dictionary = {}
		if mutator.is_valid():
			var r: Variant = mutator.call(base)
			if r is Dictionary:
				result = r
		if result.has("abort"):
			if merged or replaced or restored:
				_adopt(pre, basis_rev)
			return _abort(str(result["abort"]), merged, replaced, restored)
		if bool(result.get("skip_write", false)) and not merged and not replaced and not restored:
			return {"ok": true, "error": "", "merged": false, "replaced": false, "restored": false, "warning": "", "result": result}
		base = sanitize(base, content)
		# revision 不倒退：取读到过的最大值 + 1
		var rev := maxi(maxi(maxi(basis_rev, baseline_revision), int(data.get("revision", 0))), _max_seen_revision) + 1
		var wid := new_id()
		base["revision"] = rev
		base["write_id"] = wid
		base["updated_at"] = now_iso()
		var text := serialize(base)
		var prev_main: String = str(stored["text"]) if state != "missing" else ""
		_last_attempt_write_id = wid
		_note_revision(base)
		var err: String = str(backend.write(MAIN_KEY, text))
		if err != "":
			_failed_write_ids[wid] = true
			return _fail(err)
		if not _verify(MAIN_KEY, text, rev):
			# 读回不一致：只有确认主键仍是本次写入时才回滚（绝不抹掉他人的提交）
			_failed_write_ids[wid] = true
			_rollback(text, wid, prev_main)
			return _fail(ERR_VERIFY)
		# 并发检测 1：其他标签在本次读取主存档之后提交过（备份是它最后一步）
		var bk2 := _read_slot(BACKUP_KEY)
		if bk2["state"] == "corrupt" and not _quarantine("", str(bk2["text"])):
			_failed_write_ids[wid] = true
			_rollback(text, wid, prev_main)
			return _fail(ERR_WRITE)
		if allow_merge and bk2["state"] == "ok":
			var bdoc: Dictionary = bk2["doc"]
			_note_revision(bdoc)
			var bwid: String = str(bdoc.get("write_id", ""))
			var known: bool = bwid == "" or bwid == basis_wid or bwid == str(data.get("write_id", "")) or _is_own_failed(bwid, wid) or _absorbed_write_ids.has(bwid) or absorbed_now.has(bwid)
			if not known:
				# 备份是一次本标签没见过的提交（revision 可能与我们相同，不能只比大小）
				if str(bdoc.get("lineage", "")) != str(pre.get("lineage", "")):
					# 另一标签导入了别的存档：把主键恢复为它的提交，采用它，本次修改作废
					_failed_write_ids[wid] = true
					_rollback(text, wid, prev_main)
					_adopt(bdoc, int(bdoc["revision"]))
					return _abort(ERR_REPLACED, merged, true, restored)
				var newer_backup: bool = int(bdoc["revision"]) >= basis_rev
				var union: Dictionary = sanitize(merge(bdoc, pre, content) if newer_backup else merge(pre, bdoc, content), content)
				absorbed_now[bwid] = true
				if _progress_differs(union, pre):
					_failed_write_ids[wid] = true
					if last_attempt:
						# 重做次数用尽：主键恢复为最近确认的提交，返回可重试错误，绝不带着冲突提交
						_rollback(text, wid, prev_main)
						return _fail(ERR_CONFLICT)
					forced_base = union
					forced_base["write_id"] = wid
					forced_rev = maxi(rev, int(bdoc["revision"]))
					merged = true
					continue
		err = _write_checked(BACKUP_KEY, text, rev)
		if err != "":
			# 备份失败：主键仍是本次写入 → 回滚为当前备份原文；主键已被改写 / 读不出 → 不回滚，按失败返回；
			# 主键是本次写入但回滚失败 → 主存档已是新内容：视为已提交并发 backup_failed（下次加载以主键为准合并）
			_failed_write_ids[wid] = true
			if _rollback(text, wid, prev_main) != "stuck" or not exclusive_writer:
				return _fail(ERR_BACKUP if err == ERR_VERIFY else err)
			_failed_write_ids.erase(wid)
			_absorbed_write_ids.merge(absorbed_now)
			_commit_memory(base, rev)
			_notice(NOTICE_BACKUP_FAILED)
			return {"ok": true, "error": "", "merged": merged, "replaced": replaced, "restored": restored, "warning": ERR_BACKUP, "result": result}
		# 并发检测 2：写完备份后主键必须仍是本次写入；读不出 / 不是自己的一律不当作成功
		var after := _read_slot(MAIN_KEY)
		if after["state"] != "ok":
			_failed_write_ids[wid] = true
			return _fail(ERR_CONFLICT)
		var adoc: Dictionary = after["doc"]
		_note_revision(adoc)
		if str(adoc.get("write_id", "")) != wid:
			_failed_write_ids[wid] = true
			if str(adoc.get("lineage", "")) != str(pre.get("lineage", "")):
				_adopt(adoc, int(adoc["revision"]))
				return _abort(ERR_REPLACED, merged, true, restored)
			if not allow_merge or last_attempt:
				return _fail(ERR_CONFLICT)
			forced_base = sanitize(merge(adoc, pre, content), content)
			absorbed_now[str(adoc.get("write_id", ""))] = true
			forced_base["write_id"] = str(adoc.get("write_id", ""))
			forced_rev = maxi(rev, int(adoc["revision"]))
			merged = true
			continue
		_absorbed_write_ids.merge(absorbed_now)
		_commit_memory(base, rev)
		return {"ok": true, "error": "", "merged": merged, "replaced": replaced, "restored": restored, "warning": "", "result": result}
	return _fail(ERR_CONFLICT)


func _verify(key: String, text: String, revision: int) -> bool:
	var back: Dictionary = backend.read(key)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != text:
		return false
	var dec := decode(text)
	return bool(dec["ok"]) and int((dec["doc"] as Dictionary)["revision"]) == revision


func _commit_memory(doc: Dictionary, rev: int) -> void:
	data = doc
	baseline_revision = rev
	last_error = ""
	_fresh_unpersisted = false


# 放弃写入但采用存储中已确认的内容（合并 / 替换 / 备份恢复后的基线）
func _adopt(doc: Dictionary, rev: int) -> void:
	data = sanitize(doc, content)
	baseline_revision = rev
	_fresh_unpersisted = false


func _abort(code: String, merged: bool, replaced: bool, restored: bool) -> Dictionary:
	return {"ok": false, "error": code, "aborted": true, "merged": merged, "replaced": replaced, "restored": restored, "warning": "", "result": {}}


func _fail(code: String) -> Dictionary:
	last_error = code if code != "" else ERR_WRITE
	return {"ok": false, "error": last_error, "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}


func _set_readonly(reason: String) -> void:
	writable = false
	readonly_reason = reason


func can_export() -> bool:
	if is_readonly_newer():
		return false
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		return true
	return not _fresh_unpersisted and not data.is_empty()


func is_readonly_newer() -> bool:
	return not writable and readonly_reason == ERR_NEWER


func _notice(kind: String) -> void:
	if not notices.has(kind):
		notices.append(kind)


# ---------------------------------------------------------------- 加载

# 返回 {ok: 是否已有可写的有效存档, notices}
func load_save(read_only: bool = false) -> Dictionary:
	if read_only:
		return _load_read_only()
	notices.clear()
	writable = true
	readonly_reason = ""
	last_error = ""
	pending_import = {}
	_fresh_unpersisted = false
	_last_attempt_write_id = ""
	_quarantined.clear()
	_failed_write_ids.clear()
	_absorbed_write_ids.clear()
	_max_seen_revision = -1
	var main := _read_slot(MAIN_KEY)
	var backup := _read_slot(BACKUP_KEY)
	for slot in [main, backup]:
		if (slot as Dictionary)["state"] == "ok":
			_note_revision((slot as Dictionary)["doc"])
	if main["state"] == "newer" or (main["state"] != "ok" and backup["state"] == "newer"):
		# 另一个更新版本的客户端写过存档：不覆盖、不导出，本次只读
		_notice(NOTICE_NEWER)
		_use_fresh()
		_set_readonly(ERR_NEWER)
		last_error = ERR_NEWER
		return _loaded(false)
	if main["state"] == "error" or not probe():
		# 存储不可用：用读得到的有效存档（主存档或备份）或内存新档游玩；之后的写入都会如实失败，
		# 存储恢复后 transact 仍会先确认不覆盖有效存档
		_notice(NOTICE_UNAVAILABLE)
		if main["state"] == "ok":
			_use_doc(main["doc"])
		elif backup["state"] == "ok":
			_use_doc(backup["doc"])
			_notice(NOTICE_RESTORED)
		else:
			_use_fresh()
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	if main["state"] == "ok":
		_use_doc(main["doc"])
		var mdoc: Dictionary = main["doc"]
		if backup["state"] == "ok" and _backup_diverged(mdoc, backup["doc"]):
			# 同谱系的备份与主存档不一致（交错写入或"备份 + 回滚都失败"留下的分叉）：以主键为准合并后重写，不丢任何一边
			var bdoc: Dictionary = backup["doc"]
			var merged_doc: Dictionary = sanitize(merge(mdoc, bdoc, content), content)
			_absorbed_write_ids[str(bdoc.get("write_id", ""))] = true
			data = merged_doc
			baseline_revision = maxi(int(mdoc["revision"]), int(bdoc["revision"]))
			if _progress_differs(merged_doc, mdoc):
				_notice(NOTICE_MERGED)
			_repair_write()
		elif int(main["from_version"]) < SCHEMA_VERSION:
			_repair_write()
		elif backup["state"] != "ok" or int((backup["doc"] as Dictionary)["revision"]) != int(data["revision"]) or str((backup["doc"] as Dictionary).get("write_id", "")) != str(data.get("write_id", "")):
			# 备份落后或损坏（上次写备份失败或中断）：补写备份（损坏的备份先隔离）
			if backup["state"] == "corrupt" and not _quarantine("", str(backup["text"])):
				_notice(NOTICE_BACKUP_FAILED)
			elif backup["state"] != "error" and _write_checked(BACKUP_KEY, str(main["text"]), int(data["revision"])) != "":
				_notice(NOTICE_BACKUP_FAILED)
		return _loaded(last_error == "")
	if backup["state"] == "ok":
		_use_doc(backup["doc"])
		_notice(NOTICE_RESTORED)
		if main["state"] == "corrupt" and not _quarantine(str(main["text"]), ""):
			# 隔离失败：不覆盖损坏的主存档，本次只读
			_notice(NOTICE_UNAVAILABLE)
			_set_readonly(ERR_UNAVAILABLE)
			last_error = ERR_UNAVAILABLE
			return _loaded(false)
		_repair_write()
		return _loaded(last_error == "")
	if backup["state"] == "error":
		# 主存档不可用且备份读不出：不能确定是否还有有效进度 → 只读，不重置
		_notice(NOTICE_UNAVAILABLE)
		_use_fresh()
		_set_readonly(ERR_UNAVAILABLE)
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	if main["state"] == "missing" and backup["state"] == "missing":
		var legacy := _read_legacy()
		_use_fresh()
		if not legacy.is_empty():
			var mig := migrate(legacy, _migration_ctx())
			if bool(mig["ok"]) and validate(mig["doc"]) == "":
				data = sanitize(mig["doc"], content)
				_notice(NOTICE_MIGRATED)
		_repair_write()
		return _loaded(last_error == "")
	# 主存档与备份都无法使用：两份原文隔离成功后才明确提示并从新档开始
	if not _quarantine(str(main["text"]), str(backup["text"])):
		_notice(NOTICE_UNAVAILABLE)
		_use_fresh()
		_set_readonly(ERR_UNAVAILABLE)
		last_error = ERR_UNAVAILABLE
		return _loaded(false)
	_use_fresh()
	_notice(NOTICE_RESET)
	_force_fresh_write()
	return _loaded(last_error == "")


static func _backup_diverged(mdoc: Dictionary, bdoc: Dictionary) -> bool:
	return str(bdoc.get("lineage", "")) == str(mdoc.get("lineage", "")) and str(bdoc.get("write_id", "")) != str(mdoc.get("write_id", ""))


# 合并结果是否比主存档多出进度（用于决定是否提示"已合并"）
static func _progress_differs(a: Dictionary, b: Dictionary) -> bool:
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "unannounced_rewards", "claimed_egg_sources", "eggs", "pending_coop_results", "tips_shown", "rewarded_run_ids", "pending_win_quality"]:
		if (a.get(key, []) as Array).size() != (b.get(key, []) as Array).size():
			return true
	if _egg_progress(a) != _egg_progress(b):
		return true
	for key in ["pve_run_seq", "pve_settled_seq", "egg_marks", "egg_awards_count"]:
		if int(a.get(key, 0)) != int(b.get(key, 0)):
			return true
	var ra: Variant = a.get("active_run", null)
	var rb: Variant = b.get("active_run", null)
	if (str((ra as Dictionary).get("run_id", "")) if ra is Dictionary else "") != (str((rb as Dictionary).get("run_id", "")) if rb is Dictionary else ""):
		return true
	return (a.get("stage_clears", {}) as Dictionary).size() != (b.get("stage_clears", {}) as Dictionary).size()


# 孵化进度摘要（已放入 / 已孵出的蛋数），用于判断合并是否带来了新进度
static func _egg_progress(doc: Dictionary) -> Vector2i:
	var started := 0
	var hatched := 0
	var eggs: Variant = doc.get("eggs", [])
	if eggs is Array:
		for e in eggs:
			if e is Dictionary:
				if EggRules.is_started(e):
					started += 1
				if EggRules.is_hatched(e):
					hatched += 1
	return Vector2i(started, hatched)


# 只读加载（非写者标签）：只读取主存档 / 备份，不探测、不修复、不隔离、不写任何键
func _load_read_only() -> Dictionary:
	notices.clear()
	writable = true
	readonly_reason = ""
	last_error = ""
	pending_import = {}
	var main := _read_slot(MAIN_KEY)
	var backup := _read_slot(BACKUP_KEY)
	if main["state"] == "newer" or (main["state"] != "ok" and backup["state"] == "newer"):
		_notice(NOTICE_NEWER)
		_use_fresh()
		_set_readonly(ERR_NEWER)
		last_error = ERR_NEWER
	elif main["state"] == "ok":
		_use_doc(main["doc"])
	elif backup["state"] == "ok":
		_use_doc(backup["doc"])
	else:
		_use_fresh()
	return _loaded(false)


# 存储中已确认的存档（主存档有效用主存档，否则备份）；都无效返回空
func read_confirmed() -> Dictionary:
	var main := _read_slot(MAIN_KEY)
	if main["state"] == "ok":
		return main["doc"]
	var backup := _read_slot(BACKUP_KEY)
	return backup["doc"] if backup["state"] == "ok" else {}


func _loaded(ok: bool) -> Dictionary:
	return {"ok": ok, "notices": notices.duplicate()}


func _use_doc(doc: Dictionary) -> void:
	data = doc
	baseline_revision = int(doc["revision"])
	_fresh_unpersisted = false


func _use_fresh() -> void:
	data = fresh_doc()
	baseline_revision = -1
	_fresh_unpersisted = true


func _repair_write() -> void:
	var res := transact()
	if not bool(res["ok"]):
		_notice(NOTICE_SAVE_FAILED)
	elif bool(res["merged"]):
		_notice(NOTICE_MERGED)


# 两份都已隔离后的新档写入：此时允许覆盖（备份已确认损坏并保存了原文）
func _force_fresh_write() -> void:
	_fresh_unpersisted = false
	_repair_write()


# 隔离损坏原文：追加到 CORRUPT_KEY 的 {entries: [{slot, text, at}]}（保留最近几条）并读回确认；
# 本次运行已隔离过的同一原文不再重复写入。返回是否已安全保存。
func _quarantine(main_text: String, backup_text: String) -> bool:
	if backend == null:
		return false
	var add: Array = []
	for pair in [["main", main_text], ["backup", backup_text]]:
		var t: String = str(pair[1])
		if t.strip_edges() != "" and not _quarantined.has(sha256_hex(t)):
			add.append({"slot": pair[0], "text": t, "at": now_iso()})
	if add.is_empty():
		return true
	var entries: Array = []
	var old: Dictionary = backend.read(CORRUPT_KEY)
	if bool(old.get("ok", false)):
		var j := JSON.new()
		if j.parse(str(old.get("text", ""))) == OK and j.data is Dictionary and (j.data as Dictionary).get("entries") is Array:
			entries = (j.data as Dictionary)["entries"]
	entries.append_array(add)
	if entries.size() > MAX_QUARANTINE_ENTRIES:
		entries = entries.slice(entries.size() - MAX_QUARANTINE_ENTRIES)
	var blob := JSON.stringify({"entries": entries})
	if str(backend.write(CORRUPT_KEY, blob)) != "":
		return false
	var back: Dictionary = backend.read(CORRUPT_KEY)
	if not bool(back.get("ok", false)) or str(back.get("text", "")) != blob:
		return false
	for e in add:
		_quarantined[sha256_hex(str((e as Dictionary)["text"]))] = true
	return true


# 旧版（v0）数据：选队预览保存的队伍（JSON 数组）与设置
func _read_legacy() -> Dictionary:
	if backend == null:
		return {}
	var team_res: Dictionary = backend.read(LEGACY_TEAM_KEY)
	if not bool(team_res.get("ok", false)) or str(team_res.get("text", "")).strip_edges() == "":
		return {}
	var json := JSON.new()
	if json.parse(str(team_res["text"])) != OK or not json.data is Array:
		return {}
	var v0 := {"schema_version": 0, "team": json.data}
	var set_res: Dictionary = backend.read(LEGACY_SETTINGS_KEY)
	if bool(set_res.get("ok", false)) and str(set_res.get("text", "")) != "":
		var sj := JSON.new()
		if sj.parse(str(set_res["text"])) == OK and sj.data is Dictionary:
			v0["settings"] = sj.data
	return v0


# ---------------------------------------------------------------- 导出 / 导入

# 导出：{format, schema_version, exported_at, checksum: SHA-256(payload), payload: 存档 JSON 文本}
# 包含蛋、孵化计时、奖励源、印记与保底；不含合作领取凭据、房间会话令牌、恢复票据。
# 只读（存档来自更新版本）时不导出：内存里只是占位新档，导出它会误导玩家。
func export_text() -> Dictionary:
	if is_readonly_newer():
		return {"ok": false, "text": "", "error": ERR_NEWER}
	var doc: Dictionary = data
	if writer_gate.is_valid() and not bool(writer_gate.call()):
		# 非写者标签：导出存储中已确认的内容（写者标签可能已经推进了进度）
		doc = read_confirmed()
	elif _fresh_unpersisted:
		# 内存里只是从未落盘的占位新档（存储不可用 / 只读时）：导出它会让玩家误以为是自己的进度
		doc = {}
	if doc.is_empty():
		return {"ok": false, "text": "", "error": "no_data"}
	# 合作结算凭据（claim_token）只留在本机：导出文件不带任何房间 / 领取凭据
	var exported: Dictionary = doc.duplicate(true)
	exported["pending_coop_results"] = []
	var payload := serialize(exported)
	var env := {
		"format": EXPORT_FORMAT,
		"schema_version": SCHEMA_VERSION,
		"exported_at": now_iso(),
		"checksum": sha256_hex(payload),
		"payload": payload,
	}
	return {"ok": true, "text": JSON.stringify(env, "\t", false), "error": ""}


# 导入第一步：校验大小、格式、版本、checksum 与存档内容，成功后暂存待确认。
# 返回 {ok, error, summary}；error ∈ IMPORT_ERRORS
func preview_import(text: String) -> Dictionary:
	pending_import = {}
	if text.length() > MAX_IMPORT_BYTES or text.to_utf8_buffer().size() > MAX_IMPORT_BYTES:
		return {"ok": false, "error": "too_large", "summary": {}}
	if text.strip_edges() == "":
		return {"ok": false, "error": "empty", "summary": {}}
	var json := JSON.new()
	if json.parse(text.strip_edges()) != OK or not json.data is Dictionary:
		return {"ok": false, "error": "bad_json", "summary": {}}
	var env: Dictionary = json.data
	var env_fmt: Variant = env.get("format", "")
	if not (env_fmt is String and env_fmt == EXPORT_FORMAT):
		return {"ok": false, "error": "bad_format", "summary": {}}
	var ver: Variant = env.get("schema_version", null)
	if not _is_uint(ver) or int(ver) < 1:
		return {"ok": false, "error": "bad_version", "summary": {}}
	if int(ver) > SCHEMA_VERSION:
		return {"ok": false, "error": "version_too_new", "summary": {}}
	var payload: Variant = env.get("payload", null)
	var checksum: Variant = env.get("checksum", null)
	if not payload is String or not checksum is String:
		return {"ok": false, "error": "bad_format", "summary": {}}
	if sha256_hex(str(payload)) != str(checksum).to_lower():
		return {"ok": false, "error": "checksum_mismatch", "summary": {}}
	var pj := JSON.new()
	if pj.parse(str(payload)) != OK or not pj.data is Dictionary:
		return {"ok": false, "error": "bad_payload", "summary": {}}
	if not _is_uint((pj.data as Dictionary).get("schema_version")) or int((pj.data as Dictionary)["schema_version"]) != int(ver):
		return {"ok": false, "error": "bad_version", "summary": {}}
	var dec := decode(str(payload))
	if not bool(dec["ok"]):
		return {"ok": false, "error": "version_too_new" if str(dec["error"]) == ERR_NEWER else "bad_payload", "summary": {}}
	pending_import = dec["doc"]
	return {"ok": true, "error": "", "summary": summarize(pending_import)}


# 导入第二步（玩家确认覆盖后）：整体替换并按正常写入顺序保存。
# 轮换 lineage：其他标签里旧谱系的内存进度不会再与它合并（不会悄悄撤销这次导入）。
func confirm_import() -> Dictionary:
	if pending_import.is_empty():
		return {"ok": false, "error": "no_pending_import", "merged": false, "replaced": false, "restored": false, "warning": "", "result": {}}
	var incoming: Dictionary = pending_import.duplicate(true)
	incoming["lineage"] = new_id()
	incoming["unannounced_rewards"] = []
	var replace_all := func(doc: Dictionary) -> Dictionary:
		# 合作结算凭据属于"本机 + 席位"，不属于存档内容（导出时已去掉）：导入时保留本机未领取的凭据，避免奖励丢失
		var keep_claims: Variant = doc.get("pending_coop_results", [])
		doc.clear()
		doc.merge(incoming, true)
		if keep_claims is Array and not (keep_claims as Array).is_empty():
			doc["pending_coop_results"] = (keep_claims as Array).duplicate(true)
		return {}
	var res := transact(replace_all, false)
	if bool(res["ok"]):
		pending_import = {}
	return res


func cancel_import() -> void:
	pending_import = {}


func summarize(doc: Dictionary) -> Dictionary:
	return {
		"unlocked": (doc.get("unlocked", []) as Array).size(),
		"total_families": content.families.size(),
		"cleared": (doc.get("stage_clears", {}) as Dictionary).size(),   # 旧版首通（历史）
		"total_stages": 0,
		"wins": _total_wins(doc),
		"seen": (doc.get("seen", []) as Array).size(),
		"updated_at": str(doc.get("updated_at", "")),
		"team": (doc.get("team", []) as Array).duplicate(),
		"same_player": str(doc.get("player_id", "")) == str(data.get("player_id", "")),
		"eggs": (doc.get("eggs", []) as Array).size(),
		"egg_marks": int(doc.get("egg_marks", 0)),
		"pending_quality": (doc.get("pending_win_quality", []) as Array).duplicate(),
		"active_run": doc.get("active_run", null) is Dictionary,
	}


# 单人随机挑战累计胜场（统计）
static func _total_wins(doc: Dictionary) -> int:
	var total := 0
	var stats: Variant = doc.get("pve_stats", {})
	if stats is Dictionary:
		for d in stats:
			var e: Variant = (stats as Dictionary)[d]
			if e is Dictionary:
				total += int((e as Dictionary).get("wins", 0))
	return total
