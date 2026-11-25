extends RefCounted

# 孵蛋规则（纯数据与纯逻辑，不依赖 Node；docs/egg_hatching_progression.md、docs/v6_contract.md 第 1、4 节）：
# - 奖励源 ID（每场唯一）：单人 pve:<run_id>；合作 coop:<battle_id>。旧版 stage:<id>:first_clear / daily:<日期>:<slot>
#   只作为历史（claimed_egg_sources、旧蛋的 source_reward_id），不再发新奖励。
# - 每场完成的冒险和每场合作胜利 +1 印记。败局品质 0，胜场按难度 0 / 1 / 2；第 3 枚印记在同一次存档修改中：
#   记录奖励源 → 按三场品质分之和查 quality_weights 抽稀有度 → 在该池未拥有进化线中抽取 → 生成蛋 →
#   清空 pending_win_quality、egg_marks 归 0、egg_awards_count +1、更新 rare_drought（award_win）。
# - 抽蛋：确定性随机数 = SHA-256(player_id + ":" + egg_awards_count) 派生（同一档同一序号结果唯一，重放不变）；
#   第 10 颗保底稀有；所中池已空 → 按 empty_pool_cycle（稀有 → 珍稀 → 常见 → 稀有）找仍有内容的池；全部拥有 → 纪念蛋。
# - 孵化：获得蛋后可立即点开；同一次修改中写孵化时间并解锁进化线。
#   旧存档中已经开始计时的蛋同样可立即孵化；重复孵化不再改动。
# 不变量：所有已发奖胜场 = 3 × 胜场换来的蛋数 + egg_marks；pending_win_quality.size() == egg_marks。
# 这里的函数只修改传入的存档字典（由 save_store.transact 的副本承载），不读写存储。

const TIER_COMMON := "common"
const TIER_UNCOMMON := "uncommon"
const TIER_RARE := "rare"
const TIER_LEGENDARY := "legendary"
const TIER_COMMEMORATIVE := "commemorative"
const MARKS_PER_EGG := 3
const BAG_VISIBLE := 9                 # 背包最多显示 9 颗待孵蛋，其余留在队列
const MAX_ID_LENGTH := 64
const MAX_PENDING_COOP := 16
const MAX_ANOMALIES := 8
const MAX_REWARDED := 256              # rewarded_run_ids 只保留最近这么多个（只作显示 / 兜底防重；幂等不依赖它）
const UNKNOWN_TIME := "1970-01-01T00:00:00Z"
const TIP_EGG_RULES := "egg_rules"     # v1 老档升级后的规则变化说明（首通改为孵蛋）
const TIP_INCUBATOR := "incubator"     # 第一次获得蛋时的孵化器提示
const TIP_PVE_INTRO := "pve_intro"     # v1 / v2 老档升级后：AI 挑战改为难度随机
const TIPS: Array[String] = [TIP_EGG_RULES, TIP_INCUBATOR, TIP_PVE_INTRO]
const ANOMALY_ROLLBACK := "rollback"
const ANOMALY_FORWARD := "forward_jump"
const ANOMALY_REBASE := "clock_rebased"     # 本机时间落后存档下限超过 1 天：视为时钟已纠正，孵化计时整体平移

# 难度与品质分（docs/v6_contract.md 第 1 节；顺序固定）
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const QUALITY := {"easy": 0, "normal": 1, "hard": 2}
const KIND_PVE := "pve"
const KIND_COOP := "coop"

# 错误码（UI：progress.egg.error.<code>）
const ERR_EGG_UNKNOWN := "egg_unknown"
const ERR_INCUBATOR_BUSY := "incubator_busy"
const ERR_EGG_STARTED := "egg_started"
const ERR_EGG_NOT_STARTED := "egg_not_started"
const ERR_EGG_NOT_READY := "egg_not_ready"
const EGG_ERRORS: Array[String] = [ERR_EGG_UNKNOWN, ERR_INCUBATOR_BUSY, ERR_EGG_STARTED, ERR_EGG_NOT_STARTED, ERR_EGG_NOT_READY]


# ---------------------------------------------------------------- 确定性随机数

# SHA-256 摘要派生的随机数流：每次取 4 字节（大端）作 32 位无符号整数；用完后对 "种子#轮次" 再哈希。
class DigestRng extends RefCounted:
	var _seed := ""
	var _bytes := PackedByteArray()
	var _pos := 0
	var _round := 0

	func _init(seed_text: String) -> void:
		_seed = seed_text
		_bytes = _digest(seed_text)

	static func _digest(text: String) -> PackedByteArray:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(text.to_utf8_buffer())
		return ctx.finish()

	func next_u32() -> int:
		if _pos + 4 > _bytes.size():
			_round += 1
			_bytes = _digest("%s#%d" % [_seed, _round])
			_pos = 0
		var v: int = (int(_bytes[_pos]) << 24) | (int(_bytes[_pos + 1]) << 16) | (int(_bytes[_pos + 2]) << 8) | int(_bytes[_pos + 3])
		_pos += 4
		return v

	# [0, 1) 均匀
	func next_unit() -> float:
		return float(next_u32()) / 4294967296.0


static func rng_for(player_id: String, award_index: int) -> DigestRng:
	return DigestRng.new("%s:%d" % [player_id, award_index])


static func pick_index(u: float, n: int) -> int:
	if n <= 0:
		return -1
	return clampi(int(floor(u * float(n))), 0, n - 1)


static func sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


# 蛋 id：由 player_id 与获得序号确定（稳定、可校验）
static func egg_id_for(player_id: String, seq: int) -> String:
	return sha256_hex("%s:egg:%d" % [player_id, seq]).substr(0, 32)


# ---------------------------------------------------------------- 奖励源 ID

static func pve_source(run_id: String) -> String:
	return "pve:%s" % run_id


static func coop_source(battle_id: String) -> String:
	return "coop:%s" % battle_id


static func is_safe_id(text: String) -> bool:
	if text == "" or text.length() > MAX_ID_LENGTH:
		return false
	for i in text.length():
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.".contains(text[i]):
			return false
	return true


