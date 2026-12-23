extends RefCounted

# The single-player save document: its fields, validation, migrations, sanitizing, serializing and merging. Pure functions;
# save_store.gd reads and writes it.
#
# JSON; key names are fixed, and only whitelisted fields are ever written, so session tokens or resume tickets
# cannot end up in a save or an export:
# {format: "creature-arena-save", schema_version, player_id: 32 hex, revision: integer,
# updated_at: "YYYY-MM-DDTHH:MM:SSZ" (UTC), unlocked: [family], seen: [form], team: [3 families],
# settings: {language?, sfx_volume?, muted?},
# stage_clears, claimed_rewards, settled_battles,   (history of the removed fixed stages; no longer used for rewards)
# lineage: 32 hex, rotated by an import; saves of different lineages are never merged,
# write_id: 32 hex, new for every write; tells another writer's change at the same revision from this tab's own
# unconfirmed write,
# unannounced_rewards: [source id], saved but not shown to the player yet}
# Added by schema_version 2 (eggs):
# egg_marks: 0..2, egg_awards_count, rare_drought,
# eggs: [{egg_id, seq, source_reward_id, tier, family_id ("" if commemorative), commemorative, duration_sec,
# awarded_at_utc, started_at_utc|null, ready_at_utc|null, hatched_at_utc|null}],
# claimed_egg_sources: [source id], incubator_egg_id: egg_id|null,
# time_floor_utc: latest trusted time, protects against setting the clock back,
# time_anomalies: [{kind, at_utc, delta_sec}], recorded without any penalty,
# pending_coop_results: [{claim_token, room_id, stage_id, battle_id, seat, difficulty, created_at_utc, settled}],
# deleted once claimed,
# tips_shown: [tip id], legacy_v1: bool, upgraded from version 1.
# Added by schema_version 3 (random AI challenges):
# pending_win_quality: [0..2] with exactly egg_marks entries, pve_run_seq: last issued run,
# pve_settled_seq: highest settled run (runs up to it are never rewarded again),
# active_run: {run_id, seq, difficulty, seed (decimal string), template_id, started_at_utc} | null,
# last_template: {difficulty: template_id}, rewarded_run_ids: [latest 256 of pve:<run_id> / coop:<battle_id>],
# rewarded_difficulty: {source_id: difficulty}, used when a merge replays wins,
# pve_stats: {difficulty: {wins, losses, abandons}}, legacy_v2: bool, upgraded from version 1 or 2.
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")

const FORMAT := "creature-arena-save"
const SCHEMA_VERSION := 3
const UNKNOWN_TIME := "1970-01-01T00:00:00Z"
const MAX_SETTLED := 64
const MAX_ID_LENGTH := 64
const MAX_DOC_DEPTH := 8  # maximum nesting of a save or import; normal saves have 3 levels
const DOC_KEYS: Array[String] = ["format", "schema_version", "player_id", "lineage", "write_id", "revision", "updated_at", "unlocked", "seen", "stage_clears", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team", "settings",
	"egg_marks", "egg_awards_count", "eggs", "claimed_egg_sources", "incubator_egg_id", "rare_drought", "time_floor_utc", "time_anomalies", "pending_coop_results", "tips_shown", "legacy_v1",
	"pending_win_quality", "pending_encounter_families", "pve_run_seq", "pve_settled_seq", "active_run", "last_template", "rewarded_run_ids", "rewarded_difficulty", "rewarded_pve_results", "pve_stats", "legacy_v2"]
const EGG_KEYS: Array[String] = ["egg_id", "seq", "source_reward_id", "tier", "family_id", "commemorative", "duration_sec", "awarded_at_utc", "started_at_utc", "ready_at_utc", "hatched_at_utc"]
const COOP_KEYS: Array[String] = ["claim_token", "room_id", "stage_id", "battle_id", "seat", "difficulty", "created_at_utc", "settled"]
const ACTIVE_RUN_KEYS: Array[String] = ["run_id", "seq", "difficulty", "seed", "template_id", "started_at_utc", "encounter_json"]
const STAT_KEYS: Array[String] = ["wins", "losses", "abandons"]
const ANOMALY_KEYS: Array[String] = ["kind", "at_utc", "delta_sec"]


