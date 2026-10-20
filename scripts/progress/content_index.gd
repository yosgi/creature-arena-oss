extends RefCounted

# 单人内容索引（只读）：
# - 图鉴条目 = data/roster_001_100.json 的 forms（100 个，主键 form id）；
# - 可编队 / 可解锁单位 = 进化线 family_id（取阶段 1 形态 id，44 条）；
# - NPC 关卡 = data/npc_stages.json（schema 2，docs/v5_contract.md 第 4 节）：首通奖励为孵蛋印记
#   first_clear_reward.egg_mark（不再直接解锁）、每关两个合作 AI 队伍 coop_enemy_teams / coop_profiles、
#   每日挑战模板 daily_templates 与开放关卡 daily_unlock_stage；
# - 蛋池 = data/egg_pools.json（稀有度 → 权重 / 孵化秒数 / 星数 / 进化线；初始三家不入池）。
# 纯数据与纯逻辑，不依赖 Node；测试可用 from_dicts 注入任意内容。
# 显示名称一律经 Loc（content.json / progress.json），从不作为主键。

const Loc := preload("res://scripts/i18n/loc.gd")

const ROSTER_PATH := "res://data/roster_001_100.json"
const BATTLE_CONFIG_PATH := "res://data/battle_config.json"
const STAGES_PATH := "res://data/npc_stages.json"
const EGG_POOLS_PATH := "res://data/egg_pools.json"
const STAGES_SCHEMA_VERSION := 2
const TEAM_SIZE := 3
const COOP_TEAMS := 2
const DAILY_BANDS: Array[String] = ["easy", "normal", "hard"]
const PROFILE_NAMES: Array[String] = ["default", "aggressive", "defensive", "evolver"]
const TERRAINS: Array[String] = ["neutral", "grass", "water"]
const TIER_ORDER: Array[String] = ["common", "uncommon", "rare", "legendary"]
const EGG_SOURCE := "egg"
# 初始三只能挑战的每日模板上限（easy 带）
const EASY_MAX_POWER := 2

# 内容 id 改名 / 合并时在此登记"旧 id → 新 id"，存档读取时先映射再丢弃未知 id（不丢进度）。
const FAMILY_ALIASES := {}
const FORM_ALIASES := {}
const STAGE_ALIASES := {}

var forms: Array = []                   # 按图鉴编号排序的 form 字典
var form_by_id: Dictionary = {}         # form id -> form 字典
var families: Array[String] = []        # 进化线 id，按阶段 1 形态的图鉴编号排序
var family_forms: Dictionary = {}       # family -> Array[String]（按阶段排序的 form id）
var stages: Array = []                  # 关卡字典（文件顺序）
var stage_by_id: Dictionary = {}
var starter_families: Array[String] = []
var reward_source: Dictionary = {}      # family -> 解锁来源："egg"（孵蛋获得）；初始进化线不在其中
var daily_templates: Array = []         # 每日挑战模板（文件顺序）
var daily_unlock_stage := ""            # 每日挑战在该剧情关首通后开放
var egg_tiers: Dictionary = {}          # tier -> {weight, hatch_sec, stars, families}
var egg_tier_order: Array[String] = []  # 稀有度顺序（常见 → 珍稀 → 稀有 → 传说）
var egg_empty_cycle: Array = []         # 所中池已空时的循环顺序
var family_tier: Dictionary = {}        # family -> tier
var rare_pity := 10
var commemorative_hatch_sec := 3600
var content_version := ""
var stages_schema_version := 0
var load_errors: Array[String] = []
var _roles: Dictionary = {}             # family -> 职业（按需从配置读取）
var _roles_loaded := false
var _roster_creatures: Dictionary = {}


static func load_default() -> RefCounted:
	var roster: Variant = _read_json(ROSTER_PATH)
	var stage_doc: Variant = _read_json(STAGES_PATH)
	var pools: Variant = _read_json(EGG_POOLS_PATH)
	var idx = from_dicts(roster if roster is Dictionary else {}, stage_doc if stage_doc is Dictionary else {}, pools if pools is Dictionary else {})
	if not roster is Dictionary:
		idx.load_errors.append("cannot read %s" % ROSTER_PATH)
	if not stage_doc is Dictionary:
		idx.load_errors.append("cannot read %s" % STAGES_PATH)
	if not pools is Dictionary:
		idx.load_errors.append("cannot read %s" % EGG_POOLS_PATH)
	return idx


