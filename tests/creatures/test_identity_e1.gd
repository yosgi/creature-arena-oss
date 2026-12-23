extends SceneTree

# v7 批次 e1 内容测试：蛋蛋、卡拉卡拉、沙瓦郎、快拳郎、大舌头、瓦斯弹、独角犀牛、吉利蛋、蔓藤怪 9 条进化线。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（拉开 / 贴近距离、等待衰减 / CD、走出区域、躲开前摇），进化带来可感知的玩法变化，
# 种子 1v1 对战中出现定位决策事件与个性 identity_proc；同时检查音效、特效 profile、文案与审计字段。
# 101–151 号形态不在 moves_canon 的 learners 里，所以本批不覆盖配招、不派生招式变体：打法全部由规则、姿态与 stat_mult 塑造。
#   godot --headless --path . -s res://tests/creatures/test_identity_e1.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const FAMILIES := ["exeggcute", "cubone", "hitmonlee", "hitmonchan", "lickitung", "koffing", "rhyhorn", "chansey", "tangela"]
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
	_run("exeggcute_egg_scatter", _t_exeggcute)
	_run("exeggutor_coconut_canopy", _t_exeggutor)
	_run("cubone_bone_toss", _t_cubone)
	_run("marowak_thick_club", _t_marowak)
	_run("hitmonlee_jump_kick_and_crash", _t_hitmonlee)
	_run("hitmonchan_cross_counter", _t_hitmonchan)
	_run("lickitung_tongue_hook", _t_lickitung)
	_run("koffing_smog_and_explosion", _t_koffing)
	_run("weezing_gas_shroud", _t_weezing)
	_run("rhyhorn_rush_ram", _t_rhyhorn)
	_run("rhydon_drill_ram", _t_rhydon)
	_run("chansey_lucky_egg", _t_chansey)
	_run("tangela_bind_and_ingrain", _t_tangela)
	_run("seeded_1v1_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_e1: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_e1: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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



# 让单位结算一次招式（前摇结束时的 resolve_attack）。
func _resolve(sim, u, move_id: String, target) -> void:
	u.current_move_id = move_id
	u.target_id = target.id
	sim.set_unit_state(u, "attacking", target.id)
	sim.resolve_attack(u)
	u.current_move_id = ""
	sim.set_unit_state(u, "idle", target.id)




func _near(a, b, gap: float = 6.0) -> Vector2:
	# b 正上方、边缘距离 gap 的位置（a 站在那里）
	return Vector2(b.position.x, b.position.y + a.radius + b.radius + gap)


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	var curated: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/curated_loadouts_151.json"))["forms"]
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_e1.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_e1.md")
	var sound_bytes := {}
	for f in DirAccess.get_files_at("res://assets/audio/identity/"):
		if String(f).ends_with(".ogg") and not FAMILIES.has(String(f).get_basename()):
			sound_bytes[FileAccess.get_md5("res://assets/audio/identity/" + String(f))] = String(f)
	for f in DirAccess.get_files_at("res://assets/audio/"):
		if String(f).ends_with(".ogg"):
			sound_bytes[FileAccess.get_md5("res://assets/audio/" + String(f))] = String(f)
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "e1", "%s is batch e1" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			if form_id == "blissey":
				continue  # Covered by the focused Johto test and roster audit.
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var keys := {}
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_e1.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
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
			for f in ["signature", "partner_skill"]:
				_check(not e.has(f), "%s keeps its curated %s" % [form_id, f])
			if e.has("move_tuning"):
				var kit: Array = curated[form_id]["moves"]
				_check(e.get("moves", []) == kit, "%s tunes its existing curated moves" % form_id)
				for mid in e["move_tuning"]:
					_check(mid in kit, "%s tuning stays within its curated kit" % form_id)
			else:
				_check(not e.has("moves"), "%s keeps its curated moves" % form_id)
			var vfx := String(e.get("vfx", ""))
			var prof: Dictionary = (fam.get("vfx_profiles", {}) as Dictionary).get(vfx, {})
			_check(prof.has("cast") and prof.has("impact") and prof.has("low") and prof.has("travel") and prof.has("type"), "%s vfx profile %s complete" % [form_id, vfx])
			var sfx := String(e.get("sfx", ""))
			var snd: Dictionary = (fam.get("sfx_sounds", {}) as Dictionary).get(sfx, {})
			_check(not snd.is_empty() and FileAccess.file_exists(String(snd.get("path", ""))), "%s sfx %s file exists" % [form_id, sfx])
			var c: Dictionary = cfg.creature(fam_id)
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fam_id, c)
			u.apply_stage(c, int(e["stage"]))
			_check(u.role == String(fam["role"]) and u.form_id == form_id and u.stance == String(e["stance"]) and u.identity_key == key, "%s merged (role %s, stance %s)" % [form_id, u.role, u.stance])
			# 姿态的移动画像与实际配招一致（ranged / support 需要伤害弹道，否则就该是近战姿态）
			var shot := false
			for mid in u.move_ids:
				var mv: Dictionary = cfg.move(mid)
				shot = shot or (String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0)
			_check(u.move_style == String(IdentityData.stance(String(e["stance"])).get("move_style", "")) and (shot or not (u.move_style in ["ranged", "support"])), "%s move_style %s fits its moves" % [form_id, u.move_style])
		if order.size() > 1:
			_check(keys.size() == order.size(), "%s: every stage has its own identity (evolution changes the rules)" % fam_id)
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg extracted" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_e1.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not sound_bytes.has(md5), "%s.ogg is distinct from %s" % [fam_id, sound_bytes.get(md5, "")])
		sound_bytes[md5] = fam_id + ".ogg"
	_check(Loc.AREAS.has("identity_e1"), "Loc area identity_e1")


