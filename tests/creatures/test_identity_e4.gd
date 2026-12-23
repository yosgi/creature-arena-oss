extends SceneTree

# v7 批次 e4 内容测试：菊石兽、化石盔、化石翼龙、卡比兽、急冻鸟、闪电鸟、火焰鸟、迷你龙、超梦、梦幻 10 条进化线。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（保持距离、绕开状态、等待衰减 / CD、走出区域、用快招代替长前摇），进化带来可感知的玩法变化，
# 种子 1v1 对战中出现定位决策事件与个性 identity_proc；同时检查音效、特效 profile、文案与审计字段。
#   godot --headless --path . -s res://tests/creatures/test_identity_e4.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const FAMILIES := ["omanyte", "kabuto", "aerodactyl", "snorlax", "articuno", "zapdos", "moltres", "dratini", "mewtwo", "mew"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("omanyte_spiral_shell", _t_omanyte)
	_run("omastar_tentacle_snare", _t_omastar)
	_run("kabuto_shell_skitter", _t_kabuto)
	_run("kabutops_scythe_drain", _t_kabutops)
	_run("aerodactyl_sky_raid", _t_aerodactyl)
	_run("snorlax_heavy_slumber", _t_snorlax)
	_run("articuno_frozen_wings", _t_articuno)
	_run("zapdos_storm_herald", _t_zapdos)
	_run("moltres_blazing_wings", _t_moltres)
	_run("dratini_shed_skin", _t_dratini)
	_run("dragonair_aura_orbs", _t_dragonair)
	_run("dragonite_multiscale", _t_dragonite)
	_run("mewtwo_psystrike", _t_mewtwo)
	_run("mew_gene_play", _t_mew)
	_run("seeded_1v1_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_e4: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_e4: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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
	# 行动改为常驻后已没有 resources.draw；直接写会报错，整个 _cfg 失效（伤害浮动与暴击都回到默认值）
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


# 只保留被测单位的个性规则：对手 / 队友（其他批次的进化线，内容会变）不触发规则，避免干扰站位与数值。
func _mute(sim, keep) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		if u != keep:
			u.identity_key = ""


func _steps(sim, secs: float, sink: Array = []) -> void:
	for i in int(round(secs * float(sim.tick_rate))):
		sim.step()
		sink.append_array(sim.drain_events())


# 手动推着单位走 dist 像素（每 tick 12 像素，低于 moved 的瞬移阈值），返回期间事件。
func _walk(sim, u, dir: Vector2, dist: float) -> Array:
	var evs: Array = []
	var moved := 0.0
	while moved < dist - 0.01:
		var s := minf(12.0, dist - moved)
		u.position += dir.normalized() * s
		moved += s
		sim.step()
		evs.append_array(sim.drain_events())
	return evs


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


func _clear_icd(u) -> void:
	u.identity_state["icd"] = {}


# 让单位结算一次招式（前摇结束时的 resolve_attack）。
func _resolve(sim, u, move_id: String, target) -> void:
	u.current_move_id = move_id
	u.target_id = target.id
	sim.set_unit_state(u, "attacking", target.id)
	sim.resolve_attack(u)
	u.current_move_id = ""
	sim.set_unit_state(u, "idle", target.id)



func _procs(evs: Array, rule_id: String, unit_id: String) -> Array:
	return _find(evs, "identity_proc", {"rule_id": rule_id, "unit_id": unit_id})


# 位移类效果（self_dash / blink）在有效速度为 0 时不生效：触发瞬间给一点速度，随后恢复冻结。
func _with_speed(u, fn: Callable) -> void:
	u.speed = 95.0
	fn.call()
	u.speed = 0.0


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_e4.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_e4.md")
	var sound_bytes := {}
	for f in DirAccess.get_files_at("res://assets/audio/identity/"):
		if String(f).ends_with(".ogg") and not FAMILIES.has(String(f).get_basename()):
			sound_bytes[FileAccess.get_md5("res://assets/audio/identity/" + String(f))] = String(f)
	for f in DirAccess.get_files_at("res://assets/audio/"):
		if String(f).ends_with(".ogg"):
			sound_bytes[FileAccess.get_md5("res://assets/audio/" + String(f))] = String(f)
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "e4", "%s is batch e4" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var keys := {}
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_e4.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			keys[key] = true
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			for k in FORM_KEYS:
				var full := "identity.%s.%s" % [form_id, k]
				_check(en_t.has(full) and zh_t.has(full) and String(en_t[full]) != "" and String(zh_t[full]) != "", "text %s (en + zh_CN)" % full)
			if int(e["stage"]) > 1:
				_check(en_t.has("identity.%s.evolve" % form_id) and zh_t.has("identity.%s.evolve" % form_id), "text identity.%s.evolve" % form_id)
			_check(en_t.has("identity.%s.%s.name" % [fam_id, key]) and zh_t.has("identity.%s.%s.name" % [fam_id, key]), "identity name text for %s" % key)
			# 数值限幅（第 101–151 只的线不在 test_identity_data 的 44 线严格审计内，这里补查）
			for k in (e.get("stat_mult", {}) as Dictionary):
				var v := float(e["stat_mult"][k])
				_check(v >= 0.7 and v <= 1.4, "%s stat_mult.%s in [0.7, 1.4]" % [form_id, k])
			_check(float(e.get("action_interval_multiplier", 1.0)) >= 0.6 and float(e.get("action_interval_multiplier", 1.0)) <= 1.5, "%s action interval in range" % form_id)
			_check(float(e.get("move_speed_multiplier", 1.0)) >= 0.75 and float(e.get("move_speed_multiplier", 1.0)) <= 1.3, "%s move speed in range" % form_id)
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
			for r in (ident.get("rules", []) as Array):
				var rv := String((r as Dictionary).get("vfx", ""))
				_check(rv == "" or (fam.get("vfx_profiles", {}) as Dictionary).has(rv), "%s rule %s vfx %s defined" % [form_id, r["id"], rv])
			# 合并后的战斗单位：定位固定、形态字段、移动画像与两小技能
			var c: Dictionary = cfg.creature(fam_id)
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fam_id, c)
			u.apply_stage(c, int(e["stage"]))
			var ms := String(IdentityData.stance(String(e["stance"])).get("move_style", ""))
			_check(u.role == String(fam["role"]) and u.form_id == form_id and u.stance == String(e["stance"]) and u.identity_key == key and u.move_style == ms, "%s merged (role %s, stance %s, move_style %s)" % [form_id, u.role, u.stance, u.move_style])
			var damaging := false
			for mid in u.move_ids:
				damaging = damaging or float(cfg.move(String(mid)).get("power", 0.0)) > 0.0
			_check(u.move_ids.size() == 2 and damaging, "%s has a damaging basic move (%s)" % [form_id, u.move_ids])
		if forms.size() > 1:
			_check(keys.size() == forms.size(), "%s: every stage has its own identity (evolution changes the rules)" % fam_id)
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg extracted" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_e4.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not sound_bytes.has(md5), "%s.ogg is distinct from %s" % [fam_id, sound_bytes.get(md5, "")])
		sound_bytes[md5] = fam_id + ".ogg"
	_check(Loc.AREAS.has("identity_e4"), "Loc area identity_e4")