static func is_difficulty(v: Variant) -> bool:
	return v is String and DIFFICULTIES.has(str(v))


static func quality_of(difficulty: String) -> int:
	return int(QUALITY.get(difficulty, 0))


# {kind: "pve" | "coop" | "stage" | "daily" | "", id（run_id / battle_id / stage_id）, date, slot}
# stage / daily 为旧版历史奖励源，只用于识别旧蛋与 claimed_egg_sources，不再发奖。
static func parse_source(source_id: String) -> Dictionary:
	var out := {"kind": "", "id": "", "date": "", "slot": -1}
	if source_id.begins_with("pve:"):
		var rid := source_id.substr(4)
		if _is_hex32(rid):
			out["kind"] = KIND_PVE
			out["id"] = rid
	elif source_id.begins_with("coop:"):
		var bid := source_id.substr(5)
		if is_safe_id(bid):
			out["kind"] = KIND_COOP
			out["id"] = bid
	elif source_id.begins_with("stage:") and source_id.ends_with(":first_clear"):
		var sid := source_id.substr(6, source_id.length() - 6 - ":first_clear".length())
		if is_safe_id(sid):
			out["kind"] = "stage"
			out["id"] = sid
	elif source_id.begins_with("daily:") and source_id.length() == "daily:YYYY-MM-DD:0".length():
		var date := source_id.substr(6, 10)
		var tail := source_id.substr(16)
		if is_date(date) and tail.length() == 2 and tail[0] == ":" and "012".contains(tail[1]):
			out["kind"] = "daily"
			out["date"] = date
			out["slot"] = int(tail[1])
	return out


static func is_source_id(source_id: String) -> bool:
	return str(parse_source(source_id)["kind"]) != ""


# 新规则下的奖励源（pve / coop）：只有这些进入 rewarded_run_ids
static func is_win_source(source_id: String) -> bool:
	return str(parse_source(source_id)["kind"]) in [KIND_PVE, KIND_COOP]


# YYYY-MM-DD（合法日期）
static func is_date(text: String) -> bool:
	if text.length() != 10:
		return false
	return is_utc_iso(text + "T00:00:00Z")


static func is_utc_iso(text: String) -> bool:
	if text.length() != 20 or not text.ends_with("Z") or text[10] != "T":
		return false
	for i in 19:
		if i in [4, 7]:
			if text[i] != "-":
				return false
		elif i in [13, 16]:
			if text[i] != ":":
				return false
		elif i != 10 and not "0123456789".contains(text[i]):
			return false
	var y := int(text.substr(0, 4))
	var mo := int(text.substr(5, 2))
	var dd := int(text.substr(8, 2))
	if mo < 1 or mo > 12 or dd < 1 or int(text.substr(11, 2)) > 23 or int(text.substr(14, 2)) > 59 or int(text.substr(17, 2)) > 59:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var leap := (y % 4 == 0 and y % 100 != 0) or y % 400 == 0
	var max_day: int = 29 if mo == 2 and leap else int(days[mo - 1])
	return dd <= max_day


static func iso_utc(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix, false) + "Z"


# UTC 时间文本 → Unix 秒；不合法返回 -1
static func unix_of(iso: Variant) -> int:
	if not iso is String or not is_utc_iso(str(iso)):
		return -1
	return int(Time.get_unix_time_from_datetime_string(str(iso).trim_suffix("Z")))


static func utc_date(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix, false).substr(0, 10)


# ---------------------------------------------------------------- 查询

static func eggs_of(doc: Dictionary) -> Array:
	var v: Variant = doc.get("eggs", [])
	return v if v is Array else []


static func find_egg(doc: Dictionary, egg_id: String) -> Dictionary:
	for e in eggs_of(doc):
		if e is Dictionary and str((e as Dictionary).get("egg_id", "")) == egg_id:
			return e
	return {}


static func egg_for_source(doc: Dictionary, source_id: String) -> Dictionary:
	for e in eggs_of(doc):
		if e is Dictionary and str((e as Dictionary).get("source_reward_id", "")) == source_id:
			return e
	return {}


static func is_started(egg: Dictionary) -> bool:
	return egg.get("started_at_utc", null) is String and str(egg["started_at_utc"]) != ""


static func is_hatched(egg: Dictionary) -> bool:
	return egg.get("hatched_at_utc", null) is String and str(egg["hatched_at_utc"]) != ""


static func is_commemorative(egg: Dictionary) -> bool:
	return bool(egg.get("commemorative", false))


# 孵化中（已放入、未孵出；含已到时间等待轻点的）的蛋，按完成时间排序
static func incubating(doc: Dictionary) -> Array:
	var out: Array = []
	for e in eggs_of(doc):
		var egg: Dictionary = e
		if is_started(egg) and not is_hatched(egg):
			out.append(egg)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: int = unix_of(a.get("ready_at_utc", ""))
		var rb: int = unix_of(b.get("ready_at_utc", ""))
		return ra < rb if ra != rb else int(a.get("seq", 0)) < int(b.get("seq", 0)))
	return out


# 背包中尚未孵化的蛋（包括旧存档中已放入孵化器的蛋）
static func queued(doc: Dictionary) -> Array:
	var out: Array = []
	for e in eggs_of(doc):
		var egg: Dictionary = e
		if not is_hatched(egg):
			out.append(egg)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	return out


static func remaining_sec(egg: Dictionary, now_unix: int) -> int:
	if not is_started(egg):
		return int(egg.get("duration_sec", 0))
	var ready: int = unix_of(egg.get("ready_at_utc", ""))
	return maxi(0, ready - now_unix) if ready >= 0 else 0


# "拥有" = 已解锁，或已有一颗尚未孵化的蛋（抽蛋不重复）
static func owned_families(doc: Dictionary) -> Dictionary:
	var owned := {}
	var unlocked: Variant = doc.get("unlocked", [])
	if unlocked is Array:
		for fam in unlocked:
			owned[str(fam)] = true
	for e in eggs_of(doc):
		var egg: Dictionary = e
		if not is_commemorative(egg) and str(egg.get("family_id", "")) != "":
			owned[str(egg["family_id"])] = true
	return owned


