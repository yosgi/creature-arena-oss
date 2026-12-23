extends "res://tests/support/identity_suite.gd"
# Identities of the Pikachu (Attacker) and Squirtle (Defender) families.
# Scripted duels show that each rule triggers, that its counterplay prevents it and that evolution
# changes play. Seeded matches show the role's decisions; sounds, effects and texts are checked too.

const ContentIndex := preload("res://scripts/progress/content_index.gd")

const FAMILIES := ["pikachu", "squirtle"]
const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]


func _initialize() -> void:
	_run("data_assets_and_text", _t_data)
	_run("pikachu_strafe_static", _t_pikachu)
	_run("pikachu_counterplay_pause_and_pressure", _t_pikachu_counter)
	_run("raichu_chain_and_storm_field", _t_raichu)
	_run("squirtle_shell_withdraw", _t_squirtle)
	_run("wartortle_escort_and_brace", _t_wartortle)
	_run("blastoise_cannon_push", _t_blastoise)
	_run("seeded_battles_show_identity", _t_seeded)
	_finish("test_identity_a_ref")


func _move_of_kind(sim, u, kind: String) -> String:
	for m in u.move_ids:
		if String(sim.config.move(m).get("kind", "")) == kind:
			return m
	return ""


# --- Data, assets and text

func _t_data() -> void:
	var cfg = BattleConfig.load_default()
	var index = ContentIndex.load_default()
	_check(cfg.merge_issues.is_empty(), "no merge issues: %s" % [cfg.merge_issues])
	var canon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/moves_canon.json"))
	var canon_moves: Dictionary = canon["moves"]
	var en_t: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_a.json")) as Dictionary)["en"]
	var zh_t: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/identity_a.json")) as Dictionary)["zh_CN"]
	for fam_id in FAMILIES:
		var fam: Dictionary = IdentityData.family(fam_id)
		var forms: Dictionary = fam.get("forms", {})
		var order: Array = []
		for form_id in forms:
			if int(index.form(form_id).get("dex", 0)) > 151:
				continue
			order.append([int(forms[form_id]["stage"]), String(form_id)])
		order.sort()
		for pair in order:
			var form_id: String = pair[1]
			var e: Dictionary = forms[form_id]
			var audit: Dictionary = e.get("audit", {})
			_check(bool(audit.get("design", false)) and bool(audit.get("implemented", false)) and String(audit.get("auto_verified", "")) == "tests/creatures/test_identity_a_ref.gd" and not bool(audit.get("phone_verified", true)), "%s audit flags" % form_id)
			var key := String(e.get("identity_key", ""))
			var ident: Dictionary = (fam.get("identities", {}) as Dictionary).get(key, {})
			_check(key != "" and not (ident.get("rules", []) as Array).is_empty(), "%s identity with rules" % form_id)
			for k in FORM_KEYS:
				var full := "identity.%s.%s" % [form_id, k]
				_check(en_t.has(full) and zh_t.has(full), "text %s (en + zh_CN)" % full)
			if int(e["stage"]) > 1:
				_check(en_t.has("identity.%s.evolve" % form_id) and zh_t.has("identity.%s.evolve" % form_id), "text identity.%s.evolve" % form_id)
			_check(en_t.has("identity.%s.%s.name" % [fam_id, key]) and zh_t.has("identity.%s.%s.name" % [fam_id, key]), "identity name text for %s" % key)
			# Learnable moves: this form is in learners, or an earlier stage passes the move on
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
	_check(FileAccess.file_exists("res://assets/audio/identity/pikachu.ogg") and FileAccess.file_exists("res://assets/audio/identity/squirtle.ogg"), "identity audio copied from asset_library packs")
	_check(FileAccess.get_file_as_string("res://assets/audio/identity/SOURCES.md").contains("`pikachu.ogg`"), "audio source recorded in SOURCES.md")
	_check(Loc.AREAS.has("identity_a") and Loc.AREAS.has("identity_d"), "Loc areas identity_a..d")


