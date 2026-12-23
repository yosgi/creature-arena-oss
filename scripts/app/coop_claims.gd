extends RefCounted

# Co-op rewards, used by RemoteSession and by the collection at startup.
# Turns coop_result into rewards: settle through the progress service, then acknowledge to the server.
#
# The progress service alone decides on rewards; its methods are looked up by name:
#   remember_coop_claim(record)       keeps the claim when the battle starts
#   pending_coop_claims()             [{claim_token, settled, created_at_utc}]; settled ones only lack the acknowledgement
#   settle_coop(result + claim_token) idempotent per battle; returns {ok, error, retryable, won, already, mark_gained, egg, ...}
#   ack_coop_claim(claim_token)       deletes the claim after the server has acknowledged
#
# state: "" none; "settling"; "settled" new progress was stored; "already" stored before; "retry" the write failed;
#   "lost"; "forfeit" disconnected or left; "ineligible" does not count; "aborted" by the server; "unavailable" no local progress.

const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal changed()

const STASH_METHOD := "remember_coop_claim"
const PENDING_METHOD := "pending_coop_claims"
const DROP_METHOD := "ack_coop_claim"
const SETTLE_METHOD := "settle_coop"
# Older way for callers to detect support.
const PENDING_METHODS: Array[String] = ["pending_coop_claims"]
# Reasons that mean a forfeit by this seat or its teammate. knockout and time_limit are battles fought to the end.
const FORFEIT_REASONS: Array[String] = ["forfeit", "left", "leave", "disconnected", "teammate_forfeit"]
# The server has no such claim, so delete it locally.
const DEAD_CLAIM_CODES: Array[String] = ["claim_not_found", "bad_request"]
const NO_REWARD_STATES: Array[String] = ["lost", "forfeit", "ineligible", "aborted"]
# A 404 may only mean that the battle is still running, so the claim is kept this long (seconds). That is longer than any battle,
# so afterwards the server must have lost it.
const CLAIM_GIVE_UP_SECONDS := 7200.0
const MARKS_PER_EGG := 3
const TIER_STARS := {"common": 1, "uncommon": 2, "rare": 3, "legendary": 4, "commemorative": 1}

var api = null
var progress = null
var state := ""
var rewards: Variant = null      # return value of settle_coop, for display only
var error := ""
var difficulty := ""
var settled_count := 0       # results that brought new progress
var waiting_count := 0       # claims that could not be collected yet
var _retry_result: Dictionary = {}
var _retry_token := ""
var _done: Dictionary = {}       # result key -> true once stored
var _acked: Dictionary = {}      # claim_token -> true once an ack was sent
var _inflight: Dictionary = {}   # claim_token -> true while its result is being fetched
var _created: Dictionary = {}    # claim_token -> Unix seconds when it was stored, -1 when unknown
var clock_unix: Callable         # () -> Unix seconds (UTC); system time when not set


func _init(p_api = null, p_progress = null) -> void:
	api = p_api
	progress = p_progress


# Resets the display for a new battle. Stored claims are kept.
func reset_view() -> void:
	if state == "" and rewards == null:
		return
	state = ""
	rewards = null
	error = ""
	_retry_result = {}
	_retry_token = ""
	changed.emit()


func can_retry() -> bool:
	return state == "retry" and not _retry_result.is_empty()


# result comes from the socket or from /api/coop/result; token may be empty. Losses are settled too.
# Acknowledges only after a successful write.
func handle_result(result: Dictionary, token: String) -> void:
	var key := result_key(result)
	if key != "" and _done.has(key):
		_ack(token)
		return
	difficulty = AppSettings.difficulty_of(result.get("difficulty", ""))
	var outcome := classify(result)
	if progress == null or not (progress as Object).has_method(SETTLE_METHOD):
		if outcome == "win":
			# No ack: the server keeps the result until it can be stored.
			_set_state("unavailable", null, "progress_unavailable")
			return
		# Nothing to store: explain why and acknowledge.
		if key != "":
			_done[key] = true
		_set_state(outcome, null, "")
		_ack(token)
		return
	_settle(result, token)


func retry() -> void:
	if not can_retry():
		return
	_settle(_retry_result, _retry_token)


# claims: tokens or {claim_token, settled}. Fetches and settles open ones; settled ones only need the ack.
func reclaim(claims: Array) -> void:
	for c in claims:
		var token := AppSettings.claim_token_of((c as Dictionary).get("claim_token", "") if c is Dictionary else c)
		if token == "" or _inflight.has(token):
			continue
		if c is Dictionary and AppSettings.to_bool((c as Dictionary).get("settled", false)):
			_ack(token)
			continue
		_created[token] = _parse_utc((c as Dictionary).get("created_at_utc", "")) if c is Dictionary else -1.0
		if api == null or not api.has_method("coop_result"):
			waiting_count += 1
			continue
		_inflight[token] = true
		api.coop_result(token, _on_reclaimed.bind(token))


