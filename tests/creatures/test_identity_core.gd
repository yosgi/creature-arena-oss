extends SceneTree

const EvolutionFixture := preload("res://tests/support/evolution_fixture.gd")

# v7 战斗个性引擎核心测试（docs/v7_unite_contract.md 第 2、3、4 节与“引擎实现说明”）：
# - 每种触发 / 条件 / 效果原语单独验证（夹具数据经 IdentityData.override_for_tests 注入，再 BattleConfig.load_default 合并）；
# - 不变量：确定性、无递归、hit 类规则最小 ICD、抽牌只按实际伤害、伙伴收益上限、不改地形；
# - 快照往返（区域与计数在战斗中途）后继续推进与原局一致；进化保留已损绝对 HP；
# - 种子对战中五种定位都出现各自的 ai_decision。
#   godot --headless --path . -s res://tests/creatures/test_identity_core.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")
const RoleTactics := preload("res://scripts/battle/role_tactics.gd")
const Serde := preload("res://scripts/net/serde.gd")

const AUDIT_OFF := {"design": false, "implemented": false, "auto_verified": "", "phone_verified": false}
const PROC_FIELDS := ["unit_id", "side", "family", "form", "identity_key", "rule_id", "effects", "target_id", "position", "vfx", "sfx"]
# 夹具里用来直接执行效果的规则（trigger evolve 在夹具的第一形态永远不会触发）
const FX_RULE := {"id": "fx_test", "trigger": {"on": "evolve"}, "effects": [{"do": "bonus_damage", "power": 1}]}

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _initialize() -> void:
	_run("merge_and_fallback", _t_merge)
	_run("trigger_hit_filters_min_icd", _t_hit)
	_run("trigger_cast_kill_enter", _t_cast_kill_enter)
	_run("trigger_evolve_keeps_counters_and_lost_hp", _t_evolve)
	_run("trigger_signature_hit_enemy_windup_dash_end", _t_sig_windup_dash)
	_run("trigger_status_applied_no_recursion", _t_status_applied)
	_run("trigger_damaged_reflect_no_recursion", _t_damaged_reflect)
	_run("trigger_ally_low", _t_ally_low)
	_run("trigger_periodic_moved", _t_periodic_moved)
	_run("requires", _t_requires)
	_run("effect_damage_chain_status", _t_eff_damage)
	_run("effect_motion_knockback_dash_blink_grab", _t_eff_motion)
	_run("effect_zones", _t_eff_zones)
	_run("effect_shield_heal_counters_buff_cooldown", _t_eff_support)
	_run("effect_temp_stance_untargetable", _t_eff_temp)
	_run("effect_redirect_and_partner_caps", _t_redirect_caps)
	_run("min_icd_and_no_recursion_under_spam", _t_spam)
	_run("draw_progress_only_from_actual_damage", _t_draw)
	_run("snapshot_roundtrip_continues_identically", _t_snapshot)
	_run("determinism", _t_determinism)
	_run("role_decisions_all_roles", _t_role_decisions)
	IdentityData.reload()
	if _failures.is_empty():
		print("PASS test_identity_core: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_core: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _run(name: String, fn: Callable) -> void:
	_current = name
	var before := _failures.size()
	fn.call()
	IdentityData.reload()
	print(("ok   " if _failures.size() == before else "FAIL ") + name)


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current, label])
	return ok


# ---------------------------------------------------------------- 夹具

# 皮卡丘线夹具：两个形态都用旧配招（不覆盖），各自的个性为 fx / fx2。
func _fam(rules: Array, counters: Dictionary = {}, rules2: Array = [], counters2: Dictionary = {}) -> Dictionary:
	var r1: Array = rules.duplicate(true)
	r1.append(FX_RULE.duplicate(true))
	return {
		"family_id": "pikachu", "role": "attacker", "batch": "a",
		"forms": {
			"pikachu": {"stage": 2, "role_source": "unite", "source_url": "https://example.invalid/p", "stance": "mobile_poke", "identity_key": "fx", "audit": AUDIT_OFF},
			"raichu": {"stage": 3, "role_source": "unite_extended", "source_url": "https://example.invalid/r", "stance": "mobile_poke", "identity_key": "fx2", "audit": AUDIT_OFF},
		},
		"identities": {"fx": {"counters": counters, "rules": r1}, "fx2": {"counters": counters2, "rules": rules2}},
		"vfx_profiles": {}, "sfx_sounds": {},
	}


func _cfg(fams: Dictionary, mutate: Callable = Callable(), roles_override: Dictionary = {}):
	IdentityData.override_for_tests(fams, roles_override)
	var cfg = BattleConfig.load_default()
	IdentityData.reload()
	EvolutionFixture.begin_at_form(cfg, "pikachu", "pikachu")
	_quiet(cfg.data)
	if mutate.is_valid():
		mutate.call(cfg.data)
	return cfg


