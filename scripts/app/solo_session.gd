extends RefCounted

# 单人会话：本地 BattleSim，不访问服务器。每帧 advance 并收集 drain_events；HUD 的出牌请求直接调用 sim.play_card("player", …)。
# 公共接口与 remote_session.gd 一致，见该文件头注释。
#
# 三种用法：
# - 旧练习：SoloSession.new(cfg).start() —— 队伍取 config.teams，对手战术 AI 按 tactics.opponent_enabled。
# - 立即练习：setup_practice(team) —— 玩家队伍为编队结果，对手取 config.teams.opponent。
# - NPC 关卡 / 每日挑战：setup_stage(progress_service, id) —— id 为剧情关卡 id 或当天的每日挑战 id（daily:<UTC 日期>:<slot>）。
#   每局（含重赛）经 progress.begin_stage 取得 battle_id、对手队伍、战术画像与开场地形；battle_ended 且玩家获胜时调用
#   progress.settle，写入成功后才在横幅显示"孵蛋印记 2/3 · 再首通 1 个不同关卡获得蛋"或获得的蛋（稀有度文字 + 星数 + 孵化时长）；
#   对局中出现过的形态（上场、助战、对局内进化）记为"已遇见"。
# 对局构造：战斗核心支持契约第 1 节的 match 参数（BattleSim.new(config, seed, draw_seeds, match)）时用 1v1 match；
# 旧核心则复制配置并改写 teams。战术画像经 set_tactics(side, enabled, profile)，配置里没有该画像时回退 default。

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal sim_changed()
signal banner_changed(text: String)
signal ended()
signal settled(outcome: Dictionary)   # 关卡模式每局结束后：{stage_id, battle_id, won, ok, rewards, mark_gained, egg_marks, egg, error, …}

const DEFAULT_PROFILE := "default"

var config = null
var sim = null
var viewer_side := "player"
var sim_factory: Callable    # (config, seed) -> sim；无效时用 BattleSim.new
var fixed_seed := 0          # 非 0 时可复现：第 n 局种子 = fixed_seed + n
var match_index := 0

# 关卡 / 练习参数
var progress = null           # progress_service.gd（关卡模式）
var stage_id := ""
var player_team: Array = []   # 空 = config.teams.player
var opponent_team: Array = [] # 空 = config.teams.opponent
var tactics_profile := ""     # 空 = 不调用 set_tactics（沿用核心默认）
var opponent_tactics := true
var opening_terrain := ""     # 每日挑战的开场地形（空 / neutral = 无）
var battle_id := ""
var last_outcome: Dictionary = {}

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
	stage_id = ""
	progress = null
	player_team = team.duplicate()


# NPC 关卡：每局开战前向进度服务申请 battle_id
func setup_stage(p_progress, p_stage_id: String) -> void:
	progress = p_progress
	stage_id = p_stage_id


func is_stage() -> bool:
	return progress != null and stage_id != ""


func start() -> void:
	_new_match()


func is_remote() -> bool:
	return false


func update(delta: float) -> void:
	# 关卡对战期间也轮询单写者锁（存储租约模式靠轮询续期）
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
		params["reason"] = Loc.t("progress.save.error." + str(params["reason_code"]))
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
	if is_stage():
		var begin: Dictionary = progress.begin_stage(stage_id)
		if not bool(begin.get("ok", false)):
			# 关卡不可用（不应发生：单人中心只对可挑战关卡发 start_stage）：保留旧 sim，提示原因
			battle_id = ""
			_set_banner("progress.battle.stage_unavailable")
			return
		battle_id = str(begin["battle_id"])
		player_team = (begin.get("player_team", []) as Array).duplicate()
		opponent_team = (begin.get("opponent_team", []) as Array).duplicate()
		tactics_profile = str(begin.get("profile", DEFAULT_PROFILE))
		opponent_tactics = bool(begin.get("tactics_enabled", true))
		opening_terrain = str(begin.get("terrain", ""))
	# 每局换种子，避免重开后完全重复；需要复现时设置 fixed_seed
	var rng_seed: int = fixed_seed + match_index if fixed_seed != 0 else int(Time.get_unix_time_from_system()) + match_index
	sim = sim_factory.call(config, rng_seed) if sim_factory.is_valid() else _make_sim(rng_seed)
	if is_stage() and battle_id != "" and sim != null:
		# 结算凭证：本局 battle_id 与这个本地战斗核心实例绑定，settle 只读它的结局
		progress.bind_battle(battle_id, sim)
	_apply_tactics()
	_events.clear()
	_apply_opening_terrain()
	_collect()


