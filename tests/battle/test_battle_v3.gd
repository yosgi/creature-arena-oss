extends SceneTree

# 战斗核心 v3 headless 测试：进化路线（两阶 / 三阶）、手动与自动绝招、伙伴牌与伙伴技能、同 tick 事件顺序、
# 状态效果、辅助技能、补给木桶、抽牌资格与废牌回收、v3 拒绝原因、战术 AI 使用新牌、快照往返、
# 随机种子重放，以及"玩家 bot（使用全部新牌）vs 战术 AI"的平衡统计。
#   godot --headless --path . -s res://tests/battle/test_battle_v3.gd
#   只跑平衡统计（不断言）：godot --headless --path . -s res://tests/battle/test_battle_v3.gd -- --balance-seeds=100
# 失败时 printerr 并以 1 退出；全部通过打印 PASS 汇总并以 0 退出。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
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
	"projectile_ended": ["projectile_id", "move_id", "position", "hit", "reason", "unit_id"],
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
	"regular_effect_started": ["unit_id", "side", "move_id", "pattern"],
	"attack_pattern_cancelled": ["id", "unit_id", "side"],
	"damage": ["source_id", "target_id", "move_id", "amount", "hp", "max_hp", "effectiveness", "terrain_multiplier", "shielded"],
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
	"partner_summoned": ["side", "unit_id", "duration"],
	"partner_skill_used": ["side", "unit_id", "move_id", "target_id", "position"],
	"partner_support_triggered": ["side", "unit_id", "profile_id", "target_id", "position"],
	"partner_returned": ["side", "unit_id", "reason"],
	"evolved": ["side", "unit_id", "stage", "max_stage", "name_key", "auto_signature_unlocked", "max_hp", "hp"],
	"status_applied": ["unit_id", "side", "status", "duration", "source_id"],
	"status_expired": ["unit_id", "side", "status"],
	"skill_used": ["unit_id", "side", "move_id", "kind", "target_id"],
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
const PARTNER_RETURN_REASONS := ["timeout", "fainted", "battle_over", "promoted"]
const RECYCLE_REASONS := ["no_bench", "max_stage"]
const SKILL_KINDS := ["heal", "status", "field", "protect"]
const SNAPSHOT_UNIT_FIELDS := ["id", "side", "slot", "creature_id", "hp", "max_hp", "position", "facing", "velocity", "state", "target_id",
	"current_move_id", "action_time_left", "shield_time_left", "signature_charge", "signature_cooldown",
	"role", "evolution_stage", "max_evolution_stage", "is_partner", "partner_time_left", "partner_skill_used", "partner_cooldown",
	"statuses", "signature_ready_time"]

# 平衡统计（玩家 bot vs 战术 AI）
const BALANCE_SEEDS := 20
const MATCH_MIN := 60.0
const MATCH_MAX := 480.0
const HIT_RATE_MIN := 0.45
const HIT_RATE_MAX := 0.9
const BOT_INTERVAL := 0.25
const TEAM_SEAT_MIN_SHARE := 0.3   # 双方都用战术 AI 时，默认阵容每个席位至少赢这么多（20 种子 = 6 场）
const BOT_SWAP_HP := 0.4
const BOT_EVOLVE_MIN_HP := 0.3
const STUCK_SAMPLE_TICKS := 6

const EvolutionFixture := preload("res://tests/support/evolution_fixture.gd")

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _seen_types: Dictionary = {}
var _current_test: String = ""
var _bot_mem: Dictionary = {}


