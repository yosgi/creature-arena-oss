extends SceneTree

# Validates data/identity (docs/v7_unite_contract.md, section 8). Structural checks (role, sources,
# stance, limits, references, merge issues) cover every form. With STRICT every expected form must
# also have audit.implemented; without it unfinished forms are only counted.
#   godot --headless --path . -s res://tests/creatures/test_identity_data.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")

const STRICT := true
const EXPECTED_FAMILIES := 44
# The first 100 forms plus Electrode, the second form of a family that starts among them
const EXPECTED_FORMS := 101
const BATCHES: Array[String] = ["a", "b", "c", "d"]
# The agreed role of each family; changing a role is a design decision, not a content fix.
const ROLE_TABLE := {
	"bulbasaur": "attacker", "charmander": "all_rounder", "squirtle": "defender", "caterpie": "supporter", "weedle": "speedster",
	"pidgey": "speedster", "rattata": "speedster", "spearow": "speedster", "ekans": "all_rounder", "pikachu": "attacker",
	"sandshrew": "defender", "nidoran-f": "defender", "nidoran-m": "all_rounder", "clefairy": "supporter", "vulpix": "attacker",
	"jigglypuff": "supporter", "zubat": "speedster", "oddish": "supporter", "paras": "supporter", "venonat": "supporter",
	"diglett": "speedster", "meowth": "speedster", "psyduck": "supporter", "mankey": "all_rounder", "growlithe": "all_rounder",
	"poliwag": "all_rounder", "abra": "attacker", "machop": "all_rounder", "bellsprout": "supporter", "tentacool": "defender",
	"geodude": "defender", "ponyta": "speedster", "slowpoke": "defender", "magnemite": "attacker", "farfetchd": "all_rounder",
	"doduo": "speedster", "seel": "defender", "grimer": "defender", "shellder": "defender", "gastly": "speedster",
	"onix": "defender", "drowzee": "supporter", "krabby": "all_rounder", "voltorb": "speedster",
}
const AI_KEYS: Array[String] = ["aggression", "flank_bias", "strafe_bias", "retreat_hp_ratio", "chase_seconds", "guard_bias", "kite_bias",
	"commit_seconds", "react_min", "react_max", "misread_chance",
	# Engine tactics keys: role_profiles in roles.json has the defaults and a form may override them
	"kite_step_px", "kite_cooldown", "kite_budget", "kite_window", "wait_patience", "disengage_seconds", "threat_margin",
	"retreat_seconds", "trade_margin", "intercept_radius", "escort_px"]
const FORM_FIELDS: Array[String] = ["stage", "role_source", "source_url", "source_note", "stance", "identity_key", "preferred_range",
	"action_interval_multiplier", "move_speed_multiplier", "stat_mult", "ai_profile", "moves", "signature", "partner_skill",
	"move_tuning", "vfx", "sfx", "audit", "weakness_key"]
# A signature whose telegraph deals no damage (base_damage_scale = 0) triggers signature_hit on
# every damaging pulse, so possibly several times per cast. Only the rules below may be combined
# with one, and their cooldown must outlast all pulses. Earthquake's three shocks span 1.8 s.
const ZERO_BASE_SIGNATURE_HIT_ALLOWED := {
	"nidoran-m:quake_follow": 1.8,
	"bulbasaur:frenzy_mark": 1.2, # Three root strikes with a 0.6 s interval.
}
const TEXT_KEYS: Array[String] = ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const STAT_RANGE := Vector2(0.7, 1.4)
const ACTION_RANGE := Vector2(0.6, 1.5)
const SPEED_RANGE := Vector2(0.75, 1.3)

var _passes := 0
var _failures: Array[String] = []
var _cfg
var _canon: Dictionary = {}
var _vfx_global: Dictionary = {}
var _sfx_global: Dictionary = {}
var _texts: Dictionary = {}       # batch -> {en, zh_CN}
var _limits: Dictionary = {}
var _temp_stances: Dictionary = {}


