extends RefCounted

# Read-only index of single-player content:
# - Pokedex entries: generation one plus the evolution lines registered in RosterCatalog, keyed by form id.
# - Units that can be unlocked and put in a team: evolution lines, keyed by family_id (the stage 1 form id).
# - Egg pools: data/egg_pools.json plus content packs. starter_families are unlocked by default and never in a pool.
# Also rarity weights, hatch times, stars, the order used when a pool is empty, the rare pity and quality_weights.
# Pure data and logic without nodes; tests inject content through from_dicts. Display names always come from Loc and are
# never keys. Roles come from data/identity/<family>.json and are fixed per evolution line; without identity data the
# older style (ranged / melee / tank / support) from the battle config or roster is used.
# There are no fixed stages any more (see pve_rules.gd). has_stage and similar functions remain as empty stubs for callers
# that have not migrated.

const Loc := preload("res://scripts/i18n/loc.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")

const ROSTER_PATH := "res://data/roster_001_151.json"
const BATTLE_CONFIG_PATH := "res://data/battle_config.json"
const EGG_POOLS_PATH := "res://data/egg_pools.json"
const ADVENTURE_ROSTER_PATH := "res://data/adventure_roster.json"
const TEAM_SIZE := 3
const TIER_ORDER: Array[String] = ["common", "uncommon", "rare", "legendary"]
const DRAW_TIERS: Array[String] = ["common", "uncommon", "rare", "legendary"]
const QUALITY_SUM_MAX := 6  # Highest quality sum of three battles (3 x hard, 2 each)
const EGG_SOURCE := "egg"

# Register renamed or merged ids here as "old id" -> "new id". Saves are mapped before unknown ids are dropped, so no
# progress is lost.
const FAMILY_ALIASES := {}
const FORM_ALIASES := {}

var forms: Array = []  # form dictionaries, sorted by Pokedex number
var form_by_id: Dictionary = {}  # form id -> form dictionary
var families: Array[String] = []  # evolution line ids, sorted by the number of their stage 1 form
var family_forms: Dictionary = {}  # family -> Array[String] of form ids, sorted by stage
var evolution_routes: Dictionary = {}   # alternate team family -> source/stage
var starter_families: Array[String] = []
var adventure_roster: Array = []
var developer_mode := false
var automatic_unlocks: Array[String] = []
var reward_source: Dictionary = {}  # family -> how it is unlocked ("egg"); starters are not listed
var egg_tiers: Dictionary = {}          # tier -> {weight, hatch_sec, stars, families}
var egg_tier_order: Array[String] = []  # rarity order: common, uncommon, rare, legendary
var egg_empty_cycle: Array = []  # order in which other pools are tried when the drawn one is empty
var egg_quality_weights: Array = []  # [{min, max, weights: {common, uncommon, rare}}]: quality sum -> rarity weights
var family_tier: Dictionary = {}        # family -> tier
var rare_pity := 10
var commemorative_hatch_sec := 3600
var content_version := ""
var pools_schema_version := 0
var load_errors: Array[String] = []
var _roles: Dictionary = {}  # family -> older style, read from the config on demand
var _roles_loaded := false
var _roster_creatures: Dictionary = {}
# Stub for the removed stages; always empty.
var stages: Array = []
var daily_unlock_stage := ""


static func load_default() -> RefCounted:
	var roster: Variant = RosterCatalog.load_default()
	var pools: Variant = _read_json(EGG_POOLS_PATH)
	if pools is Dictionary:
		pools = RosterCatalog.extend_pools(pools)
	var idx = from_dicts(roster if roster is Dictionary else {}, pools if pools is Dictionary else {})
	idx.adventure_roster = load_adventure_roster()
	if idx.adventure_roster.is_empty():
		idx.load_errors.append("cannot read %s" % ADVENTURE_ROSTER_PATH)
	for family in idx.adventure_roster:
		if not idx.has_family(str(family)):
			idx.load_errors.append("unknown adventure family: %s" % family)
	if not roster is Dictionary:
		idx.load_errors.append("cannot read %s" % ROSTER_PATH)
	if not pools is Dictionary:
		idx.load_errors.append("cannot read %s" % EGG_POOLS_PATH)
	return idx


