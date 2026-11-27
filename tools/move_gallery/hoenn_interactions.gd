extends RefCounted

const Sim := preload("res://scripts/battle/battle_sim.gd")
const Effects := preload("res://scripts/battle/ultimate_patterns.gd")
const STITCH := "adventure_hoenn_ghost_stitch"
const TOSS := "hoenn_iron_pivot"
const SAND := "adventure_hoenn_dune_crosswind"
const MAGNET := "hoenn_magnetic_grip"
const DASH := "hoenn_rampart_ram"
const GLINT := "hoenn_glint_counter"
const CHIMES := "hoenn_cloud_chimes"
const RIBBON := "hoenn_flowback_lane"
const PLATE := "adventure_hoenn_plate_brace"
const SPORE := "hoenn_spore_patch"
const CREST := "hoenn_ocean_break"
const RIDGE := "adventure_hoenn_magma_vent"
const FOCUS := "hoenn_threefold_focus"
const CLAMP := "adventure_hoenn_iron_clamp"
const TRACER := "hoenn_blue_tracer"
const WAKE := "hoenn_wake_front"

const MOVES := {
	"banette": {"move": STITCH, "kind": "adventure", "slot": 2},
	"mawile": {"move": TOSS, "kind": "ultimate", "slot": -1},
	"flygon": {"move": SAND, "kind": "adventure", "slot": 2},
	"metagross": {"move": MAGNET, "kind": "skill", "slot": 1},
	"sableye": {"move": GLINT, "kind": "skill", "slot": 1},
	"altaria": {"move": CHIMES, "kind": "basic", "slot": 0},
	"milotic": {"move": RIBBON, "kind": "skill", "slot": 1},
	"aggron": {"move": PLATE, "kind": "adventure", "slot": 2},
	"breloom": {"move": SPORE, "kind": "skill", "slot": 1},
	"kyogre": {"move": CREST, "kind": "ultimate", "slot": -1},
	"groudon": {"move": RIDGE, "kind": "adventure", "slot": 2},
	"deoxys": {"move": FOCUS, "kind": "ultimate", "slot": -1},
}

var move_id: String
var alternate: bool
var acted := false
var helper = null
var wind_elapsed := 0.0
var wind_shots := 0
var beat := 0
var start := Vector2.ZERO
var axis := Vector2.RIGHT


func _init(mid: String, scenario: String) -> void:
	move_id = mid
	alternate = scenario == "counter"


func opponent_form() -> String:
	match move_id:
		STITCH: return "aggron" if alternate else "lapras"
		MAGNET: return "aggron"
		SAND: return "kyogre" if alternate else "latios"
		GLINT, RIBBON, FOCUS: return "latios"
		CHIMES: return "metagross"
		PLATE: return "kyogre"
		SPORE: return "latios" if alternate else "aggron"
		RIDGE: return "aggron" if alternate else "latios"
	return "lapras"


func match_for(training_sim, config):
	if move_id != TOSS:
		return training_sim
	return Sim.new(config, 212, {}, {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["mawile"]}, {"side": "a2", "roster": ["snorlax"]},
		{"side": "b1", "roster": ["lapras"]}, {"side": "b2", "roster": ["aron"], "start_stage": 3},
	]})


func stage(sim, caster, target) -> void:
	var heading := Vector2(0.48, -0.88).normalized()
	match move_id:
		STITCH:
			caster.position = Vector2(160, 400)
			target.position = caster.position + heading * 83.0
		TOSS:
			caster.position = Vector2(164, 366)
			target.position = Vector2(207, 326)
			helper = sim.get_active_unit("b2")
			helper.position = Vector2(116, 292) if alternate else Vector2(310, 246)
			helper.state = "idle"
			var onlooker = sim.get_active_unit("a2")
			onlooker.position = Vector2(306, 401)
			onlooker.state = "idle"
		SAND:
			caster.position = Vector2(170, 411)
			target.position = caster.position + heading * 100.0
		MAGNET:
			caster.position = Vector2(145, 408)
			target.position = caster.position + heading * 136.0
		GLINT, CHIMES, RIBBON, PLATE, SPORE, CREST, RIDGE, FOCUS:
			var distance := 127.0
			match move_id:
				GLINT, RIBBON: distance = 145.0
				CHIMES: distance = 91.0
				PLATE, SPORE: distance = 81.0
				RIDGE: distance = 112.0
			caster.position = Vector2(162, 394)
			target.position = caster.position + heading * distance
			if move_id == CREST:
				sim.barrels.append({"id": "demo_cover", "position": caster.position + heading * 72.0,
					"hp": 30, "max_hp": 30, "state": "landed", "time_left": 0.0})
				if alternate:
					target.position += heading.orthogonal() * 51.0
	caster.facing = caster.position.direction_to(target.position)
	target.facing = -caster.facing
	start = target.position
	axis = caster.facing