func _initialize() -> void:
	_cfg = BattleConfig.load_default()
	_canon = _read("res://data/moves_canon.json")
	_vfx_global = RosterCatalog.extend_section(_read("res://data/vfx_profiles.json").get("profiles", {}), "vfx_profiles")
	_sfx_global = (_read("res://data/sfx_config.json").get("sounds", {}) as Dictionary)
	for b in BATCHES:
		_texts[b] = _read("res://data/i18n/identity_%s.json" % b)
	var expansion_text := _read("res://data/i18n/identity_johto.json")
	for batch in _texts:
		for locale in ["en", "zh_CN"]:
			_texts[batch][locale].merge(expansion_text.get(locale, {}))
	var roles: Dictionary = IdentityData.roles()
	_limits = roles.get("limits", {})
	_temp_stances = roles.get("temp_stances", {})
	_check(IdentityData.issues().is_empty(), "identity files load without issues: %s" % [IdentityData.issues()])
	_check(_cfg.merge_issues.is_empty(), "battle config merges identity without issues: %s" % [_cfg.merge_issues])
	_test_roles(roles)
	_test_signature_hit_patterns()
	var stats := _test_families()
	print("test_identity_data: %d / %d forms implemented, %d skeleton form(s) (STRICT = %s)" % [stats["implemented"], stats["forms"], stats["skeleton"], str(STRICT)])
	if _failures.is_empty():
		print("PASS test_identity_data: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_data: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passes += 1
	else:
		_failures.append(label)
	return ok


func _read(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


# --- roles.json

func _test_roles(roles: Dictionary) -> void:
	var rp: Dictionary = roles.get("role_profiles", {})
	_check(rp.size() == IdentityData.ROLES.size(), "role_profiles for all five roles")
	var seen := {}
	for r in IdentityData.ROLES:
		_check(rp.has(r), "role_profile %s" % r)
		var p: Dictionary = (rp.get(r, {}) as Dictionary).duplicate()
		_check(String(p.get("tactic", "")) == r, "role_profile %s tactic" % r)
		p.erase("tactic")
		for k in p:
			_check(AI_KEYS.has(String(k)), "role_profile %s key %s known" % [r, k])
		var sig := var_to_str(p)
		_check(not seen.has(sig), "role %s does not reuse another role's parameters" % r)
		seen[sig] = r
	var stances: Dictionary = roles.get("stances", {})
	for s in stances:
		var st: Dictionary = stances[s]
		_check(["ranged", "melee", "tank", "support"].has(String(st.get("move_style", ""))), "stance %s move_style" % s)
		_check(not _cfg.move_style(String(st.get("move_style", ""))).is_empty(), "stance %s move_style profile exists in battle config" % s)
		for k in (st.get("ai_profile", {}) as Dictionary):
			_check(AI_KEYS.has(String(k)), "stance %s ai key %s known" % [s, k])
	for k in IdentityRules.DEFAULT_LIMITS:
		_check(_limits.has(k), "limits.%s present" % k)
	_check(float(_limits.get("min_hit_icd", 0.0)) >= 0.5 and float(_limits.get("untargetable_max", 9.0)) <= 1.2, "core limits (min_hit_icd >= 0.5, untargetable_max <= 1.2)")
	for t in _temp_stances:
		for k in (_temp_stances[t] as Dictionary):
			_check(IdentityRules.TEMP_FLAGS.has(String(k)), "temp_stance %s flag %s known" % [t, k])


# --- signature_hit against signature mechanics

# Every family: a form with a signature_hit rule and a damageless telegraph must be allowed above
# and have a long enough cooldown.
func _test_signature_hit_patterns() -> void:
	var seen := 0
	var allowed_seen := {}
	for fid in IdentityData.family_ids():
		var fam: Dictionary = IdentityData.family(fid)
		var creature: Dictionary = _cfg.creature(fid)
		if creature.is_empty():
			continue
		var forms: Dictionary = fam.get("forms", {})
		for form_id in forms:
			var e: Dictionary = forms[form_id]
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(String(e.get("identity_key", "")), {})
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fid, creature)
			u.apply_stage(creature, int(e.get("stage", 1)))
			var mv: Dictionary = _cfg.move(u.signature_move_id)
			for r in (ident.get("rules", []) as Array):
				if String(((r as Dictionary).get("trigger", {}) as Dictionary).get("on", "")) != "signature_hit":
					continue
				seen += 1
				var key := "%s:%s" % [fid, String(r.get("id", ""))]
				if UltimatePatterns.base_damage_scale(mv) > 0.0:
					continue
				allowed_seen[key] = true
				_check(ZERO_BASE_SIGNATURE_HIT_ALLOWED.has(key), "%s/%s: signature_hit rule %s on a zero-base-damage ultimate (%s, %s) fires once per damaging pulse; add it to the reviewed allowlist" % [fid, form_id, key, u.signature_move_id, mv.get("ultimate_pattern", "")])
				_check(float(r.get("icd", 0.0)) > float(ZERO_BASE_SIGNATURE_HIT_ALLOWED.get(key, INF)), "%s: icd %.1f covers the pulse window (one proc per cast)" % [key, float(r.get("icd", 0.0))])
	_check(seen >= 9, "signature_hit rules found across all families (%d)" % seen)
	for key in ZERO_BASE_SIGNATURE_HIT_ALLOWED:
		_check(allowed_seen.has(key), "allowlisted %s still pairs signature_hit with a zero-base-damage ultimate (stale entry otherwise)" % key)


# --- Families and forms

func _test_families() -> Dictionary:
	var stats := {"forms": 0, "implemented": 0, "skeleton": 0}
	var content = ContentIndex.load_default()
	var original_forms := 0
	# The strict identity contract audits the first 100 authored forms; the
	# additional Gen 1 role/stance baselines have their own roster test.
	var ids := IdentityData.family_ids().slice(0, EXPECTED_FAMILIES)
	_check(ids.size() == EXPECTED_FAMILIES, "%d families listed and loaded (%d)" % [EXPECTED_FAMILIES, ids.size()])
	# Rule signatures: family -> [signature], only for families with rules
	var sigs := {}
	var sig_owner := {}
	for fid in ids:
		var fam: Dictionary = IdentityData.family(fid)
		_check(String(fam.get("family_id", "")) == fid, "%s family_id matches file" % fid)
		_check(String(fam.get("role", "")) == String(ROLE_TABLE.get(fid, "?")), "%s role fixed as %s" % [fid, ROLE_TABLE.get(fid, "?")])
		var batch := String(fam.get("batch", ""))
		_check(BATCHES.has(batch), "%s batch" % fid)
		var creature: Dictionary = _cfg.creature(fid)
		_check(not creature.is_empty(), "%s exists in battle config" % fid)
		var identities: Dictionary = fam.get("identities", {})
		var forms: Dictionary = (fam.get("forms", {}) as Dictionary).duplicate()
		var max_stage := BattleUnit.max_stage_of(creature)
		_check(forms.size() == max_stage, "%s authored v7 forms match stage count (%d / %d)" % [fid, forms.size(), max_stage])
		var order: Array = []
		for form_id in forms:
			order.append([int((forms[form_id] as Dictionary).get("stage", 0)), String(form_id)])
		order.sort()
		var fam_impl := false
		var prev_forms: Array = []
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			prev_forms.append(form_id)
			stats["forms"] = int(stats["forms"]) + 1
			if int(content.form(form_id).get("dex", 0)) <= 151:
				original_forms += 1
			var implemented := bool((e.get("audit", {}) as Dictionary).get("implemented", false))
			if implemented:
				stats["implemented"] = int(stats["implemented"]) + 1
				fam_impl = true
			else:
				stats["skeleton"] = int(stats["skeleton"]) + 1
			_test_form(fid, form_id, e, fam, creature, prev_forms.duplicate(), implemented)
		# Every written rule is checked
		for key in identities:
			_test_identity(fid, String(key), identities[key], fam)
		var mine: Array = []
		for key in identities:
			for r in ((identities[key] as Dictionary).get("rules", []) as Array):
				if r is Dictionary:
					var s := _rule_signature(r)
					mine.append(s)
					if not sig_owner.has(s):
						sig_owner[s] = {}
					(sig_owner[s] as Dictionary)[fid] = true
		if fam_impl or STRICT:
			sigs[fid] = mine
	for fid in sigs:
		var unique := false
		for s in sigs[fid]:
			if (sig_owner[s] as Dictionary).size() == 1:
				unique = true
		_check(unique, "%s has at least one rule signature (trigger + require keys + effects) no other family uses" % fid)
	_check(original_forms == EXPECTED_FORMS, "%d original forms (%d)" % [EXPECTED_FORMS, original_forms])
	if STRICT:
		_check(int(stats["skeleton"]) == 0, "STRICT: every form implemented (%d skeleton left)" % int(stats["skeleton"]))
	return stats


func _test_form(fid: String, form_id: String, e: Dictionary, fam: Dictionary, creature: Dictionary, prev_forms: Array, implemented: bool) -> void:
	var where := "%s/%s" % [fid, form_id]
	for k in e:
		_check(FORM_FIELDS.has(String(k)), "%s field %s known" % [where, k])
	var src := String(e.get("role_source", ""))
	_check(IdentityData.ROLE_SOURCES.has(src), "%s role_source" % where)
	if src == "unite" or src == "unite_extended":
		_check(String(e.get("source_url", "")).begins_with("https://"), "%s source_url for %s" % [where, src])
	_check(IdentityData.stance(String(e.get("stance", ""))).size() > 0, "%s stance exists" % where)
	var audit: Dictionary = e.get("audit", {})
	for k in ["design", "implemented", "auto_verified", "phone_verified"]:
		_check(audit.has(k), "%s audit.%s" % [where, k])
	_check(typeof(audit.get("phone_verified")) == TYPE_BOOL, "%s phone_verified is a bool (manual only)" % where)
	# Numeric limits
	for k in (e.get("stat_mult", {}) as Dictionary):
		var v := float(e["stat_mult"][k])
		_check(["hp", "attack", "defense", "speed"].has(String(k)) and v >= STAT_RANGE.x and v <= STAT_RANGE.y, "%s stat_mult.%s in range" % [where, k])
	if e.has("action_interval_multiplier"):
		_check(float(e["action_interval_multiplier"]) >= ACTION_RANGE.x and float(e["action_interval_multiplier"]) <= ACTION_RANGE.y, "%s action_interval_multiplier in range" % where)
	if e.has("move_speed_multiplier"):
		_check(float(e["move_speed_multiplier"]) >= SPEED_RANGE.x and float(e["move_speed_multiplier"]) <= SPEED_RANGE.y, "%s move_speed_multiplier in range" % where)
	for k in (e.get("ai_profile", {}) as Dictionary):
		_check(AI_KEYS.has(String(k)), "%s ai_profile key %s known" % [where, k])
	# Moves exist and are learnable by this form or an earlier stage
	var picks: Array = []
	if e.get("moves") is Array:
		_check((e["moves"] as Array).size() == 2, "%s overrides exactly two basic moves" % where)
		picks.append_array(e["moves"])
	for f in ["signature", "partner_skill"]:
		if e.has(f):
			picks.append(String(e[f]))
	for mid in (e.get("move_tuning", {}) as Dictionary):
		picks.append(String(mid))
		var tune: Dictionary = e["move_tuning"][mid]
		_check(String(tune.get("notes", "")) != "", "%s move_tuning %s has notes" % [where, mid])
		for k in tune:
			_check(k == "notes" or BattleConfig.TUNABLE_FIELDS.has(String(k)), "%s move_tuning %s field %s tunable" % [where, mid, k])
	for mid in picks:
		_check(not _cfg.move(String(mid)).is_empty(), "%s move %s exists" % [where, mid])
		if String(mid).begins_with("canon_"):
			var learners: Dictionary = ((_canon.get("moves", {}) as Dictionary).get(String(mid), {}) as Dictionary).get("learners", {})
			var ok := false
			for pf in prev_forms:
				ok = ok or learners.has(String(pf))
			_check(ok, "%s can learn %s (or via pre-evolution)" % [where, mid])
	if e.has("signature"):
		_check(String(_cfg.move(String(e["signature"])).get("kind", "")) == "signature", "%s signature is a signature move" % where)
	# vfx and sfx references
	var vfx := String(e.get("vfx", ""))
	if vfx != "":
		_check((fam.get("vfx_profiles", {}) as Dictionary).has(vfx) or _vfx_global.has(vfx), "%s vfx %s exists" % [where, vfx])
	var sfx := String(e.get("sfx", ""))
	if sfx != "":
		_check(_sound_exists(fam, sfx), "%s sfx %s exists (file present)" % [where, sfx])
	var key := String(e.get("identity_key", ""))
	if key != "":
		_check((fam.get("identities", {}) as Dictionary).has(key), "%s identity_key %s defined" % [where, key])
	if not implemented and not STRICT:
		return
	# --- Implemented forms must not be placeholders
	var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
	_check(key != "", "%s has identity_key" % where)
	_check(not (ident.get("rules", []) as Array).is_empty(), "%s identity has at least one rule" % where)
	_check(bool(audit.get("design", false)), "%s audit.design" % where)
	var av := String(audit.get("auto_verified", ""))
	_check(av != "" and FileAccess.file_exists("res://" + av), "%s auto_verified points to an existing test (%s)" % [where, av])
	_check(vfx != "" and sfx != "", "%s has vfx and sfx" % where)
	# The two-small-moves rule on the merged move set
	var u := BattleUnit.new()
	u.setup("v", "player", 0, fid, creature)
	u.apply_stage(creature, int(e.get("stage", 1)))
	var kinds: Array = []
	var damaging := false
	for mid in u.move_ids:
		var mv: Dictionary = _cfg.move(mid)
		kinds.append(String(mv.get("kind", "")))
		damaging = damaging or float(mv.get("power", 0.0)) > 0.0
	_check(u.move_ids.size() == 2 and damaging, "%s has a damaging basic move" % where)
	_check(not (kinds.count("melee") == 2 or kinds.count("projectile") == 2), "%s basic moves are not both melee / both projectile (%s)" % [where, kinds])
	_check(u.form_id == form_id and u.identity_key == key and u.role == String(fam.get("role", "")), "%s merged into the battle unit" % where)
	# Texts
	var tb: Dictionary = _texts.get(String(fam.get("batch", "")), {})
	var en: Dictionary = tb.get("en", {})
	var zh: Dictionary = tb.get("zh_CN", {})
	var need: Array = []
	for k in TEXT_KEYS:
		need.append("identity.%s.%s" % [form_id, k])
	if int(e.get("stage", 1)) > 1:
		need.append("identity.%s.evolve" % form_id)
	need.append("identity.%s.%s.name" % [fid, key])
	for k in need:
		_check(en.has(k) and zh.has(k) and String(en[k]).strip_edges() != "" and String(zh[k]).strip_edges() != "", "%s text %s (en + zh_CN)" % [where, k])


func _sound_exists(fam: Dictionary, sfx: String) -> bool:
	var snd: Variant = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, _sfx_global.get(sfx, null))
	return snd is Dictionary and FileAccess.file_exists(String((snd as Dictionary).get("path", "")))


