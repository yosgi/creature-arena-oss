extends SceneTree
# One prologue match per child process. No network listener, only stdin/stdout.
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const Schema = preload("res://server/ws_schema.gd")
const Serde = preload("res://scripts/net/serde.gd")


func _initialize():
	var spec = JSON.parse_string(OS.read_string_from_stdin(65536))
	if not spec is Dictionary:
		quit(1)
		return
	var coop: bool = spec.coop
	var sides := ["a1", "a2"] if coop else ["player","opponent"]
	var seats := []
	var seeds := {}
	for i in 2:
		var team = spec.picks[i]
		if not team is Array or team.is_empty() or team.size() > (6 if spec.has("parties") else 1):
			quit(1)
			return
		var entry := {"side":sides[i],"roster":team}
		# 旧的野外房间只有 spec.field（每席一只）：整席按这一只的阶段开局。
		# 带 parties 时每只按自己的阶段，见下面的席位加成；不能把首发的阶段套到后备身上（玩家反馈：换人牌上出现没收服过的进化形态）。
		if spec.has("field") and not spec.has("parties"):
			var member: Dictionary = spec.field[i]
			entry.start_stage = int(member.stage)
			# 属性倍率不走席位校验（席位加成上限 1.25，而 15 级以上会超过），开局后和 parties 一样直接套用。
		seats.append(entry)
		seeds[sides[i]] = randi()
	# 合作挑战：对手一方只有一席（一只强化过的首领）时开 2v1；旧房间两席照旧 2v2。
	var foes := ["b1"]
	if coop:
		var rivals: Array = spec.opponents
		if rivals.is_empty() or rivals.size() > 2:
			quit(1)
			return
		foes = ["b1","b2"].slice(0, rivals.size())
		for i in rivals.size():
			var side: String = foes[i]
			seeds[side] = randi()
			seats.append({"side":side,"roster":rivals[i] if rivals[i] is Array else [rivals[i]]})
	var setup := {"mode":("2v2" if foes.size() == 2 else "2v1") if coop else "1v1", "seats":seats}
	# 合作挑战不发伙伴牌（spec.partner_cards = false）：场上每位训练家只有一只主战。
	if spec.has("partner_cards"):
		setup.partner_cards = bool(spec.partner_cards)
	var runner = Runner.new(Factory.create)
	runner.prepare(randi(), seeds, setup)
	if not runner.sim.match_issues.is_empty():
		quit(1)
		return
	# Validate and freeze the room's gates before AI, snapshots or card inputs.
	if spec.get("gates", []).size() != seats.size():
		quit(1)
		return
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var team: Array = runner.sim.teams[seat.side]
		if team.size() != seat.roster.size():
			quit(1)
			return
		for j in team.size():
			var unit = runner.sim.units[team[j]]
			var gates: Array = spec.gates[i]
			if unit.creature_id != seat.roster[j] or gates.size() < int(unit.max_evolution_stage) - 1:
				quit(1)
				return
			if spec.has("field") and i < spec.field.size():
				# 野外对战：每只队员用 parties 里自己的阶段和等级倍率（后备不再借首发的数值）；
				# 野生体力按出战数量调整；旧房间没有 parties 时退回 field[i]。
				var member: Dictionary = spec.field[i]
				if spec.has("parties") and i < spec.parties.size() and j < spec.parties[i].size():
					member = spec.parties[i][j]
				# mult 由 growth.stat_multiplier 算好（10 级后每级 +1.5%，封顶 1.48）；旧房间没有这个字段时按每级 +2%。
				var boost := float(member.get("mult", 1.0 + (int(member.level) - 1) * 0.02))
				runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id),
					{"start_stage":int(member.stage), "stat_mult":{"hp":boost * float(member.get("health",1)), "attack":boost, "defense":boost}})
			elif spec.has("parties"):
				var member: Dictionary = spec.parties[i][j]
				var boost := float(member.get("mult", 1.0 + (int(member.level) - 1) * 0.02))
				# strength：攻击额外倍率（合作挑战里的首领用，trials.COOP_STRENGTH），缺省 1。
				var bonus := {"start_stage":int(member.stage), "stat_mult":{
					"hp":boost * float(member.get("health",1)), "attack":boost * float(member.get("strength",1)), "defense":boost}}
				runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id), bonus)
			unit.evolution_gates = gates
	# 冒险按每只伙伴的存档形态重设阶段，发生在初始发牌之后；重建最终形态的专属绝招牌。
	for side in runner.sim.sides:
		runner.sim.rules.ensure_signature_cards(runner.sim, side)
	var enemy: String = "b1" if coop else "opponent"
	var phase := false
	if spec.has("terrain"):
		runner.apply_opening_terrain(spec.terrain, enemy)
	# 野外对战（spec.field）的第二席是野生伙伴，没有训练家：不开出牌 AI，也不收它的出牌指令。
	# 护盾、进化、伙伴、换人都是训练家的牌；它自己的招式（含满级后自动放的绝招）仍由单位 AI 照常驱动。
	var wild: bool = spec.has("field")
	var auto_seats := [false, bool(spec.get("solo",false)) and not wild]
	if auto_seats[1]:
		runner.enable_tactics(sides[1], "default")
	if coop:
		for side in foes:
			runner.enable_tactics(side,"default")
	while true:
		var raw := OS.read_string_from_stdin()
		if raw.is_empty():
			break
		var cmd = Serde.from_json(raw)
		if not cmd is Dictionary:
			break
		if spec.get("scripted_defeat", false) and float(cmd.delta) > 0:
			var target = runner.sim.get_active_unit(sides[0])
			var attacker = runner.sim.get_active_unit(enemy)
			if target != null and attacker != null:
				if target.state == "entering":
					runner.sim.set_unit_state(target, "idle", "")
				for uid in runner.sim.teams[sides[0]]:
					if uid != target.id:
						runner.sim.units[uid].hp = 0
				runner.sim._status_damage(target, "wave", target.hp, attacker.id)
		for i in 2:
			var ai := bool(cmd.get("assist", [false,false])[i]) or (i == 1 and bool(spec.get("solo",false)))
			if wild and i == 1:
				ai = false
			if ai != auto_seats[i]:
				runner.sim.set_tactics(sides[i], ai)
				auto_seats[i] = ai
		if spec.has("phase") and not phase:
			var boss = runner.sim.get_active_unit(enemy)
			if boss != null and boss.is_alive() and boss.hp_ratio() <= 0.5:
				phase = true
				runner.apply_opening_terrain(spec.phase, enemy)
				runner.sim.apply_shield(boss, 3.0, 0.35)
				boss.signature_charge = 1.0
		var rejections := [[],[]]
		for action in cmd.cards:
			var idx := int(action.seat)
			if wild and idx == 1:
				continue
			var card: Dictionary = action.card
			card.t = "play_card"
			card.seq = 1
			if Schema.validate(card) != "" or not card.get("target") is Dictionary:
				continue
			if spec.has("parties") and str(card.card_id).contains("evolve"):
				continue
			var result = runner.try_play(sides[idx],card.card_id,card.target)
			if not result.ok:
				rejections[idx].append({"type":"card_rejected","card_id":card.card_id,"side":sides[idx],"reason":result.reason})
		runner.advance(float(cmd.delta))
		var events = runner.drain()
		var packets := []
		for i in 2:
			var stream = Runner.filter_events(events,sides[i])
			stream.append_array(rejections[i])
			var state: Dictionary = runner.snapshot_for(sides[i])
			var active = runner.sim.get_active_unit(sides[i])
			if active == null or active.is_final_stage() or active.evolution_lock() > 0:
				state.hand = state.hand.filter(func(card): return card.kind != "evolve")
			packets.append({"side":sides[i],"state":state,"events":stream})
		print("@battle",Serde.to_json({"packets":packets,"winner":runner.winner_team(),"phase":phase}))
		if runner.is_over():
			break
	quit()