static func load_adventure_roster() -> Array:
	var raw: Variant = _read_json(ADVENTURE_ROSTER_PATH)
	return raw if raw is Array else []


func adventure_allows(family: String) -> bool:
	if developer_mode:
		return has_family(family)
	return adventure_roster.is_empty() or adventure_roster.has(family)


func adventure_families_from(source: Array) -> Array:
	return source.filter(func(family): return adventure_allows(str(family)))


# pools = null reads data/egg_pools.json.
static func from_dicts(roster: Dictionary, pools: Variant = null) -> RefCounted:
	var idx := new()
	var p: Variant = pools if pools is Dictionary else _read_json(EGG_POOLS_PATH)
	idx._build(roster, p if p is Dictionary else {})
	return idx


static func _read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


func _build(roster: Dictionary, pools: Dictionary) -> void:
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
	evolution_routes = roster.get("evolution_routes", {})
	for raw in RosterCatalog.battle_forms(roster):
		if not raw is Dictionary:
			continue
		var fd: Dictionary = raw
		var fid := str(fd.get("id", ""))
		var fam: String = str(fd.get("family_id", ""))
		if fam == "" or not form_by_id.has(fid):
			continue
		if not family_forms.has(fam):
			family_forms[fam] = []
			families.append(fam)
		(family_forms[fam] as Array).append(fid)
	for fam in families:
		var list: Array = family_forms[fam]
		list.sort_custom(func(a: String, b: String) -> bool: return int(form_by_id[a].get("stage", 0)) < int(form_by_id[b].get("stage", 0)))
	_build_pools(pools)


func _build_pools(pools: Dictionary) -> void:
	var ver: Variant = pools.get("schema_version", 0)
	pools_schema_version = int(ver) if (ver is int or ver is float) else 0
	content_version = str(pools.get("content_version", ""))
	rare_pity = maxi(1, int(pools.get("rare_pity", 10)))
	commemorative_hatch_sec = maxi(1, int(pools.get("commemorative_hatch_sec", 3600)))
	var starters: Variant = pools.get("starter_families", [])
	if starters is Array:
		for s in starters:
			starter_families.append(str(s))
	for family in pools.get("automatic_unlocks", []):
		if starter_families.has(str(family)):
			automatic_unlocks.append(str(family))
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
	var rows: Variant = pools.get("quality_weights", [])
	if rows is Array:
		for raw in rows:
			if not raw is Dictionary:
				continue
			var rd: Dictionary = raw
			var weights := {}
			var rw: Variant = rd.get("weights", {})
			if rw is Dictionary:
				for t in DRAW_TIERS:
					var v: Variant = (rw as Dictionary).get(t, 0.0)
					weights[t] = float(v) if (v is float or v is int) else -1.0
			var lo: Variant = rd.get("min", -1)
			var hi: Variant = rd.get("max", -1)
			egg_quality_weights.append({"min": int(lo) if (lo is int or lo is float) else -1, "max": int(hi) if (hi is int or hi is float) else -1, "weights": weights})


# ---------------------------------------------------------------- queries

func has_form(form_id: String) -> bool:
	return form_by_id.has(form_id)


func has_family(family_id: String) -> bool:
	return family_forms.has(family_id)


func form(form_id: String) -> Dictionary:
	var v: Variant = form_by_id.get(form_id, {})
	return v as Dictionary


func family_of(form_id: String) -> String:
	return str(form(form_id).get("family_id", ""))


func form_stage(form_id: String) -> int:
	return int(form(form_id).get("stage", 0))


# Form id of an evolution line at a stage, or "".
func form_for(family_id: String, stage: int) -> String:
	for fid in family_forms.get(family_id, []):
		if form_stage(str(fid)) == stage:
			return str(fid)
	return ""


