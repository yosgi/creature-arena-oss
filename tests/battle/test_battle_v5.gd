extends SceneTree

# 战斗核心 v5 headless 测试（契约 docs/v5_contract.md 第 1 节，交接文档第 1、2、3、4.1、5、8 节）：
# 常驻换人牌（固定 ID / 首位 / 不消耗 / 不入池 / 不回收 / swap_cooldown / 快照去重 / 2v2 各自一张）、战术 AI 换人门槛与防来回换、
# 进化保留已损 HP（满血 / 损 20 / 1 HP / 三阶连续 / 治疗后 / DOT 附近 / 快照重建 / 确定性）、低血进化评估、
# 伙伴削弱（时长 / 冷却 / 伤害 / 治疗护盾 / 抽牌进度 / 地形上限 / 受伤正常 / 不加速自身绝招）、暴击（公开流、阶段、免暴击、重放）、
# 无隐藏命中骰、状态框架（阶段 / 层数 / 刷新 / clear_on / 控制与免疫 / 保护）、效果类招式与单位 AI、招式库合并、体型半径、合作剧情 match。
#   godot --headless --path . -s res://tests/battle/test_battle_v5.gd
# 失败时 printerr 并以 1 退出；全部通过打印 PASS 汇总并以 0 退出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
const Serde := preload("res://scripts/net/serde.gd")

# v5 新增 / 变化的事件字段（其余事件的字段由旧套件覆盖）
const EVENT_FIELDS := {
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier", "shielded", "critical", "by_partner"],
	"status_applied": ["unit_id", "side", "status", "duration", "source_id", "stacks", "move_id"],
	"status_stacks_changed": ["unit_id", "side", "status", "stacks", "duration", "source_id", "move_id"],
	"status_expired": ["unit_id", "side", "status", "reason"],
	"protect_blocked": ["unit_id", "side", "source_id", "move_id"],
	"status_no_effect": ["unit_id", "side", "status", "source_id", "move_id"],  # 招式状态被属性免疫拒绝（寄生种子对草属性）
	# v7 个性与定位 AI
	"identity_proc": ["unit_id", "side", "family", "form", "identity_key", "rule_id", "effects", "target_id", "position", "vfx", "sfx"],
	"zone_spawned": ["zone_id", "def_id", "unit_id", "side", "position", "radius", "duration", "affects", "vfx"],
	"zone_expired": ["zone_id", "def_id", "unit_id", "side", "position", "reason"],
	"knockback": ["unit_id", "side", "source_id", "from", "to", "distance", "duration", "kind"],
	"blink": ["unit_id", "side", "from", "to", "mode"],
	"ai_decision": ["unit_id", "side", "decision", "target_id"],
	"evolved": ["side", "unit_id", "stage", "max_stage", "name_key", "auto_signature_unlocked", "max_hp", "hp", "visual_scale", "radius"],
}
const EXPIRE_REASONS := ["expired", "woke", "replaced", "swap", "faint"]
const COOP_A1 := ["pikachu", "squirtle", "bulbasaur"]
const COOP_A2 := ["charmander", "geodude", "abra"]

const EvolutionFixture := preload("res://tests/support/evolution_fixture.gd")

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _current_test: String = ""


