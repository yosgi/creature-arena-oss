extends SceneTree

# v7 批次 a 内容线（内容 Agent）：小火龙、妙蛙种子、绿毛虫、独角虫、波波、小拉达、烈雀、阿柏蛇、穿山鼠。
# 皮卡丘 / 杰尼龟线由 tests/creatures/test_identity_a_ref.gd 覆盖。用真实数据（data/identity/<family>.json）逐条证明：
#   1. 招牌规则在脚本化场景中触发（identity_proc、效果事件、数值）；
#   2. 反制条件生效（离开区域、拉开距离、等待冷却 / 衰减、骗出、保护被标记者等）；
#   3. 进化带来可感知的玩法变化（新规则 / 更强的规则）；
#   4. 种子 1v1 对战中出现该线的定位决策事件与 identity_proc。
# 另检查数据、文案、特效 profile、音效文件与审计字段。
#   godot --headless --path . -s res://tests/creatures/test_identity_a.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")

const FAMILIES := ["charmander", "bulbasaur", "caterpie", "weedle", "pidgey", "rattata", "spearow", "ekans", "sandshrew"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}
const BIG_HP := 100000

var _passes := 0
var _failures: Array[String] = []
var _current := ""


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("charmander_heat_and_press", _t_charmander)
	_run("charmeleon_ignite_and_blaze", _t_charmeleon)
	_run("charizard_inferno_burst", _t_charizard)
	_run("bulbasaur_seed_mark", _t_bulbasaur)
	_run("ivysaur_bramble_patch", _t_ivysaur)
	_run("venusaur_solar_bloom", _t_venusaur)
	_run("caterpie_silk_snare", _t_caterpie)
	_run("metapod_iron_cocoon", _t_metapod)
	_run("butterfree_powder_storm", _t_butterfree)
	_run("weedle_venom_and_hop", _t_weedle)
	_run("kakuna_barbed_cocoon", _t_kakuna)
	_run("beedrill_strike_retreat", _t_beedrill)
	_run("pidgey_circle_and_swoop", _t_pidgey)
	_run("pidgeotto_pidgeot_wider_swoop", _t_pidgeot)
	_run("rattata_probe_and_scent", _t_rattata)
	_run("raticate_hunt_and_scavenge", _t_raticate)
	_run("spearow_runup_peck", _t_spearow)
	_run("fearow_drill_lance", _t_fearow)
	_run("ekans_coil_squeeze", _t_ekans)
	_run("arbok_constrictor_zone", _t_arbok)
	_run("sandshrew_curl_and_roll", _t_sandshrew)
	_run("sandslash_spikes_and_guard_roll", _t_sandslash)
	_run("seeded_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_a: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_a: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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
	if mutate.is_valid():
		mutate.call(d)
	return cfg


func _sim(cfg, rng_seed: int, p_match: Dictionary):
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


func _match2(a1: String, a1_stage: int) -> Dictionary:
	return {"mode": "2v2", "seats": [
		{"side": "a1", "roster": [a1], "start_stage": a1_stage}, {"side": "a2", "roster": ["pikachu"]},
		{"side": "b1", "roster": ["pikachu"]}, {"side": "b2", "roster": ["squirtle"]}]}


func _freeze(sim) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		u.base_speed = 0.0
		u.speed = 0.0
		u.action_cooldown = 1.0e6


# 1v1 脚本场景：本线 form（stage）对一个冻结的大血量皮卡丘（没有受击类规则，不干扰）；双方都冻结。
func _duel(family: String, stage: int, rng_seed: int = 11, enemy_roster: Array = ["pikachu"]):
	var sim = _sim(_cfg(), rng_seed, _match([family], enemy_roster, stage, 1))
	_freeze(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 400)
	en.position = Vector2(240, 400 - me.radius - en.radius - 30.0)
	me.facing = Vector2.UP
	en.facing = Vector2.DOWN
	en.max_hp = BIG_HP
	en.hp = BIG_HP
	me.target_id = en.id
	sim.identity.reset_positions(sim)
	return sim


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


func _procs(evs: Array, rule_id: String) -> Array:
	return _find(evs, "identity_proc", {"rule_id": rule_id})


func _dmg(evs: Array, target_id: String, move_id: String) -> int:
	var total := 0
	for ev in _find(evs, "damage", {"target_id": target_id, "move_id": move_id}):
		total += int(ev["amount"])
	return total


func _move_of_kind(sim, u, kind: String) -> String:
	for m in u.move_ids:
		if String(sim.config.move(m).get("kind", "")) == kind and float(sim.config.move(m).get("power", 0.0)) > 0.0:
			return m
	return ""


func _move_base(sim, u, base: String) -> String:
	for m in u.move_ids:
		if m == base or sim.config.base_move_id(m) == base:
			return m
	return ""


func _hit(sim, a, t, move_id: String) -> Array:
	sim.apply_hit(a, t, move_id)
	return sim.drain_events()


# 手动推着单位走（模拟 AI 移动；每 tick 位移 < 60 像素才计入 moved 触发）。
func _walk(sim, u, dir: Vector2, px_per_tick: float, ticks: int, sink: Array = []) -> void:
	for i in ticks:
		u.position = sim.arena.clamp_to_bounds(u.position + dir * px_per_tick, u.radius)
		sim.step()
		sink.append_array(sim.drain_events())


# 只推进强制位移（击退 / 自身突进），不跑 AI 移动。
func _motion(sim, u, ticks: int) -> void:
	for i in ticks:
		sim.identity._tick_motion(sim, u, sim.tick_delta)


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
	var canon_moves: Dictionary = canon["moves"]
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_a.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "identity_a en / zh_CN key sets match in size")
	for k in en_t:
		if not zh_t.has(k):
			_check(false, "zh_CN missing %s" % k)
	var sounds := {}
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_a.md")
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var keys_seen := {}
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_a.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			keys_seen[key] = true
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			for k in FORM_KEYS:
				var full := "identity.%s.%s" % [form_id, k]
				_check(en_t.has(full) and zh_t.has(full), "text %s (en + zh_CN)" % full)
			if int(e["stage"]) > 1:
				_check(en_t.has("identity.%s.evolve" % form_id) and zh_t.has("identity.%s.evolve" % form_id), "text identity.%s.evolve" % form_id)
			_check(en_t.has("identity.%s.%s.name" % [fam_id, key]) and zh_t.has("identity.%s.%s.name" % [fam_id, key]), "identity name text for %s" % key)
			var prev_forms: Array = []
			for q in order:
				if int(q[0]) <= int(e["stage"]):
					prev_forms.append(String(q[1]))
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
			# 小火龙 / 火恐龙可按形态微调；下方行为检查通过 canonical base id 保留原配招约束。
			_check(form_id == "charmander" or form_id == "charmeleon" or not (e.get("move_tuning", {}) as Dictionary).is_empty(), "%s has move_tuning" % form_id)
			for mid in (e.get("move_tuning", {}) as Dictionary):
				_check(String((e["move_tuning"][mid] as Dictionary).get("notes", "")) != "", "%s tuning notes for %s" % [form_id, mid])
				_check(not cfg.move("%s@%s" % [mid, form_id]).is_empty(), "derived %s@%s registered" % [mid, form_id])
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
			sounds[String(snd.get("path", ""))] = fam_id
			# 合并后的战斗单位字段
			var st: Dictionary = {}
			for s in (cfg.creature(fam_id)["evolution"]["stages"] as Array):
				if int(s.get("stage", 0)) == int(e["stage"]):
					st = s
			_check(String(st.get("form_id", "")) == form_id and String(st.get("identity_key", "")) == key and String(st.get("stance", "")) == String(e["stance"]), "%s merged into stage entry" % form_id)
		_check(keys_seen.size() == forms.size(), "%s: each form has its own identity (evolution changes the rules)" % fam_id)
		_check(sources.contains("identity/%s.ogg" % fam_id), "%s audio source recorded in SOURCES_a.md" % fam_id)
	_check(sounds.size() == FAMILIES.size(), "one distinct identity sound per line (%d)" % sounds.size())
	for p in ["pikachu", "squirtle"]:
		_check(not sounds.has("res://assets/audio/identity/%s.ogg" % p), "does not reuse the %s sound" % p)


# ---------------------------------------------------------------- 小火龙线（All-Rounder）

