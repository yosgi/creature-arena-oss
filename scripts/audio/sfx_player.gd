extends Node

# Plays sound effects. Files, event mappings and mix settings all live in data/sfx_config.json.
#
# play_event takes settled battle events and picks a sound in this order: move_sounds (by base move id), type_sounds (by
# move type), events. play_ui is for local interface sounds.
# Sounds may be dropped but are never queued: by per-sound min_interval and max_concurrent, when all voices are busy with
# higher priorities, while muted, or before the first user gesture that browsers require.
# High-priority sounds duck low-priority ones for a moment (mix "duck").
# Event rules match with min, equals, in, nonempty and equals_viewer; own_only events play for the viewer's side only.
# Rules with sfx_from and family_from read the sound id from the event and look in data/identity/<family>.json first.
# A trait sound whose file does not exist stays silent.
# Sounds tied to view animations (ball opening, evolution) arrive as view_* events from ArenaView.sfx_cue.
# The clock advances in _process or advance(). Pitch jitter has its own generator and never touches battle randomness.

signal played(sfx_id: String, volume_db: float)

const IdentityData := preload("res://scripts/battle/identity_data.gd")

const CONFIG_PATH := "res://data/sfx_config.json"
const SILENT_DB := -80.0

var config: Dictionary = {}
var sounds: Dictionary = {}       # sfx_id -> definition
var event_map: Dictionary = {}    # event type -> sfx id or rule
var move_sounds: Dictionary = {}  # move base id -> {cast, impact, pulse}; overrides generic combat events
var signature_sounds: Dictionary = {} # move id -> cue profile for signature stages
var type_sounds: Dictionary = {}  # move type -> {cast, impact, pulse, status}; consulted after move_sounds
var ui_map: Dictionary = {}       # ui id -> sfx id
var volume := 0.7                 # linear, 0..1
var muted := false
var unlocked := true              # false on the web until the first user gesture
var history: Array = []           # recently played: [sfx_id, volume_db, time]
# Callable(family_id) -> Dictionary. IdentityData is used when it is not set.
var family_sounds_provider: Callable = Callable()
# Callable(move_id) -> type, used when an event has no move_type.
var move_type_provider: Callable = Callable()
var _family_defs: Dictionary = {}   # "identity/<family>/<sfx>" -> definition with defaults, {} when its file is missing
const HISTORY_MAX := 64

var _clock := 0.0
var _last_played: Dictionary = {}   # sfx_id -> time
var _voices: Array = []             # {sfx_id, player, end, priority, base_db}
var _duck_until := -1.0
var _streams: Dictionary = {}       # path -> AudioStream
var _rng := RandomNumberGenerator.new()
var _opponent_db := -4.0
var _max_voices := 12
var _duck_trigger := 3
var _duck_max_priority := 1
var _duck_db := -9.0
var _duck_duration := 0.6


func _init(p_config: Dictionary = {}) -> void:
	_rng.randomize()
	unlocked = not OS.has_feature("web")
	load_config(p_config if not p_config.is_empty() else read_config_file())


static func read_config_file(path: String = CONFIG_PATH) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return {}
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		push_warning("SfxPlayer: cannot parse %s" % path)
		return {}
	return json.data as Dictionary


func load_config(cfg: Dictionary) -> void:
	config = cfg
	sounds = _dict(cfg.get("sounds", {}))
	event_map = _dict(cfg.get("events", {}))
	move_sounds = _dict(cfg.get("move_sounds", {}))
	signature_sounds.clear()
	for profile: Dictionary in _dict(cfg.get("signature_sounds", {})).values():
		for move_id: String in profile["moves"]:
			signature_sounds[move_id] = profile
	type_sounds = _dict(cfg.get("type_sounds", {}))
	ui_map = _dict(cfg.get("ui", {}))
	var mix := _dict(cfg.get("mix", {}))
	_opponent_db = float(mix.get("opponent_volume_db", -4.0))
	_max_voices = maxi(1, int(mix.get("max_voices", 12)))
	var duck := _dict(mix.get("duck", {}))
	_duck_trigger = int(duck.get("trigger_priority", 3))
	_duck_max_priority = int(duck.get("max_ducked_priority", 1))
	_duck_db = float(duck.get("duck_db", -9.0))
	_duck_duration = float(duck.get("duration", 0.6))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	advance(delta)


