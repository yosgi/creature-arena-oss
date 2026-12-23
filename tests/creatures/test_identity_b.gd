extends "res://tests/support/identity_suite.gd"
# Identities of the Nidoran to Meowth families.
# Scripted duels show that each rule triggers, that its counterplay prevents it and that evolution
# changes play. Seeded matches show the role's decisions; sounds, effects and texts are checked too.

const ContentIndex := preload("res://scripts/progress/content_index.gd")

const FAMILIES := ["nidoran-f", "nidoran-m", "clefairy", "vulpix", "jigglypuff", "zubat", "oddish", "paras", "venonat", "diglett", "meowth"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const TEST_PATH := "tests/creatures/test_identity_b.gd"
# Role -> decision events of which at least one must appear in seeded battles
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"], "speedster": ["flank_commit"], "all_rounder": ["trade_commit"],
	"defender": ["hold_line"], "supporter": ["self_sustain"],
}


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("nidoran_f_poison_point", _t_nidoran_f)
	_run("nidorina_barb_intercept_and_escort", _t_nidorina)
	_run("nidoqueen_rampart", _t_nidoqueen)
	_run("nidoran_m_horn_press", _t_nidoran_m)
	_run("nidorino_venom_drive", _t_nidorino)
	_run("nidoking_heavy_windup_and_rampage", _t_nidoking)
	_run("clefairy_moon_circle", _t_clefairy)
	_run("clefable_sanctuary", _t_clefable)
	_run("vulpix_ember_patch", _t_vulpix)
	_run("ninetales_flame_lattice", _t_ninetales)
	_run("jigglypuff_echo_and_lullaby", _t_jigglypuff)
	_run("wigglytuff_lullaby_cover", _t_wigglytuff)
	_run("zubat_drain_swoop", _t_zubat)
	_run("golbat_leech_orbit", _t_golbat)
	_run("oddish_powder_sprout", _t_oddish)
	_run("gloom_stench_cloud", _t_gloom)
	_run("vileplume_pollen_garden", _t_vileplume)
	_run("paras_spore_guard", _t_paras)
	_run("parasect_mushroom_ward", _t_parasect)
	_run("venonat_compound_eye", _t_venonat)
	_run("venomoth_scale_dust", _t_venomoth)
	_run("diglett_burrow_ambush", _t_diglett)
	_run("dugtrio_triple_upheaval", _t_dugtrio)
	_run("meowth_fury_combo", _t_meowth)
	_run("persian_feint_combo", _t_persian)
	_run("seeded_battles_show_identity", _t_seeded)
	_finish("test_identity_b")


func _cfg(mutate: Callable = Callable()):
	return super(func(d: Dictionary) -> void:
		d["moves"]["t_big"] = {"kind": "melee", "type": "normal", "power": 20, "range": 999, "windup": 0.6, "cooldown": 1.0}
		d["moves"]["t_weak"] = {"kind": "melee", "type": "normal", "power": 5, "range": 999, "windup": 0.6, "cooldown": 1.0}
		if mutate.is_valid():
			mutate.call(d))


func _proc(evs: Array, rule_id: String, unit_id: String = "") -> Array:
	var f := {"rule_id": rule_id}
	if unit_id != "":
		f["unit_id"] = unit_id
	return _find(evs, "identity_proc", f)


# Reads a field of an identity rule, or -1 when it is missing.
func _rule_value(fam: String, rule_id: String, key: String) -> float:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/identity/%s.json" % fam))
	if not d is Dictionary:
		return -1.0
	for ik in (d as Dictionary).get("identities", {}):
		for r in d["identities"][ik].get("rules", []):
			if String(r.get("id", "")) == rule_id:
				return float(r.get(key, -1.0))
	return -1.0


# Reads a form's move_tuning value, or -1. Balance work changes these, so the tests do not hard-code
# them.
func _tuning(fam: String, form: String, move: String, key: String) -> float:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/identity/%s.json" % fam))
	if not d is Dictionary:
		return -1.0
	var t: Variant = (d as Dictionary).get("forms", {}).get(form, {}).get("move_tuning", {}).get(move, {})
	return float((t as Dictionary).get(key, -1.0)) if t is Dictionary else -1.0


func _mid(sim, u, base: String) -> String:
	for m in u.move_ids:
		if String(m) == base or sim.config.base_move_id(String(m)) == base:
			return String(m)
	return ""


# Frozen 1v1 with fam at the bottom and a durable foe above it.
func _duel(fam: String, stage: int, foe: String = "charmander", gap: float = 50.0, seed_v: int = 11):
	var sim = _sim(_cfg(), seed_v, _match([fam], [foe], stage, 1))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_freeze(sim)
	me.position = Vector2(240, 400)
	en.position = Vector2(240, 400 - gap)
	me.facing = Vector2.UP
	en.facing = Vector2.DOWN
	en.max_hp = 100000
	en.hp = 100000
	sim.identity.reset_positions(sim)
	return sim


# 2v2: a1 is fam at the given stage, a2 its ally, b1 and b2 the foes.
func _duo(fam: String, stage: int, mate: String = "squirtle", foes: Array = ["charmander", "bulbasaur"], seed_v: int = 13):
	var m := {"mode": "2v2", "seats": [
		{"side": "a1", "roster": [fam], "start_stage": stage}, {"side": "a2", "roster": [mate]},
		{"side": "b1", "roster": [foes[0]]}, {"side": "b2", "roster": [foes[1]]}]}
	var sim = _sim(_cfg(), seed_v, m)
	_freeze(sim)
	for side in ["b1", "b2"]:
		var b = sim.get_active_unit(side)
		b.max_hp = 100000
		b.hp = 100000
	return sim


func _edge(a, b) -> float:
	return a.position.distance_to(b.position) - a.radius - b.radius


func _clear_icd(u) -> void:
	u.identity_state["icd"] = {}


func _fresh_status(sim, u, sid: String, dur: float, src_id: String, move_id: String = "") -> bool:
	u.status_immune.clear()
	return sim.apply_status(u, sid, dur, src_id, move_id)


# Puts u into a windup as unit_ai._start_attack does; sim.step then resolves it.
func _begin_attack(sim, u, target, move_id: String) -> void:
	u.current_move_id = move_id
	u.action_time_left = float(sim.config.move(move_id).get("windup", 0.0))
	u.target_id = target.id
	sim.set_unit_state(u, "attacking", target.id)


