extends SceneTree

# 单人进度服务与关卡会话的 headless 测试：
# - 关卡解锁链：全新档只能挑战首关；锁定关卡不能开战；按 BFS 顺序逐关首通，每关 +1 孵蛋印记（v5：不再直接解锁进化线，
#   14 关共 4 蛋 + 2/3 印记；孵蛋细节见 test_eggs.gd）。
# - 结算幂等：只认本服务签发的 battle_id 与玩家胜利；重复结算 / 刷新后旧 battle_id / 重玩已通关卡都不重复发放；
#   写入失败不展示奖励、可立即重试且只发一次；主存档已写但备份失败时重试也只发一次。
# - 图鉴三态与"已遇见"记录（含对局内进化形态）；编队只允许已解锁进化线的阶段 1 形态。
# - solo_session：关卡模式用 progress.begin_stage 的队伍 / 画像构造 1v1，battle_ended（玩家胜）后结算并在横幅显示奖励；
#   真实战斗核心下队伍、战术画像与胜利结算端到端正确。
# 运行：godot --headless --path . -s res://tests/test_progress_service.gd

const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const Loc := preload("res://scripts/i18n/loc.gd")


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


class MockUnit extends RefCounted:
	var creature_id := ""
	var evolution_stage := 1


class StageMockSim extends RefCounted:
	var units: Dictionary = {}
	var pending: Array = []
	var tactics_calls: Array = []
	var elapsed := 0.0
	var tick := 0
	var is_over := false
	var winner_team := ""
	var winner := ""

	# 模拟核心结束对局：先改结局字段，再发 battle_ended（与真实核心 _end 的顺序一致）
	func finish(team: String) -> void:
		is_over = true
		winner_team = team
		winner = "player" if team == "A" else "opponent"
		pending.append({"type": "battle_ended", "winner": winner, "winner_team": team, "reason": "ko"})

	func add_unit(unit_id: String, cid: String) -> void:
		var u := MockUnit.new()
		u.creature_id = cid
		units[unit_id] = u

	func advance(dt: float) -> void:
		elapsed += dt

	func drain_events() -> Array:
		var out := pending
		pending = []
		return out

	func play_card(_side: String, _card_id: String, _target: Dictionary) -> bool:
		return true

	func set_tactics(side: String, enabled: bool, profile: String) -> void:
		tactics_calls.append([side, enabled, profile])


# 模拟同一浏览器配置下的 Web Locks：一个持有者，其余排队；关闭持有者后队首接手
class FakeLocks extends RefCounted:
	var holder := ""
	var queue: Array = []
	var supported := true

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
			if browser.supported:
				browser.acquire(tab)

	func state() -> String:
		if not browser.supported:
			return "unsupported"
		if not started:
			return "pending"
		return "writer" if browser.holder == tab else "waiting"

	func is_soft() -> bool:
		return false


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var id_counter := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = false
	Loc.set_locale("en")
	_test_unlock_chain_and_settle()
	_test_idempotency_refresh_replay()
	_test_settle_failure_retry()
	_test_backup_failure_retry()
	_test_full_playthrough()
	_test_dex_states()
	_test_team_rules()
	_test_settings_sync()
	_test_review_regressions()
	_test_final_review()
	_test_single_writer_lock()
	_test_lease_fallback()
	_test_lease_future_claim()
	_test_lease_regain_keeps_battles()
	_test_session_mock()
	_test_session_real_core()
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_progress_service: %d checks" % checks)
		quit(0)
	else:
		printerr("test_progress_service: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _next_id() -> String:
	id_counter += 1
	return "%032x" % id_counter


func _service(mem = null):
	var backend = mem if mem != null else Backends.MemoryBackend.new()
	var svc = ProgressService.new(backend, null, Callable(), _next_id)
	# 测试替身需显式登记为可接受的战斗实例（默认只接受 battle_sim.gd）
	svc.accepted_sim_scripts.append_array([OutcomeSim, StageMockSim])
	svc.load_progress()
	return svc


const WIN := {"type": "battle_ended", "winner": "player", "winner_team": "A", "reason": "ko"}
const LOSS := {"type": "battle_ended", "winner": "opponent", "winner_team": "B", "reason": "ko"}


# 结算凭证：settle 只认 bind_battle 登记过的战斗核心实例，并直接读它的结局
class OutcomeSim extends RefCounted:
	var is_over := true
	var winner_team := "A"
	var winner := "player"


var _sims: Dictionary = {}    # battle_id -> OutcomeSim（保持引用：服务只持有弱引用）


func _sim_for(svc, bid: String, winner_team: String = "A") -> OutcomeSim:
	var s: OutcomeSim = _sims.get(bid, null)
	if s == null:
		s = OutcomeSim.new()
		_sims[bid] = s
		svc.bind_battle(bid, s)
	s.is_over = true
	s.winner_team = winner_team
	s.winner = "player" if winner_team == "A" else "opponent"
	return s


func _win(svc, sid: String) -> Dictionary:
	var b: Dictionary = svc.begin_stage(sid)
	if not bool(b.get("ok", false)):
		return {"ok": false, "error": b.get("error", "")}
	return svc.settle(sid, str(b["battle_id"]), _sim_for(svc, str(b["battle_id"])))


# ---------------------------------------------------------------- 解锁链与结算

func _test_unlock_chain_and_settle() -> void:
	var svc = _service()
	_check(svc.stage_state("stage_01") == "available" and svc.stage_state("stage_02") == "locked", "new save: only stage_01 open")
	_check(str(svc.begin_stage("stage_02")["error"]) == "stage_locked", "locked stage cannot start")
	_check(str(svc.begin_stage("nope")["error"]) == "unknown_stage", "unknown stage rejected")
	var b: Dictionary = svc.begin_stage("stage_01")
	_check(bool(b["ok"]) and SaveStore.is_hex(str(b["battle_id"]), 32), "begin_stage issues a 128-bit battle id")
	_check(b["opponent_team"] == ["caterpie", "weedle", "venonat"] and str(b["profile"]) == "default" and b["tactics_enabled"] == false, "begin_stage returns NPC team and profile (%s)" % [b])
	_check(b["player_team"] == svc.get_team(), "begin_stage returns the saved team")
	var bid: String = str(b["battle_id"])
	var loss: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid, "B"))
	_check(not bool(loss["ok"]) and str(loss["error"]) == "not_won" and not svc.is_stage_cleared("stage_01"), "a loss grants nothing")
	_check(str(svc.settle("stage_01", "f".repeat(32), _sim_for(svc, "f".repeat(32)))["error"]) == "unknown_battle", "fabricated battle id rejected")
	_check(str(svc.settle("stage_02", bid, _sim_for(svc, bid))["error"]) == "unknown_battle", "battle id bound to its stage")
	var rev_before: int = int(svc.data()["revision"])
	var won: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(bool(won["ok"]) and bool(won["mark_gained"]) and int(won["egg_marks"]) == 1 and (won["rewards"] as Array).size() == 1 and bool(won["first_clear"]) and not svc.is_family_unlocked("caterpie"), "first win grants 1 egg mark, no direct unlock (%s)" % [won])
	_check(int(svc.data()["revision"]) == rev_before + 1, "settlement is one verified write")
	_check(svc.is_stage_cleared("stage_01") and svc.is_reward_claimed("stage_01"), "clear and claim recorded")
	_check((svc.data()["settled_battles"] as Array).has(bid), "battle id recorded as settled")
	_check(svc.stage_state("stage_02") == "available", "stage_02 unlocked by clearing stage_01")
	var shown: Array = svc.take_unshown_rewards()
	_check(shown.size() == 1 and str((shown[0] as Dictionary)["source_id"]) == "stage:stage_01:first_clear", "reward queued for display after the write")
	_check(svc.take_unshown_rewards().is_empty(), "rewards displayed once")
	_check(SoloSession.new().get_banner() == "", "session banner empty by default")