func _initialize() -> void:
	var config = BattleConfig.load_default()
	EvolutionFixture.begin_at_form(config, "pikachu", "pikachu")
	_base = config.data
	_check(not _base.is_empty(), "config loads")
	_run("persistent_swap_card", _test_swap_persistent)
	_run("persistent_swap_snapshot_dedupe", _test_swap_snapshot)
	_run("persistent_swap_2v2", _test_swap_2v2)
	_run("tactics_swap_gating", _test_tactics_swap_gating)
	_run("tactics_no_ping_pong_matches", _test_tactics_no_ping_pong)
	_run("evolve_keeps_lost_hp", _test_evolve_hp)
	_run("evolve_near_heal_dot_and_snapshot", _test_evolve_heal_dot_snapshot)
	_run("evolve_deterministic", _test_evolve_deterministic)
	_run("tactics_low_hp_evolve", _test_evolve_ai)
	_run("partner_config_and_timing", _test_partner_config)
	_run("partner_damage_and_draw_mult", _test_partner_damage)
	_run("partner_support_and_field", _test_partner_support)
	_run("partner_no_signature_accel", _test_partner_signature)
	_run("partner_status_effects_mult", _test_partner_status_effects)
	_run("crit_rates_and_mult", _test_crit)
	_run("crit_replay_1v1_2v2", _test_crit_replay)
	_run("no_hidden_hit_roll", _test_no_hidden_hit_roll)
	_run("status_stages_and_stacks", _test_status_stages)
	_run("status_clear_on_and_snapshot", _test_status_clear_snapshot)
	_run("control_statuses", _test_control)
	_run("rooted_movement_and_dash", _test_rooted)
	_run("control_no_chain", _test_control_no_chain)
	_run("protect_barrier", _test_protect)
	_run("effect_moves_ai", _test_effect_moves_ai)
	_run("effect_moves_no_draw_progress", _test_effect_no_draw)
	_run("canon_moves_merge", _test_canon_merge)
	_run("config_fingerprint_tracks_canon", _test_config_fingerprint)
	_run("basic_attack_weight", _test_basic_attack_weight)
	_run("body_scale_radius", _test_body_scale)
	_run("coop_match", _test_coop)
	_run("snapshot_v5_roundtrip", _test_snapshot_v5)
	# v6 席位加成（契约 v6 第 3 节）
	_run("seat_bonus_default_unchanged", _test_seat_bonus_default)
	_run("seat_bonus_start_stage", _test_seat_bonus_stage)
	_run("seat_bonus_stat_mult", _test_seat_bonus_mult)
	_run("seat_bonus_invalid_input", _test_seat_bonus_invalid)
	_run("seat_bonus_snapshot_and_replay", _test_seat_bonus_snapshot)
	if _failures.is_empty():
		print("PASS test_battle_v5: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_battle_v5: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


# ---------------------------------------------------------------- 工具

func _run(name: String, fn: Callable) -> void:
	_current_test = name
	var before := _failures.size()
	fn.call()
	print("%s %s" % ["ok  " if _failures.size() == before else "FAIL", name])


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append("[%s] %s" % [_current_test, msg])
	return cond


func _cfg(mutate: Callable = Callable()):
	var d: Dictionary = _base.duplicate(true)
	if mutate.is_valid():
		mutate.call(d)
	return BattleConfig.from_dict(d)


func _new_sim(rng_seed: int = 1, mutate: Callable = Callable(), tactics: bool = false):
	var sim = BattleSim.new(_cfg(mutate), rng_seed)
	sim.set_tactics_enabled("opponent", tactics)
	return sim


# 资源、蓄力、木桶都不自然发生，测试精确控制。
func _quiet(d: Dictionary) -> void:
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	(res["pokeballs"] as Dictionary)["on_damage_taken_per_hp_ratio"] = 0.0
	# 行动改为常驻后已没有 resources.draw；直接写会报错，整个 _cfg 失效（伤害浮动与暴击都回到默认值）
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
		(res["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = [100000.0, 100000.0, 100000.0]
	(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0


func _exact(d: Dictionary) -> void:
	_quiet(d)
	(d["damage"] as Dictionary)["variance"] = 0.0
	((d["combat"] as Dictionary)["crit"] as Dictionary)["stage_rates"] = [0.0, 0.0, 0.0, 0.0]


func _drain(sim) -> Array:
	var evs: Array = sim.drain_events()
	for ev in evs:
		_validate_event(sim, ev)
	return evs


func _validate_event(sim, ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if typeof(ev.get("time")) != TYPE_FLOAT or typeof(ev.get("tick")) != TYPE_INT or int(ev["tick"]) > sim.tick:
		_check(false, "%s bad time/tick" % type)
	if not EVENT_FIELDS.has(type):
		return
	for field in EVENT_FIELDS[type]:
		if not ev.has(field):
			_check(false, "%s missing field %s" % [type, field])
	match type:
		"damage":
			if typeof(ev.get("critical")) != TYPE_BOOL:
				_check(false, "damage.critical not bool")
		"status_expired":
			if not EXPIRE_REASONS.has(String(ev.get("reason"))):
				_check(false, "status_expired bad reason %s" % ev.get("reason"))


func _step_seconds(sim, seconds: float, sink: Array = []) -> void:
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		sim.step()
		sink.append_array(_drain(sim))


func _settle(sim, sink: Array = []) -> void:
	for i in 600:
		var busy := false
		for u in sim.all_on_field_units():
			if u.state == "entering":
				busy = true
		if not busy:
			return
		sim.step()
		sink.append_array(_drain(sim))


func _find(evs: Array, type: String, filter: Dictionary = {}) -> Array:
	var out: Array = []
	for ev in evs:
		if String(ev["type"]) != type:
			continue
		var ok := true
		for k in filter:
			if ev.get(k) != filter[k]:
				ok = false
				break
		if ok:
			out.append(ev)
	return out


func _give(sim, side: String, def_id: String) -> String:
	return String(sim.rules.add_card(sim, side, def_id, "start")["card_id"])


func _set_balls(sim, side: String, n: int) -> void:
	sim.rules.sides[side]["pokeballs"] = n


func _balls(sim, side: String) -> int:
	return int(sim.get_side_state(side)["pokeballs"])


func _immortal(sim) -> void:
	for uid in sim.units:
		sim.units[uid].max_hp = 100000
		sim.units[uid].hp = 100000


func _play(sim, side: String, def_id: String, target: Dictionary = {}) -> bool:
	_set_balls(sim, side, maxi(_balls(sim, side), 5))
	var cid := _give(sim, side, def_id)
	var ok: bool = sim.play_card(side, cid, target)
	_check(ok, "setup: play %s %s (%s)" % [side, def_id, sim.can_play_card(side, cid, target)])
	return ok


func _settle_partner(sim, side: String, sink: Array = []) -> void:
	for i in 120:
		var p = sim.get_partner_unit(side)
		if p == null or p.state != "entering":
			return
		sim.step()
		sink.append_array(_drain(sim))


# 主战互相在射程内、不倒地、对手不移动。
func _pin(sim) -> void:
	_immortal(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 380)
	en.position = Vector2(240, 250)
	en.base_speed = 0.0
	en.speed = 0.0


func _stage_entry(cid: String, stage: int) -> Dictionary:
	for e in _base["creatures"][cid]["evolution"]["stages"]:
		if int(e["stage"]) == stage:
			return e
	return {}


func _swap_slots(sim, side: String) -> int:
	var n := 0
	for c in sim.get_hand(side):
		if String(c["kind"]) == "swap":
			n += 1
	return n


# ---------------------------------------------------------------- 1.1 常驻换人牌

func _test_swap_persistent() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var hand: Array = sim.get_hand("player")
	_check(String(hand[0]["card_id"]) == "player_swap" and String(hand[0]["kind"]) == "swap" and _swap_slots(sim, "player") == 1, "exactly one swap, first slot, fixed id")
	var size0: int = hand.size()
	var cost: int = int(_base["cards"]["swap"]["cost"])
	_check(cost == 1, "swap costs 1 ball")
	var out_id := String(sim.active["player"])
	_check(sim.play_card("player", "player_swap", {}), "first swap")
	var evs := _drain(sim)
	_check(_find(evs, "card_played", {"card_id": "player_swap", "kind": "swap"}).size() == 1, "card_played for persistent swap")
	_check(_find(evs, "card_drawn").is_empty() and _find(evs, "card_recycled").is_empty(), "no draw / recycle on swap")
	_check(_balls(sim, "player") == 5 - cost and sim.get_hand("player").size() == size0 and String(sim.get_hand("player")[0]["card_id"]) == "player_swap", "swap stays in slot 1, ball paid")
	_settle(sim)
	# 最短间隔
	var check: Dictionary = sim.can_play_card("player", "player_swap", {})
	_check(not bool(check["ok"]) and String(check["reason"]) == "swap_cooldown", "swap_cooldown within min_interval (%s)" % check["reason"])
	_check(float(sim.get_side_state("player")["swap_cooldown"]) > 0.0, "side state exposes swap_cooldown")
	for e in sim.card_targets("player", "player_swap"):
		if String(e["unit_id"]) != out_id or true:
			_check(String(e["reason"]) == "swap_cooldown" or String(e["reason"]) == "fainted", "card_targets reason swap_cooldown (%s)" % e["reason"])
	_check(not sim.play_card("player", "player_swap", {}), "rejected during swap_cooldown")
	var rej := _find(_drain(sim), "card_rejected", {"reason": "swap_cooldown"})
	_check(rej.size() == 1 and _balls(sim, "player") == 5 - cost, "card_rejected swap_cooldown, no ball spent")
	_step_seconds(sim, float(_base["cards"]["swap"]["min_interval"]))
	_check(sim.play_card("player", "player_swap", {"unit_id": out_id}), "second swap after interval")
	_drain(sim)
	_check(_balls(sim, "player") == 5 - 2 * cost and String(sim.get_hand("player")[0]["card_id"]) == "player_swap" and _swap_slots(sim, "player") == 1, "two swaps -> two balls, same card")
	_settle(sim)
	# 主战倒地自动换人：不扣球、不动卡牌
	var balls := _balls(sim, "player")
	sim._on_fainted(sim.get_active_unit("player"))
	var fe := _drain(sim)
	_check(_find(fe, "unit_swapped", {"side": "player", "forced": true}).size() == 1, "forced swap on faint")
	_check(_balls(sim, "player") == balls and _find(fe, "card_played").is_empty() and String(sim.get_hand("player")[0]["card_id"]) == "player_swap", "forced swap: no ball, card untouched")
	# 后备全倒：置灰而非消失
	_settle(sim)
	for u in sim.get_bench_units("player"):
		u.hp = 0
		u.state = "fainted"
	sim.step()
	_drain(sim)
	_check(String(sim.get_hand("player")[0]["card_id"]) == "player_swap", "swap stays when bench is gone")
	_check(String(sim.can_play_card("player", "player_swap", {})["reason"]) == "no_bench", "greyed with no_bench")
	# add_card 不建第二张
	var again: Dictionary = sim.rules.add_card(sim, "player", "swap", "natural")
	_check(String(again["card_id"]) == "player_swap" and _swap_slots(sim, "player") == 1, "add_card(swap) returns the persistent instance")
	# 任意抽牌序列都抽不到 swap
	var sim2 = _new_sim(9, _quiet)
	var drew_swap := false
	for i in 4000:
		if sim2.rules._pick_draw(sim2, "player") == "swap":
			drew_swap = true
	_check(not drew_swap, "swap never drawn (4000 picks)")
	# 8567ac4（docs/v8_fixed_actions.md）：没有 resources.draw、不再抽随机牌；手牌只有常驻操作
	var sim3 = _new_sim(10)
	var evs3: Array = []
	_step_seconds(sim3, 6.0, evs3)
	_check(not _base["resources"].has("draw") and _find(evs3, "card_drawn").is_empty(), "no natural draws over time")
	# random_hand_count 是旧字段名：现在数的是常驻的护盾 / 伙伴 / 进化三个操作（不含换人与绝招）
	var kinds3: Array = []
	for c in sim3.get_hand("player"):
		if String(c["kind"]) != "signature":
			kinds3.append(String(c["kind"]))
	_check(kinds3 == ["swap", "shield", "partner", "evolve"] and int(sim3.get_side_state("player")["random_hand_count"]) == 3 and _swap_slots(sim3, "player") == 1, "hand stays the four fixed actions (%s)" % str(kinds3))


func _test_swap_snapshot() -> void:
	var sim = _new_sim(2, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	_check(sim.play_card("player", "player_swap", {}), "swap")
	_step_seconds(sim, 1.0)
	var snap: Dictionary = Serde.from_json(Serde.to_json(sim.snapshot("player"))) as Dictionary
	var mirror = BattleSim.new(_cfg(_quiet), 99)
	mirror.load_snapshot(snap)
	var mh: Array = mirror.get_hand("player")
	_check(mh.size() == sim.get_hand("player").size() and String(mh[0]["card_id"]) == "player_swap", "mirror: swap first, same hand size")
	_check(mirror.get_card_cost("player_swap", "player") == sim.get_card_cost("player_swap", "player"), "same cost")
	for c in sim.get_hand("player"):
		var a: Dictionary = sim.can_play_card("player", String(c["card_id"]), {})
		var b: Dictionary = mirror.can_play_card("player", String(c["card_id"]), {})
		_check(String(a["reason"]) == String(b["reason"]), "mirror can_play %s: %s == %s" % [c["card_id"], a["reason"], b["reason"]])
	_check(int(mirror.get_side_state("opponent")["random_hand_count"]) == int(sim.get_side_state("opponent")["random_hand_count"]), "hidden random_hand_count mirrored")
	_check(int(mirror.get_side_state("opponent")["hand_count"]) == int(sim.get_side_state("opponent")["hand_count"]), "hidden hand_count mirrored")
	# 重连多次：ID 与槽位不变
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))) as Dictionary)
	_check(String(mirror.get_hand("player")[0]["card_id"]) == "player_swap" and _swap_slots(mirror, "player") == 1, "reload keeps one swap")
	# 去重：快照里重复 / 异 ID 的 swap 合并成唯一的 player_swap 且在首位
	var dup: Dictionary = snap.duplicate(true)
	var h: Array = dup["hand"]
	var first_swap: Dictionary = (h[0] as Dictionary).duplicate()
	var fake: Dictionary = first_swap.duplicate()
	fake["card_id"] = "player_c99"
	h.remove_at(0)
	h.append(first_swap)
	h.append(fake)
	mirror.load_snapshot(dup)
	_check(_swap_slots(mirror, "player") == 1 and String(mirror.get_hand("player")[0]["card_id"]) == "player_swap", "duplicate swaps deduped, first slot")
	# 旧快照没有 swap：补建
	var old: Dictionary = snap.duplicate(true)
	var oh: Array = []
	for c in old["hand"]:
		if String((c as Dictionary)["kind"]) != "swap":
			oh.append(c)
	old["hand"] = oh
	mirror.load_snapshot(old)
	_check(String(mirror.get_hand("player")[0]["card_id"]) == "player_swap", "missing swap restored on load")


func _test_swap_2v2() -> void:
	var sim = BattleSim.new(_cfg(_quiet), 3, {}, BattleSim.default_match(_cfg(), "2v2"))
	_settle(sim)
	for side in ["a1", "a2", "b1", "b2"]:
		_check(String(sim.get_hand(side)[0]["card_id"]) == "%s_swap" % side and _swap_slots(sim, side) == 1, "%s has its own persistent swap" % side)
		_set_balls(sim, side, 5)
	_check(String(sim.can_play_card("a1", "a2_swap", {})["reason"]) == "card_not_in_hand", "cannot play a teammate's swap")
	_check(String(sim.can_play_card("a1", "a1_swap", {"unit_id": "a2_1"})["reason"]) == "invalid_target", "cannot swap a teammate's unit")
	_check(sim.play_card("a1", "a1_swap", {}) and sim.play_card("a2", "a2_swap", {}), "both seats swap independently")
	_check(String(sim.can_play_card("a1", "a1_swap", {})["reason"]) != "" and _balls(sim, "a1") == 4 and _balls(sim, "a2") == 4, "per-seat cost / cooldown")


func _test_tactics_swap_gating() -> void:
	# 同物种两只：排除属性克制带来的收益，只看 HP 收益；唯一后备就是刚换下的单位
	var sim = _new_sim(4, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["pikachu", "pikachu"])
	_settle(sim)
	_pin(sim)
	var foe = sim.get_active_unit("opponent")
	for mid in foe.move_ids:
		foe.move_cooldowns[mid] = 1000000.0
	sim.set_tactics("player", true, "default")
	var cfg: Dictionary = TacticsAI.resolve_params(sim.config, "default")
	var interval: float = float(cfg["swap_min_interval"])
	_check(float(cfg["swap_gain_threshold"]) > 0.0 and interval > 0.0, "profile has swap_gain_threshold / swap_min_interval")
	var me = sim.get_active_unit("player")
	var other = sim.units["player_1"]
	# 8567ac4：固定操作常驻，手里还有伙伴 / 进化 / 护盾；AI 会先把唯一后备召成伙伴（之后 no_bench）。
	# 本测试只看换人门槛，所以和原先只有常驻换人牌时一样，只留换人操作
	var only_swap: Array = []
	for c in sim.get_hand("player"):
		if String(c["kind"]) == "swap":
			only_swap.append(c)
	sim.rules.sides["player"]["hand"] = only_swap
	other.max_hp = 1000
	other.hp = 450
	me.max_hp = 1000
	me.hp = 300
	_set_balls(sim, "player", 5)
	var ai = sim._tactics["player"]
	_drain(sim)
	ai.decide(sim)
	_check(_find(_drain(sim), "card_played", {"kind": "swap"}).is_empty(), "gain 0.15 < threshold: no swap")
	other.hp = 900
	ai.decide(sim)
	var played := _find(_drain(sim), "card_played", {"kind": "swap"})
	_check(played.size() == 1, "healthy bench (gain 0.6): swap")
	if played.is_empty():
		return
	# 新上场的单位立刻低血、刚换下的单位很健康：min_interval 内不换，2 × 间隔内也不换回
	other.hp = 100
	me.hp = 999
	var evs: Array = []
	ai.decide(sim)
	evs.append_array(_drain(sim))
	_step_seconds(sim, interval + 0.5, evs)
	other.hp = 100
	_step_seconds(sim, interval - 1.0, evs)
	_check(_find(evs, "card_played", {"kind": "swap"}).is_empty(), "no swap back within 2 x swap_min_interval")
	other.hp = 100
	_step_seconds(sim, 2.0, evs)
	var sb := _find(evs, "card_played", {"kind": "swap"})
	_check(sb.size() == 1 and float(sb[0]["time"]) >= float(played[0]["time"]) + 2.0 * interval - 0.05, "swap back allowed only after the lock (%s)" % str(sb))


# 战术 AI 对战：同席位手动换人间隔 ≥ swap_min_interval，2 × 间隔内不换回刚换下的单位。
func _test_tactics_no_ping_pong() -> void:
	var interval: float = float(_base["tactics_profiles"]["default"]["swap_min_interval"])
	var swaps := 0
	var bad_gap := 0
	var ping_pong := 0
	for s in range(1, 11):
		var sim = BattleSim.new(_cfg(), 500 + s)
		sim.set_tactics("player", true, "default")
		sim.set_tactics("opponent", true, "default")
		var last := {}
		var last_out := {}
		while not sim.is_over and sim.elapsed < 200.0:
			sim.step()
			for ev in sim.drain_events():
				if String(ev["type"]) != "unit_swapped" or bool(ev["forced"]):
					continue
				var side := String(ev["side"])
				swaps += 1
				if last.has(side):
					if float(ev["time"]) - float(last[side]) < interval - 0.05:
						bad_gap += 1
					if String(ev["in_id"]) == String(last_out[side]) and float(ev["time"]) - float(last[side]) < 2.0 * interval - 0.05:
						ping_pong += 1
				last[side] = float(ev["time"])
				last_out[side] = String(ev["out_id"])
	print("  tactics swaps over 10 matches: %d (gap violations %d, ping-pong %d)" % [swaps, bad_gap, ping_pong])
	_check(swaps > 0, "tactics still swaps")
	_check(bad_gap == 0, "manual swaps respect swap_min_interval")
	_check(ping_pong == 0, "no back-and-forth swapping")


# ---------------------------------------------------------------- 1.2 进化 HP

func _evolve_case(cid: String, hp_lost: int, label: String) -> void:
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = [cid, "squirtle", "bulbasaur"])
	_settle(sim)
	var u = sim.get_active_unit("player")
	u.hp = maxi(1, u.max_hp - hp_lost)
	var lost: int = u.max_hp - u.hp
	u.signature_charge = 0.4
	sim.apply_shield(u, 5.0, 0.3)
	sim.apply_status(u, "atk_up", 5.0, "test")
	_drain(sim)
	_check(_play(sim, "player", "evolve"), "%s evolve" % label)
	var ev := _find(_drain(sim), "evolved", {"unit_id": u.id})
	var expect := clampi(u.max_hp - lost, 1, u.max_hp)
	_check(u.hp == expect and u.max_hp - u.hp == mini(lost, u.max_hp - 1), "%s: lost %d kept -> %d/%d" % [label, lost, u.hp, u.max_hp])
	_check(ev.size() == 1 and int(ev[0]["hp"]) == u.hp and int(ev[0]["max_hp"]) == u.max_hp, "%s: evolved event carries new hp/max_hp" % label)
	_check(u.has_shield() and u.has_status("atk_up") and is_equal_approx(u.signature_charge, 0.4), "%s: shield / status / signature cd kept" % label)


func _test_evolve_hp() -> void:
	_evolve_case("pikachu", 0, "full HP")
	_evolve_case("pikachu", 20, "lost 20")
	_evolve_case("pikachu", 100000, "1 HP")
	# 三阶连续两次：每次都按进化前 max_hp − hp
	var sim = _new_sim(6, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["charmander", "squirtle", "bulbasaur"])
	_settle(sim)
	var ch = sim.get_active_unit("player")
	ch.hp = ch.max_hp - 30
	_check(_play(sim, "player", "evolve") and ch.evolution_stage == 2 and ch.max_hp - ch.hp == 30, "3-stage first evolve keeps 30 lost (%d/%d)" % [ch.hp, ch.max_hp])
	ch.hp -= 10
	_check(_play(sim, "player", "evolve") and ch.evolution_stage == 3 and ch.max_hp - ch.hp == 40, "3-stage second evolve keeps 40 lost (%d/%d)" % [ch.hp, ch.max_hp])
	var base_max: int = int(_base["creatures"]["charmander"]["max_hp"])
	_check(ch.max_hp == int(round(float(base_max) * float(_stage_entry("charmander", 3)["hp_mult"]))), "stage 3 max_hp from base (no compounding)")
	# 例子：100/100 -> 130/130；100/80 -> 130/110；100/10 -> 130/40（用自定义倍率复现交接文档的数字）
	var sim2 = _new_sim(7, func(d: Dictionary) -> void:
		_quiet(d)
		d["creatures"]["pikachu"]["max_hp"] = 100
		# v7 个性层的 stat_mult 已乘进阶段倍率（皮卡丘 hp 0.95）：这里固定两阶段倍率以复现交接文档的数字
		(d["creatures"]["pikachu"]["evolution"]["stages"][0] as Dictionary)["hp_mult"] = 1.0
		(d["creatures"]["pikachu"]["evolution"]["stages"][1] as Dictionary)["hp_mult"] = 1.3)
	_settle(sim2)
	var pk = sim2.get_active_unit("player")
	for pair in [[100, 130], [80, 110], [10, 40]]:
		pk.apply_stage(sim2.config.creature("pikachu"), 1)
		pk.hp = int(pair[0])
		sim2.evolve_unit(pk)
		_check(pk.max_hp == 130 and pk.hp == int(pair[1]), "100/%d -> 130/%d (got %d)" % [int(pair[0]), int(pair[1]), pk.hp])
	# 已倒地不可借进化复活
	var dead = sim2.units["player_1"]
	dead.hp = 0
	dead.state = "fainted"
	sim2.evolve_unit(dead)
	_check(dead.hp == 0 and dead.evolution_stage == 1, "fainted unit does not evolve / revive")


func _test_evolve_heal_dot_snapshot() -> void:
	# 治疗后进化：以治疗后的 HP 计算
	var sim = _new_sim(8, _quiet)
	_settle(sim)
	var u = sim.get_active_unit("player")
	u.hp = u.max_hp - 50
	sim.heal_unit(u, 20, u.id, "")
	_check(_play(sim, "player", "evolve") and u.max_hp - u.hp == 30, "heal then evolve keeps the remaining 30 lost")
	# DOT tick 附近进化：burn 继续、已损按进化瞬间计算
	var sim2 = _new_sim(9, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["charmander", "squirtle", "bulbasaur"])
	_settle(sim2)
	var c = sim2.get_active_unit("player")
	var en = sim2.get_active_unit("opponent")
	en.base_speed = 0.0
	en.speed = 0.0
	en.position = Vector2(60, 60)
	c.position = Vector2(420, 520)
	sim2.apply_status(c, "burn", 3.0, en.id, "flame_dash")
	var evs: Array = []
	var first_tick := -1
	for i in 120:
		sim2.step()
		var e := _drain(sim2)
		evs.append_array(e)
		if not _find(e, "damage", {"target_id": c.id, "status": "burn"}).is_empty():
			first_tick = sim2.tick
			break
	_check(first_tick > 0, "burn ticked")
	var lost: int = c.max_hp - c.hp
	sim2.evolve_unit(c)
	_check(c.max_hp - c.hp == lost and c.has_status("burn"), "evolve right after a DOT tick: lost kept, burn kept")
	evs.clear()
	_step_seconds(sim2, 1.5, evs)
	_check(not _find(evs, "damage", {"target_id": c.id, "status": "burn"}).is_empty(), "burn keeps ticking after evolve (not reset)")
	# 快照重建
	var mirror = BattleSim.new(_cfg(_quiet), 1)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim2.snapshot("player"))) as Dictionary)
	var mc = mirror.units[c.id]
	_check(mc.hp == c.hp and mc.max_hp == c.max_hp and mc.evolution_stage == c.evolution_stage and is_equal_approx(mc.radius, c.radius), "mirror rebuilds evolved hp / max_hp / stage / radius")