# pools 缺省（null）时读取 data/egg_pools.json
static func from_dicts(roster: Dictionary, stage_doc: Dictionary, pools: Variant = null) -> RefCounted:
	var idx := new()
	var p: Variant = pools if pools is Dictionary else _read_json(EGG_POOLS_PATH)
	idx._build(roster, stage_doc, p if p is Dictionary else {})
	return idx


static func _read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


func _build(roster: Dictionary, stage_doc: Dictionary, pools: Dictionary) -> void:
	var rc: Variant = roster.get("creatures", {})
	if rc is Dictionary:
		_roster_creatures = rc
	var raw_forms: Variant = roster.get("forms", [])
	if raw_forms is Array:
		for raw in raw_forms:
			if raw is Dictionary and str((raw as Dictionary).get("id", "")) != "":
				forms.append(raw)
	forms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("dex", 0)) < int(b.get("dex", 0)))
	for f in forms:
		var fd: Dictionary = f
		var fid: String = str(fd["id"])
		form_by_id[fid] = fd
		var fam: String = str(fd.get("family_id", ""))
		if fam == "":
			continue
		if not family_forms.has(fam):
			family_forms[fam] = []
			families.append(fam)
		(family_forms[fam] as Array).append(fid)
	for fam in families:
		var list: Array = family_forms[fam]
		list.sort_custom(func(a: String, b: String) -> bool: return int(form_by_id[a].get("stage", 0)) < int(form_by_id[b].get("stage", 0)))
	var ver: Variant = stage_doc.get("schema_version", 0)
	stages_schema_version = int(ver) if (ver is int or ver is float) else 0
	var starters: Variant = stage_doc.get("starter_families", [])
	if starters is Array:
		for s in starters:
			starter_families.append(str(s))
	var raw_stages: Variant = stage_doc.get("stages", [])
	if raw_stages is Array:
		for raw in raw_stages:
			if raw is Dictionary:
				var sd: Dictionary = raw
				var sid: String = str(sd.get("id", ""))
				stages.append(sd)
				if sid != "" and not stage_by_id.has(sid):
					stage_by_id[sid] = sd
	daily_unlock_stage = str(stage_doc.get("daily_unlock_stage", ""))
	var raw_daily: Variant = stage_doc.get("daily_templates", [])
	if raw_daily is Array:
		for raw in raw_daily:
			if raw is Dictionary:
				daily_templates.append(raw)
	_build_pools(pools)


func _build_pools(pools: Dictionary) -> void:
	content_version = str(pools.get("content_version", ""))
	rare_pity = maxi(1, int(pools.get("rare_pity", 10)))
	commemorative_hatch_sec = maxi(1, int(pools.get("commemorative_hatch_sec", 3600)))
	var tiers: Variant = pools.get("tiers", {})
	if tiers is Dictionary:
		for tier in TIER_ORDER:
			var td: Variant = (tiers as Dictionary).get(tier, null)
			if not td is Dictionary:
				continue
			var fams: Array = []
			var raw_f: Variant = (td as Dictionary).get("families", [])
			if raw_f is Array:
				for fam in raw_f:
					fams.append(str(fam))
					if not family_tier.has(str(fam)):
						family_tier[str(fam)] = tier
						reward_source[str(fam)] = EGG_SOURCE
			var w: Variant = (td as Dictionary).get("weight", 0.0)
			egg_tiers[tier] = {
				"weight": float(w) if (w is float or w is int) else 0.0,
				"hatch_sec": int((td as Dictionary).get("hatch_sec", 3600)),
				"stars": int((td as Dictionary).get("stars", 0)),
				"families": fams,
			}
			egg_tier_order.append(tier)
	var cycle: Variant = pools.get("empty_pool_cycle", ["rare", "uncommon", "common"])
	if cycle is Array:
		for t in cycle:
			egg_empty_cycle.append(str(t))


