extends SceneTree

# 卡牌系统 headless 测试（v3）：出牌校验与拒绝原因、精灵球与抽牌、专属绝招蓄力与结算、护盾、
# 战术 AI 出牌、快照往返（含 v3 字段）、确定性、事件字段。伙伴 / 进化 / 自动绝招 / 木桶与平衡统计见 test_battle_v3.gd。
#   godot --headless --path . -s res://tests/battle/test_battle_cards.gd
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
	"dash_started": ["unit_id", "side", "move_id", "position", "direction"],
	"projectile_dodged": ["unit_id", "side", "move_id", "position", "direction"],
	"dash_missed": ["unit_id", "side", "target_id", "move_id", "position", "direction"],
	"melee_missed": ["unit_id", "side", "target_id", "move_id", "position"],
	"melee_clash": ["unit_id", "side", "target_id", "move_id", "reply_move_id", "position", "direction", "hold"],
	"projectile_launched": ["projectile_id", "unit_id", "target_id", "move_id", "from", "to", "velocity", "side"],
	"projectile_ended": ["projectile_id", "move_id", "position", "hit", "reason"],
	"projectile_clash": ["move_id", "reply_move_id", "position", "heavy"],
	"projectile_ricochet": ["move_id", "side", "position"],
	"projectile_split": ["move_id", "side", "position", "direction"],
	"projectile_deflected": ["projectile_id", "move_id", "reply_move_id", "unit_id", "side", "position", "direction"],
	"beam_clash": ["move_id", "reply_move_id", "position", "direction", "hold"],
	"melee_clash_beat": ["clash_id", "unit_id", "target_id", "beat", "hold"],
	"beam_clash_surge": ["clash_id", "unit_id", "target_id", "beat", "hold"],
	"battle_clash_resolved": ["clash_id", "winner_id", "loser_id", "winner_move_id", "amount", "damage_multiplier"],
	"battle_clash_cancelled": ["clash_id", "unit_id", "target_id", "kind"],
	"pressure_shot_bent": ["move_id", "side", "position", "previous_direction", "direction"],
	"skill_dodge_confirmed": ["move_id", "unit_id", "side", "position", "landing", "direction", "reply_move_id"],
	"projectile_returning": ["move_id", "unit_id", "side", "position", "direction"],
	"defense_transferred": ["move_id", "unit_id", "target_id", "side"],
	"defense_gain": ["move_id", "unit_id", "side", "stages"],
	"flame_pounce_landed": ["move_id", "unit_id", "side", "position", "direction", "hit"],
	"projectile_cut": ["unit_id", "side", "move_id", "position", "direction", "count"],
	"attack_pattern_warning": ["id", "unit_id", "side", "move_id", "pattern", "shape", "windup"],
	"attack_pattern_resolved": ["unit_id", "side", "move_id", "pattern", "shape"],
	"attack_pattern_cancelled": ["id", "unit_id", "side"],
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier"],
	"heal": ["unit_id", "amount", "hp", "max_hp", "source_id", "move_id"],
	"unit_fainted": ["unit_id", "side"],
	"unit_swapped": ["side", "out_id", "in_id", "forced"],
	"terrain_changed": ["terrain", "duration", "by_side", "by_unit"],
	"terrain_expired": ["terrain"],
	"battle_ended": ["winner", "reason"],
	"pokeballs_changed": ["side", "pokeballs", "delta", "reason"],
	"card_drawn": ["side", "card", "reason"],
	"signature_ready": ["side", "unit_id", "card"],
	"card_played": ["side", "card_id", "def_id", "kind", "arg", "unit_id", "target", "cost", "auto"],
	"card_rejected": ["side", "card_id", "reason"],
	"shield_applied": ["unit_id", "side", "duration", "reduction"],
	"shield_expired": ["unit_id", "side"],
	"signature_telegraph": ["telegraph_id", "unit_id", "side", "move_id", "shape", "center", "origin", "direction", "radius", "length", "width", "windup"],
	"signature_resolved": ["telegraph_id", "unit_id", "side", "move_id", "hit_ids"],
	"signature_cancelled": ["telegraph_id", "unit_id", "side", "reason"],
	# v3
	"partner_summoned": ["side", "unit_id", "duration"],
	"partner_skill_used": ["side", "unit_id", "move_id", "target_id", "position"],
	"partner_support_triggered": ["side", "unit_id", "profile_id", "target_id", "position"],  # 883d78b 伙伴支援效果
	"partner_returned": ["side", "unit_id", "reason"],
	"evolved": ["side", "unit_id", "stage", "max_stage", "name_key", "auto_signature_unlocked", "max_hp", "hp"],
	"status_applied": ["unit_id", "side", "status", "duration", "source_id"],
	"status_expired": ["unit_id", "side", "status"],
	"skill_used": ["unit_id", "side", "move_id", "kind", "target_id"],
	"regular_effect_started": ["unit_id", "side", "move_id", "pattern"],
	"barrel_warning": ["barrel_id", "position", "land_in"],
	"barrel_landed": ["barrel_id", "position", "hp"],
	"barrel_damaged": ["barrel_id", "hp", "max_hp", "amount", "source_id", "side"],
	"barrel_broken": ["barrel_id", "position", "side", "reward_kind", "amount"],
	"card_recycled": ["side", "card_id", "def_id", "reason", "refund"],
	# v5
	"status_stacks_changed": ["unit_id", "side", "status", "stacks", "duration", "source_id", "move_id"],
	"protect_blocked": ["unit_id", "side", "source_id", "move_id"],
	"status_no_effect": ["unit_id", "side", "status", "source_id", "move_id"],  # 招式状态被属性免疫拒绝（寄生种子对草属性）
	# v7 个性与定位 AI
	"identity_proc": ["unit_id", "side", "family", "form", "identity_key", "rule_id", "effects", "target_id", "position", "vfx", "sfx"],
	"zone_spawned": ["zone_id", "def_id", "unit_id", "side", "position", "radius", "duration", "affects", "vfx"],
	"zone_expired": ["zone_id", "def_id", "unit_id", "side", "position", "reason"],
	"knockback": ["unit_id", "side", "source_id", "from", "to", "distance", "duration", "kind"],
	"blink": ["unit_id", "side", "from", "to", "mode"],
	"ai_decision": ["unit_id", "side", "decision", "target_id"],
	# 终极招式模式与场地（覆盖在 test_ultimate_patterns.gd）
	"ultimate_pattern_started": ["pattern", "unit_id", "side", "move_id", "center", "duration"],
	"ultimate_pulse": ["pattern", "unit_id", "side", "move_id", "center", "origin", "radius", "direction", "length", "width", "line", "pulse", "hit_ids"],
	"ultimate_pattern_interrupted": ["unit_id", "move_id", "pattern"],
	"field_zone_started": ["kind", "owner_id", "side", "center", "radius", "time_left", "duration"],
	"field_chain": ["from", "to", "move_id"],
	"clone_intercept": ["unit_id", "side", "move_id", "charges"],
}
# 本套件必须观察到的事件（v2 基线；v3 事件的覆盖在 test_battle_v3.gd）
const REQUIRED_SEEN := ["battle_started", "unit_spawned", "ai_state_changed", "attack_started", "projectile_launched", "projectile_ended",
	"damage", "unit_fainted", "unit_swapped", "battle_ended", "pokeballs_changed", "signature_ready", "card_played",
	"card_rejected", "shield_applied", "shield_expired", "signature_telegraph", "signature_resolved", "signature_cancelled", "evolved", "partner_summoned"]