# ---------------------------------------------------------------- 蛋蛋 → 椰蛋树

func _t_exeggcute() -> void:
	var sim = _duel("exeggcute", 1, "machop", Vector2(240, 400), Vector2(240, 340))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "exeggcute" and me.role == "supporter" and me.stance == "controller" and me.move_style == "support" and me.identity_key == "egg_scatter", "exeggcute identity fields")
	me.position = _near(me, en)
	# 高血量被打：不散开
	sim.apply_hit(en, me, "t_weak")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "egg_scatter"}).is_empty(), "healthy: no scatter")
	me.hp = int(me.max_hp * 0.4)
	var hp0: int = me.hp
	var y0: float = me.position.y
	me.speed = 70.0
	sim.apply_hit(en, me, "t_weak")
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "egg_scatter", "decision": "egg_scatter", "vfx": "identity_exeggcute", "sfx": "identity_exeggcute"}).size() == 1, "egg_scatter when pressed in melee at low HP")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "egg_nest", "affects": "ally"}).size() == 1, "dashes away and drops a healing nest")
	_steps(sim, 0.4, evs)
	_check(me.position.y > y0 + 60.0, "the eggs scattered away (%.0f → %.0f)" % [y0, me.position.y])
	# 留在蛋巢里回血；离开蛋巢就没有
	var nest: Vector2 = Vector2(_find(evs, "zone_spawned", {"def_id": "egg_nest"})[0]["position"])
	me.position = nest
	var heal_evs: Array = []
	_steps(sim, 1.1, heal_evs)
	var healed := 0
	for h in _find(heal_evs, "heal", {"unit_id": me.id}):
		healed += int(h["amount"])
	_check(healed > 0 and me.hp > hp0 - 20, "standing in the nest heals (+%d)" % healed)
	me.position = nest + Vector2(0, 160)
	heal_evs.clear()
	_steps(sim, 1.1, heal_evs)
	_check(_find(heal_evs, "heal", {"unit_id": me.id}).is_empty(), "counter: chased out of the nest, no healing")
	# 反制：从远处打它不会触发散开
	var s2 = _duel("exeggcute", 1, "machop", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	m2.hp = int(m2.max_hp * 0.4)
	m2.speed = 70.0
	s2.apply_hit(s2.get_active_unit("opponent"), m2, "t_weak")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "egg_scatter"}).is_empty(), "counter: hit from range, the eggs do not scatter")
	# 催眠后读梦：目标醒来时暴露
	sim.drain_events()
	en.status_immune.clear()
	sim.apply_status(en, "sleep", 1.8, me.id)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "dream_read", "decision": "dream_read"}).size() == 1 and en.has_status("exposed"), "dream_read: a sleeper is exposed")


