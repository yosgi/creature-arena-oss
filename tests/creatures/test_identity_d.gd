extends SceneTree

# v7 批次 d 内容测试：小磁怪、大葱鸭、嘟嘟、小海狮、臭泥、大舌贝、鬼斯、大岩蛇、催眠貘、大钳蟹、霹雳电球 11 条进化线。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（离开区域、保持距离、等待衰减 / CD、绕侧翼、躲开状态技），进化带来可感知的玩法变化，
# 种子 1v1 对战中出现定位决策事件与个性 identity_proc；同时检查音效、特效 profile、文案与审计字段。
#   godot --headless --path . -s res://tests/creatures/test_identity_d.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const FAMILIES := ["magnemite", "farfetchd", "doduo", "seel", "grimer", "shellder", "gastly", "onix", "drowzee", "krabby", "voltorb"]
# Steelix is covered by the Johto roster audit and its own regression.
const BATCH_D_STAGE_LIMITS := {"onix": 1}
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
	_run("magnemite_lock_and_mark", _t_magnemite)
	_run("magneton_chain_volley", _t_magneton)
	_run("farfetchd_window_and_whiff", _t_farfetchd)
	_run("doduo_momentum_charge", _t_doduo)
	_run("dodrio_stampede", _t_dodrio)
	_run("seel_chill_brace", _t_seel)
	_run("dewgong_ice_lanes", _t_dewgong)
	_run("grimer_sludge_trail", _t_grimer)
	_run("muk_toxic_mire", _t_muk)
	_run("shellder_clamp_reflect", _t_shellder)
	_run("cloyster_spike_fortress", _t_cloyster)
	_run("gastly_curse_dive", _t_gastly)
	_run("haunter_gengar_evolution", _t_haunter_gengar)
	_run("onix_quake_body", _t_onix)
	_run("drowzee_dream_sap", _t_drowzee)
	_run("hypno_pendulum_guard", _t_hypno)
	_run("krabby_claw_charge", _t_krabby)
	_run("kingler_armor_break", _t_kingler)
	_run("voltorb_roll_blast", _t_voltorb)
	_run("electrode_volt_explosion", _t_electrode)
	_run("seeded_1v1_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_d: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_d: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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
	if u.position.distance_squared_to(target.position) > 0.0001:
		u.facing = u.position.direction_to(target.position)
	sim.set_unit_state(u, "attacking", target.id)
	sim.resolve_attack(u)
	u.current_move_id = ""
	sim.set_unit_state(u, "idle", target.id)


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
	var canon_moves: Dictionary = canon["moves"]
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_d.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_d.md")
	var sound_bytes := {}
	for f in DirAccess.get_files_at("res://assets/audio/identity/"):
		if String(f).ends_with(".ogg") and not FAMILIES.has(String(f).get_basename()):
			sound_bytes[FileAccess.get_md5("res://assets/audio/identity/" + String(f))] = String(f)
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "d", "%s is batch d" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			var stage := int(forms[form_id]["stage"])
			if stage <= int(BATCH_D_STAGE_LIMITS.get(fam_id, 99)):
				order.append([stage, String(form_id)])
		order.sort()
		var stances := {}
		var keys := {}
		var implemented_forms := 0
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			stances[String(e.get("stance", ""))] = true
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_d.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			keys[key] = true
			implemented_forms += 1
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
			for mid in (e.get("move_tuning", {}) as Dictionary):
				_check(String((e["move_tuning"][mid] as Dictionary).get("notes", "")) != "", "%s tuning notes for %s" % [form_id, mid])
				_check(not cfg.move("%s@%s" % [mid, form_id]).is_empty(), "derived %s@%s registered" % [mid, form_id])
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
			# 合并后的战斗单位：定位固定、形态字段、移动画像
			var c: Dictionary = cfg.creature(fam_id)
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fam_id, c)
			u.apply_stage(c, int(e["stage"]))
			_check(u.role == String(fam["role"]) and u.form_id == form_id and u.stance == String(e["stance"]) and u.identity_key == key, "%s merged (role %s, stance %s)" % [form_id, u.role, u.stance])
		if implemented_forms > 1:
			_check(keys.size() == implemented_forms, "%s: every implemented stage has its own identity (evolution changes the rules)" % fam_id)
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg extracted" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_d.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not sound_bytes.has(md5), "%s.ogg is distinct from %s" % [fam_id, sound_bytes.get(md5, "")])
		sound_bytes[md5] = fam_id + ".ogg"
	_check(Loc.AREAS.has("identity_d"), "Loc area identity_d")


# ---------------------------------------------------------------- 小磁怪 → 三合一磁怪

func _t_magnemite() -> void:
	var sim = _duel("magnemite", 1, "squirtle", Vector2(240, 420), Vector2(240, 250))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "magnemite" and me.role == "attacker" and me.stance == "mobile_poke" and me.move_style == "ranged" and me.identity_key == "magnet_lock", "magnemite identity fields")
	var ball := _move(sim, me, "canon_electro_ball")
	_check(ball == "canon_electro_ball@magnemite" and float(sim.config.move(ball)["power"]) < float(sim.config.move("canon_electro_ball")["power"]), "light, tuned Electro Ball")
	var base_interval: float = sim.action_interval_multiplier(me)
	sim.apply_hit(me, en, ball)
	var evs: Array = sim.drain_events()
	var p := _find(evs, "identity_proc", {"rule_id": "lock_on", "unit_id": me.id})
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "lock_on" and String(p[0]["vfx"]) == "identity_magnemite" and String(p[0]["sfx"]) == "identity_magnemite", "lock_on proc with decision / vfx / sfx")
	_check(me.counter("lock") == 1 and me.has_status("haste"), "one Lock stack and haste")
	_check(sim.action_interval_multiplier(me) < base_interval - 0.1, "hits keep the fire rate up (%.2f < %.2f)" % [sim.action_interval_multiplier(me), base_interval])
	var plain: int = int(sim.compute_damage(me, en, ball)["amount"])
	for i in 2:
		_steps(sim, 0.6)
		sim.apply_hit(me, en, ball)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "magnet_mark", "decision": "magnet_mark"}).size() == 1 and en.has_status("mark") and me.counter("lock") == 0, "third Lock marks the target and is consumed")
	var marked: int = int(sim.compute_damage(me, en, ball)["amount"])
	_check(marked > plain, "marked target takes more damage (%d > %d)" % [marked, plain])
	# 进化前没有连锁：打中被标记的目标也不会跳到别人身上
	_check(_find(evs, "identity_proc", {"rule_id": "chain_volley"}).is_empty(), "magnemite has no chain volley (evolution adds it)")
	# 反制：短暂撤离 / 躲开，锁定与加速在 2.5 秒后消失
	var s2 = _duel("magnemite", 1, "squirtle", Vector2(240, 420), Vector2(240, 250))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(m2, e2, ball)
	_steps(s2, 0.6)
	s2.apply_hit(m2, e2, ball)
	_check(m2.counter("lock") == 2, "two Locks built")
	_steps(s2, 3.2)
	_check(m2.counter("lock") == 0 and not m2.has_status("haste"), "a 3-second break clears Locks and haste")
	s2.drain_events()
	s2.apply_hit(m2, e2, ball)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "magnet_mark"}).is_empty() and m2.counter("lock") == 1 and not e2.has_status("mark"), "after the break the lock starts over (no mark)")


