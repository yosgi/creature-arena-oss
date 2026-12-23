extends SceneTree
# Read the field's family and stage mapping and check it against the real battle catalog.
const Factory = preload("res://server/battle_sim_factory.gd")

func _initialize():
	var entries = JSON.parse_string(OS.read_string_from_stdin(65536))
	if not entries is Array or entries.is_empty():
		quit(1)
		return
	var failures := []
	for entry in entries:
		var seats = [{"side":"player","roster":[entry.family],"start_stage":entry.stage},
			{"side":"opponent","roster":["squirtle"]}]
		var sim = Factory.create(1, {"player":1,"opponent":2}, {"mode":"1v1","seats":seats})
		var mon = sim.get_active_unit("player")
		if not sim.match_issues.is_empty() or mon == null or mon.evolution_stage != entry.stage or mon.form_id != entry.form:
			failures.append([entry, sim.match_issues, mon.form_id if mon else "missing"])
	print("@forms", JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)