# The first gesture unlocks audio on the web. The event is not consumed.
func _input(event: InputEvent) -> void:
	if unlocked:
		return
	if (event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey) and event.is_pressed():
		unlocked = true


func _exit_tree() -> void:
	stop_all()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			stop_all()


# Releases finished voices and updates ducking.
func advance(delta: float) -> void:
	_clock += maxf(0.0, delta)
	var keep: Array = []
	for v in _voices:
		var voice: Dictionary = v
		var p: AudioStreamPlayer = voice["player"]
		if float(voice["end"]) <= _clock or not is_instance_valid(p):
			if is_instance_valid(p):
				p.stop()
				p.queue_free()
			continue
		keep.append(voice)
	_voices = keep
	_apply_voice_volumes()


func now() -> float:
	return _clock


# --- Public API ---

func set_volume(linear: float) -> void:
	volume = clampf(linear, 0.0, 1.0)
	if volume <= 0.0:
		stop_all()
	_apply_voice_volumes()


func set_muted(on: bool) -> void:
	muted = on
	if muted:
		stop_all()


func stop_all() -> void:
	for v in _voices:
		var p: AudioStreamPlayer = (v as Dictionary)["player"]
		if is_instance_valid(p):
			p.stop()
			p.queue_free()
	_voices.clear()
	_duck_until = -1.0


func play_ui(ui_id: String) -> bool:
	var sfx_id: String = str(ui_map.get(ui_id, ""))
	if sfx_id == "":
		return false
	return play_sfx(sfx_id, 0.0)


# Returns whether a sound was played.
func play_event(ev: Dictionary, viewer_side: String) -> bool:
	var type := str(ev.get("type", ""))
	if type == "chime_interrupted":
		_stop_cast(str(ev["target_id"]), str(ev["interrupted_move_id"]))
	elif type in ["signature_cancelled", "ultimate_pattern_interrupted"]:
		_stop_cast(str(ev.get("unit_id", "")), str(ev.get("move_id", "")))
	var sfx_id := resolve_event(ev, viewer_side)
	if sfx_id == "":
		return false
	var owner := event_side(ev)
	var offset := _opponent_db if owner != "" and viewer_side != "" and owner != viewer_side else 0.0
	if type in ["attack_started", "skill_used", "signature_telegraph"]:
		return play_sfx(sfx_id, offset, str(ev.get("unit_id", "")), str(ev.get("move_id", "")))
	return play_sfx(sfx_id, offset)


func _stop_cast(unit_id: String, move_id: String) -> void:
	if unit_id.is_empty() or move_id.is_empty():
		return
	for i in range(_voices.size() - 1, -1, -1):
		var voice: Dictionary = _voices[i]
		if voice.get("cast_owner") == unit_id and voice.get("cast_move") == move_id:
			var player: AudioStreamPlayer = voice["player"]
			player.stop()
			player.queue_free()
			_voices.remove_at(i)