func _quiet(d: Dictionary) -> void:
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	(res["pokeballs"] as Dictionary)["on_damage_taken_per_hp_ratio"] = 0.0
	# 行动改为常驻后已没有 resources.draw；直接写会报错，整个 _cfg 失效（伤害浮动与暴击都回到默认值）
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
		(res["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = [100000.0, 100000.0, 100000.0]
	(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0
	(d["tactics"] as Dictionary)["opponent_enabled"] = false
	(d["damage"] as Dictionary)["variance"] = 0.0
	((d["combat"] as Dictionary)["crit"] as Dictionary)["stage_rates"] = [0.0, 0.0, 0.0, 0.0]


func _sim(cfg, rng_seed: int = 1, p_match: Dictionary = {}):
	var sim = BattleSim.new(cfg, rng_seed, {}, p_match)
	_settle(sim)
	sim.drain_events()
	return sim


func _settle(sim) -> void:
	for i in 600:
		var busy := false
		for u in sim.all_on_field_units():
			if u.state == "entering":
				busy = true
		if not busy:
			return
		sim.step()


# 冻结单位 AI：不移动、不出手（只观察规则本身）。
func _freeze(sim) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		u.base_speed = 0.0
		u.speed = 0.0
		u.action_cooldown = 1.0e6


# 1v1 主战摆位：me（皮卡丘，下方）面朝上，en（上方）面朝下，相距 130。
func _pin(sim) -> Array:
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 380)
	en.position = Vector2(240, 250)
	me.facing = Vector2.UP
	en.facing = Vector2.DOWN
	_freeze(sim)
	sim.identity.reset_positions(sim)
	return [me, en]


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


# 直接执行一组效果（规则 fx_test 的伪招式已注册）；返回新事件。
func _fire(sim, u, effects: Array, ctx: Dictionary = {}) -> Array:
	sim.drain_events()
	var rule := {"id": "fx_test", "trigger": {"on": "periodic"}, "effects": effects}
	sim.identity._try_rule(sim, u, rule, "periodic", ctx)
	return sim.drain_events()


# 结构相同、数值在 1e-9 内相等（JSON 往返的末位误差）。
func _close(a: Variant, b: Variant) -> bool:
	if (typeof(a) == TYPE_FLOAT or typeof(a) == TYPE_INT) and (typeof(b) == TYPE_FLOAT or typeof(b) == TYPE_INT):
		return absf(float(a) - float(b)) < 1e-9
	if typeof(a) == TYPE_VECTOR2 and typeof(b) == TYPE_VECTOR2:
		return (a as Vector2).distance_to(b) < 1e-6
	if a is Dictionary and b is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in a:
			if not (b as Dictionary).has(k) or not _close(a[k], b[k]):
				return false
		return true
	if a is Array and b is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in (a as Array).size():
			if not _close(a[i], b[i]):
				return false
		return true
	return a == b


func _ru(id: String, on: String, effects: Array, extra: Dictionary = {}) -> Dictionary:
	var r := {"id": id, "trigger": {"on": on}, "effects": effects}
	for k in extra:
		if k == "trigger":
			(r["trigger"] as Dictionary).merge(extra[k], true)
		else:
			r[k] = extra[k]
	return r


func _counter(id: String, n: int = 1) -> Dictionary:
	return {"do": "counter_add", "id": id, "n": n}


func _cdefs(ids: Array) -> Dictionary:
	var out := {}
	for i in ids:
		out[String(i)] = {"max": 9}
	return out


# ---------------------------------------------------------------- 合并与回退

func _t_merge() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "real data merges without issues: %s" % [cfg.merge_issues])
	_check(BattleConfig.MOVE_KINDS.has("identity"), "MOVE_KINDS has identity")
	var pk: Dictionary = cfg.creature("pikachu")
	var s1: Dictionary = BattleUnit.stage_entry(pk, 2)
	var s2: Dictionary = BattleUnit.stage_entry(pk, 3)
	_check(String(pk.get("unite_role", "")) == "attacker" and String(pk.get("family_id", "")) == "pikachu", "creature unite_role / family_id")
	_check(String(s1.get("form_id", "")) == "pikachu" and String(s1.get("stance", "")) == "mobile_poke" and String(s1.get("move_style", "")) == "ranged", "stage 1 form / stance / move_style")
	_check(String(s1.get("identity_key", "")) == "electric_strafe_pressure" and String(s2.get("identity_key", "")) == "arc_storm_coverage", "identity keys per form")
	var derived: Dictionary = cfg.move("canon_thunder_shock@pikachu")
	# 调优数值以 identity 数据为准（#62 cd6a69a 把电击威力 8 → 10）：断言合并结果等于数据里的 move_tuning，而不是写死数值
	var pk_id: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/identity/pikachu.json"))
	var tuned_power := float(pk_id["forms"]["pikachu"]["move_tuning"]["canon_thunder_shock"]["power"]) if pk_id is Dictionary else -1.0
	_check(not derived.is_empty() and String(derived.get("base_id", "")) == "canon_thunder_shock" and is_equal_approx(float(derived["power"]), tuned_power) and String(derived.get("tuning_notes", "")) != "", "derived move with base_id, tuned power (%.1f) and notes" % tuned_power)
	_check(cfg.base_move_id("canon_thunder_shock@pikachu") == "canon_thunder_shock" and cfg.base_move_id("tackle") == "tackle" and cfg.base_move_id("x@y") == "x", "base_move_id")
	var u := BattleUnit.new()
	u.setup("t", "player", 0, "pikachu", pk)
	u.apply_stage(pk, 2)
	_check(u.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_quick_attack", "canon_thunder_shock"], "Pikachu keeps its tuned moves")
	_check(u.role == "attacker" and u.stance == "mobile_poke" and u.move_style == "ranged" and u.form_id == "pikachu" and is_equal_approx(u.action_interval_mult, 0.78), "unit identity fields stage 1")
	_check(u.signature_move_id == "canon_discharge" and u.partner_skill_id == "canon_electroweb", "signature / partner overridden")
	_check(float(u.ai_profile.get("strafe_bias", 0.0)) == 0.85 and float(u.ai_profile.get("kite_step_px", 0.0)) == 80.0 and float(u.ai_profile.get("react_min", -1.0)) >= 0.0, "ai_profile merged role -> stance -> form")
	_check(is_equal_approx(u.speed, float(pk["speed"]) * float(s1["speed_mult"]) * 1.1), "move_speed_multiplier applied")
	u.apply_stage(pk, 3)
	_check(u.role == "attacker" and u.stance == "skirmisher" and u.form_id == "raichu" and u.move_ids.has("canon_thunderbolt@raichu") and u.signature_move_id == "canon_thunder", "stage 2 recomputed")
	var pid: String = BattleConfig.identity_move_id("pikachu", "strafe_shot")
	_check(String(cfg.move(pid).get("kind", "")) == "identity" and pid == "identity:pikachu:strafe_shot", "pseudo move registered")
	_check(is_equal_approx(cfg.identity_limit("min_hit_icd", 0.0), 0.5) and is_equal_approx(cfg.identity_limit("untargetable_max", 0.0), 1.2), "limits merged from roles.json")
	_check(cfg.move_style("tank").has("guard_ally_weight") and cfg.section("roles").is_empty(), "roles section renamed to move_styles")
	# 回退：非法条目只记 issue，战斗照常
	var bad := _fam([])
	var f1: Dictionary = bad["forms"]["pikachu"]
	f1["stance"] = "no_such_stance"
	f1["identity_key"] = "missing_key"
	f1["moves"] = ["no_such_move", "tackle"]
	f1["stat_mult"] = {"hp": 2.0, "luck": 1.0}
	f1["move_tuning"] = {"canon_tackle": {"power": 1, "notes": "x"}, "canon_discharge": {"bogus": 1}}
	f1["action_interval_multiplier"] = 0.1
	var d: Dictionary = BattleConfig.load_default().data
	var hp_before := float(BattleUnit.stage_entry(d["creatures"]["pikachu"], 2)["hp_mult"])
	var notes: Array[String] = []
	var issues := BattleConfig.apply_identity(d, {"roles": IdentityData.roles(), "families": {"pikachu": bad, "not_a_family": {"role": "attacker"}}}, notes)
	var joined := " | ".join(issues)
	for needle in ["unknown stance", "identity_key 'missing_key'", "moves", "stat_mult.hp", "unknown stat_mult key", "not used by this form", "not tunable", "action_interval_multiplier", "unknown family"]:
		_check(joined.contains(needle), "issue recorded: %s" % needle)
	var st: Dictionary = BattleUnit.stage_entry(d["creatures"]["pikachu"], 2)
	_check(is_equal_approx(float(st["hp_mult"]), hp_before * 1.4) and is_equal_approx(float(st["action_interval_mult"]), 0.6), "out-of-range values clamped (stat_mult multiplies the stage multiplier)")
	var sim = BattleSim.new(BattleConfig.from_dict(d), 2)
	_steps(sim, 2.0)
	_check(sim.tick == 60 and not sim.units.is_empty(), "battle still runs with bad identity data")
	_check(BattleConfig.apply_identity(BattleConfig.load_default().data, {}).size() == 1, "missing identity bundle -> one issue, legacy roles")


# ---------------------------------------------------------------- 触发

func _t_hit() -> void:
	var rules := [
		_ru("a", "hit", [_counter("c")], {"trigger": {"moves": "basic"}, "icd": 0.0}),
		_ru("b", "hit", [_counter("q")], {"trigger": {"moves": ["quick_attack"]}}),
		_ru("s", "hit", [_counter("s")], {"trigger": {"moves": "signature"}}),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["c", "q", "s"]))}, func(d: Dictionary) -> void:
		d["moves"]["t_zero"] = {"kind": "projectile", "type": "normal", "power": 0, "range": 200, "windup": 0.1, "cooldown": 1.0, "status": "slow", "duration": 1.0, "projectile_speed": 300}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	sim.apply_hit(me, en, "thunder_shock")
	var evs: Array = sim.drain_events()
	var procs := _find(evs, "identity_proc", {"rule_id": "a"})
	_check(me.counter("c") == 1 and me.counter("q") == 0 and me.counter("s") == 0, "hit with basic move fires 'basic' rule only")
	if _check(procs.size() == 1, "one identity_proc"):
		var ev: Dictionary = procs[0]
		for f in PROC_FIELDS:
			_check(ev.has(f), "identity_proc has %s" % f)
		_check(String(ev["family"]) == "pikachu" and String(ev["form"]) == "pikachu" and String(ev["identity_key"]) == "fx" and String(ev["target_id"]) == en.id and ev["effects"] == ["counter_add"] and String(ev["trigger"]) == "hit", "identity_proc values")
	sim.apply_hit(me, en, "thunder_shock")
	_check(me.counter("c") == 1, "icd 0 is raised to limits.min_hit_icd (0.5 s)")
	_steps(sim, 0.5)
	sim.apply_hit(me, en, "thunder_shock")
	_check(me.counter("c") == 2, "fires again after the minimum ICD")
	sim.apply_hit(me, en, "quick_attack")
	_check(me.counter("q") == 1, "specific move id filter")
	sim.apply_hit(me, en, me.signature_move_id)
	_check(me.counter("s") == 1 and me.counter("c") == 2, "signature filter; signature is not 'basic'")
	_steps(sim, 0.6)
	sim.apply_hit(me, en, "t_zero")
	_check(me.counter("c") == 2, "power 0 hit (no damage) does not fire hit rules")
	_check(sim.identity.moves_match(sim, me, ["canon_thunder_shock"], "canon_thunder_shock@pikachu") and sim.identity.moves_match(sim, me, null, "x") \
		and not sim.identity.moves_match(sim, me, "partner", "thunder_shock") and sim.identity.moves_match(sim, me, "partner", me.partner_skill_id), "moves filter: base id / any / partner")


