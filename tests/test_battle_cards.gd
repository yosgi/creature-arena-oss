extends SceneTree

# 卡牌系统 headless 测试（v2）：出牌校验与拒绝原因、精灵球与抽牌、专属绝招蓄力与结算、护盾、
# 战术 AI 出牌、快照往返、确定性、事件字段，以及"玩家 bot vs 战术 AI"的平衡统计。
#   godot --headless --path . -s res://tests/test_battle_cards.gd
# 失败时 printerr 并以 1 退出；全部通过打印 PASS 汇总并以 0 退出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Serde := preload("res://scripts/net/serde.gd")

# 契约事件表：type -> 必填字段（type、time、tick 另行检查）
const EVENT_FIELDS := {
	"battle_started": [],
	"unit_spawned": ["unit_id", "side", "creature_id", "position"],
	"ai_state_changed": ["unit_id", "state", "target_id"],
	"attack_started": ["unit_id", "target_id", "move_id", "windup"],
	"projectile_launched": ["projectile_id", "unit_id", "target_id", "move_id", "from", "to", "velocity", "side"],
	"projectile_ended": ["projectile_id", "move_id", "position", "hit", "reason"],
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier"],
	"heal": ["unit_id", "amount", "hp", "max_hp"],
	"unit_fainted": ["unit_id", "side"],
	"unit_swapped": ["side", "out_id", "in_id", "forced"],
	"terrain_changed": ["terrain", "duration", "by_side"],
	"terrain_expired": ["terrain"],
	"battle_ended": ["winner", "reason"],
	"pokeballs_changed": ["side", "pokeballs", "delta", "reason"],
	"card_drawn": ["side", "card", "reason"],
	"signature_ready": ["side", "unit_id", "card"],
	"card_played": ["side", "card_id", "def_id", "kind", "arg", "unit_id", "target", "cost"],
	"card_rejected": ["side", "card_id", "reason"],
	"shield_applied": ["unit_id", "side", "duration", "reduction"],
	"shield_expired": ["unit_id", "side"],
	"signature_telegraph": ["telegraph_id", "unit_id", "side", "move_id", "shape", "center", "origin", "direction", "radius", "length", "width", "windup"],
	"signature_resolved": ["telegraph_id", "unit_id", "side", "move_id", "hit_ids"],
	"signature_cancelled": ["telegraph_id", "unit_id", "side", "reason"],
}
const CARD_FIELDS := ["card_id", "def_id", "kind", "arg", "unit_id", "move_id"]
const REJECT_REASONS := ["battle_over", "card_not_in_hand", "insufficient_pokeballs", "invalid_target", "swap_in_progress",
	"no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown", "unknown_card"]
const POKEBALL_REASONS := ["natural", "damage_taken", "card"]
const DRAW_REASONS := ["start", "natural", "hit"]
const CANCEL_REASONS := ["fainted", "swapped"]
const SNAPSHOT_UNIT_FIELDS := ["id", "side", "slot", "creature_id", "hp", "max_hp", "position", "facing", "velocity", "state", "target_id",
	"current_move_id", "action_time_left", "shield_time_left", "signature_charge", "signature_cooldown"]
const SNAPSHOT_KEYS := ["tick", "elapsed", "terrain", "terrain_time_left", "is_over", "winner", "end_reason", "teams", "active",
	"units", "projectiles", "telegraphs", "sides", "hand"]

# 平衡统计
const BALANCE_SEEDS := 20
const MATCH_MIN := 50.0
const MATCH_MAX := 150.0
const SIG_FIRST_MIN := 25.0
const SIG_FIRST_MAX := 45.0
const HIT_RATE_MIN := 0.55
const HIT_RATE_MAX := 0.85
# 玩家 bot：每隔多少秒看一次手牌、低血换人阈值
const BOT_INTERVAL := 0.25
const BOT_SWAP_HP := 0.4

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _seen_types: Dictionary = {}
var _current_test: String = ""