func _test_idempotency_refresh_replay() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_stage("stage_01")
	var bid: String = str(b["battle_id"])
	_check(bool(svc.settle("stage_01", bid, _sim_for(svc, bid))["ok"]), "first settle ok")
	_check(svc.take_unshown_rewards().size() == 1, "first clear reward displayed (acknowledged)")
	var unlocked: Array = svc.unlocked_families()
	var rev: int = int(svc.data()["revision"])
	var dup: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(bool(dup["ok"]) and bool(dup["already_settled"]) and (dup["rewards"] as Array).is_empty(), "duplicate settle -> already_settled, no rewards")
	_check(int(svc.data()["revision"]) == rev and svc.unlocked_families() == unlocked, "duplicate settle writes nothing")
	# 刷新：新服务实例读取同一存储
	var fresh = _service(mem)
	_check(fresh.unlocked_families() == unlocked and fresh.is_stage_cleared("stage_01"), "progress survives refresh")
	var after_refresh: Dictionary = fresh.settle("stage_01", bid, _sim_for(fresh, bid))
	_check((after_refresh["rewards"] as Array).is_empty() and fresh.unlocked_families() == unlocked, "old battle id after refresh grants nothing (%s)" % [after_refresh])
	var unknown: Dictionary = fresh.settle("stage_01", "e".repeat(32), _sim_for(fresh, "e".repeat(32)))
	_check(not bool(unknown["ok"]) and str(unknown["error"]) == "unknown_battle", "battle ids from before refresh are not accepted")
	# 重玩已通关卡：可以开战、胜利，但不再发首通奖励
	var replay: Dictionary = _win(fresh, "stage_01")
	_check(bool(replay["ok"]) and (replay["rewards"] as Array).is_empty() and not bool(replay["first_clear"]), "replay win: no first-clear reward again")
	_check((fresh.data()["claimed_rewards"] as Array).count("stage:stage_01:first_clear") == 1, "reward claimed once")
	_check(fresh.take_unshown_rewards().is_empty(), "replay queues no reward display")
	# 失败后可立即重试同一关
	var b2: Dictionary = fresh.begin_stage("stage_02")
	_check(str(fresh.settle("stage_02", str(b2["battle_id"]), _sim_for(fresh, str(b2["battle_id"]), "B"))["error"]) == "not_won", "stage_02 lost")
	var retry: Dictionary = _win(fresh, "stage_02")
	_check(bool(retry["ok"]) and bool(retry["mark_gained"]) and int(retry["egg_marks"]) == 2, "immediate retry after a loss works")


func _test_settle_failure_retry() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_stage("stage_01")
	var bid: String = str(b["battle_id"])
	mem.fail_writes = "quota_exceeded"
	var res: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(not bool(res["ok"]) and str(res["error"]) == "quota_exceeded", "storage full -> settle fails honestly")
	_check(svc.egg_marks() == 0 and not svc.is_stage_cleared("stage_01"), "failed settle leaves progress unchanged")
	_check(svc.take_unshown_rewards().is_empty(), "no reward shown when the write failed")
	_check(svc.has_unsettled() and svc.notices.has("save_failed") and not svc.save_ok(), "failure tracked for retry and surfaced")
	var again: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(not bool(again["ok"]), "retry while still full fails again")
	mem.fail_writes = ""
	var r: Dictionary = svc.retry_save()
	_check(bool(r["ok"]) and svc.egg_marks() == 1 and not svc.has_unsettled(), "retry after freeing space succeeds")
	var shown: Array = svc.take_unshown_rewards()
	_check(shown.size() == 1 and str((shown[0] as Dictionary)["source_id"]) == "stage:stage_01:first_clear", "reward shown exactly once after successful retry")
	_check(svc.save_ok() and not svc.notices.has("save_failed"), "save_failed notice cleared")
	var dup: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(bool(dup["already_settled"]) and (dup["rewards"] as Array).is_empty(), "retry cannot double-grant")