func _t_cast_kill_enter() -> void:
	var rules := [
		_ru("c", "cast", [_counter("cast")], {"trigger": {"moves": "any"}}),
		_ru("e", "enter", [_counter("enter")]),
		_ru("k", "kill", [{"do": "buff", "status": "haste", "duration": 3.0}]),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["cast", "enter"]))}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	_check(me.counter("enter") == 1, "enter fires once after the entering delay")
	me.target_id = en.id
	me.current_move_id = "thunder_shock"
	sim.resolve_attack(me)
	var evs: Array = sim.drain_events()
	_check(me.counter("cast") == 1 and _find(evs, "projectile_launched", {"unit_id": me.id}).size() == 1, "cast fires when the move resolves")
	en.hp = 1
	sim.apply_hit(me, en, "quick_attack")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "k", "trigger": "kill"}).size() == 1 and me.has_status("haste"), "kill fires and buffs haste")
	_check(is_equal_approx(sim.action_interval_multiplier(me), float(sim.config.status_def("haste")["action_interval_mult"])), "haste scales the shared action interval")


func _t_evolve() -> void:
	var counters := {"k": {"max": 9, "keep_on_evolve": true}, "d": {"max": 9}}
	var counters2 := {"k": {"max": 9}, "ev": {"max": 9}}
	var sim = _sim(_cfg({"pikachu": _fam([], counters, [_ru("ev", "evolve", [_counter("ev")])], counters2)}))
	var p := _pin(sim)
	var me = p[0]
	sim.identity.counter_change(sim, me, "k", 2, true)
	sim.identity.counter_change(sim, me, "d", 1, true)
	me.hp = me.max_hp - 37
	sim.evolve_unit(me)
	_check(me.form_id == "raichu" and me.identity_key == "fx2" and me.role == "attacker", "form fields recomputed, role fixed")
	_check(me.counter("k") == 2 and me.counter("d") == 0, "counters follow keep_on_evolve")
	_check(me.counter("ev") == 1, "evolve trigger fires after the stage change")
	_check(me.max_hp - me.hp == 37, "absolute lost HP kept (%d/%d)" % [me.hp, me.max_hp])
	# 真实数据：皮卡丘 stat_mult hp 0.95、杰尼龟三阶段
	var real = BattleConfig.load_default()
	_quiet(real.data)
	var rs = _sim(real, 4)
	var pk = rs.get_active_unit("player")
	rs.evolve_unit(pk)
	pk.hp = pk.max_hp - 41
	rs.identity.counter_change(rs, pk, "static", 2, true)
	rs.evolve_unit(pk)
	_check(pk.form_id == "raichu" and pk.max_hp - pk.hp == 41 and pk.counter("static") == 2, "real pikachu -> raichu keeps 41 lost HP and static stacks (%d/%d)" % [pk.hp, pk.max_hp])
	var sq = rs.units["player_1"]
	rs.swap_in("player", sq.id, false)
	_settle(rs)
	sq.hp = sq.max_hp - 25
	rs.evolve_unit(sq)
	_check(sq.max_hp - sq.hp == 25 and sq.form_id == "wartortle" and sq.stance == "guardian", "squirtle -> wartortle keeps 25 lost")
	sq.hp -= 10
	rs.evolve_unit(sq)
	_check(sq.max_hp - sq.hp == 35 and sq.form_id == "blastoise", "wartortle -> blastoise keeps 35 lost")


func _t_sig_windup_dash() -> void:
	var rules := [
		_ru("sh", "signature_hit", [_counter("sh")]),
		_ru("w", "enemy_windup", [{"do": "temp_stance", "id": "brace", "duration": 1.0}], {"trigger": {"radius": 400, "min_power": 5}}),
		_ru("w_hi", "enemy_windup", [_counter("hi")], {"trigger": {"radius": 400, "min_power": 1000}}),
		_ru("dh", "dash_end", [_counter("dh")], {"trigger": {"require": {"dash_hit": true}}}),
		_ru("dm", "dash_end", [_counter("dm")], {"trigger": {"require": {"dash_hit": false}}}),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["sh", "hi", "dh", "dm"]))}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	sim.start_signature(en, en.signature_move_id, me.position)
	_check(me.temp_stance() == "brace" and me.counter("hi") == 0, "enemy_windup within radius and min_power -> brace; high min_power filtered")
	sim.cancel_signature(en, "test")
	sim.set_unit_state(en, "idle", "")
	sim.start_signature(me, me.signature_move_id, en.position)
	var evs: Array = []
	for i in 90:
		sim.step()
		evs.append_array(sim.drain_events())
		if not _find(evs, "signature_resolved").is_empty():
			break
	_check(me.counter("sh") == 1, "signature_hit fires on the hit target")
	sim.identity.on_dash_end(sim, me, en, "quick_attack", true)
	_check(me.counter("dh") == 1 and me.counter("dm") == 0, "dash_end with dash_hit=true")
	sim.identity.on_dash_end(sim, me, en, "quick_attack", false)
	_check(me.counter("dm") == 1, "dash_end with dash_hit=false")


func _t_status_applied() -> void:
	var rules := [
		_ru("sa", "status_applied", [{"do": "apply_status", "status": "burn", "duration": 2.0, "to": "target"}], {"trigger": {"statuses": ["mark"]}}),
		_ru("sb", "status_applied", [_counter("b")], {"trigger": {"statuses": ["burn"]}}),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["b"]))}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	sim.apply_status(en, "mark", 2.0, me.id, "t")
	_check(en.has_status("burn"), "status_applied rule applied burn")
	_check(me.counter("b") == 0, "status applied by a rule does not trigger rules (no recursion)")
	_steps(sim, 0.6)
	sim.apply_status(en, "burn", 2.0, me.id, "t")
	_check(me.counter("b") == 1, "status filter matches a real application (refresh path)")
	sim.apply_status(me, "mark", 2.0, me.id, "t")
	_check(me.counter("b") == 1, "self / ally applications do not trigger status_applied")


func _t_damaged_reflect() -> void:
	var rules := [
		_ru("r", "damaged", [{"do": "reflect", "fraction": 0.3}]),
		_ru("h", "hit", [_counter("h")], {"trigger": {"moves": "any"}}),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["h"]))}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	var en_hp: int = en.hp
	var taken := sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	var back := _find(evs, "damage", {"target_id": en.id, "move_id": "identity:pikachu:r"})
	_check(taken > 0 and back.size() == 1 and int(back[0]["amount"]) == int(round(float(taken) * 0.3)) and bool(back[0].get("identity", false)), "reflect returns 30%% of the damage (%d -> %s)" % [taken, str(back)])
	_check(en.hp == en_hp - int(round(float(taken) * 0.3)), "attacker HP reduced by the reflect")
	_check(me.counter("h") == 0, "identity damage does not trigger hit rules (no recursion)")
	_check(_find(evs, "identity_proc", {"rule_id": "h"}).is_empty(), "no hit proc from the pseudo move")


