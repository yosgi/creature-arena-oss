extends SceneTree

# 属性免疫反馈（status_no_effect）：godot --headless --path . -s res://tests/battle/test_status_no_effect.gd
# 寄生种子对草属性（妙蛙草 → 走路草 / 派拉斯）：
# - 核心：状态招式被属性免疫拒绝时恰好发一次 status_no_effect（字段齐全、不发 status_applied），非草属性目标照常种下且不发；
#   无 move_id / 个性伪招式 / 伤害招式附带状态 / 大招式施加不发；保护中的免疫目标照样发；同种子事件序列一致（确定性）。
#   防御性路径：AI 本身不会对免疫目标放这类招式，这里直接调结算入口。
# - 网络：Serde JSON 往返与服务端按席位过滤后字段不变，双方观察者都收到。
# - 画面：目标头顶出现"没有效果"飘字（中英文）；HUD 反馈行说明招式没有效果；音效映射到 status_no_effect。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const Serde := preload("res://scripts/net/serde.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const MOVE := "curated_leech_seed"
const FIELDS := ["unit_id", "side", "status", "source_id", "move_id"]

var failures: Array[String] = []
var checks := 0
var cfg


func _initialize() -> void:
	cfg = BattleConfig.load_default()
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_sim()
	_test_non_move_sources()
	_test_secondary_status()
	_test_protected_target()
	_test_determinism()
	_test_wire()
	await _test_view_hud_sound()
	Loc.set_locale("en")
	if failures.is_empty():
		print("PASS test_status_no_effect (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL ", f)
		printerr("%d / %d checks failed" % [failures.size(), checks])
		quit(1)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures.append(msg)


# 妙蛙草（第 2 阶段，带寄生种子）对指定家族；双方站定、种子方锁定目标，事件清空
func _duel(target_family: String, seed: int = 935):
	var sim = BattleSim.new(cfg, seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["bulbasaur"], "start_stage": 2},
		{"side": "opponent", "roster": [target_family], "start_stage": 1}]})
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	seeder.state = "idle"
	victim.state = "idle"
	victim.position = seeder.position + Vector2(120, 0)
	seeder.target_id = victim.id
	sim.drain_events()
	return sim


# 走招式结算入口（resolve_attack，含 cast 个性规则），与前摇结束时同一路径
func _cast_seed(sim) -> Array:
	var seeder = sim.get_active_unit("player")
	seeder.current_move_id = MOVE
	sim.resolve_attack(seeder)
	seeder.current_move_id = ""
	return sim.drain_events()


func _of(evs: Array, type: String) -> Array:
	var out: Array = []
	for ev in evs:
		if String((ev as Dictionary).get("type", "")) == type:
			out.append(ev)
	return out


func _test_sim() -> void:
	_check(not cfg.move(MOVE).is_empty() and String(cfg.move(MOVE).get("status", "")) == "seeded", "leech seed move present")
	for fam in ["oddish", "paras"]:
		var sim = _duel(fam)
		var seeder = sim.get_active_unit("player")
		var victim = sim.get_active_unit("opponent")
		var evs := _cast_seed(sim)
		var imm := _of(evs, "status_no_effect")
		_check(imm.size() == 1, "%s: exactly one status_no_effect (got %d)" % [fam, imm.size()])
		_check(_of(evs, "status_applied").is_empty() and not victim.has_status("seeded"), "%s: not seeded" % fam)
		if imm.size() == 1:
			var e: Dictionary = imm[0]
			for f in FIELDS:
				_check(e.has(f), "%s: status_no_effect has %s" % [fam, f])
			_check(String(e["unit_id"]) == victim.id and String(e["side"]) == victim.side and String(e["status"]) == "seeded"
				and String(e["source_id"]) == seeder.id and String(e["move_id"]) == MOVE, "%s: status_no_effect fields (%s)" % [fam, str(e)])
			_check(typeof(e.get("time")) == TYPE_FLOAT and typeof(e.get("tick")) == TYPE_INT, "%s: time / tick stamped" % fam)
		# AI 仍不会把种子浪费在草属性上（PR #69 行为不变）
		_check(not sim._unit_ai._status_useful(sim, victim, "seeded", true), "%s: AI still skips grass targets" % fam)
	# 非草属性：照常种下，不发 status_no_effect
	var tested := 0
	for fam in ["charmander", "squirtle", "pidgey"]:
		var sim = _duel(fam)
		var victim = sim.get_active_unit("opponent")
		if victim.type == "grass" or victim.secondary_type == "grass":
			continue
		tested += 1
		var evs := _cast_seed(sim)
		_check(_of(evs, "status_no_effect").is_empty(), "%s: no status_no_effect on non-immune target" % fam)
		_check(_of(evs, "status_applied").size() == 1 and victim.has_status("seeded"), "%s: seeded normally" % fam)
		# 再次施加是刷新（status_applied refreshed），仍不发
		evs = _cast_seed(sim)
		_check(_of(evs, "status_no_effect").is_empty(), "%s: refresh does not emit status_no_effect" % fam)
	_check(tested == 3, "non-grass controls all ran (%d)" % tested)
	# 其他拒绝原因（未定义状态、倒地）不发 status_no_effect
	var sim2 = _duel("oddish")
	var v2 = sim2.get_active_unit("opponent")
	sim2.apply_status(v2, "no_such_status", 1.0, sim2.get_active_unit("player").id, MOVE)
	v2.hp = 0
	sim2.apply_status(v2, "seeded", 0.0, sim2.get_active_unit("player").id, MOVE)
	_check(_of(sim2.drain_events(), "status_no_effect").is_empty(), "other rejections stay silent")


