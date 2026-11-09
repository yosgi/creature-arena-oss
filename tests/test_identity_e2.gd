extends SceneTree

# v7 批次 e2 内容测试：袋兽、墨海马、角金鱼、海星星、魔墙人偶、飞天螳螂、迷唇姐、电击兽、鸭嘴火兽 9 条进化线。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（压低血线、拉开 / 贴近距离、等待衰减 / CD、绕侧翼、用弱招骗、躲开状态技），进化带来可感知的玩法变化，
# 种子 1v1 对战中出现定位决策事件与个性 identity_proc；同时检查音效、特效 profile、文案与审计字段。
# test_identity_data 只校验前 44 条进化线，所以本批的结构校验（限幅、引用、规则签名唯一）也在这里做。
#   godot --headless --path . -s res://tests/test_identity_e2.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const FAMILIES := ["kangaskhan", "horsea", "goldeen", "staryu", "mr-mime", "scyther", "jynx", "electabuzz", "magmar"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}
const TRIGGERS := ["hit", "cast", "damaged", "dash_end", "status_applied", "ally_low", "periodic", "moved", "enter", "evolve", "kill", "signature_hit", "enemy_windup"]
const REQUIRE_KEYS := ["target_status", "target_status_not", "target_status_stacks", "self_status", "self_status_not", "counter", "counter_below",
	"target_hp_below", "target_hp_above", "self_hp_below", "self_hp_above", "distance_min", "distance_max", "dash_hit", "target_is_active",
	"ally_present", "alone", "stance_temp", "ally_hp_below", "self_is_partner"]
const EFFECTS := ["bonus_damage", "chain", "apply_status", "knockback", "self_dash", "blink", "zone", "shield", "heal", "counter_add", "counter_set",
	"counter_consume", "buff", "cooldown", "temp_stance", "redirect", "reflect", "grab"]

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("rules_within_contract", _t_rules)
	_run("kangaskhan_parental_bond", _t_kangaskhan)
	_run("horsea_ink_backstroke", _t_horsea)
	_run("seadra_sniper_current", _t_seadra)
	_run("goldeen_horn_lunge", _t_goldeen)
	_run("seaking_waterfall_horn", _t_seaking)
	_run("staryu_star_spin", _t_staryu)
	_run("starmie_prism_core", _t_starmie)
	_run("mr_mime_invisible_wall", _t_mr_mime)
	_run("mr_mime_wall_for_ally", _t_mr_mime_duo)
	_run("scyther_blade_dance", _t_scyther)
	_run("jynx_frost_waltz", _t_jynx)
	_run("electabuzz_static_overload", _t_electabuzz)
	_run("magmar_magma_heat", _t_magmar)
	_run("seeded_1v1_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_e2: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_e2: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _run(name: String, fn: Callable) -> void:
	_current = name
	var before := _failures.size()
	fn.call()
	print(("ok   " if _failures.size() == before else "FAIL ") + name)


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current, label])
	return ok


# ---------------------------------------------------------------- 工具

func _cfg(mutate: Callable = Callable()):
	var cfg = BattleConfig.load_default()
	var d: Dictionary = cfg.data
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = [100000.0, 100000.0, 100000.0]
	(d["barrels"] as Dictionary)["interval"] = 0.0
	(d["tactics"] as Dictionary)["opponent_enabled"] = false
	(d["damage"] as Dictionary)["variance"] = 0.0
	((d["combat"] as Dictionary)["crit"] as Dictionary)["stage_rates"] = [0.0, 0.0, 0.0, 0.0]
	d["moves"]["t_big"] = {"kind": "melee", "type": "normal", "power": 20, "range": 999, "windup": 0.6, "cooldown": 1.0}
	d["moves"]["t_weak"] = {"kind": "melee", "type": "normal", "power": 5, "range": 999, "windup": 0.3, "cooldown": 1.0}
	if mutate.is_valid():
		mutate.call(d)
	return cfg


func _sim(cfg, rng_seed: int = 1, p_match: Dictionary = {}):
	var sim = BattleSim.new(cfg, rng_seed, {}, p_match)
	for i in 600:
		var busy := false
		for u in sim.all_on_field_units():
			if u.state == "entering":
				busy = true
		if not busy:
			break
		sim.step()
	sim.drain_events()
	return sim


func _match(a_roster: Array, b_roster: Array, a_stage: int = 1, b_stage: int = 1) -> Dictionary:
	return {"mode": "1v1", "seats": [{"side": "player", "roster": a_roster, "start_stage": a_stage}, {"side": "opponent", "roster": b_roster, "start_stage": b_stage}]}


func _duo(a1: String, a1_stage: int, a2: String, b1: String, b2: String) -> Dictionary:
	return {"mode": "2v2", "seats": [
		{"side": "a1", "roster": [a1], "start_stage": a1_stage}, {"side": "a2", "roster": [a2]},
		{"side": "b1", "roster": [b1]}, {"side": "b2", "roster": [b2]}]}


func _freeze(sim) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		u.base_speed = 0.0
		u.speed = 0.0
		u.action_cooldown = 1.0e6


# 1v1 脚本场景：我方 family（stage）对 foe，冻结 AI，指定站位；敌方血量放大，便于观察数值。
func _duel(family: String, stage: int, foe: String, me_pos: Vector2, foe_pos: Vector2, foe_tank: bool = true):
	var sim = _sim(_cfg(), 11, _match([family], [foe], stage, 1))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_freeze(sim)
	me.position = me_pos
	en.position = foe_pos
	me.facing = (foe_pos - me_pos).normalized()
	en.facing = (me_pos - foe_pos).normalized()
	me.target_id = en.id
	en.target_id = me.id
	if foe_tank:
		en.max_hp = 100000
		en.hp = 100000
	_mute(sim, me)
	sim.identity.reset_positions(sim)
	return sim