# --- Pikachu

func _pikachu_sim():
	var sim = _sim(_cfg(), 3, _match(["pikachu", "squirtle"], ["charmander", "squirtle"], 2))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 380)
	en.position = Vector2(240, 250)
	me.facing = Vector2.UP
	_freeze(sim)
	me.speed = 95.0
	en.max_hp = 100000
	en.hp = 100000
	sim.identity.reset_positions(sim)
	return sim


func _t_pikachu() -> void:
	var sim = _pikachu_sim()
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "pikachu" and me.role == "attacker" and me.stance == "mobile_poke" and me.identity_key == "electric_strafe_pressure", "pikachu identity fields")
	var shock := _move_of_kind(sim, me, "projectile")
	_check(shock == "canon_thunder_shock@pikachu" and float(sim.config.move(shock)["windup"]) < float(sim.config.move("canon_thunder_shock")["windup"]) and float(sim.config.move(shock)["cooldown"]) < float(sim.config.move("canon_thunder_shock")["cooldown"]), "fast, tuned Thunder Shock")
	_check(sim.action_interval_multiplier(me) < 1.0, "high action frequency")
	var x0: float = me.position.x
	sim.apply_hit(me, en, shock)
	var evs: Array = sim.drain_events()
	var proc := _find(evs, "identity_proc", {"rule_id": "strafe_shot", "unit_id": me.id})
	_check(proc.size() == 1 and String(proc[0].get("decision", "")) == "strafe" and String(proc[0]["vfx"]) == "identity_pikachu" and String(proc[0]["sfx"]) == "identity_pikachu", "strafe_shot proc with decision / vfx / sfx")
	_check(_find(evs, "knockback", {"unit_id": me.id, "kind": "self_dash"}).size() == 1 and me.temp_stance() == "strafe_recover" and me.counter("static") == 1, "sidestep + recovery pause + static stack")
	for i in 8:
		sim.identity._tick_motion(sim, me, sim.tick_delta)
	_check(absf(me.position.x - x0) > 50.0, "pikachu moved sideways (%.1f)" % absf(me.position.x - x0))
	# Static release: the third stack paralyses the target
	me.position = Vector2(240, 380)
	sim.identity.counter_change(sim, me, "static", 2, true)
	me.identity_state["icd"] = {}
	me.identity_state["temp"] = {}
	sim.apply_hit(me, en, shock)
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "static_release"}).size() == 1 and en.has_status("paralysis") and me.counter("static") == 0, "third static stack paralyzes and is consumed")
	# The release itself adds no damage
	_check(_find(evs, "damage", {"move_id": "identity:pikachu:static_release"}).is_empty(), "static release adds control, not damage")


