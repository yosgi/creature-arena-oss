extends SceneTree

# v7 批次 e3 内容测试：凯罗斯、肯泰罗、鲤鱼王、拉普拉斯、百变怪、伊布、雷伊布、火伊布、多边菌 9 条进化线。
# 用真实数据（data/identity/<family>.json）证明：每个形态的招牌规则在脚本化场景中触发（identity_proc、效果与数值），
# 反制条件让规则失效（钳制后离开、等怒气 / 计数衰减、躲开标记招式、离开冰面 / 热浪、用轻招不给百变怪复制），
# 进化带来可感知的玩法变化，种子 1v1 对战中出现定位决策事件与个性 identity_proc；同时检查音效、特效 profile、文案与审计字段。
#   godot --headless --path . -s res://tests/creatures/test_identity_e3.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const FAMILIES := ["pinsir", "tauros", "magikarp", "lapras", "ditto", "eevee", "jolteon", "flareon", "porygon"]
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
	_run("pinsir_grab_and_toss", _t_pinsir)
	_run("tauros_anger_point", _t_tauros)
	_run("magikarp_flop_and_grit", _t_magikarp)
	_run("gyarados_wrathful_tide", _t_gyarados)
	_run("lapras_ferry_shell", _t_lapras)
	_run("lapras_ferry_guard_2v2", _t_lapras_guard)
	_run("ditto_imposter_copy", _t_ditto)
	_run("eevee_feint_and_flinch", _t_eevee)
	_run("vaporeon_liquid_body", _t_vaporeon)
	_run("jolteon_pin_volt", _t_jolteon)
	_run("flareon_flame_sac", _t_flareon)
	_run("porygon_cyber_code", _t_porygon)
	_run("seeded_1v1_battles_show_identity", _t_seeded)
	if _failures.is_empty():
		print("PASS test_identity_e3: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		print("test_identity_e3: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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


# ---------------------------------------------------------------- 数据 / 资源 / 文案

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
	var canon_moves: Dictionary = canon["moves"]
	var loadouts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/curated_loadouts_151.json"))
	var curated_forms: Dictionary = loadouts["forms"]
	var tables: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_e3.json"))
	var en_t: Dictionary = tables["en"]
	var zh_t: Dictionary = tables["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "en / zh_CN key sets have the same size")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_e3.md")
	var sound_bytes := {}
	for f in DirAccess.get_files_at("res://assets/audio/identity/"):
		if String(f).ends_with(".ogg") and not FAMILIES.has(String(f).get_basename()):
			sound_bytes[FileAccess.get_md5("res://assets/audio/identity/" + String(f))] = String(f)
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "e3", "%s is batch e3" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			if form_id != "porygon2":  # The Johto audit covers the new form.
				order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var stances := {}
		var keys := {}
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			stances[String(e.get("stance", ""))] = true
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_e3.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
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
					var curated: Dictionary = curated_forms.get(pf, {})
					var source: Dictionary = curated.get("source", {})
					var methods: Dictionary = source.get("methods", {})
					ok = ok or learners.has(pf) or not String(methods.get(mid, {}).get("method", "")).is_empty()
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
		if order.size() > 1:
			_check(keys.size() == order.size(), "%s: every stage has its own identity (evolution changes the rules)" % fam_id)
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s.ogg extracted" % fam_id)
		_check(sources.contains("`%s.ogg`" % fam_id), "%s.ogg source recorded in SOURCES_e3.md" % fam_id)
		var md5 := FileAccess.get_md5(path)
		_check(not sound_bytes.has(md5), "%s.ogg is distinct from %s" % [fam_id, sound_bytes.get(md5, "")])
		sound_bytes[md5] = fam_id + ".ogg"
	_check(Loc.AREAS.has("identity_e3"), "Loc area identity_e3")


# ---------------------------------------------------------------- 凯罗斯

func _t_pinsir() -> void:
	var sim = _duel("pinsir", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "pinsir" and me.role == "all_rounder" and me.stance == "bruiser" and me.move_style == "melee" and me.identity_key == "pincer_toss", "pinsir identity fields")
	var throw := _move(sim, me, "canon_vital_throw")
	_check(throw != "", "Vital Throw in the loadout")
	sim.apply_hit(me, en, throw)
	var evs: Array = sim.drain_events()
	var p := _find(evs, "identity_proc", {"rule_id": "pincer_grab", "decision": "pincer_grab"})
	_check(p.size() == 1 and String(p[0]["vfx"]) == "identity_pinsir" and String(p[0]["sfx"]) == "identity_pinsir", "pincer_grab proc with vfx / sfx")
	_check(en.has_status("stun") and _find(evs, "knockback", {"unit_id": en.id, "kind": "grab"}).size() == 1 and me.counter("held") == 1, "the horns clamp the target (stun + pulled in, Held)")
	_check(_find(evs, "identity_proc", {"rule_id": "seismic_toss"}).is_empty(), "no toss on the grabbing hit itself")
	_steps(sim, 1.0)
	sim.drain_events()
	var hp0: int = en.hp
	sim.apply_hit(me, en, throw)
	evs = sim.drain_events()
	var toss := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:pinsir:seismic_toss"})
	_check(_find(evs, "identity_proc", {"rule_id": "seismic_toss", "decision": "seismic_toss"}).size() == 1 and toss > 0 and me.counter("held") == 0, "the next hit tosses the held target (+%d)" % toss)
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and hp0 - en.hp > toss, "the toss throws it clear")
	_check(_find(evs, "identity_proc", {"rule_id": "pincer_grab"}).is_empty(), "the grab has a per-target cooldown")
	# 反制：钳制结束后离开近身范围，等 Held 消散
	var s2 = _duel("pinsir", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var p2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(p2, e2, throw)
	s2.drain_events()
	e2.position = Vector2(240, 120)
	_steps(s2, 2.7)
	_check(p2.counter("held") == 0, "Held fades if the target walks away (2.5 s)")
	e2.position = Vector2(240, 330)
	s2.drain_events()
	s2.apply_hit(p2, e2, throw)
	var e2v: Array = s2.drain_events()
	_check(_find(e2v, "identity_proc", {"rule_id": "seismic_toss"}).is_empty() and _find(e2v, "identity_proc", {"rule_id": "pincer_grab"}).is_empty(), "no toss and no new grab while the grab is on cooldown")


# ---------------------------------------------------------------- 肯泰罗

func _t_tauros() -> void:
	var sim = _duel("tauros", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "tauros" and me.role == "speedster" and me.stance == "charger" and me.move_style == "melee" and me.identity_key == "anger_point", "tauros identity fields")
	sim.identity.on_enter(sim, me)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "intimidate", "decision": "intimidate"}).size() == 1 and en.has_status("attack_down_1"), "entering intimidates nearby enemies")
	var horn := _move(sim, me, "canon_horn_attack")
	sim.apply_hit(me, en, horn)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "bull_rush"}).is_empty(), "no rage, no ram")
	me.max_hp = 100000
	me.hp = 100000
	for i in 3:
		sim.apply_hit(en, me, "scratch")
		_steps(sim, 0.7)
		if i == 1:
			_clear_icd(me)
			sim.drain_events()
			sim.apply_hit(me, en, horn)
			_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "bull_rush"}).is_empty(), "two rage is not enough")
	sim.drain_events()
	_check(me.counter("rage") == 3, "each hit taken stokes rage (%d)" % me.counter("rage"))
	_clear_icd(me)
	sim.apply_hit(me, en, horn)
	evs = sim.drain_events()
	var ram := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:tauros:bull_rush"})
	_check(_find(evs, "identity_proc", {"rule_id": "bull_rush", "decision": "bull_rush"}).size() == 1 and ram > 0 and me.counter("rage") == 0, "Horn Attack spends the rage on a ram (+%d)" % ram)
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1, "the ram knocks the target back")
	# 反制：停止交战，怒气一层层消退
	var s2 = _duel("tauros", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var t2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, t2, "rage", 3, true)
	_steps(s2, 4.3)
	_check(t2.counter("rage") == 2, "rage cools one stack every 4 s (%d)" % t2.counter("rage"))
	s2.drain_events()
	s2.apply_hit(t2, e2, horn)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "bull_rush"}).is_empty(), "cooled down: no ram")


