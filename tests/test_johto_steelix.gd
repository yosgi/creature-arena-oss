extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	cfg.data["moves"]["test_heavy_windup"] = {"kind": "melee", "power": 20}
	var content = ContentIndex.load_default()
	check(content.forms_of_family("onix") == ["onix", "steelix"] and content.forms_of_family("steelix").is_empty(), "Steelix extends the existing Onix family")
	var saved := {
		"unlocked":["onix","charmander","squirtle","bulbasaur"],
		"team":["onix","charmander","squirtle"],
		"online_team":["squirtle","onix","bulbasaur"]
	}
	var clean: Dictionary = SaveStore.sanitize(saved, content)
	check(clean.team == saved.team and clean.online_team == saved.online_team and clean.unlocked.has("onix"), "existing Onix teams and unlock survive")
	var sim = BattleSim.new(cfg, 20813, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["onix","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var snake = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(snake.form_id == "onix" and snake.type == "rock" and snake.secondary_type == "ground", "Onix opens with its original form and types")
	check(snake.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_slam", "canon_rock_throw"] and is_equal_approx(snake.visual_scale, 0.86), "Onix retains its original kit and size")
	snake.signature_charge = 1.0
	snake.hp -= 20
	check(sim.rules.find_signature_card("player", snake.id).is_empty(), "Onix banks charge without an available ultimate")
	sim.evolve_unit(snake)
	check(snake.form_id == "steelix" and snake.type == "steel" and snake.secondary_type == "ground" and snake.max_hp - snake.hp == 20, "evolution changes typing and preserves missing HP")
	check(snake.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["johto_steelix_iron_tail", "johto_steelix_dragon_breath"], "Steelix has its own attacks")
	check(sim.rules.find_signature_card("player", snake.id).get("move_id") == "johto_steelix_heavy_slam", "Steelix can spend the banked charge")
	snake.speed = 0
	snake.position = Vector2(220,420)
	snake.facing = Vector2.UP
	rival.position = Vector2(220,350)
	sim.identity.on_windup(sim, rival, "test_heavy_windup")
	check(is_equal_approx(sim.identity.damage_taken_mult(snake, rival), 0.78), "nearby windups trigger frontal defense")
	rival.position = Vector2(220,500)
	check(is_equal_approx(sim.identity.damage_taken_mult(snake, rival), 1.0), "the brace leaves its rear open")
	rival.position = Vector2(220,285)
	rival.max_hp = 5000
	rival.hp = 5000
	sim.apply_hit(snake, rival, snake.move_ids[1])
	check(rival.has_status("slow"), "a distant Dragon Breath hit slows")
	var center_x: float = rival.position.x
	sim.start_signature(snake, snake.signature_move_id, rival.position)
	var pulses: Array[Vector2] = []
	for i in 135:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == snake.signature_move_id:
				pulses.append(event.center)
	check(pulses.size() == 4 and pulses.all(func(p: Vector2) -> bool: return is_equal_approx(p.x, center_x)), "Heavy Slam pulses four times along its announced lane")
	if pulses.size() == 4:
		check(pulses[0].y < pulses[1].y and pulses[0] == pulses[2] and pulses[1] == pulses[3], "the impacts alternate between the upper and lower field")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", snake.id, 5.0)
	var ally = sim.get_active_unit("player")
	check(snake.has_status("taunt") and not ally.has_status("taunt"), "Block places the taunt on Steelix")
	check(ally.has_status("partner_guard") and not rival.has_status("partner_guard"), "Block protects the active ally")
	if failures == 0:
		print("PASS test_johto_steelix")
	quit(failures)
