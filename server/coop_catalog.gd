extends RefCounted

# 合作随机挑战（coop_pve，房间协议 v5）的只读内容目录：合法阶段 1 进化线、难度列表与随机对手素材。
# 只读 JSON 文件，不 preload 战斗核心（桩测试不受核心并行开发中的解析状态影响）。
# - 合法队伍成员：共享图鉴中有第一阶段的进化线，且其 family_id 存在于战斗配置。
# - 对手素材：pve_encounters_path（默认 res://data/pve_encounters.json），由客户端单人与服务端共用的
#   scripts/progress/pve_rules.gd（PveRules）读取、校验与抽取（docs/v6_contract.md 第 2 节）。
#   PveRules 用 load() 动态加载：脚本缺失 / 接口不全 / 数据缺失或非法 / 任一难度抽不出合作对手 → error 非空，
#   coop_pve 停用（fail closed），1v1 / 2v2 不受影响。
# - 每场的对手由 pick_encounter() 用服务端随机种子抽取，并在这里再做一次服务端校验（两个 AI 阵容非空且全部为已知
#   creature、画像未知回落 default、席位加成夹到契约范围），不合格时返回 {}（房间据此拒绝开战）。
# 客户端自报的进度不在这里校验（合作无资格门槛，奖励只按难度与胜负由客户端本机结算）。

const ROSTER_PATH := "res://data/roster_001_151.json"
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const BATTLE_CONFIG_PATH := "res://data/battle_config.json"
const DEFAULT_ENCOUNTERS_PATH := "res://data/pve_encounters.json"
const PVE_RULES_PATH := "res://scripts/progress/pve_rules.gd"
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const TEAM_SIZE := 3
const MAX_ID_LEN := 64
const STAT_KEYS: Array[String] = ["hp", "attack", "defense"]
const STAT_MULT_MIN := 1.0
const STAT_MULT_MAX := 1.25
const MAX_START_STAGE := 9
const RULES_METHODS: Array[String] = ["load_data", "validate", "pick"]

var allowed_families: Array = []
var families: Dictionary = {}      # 合法阶段 1 family_id -> true
var creatures: Dictionary = {}     # 战斗配置中存在的全部 creature id -> true
var profiles: Dictionary = {}      # tactics_profiles 的 id -> true（含 default）
var terrains: Dictionary = {}      # 战斗配置 terrains 的 id -> true（开局地形只接受其中的非 neutral 项）
var difficulties: Array[String] = []   # 可用难度（顺序固定 easy / normal / hard）
var data: Dictionary = {}          # PveRules.load_data 的 data
var content_version: String = ""
var encounters_path: String = ""
var coop_templates: Dictionary = {}    # difficulty -> 合作池模板数（启动日志 / 运维观察）
var error: String = ""             # 加载失败原因；空表示可用
var issues: Array[String] = []     # PveRules 的加载 / 校验问题（前几条进日志）
var rules = null                   # PveRules 脚本（静态接口）


func load_default() -> bool:
	return load_from(DEFAULT_ENCOUNTERS_PATH, ROSTER_PATH, BATTLE_CONFIG_PATH)


func is_ready() -> bool:
	return error.is_empty() and not families.is_empty() and rules != null and difficulties.size() == DIFFICULTIES.size()


# 读取阵容 / 战斗配置与对手素材；失败时 error 非空（coop_pve 不可用，服务其余模式照常）
func load_from(p_encounters_path: String, roster_path: String = ROSTER_PATH, config_path: String = BATTLE_CONFIG_PATH, rules_path: String = PVE_RULES_PATH) -> bool:
	error = ""
	issues = []
	families = {}
	allowed_families = ContentIndex.load_adventure_roster() if roster_path == ROSTER_PATH else []
	creatures = {}
	profiles = {"default": true}
	terrains = {}
	difficulties = []
	data = {}
	content_version = ""
	coop_templates = {}
	rules = null
	encounters_path = p_encounters_path
	var roster: Variant = _read_json(roster_path)
	if roster_path == ROSTER_PATH and roster is Dictionary:
		roster = RosterCatalog.load_default()
	var cfg: Variant = _read_json(config_path)
	if not roster is Dictionary:
		error = "cannot read %s" % roster_path
		return false
	if not cfg is Dictionary:
		error = "cannot read %s" % config_path
		return false
	var cfg_d: Dictionary = cfg
	var roster_d: Dictionary = roster
	for section in [cfg_d.get("creatures", {}), roster_d.get("creatures", {})]:
		if section is Dictionary:
			for id in section:
				creatures[str(id)] = true
	var prof: Variant = cfg_d.get("tactics_profiles", {})
	if prof is Dictionary:
		for id in prof:
			profiles[str(id)] = true
	var ter: Variant = cfg_d.get("terrains", {})
	if ter is Dictionary:
		for id in ter:
			terrains[str(id)] = true
	var forms: Variant = RosterCatalog.battle_forms(roster_d)
	if forms is Array:
		for f in forms:
			if not f is Dictionary:
				continue
			var form: Dictionary = f
			var family := str(form.get("family_id", ""))
			if str(form.get("id", "")).is_empty() or family.is_empty():
				continue
			if int(form.get("stage", 0)) != 1 or not creatures.has(family):
				continue
			families[family] = true
	if families.is_empty():
		error = "no stage-1 families in %s" % roster_path
		return false
	return _load_encounters(p_encounters_path, rules_path)


