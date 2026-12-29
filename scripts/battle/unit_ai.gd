extends RefCounted

# AI of every unit on the field, driven by role profiles from the config. This file owns the memory of each unit, the order
# in which options are tried every tick, and the choice and start of attacks. The options live in modules that take the
# AI as first argument:
# - unit_targeting: which enemy or barrel to attack; unit_steering: where to stand and how to walk there.
# - threat_dodging: walking out of danger; skill_reactions: answering an enemy move with a move.
# - support_moves: healing, statuses and partner skills; dash_runner: the steps of a dash.
# All randomness comes from sim.rng. State changes go through sim.set_unit_state so that ai_state_changed is emitted.
# Sides are always compared by team; the unit's own side is preferred when helping allies.
# Movement reads only u.move_style. u.role drives RoleTactics, which supplies an intent before attacking and moving.
# Constants here are behaviour ratios and reaction times. Costs, damage and durations all come from the config.
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const RoleTactics := preload("res://scripts/battle/role_tactics.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const UnitTargeting := preload("res://scripts/battle/unit_targeting.gd")
const UnitSteering := preload("res://scripts/battle/unit_steering.gd")
const ThreatDodging := preload("res://scripts/battle/threat_dodging.gd")
const DashRunner := preload("res://scripts/battle/dash_runner.gd")
const SkillReactions := preload("res://scripts/battle/skill_reactions.gd")
const SupportMoves := preload("res://scripts/battle/support_moves.gd")

const TIME_EPSILON := 0.000001
const SKILL_EVADE_SLIDE := 0.16
const ADVENTURE_APPROACH_SECONDS := 0.58
const ADVENTURE_APPROACH_RETRY := 2.8
# Extra gap kept from other units, in pixels.
const BODY_GAP := 2.0
const HOLD_HYSTERESIS := 12.0
# Minimum distance of a goal from the border, in pixels beyond the unit's radius.
const WALL_MARGIN := 14.0
# A ranged unit closer than preferred_range x this uses a ready melee move first.
const MIN_FIRE_RATIO := 0.45
const DASH_HIT_EDGE := 6.0
const MELEE_REPLY_GRACE := 0.16
const PARRY_GRACE := 0.24
const ZONE_EXIT_MARGIN := 4.0

const UtilityMoves := SupportMoves.UtilityMoves

var _memory: Dictionary = {}  # unit_id -> AI memory of that unit
var roles = RoleTactics.new()  # Role tactics, with its own memory per unit


func _mem(u) -> Dictionary:
	if not _memory.has(u.id):
		_memory[u.id] = {
			"heading": Vector2.ZERO, "moving": false,
			"blocked_time": 0.0, "detour_until": -1, "detour_dir": Vector2.ZERO,
			"holding": false, "hold_target": "",
			"direct_holding": false, "direct_target": "", "direct_mode": "",
			"step_goal": Vector2.ZERO, "step_until": -1, "next_step_tick": -1,
			"anchor": "", "goal_rel": Vector2.ZERO, "has_goal": false,
			"decide_tick": -1, "retarget_tick": -1, "target": "",
			"strafe_sign": 1.0 if u.team == "A" else -1.0,
			"retreat_armed": true,
			"pressing": false, "press_until_tick": -1,
			"chase_time": 0.0,
			"barrel_focus": 0.0, "barrel_giveup": 0.0,
			"dash": {},
			"seen": {},  # projectile / warned area id -> {react, at_tick, sign}
			"zone_plan": {}, "pursuit": {}, "riposte": "",
		}
	return _memory[u.id]


# Drops the memory of a unit that left the field or fainted.
func forget(unit_id: String) -> void:
	_memory.erase(unit_id)
	roles.forget(unit_id)


# Sleep or stun: cancels a dash in progress. The sim has already cleared the windup.
func interrupt(u) -> void:
	if _memory.has(u.id):
		_memory[u.id]["dash"] = {}
		_memory[u.id].erase("dash_followup")
		_memory[u.id]["moving"] = false


# Cancels a dash (identity knockback, blink or signature start) and returns whether there was one.
func cancel_dash(u) -> bool:
	if not _memory.has(u.id):
		return false
	_memory[u.id].erase("dash_followup")
	if (_memory[u.id]["dash"] as Dictionary).is_empty():
		return false
	_memory[u.id]["dash"] = {}
	_memory[u.id]["moving"] = false
	return true


# Called by the sim once per tick for every unit on the field.
func update(sim, u, dt: float) -> void:
	var attack_time := dt * (2.0 if u.has_status("mirror_transform") else 1.0)
	_tick_move_cooldowns(u, attack_time / sim.move_cooldown_time_multiplier(u))
	u.action_cooldown = maxf(0.0, u.action_cooldown - attack_time)
	var mem := _mem(u)
	if float(mem["barrel_giveup"]) > 0.0:
		mem["barrel_giveup"] = maxf(0.0, float(mem["barrel_giveup"]) - dt)
	if sim.is_clashing(u.id) or UltimatePatterns.sky_flight_active(sim, u):
		mem["moving"] = false
		return
	if u.state == "channeling":
		# Stand still while channelling a signature; the sim keeps the time and resolves it.
		mem["moving"] = false
		return
	if u.state == "entering":
		mem["moving"] = false
		u.action_time_left -= dt
		if u.action_time_left <= TIME_EPSILON:
			u.action_time_left = 0.0
			sim.set_unit_state(u, "idle", "")
			sim.identity.on_enter(sim, u)
		return
	if u.state == "recovering":
		u.action_time_left = maxf(0.0, u.action_time_left - dt)
		if u.action_time_left > TIME_EPSILON:
			return
		sim.set_unit_state(u, "idle", u.target_id)
	# Under control: neither move nor act. A windup still completes during a paralysis stop; sleep and stun have already
	# interrupted it.
	if u.state != "attacking" and sim.is_incapacitated(u):
		mem.erase("dash_followup")
		mem["moving"] = false
		if u.state != "idle":
			sim.set_unit_state(u, "idle", u.target_id)
		return
	# During forced movement (knockback or an identity burst): no turning, walking or decisions. A windup keeps counting.
	if sim.identity.is_displaced(u):
		mem["moving"] = false
		if u.state != "attacking":
			return
	if u.state == "attacking":
		mem["moving"] = false
		if not (mem["dash"] as Dictionary).is_empty():
			_dash_step(sim, u, dt)
			return
		var mv: Dictionary = sim.config.move(u.current_move_id)
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, u.current_move_id)
		if float(mv.get("dash_miss_recovery", 0.0)) <= 0.0 and not AttackPatterns.locks_facing(profile):
			var tpos := UnitTargeting.target_pos(sim, u.target_id)
			if tpos.x > -9000.0:
				UnitSteering.face(u, tpos)
		u.action_time_left -= dt
		if u.action_time_left > TIME_EPSILON:
			return
		u.action_time_left = 0.0
		if String(mv.get("kind", "")) == "dash":
			_start_dash(sim, u, mv)
			return
		# The windup ended: resolve it, then decide the next step on the same tick.
		sim.resolve_attack(u)
		u.current_move_id = ""
		if mv.has("evade_distance"):
			if u.state == "attacking":
				sim.set_unit_state(u, "idle", "")
			return
		if sim.is_over or not u.is_on_field() or u.state == "recovering":
			return
	if DashRunner.try_dash_followup(self, sim, u, mem):
		return
	_think(sim, u, dt)