# --- Data, assets and text

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	var index = ContentIndex.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
	var canon_moves: Dictionary = canon["moves"]
	var tb: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_b.json"))
	var en_t: Dictionary = tb["en"]
	var zh_t: Dictionary = tb["zh_CN"]
	_check(en_t.keys().size() == zh_t.keys().size(), "identity_b en / zh_CN key counts match")
	for k in en_t:
		_check(zh_t.has(k), "zh_CN has %s" % k)
	var sources := FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES_b.md")
	var sounds := {}
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		_check(String(fam.get("batch", "")) == "b", "%s batch b" % fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			if int(index.form(form_id).get("dex", 0)) > 151:
				continue # Cross-generation forms use their own content and audit suite.
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		var keys_seen := {}
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == TEST_PATH and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			_check(not keys_seen.has(key), "%s has its own identity (evolution changes the rules)" % form_id)
			keys_seen[key] = true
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
			sounds[String(snd.get("path", ""))] = fam_id
			# The merged unit has a fixed role, and a stance and identity per form
			var u := BattleUnit.new()
			u.setup("v", "player", 0, fam_id, cfg.creature(fam_id))
			u.apply_stage(cfg.creature(fam_id), int(e["stage"]))
			_check(u.form_id == form_id and u.role == String(fam["role"]) and u.stance == String(e["stance"]) and u.identity_key == key, "%s merged (role %s, stance %s)" % [form_id, u.role, u.stance])
		var path := "res://assets/audio/identity/%s.ogg" % fam_id
		_check(FileAccess.file_exists(path), "%s identity audio present" % fam_id)
		_check(sources.contains("identity/%s.ogg" % fam_id), "%s audio source recorded in SOURCES_b.md" % fam_id)
	_check(sounds.size() == FAMILIES.size(), "one distinct identity sound per line (%d)" % sounds.size())
	_check(Loc.AREAS.has("identity_b"), "Loc area identity_b")


# --- Nidoran♀ line (Defender)

func _t_nidoran_f() -> void:
	var sim = _duel("nidoran-f", 1, "charmander", 50.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "nidoran-f" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "poison_point_guard", "nidoran-f identity fields")
	_check(_edge(me, en) <= 50.0, "attacker at contact range (%.0f)" % _edge(me, en))
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	var p := _proc(evs, "poison_point", me.id)
	_check(p.size() == 1 and String(p[0].get("decision", "")) == "poison_point" and String(p[0]["target_id"]) == en.id and String(p[0]["sfx"]) == "identity_nidoran_f", "poison_point proc on the attacker")
	_check(en.has_status("poisoned") and _find(evs, "status_applied", {"unit_id": en.id, "status": "poisoned", "move_id": "identity:nidoran-f:poison_point"}).size() == 1, "contact attacker is poisoned")
	# Self-protection: at low HP a sting on a poisoned target pushes it away and heals a little
	var sting := _mid(sim, me, "canon_poison_sting")
	_check(sting == "canon_poison_sting@nidoran-f" and float(sim.config.move(sting)["duration"]) == 4.0, "tuned Poison Sting (4 s poison)")
	me.hp = int(me.max_hp * 0.5)
	var hp0: int = me.hp
	var pos0: Vector2 = en.position
	sim.apply_hit(me, en, sting)
	evs = sim.drain_events()
	_check(_proc(evs, "barb_shove", me.id).size() == 1 and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and me.hp > hp0, "barb_shove pushes the poisoned target away and heals")
	_steps(sim, 0.3)
	_check(en.position.distance_to(pos0) > 40.0, "attacker pushed back (%.0f px)" % en.position.distance_to(pos0))
	# Counterplay: ranged attackers are not poisoned, and at high HP nothing is pushed
	var s2 = _duel("nidoran-f", 1, "charmander", 200.0)
	var me2 = s2.get_active_unit("player")
	var en2 = s2.get_active_unit("opponent")
	s2.apply_hit(en2, me2, "ember")
	var e2: Array = s2.drain_events()
	_check(_proc(e2, "poison_point").is_empty() and not en2.has_status("poisoned"), "ranged attackers are not poisoned")
	en2.position = Vector2(240, 350)
	_fresh_status(s2, en2, "poisoned", 3.0, me2.id)
	s2.drain_events()
	s2.apply_hit(me2, en2, sting)
	_check(_proc(s2.drain_events(), "barb_shove").is_empty(), "no shove above 60% HP")
	# The first stage cannot intercept a windup
	sim.identity.on_windup(sim, en, "t_big")
	_check(_proc(sim.drain_events(), "barb_intercept").is_empty(), "nidoran-f does not intercept wind-ups yet")


func _t_nidorina() -> void:
	var sim = _duo("nidoran-f", 2)
	var me = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	_check(me.form_id == "nidorina" and me.stance == "guardian" and me.identity_key == "barb_escort" and me.role == "defender", "nidorina identity fields")
	me.position = Vector2(200, 400)
	ally.position = Vector2(280, 420)
	foe.position = Vector2(200, 340)
	far.position = Vector2(440, 60)
	sim.identity.reset_positions(sim)
	var p0: Vector2 = foe.position
	sim.identity.on_windup(sim, foe, "t_big")
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "barb_intercept", me.id).size() == 1 and _find(evs, "knockback", {"unit_id": foe.id}).size() == 1 and foe.has_status("poisoned"), "barb_intercept: poison + knockback on a nearby wind-up")
	_steps(sim, 0.35)
	_check(foe.position.distance_to(p0) > 60.0, "intruder pushed out (%.0f px)" % foe.position.distance_to(p0))
	# Counterplay: use the cooldown; distant or weak moves do not trigger it
	foe.position = p0
	sim.identity.on_windup(sim, foe, "t_big")
	_check(_proc(sim.drain_events(), "barb_intercept").is_empty(), "barb_intercept on cooldown")
	_clear_icd(me)
	sim.identity.on_windup(sim, far, "t_big")
	sim.identity.on_windup(sim, foe, "t_weak")
	_check(_proc(sim.drain_events(), "barb_intercept").is_empty(), "far wind-ups and weak moves are ignored")
	# Guard: a low ally gets a shield and nearby enemies are poisoned, but not one drawn away
	_clear_icd(me)
	sim.remove_status(foe, "poisoned", "expired")
	ally.max_hp = 1000
	ally.hp = 400
	evs = []
	_steps(sim, 0.6, evs)
	_check(_proc(evs, "escort_barbs", me.id).size() == 1 and _find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1, "escort_barbs shields the low ally")
	_check(foe.has_status("poisoned") and not far.has_status("poisoned"), "nearby threat poisoned, lured-away enemy untouched")


func _t_nidoqueen() -> void:
	var sim = _duel("nidoran-f", 3, "charmander", 60.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "nidoqueen" and me.identity_key == "queen_rampart" and me.signature_move_id == "canon_earth_power", "nidoqueen identity fields")
	var p0: Vector2 = en.position
	sim.identity.on_windup(sim, en, "t_big")
	var evs: Array = sim.drain_events()
	var kb := _find(evs, "knockback", {"unit_id": en.id})
	_check(_proc(evs, "rampart_slam", me.id).size() == 1 and kb.size() == 1 and float(kb[0]["distance"]) >= 70.0, "rampart_slam knocks the intruder back (%s)" % [kb])
	_check(_find(evs, "damage", {"target_id": en.id, "move_id": "identity:nidoran-f:rampart_slam"}).size() == 1, "rampart_slam deals damage")
	_steps(sim, 0.4)
	_check(en.position.distance_to(p0) > 60.0, "front line held (%.0f px)" % en.position.distance_to(p0))
	# Counterplay: a windup beyond 70 px, or during the cooldown, is not pushed
	var s2 = _duel("nidoran-f", 3, "charmander", 140.0)
	var en2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, en2, "t_big")
	_check(_proc(s2.drain_events(), "rampart_slam").is_empty(), "wind-ups outside 70 px are not punished")
	en.position = p0
	sim.identity.on_windup(sim, en, "t_big")
	_check(_proc(sim.drain_events(), "rampart_slam").is_empty(), "rampart_slam on cooldown")
	# Guard: redirects a low ally's damage and pushes the closest threat
	var s3 = _duo("nidoran-f", 3)
	var q = s3.get_active_unit("a1")
	var mate = s3.get_active_unit("a2")
	var foe = s3.get_active_unit("b1")
	q.position = Vector2(220, 400)
	mate.position = Vector2(280, 420)
	foe.position = Vector2(250, 340)
	mate.max_hp = 1000
	mate.hp = 450
	var e3: Array = []
	_steps(s3, 0.6, e3)
	_check(_proc(e3, "queen_wall", q.id).size() == 1 and float(q.identity_state["redirect"].get("fraction", 0.0)) > 0.0 and _find(e3, "knockback", {"unit_id": foe.id}).size() == 1, "queen_wall: redirect + shove the threat")
	s3.apply_hit(foe, mate, "scratch")
	_check(_find(s3.drain_events(), "damage", {"target_id": q.id, "redirected_from": mate.id}).size() == 1, "nidoqueen takes part of the ally's damage")


# --- Nidoran♂ line (All-Rounder)