# ---------------------------------------------------------------- 鲤鱼王 → 暴鲤龙

func _t_magikarp() -> void:
	var sim = _duel("magikarp", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "magikarp" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "splash_flop", "magikarp identity fields")
	var splash := _move(sim, me, "curated_splash")
	var x0: float = me.position.x
	me.speed = 90.0
	sim.identity.on_cast(sim, me, splash)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "flop", "decision": "flop"}).size() == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "Splash flops sideways")
	_steps(sim, 0.4)
	_check(absf(me.position.x - x0) > 40.0, "moved sideways (%.0f → %.0f)" % [x0, me.position.x])
	var tackle := _move(sim, me, "canon_tackle")
	sim.drain_events()
	sim.apply_hit(me, en, tackle)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "flail"}).is_empty(), "healthy Magikarp does not flail")
	me.hp = int(me.max_hp * 0.3)
	_steps(sim, 1.6)
	sim.drain_events()
	sim.apply_hit(me, en, tackle)
	evs = sim.drain_events()
	var flail := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:magikarp:flail"})
	_check(_find(evs, "identity_proc", {"rule_id": "flail", "decision": "flail"}).size() == 1 and flail > 0, "low HP: Tackle flails harder (+%d)" % flail)
	_check(flail < int(sim.compute_damage(me, en, tackle)["amount"]), "the flail stays small (still weak at stage 1)")
	# 苦难积累：挨打记入 Grit，进化后化为怒火
	me.max_hp = 100000
	me.hp = 100000
	for i in 3:
		sim.apply_hit(en, me, "scratch")
		_steps(sim, 1.6)
	sim.drain_events()
	_check(me.counter("grit") == 3, "every hit taken is remembered as Grit (%d)" % me.counter("grit"))
	sim.evolve_unit(me)
	evs = sim.drain_events()
	_check(me.form_id == "gyarados" and me.identity_key == "wrathful_tide", "evolves into Gyarados")
	_check(_find(evs, "identity_proc", {"rule_id": "wrath_awaken", "decision": "wrath_awaken"}).size() == 1 and me.has_status("attack_up_1") and en.has_status("attack_down_1") and me.counter("grit") == 0, "Grit becomes wrath: Gyarados roars out with raised Attack")
	# 反制：没怎么挨打的鲤鱼王进化后没有怒觉醒
	var s2 = _duel("magikarp", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var m2 = s2.get_active_unit("player")
	s2.evolve_unit(m2)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "wrath_awaken"}).is_empty() and not m2.has_status("attack_up_1"), "a fresh Magikarp evolves without the wrath")