static func available_by_tier(doc: Dictionary, idx, adventure_only: bool = true) -> Dictionary:
	var owned := owned_families(doc)
	var out := {}
	for tier in idx.egg_tier_order:
		var list: Array = []
		var families: Array = idx.egg_tier_families(str(tier))
		if adventure_only:
			families = idx.adventure_families_from(families)
		for fam in families:
			if not owned.has(str(fam)):
				list.append(str(fam))
		out[str(tier)] = list
	return out


# 距离稀有保底最多还差几颗（含下一颗）；稀有池已全部拥有时返回 -1
static func pity_remaining(doc: Dictionary, idx) -> int:
	var avail := available_by_tier(doc, idx)
	if (avail.get(TIER_RARE, []) as Array).is_empty():
		return -1
	return maxi(1, int(idx.rare_pity) - int(doc.get("rare_drought", 0)))


# ---------------------------------------------------------------- 抽蛋与发放

# 品质分之和 → 稀有度权重（内容表 quality_weights；传说池恒为 0）
static func tier_weights(idx, quality_sum: int) -> Dictionary:
	return idx.quality_tier_weights(quality_sum)


# 品质分之和对应的概率 {common, uncommon, rare}（归一化；不含保底 / 空池循环，供界面展示）
static func odds_for(idx, quality_sum: int) -> Dictionary:
	var w: Dictionary = tier_weights(idx, quality_sum)
	var total := 0.0
	for t in [TIER_COMMON, TIER_UNCOMMON, TIER_RARE, TIER_LEGENDARY]:
		total += float(w.get(t, 0.0))
	var out := {}
	for t in [TIER_COMMON, TIER_UNCOMMON, TIER_RARE, TIER_LEGENDARY]:
		out[t] = float(w.get(t, 0.0)) / total if total > 0.0 else 0.0
	return out


static func _weighted_tier(idx, u: float, weights: Dictionary = {}) -> String:
	var w: Dictionary = weights if not weights.is_empty() else tier_weights(idx, 0)
	var total := 0.0
	for tier in idx.egg_tier_order:
		total += maxf(0.0, float(w.get(str(tier), 0.0)))
	if total <= 0.0:
		return TIER_COMMON
	var acc := 0.0
	var last := ""
	for tier in idx.egg_tier_order:
		var tw: float = maxf(0.0, float(w.get(str(tier), 0.0)))
		if tw <= 0.0:
			continue
		last = str(tier)
		acc += tw / total
		if u < acc:
			return str(tier)
	return last


# 所中池已空：按循环顺序（稀有 → 珍稀 → 常见 → 稀有）找下一个仍有未拥有内容的池
static func _cycle_tier(idx, tier: String, avail: Dictionary) -> String:
	var cycle: Array = idx.egg_empty_cycle
	if cycle.is_empty():
		return ""
	var pos: int = cycle.find(tier)
	for i in cycle.size():
		var t: String = str(cycle[(pos + 1 + i) % cycle.size()]) if pos >= 0 else str(cycle[i])
		if not (avail.get(t, []) as Array).is_empty():
			return t
	return ""


# 确定性抽一颗蛋（不修改 doc）：quality_sum 为三场品质分之和（0..6）。返回 {egg, drought_after, pity}
static func draw_egg(doc: Dictionary, idx, source_id: String, at_iso: String, quality_sum: int = 0, encountered: Array = []) -> Dictionary:
	var seq: int = int(doc.get("egg_awards_count", 0))
	var pid: String = str(doc.get("player_id", ""))
	var rng := rng_for(pid, seq)
	# 两个随机数总是都取：结果只取决于 player_id、序号与品质分之和
	var u_tier := rng.next_unit()
	var u_pick := rng.next_unit()
	var u_encounter := rng.next_unit()
	var avail := available_by_tier(doc, idx, true)
	var drought: int = int(doc.get("rare_drought", 0))
	var rare_left: int = (avail.get(TIER_RARE, []) as Array).size()
	var any_left := false
	for t in avail:
		if not (avail[t] as Array).is_empty():
			any_left = true
	var tier := ""
	var pity := false
	if any_left:
		if drought >= int(idx.rare_pity) - 1 and rare_left > 0:
			tier = TIER_RARE
			pity = true
		else:
			tier = _weighted_tier(idx, u_tier, tier_weights(idx, quality_sum))
			if (avail.get(tier, []) as Array).is_empty():
				tier = _cycle_tier(idx, tier, avail)
	# 本场真正遇到的、尚未拥有的对手有 35% 定向机会；抽中时仍按其真实稀有度展示。
	# 这项加成不改变第十颗稀有保底。
	var bonus_families: Array = []
	for raw in encountered:
		var fam: String = str(raw)
		var family_tier: String = idx.tier_of_family(fam)
		if family_tier != "" and (avail.get(family_tier, []) as Array).has(fam) and not bonus_families.has(fam):
			bonus_families.append(fam)
	var bonus_family := ""
	if not pity and not bonus_families.is_empty() and u_encounter < 0.35:
		bonus_family = str(bonus_families[pick_index(u_pick, bonus_families.size())])
		tier = idx.tier_of_family(bonus_family)
	var egg := {
		"egg_id": egg_id_for(pid, seq),
		"seq": seq,
		"source_reward_id": source_id,
		"tier": TIER_COMMEMORATIVE,
		"family_id": "",
		"commemorative": true,
		"duration_sec": int(idx.commemorative_hatch_sec),
		"awarded_at_utc": at_iso,
		"started_at_utc": null,
		"ready_at_utc": null,
		"hatched_at_utc": null,
	}
	if tier != "":
		var list: Array = avail[tier]
		egg["tier"] = tier
		egg["family_id"] = bonus_family if bonus_family != "" else str(list[pick_index(u_pick, list.size())])
		egg["commemorative"] = false
		egg["duration_sec"] = int(idx.egg_tier_hatch_sec(tier))
	# 保底计数：抽到稀有或稀有池已空 → 清零；否则 +1
	var drought_after: int = 0 if (tier == TIER_RARE or tier == TIER_LEGENDARY or rare_left == 0) else drought + 1
	return {"egg": egg, "drought_after": drought_after, "pity": pity}