func _t_pikachu_counter() -> void:
	var sim = _pikachu_sim()
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	var shock := _move_of_kind(sim, me, "projectile")
	var normal: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	sim.apply_hit(me, en, shock)
	sim.drain_events()
	var paused: int = int(sim.compute_damage(en, me, "scratch")["amount"])
	_check(paused > normal, "punish the pause: more damage during strafe_recover (%d > %d)" % [paused, normal])
	_check(sim.identity.blocks_attack(me) and sim.identity.blocks_movement(me), "pikachu cannot act during the pause")
	me.action_cooldown = 0.0
	for k in me.move_cooldowns:
		me.move_cooldowns[k] = 0.0
	var evs: Array = []
	_steps(sim, 0.5, evs)
	_check(_find(evs, "attack_started", {"unit_id": me.id}).is_empty(), "no attack starts inside the pause window")
	# Constant contact: the step-back budget allows only a limited number of retreats
	var s2 = _sim(_cfg(), 8, _match(["pikachu"], ["charmander"]))
	var p = s2.get_active_unit("player")
	var o = s2.get_active_unit("opponent")
	o.base_speed = 0.0
	o.speed = 0.0
	o.action_cooldown = 1.0e6
	p.max_hp = 100000
	p.hp = 100000
	var kites := 0
	var budget: int = int(p.ai_profile.get("kite_budget", 3))
	for i in int(10.0 * float(s2.tick_rate)):
		# The foe stays right in front of Pikachu
		var dir: Vector2 = (o.position - p.position).normalized() if o.position.distance_squared_to(p.position) > 1.0 else Vector2.UP
		o.position = s2.arena.clamp_to_bounds(p.position + dir * (p.radius + o.radius + 10.0), o.radius)
		s2.step()
		for ev in s2.drain_events():
			if String(ev["type"]) == "ai_decision" and String(ev["unit_id"]) == p.id and String(ev["decision"]) == "kite_step":
				kites += 1
	_check(kites >= 1 and kites <= budget, "kite_step limited by budget under constant pressure (%d, budget %d)" % [kites, budget])
	# Area denial: inside an enemy telegraph it leaves first instead of attacking on the spot
	var s3 = _pikachu_sim()
	var me3 = s3.get_active_unit("player")
	var en3 = s3.get_active_unit("opponent")
	me3.speed = 95.0
	me3.action_cooldown = 0.0
	s3.start_signature(en3, en3.signature_move_id, me3.position)
	var e3: Array = []
	_steps(s3, 0.8, e3)
	_check(_find(e3, "ai_state_changed", {"unit_id": me3.id, "state": "retreating"}).size() >= 1, "area denial: pikachu leaves the telegraphed area")


# --- Raichu

func _raichu_sim(spread: bool):
	var cfg = _cfg()
	var m := {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["pikachu"], "start_stage": 3}, {"side": "a2", "roster": ["squirtle"]},
		{"side": "b1", "roster": ["charmander"]}, {"side": "b2", "roster": ["bulbasaur"]}]}
	var sim = _sim(cfg, 5, m)
	_freeze(sim)
	var rc = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	rc.position = Vector2(240, 450)
	sim.get_active_unit("a2").position = Vector2(80, 520)
	b1.position = Vector2(240, 250)
	b2.position = Vector2(330, 250) if not spread else Vector2(440, 60)
	for b in [b1, b2]:
		b.max_hp = 100000
		b.hp = 100000
	return sim


func _t_raichu() -> void:
	var sim = _raichu_sim(false)
	var rc = sim.get_active_unit("a1")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	_check(rc.form_id == "raichu" and rc.identity_key == "arc_storm_coverage" and rc.role == "attacker" and rc.stance == "skirmisher", "raichu identity fields (start_stage 3)")
	var bolt := _move_of_kind(sim, rc, "projectile")
	_check(bolt == "canon_thunderbolt@raichu", "tuned Thunderbolt")
	sim.apply_hit(rc, b1, bolt)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "arc_chain", "decision": "chain_arc"}).size() == 1, "arc_chain proc")
	_check(_find(evs, "damage", {"target_id": b2.id, "move_id": "identity:pikachu:arc_chain"}).size() == 1, "arc jumps to the nearby enemy")
	_check(_find(evs, "zone_spawned").is_empty(), "no storm field without paralysis")
	# A paralysed target creates a static field and a longer chain
	b1.status_immune.clear()
	sim.apply_status(b1, "paralysis", 2.0, rc.id)
	_steps(sim, 1.3)
	sim.drain_events()
	sim.apply_hit(rc, b1, bolt)
	evs = sim.drain_events()
	var zs := _find(evs, "zone_spawned", {"unit_id": rc.id, "def_id": "static_field"})
	_check(_find(evs, "identity_proc", {"rule_id": "storm_field"}).size() == 1 and zs.size() == 1, "storm_field spawns a static field on the paralyzed target")
	var tick_evs: Array = []
	_steps(sim, 1.0, tick_evs)
	_check(_find(tick_evs, "damage", {"target_id": b1.id, "move_id": "identity:pikachu:storm_field"}).size() >= 1, "static field damages enemies inside")
	# Counterplay: arcs cannot reach spread-out enemies, and outside the field there is no damage
	var s2 = _raichu_sim(true)
	var rc2 = s2.get_active_unit("a1")
	var c1 = s2.get_active_unit("b1")
	var c2 = s2.get_active_unit("b2")
	s2.apply_hit(rc2, c1, bolt)
	var e2: Array = s2.drain_events()
	_check(_find(e2, "damage", {"target_id": c2.id}).is_empty(), "spread out: the arc cannot reach a distant enemy")
	c1.status_immune.clear()
	s2.apply_status(c1, "paralysis", 2.0, rc2.id)
	s2.drain_events()
	s2.apply_hit(rc2, c1, bolt)
	_check(_find(s2.drain_events(), "zone_spawned", {"def_id": "static_field"}).size() == 1, "storm field spawned before the target leaves")
	c1.position = Vector2(60, 60)
	var e3: Array = []
	_steps(s2, 1.0, e3)
	_check(_find(e3, "damage", {"target_id": c1.id, "move_id": "identity:pikachu:storm_field"}).is_empty(), "leaving the static field avoids its damage")