func _tick_move_cooldowns(u, dt: float) -> void:
	for move_id in u.move_cooldowns.keys():
		var left: float = float(u.move_cooldowns[move_id])
		if left > 0.0:
			var rest: float = left - dt
			u.move_cooldowns[move_id] = rest if rest > TIME_EPSILON else 0.0


# Structural callers also see a usable later move instead of a cooling first slot.
# When none is ready, plan around the earliest cooldown; ties prefer usable reach.
func _pick_move(sim, u, kind: String) -> String:
	var best := ""
	var wait := INF
	var reach := -1.0
	for move_id in u.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		var move_kind := String(mv.get("kind", ""))
		if not (move_kind == kind or (kind == "projectile" and move_kind == "volley")) or float(mv.get("power", 0.0)) <= 0.0:
			continue
		var left := _cooldown_left(u, move_id)
		var r := float(mv.get("range", 0.0))
		if left < wait - TIME_EPSILON or (absf(left - wait) <= TIME_EPSILON and r > reach):
			best = move_id
			wait = left
			reach = r
	return best


func _cooldown_left(u, move_id: String) -> float:
	if move_id == "":
		return INF
	return float(u.move_cooldowns.get(move_id, 0.0))


# The final loadout may replace the moves the stance was designed for. Without a damaging close-range move, do not keep a
# close-range movement style. Only movement changes; role, stance and guarding stay.
func _movement_style(sim, u) -> String:
	if u.move_style in ["melee", "tank"] and _pick_move(sim, u, "melee") == "" and _pick_move(sim, u, "dash") == "" and _pick_move(sim, u, "projectile") != "":
		return "support" if u.role == "supporter" else "ranged"
	return u.move_style


func _profile(sim, u) -> Dictionary:
	return sim.config.move_style(_movement_style(sim, u))


