extends SceneTree

# v7 批次 c 个性内容：可达鸭、猴怪、卡蒂狗、蚊香蝌蚪、凯西、腕力、喇叭芽、玛瑙水母、小拳石、小火马、呆呆兽。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（离开范围、等 CD、躲前摇、分散站位等），进化带来可感知的玩法变化；种子 1v1 对战中出现
# 各定位的决策事件与该线的 identity_proc；同时检查文案、音效、特效 profile、审计字段与招式可学关系。
#   godot --headless --path . -s res://tests/creatures/test_identity_c.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")

const FAMILIES := ["psyduck", "mankey", "growlithe", "poliwag", "abra", "machop", "bellsprout", "tentacool", "geodude", "ponyta", "slowpoke"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"], "speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"], "defender": ["hold_line", "guard_intercept"],
	"supporter": ["self_sustain", "support_assist"],
}

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("evolution_switches_identity", _t_evolve_all)
	_run("psyduck_headache_wave", _t_psyduck)
	_run("golduck_surge_and_cover", _t_golduck)
	_run("mankey_rage_counter", _t_mankey)
	_run("primeape_rampage", _t_primeape)
	_run("growlithe_howl_charge", _t_growlithe)
	_run("arcanine_flank_flare", _t_arcanine)
	_run("poliwag_bubble_harass", _t_poliwag)
	_run("poliwhirl_bubble_slam", _t_poliwhirl)
	_run("poliwrath_brawl_flow", _t_poliwrath)
	_run("abra_panic_teleport", _t_abra)
	_run("kadabra_spoon_sniper", _t_kadabra)
	_run("alakazam_foresight", _t_alakazam)
	_run("machop_combo_grab", _t_machop)
	_run("machoke_telegraph_throw", _t_machoke)
	_run("machamp_four_arm_lock", _t_machamp)
	_run("bellsprout_vine_snare", _t_bellsprout)
	_run("weepinbell_snare_pit", _t_weepinbell)
	_run("victreebel_exit_guard", _t_victreebel)
	_run("tentacool_tentacle_screen", _t_tentacool)
	_run("tentacruel_tentacle_net", _t_tentacruel)
	_run("geodude_boulder_crush", _t_geodude)
	_run("graveler_rolling_crush", _t_graveler)
	_run("golem_stone_front", _t_golem)
	_run("ponyta_flame_trail", _t_ponyta)
	_run("rapidash_blaze_lance", _t_rapidash)
	_run("slowpoke_delayed_payback", _t_slowpoke)
	_run("slowbro_shellder_anchor", _t_slowbro)
	_run("seeded_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_c: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_c: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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

func _cfg():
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
	return cfg


func _sim(rng_seed: int, p_match: Dictionary):
	var sim = BattleSim.new(_cfg(), rng_seed, {}, p_match)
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


func _duo(a1: String, stage: int) -> Dictionary:
	return {"mode": "2v2", "seats": [
		{"side": "a1", "roster": [a1], "start_stage": stage}, {"side": "a2", "roster": ["pikachu"]},
		{"side": "b1", "roster": ["charmander"]}, {"side": "b2", "roster": ["bulbasaur"]}]}


func _freeze(sim) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		u.base_speed = 0.0
		u.speed = 0.0
		u.action_cooldown = 1.0e6


# 1v1 脚本化场景：本方 family（start_stage）对 charmander；双方冻结。本方保留极小的速度（自身位移 / 瞬移要求
# 有效速度 > 0，但 AI 走位可以忽略），双方 HP 加厚。返回 [sim, me, en]。
func _duel(family: String, stage: int, me_pos: Vector2 = Vector2(240, 400), en_pos: Vector2 = Vector2(240, 330), opp: String = "charmander"):
	var sim = _sim(11, _match([family], [opp], stage, 1))
	_freeze(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 0.05
	me.position = me_pos
	en.position = en_pos
	me.facing = (en_pos - me_pos).normalized()
	en.facing = (me_pos - en_pos).normalized()
	en.max_hp = 100000
	en.hp = 100000
	me.max_hp = 100000
	me.hp = 100000
	sim.identity.reset_positions(sim)
	return [sim, me, en]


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


func _procs(evs: Array, rule: String, unit_id: String = "") -> Array:
	var f := {"rule_id": rule}
	if unit_id != "":
		f["unit_id"] = unit_id
	return _find(evs, "identity_proc", f)


func _move_of_kind(sim, u, kind: String) -> String:
	for m in u.move_ids:
		if String(sim.config.move(m).get("kind", "")) == kind:
			return m
	return ""


func _pid(family: String, rule: String) -> String:
	return BattleConfig.identity_move_id(family, rule)


# 预期的个性伤害（variance 0、无暴击时与实际结算一致）。
func _expect(sim, src, dst, family: String, rule: String, power: float, mtype: String) -> int:
	var over := {"power": power}
	if mtype != "":
		over["type"] = mtype
	return int(sim.compute_damage(src, dst, _pid(family, rule), src.is_partner, over)["amount"])


func _dmg_to(evs: Array, target_id: String, move_id: String) -> int:
	var total := 0
	for ev in _find(evs, "damage", {"target_id": target_id, "move_id": move_id}):
		total += int(ev["amount"])
	return total


# 敌人 en 用 scratch 打 me（触发 me 的 damaged 规则），返回事件。
func _hit_me(sim, en, me) -> Array:
	sim.apply_hit(en, me, "scratch")
	return sim.drain_events()


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon_moves: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json")) as Dictionary)["moves"]
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_c.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "identity_c en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_c.md")
	var seen_paths := {}
	var seen_md5 := {}
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "c", "%s batch c" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var prev_forms: Array = []
		for pair in order:
			var form_id: String = pair[1]
			prev_forms.append(form_id)
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_c.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			for k in FORM_KEYS:
				var full := "identity.%s.%s" % [form_id, k]
				_check(en_t.has(full) and zh_t.has(full), "text %s (en + zh_CN)" % full)
			if int(e["stage"]) > 1:
				_check(en_t.has("identity.%s.evolve" % form_id) and zh_t.has("identity.%s.evolve" % form_id), "text identity.%s.evolve" % form_id)
			_check(en_t.has("identity.%s.%s.name" % [fam_id, key]) and zh_t.has("identity.%s.%s.name" % [fam_id, key]), "identity name text for %s" % key)
			var picks: Array = (e.get("moves", []) as Array).duplicate()
			for f in ["signature", "partner_skill"]:
				if e.has(f):
					picks.append(String(e[f]))
			picks.append_array((e.get("move_tuning", {}) as Dictionary).keys())
			for mid in picks:
				if not String(mid).begins_with("canon_"):
					continue
				var learners: Dictionary = (canon_moves.get(String(mid), {}) as Dictionary).get("learners", {})
				var ok := false
				for pf in prev_forms:
					ok = ok or learners.has(pf)
				_check(ok, "%s can learn %s" % [form_id, mid])
			for mid in (e.get("move_tuning", {}) as Dictionary):
				_check(String((e["move_tuning"][mid] as Dictionary).get("notes", "")) != "", "%s tuning notes for %s" % [form_id, mid])
				_check(not cfg.move("%s@%s" % [mid, form_id]).is_empty(), "derived %s@%s registered" % [mid, form_id])
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
		# 每条线一个专属音效文件，路径与内容都不和其他线重复，并在 SOURCES_c.md 记录来源
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg present" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_c.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not seen_md5.has(md5), "%s.ogg is a distinct sound (not %s)" % [fam_id, seen_md5.get(md5, "")])
		seen_md5[md5] = fam_id
		for sid in (fam.get("sfx_sounds", {}) as Dictionary):
			var p := String(fam["sfx_sounds"][sid]["path"])
			_check(not seen_paths.has(p), "%s sound path %s not shared with another line" % [fam_id, p])
			seen_paths[p] = fam_id
	# 也不和其他批次已有的音效重复
	var d := DirAccess.open("res://assets/audio/identity")
	if d != null:
		for f in d.get_files():
			if not f.ends_with(".ogg") or FAMILIES.has(f.get_basename()):
				continue
			var md5b := FileAccess.get_md5("res://assets/audio/identity/" + f)
			_check(not seen_md5.has(md5b), "batch c sounds differ from %s" % f)


# 进化：形态、姿态、个性 id 改变，定位不变；keep_on_evolve 的计数保留。
func _t_evolve_all() -> void:
	for fam_id in FAMILIES:
		var sim = _sim(5, _match([fam_id], ["charmander"]))
		var u = sim.get_active_unit("player")
		var role: String = u.role
		var key0: String = u.identity_key
		var form0: String = u.form_id
		sim.evolve_unit(u)
		var evs: Array = sim.drain_events()
		_check(u.form_id != form0 and u.identity_key != key0 and u.role == role, "%s evolves %s → %s, identity %s → %s, role %s kept" % [fam_id, form0, u.form_id, key0, u.identity_key, role])
		_check(_find(evs, "evolved", {"unit_id": u.id, "identity_key": u.identity_key}).size() == 1, "%s evolved event carries the new identity" % fam_id)
	# 计数保留：可达鸭的头痛（keep_on_evolve）跨进化保留，卡蒂狗的冲锋（不保留）清零
	var s1 = _sim(5, _match(["psyduck"], ["charmander"]))
	var p = s1.get_active_unit("player")
	s1.identity.counter_change(s1, p, "headache", 2, true)
	s1.evolve_unit(p)
	_check(p.form_id == "golduck" and p.counter("headache") == 2, "headache stacks survive evolution (%d)" % p.counter("headache"))
	var s2 = _sim(5, _match(["growlithe"], ["charmander"]))
	var g = s2.get_active_unit("player")
	s2.identity.counter_change(s2, g, "charge", 1, true)
	s2.evolve_unit(g)
	_check(g.form_id == "arcanine" and g.counter("charge") == 0, "charge does not survive evolution")


# ---------------------------------------------------------------- 可达鸭线

func _t_psyduck() -> void:
	var r: Array = _duel("psyduck", 1)
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "psyduck" and me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "headache_wave", "psyduck identity fields")
	_check(me.partner_skill_id == "canon_light_screen", "psyduck partner is Light Screen")
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "headache_build", me.id).size() == 1 and me.counter("headache") == 1, "first hit: one headache stack")
	_steps(sim, 0.6)
	evs = _hit_me(sim, en, me)
	_check(me.counter("headache") == 2 and _procs(evs, "psy_wave").is_empty(), "second hit: two stacks, no wave yet")
	_steps(sim, 0.6)
	var want := _expect(sim, me, en, "psyduck", "psy_wave", 12, "psychic")
	evs = _hit_me(sim, en, me)
	var wave := _procs(evs, "psy_wave", me.id)
	_check(wave.size() == 1 and String(wave[0].get("decision", "")) == "psy_wave" and String(wave[0]["vfx"]) == "identity_psyduck" and String(wave[0]["sfx"]) == "identity_psyduck", "third hit releases the psychic wave (decision / vfx / sfx)")
	_check(_dmg_to(evs, en.id, _pid("psyduck", "psy_wave")) == want and want > 0, "wave damage = power 12 psychic (%d)" % want)
	_check(en.has_status("attack_down_1") and me.counter("headache") == 0, "wave lowers the enemy's Attack and resets the headache")
	# 反制：精神波后抱头发呆——不能行动、受到更多伤害
	_check(me.temp_stance() == "headache_daze" and sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "psyduck is dazed after the wave")
	var dazed: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_steps(sim, 0.9)
	var normal: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(dazed > normal and me.temp_stance() == "", "punish window: more damage during the daze (%d > %d), then it ends" % [dazed, normal])
	# 反制：远离精神波（分散站位）不受影响；短促进攻后撤，头痛 6 秒后消退
	var r2: Array = _duel("psyduck", 1, Vector2(240, 450), Vector2(240, 250))
	var s2 = r2[0]
	var me2 = r2[1]
	var en2 = r2[2]
	s2.identity.counter_change(s2, me2, "headache", 2, true)
	var e2 := _hit_me(s2, en2, me2)
	_check(_procs(e2, "psy_wave").size() == 1 and _dmg_to(e2, en2.id, _pid("psyduck", "psy_wave")) == 0 and not en2.has_status("attack_down_1"), "enemy outside 140 px is untouched by the wave")
	var r3: Array = _duel("psyduck", 1)
	var s3 = r3[0]
	var me3 = r3[1]
	var en3 = r3[2]
	_hit_me(s3, en3, me3)
	_steps(s3, 0.6)
	_hit_me(s3, en3, me3)
	_steps(s3, 6.3)
	_check(me3.counter("headache") == 0, "headache fades after 6 s without being hit")
	var e3 := _hit_me(s3, en3, me3)
	_check(_procs(e3, "psy_wave").is_empty(), "no wave after the headache faded")