func _on_reclaimed(res: Dictionary, token: String) -> void:
	_inflight.erase(token)
	if bool(res.get("ok", false)):
		var data: Variant = res.get("data", {})
		var d: Dictionary = data if data is Dictionary else {}
		var inner: Variant = d.get("result", null)
		handle_result(inner as Dictionary if inner is Dictionary else d, token)
		return
	var code := str(res.get("error", ""))
	if code == "bad_request" or (code == "claim_not_found" and _claim_too_old(token)):
		drop_claim(progress, token)
		return
	waiting_count += 1
	changed.emit()


# True when the age is unknown or above CLAIM_GIVE_UP_SECONDS.
func _claim_too_old(token: String) -> bool:
	var at := float(_created.get(token, -1.0))
	if at < 0.0:
		return true
	var now := float(clock_unix.call()) if clock_unix.is_valid() else AppSettings.unix_now()
	return now - at >= CLAIM_GIVE_UP_SECONDS


static func _parse_utc(v: Variant) -> float:
	var t := AppSettings.str_of(v)
	if t.length() < 19:
		return -1.0
	var unix := Time.get_unix_time_from_datetime_string(t.trim_suffix("Z"))
	return float(unix) if unix > 0 else -1.0


func _settle(result: Dictionary, token: String) -> void:
	var key := result_key(result)
	var outcome := classify(result)
	_set_state("settling", null, "")
	# The token lets the progress service mark its claim as settled. Never log it.
	var payload := result.duplicate(true)
	payload.erase("t")
	if AppSettings.claim_token_of(token) != "":
		payload["claim_token"] = token
	var raw: Variant = (progress as Object).call(SETTLE_METHOD, payload)
	var res: Dictionary = raw if raw is Dictionary else {}
	if not AppSettings.to_bool(res.get("ok", false)):
		var code := AppSettings.reason_of(res.get("error", ""))
		if outcome != "win":
			# No reward was at stake, so only show the result. Without an ack the claim is collected later.
			_set_state(outcome, null, code)
			return
		_retry_result = result.duplicate(true)
		_retry_token = token
		_set_state("retry", null, code if code != "" else "write_failed")
		return
	_retry_result = {}
	_retry_token = ""
	if key != "":
		_done[key] = true
	var why := AppSettings.reason_of(res.get("reason", ""))
	var sm := reward_summary(res)
	var already := AppSettings.to_bool(res.get("already", res.get("already_settled", false)))
	var fresh := (int(sm["marks"]) > 0 or int(sm["eggs"]) > 0) and not already
	var st := ""
	if outcome != "win":
		st = outcome
	elif fresh:
		st = "settled"
		settled_count += 1
	elif already:
		st = "already"
	else:
		st = "ineligible"
	_set_state(st, res.duplicate(true), why)
	_ack(token)


# Deletes the local claim once the server has acknowledged or no longer knows it.
func _ack(token: String) -> void:
	if token == "" or _acked.has(token):
		return
	if api == null or not api.has_method("coop_ack"):
		return
	_acked[token] = true
	api.coop_ack(token, func(res: Dictionary) -> void:
		if bool(res.get("ok", false)) or str(res.get("error", "")) in DEAD_CLAIM_CODES:
			drop_claim(progress, token)
		else:
			# Keep the claim; the next start fetches it again, and settling twice is harmless.
			_acked.erase(token))


func _set_state(s: String, got: Variant, err: String) -> void:
	state = s
	rewards = got
	error = err
	changed.emit()


# battle_id, or room, seat and end time without one.
static func result_key(result: Dictionary) -> String:
	var bid := AppSettings.str_of(result.get("battle_id", ""))
	if bid != "":
		return bid
	var parts := PackedStringArray([AppSettings.str_of(result.get("room_id", "")), AppSettings.str_of(result.get("seat", "")), AppSettings.str_of(result.get("finished_at_utc", ""))])
	return "" if (parts[0] == "" and parts[2] == "") else ":".join(parts)


