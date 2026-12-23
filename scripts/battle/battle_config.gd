extends RefCounted

# Read access to the battle configuration; all balance numbers live in data.
# load_default() merges moves_canon.json -> roster_001_100.json -> battle_config.json (later files win for the same
# move), applies the canon learnsets to roster evolution lines, then adds the combat identity layer (data/identity),
# the curated loadouts and the ultimate patterns. Identity only overrides the fields it writes.
# Missing or invalid optional data falls back to the earlier layer and is noted in merge_issues.
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const DEFAULT_PATH := "res://data/battle_config.json"
const ROSTER_PATH := "res://data/roster_001_151.json"
const CANON_PATH := "res://data/moves_canon.json"
const ATTACK_PATTERNS_PATH := "res://data/attack_patterns.json"
const ULTIMATE_PATH := "res://data/ultimate_profiles.json"
const CURATED_MOVES_PATH := "res://data/curated_moves.json"
const CURATED_LOADOUTS_PATH := "res://data/curated_loadouts_151.json"
const ADVENTURE_MOVES_PATH := "res://data/adventure_moves.json"
const ADVENTURE_ULTIMATES_PATH := "res://data/adventure_ultimates.json"
const PARTNER_SUPPORT_PATH := "res://data/partner_support.json"
# Move kinds the core understands; a canon move of any other kind is skipped. "identity" marks the pseudo-moves of
# identity rules (identity:<family>:<rule>).
const MOVE_KINDS: Array[String] = ["melee", "projectile", "volley", "dash", "signature", "status", "heal", "field", "protect", "guard", "identity"]
# Defaults for fields a canon move leaves out.
const CANON_MOVE_DEFAULTS := {"windup": 0.4, "cooldown": 2.0, "range": 0.0, "power": 0.0, "sfx": "", "vfx": ""}
# Fields move_tuning may override; its notes are stored as tuning_notes.
const TUNABLE_FIELDS: Array[String] = ["power", "windup", "cooldown", "range", "projectile_speed", "spread_deg", "count", "radius", "width",
	"status", "duration", "status_chance", "heal_pct", "shield_reduction", "dash_speed", "vfx_profile", "sfx", "action_start_interval"]
# Allowed range of a form's stat multipliers.
const STAT_MULT_RANGE := Vector2(0.7, 1.4)
const ACTION_INTERVAL_RANGE := Vector2(0.6, 1.5)
const MOVE_SPEED_RANGE := Vector2(0.75, 1.3)
const STAT_KEYS: Array[String] = ["hp", "attack", "defense", "speed"]
# Rule effects that deal damage. A pseudo-move takes its power and type from the first of these.
const DAMAGE_EFFECTS: Array[String] = ["bonus_damage", "chain", "counter_consume", "zone"]
# Id prefix of pseudo-moves.
const IDENTITY_MOVE_PREFIX := "identity:"

var data: Dictionary = {}
# Entries skipped while merging, for tests and content checks. Not logged as errors.
var merge_issues: Array[String] = []
# Notes that are not problems: fallbacks of forms still marked audit.implemented = false, such as a stance that does not
# fit the moves and uses the older movement style.
var identity_notes: Array[String] = []
var _fingerprint: String = ""


# Reads the default files. Returns an empty config and logs an error if battle_config.json cannot be read or parsed.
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
		push_error("battle_config: cannot read roster_001_151.json")
		return from_dict(parsed as Dictionary)
	var roster_data: Variant = RosterCatalog.load_default()
	if not roster_data is Dictionary:
		push_error("battle_config: invalid roster_001_151.json")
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
	for family in roster_data.get("evolution_starters", {}):
		if merged["creatures"].has(family):
			RosterCatalog.prepend_evolution_stage(merged["creatures"][family], str(family),
				roster_data["evolution_starters"][family], _dict(_dict(merged.get("body_scale")).get("stage_defaults")))
	var issues := merge_sources(merged, roster_data as Dictionary, canon)
	issues.append_array(_apply_evolution_routes(merged, roster_data as Dictionary))
	apply_roster_typing(merged, roster_data as Dictionary)
	if canon_issue != "":
		issues.append(canon_issue)
	# Identity layer, on top of canon -> roster -> battle_config.
	var notes: Array[String] = []
	for msg in IdentityData.issues():
		issues.append("identity data: " + msg)
	var identities := IdentityData.bundle()
	_extend_route_identities(identities, roster_data as Dictionary)
	issues.append_array(apply_identity(merged, identities, notes))
	# Curated loadouts come after identity; per-form tuning of the same move is kept.
	var curated_moves: Variant = JSON.parse_string(FileAccess.get_file_as_string(CURATED_MOVES_PATH))
	if curated_moves is Dictionary and (curated_moves as Dictionary).get("moves") is Dictionary:
		for mid in (curated_moves as Dictionary)["moves"]:
			var normalized := normalize_canon_move(String(mid), (curated_moves as Dictionary)["moves"][mid], issues)
			if not normalized.is_empty():
				merged["moves"][mid] = normalized
	else:
		issues.append("curated_moves.json missing or invalid")
	var curated: Variant = JSON.parse_string(FileAccess.get_file_as_string(CURATED_LOADOUTS_PATH))
	if curated is Dictionary and (curated as Dictionary).get("forms") is Dictionary:
		issues.append_array(apply_curated_loadouts(merged, roster_data as Dictionary, RosterCatalog.extend_section((curated as Dictionary)["forms"], "loadouts")))
	else:
		issues.append("curated_loadouts_151.json missing or invalid")
	var partner_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PARTNER_SUPPORT_PATH))
	if partner_data is Dictionary and (partner_data as Dictionary).get("profiles") is Dictionary and (partner_data as Dictionary).get("forms") is Dictionary:
		partner_data["profiles"] = RosterCatalog.extend_section(partner_data["profiles"], "partner_profiles")
		partner_data["forms"] = RosterCatalog.extend_section(partner_data["forms"], "partner_forms")
		merged["partner_support"] = partner_data
	else:
		issues.append("partner_support.json missing or invalid")
	# Ultimate mechanics are the last layer. Unknown ids are ignored so a missing content pack cannot block battles.
	var ultimate_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ULTIMATE_PATH))
	if ultimate_data is Dictionary:
		var profiles: Variant = RosterCatalog.extend_section((ultimate_data as Dictionary).get("moves", {}), "ultimate_profiles")
		if profiles is Dictionary:
			for move_id in merged["moves"]:
				var base_id: String = String(move_id).split("@")[0]
				if String(merged["moves"][move_id].get("kind", "")) == "signature" and profiles.has(base_id):
					merged["moves"][move_id]["ultimate_pattern"] = String(profiles[base_id])
	var attack_profiles: Variant = JSON.parse_string(FileAccess.get_file_as_string(ATTACK_PATTERNS_PATH))
	if attack_profiles is Dictionary:
		merged["attack_patterns"] = RosterCatalog.extend_section(attack_profiles, "attack_patterns")
	else:
		issues.append("attack_patterns.json missing or invalid")
	if not issues.is_empty():
		# A missing, truncated or malformed file would silently give a server template moves, so warn once.
		push_warning("battle_config: %d moves merge issue(s), first: %s" % [issues.size(), issues[0]])
	var cfg := from_dict(merged)
	cfg.merge_issues = issues
	cfg.identity_notes = notes
	return cfg


