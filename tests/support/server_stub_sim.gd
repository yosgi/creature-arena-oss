extends RefCounted

# Battle stub for the server suites. It implements by duck typing what the server calls on BattleSim
# with simple, fixed rules:
# - an empty match is a 1v1 (player, opponent); mode "2v2" has a1 and a2 (team A), b1 and b2 (team
#   B);
# - each seat has 2 units, 3 poké balls and 3 cards: shield (1), swap (2), terrain (1);
# - each seat gains 1 ball per second up to 5, and active units lose HP every tick; drain_a and
#   drain_b set the pace and so decide the winner (team A loses HP more slowly by default);
# - set_tactics and set_terrain record their arguments for assertions;
# - at signature_tick the first seat gets a signature card (private event signature_ready);
# - at time_limit the team with more total HP wins, equal totals are a draw.

const WORLD := Vector2(480, 576)
const TIME_EPSILON := 0.000001
const MAX_CATCHUP_STEPS := 10


class StubConfig:
	extends RefCounted
	var data: Dictionary = {"version": 99}


var config = StubConfig.new()
var rng_seed: int = 0
var draw_seeds: Dictionary = {}  # Per-seat draw seeds from the server; tests assert that they differ and never leak
var match_param: Dictionary = {}  # The match passed by the server; tests assert its seats and teams
var mode: String = "1v1"
var sides: Array[String] = []
var side_team: Dictionary = {}
var tick_rate: int = 30
var tick: int = 0
var elapsed: float = 0.0
var is_over: bool = false
var winner: String = ""
var winner_team: String = ""
var end_reason: String = ""
var time_limit: float = 600.0
var signature_tick: int = 20
var units: Dictionary = {}
var teams: Dictionary = {}
var active: Dictionary = {}
var hands: Dictionary = {}
var pokeballs: Dictionary = {}
var tactics_enabled: Dictionary = {}
var tactics_profiles: Dictionary = {}
var terrain: String = "neutral"
var terrain_by: String = ""
var drain_a: float = 0.05
var drain_b: float = 0.1
var play_count: int = 0  # Plays that took effect; tests use it to prove a replayed request ran only once
var plays: Array = []            # [{side, card_id}]
var _events: Array = []
var _acc: float = 0.0
var _next_card: Dictionary = {}


func _init(p_seed: int = 1, p_draw_seeds: Dictionary = {}, p_match: Dictionary = {}) -> void:
	rng_seed = p_seed
	draw_seeds = p_draw_seeds.duplicate()
	match_param = p_match.duplicate(true)
	if p_match.is_empty():
		sides = ["player", "opponent"]
		side_team = {"player": "A", "opponent": "B"}
	else:
		mode = str(p_match.get("mode", "1v1"))
		var seat_list: Array = p_match.get("seats", [])
		for s in seat_list:
			var seat: Dictionary = s
			sides.append(str(seat["side"]))
			side_team[str(seat["side"])] = str(seat["team"])
	for side in sides:
		tactics_enabled[side] = true
		_next_card[side] = 1
		var roster: Array = []
		var lane := sides.find(side)
		for slot in 2:
			var id := "%s_%d" % [side, slot]
			var y := 480.0 if side_team[side] == "A" else 96.0
			units[id] = {
				"id": id, "side": side, "team": side_team[side], "slot": slot, "creature_id": "stub",
				"hp": 100.0, "max_hp": 100.0, "position": Vector2(80.0 + 80.0 * lane + 40.0 * slot, y),
				"facing": 0, "velocity": Vector2.ZERO, "state": "idle" if slot == 0 else "benched",
				"target_id": "", "current_move_id": "", "action_time_left": 0.0,
				"shield_time_left": 0.0, "signature_charge": 0.0, "signature_cooldown": 0.0,
			}
			roster.append(id)
		teams[side] = roster
		active[side] = "%s_0" % side
		pokeballs[side] = 3
		hands[side] = []
	_emit("battle_started", {})
	for side in sides:
		for def_id in ["shield", "swap", "terrain"]:
			var card := _new_card(side, def_id)
			var hand: Array = hands[side]
			hand.append(card)
			_emit("card_drawn", {"side": side, "card": card.duplicate(true), "reason": "start"})


