extends RefCounted

# 战斗配置：包装 data/battle_config.json，提供便捷访问。数值全部来自配置，代码中不写死。
# v5：load_default() 按 moves_canon.json → roster_001_100.json → battle_config.json 的顺序合并招式
#（后者覆盖前者同名招式），并用 moves_canon.learnsets 覆盖 roster 进化线同阶段的模板配招。
# moves_canon.json 不存在、不是合法 JSON 或条目不完整时安全回退（只记入 merge_issues，不报错）。
const DEFAULT_PATH := "res://data/battle_config.json"
const ROSTER_PATH := "res://data/roster_001_100.json"
const CANON_PATH := "res://data/moves_canon.json"
# 核心认识的招式 kind；canon 招式 kind 不在此列时整条跳过。
const MOVE_KINDS: Array[String] = ["melee", "projectile", "volley", "dash", "signature", "status", "heal", "field", "protect", "guard"]
# canon 招式缺省字段（只补缺，不覆盖内容方给出的值）。
const CANON_MOVE_DEFAULTS := {"windup": 0.4, "cooldown": 2.0, "range": 0.0, "power": 0.0, "sfx": "", "vfx": ""}

var data: Dictionary = {}
# 合并 moves_canon / learnsets 时跳过的条目说明（供测试与内容校验；不 push_error）。
var merge_issues: Array[String] = []
var _fingerprint: String = ""


# 读取默认配置文件；读取或解析失败时返回空配置并报错。
static func load_default() -> RefCounted:
	var text := FileAccess.get_file_as_string(DEFAULT_PATH)
	if text.is_empty():
		push_error("battle_config: cannot read %s" % DEFAULT_PATH)
		return from_dict({})
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("battle_config: invalid JSON in %s" % DEFAULT_PATH)
		return from_dict({})
	var roster_text := FileAccess.get_file_as_string(ROSTER_PATH)
	if roster_text.is_empty():
		push_error("battle_config: cannot read roster_001_100.json")
		return from_dict(parsed as Dictionary)
	var roster_data: Variant = JSON.parse_string(roster_text)
	if not roster_data is Dictionary:
		push_error("battle_config: invalid roster_001_100.json")
		return from_dict(parsed as Dictionary)
	var canon: Variant = null
	var canon_issue := ""
	if FileAccess.file_exists(CANON_PATH):
		var canon_text := FileAccess.get_file_as_string(CANON_PATH)
		var j := JSON.new()
		if not canon_text.is_empty() and j.parse(canon_text) == OK:
			canon = j.data
		else:
			canon_issue = "moves_canon.json unreadable; roster lines fall back to template moves"
	else:
		canon_issue = "moves_canon.json missing; roster lines fall back to template moves"
	var merged := (parsed as Dictionary).duplicate(true)
	var issues := merge_sources(merged, roster_data as Dictionary, canon)
	if canon_issue != "":
		issues.append(canon_issue)
	if not issues.is_empty():
		# 部署时文件缺失 / 截断 / 结构不对会让服务端静默改用模板招式：合并有问题时警告一次
		push_warning("battle_config: %d moves merge issue(s), first: %s" % [issues.size(), issues[0]])
	var cfg := from_dict(merged)
	cfg.merge_issues = issues
	return cfg


# 合并三份数据到 base（就地修改），返回问题列表。
# 招式：canon → roster → base（后者覆盖前者同名招式）；宝可梦：base 优先，roster 补缺；
# learnsets 只覆盖来自 roster 的进化线（battle_config.json 的第一批手工配置保持不变）。
static func merge_sources(base: Dictionary, roster: Dictionary, canon: Variant) -> Array[String]:
	var issues: Array[String] = []
	var moves := {}
	var canon_moves := {}
	if canon is Dictionary:
		var cm: Variant = (canon as Dictionary).get("moves", {})
		if cm is Dictionary:
			for id in cm:
				var norm := normalize_canon_move(String(id), (cm as Dictionary)[id], issues)
				if not norm.is_empty():
					canon_moves[String(id)] = norm
		elif cm != null:
			issues.append("moves_canon.moves is not a Dictionary")
	elif canon != null:
		issues.append("moves_canon.json root is not a Dictionary")
	moves.merge(canon_moves, true)
	var roster_moves: Variant = roster.get("moves", {})
	if roster_moves is Dictionary:
		moves.merge(roster_moves as Dictionary, true)
	var base_moves: Variant = base.get("moves", {})
	if base_moves is Dictionary:
		moves.merge(base_moves as Dictionary, true)
	base["moves"] = moves
	var creatures: Dictionary = base.get("creatures", {}) if base.get("creatures", {}) is Dictionary else {}
	var roster_ids: Array[String] = []
	var roster_creatures: Variant = roster.get("creatures", {})
	if roster_creatures is Dictionary:
		for id in roster_creatures:
			if not creatures.has(id):
				creatures[id] = ((roster_creatures as Dictionary)[id] as Dictionary).duplicate(true) if (roster_creatures as Dictionary)[id] is Dictionary else {}
				roster_ids.append(String(id))
	base["creatures"] = creatures
	var cm_cfg: Dictionary = base.get("canon_merge", {}) if base.get("canon_merge", {}) is Dictionary else {}
	var override_handcrafted := bool(cm_cfg.get("override_handcrafted", false))
	if canon is Dictionary:
		var ls: Variant = (canon as Dictionary).get("learnsets", {})
		if ls is Dictionary:
			for fam in ls:
				var fid := String(fam)
				if not creatures.has(fid):
					issues.append("learnset %s: unknown family" % fid)
					continue
				if not roster_ids.has(fid) and not override_handcrafted:
					# 第一批手工配置缺省不被 learnset 覆盖（契约 1.6）；canon_merge.override_handcrafted = true 时也覆盖
					continue
				apply_learnset(creatures[fid], (ls as Dictionary)[fam], moves, fid, issues)
		elif ls != null:
			issues.append("moves_canon.learnsets is not a Dictionary")
	return issues