func _t_golduck() -> void:
	# 进化：精神波范围 175（可达鸭 140）、附带自疗、停顿更短
	var r: Array = _duel("psyduck", 2, Vector2(240, 450), Vector2(240, 290))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "golduck" and me.identity_key == "psy_surge_cover" and me.role == "supporter", "golduck identity fields")
	me.hp = 50000
	sim.identity.counter_change(sim, me, "headache", 2, true)
	var want := _expect(sim, me, en, "psyduck", "psy_surge", 10, "psychic")
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "psy_surge", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("psyduck", "psy_surge")) == want and en.has_status("attack_down_1"), "golduck's surge reaches an enemy 160 px away (%d dmg)" % want)
	_check(_find(evs, "heal", {"unit_id": me.id}).size() == 1, "surge heals golduck")
	_check(me.temp_stance() == "headache_daze" and float(me.identity_state["temp"]["t"]) <= 0.41, "shorter daze (%.2f s)" % float(me.identity_state["temp"].get("t", 0.0)))
	# 同样站位的可达鸭够不到
	var r2: Array = _duel("psyduck", 1, Vector2(240, 450), Vector2(240, 290))
	var s2 = r2[0]
	s2.identity.counter_change(s2, r2[1], "headache", 2, true)
	var e2 := _hit_me(s2, r2[2], r2[1])
	_check(_dmg_to(e2, r2[2].id, _pid("psyduck", "psy_wave")) == 0, "psyduck's smaller wave misses at the same distance")
	# 覆盖：队友危险时给队友护盾并积累头痛
	var s3 = _sim(9, _duo("psyduck", 2))
	_freeze(s3)
	var gd = s3.get_active_unit("a1")
	var ally = s3.get_active_unit("a2")
	gd.position = Vector2(200, 420)
	ally.position = Vector2(280, 420)
	ally.hp = int(ally.max_hp * 0.4)
	var e3: Array = []
	_steps(s3, 0.6, e3)
	_check(_procs(e3, "calm_cover", gd.id).size() == 1 and _find(e3, "shield_applied", {"unit_id": ally.id}).size() == 1 and gd.counter("headache") == 1, "calm_cover shields the low ally and adds a headache stack")


# ---------------------------------------------------------------- 猴怪线

func _t_mankey() -> void:
	var r: Array = _duel("mankey", 1)
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "mankey" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "rage_counter", "mankey identity fields")
	var kick := _move_of_kind(sim, me, "melee")
	_check(kick == "canon_low_kick@mankey", "tuned Low Kick")
	_hit_me(sim, en, me)
	_steps(sim, 0.6)
	_hit_me(sim, en, me)
	_check(me.counter("rage") == 2, "two hits taken → two rage")
	var want := _expect(sim, me, en, "mankey", "rage_punch", 10, "")
	sim.apply_hit(me, en, kick)
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "rage_punch", me.id)
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "rage_punch", "rage_punch proc")
	_check(_dmg_to(evs, en.id, _pid("mankey", "rage_punch")) == want and want > 0 and me.counter("rage") == 0, "rage spent: 2 × 5 power bonus (%d)" % want)
	_check(me.has_status("haste") and sim.action_interval_multiplier(me) < me.action_interval_mult, "rage punch hastes its next actions")
	# 反制：不再喂伤害，怒气 3 秒后消退
	var r2: Array = _duel("mankey", 1)
	var s2 = r2[0]
	_hit_me(s2, r2[2], r2[1])
	_steps(s2, 0.6)
	_hit_me(s2, r2[2], r2[1])
	_steps(s2, 3.2)
	_check(r2[1].counter("rage") == 0, "rage fades when the enemy stops feeding it hits")
	s2.apply_hit(r2[1], r2[2], kick)
	_check(_procs(s2.drain_events(), "rage_punch").is_empty(), "no rage punch after the rage faded")


