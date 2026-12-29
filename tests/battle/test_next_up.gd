extends SceneTree

# Who comes in when the active creature faints: the one its trainer framed, if that one can come, else the next in the team.

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")

var failures := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func _sim(config, seed := 7):
	return BS.new(config, seed, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": ["charmander", "squirtle", "bulbasaur"]},
		{"side": "opponent", "roster": ["squirtle", "bulbasaur", "charmander"]}]})


# The active one of the player faints; who stands there afterwards.
func _after_faint(config, chosen: String, setup := Callable()) -> String:
	var sim = _sim(config)
	for n in 60:
		sim.step()
	if chosen != "":
		sim.next_up["player"] = chosen
	if setup.is_valid():
		setup.call(sim)
	sim.units[sim.active["player"]].hp = 0
	for n in 120:
		sim.step()
		if sim.units[sim.active["player"]].is_alive():
			break
	return sim.active["player"]


func _initialize() -> void:
	var config = BC.load_default().for_adventure()
	_check(_after_faint(config, "") == "player_1", "without a choice the next in the team comes")
	_check(_after_faint(config, "player_2") == "player_2", "the chosen one comes")
	_check(_after_faint(config, "player_2", func(sim): sim.units["player_2"].hp = 0) == "player_1", "a chosen one that has fainted does not")
	_check(_after_faint(config, "player_0") == "player_1", "nor the one that just fainted")
	_check(_after_faint(config, "opponent_1") == "player_1", "nor one of the other side")
	_check(_after_faint(config, "nobody") == "player_1", "nor a name that nobody has")
	_check(_after_faint(config, "player_2", func(sim): sim.units["player_2"].state = "partner") == "player_1", "nor one that is out on the field")
	var sim = _sim(config)
	sim.next_up["player"] = "player_2"
	sim.units["opponent_0"].hp = 0
	for n in 120:
		sim.step()
		if sim.active["opponent"] != "opponent_0":
			break
	_check(sim.active["opponent"] == "opponent_1", "the choice of one side means nothing to the other")
	# Who never chose: the same battle step by step. A choice that is never needed changes nothing either.
	var one = _sim(config, 11)
	var two = _sim(config, 11)
	two.next_up["player"] = "player_1"
	var same := true
	for n in 900:
		one.step()
		two.step()
		same = same and one.state_hash() == two.state_hash()
	_check(same, "naming the one who would come anyway changes no step")
	_check(_sim(config).next_up.is_empty(), "a new battle remembers nobody")
	if failures == 0:
		print("PASS next up: %d checks" % checks)
	quit(1 if failures else 0)