func _t_nidoran_m() -> void:
	var sim = _duel("nidoran-m", 1, "charmander", 40.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 70.0
	_check(me.form_id == "nidoran-m" and me.role == "all_rounder" and me.stance == "bruiser" and me.identity_key == "horn_press", "nidoran-m identity fields")
	var horn := _mid(sim, me, "canon_horn_attack")
	_check(horn == "canon_horn_attack@nidoran-m", "tuned Horn Attack")
	sim.apply_hit(me, en, horn)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "horn_press", me.id).size() == 1 and me.counter("press") == 1 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "first hit: press stack + step forward")
	_steps(sim, 0.9)
	sim.apply_hit(me, en, horn)
	sim.drain_events()
	_check(me.counter("press") == 2, "second hit: 2 press stacks")
	_steps(sim, 0.9)
	sim.drain_events()
	sim.apply_hit(me, en, horn)
	evs = sim.drain_events()
	_check(_proc(evs, "horn_drive", me.id).size() == 1 and me.counter("press") == 0, "third hit: horn_drive consumes the stacks")
	_check(_find(evs, "damage", {"target_id": en.id, "move_id": "identity:nidoran-m:horn_drive"}).size() == 1 and en.has_status("slow") and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).is_empty(), "horn_drive deals bonus damage and holds target close")
	# Counterplay: break contact so the pressure stacks fade
	_steps(sim, 0.9)
	sim.drain_events()
	sim.apply_hit(me, en, horn)
	sim.drain_events()
	_check(me.counter("press") == 1, "press restarts")
	_steps(sim, 4.3)
	_check(me.counter("press") == 0, "press decays when the fight is broken off")


func _t_nidorino() -> void:
	var sim = _duel("nidoran-m", 2, "charmander", 40.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "nidorino" and me.stance == "charger" and me.identity_key == "venom_press", "nidorino identity fields (charger stance)")
	var jab := _mid(sim, me, "canon_poison_jab")
	_check(jab != "", "Poison Jab in the kit")
	sim.identity.counter_change(sim, me, "press", 3, true)
	en.status_immune.clear()
	sim.apply_hit(me, en, jab)
	var evs: Array = sim.drain_events()
	# Poison Jab poisons before the rule runs, so full stacks trigger the venom drive at once
	_check(_proc(evs, "venom_drive", me.id).size() == 1 and en.has_status("slow") and en.has_status("stun"), "venom_drive on a poisoned target: slow + brief stun")
	var d := _find(evs, "damage", {"target_id": en.id, "move_id": "identity:nidoran-m:venom_drive"})
	_check(d.size() == 1, "venom_drive pays out per press stack")
	# Counterplay: without poison the target only collects stacks
	var s2 = _duel("nidoran-m", 2, "charmander", 40.0)
	var me2 = s2.get_active_unit("player")
	var en2 = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, me2, "press", 2, true)
	s2.identity.fire(s2, me2, "hit", {"target": en2, "move_id": jab, "amount": 10})
	var e2: Array = s2.drain_events()
	_check(not en2.has_status("poisoned") and _proc(e2, "horn_press").size() == 1 and _proc(e2, "venom_drive").is_empty() and me2.counter("press") == 3, "no venom drive without poison (press only)")


func _t_nidoking() -> void:
	var sim = _duel("nidoran-m", 3, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "nidoking" and me.identity_key == "king_rampage" and me.signature_move_id == "canon_earthquake", "nidoking identity fields")
	var horn := _mid(sim, me, "canon_megahorn")
	var mv: Dictionary = sim.config.move(horn)
	_check(horn == "canon_megahorn@nidoking" and float(mv["windup"]) >= 0.65 and float(mv["power"]) > 21.0, "Megahorn is a slow, heavy blow (windup %.2f)" % float(mv["windup"]))
	# Counterplay: leaving during the heavy windup makes it miss, without stacks or a burst
	_begin_attack(sim, me, en, horn)
	var evs: Array = []
	_steps(sim, 0.2, evs)
	en.position = Vector2(240, 230)
	_steps(sim, 0.7, evs)
	_check(_find(evs, "damage", {"source_id": me.id}).is_empty() and _proc(evs, "horn_press").is_empty(), "stepping out during the wind-up dodges Megahorn")
	# A hit at two stacks opens the burst window: speed and extra damage
	en.position = Vector2(240, 400 - 30.0)
	sim.identity.counter_change(sim, me, "press", 1, true)
	_clear_icd(me)
	sim.apply_hit(me, en, horn)
	evs = sim.drain_events()
	_check(_proc(evs, "rampage_window", me.id).size() == 1 and me.has_status("haste") and me.counter("press") == 0, "rampage_window: haste burst after the second press stack")
	_check(_find(evs, "damage", {"move_id": "identity:nidoran-m:rampage_window"}).size() == 1 and sim.action_interval_multiplier(me) < me.action_interval_mult * 0.8, "visible burst: bonus damage and faster actions (%.2f vs %.2f)" % [sim.action_interval_multiplier(me), me.action_interval_mult])
	# Nidoran has no burst window
	var s0 = _duel("nidoran-m", 1, "charmander", 40.0)
	var m0 = s0.get_active_unit("player")
	s0.identity.counter_change(s0, m0, "press", 3, true)
	s0.apply_hit(m0, s0.get_active_unit("opponent"), _mid(s0, m0, "canon_horn_attack"))
	s0.drain_events()
	_check(not m0.has_status("haste"), "nidoran-m has no rampage window")
	# A signature hit primes the next burst. Earthquake's telegraph deals no damage, so
	# signature_hit comes from its three damaging shocks (UltimatePatterns.pulse).
	var s3 = _duel("nidoran-m", 3, "charmander", 120.0)
	var k = s3.get_active_unit("player")
	var t = s3.get_active_unit("opponent")
	t.status_immune.clear()
	s3.start_signature(k, k.signature_move_id, t.position)
	var e3: Array = []
	var first_tick := -1
	for i in int(5.0 * float(s3.tick_rate)):
		s3.step()
		var batch: Array = s3.drain_events()
		e3.append_array(batch)
		if first_tick < 0 and not _proc(batch, "quake_follow", k.id).is_empty():
			first_tick = s3.tick
			# Check on the tick it triggers, before later shocks or decay hide it
			_check(k.counter("press") == 2 and t.has_status("slow"), "Earthquake shock slows and primes the burst (press %d)" % k.counter("press"))
			var shock := _find(batch, "ultimate_pulse", {"unit_id": k.id, "pattern": "quake"})
			_check(shock.size() == 1 and (shock[0]["hit_ids"] as Array).has(t.id) and _find(batch, "damage", {"target_id": t.id, "source_id": k.id}).size() >= 1, "quake_follow fires on the landing shock that dealt damage")
	var resolved := _find(e3, "signature_resolved", {"unit_id": k.id})
	_check(resolved.size() == 1 and (resolved[0]["hit_ids"] as Array).is_empty(), "the Earthquake telegraph itself deals no upfront damage")
	_check(first_tick > 0 and _proc(e3, "quake_follow", k.id).size() == 1, "quake_follow fires once per Earthquake (%d procs over %d shocks)" % [_proc(e3, "quake_follow", k.id).size(), _find(e3, "ultimate_pulse", {"unit_id": k.id}).size()])
	_check(_find(e3, "ultimate_pulse", {"unit_id": k.id, "pattern": "quake"}).size() == 3, "Earthquake still lands three shocks")
	# Counterplay: a shock that misses triggers nothing
	var s4 = _duel("nidoran-m", 3, "charmander", 120.0)
	var k4 = s4.get_active_unit("player")
	var t4 = s4.get_active_unit("opponent")
	s4.start_signature(k4, k4.signature_move_id, t4.position)
	t4.position = Vector2(60, 60)
	var e4: Array = []
	_steps(s4, 5.0, e4)
	_check(_proc(e4, "quake_follow", k4.id).is_empty() and k4.counter("press") == 0, "no quake_follow when every shock misses")


# --- Clefairy line (Supporter)

func _cast_heal(sim, u, move_id: String) -> Array:
	u.current_move_id = move_id
	sim.resolve_attack(u)
	u.current_move_id = ""
	return sim.drain_events()