static func pending_quality_of(doc: Dictionary) -> Array:
	var v: Variant = doc.get("pending_win_quality", [])
	return v if v is Array else []


static func quality_sum(list: Array) -> int:
	var total := 0
	for q in list:
		total += int(q)
	return total


# 该奖励源是否已发过奖（最近的 rewarded_run_ids 或已有以它为来源的蛋）
static func is_rewarded(doc: Dictionary, source_id: String) -> bool:
	var list: Variant = doc.get("rewarded_run_ids", [])
	if list is Array and (list as Array).has(source_id):
		return true
	return not egg_for_source(doc, source_id).is_empty()


# 记一场胜利（在同一次存档修改中完成：奖励源 / 印记 / 品质分 / 第三场抽蛋 / 计数 / 保底）。
# 返回 {gained: 本次新记, already: 之前已记, egg_marks, pending_quality: 修改后的待计品质分, quality, egg: 本次获得的蛋（可能为空）}
static func award_win(doc: Dictionary, source_id: String, difficulty: String, idx, at_iso: String, encountered: Array = [], won: bool = true) -> Dictionary:
	var q := quality_of(difficulty) if won else 0
	if is_rewarded(doc, source_id):
		return {"gained": false, "already": true, "egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": pending_quality_of(doc).duplicate(),
			"quality": q, "egg": egg_for_source(doc, source_id).duplicate()}
	if not doc.get("rewarded_run_ids") is Array:
		doc["rewarded_run_ids"] = []
	if not doc.get("rewarded_difficulty") is Dictionary:
		doc["rewarded_difficulty"] = {}
	if not doc.get("pending_win_quality") is Array:
		doc["pending_win_quality"] = []
	var rewarded: Array = doc["rewarded_run_ids"]
	var diffs: Dictionary = doc["rewarded_difficulty"]
	rewarded.append(source_id)
	diffs[source_id] = difficulty
	while rewarded.size() > MAX_REWARDED:
		var expired := str(rewarded.pop_front())
		diffs.erase(expired)
		var outcomes: Dictionary = doc.get("rewarded_pve_results", {})
		outcomes.erase(expired)
	var pending: Array = doc["pending_win_quality"]
	pending.append(q)
	var candidates: Array = doc.get("pending_encounter_families", [])
	for raw in encountered:
		var fam: String = str(raw)
		if idx.tier_of_family(fam) != "" and not candidates.has(fam):
			candidates.append(fam)
	doc["pending_encounter_families"] = candidates
	var marks: int = int(doc.get("egg_marks", 0)) + 1
	var egg := {}
	if marks >= MARKS_PER_EGG:
		var total := quality_sum(pending)
		var d := draw_egg(doc, idx, source_id, at_iso, total, candidates)
		egg = d["egg"]
		(doc["eggs"] as Array).append(egg)
		doc["egg_awards_count"] = int(doc.get("egg_awards_count", 0)) + 1
		doc["rare_drought"] = int(d["drought_after"])
		marks = 0
		pending.clear()
		candidates.clear()
	doc["egg_marks"] = marks
	return {"gained": true, "already": false, "egg_marks": marks, "pending_quality": pending.duplicate(), "quality": q, "egg": egg.duplicate()}


# ---------------------------------------------------------------- 孵化

# 放入孵化器（1 个槽）：写入绝对的开始 / 完成时间
static func start_incubation(doc: Dictionary, egg_id: String, now_unix: int) -> Dictionary:
	var egg := find_egg(doc, egg_id)
	if egg.is_empty():
		return {"ok": false, "error": ERR_EGG_UNKNOWN}
	if is_started(egg):
		return {"ok": false, "error": ERR_EGG_STARTED}
	if not incubating(doc).is_empty():
		return {"ok": false, "error": ERR_INCUBATOR_BUSY}
	egg["started_at_utc"] = iso_utc(now_unix)
	egg["ready_at_utc"] = iso_utc(now_unix + int(egg.get("duration_sec", 0)))
	doc["incubator_egg_id"] = egg_id
	return {"ok": true, "error": ""}


# 孵化揭晓：同一次修改中写 hatched_at_utc 并解锁进化线；已孵化 → already（不重复解锁）
static func hatch(doc: Dictionary, egg_id: String, now_unix: int) -> Dictionary:
	var egg := find_egg(doc, egg_id)
	if egg.is_empty():
		return {"ok": false, "error": ERR_EGG_UNKNOWN, "already": false, "family_id": "", "newly_unlocked": false}
	var fam: String = str(egg.get("family_id", ""))
	if is_hatched(egg):
		return {"ok": true, "error": "", "already": true, "family_id": fam, "newly_unlocked": false}
	# 保留旧存档字段的形状，但取消计时门槛；日期保持与旧版校验兼容。
	egg["started_at_utc"] = iso_utc(now_unix - int(egg.get("duration_sec", 0)))
	egg["ready_at_utc"] = iso_utc(now_unix)
	egg["hatched_at_utc"] = iso_utc(now_unix)
	var newly := false
	if not is_commemorative(egg) and fam != "":
		var unlocked: Array = doc["unlocked"]
		if not unlocked.has(fam):
			unlocked.append(fam)
			newly = true
	var left := incubating(doc)
	doc["incubator_egg_id"] = str((left[0] as Dictionary)["egg_id"]) if not left.is_empty() else null
	return {"ok": true, "error": "", "already": false, "family_id": fam, "newly_unlocked": newly}


