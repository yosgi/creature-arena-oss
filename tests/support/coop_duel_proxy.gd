extends RefCounted

# 双人冒险（coop_pve 双线 1v1，docs/coop_duel_adventure.md）的离线代理：平衡统计测试共用，不是独立测试。
# 对手与服务端同源：server/coop_catalog.gd 的 pick_encounter（PveRules.pick + 服务端二次校验）。
# 每条线与 server/room.gd 的 _prepare_coop_runner 一致：server/battle_runner.gd + battle_sim_factory.gd 建一场 1v1，
# player = 玩家队伍，opponent = AI 阵容（并入席位加成），开启对手战术画像，开局地形由 opponent 展开。
# 胜负推进与 room.gd 的 _check_battle_over / _check_coop_round 一致（那两个函数改变房间状态、不是纯函数，这里是副本；
# 改 room.gd 的推进规则时须同步本文件的 play()，tests/battle/test_coop_balance.gd 的 _check_result 按同一规则断言）：
#   第一轮 s0 对 b1、s1 对 b2 同时进行；两胜 → 冒险胜利，两败 → 失败（平局按败），
#   一胜一败 → 胜者用自己的队伍（满状态新开一场）挑战另一名 AI，补赛胜负即冒险胜负。
# 与服务端的差别（代理只为可复现统计）：玩家席位由战术 AI 代打；种子由 rng_seed 确定性派生（服务端用 CSPRNG）；
# 用 sim.step() 逐帧推进到结束（服务端按真实时间 advance，同样按 tick 步进）。
const CoopCatalog := preload("res://server/coop_catalog.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const BattleSimFactory := preload("res://server/battle_sim_factory.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")

const SEATS: Array[String] = ["s0", "s1"]

var catalog = CoopCatalog.new()
var error: String = ""
var limit: float = 0.0          # 单条线的步进上限（秒）：核心时限 + 余量，超过仍未结束视为卡死
var player_profile: String = "default"
var support_enabled := true     # 决胜战中失败方是否支援（与服务端一致：失败方阵容作为客串单位，支援排在 1 秒后生效）
const SUPPORT_LEAD_TICKS := 30  # 与 server/room.gd 的 SUPPORT_LEAD_TICKS 一致


# encounters_path：与服务端相同的对手素材（默认 data/pve_encounters.json）；time_limit：单条线步进上限
func _init(encounters_path: String, time_limit: float) -> void:
	limit = time_limit
	if not catalog.load_from(encounters_path):
		error = catalog.error


func is_ready() -> bool:
	return error.is_empty() and catalog.is_ready()


# 与服务端开战时相同的随机对手（第一次抽取，不排除上一场模板）；抽不出返回 {}
func generated(difficulty: String, rng_seed: int) -> Dictionary:
	return catalog.pick_encounter(difficulty, rng_seed)


# 模板原样阵容（旧 encounter_of）经同一套服务端校验；供逐模板统计
func from_template(data: Dictionary, template: Dictionary, difficulty: String) -> Dictionary:
	return catalog._server_encounter(PveRules.encounter_for_template(data, template, "coop", 1), difficulty)


# 跑完一次双人冒险。teams：[s0 队伍, s1 队伍]。返回：
# {winner_team: "A" | "B", rounds: 1 | 2, round1: {s0: win/lose, s1: win/lose}, survivor: "" | "s0" | "s1",
#  lanes: [{seat, bot, round, over, time, winner_team, reason, hp_left_a, rejected}],
#  time: 第一轮较长一条 + 补赛时长,
#  reason: 与 room.gd 一致——第一轮定胜负时两条线都超时才为 time_limit、否则 knockout；有补赛时取补赛线的 end_reason,
#  hp_left_a: 决胜轮（第一轮两条 / 补赛一条）玩家剩余 HP 比之和, issues: [健全性问题]}
func play(encounter: Dictionary, teams: Array, rng_seed: int) -> Dictionary:
	var out := {"winner_team": "", "rounds": 1, "round1": {}, "survivor": "", "lanes": [], "time": 0.0,
		"reason": "knockout", "hp_left_a": 0.0, "issues": []}
	var bots: Array = encounter.get("bots", [])
	if bots.size() != 2:
		(out["issues"] as Array).append("encounter has %d bots" % bots.size())
		return out
	var round1_time := 0.0
	var round1_hp := 0.0
	for i in 2:
		var lane := _lane(encounter, bots[i], teams[i], rng_seed, i, SEATS[i], 1, out["issues"])
		(out["lanes"] as Array).append(lane)
		# 与 room.gd 一致：只有 A 获胜算 win，平局 / 失败都算 lose
		out["round1"][SEATS[i]] = "win" if String(lane["winner_team"]) == "A" else "lose"
		round1_time = maxf(round1_time, float(lane["time"]))
		round1_hp += float(lane["hp_left_a"])
	out["time"] = round1_time
	var a := String(out["round1"]["s0"])
	var b := String(out["round1"]["s1"])
	if a == b:
		out["winner_team"] = "A" if a == "win" else "B"
		out["hp_left_a"] = round1_hp
		var both_timed := String(out["lanes"][0]["reason"]) == "time_limit" and String(out["lanes"][1]["reason"]) == "time_limit"
		out["reason"] = "time_limit" if both_timed else "knockout"
	else:
		# 补赛：获胜席位用自己的队伍挑战对方的 AI（s0 胜 → 打 b2，s1 胜 → 打 b1）
		var survivor := "s0" if a == "win" else "s1"
		var idx := SEATS.find(survivor)
		var other := 1 - idx
		var lane := _lane(encounter, bots[other], teams[idx], rng_seed, 2, survivor, 2, out["issues"], teams[other] if support_enabled else [])
		(out["lanes"] as Array).append(lane)
		out["rounds"] = 2
		out["survivor"] = survivor
		out["winner_team"] = "A" if String(lane["winner_team"]) == "A" else "B"
		out["time"] = round1_time + float(lane["time"])
		out["hp_left_a"] = float(lane["hp_left_a"])
		out["reason"] = String(lane["reason"])
	return out


# 一条线（一场 1v1）。lane_no：0 / 1 = 第一轮两条，2 = 补赛；种子由 (rng_seed, lane_no) 确定性派生。
# guests：决胜战时失败方的阵容（代理失败方按 _support_policy 支援）
func _lane(encounter: Dictionary, bot: Dictionary, team: Array, rng_seed: int, lane_no: int, seat: String, round_no: int, issues: Array, guests: Array = []) -> Dictionary:
	var bot_entry := {"side": "opponent", "team": "B", "roster": (bot["roster"] as Array).duplicate()}
	for k in (bot.get("seat_bonus", {}) as Dictionary):
		bot_entry[k] = bot["seat_bonus"][k]
	var player_entry := {"side": "player", "team": "A", "roster": team.duplicate()}
	if not guests.is_empty():
		player_entry["guests"] = guests.duplicate()
	var match_info := {"mode": "1v1", "seats": [player_entry, bot_entry]}
	# 与 game_server.gd 的生产工厂相同的调用方式
	var runner := BattleRunner.new(func(s: int, d: Dictionary, m: Dictionary): return BattleSimFactory.create(s, d, m))
	var base := "coop-duel|%d|%d" % [rng_seed, lane_no]
	runner.prepare(_seed(base), {"player": _seed(base + "|player"), "opponent": _seed(base + "|opponent")}, match_info)
	runner.enable_tactics("opponent", String(bot.get("profile", "")))
	runner.apply_opening_terrain(String(encounter.get("terrain", "")), "opponent")
	var sim = runner.sim
	# 代理玩家：玩家席位也交给战术 AI（服务端由真人出牌）
	sim.set_tactics("player", true, player_profile)
	var where := "%s %s seed %d %s round %d" % [encounter.get("difficulty", "?"), encounter.get("template_id", "?"), rng_seed, seat, round_no]
	if not (sim.match_issues as Array).is_empty():
		issues.append("%s: match issues %s" % [where, str(sim.match_issues)])
	var rejected := 0
	for ev in runner.drain():
		if String((ev as Dictionary).get("type", "")) == "card_rejected":
			rejected += 1
	var plan := {}
	var supports := 0
	while not sim.is_over and sim.elapsed < limit:
		sim.step()
		if plan.has(sim.tick):
			if sim.play_support("player", String(plan[sim.tick][0]), String(plan[sim.tick][1])):
				supports += 1
			plan.erase(sim.tick)
		if not guests.is_empty() and sim.tick % 15 == 0 and plan.is_empty():
			var want := _support_policy(sim)
			if not want.is_empty():
				plan[sim.tick + SUPPORT_LEAD_TICKS] = want
		for ev in sim.drain_events():
			if String((ev as Dictionary).get("type", "")) == "card_rejected":
				rejected += 1
	if not sim.is_over:
		issues.append("%s: lane did not end within %.0fs" % [where, limit])
	var wt := runner.winner_team()
	if sim.is_over and not ["A", "B", "draw"].has(wt):
		issues.append("%s: unexpected winner_team '%s'" % [where, wt])
	var hp_a := 0.0
	for uid in sim.teams["player"]:
		hp_a += sim.units[uid].hp_ratio()
	return {"seat": seat, "bot": String(bot.get("side", "")), "round": round_no, "over": sim.is_over, "time": sim.elapsed,
		"winner_team": wt, "reason": runner.end_reason(), "hp_left_a": hp_a, "rejected": rejected, "supports": supports}


# 代理失败方：能派自己的宝可梦助战就派；否则队友主战残血（< 50%）且没有护盾时上护盾
static func _support_policy(sim) -> Array:
	for g in sim.guests.get("player", []):
		if bool(sim.can_support("player", "partner", String(g))["ok"]):
			return ["partner", String(g)]
	var act = sim.get_active_unit("player")
	if act != null and act.hp_ratio() < 0.5 and not act.has_shield() and bool(sim.can_support("player", "shield")["ok"]):
		return ["shield", ""]
	return []


# 非负 63 位种子（SHA-256 前 8 字节），与 Godot 版本 / 平台无关
static func _seed(text: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	var d := ctx.finish()
	var v := 0
	for i in 8:
		v = (v << 8) | int(d[i])
	return v & 0x7fffffffffffffff