# Merges the three sources into base in place and returns the problems found.
# Moves: canon -> roster -> base, later wins. Creatures: base first, roster fills the gaps. Learnsets only replace
# evolution lines from the roster; the handcrafted ones in battle_config.json stay as they are.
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
					# Handcrafted lines ignore learnsets unless canon_merge.override_handcrafted is true.
					continue
				var stage_offset := 1 if roster.get("evolution_starters", {}).has(fid) else 0
				apply_learnset(creatures[fid], (ls as Dictionary)[fam], moves, fid, issues, stage_offset)
		elif ls != null:
			issues.append("moves_canon.learnsets is not a Dictionary")
	return issues


static func _apply_evolution_routes(base: Dictionary, roster: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	var creatures: Dictionary = base["creatures"]
	var defaults := _dict(_dict(base.get("body_scale")).get("stage_defaults"))
	for route in roster.get("evolution_routes", {}):
		var spec: Dictionary = roster["evolution_routes"][route]
		var source: Dictionary = creatures.get(spec.source, {})
		if source.is_empty() or BattleUnit.max_stage_of(source) < int(spec.stage) - 1:
			issues.append("evolution route %s: missing source stages from %s" % [route, spec.source])
			continue
		if spec.get("legacy_terminal", false):
			_prepend_shared_opening(creatures[route], route, source, defaults)
			continue
		var terminal := BattleUnit.stage_entry(creatures[route], int(spec.stage))
		var creature := source.duplicate(true)
		var stages: Array = []
		for stage in range(1, int(spec.stage)):
			var entry := BattleUnit.stage_entry(source, stage).duplicate(true)
			entry["stage"] = stage
			if not entry.has("visual_scale"):
				entry["visual_scale"] = float(source.get("visual_scale", 1.0)) * BattleUnit.default_scale(
					defaults, BattleUnit.max_stage_of(source), stage)
			stages.append(entry)
		stages.append(terminal.duplicate(true))
		creature["evolution"] = {"max_stage": spec.stage, "stages": stages}
		creatures[route] = creature
	return issues


# The two branches retain their original base stats. Normalize the copied
# stage's multipliers so the shared opening still has identical battle stats.
static func _prepend_shared_opening(creature: Dictionary, route: String, source: Dictionary, defaults: Dictionary) -> void:
	var opening := BattleUnit.stage_entry(source, 1).duplicate(true)
	var keys := {"hp_mult": "max_hp", "attack_mult": "attack", "defense_mult": "defense", "speed_mult": "speed"}
	for multiplier in keys:
		var stat: String = keys[multiplier]
		opening[multiplier] = float(opening.get(multiplier, 1.0)) * float(source[stat]) / float(creature[stat])
	var source_scale := float(source.get("visual_scale", 1.0))
	var visual_default := source_scale * BattleUnit.default_scale(defaults, BattleUnit.max_stage_of(source), 1)
	opening["visual_scale"] = float(opening.get("visual_scale", visual_default))
	var radius_scale := float(opening.get("radius_mult", float(opening["visual_scale"]) / source_scale))
	opening["radius_mult"] = radius_scale * float(source.get("radius", 16.0)) / float(creature.get("radius", 16.0))
	RosterCatalog.prepend_evolution_stage(creature, route, opening, defaults)


static func _extend_route_identities(bundle: Dictionary, roster: Dictionary) -> void:
	var families: Dictionary = bundle["families"]
	for route in roster.get("evolution_routes", {}):
		var spec: Dictionary = roster["evolution_routes"][route]
		var source: Dictionary = families.get(spec.source, {})
		var route_data: Dictionary = families.get(route, {}).duplicate(true)
		if route_data.is_empty() or source.is_empty():
			continue
		for form_id in source["forms"]:
			var form: Dictionary = source["forms"][form_id]
			if int(form.stage) >= int(spec.stage):
				continue
			var shared := form.duplicate()
			shared["shared_role"] = source["role"]
			route_data["forms"][form_id] = shared
			var key := str(form.get("identity_key", ""))
			if key != "" and source["identities"].has(key):
				route_data["identities"][key] = source["identities"][key]
		families[route] = route_data


# The roster records the modern typing of each form; battle config stores families.
# Copy both types onto every evolution stage so a form can gain a type on evolution.
static func apply_roster_typing(base: Dictionary, roster: Dictionary) -> void:
	var creatures: Dictionary = base.get("creatures", {})
	for raw in RosterCatalog.battle_forms(roster):
		if not raw is Dictionary:
			continue
		var form: Dictionary = raw
		var family := String(form.get("family_id", ""))
		var stage := int(form.get("stage", 0))
		if not creatures.has(family) or stage < 1:
			continue
		var creature: Dictionary = creatures[family]
		if stage == 1:
			creature["type"] = String(form.get("type", creature.get("type", "normal")))
			creature["secondary_type"] = String(form.get("secondary_type", ""))
		var evo: Dictionary = creature.get("evolution", {})
		var stages: Array = evo.get("stages", [])
		for entry in stages:
			if entry is Dictionary and int(entry.get("stage", 0)) == stage:
				entry["type"] = String(form.get("type", creature.get("type", "normal")))
				entry["secondary_type"] = String(form.get("secondary_type", ""))
				break


static func apply_curated_loadouts(base: Dictionary, roster: Dictionary, forms: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	var families := {}
	for form in RosterCatalog.battle_forms(roster):
		if not form is Dictionary:
			continue
		var form_id := String(form.get("id", ""))
		var family_id := String(form.get("family_id", ""))
		var stage := int(form.get("stage", 0))
		if not forms.get(form_id) is Dictionary or not base["creatures"].has(family_id) or stage < 1:
			issues.append("curated loadout missing: %s" % form_id)
			continue
		if not families.has(family_id):
			families[family_id] = {}
		var loadout: Dictionary = (forms[form_id] as Dictionary).duplicate(true)
		# Existing per-form tuning still applies to the same move; only wrongly inherited slots are corrected.
		if loadout.get("moves") is Array:
			var selected: Array = loadout["moves"]
			for i in selected.size():
				var tuned := "%s@%s" % [String(selected[i]), form_id]
				if base["moves"].has(tuned):
					selected[i] = tuned
		for field in ["signature", "partner_skill"]:
			var tuned := "%s@%s" % [String(loadout.get(field, "")), form_id]
			if base["moves"].has(tuned):
				loadout[field] = tuned
		families[family_id][str(stage)] = loadout
	for family_id in families:
		apply_learnset(base["creatures"][family_id], families[family_id], base["moves"], String(family_id), issues)
	return issues


# Canon move -> move dictionary for the core, or {} if invalid. type falls back to canon.type and display_name to
# canon.name_en. status_target is also written to the older key `target`, since the core accepts both.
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


# The moves of stage n are the two base moves with the move_overrides of stages 1..n applied in order. After a learnset
# replaces some stages, rewrites `moves` (stage 1) and the full mapping of every later stage. A stage that names a
# missing move is skipped as a whole.
static func apply_learnset(creature: Dictionary, src: Variant, moves: Dictionary, fid: String, issues: Array[String], stage_offset: int = 0) -> void:
	if not src is Dictionary:
		issues.append("learnset %s is not a Dictionary" % fid)
		return
	var evo: Dictionary = creature.get("evolution", {}) if creature.get("evolution", {}) is Dictionary else {}
	var stages: Array = evo.get("stages", []) if evo.get("stages", []) is Array else []
	var max_stage := maxi(1, int(evo.get("max_stage", 1)))
	var base: Array = (creature.get("moves", []) as Array).duplicate() if creature.get("moves", []) is Array else []
	# Resolve each stage's moves from the original data first.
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
		if stage < 1 or stage + stage_offset > max_stage or not entry_src is Dictionary:
			issues.append("learnset %s: bad stage key '%s'" % [fid, String(key)])
			continue
		stage += stage_offset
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


# ---------------------------------------------------------------- identity layer

# Merges an identity bundle (IdentityData.bundle(): {roles, families}) into base in place. Returns the problems; `notes`
# collects harmless fallbacks.
# A creature gets unite_role and family_id. Each form writes to its stage entry (created if missing):
# form_id, role_source, stance, move_style, identity_key, ai_profile (role_profiles -> stance -> form),
# preferred_range, action_interval_mult, move_speed_mult, hp / attack / defense / speed_mult (stage x stat_mult),
# identity_vfx / identity_sfx, moves / signature / partner_skill overrides, and move_tuning as derived moves
# "<id>@<form>" with a base_id.
# move_style comes from the stance. A ranged or support style without a damaging projectile or volley falls back to the
# older role; that is an issue for implemented forms and a note for the others.
# base.identity = {limits, role_profiles, stances, temp_stances,
# families: {fid: {role, identities, vfx_profiles, sfx_sounds, forms: {form: stage}}}}.
# Every rule registers a pseudo-move identity:<family>:<rule> of kind identity.
static func apply_identity(base: Dictionary, bundle: Dictionary, notes: Array[String] = []) -> Array[String]:
	var issues: Array[String] = []
	var roles_d: Dictionary = _dict(bundle.get("roles"))
	var stances: Dictionary = _dict(roles_d.get("stances"))
	var profiles: Dictionary = _dict(roles_d.get("role_profiles"))
	var section := {
		"limits": _dict(roles_d.get("limits")).duplicate(true),
		"role_profiles": profiles.duplicate(true),
		"stances": stances.duplicate(true),
		"temp_stances": _dict(roles_d.get("temp_stances")).duplicate(true),
		"families": {},
	}
	base["identity"] = section
	var families: Dictionary = _dict(bundle.get("families"))
	if families.is_empty():
		issues.append("identity: no family data; battle runs on legacy roles")
		return issues
	var moves: Dictionary = _dict(base.get("moves"))
	base["moves"] = moves
	var creatures: Dictionary = _dict(base.get("creatures"))
	for fid_v in families:
		var fid := String(fid_v)
		if not families[fid_v] is Dictionary:
			issues.append("identity %s: family data is not a Dictionary" % fid)
			continue
		if not creatures.get(fid) is Dictionary:
			issues.append("identity %s: unknown family in battle config" % fid)
			continue
		_apply_identity_family(fid, families[fid_v], creatures[fid], moves, section, profiles, stances, issues, notes)
	return issues


static func _apply_identity_family(fid: String, fam: Dictionary, cr: Dictionary, moves: Dictionary, section: Dictionary,
		profiles: Dictionary, stances: Dictionary, issues: Array[String], notes: Array[String]) -> void:
	var role := String(fam.get("role", ""))
	if not IdentityData.ROLES.has(role):
		issues.append("identity %s: unknown role '%s'" % [fid, role])
		role = ""
	cr["unite_role"] = role
	cr["family_id"] = fid
	var identities: Dictionary = _dict(fam.get("identities"))
	var fam_out := {"role": role, "identities": identities.duplicate(true), "vfx_profiles": _dict(fam.get("vfx_profiles")).duplicate(true),
		"sfx_sounds": _dict(fam.get("sfx_sounds")).duplicate(true), "forms": {}}
	(section["families"] as Dictionary)[fid] = fam_out
	_register_identity_moves(fid, identities, String(cr.get("type", "normal")), moves, issues)
	if not cr.get("evolution") is Dictionary:
		cr["evolution"] = {"max_stage": 1, "stages": []}
	var evo: Dictionary = cr["evolution"]
	if not evo.get("stages") is Array:
		evo["stages"] = []
	var stages: Array = evo["stages"]
	var max_stage := maxi(1, int(evo.get("max_stage", 1)))
	var base_row: Array = []
	for m in (cr.get("moves", []) if cr.get("moves", []) is Array else []):
		base_row.append(String(m))
	# Moves per stage in the original data.
	var eff := {}
	var cum := {}
	for s in range(1, max_stage + 1):
		var ov: Variant = _stage_of(stages, s).get("move_overrides", {})
		if ov is Dictionary:
			for k in ov:
				cum[String(k)] = String((ov as Dictionary)[k])
		var row: Array = []
		for b in base_row:
			row.append(String(cum.get(String(b), String(b))))
		eff[s] = row
	var changed := false
	# Sort forms by stage, because inheritance depends on the order.
	var forms_src: Dictionary = _dict(fam.get("forms"))
	var ordered: Array = []
	for form_v in forms_src:
		var fe: Variant = forms_src[form_v]
		if not fe is Dictionary:
			issues.append("identity %s/%s: form entry is not a Dictionary" % [fid, String(form_v)])
			continue
		var s := int((fe as Dictionary).get("stage", 0))
		if s < 1 or s > max_stage:
			issues.append("identity %s/%s: stage %d outside 1..%d" % [fid, String(form_v), s, max_stage])
			continue
		ordered.append([s, String(form_v)])
	ordered.sort()
	var stance_of := {}
	# First pass: stance, identity_key, AI, stats and move overrides.
	for pair in ordered:
		var s: int = pair[0]
		var form_id: String = pair[1]
		var fe: Dictionary = forms_src[form_id]
		var where := "identity %s/%s" % [fid, form_id]
		var st := _stage_of(stages, s)
		if st.is_empty():
			st = {"stage": s}
			stages.append(st)
		(fam_out["forms"] as Dictionary)[form_id] = s
		st["form_id"] = form_id
		if fe.has("role_source"):
			st["role_source"] = String(fe["role_source"])
		var stance := String(fe.get("stance", ""))
		var stance_def: Dictionary = {}
		if stance != "":
			if stances.get(stance) is Dictionary:
				stance_def = stances[stance]
				st["stance"] = stance
				stance_of[form_id] = stance_def
			else:
				issues.append("%s: unknown stance '%s'" % [where, stance])
		var key := String(fe.get("identity_key", ""))
		if key != "":
			if identities.get(key) is Dictionary:
				st["identity_key"] = key
			else:
				issues.append("%s: identity_key '%s' not in identities" % [where, key])
		var stage_role := String(fe.get("shared_role", role))
		if stage_role != role:
			st["unite_role"] = stage_role
		var ai: Dictionary = _dict(profiles.get(stage_role)).duplicate(true)
		ai.merge(_dict(stance_def.get("ai_profile")), true)
		ai.merge(_dict(fe.get("ai_profile")), true)
		st["ai_profile"] = ai
		if fe.has("preferred_range"):
			st["preferred_range"] = maxf(0.0, float(fe["preferred_range"]))
		if fe.has("action_interval_multiplier"):
			st["action_interval_mult"] = _clamp_noted(float(fe["action_interval_multiplier"]), ACTION_INTERVAL_RANGE, where + " action_interval_multiplier", issues)
		if fe.has("move_speed_multiplier"):
			st["move_speed_mult"] = _clamp_noted(float(fe["move_speed_multiplier"]), MOVE_SPEED_RANGE, where + " move_speed_multiplier", issues)
		var sm := _dict(fe.get("stat_mult"))
		for k in sm:
			if not STAT_KEYS.has(String(k)):
				issues.append("%s: unknown stat_mult key '%s'" % [where, String(k)])
				continue
			var v := _clamp_noted(float(sm[k]), STAT_MULT_RANGE, "%s stat_mult.%s" % [where, String(k)], issues)
			st[String(k) + "_mult"] = float(st.get(String(k) + "_mult", 1.0)) * v
		if not sm.is_empty():
			st["identity_stat_mult"] = sm.duplicate()
		var lm: Variant = fe.get("moves", null)
		if lm is Array:
			var ok := (lm as Array).size() == base_row.size() and not base_row.is_empty()
			for mid in lm:
				if not moves.get(String(mid)) is Dictionary:
					ok = false
			if ok:
				var row2: Array = []
				for mid in lm:
					row2.append(String(mid))
				eff[s] = row2
				changed = true
			else:
				issues.append("%s: moves %s invalid (need %d existing move ids)" % [where, str(lm), base_row.size()])
		for field in ["signature", "partner_skill"]:
			if not fe.has(field):
				continue
			var mid2 := String(fe[field])
			var mv: Dictionary = _dict(moves.get(mid2))
			var kind := String(mv.get("kind", ""))
			if mv.is_empty() or (field == "signature") != (kind == "signature"):
				issues.append("%s: %s '%s' invalid" % [where, field, mid2])
				continue
			st[field] = mid2
			if s == 1:
				cr[field] = mid2
		if fe.has("vfx"):
			st["identity_vfx"] = String(fe["vfx"])
		if fe.has("sfx"):
			st["identity_sfx"] = String(fe["sfx"])
	# Effective signature and partner skill, accumulated like battle_unit.apply_stage does.
	var sig := {}
	var par := {}
	var cur_sig := String(cr.get("signature", ""))
	var cur_par := String(cr.get("partner_skill", ""))
	for s in range(1, max_stage + 1):
		var e := _stage_of(stages, s)
		if e.has("signature"):
			cur_sig = String(e["signature"])
		if e.has("partner_skill"):
			cur_par = String(e["partner_skill"])
		sig[s] = cur_sig
		par[s] = cur_par
	# Second pass: derived moves from move_tuning.
	for pair in ordered:
		var s: int = pair[0]
		var form_id: String = pair[1]
		var tuning := _dict((forms_src[form_id] as Dictionary).get("move_tuning"))
		var where := "identity %s/%s" % [fid, form_id]
		for mid_v in tuning:
			var mid := String(mid_v)
			var src: Dictionary = _dict(moves.get(mid))
			var over: Dictionary = _dict(tuning[mid_v])
			if src.is_empty() or mid.contains("@"):
				issues.append("%s: move_tuning base '%s' unknown or already derived" % [where, mid])
				continue
			var used: bool = (eff[s] as Array).has(mid) or String(sig[s]) == mid or String(par[s]) == mid
			if not used:
				issues.append("%s: move_tuning '%s' not used by this form" % [where, mid])
				continue
			var derived: Dictionary = src.duplicate(true)
			for k_v in over:
				var k := String(k_v)
				if k == "notes":
					derived["tuning_notes"] = String(over[k_v])
				elif TUNABLE_FIELDS.has(k):
					derived[k] = over[k_v]
				else:
					issues.append("%s: move_tuning.%s field '%s' not tunable" % [where, mid, k])
			derived["base_id"] = String(src.get("base_id", mid))
			var did := "%s@%s" % [mid, form_id]
			moves[did] = derived
			var row3: Array = eff[s]
			for i in row3.size():
				if String(row3[i]) == mid:
					row3[i] = did
					changed = true
			for pk in [["signature", sig], ["partner_skill", par]]:
				var field2: String = pk[0]
				var eff_map: Dictionary = pk[1]
				if String(eff_map[s]) != mid:
					continue
				_stage_of(stages, s)[field2] = did
				if s == 1:
					cr[field2] = did
				# Later stages without their own override keep the original move, not this form's derived one.
				for s2 in range(s + 1, max_stage + 1):
					var e2 := _stage_of(stages, s2)
					if e2.is_empty() or e2.has(field2):
						break
					e2[field2] = mid
	# move_style follows the stance, or the older role when the moves do not fit.
	for pair in ordered:
		var s: int = pair[0]
		var form_id: String = pair[1]
		if not stance_of.has(form_id):
			continue
		var st := _stage_of(stages, s)
		var ms := String((stance_of[form_id] as Dictionary).get("move_style", ""))
		var legacy := String(st.get("role", cr.get("role", "ranged")))
		if not ["ranged", "melee", "tank", "support"].has(ms):
			issues.append("identity %s/%s: stance has bad move_style '%s'" % [fid, form_id, ms])
			ms = legacy
		elif (ms == "ranged" or ms == "support") and not _has_damaging_ranged(eff[s], moves):
			var msg := "identity %s/%s: stance %s needs a damaging projectile; move_style falls back to %s" % [fid, form_id, String(st.get("stance", "")), legacy]
			if bool(_dict((forms_src[form_id] as Dictionary).get("audit")).get("implemented", false)):
				issues.append(msg)
			else:
				notes.append(msg)
			ms = legacy
		st["move_style"] = ms
	if not changed:
		return
	var new_base: Array = eff[1]
	cr["moves"] = new_base.duplicate()
	for s in range(1, max_stage + 1):
		var e3 := _stage_of(stages, s)
		if e3.is_empty():
			continue
		var full := {}
		var row4: Array = eff[s]
		for i in new_base.size():
			full[String(new_base[i])] = String(row4[i])
		e3["move_overrides"] = full


# Registers the pseudo-moves identity:<family>:<rule> for all rules of an evolution line.
static func _register_identity_moves(fid: String, identities: Dictionary, fam_type: String, moves: Dictionary, issues: Array[String]) -> void:
	for key in identities:
		var rules: Variant = _dict(identities[key]).get("rules", [])
		if not rules is Array:
			issues.append("identity %s/%s: rules is not an Array" % [fid, String(key)])
			continue
		for r in rules:
			if not r is Dictionary or String((r as Dictionary).get("id", "")) == "":
				issues.append("identity %s/%s: rule without id" % [fid, String(key)])
				continue
			var rule: Dictionary = r
			var pid := identity_move_id(fid, String(rule["id"]))
			if moves.has(pid):
				# Forms of one line may reuse a rule id. They share one pseudo-move, which only serves display and statistics;
				# each effect resolves with its own power and type.
				continue
			var power := 0.0
			var mtype := fam_type
			for eff_v in (rule.get("effects", []) if rule.get("effects", []) is Array else []):
				var ef: Dictionary = _dict(eff_v)
				var dk := String(ef.get("do", ""))
				if not DAMAGE_EFFECTS.has(dk):
					continue
				var p := float(ef.get("per_stack_power", 0.0)) if dk == "counter_consume" else float(ef.get("power", 0.0))
				if p <= 0.0:
					continue
				power = p
				mtype = String(ef.get("type", fam_type))
				break
			moves[pid] = {"kind": "identity", "type": mtype, "power": power, "display_name": String(rule["id"]).to_upper(),
				"family": fid, "identity_key": String(key), "rule_id": String(rule["id"]), "range": 0.0, "windup": 0.0, "cooldown": 0.0,
				"vfx_profile": String(rule.get("vfx", "")), "vfx": "", "sfx": String(rule.get("sfx", ""))}


static func identity_move_id(family_id: String, rule_id: String) -> String:
	return "%s%s:%s" % [IDENTITY_MOVE_PREFIX, family_id, rule_id]


static func _has_damaging_ranged(row: Array, moves: Dictionary) -> bool:
	for mid in row:
		var mv: Dictionary = _dict(moves.get(String(mid)))
		if String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0:
			return true
	return false


static func _clamp_noted(v: float, r: Vector2, where: String, issues: Array[String]) -> float:
	if v < r.x or v > r.y or is_nan(v):
		issues.append("%s %.3f outside [%.2f, %.2f]; clamped" % [where, v, r.x, r.y])
		return clampf(v if not is_nan(v) else 1.0, r.x, r.y)
	return v


static func _dict(v: Variant) -> Dictionary:
	return v as Dictionary if v is Dictionary else {}


static func _stage_of(stages: Array, stage: int) -> Dictionary:
	for e in stages:
		if e is Dictionary and int((e as Dictionary).get("stage", 0)) == stage:
			return e
	return {}


# "1" / "stage_1" / "stage1" / "stage_n" -> stage number, or 0 if it cannot be parsed.
static func _parse_stage_key(key: String) -> int:
	var digits := ""
	for ch in key:
		if ch >= "0" and ch <= "9":
			digits += ch
	return int(digits) if digits != "" else 0


# Fingerprint of the merged data: SHA-256 over key-sorted content, first 16 hex digits. Unlike `version`, it changes with
# any move, evolution or number, including a fallback caused by a missing file. Client and server compare it
# (config_hash in the start message) to detect different battle content. Cached, so data must not change after
# construction.
func fingerprint() -> String:
	if _fingerprint == "":
		_fingerprint = JSON.stringify(data, "", true).sha256_text().substr(0, 16)
	return _fingerprint


static func from_dict(d: Dictionary) -> RefCounted:
	var cfg := new()
	cfg.data = d.duplicate(true)
	return cfg


# Solo adventure adds a regular slot to the curated routes.
func for_adventure(include_training_kits: bool = false) -> RefCounted:
	var doc := _dict(JSON.parse_string(FileAccess.get_file_as_string(ADVENTURE_MOVES_PATH)))
	if doc.is_empty():
		push_error("battle_config: missing adventure moves")
		return self
	if include_training_kits:
		for pack in RosterCatalog.packs():
			var training := _dict(pack.get("training_kits"))
			for section_id in training:
				_dict(doc.get(section_id)).merge(_dict(training[section_id]), true)
	var cfg := from_dict(data)
	cfg.merge_issues.assign(merge_issues)
	cfg.identity_notes.assign(identity_notes)
	var moves: Dictionary = cfg.section("moves")
	var ultimates := _dict(JSON.parse_string(FileAccess.get_file_as_string(ADVENTURE_ULTIMATES_PATH)))
	var signatures := _dict(ultimates.get("signatures"))
	var sweeps := _dict(ultimates.get("sweeps"))
	var form_signatures := _dict(ultimates.get("form_signatures"))
	var regular_overrides := _dict(doc.get("regular_overrides"))
	var replacements := _dict(doc.get("replacements"))
	var final_form_balance := _dict(doc.get("final_form_balance"))
	for id in sweeps:
		for move_id in moves:
			if String(move_id).get_slice("@", 0) == id and moves[move_id].get("kind") == "signature":
				moves[move_id].merge(sweeps[id], true)
				moves[move_id]["beam_guardable"] = true
	cfg.data["adventure_ultimates"] = ultimates
	cfg.data["adventure_followups"] = _dict(doc.get("followups"))
	var move_defs := _dict(doc.get("moves"))
	move_defs.merge(_dict(ultimates.get("moves")))
	var patterns: Dictionary = cfg.section("attack_patterns")
	cfg.data["attack_patterns"] = patterns
	for id in move_defs:
		var move := normalize_canon_move(id, move_defs[id], cfg.merge_issues)
		if not move.is_empty():
			move.erase("pattern")
			moves[id] = move
	for family in _dict(doc.get("routes")):
		var creature: Dictionary = cfg.creature(family)
		if creature.is_empty():
			continue
		var route: Dictionary = doc["routes"][family]
		var base_id := String(route["move"])
		var normal_moves: Array = creature.get("moves", [])
		if not moves.has(base_id) or normal_moves.has(base_id):
			continue
		if family == "ditto":
			normal_moves.push_front(base_id)
		else:
			normal_moves.append(base_id)
		creature["moves"] = normal_moves
		var variants := _dict(route.get("forms"))
		var final_stage := BattleUnit.max_stage_of(creature)
		for stage in range(1, final_stage + 1):
			var entry := BattleUnit.stage_entry(creature, stage)
			var form := String(entry.get("form_id", family))
			if stage == final_stage and final_form_balance.has(form):
				var tuning := _dict(final_form_balance[form])
				for stat in ["attack_mult", "hp_mult"]:
					if tuning.has(stat):
						entry[stat] = float(entry.get(stat, 1.0)) * float(tuning[stat])
			if signatures.has(form) and moves.has(signatures[form]):
				entry["signature"] = signatures[form]
			if form_signatures.has(form):
				var source := String(entry.get("signature", creature.get("signature", "")))
				var signature := _dict(moves.get(source)).duplicate(true)
				if not signature.is_empty():
					var variant_id := "%s@%s" % [source.get_slice("@", 0), form]
					signature.merge(form_signatures[form], true)
					if signature.has("beam_style"):
						signature["beam_guardable"] = true
					moves[variant_id] = signature
					entry["signature"] = variant_id
			var form_moves := _dict(replacements.get(form))
			if not form_moves.is_empty():
				var form_overrides := _dict(entry.get("move_overrides"))
				var replacement_patterns := _dict(patterns.get(form))
				for original in normal_moves:
					var effective := String(form_overrides.get(original, original))
					if not form_moves.has(effective):
						continue
					var replacement := String(form_moves[effective])
					form_overrides[original] = replacement
					var profile := _dict(move_defs[replacement].get("pattern"))
					if not profile.is_empty():
						replacement_patterns[replacement] = profile
				entry["move_overrides"] = form_overrides
				patterns[form] = replacement_patterns
			var id := String(variants.get(form, base_id))
			if not moves.has(id):
				id = base_id
			# Stage overrides accumulate, so a stage can also restore the route's move.
			var overrides := _dict(entry.get("move_overrides"))
			if id != base_id or stage > 1:
				overrides[base_id] = id
				entry["move_overrides"] = overrides
			var pattern := _dict(move_defs[id].get("pattern"))
			if not pattern.is_empty():
				var form_patterns := _dict(patterns.get(form))
				form_patterns[id] = pattern
				patterns[form] = form_patterns
	for form in regular_overrides:
		var form_patterns := _dict(patterns.get(form))
		for mid in regular_overrides[form]:
			if not moves.has(mid):
				continue
			var adjustment := _dict(regular_overrides[form][mid]).duplicate()
			var pattern := _dict(adjustment.get("pattern"))
			adjustment.erase("pattern")
			moves[mid].merge(adjustment, true)
			if not pattern.is_empty():
				form_patterns[mid] = pattern
		patterns[form] = form_patterns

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


func attack_pattern(form_id: String, move_id: String) -> Dictionary:
	return _dict(_entry("attack_patterns", form_id).get(move_id, {}))


func move_cooldown_seconds(move_def: Dictionary, speed: float) -> float:
	return float(move_def.get("cooldown", 0.0)) * _speed_timing_scale(section("combat"), speed, "move_cooldown_adjustment")


static func signature_charge_seconds(card_def: Dictionary, combat: Dictionary, stage: int, speed: float, move: Dictionary = {}) -> float:
	var seconds := float(card_def.get("charge_seconds", 0.0))
	var stages: Variant = card_def.get("stage_cooldowns", [])
	if stages is Array and not stages.is_empty():
		seconds = float(stages[clampi(stage - 1, 0, stages.size() - 1)])
	return seconds * _speed_timing_scale(combat, speed, "signature_charge_adjustment") * maxf(0.1, float(move.get("charge_time_multiplier", 1.0)))


# Use the form's movement stat so a temporary slow, haste, or root does not
# change a cooldown curve while a player is reading it.
static func _speed_timing_scale(combat: Dictionary, speed: float, adjustment: String) -> float:
	var tuning: Dictionary = _dict(combat.get("speed_timing"))
	if speed <= 0.0:
		return 1.0
	var reference := float(tuning.get("reference_speed", 85.0))
	var span := maxf(1.0, float(tuning.get("speed_span", 55.0)))
	var relative := clampf((speed - reference) / span, -1.0, 1.0)
	return 1.0 - relative * clampf(float(tuning.get(adjustment, 0.0)), 0.0, 0.5)


func terrain(id: String) -> Dictionary:
	return _entry("terrains", id)


# Legacy accessor for the removed `commands` section; always returns an empty dictionary.
func command(id: String) -> Dictionary:
	return _entry("commands", id)


# Card definition from the `cards` section.
func card(id: String) -> Dictionary:
	return _entry("cards", id)


# Status definition from the `statuses` section.
func status_def(id: String) -> Dictionary:
	return _entry("statuses", id)


func partner_profile(form_id: String) -> Dictionary:
	var support: Dictionary = section("partner_support")
	var profile_id := String(_dict(support.get("forms")).get(form_id, ""))
	var profile := _dict(_dict(support.get("profiles")).get(profile_id))
	if profile.is_empty():
		return {}
	var out := profile.duplicate(true)
	out["id"] = profile_id
	return out


# Movement profile (ranged / melee / tank / support) from the `move_styles` section.
func move_style(id: String) -> Dictionary:
	return _entry("move_styles", id)


# Older alias of move_style(); prefer that in new code.
func role(id: String) -> Dictionary:
	return move_style(id)


# The `identity` section written by apply_identity.
func identity_section() -> Dictionary:
	return section("identity")


func identity_limit(key: String, default_value: float) -> float:
	return float(_dict(section("identity").get("limits")).get(key, default_value))


# identities[key] of an evolution line, or an empty dictionary.
func identity_def(family_id: String, key: String) -> Dictionary:
	if key == "":
		return {}
	var fam: Dictionary = _dict(_dict(section("identity").get("families")).get(family_id))
	return _dict(_dict(fam.get("identities")).get(key))


# Base id of a move: base_id for a derived move (<id>@<form>), otherwise the id itself.
func base_move_id(id: String) -> String:
	var mv := move(id)
	if mv.has("base_id"):
		return String(mv["base_id"])
	var at := id.find("@")
	return id.substr(0, at) if at > 0 else id


# Card kind; defaults to the definition id (swap / shield / partner / evolve / signature).
func card_kind(id: String) -> String:
	return String(card(id).get("kind", id))


# Combine both types before softening resistance and applying the floor.
func type_multiplier(atk_type: String, def_type: String, secondary_type: String = "") -> float:
	var row := _entry("type_chart", atk_type)
	var mult := float(row.get(def_type, 1.0))
	if secondary_type != "" and secondary_type != def_type:
		mult *= float(row.get(secondary_type, 1.0))
	if mult >= 1.0:
		return mult
	var resistance := clampf(get_float("damage", "type_resistance_scale", 0.62), 0.0, 1.0)
	var floor_mult := clampf(get_float("damage", "type_min_multiplier", 0.5), 0.01, 1.0)
	return maxf(floor_mult, lerpf(1.0, mult, resistance))


# Combines both defending types first, then shrinks the part of the bonus above neutral.
func type_damage_multiplier(atk_type: String, def_type: String, secondary_type: String = "") -> float:
	var matchup := type_multiplier(atk_type, def_type, secondary_type)
	if matchup <= 1.0:
		return matchup
	return lerpf(1.0, matchup, clampf(get_float("damage", "type_advantage_scale", 1.0), 0.0, 1.0))


# Terrain damage multiplier for a move type, default 1.0.
func terrain_type_multiplier(terrain_id: String, move_type: String) -> float:
	var t := terrain(terrain_id)
	var mults: Variant = t.get("type_multiplier", {})
	if mults is Dictionary:
		return float((mults as Dictionary).get(move_type, 1.0))
	return 1.0


# Typed read of one number in a section.
func get_float(section_name: String, key: String, default_value: float = 0.0) -> float:
	return float(section(section_name).get(key, default_value))


func get_int(section_name: String, key: String, default_value: int = 0) -> int:
	return int(section(section_name).get(key, default_value))