const CARD_FIELDS := ["card_id", "def_id", "kind", "arg", "unit_id", "move_id"]
const REJECT_REASONS := ["battle_over", "card_not_in_hand", "insufficient_pokeballs", "invalid_target", "swap_in_progress",
	"no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown", "unknown_card",
	"max_stage", "partner_active", "partner_cooldown"]
const POKEBALL_REASONS := ["natural", "damage_taken", "card", "barrel"]
const DRAW_REASONS := ["start", "natural", "hit"]
const CANCEL_REASONS := ["fainted", "swapped"]
const SNAPSHOT_UNIT_FIELDS := ["id", "side", "slot", "creature_id", "hp", "max_hp", "position", "facing", "velocity", "state", "target_id",
	"current_move_id", "action_time_left", "action_cooldown", "move_cooldowns", "shield_time_left", "signature_charge", "signature_cooldown",
	"role", "evolution_stage", "max_evolution_stage", "is_partner", "partner_time_left", "partner_skill_used", "partner_cooldown",
	"statuses", "signature_ready_time"]
const SNAPSHOT_KEYS := ["tick", "elapsed", "terrain", "terrain_time_left", "is_over", "winner", "end_reason", "teams", "active",
	"partner", "units", "projectiles", "telegraphs", "barrels", "sides", "hand"]