func _t_ally_low() -> void:
	var rules := [_ru("al", "ally_low", [{"do": "shield", "to": "ally", "duration": 2.0, "reduction": 0.3}, {"do": "heal", "to": "ally", "pct": 0.05}], {"trigger": {"require": {"ally_hp_below": 0.5}}, "icd": 5.0})]
	var sim = _sim(_cfg({"pikachu": _fam(rules)}))
	var p := _pin(sim)
	var me = p[0]
	sim.rules.sides["player"]["pokeballs"] = 5
	sim.summon_partner("player", "player_1", 5.0)
	_settle(sim)
	var mate = sim.units["player_1"]
	mate.hp = int(mate.max_hp * 0.3)
	var evs: Array = []
	_steps(sim, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "al", "trigger": "ally_low"}).size() == 1, "ally_low fires within one check interval")
	_check(_find(evs, "shield_applied", {"unit_id": mate.id}).size() == 1 and _find(evs, "heal", {"unit_id": mate.id, "source_id": me.id}).size() == 1, "shield and heal go to the low ally")
	_steps(sim, 1.0, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "al"}).size() == 1, "icd respected")


func _t_periodic_moved() -> void:
	var rules := [
		_ru("pe", "periodic", [_counter("p")], {"trigger": {"interval": 1.0}}),
		_ru("mv", "moved", [_counter("m")], {"trigger": {"distance": 100}}),
	]
	var sim = _sim(_cfg({"pikachu": _fam(rules, _cdefs(["p", "m"]))}))
	var p := _pin(sim)
	var me = p[0]
	_steps(sim, 3.0)
	_check(me.counter("p") == 3, "periodic every interval (%d)" % me.counter("p"))
	_check(me.counter("m") == 0, "no movement -> no moved trigger")
	var x0: float = me.position.x - 150.0
	me.position.x = x0
	sim.step()
	_check(me.counter("m") == 0, "a single large jump is treated as a teleport")
	for i in 60:
		me.position.x = x0 + 5.0 * float(i + 1)
		sim.step()
	_check(me.counter("m") == 3, "moved fires every 100 px of movement (%d)" % me.counter("m"))
	me.position = Vector2(40, 40)
	sim.step()
	_check(me.counter("m") == 3, "teleport-sized jumps are not counted")


func _t_requires() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([], _cdefs(["c"]))}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	var idr = sim.identity
	var ctx := {"target": en}
	sim.apply_status(en, "slow", 3.0, me.id)
	_check(idr.requires_ok(sim, me, {"target_status": "slow"}, ctx) and not idr.requires_ok(sim, me, {"target_status": "burn"}, ctx), "target_status")
	_check(idr.requires_ok(sim, me, {"target_status_not": "burn"}, ctx) and not idr.requires_ok(sim, me, {"target_status_not": "slow"}, ctx), "target_status_not")
	sim.apply_status(en, "attack_down_1", 3.0, me.id)
	sim.apply_status(en, "attack_down_1", 3.0, me.id)
	_check(idr.requires_ok(sim, me, {"target_status_stacks": {"status": "attack_down_1", "min": 2}}, ctx) and not idr.requires_ok(sim, me, {"target_status_stacks": {"status": "attack_down_1", "min": 3}}, ctx), "target_status_stacks")
	sim.apply_status(me, "atk_up", 3.0, me.id)
	_check(idr.requires_ok(sim, me, {"self_status": "atk_up"}, ctx) and idr.requires_ok(sim, me, {"self_status_not": "slow"}, ctx), "self_status / self_status_not")
	idr.counter_change(sim, me, "c", 2, true)
	_check(idr.requires_ok(sim, me, {"counter": {"id": "c", "min": 2}}, ctx) and not idr.requires_ok(sim, me, {"counter": {"id": "c", "min": 3}}, ctx), "counter min")
	_check(idr.requires_ok(sim, me, {"counter_below": {"id": "c", "max": 3}}, ctx) and not idr.requires_ok(sim, me, {"counter_below": {"id": "c", "max": 2}}, ctx), "counter_below")
	en.hp = int(en.max_hp * 0.4)
	me.hp = int(me.max_hp * 0.6)
	_check(idr.requires_ok(sim, me, {"target_hp_below": 0.5}, ctx) and not idr.requires_ok(sim, me, {"target_hp_below": 0.3}, ctx) and idr.requires_ok(sim, me, {"target_hp_above": 0.3}, ctx), "target hp thresholds")
	_check(idr.requires_ok(sim, me, {"self_hp_below": 0.7}, ctx) and idr.requires_ok(sim, me, {"self_hp_above": 0.5}, ctx) and not idr.requires_ok(sim, me, {"self_hp_above": 0.7}, ctx), "self hp thresholds")
	var edge: float = me.position.distance_to(en.position) - me.radius - en.radius
	_check(idr.requires_ok(sim, me, {"distance_min": edge - 1.0, "distance_max": edge + 1.0}, ctx) and not idr.requires_ok(sim, me, {"distance_max": edge - 1.0}, ctx), "edge distance min / max")
	_check(idr.requires_ok(sim, me, {"dash_hit": true}, {"target": en, "dash_hit": true}) and not idr.requires_ok(sim, me, {"dash_hit": true}, ctx), "dash_hit")
	_check(idr.requires_ok(sim, me, {"target_is_active": true}, ctx), "target_is_active")
	_check(idr.requires_ok(sim, me, {"alone": true}, ctx) and not idr.requires_ok(sim, me, {"ally_present": true}, ctx), "alone / ally_present without partner")
	_check(idr.requires_ok(sim, me, {"stance_temp": ""}, ctx) and not idr.requires_ok(sim, me, {"stance_temp": "shell"}, ctx), "stance_temp")
	_check(idr.requires_ok(sim, me, {"self_is_partner": false}, ctx), "self_is_partner")
	_check(not idr.requires_ok(sim, me, {"no_such_key": 1}, ctx), "unknown require key never matches")
	_check(not idr.requires_ok(sim, me, {"target_status": "slow"}, {}), "target requirements fail without a target")


# ---------------------------------------------------------------- 效果

func _t_eff_damage() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([])}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	var evs := _fire(sim, me, [{"do": "bonus_damage", "power": 10}], {"target": en})
	var dmg := _find(evs, "damage", {"target_id": en.id, "move_id": "identity:pikachu:fx_test"})
	_check(dmg.size() == 1 and bool(dmg[0].get("identity", false)) and int(dmg[0]["amount"]) > 0, "bonus_damage to target via pseudo move")
	var capped := _find(_fire(sim, me, [{"do": "bonus_damage", "power": 999}], {"target": en}), "damage", {"target_id": en.id})
	var at_cap := _find(_fire(sim, me, [{"do": "bonus_damage", "power": 30}], {"target": en}), "damage", {"target_id": en.id})
	_check(capped.size() == 1 and at_cap.size() == 1 and int(capped[0]["amount"]) == int(at_cap[0]["amount"]), "bonus power capped at limits.bonus_power_max")
	var area := _find(_fire(sim, me, [{"do": "bonus_damage", "power": 5, "to": "area", "at": "self", "radius": 180}]), "damage", {"target_id": en.id})
	_check(area.size() == 1, "area bonus damage around self")
	var typed := _find(_fire(sim, me, [{"do": "bonus_damage", "power": 10, "type": "water"}], {"target": en}), "damage", {"target_id": en.id})
	_check(typed.size() == 1 and is_equal_approx(float(typed[0]["effectiveness"]), sim.config.type_damage_multiplier("water", en.type, en.secondary_type)), "effect type overrides the pseudo move type")
	# apply_status：target / self / area_enemy
	_fire(sim, me, [{"do": "apply_status", "status": "slow", "duration": 2.0, "to": "target"}, {"do": "apply_status", "status": "atk_up", "duration": 2.0, "to": "self"}], {"target": en})
	_check(en.has_status("slow") and me.has_status("atk_up"), "apply_status to target / self")
	_fire(sim, me, [{"do": "apply_status", "status": "mark", "duration": 2.0, "to": "area_enemy", "radius": 200}])
	_check(en.has_status("mark"), "apply_status area_enemy")
	_fire(sim, me, [{"do": "apply_status", "status": "no_such_status"}], {"target": en})
	_check(not en.has_status("no_such_status"), "unknown status ignored")
	# chain：2v2，从 b1 跳到 b2 和木桶，不回到 b1
	var cfg2 = _cfg({"pikachu": _fam([])})
	var s2 = _sim(cfg2, 3, BattleSim.default_match(cfg2, "2v2"))
	_freeze(s2)
	var a1 = s2.get_active_unit("a1")
	var b1 = s2.get_active_unit("b1")
	var b2 = s2.get_active_unit("b2")
	a1.position = Vector2(240, 450)
	b1.position = Vector2(240, 250)
	b2.position = Vector2(320, 250)
	for b in [b1, b2]:
		b.max_hp = 100000
		b.hp = 100000
	s2.barrels.append({"id": "barrel_t", "position": Vector2(160, 250), "hp": 40, "max_hp": 40, "state": "landed", "time_left": 0.0})
	var cev := _fire(s2, a1, [{"do": "chain", "count": 4, "radius": 150, "power": 10, "falloff": 0.5}], {"target": b1})
	var proc := _find(cev, "identity_proc")
	_check(_find(cev, "damage", {"target_id": b2.id}).size() == 1 and _find(cev, "barrel_damaged", {"barrel_id": "barrel_t"}).size() == 1, "chain hits the other enemy and the barrel")
	_check(_find(cev, "damage", {"target_id": b1.id}).is_empty(), "chain never returns to the first target")
	_check(proc.size() == 1 and (proc[0]["hops"] as Array).size() == 2, "hops listed in identity_proc (%s)" % [proc])