func _t_magneton() -> void:
	var sim = _sim(_cfg(), 5, _duo("magnemite", 2, "squirtle", "charmander", "bulbasaur"))
	_freeze(sim); _mute(sim, sim.get_active_unit("a1"))
	var mg = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	mg.position = Vector2(240, 470)
	sim.get_active_unit("a2").position = Vector2(80, 520)
	b1.position = Vector2(240, 250)
	b2.position = Vector2(330, 250)
	for b in [b1, b2]:
		b.max_hp = 100000
		b.hp = 100000
	_check(mg.form_id == "magneton" and mg.stance == "artillery" and mg.identity_key == "magnet_chain", "magneton identity fields (start_stage 2)")
	var cannon := _move(sim, mg, "canon_flash_cannon")
	_check(cannon == "canon_flash_cannon@magneton", "tuned Flash Cannon")
	sim.apply_hit(mg, b1, cannon)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "chain_volley"}).is_empty() and _find(evs, "identity_proc", {"rule_id": "lock_on"}).size() == 1, "unmarked target: lock only, no chain")
	b1.status_immune.clear()
	sim.apply_status(b1, "mark", 3.0, mg.id)
	sim.drain_events()
	sim.apply_hit(mg, b1, cannon)
	evs = sim.drain_events()
	var cv := _find(evs, "identity_proc", {"rule_id": "chain_volley", "decision": "chain_volley"})
	_check(cv.size() == 1, "chain_volley on the marked target")
	_check(_sum_damage(evs, {"target_id": b1.id, "move_id": "identity:magnemite:chain_volley"}) > 0, "bonus hit on the marked target")
	_check(_sum_damage(evs, {"target_id": b2.id, "move_id": "identity:magnemite:chain_volley"}) > 0, "the volley chains to the nearby enemy")
	# 反制：分散站位让连锁跳不过去
	b2.position = Vector2(440, 40)
	_steps(sim, 1.1)
	sim.drain_events()
	sim.apply_hit(mg, b1, cannon)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "chain_volley"}).size() == 1 and _find(evs, "damage", {"target_id": b2.id}).is_empty(), "spread out: the chain cannot reach a distant enemy")


# ---------------------------------------------------------------- 大葱鸭

func _t_farfetchd() -> void:
	var sim = _duel("farfetchd", 1, "charmander", Vector2(240, 400), Vector2(240, 290))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "farfetchd" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "close_window", "farfetchd identity fields")
	var blade := _move(sim, me, "canon_leaf_blade")
	_check(blade == "canon_leaf_blade@farfetchd" and float(sim.config.move(blade)["windup"]) > float(sim.config.move("canon_leaf_blade")["windup"]), "Leaf Blade has a readable (longer) wind-up")
	# 弱招与远处的前摇不算窗口
	sim.identity.on_windup(sim, en, "t_weak")
	_check(sim.drain_events().is_empty() and me.counter("focus") == 0, "weak wind-ups are not a window")
	var y0: float = me.position.y
	me.speed = 95.0
	sim.identity.on_windup(sim, en, "t_big")
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "seize_window", "decision": "seize_window"}).size() == 1 and me.counter("focus") == 1, "seize_window on a nearby big wind-up")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "dashes toward the enemy")
	_steps(sim, 0.3)
	_check(me.position.y < y0 - 40.0, "closed the distance (%.0f → %.0f)" % [y0, me.position.y])
	sim.drain_events()
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	var plain_hp: int = en.hp
	sim.apply_hit(me, en, blade)
	evs = sim.drain_events()
	var bonus := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:farfetchd:focused_slash"})
	_check(_find(evs, "identity_proc", {"rule_id": "focused_slash"}).size() == 1 and bonus > 0 and me.counter("focus") == 0, "focused slash cashes the window (+%d)" % bonus)
	_check(plain_hp - en.hp > bonus, "slash + bonus both landed")
	# 没有窗口时普通斩击没有加成
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, blade)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "focused_slash"}).is_empty(), "no window, no focused slash")
	# 反制：在挥刀时后退诱导空挥 → 不造成伤害、后撤并失去专注
	var s2 = _duel("farfetchd", 1, "charmander", Vector2(240, 400), Vector2(240, 290))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, e2, "t_big")
	_steps(s2, 0.4)
	s2.drain_events()
	m2.position = Vector2(240, 420)
	e2.position = Vector2(240, 250)
	var hp0: int = e2.hp
	m2.speed = 95.0
	_resolve(s2, m2, blade, e2)
	m2.speed = 0.0
	evs = s2.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "whiff_reset", "decision": "whiff_reset"}).size() == 1 and e2.hp == hp0, "whiffed slash: no damage, whiff_reset proc")
	_check(_find(evs, "knockback", {"unit_id": m2.id, "kind": "self_dash"}).size() == 1 and m2.counter("focus") == 0, "hops back and loses its focus")


# ---------------------------------------------------------------- 嘟嘟 → 嘟嘟利

func _t_doduo() -> void:
	var sim = _duel("doduo", 1, "squirtle", Vector2(240, 520), Vector2(240, 200))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "doduo" and me.role == "speedster" and me.stance == "charger" and me.identity_key == "momentum_run", "doduo identity fields")
	var evs := _walk(sim, me, Vector2.UP, 280.0)
	_check(_find(evs, "identity_proc", {"rule_id": "run_up"}).size() == 2 and me.counter("momentum") == 2, "running 280 px builds 2 Momentum (%d)" % me.counter("momentum"))
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	sim.identity.reset_positions(sim)
	var pluck := _move(sim, me, "canon_pluck")
	var before: Vector2 = me.position
	me.speed = 95.0
	sim.apply_hit(me, en, pluck)
	me.speed = 0.0
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "charge_through", "decision": "charge_through"}).size() == 1 and me.counter("momentum") == 0, "charge_through consumes Momentum")
	var dmg := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:doduo:charge_through"})
	_check(dmg > 0, "charge-through damage scales with Momentum (%d)" % dmg)
	_check(_find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"}).size() == 1, "charges through the target (blink event)")
	_check(me.position.y < en.position.y and (me.position - en.position).dot(en.position - before) > 0.0, "ends on the far side of the target (%s)" % [me.position])
	# 跑得越远打击越强：4 层的结算高于 2 层
	var s4 = _duel("doduo", 1, "squirtle", Vector2(240, 300), Vector2(240, 240))
	var d4 = s4.get_active_unit("player")
	var e4 = s4.get_active_unit("opponent")
	s4.identity.counter_change(s4, d4, "momentum", 4, true)
	s4.apply_hit(d4, e4, pluck)
	var dmg4 := _sum_damage(s4.drain_events(), {"move_id": "identity:doduo:charge_through"})
	_check(dmg4 > dmg, "longer run, harder hit (%d > %d)" % [dmg4, dmg])
	# 反制 1：让它停下（势能逐层衰减）
	var s2 = _duel("doduo", 1, "squirtle", Vector2(240, 300), Vector2(240, 240))
	var d2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, d2, "momentum", 3, true)
	_steps(s2, 4.5)
	_check(d2.counter("momentum") <= 1, "standing still drains Momentum (%d left)" % d2.counter("momentum"))
	s2.drain_events()
	s2.identity.counter_change(s2, d2, "momentum", 1, true)
	s2.apply_hit(d2, e2, pluck)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "charge_through"}).is_empty(), "without Momentum, no charge-through")
	# 反制 2：贴墙站，冲过去的路线被墙截短
	var s3 = _duel("doduo", 1, "squirtle", Vector2(240, 80), Vector2(240, 20))
	var d3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	e3.position = s3.arena.clamp_to_bounds(Vector2(240, 0), e3.radius)
	d3.position = Vector2(240, e3.position.y + d3.radius + e3.radius + 20.0)
	s3.identity.counter_change(s3, d3, "momentum", 2, true)
	var open_s = _duel("doduo", 1, "squirtle", Vector2(240, 300), Vector2(240, 240))
	var od = open_s.get_active_unit("player")
	var oe = open_s.get_active_unit("opponent")
	od.position = Vector2(240, oe.position.y + od.radius + oe.radius + 20.0)
	open_s.identity.counter_change(open_s, od, "momentum", 2, true)
	d3.speed = 95.0
	od.speed = 95.0
	s3.apply_hit(d3, e3, pluck)
	open_s.apply_hit(od, oe, pluck)
	var kw := _find(s3.drain_events(), "blink", {"unit_id": d3.id})
	var ko := _find(open_s.drain_events(), "blink", {"unit_id": od.id})
	var dw: float = Vector2(kw[0]["from"]).distance_to(Vector2(kw[0]["to"])) if kw.size() == 1 else -1.0
	var dopen: float = Vector2(ko[0]["from"]).distance_to(Vector2(ko[0]["to"])) if ko.size() == 1 else -1.0
	_check(kw.size() == 1 and ko.size() == 1 and dw < dopen - 20.0, "against a wall the charge path is cut short (%.0f < %.0f)" % [dw, dopen])