# 1v1 match 描述（契约第 1 节）；没有自定义队伍时返回空（= 旧版 config.teams）
func match_spec() -> Dictionary:
	if player_team.is_empty() and opponent_team.is_empty():
		return {}
	var teams: Dictionary = config.section("teams") if config != null and config.has_method("section") else {}
	var mine: Array = player_team if not player_team.is_empty() else (teams.get("player", []) as Array)
	var theirs: Array = opponent_team if not opponent_team.is_empty() else (teams.get("opponent", []) as Array)
	return {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": mine.duplicate()},
		{"side": "opponent", "team": "B", "roster": theirs.duplicate()},
	]}


static func core_supports_match() -> bool:
	if _match_support < 0:
		_match_support = 0
		var script: Script = BattleSim
		for m in script.get_script_method_list():
			if str(m.get("name", "")) == "_init" and (m.get("args", []) as Array).size() >= 4:
				_match_support = 1
	return _match_support == 1


func _make_sim(rng_seed: int):
	var spec := match_spec()
	if spec.is_empty():
		return BattleSim.new(config, rng_seed)
	if core_supports_match():
		return BattleSim.new(config, rng_seed, {}, spec)
	# 旧核心：复制配置并改写 teams（不修改调用方传入的配置）
	var d: Dictionary = (config.data as Dictionary).duplicate(false)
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


# 每日挑战复用 NPC 地形模板：开局由对手方铺设一次（持续时间按战斗配置）
func _apply_opening_terrain() -> void:
	if sim == null or opening_terrain == "" or opening_terrain == "neutral" or not is_stage():
		return
	if sim.has_method("set_terrain"):
		sim.set_terrain(opening_terrain, "opponent")


func _apply_tactics() -> void:
	if sim == null or (tactics_profile == "" and not is_stage()):
		return
	if sim.has_method("set_tactics"):
		sim.set_tactics("opponent", opponent_tactics, resolve_profile(tactics_profile))
	elif sim.has_method("set_tactics_enabled"):
		sim.set_tactics_enabled("opponent", opponent_tactics)


func _collect() -> void:
	for ev in sim.drain_events():
		_events.append(ev)
		if ev is Dictionary and is_stage():
			_observe(ev as Dictionary)


# 关卡模式：记录出现过的形态；battle_ended 触发一次结算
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
	var outcome := {"stage_id": stage_id, "battle_id": battle_id, "won": won, "ok": true, "rewards": [], "already_settled": false, "first_clear": false,
		"mark_gained": false, "egg_marks": 0, "egg": {}, "error": "", "retryable": false}
	if won and battle_id != "":
		var res: Dictionary = progress.settle(stage_id, battle_id, sim)
		for k in ["ok", "rewards", "already_settled", "first_clear", "mark_gained", "egg_marks", "egg", "error", "retryable"]:
			outcome[k] = res.get(k, outcome[k])
		_set_banner_for(res)
	last_outcome = outcome
	settled.emit(outcome)


# 结算横幅：只在写入 / 读回成功后展示印记与蛋；失败时如实说明（可重试 → 去单人中心重试）
func _set_banner_for(res: Dictionary) -> void:
	var daily: bool = str(res.get("kind", "")) == "daily" or stage_id.begins_with("daily:")
	if not bool(res.get("ok", false)):
		if bool(res.get("retryable", false)):
			_set_banner("progress.battle.save_failed")
		else:
			# 不可重试（存档被其他页面替换、前置关卡不满足、更新版本只读…）：如实说明本局未记录，不提示去重试
			_set_banner("progress.battle.not_recorded", {"reason_code": str(res.get("error", "write_failed"))})
		return
	var egg: Dictionary = res.get("egg", {})
	if not egg.is_empty():
		_set_banner("progress.battle.daily_egg" if daily else "progress.battle.egg", {"egg_tier": str(egg.get("tier", "")), "duration_sec": int(egg.get("duration_sec", 0))})
	elif bool(res.get("mark_gained", false)):
		var marks: int = int(res.get("egg_marks", 0))
		_set_banner("progress.battle.daily_mark" if daily else "progress.battle.mark", {"marks": marks, "left": 3 - marks})
	elif bool(res.get("first_clear", false)):
		_set_banner("progress.battle.cleared")
	else:
		_set_banner("progress.battle.daily_replay" if daily else "progress.battle.replay_cleared")



