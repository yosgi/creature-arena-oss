extends SceneTree

# Egg hatching rules (docs/egg_hatching_progression.md, section 6; test_eggs_ui covers the screens):
# three wins at any difficulty give one egg whose rarity depends on their quality; no win is
# rewarded twice, whatever is repeated, reloaded or retried; pools, pity and memorial eggs; hatching
# timers that survive clock changes, reloads and exports; upgrades of old saves; co-op settlement.
# Invariant: rewarded wins = 3 x eggs from wins + egg_marks, and pending_win_quality has egg_marks
# entries. StubRules replaces PveRules. No engine error or warning may appear.

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")


# Stand-in for PveRules with the same static interface
class StubRules extends RefCounted:
	static func load_data(_path: String = "") -> Dictionary:
		return {"ok": false, "data": {}, "issues": ["stub"]}

	static func run_seed(player_id: String, seq: int) -> int:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(("pve:%s:%d" % [player_id, seq]).to_utf8_buffer())
		var d := ctx.finish()
		var v := 0
		for i in 8:
			v = (v << 8) | int(d[i])
		return v & 0x7fffffffffffffff

	static func pick(data: Dictionary, difficulty: String, _mode: String, seed: int, avoid_template_id: String = "") -> Dictionary:
		var pool: Array = []
		for t in data.get("templates", []):
			if str(t.get("difficulty", "")) == difficulty:
				pool.append(t)
		if pool.size() > 1 and avoid_template_id != "":
			var kept: Array = []
			for t in pool:
				if str(t["id"]) != avoid_template_id:
					kept.append(t)
			pool = kept
		if pool.is_empty():
			return {}
		var t: Dictionary = pool[seed % pool.size()]
		return {"template_id": str(t["id"]), "difficulty": difficulty, "npc_name_key": "progress.npc.lass", "terrain": "", "quality": EggRules.quality_of(difficulty),
			"solo": {"team": (t["team"] as Array).duplicate(), "profile": "default", "tactics_enabled": true, "seat_bonus": {}}, "coop": []}


class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"
	var winner := "player"


class FakeLocks extends RefCounted:
	var holder := ""
	var queue: Array = []

	func acquire(tab: String) -> void:
		if holder == "":
			holder = tab
		elif holder != tab and not queue.has(tab):
			queue.append(tab)

	func close(tab: String) -> void:
		queue.erase(tab)
		if holder == tab:
			holder = str(queue.pop_front()) if not queue.is_empty() else ""


class FakeLock extends RefCounted:
	var browser: FakeLocks
	var tab := ""
	var started := false

	func _init(p_browser: FakeLocks, p_tab: String) -> void:
		browser = p_browser
		tab = p_tab

	func start() -> void:
		if not started:
			started = true
			browser.acquire(tab)

	func state() -> String:
		if not started:
			return "pending"
		return "writer" if browser.holder == tab else "waiting"

	func is_soft() -> bool:
		return false


const ENCOUNTERS := {"templates": [
	{"id": "e1", "difficulty": "easy", "team": ["caterpie", "weedle", "paras"]},
	{"id": "e2", "difficulty": "easy", "team": ["pidgey", "spearow", "rattata"]},
	{"id": "n1", "difficulty": "normal", "team": ["psyduck", "poliwag", "tentacool"]},
	{"id": "n2", "difficulty": "normal", "team": ["vulpix", "growlithe", "ponyta"]},
	{"id": "h1", "difficulty": "hard", "team": ["gastly", "abra", "drowzee"]},
	{"id": "h2", "difficulty": "hard", "team": ["onix", "machop", "geodude"]},
]}

var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0
var now := 0  # injected UTC clock (Unix seconds)
var tick_ms := 0  # injected monotonic clock (ms)
var content = null
var _sims: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	Loc.set_locale("en")
	content = ContentIndex.load_default()
	now = _unix("2026-10-20T10:00:00Z")
	_test_content_and_pools()
	_test_pve_marks()
	_test_quality_odds()
	_test_resume_and_reload()
	_test_draw_rules()
	_test_instant_hatch()
	_test_export_import_and_bag()
	_test_legacy_upgrade()
	_test_coop()
	_test_multitab()
	_test_storage_failures()
	_test_unsettled_guard()
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_eggs: %d checks" % checks)
		quit(0)
	else:
		printerr("test_eggs: %d/%d failed" % [failures.size(), checks])
		quit(1)


static func _unix(iso: String) -> int:
	return EggRules.unix_of(iso)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _clock() -> int:
	return now


func _ticks() -> int:
	return tick_ms


func _service(mem = null, p_lock = null):
	var backend = mem if mem != null else Backends.MemoryBackend.new()
	var svc = ProgressService.new(backend, content, _clock, _next_id, p_lock)
	svc.ticks = _ticks
	svc.pve_rules = StubRules
	svc.pve_data = ENCOUNTERS.duplicate(true)
	svc.accepted_sim_scripts.append(OutcomeSim)
	svc.load_progress()
	# Most progression cases exercise an established three-member save. New-player onboarding is covered separately.
	if svc.unlocked_families().is_empty():
		svc._commit(func(doc: Dictionary) -> Dictionary:
			doc["unlocked"] = Array(content.starter_families)
			doc["team"] = Array(content.starter_families)
			doc["online_team"] = Array(content.starter_families)
			return {})
	return svc


func _sim(svc, run_id: String, team: String = "A") -> OutcomeSim:
	var sim := OutcomeSim.new()
	sim.winner_team = team
	sim.winner = "player" if team == "A" else "opponent"
	_sims.append(sim)
	svc.bind_battle(run_id, sim)
	return sim


# Plays one match that ends in favour of team and settles it. The result includes run_id.
func _play(svc, difficulty: String, team: String = "A") -> Dictionary:
	var b: Dictionary = svc.begin_pve(difficulty)
	if not bool(b.get("ok", false)):
		return {"ok": false, "error": b.get("error", ""), "mark_gained": false, "egg": {}, "run_id": ""}
	var r: Dictionary = svc.settle_pve(str(b["run_id"]), _sim(svc, str(b["run_id"]), team))
	r["run_id"] = str(b["run_id"])
	return r


func _eggs(svc) -> Array:
	return svc.data()["eggs"]


# Eggs earned by wins, without eggs a test put in directly.
static func _win_eggs(doc: Dictionary) -> int:
	var n := 0
	for e in doc["eggs"]:
		if EggRules.is_win_source(str((e as Dictionary)["source_reward_id"])):
			n += 1
	return n


# Rewarded wins = 3 x eggs from wins + marks, one pending quality per mark, unique egg ids.
static func _invariant(doc: Dictionary, wins: int) -> bool:
	var ids := {}
	for e in doc["eggs"]:
		ids[str((e as Dictionary)["egg_id"])] = true
	return wins == 3 * _win_eggs(doc) + int(doc["egg_marks"]) and (doc["pending_win_quality"] as Array).size() == int(doc["egg_marks"]) and ids.size() == (doc["eggs"] as Array).size()


static func _stat_wins(doc: Dictionary) -> int:
	var n := 0
	for d in doc["pve_stats"]:
		n += int(doc["pve_stats"][d]["wins"])
	return n


# --- Content and pools

func _test_content_and_pools() -> void:
	_check(content.validate().is_empty(), "content validates: %s" % [content.validate()])
	_check(content.starter_families.slice(0, 3) == ["bulbasaur", "charmander", "squirtle"], "starters are Bulbasaur / Charmander / Squirtle (%s)" % [content.starter_families])
	var counted := {}
	for tier in content.egg_tier_order:
		for fam in content.egg_tier_families(tier):
			counted[str(fam)] = int(counted.get(str(fam), 0)) + 1
	var non_starters := 0
	var exactly_one := true
	for fam in content.families:
		if content.starter_families.has(fam):
			_check(not counted.has(fam), "starter %s not in any egg pool" % fam)
			continue
		non_starters += 1
		if int(counted.get(fam, 0)) != 1:
			exactly_one = false
	_check(exactly_one and counted.size() == non_starters, "each of the %d non-starter families is in exactly one pool (%d)" % [non_starters, counted.size()])
	_check(is_equal_approx(content.egg_tier_weight("common"), 0.70) and is_equal_approx(content.egg_tier_weight("uncommon"), 0.25) and is_equal_approx(content.egg_tier_weight("rare"), 0.05) and content.egg_tier_weight("legendary") == 0.01, "base weights 70 / 25 / 5 / legendary 1")
	_check(content.egg_tier_hatch_sec("common") == 3600 and content.egg_tier_hatch_sec("uncommon") == 7200 and content.egg_tier_hatch_sec("rare") == 14400 and content.commemorative_hatch_sec == 3600, "hatch 1 h / 2 h / 4 h, keepsake 1 h")
	_check(content.rare_pity == 10 and content.egg_empty_cycle == ["rare", "uncommon", "common", "legendary"], "pity 10, empty-pool cycle covers all tiers")
	_check(content.egg_quality_weights.size() == 4 and is_equal_approx(float(content.quality_tier_weights(6)["rare"]), 0.20), "quality_weights table loaded from egg_pools.json")


# --- Random challenge marks

