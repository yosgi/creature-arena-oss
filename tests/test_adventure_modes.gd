extends SceneTree

const Index := preload("res://scripts/progress/content_index.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Progress := preload("res://scripts/progress/progress_service.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")

var content = Index.load_default()
var config = Config.load_default()
var failures := 0


func _initialize() -> void:
	_check(content.adventure_roster.size() >= 6, "the Adventure list can field both teams")
	_check(content.adventure_families_from(content.families).size() == content.adventure_roster.size(), "all Adventure entries are unique playable routes")
	_check(config.section("creatures").keys().size() > content.adventure_roster.size(), "full roster includes further families")
	_test_adventure_content()
	_test_adventure_loadouts()
	_test_final_form_balance()
	_test_move_gallery_coverage()
	_test_active_evasion()
	_test_defensive_followups()
	_test_movement_reactions()
	_test_ready_adventure_attacks()
	_test_area_evasion()
	_test_saved_teams()
	if failures == 0:
		print("PASS test_adventure_modes")
	quit(failures)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _test_adventure_content() -> void:
	var data: Dictionary = PveRules.load_data()["data"]
	var foes := {}
	for difficulty in PveRules.DIFFICULTIES:
		# Legendaries have a low selection weight, so cover the whole hard pool.
		for seed in (2200 if difficulty == "hard" else 100):
			var encounter := PveRules.pick(data, difficulty, "solo", seed)
			if encounter.is_empty():
				_check(false, "adventure can build every encounter")
				break
			for family in encounter["solo"]["team"]:
				foes[family] = true
	_check(foes.size() == content.adventure_roster.size() and content.adventure_families_from(foes.keys()).size() == foes.size(),
		"all curated routes appear across adventure difficulties (got %s)" % foes.size())
	var catalog := CoopCatalog.new()
	_check(catalog.load_default(), "the production co-op catalog starts with the curated roster: %s" % catalog.error)
	_check(not catalog.validate_team(["pikachu", "sandshrew", "abra"])["ok"], "co-op rejects a catalog-only pick")
	for difficulty in PveRules.DIFFICULTIES:
		for seed in 30:
			var encounter := catalog.pick_encounter(difficulty, seed)
			_check(not encounter.is_empty(), "co-op can field two teams at %s" % difficulty)
			for seat in encounter.get("bots", []):
				var roster: Array = seat["roster"]
				_check(content.adventure_families_from(roster) == roster, "co-op opponents only use curated routes")
	var eggs: Dictionary = EggRules.available_by_tier({}, content)
	var unlockable := {}
	for family in content.starter_families:
		unlockable[family] = true
	for tier in eggs:
		for family in eggs[tier]:
			unlockable[family] = true
	_check(unlockable.size() == content.adventure_roster.size() and content.adventure_families_from(unlockable.keys()).size() == unlockable.size(),
		"starters and all current egg tiers unlock exactly the adventure roster")
	var adventure = config.for_adventure()
	var profiles: Dictionary = adventure.section("attack_patterns")
	var kinds := {}
	var beam_routes := {}
	for family in content.adventure_roster:
		var forms: Array = content.forms_of_family(family)
		var opening := BattleUnit.new()
		opening.setup("opening", "player", 0, family, adventure.creature(family))
		var opening_move: Dictionary = adventure.move(opening.move_ids[2])
		_check(profiles.has(forms[0]) or opening_move["kind"] in ["status", "protect"],
			"opening form has an authored attack or defensive skill: %s" % family)
		for form in forms:
			for profile in profiles.get(form, {}).values():
				kinds[profile["kind"]] = true
				if profile["kind"] == "beam":
					beam_routes[family] = true
	_check(beam_routes.size() >= 10, "at least ten adventure routes can answer a beam")
	for kind in ["fan", "homing", "ricochet", "fork", "wave", "beam", "bomb", "combo", "spin", "ward"]:
		_check(kinds.has(kind), "adventure keeps combat pattern: %s" % kind)


func _test_move_gallery_coverage() -> void:
	var gallery: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/cloudflare/move-gallery/moves.json"))
	_check(gallery is Array, "the move gallery has a valid manifest")
	if not gallery is Array:
		return
	var entries := {}
	for form in gallery:
		_check(not entries.has(form["id"]), "the move gallery lists each form once: %s" % form["id"])
		entries[form["id"]] = form["moves"]
	var adventure = config.for_adventure()
	var final_forms := {}
	for family in content.adventure_roster:
		var creature: Dictionary = adventure.creature(family)
		var unit := BattleUnit.new()
		unit.setup("gallery", "player", 0, family, creature)
		unit.apply_stage(creature, BattleUnit.max_stage_of(creature))
		final_forms[unit.form_id] = true
		var expected := Array(unit.move_ids)
		if not unit.signature_move_id.is_empty():
			expected.push_front(unit.signature_move_id)
		var clips: Array = entries.get(unit.form_id, [])
		var playable := clips.filter(func(clip: Dictionary) -> bool: return String(clip.get("scenario", "")).is_empty())
		_check(playable.map(func(clip: Dictionary) -> String: return clip["id"]) == expected,
			"the move gallery has the playable moves for %s" % unit.form_id)
		var examples := {}
		for clip in clips:
			if clip.has("effect_id"):
				var case_id: String = clip["id"]
				_check(clip.get("effect_id", "") in expected and not examples.has(case_id),
					"the gallery example %s is unique and demonstrates a playable move" % case_id)
				examples[case_id] = true
	_check(entries.size() == final_forms.size(), "the move gallery only includes final forms of released Adventure routes")


func _test_final_form_balance() -> void:
	var adventure = config.for_adventure()
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Config.ADVENTURE_MOVES_PATH))
	var balance: Dictionary = doc["final_form_balance"]
	var matched := {}
	for family in content.adventure_roster:
		var original: Dictionary = config.creature(family)
		var final_stage := BattleUnit.max_stage_of(original)
		for stage in range(1, final_stage + 1):
			var previous := BattleUnit.stage_entry(original, stage)
			var actual := BattleUnit.stage_entry(adventure.creature(family), stage)
			var form := String(previous["form_id"])
			var adjustment: Dictionary = balance.get(form, {}) if stage == final_stage else {}
			if not adjustment.is_empty():
				matched[form] = true
			for stat in ["attack_mult", "hp_mult"]:
				var expected := float(previous.get(stat, 1.0)) * float(adjustment.get(stat, 1.0))
				_check(is_equal_approx(float(actual.get(stat, 1.0)), expected), "%s applies its final-form balance only at the final stage" % form)
	_check(not matched.is_empty() and matched.size() == balance.size(), "each balance entry names a released final form")