func _t_clefairy() -> void:
	var sim = _duel("clefairy", 2, "charmander", 160.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "clefairy" and me.role == "supporter" and me.stance == "healer" and me.identity_key == "moon_circle", "clefairy identity fields")
	var ml := _mid(sim, me, "canon_moonlight")
	# The tuned Moonlight cooldown must reach the derived move
	var ml_cd := _tuning("clefairy", "clefairy", "canon_moonlight", "cooldown")
	_check(ml == "canon_moonlight@clefairy" and ml_cd > 0.0 and is_equal_approx(float(sim.config.move(ml)["cooldown"]), ml_cd), "tuned Moonlight (cooldown %.1f)" % ml_cd)
	me.hp = int(me.max_hp * 0.4)
	var evs := _cast_heal(sim, me, ml)
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "moon_circle", "affects": "ally"})
	_check(_proc(evs, "moon_circle", me.id).size() == 1 and zs.size() == 1 and float(zs[0]["radius"]) == 80.0 and not bool(zs[0]["follow"]), "Moonlight leaves a recovery circle where it was cast")
	_check(me.has_status("fortify"), "clefairy fortified while it recovers")
	var tick: Array = []
	_steps(sim, 2.2, tick)
	_check(_find(tick, "heal", {"unit_id": me.id, "move_id": "identity:clefairy:moon_circle"}).size() >= 2, "the circle keeps healing inside")
	# Counterplay: forced out of the moon ring, it stops healing
	me.position = Vector2(60, 120)
	tick = []
	_steps(sim, 1.5, tick)
	_check(_find(tick, "heal", {"unit_id": me.id, "move_id": "identity:clefairy:moon_circle"}).is_empty(), "no healing once pushed out of the circle")
	_check(not en.has_status("fortify"), "the circle only helps its own team")
	# A low ally gets healing and a shield
	var s2 = _duo("clefairy", 2)
	var c = s2.get_active_unit("a1")
	var mate = s2.get_active_unit("a2")
	c.position = Vector2(200, 420)
	mate.position = Vector2(260, 420)
	mate.max_hp = 1000
	mate.hp = 400
	var e2: Array = []
	_steps(s2, 0.6, e2)
	_check(_proc(e2, "lunar_ward", c.id).size() == 1 and _find(e2, "shield_applied", {"unit_id": mate.id}).size() == 1 and _find(e2, "heal", {"unit_id": mate.id}).size() >= 1, "lunar_ward heals and shields the low ally")


func _t_clefable() -> void:
	var sim = _duo("clefairy", 3)
	var me = sim.get_active_unit("a1")
	var mate = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	_check(me.form_id == "clefable" and me.identity_key == "moon_sanctuary" and me.partner_skill_id == "canon_life_dew", "clefable identity fields")
	me.position = Vector2(200, 440)
	mate.position = Vector2(290, 440)
	foe.position = Vector2(240, 120)
	sim.get_active_unit("b2").position = Vector2(420, 100)
	var evs := _cast_heal(sim, me, _mid(sim, me, "canon_moonlight"))
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "moon_circle"})
	_check(zs.size() == 1 and float(zs[0]["radius"]) > 80.0, "evolved: the moon circle is larger (%s)" % [zs])
	_check(me.has_status("fortify") and mate.has_status("fortify"), "evolved: allies in the circle are fortified too")
	# With an ally, a sanctuary appears periodically
	evs = []
	_steps(sim, 9.3, evs)
	_check(_proc(evs, "sanctuary_pulse", me.id).size() >= 1 and _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "sanctuary", "follow": true}).size() >= 1, "sanctuary pulses with an ally present")
	# Counterplay in 1v1: alone it has no sanctuary
	var s2 = _duel("clefairy", 3, "charmander", 200.0)
	var e2: Array = []
	_steps(s2, 9.5, e2)
	_check(_proc(e2, "sanctuary_pulse").is_empty(), "no sanctuary when alone")


# --- Vulpix line (Attacker)

func _t_vulpix() -> void:
	var sim = _duel("vulpix", 1, "bulbasaur", 170.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "vulpix" and me.role == "attacker" and me.stance == "mobile_poke" and me.move_style == "ranged" and me.identity_key == "ember_scatter", "vulpix identity fields")
	var ember := _mid(sim, me, "canon_ember")
	_check(ember == "canon_ember@vulpix", "tuned Ember")
	sim.apply_hit(me, en, ember)
	var evs: Array = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "ember_patch"})
	_check(_proc(evs, "ember_patch", me.id).size() == 1 and zs.size() == 1 and Vector2(zs[0]["position"]).distance_to(en.position) < 1.0, "ember_patch: a fire patch where Ember lands")
	evs = []
	_steps(sim, 0.2, evs)
	_check(en.has_status("burn") and _find(evs, "status_applied", {"unit_id": en.id, "status": "burn", "move_id": "identity:vulpix:ember_patch"}).size() == 1, "standing in the patch burns")
	# Counterplay: outside the fire the target is not ignited again; an already burning one gets no
	# new fire
	_clear_icd(me)
	sim.apply_hit(me, en, ember)
	_check(_find(sim.drain_events(), "zone_spawned", {"def_id": "ember_patch"}).is_empty(), "no new patch on a target that is already burning")
	en.position = Vector2(420, 80)
	sim.remove_status(en, "burn", "expired")
	evs = []
	_steps(sim, 1.5, evs)
	_check(_find(evs, "status_applied", {"unit_id": en.id, "status": "burn"}).is_empty() and not en.has_status("burn"), "leaving the patch avoids the burn")
	# Will-O-Wisp: applying burn adds a flame bloom
	var s2 = _duel("vulpix", 1, "bulbasaur", 170.0)
	var me2 = s2.get_active_unit("player")
	var en2 = s2.get_active_unit("opponent")
	_fresh_status(s2, en2, "burn", 5.0, me2.id, "canon_will_o_wisp")
	var e2: Array = s2.drain_events()
	_check(_proc(e2, "wisp_flare", me2.id).size() == 1 and _find(e2, "damage", {"target_id": en2.id, "move_id": "identity:vulpix:wisp_flare"}).size() == 1, "wisp_flare bursts when Will-O-Wisp burns")


func _t_ninetales() -> void:
	var sim = _duel("vulpix", 2, "bulbasaur", 190.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "ninetales" and me.stance == "artillery" and me.identity_key == "flame_lattice" and me.signature_move_id == "canon_overheat", "ninetales identity fields (artillery)")
	var spin := _mid(sim, me, "canon_fire_spin")
	_check(spin == "canon_fire_spin@ninetales" and float(sim.config.move(spin)["range"]) > 210.0, "tuned Fire Spin range")
	en.status_immune.clear()
	sim.apply_hit(me, en, spin)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "fire_ring", me.id).size() == 1 and _proc(evs, "lattice_seal", me.id).size() == 1, "long-range Fire Spin: fire ring + lattice seal")
	_check(_find(evs, "zone_spawned", {"def_id": "fire_ring"}).size() == 1 and _find(evs, "zone_spawned", {"def_id": "lattice"}).size() == 1 and en.has_status("slow"), "two fire zones lock the target's path")
	_check(_find(evs, "damage", {"target_id": en.id, "move_id": "identity:vulpix:lattice_seal"}).size() == 1, "lattice_seal adds damage")
	var live := 0
	for z in sim.zones:
		if String(z["owner"]) == me.id:
			live += 1
	_check(live >= 2, "several fire zones at once (%d)" % live)
	# The fire ring has a cooldown per target: a hit elsewhere within it leaves no second ring, a
	# hit after it does
	var ring_icd := _rule_value("vulpix", "fire_ring", "icd")
	_steps(sim, 2.6)
	sim.drain_events()
	en.position = Vector2(330, 230)
	sim.apply_hit(me, en, spin)
	evs = sim.drain_events()
	_check(ring_icd > 2.6 and _find(evs, "zone_spawned", {"def_id": "fire_ring"}).is_empty(), "per-target ICD (%.1fs) blocks a second fire ring" % ring_icd)
	_steps(sim, ring_icd - 2.6 + 0.2)
	sim.drain_events()
	sim.apply_hit(me, en, spin)
	evs = sim.drain_events()
	var rings := _find(evs, "zone_spawned", {"def_id": "fire_ring"})
	_check(rings.size() == 1 and Vector2(rings[0]["position"]).distance_to(en.position) < 1.0, "fire ring returns at the new spot after the ICD")
	# Counterplay: a quick approach within 100 px is not sealed off
	var s2 = _duel("vulpix", 2, "bulbasaur", 60.0)
	var me2 = s2.get_active_unit("player")
	var en2 = s2.get_active_unit("opponent")
	s2.apply_hit(me2, en2, spin)
	var e2: Array = s2.drain_events()
	_check(_proc(e2, "lattice_seal").is_empty() and _proc(e2, "fire_ring").size() == 1, "rushing in denies the lattice seal")
	# The first stage has no fire ring
	var s1 = _duel("vulpix", 1, "bulbasaur", 190.0)
	var v = s1.get_active_unit("player")
	var t = s1.get_active_unit("opponent")
	_fresh_status(s1, t, "burn", 3.0, v.id)
	s1.drain_events()
	s1.apply_hit(v, t, _mid(s1, v, "canon_ember"))
	_check(_find(s1.drain_events(), "zone_spawned", {"def_id": "lattice"}).is_empty(), "vulpix has no lattice seal")
	# An Overheat hit leaves a fire ring
	var s3 = _duel("vulpix", 2, "bulbasaur", 150.0)
	var n3 = s3.get_active_unit("player")
	var t3 = s3.get_active_unit("opponent")
	s3.start_signature(n3, n3.signature_move_id, t3.position)
	var e3: Array = []
	_steps(s3, 3.6, e3)
	_check(_proc(e3, "overheat_field", n3.id).size() == 1 and _find(e3, "zone_spawned", {"unit_id": n3.id, "def_id": "fire_ring"}).size() >= 1, "Overheat leaves a fire ring")
	# When the telegraph itself deals damage (orb), later pulses do not trigger signature_hit again
	var orb := _find(e3, "ultimate_pulse", {"unit_id": n3.id, "pattern": "orb"})
	_check(orb.size() == 1 and (orb[0]["hit_ids"] as Array).has(t3.id), "Overheat's follow-up orb pulse hits without a second signature_hit proc")