# 只保留被测单位的个性规则：对手 / 队友（其他批次的进化线，内容会变）不触发规则。
func _mute(sim, keep) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		if u != keep:
			u.identity_key = ""


func _steps(sim, secs: float, sink: Array = []) -> void:
	for i in int(round(secs * float(sim.tick_rate))):
		sim.step()
		sink.append_array(sim.drain_events())


func _find(evs: Array, type: String, filter: Dictionary = {}) -> Array:
	var out: Array = []
	for ev in evs:
		if String(ev.get("type", "")) != type:
			continue
		var ok := true
		for k in filter:
			if not ev.has(k) or ev[k] != filter[k]:
				ok = false
				break
		if ok:
			out.append(ev)
	return out


func _sum_damage(evs: Array, filter: Dictionary) -> int:
	var n := 0
	for ev in _find(evs, "damage", filter):
		n += int(ev["amount"])
	return n


func _move(sim, u, base: String) -> String:
	for m in u.move_ids:
		if String(m) == base or sim.config.base_move_id(String(m)) == base:
			return String(m)
	return ""


func _procs(evs: Array, rule: String) -> Array:
	return _find(evs, "identity_proc", {"rule_id": rule})


# 命中后推进 ICD 窗口（0.6 秒）再打下一下。
func _hits(sim, me, en, move_id: String, n: int, sink: Array = []) -> void:
	for i in n:
		sim.apply_hit(me, en, move_id)
		sink.append_array(sim.drain_events())
		_steps(sim, 0.6, sink)


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	_check(cfg.identity_notes.is_empty(), "no skeleton notes: %s" % [cfg.identity_notes])
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_e2.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k) and String(zh_t[k]) != "" and String(en_t[k]) != "", "zh_CN has %s, both non-empty" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_e2.md")
	var sound_bytes := {}
	for f in DirAccess.get_files_at("res://assets/audio/identity/"):
		if String(f).ends_with(".ogg") and not FAMILIES.has(String(f).get_basename()):
			sound_bytes[FileAccess.get_md5("res://assets/audio/identity/" + String(f))] = String(f)
	for f in DirAccess.get_files_at("res://assets/audio/"):
		if String(f).ends_with(".ogg"):
			sound_bytes[FileAccess.get_md5("res://assets/audio/" + String(f))] = String(f)
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/identity/index.json"))
	for fam_id in FAMILIES:
		_check((index["families"] as Array).has(fam_id), "%s listed in index.json" % fam_id)
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "e2", "%s is batch e2" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var keys := {}
		var batch_forms := 0
		for form_id in forms:
			if form_id in ["kingdra", "smoochum", "elekid", "magby"]:
				continue  # Covered by the focused Johto tests and roster audit.
			batch_forms += 1
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/test_identity_e2.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var src := String(e.get("role_source", ""))
			_check(src in ["unite", "unite_extended", "project"], "%s role_source %s" % [form_id, src])
			if src != "project":
				_check(String(e.get("source_url", "")).begins_with("https://unite.pokemon.com/"), "%s official source has a UNITE url" % form_id)
			# 调整数值的形态显式写入相同两招，保留审核配招。
			for f in ["signature", "partner_skill"]:
				_check(not e.has(f), "%s keeps its curated %s" % [form_id, f])
			if form_id == "starmie":
				_check(e.get("moves", []) == ["canon_psyshock", "canon_recover"] and e.has("move_tuning"), "starmie tuned curated moves")
			elif form_id == "seadra":
				_check(e.get("moves", []) == ["canon_water_pulse", "canon_agility"] and e.get("move_tuning", {}).keys() == ["canon_water_pulse"], "seadra tunes Water Pulse while keeping the curated kit")
			else:
				_check(not e.has("moves") and not e.has("move_tuning"), "%s keeps curated moves without override" % form_id)
			var key := String(e.get("identity_key", ""))
			keys[key] = true
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			for k in FORM_KEYS:
				var full := "identity.%s.%s" % [form_id, k]
				_check(en_t.has(full) and zh_t.has(full), "text %s (en + zh_CN)" % full)
			if int(e["stage"]) > 1:
				_check(en_t.has("identity.%s.evolve" % form_id) and zh_t.has("identity.%s.evolve" % form_id), "text identity.%s.evolve" % form_id)
			_check(en_t.has("identity.%s.%s.name" % [fam_id, key]) and zh_t.has("identity.%s.%s.name" % [fam_id, key]), "identity name text for %s" % key)
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
			# 合并后的战斗单位：定位固定、形态字段、移动画像；ranged / support 姿态必须有伤害弹道
			var c: Dictionary = cfg.creature(fam_id)
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fam_id, c)
			u.apply_stage(c, int(e["stage"]))
			var stance_def: Dictionary = (cfg.identity_section()["stances"] as Dictionary).get(String(e["stance"]), {})
			_check(u.role == String(fam["role"]) and u.form_id == form_id and u.stance == String(e["stance"]) and u.identity_key == key and u.move_style == String(stance_def.get("move_style", "")), "%s merged (role %s, stance %s, move_style %s)" % [form_id, u.role, u.stance, u.move_style])
			var damaging := 0
			for mid in u.move_ids:
				if float(cfg.move(mid).get("power", 0.0)) > 0.0:
					damaging += 1
			_check(damaging >= 1, "%s has a reliable damaging move" % form_id)
		if batch_forms > 1:
			_check(keys.size() == batch_forms, "%s: every stage has its own identity (evolution changes the rules)" % fam_id)
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg extracted" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_e2.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not sound_bytes.has(md5), "%s.ogg is distinct from %s" % [fam_id, sound_bytes.get(md5, "")])
		sound_bytes[md5] = fam_id + ".ogg"
	_check(Loc.AREAS.has("identity_e2"), "Loc area identity_e2")
	# 角金鱼线只有近战伤害技：Attacker 用冲锋姿态（melee），不是 ranged 姿态的站桩
	var gf: Dictionary = IdentityData.family("goldeen")["forms"]
	_check(String(gf["goldeen"]["stance"]) == "charger" and String(gf["seaking"]["stance"]) == "charger", "goldeen line (melee-only damage) uses the charger stance")

