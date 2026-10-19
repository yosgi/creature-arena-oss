extends RefCounted

# 单人练习会话：本地 BattleSim（tactics.opponent_enabled 决定对手战术 AI），不访问服务器。
# 每帧 advance 并收集 drain_events；HUD 的出牌请求直接调用 sim.play_card("player", …)。
# 公共接口与 remote_session.gd 一致，见该文件头注释。

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

signal sim_changed()
signal banner_changed(text: String)
signal ended()

var config = null
var sim = null
var viewer_side := "player"
var sim_factory: Callable    # (config, seed) -> sim；无效时用 BattleSim.new
var fixed_seed := 0          # 非 0 时可复现：第 n 局种子 = fixed_seed + n
var match_index := 0

var _events: Array = []


func _init(p_config = null, p_sim_factory: Callable = Callable()) -> void:
	config = p_config
	sim_factory = p_sim_factory


func start() -> void:
	_new_match()


func is_remote() -> bool:
	return false


func update(delta: float) -> void:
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
	ended.emit()


func dispose() -> void:
	sim = null
	_events.clear()


func get_banner() -> String:
	return ""


func _new_match() -> void:
	match_index += 1
	if config == null and not sim_factory.is_valid():
		config = BattleConfig.load_default()
	# 每局换种子，避免重开后完全重复；需要复现时设置 fixed_seed
	var rng_seed: int = fixed_seed + match_index if fixed_seed != 0 else int(Time.get_unix_time_from_system()) + match_index
	sim = sim_factory.call(config, rng_seed) if sim_factory.is_valid() else BattleSim.new(config, rng_seed)
	_events.clear()
	_collect()


func _collect() -> void:
	for ev in sim.drain_events():
		_events.append(ev)