func _t_gyarados() -> void:
	var sim = _duel("magikarp", 2, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "gyarados" and me.stance == "charger" and me.move_style == "melee" and me.identity_key == "wrathful_tide", "gyarados identity fields (start_stage 2)")
	sim.identity.on_enter(sim, me)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "intimidate"}).size() == 1 and en.has_status("attack_down_1"), "Intimidate on entry")
	var tail := _move(sim, me, "canon_aqua_tail")
	var breath := _move(sim, me, "canon_dragon_breath")
	_check(tail != "" and breath != "", "Aqua Tail + Dragon Breath loadout")
	sim.apply_hit(me, en, tail)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "tail_lash"}).is_empty(), "no breath, no lash")
	_steps(sim, 0.6)
	sim.apply_hit(me, en, breath)
	sim.drain_events()
	_check(me.counter("lash") == 1, "Dragon Breath marks the target for the lash")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, tail)
	var evs: Array = sim.drain_events()
	var lash := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:magikarp:tail_lash"})
	_check(_find(evs, "identity_proc", {"rule_id": "tail_lash", "decision": "tail_lash"}).size() == 1 and lash > 0 and me.counter("lash") == 0, "Aqua Tail lashes after the breath (+%d)" % lash)
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1, "the lash knocks the target away")
	# 反制：龙息之后拉开 3 秒，甩尾失效
	sim.apply_hit(me, en, breath)
	sim.drain_events()
	_steps(sim, 3.2)
	_check(me.counter("lash") == 0, "the breath mark fades after 3 s")
	# 狂暴：半血以下挨打 → 加速与攻击提升，12 秒一次
	me.hp = int(me.max_hp * 0.45)
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "berserk", "decision": "berserk"}).size() == 1 and me.has_status("haste") and me.has_status("attack_up_1"), "berserk below half HP")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "berserk"}).is_empty(), "berserk has a long cooldown")


# ---------------------------------------------------------------- 拉普拉斯