func _test_adventure_loadouts() -> void:
	var adventure = config.for_adventure()
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Config.ADVENTURE_MOVES_PATH))
	var tuning: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Config.ADVENTURE_ULTIMATES_PATH))
	var counted := {}
	for family in content.adventure_roster:
		var u := BattleUnit.new()
		var ordinary := BattleUnit.new()
		var creature: Dictionary = adventure.creature(family)
		var base_creature: Dictionary = config.creature(family)
		u.setup("adventure", "player", 0, family, creature)
		ordinary.setup("ordinary", "player", 0, family, base_creature)
		var forms: Array = content.forms_of_family(family)
		var route: Dictionary = doc["routes"][family]
		for i in forms.size():
			u.apply_stage(creature, i + 1)
			ordinary.apply_stage(base_creature, i + 1)
			var form: String = forms[i]
			var expected: String = route.get("forms", {}).get(form, route["move"])
			var replacements: Dictionary = doc.get("replacements", {}).get(form, {})
			var expected_regular := []
			for original in ordinary.move_ids:
				var replacement := String(replacements.get(original, original))
				expected_regular.append(replacement)
				if replacement != original:
					_check(config.move(replacement).is_empty() and Loc.has_key("move." + replacement + ".desc"),
						"%s has a localized Adventure-only replacement" % form)
					counted[replacement] = true
			var valid := u.move_ids.size() == 3 and u.move_ids.slice(0, 2) == expected_regular and u.move_ids[2] == expected
			if form == "ditto":
				valid = u.move_ids == [expected, ordinary.move_ids[0], ordinary.move_ids[1]]
			_check(valid, "%s equips all three adventure moves in the expected slots" % form)
			var expected_signature: String = ordinary.signature_move_id
			if tuning.get("signatures", {}).has(form):
				expected_signature = tuning["signatures"][form]
			elif tuning.get("form_signatures", {}).has(form):
				expected_signature = expected_signature.get_slice("@", 0) + "@" + form
			_check(u.signature_move_id == expected_signature and u.partner_skill_id == ordinary.partner_skill_id,
				"%s has its adventure ultimate and the original partner move" % form)
			var move: Dictionary = adventure.move(expected)
			var pattern: Dictionary = doc["regular_overrides"].get(form, {}).get(expected, {}).get("pattern", doc["moves"][expected].get("pattern", {}))
			_check(not move.is_empty() and config.move(expected).is_empty() and Loc.has_key("move." + expected + ".desc"),
				"%s has a mode-specific move definition and description" % form)
			_check(adventure.attack_pattern(form, expected) == pattern, "%s has its authored attack geometry" % form)
			var status := String(move.get("status", ""))
			_check(status == "" or not adventure.status_def(status).is_empty(), "valid status for %s" % expected)
			counted[expected] = true
	_check(doc["routes"].size() == content.adventure_roster.size() and counted.size() == doc["moves"].size(),
		"adventure move data covers exactly the playable routes and includes no unused moves")
	_check(adventure.creature("venonat") == config.creature("venonat"), "non-adventure routes keep their original loadout")