# The other unit on the team: this side's active unit or partner first, else the nearest teammate's unit.
func _ally(sim, u):
	var best = null
	for o in sim.allied_on_field_units(u.side):
		if o.id == u.id:
			continue
		if o.side == u.side:
			return o
		if best == null or u.position.distance_to(o.position) < u.position.distance_to(best.position):
			best = o
	return best


# ---------------------------------------------------------------- main loop

func _think(sim, u, dt: float) -> void:
	var style := _movement_style(sim, u)
	_forget_stale(sim, u)
	var mem := _mem(u)
	# Temporary stances: immobile cannot move, no_attack starts no new action (e.g. withdrawn into a shell).
	var temp: Dictionary = sim.identity.temp_flags(u)
	var no_act: bool = bool(temp.get("no_attack", false)) or sim.training_actions_disabled(u)
	var immobile := bool(temp.get("immobile", false))
	if no_act and immobile:
		UnitSteering.stop(self, u)
		if u.state != "idle":
			sim.set_unit_state(u, "idle", u.target_id)
		return
	# -1) Protect: being targeted, a warned area about to resolve or a projectile about to hit.
	if not no_act and _try_protect(sim, u):
		return
	if not no_act and not immobile and _try_skill_evasion(sim, u):
		return
	if not no_act and u.action_cooldown <= 0.10 and _try_beam_reply(sim, u):
		return
	# 0) Inside an enemy signature area, after the reaction delay: leave first.
	var zone = _zone_threat(sim, u) if not immobile else null
	if zone != null:
		if _flee_zone(sim, u, zone, dt):
			return
	# A dash windup is readable, so the target gets a chance to step off its line.
	var dash_dodge := _dash_dodge_dir(sim, u) if not immobile and sim.effective_speed(u) > TIME_EPSILON else Vector2.ZERO
	if dash_dodge != Vector2.ZERO:
		sim.set_unit_state(u, "seeking", u.target_id)
		_steer(sim, u, dash_dodge, 1.55, INF, dt)
		return
	if not no_act and u.action_cooldown <= MELEE_REPLY_GRACE and _try_melee_reply(sim, u):
		return
	if not immobile and ThreatDodging.try_melee_backstep(self, sim, u):
		return
	if not no_act and SkillReactions.try_riposte(self, sim, u, dt, zone == null and not immobile):
		return
	if not no_act and u.action_cooldown <= PARRY_GRACE and _try_break_enemy_hold(sim, u):
		return
	# 1) Automatic signature: active unit at its final stage, after the player's priority window, with a good target.
	if not no_act and not u.is_partner and _try_auto_signature(sim, u):
		return
	# 2) Partner skill, once per visit.
	if not no_act and u.action_cooldown <= TIME_EPSILON and u.is_partner and not u.partner_skill_used and SupportMoves.try_partner_skill(self, sim, u):
		return
	# Let a ready blade answer incoming fire before the unit spends its next action on utility.
	if not no_act and u.action_cooldown <= PARRY_GRACE and _try_cut_projectiles(sim, u):
		return
	# Adventure utility in the third slot has the same priority as an offensive third move.
	var adventure := _has_adventure_move(u)
	var can_start: bool = not no_act and u.action_cooldown <= TIME_EPSILON and not SupportMoves.partner_holding_for_guard(sim, u)
	if can_start and _try_utility(sim, u, UtilityMoves.ADVENTURE if adventure else UtilityMoves.ALL):
		return
	# 4) Target: chosen at decision times, or at once when the current one becomes invalid.
	var t := UnitTargeting.current_target(self, sim, u, dt)
	if t.is_empty():
		if adventure and can_start and _try_utility(sim, u, UtilityMoves.STANDARD):
			return
		UnitSteering.stop(self, u)
		sim.set_unit_state(u, "idle", "")
		return
	# 5) Incoming projectile: sidestep.
	var dodge := ThreatDodging.projectile_dodge_dir(self, sim, u, true) if not immobile else Vector2.ZERO
	if dodge != Vector2.ZERO:
		sim.set_unit_state(u, "seeking", String(t["id"]))
		_steer(sim, u, dodge, 1.0, INF, dt)
		return
	if not no_act and _try_defense_followup(sim, u, dt, zone == null and not immobile):
		return
	if not no_act and bool(t["attackable"]) and SkillReactions.try_counter(self, sim, u, t, dt, zone == null and not immobile):
		return
	# 5b) Role tactics intent (goal override / hold fire / no retreat). Emits ai_decision when a mode starts.
	var intent: Dictionary = roles.think(sim, u, self, t, dt)
	if not no_act and not immobile and zone == null and not bool(intent.get("hold_fire", false)) \
			and _try_adventure_approach(sim, u, t, dt):
		return
	# Prepare a linked move when its target and cooldown give it a chance to land.
	if can_start and SupportMoves.try_followup_setup(self, sim, u, t):
		return
	# 6) Attack.
	if can_start and bool(t["attackable"]) and (zone != null or not bool(intent.get("hold_fire", false)) or _can_fire_before_reposition(sim, u, t, intent)) \
			and _try_attack(sim, u, t):
		return
	if adventure and can_start and _try_utility(sim, u, UtilityMoves.STANDARD):
		return
	if immobile:
		UnitSteering.stop(self, u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		UnitSteering.face(u, t["pos"])
		return
	if zone != null:
		# No safer reachable route: utilities/attacks above remain available,
		# but do not waste the remaining warning time shuffling inside the blast.
		UnitSteering.stop(self, u)
		sim.set_unit_state(u, "idle", String(t["id"]))
		UnitSteering.face(u, t["pos"])
		return
	if sim.gym != null:
		# Gym field rules: climb a rock before a wave, go upwind after the wind turns, race for the lunch box.
		var spot: Variant = sim.gym.goal(sim, u, t)
		if spot is Vector2:
			intent["goal"] = spot
	if intent.has("goal") and not _goal_in_telegraph(sim, u, Vector2(intent["goal"])):
		_move_direct(sim, u, t, Vector2(intent["goal"]), dt)
		return
	# 7) Movement: pick a short-lived goal at decision times and move to it smoothly in between.
	var edge: float = u.position.distance_to(t["pos"]) - u.radius - float(t["radius"])
	var melee_id := _pick_move(sim, u, "melee")
	if (style == "melee" or style == "tank") and melee_id != "" and edge > float(sim.config.move(melee_id).get("range", 0.0)) * 1.25:
		mem["chase_time"] = float(mem["chase_time"]) + dt
	else:
		mem["chase_time"] = 0.0
	var prof := _profile(sim, u)
	var retreat_at: float = u.preferred_range * float(prof.get("retreat_when_closer_than", 0.0))
	if bool(intent.get("no_retreat", false)):
		retreat_at = 0.0
	if retreat_at > 0.0 and edge < retreat_at:
		if bool(mem["retreat_armed"]):
			mem["retreat_armed"] = false
			mem["decide_tick"] = -1
	elif retreat_at > 0.0 and edge > retreat_at * 1.2:
		mem["retreat_armed"] = true
	if int(sim.tick) >= int(mem["decide_tick"]) or not bool(mem["has_goal"]) or String(mem["anchor"]) != String(t["id"]):
		_decide_goal(sim, u, t)
	elif _goal_in_telegraph(sim, u, _goal_pos(sim, u, t)):
		_decide_goal(sim, u, t)
	_move_to_goal(sim, u, t, dt)


# ---------------------------------------------------------------- targets

func _target_info(sim, target_id: String) -> Dictionary:
	return UnitTargeting.target_info(sim, target_id)


# ---------------------------------------------------------------- attacking

func _has_adventure_move(u) -> bool:
	for move_id in u.move_ids:
		if String(move_id).begins_with("adventure_"):
			return true
	return false


# Adventure fighters take the first valid move tier. Other damage choices
# still use the usual score, including time-sensitive counterattacks.
func _attack_choice(sim, u, t: Dictionary, impact_limit: float = INF, riposte: bool = false, dash_followup: bool = false) -> String:
	var distance: float = u.position.distance_to(t["pos"])
	var edge: float = distance - u.radius - float(t["radius"])
	var enemy = t.get("unit")
	var adventure_order: bool = enemy != null and impact_limit == INF and not riposte \
		and _has_adventure_move(u)
	var basic_id := ""
	var ready_basic := ""
	var best := ""
	var best_score := -INF
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		var kind := String(mv.get("kind", ""))
		if kind not in ["melee", "projectile", "volley", "dash"] or float(mv.get("power", 0.0)) <= 0.0:
			continue
		var adventure_move: bool = String(mid).begins_with("adventure_")
		if adventure_order and basic_id == "" and not adventure_move:
			basic_id = mid
		if dash_followup:
			if not DashRunner.is_dash_followup_move(mid, mv):
				continue
		elif _cooldown_left(u, mid) > TIME_EPSILON:
			continue
		if kind == "dash" and enemy == null:
			continue # Body dashes need a unit target; choose another move for barrels.
		if kind == "dash" and edge < float(mv.get("dash_min_edge", -INF)):
			continue # Authored approach moves can reserve their cooldown at contact.
		var profile: Dictionary = sim.config.attack_pattern(u.form_id, mid)
		var pattern := String(profile.get("kind", ""))
		var contact := kind == "dash" or (kind == "melee" and pattern != "wave") or pattern == "orbiting_blades"
		if riposte and (kind != "melee" or (not profile.is_empty() and pattern not in AttackPatterns.CONTACT)):
			continue
		var reach := AttackPatterns.reach(profile, mv)
		if kind == "melee" and profile.is_empty() and impact_limit < INF and enemy != null and sim.is_close_melee_duel(u, enemy):
			reach = sim.melee_reach(mv) # A recovering enemy can be reached at the edge of contact.
		if (edge if contact else distance) > reach:
			continue
		var damage: float = sim.estimate_damage(u, enemy, mid, false) if enemy != null else float(sim.barrel_damage(u, mid))
		if enemy != null and mv.has("sketch_power_cap"):
			var copy_id: String = sim.sketch_projectile_id(u, mid, enemy)
			if copy_id != mid:
				damage = sim.estimate_damage(u, enemy, copy_id, false) * sim.sketch_power_scale(mv, sim.config.move(copy_id))
		if damage <= 0.0:
			continue
		var windup := maxf(0.05, float(mv.get("windup", 0.0)))
		var impact := windup
		if pattern in ["bomb", "beam"]:
			impact += float(profile["delay"])
		elif pattern in ["breath", "orbiting_blades", "shell_spin", "tail_wave", "body_drop"]:
			impact += float(profile["interval"])
		elif kind in ["projectile", "volley"] or pattern == "wave":
			impact += maxf(0.0, distance - u.radius) / maxf(1.0, float(profile.get("speed", mv.get("projectile_speed", 300.0))))
		elif kind == "dash":
			var speed: float = float(mv.get("dash_speed", 300.0))
			impact += maxf(0.0, edge) / maxf(1.0, speed)
		if impact > impact_limit:
			continue
		if adventure_order:
			if adventure_move:
				if not sim.is_protected(enemy):
					return mid
				continue
			if mid == basic_id:
				ready_basic = mid
				continue
		var score := damage / (0.8 + impact)
		if riposte:
			score = 1.0 / maxf(0.05, impact)
		if kind == "melee":
			score *= 1.15 # Prefer contact attacks when already beside the target.
		var status := String(mv.get("status", ""))
		if enemy != null and status != "" and _status_useful(sim, enemy, status, true):
			score *= 1.2
			if not riposte and mv.has("control_opportunity") and _control_opportunity(sim, u, enemy, mv) != "":
				score *= 2.5
		if enemy != null:
			score *= 1.0 + _ready_combo_bonus(sim, u, enemy, mid, mv)
		# A conservative single-hit finisher beats speculative multi-shot damage.
		if enemy != null:
			var crit: Dictionary = sim.config.section("combat").get("crit", {})
			var expectation: float = 1.0 + sim.crit_rate(u, enemy, mid) * (maxf(1.0, float(crit.get("mult", 1.5))) - 1.0)
			var conservative: float = damage / expectation * maxf(0.0, 1.0 - sim.config.get_float("damage", "variance", 0.0))
			if conservative >= enemy.hp:
				score += 10000.0 / (1.0 + impact)
		if score > best_score + TIME_EPSILON:
			best = mid
			best_score = score
	return ready_basic if ready_basic != "" else best


# Short-range techniques can spend part of one action closing distance.
# A missed approach leaves a pause before trying again against a kiting target.
func _try_adventure_approach(sim, u, target: Dictionary, dt: float) -> bool:
	var enemy = target.get("unit")
	if enemy == null or not bool(target["attackable"]) or sim.is_protected(enemy) \
			or u.hp_ratio() < 0.35 or not sim.identity.can_self_move(sim, u):
		return false
	var mem := _mem(u)
	var now: float = sim.elapsed
	var continuing: bool = mem.get("adventure_approach_target", "") == enemy.id \
		and now < float(mem.get("adventure_approach_until", 0.0))
	if not continuing and now < float(mem.get("adventure_approach_retry", 0.0)):
		return false
	var offset: Vector2 = enemy.position - u.position
	var edge: float = offset.length() - u.radius - enemy.radius
	var speed: float = sim.effective_speed(u)
	for mid in u.move_ids:
		var move: Dictionary = sim.config.move(mid)
		if not bool(move.get("approach_when_ready", false)) or _cooldown_left(u, mid) > TIME_EPSILON:
			continue
		var reach := AttackPatterns.reach(sim.config.attack_pattern(u.form_id, mid), move)
		var step := edge - reach
		if step <= 0.0 or step > speed * ADVENTURE_APPROACH_SECONDS or u.action_cooldown > ADVENTURE_APPROACH_SECONDS \
				or sim.estimate_damage(u, enemy, mid, false) <= 0.0:
			continue
		var goal: Vector2 = u.position + offset.normalized() * (step + 8.0)
		if _goal_in_telegraph(sim, u, goal):
			continue
		if not continuing:
			mem["adventure_approach_target"] = enemy.id
			mem["adventure_approach_until"] = now + ADVENTURE_APPROACH_SECONDS
			mem["adventure_approach_retry"] = now + ADVENTURE_APPROACH_RETRY
		_move_direct(sim, u, target, goal, dt)
		return true
	return false


# Read existing, conditional move-specific combos (e.g. Eevee's feint -> Bite).
# This only values ready effects; it does not fire rules, spend counters, set
# ICDs, or roll proc chances while considering a move.
func _ready_combo_bonus(sim, u, enemy, mid: String, mv: Dictionary) -> float:
	var ident: Dictionary = sim.identity.identity_of(sim, u)
	var bonus := 0.0
	for rule in ident.get("rules", []):
		var trigger: Dictionary = rule.get("trigger", {})
		var required: Dictionary = trigger.get("require", {})
		var filter: Variant = trigger.get("moves")
		if str(trigger.get("on", "")) != "hit" or required.is_empty() or filter == null:
			continue
		var names: Array = filter if filter is Array else [filter]
		if not (names.has(mid) or names.has(sim.config.base_move_id(mid))):
			continue
		if not sim.identity.requires_ok(sim, u, required, {"target": enemy, "move_id": mid}):
			continue
		var icd := str(rule.get("id", ""))
		if str(rule.get("icd_scope", "self")) == "target":
			icd += "|" + str(enemy.id)
		if float(u.identity_state.get("icd", {}).get(icd, 0.0)) > TIME_EPSILON:
			continue
		var value := 0.0
		for effect in rule.get("effects", []):
			if str(effect.get("do", "")) == "bonus_damage":
				value += minf(0.5, float(effect.get("power", 0.0)) / maxf(1.0, float(mv.get("power", 0.0))))
			elif str(effect.get("do", "")) == "apply_status" and str(effect.get("to", "target")) == "target" and _status_useful(sim, enemy, str(effect.get("status", "")), true):
				value += 0.35
		bonus += value * clampf(float(rule.get("chance", 1.0)), 0.0, 1.0)
	return minf(bonus, 0.9)


func _control_opportunity(sim, u, enemy, move: Dictionary) -> String:
	if enemy == null or sim.is_protected(enemy):
		return ""
	var cue := String(move.get("control_opportunity", ""))
	var velocity: Vector2 = enemy.velocity
	var line: Vector2 = u.position.direction_to(enemy.position)
	var closing := -velocity.dot(line)
	match cue:
		"intercept":
			var edge: float = u.position.distance_to(enemy.position) - u.radius - enemy.radius
			if edge > 48.0 and enemy.move_style in ["melee", "tank"]:
				var dashing: bool = enemy.state == "attacking" and enemy.target_id == u.id and enemy.facing.dot(-line) > 0.75 \
					and sim.config.move(enemy.current_move_id).get("kind") == "dash"
				if dashing or closing > maxf(24.0, sim.effective_speed(enemy) * 0.35):
					return cue
		"strafe":
			var lateral := absf(velocity.cross(line))
			if lateral > 32.0 and lateral > absf(closing) * 1.25:
				return cue
	return ""


func _try_attack(sim, u, t: Dictionary) -> bool:
	var mid := _attack_choice(sim, u, t)
	if mid == "":
		return false
	var move: Dictionary = sim.config.move(mid)
	var enemy = t.get("unit")
	var reason := ""
	if enemy != null and move.has("control_opportunity") and _status_useful(sim, enemy, String(move.get("status", "")), true):
		reason = _control_opportunity(sim, u, enemy, move)
	_start_attack(sim, u, t, mid, false, reason)
	return true


# Keep emergency retreat/dodges intact. A ranged attacker may fire before its
# discretionary kite step if a contact enemy cannot reach it during the windup.
func _can_fire_before_reposition(sim, u, t: Dictionary, intent: Dictionary) -> bool:
	if u.role != "attacker" or String(intent.get("mode", "")) != "kite_step" or u.hp_ratio() < 0.35:
		return false
	var enemy = t.get("unit")
	if enemy == null or _goal_in_telegraph(sim, u, u.position):
		return false
	var mid := _attack_choice(sim, u, t)
	if mid == "" or String(sim.config.move(mid).get("kind", "")) not in ["projectile", "volley"]:
		return false
	var windup := float(sim.config.move(mid).get("windup", 0.0))
	var edge: float = u.position.distance_to(enemy.position) - u.radius - enemy.radius
	var contact := 0.0
	for enemy_mid in enemy.move_ids:
		var mv: Dictionary = sim.config.move(enemy_mid)
		if String(mv.get("kind", "")) in ["melee", "dash"]:
			contact = maxf(contact, float(mv.get("range", 0.0)))
	# Incoming active shots are handled before this branch; do not pause in an
	# enemy's already-started attack even if its body remains far away.
	return enemy.state not in ["attacking", "channeling"] and edge > contact + sim.effective_speed(enemy) * windup + 12.0


func _start_attack(sim, u, t: Dictionary, move_id: String, counter: bool = false, reason: String = "") -> void:
	_mem(u).erase("defense_followup")
	var mv: Dictionary = sim.config.move(move_id)
	UnitSteering.stop(self, u)
	u.current_move_id = move_id
	u.action_time_left = float(mv.get("windup", 0.0)) * (0.5 if u.has_status("mirror_transform") else 1.0)
	u.action_cooldown = maxf(0.0, float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0)))) * sim.action_interval_multiplier(u)
	u.move_cooldowns[move_id] = sim.config.move_cooldown_seconds(mv, u.speed)
	UnitSteering.face(u, t["pos"])
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
	sim.set_unit_state(u, "attacking", String(t["id"]))
	var event := {
		"unit_id": u.id,
		"target_id": String(t["id"]),
		"move_id": move_id,
		"windup": u.action_time_left,
		"direction": u.facing if float(mv.get("dash_miss_recovery", 0.0)) > 0.0 or AttackPatterns.locks_facing(profile) or reason == "strafe" else Vector2.ZERO,
		"counter": counter,
	}
	if reason != "":
		event["reason"] = reason
	sim.emit_event("attack_started", event)
	roles.on_attack_started(sim, u, String(t["id"]))
	sim.identity.on_windup(sim, u, move_id)


