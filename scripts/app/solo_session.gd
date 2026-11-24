extends RefCounted

# 单人会话：本地 BattleSim，不访问服务器。每帧 advance 并收集 drain_events；HUD 的出牌请求直接调用 sim.play_card("player", …)。
# 公共接口与 remote_session.gd 一致，见该文件头注释。
#
# 三种用法：
# - 旧练习：SoloSession.new(cfg).start() —— 队伍取 config.teams，对手战术 AI 按 tactics.opponent_enabled。
# - 立即练习：setup_practice(team) —— 玩家队伍为编队结果，对手取 config.teams.opponent（不计进度）。
# - 随机 AI 挑战（接口约定 v6 第 6 节）：setup_pve(progress_service, begin_result) —— begin_result 为 progress.begin_pve 的返回值。
#   对手席位取 encounter.solo：roster = team、席位加成 seat_bonus（start_stage / stat_mult）写入 match.seats[1]、
#   战术画像 profile / tactics_enabled 经 set_tactics；encounter.terrain 非空时开局由对手方铺设；战斗种子 = begin_result.seed
#  （刷新后继续同一场得到同一局面）。开局后 progress.bind_battle(run_id, sim)；battle_ended（胜负都）调用
#   progress.settle_pve(run_id, sim)，写入成功后才在横幅显示"孵蛋进度 2/3：再赢 1 场获得蛋"或获得的蛋（稀有度文字 + 星数 + 孵化时长）；
#   写入失败（retryable）提示回单人中心重试。重赛：再次 begin_pve(同一难度) 签发新的一场（新 run_id、新对手）。
#   对局中出现过的形态（上场、助战、对局内进化）记为"已遇见"（预览阶段不记）。中途离开不结算，active_run 保留可继续。
# 对局构造：战斗核心支持 match 参数（BattleSim.new(config, seed, draw_seeds, match)）时用 1v1 match；
# 旧核心则复制配置并改写 teams（不支持席位加成）。战术画像经 set_tactics(side, enabled, profile)，配置里没有该画像时回退 default。

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal sim_changed()
signal banner_changed(text: String)
signal ended()
signal settled(outcome: Dictionary)   # 随机挑战每局结束后：{run_id, battle_id, difficulty, won, ok, already, mark_gained, egg_marks, pending_quality, quality, egg, error, retryable}

const DEFAULT_PROFILE := "default"

var config = null
var sim = null
var viewer_side := "player"
var sim_factory: Callable    # (config, seed) -> sim；无效时用 BattleSim.new
var fixed_seed := 0          # 非 0 时可复现：第 n 局种子 = fixed_seed + n
var match_index := 0

# 随机挑战 / 练习参数
var progress = null           # progress_service.gd（随机挑战模式）
var random_battle := false
var pve_difficulty := ""      # 非空 = 随机挑战模式
var run_id := ""
var encounter: Dictionary = {}
var player_team: Array = []   # 空 = config.teams.player
var opponent_team: Array = [] # 空 = config.teams.opponent
var opponent_bonus: Dictionary = {}   # 对手席位加成 {start_stage, stat_mult}（写入 match.seats[1]）
var tactics_profile := ""     # 空 = 不调用 set_tactics（沿用核心默认）
var opponent_tactics := true
var opening_terrain := ""     # 对手开场地形（空 / neutral = 无）
var run_seed := 0             # 随机挑战的战斗种子（begin_pve 签发）
var battle_id := ""
var last_outcome: Dictionary = {}
var _pending_begin: Dictionary = {}   # 下一局使用的 begin_pve 结果（首局 = setup_pve 传入；重赛时为空 → 重新 begin_pve）

var _events: Array = []
var _match_over := false
var _seen_forms: Array = []
var _banner_key := ""
var _banner_params: Dictionary = {}

static var _match_support := -1   # -1 未检测；0 / 1


func _init(p_config = null, p_sim_factory: Callable = Callable()) -> void:
	config = p_config
	sim_factory = p_sim_factory


# 立即练习：使用编队结果，对手为配置中的默认队伍
func setup_practice(team: Array) -> void:
	random_battle = false
	pve_difficulty = ""
	progress = null
	player_team = team.duplicate()


func setup_random() -> void:
	setup_practice([])
	random_battle = true


# 随机 AI 挑战：begin_result 为 progress.begin_pve(difficulty) 的成功结果（ok = true）
func setup_pve(p_progress, begin_result: Dictionary) -> void:
	random_battle = false
	progress = p_progress
	pve_difficulty = str(begin_result.get("difficulty", ""))
	_pending_begin = begin_result.duplicate(true)


func is_random_battle() -> bool:
	return random_battle


func is_pve() -> bool:
	return progress != null and pve_difficulty != ""