# ---------------------------------------------------------------- 菊石兽 → 多刺菊石兽

func _t_omanyte() -> void:
	var sim = _duel("omanyte", 1, "charmander", Vector2(240, 420), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "omanyte" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "spiral_shell", "omanyte identity fields")
	# 没缩壳时水枪只是普通消耗
	sim.apply_hit(me, en, "canon_water_gun")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "spiral_jet", me.id).is_empty() and _find(evs, "knockback").is_empty(), "no shell, no spiral jet")
	var open_mult: float = sim.damage_taken_mult(me, en)
	_resolve(sim, me, "canon_withdraw", en)
	evs = sim.drain_events()
	_check(_procs(evs, "shell_coil", me.id).size() == 1 and me.temp_stance() == "coil" and me.has_status("defense_up_1"), "Withdraw coils the shell (temp stance + Defense up)")
	_check(sim.damage_taken_mult(me, en) < open_mult - 0.3, "coiled: frontal hits are softened (%.2f < %.2f)" % [sim.damage_taken_mult(me, en), open_mult])
	_check(not sim.identity.blocks_movement(me), "the coil does not root it")
	_steps(sim, 0.1)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_water_gun")
	evs = sim.drain_events()
	var p := _procs(evs, "spiral_jet", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "spiral_jet" and String(p[0]["vfx"]) == "identity_omanyte" and String(p[0]["sfx"]) == "identity_omanyte", "spiral_jet proc with decision / vfx / sfx")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:omanyte:spiral_jet"}) > 0 and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "the coiled Water Gun hits harder and pushes the enemy back")
	# 反制：等缩壳结束（1.2 秒姿态，5 秒防御）再换血
	_steps(sim, 1.4)
	_check(me.temp_stance() == "" and is_equal_approx(sim.damage_taken_mult(me, en), open_mult), "the coil wears off quickly")
	_steps(sim, 4.0)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_water_gun")
	_check(_procs(sim.drain_events(), "spiral_jet", me.id).is_empty() and not me.has_status("defense_up_1"), "after Withdraw expires the shoves stop")
	# 没有触手：贴身打它不会被抓
	sim.apply_hit(en, me, "scratch")
	_check(_find(sim.drain_events(), "identity_proc").is_empty(), "omanyte has no tentacle snare (evolution adds it)")