func _t_exeggutor() -> void:
	var sim = _duel("exeggcute", 2, "machop", Vector2(240, 460), Vector2(240, 280))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "exeggutor" and me.stance == "controller" and me.identity_key == "coconut_canopy", "exeggutor identity fields")
	var bomb := _move(sim, me, "canon_seed_bomb")
	_check(bomb != "", "Seed Bomb in the kit")
	sim.apply_hit(me, en, bomb)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "coconut_drop", "decision": "coconut_drop"}).size() == 1, "long-range Seed Bomb drops a coconut")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:exeggcute:coconut_drop"}) > 0 and en.has_status("slow"), "the coconut hits and slows")
	_check(_find(evs, "identity_proc", {"rule_id": "egg_scatter"}).is_empty(), "evolution replaced the scatter escape")
	# 反制：贴近到射程内，椰子不落
	var s2 = _duel("exeggcute", 2, "machop", Vector2(240, 400), Vector2(240, 340))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.position = _near(m2, e2, 20.0)
	s2.apply_hit(m2, e2, bomb)
	var e2v: Array = s2.drain_events()
	_check(_find(e2v, "identity_proc", {"rule_id": "coconut_drop"}).is_empty() and not e2.has_status("slow"), "counter: up close the coconut never falls")
	# 2v2：队友残血 → 树荫（回复区 + 护盾）
	var s3 = _sim(_cfg(), 17, _duo("exeggcute", 2, "pikachu", "charmander", "bulbasaur"))
	_freeze(s3); _mute(s3, s3.get_active_unit("a1"))
	var ex = s3.get_active_unit("a1")
	var ally = s3.get_active_unit("a2")
	ex.position = Vector2(220, 460)
	ally.position = Vector2(260, 440)
	s3.get_active_unit("b1").position = Vector2(260, 300)
	s3.get_active_unit("b2").position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.35)
	var hp0: int = ally.hp
	evs = []
	_steps(s3, 1.4, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "canopy_shade", "decision": "canopy_shade"}).size() == 1, "canopy_shade for a low ally")
	_check(_find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1 and ally.hp > hp0, "the ally is shielded and healed under the canopy (%d → %d)" % [hp0, ally.hp])


# ---------------------------------------------------------------- 卡拉卡拉 → 嘎啦嘎啦

func _t_cubone() -> void:
	var sim = _duel("cubone", 1, "charmander", Vector2(240, 590), Vector2(240, 120))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "cubone" and me.role == "attacker" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "bone_toss", "cubone identity fields (melee attacker)")
	# 远处走动：骨头扫不到目标
	var evs := _walk(sim, me, Vector2.UP, 205.0)
	_check(_find(evs, "identity_proc", {"rule_id": "bone_toss"}).size() == 1 and _find(evs, "damage", {"target_id": en.id}).is_empty(), "too far away: the bone misses")
	_steps(sim, 0.6)
	evs = _walk(sim, me, Vector2.UP, 200.0)
	var toss := _find(evs, "identity_proc", {"rule_id": "bone_toss", "decision": "bone_toss", "sfx": "identity_cubone"})
	_check(toss.size() == 1 and me.counter("bone") == 1, "closing in throws the bone")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:cubone:bone_toss"}) > 0, "the toss hits before Cubone arrives")
	me.position = _near(me, en)
	sim.identity.reset_positions(sim)
	var head := _move(sim, me, "canon_headbutt")
	sim.apply_hit(me, en, head)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "bone_return", "decision": "bone_return"}).size() == 1 and me.counter("bone") == 0, "the bone returns on the next Headbutt")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:cubone:bone_return"}) > 0, "return hit lands")
	# 反制：掷骨后离开近身，骨头 3 秒后落空
	var s2 = _duel("cubone", 1, "charmander", Vector2(240, 400), Vector2(240, 300))
	var c2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, c2, "bone", 1, true)
	_steps(s2, 3.2)
	c2.position = _near(c2, e2)
	s2.drain_events()
	s2.apply_hit(c2, e2, head)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "bone_return"}).is_empty() and c2.counter("bone") == 0, "counter: stay away for 3 s and the bone falls short")


func _t_marowak() -> void:
	var sim = _duel("cubone", 2, "charmander", Vector2(240, 590), Vector2(240, 120))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "marowak" and me.stance == "charger" and me.identity_key == "thick_club", "marowak identity fields")
	var evs := _walk(sim, me, Vector2.UP, 205.0)
	_steps(sim, 0.6)
	evs.append_array(_walk(sim, me, Vector2.UP, 200.0))
	_check(_find(evs, "identity_proc", {"rule_id": "bone_toss"}).size() == 2 and me.counter("bone") == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:cubone:bone_toss"}) > 0, "marowak tosses its club")
	me.position = _near(me, en)
	sim.identity.reset_positions(sim)
	var y0: float = en.position.y
	sim.apply_hit(me, en, _move(sim, me, "canon_headbutt"))
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "club_return", "decision": "club_return"}).size() == 1, "evolution: club_return")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1, "the returning club knocks the target back")
	_steps(sim, 0.3)
	_check(en.position.y < y0 - 30.0, "target pushed away (%.0f → %.0f)" % [y0, en.position.y])
	# 濒危奋起：低血受击时攻击上升（一次，长 ICD）
	me.hp = int(me.max_hp * 0.3)
	sim.drain_events()
	sim.apply_hit(en, me, "t_weak")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "bone_keeper", "decision": "bone_keeper"}).size() == 1 and me.has_status("attack_up_1"), "bone_keeper rallies at low HP")
	sim.remove_status(me, "attack_up_1", "expired")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(en, me, "t_weak")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "bone_keeper"}).is_empty() and not me.has_status("attack_up_1"), "counter: the rally has a long cooldown, keep trading after it fades")


