extends RefCounted

# Remembers a whole simulation and puts it back, exactly, in place: every object keeps its identity, so whoever holds one
# notices nothing. Used by timed_press.gd to look one step ahead before a creature is beaten. The configuration never
# changes in a battle and is left out.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")

var _objects: Array = []      # [object, {property: value}]
var _containers: Array = []   # [array or dictionary, shallow copy]
var _seen := {}               # instance id -> true


static func take(sim) -> RefCounted:
	var out = new()
	out._keep(sim)
	return out


func put_back() -> void:
	for row in _containers:
		var it = row[0]
		it.clear()
		if it is Array:
			it.append_array(row[1])
		else:
			it.merge(row[1])
	for row in _objects:
		for p in row[1]:
			row[0].set(p, row[1][p])


func _keep(value: Variant) -> void:
	if value is Array or value is Dictionary:
		if value.is_read_only():
			return
		_containers.append([value, value.duplicate()])
		for inner in (value if value is Array else value.values()):
			if inner is Array or inner is Dictionary or inner is Object:
				_keep(inner)
	elif value is RandomNumberGenerator:
		_objects.append([value, {"seed": value.seed, "state": value.state}])
	elif value is RefCounted and not value is BattleConfig and value.get_script() != null and not _seen.has(value.get_instance_id()):
		_seen[value.get_instance_id()] = true
		var kept := {}
		_objects.append([value, kept])
		for p in value.get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var own: Variant = value.get(p["name"])
				kept[p["name"]] = own
				if own is Array or own is Dictionary or own is Object:
					_keep(own)
