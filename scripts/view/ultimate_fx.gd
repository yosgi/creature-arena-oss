extends RefCounted

# Building blocks of ultimate effects: which family and scene a move uses, layered sprite recipes, shake, flash and hit-stop.
# Knows nothing about events; ultimate_events.gd decides when to use them.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")

# Ultimate pattern -> effect family. Patterns not listed here use "blast".
const ULT_FAMILY := {
	"slam": "slam", "quake": "slam", "spikes": "slam",
	"laser": "beam", "channel": "beam",
	"storm": "storm", "aura": "storm",
	"healing": "heal", "counter": "guard",
}
const ULT_SHAKE_REST := 0.12        # quiet time after a shake ends, so pulses do not blur together
const ULT_FLASH_REST := 0.3         # same rule for white flashes
const ULT_HIT_STOP := 0.07          # still subject to the per-hit and per-chain limits in UnitView

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


func signature_scene(move_id: String, caster, form: String = "") -> String:
	match move_id:
		"hoenn_prism_bloom": return "prism_pulse"
		"hoenn_eclipse_edge": return "moon_edge"
		"hoenn_crescent_dive": return "crescent_dive"
	var pulse_fx := str(_stage._move(move_id).get("pulse_fx", ""))
	if pulse_fx in ArenaStage.CURATED_SIGNATURE_SCENES or pulse_fx in ["sky_bolt", "electric_cannon", "surround", "venom_splash", "roar", "eruption_columns", "flare_charge", "flare_burst",
			"sludge_crest", "heat_front", "stone_teeth", "earth_heave", "sacred_feather", "voice_pressure", "psychic_lift", "sunlight",
			"needle_charge", "steel_dive", "rage_rebound", "prism_crush", "hammer_fist", "icicle_fall", "tandem_fists",
			"boxing_line", "seismic_line", "storm_line", "water_whirlpool", "fire_line", "shadow_implode"]:
		return pulse_fx
	if _stage._move(move_id).has("beam_style"):
		return "sweep_beam"
	match VfxLibrary.base_move_id(move_id, _stage._move(move_id)):
		"blast_burn":
			return "fire"
		"hydro_cannon", "canon_hydro_cannon":
			return "water"
		"frenzy_plant":
			return "vines"
		"johto_scizor_x_scissor":
			return "cross_cut"
		"adventure_seismic_toss":
			return "seismic_toss"
		"canon_future_sight":
			if form.is_empty() and caster != null:
				var unit = _stage._unit(str(caster.unit_id))
				form = str(ArenaStage._ug(unit, "form_id", "")) if unit != null else ""
			if form in ["mew", "mewtwo"]:
				return form
	return ""


func ult_family(pattern: String) -> String:
	return str(ULT_FAMILY.get(pattern, "blast"))


func ult_flash_color(family: String, col: Color) -> Color:
	match family:
		"heal":
			return ArenaStage.ULT_HEAL_FLASH
		"guard":
			return ArenaStage.ULT_GUARD_FLASH
	return ArenaStage.ULT_WHITE_FLASH.lerp(col, 0.18)