# canon 招式 → 核心可用的招式字典；不合法返回 {}。
# type 缺省取 canon.type；display_name 缺省取 canon.name_en；status_target 同时写入旧键 target（核心两者都认）。
static func normalize_canon_move(id: String, src: Variant, issues: Array[String]) -> Dictionary:
	if not src is Dictionary:
		issues.append("canon move %s is not a Dictionary" % id)
		return {}
	var m: Dictionary = (src as Dictionary).duplicate(true)
	var kind := String(m.get("kind", ""))
	if not MOVE_KINDS.has(kind):
		issues.append("canon move %s has unknown kind '%s'" % [id, kind])
		return {}
	var canon_info: Dictionary = m.get("canon", {}) if m.get("canon", {}) is Dictionary else {}
	if not m.has("type"):
		m["type"] = String(canon_info.get("type", "normal")).to_lower()
	if not m.has("display_name"):
		m["display_name"] = String(canon_info.get("name_en", id)).to_upper()
	for k in CANON_MOVE_DEFAULTS:
		if not m.has(k):
			m[k] = CANON_MOVE_DEFAULTS[k]
	if m.has("status_target") and not m.has("target"):
		m["target"] = String(m["status_target"])
	return m


# 阶段 n 的有效配招 = 基础两招经阶段 1..n 的 move_overrides 累积替换；learnset 覆盖指定阶段后，
# 重写 moves（阶段 1）与每个阶段的 move_overrides（完整映射，含不变的槽位）。招式不存在的阶段条目整条跳过。
static func apply_learnset(creature: Dictionary, src: Variant, moves: Dictionary, fid: String, issues: Array[String]) -> void:
	if not src is Dictionary:
		issues.append("learnset %s is not a Dictionary" % fid)
		return
	var evo: Dictionary = creature.get("evolution", {}) if creature.get("evolution", {}) is Dictionary else {}
	var stages: Array = evo.get("stages", []) if evo.get("stages", []) is Array else []
	var max_stage := maxi(1, int(evo.get("max_stage", 1)))
	var base: Array = (creature.get("moves", []) as Array).duplicate() if creature.get("moves", []) is Array else []
	# 先按旧数据算出每阶段有效配招
	var eff := {}
	var cum := {}
	for s in range(1, max_stage + 1):
		var e := _stage_of(stages, s)
		var ov: Variant = e.get("move_overrides", {})
		if ov is Dictionary:
			for k in ov:
				cum[String(k)] = String((ov as Dictionary)[k])
		var row: Array = []
		for b in base:
			row.append(String(cum.get(String(b), String(b))))
		eff[s] = row
	var changed := false
	for key in src:
		var stage := _parse_stage_key(String(key))
		var entry_src: Variant = (src as Dictionary)[key]
		if stage < 1 or stage > max_stage or not entry_src is Dictionary:
			issues.append("learnset %s: bad stage key '%s'" % [fid, String(key)])
			continue
		var ent: Dictionary = entry_src
		var e2 := _stage_of(stages, stage)
		if e2.is_empty() and stage > 1:
			issues.append("learnset %s: stage %d missing in evolution" % [fid, stage])
			continue
		var lm: Variant = ent.get("moves", null)
		if lm is Array:
			var ok := (lm as Array).size() == base.size() and not base.is_empty()
			for mid in lm:
				if not moves.has(String(mid)):
					ok = false
			if ok:
				var row2: Array = []
				for mid in lm:
					row2.append(String(mid))
				eff[stage] = row2
				changed = true
			else:
				issues.append("learnset %s stage %d: moves invalid or missing" % [fid, stage])
		for field in ["signature", "partner_skill"]:
			if not ent.has(field):
				continue
			var mid2 := String(ent[field])
			var mv: Dictionary = moves.get(mid2, {}) if moves.get(mid2, {}) is Dictionary else {}
			if mv.is_empty() or (field == "signature" and String(mv.get("kind", "")) != "signature"):
				issues.append("learnset %s stage %d: %s '%s' invalid" % [fid, stage, field, mid2])
				continue
			if stage == 1:
				creature[field] = mid2
			if not e2.is_empty():
				e2[field] = mid2
		if ent.has("source") and not e2.is_empty():
			e2["move_source"] = ent["source"]
	if not changed:
		return
	var new_base: Array = eff[1]
	creature["moves"] = new_base.duplicate()
	for s in range(1, max_stage + 1):
		var e3 := _stage_of(stages, s)
		if e3.is_empty():
			continue
		var full := {}
		var row3: Array = eff[s]
		for i in new_base.size():
			full[String(new_base[i])] = String(row3[i])
		e3["move_overrides"] = full