# Windup of a utility or partner skill. Also uses the attacking state; sim.resolve_attack applies it at the end.
func _start_skill(sim, u, move_id: String, target_id: String, target_pos: Vector2, partner_skill: bool) -> void:
	_mem(u).erase("defense_followup")
	var mv: Dictionary = sim.config.move(move_id)
	UnitSteering.stop(self, u)
	u.current_move_id = move_id
	u.action_time_left = float(mv.get("windup", 0.0))
	u.action_cooldown = maxf(0.0, float(mv.get("action_start_interval", sim.config.section("combat").get("action_start_interval", 0.0)))) * sim.action_interval_multiplier(u)
	if not partner_skill and u.move_cooldowns.has(move_id):
		u.move_cooldowns[move_id] = sim.config.move_cooldown_seconds(mv, u.speed)
	if target_pos != u.position:
		UnitSteering.face(u, target_pos)
	sim.set_unit_state(u, "attacking", target_id)
	if partner_skill:
		u.partner_skill_used = true
		sim.emit_event("partner_skill_used", {"side": u.side, "unit_id": u.id, "move_id": move_id, "target_id": target_id, "position": target_pos})
	else:
		sim.emit_event("skill_used", {"unit_id": u.id, "side": u.side, "move_id": move_id, "kind": String(mv.get("kind", "")),
			"target_id": target_id, "windup": float(mv.get("windup", 0.0))})
	sim.identity.on_windup(sim, u, move_id)