func _test_active_evasion() -> void:
	var adventure = config.for_adventure()
	for family in ["gastly", "suicune"]:
		for rooted in [false, true]:
			var sim = BattleSim.new(adventure, 17, {}, {"mode": "1v1", "seats": [
				{"side": "player", "roster": [family]},
				{"side": "opponent", "roster": ["pikachu"]},
			]})
			var dodger = sim.get_active_unit("player")
			var shooter = sim.get_active_unit("opponent")
			dodger.position = Vector2(150, 250)
			shooter.position = Vector2(230 if family == "gastly" else 250, 250)
			shooter.action_cooldown = 5.0
			sim.set_tactics("opponent", false)
			dodger.state = "idle"
			shooter.state = "idle"
			if rooted:
				sim.apply_status(dodger, "rooted", 1.2, shooter.id)
			var mid: String = dodger.move_ids[2]
			var shot_id: String = shooter.move_ids[0]
			var shot: Dictionary = config.move(shot_id).duplicate()
			shot["range"] = 230
			shot["projectile_speed"] = 220
			sim._launch_projectile(shooter, dodger.position, Vector2.ZERO, dodger.id, shot_id, shot)
			var cast := false
			var moved := false
			var missed := false
			var movement := "blink" if family == "gastly" else "knockback"
			for i in 32:
				sim.step()
				for event in sim.drain_events():
					cast = cast or (event["type"] == "skill_used" and event.get("move_id") == mid)
					moved = moved or (event["type"] == movement and event.get("unit_id") == dodger.id)
					missed = missed or event["type"] == "projectile_dodged"
			_check(cast != rooted and moved != rooted, "%s moves to evade only when mobile" % family)
			_check(rooted or missed, "%s evades the shot and reports it at the origin" % family)


func _exchange_duel(adventure, family: String, stage: int, opponent: String, distance: float):
	var sim = BattleSim.new(adventure, 71, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [family], "start_stage": stage},
		{"side": "opponent", "roster": [opponent]},
	]})
	sim.set_tactics("opponent", false)
	var player = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	player.position = Vector2(150, 250)
	enemy.position = player.position + Vector2.RIGHT * distance
	player.facing = Vector2.RIGHT
	enemy.facing = Vector2.LEFT
	player.state = "idle"
	enemy.state = "idle"
	enemy.action_cooldown = 5.0
	sim.drain_events()
	return sim


func _test_defensive_followups() -> void:
	var adventure = config.for_adventure()
	for distance in [91.0, 167.0]:
		var sim = _exchange_duel(adventure, "scizor", 2, "pikachu", distance)
		var player = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		sim.apply_status(enemy, "rooted", 1.8, player.id)
		var shot_id: String = enemy.move_ids[0]
		var shot: Dictionary = config.move(shot_id).duplicate()
		shot["range"] = 210
		shot["projectile_speed"] = 260
		sim._launch_projectile(enemy, player.position, Vector2.ZERO, player.id, shot_id, shot)
		# Sample the defense when the same shot reaches the blade's response range.
		while Vector2(sim.projectiles[0]["position"]).distance_to(player.position) > 82.0:
			sim._update_projectiles()
		var cut := false
		var reply := false
		for i in 34:
			sim.step()
			for event in sim.drain_events():
				if event.get("move_id", "") == "adventure_steel_reply" and event["type"] == "projectile_cut":
					cut = true
				if event.get("reason", "") == "cut" and event["type"] == "attack_started":
					reply = cut and event["move_id"] == "johto_scizor_fury_cutter" and event["target_id"] == enemy.id
		_check(cut, "Steel Reply actually cuts the incoming shot at distance %s" % distance)
		_check(reply == (distance < 100.0), "Fury Cutter follows a real parry only within chasing distance")

	for cancel in [false, true]:
		var sim = _exchange_duel(adventure, "suicune", 1, "mewtwo", 175.0)
		var player = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		sim.apply_status(enemy, "rooted", 1.8, player.id)
		var mid := "canon_psyshock"
		var profile: Dictionary = adventure.attack_pattern(enemy.form_id, mid)
		var lane := AttackPatterns.beam_lane(sim, enemy, Vector2.LEFT, adventure.move(mid), profile)
		sim.queue_attack_pattern(enemy, mid, lane, profile, 0.40)
		var slid := false
		var reply := false
		for i in 34:
			if cancel and i == 5:
				sim.telegraphs.clear()
			sim.step()
			for event in sim.drain_events():
				if event.get("move_id", "") == "adventure_current_step" and event["type"] == "skill_used":
					slid = true
				if event.get("reason", "") == "sidestep" and event["type"] == "attack_started":
					reply = event["move_id"] == "johto_suicune_aurora_beam" and event["target_id"] == enemy.id
		_check(slid, "Suicune reacts to the incoming beam")
		_check(reply != cancel, "Suicune answers only after an actual beam passes its old position")


