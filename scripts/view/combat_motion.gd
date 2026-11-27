extends RefCounted

# Small presentation-only poses. No Nodes, textures, tweens, particles, sim RNG
# or changes to the unit's world position. One reusable controller per view.
const PROFILES := {
	"light": {"lean": 3.2, "reach": 7.0, "recoil": 4.0, "recover": 0.20, "breath": 0.008, "walk_rate": 1.05},
	"heavy": {"lean": 3.0, "reach": 6.0, "recoil": 3.2, "recover": 0.30, "breath": 0.012, "walk_rate": 0.82},
	"floating": {"lean": 2.0, "reach": 5.5, "recoil": 3.5, "recover": 0.25, "breath": 0.006, "walk_rate": 0.94},
	"flying": {"lean": 2.5, "reach": 6.5, "recoil": 3.8, "recover": 0.22, "breath": 0.006, "walk_rate": 1.0},
}
const FORM_TUNING := {
	"charizard": {"walk_rate": 1.22, "walk_lean": 2.7, "lean": 2.3, "reach": 7.4, "recover": 0.17},
}
const FLOATING := ["gastly", "haunter", "gengar", "magnemite", "magneton", "koffing", "weezing", "geodude", "horsea", "seadra", "goldeen", "seaking", "magikarp", "staryu", "starmie", "mew", "mewtwo"]
const HEAVY := ["snorlax", "onix", "rhyhorn", "rhydon", "lapras", "kangaskhan", "nidoqueen", "nidoking", "machamp", "graveler", "golem", "venusaur", "blastoise", "exeggutor", "slowbro", "muk", "cloyster"]
const GROUNDED_BIRDS := ["doduo", "dodrio", "farfetchd"]

var style := "light"
var profile: Dictionary = PROFILES["light"]
var offset := Vector2.ZERO
var stretch := Vector2.ONE
var shadow_scale := 1.0
var clock := 0.0
var phase := ""
var move_id := ""
var kind := ""
var elapsed := 0.0
var windup := 0.3
var recovery := 0.0
var recovery_duration := 0.2
var direction := Vector2.UP
var _visual_scale := 1.0
var _hurt := 0.0
var _hurt_dir := Vector2.ZERO
var _graze := 0.0
var _graze_dir := Vector2.ZERO
var _pulse := 0.0
var _form := ""
var _radius := -1.0
var _type := ""
var _secondary := ""
var _last_move_id := ""

func configure(form: String, radius: float, primary: String, secondary: String) -> void:
	if form == _form and is_equal_approx(radius, _radius) and primary == _type and secondary == _secondary:
		return
	_form = form
	_radius = radius
	_type = primary
	_secondary = secondary
	style = "light"
	if FLOATING.has(form):
		style = "floating"
	elif (primary == "flying" or secondary == "flying") and not GROUNDED_BIRDS.has(form):
		style = "flying"
	elif HEAVY.has(form) or radius >= 23.0:
		style = "heavy"
	profile = PROFILES[style]
	if FORM_TUNING.has(form):
		profile = profile.merged(FORM_TUNING[form], true)
	_visual_scale = clampf(radius / 18.0, 0.75, 1.45)

func start(id: String, move_kind: String, seconds: float, facing: Vector2) -> void:
	move_id = id
	_last_move_id = id
	kind = move_kind
	windup = maxf(0.025, seconds)
	elapsed = 0.0
	recovery = 0.0
	phase = "prepare"
	direction = facing.normalized() if facing.length_squared() > 0.001 else Vector2.UP
	recovery_duration = float(profile.recover)
	_pulse = 0.0

func release(id: String = "") -> void:
	if phase == "" and id != "" and id == _last_move_id and kind == "volley":
		move_id = id
		phase = "recover"
		recovery = 0.0
		recovery_duration = 0.12
		_pulse = 0.10
		return
	if phase == "" or (id != "" and id != move_id):
		return
	if phase == "prepare" or phase == "active":
		phase = "recover"
		recovery = 0.0
	elif kind == "volley":
		# Repeated shots add a bounded recoil, never restart the whole action.
		_pulse = 0.10

func cancel() -> void:
	phase = ""
	move_id = ""
	_last_move_id = ""
	_pulse = 0.0
	_graze = 0.0
	offset = Vector2.ZERO
	stretch = Vector2.ONE