func _t_charmander() -> void:
	var sim = _duel("charmander", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "charmander" and me.role == "all_rounder" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "kindling_press", "charmander identity fields")
	var scratch := _move_base(sim, me, "scratch")
	var ember := _move_base(sim, me, "ember")
	_check(sim.config.base_move_id(scratch) == "scratch" and sim.config.base_move_id(ember) == "ember", "charmander retains Scratch / Ember with form-scoped balance tuning")
	var evs := _hit(sim, me, en, scratch)
	var p := _procs(evs, "stoke")
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "stoke" and String(p[0]["vfx"]) == "identity_charmander" and String(p[0]["sfx"]) == "identity_charmander", "Scratch stokes heat: proc with decision / vfx / sfx")
	_check(me.counter("heat") == 1 and not en.has_status("burn"), "heat 1, charmander cannot ignite yet")
	for i in 2:
		_steps(sim, 1.05)
		sim.drain_events()
		_hit(sim, me, en, scratch)
	_check(me.counter("heat") == 3, "three scratches: full heat")
	_steps(sim, 1.05)
	sim.drain_events()
	evs = _hit(sim, me, en, scratch)
	var claw := _dmg(evs, en.id, "identity:charmander:flare_claw")
	_check(_procs(evs, "flare_claw").size() == 1 and claw > 0, "full heat: flare claw bonus damage (%d)" % claw)
	_check(me.counter("heat") <= 1, "heat consumed by the claw (left %d)" % me.counter("heat"))
	# 压进：远处火花命中 → 冲上去、加速、攒一层热量
	var s2 = _duel("charmander", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.speed = 84.0
	e2.position = m2.position + Vector2(0, -200)
	var d0: float = m2.position.distance_to(e2.position)
	var ev2 := _hit(s2, m2, e2, ember)
	var pr := _procs(ev2, "ember_press")
	_check(pr.size() == 1 and String(pr[0].get("decision", "")) == "press_in", "ranged Ember: press_in")
	_check(_find(ev2, "knockback", {"unit_id": m2.id, "kind": "self_dash"}).size() == 1 and m2.has_status("haste") and m2.counter("heat") == 1, "lunge dash + haste + heat")
	_check(not e2.has_status("burn"), "no burn from charmander's Ember")
	_motion(s2, m2, 10)
	_check(m2.position.distance_to(e2.position) < d0 - 60.0, "charmander pressed in (%.1f)" % (d0 - m2.position.distance_to(e2.position)))
	# 反制 1：压进有 4 秒冷却
	_steps(s2, 1.0)
	s2.drain_events()
	e2.position = m2.position + Vector2(0, -200)
	ev2 = _hit(s2, m2, e2, ember)
	_check(_procs(ev2, "ember_press").is_empty(), "press on cooldown")
	# 反制 2：贴身时火花不触发压进
	var s3 = _duel("charmander", 1)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	var ev3 := _hit(s3, m3, e3, ember)
	_check(_procs(ev3, "ember_press").is_empty(), "point-blank Ember: no press")
	# 反制 3：5 秒不命中热量散掉
	var s4 = _duel("charmander", 1)
	var m4 = s4.get_active_unit("player")
	s4.identity.counter_change(s4, m4, "heat", 2, true)
	_steps(s4, 5.2)
	_check(m4.counter("heat") == 0, "heat decays when the fight is broken off")


func _t_charmeleon() -> void:
	var sim = _duel("charmander", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "charmeleon" and me.identity_key == "blazing_press" and sim.config.base_move_id(_move_base(sim, me, "slash")) == "slash" and me.signature_move_id == "flamethrower", "charmeleon identity fields and canonical Slash retained")
	var ember := _move_base(sim, me, "ember")
	var slash := _move_base(sim, me, "slash")
	# 点燃：40 像素外的火花命中
	en.position = me.position + Vector2(0, -180)
	var evs := _hit(sim, me, en, ember)
	var p := _procs(evs, "kindle")
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "kindle" and en.has_status("burn") and me.counter("heat") == 1, "ranged Ember ignites (burn + heat)")
	_check(_procs(evs, "ember_lunge").is_empty(), "the igniting Ember does not also lunge")
	# 劈开灼烧中的目标：热量 +2
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 20.0))
	_steps(sim, 1.3)
	sim.drain_events()
	evs = _hit(sim, me, en, slash)
	_check(_procs(evs, "stoke").size() == 1 and _procs(evs, "fan_flames").size() == 1 and me.counter("heat") == 3, "slashing a burning foe builds heat twice (3)")
	# 扑进：远处火花命中灼烧中的目标
	var s2 = _duel("charmander", 2)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.speed = 90.0
	e2.position = m2.position + Vector2(0, -200)
	s2.apply_status(e2, "burn", 3.0, m2.id)
	s2.drain_events()
	var ev2 := _hit(s2, m2, e2, ember)
	_check(_procs(ev2, "ember_lunge").size() == 1 and m2.has_status("haste") and _find(ev2, "knockback", {"unit_id": m2.id, "kind": "self_dash"}).size() == 1, "Ember on a burning foe: lunge in + haste")
	# 反制：躲开火花——没被点燃时火花只点燃不扑进，劈开也只 +1
	var s3 = _duel("charmander", 2)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	var ev3 := _hit(s3, m3, e3, slash)
	_check(_procs(ev3, "fan_flames").is_empty() and m3.counter("heat") == 1, "no burn: slash builds only 1 heat")
	# 猛火
	me.max_hp = 1000
	me.hp = 700
	me.identity_state["counters"] = {}
	evs = _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "blaze").is_empty(), "no blaze above half health")
	me.hp = 450
	evs = _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "blaze").size() == 1 and me.counter("heat") == 3 and me.has_status("haste"), "blaze below half: full heat + haste")
	# 反制：猛火冷却长，再次受击不会重复
	me.identity_state["counters"] = {}
	_steps(sim, 1.0)
	sim.drain_events()
	evs = _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "blaze").is_empty() and me.counter("heat") == 0, "blaze on cooldown")
	# 进化差异：小火龙在同样条件下没有猛火，火花也点不着
	var s0 = _duel("charmander", 1)
	var c0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	c0.max_hp = 1000
	c0.hp = 450
	var ev0 := _hit(s0, e0, c0, "canon_quick_attack")
	_check(_procs(ev0, "blaze").is_empty() and c0.counter("heat") == 0, "charmander has no blaze (evolution adds it)")
	e0.position = c0.position + Vector2(0, -180)
	_hit(s0, c0, e0, _move_base(s0, c0, "ember"))
	_check(not e0.has_status("burn"), "charmander's Ember never ignites (evolution adds burning)")
	# 进化保留热量（keep_on_evolve）
	s0.identity.counter_change(s0, c0, "heat", 2, true)
	s0.evolve_unit(c0)
	s0.drain_events()
	_check(c0.form_id == "charmeleon" and c0.identity_key == "blazing_press" and c0.counter("heat") == 2, "evolving keeps heat and switches identity")


func _t_charizard() -> void:
	var sim = _duel("charmander", 3)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "charizard" and me.identity_key == "inferno_burst" and me.signature_move_id == "blast_burn" and me.partner_skill_id == "blaze_dash@charizard", "charizard identity fields + tuned partner dash")
	var slash := _move_base(sim, me, "slash")
	sim.identity.counter_change(sim, me, "heat", 3, true)
	sim.drain_events()
	var before: int = int(sim.compute_damage(en, me, "canon_quick_attack")["amount"])
	var evs := _hit(sim, me, en, slash)
	var p := _procs(evs, "inferno_burst")
	_check(p.size() == 1 and String(p[0]["vfx"]) == "identity_charizard" and String(p[0].get("decision", "")) == "inferno_burst", "full heat Slash: inferno burst")
	_check(_dmg(evs, en.id, "identity:charmander:inferno_burst") > 0 and me.counter("heat") <= 1, "burst damage, heat consumed (%d left)" % me.counter("heat"))
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "inferno"})
	_check(zs.size() == 1 and bool(zs[0]["follow"]), "flame aura zone follows charizard")
	_check(me.temp_stance() == "overheat", "overheat after the burst")
	var after: int = int(sim.compute_damage(en, me, "canon_quick_attack")["amount"])
	_check(after > before, "overheat: takes more damage (%d > %d)" % [after, before])
	var tick: Array = []
	_steps(sim, 1.0, tick)
	_check(_dmg(tick, en.id, "identity:charmander:inferno_burst") > 0, "aura burns enemies that stay close")
	# 反制 1：爆发后拉开——离开火焰区不再受伤
	en.position = me.position + Vector2(0, -260)
	var far: Array = []
	_steps(sim, 1.2, far)
	_check(_dmg(far, en.id, "identity:charmander:inferno_burst") == 0, "after the burst, distance avoids the aura")
	# 反制 2：爆发前阻断——热量未满时劈开不爆；拉开距离让热量散掉
	var s2 = _duel("charmander", 3)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, m2, "heat", 1, true)
	var ev2 := _hit(s2, m2, e2, slash)
	_check(_procs(ev2, "inferno_burst").is_empty() and m2.counter("heat") == 2, "no burst before heat is full")
	_steps(s2, 5.2)
	s2.drain_events()
	_check(m2.counter("heat") == 0, "breaking contact lets the heat fade before the burst")
	# 进化差异：火恐龙满热量只是爪击追加，没有范围爆燃
	var s0 = _duel("charmander", 2)
	var c0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	s0.identity.counter_change(s0, c0, "heat", 3, true)
	var ev0 := _hit(s0, c0, e0, _move_base(s0, c0, "slash"))
	_check(_procs(ev0, "flare_claw").size() == 1 and _find(ev0, "zone_spawned").is_empty() and c0.temp_stance() == "", "charmeleon's full heat is a single claw (evolution adds the area eruption)")
	# 绝招命中：重新点燃并补满热量
	var s3 = _duel("charmander", 3)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	s3.identity.on_signature_hit(s3, m3, e3, "blast_burn")
	var ev3: Array = s3.drain_events()
	_check(_procs(ev3, "blast_ignite").size() == 1 and e3.has_status("burn") and m3.counter("heat") == 3, "Blast Burn re-ignites and refills heat")