# 不是来自真实招式的施加（区域脉冲 move_id 为空、个性伪招式）不发，避免周期性刷屏
func _test_non_move_sources() -> void:
	var sim = _duel("oddish")
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	_check(not sim.apply_status(victim, "seeded", 0.0, seeder.id, ""), "no move: still rejected")
	_check(not sim.apply_status(victim, "seeded", 0.0, seeder.id, BattleConfig.identity_move_id("bulbasaur", "leech_drain")), "identity pseudo move: still rejected")
	_check(_of(sim.drain_events(), "status_no_effect").is_empty(), "non-move sources emit no status_no_effect")


# 附带状态（伤害招式命中 / 大招脉冲）被免疫不发：以后给烧伤、冰冻等加 immune_types 时不会每次命中都飘"没有效果"
func _test_secondary_status() -> void:
	var cfg2 = BattleConfig.load_default()
	var moves: Dictionary = cfg2.data["moves"]
	var base: Dictionary = (moves[MOVE] as Dictionary).duplicate(true)
	base["kind"] = "projectile"
	base["power"] = 40
	base["status_chance"] = 1.0
	moves["test_seed_shot"] = base
	var sim = BattleSim.new(cfg2, 77, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["bulbasaur"], "start_stage": 2},
		{"side": "opponent", "roster": ["oddish"], "start_stage": 1}]})
	var seeder = sim.get_active_unit("player")
	var victim = sim.get_active_unit("opponent")
	seeder.state = "idle"
	victim.state = "idle"
	sim.drain_events()
	var dealt: int = sim.apply_hit(seeder, victim, "test_seed_shot")
	var evs: Array = sim.drain_events()
	_check(dealt > 0 and not _of(evs, "damage").is_empty(), "secondary: damaging hit landed")
	_check(not victim.has_status("seeded"), "secondary: still immune")
	_check(_of(evs, "status_no_effect").is_empty(), "secondary: damaging move's status roll emits no status_no_effect")
	# 大招脉冲 / 伤害招式 id 直接施加（ultimate_patterns 的 storm 脉冲同此路径）
	_check(float(cfg2.move(seeder.signature_move_id).get("power", 0.0)) > 0.0, "secondary: signature is damaging")
	sim.apply_status(victim, "seeded", 1.0, seeder.id, seeder.signature_move_id)
	_check(_of(sim.drain_events(), "status_no_effect").is_empty(), "secondary: ultimate-style application emits nothing")


# 属性免疫先于保护判断：保护中的草属性目标照样提示"没有效果"（保护语义不变，状态仍不生效）
func _test_protected_target() -> void:
	var sim = _duel("paras")
	var victim = sim.get_active_unit("opponent")
	_check(sim.apply_status(victim, "protect", 3.0, victim.id, ""), "protected: protect applied")
	sim.drain_events()
	var evs := _cast_seed(sim)
	_check(_of(evs, "status_no_effect").size() == 1 and _of(evs, "protect_blocked").is_empty(), "protected: immunity reported once, no protect_blocked")
	_check(not victim.has_status("seeded") and victim.has_status("protect"), "protected: not seeded, still protected")