static func iso_utc(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix, false) + "Z"


# Strict UTC format: YYYY-MM-DDTHH:MM:SSZ.
static func is_utc_iso(text: String) -> bool:
	if text.length() != 20 or not text.ends_with("Z") or text[10] != "T":
		return false
	for i in [4, 7]:
		if text[i] != "-":
			return false
	for i in [13, 16]:
		if text[i] != ":":
			return false
	for i in 19:
		if i in [4, 7, 10, 13, 16]:
			continue
		if not "0123456789".contains(text[i]):
			return false
	# Validate the date by hand, including leap years, because the engine's conversion logs errors for invalid values.
	var y := int(text.substr(0, 4))
	var mo := int(text.substr(5, 2))
	var dd := int(text.substr(8, 2))
	var hh := int(text.substr(11, 2))
	var mi := int(text.substr(14, 2))
	var ss := int(text.substr(17, 2))
	if mo < 1 or mo > 12 or dd < 1 or hh > 23 or mi > 59 or ss > 59:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var leap := (y % 4 == 0 and y % 100 != 0) or y % 400 == 0
	var max_day: int = 29 if mo == 2 and leap else int(days[mo - 1])
	return dd <= max_day


# The earlier of two first-clear times. The 1970 placeholder means unknown and never replaces a real time.
static func earlier_time(a: String, b: String) -> String:
	if a == UNKNOWN_TIME or a == "":
		return b if b != "" else a
	if b == UNKNOWN_TIME or b == "":
		return a
	return a if a < b else b