# ---------------------------------------------------------------- 妙蛙种子线（Attacker）

func _t_bulbasaur() -> void:
	var sim = _duel("bulbasaur", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	en.position = me.position + Vector2(0, -170)
	_check(me.form_id == "bulbasaur" and me.role == "attacker" and me.move_style == "ranged" and me.identity_key == "seed_mark", "bulbasaur identity fields")
	var leaf := _move_of_kind(sim, me, "projectile")
	_check(sim.config.base_move_id(leaf) == "razor_leaf" and me.signature_move_id == "solar_beam@bulbasaur", "Razor Leaf kept, tuned Solar Beam")
	var plain: int = int(sim.compute_damage(me, en, leaf)["amount"])
	var evs := _hit(sim, me, en, leaf)
	_check(_procs(evs, "leech_mark").size() == 1 and en.has_status("exposed"), "first leaf plants the seed (exposed)")
	_check(_procs(evs, "leech_drain").is_empty(), "no drain on the seeding hit")
	_check(int(sim.compute_damage(me, en, leaf)["amount"]) > plain, "seeded target takes more damage")
	me.hp = me.max_hp - 30
	_steps(sim, 0.6)
	sim.drain_events()
	evs = _hit(sim, me, en, leaf)
	_check(_procs(evs, "leech_drain").size() == 1 and _dmg(evs, en.id, "identity:bulbasaur:leech_drain") > 0 and _find(evs, "heal", {"unit_id": me.id}).size() == 1, "hit on a seeded target drains (bonus + self heal)")
	# 反制：躲开叶子让种子过期——之后命中只会重新种下，不吸取
	_steps(sim, 6.0)
	sim.drain_events()
	_check(not en.has_status("exposed"), "seed expires")
	evs = _hit(sim, me, en, leaf)
	_check(_procs(evs, "leech_drain").is_empty() and _procs(evs, "leech_mark").size() == 1, "after the seed expired: only re-seed, no drain")


func _t_ivysaur() -> void:
	var sim = _duel("bulbasaur", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	en.position = me.position + Vector2(0, -180)
	_check(me.form_id == "ivysaur" and me.stance == "artillery" and me.identity_key == "bramble_pressure", "ivysaur identity fields")
	var leaf := _move_of_kind(sim, me, "projectile")
	var evs := _hit(sim, me, en, leaf)
	_check(_find(evs, "zone_spawned").is_empty(), "no thorns on the seeding hit")
	_steps(sim, 0.6)
	sim.drain_events()
	evs = _hit(sim, me, en, leaf)
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "bramble"})
	_check(_procs(evs, "bramble_patch").size() == 1 and zs.size() == 1, "leaf on a seeded target grows a bramble patch")
	_check(zs.size() == 1 and Vector2(zs[0]["position"]).distance_to(en.position) < 1.0, "patch at the target's feet")
	var tick: Array = []
	_steps(sim, 0.6, tick)
	_check(_dmg(tick, en.id, "identity:bulbasaur:bramble_patch") > 0 and en.has_status("slow"), "thorns hurt and slow inside")
	# 反制：走出荆棘区
	en.position = en.position + Vector2(160, 0)
	_steps(sim, 0.8)
	sim.drain_events()
	var out: Array = []
	_steps(sim, 1.0, out)
	_check(_dmg(out, en.id, "identity:bulbasaur:bramble_patch") == 0 and not en.has_status("slow"), "stepping out of the thorns avoids them")
	# 进化差异：妙蛙种子同样的两次命中不长荆棘
	var s0 = _duel("bulbasaur", 1)
	var b0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	var l0 := _move_of_kind(s0, b0, "projectile")
	_hit(s0, b0, e0, l0)
	_steps(s0, 0.6)
	s0.drain_events()
	_check(_find(_hit(s0, b0, e0, l0), "zone_spawned").is_empty(), "bulbasaur seeds never grow thorns (evolution adds them)")


func _t_venusaur() -> void:
	var sim = _duel("bulbasaur", 3)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	en.position = me.position + Vector2(0, -180)
	_check(me.form_id == "venusaur" and me.identity_key == "solar_bloom" and me.signature_move_id == "frenzy_plant", "venusaur identity fields")
	var leaf := _move_of_kind(sim, me, "projectile")
	var all: Array = []
	for i in 4:
		all.append_array(_hit(sim, me, en, leaf))
		_steps(sim, 0.6, all)
	var g := _procs(all, "sun_gather")
	_check(_procs(all, "sun_gain").size() == 3 and g.size() == 1 and String(g[0].get("decision", "")) == "charge_start", "three seeded hits gather sunlight, then charge")
	_check(_find(all, "zone_spawned", {"unit_id": me.id, "def_id": "solar_ring"}).size() == 1, "sunlight ring telegraphed at the target")
	# 再造一次，蓄力中的状态：不能动、不能打、受伤更多
	var s2 = _duel("bulbasaur", 3)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.position = m2.position + Vector2(0, -180)
	var open_dmg: int = int(s2.compute_damage(e2, m2, "canon_quick_attack")["amount"])
	s2.identity.counter_change(s2, m2, "sun", 2, true)
	s2.apply_status(e2, "exposed", 6.0, m2.id)
	s2.drain_events()
	var ev2 := _hit(s2, m2, e2, leaf)
	_check(_procs(ev2, "sun_gather").size() == 1 and m2.temp_stance() == "charge", "charging")
	_check(s2.identity.blocks_attack(m2) and s2.identity.blocks_movement(m2), "cannot act while charging")
	_check(int(s2.compute_damage(e2, m2, "canon_quick_attack")["amount"]) > open_dmg, "takes more damage while charging (dive window)")
	_steps(s2, 1.1)
	s2.drain_events()
	_check(m2.temp_stance() == "" and e2.has_status("slow") and m2.counter("bloom") == 1, "charge over, target still in the ring (slowed)")
	s2.identity.on_cast(s2, m2, leaf)
	var ev3: Array = s2.drain_events()
	var bloom := _procs(ev3, "solar_bloom")
	_check(bloom.size() == 1 and String(bloom[0].get("decision", "")) == "charge_release" and _dmg(ev3, e2.id, "identity:bulbasaur:solar_bloom") > 0, "next shot releases the bloom on a target inside the ring")
	# 反制：在绽放前离开日光圈
	var s3 = _duel("bulbasaur", 3)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	e3.position = m3.position + Vector2(0, -180)
	s3.identity.counter_change(s3, m3, "sun", 2, true)
	s3.apply_status(e3, "exposed", 6.0, m3.id)
	_hit(s3, m3, e3, leaf)
	e3.position = e3.position + Vector2(200, 0)
	_steps(s3, 1.1)
	s3.drain_events()
	s3.identity.on_cast(s3, m3, leaf)
	var ev4: Array = s3.drain_events()
	_check(_procs(ev4, "solar_bloom").is_empty() and _dmg(ev4, e3.id, "identity:bulbasaur:solar_bloom") == 0, "leaving the ring before the release avoids the bloom")
	_steps(s3, 5.2)
	_check(m3.counter("bloom") == 0, "the stored bloom fades if not released")
	# 进化差异：妙蛙草没有蓄力
	var s0 = _duel("bulbasaur", 2)
	var i0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	var l0 := _move_of_kind(s0, i0, "projectile")
	var ev0: Array = []
	for i in 4:
		ev0.append_array(_hit(s0, i0, e0, l0))
		_steps(s0, 0.6, ev0)
	_check(_procs(ev0, "sun_gather").is_empty() and i0.temp_stance() == "", "ivysaur never charges a bloom (evolution adds it)")