# ---------------------------------------------------------------- 沙瓦郎

func _t_hitmonlee() -> void:
	var sim = _duel("hitmonlee", 2, "charmander", Vector2(240, 560), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "hitmonlee" and me.role == "speedster" and me.stance == "flanker" and me.move_style == "melee" and me.identity_key == "high_jump_kick", "hitmonlee identity fields")
	var kick := _move(sim, me, "canon_low_kick")
	var evs := _walk(sim, me, Vector2.UP, 185.0)
	_check(_find(evs, "identity_proc", {"rule_id": "spring_up", "decision": "spring_up"}).size() == 1 and me.counter("spring") == 1, "a run-up readies the jump kick")
	var plain: int = int(sim.compute_damage(me, en, kick)["amount"])
	me.position = _near(me, en)
	sim.identity.reset_positions(sim)
	var y0: float = en.position.y
	sim.apply_hit(me, en, kick)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "high_jump_kick", "decision": "high_jump_kick", "sfx": "identity_hitmonlee"}).size() == 1 and me.counter("spring") == 0, "high_jump_kick consumes the run-up")
	var bonus := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:hitmonlee:high_jump_kick"})
	_check(bonus >= plain / 4, "the flying knee adds a heavy hit (+%d on a %d kick)" % [bonus, plain])
	_steps(sim, 0.3)
	_check(en.position.y < y0 - 30.0, "and kicks the target away")
	# 没有助跑：普通踢击
	sim.drain_events()
	sim.apply_hit(me, en, kick)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "high_jump_kick"}).is_empty(), "no run-up, no jump kick")
	# 反制：起跳时横向闪开 → 落空摔倒，站定且受伤更多
	var s2 = _duel("hitmonlee", 2, "charmander", Vector2(240, 420), Vector2(240, 250))
	var h2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, h2, "spring", 1, true)
	var hp0: int = e2.hp
	_resolve(s2, h2, kick, e2)
	var e2v: Array = s2.drain_events()
	_check(_find(e2v, "identity_proc", {"rule_id": "jump_crash", "decision": "jump_crash"}).size() == 1 and e2.hp == hp0 and h2.counter("spring") == 0, "dodged jump kick: crash, no damage")
	_check(h2.temp_stance() == "crash" and s2.identity.blocks_attack(h2) and s2.identity.blocks_movement(h2), "the crash leaves it on the ground")
	var punished: int = int(s2.compute_damage(e2, h2, "t_big")["amount"])
	_steps(s2, 0.9)
	_check(h2.temp_stance() == "", "the crash ends")
	var normal: int = int(s2.compute_damage(e2, h2, "t_big")["amount"])
	_check(punished > normal, "punish the crash (%d > %d)" % [punished, normal])


# ---------------------------------------------------------------- 快拳郎

func _t_hitmonchan() -> void:
	var sim = _duel("hitmonchan", 2, "machop", Vector2(240, 400), Vector2(240, 340))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "hitmonchan" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "cross_counter", "hitmonchan identity fields")
	me.position = _near(me, en, 20.0)
	sim.identity.reset_positions(sim)
	# 小招前摇不值得闪
	sim.identity.on_windup(sim, en, "t_weak")
	_check(sim.drain_events().is_empty() and me.counter("cross") == 0, "a weak wind-up is not worth a slip")
	var x0: float = me.position.x
	me.speed = 90.0
	sim.identity.on_windup(sim, en, "t_big")
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "slip", "decision": "slip"}).size() == 1 and me.counter("cross") == 1, "slips a heavy wind-up next to it")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "bob and weave (sidestep)")
	_steps(sim, 0.3)
	_check(absf(me.position.x - x0) > 20.0, "moved sideways (%.0f → %.0f)" % [x0, me.position.x])
	me.position = _near(me, en)
	en.status_immune.clear()
	sim.drain_events()
	sim.apply_hit(me, en, _move(sim, me, "canon_low_kick"))
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "cross_counter", "decision": "cross_counter"}).size() == 1 and me.counter("cross") == 0, "cross_counter answers the slip")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:hitmonchan:cross_counter"}) > 0 and en.has_status("stun"), "counter punch hits and stuns")
	# 反制：从远处出招（或用小招），它无从闪避反击
	var s2 = _duel("hitmonchan", 2, "machop", Vector2(240, 460), Vector2(240, 300))
	var h2 = s2.get_active_unit("player")
	h2.speed = 90.0
	s2.identity.on_windup(s2, s2.get_active_unit("opponent"), "t_big")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "slip"}).is_empty() and h2.counter("cross") == 0, "counter: wind up from range, nothing to counter")
	# 反制：闪身后 2 秒不接拳，反击机会消失
	s2.identity.counter_change(s2, h2, "cross", 1, true)
	_steps(s2, 2.2)
	_check(h2.counter("cross") == 0, "the counter window fades")