func _t_lapras() -> void:
	var sim = _duel("lapras", 1, "charmander", Vector2(240, 380), Vector2(240, 320))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "lapras" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "ferry_shell", "lapras identity fields")
	sim.apply_hit(en, me, "scratch")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "shell_armor"}).is_empty(), "healthy Lapras keeps its shell in reserve")
	me.hp = int(me.max_hp * 0.5)
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "shell_armor", "decision": "shell_armor"}).size() == 1 and me.shield_time_left > 0.0, "below 55%% HP the shell hardens (shield)")
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "ice_sheet"})
	_check(zs.size() == 1 and bool(zs[0]["follow"]), "an ice sheet freezes around Lapras")
	_steps(sim, 0.6)
	_check(en.has_status("slow"), "enemies on the ice are slowed")
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "shell_armor"}).is_empty(), "the shell has a long cooldown")
	var beam := _move(sim, me, "curated_lapras_ice_beam")
	_check(sim.config.attack_pattern(me.form_id, beam).get("kind", "") == "beam", "Ice Beam is in the actual Lapras loadout")
	sim.drain_events()
	sim.apply_hit(me, en, beam)
	evs = sim.drain_events()
	_check(_sum_damage(evs, {"target_id": en.id, "move_id": "identity:lapras:ice_lance"}) > 0, "Ice Beam lances a slowed target")
	_check(_find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and _find(evs, "identity_proc", {"rule_id": "wave_push"}).size() == 1, "Ice Beam pushes back a diver in close")
	# 反制：离开冰面，减速消失后没有冰枪；远处的敌人不会被推
	en.position = Vector2(240, 80)
	_steps(sim, 1.6)
	_check(not en.has_status("slow"), "walking off the ice clears the slow")
	_clear_icd(me)
	sim.drain_events()
	sim.apply_hit(me, en, beam)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "ice_lance"}).is_empty() and _find(evs, "identity_proc", {"rule_id": "wave_push"}).is_empty(), "off the ice and at range: no lance, no push")


func _t_lapras_guard() -> void:
	var sim = _sim(_cfg(), 7, _duo("lapras", 1, "pikachu", "charmander", "bulbasaur"))
	_freeze(sim); _mute(sim, sim.get_active_unit("a1"))
	var lp = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	lp.position = Vector2(200, 420)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(280, 340)
	sim.get_active_unit("b2").position = Vector2(440, 40)
	var evs: Array = []
	_steps(sim, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "ferry_guard"}).is_empty(), "healthy ally: no escort")
	ally.hp = int(ally.max_hp * 0.4)
	evs = []
	_steps(sim, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "ferry_guard", "decision": "ferry_guard"}).size() == 1 and ally.shield_time_left > 0.0, "ally in trouble: Lapras shields it")
	_check(float((lp.identity_state.get("redirect", {}) as Dictionary).get("fraction", 0.0)) > 0.2, "and takes part of the ally's damage on its own shell")
	var hp0: int = lp.hp
	sim.apply_hit(foe, ally, "scratch")
	sim.drain_events()
	_check(lp.hp < hp0, "redirected damage lands on Lapras")


# ---------------------------------------------------------------- 百变怪