# UI 用的公开信息：孵出之前不含 family_id（不泄露具体宝可梦）
static func public_egg(egg: Dictionary, now_unix: int) -> Dictionary:
	if egg.is_empty():
		return {}
	var out := {
		"egg_id": str(egg.get("egg_id", "")),
		"seq": int(egg.get("seq", 0)),
		"tier": str(egg.get("tier", "")),
		"commemorative": is_commemorative(egg),
		"duration_sec": int(egg.get("duration_sec", 0)),
		"source_reward_id": str(egg.get("source_reward_id", "")),
		"started": is_started(egg),
		"hatched": is_hatched(egg),
		"remaining_sec": 0,
		"ready": not is_hatched(egg),
		"ready_at_utc": egg.get("ready_at_utc", null),
	}
	if is_hatched(egg):
		out["family_id"] = str(egg.get("family_id", ""))
	return out


# ---------------------------------------------------------------- 规范化与合并（save_store 调用）

static func _uint(v: Variant, fallback: int = 0) -> int:
	if v is int and int(v) >= 0:
		return int(v)
	if v is float and is_finite(float(v)) and float(v) >= 0.0 and float(v) == floorf(float(v)) and float(v) < 9.0e15:
		return int(v)
	return fallback


static func _time_or_null(v: Variant) -> Variant:
	return str(v) if v is String and is_utc_iso(str(v)) else null


# 规范化存档里的孵蛋字段（raw → out）；返回已孵出的进化线（并入 unlocked，修复"孵出却未解锁"）
static func sanitize_into(raw: Dictionary, out: Dictionary, idx) -> Array:
	var eggs: Array = []
	var ids := {}
	var max_seq := -1
	var hatched_families: Array = []
	var raw_eggs: Variant = raw.get("eggs", [])
	if raw_eggs is Array:
		for e in raw_eggs:
			if not e is Dictionary:
				continue
			var re: Dictionary = e
			var eid: Variant = re.get("egg_id", "")
			var src: Variant = re.get("source_reward_id", "")
			if not (eid is String and _is_hex32(str(eid))) or ids.has(str(eid)) or not (src is String and is_source_id(str(src))):
				continue
			var tier: String = str(re.get("tier", "")) if re.get("tier", "") is String else ""
			var fam_raw: Variant = re.get("family_id", "")
			var fam: String = idx.map_family(str(fam_raw)) if fam_raw is String else ""
			var commemorative: bool = tier == TIER_COMMEMORATIVE or bool(re.get("commemorative", false) is bool and re.get("commemorative", false))
			if not commemorative and (not idx.egg_tier_order.has(tier) or not idx.has_family(fam)):
				# 内容调整后不再存在的进化线：改为纪念蛋，绝不吞掉玩家的蛋
				commemorative = true
			if commemorative:
				tier = TIER_COMMEMORATIVE
				fam = ""
			var default_sec: int = int(idx.commemorative_hatch_sec) if commemorative else int(idx.egg_tier_hatch_sec(tier))
			var duration: int = _uint(re.get("duration_sec", 0), 0)
			# 时长不超过该稀有度的配置值（手改存档不能把完成时间拉到无法解析的未来）
			if duration <= 0 or duration > default_sec:
				duration = default_sec
			var seq: int = _uint(re.get("seq", -1), -1)
			if seq < 0:
				seq = max_seq + 1
			max_seq = maxi(max_seq, seq)
			var started: Variant = _time_or_null(re.get("started_at_utc", null))
			var ready: Variant = null
			var hatched: Variant = null
			if started != null:
				ready = iso_utc(unix_of(started) + duration)
				hatched = _time_or_null(re.get("hatched_at_utc", null))
				if hatched != null and unix_of(hatched) < unix_of(ready):
					hatched = ready
			var awarded: Variant = _time_or_null(re.get("awarded_at_utc", null))
			ids[str(eid)] = true
			eggs.append({
				"egg_id": str(eid),
				"seq": seq,
				"source_reward_id": str(src),
				"tier": tier,
				"family_id": fam,
				"commemorative": commemorative,
				"duration_sec": duration,
				"awarded_at_utc": awarded if awarded != null else UNKNOWN_TIME,
				"started_at_utc": started,
				"ready_at_utc": ready,
				"hatched_at_utc": hatched,
			})
			if hatched != null and fam != "":
				hatched_families.append(fam)
	eggs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["seq"]) < int(b["seq"]))
	out["eggs"] = eggs
	var sources: Array = []
	var seen_src := {}
	var raw_src: Variant = raw.get("claimed_egg_sources", [])
	if raw_src is Array:
		for s in raw_src:
			if s is String and is_source_id(str(s)) and not seen_src.has(str(s)):
				seen_src[str(s)] = true
				sources.append(str(s))
	out["claimed_egg_sources"] = sources
	out["egg_marks"] = clampi(_uint(raw.get("egg_marks", 0)), 0, MARKS_PER_EGG - 1)
	out["egg_awards_count"] = maxi(maxi(_uint(raw.get("egg_awards_count", 0)), eggs.size()), max_seq + 1)
	out["rare_drought"] = clampi(_uint(raw.get("rare_drought", 0)), 0, maxi(0, int(idx.rare_pity) - 1))
	# 孵化槽：必须指向一颗已放入、未孵出的蛋；否则取最早完成的那颗（多标签兜底合并后可能有多颗在孵）
	var inc_raw: Variant = raw.get("incubator_egg_id", null)
	var inc: Variant = null
	var active := incubating(out)
	for egg in active:
		if inc_raw is String and str((egg as Dictionary)["egg_id"]) == str(inc_raw):
			inc = str(inc_raw)
	if inc == null and not active.is_empty():
		inc = str((active[0] as Dictionary)["egg_id"])
	out["incubator_egg_id"] = inc
	var floor_raw: Variant = raw.get("time_floor_utc", "")
	out["time_floor_utc"] = str(floor_raw) if floor_raw is String and is_utc_iso(str(floor_raw)) else UNKNOWN_TIME
	out["pending_coop_results"] = sanitize_pending_coop(raw.get("pending_coop_results", []))
	var anomalies: Array = []
	var raw_an: Variant = raw.get("time_anomalies", [])
	if raw_an is Array:
		for a in raw_an:
			if a is Dictionary and str((a as Dictionary).get("kind", "")) in [ANOMALY_ROLLBACK, ANOMALY_FORWARD, ANOMALY_REBASE] and _time_or_null((a as Dictionary).get("at_utc", null)) != null:
				var delta: Variant = (a as Dictionary).get("delta_sec", 0)
				anomalies.append({"kind": str(a["kind"]), "at_utc": str(a["at_utc"]), "delta_sec": int(delta) if (delta is int or delta is float) and is_finite(float(delta)) and absf(float(delta)) < 9.0e15 else 0})
	if anomalies.size() > MAX_ANOMALIES:
		anomalies = anomalies.slice(anomalies.size() - MAX_ANOMALIES)
	out["time_anomalies"] = anomalies
	var tips: Array = []
	var raw_tips: Variant = raw.get("tips_shown", [])
	if raw_tips is Array:
		for t in TIPS:
			if (raw_tips as Array).has(t):
				tips.append(t)
	out["tips_shown"] = tips
	var legacy: Variant = raw.get("legacy_v1", false)
	out["legacy_v1"] = legacy is bool and bool(legacy)
	_sanitize_v3(raw, out, idx)
	return hatched_families


