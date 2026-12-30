extends SceneTree
# One prologue match per child process. No network listener, only stdin/stdout.
const Runner = preload("res://server/battle_runner.gd")
const Factory = preload("res://server/battle_sim_factory.gd")
const Schema = preload("res://server/ws_schema.gd")
const Serde = preload("res://scripts/net/serde.gd")
const BattleUnit = preload("res://scripts/battle/battle_unit.gd")
const BattleConfig = preload("res://scripts/battle/battle_config.gd")
const TacticsAI = preload("res://scripts/battle/tactics_ai.gd")
const StoryStand = preload("res://scripts/battle/story_stand.gd")
const Comeback = preload("res://scripts/battle/comeback.gd")
const Tandem = preload("res://scripts/battle/tandem.gd")
const TimedPress = preload("res://scripts/battle/timed_press.gd")
const GymRules = preload("res://scripts/battle/gym_rules.gd")
const Loc = preload("res://scripts/i18n/loc.gd")
const BattleText = preload("res://scripts/ui/battle_text.gd")
# Longest line from the bridge. Godot reads 1024 bytes by default and cuts the rest: the card presses
# collected during one slow step are longer than that.
const LINE := 65536


func _initialize():
	Loc.set_locale("zh_CN")
	var spec = JSON.parse_string(OS.read_string_from_stdin(LINE))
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
		# An old wild room only has spec.field, one partner for each seat: the whole seat uses its
		# stage.
		# With parties every partner has its own stage (see the seat bonus below). Reserves must not
		# take the stage of the lead, or the switch cards would show forms the player never had.
		if spec.has("field") and not spec.has("parties"):
			var member: Dictionary = spec.field[i]
			entry.start_stage = int(member.stage)
			# Attribute factors skip the seat check, whose cap of 1.25 is exceeded from level 15 on. They
			# are applied after the start, as with parties.
		seats.append(entry)
		seeds[sides[i]] = randi()
	# Shared challenge: with a single opposing seat (one stronger boss) start 2v1; old rooms with
	# two seats stay 2v2.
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
	# Shared challenges deal no partner cards (spec.partner_cards = false), so every trainer has one
	# main partner on the field.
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
				# Wild battle: every partner uses the stage and factor of its own entry in parties.
				# Wild health depends on how many partners fight. Old rooms without parties fall back to
				# field[i].
				var member: Dictionary = spec.field[i]
				if spec.has("parties") and i < spec.parties.size() and j < spec.parties[i].size():
					member = spec.parties[i][j]
				# mult comes from growth.stat_multiplier (+1.5% per level past 10, at most 1.48). Old rooms
				# without it use +2% per level.
				var boost := float(member.get("mult", 1.0 + (int(member.level) - 1) * 0.02))
				runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id),
					{"start_stage":int(member.stage), "stat_mult":{"hp":boost * float(member.get("health",1)),
						# strength: extra attack factor, used by wild partners when the AI companion joins; 1 by
						# default.
						"attack":boost * float(member.get("strength",1)), "defense":boost}})
			elif spec.has("parties"):
				var member: Dictionary = spec.parties[i][j]
				var boost := float(member.get("mult", 1.0 + (int(member.level) - 1) * 0.02))
				# strength: extra attack factor, used by the boss of a shared challenge
				# (trials.COOP_STRENGTH); 1 by default.
				var bonus := {"start_stage":int(member.stage), "stat_mult":{
					"hp":boost * float(member.get("health",1)), "attack":boost * float(member.get("strength",1)), "defense":boost}}
				runner.sim._apply_seat_bonus(unit, runner.sim.config.creature(unit.creature_id), bonus)
			unit.evolution_gates = gates
	# The adventure sets each partner's stage from its save after the first cards are dealt, so the
	# ultimate card of a final form is built again.
	for side in runner.sim.sides:
		runner.sim.rules.ensure_signature_cards(runner.sim, side)
	var enemy: String = "b1" if coop else "opponent"
	var phase := false
	if spec.has("terrain"):
		runner.apply_opening_terrain(spec.terrain, enemy)
	# The second seat of a wild battle (spec.field) is a wild partner without a trainer: no AI for
	# cards, and its card commands are ignored.
	# Shield, evolution, partner and switch are cards of a trainer. Its own moves, including the
	# automatic ultimate, are still driven by the unit AI.
	var wild: bool = spec.has("field")
	# Story battle: the opponent cannot be beaten until help arrives (see story_stand.gd).
	if spec.get("stand") is Dictionary:
		runner.sim.story = StoryStand.new(sides[0], enemy, spec.stand)
	# Arena rules of gym leaders: rising tide, changing wind, the lunch box (see gym_rules.gd).
	if spec.has("gym"):
		runner.sim.gym = GymRules.create(String(spec.gym))
	# Partners that may evolve during the battle, decided by the server. Opponents never carry the entry.
	var comeback = Comeback.new()
	runner.sim.comeback = comeback
	if spec.has("parties"):
		for i in mini(2, spec.parties.size()):
			if sides[i] != enemy:
				comeback.allow(sides[i], spec.parties[i])
	var timed = TimedPress.new()
	runner.sim.timed = timed
	var waiting := []   # cards pressed while the field stands still
	var tandem := Tandem.new()
	var next_n := {}    # side -> number of the last word about who comes next
	var auto_seats := [false, bool(spec.get("solo",false)) and not wild]
	var joined := false
	if auto_seats[1]:
		runner.enable_tactics(sides[1], "default")
	if coop:
		for side in foes:
			runner.enable_tactics(side,"default")
	while true:
		var raw := OS.read_string_from_stdin(LINE)
		if raw.is_empty():
			break
		var cmd = Serde.from_json(raw)
		if not cmd is Dictionary:
			break
		if wild and not joined and cmd.get("join") is Array and not cmd.join.is_empty():
			_add_wild_ally(runner.sim, cmd.join, spec.gates[0])
			sides[1] = "a2"
			joined = true
			comeback.allow("a2", cmd.join)
		var partners := []   # trainers who are there and want timed cards: two of them can use their ultimates together
		for i in 2:
			var ai := bool(cmd.get("assist", [false,false])[i]) or (i == 1 and bool(spec.get("solo",false)) and not wild)
			if wild and not joined and i == 1:
				ai = false
			if ai:
				runner.sim.next_up.erase(sides[i])   # the choice of a trainer who is away steers nobody
			if ai != auto_seats[i]:
				runner.sim.set_tactics(sides[i], ai)
				auto_seats[i] = ai
			# Nobody is watching a seat played by the AI: its moment waits for the trainer.
			if ai:
				comeback.absent[sides[i]] = true
			else:
				comeback.absent.erase(sides[i])
			# The same for timed cards; a wild partner has nobody to press either.
			var timing: Array = cmd.get("timing", [])
			if ai or i >= timing.size() or not timing[i] is Dictionary or (wild and not joined and i == 1):
				timed.leave(sides[i])
			else:
				timed.seat(sides[i], str(timing[i].get("mode", "on")), bool(timing[i].get("known", false)))
				if str(timing[i].get("mode", "on")) != "off":
					partners.append(sides[i])
		# Whom a trainer wants next (shared-hand.js). Only somebody of the own team; whether they can come is asked when the
		# active one has fainted.
		for word in cmd.get("next_up", []):
			var side: String = sides[int(word.seat)]
			if not (wild and not joined and int(word.seat) == 1) and str(word.unit) in runner.sim.teams.get(side, []):
				runner.sim.next_up[side] = str(word.unit)
				next_n[side] = int(word.n)
		# "No press this time", from the page of that seat (game/timing.js). Before the cards, as it was said before them.
		for word in cmd.get("passes", []):
			timed.let_go(runner.sim, sides[int(word.seat)], int(word.prompt))
		if spec.has("phase") and not phase:
			var boss = runner.sim.get_active_unit(enemy)
			if boss != null and boss.is_alive() and boss.hp_ratio() <= 0.5:
				phase = true
				runner.apply_opening_terrain(spec.phase, enemy)
				runner.sim.apply_shield(boss, 3.0, 0.35)
				boss.signature_charge = 1.0
		var still: bool = comeback.frozen() or timed.is_standing()
		if not still:
			tandem.tick(runner.sim, partners)
		var rejections := [[],[]]
		waiting.append_array(cmd.cards)
		var actions := waiting
		if not still:
			waiting = []
		else:
			# Only the answer to the hit that brought the evolution on, or that is about to beat a creature, is played at
			# once (timed_press.gd).
			var answer := func(action) -> bool:
				var side: String = sides[int(action.seat)]
				return timed.answers(side, str(runner.sim.rules.find_card(side, str(action.card.get("card_id", ""))).get("kind", "")))
			actions = waiting.filter(answer)
			waiting = waiting.filter(func(action): return not answer.call(action)).slice(-8)
		for action in actions:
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
			# Too late for the creature it was meant for: nothing is spent, and whoever came in gets no shield.
			if timed.missed(sides[idx], card.get("timed")):
				rejections[idx].append({"type":"card_rejected","card_id":card.card_id,"side":sides[idx],"reason":"target_fainted"})
				continue
			# Both ultimates at once: the first press waits for the friend's.
			var own_card: Dictionary = runner.sim.rules.find_card(sides[idx], str(card.card_id))
			if own_card.get("kind") == "signature" and str(own_card.unit_id) == str(runner.sim.active.get(sides[idx], "")) and tandem.press(runner.sim, partners, sides[idx]):
				continue
			# Lightweight hand controls ask the referee to aim at the live state.
			if card.target.get("auto_aim", false) == true:
				var held: Dictionary = runner.sim.rules.find_card(sides[idx], card.card_id)
				var caster = runner.sim.get_active_unit(sides[idx])
				if held.get("kind") == "signature" and caster != null:
					var aim: Dictionary = runner.sim.best_signature_aim(caster, str(held.move_id))
					card.target = {"point":aim.get("point", card.target.get("point", caster.position))}
			var kind := str(runner.sim.rules.find_card(sides[idx], card.card_id).get("kind", ""))
			var own := str(runner.sim.active.get(sides[idx], ""))
			var result = runner.try_play(sides[idx],card.card_id,card.target)
			if result.ok:
				timed.played(runner.sim, sides[idx], kind, own if kind == "swap" else str(card.target.get("unit_id", own)), card.get("timed"))
			else:
				rejections[idx].append({"type":"card_rejected","card_id":card.card_id,"side":sides[idx],"reason":result.reason})
		runner.advance(float(cmd.delta))
		var events = runner.drain()
		var together: Dictionary = tandem.state(runner.sim, partners)
		var packets := []
		for i in 2:
			var stream = Runner.filter_events(events,sides[i])
			stream.append_array(rejections[i])
			var state: Dictionary = runner.snapshot_for(sides[i])
			var active = runner.sim.get_active_unit(sides[i])
			if active == null or active.is_final_stage() or active.evolution_lock() > 0:
				state.hand = state.hand.filter(func(card): return card.kind != "evolve")
			var packet := {"side":sides[i],"state":state,"events":stream}
			# The page draws the hand, because the arena fills the picture. Only seats with a human need
			# it.
			if i == 0 or joined or not bool(spec.get("solo",false)):
				# Names in the language of this seat. The simulation itself never reads the locale.
				Loc.set_locale(str(cmd.get("locales", ["zh_CN", "zh_CN"])[i]))
				packet.controls = _hand_controls(runner.sim, sides[i], state.hand)
				# Who has pressed waits; who has a lit card is asked for nothing else until that is over (busy).
				var whose := "" if together.first == "" else "me" if together.first == sides[i] or together.answered else "friend"
				packet.controls.tandem = {"on":together.on, "first":whose, "left":together.left, "busy":sides[i] in together.busy, "pair":partners.size() == 2}
				packet.controls.next = {"unit":str(runner.sim.next_up.get(sides[i], "")), "n":int(next_n.get(sides[i], 0))}
			packets.append(packet)
		print("@battle",Serde.to_json({"packets":packets,"winner":runner.winner_team(),"phase":phase,"joined":joined,
			"evolved":comeback.done.map(func(uid): return [sides.find(runner.sim.units[uid].side), runner.sim.units[uid].slot]),
			"timed":timed.known.keys().map(func(side): return sides.find(side))}))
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
				if kind == "swap" and sim.units[entry.unit_id].state != "benched":
					continue   # fainted, or out on the field as a partner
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
	var energy: Dictionary = sim.get_side_state(side)
	# progress is the part of the next energy ball that is already charged, 0 while all are full.
	return {"cards":cards, "roster":roster, "energy":energy.pokeballs,
		"progress":clampf(snappedf(float(energy.pokeball_progress), 0.001), 0.0, 0.999),
		"maxEnergy":int(sim.config.section("resources").get("pokeballs",{}).get("max",5)),
		"active":str(sim.active.get(side,""))}