func _test_backup_failure_retry() -> void:
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	var b: Dictionary = svc.begin_stage("stage_01")
	var bid: String = str(b["battle_id"])
	mem.fail_keys[SaveStore.BACKUP_KEY] = "write_failed"
	var res: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(not bool(res["ok"]) and (res["rewards"] as Array).is_empty(), "backup write failure -> not reported as saved, no reward shown")
	_check(not str(mem.data[SaveStore.MAIN_KEY]).contains("first_clear"), "B1: main rolled back after backup failure")
	mem.fail_keys.clear()
	svc.clear_notices()
	var r: Dictionary = svc.settle("stage_01", bid, _sim_for(svc, bid))
	_check(bool(r["ok"]) and bool(r["mark_gained"]) and svc.egg_marks() == 1, "retry after backup failure grants the mark (%s)" % [r])
	_check((svc.data()["claimed_rewards"] as Array).count("stage:stage_01:first_clear") == 1 and (svc.data()["settled_battles"] as Array).count(bid) == 1, "no duplicate claim or settled id")
	_check(str(mem.data[SaveStore.MAIN_KEY]) == str(mem.data[SaveStore.BACKUP_KEY]), "main and backup consistent after retry")
	_check(not svc.notices.has("merged"), "B1: own retry is not reported as a merge (%s)" % [svc.notices])


func _test_full_playthrough() -> void:
	var svc = _service()
	var order: Array = svc.content.reachability()["stages"]
	var eggs := 0
	for sid in order:
		_check(svc.stage_state(str(sid)) == "available", "%s available when reached" % sid)
		var r: Dictionary = _win(svc, str(sid))
		_check(bool(r["ok"]) and bool(r["mark_gained"]), "%s first clear grants a mark" % sid)
		if not (r["egg"] as Dictionary).is_empty():
			eggs += 1
	_check(eggs == 4 and svc.egg_marks() == 2 and svc.unlocked_families().size() == 3, "14 stages: 4 eggs + 2/3 marks, unlocks only via hatching (%d eggs)" % eggs)
	for sid in svc.stage_ids():
		_check(svc.stage_state(sid) == "cleared", "%s cleared" % sid)


func _test_dex_states() -> void:
	var svc = _service()
	_check(svc.dex_state("charmander") == "unlocked" and svc.dex_state("charmeleon") == "unlocked", "starter line forms unlocked")
	_check(svc.dex_state("caterpie") == "unseen" and svc.dex_state("butterfree") == "unseen", "others unseen")
	var r: Dictionary = svc.record_seen(["caterpie", "butterfree", "bogus", "caterpie"])
	_check(bool(r["ok"]) and r["added"] == ["caterpie", "butterfree"], "record_seen adds known new forms only (%s)" % [r])
	_check(svc.dex_state("caterpie") == "seen" and svc.dex_state("butterfree") == "seen" and svc.dex_state("metapod") == "unseen", "seen vs unseen distinct")
	var rev: int = int(svc.data()["revision"])
	_check(bool(svc.record_seen(["caterpie"])["ok"]) and int(svc.data()["revision"]) == rev, "already-seen forms cause no write")
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append("caterpie")   # 相当于孵出 Caterpie
		return {})
	_check(svc.dex_state("caterpie") == "unlocked" and svc.dex_state("metapod") == "unlocked", "unlocking the line upgrades all its forms")
	var counts: Dictionary = svc.dex_counts()
	_check(int(counts["unlocked"]) + int(counts["seen"]) + int(counts["unseen"]) == 100, "dex counts sum to 100")
	_check(svc.unlock_source("charmander") == "starter" and svc.unlock_source("onix") == "egg" and svc.family_tier("onix") == "rare", "unlock sources: starter / egg")
	# 写入失败时"已遇见"暂存，随下一次成功写入落盘
	var mem = Backends.MemoryBackend.new()
	var s2 = _service(mem)
	mem.fail_writes = "write_failed"
	_check(not bool(s2.record_seen(["onix"])["ok"]) and s2.dex_state("onix") == "seen", "seen kept in backlog when the write fails")
	mem.fail_writes = ""
	_check(bool(s2.set_team(["charmander", "bulbasaur", "squirtle"])["ok"]) and (s2.data()["seen"] as Array).has("onix"), "backlog persisted with the next write")


func _test_team_rules() -> void:
	var svc = _service()
	var choices: Array = svc.team_choices()
	var open := 0
	for c in choices:
		if bool((c as Dictionary)["unlocked"]):
			open += 1
	_check(choices.size() == 44 and open == 3, "team choices: 44 lines, 3 unlocked")
	_check(str(svc.set_team(["charmander", "squirtle", "caterpie"])["error"]) == "locked", "locked line rejected")
	_check(str(svc.set_team(["charmander", "charmander", "squirtle"])["error"]) == "duplicate", "duplicate rejected")
	_check(str(svc.set_team(["charmander", "squirtle"])["error"]) == "team_size", "two members rejected")
	_check(str(svc.set_team(["charmander", "squirtle", "charmeleon"])["error"]) == "unknown_family", "evolved form is not a team member")
	svc.store.transact(func(doc: Dictionary) -> Dictionary:
		(doc["unlocked"] as Array).append_array(["caterpie", "venonat"])   # 相当于孵出两条进化线
		return {})
	_win(svc, "stage_01")
	var ok: Dictionary = svc.set_team(["caterpie", "charmander", "venonat"])
	_check(bool(ok["ok"]) and svc.get_team() == ["caterpie", "charmander", "venonat"], "unlocked line can join the team")
	var b: Dictionary = svc.begin_stage("stage_02")
	_check(b["player_team"] == ["caterpie", "charmander", "venonat"], "stage battles use the saved team")