func _t_primeape() -> void:
	var r: Array = _duel("mankey", 2, Vector2(240, 420), Vector2(240, 280))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "primeape" and me.identity_key == "rampage_fury" and me.signature_move_id == "canon_rage_fist", "primeape identity fields")
	# 血量健康时不暴走
	_hit_me(sim, en, me)
	_steps(sim, 0.6)
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "rampage").is_empty() and me.counter("rage") == 2, "no rampage above 60% HP")
	# 受伤后：增攻、减伤姿态、向前猛扑，怒气留 2 层接怒拳
	me.hp = 40000
	_steps(sim, 0.6)
	var y0: float = me.position.y
	evs = _hit_me(sim, en, me)
	var p := _procs(evs, "rampage", me.id)
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "rampage", "rampage when hurt and angry")
	_check(me.has_status("atk_up") and me.temp_stance() == "rampage" and me.counter("rage") == 2, "rampage: Attack up, rampage stance, rage kept at 2")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "rampage lunges forward")
	_steps(sim, 0.4)
	_check(me.position.y < y0 - 60.0, "primeape moved toward the enemy (%.0f → %.0f)" % [y0, me.position.y])
	_check(sim.identity.damage_taken_mult(me, en) < 1.0, "rampage reduces damage taken")
	# 愤怒之拳消耗怒气
	sim.identity.counter_change(sim, me, "rage", 3, true)
	var want := _expect(sim, me, en, "mankey", "rage_fist_payoff", 18, "")
	sim.identity.on_signature_hit(sim, me, en, me.signature_move_id)
	evs = sim.drain_events()
	_check(_procs(evs, "rage_fist_payoff").size() == 1 and _dmg_to(evs, en.id, _pid("mankey", "rage_fist_payoff")) == want and me.counter("rage") == 0, "Rage Fist cashes in 3 rage (%d)" % want)
	# 反制：控制住它——眩晕中暴走无法猛扑
	var r2: Array = _duel("mankey", 2)
	var s2 = r2[0]
	var m2 = r2[1]
	m2.hp = 40000
	s2.apply_status(m2, "stun", 1.0, r2[2].id)
	s2.identity.counter_change(s2, m2, "rage", 1, true)
	var p0: Vector2 = m2.position
	var e2 := _hit_me(s2, r2[2], m2)
	_check(_procs(e2, "rampage").size() == 1 and _find(e2, "knockback", {"unit_id": m2.id}).is_empty(), "stunned primeape cannot lunge")
	_steps(s2, 0.3)
	_check(m2.position.distance_to(p0) < 1.0, "control stops the burst movement")


# ---------------------------------------------------------------- 卡蒂狗线

func _t_growlithe() -> void:
	var r: Array = _duel("growlithe", 1, Vector2(240, 420), Vector2(240, 260))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "growlithe" and me.role == "all_rounder" and me.stance == "charger" and me.identity_key == "howl_charge_burn", "growlithe identity fields")
	var howl := ""
	for m in me.move_ids:
		if sim.config.base_move_id(m) == "canon_howl":
			howl = m
	_check(howl == "canon_howl@growlithe" and float(sim.config.move(howl).get("action_start_interval", 9.0)) < 2.0, "tuned Howl with a short follow-up interval")
	me.target_id = en.id
	sim.identity.on_cast(sim, me, howl)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "howl_charge", me.id).size() == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and me.counter("charge") == 1, "Howl starts a straight charge")
	_steps(sim, 0.45)
	var edge: float = me.position.distance_to(en.position) - me.radius - en.radius
	_check(edge < 48.0, "the charge reaches biting range (edge %.0f)" % edge)
	var fang := _move_of_kind(sim, me, "melee")
	var want := _expect(sim, me, en, "growlithe", "charge_fang", 8, "fire")
	sim.apply_hit(me, en, fang)
	evs = sim.drain_events()
	_check(_procs(evs, "charge_fang", me.id).size() == 1 and en.has_status("burn") and me.counter("charge") == 0, "charged bite burns")
	_check(_dmg_to(evs, en.id, _pid("growlithe", "charge_fang")) == want and want > 0, "charged bite bonus = power 8 fire (%d)" % want)
	# 普通的一口不灼烧
	_steps(sim, 1.2)
	en.status_immune.clear()
	sim.remove_status(en, "burn", "test")
	sim.drain_events()
	sim.apply_hit(me, en, fang)
	_check(_procs(sim.drain_events(), "charge_fang").is_empty() and not en.has_status("burn"), "a bite without a charge does not burn")
	# 反制 1：横向躲开冲锋——冲锋落空、冲锋层数过期，之后的一口不灼烧
	var r2: Array = _duel("growlithe", 1, Vector2(240, 420), Vector2(240, 260))
	var s2 = r2[0]
	var g2 = r2[1]
	var e2u = r2[2]
	g2.target_id = e2u.id
	s2.identity.on_cast(s2, g2, howl)
	s2.drain_events()
	e2u.position = Vector2(420, 260)
	_steps(s2, 0.45)
	var edge2: float = g2.position.distance_to(e2u.position) - g2.radius - e2u.radius
	_check(edge2 > 100.0, "sidestepped charge ends far from the target (edge %.0f)" % edge2)
	_steps(s2, 2.0)
	_check(g2.counter("charge") == 0, "charge expires before the bite can land")
	s2.apply_hit(g2, e2u, fang)
	_check(_procs(s2.drain_events(), "charge_fang").is_empty() and not e2u.has_status("burn"), "late bite: no burn")
	# 反制 2：长嚎冷却期内再嚎叫也不会冲锋
	s2.identity.on_cast(s2, g2, howl)
	_check(_procs(s2.drain_events(), "howl_charge").is_empty(), "no second charge during the cooldown")


func _t_arcanine() -> void:
	var r: Array = _duel("growlithe", 2, Vector2(240, 460), Vector2(240, 240))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "arcanine" and me.identity_key == "flank_flare", "arcanine identity fields")
	var howl := ""
	for m in me.move_ids:
		if sim.config.base_move_id(m) == "canon_howl":
			howl = m
	me.target_id = en.id
	var y0: float = me.position.y
	sim.identity.on_cast(sim, me, howl)
	sim.drain_events()
	_steps(sim, 0.45)
	_check(y0 - me.position.y > 150.0, "arcanine's charge is longer (%.0f px)" % (y0 - me.position.y))
	var strike := _move_of_kind(sim, me, "melee")
	_check(strike == "canon_extreme_speed@arcanine", "tuned Extreme Speed")
	var x0: float = me.position.x
	sim.apply_hit(me, en, strike)
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "flare_switch", me.id)
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "flank_switch" and en.has_status("burn"), "burning bite + flank switch")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "side-step after the bite")
	_steps(sim, 0.35)
	_check(absf(me.position.x - x0) > 60.0, "arcanine moved to the flank (%.0f px)" % absf(me.position.x - x0))
	# 进化后多出的冲锋来源：跑动 320 px 也会蓄好下一口
	var r2: Array = _duel("growlithe", 2, Vector2(60, 300), Vector2(420, 60))
	var s2 = r2[0]
	var a2 = r2[1]
	var evs2: Array = []
	for i in 30:
		a2.position += Vector2(12, 0)
		s2.step()
		evs2.append_array(s2.drain_events())
	_check(_procs(evs2, "run_up", a2.id).size() == 1 and a2.counter("charge") == 1, "running builds a charge")
	# 卡蒂狗没有跑动蓄力
	var r3: Array = _duel("growlithe", 1, Vector2(60, 300), Vector2(420, 60))
	var s3 = r3[0]
	var g3 = r3[1]
	for i in 30:
		g3.position += Vector2(12, 0)
		s3.step()
	_check(g3.counter("charge") == 0, "growlithe does not charge by running")


# ---------------------------------------------------------------- 蚊香蝌蚪线

func _t_poliwag() -> void:
	var r: Array = _duel("poliwag", 1, Vector2(240, 450), Vector2(240, 250))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "poliwag" and me.role == "all_rounder" and me.stance == "skirmisher" and me.move_style == "ranged" and me.identity_key == "bubble_harass", "poliwag identity fields")
	var bubble := _move_of_kind(sim, me, "projectile")
	var y0: float = me.position.y
	sim.apply_hit(me, en, bubble)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "bubble_kite", me.id).size() == 1 and en.has_status("slow") and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "ranged bubble hit slows and hops back")
	_steps(sim, 0.3)
	_check(me.position.y > y0 + 30.0, "poliwag hopped away (%.0f → %.0f)" % [y0, me.position.y])
	# 反制：早期近身压制——贴身时泡沫不减速、不后跳
	var r2: Array = _duel("poliwag", 1, Vector2(240, 400), Vector2(240, 350))
	var s2 = r2[0]
	s2.apply_hit(r2[1], r2[2], bubble)
	var e2: Array = s2.drain_events()
	_check(_procs(e2, "bubble_kite").is_empty() and not r2[2].has_status("slow"), "point-blank: no slow, no hop")