func _evolve_log(cid: String, n: int) -> String:
	var sim = BattleSim.new(_cfg(func(d: Dictionary) -> void:
		d["teams"]["player"] = [cid, "squirtle", "bulbasaur"]), 77)
	sim.set_tactics_enabled("opponent", false)
	var out: Array = []
	for i in 900:
		if i == 150 or (n > 1 and i == 400):
			_set_balls(sim, "player", 5)
			var cid2 := _give(sim, "player", "evolve")
			sim.play_card("player", cid2, {})
		sim.step()
		for ev in sim.drain_events():
			out.append(var_to_str(ev))
	return "\n".join(out)


func _test_evolve_deterministic() -> void:
	var a := _evolve_log("pikachu", 1)
	_check(a == _evolve_log("pikachu", 1) and a.contains("\"evolved\""), "two-stage evolve replay identical")
	var b := _evolve_log("charmander", 2)
	_check(b == _evolve_log("charmander", 2) and b.count("\"evolved\"") == 2, "three-stage evolve x2 replay identical")


func _test_evolve_ai() -> void:
	var sim = _new_sim(11, _quiet)
	_settle(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 300)
	en.position = Vector2(240, 300 - me.radius - en.radius - 10.0)
	en.base_speed = 0.0
	en.speed = 0.0
	var gain: int = TacticsAI.evolve_hp_gain(sim, me)
	var threat: float = TacticsAI.incoming_threat(sim, me)
	_check(gain > 0 and threat > 0.0, "gain %d, threat %.1f" % [gain, threat])
	# 现在扛不住、进化后扛得住 → 进化改变结局
	me.hp = maxi(1, int(floor(threat)) - 1)
	var changes: bool = float(me.hp) <= threat and float(me.hp + gain) > threat
	_check(TacticsAI.evolve_changes_outcome(sim, me) == changes and changes, "low HP, gain covers the threat -> evolve")
	# 进化后仍扛不住 → 不进化
	en.attack = 5000
	_check(not TacticsAI.evolve_changes_outcome(sim, me), "gain cannot cover the threat -> no evolve")
	en.attack = int(_base["creatures"][en.creature_id]["attack"])
	# 没有威胁 → 不改变结局
	en.position = Vector2(60, 40)
	me.position = Vector2(420, 540)
	_check(is_equal_approx(TacticsAI.incoming_threat(sim, me), 0.0) and not TacticsAI.evolve_changes_outcome(sim, me), "no threat -> low-HP evolve not needed")
	# 决策：无更健康后备时，低血且改变结局 → 战术 AI 打出进化
	en.position = Vector2(240, 300 - me.radius - en.radius - 10.0)
	me.position = Vector2(240, 300)
	for b in sim.get_bench_units("player"):
		b.hp = 1
	sim.set_tactics("player", true, "default")
	var t2: float = TacticsAI.incoming_threat(sim, me)
	me.hp = maxi(1, int(floor(t2)) - 1)
	_check(me.hp_ratio() < float(TacticsAI.resolve_params(sim.config, "default")["evolve_min_hp"]), "setup: below evolve_min_hp")
	sim.rules.sides["player"]["hand"] = []
	sim.rules.ensure_swap(sim, "player")
	_give(sim, "player", "evolve")
	_set_balls(sim, "player", 5)
	_drain(sim)
	sim._tactics["player"].decide(sim)
	_check(_find(_drain(sim), "evolved", {"unit_id": me.id}).size() == 1, "tactics evolves at low HP when it changes the outcome")
	# 关掉 evolve_rescue：低血不进化
	var sim2 = _new_sim(11, func(d: Dictionary) -> void:
		_quiet(d)
		(d["tactics_profiles"]["default"] as Dictionary)["evolve_rescue"] = false)
	_settle(sim2)
	var m2 = sim2.get_active_unit("player")
	var e2 = sim2.get_active_unit("opponent")
	m2.position = Vector2(240, 300)
	e2.position = Vector2(240, 300 - m2.radius - e2.radius - 10.0)
	for b in sim2.get_bench_units("player"):
		b.hp = 1
	m2.hp = maxi(1, int(floor(TacticsAI.incoming_threat(sim2, m2))) - 1)
	sim2.set_tactics("player", true, "default")
	_give(sim2, "player", "evolve")
	_set_balls(sim2, "player", 5)
	_drain(sim2)
	sim2._tactics["player"].decide(sim2)
	_check(_find(_drain(sim2), "evolved").is_empty(), "evolve_rescue=false keeps the old HP gate")


# ---------------------------------------------------------------- 1.3 伙伴削弱

func _test_partner_config() -> void:
	var p: Dictionary = _base["cards"]["partner"]
	_check(is_equal_approx(float(p["duration"]), 5.0) and is_equal_approx(float(p["recall_cooldown"]), 18.0), "duration 5 / recall 18")
	# 8567ac4：不再抽牌，draw_progress_mult 随 resources.draw 一起移除
	_check(is_equal_approx(float(p["attack_mult"]), 0.8) and is_equal_approx(float(p["support_mult"]), 0.8) and not p.has("draw_progress_mult"), "attack 0.8 / support 0.8 / no draw mult")
	_check(float(p["field_max_duration"]) > 0.0 and float(p["field_max_duration"]) <= float(p["duration"]) + 0.001, "field_max_duration <= duration")
	_check(int(p["cost"]) == 2, "cost still 2")
	var sim = _new_sim(12, _quiet)
	_settle(sim)
	_immortal(sim)
	var evs: Array = []
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon")
	var t0: float = sim.elapsed
	_step_seconds(sim, float(p["duration"]) + 0.3, evs)
	var ret := _find(evs, "partner_returned", {"unit_id": "player_1", "reason": "timeout"})
	_check(ret.size() == 1 and absf(float(ret[0]["time"]) - t0 - float(p["duration"])) < 0.1, "returns after 5 s")
	_check(absf(sim.units["player_1"].partner_cooldown - float(p["recall_cooldown"])) < 0.5, "18 s recall cooldown")
	# 每队一只：第二张伙伴牌不能打
	var sim2 = BattleSim.new(_cfg(_quiet), 3, {}, BattleSim.default_match(_cfg(), "2v2"))
	_settle(sim2)
	_check(_play(sim2, "a1", "partner", {}), "a1 partner")
	var pc := _give(sim2, "a2", "partner")
	_set_balls(sim2, "a2", 5)
	_check(String(sim2.can_play_card("a2", pc, {})["reason"]) == "partner_active", "team partner slot full -> partner_active")


func _test_partner_damage() -> void:
	var mutate := func(d: Dictionary) -> void:
		_exact(d)
		d["teams"]["player"] = ["pikachu", "pikachu", "squirtle"]
		(d["moves"]["quick_attack"] as Dictionary)["power"] = 100
	var sim = _new_sim(13, mutate)
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon twin")
	_settle_partner(sim, "player")
	var main = sim.units["player_0"]
	var p = sim.units["player_1"]
	var en = sim.get_active_unit("opponent")
	en.max_hp = 100000
	en.hp = 100000
	_drain(sim)
	sim.rules.sides["player"]["draw_progress"] = 0.0
	sim.apply_hit(main, en, "quick_attack")
	var dm: Array = _find(_drain(sim), "damage", {"source_id": main.id})
	var d_main: float = float(sim.get_side_state("player")["draw_progress"])
	sim.rules.sides["player"]["draw_progress"] = 0.0
	sim.apply_hit(p, en, "quick_attack")
	var dp: Array = _find(_drain(sim), "damage", {"source_id": p.id})
	var d_part: float = float(sim.get_side_state("player")["draw_progress"])
	if _check(dm.size() == 1 and dp.size() == 1, "both hits land"):
		var ratio: float = float(dp[0]["amount"]) / float(dm[0]["amount"])
		_check(absf(ratio - 0.8) < 0.02, "partner attack x0.8 (%d vs %d)" % [int(dp[0]["amount"]), int(dm[0]["amount"])])
		_check(bool(dp[0]["by_partner"]) and not bool(dm[0]["by_partner"]), "damage.by_partner")
		# 8567ac4：命中不再推进抽牌（draw_progress 兼容字段恒为 0）
		_check(is_zero_approx(d_main) and is_zero_approx(d_part), "hits give no draw progress (%.5f / %.5f)" % [d_main, d_part])
	# 伙伴受到的伤害正常（同物种同防御，与主战受伤相同）
	sim.apply_hit(en, main, "tackle")
	sim.apply_hit(en, p, "tackle")
	var taken := _find(_drain(sim), "damage", {"source_id": en.id})
	_check(taken.size() == 2 and int(taken[0]["amount"]) == int(taken[1]["amount"]), "partner takes normal damage")
	# 投射物：发射时是伙伴，伙伴退场后命中仍按伙伴倍率
	en.position = p.position + Vector2(0, -120)
	en.base_speed = 0.0
	en.speed = 0.0
	en.action_cooldown = 120.0
	sim.set_unit_state(en, "idle", "")
	var mv: Dictionary = sim.config.move("thunder_shock")
	sim._launch_projectile(p, en.position, Vector2.ZERO, en.id, "thunder_shock", mv)
	sim.return_partner("player", "timeout")
	var evs: Array = []
	_step_seconds(sim, 1.0, evs)
	var ph := _find(evs, "damage", {"source_id": p.id, "move_id": "thunder_shock"})
	_check(ph.size() == 1 and bool(ph[0]["by_partner"]), "projectile launched by partner keeps the partner multiplier")
	# 木桶伤害同样 ×0.8
	_check(sim.barrel_damage(p, "quick_attack", 1) == int(round(float(sim.barrel_damage(p, "quick_attack", 0)) * 0.8)) or absf(float(sim.barrel_damage(p, "quick_attack", 1)) / float(sim.barrel_damage(p, "quick_attack", 0)) - 0.8) < 0.05, "barrel damage x0.8 for partners")


func _test_partner_support() -> void:
	var sim = _new_sim(14, func(d: Dictionary) -> void:
		_exact(d)
		d["moves"]["t_field"] = {"display_name": "T", "type": "grass", "kind": "field", "terrain": "grass", "range": 0, "windup": 0.1, "cooldown": 0.0, "vfx": "", "sfx": ""})
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_2"}), "bulbasaur partner")
	_settle_partner(sim, "player")
	var p = sim.units["player_2"]
	var main = sim.get_active_unit("player")
	main.position = p.position + Vector2(40, 0)
	main.hp = 20
	_drain(sim)
	p.current_move_id = "heal_pulse"
	p.target_id = main.id
	sim.resolve_attack(p)
	var heal := _find(_drain(sim), "heal", {"unit_id": main.id, "source_id": p.id})
	var expect := int(round(float(main.max_hp) * float(_base["moves"]["heal_pulse"]["heal_pct"]) * 0.8))
	_check(heal.size() == 1 and int(heal[0]["amount"]) == expect, "partner heal x0.8 (%s vs %d)" % [heal, expect])
	# 伙伴触发的地形 ≤ field_max_duration
	p.current_move_id = "t_field"
	sim.resolve_attack(p)
	_check(sim.terrain == "grass" and sim.terrain_time_left <= float(_base["cards"]["partner"]["field_max_duration"]) + 0.001, "partner field capped at %.1f s (got %.1f)" % [float(_base["cards"]["partner"]["field_max_duration"]), sim.terrain_time_left])
	# 主战触发同一地形：不受限制
	sim.terrain = "neutral"
	main.current_move_id = "t_field"
	sim.resolve_attack(main)
	_check(is_equal_approx(sim.terrain_time_left, float(_base["terrains"]["grass"]["duration"])), "main field keeps full duration")