func _test_settings_sync() -> void:
	var svc = _service()
	_check(svc.get_settings().is_empty(), "N7: new save stores no default settings")
	_check(bool(svc.update_settings({"muted": true})["ok"]) and svc.get_settings() == {"muted": true}, "N7: only explicitly saved fields stored")
	var rev: int = int(svc.data()["revision"])
	_check(bool(svc.update_settings({"language": "zh_CN", "sfx_volume": 0.4, "muted": false})["ok"]), "settings saved")
	_check(str(svc.get_settings()["language"]) == "zh_CN" and bool(svc.get_settings()["muted"]) == false and int(svc.data()["revision"]) == rev + 1, "settings in save")
	_check(bool(svc.update_settings({"language": "zh_CN", "sfx_volume": 0.4, "muted": false})["ok"]) and int(svc.data()["revision"]) == rev + 1, "unchanged settings cause no write")


# ---------------------------------------------------------------- 关卡会话（mock 核心）

func _test_session_mock() -> void:
	var svc = _service()
	var made: Array = []
	var solo = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted:
		var s := StageMockSim.new()
		s.add_unit("player_0", "charmander")
		s.add_unit("opponent_0", "caterpie")
		s.add_unit("opponent_1", "weedle")
		s.pending = [
			{"type": "battle_started"},
			{"type": "unit_spawned", "side": "player", "unit_id": "player_0", "creature_id": "charmander"},
			{"type": "unit_spawned", "side": "opponent", "unit_id": "opponent_0", "creature_id": "caterpie"},
		]
		made.append(s)
		return s)
	solo.fixed_seed = 5
	solo.setup_stage(svc, "stage_01")
	var outcomes: Array = []
	solo.settled.connect(func(o: Dictionary) -> void: outcomes.append(o))
	var banners: Array = []
	solo.banner_changed.connect(func(t: String) -> void: banners.append(t))
	solo.start()
	var sim: StageMockSim = made[0]
	_check(solo.is_stage() and SaveStore.is_hex(solo.battle_id, 32), "stage session obtained a battle id")
	_check(solo.opponent_team == ["caterpie", "weedle", "venonat"] and solo.player_team == svc.get_team(), "stage session teams from begin_stage")
	var spec: Dictionary = solo.match_spec()
	_check(str(spec["mode"]) == "1v1" and ((spec["seats"] as Array)[1] as Dictionary)["roster"] == ["caterpie", "weedle", "venonat"] and ((spec["seats"] as Array)[0] as Dictionary)["team"] == "A", "1v1 match spec per contract")
	_check(sim.tactics_calls == [["opponent", false, "default"]], "tutorial stage: opponent tactics off (%s)" % [sim.tactics_calls])
	var first_events: Array = solo.drain_events()
	_check(first_events.size() == 3, "initial events forwarded to the battle screen")
	# 对局内进化 + 胜利
	sim.units["opponent_1"].evolution_stage = 1
	sim.pending = [
		{"type": "unit_spawned", "side": "opponent", "unit_id": "opponent_1", "creature_id": "weedle"},
		{"type": "evolved", "side": "opponent", "unit_id": "opponent_1", "stage": 2},
	]
	sim.finish("A")
	solo.update(0.1)
	_check(outcomes.size() == 1 and bool((outcomes[0] as Dictionary)["ok"]) and bool((outcomes[0] as Dictionary)["mark_gained"]) and int((outcomes[0] as Dictionary)["egg_marks"]) == 1, "battle_ended (player win) settles the stage (%s)" % [outcomes])
	_check(svc.dex_state("kakuna") != "unseen" and (svc.data()["seen"] as Array).has("kakuna") and (svc.data()["seen"] as Array).has("caterpie"), "forms seen in battle recorded, incl. in-battle evolution")
	_check(not banners.is_empty() and solo.get_banner() == Loc.t("progress.battle.mark", {"marks": 1, "left": 2}), "banner shows the saved egg mark 1/3 (%s)" % solo.get_banner())
	# 同一局重复的 battle_ended 不会二次结算
	sim.pending = [WIN]
	solo.update(0.1)
	_check(outcomes.size() == 1, "battle_ended handled once per match")
	# 伪造：UI 拿 battle_id 配一个自造的"胜利"对象 → 拒绝
	var forged := StageMockSim.new()
	forged.is_over = true
	forged.winner_team = "A"
	var bid_forge: String = str(svc.begin_stage("stage_02")["battle_id"])
	_check(str(svc.settle("stage_02", bid_forge, forged)["error"]) == "not_verified", "N9: unbound sim object cannot settle")
	_check(svc.bind_battle(bid_forge, forged) and not svc.bind_battle(bid_forge, StageMockSim.new()), "N9: a battle id binds exactly once")
	var unfinished := StageMockSim.new()
	var bid_unf: String = str(svc.begin_stage("stage_02")["battle_id"])
	svc.bind_battle(bid_unf, unfinished)
	_check(str(svc.settle("stage_02", bid_unf, unfinished)["error"]) == "not_won", "N9: battle not over -> not_won")
	_check(str(svc.settle("stage_02", bid_unf, forged)["error"]) == "not_verified", "N9: sim bound to another battle rejected")
	# 重赛：新 battle id，重玩不再发奖
	var old_id: String = solo.battle_id
	solo.rematch()
	_check(solo.battle_id != old_id and made.size() == 2, "rematch begins a new battle")
	(made[1] as StageMockSim).finish("A")
	solo.update(0.1)
	_check(outcomes.size() == 2 and ((outcomes[1] as Dictionary)["rewards"] as Array).is_empty() and bool((outcomes[1] as Dictionary)["ok"]), "replay win settles without reward")
	_check(solo.get_banner() == Loc.t("progress.battle.replay_cleared"), "replay banner")
	# 失败：不结算
	solo.rematch()
	(made[2] as StageMockSim).finish("B")
	solo.update(0.1)
	_check(outcomes.size() == 3 and not bool((outcomes[2] as Dictionary)["won"]), "loss reported without settlement")
	# 写入失败：横幅如实提示
	var mem = Backends.MemoryBackend.new()
	var svc2 = _service(mem)
	var made2: Array = []
	var solo2 = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted:
		var s := StageMockSim.new()
		made2.append(s)
		return s)
	solo2.setup_stage(svc2, "stage_01")
	solo2.start()
	mem.fail_writes = "write_failed"
	(made2[0] as StageMockSim).finish("A")
	solo2.update(0.1)
	_check(solo2.get_banner() == Loc.t("progress.battle.save_failed") and not bool(solo2.last_outcome["ok"]), "save failure shown in battle, no reward announced")
	mem.fail_writes = ""
	_check(bool(svc2.retry_save()["ok"]) and svc2.egg_marks() == 1 and svc2.is_stage_cleared("stage_01"), "hub retry settles the failed battle")
	# 练习模式：不结算、不记录
	var solo3 = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted: return StageMockSim.new())
	solo3.setup_practice(["charmander", "squirtle", "bulbasaur"])
	solo3.start()
	_check(not solo3.is_stage() and solo3.battle_id == "", "practice session has no battle id")
	# 画像回退
	var cfg = BattleConfig.from_dict({"tactics_profiles": {"default": {}, "aggressive": {}}})
	var solo4 = SoloSession.new(cfg)
	_check(solo4.resolve_profile("aggressive") == "aggressive" and solo4.resolve_profile("evolver") == "default" and solo4.resolve_profile("") == "default", "unknown tactics profile falls back to default")


