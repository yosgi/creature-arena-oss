extends RefCounted

# Resolves move effect profiles (data/vfx_profiles.json): which profile a move uses, the primitives of each phase and
# the look of projectiles. Also maps statuses to the categories shared by the arena and the HUD.
# Does not draw; effect_layer.gd and arena_view.gd do.
# A missing profile or field falls back silently: by kind, then by type, then to `fallback`.
# Trait effects look in data/identity/<family>.json first; those profiles are registered in this instance as
# identity/<family>/<vfx> and never touch the shared cache.

const IdentityData := preload("res://scripts/battle/identity_data.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")

const PATH := "res://data/vfx_profiles.json"
const PHASES: Array[String] = ["cast", "travel", "impact", "aura"]
const MELEE_KINDS: Array[String] = ["melee", "dash"]

# Known status ids. Others are inferred from their fields in the statuses config.
const CATEGORY_BY_ID := {
	"atk_up": "attack_up", "attack_up": "attack_up", "swords_dance": "attack_up",
	"def_up": "defense_up", "defense_up": "defense_up", "harden": "defense_up",
	"speed_up": "speed_up", "agility": "speed_up", "haste": "speed_up",
	"crit_up": "crit_up", "focus_energy": "crit_up", "focus": "crit_up", "crit_stage_up": "crit_up",
	"slow": "speed_down", "speed_down": "speed_down", "rooted": "rooted",
	"atk_down": "attack_down", "attack_down": "attack_down", "def_down": "defense_down", "defense_down": "defense_down",
	"paralysis": "paralysis", "paralyzed": "paralysis", "sleep": "sleep", "asleep": "sleep", "stun": "stun", "freeze": "freeze", "flinch": "stun", "stunned": "stun",
	"protect": "protect", "protected": "protect", "protecting": "protect",
	"regen": "heal", "heal": "heal", "burn": "burn", "poisoned": "poison", "poison": "poison", "toxic": "poison", "seeded": "poison",
	"mark": "mark", "taunt": "taunt", "crit_guard": "defense_up", "mist_ward": "guard",
	"partner_guard": "guard", "fortify": "guard", "untargetable": "phasing", "heal_block": "heal_block",
	"partner_haste": "speed_up", "quashed": "action_down",
}
const CONTROL_CATEGORIES: Array[String] = ["paralysis", "sleep", "stun", "freeze"]
# Persistent effect used when neither profile.aura nor status_auras names one.
const AURA_BY_CATEGORY := {
	"speed_up": "afterimage", "attack_up": "blades", "crit_up": "focus", "defense_up": "guard_up", "speed_down": "slow", "rooted": "snare",
	"attack_down": "debuff", "defense_down": "debuff", "action_down": "debuff", "paralysis": "static", "sleep": "zzz", "stun": "stars",
	"freeze": "ice", "guard": "guard_plates", "phasing": "phase", "heal_block": "heal_block",
	"protect": "barrier", "heal": "regen", "burn": "flames", "poison": "bubbles", "mark": "mark", "taunt": "taunt",
}
# Effects players react to keep the same silhouette regardless of the move that applied them.
const FIXED_STATUS_AURAS := ["freeze", "sleep", "stun", "paralysis", "rooted", "speed_down", "protect", "guard",
	"phasing", "heal_block", "burn", "poison"]
# Category -> row of the status atlas, for both persistent icons and the one-shot sprite when a status lands.
# Categories without a row keep their vector drawing.
const CATEGORY_SPRITE := {
	"burn": "status_burn", "poison": "status_poison", "sleep": "status_sleep", "stun": "status_stun",
}
# Icon order: control and protection first because they change what the player should do, then debuffs, then buffs.
const CATEGORY_ORDER: Array[String] = ["freeze", "sleep", "stun", "paralysis", "rooted", "protect", "phasing", "taunt", "mark", "heal_block", "burn", "poison", "speed_down",
	"action_down", "attack_down", "defense_down", "attack_up", "speed_up", "crit_up", "guard", "defense_up", "heal", "other"]