func _t_poliwhirl() -> void:
	var r: Array = _duel("poliwag", 2, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "poliwhirl" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "bubble_slam", "poliwhirl turns into a melee bruiser")
	var slam := _move_of_kind(sim, me, "melee")
	var bubble := _move_of_kind(sim, me, "projectile")
	_check(slam == "canon_body_slam@poliwhirl" and bubble == "canon_bubble_beam@poliwhirl", "Body Slam + Bubble Beam")
	# 反制：没被泡沫减速时，压顶只是普通一击
	sim.apply_hit(me, en, slam)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "belly_slam").is_empty() and _find(evs, "knockback", {"unit_id": en.id}).is_empty(), "no slam payoff without the bubble slow")
	_steps(sim, 0.6)
	sim.apply_hit(me, en, bubble)
	evs = sim.drain_events()
	_check(_procs(evs, "bubble_soften", me.id).size() == 1 and en.has_status("slow"), "bubble slows")
	var want := _expect(sim, me, en, "poliwag", "belly_slam", 8, "water")
	sim.apply_hit(me, en, slam)
	evs = sim.drain_events()
	_check(_procs(evs, "belly_slam", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("poliwag", "belly_slam")) == want, "slowed target: bonus damage (%d)" % want)
	_check(en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).is_empty(), "belly slam briefly stuns without pushing target away")
	# 进化差异：蚊香君不再后跳
	_check(_find(evs, "knockback", {"unit_id": me.id}).is_empty(), "poliwhirl does not hop back")


func _t_poliwrath() -> void:
	var r: Array = _duel("poliwag", 3, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "poliwrath" and me.stance == "grappler" and me.identity_key == "brawl_flow", "poliwrath identity fields")
	me.hp = 50000
	var throw := _move_of_kind(sim, me, "melee")
	_check(throw == "canon_circle_throw@poliwrath" and float(sim.config.move(throw)["windup"]) < float(sim.config.move("canon_circle_throw")["windup"]), "faster Circle Throw wind-up")
	var heals := 0
	var evs: Array = []
	for i in 3:
		sim.apply_hit(me, en, throw)
		var e: Array = sim.drain_events()
		evs.append_array(e)
		heals += _find(e, "heal", {"unit_id": me.id}).size()
		if i < 2:
			_steps(sim, 0.6)
	_check(heals == 3 and _procs(evs, "brawl_stack", me.id).size() == 3, "each close hit heals a little and stacks brawl")
	var thr := _procs(evs, "submission_throw", me.id)
	_check(thr.size() == 1 and me.counter("brawl") == 0 and me.has_status("fortify"), "third stack: submission throw consumes the stacks and fortifies")
	_check(_dmg_to(evs, en.id, _pid("poliwag", "submission_throw")) > 0 and en.has_status("slow") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).is_empty(), "throw deals bonus damage and keeps target close")
	# 反制：保持距离——离开贴身就不叠层，已有层数逐层消退
	var r2: Array = _duel("poliwag", 3, Vector2(240, 450), Vector2(240, 250))
	var s2 = r2[0]
	s2.apply_hit(r2[1], r2[2], throw)
	_check(_procs(s2.drain_events(), "brawl_stack").is_empty() and r2[1].counter("brawl") == 0, "no stacks at range")
	s2.identity.counter_change(s2, r2[1], "brawl", 2, true)
	_steps(s2, 2.9)
	_check(r2[1].counter("brawl") == 1, "stacks drain one at a time (%d)" % r2[1].counter("brawl"))
	_steps(s2, 2.9)
	_check(r2[1].counter("brawl") == 0, "stacks fully drained")


# ---------------------------------------------------------------- 凯西线

func _t_abra() -> void:
	var r: Array = _duel("abra", 1, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "abra" and me.role == "attacker" and me.stance == "mobile_poke" and me.identity_key == "panic_teleport", "abra identity fields")
	var conf := _move_of_kind(sim, me, "projectile")
	_check(conf == "canon_confusion@abra" and float(sim.config.move(conf)["windup"]) > 0.5 and float(sim.config.move(conf)["power"]) > 11.0, "slow, heavy Confusion")
	var p0: Vector2 = me.position
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "teleport", me.id).size() == 1 and _find(evs, "blink", {"unit_id": me.id, "mode": "away"}).size() == 1, "hit up close → teleport away")
	_check(me.position.distance_to(p0) > 120.0 and me.position.distance_to(en.position) > p0.distance_to(en.position), "abra is now far from the attacker")
	# 反制：骗掉瞬移后再贴身——7 秒内不会再瞬移
	me.position = en.position + Vector2(0, 45)
	sim.identity.reset_positions(sim)
	_steps(sim, 0.6)
	evs = _hit_me(sim, en, me)
	_check(_procs(evs, "teleport").is_empty() and _find(evs, "blink").is_empty(), "baited: no teleport during its cooldown")
	# 远程命中不触发
	var r2: Array = _duel("abra", 1, Vector2(240, 450), Vector2(240, 250))
	var e2 := _hit_me(r2[0], r2[2], r2[1])
	_check(_procs(e2, "teleport").is_empty(), "ranged hits do not trigger the teleport")


func _t_kadabra() -> void:
	var r: Array = _duel("abra", 2, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "kadabra" and me.stance == "artillery" and me.identity_key == "spoon_reposition", "kadabra identity fields")
	var beam := _move_of_kind(sim, me, "projectile")
	_check(beam == "canon_psybeam@kadabra" and float(sim.config.move(beam)["windup"]) >= 0.7, "slow-wind-up Psybeam")
	me.move_cooldowns[beam] = 2.0
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "teleport_aim", me.id).size() == 1 and _find(evs, "blink", {"unit_id": me.id, "mode": "line_of_fire"}).size() == 1, "teleport to a line of fire")
	_check(float(me.move_cooldowns.get(beam, 1.0)) == 0.0, "the next Psybeam is ready right after the teleport")
	# 远距离狙击追加伤害，贴身没有
	var r2: Array = _duel("abra", 2, Vector2(240, 450), Vector2(240, 250))
	var s2 = r2[0]
	var want := _expect(s2, r2[1], r2[2], "abra", "focus_beam", 6, "psychic")
	s2.apply_hit(r2[1], r2[2], beam)
	var e2: Array = s2.drain_events()
	_check(_procs(e2, "focus_beam").size() == 1 and _dmg_to(e2, r2[2].id, _pid("abra", "focus_beam")) == want, "long-range Psybeam bonus (%d)" % want)
	var r3: Array = _duel("abra", 2, Vector2(240, 400), Vector2(240, 330))
	r3[0].apply_hit(r3[1], r3[2], beam)
	_check(_procs(r3[0].drain_events(), "focus_beam").is_empty(), "no sniping bonus up close")
	# 抓施法前摇：前摇中被打断（眩晕）就放不出来
	var r4: Array = _duel("abra", 2, Vector2(240, 450), Vector2(240, 250))
	var s4 = r4[0]
	var k4 = r4[1]
	k4.current_move_id = beam
	k4.target_id = r4[2].id
	k4.action_time_left = 0.7
	s4.set_unit_state(k4, "attacking", r4[2].id)
	s4.apply_status(k4, "stun", 0.8, r4[2].id)
	var e4: Array = []
	_steps(s4, 0.8, e4)
	_check(_find(e4, "projectile_spawned", {"unit_id": k4.id}).is_empty() and _find(e4, "damage", {"source_id": k4.id}).is_empty(), "interrupting the wind-up cancels the shot")