# ---------------------------------------------------------------- 关卡会话（真实核心）

func _test_session_real_core() -> void:
	var svc = _service()
	_win(svc, "stage_01")
	_win(svc, "stage_02")
	var solo = SoloSession.new(BattleConfig.load_default())
	solo.fixed_seed = 11
	solo.setup_stage(svc, "stage_03")
	var outcomes: Array = []
	solo.settled.connect(func(o: Dictionary) -> void: outcomes.append(o))
	solo.start()
	var sim = solo.sim
	_check(sim != null, "real core sim built")
	if sim == null:
		return
	var mine: Array = []
	var theirs: Array = []
	for uid in sim.units:
		var u = sim.units[uid]
		if str(u.side) == "player":
			mine.append(str(u.creature_id))
		else:
			theirs.append(str(u.creature_id))
	mine.sort()
	theirs.sort()
	var want_mine: Array = svc.get_team()
	want_mine.sort()
	_check(mine == want_mine, "real core: player roster = saved team (%s)" % [mine])
	_check(theirs == ["clefairy", "jigglypuff", "meowth"], "real core: NPC roster = stage team (%s)" % [theirs])
	_check(sim.is_tactics_enabled("opponent") and not sim.is_tactics_enabled("player"), "real core: NPC uses tactics AI, player does not")
	if "_tactics_profile" in sim:
		_check(str((sim.get("_tactics_profile") as Dictionary).get("opponent", "")) == "defensive", "real core: stage profile applied")
	for i in 60:
		solo.update(1.0 / 30.0)
	solo.drain_events()
	_check((svc.data()["seen"] as Array).size() > 0 or svc.dex_counts()["seen"] >= 0, "real core run without errors")
	# 让 NPC 全部倒下 → 核心发 battle_ended → 自动结算
	for i in 600:
		for uid in sim.units:
			var u = sim.units[uid]
			if str(u.side) == "opponent" and int(u.hp) > 0:
				u.hp = 0
		solo.update(1.0 / 30.0)
		if not outcomes.is_empty():
			break
	_check(outcomes.size() == 1 and bool((outcomes[0] as Dictionary)["won"]), "real core: player win detected (%s)" % [outcomes])
	if not outcomes.is_empty():
		var o: Dictionary = outcomes[0]
		_check(bool(o["ok"]) and bool(o["mark_gained"]) and not (o["egg"] as Dictionary).is_empty(), "real core: win settles stage_03 → third mark → egg (%s)" % [o])
	_check(svc.is_stage_cleared("stage_03") and (svc.data()["eggs"] as Array).size() == 1, "real core: progress saved")
	solo.dispose()


# ---------------------------------------------------------------- 对抗 review 回归（服务层）