# Art list per family and type, most important first: [id, mode, size factor, tint, anchor?].
# Mode: floor = flattened under the feet on the ground layer, stand = grows up from the feet, body = body centre.
# The anchor defaults to the landing point; "self" is the caster's feet.
# Coloured atlases are tinted white. White hit art takes the type colour and covers types without a matching atlas.
func ult_recipe(family: String, type: String, col: Color) -> Array:
	var tone: String = AssetVfx.PALETTE.get(type, "")
	var earthy := type in ["ground", "rock"]
	var w := Color.WHITE
	var out: Array = []
	match family:
		"slam":
			out.append(["hit_heavy", "floor", 1.35, col])
			if earthy:
				out.append(["foozle_earth_spike", "stand", 0.95, w])
			elif tone != "":
				out.append(["burst_" + tone, "body", 0.8, w])
			else:
				out.append(["hit_crit", "body", 0.75, col])
			out.append(["dust_land", "floor", 1.0, col.lerp(ArenaStage.DUST_COLOR, 0.5)])
		"beam":
			if tone in ["holy", "arcane", "fire", "toxic"]:
				out.append(["pillar_" + tone, "stand", 1.05, w])
			elif tone != "":
				out.append(["burst_" + tone, "body", 0.9, w])
			else:
				out.append(["hit_crit", "body", 0.85, col])
			out.append(["hit_heavy", "floor", 1.1, col])
		"storm":
			if tone in ["ice", "fire", "arcane", "dark"]:
				out.append(["vortex_" + tone, "floor", 1.45, w])
			elif type == "flying":
				out.append(["foozle_tornado", "stand", 1.1, w])
			else:
				out.append(["tornado_wind", "stand", 0.95, col.lightened(0.25)])
			if tone != "":
				out.append(["circle_" + tone, "floor", 1.2, w])
			else:
				out.append(["dust_land", "floor", 1.1, col])
		"heal":
			out.append(["pillar_holy", "stand", 1.15, w, "self"])
			out.append(["burst_holy", "body", 0.8, w, "self"])
			out.append(["circle_holy", "floor", 1.2, w, "self"])
		"guard":
			var shield := "shield_blue"
			if tone in ["arcane", "holy", "toxic"]:
				shield = "shield_" + tone
			out.append([shield, "body", 0.85, w, "self"])
			out.append(["hit_heavy", "floor", 1.15, ArenaStage.SHIELD_COLOR])
			out.append(["circle_ice", "floor", 1.0, w, "self"])
		_:
			if tone != "":
				# Not foozle_explosion: fire blasts already play it in the profile impact, and two copies enlarge its dark opening disc.
				out.append(["burst_" + tone, "body", 1.0, w])
			elif earthy:
				out.append(["foozle_rocks", "stand", 0.9, w])
			else:
				out.append(["hit_crit", "body", 0.9, col])
			out.append(["hit_heavy", "floor", 1.2, col])
			if tone in ["ice", "arcane", "holy", "toxic"]:
				out.append(["shards_" + tone, "body", 0.75, w])
	return out


# Returns the number of sprites created. Low-effect mode creates only the first usable one.
func ult_spawn(recipe: Array, at: Vector2, self_at: Vector2, size: float, life: float) -> int:
	var n := 0
	for item in recipe:
		var piece: Array = item
		var frames: Dictionary = AssetVfx.frames(str(piece[0]))
		if frames.is_empty():
			continue
		var feet: Vector2 = self_at if piece.size() > 4 and str(piece[4]) == "self" else at
		var s: float = size * float(piece[2])
		# Limit the magnification: a 32 px sprite stretched to the full radius turns into blocks. Flattened art may go wider.
		var cell: float = (frames["regions"] as Array)[0].size.x
		s = minf(s, maxf(128.0, cell * 2.6) * (1.4 if str(piece[1]) == "floor" else 1.0))
		var tint: Color = piece[3]
		match str(piece[1]):
			"floor":
				_stage._ground_assets.spawn_asset(feet, s, frames, life + 0.15, true, tint)
			"stand":
				_stage._pfx.spawn_asset(feet - Vector2(0, s * 0.42), s, frames, life, false, tint)
			_:
				_stage._pfx.spawn_asset(feet - Vector2(0, ArenaStage.BODY_HEIGHT * 1.2), s, frames, life, false, tint)
		n += 1
		if _stage.is_low_effects():
			break
	return n


# Strip of coloured art along a beam; only fire, ice, violet and poison have one. Returns the number of sprites.
func ult_beam(line: Dictionary, type: String) -> int:
	var tone: String = AssetVfx.PALETTE.get(type, "")
	if tone == "dark":
		tone = "arcane"
	var frames: Dictionary = AssetVfx.frames("beam_" + tone) if tone != "" else {}
	if frames.is_empty():
		return 0
	_stage._pfx.spawn_asset_beam(line["from"], line["to"], clampf(float(line["width"]) * 0.9, 30.0, 64.0), frames, 0.5)
	return 1