func _t_ditto() -> void:
	var sim = _duel("ditto", 1, "charmander", Vector2(240, 380), Vector2(240, 320))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "ditto" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "imposter_copy", "ditto identity fields")
	sim.identity.on_windup(sim, en, "t_weak")
	_check(sim.drain_events().is_empty() and me.counter("copy") == 0, "weak wind-ups give nothing to copy")
	sim.identity.on_windup(sim, en, "t_big")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "mimic_read", "decision": "mimic_read"}).size() == 1 and me.counter("copy") == 1, "a big wind-up nearby is studied (+1 Copy)")
	var strike := _move(sim, me, "curated_copy_strike")
	var plain: int = int(sim.compute_damage(me, en, strike)["amount"])
	sim.apply_hit(me, en, strike)
	evs = sim.drain_events()
	var one := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:ditto:mimic_strike"})
	_check(_find(evs, "identity_proc", {"rule_id": "mimic_strike", "decision": "mimic_strike"}).size() == 1 and one > 0 and me.counter("copy") == 0, "Copy Strike releases the copy (+%d)" % one)
	# 变身：一次装满两层并提高攻击
	var tf := _move(sim, me, "curated_transform")
	sim.identity.on_cast(sim, me, tf)
	sim.apply_status(me, "attack_up_2", 5.0, me.id, tf)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "transform_copy", "decision": "transform_copy"}).size() == 1 and me.counter("copy") == 2, "Transform loads two copies")
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, strike)
	evs = sim.drain_events()
	var two := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:ditto:mimic_strike"})
	_check(two > one, "two copies (and the Transform Attack boost) hit harder (%d > %d)" % [two, one])
	_check(plain > 0, "Copy Strike itself still lands")
	# 变身期间镜面身体反弹伤害
	me.max_hp = 100000
	me.hp = 100000
	var foe_hp: int = en.hp
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "mirror_body", "decision": "mirror_body"}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:ditto:mirror_body"}) > 0 and en.hp < foe_hp, "transformed body mirrors damage back")
	# 反制：远处出手 / 不在变身期间换血
	var s2 = _duel("ditto", 1, "charmander", Vector2(240, 560), Vector2(240, 120))
	var d2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, e2, "t_big")
	_check(s2.drain_events().is_empty() and d2.counter("copy") == 0, "wind-ups beyond its reading range are not copied")
	d2.max_hp = 100000
	d2.hp = 100000
	s2.apply_hit(e2, d2, "scratch")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "mirror_body"}).is_empty(), "untransformed Ditto does not mirror")
	_steps(s2, 0.1)
	s2.identity.counter_change(s2, d2, "copy", 3, true)
	_steps(s2, 6.3)
	_check(d2.counter("copy") == 2, "unused copies fade one at a time (%d)" % d2.counter("copy"))


# ---------------------------------------------------------------- 伊布 → 水伊布

func _t_eevee() -> void:
	var sim = _duel("eevee", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "eevee" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "adaptive_feint", "eevee identity fields")
	var qa := _move(sim, me, "canon_quick_attack")
	var bite := _move(sim, me, "canon_bite")
	sim.apply_hit(me, en, bite)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "flinch_bite"}).is_empty() and not en.has_status("stun"), "a bare Bite does not flinch")
	var x0: float = me.position.x
	me.speed = 90.0
	sim.apply_hit(me, en, qa)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "quick_feint", "decision": "quick_feint"}).size() == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and me.counter("adapt") == 1, "Quick Attack hits and side-steps")
	_steps(sim, 0.3)
	_check(absf(me.position.x - x0) > 25.0, "side-stepped (%.0f → %.0f)" % [x0, me.position.x])
	sim.drain_events()
	sim.apply_hit(me, en, bite)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "flinch_bite", "decision": "flinch_bite"}).size() == 1 and en.has_status("stun") and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:eevee:flinch_bite"}) > 0, "feint then Bite: the target flinches")
	# 反制：拖过 3 秒连段就断
	var s2 = _duel("eevee", 1, "charmander", Vector2(240, 380), Vector2(240, 330))
	var v2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(v2, e2, qa)
	_steps(s2, 3.2)
	s2.drain_events()
	s2.apply_hit(v2, e2, bite)
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "flinch_bite"}).is_empty(), "too slow: the combo is lost")


func _t_vaporeon() -> void:
	var sim = _duel("eevee", 2, "charmander", Vector2(240, 420), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "vaporeon" and me.stance == "skirmisher" and me.move_style == "ranged" and me.identity_key == "liquid_body", "vaporeon identity fields (evolution changes the playstyle)")
	var pulse := _move(sim, me, "canon_water_pulse")
	var evs: Array = []
	for i in 3:
		sim.apply_hit(me, en, pulse)
		var e: Array = sim.drain_events()
		evs.append_array(e)
		if i == 0:
			_check(me.counter("soak") == 1 and not en.has_status("slow"), "Water Pulse soaks (no slow yet)")
		if i < 2:
			_check(_find(e, "identity_proc", {"rule_id": "tidal_burst"}).is_empty(), "no burst before three soaks")
			_steps(sim, 0.6)
	_check(_find(evs, "identity_proc", {"rule_id": "tidal_burst", "decision": "tidal_burst"}).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:eevee:tidal_burst"}) > 0 and me.counter("soak") == 0 and en.has_status("slow"), "the third soak bursts and slows")
	# 溶化：半血以下受击 → 短暂不可选中 + 回血
	me.hp = int(me.max_hp * 0.4)
	var hp0: int = me.hp
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "acid_armor", "decision": "acid_armor"}).size() == 1 and me.temp_stance() == "dissolve" and not me.is_targetable(), "melts into water (untargetable)")
	_check(me.hp > hp0 - int(sim.compute_damage(en, me, "scratch")["amount"]), "and heals while melted")
	_steps(sim, 1.2)
	_check(me.temp_stance() == "" and me.is_targetable(), "the melt ends after 1 s")
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "acid_armor"}).is_empty(), "the melt has a long cooldown — burst it after")
	# 反制：躲开波动，浸湿 5 秒后消散
	var s2 = _duel("eevee", 2, "charmander", Vector2(240, 420), Vector2(240, 260))
	var v2 = s2.get_active_unit("player")
	s2.apply_hit(v2, s2.get_active_unit("opponent"), pulse)
	s2.apply_hit(v2, s2.get_active_unit("opponent"), pulse)
	_steps(s2, 5.3)
	_check(v2.counter("soak") == 0, "dodging the pulses lets the soak dry up")


