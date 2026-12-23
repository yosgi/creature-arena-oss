extends SceneTree
# 冒险数值探针：按 referee.gd 的同一套席位加成、场地与半血阶段规则，双方都交给战术 AI，
# 批量结算胜率与对局时长。输入由 balance_report.py 生成。
# godot --headless --path . -s adventure/tools/balance_probe.gd -- <cases.json> <out.json>
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const GymRules = preload("res://scripts/battle/gym_rules.gd")

const STEP := 0.075
const LIMIT := 480.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var cases = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out := []
	for c in cases:
		var wins := 0
		var draws := 0
		var total := 0.0
		var left := 0.0
		var issues := ""
		for n in int(c.get("seeds", 8)):
			var r := _run(c, 1000 + n * 7919)
			if r.has("issue"):
				issues = r.issue
				break
			wins += int(r.winner == "A")
			draws += int(r.winner == "draw")
			total += float(r.time)
			left += float(r.left)
		var played := maxi(1, int(c.get("seeds", 8)))
		out.append({"name": c.name, "wins": wins, "draws": draws, "games": played,
			"mean_time": total / played, "hp_left": left / played, "issue": issues})
		print("PROBE %s %d/%d draws=%d t=%.1f hp_left=%.2f %s" % [c.name, wins, played, draws, total / played, left / played, issues])
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()


func _run(c: Dictionary, seed: int) -> Dictionary:
	var coop: bool = c.parties.size() > 2
	# 合作挑战现在是两名训练家对一只首领（parties 只有 3 组，2v1）；旧口径带第四组帮手时仍按 2v2 跑。
	var duo_foes: bool = c.parties.size() > 3
	var sides := (["a1", "b1", "a2", "b2"] if duo_foes else ["a1", "b1", "a2"]) if coop else ["player", "opponent"]
	# parties 顺序与 trials.py 相同：玩家方在前，对手在第三位，合作时的帮手在第四位。
	var order := ([0, 2, 1, 3] if duo_foes else [0, 2, 1]) if coop else [0, 1]
	var seats := []
	var seeds := {}
	for k in sides.size():
		var party: Array = c.parties[order[k]]
		seats.append({"side": sides[k], "roster": party.map(func(m): return m.family)})
		seeds[sides[k]] = seed + k
	var runner = Runner.new(Factory.create)
	var setup := {"mode": ("2v2" if duo_foes else "2v1") if coop else "1v1", "seats": seats}
	if c.has("partner_cards"):
		setup.partner_cards = bool(c.partner_cards)
	runner.prepare(seed, seeds, setup)
	if not runner.sim.match_issues.is_empty():
		return {"issue": str(runner.sim.match_issues)}
	for k in sides.size():
		var party: Array = c.parties[order[k]]
		var team: Array = runner.sim.teams[sides[k]]
		for j in team.size():
			var unit = runner.sim.units[team[j]]
			var m: Dictionary = party[j]
			# 候选规则（level_step）优先；否则用 growth.stat_multiplier 算好的 mult，与 referee.gd 一致。
			var boost := 1.0 + (int(m.level) - 1) * float(c.level_step) if c.has("level_step") \
				else float(m.get("mult", 1.0 + (int(m.level) - 1) * 0.02))
			runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id), {
				"start_stage": int(m.stage), "stat_mult": {"hp": boost * float(m.get("health", 1)), "attack": boost * float(m.get("strength", 1)), "defense": boost}})
			unit.evolution_gates = [5, 10]
	var enemy: String = "b1" if coop else "opponent"
	if str(c.get("terrain", "")) != "":
		runner.apply_opening_terrain(c.terrain, enemy)
	if str(c.get("gym", "")) != "":
		runner.sim.gym = GymRules.create(str(c.gym))
	for side in sides:
		# 野外对战（wild）的对手没有训练家，不开出牌 AI（和 referee.gd 一致）。
		if side == enemy and bool(c.get("wild", false)):
			continue
		runner.enable_tactics(side, "default")
	var phased := false
	var t := 0.0
	while not runner.is_over() and t < LIMIT:
		if str(c.get("phase", "")) != "" and not phased:
			var boss = runner.sim.get_active_unit(enemy)
			if boss != null and boss.is_alive() and boss.hp_ratio() <= 0.5:
				phased = true
				runner.apply_opening_terrain(c.phase, enemy)
				runner.sim.apply_shield(boss, 3.0, 0.35)
				boss.signature_charge = 1.0
		runner.advance(STEP)
		runner.drain()
		t += STEP
	var hp := 0.0
	var mx := 0.0
	for side in (["a1", "a2"] if coop else ["player"]):
		for uid in runner.sim.teams[side]:
			var u = runner.sim.units[uid]
			hp += maxf(0.0, float(u.hp))
			mx += float(u.max_hp)
	return {"winner": runner.winner_team() if runner.is_over() else "draw", "time": t, "left": hp / maxf(1.0, mx)}
