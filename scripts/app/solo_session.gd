extends RefCounted

# Local battle session without a server. Same interface as remote_session.gd.
#
# setup_practice(team)          practice against the default opponent; does not count for progress.
# setup_pve(progress, begin)    random challenge. `begin` is the result of progress.begin_pve and fixes the opponent, the
#                               terrain and the battle seed, so a reload continues with the same battle.
# start()                       starts either of them, or a battle with the teams from the config.
#
# A challenge binds its battle to the run with progress.bind_battle. battle_ended then calls settle_pve for wins and losses,
# and rewards are shown only once they are stored. Leaving early settles nothing, so the run can be continued.
# A rematch asks begin_pve for a new run of the same difficulty.
# Forms that appear in the battle are recorded as seen.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal sim_changed()
signal banner_changed(text: String)
signal ended()
signal settled(outcome: Dictionary)   # after every challenge: {run_id, battle_id, difficulty, won, ok, already, mark_gained, egg_marks, pending_quality, quality, egg, error, retryable}

const DEFAULT_PROFILE := "default"

var config = null
var sim = null
var viewer_side := "player"
var sim_factory: Callable    # (config, seed) -> sim; BattleSim.new when not set
var fixed_seed := 0          # when set, battle n uses fixed_seed + n
var match_index := 0

# Challenge and practice.
var progress = null           # progress_service.gd, challenges only
var pve_difficulty := ""      # not empty = challenge
var run_id := ""
var encounter: Dictionary = {}
var player_team: Array = []   # empty = config.teams.player
var opponent_team: Array = [] # empty = config.teams.opponent
var opponent_bonus: Dictionary = {}   # {start_stage, stat_mult}, written to match.seats[1]
var tactics_profile := ""     # empty = keep the core's default tactics
var opponent_tactics := true
var opening_terrain := ""     # terrain the opponent opens with; empty or neutral = none
var run_seed := 0             # battle seed issued by begin_pve
var battle_id := ""
var last_outcome: Dictionary = {}
var _pending_begin: Dictionary = {}   # begin_pve result for the next battle; empty on a rematch, which asks for a new one

var _events: Array = []
var _match_over := false
var _seen_forms: Array = []
var _banner_key := ""
var _banner_params: Dictionary = {}

static var _match_support := -1   # -1 not checked yet, 0 no, 1 yes


func _init(p_config = null, p_sim_factory: Callable = Callable()) -> void:
	config = p_config
	sim_factory = p_sim_factory


func setup_practice(team: Array) -> void:
	pve_difficulty = ""
	progress = null
	player_team = team.duplicate()


# begin_result must be a successful result of progress.begin_pve.
func setup_pve(p_progress, begin_result: Dictionary) -> void:
	progress = p_progress
	pve_difficulty = str(begin_result.get("difficulty", ""))
	_pending_begin = begin_result.duplicate(true)


func is_pve() -> bool:
	return progress != null and pve_difficulty != ""


# "" outside challenges.
func pve_strip_text() -> String:
	if not is_pve():
		return ""
	var key: String = str(encounter.get("npc_name_key", ""))
	var dkey := "progress.difficulty." + pve_difficulty
	return Loc.t("progress.battle.pve_strip", {
		"difficulty": Loc.t(dkey) if Loc.has_key(dkey) else pve_difficulty,
		"npc": Loc.t(key) if key != "" and Loc.has_key(key) else "",
	})


func start() -> void:
	_new_match()


func is_remote() -> bool:
	return false


func update(delta: float) -> void:
	# The save lock is a lease that has to be renewed during the battle.
	if progress != null and progress.has_method("poll"):
		progress.poll(delta)
	if sim == null:
		return
	sim.advance(delta)
	_collect()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func play_card(card_id: String, target: Dictionary) -> void:
	if sim == null:
		return
	sim.play_card(viewer_side, card_id, target)
	_collect()


func rematch() -> void:
	_new_match()
	sim_changed.emit()


func leave() -> void:
	_flush_seen()
	ended.emit()


func dispose() -> void:
	_flush_seen()
	sim = null
	_events.clear()


func get_banner() -> String:
	if _banner_key == "":
		return ""
	var params := _banner_params.duplicate()
	# Codes are stored and translated here, so the banner follows a language change.
	if params.has("reason_code"):
		var rkey := "progress.save.error." + str(params["reason_code"])
		params["reason"] = Loc.t(rkey if Loc.has_key(rkey) else "progress.save.error.write_failed")
		params.erase("reason_code")
	if params.has("egg_tier"):
		params["egg"] = EggUi.egg_label(str(params["egg_tier"]))
		params.erase("egg_tier")
	if params.has("duration_sec"):
		params["duration"] = EggUi.duration_text(int(params["duration_sec"]))
		params.erase("duration_sec")
	return Loc.t(_banner_key, params)