# 战场顶部条：AI 挑战 · 难度 · NPC（battle_screen 显示；非随机挑战为空）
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
	# 随机挑战期间也轮询单写者锁（存储租约模式靠轮询续期）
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
	# 原因 / 蛋稀有度 / 时长按代码在取文案时再本地化，切换语言后横幅跟着变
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
	if random_battle:
		var rng := RandomNumberGenerator.new()
		if fixed_seed == 0:
			rng.randomize()
			rng_seed = rng.seed
		else:
			rng.seed = rng_seed
		var pool: Array = config.section("creatures").keys()
		var picked: Array = []
		for slot in mini(pool.size(), 6):
			picked.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
		player_team = picked.slice(0, 3)
		opponent_team = picked.slice(3, 6)
	elif is_pve():
		var begin: Dictionary = _pending_begin
		_pending_begin = {}
		if begin.is_empty():
			# 重赛：同一难度签发新的一场（上一场已结算 → 新 run_id / 新对手；未结算 → 原样继续同一场）
			begin = progress.begin_pve(pve_difficulty)
		if not bool(begin.get("ok", false)):
			# 无法开新的一场（另一页面持有写锁 / 写盘失败…）：保留旧 sim，如实说明，不开战
			run_id = ""
			battle_id = ""
			_set_banner("progress.battle.pve_unavailable", {"reason_code": str(begin.get("error", "write_failed"))})
			return
		_apply_begin(begin)
		if run_seed != 0:
			rng_seed = run_seed
	var match_config = config.for_adventure() if is_pve() and config != null and config.has_method("for_adventure") else config
	sim = sim_factory.call(match_config, rng_seed) if sim_factory.is_valid() else _make_sim(rng_seed, match_config)
	if is_pve() and run_id != "" and sim != null:
		# 结算凭证：本局 run_id 与这个本地战斗核心实例绑定，settle_pve 只读它的结局
		progress.bind_battle(run_id, sim)
	_apply_tactics()
	_events.clear()
	_apply_opening_terrain()
	_collect()


# begin_pve 结果 → 本局参数（对手取 encounter.solo）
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


# 1v1 match 描述（契约第 1 节）；没有自定义队伍时返回空（= 旧版 config.teams）
func match_spec() -> Dictionary:
	if player_team.is_empty() and opponent_team.is_empty():
		return {}
	var teams: Dictionary = config.section("teams") if config != null and config.has_method("section") else {}
	var mine: Array = player_team if not player_team.is_empty() else (teams.get("player", []) as Array)
	var theirs: Array = opponent_team if not opponent_team.is_empty() else (teams.get("opponent", []) as Array)
	var opp := {"side": "opponent", "team": "B", "roster": theirs.duplicate()}
	# 席位加成（契约 v6 第 3 节）：只写入非缺省项（全缺省 = 旧行为）；数值由战斗核心夹取与校验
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
	# 旧核心：复制配置并改写 teams（不修改调用方传入的配置）
	var d: Dictionary = (match_config.data as Dictionary).duplicate(false)
	var teams: Dictionary = (d.get("teams", {}) as Dictionary).duplicate(true)
	var seats: Array = spec["seats"]
	teams["player"] = (seats[0] as Dictionary)["roster"]
	teams["opponent"] = (seats[1] as Dictionary)["roster"]
	d["teams"] = teams
	return BattleSim.new(BattleConfig.from_dict(d), rng_seed)


# 配置中有该战术画像时用它，否则回退 default（核心尚未提供画像时同样安全）
func resolve_profile(profile: String) -> String:
	if profile == "" or config == null or not config.has_method("section"):
		return DEFAULT_PROFILE
	var profiles: Dictionary = config.section("tactics_profiles")
	return profile if profiles.has(profile) else DEFAULT_PROFILE


# 随机挑战的开场地形：开局由对手方铺设一次（持续时间按战斗配置）
func _apply_opening_terrain() -> void:
	if sim == null or opening_terrain == "" or opening_terrain == "neutral" or not is_pve():
		return
	if sim.has_method("set_terrain"):
		sim.set_terrain(opening_terrain, "opponent")


func _apply_tactics() -> void:
	if sim == null or (tactics_profile == "" and not is_pve() and not random_battle):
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


# 随机挑战：记录出现过的形态；battle_ended 触发一次结算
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


# 本局对玩家而言是否获胜（只用于展示；结算由进度服务直接读战斗核心实例核验）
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
		# 胜负都结算：失败也清空 active_run（losses +1）；胜负以绑定的 sim 为准
		var res: Dictionary = progress.settle_pve(run_id, sim)
		for k in ["ok", "won", "already", "mark_gained", "egg_marks", "pending_quality", "quality", "egg", "error", "retryable", "source_id"]:
			if res.has(k) and res[k] != null:
				outcome[k] = res[k]
		_set_banner_for(res, won)
	last_outcome = outcome
	settled.emit(outcome)


# 结算横幅：只在写入 / 读回成功后展示孵蛋进度与蛋；失败时如实说明（可重试 → 去单人中心重试）
func _set_banner_for(res: Dictionary, event_won: bool) -> void:
	if not bool(res.get("ok", false)):
		if bool(res.get("retryable", false)):
			_set_banner("progress.battle.save_failed")
		else:
			# 不可重试（存档被其他页面替换、不是当前这一场、更新版本只读…）：如实说明本局未记录，不提示去重试
			_set_banner("progress.battle.not_recorded", {"reason_code": str(res.get("error", "write_failed"))})
		return
	if bool(res.get("already", false)):
		_set_banner("progress.battle.pve_already")
		return
	if not bool(res.get("won", event_won)):
		_set_banner("progress.battle.pve_lost")
		return
	var egg: Variant = res.get("egg", {})
	if egg is Dictionary and not (egg as Dictionary).is_empty():
		_set_banner("progress.battle.egg", {"egg_tier": str((egg as Dictionary).get("tier", "")), "duration_sec": int((egg as Dictionary).get("duration_sec", 0))})
	elif bool(res.get("mark_gained", false)):
		var marks: int = int(res.get("egg_marks", 0))
		_set_banner("progress.battle.mark", {"marks": marks, "left": maxi(0, 3 - marks)})
	else:
		_set_banner("")