static func _safe_uint_dict(v: Variant, keys: Array) -> Dictionary:
	var out := {}
	for k in keys:
		out[k] = _uint((v as Dictionary).get(k, 0)) if v is Dictionary else 0
	return out


# 存档 v3（随机 AI 挑战）字段：待计品质分、单人对局序号、进行中对局、最近模板、已发奖源、统计
static func _sanitize_v3(raw: Dictionary, out: Dictionary, idx) -> void:
	# 待计品质分：长度恒等于 egg_marks（多出的取最近几场；不足的在前面补 0 = 旧档 / 无法确认的印记按简单计）
	var marks: int = int(out["egg_marks"])
	var quality: Array = []
	var raw_q: Variant = raw.get("pending_win_quality", [])
	if raw_q is Array:
		for q in raw_q:
			if (q is int or q is float) and is_finite(float(q)):
				quality.append(clampi(int(q), 0, 2))
	if quality.size() > marks:
		quality = quality.slice(quality.size() - marks)
	while quality.size() < marks:
		quality.push_front(0)
	out["pending_win_quality"] = quality
	# 已发奖源（pve / coop），去重、保留最近 MAX_REWARDED 个；难度只为列表内的源保留
	var rewarded: Array = []
	var seen := {}
	var raw_r: Variant = raw.get("rewarded_run_ids", [])
	if raw_r is Array:
		for x in raw_r:
			if x is String and is_win_source(str(x)) and not seen.has(str(x)):
				seen[str(x)] = true
				rewarded.append(str(x))
	if rewarded.size() > MAX_REWARDED:
		rewarded = rewarded.slice(rewarded.size() - MAX_REWARDED)
	out["rewarded_run_ids"] = rewarded
	var diffs := {}
	var raw_d: Variant = raw.get("rewarded_difficulty", {})
	for src in rewarded:
		var dv: Variant = (raw_d as Dictionary).get(src, "") if raw_d is Dictionary else ""
		diffs[src] = str(dv) if is_difficulty(dv) else ""
	out["rewarded_difficulty"] = diffs
	var outcomes := {}
	var raw_outcomes: Variant = raw.get("rewarded_pve_results", {})
	if raw_outcomes is Dictionary:
		for src in rewarded:
			var result: Variant = raw_outcomes.get(src)
			if not str(src).begins_with("pve:") or not result is Dictionary or not result.get("won") is bool:
				continue
			var form: String = idx.map_form(str(result.get("dex_form", "")))
			outcomes[src] = {"won": result["won"], "dex_form": form if idx.has_form(form) else ""}
	out["rewarded_pve_results"] = outcomes
	# 单人序号：已结算序号单调、签发序号不小于已结算与进行中的序号
	var settled: int = _uint(raw.get("pve_settled_seq", 0))
	var issued: int = maxi(_uint(raw.get("pve_run_seq", 0)), settled)
	var active: Variant = sanitize_active_run(raw.get("active_run", null))
	if active is Dictionary and int((active as Dictionary)["seq"]) <= settled:
		active = null   # 已结算 / 已放弃的序号永不重开
	if active is Dictionary:
		issued = maxi(issued, int((active as Dictionary)["seq"]))
	out["pve_run_seq"] = issued
	out["pve_settled_seq"] = settled
	out["active_run"] = active
	var last := {}
	var raw_l: Variant = raw.get("last_template", {})
	if raw_l is Dictionary:
		for d in DIFFICULTIES:
			var t: Variant = (raw_l as Dictionary).get(d, "")
			if t is String and is_safe_id(str(t)):
				last[d] = str(t)
	out["last_template"] = last
	var stats := {}
	var raw_s: Variant = raw.get("pve_stats", {})
	for d in DIFFICULTIES:
		stats[d] = _safe_uint_dict((raw_s as Dictionary).get(d, {}) if raw_s is Dictionary else {}, ["wins", "losses", "abandons"])
	out["pve_stats"] = stats
	var lv2: Variant = raw.get("legacy_v2", false)
	out["legacy_v2"] = lv2 is bool and bool(lv2)


# 非负十进制整数文本，且不超过 int64 上限
static func _is_seed_text(t: String) -> bool:
	if t.length() < 1 or t.length() > 19:
		return false
	for i in t.length():
		if not "0123456789".contains(t[i]):
			return false
	return t.length() < 19 or t <= "9223372036854775807"


