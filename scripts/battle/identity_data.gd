extends RefCounted

# 战斗个性数据（v7）：data/identity/index.json 列出 44 条进化线，每条一份 data/identity/<family>.json，
# 另有 roles.json（五定位基线与战斗姿态）。静态缓存，headless 测试与客户端 / 服务端共用。
# 定位（role）是进化线固定标签；姿态（stance）、identity_key、AI 覆盖是形态属性（forms.<form_id>）。
# 只读数据，不含战斗状态；缺文件或解析失败时返回空字典并记入 issues()。

const DIR := "res://data/identity/"
const ROLES: Array[String] = ["attacker", "speedster", "all_rounder", "defender", "supporter"]
const ROLE_SOURCES: Array[String] = ["unite", "unite_extended", "project"]

static var _loaded := false
static var _index: Dictionary = {}
static var _roles: Dictionary = {}
static var _families: Dictionary = {}     # family_id -> 数据
static var _form_index: Dictionary = {}   # form_id -> {family, stage}
static var _stage_index: Dictionary = {}  # "family:stage" -> form_id
static var _issues: Array[String] = []


static func _read(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		_issues.append("cannot read %s" % path)
		return {}
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		_issues.append("invalid JSON in %s" % path)
		return {}
	return j.data


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_index = _read(DIR + "index.json")
	_roles = _read(DIR + "roles.json")
	var fams: Variant = _index.get("families", [])
	if not fams is Array:
		return
	for fid in fams:
		var d := _read(DIR + String(fid) + ".json")
		if d.is_empty():
			continue
		_families[String(fid)] = d
		var forms: Variant = d.get("forms", {})
		if not forms is Dictionary:
			continue
		for form_id in forms:
			var e: Variant = (forms as Dictionary)[form_id]
			if not e is Dictionary:
				continue
			var stage := int((e as Dictionary).get("stage", 1))
			_form_index[String(form_id)] = {"family": String(fid), "stage": stage}
			_stage_index["%s:%d" % [String(fid), stage]] = String(form_id)


# 测试替换数据文件后重新读取。
static func reload() -> void:
	_loaded = false
	_index = {}
	_roles = {}
	_families = {}
	_form_index = {}
	_stage_index = {}
	_issues = []


static func issues() -> Array[String]:
	_ensure()
	return _issues.duplicate()


# 测试注入（引擎 Agent 增补）：先读真实数据，再用 families（family_id -> 进化线数据，结构同 <family>.json）
# 替换 / 新增进化线，用 roles_override 的各顶层段（role_profiles / stances / temp_stances / limits）整段替换。
# 新增的进化线追加到 index.families 末尾。调用 reload() 恢复真实数据。之后的 BattleConfig.load_default() 会合并注入的数据。
static func override_for_tests(families: Dictionary, roles_override: Dictionary = {}) -> void:
	_ensure()
	_roles = _roles.duplicate(true)
	for k in roles_override:
		_roles[k] = (roles_override[k] as Variant)
	var order: Array = (_index.get("families", []) as Array).duplicate() if _index.get("families", []) is Array else []
	for fid in families:
		if not families[fid] is Dictionary:
			continue
		_families[String(fid)] = (families[fid] as Dictionary).duplicate(true)
		if not order.has(String(fid)):
			order.append(String(fid))
	_index = _index.duplicate(true)
	_index["families"] = order
	_form_index = {}
	_stage_index = {}
	for fid in _families:
		var forms: Variant = (_families[fid] as Dictionary).get("forms", {})
		if not forms is Dictionary:
			continue
		for form_id in forms:
			var e: Variant = (forms as Dictionary)[form_id]
			if not e is Dictionary:
				continue
			var stage := int((e as Dictionary).get("stage", 1))
			_form_index[String(form_id)] = {"family": String(fid), "stage": stage}
			_stage_index["%s:%d" % [String(fid), stage]] = String(form_id)


# 合并用的完整数据包：{roles, families: {family_id: 数据}（按 index 顺序）, order: [family_id…]}。
static func bundle() -> Dictionary:
	_ensure()
	var fams := {}
	var order: Array = []
	for fid in family_ids():
		fams[fid] = _families[fid]
		order.append(fid)
	return {"roles": _roles, "families": fams, "order": order}


static func index() -> Dictionary:
	_ensure()
	return _index


static func roles() -> Dictionary:
	_ensure()
	return _roles


static func family_ids() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	for fid in _index.get("families", []):
		if _families.has(String(fid)):
			out.append(String(fid))
	return out


static func family(family_id: String) -> Dictionary:
	_ensure()
	return _families.get(family_id, {})


static func family_role(family_id: String) -> String:
	return String(family(family_id).get("role", ""))


# 形态条目（含 stage / role_source / stance / identity_key 等）；未知形态返回空字典。
static func form(form_id: String) -> Dictionary:
	_ensure()
	var ref: Dictionary = _form_index.get(form_id, {})
	if ref.is_empty():
		return {}
	var forms: Dictionary = family(String(ref["family"])).get("forms", {})
	return forms.get(form_id, {})


static func form_family(form_id: String) -> String:
	_ensure()
	return String((_form_index.get(form_id, {}) as Dictionary).get("family", ""))


# 进化线 + 阶段 → 形态 id（战斗单位以 creature_id = 进化线 id、evolution_stage 定位形态）。
static func form_at(family_id: String, stage: int) -> String:
	_ensure()
	return String(_stage_index.get("%s:%d" % [family_id, stage], ""))


static func form_entry(family_id: String, stage: int) -> Dictionary:
	var fid := form_at(family_id, stage)
	return form(fid) if fid != "" else {}


static func stance(stance_id: String) -> Dictionary:
	var st: Variant = roles().get("stances", {})
	return (st as Dictionary).get(stance_id, {}) if st is Dictionary else {}


static func role_profile(role_id: String) -> Dictionary:
	var rp: Variant = roles().get("role_profiles", {})
	return (rp as Dictionary).get(role_id, {}) if rp is Dictionary else {}


# 某形态的个性定义（identities.<identity_key>）；未配置返回空字典。
static func identity_of(family_id: String, stage: int) -> Dictionary:
	var e := form_entry(family_id, stage)
	var key := String(e.get("identity_key", ""))
	if key == "":
		return {}
	var ids: Variant = family(family_id).get("identities", {})
	return (ids as Dictionary).get(key, {}) if ids is Dictionary else {}