func _set_banner(key: String, params: Dictionary = {}) -> void:
	_banner_key = key
	_banner_params = params
	banner_changed.emit(get_banner())


func _new_match() -> void:
	_flush_seen()
	match_index += 1
	_match_over = false
	_seen_forms.clear()
	if _banner_key != "":
		_set_banner("")
	if config == null and not sim_factory.is_valid():
		config = BattleConfig.load_default()
	var rng_seed: int = fixed_seed + match_index if fixed_seed != 0 else int(Time.get_unix_time_from_system()) + match_index
	if is_pve():
		var begin: Dictionary = _pending_begin
		_pending_begin = {}
		if begin.is_empty():
			# Rematch: a new run and opponent, or the same run if the last one was never settled.
			begin = progress.begin_pve(pve_difficulty)
		if not bool(begin.get("ok", false)):
			# No new run (save locked by another tab, write failed): keep the old battle and say so.
			run_id = ""
			battle_id = ""
			_set_banner("progress.battle.pve_unavailable", {"reason_code": str(begin.get("error", "write_failed"))})
			return
		_apply_begin(begin)
		if run_seed != 0:
			rng_seed = run_seed
	var match_config = config
	if is_pve() and config != null and config.has_method("for_adventure"):
		match_config = config.for_adventure(progress.content.developer_mode)
	sim = sim_factory.call(match_config, rng_seed) if sim_factory.is_valid() else _make_sim(rng_seed, match_config)
	if is_pve() and run_id != "" and sim != null:
		# settle_pve reads the outcome from this instance only.
		progress.bind_battle(run_id, sim)
	_apply_tactics()
	_events.clear()
	_apply_opening_terrain()
	_collect()


# The opponent comes from encounter.solo.
func _apply_begin(begin: Dictionary) -> void:
	run_id = str(begin.get("run_id", ""))
	battle_id = str(begin.get("battle_id", run_id))
	pve_difficulty = str(begin.get("difficulty", pve_difficulty))
	run_seed = int(begin.get("seed", 0))
	var enc: Variant = begin.get("encounter", {})
	encounter = (enc as Dictionary).duplicate(true) if enc is Dictionary else {}
	var solo: Dictionary = encounter.get("solo", {}) if encounter.get("solo", {}) is Dictionary else {}
	var mine: Variant = begin.get("player_team", [])
	player_team = (mine as Array).duplicate() if mine is Array else []
	var theirs: Variant = solo.get("team", [])
	opponent_team = (theirs as Array).duplicate() if theirs is Array else []
	var bonus: Variant = solo.get("seat_bonus", {})
	opponent_bonus = (bonus as Dictionary).duplicate(true) if bonus is Dictionary else {}
	tactics_profile = str(solo.get("profile", DEFAULT_PROFILE))
	opponent_tactics = bool(solo.get("tactics_enabled", true))
	opening_terrain = str(encounter.get("terrain", ""))


# {} without custom teams, which means the teams from the config.
func match_spec() -> Dictionary:
	if player_team.is_empty() and opponent_team.is_empty():
		return {}
	var teams: Dictionary = config.section("teams") if config != null and config.has_method("section") else {}
	var mine: Array = player_team if not player_team.is_empty() else (teams.get("player", []) as Array)
	var theirs: Array = opponent_team if not opponent_team.is_empty() else (teams.get("opponent", []) as Array)
	var opp := {"side": "opponent", "team": "B", "roster": theirs.duplicate()}
	# Only values that differ from the default; the core clamps and validates them.
	if int(opponent_bonus.get("start_stage", 1)) > 1:
		opp["start_stage"] = int(opponent_bonus["start_stage"])
	var sm: Variant = opponent_bonus.get("stat_mult", null)
	if sm is Dictionary:
		for k in sm:
			if float((sm as Dictionary)[k]) != 1.0:
				opp["stat_mult"] = (sm as Dictionary).duplicate()
				break
	return {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": mine.duplicate()},
		opp,
	]}


static func core_supports_match() -> bool:
	if _match_support < 0:
		_match_support = 0
		var script: Script = BattleSim
		for m in script.get_script_method_list():
			if str(m.get("name", "")) == "_init" and (m.get("args", []) as Array).size() >= 4:
				_match_support = 1
	return _match_support == 1


func _make_sim(rng_seed: int, match_config):
	var spec := match_spec()
	if spec.is_empty():
		return BattleSim.new(match_config, rng_seed)
	if core_supports_match():
		return BattleSim.new(match_config, rng_seed, {}, spec)
	# Older cores: rewrite the teams in a copy, so the caller's config stays unchanged.
	var d: Dictionary = (match_config.data as Dictionary).duplicate(false)
	var teams: Dictionary = (d.get("teams", {}) as Dictionary).duplicate(true)
	var seats: Array = spec["seats"]
	teams["player"] = (seats[0] as Dictionary)["roster"]
	teams["opponent"] = (seats[1] as Dictionary)["roster"]
	d["teams"] = teams
	return BattleSim.new(BattleConfig.from_dict(d), rng_seed)