# 结构校验（test_identity_data 只覆盖前 44 条线）：触发 / 条件 / 效果键、限幅、引用，以及每条线至少一条规则签名全库唯一。
func _signature(r: Dictionary) -> String:
	var trig: Dictionary = r.get("trigger", {})
	var req: Array = (trig.get("require", {}) as Dictionary).keys()
	req.sort()
	var effs: Array = []
	for ef in r.get("effects", []):
		effs.append(String(ef.get("do", "")))
	effs.sort()
	return "%s|%s|%s" % [trig.get("on", ""), ",".join(req), ",".join(effs)]


func _t_rules() -> void:
	var cfg = BattleConfig.load_default()
	var vfx := preload("res://scripts/view/vfx_library.gd").new()
	var sec: Dictionary = cfg.identity_section()
	var limits: Dictionary = sec["limits"]
	var statuses: Dictionary = cfg.data["statuses"]
	var others := {}
	for fid in IdentityData.family_ids():
		if FAMILIES.has(fid):
			continue
		for key in (IdentityData.family(fid).get("identities", {}) as Dictionary):
			for r in IdentityData.family(fid)["identities"][key].get("rules", []):
				others[_signature(r)] = fid
	for fid in FAMILIES:
		var fam: Dictionary = IdentityData.family(fid)
		var unique := false
		for key in fam["identities"]:
			if fid == "horsea" and key == "deep_current":
				continue
			var ident: Dictionary = fam["identities"][key]
			var rules: Array = ident.get("rules", [])
			_check(rules.size() <= int(limits["max_rules_per_identity"]), "%s.%s rule count" % [fid, key])
			var ids := {}
			for r in rules:
				var w := "%s.%s.%s" % [fid, key, r.get("id", "?")]
				_check(not ids.has(String(r["id"])), "%s rule id unique" % w)
				ids[String(r["id"])] = true
				unique = unique or not others.has(_signature(r))
				var trig: Dictionary = r["trigger"]
				var on := String(trig["on"])
				_check(TRIGGERS.has(on), "%s trigger %s known" % [w, on])
				for k in (trig.get("require", {}) as Dictionary):
					_check(REQUIRE_KEYS.has(String(k)), "%s require %s known" % [w, k])
				if on in ["hit", "status_applied", "damaged"]:
					_check(float(r.get("icd", 0.0)) >= float(limits["min_hit_icd"]), "%s icd ≥ min_hit_icd" % w)
				var cdefs: Dictionary = ident.get("counters", {})
				var req: Dictionary = trig.get("require", {})
				for ck in ["counter", "counter_below"]:
					if req.has(ck):
						_check(cdefs.has(String(req[ck]["id"])), "%s counter %s defined" % [w, req[ck]["id"]])
				for k in ["target_status", "target_status_not", "self_status", "self_status_not"]:
					if req.has(k):
						_check(statuses.has(String(req[k])), "%s %s status exists" % [w, k])
				_check((r["effects"] as Array).size() <= int(limits["max_effects_per_rule"]), "%s effect count" % w)
				for ef in r["effects"]:
					var d := String(ef["do"])
					_check(EFFECTS.has(d), "%s effect %s known" % [w, d])
					if d.begins_with("counter"):
						_check(cdefs.has(String(ef["id"])), "%s effect counter %s defined" % [w, ef["id"]])
					if ef.has("status"):
						_check(statuses.has(String(ef["status"])), "%s status %s exists" % [w, ef["status"]])
					if ef.has("power"):
						_check(float(ef["power"]) <= float(limits["bonus_power_max"]), "%s power ≤ bonus_power_max" % w)
					if ef.has("per_stack_power"):
						_check(float(ef["per_stack_power"]) * float(cdefs[String(ef["id"])]["max"]) <= float(limits["bonus_power_max"]), "%s consume power ≤ bonus_power_max" % w)
					match d:
						"knockback":
							_check(float(ef["distance"]) <= float(limits["knockback_max"]) and float(ef.get("duration", 0.0)) <= float(limits["motion_duration_max"]), "%s knockback within limits" % w)
						"self_dash":
							_check(float(ef["distance"]) <= float(limits["self_dash_max"]) and float(ef.get("duration", 0.0)) <= float(limits["motion_duration_max"]), "%s self_dash within limits" % w)
						"blink":
							_check(float(ef["distance"]) <= float(limits["blink_max"]), "%s blink within limits" % w)
						"heal":
							_check(float(ef["pct"]) <= float(limits["heal_pct_max"]), "%s heal within limits" % w)
						"shield":
							_check(float(ef["reduction"]) <= float(limits["shield_reduction_max"]), "%s shield within limits" % w)
						"reflect":
							_check(on == "damaged" and float(ef["fraction"]) <= float(limits["reflect_fraction_max"]), "%s reflect within limits (damaged only)" % w)
						"temp_stance":
							_check((sec["temp_stances"] as Dictionary).has(String(ef["id"])) and float(ef["duration"]) <= float(limits["temp_stance_max"]) and float(ef.get("damage_taken_mult", 1.0)) >= float(limits["temp_damage_taken_min"]), "%s temp_stance within limits" % w)
						"buff":
							_check(statuses.has(String(ef["status"])), "%s buff status exists" % w)
				for k in ["vfx", "sfx"]:
					if String(r.get(k, "")) != "":
						var id := String(r[k])
						var defined: bool = vfx.identity_profile_id(fid, id) != "" if k == "vfx" else fam.get("sfx_sounds", {}).has(id)
						_check(defined, "%s %s %s defined" % [w, k, id])
		_check(unique, "%s has a rule signature no other family uses" % fid)
	# 定位参数不能只改标签：同定位内本批形态的 ai_profile 不完全相同
	for fid in FAMILIES:
		for form_id in IdentityData.family(fid)["forms"]:
			_check(not (IdentityData.family(fid)["forms"][form_id].get("ai_profile", {}) as Dictionary).is_empty(), "%s has its own ai_profile" % form_id)