# ---------------------------------------------------------------- 绿毛虫线（Supporter）

func _t_caterpie() -> void:
	var sim = _duel("caterpie", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "caterpie" and me.role == "supporter" and me.stance == "close_controller" and me.move_style == "melee" and me.identity_key == "silk_snare", "caterpie identity fields")
	var silk := _move_base(sim, me, "canon_string_shot")
	_check(silk == "canon_string_shot@caterpie" and float(sim.config.move(silk)["cooldown"]) < 9.0, "tuned String Shot (shorter cooldown)")
	var tackle := _move_of_kind(sim, me, "melee")
	_check(tackle != "", "caterpie keeps a damaging Tackle (can finish a 1v1)")
	sim.apply_status(en, "speed_down_1", 3.0, me.id, silk)
	var evs: Array = sim.drain_events()
	var p := _procs(evs, "silk_bind")
	_check(p.size() == 1 and String(p[0]["vfx"]) == "identity_caterpie", "String Shot landing: silk bind")
	_check(en.has_status("slow") and me.has_status("haste"), "silk slows the target and speeds up caterpie's follow-up")
	me.hp = me.max_hp - 20
	evs = _hit(sim, me, en, tackle)
	_check(_procs(evs, "silk_tackle").size() == 1 and _find(evs, "heal", {"unit_id": me.id}).size() == 1, "tackling a silked target heals a little")
	# 反制：躲开吐丝——没有丝的目标不会被减速，撞击也不回血
	var s2 = _duel("caterpie", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.hp = m2.max_hp - 20
	var ev2 := _hit(s2, m2, e2, tackle)
	_check(_procs(ev2, "silk_tackle").is_empty() and not e2.has_status("slow"), "no silk: no slow, no heal")
	_check(float(s2.config.move(tackle).get("range", 0.0)) <= 60.0, "only short-range damage: fight it from range")
	# 支援：队友危险时给威胁吐丝
	var s3 = _sim(_cfg(), 13, _match2("caterpie", 1))
	_freeze(s3)
	var c3 = s3.get_active_unit("a1")
	var ally = s3.get_active_unit("a2")
	var foe = s3.get_active_unit("b1")
	c3.position = Vector2(200, 420)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 340)
	s3.get_active_unit("b2").position = Vector2(440, 60)
	ally.hp = int(ally.max_hp * 0.4)
	var ev3: Array = []
	_steps(s3, 0.6, ev3)
	_check(_procs(ev3, "silk_cover").size() == 1 and foe.has_status("speed_down_1"), "ally low: caterpie silks the nearest threat")


func _t_metapod() -> void:
	var sim = _duel("caterpie", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "metapod" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "iron_cocoon", "metapod identity fields")
	me.max_hp = 5000
	me.hp = 5000
	var all: Array = []
	for i in 4:
		all.append_array(_hit(sim, en, me, "canon_quick_attack"))
		_steps(sim, 0.85, all)
	_check(_procs(all, "hard_layer").size() == 4 and me.counter("hard") == 4 and _procs(all, "iron_cocoon").is_empty(), "every hit hardens (4 layers)")
	var open_dmg: int = int(sim.compute_damage(en, me, "canon_quick_attack")["amount"])
	var evs := _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "iron_cocoon").size() == 1 and me.temp_stance() == "cocoon" and me.counter("hard") == 0, "fifth hit locks it into the iron cocoon")
	_check(_find(evs, "heal", {"unit_id": me.id}).size() == 1 and sim.identity.blocks_movement(me), "cocoon heals and roots metapod")
	_check(me.has_status("protect"), "cocoon briefly protects metapod after the fifth hit")
	var shut: int = int(sim.compute_damage(en, me, "canon_quick_attack")["amount"])
	_check(shut * 2 <= open_dmg + 1, "cocoon halves damage (%d vs %d)" % [shut, open_dmg])
	# 反制：停手让硬化层散掉
	var s2 = _duel("caterpie", 2)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.max_hp = 5000
	m2.hp = 5000
	for i in 3:
		_hit(s2, e2, m2, "canon_quick_attack")
		_steps(s2, 0.85)
	s2.drain_events()
	_check(m2.counter("hard") == 3, "three layers")
	_steps(s2, 5.2)
	s2.drain_events()
	_check(m2.counter("hard") == 0, "pausing the attack lets the layers fade")
	var ev2 := _hit(s2, e2, m2, "canon_quick_attack")
	_check(_procs(ev2, "iron_cocoon").is_empty() and m2.temp_stance() == "", "no cocoon after the layers faded")
	# 进化差异：绿毛虫被打不硬化
	var s0 = _duel("caterpie", 1)
	var c0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	c0.max_hp = 5000
	c0.hp = 5000
	var ev0 := _hit(s0, e0, c0, "canon_quick_attack")
	_check(_procs(ev0, "hard_layer").is_empty() and c0.counter("hard") == 0, "caterpie does not harden (evolution turns it defensive)")


func _t_butterfree() -> void:
	var sim = _duel("caterpie", 3)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	en.position = me.position + Vector2(0, -150)
	_check(me.form_id == "butterfree" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "powder_storm", "butterfree identity fields")
	var powder := _move_base(sim, me, "canon_sleep_powder")
	var conf := _move_of_kind(sim, me, "projectile")
	_check(powder == "canon_sleep_powder@butterfree" and conf == "canon_confusion@butterfree", "tuned Sleep Powder + Confusion")
	sim.apply_status(en, "sleep", 1.8, me.id, powder)
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "powder_cloud").size() == 1, "sleep lands: powder cloud")
	_check(_find(evs, "zone_spawned", {"def_id": "powder_cloud", "affects": "enemy"}).size() == 1 and _find(evs, "zone_spawned", {"def_id": "scale_dust", "affects": "ally"}).size() == 1, "slowing cloud on the target + healing scales on itself")
	_steps(sim, 0.3)
	sim.drain_events()
	_check(en.has_status("slow") and en.has_status("sleep"), "target inside the cloud is slowed (and still asleep: the cloud deals no damage)")
	evs = _hit(sim, me, en, conf)
	_check(_procs(evs, "psy_flutter").size() == 1 and en.has_status("attack_down_1"), "Confusion on a slowed target lowers its attack")
	# 反制 1：在粉云外——不减速，念力也不降攻
	var s2 = _duel("caterpie", 3)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.position = m2.position + Vector2(0, -150)
	s2.apply_status(e2, "sleep", 1.8, m2.id, powder)
	s2.remove_status(e2, "sleep", "woke")
	e2.position = e2.position + Vector2(170, 0)
	_steps(s2, 1.0)
	s2.drain_events()
	_check(not e2.has_status("slow"), "outside the cloud: no slow")
	var ev2 := _hit(s2, m2, e2, conf)
	_check(_procs(ev2, "psy_flutter").is_empty(), "no attack drop outside the cloud")
	# 反制 2：打断催眠粉前摇——没有睡眠就没有粉云
	var s3 = _duel("caterpie", 3)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	e3.position = m3.position + Vector2(0, -150)
	m3.action_cooldown = 0.0
	s3._unit_ai._start_skill(s3, m3, powder, e3.id, e3.position, false)
	_check(m3.state == "attacking" and m3.current_move_id == powder, "sleep powder wind-up started")
	s3.apply_status(m3, "stun", 0.8, e3.id)
	var ev3: Array = []
	_steps(s3, 1.0, ev3)
	_check(not e3.has_status("sleep") and _procs(ev3, "powder_cloud").is_empty(), "interrupting the wind-up stops the powder cloud")
	# 不被打断时前摇结束即睡眠 + 粉云
	var s4 = _duel("caterpie", 3)
	var m4 = s4.get_active_unit("player")
	var e4 = s4.get_active_unit("opponent")
	e4.position = m4.position + Vector2(0, -150)
	m4.action_cooldown = 0.0
	s4._unit_ai._start_skill(s4, m4, powder, e4.id, e4.position, false)
	var ev4: Array = []
	_steps(s4, 1.0, ev4)
	_check(e4.has_status("sleep") and _procs(ev4, "powder_cloud").size() == 1, "uninterrupted wind-up: sleep + powder cloud")


# ---------------------------------------------------------------- 独角虫线（Speedster）