# Role of an evolution line from IdentityData; falls back to the older style without identity data.
func family_role(family_id: String) -> String:
	var unite := IdentityData.family_role(family_id)
	if unite != "":
		return unite
	return legacy_family_role(family_id)


# Older style (ranged / melee / tank / support): battle config first, then the roster.
func legacy_family_role(family_id: String) -> String:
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


# Role of a form. It is fixed per evolution line, except in the fallback without identity data, where the older style may
# differ by stage.
func form_role(form_id: String) -> String:
	var family_id := family_of(form_id)
	var unite := IdentityData.family_role(family_id)
	if unite != "":
		return unite
	var base := legacy_family_role(family_id)
	var stage := form_stage(form_id)
	var creature: Variant = _roster_creatures.get(family_id, {})
	if creature is Dictionary:
		var evo: Variant = (creature as Dictionary).get("evolution", {})
		if evo is Dictionary:
			for raw in (evo as Dictionary).get("stages", []):
				if raw is Dictionary and int((raw as Dictionary).get("stage", 0)) == stage:
					return str((raw as Dictionary).get("role", base))
	return base


# Identity entry of a form (forms.<form_id> in data/identity/<family>.json), or {}.
func form_identity(form_id: String) -> Dictionary:
	var e := IdentityData.form(form_id)
	if e.is_empty():
		# When the Pokedex form id differs from the identity form id, look it up by evolution line and stage.
		var fam := family_of(form_id)
		if fam != "":
			e = IdentityData.form_entry(fam, form_stage(form_id))
	return e


# Combat stance of a form (an id in roles.json stances such as mobile_poke / guardian), or "".
func form_stance(form_id: String) -> String:
	return str(form_identity(form_id).get("stance", ""))


# Origin of a form's role: unite (official) / unite_extended (extended by this project) / project, or "".
func form_role_source(form_id: String) -> String:
	var src := str(form_identity(form_id).get("role_source", ""))
	return src if IdentityData.ROLE_SOURCES.has(src) else ""


# Note on the origin of the role, written in Chinese in the data, or "".
func form_source_note(form_id: String) -> String:
	return str(form_identity(form_id).get("source_note", ""))


func form_source_url(form_id: String) -> String:
	return str(form_identity(form_id).get("source_url", ""))


func stage1_form(family_id: String) -> String:
	return form_for(family_id, 1)


func forms_of_family(family_id: String) -> Array:
	return (family_forms.get(family_id, []) as Array).duplicate()


# Alternate routes use the destination form on selection tiles and egg reveals.
func team_form(family_id: String) -> String:
	return form_for(family_id, _team_form_stage(family_id))


func _team_form_stage(family_id: String) -> int:
	if evolution_routes.has(family_id):
		return int(evolution_routes[family_id].stage)
	return int(_roster_creatures.get(family_id, {}).get("team_form_stage", 1))


# Set of family ids in the battle config (family -> true), for content checks such as PveRules.validate.
func known_families() -> Dictionary:
	var out := {}
	for fam in families:
		out[fam] = true
	return out


# ---------------------------------------------------------------- stubs for the removed stages (always empty)

func has_stage(_stage_id: String) -> bool:
	return false


func stage(_stage_id: String) -> Dictionary:
	return {}


func stage_ids() -> Array[String]:
	var out: Array[String] = []
	return out


func stage_name(_stage_id: String) -> String:
	return ""


func npc_name(_stage_id: String) -> String:
	return ""


# ---------------------------------------------------------------- egg pools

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


# Rarity weights {common, uncommon, rare, legendary: 0} for the quality sum of three battles, clamped to 0..6. Uses each
# pool's base weight if quality_weights has no matching row. The legendary weight is always 0.
func quality_tier_weights(quality_sum: int) -> Dictionary:
	var q := clampi(quality_sum, 0, QUALITY_SUM_MAX)
	var out := {}
	var found := false
	for row in egg_quality_weights:
		var rd: Dictionary = row
		if q >= int(rd["min"]) and q <= int(rd["max"]):
			for t in DRAW_TIERS:
				out[t] = maxf(0.0, float((rd["weights"] as Dictionary).get(t, 0.0)))
			found = true
			break
	if not found:
		for t in DRAW_TIERS:
			out[t] = maxf(0.0, egg_tier_weight(t))
	return out