# ---------------------------------------------------------------- 袋兽

func _t_kangaskhan() -> void:
	var sim = _duel("kangaskhan", 1, "charmander", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "all_rounder" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "parental_bond", "kangaskhan identity fields")
	var hb := _move(sim, me, "canon_headbutt")
	sim.apply_hit(me, en, hb)
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "baby_jab")
	_check(p.size() == 1 and String(p[0]["decision"]) == "parental_bond" and String(p[0]["vfx"]) == "identity_kangaskhan" and String(p[0]["sfx"]) == "identity_kangaskhan", "baby_jab proc with decision / vfx / sfx")
	var jab := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:kangaskhan:baby_jab"})
	_check(jab > 0 and jab < _sum_damage(evs, {"target_id": en.id, "move_id": hb}), "the baby's follow-up is a smaller second hit (%d)" % jab)
	# 反制：压到半血以下，幼崽躲回袋里不再出拳
	me.hp = int(me.max_hp * 0.45)
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, hb)
	_check(_procs(sim.drain_events(), "baby_jab").is_empty(), "below half HP the baby stops attacking")
	# 半血以下被打：转身护袋（正面减伤 + 护盾）
	var s2 = _duel("kangaskhan", 1, "charmander", Vector2(240, 400), Vector2(240, 330))
	var k2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	k2.hp = int(k2.max_hp * 0.6)
	s2.apply_hit(e2, k2, "t_weak")
	_check(_procs(s2.drain_events(), "pouch_guard").is_empty(), "no pouch guard above half HP")
	k2.hp = int(k2.max_hp * 0.45)
	_steps(s2, 0.6)
	s2.drain_events()
	s2.apply_hit(e2, k2, "t_weak")
	var ev2: Array = s2.drain_events()
	_check(_find(ev2, "identity_proc", {"rule_id": "pouch_guard", "decision": "pouch_guard"}).size() == 1 and k2.temp_stance() == "brace" and k2.has_shield(), "pouch guard: brace + shield")
	var front: float = s2.damage_taken_mult(k2, e2)
	e2.position = Vector2(240, 470)
	var back: float = s2.damage_taken_mult(k2, e2)
	_check(front < 0.75 and back > front, "guard only covers the front: flanking works (front %.2f, back %.2f)" % [front, back])
	_steps(s2, 3.0)
	s2.drain_events()
	e2.position = Vector2(240, 330)
	s2.apply_hit(e2, k2, "t_weak")
	_check(_procs(s2.drain_events(), "pouch_guard").is_empty() and k2.temp_stance() == "", "pouch guard has a long cooldown")


# ---------------------------------------------------------------- 墨海马 → 海刺龙

func _t_horsea() -> void:
	var sim = _duel("horsea", 1, "charmander", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "horsea" and me.role == "attacker" and me.stance == "mobile_poke" and me.move_style == "ranged" and me.identity_key == "ink_backstroke", "horsea identity fields")
	var gun := _move(sim, me, "canon_water_gun")
	var y0: float = me.position.y
	me.speed = 95.0
	sim.apply_hit(me, en, gun)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "backstroke", "decision": "ink_backstroke"}).size() == 1, "close hit: ink backstroke")
	_check(en.has_status("speed_down_1"), "ink slows the chaser")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "jets backwards")
	_steps(sim, 0.4)
	_check(me.position.y > y0 + 50.0, "gained distance (%.0f → %.0f)" % [y0, me.position.y])
	# 反制：3 秒内再贴上去，它不能再倒游
	en.position = Vector2(240, me.position.y - 70.0)
	sim.drain_events()
	sim.apply_hit(me, en, gun)
	_check(_procs(sim.drain_events(), "backstroke").is_empty(), "backstroke is on a 3-second cooldown: chase right after it")
	# 远处命中不倒游
	var s2 = _duel("horsea", 1, "charmander", Vector2(240, 450), Vector2(240, 250))
	s2.apply_hit(s2.get_active_unit("player"), s2.get_active_unit("opponent"), gun)
	_check(_procs(s2.drain_events(), "backstroke").is_empty(), "no backstroke at range")