func _t_weedle() -> void:
	var sim = _duel("weedle", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 60.0
	_check(me.form_id == "weedle" and me.role == "speedster" and me.stance == "flanker" and me.identity_key == "venom_prime", "weedle identity fields")
	var sting := _move_base(sim, me, "canon_poison_sting")
	_check(sting == "canon_poison_sting@weedle", "tuned Poison Sting")
	var evs := _hit(sim, me, en, sting)
	_check(en.has_status("poisoned") and _procs(evs, "venom_layer").size() == 1 and en.stacks_of("toxic") == 1, "sting poisons and layers Toxic (1)")
	_check(_procs(evs, "needle_hop").is_empty(), "no hop before two layers")
	_steps(sim, 0.95)
	sim.drain_events()
	evs = _hit(sim, me, en, sting)
	_check(en.stacks_of("toxic") == 2 and _procs(evs, "needle_hop").is_empty(), "Toxic 2")
	_steps(sim, 0.95)
	sim.drain_events()
	var d0: float = me.position.distance_to(en.position)
	evs = _hit(sim, me, en, sting)
	_check(_procs(evs, "needle_hop").size() == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "two Toxic layers: weedle hops away")
	_motion(sim, me, 10)
	_check(me.position.distance_to(en.position) > d0 + 40.0, "weedle backed off (%.1f)" % (me.position.distance_to(en.position) - d0))
	# 反制：避开一阵子，剧毒消退，之后命中不再跳开
	var s2 = _duel("weedle", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.speed = 60.0
	s2.apply_status(e2, "toxic", 6.0, m2.id)
	s2.apply_status(e2, "toxic", 6.0, m2.id)
	_steps(s2, 6.3)
	s2.drain_events()
	_check(e2.stacks_of("toxic") == 0, "Toxic wears off")
	var ev2 := _hit(s2, m2, e2, sting)
	_check(_procs(ev2, "needle_hop").is_empty(), "no hop once Toxic faded")


func _t_kakuna() -> void:
	var sim = _duel("weedle", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "kakuna" and me.stance == "bulwark" and me.identity_key == "barbed_cocoon" and me.role == "speedster", "kakuna identity fields (role stays speedster)")
	me.max_hp = 5000
	me.hp = 5000
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 10.0))
	var hp0: int = en.hp
	var evs := _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "barb_shell").size() == 1 and en.has_status("poisoned") and en.hp < hp0, "melee attacker gets poisoned and pricked back")
	# 反制：远程施压不会被倒刺
	var s2 = _duel("weedle", 2)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.max_hp = 5000
	m2.hp = 5000
	e2.position = m2.position + Vector2(0, -200)
	var ev2 := _hit(s2, e2, m2, "canon_thunder_shock@pikachu")
	_check(_procs(ev2, "barb_shell").is_empty() and not e2.has_status("poisoned"), "ranged pressure ignores the barbs")
	# 保命：低血硬化
	m2.hp = 2000
	_steps(s2, 1.1)
	s2.drain_events()
	ev2 = _hit(s2, e2, m2, "canon_thunder_shock@pikachu")
	_check(_procs(ev2, "harden_hold").size() == 1 and m2.has_shield() and m2.has_status("fortify"), "low health: harden (shield + fortify)")
	# 进化差异：独角虫没有倒刺
	var s0 = _duel("weedle", 1)
	var w0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	w0.max_hp = 5000
	w0.hp = 5000
	var ev0 := _hit(s0, e0, w0, "canon_quick_attack")
	_check(_procs(ev0, "barb_shell").is_empty() and not e0.has_status("poisoned"), "weedle has no barbs (evolution adds survival)")


func _t_beedrill() -> void:
	var sim = _duel("weedle", 3)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 90.0
	_check(me.form_id == "beedrill" and me.stance == "flanker" and me.identity_key == "stinger_raid", "beedrill identity fields")
	var jab := _move_base(sim, me, "canon_poison_jab")
	_check(jab == "canon_poison_jab@beedrill", "tuned Poison Jab")
	var evs := _hit(sim, me, en, jab)
	_check(_procs(evs, "fell_strike").is_empty() and en.stacks_of("toxic") == 1, "first jab: Toxic 1, no strike")
	_steps(sim, 0.95)
	sim.drain_events()
	_hit(sim, me, en, jab)
	_steps(sim, 0.95)
	sim.drain_events()
	var d0: float = me.position.distance_to(en.position)
	evs = _hit(sim, me, en, jab)
	var bonus := _dmg(evs, en.id, "identity:weedle:fell_strike")
	_check(_procs(evs, "fell_strike").size() == 1 and String(_procs(evs, "fell_strike")[0].get("decision", "")) == "strike_retreat", "two Toxic layers: strike_retreat")
	_check(bonus > 0 and me.has_status("haste") and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "bonus damage (%d), haste and a dash away" % bonus)
	_motion(sim, me, 10)
	_check(me.position.distance_to(en.position) > d0 + 80.0, "beedrill retreated (%.1f)" % (me.position.distance_to(en.position) - d0))
	# 反制：保护被标记的目标（护盾）——突刺伤害明显降低
	var s2 = _duel("weedle", 3)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.speed = 90.0
	s2.apply_status(e2, "poisoned", 3.0, m2.id)
	s2.apply_status(e2, "toxic", 6.0, m2.id)
	s2.apply_status(e2, "toxic", 6.0, m2.id)
	s2.apply_shield(e2, 3.0, 0.5)
	s2.drain_events()
	var ev2 := _hit(s2, m2, e2, jab)
	var shielded := _dmg(ev2, e2.id, "identity:weedle:fell_strike")
	_check(shielded > 0 and shielded < bonus, "shielding the marked target blunts the strike (%d < %d)" % [shielded, bonus])
	# 进化差异：独角虫叠满剧毒只会跳开，没有追加伤害
	var s0 = _duel("weedle", 1)
	var w0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	w0.speed = 60.0
	s0.apply_status(e0, "toxic", 6.0, w0.id)
	s0.apply_status(e0, "toxic", 6.0, w0.id)
	s0.drain_events()
	var ev0 := _hit(s0, w0, e0, _move_base(s0, w0, "canon_poison_sting"))
	_check(_procs(ev0, "needle_hop").size() == 1 and _find(ev0, "damage", {"identity": true}).is_empty(), "weedle only hops (evolution adds the burst)")


# ---------------------------------------------------------------- 波波线（Speedster）