# ---------------------------------------------------------------- 大舌头

func _t_lickitung() -> void:
	var sim = _duel("lickitung", 1, "pikachu", Vector2(240, 460), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "lickitung" and me.role == "defender" and me.stance == "guardian" and me.move_style == "tank" and me.identity_key == "tongue_lash", "lickitung identity fields")
	var wind := _move(sim, me, "canon_icy_wind")
	var d0: float = me.position.distance_to(en.position)
	sim.apply_hit(me, en, wind)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "tongue_hook", "decision": "tongue_hook", "sfx": "identity_lickitung"}).size() == 1, "mid-range Icy Wind: tongue hook")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1 and en.has_status("stun"), "the tongue grabs the target")
	var d1: float = me.position.distance_to(en.position)
	_check(d1 < d0 - 60.0, "reeled into melee (%.0f → %.0f)" % [d0, d1])
	# 舌钩 CD：再命中也不拉
	en.position = Vector2(240, 330)
	en.status_immune.clear()
	sim.remove_status(en, "stun", "expired")
	_steps(sim, 1.0)
	sim.drain_events()
	sim.apply_hit(me, en, wind)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "tongue_hook"}).is_empty(), "counter: bait the hook, then poke during its cooldown")
	# 反制：站在舌钩距离外
	var s2 = _duel("lickitung", 1, "pikachu", Vector2(240, 500), Vector2(240, 260))
	var l2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(l2, e2, wind)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "tongue_hook"}).is_empty() and not e2.has_status("stun"), "counter: beyond hook range, no pull")
	# 舔击：麻痹的目标被泰山压顶时额外受伤
	var s3 = _duel("lickitung", 1, "pikachu", Vector2(240, 400), Vector2(240, 340))
	var l3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	l3.position = _near(l3, e3)
	s3.apply_status(e3, "paralysis", 2.0, l3.id)
	s3.drain_events()
	s3.apply_hit(l3, e3, _move(s3, l3, "canon_body_slam"))
	var e3v: Array = s3.drain_events()
	_check(_find(e3v, "identity_proc", {"rule_id": "lick_numb"}).size() == 1 and _sum_damage(e3v, {"move_id": "identity:lickitung:lick_numb"}) > 0, "lick_numb on a paralyzed target")
	# 2v2：队友残血 → 伸舌把威胁拉离队友
	var s4 = _sim(_cfg(), 23, _duo("lickitung", 1, "pikachu", "machop", "bulbasaur"))
	_freeze(s4); _mute(s4, s4.get_active_unit("a1"))
	var lk = s4.get_active_unit("a1")
	var ally = s4.get_active_unit("a2")
	var foe = s4.get_active_unit("b1")
	lk.position = Vector2(140, 460)
	ally.position = Vector2(300, 440)
	foe.position = Vector2(300, 400)
	s4.get_active_unit("b2").position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.4)
	var fd0: float = foe.position.distance_to(ally.position)
	evs = []
	_steps(s4, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "tongue_rescue", "decision": "tongue_rescue"}).size() == 1 and foe.has_status("slow"), "tongue_rescue hooks the threat off a low ally")
	_check(foe.position.distance_to(ally.position) > fd0 + 60.0 and foe.position.distance_to(lk.position) < 80.0, "the threat is pulled away to Lickitung")


# ---------------------------------------------------------------- 瓦斯弹 → 双弹瓦斯