func _load_encounters(path: String, rules_path: String) -> bool:
	# 先自己确认文件存在且是 JSON 对象（缺失 / 损坏时不进入 PveRules，避免引擎报错刷屏）
	var raw: Variant = _read_json(path)
	if raw == null:
		error = "cannot read %s" % path
		return false
	if not raw is Dictionary:
		error = "%s is not a JSON object" % path
		return false
	if not ResourceLoader.exists(rules_path):
		error = "pve rules script missing: %s" % rules_path
		return false
	var script: Variant = load(rules_path)
	if script == null or not script is Script:
		error = "cannot load pve rules: %s" % rules_path
		return false
	var names := {}
	for m in (script as Script).get_script_method_list():
		names[str((m as Dictionary).get("name", ""))] = true
	for m in RULES_METHODS:
		if not names.has(m):
			error = "pve rules lack %s()" % m
			return false
	var loaded: Variant = script.load_data(path)
	if not loaded is Dictionary or not bool((loaded as Dictionary).get("ok", false)) or not (loaded as Dictionary).get("data", null) is Dictionary:
		error = "pve encounters invalid: %s" % path
		if loaded is Dictionary:
			_take_issues((loaded as Dictionary).get("issues", []))
		return false
	var d: Dictionary = (loaded as Dictionary)["data"]
	var problems: Variant = script.validate(d, families.duplicate())
	_take_issues(problems)
	if not problems is Array or not (problems as Array).is_empty():
		error = "pve encounters failed validation (%d issues): %s" % [issues.size(), path]
		return false
	rules = script
	data = d
	content_version = str(d.get("content_version", ""))
	var allowed: Array[String] = DIFFICULTIES.duplicate()
	var declared: Variant = (script as Script).get_script_constant_map().get("DIFFICULTIES", null)
	if declared is Array:
		allowed = []
		for x in declared:
			if DIFFICULTIES.has(str(x)):
				allowed.append(str(x))
	# 每个难度都必须能抽出合格的合作对手（用固定种子探测一次）
	for diff in DIFFICULTIES:
		if not allowed.has(diff):
			continue
		coop_templates[diff] = _count_coop_templates(diff)
		if pick_encounter(diff, 1).is_empty():
			error = "no valid coop encounter for difficulty %s in %s" % [diff, path]
			rules = null
			return false
		# 合作池里每个模板都要通过服务端二次校验，否则运行中会按随机种子不定期回 encounter_unavailable
		if (rules as Object).has_method("candidates") and (rules as Object).has_method("encounter_of"):
			for t in rules.candidates(data, diff, "coop"):
				if not t is Dictionary:
					continue
				var encounter: Dictionary = rules.encounter_for_template(data, t, "coop", 1) \
					if (rules as Object).has_method("encounter_for_template") else rules.encounter_of(data, t)
				if _server_encounter(encounter, diff).is_empty():
					error = "coop template %s (%s) fails server checks in %s" % [str((t as Dictionary).get("id", "?")), diff, path]
					rules = null
					return false
		difficulties.append(diff)
	if difficulties.size() != DIFFICULTIES.size():
		error = "pve rules do not declare all difficulties"
		rules = null
		return false
	return true


func _take_issues(v: Variant) -> void:
	if v is Array:
		for x in v:
			issues.append(str(x))


func _count_coop_templates(diff: String) -> int:
	var n := 0
	var list: Variant = data.get("templates", [])
	if list is Array:
		for t in list:
			if t is Dictionary and str((t as Dictionary).get("difficulty", "")) == diff \
					and (t as Dictionary).get("coop", null) is Array and float((t as Dictionary).get("weight_coop", 0)) > 0.0:
				n += 1
	return n


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# 客户端提交的难度是否合法（类型 / 长度不符也视为非法）
func has_difficulty(v: Variant) -> bool:
	return v is String and str(v).length() <= MAX_ID_LEN and difficulties.has(str(v))