# Mapping only; "" when nothing should play.
func resolve_event(ev: Dictionary, viewer_side: String) -> String:
	var event_type := str(ev.get("type", ""))
	var guarded := false
	if event_type == "damage":
		guarded = bool(ev.get("shielded", false)) or bool(ev.get("protected", false))
		if int(ev.get("amount", 0)) <= 0 and not guarded:
			return ""
	if event_type == "signature_resolved" and _dict(ev.get("geometry", {})).has("clash_point"):
		return ""
	# Periodic ticks are too frequent in four-player battles; keep the sounds of the cast and of direct hits.
	if bool(ev.get("periodic", false)) and event_type in ["heal", "damage"]:
		return ""
	if bool(ev.get("refreshed", false)) and event_type == "status_applied":
		return ""
	var signature_sound: Variant = _signature_sound_for_event(ev, event_type)
	if signature_sound != null:
		return str(signature_sound)
	if event_type == "ultimate_pulse":
		match str(ev.get("move_id", "")):
			"adventure_tandem_strike":
				return "hit_light" if int(ev.get("pulse", 0)) == 0 else "hit_heavy"
			"canon_thunder@jolteon":
				return "hit_heavy" if int(ev.get("pulse", 0)) == 3 else "hit_light"
	if event_type == "damage" and not guarded and not bool(ev.get("critical", false)):
		if ev.get("followup_style", "") in ["claw", "bite"]:
			return "hit_heavy"
		if ev.get("followup_style") == "pounce":
			return "hit_light"
	if event_type == "identity_proc" and str(ev.get("rule_id", "")) == "leech_drain":
		return "move_drain"
	var move_sound: Variant = null if guarded else _move_sound_for_event(ev)
	if move_sound != null:
		return str(move_sound)
	var entry: Variant = event_map.get(event_type, null)
	if entry == null:
		return ""
	if entry is String:
		return str(entry)
	if not entry is Dictionary:
		return ""
	var rule: Dictionary = entry
	if bool(rule.get("own_only", false)) and event_side(ev) != viewer_side:
		return ""
	if str(rule.get("sfx_from", "")) != "":
		return _resolve_dynamic(rule, ev)
	var cases: Array = rule.get("cases", []) if rule.get("cases", []) is Array else []
	for c in cases:
		if c is Dictionary and _case_matches(c as Dictionary, ev, viewer_side):
			return str((c as Dictionary).get("sfx", ""))
	return str(rule.get("sfx", ""))


func _signature_sound_for_event(ev: Dictionary, event_type: String) -> Variant:
	var stage: String
	match event_type:
		"signature_telegraph": stage = "cast"
		"signature_resolved": stage = "resolve"
		"ultimate_pattern_started":
			if float(ev.get("duration", 0.0)) <= 0.0:
				return null
			stage = "start"
		"ultimate_pulse": stage = "pulse"
		_: return null
	var move_id := str(ev.get("move_id", ""))
	var form := str(ev.get("form", ""))
	var key := move_id + "@" + form
	var base := move_id.get_slice("@", 0).trim_prefix("canon_").trim_prefix("curated_")
	var profile: Dictionary = signature_sounds.get(key, signature_sounds.get(move_id, signature_sounds.get(base, {})))
	return profile.get(stage)


# null when neither table has this phase; the event rules then apply.
func _move_sound_for_event(ev: Dictionary) -> Variant:
	var kind := str(ev.get("type", ""))
	if kind == "damage" and bool(ev.get("critical", false)):
		return null
	var raw_id := str(ev.get("move_id", ""))
	if raw_id == "":
		return "" if kind == "signature_resolved" and bool(ev.get("deferred_impact", false)) else null
	var stage := ""
	match kind:
		"attack_started", "skill_used", "signature_telegraph": stage = "cast"
		"signature_resolved": stage = "resolve"
		"damage": stage = "impact"
		"ultimate_pulse": stage = "pulse"
		"status_applied": stage = "status"
	if stage == "":
		return null
	var move_id := raw_id.get_slice("@", 0).trim_prefix("canon_").trim_prefix("curated_")
	var overrides: Dictionary = _dict(move_sounds.get(move_id, {}))
	if overrides.has(stage):
		return overrides[stage]
	if stage == "resolve":
		# Only a dedicated release cue plays when damage is deferred to later pulses.
		if bool(ev.get("deferred_impact", false)):
			return ""
		if overrides.has("impact"):
			return overrides["impact"]
	# Type sounds replace ordinary hits only. Ultimates and heavy hits (same threshold as events.damage) keep the general sounds;
	# otherwise a missed ultimate would sound like a hit, and heavy hits would lose their weight.
	if type_sounds.is_empty():
		return null
	if stage == "impact":
		if int(ev.get("amount", 0)) >= 16 or float(ev.get("effectiveness", 1.0)) >= 1.5:
			return null
	var by_type: Dictionary = _dict(type_sounds.get(_move_type(ev, raw_id), {}))
	if by_type.has(stage):
		return by_type[stage]
	return null


func _move_type(ev: Dictionary, move_id: String) -> String:
	var t := str(ev.get("move_type", ""))
	if t != "":
		return t
	if move_type_provider.is_valid():
		return str(move_type_provider.call(move_id))
	return ""