# --- Squirtle line

func _defender_sim(stage: int, two_v_two: bool = false):
	var cfg = _cfg(func(d: Dictionary) -> void:
		d["moves"]["t_big"] = {"kind": "melee", "type": "normal", "power": 20, "range": 999, "windup": 0.6, "cooldown": 1.0})
	var m: Dictionary
	if two_v_two:
		m = {"mode": "2v2", "seats": [
			{"side": "a1", "roster": ["squirtle"], "start_stage": stage}, {"side": "a2", "roster": ["pikachu"]},
			{"side": "b1", "roster": ["charmander"]}, {"side": "b2", "roster": ["bulbasaur"]}]}
	else:
		m = _match(["squirtle"], ["charmander"], stage, 1)
	var sim = _sim(cfg, 7, m)
	_freeze(sim)
	return sim


func _t_squirtle() -> void:
	var sim = _defender_sim(1)
	var sq = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(sq.form_id == "squirtle" and sq.role == "defender" and sq.stance == "bulwark" and sq.move_style == "tank", "squirtle identity fields")
	sq.position = Vector2(240, 380)
	sq.facing = Vector2.UP
	en.position = Vector2(240, 330)
	sq.max_hp = 1000
	sq.hp = 700
	sim.apply_hit(en, sq, "scratch")
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "withdraw", "decision": "shell_withdraw"}).is_empty(), "no shell above 65% HP")
	sq.hp = 600
	var open_dmg: int = int(sim.compute_damage(en, sq, "scratch")["amount"])
	sim.apply_hit(en, sq, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "withdraw"}).size() == 1 and sq.temp_stance() == "shell" and _find(evs, "heal", {"unit_id": sq.id}).size() == 1, "withdraws into the shell and heals a little")
	var front: int = int(sim.compute_damage(en, sq, "scratch")["amount"])
	_check(front < open_dmg, "shell reduces frontal damage (%d < %d)" % [front, open_dmg])
	# Hits during the shell are partly reflected; wait out the internal cooldown of an earlier
	# reflection
	_steps(sim, 0.7)
	sim.drain_events()
	_check(sq.temp_stance() == "shell", "shell still up")
	var en_hp: int = en.hp
	sim.apply_hit(en, sq, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "shell_rebound"}).size() == 1 and en.hp < en_hp, "shell_rebound reflects damage")
	# Counterplay 1: attacks from the side or behind ignore the reduction
	en.position = Vector2(240, 430)
	var rear: int = int(sim.compute_damage(en, sq, "scratch")["amount"])
	_check(rear == open_dmg, "flanking ignores the shell (%d == %d)" % [rear, open_dmg])
	# Counterplay 2: once the shell is baited out, hits during its cooldown deal full damage
	_steps(sim, 2.0)
	en.position = Vector2(240, 330)
	sq.facing = Vector2.UP
	sim.drain_events()
	sim.apply_hit(en, sq, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "withdraw"}).is_empty() and sq.temp_stance() == "", "withdraw on cooldown after being baited")
	_check(int(sim.compute_damage(en, sq, "scratch")["amount"]) == open_dmg, "full damage while the shell is down")


