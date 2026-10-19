extends RefCounted

# 战斗表现层（画面 + HUD）共用的文案取值：所有玩家可见文字经 Loc.t。
# battle.* 由本层维护（data/i18n/battle.json）；宝可梦 / 招式 / 卡牌 / 职业 / 状态 / 场地 / 拒绝原因的名称是应用 agent
# 维护的 content key（pokemon.<creature_id>.stage<n>、move.<id>、card.<def_id>(.desc)、role.<role>、status.<id>、
# terrain.<id>(.desc)、reject.<reason>）。content key 尚未提供时退回配置里的英文名（不输出缺 key 告警、不显示原始 key），
# 避免并行开发期画面出现 key 文本；有中文翻译后自动生效。
# 文案里的"可翻译参数"写成 {"loc": key, "params": {...}} 或 {"content": key, "fb": 英文回退}，渲染时再解析，
# 使切换语言后仍在显示的反馈 / 飘字同步变成新语言。

const Loc := preload("res://scripts/i18n/loc.gd")


static func t(key: String, params: Dictionary = {}) -> String:
	return Loc.t(key, resolve_params(params))


# content key：缺失时用 fallback（配置英文名），不告警
static func content(key: String, fallback: String) -> String:
	if Loc.has_key(key):
		return Loc.t(key)
	return fallback


static func resolve_params(params: Dictionary) -> Dictionary:
	if params.is_empty():
		return params
	var out: Dictionary = {}
	for k in params:
		out[k] = resolve(params[k])
	return out


# 解析一个可翻译值：String / 数字原样；{"loc": key, "params"} → Loc.t；{"content": key, "fb"} → content()
static func resolve(v) -> String:
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("loc"):
			var p: Dictionary = d.get("params", {})
			return Loc.t(str(d["loc"]), resolve_params(p))
		if d.has("content"):
			return content(str(d["content"]), str(d.get("fb", "")))
		return ""
	if v is float:
		return str(snappedf(float(v), 0.1))
	return str(v)


static func loc_ref(key: String, params: Dictionary = {}) -> Dictionary:
	return {"loc": key, "params": params}


static func content_ref(key: String, fallback: String) -> Dictionary:
	return {"content": key, "fb": fallback}


static func _pretty(id: String) -> String:
	return id.replace("_", " ").capitalize()


# ---------------------------------------------------------------- content 名称（返回可翻译引用）

static func creature_ref(creature_id: String, stage: int, cfg: Dictionary) -> Dictionary:
	var cr: Dictionary = (cfg.get("creatures", {}) as Dictionary).get(creature_id, {})
	var fb: String = str(cr.get("display_name", _pretty(creature_id))).capitalize()
	var key := "pokemon.%s.stage%d" % [creature_id, maxi(1, stage)]
	# 进化阶段的 name_key（配置中给出时优先）
	var evo: Dictionary = cr.get("evolution", {})
	var stages: Array = evo.get("stages", [])
	if stage >= 1 and stage <= stages.size() and stages[stage - 1] is Dictionary:
		key = str((stages[stage - 1] as Dictionary).get("name_key", key))
	return content_ref(key, fb)


static func unit_ref(u, cfg: Dictionary) -> Dictionary:
	if u == null:
		return content_ref("", "---")
	var stage_v = u.get("evolution_stage")
	var stage: int = int(stage_v) if stage_v != null else 1
	return creature_ref(str(u.creature_id), stage, cfg)


static func move_ref(move_id: String, cfg: Dictionary) -> Dictionary:
	var m: Dictionary = (cfg.get("moves", {}) as Dictionary).get(move_id, {})
	return content_ref("move.%s" % move_id, str(m.get("display_name", _pretty(move_id))).capitalize())


static func card_ref(def_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("cards", {}) as Dictionary).get(def_id, {})
	return content_ref("card.%s" % def_id, str(d.get("display_name", _pretty(def_id))).capitalize())


static func status_ref(status_id: String) -> Dictionary:
	return content_ref("status.%s" % status_id, _pretty(status_id))


static func terrain_ref(terrain_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("terrains", {}) as Dictionary).get(terrain_id, {})
	return content_ref("terrain.%s" % terrain_id, str(d.get("display_name", _pretty(terrain_id))).capitalize())


static func terrain_desc_ref(terrain_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("terrains", {}) as Dictionary).get(terrain_id, {})
	return content_ref("terrain.%s.desc" % terrain_id, str(d.get("description", "")))


static func role_ref(role: String) -> Dictionary:
	return content_ref("role.%s" % role, _pretty(role))


# 拒绝原因长文案：reject.<reason>；未知原因退回 reject.unknown，再退回可读的原因 id
static func reject_ref(reason: String) -> Dictionary:
	var key := "reject.%s" % reason
	if not Loc.has_key(key) and Loc.has_key("reject.unknown"):
		key = "reject.unknown"
	return content_ref(key, _pretty(reason))
