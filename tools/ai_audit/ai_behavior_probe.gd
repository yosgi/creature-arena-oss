extends SceneTree

# Read-only audit of AI behaviour. Runs seeded matches, samples every unit each tick and counts
# missed attacks, long gaps after skills, jitter, stuck units, wasted skills, unused rescues and
# crowding. Writes JSON per form and move for summarize.py. Run it with a time limit:
#   perl -e 'alarm 900; exec @ARGV' godot --headless --path . -s
#   res://tools/ai_audit/ai_behavior_probe.gd \
#     -- --matches=135 --seed-base=4100 --stage=1 --out=/tmp/ai_probe.json < /dev/null
# Options:
#   --matches=N     number of matches (default 135)
#   --seed-base=N   match i uses seed base + i, which also picks its teams
#   --stage=1|max   1 starts normally and evolves by cards; max starts at the final form
#   --size=N        members per side (default 3; 1 isolates the unit AI)
#   --only=a,b      build teams from these families only
#   --vs=a,b        fixed opponents, with --only
#   --profile=id    tactics profile of both sides
#   --out=path      result file
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

const EPS := 0.000001
const DAMAGE_KINDS := ["melee", "projectile", "volley", "dash"]
# Seconds able to act after a skill without a damaging attack that count as a long gap.
const GAP_THRESHOLDS := [4.0, 6.0, 10.0]
# Rescue: the active unit is below this HP share with a playable swap or shield unused for this
# long.
const LOW_HP := 0.35
const RESCUE_LOOKBACK := 8.0
const RESCUE_MIN_SECONDS := 2.0
# Stuck: able to act, target out of range, and hardly moving for this many seconds.
const STUCK_SECONDS := 2.0
const STILL_SPEED := 3.0

var cfg
var sim
var forms := {}  # form key -> statistics
var moves := {}  # move_id -> statistics
var global := {}
var reasons := {}  # (move_style|role mode|state) -> count of ready moves held back in range
var faint_rescue := {"faints": 0, "with_swap": 0, "with_shield": 0, "with_any": 0, "examples": []}
var samples := {"post_skill_gaps": [], "stuck": [], "in_range_idle": []}
# Checks tactics_ai._under_pressure: samples every 0.5 s while the active unit is below the shield
# threshold, and counts hits within the next second that it had judged as no pressure.
var pressure := {"low_samples": 0, "low_hit": 0, "low_hit_no_pressure": 0, "low_hit_no_pressure_shield_ok": 0}
var _press_q := {}   # side -> [{t, pressure, shield_ok, hit}]
var _u := {}  # unit_id -> running record
var _match_info := {}