func _initialize() -> void:
	_base = BattleConfig.load_default().data
	_check(not _base.is_empty(), "config loads")
	_run("start_hands", _test_start_hands)
	_run("reject_battle_over", _test_reject_battle_over)
	_run("reject_card_not_in_hand_and_replay", _test_reject_not_in_hand)
	_run("reject_insufficient_pokeballs", _test_reject_pokeballs)
	_run("reject_invalid_target", _test_reject_invalid_target)
	_run("reject_swap_in_progress", _test_reject_swap_in_progress)
	_run("reject_no_bench", _test_reject_no_bench)
	_run("reject_same_terrain", _test_reject_same_terrain)
	_run("reject_owner_not_active", _test_reject_owner_not_active)
	_run("reject_unit_busy", _test_reject_unit_busy)
	_run("reject_signature_cooldown", _test_reject_signature_cooldown)
	_run("reject_unknown_card", _test_reject_unknown_card)
	_run("play_swap_and_terrain", _test_play_swap_terrain)
	_run("pokeballs_natural_and_cap", _test_pokeballs_natural)
	_run("pokeballs_on_damage_taken", _test_pokeballs_damage)
	_run("draw_natural_and_hit", _test_draw_progress)
	_run("hand_full_stops_draw", _test_hand_full)
	_run("weighted_draw", _test_weighted_draw)
	_run("signature_charge_lifecycle", _test_signature_charge)
	_run("signature_pause_on_bench", _test_signature_pause)
	_run("signature_hit_acceleration_and_cooldown", _test_signature_accel)
	_run("signature_circle_hits_inside_only", _test_signature_circle)
	_run("signature_line_hits", _test_signature_line)
	_run("signature_cancelled", _test_signature_cancel)
	_run("shield_reduces_and_does_not_stack", _test_shield)
	_run("tactics_uses_hand", _test_tactics)
	_run("snapshot_roundtrip", _test_snapshot)
	_run("determinism_with_bot", _test_determinism)
	_run("balance", _test_balance)
	_run("all_event_types_seen", _test_all_events_seen)
	if _failures.is_empty():
		print("PASS test_battle_cards: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_battle_cards: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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


# 默认关闭对手战术，测试自己控制出牌。
func _new_sim(rng_seed: int = 1, mutate: Callable = Callable(), tactics: bool = false):
	var sim = BattleSim.new(_cfg(mutate), rng_seed)
	sim.set_tactics_enabled("opponent", tactics)
	return sim


# 资源与蓄力都不自然增长、受击命中也不推进，测试精确控制。
func _quiet(d: Dictionary) -> void:
	var res: Dictionary = d["resources"]
	var pb: Dictionary = res["pokeballs"]
	var dr: Dictionary = res["draw"]
	pb["natural_interval"] = 0.0
	pb["on_damage_taken_per_hp_ratio"] = 0.0
	dr["natural_interval"] = 0.0
	dr["on_damage_dealt_per_hp_ratio"] = 0.0
	var sig: Dictionary = d["cards"]["signature"]
	sig["charge_seconds"] = 0.0
	sig["on_damage_dealt_per_hp_ratio"] = 0.0


func _drain(sim) -> Array:
	var evs: Array = sim.drain_events()
	for ev in evs:
		_validate_event(sim, ev)
	return evs


func _validate_card(card: Variant, where: String) -> void:
	if not card is Dictionary:
		_check(false, "%s card not a Dictionary" % where)
		return
	for f in CARD_FIELDS:
		if not (card as Dictionary).has(f) or typeof((card as Dictionary)[f]) != TYPE_STRING:
			_check(false, "%s card missing string field %s" % [where, f])


func _validate_event(sim, ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if not EVENT_FIELDS.has(type):
		_check(false, "unknown event type %s" % type)
		return
	_seen_types[type] = true
	if typeof(ev.get("time")) != TYPE_FLOAT:
		_check(false, "%s missing float time" % type)
	if typeof(ev.get("tick")) != TYPE_INT or int(ev["tick"]) < 0 or int(ev["tick"]) > sim.tick:
		_check(false, "%s bad tick %s" % [type, str(ev.get("tick"))])
	for field in EVENT_FIELDS[type]:
		if not ev.has(field):
			_check(false, "%s missing field %s" % [type, field])
	match type:
		"pokeballs_changed":
			if not POKEBALL_REASONS.has(String(ev.get("reason"))):
				_check(false, "pokeballs_changed bad reason %s" % ev.get("reason"))
			var n: int = int(ev.get("pokeballs", -1))
			if n < 0 or n > int(_base["resources"]["pokeballs"]["max"]):
				_check(false, "pokeballs out of range %d" % n)
		"card_drawn":
			if not DRAW_REASONS.has(String(ev.get("reason"))):
				_check(false, "card_drawn bad reason %s" % ev.get("reason"))
			_validate_card(ev.get("card"), "card_drawn")
		"signature_ready":
			_validate_card(ev.get("card"), "signature_ready")
		"card_rejected":
			if not REJECT_REASONS.has(String(ev.get("reason"))):
				_check(false, "card_rejected bad reason %s" % ev.get("reason"))
		"card_played":
			if typeof(ev.get("target")) != TYPE_DICTIONARY:
				_check(false, "card_played target not Dictionary")
		"signature_cancelled":
			if not CANCEL_REASONS.has(String(ev.get("reason"))):
				_check(false, "signature_cancelled bad reason %s" % ev.get("reason"))
		"signature_resolved":
			if typeof(ev.get("hit_ids")) != TYPE_ARRAY:
				_check(false, "signature_resolved hit_ids not Array")


func _step_seconds(sim, seconds: float, sink: Array = []) -> void:
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		sim.step()
		sink.append_array(_drain(sim))


func _settle(sim, sink: Array = []) -> void:
	for i in 600:
		var p = sim.get_active_unit("player")
		var o = sim.get_active_unit("opponent")
		if p != null and o != null and p.state != "entering" and o.state != "entering":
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


# 测试钩子：直接往手牌里塞一张牌（走 card_rules.add_card，发 card_drawn reason=start）。
func _give(sim, side: String, def_id: String) -> String:
	return String(sim.rules.add_card(sim, side, def_id, "start")["card_id"])


# 所有单位 HP 调到很高，长时间推进时不会倒地（只用于不关心伤害数值的测试）。
func _immortal(sim) -> void:
	for uid in sim.units:
		sim.units[uid].max_hp = 100000
		sim.units[uid].hp = 100000


func _set_balls(sim, side: String, n: int) -> void:
	sim.rules.sides[side]["pokeballs"] = n


func _balls(sim, side: String) -> int:
	return int(sim.get_side_state(side)["pokeballs"])


# 让某单位的专属牌就绪（蓄力置满后推进一 tick）。
func _ready_signature(sim, u) -> String:
	u.signature_charge = 1.0
	sim.step()
	_drain(sim)
	var card: Dictionary = sim.rules.find_signature_card(u.side, u.id)
	return String(card.get("card_id", ""))


# 用于"拒绝时状态不变"的状态摘要。
func _state(sim) -> String:
	var parts: Array = []
	for side in ["player", "opponent"]:
		parts.append(var_to_str(sim.get_hand(side)))
		parts.append(var_to_str(sim.get_side_state(side)))
		parts.append(String(sim.active[side]))
	parts.append(sim.terrain)
	parts.append(str(sim.telegraphs.size()))
	for uid in sim.units:
		var u = sim.units[uid]
		parts.append("%s:%s:%d:%.4f:%.4f:%.4f" % [uid, u.state, u.hp, u.shield_time_left, u.signature_charge, u.signature_cooldown])
	return "|".join(parts)


func _expect_reject(sim, side: String, card_id: String, target: Dictionary, reason: String) -> void:
	_drain(sim)
	var before := _state(sim)
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	_check(not bool(check["ok"]) and String(check["reason"]) == reason, "can_play_card -> %s (got %s)" % [reason, check["reason"]])
	_check(not sim.play_card(side, card_id, target), "play_card rejected (%s)" % reason)
	var evs := _drain(sim)
	var rej := _find(evs, "card_rejected")
	_check(rej.size() == 1 and String(rej[0]["reason"]) == reason and String(rej[0]["card_id"]) == card_id and String(rej[0]["side"]) == side, "one card_rejected %s" % reason)
	_check(_find(evs, "card_played").is_empty() and _find(evs, "pokeballs_changed").is_empty(), "no card_played / pokeball change on %s" % reason)
	_check(_state(sim) == before, "state unchanged on %s" % reason)


# ---------------------------------------------------------------- 开局与拒绝原因

func _test_start_hands() -> void:
	var sim = _new_sim(3)
	var evs := _drain(sim)
	var n: int = int(_base["resources"]["draw"]["start_hand"])
	for side in ["player", "opponent"]:
		var hand: Array = sim.get_hand(side)
		_check(hand.size() == n, "%s start hand %d" % [side, n])
		_check(_find(evs, "card_drawn", {"side": side, "reason": "start"}).size() == n, "%s card_drawn start events" % side)
		for i in hand.size():
			_validate_card(hand[i], "hand")
			_check(String(hand[i]["card_id"]) == "%s_c%d" % [side, i + 1], "card ids monotonic per side")
			_check(String(hand[i]["kind"]) != "signature", "no signature in start hand")
		var st: Dictionary = sim.get_side_state(side)
		_check(int(st["pokeballs"]) == int(_base["resources"]["pokeballs"]["start"]) and int(st["hand_count"]) == n, "%s side state" % side)
		for k in ["pokeballs", "pokeball_progress", "draw_progress", "hand_count"]:
			_check(st.has(k), "side state has %s" % k)
	# get_hand 返回副本
	var h: Array = sim.get_hand("player")
	(h[0] as Dictionary)["kind"] = "hacked"
	_check(String(sim.get_hand("player")[0]["kind"]) != "hacked", "get_hand returns copies")


func _test_reject_battle_over() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["sim"] as Dictionary)["match_time_limit"] = 1.0)
	var cid := _give(sim, "player", "shield")
	_step_seconds(sim, 1.2)
	_check(sim.is_over, "setup: match over")
	_expect_reject(sim, "player", cid, {}, "battle_over")


func _test_reject_not_in_hand() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	_expect_reject(sim, "player", "player_c999", {}, "card_not_in_hand")
	var cid := _give(sim, "player", "shield")
	_expect_reject(sim, "opponent", cid, {}, "card_not_in_hand")
	_check(sim.play_card("player", cid, {}), "first play succeeds")
	_drain(sim)
	_expect_reject(sim, "player", cid, {}, "card_not_in_hand")
	_check(_balls(sim, "player") == 5 - int(_base["cards"]["shield"]["cost"]), "charged exactly once")


func _test_reject_pokeballs() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 0)
	var cid := _give(sim, "player", "shield")
	_expect_reject(sim, "player", cid, {}, "insufficient_pokeballs")
	_check(int(sim.can_play_card("player", cid, {})["cost"]) == int(_base["cards"]["shield"]["cost"]), "cost reported on reject")
	var tid := _give(sim, "player", "terrain_water")
	_set_balls(sim, "player", int(_base["cards"]["terrain_water"]["cost"]) - 1)
	_expect_reject(sim, "player", tid, {}, "insufficient_pokeballs")
	_check(sim.get_card_cost(tid, "player") == int(_base["cards"]["terrain_water"]["cost"]), "get_card_cost by instance id")


func _test_reject_invalid_target() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var sw := _give(sim, "player", "swap")
	_expect_reject(sim, "player", sw, {"unit_id": me.id}, "invalid_target")
	_expect_reject(sim, "player", sw, {"unit_id": enemy.id}, "invalid_target")
	_expect_reject(sim, "player", sw, {"unit_id": "nobody"}, "invalid_target")
	var sh := _give(sim, "player", "shield")
	_expect_reject(sim, "player", sh, {"unit_id": enemy.id}, "invalid_target")
	var bench = sim.get_bench_units("player")[0]
	_expect_reject(sim, "player", sh, {"unit_id": bench.id}, "invalid_target")
	var te := _give(sim, "player", "terrain_grass")
	_expect_reject(sim, "player", te, {"point": Vector2(-5, 10)}, "invalid_target")
	_expect_reject(sim, "player", te, {"point": "center"}, "invalid_target")
	var sig := _ready_signature(sim, me)
	_check(sig != "", "setup: signature card")
	_expect_reject(sim, "player", sig, {}, "invalid_target")
	_expect_reject(sim, "player", sig, {"point": Vector2(240, 9999)}, "invalid_target")
	# 合法目标都能打出
	_check(bool(sim.can_play_card("player", sw, {"unit_id": bench.id})["ok"]), "swap to bench ok")
	_check(bool(sim.can_play_card("player", sw, {})["ok"]), "swap default target ok")
	_check(bool(sim.can_play_card("player", sh, {"unit_id": me.id})["ok"]) and bool(sim.can_play_card("player", sh, {})["ok"]), "shield own active ok")
	_check(bool(sim.can_play_card("player", te, {"point": Vector2(100, 100)})["ok"]) and bool(sim.can_play_card("player", te, {})["ok"]), "terrain point ok")
	_check(bool(sim.can_play_card("player", sig, {"point": enemy.position})["ok"]), "signature point ok")


func _test_reject_swap_in_progress() -> void:
	var sim = _new_sim(1, _quiet)
	_set_balls(sim, "player", 5)
	var cid := _give(sim, "player", "swap")
	_check(sim.get_active_unit("player").state == "entering", "setup: entering")
	_expect_reject(sim, "player", cid, {}, "swap_in_progress")