# 进行中的单人对局：{run_id: 32 hex, seq: >= 1, difficulty, seed: 十进制字符串, template_id, started_at_utc}；不合法 → null。
# seed 以字符串保存（63 位整数超出 JSON 浮点精度）。
static func sanitize_active_run(v: Variant) -> Variant:
	if not v is Dictionary:
		return null
	var d: Dictionary = v
	var rid: Variant = d.get("run_id", "")
	var seq: int = _uint(d.get("seq", 0))
	var diff: Variant = d.get("difficulty", "")
	if not (rid is String and _is_hex32(str(rid))) or seq < 1 or not is_difficulty(diff):
		return null
	var seed_text := ""
	var raw_seed: Variant = d.get("seed", "")
	if raw_seed is String and _is_seed_text(str(raw_seed)):
		seed_text = str(int(str(raw_seed)))
	elif raw_seed is int and int(raw_seed) >= 0:
		seed_text = str(int(raw_seed))
	var tid: Variant = d.get("template_id", "")
	var started: Variant = _time_or_null(d.get("started_at_utc", null))
	var out := {"run_id": str(rid), "seq": seq, "difficulty": str(diff), "seed": seed_text,
		"template_id": str(tid) if tid is String and is_safe_id(str(tid)) else "",
		"started_at_utc": started if started != null else UNKNOWN_TIME}
	var packed: Variant = d.get("encounter_json", "")
	if packed is String and str(packed).length() <= 4096 and str(packed) != "":
		var enc: Variant = JSON.parse_string(str(packed))
		if enc is Dictionary and str(enc.get("difficulty", "")) == str(diff) \
				and str(enc.get("template_id", "")) == out["template_id"]:
			var solo: Variant = enc.get("solo", {})
			if solo is Dictionary and (solo as Dictionary).get("team", null) is Array \
					and ((solo as Dictionary)["team"] as Array).size() == 3:
				out["encounter_json"] = str(packed)
	return out


static func _is_hex32(text: String) -> bool:
	if text.length() != 32:
		return false
	for i in text.length():
		if not "0123456789abcdef".contains(text[i]):
			return false
	return true


# 合作结算凭据：只保留白名单字段（不含会话令牌 / 恢复票据）；stage_id 为 v5 旧凭据的历史字段，v6 用 difficulty
static func sanitize_pending_coop(raw: Variant) -> Array:
	var out: Array = []
	var tokens := {}
	if raw is Array:
		for e in raw:
			if not e is Dictionary:
				continue
			var d: Dictionary = e
			var token: Variant = d.get("claim_token", "")
			if not (token is String and is_claim_token(str(token))) or tokens.has(str(token)):
				continue
			tokens[str(token)] = true
			var settled: Variant = d.get("settled", false)
			var entry := {"claim_token": str(token), "settled": settled is bool and bool(settled)}
			for key in ["room_id", "stage_id", "battle_id", "seat"]:
				var v: Variant = d.get(key, "")
				entry[key] = str(v) if v is String and (str(v) == "" or _is_coop_field(str(v))) else ""
			var dv: Variant = d.get("difficulty", "")
			entry["difficulty"] = str(dv) if is_difficulty(dv) else ""
			entry["created_at_utc"] = str(d["created_at_utc"]) if d.get("created_at_utc", "") is String and is_utc_iso(str(d.get("created_at_utc", ""))) else UNKNOWN_TIME
			out.append(entry)
	if out.size() > MAX_PENDING_COOP:
		out = out.slice(out.size() - MAX_PENDING_COOP)
	return out


static func _is_coop_field(text: String) -> bool:
	if text.length() > MAX_ID_LENGTH:
		return false
	for i in text.length():
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.:".contains(text[i]):
			return false
	return true


# 服务端 claim_token：32 字节随机数的 hex（64）或 base64url（43–44）表示；只接受安全字符
static func is_claim_token(text: String) -> bool:
	if text.length() < 16 or text.length() > 128:
		return false
	for i in text.length():
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-=".contains(text[i]):
			return false
	return true


# 两颗蛋是否是同一颗（同 id、同来源、同内容）
static func same_egg(a: Dictionary, b: Dictionary) -> bool:
	return str(a.get("egg_id", "")) == str(b.get("egg_id", "")) and str(a.get("source_reward_id", "")) == str(b.get("source_reward_id", "")) \
		and str(a.get("tier", "")) == str(b.get("tier", "")) and str(a.get("family_id", "")) == str(b.get("family_id", ""))


# 合并孵化进度：已开始 / 已孵出的状态不会被另一边的旧状态覆盖
static func _merge_progress(target: Dictionary, other: Dictionary) -> void:
	if not is_started(target) and is_started(other):
		target["started_at_utc"] = other["started_at_utc"]
		target["ready_at_utc"] = other.get("ready_at_utc", null)
	if not is_hatched(target) and is_hatched(other):
		target["hatched_at_utc"] = other["hatched_at_utc"]