# Whether a JSON value is nested deeper than limit. Iterative, so even hostile input cannot hit the engine's recursion limit.
static func too_deep(v: Variant, limit: int = MAX_DOC_DEPTH) -> bool:
	var stack: Array = [[v, 1]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var depth: int = item[1]
		var x: Variant = item[0]
		if x is Dictionary:
			if depth > limit:
				return true
			for k in x:
				stack.append([(x as Dictionary)[k], depth + 1])
		elif x is Array:
			if depth > limit:
				return true
			for e in x:
				stack.append([e, depth + 1])
	return false


static func sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func is_hex(text: String, length: int) -> bool:
	if text.length() != length:
		return false
	for i in text.length():
		if not "0123456789abcdef".contains(text[i]):
			return false
	return true


static func is_uint(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0
	if v is float:
		var f: float = v
		return is_finite(f) and f >= 0.0 and f == floorf(f) and f < 9.0e15
	return false


# Validates the top-level structure of a current document; returns "" or the reason it failed. Strict only about container
# types, player_id and revision. Bad elements, entries and times are dropped or replaced by sanitize, so that one bad
# element does not make the whole save count as corrupt.
static func validate(doc: Variant) -> String:
	if not doc is Dictionary:
		return "not_object"
	var d: Dictionary = doc
	if str(d.get("format", "")) != FORMAT:
		return "bad_format"
	if not is_uint(d.get("schema_version")) or int(d["schema_version"]) != SCHEMA_VERSION:
		return "bad_schema_version"
	if not (d.get("player_id") is String and is_hex(str(d["player_id"]), 32)):
		return "bad_player_id"
	if not is_uint(d.get("revision")):
		return "bad_revision"
	if not d.get("updated_at") is String:
		return "bad_updated_at"
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "team"]:
		if not d.get(key) is Array:
			return "bad_" + key
	if not d.get("stage_clears") is Dictionary:
		return "bad_stage_clears"
	if not d.get("settings") is Dictionary:
		return "bad_settings"
	for key in ["eggs", "claimed_egg_sources", "time_anomalies", "pending_coop_results", "tips_shown"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if not is_uint(d.get(key)):
			return "bad_" + key
	if not d.get("time_floor_utc") is String:
		return "bad_time_floor_utc"
	var inc: Variant = d.get("incubator_egg_id", null)
	if inc != null and not inc is String:
		return "bad_incubator_egg_id"
	# Random AI challenge fields.
	for key in ["pending_win_quality", "rewarded_run_ids"]:
		if not d.get(key) is Array:
			return "bad_" + key
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if not is_uint(d.get(key)):
			return "bad_" + key
	for key in ["last_template", "pve_stats", "rewarded_difficulty"]:
		if not d.get(key) is Dictionary:
			return "bad_" + key
	var ar: Variant = d.get("active_run", null)
	if ar != null and not ar is Dictionary:
		return "bad_active_run"
	return ""


# Migration chain; each step raises schema_version by one. Returns {ok, doc, error, from_version}.
static func migrate(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var from_version := int(doc.get("schema_version", 0)) if is_uint(doc.get("schema_version", 0)) else -1
	if from_version < 0:
		return {"ok": false, "doc": {}, "error": "bad_schema_version", "from_version": from_version}
	# Project onto the known structure first. That drops unknown fields and wrong types without calling str() or a deep copy on
	# raw values and leaves at most 3 levels; the depth check is only a safety net.
	var cur: Dictionary = project_known(doc)
	if too_deep(cur):
		return {"ok": false, "doc": {}, "error": "too_deep", "from_version": from_version}
	var ver := from_version
	var mctx: Dictionary = ctx.duplicate()
	mctx["from_version"] = from_version
	while ver < SCHEMA_VERSION:
		match ver:
			0:
				cur = _migrate_v0_to_v1(cur, mctx)
			1:
				cur = _migrate_v1_to_v2(cur, mctx)
			2:
				cur = _migrate_v2_to_v3(cur, mctx)
			_:
				return {"ok": false, "doc": {}, "error": "unsupported_version", "from_version": from_version}
		var next := int(cur.get("schema_version", ver + 1))
		if next <= ver:
			return {"ok": false, "doc": {}, "error": "migration_stalled", "from_version": from_version}
		ver = next
	return {"ok": true, "doc": cur, "error": "", "from_version": from_version}


# Projects raw JSON onto the known save structure. Scalars keep only the expected type (otherwise null, which validate then
# judges), string arrays keep strings, stage_clears keeps {first_clear_at} and settings its three known scalars.
# Never calls str() or duplicate(true) on raw values, so deeply nested unknown content is simply dropped.
static func project_known(doc: Dictionary) -> Dictionary:
	var out := {}
	for key in ["format", "player_id", "lineage", "write_id", "updated_at"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if v is String else null
	for key in ["schema_version", "revision"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles", "unannounced_rewards", "team", "online_team"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	if doc.has("stage_clears"):
		var v: Variant = doc["stage_clears"]
		if v is Dictionary:
			var clears := {}
			for k in v:
				var entry: Variant = (v as Dictionary)[k]
				if k is String and entry is Dictionary:
					var at: Variant = (entry as Dictionary).get("first_clear_at", "")
					clears[k] = {"first_clear_at": at if at is String else ""}
			out["stage_clears"] = clears
		else:
			out["stage_clears"] = null
	if doc.has("settings"):
		var v: Variant = doc["settings"]
		out["settings"] = sanitize_settings(v) if v is Dictionary else null
	# Egg fields: scalars of known keys only; a wrong type becomes null for validate to judge.
	for key in ["egg_marks", "egg_awards_count", "rare_drought"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("time_floor_utc"):
		var v: Variant = doc["time_floor_utc"]
		out["time_floor_utc"] = v if v is String else null
	if doc.has("incubator_egg_id"):
		var v: Variant = doc["incubator_egg_id"]
		out["incubator_egg_id"] = v if (v is String or v == null) else 0
	if doc.has("legacy_v1"):
		var v: Variant = doc["legacy_v1"]
		out["legacy_v1"] = v if v is bool else false
	for key in ["claimed_egg_sources", "tips_shown"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Array:
				var list: Array = []
				for x in v:
					if x is String:
						list.append(x)
				out[key] = list
			else:
				out[key] = null
	for pair in [["eggs", EGG_KEYS], ["pending_coop_results", COOP_KEYS], ["time_anomalies", ANOMALY_KEYS]]:
		var key: String = pair[0]
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = _project_records(v, pair[1]) if v is Array else null
	# Random AI challenge fields.
	for key in ["pve_run_seq", "pve_settled_seq"]:
		if doc.has(key):
			var v: Variant = doc[key]
			out[key] = v if (v is int or v is float) else null
	if doc.has("pending_win_quality"):
		var v: Variant = doc["pending_win_quality"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is int or x is float:
					list.append(x)
			out["pending_win_quality"] = list
		else:
			out["pending_win_quality"] = null
	if doc.has("rewarded_run_ids"):
		var v: Variant = doc["rewarded_run_ids"]
		if v is Array:
			var list: Array = []
			for x in v:
				if x is String:
					list.append(x)
			out["rewarded_run_ids"] = list
		else:
			out["rewarded_run_ids"] = null
	for key in ["last_template", "rewarded_difficulty"]:
		if doc.has(key):
			var v: Variant = doc[key]
			if v is Dictionary:
				var m := {}
				for k in v:
					if k is String and (v as Dictionary)[k] is String:
						m[k] = (v as Dictionary)[k]
				out[key] = m
			else:
				out[key] = null
	if doc.get("rewarded_pve_results") is Dictionary:
		out["rewarded_pve_results"] = _pve_reward_records(doc["rewarded_pve_results"])
	if doc.has("pve_stats"):
		var v: Variant = doc["pve_stats"]
		if v is Dictionary:
			var m := {}
			for k in v:
				var e: Variant = (v as Dictionary)[k]
				if k is String and e is Dictionary:
					var rec := {}
					for sk in STAT_KEYS:
						var x: Variant = (e as Dictionary).get(sk, 0)
						rec[sk] = x if (x is int or x is float) else 0
					m[k] = rec
			out["pve_stats"] = m
		else:
			out["pve_stats"] = null
	if doc.has("active_run"):
		var v: Variant = doc["active_run"]
		if v == null:
			out["active_run"] = null
		elif v is Dictionary:
			var rec := {}
			for k in ACTIVE_RUN_KEYS:
				if (v as Dictionary).has(k):
					var x: Variant = (v as Dictionary)[k]
					if x is String or x is int or x is float:
						rec[k] = x
			out["active_run"] = rec
		else:
			out["active_run"] = 0
	if doc.has("legacy_v2"):
		var v: Variant = doc["legacy_v2"]
		out["legacy_v2"] = v if v is bool else false
	return out


# Array of records: keeps only scalars (string / number / bool / null) of the known keys.
static func _project_records(list: Array, keys: Array[String]) -> Array:
	var out: Array = []
	for e in list:
		if not e is Dictionary:
			continue
		var rec := {}
		for k in keys:
			if (e as Dictionary).has(k):
				var v: Variant = (e as Dictionary)[k]
				if v == null or v is String or v is bool or v is int or v is float:
					rec[k] = v
		out.append(rec)
	return out


# 0 -> 1: the roster preview stored only a team (creature_arena.solo_team, or user://solo_team.json on desktop) and settings.
# Keeps team members that are starters and fills up with starters, because the preview allowed every line without
# unlocking it. Copies only settings that were explicitly saved. Creates a new player_id.
static func _migrate_v0_to_v1(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var idx = ctx.get("content")
	var starters: Array = []
	if idx != null:
		for fam in idx.starter_families:
			starters.append(str(fam))
	var team: Array = []
	var raw_team: Variant = doc.get("team", [])
	if raw_team is Array:
		for fam in raw_team:
			if fam is String:
				team.append(str(fam))
	var settings := {}
	var raw_settings: Variant = doc.get("settings", {})
	if raw_settings is Dictionary:
		settings = (raw_settings as Dictionary).duplicate(true)
	var pid: String = str(doc.get("player_id", ""))
	if not is_hex(pid, 32):
		pid = str(ctx.get("player_id", ""))
	return {
		"format": FORMAT,
		"schema_version": 1,
		"player_id": pid,
		"lineage": pid,
		"write_id": "",
		"revision": 0,
		"updated_at": str(ctx.get("now", "")),
		"unlocked": starters,
		"seen": [],
		"stage_clears": {},
		"claimed_rewards": [],
		"settled_battles": [],
		"unannounced_rewards": [],
		"team": team,
		"settings": settings,
	}


# 1 -> 2 (eggs): keeps every field and unlock and starts the new fields at their defaults. Earlier first clears give no
# marks. The time floor is the last save time. legacy_v1 triggers the explanation on first load. Pending first-clear
# rewards have no equivalent and are dropped.
static func _migrate_v1_to_v2(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	var updated: Variant = doc.get("updated_at", "")
	out["schema_version"] = 2
	out["egg_marks"] = 0
	out["egg_awards_count"] = 0
	out["eggs"] = []
	out["claimed_egg_sources"] = []
	out["incubator_egg_id"] = null
	out["rare_drought"] = 0
	out["time_floor_utc"] = str(updated) if updated is String and is_utc_iso(str(updated)) else UNKNOWN_TIME
	out["time_anomalies"] = []
	out["pending_coop_results"] = []
	out["tips_shown"] = []
	out["legacy_v1"] = int(ctx.get("from_version", 1)) == 1
	out["unannounced_rewards"] = []
	return out


# 2 -> 3 (random AI challenges): keeps every field; older clears and sources stay as history only and are not turned into
# wins. Existing marks get quality 0. No run is active. Pending rewards of stages and daily challenges are dropped.
# legacy_v2 triggers the explanation on first entry.
static func _migrate_v2_to_v3(doc: Dictionary, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	out["schema_version"] = 3
	var marks: Variant = doc.get("egg_marks", 0)
	var quality: Array = []
	for i in clampi(int(marks) if (marks is int or marks is float) and is_finite(float(marks)) else 0, 0, EggRules.MARKS_PER_EGG - 1):
		quality.append(0)
	out["pending_win_quality"] = quality
	out["pve_run_seq"] = 0
	out["pve_settled_seq"] = 0
	out["active_run"] = null
	out["last_template"] = {}
	out["rewarded_run_ids"] = []
	out["rewarded_difficulty"] = {}
	out["pve_stats"] = {}
	out["unannounced_rewards"] = []
	out["legacy_v2"] = int(ctx.get("from_version", 2)) in [1, 2]
	return out


# Normalizes a document that passed validate: maps renamed ids, drops unknown or wrong elements, removes duplicates in
# content order, adds starters, repairs the team, trims settled battles and fixes times. Older first clears are kept as
# history if well-formed and unlock nothing.
static func sanitize(doc: Dictionary, idx) -> Dictionary:
	var pid: String = str(doc.get("player_id", ""))
	var lineage: String = str(doc.get("lineage", "")) if doc.get("lineage", "") is String else ""
	var wid: String = str(doc.get("write_id", "")) if doc.get("write_id", "") is String else ""
	var updated: String = str(doc.get("updated_at", "")) if doc.get("updated_at", "") is String else ""
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": pid,
		"lineage": lineage if is_hex(lineage, 32) else pid,
		"write_id": wid if is_hex(wid, 32) else "",
		"revision": int(doc.get("revision", 0)) if is_uint(doc.get("revision", 0)) else 0,
		"updated_at": updated if is_utc_iso(updated) else UNKNOWN_TIME,
	}
	# Older first clears and their claimed rewards (history).
	var claimed_sorted: Array = []
	for rid in _strings(doc.get("claimed_rewards", [])):
		var sid := _reward_stage(rid)
		if EggRules.is_safe_id(sid) and not claimed_sorted.has(rid):
			claimed_sorted.append(rid)
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		var keys: Array = (raw_clears as Dictionary).keys()
		keys.sort()
		for sid_raw in keys:
			if not sid_raw is String or not EggRules.is_safe_id(str(sid_raw)):
				continue
			var sid: String = str(sid_raw)
			var entry: Variant = (raw_clears as Dictionary)[sid_raw]
			if not entry is Dictionary:
				continue
			var at_raw: Variant = (entry as Dictionary).get("first_clear_at", "")
			var at: String = str(at_raw) if at_raw is String and is_utc_iso(str(at_raw)) else UNKNOWN_TIME
			clears[sid] = {"first_clear_at": at}
	# Egg and AI challenge fields. Returns the lines that have hatched.
	var hatched_families: Array = EggRules.sanitize_into(doc, out, idx)
	# Existing saves keep their unlocks; a new save starts by choosing one starter.
	var unlocked_set := {}
	for fam in _strings(doc.get("unlocked", [])):
		var mapped: String = idx.map_family(fam)
		if idx.has_family(mapped):
			unlocked_set[mapped] = true
	for fam in hatched_families:
		unlocked_set[str(fam)] = true
	# Older onboarding saves can have too few eligible starter eggs to field
	# an Adventure party. Completed parties already get the usual Johto starters.
	if not unlocked_set.is_empty() and unlocked_set.size() < ContentIndex.TEAM_SIZE \
			and not idx.adventure_roster.is_empty() and not out["eggs"].is_empty():
		var owned := EggRules.owned_families(out)
		owned.merge(unlocked_set)
		var eligible: Array = idx.adventure_families_from(owned.keys())
		for family in idx.starter_families:
			if eligible.size() >= ContentIndex.TEAM_SIZE:
				break
			if idx.adventure_allows(family) and not eligible.has(family):
				eligible.append(family)
				unlocked_set[family] = true
	# With a full first team, unlock the starters of the newer generations.
	if unlocked_set.size() >= ContentIndex.TEAM_SIZE:
		for fam in idx.automatic_unlocks:
			unlocked_set[fam] = true
	var unlocked: Array = []
	for fam in idx.families:
		if unlocked_set.has(fam):
			unlocked.append(fam)
	out["unlocked"] = unlocked
	var seen_set := {}
	for fid in _strings(doc.get("seen", [])):
		seen_set[idx.map_form(fid)] = true
	var seen: Array = []
	for f in idx.forms:
		var fid: String = str((f as Dictionary)["id"])
		if seen_set.has(fid):
			seen.append(fid)
	out["seen"] = seen
	out["stage_clears"] = clears
	out["claimed_rewards"] = claimed_sorted
	# To announce: only sources that were rewarded, unique, in the order of the rewards.
	var wanted := {}
	for rid in _strings(doc.get("unannounced_rewards", [])):
		wanted[rid] = true
	var unannounced: Array = []
	for src in out["rewarded_run_ids"]:
		if wanted.has(str(src)):
			unannounced.append(str(src))
	out["unannounced_rewards"] = unannounced
	var settled: Array = []
	var settled_set := {}
	for bid in _strings(doc.get("settled_battles", [])):
		if bid != "" and bid.length() <= MAX_ID_LENGTH and not settled_set.has(bid):
			settled_set[bid] = true
			settled.append(bid)
	if settled.size() > MAX_SETTLED:
		settled = settled.slice(settled.size() - MAX_SETTLED)
	out["settled_battles"] = settled
	out["team"] = repair_team(_strings(doc.get("team", [])), unlocked, idx)
	out["online_team"] = repair_team(_strings(doc.get("online_team", doc.get("team", []))), unlocked, idx)
	out["settings"] = sanitize_settings(doc.get("settings", {}))
	var pending_encounters: Array = []
	if int(out.get("egg_marks", 0)) > 0:
		for fam in _strings(doc.get("pending_encounter_families", [])):
			if idx.tier_of_family(fam) != "" and not pending_encounters.has(fam):
				pending_encounters.append(fam)
	out["pending_encounter_families"] = pending_encounters.slice(0, 9)
	return out


# Repairs a team: keeps unlocked, distinct members (after id mapping) and fills up to 3 with starters, then other unlocks.
static func repair_team(team: Array, unlocked: Array, idx) -> Array:
	var open := {}
	for fam in unlocked:
		open[str(fam)] = true
	var out: Array = []
	for raw in team:
		var fam: String = idx.map_family(str(raw))
		if open.has(fam) and not out.has(fam) and out.size() < ContentIndex.TEAM_SIZE:
			out.append(fam)
	var fill: Array = []
	for fam in idx.starter_families:
		fill.append(str(fam))
	fill.append_array(unlocked)
	for fam in fill:
		if out.size() >= ContentIndex.TEAM_SIZE:
			break
		if open.has(fam) and not out.has(fam):
			out.append(fam)
	return out


# Keeps only valid settings that were explicitly saved. No defaults, so an import cannot overwrite local settings with them.
static func sanitize_settings(raw: Variant) -> Dictionary:
	var s: Dictionary = raw if raw is Dictionary else {}
	var out := {}
	var lang: Variant = s.get("language", null)
	if lang is String and str(lang) != "" and str(lang).length() <= 16:
		out["language"] = str(lang)
	var vol: Variant = s.get("sfx_volume", null)
	if (vol is float or vol is int) and is_finite(float(vol)):
		out["sfx_volume"] = clampf(float(vol), 0.0, 1.0)
	var mute: Variant = s.get("muted", null)
	if mute is bool:
		out["muted"] = bool(mute)
	return out


static func _strings(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is String:
				out.append(str(x))
	return out


static func _reward_stage(reward: String) -> String:
	if not (reward.begins_with("stage:") and reward.ends_with(":first_clear")):
		return ""
	return reward.substr(6, reward.length() - 6 - ":first_clear".length())


# Whitelist serialization: save fields only, keys sorted, integers without decimals.
static func serialize(doc: Dictionary) -> String:
	var clears := {}
	var raw_clears: Variant = doc.get("stage_clears", {})
	if raw_clears is Dictionary:
		for sid in raw_clears:
			var entry: Variant = (raw_clears as Dictionary)[sid]
			if entry is Dictionary:
				clears[str(sid)] = {"first_clear_at": str((entry as Dictionary).get("first_clear_at", ""))}
	var out := {
		"format": FORMAT,
		"schema_version": SCHEMA_VERSION,
		"player_id": str(doc.get("player_id", "")),
		"lineage": str(doc.get("lineage", "")),
		"write_id": str(doc.get("write_id", "")),
		"revision": int(doc.get("revision", 0)),
		"updated_at": str(doc.get("updated_at", "")),
		"unlocked": _strings(doc.get("unlocked", [])),
		"seen": _strings(doc.get("seen", [])),
		"stage_clears": clears,
		"claimed_rewards": _strings(doc.get("claimed_rewards", [])),
		"settled_battles": _strings(doc.get("settled_battles", [])),
		"unannounced_rewards": _strings(doc.get("unannounced_rewards", [])),
		"team": _strings(doc.get("team", [])),
		"online_team": _strings(doc.get("online_team", doc.get("team", []))),
		"settings": sanitize_settings(doc.get("settings", {})),
		"egg_marks": int(doc.get("egg_marks", 0)),
		"egg_awards_count": int(doc.get("egg_awards_count", 0)),
		"rare_drought": int(doc.get("rare_drought", 0)),
		"eggs": _records(doc.get("eggs", []), EGG_KEYS),
		"claimed_egg_sources": _strings(doc.get("claimed_egg_sources", [])),
		"incubator_egg_id": str(doc["incubator_egg_id"]) if doc.get("incubator_egg_id", null) is String else null,
		"time_floor_utc": str(doc.get("time_floor_utc", UNKNOWN_TIME)),
		"time_anomalies": _records(doc.get("time_anomalies", []), ANOMALY_KEYS),
		"pending_coop_results": _records(doc.get("pending_coop_results", []), COOP_KEYS),
		"tips_shown": _strings(doc.get("tips_shown", [])),
		"legacy_v1": bool(doc.get("legacy_v1", false)),
		"pending_win_quality": _ints(doc.get("pending_win_quality", [])),
		"pending_encounter_families": _strings(doc.get("pending_encounter_families", [])),
		"pve_run_seq": int(doc.get("pve_run_seq", 0)),
		"pve_settled_seq": int(doc.get("pve_settled_seq", 0)),
		"active_run": _active_run_out(doc.get("active_run", null)),
		"last_template": _string_map(doc.get("last_template", {})),
		"rewarded_run_ids": _strings(doc.get("rewarded_run_ids", [])),
		"rewarded_difficulty": _string_map(doc.get("rewarded_difficulty", {})),
		"rewarded_pve_results": _pve_reward_records(doc.get("rewarded_pve_results", {})),
		"pve_stats": _stats_out(doc.get("pve_stats", {})),
		"legacy_v2": bool(doc.get("legacy_v2", false)),
	}
	return JSON.stringify(out, "", true)


static func _pve_reward_records(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for source in v:
			var result: Variant = v[source]
			if source is String and result is Dictionary and result.get("won") is bool and result.get("dex_form") is String:
				out[source] = {"won": result["won"], "dex_form": result["dex_form"]}
	return out


static func _ints(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			if x is int or x is float:
				out.append(int(x))
	return out


static func _string_map(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			out[str(k)] = str((v as Dictionary)[k])
	return out


static func _stats_out(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for d in v:
			var e: Variant = (v as Dictionary)[d]
			var rec := {}
			for k in STAT_KEYS:
				rec[k] = int((e as Dictionary).get(k, 0)) if e is Dictionary else 0
			out[str(d)] = rec
	return out


static func _active_run_out(v: Variant) -> Variant:
	if not v is Dictionary:
		return null
	var rec := {}
	for k in ACTIVE_RUN_KEYS:
		var x: Variant = (v as Dictionary).get(k, null)
		if k == "encounter_json" and not x is String:
			continue
		if k == "seq":
			rec[k] = int(x) if (x is int or x is float) else 0
		else:
			rec[k] = str(x) if x is String else ""
	return rec


# Whitelisted records: only the fields in `keys`, null where missing.
static func _records(v: Variant, keys: Array[String]) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is Dictionary:
				var rec := {}
				for k in keys:
					rec[k] = (e as Dictionary).get(k, null)
				out.append(rec)
	return out


# Merges a newer save of the same lineage written by another tab (stored) with this tab's state (mine). Unlocks, seen forms,
# clears, claimed, announced and settled lists are united; team, settings, player_id, lineage, revision and write_id come
# from stored. Eggs cannot be added up or united: only wins unknown to `stored` are replayed on it
# (egg_rules.merge_into). An egg keeps the more advanced hatching state, and solo run counters never go back.
static func merge(stored: Dictionary, mine: Dictionary, idx = null) -> Dictionary:
	var out: Dictionary = stored.duplicate(true)
	for key in ["unlocked", "seen", "claimed_rewards", "settled_battles"]:
		var list: Array = _strings(out.get(key, []))
		var have := {}
		for x in list:
			have[x] = true
		for x in _strings(mine.get(key, [])):
			if not have.has(x):
				have[x] = true
				list.append(x)
		out[key] = list
	# Rewards to announce: add only wins that `stored` has not rewarded. If it has rewarded one without listing it, another tab
	# has already shown it.
	var stored_rewarded := {}
	for rid in _strings(stored.get("rewarded_run_ids", [])):
		stored_rewarded[rid] = true
	var pending: Array = _strings(stored.get("unannounced_rewards", []))
	for rid in _strings(mine.get("unannounced_rewards", [])):
		if not stored_rewarded.has(rid) and not pending.has(rid):
			pending.append(rid)
	out["unannounced_rewards"] = pending
	var clears: Dictionary = (out.get("stage_clears", {}) as Dictionary).duplicate(true)
	var mine_clears: Variant = mine.get("stage_clears", {})
	if mine_clears is Dictionary:
		for sid in mine_clears:
			var at: String = str(((mine_clears as Dictionary)[sid] as Dictionary).get("first_clear_at", ""))
			clears[sid] = {"first_clear_at": earlier_time(str((clears[sid] as Dictionary).get("first_clear_at", "")), at) if clears.has(sid) else at}
	out["stage_clears"] = clears
	EggRules.merge_into(out, mine, idx if idx != null else ContentIndex.load_default())
	if int(out.get("egg_marks", 0)) > 0:
		var candidates: Array = _strings(out.get("pending_encounter_families", []))
		for fam in _strings(mine.get("pending_encounter_families", [])):
			if not candidates.has(fam):
				candidates.append(fam)
		out["pending_encounter_families"] = candidates.slice(0, 9)
	else:
		out["pending_encounter_families"] = []
	return out