func _t_dodrio() -> void:
	var sim = _duel("doduo", 2, "squirtle", Vector2(240, 300), Vector2(240, 240))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "dodrio" and me.identity_key == "tri_stampede", "dodrio identity fields")
	var pluck := _move(sim, me, "canon_pluck")
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	sim.identity.reset_positions(sim)
	var base_interval: float = sim.action_interval_multiplier(me)
	sim.identity.counter_change(sim, me, "momentum", 3, true)
	me.speed = 95.0
	sim.apply_hit(me, en, pluck)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "stampede", "decision": "stampede"}).size() == 1 and _find(evs, "identity_proc", {"rule_id": "charge_through"}).is_empty(), "three Momentum: stampede (not a plain charge-through)")
	_check(me.has_status("haste") and sim.action_interval_multiplier(me) < base_interval - 0.1, "stampede speeds up the next pecks (combo)")
	_check(_sum_damage(evs, {"move_id": "identity:doduo:stampede"}) > 0 and _find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"}).size() == 1, "stampede hits and charges through")
	# 进化前三层势能只是普通冲过，没有连段加速
	var s1 = _duel("doduo", 1, "squirtle", Vector2(240, 300), Vector2(240, 240))
	var d1 = s1.get_active_unit("player")
	s1.identity.counter_change(s1, d1, "momentum", 3, true)
	s1.apply_hit(d1, s1.get_active_unit("opponent"), _move(s1, d1, "canon_pluck"))
	var e1: Array = s1.drain_events()
	_check(_find(e1, "identity_proc", {"rule_id": "charge_through"}).size() == 1 and not d1.has_status("haste"), "doduo with the same Momentum gets no combo haste")
	# 两层时嘟嘟利仍是普通冲过
	_steps(sim, 2.2)
	sim.drain_events()
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	sim.identity.counter_change(sim, me, "momentum", 2, true)
	_clear_icd(me)
	sim.apply_hit(me, en, pluck)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "charge_through"}).size() == 1 and _find(evs, "identity_proc", {"rule_id": "stampede"}).is_empty(), "two Momentum: charge-through only")


# ---------------------------------------------------------------- 小海狮 → 白海狮

func _t_seel() -> void:
	var sim = _duel("seel", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "seel" and me.role == "defender" and me.stance == "guardian" and me.move_style == "tank" and me.identity_key == "thick_blubber", "seel identity fields")
	me.max_hp = 100000
	me.hp = 100000
	var open_dmg: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "chill_brace", "decision": "chill_brace"}).size() == 1 and en.has_status("slow") and me.temp_stance() == "brace", "close hit: attacker chilled, seel braces")
	var front: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(front < open_dmg, "brace reduces frontal damage (%d < %d)" % [front, open_dmg])
	en.position = Vector2(240, 430)
	_check(int(sim.compute_damage(en, me, "scratch")["amount"]) == open_dmg, "switching sides ignores the brace")
	# 冰头锤：被减速（冰冻之风）的目标多吃一击
	en.position = Vector2(240, 330)
	var hb := _move(sim, me, "canon_headbutt")
	sim.apply_hit(me, en, hb)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "frost_headbutt"}).is_empty(), "no frost bonus without Icy Wind's slow")
	sim.apply_hit(me, en, _move(sim, me, "canon_icy_wind"))
	sim.drain_events()
	_check(en.has_status("speed_down_1"), "Icy Wind slows")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, hb)
	evs = sim.drain_events()
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:seel:frost_headbutt"}) > 0, "frost_headbutt bonus on the slowed target")
	# 反制：从远处攻击不触发
	var s2 = _duel("seel", 1, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m2 = s2.get_active_unit("player")
	m2.max_hp = 100000
	m2.hp = 100000
	s2.apply_hit(s2.get_active_unit("opponent"), m2, "ember")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "chill_brace"}).is_empty() and m2.temp_stance() == "", "ranged attackers are not chilled")
	# 进化前没有冰面
	_check(_find(evs, "zone_spawned").is_empty(), "seel lays no ice (evolution adds it)")


func _t_dewgong() -> void:
	# 1v1：冰冻之风命中留下冰面
	var sim = _duel("seel", 2, "charmander", Vector2(240, 420), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "dewgong" and me.identity_key == "glacier_escort", "dewgong identity fields")
	var wind := _move(sim, me, "canon_icy_wind")
	_check(wind == "canon_icy_wind@dewgong", "tuned Icy Wind")
	sim.apply_hit(me, en, wind)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "ice_floe", "decision": "ice_floe"}).size() == 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "ice_floe"}).size() == 1, "Icy Wind leaves an ice floe")
	var tick_evs: Array = []
	_steps(sim, 1.0, tick_evs)
	_check(_sum_damage(tick_evs, {"target_id": en.id, "move_id": "identity:seel:ice_floe"}) > 0 and en.has_status("slow"), "the ice floe chills those standing on it")
	en.position = Vector2(60, 60)
	tick_evs = []
	_steps(sim, 1.0, tick_evs)
	_check(_find(tick_evs, "damage", {"target_id": en.id, "move_id": "identity:seel:ice_floe"}).is_empty(), "walking off the ice avoids it")
	# 2v2：队友危险 → 在威胁脚下铺冰道并推开
	var s2 = _sim(_cfg(), 7, _duo("seel", 2, "pikachu", "charmander", "bulbasaur"))
	_freeze(s2); _mute(s2, s2.get_active_unit("a1"))
	var dg = s2.get_active_unit("a1")
	var ally = s2.get_active_unit("a2")
	var foe = s2.get_active_unit("b1")
	var far = s2.get_active_unit("b2")
	dg.position = Vector2(200, 420)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 340)
	far.position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.4)
	evs = []
	_steps(s2, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "frost_lane", "decision": "frost_lane"}).size() == 1, "frost_lane when the ally is low")
	var zs := _find(evs, "zone_spawned", {"unit_id": dg.id, "def_id": "frost_lane"})
	_check(zs.size() == 1 and Vector2(zs[0]["position"]).distance_to(Vector2(280, 340)) < 1.0, "frost lane laid under the threat")
	_check(_find(evs, "knockback", {"unit_id": foe.id, "kind": "knockback"}).size() == 1, "the threat is pushed back")
	tick_evs = []
	_steps(s2, 1.0, tick_evs)
	_check(_find(tick_evs, "damage", {"target_id": far.id}).is_empty(), "spread out: the far enemy is not caught")


# ---------------------------------------------------------------- 臭泥 → 臭臭泥