# ev.side, or the side derived from the unit id in the rule's side_from field.
func event_side(ev: Dictionary) -> String:
	var s: String = str(ev.get("side", ""))
	if s != "":
		return s
	var entry: Variant = event_map.get(str(ev.get("type", "")), null)
	if entry is Dictionary:
		var field: String = str((entry as Dictionary).get("side_from", ""))
		if field != "":
			return side_of_unit(str(ev.get(field, "")))
	return ""


# Unit ids look like <side>_<slot>.
static func side_of_unit(unit_id: String) -> String:
	for side in ["player", "opponent"]:
		if unit_id.begins_with(side + "_"):
			return side
	var cut := unit_id.rfind("_")
	if cut > 0 and unit_id.substr(cut + 1).is_valid_int():
		return unit_id.substr(0, cut)
	return ""


# volume_offset_db is added to the definition's volume. Returns false when throttled, muted or locked.
func play_sfx(sfx_id: String, volume_offset_db: float = 0.0, cast_owner := "", cast_move := "") -> bool:
	if muted or volume <= 0.0 or not unlocked:
		return false
	var def: Dictionary = _sound_def(sfx_id)
	if def.is_empty():
		return false
	var priority: int = int(def.get("priority", 1))
	var last: float = float(_last_played.get(sfx_id, -1000.0))
	if _clock - last < float(def.get("min_interval", 0.0)) - 0.000001:
		return false
	if count_active(sfx_id) >= maxi(1, int(def.get("max_concurrent", 1))):
		return false
	if _voices.size() >= _max_voices and not _steal_voice(priority):
		return false
	var stream := _stream_for(str(def.get("path", "")))
	if stream == null:
		return false
	var pitch: float = float(def.get("pitch", 1.0))
	var jitter: float = float(def.get("pitch_jitter", 0.0))
	if jitter > 0.0:
		pitch *= 1.0 + _rng.randf_range(-jitter, jitter)
	pitch = maxf(0.05, pitch)
	var base_db: float = float(def.get("volume_db", 0.0)) + volume_offset_db
	var p := AudioStreamPlayer.new()
	# Frequent Web Audio sample playback can reload the page on iOS WebKit.
	# Music already uses stream playback; use it for battle SFX as well.
	if OS.has_feature("web"):
		p.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	p.stream = stream
	p.pitch_scale = pitch
	add_child(p)
	var length: float = stream.get_length()
	if length <= 0.0:
		length = 1.0
	var max_duration: float = float(def.get("max_duration", 0.0))
	if max_duration > 0.0:
		length = minf(length, max_duration * pitch)
	var voice := {"sfx_id": sfx_id, "player": p, "end": _clock + length / pitch, "priority": priority,
		"base_db": base_db, "fade_out": float(def.get("fade_out", 0.0))}
	if not cast_owner.is_empty():
		voice["cast_owner"] = cast_owner
		voice["cast_move"] = cast_move
	_voices.append(voice)
	_last_played[sfx_id] = _clock
	if priority >= _duck_trigger:
		_duck_until = _clock + _duck_duration
	p.volume_db = _voice_db(voice)
	if p.is_inside_tree():
		p.play()
	history.append([sfx_id, p.volume_db, _clock])
	if history.size() > HISTORY_MAX:
		history.pop_front()
	played.emit(sfx_id, p.volume_db)
	return true


func count_active(sfx_id: String = "") -> int:
	var n := 0
	for v in _voices:
		var voice: Dictionary = v
		if float(voice["end"]) > _clock and (sfx_id == "" or str(voice["sfx_id"]) == sfx_id):
			n += 1
	return n


func is_ducking() -> bool:
	return _clock < _duck_until


# Current volume_db including ducking, without the reduction for opponents.
func effective_db(sfx_id: String) -> float:
	var def: Dictionary = _sound_def(sfx_id)
	return _voice_db({"priority": int(def.get("priority", 1)), "base_db": float(def.get("volume_db", 0.0))})


func reset_throttle() -> void:
	_last_played.clear()


# Trait sounds are resolved again on their next use.
func clear_family_sounds() -> void:
	_family_defs.clear()


# --- Trait sounds ---

