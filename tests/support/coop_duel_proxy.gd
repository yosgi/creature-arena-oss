extends RefCounted

# Offline stand-in for a co-op adventure (docs/coop_duel_adventure.md), shared by the balance
# suites. It uses the server's own opponent source (coop_catalog.gd), runner and battle factory, but
# plays the player seats with the tactics AI, derives seeds from rng_seed and steps without real
# time. The round rules in play() copy _check_battle_over and _check_coop_round of server/room.gd,
# which cannot be called without room state. Change both together:
#   round 1 plays s0 against b1 and s1 against b2; two wins or two losses (a draw is a loss) decide
#   it;
#   on a split the winner meets the other AI with a fresh team, and that duel decides the adventure.
const CoopCatalog := preload("res://server/coop_catalog.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const BattleSimFactory := preload("res://server/battle_sim_factory.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")

const SEATS: Array[String] = ["s0", "s1"]

var catalog = CoopCatalog.new()
var error: String = ""
var limit: float = 0.0  # Step limit of one lane in seconds: match limit plus slack; beyond it the lane counts as stuck
var player_profile: String = "default"
var support_enabled := true  # Whether the losing player supports the deciding duel, as on the server
const SUPPORT_LEAD_TICKS := 30  # Must equal SUPPORT_LEAD_TICKS in server/room.gd


# encounters_path: the server's opponent data (default data/pve_encounters.json). time_limit: step
# limit of one lane.
func _init(encounters_path: String, time_limit: float) -> void:
	limit = time_limit
	if not catalog.load_from(encounters_path):
		error = catalog.error


func is_ready() -> bool:
	return error.is_empty() and catalog.is_ready()


# The random opponents the server would pick first. Returns {} when nothing qualifies.
func generated(difficulty: String, rng_seed: int) -> Dictionary:
	return catalog.pick_encounter(difficulty, rng_seed)


# A template's own line-up, passed through the server validation, for per-template statistics.
func from_template(data: Dictionary, template: Dictionary, difficulty: String) -> Dictionary:
	return catalog._server_encounter(PveRules.encounter_for_template(data, template, "coop", 1), difficulty)


# Plays one adventure with teams [s0 team, s1 team]. Returns:
# {winner_team: "A" | "B", rounds: 1 | 2, round1: {s0: win/lose, s1: win/lose}, survivor: "" | "s0" | "s1",
#  lanes: [{seat, bot, round, over, time, winner_team, reason, hp_left_a, rejected}],
#  time: the longer round 1 lane plus the deciding duel,
#  reason: time_limit only when both round 1 lanes timed out, or the deciding duel's end_reason,
#  hp_left_a: summed player HP share in the deciding round, issues: [sanity problems]}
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
		# Only a win for A counts; a draw is a loss, as in room.gd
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
		# The round 1 winner faces the AI that beat the partner: s0 meets b2, s1 meets b1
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


# One 1v1 lane. lane_no 0 and 1 are round 1, 2 is the deciding duel; it also salts the seed.
# guests: the losing player's team, which supports the deciding duel through _support_policy.
func _lane(encounter: Dictionary, bot: Dictionary, team: Array, rng_seed: int, lane_no: int, seat: String, round_no: int, issues: Array, guests: Array = []) -> Dictionary:
	var bot_entry := {"side": "opponent", "team": "B", "roster": (bot["roster"] as Array).duplicate()}
	for k in (bot.get("seat_bonus", {}) as Dictionary):
		bot_entry[k] = bot["seat_bonus"][k]
	var player_entry := {"side": "player", "team": "A", "roster": team.duplicate()}
	if not guests.is_empty():
		player_entry["guests"] = guests.duplicate()
	var match_info := {"mode": "1v1", "seats": [player_entry, bot_entry]}
	# Same call as the production factory in game_server.gd
	var runner := BattleRunner.new(func(s: int, d: Dictionary, m: Dictionary): return BattleSimFactory.create(s, d, m))
	var base := "coop-duel|%d|%d" % [rng_seed, lane_no]
	runner.prepare(_seed(base), {"player": _seed(base + "|player"), "opponent": _seed(base + "|opponent")}, match_info)
	runner.enable_tactics("opponent", String(bot.get("profile", "")))
	runner.apply_opening_terrain(String(encounter.get("terrain", "")), "opponent")
	var sim = runner.sim
	# A person plays this seat on the server; here the tactics AI does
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


# The losing player sends a partner when possible, or shields a fighter below half HP without a
# shield.
static func _support_policy(sim) -> Array:
	for g in sim.guests.get("player", []):
		if bool(sim.can_support("player", "partner", String(g))["ok"]):
			return ["partner", String(g)]
	var act = sim.get_active_unit("player")
	if act != null and act.hp_ratio() < 0.5 and not act.has_shield() and bool(sim.can_support("player", "shield")["ok"]):
		return ["shield", ""]
	return []


# Non-negative 63-bit seed from SHA-256, identical on every Godot version and platform.
static func _seed(text: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	var d := ctx.finish()
	var v := 0
	for i in 8:
		v = (v << 8) | int(d[i])
	return v & 0x7fffffffffffffff