# ---------------------------------------------------------------- 雷伊布

func _t_jolteon() -> void:
	var sim = _duel("jolteon", 1, "squirtle", Vector2(240, 380), Vector2(240, 330))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "jolteon" and me.role == "speedster" and me.stance == "flanker" and me.move_style == "melee" and me.identity_key == "pin_volt", "jolteon identity fields")
	var qa := _move(sim, me, "canon_quick_attack")
	var tb := _move(sim, me, "canon_thunderbolt")
	var y0: float = me.position.y
	me.speed = 120.0
	sim.apply_hit(me, en, qa)
	me.speed = 0.0
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "needle_dash", "decision": "needle_dash"}).size() == 1 and me.counter("static") == 1, "Quick Attack charges static")
	_steps(sim, 0.35)
	_check(me.position.y > y0 + 40.0, "and springs back out (%.0f → %.0f)" % [y0, me.position.y])
	sim.drain_events()
	sim.apply_hit(me, en, tb)
	_check(_find(sim.drain_events(), "identity_proc", {"rule_id": "discharge"}).is_empty(), "one static is not enough to discharge")
	_steps(sim, 0.6)
	sim.apply_hit(me, en, qa)
	_steps(sim, 0.6)
	sim.drain_events()
	_check(me.counter("static") == 2, "two static stacks")
	sim.apply_hit(me, en, tb)
	evs = sim.drain_events()
	var zap := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:jolteon:discharge"})
	_check(_find(evs, "identity_proc", {"rule_id": "discharge", "decision": "discharge"}).size() == 1 and zap > 0 and me.counter("static") == 0 and en.has_status("paralysis"), "Thunderbolt discharges the static and paralyzes (+%d)" % zap)
	# 反制：不让它近身命中，静电 5 秒后散掉
	var s2 = _duel("jolteon", 1, "squirtle", Vector2(240, 380), Vector2(240, 330))
	var j2 = s2.get_active_unit("player")
	s2.identity.counter_change(s2, j2, "static", 2, true)
	_steps(s2, 5.3)
	_check(j2.counter("static") == 0, "static fades without Quick Attack hits")


# ---------------------------------------------------------------- 火伊布

func _t_flareon() -> void:
	var sim = _duel("flareon", 1, "bulbasaur", Vector2(240, 420), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "flareon" and me.role == "attacker" and me.stance == "skirmisher" and me.move_style == "ranged" and me.identity_key == "flame_sac", "flareon identity fields")
	var ember := _move(sim, me, "canon_ember")
	var fang := _move(sim, me, "canon_fire_fang")
	var evs: Array = []
	for i in 3:
		sim.apply_hit(me, en, ember)
		evs.append_array(sim.drain_events())
		_steps(sim, 0.6)
	_check(me.counter("heat") == 3 and _find(evs, "identity_proc", {"rule_id": "flash_fire"}).is_empty(), "three Embers fill the flame sac")
	sim.drain_events()
	sim.apply_hit(me, en, fang)
	evs = sim.drain_events()
	var burst := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:flareon:flash_fire"})
	_check(_find(evs, "identity_proc", {"rule_id": "flash_fire", "decision": "flash_fire"}).size() == 1 and burst >= 10 and en.has_status("burn") and me.counter("heat") == 0, "the full sac erupts on the next hit and burns (+%d)" % burst)
	# 热浪：被贴身攻击时脚下散出热浪
	sim.drain_events()
	en.position = Vector2(240, 420 - me.radius - en.radius - 10.0)
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "heat_vent", "decision": "heat_vent"}).size() == 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "heat_haze"}).size() == 1, "a diver triggers the heat haze")
	var tick: Array = []
	_steps(sim, 1.0, tick)
	_check(_sum_damage(tick, {"target_id": en.id, "move_id": "identity:flareon:heat_vent"}) > 0, "standing in the haze burns")
	en.position = Vector2(240, 80)
	tick = []
	_steps(sim, 1.0, tick)
	_check(_find(tick, "damage", {"target_id": en.id, "move_id": "identity:flareon:heat_vent"}).is_empty(), "stepping out of the haze avoids it")
	# 反制：远程攻击不触发热浪；躲开火花让火囊冷却
	var s2 = _duel("flareon", 1, "bulbasaur", Vector2(240, 420), Vector2(240, 200))
	var f2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(e2, f2, "scratch")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "heat_vent"}).is_empty(), "ranged hits do not vent heat")
	s2.identity.counter_change(s2, f2, "heat", 2, true)
	_steps(s2, 5.3)
	_check(f2.counter("heat") == 0, "the sac cools if Embers stop landing")


