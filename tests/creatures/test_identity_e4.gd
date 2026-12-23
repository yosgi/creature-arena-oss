extends "res://tests/support/identity_duel_suite.gd"
# Identities of the Omanyte to Mew families.
# Scripted duels show that each rule triggers, that its counterplay prevents it and that evolution
# changes play. Seeded matches show the role's decisions; sounds, effects and texts are checked too.

const FAMILIES := ["omanyte", "kabuto", "aerodactyl", "snorlax", "articuno", "zapdos", "moltres", "dratini", "mewtwo", "mew"]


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
	_finish("test_identity_e4")


func _procs(evs: Array, rule_id: String, unit_id: String) -> Array:
	return _find(evs, "identity_proc", {"rule_id": rule_id, "unit_id": unit_id})


# self_dash and blink need an effective speed above 0: give some during the trigger, then freeze
# again.
func _with_speed(u, fn: Callable) -> void:
	u.speed = 95.0
	fn.call()
	u.speed = 0.0


# --- Data, assets and text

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
			# Numeric limits, checked here because these families are outside the strict set of
			# test_identity_data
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
			# Merged unit: fixed role, per-form fields, movement profile and the two small moves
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


# --- Omanyte and Omastar

func _t_omanyte() -> void:
	var sim = _duel("omanyte", 1, "charmander", Vector2(240, 420), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "omanyte" and me.role == "defender" and me.stance == "bulwark" and me.move_style == "tank" and me.identity_key == "spiral_shell", "omanyte identity fields")
	# Without the shell a water gun is a normal poke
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
	# Counterplay: wait until the shell ends (1.2 s stance, 5 s defence)
	_steps(sim, 1.4)
	_check(me.temp_stance() == "" and is_equal_approx(sim.damage_taken_mult(me, en), open_mult), "the coil wears off quickly")
	_steps(sim, 4.0)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_water_gun")
	_check(_procs(sim.drain_events(), "spiral_jet", me.id).is_empty() and not me.has_status("defense_up_1"), "after Withdraw expires the shoves stop")
	# Without tentacles a melee attacker is not grabbed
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
	# Counterplay: stay out of tentacle range
	var s2 = _duel("omanyte", 2, "charmander", Vector2(240, 420), Vector2(240, 200))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(e2, m2, "ember")
	_check(_procs(s2.drain_events(), "tentacle_snare", m2.id).is_empty() and not e2.has_status("stun"), "ranged attackers are never snared")
	# After evolving it still has the shell, and Water Pulse pushes
	_resolve(s2, m2, "canon_withdraw", e2)
	s2.drain_events()
	s2.apply_hit(m2, e2, "canon_water_pulse")
	_check(_procs(s2.drain_events(), "spiral_jet", m2.id).size() == 1, "Water Pulse spiral jet while coiled")


# --- Kabuto and Kabutops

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
	# Counterplay: step back between claws and the stacks reset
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
	# Harden reflects damage at contact, but not when inactive or against ranged attacks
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
	# Without broken armour it is a normal slash; call on_hit directly, as Razor Shell itself lowers
	# defence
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
	# Counterplay: break contact and the armour break ends
	_steps(sim, 6.5)
	sim.drain_events()
	_check(not en.has_status("defense_down_1"), "the crack fades after a few seconds")
	sim.identity.on_hit(sim, me, en, "canon_razor_shell", 10)
	_check(_procs(sim.drain_events(), "scythe_drain", me.id).is_empty(), "uncracked again: no drain")
	# Swords Dance dash, the approach gained by evolving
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


# --- Aerodactyl