func _t_grimer() -> void:
	var sim = _duel("grimer", 1, "charmander", Vector2(240, 450), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "grimer" and me.role == "defender" and me.stance == "zone_holder" and me.identity_key == "sludge_trail", "grimer identity fields")
	var evs := _walk(sim, me, Vector2.UP, 80.0)
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "sludge_puddle"})
	_check(_find(evs, "identity_proc", {"rule_id": "ooze_puddle"}).size() == 1 and zs.size() == 1 and String(zs[0]["unit_id"]) == me.id and not bool(zs[0]["follow"]), "moving drops a sludge puddle that stays behind")
	_check(me.counter("ooze") == 1, "puddles grow the ooze counter")
	var spot: Vector2 = zs[0]["position"]
	en.position = spot
	var tick_evs: Array = []
	_steps(sim, 1.0, tick_evs)
	_check(_sum_damage(tick_evs, {"target_id": en.id, "move_id": "identity:grimer:ooze_puddle"}) > 0, "standing in the sludge hurts")
	# 反制：离开泥池
	en.position = Vector2(60, 80)
	tick_evs = []
	_steps(sim, 1.0, tick_evs)
	_check(_find(tick_evs, "damage", {"target_id": en.id, "move_id": "identity:grimer:ooze_puddle"}).is_empty(), "stepping out of the puddle avoids it")
	# 越久越大：第三层之后泥池变大
	evs = _walk(sim, me, Vector2.RIGHT, 160.0)
	_check(me.counter("ooze") == 3, "ooze 3 after more walking (%d)" % me.counter("ooze"))
	evs = _walk(sim, me, Vector2.LEFT, 80.0)
	var big := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "sludge_pool"})
	_check(big.size() == 1 and float(big[0]["radius"]) > float(zs[0]["radius"]), "a longer fight spreads a bigger pool (%s)" % [big])
	# 黏身：贴身攻击者被减速
	en.position = me.position + Vector2(0, -(me.radius + en.radius + 10.0))
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "sticky_body"}).size() == 1 and en.has_status("slow"), "sticky body slows melee attackers")


func _t_muk() -> void:
	var sim = _duel("grimer", 2, "charmander", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "muk" and me.identity_key == "toxic_mire", "muk identity fields")
	var evs: Array = []
	_steps(sim, 1.6, evs)
	var aura := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "mire_aura"})
	_check(aura.size() >= 1 and bool(aura[0]["follow"]), "periodic mire aura follows Muk's body (evolution: trail → aura)")
	_check(_find(evs, "zone_spawned", {"def_id": "sludge_puddle"}).is_empty(), "muk no longer drops puddles")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:grimer:mire_aura"}) > 0, "the aura hurts an adjacent enemy")
	# 交手让毒沼成长
	for i in 5:
		sim.apply_hit(en, me, "scratch")
		sim.apply_hit(me, en, _move(sim, me, "canon_poison_jab"))
		_steps(sim, 0.55)
	_check(me.counter("mire") >= 5, "trading blows feeds the mire (%d)" % me.counter("mire"))
	evs = []
	_steps(sim, 1.6, evs)
	var flood := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "mire_flood"})
	_check(flood.size() >= 1 and float(flood[0]["radius"]) > float(aura[0]["radius"]), "a long fight swells it into a wide flood")
	en.position = Vector2(240, 400 - me.radius - en.radius - 60.0)
	evs = []
	_steps(sim, 1.0, evs)
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:grimer:mire_flood"}) > 0 and en.has_status("slow"), "the flood reaches and slows a nearby enemy")
	# 反制：脱离战斗，毒沼逐层缩小
	en.position = Vector2(60, 40)
	_steps(sim, 7.0)
	_check(me.counter("mire") < 5, "disengaging shrinks the mire (%d)" % me.counter("mire"))


# ---------------------------------------------------------------- 大舌贝 → 刺甲贝

func _t_shellder() -> void:
	var sim = _duel("shellder", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "shellder" and me.role == "defender" and me.stance == "bulwark" and me.identity_key == "clamp_shell", "shellder identity fields")
	me.max_hp = 100000
	me.hp = 100000
	var open_dmg: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	# 没有合壳时近身打它没有反射（进化前不罚普通近战）
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc").is_empty(), "no reflection without the clamp")
	sim.identity.on_windup(sim, en, "t_weak")
	_check(me.temp_stance() == "", "weak wind-ups don't trigger the clamp")
	sim.identity.on_windup(sim, en, "t_big")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "clamp", "decision": "clamp"}).size() == 1 and me.temp_stance() == "clamp", "clamps shut against a big wind-up nearby")
	_check(int(sim.compute_damage(en, me, "scratch")["amount"]) < open_dmg and sim.identity.blocks_movement(me), "clamped: less frontal damage, cannot move")
	var en_hp: int = en.hp
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "icicle_reflect", "decision": "icicle_reflect"}).size() == 1 and en.hp < en_hp and en.has_status("speed_down_1"), "icicles reflect damage and slow the close attacker")
	# 反制 1：从远处压制不吃反射
	en.position = Vector2(240, 150)
	en_hp = en.hp
	_steps(sim, 0.7)
	sim.drain_events()
	sim.apply_hit(en, me, "ember")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "icicle_reflect"}).is_empty() and en.hp == en_hp, "ranged pressure is not reflected")
	# 反制 2：骗出合壳，等它打开（冷却中不再合壳）
	_steps(sim, 1.0)
	_check(me.temp_stance() == "", "the clamp opens again")
	sim.identity.on_windup(sim, en, "t_big")
	en.position = Vector2(240, 330)
	sim.identity.on_windup(sim, en, "t_big")
	_check(me.temp_stance() == "", "clamp on cooldown after being baited")
	_check(int(sim.compute_damage(en, me, "scratch")["amount"]) == open_dmg, "full damage while the shell is open")


func _t_cloyster() -> void:
	var sim = _duel("shellder", 2, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "cloyster" and me.identity_key == "spike_fortress", "cloyster identity fields")
	me.max_hp = 100000
	me.hp = 100000
	# 进化：不合壳时近身命中也会被冰刺扎
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "spike_skin"}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:shellder:spike_skin"}) > 0, "spike_skin punishes any close hit")
	sim.identity.on_windup(sim, en, "t_big")
	_check(me.temp_stance() == "clamp", "clamps against a big wind-up (wider radius)")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "spike_burst", "decision": "spike_burst"}).size() == 1, "spike_burst while clamped")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:shellder:spike_burst"}) > 0, "dashers are blasted back with icicles")
	# 反制：远程不吃反刺
	var s2 = _duel("shellder", 2, "charmander", Vector2(240, 420), Vector2(240, 200))
	var c2 = s2.get_active_unit("player")
	c2.max_hp = 100000
	c2.hp = 100000
	s2.apply_hit(s2.get_active_unit("opponent"), c2, "ember")
	_check(_find(s2.drain_events(), "identity_proc").is_empty(), "spikes do nothing at range")


# ---------------------------------------------------------------- 鬼斯 → 鬼斯通 → 耿鬼