# ---------------------------------------------------------------- utility moves

func _status_useful(sim, o, sid: String, hostile: bool) -> bool:
	return SupportMoves.status_useful(sim, o, sid, hostile)


# ---------------------------------------------------------------- partner skill

func _partner_last_call(sim, u, mv: Dictionary) -> bool:
	return SupportMoves.partner_last_call(sim, u, mv)


# ---------------------------------------------------------------- automatic signature

func _try_auto_signature(sim, u) -> bool:
	if not u.is_final_stage() or u.signature_move_id == "" or sim.held_ultimates.has(u.side):
		return false
	var card: Dictionary = sim.rules.find_signature_card(u.side, u.id)
	if card.is_empty():
		return false
	var window: float = float(sim.config.card("signature").get("manual_priority_window", 0.0))
	if u.signature_ready_time + TIME_EPSILON < window:
		return false
	var aim: Dictionary = sim.best_signature_aim(u, String(card["move_id"]))
	if aim.is_empty() or int(aim["hits"]) <= 0:
		return false
	if not sim.play_card_auto(u.side, String(card["card_id"]), {"point": aim["point"]}):
		return false
	UnitSteering.stop(self, u)
	return true


# ---------------------------------------------------------------- movement: decisions

func _anticipate(sim, enemy, seconds: float) -> Vector2:
	return UnitSteering.anticipate(sim, enemy, seconds)