func _t_eff_motion() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([])}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	var evs := _fire(sim, me, [{"do": "knockback", "distance": 100, "duration": 0.2}], {"target": en})
	var kb := _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback", "source_id": me.id})
	_check(kb.size() == 1 and absf(float(kb[0]["distance"]) - 100.0) < 0.5, "knockback event")
	_check(sim.identity.is_displaced(en) and sim.identity.blocks_movement(en), "target displaced during the push")
	_steps(sim, 0.3)
	_check(absf(en.position.y - 150.0) < 1.0 and absf(en.position.x - 240.0) < 0.5 and not sim.identity.is_displaced(en), "pushed 100 px away along caster -> target (%s)" % [en.position])
	en.position = Vector2(240, 40)
	_fire(sim, me, [{"do": "knockback", "distance": 150, "duration": 0.0}], {"target": en})
	_check(en.position.y >= en.radius - 0.01 and en.position.y < 40.0, "clamped against the wall (%s)" % [en.position])
	en.position = Vector2(240, 250)
	en.state = "channeling"
	evs = _fire(sim, me, [{"do": "knockback", "distance": 100, "duration": 0.0}], {"target": en})
	_check(_find(evs, "knockback").is_empty() and en.position == Vector2(240, 250), "channeling units are not knocked back")
	sim.set_unit_state(en, "idle", "")
	# self_dash：被定身（速度 0）时不动；恢复速度后侧移
	evs = _fire(sim, me, [{"do": "self_dash", "dir": "strafe", "distance": 60, "duration": 0.2}], {"target": en})
	_check(_find(evs, "knockback").is_empty(), "rooted unit cannot self_dash")
	me.speed = 80.0
	var before: Vector2 = me.position
	evs = _fire(sim, me, [{"do": "self_dash", "dir": "strafe", "distance": 60, "duration": 0.2}], {"target": en})
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and _find(evs, "identity_proc")[0].has("to"), "self_dash event with destination")
	for i in 8:
		sim.identity._tick_motion(sim, me, sim.tick_delta)
	_check(absf(absf(me.position.x - before.x) - 60.0) < 1.0 and absf(me.position.y - before.y) < 0.5, "strafe moves perpendicular to the target line (%s -> %s)" % [before, me.position])
	me.position = Vector2(240, 380)
	_fire(sim, me, [{"do": "self_dash", "dir": "toward", "distance": 500, "duration": 0.0}], {"target": en})
	_check(absf(me.position.distance_to(en.position) - me.radius - en.radius - IdentityRules.CONTACT_GAP) < 1.0, "toward stops at contact")
	me.position = Vector2(240, 380)
	sim.apply_status(me, "stun", 1.0, en.id)
	evs = _fire(sim, me, [{"do": "self_dash", "dir": "away", "distance": 50, "duration": 0.0}, {"do": "blink", "to": "away", "distance": 50}], {"target": en})
	_check(me.position == Vector2(240, 380) and _find(evs, "blink").is_empty(), "stunned units cannot dash or blink")
	sim.remove_status(me, "stun", "test")
	# blink：away / behind_target / flank / line_of_fire
	evs = _fire(sim, me, [{"do": "blink", "to": "away", "distance": 100}], {"target": en})
	var bl := _find(evs, "blink", {"unit_id": me.id, "mode": "away"})
	_check(bl.size() == 1 and Vector2(bl[0]["from"]) == Vector2(240, 380) and absf(me.position.y - 480.0) < 0.5, "blink away (%s)" % [me.position])
	me.position = Vector2(240, 380)
	_fire(sim, me, [{"do": "blink", "to": "behind_target", "distance": 200}], {"target": en})
	_check(me.position.y < en.position.y and absf(me.position.distance_to(en.position) - me.radius - en.radius - IdentityRules.CONTACT_GAP) < 1.0, "blink behind the target")
	me.position = Vector2(240, 380)
	_fire(sim, me, [{"do": "blink", "to": "flank", "distance": 120}], {"target": en})
	_check(absf(me.position.y - en.position.y) < 1.0 and absf(absf(me.position.x - en.position.x) - 120.0) < 1.0, "blink to the target's flank (%s)" % [me.position])
	me.position = Vector2(240, 380)
	_fire(sim, me, [{"do": "blink", "to": "line_of_fire", "distance": 999}], {"target": en})
	_check(me.position.distance_to(Vector2(240, 380)) <= sim.identity.lim(sim, "blink_max") + 0.5, "blink distance capped")
	# grab：短眩晕并拉到身前
	me.position = Vector2(240, 380)
	en.position = Vector2(240, 250)
	en.status_immune.clear()
	evs = _fire(sim, me, [{"do": "grab", "duration": 0.6}], {"target": en})
	_check(en.has_status("stun") and absf(en.position.distance_to(me.position) - me.radius - en.radius - IdentityRules.CONTACT_GAP) < 1.0, "grab stuns and pulls in front")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1, "grab emits knockback(kind=grab)")
	sim.remove_status(en, "stun", "expired")
	evs = _fire(sim, me, [{"do": "grab", "duration": 0.6}], {"target": en})
	_check(not en.has_status("stun") and _find(evs, "knockback").is_empty(), "grab respects the stun immunity window")


func _t_eff_zones() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([])}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	var terrain_before: String = sim.terrain
	var evs := _fire(sim, me, [{"do": "zone", "id": "zap", "at": "target", "radius": 60, "duration": 0.9, "interval": 0.5, "affects": "enemy", "power": 6, "status": "slow", "status_duration": 1.0}], {"target": en})
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "zap"})
	_check(zs.size() == 1 and sim.zones.size() == 1 and Vector2(zs[0]["position"]) == en.position and String(zs[0]["affects"]) == "enemy", "zone_spawned at target")
	var z: Dictionary = sim.zones[0]
	for k in ["id", "owner", "side", "position", "radius", "time_left", "affects", "vfx"]:
		_check(z.has(k), "zone has %s" % k)
	var tick_evs: Array = []
	_steps(sim, 1.1, tick_evs)
	var hits := _find(tick_evs, "damage", {"target_id": en.id, "move_id": "identity:pikachu:fx_test"})
	_check(hits.size() == 2 and en.has_status("slow"), "zone pulses every interval (%d)" % hits.size())
	_check(_find(tick_evs, "zone_expired", {"reason": "expired"}).size() == 1 and sim.zones.is_empty(), "zone expires")
	_check(sim.terrain == terrain_before and _find(tick_evs, "terrain_changed").is_empty(), "zones never change terrain")
	me.hp = me.max_hp - 50
	_fire(sim, me, [{"do": "zone", "id": "tide", "at": "self", "radius": 60, "duration": 1.0, "interval": 0.5, "affects": "ally", "heal_pct": 0.05}])
	tick_evs = []
	me.position.x += 30.0
	_steps(sim, 0.2, tick_evs)
	_check(_find(tick_evs, "heal", {"unit_id": me.id, "move_id": "identity:pikachu:fx_test"}).size() == 1, "ally zone heals")
	_check(not sim.zones.is_empty() and Vector2(sim.zones[0]["position"]) == me.position, "'self' zones follow the owner")
	sim.zones.clear()
	for i in 4:
		evs = _fire(sim, me, [{"do": "zone", "id": "z%d" % i, "at": "trail", "radius": 40, "duration": 5.0}])
	_check(sim.zones.size() == 3 and _find(evs, "zone_expired", {"reason": "replaced", "def_id": "z0"}).size() == 1, "max_zones_per_unit replaces the oldest")
	sim.drain_events()
	sim.swap_in("player", "player_1", false)
	evs = sim.drain_events()
	_check(sim.zones.is_empty() and _find(evs, "zone_expired", {"reason": "owner_left"}).size() == 3, "owner leaving ends its zones")


