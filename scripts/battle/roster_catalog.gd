extends RefCounted

## Authored evolution lines are added in dex order. Both battle and collection
## read the same catalog, while the original Gen 1 source stays reproducible.
const BASE := "res://data/roster_001_151.json"
const CommunityPacks := preload("res://scripts/content/community_packs.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

static func read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("roster catalog: invalid %s" % path)
		return {}
	return parsed

static func packs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path in read_json(CommunityPacks.index_path).get("packs", []):
		out.append(read_json(str(path)))
	return out

static func load_default() -> Dictionary:
	var roster := read_json(BASE)
	roster["evolution_starters"] = {}
	roster["evolution_routes"] = {}
	var seen := {}
	var dex_seen := {}
	for f in roster.get("forms", []):
		seen[str(f.id)] = true
		dex_seen[int(f.dex)] = true
	for pack in packs():
		for f in pack.get("forms", []):
			if seen.has(str(f.id)) or dex_seen.has(int(f.dex)):
				push_error("roster catalog: duplicate form %s" % str(f.id))
				continue
			seen[str(f.id)] = true
			dex_seen[int(f.dex)] = true
			roster["forms"].append(f)
		for section in ["creatures", "moves"]:
			for key in pack.get(section, {}):
				if roster[section].has(key):
					push_error("roster catalog: duplicate %s %s" % [section, key])
					continue
				roster[section][key] = pack[section][key]
		for family in pack.get("evolution_additions", {}):
			_append_evolution(roster, str(family), pack["evolution_additions"][family])
		for family in pack.get("evolution_starters", {}):
			_register_evolution_starter(roster, str(family), pack["evolution_starters"][family])
		for route in pack.get("evolution_routes", {}):
			_register_evolution_route(roster, str(route), pack["evolution_routes"][route])
	roster["forms"].sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.dex) < int(b.dex))
	return roster


# A route is a separate team slot and unlock, with a shared opening and its own final form.
# Keep the canonical Pokédex rows unique. Expand shared rows only for family/stage consumers.
static func battle_forms(roster: Dictionary) -> Array:
	var raw: Variant = roster.get("forms", [])
	if not raw is Array:
		return []
	var forms: Array = raw
	var out := forms.duplicate()
	for route in roster.get("evolution_routes", {}):
		var spec: Dictionary = roster["evolution_routes"][route]
		for form in forms:
			if str(form.family_id) == str(spec.source) and int(form.stage) < int(spec.stage):
				var shared: Dictionary = form.duplicate()
				shared["family_id"] = route
				shared["max_stage"] = spec.stage
				out.append(shared)
	return out


static func _register_evolution_route(roster: Dictionary, route: String, source_spec: Variant) -> void:
	var legacy_terminal := source_spec is Dictionary and bool(source_spec.get("legacy_terminal", false))
	var source := str(source_spec.get("source", "")) if source_spec is Dictionary else str(source_spec)
	var terminal: Array = roster["forms"].filter(func(f: Dictionary) -> bool: return str(f.family_id) == route)
	var stored_stage := int(terminal[0].stage) if terminal.size() == 1 else 0
	var stage := 2 if legacy_terminal and stored_stage == 1 else stored_stage
	var prefix: Array = roster["forms"].filter(func(f: Dictionary) -> bool:
		return str(f.family_id) == source and int(f.stage) < stage)
	var creature: Dictionary = roster["creatures"].get(route, {})
	var stages: Array = creature.get("evolution", {}).get("stages", [])
	if route == source or stage < 2 or prefix.size() != stage - 1 or stages.size() != 1 or terminal.size() != 1 \
			or int(stages[0].get("stage", 0)) != stored_stage or int(terminal[0].max_stage) != stored_stage \
			or (legacy_terminal and stored_stage != 1) \
			or roster["evolution_routes"].has(route):
		push_error("roster catalog: invalid evolution route %s from %s" % [route, source])
		return
	roster["evolution_routes"][route] = {"source": source, "stage": stage}
	if legacy_terminal:
		terminal[0]["stage"] = stage
		terminal[0]["max_stage"] = stage
		roster["evolution_routes"][route]["legacy_terminal"] = true