func _t_omastar() -> void:
	var sim = _duel("omanyte", 2, "charmander", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "omastar" and me.stance == "guardian" and me.identity_key == "tentacle_snare", "omastar identity fields (start_stage 2)")
	me.max_hp = 100000
	me.hp = 100000
	var y0: float = en.position.y
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "tentacle_snare", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "tentacle_snare", "a close attacker triggers the tentacle snare")
	_check(en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1, "the attacker is grabbed (stun + pulled in)")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:omanyte:tentacle_snare"}) > 0, "and drilled by the beak")
	_steps(sim, 0.3)
	_check(en.position.y > y0, "pulled toward Omastar")
	# 反制：保持距离，触手够不到
	var s2 = _duel("omanyte", 2, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(e2, m2, "ember")
	_check(_procs(s2.drain_events(), "tentacle_snare", m2.id).is_empty() and not e2.has_status("stun"), "ranged attackers are never snared")
	# 进化后缩壳仍在，水之波动推开
	_resolve(s2, m2, "canon_withdraw", e2)
	s2.drain_events()
	s2.apply_hit(m2, e2, "canon_water_pulse")
	_check(_procs(s2.drain_events(), "spiral_jet", m2.id).size() == 1, "Water Pulse spiral jet while coiled")


# ---------------------------------------------------------------- 化石盔 → 镰刀盔

func _t_kabuto() -> void:
	var sim = _duel("kabuto", 1, "charmander", Vector2(240, 400), Vector2(240, 340))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "kabuto" and me.role == "speedster" and me.stance == "flanker" and me.move_style == "melee" and me.identity_key == "shell_skitter", "kabuto identity fields")
	var evs: Array = []
	_with_speed(me, func(): sim.apply_hit(me, en, "canon_scratch"))
	evs = sim.drain_events()
	_check(_procs(evs, "skitter", me.id).size() == 1 and me.counter("rake") == 1, "each Scratch adds a rake stack")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "and scuttles sideways")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_scratch")
	evs = sim.drain_events()
	_check(_procs(evs, "fossil_rake", me.id).is_empty() and me.counter("rake") == 2, "two claws: no rake yet")
	_steps(sim, 0.6)
	sim.drain_events()
	_with_speed(me, func(): sim.apply_hit(me, en, "canon_scratch"))
	evs = sim.drain_events()
	var p := _procs(evs, "fossil_rake", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "fossil_rake", "third claw: fossil_rake")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:kabuto:fossil_rake"}) > 0 and en.has_status("defense_down_1"), "rake: bonus damage and armor down")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() >= 1, "leaps away after the rake")
	# 反制：抓击之间后撤，化石爪层数清零
	var s2 = _duel("kabuto", 1, "charmander", Vector2(240, 400), Vector2(240, 340))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(m2, e2, "canon_scratch")
	_steps(s2, 0.6)
	s2.apply_hit(m2, e2, "canon_scratch")
	_steps(s2, 4.2)
	_check(m2.counter("rake") == 0, "a 4-second break clears the rake")
	s2.drain_events()
	s2.apply_hit(m2, e2, "canon_scratch")
	_check(_procs(s2.drain_events(), "fossil_rake", m2.id).is_empty(), "after the break the next claw starts over")
	# 变硬：近身打它会被反伤；不变硬或远程不反伤
	var s3 = _duel("kabuto", 1, "charmander", Vector2(240, 400), Vector2(240, 340))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	m3.max_hp = 100000
	m3.hp = 100000
	s3.apply_hit(e3, m3, "scratch")
	_check(_procs(s3.drain_events(), "hard_shell", m3.id).is_empty(), "no Harden, no reflection")
	_resolve(s3, m3, "canon_harden", e3)
	s3.drain_events()
	var hp0: int = e3.hp
	s3.apply_hit(e3, m3, "scratch")
	_check(_procs(s3.drain_events(), "hard_shell", m3.id).size() == 1 and e3.hp < hp0, "hardened shell reflects a close hit")
	e3.position = Vector2(240, 180)
	_steps(s3, 1.6)
	s3.drain_events()
	hp0 = e3.hp
	s3.apply_hit(e3, m3, "ember")
	_check(_procs(s3.drain_events(), "hard_shell", m3.id).is_empty() and e3.hp == hp0, "ranged hits are not reflected")