func _new_card(side: String, def_id: String, unit_id: String = "") -> Dictionary:
	var n: int = _next_card[side]
	_next_card[side] = n + 1
	return {
		"card_id": "%s_c%d" % [side, n], "def_id": def_id, "kind": def_id,
		"arg": "grass" if def_id == "terrain" else "", "unit_id": unit_id,
		"move_id": "stub_move" if def_id == "signature" else "",
	}


func team_of(side: String) -> String:
	return str(side_team.get(side, ""))


func team_sides(team: String) -> Array:
	return sides.filter(func(s): return side_team[s] == team)


func teammates(side: String) -> Array:
	return team_sides(team_of(side)).filter(func(s): return s != side)


func enemy_sides(side: String) -> Array:
	return sides.filter(func(s): return side_team[s] != team_of(side))


func set_tactics_enabled(side: String, enabled: bool) -> void:
	tactics_enabled[side] = enabled


func set_tactics(side: String, enabled: bool, profile_id: String = "default") -> void:
	tactics_enabled[side] = enabled
	tactics_profiles[side] = profile_id


func set_terrain(terrain_id: String, by_side: String, _by_unit: String = "", _max_duration: float = -1.0) -> void:
	terrain = terrain_id
	terrain_by = by_side
	_emit("terrain_changed", {"terrain": terrain_id, "duration": 10.0, "by_side": by_side, "by_unit": ""})


func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_acc += delta
	var dt := 1.0 / float(tick_rate)
	var steps := 0
	while _acc + TIME_EPSILON >= dt and steps < MAX_CATCHUP_STEPS:
		step()
		_acc -= dt
		steps += 1
	if _acc >= dt:
		_acc = 0.0


func step() -> void:
	if is_over:
		return
	tick += 1
	elapsed += 1.0 / float(tick_rate)
	for side in sides:
		var u: Dictionary = units[active[side]]
		u["hp"] = maxf(1.0, float(u["hp"]) - (drain_a if side_team[side] == "A" else drain_b))
		if tick % tick_rate == 0 and int(pokeballs[side]) < 5:
			pokeballs[side] = int(pokeballs[side]) + 1
			_emit("pokeballs_changed", {"side": side, "pokeballs": pokeballs[side], "delta": 1, "reason": "natural"})
	if tick == signature_tick:
		var first := sides[0]
		var card := _new_card(first, "signature", "%s_0" % first)
		var hand: Array = hands[first]
		hand.append(card)
		_emit("signature_ready", {"side": first, "unit_id": "%s_0" % first, "card": card.duplicate(true)})
	if elapsed + TIME_EPSILON >= time_limit:
		var hp := {"A": 0.0, "B": 0.0}
		for side in sides:
			hp[side_team[side]] = float(hp[side_team[side]]) + float(units[active[side]]["hp"])
		is_over = true
		end_reason = "time_limit"
		winner_team = "draw" if is_equal_approx(float(hp["A"]), float(hp["B"])) else ("A" if float(hp["A"]) > float(hp["B"]) else "B")
		if mode == "2v2" or winner_team == "draw":
			winner = winner_team
		else:
			winner = "player" if winner_team == "A" else "opponent"
		_emit("battle_ended", {"winner": winner, "winner_team": winner_team, "reason": end_reason})


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func get_hand(side: String) -> Array:
	var hand: Array = hands.get(side, [])
	return hand.duplicate(true)


func get_side_state(side: String) -> Dictionary:
	var hand: Array = hands.get(side, [])
	return {"pokeballs": pokeballs.get(side, 0), "pokeball_progress": 0.0, "draw_progress": 0.0, "hand_count": hand.size(), "team": team_of(side)}


func get_card_cost(card_id: String, side: String) -> int:
	var card := _find_card(side, card_id)
	return _cost(str(card.get("def_id", "")))


func _cost(def_id: String) -> int:
	match def_id:
		"swap":
			return 2
		"signature":
			return 0
		_:
			return 1