func tick(sim, caster, target) -> void:
	match move_id:
		STITCH:
			if alternate and not acted and sim.ultimate_effects.any(func(e: Dictionary) -> bool:
				return e.get("pattern") == Effects.TETHER and float(e["age"]) >= 0.42):
				acted = sim._unit_ai._try_break_enemy_hold(sim, target)
			_tick_attack(sim, target)
		TOSS:
			if alternate and not acted:
				var hold := Effects.toss_for_unit(sim, target.id)
				if float(hold.get("age", 0.0)) >= 0.57:
					acted = sim._unit_ai._try_break_enemy_hold(sim, helper)
			_tick_attack(sim, helper)
		SAND:
			if not sim.field_zones.is_empty():
				wind_elapsed += sim.tick_delta
				var advance: float = 85.0 * smoothstep(0.0, 0.55, wind_elapsed)
				target.position = Vector2(sim.field_zones[0]["center"]) + caster.facing * advance
				var projectile := "hoenn_wake_front" if alternate else "hoenn_blue_tracer"
				var due := (wind_shots == 0 and wind_elapsed >= 0.65) or (wind_shots == 1 and wind_elapsed >= 4.05)
				if due and target.current_move_id.is_empty():
					if float(target.move_cooldowns.get(projectile, 0.0)) <= 0.0:
						_start_attack(sim, target, caster, projectile)
						wind_shots += 1
			if target.current_move_id.is_empty():
				sim._unit_ai._tick_move_cooldowns(target, sim.tick_delta)
			else:
				_tick_attack(sim, target)
		MAGNET:
			if not alternate and not acted and sim.elapsed >= 0.30:
				target.current_move_id = DASH
				target.target_id = caster.id
				target.state = "attacking"
				sim._unit_ai._start_dash(sim, target, sim.config.move(DASH))
				acted = true
			_tick_attack(sim, target)

		GLINT:
			if beat < 3 and sim.elapsed >= [0.16, 0.62, 1.47][beat]:
				var heavy := alternate and beat == 1
				var lateral: Vector2 = axis.orthogonal() * [-19.0, 19.0, -12.0][beat]
				_shoot(sim, target, caster, WAKE if heavy else TRACER, target.position + lateral,
					caster.position + lateral * 0.5, 337.0, 2 if heavy else 1)
				beat += 1
		CHIMES:
			if alternate and sim.elapsed >= 0.64:
				target.position = start.lerp(start + axis.orthogonal() * 59.0, smoothstep(0.64, 0.80, sim.elapsed))
			if not acted and sim.elapsed >= 0.68:
				_start_attack(sim, target, caster, CLAMP)
				acted = true
			_tick_attack(sim, target)
		RIBBON:
			if not acted and sim.elapsed >= 0.92:
				var lateral := axis.orthogonal() * 7.0
				_shoot(sim, target, caster, WAKE if alternate else TRACER, target.position + lateral,
					caster.position + lateral, 174.0, 2 if alternate else 1)
				acted = true
		PLATE:
			if beat == 0 and sim.elapsed >= 0.38:
				var from: Vector2 = caster.position - axis * 57.0 if alternate else target.position
				_shoot(sim, target, caster, WAKE, from, caster.position, 343.0, 2)
				beat = 1
			if beat == 1 and sim.elapsed >= 0.93:
				_start_attack(sim, caster, target, DASH)
				beat = 2
		SPORE:
			var pod := _effect(sim, Effects.SPORE)
			if pod.is_empty():
				return
			if beat == 0:
				start = pod["center"]
				target.position = start + axis * 79.0
				beat = 1
			var age := float(pod["age"])
			if alternate and not acted and age >= 0.62:
				_shoot(sim, target, caster, TRACER, target.position, start, 309.0)
				acted = true
			elif not alternate and not acted and age >= 0.76:
				target.position = start + axis * lerpf(79.0, 0.0, smoothstep(0.76, 1.85, age))
				if age >= 1.85:
					acted = true

		RIDGE:
			var ridge := _effect(sim, Effects.RIDGE)
			if not acted and not ridge.is_empty() and float(ridge["age"]) >= 0.25:
				target.position = Vector2(ridge["center"]) + axis * 41.0
				if alternate:
					_start_attack(sim, target, caster, "hoenn_plate_backhand")
				else:
					_shoot(sim, target, caster, TRACER, target.position, ridge["center"], 286.0)
				acted = true
			_tick_attack(sim, target)
		FOCUS:
			if not acted and sim.elapsed >= 0.93:
				var lateral := axis.orthogonal() * 48.0
				_shoot(sim, target, caster, TRACER, start + lateral + axis * 32.0, start + lateral - axis * 100.0, 128.0)
				acted = true
			if alternate and sim.elapsed >= 1.30:
				target.position = start + axis.orthogonal() * (137.0 * smoothstep(1.30, 1.72, sim.elapsed))


func _effect(sim, pattern: String) -> Dictionary:
	for effect: Dictionary in sim.ultimate_effects:
		if effect["pattern"] == pattern:
			return effect
	return {}