# C-2：伙伴施加的持续伤害 / 持续治疗吃伙伴倍率（by_partner 在施加时定格：伙伴退场后继续结算仍 × 倍率），
# 持续伤害的 damage.by_partner 为 true（v8 起不再推进抽牌）；快照往返保留 by_partner。
func _test_partner_status_effects() -> void:
	var mutate := func(d: Dictionary) -> void:
		_exact(d)
		d["teams"]["player"] = ["pikachu", "pikachu", "squirtle"]
		d["statuses"]["t_dot"] = {"dot_pct": 0.02, "duration": 6.0, "clear_on": ["faint"]}
		d["statuses"]["t_hot"] = {"heal_pct": 0.02, "duration": 6.0, "clear_on": ["faint"]}
	var sim = _new_sim(15, mutate)
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon twin")
	_settle_partner(sim, "player")
	_immortal(sim)
	var main = sim.units["player_0"]
	var p = sim.units["player_1"]
	var en = sim.get_active_unit("opponent")
	# 拉开距离并冻结移动：期间只有持续效果造成伤害 / 治疗
	for u in sim.all_on_field_units():
		u.base_speed = 0.0
		u.speed = 0.0
	main.position = Vector2(60, 560)
	p.position = Vector2(110, 560)
	en.position = Vector2(420, 60)
	_drain(sim)
	# 主战施加
	sim.rules.sides["player"]["draw_progress"] = 0.0
	sim.apply_status(en, "t_dot", 3.0, main.id, "")
	var evs: Array = []
	_step_seconds(sim, 2.0, evs)
	var d_main := _find(evs, "damage", {"target_id": en.id, "status": "t_dot"})
	var draw_main: float = float(sim.get_side_state("player")["draw_progress"])
	sim.remove_status(en, "t_dot", "expired")
	# 伙伴施加后立刻退场：剩余结算仍按伙伴倍率
	sim.rules.sides["player"]["draw_progress"] = 0.0
	sim.apply_status(en, "t_dot", 3.0, p.id, "")
	sim.return_partner("player", "timeout")
	evs.clear()
	_step_seconds(sim, 2.0, evs)
	var d_part := _find(evs, "damage", {"target_id": en.id, "status": "t_dot"})
	var draw_part: float = float(sim.get_side_state("player")["draw_progress"])
	var sum_main := 0
	var sum_part := 0
	for ev in d_main:
		sum_main += int(ev["amount"])
	for ev in d_part:
		sum_part += int(ev["amount"])
	if _check(sum_main > 0 and sum_part > 0, "both DOTs tick (%d / %d)" % [sum_main, sum_part]):
		_check(absf(float(sum_part) / float(sum_main) - 0.8) < 0.03, "partner DOT x0.8 after the partner left (%d vs %d)" % [sum_part, sum_main])
		var flags_ok := true
		for ev in d_part:
			flags_ok = flags_ok and bool(ev["by_partner"])
		for ev in d_main:
			flags_ok = flags_ok and not bool(ev["by_partner"])
		_check(flags_ok, "DOT damage.by_partner follows the applier")
		# 8567ac4：持续伤害也不推进抽牌
		_check(is_zero_approx(draw_main) and is_zero_approx(draw_part), "DOTs give no draw progress (%.5f / %.5f)" % [draw_main, draw_part])
	sim.remove_status(en, "t_dot", "expired")
	# 持续治疗：伙伴施加 × support_mult（伙伴退场后仍然）
	_check(_play(sim, "player", "partner", {"unit_id": "player_2"}), "summon second partner")
	_settle_partner(sim, "player")
	var p2 = sim.units["player_2"]
	main.hp = 1000
	sim.apply_status(main, "t_hot", 3.0, main.id, "")
	evs.clear()
	_step_seconds(sim, 2.0, evs)
	var h_main := 0
	for ev in _find(evs, "heal", {"unit_id": main.id}):
		h_main += int(ev["amount"])
	sim.remove_status(main, "t_hot", "expired")
	main.hp = 1000
	sim.apply_status(main, "t_hot", 3.0, p2.id, "")
	# 刷新：最后施加者决定整组倍率（主战先施加、在场伙伴刷新 → 整组按伙伴倍率）
	sim.apply_status(en, "t_dot", 3.0, main.id, "")
	sim.apply_status(en, "t_dot", 3.0, p2.id, "")
	_check(bool((en.status_sources["t_dot"] as Dictionary).get("by_partner", false)), "refresh by a partner: whole status uses the partner multiplier")
	sim.remove_status(en, "t_dot", "expired")
	var snap_view: Dictionary = main.status_view()
	_check(bool((snap_view.get("t_hot", {}) as Dictionary).get("by_partner", false)), "status_view marks partner-applied status")
	var mirror = BattleSim.new(_cfg(mutate), 1)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(sim.snapshot("player"))) as Dictionary)
	_check(bool((mirror.units[main.id].status_sources.get("t_hot", {}) as Dictionary).get("by_partner", false)), "snapshot round-trip keeps by_partner")
	sim.return_partner("player", "timeout")
	evs.clear()
	_step_seconds(sim, 2.0, evs)
	var h_part := 0
	for ev in _find(evs, "heal", {"unit_id": main.id}):
		h_part += int(ev["amount"])
	if _check(h_main > 0 and h_part > 0, "both HOTs tick (%d / %d)" % [h_main, h_part]):
		_check(absf(float(h_part) / float(h_main) - 0.8) < 0.03, "partner HOT x0.8 (%d vs %d)" % [h_part, h_main])
	# 刷新 / 叠层：最后施加者决定整组倍率（与 source_id / move_id 同一语义）
	sim.apply_status(main, "t_hot", 3.0, main.id, "")
	_check(not bool((main.status_sources["t_hot"] as Dictionary).get("by_partner", true)), "refresh by the main unit: whole status back to x1.0")


func _test_partner_signature() -> void:
	var sim = _new_sim(15, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 1.0
		(d["cards"]["signature"] as Dictionary)["per_hit_cap"] = 1.0)
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon")
	_settle_partner(sim, "player")
	var p = sim.units["player_1"]
	var main = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	var pc: float = p.signature_charge
	var mc: float = main.signature_charge
	sim.apply_hit(p, en, p.move_ids[0])
	_drain(sim)
	_check(is_equal_approx(p.signature_charge, pc) and is_equal_approx(main.signature_charge, mc), "partner hits do not accelerate any signature")
	sim.apply_hit(main, en, main.move_ids[0])
	_drain(sim)
	_check(main.signature_charge > mc, "main hits still accelerate (config)")
	# 退场保留实际 HP
	p.hp = p.max_hp / 2
	var hp: int = p.hp
	sim.return_partner("player", "timeout")
	_check(p.hp == hp and p.state == "benched", "partner returns with its actual HP")


# ---------------------------------------------------------------- 1.4 暴击

func _crit_sim(rng_seed: int, rates: Array):
	return _new_sim(rng_seed, func(d: Dictionary) -> void:
		_quiet(d)
		(d["damage"] as Dictionary)["variance"] = 0.0
		(d["moves"]["tackle"] as Dictionary)["power"] = 100
		((d["combat"] as Dictionary)["crit"] as Dictionary)["stage_rates"] = rates)


func _crit_count(sim, a, t, n: int) -> Array:
	var crit := 0
	var amounts := {}
	for i in n:
		t.hp = t.max_hp
		sim.apply_hit(a, t, "tackle")
		for ev in _find(sim.drain_events(), "damage"):
			if bool(ev["critical"]):
				crit += 1
			amounts[bool(ev["critical"])] = int(ev["amount"])
	return [crit, amounts]


func _test_crit() -> void:
	var cr: Dictionary = _base["combat"]["crit"]
	_check(is_equal_approx(float(cr["base_rate"]), 0.0625) and is_equal_approx(float(cr["mult"]), 1.5) and int(cr["max_stage"]) == 3, "combat.crit defaults")
	var sim = _crit_sim(16, cr["stage_rates"])
	_settle(sim)
	_immortal(sim)
	var a = sim.get_active_unit("opponent")
	var t = sim.get_active_unit("player")
	var r: Array = _crit_count(sim, a, t, 4000)
	var rate: float = float(r[0]) / 4000.0
	_check(absf(rate - 0.0625) < 0.015, "base crit rate %.3f ~ 0.0625" % rate)
	var amounts: Dictionary = r[1]
	if _check(amounts.has(true) and amounts.has(false), "both crit and normal hits"):
		_check(absf(float(amounts[true]) - float(amounts[false]) * 1.5) <= 1.0, "crit x1.5 (%d vs %d)" % [int(amounts[true]), int(amounts[false])])
	# 气合聚焦（crit_up_2）的阶段数按配置：7567bb2 起 +3 → stage_rates[3]（夹到 max_stage）
	var fe_stage: int = mini(int(_base["statuses"]["crit_up_2"]["stage_delta"]), int(cr["max_stage"]))
	_check(fe_stage >= 2, "focus energy raises crit by at least 2 stages (%d)" % fe_stage)
	sim.apply_status(a, "crit_up_2", 30.0, a.id)
	_check(sim.crit_stage(a) == fe_stage and is_equal_approx(sim.crit_rate(a, t, "tackle"), float(cr["stage_rates"][fe_stage])), "focus energy: stage %d rate" % fe_stage)
	var r2: Array = _crit_count(sim, a, t, 1000)
	_check(absf(float(r2[0]) / 1000.0 - float(cr["stage_rates"][fe_stage])) < 0.06, "stage-%d crit rate %.3f" % [fe_stage, float(r2[0]) / 1000.0])
	# 招式 crit_stage 叠加并夹到 max_stage
	sim.config.data["moves"]["tackle"]["crit_stage"] = 5
	_check(is_equal_approx(sim.crit_rate(a, t, "tackle"), float(cr["stage_rates"][3])), "stage clamped to max_stage")
	sim.config.data["moves"]["tackle"].erase("crit_stage")
	# 免暴击
	sim.apply_status(t, "crit_guard", 30.0, t.id)
	_check(int(_crit_count(sim, a, t, 300)[0]) == 0, "crit_guard -> no crits")
	# 无伤害招式：不判暴击、不消耗随机数、不发 damage
	sim.config.data["moves"]["t_status"] = {"kind": "projectile", "type": "normal", "power": 0, "range": 200, "windup": 0.1, "cooldown": 1.0, "status": "slow", "duration": 2.0}
	var st_before: int = sim.rng.state
	sim.apply_hit(a, t, "t_status")
	var evs := _drain(sim)
	_check(sim.rng.state == st_before and _find(evs, "damage").is_empty() and _find(evs, "status_applied", {"status": "slow"}).size() == 1, "status-only hit: no damage, no crit roll, status applied")
	# 持续伤害 critical=false
	sim.apply_status(t, "burn", 2.0, a.id, "flame_dash")
	var dot: Array = []
	_step_seconds(sim, 1.0, dot)
	var burns := _find(dot, "damage", {"status": "burn"})
	_check(not burns.is_empty() and not bool(burns[0]["critical"]), "DOT never crits")
	# 木桶：不判暴击（公式无随机）
	var rs: int = sim.rng.state
	sim.barrel_damage(a, "tackle")
	_check(sim.rng.state == rs, "barrel damage uses no rng")


func _match_log(rng_seed: int, mode: String) -> Dictionary:
	var sim
	if mode == "2v2":
		sim = BattleSim.new(_cfg(), rng_seed, {}, BattleSim.default_match(_cfg(), "2v2"))
		for s in ["a1", "a2", "b1", "b2"]:
			sim.set_tactics(s, true, "default")
	else:
		sim = BattleSim.new(_cfg(), rng_seed)
		sim.set_tactics("player", true, "aggressive")
	var log: Array = []
	var crits := 0
	while not sim.is_over and sim.elapsed < 200.0:
		sim.step()
		for ev in sim.drain_events():
			if String(ev["type"]) == "damage" and bool(ev.get("critical", false)):
				crits += 1
			log.append(var_to_str(ev))
	return {"log": log, "crits": crits, "snap": var_to_str(sim.snapshot(""))}


func _test_crit_replay() -> void:
	for mode in ["1v1", "2v2"]:
		var a := _match_log(41, mode)
		var b := _match_log(41, mode)
		_check(int(a["crits"]) > 0, "%s match has crits (%d)" % [mode, int(a["crits"])])
		_check(a["log"] == b["log"] and a["snap"] == b["snap"], "%s same seed -> identical events incl. crits" % mode)
		var c := _match_log(42, mode)
		_check(c["log"] != a["log"], "%s different seed differs" % mode)


# 非指向投射物只按碰撞判定：每次 projectile_ended(hit) 同 tick 必有对该单位的 damage（power>0）或 protect_blocked。
func _test_no_hidden_hit_roll() -> void:
	var sim = BattleSim.new(_cfg(), 23)
	sim.set_tactics("player", true, "default")
	var hits := 0
	var unmatched := 0
	while not sim.is_over and sim.elapsed < 180.0:
		sim.step()
		var evs: Array = sim.drain_events()
		for ev in evs:
			if String(ev["type"]) != "projectile_ended" or not bool(ev["hit"]):
				continue
			if float(sim.config.move(String(ev["move_id"])).get("power", 0.0)) <= 0.0:
				continue
			hits += 1
			var dmg := _find(evs, "damage", {"target_id": String(ev["unit_id"]), "move_id": String(ev["move_id"])})
			var blk := _find(evs, "protect_blocked", {"unit_id": String(ev["unit_id"])})
			if dmg.is_empty() and blk.is_empty():
				unmatched += 1
	_check(hits > 20, "projectile hits observed (%d)" % hits)
	_check(unmatched == 0, "every colliding projectile deals damage (no hidden accuracy roll; %d unmatched)" % unmatched)


# ---------------------------------------------------------------- 1.5 状态框架

func _test_status_stages() -> void:
	var sim = _new_sim(17, _quiet)
	_settle(sim)
	_immortal(sim)
	var u = sim.get_active_unit("player")
	_drain(sim)
	_check(sim.apply_status(u, "attack_up_2", 0.0, u.id), "swords dance (duration from status def)")
	_check(is_equal_approx(float(u.statuses["attack_up_2"]), float(_base["statuses"]["attack_up_2"]["duration"])), "default duration from def")
	_check(is_equal_approx(sim.stat_mult(u, "attack"), 2.0), "+2 attack stages = x2.0")
	var ap := _find(_drain(sim), "status_applied", {"status": "attack_up_2"})
	_check(ap.size() == 1 and int(ap[0]["stacks"]) == 1, "status_applied stacks 1")
	sim.apply_status(u, "attack_up_2", 0.0, u.id)
	var sc := _find(_drain(sim), "status_stacks_changed", {"status": "attack_up_2"})
	_check(sc.size() == 1 and int(sc[0]["stacks"]) == 2 and u.stacks_of("attack_up_2") == 2, "add_stack -> status_stacks_changed 2")
	_check(is_equal_approx(sim.stat_mult(u, "attack"), 3.0), "+4 stages = x3.0")
	sim.apply_status(u, "attack_up_2", 0.0, u.id)
	sim.apply_status(u, "attack_up_2", 0.0, u.id)
	var evs := _drain(sim)
	_check(u.stacks_of("attack_up_2") == 3 and is_equal_approx(sim.stat_mult(u, "attack"), 4.0), "max_stacks 3 -> +6 stages x4.0")
	_check(_find(evs, "status_stacks_changed").size() == 1 and _find(evs, "status_applied", {"stacks": 3}).size() == 1, "at max stacks only refreshes")
	# 降低 + 提高相互抵消；阶段合计夹在 ±6
	sim.apply_status(u, "attack_down_1", 0.0, "x")
	_check(is_equal_approx(sim.stat_mult(u, "attack"), 1.0 + 0.5 * 5.0), "+6 -1 = +5")
	sim.apply_status(u, "speed_up_2", 0.0, u.id)
	_check(absf(sim.stat_mult(u, "speed") - 1.4) < 0.0001, "speed +2 stages x1.4 (speed step 0.2)")
	var base_sp: float = u.speed * float(_base["sim"]["movement_speed_multiplier"])
	_check(absf(sim.effective_speed(u) - base_sp * 1.4) < 0.01, "effective_speed uses stages")
	sim.apply_status(u, "defense_down_1", 0.0, "x")
	_check(absf(sim.stat_mult(u, "defense") - 1.0 / 1.5) < 0.0001, "-1 defense stage = x0.667")
	# 旧键状态仍有效
	sim.apply_status(u, "def_up", 5.0, "x")
	_check(absf(sim.stat_mult(u, "defense") - 1.3 / 1.5) < 0.0001, "legacy defense_mult combines with stages")
	# refresh = ignore
	sim.config.data["statuses"]["t_ignore"] = {"stat": "attack", "mult": 1.1, "duration": 3.0, "refresh": "ignore"}
	_check(sim.apply_status(u, "t_ignore", 0.0, "x") and not sim.apply_status(u, "t_ignore", 0.0, "x"), "refresh=ignore rejects re-apply")
	# 叠层的持续伤害
	var en = sim.get_active_unit("opponent")
	sim.apply_status(en, "toxic", 0.0, u.id)
	sim.apply_status(en, "toxic", 0.0, u.id)
	var dot: Array = []
	_step_seconds(sim, 1.0, dot)
	var total := 0
	for d in _find(dot, "damage", {"status": "toxic"}):
		total += int(d["amount"])
	_check(absf(float(total) - 100000.0 * float(_base["statuses"]["toxic"]["dot_pct"]) * 2.0) <= 2.0, "toxic x2 stacks deals %d/s" % total)