func _test_movement_reactions() -> void:
	var adventure = config.for_adventure()
	var examples := [
		["bulbasaur", 3, "totodile", 126.0, Vector2(-92, 0), "adventure_binding_vine", "intercept"],
		["pikachu", 3, "mew", 151.0, Vector2(0, 96), "adventure_volt_net", "strafe"],
	]
	for sample in examples:
		var sim = _exchange_duel(adventure, sample[0], sample[1], sample[2], sample[3])
		var player = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		var ai = sim._unit_ai
		var target: Dictionary = ai._target_info(sim, enemy.id)
		enemy.velocity = sample[4]
		var reacted: bool = ai._try_attack(sim, player, target)
		var expected := false
		for event in sim.drain_events():
			expected = expected or (event["type"] == "attack_started" and event["move_id"] == sample[5] and event.get("reason", "") == sample[6])
		_check(reacted and expected, "%s uses %s against the corresponding movement" % [sample[0], sample[5]])
		enemy.velocity = Vector2.ZERO
		_check(ai._control_opportunity(sim, player, enemy, adventure.move(sample[5])) == "",
			"%s sees no movement opportunity against a stationary opponent" % sample[0])


func _test_ready_adventure_attacks() -> void:
	var adventure = config.for_adventure()
	var sim = _exchange_duel(adventure, "pikachu", 3, "squirtle", 65.0)
	var player = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var ai = sim._unit_ai
	var target: Dictionary = ai._target_info(sim, enemy.id)
	var third := "adventure_volt_net"
	var basic: String = player.move_ids[0]
	var other: String = player.move_ids[1]
	enemy.hp = 1
	_check(ai._try_attack(sim, player, target) and player.current_move_id == third,
		"the ready third move is selected ahead of both standard attacks")
	var expected_cooldown: float = adventure.move_cooldown_seconds(adventure.move(third), player.speed)
	_check(expected_cooldown > 0.0 and is_equal_approx(player.move_cooldowns[third], expected_cooldown),
		"starting the third move spends its authored per-form cooldown")
	_check(ai._attack_choice(sim, player, target) == basic, "basic attack is next in priority while the third move cools down")
	player.move_cooldowns[basic] = 1.0
	_check(ai._attack_choice(sim, player, target) == other, "the other attack is available when both higher priorities are cooling down")
	ai._tick_move_cooldowns(player, expected_cooldown)
	_check(ai._attack_choice(sim, player, target) == third, "the third move regains priority when its cooldown finishes")

	sim = _exchange_duel(adventure, "growlithe", 2, "squirtle", 65.0)
	player = sim.get_active_unit("player")
	sim.step()
	_check(player.current_move_id == "adventure_warning_bark", "a useful third-slot debuff precedes the basic attack and the standard buff")

	for sample in [["mew", 1, "adventure_mirror_petal"], ["psyduck", 2, "adventure_stream_wedge"]]:
		sim = _exchange_duel(adventure, sample[0], sample[1], "pikachu", 120.0)
		player = sim.get_active_unit("player")
		enemy = sim.get_active_unit("opponent")
		ai = sim._unit_ai
		var reach := AttackPatterns.reach(adventure.attack_pattern(player.form_id, sample[2]), adventure.move(sample[2]))
		enemy.position = player.position + Vector2.RIGHT * (reach + player.radius + enemy.radius + 17.0)
		sim.apply_status(enemy, "rooted", 2.0, player.id)
		for mid in player.move_ids:
			if mid != sample[2]:
				player.move_cooldowns[mid] = 1.0
		var start: Vector2 = player.position
		var cast := false
		for i in 28:
			sim.step()
			for event in sim.drain_events():
				if event["type"] == "attack_started" and event["unit_id"] == player.id and event["move_id"] == sample[2]:
					cast = true
		_check(cast and player.position.distance_to(start) > 10.0, "%s steps into range before releasing its adventure move" % sample[0])