func _t_kabutops() -> void:
	var sim = _duel("kabuto", 2, "charmander", Vector2(240, 400), Vector2(240, 340))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "kabutops" and me.stance == "flanker" and me.identity_key == "scythe_drain", "kabutops identity fields")
	me.hp = int(me.max_hp * 0.5)
	# 目标没有破甲：只是普通一刀（直接走 on_hit，排除贝壳刃自身附带的降防）
	sim.identity.on_hit(sim, me, en, "canon_razor_shell", 10)
	_check(_procs(sim.drain_events(), "scythe_drain", me.id).is_empty(), "no armor crack, no drain")
	sim.apply_status(en, "defense_down_1", 3.0, me.id)
	sim.drain_events()
	var hp0: int = me.hp
	sim.apply_hit(me, en, "canon_razor_shell")
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "scythe_drain", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "scythe_drain", "scythe_drain on a cracked target")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:kabuto:scythe_drain"}) > 0 and me.hp > hp0, "bonus slash and the drain heals Kabutops (%d → %d)" % [hp0, me.hp])
	# 反制：脱离接触，破甲消失
	_steps(sim, 6.5)
	sim.drain_events()
	_check(not en.has_status("defense_down_1"), "the crack fades after a few seconds")
	sim.identity.on_hit(sim, me, en, "canon_razor_shell", 10)
	_check(_procs(sim.drain_events(), "scythe_drain", me.id).is_empty(), "uncracked again: no drain")
	# 剑舞冲刺（进化后的切入）
	var s2 = _duel("kabuto", 2, "charmander", Vector2(240, 460), Vector2(240, 200))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var y0: float = m2.position.y
	_with_speed(m2, func(): _resolve(s2, m2, "canon_swords_dance", e2))
	evs = s2.drain_events()
	_check(_procs(evs, "swift_swim", m2.id).size() == 1 and m2.has_status("haste") and m2.has_status("attack_up_2"), "Swords Dance: swift_swim haste")
	_steps(s2, 0.4)
	_check(m2.position.y < y0 - 100.0, "lunges at the target (%.0f → %.0f)" % [y0, m2.position.y])
	_check(_procs(evs, "skitter", m2.id).is_empty(), "kabutops no longer skitters (evolution swaps the loop)")


# ---------------------------------------------------------------- 化石翼龙