func _t_gastly() -> void:
	var sim = _duel("gastly", 1, "charmander", Vector2(240, 420), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "gastly" and me.role == "speedster" and me.stance == "skirmisher" and me.move_style == "ranged" and me.identity_key == "curse_dive", "gastly identity fields")
	var hyp := _move(sim, me, "canon_hypnosis")
	me.speed = 95.0
	_resolve(sim, me, hyp, en)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "fade_back"}).size() == 1, "casting Hypnosis drifts back first")
	_check(en.has_status("sleep") and _find(evs, "identity_proc", {"rule_id": "shadow_dive", "decision": "shadow_dive"}).size() == 1, "Hypnosis lands → shadow_dive")
	var bl := _find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"})
	_check(bl.size() == 1 and me.position.y < en.position.y, "blinks behind the sleeping target (%s)" % [me.position])
	_check(me.has_status("haste"), "dive window: faster attacks")
	var shade := _move(sim, me, "canon_night_shade")
	var hp0: int = en.hp
	_resolve(sim, me, shade, en)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "nightmare", "decision": "nightmare"}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:gastly:nightmare"}) > 0 and en.hp < hp0, "nightmare bursts the sleeping target")
	# 反制 1：走出射程躲开首个状态技 → 不切入，只是撤开
	var s2 = _duel("gastly", 1, "charmander", Vector2(240, 450), Vector2(240, 60))
	var g2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	var y0: float = g2.position.y
	var ev2: Array = []
	g2.speed = 95.0
	_resolve(s2, g2, hyp, e2)
	g2.speed = 0.0
	ev2.append_array(s2.drain_events())
	_steps(s2, 0.4, ev2)
	_check(not e2.has_status("sleep") and _find(ev2, "identity_proc", {"rule_id": "shadow_dive"}).is_empty() and _find(ev2, "blink").is_empty(), "dodged Hypnosis (out of range): no dive")
	_check(_find(ev2, "identity_proc", {"rule_id": "fade_back"}).size() == 1 and g2.position.y > y0 + 40.0, "failed dive: it backs off to retry (%.0f → %.0f)" % [y0, g2.position.y])
	# 反制 2：睡眠免疫窗口内再次催眠失败
	var s3 = _duel("gastly", 1, "charmander", Vector2(240, 420), Vector2(240, 280))
	var g3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	e3.status_immune["sleep"] = 5.0
	_resolve(s3, g3, hyp, e3)
	_check(_find(s3.drain_events(), "identity_proc", {"rule_id": "shadow_dive"}).is_empty(), "sleep-immune target: the dive does not open")
	# 反制 3：没有睡眠时普通攻击没有爆发
	_resolve(s3, g3, shade, e3)
	_check(_find(s3.drain_events(), "identity_proc", {"rule_id": "nightmare"}).is_empty(), "awake target: no nightmare burst")


# 毒击命中直到本次命中让目标中毒（或刷新 / 叠层），每次命中前把目标血量设回 hp_ratio；返回中毒那次命中的事件。
func _jab_until_poisoned(sim, src, tgt, jab: String, hp_ratio: float, tries: int = 60) -> Array:
	var evs: Array = []
	for i in tries:
		tgt.hp = int(tgt.max_hp * hp_ratio)
		sim.apply_hit(src, tgt, jab)
		evs = sim.drain_events()
		if _poisoned(evs, tgt):
			return evs
	return evs


func _poisoned(evs: Array, tgt) -> bool:
	return not _find(evs, "status_applied", {"unit_id": tgt.id, "status": "poisoned"}).is_empty() \
		or not _find(evs, "status_stacks_changed", {"unit_id": tgt.id, "status": "poisoned"}).is_empty()


func _t_haunter_gengar() -> void:
	var sim = _duel("gastly", 2, "charmander", Vector2(240, 420), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "haunter" and me.stance == "flanker" and me.move_style == "melee" and me.identity_key == "shadow_ambush", "haunter: melee flanker (evolution changes the stance)")
	me.speed = 95.0
	_resolve(sim, me, _move(sim, me, "canon_hypnosis"), en)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "shadow_dive"}).size() == 1 and me.position.distance_to(en.position) < me.radius + en.radius + 10.0, "haunter blinks into contact behind the target")
	_resolve(sim, me, _move(sim, me, "canon_poison_jab"), en)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "ambush_strike", "decision": "ambush_strike"}).size() == 1 and en.has_status("exposed"), "ambush strike exposes the target for the team")
	# 耿鬼：残血中毒也能开启切入；击倒后消失
	var s2 = _duel("gastly", 3, "charmander", Vector2(240, 420), Vector2(240, 300), false)
	var gg = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	_check(gg.form_id == "gengar" and gg.identity_key == "phantom_burst", "gengar identity fields")
	e2.hp = int(e2.max_hp * 0.8)
	gg.position = Vector2(240, e2.position.y + gg.radius + e2.radius + 20.0)
	var jab := _move(s2, gg, "canon_poison_jab")
	# 0055837 起毒击按原作 30% 概率中毒（不再必中）：重复命中直到真的中毒，再看潜入是否触发
	var ev1 := _jab_until_poisoned(s2, gg, e2, jab, 0.8)
	_check(_poisoned(ev1, e2) and _find(ev1, "identity_proc", {"rule_id": "venom_dive"}).is_empty(), "poison on a healthy target does not open the dive")
	_steps(s2, 0.6)
	s2.drain_events()
	var ev2 := _jab_until_poisoned(s2, gg, e2, jab, 0.4)
	_check(_poisoned(ev2, e2) and _find(ev2, "identity_proc", {"rule_id": "venom_dive", "decision": "venom_dive"}).size() == 1 and gg.has_status("haste"), "gengar: poison on a weakened target opens the dive")
	var s3 = _duel("gastly", 3, "charmander", Vector2(240, 420), Vector2(240, 300), false)
	var g3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	g3.speed = 95.0
	_resolve(s3, g3, _move(s3, g3, "canon_hypnosis"), e3)
	g3.speed = 0.0
	s3.drain_events()
	var hp0: int = e3.hp
	_resolve(s3, g3, _move(s3, g3, "canon_poison_jab"), e3)
	var ev3: Array = s3.drain_events()
	var burst := _sum_damage(ev3, {"target_id": e3.id, "move_id": "identity:gastly:phantom_strike"})
	_check(_find(ev3, "identity_proc", {"rule_id": "phantom_strike"}).size() == 1 and burst > 0, "phantom strike on the sleeping target (+%d)" % burst)
	_check(hp0 - e3.hp > burst, "phantom strike + jab both land")
	# 击倒后消失（2v2 有其他敌人时才有意义；这里直接检查 kill 规则）
	var s4 = _sim(_cfg(), 9, _duo("gastly", 3, "pikachu", "charmander", "bulbasaur"))
	_freeze(s4); _mute(s4, s4.get_active_unit("a1"))
	var g4 = s4.get_active_unit("a1")
	var v4 = s4.get_active_unit("b1")
	g4.position = Vector2(240, 300)
	v4.position = Vector2(240, 300 - g4.radius - v4.radius - 10.0)
	s4.get_active_unit("b2").position = Vector2(440, 40)
	s4.identity.reset_positions(s4)
	v4.hp = 1
	g4.speed = 95.0
	s4.apply_hit(g4, v4, _move(s4, g4, "canon_poison_jab"))
	var ev4: Array = s4.drain_events()
	_check(_find(ev4, "identity_proc", {"rule_id": "vanish", "decision": "vanish"}).size() == 1 and _find(ev4, "blink", {"unit_id": g4.id, "mode": "away"}).size() == 1, "after a KO gengar blinks away")
	_check(g4.temp_stance() == "burrow" and not g4.is_targetable(), "and vanishes briefly (untargetable)")


# ---------------------------------------------------------------- 大岩蛇