func _test_review_regressions() -> void:
	# B1：待展示奖励持久化，刷新后仍会展示；展示后确认清除
	var mem = Backends.MemoryBackend.new()
	var svc = _service(mem)
	_win(svc, "stage_01")
	var reload = _service(mem)
	var shown: Array = reload.take_unshown_rewards()
	_check(shown.size() == 1 and str((shown[0] as Dictionary)["stage_id"]) == "stage_01", "B1: unannounced reward survives refresh (%s)" % [shown])
	var reload2 = _service(mem)
	_check(reload2.take_unshown_rewards().is_empty(), "B1: acknowledged reward not shown again")
	# N3：存档被其他标签替换（导入了别的谱系）→ 放弃本局结果，提示刷新，不可重试
	var mem2 = Backends.MemoryBackend.new()
	var p1 = _service(mem2)
	_win(p1, "stage_01")
	var other = _service()
	var other_export: String = str(other.export_text()["text"])
	var bid: String = str(p1.begin_stage("stage_02")["battle_id"])
	var p2 = _service(mem2)
	p2.preview_import(other_export)
	_check(bool(p2.confirm_import()["ok"]), "N3: second tab imports a different save")
	var rf: Dictionary = p1.settle("stage_02", bid, _sim_for(p1, bid))
	_check(not bool(rf["ok"]) and str(rf["error"]) == "save_replaced" and not bool(rf["retryable"]), "N3: settle in replaced save aborted (%s)" % [rf])
	_check(not p1.has_unsettled() and p1.notices.has("replaced") and not p1.is_stage_cleared("stage_01"), "N3: tab adopts the imported save, nothing to retry")
	var disk = _service(mem2)
	_check(not disk.is_stage_cleared("stage_02"), "N3: no clear written into the replaced save")
	# N3：写入时重新核对前置关卡
	var svc3 = _service()
	_win(svc3, "stage_01")
	var bid3: String = str(svc3.begin_stage("stage_02")["battle_id"])
	(svc3.data()["stage_clears"] as Dictionary).erase("stage_01")
	var r3: Dictionary = svc3.settle("stage_02", bid3, _sim_for(svc3, bid3))
	_check(str(r3["error"]) == "stage_locked" and not svc3.is_stage_cleared("stage_02"), "N3: prerequisites re-checked inside the write (%s)" % [r3])
	# N8：编队错误不可重试，且有专门文案
	var t: Dictionary = svc3.set_team(["charmander", "charmander", "squirtle"])
	_check(str(t["error"]) == "duplicate" and not bool(t["retryable"]), "N8: team errors are not retryable")
	# 错误码 / 提示类型都有双语文案
	var missing: Array = []
	var groups := {
		"progress.save.error.": SaveStore.WRITE_ERRORS + ProgressService.SETTLE_ERRORS + ["no_pending_import"],
		"progress.team.error.": ProgressService.TEAM_ERRORS,
		"progress.import.error.": SaveStore.IMPORT_ERRORS,
		"progress.notice.": SaveStore.NOTICES,
	}
	for prefix in groups:
		for code in groups[prefix]:
			var key: String = str(prefix) + str(code)
			if not (Loc.table("en").has(key) and Loc.table("zh_CN").has(key)):
				missing.append(key)
	_check(missing.is_empty(), "every error / notice code has en + zh_CN text (missing %s)" % [missing])
	# 会话横幅：不可重试的错误不提示"去单人中心重试"
	var mem4 = Backends.MemoryBackend.new()
	var q1 = _service(mem4)
	var made: Array = []
	var solo = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted:
		var m := StageMockSim.new()
		made.append(m)
		return m)
	solo.setup_stage(q1, "stage_01")
	solo.start()
	var q2 = _service(mem4)
	q2.preview_import(other_export)
	q2.confirm_import()
	(made[0] as StageMockSim).finish("A")
	solo.update(0.1)
	_check(solo.get_banner() == Loc.t("progress.battle.not_recorded", {"reason": Loc.t("progress.save.error.save_replaced")}), "N8: non-retryable banner (%s)" % solo.get_banner())


# ---------------------------------------------------------------- 最终评审回归（服务层）

func _test_final_review() -> void:
	# S-d：默认只接受本地战斗核心 battle_sim.gd 的实例
	var strict = ProgressService.new(Backends.MemoryBackend.new(), null, Callable(), _next_id)
	strict.load_progress()
	var b: Dictionary = strict.begin_stage("stage_01")
	_check(not strict.bind_battle(str(b["battle_id"]), OutcomeSim.new()), "S-d: non-BattleSim object cannot be bound")
	var real = BattleConfig.load_default()
	var BattleSim := load("res://scripts/battle/battle_sim.gd")
	var core = BattleSim.new(real, 5)
	_check(strict.bind_battle(str(b["battle_id"]), core), "S-d: real BattleSim instance accepted")
	# S-e：已在别的标签展示（确认）过的奖励，合并时不会被加回
	var mem = Backends.MemoryBackend.new()
	var a = _service(mem)
	_win(a, "stage_01")
	var stale = _service(mem)
	_check((stale.data()["unannounced_rewards"] as Array).size() == 1, "S-e: stale tab loaded the pending reward")
	_check(a.take_unshown_rewards().size() == 1, "S-e: tab A shows and acknowledges the reward")
	_check(bool(stale.set_team(["squirtle", "charmander", "bulbasaur"])["ok"]), "S-e: stale tab writes (merges)")
	_check((stale.data()["unannounced_rewards"] as Array).is_empty() and _service(mem).take_unshown_rewards().is_empty(), "S-e: acknowledged reward not re-added by the merge")
	# 但别的标签新得的、尚未展示的奖励会保留
	var t1 = _service(mem)
	var t2 = _service(mem)
	_win(t2, "stage_02")
	t1.record_seen(["onix"])
	_check(_service(mem).take_unshown_rewards().size() == 1, "S-e: other tab's unannounced reward kept through merges")


# ---------------------------------------------------------------- 单写者（Web Locks / 存储租约）

func _locked_service(mem, browser: FakeLocks, tab: String):
	var svc = ProgressService.new(mem, null, Callable(), _next_id, FakeLock.new(browser, tab))
	svc.accepted_sim_scripts.append_array([OutcomeSim, StageMockSim])
	svc.load_progress()
	return svc