func _test_status_clear_snapshot() -> void:
	var sim = _new_sim(18, func(d: Dictionary) -> void:
		_quiet(d)
		d["statuses"]["t_sticky"] = {"stat": "defense", "stage_delta": 1, "duration": 30.0, "clear_on": ["faint"]})
	_settle(sim)
	var u = sim.get_active_unit("player")
	sim.apply_status(u, "t_sticky", 0.0, "x")
	sim.apply_status(u, "attack_up_1", 0.0, "x", "t_howl")
	sim.apply_status(u, "attack_up_1", 0.0, "x", "t_howl")
	var sev := _drain(sim)
	_check(_find(sev, "status_applied", {"status": "attack_up_1", "move_id": "t_howl"}).size() == 1 and _find(sev, "status_stacks_changed", {"status": "attack_up_1", "move_id": "t_howl"}).size() == 1, "status events carry move_id")
	_check(_find(sev, "status_applied", {"status": "t_sticky", "move_id": ""}).size() == 1, "status not from a move: move_id empty")
	# 快照 {time_left, stacks}
	var snap: Dictionary = sim.snapshot("player")
	var st: Dictionary = snap["units"][u.id]["statuses"]
	_check(st.has("attack_up_1") and int((st["attack_up_1"] as Dictionary)["stacks"]) == 2 and float((st["attack_up_1"] as Dictionary)["time_left"]) > 0.0, "snapshot statuses {time_left, stacks}")
	var mirror = BattleSim.new(_cfg(), 1)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(snap)) as Dictionary)
	var mu = mirror.units[u.id]
	_check(mu.stacks_of("attack_up_1") == 2 and absf(float(mu.statuses["attack_up_1"]) - float(u.statuses["attack_up_1"])) < 0.001, "mirror restores stacks / time_left")
	_check(String((st["attack_up_1"] as Dictionary)["source"]) == "t_howl" and String((st["t_sticky"] as Dictionary)["source"]) == "", "snapshot statuses carry source move id")
	_check(String(mu.status_view()["attack_up_1"]["source"]) == "t_howl" and String(mirror.snapshot("player")["units"][u.id]["statuses"]["attack_up_1"]["source"]) == "t_howl", "mirror restores source")
	# 旧格式（剩余秒数）也能载入
	var old: Dictionary = snap.duplicate(true)
	old["units"][u.id]["statuses"] = {"attack_up_1": 3.0}
	mirror.load_snapshot(old)
	_check(mirror.units[u.id].stacks_of("attack_up_1") == 1 and is_equal_approx(float(mirror.units[u.id].statuses["attack_up_1"]), 3.0), "legacy float statuses load as 1 stack")
	# clear_on：换下只清 swap 类，t_sticky 保留；倒地全清
	_set_balls(sim, "player", 5)
	_check(sim.play_card("player", "player_swap", {}), "swap out")
	var evs := _drain(sim)
	_check(u.has_status("t_sticky") and not u.has_status("attack_up_1"), "clear_on [faint] survives swap; default cleared")
	_check(_find(evs, "status_expired", {"unit_id": u.id, "status": "attack_up_1", "reason": "swap"}).size() == 1, "status_expired reason swap")
	u.hp = 0
	u.state = "idle"
	sim._process_faints()
	_check(u.statuses.is_empty(), "faint clears everything")


# 交替重复施加同一控制不能续时（control_max_duration / 免疫窗口不被绕过）；刷新不缩短剩余时长
func _test_control_no_chain() -> void:
	var sim = _new_sim(23, func(d: Dictionary) -> void: _quiet(d))
	_settle(sim)
	_pin(sim)
	var en = sim.get_active_unit("opponent")
	var me = sim.get_active_unit("player")
	_check(sim.apply_status(en, "paralysis", 0.8, me.id), "first paralysis applied")
	var controlled := 0.0
	for i in 300:   # 10 秒，每 0.67 秒再施加一次
		if i % 20 == 0 and i > 0:
			sim.apply_status(en, "paralysis", 0.8, me.id)
		if sim.control_status(en) != "":
			controlled += 1.0 / 30.0
		sim.step()
		_drain(sim)
	_check(controlled <= 4.1, "re-applying a held control does not extend it (%.2f s controlled in 10 s)" % controlled)
	sim.apply_status(en, "attack_up_1", 5.0, me.id)
	sim.apply_status(en, "attack_up_1", 1.0, me.id)
	_check(float(en.statuses.get("attack_up_1", 0.0)) >= 4.9, "refresh never shortens the remaining duration (%.2f)" % float(en.statuses.get("attack_up_1", 0.0)))