func _t_onix() -> void:
	var sim = _duel("onix", 1, "charmander", Vector2(240, 400), Vector2(240, 320))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "onix" and me.role == "defender" and me.stance == "guardian" and me.identity_key == "quake_body", "onix identity fields")
	var slam := _move(sim, me, "canon_slam")
	_check(slam == "canon_slam@onix" and float(sim.config.move(slam)["range"]) > float(sim.config.move("canon_slam")["range"]), "huge body: longer Slam reach")
	sim.apply_hit(me, en, slam)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "quake_slam", "decision": "quake_slam"}).size() == 1, "quake_slam proc")
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "tremor"})
	_check(zs.size() == 1 and bool(zs[0]["follow"]) and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "slam shoves the target and starts a tremor ring around Onix")
	_steps(sim, 0.3)
	_check(sim.zones.size() == 1 and String(sim.zones[0]["owner"]) == me.id, "tremor is a zone (no collision obstacle)")
	en.position = Vector2(240, 400 - 70.0)
	var tick_evs: Array = []
	_steps(sim, 1.0, tick_evs)
	_check(_sum_damage(tick_evs, {"target_id": en.id, "move_id": "identity:onix:quake_slam"}) > 0 and en.has_status("slow"), "the tremor hurts and slows enemies near Onix")
	# 反制：离开震荡范围
	var s2 = _duel("onix", 1, "charmander", Vector2(240, 400), Vector2(240, 320))
	var o2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(o2, e2, slam)
	s2.drain_events()
	e2.position = Vector2(240, 150)
	tick_evs = []
	_steps(s2, 1.6, tick_evs)
	_check(_find(tick_evs, "damage", {"target_id": e2.id, "move_id": "identity:onix:quake_slam"}).is_empty(), "leaving the tremor ring avoids it")
	# 前进时的地鸣只波及近处
	var s3 = _duel("onix", 1, "charmander", Vector2(240, 520), Vector2(240, 40))
	var o3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	var far_evs := _walk(s3, o3, Vector2.UP, 180.0)
	_check(_find(far_evs, "identity_proc", {"rule_id": "rumble"}).size() == 1 and _find(far_evs, "damage", {"target_id": e3.id}).is_empty(), "rumble far from the enemy does nothing")
	var s4 = _duel("onix", 1, "charmander", Vector2(150, 300), Vector2(240, 300))
	var o4 = s4.get_active_unit("player")
	var e4 = s4.get_active_unit("opponent")
	e4.position = Vector2(150 + 180.0 + o4.radius + e4.radius + 30.0, 300)
	var ev4 := _walk(s4, o4, Vector2.RIGHT, 180.0)
	_check(_sum_damage(ev4, {"target_id": e4.id, "move_id": "identity:onix:rumble"}) > 0 and e4.has_status("slow"), "advancing into an enemy rumbles and slows it")


# ---------------------------------------------------------------- 催眠貘 → 引梦貘人

func _t_drowzee() -> void:
	var sim = _duel("drowzee", 1, "charmander", Vector2(240, 420), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "drowzee" and me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "dream_sap", "drowzee identity fields")
	me.hp = int(me.max_hp * 0.5)
	var conf := _move(sim, me, "canon_confusion")
	sim.apply_hit(me, en, conf)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "mind_sap", "decision": "mind_sap"}).size() == 1 and en.has_status("attack_down_1") and _find(evs, "heal", {"unit_id": me.id}).size() == 1, "Confusion saps attack and heals Drowzee")
	# 单目标触发间隔：连续命中不会刷减益
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, conf)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "mind_sap"}).is_empty(), "per-target ICD limits the sap")
	var hyp := _move(sim, me, "canon_hypnosis")
	var hp0: int = me.hp
	_resolve(sim, me, hyp, en)
	evs = sim.drain_events()
	_check(en.has_status("sleep") and _find(evs, "identity_proc", {"rule_id": "dream_feed", "decision": "dream_feed"}).size() == 1 and me.hp > hp0, "a landed Hypnosis feeds Drowzee")
	_check(_find(evs, "zone_spawned").is_empty(), "drowzee leaves no trance field (evolution adds it)")
	# 反制：打断催眠（控制施放者）或走出射程
	var s2 = _duel("drowzee", 1, "charmander", Vector2(240, 420), Vector2(240, 280))
	var d2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	d2.current_move_id = hyp
	d2.action_time_left = 0.5
	d2.target_id = e2.id
	s2.set_unit_state(d2, "attacking", e2.id)
	s2.apply_status(d2, "stun", 0.8, e2.id)
	_check(d2.current_move_id == "" and d2.state != "attacking", "stunning Drowzee interrupts Hypnosis")
	var s3 = _duel("drowzee", 1, "charmander", Vector2(240, 540), Vector2(240, 100))
	var d3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	_resolve(s3, d3, hyp, e3)
	_check(not e3.has_status("sleep") and _find(s3.drain_events(), "identity_proc", {"rule_id": "dream_feed"}).is_empty(), "out of range: Hypnosis misses, nothing to feed on")
	# 2v2：队友残血 → 催眠威胁并给队友护盾
	var s4 = _sim(_cfg(), 13, _duo("drowzee", 1, "pikachu", "charmander", "bulbasaur"))
	_freeze(s4); _mute(s4, s4.get_active_unit("a1"))
	var dz = s4.get_active_unit("a1")
	var ally = s4.get_active_unit("a2")
	var foe = s4.get_active_unit("b1")
	dz.position = Vector2(200, 460)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 340)
	s4.get_active_unit("b2").position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.35)
	var ev4: Array = []
	_steps(s4, 0.6, ev4)
	_check(_find(ev4, "identity_proc", {"rule_id": "lull_cover", "decision": "lull_cover"}).size() == 1 and foe.has_status("sleep") and _find(ev4, "shield_applied", {"unit_id": ally.id}).size() == 1, "lull_cover: the threat sleeps, the low ally is shielded")


func _t_hypno() -> void:
	var sim = _duel("drowzee", 2, "charmander", Vector2(240, 420), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "hypno" and me.identity_key == "pendulum_guard", "hypno identity fields")
	_resolve(sim, me, _move(sim, me, "canon_hypnosis"), en)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "deep_trance", "decision": "deep_trance"}).size() == 1, "deep_trance on a landed Hypnosis")
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "trance_field"})
	_check(zs.size() == 1 and Vector2(zs[0]["position"]).distance_to(en.position) < 1.0, "evolution: a trance field under the sleeper")
	en.status_immune.clear()
	sim.remove_status(en, "sleep", "woke")
	var tick_evs: Array = []
	_steps(sim, 0.6, tick_evs)
	_check(en.has_status("slow"), "the trance field slows those inside")
	en.position = Vector2(60, 60)
	sim.remove_status(en, "slow", "expired")
	_steps(sim, 0.6)
	_check(not en.has_status("slow"), "stepping out of the field avoids it")
	# 2v2：队友残血 → 睡眠 + 护盾 + 催眠场
	var s2 = _sim(_cfg(), 17, _duo("drowzee", 2, "pikachu", "charmander", "bulbasaur"))
	_freeze(s2); _mute(s2, s2.get_active_unit("a1"))
	var hy = s2.get_active_unit("a1")
	var ally = s2.get_active_unit("a2")
	var foe = s2.get_active_unit("b1")
	hy.position = Vector2(200, 460)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 340)
	s2.get_active_unit("b2").position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.45)
	evs = []
	_steps(s2, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "pendulum_ward", "decision": "pendulum_ward"}).size() == 1 and foe.has_status("sleep"), "pendulum_ward puts the threat to sleep")
	_check(_find(evs, "zone_spawned", {"unit_id": hy.id, "def_id": "trance_field"}).size() == 1 and _find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1, "and covers the retreat with a field and a shield")


# ---------------------------------------------------------------- 大钳蟹 → 巨钳蟹