func _test_reject_no_bench() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"] = {"player": ["pikachu"], "opponent": ["charmander"]})
	_settle(sim)
	_set_balls(sim, "player", 5)
	var cid := _give(sim, "player", "swap")
	_expect_reject(sim, "player", cid, {}, "no_bench")
	# 后备倒地也算 no_bench
	var sim2 = _new_sim(1, _quiet)
	_settle(sim2)
	_set_balls(sim2, "player", 5)
	var bench = sim2.get_bench_units("player")[0]
	bench.hp = 0
	bench.state = "fainted"
	var c2 := _give(sim2, "player", "swap")
	_expect_reject(sim2, "player", c2, {}, "no_bench")


func _test_reject_same_terrain() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	sim.set_terrain("water", "opponent")
	var cid := _give(sim, "player", "terrain_water")
	_expect_reject(sim, "player", cid, {}, "same_terrain")


func _test_reject_owner_not_active() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var me = sim.get_active_unit("player")
	var sig := _ready_signature(sim, me)
	var sw := _give(sim, "player", "swap")
	_check(sim.play_card("player", sw, {}), "swap out the signature owner")
	_drain(sim)
	_check(not sim.rules.find_card("player", sig).is_empty(), "signature card stays in hand after swap")
	_expect_reject(sim, "player", sig, {"point": Vector2(240, 200)}, "owner_not_active")


func _test_reject_unit_busy() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var me = sim.get_active_unit("player")
	var sig := _ready_signature(sim, me)
	# 换下再换上：入场中 -> unit_busy
	sim.swap_in("player", sim.get_swap_target("player"), false)
	_settle(sim)
	sim.swap_in("player", me.id, false)
	_check(me.state == "entering", "setup: owner entering")
	_expect_reject(sim, "player", sig, {"point": Vector2(240, 200)}, "unit_busy")
	# 施放中 -> unit_busy（手动塞第二张同主专属牌）
	_settle(sim)
	_check(sim.play_card("player", sig, {"point": sim.get_active_unit("opponent").position}), "signature played")
	_check(me.state == "channeling", "owner channeling")
	var extra: Dictionary = sim.rules.add_card(sim, "player", "signature", "", me.id, me.signature_move_id)
	_expect_reject(sim, "player", String(extra["card_id"]), {"point": Vector2(240, 200)}, "unit_busy")


func _test_reject_signature_cooldown() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var me = sim.get_active_unit("player")
	var sig := _ready_signature(sim, me)
	me.signature_cooldown = 1.0
	_expect_reject(sim, "player", sig, {"point": Vector2(240, 200)}, "signature_cooldown")


func _test_reject_unknown_card() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"] as Dictionary)["terrain_lava"] = {"display_name": "LAVA", "kind": "terrain", "arg": "lava", "cost": 1, "weight": 0.0, "target": "field"})
	_settle(sim)
	_set_balls(sim, "player", 5)
	var bogus: Dictionary = sim.rules.add_card(sim, "player", "meteor", "start")
	_expect_reject(sim, "player", String(bogus["card_id"]), {}, "unknown_card")
	var lava := _give(sim, "player", "terrain_lava")
	_expect_reject(sim, "player", lava, {}, "unknown_card")


func _test_play_swap_terrain() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var old_id: String = sim.active["player"]
	var old_unit = sim.units[old_id]
	old_unit.hp = old_unit.max_hp - 7
	var bench = sim.get_bench_units("player")[0]
	var sw := _give(sim, "player", "swap")
	_drain(sim)
	_check(sim.play_card("player", sw, {"unit_id": bench.id}), "swap plays")
	var evs := _drain(sim)
	var played := _find(evs, "card_played", {"card_id": sw})
	_check(played.size() == 1 and String(played[0]["kind"]) == "swap" and String((played[0]["target"] as Dictionary).get("unit_id", "")) == bench.id, "card_played swap with resolved target")
	_check(int(played[0]["cost"]) == int(_base["cards"]["swap"]["cost"]), "card_played cost")
	_check(_find(evs, "pokeballs_changed", {"side": "player", "reason": "card", "delta": -int(_base["cards"]["swap"]["cost"])}).size() == 1, "pokeballs_changed card")
	_check(sim.active["player"] == bench.id and bench.state == "entering", "bench unit entering")
	_check(old_unit.state == "benched" and old_unit.hp == old_unit.max_hp - 7, "benched unit keeps HP")
	var sw_ev := _find(evs, "unit_swapped")
	_check(sw_ev.size() == 1 and String(sw_ev[0]["out_id"]) == old_id and not bool(sw_ev[0]["forced"]), "unit_swapped")
	var enter_delay: float = float(_base["cards"]["swap"]["enter_delay"])
	var during: Array = []
	_step_seconds(sim, enter_delay * 0.8, during)
	_check(_find(during, "damage", {"target_id": bench.id}).is_empty() and _find(during, "attack_started", {"unit_id": bench.id}).is_empty(), "entering unit inert")
	_step_seconds(sim, enter_delay * 0.4)
	_check(bench.state != "entering", "entering ends after enter_delay")
	var te := _give(sim, "player", "terrain_grass")
	_drain(sim)
	_check(sim.play_card("player", te, {"point": Vector2(200, 300)}), "terrain plays")
	evs = _drain(sim)
	_check(sim.terrain == "grass" and _find(evs, "terrain_changed", {"terrain": "grass", "by_side": "player"}).size() == 1, "terrain changed")
	var tp := _find(evs, "card_played", {"card_id": te})
	_check(tp.size() == 1 and String(tp[0]["arg"]) == "grass" and Vector2((tp[0]["target"] as Dictionary).get("point", Vector2.ZERO)) == Vector2(200, 300), "terrain card_played arg and point")


# ---------------------------------------------------------------- 资源

func _test_pokeballs_natural() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["on_damage_taken_per_hp_ratio"] = 0.0)
	var interval: float = float(_base["resources"]["pokeballs"]["natural_interval"])
	var start: int = int(_base["resources"]["pokeballs"]["start"])
	var evs: Array = []
	_step_seconds(sim, interval - 0.1, evs)
	_check(_balls(sim, "player") == start, "no pokeball before interval")
	_check(absf(float(sim.get_side_state("player")["pokeball_progress"]) - (interval - 0.1) / interval) < 0.01, "progress grows 1/interval per second")
	_step_seconds(sim, 0.2, evs)
	_check(_balls(sim, "player") == start + 1, "one pokeball after interval")
	var got := _find(evs, "pokeballs_changed", {"side": "player", "reason": "natural"})
	_check(got.size() == 1 and int(got[0]["delta"]) == 1 and absf(float(got[0]["time"]) - interval) < 1.5 / float(sim.tick_rate), "natural pokeball event at interval")
	# 上限：进度停在 0
	var max_balls: int = int(_base["resources"]["pokeballs"]["max"])
	_set_balls(sim, "player", max_balls)
	evs.clear()
	_step_seconds(sim, interval * 1.5, evs)
	_check(_balls(sim, "player") == max_balls and is_zero_approx(float(sim.get_side_state("player")["pokeball_progress"])), "capped at max, progress 0")
	_check(_find(evs, "pokeballs_changed", {"side": "player"}).is_empty(), "no events while capped")