func _test_rooted() -> void:
	var sim = _new_sim(19, _quiet)
	_settle(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	var speed_before: float = sim.effective_speed(en)
	_check(sim.apply_status(en, "rooted", 0.9, me.id), "root applies")
	_check(sim.effective_speed(en) == 0.0 and sim.control_status(en) == "", "root stops movement but allows actions")
	_check(not sim.apply_status(en, "rooted", 0.9, me.id), "root cannot chain while active")
	_check(sim.apply_status(en, "stun", 0.4, me.id) and en.has_status("rooted"), "stun and root are distinct")
	sim.remove_status(en, "stun", "expired")
	sim.remove_status(en, "rooted", "expired")
	_check(sim.effective_speed(en) == speed_before and not sim.apply_status(en, "rooted", 0.9, me.id), "speed returns and root immunity applies")
	en.status_immune.clear()
	var dash: Dictionary = sim.config.move("flame_dash")
	en.current_move_id = "flame_dash"
	sim.set_unit_state(en, "attacking", me.id)
	sim._unit_ai._start_dash(sim, en, dash)
	_check(not (sim._unit_ai._mem(en)["dash"] as Dictionary).is_empty(), "dash begins before root")
	_check(sim.apply_status(en, "rooted", 0.9, me.id) and (sim._unit_ai._mem(en)["dash"] as Dictionary).is_empty(), "root cancels an active dash")
	_check(en.current_move_id == "" and en.state == "idle", "rooted dash ends without a hit")


func _test_control() -> void:
	var sim = _new_sim(19, func(d: Dictionary) -> void:
		_quiet(d)
		(d["statuses"]["paralysis"] as Dictionary)["stop_chance"] = 1.0)
	_settle(sim)
	_pin(sim)
	var en = sim.get_active_unit("opponent")
	en.base_speed = 90.0
	en.speed = 90.0
	var me = sim.get_active_unit("player")
	# 麻痹：速度 ×0.5，必定短停（stop_chance=1），有限时长，结束后免疫窗口
	var sp0: float = sim.effective_speed(en)
	_check(sim.apply_status(en, "paralysis", 0.0, me.id), "paralysis applied")
	_check(absf(sim.effective_speed(en) / sp0 - 0.5) < 0.001, "paralysis halves speed")
	var stopped := false
	for i in 60:
		sim.step()
		_drain(sim)
		if en.control_stop_left > 0.0:
			stopped = true
			var p0: Vector2 = en.position
			sim.step()
			_drain(sim)
			_check(en.position == p0 or en.state == "attacking", "no movement during paralysis stop")
			break
	_check(stopped, "paralysis short stop happens")
	_step_seconds(sim, float(_base["statuses"]["paralysis"]["duration"]) + 0.1)
	_check(not en.has_status("paralysis") and float(en.status_immune.get("paralysis", 0.0)) > 0.0, "paralysis ends, immunity window starts")
	_check(not sim.apply_status(en, "paralysis", 0.0, me.id), "immune: re-apply rejected")
	_step_seconds(sim, float(_base["statuses"]["paralysis"]["immune_duration"]) + 0.1)
	_check(sim.apply_status(en, "paralysis", 0.0, me.id), "after immunity: can be paralyzed again")
	sim.remove_status(en, "paralysis", "expired")
	en.status_immune.clear()
	# 睡眠：不行动，直到受击或到时；唤醒后免疫
	_drain(sim)
	_check(sim.apply_status(en, "sleep", 0.0, me.id), "sleep applied")
	var pos0: Vector2 = en.position
	var evs: Array = []
	me.base_speed = 0.0
	me.speed = 0.0
	me.move_cooldowns.clear()
	for mid in me.move_ids:
		me.move_cooldowns[mid] = 999.0
	_step_seconds(sim, 1.5, evs)
	_check(en.position == pos0 and _find(evs, "attack_started", {"unit_id": en.id}).is_empty() and _find(evs, "skill_used", {"unit_id": en.id}).is_empty(), "sleeping unit does not move or act")
	sim.apply_hit(me, en, "quick_attack")
	evs = _drain(sim)
	_check(_find(evs, "status_expired", {"unit_id": en.id, "status": "sleep", "reason": "woke"}).size() == 1 and not en.has_status("sleep"), "hit wakes the sleeper")
	_check(not sim.apply_status(en, "sleep", 0.0, me.id), "sleep immunity after waking")
	en.status_immune.clear()
	# 睡眠到时
	sim.apply_status(en, "sleep", 0.0, me.id)
	evs.clear()
	_step_seconds(sim, float(_base["statuses"]["sleep"]["duration"]) + 0.1, evs)
	_check(_find(evs, "status_expired", {"unit_id": en.id, "status": "sleep", "reason": "expired"}).size() == 1, "sleep ends on its own")
	en.status_immune.clear()
	# 控制时长上限
	sim.apply_status(en, "sleep", 100.0, me.id)
	_check(float(en.statuses["sleep"]) <= float(_base["combat"]["control_max_duration"]) + 0.001, "control duration clamped (no infinite control)")
	# 优先级：眩晕不能覆盖睡眠；睡眠可以覆盖眩晕
	_check(not sim.apply_status(en, "stun", 0.0, me.id), "stun cannot replace sleep")
	sim.remove_status(en, "sleep", "expired")
	en.status_immune.clear()
	# 眩晕：打断前摇
	en.move_cooldowns.clear()
	en.current_move_id = en.move_ids[0]
	en.action_time_left = 0.5
	sim.set_unit_state(en, "attacking", me.id)
	_drain(sim)
	_check(sim.apply_status(en, "stun", 0.0, me.id), "stun applied")
	_check(en.state == "idle" and en.current_move_id == "", "stun interrupts the windup")
	evs.clear()
	_step_seconds(sim, 0.5, evs)
	_check(_find(evs, "damage", {"source_id": en.id}).is_empty() and _find(evs, "attack_started", {"unit_id": en.id}).is_empty(), "stunned unit does not act")
	_check(sim.apply_status(en, "sleep", 0.0, me.id) and en.has_status("sleep") and not en.has_status("stun"), "sleep (priority 2) replaces stun")
	_check(not _find(_drain(sim), "status_expired", {"status": "stun", "reason": "replaced"}).is_empty(), "replaced stun reported")


func _test_protect() -> void:
	var sim = _new_sim(20, _exact)
	_settle(sim)
	_pin(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_check(sim.apply_status(me, "protect", 0.0, me.id), "protect up")
	var hp: int = me.hp
	sim.apply_hit(en, me, "tackle")
	var evs := _drain(sim)
	_check(me.hp == hp and _find(evs, "damage", {"target_id": me.id}).is_empty() and _find(evs, "protect_blocked", {"unit_id": me.id, "source_id": en.id}).size() == 1, "protect blocks the hit")
	_check(not sim.apply_status(me, "slow", 3.0, en.id), "protect blocks enemy statuses")
	_check(sim.apply_status(me, "atk_up", 3.0, me.id), "own buffs still apply")
	# 持续伤害不被挡
	me.statuses["burn"] = 2.0
	me.status_stacks["burn"] = 1
	me.status_sources["burn"] = {"source_id": en.id, "move_id": ""}
	var dot: Array = []
	_step_seconds(sim, 1.0, dot)
	_check(not _find(dot, "damage", {"target_id": me.id, "status": "burn"}).is_empty(), "DOT still ticks through protect")
	_step_seconds(sim, 0.5)
	_check(not me.has_status("protect") and not sim.apply_status(me, "protect", 0.0, me.id), "protect immunity window after it ends")
	# 投射物撞上保护：被挡（结束于该单位）
	en.status_immune.clear()
	sim.apply_status(en, "protect", 0.0, en.id)
	var mv: Dictionary = sim.config.move("thunder_shock")
	sim._launch_projectile(me, en.position, Vector2.ZERO, en.id, "thunder_shock", mv)
	var pe: Array = []
	_step_seconds(sim, 1.0, pe)
	# 只看手动发射的这一发（v7 皮卡丘的电击 CD 更短，AI 自己的弹道也可能在这 1 秒内撞上屏障）
	_check(_find(pe, "projectile_ended", {"unit_id": en.id, "hit": true, "move_id": "thunder_shock"}).size() == 1 and _find(pe, "protect_blocked", {"unit_id": en.id, "move_id": "thunder_shock"}).size() == 1, "projectile stopped by the barrier")


func _effect_cfg(moves_player: Array) -> Callable:
	return func(d: Dictionary) -> void:
		_quiet(d)
		var m: Dictionary = d["moves"]
		m["t_protect"] = {"display_name": "PROTECT", "type": "normal", "kind": "protect", "status": "protect", "range": 0, "windup": 0.05, "cooldown": 6.0, "vfx": "", "sfx": ""}
		m["t_swords"] = {"display_name": "SWORDS", "type": "normal", "kind": "status", "status_target": "self", "status": "attack_up_2", "range": 0, "windup": 0.2, "cooldown": 3.0, "vfx": "", "sfx": ""}
		m["t_growl"] = {"display_name": "GROWL", "type": "normal", "kind": "status", "status_target": "enemy", "status": "attack_down_1", "range": 400, "windup": 0.2, "cooldown": 3.0, "vfx": "", "sfx": ""}
		m["t_twave"] = {"display_name": "TWAVE", "type": "electric", "kind": "status", "status_target": "enemy", "status": "paralysis", "range": 400, "windup": 0.2, "cooldown": 1.0, "vfx": "", "sfx": ""}
		m["t_string"] = {"display_name": "STRING", "type": "bug", "kind": "status", "status_target": "area_enemy", "status": "speed_down_1", "radius": 400, "range": 400, "windup": 0.2, "cooldown": 3.0, "vfx": "", "sfx": ""}
		m["t_cheer"] = {"display_name": "CHEER", "type": "normal", "kind": "status", "status_target": "area_ally", "status": "attack_up_1", "radius": 400, "range": 400, "windup": 0.2, "cooldown": 3.0, "vfx": "", "sfx": ""}
		m["t_wave_proj"] = {"display_name": "WAVE", "type": "electric", "kind": "projectile", "power": 0, "status": "paralysis", "range": 400, "projectile_speed": 400, "windup": 0.2, "cooldown": 1.0, "vfx": "", "sfx": ""}
		d["creatures"]["pikachu"]["moves"] = moves_player
		d["creatures"]["pikachu"]["evolution"]["stages"][1]["move_overrides"] = {}


func _effect_sim(moves_player: Array, rng_seed: int = 21):
	var sim = _new_sim(rng_seed, _effect_cfg(moves_player))
	_settle(sim)
	_pin(sim)
	return sim


func _test_effect_moves_ai() -> void:
	# 保护：敌方绝招预警即将结算时开保护
	var sim = _effect_sim(["quick_attack", "t_protect"])
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.base_speed = 0.0
	me.speed = 0.0
	en.position = me.position + Vector2(0, -150)
	sim.start_signature(en, en.signature_move_id, me.position)
	var evs: Array = []
	_step_seconds(sim, float(sim.config.move(en.signature_move_id)["windup"]) + 0.3, evs)
	var used := _find(evs, "skill_used", {"unit_id": me.id, "move_id": "t_protect", "kind": "protect"})
	_check(used.size() == 1, "AI protects against an imminent telegraph")
	_check(_find(evs, "protect_blocked", {"unit_id": me.id, "move_id": en.signature_move_id}).size() == 1 and _find(evs, "damage", {"target_id": me.id, "move_id": en.signature_move_id}).is_empty(), "signature blocked by protect")
	# 自增益：交战时使用（剑舞叠层）
	var sim2 = _effect_sim(["quick_attack", "t_swords"])
	var evs2: Array = []
	_step_seconds(sim2, 4.0, evs2)
	_check(not _find(evs2, "skill_used", {"move_id": "t_swords", "kind": "status"}).is_empty() and sim2.get_active_unit("player").has_status("attack_up_2"), "self buff used while engaged")
	# 对敌减益
	var sim3 = _effect_sim(["quick_attack", "t_growl"])
	var evs3: Array = []
	_step_seconds(sim3, 2.0, evs3)
	_check(sim3.get_active_unit("opponent").has_status("attack_down_1"), "enemy debuff applied")
	# 控制：目标已被麻痹 / 免疫时不重复施放
	var sim4 = _effect_sim(["quick_attack", "t_twave"])
	var evs4: Array = []
	_step_seconds(sim4, 8.0, evs4)
	var para := _find(evs4, "status_applied", {"status": "paralysis"})
	var casts := _find(evs4, "skill_used", {"move_id": "t_twave"})
	_check(para.size() >= 1 and casts.size() == para.size(), "paralysis only cast when it can land (casts %d, applied %d)" % [casts.size(), para.size()])
	# 范围减益：敌方主战与伙伴
	var sim5 = _effect_sim(["quick_attack", "t_string"])
	_check(_play(sim5, "opponent", "partner", {"unit_id": "opponent_1"}), "enemy partner")
	_settle_partner(sim5, "opponent")
	sim5.units["opponent_1"].position = sim5.get_active_unit("player").position + Vector2(60, -100)
	_step_seconds(sim5, 3.0)
	_check(sim5.get_active_unit("opponent").has_status("speed_down_1") or sim5.units["opponent_1"].has_status("speed_down_1"), "area debuff lands")
	# 范围增益：自己与伙伴
	var sim6 = _effect_sim(["quick_attack", "t_cheer"])
	_check(_play(sim6, "player", "partner", {"unit_id": "player_1"}), "own partner")
	_settle_partner(sim6, "player")
	sim6.units["player_1"].position = sim6.get_active_unit("player").position + Vector2(50, 0)
	# 主战可能在伙伴入场动画期间先施放一次；让本断言明确验证伙伴已在场后的范围施放。
	sim6.get_active_unit("player").move_cooldowns["t_cheer"] = 0.0
	sim6.get_active_unit("player").action_cooldown = 0.0
	_step_seconds(sim6, 3.0)
	_check(sim6.get_active_unit("player").has_status("attack_up_1") and sim6.units["player_1"].has_status("attack_up_1"), "area buff on self and partner")
	# 无伤害弹道 + 状态：只在目标可被施加时使用；命中不发 damage
	var sim7 = _effect_sim(["quick_attack", "t_wave_proj"])
	var evs7: Array = []
	_step_seconds(sim7, 6.0, evs7)
	_check(_find(evs7, "damage", {"move_id": "t_wave_proj"}).is_empty() and not _find(evs7, "status_applied", {"status": "paralysis"}).is_empty(), "status projectile paralyzes without damage")


func _test_effect_no_draw() -> void:
	# 8567ac4：resources.draw 已移除；draw_progress 恒为 0（这里确认效果招式也不改它）
	# 攻击增益现在按伤害招式的接敌窗口释放。保留一招伤害招式提供有效窗口，
	# 但让它在本段全程冷却，只观察效果招式，避免把不必要的增益施放当作前提。
	var sim = _new_sim(22, _effect_cfg(["quick_attack", "t_growl", "t_swords"]))
	_settle(sim)
	_pin(sim)
	var me = sim.get_active_unit("player")
	me.move_cooldowns["quick_attack"] = 999.0
	sim.rules.sides["player"]["draw_progress"] = 0.0
	var evs: Array = []
	_step_seconds(sim, 5.0, evs)
	_check(not _find(evs, "skill_used", {"move_id": "t_growl"}).is_empty() and not _find(evs, "skill_used", {"move_id": "t_swords"}).is_empty(), "effect moves used")
	_check(_find(evs, "damage", {"source_id": me.id}).is_empty() and _find(evs, "attack_started", {"unit_id": me.id}).is_empty(), "only effect moves contribute during no-draw check")
	_check(is_equal_approx(float(sim.get_side_state("player")["draw_progress"]), 0.0), "effect-only moves give no hit draw progress")


# ---------------------------------------------------------------- 1.6 招式库合并

func _test_canon_merge() -> void:
	var base := {
		"moves": {"tackle": {"kind": "melee", "type": "normal", "power": 11, "range": 44, "windup": 0.35, "cooldown": 1.2}},
		"creatures": {"pikachu": {"moves": ["tackle", "tackle"], "evolution": {"max_stage": 1, "stages": [{"stage": 1}]}}},
	}
	var roster := {
		"moves": {"tackle": {"kind": "melee", "power": 99}, "r_bolt": {"kind": "projectile", "power": 13, "range": 195}, "r_bolt_plus": {"kind": "projectile", "power": 16, "range": 200},
			"r_ult": {"kind": "signature", "power": 40}, "r_harden": {"kind": "status", "target": "self", "status": "def_up"}},
		"creatures": {
			"caterpie": {"moves": ["tackle", "r_bolt"], "signature": "r_ult", "partner_skill": "r_bolt", "evolution": {"max_stage": 3, "stages": [
				{"stage": 1, "move_overrides": {}},
				{"stage": 2, "move_overrides": {"r_bolt": "r_bolt_plus", "tackle": "r_harden"}},
				{"stage": 3, "move_overrides": {"tackle": "tackle"}}]}},
			"pikachu": {"moves": ["r_bolt", "r_bolt"]},
		},
	}
	var canon := {
		"schema_version": 1,
		"moves": {
			"tackle": {"kind": "melee", "power": 50, "canon": {"type": "Normal"}},
			"string_shot": {"kind": "status", "status_target": "area_enemy", "status": "speed_down_1", "radius": 120, "canon": {"type": "bug", "name_en": "String Shot", "name_zh": "吐丝"}},
			"bug_bite": {"kind": "melee", "power": 30, "range": 40, "canon": {"type": "bug", "name_en": "Bug Bite"}},
			"protect": {"kind": "protect", "status": "protect", "windup": 0.05, "cooldown": 8.0, "canon": {"type": "normal"}},
			"bad": {"kind": "teleport"},
			"also_bad": "nope",
		},
		"learnsets": {
			"caterpie": {"stage_1": {"moves": ["bug_bite", "string_shot"], "partner_skill": "bug_bite", "source": {"game": "scarlet-violet", "method": "level-up"}},
				"3": {"moves": ["bug_bite", "missing_move"]}, "stage_2": {"signature": "bug_bite"}},
			"pikachu": {"1": {"moves": ["bug_bite", "protect"]}},
			"mewtwo": {"1": {"moves": ["bug_bite", "protect"]}},
		},
	}
	var issues: Array[String] = BattleConfig.merge_sources(base, roster, canon)
	var mv: Dictionary = base["moves"]
	_check(int(mv["tackle"]["power"]) == 11, "battle_config overrides roster and canon (tackle 11)")
	_check(mv.has("r_bolt") and mv.has("string_shot") and mv.has("protect"), "all sources merged")
	_check(String(mv["string_shot"]["type"]) == "bug" and String(mv["string_shot"]["display_name"]) == "STRING SHOT" and String(mv["string_shot"]["target"]) == "area_enemy", "canon defaults: type / name / target from status_target")
	_check(float(mv["string_shot"]["windup"]) > 0.0 and mv["string_shot"].has("cooldown"), "canon missing timing filled with defaults")
	_check(not mv.has("bad") and not mv.has("also_bad"), "invalid canon moves skipped")
	var cat: Dictionary = base["creatures"]["caterpie"]
	_check(cat["moves"] == ["bug_bite", "string_shot"] and String(cat["partner_skill"]) == "bug_bite", "learnset stage 1 overrides template moves / partner skill")
	var u := BattleUnit.new()
	u.setup("t_0", "player", 0, "caterpie", cat)
	_check(Array(u.move_ids) == ["bug_bite", "string_shot"], "stage 1 moves (%s)" % str(u.move_ids))
	u.apply_stage(cat, 2)
	_check(Array(u.move_ids) == ["r_harden", "r_bolt_plus"], "stage 2 keeps template moves (%s)" % str(u.move_ids))
	u.apply_stage(cat, 3)
	_check(Array(u.move_ids) == ["tackle", "r_bolt_plus"], "stage 3 template kept (invalid learnset skipped) (%s)" % str(u.move_ids))
	_check(String(BattleUnit.stage_entry(cat, 2).get("signature", "")) != "bug_bite", "non-signature move rejected as signature")
	_check(base["creatures"]["pikachu"]["moves"] == ["tackle", "tackle"], "handcrafted creature not overridden by learnsets")
	var joined := " | ".join(issues)
	_check(joined.contains("bad") and joined.contains("missing") and joined.contains("mewtwo") and joined.contains("signature"), "issues recorded (%s)" % joined)
	# canon_merge.override_handcrafted = true：第一批手工配置也被 learnset 覆盖
	var b1 := {"canon_merge": {"override_handcrafted": true}, "moves": {}, "creatures": {"pikachu": {"moves": ["tackle", "tackle"], "evolution": {"max_stage": 1, "stages": [{"stage": 1}]}}}}
	BattleConfig.merge_sources(b1, {"moves": {}, "creatures": {}}, canon)
	_check(b1["creatures"]["pikachu"]["moves"] == ["bug_bite", "protect"], "override_handcrafted switch applies learnsets to handcrafted creatures")
	# 缺失 / 损坏的 moves_canon：安全回退
	var b2 := {"moves": {"tackle": {"kind": "melee", "power": 11}}, "creatures": {}}
	_check(BattleConfig.merge_sources(b2, roster, null).is_empty() and int(b2["moves"]["tackle"]["power"]) == 11, "no canon file -> no issues")
	var b3 := {"moves": {}, "creatures": {}}
	_check(BattleConfig.merge_sources(b3, roster, "oops").size() == 1 and b3["moves"].has("r_bolt"), "malformed canon root -> fallback with one issue")
	# 真实数据：所有宝可梦的配招 / 绝招 / 伙伴技都存在
	var cfg = BattleConfig.load_default()
	var missing: Array = []
	for cid in cfg.section("creatures"):
		var c: Dictionary = cfg.creature(String(cid))
		var ids: Array = (c.get("moves", []) as Array).duplicate()
		ids.append(String(c.get("signature", "")))
		ids.append(String(c.get("partner_skill", "")))
		for s in (c.get("evolution", {}) as Dictionary).get("stages", []):
			for k in ((s as Dictionary).get("move_overrides", {}) as Dictionary):
				ids.append(String((s as Dictionary)["move_overrides"][k]))
			for f in ["signature", "partner_skill"]:
				if (s as Dictionary).has(f):
					ids.append(String((s as Dictionary)[f]))
		for mid in ids:
			if String(mid) != "" and cfg.move(String(mid)).is_empty():
				missing.append("%s:%s" % [cid, mid])
	_check(missing.is_empty(), "every referenced move exists after merge (%s)" % str(missing))
	print("  moves_canon.json present: %s, merged moves %d, merge issues %d" % [FileAccess.file_exists(BattleConfig.CANON_PATH), cfg.section("moves").size(), cfg.merge_issues.size()])


# ---------------------------------------------------------------- 1.7 体型

# 配置指纹（服务端 start.config_hash）：同内容稳定；招式库缺失回退、canon 招式数值变化都会改变指纹。
func _test_config_fingerprint() -> void:
	var a = BattleConfig.load_default()
	var b = BattleConfig.load_default()
	_check(a.fingerprint().length() == 16 and a.fingerprint() == b.fingerprint(), "fingerprint stable across loads (%s)" % a.fingerprint())
	_check(BattleConfig.from_dict(a.data).fingerprint() == a.fingerprint(), "fingerprint depends only on merged content")
	var base: Variant = JSON.parse_string(FileAccess.get_file_as_string(BattleConfig.DEFAULT_PATH))
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string(BattleConfig.ROSTER_PATH))
	var canon: Variant = JSON.parse_string(FileAccess.get_file_as_string(BattleConfig.CANON_PATH))
	if not _check(base is Dictionary and roster is Dictionary and canon is Dictionary, "source files parse"):
		return
	# load_default 在 merge_sources 之后还叠加个性层（v7）、审核配招与招式（#25）、伙伴支援（883d78b）和大招模式，
	# 所以这里只比较 merge_sources 这一层：同输入可复现，缺 / 改 canon 都会改变指纹
	var with_canon: Dictionary = (base as Dictionary).duplicate(true)
	BattleConfig.merge_sources(with_canon, roster, canon)
	var merged_fp: String = BattleConfig.from_dict(with_canon).fingerprint()
	# 叠加层也必须进入指纹：改一招只由审核层提供的招式（不在 canon 里），load_default 的指纹必须变
	var layered: Dictionary = a.data.duplicate(true)
	var layered_moves: Dictionary = layered.get("moves", {})
	if _check(layered_moves.has("curated_hyper_beam") and not ((canon as Dictionary).get("moves", {}) as Dictionary).has("curated_hyper_beam"), "curated layer move present only after load_default"):
		(layered_moves["curated_hyper_beam"] as Dictionary)["power"] = float((layered_moves["curated_hyper_beam"] as Dictionary).get("power", 0.0)) + 7.0
		_check(BattleConfig.from_dict(layered).fingerprint() != a.fingerprint(), "changing a curated-layer move changes the load_default fingerprint")
	var no_canon: Dictionary = (base as Dictionary).duplicate(true)
	BattleConfig.merge_sources(no_canon, roster, null)
	_check(BattleConfig.from_dict(no_canon).fingerprint() != merged_fp, "missing moves_canon.json changes the fingerprint (same version %d)" % int(no_canon.get("version", 0)))
	var tweaked: Dictionary = (canon as Dictionary).duplicate(true)
	var mid: String = String(((tweaked["moves"] as Dictionary).keys())[0])
	((tweaked["moves"] as Dictionary)[mid] as Dictionary)["power"] = float(((tweaked["moves"] as Dictionary)[mid] as Dictionary).get("power", 0.0)) + 7.0
	var with_tweak: Dictionary = (base as Dictionary).duplicate(true)
	BattleConfig.merge_sources(with_tweak, roster, tweaked)
	_check(BattleConfig.from_dict(with_tweak).fingerprint() != merged_fp, "changing one canon move (%s) changes the fingerprint" % mid)


func _test_basic_attack_weight() -> void:
	var sim = _new_sim(24, _exact)
	var attacker = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	var basic: String = attacker.move_ids[0]
	var signature: String = attacker.signature_move_id
	var full: float = sim.estimate_damage(attacker, target, basic, false)
	var ult: float = sim.estimate_damage(attacker, target, signature, false)
	var partner: float = sim.estimate_damage(attacker, target, attacker.partner_skill_id, false)
	var mult: float = float(_base["combat"]["basic_attack_damage_mult"])
	_check(mult > 1.0, "normal attacks gain damage")
	_check(full > 0.0 and ult > 0.0, "attacks have positive damage")
	var old_mult: float = sim.config.data["combat"]["basic_attack_damage_mult"]
	sim.config.data["combat"]["basic_attack_damage_mult"] = 1.0
	_check(absf(full / sim.estimate_damage(attacker, target, basic, false) - old_mult) < 0.001, "basic damage multiplier applied")
	_check(absf(ult - sim.estimate_damage(attacker, target, signature, false)) < 0.001, "signature damage unchanged")
	_check(absf(partner - sim.estimate_damage(attacker, target, attacker.partner_skill_id, false)) < 0.001, "partner skill damage unchanged")


func _test_body_scale() -> void:
	var sim = _new_sim(24, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["charmander", "pikachu", "bulbasaur"])
	_settle(sim)
	var ch = sim.get_active_unit("player")
	var r0: float = float(_base["creatures"]["charmander"]["radius"])
	var c: Dictionary = _base["creatures"]["charmander"]
	var s0: float = float(c["visual_scale"])
	_check(is_equal_approx(ch.visual_scale, s0) and is_equal_approx(ch.radius, r0), "stage 1 species scale")
	for stage in [2, 3]:
		var expected: float = float((c["evolution"]["stages"][stage - 1] as Dictionary)["visual_scale"])
		_check(_play(sim, "player", "evolve") and is_equal_approx(ch.visual_scale, expected) and is_equal_approx(ch.radius, r0 * expected / s0), "stage %d species scale" % stage)
	var pk = sim.units["player_1"]
	sim.evolve_unit(pk)
	var pk_cfg: Dictionary = _base["creatures"]["pikachu"]
	var pk_scale: float = float(pk_cfg["evolution"]["stages"][1]["visual_scale"])
	_check(is_equal_approx(pk.visual_scale, pk_scale) and is_equal_approx(pk.radius, float(pk_cfg["radius"]) * pk_scale / float(pk_cfg["visual_scale"])), "2-stage final species scale")
	# 逐只覆盖
	var sim2 = _new_sim(24, func(d: Dictionary) -> void:
		_quiet(d)
		(d["creatures"]["pikachu"]["evolution"]["stages"][1] as Dictionary)["visual_scale"] = 1.5
		(d["creatures"]["pikachu"]["evolution"]["stages"][1] as Dictionary)["radius_mult"] = 1.3)
	_settle(sim2)
	var p2 = sim2.get_active_unit("player")
	# 靠墙进化：半径变大后夹回边界
	p2.position = Vector2(p2.radius, 300)
	sim2.evolve_unit(p2)
	_check(is_equal_approx(p2.visual_scale, 1.5) and is_equal_approx(p2.radius, float(_base["creatures"]["pikachu"]["radius"]) * 1.3), "per-creature override")
	_check(p2.position.x >= p2.radius - 0.001, "evolving at the wall clamps to the new radius")
	# 快照
	var snap: Dictionary = sim.snapshot("player")
	_check(is_equal_approx(float(snap["units"][ch.id]["visual_scale"]), ch.visual_scale) and is_equal_approx(float(snap["units"][ch.id]["radius"]), ch.radius), "snapshot visual_scale / radius")
	var mirror = BattleSim.new(_cfg(), 1)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(snap)) as Dictionary)
	_check(is_equal_approx(mirror.units[ch.id].radius, ch.radius) and is_equal_approx(mirror.units[ch.id].visual_scale, ch.visual_scale), "mirror radius / scale")
	# 软分离用新半径
	var en = sim.get_active_unit("opponent")
	ch.position = Vector2(240, 300)
	en.position = Vector2(245, 300)
	sim._separate_units()
	_check(ch.position.distance_to(en.position) >= ch.radius + en.radius - 0.01, "separation uses the evolved radius")
	# 近战接触距离用新半径
	var sim3 = _new_sim(25, _exact)
	_settle(sim3)
	_immortal(sim3)
	var me = sim3.get_active_unit("player")
	var tgt = sim3.get_active_unit("opponent")
	sim3.evolve_unit(me)
	_immortal(sim3)
	var reach: float = float(sim3.config.move("quick_attack")["range"]) * BattleSim.MELEE_REACH_TOLERANCE
	for case in [[reach - 0.5, true], [reach + 0.5, false]]:
		me.position = Vector2(240, 400)
		tgt.position = me.position + Vector2(0, -(me.radius + tgt.radius + float(case[0])))
		me.current_move_id = "quick_attack"
		me.target_id = tgt.id
		sim3.resolve_attack(me)
		var hit := not _find(_drain(sim3), "damage", {"source_id": me.id}).is_empty()
		_check(hit == bool(case[1]), "melee edge %.1f with evolved radius -> hit %s" % [float(case[0]), str(case[1])])