func _rule_signature(r: Dictionary) -> String:
	var trig: Dictionary = r.get("trigger", {}) if r.get("trigger", {}) is Dictionary else {}
	var req: Array = (trig.get("require", {}) as Dictionary).keys() if trig.get("require", {}) is Dictionary else []
	req.sort()
	var dos: Array = []
	for ef in (r.get("effects", []) if r.get("effects", []) is Array else []):
		if ef is Dictionary:
			dos.append(String((ef as Dictionary).get("do", "")))
	dos.sort()
	return "%s|%s|%s" % [String(trig.get("on", "")), ",".join(req), ",".join(dos)]


func _test_identity(fid: String, key: String, ident: Variant, fam: Dictionary) -> void:
	var where := "%s:%s" % [fid, key]
	if not _check(ident is Dictionary, "%s identity is a Dictionary" % where):
		return
	var d: Dictionary = ident
	var counters: Dictionary = d.get("counters", {}) if d.get("counters", {}) is Dictionary else {}
	for cid in counters:
		var c: Dictionary = counters[cid]
		_check(int(c.get("max", 0)) >= 1, "%s counter %s max >= 1" % [where, cid])
		for k in c:
			_check(["max", "decay_seconds", "decay_step", "keep_on_evolve", "keep_on_swap"].has(String(k)), "%s counter %s field %s known" % [where, cid, k])
	var rules: Array = d.get("rules", []) if d.get("rules", []) is Array else []
	_check(rules.size() <= int(_limits.get("max_rules_per_identity", 8)), "%s at most max_rules_per_identity rules" % where)
	var rule_ids := {}
	for r_v in rules:
		if not _check(r_v is Dictionary, "%s rule is a Dictionary" % where):
			continue
		var r: Dictionary = r_v
		var rid := String(r.get("id", ""))
		_check(rid != "" and not rule_ids.has(rid), "%s rule id '%s' present and unique" % [where, rid])
		rule_ids[rid] = true
		var rw := "%s/%s" % [where, rid]
		var trig: Dictionary = r.get("trigger", {}) if r.get("trigger", {}) is Dictionary else {}
		var on := String(trig.get("on", ""))
		_check(IdentityRules.TRIGGERS.has(on), "%s trigger '%s' known" % [rw, on])
		if IdentityRules.HIT_TRIGGERS.has(on):
			_check(float(r.get("icd", 0.0)) >= float(_limits.get("min_hit_icd", 0.5)) - 0.0001, "%s %s rule icd >= min_hit_icd" % [rw, on])
		if on == "periodic":
			_check(float(trig.get("interval", 0.0)) >= float(_limits.get("periodic_interval_min", 0.5)), "%s periodic interval >= minimum" % rw)
		if on == "moved":
			_check(float(trig.get("distance", 0.0)) >= float(_limits.get("moved_distance_min", 60)), "%s moved distance >= minimum" % rw)
		if r.has("chance"):
			_check(float(r["chance"]) > 0.0 and float(r["chance"]) <= 1.0, "%s chance in (0, 1]" % rw)
		_check(["self", "target"].has(String(r.get("icd_scope", "self"))), "%s icd_scope" % rw)
		var mf: Variant = trig.get("moves", null)
		if mf != null:
			for m in (mf if mf is Array else [mf]):
				var ms := String(m)
				_check(IdentityRules.MOVE_FILTERS.has(ms) or not _cfg.move(ms).is_empty(), "%s moves filter '%s' known" % [rw, ms])
		for st in (trig.get("statuses", []) if trig.get("statuses", []) is Array else []):
			_check(not _cfg.status_def(String(st)).is_empty(), "%s trigger status %s defined" % [rw, st])
		var req: Dictionary = trig.get("require", {}) if trig.get("require", {}) is Dictionary else {}
		for k in req:
			_check(IdentityRules.REQUIRE_KEYS.has(String(k)), "%s require key %s known" % [rw, k])
			match String(k):
				"target_status", "target_status_not", "self_status", "self_status_not":
					_check(not _cfg.status_def(String(req[k])).is_empty(), "%s require %s status defined" % [rw, k])
				"counter", "counter_below":
					_check(counters.has(String((req[k] as Dictionary).get("id", ""))), "%s require %s counter defined" % [rw, k])
				"stance_temp":
					_check(String(req[k]) == "" or _temp_stance_known(String(req[k]), rules), "%s require stance_temp known" % rw)
		var effects: Array = r.get("effects", []) if r.get("effects", []) is Array else []
		_check(not effects.is_empty() and effects.size() <= int(_limits.get("max_effects_per_rule", 6)), "%s has 1..max_effects_per_rule effects" % rw)
		for ef_v in effects:
			if not _check(ef_v is Dictionary, "%s effect is a Dictionary" % rw):
				continue
			_test_effect(rw, ef_v, counters, on, fam)
		for k in ["vfx", "sfx"]:
			if r.has(k) and String(r[k]) != "":
				if k == "vfx":
					_check((fam.get("vfx_profiles", {}) as Dictionary).has(String(r[k])) or _vfx_global.has(String(r[k])), "%s vfx %s exists" % [rw, r[k]])
				else:
					_check(_sound_exists(fam, String(r[k])), "%s sfx %s exists" % [rw, r[k]])