func _test_area_evasion() -> void:
	var adventure = config.for_adventure()
	var sim = _exchange_duel(adventure, "sentret", 2, "larvitar", 128.0)
	var dodger = sim.get_active_unit("player")
	var caster = sim.get_active_unit("opponent")
	var mid := "adventure_shale_shrapnel"
	var profile: Dictionary = adventure.attack_pattern(caster.form_id, mid)
	var center: Vector2 = dodger.position - Vector2.RIGHT * 28.0
	var warning := {"shape": "circle", "center": center, "origin": caster.position, "radius": profile["radius"]}
	sim.queue_attack_pattern(caster, mid, warning, profile, 0.39)
	var used := false
	var hp: int = dodger.hp
	for i in 14:
		sim.step()
		for event in sim.drain_events():
			used = used or (event["type"] == "skill_used" and event.get("move_id", "") == "adventure_lookout_swerve")
	_check(used and dodger.position.distance_to(center) > float(profile["radius"]) + dodger.radius and dodger.hp == hp,
		"Furret uses its sidestep to escape an actual area strike before impact")


func _test_saved_teams() -> void:
	var legacy := ["rattata", "venonat", "pidgey"]
	var migrated := SaveStore.sanitize({"unlocked": legacy, "team": legacy}, content)
	_check(migrated["online_team"] == legacy, "legacy online selections stay in the save")
	_check(migrated["team"] == legacy, "legacy saved roster survives migration")
	for family in legacy:
		_check(migrated["unlocked"].has(family), "legacy family stays unlocked")
	_check(SaveStore.sanitize(migrated, content) == migrated, "save migration is idempotent")
	var old_egg := {
		"egg_id": "bc".repeat(16), "seq": 0, "source_reward_id": "stage:starter_bonus_0:first_clear",
		"tier": content.tier_of_family("caterpie"), "family_id": "caterpie", "commemorative": false,
	}
	var partial := SaveStore.sanitize({"unlocked": ["bulbasaur"], "team": ["bulbasaur"], "eggs": [old_egg]}, content)
	_check(partial["eggs"].size() == 1 and partial["eggs"][0]["family_id"] == "caterpie", "older starter eggs stay in the bag")
	var starter_routes: Array = partial["unlocked"].duplicate()
	for egg in partial["eggs"]:
		starter_routes.append(egg["family_id"])
	_check(content.adventure_families_from(starter_routes).size() >= 3, "an old starter save can finish onboarding after hatching a preserved egg")
	var svc = Progress.new(Backends.MemoryBackend.new())
	svc.load_progress()
	svc._commit(func(doc: Dictionary) -> Dictionary:
		doc["unlocked"] = legacy.duplicate()
		doc["team"] = legacy.duplicate()
		doc["online_team"] = legacy.duplicate()
		return {})
	_check(svc.set_team(legacy)["error"] == "outside_adventure", "adventure rejects unrestricted team")
	_check(svc.set_online_team(legacy)["error"] == "outside_adventure", "online rejects catalog-only routes")
	var playable: Array = svc.get_online_team()
	_check(playable.size() == 3 and content.adventure_families_from(playable) == playable and svc.data()["online_team"] == legacy,
		"the active online team uses the playable list while old selections remain saved")
	var begin: Dictionary = svc.begin_pve("normal")
	_check(begin["ok"] and content.adventure_families_from(begin["player_team"]).size() == 3,
		"old save starts adventure with the migrated party")
	var encounter: Dictionary = begin.get("encounter", {}).duplicate(true)
	if encounter.has("solo"):
		encounter["solo"]["team"] = legacy.duplicate()
		svc._commit(func(doc: Dictionary) -> Dictionary:
			doc["active_run"]["encounter_json"] = JSON.stringify(encounter)
			return {})
		svc._encounter_cache.clear()
		var resumed: Dictionary = svc.begin_pve("normal")
		_check(resumed["ok"] and resumed["run_id"] == begin["run_id"]
			and content.adventure_families_from(resumed["encounter"]["solo"]["team"]).size() == 3,
			"legacy encounter is rebuilt in the same run")
		var solo := SoloSession.new(config)
		solo.setup_pve(svc, resumed)
		solo.start()
		_check(solo.sim != null and solo.sim.match_issues.is_empty(), "saved solo adventure starts with the expanded configuration")
		if solo.sim != null:
			for fighter in solo.sim.units.values():
				_check(fighter.move_ids.size() == 3, "%s gets a third slot in the real adventure session" % fighter.id)