static var _cache: Dictionary = {}       # path -> data
# Profiles of the base file with every roster pack merged in. Merging reads and copies all packs, too slow for the
# start of each battle.
static var _roster_profiles: Dictionary = {}

var data: Dictionary = {}
var profiles: Dictionary = {}
var type_defaults: Dictionary = {}
var kind_defaults: Dictionary = {}
var status_auras: Dictionary = {}
var fallback_id := "default"
var family_profiles: Dictionary = {}     # family -> {vfx id: profile}, read from IdentityData on first use


func _init(path: String = PATH) -> void:
	data = load_data(path)
	var shared := _dict(data.get("profiles", {}))
	if path == PATH:
		if _roster_profiles.is_empty():
			_roster_profiles = RosterCatalog.extend_section(shared, "vfx_profiles")
		shared = _roster_profiles
	profiles = shared.duplicate()   # shallow copy, so that registering trait profiles does not change the shared cache
	type_defaults = _dict(data.get("type_defaults", {}))
	kind_defaults = _dict(data.get("kind_defaults", {}))
	status_auras = _dict(data.get("status_auras", {}))
	fallback_id = str(data.get("fallback", "default"))


static func load_data(path: String = PATH) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	var out: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			out = parsed
	_cache[path] = out
	return out


static func _dict(v: Variant) -> Dictionary:
	return v as Dictionary if v is Dictionary else {}


static func _arr(v: Variant) -> Array:
	return v as Array if v is Array else []


# base_id wins; otherwise cut at "@".
static func base_move_id(move_id: String, move: Dictionary = {}) -> String:
	var b := str(move.get("base_id", ""))
	if b != "":
		return b
	var cut := move_id.find("@")
	return move_id.substr(0, cut) if cut > 0 else move_id


func has_profile(id: String) -> bool:
	return profiles.has(id)


func profile_ids() -> Array:
	return profiles.keys()


func profile(id: String) -> Dictionary:
	return _dict(profiles.get(id, profiles.get(fallback_id, {})))


# Order: vfx_profile, a profile with the same name (hyphens read as underscores), the kind default, the type default,
# fallback. Form variants (<move_id>@<form_id>) use their own vfx_profile first and then the name of the base move.
func resolve_id(move_id: String, move: Dictionary) -> String:
	var explicit := str(move.get("vfx_profile", ""))
	if explicit != "" and profiles.has(explicit):
		return explicit
	if move_id != "":
		var base := base_move_id(move_id, move)
		if profiles.has(base):
			return base
		var norm := base.replace("-", "_").to_lower()
		if profiles.has(norm):
			return norm
	var kind := str(move.get("kind", ""))
	var kd := str(kind_defaults.get(kind, ""))
	if kd != "" and profiles.has(kd):
		return kd
	var type := str(move.get("type", "normal"))
	var td: Dictionary = _dict(type_defaults.get(type, type_defaults.get("normal", {})))
	var cat := "projectile"
	if kind == "signature":
		cat = "signature"
	elif MELEE_KINDS.has(kind):
		cat = "melee"
	var tid := str(td.get(cat, ""))
	if tid != "" and profiles.has(tid):
		return tid
	return fallback_id if profiles.has(fallback_id) else ""


# The family's own profile first, then a global one with the same name. "" when there is none: the caller then falls back by
# effect type, not to the move fallback.
func identity_profile_id(family: String, vfx_id: String) -> String:
	if vfx_id == "":
		return ""
	var fam := family_vfx_profiles(family)
	var p: Variant = fam.get(vfx_id, null)
	if p is Dictionary and not (p as Dictionary).is_empty():
		var key := "identity/%s/%s" % [family, vfx_id]
		if not profiles.has(key):
			profiles[key] = p
		return key
	if profiles.has(vfx_id):
		return vfx_id
	return ""