const BARREL_FIELDS := ["id", "position", "hp", "max_hp", "state", "time_left"]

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
	_run("reject_owner_not_active", _test_reject_owner_not_active)
	_run("reject_unit_busy", _test_reject_unit_busy)
	_run("reject_signature_cooldown", _test_reject_signature_cooldown)
	_run("reject_unknown_card", _test_reject_unknown_card)
	_run("play_swap", _test_play_swap_terrain)
	_run("pokeballs_natural_and_cap", _test_pokeballs_natural)
	_run("pokeballs_on_damage_taken", _test_pokeballs_damage)
	_run("fixed_actions_no_draw", _test_no_draw)
	_run("signature_charge_lifecycle", _test_signature_charge)
	_run("signature_stage_cooldowns", _test_signature_stage_cooldowns)
	_run("signature_pause_on_bench", _test_signature_pause)
	_run("signature_hit_acceleration_and_cooldown", _test_signature_accel)
	_run("signature_circle_hits_inside_only", _test_signature_circle)
	_run("signature_line_hits", _test_signature_line)
	_run("signature_cancelled", _test_signature_cancel)
	_run("shield_reduces_and_does_not_stack", _test_shield)
	_run("tactics_uses_hand", _test_tactics)
	_run("snapshot_roundtrip", _test_snapshot)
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
	pb["natural_interval"] = 0.0
	pb["on_damage_taken_per_hp_ratio"] = 0.0
	# 行动改为常驻后已没有 resources.draw；直接写会报错，整个 _cfg 失效
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
		(res["draw"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	var sig: Dictionary = d["cards"]["signature"]
	sig["charge_seconds"] = 0.0
	sig["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0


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
			if typeof(ev.get("auto")) != TYPE_BOOL:
				_check(false, "card_played auto not bool")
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


# #25（ffe0639）起绝招牌只在最终形态生成：把单位进化到最终阶段（已是最终阶段时不变）。
# 进化会改变绝招招式（如皮卡丘 -> 雷丘），读取 signature_move_id 前先调用。
func _to_final(sim, u) -> void:
	while not u.is_final_stage():
		sim.evolve_unit(u)
	_drain(sim)


# 单位当前阶段的绝招蓄力秒数：stage_cooldowns 存在时按阶段取值，覆盖 charge_seconds。
func _sig_secs(u) -> float:
	return BattleConfig.signature_charge_seconds(_base["cards"]["signature"], _base["combat"], u.evolution_stage, u.speed)


# 让某单位的专属牌就绪（进化到最终形态、蓄力置满后推进一 tick）。
func _ready_signature(sim, u) -> String:
	_to_final(sim, u)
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
		parts.append(String(sim.partner[side]))
	parts.append(sim.terrain)
	parts.append(str(sim.telegraphs.size()))
	parts.append(var_to_str(sim.barrels))
	for uid in sim.units:
		var u = sim.units[uid]
		parts.append("%s:%s:%d/%d:%.4f:%.4f:%.4f:%d:%s:%.4f:%s" % [uid, u.state, u.hp, u.max_hp, u.shield_time_left, u.signature_charge, u.signature_cooldown,
			u.evolution_stage, u.is_partner, u.partner_cooldown, var_to_str(u.statuses)])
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
	_check(not _base["resources"].has("draw"), "v8: resources.draw removed")
	for side in ["player", "opponent"]:
		var hand: Array = sim.get_hand(side)
		# v8：四个固定操作，换人在首位；不发 card_drawn；幼体没有绝招牌
		var kinds: Array = hand.map(func(c: Dictionary) -> String: return String(c["kind"]))
		_check(kinds == ["swap", "shield", "partner", "evolve"], "%s start hand = fixed actions %s" % [side, str(kinds)])
		_check(_find(evs, "card_drawn", {"side": side}).is_empty(), "%s no card_drawn at start" % side)
		for i in hand.size():
			_validate_card(hand[i], "hand")
			_check(String(hand[i]["card_id"]) == "%s_%s" % [side, String(hand[i]["kind"])], "fixed card id %s" % String(hand[i]["card_id"]))
		var st: Dictionary = sim.get_side_state(side)
		_check(int(st["pokeballs"]) == int(_base["resources"]["pokeballs"]["start"]) and int(st["hand_count"]) == 4 and int(st["random_hand_count"]) == 3, "%s side state" % side)
		for k in ["pokeballs", "pokeball_progress", "draw_progress", "hand_count", "random_hand_count", "swap_cooldown"]:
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
	_check(_balls(sim, "player") == 5 - int(_base["cards"]["shield"]["cost"]), "charged exactly once")
	# v8：固定操作打出后仍在手中，不会变成 card_not_in_hand
	_check(not sim.rules.find_card("player", cid).is_empty(), "persistent card stays in hand after play")
	_check(String(sim.can_play_card("player", cid, {})["reason"]) != "card_not_in_hand", "replaying a persistent card is not card_not_in_hand")


func _test_reject_pokeballs() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 0)
	var cid := _give(sim, "player", "shield")
	_expect_reject(sim, "player", cid, {}, "insufficient_pokeballs")
	_check(int(sim.can_play_card("player", cid, {})["cost"]) == int(_base["cards"]["shield"]["cost"]), "cost reported on reject")
	var tid := _give(sim, "player", "evolve")
	_set_balls(sim, "player", int(_base["cards"]["evolve"]["cost"]) - 1)
	_expect_reject(sim, "player", tid, {}, "insufficient_pokeballs")
	_check(sim.get_card_cost(tid, "player") == int(_base["cards"]["evolve"]["cost"]), "get_card_cost by instance id")
	var pid := _give(sim, "player", "partner")
	_set_balls(sim, "player", int(_base["cards"]["partner"]["cost"]) - 1)
	_expect_reject(sim, "player", pid, {}, "insufficient_pokeballs")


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
	var ev := _give(sim, "player", "evolve")
	_expect_reject(sim, "player", ev, {"unit_id": enemy.id}, "invalid_target")
	_expect_reject(sim, "player", ev, {"unit_id": bench.id}, "invalid_target")
	var pc := _give(sim, "player", "partner")
	_expect_reject(sim, "player", pc, {"unit_id": me.id}, "invalid_target")
	_expect_reject(sim, "player", pc, {"unit_id": enemy.id}, "invalid_target")
	_expect_reject(sim, "player", pc, {"unit_id": "nobody"}, "invalid_target")
	# 合法目标都能打出（进化牌要在绝招准备把主战进化到最终形态之前检查）
	_check(bool(sim.can_play_card("player", sw, {"unit_id": bench.id})["ok"]), "swap to bench ok")
	_check(bool(sim.can_play_card("player", sw, {})["ok"]), "swap default target ok")
	_check(bool(sim.can_play_card("player", sh, {"unit_id": me.id})["ok"]) and bool(sim.can_play_card("player", sh, {})["ok"]), "shield own active ok")
	_check(bool(sim.can_play_card("player", ev, {"unit_id": me.id})["ok"]) and bool(sim.can_play_card("player", ev, {})["ok"]), "evolve own active ok")
	_check(bool(sim.can_play_card("player", pc, {"unit_id": bench.id})["ok"]) and bool(sim.can_play_card("player", pc, {})["ok"]), "partner bench ok")
	var sig := _ready_signature(sim, me)
	_check(sig != "", "setup: signature card")
	_expect_reject(sim, "player", sig, {}, "invalid_target")
	_expect_reject(sim, "player", sig, {"point": Vector2(240, 9999)}, "invalid_target")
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
	var c2 := _give(sim2, "player", "swap")
	for bench in sim2.get_bench_units("player"):
		bench.hp = 0
		bench.state = "fainted"
	_expect_reject(sim2, "player", c2, {}, "no_bench")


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
	_check(old_unit.statuses.is_empty() and not old_unit.has_shield(), "benched unit has no statuses / shield")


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


# v8：不再抽牌。固定操作打出后留在原位，抽牌进度恒为 0（兼容字段）。
func _test_no_draw() -> void:
	var sim = _new_sim(2)
	_immortal(sim)
	var evs: Array = []
	_step_seconds(sim, 40.0, evs)
	_check(_find(evs, "card_drawn").is_empty() and _find(evs, "card_recycled").is_empty(), "no draw / recycle over 40s")
	for side in ["player", "opponent"]:
		_check(is_zero_approx(float(sim.get_side_state(side)["draw_progress"])), "%s draw_progress stays 0" % side)
	_set_balls(sim, "player", 5)
	var before: String = var_to_str(sim.get_hand("player"))
	_check(sim.play_card("player", "player_shield", {}), "play persistent shield")
	_check(var_to_str(sim.get_hand("player")) == before, "shield stays in place after play")
	_check(_find(_drain(sim), "card_drawn").is_empty(), "no draw after play")
	# 同种子开局手牌一致
	var a = _new_sim(77)
	var b = _new_sim(77)
	_check(var_to_str(a.get_hand("player")) == var_to_str(b.get_hand("player")) and var_to_str(a.get_hand("opponent")) == var_to_str(b.get_hand("opponent")), "same seed -> same start hands")
	# 没有后备：常驻换人牌仍在首位，只是置灰（no_bench）
	var solo = _new_sim(4, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"] = {"player": ["pikachu"], "opponent": ["charmander"]})
	_settle(solo)
	var solo_hand: Array = solo.get_hand("player")
	_check(not solo_hand.is_empty() and String(solo_hand[0]["card_id"]) == "player_swap", "persistent swap kept without bench")
	_check(String(solo.can_play_card("player", "player_swap", {})["reason"]) == "no_bench", "swap greyed: no_bench")


# ---------------------------------------------------------------- 专属绝招

func _test_signature_charge() -> void:
	var enter_delay: float = float(_base["cards"]["swap"]["enter_delay"])
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0)
	var me = sim.get_active_unit("player")
	_to_final(sim, me)
	_immortal(sim)
	var secs := _sig_secs(me)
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
	# 最终形态在手动优先窗口（manual_priority_window）过后会自动释放绝招：只在窗口内继续等待
	_step_seconds(sim, float(_base["cards"]["signature"]["manual_priority_window"]) * 0.5, evs)
	var mine := 0
	for c in sim.get_hand("player"):
		if String(c["kind"]) == "signature" and String(c["unit_id"]) == me.id:
			mine += 1
	_check(mine == 1 and _find(evs, "signature_ready", {"unit_id": me.id}).size() == 1, "at most one signature card per unit")
	# CD 转好即可释放：即使精灵球为 0 也能手动出招。
	_set_balls(sim, "player", 0)
	var sig := String(sim.rules.find_signature_card("player", me.id)["card_id"])
	var enemy = sim.get_active_unit("opponent")
	_drain(sim)
	_check(sim.play_card("player", sig, {"point": enemy.position}), "signature plays")
	var evs2 := _drain(sim)
	_check(is_zero_approx(me.signature_charge), "charge reset on play")
	_check(_find(evs2, "card_played", {"card_id": sig, "kind": "signature", "unit_id": me.id}).size() == 1, "card_played signature")
	_check(int(sim.get_side_state("player")["pokeballs"]) == 0 and _find(evs2, "pokeballs_changed", {"side": "player"}).is_empty(), "signature costs no balls")
	_check(_find(evs2, "signature_telegraph", {"unit_id": me.id}).size() == 1 and sim.telegraphs.size() == 1, "telegraph created")
	_check(me.state == "channeling", "owner channeling")
	# 064e96e 起绝招牌常驻固定操作位：释放后留在手中，CD 重新转好前不能再打出
	_check(sim.rules.find_signature_card("player", me.id).get("card_id", "") == sig and not bool(sim.can_play_card("player", sig, {"point": enemy.position})["ok"]), "card stays but cannot be replayed")


func _test_signature_stage_cooldowns() -> void:
	var stage_cds: Array = _base["cards"]["signature"]["stage_cooldowns"]
	_check(stage_cds.size() >= 3 and float(stage_cds[0]) > float(stage_cds[1]) and float(stage_cds[1]) > float(stage_cds[2]), "evolution shortens signature cooldown")
	var sim = _new_sim(5, _quiet)
	_immortal(sim)
	_settle(sim)
	var me = sim.get_active_unit("player")
	_step_seconds(sim, 5.0)
	var first: float = me.signature_charge
	_check(absf(first - 5.0 / _sig_secs(me)) < 0.02, "stage 1 uses its effective charge time")
	sim.evolve_unit(me)
	_check(is_equal_approx(me.signature_charge, first), "evolution preserves cooldown progress")
	_step_seconds(sim, 5.0)
	_check(absf(me.signature_charge - first - 5.0 / _sig_secs(me)) < 0.02, "stage 2 cooldown advances at the new form's rate")
	var other = sim.get_active_unit("opponent")
	sim.evolve_unit(other)
	sim.evolve_unit(other)
	# v5 进化保留已损 HP：重新设为不死，避免本测试被击倒干扰
	_immortal(sim)
	var before: float = other.signature_charge
	_step_seconds(sim, 5.0)
	_check(absf(other.signature_charge - before - 5.0 / _sig_secs(other)) < 0.02, "stage 3 uses its effective charge time")


func _test_signature_pause() -> void:
	var sim = _new_sim(5, func(d: Dictionary) -> void:
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5)
	var me = sim.get_active_unit("player")
	_to_final(sim, me)
	_immortal(sim)
	_settle(sim)
	var secs := _sig_secs(me)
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
	_to_final(sim, me)  # 进化会重算 max_hp，先进化再设耐打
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
		(d["cards"]["signature"] as Dictionary)["per_hit_cap"] = 0.5
		(d["cards"]["signature"] as Dictionary)["stage_cooldowns"] = []
		(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0)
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
	# 雷丘（皮卡丘线最终形态）的绝招是圆形：区域内中、区域外不中
	for inside in [true, false]:
		var sim = _new_sim(6, _quiet)
		_settle(sim)
		_set_balls(sim, "player", 5)
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		_to_final(sim, me)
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
	# 直线绝招由对手打出，玩家原地不动被命中；侧面的不中。
	# #25（ffe0639）起绝招只在最终形态可用，喷火龙的绝招是圆形：对手首发换成杰尼龟线（水箭龟 hydro_cannon，line）
	for inside in [true, false]:
		var sim = _new_sim(7, func(d: Dictionary) -> void:
			_quiet(d)
			(d["teams"]["opponent"] as Array)[0] = "squirtle")
		_settle(sim)
		_set_balls(sim, "opponent", 5)
		var caster = sim.get_active_unit("opponent")
		var victim = sim.get_active_unit("player")
		_to_final(sim, caster)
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
		# 064e96e 起绝招牌常驻：取消后不返还蓄力，牌留在手中但不能立即重放（倒地时随单位移除）
		if reason == "swapped":
			_check(not sim.rules.find_card("player", sig).is_empty() and not bool(sim.can_play_card("player", sig, {"point": enemy.position})["ok"]) and me.signature_charge < 1.0, "card kept, charge not refunded (%s)" % reason)
		else:
			_check(sim.rules.find_card("player", sig).is_empty(), "fainted owner's card removed (%s)" % reason)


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
	# 进化：在场单位未到最终阶段 -> evolve
	_settle(sim, evs)
	sim.rules.sides["opponent"]["hand"] = []
	_set_balls(sim, "opponent", 5)
	var cur = sim.get_active_unit("opponent")
	cur.hp = cur.max_hp
	var evc := _give(sim, "opponent", "evolve")
	evs.clear()
	_step_seconds(sim, interval + 0.1, evs)
	_check(_find(evs, "card_played", {"side": "opponent", "card_id": evc}).size() == 1 and cur.evolution_stage == 2, "opponent evolves its active")
	# 伙伴：交战距离内 -> partner。8567ac4 起四个行动常驻（伙伴牌一直在手，上面的换人 / 进化阶段可能已顺带召唤伙伴），
	# 且 default 画像先进化：用新对局并把画像优先级改成伙伴在前，隔离"交战时召唤伙伴"这一步
	var simp = _new_sim(2, func(d: Dictionary) -> void:
		_quiet(d)
		(d["tactics_profiles"]["default"] as Dictionary)["priority"] = ["partner", "evolve", "signature"], true)
	_settle(simp)
	_set_balls(simp, "opponent", 5)
	var op = simp.get_active_unit("opponent")
	var pc := String(simp.rules.find_card("opponent", "opponent_partner").get("card_id", ""))
	simp.get_active_unit("player").position = op.position + Vector2(0, 120)
	evs.clear()
	_step_seconds(simp, interval + 0.1, evs)
	_check(pc != "" and _find(evs, "card_played", {"side": "opponent", "card_id": pc}).size() == 1 and String(simp.partner["opponent"]) != "", "opponent summons a partner when engaged")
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
	# 绝招就绪且玩家在射程 -> 打出。#25（ffe0639）起绝招只在最终形态可用；最终形态的单目标绝招战术 AI 不抢先
	#（命中数需达到 tactics manual_multi_hits），留给单位 AI 在手动优先窗口后自动释放
	var sim3 = _new_sim(4, _quiet, true)
	_settle(sim3)
	_set_balls(sim3, "opponent", 5)
	sim3.rules.sides["opponent"]["hand"] = []
	var o3 = sim3.get_active_unit("opponent")
	var p3 = sim3.get_active_unit("player")
	o3.position = Vector2(240, 200)
	p3.position = Vector2(240, 330)
	# v7：皮卡丘（Attacker）被贴近时会撤步 / 侧移，预判瞄准点随之偏离；这里只验证"玩家站在射程内"时出牌
	p3.base_speed = 0.0
	p3.speed = 0.0
	var osig := _ready_signature(sim3, o3)
	var window: float = float(_base["cards"]["signature"]["manual_priority_window"])
	evs.clear()
	_step_seconds(sim3, interval + 0.1, evs)
	_check(_find(evs, "card_played", {"side": "opponent", "card_id": osig}).is_empty(), "single-target final-form signature not pre-empted by tactics")
	_step_seconds(sim3, window, evs)
	var played := _find(evs, "card_played", {"side": "opponent", "card_id": osig})
	_check(played.size() == 1 and bool(played[0]["auto"]) and _find(evs, "signature_telegraph", {"side": "opponent"}).size() == 1, "opponent fires signature in range (auto after manual window)")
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
	if a is Dictionary and b is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for key in a:
			if not (b as Dictionary).has(key) or not _approx(a[key], b[key]):
				return false
		return true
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
	_check(var_to_str(mirror.partner) == var_to_str(orig.partner), "%s partner" % label)
	_check(mirror.barrels.size() == orig.barrels.size(), "%s barrel count" % label)
	for i in mini(mirror.barrels.size(), orig.barrels.size()):
		for f in BARREL_FIELDS:
			if not _approx(orig.barrels[i][f], mirror.barrels[i].get(f)):
				_check(false, "%s barrel %d.%s" % [label, i, f])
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
		# 阶段派生属性由配置重建
		_check(var_to_str(b.move_ids) == var_to_str(a.move_ids) and b.signature_move_id == a.signature_move_id and b.partner_skill_id == a.partner_skill_id, "%s unit %s stage moves" % [label, uid])
		_check(b.attack == a.attack and b.defense == a.defense and is_equal_approx(b.speed, a.speed) and b.is_final_stage() == a.is_final_stage(), "%s unit %s stage stats" % [label, uid])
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
		for b in snap["barrels"]:
			for f in BARREL_FIELDS:
				if not (b as Dictionary).has(f):
					_check(false, "%s barrel field %s" % [lab, f])
		for side in ["player", "opponent"]:
			_check((snap["sides"][side] as Dictionary).has("partner_unit_id"), "%s sides.%s.partner_unit_id" % [lab, side])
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
	# Exercise in-flight state without relying on the random opponent to cast
	# an ultimate before either team is knocked out.
	var in_flight = _new_sim(6, _quiet)
	_settle(in_flight)
	var shooter = in_flight.get_active_unit("player")
	var defender = in_flight.get_active_unit("opponent")
	shooter.position = Vector2(220, 360)
	defender.position = Vector2(220, 200)
	var move_id := "thunder_shock"
	in_flight._launch_projectile(shooter, defender.position, Vector2.ZERO, defender.id, move_id, in_flight.config.move(move_id))
	in_flight.start_signature(defender, defender.signature_move_id, shooter.position)
	_drain(in_flight)
	_check(in_flight.projectiles.size() == 1 and in_flight.telegraphs.size() == 1, "captured projectile and telegraph states")
	_snapshot_check(in_flight, "in flight")
	while not sim.is_over:
		sim.step()
		_drain(sim)
	_snapshot_check(sim, "over")


func _test_all_events_seen() -> void:
	for type in REQUIRED_SEEN:
		_check(_seen_types.has(type), "event type %s observed" % type)