func _t_pidgey() -> void:
	var sim = _duel("pidgey", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 80.0
	_check(me.form_id == "pidgey" and me.role == "speedster" and me.identity_key == "circling_swoop", "pidgey identity fields")
	var qa := _move_base(sim, me, "canon_quick_attack")
	_check(qa == "canon_quick_attack@pidgey", "tuned Quick Attack")
	# 盘旋：累计移动 220 像素
	var evs: Array = []
	_walk(sim, me, Vector2.RIGHT, 4.0, 30, evs)
	_check(_procs(evs, "circle_up").is_empty() and me.counter("dive") == 0, "not enough circling yet")
	_walk(sim, me, Vector2.LEFT, 4.0, 30, evs)
	_check(_procs(evs, "circle_up").size() == 1 and me.counter("dive") == 1, "after circling: dive primed")
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 20.0))
	var y0: float = me.position.y
	evs = _hit(sim, me, en, qa)
	var p := _procs(evs, "swoop")
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "swoop" and _dmg(evs, en.id, "identity:pidgey:swoop") > 0, "primed Quick Attack: swoop bonus")
	_check(me.counter("dive") == 0 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "dive spent, pidgey flies off")
	_motion(sim, me, 12)
	_check(me.position.y > y0 + 60.0, "pidgey left after the swoop (%.1f)" % (me.position.y - y0))
	# 反制 1：不让它盘旋（定住 / 区域控制）——直接出手没有俯冲
	var s2 = _duel("pidgey", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	_steps(s2, 3.0)
	s2.drain_events()
	var ev2 := _hit(s2, m2, e2, qa)
	_check(_procs(ev2, "swoop").is_empty(), "no circling: plain Quick Attack")
	# 反制 2：蓄势会散（3.5 秒内不俯冲）
	s2.identity.counter_change(s2, m2, "dive", 1, true)
	_steps(s2, 3.7)
	_check(m2.counter("dive") == 0, "primed dive fades if it cannot find an opening")


func _t_pidgeot() -> void:
	# 比比鸟：俯冲变成范围 + 减速；第二个敌人在 70 半径外不受影响，大比鸟的 110 半径能覆盖
	for stage in [2, 3]:
		var sim = _sim(_cfg(), 21, _match2("pidgey", stage))
		_freeze(sim)
		var me = sim.get_active_unit("a1")
		me.speed = 80.0
		var b1 = sim.get_active_unit("b1")
		var b2 = sim.get_active_unit("b2")
		sim.get_active_unit("a2").position = Vector2(60, 600)
		me.position = Vector2(240, 420)
		b1.position = Vector2(240, 420 - me.radius - b1.radius - 20.0)
		b2.position = b1.position + Vector2(100, 0)
		for b in [b1, b2]:
			b.max_hp = BIG_HP
			b.hp = BIG_HP
		me.target_id = b1.id
		sim.identity.reset_positions(sim)
		var form: String = "pidgeotto" if stage == 2 else "pidgeot"
		_check(me.form_id == form, "%s form" % form)
		var qa := _move_base(sim, me, "canon_quick_attack")
		_check(qa != "" and _move_of_kind(sim, me, "projectile") != "", "%s keeps Quick Attack for the swoop (plus a ranged poke)" % form)
		sim.identity.counter_change(sim, me, "dive", 1, true)
		var evs := _hit(sim, me, b1, qa)
		_check(_procs(evs, "swoop").size() == 1 and b1.has_status("slow") and _find(evs, "knockback", {"unit_id": b1.id, "kind": "knockback"}).is_empty(), "%s swoop keeps the slowed target close" % form)
		var splash := _dmg(evs, b2.id, "identity:pidgey:swoop")
		if stage == 2:
			_check(splash == 0, "pidgeotto's swoop (70 px) misses an enemy 100 px away")
			# 范围内的第二个敌人会被扫到
			var s2 = _sim(_cfg(), 22, _match2("pidgey", 2))
			_freeze(s2)
			var m2 = s2.get_active_unit("a1")
			var c1 = s2.get_active_unit("b1")
			var c2 = s2.get_active_unit("b2")
			m2.position = Vector2(240, 420)
			c1.position = Vector2(240, 420 - m2.radius - c1.radius - 20.0)
			c2.position = c1.position + Vector2(50, 0)
			s2.identity.counter_change(s2, m2, "dive", 1, true)
			var ev2 := _hit(s2, m2, c1, qa)
			_check(_dmg(ev2, c2.id, "identity:pidgey:swoop") > 0, "pidgeotto's wider swoop hits a nearby second enemy")
		else:
			_check(splash > 0 and b2.has_status("slow"), "pidgeot's widest swoop reaches 100 px and slows")
	# 大比鸟：暴风命中后立刻准备下一次俯冲
	var s3 = _duel("pidgey", 3)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	_check(m3.signature_move_id == "canon_hurricane", "pidgeot ultimate is Hurricane")
	s3.identity.on_signature_hit(s3, m3, e3, "canon_hurricane")
	var ev3: Array = s3.drain_events()
	_check(_procs(ev3, "updraft").size() == 1 and m3.counter("dive") == 1, "Hurricane hit primes the next dive")
	# 进化差异：波波的俯冲只打单体
	var s0 = _sim(_cfg(), 23, _match2("pidgey", 1))
	_freeze(s0)
	var p0 = s0.get_active_unit("a1")
	var d1 = s0.get_active_unit("b1")
	var d2 = s0.get_active_unit("b2")
	p0.position = Vector2(240, 420)
	d1.position = Vector2(240, 420 - p0.radius - d1.radius - 20.0)
	d2.position = d1.position + Vector2(40, 0)
	s0.identity.counter_change(s0, p0, "dive", 1, true)
	var ev0 := _hit(s0, p0, d1, _move_base(s0, p0, "canon_quick_attack"))
	_check(_dmg(ev0, d1.id, "identity:pidgey:swoop") > 0 and _dmg(ev0, d2.id, "identity:pidgey:swoop") == 0, "pidgey's swoop is single-target (evolution widens it)")


# ---------------------------------------------------------------- 小拉达线（Speedster）

func _t_rattata() -> void:
	var sim = _duel("rattata", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 96.0
	_check(me.form_id == "rattata" and me.role == "speedster" and me.identity_key == "nibble_probe", "rattata identity fields")
	var qa := _move_base(sim, me, "canon_quick_attack")
	_check(qa == "canon_quick_attack@rattata" and float(sim.config.move(qa)["action_start_interval"]) < 1.8 and sim.action_interval_multiplier(me) < 1.0, "high-frequency bites")
	var evs := _hit(sim, me, en, qa)
	_check(_procs(evs, "probe_bite").size() == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and me.counter("gnaw") == 1, "each bite hops back (probe) and gnaws")
	for i in 2:
		_steps(sim, 0.65)
		sim.drain_events()
		_hit(sim, me, en, qa)
	_check(me.counter("gnaw") == 3, "three gnaws")
	_steps(sim, 0.65)
	sim.drain_events()
	evs = _hit(sim, me, en, qa)
	_check(_procs(evs, "gnaw_break").size() == 1 and en.has_status("defense_down_1"), "gnawing wears the target's defense down")
	_check(_procs(evs, "blood_scent").is_empty() and not me.has_status("haste"), "healthy target: no chase frenzy")
	# 残血：加速追击但变得鲁莽
	var s2 = _duel("rattata", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.hp = int(BIG_HP * 0.35)
	var normal: int = int(s2.compute_damage(e2, m2, "canon_quick_attack")["amount"])
	var ev2 := _hit(s2, m2, e2, qa)
	_check(_procs(ev2, "blood_scent").size() == 1 and m2.has_status("haste") and m2.temp_stance() == "reckless", "low-health target: haste + reckless chase")
	var reckless: int = int(s2.compute_damage(e2, m2, "canon_quick_attack")["amount"])
	_check(reckless > normal, "counter: punish the over-chase, reckless rattata takes more (%d > %d)" % [reckless, normal])
	_check(not s2.identity.blocks_attack(m2) and not s2.identity.blocks_movement(m2), "the frenzy does not stop it from chasing")


func _t_raticate() -> void:
	var sim = _sim(_cfg(), 31, _match(["rattata"], ["pikachu", "squirtle"], 2, 1))
	_freeze(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 400)
	en.position = Vector2(240, 400 - me.radius - en.radius - 20.0)
	en.max_hp = 1000
	en.hp = 450
	_check(me.form_id == "raticate" and me.identity_key == "hyper_hunt", "raticate identity fields")
	var crunch := _move_base(sim, me, "canon_crunch")
	_check(crunch == "canon_crunch@raticate", "tuned Crunch")
	var evs := _hit(sim, me, en, crunch)
	_check(_procs(evs, "hyper_hunt").size() == 1 and _dmg(evs, en.id, "identity:rattata:hyper_hunt") > 0 and me.temp_stance() == "reckless", "below half health: hunt bonus + reckless")
	# 击倒：回血并加速
	me.hp = me.max_hp / 2
	en.hp = 5
	var hp0: int = me.hp
	me.identity_state["icd"] = {}
	evs = _hit(sim, me, en, crunch)
	_check(_procs(evs, "scavenge").size() == 1 and me.hp > hp0 and me.has_status("haste"), "knockout: scavenge heal + haste")
	# 进化差异：小拉达在 45% 时不会猎杀
	var s0 = _duel("rattata", 1)
	var r0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	e0.hp = int(BIG_HP * 0.45)
	var ev0 := _hit(s0, r0, e0, _move_base(s0, r0, "canon_quick_attack"))
	_check(_procs(ev0, "blood_scent").is_empty() and _find(ev0, "damage", {"identity": true}).is_empty(), "rattata ignores a 45% target (raticate hunts from 50% with bonus damage)")
	# 反制：保持高血量
	var s2 = _duel("rattata", 2)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var ev2 := _hit(s2, m2, e2, _move_base(s2, m2, "canon_crunch"))
	_check(_procs(ev2, "hyper_hunt").is_empty(), "healthy targets do not trigger the hunt")


# ---------------------------------------------------------------- 烈雀线（Speedster）

func _t_spearow() -> void:
	var sim = _duel("spearow", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "spearow" and me.role == "speedster" and me.stance == "charger" and me.identity_key == "runup_peck", "spearow identity fields")
	var peck := _move_base(sim, me, "canon_peck")
	_check(peck == "canon_peck@spearow", "tuned Peck")
	# 原地啄：没有动量
	var evs := _hit(sim, me, en, peck)
	_check(_procs(evs, "peck_strike").is_empty() and _procs(evs, "skewer").is_empty() and _find(evs, "damage", {"identity": true}).is_empty(), "standing peck: no momentum bonus")
	# 短助跑：1 层
	var s1 = _duel("spearow", 1)
	var m1 = s1.get_active_unit("player")
	var e1 = s1.get_active_unit("opponent")
	var ev1: Array = []
	_walk(s1, m1, Vector2.RIGHT, 5.0, 18, ev1)
	_check(m1.counter("momentum") == 1, "short run-up: 1 momentum")
	ev1 = _hit(s1, m1, e1, peck)
	var short := _dmg(ev1, e1.id, "identity:spearow:peck_strike")
	_check(_procs(ev1, "peck_strike").size() == 1 and short > 0, "peck_strike after a short run (%d)" % short)
	# 长助跑：3 层 → 贯穿啄击 + 减速
	var s2 = _duel("spearow", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var ev2: Array = []
	m2.position = Vector2(60, 400)
	_walk(s2, m2, Vector2.RIGHT, 5.0, 50, ev2)
	_check(_procs(ev2, "run_up").size() >= 3 and m2.counter("momentum") == 3, "long run-up: 3 momentum")
	e2.position = m2.position + Vector2(0, -(m2.radius + e2.radius + 20.0))
	ev2 = _hit(s2, m2, e2, peck)
	var long := _dmg(ev2, e2.id, "identity:spearow:skewer")
	_check(_procs(ev2, "skewer").size() == 1 and e2.has_status("slow") and _find(ev2, "knockback", {"unit_id": e2.id, "kind": "knockback"}).is_empty(), "full momentum: skewer slows without pushing away")
	_check(long > short * 2, "the farther the run, the harder the peck (%d vs %d)" % [long, short])
	_check(m2.counter("momentum") == 0, "momentum spent")
	# 反制：横向躲开、逼它停下——动量一层层衰减
	var s3 = _duel("spearow", 1)
	var m3 = s3.get_active_unit("player")
	s3.identity.counter_change(s3, m3, "momentum", 3, true)
	_steps(s3, 1.3)
	_check(m3.counter("momentum") == 2, "momentum decays one stack after stopping")
	_steps(s3, 2.5)
	_check(m3.counter("momentum") == 0, "fully decayed")


func _t_fearow() -> void:
	var sim = _duel("spearow", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "fearow" and me.identity_key == "drill_lance", "fearow identity fields")
	var drill := _move_base(sim, me, "canon_drill_run")
	_check(drill == "canon_drill_run@fearow", "tuned Drill Run")
	# 3 层：大嘴雀只算普通追加（烈雀 3 层就是贯穿）
	sim.identity.counter_change(sim, me, "momentum", 3, true)
	var evs := _hit(sim, me, en, drill)
	_check(_procs(evs, "skewer").is_empty() and _procs(evs, "peck_strike").size() == 1, "3 momentum: only peck_strike for fearow")
	_steps(sim, 1.1)
	sim.drain_events()
	sim.identity.counter_change(sim, me, "momentum", 4, true)
	evs = _hit(sim, me, en, drill)
	_check(_procs(evs, "skewer").size() == 1 and en.has_status("defense_down_1") and en.has_status("slow") and _find(evs, "knockback", {"unit_id": en.id}).is_empty(), "4 momentum: armor-breaking skewer holds target in reach")
	var ev_walk: Array = []
	var s2 = _duel("spearow", 2)
	var m2 = s2.get_active_unit("player")
	m2.position = Vector2(40, 400)
	_walk(s2, m2, Vector2.RIGHT, 5.0, 70, ev_walk)
	_check(m2.counter("momentum") == 4, "fearow stores up to 4 momentum")


# ---------------------------------------------------------------- 阿柏蛇线（All-Rounder）

func _t_ekans() -> void:
	var sim = _duel("ekans", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 30.0))
	_check(me.form_id == "ekans" and me.role == "all_rounder" and me.stance == "grappler" and me.identity_key == "coil_squeeze", "ekans identity fields")
	var bite := _move_base(sim, me, "canon_bite")
	_check(bite == "canon_bite@ekans", "tuned Bite")
	var evs := _hit(sim, me, en, bite)
	_check(_procs(evs, "coil_wrap").size() == 1 and en.has_status("slow") and me.counter("coil") == 1, "point-blank Bite wraps (slow + coil)")
	_check(_procs(evs, "squeeze").is_empty(), "no squeeze on the wrapping bite")
	_steps(sim, 1.0)
	sim.drain_events()
	evs = _hit(sim, me, en, bite)
	_check(_procs(evs, "squeeze").size() == 1 and _dmg(evs, en.id, "identity:ekans:squeeze") > 0 and me.has_status("haste"), "bite on a wrapped target squeezes (bonus + faster bites)")
	# 反制：在两次缠绕之间挣脱——减速结束后的空档里咬不出绞紧，也还不能再缠
	_steps(sim, 1.7)
	sim.drain_events()
	_check(not en.has_status("slow"), "the wrap wears off")
	evs = _hit(sim, me, en, bite)
	_check(_procs(evs, "squeeze").is_empty() and _procs(evs, "coil_wrap").is_empty(), "escape window: no squeeze, wrap still on cooldown")
	# 反制：没有远程伤害
	var ranged := false
	for m in me.move_ids:
		var mv: Dictionary = sim.config.move(m)
		ranged = ranged or (String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0)
	_check(not ranged, "no ranged damage: poke it from range")
	# 不贴身的命中不会缠绕
	var s2 = _duel("ekans", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.position = m2.position + Vector2(0, -(m2.radius + e2.radius + 70.0))
	var ev2 := _hit(s2, m2, e2, bite)
	_check(_procs(ev2, "coil_wrap").is_empty(), "no wrap from outside contact range")


func _t_arbok() -> void:
	var sim = _sim(_cfg(), 41, _match2("ekans", 2))
	_freeze(sim)
	var me = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	sim.get_active_unit("a2").position = Vector2(60, 600)
	me.position = Vector2(240, 420)
	b1.position = Vector2(240, 420 - me.radius - b1.radius - 30.0)
	b2.position = Vector2(300, 400)
	for b in [b1, b2]:
		b.max_hp = BIG_HP
		b.hp = BIG_HP
	me.target_id = b1.id
	_check(me.form_id == "arbok" and me.identity_key == "constrictor_zone", "arbok identity fields")
	var crunch := _move_base(sim, me, "canon_crunch")
	var evs := _hit(sim, me, b1, crunch)
	_check(_procs(evs, "coil_wrap").size() == 1 and b1.has_status("slow") and b2.has_status("slow"), "arbok's wrap slows everyone nearby")
	# 互瞪命中：展开跟随自身的压迫区 + 坚守
	var s2 = _duel("ekans", 2)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	e2.position = m2.position + Vector2(0, -(m2.radius + e2.radius + 60.0))
	s2.apply_status(e2, "paralysis", 2.5, m2.id, "canon_glare")
	var ev2: Array = s2.drain_events()
	var zs := _find(ev2, "zone_spawned", {"unit_id": m2.id, "def_id": "menace"})
	_check(_procs(ev2, "menace_zone").size() == 1 and zs.size() == 1 and bool(zs[0]["follow"]) and m2.has_status("fortify"), "Glare lands: menace zone around arbok + fortify")
	s2.remove_status(e2, "paralysis", "woke")
	_steps(s2, 0.6)
	_check(e2.has_status("slow"), "enemies inside the menace zone are slowed")
	# 反制：在压迫区外风筝
	e2.position = m2.position + Vector2(0, -260)
	_steps(s2, 1.0)
	_check(not e2.has_status("slow"), "outside the menace zone: no slow")
	# 进化差异：阿柏蛇的缠绕只减速单体
	var s0 = _sim(_cfg(), 42, _match2("ekans", 1))
	_freeze(s0)
	var k0 = s0.get_active_unit("a1")
	var c1 = s0.get_active_unit("b1")
	var c2 = s0.get_active_unit("b2")
	k0.position = Vector2(240, 420)
	c1.position = Vector2(240, 420 - k0.radius - c1.radius - 30.0)
	c2.position = Vector2(300, 400)
	_hit(s0, k0, c1, _move_base(s0, k0, "canon_bite"))
	_check(c1.has_status("slow") and not c2.has_status("slow"), "ekans wraps a single target (evolution widens it)")


# ---------------------------------------------------------------- 穿山鼠线（Defender）

func _t_sandshrew() -> void:
	var sim = _duel("sandshrew", 1)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 65.0
	me.max_hp = 5000
	me.hp = 5000
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 20.0))
	_check(me.form_id == "sandshrew" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "curl_roll", "sandshrew identity fields")
	# 先滚不起来：没有蜷缩
	sim.identity.on_windup(sim, en, "canon_quick_attack")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "roll_out").is_empty(), "no roll before it has curled")
	var open_dmg: int = int(sim.compute_damage(en, me, "canon_quick_attack")["amount"])
	evs = _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "curl_up").size() == 1 and me.temp_stance() == "brace" and me.counter("curl") == 1, "melee hit: curls up (brace + curl)")
	_check(int(sim.compute_damage(en, me, "canon_quick_attack")["amount"]) < open_dmg, "curled: takes less from the front")
	var y0: float = en.position.y
	sim.identity.on_windup(sim, en, "canon_quick_attack")
	evs = sim.drain_events()
	var p := _procs(evs, "roll_out")
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "roll_out" and _dmg(evs, en.id, "identity:sandshrew:roll_out") > 0, "next close wind-up: roll out")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and me.counter("curl") == 0, "attacker knocked away, curl spent")
	_steps(sim, 0.4)
	_check(en.position.y < y0 - 50.0, "attacker pushed back (%.1f)" % (y0 - en.position.y))
	# 反制 1：远程拉扯——远处的攻击不会让它蜷缩，远处的前摇也不会被滚
	var s2 = _duel("sandshrew", 1)
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.max_hp = 5000
	m2.hp = 5000
	e2.position = m2.position + Vector2(0, -200)
	var ev2 := _hit(s2, e2, m2, "canon_thunder_shock@pikachu")
	_check(_procs(ev2, "curl_up").is_empty() and m2.counter("curl") == 0, "ranged hits never make it curl")
	s2.identity.counter_change(s2, m2, "curl", 1, true)
	s2.identity.on_windup(s2, e2, "canon_thunder_shock@pikachu")
	_check(_procs(s2.drain_events(), "roll_out").is_empty(), "wind-ups outside 60 px are not rolled")
	# 反制 2：滚撞有冷却
	var s3 = _duel("sandshrew", 1)
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	m3.speed = 65.0
	e3.position = m3.position + Vector2(0, -(m3.radius + e3.radius + 20.0))
	s3.identity.counter_change(s3, m3, "curl", 2, true)
	s3.identity.on_windup(s3, e3, "canon_quick_attack")
	s3.drain_events()
	e3.position = m3.position + Vector2(0, -(m3.radius + e3.radius + 20.0))
	s3.identity.on_windup(s3, e3, "canon_quick_attack")
	_check(_procs(s3.drain_events(), "roll_out").is_empty(), "roll out on cooldown after one use")