func _t_aerodactyl() -> void:
	var sim = _duel("aerodactyl", 1, "charmander", Vector2(240, 400), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "aerodactyl" and me.role == "speedster" and me.stance == "flanker" and me.identity_key == "sky_raid", "aerodactyl identity fields")
	# 没有俯冲时普通咬住没有加成
	sim.apply_hit(me, en, "canon_bite")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "dive_bite", me.id).is_empty() and not en.has_status("stun"), "plain Bite: no dive bonus")
	me.move_cooldowns["canon_agility"] = 9.0
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_bite")
	evs = sim.drain_events()
	_check(_procs(evs, "ancient_fang", me.id).size() == 1 and float(me.move_cooldowns["canon_agility"]) < 8.0, "each Bite shortens Agility (%.1f s left)" % float(me.move_cooldowns["canon_agility"]))
	# 高速移动 → 俯冲到目标背后
	_with_speed(me, func(): _resolve(sim, me, "canon_agility", en))
	evs = sim.drain_events()
	var p := _procs(evs, "sky_dive", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "sky_dive" and me.counter("dive") == 1 and me.has_status("haste"), "Agility: sky_dive (dive stack + haste)")
	var bl := _find(evs, "blink", {"unit_id": me.id})
	_check(bl.size() == 1 and me.position.y < en.position.y, "blinks behind the target (y %.0f < %.0f)" % [me.position.y, en.position.y])
	_steps(sim, 0.6)
	sim.drain_events()
	_with_speed(me, func(): sim.apply_hit(me, en, "canon_bite"))
	evs = sim.drain_events()
	p = _procs(evs, "dive_bite", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "dive_bite" and me.counter("dive") == 0, "the dive Bite cashes the stack")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:aerodactyl:dive_bite"}) > 0 and en.has_status("stun"), "dive Bite: bonus damage + flinch stun")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "and pulls back out")
	# 反制：躲开俯冲咬，2.5 秒后俯冲层数消失
	var s2 = _duel("aerodactyl", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	_with_speed(m2, func(): _resolve(s2, m2, "canon_agility", e2))
	_steps(s2, 2.8)
	_check(m2.counter("dive") == 0, "a dodged dive expires")
	s2.drain_events()
	s2.apply_hit(m2, e2, "canon_bite")
	_check(_procs(s2.drain_events(), "dive_bite", m2.id).is_empty() and not e2.has_status("stun"), "late Bite: no flinch")
	# 太远时俯冲够不到（瞬移上限 220）：高速移动只加速，不会出现在背后
	var s3 = _duel("aerodactyl", 1, "charmander", Vector2(240, 560), Vector2(240, 120))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	_with_speed(m3, func(): _resolve(s3, m3, "canon_agility", e3))
	var ev3: Array = s3.drain_events()
	_check(_procs(ev3, "sky_dive", m3.id).size() == 1 and _find(ev3, "blink", {"unit_id": m3.id}).is_empty() and m3.position.y > 500.0, "out of dive range: no teleport")


# ---------------------------------------------------------------- 卡比兽

func _t_snorlax() -> void:
	var sim = _duel("snorlax", 1, "charmander", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "snorlax" and me.role == "defender" and me.stance == "guardian" and me.identity_key == "heavy_slumber", "snorlax identity fields")
	var hp0: int = en.hp
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "belly_bounce", me.id).size() == 1 and en.hp < hp0 and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "melee hits bounce off the belly (reflect + knockback)")
	_check(_procs(evs, "rest", me.id).is_empty(), "healthy: no Rest")
	# 泰山压顶对麻痹目标追加重压
	sim.identity.on_hit(sim, me, en, "canon_body_slam", 10)
	_check(_procs(sim.drain_events(), "crushing_weight", me.id).is_empty(), "no paralysis, no crush")
	sim.apply_status(en, "paralysis", 2.0, me.id)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_body_slam")
	evs = sim.drain_events()
	_check(_procs(evs, "crushing_weight", me.id).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:snorlax:crushing_weight"}) > 0, "Body Slam crushes a paralyzed target")
	# 低血量：躺下睡觉回复
	var s2 = _duel("snorlax", 1, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.hp = int(m2.max_hp * 0.3)
	var low: int = m2.hp
	s2.apply_hit(e2, m2, "ember")
	evs = s2.drain_events()
	var p := _procs(evs, "rest", m2.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "rest" and m2.temp_stance() == "rest", "low HP: Snorlax lies down to Rest")
	_check(m2.hp > low - 30 and s2.identity.blocks_movement(m2), "Rest heals it and roots it in place")
	_check(_find(evs, "knockback", {"unit_id": e2.id}).is_empty(), "ranged attackers are not bounced")
	# 反制：睡觉时它不出手；之后很久不能再睡
	_steps(s2, 2.2)
	_check(m2.temp_stance() == "", "wakes up after 2 seconds")
	m2.hp = int(m2.max_hp * 0.3)
	s2.drain_events()
	s2.apply_hit(e2, m2, "ember")
	_check(_procs(s2.drain_events(), "rest", m2.id).is_empty(), "Rest is a once-per-fight window (long cooldown)")


# ---------------------------------------------------------------- 急冻鸟

func _t_articuno() -> void:
	var sim = _duel("articuno", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	var roost := _move(sim, me, "canon_roost")
	var icy_wind := _move(sim, me, "canon_icy_wind")
	_check(sim.config.base_move_id(icy_wind) == "canon_icy_wind", "Icy Wind uses the active form's move")
	_check(roost == "canon_roost@articuno" and float(sim.config.move(roost)["cooldown"]) > float(sim.config.move("canon_roost")["cooldown"]), "Roost slot with a slower, form-tuned cooldown")
	_check(me.form_id == "articuno" and me.role == "attacker" and me.stance == "artillery" and me.move_style == "ranged" and me.identity_key == "frozen_wings", "articuno identity fields")
	for i in 2:
		sim.apply_hit(me, en, icy_wind)
		_steps(sim, 0.6)
	var evs: Array = sim.drain_events()
	_check(me.counter("chill") == 2 and _procs(evs, "deep_freeze", me.id).is_empty(), "two Icy Winds: two chill, no freeze yet")
	en.status_immune.clear()
	sim.apply_hit(me, en, icy_wind)
	evs = sim.drain_events()
	var p := _procs(evs, "deep_freeze", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "deep_freeze" and me.counter("chill") == 0, "third Icy Wind: deep_freeze consumes the chill")
	_check(en.has_status("freeze") and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:articuno:deep_freeze"}) > 0, "the target freezes and takes bonus ice damage")
	_check(_find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "ice_patch"}).size() == 1, "an ice patch forms under the target")
	# 反制：停一拍，寒气逐层消退
	var s2 = _duel("articuno", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var second_icy_wind := _move(s2, m2, "canon_icy_wind")
	s2.apply_hit(m2, e2, second_icy_wind)
	_steps(s2, 0.6)
	s2.apply_hit(m2, e2, second_icy_wind)
	_steps(s2, 3.8)
	_check(m2.counter("chill") == 1, "chill decays one layer at a time (%d)" % m2.counter("chill"))
	s2.drain_events()
	s2.apply_hit(m2, e2, second_icy_wind)
	_check(_procs(s2.drain_events(), "deep_freeze", m2.id).is_empty() and not e2.has_status("freeze"), "dodging one Icy Wind in three prevents the freeze")
	# 滑翔：只躲大招前摇
	var s3 = _duel("articuno", 1, "charmander", Vector2(240, 400), Vector2(240, 300))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	s3.identity.on_windup(s3, e3, "t_weak")
	_check(_procs(s3.drain_events(), "frost_glide", m3.id).is_empty(), "quick weak moves don't trigger the glide")
	_with_speed(m3, func(): s3.identity.on_windup(s3, e3, "t_big"))
	evs = s3.drain_events()
	_check(_procs(evs, "frost_glide", m3.id).size() == 1 and _find(evs, "knockback", {"unit_id": m3.id, "kind": "self_dash"}).size() == 1, "glides away from a big wind-up")
	_with_speed(m3, func(): s3.identity.on_windup(s3, e3, "t_big"))
	_check(_procs(s3.drain_events(), "frost_glide", m3.id).is_empty(), "the glide has a long cooldown (bait it, then commit)")


# ---------------------------------------------------------------- 闪电鸟

func _t_zapdos() -> void:
	var sim = _duel("zapdos", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "zapdos" and me.role == "attacker" and me.stance == "mobile_poke" and me.identity_key == "storm_herald", "zapdos identity fields")
	var evs: Array = []
	_steps(sim, 9.0, evs)
	_check(_procs(evs, "thundercloud", me.id).is_empty(), "no cloud before 10 seconds")
	_steps(sim, 1.2, evs)
	var p := _procs(evs, "thundercloud", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "thundercloud", "a thundercloud every 10 seconds")
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "thundercloud"})
	_check(zs.size() == 1 and (zs[0]["position"] as Vector2).distance_to(en.position) < 1.0, "the cloud forms over the target")
	evs = []
	_steps(sim, 1.0, evs)
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:zapdos:thundercloud"}) > 0, "lightning strikes inside the cloud")
	# 反制：走出雷云
	en.position = Vector2(60, 60)
	evs = []
	_steps(sim, 1.2, evs)
	_check(_find(evs, "damage", {"target_id": en.id, "move_id": "identity:zapdos:thundercloud"}).is_empty(), "walking out of the cloud avoids it")
	# 静电：贴身者麻痹，远程不受影响
	var s2 = _duel("zapdos", 1, "charmander", Vector2(240, 400), Vector2(240, 340))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.max_hp = 100000
	m2.hp = 100000
	_with_speed(m2, func(): s2.apply_hit(e2, m2, "scratch"))
	evs = s2.drain_events()
	_check(_procs(evs, "static", m2.id).size() == 1 and e2.has_status("paralysis") and _find(evs, "knockback", {"unit_id": m2.id, "kind": "self_dash"}).size() == 1, "Static paralyzes a close attacker and Zapdos takes off")
	var s3 = _duel("zapdos", 1, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	s3.apply_hit(e3, m3, "ember")
	_check(_procs(s3.drain_events(), "static", m3.id).is_empty() and not e3.has_status("paralysis"), "ranged attackers avoid Static")


# ---------------------------------------------------------------- 火焰鸟

func _t_moltres() -> void:
	var sim = _duel("moltres", 1, "squirtle", Vector2(240, 460), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "moltres" and me.role == "attacker" and me.stance == "skirmisher" and me.identity_key == "blazing_wings", "moltres identity fields")
	sim.apply_hit(me, en, "canon_air_slash")
	_check(_procs(sim.drain_events(), "fan_the_flames", me.id).is_empty(), "no burn, no fanning")
	sim.apply_status(en, "burn", 3.0, me.id)
	sim.drain_events()
	_steps(sim, 0.1)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_air_slash")
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "fan_the_flames", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "fan_the_flames", "Air Slash fans a burning target")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:moltres:fan_the_flames"}) > 0 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "embers"}).size() == 1, "bonus fire damage and an ember patch")
	# 反制：灼烧结束 / 躲开火焰旋涡
	_steps(sim, 3.5)
	sim.drain_events()
	_check(not en.has_status("burn"), "the burn ran out")
	sim.apply_hit(me, en, "canon_air_slash")
	_check(_procs(sim.drain_events(), "fan_the_flames", me.id).is_empty(), "no burn again: no bonus")
	# 火焰之躯：贴身者被点燃，远程不会
	var s2 = _duel("moltres", 1, "charmander", Vector2(240, 400), Vector2(240, 340))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.max_hp = 100000
	m2.hp = 100000
	s2.apply_hit(e2, m2, "scratch")
	_check(_procs(s2.drain_events(), "flame_body", m2.id).size() == 1 and e2.has_status("burn"), "Flame Body burns a close attacker")
	var s3 = _duel("moltres", 1, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	s3.apply_hit(e3, m3, "ember")
	_check(_procs(s3.drain_events(), "flame_body", m3.id).is_empty() and not e3.has_status("burn"), "ranged attackers are not burned")


# ---------------------------------------------------------------- 迷你龙 → 哈克龙 → 快龙

func _t_dratini() -> void:
	var sim = _duel("dratini", 1, "charmander", Vector2(240, 420), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "dratini" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "shed_skin", "dratini identity fields")
	sim.apply_hit(en, me, "ember")
	_check(_procs(sim.drain_events(), "shed_skin", me.id).is_empty(), "healthy: no Shed Skin")
	me.hp = int(me.max_hp * 0.4)
	var low: int = me.hp
	sim.apply_hit(en, me, "ember")
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "shed_skin", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "shed_skin" and me.has_status("fortify"), "below half HP: sheds its skin (fortify)")
	_check(me.hp > low - 25, "and recovers some HP")
	_steps(sim, 1.0)
	sim.drain_events()
	sim.apply_hit(en, me, "ember")
	_check(_procs(sim.drain_events(), "shed_skin", me.id).is_empty(), "counter: Shed Skin has a long cooldown — burst after it")
	# 龙息缠绕麻痹目标
	sim.identity.on_hit(sim, me, en, "canon_dragon_breath", 10)
	_check(_procs(sim.drain_events(), "coil_breath", me.id).is_empty(), "no paralysis, no coil")
	sim.apply_status(en, "paralysis", 2.0, me.id)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_dragon_breath")
	evs = sim.drain_events()
	_check(_procs(evs, "coil_breath", me.id).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:dratini:coil_breath"}) > 0, "Dragon Breath coils a paralyzed target")


func _t_dragonair() -> void:
	var sim = _duel("dratini", 2, "charmander", Vector2(240, 420), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "dragonair" and me.identity_key == "aura_orbs", "dragonair identity fields (start_stage 2)")
	sim.identity.on_hit(sim, me, en, "canon_dragon_breath", 10)
	_check(_procs(sim.drain_events(), "weather_wind", me.id).is_empty(), "without Agility: no wind")
	_resolve(sim, me, "canon_agility", en)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "crystal_aura", me.id).size() == 1 and me.shield_time_left > 0.0 and me.has_status("speed_up_2"), "Agility raises the orb aura shield")
	sim.apply_hit(me, en, "canon_dragon_breath")
	evs = sim.drain_events()
	var p := _procs(evs, "weather_wind", me.id)
	_check(p.size() == 1 and _find(evs, "knockback", {"unit_id": en.id}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:dratini:weather_wind"}) > 0, "Dragon Breath at speed blows the target back")
	# 反制：等高速移动的窗口过去
	_steps(sim, 5.5)
	sim.drain_events()
	_check(not me.has_status("speed_up_2") and me.shield_time_left <= 0.0, "the aura and speed wear off")
	sim.identity.on_hit(sim, me, en, "canon_dragon_breath", 10)
	_check(_procs(sim.drain_events(), "weather_wind", me.id).is_empty(), "after the window: no wind")


func _t_dragonite() -> void:
	var sim = _duel("dratini", 3, "charmander", Vector2(240, 420), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "dragonite" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "multiscale", "dragonite identity fields (start_stage 3)")
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "multiscale", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "multiscale" and me.shield_time_left > 0.0, "at full HP the scales shield the first blow")
	# 反制：先磨掉满血状态
	var s2 = _duel("dratini", 3, "charmander", Vector2(240, 420), Vector2(240, 330))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.hp = int(m2.max_hp * 0.8)
	s2.apply_hit(e2, m2, "scratch")
	_check(_procs(s2.drain_events(), "multiscale", m2.id).is_empty() and m2.shield_time_left <= 0.0, "chipped below 85%: Multiscale is off")
	# 高速冲刺 + 加速龙爪
	var s3 = _duel("dratini", 3, "charmander", Vector2(240, 480), Vector2(240, 200))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	var y0: float = m3.position.y
	_with_speed(m3, func(): _resolve(s3, m3, "canon_agility", e3))
	evs = s3.drain_events()
	_check(_procs(evs, "dragon_rush", m3.id).size() == 1 and m3.has_status("haste"), "Agility: dragon_rush")
	_steps(s3, 0.45)
	_check(m3.position.y < y0 - 100.0, "rushes at the target (%.0f → %.0f)" % [y0, m3.position.y])
	s3.drain_events()
	s3.apply_hit(m3, e3, "canon_dragon_claw")
	evs = s3.drain_events()
	_check(_procs(evs, "rush_claw", m3.id).size() == 1 and _sum_damage(evs, {"target_id": e3.id, "move_id": "identity:dratini:rush_claw"}) > 0, "Dragon Claw during the rush hits harder")
	_check(_procs(evs, "weather_wind", m3.id).is_empty() and _procs(evs, "crystal_aura", m3.id).is_empty(), "dragonite trades the orb aura for the rush")


# ---------------------------------------------------------------- 超梦

func _t_mewtwo() -> void:
	var sim = _duel("mewtwo", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "mewtwo" and me.role == "attacker" and me.stance == "artillery" and me.identity_key == "psystrike", "mewtwo identity fields")
	for i in 2:
		sim.apply_hit(me, en, "canon_psyshock")
		_steps(sim, 0.6)
	var evs: Array = sim.drain_events()
	_check(me.counter("psy") == 2 and _procs(evs, "psystrike", me.id).is_empty(), "two Psyshocks store two psy charges")
	sim.apply_hit(me, en, "canon_psyshock")
	evs = sim.drain_events()
	var p := _procs(evs, "psystrike", me.id)
	_check(p.size() == 1 and String(p[0]["decision"]) == "psystrike" and me.counter("psy") == 0, "third Psyshock releases Psystrike")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:mewtwo:psystrike"}) > 0 and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "Psystrike: bonus damage and a shove")
	# 反制：在两次之间贴近 / 躲开，念力会消散
	var s2 = _duel("mewtwo", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(m2, e2, "canon_psyshock")
	_steps(s2, 0.6)
	s2.apply_hit(m2, e2, "canon_psyshock")
	_steps(s2, 4.2)
	_check(m2.counter("psy") == 0, "stored psy power fades after a 4-second gap")
	# 屏障：只对大招前摇张开，冷却很长
	var s3 = _duel("mewtwo", 1, "charmander", Vector2(240, 400), Vector2(240, 300))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	s3.identity.on_windup(s3, e3, "t_weak")
	_check(_procs(s3.drain_events(), "barrier", m3.id).is_empty() and m3.shield_time_left <= 0.0, "weak wind-ups don't raise the barrier")
	s3.identity.on_windup(s3, e3, "t_big")
	_check(_procs(s3.drain_events(), "barrier", m3.id).size() == 1 and m3.shield_time_left > 0.0, "a big wind-up raises the barrier")
	_steps(s3, 2.0)
	s3.drain_events()
	s3.identity.on_windup(s3, e3, "t_big")
	_check(_procs(s3.drain_events(), "barrier", m3.id).is_empty() and m3.shield_time_left <= 0.0, "baited barrier is on cooldown: commit now")


# ---------------------------------------------------------------- 梦幻

func _t_mew() -> void:
	var sim = _duel("mew", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "mew" and me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "gene_play", "mew identity fields")
	me.hp = int(me.max_hp * 0.5)
	var hp0: int = me.hp
	_resolve(sim, me, "canon_calm_mind", en)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "playful_aura", me.id).size() == 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "dew_aura"}).size() == 1, "Calm Mind spreads the dew aura")
	_steps(sim, 2.2)
	_check(me.hp > hp0, "the aura heals Mew while it stays inside (%d → %d)" % [hp0, me.hp])
	# 调皮瞬移：只躲大招前摇
	var s2 = _duel("mew", 1, "charmander", Vector2(240, 400), Vector2(240, 300))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, e2, "t_weak")
	_check(_procs(s2.drain_events(), "playful_dodge", m2.id).is_empty(), "quick weak moves can't be dodged")
	var pos0: Vector2 = m2.position
	_with_speed(m2, func(): s2.identity.on_windup(s2, e2, "t_big"))
	evs = s2.drain_events()
	_check(_procs(evs, "playful_dodge", m2.id).size() == 1 and _find(evs, "blink", {"unit_id": m2.id}).size() == 1 and m2.position.distance_to(pos0) > 40.0, "teleports aside from a big wind-up")
	# 2v2：同伴危险时给护盾（离开光环 / 拉开同伴是反制）
	var s3 = _sim(_cfg(), 5, _duo("mew", 1, "squirtle", "charmander", "bulbasaur"))
	_freeze(s3)
	var mw = s3.get_active_unit("a1")
	_mute(s3, mw)
	var ally = s3.get_active_unit("a2")
	_steps(s3, 1.0)
	_check(_procs(s3.drain_events(), "bubble_guard", mw.id).is_empty(), "healthy partner: no bubble")
	ally.hp = int(ally.max_hp * 0.3)
	evs = []
	_steps(s3, 0.7, evs)
	_check(_procs(evs, "bubble_guard", mw.id).size() == 1 and _find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1, "bubble_guard shields the low partner")