func _test_pve_marks() -> void:
	var svc = _service()
	_check(svc.egg_marks() == 0 and _eggs(svc).is_empty() and svc.data()["unlocked"] == Array(content.starter_families), "new save: 0 marks, no eggs, 3 starters")
	for d in ["easy", "normal", "hard"]:
		var b: Dictionary = svc.begin_pve(d)
		_check(bool(b["ok"]) and (b["encounter"]["solo"]["team"] as Array).size() == 3, "new save can start %s directly (no stages / dailies)" % d)
	svc.abandon_pve()
	_check(svc.egg_marks() == 0 and int(svc.pve_stats()["easy"]["abandons"]) == 1 and int(svc.pve_stats()["normal"]["abandons"]) == 1 and int(svc.pve_stats()["hard"]["abandons"]) == 1, "abandons give no mark")
	var r1: Dictionary = _play(svc, "easy")
	_check(bool(r1["ok"]) and bool(r1["mark_gained"]) and int(r1["egg_marks"]) == 1 and (r1["egg"] as Dictionary).is_empty() and r1["pending_quality"] == [0], "easy win: +1 mark (%s)" % [r1])
	var loss: Dictionary = _play(svc, "hard", "B")
	_check(loss["ok"] and not loss["won"] and loss["mark_gained"] and svc.egg_marks() == 2
		and loss["pending_quality"] == [0, 0], "loss grants one base-quality mark")
	var seen_runs := {r1["run_id"]: true, loss["run_id"]: true}
	var r3: Dictionary = _play(svc, "hard")
	var egg: Dictionary = r3["egg"]
	_check(bool(r3["mark_gained"]) and int(r3["egg_marks"]) == 0 and not egg.is_empty() and _eggs(svc).size() == 1 and (svc.pending_win_quality()).is_empty(), "third completed battle → exactly 1 egg, marks and quality reset (%s)" % [r3])
	_check(not egg.has("family_id") and str(egg["tier"]) in ["common", "uncommon", "rare", "legendary"] and int(egg["duration_sec"]) == content.egg_tier_hatch_sec(str(egg["tier"])) and str(egg["source_reward_id"]) == "pve:" + str(r3["run_id"]), "egg shows tier / time and its pve source, never the family before hatching")
	_check(int(svc.data()["egg_awards_count"]) == 1 and _invariant(svc.data(), 3), "award count and invariant after the first egg")
	_check(not seen_runs.has(r3["run_id"]), "every battle has a new run id")
	# Nine more wins at mixed difficulties: 4 eggs and 0 marks
	var wins := 3
	var order := ["normal", "easy", "hard", "hard", "easy", "normal", "easy", "easy", "hard"]
	for d in order:
		var r: Dictionary = _play(svc, d)
		wins += 1
		_check(bool(r["mark_gained"]) and _invariant(svc.data(), wins), "win %d (%s): invariant holds" % [wins, d])
	_check(_eggs(svc).size() == 4 and svc.egg_marks() == 0, "12 wins → 4 eggs, 0 marks")
	var fams := {}
	for e in _eggs(svc):
		fams[str((e as Dictionary)["family_id"])] = true
	_check(fams.size() == 4, "4 eggs are 4 different families")
	_check(_stat_wins(svc.data()) == 11 and int(svc.pve_stats()["hard"]["losses"]) == 1, "stats: 11 wins, 1 loss")
	# Progress survives a reload
	var fresh = _service(svc.store.backend)
	_check(_eggs(fresh).size() == 4 and fresh.egg_marks() == 0 and _invariant(fresh.data(), 12), "progress survives refresh")


