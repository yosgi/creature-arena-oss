extends SceneTree
# One prologue match per child process. No network listener, only stdin/stdout.
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const Schema = preload("res://server/ws_schema.gd")
const Serde = preload("res://scripts/net/serde.gd")
const BattleUnit = preload("res://scripts/battle/battle_unit.gd")
const BattleConfig = preload("res://scripts/battle/battle_config.gd")
const TacticsAI = preload("res://scripts/battle/tactics_ai.gd")
const Loc = preload("res://scripts/i18n/loc.gd")
const BattleText = preload("res://scripts/ui/battle_text.gd")


func _initialize():
	Loc.set_locale("zh_CN")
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
					{"start_stage":int(member.stage), "stat_mult":{"hp":boost * float(member.get("health",1)),
						# strength：攻击额外倍率（AI 同伴一起打时的野生伙伴用），缺省 1。
						"attack":boost * float(member.get("strength",1)), "defense":boost}})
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
	var joined := false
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
		if wild and not joined and cmd.get("join") is Array and not cmd.join.is_empty():
			_add_wild_ally(runner.sim, cmd.join, spec.gates[0])
			sides[1] = "a2"
			joined = true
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
			var ai := bool(cmd.get("assist", [false,false])[i]) or (i == 1 and bool(spec.get("solo",false)) and not wild)
			if wild and not joined and i == 1:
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
			if wild and not joined and idx == 1:
				continue
			var card: Dictionary = action.card
			card.t = "play_card"
			card.seq = 1
			if Schema.validate(card) != "" or not card.get("target") is Dictionary:
				continue
			if spec.has("parties") and str(card.card_id).contains("evolve"):
				continue
			# Lightweight hand controls ask the referee to aim at the live state.
			if card.target.get("auto_aim", false) == true:
				var held: Dictionary = runner.sim.rules.find_card(sides[idx], card.card_id)
				var caster = runner.sim.get_active_unit(sides[idx])
				if held.get("kind") == "signature" and caster != null:
					var aim: Dictionary = runner.sim.best_signature_aim(caster, str(held.move_id))
					card.target = {"point":aim.get("point", card.target.get("point", caster.position))}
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
			var packet := {"side":sides[i],"state":state,"events":stream}
			if joined or not bool(spec.get("solo",false)):
				packet.controls = _hand_controls(runner.sim, sides[i], state.hand)
			packets.append(packet)
		print("@battle",Serde.to_json({"packets":packets,"winner":runner.winner_team(),"phase":phase,"joined":joined}))
		if runner.is_over():
			break
	quit()


# Add a real seat to the live simulation. Existing unit IDs, HP, positions,
# timers, projectiles and random streams stay intact.
func _add_wild_ally(sim, party: Array, gates: Array) -> void:
	var side := "a2"
	sim.mode = "2v1"
	sim.sides.insert(1, side)
	sim.side_teams[side] = "A"
	sim.arena.set_side_flipped(side, false)
	var draw := RandomNumberGenerator.new()
	draw.seed = sim.derive_seed(randi(), "draw:" + side)
	sim.draw_rng[side] = draw
	sim._tactics[side] = TacticsAI.new(side)
	sim._tactics_enabled[side] = false
	sim._tactics_profile[side] = "default"
	sim.active[side] = ""
	sim.partner[side] = ""
	var report: Dictionary = sim.battle_report.snapshot()
	var roster: Array[String] = []
	for slot in party.size():
		var member: Dictionary = party[slot]
		var family := str(member.family)
		var u = BattleUnit.new()
		u.setup("%s_%d" % [side, slot], side, slot, family, sim.config.creature(family), sim._scale_defaults())
		var boost := float(member.get("mult", 1.0))
		sim._apply_seat_bonus(u, sim.config.creature(family), {"start_stage":int(member.stage),
			"stat_mult":{"hp":boost * float(member.get("health", 1)), "attack":boost, "defense":boost}})
		u.evolution_gates = gates
		u.team = "A"
		u.facing = Vector2.UP
		u.position = sim.arena.clamp_unit(sim.arena.spawn_point(side), u.radius)
		sim.units[u.id] = u
		sim._prev_positions[u.id] = u.position
		roster.append(u.id)
	sim.teams[side] = roster
	sim.battle_report.restore(report, sim.units, sim.sides)
	sim.rules.ensure_sides(sim)
	sim.rules.ensure_signature_cards(sim, side)
	sim._send_in(side, roster[0])
	# Once the helper is present, both humans handle their own active creature.
	sim.partner_cards_enabled = false
	for seat in sim.sides:
		sim.rules.ensure_fixed_cards(sim, seat)