func _test_determinism() -> void:
	var a := _cast_seed(_duel("paras", 4242))
	var b := _cast_seed(_duel("paras", 4242))
	_check(a == b and not _of(a, "status_no_effect").is_empty(), "same seed -> same status_no_effect events")


func _test_wire() -> void:
	var sim = _duel("oddish")
	var evs := _of(_cast_seed(sim), "status_no_effect")
	if evs.is_empty():
		_check(false, "wire: no event to serialise")
		return
	var ev: Dictionary = evs[0]
	var back: Variant = Serde.from_json(Serde.to_json(ev))
	_check(back is Dictionary, "wire: json round trip parses")
	if back is Dictionary:
		for f in FIELDS + ["type"]:
			_check(str((back as Dictionary).get(f, "")) == str(ev[f]), "wire: %s survives round trip" % f)
		_check(int((back as Dictionary)["tick"]) == int(ev["tick"]), "wire: tick survives round trip")
	# 公开事件：双方观察者都收到，字段不被删
	for viewer in ["player", "opponent"]:
		var out: Array = BattleRunner.filter_events([ev], viewer)
		_check(out.size() == 1 and (out[0] as Dictionary) == ev, "wire: %s receives status_no_effect unchanged" % viewer)


func _test_view_hud_sound() -> void:
	var sim = _duel("oddish")
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side("player")
	view.set_process(false)
	var hud = BattleHud.new()
	hud.size = Vector2(720, 1280)
	root.add_child(hud)
	await process_frame
	hud.setup(sim, "player")
	await process_frame
	var evs := _cast_seed(sim)
	var imm := _of(evs, "status_no_effect")
	if imm.is_empty():
		_check(false, "view: no event")
		return
	var ev: Dictionary = Serde.from_json(Serde.to_json(imm[0]))
	# 画面：目标头顶"没有效果"
	view._process(1.0 / 30.0)
	var before: int = view.floating_text_count()
	view.handle_event(ev)
	var texts: Array = view.get_floating_texts()
	_check(view.floating_text_count() == before + 1, "view: one floating text spawned")
	_check(texts.has(Loc.t("battle.fx.no_effect")) and Loc.t("battle.fx.no_effect") == "NO EFFECT", "view: NO EFFECT shown (%s)" % str(texts))
	Loc.set_locale("zh_CN")
	view._process(1.0 / 30.0)
	_check(view.get_floating_texts().has("没有效果"), "view: zh_CN text (%s)" % str(view.get_floating_texts()))
	Loc.set_locale("en")
	# 未知单位：不报错、不飘字
	var n: int = view.floating_text_count()
	view.handle_event({"type": "status_no_effect", "unit_id": "ghost_9", "side": "opponent", "status": "seeded", "source_id": "", "move_id": MOVE})
	_check(view.floating_text_count() == n, "view: unknown unit ignored")
	# HUD：本方施放 → 反馈行说明招式对对手没有效果
	hud.handle_event(ev)
	var victim = sim.get_active_unit("opponent")
	var expect := BattleText.t("battle.feed.rival_status_no_effect", {
		"move": BattleText.move_ref(MOVE, sim.config.data), "name": BattleText.unit_ref(victim, sim.config.data)})
	_check(hud.get_feedback_text() == expect, "hud: rival target line (got %s, expect %s)" % [hud.get_feedback_text(), expect])
	_check(hud.get_feedback_text().contains("doesn't affect"), "hud: readable text (%s)" % hud.get_feedback_text())
	# 对手视角：自己的草属性单位免疫 → 本方文案
	var hud2 = BattleHud.new()
	hud2.size = Vector2(720, 1280)
	root.add_child(hud2)
	await process_frame
	hud2.setup(sim, "opponent")
	await process_frame
	hud2.handle_event(ev)
	var expect2 := BattleText.t("battle.feed.status_no_effect", {
		"move": BattleText.move_ref(MOVE, sim.config.data), "name": BattleText.unit_ref(victim, sim.config.data)})
	_check(hud2.get_feedback_text() == expect2, "hud: own target line (got %s)" % hud2.get_feedback_text())
	# 音效
	var p = SfxPlayer.new()
	_check(p.resolve_event(ev, "player") == "no_effect", "sound: status_no_effect -> no_effect")
	_check(p.resolve_event(ev, "opponent") == "no_effect", "sound: heard by the immune side too")
	p.free()
	view.queue_free()
	hud.queue_free()
	hud2.queue_free()
	await process_frame