# Family sounds first, then global ones, then "" (silent).
func _resolve_dynamic(rule: Dictionary, ev: Dictionary) -> String:
	var sfx_id: String = str(ev.get(str(rule["sfx_from"]), ""))
	if sfx_id == "":
		return str(rule.get("sfx", ""))
	var family: String = str(ev.get(str(rule.get("family_from", "family")), ""))
	if family != "":
		var key := "identity/%s/%s" % [family, sfx_id]
		if not _family_defs.has(key):
			_family_defs[key] = _family_def(family, sfx_id, _dict(rule.get("defaults", {})))
		if not (_family_defs[key] as Dictionary).is_empty():
			return key
	if sounds.has(sfx_id):
		return sfx_id
	return str(rule.get("sfx", ""))


func _family_def(family: String, sfx_id: String, defaults: Dictionary) -> Dictionary:
	var table: Dictionary = {}
	if family_sounds_provider.is_valid():
		table = _dict(family_sounds_provider.call(family))
	else:
		table = _dict(IdentityData.family(family).get("sfx_sounds", {}))
	var raw: Dictionary = _dict(table.get(sfx_id, {}))
	var path: String = str(raw.get("path", ""))
	# Silent when the file is missing, without the warning from _stream_for.
	if path == "" or not ResourceLoader.exists(path):
		return {}
	var def: Dictionary = defaults.duplicate()
	def.merge(raw, true)
	return def


func _sound_def(sfx_id: String) -> Dictionary:
	var v: Variant = sounds.get(sfx_id, null)
	if v is Dictionary:
		return v
	return _dict(_family_defs.get(sfx_id, {}))


# --- Internals ---

func _case_matches(c: Dictionary, ev: Dictionary, viewer_side: String) -> bool:
	var mins: Dictionary = _dict(c.get("min", {}))
	for k in mins:
		if not ev.has(k) or float(ev[k]) < float(mins[k]):
			return false
	var eqs: Dictionary = _dict(c.get("equals", {}))
	for k in eqs:
		if str(ev.get(k, "")) != str(eqs[k]):
			return false
	var ins: Dictionary = _dict(c.get("in", {}))
	for k in ins:
		var allowed: Variant = ins[k]
		if not (allowed is Array) or not (allowed as Array).has(str(ev.get(k, ""))):
			return false
	var nonempty: String = str(c.get("nonempty", ""))
	if nonempty != "":
		var v: Variant = ev.get(nonempty, null)
		if v == null or ((v is Array) and (v as Array).is_empty()) or str(v) == "":
			return false
	var eq_viewer: String = str(c.get("equals_viewer", ""))
	if eq_viewer != "" and str(ev.get(eq_viewer, "")) != viewer_side:
		return false
	return true


func _voice_db(voice: Dictionary) -> float:
	if muted or volume <= 0.0:
		return SILENT_DB
	var db: float = float(voice["base_db"]) + linear_to_db(volume)
	if is_ducking() and int(voice["priority"]) <= _duck_max_priority:
		db += _duck_db
	var fade: float = float(voice.get("fade_out", 0.0))
	if fade > 0.0:
		db += linear_to_db(clampf((float(voice["end"]) - _clock) / fade, 0.01, 1.0))
	return maxf(SILENT_DB, db)


func _apply_voice_volumes() -> void:
	for v in _voices:
		var voice: Dictionary = v
		var p: AudioStreamPlayer = voice["player"]
		if is_instance_valid(p):
			p.volume_db = _voice_db(voice)


# Drops the oldest voice whose priority is not above the new sound.
func _steal_voice(priority: int) -> bool:
	for i in _voices.size():
		var voice: Dictionary = _voices[i]
		if int(voice["priority"]) <= priority:
			var p: AudioStreamPlayer = voice["player"]
			if is_instance_valid(p):
				p.stop()
				p.queue_free()
			_voices.remove_at(i)
			return true
	return false


func _stream_for(path: String) -> AudioStream:
	if path == "":
		return null
	if _streams.has(path):
		return _streams[path] as AudioStream
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path) as AudioStream
	if s == null:
		push_warning("SfxPlayer: missing sound %s" % path)
	_streams[path] = s
	return s


static func _dict(v: Variant) -> Dictionary:
	return v as Dictionary if v is Dictionary else {}