# ---------------------------------------------------------------- 多边菌

func _t_porygon() -> void:
	var sim = _duel("porygon", 1, "charmander", Vector2(240, 460), Vector2(240, 240))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "porygon" and me.role == "attacker" and me.stance == "artillery" and me.move_style == "ranged" and me.identity_key == "cyber_code", "porygon identity fields")
	var beam := _move(sim, me, "canon_psybeam")
	var evs: Array = []
	for i in 3:
		sim.apply_hit(me, en, beam)
		var e: Array = sim.drain_events()
		evs.append_array(e)
		if i < 2:
			_check(_find(e, "identity_proc", {"rule_id": "download"}).is_empty() and not en.has_status("exposed"), "compiling (%d)" % (i + 1))
			_steps(sim, 0.6)
	var dl := _sum_damage(evs, {"target_id": en.id, "move_id": "identity:porygon:download"})
	_check(_find(evs, "identity_proc", {"rule_id": "download", "decision": "download"}).size() == 1 and dl > 0 and en.has_status("exposed") and me.counter("code") == 0, "the third Psybeam downloads the target's weakness (+%d, exposed)" % dl)
	# 网络瞬移：被贴身打中时瞬移离开
	en.position = Vector2(240, 460 - me.radius - en.radius - 10.0)
	me.speed = 60.0
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	me.speed = 0.0
	evs = sim.drain_events()
	var bl := _find(evs, "blink", {"unit_id": me.id})
	_check(_find(evs, "identity_proc", {"rule_id": "cyber_warp", "decision": "cyber_warp"}).size() == 1 and bl.size() == 1, "a diver makes it warp away")
	_check(me.position.distance_to(en.position) > 120.0, "the warp opens distance (%.0f)" % me.position.distance_to(en.position))
	# 反制：远程攻击不触发瞬移；躲开光线打断编译
	var s2 = _duel("porygon", 1, "charmander", Vector2(240, 460), Vector2(240, 240))
	var p2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(e2, p2, "scratch")
	_check(_find(s2.drain_events(), "identity_proc", {"rule_id": "cyber_warp"}).is_empty(), "ranged hits do not trigger the warp")
	s2.apply_hit(p2, e2, beam)
	s2.apply_hit(p2, e2, beam)
	_steps(s2, 6.3)
	_check(p2.counter("code") == 0, "missed beams let the compile time out")


# ---------------------------------------------------------------- 种子 1v1 对战

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := [["pikachu", 2], ["squirtle", 3], ["charmander", 3], ["bulbasaur", 3]]
	var need := {
		"pinsir": ["pincer_grab", "seismic_toss"],
		"tauros": ["bull_rush", "intimidate"],
		"magikarp": ["tail_lash", "berserk", "intimidate"],
		"lapras": ["shell_armor", "ice_lance", "wave_push"],
		"ditto": ["mimic_strike", "transform_copy", "mirror_body"],
		"eevee": ["tidal_burst", "acid_armor"],
		"jolteon": ["discharge", "needle_dash"],
		"flareon": ["flash_fire", "heat_vent"],
		"porygon": ["porygon2_range_download", "porygon2_corrective_shell"],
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