func _temp_stance_known(id: String, rules: Array) -> bool:
	if _temp_stances.has(id):
		return true
	for r in rules:
		for ef in ((r as Dictionary).get("effects", []) as Array):
			if String((ef as Dictionary).get("do", "")) == "temp_stance" and String((ef as Dictionary).get("id", "")) == id:
				return true
	return false


func _lim(key: String) -> float:
	return float(_limits.get(key, IdentityRules.DEFAULT_LIMITS.get(key, 0.0)))


func _test_effect(rw: String, ef: Dictionary, counters: Dictionary, on: String, fam: Dictionary) -> void:
	var dk := String(ef.get("do", ""))
	var w := "%s %s" % [rw, dk]
	if not _check(IdentityRules.EFFECTS.has(dk), "%s effect known" % w):
		return
	match dk:
		"bonus_damage":
			_check(float(ef.get("power", 0.0)) > 0.0 and float(ef.get("power", 0.0)) <= _lim("bonus_power_max"), "%s power in (0, bonus_power_max]" % w)
		"chain":
			_check(int(ef.get("count", 0)) >= 1 and int(ef.get("count", 0)) <= int(_lim("chain_count_max")), "%s count" % w)
			_check(float(ef.get("radius", 0.0)) <= _lim("chain_radius_max") and float(ef.get("power", 0.0)) <= _lim("bonus_power_max"), "%s radius / power" % w)
		"apply_status", "buff":
			_check(not _cfg.status_def(String(ef.get("status", ""))).is_empty(), "%s status %s defined" % [w, ef.get("status", "")])
		"knockback":
			_check(float(ef.get("distance", 0.0)) > 0.0 and float(ef.get("distance", 0.0)) <= _lim("knockback_max") and float(ef.get("duration", 0.0)) <= _lim("motion_duration_max"), "%s distance / duration" % w)
		"self_dash":
			_check(["toward", "away", "strafe", "behind_target"].has(String(ef.get("dir", "toward"))) and float(ef.get("distance", 0.0)) <= _lim("self_dash_max"), "%s dir / distance" % w)
		"blink":
			_check(["flank", "away", "line_of_fire", "behind_target"].has(String(ef.get("to", ""))) and float(ef.get("distance", 0.0)) <= _lim("blink_max"), "%s to / distance" % w)
		"zone":
			_check(float(ef.get("radius", 0.0)) > 0.0 and float(ef.get("radius", 0.0)) <= _lim("zone_radius_max"), "%s radius" % w)
			_check(float(ef.get("duration", 0.0)) > 0.0 and float(ef.get("duration", 0.0)) <= _lim("zone_duration_max"), "%s duration" % w)
			_check(float(ef.get("interval", 0.5)) >= _lim("zone_interval_min"), "%s interval" % w)
			_check(["target", "self", "trail"].has(String(ef.get("at", "target"))) and ["enemy", "ally"].has(String(ef.get("affects", "enemy"))), "%s at / affects" % w)
			if String(ef.get("status", "")) != "":
				_check(not _cfg.status_def(String(ef["status"])).is_empty(), "%s status defined" % w)
			_check(float(ef.get("power", 0.0)) > 0.0 or float(ef.get("dot_pct", 0.0)) > 0.0 or float(ef.get("heal_pct", 0.0)) > 0.0 or String(ef.get("status", "")) != "", "%s does something" % w)
		"shield":
			_check(float(ef.get("reduction", 0.0)) > 0.0 and float(ef.get("reduction", 0.0)) <= _lim("shield_reduction_max"), "%s reduction" % w)
		"heal":
			_check(float(ef.get("pct", 0.0)) > 0.0 and float(ef.get("pct", 0.0)) <= _lim("heal_pct_max"), "%s pct" % w)
		"counter_add", "counter_set", "counter_consume":
			_check(counters.has(String(ef.get("id", ""))), "%s counter %s defined" % [w, ef.get("id", "")])
		"cooldown":
			var which: Variant = ef.get("moves", "basic")
			for m in (which if which is Array else [which]):
				_check(String(m) == "basic" or (not _cfg.move(String(m)).is_empty() and String(_cfg.move(String(m)).get("kind", "")) != "signature"), "%s never targets signatures" % w)
			_check(float(ef.get("reduce", 0.0)) <= _lim("cooldown_reduce_max"), "%s reduce" % w)
		"temp_stance":
			var tid := String(ef.get("id", ""))
			var inline := false
			for k in IdentityRules.TEMP_FLAGS:
				inline = inline or ef.has(k)
			_check(tid != "" and (_temp_stances.has(tid) or inline), "%s id defined or inline flags" % w)
			_check(float(ef.get("duration", 1.0)) <= _lim("temp_stance_max"), "%s duration" % w)
		"redirect":
			_check(float(ef.get("fraction", 0.0)) > 0.0 and float(ef.get("fraction", 0.0)) <= _lim("redirect_fraction_max") and float(ef.get("duration", 0.0)) <= _lim("redirect_duration_max"), "%s fraction / duration" % w)
		"reflect":
			_check(on == "damaged", "%s only in damaged rules" % w)
			_check(float(ef.get("fraction", 0.0)) > 0.0 and float(ef.get("fraction", 0.0)) <= _lim("reflect_fraction_max"), "%s fraction" % w)
		"grab":
			_check(float(ef.get("duration", 0.0)) > 0.0 and float(ef.get("duration", 0.0)) <= _lim("grab_max"), "%s duration" % w)
