extends RefCounted

# Combat identity data: data/identity/index.json lists the evolution lines, each has its own data/identity/<family>.json,
# and roles.json holds role baselines and combat stances. Community packs carry the same record in their "identity" section.
# Cached statically and shared by client, server and tests.
# A role is fixed per evolution line; stance, identity_key and AI overrides belong to a form (forms.<form_id>).
# Read-only. A missing or malformed file yields empty dictionaries and an entry in issues().

const CommunityPacks := preload("res://scripts/content/community_packs.gd")
const DIR := "res://data/identity/"
const ROLES: Array[String] = ["attacker", "speedster", "all_rounder", "defender", "supporter"]
const ROLE_SOURCES: Array[String] = ["unite", "unite_extended", "project"]

static var _loaded := false
static var _index: Dictionary = {}
static var _roles: Dictionary = {}
static var _families: Dictionary = {}  # family_id -> data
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
	var records := {}
	for fid in fams:
		records[String(fid)] = _read(DIR + String(fid) + ".json")
	for pack in CommunityPacks.read_all():
		var record: Dictionary = pack.get("identity", {})
		var family := str(record.get("family_id", ""))
		if family == "" or records.has(family):
			_issues.append("community pack: missing or duplicate identity '%s'" % family)
			continue
		records[family] = record
		(fams as Array).append(family)
	for fid in records:
		var d: Dictionary = records[fid]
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


# Reads the files again, after a test replaced data.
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


# For tests: loads the real data, then replaces or adds evolution lines from `families` (family_id -> content like
# <family>.json) and replaces whole top-level sections from roles_override (role_profiles / stances / temp_stances /
# limits). New lines go to the end of index.families. Later BattleConfig.load_default() calls merge the injected data;
# reload() restores the real data.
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


# Everything needed for merging: {roles, families: {family_id: data} in index order, order: [family_id, ...]}.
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


# Form entry (stage / role_source / stance / identity_key, ...), or an empty dictionary.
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


# Form id of an evolution line at a stage. Battle units are identified by creature_id = family id + evolution_stage.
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


# Identity definition (identities.<identity_key>) of a form, or an empty dictionary.
static func identity_of(family_id: String, stage: int) -> Dictionary:
	var e := form_entry(family_id, stage)
	var key := String(e.get("identity_key", ""))
	if key == "":
		return {}
	var ids: Variant = family(family_id).get("identities", {})
	return (ids as Dictionary).get(key, {}) if ids is Dictionary else {}