func _initialize() -> void:
	var config = BattleConfig.load_default()
	EvolutionFixture.begin_at_form(config, "pikachu", "pikachu")
	_base = config.data
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--balance-seeds="):
			var n := int(String(a).trim_prefix("--balance-seeds="))
			_balance_report(n, false)
			quit(0)
			return
	_check(not _base.is_empty(), "config loads")
	_run("evolution_config_routes", _test_evolution_config)
	_run("two_stage_one_card_final", _test_two_stage)
	_run("three_stage_two_cards", _test_three_stage)
	_run("evolution_kept_on_swap", _test_evolution_kept)
	_run("signature_locked_before_final", _test_manual_only_before_final)
	_run("auto_signature_after_window", _test_auto_signature)
	_run("window_resets_after_bench", _test_window_resets_after_bench)
	_run("manual_preempts_auto_once", _test_manual_preempts)
	_run("manual_after_window_without_target", _test_manual_after_window)
	_run("partner_card_rules", _test_partner_rules)
	_run("partner_damage_and_draw", _test_partner_damage)
	_run("partner_skill_once_and_timeout", _test_partner_timeout)
	_run("partner_fainted_order", _test_partner_fainted)
	_run("partner_promoted_order", _test_partner_promoted)
	_run("same_tick_double_faint_ends_battle", _test_double_faint)
	_run("statuses", _test_statuses)
	_run("taunt_redirects_enemy_ai", _test_taunt)
	_run("support_skills", _test_support_skills)
	_run("partner_skills", _test_partner_skills)
	_run("barrel_spawn_and_land", _test_barrel_spawn)
	_run("barrel_broken_by_normal_attack", _test_barrel_normal)
	_run("barrel_broken_by_manual_signature", _test_barrel_signature)
	_run("fixed_actions_no_draw_or_recycle", _test_draw_rules)
	_run("v3_reject_reasons", _test_v3_rejects)
	_run("tactics_uses_new_cards", _test_tactics_v3)
	_run("tactics_partner_coverage_both_seats", _test_tactics_partner_both_seats)
	_run("snapshot_v3_roundtrip", _test_snapshot_v3)
	_run("seed_replay_with_inputs", _test_replay)
	_run("balance", _test_balance)
	_run("default_teams_even_ai_vs_ai", _test_default_teams_even)
	_run("all_event_types_seen", _test_all_events_seen)
	if _failures.is_empty():
		print("PASS test_battle_v3: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_battle_v3: %d checks passed, %d FAILED" % [_passes, _failures.size()])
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
	(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0


func _drain(sim) -> Array:
	var evs: Array = sim.drain_events()
	for ev in evs:
		_validate_event(sim, ev)
	return evs


func _validate_event(sim, ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if not EVENT_FIELDS.has(type):
		_check(false, "unknown event type %s" % type)
		return
	_seen_types[type] = true
	if typeof(ev.get("time")) != TYPE_FLOAT or typeof(ev.get("tick")) != TYPE_INT or int(ev["tick"]) > sim.tick:
		_check(false, "%s bad time/tick" % type)
	for field in EVENT_FIELDS[type]:
		if not ev.has(field):
			_check(false, "%s missing field %s" % [type, field])
	match type:
		"partner_returned":
			if not PARTNER_RETURN_REASONS.has(String(ev.get("reason"))):
				_check(false, "partner_returned bad reason %s" % ev.get("reason"))
		"card_recycled":
			if not RECYCLE_REASONS.has(String(ev.get("reason"))):
				_check(false, "card_recycled bad reason %s" % ev.get("reason"))
		"skill_used":
			if not SKILL_KINDS.has(String(ev.get("kind"))):
				_check(false, "skill_used bad kind %s" % ev.get("kind"))
		"barrel_broken":
			if not (_base["barrels"]["reward"]["kinds"] as Array).has(String(ev.get("reward_kind"))):
				_check(false, "barrel_broken bad reward_kind %s" % ev.get("reward_kind"))
		"evolved":
			if typeof(ev.get("auto_signature_unlocked")) != TYPE_BOOL:
				_check(false, "evolved.auto_signature_unlocked not bool")
		"card_played":
			if typeof(ev.get("auto")) != TYPE_BOOL:
				_check(false, "card_played.auto not bool")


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


func _index(evs: Array, type: String, filter: Dictionary = {}) -> int:
	for i in evs.size():
		var ev: Dictionary = evs[i]
		if String(ev["type"]) != type:
			continue
		var ok := true
		for k in filter:
			if ev.get(k) != filter[k]:
				ok = false
				break
		if ok:
			return i
	return -1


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


func _ready_signature(sim, u) -> String:
	u.signature_charge = 1.0
	sim.step()
	_drain(sim)
	return String(sim.rules.find_signature_card(u.side, u.id).get("card_id", ""))


func _play(sim, side: String, def_id: String, target: Dictionary = {}) -> bool:
	_set_balls(sim, side, maxi(_balls(sim, side), 5))
	var cid := _give(sim, side, def_id)
	var ok: bool = sim.play_card(side, cid, target)
	_check(ok, "setup: play %s %s (%s)" % [side, def_id, sim.can_play_card(side, cid, target)])
	return ok


func _state(sim) -> String:
	var parts: Array = []
	for side in ["player", "opponent"]:
		parts.append(var_to_str(sim.get_hand(side)))
		parts.append(var_to_str(sim.get_side_state(side)))
		parts.append(String(sim.active[side]) + "/" + String(sim.partner[side]))
	parts.append(sim.terrain)
	parts.append(str(sim.telegraphs.size()))
	parts.append(var_to_str(sim.barrels))
	for uid in sim.units:
		var u = sim.units[uid]
		parts.append("%s:%s:%d/%d:%d:%s:%.4f:%.4f:%s:%.4f" % [uid, u.state, u.hp, u.max_hp, u.evolution_stage, u.is_partner,
			u.partner_time_left, u.partner_cooldown, var_to_str(u.statuses), u.signature_charge])
	return "|".join(parts)


func _expect_reject(sim, side: String, card_id: String, target: Dictionary, reason: String) -> void:
	_drain(sim)
	var before := _state(sim)
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	_check(not bool(check["ok"]) and String(check["reason"]) == reason, "can_play_card -> %s (got %s)" % [reason, check["reason"]])
	_check(not sim.play_card(side, card_id, target), "play_card rejected (%s)" % reason)
	var evs := _drain(sim)
	var rej := _find(evs, "card_rejected")
	_check(rej.size() == 1 and String(rej[0]["reason"]) == reason, "one card_rejected %s" % reason)
	_check(_find(evs, "card_played").is_empty() and _find(evs, "pokeballs_changed").is_empty(), "no card_played / pokeball change on %s" % reason)
	_check(_state(sim) == before, "state unchanged on %s" % reason)


func _settle_partner(sim, side: String, sink: Array = []) -> void:
	for i in 120:
		var p = sim.get_partner_unit(side)
		if p == null or p.state != "entering":
			return
		sim.step()
		sink.append_array(_drain(sim))


func _stage_entry(cid: String, stage: int) -> Dictionary:
	for e in _base["creatures"][cid]["evolution"]["stages"]:
		if int(e["stage"]) == stage:
			return e
	return {}


# ---------------------------------------------------------------- 进化

func _stage_hp_without_identity(cid: String, stage: int) -> float:
	var e := _stage_entry(cid, stage)
	var sm: Dictionary = e.get("identity_stat_mult", {}) if e.get("identity_stat_mult", {}) is Dictionary else {}
	return float(e["hp_mult"]) / float(sm.get("hp", 1.0))


func _test_evolution_config() -> void:
	var roster := RosterCatalog.load_default()
	var starters: Dictionary = roster["evolution_starters"]
	var routes: Dictionary = roster["evolution_routes"]
	for cid in _base["creatures"]:
		var c: Dictionary = _base["creatures"][cid]
		var evo: Dictionary = c["evolution"]
		var max_stage: int = int(evo["max_stage"])
		_check(max_stage >= 1 and max_stage <= 3, "%s max_stage 1..3" % cid)
		_check((evo["stages"] as Array).size() == max_stage, "%s stages listed" % cid)
		var s1 := _stage_entry(cid, 1)
		# 去掉个性层倍率后，幼年形态应保留扩展包倍率，其余开局使用基础数值。
		var sm1: Dictionary = s1.get("identity_stat_mult", {}) if s1.get("identity_stat_mult", {}) is Dictionary else {}
		var authored: Dictionary = starters.get(cid, {})
		if authored.get("form_id", "") != s1.get("form_id", ""):
			authored = {} # This suite starts the Pikachu fixture one form later.
		var expected_hp := float(authored.get("hp_mult", 1.0))
		var expected_attack := float(authored.get("attack_mult", 1.0))
		var route: Dictionary = routes.get(cid, {})
		if bool(route.get("legacy_terminal", false)):
			var source_id := str(route["source"])
			var source: Dictionary = _base["creatures"][source_id]
			var source_stage := _stage_entry(source_id, 1)
			var source_identity: Dictionary = source_stage.get("identity_stat_mult", {})
			expected_hp = _stage_hp_without_identity(source_id, 1) * float(source["max_hp"]) / float(c["max_hp"])
			expected_attack = float(source_stage["attack_mult"]) / float(source_identity.get("attack", 1.0)) * float(source["attack"]) / float(c["attack"])
		_check(is_equal_approx(float(s1["hp_mult"]) / float(sm1.get("hp", 1.0)), expected_hp)
			and is_equal_approx(float(s1["attack_mult"]) / float(sm1.get("attack", 1.0)), expected_attack),
			"%s stage 1 preserves the authored opening multipliers" % cid)
		var final := _stage_entry(cid, max_stage)
		# 同一条进化线内逐阶段 HP 变高；不同线之间不比较（数值按原作种族值换算，各线成长幅度本就不同）。
		# 去掉个性层 stat_mult 再比：个性层可以有意压低某个形态的 HP。
		for st in range(2, max_stage + 1):
			var prev_hp := _stage_hp_without_identity(cid, st - 1)
			var cur_hp := _stage_hp_without_identity(cid, st)
			if cid == "chansey":
				# Chansey's existing identity reduces HP. Blissey's authored growth
				# starts from that effective HP while retaining Chansey's original base.
				prev_hp = float(_stage_entry(cid, st - 1)["hp_mult"])
				cur_hp = float(_stage_entry(cid, st)["hp_mult"])
			_check(cur_hp > prev_hp, "%s stage %d hp_mult %.2f > stage %d %.2f" % [cid, st, cur_hp, st - 1, prev_hp])
		if max_stage == 3:
			var s2 := _stage_entry(cid, 2)
			_check(not (s2["move_overrides"] as Dictionary).is_empty() or s2.has("partner_skill"), "%s stage 2 changes a skill" % cid)
			_check(float(s2["hp_mult"]) < float(final["hp_mult"]) and float(s2["attack_mult"]) < float(final["attack_mult"]), "%s stage 3 is stronger than stage 2" % cid)
			_check(final.has("signature") or final.has("partner_skill"), "%s final stage upgrades signature / partner skill" % cid)
		for s in evo["stages"]:
			for k in ["stage", "name_key", "hp_mult", "attack_mult", "defense_mult", "speed_mult", "move_overrides"]:
				_check((s as Dictionary).has(k), "%s stage %s has %s" % [cid, s.get("stage"), k])
			var ov: Dictionary = s["move_overrides"]
			for k in ov:
				_check(not (_base["moves"] as Dictionary).get(String(ov[k]), {}).is_empty(), "%s override %s -> %s defined" % [cid, k, ov[k]])
		_check(not (_base["moves"] as Dictionary).get(String(c["partner_skill"]), {}).is_empty(), "%s partner skill defined" % cid)
		_check((_base["move_styles"] as Dictionary).has(String(c["role"])), "%s role defined" % cid)


func _test_two_stage() -> void:
	var sim = _new_sim(1, _quiet)
	_settle(sim)
	var pk = sim.get_active_unit("player")
	_check(pk.creature_id == "pikachu" and pk.max_evolution_stage == 2 and pk.evolution_stage == 1, "setup: pikachu stage 1/2")
	var base: Dictionary = _base["creatures"]["pikachu"]
	var s2 := _stage_entry("pikachu", 2)
	pk.hp = 135
	# v7：阶段 1 的最大 HP 含个性 stat_mult（皮卡丘 hp 0.95），已损 HP 以进化前的 max_hp 计
	var lost_before: int = pk.max_hp - pk.hp
	_set_balls(sim, "player", 5)
	var ev := _give(sim, "player", "evolve")
	_drain(sim)
	_check(sim.play_card("player", ev, {"unit_id": pk.id}), "evolve plays")
	var evs := _drain(sim)
	var got := _find(evs, "evolved", {"unit_id": pk.id})
	if _check(got.size() == 1, "evolved event"):
		var e: Dictionary = got[0]
		_check(int(e["stage"]) == 2 and int(e["max_stage"]) == 2 and bool(e["auto_signature_unlocked"]), "one card -> final stage, auto unlocked")
		_check(String(e["name_key"]) == String(s2["name_key"]), "name_key from config")
		_check(int(e["max_hp"]) == pk.max_hp and int(e["hp"]) == pk.hp, "evolved max_hp / hp fields")
	var expect_max := int(round(float(base["max_hp"]) * float(s2["hp_mult"])))
	_check(pk.max_hp == expect_max, "max_hp x%.2f = %d (got %d)" % [float(s2["hp_mult"]), expect_max, pk.max_hp])
	_check(pk.attack == int(round(float(base["attack"]) * float(s2["attack_mult"]))) and pk.defense == int(round(float(base["defense"]) * float(s2["defense_mult"]))), "attack / defense multipliers")
	_check(is_equal_approx(pk.speed, float(base["speed"]) * float(s2["speed_mult"]) * float(s2.get("move_speed_mult", 1.0))), "speed multiplier")
	# v5：保留已损 HP（不再保持比例）
	_check(pk.hp == clampi(expect_max - lost_before, 1, expect_max), "lost HP kept (%d -> %d)" % [lost_before, expect_max - pk.hp])
	_check(pk.partner_skill_id == String(s2["partner_skill"]), "partner skill upgraded")
	_check(pk.is_final_stage(), "final stage")
	_check(_find(evs, "pokeballs_changed", {"side": "player", "delta": -int(_base["cards"]["evolve"]["cost"])}).size() == 1, "evolve cost paid")
	var ev2 := _give(sim, "player", "evolve")
	_expect_reject(sim, "player", ev2, {}, "max_stage")


func _test_three_stage() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["charmander", "squirtle", "bulbasaur"])
	_settle(sim)
	var ch = sim.get_active_unit("player")
	var base: Dictionary = _base["creatures"]["charmander"]
	_check(ch.max_evolution_stage == 3, "setup: charmander 3 stages")
	# #25（ffe0639）：绝招只在最终形态解锁；未满级时照常蓄满，但不生成绝招牌
	var sig_card := _ready_signature(sim, ch)
	_check(sig_card == "" and is_equal_approx(ch.signature_charge, 1.0), "stage 1: charged but no ultimate card before the final form")
	var has_scratch := false
	for mid in ch.move_ids:
		has_scratch = has_scratch or sim.config.base_move_id(mid) == "scratch"
	_check(has_scratch and ch.signature_move_id == "flamethrower", "stage 1 canonical moves")
	_check(_play(sim, "player", "evolve"), "first evolve")
	var evs := _drain(sim)
	var s2 := _stage_entry("charmander", 2)
	_check(ch.evolution_stage == 2 and not ch.is_final_stage(), "stage 2 (not final)")
	_check(_find(evs, "evolved", {"unit_id": ch.id, "stage": 2, "auto_signature_unlocked": false}).size() == 1, "evolved stage 2, auto locked")
	for k in s2["move_overrides"]:
		var to := String(s2["move_overrides"][k])
		# 审核配招（#25）会把不换招的槽位写成 {k: k}：这时只要求招式保留
		if to == String(k):
			_check(ch.move_ids.has(to), "stage 2 keeps %s" % to)
		else:
			_check(not ch.move_ids.has(String(k)) and ch.move_ids.has(to), "stage 2 skill change %s -> %s" % [k, to])
	_check(sim.rules.find_signature_card("player", ch.id).is_empty(), "stage 2 (not final): still no ultimate card")
	_check(ch.max_hp == int(round(float(base["max_hp"]) * float(s2["hp_mult"]))), "stage 2 hp mult")
	var hp2: int = ch.max_hp
	_check(_play(sim, "player", "evolve"), "second evolve")
	evs = _drain(sim)
	var s3 := _stage_entry("charmander", 3)
	_check(ch.evolution_stage == 3 and ch.is_final_stage(), "stage 3 final")
	_check(_find(evs, "evolved", {"unit_id": ch.id, "stage": 3, "auto_signature_unlocked": true}).size() == 1, "evolved stage 3, auto unlocked")
	var expect_max := int(round(float(base["max_hp"]) * float(s3["hp_mult"])))
	_check(ch.max_hp == expect_max and ch.max_hp > hp2, "stage 3 hp = base x %.2f (no compounding) %d" % [float(s3["hp_mult"]), ch.max_hp])
	_check(ch.attack == int(round(float(base["attack"]) * float(s3["attack_mult"]))), "stage 3 attack = base x mult")
	_check(ch.signature_move_id == String(s3["signature"]) and ch.partner_skill_id == String(s3["partner_skill"]), "final signature / partner skill upgrade")
	_check(String(sim.rules.find_signature_card("player", ch.id).get("move_id", "")) == String(s3["signature"]), "signature card in hand follows the new signature")
	# 三阶最终上限高于两阶最终
	var pk_final := _stage_entry("pikachu", 2)
	_check(float(s3["hp_mult"]) > float(pk_final["hp_mult"]) and float(s3["attack_mult"]) > float(pk_final["attack_mult"]), "three-stage final multipliers exceed two-stage final")


func _test_evolution_kept() -> void:
	var sim = _new_sim(3, _quiet)
	_settle(sim)
	var pk = sim.get_active_unit("player")
	_check(_play(sim, "player", "evolve"), "evolve")
	var max_hp: int = pk.max_hp
	_check(_play(sim, "player", "swap"), "swap out")
	_settle(sim)
	_check(pk.state == "benched" and pk.evolution_stage == 2 and pk.max_hp == max_hp, "stage kept on bench")
	# v5：同席位两次手动换人间隔 cards.swap.min_interval
	_step_seconds(sim, float(_base["cards"]["swap"]["min_interval"]) + 0.1)
	_check(_play(sim, "player", "swap", {"unit_id": pk.id}), "swap back")
	_settle(sim)
	_check(pk.evolution_stage == 2 and pk.is_final_stage(), "stage kept after re-entry")
	var fresh = _new_sim(3, _quiet)
	_check(fresh.units[pk.id].evolution_stage == 1, "rematch (new sim) resets stage")


# ---------------------------------------------------------------- 绝招：手动 / 自动

# 让玩家主战与对手主战互相在射程内、不会倒地、不会走远。
func _pin_units(sim) -> void:
	_immortal(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.position = Vector2(240, 380)
	en.position = Vector2(240, 250)
	en.base_speed = 0.0
	en.speed = 0.0


func _test_manual_only_before_final() -> void:
	var sim = _new_sim(4, _quiet)
	_settle(sim)
	_pin_units(sim)
	var me = sim.get_active_unit("player")
	_set_balls(sim, "player", 5)
	var sig := _ready_signature(sim, me)
	var window: float = float(_base["cards"]["signature"]["manual_priority_window"])
	var evs: Array = []
	_step_seconds(sim, window + 3.0, evs)
	_check(not me.is_final_stage(), "setup: not final")
	_check(_find(evs, "card_played", {"side": "player"}).is_empty(), "no auto signature before final stage")
	_check(me.signature_ready_time < 0.001, "manual window does not count before final stage (%.2f)" % me.signature_ready_time)
	# #25（ffe0639）：未满级时绝招牌不存在，手动也打不出；蓄力保留到满级
	_check(sig == "" and is_equal_approx(me.signature_charge, 1.0), "charged but no ultimate card before final")
	_check(_find(evs, "signature_ready", {"unit_id": me.id}).is_empty(), "no signature_ready before final")
	sim.evolve_unit(me)
	evs = _drain(sim)
	var card: Dictionary = sim.rules.find_signature_card("player", me.id)
	_check(not card.is_empty() and _find(evs, "signature_ready", {"unit_id": me.id}).size() == 1, "final evolution unlocks the charged ultimate at once")
	_check(sim.play_card("player", String(card.get("card_id", "")), {"point": sim.get_active_unit("opponent").position}), "manual play works after the final evolution")
	evs = _drain(sim)
	_check(_find(evs, "card_played", {"card_id": String(card.get("card_id", "")), "auto": false}).size() == 1, "manual card_played auto=false")


# 评审 N3：满级单位带专属牌下场，再换回场后要重新获得完整的手动优先窗口
func _test_window_resets_after_bench() -> void:
	var sim = _new_sim(6, _quiet)
	_settle(sim)
	_pin_units(sim)
	var me = sim.get_active_unit("player")
	sim.evolve_unit(me)
	var sig := _ready_signature(sim, me)
	var window: float = float(_base["cards"]["signature"]["manual_priority_window"])
	var bench_id: String = sim.pick_swap_target("player", "")
	_check(bench_id != "" and sig != "", "setup: signature card and bench available")
	sim.swap_in("player", bench_id, false)
	var evs: Array = []
	_step_seconds(sim, 8.0, evs)
	_check(me.signature_ready_time < 0.001, "window timer reset while benched (%.2f)" % me.signature_ready_time)
	sim.swap_in("player", me.id, false)
	_pin_units(sim)
	evs.clear()
	# 入场 + 少于一个窗口的时间：不应自动释放
	_step_seconds(sim, float(_base["cards"]["swap"]["enter_delay"]) + window - 0.5, evs)
	_check(_find(evs, "card_played", {"card_id": sig}).is_empty(), "no auto signature right after returning to field")
	_check(not sim.rules.find_signature_card("player", me.id).is_empty(), "card still in hand for manual play")


func _test_auto_signature() -> void:
	var sim = _new_sim(5, _quiet)
	_settle(sim)
	_pin_units(sim)
	var me = sim.get_active_unit("player")
	sim.evolve_unit(me)
	_check(me.is_final_stage(), "setup: final stage")
	_set_balls(sim, "player", 0)
	var sig := _ready_signature(sim, me)
	var window: float = float(_base["cards"]["signature"]["manual_priority_window"])
	var ready_at: float = sim.elapsed
	var evs: Array = []
	var played_at := -1.0
	for i in int((window + 3.0) * float(sim.tick_rate)):
		sim.step()
		var batch := _drain(sim)
		evs.append_array(batch)
		var cp := _find(batch, "card_played", {"card_id": sig})
		if not cp.is_empty() and played_at < 0.0:
			played_at = sim.elapsed
			_check(bool(cp[0]["auto"]) and int(cp[0]["cost"]) == 0, "auto card_played auto=true cost=0")
	_check(played_at > 0.0, "auto signature fired")
	_check(played_at - ready_at >= window - 0.05 and played_at - ready_at <= window + 1.0, "fires after the manual window (%.2f s)" % (played_at - ready_at))
	_check(_find(evs, "pokeballs_changed", {"side": "player", "reason": "card"}).is_empty() and _balls(sim, "player") == 0, "auto signature costs no pokeballs (auto_costs_pokeballs=false)")
	_check(_find(evs, "card_rejected").is_empty(), "no card_rejected for auto")
	_step_seconds(sim, 3.0, evs)
	_check(_find(evs, "signature_telegraph", {"unit_id": me.id}).size() == 1 and _find(evs, "signature_resolved", {"unit_id": me.id}).size() == 1, "resolved exactly once")
	# 064e96e：绝招操作位常驻，释放后留在手里显示 CD；蓄力从 0 重新开始，CD 未好前不可打
	_check(not sim.rules.find_signature_card("player", me.id).is_empty() and me.signature_charge > 0.0 and me.signature_charge < 1.0, "card stays in its slot and the next cooldown started")
	_check(String(sim.can_play_card("player", sig, {"point": sim.get_active_unit("opponent").position})["reason"]) == "signature_cooldown", "replay blocked until the cooldown ends")
	# auto_costs_pokeballs=true：同一张牌、扣球；不足时不自动出
	var sim2 = _new_sim(5, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"]["signature"] as Dictionary)["auto_costs_pokeballs"] = true
		(d["cards"]["signature"] as Dictionary)["cost"] = 3)
	_settle(sim2)
	_pin_units(sim2)
	var me2 = sim2.get_active_unit("player")
	sim2.evolve_unit(me2)
	_set_balls(sim2, "player", 0)
	var sig2 := _ready_signature(sim2, me2)
	var evs2: Array = []
	_step_seconds(sim2, window + 1.5, evs2)
	_check(_find(evs2, "card_played", {"card_id": sig2}).is_empty(), "auto waits for pokeballs when auto costs them")
	_set_balls(sim2, "player", 5)
	_step_seconds(sim2, 1.0, evs2)
	var cp2 := _find(evs2, "card_played", {"card_id": sig2, "auto": true})
	_check(cp2.size() == 1 and int(cp2[0]["cost"]) == 3, "auto pays cost when configured")


func _test_manual_preempts() -> void:
	var sim = _new_sim(6, _quiet)
	_settle(sim)
	_pin_units(sim)
	var me = sim.get_active_unit("player")
	sim.evolve_unit(me)
	_set_balls(sim, "player", 5)
	var sig := _ready_signature(sim, me)
	var evs: Array = []
	_step_seconds(sim, 1.0, evs)
	_check(sim.play_card("player", sig, {"point": sim.get_active_unit("opponent").position}), "manual play inside the window")
	_step_seconds(sim, float(_base["cards"]["signature"]["manual_priority_window"]) + 3.0, evs)
	evs.append_array(_drain(sim))
	_check(_find(evs, "card_played", {"card_id": sig}).size() == 1 and _find(evs, "card_played", {"card_id": sig, "auto": false}).size() == 1, "manual play, no auto replay")
	_check(_find(evs, "signature_telegraph", {"unit_id": me.id}).size() == 1 and _find(evs, "signature_resolved", {"unit_id": me.id}).size() == 1, "single resolution")


func _test_manual_after_window() -> void:
	var sim = _new_sim(7, _quiet)
	_settle(sim)
	_immortal(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	sim.evolve_unit(me)
	for u in [me, en]:
		u.base_speed = 0.0
		u.speed = 0.0
	me.position = Vector2(240, 560)
	en.position = Vector2(240, 20)
	_set_balls(sim, "player", 5)
	var sig := _ready_signature(sim, me)
	var evs: Array = []
	_step_seconds(sim, float(_base["cards"]["signature"]["manual_priority_window"]) + 2.0, evs)
	_check(_find(evs, "card_played", {"card_id": sig}).is_empty(), "no auto release without a suitable target")
	_check(sim.play_card("player", sig, {"point": Vector2(240, 300)}), "manual play after the window")
	_check(_find(_drain(sim), "card_played", {"card_id": sig, "auto": false}).size() == 1, "manual after window auto=false")


# ---------------------------------------------------------------- 伙伴

func _test_partner_rules() -> void:
	var sim = _new_sim(8, _quiet)
	_settle(sim)
	_set_balls(sim, "player", 5)
	var me = sim.get_active_unit("player")
	_check(sim.get_partner_targets("player") == ["player_1", "player_2"], "partner targets = alive benched")
	var pc := _give(sim, "player", "partner")
	_drain(sim)
	_check(sim.play_card("player", pc, {"unit_id": "player_1"}), "partner plays")
	var evs := _drain(sim)
	var dur: float = float(_base["cards"]["partner"]["duration"])
	_check(_find(evs, "partner_summoned", {"side": "player", "unit_id": "player_1"}).size() == 1, "partner_summoned")
	_check(is_equal_approx(float(_find(evs, "partner_summoned")[0]["duration"]), dur), "partner duration from config")
	var sp := _find(evs, "unit_spawned", {"unit_id": "player_1"})
	_check(sp.size() == 1 and bool(sp[0].get("is_partner", false)), "unit_spawned is_partner")
	var p = sim.units["player_1"]
	_check(sim.partner["player"] == "player_1" and p.is_partner and p.state == "entering", "partner on field entering")
	_check(sim.active["player"] == me.id, "main stays active")
	_check(String(sim.get_side_state("player")["partner_unit_id"]) == "player_1", "side state partner_unit_id")
	var expect_pos: Vector2 = sim.arena.partner_spawn_point("player")
	_check(Vector2(sp[0]["position"]).distance_to(expect_pos) < 0.01, "partner spawns at spawn + offset")
	_check(sim.get_on_field_units("player").size() == 2, "two on-field units")
	_check(sim.get_partner_targets("player").is_empty(), "no partner targets while one is active")
	# 同一方第二只伙伴被拒绝
	var pc2 := _give(sim, "player", "partner")
	_expect_reject(sim, "player", pc2, {"unit_id": "player_2"}, "partner_active")
	# swap 不能换入当前伙伴
	var sw := _give(sim, "player", "swap")
	_expect_reject(sim, "player", sw, {"unit_id": "player_1"}, "invalid_target")
	_check(bool(sim.can_play_card("player", sw, {"unit_id": "player_2"})["ok"]), "swap to a real bench unit still ok")
	_check(sim.get_swap_target("player") == "player_2", "default swap skips the partner")
	# 伙伴入场后可被攻击、不蓄绝招
	_settle_partner(sim, "player")
	_check(p.is_targetable(), "partner targetable after entering")
	var charge: float = p.signature_charge
	_step_seconds(sim, 1.0)
	_check(is_equal_approx(p.signature_charge, charge), "partner does not charge signature")


func _test_partner_damage() -> void:
	# 8567ac4：行动常驻后没有 resources.draw（写它会让整个 mutate 报错中断）
	var sim = _new_sim(9, func(d: Dictionary) -> void:
		_quiet(d)
		(d["cards"]["signature"] as Dictionary)["on_damage_dealt_per_hp_ratio"] = 1.0)
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon")
	_settle_partner(sim, "player")
	_drain(sim)
	var p = sim.units["player_1"]
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	var hp0: int = p.hp
	sim.apply_hit(en, p, en.move_ids[0])
	var dmg := _find(_drain(sim), "damage", {"target_id": p.id})
	_check(dmg.size() == 1 and p.hp == hp0 - int(dmg[0]["amount"]), "partner damage counts against its own HP")
	var draw0: float = float(sim.get_side_state("player")["draw_progress"])
	var me_charge: float = me.signature_charge
	var p_charge: float = p.signature_charge
	sim.apply_hit(p, en, p.move_ids[0])
	_drain(sim)
	# 8567ac4（docs/v8_fixed_actions.md）：不再因伤害抽牌，draw_progress 兼容字段恒为 0
	_check(is_zero_approx(draw0) and is_zero_approx(float(sim.get_side_state("player")["draw_progress"])), "partner damage gives no draw progress (fixed actions)")
	_check(is_equal_approx(p.signature_charge, p_charge) and is_equal_approx(me.signature_charge, me_charge), "partner damage does not charge signatures")
	# 受击后退场仍保留 HP
	var hp1: int = p.hp
	_step_seconds(sim, float(_base["cards"]["partner"]["duration"]) + 0.5)
	_check(p.state == "benched" or not p.is_alive(), "partner back on bench")
	if p.is_alive():
		_check(p.hp <= hp1, "bench HP keeps partner damage")


func _test_partner_timeout() -> void:
	var sim = _new_sim(10, _quiet)
	_settle(sim)
	_immortal(sim)
	var evs: Array = []
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon squirtle")
	var t0: float = sim.elapsed
	var dur: float = float(_base["cards"]["partner"]["duration"])
	_step_seconds(sim, dur + 0.3, evs)
	var ret := _find(evs, "partner_returned", {"unit_id": "player_1"})
	if _check(ret.size() == 1 and String(ret[0]["reason"]) == "timeout", "partner_returned timeout"):
		_check(absf(float(ret[0]["time"]) - t0 - dur) < 2.0 / float(sim.tick_rate), "returns after duration")
	var p = sim.units["player_1"]
	_check(p.state == "benched" and not p.is_partner and sim.partner["player"] == "", "partner benched")
	_check(p.statuses.is_empty() and not p.has_shield(), "statuses cleared on return")
	_check(absf(p.partner_cooldown - float(_base["cards"]["partner"]["recall_cooldown"])) < 0.5, "recall cooldown started (%.2f)" % p.partner_cooldown)
	_check(_find(evs, "partner_skill_used", {"unit_id": "player_1"}).size() == 1, "partner skill used exactly once")
	_check(not sim.get_partner_targets("player").has("player_1"), "cooling-down unit not a partner target")
	var pc := _give(sim, "player", "partner")
	_set_balls(sim, "player", 5)
	_expect_reject(sim, "player", pc, {"unit_id": "player_1"}, "partner_cooldown")
	_check(bool(sim.can_play_card("player", pc, {})["ok"]) and String(sim.can_play_card("player", pc, {})["reason"]) == "", "default target picks a ready teammate")
	_step_seconds(sim, float(_base["cards"]["partner"]["recall_cooldown"]) + 0.2)
	_check(sim.get_partner_targets("player").has("player_1"), "cooldown expires")


func _test_partner_fainted() -> void:
	var sim = _new_sim(11, _quiet)
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_2"}), "summon bulbasaur")
	_settle_partner(sim, "player")
	_drain(sim)
	var p = sim.units["player_2"]
	var en = sim.get_active_unit("opponent")
	p.hp = 1
	sim.apply_hit(en, p, en.move_ids[0])
	var evs := _drain(sim)
	var i_d := _index(evs, "damage", {"target_id": p.id})
	var i_f := _index(evs, "unit_fainted", {"unit_id": p.id})
	var i_r := _index(evs, "partner_returned", {"unit_id": p.id, "reason": "fainted"})
	_check(i_d >= 0 and i_f > i_d and i_r > i_f, "damage -> unit_fainted -> partner_returned(fainted) (%d,%d,%d)" % [i_d, i_f, i_r])
	_check(_find(evs, "unit_swapped").is_empty(), "main unaffected")
	_check(p.state == "fainted" and sim.partner["player"] == "" and not p.is_partner, "partner lost from team")
	_check(sim.active["player"] == "player_0" and not sim.is_over, "battle continues")
	_check(not sim.get_partner_targets("player").has("player_2") and sim.get_bench_units("player").size() == 1, "fainted teammate gone from bench")


func _test_partner_promoted() -> void:
	var sim = _new_sim(12, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["pikachu", "squirtle"])
	_settle(sim)
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "summon the only bench unit")
	_settle_partner(sim, "player")
	_drain(sim)
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	me.hp = 1
	sim.apply_hit(en, me, en.move_ids[0])
	var evs := _drain(sim)
	var i_d := _index(evs, "damage", {"target_id": me.id})
	var i_f := _index(evs, "unit_fainted", {"unit_id": me.id})
	var i_r := _index(evs, "partner_returned", {"unit_id": "player_1", "reason": "promoted"})
	var i_s := _index(evs, "unit_swapped", {"side": "player", "in_id": "player_1", "forced": true})
	_check(i_d >= 0 and i_f > i_d and i_r > i_f and i_s > i_r, "damage -> fainted -> partner_returned(promoted) -> unit_swapped(forced) (%d,%d,%d,%d)" % [i_d, i_f, i_r, i_s])
	var p = sim.units["player_1"]
	_check(sim.active["player"] == "player_1" and sim.partner["player"] == "" and not p.is_partner and p.state == "entering", "partner promoted to main")
	_check(not sim.is_over, "battle continues")


func _test_double_faint() -> void:
	var sim = _new_sim(13, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["opponent"] = ["charmander", "squirtle"]
		# v7：皮卡丘的绝招由个性层换成 canon 招式，按当前配置的绝招 id 加大威力；
		# #25 起绝招只在最终形态可用，测试先进化，所以最终形态（雷丘）的绝招也加大
		(d["moves"][String(d["creatures"]["pikachu"]["signature"])] as Dictionary)["power"] = 5000
		for st in d["creatures"]["pikachu"]["evolution"]["stages"]:
			if (st as Dictionary).has("signature"):
				(d["moves"][String(st["signature"])] as Dictionary)["power"] = 5000
		(d["damage"] as Dictionary)["variance"] = 0.0)
	_settle(sim)
	_check(_play(sim, "opponent", "partner", {"unit_id": "opponent_1"}), "opponent partner")
	_settle_partner(sim, "opponent")
	var o0 = sim.units["opponent_0"]
	var o1 = sim.units["opponent_1"]
	for u in [o0, o1]:
		u.base_speed = 0.0
		u.speed = 0.0
	o0.position = Vector2(205, 220)
	o1.position = Vector2(275, 220)
	var me = sim.get_active_unit("player")
	sim.evolve_unit(me)
	_drain(sim)
	me.position = Vector2(240, 420)
	_set_balls(sim, "player", 5)
	var sig := _ready_signature(sim, me)
	_check(sim.play_card("player", sig, {"point": Vector2(240, 220)}), "signature at both")
	var evs: Array = []
	var batch: Array = []
	for i in 90:
		sim.step()
		batch = _drain(sim)
		evs.append_array(batch)
		if not _find(batch, "signature_resolved").is_empty():
			break
	var i_res := _index(batch, "signature_resolved")
	var i_d0 := _index(batch, "damage", {"target_id": "opponent_0"})
	var i_d1 := _index(batch, "damage", {"target_id": "opponent_1"})
	var i_f0 := _index(batch, "unit_fainted", {"unit_id": "opponent_0"})
	var i_f1 := _index(batch, "unit_fainted", {"unit_id": "opponent_1"})
	var i_r := _index(batch, "partner_returned", {"unit_id": "opponent_1", "reason": "fainted"})
	var i_end := _index(batch, "battle_ended")
	_check(i_res >= 0 and i_d0 > i_res and i_d1 > i_res, "both damaged in the same tick")
	_check(i_f0 > maxi(i_d0, i_d1) and i_f1 > maxi(i_d0, i_d1), "all damage before any faint")
	_check(i_r > maxi(i_f0, i_f1), "partner_returned after faints")
	_check(i_end > i_r and i_end == batch.size() - 1, "battle_ended last")
	_check(_find(batch, "unit_swapped", {"side": "opponent"}).is_empty(), "no swap when nobody is left")
	_check(sim.is_over and sim.winner == "player" and sim.end_reason == "knockout", "partner loss counts for knockout")


# ---------------------------------------------------------------- 状态与技能

func _test_statuses() -> void:
	var mutate := func(d: Dictionary) -> void:
		_quiet(d)
		(d["damage"] as Dictionary)["variance"] = 0.0
		(d["moves"]["tackle"] as Dictionary)["power"] = 100
	var cases := [["mark", "target", float(_base["statuses"]["mark"]["damage_taken_mult"])],
		["atk_up", "attacker", float(_base["statuses"]["atk_up"]["attack_mult"])],
		["def_up", "target", 1.0 / float(_base["statuses"]["def_up"]["defense_mult"])]]
	for c in cases:
		var a = _new_sim(14, mutate)
		var b = _new_sim(14, mutate)
		_settle(a)
		_settle(b)
		for s in [a, b]:
			var t = s.get_active_unit("player")
			t.max_hp = 1000000
			t.hp = 1000000
		var who = b.get_active_unit("player") if String(c[1]) == "target" else b.get_active_unit("opponent")
		b.apply_status(who, String(c[0]), 5.0, "test")
		_drain(a)
		_drain(b)
		a.apply_hit(a.get_active_unit("opponent"), a.get_active_unit("player"), "tackle")
		b.apply_hit(b.get_active_unit("opponent"), b.get_active_unit("player"), "tackle")
		var da := _find(_drain(a), "damage")
		var db := _find(_drain(b), "damage")
		if _check(da.size() == 1 and db.size() == 1, "%s damage events" % c[0]):
			var ratio: float = float(db[0]["amount"]) / float(da[0]["amount"])
			_check(absf(ratio - float(c[2])) < 0.03, "%s damage ratio %.3f ~ %.3f" % [c[0], ratio, float(c[2])])
	# 刷新不叠层 + 到期
	var sim = _new_sim(15, _quiet)
	_settle(sim)
	_immortal(sim)
	var u = sim.get_active_unit("player")
	var evs: Array = []
	sim.apply_status(u, "mark", 3.0, "x")
	_step_seconds(sim, 1.0, evs)
	sim.apply_status(u, "mark", 3.0, "x")
	evs.append_array(_drain(sim))
	_check(u.statuses.size() == 1 and absf(float(u.statuses["mark"]) - 3.0) < 0.001, "re-apply refreshes duration")
	_check(_find(evs, "status_applied", {"unit_id": u.id, "status": "mark"}).size() == 2, "status_applied each time")
	_step_seconds(sim, 3.1, evs)
	_check(_find(evs, "status_expired", {"unit_id": u.id, "status": "mark"}).size() == 1 and not u.has_status("mark"), "single status_expired")
	# slow
	var base_speed: float = sim.effective_speed(u)
	sim.apply_status(u, "slow", 2.0, "x")
	_check(absf(sim.effective_speed(u) / base_speed - float(_base["statuses"]["slow"]["speed_mult"])) < 0.001, "slow reduces speed")
	# regen / burn：持续效果带来源
	var en = sim.get_active_unit("opponent")
	u.hp = 50000
	sim.apply_status(u, "regen", 2.0, en.id, "heal_pulse_plus")
	evs.clear()
	_step_seconds(sim, 1.0, evs)
	var heals := _find(evs, "heal", {"unit_id": u.id, "source_id": en.id, "move_id": "heal_pulse_plus"})
	var healed := 0
	for h in heals:
		healed += int(h["amount"])
	_check(absf(float(healed) - 100000.0 * float(_base["statuses"]["regen"]["heal_pct_per_second"])) <= 1.0, "regen heals %d per second" % healed)
	sim.apply_status(en, "burn", 2.0, u.id, "flame_dash")
	evs.clear()
	var draw0: float = float(sim.get_side_state("player")["draw_progress"])
	_step_seconds(sim, 1.0, evs)
	var burns := _find(evs, "damage", {"target_id": en.id, "status": "burn", "source_id": u.id, "move_id": ""})
	var burned := 0
	for d in burns:
		burned += int(d["amount"])
	_check(absf(float(burned) - 100000.0 * float(_base["statuses"]["burn"]["damage_pct_per_second"])) <= 1.0, "burn deals %d per second" % burned)
	_check(is_equal_approx(float(sim.get_side_state("player")["draw_progress"]), draw0), "quiet: burn uses the normal draw formula (ratio 0 here)")
	# 换下清空状态
	sim.apply_status(u, "atk_up", 5.0, "x")
	_check(_play(sim, "player", "swap"), "swap out")
	_check(u.statuses.is_empty(), "statuses cleared when benched")


func _test_taunt() -> void:
	var sim = _new_sim(16, _quiet)
	_settle(sim)
	_immortal(sim)
	_check(_play(sim, "opponent", "partner", {"unit_id": "opponent_1"}), "opponent partner")
	_settle_partner(sim, "opponent")
	var me = sim.get_active_unit("player")
	var o1 = sim.units["opponent_1"]
	var o0 = sim.units["opponent_0"]
	o1.position = o0.position + Vector2(120, 0)
	sim.apply_status(o1, "taunt", 4.0, o1.id, "shell_guard")
	var targeted := false
	for i in 45:
		sim.step()
		_drain(sim)
		if me.target_id == o1.id:
			targeted = true
			break
	_check(targeted, "enemy AI switches to the taunting unit")
	_check(sim.is_taunting(o1), "is_taunting")


func _test_support_skills() -> void:
	var sim = _new_sim(17, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["bulbasaur", "pikachu", "squirtle"])
	_settle(sim)
	var bb = sim.get_active_unit("player")
	_check(bb.move_ids.has("synthesis"), "setup: synthesis")
	bb.hp = int(bb.max_hp * 0.4)
	var evs: Array = []
	_step_seconds(sim, 2.0, evs)
	var su := _find(evs, "skill_used", {"unit_id": bb.id, "move_id": "synthesis", "kind": "heal"})
	_check(su.size() >= 1, "synthesis used at low HP")
	_check(_find(evs, "heal", {"unit_id": bb.id, "source_id": bb.id, "move_id": "synthesis"}).size() >= 1, "heal event with source_id / move_id")
	_check(_find(evs, "attack_started", {"move_id": "synthesis"}).is_empty(), "utility skills use skill_used, not attack_started")
	# aed646d：妙蛙草（阶段 2）把 synthesis 槽换成寄生种子，青草场地改到妙蛙花（阶段 3）
	var cd_before: float = float(bb.move_cooldowns.get("synthesis", 0.0))
	sim.evolve_unit(bb)
	_check(bb.move_ids.has("curated_leech_seed") and not bb.move_ids.has("synthesis"), "stage 2 move override (synthesis -> leech seed)")
	_check(is_equal_approx(float(bb.move_cooldowns.get("curated_leech_seed", -1.0)), cd_before), "overridden move inherits the slot cooldown (no free reset)")
	sim.evolve_unit(bb)
	_check(bb.move_ids.has("grassy_terrain") and not bb.move_ids.has("curated_leech_seed"), "stage 3 move override (leech seed -> grassy terrain)")
	_check(is_equal_approx(float(bb.move_cooldowns.get("grassy_terrain", -1.0)), cd_before), "stage 3 override keeps the slot cooldown too")
	bb.move_cooldowns["grassy_terrain"] = 0.0
	var en = sim.get_active_unit("opponent")
	en.position = bb.position + Vector2(0, -150)
	evs.clear()
	_step_seconds(sim, 3.0, evs)
	_check(_find(evs, "skill_used", {"unit_id": bb.id, "move_id": "grassy_terrain", "kind": "field"}).size() == 1, "field skill used when engaged")
	var tc := _find(evs, "terrain_changed", {"terrain": "grass", "by_side": "player", "by_unit": bb.id})
	_check(tc.size() == 1 and sim.terrain == "grass", "terrain_changed by_unit")


func _test_partner_skills() -> void:
	# volley：皮卡丘伙伴
	var sim = _new_sim(18, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["squirtle", "pikachu", "bulbasaur"])
	_settle(sim)
	_immortal(sim)
	var evs: Array = []
	_check(_play(sim, "player", "partner", {"unit_id": "player_1"}), "pikachu partner")
	_step_seconds(sim, float(_base["cards"]["partner"]["duration"]), evs)
	# v7：皮卡丘的伙伴技能由个性层换成 canon 招式（仍是 volley），按单位当前的伙伴技能 id 检查
	var volley_id: String = sim.units["player_1"].partner_skill_id
	_check(String(sim.config.move(volley_id).get("kind", "")) == "volley", "pikachu partner skill is a volley (%s)" % volley_id)
	var used := _find(evs, "partner_skill_used", {"unit_id": "player_1", "move_id": volley_id})
	if _check(used.size() == 1, "volley used once"):
		var tick_used: int = int(used[0]["tick"])
		var launched: Array = []
		for ev in _find(evs, "projectile_launched", {"unit_id": "player_1", "move_id": volley_id}):
			launched.append(ev)
		_check(launched.size() == int(sim.config.move(volley_id)["count"]), "volley launches count projectiles (%d)" % launched.size())
		_check(int(launched[0]["tick"]) > tick_used, "after windup")
	# guard：杰尼龟伙伴给主战护盾并嘲讽
	var sim2 = _new_sim(19, _quiet)
	_settle(sim2)
	_immortal(sim2)
	# 主战满血：护卫在"再出一次普通行动就赶不上"时出手，退场前一定结算（unit_ai._guard_last_chance）
	evs.clear()
	_check(_play(sim2, "player", "partner", {"unit_id": "player_1"}), "squirtle partner")
	_step_seconds(sim2, float(_base["cards"]["partner"]["duration"]), evs)
	_check(_find(evs, "partner_skill_used", {"unit_id": "player_1", "move_id": "shell_guard"}).size() == 1, "guard used once")
	# v5：伙伴护盾有效量 × cards.partner.support_mult
	var guard_red: float = float(_base["moves"]["shell_guard"]["shield_reduction"]) * float(_base["cards"]["partner"]["support_mult"])
	# 883d78b：伙伴入场时的支援效果（杰尼龟 tidal_guard）另给一层护盾，这里只看护卫技能那一层
	var shields: Array = []
	for sh in _find(evs, "shield_applied", {"unit_id": "player_0"}):
		if is_equal_approx(float(sh["reduction"]), guard_red):
			shields.append(sh)
	_check(shields.size() == 1, "guard shields the main (x support_mult)")
	_check(_find(evs, "partner_support_triggered", {"unit_id": "player_1"}).size() == 1, "entry support effect fires once")
	_check(_find(evs, "status_applied", {"unit_id": "player_1", "status": "taunt"}).size() == 1, "guard taunts")
	# heal：妙蛙种子伙伴治疗低血主战
	var sim3 = _new_sim(20, _quiet)
	_settle(sim3)
	_immortal(sim3)
	var me = sim3.get_active_unit("player")
	me.hp = int(me.max_hp * 0.4)
	evs.clear()
	_check(_play(sim3, "player", "partner", {"unit_id": "player_2"}), "bulbasaur partner")
	_step_seconds(sim3, 4.0, evs)
	_check(_find(evs, "partner_skill_used", {"unit_id": "player_2", "move_id": "heal_pulse"}).size() == 1, "heal partner skill used")
	_check(_find(evs, "heal", {"unit_id": me.id, "source_id": "player_2", "move_id": "heal_pulse"}).size() == 1, "partner heals the main")
	# dash：小火龙伙伴（对手方）突进命中并灼伤
	var sim4 = _new_sim(21, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["opponent"] = ["squirtle", "charmander", "bulbasaur"])
	_settle(sim4)
	_immortal(sim4)
	evs.clear()
	_check(_play(sim4, "opponent", "partner", {"unit_id": "opponent_1"}), "charmander partner")
	_step_seconds(sim4, float(_base["cards"]["partner"]["duration"]), evs)
	_check(_find(evs, "partner_skill_used", {"unit_id": "opponent_1", "move_id": "flame_dash"}).size() == 1, "dash used once")
	var hit := _find(evs, "damage", {"source_id": "opponent_1", "move_id": "flame_dash"})
	_check(hit.size() == 1, "dash lands a hit")
	if hit.size() == 1:
		_check(_find(evs, "status_applied", {"unit_id": String(hit[0]["target_id"]), "status": "burn", "source_id": "opponent_1"}).size() == 1, "dash applies burn")


# ---------------------------------------------------------------- 木桶

func _barrel_cfg(d: Dictionary) -> void:
	_quiet(d)
	var b: Dictionary = d["barrels"]
	b["interval"] = 2.0
	b["warning"] = 0.5


func _test_barrel_spawn() -> void:
	var sim = _new_sim(22, _barrel_cfg)
	var bc: Dictionary = _base["barrels"]
	var evs: Array = []
	var max_seen := 0
	for i in int(2.6 * float(sim.tick_rate)):
		sim.step()
		evs.append_array(_drain(sim))
		max_seen = maxi(max_seen, sim.barrels.size())
	var warn := _find(evs, "barrel_warning")
	if not _check(warn.size() == 1, "one barrel_warning after interval"):
		return
	_check(absf(float(warn[0]["time"]) - 2.0) < 0.05 and is_equal_approx(float(warn[0]["land_in"]), 0.5), "warning at interval, land_in from config")
	var pos: Vector2 = warn[0]["position"]
	var margin: float = float(bc["spawn_margin"])
	_check(pos.x >= margin and pos.y >= margin and pos.x <= 480.0 - margin and pos.y <= 576.0 - margin, "inside spawn margin")
	for side in ["player", "opponent"]:
		_check(pos.distance_to(sim.arena.spawn_point(side)) >= float(bc["avoid_spawn_radius"]), "away from %s spawn" % side)
	var landed := _find(evs, "barrel_landed")
	_check(landed.size() == 1 and absf(float(landed[0]["time"]) - float(warn[0]["time"]) - 0.5) < 0.05 and int(landed[0]["hp"]) == int(bc["hp"]), "lands after warning")
	_check(max_seen <= int(bc["max_active"]), "max_active respected")
	_check(sim.barrels.size() == 1 and String(sim.barrels[0]["state"]) == "landed", "barrel landed in state")
	# 不参与移动碰撞：单位可以直接走过木桶位置
	var u = sim.get_active_unit("player")
	_check(sim.arena.resolve_move(u.position, Vector2(sim.barrels[0]["position"]), u.radius).distance_to(Vector2(sim.barrels[0]["position"])) < 0.01, "barrels do not block movement")


func _inject_barrel(sim, pos: Vector2, hp: int = -1) -> Dictionary:
	var h: int = hp if hp > 0 else int(_base["barrels"]["hp"])
	var b := {"id": "barrel_77", "position": pos, "hp": h, "max_hp": h, "state": "landed", "time_left": 0.0}
	sim.barrels.append(b)
	return b


func _test_barrel_normal() -> void:
	var sim = _new_sim(23, _quiet)
	_settle(sim)
	var me = sim.get_active_unit("player")
	var b := _inject_barrel(sim, Vector2(240, 300))
	me.position = Vector2(240, 300 + me.radius + sim.barrel_radius() + 10.0)
	var melee := ""
	for m in me.move_ids:
		if String(_base["moves"][m]["kind"]) == "melee":
			melee = m
	var draw0: float = float(sim.get_side_state("player")["draw_progress"])
	var balls0: float = float(sim.get_side_state("player")["pokeball_progress"])
	var evs: Array = []
	var hits := 0
	while not sim.barrels.is_empty() and hits < 40:
		me.current_move_id = melee
		me.target_id = String(b["id"])
		sim.resolve_attack(me)
		me.current_move_id = ""
		evs.append_array(_drain(sim))
		hits += 1
	var dmg := _find(evs, "barrel_damaged", {"barrel_id": "barrel_77", "source_id": me.id, "side": "player"})
	_check(dmg.size() == hits and hits > 1, "each melee hit damages the barrel (%d hits)" % hits)
	_check(int(dmg[0]["amount"]) == sim.barrel_damage(me, melee), "barrel damage formula")
	var br := _find(evs, "barrel_broken", {"barrel_id": "barrel_77", "side": "player"})
	if _check(br.size() == 1, "barrel broken by normal attack"):
		var kind := String(br[0]["reward_kind"])
		var amt: float = float(br[0]["amount"])
		_check(is_equal_approx(amt, float(_base["barrels"]["reward"]["amount"])), "reward amount from config")
		var st: Dictionary = sim.get_side_state("player")
		# 8567ac4（docs/v8_fixed_actions.md）：木桶奖励恒为精灵球进度，不再有抽牌奖励
		_check(kind == "pokeball", "reward kind is pokeball (%s)" % kind)
		_check(absf(float(st["pokeball_progress"]) - balls0 - amt) < 0.0001 and is_equal_approx(float(st["draw_progress"]), draw0), "pokeball progress reward; barrel hits gave no draw progress")
	_check(_find(evs, "damage").is_empty(), "no unit damage events for barrel hits")
	# 8567ac4：奖励种类不再随机（不消耗 sim.rng），任何种子都只给精灵球进度
	var kinds := {}
	for s in range(30, 45):
		var s2 = _new_sim(s, _quiet)
		_settle(s2)
		var m2 = s2.get_active_unit("player")
		var b2 := _inject_barrel(s2, Vector2(240, 300), 1)
		m2.position = Vector2(240, 340)
		m2.current_move_id = melee
		m2.target_id = String(b2["id"])
		s2.resolve_attack(m2)
		for ev in _find(_drain(s2), "barrel_broken"):
			kinds[String(ev["reward_kind"])] = true
	_check(kinds.keys() == ["pokeball"], "only pokeball rewards across seeds (%s)" % str(kinds.keys()))


func _test_barrel_signature() -> void:
	var sim = _new_sim(24, _quiet)
	_settle(sim)
	var me = sim.get_active_unit("player")
	# #25（ffe0639）：手动绝招需要最终形态
	sim.evolve_unit(me)
	_drain(sim)
	me.position = Vector2(240, 420)
	var b := _inject_barrel(sim, Vector2(240, 300))
	_set_balls(sim, "player", 5)
	_check(sim.barrel_damage(me, me.signature_move_id) >= int(b["hp"]), "signature breaks a full barrel in one hit (%d)" % sim.barrel_damage(me, me.signature_move_id))
	var sig := _ready_signature(sim, me)
	_check(sim.play_card("player", sig, {"point": Vector2(240, 300)}), "manual signature at barrel")
	var evs: Array = []
	_step_seconds(sim, float(_base["moves"][me.signature_move_id]["windup"]) + 0.2, evs)
	_check(_find(evs, "barrel_damaged", {"barrel_id": "barrel_77", "source_id": me.id}).size() == 1, "signature damages barrel")
	_check(_find(evs, "barrel_broken", {"barrel_id": "barrel_77", "side": "player"}).size() == 1 and sim.barrels.is_empty(), "signature breaks barrel")


# ---------------------------------------------------------------- 固定操作（原抽牌资格与废牌）

# 8567ac4（docs/v8_fixed_actions.md）起四个操作常驻：不再抽牌、不再回收废牌（card_drawn / card_recycled 不再发出），
# 暂时或永久打不出的操作只置灰（can_play_card 给出原因），draw_progress 兼容字段恒为 0。
const FIXED_KINDS := ["swap", "shield", "partner", "evolve"]


func _fixed_ids(sim, side: String) -> Array:
	var out: Array = []
	for c in sim.get_hand(side):
		if String(c["kind"]) != "signature":
			out.append(String(c["card_id"]))
	return out


func _test_draw_rules() -> void:
	# 全队最终阶段：进化操作留在原位、置灰 max_stage，不回收、不返还进度
	var sim = _new_sim(25, _quiet)
	_settle(sim)
	var ev := _give(sim, "player", "evolve")
	_check(ev == "player_evolve", "evolve is the persistent fixed action")
	for uid in sim.teams["player"]:
		var u = sim.units[uid]
		while not u.is_final_stage():
			sim.evolve_unit(u)
	_drain(sim)
	var evs: Array = []
	_step_seconds(sim, 1.0, evs)
	_check(_find(evs, "card_recycled").is_empty() and _find(evs, "card_drawn").is_empty(), "no recycle / draw when team fully evolved")
	_check(not sim.rules.find_card("player", ev).is_empty() and String(sim.can_play_card("player", ev, {})["reason"]) == "max_stage", "evolve stays, greyed with max_stage")
	_check(is_zero_approx(float(sim.get_side_state("player")["draw_progress"])), "draw progress stays 0")
	# 只有在场主战进化满、队友未满：evolve 暂时不可用但不回收
	var simb = _new_sim(26, _quiet)
	_settle(simb)
	var evb := _give(simb, "player", "evolve")
	var pk = simb.get_active_unit("player")
	simb.evolve_unit(pk)
	_step_seconds(simb, 0.2)
	_check(not simb.rules.find_card("player", evb).is_empty() and String(simb.can_play_card("player", evb, {})["reason"]) == "max_stage", "temporarily unusable evolve stays in hand")
	# 伙伴是唯一后备且已在场：伙伴操作保留、置灰 partner_active
	var sim2 = _new_sim(27, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["pikachu", "squirtle"])
	_settle(sim2)
	_check(_play(sim2, "player", "partner", {"unit_id": "player_1"}), "summon only reserve")
	var keep := _give(sim2, "player", "partner")
	_step_seconds(sim2, 0.2)
	_check(not sim2.rules.find_card("player", keep).is_empty() and String(sim2.can_play_card("player", keep, {})["reason"]) == "partner_active", "partner action kept while the reserve is out as partner")
	# 无存活后备：换人 / 伙伴都保留，置灰 no_bench
	var sim3 = _new_sim(28, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["pikachu", "squirtle"])
	_settle(sim3)
	var sw := _give(sim3, "player", "swap")
	var pc := _give(sim3, "player", "partner")
	sim3.units["player_1"].hp = 0
	sim3.units["player_1"].state = "fainted"
	_drain(sim3)
	sim3.step()
	evs = _drain(sim3)
	_check(sw == "player_swap" and pc == "player_partner" and _find(evs, "card_recycled").is_empty(), "no recycle without reserve")
	_check(not sim3.rules.find_card("player", sw).is_empty() and not sim3.rules.find_card("player", pc).is_empty(), "swap and partner stay in their slots")
	_check(String(sim3.can_play_card("player", sw, {})["reason"]) == "no_bench" and String(sim3.can_play_card("player", pc, {})["reason"]) == "no_bench", "swap / partner greyed with no_bench")
	# 伙伴在场时也不抽牌：手牌始终是四个固定操作
	var sim4 = _new_sim(29, _quiet)
	_settle(sim4)
	_check(_play(sim4, "player", "partner", {"unit_id": "player_1"}), "partner active")
	evs.clear()
	_step_seconds(sim4, 3.0, evs)
	_check(_find(evs, "card_drawn").is_empty() and _fixed_ids(sim4, "player") == ["player_swap", "player_shield", "player_partner", "player_evolve"], "no draws; hand is the four fixed actions")
	# 初始手牌：单只宝可梦也拿到四个固定操作，伙伴 / 换人置灰
	for s in [1, 2, 3, 4, 5]:
		var solo = _new_sim(s, func(d: Dictionary) -> void:
			d["teams"]["player"] = ["pikachu"])
		var kinds: Array = []
		for c in solo.get_hand("player"):
			kinds.append(String(c["kind"]))
		_check(kinds == FIXED_KINDS and String(solo.get_hand("player")[0]["card_id"]) == "player_swap", "solo start hand is the four fixed actions (seed %d: %s)" % [s, str(kinds)])
		_set_balls(solo, "player", 5)
		_check(String(solo.can_play_card("player", "player_partner", {})["reason"]) == "no_bench", "solo partner greyed (seed %d)" % s)


func _test_v3_rejects() -> void:
	# max_stage / unit_busy（evolve）
	var sim = _new_sim(30, _quiet)
	_set_balls(sim, "player", 5)
	var ev := _give(sim, "player", "evolve")
	_check(sim.get_active_unit("player").state == "entering", "setup: entering")
	_expect_reject(sim, "player", ev, {}, "unit_busy")
	_settle(sim)
	var me = sim.get_active_unit("player")
	# #25（ffe0639）：未满级不能手动放绝招；用内部入口让未满级单位进入引导（与 AI / 个性层释放同一路径），
	# 只为覆盖 evolve 的 unit_busy 分支（满级后 evolve 先报 max_stage）
	sim.start_signature(me, me.signature_move_id, sim.get_active_unit("opponent").position)
	_check(me.state == "channeling" and not me.is_final_stage(), "channeling")
	_expect_reject(sim, "player", ev, {}, "unit_busy")
	_step_seconds(sim, 2.0)
	sim.evolve_unit(me)
	_expect_reject(sim, "player", ev, {"unit_id": me.id}, "max_stage")
	# partner_active / partner_cooldown / no_bench / invalid_target
	var sim2 = _new_sim(31, _quiet)
	_settle(sim2)
	_immortal(sim2)
	_check(_play(sim2, "player", "partner", {"unit_id": "player_2"}), "summon")
	_set_balls(sim2, "player", 5)
	var pc := _give(sim2, "player", "partner")
	_expect_reject(sim2, "player", pc, {}, "partner_active")
	_step_seconds(sim2, float(_base["cards"]["partner"]["duration"]) + 0.2)
	_expect_reject(sim2, "player", pc, {"unit_id": "player_2"}, "partner_cooldown")
	_expect_reject(sim2, "player", pc, {"unit_id": "player_0"}, "invalid_target")
	var solo = _new_sim(32, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["pikachu"])
	_settle(solo)
	_set_balls(solo, "player", 5)
	var pc2 := _give(solo, "player", "partner")
	_expect_reject(solo, "player", pc2, {}, "no_bench")
	# 对战结束
	var over = _new_sim(33, func(d: Dictionary) -> void:
		_quiet(d)
		(d["sim"] as Dictionary)["match_time_limit"] = 1.0)
	var pc3 := _give(over, "player", "partner")
	var ev3 := _give(over, "player", "evolve")
	_step_seconds(over, 1.2)
	_expect_reject(over, "player", pc3, {}, "battle_over")
	_expect_reject(over, "player", ev3, {}, "battle_over")


# ---------------------------------------------------------------- 战术 AI

func _test_tactics_v3() -> void:
	var kinds := {}
	var auto := 0
	var rejected := 0
	for s in [41, 42, 43]:
		var sim = _new_sim(s, func(d: Dictionary) -> void:
			(d["resources"]["pokeballs"] as Dictionary)["start"] = 5, true)
		sim.set_tactics_enabled("player", true)
		while not sim.is_over and sim.elapsed < 150.0:
			sim.step()
			for ev in _drain(sim):
				if String(ev["type"]) == "card_played":
					kinds[String(ev["kind"])] = true
					if bool(ev["auto"]):
						auto += 1
				elif String(ev["type"]) == "card_rejected":
					rejected += 1
	for k in ["partner", "evolve", "signature", "shield"]:
		_check(kinds.has(k), "tactics plays %s (%s)" % [k, str(kinds.keys())])
	_check(rejected == 0, "tactics never triggers card_rejected")
	print("  tactics kinds %s, auto signatures %d" % [str(kinds.keys()), auto])
	# 满级时把单目标绝招留给自动释放
	var sim2 = _new_sim(44, _quiet, true)
	_settle(sim2)
	_immortal(sim2)
	sim2.rules.sides["opponent"]["hand"] = []
	var o = sim2.get_active_unit("opponent")
	while not o.is_final_stage():
		sim2.evolve_unit(o)
	o.position = Vector2(240, 200)
	sim2.get_active_unit("player").position = Vector2(240, 330)
	_set_balls(sim2, "opponent", 5)
	var osig := _ready_signature(sim2, o)
	var evs: Array = []
	_step_seconds(sim2, float(_base["cards"]["signature"]["manual_priority_window"]) + 2.0, evs)
	var cp := _find(evs, "card_played", {"card_id": osig})
	_check(cp.size() == 1 and bool(cp[0]["auto"]), "final-stage single target: tactics leaves it to auto")
	# 未满级时战术 AI 手动打出
	var sim3 = _new_sim(45, _quiet, true)
	_settle(sim3)
	sim3.rules.sides["opponent"]["hand"] = []
	var o3 = sim3.get_active_unit("opponent")
	o3.position = Vector2(240, 200)
	sim3.get_active_unit("player").position = Vector2(240, 330)
	_set_balls(sim3, "opponent", 5)
	var osig3 := _ready_signature(sim3, o3)
	evs.clear()
	_step_seconds(sim3, 1.0, evs)
	# #25（ffe0639）：未满级没有绝招牌，战术 AI 也就不会出绝招
	_check(osig3 == "" and _find(evs, "card_played", {"side": "opponent", "kind": "signature"}).is_empty(), "no ultimate card or play before final stage")


# 伙伴的行为覆盖使用明确可用的资源/目标，不以混合 bot 对局里随机剩下多少球为门禁。
func _test_tactics_partner_both_seats() -> void:
	var sim = _new_sim(481, func(d: Dictionary) -> void:
		_quiet(d)
		d["teams"]["player"] = ["snorlax", "squirtle", "pikachu"]
		d["teams"]["opponent"] = ["snorlax", "squirtle", "pikachu"])
	_settle(sim)
	for side in ["player", "opponent"]:
		var main = sim.get_active_unit(side)
		main.position = Vector2(240, 340 if side == "player" else 200)
		_set_balls(sim, side, 5)
	sim.drain_events()
	for side in ["player", "opponent"]:
		var tactics := TacticsAI.new(side)
		_check(tactics.decide(sim), "%s tactics chooses an available action" % side)
		_check(sim.get_partner_unit(side) != null, "%s summons its partner when engaged with sufficient resources" % side)
	var events: Array = _drain(sim)
	for side in ["player", "opponent"]:
		_check(_find(events, "card_played", {"side": side, "kind": "partner"}).size() == 1, "%s partner passes the real card validation" % side)
	_check(_find(events, "card_rejected").is_empty(), "partner coverage produces no rejected input")


# ---------------------------------------------------------------- 快照

func _approx(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_VECTOR2 or typeof(b) == TYPE_VECTOR2:
		return Vector2(a).distance_to(Vector2(b)) < 0.01
	if typeof(a) == TYPE_FLOAT or typeof(b) == TYPE_FLOAT:
		return absf(float(a) - float(b)) < 0.0001
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in a:
			if not (b as Dictionary).has(k) or not _approx(a[k], b[k]):
				return false
		return true
	return a == b


func _snapshot_compare(sim, label: String) -> void:
	for viewer in ["player", "opponent", ""]:
		var lab := "%s/%s" % [label, viewer if viewer != "" else "spectator"]
		var snap: Dictionary = sim.snapshot(viewer)
		var text: String = Serde.to_json(snap)
		if viewer != "":
			var rival: String = sim.other_side(viewer)
			_check(not text.contains("\"%s_c" % rival), "%s rival cards not in snapshot" % lab)
		var back: Variant = Serde.from_json(text)
		if not _check(back is Dictionary, "%s serde roundtrip" % lab):
			continue
		var mirror = BattleSim.new(_cfg(), 999)
		mirror.load_snapshot(back as Dictionary)
		_check(mirror.drain_events().is_empty(), "%s mirror has no stale events" % lab)
		_check(var_to_str(mirror.partner) == var_to_str(sim.partner) and var_to_str(mirror.active) == var_to_str(sim.active), "%s active / partner" % lab)
		_check(mirror.barrels.size() == sim.barrels.size(), "%s barrels" % lab)
		for i in mini(mirror.barrels.size(), sim.barrels.size()):
			for f in sim.barrels[i]:
				_check(_approx(sim.barrels[i][f], mirror.barrels[i].get(f)), "%s barrel %d.%s" % [lab, i, f])
		for uid in sim.units:
			var a = sim.units[uid]
			var b = mirror.units.get(uid)
			if not _check(b != null, "%s unit %s" % [lab, uid]):
				continue
			for f in SNAPSHOT_UNIT_FIELDS:
				if not _approx(a.get(f), b.get(f)):
					_check(false, "%s unit %s.%s %s != %s" % [lab, uid, f, str(b.get(f)), str(a.get(f))])
			_check(var_to_str(b.move_ids) == var_to_str(a.move_ids) and b.signature_move_id == a.signature_move_id and b.partner_skill_id == a.partner_skill_id and b.attack == a.attack and b.defense == a.defense, "%s unit %s stage-derived fields" % [lab, uid])
		for side in ["player", "opponent"]:
			var sa: Dictionary = sim.get_side_state(side)
			var sb: Dictionary = mirror.get_side_state(side)
			for k in sa:
				_check(_approx(sa[k], sb.get(k)), "%s side %s.%s" % [lab, side, k])
		if viewer == "":
			continue
		_check(var_to_str(mirror.get_hand(viewer)) == var_to_str(sim.get_hand(viewer)), "%s viewer hand" % lab)
		var targets: Array = [{}, {"point": Vector2(240, 288)}]
		for uid in sim.units:
			targets.append({"unit_id": uid})
		var ids: Array = ["player_c999"]
		for c in sim.get_hand(viewer):
			ids.append(String(c["card_id"]))
		for cid in ids:
			for t in targets:
				var ra: Dictionary = sim.can_play_card(viewer, cid, t)
				var rb: Dictionary = mirror.can_play_card(viewer, cid, t)
				if var_to_str(ra) != var_to_str(rb):
					_check(false, "%s can_play_card(%s, %s) %s vs %s" % [lab, cid, var_to_str(t), var_to_str(rb), var_to_str(ra)])
		for side in ["player", "opponent"]:
			_check(var_to_str(mirror.get_partner_targets(side)) == var_to_str(sim.get_partner_targets(side)), "%s partner targets %s" % [lab, side])


func _test_snapshot_v3() -> void:
	# 木桶快照独立于对局中 AI 的出招和走位。
	var barrel_sim = _new_sim(46, _quiet)
	var barrel := _inject_barrel(barrel_sim, Vector2(240, 300))
	barrel_sim.damage_barrel(barrel, 1, barrel_sim.get_active_unit("player"))
	_check(int(barrel["hp"]) < int(barrel["max_hp"]), "captured damaged barrel state")
	_snapshot_compare(barrel_sim, "barrel")

	var sim = _new_sim(46, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5, true)
	sim.set_tactics_enabled("player", true)
	var got := {"partner": false, "status": false, "evolved": false, "cooldown": false}
	while not sim.is_over and sim.elapsed < 175.0:
		sim.step()
		_drain(sim)
		if not got["partner"] and (String(sim.partner["player"]) != "" or String(sim.partner["opponent"]) != ""):
			var p = sim.get_partner_unit("player") if String(sim.partner["player"]) != "" else sim.get_partner_unit("opponent")
			if p.state != "entering":
				got["partner"] = true
				_snapshot_compare(sim, "partner")
		if not got["status"]:
			for u in sim.all_on_field_units():
				if not u.statuses.is_empty():
					got["status"] = true
					_snapshot_compare(sim, "status")
					break
		if not got["evolved"]:
			for uid in sim.units:
				if sim.units[uid].evolution_stage >= 2:
					got["evolved"] = true
					_snapshot_compare(sim, "evolved")
					break
		if not got["cooldown"]:
			for uid in sim.units:
				if sim.units[uid].partner_cooldown > 0.0:
					got["cooldown"] = true
					_snapshot_compare(sim, "recall_cooldown")
					break
	for k in got:
		_check(bool(got[k]), "captured %s state" % k)
	_snapshot_compare(sim, "end")


# ---------------------------------------------------------------- 整场：玩家 bot、重放、平衡

# 测试用玩家 bot（只用手牌，使用全部新牌）：被预警覆盖 → 护盾；低血 → 换人；进化；交战 → 伙伴；
# 绝招：仅最终形态解锁，有命中目标时手动释放；低血受压 → 护盾。
func _player_bot(sim) -> void:
	var side := "player"
	var u = sim.get_active_unit(side)
	if u == null or sim.is_over or not u.is_on_field():
		return
	var enemy = sim.get_active_unit("opponent")
	var hand: Array = sim.get_hand(side)
	var targeted := false
	for t in sim.telegraphs:
		if String(t["side"]) == "opponent" and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			targeted = true
	if targeted and not u.has_shield() and _bot_play(sim, hand, "shield", {}):
		return
	if u.hp_ratio() < BOT_SWAP_HP and u.state != "channeling":
		var best_id: String = TacticsAI.low_hp_swap_target(sim, side, u, enemy)
		if best_id != "" and _bot_play(sim, hand, "swap", {"unit_id": best_id}):
			return
	if u.state != "channeling" and enemy != null and enemy.is_alive() and sim.elapsed - float(_bot_mem.get("matchup_swap", -100.0)) >= 10.0:
		var sid: String = TacticsAI.matchup_swap_target(sim, side, u, enemy)
		if sid == "":
			sid = TacticsAI.evolve_swap_target(sim, side, u, enemy, hand)
		if sid != "" and _bot_play(sim, hand, "swap", {"unit_id": sid}):
			_bot_mem["matchup_swap"] = sim.elapsed
			return
	for c in hand:
		if String(c["kind"]) != "signature" or String(c["unit_id"]) != u.id:
			continue
		var aim: Dictionary = sim.best_signature_aim(u, String(c["move_id"]))
		if aim.is_empty() or int(aim["hits"]) <= 0:
			continue
		if _bot_play_card(sim, c, {"point": aim["point"]}):
			return
	if not u.is_final_stage() and u.hp_ratio() >= BOT_EVOLVE_MIN_HP and _bot_play(sim, hand, "evolve", {}):
		return
	if enemy != null and enemy.is_alive() and u.position.distance_to(enemy.position) < 300.0:
		var pid: String = TacticsAI.pick_partner(sim, side, u)
		if pid != "" and _bot_play(sim, hand, "partner", {"unit_id": pid}):
			return
	if u.hp_ratio() < 0.5 and not u.has_shield() and enemy != null and enemy.state == "attacking":
		_bot_play(sim, hand, "shield", {})


func _bot_play(sim, hand: Array, kind: String, target: Dictionary) -> bool:
	for c in hand:
		if String(c["kind"]) == kind and _bot_play_card(sim, c, target):
			return true
	return false


func _bot_play_card(sim, card: Dictionary, target: Dictionary) -> bool:
	if not bool(sim.can_play_card("player", String(card["card_id"]), target)["ok"]):
		return false
	return sim.play_card("player", String(card["card_id"]), target)


# 全部固定操作当前不可打（按缺省目标判断）。行动常驻后手牌恒为固定操作，不再有"满手"前提。
func _hand_stuck(sim, side: String) -> bool:
	for c in sim.get_hand(side):
		if String(c["kind"]) == "signature":
			continue
		var r: Dictionary = sim.can_play_card(side, String(c["card_id"]), {})
		var reason := String(r["reason"])
		if bool(r["ok"]) or reason == "insufficient_pokeballs":
			return false
	return true


func _play_match(rng_seed: int, draw_seeds: Dictionary = {}, mutate: Callable = Callable(), validate: bool = true) -> Dictionary:
	var sim = BattleSim.new(_cfg(mutate), rng_seed, draw_seeds)
	_bot_mem = {}
	var log: Array = []
	var dt: float = 1.0 / float(sim.tick_rate)
	var bot_every := maxi(1, int(round(BOT_INTERVAL * float(sim.tick_rate))))
	var st := {
		"cards": {"player": 0, "opponent": 0},
		"by_kind": {},
		"evolutions": 0,
		"partner_drawn": 0, "partner_played": 0, "partner_by_side": {"player": 0, "opponent": 0},
		"sig_auto": 0, "sig_manual": 0,
		"barrels_broken": 0, "barrel_rewards": {"draw": 0, "pokeball": 0}, "barrel_by_side": {"player": 0, "opponent": 0},
		"barrel_target_ticks": 0, "unit_ticks": 0,
		"stuck": {"player": 0.0, "opponent": 0.0},
		"proj": 0, "proj_hit": 0,
		"rejected": 0,
		"faints": 0,
	}
	var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
	while not sim.is_over and sim.elapsed < limit:
		if sim.tick % bot_every == 0:
			_player_bot(sim)
		sim.step()
		var evs: Array = _drain(sim) if validate else sim.drain_events()
		for ev in evs:
			log.append(var_to_str(ev))
			match String(ev["type"]):
				"card_played":
					st["cards"][String(ev["side"])] = int(st["cards"][String(ev["side"])]) + 1
					var k := String(ev["kind"])
					st["by_kind"][k] = int(st["by_kind"].get(k, 0)) + 1
					if k == "partner":
						st["partner_played"] = int(st["partner_played"]) + 1
						st["partner_by_side"][String(ev["side"])] = int(st["partner_by_side"][String(ev["side"])]) + 1
					elif k == "signature":
						if bool(ev["auto"]):
							st["sig_auto"] = int(st["sig_auto"]) + 1
						else:
							st["sig_manual"] = int(st["sig_manual"]) + 1
				"card_drawn":
					if String((ev["card"] as Dictionary)["kind"]) == "partner":
						st["partner_drawn"] = int(st["partner_drawn"]) + 1
				"card_rejected":
					st["rejected"] = int(st["rejected"]) + 1
				"evolved":
					st["evolutions"] = int(st["evolutions"]) + 1
				"barrel_broken":
					st["barrels_broken"] = int(st["barrels_broken"]) + 1
					st["barrel_rewards"][String(ev["reward_kind"])] = int(st["barrel_rewards"].get(String(ev["reward_kind"]), 0)) + 1
					st["barrel_by_side"][String(ev["side"])] = int(st["barrel_by_side"][String(ev["side"])]) + 1
				"projectile_launched":
					st["proj"] = int(st["proj"]) + 1
				"projectile_ended":
					if bool(ev["hit"]):
						st["proj_hit"] = int(st["proj_hit"]) + 1
					elif String(ev["reason"]) in ["cut", "clash", "split"]:
						# Accuracy samples shots that completed their path.
						st["proj"] = int(st["proj"]) - 1
				"unit_fainted":
					st["faints"] = int(st["faints"]) + 1
		for u in sim.all_on_field_units():
			st["unit_ticks"] = int(st["unit_ticks"]) + 1
			if u.target_id.begins_with("barrel_"):
				st["barrel_target_ticks"] = int(st["barrel_target_ticks"]) + 1
		if sim.tick % STUCK_SAMPLE_TICKS == 0:
			for side in ["player", "opponent"]:
				if _hand_stuck(sim, side):
					st["stuck"][side] = float(st["stuck"][side]) + dt * float(STUCK_SAMPLE_TICKS)
	var three_total := 0
	var three_final := 0
	for uid in sim.units:
		var u = sim.units[uid]
		if u.max_evolution_stage == 3:
			three_total += 1
			if u.evolution_stage == 3:
				three_final += 1
	st["three_total"] = three_total
	st["three_final"] = three_final
	st["sim"] = sim
	st["log"] = log
	st["time"] = sim.elapsed
	st["winner"] = sim.winner
	st["reason"] = sim.end_reason
	st["over"] = sim.is_over
	return st


func _test_replay() -> void:
	var seeds := {"player": 0x1234_5678_9abc, "opponent": -0x7777_0000_1111}
	var a := _play_match(7, seeds)
	var b := _play_match(7, seeds.duplicate())
	_check((a["log"] as Array).size() > 200, "match produced events")
	var same: bool = a["log"] == b["log"]
	if not same:
		var la: Array = a["log"]
		var lb: Array = b["log"]
		for i in mini(la.size(), lb.size()):
			if la[i] != lb[i]:
				printerr("first divergence at %d:\n  %s\n  %s" % [i, la[i], lb[i]])
				break
	_check(same, "same seed + same draw_seeds + same inputs -> identical event sequence")
	_check(var_to_str(a["sim"].snapshot("player")) == var_to_str(b["sim"].snapshot("player")), "identical final snapshot")
	var c := _play_match(7, {"player": 99, "opponent": -0x7777_0000_1111})
	# 8567ac4：固定操作后不再抽牌，抽牌流（draw_seeds）不再影响对局；公开流仍由主种子决定
	_check(c["log"] == a["log"], "different player draw seed no longer changes the match (no draws)")
	var d := _play_match(8, seeds)
	_check(d["log"] != a["log"], "different master seed -> different sequence")


func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var v := values.duplicate()
	v.sort()
	return float(v[v.size() / 2])


# 跑 n 个种子并打印统计；返回汇总供断言。座位固定（默认阵容：player 席 bot、opponent 席战术 AI），
# 不再交换两队：默认阵容偏向一方时要在这里暴露出来，而不是被换座抵消。
func _balance_report(n: int, validate: bool) -> Dictionary:
	var rows: Array = []
	for s in range(1, n + 1):
		rows.append(_play_match(s, {}, Callable(), validate))
	print("")
	print("BALANCE seed |  time winner   reason     | cards P/O | evo | 3-stage final | partner drawn/played | sig auto/manual | barrels (draw/ball) | stuck P/O s | unobstructed proj hit")
	var wins := {"player": 0, "opponent": 0, "draw": 0}
	var times: Array = []
	var tot := {"evo": 0, "three_total": 0, "three_final": 0, "p_drawn": 0, "p_played": 0, "p_player": 0, "p_opp": 0, "auto": 0, "manual": 0,
		"barrels": 0, "b_draw": 0, "b_ball": 0, "b_player": 0, "b_opp": 0, "stuck_p": 0.0, "stuck_o": 0.0, "proj": 0, "proj_hit": 0,
		"rejected": 0, "barrel_ticks": 0, "unit_ticks": 0, "time": 0.0, "faints": 0}
	var kinds := {}
	for i in rows.size():
		var r: Dictionary = rows[i]
		var cards: Dictionary = r["cards"]
		print("BALANCE %4d | %5.1f %-8s %-10s | %3d/%-3d  | %3d | %d/%d           | %2d/%-2d                | %2d/%-2d           | %d (%d/%d)           | %4.1f/%-4.1f | %d/%d" % [
			i + 1, r["time"], r["winner"], r["reason"], cards["player"], cards["opponent"], r["evolutions"], r["three_final"], r["three_total"],
			r["partner_drawn"], r["partner_played"], r["sig_auto"], r["sig_manual"], r["barrels_broken"], int(r["barrel_rewards"].get("draw", 0)),
			int(r["barrel_rewards"].get("pokeball", 0)), r["stuck"]["player"], r["stuck"]["opponent"], r["proj_hit"], r["proj"]])
		wins[String(r["winner"])] = int(wins[String(r["winner"])]) + 1
		times.append(float(r["time"]))
		tot["time"] = float(tot["time"]) + float(r["time"])
		tot["evo"] = int(tot["evo"]) + int(r["evolutions"])
		tot["three_total"] = int(tot["three_total"]) + int(r["three_total"])
		tot["three_final"] = int(tot["three_final"]) + int(r["three_final"])
		tot["p_drawn"] = int(tot["p_drawn"]) + int(r["partner_drawn"])
		tot["p_played"] = int(tot["p_played"]) + int(r["partner_played"])
		tot["p_player"] = int(tot["p_player"]) + int(r["partner_by_side"]["player"])
		tot["p_opp"] = int(tot["p_opp"]) + int(r["partner_by_side"]["opponent"])
		tot["auto"] = int(tot["auto"]) + int(r["sig_auto"])
		tot["manual"] = int(tot["manual"]) + int(r["sig_manual"])
		tot["barrels"] = int(tot["barrels"]) + int(r["barrels_broken"])
		tot["b_draw"] = int(tot["b_draw"]) + int(r["barrel_rewards"].get("draw", 0))
		tot["b_ball"] = int(tot["b_ball"]) + int(r["barrel_rewards"].get("pokeball", 0))
		tot["b_player"] = int(tot["b_player"]) + int(r["barrel_by_side"]["player"])
		tot["b_opp"] = int(tot["b_opp"]) + int(r["barrel_by_side"]["opponent"])
		tot["stuck_p"] = float(tot["stuck_p"]) + float(r["stuck"]["player"])
		tot["stuck_o"] = float(tot["stuck_o"]) + float(r["stuck"]["opponent"])
		tot["proj"] = int(tot["proj"]) + int(r["proj"])
		tot["proj_hit"] = int(tot["proj_hit"]) + int(r["proj_hit"])
		tot["rejected"] = int(tot["rejected"]) + int(r["rejected"])
		tot["barrel_ticks"] = int(tot["barrel_ticks"]) + int(r["barrel_target_ticks"])
		tot["unit_ticks"] = int(tot["unit_ticks"]) + int(r["unit_ticks"])
		tot["faints"] = int(tot["faints"]) + int(r["faints"])
		for k in r["by_kind"]:
			kinds[k] = int(kinds.get(k, 0)) + int(r["by_kind"][k])
	var sorted_times := times.duplicate()
	sorted_times.sort()
	var fn := float(maxi(1, rows.size()))
	var in_range := 0
	for t in times:
		if float(t) >= MATCH_MIN and float(t) <= MATCH_MAX + 0.5:
			in_range += 1
	var hit_rate: float = float(tot["proj_hit"]) / float(maxi(1, int(tot["proj"])))
	var sig_total: int = int(tot["auto"]) + int(tot["manual"])
	print("BALANCE summary (%d seeds): bot wins P/O/D = %d/%d/%d" % [rows.size(), wins["player"], wins["opponent"], wins["draw"]])
	print("BALANCE wins by seat (fixed default teams): player seat [%s] %d, opponent seat [%s] %d, draw %d" % [
		", ".join(_base["teams"]["player"]), wins["player"], ", ".join(_base["teams"]["opponent"]), wins["opponent"], wins["draw"]])
	print("BALANCE duration min/median/max = %.1f/%.1f/%.1f s, %d/%d in [%.0f, %.0f], knockouts %d" % [sorted_times[0], _median(times), sorted_times[-1], in_range, rows.size(), MATCH_MIN, MATCH_MAX, rows.size() - _count_time_limit(rows)])
	print("BALANCE evolutions per match = %.2f, three-stage final share = %.0f%% (%d/%d creatures)" % [float(tot["evo"]) / fn, 100.0 * float(tot["three_final"]) / float(maxi(1, int(tot["three_total"]))), tot["three_final"], tot["three_total"]])
	print("BALANCE partner cards drawn/played = %d/%d (usage %.0f%%), %.2f partners per match (player %d / opponent %d)" % [tot["p_drawn"], tot["p_played"], 100.0 * float(tot["p_played"]) / float(maxi(1, int(tot["p_drawn"]))), float(tot["p_played"]) / fn, tot["p_player"], tot["p_opp"]])
	print("BALANCE signatures auto/manual = %d/%d (auto %.0f%%)" % [tot["auto"], tot["manual"], 100.0 * float(tot["auto"]) / float(maxi(1, sig_total))])
	print("BALANCE barrels broken = %.2f per match (draw %d / pokeball %d; player %d / opponent %d), barrel-target share %.1f%% of unit time" % [float(tot["barrels"]) / fn, tot["b_draw"], tot["b_ball"], tot["b_player"], tot["b_opp"], 100.0 * float(tot["barrel_ticks"]) / float(maxi(1, int(tot["unit_ticks"])))])
	print("BALANCE hand stuck (full + nothing playable) P/O = %.1f/%.1f s per match (%.1f%%/%.1f%% of time)" % [float(tot["stuck_p"]) / fn, float(tot["stuck_o"]) / fn, 100.0 * float(tot["stuck_p"]) / float(tot["time"]), 100.0 * float(tot["stuck_o"]) / float(tot["time"])])
	print("BALANCE projectile hit rate = %.1f%% (%d/%d), faints per match %.2f, cards by kind %s" % [100.0 * hit_rate, tot["proj_hit"], tot["proj"], float(tot["faints"]) / fn, str(kinds)])
	print("")
	return {"rows": rows, "wins": wins, "times": times, "in_range": in_range, "hit_rate": hit_rate, "tot": tot, "kinds": kinds}


func _count_time_limit(rows: Array) -> int:
	var n := 0
	for r in rows:
		if String(r["reason"]) == "time_limit":
			n += 1
	return n


func _test_balance() -> void:
	var rep := _balance_report(BALANCE_SEEDS, true)
	var rows: Array = rep["rows"]
	var tot: Dictionary = rep["tot"]
	for r in rows:
		_check(bool(r["over"]), "every match ends")
	_check(int(tot["rejected"]) == 0, "no card_rejected from bot or tactics (%d)" % int(tot["rejected"]))
	var median: float = _median(rep["times"])
	_check(median >= MATCH_MIN and median <= MATCH_MAX, "median duration %.1f in [%.0f, %.0f]" % [median, MATCH_MIN, MATCH_MAX])
	_check(int(rep["in_range"]) >= rows.size() * 3 / 4, "most matches last 60-480 s (%d/%d)" % [int(rep["in_range"]), rows.size()])
	_check(_count_time_limit(rows) <= rows.size() / 2, "at least half end by knockout")
	_check(float(rep["hit_rate"]) >= HIT_RATE_MIN and float(rep["hit_rate"]) <= HIT_RATE_MAX, "projectile hit rate %.2f in [%.2f, %.2f]" % [float(rep["hit_rate"]), HIT_RATE_MIN, HIT_RATE_MAX])
	# 不同出牌策略的胜率只作观察；默认阵容公平性由下方同一战术 AI 的独立测试判定。
	_check(int(tot["evo"]) >= rows.size(), "evolution happens (%d)" % int(tot["evo"]))
	_check(int(tot["three_final"]) > 0, "three-stage creatures reach their final form sometimes")
	# 伙伴仍统计使用量；双席可出伙伴的断言在 tactics_partner_coverage_both_seats 中覆盖。
	_check(int(tot["auto"]) > 0 and int(tot["manual"]) > 0, "both auto and manual signatures occur (%d/%d)" % [int(tot["auto"]), int(tot["manual"])])
	_check(int(tot["barrels"]) >= rows.size(), "barrels get broken (%d)" % int(tot["barrels"]))
	_check(float(tot["barrel_ticks"]) / float(maxi(1, int(tot["unit_ticks"]))) < 0.15, "AI does not fixate on barrels")
	_check((float(tot["stuck_p"]) + float(tot["stuck_o"])) / (2.0 * float(tot["time"])) < 0.1, "hand rarely stuck")



# 默认 1v1 阵容本身要大致对等：两席都交给战术 AI、座位固定，只比阵容。
# 曾经 opponent 席（小火龙 / 杰尼龟 / 妙蛙种子）对 player 席（皮卡丘 / 杰尼龟 / 妙蛙种子）约 18:2——
# 皮卡丘队没有克制妙蛙花的属性（电 / 水 / 草都被草毒抵抗），妙蛙种子一进化就碾压。
func _test_default_teams_even() -> void:
	var wins := {"player": 0, "opponent": 0, "draw": 0}
	var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
	for s in range(1, BALANCE_SEEDS + 1):
		var sim = BattleSim.new(_cfg(), s)
		sim.set_tactics_enabled("player", true)
		sim.set_tactics_enabled("opponent", true)
		while not sim.is_over and sim.elapsed < limit:
			sim.step()
			sim.drain_events()
		wins[String(sim.winner)] = int(wins[String(sim.winner)]) + 1
	print("BALANCE AI vs AI wins by seat (fixed default teams): player seat [%s] %d, opponent seat [%s] %d, draw %d" % [
		", ".join(_base["teams"]["player"]), wins["player"], ", ".join(_base["teams"]["opponent"]), wins["opponent"], wins["draw"]])
	var need := int(ceil(TEAM_SEAT_MIN_SHARE * float(BALANCE_SEEDS)))
	_check(int(wins["player"]) >= need and int(wins["opponent"]) >= need, "default 1v1 teams are even with AI on both seats (P %d / O %d, need >= %d each)" % [int(wins["player"]), int(wins["opponent"]), need])

# signature_cancelled 的覆盖在 test_battle_cards.gd。
func _test_all_events_seen() -> void:
	for type in EVENT_FIELDS:
		if type in ["dash_started", "projectile_dodged", "dash_missed", "melee_missed", "melee_clash", "projectile_clash", "projectile_ricochet",
				"beam_clash", "projectile_split", "projectile_deflected", "projectile_cut", "attack_pattern_warning", "attack_pattern_resolved", "attack_pattern_cancelled",
				"melee_clash_beat", "beam_clash_surge", "battle_clash_resolved", "battle_clash_cancelled", "pressure_shot_bent",
				"skill_dodge_confirmed", "projectile_returning", "defense_transferred", "defense_gain", "flame_pounce_landed"]:
			continue # Covered by the attack pattern and melee fixtures.
		# signature_cancelled 在 test_battle_cards；v5 新事件在 test_battle_v5
		if type == "signature_cancelled" or type == "status_stacks_changed" or type == "protect_blocked":
			continue
		# status_no_effect 只在招式状态被属性免疫拒绝时出现，覆盖在 test_status_no_effect
		if type == "status_no_effect":
			continue
		# v7 个性 / 区域 / 击退 / 瞬移事件的覆盖在 test_identity_core 与 test_identity_a_ref（本套件的场景不一定触发）
		if type in ["identity_proc", "zone_spawned", "zone_expired", "knockback", "blink"]:
			continue
		# 8567ac4（docs/v8_fixed_actions.md）：不再抽牌 / 回收，这两个事件只为旧快照与契约保留，正常对局不会出现
		if type in ["card_drawn", "card_recycled"]:
			_check(not _seen_types.has(type), "retired event %s not emitted" % type)
			continue
		# 终极招式模式与场地事件的覆盖在 test_ultimate_patterns
		if type in ["ultimate_pattern_started", "ultimate_pulse", "ultimate_pattern_interrupted", "field_zone_started", "field_chain", "clone_intercept"]:
			continue
		_check(_seen_types.has(type), "event type %s observed" % type)