func _t_koffing() -> void:
	var sim = _duel("koffing", 1, "machop", Vector2(240, 460), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "koffing" and me.role == "attacker" and me.stance == "mobile_poke" and me.move_style == "ranged" and me.identity_key == "smog_leak", "koffing identity fields")
	sim.apply_status(en, "poisoned", 3.0, me.id)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "smog_cloud", "decision": "smog_cloud"}).size() == 1, "poisoning leaves a smog cloud")
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "smog"})
	_check(zs.size() == 1 and Vector2(zs[0]["position"]).distance_to(en.position) < 1.0 and is_equal_approx(float(zs[0]["radius"]), 60.0), "the cloud sits on the target")
	var in_cloud: Array = []
	_steps(sim, 1.6, in_cloud)
	_check(_sum_damage(in_cloud, {"target_id": en.id, "move_id": "identity:koffing:smog_cloud"}) > 0 and en.has_status("speed_down_1"), "standing in the smog hurts and slows")
	en.position = Vector2(60, 60)
	var out_cloud: Array = []
	_steps(sim, 1.0, out_cloud)
	_check(_sum_damage(out_cloud, {"target_id": en.id, "move_id": "identity:koffing:smog_cloud"}) == 0, "counter: walk out of the smog")
	# 自爆：低血被贴身
	var s2 = _duel("koffing", 1, "machop", Vector2(240, 400), Vector2(240, 340))
	var k2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	k2.position = _near(k2, e2)
	k2.hp = int(k2.max_hp * 0.25)
	var y0: float = e2.position.y
	s2.apply_hit(e2, k2, "t_weak")
	var e2v: Array = s2.drain_events()
	_check(_find(e2v, "identity_proc", {"rule_id": "self_destruct", "decision": "self_destruct"}).size() == 1, "cornered at low HP: self-destruct")
	_check(_sum_damage(e2v, {"target_id": e2.id, "move_id": "identity:koffing:self_destruct"}) > 0 and k2.is_alive(), "the blast hurts the diver, Koffing survives it")
	_steps(s2, 0.3)
	_check(e2.position.y < y0 - 30.0, "and blows the diver back")
	# 反制：从远处收掉它
	var s3 = _duel("koffing", 1, "machop", Vector2(240, 460), Vector2(240, 300))
	var k3 = s3.get_active_unit("player")
	k3.hp = int(k3.max_hp * 0.25)
	s3.apply_hit(s3.get_active_unit("opponent"), k3, "t_weak")
	_check(_find(s3.drain_events(), "identity_proc", {"rule_id": "self_destruct"}).is_empty(), "counter: finish it from range, no explosion")


func _t_weezing() -> void:
	var sim = _duel("koffing", 2, "machop", Vector2(240, 400), Vector2(240, 340))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "weezing" and me.stance == "artillery" and me.identity_key == "twin_fumes", "weezing identity fields")
	sim.apply_status(en, "poisoned", 3.0, me.id)
	var evs: Array = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "smog"})
	_check(zs.size() == 1 and float(zs[0]["radius"]) > 60.0, "evolution: a wider smog cloud")
	me.position = _near(me, en)
	sim.drain_events()
	sim.apply_hit(en, me, "t_weak")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "gas_shroud", "decision": "gas_shroud"}).size() == 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "shroud", "follow": true}).size() == 1, "a diver triggers the gas shroud around Weezing")
	_steps(sim, 0.6)
	_check(en.has_status("slow"), "the shroud slows the diver")
	# 反制：护罩有 CD
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(en, me, "t_weak")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "gas_shroud"}).is_empty(), "counter: wait out the shroud, it has a cooldown")


# ---------------------------------------------------------------- 独角犀牛 → 钻角犀兽