func _find_card(side: String, card_id: String) -> Dictionary:
	var hand: Array = hands.get(side, [])
	for c in hand:
		var card: Dictionary = c
		if str(card["card_id"]) == card_id:
			return card
	return {}


func _in_world(p: Vector2) -> bool:
	return p.x >= 0.0 and p.y >= 0.0 and p.x <= WORLD.x and p.y <= WORLD.y


func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	if is_over:
		return {"ok": false, "reason": "battle_over", "cost": 0}
	var card := _find_card(side, card_id)
	if card.is_empty():
		return {"ok": false, "reason": "card_not_in_hand", "cost": 0}
	var def_id := str(card["def_id"])
	var cost := _cost(def_id)
	if int(pokeballs[side]) < cost:
		return {"ok": false, "reason": "insufficient_pokeballs", "cost": cost}
	match def_id:
		"shield":
			if target.has("unit_id") and str(target["unit_id"]) != str(active[side]):
				return {"ok": false, "reason": "invalid_target", "cost": cost}
		"swap":
			if target.has("unit_id"):
				var uid := str(target["unit_id"])
				if not units.has(uid) or str(units[uid]["side"]) != side or uid == str(active[side]):
					return {"ok": false, "reason": "invalid_target", "cost": cost}
		"terrain":
			if target.has("point") and (not target["point"] is Vector2 or not _in_world(target["point"])):
				return {"ok": false, "reason": "invalid_target", "cost": cost}
		"signature":
			if not target.has("point") or not target["point"] is Vector2 or not _in_world(target["point"]):
				return {"ok": false, "reason": "invalid_target", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	var check := can_play_card(side, card_id, target)
	if not bool(check["ok"]):
		_emit("card_rejected", {"side": side, "card_id": card_id, "reason": check["reason"]})
		return false
	var card := _find_card(side, card_id)
	var hand: Array = hands[side]
	hand.erase(card)
	var cost: int = check["cost"]
	if cost > 0:
		pokeballs[side] = int(pokeballs[side]) - cost
		_emit("pokeballs_changed", {"side": side, "pokeballs": pokeballs[side], "delta": -cost, "reason": "card"})
	if str(card["def_id"]) == "swap":
		var out_id := str(active[side])
		var in_id := str(target.get("unit_id", "%s_1" % side if out_id.ends_with("_0") else "%s_0" % side))
		units[out_id]["state"] = "benched"
		units[in_id]["state"] = "idle"
		active[side] = in_id
	play_count += 1
	plays.append({"side": side, "card_id": card_id})
	_emit("card_played", {
		"side": side, "team": team_of(side), "card_id": card_id, "def_id": card["def_id"], "kind": card["kind"], "arg": card["arg"],
		"unit_id": card["unit_id"], "target": target.duplicate(true), "cost": cost,
	})
	# Draw a replacement at once; the private card_drawn event proves draws stay hidden from other
	# seats
	var drawn := _new_card(side, "terrain")
	hand.append(drawn)
	_emit("card_drawn", {"side": side, "card": drawn.duplicate(true), "reason": "draw"})
	return true


func snapshot(viewer_side: String) -> Dictionary:
	var unit_out := {}
	for id in units:
		var u: Dictionary = units[id]
		unit_out[id] = u.duplicate(true)
	var side_out := {}
	for side in sides:
		side_out[side] = get_side_state(side)
	return {
		"tick": tick, "elapsed": elapsed, "terrain": terrain, "terrain_time_left": 0.0, "mode": mode,
		"is_over": is_over, "winner": winner, "winner_team": winner_team, "end_reason": end_reason,
		"teams": teams.duplicate(true), "active": active.duplicate(true),
		"units": unit_out, "projectiles": [], "telegraphs": [], "sides": side_out,
		"hand": get_hand(viewer_side) if sides.has(viewer_side) else [],
	}


func _emit(type: String, fields: Dictionary) -> void:
	var ev := {"type": type, "time": elapsed, "tick": tick}
	ev.merge(fields)
	_events.append(ev)