func _t_sandslash() -> void:
	var sim = _duel("sandshrew", 2)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.max_hp = 5000
	me.hp = 5000
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 20.0))
	_check(me.form_id == "sandslash" and me.stance == "guardian" and me.identity_key == "spike_roll_guard", "sandslash identity fields")
	var evs := _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "curl_up").size() == 1 and _procs(evs, "spiked_curl").is_empty(), "first melee hit curls")
	_steps(sim, 0.65)
	sim.drain_events()
	var hp0: int = en.hp
	evs = _hit(sim, en, me, "canon_quick_attack")
	_check(_procs(evs, "spiked_curl").size() == 1 and en.hp < hp0, "hitting the curled sandslash reflects damage (spikes)")
	sim.identity.on_windup(sim, en, "canon_quick_attack")
	evs = sim.drain_events()
	_check(_procs(evs, "roll_out").size() == 1 and en.has_status("slow"), "spike roll knocks away and slows")
	# 护卫滚撞：队友危险时滚向攻击它的敌人
	var s2 = _sim(_cfg(), 51, _match2("sandshrew", 2))
	_freeze(s2)
	var g = s2.get_active_unit("a1")
	var ally = s2.get_active_unit("a2")
	var foe = s2.get_active_unit("b1")
	g.speed = 70.0
	s2.get_active_unit("b2").position = Vector2(440, 40)
	g.position = Vector2(200, 460)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 360)
	ally.hp = int(ally.max_hp * 0.4)
	var x0: Vector2 = foe.position
	var ev2: Array = []
	_steps(s2, 0.6, ev2)
	var gr := _procs(ev2, "rolling_guard")
	_check(gr.size() == 1 and String(gr[0].get("decision", "")) == "guard_roll" and String(gr[0]["target_id"]) == foe.id, "ally low: guard roll into the ally's attacker")
	_check(_find(ev2, "knockback", {"unit_id": foe.id, "kind": "knockback"}).size() == 1 and _find(ev2, "knockback", {"unit_id": g.id, "kind": "self_dash"}).size() == 1 and foe.has_status("slow"), "sandslash rolls in, attacker knocked back and slowed")
	_steps(s2, 0.4)
	_check(foe.position.distance_to(x0) > 50.0, "attacker pushed off the ally")
	# 反制：把队友引离（离开 ally_low 条件）/ 冷却期——再次危险不会立刻护卫
	var ev3: Array = []
	_steps(s2, 2.0, ev3)
	_check(_procs(ev3, "rolling_guard").is_empty(), "guard roll on cooldown")
	# 进化差异：穿山鼠没有反刺与护卫滚撞
	var s0 = _duel("sandshrew", 1)
	var m0 = s0.get_active_unit("player")
	var e0 = s0.get_active_unit("opponent")
	m0.max_hp = 5000
	m0.hp = 5000
	e0.position = m0.position + Vector2(0, -(m0.radius + e0.radius + 20.0))
	_hit(s0, e0, m0, "canon_quick_attack")
	_steps(s0, 0.65)
	s0.drain_events()
	var h0: int = e0.hp
	var ev0 := _hit(s0, e0, m0, "canon_quick_attack")
	_check(_procs(ev0, "spiked_curl").is_empty() and e0.hp == h0, "sandshrew has no reflecting spikes (evolution adds them)")