# 校验客户端提交的队伍：恰好 3 个互不相同、合法的阶段 1 family_id。
# 返回 {ok: bool, team: Array[String], reason: String}
func validate_team(v: Variant) -> Dictionary:
	var out := {"ok": false, "team": [], "reason": "invalid_team"}
	if not v is Array:
		return out
	var arr: Array = v
	if arr.size() != TEAM_SIZE:
		return out
	var team: Array[String] = []
	for item in arr:
		if not item is String:
			return out
		var id: String = item
		if id.length() > MAX_ID_LEN or not families.has(id) or team.has(id) or (not allowed_families.is_empty() and not allowed_families.has(id)):
			return out
		team.append(id)
	out["ok"] = true
	out["team"] = team
	out["reason"] = ""
	return out


# 用服务端种子抽取一场合作对手：PveRules.pick(data, difficulty, "coop", seed, avoid) 后再做服务端校验。
# 返回 {template_id, difficulty, npc_name_key, terrain, quality,
#       bots: [{side: "b1", roster, profile, seat_bonus}, {side: "b2", …}]}；无合格对手返回 {}。
func pick_encounter(difficulty: String, rng_seed: int, avoid_template_id: String = "") -> Dictionary:
	if rules == null or data.is_empty():
		return {}
	var picked: Variant = rules.pick(data, difficulty, "coop", rng_seed, avoid_template_id)
	if not picked is Dictionary or (picked as Dictionary).is_empty():
		return {}
	return _server_encounter(picked as Dictionary, difficulty)


# 服务端对一次抽取结果的二次校验（阵容、画像、地形、席位加成）；不合格返回 {}
func _server_encounter(p: Dictionary, difficulty: String) -> Dictionary:
	var tid: Variant = p.get("template_id", "")
	if not tid is String or str(tid).is_empty() or str(tid).length() > MAX_ID_LEN:
		return {}
	var coop: Variant = p.get("coop", [])
	if not coop is Array or (coop as Array).size() < 2:
		return {}
	var bots: Array = []
	for i in 2:
		var entry: Variant = (coop as Array)[i]
		if not entry is Dictionary:
			return {}
		var roster := _bot_roster((entry as Dictionary).get("roster", []))
		# 两个 AI 席位都必须有合法阵容：空 B 队会让 A 队开局即胜并获得奖励
		if roster.is_empty():
			return {}
		bots.append({
			"side": "b1" if i == 0 else "b2",
			"roster": roster,
			"profile": _profile_or_default((entry as Dictionary).get("profile", "default")),
			"seat_bonus": sanitize_seat_bonus((entry as Dictionary).get("seat_bonus", {})),
		})
	# 地形：空 / neutral = 不铺设；战斗配置中没有的地形视为不合格（不静默改成无地形，避免展示与实战不一致）
	var terrain := str(p.get("terrain", ""))
	if terrain == "neutral":
		terrain = ""
	if not terrain.is_empty() and not terrains.has(terrain):
		return {}
	return {
		"template_id": str(tid),
		"difficulty": difficulty,
		"npc_name_key": str(p.get("npc_name_key", "")),
		"terrain": terrain,
		"quality": int(p.get("quality", 0)),
		"bots": bots,
	}


# AI 阵容：1–3 个战斗配置中存在的 creature id；不合规返回 []
func _bot_roster(v: Variant) -> Array:
	if not v is Array:
		return []
	var arr: Array = v
	if arr.is_empty() or arr.size() > TEAM_SIZE:
		return []
	var out: Array = []
	for item in arr:
		if not item is String or not creatures.has(str(item)) or (not allowed_families.is_empty() and not allowed_families.has(str(item))):
			return []
		out.append(str(item))
	return out


func _profile_or_default(v: Variant) -> String:
	if v is String and profiles.has(str(v)):
		return str(v)
	return "default"


# 席位加成（契约第 3 节）：start_stage 为 [1, MAX_START_STAGE] 的整数（核心再夹到该单位最大阶段）；
# stat_mult 只保留 hp / attack / defense，各项夹 [1.0, 1.25]；非法项丢弃。
# 只输出非缺省项（start_stage 1、全部倍率 1.0 时不写），返回可直接并入 match.seats[i] 的字典（缺省 = 旧行为）。
static func sanitize_seat_bonus(v: Variant) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	var d: Dictionary = v
	var ss: Variant = d.get("start_stage", null)
	if (ss is int or ss is float) and is_finite(float(ss)):
		var stage := clampi(int(ss), 1, MAX_START_STAGE)
		if stage > 1:
			out["start_stage"] = stage
	var sm: Variant = d.get("stat_mult", null)
	if sm is Dictionary:
		var mult := {}
		var boosted := false
		for k in STAT_KEYS:
			var x: Variant = (sm as Dictionary).get(k, null)
			if (x is int or x is float) and is_finite(float(x)):
				mult[k] = clampf(float(x), STAT_MULT_MIN, STAT_MULT_MAX)
				boosted = boosted or float(mult[k]) > STAT_MULT_MIN
		if boosted:
			out["stat_mult"] = mult
	return out