# 多标签兜底合并：out 是较新的一边（已含其全部状态），mine 是另一边。
# 1) 同一颗蛋合并孵化进度；
# 2) mine 记过而 out 没记过的胜场（rewarded_run_ids），按 out 的当前印记 / 待计品质分 / 蛋序号用 award_win 重放
#    （不把两边印记相加、不对蛋数组取并集）。out 的列表已满（可能截断过旧记录）时，只重放在 mine 中排在
#    out 最早一条记录之后的源——这些一定是 out 从未见过的新胜场；无法确认的不重放（宁可少记，绝不重复发奖）；
# 3) 单人序号取较大值；进行中对局只保留序号大于已结算序号者（永不重开已结算 / 已放弃的序号），两边都有时取序号较大的；
# 4) 其余标记（旧奖励源历史、提示、异常、合作凭据、时间下限、统计、最近模板）取并集 / 较大值。
static func merge_into(out: Dictionary, mine: Dictionary, idx) -> void:
	for key in ["eggs", "claimed_egg_sources", "pending_coop_results", "time_anomalies", "tips_shown", "rewarded_run_ids", "pending_win_quality"]:
		if not out.get(key) is Array:
			out[key] = []
	for key in ["rewarded_difficulty", "rewarded_pve_results", "last_template", "pve_stats"]:
		if not out.get(key) is Dictionary:
			out[key] = {}
	var by_id := {}
	for e in out["eggs"]:
		by_id[str((e as Dictionary).get("egg_id", ""))] = e
	var unmatched: Array = []
	for e in eggs_of(mine):
		var egg: Dictionary = e
		var target: Variant = by_id.get(str(egg.get("egg_id", "")), null)
		if target is Dictionary and same_egg(target, egg):
			_merge_progress(target, egg)
		else:
			unmatched.append(egg)
	# 旧奖励源只是历史：取并集，不重放
	var legacy: Array = out["claimed_egg_sources"]
	var mine_legacy: Variant = mine.get("claimed_egg_sources", [])
	if mine_legacy is Array:
		for s in mine_legacy:
			if s is String and not legacy.has(str(s)):
				legacy.append(str(s))
	# 胜场重放
	var out_list: Array = (out["rewarded_run_ids"] as Array).duplicate()
	var mine_list: Array = mine.get("rewarded_run_ids", []) if mine.get("rewarded_run_ids", []) is Array else []
	var mine_diffs: Dictionary = mine.get("rewarded_difficulty", {}) if mine.get("rewarded_difficulty", {}) is Dictionary else {}
	var mine_outcomes: Dictionary = mine.get("rewarded_pve_results", {})
	var anchor := -1
	var complete: bool = out_list.size() < MAX_REWARDED
	if not complete and not out_list.is_empty():
		anchor = mine_list.find(out_list[0])
	for i in mine_list.size():
		var src: String = str(mine_list[i])
		if is_rewarded(out, src):
			continue
		if not complete and (anchor < 0 or i <= anchor):
			continue
		var diff: String = str(mine_diffs.get(src, ""))
		if not is_difficulty(diff):
			continue
		var mine_egg := egg_for_source(mine, src)
		var at: String = str(mine_egg.get("awarded_at_utc", out.get("updated_at", UNKNOWN_TIME))) if not mine_egg.is_empty() else str(out.get("updated_at", UNKNOWN_TIME))
		var outcome: Dictionary = mine_outcomes.get(src, {})
		award_win(out, src, diff, idx, at, [], bool(outcome.get("won", true)))
		if not outcome.is_empty():
			out["rewarded_pve_results"][src] = outcome.duplicate()
		var pending_show: Variant = mine.get("unannounced_rewards", [])
		if pending_show is Array and (pending_show as Array).has(src) and out.get("unannounced_rewards") is Array and not (out["unannounced_rewards"] as Array).has(src):
			(out["unannounced_rewards"] as Array).append(src)
	# 重放出来的蛋若与 mine 的那颗完全相同，带上它的孵化进度
	for egg in unmatched:
		var replayed := find_egg(out, str((egg as Dictionary).get("egg_id", "")))
		if not replayed.is_empty() and same_egg(replayed, egg):
			_merge_progress(replayed, egg)
	_merge_pve(out, mine)
	var tokens := {}
	for p in out["pending_coop_results"]:
		tokens[str((p as Dictionary).get("claim_token", ""))] = p
	var mine_pending: Variant = mine.get("pending_coop_results", [])
	if mine_pending is Array:
		for p in mine_pending:
			if not p is Dictionary:
				continue
			var tok: String = str((p as Dictionary).get("claim_token", ""))
			if tokens.has(tok):
				if bool((p as Dictionary).get("settled", false)):
					(tokens[tok] as Dictionary)["settled"] = true
			else:
				(out["pending_coop_results"] as Array).append((p as Dictionary).duplicate())
	var mine_an: Variant = mine.get("time_anomalies", [])
	if mine_an is Array:
		for a in mine_an:
			if not (out["time_anomalies"] as Array).has(a):
				(out["time_anomalies"] as Array).append(a)
	var mine_tips: Variant = mine.get("tips_shown", [])
	if mine_tips is Array:
		for t in mine_tips:
			if not (out["tips_shown"] as Array).has(t):
				(out["tips_shown"] as Array).append(t)
	out["legacy_v1"] = bool(out.get("legacy_v1", false)) or bool(mine.get("legacy_v1", false))
	out["legacy_v2"] = bool(out.get("legacy_v2", false)) or bool(mine.get("legacy_v2", false))
	var a_floor: String = str(out.get("time_floor_utc", UNKNOWN_TIME))
	var b_floor: String = str(mine.get("time_floor_utc", UNKNOWN_TIME))
	if unix_of(b_floor) > unix_of(a_floor):
		out["time_floor_utc"] = b_floor


# 单人对局字段的单调合并（见 merge_into 第 3 条）
static func _merge_pve(out: Dictionary, mine: Dictionary) -> void:
	var settled: int = maxi(_uint(out.get("pve_settled_seq", 0)), _uint(mine.get("pve_settled_seq", 0)))
	var issued: int = maxi(maxi(_uint(out.get("pve_run_seq", 0)), _uint(mine.get("pve_run_seq", 0))), settled)
	var chosen: Variant = null
	for cand in [sanitize_active_run(out.get("active_run", null)), sanitize_active_run(mine.get("active_run", null))]:
		if cand is Dictionary and int((cand as Dictionary)["seq"]) > settled:
			if chosen == null or int((cand as Dictionary)["seq"]) > int((chosen as Dictionary)["seq"]):
				chosen = cand
	if chosen is Dictionary:
		issued = maxi(issued, int((chosen as Dictionary)["seq"]))
	out["pve_settled_seq"] = settled
	out["pve_run_seq"] = issued
	out["active_run"] = chosen
	var last: Dictionary = out["last_template"]
	var mine_last: Variant = mine.get("last_template", {})
	if mine_last is Dictionary:
		for d in DIFFICULTIES:
			if not last.has(d) and (mine_last as Dictionary).has(d):
				last[d] = (mine_last as Dictionary)[d]
	var stats: Dictionary = out["pve_stats"]
	var mine_stats: Variant = mine.get("pve_stats", {})
	for d in DIFFICULTIES:
		var a: Dictionary = _safe_uint_dict(stats.get(d, {}), ["wins", "losses", "abandons"])
		var b: Dictionary = _safe_uint_dict((mine_stats as Dictionary).get(d, {}) if mine_stats is Dictionary else {}, ["wins", "losses", "abandons"])
		for k in a:
			a[k] = maxi(int(a[k]), int(b[k]))
		stats[d] = a