static func _stage_of(stages: Array, stage: int) -> Dictionary:
	for e in stages:
		if e is Dictionary and int((e as Dictionary).get("stage", 0)) == stage:
			return e
	return {}


# "1" / "stage_1" / "stage1" / "stage_n"（n 为数字）→ 阶段号；无法解析返回 0。
static func _parse_stage_key(key: String) -> int:
	var digits := ""
	for ch in key:
		if ch >= "0" and ch <= "9":
			digits += ch
	return int(digits) if digits != "" else 0


# 由字典构造（深拷贝，测试可传入修改后的字典而不影响原数据）。
# 配置内容指纹：合并后（canon → roster → battle_config）的数据按键排序序列化后取 SHA-256 前 16 位十六进制。
# version 只随规则大版本变化；招式库 / 进化线 / 数值变化（含 moves_canon.json 缺失回退到模板招式）都会改变指纹，
# 服务端 start 消息的 config_hash 与客户端本地指纹不同即可判定两边战斗内容不一致。首次调用后缓存（data 构造后不应再改）。
func fingerprint() -> String:
	if _fingerprint == "":
		_fingerprint = JSON.stringify(data, "", true).sha256_text().substr(0, 16)
	return _fingerprint


static func from_dict(d: Dictionary) -> RefCounted:
	var cfg := new()
	cfg.data = d.duplicate(true)
	return cfg


func section(name: String) -> Dictionary:
	var v: Variant = data.get(name, {})
	return v as Dictionary if v is Dictionary else {}


func _entry(section_name: String, id: String) -> Dictionary:
	var s := section(section_name)
	var v: Variant = s.get(id, {})
	return v as Dictionary if v is Dictionary else {}


func creature(id: String) -> Dictionary:
	return _entry("creatures", id)


func move(id: String) -> Dictionary:
	return _entry("moves", id)


func terrain(id: String) -> Dictionary:
	return _entry("terrains", id)


# v1 遗留访问器（v2 配置已删除 commands 段，恒返回空字典）；保留以免旧调用方崩溃。
func command(id: String) -> Dictionary:
	return _entry("commands", id)


# 卡牌定义（cards 段中的一项）。
func card(id: String) -> Dictionary:
	return _entry("cards", id)


# v3：状态定义（statuses 段）与职业行为画像（roles 段）。
func status_def(id: String) -> Dictionary:
	return _entry("statuses", id)


func role(id: String) -> Dictionary:
	return _entry("roles", id)


# 卡牌种类：缺省为定义 id 本身（swap / shield / partner / evolve / signature）。
func card_kind(id: String) -> String:
	return String(card(id).get("kind", id))


# 属性相克倍率，缺省 1.0。
func type_multiplier(atk_type: String, def_type: String) -> float:
	var row := _entry("type_chart", atk_type)
	return float(row.get(def_type, 1.0))


# 地形对某招式属性的伤害倍率，缺省 1.0。
func terrain_type_multiplier(terrain_id: String, move_type: String) -> float:
	var t := terrain(terrain_id)
	var mults: Variant = t.get("type_multiplier", {})
	if mults is Dictionary:
		return float((mults as Dictionary).get(move_type, 1.0))
	return 1.0


# 便捷读取某段落中的数值。
func get_float(section_name: String, key: String, default_value: float = 0.0) -> float:
	return float(section(section_name).get(key, default_value))


func get_int(section_name: String, key: String, default_value: int = 0) -> int:
	return int(section(section_name).get(key, default_value))