# --- Jigglypuff line (Supporter)

func _t_jigglypuff() -> void:
	var sim = _duel("jigglypuff", 2, "charmander", 100.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "jigglypuff" and me.role == "supporter" and me.stance == "close_controller" and me.identity_key == "lullaby_echo", "jigglypuff identity fields")
	var echo := _mid(sim, me, "canon_echoed_voice")
	for i in 2:
		sim.apply_hit(me, en, echo)
		sim.drain_events()
		_steps(sim, 0.6)
	_check(me.counter("echo") == 2, "two echoes stacked (%d)" % me.counter("echo"))
	sim.apply_hit(me, en, echo)
	var evs: Array = sim.drain_events()
	var d := _find(evs, "damage", {"target_id": en.id, "move_id": "identity:jigglypuff:echo_burst"})
	_check(_proc(evs, "echo_burst", me.id).size() == 1 and d.size() == 1 and me.counter("echo") == 0, "third echo bursts")
	# Sing: short range and a long windup
	var sing := _mid(sim, me, "canon_sing")
	var smv: Dictionary = sim.config.move(sing)
	_check(sing == "canon_sing@jigglypuff" and float(smv["range"]) <= 130.0 and float(smv["windup"]) >= 0.9, "Sing is close range with a long wind-up")
	me.hp = int(me.max_hp * 0.6)
	var hp0: int = me.hp
	me.speed = 60.0
	en.status_immune.clear()
	_begin_attack(sim, me, en, sing)
	evs = []
	_steps(sim, 1.0, evs)
	_check(en.has_status("sleep") and _proc(evs, "lullaby", me.id).is_empty() and _proc(evs, "lullaby_rest", me.id).size() == 1, "Sing lands up close: lullaby_rest")
	_check(en.has_status("exposed") and me.hp > hp0 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "sleep exposes the target, heals and draws jigglypuff in")
	# Counterplay: leave its range during the windup and Sing misses
	var s2 = _duel("jigglypuff", 2, "charmander", 100.0)
	var me2 = s2.get_active_unit("player")
	var en2 = s2.get_active_unit("opponent")
	_begin_attack(s2, me2, en2, sing)
	var e2: Array = []
	_steps(s2, 0.3, e2)
	en2.position = Vector2(240, 160)
	_steps(s2, 0.8, e2)
	_check(not en2.has_status("sleep") and _proc(e2, "lullaby_rest").is_empty(), "walking out of range during the wind-up dodges Sing")


func _t_wigglytuff() -> void:
	var sim = _duel("jigglypuff", 3, "charmander", 100.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "wigglytuff" and me.identity_key == "inflated_lullaby", "wigglytuff identity fields")
	var sing := _mid(sim, me, "canon_sing")
	_check(float(sim.config.move(sing)["range"]) > float(sim.config.move("canon_sing@jigglypuff")["range"]), "evolved: Sing reaches further")
	_fresh_status(sim, en, "sleep", 1.8, me.id, sing)
	var evs: Array = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "lullaby_cover"})
	_check(_proc(evs, "lullaby_cover", me.id).size() == 1 and zs.size() == 1 and float(zs[0]["radius"]) >= 100.0, "evolved: sleep spawns a wide cover zone")
	_check(_find(evs, "shield_applied", {"unit_id": me.id}).size() == 1 and en.has_status("exposed"), "cover: shield on the lowest ally + exposed target")
	# Inflate: hit at low HP it braces and pushes, but not during the cooldown
	me.hp = int(me.max_hp * 0.4)
	sim.apply_hit(en, me, "scratch")
	evs = sim.drain_events()
	_check(_proc(evs, "puff_up", me.id).size() == 1 and me.temp_stance() == "brace" and _find(evs, "knockback", {"unit_id": en.id}).size() == 1, "puff_up: brace and push the attacker")
	_steps(sim, 1.5)
	sim.drain_events()
	sim.apply_hit(en, me, "scratch")
	_check(_proc(sim.drain_events(), "puff_up").is_empty(), "puff_up on cooldown")


# --- Zubat line (Speedster)

func _t_zubat() -> void:
	var sim = _duel("zubat", 1, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 90.0
	_check(me.form_id == "zubat" and me.role == "speedster" and me.stance == "skirmisher" and me.identity_key == "drain_swoop", "zubat identity fields")
	var fang := _mid(sim, me, "canon_poison_fang")
	me.hp = int(me.max_hp * 0.5)
	var hp0: int = me.hp
	var p0: Vector2 = me.position
	sim.apply_hit(me, en, fang)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "drain_swoop", me.id).size() == 1 and me.hp > hp0 and _find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "drain_swoop: drain then swoop away")
	_check(me.hp - hp0 <= int(ceil(me.max_hp * 0.05)) + 1, "drain is small (burst can still bring it down)")
	for i in 12:
		sim.identity._tick_motion(sim, me, sim.tick_delta)
	_check(me.position.distance_to(p0) > 70.0, "zubat pulled back out (%.0f px)" % me.position.distance_to(p0))
	# Counterplay: a stun at its turning point stops the return flight
	var s2 = _duel("zubat", 1, "charmander", 30.0)
	var z2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	z2.speed = 90.0
	_fresh_status(s2, z2, "stun", 1.0, e2u.id)
	s2.drain_events()
	s2.apply_hit(z2, e2u, fang)
	var e2: Array = s2.drain_events()
	_check(_find(e2, "knockback", {"unit_id": z2.id}).is_empty(), "a stunned zubat cannot swoop out")