func resolve_profile(profile: String) -> String:
	if profile == "" or config == null or not config.has_method("section"):
		return DEFAULT_PROFILE
	var profiles: Dictionary = config.section("tactics_profiles")
	return profile if profiles.has(profile) else DEFAULT_PROFILE


# Laid once by the opponent; it lasts as long as the battle config says.
func _apply_opening_terrain() -> void:
	if sim == null or opening_terrain == "" or opening_terrain == "neutral" or not is_pve():
		return
	if sim.has_method("set_terrain"):
		sim.set_terrain(opening_terrain, "opponent")


func _apply_tactics() -> void:
	if sim == null or (tactics_profile == "" and not is_pve()):
		return
	if sim.has_method("set_tactics"):
		sim.set_tactics("opponent", opponent_tactics, resolve_profile(tactics_profile))
	elif sim.has_method("set_tactics_enabled"):
		sim.set_tactics_enabled("opponent", opponent_tactics)


func _collect() -> void:
	for ev in sim.drain_events():
		_events.append(ev)
		if ev is Dictionary and is_pve():
			_observe(ev as Dictionary)


# Records the forms that appear and settles once on battle_ended.
func _observe(ev: Dictionary) -> void:
	match str(ev.get("type", "")):
		"unit_spawned":
			var u = _unit(str(ev.get("unit_id", "")))
			var cid: String = str(ev.get("creature_id", u.creature_id if u != null else ""))
			var stage: int = int(u.evolution_stage) if u != null and "evolution_stage" in u else 1
			_note_seen(cid, stage)
		"evolved":
			var u = _unit(str(ev.get("unit_id", "")))
			if u != null:
				_note_seen(str(u.creature_id), int(ev.get("stage", 1)))
		"battle_ended":
			_on_battle_ended(ev)


func _unit(unit_id: String):
	if sim == null or not "units" in sim:
		return null
	return (sim.units as Dictionary).get(unit_id, null)


func _note_seen(family_id: String, stage: int) -> void:
	if progress == null or family_id == "":
		return
	var fid: String = progress.content.form_for(family_id, maxi(1, stage))
	if fid != "" and not _seen_forms.has(fid):
		_seen_forms.append(fid)


func _flush_seen() -> void:
	if progress != null and not _seen_forms.is_empty():
		progress.record_seen(_seen_forms.duplicate())
		_seen_forms.clear()


# For display only; the settlement checks the bound battle itself.
static func _event_player_won(ev: Dictionary) -> bool:
	if ev.has("winner_team") and str(ev["winner_team"]) != "":
		return str(ev["winner_team"]) == "A"
	return str(ev.get("winner", "")) == "player"


func _on_battle_ended(ev: Dictionary) -> void:
	if _match_over:
		return
	_match_over = true
	_flush_seen()
	var won: bool = _event_player_won(ev)
	var outcome := {"run_id": run_id, "battle_id": battle_id, "difficulty": pve_difficulty, "won": won, "ok": true, "already": false,
		"mark_gained": false, "egg_marks": 0, "pending_quality": [], "quality": 0, "egg": {}, "error": "", "retryable": false, "source_id": ""}
	if run_id != "":
		# Losses are settled as well, because that also clears the active run.
		var res: Dictionary = progress.settle_pve(run_id, sim)
		for k in ["ok", "won", "already", "mark_gained", "egg_marks", "pending_quality", "quality", "egg", "error", "retryable", "source_id", "dex_form", "dex_complete"]:
			if res.has(k) and res[k] != null:
				outcome[k] = res[k]
		_set_banner_for(res)
	last_outcome = outcome
	settled.emit(outcome)


# Progress and eggs are shown only after a successful write.
func _set_banner_for(res: Dictionary) -> void:
	if not bool(res.get("ok", false)):
		if bool(res.get("retryable", false)):
			_set_banner("progress.battle.save_failed")
		else:
			# Another tab replaced the save, this is no longer the current run, or the save is read-only: retrying would not help.
			_set_banner("progress.battle.not_recorded", {"reason_code": str(res.get("error", "write_failed"))})
		return
	if bool(res.get("already", false)):
		_set_banner("progress.battle.pve_already")
		return
	var egg: Variant = res.get("egg", {})
	if egg is Dictionary and not (egg as Dictionary).is_empty():
		_set_banner("progress.battle.egg", {"egg_tier": str((egg as Dictionary).get("tier", "")), "duration_sec": int((egg as Dictionary).get("duration_sec", 0))})
	elif bool(res.get("mark_gained", false)):
		var marks: int = int(res.get("egg_marks", 0))
		_set_banner("progress.battle.mark", {"marks": marks, "left": maxi(0, 3 - marks)})
	else:
		_set_banner("")