func _t_rhyhorn() -> void:
	var sim = _duel("rhyhorn", 1, "pikachu", Vector2(240, 480), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "rhyhorn" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "rhino_rush", "rhyhorn identity fields")
	var rock := _move(sim, me, "canon_rock_throw")
	var y0: float = me.position.y
	me.speed = 60.0
	sim.apply_hit(me, en, rock)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "rush", "decision": "rush"}).size() == 1 and me.counter("rush") == 1, "a ranged Rock Throw hit starts the charge")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "charges in a straight line")
	_steps(sim, 0.5)
	_check(me.position.y < y0 - 80.0, "closed the gap (%.0f → %.0f)" % [y0, me.position.y])
	me.position = _near(me, en)
	en.status_immune.clear()
	sim.drain_events()
	var ey: float = en.position.y
	sim.apply_hit(me, en, _move(sim, me, "canon_horn_attack"))
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "horn_ram", "decision": "horn_ram", "sfx": "identity_rhyhorn"}).size() == 1 and me.counter("rush") == 0, "horn_ram after the charge")
	_check(en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1, "the ram stuns and knocks back")
	_steps(sim, 0.3)
	_check(en.position.y < ey - 30.0, "target rammed away")
	# 反制：贴身时扔石头不冲锋；冲锋后 2 秒内避开角撞
	var s2 = _duel("rhyhorn", 1, "pikachu", Vector2(240, 400), Vector2(240, 340))
	var r2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	r2.position = _near(r2, e2, 30.0)
	r2.speed = 60.0
	s2.apply_hit(r2, e2, rock)
	r2.speed = 0.0
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "rush"}).is_empty() and r2.counter("rush") == 0, "up close: no charge")
	s2.identity.counter_change(s2, r2, "rush", 1, true)
	_steps(s2, 2.2)
	r2.position = _near(r2, e2)
	s2.drain_events()
	s2.apply_hit(r2, e2, _move(s2, r2, "canon_horn_attack"))
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "horn_ram"}).is_empty() and not e2.has_status("stun"), "counter: sidestep the charge and the ram fades")


func _t_rhydon() -> void:
	var sim = _duel("rhyhorn", 2, "pikachu", Vector2(240, 480), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "rhydon" and me.stance == "guardian" and me.identity_key == "drill_rush", "rhydon identity fields")
	me.speed = 60.0
	sim.apply_hit(me, en, _move(sim, me, "canon_rock_throw"))
	me.speed = 0.0
	_check(me.counter("rush") == 1, "rhydon charges too")
	me.position = _near(me, en)
	sim.drain_events()
	var horn := _move(sim, me, "canon_megahorn")
	var before: int = int(sim.compute_damage(me, en, horn)["amount"])
	sim.apply_hit(me, en, horn)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "drill_ram", "decision": "drill_ram"}).size() == 1 and en.has_status("exposed"), "evolution: the drill ram exposes the target")
	var after: int = int(sim.compute_damage(me, en, horn)["amount"])
	_check(after > before, "armor pierced: more damage afterwards (%d > %d)" % [after, before])
	_check(_find(evs, "identity_proc", {"rule_id": "horn_ram"}).is_empty(), "the stun ram became the drill")


# ---------------------------------------------------------------- 吉利蛋

func _t_chansey() -> void:
	var sim = _duel("chansey", 1, "machop", Vector2(240, 460), Vector2(240, 300))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "chansey" and me.role == "supporter" and me.stance == "healer" and me.move_style == "support" and me.identity_key == "lucky_egg", "chansey identity fields")
	var gleam := _move(sim, me, "canon_dazzling_gleam")
	me.hp = int(me.max_hp * 0.5)
	var evs: Array = []
	for i in 2:
		sim.apply_hit(me, en, gleam)
		_steps(sim, 0.6)
	evs.append_array(sim.drain_events())
	_check(me.counter("egg") == 2 and _find(evs, "identity_proc", {"rule_id": "egg_bomb"}).is_empty(), "two gleams gather two eggs")
	var hp0: int = me.hp
	sim.apply_hit(me, en, gleam)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "egg_bomb", "decision": "egg_bomb", "sfx": "identity_chansey"}).size() == 1 and me.counter("egg") == 0, "the third gleam throws an Egg Bomb")
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:chansey:egg_bomb"}) > 0 and me.hp > hp0, "the bomb splashes and Chansey heals (%d → %d)" % [hp0, me.hp])
	# 反制：躲开闪耀弹，蛋会坏掉
	var s2 = _duel("chansey", 1, "machop", Vector2(240, 460), Vector2(240, 300))
	var c2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(c2, e2, gleam)
	_steps(s2, 0.6)
	s2.apply_hit(c2, e2, gleam)
	_steps(s2, 6.3)
	_check(c2.counter("egg") == 0, "eggs spoil after 6 s without a hit")
	s2.drain_events()
	s2.apply_hit(c2, e2, gleam)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "egg_bomb"}).is_empty(), "counter: dodge the gleams and no bomb comes")
	# 2v2：队友残血 → 软垫（护盾 + 回复）
	var s3 = _sim(_cfg(), 29, _duo("chansey", 1, "pikachu", "charmander", "bulbasaur"))
	_freeze(s3); _mute(s3, s3.get_active_unit("a1"))
	var ch = s3.get_active_unit("a1")
	var ally = s3.get_active_unit("a2")
	ch.position = Vector2(200, 480)
	ally.position = Vector2(280, 440)
	s3.get_active_unit("b1").position = Vector2(280, 300)
	s3.get_active_unit("b2").position = Vector2(440, 40)
	ally.hp = int(ally.max_hp * 0.3)
	var ahp: int = ally.hp
	evs = []
	_steps(s3, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "soft_cushion", "decision": "soft_cushion"}).size() == 1 and _find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1 and ally.hp > ahp, "soft_cushion shields and heals a low ally")