# ---------------------------------------------------------------- 种子对战

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := [["pikachu", 2], ["squirtle", 3], ["charmander", 3], ["bulbasaur", 3]]
	var need := {
		"omanyte": ["tentacle_snare", "spiral_jet", "shell_coil"],
		"kabuto": ["scythe_drain", "swift_swim"],
		"aerodactyl": ["sky_dive", "dive_bite"],
		"snorlax": ["belly_bounce", "crushing_weight", "rest"],
		"articuno": ["deep_freeze", "frost_glide"],
		"zapdos": ["thundercloud", "static"],
		"moltres": ["fan_the_flames", "flame_body"],
		"dratini": ["multiscale", "dragon_rush", "rush_claw"],
		"mewtwo": ["psystrike", "barrier"],
		"mew": ["playful_aura", "playful_dodge"],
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
						var k := String(ev.get("decision", ev["rule_id"]))
						procs[k] = int(procs.get(k, 0)) + 1
					elif t == "ai_decision" and String(ev.get("side", "")) == "player":
						ai[String(ev["decision"])] = int(ai.get(String(ev["decision"]), 0)) + 1
			if sim.is_over:
				ends += 1
		print("  %s: identity %s | ai %s" % [fid, str(procs), str(ai)])
		_check(ends == opps.size(), "%s: every seeded 1v1 ends before the 8-minute cap" % fid)
		var role_seen := false
		for d in ROLE_DECISIONS[role]:
			role_seen = role_seen or ai.has(d)
		_check(role_seen, "%s: %s role decision events in seeded battles (%s)" % [fid, role, str(ai.keys())])
		var any := false
		for d in need[fid]:
			any = any or procs.has(d)
		_check(any, "%s: signature identity_proc in seeded battles (%s)" % [fid, str(procs.keys())])