# ---------------------------------------------------------------- 种子对战

# 每条线：第一阶段与最终阶段各打种子 1v1（双方战术 AI），统计本线的定位决策事件与 identity_proc。
# 对手皮卡丘 / 杰尼龟轮换，共 SEEDED_RUNS 场；只打两场时，一次闪避就可能让条件触发的规则整轮不出现。
const SEEDED_RUNS := 6
const SEEDED := {
	"charmander": {"final": 3, "first": ["stoke"], "last": ["inferno_burst"]},
	"bulbasaur": {"final": 3, "first": ["leech_mark"], "last": ["sun_gather"]},
	# 从一阶段开局会很快进化；脚本化场景单独覆盖绿毛虫吐丝连动，这里确认实战进入铁甲蛹后会触发缩壳。
	"caterpie": {"final": 3, "first": ["iron_cocoon"], "last": ["powder_cloud"]},
	"weedle": {"final": 3, "first": ["venom_layer"], "last": ["fell_strike"]},
	"pidgey": {"final": 3, "first": ["circle_up", "swoop"], "last": ["swoop"]},
	"rattata": {"final": 2, "first": ["probe_bite"], "last": ["probe_bite"]},
	"spearow": {"final": 2, "first": ["run_up"], "last": ["run_up"]},
	"ekans": {"final": 2, "first": ["coil_wrap"], "last": ["coil_wrap"]},
	"sandshrew": {"final": 2, "first": ["curl_up"], "last": ["roll_out"]},
}


func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	for fam in FAMILIES:
		var spec: Dictionary = SEEDED[fam]
		var role := String(IdentityData.family(fam).get("role", ""))
		for which in ["first", "last"]:
			var stage: int = 1 if which == "first" else int(spec["final"])
			var procs := {}
			var decisions := {}
			for s in SEEDED_RUNS:
				var opp: String = ["pikachu", "squirtle"][s % 2]
				var sim = BattleSim.new(cfg, 700 + s * 13 + stage, {}, _match([fam], [opp], stage, 1 if which == "first" else (2 if opp == "pikachu" else 3)))
				sim.set_tactics("player", true)
				sim.set_tactics("opponent", true)
				var me = sim.get_active_unit("player")
				while not sim.is_over and sim.elapsed < 200.0:
					sim.step()
					for ev in sim.drain_events():
						var t := String(ev["type"])
						if t == "identity_proc" and String(ev.get("family", "")) == fam:
							procs[String(ev["rule_id"])] = int(procs.get(String(ev["rule_id"]), 0)) + 1
						elif t == "ai_decision" and String(ev.get("side", "")) == "player":
							decisions[String(ev["decision"])] = int(decisions.get(String(ev["decision"]), 0)) + 1
				_check(sim.is_over, "%s stage %d vs %s finishes" % [fam, stage, opp])
				_check(me.form_id != "", "%s seeded unit has a form" % fam)
			print("  %s stage %d  procs %s  ai %s" % [fam, stage, str(procs), str(decisions)])
			var role_seen := false
			for d in ROLE_DECISIONS[role]:
				role_seen = role_seen or decisions.has(d)
			_check(role_seen, "%s stage %d shows its %s decision events (%s)" % [fam, stage, role, str(decisions.keys())])
			for rid in spec[which]:
				_check(procs.has(rid), "%s stage %d seeded battles show identity_proc %s" % [fam, stage, rid])