# ---------------------------------------------------------------- 1.8 合作剧情

func _coop_stage() -> Dictionary:
	return {"id": "stage_test", "tactics_profile": "defensive",
		"coop_enemy_teams": [["caterpie", "weedle", "pidgey"], ["rattata", "spearow", "ekans"]],
		"coop_profiles": ["aggressive", "evolver"]}


func _coop_run(rng_seed: int, seconds: float) -> Dictionary:
	var coop: Dictionary = BattleSim.coop_match(_coop_stage(), COOP_A1, COOP_A2)
	var sim = BattleSim.new(_cfg(), rng_seed, {}, coop["match"])
	sim.apply_coop(coop)
	var log: Array = []
	var played := {}
	var attackers := {}
	while not sim.is_over and sim.elapsed < seconds:
		sim.step()
		for ev in sim.drain_events():
			log.append(var_to_str(ev))
			match String(ev["type"]):
				"card_played":
					played[String(ev["side"])] = int(played.get(String(ev["side"]), 0)) + 1
				"attack_started":
					var side := String(sim.units[String(ev["unit_id"])].side)
					attackers[side] = int(attackers.get(side, 0)) + 1
	return {"sim": sim, "log": log, "played": played, "attackers": attackers, "coop": coop}


func _test_coop() -> void:
	var coop: Dictionary = BattleSim.coop_match(_coop_stage(), COOP_A1, COOP_A2)
	var m: Dictionary = coop["match"]
	_check(String(m["mode"]) == "2v2" and (m["seats"] as Array).size() == 4 and (coop["issues"] as Array).is_empty(), "coop match: 2v2 with 4 seats, no issues")
	_check(coop["profiles"] == {"b1": "aggressive", "b2": "evolver"} and coop["tactics"] == {"a1": false, "a2": false, "b1": true, "b2": true}, "profiles / tactics map")
	var r := _coop_run(31, 60.0)
	var sim = r["sim"]
	_check(sim.match_issues.is_empty(), "coop seats valid")
	_check(sim.teams["b1"].size() == 3 and sim.units["b1_0"].creature_id == "caterpie" and sim.units["b2_0"].creature_id == "rattata", "AI rosters from coop_enemy_teams")
	_check(sim.units["a1_0"].creature_id == "pikachu" and sim.units["a2_0"].creature_id == "charmander", "human rosters")
	_check(not sim.is_tactics_enabled("a1") and not sim.is_tactics_enabled("a2") and sim.is_tactics_enabled("b1") and sim.is_tactics_enabled("b2"), "tactics: a1/a2 off, b1/b2 on")
	_check(sim.tactics_profile("b1") == "aggressive" and sim.tactics_profile("b2") == "evolver", "per-seat profiles")
	var played: Dictionary = r["played"]
	_check(not played.has("a1") and not played.has("a2"), "human seats never auto-play cards (%s)" % str(played))
	_check(int(played.get("b1", 0)) > 0 and int(played.get("b2", 0)) > 0, "both AI seats play cards (%s)" % str(played))
	var att: Dictionary = r["attackers"]
	_check(int(att.get("a1", 0)) > 0 and int(att.get("a2", 0)) > 0 and int(att.get("b1", 0)) > 0 and int(att.get("b2", 0)) > 0, "all four seats' units fight (%s)" % str(att))
	# 重放一致
	_check(r["log"] == _coop_run(31, 60.0)["log"], "coop replay identical")
	# 打到结束：按队伍判定
	var full := _coop_run(32, 400.0)
	_check(full["sim"].is_over and ["A", "B", "draw"].has(String(full["sim"].winner_team)), "coop match ends with a team result (%s)" % full["sim"].winner_team)
	# 缺少 coop_enemy_teams / coop_profiles：回落关卡画像与缺省阵容，并说明
	var bare: Dictionary = BattleSim.coop_match({"id": "s0", "tactics_profile": "defensive"}, COOP_A1, COOP_A2)
	_check(not (bare["issues"] as Array).is_empty() and bare["profiles"] == {"b1": "defensive", "b2": "defensive"}, "fallback profiles + issue")
	var sim2 = BattleSim.new(_cfg(), 3, {}, bare["match"])
	sim2.apply_coop(bare)
	_check(sim2.teams["b1"].size() == 3 and sim2.is_tactics_enabled("b1") and not sim2.is_tactics_enabled("a1"), "fallback rosters from default_roster")


# ---------------------------------------------------------------- 快照往返