func _t_wartortle() -> void:
	var sim = _defender_sim(2, true)
	var wt = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	_check(wt.form_id == "wartortle" and wt.stance == "guardian" and wt.identity_key == "escort_guard", "wartortle identity fields")
	wt.position = Vector2(200, 400)
	ally.position = Vector2(280, 400)
	foe.position = Vector2(240, 300)
	ally.max_hp = 1000
	ally.hp = 400
	wt.max_hp = 1000
	wt.hp = 1000
	var evs: Array = []
	_steps(sim, 0.6, evs)
	_check(_find(evs, "identity_proc", {"rule_id": "escort", "decision": "escort"}).size() == 1, "escort fires when the ally is low")
	_check(_find(evs, "shield_applied", {"unit_id": ally.id}).size() == 1 and float(wt.identity_state["redirect"].get("fraction", 0.0)) > 0.0, "ally shielded, redirect active")
	sim.apply_hit(foe, ally, "scratch")
	evs = sim.drain_events()
	_check(_find(evs, "damage", {"target_id": wt.id, "redirected_from": ally.id}).size() == 1, "wartortle takes part of the ally's damage")
	# Stance: triggered by a heavy windup nearby
	wt.identity_state["temp"] = {}
	sim.identity.on_windup(sim, foe, "t_big")
	_check(wt.temp_stance() == "brace", "brace against a big wind-up nearby")
	# Counterplay: bait the stance, then switch targets; it protects only itself and does not repeat
	# on cooldown
	wt.identity_state["temp"] = {}
	sim.identity.on_windup(sim, foe, "t_big")
	_check(wt.temp_stance() == "", "brace on cooldown after being baited")
	var far = sim.get_active_unit("b2")
	far.position = Vector2(440, 40)
	wt.identity_state["icd"] = {}
	sim.identity.on_windup(sim, far, "t_big")
	_check(wt.temp_stance() == "", "wind-ups outside the radius are ignored")
	sim.identity.on_windup(sim, foe, "scratch")
	_check(wt.temp_stance() == "", "weak moves do not trigger the brace")


func _t_blastoise() -> void:
	var sim = _defender_sim(3)
	var bl = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(bl.form_id == "blastoise" and bl.identity_key == "cannon_bastion" and bl.signature_move_id == "canon_hydro_cannon", "blastoise identity fields")
	var pulse := _move_of_kind(sim, bl, "projectile")
	_check(pulse == "canon_water_pulse@blastoise", "tuned Water Pulse")
	bl.position = Vector2(240, 380)
	en.position = Vector2(240, 300)
	en.max_hp = 100000
	en.hp = 100000
	sim.apply_hit(bl, en, pulse)
	var evs: Array = sim.drain_events()
	_check(_find(evs, "identity_proc", {"rule_id": "cannon_push", "decision": "cannon_push"}).size() == 1 and _find(evs, "knockback", {"unit_id": en.id, "kind": "knockback"}).size() == 1 and en.has_status("slow"), "point-blank Water Pulse knocks back and slows")
	_steps(sim, 0.4)
	_check(en.position.y < 300.0 - 80.0, "enemy pushed away (%s)" % [en.position])
	# Counterplay: fight from beyond the knockback range
	var s2 = _defender_sim(3)
	var b2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	b2.position = Vector2(240, 450)
	e2.position = Vector2(240, 200)
	e2.max_hp = 100000
	e2.hp = 100000
	s2.apply_hit(b2, e2, pulse)
	var ev2: Array = s2.drain_events()
	_check(_find(ev2, "knockback").is_empty(), "no knockback outside 110 px")
	# A signature hit knocks back
	var s3 = _defender_sim(3)
	var b3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	b3.position = Vector2(240, 450)
	e3.position = Vector2(240, 300)
	e3.max_hp = 100000
	e3.hp = 100000
	s3.start_signature(b3, b3.signature_move_id, e3.position)
	var ev3: Array = []
	_steps(s3, 1.6, ev3)
	_check(_find(ev3, "identity_proc", {"rule_id": "hydro_push"}).size() == 1 and _find(ev3, "knockback", {"unit_id": e3.id}).size() == 1, "Hydro Cannon hit knocks back")
	# Guard: the tidal wall heals a low ally
	var s4 = _defender_sim(3, true)
	var b4 = s4.get_active_unit("a1")
	var mate = s4.get_active_unit("a2")
	b4.position = Vector2(200, 400)
	mate.position = Vector2(260, 400)
	mate.hp = int(mate.max_hp * 0.4)
	var ev4: Array = []
	_steps(s4, 1.2, ev4)
	_check(_find(ev4, "zone_spawned", {"unit_id": b4.id, "def_id": "tide_wall", "affects": "ally"}).size() == 1 and _find(ev4, "heal", {"unit_id": mate.id}).size() >= 1, "bastion_escort tide wall heals the ally")