func _t_aerodactyl() -> void:
	var sim = _duel("aerodactyl", 1, "charmander", Vector2(240, 400), Vector2(240, 260))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(me.form_id == "aerodactyl" and me.role == "speedster" and me.stance == "flanker" and me.identity_key == "sky_raid", "aerodactyl identity fields")
	# Without a dive a bite has no bonus
	sim.apply_hit(me, en, "canon_bite")
	var evs: Array = sim.drain_events()
	_check(_procs(evs, "dive_bite", me.id).is_empty() and not en.has_status("stun"), "plain Bite: no dive bonus")
	me.move_cooldowns["canon_agility"] = 9.0
	_steps(sim, 0.6)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_bite")
	evs = sim.drain_events()
	_check(_procs(evs, "ancient_fang", me.id).size() == 1 and float(me.move_cooldowns["canon_agility"]) < 8.0, "each Bite shortens Agility (%.1f s left)" % float(me.move_cooldowns["canon_agility"]))
	# Agility dives to behind the target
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
	# Counterplay: dodge the diving bite; the dive stack expires after 2.5 s
	var s2 = _duel("aerodactyl", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	_with_speed(m2, func(): _resolve(s2, m2, "canon_agility", e2))
	_steps(s2, 2.8)
	_check(m2.counter("dive") == 0, "a dodged dive expires")
	s2.drain_events()
	s2.apply_hit(m2, e2, "canon_bite")
	_check(_procs(s2.drain_events(), "dive_bite", m2.id).is_empty() and not e2.has_status("stun"), "late Bite: no flinch")
	# Beyond the blink limit of 220 Agility only speeds up
	var s3 = _duel("aerodactyl", 1, "charmander", Vector2(240, 560), Vector2(240, 120))
	var m3 = s3.get_active_unit("player")
	var e3 = s3.get_active_unit("opponent")
	_with_speed(m3, func(): _resolve(s3, m3, "canon_agility", e3))
	var ev3: Array = s3.drain_events()
	_check(_procs(ev3, "sky_dive", m3.id).size() == 1 and _find(ev3, "blink", {"unit_id": m3.id}).is_empty() and m3.position.y > 500.0, "out of dive range: no teleport")


# --- Snorlax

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
	# Body Slam adds weight on a paralysed target
	sim.identity.on_hit(sim, me, en, "canon_body_slam", 10)
	_check(_procs(sim.drain_events(), "crushing_weight", me.id).is_empty(), "no paralysis, no crush")
	sim.apply_status(en, "paralysis", 2.0, me.id)
	sim.drain_events()
	sim.apply_hit(me, en, "canon_body_slam")
	evs = sim.drain_events()
	_check(_procs(evs, "crushing_weight", me.id).size() == 1 and _sum_damage(evs, {"target_id": en.id, "move_id": "identity:snorlax:crushing_weight"}) > 0, "Body Slam crushes a paralyzed target")
	# At low HP it lies down to sleep and heal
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
	# Counterplay: it does not attack while asleep and cannot sleep again for a long time
	_steps(s2, 2.2)
	_check(m2.temp_stance() == "", "wakes up after 2 seconds")
	m2.hp = int(m2.max_hp * 0.3)
	s2.drain_events()
	s2.apply_hit(e2, m2, "ember")
	_check(_procs(s2.drain_events(), "rest", m2.id).is_empty(), "Rest is a once-per-fight window (long cooldown)")


# --- Articuno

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
	# Counterplay: pause, and the chill fades stack by stack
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
	# Glide: dodges only heavy windups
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


# --- Zapdos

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
	# Counterplay: leave the thundercloud
	en.position = Vector2(60, 60)
	evs = []
	_steps(sim, 1.2, evs)
	_check(_find(evs, "damage", {"target_id": en.id, "move_id": "identity:zapdos:thundercloud"}).is_empty(), "walking out of the cloud avoids it")
	# Static paralyses attackers at contact, not ranged ones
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


# --- Moltres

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
	# Counterplay: wait out the burn, or dodge Fire Spin
	_steps(sim, 3.5)
	sim.drain_events()
	_check(not en.has_status("burn"), "the burn ran out")
	sim.apply_hit(me, en, "canon_air_slash")
	_check(_procs(sim.drain_events(), "fan_the_flames", me.id).is_empty(), "no burn again: no bonus")
	# Flame Body ignites attackers at contact, not ranged ones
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


# --- Dratini, Dragonair and Dragonite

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
	# Dragon Breath wraps a paralysed target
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
	# Counterplay: wait until the Agility window ends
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
	# Counterplay: take away its full HP first
	var s2 = _duel("dratini", 3, "charmander", Vector2(240, 420), Vector2(240, 330))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	m2.hp = int(m2.max_hp * 0.8)
	s2.apply_hit(e2, m2, "scratch")
	_check(_procs(s2.drain_events(), "multiscale", m2.id).is_empty() and m2.shield_time_left <= 0.0, "chipped below 85%: Multiscale is off")
	# A fast dash plus a faster Dragon Claw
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


# --- Mewtwo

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
	# Counterplay: close in or dodge between hits and the psychic energy fades
	var s2 = _duel("mewtwo", 1, "charmander", Vector2(240, 460), Vector2(240, 260))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.apply_hit(m2, e2, "canon_psyshock")
	_steps(s2, 0.6)
	s2.apply_hit(m2, e2, "canon_psyshock")
	_steps(s2, 4.2)
	_check(m2.counter("psy") == 0, "stored psy power fades after a 4-second gap")
	# Barrier: opens only for heavy windups and has a long cooldown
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


# --- Mew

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
	# Playful blink: dodges only heavy windups
	var s2 = _duel("mew", 1, "charmander", Vector2(240, 400), Vector2(240, 300))
	var m2 = s2.get_active_unit("player")
	var e2 = s2.get_active_unit("opponent")
	s2.identity.on_windup(s2, e2, "t_weak")
	_check(_procs(s2.drain_events(), "playful_dodge", m2.id).is_empty(), "quick weak moves can't be dodged")
	var pos0: Vector2 = m2.position
	_with_speed(m2, func(): s2.identity.on_windup(s2, e2, "t_big"))
	evs = s2.drain_events()
	_check(_procs(evs, "playful_dodge", m2.id).size() == 1 and _find(evs, "blink", {"unit_id": m2.id}).size() == 1 and m2.position.distance_to(pos0) > 40.0, "teleports aside from a big wind-up")
	# 2v2: shields an ally in danger; leaving the aura or drawing the ally away counters it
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


# --- Seeded battles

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