func _t_krabby() -> void:
	var sim = _duel("krabby", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "krabby" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "claw_charge", "krabby identity fields")
	var claw := _move(sim, me, "canon_metal_claw")
	var evs: Array = []
	for i in 3:
		sim.apply_hit(me, en, claw)
		evs.append_array(sim.drain_events())
		if i < 2:
			_steps(sim, 0.6)
	_check(_find(evs, "identity_proc", {"rule_id": "claw_charge", "decision": "claw_charge"}).size() == 1 and me.counter("primed") == 1 and me.counter("pinch") == 0, "third claw hit charges the claw")
	_check(me.temp_stance() == "charge" and sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "visible charge: planted, no attacks")
	_check(_find(evs, "identity_proc", {"rule_id": "crab_burst"}).is_empty(), "no burst on the charging hit itself")
	_steps(sim, 0.8)
	_check(me.temp_stance() == "", "charge ends")
	sim.drain_events()
	sim.apply_hit(me, en, claw)
	evs = sim.drain_events()
	var burst := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:krabby:crab_burst"})
	_check(_find(evs, "identity_proc", {"rule_id": "crab_burst", "decision": "crab_burst"}).size() == 1 and burst >= 10 and me.counter("primed") == 0, "next hit bursts (+%d)" % burst)
	_check(en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).is_empty(), "burst briefly stuns without pushing the target away")
	# 反制：看到蓄力就拉开距离，等蓄力消散
	var s2 = _duel("krabby", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var k2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, k2, "pinch", 2, true)
	s2.apply_hit(k2, e2, claw)
	s2.drain_events()
	_check(k2.counter("primed") == 1, "charged")
	e2.position = Vector2(240, 120)
	_steps(s2, 3.3)
	_check(k2.counter("primed") == 0, "the charge fades if no hit follows within 3 s")
	e2.position = Vector2(240, 330)
	s2.drain_events()
	s2.apply_hit(k2, e2, claw)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "crab_burst"}).is_empty(), "no burst after waiting it out")


func _t_kingler() -> void:
	var sim = _duel("krabby", 2, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "kingler" and me.identity_key == "crabhammer_break", "kingler identity fields")
	var arm := _move(sim, me, "canon_hammer_arm")
	var evs: Array = []
	sim.apply_hit(me, en, arm)
	_steps(sim, 0.6)
	sim.apply_hit(me, en, arm)
	evs.append_array(sim.drain_events())
	_check(_find(evs, "identity_proc", {"rule_id": "claw_charge"}).size() == 1 and me.counter("primed") == 1, "evolution: two hits are enough to charge")
	_steps(sim, 0.7)
	sim.drain_events()
	var before: int = int(sim.compute_damage(me, en, arm)["amount"])
	sim.apply_hit(me, en, arm)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "crab_break", "decision": "crab_break"}).size() == 1 and en.has_status("exposed") and en.has_status("defense_down_1"), "the burst breaks armor (exposed + defense down)")
	var after: int = int(sim.compute_damage(me, en, arm)["amount"])
	_check(after > before, "armor break: the target takes more damage afterwards (%d > %d)" % [after, before])
	# 绝招命中也破甲
	var s2 = _duel("krabby", 2, "charmander", Vector2(240, 420), Vector2(240, 300))
	var k2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.start_signature(k2, k2.signature_move_id, e2.position)
	var ev2: Array = []
	_steps(s2, 1.8, ev2)
	_check(_find(ev2, "identity_proc", {"rule_id": "hammer_crack"}).size() == 1 and e2.has_status("exposed"), "Crabhammer hit exposes the target")


# ---------------------------------------------------------------- 霹雳电球

func _t_voltorb() -> void:
	var sim = _duel("voltorb", 1, "squirtle", Vector2(240, 540), Vector2(240, 200))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "voltorb" and me.role == "speedster" and me.stance == "charger" and me.move_style == "melee" and me.identity_key == "roll_blast", "voltorb identity fields")
	var evs := _walk(sim, me, Vector2.UP, 300.0)
	_check(me.counter("spin") == 3, "rolling 300 px builds 3 Spin (%d)" % me.counter("spin"))
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	sim.identity.reset_positions(sim)
	var tackle := _move(sim, me, "canon_tackle")
	sim.apply_hit(me, en, tackle)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "roll_blast", "decision": "roll_blast"}).size() == 1 and me.counter("spin") == 0, "Tackle sets off the roll blast")
	var blast := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:voltorb:roll_blast"})
	_check(blast >= 15, "blast damage from Spin + area (%d)" % blast)
	# 爆破后的恢复空档：站定、不能出手、受伤更多
	_check(me.temp_stance() == "blast_recover" and sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "recovery gap after the blast")
	var punished: int = int(sim.compute_damage(en, me, "canon_water_gun")["amount"])
	_steps(sim, 1.1)
	_check(me.temp_stance() == "", "recovery ends")
	var normal: int = int(sim.compute_damage(en, me, "canon_water_gun")["amount"])
	_check(punished > normal, "punish the recovery: more damage taken (%d > %d)" % [punished, normal])
	# 反制：横向闪避出爆破范围
	var s2 = _sim(_cfg(), 19, _duo("voltorb", 1, "pikachu", "squirtle", "charmander"))
	_freeze(s2); _mute(s2, s2.get_active_unit("a1"))
	var v2 = s2.get_active_unit("a1")
	var t2 = s2.get_active_unit("b1")
	var side = s2.get_active_unit("b2")
	v2.position = Vector2(240, 300)
	t2.position = Vector2(240, 300 - v2.radius - t2.radius - 10.0)
	side.position = Vector2(240 + 200.0, 300)
	s2.get_active_unit("a2").position = Vector2(60, 540)
	s2.identity.reset_positions(s2)
	s2.identity.counter_change(s2, v2, "spin", 3, true)
	s2.apply_hit(v2, t2, tackle)
	var e2: Array = s2.drain_events()
	_check(_find(e2, "identity_proc", {"rule_id": "roll_blast"}).size() == 1 and _find(e2, "damage", {"target_id": side.id}).is_empty(), "an enemy that sidestepped the blast radius is safe")
	# 停下滚动转速衰减
	var s3 = _duel("voltorb", 1, "squirtle", Vector2(240, 400), Vector2(240, 340))
	var v3 = s3.get_active_unit("player")
	s3.identity.counter_change(s3, v3, "spin", 3, true)
	_steps(s3, 4.3)
	_check(v3.counter("spin") <= 1, "stopping drains Spin (%d)" % v3.counter("spin"))