func _t_alakazam() -> void:
	var r: Array = _duel("abra", 3, Vector2(240, 400), Vector2(240, 300))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "alakazam" and me.identity_key == "foresight_array" and me.signature_move_id == "canon_future_sight", "alakazam identity fields")
	var p0: Vector2 = me.position
	sim.identity.on_windup(sim, en, "t_big")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "foresight", me.id).size() == 1 and _find(evs, "blink", {"unit_id": me.id, "mode": "flank"}).size() == 1 and me.counter("foresight") == 1, "reads a big wind-up and teleports to the flank")
	_check(me.position.distance_to(p0) > 80.0, "alakazam left the attack line")
	var shock := _move_of_kind(sim, me, "projectile")
	var want := _expect(sim, me, en, "abra", "foresight_strike", 7, "")
	sim.apply_hit(me, en, shock)
	evs = sim.drain_events()
	_check(_procs(evs, "psy_burst", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("abra", "psy_burst")) > 0, "Psyshock bursts in an area")
	_check(_procs(evs, "foresight_strike", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("abra", "foresight_strike")) == want and en.has_status("exposed") and me.counter("foresight") == 0, "foresight cashed in: bonus (%d) + exposed" % want)
	# 反制：先用大前摇骗掉预知（冷却 8 秒），再出手
	sim.identity.on_windup(sim, en, "t_big")
	_check(_procs(sim.drain_events(), "foresight").is_empty(), "foresight on cooldown after being baited")
	# 小招式骗不出预知；凯西没有预知
	var r2: Array = _duel("abra", 3, Vector2(240, 400), Vector2(240, 300))
	r2[0].identity.on_windup(r2[0], r2[2], "scratch")
	_check(_procs(r2[0].drain_events(), "foresight").is_empty(), "weak moves are not read")
	var r3: Array = _duel("abra", 1, Vector2(240, 400), Vector2(240, 300))
	r3[0].identity.on_windup(r3[0], r3[2], "t_big")
	_check(_find(r3[0].drain_events(), "blink").is_empty(), "abra has no foresight")


# ---------------------------------------------------------------- 腕力线

func _t_machop() -> void:
	var r: Array = _duel("machop", 1, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "machop" and me.role == "all_rounder" and me.stance == "grappler" and me.identity_key == "combo_grab", "machop identity fields")
	var kick := _move_of_kind(sim, me, "melee")
	_check(kick == "canon_low_kick@machop" and sim.action_interval_multiplier(me) < 1.0, "fast, light Low Kick")
	var evs: Array = []
	for i in 2:
		sim.apply_hit(me, en, kick)
		evs.append_array(sim.drain_events())
		_steps(sim, 0.6)
	_check(me.counter("combo") == 2 and _procs(evs, "combo_grab").is_empty() and not en.has_status("stun"), "two kicks: combo 2, no grab yet (the warning)")
	en.position = me.position + Vector2(0, -80)
	var want := _expect(sim, me, en, "machop", "combo_grab", 6, "fighting")
	sim.apply_hit(me, en, kick)
	evs = sim.drain_events()
	_check(_procs(evs, "combo_grab", me.id).size() == 1 and en.has_status("stun") and me.counter("combo") == 0, "third kick grabs (stun)")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1 and en.position.distance_to(me.position) < me.radius + en.radius + 8.0, "grab pulls the target in")
	_check(_dmg_to(evs, en.id, _pid("machop", "combo_grab")) == want, "grab bonus = power 6 (%d)" % want)
	# 反制：保持安全距离断掉连击
	var r2: Array = _duel("machop", 1, Vector2(240, 400), Vector2(240, 352))
	var s2 = r2[0]
	for i in 2:
		s2.apply_hit(r2[1], r2[2], kick)
		_steps(s2, 0.6)
	_steps(s2, 3.6)
	_check(r2[1].counter("combo") == 0, "combo resets after a break")
	s2.drain_events()
	s2.apply_hit(r2[1], r2[2], kick)
	_check(_procs(s2.drain_events(), "combo_grab").is_empty() and not r2[2].has_status("stun"), "no grab after the combo broke")


func _t_machoke() -> void:
	var r: Array = _duel("machop", 2, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "machoke" and me.identity_key == "telegraph_throw", "machoke identity fields")
	var throw := _move_of_kind(sim, me, "melee")
	_check(throw == "canon_vital_throw@machoke" and float(sim.config.move(throw)["windup"]) >= 0.55, "Vital Throw has a visible wind-up")
	sim.apply_hit(me, en, throw)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "throw_grab", me.id).size() == 1 and en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1, "evolution: a single throw grabs, no combo needed")
	# 反制：看到前摇就退出攻击范围——前摇结束时够不到，不会被抓
	var r2: Array = _duel("machop", 2, Vector2(240, 400), Vector2(240, 352))
	var s2 = r2[0]
	var m2 = r2[1]
	var e2u = r2[2]
	m2.current_move_id = throw
	m2.target_id = e2u.id
	e2u.position = Vector2(240, 250)
	s2.resolve_attack(m2)
	var e2: Array = s2.drain_events()
	_check(_procs(e2, "throw_grab").is_empty() and not e2u.has_status("stun") and _find(e2, "damage", {"target_id": e2u.id}).is_empty(), "stepping out of reach during the wind-up avoids the grab")


func _t_machamp() -> void:
	var r: Array = _duel("machop", 3, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "machamp" and me.identity_key == "four_arm_lock" and me.signature_move_id == "canon_dynamic_punch", "machamp identity fields")
	var throw := _move_of_kind(sim, me, "melee")
	sim.apply_hit(me, en, throw)
	var evs: Array = sim.drain_events()
	# 抓取先给自己加攻，再重摔：按加攻后的攻击力计算预期
	var want := _expect(sim, me, en, "machop", "four_arm_slam", 8, "fighting")
	_check(_procs(evs, "lock_grab", me.id).size() == 1 and _procs(evs, "four_arm_slam", me.id).size() == 1, "grab is followed by the four-arm slam")
	_check(_dmg_to(evs, en.id, _pid("machop", "four_arm_slam")) == want, "slam bonus (%d)" % want)
	_check(en.has_status("slow") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).is_empty(), "four arm slam slows without pushing target away")
	_check(me.has_status("atk_up") and me.counter("grip") == 0, "successful grab boosts Attack; grip consumed")
	# 反制：抓取冷却中反打——5 秒内再摔不会再抓
	_steps(sim, 1.0)
	en.status_immune.clear()
	sim.drain_events()
	sim.apply_hit(me, en, throw)
	evs = sim.drain_events()
	_check(_procs(evs, "lock_grab").is_empty() and _procs(evs, "four_arm_slam").is_empty(), "no grab during its cooldown")


# ---------------------------------------------------------------- 喇叭芽线

func _snare_sim(stage: int):
	return _duel("bellsprout", stage, Vector2(240, 400), Vector2(240, 340))


func _t_bellsprout() -> void:
	var r: Array = _snare_sim(1)
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "bellsprout" and me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "vine_snare", "bellsprout identity fields")
	var whip := _move_of_kind(sim, me, "melee")
	sim.apply_hit(me, en, whip)
	var evs: Array = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "vine_patch", "affects": "enemy"})
	_check(_procs(evs, "vine_snare", me.id).size() == 1 and en.has_status("slow") and zs.size() == 1 and absf(float(zs[0]["radius"]) - 55.0) < 0.01, "Vine Whip slows and leaves a 55 px vine patch")
	# 再抽一下（已减速）不重复布藤
	_steps(sim, 0.6)
	sim.apply_hit(me, en, whip)
	_check(_find(sim.drain_events(), "zone_spawned").is_empty(), "no new patch on an already slowed target")
	# 留在藤蔓里一直被减速
	_steps(sim, 1.7)
	_check(en.has_status("slow"), "staying in the vines keeps the slow")
	# 反制：离开藤蔓区，减速随之结束
	var r2: Array = _snare_sim(1)
	var s2 = r2[0]
	s2.apply_hit(r2[1], r2[2], whip)
	s2.drain_events()
	r2[2].position = Vector2(60, 80)
	_steps(s2, 2.3)
	_check(not r2[2].has_status("slow"), "leaving the vine patch ends the slow")