func _t_golbat() -> void:
	var sim = _duel("zubat", 2, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 90.0
	_check(me.form_id == "golbat" and me.identity_key == "leech_orbit", "golbat identity fields")
	var fang := _mid(sim, me, "canon_poison_fang")
	en.status_immune.clear()
	var p0: Vector2 = me.position
	sim.apply_hit(me, en, fang)
	var evs: Array = sim.drain_events()
	var b := _find(evs, "blink", {"unit_id": me.id, "mode": "flank"})
	_check(_proc(evs, "leech_turn", me.id).size() == 1 and b.size() == 1, "evolved: after the bite golbat blinks to a new angle")
	_check(me.position.distance_to(p0) > 60.0 and absf(me.position.x - en.position.x) > 60.0, "re-entry angle is to the side of the target (%s)" % [me.position])
	_check(_proc(evs, "venom_leech").is_empty(), "no venom leech at one toxic stack")
	# Deep poison (two or more toxic stacks) adds a drain
	_fresh_status(sim, en, "toxic", 4.0, me.id)
	_check(en.stacks_of("toxic") >= 2, "two toxic stacks")
	_clear_icd(me)
	me.position = Vector2(240, 400)
	sim.apply_hit(me, en, fang)
	evs = sim.drain_events()
	_check(_proc(evs, "venom_leech", me.id).size() == 1 and _find(evs, "damage", {"move_id": "identity:zubat:venom_leech"}).size() == 1, "venom_leech on a deeply poisoned target")


# --- Oddish line (Supporter)

func _t_oddish() -> void:
	var sim = _duel("oddish", 1, "charmander", 170.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "oddish" and me.role == "supporter" and me.stance == "controller" and me.identity_key == "powder_sprout", "oddish identity fields")
	var acid := _mid(sim, me, "canon_acid")
	sim.apply_hit(me, en, acid)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "powder_puff", me.id).size() == 1 and en.has_status("poisoned") and _find(evs, "zone_spawned", {"def_id": "powder_cloud"}).size() == 1, "powder_puff: poison + powder cloud")
	# Counterplay: avoid the powder; an already poisoned target gets no new cloud
	_clear_icd(me)
	sim.apply_hit(me, en, acid)
	_check(_find(sim.drain_events(), "zone_spawned", {"def_id": "powder_cloud"}).is_empty(), "no new cloud on a poisoned target")
	en.position = Vector2(420, 80)
	sim.remove_status(en, "poisoned", "expired")
	evs = []
	_steps(sim, 1.5, evs)
	_check(not en.has_status("poisoned"), "out of the cloud: no poison")
	# Moonlight: a small healing area under itself
	me.hp = int(me.max_hp * 0.4)
	evs = _cast_heal(sim, me, _mid(sim, me, "canon_moonlight"))
	_check(_proc(evs, "sprout_patch", me.id).size() == 1 and _find(evs, "zone_spawned", {"def_id": "sprout_patch", "affects": "ally"}).size() == 1, "Moonlight plants a small recovery patch")


func _t_gloom() -> void:
	var sim = _duel("oddish", 2, "charmander", 150.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "gloom" and me.identity_key == "stench_spores", "gloom identity fields")
	_check(_mid(sim, me, "canon_stun_spore") != "", "Stun Spore in the kit")
	_fresh_status(sim, en, "paralysis", 2.5, me.id, "canon_stun_spore")
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "stench_cloud", me.id).size() == 1 and _find(evs, "zone_spawned", {"def_id": "stench_cloud"}).size() == 1 and en.has_status("exposed"), "paralysis bursts into a stench cloud")
	evs = []
	_steps(sim, 0.4, evs)
	_check(en.has_status("slow"), "the cloud slows")
	# Gloom's powder cloud is larger than Oddish's
	var s1 = _duel("oddish", 1, "charmander", 150.0)
	var o = s1.get_active_unit("player")
	s1.apply_hit(o, s1.get_active_unit("opponent"), _mid(s1, o, "canon_acid"))
	var z1 := _find(s1.drain_events(), "zone_spawned", {"def_id": "powder_cloud"})
	sim.remove_status(en, "poisoned", "expired")
	sim.apply_hit(me, en, _mid(sim, me, "canon_acid"))
	var z2 := _find(sim.drain_events(), "zone_spawned", {"def_id": "powder_cloud"})
	_check(z1.size() == 1 and z2.size() == 1 and float(z2[0]["radius"]) > float(z1[0]["radius"]), "evolved: larger powder clouds")


func _t_vileplume() -> void:
	var sim = _duel("oddish", 3, "charmander", 60.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "vileplume" and me.identity_key == "pollen_garden" and me.signature_move_id == "canon_moonblast", "vileplume identity fields")
	var evs: Array = []
	_steps(sim, 7.3, evs)
	var zs := _find(evs, "zone_spawned", {"unit_id": me.id, "def_id": "pollen_field"})
	_check(_proc(evs, "pollen_field", me.id).size() >= 1 and zs.size() >= 1 and float(zs[0]["radius"]) >= 100.0, "periodic pollen field around vileplume")
	_check(_find(evs, "status_applied", {"unit_id": en.id, "status": "poisoned", "move_id": "identity:oddish:pollen_field"}).size() >= 1, "enemy fighting inside the field is poisoned")
	_check(_proc(evs, "garden_bloom").is_empty(), "no ally garden when alone")
	# Counterplay: enemies that leave the pollen are not poisoned
	var s2 = _duel("oddish", 3, "charmander", 60.0)
	var v2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	var e2: Array = []
	_steps(s2, 7.05, e2)
	_check(_find(e2, "zone_spawned", {"def_id": "pollen_field"}).size() >= 1, "field spawned")
	e2u.position = Vector2(420, 60)
	s2.remove_status(e2u, "poisoned", "expired")
	var e3: Array = []
	_steps(s2, 2.0, e3)
	_check(_find(e3, "status_applied", {"unit_id": e2u.id, "move_id": "identity:oddish:pollen_field"}).is_empty(), "moving the fight away escapes the pollen")
	_check(v2.position.distance_to(e2u.position) > 200.0, "field stays where it was planted")
	# With an ally the garden heals
	var s3 = _duo("oddish", 3)
	var vp = s3.get_active_unit("a1")
	var mate = s3.get_active_unit("a2")
	vp.position = Vector2(200, 440)
	mate.position = Vector2(260, 440)
	var e4: Array = []
	_steps(s3, 7.3, e4)
	_check(_proc(e4, "garden_bloom", vp.id).size() >= 1 and _find(e4, "zone_spawned", {"def_id": "garden", "affects": "ally"}).size() >= 1, "garden for allies in 2v2")


# --- Paras line (Supporter)

func _t_paras() -> void:
	var sim = _duel("paras", 1, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "paras" and me.role == "supporter" and me.stance == "close_controller" and me.identity_key == "spore_guard", "paras identity fields")
	_check(float(sim.config.move(_mid(sim, me, "canon_stun_spore"))["range"]) <= 110.0, "Stun Spore is close range")
	sim.apply_hit(en, me, "scratch")
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "spore_burst", me.id).size() == 1 and en.has_status("slow") and en.has_status("exposed"), "spore_burst: close attackers are slowed and exposed")
	_check(sim.damage_taken_mult(en) > 1.0, "exposed target takes more damage from allies (window)")
	var knot := _mid(sim, me, "canon_grass_knot")
	sim.remove_status(en, "slow", "expired")
	sim.apply_hit(me, en, knot)
	_check(_proc(sim.drain_events(), "close_spores", me.id).size() == 1 and en.has_status("slow"), "close_spores on a close Grass Knot hit")
	# Counterplay: keep a distance
	var s2 = _duel("paras", 1, "charmander", 180.0)
	var p2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	s2.apply_hit(e2u, p2, "ember")
	s2.apply_hit(p2, e2u, knot)
	var e2: Array = s2.drain_events()
	_check(_proc(e2, "spore_burst").is_empty() and _proc(e2, "close_spores").is_empty() and not e2u.has_status("slow"), "at range: no spores")


func _t_parasect() -> void:
	var sim = _duel("paras", 2, "charmander", 60.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "parasect" and me.identity_key == "mushroom_ward", "parasect identity fields")
	var spore := _mid(sim, me, "canon_spore")
	_check(spore == "canon_spore@parasect" and float(sim.config.move(spore)["range"]) <= 120.0, "Spore is close range")
	_fresh_status(sim, en, "sleep", 2.0, me.id, spore)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "spore_window", me.id).size() == 1 and en.has_status("exposed") and me.has_status("fortify"), "spore_window: sleeping enemies exposed, parasect fortified")
	var ball := _mid(sim, me, "canon_energy_ball")
	sim.apply_hit(me, en, ball)
	evs = sim.drain_events()
	_check(_proc(evs, "mushroom_cloud", me.id).size() == 1 and _find(evs, "zone_spawned", {"def_id": "mushroom_cloud"}).size() == 1, "evolved: a mushroom cloud at close range")
	# Counterplay: keep a distance
	var s2 = _duel("paras", 2, "charmander", 180.0)
	var p2 = s2.get_active_unit("player")
	s2.apply_hit(p2, s2.get_active_unit("opponent"), ball)
	_check(_proc(s2.drain_events(), "mushroom_cloud").is_empty(), "no cloud at range")