# For one player and egg number the rarity depends only on the summed quality; higher difficulty
# gives more rare eggs.
func _test_quality_odds() -> void:
	var base := {"unlocked": content.starter_families.duplicate(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}
	var rare := {0: 0, 3: 0, 6: 0}
	var common := {0: 0, 3: 0, 6: 0}
	for i in 3000:
		var doc: Dictionary = base.duplicate(true)
		doc["player_id"] = "%032x" % (50000 + i)
		var u: float = EggRules.rng_for(str(doc["player_id"]), 0).next_unit()
		for q in [0, 3, 6]:
			var tier: String = str(EggRules.draw_egg(doc, content, "pve:%032x" % 1, "", q)["egg"]["tier"])
			if i < 3:
				_check(tier == EggRules._weighted_tier(content, u, content.quality_tier_weights(q)), "draw %d at sum %d uses the quality row" % [i, q])
			if tier == "rare":
				rare[q] = int(rare[q]) + 1
			elif tier == "common":
				common[q] = int(common[q]) + 1
	_check(int(rare[0]) < int(rare[3]) and int(rare[3]) < int(rare[6]) and int(common[0]) > int(common[6]), "higher quality → more rare, fewer common eggs (rare %s, common %s)" % [rare, common])
	_check(absf(float(rare[0]) / 3000.0 - 0.05) < 0.02 and absf(float(rare[6]) / 3000.0 - 0.20) < 0.03, "rare rate ≈ 5 %% at sum 0 and ≈ 20 %% at sum 6 (%s)" % [rare])
	# In the service: three hard wins draw deterministically with a quality sum of 6
	var svc = _service()
	var encountered: Array = []
	var source := ""
	for i in 3:
		var run: Dictionary = svc.begin_pve("hard")
		for family in run["encounter"]["solo"]["team"]:
			if content.tier_of_family(family) != "" and not encountered.has(family):
				encountered.append(family)
		source = EggRules.pve_source(run["run_id"])
		svc.settle_pve(run["run_id"], _sim(svc, run["run_id"]))
	var expect: Dictionary = EggRules.draw_egg({"player_id": svc.data()["player_id"], "unlocked": svc.unlocked_families(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, content, source, "", 6, encountered)
	var got: Dictionary = _eggs(svc)[0]
	_check(str(got["tier"]) == str(expect["egg"]["tier"]) and str(got["family_id"]) == str(expect["egg"]["family_id"]) and str(got["egg_id"]) == str(expect["egg"]["egg_id"]), "3 hard wins → egg drawn with quality sum 6 (deterministic)")
	# Pity comes before quality: the 10th egg is always rare
	var p: Dictionary = base.duplicate(true)
	p["player_id"] = "ab".repeat(16)
	p["rare_drought"] = 9
	_check(str(EggRules.draw_egg(p, content, "", "", 0)["egg"]["tier"]) == "rare", "pity still forces rare at sum 0")
	# The award_win transaction: the third win records its source, draws, clears the pending
	# quality, counts, applies pity
	var aw: Dictionary = base.duplicate(true)
	aw["player_id"] = "cd".repeat(16)
	aw["egg_marks"] = 0
	EggRules.award_win(aw, "pve:%032x" % 1, "normal", content, "2026-10-20T00:00:00Z")
	EggRules.award_win(aw, "coop:room-9", "hard", content, "2026-10-20T00:00:00Z")
	_check(aw["pending_win_quality"] == [1, 2] and int(aw["egg_marks"]) == 2 and aw["rewarded_run_ids"] == ["pve:%032x" % 1, "coop:room-9"], "award_win records source + quality per win")
	var third: Dictionary = EggRules.award_win(aw, "pve:%032x" % 2, "easy", content, "2026-10-20T00:00:00Z")
	var want: Dictionary = EggRules.draw_egg({"player_id": "cd".repeat(16), "unlocked": content.starter_families.duplicate(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, content, "", "", 3)
	_check(bool(third["gained"]) and int(aw["egg_marks"]) == 0 and (aw["pending_win_quality"] as Array).is_empty() and int(aw["egg_awards_count"]) == 1 and str((aw["eggs"] as Array)[0]["family_id"]) == str(want["egg"]["family_id"]), "third award_win: egg by sum 1 + 2 + 0 = 3, all in one call")
	var dup: Dictionary = EggRules.award_win(aw, "coop:room-9", "hard", content, "")
	_check(bool(dup["already"]) and (aw["rewarded_run_ids"] as Array).size() == 3 and int(aw["egg_marks"]) == 0, "same source never counts twice")


func _test_resume_and_reload() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_pve("normal")
	# After a reload the same difficulty resumes the same run id, seed and team, so reloading cannot
	# redraw
	for i in 3:
		var fresh = _service(mem)
		var again: Dictionary = fresh.begin_pve("normal")
		_check(bool(again["resumed"]) and str(again["run_id"]) == str(b["run_id"]) and int(again["seed"]) == int(b["seed"]) and again["encounter"] == b["encounter"], "reload %d: same run, seed and enemy" % i)
		svc = fresh
	# Winning after resuming counts once
	var r: Dictionary = svc.settle_pve(str(b["run_id"]), _sim(svc, str(b["run_id"])))
	_check(bool(r["mark_gained"]) and svc.egg_marks() == 1, "resumed run settles once")
	# The next match has a new run id and seed
	var nb: Dictionary = svc.begin_pve("normal")
	_check(str(nb["run_id"]) != str(b["run_id"]) and int(nb["seed"]) != int(b["seed"]) and not bool(nb["resumed"]), "next battle: new run id and seed")
	# Another difficulty abandons the previous match, which does not count
	var hb: Dictionary = svc.begin_pve("hard")
	_check(bool(hb["ok"]) and int(svc.pve_stats()["normal"]["abandons"]) == 1 and svc.egg_marks() == 1, "other difficulty abandons the previous run without a mark")
	var late: Dictionary = svc.settle_pve(str(nb["run_id"]), OutcomeSim.new())
	_check(not bool(late["ok"]) and svc.egg_marks() == 1, "abandoned run cannot be settled")


# --- Egg draw rules

func _doc(pid: String = "ab".repeat(16)) -> Dictionary:
	return {"player_id": pid, "unlocked": content.starter_families.duplicate(), "eggs": [], "claimed_egg_sources": [], "egg_marks": 0, "egg_awards_count": 0, "rare_drought": 0}


func _test_draw_rules() -> void:
	# One save and egg number always give the same result, also when replayed
	var d1 := _doc()
	var a: Dictionary = EggRules.draw_egg(d1, content, "pve:%032x" % 3, "2026-10-20T00:00:00Z")
	var b: Dictionary = EggRules.draw_egg(d1, content, "pve:%032x" % 3, "2026-10-20T00:00:00Z")
	_check(a == b, "same player + index → same egg")
	var rng := EggRules.rng_for(str(d1["player_id"]), 0)
	var expect_u := float(rng.next_u32()) / 4294967296.0
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("%s:0" % d1["player_id"]).to_utf8_buffer())
	var digest := ctx.finish()
	var manual: int = (int(digest[0]) << 24) | (int(digest[1]) << 16) | (int(digest[2]) << 8) | int(digest[3])
	_check(is_equal_approx(expect_u, float(manual) / 4294967296.0), "RNG = SHA-256(player_id:egg_awards_count)")
	var seq_a := _simulate("cd".repeat(16), 60, 3)
	var seq_b := _simulate("cd".repeat(16), 60, 3)
	_check(seq_a == seq_b, "full egg sequence reproducible")
	# Until everything is owned: each family once, then memorial eggs.
	var eligible: int = content.adventure_roster.size() - content.starter_families.size()
	var rare_count: int = content.adventure_families_from(content.egg_tier_families("rare")).size()
	for q in [0, 6]:
		for pid in ["01".repeat(16), "fe".repeat(16), "7a".repeat(16)]:
			var eggs := _simulate(pid, eligible + 10, q)
			var fams := {}
			var dup := false
			var drought := 0
			var max_drought := 0
			var rare_seen := 0
			for e in eggs:
				var egg: Dictionary = e
				if bool(egg["commemorative"]):
					continue
				if fams.has(egg["family_id"]):
					dup = true
				fams[egg["family_id"]] = true
				if str(egg["tier"]) in ["rare", "legendary"]:
					rare_seen += 1
					drought = 0
				elif rare_seen < rare_count:
					drought += 1
					max_drought = maxi(max_drought, drought)
			_check(fams.size() == eligible and not dup, "%s q%d: %d families, no duplicates" % [pid.substr(0, 4), q, eligible])
			_check(max_drought <= 9, "%s q%d: never more than 9 non-rare eggs while rare lines remain (max %d)" % [pid.substr(0, 4), q, max_drought])
			var last: Dictionary = eggs[eggs.size() - 1]
			_check(bool(last["commemorative"]) and str(last["family_id"]) == "" and str(last["tier"]) == "commemorative" and int(last["duration_sec"]) == 3600, "%s q%d: everything owned → keepsake egg" % [pid.substr(0, 4), q])
	# Pity: the 10th egg is rare, and the counter resets when the rare pool is empty
	var p := _doc()
	p["rare_drought"] = 9
	var forced: Dictionary = EggRules.draw_egg(p, content, "pve:%032x" % 4, "")
	_check(str((forced["egg"] as Dictionary)["tier"]) == "rare" and bool(forced["pity"]) and int(forced["drought_after"]) == 0, "10th egg after 9 non-rare is rare")
	var no_rare := _doc()
	no_rare["rare_drought"] = 9
	(no_rare["unlocked"] as Array).append_array(content.egg_tier_families("rare"))
	var nr: Dictionary = EggRules.draw_egg(no_rare, content, "pve:%032x" % 4, "")
	_check(str((nr["egg"] as Dictionary)["tier"]) != "rare" and int(nr["drought_after"]) == 0, "rare pool empty → pity reset, other pools unaffected")
	_check(EggRules.pity_remaining(no_rare, content) == -1 and EggRules.pity_remaining(p, content) == 1, "pity countdown: 'at most N' / done")
	# Empty pools pass on: common to rare, rare to legendary, legendary to common
	var cases := [["common", "legendary"], ["rare", "uncommon"], ["uncommon", "common"]]
	for c in cases:
		var empty_tier: String = c[0]
		var want: String = c[1]
		var found := false
		for seq in 400:
			var probe := _doc("%032x" % (seq + 1000))
			var u: float = EggRules.rng_for(str(probe["player_id"]), 0).next_unit()
			if EggRules._weighted_tier(content, u, content.quality_tier_weights(6)) != empty_tier:
				continue
			(probe["unlocked"] as Array).append_array(content.egg_tier_families(empty_tier))
			var drawn: Dictionary = EggRules.draw_egg(probe, content, "pve:%032x" % 5, "", 6)
			_check(str((drawn["egg"] as Dictionary)["tier"]) == want and not (probe["unlocked"] as Array).has(str((drawn["egg"] as Dictionary)["family_id"])), "drawn %s pool empty → %s (unowned family)" % [empty_tier, want])
			found = true
			break
		_check(found, "found a seed that draws %s" % empty_tier)
	# Owned means unlocked or waiting in an egg, so no family is drawn while its egg exists
	var pend := _doc()
	for fam in content.egg_tier_families("common"):
		if fam != "krabby":
			(pend["unlocked"] as Array).append(fam)
	pend["eggs"] = [{"egg_id": "0".repeat(32), "family_id": "krabby", "commemorative": false}]
	var avail: Dictionary = EggRules.available_by_tier(pend, content)
	_check((avail["common"] as Array).is_empty(), "families inside unhatched eggs count as owned")
	# Source id format
	_check(EggRules.is_source_id("pve:" + "a".repeat(32)) and EggRules.is_source_id("coop:room-1.b2") and EggRules.is_source_id("stage:stage_01:first_clear") and EggRules.is_source_id("daily:2026-10-01:2"), "pve / coop sources valid; old stage / daily kept as history")
	_check(not EggRules.is_source_id("pve:short") and not EggRules.is_source_id("coop:") and not EggRules.is_source_id("coop:bad id") and not EggRules.is_win_source("stage:stage_01:first_clear"), "malformed / legacy sources are not win sources")


# Draws n eggs, hatching each at once; q is the quality sum per egg.
func _simulate(pid: String, n: int, q: int) -> Array:
	var d := _doc(pid)
	var out: Array = []
	for i in n:
		var r: Dictionary = EggRules.draw_egg(d, content, "pve:%032x" % (i + 1), "2026-01-01T00:00:00Z", q)
		var egg: Dictionary = r["egg"]
		out.append(egg)
		d["egg_awards_count"] = int(d["egg_awards_count"]) + 1
		d["rare_drought"] = int(r["drought_after"])
		if not bool(egg["commemorative"]):
			(d["unlocked"] as Array).append(str(egg["family_id"]))
	return out


# --- Hatching and time

func _test_instant_hatch() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var ids := _give_eggs(svc, ["common", "uncommon", "rare"])
	_check(int(svc.egg_summary()["ready"]) == 3 and int(svc.bag()["total"]) == 3, "all awarded eggs are ready without a timer")
	for i in 3:
		var eid: String = str(ids[i])
		var public: Dictionary = EggRules.public_egg(EggRules.find_egg(svc.data(), eid), now)
		_check(bool(public["ready"]) and int(public["remaining_sec"]) == 0 and not public.has("family_id"), "egg is ready but still hides the Pokémon")
		var result: Dictionary = svc.hatch_egg(eid)
		_check(bool(result["ok"]) and bool(result["newly_unlocked"]) and svc.is_family_unlocked(str(result["family_id"])), "egg immediately unlocks its family")
		var rev: int = int(svc.data()["revision"])
		_check(bool(svc.hatch_egg(eid)["already"]) and int(svc.data()["revision"]) == rev, "repeat hatch is idempotent")
	_check(int(svc.bag()["total"]) == 0, "hatched eggs leave the bag")
	var legacy_id: String = str(_give_eggs(svc, ["common"])[0])
	_check(bool(svc.start_incubation(legacy_id)["ok"]), "legacy incubator record can be loaded")
	var fresh = _service(mem)
	_check(int(fresh.bag()["total"]) == 1 and bool(fresh.hatch_egg(legacy_id)["ok"]), "old incubating egg can hatch immediately after reload")

# Puts eggs of given rarities into the save through the normal write path.
func _give_eggs(svc, tiers: Array) -> Array:
	var ids: Array = []
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		for t in tiers:
			var seq: int = int(doc["egg_awards_count"])
			var fam := ""
			var tier: String = str(t)
			if tier != "commemorative":
				for f in content.egg_tier_families(tier):
					if not EggRules.owned_families(doc).has(str(f)):
						fam = str(f)
						break
			var egg := {"egg_id": EggRules.egg_id_for(str(doc["player_id"]), seq), "seq": seq, "source_reward_id": "daily:2026-01-%02d:0" % (seq % 28 + 1),
				"tier": tier, "family_id": fam, "commemorative": tier == "commemorative", "duration_sec": content.egg_tier_hatch_sec(tier),
				"awarded_at_utc": "2026-10-20T00:00:00Z", "started_at_utc": null, "ready_at_utc": null, "hatched_at_utc": null}
			(doc["eggs"] as Array).append(egg)
			doc["egg_awards_count"] = seq + 1
			ids.append(egg["egg_id"])
		return {})
	return ids


func _test_hatching_and_time() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	tick_ms = 0
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var ids := _give_eggs(svc, ["common", "uncommon", "rare"])
	for i in 3:
		var tier: String = ["common", "uncommon", "rare"][i]
		var hours: int = [1, 2, 4][i]
		var eid: String = ids[i]
		var st: Dictionary = svc.start_incubation(eid)
		_check(bool(st["ok"]), "%s egg placed in the incubator" % tier)
		var egg: Dictionary = EggRules.find_egg(svc.data(), eid)
		_check(str(egg["started_at_utc"]) == "2026-10-20T%02d:00:00Z" % (10 + [0, 1, 3][i]) or EggRules.unix_of(egg["ready_at_utc"]) - EggRules.unix_of(egg["started_at_utc"]) == hours * 3600, "%s: absolute ready time = start + %d h" % [tier, hours])
		_check(str(svc.start_incubation(eid)["error"]) == "egg_started", "%s: repeated tap does not restart the timer" % tier)
		var other := ""
		for j in 3:
			if j != i and not EggRules.is_started(EggRules.find_egg(svc.data(), ids[j])):
				other = ids[j]
		if other != "":
			_check(str(svc.start_incubation(other)["error"]) == "incubator_busy", "%s: only 1 incubator slot" % tier)
		_check(str(svc.hatch_egg(eid)["error"]) == "egg_not_ready", "%s: cannot hatch early" % tier)
		# Close the page (a new service instance) while time passes
		now += hours * 3600 - 60
		var mid = _service(mem)
		_check(int(mid.incubator()["remaining_sec"]) == 60 and not bool(mid.incubator()["ready"]), "%s: offline progress counts down (60 s left)" % tier)
		now += 61
		var back = _service(mem)
		var inc: Dictionary = back.incubator()
		_check(bool(inc["ready"]) and int(inc["remaining_sec"]) == 0 and not inc.has("family_id"), "%s: ready after %d h offline, family still hidden" % [tier, hours])
		var unlocked_before: int = (back.data()["unlocked"] as Array).size()
		var h: Dictionary = back.hatch_egg(eid)
		_check(bool(h["ok"]) and bool(h["newly_unlocked"]) and back.is_family_unlocked(str(h["family_id"])) and (back.data()["unlocked"] as Array).size() == unlocked_before + 1, "%s: hatch unlocks its family in the same write (%s)" % [tier, h])
		var rev: int = int(back.data()["revision"])
		var h2: Dictionary = back.hatch_egg(eid)
		_check(bool(h2["ok"]) and bool(h2["already"]) and int(back.data()["revision"]) == rev and (back.data()["unlocked"] as Array).size() == unlocked_before + 1, "%s: repeated hatch tap: no re-unlock, no write" % tier)
		svc = back
	# Clock set back: a finished egg does not become unfinished
	var rid: Array = _give_eggs(svc, ["common"])
	svc.start_incubation(str(rid[0]))
	now += 3600 + 5
	tick_ms += (3600 + 5) * 1000
	svc.poll(0.1)  # the writer saves the time floor when an egg finishes
	_check(EggRules.unix_of(svc.data()["time_floor_utc"]) >= now - 1, "time floor persisted when an egg became ready")
	now -= 2 * 3600  # set the device back by 2 hours
	var rolled = _service(mem)
	_check(bool(rolled.incubator()["ready"]), "clock rolled back: finished egg stays finished")
	_check(rolled.now_floor() >= EggRules.unix_of(rolled.data()["time_floor_utc"]), "now_floor never goes back with the clock")
	rolled.set_team(["bulbasaur", "squirtle", "charmander"])
	var kinds: Array = []
	for a in rolled.data()["time_anomalies"]:
		kinds.append(str((a as Dictionary)["kind"]))
	_check(kinds.has("rollback"), "rollback recorded as an anomaly (%s)" % [kinds])
	# Clock jumped ahead: only recorded; no egg or reward is lost
	var eggs_before: int = _eggs(rolled).size()
	var marks_before: int = rolled.egg_marks()
	rolled.now_floor()
	now += 3 * 86400  # the wall clock jumps 3 days while the monotonic clock advances 1 s
	tick_ms += 1000
	rolled.now_floor()
	rolled.record_seen(["pidgey"])
	kinds.clear()
	for a in rolled.data()["time_anomalies"]:
		kinds.append(str((a as Dictionary)["kind"]))
	_check(kinds.has("forward_jump") and _eggs(rolled).size() == eggs_before and rolled.egg_marks() == marks_before, "forward jump recorded, eggs / marks untouched")
	var h3: Dictionary = rolled.hatch_egg(str(rid[0]))
	_check(bool(h3["ok"]), "egg hatches after the jump")
	# A server deployment or closed room does not affect hatching
	var ids2: Array = _give_eggs(rolled, ["uncommon"])
	rolled.start_incubation(str(ids2[0]))
	var started_at: String = str(EggRules.find_egg(rolled.data(), str(ids2[0]))["started_at_utc"])
	rolled.settle_coop({"room_id": "r1", "battle_id": "closed-room-1", "difficulty": "easy", "winner_team": "B", "seat": "s0", "reason": "server_update", "rewardable": false, "finished_at_utc": EggRules.iso_utc(now)})
	var after_deploy = _service(mem)
	_check(str(EggRules.find_egg(after_deploy.data(), str(ids2[0]))["started_at_utc"]) == started_at and not after_deploy.incubator().is_empty(), "room closed / server redeploy: local incubation keeps its timer")


# After a device clock is corrected, timers and the daily change must not freeze: below one day the
# monotonic clock continues, beyond that everything is shifted.
func _test_clock_correction() -> void:
	var start := now
	# Set back 2 hours: the time left still falls with real time
	var mem_a = Backends.MemoryBackend.new()
	var a = _service(mem_a)
	var ids_a: Array = _give_eggs(a, ["rare"])
	a.start_incubation(str(ids_a[0]))
	now += 600
	tick_ms += 600 * 1000
	a.poll(0.1)
	now -= 2 * 3600
	var a2 = _service(mem_a)
	var r0: int = int(a2.incubator()["remaining_sec"])
	now += 1800
	tick_ms += 1800 * 1000
	var r1: int = int(a2.incubator()["remaining_sec"])
	_check(r0 > 0 and r1 == r0 - 1800, "clock behind floor: incubation keeps counting down with real time (%d -> %d)" % [r0, r1])
	# One year ahead, then corrected: reopening shifts the timers, keeps the time left and finished
	# eggs, and uses the corrected date
	now = start + 10 * 86400
	var mem_b = Backends.MemoryBackend.new()
	var b = _service(mem_b)
	var ids_b: Array = _give_eggs(b, ["common"])
	now += 365 * 86400
	tick_ms += 1000
	b.start_incubation(str(ids_b[0]))
	now += 3600 + 5
	tick_ms += (3600 + 5) * 1000
	b.poll(0.1)
	_check(bool(b.incubator()["ready"]), "future clock: egg ready")
	now -= 365 * 86400
	var b2 = _service(mem_b)
	var floor_b: int = EggRules.unix_of(b2.data()["time_floor_utc"])
	_check(floor_b <= now + 1 and absi(b2.now_floor() - now) <= 1, "clock corrected by a year: floor follows the device clock")
	_check(bool(b2.incubator()["ready"]) and bool(b2.hatch_egg(str(ids_b[0]))["ok"]), "clock corrected: finished egg stays ready and hatches")
	var ids_c: Array = _give_eggs(b2, ["uncommon"])
	b2.start_incubation(str(ids_c[0]))
	var rc0: int = int(b2.incubator()["remaining_sec"])
	now += 2 * 86400
	var b3 = _service(mem_b)
	_check(rc0 == 7200 and bool(b3.incubator()["ready"]), "after correction new eggs hatch on real time (%d s)" % rc0)
	var kinds: Array = []
	for an in b2.data()["time_anomalies"]:
		kinds.append(str((an as Dictionary)["kind"]))
	_check(kinds.has(EggRules.ANOMALY_REBASE), "clock correction recorded as an anomaly (%s)" % [kinds])
	# An unfinished egg keeps its time left after the shift
	var mem_d = Backends.MemoryBackend.new()
	var d = _service(mem_d)
	var ids_d: Array = _give_eggs(d, ["rare"])
	now += 30 * 86400
	tick_ms += 1000
	d.start_incubation(str(ids_d[0]))
	now += 3600
	tick_ms += 3600 * 1000
	d.poll(0.1)
	var rd0: int = int(d.incubator()["remaining_sec"])
	d.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["time_floor_utc"] = EggRules.iso_utc(now)
		return {})
	now -= 30 * 86400
	var d2 = _service(mem_d)
	_check(rd0 == 3 * 3600 and int(d2.incubator()["remaining_sec"]) == rd0, "clock corrected: unfinished egg keeps its remaining time (%d -> %d)" % [rd0, int(d2.incubator()["remaining_sec"])])
	# Shifting twice is harmless: an old backup or another page may bring back a floor in the future
	var stale_floor: int = now + 30 * 86400
	d2.store.transact(func(doc: Dictionary) -> Dictionary:
		doc["time_floor_utc"] = EggRules.iso_utc(stale_floor)
		return {})
	var d3 = _service(mem_d)
	_check(int(d3.incubator()["remaining_sec"]) == rd0 and not bool(d3.incubator()["ready"]), "second rebase with a stale future floor does not shift the egg again (%d)" % int(d3.incubator()["remaining_sec"]))
	_check(EggRules.unix_of(d3.data()["time_floor_utc"]) <= now + 1, "stale future floor reset to the device clock")
	now = start + 400 * 86400

func _test_export_import_and_bag() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var w1: Dictionary = _play(svc, "easy")
	_play(svc, "hard")
	_play(svc, "normal")
	var w4: Dictionary = _play(svc, "hard")
	var ids: Array = _give_eggs(svc, ["common", "common", "uncommon", "uncommon", "rare", "common", "common", "uncommon", "common", "common", "uncommon"])
	_check(EggRules.queued(svc.data()).size() == 12, "12 eggs waiting")
	var bag: Dictionary = svc.bag()
	_check((bag["visible"] as Array).size() == 9 and int(bag["hidden"]) == 3, "bag shows 9 eggs, keeps 3 in the queue")
	svc.start_incubation(str(ids[0]))
	bag = svc.bag()
	_check((bag["visible"] as Array).size() == 9 and int(bag["hidden"]) == 3, "legacy incubating egg remains available in the bag")
	_check(_eggs(_service(mem)).size() == 12, "more than 9 eggs fully kept after reload")
	# Co-op claims and extra fields stay out of save and export; the current run is exported
	svc.remember_coop_claim({"room_id": "room1", "battle_id": "b-77", "difficulty": "hard", "seat": "s0", "claim_token": "c".repeat(64), "session_token": "SESSIONSECRET", "resume_ticket": "RESUMESECRET"})
	var open_run: Dictionary = svc.begin_pve("normal")
	var ex: Dictionary = svc.export_text()
	_check(bool(ex["ok"]), "export ok")
	var text: String = str(ex["text"])
	_check(text.contains("egg_marks") and text.contains("pending_win_quality") and text.contains("rewarded_run_ids") and text.contains(str(ids[0])) and text.contains("started_at_utc") and text.contains(str(open_run["run_id"])), "export carries eggs, timers, quality, reward records and the open run")
	_check(not text.contains("c".repeat(64)) and not text.contains("SESSIONSECRET") and not text.contains("RESUMESECRET"), "export has no claim token / session token / resume ticket")
	for k in mem.data:
		_check(not str(mem.data[k]).contains("SESSIONSECRET") and not str(mem.data[k]).contains("RESUMESECRET"), "storage key %s holds no room token" % k)
	var started: String = str(EggRules.find_egg(svc.data(), str(ids[0]))["started_at_utc"])
	now += 1800
	var dst = _service()
	var pv: Dictionary = dst.preview_import(text)
	_check(bool(pv["ok"]) and int((pv["summary"] as Dictionary)["eggs"]) == 12 and int((pv["summary"] as Dictionary)["wins"]) == 4 and (pv["summary"] as Dictionary)["pending_quality"] == [2], "import preview shows eggs, wins and pending quality (%s)" % [pv.get("summary", {})])
	_check(bool(dst.confirm_import()["ok"]), "import confirmed")
	_check(str(EggRules.find_egg(dst.data(), str(ids[0]))["started_at_utc"]) == started and bool(dst.incubator()["ready"]) and int(dst.bag()["total"]) == 12, "import keeps old incubating egg and makes it immediately hatchable")
	_check(dst.data()["rewarded_run_ids"] == svc.data()["rewarded_run_ids"] and dst.egg_marks() == svc.egg_marks() and dst.pending_win_quality() == svc.pending_win_quality() and int(dst.data()["egg_awards_count"]) == int(svc.data()["egg_awards_count"]), "import keeps reward records, marks, quality and award count")
	_check((dst.data()["pending_coop_results"] as Array).is_empty(), "imported save has no coop claim tokens")
	var resumed: Dictionary = dst.begin_pve("normal")
	_check(bool(resumed["resumed"]) and str(resumed["run_id"]) == str(open_run["run_id"]) and int(resumed["seed"]) == int(open_run["seed"]), "imported open run resumes with the same seed")
	# Unsettled co-op claims of this device survive an import
	var keep_tok := "d".repeat(64)
	dst.remember_coop_claim({"room_id": "room9", "battle_id": "b-9", "difficulty": "easy", "seat": "s0", "claim_token": keep_tok})
	_check(bool(dst.preview_import(text)["ok"]) and bool(dst.confirm_import()["ok"]), "second import confirmed")
	var kept := false
	for c in dst.pending_coop_claims():
		if str((c as Dictionary).get("claim_token", "")) == keep_tok:
			kept = true
	_check(kept, "import keeps this device's pending coop claim")
	# After an import an old win cannot be settled again
	var dup: Dictionary = dst.settle_pve(str(w4["run_id"]), OutcomeSim.new())
	_check(bool(dup["already"]) and not bool(dup["mark_gained"]) and dst.egg_marks() == svc.egg_marks(), "imported wins are not counted again")
	_check(not bool(dst.settle_pve(str(w1["run_id"]), OutcomeSim.new())["mark_gained"]), "imported first win not counted again")


# --- Old save upgrades

func _v1_doc() -> Dictionary:
	return {
		"format": "creature-arena-save", "schema_version": 1, "player_id": "12".repeat(16), "lineage": "34".repeat(16), "write_id": "56".repeat(16),
		"revision": 7, "updated_at": "2026-10-19T08:00:00Z",
		"unlocked": ["bulbasaur", "squirtle", "pikachu", "caterpie", "weedle", "venonat", "rattata", "spearow", "pidgey"],
		"seen": ["caterpie", "metapod", "rattata", "onix"],
		"stage_clears": {"stage_01": {"first_clear_at": "2026-10-18T01:00:00Z"}, "stage_02": {"first_clear_at": "2026-10-18T02:00:00Z"}},
		"claimed_rewards": ["stage:stage_01:first_clear", "stage:stage_02:first_clear"],
		"settled_battles": ["b1", "b2"], "unannounced_rewards": ["stage:stage_02:first_clear"],
		"team": ["caterpie", "pikachu", "squirtle"], "settings": {"language": "zh_CN"},
	}


func _v2_doc() -> Dictionary:
	var d := _v1_doc()
	d["schema_version"] = 2
	d["player_id"] = "9a".repeat(16)
	d["egg_marks"] = 2
	d["egg_awards_count"] = 1
	d["rare_drought"] = 1
	d["eggs"] = [{"egg_id": "e".repeat(32), "seq": 0, "source_reward_id": "stage:stage_03:first_clear", "tier": "uncommon", "family_id": "vulpix", "commemorative": false,
		"duration_sec": 7200, "awarded_at_utc": "2026-10-18T03:00:00Z", "started_at_utc": "2026-10-20T09:00:00Z", "ready_at_utc": "2026-10-20T11:00:00Z", "hatched_at_utc": null}]
	d["claimed_egg_sources"] = ["stage:stage_01:first_clear", "stage:stage_02:first_clear", "stage:stage_03:first_clear", "daily:2026-10-18:0", "daily:2026-10-18:1"]
	d["incubator_egg_id"] = "e".repeat(32)
	d["time_floor_utc"] = "2026-10-20T09:30:00Z"
	d["time_anomalies"] = []
	d["pending_coop_results"] = []
	d["tips_shown"] = ["egg_rules"]
	d["legacy_v1"] = true
	d["unannounced_rewards"] = ["daily:2026-10-18:1"]
	return d


func _test_legacy_upgrade() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	# v1 → v2 → v3
	var mem = Backends.MemoryBackend.new()
	var v1 := JSON.stringify(_v1_doc())
	mem.data[SaveStore.MAIN_KEY] = v1
	mem.data[SaveStore.BACKUP_KEY] = v1
	var svc = _service(mem)
	var d: Dictionary = svc.data()
	_check(int(d["schema_version"]) == 3 and str(JSON.parse_string(str(mem.data[SaveStore.MAIN_KEY]))["schema_version"]) in ["3", "3.0"], "v1 save migrated and rewritten as v3")
	var keep_ok := true
	for fam in _v1_doc()["unlocked"]:
		if not (d["unlocked"] as Array).has(fam):
			keep_ok = false
	_check(keep_ok, "all old unlocks kept (%s)" % [d["unlocked"]])
	_check(d["team"] == ["caterpie", "pikachu", "squirtle"] and (d["stage_clears"] as Dictionary).size() == 2 and (d["seen"] as Array).has("onix") and str(d["player_id"]) == "12".repeat(16), "team, old clears (history), seen and player id kept")
	_check(int(d["egg_marks"]) == 0 and (d["eggs"] as Array).is_empty() and (d["pending_win_quality"] as Array).is_empty() and (d["rewarded_run_ids"] as Array).is_empty(), "old clears never turn into wins")
	_check((d["unannounced_rewards"] as Array).is_empty() and svc.take_unshown_rewards().is_empty(), "old unannounced stage rewards dropped")
	_check(svc.pending_tips() == ["egg_rules", "pve_intro"], "first load explains the rule changes (%s)" % [svc.pending_tips()])
	_check(bool(svc.ack_tip("pve_intro")["ok"]) and bool(svc.ack_tip("egg_rules")["ok"]) and _service(mem).pending_tips().is_empty(), "rule-change tips shown once")
	_check(svc.unlock_source("pikachu") == "egg" and svc.unlock_source("charmander") == "starter" and svc.family_tier("pikachu") == "uncommon", "Pikachu now comes from eggs (old unlock kept)")
	_check(bool(_play(svc, "easy")["mark_gained"]) and svc.egg_marks() == 1, "first random win gives the first mark")
	# v2 to v3 keeps marks, eggs, timers and pity; old marks count with quality 0
	var mem2 = Backends.MemoryBackend.new()
	var v2 := JSON.stringify(_v2_doc())
	mem2.data[SaveStore.MAIN_KEY] = v2
	mem2.data[SaveStore.BACKUP_KEY] = v2
	var s2 = _service(mem2)
	var d2: Dictionary = s2.data()
	_check(int(d2["egg_marks"]) == 2 and d2["pending_win_quality"] == [0, 0] and (d2["eggs"] as Array).size() == 1 and int(d2["rare_drought"]) == 1 and int(d2["egg_awards_count"]) == 1, "v2 → v3: 2 marks with 0 quality, egg, pity and count kept")
	var inc: Dictionary = s2.incubator()
	_check(not inc.is_empty() and bool(inc["ready"]) and str(d2["incubator_egg_id"]) == "e".repeat(32) and int(s2.bag()["total"]) == 1, "v2 → v3: old incubating egg is immediately hatchable")
	_check((d2["claimed_egg_sources"] as Array).size() == 5 and (d2["unannounced_rewards"] as Array).is_empty() and s2.pending_tips() == ["pve_intro", "incubator"], "v2 → v3: old sources kept as history, pve_intro tip (egg_rules already shown) (%s)" % [s2.pending_tips()])
	var third: Dictionary = _play(s2, "hard")
	var want: Dictionary = EggRules.draw_egg({"player_id": "9a".repeat(16), "unlocked": d2["unlocked"], "eggs": d2["eggs"], "egg_awards_count": 1, "rare_drought": 1}, content, "", "", 2)
	_check(bool(third["mark_gained"]) and not (third["egg"] as Dictionary).is_empty() and s2.egg_marks() == 0 and _eggs(s2).size() == 2, "v2 → v3: the next win completes the old 2/3 into an egg")
	_check(str(_eggs(s2)[1]["family_id"]) == str(want["egg"]["family_id"]) and int(_eggs(s2)[1]["seq"]) == 1, "v2 → v3: egg drawn with quality 0 + 0 + 2 at award index 1")
	_check(_service(mem2).egg_marks() == 0 and (_service(mem2).data()["eggs"] as Array).size() == 2, "migration not repeated on reload")
	# A file exported from v1 can still be imported
	var payload := JSON.stringify(_v1_doc())
	var env := {"format": SaveStore.EXPORT_FORMAT, "schema_version": 1, "exported_at": "2026-10-19T08:00:00Z", "checksum": SaveStore.sha256_hex(payload), "payload": payload}
	var dst = _service()
	_check(bool(dst.preview_import(JSON.stringify(env))["ok"]) and bool(dst.confirm_import()["ok"]) and (dst.data()["unlocked"] as Array).has("pikachu") and dst.egg_marks() == 0, "v1 export imports into v3")
	_check(_service().pending_tips().is_empty(), "new save: no rule-change tip")


# --- Co-op

func _coop(battle_id: String, difficulty: String, extra: Dictionary = {}) -> Dictionary:
	var r := {"room_id": "room-1", "battle_id": battle_id, "match_seq": 1, "difficulty": difficulty, "template_id": "h1", "winner_team": "A", "seat": "a1", "side": "A",
		"reason": "knockout", "battle_reason": "knockout", "rewardable": true, "finished_at_utc": EggRules.iso_utc(now)}
	r.merge(extra, true)
	return r


func _test_coop() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem_a = Backends.MemoryBackend.new()
	var mem_b = Backends.MemoryBackend.new()
	var a = _service(mem_a)
	var b = _service(mem_b)
	# Both players settle for themselves and get their own marks and quality
	var ra: Dictionary = a.settle_coop(_coop("coop-1", "hard", {"seat": "a1"}))
	var rb: Dictionary = b.settle_coop(_coop("coop-1", "hard", {"seat": "a2"}))
	_check(bool(ra["ok"]) and bool(ra["won"]) and bool(ra["mark_gained"]) and int(ra["quality"]) == 2 and ra["pending_quality"] == [2] and str(ra["source_id"]) == "coop:coop-1", "coop win: +1 mark with the room difficulty's quality (%s)" % [ra])
	_check(bool(rb["mark_gained"]) and b.egg_marks() == 1 and a.egg_marks() == 1, "both players settle separately")
	var rev: int = int(a.data()["revision"])
	var again: Dictionary = a.settle_coop(_coop("coop-1", "hard"))
	_check(bool(again["ok"]) and bool(again["already"]) and not bool(again["mark_gained"]) and int(a.data()["revision"]) == rev and a.egg_marks() == 1, "same battle_id again (reconnect): counted once, nothing written")
	# Solo and co-op share the count: a third win in co-op gives an egg
	_play(a, "easy")
	var third: Dictionary = a.settle_coop(_coop("coop-2", "normal"))
	_check(bool(third["mark_gained"]) and not (third["egg"] as Dictionary).is_empty() and a.egg_marks() == 0 and (third["egg"]["source_reward_id"] == "coop:coop-2"), "coop + solo share the 0/3 progress; third win → egg")
	var want: Dictionary = EggRules.draw_egg({"player_id": a.data()["player_id"], "unlocked": content.starter_families.duplicate(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, content, "coop:coop-2", "", 3)
	_check(str(_eggs(a)[0]["family_id"]) == str(want["egg"]["family_id"]), "coop egg drawn with quality 2 + 0 + 1")
	# Results without a reward
	var marks: int = a.egg_marks()
	var lost: Dictionary = a.settle_coop(_coop("coop-3", "hard", {"winner_team": "B"}))
	_check(bool(lost["ok"]) and str(lost["reason"]) == "not_won" and not bool(lost["mark_gained"]) and a.egg_marks() == marks, "coop loss: no reward")
	for why in ["disconnected", "teammate_forfeit", "left", ""]:
		var dc: Dictionary = a.settle_coop(_coop("coop-dc-%s" % why, "hard", {"reason": why, "rewardable": false}))
		_check(bool(dc["ok"]) and str(dc["reason"]) == "not_rewardable" and not bool(dc["mark_gained"]) and a.egg_marks() == marks, "A wins but seat ended by '%s': no reward" % why)
	var unrew: Dictionary = a.settle_coop(_coop("coop-unrew", "hard", {"rewardable": false}))
	_check(str(unrew["reason"]) == "not_rewardable" and not bool(unrew["mark_gained"]), "server rewardable=false: no reward")
	var noflag: Dictionary = a.settle_coop(_coop("coop-noflag", "hard", {"rewardable": null}))
	_check(not bool(noflag["mark_gained"]), "missing rewardable flag: no reward")
	var bad_reason: Dictionary = a.settle_coop(_coop("coop-reason", "hard", {"reason": "server_update"}))
	_check(not bool(bad_reason["mark_gained"]) and str(bad_reason["reason"]) == "not_rewardable", "seat reason outside knockout / time_limit: no reward")
	var tl: Dictionary = a.settle_coop(_coop("coop-tl", "easy", {"reason": "time_limit"}))
	_check(bool(tl["mark_gained"]) and int(tl["quality"]) == 0, "time_limit with rewardable: reward")
	var forfeit: Dictionary = a.settle_coop(_coop("coop-ff", "hard", {"forfeited": true}))
	_check(not bool(forfeit["mark_gained"]), "forfeit flag: no reward")
	for bd in ["", "insane", 3]:
		var bdr: Dictionary = a.settle_coop(_coop("coop-bd-%s" % str(bd), "easy", {"difficulty": bd}))
		_check(bool(bdr["ok"]) and str(bdr["reason"]) == "bad_difficulty" and not bool(bdr["mark_gained"]), "difficulty %s → bad_difficulty, no reward" % [bd])
	var bad: Dictionary = a.settle_coop({"difficulty": "easy"})
	_check(not bool(bad["ok"]) and str(bad["error"]) == "bad_request", "malformed result rejected")
	_check(not bool(a.settle_coop(_coop("bad id!", "easy"))["ok"]), "unsafe battle id rejected")
	# Claim: stored at the start, marked when settled, removed after the ack
	var token := "t0Ken_".repeat(8)
	_check(bool(a.remember_coop_claim({"room_id": "room-2", "battle_id": "coop-7", "seat": "a1", "difficulty": "normal", "claim_token": token})["ok"]), "claim token remembered at battle start")
	var pend: Array = a.pending_coop_claims()
	_check(pend.size() == 1 and str((pend[0] as Dictionary)["claim_token"]) == token and str((pend[0] as Dictionary)["difficulty"]) == "normal" and not bool((pend[0] as Dictionary)["settled"]), "pending claim listed for startup recovery")
	_check(not bool(a.remember_coop_claim({"claim_token": "short"})["ok"]), "malformed claim token rejected")
	var rel = _service(mem_a)
	_check(rel.pending_coop_claims().size() == 1, "pending claim survives refresh")
	var w: Dictionary = rel.settle_coop(_coop("coop-7", "normal", {"claim_token": token}))
	_check(bool(w["mark_gained"]) and bool((rel.pending_coop_claims()[0] as Dictionary)["settled"]), "settled claim kept until ack")
	var w2: Dictionary = rel.settle_coop(_coop("coop-7", "normal", {"claim_token": token}))
	_check(bool(w2["already"]) and not bool(w2["mark_gained"]), "result fetched again after settle: already")
	_check(bool(rel.ack_coop_claim(token)["ok"]) and rel.pending_coop_claims().is_empty(), "ack removes the claim")
	_check(bool(rel.settle_coop(_coop("coop-7", "normal"))["already"]), "after ack the reward record still blocks a repeat")
	# After a claim was settled without a reward, a later rewardable result of the same match gives
	# nothing
	var tok3 := "Q".repeat(43)
	rel.remember_coop_claim({"room_id": "room-4", "battle_id": "coop-11", "seat": "a1", "difficulty": "hard", "claim_token": tok3})
	rel.settle_coop(_coop("coop-11", "hard", {"claim_token": tok3, "rewardable": false}))
	var flip: Dictionary = rel.settle_coop(_coop("coop-11", "hard", {"claim_token": tok3}))
	_check(bool(flip["already"]) and not bool(flip["mark_gained"]), "a settled claim never flips to rewarded")
	# A failed write gives nothing, keeps the claim, and a retry rewards once
	var tok2 := "Z".repeat(43)
	rel.remember_coop_claim({"room_id": "room-3", "battle_id": "coop-8", "seat": "a1", "difficulty": "easy", "claim_token": tok2})
	var marks2: int = rel.egg_marks()
	mem_a.fail_writes = "quota_exceeded"
	var fail: Dictionary = rel.settle_coop(_coop("coop-8", "easy", {"claim_token": tok2}))
	var claim_settled := false
	for c in rel.pending_coop_claims():
		if str((c as Dictionary)["claim_token"]) == tok2:
			claim_settled = bool((c as Dictionary)["settled"])
	_check(not bool(fail["ok"]) and bool(fail["retryable"]) and rel.egg_marks() == marks2 and not claim_settled, "coop write failure: nothing shown, claim kept unsettled")
	mem_a.fail_writes = ""
	var ok2: Dictionary = rel.settle_coop(_coop("coop-8", "easy", {"claim_token": tok2}))
	var ok3: Dictionary = rel.settle_coop(_coop("coop-8", "easy", {"claim_token": tok2}))
	_check(bool(ok2["mark_gained"]) and bool(ok3["already"]) and not bool(ok3["mark_gained"]) and rel.egg_marks() == (marks2 + 1) % 3, "retry after failure grants once")
	var coop_wins := 0
	for src in rel.data()["rewarded_run_ids"]:
		coop_wins += 1
	_check(_invariant(rel.data(), coop_wins) and _invariant(b.data(), 1), "invariant holds after coop (%d wins)" % coop_wins)
	# Co-op rewards are shown in the solo hub too
	var shown: Array = rel.take_unshown_rewards()
	var kinds := {}
	for s in shown:
		kinds[str((s as Dictionary)["kind"])] = true
	_check(kinds.has("coop") and kinds.has("pve"), "coop and solo rewards both queued for the hub (%s)" % [kinds.keys()])


# --- Multiple tabs

func _test_multitab() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	# Web Locks: a page that is not the writer cannot fight or hatch and does not touch the storage
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	var a = _service(mem, FakeLock.new(browser, "a"))
	var b = _service(mem, FakeLock.new(browser, "b"))
	for i in 3:
		_play(a, "easy")
	var eid: String = str((_eggs(a)[0] as Dictionary)["egg_id"])
	mem.ops.clear()
	_check(str(b.start_incubation(eid)["error"]) == "other_tab_active" and str(b.begin_pve("easy")["error"]) == "other_tab_active" and str(b.settle_coop(_coop("x-1", "easy"))["error"]) == "other_tab_active", "read-only tab cannot incubate, battle or settle")
	var writes := 0
	for op in mem.ops:
		if str((op as Array)[0]) == "write":
			writes += 1
	_check(writes == 0, "read-only tab wrote nothing")
	_check(bool(a.start_incubation(eid)["ok"]), "writer tab incubates")
	browser.close("a")
	b.poll(0.1)
	_check(b.is_writer() and _eggs(b).size() == 1 and EggRules.is_started(EggRules.find_egg(b.data(), eid)), "after the writer closes, the other tab takes over with the latest eggs")
	# A read-only tab hands its claim to the writer, so closing that tab loses nothing
	var c = _service(mem, FakeLock.new(browser, "c"))
	var tok := "e".repeat(64)
	var rc: Dictionary = c.remember_coop_claim({"room_id": "rx", "battle_id": "bx", "seat": "s1", "difficulty": "hard", "claim_token": tok})
	_check(not bool(rc["ok"]) and bool(rc.get("inboxed", false)), "read-only tab hands the coop claim to the inbox")
	var main_untouched: bool = not str(mem.data.get(SaveStore.MAIN_KEY, "")).contains(tok)
	_check(main_untouched, "read-only tab did not write the save itself")
	browser.close("c")
	b._inbox_timer = 99.0
	b.poll(0.1)
	var got := false
	for pc in b.pending_coop_claims():
		if str((pc as Dictionary).get("claim_token", "")) == tok and str((pc as Dictionary).get("difficulty", "")) == "hard":
			got = true
	var slots_left := 0
	for k in mem.data:
		if str(k).begins_with("creature_arena.coop_inbox.") and str(mem.data[k]) != "":
			slots_left += 1
	_check(got and slots_left == 0 and int(b.coop_inbox_imported) == 1, "writer tab merged the inbox claim into its save and cleared the slot")
	# Without locks, two writers on one storage settling the same match reward it once
	var shared = Backends.MemoryBackend.new()
	var t1 = _service(shared)
	var t2 = _service(shared)
	t1.store.exclusive_writer = false
	t2.store.exclusive_writer = false
	var run: Dictionary = t1.begin_pve("normal")
	var r2: Dictionary = t2.begin_pve("normal")
	_check(bool(r2["ok"]) and str(r2["run_id"]) == str(run["run_id"]), "second tab merges and resumes the same open run (no new seq)")
	var s1: Dictionary = t1.settle_pve(str(run["run_id"]), _sim(t1, str(run["run_id"])))
	var s2: Dictionary = t2.settle_pve(str(run["run_id"]), _sim(t2, str(run["run_id"])))
	_check(bool(s1["mark_gained"]) and bool(s2["ok"]) and bool(s2["already"]) and not bool(s2["mark_gained"]), "two tabs settle the same run: granted once, the other reports already (%s)" % [s2])
	var fin = _service(shared)
	_check(fin.egg_marks() == 1 and (fin.data()["rewarded_run_ids"] as Array).size() == 1 and int(fin.data()["pve_settled_seq"]) == 1, "storage: one mark, one record")
	# An old tab that missed the first match continues the numbering and does not reopen a settled
	# one
	var t3 = _service(shared)
	var nr: Dictionary = t3.begin_pve("hard")
	_check(int(t3.data()["active_run"]["seq"]) == 2 and str(nr["run_id"]) != str(run["run_id"]), "new run after merge gets the next seq")
	var stale_win: Dictionary = t2.settle_pve(str(run["run_id"]), OutcomeSim.new())
	_check(not bool(stale_win["mark_gained"]), "stale tab cannot re-settle the old run")
	# Two old tabs record wins alternately: marks are not summed, eggs not duplicated, the invariant
	# holds
	var sh2 = Backends.MemoryBackend.new()
	var x1 = SaveStore.new(sh2, content, _clock, _next_id)
	x1.exclusive_writer = false
	x1.load_save()
	var x2 = SaveStore.new(sh2, content, _clock, _next_id)
	x2.exclusive_writer = false
	x2.load_save()
	for i in 2:
		var src := "pve:%032x" % (700 + i)
		x1.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_win(doc, src, "hard", content, "2026-10-20T00:00:00Z")
			return {})
	var stale: Dictionary = x2.transact(func(doc: Dictionary) -> Dictionary:
		EggRules.award_win(doc, "coop:room-x", "easy", content, "2026-10-20T00:00:00Z")
		return {})
	_check(bool(stale["ok"]) and bool(stale["merged"]), "stale tab write merges")
	_check(int(x2.data["egg_marks"]) == 0 and (x2.data["eggs"] as Array).size() == 1 and _invariant(x2.data, 3), "merge replays the stale tab's win: 3 wins → 1 egg, 0 marks (not 2 + 1)")
	var expect: Dictionary = EggRules.draw_egg({"player_id": x2.data["player_id"], "unlocked": content.starter_families.duplicate(), "eggs": [], "egg_awards_count": 0, "rare_drought": 0}, content, "coop:room-x", "", 4)
	_check(str(x2.data["eggs"][0]["family_id"]) == str(expect["egg"]["family_id"]) and int(x2.data["eggs"][0]["seq"]) == 0, "replayed draw uses the merged quality sum 2 + 2 + 0")
	# x1 starts hatching, then the outdated x2 writes something else: the hatching survives
	var egg_id: String = str(x2.data["eggs"][0]["egg_id"])
	x1.transact(func(doc: Dictionary) -> Dictionary:
		return EggRules.start_incubation(doc, egg_id, now))
	var x2w: Dictionary = x2.transact(func(doc: Dictionary) -> Dictionary:
		(doc["seen"] as Array).append("pidgey")
		return {})
	var final = SaveStore.new(sh2, content, _clock, _next_id)
	final.load_save()
	_check(bool(x2w["ok"]) and EggRules.is_started(EggRules.find_egg(final.data, egg_id)) and (final.data["seen"] as Array).has("pidgey"), "started incubation survives a stale tab's write")
	# Both old tabs reach three wins: the invariant holds without duplicate sources or eggs
	var y1 = SaveStore.new(sh2, content, _clock, _next_id)
	y1.exclusive_writer = false
	y1.load_save()
	var y2 = SaveStore.new(sh2, content, _clock, _next_id)
	y2.exclusive_writer = false
	y2.load_save()
	for i in 3:
		var s_a := "pve:%032x" % (800 + i)
		y1.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_win(doc, s_a, "normal", content, "")
			return {})
	for i in 3:
		var s_b := "pve:%032x" % (900 + i)
		y2.transact(func(doc: Dictionary) -> Dictionary:
			EggRules.award_win(doc, s_b, "easy", content, "")
			return {})
	var fin2 = SaveStore.new(sh2, content, _clock, _next_id)
	fin2.load_save()
	_check((fin2.data["rewarded_run_ids"] as Array).size() == 9 and (fin2.data["eggs"] as Array).size() == 3 and _invariant(fin2.data, 9), "two stale tabs: 9 wins → 3 distinct eggs (%d eggs)" % (fin2.data["eggs"] as Array).size())


# --- Storage failures never report success

# A verified result whose write failed must not be changed or lost by replaying, abandoning or
# switching.
func _test_unsettled_guard() -> void:
	# A: a defeat that failed to save cannot be replayed into a win
	var mem_a = Backends.MemoryBackend.new()
	var a = _service(mem_a)
	var ba: Dictionary = a.begin_pve("easy")
	mem_a.fail_writes = "quota_exceeded"
	var la: Dictionary = a.settle_pve(str(ba["run_id"]), _sim(a, str(ba["run_id"]), "B"))
	_check(not bool(la["ok"]) and bool(la["retryable"]), "A: loss settle write fails (retryable)")
	var again: Dictionary = a.begin_pve("easy")
	_check(not bool(again["ok"]) and str(again["error"]) == "unsettled_pending", "A: cannot resume the run while its loss is unsaved (%s)" % str(again.get("error", "")))
	mem_a.fail_writes = ""
	var again2: Dictionary = a.begin_pve("easy")
	_check(bool(again2["ok"]) and not bool(again2["resumed"]) and str(again2["run_id"]) != str(ba["run_id"]) and a.egg_marks() == 1, "A: after the loss saves, a new run starts with the completion mark")
	# B: a win that failed to save is not erased by losing the resumed match
	var mem_b = Backends.MemoryBackend.new()
	var b = _service(mem_b)
	var bb: Dictionary = b.begin_pve("easy")
	mem_b.fail_writes = "write_failed"
	b.settle_pve(str(bb["run_id"]), _sim(b, str(bb["run_id"]), "A"))
	_check(str(b.begin_pve("easy").get("error", "")) == "unsettled_pending", "B: resume refused while the win is unsaved")
	mem_b.fail_writes = ""
	var nb: Dictionary = b.begin_pve("easy")
	_check(bool(nb["ok"]) and b.egg_marks() == 1, "B: the verified win is saved first (marks %d)" % b.egg_marks())
	# C and D: changing the difficulty or abandoning first saves the win
	var mem_c = Backends.MemoryBackend.new()
	var c = _service(mem_c)
	var bc: Dictionary = c.begin_pve("easy")
	mem_c.fail_writes = "quota_exceeded"
	c.settle_pve(str(bc["run_id"]), _sim(c, str(bc["run_id"]), "A"))
	_check(str(c.begin_pve("normal").get("error", "")) == "unsettled_pending", "C: switching difficulty refused while the win is unsaved")
	_check(str(c.abandon_pve().get("error", "")) == "unsettled_pending", "D: abandon refused while the win is unsaved")
	mem_c.fail_writes = ""
	_check(bool(c.abandon_pve()["ok"]) and c.egg_marks() == 1, "C/D: once writable, the win is kept (marks %d)" % c.egg_marks())


func _test_storage_failures() -> void:
	now = _unix("2026-10-20T10:00:00Z")
	var mem = null
	var svc = null
	# For every write fault: after two wins the third fails without a phantom egg, one retry gives
	# exactly 1 egg, and further retries nothing
	for fault in [["quota", "fail_writes", "quota_exceeded"], ["backup", "fail_keys", {SaveStore.BACKUP_KEY: "write_failed"}], ["silent drop", "silent_drop_keys", {SaveStore.MAIN_KEY: true}]]:
		mem = Backends.MemoryBackend.new()
		svc = _service(mem)
		_play(svc, "easy")
		_play(svc, "normal")
		svc.take_unshown_rewards()
		var b: Dictionary = svc.begin_pve("hard")
		var sim := _sim(svc, str(b["run_id"]))
		mem.set(str(fault[1]), fault[2])
		var r: Dictionary = svc.settle_pve(str(b["run_id"]), sim)
		_check(not bool(r["ok"]) and bool(r["retryable"]) and (r["egg"] as Dictionary).is_empty() and svc.egg_marks() == 2 and _eggs(svc).is_empty(), "%s: third mark not shown, no egg in memory (%s)" % [fault[0], r])
		_check(svc.take_unshown_rewards().is_empty() and svc.has_unsettled(), "%s: nothing to show, retry offered" % fault[0])
		mem.fail_writes = ""
		mem.fail_keys = {}
		mem.silent_drop_keys = {}
		var reload = _service(mem)
		_check(_eggs(reload).is_empty() and reload.egg_marks() == 2, "%s: storage holds no phantom egg" % fault[0])
		var retry: Array = svc.retry_unsettled()
		var with_egg := 0
		var granted := 0
		for rr in retry:
			if bool((rr as Dictionary)["mark_gained"]):
				granted += 1
			if not ((rr as Dictionary)["egg"] as Dictionary).is_empty():
				with_egg += 1
		_check(retry.size() == 1 and granted == 1 and with_egg == 1 and _eggs(svc).size() == 1, "%s: the failed run retried once: exactly 1 egg (%d retried, %d granted)" % [fault[0], retry.size(), granted])
		_check(svc.retry_unsettled().is_empty() and _eggs(svc).size() == 1 and _invariant(svc.data(), 3), "%s: no second egg on further retries" % fault[0])
		_check(not bool(svc.settle_pve(str(b["run_id"]), sim)["mark_gained"]), "%s: re-settling the retried run grants nothing" % fault[0])
	var eid: String = str((_eggs(svc)[0] as Dictionary)["egg_id"])
	mem.fail_writes = "write_failed"
	_check(not bool(svc.start_incubation(eid)["ok"]) and svc.incubator().is_empty(), "incubation not started when the write fails")
	mem.fail_writes = ""
	svc.start_incubation(eid)
	now += 4 * 3600 + 10
	mem.fail_writes = "quota_exceeded"
	var unlocked: int = (svc.data()["unlocked"] as Array).size()
	var h: Dictionary = svc.hatch_egg(eid)
	_check(not bool(h["ok"]) and bool(h["retryable"]) and (svc.data()["unlocked"] as Array).size() == unlocked and not EggRules.is_hatched(EggRules.find_egg(svc.data(), eid)), "hatch write failure: nothing unlocked, egg not hatched")
	mem.fail_writes = ""
	var h2: Dictionary = svc.hatch_egg(eid)
	_check(bool(h2["ok"]) and (svc.data()["unlocked"] as Array).size() == unlocked + 1, "hatch retry unlocks once")
	# Read-back check fails
	var b4: Dictionary = svc.begin_pve("easy")
	var sim4 := _sim(svc, str(b4["run_id"]))
	mem.tamper_reads = func(key: String, text: String) -> String: return text.replace("\"egg_marks\":", "\"egg_marks\" :") if key == SaveStore.MAIN_KEY else text
	var marks_before: int = svc.egg_marks()
	var v: Dictionary = svc.settle_pve(str(b4["run_id"]), sim4)
	_check(not bool(v["ok"]) and svc.egg_marks() == marks_before, "read-back mismatch: not reported as saved")
	mem.tamper_reads = Callable()
