extends RefCounted

# Dex data: filtering, search and details. Pure logic without nodes, and it never writes the save.
# Unseen creatures give nothing away: their type, role, stage and name match no filter or search; only the number does.
# Battle numbers come from the same merged config and battle_unit.gd as real battles.
# Rarity comes from data/egg_pools.json, the egg tiers of this game; without that file no rarity is shown.

const Loc := preload("res://scripts/i18n/loc.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const DEVELOPER_TIERS_PATH := "res://data/developer_tiers.json"
const EGG_POOLS_PATH := "res://data/egg_pools.json"
const CANON_PATH := "res://data/moves_canon.json"
const STATE_FILTERS: Array[String] = ["all", "unlocked", "seen", "unseen"]
const TYPE_ORDER: Array[String] = ["normal", "fire", "water", "grass", "electric", "ice", "fighting", "poison", "ground", "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel", "fairy"]
# Fixed order, same as IdentityData.ROLES; the filter always lists all five.
const ROLE_ORDER: Array[String] = ["attacker", "speedster", "all_rounder", "defender", "supporter"]
const STATS: Array[String] = ["hp", "attack", "defense", "speed"]

var progress = null
var content = null
var cfg = null
var _picker_forms: Array = []
var pools: Dictionary = {}           # family -> {tier, stars, rank}
var _canon_moves: Dictionary = {}    # move id -> canon data, used when the merged config has none
var _adventure_cfg = null
var _developer_tiers: Dictionary = {}
var _search_names: Dictionary = {}   # form id -> normalised names in Chinese and English

# Shared within the process; tests may replace it.
static var _cfg_cache = null


func _init(p_progress, p_cfg = null, p_pools: Variant = null, p_picker: Dictionary = {}) -> void:
	progress = p_progress
	content = p_progress.content if p_progress != null else p_picker["content"]
	cfg = p_cfg
	if content.developer_mode:
		var sample: Variant = _read_json(DEVELOPER_TIERS_PATH)
		if sample is Dictionary:
			_developer_tiers = sample
	if p_progress == null:
		_picker_forms = p_picker["forms"]
		for fid in _picker_forms:
			_search_names[fid] = _names_for(content.form(fid))
		return
	# Prefer the pools already parsed by the content index.
	var pool_doc: Variant = p_pools
	if pool_doc == null and "egg_tiers" in content and not (content.egg_tiers as Dictionary).is_empty():
		pool_doc = {"tiers": content.egg_tiers}
	if pool_doc == null:
		pool_doc = _read_json(EGG_POOLS_PATH)
	if pool_doc is Dictionary:
		_build_pools(pool_doc as Dictionary)
	for f in content.forms:
		var fd: Dictionary = f
		_search_names[str(fd["id"])] = _names_for(fd)


func state_for(form_id: String) -> String:
	return progress.dex_state(form_id) if progress != null else "unlocked"


func developer_tier(form_id: String) -> Dictionary:
	var family: String = content.family_of(form_id)
	if not content.adventure_roster.has(family):
		return {}
	var sample: Dictionary = _developer_tiers.get("results", {}).get(family, {})
	var count := int(_developer_tiers.get("matches_per_route", 0))
	if sample.is_empty() or count <= 0:
		return {}
	return {"tier": String(sample["tier"]), "matches": count, "rate": 100.0 * float(sample["wins"]) / count}


func config():
	if cfg == null:
		if _cfg_cache == null:
			_cfg_cache = BattleConfig.load_default()
		cfg = _cfg_cache
		var canon: Variant = _read_json(CANON_PATH)
		if canon is Dictionary and (canon as Dictionary).get("moves", {}) is Dictionary:
			var cm: Dictionary = (canon as Dictionary)["moves"]
			for id in cm:
				if cm[id] is Dictionary and (cm[id] as Dictionary).get("canon", null) is Dictionary:
					_canon_moves[str(id)] = (cm[id] as Dictionary)["canon"]
	return cfg


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


# Uses `stars` from the file. Otherwise 1, 2, 3 by falling weight, and 4 for tiers with weight 0.
func _build_pools(doc: Dictionary) -> void:
	var tiers: Variant = doc.get("tiers", {})
	if not tiers is Dictionary:
		return
	var ordered: Array = []
	for tid in tiers:
		if tiers[tid] is Dictionary:
			ordered.append([str(tid), float((tiers[tid] as Dictionary).get("weight", 0.0))])
	ordered.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	var rank := 0
	for e in ordered:
		var tid: String = str(e[0])
		var td: Dictionary = (tiers as Dictionary)[tid]
		var r := 4
		if float(e[1]) > 0.0:
			rank += 1
			r = rank
		var stars: int = int(td.get("stars", r if r < 4 else 0))
		var fams: Variant = td.get("families", [])
		if fams is Array:
			for fam in fams:
				pools[str(fam)] = {"tier": tid, "rank": r, "stars": stars}


# --- Names and search ---

static func normalize(text: String) -> String:
	var t := text.strip_edges().to_lower()
	# Chinese input methods often produce full-width digits and letters.
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if c >= 0xFF10 and c <= 0xFF19:
			c = c - 0xFF10 + 0x30
		elif c >= 0xFF41 and c <= 0xFF5A:
			c = c - 0xFF41 + 0x61
		elif c >= 0xFF21 and c <= 0xFF3A:
			c = c - 0xFF21 + 0x61
		out += String.chr(c)
	for ch in [" ", "　", "-", "'", "’", ".", "·", "♀", "♂"]:
		out = out.replace(ch, "")
	return out


func _names_for(fd: Dictionary) -> Array:
	var names: Array = []
	var key := "pokemon.%s.stage%d" % [str(fd.get("family_id", "")), int(fd.get("stage", 1))]
	for raw in [str(fd.get("name_en", "")), str(fd.get("name_zh", "")), str(Loc.table("en").get(key, "")), str(Loc.table("zh_CN").get(key, ""))]:
		var n := normalize(raw)
		if n != "" and not names.has(n):
			names.append(n)
	return names


# "#25" matches exactly; "25" and "No.25" match as prefixes.
static func _number_query(q: String) -> String:
	var s := q.trim_prefix("#").trim_prefix("no")
	if s == "" or not s.is_valid_int() or s.begins_with("-") or s.begins_with("+"):
		return ""
	return s


func search_match(form_id: String, query: String) -> bool:
	var q := normalize(query)
	if q == "":
		return true
	var f: Dictionary = content.form(form_id)
	var num := _number_query(q)
	if num != "":
		var dex := int(f.get("dex", 0))
		if q.begins_with("#"):
			return dex == int(num)
		if ("%03d" % dex).begins_with(num) or str(dex).begins_with(num):
			return true
	# Unseen: the real name must not match.
	if state_for(form_id) == "unseen":
		return false
	for n in _search_names.get(form_id, []):
		if str(n).contains(q):
			return true
	return false


# --- Filtering ---

static func default_filter() -> Dictionary:
	return {"state": "all", "type": "", "role": "", "stage": 0, "query": ""}


static func is_filter_active(filter: Dictionary) -> bool:
	return str(filter.get("state", "all")) != "all" or str(filter.get("type", "")) != "" or str(filter.get("role", "")) != "" \
		or int(filter.get("stage", 0)) != 0 or normalize(str(filter.get("query", ""))) != ""


static func has_attribute_filter(filter: Dictionary) -> bool:
	return str(filter.get("type", "")) != "" or str(filter.get("role", "")) != "" or int(filter.get("stage", 0)) != 0


func matches(form_id: String, filter: Dictionary) -> bool:
	var st: String = state_for(form_id)
	var want: String = str(filter.get("state", "all"))
	if want != "all" and want != st:
		return false
	var f: Dictionary = content.form(form_id)
	if has_attribute_filter(filter) and st == "unseen":
		return false
	var t: String = str(filter.get("type", ""))
	if t != "" and str(f.get("type", "")) != t and str(f.get("secondary_type", "")) != t:
		return false
	var role: String = str(filter.get("role", ""))
	if role != "" and content.form_role(form_id) != role:
		return false
	var stage: int = int(filter.get("stage", 0))
	if stage != 0 and int(f.get("stage", 1)) != stage:
		return false
	return search_match(form_id, str(filter.get("query", "")))


# Sorted by dex number.
func filter_ids(filter: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if progress == null:
		for fid in _picker_forms:
			if matches(fid, filter):
				out.append(fid)
		return out
	for f in content.forms:
		var fid: String = str((f as Dictionary)["id"])
		if matches(fid, filter):
			out.append(fid)
	return out


func type_options() -> Array[String]:
	var present := {}
	for f in content.forms:
		var fd: Dictionary = f
		present[str(fd.get("type", ""))] = true
		present[str(fd.get("secondary_type", ""))] = true
	var out: Array[String] = []
	for t in TYPE_ORDER:
		if present.has(t):
			out.append(t)
	return out


func role_options() -> Array[String]:
	return ROLE_ORDER.duplicate()


func stage_options() -> Array[int]:
	var top := 1
	for f in content.forms:
		top = maxi(top, int((f as Dictionary).get("stage", 1)))
	var out: Array[int] = []
	for i in range(1, top + 1):
		out.append(i)
	return out


# --- Unlock source and rarity ---

# {kind: "starter" | "egg" | "stage", stage_id}
func unlock_source(family_id: String) -> Dictionary:
	if content.starter_families.has(family_id):
		return {"kind": "starter", "stage_id": ""}
	# "egg" for current content; older entries hold a stage id.
	var src: String = str(content.reward_source.get(family_id, ""))
	if src != "" and content.has_stage(src):
		return {"kind": "stage", "stage_id": src}
	return {"kind": "egg", "stage_id": ""}


# {} when the family is in no pool. The screen only shows it for seen or unlocked creatures.
func rarity(family_id: String) -> Dictionary:
	var v: Variant = pools.get(family_id, {})
	return (v as Dictionary).duplicate() if v is Dictionary else {}


# --- Battle data ---

func _adventure_config():
	if _adventure_cfg == null:
		_adventure_cfg = config().for_adventure(content.developer_mode)
	return _adventure_cfg


# Computed exactly as the battle core does.
func form_battle(form_id: String) -> Dictionary:
	var fam: String = content.family_of(form_id)
	var stage: int = content.form_stage(form_id)
	var creature: Dictionary = config().creature(fam)
	if creature.is_empty():
		return {}
	var regular_count: int = creature.get("moves", []).size()
	if content.adventure_allows(fam):
		creature = _adventure_config().creature(fam)
	var u = BattleUnit.new()
	u.setup("dex", "player", 0, fam, creature)
	u.apply_stage(creature, stage)
	var moves: Array[String] = []
	for m in u.move_ids:
		moves.append(str(m))
	return {
		"family": fam,
		"stage": int(u.evolution_stage),
		"max_stage": int(u.max_evolution_stage),
		"hp": int(u.max_hp),
		"attack": int(u.attack),
		"defense": int(u.defense),
		"speed": int(round(float(u.speed))),
		"move_speed": float(u.speed),
		# The role belongs to the evolution line; the stance belongs to the form.
		"role": str(content.form_role(form_id)) if content.has_method("form_role") else str(u.role),
		"stance": str(content.form_stance(form_id)) if content.has_method("form_stance") else "",
		"moves": moves.slice(0, regular_count),
		"adventure_move": moves[regular_count] if moves.size() > regular_count else "",
		"followup": _adventure_config().section("adventure_followups").get(form_id, {}) if content.adventure_allows(fam) else {},
		"signature": str(u.signature_move_id),
		"partner_skill": str(u.partner_skill_id),
		"signature_cooldown": BattleConfig.signature_charge_seconds(config().card("signature"), config().section("combat"), u.evolution_stage, u.speed,
			(_adventure_config() if content.adventure_allows(fam) else config()).move(u.signature_move_id)),
	}


# Falls back to the base move when a form variant is not in the config.
func move_def(move_id: String, use_adventure: bool = false) -> Dictionary:
	if use_adventure or move_id.begins_with("adventure_"):
		var adventure_move: Dictionary = _adventure_config().move(move_id)
		if not adventure_move.is_empty():
			return adventure_move
	var m: Dictionary = config().move(move_id)
	if m.is_empty() and base_move_id(move_id) != move_id:
		m = config().move(base_move_id(move_id))
	return m


# base_id wins; otherwise cut at "@".
func base_move_id(move_id: String) -> String:
	var m: Dictionary = config().move(move_id)
	var b := str(m.get("base_id", ""))
	return b if b != "" else Loc.base_move_id(move_id)


# {} when the move has no canon data.
func move_canon(move_id: String) -> Dictionary:
	var m: Dictionary = move_def(move_id)
	var c: Variant = m.get("canon", null)
	if c is Dictionary:
		return c
	var fb: Variant = _canon_moves.get(base_move_id(move_id), null)
	return fb if fb is Dictionary else {}


func move_name(move_id: String) -> String:
	if move_id == "":
		return ""
	if Loc.has_key("move." + move_id):
		return Loc.move_name(move_id)
	if Loc.has_key("move." + base_move_id(move_id)):
		return Loc.move_name(base_move_id(move_id))
	var c := move_canon(move_id)
	var zh := Loc.get_locale() == "zh_CN"
	var canon_name := str(c.get("name_zh" if zh else "name_en", ""))
	if canon_name != "":
		return canon_name
	return str(move_def(move_id).get("display_name", base_move_id(move_id))).capitalize()


# {next_form, stats: {stat: [old, new]}, slots: [[slot_key, old_id, new_id]]}, or {} for a final form.
func evolution_delta(form_id: String) -> Dictionary:
	var fam: String = content.family_of(form_id)
	var next_form: String = content.form_for(fam, content.form_stage(form_id) + 1)
	if next_form == "":
		return {}
	var a := form_battle(form_id)
	var b := form_battle(next_form)
	if a.is_empty() or b.is_empty():
		return {}
	var stats := {}
	for s in STATS:
		stats[s] = [int(a[s]), int(b[s])]
	var slots: Array = []
	var am: Array = a["moves"]
	var bm: Array = b["moves"]
	for i in maxi(am.size(), bm.size()):
		var old_id: String = str(am[i]) if i < am.size() else ""
		var new_id: String = str(bm[i]) if i < bm.size() else ""
		if old_id != new_id:
			slots.append(["move", old_id, new_id, i + 1])
	if a["adventure_move"] != b["adventure_move"]:
		slots.append(["adventure", a["adventure_move"], b["adventure_move"], 0])
	if str(a["signature"]) != str(b["signature"]):
		slots.append(["signature", str(a["signature"]), str(b["signature"]), 0])
	if str(a["partner_skill"]) != str(b["partner_skill"]):
		slots.append(["partner", str(a["partner_skill"]), str(b["partner_skill"]), 0])
	var cd := [float(a["signature_cooldown"]), float(b["signature_cooldown"])]
	return {"next_form": next_form, "stats": stats, "slots": slots, "signature_cooldown": cd, "role": [str(a["role"]), str(b["role"])],
		"stance": [str(a.get("stance", "")), str(b.get("stance", ""))]}


# Prefers progress.egg.tier.<tier>, then the dex's own text for that number of stars.
static func rarity_label(r: Dictionary) -> String:
	var tier: String = str(r.get("tier", ""))
	for pattern in ["progress.egg.tier.%s", "progress.eggs.tier.%s", "progress.egg.rarity.%s"]:
		var key: String = pattern % tier
		if tier != "" and Loc.has_key(key):
			return Loc.t(key)
	return Loc.t("pokedex.rarity.rank%d" % clampi(int(r.get("rank", 1)), 1, 4))