func _test_pokeballs_damage() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		_quiet(d)
		(d["resources"]["pokeballs"] as Dictionary)["on_damage_taken_per_hp_ratio"] = float(_base["resources"]["pokeballs"]["on_damage_taken_per_hp_ratio"]))
	_settle(sim)
	_drain(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	var pb: Dictionary = _base["resources"]["pokeballs"]
	var before: float = float(sim.get_side_state("player")["pokeball_progress"])
	sim.apply_hit(o, p, o.move_ids[0])
	var dmg := _find(_drain(sim), "damage")
	var amount: int = int(dmg[0]["amount"])
	var expect: float = minf(float(pb["per_hit_cap"]), float(amount) / float(p.max_hp) * float(pb["on_damage_taken_per_hp_ratio"]))
	var after: float = float(sim.get_side_state("player")["pokeball_progress"])
	_check(absf(after - before - expect) < 0.0001, "small hit progress +%.4f (got %.4f)" % [expect, after - before])
	_check(is_equal_approx(float(sim.get_side_state("opponent")["pokeball_progress"]), 0.0), "attacker gets no pokeball progress")
	# 满 1.0 换成球
	sim.rules.sides["player"]["pokeball_progress"] = 0.99
	var balls: int = _balls(sim, "player")
	sim.apply_hit(o, p, o.move_ids[0])
	var evs := _drain(sim)
	_check(_balls(sim, "player") == balls + 1, "progress over 1.0 grants a pokeball")
	_check(_find(evs, "pokeballs_changed", {"side": "player", "reason": "damage_taken", "delta": 1}).size() == 1, "pokeballs_changed damage_taken")
	# 单次上限：一击超过最大 HP 也只推进 per_hit_cap
	sim.rules.sides["player"]["pokeball_progress"] = 0.0
	o.attack = 500
	p.hp = p.max_hp
	sim.apply_hit(o, p, o.move_ids[0])
	_drain(sim)
	after = float(sim.get_side_state("player")["pokeball_progress"])
	_check(absf(after - float(pb["per_hit_cap"])) < 0.0001, "big hit capped at per_hit_cap (+%.4f)" % after)


func _test_draw_progress() -> void:
	var dr: Dictionary = _base["resources"]["draw"]
	var interval: float = float(dr["natural_interval"])
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		(d["resources"]["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0)
	var evs: Array = []
	_step_seconds(sim, interval - 0.1, evs)
	_check(_find(evs, "card_drawn", {"side": "player", "reason": "natural"}).is_empty(), "no natural draw before interval")
	_step_seconds(sim, 0.2, evs)
	var nat := _find(evs, "card_drawn", {"side": "player", "reason": "natural"})
	_check(nat.size() == 1 and absf(float(nat[0]["time"]) - interval) < 1.5 / float(sim.tick_rate), "natural draw at interval")
	# 命中推进：以目标 max_hp 计，单次上限
	var sim2 = _new_sim(2, func(d: Dictionary) -> void:
		_quiet(d)
		(d["resources"]["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = float(dr["on_damage_dealt_per_hp_ratio"]))
	_settle(sim2)
	_drain(sim2)
	var p = sim2.get_active_unit("player")
	var o = sim2.get_active_unit("opponent")
	sim2.apply_hit(p, o, p.move_ids[0])
	var amount: int = int(_find(_drain(sim2), "damage")[0]["amount"])
	var expect: float = minf(float(dr["per_hit_cap"]), float(amount) / float(o.max_hp) * float(dr["on_damage_dealt_per_hp_ratio"]))
	_check(absf(float(sim2.get_side_state("player")["draw_progress"]) - expect) < 0.0001, "hit draw progress +%.4f" % expect)
	_check(is_zero_approx(float(sim2.get_side_state("opponent")["draw_progress"])), "victim gets no draw progress")
	sim2.rules.sides["player"]["draw_progress"] = 0.95
	var hand_before: int = sim2.get_hand("player").size()
	sim2.apply_hit(p, o, p.move_ids[0])
	var evs2 := _drain(sim2)
	_check(sim2.get_hand("player").size() == hand_before + 1 and _find(evs2, "card_drawn", {"side": "player", "reason": "hit"}).size() == 1, "hit crossing 1.0 draws (reason hit)")
	# 单次上限
	p.attack = 500
	o.hp = o.max_hp
	sim2.rules.sides["player"]["draw_progress"] = 0.0
	sim2.apply_hit(p, o, p.move_ids[0])
	_drain(sim2)
	_check(absf(float(sim2.get_side_state("player")["draw_progress"]) - float(dr["per_hit_cap"])) < 0.0001, "draw progress capped per hit")


func _test_hand_full() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		_quiet(d)
		(d["resources"]["draw"] as Dictionary)["natural_interval"] = 1.0)
	_settle(sim)
	var hand_max: int = int(_base["resources"]["draw"]["hand_max"])
	while sim.get_hand("player").size() < hand_max:
		_give(sim, "player", "shield")
	sim.rules.sides["player"]["draw_progress"] = 0.5
	_drain(sim)
	var evs: Array = []
	_step_seconds(sim, 2.0, evs)
	_check(_find(evs, "card_drawn", {"side": "player"}).is_empty(), "no draw with full hand")
	_check(is_equal_approx(float(sim.get_side_state("player")["draw_progress"]), 1.0), "draw progress stops at 1.0")
	_check(sim.get_hand("player").size() == hand_max, "hand stays at max")
	# signature 不计入 hand_max
	var sig := _ready_signature(sim, sim.get_active_unit("player"))
	_check(sig != "" and sim.get_hand("player").size() == hand_max + 1, "signature card beyond hand_max")
	_check(int(sim.get_side_state("player")["hand_count"]) == hand_max + 1, "hand_count includes signature card")
	# 空出位置后立即抽
	_set_balls(sim, "player", 5)
	var cid := String(sim.get_hand("player")[0]["card_id"])
	_check(sim.play_card("player", cid, {}), "play a card from full hand")
	var after := _drain(sim)
	_check(_find(after, "card_drawn", {"side": "player"}).size() == 1, "immediate draw after freeing a slot")
	_check(sim.rules.normal_hand_count("player") == hand_max and float(sim.get_side_state("player")["draw_progress"]) < 0.01, "hand refilled, progress reset")


func _test_weighted_draw() -> void:
	var sim = _new_sim(4, _quiet)
	var counts := {}
	var n := 6000
	for i in n:
		var id: String = sim.rules._pick_draw(sim, "player")
		counts[id] = int(counts.get(id, 0)) + 1
	var total := 0.0
	for id in _base["cards"]:
		total += float((_base["cards"][id] as Dictionary).get("weight", 0.0))
	_check(not counts.has("signature"), "signature never drawn")
	for id in _base["cards"]:
		var w := float((_base["cards"][id] as Dictionary).get("weight", 0.0))
		if w <= 0.0:
			continue
		var freq: float = float(counts.get(id, 0)) / float(n)
		_check(absf(freq - w / total) < 0.03, "%s frequency %.3f ~ %.3f" % [id, freq, w / total])
	# 没有存活后备时 swap 权重为 0
	var solo = _new_sim(4, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"] = {"player": ["pikachu"], "opponent": ["charmander"]})
	var swaps := 0
	for i in 2000:
		if solo.rules._pick_draw(solo, "player") == "swap":
			swaps += 1
	_check(swaps == 0, "no swap drawn without bench")
	for c in solo.get_hand("player"):
		_check(String(c["kind"]) != "swap", "start hand has no swap without bench")
	# 同种子抽牌序列一致
	var a = _new_sim(77)
	var b = _new_sim(77)
	_check(var_to_str(a.get_hand("player")) == var_to_str(b.get_hand("player")) and var_to_str(a.get_hand("opponent")) == var_to_str(b.get_hand("opponent")), "same seed -> same start hands")


# ---------------------------------------------------------------- 专属绝招

func _test_signature_charge() -> void:
	var secs: float = float(_base["cards"]["signature"]["charge_seconds"])
	var enter_delay: float = float(_base["cards"]["swap"]["enter_delay"])
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0)
	_immortal(sim)
	var me = sim.get_active_unit("player")
	var evs: Array = []
	_step_seconds(sim, enter_delay * 0.8, evs)
	_check(me.state == "entering" and is_zero_approx(me.signature_charge), "no charge while entering")
	_settle(sim, evs)
	_step_seconds(sim, secs * 0.5, evs)
	_check(absf(me.signature_charge - 0.5) < 0.03, "charge ~0.5 after half charge_seconds (%.3f)" % me.signature_charge)
	_step_seconds(sim, secs * 0.5 + 0.2, evs)
	var ready := _find(evs, "signature_ready", {"side": "player", "unit_id": me.id})
	if _check(ready.size() == 1, "signature_ready emitted once"):
		var card: Dictionary = ready[0]["card"]
		_check(String(card["kind"]) == "signature" and String(card["def_id"]) == "signature" and String(card["unit_id"]) == me.id and String(card["move_id"]) == me.signature_move_id, "signature card fields")
		_check(absf(float(ready[0]["time"]) - enter_delay - secs) < 0.2, "ready at enter_delay + charge_seconds (%.2f)" % float(ready[0]["time"]))
		_check(_find(evs, "card_drawn", {"card": card}).is_empty(), "signature not reported as card_drawn")
	_check(is_equal_approx(me.signature_charge, 1.0), "charge stays at 1.0")
	_step_seconds(sim, secs, evs)
	var mine := 0
	for c in sim.get_hand("player"):
		if String(c["kind"]) == "signature" and String(c["unit_id"]) == me.id:
			mine += 1
	_check(mine == 1 and _find(evs, "signature_ready", {"unit_id": me.id}).size() == 1, "at most one signature card per unit")
	# 打出后归零重新蓄力
	_set_balls(sim, "player", 5)
	var sig := String(sim.rules.find_signature_card("player", me.id)["card_id"])
	var enemy = sim.get_active_unit("opponent")
	_drain(sim)
	_check(sim.play_card("player", sig, {"point": enemy.position}), "signature plays")
	var evs2 := _drain(sim)
	_check(is_zero_approx(me.signature_charge), "charge reset on play")
	_check(_find(evs2, "card_played", {"card_id": sig, "kind": "signature", "unit_id": me.id}).size() == 1, "card_played signature")
	_check(_find(evs2, "pokeballs_changed", {"side": "player", "delta": -int(_base["cards"]["signature"]["cost"])}).size() == 1, "signature cost paid")
	_check(_find(evs2, "signature_telegraph", {"unit_id": me.id}).size() == 1 and sim.telegraphs.size() == 1, "telegraph created")
	_check(me.state == "channeling", "owner channeling")
	_check(sim.rules.find_signature_card("player", me.id).is_empty(), "card consumed")


func _test_signature_pause() -> void:
	var secs: float = float(_base["cards"]["signature"]["charge_seconds"])
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5)
	_immortal(sim)
	_settle(sim)
	var me = sim.get_active_unit("player")
	_step_seconds(sim, secs * 0.4)
	var saved: float = me.signature_charge
	sim.swap_in("player", sim.get_swap_target("player"), false)
	_drain(sim)
	_step_seconds(sim, secs * 0.3)
	_check(me.state == "benched" and is_equal_approx(me.signature_charge, saved), "benched charge paused at %.3f" % saved)
	var other = sim.get_active_unit("player")
	_check(other.signature_charge > 0.0, "the active unit charges instead")
	sim.swap_in("player", me.id, false)
	_settle(sim)
	_check(is_equal_approx(me.signature_charge, saved), "no charge during re-entry")
	_step_seconds(sim, 1.0)
	_check(me.signature_charge > saved + 0.5 / secs, "charge resumes from saved value")
	# 满后在后备也保留卡；倒地则移除
	me.signature_charge = 1.0
	sim.step()
	_drain(sim)
	_check(not sim.rules.find_signature_card("player", me.id).is_empty(), "card generated")
	sim.swap_in("player", sim.get_swap_target("player"), false)
	_step_seconds(sim, 2.0)
	_check(not sim.rules.find_signature_card("player", me.id).is_empty() and is_equal_approx(me.signature_charge, 1.0), "card and full charge kept on bench")
	_settle(sim)
	sim.swap_in("player", me.id, false)
	_settle(sim)
	me.hp = 0
	sim._on_fainted(me)
	_drain(sim)
	_check(sim.rules.find_signature_card("player", me.id).is_empty(), "fainted unit's signature card removed")


func _test_signature_accel() -> void:
	var sig_cfg: Dictionary = _base["cards"]["signature"]
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = float(sig_cfg["on_damage_dealt_per_hp_ratio"])
		(d["cards"]["signature"] as Dictionary)["cooldown_after_play"] = 2.0
		(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 30.0)
	_settle(sim)
	_drain(sim)
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	me.signature_charge = 0.0
	var bench = sim.get_bench_units("player")[0]
	sim.apply_hit(me, enemy, me.move_ids[0])
	var amount: int = int(_find(_drain(sim), "damage")[0]["amount"])
	var expect: float = minf(float(sig_cfg["per_hit_cap"]), float(amount) / float(enemy.max_hp) * float(sig_cfg["on_damage_dealt_per_hp_ratio"]))
	_check(absf(me.signature_charge - expect) < 0.0001, "hit accelerates charge +%.4f (got %.4f)" % [expect, me.signature_charge])
	# 后备单位的命中不给自己蓄力
	var bench_before: float = bench.signature_charge
	sim.apply_hit(bench, enemy, bench.move_ids[0])
	_drain(sim)
	_check(is_equal_approx(bench.signature_charge, bench_before), "benched attacker does not charge")
	# 单次上限：一击打穿也只加 per_hit_cap
	var base_attack: int = me.attack
	me.attack = 500
	enemy.hp = enemy.max_hp
	var before: float = me.signature_charge
	sim.apply_hit(me, enemy, me.move_ids[0])
	_drain(sim)
	_check(absf(me.signature_charge - before - float(sig_cfg["per_hit_cap"])) < 0.0001, "per-hit cap on charge")
	# 恢复攻击并让存活单位耐打：下面的冷却检查需要对战持续，不能依赖 RNG 决定的走位 / 伤害
	me.attack = base_attack
	for uid in sim.units:
		var u = sim.units[uid]
		if u.is_alive():
			u.max_hp = 100000
			u.hp = 100000
	# cooldown_after_play：先等待再蓄力
	_set_balls(sim, "player", 5)
	var sig := _ready_signature(sim, me)
	_check(sim.play_card("player", sig, {"point": Vector2(240, 200)}), "signature plays")
	_check(is_equal_approx(me.signature_cooldown, 2.0), "cooldown_after_play set")
	_step_seconds(sim, 1.9)
	_check(is_zero_approx(me.signature_charge), "no charge during cooldown")
	_step_seconds(sim, 0.5)
	_check(not sim.is_over, "battle still running during cooldown check")
	_check(me.signature_charge > 0.0 and is_zero_approx(me.signature_cooldown), "charge resumes after cooldown")
	# 绝招自身伤害不给自己蓄力
	var sim2 = _new_sim(5, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 5.0
		(d["cards"]["signature"] as Dictionary)["per_hit_cap"] = 0.5)
	_settle(sim2)
	_set_balls(sim2, "player", 5)
	var me2 = sim2.get_active_unit("player")
	var en2 = sim2.get_active_unit("opponent")
	var sig2 := _ready_signature(sim2, me2)
	en2.speed = 0.0
	me2.position = Vector2(240, 420)
	en2.position = Vector2(240, 300)
	_check(sim2.play_card("player", sig2, {"point": en2.position}), "signature plays (self-charge check)")
	var landed := false
	for i in 90:
		var prev: float = me2.signature_charge
		sim2.step()
		var batch := _drain(sim2)
		if not _find(batch, "damage", {"move_id": me2.signature_move_id}).is_empty():
			landed = true
			_check(is_equal_approx(me2.signature_charge, prev), "signature damage does not charge its caster")
			break
	_check(landed, "signature landed")


func _test_signature_circle() -> void:
	# pikachu 的 thunderbolt（circle）：区域内中、区域外不中
	for inside in [true, false]:
		var sim = _new_sim(6, _quiet)
		_settle(sim)
		_set_balls(sim, "player", 5)
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		var mv: Dictionary = _base["moves"][me.signature_move_id]
		_check(String(mv["shape"]) == "circle", "setup: circle signature")
		var sig := _ready_signature(sim, me)
		me.position = Vector2(240, 420)
		enemy.position = Vector2(240, 300)
		enemy.speed = 0.0     # 不让 AI 走出区域
		var aim: Vector2 = enemy.position if inside else Vector2(240, 300) + Vector2(float(mv["radius"]) + enemy.radius + 60.0, 0)
		var caster_pos: Vector2 = me.position
		_check(sim.play_card("player", sig, {"point": aim}), "signature plays")
		var evs := _drain(sim)
		var tel := _find(evs, "signature_telegraph")
		if _check(tel.size() == 1, "telegraph event"):
			_check(String(tel[0]["shape"]) == "circle" and Vector2(tel[0]["center"]).distance_to(aim) < 0.01 and is_equal_approx(float(tel[0]["radius"]), float(mv["radius"])), "circle centered on point")
			_check(is_equal_approx(float(tel[0]["windup"]), float(mv["windup"])), "windup from config")
		var resolved: Array = []
		for i in int(float(mv["windup"]) * float(sim.tick_rate)) + 5:
			sim.step()
			var batch := _drain(sim)
			evs.append_array(batch)
			if me.state == "channeling":
				_check(me.position.distance_to(caster_pos) < 0.001, "caster still while channeling")
			resolved = _find(batch, "signature_resolved")
			if not resolved.is_empty():
				break
		if not _check(resolved.size() == 1, "resolved (inside=%s)" % inside):
			continue
		var hits: Array = resolved[0]["hit_ids"]
		var dmg := _find(evs, "damage", {"move_id": me.signature_move_id})
		if inside:
			_check(hits.size() == 1 and String(hits[0]) == enemy.id, "unit inside is hit")
			_check(dmg.size() == 1 and String(dmg[0]["target_id"]) == enemy.id, "signature damage applied")
		else:
			_check(hits.is_empty() and dmg.is_empty(), "unit outside is not hit")
		_check(me.state != "channeling" and sim.telegraphs.is_empty(), "channeling ends")
	# 目标点超出射程：中心截到 range
	var sim2 = _new_sim(6, _quiet)
	_settle(sim2)
	_set_balls(sim2, "player", 5)
	var u = sim2.get_active_unit("player")
	u.position = Vector2(240, 560)
	var sig2 := _ready_signature(sim2, u)
	var origin: Vector2 = u.position
	_check(sim2.play_card("player", sig2, {"point": Vector2(240, 0)}), "far point accepted")
	var rng_px: float = float(_base["moves"][u.signature_move_id]["range"])
	_check(absf(Vector2(sim2.telegraphs[0]["center"]).distance_to(origin) - rng_px) < 0.5, "center clamped to range")


func _test_signature_line() -> void:
	# charmander 的 flamethrower（line）由对手打出，玩家原地不动被命中；侧面的不中
	for inside in [true, false]:
		var sim = _new_sim(7, _quiet)
		_settle(sim)
		_set_balls(sim, "opponent", 5)
		var caster = sim.get_active_unit("opponent")
		var victim = sim.get_active_unit("player")
		var mv: Dictionary = _base["moves"][caster.signature_move_id]
		_check(String(mv["shape"]) == "line", "setup: line signature")
		var sig := _ready_signature(sim, caster)
		caster.position = Vector2(240, 150)
		victim.position = Vector2(240, 320) if inside else Vector2(240 + float(mv["width"]) * 0.5 + victim.radius + 30.0, 320)
		victim.speed = 0.0
		_check(sim.play_card("opponent", sig, {"point": Vector2(240, 400)}), "line signature plays")
		var tel: Dictionary = sim.telegraphs[0]
		_check(String(tel["shape"]) == "line" and is_equal_approx(float(tel["length"]), float(mv["range"])) and is_equal_approx(float(tel["width"]), float(mv["width"])), "line length = range, width from config")
		_check(Vector2(tel["origin"]).distance_to(Vector2(240, 150)) < 0.01 and Vector2(tel["direction"]).distance_to(Vector2.DOWN) < 0.001, "line from caster toward point")
		var evs: Array = []
		_step_seconds(sim, float(mv["windup"]) + 0.1, evs)
		var res := _find(evs, "signature_resolved")
		if _check(res.size() == 1, "line resolved"):
			_check(((res[0]["hit_ids"] as Array).size() == 1) == inside, "line hit inside=%s" % inside)


func _test_signature_cancel() -> void:
	for reason in ["swapped", "fainted"]:
		var sim = _new_sim(8, _quiet)
		_settle(sim)
		_set_balls(sim, "player", 5)
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		var sig := _ready_signature(sim, me)
		enemy.speed = 0.0
		me.position = Vector2(240, 400)
		enemy.position = Vector2(240, 300)
		_check(sim.play_card("player", sig, {"point": enemy.position}), "signature plays")
		var tid := String(sim.telegraphs[0]["id"])
		_drain(sim)
		sim.step()
		_drain(sim)
		if reason == "swapped":
			var sw := _give(sim, "player", "swap")
			_check(sim.play_card("player", sw, {}), "swap during channeling")
		else:
			me.hp = 1
			sim.apply_hit(enemy, me, enemy.move_ids[0])
		var evs := _drain(sim)
		var c := _find(evs, "signature_cancelled", {"telegraph_id": tid})
		_check(c.size() == 1 and String(c[0]["reason"]) == reason and String(c[0]["unit_id"]) == me.id, "signature_cancelled %s" % reason)
		_check(sim.telegraphs.is_empty(), "telegraph removed (%s)" % reason)
		_step_seconds(sim, 2.0, evs)
		_check(_find(evs, "signature_resolved").is_empty() and _find(evs, "damage", {"move_id": me.signature_move_id}).is_empty(), "no resolve after cancel (%s)" % reason)
		_check(sim.rules.find_card("player", sig).is_empty(), "card stays consumed (%s)" % reason)


# ---------------------------------------------------------------- 护盾

func _test_shield() -> void:
	var sh: Dictionary = _base["cards"]["shield"]
	var mutate := func(d: Dictionary) -> void:
		_quiet(d)
		(d["damage"] as Dictionary)["variance"] = 0.0
		(d["moves"]["tackle"] as Dictionary)["power"] = 200
	var a = _new_sim(9, mutate)
	var b = _new_sim(9, mutate)
	_settle(a)
	_settle(b)
	_set_balls(b, "player", 5)
	var tb = b.get_active_unit("player")
	var c1 := _give(b, "player", "shield")
	_drain(b)
	_check(b.play_card("player", c1, {"unit_id": tb.id}), "shield plays")
	var evs := _drain(b)
	var ap := _find(evs, "shield_applied", {"unit_id": tb.id})
	_check(ap.size() == 1 and is_equal_approx(float(ap[0]["reduction"]), float(sh["damage_reduction"])) and is_equal_approx(float(ap[0]["duration"]), float(sh["duration"])), "shield_applied fields")
	# 刷新而非叠加
	_step_seconds(b, 0.5)
	_step_seconds(a, 0.5)
	var c2 := _give(b, "player", "shield")
	_check(b.play_card("player", c2, {}), "second shield plays")
	_check(is_equal_approx(tb.shield_time_left, float(sh["duration"])), "second shield refreshes duration (no stacking)")
	_check(is_equal_approx(tb.shield_reduction, float(sh["damage_reduction"])), "reduction not stacked")
	for s in [a, b]:
		var t = s.get_active_unit("player")
		t.max_hp = 1000000
		t.hp = 1000000
		var atk = s.get_active_unit("opponent")
		s.apply_hit(atk, t, "tackle")
	var da := _find(_drain(a), "damage")
	var db := _find(_drain(b), "damage")
	if _check(da.size() == 1 and db.size() == 1, "damage events"):
		var ratio: float = float(db[0]["amount"]) / float(da[0]["amount"])
		_check(absf(ratio - (1.0 - float(sh["damage_reduction"]))) < 0.02, "shield reduces damage by %.0f%% (ratio %.3f)" % [float(sh["damage_reduction"]) * 100.0, ratio])
	# 到期
	evs.clear()
	_step_seconds(b, float(sh["duration"]) + 0.1, evs)
	_check(_find(evs, "shield_expired", {"unit_id": tb.id}).size() == 1 and not tb.has_shield(), "shield expires after duration")


# ---------------------------------------------------------------- 战术 AI

func _test_tactics() -> void:
	var interval: float = float(_base["tactics"]["decision_interval"])
	# 低血换人
	var sim = _new_sim(2, _quiet, true)
	_settle(sim)
	_set_balls(sim, "opponent", 5)
	sim.rules.sides["opponent"]["hand"] = []
	var sw := _give(sim, "opponent", "swap")
	var o = sim.get_active_unit("opponent")
	o.hp = int(float(o.max_hp) * float(_base["tactics"]["swap_hp_threshold"]) * 0.5)
	var evs: Array = []
	_step_seconds(sim, interval + 0.1, evs)
	_check(_find(evs, "card_played", {"side": "opponent", "card_id": sw}).size() == 1, "opponent swaps at low HP")
	_check(sim.active["opponent"] != o.id, "opponent active changed")
	# 有利地形：bulbasaur 在场时打 grass
	_settle(sim, evs)
	_check(sim.get_active_unit("opponent").type == "grass", "setup: grass unit active")
	var te := _give(sim, "opponent", "terrain_grass")
	_give(sim, "opponent", "terrain_water")
	evs.clear()
	_step_seconds(sim, interval + 0.1, evs)
	_check(_find(evs, "card_played", {"side": "opponent", "card_id": te}).size() == 1 and sim.terrain == "grass", "opponent picks grass for grass unit")
	# 敌方绝招预警覆盖 -> 护盾
	var sim2 = _new_sim(3, _quiet, true)
	_settle(sim2)
	_set_balls(sim2, "player", 5)
	_set_balls(sim2, "opponent", 5)
	sim2.rules.sides["opponent"]["hand"] = []
	var shc := _give(sim2, "opponent", "shield")
	var p = sim2.get_active_unit("player")
	var o2 = sim2.get_active_unit("opponent")
	p.position = Vector2(240, 400)
	o2.position = Vector2(240, 300)
	var psig := _ready_signature(sim2, p)
	_check(sim2.play_card("player", psig, {"point": o2.position}), "player signature")
	evs.clear()
	_step_seconds(sim2, interval + 0.1, evs)
	_check(_find(evs, "card_played", {"side": "opponent", "card_id": shc}).size() == 1, "opponent shields against telegraph")
	# 绝招就绪且玩家在射程 -> 打出
	var sim3 = _new_sim(4, _quiet, true)
	_settle(sim3)
	_set_balls(sim3, "opponent", 5)
	sim3.rules.sides["opponent"]["hand"] = []
	var o3 = sim3.get_active_unit("opponent")
	var p3 = sim3.get_active_unit("player")
	o3.position = Vector2(240, 200)
	p3.position = Vector2(240, 330)
	var osig := _ready_signature(sim3, o3)
	evs.clear()
	_step_seconds(sim3, interval + 0.1, evs)
	var played := _find(evs, "card_played", {"side": "opponent", "card_id": osig})
	_check(played.size() == 1 and _find(evs, "signature_telegraph", {"side": "opponent"}).size() == 1, "opponent fires signature in range")
	# 开关：player 打开后也会出牌；关闭两侧后不出牌
	var sim4 = _new_sim(5, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5)
	sim4.set_tactics_enabled("player", true)
	sim4.set_tactics_enabled("opponent", true)
	evs.clear()
	_step_seconds(sim4, 60.0, evs)
	_check(not _find(evs, "card_played", {"side": "player"}).is_empty(), "player tactics plays cards when enabled")
	_check(not _find(evs, "card_played", {"side": "opponent"}).is_empty(), "opponent tactics plays cards")
	_check(_find(evs, "card_rejected").is_empty(), "tactics never triggers card_rejected")
	var sim5 = _new_sim(5, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5)
	sim5.set_tactics_enabled("player", false)
	sim5.set_tactics_enabled("opponent", false)
	evs.clear()
	_step_seconds(sim5, 30.0, evs)
	_check(_find(evs, "card_played").is_empty(), "no cards when both tactics disabled")


# ---------------------------------------------------------------- 快照

# 快照只含 JSON 基础类型与 Vector2。
func _json_safe(v: Variant, path: String) -> bool:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2:
			return true
		TYPE_ARRAY:
			var arr: Array = v
			if arr.is_typed():
				_check(false, "typed array at %s" % path)
				return false
			for i in arr.size():
				if not _json_safe(arr[i], "%s[%d]" % [path, i]):
					return false
			return true
		TYPE_DICTIONARY:
			var d: Dictionary = v
			for k in d:
				if typeof(k) != TYPE_STRING:
					_check(false, "non-string key at %s" % path)
					return false
				if not _json_safe(d[k], "%s.%s" % [path, k]):
					return false
			return true
	_check(false, "non-JSON type %d at %s" % [typeof(v), path])
	return false


func _approx(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_VECTOR2 or typeof(b) == TYPE_VECTOR2:
		return Vector2(a).distance_to(Vector2(b)) < 0.01
	if typeof(a) == TYPE_FLOAT or typeof(b) == TYPE_FLOAT:
		return absf(float(a) - float(b)) < 0.0001
	return a == b


func _compare_mirror(orig, mirror, viewer: String, label: String) -> void:
	_check(mirror.tick == orig.tick and _approx(mirror.elapsed, orig.elapsed), "%s tick/elapsed" % label)
	_check(mirror.terrain == orig.terrain and _approx(mirror.terrain_time_left, orig.terrain_time_left), "%s terrain" % label)
	_check(mirror.is_over == orig.is_over and mirror.winner == orig.winner and mirror.end_reason == orig.end_reason, "%s result" % label)
	_check(var_to_str(mirror.teams) == var_to_str(orig.teams) and var_to_str(mirror.active) == var_to_str(orig.active), "%s teams/active" % label)
	_check(mirror.units.size() == orig.units.size(), "%s unit count" % label)
	for uid in orig.units:
		var a = orig.units[uid]
		var b = mirror.units.get(uid)
		if not _check(b != null, "%s unit %s present" % [label, uid]):
			continue
		for f in SNAPSHOT_UNIT_FIELDS:
			if not _approx(a.get(f), b.get(f)):
				_check(false, "%s unit %s.%s %s != %s" % [label, uid, f, str(b.get(f)), str(a.get(f))])
		_check(b.is_targetable() == a.is_targetable() and b.is_on_field() == a.is_on_field() and b.has_shield() == a.has_shield(), "%s unit %s derived state" % [label, uid])
	_check(mirror.projectiles.size() == orig.projectiles.size(), "%s projectile count" % label)
	for i in mini(mirror.projectiles.size(), orig.projectiles.size()):
		for f in ["id", "move_id", "owner_id", "side", "position", "velocity", "travel_left"]:
			if not _approx(orig.projectiles[i][f], mirror.projectiles[i][f]):
				_check(false, "%s projectile %d.%s" % [label, i, f])
	_check(mirror.telegraphs.size() == orig.telegraphs.size(), "%s telegraph count" % label)
	for i in mini(mirror.telegraphs.size(), orig.telegraphs.size()):
		for f in orig.telegraphs[i]:
			if not _approx(orig.telegraphs[i][f], mirror.telegraphs[i].get(f)):
				_check(false, "%s telegraph %d.%s" % [label, i, f])
	for side in ["player", "opponent"]:
		var sa: Dictionary = orig.get_side_state(side)
		var sb: Dictionary = mirror.get_side_state(side)
		for k in sa:
			if not _approx(sa[k], sb.get(k)):
				_check(false, "%s side %s.%s %s != %s" % [label, side, k, str(sb.get(k)), str(sa[k])])
	if viewer != "":
		_check(var_to_str(mirror.get_hand(viewer)) == var_to_str(orig.get_hand(viewer)), "%s viewer hand" % label)
		_check(mirror.get_hand(orig.other_side(viewer)).is_empty(), "%s rival hand hidden" % label)
		# 出牌预判一致
		var targets: Array = [{}, {"point": Vector2(240, 288)}, {"point": Vector2(-1, 5)}]
		for uid in orig.units:
			targets.append({"unit_id": uid})
		for side in ["player", "opponent"]:
			var e = orig.get_active_unit(side)
			if e != null:
				targets.append({"point": e.position})
		var ids: Array = ["player_c999", "opponent_c1"]
		for c in orig.get_hand(viewer):
			ids.append(String(c["card_id"]))
		for cid in ids:
			for t in targets:
				var ra: Dictionary = orig.can_play_card(viewer, cid, t)
				var rb: Dictionary = mirror.can_play_card(viewer, cid, t)
				if var_to_str(ra) != var_to_str(rb):
					_check(false, "%s can_play_card(%s, %s) %s vs %s" % [label, cid, var_to_str(t), var_to_str(rb), var_to_str(ra)])
		_check(true, "%s can_play_card parity" % label)


func _snapshot_check(sim, label: String) -> void:
	for viewer in ["player", "opponent", ""]:
		var snap: Dictionary = sim.snapshot(viewer)
		var lab := "%s/%s" % [label, viewer if viewer != "" else "spectator"]
		_check(_json_safe(snap, "snap"), "%s json-safe" % lab)
		for k in SNAPSHOT_KEYS:
			_check(snap.has(k), "%s snapshot key %s" % [lab, k])
		for uid in snap["units"]:
			for f in SNAPSHOT_UNIT_FIELDS:
				if not (snap["units"][uid] as Dictionary).has(f):
					_check(false, "%s unit field %s" % [lab, f])
		var text: String = Serde.to_json(snap)
		if viewer != "":
			var rival: String = sim.other_side(viewer)
			_check(not text.contains("\"%s_c" % rival), "%s rival hand not in snapshot" % lab)
			_check((snap["hand"] as Array).size() == sim.get_hand(viewer).size(), "%s hand size" % lab)
		else:
			_check((snap["hand"] as Array).is_empty(), "%s spectator hand empty" % lab)
		var back: Variant = Serde.from_json(text)
		if not _check(back is Dictionary, "%s serde roundtrip" % lab):
			continue
		var mirror = BattleSim.new(_cfg(), 4242)
		mirror.load_snapshot(back as Dictionary)
		_check(mirror.drain_events().is_empty(), "%s mirror has no stale events" % lab)
		_compare_mirror(sim, mirror, viewer, lab)


func _test_snapshot() -> void:
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5, true)
	sim.set_tactics_enabled("player", true)
	_step_seconds(sim, 8.0)
	_snapshot_check(sim, "t8")
	# 有投射物与预警在场时
	var got_proj := false
	var got_tele := false
	while not sim.is_over and sim.elapsed < 170.0 and not (got_proj and got_tele):
		sim.step()
		_drain(sim)
		if not got_proj and not sim.projectiles.is_empty():
			got_proj = true
			_snapshot_check(sim, "projectile")
		if not got_tele and not sim.telegraphs.is_empty():
			got_tele = true
			_snapshot_check(sim, "telegraph")
	_check(got_proj and got_tele, "captured projectile and telegraph states")
	while not sim.is_over:
		sim.step()
		_drain(sim)
	_snapshot_check(sim, "over")


# ---------------------------------------------------------------- 整场：玩家 bot、确定性、平衡

# 测试用玩家 bot（只用手牌）：被敌方绝招瞄准 -> 护盾；低血 -> 换人；地形有利 -> 地形；绝招就绪且敌在射程 -> 打绝招。
func _player_bot(sim) -> void:
	var u = sim.get_active_unit("player")
	if u == null or sim.is_over or not u.is_on_field():
		return
	var enemy = sim.get_active_unit("opponent")
	var hand: Array = sim.get_hand("player")
	var targeted := false
	for t in sim.telegraphs:
		if String(t["side"]) == "opponent" and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			targeted = true
	if targeted and not u.has_shield() and _bot_play(sim, hand, "shield", {}):
		return
	if u.hp_ratio() < BOT_SWAP_HP and u.state != "channeling":
		var best = null
		for b in sim.get_bench_units("player"):
			if b.hp_ratio() > u.hp_ratio() and (best == null or b.hp_ratio() > best.hp_ratio()):
				best = b
		if best != null and _bot_play(sim, hand, "swap", {"unit_id": best.id}):
			return
	if sim.config.terrain_type_multiplier(sim.terrain, u.type) <= 1.0:
		for c in hand:
			if String(c["kind"]) == "terrain" and sim.config.terrain_type_multiplier(String(c["arg"]), u.type) > 1.0:
				if bool(sim.can_play_card("player", String(c["card_id"]), {})["ok"]):
					sim.play_card("player", String(c["card_id"]), {})
					return
	if enemy != null and enemy.is_targetable():
		for c in hand:
			if String(c["kind"]) != "signature" or String(c["unit_id"]) != u.id:
				continue
			var mv: Dictionary = sim.config.move(String(c["move_id"]))
			if u.position.distance_to(enemy.position) <= float(mv.get("range", 0.0)):
				var t := {"point": enemy.position}
				if bool(sim.can_play_card("player", String(c["card_id"]), t)["ok"]):
					sim.play_card("player", String(c["card_id"]), t)
					return


func _bot_play(sim, hand: Array, kind: String, target: Dictionary) -> bool:
	for c in hand:
		if String(c["kind"]) == kind and bool(sim.can_play_card("player", String(c["card_id"]), target)["ok"]):
			return sim.play_card("player", String(c["card_id"]), target)
	return false


func _play_match(rng_seed: int, use_bot: bool) -> Dictionary:
	var sim = BattleSim.new(_cfg(), rng_seed)
	var log: Array = []
	var dt: float = 1.0 / float(sim.tick_rate)
	var bot_every := maxi(1, int(round(BOT_INTERVAL * float(sim.tick_rate))))
	var st := {
		"cards": {"player": 0, "opponent": 0},
		"zero_balls": {"player": 0.0, "opponent": 0.0},
		"empty_hand": {"player": 0.0, "opponent": 0.0},
		"first_sig": -1.0,
		"sig_hit": 0, "sig_miss": 0, "sig_cancel": 0,
		"proj": 0, "proj_hit": 0,
		"rejected": 0,
	}
	var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
	while not sim.is_over and sim.elapsed < limit:
		if use_bot and sim.tick % bot_every == 0:
			_player_bot(sim)
		sim.step()
		for ev in _drain(sim):
			log.append(var_to_str(ev))
			match String(ev["type"]):
				"card_played":
					st["cards"][String(ev["side"])] = int(st["cards"][String(ev["side"])]) + 1
				"card_rejected":
					st["rejected"] = int(st["rejected"]) + 1
				"signature_ready":
					if float(st["first_sig"]) < 0.0:
						st["first_sig"] = float(ev["time"])
				"signature_resolved":
					if (ev["hit_ids"] as Array).is_empty():
						st["sig_miss"] = int(st["sig_miss"]) + 1
					else:
						st["sig_hit"] = int(st["sig_hit"]) + 1
				"signature_cancelled":
					st["sig_cancel"] = int(st["sig_cancel"]) + 1
				"projectile_launched":
					st["proj"] = int(st["proj"]) + 1
				"projectile_ended":
					if bool(ev["hit"]):
						st["proj_hit"] = int(st["proj_hit"]) + 1
		for side in ["player", "opponent"]:
			if int(sim.get_side_state(side)["pokeballs"]) == 0:
				st["zero_balls"][side] = float(st["zero_balls"][side]) + dt
			if sim.get_hand(side).is_empty():
				st["empty_hand"][side] = float(st["empty_hand"][side]) + dt
	st["sim"] = sim
	st["log"] = log
	st["time"] = sim.elapsed
	st["winner"] = sim.winner
	st["reason"] = sim.end_reason
	st["over"] = sim.is_over
	return st


func _test_determinism() -> void:
	var a := _play_match(7, true)
	var b := _play_match(7, true)
	_check((a["log"] as Array).size() > 100, "match produced events")
	var same: bool = a["log"] == b["log"]
	if not same:
		var la: Array = a["log"]
		var lb: Array = b["log"]
		for i in mini(la.size(), lb.size()):
			if la[i] != lb[i]:
				printerr("first divergence at %d:\n  %s\n  %s" % [i, la[i], lb[i]])
				break
	_check(same, "same seed + same bot inputs -> identical event sequence (incl. draws)")
	var hands_a := var_to_str([a["sim"].get_hand("player"), a["sim"].get_hand("opponent")])
	var hands_b := var_to_str([b["sim"].get_hand("player"), b["sim"].get_hand("opponent")])
	_check(hands_a == hands_b, "identical final hands")
	var c := _play_match(8, true)
	_check(c["log"] != a["log"], "different seed -> different sequence")


func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var v := values.duplicate()
	v.sort()
	return float(v[v.size() / 2])


func _test_balance() -> void:
	var rows: Array = []
	for s in range(1, BALANCE_SEEDS + 1):
		rows.append(_play_match(s, true))
	print("")
	print("BALANCE seed |  time winner   reason     | cards P/O | 0-ball P/O s | empty-hand P/O s | 1st sig | sig hit/miss/cancel | proj hit")
	var wins := {"player": 0, "opponent": 0, "draw": 0}
	var times: Array = []
	var firsts: Array = []
	var cards_total := 0
	var sig_hit := 0
	var sig_miss := 0
	var sig_cancel := 0
	var proj := 0
	var proj_hit := 0
	var zero_balls := {"player": 0.0, "opponent": 0.0}
	var empty_hand := {"player": 0.0, "opponent": 0.0}
	var rejected := 0
	for i in rows.size():
		var r: Dictionary = rows[i]
		var cards: Dictionary = r["cards"]
		var zb: Dictionary = r["zero_balls"]
		var eh: Dictionary = r["empty_hand"]
		print("BALANCE %4d | %5.1f %-8s %-10s | %3d/%-3d  | %5.1f/%-5.1f | %6.1f/%-6.1f  | %6.1f  | %3d/%3d/%3d         | %d/%d" % [
			i + 1, r["time"], r["winner"], r["reason"], cards["player"], cards["opponent"], zb["player"], zb["opponent"],
			eh["player"], eh["opponent"], r["first_sig"], r["sig_hit"], r["sig_miss"], r["sig_cancel"], r["proj_hit"], r["proj"]])
		_check(bool(r["over"]), "seed %d ends" % (i + 1))
		wins[String(r["winner"])] = int(wins[String(r["winner"])]) + 1
		times.append(float(r["time"]))
		if float(r["first_sig"]) >= 0.0:
			firsts.append(float(r["first_sig"]))
		cards_total += int(cards["player"]) + int(cards["opponent"])
		sig_hit += int(r["sig_hit"])
		sig_miss += int(r["sig_miss"])
		sig_cancel += int(r["sig_cancel"])
		proj += int(r["proj"])
		proj_hit += int(r["proj_hit"])
		rejected += int(r["rejected"])
		for side in ["player", "opponent"]:
			zero_balls[side] = float(zero_balls[side]) + float(zb[side])
			empty_hand[side] = float(empty_hand[side]) + float(eh[side])
	var total_time := 0.0
	for t in times:
		total_time += float(t)
	var sorted_times := times.duplicate()
	sorted_times.sort()
	var hit_rate: float = float(proj_hit) / float(maxi(1, proj))
	print("BALANCE summary: bot wins P/O/D = %d/%d/%d" % [wins["player"], wins["opponent"], wins["draw"]])
	print("BALANCE duration min/median/max = %.1f/%.1f/%.1f s" % [sorted_times[0], _median(times), sorted_times[-1]])
	print("BALANCE cards per match = %.1f (one every %.1f s across both sides)" % [float(cards_total) / float(rows.size()), total_time / float(maxi(1, cards_total))])
	print("BALANCE zero-pokeball time share P/O = %.0f%%/%.0f%%, empty-hand share P/O = %.0f%%/%.0f%%" % [
		100.0 * float(zero_balls["player"]) / total_time, 100.0 * float(zero_balls["opponent"]) / total_time,
		100.0 * float(empty_hand["player"]) / total_time, 100.0 * float(empty_hand["opponent"]) / total_time])
	print("BALANCE first signature ready median = %.1f s (%d/%d matches)" % [_median(firsts), firsts.size(), rows.size()])
	print("BALANCE signature hit/miss/cancel = %d/%d/%d (hit %.0f%%)" % [sig_hit, sig_miss, sig_cancel, 100.0 * float(sig_hit) / float(maxi(1, sig_hit + sig_miss))])
	print("BALANCE projectile hit rate = %.1f%% (%d/%d)" % [100.0 * hit_rate, proj_hit, proj])
	print("")
	_check(rejected == 0, "no card_rejected from bot or tactics (%d)" % rejected)
	_check(_median(times) >= MATCH_MIN and _median(times) <= MATCH_MAX, "median duration %.1f in [%.0f, %.0f]" % [_median(times), MATCH_MIN, MATCH_MAX])
	_check(firsts.size() == rows.size() and _median(firsts) >= SIG_FIRST_MIN and _median(firsts) <= SIG_FIRST_MAX, "first signature median %.1f in [%.0f, %.0f]" % [_median(firsts), SIG_FIRST_MIN, SIG_FIRST_MAX])
	_check(hit_rate >= HIT_RATE_MIN and hit_rate <= HIT_RATE_MAX, "projectile hit rate %.2f in [%.2f, %.2f]" % [hit_rate, HIT_RATE_MIN, HIT_RATE_MAX])
	_check(sig_hit > 0 and sig_miss > 0, "signatures both land and get dodged")
	_check(int(wins["player"]) > 0 and int(wins["player"]) < BALANCE_SEEDS, "bot win rate not one-sided (%d/%d)" % [wins["player"], BALANCE_SEEDS])


func _test_all_events_seen() -> void:
	for type in EVENT_FIELDS:
		_check(_seen_types.has(type), "event type %s observed" % type)