# --- Seeded battles

func _t_seeded() -> void:
	var cfg = BattleConfig.load_default()
	var proc_decisions := {}
	var ai := {}
	var seats := [
		[{"side": "player", "roster": ["pikachu", "squirtle", "bulbasaur"]},
			{"side": "opponent", "roster": ["charmander", "squirtle", "pikachu"]}],
		[{"side": "player", "roster": ["squirtle", "pikachu", "charmander"]},
			{"side": "opponent", "roster": ["pikachu", "bulbasaur", "squirtle"]}],
		# Seeded coverage for Raichu starts in the final form so changes to damage
		# and card timing cannot prevent the match from exercising its identity.
		[{"side": "player", "roster": ["pikachu"], "start_stage": 3},
			{"side": "opponent", "roster": ["squirtle"]}],
	]
	var n := 0
	for match_seats in seats:
		for s in 3:
			n += 1
			var sim = BattleSim.new(cfg, 300 + n, {}, {"mode": "1v1", "seats": match_seats})
			sim.set_tactics("player", true)
			sim.set_tactics("opponent", true)
			while not sim.is_over and sim.elapsed < 200.0:
				sim.step()
				for ev in sim.drain_events():
					var t := String(ev["type"])
					if t == "identity_proc":
						var key := "%s/%s" % [String(ev["form"]), String(ev.get("decision", ""))]
						proc_decisions[key] = int(proc_decisions.get(key, 0)) + 1
					elif t == "ai_decision":
						var u = sim.units.get(String(ev["unit_id"]))
						if u != null and u.creature_id in FAMILIES:
							var k2 := "%s/%s" % [u.creature_id, String(ev["decision"])]
							ai[k2] = int(ai.get(k2, 0)) + 1
	print("  identity decisions: %s" % str(proc_decisions))
	print("  ai decisions: %s" % str(ai))
	for k in ["pikachu/strafe", "pikachu/static_release", "squirtle/shell_withdraw"]:
		_check(proc_decisions.has(k), "seeded battles show %s" % k)
	_check(proc_decisions.has("raichu/chain_arc") or proc_decisions.has("raichu/strafe"), "raichu procs in seeded battles")
	_check(proc_decisions.has("wartortle/brace") or proc_decisions.has("wartortle/shell_withdraw") or proc_decisions.has("blastoise/cannon_push") or proc_decisions.has("blastoise/brace"), "evolved squirtle line procs in seeded battles")
	for k in ["pikachu/line_of_fire", "pikachu/kite_step", "squirtle/hold_line"]:
		_check(ai.has(k), "seeded battles show role decision %s" % k)