# 顽皮雷弹：十万伏特命中也积累转速，满 3 层撞击引发更大的爆炸（explosion），之后恢复空档更长
func _t_electrode() -> void:
	var sim = _duel("voltorb", 2, "squirtle", Vector2(240, 540), Vector2(240, 200))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "electrode" and me.role == "speedster" and me.stance == "charger" and me.move_style == "melee" and me.identity_key == "volt_explosion", "electrode identity fields")
	var tackle := _move(sim, me, "canon_tackle")
	var bolt := _move(sim, me, "canon_thunderbolt")
	_check(tackle == "canon_tackle@electrode" and bolt == "canon_thunderbolt@electrode" and sim.config.move(bolt)["kind"] == "projectile", "Tackle + Thunderbolt kit (both tuned)")
	# 十万伏特命中积累转速（ICD 内只算一次）
	sim.apply_hit(me, en, bolt)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "volt_charge", "decision": "volt_charge"}).size() == 1 and me.counter("spin") == 1, "Thunderbolt hit charges 1 Spin")
	sim.apply_hit(me, en, bolt)
	sim.drain_events()
	_check(me.counter("spin") == 1, "volt_charge respects its ICD")
	# 滚动再加 2 层（每满 roll.distance 像素一层；_walk 每 tick 12 像素）
	var roll_d := _electrode_rule("roll")["trigger"]["distance"] as float
	_walk(sim, me, Vector2.UP, ceilf(roll_d / 12.0) * 12.0 * 2.0 + 2.0)
	_check(me.counter("spin") == 3, "rolling 2 x %.0f px adds 2 Spin (%d)" % [roll_d, me.counter("spin")])
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 20.0)
	sim.identity.reset_positions(sim)
	sim.apply_hit(me, en, tackle)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "explosion", "decision": "explosion"}).size() == 1 and me.counter("spin") == 0, "Tackle at 3 Spin sets off the Explosion")
	var blast := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:voltorb:explosion"})
	_check(blast >= 15, "Explosion damage from Spin + area (%d)" % blast)
	_check(me.temp_stance() == "blast_recover" and sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "recovery gap after the Explosion")
	var punished: int = int(sim.compute_damage(en, me, "canon_water_gun")["amount"])
	var rec: float = 0.0
	for ef in _electrode_rule("explosion")["effects"]:
		if String(ef["do"]) == "temp_stance":
			rec = float(ef["duration"])
	_steps(sim, rec - 0.2)
	_check(rec > 0.8 and me.temp_stance() == "blast_recover", "the Explosion's recovery (%.1f s) outlasts Voltorb's 0.8 s" % rec)
	_steps(sim, 0.4)
	_check(me.temp_stance() == "", "recovery ends")
	var normal: int = int(sim.compute_damage(en, me, "canon_water_gun")["amount"])
	_check(punished > normal, "punish the recovery: more damage taken (%d > %d)" % [punished, normal])
	# 反制：转速不足时撞击不会爆炸
	var s1 = _duel("voltorb", 2, "squirtle", Vector2(240, 400), Vector2(240, 360))
	var m1 = s1.get_active_unit("player")
	s1.identity.counter_change(s1, m1, "spin", 2, true)
	s1.apply_hit(m1, s1.get_active_unit("opponent"), tackle)
	_check(_find(s1.drain_events(), "identity_proc", {"rule_id": "explosion"}).is_empty() and m1.counter("spin") == 2, "no Explosion below 3 Spin")
	# 爆炸半径比霹雳电球大：90 像素外的敌人也会被炸到，横向拉开到 140 像素外才安全
	var s2 = _sim(_cfg(), 19, _duo("voltorb", 2, "pikachu", "squirtle", "charmander"))
	_freeze(s2); _mute(s2, s2.get_active_unit("a1"))
	var v2 = s2.get_active_unit("a1")
	var t2 = s2.get_active_unit("b1")
	var near = s2.get_active_unit("b2")
	v2.position = Vector2(240, 300)
	t2.position = Vector2(240, 300 - v2.radius - t2.radius - 10.0)
	near.position = Vector2(240 + 90.0, 300)
	s2.get_active_unit("a2").position = Vector2(60, 540)
	s2.identity.reset_positions(s2)
	s2.identity.counter_change(s2, v2, "spin", 3, true)
	s2.apply_hit(v2, t2, tackle)
	var e2: Array = s2.drain_events()
	_check(_find(e2, "damage", {"target_id": near.id, "move_id": "identity:voltorb:explosion"}).size() == 1, "an enemy 90 px away is caught by the wider Explosion")
	_clear_icd(v2)
	_steps(s2, 1.2)
	s2.drain_events()
	near.position = Vector2(240 + 140.0, 300)
	s2.identity.counter_change(s2, v2, "spin", 3, true)
	s2.apply_hit(v2, t2, tackle)
	e2 = s2.drain_events()
	_check(_find(e2, "identity_proc", {"rule_id": "explosion"}).size() == 1 and _find(e2, "damage", {"target_id": near.id}).is_empty(), "an enemy that spread out to 140 px is safe")
	# 进化必须是升级：同一目标、同样 3 层转速，顽皮雷弹的大爆炸伤害不低于霹雳电球的滚动爆破，且半径更大
	var blast_of := func(stage: int, rid: String) -> int:
		var sx = _duel("voltorb", stage, "squirtle", Vector2(240, 400), Vector2(240, 360))
		var ux = sx.get_active_unit("player")
		sx.identity.counter_change(sx, ux, "spin", 3, true)
		sx.apply_hit(ux, sx.get_active_unit("opponent"), _move(sx, ux, "canon_tackle"))
		return _sum_damage(sx.drain_events(), {"move_id": "identity:voltorb:" + rid})
	var v_blast: int = blast_of.call(1, "roll_blast")
	var e_blast: int = blast_of.call(2, "explosion")
	var v_radius := 0.0
	var e_radius := 0.0
	for ef in _voltorb_rule("roll_blast", "roll_blast")["effects"]:
		if String(ef["do"]) == "bonus_damage":
			v_radius = float(ef["radius"])
	for ef in _electrode_rule("explosion")["effects"]:
		if String(ef["do"]) == "bonus_damage":
			e_radius = float(ef["radius"])
	_check(v_blast > 0 and e_blast >= v_blast and e_radius > v_radius, "evolution upgrades the blast: Explosion %d >= Roll Blast %d at 3 Spin, radius %.0f > %.0f" % [e_blast, v_blast, e_radius, v_radius])
	# 进化差异：霹雳电球的充电光束命中不积累转速
	var s0 = _duel("voltorb", 1, "squirtle", Vector2(240, 400), Vector2(240, 250))
	var v0 = s0.get_active_unit("player")
	s0.apply_hit(v0, s0.get_active_unit("opponent"), _move(s0, v0, "canon_charge_beam"))
	s0.drain_events()
	_check(v0.counter("spin") == 0, "voltorb's Charge Beam does not charge Spin (evolution adds it)")
	# 真实进化：个性切换、转速清零、最大 HP 不下降（占位形态曾因缺 stat_mult 进化后掉血）
	var s3 = _duel("voltorb", 1, "squirtle", Vector2(240, 400), Vector2(240, 250))
	var v3 = s3.get_active_unit("player")
	var hp_before: int = v3.max_hp
	s3.identity.counter_change(s3, v3, "spin", 2, true)
	s3.evolve_unit(v3)
	s3.drain_events()
	_check(v3.form_id == "electrode" and v3.identity_key == "volt_explosion" and v3.counter("spin") == 0, "evolving switches to volt_explosion and resets Spin")
	_check(v3.max_hp >= hp_before, "evolving into Electrode does not lower max HP (%d -> %d)" % [hp_before, v3.max_hp])



func _electrode_rule(rule_id: String) -> Dictionary:
	return _voltorb_rule("volt_explosion", rule_id)


func _voltorb_rule(key: String, rule_id: String) -> Dictionary:
	var ident: Dictionary = IdentityData.family("voltorb")["identities"][key]
	for r in ident["rules"]:
		if String(r["id"]) == rule_id:
			return r
	return {}


# ---------------------------------------------------------------- 种子 1v1 对战

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := [["pikachu", 2], ["squirtle", 3], ["charmander", 3], ["bulbasaur", 3]]
	var need := {
		"magnemite": ["lock_on", "magnet_mark", "chain_volley"],
		"farfetchd": ["seize_window", "focused_slash"],
		"doduo": ["stampede", "charge_through"],
		"seel": ["chill_brace", "ice_floe"],
		"grimer": ["mire_aura", "mire_flood"],
		"shellder": ["clamp", "spike_burst", "spike_skin"],
		"gastly": ["shadow_dive", "phantom_strike", "venom_dive"],
		"onix": ["steelix_front_brace", "steelix_far_breath"],
		"drowzee": ["mind_sap", "deep_trance"],
		"krabby": ["claw_charge", "crab_break"],
		"voltorb": ["roll_blast", "explosion"],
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
			var sim = BattleSim.new(cfg, 700 + n, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": [fid], "start_stage": stage}, {"side": "opponent", "roster": [o[0]], "start_stage": o[1]}]})
			sim.set_tactics("player", true)
			sim.set_tactics("opponent", true)
			while not sim.is_over and sim.elapsed < 480.0:
				sim.step()
				for ev in sim.drain_events():
					var t := String(ev["type"])
					if t == "identity_proc" and String(ev.get("family", "")) == fid and String(ev.get("side", "")) == "player":
						procs[String(ev.get("decision", ev["rule_id"]))] = int(procs.get(String(ev.get("decision", ev["rule_id"])), 0)) + 1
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