static func _append_evolution(roster: Dictionary, family: String, stage: Dictionary) -> void:
	var creature: Dictionary = roster["creatures"].get(family, {})
	var evolution: Dictionary = creature.get("evolution", {})
	var next_stage := int(evolution.get("max_stage", 0)) + 1
	var form_id := str(stage.get("form_id", ""))
	var family_forms: Array = roster["forms"].filter(func(form: Dictionary) -> bool: return str(form.family_id) == family)
	var matching: Array = family_forms.filter(func(form: Dictionary) -> bool: return str(form.id) == form_id and int(form.stage) == next_stage)
	if evolution.is_empty() or int(stage.get("stage", 0)) != next_stage or matching.size() != 1:
		push_error("roster catalog: invalid next evolution %s for %s" % [form_id, family])
		return
	evolution["stages"].append(stage)
	evolution["max_stage"] = next_stage
	for form in family_forms:
		form["max_stage"] = next_stage


static func _register_evolution_starter(roster: Dictionary, family: String, starter: Dictionary) -> void:
	var form_id := str(starter.get("form_id", ""))
	var family_forms: Array = roster["forms"].filter(func(form: Dictionary) -> bool: return str(form.family_id) == family)
	var added: Array = family_forms.filter(func(form: Dictionary) -> bool: return str(form.id) == form_id)
	if family_forms.size() < 2 or added.size() != 1 or int(starter.get("stage", 0)) != 1 or roster["evolution_starters"].has(family):
		push_error("roster catalog: invalid starting evolution %s for %s" % [form_id, family])
		return
	roster["evolution_starters"][family] = starter
	for form in family_forms:
		if str(form.id) != form_id:
			form["stage"] = int(form.stage) + 1
		form["max_stage"] = family_forms.size()
	if roster["creatures"].has(family):
		prepend_evolution_stage(roster["creatures"][family], family, starter)


## Older forms keep their original size and explicit sprites even though their stage numbers move.
static func prepend_evolution_stage(creature: Dictionary, family: String, starter: Dictionary, scale_defaults: Dictionary = {}) -> void:
	var evolution: Dictionary = creature["evolution"]
	var old_max := int(evolution["max_stage"])
	var base_scale := float(creature.get("visual_scale", 1.0))
	for form in evolution["stages"]:
		var old_stage := int(form["stage"])
		if not form.has("visual_scale"):
			form["visual_scale"] = base_scale * BattleUnit.default_scale(scale_defaults, old_max, old_stage)
		form["stage"] = old_stage + 1
		form["name_key"] = "pokemon.%s.stage%d" % [family, old_stage + 1]
	evolution["stages"].push_front(starter.duplicate(true))
	evolution["max_stage"] = old_max + 1

static func extend_pools(base: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	var auto_unlocks: Array = out.get("automatic_unlocks", [])
	out["automatic_unlocks"] = auto_unlocks
	for pack in packs():
		for family in pack.get("default_unlocks", []):
			if not auto_unlocks.has(family):
				auto_unlocks.append(family)
			if not out["starter_families"].has(family):
				out["starter_families"].append(family)
		for tier in pack.get("egg_tiers", {}):
			if not out["tiers"].has(tier):
				push_warning("Unknown egg tier '%s' in a creature pack" % tier)
				continue
			for family in pack["egg_tiers"][tier]:
				if not out["tiers"][tier]["families"].has(family):
					out["tiers"][tier]["families"].append(family)
		out["content_version"] = str(pack.get("content_version", out["content_version"]))
	return out

static func extend_section(base: Dictionary, section: String) -> Dictionary:
	var out := base.duplicate(true)
	for pack in packs():
		out.merge(pack.get(section, {}), true)
	return out

static func extend_encounters(base: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	if not out.get("procedural") is Dictionary:
		return out
	for pack in packs():
		for family in pack.get("default_unlocks", []):
			if out.has("starter_families") and not out["starter_families"].has(family):
				out["starter_families"].append(family)
		for tier in pack.get("pve_pools", {}):
			for family in pack["pve_pools"][tier]:
				if not out["procedural"]["pools"][tier].has(family):
					out["procedural"]["pools"][tier].append(family)
		out["content_version"] = str(pack.get("content_version", out.get("content_version", "")))
	# A new encounter should visibly include the expanded roster even when the
	# NPC starts evolved. Mixed Kanto/Johto routes remain eligible in other slots.
	var expanded := {}
	for form in battle_forms(load_default()):
		var family := str(form.get("family_id", ""))
		if not expanded.has(family):
			expanded[family] = true
		expanded[family] = bool(expanded[family]) and int(form.get("dex", 0)) > 151
	var expansion_families: Array = []
	for tier in out["procedural"]["pools"]:
		for family in out["procedural"]["pools"][tier]:
			if bool(expanded.get(str(family), false)) and not expansion_families.has(family):
				expansion_families.append(family)
	out["procedural"]["expansion_families"] = expansion_families
	return out