# ---------------------------------------------------------------- rules of the modules, for the sim, role tactics, tools and tests

func bend_dash(sim, runner, source, move_id: String, degrees: float) -> bool:
	return DashRunner.bend_dash(self, sim, runner, source, move_id, degrees)


func _try_beam_reply(sim, u) -> bool:
	return SkillReactions.try_beam_reply(self, sim, u)


func _try_skill_evasion(sim, u) -> bool:
	return SkillReactions.try_skill_evasion(self, sim, u)


func _try_break_enemy_hold(sim, u) -> bool:
	return SkillReactions.try_break_enemy_hold(self, sim, u)


func _try_cut_projectiles(sim, u) -> bool:
	return SkillReactions.try_cut_projectiles(self, sim, u)


func _remember_evasion(sim, u, move_id: String, move: Dictionary, enemy_id: String, threat: String) -> void:
	SkillReactions.remember_evasion(self, sim, u, move_id, move, enemy_id, threat)


func note_skill_evasion_moved(u) -> void:
	SkillReactions.note_skill_evasion_moved(self, u)


func note_beam_passed(sim, u, lane: Dictionary) -> void:
	SkillReactions.note_beam_passed(self, sim, u, lane)


func note_skill_dodge(sim, u, enemy_id: String, threat: String, direction := Vector2.ZERO) -> void:
	SkillReactions.note_skill_dodge(self, sim, u, enemy_id, threat, direction)


