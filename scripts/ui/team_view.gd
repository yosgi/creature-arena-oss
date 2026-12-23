extends RefCounted

# Side, team and relation rules shared by the arena and the HUD, with their colours and the short 2v2 tags.
# Uses sides, mode, team_of, teammates and enemy_sides when the simulation has them. Otherwise the team follows from the
# side name: "opponent" and names starting with b are team B, everything else is team A.
# Relations are self (the viewer), mate and enemy; 1v1 battles only use self and enemy.

const Loc := preload("res://scripts/i18n/loc.gd")

const SELF := Color("4fc3f7")            # the viewer
const MATE := Color("b48cff")            # teammate: friendly, but not the viewer
const ENEMY := Color("ff6b5e")           # enemy team
const PARTNER_TEAM := Color("7cf2c2")    # partner on the viewer's team; the outer ring still tells whose it is
const PARTNER_ENEMY := Color("ffb15e")   # enemy partner
const MATE_TELEGRAPH_EDGE := Color("efe6ff")


static func _has(sim, method: String) -> bool:
	return sim != null and sim is Object and (sim as Object).has_method(method)


static func _field(sim, key: String):
	if sim == null or not (sim is Object):
		return null
	return (sim as Object).get(key)


# In the order of sim.sides; falls back to the keys of `active`, then to player and opponent.
static func sides(sim) -> Array:
	var s = _field(sim, "sides")
	if s is Array and not (s as Array).is_empty():
		return (s as Array).duplicate()
	var act = _field(sim, "active")
	if act is Dictionary and not (act as Dictionary).is_empty():
		return (act as Dictionary).keys()
	return ["player", "opponent"]


static func mode(sim) -> String:
	var m = _field(sim, "mode")
	if m != null and str(m) != "":
		return str(m)
	return "2v2" if sides(sim).size() > 2 else "1v1"


# More than two sides: 2v2, and the 2v1 boss battles of the co-op adventure.
static func is_team_mode(sim) -> bool:
	return mode(sim) != "1v1"


static func team_of(sim, side: String) -> String:
	if side == "":
		return ""
	if _has(sim, "team_of"):
		var t = sim.team_of(side)
		if t != null and str(t) != "":
			return str(t)
	return guess_team(side)


# Used before setup, when only the side name is known.
static func guess_team(side: String) -> String:
	if side == "opponent" or side.begins_with("b"):
		return "B"
	return "A"


static func teammates(sim, side: String) -> Array:
	if _has(sim, "teammates"):
		var t = sim.teammates(side)
		if t is Array:
			return (t as Array).duplicate()
	var out: Array = []
	var team := team_of(sim, side)
	for s in sides(sim):
		if str(s) != side and team_of(sim, str(s)) == team:
			out.append(str(s))
	return out


static func enemy_sides(sim, side: String) -> Array:
	if _has(sim, "enemy_sides"):
		var e = sim.enemy_sides(side)
		if e is Array:
			return (e as Array).duplicate()
	var out: Array = []
	var team := team_of(sim, side)
	for s in sides(sim):
		if team_of(sim, str(s)) != team:
			out.append(str(s))
	return out


# "" for a neutral side, such as a barrel without an owner.
static func relation(sim, viewer: String, side: String) -> String:
	if side == "":
		return ""
	if side == viewer:
		return "self"
	return "mate" if team_of(sim, side) == team_of(sim, viewer) else "enemy"


static func relation_color(rel: String) -> Color:
	match rel:
		"self":
			return SELF
		"mate":
			return MATE
	return ENEMY


static func partner_color(rel: String) -> Color:
	return PARTNER_ENEMY if rel == "enemy" else PARTNER_TEAM


# Team B viewers see the arena rotated by 180 degrees.
static func viewer_flipped(sim, viewer: String) -> bool:
	return team_of(sim, viewer) == "B"


# Short 2v2 tag for status cards and units: you, mate, or rival 1 / 2 in the order of enemy_sides.
static func tag_ref(sim, viewer: String, side: String) -> Dictionary:
	match relation(sim, viewer, side):
		"self":
			return {"loc": "battle.tag.you", "params": {}}
		"mate":
			return {"loc": "battle.tag.mate", "params": {}}
		"enemy":
			var idx: int = enemy_sides(sim, viewer).find(side)
			return {"loc": "battle.tag.foe", "params": {"n": maxi(1, idx + 1)}}
	return {}