func _t_seadra() -> void:
	var sim = _duel("horsea", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "seadra" and me.stance == "artillery" and me.identity_key == "sniper_current", "seadra identity fields")
	var pulse := _move(sim, me, "canon_water_pulse")
	_check(pulse != "", "seadra fires Water Pulse")
	var evs: Array = []
	_hits(sim, me, en, pulse, 3, evs)
	_check(me.counter("aim") == 3 and _procs(evs, "steady_aim").size() == 3, "three hits at range build three Aim (%d)" % me.counter("aim"))
	var plain: int = int(sim.compute_damage(me, en, pulse)["amount"])
	evs = []
	sim.apply_hit(me, en, pulse)
	evs.append_array(sim.drain_events())
	var snipe := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:horsea:sniper_shot"})
	_check(_find(evs, "identity_proc", {"rule_id": "sniper_shot", "decision": "sniper_shot"}).size() == 1 and snipe > plain and en.has_status("exposed"), "fourth shot snipes (+%d) and exposes" % snipe)
	_check(me.counter("aim") <= 1, "Aim is spent (the sniping hit may start a new one)")
	# 反制：贴近，近身命中攒不了瞄准（还会被墨倒游拉开）
	var s2 = _duel("horsea", 2, "charmander", Vector2(240, 400), Vector2(240, 345))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var ev2: Array = []
	_hits(s2, m2, e2, pulse, 3, ev2)
	_check(m2.counter("aim") == 0 and _procs(ev2, "sniper_shot").is_empty(), "point-blank hits build no Aim")
	_check(_procs(ev2, "backstroke").size() >= 1, "seadra still backstrokes when caught close")
	# 反制：躲开几发，瞄准 5 秒后清零
	var s3 = _duel("horsea", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var m3 = s3.get_active_unit("player")
	_hits(s3, m3, s3.get_active_unit("opponent"), pulse, 2)
	_steps(s3, 5.2)
	_check(m3.counter("aim") == 0, "dodging for 5 seconds clears Aim")


# ---------------------------------------------------------------- 角金鱼 → 金鱼王

func _t_goldeen() -> void:
	var sim = _duel("goldeen", 1, "charmander", Vector2(240, 480), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "goldeen" and me.role == "attacker" and me.stance == "charger" and me.move_style == "melee" and me.identity_key == "horn_lunge", "goldeen identity fields (melee attacker)")
	var agi := _move(sim, me, "canon_agility")
	var peck := _move(sim, me, "canon_peck")
	var y0: float = me.position.y
	me.speed = 95.0
	sim.identity.on_cast(sim, me, agi)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "horn_lunge", "decision": "horn_lunge"}).size() == 1 and me.counter("horn") == 1 and me.has_status("haste"), "Agility launches the horn lunge (Horn + haste)")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "lunges toward the target")
	_steps(sim, 0.4)
	_check(me.position.y < y0 - 100.0, "closed the gap (%.0f → %.0f)" % [y0, me.position.y])
	sim.drain_events()
	var ey: float = en.position.y
	var plain: int = int(sim.compute_damage(me, en, peck)["amount"])
	sim.apply_hit(me, en, peck)
	evs = sim.drain_events()
	var bonus := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:goldeen:horn_strike"})
	_check(_find(evs, "identity_proc", {"rule_id": "horn_strike", "decision": "horn_strike"}).size() == 1 and bonus > plain / 2 and me.counter("horn") == 0, "the lunge's first peck drives the horn in (+%d)" % bonus)
	_steps(sim, 0.3)
	_check(en.position.y < ey - 40.0, "horn strike knocks the target back")
	# 反制：侧闪躲过冲刺，2.5 秒内没啄中，角刺失效
	var s2 = _duel("goldeen", 1, "charmander", Vector2(240, 480), Vector2(240, 280))
	var g2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_cast(s2, g2, agi)
	_steps(s2, 2.7)
	s2.drain_events()
	g2.position = Vector2(240, e2.position.y + 60.0)
	s2.apply_hit(g2, e2, peck)
	_check(_procs(s2.drain_events(), "horn_strike").is_empty() and g2.counter("horn") == 0, "sidestep the lunge and the horn charge fades")
	# 普通啄击没有角刺
	var s3 = _duel("goldeen", 1, "charmander", Vector2(240, 340), Vector2(240, 280))
	s3.apply_hit(s3.get_active_unit("player"), s3.get_active_unit("opponent"), peck)
	_check(_procs(s3.drain_events(), "horn_strike").is_empty(), "no lunge, no horn strike")


func _t_seaking() -> void:
	var sim = _duel("goldeen", 2, "charmander", Vector2(240, 340), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "seaking" and me.identity_key == "waterfall_horn", "seaking identity fields")
	var strike := _move(sim, me, "canon_smart_strike")
	_check(strike != "", "seaking strikes with Smart Strike")
	sim.identity.on_cast(sim, me, _move(sim, me, "canon_agility"))
	sim.drain_events()
	me.position = Vector2(240, 340)
	sim.apply_hit(me, en, strike)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "waterfall_strike", "decision": "horn_strike"}).size() == 1 and en.has_status("stun"), "evolution: the horn strike also makes the target flinch (stun)")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:goldeen:waterfall_strike"}) > 0, "waterfall strike bonus damage")


# ---------------------------------------------------------------- 海星星 → 宝石海星

func _t_staryu() -> void:
	var sim = _duel("staryu", 1, "charmander", Vector2(240, 450), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "staryu" and me.role == "attacker" and me.stance == "mobile_poke" and me.identity_key == "star_spin", "staryu identity fields")
	var gun := _move(sim, me, "canon_water_gun")
	var evs: Array = []
	_hits(sim, me, en, gun, 3, evs)
	_check(me.counter("spin") == 3, "three hits spin it up (%d)" % me.counter("spin"))
	me.speed = 95.0
	sim.apply_hit(me, en, gun)
	me.speed = 0.0
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "star_shuriken", "decision": "star_shuriken"}).size() == 1 and _sum_damage(evs, {"move_id": "identity:staryu:star_shuriken"}) > 0, "fourth hit throws the star shuriken")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "and slides sideways")
	# 核心再生：半血以下被打，消耗旋转回血
	var s2 = _duel("staryu", 1, "charmander", Vector2(240, 450), Vector2(240, 280))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	_hits(s2, m2, e2, gun, 1)
	m2.hp = int(m2.max_hp * 0.4)
	var hp0: int = m2.hp
	s2.apply_hit(e2, m2, "t_weak")
	var ev2: Array = s2.drain_events()
	_check(_find(ev2, "identity_proc", {"rule_id": "core_regen", "decision": "core_regen"}).size() == 1 and m2.counter("spin") == 0, "core regen spends spin")
	_check(_find(ev2, "heal", {}).size() >= 1 and m2.hp > hp0 - _sum_damage(ev2, {"target_id": m2.id}), "the core heals it")
	# 反制：躲开它的水枪，旋转 4 秒后停下，再压血线时核心没法再生
	var s3 = _duel("staryu", 1, "charmander", Vector2(240, 450), Vector2(240, 280))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	_hits(s3, m3, e3, gun, 2)
	_steps(s3, 4.2)
	_check(m3.counter("spin") == 0, "spin stops after 4 seconds without hits")
	m3.hp = int(m3.max_hp * 0.4)
	s3.drain_events()
	s3.apply_hit(e3, m3, "t_weak")
	_check(_procs(s3.drain_events(), "core_regen").is_empty(), "no spin, no regen")