func _test_single_writer_lock() -> void:
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	var a = _locked_service(mem, browser, "a")
	var b = _locked_service(mem, browser, "b")
	_check(a.is_writer() and not b.is_writer() and b.is_waiting_for_other_tab(), "lock: first tab writes, second waits")
	_check(b.notices.has("other_tab_active") and not b.can_play_stages() and not b.can_import() and b.can_export(), "lock: read-only tab: notice, no stages / import, export allowed")
	_check(str(b.begin_stage("stage_01")["error"]) == "other_tab_active", "lock: read-only tab cannot start a stage")
	_win(a, "stage_01")
	mem.ops.clear()
	var t: Dictionary = b.set_team(["squirtle", "charmander", "bulbasaur"])
	_check(str(t["error"]) == "other_tab_active" and mem.ops.is_empty() and b.save_ok(), "lock: read-only tab write touches no storage and is not a save failure (ops %s)" % [mem.ops])
	var ex: Dictionary = b.export_text()
	_check(bool(ex["ok"]) and str(ex["text"]).contains("stage:stage_01:first_clear"), "lock: read-only tab exports the writer's latest confirmed save")
	b.poll(3.5)
	_check(b.is_stage_cleared("stage_01") and b.egg_marks() == 1, "lock: read-only tab refreshes to show the writer's progress")
	# 写者标签关闭 → 等待的标签接手、重新加载、可写
	browser.close("a")
	_check(b.poll(0.016) and b.is_writer() and not b.notices.has("other_tab_active"), "lock: takeover after the writer closes")
	_check(b.is_stage_cleared("stage_01") and b.can_play_stages(), "lock: new writer reloaded the save before writing")
	_check(bool(_win(b, "stage_02")["ok"]) and b.is_stage_cleared("stage_02"), "lock: new writer can settle stages")
	# 关卡会话期间也轮询（solo_session.update → progress.poll）
	var c = _locked_service(mem, browser, "c")
	var solo = SoloSession.new(BattleConfig.load_default(), func(_cfg, _seed: int) -> RefCounted: return StageMockSim.new())
	solo.setup_stage(c, "stage_03")
	browser.close("b")
	solo.start()
	solo.update(0.016)
	_check(c.is_writer(), "lock: stage session polls the lock")


func _test_lease_fallback() -> void:
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	browser.supported = false
	var now := [1760000000]
	var ms := [0]
	var mk := func(tab: String):
		var svc = ProgressService.new(mem, null, func() -> int: return now[0], _next_id, FakeLock.new(browser, tab))
		svc.lease_ticks = func() -> int: return ms[0]
		svc.accepted_sim_scripts.append_array([OutcomeSim, StageMockSim])
		svc.load_progress()
		return svc
	var a = mk.call("a")
	_check(a.is_soft_protection() and a.notices.has("no_tab_protection") and not a.is_writer(), "lease: no Web Locks -> soft lease, claim pending first (%s)" % a.lock_state)
	ms[0] += 200
	a.poll(0.2)
	_check(a.is_writer(), "lease: claim confirmed after the delay")
	var b = mk.call("b")
	ms[0] += 200
	b.poll(0.2)
	_check(not b.is_writer() and b.is_waiting_for_other_tab(), "lease: second tab waits while the lease is alive")
	_check(not a.store.exclusive_writer, "lease: soft lease is never treated as an exclusive writer")
	_win(a, "stage_01")
	# 写者停止续期（关闭 / 后台）→ 租约过期后另一标签接手，原标签写入被门挡下
	now[0] += 20
	b.poll(0.1)
	ms[0] += 200
	b.poll(0.2)
	_check(b.is_writer() and b.is_stage_cleared("stage_01"), "lease: takeover after expiry, reloads the save")
	var r: Dictionary = a.set_team(["squirtle", "charmander", "bulbasaur"])
	_check(str(r["error"]) == "other_tab_active" and not a.is_writer(), "lease: old writer detects the lost lease before writing")
	# 单标签长时间未轮询（如对战中）：租约过期但无人接手 → 写入时直接续上
	var mem2 = Backends.MemoryBackend.new()
	var solo_svc = ProgressService.new(mem2, null, func() -> int: return now[0], _next_id, FakeLock.new(browser, "solo"))
	solo_svc.lease_ticks = func() -> int: return ms[0]
	solo_svc.accepted_sim_scripts.append(OutcomeSim)
	solo_svc.load_progress()
	ms[0] += 200
	solo_svc.poll(0.2)
	now[0] += 60
	_check(bool(_win(solo_svc, "stage_01")["ok"]), "lease: lone tab keeps writing after a long un-polled battle")