# --- Venonat line (Supporter)

func _t_venonat() -> void:
	var sim = _duel("venonat", 1, "charmander", 170.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "venonat" and me.role == "supporter" and me.stance == "controller" and me.identity_key == "compound_eye", "venonat identity fields")
	var conf := _mid(sim, me, "canon_confusion")
	sim.apply_hit(me, en, conf)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "compound_eye", me.id).size() == 1 and en.has_status("exposed"), "compound_eye marks a far target")
	_fresh_status(sim, en, "poisoned", 4.0, me.id, "canon_poison_powder")
	sim.drain_events()
	_clear_icd(me)
	sim.apply_hit(me, en, conf)
	evs = sim.drain_events()
	_check(_proc(evs, "powder_harass", me.id).size() == 1 and _find(evs, "damage", {"move_id": "identity:venonat:powder_harass"}).size() == 1, "powder_harass on a poisoned far target")
	var pp := _mid(sim, me, "canon_poison_powder")
	_check(float(sim.config.move(pp)["windup"]) >= 0.8, "Poison Powder has a long wind-up (interruptible)")
	# Counterplay: move into contact
	var s2 = _duel("venonat", 1, "charmander", 40.0)
	var v2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	_fresh_status(s2, e2u, "poisoned", 4.0, v2.id)
	s2.drain_events()
	s2.apply_hit(v2, e2u, conf)
	var e2: Array = s2.drain_events()
	_check(_proc(e2, "compound_eye").is_empty() and _proc(e2, "powder_harass").is_empty() and not e2u.has_status("exposed"), "point-blank: no eye mark, no harass")
	# Counterplay: a stun interrupts the powder's windup
	var s3 = _duel("venonat", 1, "charmander", 150.0)
	var v3 = s3.get_active_unit("player")
	var e3u = s3.get_active_unit("opponent")
	_begin_attack(s3, v3, e3u, pp)
	_steps(s3, 0.3)
	_fresh_status(s3, v3, "stun", 0.8, e3u.id)
	_steps(s3, 0.8)
	_check(not e3u.has_status("poisoned"), "stunning venonat mid-cast cancels the powder")


func _t_venomoth() -> void:
	var sim = _duo("venonat", 2, "squirtle", ["charmander", "bulbasaur"])
	var me = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	_check(me.form_id == "venomoth" and me.identity_key == "scale_dust", "venomoth identity fields")
	me.position = Vector2(240, 460)
	sim.get_active_unit("a2").position = Vector2(80, 520)
	b1.position = Vector2(240, 250)
	b2.position = Vector2(330, 250)
	var slash := _mid(sim, me, "canon_air_slash")
	sim.apply_hit(me, b1, slash)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "scale_dust", me.id).size() == 1 and _find(evs, "zone_spawned", {"def_id": "scale_dust"}).size() == 1, "scale_dust spreads a dust zone")
	_check(_find(evs, "damage", {"target_id": b2.id, "move_id": "identity:venonat:scale_dust"}).size() == 1, "dust threads to the second enemy")
	evs = []
	_steps(sim, 0.3, evs)
	_check(b1.has_status("exposed") and b2.has_status("exposed"), "multi-target debuff: both enemies exposed")
	_fresh_status(sim, b2, "poisoned", 4.0, me.id, "canon_poison_powder")
	evs = sim.drain_events()
	_check(_proc(evs, "toxic_scales", me.id).size() == 1 and b2.has_status("attack_down_1"), "toxic_scales weakens poisoned enemies")
	# The first stage has no scale zone
	var s1 = _duel("venonat", 1, "charmander", 170.0)
	var v1 = s1.get_active_unit("player")
	s1.apply_hit(v1, s1.get_active_unit("opponent"), _mid(s1, v1, "canon_confusion"))
	_check(_find(s1.drain_events(), "zone_spawned").is_empty(), "venonat spreads no dust zone")


# --- Diglett line (Speedster)

# Moves u by dx pixels per tick until rule rid triggers or the steps run out. Returns the events.
func _walk_until(sim, u, rid: String, dx: float, max_ticks: int) -> Array:
	var evs: Array = []
	for i in max_ticks:
		u.position.x += dx
		sim.step()
		var got: Array = sim.drain_events()
		evs.append_array(got)
		if not _proc(got, rid, u.id).is_empty():
			break
	return evs


func _t_diglett() -> void:
	var sim = _duel("diglett", 1, "charmander", 120.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "diglett" and me.role == "speedster" and me.stance == "flanker" and me.identity_key == "burrow_ambush", "diglett identity fields")
	me.position = Vector2(60, 400)
	en.position = Vector2(240, 300)
	me.speed = 1.0
	sim.identity.reset_positions(sim)
	var evs := _walk_until(sim, me, "burrow", 8.0, 50)
	var b := _find(evs, "blink", {"unit_id": me.id, "mode": "flank"})
	_check(_proc(evs, "burrow", me.id).size() == 1 and String(_proc(evs, "burrow", me.id)[0].get("decision", "")) == "burrow_emerge", "after ~340 px of running diglett burrows")
	_check(me.temp_stance() == "burrow" and not me.is_targetable() and b.size() == 1 and me.counter("surfaced") == 1, "burrowed: untargetable, emerging at the target's flank")
	_check(Vector2(b[0]["to"]).distance_to(en.position) < 110.0, "emergence point beside the target (%s)" % [b[0]["to"]])
	_check(sim.identity.blocks_attack(me), "no attacks while underground")
	_steps(sim, 0.75)
	_check(me.is_targetable() and me.temp_stance() == "", "surfaced again")
	var scratch := _mid(sim, me, "canon_scratch")
	me.position = en.position + Vector2(me.radius + en.radius + 4.0, 0)
	sim.apply_hit(me, en, scratch)
	evs = sim.drain_events()
	_check(_proc(evs, "erupt", me.id).size() == 1 and _find(evs, "damage", {"move_id": "identity:diglett:erupt"}).size() == 1 and en.has_status("slow"), "erupt: the first strike after surfacing hits harder and slows")
	# Counterplay: leave the spot; once the window passes, a normal attack has no bonus
	var s2 = _duel("diglett", 1, "charmander", 30.0)
	var d2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, d2, "surfaced", 1, true)
	_steps(s2, 1.6)
	s2.drain_events()
	s2.apply_hit(d2, e2u, scratch)
	_check(_proc(s2.drain_events(), "erupt").is_empty() and d2.counter("surfaced") == 0, "if the target got away the eruption window expires")


func _t_dugtrio() -> void:
	var sim = _duo("diglett", 2, "squirtle", ["charmander", "bulbasaur"])
	var me = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	_check(me.form_id == "dugtrio" and me.identity_key == "triple_upheaval", "dugtrio identity fields")
	me.position = Vector2(240, 300)
	sim.get_active_unit("a2").position = Vector2(80, 540)
	b1.position = Vector2(240, 300 - me.radius - b1.radius - 4.0)
	b2.position = Vector2(330, 250)
	me.speed = 90.0
	var slash := _mid(sim, me, "canon_night_slash")
	sim.identity.counter_change(sim, me, "surfaced", 1, true)
	me.move_cooldowns[slash] = 1.5
	sim.apply_hit(me, b1, slash)
	var evs: Array = sim.drain_events()
	_check(_proc(evs, "tri_erupt", me.id).size() == 1 and _find(evs, "damage", {"target_id": b2.id, "move_id": "identity:diglett:tri_erupt"}).size() == 1, "evolved: the eruption jumps to a second enemy")
	_check(float(me.move_cooldowns.get(slash, 0.0)) <= 0.5 + 0.01, "eruption refunds the basic cooldown (%.2f)" % float(me.move_cooldowns.get(slash, 0.0)))
	# After a knockout it burrows and emerges beside the next enemy
	b1.hp = 1
	_clear_icd(me)
	sim.apply_hit(me, b1, slash)
	evs = sim.drain_events()
	var bl := _find(evs, "blink", {"unit_id": me.id})
	_check(_proc(evs, "resurface", me.id).size() == 1 and bl.size() == 1 and Vector2(bl[0]["to"]).distance_to(b2.position) < 120.0, "resurface next to the next target after a knockout")
	_check(me.counter("surfaced") == 1, "the next strike is primed again")