func _t_weepinbell() -> void:
	var r: Array = _snare_sim(2)
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "weepinbell" and me.identity_key == "snare_pit", "weepinbell identity fields")
	var whip := _move_of_kind(sim, me, "melee")
	var acid := _move_of_kind(sim, me, "projectile")
	# 没被困住时溶解液只是普通一击
	sim.apply_hit(me, en, acid)
	_check(_procs(sim.drain_events(), "snare_digest").is_empty(), "no digest without the snare")
	sim.apply_hit(me, en, whip)
	var evs: Array = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"def_id": "vine_patch"})
	_check(zs.size() == 1 and float(zs[0]["radius"]) > 60.0, "bigger snare pit (%.0f px)" % float(zs[0]["radius"]) if zs.size() > 0 else "bigger snare pit")
	_steps(sim, 0.6)
	var digest_id := _pid("bellsprout", "snare_digest")
	_check(sim.config.move(digest_id).get("type") == "poison", "snare digest deals poison-type damage")
	var want := int(sim.compute_damage(me, en, digest_id, me.is_partner)["amount"])
	sim.apply_hit(me, en, acid)
	evs = sim.drain_events()
	_check(want > 0 and _procs(evs, "snare_digest", me.id).size() == 1 and _dmg_to(evs, en.id, digest_id) == want and en.has_status("poisoned"), "Acid digests a snared target (%d) and poisons it" % want)


func _t_victreebel() -> void:
	# 保护队友出口：追击残血队友的敌人脚下长出藤墙
	var sim = _sim(13, _duo("bellsprout", 3))
	_freeze(sim)
	var vb = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	_check(vb.form_id == "victreebel" and vb.identity_key == "exit_guard", "victreebel identity fields")
	vb.position = Vector2(160, 460)
	ally.position = Vector2(320, 460)
	foe.position = Vector2(320, 380)
	far.position = Vector2(60, 60)
	ally.hp = int(ally.max_hp * 0.4)
	var evs: Array = []
	_steps(sim, 0.6, evs)
	var p := _procs(evs, "exit_guard", vb.id)
	_check(p.size() == 1 and String(p[0].get("target_id", "")) == foe.id, "exit_guard targets the chaser nearest the hurt ally")
	var zs := _find(evs, "zone_spawned", {"unit_id": vb.id, "def_id": "vine_wall"})
	_check(zs.size() == 1 and (zs[0]["position"] as Vector2).distance_to(foe.position) < 1.0 and foe.has_status("slow") and not far.has_status("slow"), "vine wall grows on the chaser only")
	# 1v1：被贴身时留藤墙后跳
	var r: Array = _duel("bellsprout", 3, Vector2(240, 400), Vector2(240, 352))
	var s2 = r[0]
	var me = r[1]
	var en = r[2]
	var y0: float = me.position.y
	var e2 := _hit_me(s2, en, me)
	_check(_procs(e2, "vine_escape", me.id).size() == 1 and _find(e2, "zone_spawned", {"def_id": "vine_wall"}).size() == 1 and _find(e2, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "close pressure: vine wall + escape hop")
	_steps(s2, 0.4)
	_check(me.position.y > y0 + 40.0, "victreebel escaped backwards")
	# 反制：从远处打不会触发脱身
	var r3: Array = _duel("bellsprout", 3, Vector2(240, 450), Vector2(240, 250))
	_check(_procs(_hit_me(r3[0], r3[2], r3[1]), "vine_escape").is_empty(), "ranged pressure does not trigger the escape")
	# 飞叶快刀也能布藤
	var r4: Array = _duel("bellsprout", 3, Vector2(240, 450), Vector2(240, 250))
	var leaf := _move_of_kind(r4[0], r4[1], "projectile")
	r4[0].apply_hit(r4[1], r4[2], leaf)
	_check(_procs(r4[0].drain_events(), "leaf_snare").size() == 1 and r4[2].has_status("slow"), "Razor Leaf snares too")


# ---------------------------------------------------------------- 玛瑙水母线

func _t_tentacool() -> void:
	var r: Array = _duel("tentacool", 1, Vector2(240, 400), Vector2(240, 300))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "tentacool" and me.role == "defender" and me.stance == "zone_holder" and me.move_style == "tank" and me.identity_key == "tentacle_screen", "tentacool identity fields")
	var pulse := _move_of_kind(sim, me, "projectile")
	sim.apply_hit(me, en, pulse)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "tentacle_lash", me.id).size() == 1 and en.has_status("poisoned") and en.has_status("slow"), "mid-range hit: poison + slow")
	# 反制 1：停在触手范围外
	var r2: Array = _duel("tentacool", 1, Vector2(240, 450), Vector2(240, 250))
	r2[0].apply_hit(r2[1], r2[2], pulse)
	_check(_procs(r2[0].drain_events(), "tentacle_lash").is_empty() and not r2[2].has_status("slow"), "outside tentacle reach: no lash")
	# 架势：附近的大前摇
	var r3: Array = _duel("tentacool", 1, Vector2(240, 400), Vector2(240, 330))
	var s3 = r3[0]
	var t3 = r3[1]
	var e3u = r3[2]
	var open_dmg: int = int(s3.compute_damage(e3u, t3, "scratch")["amount"])
	s3.identity.on_windup(s3, e3u, "t_big")
	var e3: Array = s3.drain_events()
	_check(_procs(e3, "tentacle_guard", t3.id).size() == 1 and t3.temp_stance() == "tentacle_guard" and e3u.has_status("slow"), "braces against a big wind-up and slows the attacker")
	var front: int = int(s3.compute_damage(e3u, t3, "scratch")["amount"])
	_check(front < open_dmg, "frontal damage reduced (%d < %d)" % [front, open_dmg])
	# 反制 2：迫使其转身——从背后打不减伤
	e3u.position = Vector2(240, 470)
	var rear: int = int(s3.compute_damage(e3u, t3, "scratch")["amount"])
	_check(rear == open_dmg, "attacks from behind ignore the tentacle guard (%d == %d)" % [rear, open_dmg])
	# 小招式不触发架势
	var r4: Array = _duel("tentacool", 1, Vector2(240, 400), Vector2(240, 330))
	r4[0].identity.on_windup(r4[0], r4[2], "scratch")
	_check(r4[1].temp_stance() == "", "weak wind-ups are ignored")


func _t_tentacruel() -> void:
	var r: Array = _duel("tentacool", 2, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "tentacruel" and me.identity_key == "tentacle_net", "tentacruel identity fields")
	var evs := _hit_me(sim, en, me)
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "tentacle_net", "follow": true})
	_check(_procs(evs, "tentacle_net", me.id).size() == 1 and zs.size() == 1, "rushed: spreads a poison net around itself")
	var tick: Array = []
	_steps(sim, 1.0, tick)
	_check(_dmg_to(tick, en.id, _pid("tentacool", "tentacle_net")) > 0 and en.has_status("slow"), "the net slows and damages the diver")
	# 反制：退出毒网就不再受伤
	en.position = Vector2(60, 60)
	_steps(sim, 0.3)
	var out: Array = []
	_steps(sim, 1.0, out)
	_check(_dmg_to(out, en.id, _pid("tentacool", "tentacle_net")) == 0, "stepping out of the net stops the damage")
	# 水之波动可以远程消耗，贴身毒击才会附加触手减速。
	var ranged: Array = _duel("tentacool", 2, Vector2(240, 420), Vector2(240, 340))
	ranged[0].apply_hit(ranged[1], ranged[2], _move_of_kind(ranged[0], ranged[1], "projectile"))
	_check(_procs(ranged[0].drain_events(), "tentacle_lash").is_empty(), "Water Pulse does not apply Tentacruel lash")
	for distance in [45.0, 112.0]:
		var rr: Array = _duel("tentacool", 2, Vector2(240, 420), Vector2(240, 340))
		var u = rr[1]
		var t = rr[2]
		t.position = u.position + Vector2(0, -(distance + u.radius + t.radius))
		rr[0].apply_hit(u, t, _move_of_kind(rr[0], u, "melee"))
		var fired: bool = _procs(rr[0].drain_events(), "tentacle_lash").size() == 1
		_check(fired == (distance < 105.0), "Tentacruel lash at %.0f px edge: %s" % [distance, str(fired)])


# ---------------------------------------------------------------- 小拳石线