# ---------------------------------------------------------------- 蔓藤怪

func _t_tangela() -> void:
	var sim = _duel("tangela", 1, "pikachu", Vector2(240, 400), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "tangela" and me.role == "defender" and me.stance == "zone_holder" and me.move_style == "tank" and me.identity_key == "vine_tangle", "tangela identity fields")
	var whip := _move(sim, me, "canon_vine_whip")
	me.position = Vector2(240, en.position.y + me.radius + en.radius + 50.0)
	var evs: Array = []
	for i in 2:
		sim.apply_hit(me, en, whip)
		_steps(sim, 0.6)
	evs.append_array(sim.drain_events())
	_check(me.counter("vines") == 2 and _find(evs, "identity_proc", {"rule_id": "bind"}).is_empty(), "two whips wrap two vines")
	en.status_immune.clear()
	var d0: float = me.position.distance_to(en.position)
	sim.apply_hit(me, en, whip)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "bind", "decision": "bind", "sfx": "identity_tangela"}).size() == 1 and me.counter("vines") == 0, "the third whip binds")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1 and en.has_status("slow") and en.has_status("rooted") and me.position.distance_to(en.position) < d0, "reeled in, rooted and slowed")
	_check(sim.effective_speed(en) <= 0.01, "root prevents movement")
	# 反制：两次之后拉开 4 秒，藤蔓松开
	var s2 = _duel("tangela", 1, "pikachu", Vector2(240, 400), Vector2(240, 330))
	var t2 = s2.get_active_unit("player")
	s2.identity.counter_change(s2, t2, "vines", 2, true)
	_steps(s2, 4.2)
	_check(t2.counter("vines") == 0, "counter: stay out of reach and the vines loosen")
	# 扎根：低血受击时原地扎根回复
	me.hp = int(me.max_hp * 0.35)
	var hp0: int = me.hp
	sim.drain_events()
	sim.apply_hit(en, me, "t_weak")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "ingrain", "decision": "ingrain"}).size() == 1 and me.temp_stance() == "ingrain", "ingrain at low HP")
	_check(sim.identity.blocks_movement(me) and not sim.identity.blocks_attack(me), "rooted: cannot move, can still whip")
	var heal_evs: Array = []
	_steps(sim, 1.2, heal_evs)
	_check(_find(heal_evs, "heal", {"unit_id": me.id}).size() >= 2, "the roots heal over time")
	_steps(sim, 1.5)
	_check(me.temp_stance() == "", "the roots release")


# ---------------------------------------------------------------- 种子 1v1 对战

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := [["pikachu", 2], ["squirtle", 3], ["charmander", 3], ["bulbasaur", 3]]
	var need := {
		"exeggcute": ["coconut_drop", "dream_read"],
		"cubone": ["bone_toss", "club_return"],
		"hitmonlee": ["spring_up", "high_jump_kick", "jump_crash"],
		"hitmonchan": ["slip", "cross_counter"],
		"lickitung": ["tongue_hook", "lick_numb"],
		"koffing": ["smog_cloud", "gas_shroud", "self_destruct"],
		"rhyhorn": ["rush", "drill_ram"],
		"chansey": ["blissey_breathing_room"],
		"tangela": ["bind", "ingrain"],
	}
	var n := 0
	var role_seen := {}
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
		var seen := false
		for d in ROLE_DECISIONS[role]:
			seen = seen or ai.has(d)
		if seen:
			role_seen[role] = true
		# 只有近战招式的输出手（卡拉卡拉线）不走 attacker 战术包（引擎：没有伤害弹道时不撤步、不选射线）；
		# 它的可见决策是掷骨 / 回旋骨头（identity_proc.decision）。
		if not (role == "attacker" and fid == "cubone"):
			_check(seen, "%s: %s role decision events in seeded battles (%s)" % [fid, role, str(ai.keys())])
		var any := false
		for d in need[fid]:
			any = any or procs.has(d)
		_check(any, "%s: signature identity_proc in seeded battles (%s)" % [fid, str(procs.keys())])
	for role in ["attacker", "speedster", "all_rounder", "defender", "supporter"]:
		_check(role_seen.has(role), "batch e1 shows %s decision events" % role)