func family_vfx_profiles(family: String) -> Dictionary:
	if family == "":
		return {}
	if not family_profiles.has(family):
		family_profiles[family] = _dict(IdentityData.family(family).get("vfx_profiles", {}))
	return family_profiles[family]


# For tests and demos: replaces a family's profiles, including those already registered.
func set_family_profiles(family: String, p: Dictionary) -> void:
	family_profiles[family] = p
	for key in profiles.keys():
		if str(key).begins_with("identity/%s/" % family):
			profiles.erase(key)


# In low-effect mode: profile.low[phase], or else the primitives marked key, or else the first one.
func phase_specs(id: String, phase: String, low: bool = false) -> Array:
	var p := profile(id)
	if p.is_empty():
		return []
	var full: Array = []
	if phase == "beam":
		full = _arr(_dict(p.get("travel", {})).get("beam", []))
	else:
		full = _arr(p.get(phase, []))
	if not low:
		return full
	var lowd := _dict(p.get("low", {}))
	if lowd.has(phase):
		return _arr(lowd[phase])
	var keys: Array = []
	for s in full:
		if s is Dictionary and bool((s as Dictionary).get("key", false)):
			keys.append(s)
	if not keys.is_empty():
		return keys
	return full.slice(0, 1)


func travel(id: String) -> Dictionary:
	return _dict(profile(id).get("travel", {}))


func profile_type(id: String) -> String:
	return str(profile(id).get("type", "normal"))


# "" when the profile has none.
func profile_aura(id: String) -> String:
	return str(_dict(profile(id).get("aura", {})).get("id", ""))


func profile_aura_color(id: String) -> String:
	return str(_dict(profile(id).get("aura", {})).get("color", ""))


# Primitive names and projectile look, used by tests to check that moves are distinguishable.
func outline_signature(id: String) -> String:
	var p := profile(id)
	var parts: Array[String] = []
	for ph in ["cast", "impact"]:
		var names: Array[String] = []
		for s in _arr(p.get(ph, [])):
			names.append(str(_dict(s).get("p", "")))
		names.sort()
		parts.append(",".join(names))
	var tr := _dict(p.get("travel", {}))
	var beam: Array[String] = []
	for s in _arr(tr.get("beam", [])):
		beam.append(str(_dict(s).get("p", "")))
	beam.sort()
	parts.append(str(tr.get("shape", "")) + "/" + ",".join(beam))
	return "|".join(parts)


# The recorded profile aura wins, then status_auras[status id], then the category.
func aura_for_status(sid: String, def: Dictionary, recorded: String = "") -> String:
	var category := status_category(sid, def)
	if category in FIXED_STATUS_AURAS:
		return str(AURA_BY_CATEGORY[category])
	if recorded != "":
		return recorded
	var a := str(status_auras.get(sid, status_auras.get(base_status_id(sid), "")))
	if a != "":
		return a
	return str(AURA_BY_CATEGORY.get(category, ""))


# --- Status categories ---