func _shoot(sim, actor, victim, mid: String, from: Vector2, aim: Vector2, speed: float, weight := 1) -> void:
	sim._launch_projectile(actor, aim, Vector2.ZERO, victim.id, mid, sim.config.move(mid), 0.0, 1.0,
		7.0 if weight > 1 else 4.0, "", {"speed": speed, "travel": 236.0, "weight": weight}, from)


func _start_attack(sim, actor, target, mid: String) -> void:
	actor.facing = actor.position.direction_to(target.position)
	sim._unit_ai._start_attack(sim, actor, sim._unit_ai._target_info(sim, target.id), mid)


func _tick_attack(sim, actor) -> void:
	if actor != null and not actor.current_move_id.is_empty():
		sim._unit_ai.update(sim, actor, sim.tick_delta)


func label() -> Dictionary:
	match move_id:
		STITCH:
			return {"name": "斩断影线", "english": "Cut the thread"} if alternate else {"name": "收线回拉", "english": "Thread connects"}
		TOSS:
			return {"name": "队友救援", "english": "Teammate rescue"} if alternate else {"name": "重摔完成", "english": "Throw completes"}
		SAND:
			return {"name": "重弹直穿", "english": "Heavy shot stays straight"} if alternate else {"name": "轻弹偏转", "english": "Light shot bends"}
		MAGNET:
			return {"name": "常规回拉", "english": "Normal pull"} if alternate else {"name": "扯偏突进", "english": "Bend a dash"}
		GLINT:
			return {"name": "重弹穿过", "english": "Heavy shot passes"} if alternate else {"name": "两次反弹", "english": "Two reflections"}
		CHIMES:
			return {"name": "对手正常出招", "english": "Attack releases"} if alternate else {"name": "对手蓄力被打断", "english": "Windup interrupted"}
		RIBBON:
			return {"name": "重弹直穿", "english": "Heavy shot passes"} if alternate else {"name": "回卷扫偏轻弹", "english": "Return bends light shot"}
		PLATE:
			return {"name": "背后受击", "english": "Hit from behind"} if alternate else {"name": "正面蓄力反撞", "english": "Charge and ram"}
		SPORE:
			return {"name": "轻弹击破孢团", "english": "Shoot a spore pod"} if alternate else {"name": "踩到孢团后减速", "english": "Step on a pod and slow down"}
		CREST:
			return {"name": "木桶掩护外", "english": "Outside cover"} if alternate else {"name": "木桶遮住浪头", "english": "Sheltered by barrel"}
		RIDGE:
			return {"name": "近战劈碎", "english": "Break with melee"} if alternate else {"name": "轻弹打碎", "english": "Break with a shot"}
		FOCUS:
			return {"name": "撤出压缩区域", "english": "Escape the compression"} if alternate else {"name": "弹开、拉近、压爆", "english": "Deflect, pull, detonate"}
	return {}


func observe(event: Dictionary, events: Dictionary) -> void:
	if event["type"] == "attack_pattern_resolved" and event.get("move_id") == CLAMP:
		events["demo_clamp_released"] = true
	if event["type"] == "damage" and event.get("move_id") == FOCUS:
		events["demo_focus_hits"] = int(events.get("demo_focus_hits", 0)) + 1


func validate(events: Dictionary) -> bool:
	match move_id:
		STITCH: return events.has("tether_snapped" if alternate else "tether_retracted")
		TOSS: return events.has("toss_clamped") and (events.has("toss_rescued") if alternate else events.has("ultimate_pulse"))
		SAND: return events.has("field_zone_started") and int(events.get("projectile_launched", 0)) == 2 \
			and int(events.get("projectile_wind_bent", 0)) == (0 if alternate else 2)
		MAGNET: return events.has("knockback" if alternate else "dash_bent")
		GLINT: return int(events.get("reflect_stance_hit", 0)) == (1 if alternate else 2)
		CHIMES: return events.has("demo_clamp_released") and not events.has("chime_interrupted") if alternate \
			else events.has("chime_interrupted") and not events.has("demo_clamp_released")
		RIBBON: return int(events.get("ribbon_shot_bent", 0)) == (0 if alternate else 1)
		PLATE: return events.has("knockback") and events.has("plate_charged") != alternate and events.has("plate_counter_hit") != alternate
		SPORE: return events.has("spore_planted") and events.has("spore_shot" if alternate else "spore_stepped") \
			and (alternate or events.has("status_applied"))
		CREST: return events.has("wave_split_at_barrel") and events.has("wave_cover_saved") != alternate and events.has("ultimate_pulse") == alternate
		RIDGE: return events.has("ridge_raised") and events.has("ridge_broken")
		FOCUS: return events.has("compression_shot_bent") and events.has("compression_pull") != alternate and int(events.get("demo_focus_hits", 0)) == (1 if alternate else 3)
	return false