func _t_starmie() -> void:
	var sim = _duel("staryu", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "starmie" and me.stance == "skirmisher" and me.identity_key == "prism_core", "starmie identity fields")
	var shock := _move(sim, me, "canon_psyshock")
	_hits(sim, me, en, shock, 3)
	var p0: Vector2 = me.position
	me.speed = 95.0
	sim.apply_hit(me, en, shock)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "prism_flash", "decision": "prism_flash"}).size() == 1 and _sum_damage(evs, {"move_id": "identity:staryu:prism_flash"}) > 0, "evolution: the third spin becomes a prism flash")
	_check(_find(evs, "blink", {"unit_id": me.id, "mode": "line_of_fire"}).size() == 1 and me.position.distance_to(p0) > 20.0, "and teleports to a new firing line")
	_check(_procs(evs, "star_shuriken").is_empty(), "starmie no longer slides (evolution changes the rule)")


# ---------------------------------------------------------------- 魔墙人偶

func _t_mr_mime() -> void:
	var sim = _duel("mr-mime", 1, "charmander", Vector2(240, 400), Vector2(240, 310))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "mime_wall", "mr-mime identity fields")
	# 弱招前摇不值得摆墙
	sim.identity.on_windup(sim, en, "t_weak")
	_check(_find(sim.drain_events(), "identity_proc").is_empty(), "weak wind-ups do not raise the wall")
	sim.identity.on_windup(sim, en, "t_big")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "invisible_wall", "decision": "mime_wall"}).size() == 1 and me.has_shield() and en.has_status("speed_down_1"), "big wind-up: invisible wall (shield + slows the attacker)")
	_check(_find(evs, "identity_proc", {"rule_id": "pantomime", "decision": "pantomime"}).size() == 1 and me.temp_stance() == "brace", "close wind-up: mime braces behind the wall")
	var hp0: int = en.hp
	sim.apply_hit(en, me, "t_big")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "wall_rebound", "decision": "wall_rebound"}).size() == 1 and en.hp < hp0 and en.has_status("attack_down_1"), "hitting the wall rebounds damage and weakens the attacker")
	# 反制：绕到背后，墙只挡正面
	var front: float = sim.damage_taken_mult(me, en)
	en.position = Vector2(240, 490)
	var back: float = sim.damage_taken_mult(me, en)
	_check(front < 0.75 and back > front, "the wall only covers the front (front %.2f, back %.2f)" % [front, back])
	# 反制：墙有 CD，墙落下后再出大招
	_steps(sim, 1.4)
	sim.drain_events()
	en.position = Vector2(240, 310)
	sim.identity.on_windup(sim, en, "t_big")
	_check(_find(sim.drain_events(), "identity_proc").is_empty(), "the wall is on cooldown: bait it, then commit")
	# 远处前摇不触发
	var s2 = _duel("mr-mime", 1, "charmander", Vector2(240, 560), Vector2(240, 120))
	s2.identity.on_windup(s2, s2.get_active_unit("opponent"), "t_big")
	_check(_find(s2.drain_events(), "identity_proc").is_empty(), "wind-ups out of reach are ignored")


func _t_mr_mime_duo() -> void:
	var sim = _sim(_cfg(), 5, _duo("mr-mime", 1, "squirtle", "charmander", "bulbasaur"))
	_freeze(sim)
	var mm = sim.get_active_unit("a1")
	_mute(sim, mm)
	var ally = sim.get_active_unit("a2")
	var b1 = sim.get_active_unit("b1")
	mm.position = Vector2(200, 450)
	ally.position = Vector2(290, 420)
	b1.position = Vector2(260, 280)
	sim.get_active_unit("b2").position = Vector2(440, 60)
	ally.hp = int(ally.max_hp * 0.5)
	sim.identity.reset_positions(sim)
	sim.identity.on_windup(sim, b1, "t_big")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "invisible_wall").size() == 1 and ally.has_shield() and not mm.has_shield(), "2v2: the wall goes up in front of the weaker ally")


# ---------------------------------------------------------------- 飞天螳螂

func _t_scyther() -> void:
	var sim = _duel("scyther", 1, "charmander", Vector2(240, 360), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "speedster" and me.stance == "flanker" and me.move_style == "melee" and me.identity_key == "blade_dance", "scyther identity fields")
	var qa := _move(sim, me, "canon_quick_attack")
	var evs: Array = []
	_hits(sim, me, en, qa, 3, evs)
	_check(me.counter("edge") == 3, "three cuts sharpen three Edges (%d)" % me.counter("edge"))
	me.speed = 120.0
	sim.apply_hit(me, en, qa)
	me.speed = 0.0
	evs = sim.drain_events()
	var x := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:scyther:x_cross"})
	_check(_find(evs, "identity_proc", {"rule_id": "x_cross", "decision": "x_cross"}).size() == 1 and x >= 10, "fourth cut: X-cross (+%d)" % x)
	_check(_find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"}).size() == 1 and me.position.y < en.position.y, "and slashes through to behind the target")
	# 影分身：读到大招式前摇侧闪并攒刃气
	var s2 = _duel("scyther", 1, "charmander", Vector2(240, 360), Vector2(240, 300))
	var c2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, e2, "t_weak")
	_check(_procs(s2.drain_events(), "double_team").is_empty(), "weak feints do not trigger the dodge")
	var x0: float = c2.position.x
	c2.speed = 140.0
	s2.identity.on_windup(s2, e2, "t_big")
	c2.speed = 0.0
	var ev2: Array = s2.drain_events()
	_check(_find(ev2, "identity_proc", {"rule_id": "double_team", "decision": "double_team"}).size() == 1 and c2.counter("edge") == 1, "double team on a big wind-up (+1 Edge)")
	_steps(s2, 0.3)
	_check(absf(c2.position.x - x0) > 40.0, "sidestepped (%.0f → %.0f)" % [x0, c2.position.x])
	# 反制：脱离接触，刃气每 2.5 秒掉一层
	var s3 = _duel("scyther", 1, "charmander", Vector2(240, 360), Vector2(240, 300))
	var c3 = s3.get_active_unit("player")
	_hits(s3, c3, s3.get_active_unit("opponent"), qa, 3)
	_steps(s3, 5.4)
	_check(c3.counter("edge") <= 1, "breaking contact drains Edges (%d)" % c3.counter("edge"))