# For choosing a text only. Never "win" when the server says it is not rewardable.
static func classify(result: Dictionary) -> String:
	var wt := AppSettings.str_of(result.get("winner_team", ""))
	var reason := AppSettings.reason_of(result.get("reason", ""))
	if reason == "aborted" or wt == "none":
		return "aborted"
	if reason in FORFEIT_REASONS:
		return "forfeit"
	if wt != "A":
		return "lost"
	if result.has("rewardable") and not AppSettings.to_bool(result.get("rewardable", false)):
		return "ineligible"
	return "win"


# For display: {marks, eggs, first_clear, egg_marks (-1 unknown), egg_tier, egg_duration_sec}.
# Accepts the result of settle_coop or the older rewards array.
static func reward_summary(v: Variant) -> Dictionary:
	var out := {"marks": 0, "eggs": 0, "first_clear": false, "egg_marks": -1, "egg_tier": "", "egg_duration_sec": 0}
	var items: Array = []
	if v is Dictionary:
		var d: Dictionary = v
		# Prefer mark_gained and egg over the older rewards array.
		if d.has("mark_gained"):
			if AppSettings.to_bool(d.get("mark_gained", false)):
				items = [{"mark": 1, "egg": d.get("egg", {})}]
		elif d.get("rewards", null) is Array:
			items = d["rewards"]
		var em: Variant = d.get("egg_marks", null)
		if typeof(em) == TYPE_INT or typeof(em) == TYPE_FLOAT:
			out["egg_marks"] = clampi(AppSettings.to_int(em), 0, MARKS_PER_EGG)
	elif v is Array:
		items = v
	for item in items:
		if not item is Dictionary:
			continue
		var it: Dictionary = item
		var mk: Variant = it.get("mark", 0)
		if typeof(mk) == TYPE_BOOL:
			out["marks"] = int(out["marks"]) + (1 if bool(mk) else 0)
		else:
			out["marks"] = int(out["marks"]) + maxi(0, AppSettings.to_int(mk))
		var egg: Variant = it.get("egg", null)
		if egg is Dictionary and not (egg as Dictionary).is_empty():
			out["eggs"] = int(out["eggs"]) + 1
			var tier := AppSettings.reason_of((egg as Dictionary).get("tier", ""))
			if AppSettings.to_bool((egg as Dictionary).get("commemorative", false)):
				tier = "commemorative"
			if tier != "":
				out["egg_tier"] = tier
			out["egg_duration_sec"] = maxi(0, AppSettings.to_int((egg as Dictionary).get("duration_sec", 0)))
	return out


# The egg received, or the wins still missing for the next one.
static func reward_text(v: Variant) -> String:
	var sm := reward_summary(v)
	if int(sm["eggs"]) > 0:
		var tier := str(sm["egg_tier"])
		var tier_key := "room.coop.reward.tier." + tier
		var tier_name := Loc.t(tier_key) if tier != "" and Loc.has_key(tier_key) else Loc.t("room.coop.reward.tier.unknown")
		var stars := "★".repeat(int(TIER_STARS.get(tier, 1)))
		return Loc.t("room.coop.reward.egg", {"marks": MARKS_PER_EGG, "total": MARKS_PER_EGG, "tier": tier_name, "stars": stars})
	var marks := int(sm["egg_marks"])
	if int(sm["marks"]) > 0 and marks >= 0:
		return Loc.t("room.coop.reward.progress", {"marks": marks, "total": MARKS_PER_EGG, "left": maxi(1, MARKS_PER_EGG - marks)})
	if int(sm["marks"]) > 0:
		return Loc.t("room.coop.reward.item.marks", {"count": int(sm["marks"])})
	return Loc.t("room.coop.reward.item.saved")


# One line for the current state, "" for none.
static func state_text(claims) -> String:
	if claims == null:
		return ""
	var st := str(claims.state)
	match st:
		"":
			return ""
		"settled":
			return Loc.t("room.coop.reward.settled", {"items": reward_text(claims.rewards)})
		_:
			var key := "room.coop.reward." + st
			return Loc.t(key) if Loc.has_key(key) else ""

# --- Difficulty and encounter texts ---


static func difficulty_name(d: String) -> String:
	var dd := AppSettings.difficulty_of(d)
	return Loc.t("room.coop.difficulty." + dd) if dd != "" else Loc.t("room.coop.difficulty.unknown")


# Accepts safe strings only; {} for null or malformed values.
static func sanitize_encounter(v: Variant) -> Dictionary:
	if not v is Dictionary:
		return {}
	var d: Dictionary = v
	var out := {}
	var tid := AppSettings.str_of(d.get("template_id", "")).strip_edges()
	if tid != "" and tid.length() <= 64:
		out["template_id"] = tid
	var nk := AppSettings.str_of(d.get("npc_name_key", "")).strip_edges()
	if nk != "" and nk.length() <= 96 and (nk.begins_with("progress.npc.") or nk.begins_with("pve.npc.")):
		out["npc_name_key"] = nk
	var terr := AppSettings.reason_of(d.get("terrain", ""))
	out["terrain"] = terr if terr in ["grass", "water"] else ""
	if not out.has("template_id") and not out.has("npc_name_key"):
		return {}
	return out


