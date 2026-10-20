extends RefCounted

# 合作剧情（coop_story）的只读内容目录：关卡、合法阶段 1 进化线、敌方 AI 阵容与战术画像。
# 只读 JSON 文件，不 preload 战斗核心（桩测试不受核心并行开发中的解析状态影响）。
# - 关卡：data/npc_stages.json 的 stages[]（id → 关卡定义，原样交给核心的 coop_match）。
# - 合法队伍成员：data/roster_001_100.json 中 stage == 1 且 id == family_id 的形态，并且战斗配置
#   （data/battle_config.json 的 creatures ∪ roster 的 creatures，与 BattleConfig 的合并规则一致）里有该 id。
# - 敌方：关卡的 coop_enemy_teams（两个 AI 各 3 个 id）与 coop_profiles（两个画像）。
#   关卡尚未配置 coop_enemy_teams 时，两个 AI 各用一份完整的单人关卡 team（不拆分成不完整的队伍），
#   画像回落关卡 tactics_profile；未知画像回落 default。回落会记入 enemy_setup().source，供日志观察。
# 客户端自报的解锁 / 前置资格不在这里校验（服务端无可信进度），这里只做格式与内容存在性校验。

const STAGES_PATH := "res://data/npc_stages.json"
const ROSTER_PATH := "res://data/roster_001_100.json"
const BATTLE_CONFIG_PATH := "res://data/battle_config.json"
const TEAM_SIZE := 3
const MAX_ID_LEN := 64

var stages: Dictionary = {}        # stage_id -> 关卡定义（Dictionary）
var stage_order: Array[String] = []
var families: Dictionary = {}      # 合法阶段 1 family_id -> true
var creatures: Dictionary = {}     # 战斗配置中存在的全部 creature id -> true
var profiles: Dictionary = {}      # tactics_profiles 的 id -> true（含 default）
var error: String = ""             # 加载失败原因；空表示可用


func load_default() -> bool:
	return load_from(STAGES_PATH, ROSTER_PATH, BATTLE_CONFIG_PATH)


func is_ready() -> bool:
	return error.is_empty() and not stages.is_empty() and not families.is_empty()


# 读取三个数据文件；失败时 error 非空（coop_story 不可用，服务其余模式照常）
func load_from(stages_path: String, roster_path: String, config_path: String) -> bool:
	error = ""
	stages = {}
	stage_order = []
	families = {}
	creatures = {}
	profiles = {"default": true}
	var stage_data: Variant = _read_json(stages_path)
	var roster: Variant = _read_json(roster_path)
	var cfg: Variant = _read_json(config_path)
	if not stage_data is Dictionary:
		error = "cannot read %s" % stages_path
		return false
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
	var forms: Variant = roster_d.get("forms", [])
	if forms is Array:
		for f in forms:
			if not f is Dictionary:
				continue
			var form: Dictionary = f
			var id := str(form.get("id", ""))
			if id.is_empty() or str(form.get("family_id", "")) != id:
				continue
			if int(form.get("stage", 0)) != 1 or not creatures.has(id):
				continue
			families[id] = true
	var list: Variant = (stage_data as Dictionary).get("stages", [])
	if list is Array:
		for s in list:
			if not s is Dictionary:
				continue
			var st: Dictionary = s
			var sid := str(st.get("id", ""))
			if sid.is_empty() or stages.has(sid):
				continue
			stages[sid] = st.duplicate(true)
			stage_order.append(sid)
	if stages.is_empty():
		error = "no stages in %s" % stages_path
		return false
	if families.is_empty():
		error = "no stage-1 families in %s" % roster_path
		return false
	return true


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# 客户端提交的 stage_id 是否为已知关卡（类型 / 长度不符也视为未知）
func has_stage(v: Variant) -> bool:
	if not v is String:
		return false
	var s: String = v
	if s.is_empty() or s.length() > MAX_ID_LEN or not stages.has(s):
		return false
	# 两个 AI 席位都必须有合法阵容，否则空 B 队会让 A 队开局即胜并获得奖励
	for t in enemy_setup(s)["teams"]:
		if (t as Array).is_empty():
			return false
	return true


func stage_def(stage_id: String) -> Dictionary:
	var d: Dictionary = stages.get(stage_id, {})
	return d.duplicate(true)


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
		if id.length() > MAX_ID_LEN or not families.has(id) or team.has(id):
			return out
		team.append(id)
	out["ok"] = true
	out["team"] = team
	out["reason"] = ""
	return out


# 两个 AI 席位（b1、b2）的阵容与画像：{teams: [[id×3], [id×3]], profiles: [p, p], source}
func enemy_setup(stage_id: String) -> Dictionary:
	var st: Dictionary = stages.get(stage_id, {})
	var teams: Array = []
	var source := "coop_enemy_teams"
	var raw: Variant = st.get("coop_enemy_teams", null)
	if raw is Array and (raw as Array).size() == 2:
		for t in raw:
			var team := _enemy_team(t)
			if team.is_empty():
				teams = []
				break
			teams.append(team)
	if teams.size() != 2:
		# 回落：两个 AI 各用完整的单人关卡阵容
		source = "stage_team_fallback"
		teams = []
		var base := _enemy_team(st.get("team", []))
		teams.append(base.duplicate())
		teams.append(base.duplicate())
	var fallback_profile := _profile_or_default(st.get("tactics_profile", "default"))
	var prof: Array = [fallback_profile, fallback_profile]
	var raw_p: Variant = st.get("coop_profiles", null)
	if raw_p is Array and (raw_p as Array).size() == 2:
		prof = [_profile_or_default((raw_p as Array)[0]), _profile_or_default((raw_p as Array)[1])]
	return {"teams": teams, "profiles": prof, "source": source}


# 敌方阵容：3 个战斗配置中存在的 creature id（可为进化后形态）；不合规返回 []
func _enemy_team(v: Variant) -> Array:
	if not v is Array:
		return []
	var arr: Array = v
	if arr.size() != TEAM_SIZE:
		return []
	var out: Array = []
	for item in arr:
		if not item is String or not creatures.has(str(item)):
			return []
		out.append(str(item))
	return out


func _profile_or_default(v: Variant) -> String:
	if v is String and profiles.has(str(v)):
		return str(v)
	return "default"