func _t_geodude() -> void:
	var r: Array = _duel("geodude", 1, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "geodude" and me.role == "defender" and me.stance == "bulwark" and me.identity_key == "boulder_crush", "geodude identity fields")
	var hammer := _move_of_kind(sim, me, "melee")
	_check(hammer == "canon_hammer_arm@geodude" and float(sim.config.move(hammer)["windup"]) >= 0.6, "Hammer Arm with an obvious wind-up")
	sim.apply_hit(me, en, hammer)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "crush_stun", me.id).size() == 1 and en.has_status("stun") and me.has_status("def_up"), "point-blank Hammer Arm stuns (interrupt) and hardens geodude")
	# 反制：躲开前摇——前摇结束时已在范围外，打不中
	var r2: Array = _duel("geodude", 1, Vector2(240, 400), Vector2(240, 352))
	var s2 = r2[0]
	r2[1].current_move_id = hammer
	r2[1].target_id = r2[2].id
	r2[2].position = Vector2(240, 250)
	s2.resolve_attack(r2[1])
	var e2: Array = s2.drain_events()
	_check(_find(e2, "damage", {"target_id": r2[2].id}).is_empty() and not r2[2].has_status("stun"), "dodging the wind-up avoids the stun")
	# 远程落石不打断
	var r3: Array = _duel("geodude", 1, Vector2(240, 450), Vector2(240, 250))
	r3[0].apply_hit(r3[1], r3[2], _move_of_kind(r3[0], r3[1], "projectile"))
	_check(_procs(r3[0].drain_events(), "crush_stun").is_empty() and not r3[2].has_status("stun"), "Rock Throw from range does not interrupt")


func _t_graveler() -> void:
	var r: Array = _duel("geodude", 2, Vector2(60, 420), Vector2(240, 300))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "graveler" and me.stance == "guardian" and me.identity_key == "rolling_crush", "graveler identity fields")
	var evs: Array = []
	for i in 12:
		me.position += Vector2(12, 0)
		sim.step()
		evs.append_array(sim.drain_events())
	_check(_procs(evs, "rolling_advance", me.id).size() == 2 and me.counter("momentum") == 2, "walking builds momentum (%d)" % me.counter("momentum"))
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 10.0))
	var hammer := _move_of_kind(sim, me, "melee")
	var want := _expect(sim, me, en, "geodude", "momentum_crush", 10, "")
	sim.apply_hit(me, en, hammer)
	evs = sim.drain_events()
	_check(_procs(evs, "momentum_crush", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("geodude", "momentum_crush")) == want and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "momentum turns Hammer Arm into a knockback (%d bonus)" % want)
	_check(en.has_status("stun") and me.counter("momentum") == 0, "still interrupts; momentum spent")
	# 反制：让它停下来——势能 4 秒后消退
	var r2: Array = _duel("geodude", 2, Vector2(60, 420), Vector2(240, 300))
	var s2 = r2[0]
	for i in 12:
		r2[1].position += Vector2(12, 0)
		s2.step()
	_check(r2[1].counter("momentum") == 2, "momentum built before stopping")
	_steps(s2, 5.2)
	_check(r2[1].counter("momentum") == 0, "momentum fades once it stops")


func _t_golem() -> void:
	var r: Array = _duel("geodude", 3, Vector2(240, 400), Vector2(240, 330))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "golem" and me.identity_key == "stone_front", "golem identity fields")
	var open_dmg: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "stone_front").is_empty(), "no stone front at full HP")
	me.hp = 50000
	_steps(sim, 0.6)
	evs = _hit_me(sim, en, me)
	_check(_procs(evs, "stone_front", me.id).size() == 1 and me.temp_stance() == "stone_front" and me.has_status("taunt"), "hurt golem plants a taunting stone front")
	var front: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(front < open_dmg and not sim.identity.blocks_movement(me) and not sim.identity.blocks_attack(me), "front hits reduced (%d < %d) while it keeps fighting" % [front, open_dmg])
	# 反制：从侧面打不减伤；等岩墙结束
	en.position = Vector2(310, 470)
	var side: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(side == open_dmg, "flank ignores the stone front (%d == %d)" % [side, open_dmg])
	en.position = Vector2(240, 330)
	_steps(sim, 3.1)
	_check(me.temp_stance() == "" and int(sim.compute_damage(en, me, "scratch")["amount"]) == open_dmg, "wall ends after 3 s")
	evs = _hit_me(sim, en, me)
	_check(_procs(evs, "stone_front").is_empty(), "stone front on cooldown")


# ---------------------------------------------------------------- 小火马线

func _run_line(sim, u, step: Vector2, ticks: int) -> Array:
	var evs: Array = []
	for i in ticks:
		u.position += step
		sim.step()
		evs.append_array(sim.drain_events())
	return evs