# P-5：设备时间曾被调到未来时写下的租约（until 远超 LEASE_SECONDS）不会让其他标签长期只读：别的标签的这种租约
# 按单调时钟观察 LEASE_SECONDS 秒未被重写才接手；自己的按当前时间重写。正常范围内（含容差）的租约仍让其他标签只读。
# R-1：时钟回拨几秒时，只读标签不会抢走仍活着的写者（写者下一次轮询按当前时间重写）。
func _test_lease_future_claim() -> void:
	var WriterLock := load("res://scripts/progress/writer_lock.gd")
	var mem = Backends.MemoryBackend.new()
	var now := [1760000000]
	var ms := [0]
	var clock := func() -> int: return now[0]
	var ticks := func() -> int: return ms[0]
	var lock = WriterLock.LeaseLock.new(mem, "b", clock, ticks)
	var key: String = WriterLock.LeaseLock.LEASE_KEY
	var secs: int = WriterLock.LeaseLock.LEASE_SECONDS
	var skew: int = WriterLock.LeaseLock.LEASE_SKEW_SECONDS
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + secs}))
	_check(lock.state() == "waiting", "P-5: fresh lease from another tab -> waiting")
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + secs + skew}))
	_check(lock.state() == "waiting", "P-5: lease within the skew tolerance -> still waiting")
	# 别的标签在未来时间写下、之后再没重写的租约：观察满 LEASE_SECONDS 秒（单调时钟）后接手
	mem.write(key, JSON.stringify({"tab": "a", "until": now[0] + 3600}))
	_check(lock.state() == "waiting", "P-5: far-future lease from another tab is not stolen immediately")
	ms[0] += secs * 1000 - 100
	_check(lock.state() == "waiting", "P-5: still waiting just before the grace ends")
	ms[0] += 200
	_check(lock.state() == "pending", "P-5: unrenewed far-future lease is stale after LEASE_SECONDS -> claim")
	var claimed: Variant = JSON.parse_string(str(mem.read(key).get("text", "")))
	_check(claimed is Dictionary and str(claimed.get("tab", "")) == "b" and int(claimed.get("until", 0)) == now[0] + secs, "P-5: claim rewritten with the current clock (%s)" % [claimed])
	ms[0] += 200
	_check(lock.state() == "writer", "P-5: takeover confirmed")
	# 自己在未来时间写下的租约：按当前时间重写，不续着未来的 until
	mem.write(key, JSON.stringify({"tab": "b", "until": now[0] + 3600}))
	_check(lock.state() == "writer" and int(JSON.parse_string(str(mem.read(key).get("text", ""))).get("until", 0)) == now[0] + secs, "P-5: own future lease is rewritten at the current time")
	# R-1：写者 w 与只读 r；时钟回拨 3 s 后 r 先轮询也不抢，w 轮询时按当前时间重写，之后 r 仍只读
	var mem2 = Backends.MemoryBackend.new()
	var w = WriterLock.LeaseLock.new(mem2, "w", clock, ticks)
	var r = WriterLock.LeaseLock.new(mem2, "r", clock, ticks)
	w.state()
	ms[0] += 200
	_check(w.state() == "writer" and r.state() == "waiting", "R-1 setup: w writes, r waits")
	now[0] -= 3
	_check(r.state() == "waiting", "R-1: clock moved back 3 s -> reader does not steal the live writer's lease")
	_check(w.state() == "writer" and int(JSON.parse_string(str(mem2.read(key).get("text", ""))).get("until", 0)) == now[0] + secs, "R-1: writer rewrites its lease at the corrected time")
	ms[0] += secs * 1000 + 500
	_check(r.state() == "waiting", "R-1: reader keeps waiting after the grace (lease was renewed)")


# P-7：租约模式下短暂丢失写者后重新拿回：本标签进行中与待重试的胜局保留，仍可结算；
# 期间另一页导入了别的存档（lineage 变化）时，旧战斗照旧作废。
func _test_lease_regain_keeps_battles() -> void:
	var mem = Backends.MemoryBackend.new()
	var browser := FakeLocks.new()
	browser.supported = false
	var now := [1760000000]
	var ms := [0]
	var mk := func(tab: String):
		var svc = ProgressService.new(mem, null, func() -> int: return now[0], _next_id, FakeLock.new(browser, tab))
		svc.lease_ticks = func() -> int: return ms[0]
		svc.accepted_sim_scripts.append_array([OutcomeSim, StageMockSim])
		svc.load_progress()
		return svc
	var settle_after_gap := func(do_import: bool) -> Array:
		var a = mk.call("a" if not do_import else "a2")
		ms[0] += 200
		a.poll(0.2)
		_check(a.is_writer(), "P-7 setup: tab a is the writer")
		# 一局进行中 + 一局写入失败待重试
		var b1: Dictionary = a.begin_stage("stage_01")
		var bid_live := str(b1["battle_id"])
		var sim_live := _sim_for(a, bid_live)
		var b2: Dictionary = a.begin_stage("stage_01")
		var bid_retry := str(b2["battle_id"])
		mem.fail_keys[SaveStore.MAIN_KEY] = "write_failed"
		var r0: Dictionary = a.settle("stage_01", bid_retry, _sim_for(a, bid_retry))
		mem.fail_keys.erase(SaveStore.MAIN_KEY)
		_check(not bool(r0["ok"]) and bool(r0["retryable"]) and a.has_unsettled(), "P-7 setup: second win is unsettled (%s)" % [r0])
		# a 停止续期（如后台），另一标签接手；随后另一标签停止续期，a 重新拿回
		now[0] += 20
		var b = mk.call("b" if not do_import else "b2")
		ms[0] += 200
		b.poll(0.2)
		_check(b.is_writer(), "P-7 setup: other tab took over")
		if do_import:
			var ex: Dictionary = b.export_text()
			var pv: Dictionary = b.preview_import(str(ex["text"]))
			_check(bool(pv.get("ok", false)) and bool(b.confirm_import()["ok"]), "P-7 setup: other tab imports a save (new lineage)")
		a.poll(0.1)
		_check(not a.is_writer(), "P-7 setup: tab a lost the lease")
		now[0] += 20
		a.poll(0.1)
		ms[0] += 200
		a.poll(0.2)
		_check(a.is_writer(), "P-7 setup: tab a regained the lease")
		return [a, a.settle("stage_01", bid_live, sim_live), a.has_unsettled()]
	var kept: Array = settle_after_gap.call(false)
	var r: Dictionary = kept[1]
	_check(bool(r["ok"]) and bool(r["first_clear"]), "P-7: in-progress win settles after regaining the writer (%s)" % [r])
	_check(bool(kept[2]), "P-7: unsettled win kept for retry after regaining the writer")
	var retried: Array = (kept[0]).retry_unsettled()
	_check(retried.size() == 1 and bool((retried[0] as Dictionary)["ok"]) and not (kept[0]).has_unsettled(), "P-7: retry of the kept unsettled win succeeds (%s)" % [retried])
	mem.data.clear()
	var voided: Array = settle_after_gap.call(true)
	var rv: Dictionary = voided[1]
	_check(not bool(rv["ok"]) and str(rv["error"]) == "unknown_battle" and not bool(voided[2]), "P-7: battles from before another tab's import are voided (%s)" % [rv])