func hit(from_direction: Vector2) -> void:
	_hurt = 0.18
	_hurt_dir = from_direction.normalized() if from_direction.length_squared() > 0.001 else Vector2.RIGHT
	_graze = 0.0

func graze(from_direction: Vector2) -> void:
	if from_direction.length_squared() <= 0.001:
		return
	_graze = 0.10
	_graze_dir = from_direction.normalized()

func recovering() -> bool:
	return phase == "recover"

func progress() -> float:
	return clampf(elapsed / windup, 0.0, 1.0)

func recovery_progress() -> float:
	return clampf(recovery / maxf(0.01, recovery_duration), 0.0, 1.0)

func advance(real_delta: float, visual_delta: float, state: String, control: String, facing: Vector2) -> void:
	clock += visual_delta
	_hurt = maxf(0.0, _hurt - visual_delta)
	_graze = maxf(0.0, _graze - visual_delta)
	_pulse = maxf(0.0, _pulse - visual_delta)
	if state in ["fainted", "entering", "benched", "hidden"] or control in ["sleep", "stun", "freeze"]:
		cancel()
		_hurt = 0.0
		shadow_scale = 1.0
		return
	if phase in ["prepare", "active"]:
		if facing.length_squared() > 0.001:
			direction = facing.normalized()
		elapsed += real_delta
		if elapsed >= windup:
			phase = "active"
			if state not in ["attacking", "channeling"]:
				release()
	elif phase == "recover":
		recovery += visual_delta
		if recovery >= recovery_duration:
			phase = ""
			move_id = ""
	offset = Vector2.ZERO
	stretch = Vector2.ONE
	var airborne := style in ["floating", "flying"]
	var bob := sin(clock * (3.0 if style == "floating" else 4.0))
	if airborne:
		offset.y = -1.3 - bob * 0.8
	var walking := state in ["seeking", "approaching", "retreating"]
	if phase == "":
		if walking:
			offset += facing * float(profile.get("walk_lean", 0.0))
		else:
			stretch.y += sin(clock * 2.4) * float(profile.breath)
	if phase in ["prepare", "active"]:
		var p := progress()
		if kind in ["melee", "dash"]:
			var ready := sin(p * PI * 0.5)
			var strike := smoothstep(0.72, 1.0, p)
			offset += direction * lerpf(-float(profile.lean) * ready, float(profile.reach), strike)
			stretch += Vector2(0.015, -0.025) * ready * (1.0 - strike)
			if move_id == "canon_headbutt@kangaskhan":
				var dip := sin(p * PI) * (1.0 - strike)
				offset += direction * 10.0 * strike + Vector2(0.0, dip * 6.0)
				stretch.y -= dip * 0.13
		else:
			offset -= direction * float(profile.lean) * sin(p * PI)
			stretch += Vector2(-0.012, 0.025) * sin(p * PI * 0.5)
	elif phase == "recover":
		var p := recovery_progress()
		var falloff := (1.0 - p) * (1.0 - p)
		if kind in ["melee", "dash"]:
			offset += direction * float(profile.reach) * falloff
		else:
			offset -= direction * float(profile.recoil) * falloff
			stretch += Vector2(0.025, -0.02) * falloff
	if _pulse > 0.0:
		offset -= direction * float(profile.recoil) * (_pulse / 0.1) * 0.6
	if _hurt > 0.0:
		var k := _hurt / 0.18
		offset += _hurt_dir * (2.5 if style != "heavy" else 1.3) * k * k
		stretch += Vector2(0.025, -0.025) * k
	elif _graze > 0.0:
		var g := _graze / 0.10
		offset += _graze_dir * (1.8 if style != "heavy" else 1.1) * g * g
	offset *= _visual_scale
	offset = offset.limit_length(8.0)
	stretch = stretch.clamp(Vector2(0.94, 0.94), Vector2(1.06, 1.06))
	shadow_scale = 0.90 + bob * 0.025 if airborne else 1.0

func apply(rect: Rect2, foot: Vector2) -> Rect2:
	# Snap small translations to world pixels; keep the source textures nearest-filtered.
	return Rect2(foot + (rect.position - foot) * stretch + offset.round(), rect.size * stretch)