func _t_ponyta() -> void:
	var r: Array = _duel("ponyta", 1, Vector2(40, 300), Vector2(440, 60))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "ponyta" and me.role == "speedster" and me.stance == "charger" and me.identity_key == "flame_trail", "ponyta identity fields")
	var evs := _run_line(sim, me, Vector2(12, 0), 30)
	var trail := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "flame_trail"})
	_check(_procs(evs, "hoof_trail", me.id).size() == 3 and trail.size() == 3 and me.counter("gallop") == 3, "running 360 px leaves 3 burning hoofprints and 3 gallop")
	# 踩进火焰路径的敌人被灼烧
	en.position = trail[2]["position"]
	_steps(sim, 0.6)
	_check(en.has_status("burn"), "crossing the flame trail burns")
	# 跑满势能：冲穿目标，落在其身后
	sim.remove_status(en, "burn", "test")
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 6.0))
	sim.drain_events()
	var before: Vector2 = me.position
	var want := _expect(sim, me, en, "ponyta", "charge_through", 12, "")
	sim.apply_hit(me, en, _move_of_kind(sim, me, "melee"))
	evs = sim.drain_events()
	_check(_procs(evs, "charge_through", me.id).size() == 1 and _dmg_to(evs, en.id, _pid("ponyta", "charge_through")) == want and me.counter("gallop") == 0, "full gallop: charge-through bonus 3 × 4 (%d)" % want)
	_check(_find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"}).size() == 1, "charges straight through the target")
	_check((me.position - before).dot(en.position - before) > 0.0 and me.position.distance_to(before) > en.position.distance_to(before), "ponyta ends up behind the target")
	# 反制 1：限制冲刺空间——不跑就没有势能，也不会冲穿
	var r2: Array = _duel("ponyta", 1, Vector2(240, 400), Vector2(240, 352))
	var s2 = r2[0]
	_steps(s2, 1.0)
	s2.apply_hit(r2[1], r2[2], _move_of_kind(s2, r2[1], "melee"))
	_check(r2[1].counter("gallop") == 0 and _procs(s2.drain_events(), "charge_through").is_empty(), "no running room: no charge-through")
	# 反制 2：横向避让——站在路径旁边不被灼烧；势能逐层消退
	var r3: Array = _duel("ponyta", 1, Vector2(40, 300), Vector2(440, 60))
	var s3 = r3[0]
	var e3 := _run_line(s3, r3[1], Vector2(12, 0), 30)
	var t3 := _find(e3, "zone_spawned", {"def_id": "flame_trail"})
	r3[2].position = (t3[2]["position"] as Vector2) + Vector2(0, 70)
	_steps(s3, 0.6)
	_check(not r3[2].has_status("burn"), "sidestepping the line avoids the burn")
	_steps(s3, 2.6)
	_check(r3[1].counter("gallop") == 2, "gallop drains one stack at a time (%d)" % r3[1].counter("gallop"))


func _t_rapidash() -> void:
	var r: Array = _duel("ponyta", 2, Vector2(40, 300), Vector2(440, 60))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "rapidash" and me.identity_key == "blaze_lance", "rapidash identity fields")
	var evs := _run_line(sim, me, Vector2(12, 0), 24)
	var trail := _find(evs, "zone_spawned", {"def_id": "flame_trail"})
	_check(trail.size() == 3 and float(trail[0]["radius"]) > 30.0 and me.counter("gallop") == 3, "faster momentum (3 stacks in 288 px) and a wider trail")
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 6.0))
	sim.drain_events()
	sim.apply_hit(me, en, _move_of_kind(sim, me, "melee"))
	evs = sim.drain_events()
	_check(_procs(evs, "lance_through", me.id).size() == 1 and en.has_status("burn") and _find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"}).size() == 1, "lance-through burns the target on the pass")


# ---------------------------------------------------------------- 呆呆兽线

func _t_slowpoke() -> void:
	var r: Array = _duel("slowpoke", 1, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "slowpoke" and me.role == "defender" and me.stance == "bulwark" and me.identity_key == "delayed_payback", "slowpoke identity fields")
	me.hp = 50000
	var evs: Array = []
	for i in 3:
		evs.append_array(_hit_me(sim, en, me))
		_steps(sim, 0.6)
	_check(me.counter("dull") == 3 and _procs(evs, "late_payback").is_empty(), "three hits soaked, no reaction yet")
	var want := _expect(sim, me, en, "slowpoke", "late_payback", 16, "")
	evs = _hit_me(sim, en, me)
	var p := _procs(evs, "late_payback", me.id)
	_check(p.size() == 1 and String(p[0]["target_id"]) == en.id, "fourth hit: delayed payback on the attacker")
	_check(_dmg_to(evs, en.id, _pid("slowpoke", "late_payback")) == want and en.has_status("slow") and _find(evs, "heal", {"unit_id": me.id}).size() == 1 and me.counter("dull") == 0, "payback: 4 × 4 power (%d), slow, self-heal" % want)
	# 反制：等控制结束
	_steps(sim, 2.6)
	_check(not en.has_status("slow"), "the slow wears off")
	# 反制：分散攻击角度——只有打出第四下的那个敌人被反击
	var s2 = _sim(17, _duo("slowpoke", 1))
	_freeze(s2)
	var sp = s2.get_active_unit("a1")
	var b1 = s2.get_active_unit("b1")
	var b2 = s2.get_active_unit("b2")
	sp.position = Vector2(240, 400)
	b1.position = Vector2(240, 350)
	b2.position = Vector2(300, 380)
	sp.max_hp = 100000
	sp.hp = 50000
	for b in [b1, b2]:
		b.max_hp = 100000
		b.hp = 100000
	var e2: Array = []
	for atk in [b1, b2, b1, b2]:
		s2.apply_hit(atk, sp, "scratch")
		e2.append_array(s2.drain_events())
		_steps(s2, 0.6)
	_check(_dmg_to(e2, b2.id, _pid("slowpoke", "late_payback")) > 0 and _dmg_to(e2, b1.id, _pid("slowpoke", "late_payback")) == 0 and not b1.has_status("slow"), "single-target payback: only the fourth attacker is hit")


func _t_slowbro() -> void:
	var r: Array = _duel("slowpoke", 2, Vector2(240, 400), Vector2(240, 352))
	var sim = r[0]
	var me = r[1]
	var en = r[2]
	_check(me.form_id == "slowbro" and me.stance == "guardian" and me.identity_key == "shellder_anchor", "slowbro identity fields")
	me.hp = 50000
	sim.identity.counter_change(sim, me, "dull", 3, true)
	var evs := _hit_me(sim, en, me)
	_check(_procs(evs, "late_payback", me.id).size() == 1 and en.has_status("stun"), "evolution: payback now stuns the attacker")
	# 残血减伤：堡垒 + 2 层迟钝
	me.hp = 30000
	_steps(sim, 1.2)
	evs = _hit_me(sim, en, me)
	_check(_procs(evs, "shell_brace", me.id).size() == 1 and me.has_status("fortify") and me.counter("dull") >= 2, "below 40%: fortify brace and two dull stacks")
	# 护卫：队友危险时转伤 + 挑衅
	var s2 = _sim(19, _duo("slowpoke", 2))
	_freeze(s2)
	var sb = s2.get_active_unit("a1")
	var ally = s2.get_active_unit("a2")
	var foe = s2.get_active_unit("b1")
	sb.position = Vector2(200, 420)
	ally.position = Vector2(270, 420)
	foe.position = Vector2(240, 330)
	sb.max_hp = 100000
	sb.hp = 100000
	ally.hp = int(ally.max_hp * 0.4)
	var e2: Array = []
	_steps(s2, 0.6, e2)
	_check(_procs(e2, "anchor_guard", sb.id).size() == 1 and sb.has_status("taunt") and float(sb.identity_state["redirect"].get("fraction", 0.0)) > 0.0, "anchor_guard: taunt + redirect")
	s2.apply_hit(foe, ally, "scratch")
	_check(_find(s2.drain_events(), "damage", {"target_id": sb.id, "redirected_from": ally.id}).size() == 1, "slowbro takes part of the ally's damage")
	# 呆呆兽没有护卫
	var s3 = _sim(19, _duo("slowpoke", 1))
	_freeze(s3)
	var sp = s3.get_active_unit("a1")
	s3.get_active_unit("a2").hp = int(s3.get_active_unit("a2").max_hp * 0.4)
	var e3: Array = []
	_steps(s3, 0.6, e3)
	_check(_find(e3, "identity_proc", {"unit_id": sp.id}).is_empty(), "slowpoke has no escort")


# ---------------------------------------------------------------- 种子对战

# 每条线：阶段 1 与最终阶段各打 3 个种子 × 2 个对手（真实配置、战术 AI 出牌）。要求出现本定位的决策事件、
# 每个阶段形态都有 identity_proc，并出现每个形态的招牌决策。
const SIGNATURE_DECISIONS := {
	"psyduck": ["psy_wave"], "golduck": ["psy_wave"], "mankey": ["rage_punch"], "primeape": ["rampage", "rage_punch"],
	"growlithe": ["charge", "charge_burn"], "arcanine": ["charge", "flank_switch"], "poliwag": ["bubble_kite"],
	"poliwhirl": ["bubble_soften"], "poliwrath": ["brawl", "submission_throw"], "abra": ["teleport"], "kadabra": ["focus_beam"],
	"alakazam": ["foresight_blink", "psy_burst"], "machop": ["combo", "grab"], "machoke": ["grab"], "machamp": ["grab", "four_arm_slam"],
	"bellsprout": ["vine_snare"], "weepinbell": ["vine_snare"], "victreebel": ["vine_snare"], "tentacool": ["tentacle_lash"],
	"tentacruel": ["tentacle_lash", "tentacle_net"], "geodude": ["crush_interrupt"], "graveler": ["rolling"], "golem": ["stone_front"],
	"ponyta": ["flame_trail", "charge_through"], "rapidash": ["flame_trail", "charge_through"], "slowpoke": ["late_payback"], "slowbro": ["late_payback"],
}


func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var proc_decisions := {}
	var ai := {}
	var timeouts := 0
	var n := 0
	for fam_id in FAMILIES:
		var max_stage := BattleUnit.max_stage_of(cfg.creature(fam_id))
		var stages: Array = [1, max_stage] if max_stage > 2 else [1, 2]
		if max_stage == 3:
			stages = [1, 2, 3]
		for st in stages:
			for opp in ["squirtle", "charmander"]:
				for s in 3:
					n += 1
					var sim = BattleSim.new(cfg, 700 + n, {}, {"mode": "1v1", "seats": [
						{"side": "player", "roster": [fam_id], "start_stage": st}, {"side": "opponent", "roster": [opp], "start_stage": st}]})
					# 非最终阶段：本方不出牌（不进化），保证该形态整场在场
					sim.set_tactics("player", st == max_stage)
					sim.set_tactics("opponent", true)
					while not sim.is_over:
						sim.step()
						for ev in sim.drain_events():
							var t := String(ev["type"])
							if String(ev.get("side", "")) != "player":
								continue
							if t == "identity_proc":
								var key := "%s/%s" % [String(ev["form"]), String(ev.get("decision", ""))]
								proc_decisions[key] = int(proc_decisions.get(key, 0)) + 1
							elif t == "ai_decision":
								var k2 := "%s/%s" % [fam_id, String(ev["decision"])]
								ai[k2] = int(ai.get(k2, 0)) + 1
					if sim.end_reason == "time_limit":
						timeouts += 1
	print("  identity decisions: %s" % str(proc_decisions))
	print("  ai decisions: %s" % str(ai))
	_check(timeouts == 0, "no seeded 1v1 reaches the 8-minute cap (%d)" % timeouts)
	for fam_id in FAMILIES:
		var role := String(IdentityData.family(fam_id).get("role", ""))
		var seen := false
		for d in ROLE_DECISIONS[role]:
			seen = seen or ai.has("%s/%s" % [fam_id, d])
		_check(seen, "%s shows %s role decisions (%s)" % [fam_id, role, ROLE_DECISIONS[role]])
		if role == "speedster":
			_check(ai.has("%s/wait_window" % fam_id) and ai.has("%s/flank_commit" % fam_id), "%s waits for a window and commits" % fam_id)
		if role == "all_rounder":
			_check(ai.has("%s/trade_commit" % fam_id), "%s commits to trades" % fam_id)
	for form in SIGNATURE_DECISIONS:
		for d in SIGNATURE_DECISIONS[form]:
			_check(proc_decisions.has("%s/%s" % [form, d]), "seeded battles show %s/%s" % [form, d])