# --- Meowth line (Speedster)

func _t_meowth() -> void:
	var sim = _duel("meowth", 1, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 90.0
	_check(me.form_id == "meowth" and me.role == "speedster" and me.stance == "flanker" and me.identity_key == "fury_combo", "meowth identity fields")
	var scratch := _mid(sim, me, "canon_scratch")
	_check(scratch == "canon_scratch@meowth" and float(sim.config.move(scratch)["power"]) < 14.0, "light combo Scratch")
	for i in 2:
		sim.apply_hit(me, en, scratch)
		sim.drain_events()
		_steps(sim, 0.6)
	_check(me.counter("combo") == 2, "two combo hits (%d)" % me.counter("combo"))
	var plain: int = int(sim.compute_damage(me, en, scratch)["amount"])
	sim.apply_hit(me, en, scratch)
	var evs: Array = sim.drain_events()
	var cash := _find(evs, "damage", {"target_id": en.id, "move_id": "identity:meowth:payday_cashout"})
	_check(_proc(evs, "payday_cashout", me.id).size() == 1 and cash.size() == 1 and int(cash[0]["amount"]) >= plain * 0.75 and me.counter("combo") == 0, "third hit cashes out the combo (%s vs a plain hit %d)" % [cash, plain])
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1, "then hops out to look for a new opening")
	# Counterplay 1: the combo fades while it is controlled
	sim.identity.counter_change(sim, me, "combo", 2, true)
	_steps(sim, 3.2)
	_check(me.counter("combo") == 1, "combo decays one step at a time (%d)" % me.counter("combo"))
	_steps(sim, 3.2)
	_check(me.counter("combo") == 0, "combo gone after a long pause")
	# Counterplay 2: a heavy move breaks the combo
	sim.identity.counter_change(sim, me, "combo", 2, true)
	sim.apply_hit(en, me, en.signature_move_id)
	evs = sim.drain_events()
	_check(_proc(evs, "combo_break", me.id).size() == 1 and me.counter("combo") == 0, "a heavy hit breaks the combo")
	# Counterplay 3: a shield absorbs the payoff damage
	var s2 = _duel("meowth", 1, "charmander", 30.0)
	var m2 = s2.get_active_unit("player")
	var e2u = s2.get_active_unit("opponent")
	s2.identity.counter_change(s2, m2, "combo", 2, true)
	s2.apply_shield(e2u, 3.0, 0.5)
	s2.drain_events()
	s2.apply_hit(m2, e2u, scratch)
	var c2 := _find(s2.drain_events(), "damage", {"move_id": "identity:meowth:payday_cashout"})
	_check(c2.size() == 1 and int(c2[0]["amount"]) < int(cash[0]["amount"]), "a shield soaks the cash-out (%s)" % [c2])


func _t_persian() -> void:
	var sim = _duel("meowth", 2, "charmander", 30.0)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.speed = 90.0
	_check(me.form_id == "persian" and me.identity_key == "feint_combo" and me.signature_move_id == "canon_power_gem", "persian identity fields")
	var slash := _mid(sim, me, "canon_slash")
	_check(slash == "canon_slash@persian", "light combo Slash")
	sim.identity.counter_change(sim, me, "combo", 2, true)
	var front: Vector2 = me.position
	sim.apply_hit(me, en, slash)
	var evs: Array = sim.drain_events()
	var b := _find(evs, "blink", {"unit_id": me.id, "mode": "behind_target"})
	_check(_proc(evs, "feint_strike", me.id).size() == 1 and b.size() == 1 and en.has_status("exposed"), "evolved: the third hit feints behind the target and exposes it")
	_check(me.position.y < en.position.y and front.y > en.position.y, "persian ends up behind the target (%s)" % [me.position])
	_check(_find(evs, "damage", {"move_id": "identity:meowth:feint_strike"}).size() == 1, "feint strike pays out the combo")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).is_empty(), "no hop-out any more: it stays behind")


# --- Seeded battles

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var opps := ["charmander", "squirtle", "pikachu", "bulbasaur"]
	var procs := {}       # form -> {rule: n}
	var ai := {}          # family -> {decision: n}
	var timeouts := 0
	var n := 0
	for fam in FAMILIES:
		var max_stage: int = BattleUnit.max_stage_of(cfg.creature(fam))
		for st in range(1, max_stage + 1):
			for s in 2:
				n += 1
				var opp: String = opps[(n + s) % opps.size()]
				var sim = BattleSim.new(cfg, 900 + n * 7, {}, _match([fam], [opp], st, mini(st, BattleUnit.max_stage_of(cfg.creature(opp)))))
				# Below the final stage keep the player's tactics AI off, or it would evolve at once
				# and hide this stage
				sim.set_tactics("player", st == max_stage)
				sim.set_tactics("opponent", true)
				while not sim.is_over and sim.elapsed < 485.0:
					sim.step()
					for ev in sim.drain_events():
						var t := String(ev["type"])
						if t == "identity_proc" and String(ev.get("family", "")) == fam:
							var form := String(ev["form"])
							if not procs.has(form):
								procs[form] = {}
							procs[form][String(ev["rule_id"])] = int(procs[form].get(String(ev["rule_id"]), 0)) + 1
						elif t == "ai_decision":
							var u = sim.units.get(String(ev["unit_id"]))
							if u != null and u.creature_id == fam:
								if not ai.has(fam):
									ai[fam] = {}
								ai[fam][String(ev["decision"])] = int(ai[fam].get(String(ev["decision"]), 0)) + 1
				_check(sim.is_over, "%s stage %d seed %d ends" % [fam, st, s])
				if sim.end_reason == "time_limit":
					timeouts += 1
	print("  identity procs: %s" % str(procs))
	print("  ai decisions: %s" % str(ai))
	for fam in FAMILIES:
		var f: Dictionary = IdentityData.family(fam)
		for form_id in (f.get("forms", {}) as Dictionary):
			_check(procs.has(form_id) and not (procs[form_id] as Dictionary).is_empty(), "seeded battles show %s identity procs" % form_id)
		var role := String(f.get("role", ""))
		var seen := false
		for d in ROLE_DECISIONS[role]:
			seen = seen or (ai.get(fam, {}) as Dictionary).has(d)
		_check(seen, "seeded battles show %s role decision (%s)" % [fam, ROLE_DECISIONS[role]])
	_check(timeouts == 0, "no 8-minute timeouts in %d seeded 1v1 battles (%d)" % [n, timeouts])
	# 2v2: decision events of guards and supporters
	var duo_ai := {}
	var m := {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["nidoran-f", "clefairy", "oddish"], "start_stage": 2}, {"side": "a2", "roster": ["vulpix", "jigglypuff", "zubat"]},
		{"side": "b1", "roster": ["paras", "venonat", "meowth"]}, {"side": "b2", "roster": ["nidoran-m", "diglett", "charmander"]}]}
	for s in 2:
		var sim = BattleSim.new(cfg, 4400 + s, {}, m)
		for side in ["a1", "a2", "b1", "b2"]:
			sim.set_tactics(side, true)
		while not sim.is_over and sim.elapsed < 485.0:
			sim.step()
			for ev in sim.drain_events():
				if String(ev["type"]) == "ai_decision":
					duo_ai[String(ev["decision"])] = int(duo_ai.get(String(ev["decision"]), 0)) + 1
				elif String(ev["type"]) == "identity_proc":
					duo_ai["proc:" + String(ev["rule_id"])] = int(duo_ai.get("proc:" + String(ev["rule_id"]), 0)) + 1
		_check(sim.is_over, "2v2 seed %d ends" % s)
	print("  2v2: %s" % str(duo_ai))
	_check(duo_ai.has("guard_intercept") and duo_ai.has("support_assist"), "2v2 shows guard_intercept and support_assist")