func _test_snapshot_v5() -> void:
	var sim = _new_sim(26, _quiet)
	_settle(sim)
	_immortal(sim)
	var me = sim.get_active_unit("player")
	_check(_play(sim, "player", "evolve"), "evolve")
	sim.apply_status(me, "attack_up_2", 0.0, me.id)
	sim.apply_status(me, "attack_up_2", 0.0, me.id)
	sim.apply_status(sim.get_active_unit("opponent"), "sleep", 0.0, me.id)
	_set_balls(sim, "player", 5)
	_check(_play(sim, "player", "partner", {}), "partner")
	_step_seconds(sim, 0.5)
	for viewer in ["player", "opponent", ""]:
		var snap: Dictionary = sim.snapshot(viewer)
		var mirror = BattleSim.new(_cfg(), 1)
		mirror.load_snapshot(Serde.from_json(Serde.to_json(snap)) as Dictionary)
		var back: Dictionary = mirror.snapshot(viewer)
		for uid in snap["units"]:
			var a: Dictionary = snap["units"][uid]
			var b: Dictionary = back["units"][uid]
			for k in ["hp", "max_hp", "evolution_stage", "state", "is_partner"]:
				_check(a[k] == b[k], "%s %s.%s roundtrip" % [viewer, uid, k])
			_check(var_to_str(a["statuses"]) == var_to_str(b["statuses"]) or _status_close(a["statuses"], b["statuses"]), "%s %s statuses roundtrip" % [viewer, uid])
			_check(absf(float(a["radius"]) - float(b["radius"])) < 0.001 and absf(float(a["visual_scale"]) - float(b["visual_scale"])) < 0.001, "%s %s radius / scale" % [viewer, uid])
		for side in ["player", "opponent"]:
			for k in ["hand_count", "random_hand_count", "pokeballs"]:
				_check(int(snap["sides"][side][k]) == int(back["sides"][side][k]), "%s sides.%s.%s" % [viewer, side, k])
			_check(absf(float(snap["sides"][side]["swap_cooldown"]) - float(back["sides"][side]["swap_cooldown"])) < 0.001, "%s swap_cooldown" % viewer)
		_check(var_to_str(snap["hand"]) == var_to_str(back["hand"]), "%s hand roundtrip" % viewer)


func _status_close(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
		if int(a[k]["stacks"]) != int(b[k]["stacks"]) or absf(float(a[k]["time_left"]) - float(b[k]["time_left"])) > 0.001 or String(a[k].get("source", "")) != String(b[k].get("source", "")):
			return false
	return true


# ---------------------------------------------------------------- v6 席位加成（契约 v6 第 3 节）

const BONUS_P := ["bulbasaur", "charmander", "squirtle"]
const BONUS_O := ["charmander", "pikachu", "farfetchd"]


func _bonus_match(opp_extra: Dictionary, p_mode: String = "1v1") -> Dictionary:
	if p_mode == "2v2":
		var b1 := {"side": "b1", "team": "B", "roster": BONUS_O.duplicate()}
		b1.merge(opp_extra)
		return {"mode": "2v2", "seats": [
			{"side": "a1", "team": "A", "roster": BONUS_P.duplicate()},
			{"side": "a2", "team": "A", "roster": BONUS_P.duplicate()},
			b1,
			{"side": "b2", "team": "B", "roster": ["geodude", "abra", "oddish"]},
		]}
	var opp := {"side": "opponent", "team": "B", "roster": BONUS_O.duplicate()}
	opp.merge(opp_extra)
	return {"mode": "1v1", "seats": [{"side": "player", "team": "A", "roster": BONUS_P.duplicate()}, opp]}


func _bonus_log(rng_seed: int, m: Dictionary, seconds: float = 60.0) -> Dictionary:
	var sim = BattleSim.new(_cfg(), rng_seed, {}, m)
	for side in sim.sides:
		sim.set_tactics(side, true, "default")
	var log: Array = []
	while not sim.is_over and sim.elapsed < seconds:
		sim.step()
		for ev in sim.drain_events():
			log.append(var_to_str(ev))
	return {"log": log, "snap": var_to_str(sim.snapshot("")), "issues": sim.match_issues.duplicate()}


# 显式写出缺省加成（start_stage 1、倍率全 1.0）与不写完全一致；快照不出现 stat_mult。
func _test_seat_bonus_default() -> void:
	for p_mode in ["1v1", "2v2"]:
		var plain := _bonus_log(61, _bonus_match({}, p_mode))
		var dflt := _bonus_log(61, _bonus_match({"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}}, p_mode))
		_check((plain["issues"] as Array).is_empty() and (dflt["issues"] as Array).is_empty(), "%s no issues for default bonus" % p_mode)
		_check(plain["log"] == dflt["log"] and plain["snap"] == dflt["snap"], "%s default bonus == no bonus (events + snapshot)" % p_mode)
		_check(not String(plain["snap"]).contains("stat_mult"), "%s snapshot has no stat_mult without bonus" % p_mode)
	var sim = BattleSim.new(_cfg(), 3, {}, _bonus_match({}))
	_check(sim.seat_bonus.is_empty(), "seat_bonus empty by default")
	for uid in sim.units:
		_check(not sim.units[uid].has_stat_bonus(), "%s no stat bonus by default" % uid)


func _test_seat_bonus_stage() -> void:
	var sim = BattleSim.new(_cfg(), 5, {}, _bonus_match({"start_stage": 2}))
	_check(sim.match_issues.is_empty(), "start_stage 2 accepted (%s)" % str(sim.match_issues))
	var by_cid := {}
	for uid in sim.teams["opponent"]:
		by_cid[sim.units[uid].creature_id] = sim.units[uid]
	var ch = by_cid["charmander"]
	var pk = by_cid["pikachu"]
	var ff = by_cid["farfetchd"]
	_check(ch.evolution_stage == 2 and pk.evolution_stage == 2, "charmander / pikachu start at stage 2")
	_check(ff.evolution_stage == 1, "farfetchd (max 1) clamped to stage 1")
	for u in [ch, pk, ff]:
		var ref := BattleUnit.new()
		ref.setup("ref", "opponent", 0, u.creature_id, sim.config.creature(u.creature_id), sim._scale_defaults())
		ref.apply_stage(sim.config.creature(u.creature_id), u.evolution_stage)
		_check(u.max_hp == ref.max_hp and u.hp == u.max_hp, "%s full HP of its start stage (%d/%d vs %d)" % [u.creature_id, u.hp, u.max_hp, ref.max_hp])
		_check(u.attack == ref.attack and u.defense == ref.defense and u.move_ids == ref.move_ids, "%s stage stats / moves" % u.creature_id)
		_check(u.signature_move_id == ref.signature_move_id and absf(u.radius - ref.radius) < 0.0001 and absf(u.visual_scale - ref.visual_scale) < 0.0001, "%s signature / body scale" % u.creature_id)
	for uid in sim.teams["player"]:
		_check(sim.units[uid].evolution_stage == 1, "player seat unaffected")
	# 仍可继续进化（阶段 2 → 3），已损 HP 规则照旧
	ch.hp = ch.max_hp - 20
	sim.evolve_unit(ch)
	_check(ch.evolution_stage == 3 and ch.hp == ch.max_hp - 20, "start-stage unit can still evolve with lost HP kept")
	# 超出上限夹到最大阶段
	var hi = BattleSim.new(_cfg(), 5, {}, _bonus_match({"start_stage": 9}))
	_check(hi.match_issues.is_empty(), "start_stage above max is clamped silently")
	for uid in hi.teams["opponent"]:
		var u = hi.units[uid]
		_check(u.evolution_stage == u.max_evolution_stage and u.hp == u.max_hp, "%s clamped to max stage %d" % [u.creature_id, u.max_evolution_stage])
	# 2v2：只影响带加成的席位
	var duo = BattleSim.new(_cfg(), 5, {}, _bonus_match({"start_stage": 2}, "2v2"))
	_check(duo.match_issues.is_empty(), "2v2 seat bonus accepted")
	_check(duo.units[duo.teams["b1"][0]].evolution_stage == 2 and duo.units[duo.teams["b2"][0]].evolution_stage == 1, "2v2 bonus only on b1")


func _test_seat_bonus_mult() -> void:
	var mult := {"hp": 1.2, "attack": 1.1, "defense": 1.25}
	var sim = BattleSim.new(_cfg(), 7, {}, _bonus_match({"start_stage": 2, "stat_mult": mult}))
	_check(sim.match_issues.is_empty(), "stat_mult accepted (%s)" % str(sim.match_issues))
	for uid in sim.teams["opponent"]:
		var u = sim.units[uid]
		var cr: Dictionary = sim.config.creature(u.creature_id)
		var e := BattleUnit.stage_entry(cr, u.evolution_stage)
		var want_hp := maxi(1, int(round(float(u.base_max_hp) * float(e.get("hp_mult", 1.0)) * 1.2)))
		var want_atk := maxi(1, int(round(float(u.base_attack) * float(e.get("attack_mult", 1.0)) * 1.1)))
		var want_def := maxi(1, int(round(float(u.base_defense) * float(e.get("defense_mult", 1.0)) * 1.25)))
		_check(u.max_hp == want_hp and u.hp == want_hp, "%s hp × 1.2 after stage mult (%d vs %d)" % [u.creature_id, u.max_hp, want_hp])
		_check(u.attack == want_atk and u.defense == want_def, "%s attack / defense mult" % u.creature_id)
		_check(absf(sim.effective_attack(u) - float(u.attack)) < 0.0001, "%s effective attack uses boosted stat" % u.creature_id)
	var p = sim.units[sim.teams["player"][0]]
	_check(not p.has_stat_bonus(), "player seat has no mult")
	# 进化后倍率继续生效
	var ch = sim.units[sim.teams["opponent"][0]]
	sim.evolve_unit(ch)
	var e3 := BattleUnit.stage_entry(sim.config.creature(ch.creature_id), 3)
	_check(ch.max_hp == maxi(1, int(round(float(ch.base_max_hp) * float(e3.get("hp_mult", 1.0)) * 1.2))), "mult kept after evolution")


func _test_seat_bonus_invalid() -> void:
	BattleSim.report_match_issues = false
	var cases := [
		[{"stat_mult": {"hp": 2.0}}, "hp", 1.25],
		[{"stat_mult": {"attack": 0.5}}, "attack", 1.0],
		[{"stat_mult": {"defense": "x"}}, "defense", 1.0],
		[{"stat_mult": {"speed": 1.2, "hp": 1.1}}, "hp", 1.1],
	]
	for c in cases:
		var sim = BattleSim.new(_cfg(), 9, {}, _bonus_match(c[0]))
		_check(sim.match_issues.size() == 1, "%s -> one issue (%s)" % [str(c[0]), str(sim.match_issues)])
		var u = sim.units[sim.teams["opponent"][0]]
		var got: float = float(u.stat_bonus_view()[String(c[1])])
		_check(absf(got - float(c[2])) < 0.0001, "%s -> %s mult %.2f (got %.2f)" % [str(c[0]), String(c[1]), float(c[2]), got])
	var s0 = BattleSim.new(_cfg(), 9, {}, _bonus_match({"start_stage": 0}))
	_check(s0.match_issues.size() == 1 and s0.seat_bonus.is_empty(), "start_stage 0 -> issue, clamped to 1 (no bonus)")
	var s1 = BattleSim.new(_cfg(), 9, {}, _bonus_match({"start_stage": "two"}))
	_check(s1.match_issues.size() == 1 and s1.units[s1.teams["opponent"][0]].evolution_stage == 1, "non-integer start_stage ignored")
	var s2 = BattleSim.new(_cfg(), 9, {}, _bonus_match({"start_stage": 2.0}))
	_check(s2.match_issues.is_empty() and s2.units[s2.teams["opponent"][0]].evolution_stage == 2, "integral float start_stage (JSON) accepted")
	var s3 = BattleSim.new(_cfg(), 9, {}, _bonus_match({"stat_mult": [1.2]}))
	_check(s3.match_issues.size() == 1 and s3.seat_bonus.is_empty(), "non-dict stat_mult ignored")
	var s4 = BattleSim.new(_cfg(), 9, {}, _bonus_match({"stat_mult": {"hp": NAN}}))
	_check(s4.match_issues.size() == 1 and s4.seat_bonus.is_empty(), "NaN mult ignored")
	BattleSim.report_match_issues = true


func _test_seat_bonus_snapshot() -> void:
	var m := _bonus_match({"start_stage": 2, "stat_mult": {"hp": 1.15, "attack": 1.2, "defense": 1.1}})
	var sim = BattleSim.new(_cfg(), 11, {}, m)
	for side in sim.sides:
		sim.set_tactics(side, true, "default")
	_step_seconds(sim, 8.0)
	var snap: Dictionary = sim.snapshot("player")
	for uid in snap["units"]:
		var d: Dictionary = snap["units"][uid]
		_check(d.has("stat_mult") == (String(d["side"]) == "opponent"), "%s stat_mult only on bonus seat" % uid)
	# 镜像：默认构造（无加成）后载入，数值与原局一致；再载入无加成快照时恢复为无加成
	var mirror = BattleSim.new(_cfg(), 1)
	mirror.load_snapshot(Serde.from_json(Serde.to_json(snap)) as Dictionary)
	for uid in sim.units:
		var a = sim.units[uid]
		var b = mirror.units[uid]
		_check(a.max_hp == b.max_hp and a.hp == b.hp and a.attack == b.attack and a.defense == b.defense and a.evolution_stage == b.evolution_stage,
			"%s stats survive snapshot (%d/%d/%d vs %d/%d/%d)" % [uid, a.max_hp, a.attack, a.defense, b.max_hp, b.attack, b.defense])
	var back: Dictionary = mirror.snapshot("player")
	for uid in snap["units"]:
		_check(var_to_str(snap["units"][uid].get("stat_mult")) == var_to_str(back["units"][uid].get("stat_mult")), "%s stat_mult roundtrip" % uid)
	var plain = BattleSim.new(_cfg(), 11, {}, _bonus_match({}))
	mirror.load_snapshot(Serde.from_json(Serde.to_json(plain.snapshot("player"))) as Dictionary)
	for uid in plain.units:
		_check(not mirror.units[uid].has_stat_bonus() and mirror.units[uid].attack == plain.units[uid].attack, "%s bonus cleared by plain snapshot" % uid)
	# 确定性：同种子同加成 → 事件与快照逐条一致；1v1 与 2v2
	for p_mode in ["1v1", "2v2"]:
		var mm := _bonus_match({"start_stage": 2, "stat_mult": {"hp": 1.1, "attack": 1.1, "defense": 1.1}}, p_mode)
		var a := _bonus_log(77, mm, 90.0)
		var b := _bonus_log(77, mm, 90.0)
		_check(a["log"] == b["log"] and a["snap"] == b["snap"], "%s seat bonus replay identical" % p_mode)
		_check(a["log"] != _bonus_log(77, _bonus_match({}, p_mode), 90.0)["log"], "%s seat bonus changes the match" % p_mode)