func note_defense_followup(sim, u, enemy_id: String, move_id: String, reason: String) -> void:
	SkillReactions.note_defense_followup(self, sim, u, enemy_id, move_id, reason)


func _try_defense_followup(sim, u, dt: float, can_move: bool) -> bool:
	return SkillReactions.try_defense_followup(self, sim, u, dt, can_move)


func note_melee_miss(defender, attacker) -> void:
	SkillReactions.note_melee_miss(self, defender, attacker)


func _try_utility(sim, u, scope: UtilityMoves) -> bool:
	return SupportMoves.try_utility(self, sim, u, scope)


func _self_buff_ready(sim, u, mv: Dictionary) -> bool:
	return SupportMoves.self_buff_ready(self, sim, u, mv)


func _status_target(sim, u, mv: Dictionary, setup_status: String = ""):
	return SupportMoves.status_target(self, sim, u, mv, setup_status)


func _try_protect(sim, u) -> bool:
	return SkillReactions.try_protect(self, sim, u)


func _start_dash(sim, u, mv: Dictionary) -> void:
	DashRunner.start_dash(self, sim, u, mv)


func _dash_step(sim, u, dt: float) -> void:
	DashRunner.dash_step(self, sim, u, dt)


func _decide_goal(sim, u, t: Dictionary) -> void:
	UnitSteering.decide_goal(self, sim, u, t)