# ---------------------------------------------------------------- 迷唇姐

func _t_jynx() -> void:
	var sim = _duel("jynx", 2, "charmander", Vector2(240, 400), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "attacker" and me.stance == "skirmisher" and me.move_style == "ranged" and me.identity_key == "frost_waltz", "jynx identity fields")
	var wind := _move(sim, me, "canon_icy_wind")
	var base_interval: float = sim.action_interval_multiplier(me)
	en.status_immune.clear()
	sim.apply_status(en, "sleep", 1.8, me.id, _move(sim, me, "canon_sing"))
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "lovely_waltz", "decision": "lovely_waltz"}).size() == 1 and me.counter("kiss") == 1 and me.has_status("haste"), "Sing lands: the waltz (Kiss + haste)")
	_check(sim.action_interval_multiplier(me) < base_interval - 0.1, "dances faster")
	sim.apply_hit(me, en, wind)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "frost_kiss", "decision": "frost_kiss"}).size() == 1 and _sum_damage(evs, {"move_id": "identity:jynx:frost_kiss"}) > 0 and en.has_status("freeze"), "next Icy Wind: frost kiss (bonus + freeze)")
	_check(me.counter("kiss") == 0, "the kiss is spent")
	# 反制：躲开唱歌（没有睡眠就没有吻），或在 3.5 秒内拉开不吃下一发
	var s2 = _duel("jynx", 2, "charmander", Vector2(240, 400), Vector2(240, 280))
	var j2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(j2, e2, wind)
	_check(_procs(s2.drain_events(), "frost_kiss").is_empty(), "no Sing, no kiss")
	e2.status_immune.clear()
	s2.apply_status(e2, "sleep", 1.8, j2.id)
	_steps(s2, 3.7)
	s2.drain_events()
	s2.apply_hit(j2, e2, wind)
	_check(_procs(s2.drain_events(), "frost_kiss").is_empty() and j2.counter("kiss") == 0, "the kiss fades after 3.5 seconds")
	# 减速叠两层后冰花绽开
	var s3 = _duel("jynx", 2, "charmander", Vector2(240, 400), Vector2(240, 280))
	var j3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	var ev3: Array = []
	_hits(s3, j3, e3, wind, 1, ev3)
	_check(_procs(ev3, "frost_bloom").is_empty(), "one slow stack: no frost bloom")
	_hits(s3, j3, e3, wind, 2, ev3)
	_check(_procs(ev3, "frost_bloom").size() >= 1, "stacked slows bloom into frost (%d)" % _procs(ev3, "frost_bloom").size())


# ---------------------------------------------------------------- 电击兽