# "Random opponent" when the name has no text.
static func encounter_npc(enc: Dictionary) -> String:
	var nk := str(enc.get("npc_name_key", ""))
	if nk != "" and Loc.has_key(nk):
		return Loc.t(nk)
	return Loc.t("room.coop.random_opponent")


static func encounter_title(d: String, enc: Dictionary) -> String:
	var dname := difficulty_name(d)
	if enc.is_empty():
		return dname
	return Loc.t("room.coop.encounter_title", {"difficulty": dname, "npc": encounter_npc(enc)})


# "" without terrain.
static func encounter_terrain(enc: Dictionary) -> String:
	var terr := str(enc.get("terrain", ""))
	if terr == "":
		return ""
	return Loc.terrain_name(terr)

# --- Progress service adapter (methods looked up by name) ---


static func _has(p, m: String) -> bool:
	return p != null and p is Object and (p as Object).has_method(m)

# claim_token -> record for claims that could not be written because another tab holds the save. Static, so they outlive the
# session; app_main writes them once this tab becomes the writer. Memory only: never log or store them elsewhere.
static var _unsaved: Dictionary = {}


static func stash_claim(p, record: Dictionary) -> bool:
	var token := AppSettings.claim_token_of(record.get("claim_token", ""))
	if not _has(p, STASH_METHOD):
		if token != "":
			_unsaved[token] = record.duplicate(true)
		return false
	var res: Variant = (p as Object).call(STASH_METHOD, record.duplicate(true))
	# In the inbox of the writing tab is safe as well.
	var ok: bool = not (res is Dictionary) or AppSettings.to_bool((res as Dictionary).get("ok", false)) or AppSettings.to_bool((res as Dictionary).get("inboxed", false))
	if token != "":
		if ok:
			_unsaved.erase(token)
		else:
			_unsaved[token] = record.duplicate(true)
	return ok


# Returns how many are still unwritten.
static func flush_unsaved(p) -> int:
	for token in _unsaved.keys():
		stash_claim(p, (_unsaved[token] as Dictionary))
	return _unsaved.size()


static func unsaved_count() -> int:
	return _unsaved.size()


static func clear_unsaved() -> void:
	_unsaved.clear()


static func drop_claim(p, token: String) -> void:
	_unsaved.erase(token)
	if _has(p, DROP_METHOD) and token != "":
		(p as Object).call(DROP_METHOD, token)


static func supports_claims(p) -> bool:
	return _has(p, PENDING_METHOD)


# [{claim_token, settled, created_at_utc}], each token once. Records may be dictionaries or plain tokens.
static func pending_claims(p) -> Array:
	var out: Array = []
	if not _has(p, PENDING_METHOD):
		return out
	var raw: Variant = (p as Object).call(PENDING_METHOD)
	var items: Array = []
	if raw is Array:
		items = raw
	elif raw is Dictionary:
		for k in (raw as Dictionary):
			var v: Variant = (raw as Dictionary)[k]
			items.append(v if v is Dictionary else k)
	var seen := {}
	for item in items:
		var token := AppSettings.claim_token_of((item as Dictionary).get("claim_token", "") if item is Dictionary else item)
		if token == "" or seen.has(token):
			continue
		seen[token] = true
		var settled := item is Dictionary and AppSettings.to_bool((item as Dictionary).get("settled", false))
		var created := AppSettings.str_of((item as Dictionary).get("created_at_utc", "")) if item is Dictionary else ""
		out.append({"claim_token": token, "settled": settled, "created_at_utc": created})
	return out


# Online team; older progress services only have the solo team.
static func local_team(p) -> Array:
	if _has(p, "get_online_team"):
		return AppSettings.normalize_coop_team((p as Object).call("get_online_team"))
	if not _has(p, "get_team"):
		return []
	return AppSettings.normalize_coop_team((p as Object).call("get_team"))


static func family_names(p, roster: Array) -> String:
	if roster.is_empty():
		return ""
	var names := PackedStringArray()
	for fam in roster:
		var f := str(fam)
		if _has(p, "family_display_name"):
			names.append(str((p as Object).call("family_display_name", f)))
		else:
			names.append(f)
	return Loc.t("room.coop.list_sep").join(names)