# ---------------------------------------------------------------- 查询

func has_form(form_id: String) -> bool:
	return form_by_id.has(form_id)


func has_family(family_id: String) -> bool:
	return family_forms.has(family_id)


func has_stage(stage_id: String) -> bool:
	return stage_by_id.has(stage_id)


func form(form_id: String) -> Dictionary:
	var v: Variant = form_by_id.get(form_id, {})
	return v as Dictionary


func family_of(form_id: String) -> String:
	return str(form(form_id).get("family_id", ""))


func form_stage(form_id: String) -> int:
	return int(form(form_id).get("stage", 0))


# 进化线的第 stage 阶段形态 id；不存在时返回 ""
func form_for(family_id: String, stage: int) -> String:
	for fid in family_forms.get(family_id, []):
		if form_stage(str(fid)) == stage:
			return str(fid)
	return ""


# 进化线的职业（ranged / melee / tank / support）：战斗配置优先，其次 roster 内容表
func family_role(family_id: String) -> String:
	if not _roles_loaded:
		_roles_loaded = true
		for fam in _roster_creatures:
			var c: Variant = _roster_creatures[fam]
			if c is Dictionary:
				_roles[str(fam)] = str((c as Dictionary).get("role", ""))
		var cfg: Variant = _read_json(BATTLE_CONFIG_PATH)
		if cfg is Dictionary and (cfg as Dictionary).get("creatures", {}) is Dictionary:
			var creatures: Dictionary = (cfg as Dictionary)["creatures"]
			for fam in creatures:
				var c: Variant = creatures[fam]
				if c is Dictionary and str((c as Dictionary).get("role", "")) != "":
					_roles[str(fam)] = str((c as Dictionary)["role"])
	return str(_roles.get(family_id, ""))


# 图鉴按当前形态显示职业；进化可以改变职业。
func form_role(form_id: String) -> String:
	var family_id := family_of(form_id)
	var base := family_role(family_id)
	var stage := form_stage(form_id)
	var creature: Variant = _roster_creatures.get(family_id, {})
	if creature is Dictionary:
		var evo: Variant = (creature as Dictionary).get("evolution", {})
		if evo is Dictionary:
			for raw in (evo as Dictionary).get("stages", []):
				if raw is Dictionary and int((raw as Dictionary).get("stage", 0)) == stage:
					return str((raw as Dictionary).get("role", base))
	return base


func stage1_form(family_id: String) -> String:
	return form_for(family_id, 1)


func forms_of_family(family_id: String) -> Array:
	return (family_forms.get(family_id, []) as Array).duplicate()


func stage(stage_id: String) -> Dictionary:
	var v: Variant = stage_by_id.get(stage_id, {})
	return v as Dictionary


func stage_ids() -> Array[String]:
	var out: Array[String] = []
	for s in stages:
		var sid: String = str((s as Dictionary).get("id", ""))
		if sid != "" and not out.has(sid):
			out.append(sid)
	return out