# Egg pool that contains an evolution line, or "" (e.g. starters).
func tier_of_family(family_id: String) -> String:
	return str(family_tier.get(family_id, ""))


func map_family(family_id: String) -> String:
	return str(FAMILY_ALIASES.get(family_id, family_id))


func map_form(form_id: String) -> String:
	return str(FORM_ALIASES.get(form_id, form_id))


# ---------------------------------------------------------------- text (from Loc; names are never keys)

func form_name(form_id: String) -> String:
	var f := form(form_id)
	if f.is_empty():
		return form_id
	return Loc.pokemon_name(str(f.get("family_id", form_id)), int(f.get("stage", 1)))


func family_name(family_id: String) -> String:
	var fid := team_form(family_id)
	return form_name(fid) if fid != "" else Loc.pokemon_name(family_id, 1)


func family_list_text(family_ids: Array) -> String:
	var names: Array[String] = []
	for fam in family_ids:
		names.append(family_name(str(fam)))
	return Loc.t("progress.list_sep").join(names)


# ---------------------------------------------------------------- content checks

# Returns every problem (empty = valid): starters, each line in exactly one pool, and the quality table.
func validate() -> Array[String]:
	var errors: Array[String] = load_errors.duplicate()
	if starter_families.size() < TEAM_SIZE:
		errors.append("starter_families must list at least %d families" % TEAM_SIZE)
	var starter_seen := {}
	for fam in starter_families:
		if not has_family(fam) or stage1_form(fam).is_empty():
			errors.append("starter %s is not a roster stage-1 family" % fam)
		if starter_seen.has(fam):
			errors.append("starter %s duplicated" % fam)
		starter_seen[fam] = true
	_validate_pools(errors, starter_seen)
	_validate_quality(errors)
	for fam in families:
		if not starter_seen.has(fam) and not family_tier.has(fam):
			errors.append("family %s cannot be obtained (neither starter nor in an egg pool)" % fam)
	return errors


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
			if not has_family(f) or stage1_form(f).is_empty():
				errors.append("egg tier %s lists unknown family %s" % [tier, f])
			if starter_seen.has(f):
				errors.append("egg tier %s lists starter %s" % [tier, f])
			if counted.has(f):
				errors.append("family %s in two egg pools (%s, %s)" % [f, counted[f], tier])
			counted[f] = tier
	for t in DRAW_TIERS:
		if not egg_tiers.has(t):
			errors.append("egg tier %s missing" % t)
	for t in egg_empty_cycle:
		if not egg_tiers.has(str(t)):
			errors.append("empty_pool_cycle lists unknown tier %s" % t)


# The quality table must cover 0..6 in ascending order without gaps or overlaps, and every row needs three non-negative
# weights that add up to 1 (+-0.001).
func _validate_quality(errors: Array[String]) -> void:
	if egg_quality_weights.is_empty():
		errors.append("quality_weights missing")
		return
	var expect := 0
	for row in egg_quality_weights:
		var rd: Dictionary = row
		var lo: int = int(rd["min"])
		var hi: int = int(rd["max"])
		if lo != expect or hi < lo:
			errors.append("quality_weights row %d..%d must start at %d" % [lo, hi, expect])
		expect = hi + 1
		var total := 0.0
		for t in DRAW_TIERS:
			var w: float = float((rd["weights"] as Dictionary).get(t, -1.0))
			if w < 0.0:
				errors.append("quality_weights row %d..%d: %s weight missing or negative" % [lo, hi, t])
			total += maxf(0.0, w)
		if absf(total - 1.0) > 0.001:
			errors.append("quality_weights row %d..%d weights sum to %.3f, not 1" % [lo, hi, total])
	if expect != QUALITY_SUM_MAX + 1:
		errors.append("quality_weights must cover quality sums 0..%d" % QUALITY_SUM_MAX)