# Charge-up for the whole windup. Low-effect mode keeps only the circle under the feet.
func ult_charge(v, move_id: String, windup: float) -> void:
	var type := _stage._move_palette(_stage._move(move_id))
	var col := _stage._move_color(move_id)
	var tone: String = AssetVfx.PALETTE.get(type, "")
	var bk := _stage._body_vfx_scale(v)
	var ring: Array = ["circle_" + (tone if tone != "" else "holy"), "floor", 1.0, Color.WHITE]
	var n := ult_spawn([ring], v.position, v.position, 104.0 * bk, maxf(0.3, windup))
	if not _stage.is_low_effects():
		var pillar: Dictionary = AssetVfx.frames("pillar_" + tone) if tone != "" else {}
		if not pillar.is_empty():
			var ps := 96.0 * bk
			_stage._pfx.spawn_asset(v.position - Vector2(0, ps * 0.42), ps, pillar, minf(maxf(0.4, windup), 0.8))
			n += 1
		else:
			_stage._fx.spawn_pillars(v.position, col, minf(maxf(0.4, windup), 0.9))
		_stage._fx.spawn_prim("converge", _stage._body(v), _stage._body(v), col.lightened(0.2), {"r": 86.0 * bk, "n": 12, "life": maxf(0.3, windup)})
	ult_note("telegraph", str(_stage._move(move_id).get("ultimate_pattern", "")), "", n)


# Pauses only the units this pulse hit and returns the time held. Low-effect mode never pauses.
func ult_hit_stop(hits: Array) -> float:
	if _stage.is_low_effects():
		return 0.0
	var held := 0.0
	for uid in hits:
		var v = _stage._views.get(str(uid))
		if v != null and v.is_drawable():
			held = maxf(held, v.hit_stop(ULT_HIT_STOP))
	return held


# Takes the larger strength instead of adding up. Pulses must wait ULT_SHAKE_REST / ULT_FLASH_REST after the last
# one ended; force skips that wait for the single resolve of each cast. Low-effect mode neither shakes nor flashes.
func ult_kick(shake_k: float, flash_k: float, flash_col: Color, force: bool) -> void:
	if _stage.is_low_effects():
		return
	if shake_k > 0.0 and (force or _stage._time >= _stage._ult_shake_until + ULT_SHAKE_REST):
		var amp := ArenaStage.SHAKE_AMP * minf(shake_k, ArenaStage.ULT_SHAKE_MAX)
		var life := ArenaStage.SHAKE_LIFE * clampf(0.4 + 0.5 * shake_k, 0.5, 1.0)
		if amp * life / ArenaStage.SHAKE_LIFE > _stage.get_shake_strength():
			_stage._shake_t = life
			_stage._shake_amp = amp
			_stage._ult_shake_until = _stage._time + life
	if flash_k > 0.0 and (force or _stage._time >= _stage._ult_flash_until + ULT_FLASH_REST):
		var ft := ArenaStage.FLASH_LIFE * clampf(flash_k, 0.0, 1.0)
		if ft > _stage._flash_t:
			_stage._flash_t = ft
			_stage._flash_color = flash_col
			_stage._ult_flash_until = _stage._time + ft


func ult_note(phase: String, pattern: String, family: String, sprites: int) -> void:
	_stage._ult_log.append({"phase": phase, "pattern": pattern, "family": family, "sprites": sprites})
	if _stage._ult_log.size() > 32:
		_stage._ult_log.pop_front()


static func quiet_signature_field(move_id: String) -> bool:
	return move_id.get_slice("@", 0) in ["blast_burn", "hydro_cannon", "canon_hydro_cannon", "frenzy_plant", "canon_future_sight"]