func _t_electabuzz() -> void:
	var sim = _duel("electabuzz", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "attacker" and me.stance == "mobile_poke" and me.move_style == "ranged" and me.identity_key == "static_overload", "electabuzz identity fields")
	var bolt := _move(sim, me, "canon_thunderbolt")
	sim.apply_hit(me, en, bolt)
	_check(_procs(sim.drain_events(), "overcharge").is_empty(), "no Bulk Up, no overcharge")
	sim.apply_status(me, "attack_up_1", 6.0, me.id, _move(sim, me, "canon_bulk_up"))
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, bolt)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "overcharge", "decision": "overcharge"}).size() == 1 and _sum_damage(evs, {"move_id": "identity:electabuzz:overcharge"}) > 0, "Bulk Up charges the Thunderbolt (extra arc)")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, bolt)
	_check(_procs(sim.drain_events(), "overcharge").is_empty(), "overcharge has a 2-second interval")
	# 静电：贴身打它会被麻痹并弹开
	var s2 = _duel("electabuzz", 2, "charmander", Vector2(240, 360), Vector2(240, 300))
	var b2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var ey: float = e2.position.y
	e2.status_immune.clear()
	s2.apply_hit(e2, b2, "t_weak")
	var ev2: Array = s2.drain_events()
	_check(_find(ev2, "identity_proc", {"rule_id": "static_guard", "decision": "static_guard"}).size() == 1 and e2.has_status("paralysis"), "melee attacker gets paralyzed by static")
	_check(_find(ev2, "knockback", {"unit_id": e2.id}).size() == 1, "and pushed off")
	_steps(s2, 0.3)
	_check(e2.position.y < ey - 30.0, "pushed away (%.0f → %.0f)" % [ey, e2.position.y])
	# 反制：远程打它不触发；静电 6 秒一次
	var s3 = _duel("electabuzz", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	s3.apply_hit(s3.get_active_unit("opponent"), s3.get_active_unit("player"), "t_weak")
	_check(_procs(s3.drain_events(), "static_guard").is_empty(), "ranged hits do not trigger static")
	e2.position = Vector2(240, b2.position.y - 60.0)
	_steps(s2, 1.0)
	s2.drain_events()
	s2.apply_hit(e2, b2, "t_weak")
	_check(_procs(s2.drain_events(), "static_guard").is_empty(), "static is on a cooldown: dive again right after it fires")


# ---------------------------------------------------------------- 鸭嘴火兽

func _t_magmar() -> void:
	var sim = _duel("magmar", 2, "squirtle", Vector2(240, 450), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.role == "attacker" and me.stance == "artillery" and me.move_style == "ranged" and me.identity_key == "magma_heat", "magmar identity fields")
	var ember := _move(sim, me, "canon_ember")
	var evs: Array = []
	_hits(sim, me, en, ember, 2, evs)
	_check(me.counter("heat") == 2 and not en.has_status("burn"), "two embers build two Heat (%d)" % me.counter("heat"))
	sim.apply_hit(me, en, ember)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "ignite", "decision": "ignite"}).size() == 1 and en.has_status("burn"), "Heat ignites an unburned target")
	_check(_procs(evs, "magma_burst").is_empty(), "ignite, not burst, on an unburned target")
	# 已烧伤的目标：攒满热量后岩浆喷发
	var s2 = _duel("magmar", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.status_immune.clear()
	s2.apply_status(e2, "burn", 8.0, m2.id)
	_hits(s2, m2, e2, ember, 2)
	var ey: float = e2.position.y
	s2.apply_hit(m2, e2, ember)
	var ev2: Array = s2.drain_events()
	var burst := _sum_damage(ev2, {"target_id": e2.id, "move_id": "identity:magmar:magma_burst"})
	_check(_find(ev2, "identity_proc", {"rule_id": "magma_burst", "decision": "magma_burst"}).size() == 1 and burst >= 8, "burned target: magma burst (+%d)" % burst)
	_steps(s2, 0.3)
	_check(e2.position.y < ey - 25.0, "the burst knocks back")
	# 反制：停火 4 秒（拉出射程），热量清零
	var s3 = _duel("magmar", 2, "charmander", Vector2(240, 450), Vector2(240, 280))
	var m3 = s3.get_active_unit("player")
	_hits(s3, m3, s3.get_active_unit("opponent"), ember, 1)
	_steps(s3, 4.2)
	_check(m3.counter("heat") == 0, "Heat cools off after 4 seconds out of range")
	# 火焰之躯：贴身攻击者被点燃，远程不会
	var s4 = _duel("magmar", 2, "squirtle", Vector2(240, 360), Vector2(240, 300))
	var m4 = s4.get_active_unit("player")
	var e4 = s4.get_active_unit("opponent")
	e4.status_immune.clear()
	s4.apply_hit(e4, m4, "t_weak")
	var ev4: Array = s4.drain_events()
	_check(_find(ev4, "identity_proc", {"rule_id": "flame_body", "decision": "flame_body"}).size() == 1 and e4.has_status("burn"), "flame body burns melee attackers")
	var s5 = _duel("magmar", 2, "squirtle", Vector2(240, 450), Vector2(240, 280))
	s5.apply_hit(s5.get_active_unit("opponent"), s5.get_active_unit("player"), "t_weak")
	_check(_procs(s5.drain_events(), "flame_body").is_empty(), "attacking from range avoids flame body")


# ---------------------------------------------------------------- 种子 1v1 对战

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := [["pikachu", 2], ["squirtle", 3], ["charmander", 3], ["bulbasaur", 3]]
	var need := {
		"kangaskhan": ["parental_bond", "pouch_guard"],
		"horsea": ["kingdra_long_current", "kingdra_brine_finish"],
		"goldeen": ["horn_lunge", "horn_strike"],
		"staryu": ["prism_flash", "core_regen"],
		"mr-mime": ["mime_wall", "pantomime", "wall_rebound"],
		"scyther": ["x_cross", "double_team"],
		"jynx": ["lovely_waltz", "frost_kiss", "frost_bloom"],
		"electabuzz": ["overcharge", "static_guard"],
		"magmar": ["ignite", "magma_burst", "flame_body"],
	}
	var n := 0
	for fid in FAMILIES:
		var c: Dictionary = cfg.creature(fid)
		var stage := BattleUnit.max_stage_of(c)
		var role := String(IdentityData.family(fid).get("role", ""))
		var procs := {}
		var ai := {}
		var ends := 0
		for o in opps:
			n += 1
			var sim = BattleSim.new(cfg, 900 + n, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": [fid], "start_stage": stage}, {"side": "opponent", "roster": [o[0]], "start_stage": o[1]}]})
			sim.set_tactics("player", true)
			sim.set_tactics("opponent", true)
			while not sim.is_over and sim.elapsed < 480.0:
				sim.step()
				for ev in sim.drain_events():
					var t := String(ev["type"])
					if t == "identity_proc" and String(ev.get("family", "")) == fid and String(ev.get("side", "")) == "player":
						var d := String(ev.get("decision", ev["rule_id"]))
						procs[d] = int(procs.get(d, 0)) + 1
					elif t == "ai_decision" and String(ev.get("side", "")) == "player":
						ai[String(ev["decision"])] = int(ai.get(String(ev["decision"]), 0)) + 1
			if sim.is_over:
				ends += 1
		print("  %s: identity %s | ai %s" % [fid, str(procs), str(ai)])
		_check(ends == opps.size(), "%s: every seeded 1v1 ends before the 8-minute cap" % fid)
		var role_seen := false
		for d in ROLE_DECISIONS[role]:
			role_seen = role_seen or ai.has(d)
		if fid == "goldeen":
			# 只有近战伤害技的 Attacker：role_tactics 没有弹道射程就不接管（共享层直接贴身），所以没有 line_of_fire / kite_step；
			# 它的可见决策是个性的 horn_lunge → horn_strike（见下方 need）
			_check(not ai.has("kite_step"), "goldeen: a melee attacker never kites away from its own melee range")
		else:
			_check(role_seen, "%s: %s role decision events in seeded battles (%s)" % [fid, role, str(ai.keys())])
		var any := false
		for d in need[fid]:
			any = any or procs.has(d)
		_check(any, "%s: signature identity_proc in seeded battles (%s)" % [fid, str(procs.keys())])