func _goal_pos(sim, u, t: Dictionary) -> Vector2:
	return UnitSteering.goal_pos(self, sim, u, t)


func _goal_in_telegraph(sim, u, p: Vector2) -> bool:
	return UnitSteering.goal_in_telegraph(self, sim, u, p)


func _pursuit_point(sim, u, enemy) -> Vector2:
	return UnitSteering.pursuit_point(self, sim, u, enemy)


func _move_to_goal(sim, u, t: Dictionary, dt: float) -> void:
	UnitSteering.move_to_goal(self, sim, u, t, dt)


func _move_direct(sim, u, t: Dictionary, goal: Vector2, dt: float) -> void:
	UnitSteering.move_direct(self, sim, u, t, goal, dt)


func _steer(sim, u, desired: Vector2, speed_scale: float, max_step: float, dt: float) -> float:
	return UnitSteering.steer(self, sim, u, desired, speed_scale, max_step, dt)


func _forget_stale(sim, u) -> void:
	ThreatDodging.forget_stale(self, sim, u)


func _noticed_zone(sim, u, tele: Dictionary) -> bool:
	return ThreatDodging.noticed_zone(self, sim, u, tele)


func _zone_threat(sim, u):
	return ThreatDodging.zone_threat(self, sim, u)


func _flee_zone(sim, u, tele: Dictionary, dt: float) -> bool:
	return ThreatDodging.flee_zone(self, sim, u, tele, dt)


func _try_melee_reply(sim, u) -> bool:
	return ThreatDodging.try_melee_reply(self, sim, u)


func _dash_dodge_dir(sim, u) -> Vector2:
	return ThreatDodging.dash_dodge_dir(self, sim, u)