# The second local player needs only private, server-validated card controls.
# Sending these with their own snapshot avoids loading a second renderer.
func _hand_controls(sim, side: String, hand: Array) -> Dictionary:
	var active = sim.get_active_unit(side)
	var cards: Array = []
	for card in hand:
		var kind := str(card.kind)
		if sim.teams.get(side, []).size() == 1 and kind in ["swap", "partner"]:
			continue
		if kind == "evolve":
			continue # Adventure evolution happens outside battle.
		var id := str(card.card_id)
		var targets: Array = []
		var charge: Dictionary = {}
		var title: String = Loc.t("battle.card.short." + kind)
		if kind == "signature":
			if active == null or card.unit_id != active.id or not active.is_final_stage():
				continue
			title = BattleText.resolve(BattleText.move_ref(str(card.move_id), sim.config.data))
			var point: Vector2 = active.position
			var foe = sim.primary_enemy(side, active.position)
			if foe != null:
				point = foe.position
			var check: Dictionary = sim.can_play_card(side, id, {"point":point})
			var progress := clampf(active.signature_charge, 0.0, 1.0)
			var cycle := BattleConfig.signature_charge_seconds(sim.config.card("signature"),
				sim.config.section("combat"), active.evolution_stage, active.speed, sim.config.move(active.signature_move_id))
			var remaining: float = (active.signature_cooldown + (1.0 - progress) * cycle) * sim.move_cooldown_time_multiplier(active)
			charge = {"percent":clampi(floori(progress * 100.0 + 0.00001),0,100),
				"seconds":ceili(maxf(0.0,remaining))}
			targets.append({"target":{"point":point,"auto_aim":true}, "ok":check.get("ok",false), "reason":check.get("reason","")})
		else:
			for entry in sim.card_targets(side, id):
				# Like the original hand, shields target the active unit;
				# swapping offers each living reserve independently.
				if kind == "shield" and (active == null or entry.unit_id != active.id):
					continue
				if kind == "swap" and entry.reason == "fainted":
					continue
				targets.append({"target":{"unit_id":entry.unit_id}, "name":Loc.t(entry.name_key),
					"ok":entry.ok, "reason":entry.reason})
		var control := {"id":id, "kind":kind, "title":title,
			"cost":sim.get_card_cost(id, side), "targets":targets}
		if not charge.is_empty():
			control.charge = charge
		cards.append(control)
	var roster: Array = []
	for uid in sim.teams.get(side, []):
		var unit = sim.units.get(uid)
		if unit == null:
			continue
		var creature: Dictionary = sim.config.creature(unit.creature_id)
		var stage: Dictionary = BattleUnit.stage_entry(creature, unit.evolution_stage)
		var sprite := str(stage.get("sprite_dir", creature.get("sprite_dir", "")))
		var form := sprite.get_file() if not sprite.is_empty() else str(unit.form_id)
		roster.append({"id":uid, "name":BattleText.resolve(BattleText.unit_ref(unit, sim.config.data)),
			"form":form, "hp":unit.hp, "maxHp":unit.max_hp, "active":active != null and active.id == uid})
	return {"cards":cards, "roster":roster, "energy":sim.get_side_state(side).pokeballs,
		"maxEnergy":int(sim.config.section("resources").get("pokeballs",{}).get("max",5)),
		"active":str(sim.active.get(side,""))}