# speed_up, attack_up, crit_up, defense_up, speed_down, attack_down, defense_down, paralysis, sleep, stun, protect, heal,
# burn, poison, mark, taunt or other.
static func status_category(sid: String, def: Dictionary = {}) -> String:
	if CATEGORY_BY_ID.has(sid):
		return str(CATEGORY_BY_ID[sid])
	var base := base_status_id(sid)
	if CATEGORY_BY_ID.has(base):
		return str(CATEGORY_BY_ID[base])
	var control := str(def.get("control", ""))
	if control in ["paralysis", "sleep", "stun"]:
		return control
	if bool(def.get("protect", false)):
		return "protect"
	if bool(def.get("untargetable", false)):
		return "phasing"
	var stat := str(def.get("stat", ""))
	if stat != "":
		var up := float(def.get("mult", 1.0)) > 1.0 or float(def.get("stage_delta", 0.0)) > 0.0
		match stat:
			"speed":
				return "speed_up" if up else "speed_down"
			"attack":
				return "attack_up" if up else "attack_down"
			"defense":
				return "defense_up" if up else "defense_down"
			"crit_stage", "crit":
				return "crit_up"
	if float(def.get("heal_pct", 0.0)) > 0.0 or float(def.get("heal_pct_per_second", 0.0)) > 0.0:
		return "heal"
	if float(def.get("dot_pct", 0.0)) > 0.0 or float(def.get("damage_pct_per_second", 0.0)) > 0.0:
		return "poison" if sid.contains("poison") or sid.contains("toxic") else "burn"
	if def.has("attack_mult"):
		return "attack_up" if float(def["attack_mult"]) >= 1.0 else "attack_down"
	if def.has("defense_mult"):
		return "defense_up" if float(def["defense_mult"]) >= 1.0 else "defense_down"
	if def.has("speed_mult"):
		return "speed_up" if float(def["speed_mult"]) > 1.0 else "speed_down"
	if def.has("damage_taken_mult"):
		return "guard" if float(def["damage_taken_mult"]) < 1.0 else "mark"
	if def.has("action_interval_mult"):
		return "speed_up" if float(def["action_interval_mult"]) < 1.0 else "action_down"
	if bool(def.get("taunt", false)):
		return "taunt"
	for key in ["paraly", "sleep", "stun", "protect", "speed", "crit", "attack", "defense"]:
		if sid.contains(key):
			match key:
				"paraly":
					return "paralysis"
				"sleep":
					return "sleep"
				"stun":
					return "stun"
				"protect":
					return "protect"
				"speed":
					return "speed_down" if sid.contains("down") else "speed_up"
				"crit":
					return "crit_up"
				"attack":
					return "attack_down" if sid.contains("down") else "attack_up"
				"defense":
					return "defense_down" if sid.contains("down") else "defense_up"
	return "other"


# Strips the strength suffix: attack_up_1 -> attack_up.
static func base_status_id(sid: String) -> String:
	var cut := sid.rfind("_")
	if cut > 0 and sid.substr(cut + 1).is_valid_int():
		return sid.substr(0, cut)
	return sid


static func is_control(cat: String) -> bool:
	return CONTROL_CATEGORIES.has(cat)


# Returns {status_id: {time_left, stacks}}. Accepts {id: seconds}, {id: {time_left, stacks}}, and the split form of a local
# BattleUnit: statuses {id: seconds} with status_stacks {id: stacks}.
static func normalize_statuses(raw: Variant, stacks_raw: Variant = null) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	var d: Dictionary = raw
	for k in d:
		var v: Variant = d[k]
		var tl := 0.0
		var st := 1
		if v is Dictionary:
			var vd: Dictionary = v
			tl = float(vd.get("time_left", vd.get("left", vd.get("duration", 0.0))))
			st = maxi(1, int(vd.get("stacks", 1)))
		elif v is float or v is int:
			tl = float(v)
			if stacks_raw is Dictionary and (stacks_raw as Dictionary).has(k):
				st = maxi(1, int((stacks_raw as Dictionary)[k]))
		out[str(k)] = {"time_left": tl, "stacks": st}
	return out


# Sorted by category: [{id, category, time_left, stacks}]
static func status_entries(statuses: Dictionary, defs: Dictionary = {}) -> Array:
	var out: Array = []
	for sid in statuses:
		var e: Dictionary = statuses[sid]
		var cat := status_category(str(sid), _dict(defs.get(sid, {})))
		out.append({"id": str(sid), "category": cat, "time_left": float(e.get("time_left", 0.0)), "stacks": int(e.get("stacks", 1))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ia := CATEGORY_ORDER.find(str(a["category"]))
		var ib := CATEGORY_ORDER.find(str(b["category"]))
		if ia != ib:
			return ia < ib
		return str(a["id"]) < str(b["id"]))
	return out