func _initialize() -> void:
	var opts := {"matches": 135, "seed-base": 4100, "stage": "1", "size": 3, "only": "", "vs": "", "profile": "default", "out": "user://ai_probe.json"}
	for a in OS.get_cmdline_user_args():
		var s := String(a).trim_prefix("--")
		var kv := s.split("=", true, 1)
		if kv.size() == 2 and opts.has(kv[0]):
			opts[kv[0]] = kv[1]
	cfg = BattleConfig.load_default()
	var fams: Array = (cfg.data["creatures"] as Dictionary).keys()
	fams.sort()
	if String(opts["only"]) != "":
		fams = String(opts["only"]).split(",", false)
	var vs: Array = String(opts["vs"]).split(",", false) if String(opts["vs"]) != "" else []
	var n := int(opts["matches"])
	var size := maxi(1, int(opts["size"]))
	var base := int(opts["seed-base"])
	var order := fams.duplicate()
	var shuf := RandomNumberGenerator.new()
	shuf.seed = base
	var t0 := Time.get_ticks_msec()
	var cursor := 0
	for i in n:
		if cursor + size * 2 > order.size() or i == 0:
			# Shuffle once per round so every family appears about equally often
			order = fams.duplicate()
			for k in range(order.size() - 1, 0, -1):
				var j := shuf.randi_range(0, k)
				var tmp = order[k]
				order[k] = order[j]
				order[j] = tmp
			cursor = 0
		var a: Array = []
		var b: Array = []
		for k in size:
			a.append(order[(cursor + k) % order.size()])
		if vs.is_empty():
			for k in size:
				b.append(order[(cursor + size + k) % order.size()])
			cursor += size * 2
		else:
			b = vs.duplicate()
			cursor += size
		_play(a, b, base + i, String(opts["stage"]), String(opts["profile"]))
	global["matches"] = n
	global["wall_ms"] = Time.get_ticks_msec() - t0
	var out := {"opts": opts, "global": global, "forms": forms, "moves": moves, "reasons": reasons,
		"faint_rescue": faint_rescue, "samples": samples, "pressure": pressure}
	var f := FileAccess.open(String(opts["out"]), FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("ai_behavior_probe: %d matches in %.1fs -> %s" % [n, float(global["wall_ms"]) / 1000.0, String(opts["out"])])
	quit()


func _stage_of(fid: String, stage: String) -> int:
	# The sim clamps start_stage to each unit's max_stage, so one large value gives everybody the
	# final form
	if stage == "max":
		return 9
	return 1


func _play(a: Array, b: Array, rng_seed: int, stage: String, profile: String) -> void:
	var m := {"mode": "1v1", "seats": [
		{"side": "player", "roster": a, "start_stage": _stage_of(a[0], stage)},
		{"side": "opponent", "roster": b, "start_stage": _stage_of(b[0], stage)}]}
	sim = BattleSim.new(cfg, rng_seed, {}, m)
	sim.set_tactics("player", true, profile)
	sim.set_tactics("opponent", true, profile)
	_u = {}
	_press_q = {}
	_match_info = {"seed": rng_seed, "a": a, "b": b, "stage": stage}
	var cap: float = cfg.get_float("sim", "match_time_limit", 480.0) + 1.0
	while not sim.is_over and sim.elapsed < cap:
		sim.step()
		var evs: Array = sim.drain_events()
		for ev in evs:
			_on_event(ev)
		_sample()
		if int(sim.tick) % 15 == 0:
			_sample_rescue()
	for uid in _u.keys():
		_close_unit(uid, "match_end")
	_add(global, "seconds", sim.elapsed)
	_add(global, "draws", 1.0 if sim.winner == "" or sim.winner == "draw" else 0.0)


# --- Grouping

func _form_key(u) -> String:
	return "%s:%d" % [u.creature_id, u.evolution_stage]


func _form(u) -> Dictionary:
	var k := _form_key(u)
	if not forms.has(k):
		forms[k] = {"family": u.creature_id, "stage": u.evolution_stage, "form": u.form_id, "role": u.role, "move_style": u.move_style,
			"moves": Array(u.move_ids).duplicate(), "active_s": 0.0, "ready_s": 0.0, "ready_in_range_idle_s": 0.0, "ready_out_range_s": 0.0,
			"attacks": 0, "skills": 0, "reversals": 0, "approach_retreat_flips": 0, "stuck_s": 0.0, "stuck_runs": 0,
			"hasted_active_s": 0.0, "hasted_attacks": 0, "buffed_active_s": 0.0, "buffed_attacks": 0,
			"crowd_s": 0.0, "detours": 0, "partner_active_s": 0.0, "units": 0, "stance_s": 0.0,
			"mode_s": {}, "mode_attacks": {}, "episodes": {}, "hold_freeze_s": 0.0, "hold_freeze_runs": 0}
	return forms[k]


func _move(mid: String) -> Dictionary:
	if not moves.has(mid):
		var mv: Dictionary = cfg.move(mid)
		moves[mid] = {"kind": String(mv.get("kind", "")), "power": float(mv.get("power", 0.0)), "status": String(mv.get("status", "")),
			"status_target": String(mv.get("status_target", mv.get("target", ""))), "uses": 0, "partner_uses": 0,
			"effective": 0, "wasted": 0, "no_effect_events": 0,
			"gap_n": 0, "gap_sum": 0.0, "gap_censored": 0, "censor": {}, "gap_over": [0, 0, 0], "gaps": [],
			"users": {}}
	return moves[mid]


func _add(d: Dictionary, k: String, v: float) -> void:
	d[k] = float(d.get(k, 0.0)) + v


func _is_damage(mid: String) -> bool:
	var mv: Dictionary = cfg.move(mid)
	return String(mv.get("kind", "")) in DAMAGE_KINDS and float(mv.get("power", 0.0)) > 0.0


# --- Unit records

func _rec(u) -> Dictionary:
	if not _u.has(u.id):
		_u[u.id] = {"active_acc": 0.0, "pending_gap": {}, "last_attack_acc": -1.0, "prev_vel": Vector2.ZERO,
			"stuck_run": 0.0, "last_state": "", "last_flip_tick": -1000, "detour_until": -1,
			"pending_eff": [], "low_since": -1.0, "rescue_hist": [], "form": _form_key(u),
			"ep_mode": "", "ep_start": 0.0, "ep_attacks": 0, "freeze_run": 0.0}
		_form(u)["units"] = int(_form(u)["units"]) + 1
	return _u[u.id]


func _close_unit(uid: String, why: String) -> void:
	var r: Dictionary = _u.get(uid, {})
	if r.is_empty():
		return
	_end_episode(r)
	var pg: Dictionary = r["pending_gap"]
	if not pg.is_empty():
		var mm := _move(String(pg["move"]))
		var g: float = float(r["active_acc"]) - float(pg["acc"])
		mm["gap_censored"] = int(mm["gap_censored"]) + 1
		(mm["censor"] as Dictionary)[why] = int((mm["censor"] as Dictionary).get(why, 0)) + 1
		# Also count units already past the threshold when they leave; this is a lower bound
		for i in GAP_THRESHOLDS.size():
			if g >= GAP_THRESHOLDS[i]:
				mm["gap_over"][i] = int(mm["gap_over"][i]) + 1
	_u.erase(uid)


# --- Events

func _on_event(ev: Dictionary) -> void:
	var t := String(ev.get("type", ""))
	match t:
		"attack_started", "skill_used":
			var u = sim.units.get(String(ev.get("unit_id", "")))
			if u == null:
				return
			var mid := String(ev.get("move_id", ""))
			var r := _rec(u)
			var fm := _form(u)
			if _is_damage(mid):
				fm["attacks"] = int(fm["attacks"]) + 1
				if sim.stat_mult(u, "speed") > 1.0 + EPS:
					fm["hasted_attacks"] = int(fm["hasted_attacks"]) + 1
				if _buffed(u):
					fm["buffed_attacks"] = int(fm["buffed_attacks"]) + 1
				r["ep_attacks"] = int(r["ep_attacks"]) + 1
				var amode: String = sim._unit_ai.roles.mode_of(u)
				(fm["mode_attacks"] as Dictionary)[amode] = int((fm["mode_attacks"] as Dictionary).get(amode, 0)) + 1
				_finish_gap(u, r)
				r["last_attack_acc"] = float(r["active_acc"])
				_move(mid)["uses"] = int(_move(mid)["uses"]) + 1
			else:
				fm["skills"] = int(fm["skills"]) + 1
				var mm := _move(mid)
				mm["uses"] = int(mm["uses"]) + 1
				(mm["users"] as Dictionary)[_form_key(u)] = int((mm["users"] as Dictionary).get(_form_key(u), 0)) + 1
				_finish_gap(u, r, true, mid)
				r["pending_gap"] = {"move": mid, "acc": float(r["active_acc"]), "tick": int(sim.tick)}
				var mv: Dictionary = cfg.move(mid)
				var deadline := int(sim.tick) + int(ceil((float(mv.get("windup", 0.0)) + 0.25) * float(sim.tick_rate))) + 2
				(r["pending_eff"] as Array).append({"move": mid, "deadline": deadline, "ok": false})
		"partner_skill_used":
			var mid2 := String(ev.get("move_id", ""))
			_move(mid2)["partner_uses"] = int(_move(mid2)["partner_uses"]) + 1
		"status_applied", "status_stacks_changed":
			_mark_effective(String(ev.get("source_id", "")), String(ev.get("move_id", "")))
		"heal":
			if not bool(ev.get("periodic", false)):
				_mark_effective(String(ev.get("source_id", "")), String(ev.get("move_id", "")))
		"terrain_changed":
			var by := String(ev.get("by_unit", ""))
			if _u.has(by):
				for p in _u[by]["pending_eff"]:
					if cfg.move(String(p["move"])).get("kind", "") == "field":
						p["ok"] = true
		"damage":
			var tu = sim.units.get(String(ev.get("target_id", "")))
			# Periodic damage has no windup and ignores shields, so it is no real hit
			if tu != null and int(ev.get("amount", 0)) > 0 and not bool(ev.get("periodic", false)) and String(ev.get("source_id", "")) != "" \
					and _press_q.has(tu.side) and sim.get_active_unit(tu.side) == tu:
				for q in _press_q[tu.side]:
					if String(q["unit"]) == tu.id and sim.elapsed - float(q["t"]) <= 1.0:
						q["hit"] = true
		"ai_decision":
			var du = sim.units.get(String(ev.get("unit_id", "")))
			if du != null and _u.has(du.id):
				var dr: Dictionary = _u[du.id]
				_end_episode(dr)
				dr["ep_mode"] = String(ev.get("decision", ""))
				dr["ep_start"] = sim.elapsed
				dr["ep_attacks"] = 0
		"status_no_effect":
			var mid3 := String(ev.get("move_id", ""))
			if mid3 != "":
				_move(mid3)["no_effect_events"] = int(_move(mid3)["no_effect_events"]) + 1
		"unit_fainted":
			var u2 = sim.units.get(String(ev.get("unit_id", "")))
			if u2 != null and not u2.is_partner:
				_check_faint_rescue(u2)
			_close_unit(String(ev.get("unit_id", "")), "fainted")
		"unit_swapped":
			_close_unit(String(ev.get("out_id", "")), "swapped")
		"partner_returned":
			_close_unit(String(ev.get("unit_id", "")), "partner_returned")
		"evolved":
			# Evolution changes the group; an open gap stays with the old record
			var u3 = sim.units.get(String(ev.get("unit_id", "")))
			if u3 != null and _u.has(u3.id):
				_u[u3.id]["form"] = _form_key(u3)
				_form(u3)["units"] = int(_form(u3)["units"]) + 1
		"ai_state_changed":
			var u4 = sim.units.get(String(ev.get("unit_id", "")))
			if u4 == null or not _u.has(u4.id):
				return
			var r4: Dictionary = _u[u4.id]
			var ns := String(ev.get("state", ""))
			var ls := String(r4["last_state"])
			if (ns == "approaching" and ls == "retreating") or (ns == "retreating" and ls == "approaching"):
				if int(sim.tick) - int(r4["last_flip_tick"]) <= int(sim.tick_rate):
					_form(u4)["approach_retreat_flips"] = int(_form(u4)["approach_retreat_flips"]) + 1
				r4["last_flip_tick"] = int(sim.tick)
			if ns in ["approaching", "retreating"]:
				r4["last_state"] = ns


func _mark_effective(src: String, mid: String) -> void:
	if not _u.has(src) or mid == "":
		return
	for p in _u[src]["pending_eff"]:
		if String(p["move"]) == mid:
			p["ok"] = true


# A damaging attack ends the wait after a skill.
func _finish_gap(u, r: Dictionary, by_skill: bool = false, next_move: String = "") -> void:
	var pg: Dictionary = r["pending_gap"]
	if pg.is_empty():
		return
	var g: float = float(r["active_acc"]) - float(pg["acc"])
	var mm := _move(String(pg["move"]))
	if by_skill:
		# Another skill: the previous wait ends without an attack (censored)
		mm["gap_censored"] = int(mm["gap_censored"]) + 1
		var why := "same_skill_again" if next_move == String(pg["move"]) else "other_skill"
		(mm["censor"] as Dictionary)[why] = int((mm["censor"] as Dictionary).get(why, 0)) + 1
	else:
		mm["gap_n"] = int(mm["gap_n"]) + 1
		mm["gap_sum"] = float(mm["gap_sum"]) + g
		(mm["gaps"] as Array).append(snappedf(g, 0.01))
	for i in GAP_THRESHOLDS.size():
		if g >= GAP_THRESHOLDS[i]:
			mm["gap_over"][i] = int(mm["gap_over"][i]) + 1
	if g >= GAP_THRESHOLDS[1] and (samples["post_skill_gaps"] as Array).size() < 60:
		(samples["post_skill_gaps"] as Array).append({"seed": _match_info["seed"], "a": _match_info["a"], "b": _match_info["b"],
			"unit": u.id, "form": _form_key(u), "move": String(pg["move"]), "at": snappedf(float(pg["tick"]) / float(sim.tick_rate), 0.01),
			"gap": snappedf(g, 0.01), "ended_by": "skill" if by_skill else "attack"})
	r["pending_gap"] = {}


# --- Per-tick sampling

func _buffed(u) -> bool:
	for st in ["attack", "defense", "speed"]:
		if sim.stat_mult(u, st) > 1.0 + EPS:
			return true
	return sim.crit_stage(u) > 0


func _active(u) -> bool:
	if not u.is_on_field() or u.state in ["entering", "channeling"]:
		return false
	if sim.is_incapacitated(u) or sim.identity.is_displaced(u):
		return false
	return true


func _target_of(u):
	var t = sim.units.get(u.target_id)
	if t != null and t.is_targetable() and not sim.same_team(t.side, u.side):
		return t
	var best = null
	for e in sim.targetable_enemies(u.side):
		if best == null or u.position.distance_to(e.position) < u.position.distance_to(best.position):
			best = e
	return best


func _ready_moves(u) -> Array:
	var out: Array = []
	if u.action_cooldown > EPS:
		return out
	for mid in u.move_ids:
		if _is_damage(mid) and float(u.move_cooldowns.get(mid, 0.0)) <= EPS:
			out.append(mid)
	return out


func _in_range(u, t, mid: String) -> bool:
	var mv: Dictionary = cfg.move(mid)
	var d: float = u.position.distance_to(t.position)
	var rng: float = float(mv.get("range", 0.0))
	if String(mv.get("kind", "")) in ["projectile", "volley"]:
		return d <= rng
	return d - u.radius - t.radius <= rng


func _sample() -> void:
	var dt: float = sim.tick_delta
	for u in sim.all_on_field_units():
		var r := _rec(u)
		var fm: Dictionary = forms[String(r["form"])] if forms.has(String(r["form"])) else _form(u)
		_expire_eff(u, r)
		if not _active(u):
			r["stuck_run"] = 0.0
			continue
		r["active_acc"] = float(r["active_acc"]) + dt
		fm["active_s"] = float(fm["active_s"]) + dt
		var smode: String = sim._unit_ai.roles.mode_of(u)
		(fm["mode_s"] as Dictionary)[smode] = float((fm["mode_s"] as Dictionary).get(smode, 0.0)) + dt
		var stance_block: bool = sim.identity.blocks_attack(u)
		if stance_block:
			fm["stance_s"] = float(fm["stance_s"]) + dt
		if u.is_partner:
			fm["partner_active_s"] = float(fm["partner_active_s"]) + dt
		if sim.stat_mult(u, "speed") > 1.0 + EPS:
			fm["hasted_active_s"] = float(fm["hasted_active_s"]) + dt
		if _buffed(u):
			fm["buffed_active_s"] = float(fm["buffed_active_s"]) + dt
		# Reversal: more than 120 degrees between two ticks, moving in both
		var v: Vector2 = u.velocity
		var pv: Vector2 = r["prev_vel"]
		if v.length() > 10.0 and pv.length() > 10.0 and v.dot(pv) < -0.5 * v.length() * pv.length():
			fm["reversals"] = int(fm["reversals"]) + 1
		r["prev_vel"] = v
		# Detours, read from the unit AI's memory
		var mem: Dictionary = sim._unit_ai._memory.get(u.id, {})
		if not mem.is_empty() and int(mem["detour_until"]) > int(r["detour_until"]) and int(mem["detour_until"]) > int(sim.tick):
			fm["detours"] = int(fm["detours"]) + 1
			r["detour_until"] = int(mem["detour_until"])
		var t = _target_of(u)
		if t == null:
			continue
		var ready := _ready_moves(u)
		var in_range := false
		for mid in ready:
			if _in_range(u, t, mid):
				in_range = true
		if not ready.is_empty() and u.state != "attacking" and not stance_block:
			fm["ready_s"] = float(fm["ready_s"]) + dt
			if in_range:
				fm["ready_in_range_idle_s"] = float(fm["ready_in_range_idle_s"]) + dt
				var key := _idle_reason(u, t, ready, mem)
				reasons[key] = float(reasons.get(key, 0.0)) + dt
			else:
				fm["ready_out_range_s"] = float(fm["ready_out_range_s"]) + dt
		# Frozen in place: melee or tank thinks it is in position (holding) but is out of melee
		# range, ready and still
		var melee_mid := ""
		for mid in u.move_ids:
			var mvx: Dictionary = cfg.move(mid)
			if String(mvx.get("kind", "")) == "melee" and float(mvx.get("power", 0.0)) > 0.0:
				melee_mid = mid
				break
		if melee_mid != "" and (u.move_style == "melee" or u.move_style == "tank") and not mem.is_empty() and bool(mem.get("holding", false)) \
				and u.state == "idle" and ready.has(melee_mid) and not _in_range(u, t, melee_mid) and v.length() < STILL_SPEED:
			r["freeze_run"] = float(r["freeze_run"]) + dt
			fm["hold_freeze_s"] = float(fm["hold_freeze_s"]) + dt
			if absf(float(r["freeze_run"]) - 1.0) < dt * 0.5:
				fm["hold_freeze_runs"] = int(fm["hold_freeze_runs"]) + 1
		else:
			r["freeze_run"] = 0.0
		# Stuck: out of range of every damaging move, no windup, hardly moving
		var any_in := false
		for mid in u.move_ids:
			if _is_damage(mid) and _in_range(u, t, mid):
				any_in = true
		if not any_in and u.state != "attacking" and v.length() < STILL_SPEED:
			r["stuck_run"] = float(r["stuck_run"]) + dt
			if absf(float(r["stuck_run"]) - STUCK_SECONDS) < dt * 0.5:
				fm["stuck_runs"] = int(fm["stuck_runs"]) + 1
				if (samples["stuck"] as Array).size() < 40:
					(samples["stuck"] as Array).append({"seed": _match_info["seed"], "a": _match_info["a"], "b": _match_info["b"], "unit": u.id,
						"form": _form_key(u), "at": snappedf(sim.elapsed, 0.01), "state": u.state, "mode": sim._unit_ai.roles.mode_of(u),
						"dist": snappedf(u.position.distance_to(t.position), 0.1), "pos": [snappedf(u.position.x, 0.1), snappedf(u.position.y, 0.1)]})
			if float(r["stuck_run"]) >= STUCK_SECONDS:
				fm["stuck_s"] = float(fm["stuck_s"]) + dt
		else:
			r["stuck_run"] = 0.0
	# Partner and active unit overlap, at least one wants to move and hardly does
	for side in sim.sides:
		var a = sim.get_active_unit(side)
		var p = sim.get_partner_unit(side)
		if a == null or p == null or not a.is_on_field() or not p.is_on_field():
			continue
		var gap: float = a.position.distance_to(p.position) - a.radius - p.radius
		if gap > 16.0:
			continue
		for x in [a, p]:
			if x.state in ["approaching", "retreating", "seeking"] and x.velocity.length() < sim.effective_speed(x) * 0.35:
				var fx: Dictionary = _form(x)
				fx["crowd_s"] = float(fx["crowd_s"]) + dt


func _expire_eff(u, r: Dictionary) -> void:
	var keep: Array = []
	for p in r["pending_eff"]:
		if bool(p["ok"]):
			_move(String(p["move"]))["effective"] = int(_move(String(p["move"]))["effective"]) + 1
		elif int(sim.tick) > int(p["deadline"]):
			_move(String(p["move"]))["wasted"] = int(_move(String(p["move"]))["wasted"]) + 1
		else:
			keep.append(p)
	r["pending_eff"] = keep


# --- Rescuing a low-HP fighter

func _sample_rescue() -> void:
	for side in sim.sides:
		_sample_pressure(side)
	for side in sim.sides:
		var u = sim.get_active_unit(side)
		if u == null or not u.is_on_field() or not _u.has(u.id):
			continue
		var r: Dictionary = _u[u.id]
		var hist: Array = r["rescue_hist"]
		if u.hp_ratio() >= LOW_HP:
			continue
		var swap_ok := false
		var shield_ok := false
		for c in sim.get_hand(side):
			var card: Dictionary = c
			match String(card["kind"]):
				"swap":
					for b in sim.get_bench_units(side):
						if b.hp_ratio() > u.hp_ratio() + 0.2 and bool(sim.can_play_card(side, String(card["card_id"]), {"unit_id": b.id}).get("ok", false)):
							swap_ok = true
				"shield":
					if not u.has_shield() and bool(sim.can_play_card(side, String(card["card_id"]), {"unit_id": u.id}).get("ok", false)):
						shield_ok = true
		hist.append({"t": sim.elapsed, "swap": swap_ok, "shield": shield_ok})


func _check_faint_rescue(u) -> void:
	faint_rescue["faints"] = int(faint_rescue["faints"]) + 1
	if not _u.has(u.id):
		return
	var hist: Array = _u[u.id]["rescue_hist"]
	var sw := 0.0
	var sh := 0.0
	var any := 0.0
	for h in hist:
		if sim.elapsed - float(h["t"]) > RESCUE_LOOKBACK:
			continue
		if bool(h["swap"]):
			sw += 0.5
		if bool(h["shield"]):
			sh += 0.5
		if bool(h["swap"]) or bool(h["shield"]):
			any += 0.5
	if sw >= RESCUE_MIN_SECONDS:
		faint_rescue["with_swap"] = int(faint_rescue["with_swap"]) + 1
	if sh >= RESCUE_MIN_SECONDS:
		faint_rescue["with_shield"] = int(faint_rescue["with_shield"]) + 1
	if any >= RESCUE_MIN_SECONDS:
		faint_rescue["with_any"] = int(faint_rescue["with_any"]) + 1
		if (faint_rescue["examples"] as Array).size() < 20:
			(faint_rescue["examples"] as Array).append({"seed": _match_info["seed"], "a": _match_info["a"], "b": _match_info["b"],
				"unit": u.id, "form": _form_key(u), "at": snappedf(sim.elapsed, 0.01), "swap_s": sw, "shield_s": sh,
				"profile": sim.tactics_profile(u.side)})


func _sample_pressure(side: String) -> void:
	if not _press_q.has(side):
		_press_q[side] = []
	var q: Array = _press_q[side]
	while not q.is_empty() and sim.elapsed - float(q[0]["t"]) > 1.0:
		var s: Dictionary = q.pop_front()
		pressure["low_samples"] = int(pressure["low_samples"]) + 1
		if bool(s["hit"]):
			pressure["low_hit"] = int(pressure["low_hit"]) + 1
			if not bool(s["pressure"]):
				pressure["low_hit_no_pressure"] = int(pressure["low_hit_no_pressure"]) + 1
				if bool(s["shield_ok"]):
					pressure["low_hit_no_pressure_shield_ok"] = int(pressure["low_hit_no_pressure_shield_ok"]) + 1
	var u = sim.get_active_unit(side)
	var ai = sim._tactics.get(side)
	if u == null or ai == null or not u.is_on_field() or u.has_shield():
		return
	if u.hp_ratio() >= float(ai.params(sim).get("shield_hp_threshold", 0.5)):
		return
	var shield_ok := false
	for c in sim.get_hand(side):
		if String(c["kind"]) == "shield" and bool(sim.can_play_card(side, String(c["card_id"]), {"unit_id": u.id}).get("ok", false)):
			shield_ok = true
	q.append({"t": sim.elapsed, "unit": u.id, "pressure": ai._under_pressure(sim), "shield_ok": shield_ok, "hit": false})


# One segment of a role mode, from an ai_decision to the next: count, attacks, duration.
func _end_episode(r: Dictionary) -> void:
	var m := String(r.get("ep_mode", ""))
	if m == "" or not forms.has(String(r["form"])):
		return
	var fm: Dictionary = forms[String(r["form"])]
	var eps: Dictionary = fm["episodes"]
	if not eps.has(m):
		eps[m] = {"n": 0, "zero": 0, "secs": 0.0, "attacks": 0}
	var e: Dictionary = eps[m]
	e["n"] = int(e["n"]) + 1
	e["secs"] = float(e["secs"]) + (sim.elapsed - float(r["ep_start"]))
	e["attacks"] = int(e["attacks"]) + int(r["ep_attacks"])
	if int(r["ep_attacks"]) == 0:
		e["zero"] = int(e["zero"]) + 1
	r["ep_mode"] = ""


# The gate that holds back a ready move in range, checked in the order of unit_ai._think and
# _try_attack:
#   hold_fire:<mode>   the role tactics hold fire
#   unsupported_kind   the unit AI never uses this kind of ready move
#   chase_gate         melee or tank still chasing although a ranged move is ready
#   pressing_gate      a pressing ranged unit out of melee reach
#   too_close          at contact with a melee move almost ready
#   other|style|mode|state   anything else, such as dodging or guarding
func _idle_reason(u, t, ready: Array, mem: Dictionary) -> String:
	var mode: String = sim._unit_ai.roles.mode_of(u)
	var ai = sim._unit_ai
	var has_ranged_dmg := false
	for mid in u.move_ids:
		var mv: Dictionary = cfg.move(mid)
		if String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0:
			has_ranged_dmg = true
	if mode == "kite_step" or (mode == "disengage" and u.move_style != "ranged" and not has_ranged_dmg):
		return "hold_fire:" + mode
	var melee_id: String = ai._pick_move(sim, u, "melee")
	var proj_id: String = ai._pick_move(sim, u, "projectile")
	var usable := false
	for mid in ready:
		if (mid == melee_id or mid == proj_id) and _in_range(u, t, mid):
			usable = true
	if not usable:
		return "unsupported_kind"
	var d: float = u.position.distance_to(t.position)
	var edge: float = d - u.radius - t.radius
	var melee_reach: float = float(cfg.move(melee_id).get("range", 0.0)) if melee_id != "" else 0.0
	var proj_live: bool = proj_id != "" and ready.has(proj_id) and _in_range(u, t, proj_id)
	var melee_live: bool = melee_id != "" and ready.has(melee_id) and _in_range(u, t, melee_id)
	if proj_live and not melee_live and melee_id != "" and edge > melee_reach * 1.25:
		var poking_speedster: bool = u.role == "speedster" and mode in ["wait_window", "disengage"]
		if (u.move_style == "melee" or u.move_style == "tank") and not poking_speedster \
				and float(mem.get("chase_time", 0.0)) < cfg.get_float("combat", "melee_projectile_fallback_seconds", 3.0):
			return "chase_gate"
		if u.move_style == "ranged" and bool(mem.get("pressing", false)):
			return "pressing_gate"
	if proj_live and not melee_live and melee_id != "" and d < u.preferred_range * ai.MIN_FIRE_RATIO and float(u.move_cooldowns.get(melee_id, 0.0)) < 0.3:
		return "too_close"
	return "other|%s|%s|%s" % [u.move_style, mode, u.state]
