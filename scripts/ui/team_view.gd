extends RefCounted

# Side, team and relation rules shared by the arena and the HUD, with their colours and the short 2v2 tags.
# Uses sides, mode, team_of, teammates and enemy_sides when the simulation has them. Otherwise the team follows from the
# side name: "opponent" and names starting with b are team B, everything else is team A.
# Relations are self (the viewer), mate and enemy; 1v1 battles only use self and enemy.
# Two people may share the screen, where "you" and "ally" name nobody. A client that knows the trainers calls
# set_trainers; labels then show their names, and each player keeps one colour and one mark on every screen.

const BattleText := preload("res://scripts/ui/battle_text.gd")

const SELF := Color("4fc3f7")            # the viewer
const MATE := Color("b48cff")            # teammate: friendly, but not the viewer
const ENEMY := Color("ff6b5e")           # enemy team
const PARTNER_TEAM := Color("7cf2c2")    # partner on the viewer's team; the outer ring still tells whose it is
const PARTNER_ENEMY := Color("ffb15e")   # enemy partner
const MATE_TELEGRAPH_EDGE := Color("efe6ff")
# Marks beside a name and on the ground ring, so that colour is never the only difference.
const MARK_ENEMY := 0                    # cross, spiked ring
const MARK_FIRST := 1                    # triangle: first player, or the viewer
const MARK_SECOND := 2                   # diamond: second player, or the teammate
const PLAYER_COLORS: Array[Color] = [ENEMY, Color("ffe27a"), Color("8fe6ff")]   # by mark; as in the adventure
const TRAINERS := &"trainers"            # metadata of the simulation object: side -> {name, mark}
const MAX_NAME := 16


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


# --- Trainers ---

# data: side -> {name, mark}, from the network. Names are shown as plain text; control characters and the braces of
# translation placeholders are removed. A side without an entry has no person behind it.
static func set_trainers(sim, data: Dictionary) -> void:
	if sim == null or not (sim is Object):
		return
	var clean: Dictionary = {}
	for side in data:
		var entry: Variant = data[side]
		if entry is Dictionary:
			clean[str(side)] = {"name": plain_name(str(entry.get("name", ""))), "mark": clampi(int(entry.get("mark", MARK_ENEMY)), 0, 2)}
	(sim as Object).set_meta(TRAINERS, clean)


static func plain_name(raw: String) -> String:
	var out := ""
	for i in mini(raw.length(), 64):
		var code := raw.unicode_at(i)
		if code >= 32 and code != 127 and not (code >= 0x80 and code < 0xa0) and not (code >= 0x200b and code <= 0x202e) and raw[i] not in ["{", "}"]:
			out += raw[i]
	return out.strip_edges().left(MAX_NAME)


static func has_trainers(sim) -> bool:
	return sim != null and sim is Object and (sim as Object).has_meta(TRAINERS)


static func _trainer(sim, side: String) -> Dictionary:
	return (sim as Object).get_meta(TRAINERS).get(side, {}) if has_trainers(sim) else {}


# "" when nobody is known.
static func trainer_name(sim, side: String) -> String:
	return str(_trainer(sim, side).get("name", ""))


static func mark(sim, viewer: String, side: String) -> int:
	if has_trainers(sim):
		return int(_trainer(sim, side).get("mark", MARK_ENEMY))
	match relation(sim, viewer, side):
		"self":
			return MARK_FIRST
		"mate":
			return MARK_SECOND
	return MARK_ENEMY


# Colour of a side: the player's own with trainers, otherwise that of the relation.
static func side_color(sim, viewer: String, side: String) -> Color:
	if has_trainers(sim):
		return PLAYER_COLORS[mark(sim, viewer, side)]
	return relation_color(relation(sim, viewer, side))


static func _creature_name(sim, side: String) -> Dictionary:
	var active: Variant = _field(sim, "active")
	var units: Variant = _field(sim, "units")
	if not (active is Dictionary and units is Dictionary):
		return {}
	var unit = units.get(str(active.get(side, "")))
	var config: Variant = _field(sim, "config")
	return BattleText.unit_ref(unit, config.data if config is Object else config) if unit != null else {}


# Short name of a side for status cards and creatures: the trainer, or the creature itself when it fights alone. Without
# known trainers: you, ally, or foe 1 / 2 in the order of enemy_sides.
static func tag_ref(sim, viewer: String, side: String) -> Dictionary:
	var trainer := trainer_name(sim, side)
	if trainer != "":
		return BattleText.content_ref("", trainer)
	if has_trainers(sim):
		var creature := _creature_name(sim, side)
		if not creature.is_empty():
			return creature
	match relation(sim, viewer, side):
		"self":
			return {"loc": "battle.tag.you", "params": {}}
		"mate":
			return {"loc": "battle.tag.mate", "params": {}}
		"enemy":
			var idx: int = enemy_sides(sim, viewer).find(side)
			return {"loc": "battle.tag.foe", "params": {"n": maxi(1, idx + 1)}}
	return {}


# Who did something, as the subject of a sentence about another side.
static func who_ref(sim, viewer: String, side: String) -> Dictionary:
	var trainer := trainer_name(sim, side)
	if trainer != "":
		return BattleText.content_ref("", trainer)
	return {"loc": "battle.who.mate" if relation(sim, viewer, side) == "mate" else "battle.who.rival", "params": {}}