static func _string_list(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for x in raw:
			out.append(str(x))
	return out


func stage_team(stage_id: String) -> Array:
	return _string_list(stage(stage_id).get("team", []))


func stage_requires(stage_id: String) -> Array:
	return _string_list(stage(stage_id).get("requires", []))


# 旧版（schema 1）首通直接解锁的进化线；schema 2 起为空（改为孵蛋印记）
func stage_reward_families(stage_id: String, stage_dict: Dictionary = {}) -> Array:
	var sd: Dictionary = stage_dict if not stage_dict.is_empty() else stage(stage_id)
	var reward: Variant = sd.get("first_clear_reward", {})
	if reward is Dictionary:
		return _string_list((reward as Dictionary).get("unlock", []))
	return []


# 首通给的孵蛋印记数（schema 2 固定为 1）
func stage_egg_marks(stage_id: String) -> int:
	var reward: Variant = stage(stage_id).get("first_clear_reward", {})
	if reward is Dictionary:
		var v: Variant = (reward as Dictionary).get("egg_mark", 0)
		return int(v) if (v is int or v is float) else 0
	return 0


func stage_power(stage_id: String) -> int:
	return int(stage(stage_id).get("power", 1))


func stage_profile(stage_id: String) -> String:
	var p: String = str(stage(stage_id).get("tactics_profile", "default"))
	return p if p != "" else "default"


# 关卡可选字段 tactics_enabled（默认 true）：入门关可关闭战术 AI（单位仍自动战斗，只是不出牌）
func stage_tactics_enabled(stage_id: String) -> bool:
	var v: Variant = stage(stage_id).get("tactics_enabled", true)
	return v if v is bool else true


# 合作剧情：两个 AI 席位（b1 / b2）各自完整的 3 只与战术画像（服务端只读）
func coop_enemy_teams(stage_id: String) -> Array:
	var out: Array = []
	var raw: Variant = stage(stage_id).get("coop_enemy_teams", [])
	if raw is Array:
		for t in raw:
			out.append(_string_list(t))
	return out


func coop_profiles(stage_id: String) -> Array:
	return _string_list(stage(stage_id).get("coop_profiles", []))


static func reward_id(stage_id: String) -> String:
	return "stage:%s:first_clear" % stage_id


# ---------------------------------------------------------------- 蛋池

func egg_tier_families(tier: String) -> Array:
	var td: Variant = egg_tiers.get(tier, {})
	return (td as Dictionary).get("families", []) if td is Dictionary else []


func egg_tier_weight(tier: String) -> float:
	var td: Variant = egg_tiers.get(tier, {})
	return float((td as Dictionary).get("weight", 0.0)) if td is Dictionary else 0.0


func egg_tier_hatch_sec(tier: String) -> int:
	if tier == "commemorative":
		return commemorative_hatch_sec
	var td: Variant = egg_tiers.get(tier, {})
	return int((td as Dictionary).get("hatch_sec", 3600)) if td is Dictionary else 3600


func egg_tier_stars(tier: String) -> int:
	var td: Variant = egg_tiers.get(tier, {})
	return int((td as Dictionary).get("stars", 0)) if td is Dictionary else 0


# 进化线所在的蛋池稀有度（初始进化线返回 ""）
func tier_of_family(family_id: String) -> String:
	return str(family_tier.get(family_id, ""))


func map_family(family_id: String) -> String:
	return str(FAMILY_ALIASES.get(family_id, family_id))


func map_form(form_id: String) -> String:
	return str(FORM_ALIASES.get(form_id, form_id))


func map_stage(stage_id: String) -> String:
	return str(STAGE_ALIASES.get(stage_id, stage_id))


func daily_template(template_id: String) -> Dictionary:
	for t in daily_templates:
		if str((t as Dictionary).get("id", "")) == template_id:
			return t
	return {}


# ---------------------------------------------------------------- 文案（经 Loc，不用显示名做主键）

func form_name(form_id: String) -> String:
	var f := form(form_id)
	if f.is_empty():
		return form_id
	return Loc.pokemon_name(str(f.get("family_id", form_id)), int(f.get("stage", 1)))


func family_name(family_id: String) -> String:
	return Loc.pokemon_name(family_id, 1)


# 不是剧情关卡 id（如 "egg"、每日挑战 id）时返回 ""
func stage_name(stage_id: String) -> String:
	var key: String = str(stage(stage_id).get("name_key", ""))
	return Loc.t(key) if key != "" else ""


func npc_name(stage_id: String) -> String:
	var key: String = str(stage(stage_id).get("npc_name_key", ""))
	return Loc.t(key) if key != "" else ""


func family_list_text(family_ids: Array) -> String:
	var names: Array[String] = []
	for fam in family_ids:
		names.append(family_name(str(fam)))
	return Loc.t("progress.list_sep").join(names)


# ---------------------------------------------------------------- 内容校验

static func _bilingual(key: String) -> bool:
	return key != "" and Loc.table("en").has(key) and Loc.table("zh_CN").has(key)


func _check_team(errors: Array[String], where: String, team: Variant) -> void:
	if not (team is Array) or (team as Array).size() != TEAM_SIZE:
		errors.append("%s team must have %d families" % [where, TEAM_SIZE])
		return
	var in_team := {}
	for fam in team:
		var f: String = str(fam)
		if not has_family(f) or stage1_form(f) != f:
			errors.append("%s member %s is not a roster stage-1 family" % [where, f])
		if in_team.has(f):
			errors.append("%s member %s duplicated" % [where, f])
		in_team[f] = true


# 返回全部问题（空数组 = 通过）：id 唯一、引用存在、每关 3 只、首通奖励为 1 枚印记（不再直接解锁）、双语 key、
# 强度不低于前置关卡、合作 AI 队伍与画像、每日模板、蛋池分池（44 = 3 初始 + 41 入池且各在一个池）、
# 以及全新玩家能沿 requires 到达全部关卡（BFS）。
func validate() -> Array[String]:
	var errors: Array[String] = load_errors.duplicate()
	if stages_schema_version != STAGES_SCHEMA_VERSION:
		errors.append("npc_stages schema_version must be %d" % STAGES_SCHEMA_VERSION)
	if starter_families.size() != TEAM_SIZE:
		errors.append("starter_families must list %d families" % TEAM_SIZE)
	var starter_seen := {}
	for fam in starter_families:
		if not has_family(fam):
			errors.append("starter %s is not a roster family" % fam)
		if starter_seen.has(fam):
			errors.append("starter %s duplicated" % fam)
		starter_seen[fam] = true
	var ids_seen := {}
	for raw in stages:
		var sd: Dictionary = raw
		var sid: String = str(sd.get("id", ""))
		if sid == "":
			errors.append("stage without id")
			continue
		if ids_seen.has(sid):
			errors.append("duplicate stage id %s" % sid)
		ids_seen[sid] = true
		_check_team(errors, sid, sd.get("team", []))
		for key_field in ["name_key", "npc_name_key"]:
			var key: String = str(sd.get(key_field, ""))
			if not _bilingual(key):
				errors.append("%s %s '%s' missing in en / zh_CN" % [sid, key_field, key])
		var power: Variant = sd.get("power", null)
		if not ((power is int or power is float) and float(power) >= 1.0):
			errors.append("%s power must be >= 1" % sid)
		if str(sd.get("tactics_profile", "")) == "":
			errors.append("%s tactics_profile missing" % sid)
		for req in stage_requires(sid):
			if req == sid:
				errors.append("%s requires itself" % sid)
			elif not has_stage(req):
				errors.append("%s requires unknown stage %s" % [sid, req])
			elif stage_power(req) > stage_power(sid):
				errors.append("%s power %d lower than prerequisite %s" % [sid, stage_power(sid), req])
		var reward: Variant = sd.get("first_clear_reward", null)
		if not (reward is Dictionary and (reward as Dictionary).keys() == ["egg_mark"] and stage_egg_marks(sid) == 1):
			errors.append("%s first_clear_reward must be exactly {egg_mark: 1} (no direct unlock)" % sid)
		var coop: Array = coop_enemy_teams(sid)
		if coop.size() != COOP_TEAMS:
			errors.append("%s needs %d coop_enemy_teams" % [sid, COOP_TEAMS])
		else:
			for i in COOP_TEAMS:
				_check_team(errors, "%s coop team %d" % [sid, i], sd["coop_enemy_teams"][i])
		var profiles: Array = coop_profiles(sid)
		if profiles.size() != COOP_TEAMS:
			errors.append("%s needs %d coop_profiles" % [sid, COOP_TEAMS])
		for p in profiles:
			if not PROFILE_NAMES.has(str(p)):
				errors.append("%s unknown coop profile %s" % [sid, p])
	_validate_daily(errors)
	_validate_pools(errors, starter_seen)
	var reach := reachability()
	for sid in stage_ids():
		if not (reach["stages"] as Array).has(sid):
			errors.append("stage %s unreachable for a new player" % sid)
	for fam in families:
		if not (reach["families"] as Array).has(fam):
			errors.append("family %s cannot be obtained (neither starter nor in an egg pool)" % fam)
	return errors


func _validate_daily(errors: Array[String]) -> void:
	if not has_stage(daily_unlock_stage):
		errors.append("daily_unlock_stage %s is not a stage" % daily_unlock_stage)
	var ids := {}
	var easy := 0
	for raw in daily_templates:
		var td: Dictionary = raw
		var tid: String = str(td.get("id", ""))
		if tid == "" or ids.has(tid):
			errors.append("daily template id '%s' empty or duplicated" % tid)
		ids[tid] = true
		_check_team(errors, "daily %s" % tid, td.get("team", []))
		for key_field in ["name_key", "npc_name_key"]:
			if not _bilingual(str(td.get(key_field, ""))):
				errors.append("daily %s %s missing in en / zh_CN" % [tid, key_field])
		var band: String = str(td.get("band", ""))
		if not DAILY_BANDS.has(band):
			errors.append("daily %s unknown band %s" % [tid, band])
		if not PROFILE_NAMES.has(str(td.get("tactics_profile", ""))):
			errors.append("daily %s unknown tactics_profile" % tid)
		if not TERRAINS.has(str(td.get("terrain", "neutral"))):
			errors.append("daily %s unknown terrain" % tid)
		var power: Variant = td.get("power", null)
		if not ((power is int or power is float) and float(power) >= 1.0):
			errors.append("daily %s power must be >= 1" % tid)
		var req: Array = _string_list(td.get("requires", []))
		for r in req:
			if not has_stage(r):
				errors.append("daily %s requires unknown stage %s" % [tid, r])
		# easy 带：开放即可挑战、强度不超过入门关，保证"至少一个初始三只能挑战"
		if band == "easy":
			if req != [daily_unlock_stage] or int(td.get("power", 99)) > EASY_MAX_POWER:
				errors.append("daily %s easy template must require only %s and power <= %d" % [tid, daily_unlock_stage, EASY_MAX_POWER])
			else:
				easy += 1
	if easy < 3:
		errors.append("need >= 3 easy daily templates (3 distinct challenges right after unlock), got %d" % easy)


func _validate_pools(errors: Array[String], starter_seen: Dictionary) -> void:
	if content_version == "":
		errors.append("egg_pools content_version missing")
	var counted := {}
	for tier in egg_tier_order:
		var w: float = egg_tier_weight(tier)
		if w < 0.0:
			errors.append("egg tier %s has negative weight" % tier)
		if egg_tier_hatch_sec(tier) <= 0:
			errors.append("egg tier %s hatch_sec must be > 0" % tier)
		if w > 0.0 and egg_tier_families(tier).is_empty():
			errors.append("egg tier %s has weight but no families" % tier)
		for fam in egg_tier_families(tier):
			var f: String = str(fam)
			if not has_family(f) or stage1_form(f) != f:
				errors.append("egg tier %s lists unknown family %s" % [tier, f])
			if starter_seen.has(f):
				errors.append("egg tier %s lists starter %s" % [tier, f])
			if counted.has(f):
				errors.append("family %s in two egg pools (%s, %s)" % [f, counted[f], tier])
			counted[f] = tier
	for t in ["common", "uncommon", "rare"]:
		if not egg_tiers.has(t):
			errors.append("egg tier %s missing" % t)
	for t in egg_empty_cycle:
		if not egg_tiers.has(str(t)):
			errors.append("empty_pool_cycle lists unknown tier %s" % t)


# 从全新存档出发按 requires 逐层通关（BFS），返回 {stages: 可达关卡（按通关顺序）, families: 可获得的进化线（初始 + 蛋池）}
func reachability() -> Dictionary:
	var cleared: Array = []
	var obtainable: Array = []
	for fam in starter_families:
		if not obtainable.has(fam):
			obtainable.append(fam)
	for tier in egg_tier_order:
		for fam in egg_tier_families(tier):
			if has_family(str(fam)) and not obtainable.has(str(fam)):
				obtainable.append(str(fam))
	var progressed := true
	while progressed:
		progressed = false
		for sid in stage_ids():
			if cleared.has(sid):
				continue
			var ready := true
			for req in stage_requires(sid):
				if not cleared.has(req):
					ready = false
					break
			if not ready:
				continue
			cleared.append(sid)
			progressed = true
			for fam in stage_reward_families(sid):
				if has_family(fam) and not obtainable.has(fam):
					obtainable.append(fam)
	return {"stages": cleared, "families": obtainable}