func _t_eff_support() -> void:
	var counters := {"c": {"max": 9}, "dc": {"max": 5, "decay_seconds": 1.0}, "ds": {"max": 5, "decay_seconds": 1.0, "decay_step": true}}
	var sim = _sim(_cfg({"pikachu": _fam([], counters)}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 100000
	en.hp = 100000
	_fire(sim, me, [{"do": "shield", "to": "self", "duration": 2.0, "reduction": 0.3}])
	_check(me.has_shield() and is_equal_approx(me.shield_reduction, 0.3), "shield self")
	_fire(sim, me, [{"do": "shield", "to": "self", "duration": 2.0, "reduction": 0.95}])
	_check(is_equal_approx(me.shield_reduction, 0.6), "shield reduction capped at shield_reduction_max")
	me.hp = me.max_hp - 100
	var evs := _fire(sim, me, [{"do": "heal", "to": "self", "pct": 0.5}])
	var heal := _find(evs, "heal", {"unit_id": me.id})
	_check(heal.size() == 1 and int(heal[0]["amount"]) == int(round(float(me.max_hp) * 0.15)), "heal capped at heal_pct_max")
	_fire(sim, me, [{"do": "counter_set", "id": "c", "n": 5}])
	_check(me.counter("c") == 5, "counter_set")
	_fire(sim, me, [{"do": "counter_add", "id": "c", "n": 10}])
	_check(me.counter("c") == 9, "counter_add clamps to max")
	evs = _fire(sim, me, [{"do": "counter_consume", "id": "c", "n": 2, "per_stack_power": 5}], {"target": en})
	_check(me.counter("c") == 7 and _find(evs, "damage", {"target_id": en.id}).size() == 1, "counter_consume n + per_stack_power damage")
	_fire(sim, me, [{"do": "counter_consume", "id": "c"}])
	_check(me.counter("c") == 0 and not (me.identity_state["counters"] as Dictionary).has("c"), "counter_consume all")
	evs = _fire(sim, me, [{"do": "counter_consume", "id": "c", "per_stack_power": 5}], {"target": en})
	_check(_find(evs, "damage").is_empty(), "consuming an empty counter does nothing")
	_fire(sim, me, [{"do": "counter_add", "id": "dc", "n": 2}, {"do": "counter_add", "id": "ds", "n": 3}])
	_steps(sim, 1.05)
	_check(me.counter("dc") == 0 and me.counter("ds") == 2, "decay_seconds: full reset vs decay_step (%d / %d)" % [me.counter("dc"), me.counter("ds")])
	_steps(sim, 1.0)
	_check(me.counter("ds") == 1, "decay_step loses one stack per period")
	_fire(sim, me, [{"do": "buff", "status": "haste", "duration": 2.0}, {"do": "buff", "status": "no_such_status", "duration": 2.0}])
	_check(me.has_status("haste") and not me.has_status("no_such_status"), "buff applies defined statuses only")
	me.move_cooldowns["thunder_shock"] = 2.0
	_fire(sim, me, [{"do": "cooldown", "moves": "thunder_shock", "reduce": 1.5}])
	_check(is_equal_approx(float(me.move_cooldowns["thunder_shock"]), 0.5), "cooldown reduce")
	me.move_cooldowns["quick_attack"] = 5.0
	_fire(sim, me, [{"do": "cooldown", "moves": "basic", "reduce": 10.0}])
	_check(is_equal_approx(float(me.move_cooldowns["quick_attack"]), 2.0), "cooldown reduce capped at cooldown_reduce_max")
	_fire(sim, me, [{"do": "cooldown", "moves": "basic", "reset": true}])
	_check(float(me.move_cooldowns["quick_attack"]) == 0.0 and float(me.move_cooldowns["thunder_shock"]) == 0.0, "cooldown reset")
	_check(not me.move_ids.has(me.signature_move_id), "cooldown effect only touches basic moves (signature not in move_ids)")


func _t_eff_temp() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([])}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	var open_dmg: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	var evs := _fire(sim, me, [{"do": "temp_stance", "id": "shell", "duration": 1.0}])
	_check(me.temp_stance() == "shell" and sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "shell: no_attack + immobile from roles.json temp_stances")
	_check(_find(evs, "identity_proc").size() == 1 and String(me.identity_state["temp"]["id"]) == "shell", "temp written to identity_state.temp")
	var front: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	en.position = Vector2(240, 480)
	var back: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(front < open_dmg and absf(float(front) / float(open_dmg) - 0.45) < 0.1 and back == open_dmg, "front_arc: frontal hits reduced, flank / rear hits full (%d / %d / %d)" % [open_dmg, front, back])
	en.position = Vector2(240, 250)
	sim.step()
	_check(me.state == "idle", "AI idles while shelled")
	_steps(sim, 1.0)
	_check(me.temp_stance() == "", "temp stance expires")
	_fire(sim, me, [{"do": "temp_stance", "id": "custom", "duration": 0.5, "damage_taken_mult": 0.05}])
	_check(me.temp_stance() == "custom" and is_equal_approx(float(sim.identity.temp_flags(me)["damage_taken_mult"]), 0.3), "inline flags; damage_taken_mult floored at temp_damage_taken_min")
	_fire(sim, me, [{"do": "temp_stance", "id": "burrow", "duration": 3.0}])
	_check(me.temp_stance() == "burrow" and me.is_untargetable() and not me.is_targetable(), "burrow -> untargetable")
	_check(float(me.statuses["untargetable"]) <= sim.identity.lim(sim, "untargetable_max") + 0.0001, "untargetable capped at limits.untargetable_max")
	_check(sim.targetable_enemies("opponent").is_empty(), "enemies cannot target the burrowed unit")
	_steps(sim, 1.3)
	_check(me.is_targetable(), "targetable again after the cap")
	_fire(sim, me, [{"do": "temp_stance", "id": "burrow", "duration": 1.0}])
	_check(me.temp_stance() != "burrow" and me.is_targetable(), "untargetable immunity window blocks an immediate re-burrow")
	# 直接施加 untargetable 状态也受上限约束
	en.status_immune.clear()
	sim.apply_status(en, "untargetable", 10.0, en.id)
	_check(float(en.statuses.get("untargetable", 0.0)) <= 1.2001, "apply_status clamps untargetable duration")


func _t_redirect_caps() -> void:
	var sim = _sim(_cfg({"pikachu": _fam([])}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	sim.rules.sides["player"]["pokeballs"] = 5
	sim.summon_partner("player", "player_1", 5.0)
	_settle(sim)
	_freeze(sim)
	var mate = sim.units["player_1"]
	mate.position = me.position + Vector2(60, 0)
	mate.max_hp = 100000
	mate.hp = 100000
	me.max_hp = 100000
	me.hp = 100000
	_fire(sim, me, [{"do": "redirect", "fraction": 0.4, "duration": 3.0, "radius": 300}])
	var full: int = int(sim.compute_damage(en, mate, "scratch")["amount"])
	sim.apply_hit(en, mate, "scratch")
	var evs: Array = sim.drain_events()
	var to_me := _find(evs, "damage", {"target_id": me.id, "redirected_from": mate.id})
	var to_mate := _find(evs, "damage", {"target_id": mate.id})
	_check(to_me.size() == 1 and to_mate.size() == 1 and int(to_me[0]["amount"]) == int(round(float(full) * 0.4)) and int(to_me[0]["amount"]) + int(to_mate[0]["amount"]) == full, "redirect splits the hit (%d = %s + %s)" % [full, str(to_me), str(to_mate)])
	_fire(sim, me, [{"do": "redirect", "fraction": 0.9, "duration": 9.0, "radius": 300}])
	_check(is_equal_approx(float(me.identity_state["redirect"]["fraction"]), 0.5) and float(me.identity_state["redirect"]["t"]) <= 4.0, "redirect fraction / duration capped")
	# 伙伴：治疗 / 护盾 / 转伤 × support_mult 且不超过上限
	var cfg2 = _cfg({"pikachu": _fam([])}, func(d: Dictionary) -> void:
		d["teams"]["player"] = ["squirtle", "pikachu", "bulbasaur"]
		d["moves"]["t_big"] = {"kind": "melee", "type": "normal", "power": 400, "range": 999, "windup": 0.1, "cooldown": 1.0})
	var s2 = _sim(cfg2, 6)
	_pin(s2)
	var main = s2.get_active_unit("player")
	var foe = s2.get_active_unit("opponent")
	s2.rules.sides["player"]["pokeballs"] = 5
	s2.summon_partner("player", "player_1", 5.0)
	_settle(s2)
	_freeze(s2)
	var pk = s2.units["player_1"]
	pk.position = main.position + Vector2(60, 0)
	main.hp = 10
	var hev := _fire(s2, pk, [{"do": "heal", "to": "active_ally", "pct": 0.15}])
	var cap_amt := int(round(float(main.max_hp) * s2.identity.lim(s2, "partner_support_cap")))
	_check(_find(hev, "heal", {"unit_id": main.id}).size() == 1 and int(_find(hev, "heal", {"unit_id": main.id})[0]["amount"]) == cap_amt, "partner heal capped at partner_support_cap")
	_fire(s2, pk, [{"do": "shield", "to": "active_ally", "duration": 2.0, "reduction": 0.6}])
	_check(is_equal_approx(main.shield_reduction, minf(0.6 * s2.partner_mult("support_mult"), s2.identity.lim(s2, "partner_shield_cap"))), "partner shield x support_mult, capped (%.3f)" % main.shield_reduction)
	_fire(s2, pk, [{"do": "shield", "to": "self", "duration": 2.0, "reduction": 0.5}])
	_check(is_equal_approx(pk.shield_reduction, 0.5), "partner's own shield is not reduced")
	s2._clear_shield(main)
	main.hp = main.max_hp
	pk.max_hp = 100000
	pk.hp = 100000
	_fire(s2, pk, [{"do": "redirect", "fraction": 0.5, "duration": 3.0, "radius": 300}])
	s2.apply_hit(foe, main, "t_big")
	var rev: Array = s2.drain_events()
	var moved := _find(rev, "damage", {"target_id": pk.id, "redirected_from": main.id})
	_check(moved.size() == 1 and int(moved[0]["amount"]) <= cap_amt + 1, "partner redirect capped at partner_support_cap x protected max HP (%s, cap %d)" % [str(moved), cap_amt])
	# 伙伴的个性伤害 × 伙伴倍率，标记 by_partner
	foe.max_hp = 100000
	foe.hp = 100000
	var pdm := _find(_fire(s2, pk, [{"do": "bonus_damage", "power": 20}], {"target": foe}), "damage", {"target_id": foe.id})
	_check(pdm.size() == 1 and bool(pdm[0]["by_partner"]), "partner identity damage flagged by_partner")


func _t_spam() -> void:
	var rules := [_ru("h", "hit", [{"do": "bonus_damage", "power": 3}], {"trigger": {"moves": "any"}, "icd": 0.0})]
	var sim = _sim(_cfg({"pikachu": _fam(rules)}))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 1000000
	en.hp = 1000000
	var evs: Array = []
	for i in 60:
		sim.apply_hit(me, en, "thunder_shock")
		sim.step()
		evs.append_array(sim.drain_events())
	var procs := _find(evs, "identity_proc", {"rule_id": "h"})
	var pseudo := _find(evs, "damage", {"move_id": "identity:pikachu:h"})
	_check(procs.size() <= 5 and procs.size() >= 4, "60 hits in 2 s -> at most 1 proc / 0.5 s (%d)" % procs.size())
	_check(pseudo.size() == procs.size(), "each proc deals exactly one pseudo hit (no recursion)")
	# limits.min_hit_icd 由 roles.json 控制
	var lim := (IdentityData.roles().get("limits", {}) as Dictionary).duplicate()
	lim["min_hit_icd"] = 1.0
	var s2 = _sim(_cfg({"pikachu": _fam(rules)}, Callable(), {"limits": lim}))
	var p2 := _pin(s2)
	(p2[1]).max_hp = 1000000
	(p2[1]).hp = 1000000
	var e2: Array = []
	for i in 60:
		s2.apply_hit(p2[0], p2[1], "thunder_shock")
		s2.step()
		e2.append_array(s2.drain_events())
	_check(_find(e2, "identity_proc", {"rule_id": "h"}).size() <= 3, "min_hit_icd 1.0 from limits")


func _t_draw() -> void:
	var mutate := func(d: Dictionary) -> void:
		if (d["resources"] as Dictionary).has("draw"):
			(d["resources"]["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 1.4
			(d["resources"]["draw"] as Dictionary)["per_hit_cap"] = 0.35
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 2.0
		(d["cards"]["signature"] as Dictionary)["per_hit_cap"] = 0.5
		(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = [30.0, 30.0, 30.0]
	var sim = _sim(_cfg({"pikachu": _fam([])}, mutate))
	var p := _pin(sim)
	var me = p[0]
	var en = p[1]
	en.max_hp = 10000
	en.hp = 10000
	var st: Dictionary = sim.rules.sides["player"]
	st["draw_progress"] = 0.0
	me.signature_charge = 0.0
	_fire(sim, me, [{"do": "apply_status", "status": "mark", "duration": 2.0}, {"do": "counter_add", "id": "x"}], {"target": en})
	_check(float(st["draw_progress"]) == 0.0, "no-damage effects give no draw progress")
	var evs := _fire(sim, me, [{"do": "bonus_damage", "power": 20}], {"target": en})
	var dmg := _find(evs, "damage", {"target_id": en.id})
	# 行动改为常驻后没有 resources.draw，造成伤害不再推进抽牌进度
	var draws_on_damage: bool = (sim.config.section("resources") as Dictionary).has("draw")
	var expect := -1.0
	if not dmg.is_empty():
		expect = minf(0.35, float(dmg[0]["amount"]) / float(en.max_hp) * 1.4) if draws_on_damage else 0.0
	_check(not dmg.is_empty() and is_equal_approx(float(st["draw_progress"]), expect), "draw progress = actual damage / max HP (%.5f vs %.5f)" % [float(st["draw_progress"]), expect])
	_check(me.signature_charge == 0.0, "identity damage does not charge the signature")
	sim.apply_hit(me, en, "thunder_shock")
	_check(me.signature_charge > 0.0, "sanity: a normal hit does charge it")
	var before := float(st["draw_progress"])
	sim.apply_status(en, "protect", 1.0, en.id)
	evs = _fire(sim, me, [{"do": "bonus_damage", "power": 20}], {"target": en})
	_check(_find(evs, "protect_blocked", {"unit_id": en.id}).size() == 1 and float(st["draw_progress"]) == before, "blocked identity damage gives nothing")


func _t_snapshot() -> void:
	var rules := [
		_ru("tick", "periodic", [_counter("c")], {"trigger": {"interval": 0.5}}),
		_ru("field", "periodic", [{"do": "zone", "id": "f", "at": "target", "radius": 70, "duration": 2.5, "interval": 0.5, "power": 3}], {"trigger": {"interval": 1.0}}),
		_ru("brace_hit", "hit", [{"do": "temp_stance", "id": "brace", "duration": 0.6}], {"icd": 1.0}),
	]
	var mutate := func(d: Dictionary) -> void:
		d["teams"]["player"] = ["pikachu"]
		d["teams"]["opponent"] = ["squirtle"]
	var cfg = _cfg({"pikachu": _fam(rules, {"c": {"max": 9, "decay_seconds": 3.0}})}, mutate)
	var a = BattleSim.new(cfg, 5)
	var b = BattleSim.new(cfg, 5)
	for i in 120:
		a.step()
		b.step()
	a.drain_events()
	b.drain_events()
	_check(a.zones.size() > 0 and a.units["player_0"].counter("c") > 0, "mid-fight: zones and counters live (%d zones)" % a.zones.size())
	var snap: Dictionary = a.snapshot("player")
	_check(snap.has("zones") and snap["units"]["player_0"].has("identity_state") and snap["units"]["player_0"].has("stance") and snap["units"]["player_0"].has("move_style") \
		and String(snap["units"]["player_0"]["role"]) == "attacker", "snapshot fields")
	var wire := JSON.stringify(Serde.encode(snap), "", false, true)
	var back: Dictionary = Serde.decode(JSON.parse_string(wire))
	# 抹掉 b 的个性状态，证明 load_snapshot 完整恢复
	b.zones = []
	for uid in b.units:
		b.units[uid].identity_state = BattleUnit.empty_identity_state()
	b.load_snapshot(back)
	_check(b.zones.size() == a.zones.size() and _close(b.identity.zones_view(b), a.identity.zones_view(a)), "zones restored")
	_check(b.identity.next_zone_id == a.identity.next_zone_id, "zone id sequence restored")
	for uid in a.units:
		var sa: Dictionary = IdentityRules.normalize_state(a.units[uid].identity_state)
		var sb: Dictionary = IdentityRules.normalize_state(b.units[uid].identity_state)
		# JSON 的 17 位有效数字往返可能差最后一位（1e-16 量级），按容差比较
		_check(_close(sa, sb), "%s identity_state restored (%s vs %s)" % [uid, var_to_str(sa), var_to_str(sb)])
		_check(b.units[uid].role == a.units[uid].role and b.units[uid].stance == a.units[uid].stance and b.units[uid].move_style == a.units[uid].move_style, "%s role / stance / move_style restored" % uid)
	var la: Array = []
	var lb: Array = []
	for i in 150:
		a.step()
		b.step()
		for ev in a.drain_events():
			if not String(ev["type"]).begins_with("card_"):
				la.append(var_to_str(ev))
		for ev in b.drain_events():
			if not String(ev["type"]).begins_with("card_"):
				lb.append(var_to_str(ev))
	var first_diff := -1
	for i in mini(la.size(), lb.size()):
		if la[i] != lb[i]:
			first_diff = i
			break
	_check(la.size() == lb.size() and first_diff == -1, "continuing after load gives identical events (%d vs %d, first diff %d: %s | %s)" % [la.size(), lb.size(), first_diff,
		la[first_diff] if first_diff >= 0 else "", lb[first_diff] if first_diff >= 0 else ""])
	var procs := 0
	for line in la:
		if String(line).contains("identity_proc"):
			procs += 1
	_check(procs > 0, "identity procs happen after the reload (%d)" % procs)
	for uid in a.units:
		_check(a.units[uid].hp == b.units[uid].hp and a.units[uid].position.distance_to(b.units[uid].position) < 1e-6, "%s hp / position identical" % uid)


func _t_determinism() -> void:
	var cfg = BattleConfig.load_default()
	var logs: Array = []
	for run in 2:
		var sim = BattleSim.new(cfg, 9)
		sim.set_tactics_enabled("player", true)
		var log: Array = []
		while not sim.is_over and sim.elapsed < 45.0:
			sim.step()
			for ev in sim.drain_events():
				log.append(var_to_str(ev))
		logs.append(log)
	_check(logs[0] == logs[1] and (logs[0] as Array).size() > 100, "same seed -> same event log (1v1, %d events)" % (logs[0] as Array).size())
	var has_proc := false
	var has_dec := false
	for line in logs[0]:
		has_proc = has_proc or String(line).contains("\"identity_proc\"")
		has_dec = has_dec or String(line).contains("\"ai_decision\"")
	_check(has_proc and has_dec, "the log contains identity procs and AI decisions")
	var l2: Array = []
	for run in 2:
		var s2 = BattleSim.new(cfg, 11, {}, BattleSim.default_match(cfg, "2v2"))
		for side in s2.sides:
			s2.set_tactics(side, true)
		var log2: Array = []
		while not s2.is_over and s2.elapsed < 30.0:
			s2.step()
			for ev in s2.drain_events():
				log2.append(var_to_str(ev))
		l2.append(log2)
	_check(l2[0] == l2[1], "same seed -> same event log (2v2)")
	var s3 = BattleSim.new(cfg, 10)
	var l3: Array = []
	while not s3.is_over and s3.elapsed < 45.0:
		s3.step()
		for ev in s3.drain_events():
			l3.append(var_to_str(ev))
	_check(l3 != logs[0], "different seed -> different log")


func _t_role_decisions() -> void:
	var cfg = BattleConfig.load_default()
	var seen := {}
	var matches: Array = [
		{"mode": "1v1", "seats": [{"side": "player", "roster": ["pikachu", "weedle", "clefairy"]}, {"side": "opponent", "roster": ["charmander", "squirtle", "rattata"]}]},
		{"mode": "1v1", "seats": [{"side": "player", "roster": ["squirtle", "jigglypuff", "machop"]}, {"side": "opponent", "roster": ["bulbasaur", "pidgey", "mankey"]}]},
		{"mode": "1v1", "seats": [{"side": "player", "roster": ["clefairy", "charmander", "gastly"]}, {"side": "opponent", "roster": ["oddish", "geodude", "abra"]}]},
		{"mode": "2v2", "seats": [{"side": "a1", "roster": ["pikachu", "squirtle", "clefairy"]}, {"side": "a2", "roster": ["charmander", "weedle", "geodude"]},
			{"side": "b1", "roster": ["squirtle", "jigglypuff", "rattata"]}, {"side": "b2", "roster": ["bulbasaur", "machop", "oddish"]}]},
		{"mode": "2v2", "seats": [{"side": "a1", "roster": ["clefairy", "geodude", "pidgey"]}, {"side": "a2", "roster": ["mankey", "abra", "squirtle"]},
			{"side": "b1", "roster": ["charmander", "slowpoke", "doduo"]}, {"side": "b2", "roster": ["jigglypuff", "sandshrew", "pikachu"]}]},
	]
	var seed_n := 0
	for m in matches:
		for s in 3:
			seed_n += 1
			var sim = BattleSim.new(cfg, 100 + seed_n, {}, m)
			for side in sim.sides:
				sim.set_tactics(side, true)
			while not sim.is_over and sim.elapsed < 150.0:
				sim.step()
				for ev in sim.drain_events():
					if String(ev["type"]) == "ai_decision":
						var role := String(ev.get("role", ""))
						if not seen.has(role):
							seen[role] = {}
						(seen[role] as Dictionary)[String(ev["decision"])] = int((seen[role] as Dictionary).get(String(ev["decision"]), 0)) + 1
	print("  role decisions: %s" % str(seen))
	for role in RoleTactics.DECISIONS:
		_check(seen.has(role), "role %s emits ai_decision" % role)
		for dec in RoleTactics.DECISIONS[role]:
			_check(seen.has(role) and (seen[role] as Dictionary).has(dec), "%s decision %s observed" % [role, dec])
