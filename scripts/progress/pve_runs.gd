extends RefCounted

# Solo AI challenges: odds and stats, drawing the opponent from the run's seed, issuing, resuming and abandoning a run, and
# settling a finished battle exactly once.
const SaveStore := preload("res://scripts/progress/save_store.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")


static func pve_difficulties() -> Array[String]:
	return EggRules.DIFFICULTIES.duplicate()


static func quality_of(difficulty: String) -> int:
	return EggRules.quality_of(difficulty)


# Quality scores of the battles counted towards the next egg (length = egg_marks).
static func pending_win_quality(service) -> Array:
	return EggRules.pending_quality_of(service.store.data).duplicate()


# Rarity odds for a quality sum of three battles (quality_weights), without the pity or empty-pool rules.
static func egg_odds(service, quality_sum: int) -> Dictionary:
	return EggRules.odds_for(service.content, quality_sum)


# Odds if the next battle is won at this difficulty. With fewer than three battles, assumes the remaining ones are won at the
# same difficulty.
static func next_egg_odds(service, difficulty: String) -> Dictionary:
	var pending: Array = pending_win_quality(service)
	var left: int = maxi(1, EggRules.MARKS_PER_EGG - pending.size())
	return egg_odds(service, EggRules.quality_sum(pending) + quality_of(difficulty) * left)


static func pve_stats(service) -> Dictionary:
	var out := {}
	var stats: Variant = service.store.data.get("pve_stats", {})
	for d in EggRules.DIFFICULTIES:
		var e: Variant = (stats as Dictionary).get(d, {}) if stats is Dictionary else {}
		out[d] = {
			"wins": int((e as Dictionary).get("wins", 0)) if e is Dictionary else 0,
			"losses": int((e as Dictionary).get("losses", 0)) if e is Dictionary else 0,
			"abandons": int((e as Dictionary).get("abandons", 0)) if e is Dictionary else 0,
		}
	return out


static func _rules(service):
	if service.pve_rules == null and not service._pve_rules_tried:
		service._pve_rules_tried = true
		if ResourceLoader.exists(service.PVE_RULES_PATH):
			service.pve_rules = load(service.PVE_RULES_PATH)
	return service.pve_rules


static func encounters(service) -> Dictionary:
	if service.pve_data.is_empty() and not service._pve_data_tried:
		service._pve_data_tried = true
		var r = _rules(service)
		if r != null:
			var res: Variant = r.load_data()
			if res is Dictionary and bool((res as Dictionary).get("ok", false)) and (res as Dictionary).get("data") is Dictionary:
				service.pve_data = (res as Dictionary)["data"]
				if service.content.developer_mode and service.pve_data.get("procedural") is Dictionary:
					service.pve_data["procedural"]["adventure_roster"] = Array(service.content.families)
	return service.pve_data


# Run seed from PveRules.run_seed. Equals the seed text in the save without depending on JSON number precision.
static func _run_seed(service, player_id: String, seq: int) -> int:
	var r = _rules(service)
	return int(r.run_seed(player_id, seq)) if r != null else 0


# Seed text written when the run was issued. If missing or damaged, derives it again from player_id + seq.
static func _seed_of(service, run: Dictionary) -> int:
	var t: String = str(run.get("seed", ""))
	if t != "" and t.is_valid_int():
		return int(t)
	return _run_seed(service, str(service.store.data.get("player_id", "")), int(run.get("seq", 0)))


# Rebuilds the opponent of a run. PveRules.pick is deterministic, so redraws with each possible avoided template until the
# template matches the issued one. If that template no longer exists after a content update, draws without avoiding any.
static func _encounter_for(service, run: Dictionary) -> Dictionary:
	var r = _rules(service)
	var pdata := encounters(service)
	if r == null or pdata.is_empty():
		return {}
	var rid: String = str(run.get("run_id", ""))
	var want: String = str(run.get("template_id", ""))
	var key := "%s:%s" % [rid, want]
	if service._encounter_cache.has(key):
		return (service._encounter_cache[key] as Dictionary).duplicate(true)
	var packed := str(run.get("encounter_json", ""))
	if packed != "":
		var saved: Variant = JSON.parse_string(packed)
		if saved is Dictionary and str(saved.get("template_id", "")) == want \
				and str(saved.get("difficulty", "")) == str(run.get("difficulty", "")):
			var solo: Variant = saved.get("solo", {})
			if solo is Dictionary and (solo as Dictionary).get("team", null) is Array \
					and ((solo as Dictionary)["team"] as Array).size() == 3 \
					and service.content.adventure_families_from(solo["team"]).size() == 3:
				service._encounter_cache[key] = (saved as Dictionary).duplicate(true)
				return (saved as Dictionary).duplicate(true)
	var d: String = str(run.get("difficulty", ""))
	var seed_value: int = _seed_of(service, run)
	# The issued template still exists: rebuild from it directly, so changed weights or templates cannot replace the opponent.
	if want != "" and r.has_method("candidates") and r.has_method("encounter_for_template"):
		for t in r.candidates(pdata, d, "solo"):
			if t is Dictionary and str((t as Dictionary).get("id", "")) == want:
				var direct: Variant = r.encounter_for_template(pdata, t, "solo", seed_value)
				if direct is Dictionary and not (direct as Dictionary).is_empty():
					service._encounter_cache[key] = (direct as Dictionary).duplicate(true)
					return (direct as Dictionary).duplicate(true)
	var avoid_list: Array = [""]
	var templates: Variant = pdata.get("templates", [])
	if templates is Array:
		for t in templates:
			if t is Dictionary and str((t as Dictionary).get("difficulty", "")) == d:
				avoid_list.append(str((t as Dictionary).get("id", "")))
	var found: Dictionary = {}
	for avoid in avoid_list:
		var enc: Variant = r.pick(pdata, d, "solo", seed_value, str(avoid))
		if enc is Dictionary and not (enc as Dictionary).is_empty():
			if found.is_empty():
				found = enc
			if want == "" or str((enc as Dictionary).get("template_id", "")) == want:
				found = enc
				break
	service._encounter_cache[key] = found.duplicate(true)
	return found.duplicate(true)


static func _active_run_raw(service) -> Dictionary:
	var v: Variant = service.store.data.get("active_run", null)
	return v if v is Dictionary else {}


# Active solo run, which survives a reload: {} or {run_id, difficulty, template_id, started_at_utc, encounter, seq, seed}.
static func active_run(service) -> Dictionary:
	var run := _active_run_raw(service)
	if run.is_empty():
		return {}
	return {"run_id": str(run["run_id"]), "difficulty": str(run["difficulty"]), "template_id": str(run["template_id"]),
		"started_at_utc": str(run["started_at_utc"]), "encounter": _encounter_for(service, run), "seq": int(run["seq"]), "seed": _seed_of(service, run)}


static func _begin_result(service, run: Dictionary, encounter: Dictionary, resumed: bool) -> Dictionary:
	var rid: String = str(run["run_id"])
	return {"ok": true, "error": "", "run_id": rid, "battle_id": rid, "difficulty": str(run["difficulty"]), "seed": _seed_of(service, run),
		"encounter": encounter, "player_team": service.get_team(), "resumed": resumed}


# Marks a run as one this tab can settle. Resuming clears the old binding so that a new battle core can be bound.
static func _register(service, run: Dictionary) -> void:
	service._pending[str(run["run_id"])] = {"difficulty": str(run["difficulty"]), "sim": null}


# Marks the active run as abandoned on a copy of the save, without a reward.
static func _abandon_in(doc: Dictionary) -> void:
	var ar: Variant = doc.get("active_run", null)
	if not ar is Dictionary:
		return
	var run: Dictionary = ar
	doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run.get("seq", 0)))
	doc["active_run"] = null
	_bump_stat(doc, str(run.get("difficulty", "")), "abandons")


static func _bump_stat(doc: Dictionary, difficulty: String, field: String) -> void:
	if not EggRules.is_difficulty(difficulty):
		return
	if not doc.get("pve_stats") is Dictionary:
		doc["pve_stats"] = {}
	var stats: Dictionary = doc["pve_stats"]
	if not stats.get(difficulty) is Dictionary:
		stats[difficulty] = {"wins": 0, "losses": 0, "abandons": 0}
	var e: Dictionary = stats[difficulty]
	e[field] = int(e.get(field, 0)) + 1


# Starts or resumes a challenge. An active run of the same difficulty is returned as is (resumed); one of another difficulty
# is abandoned first. A new run gets seq = pve_run_seq + 1, a random run_id, seed = PveRules.run_seed(player_id, seq), avoids
# the last template of that difficulty, and is saved before returning.
static func begin_pve(service, difficulty: String) -> Dictionary:
	var fail := func(code: String) -> Dictionary:
		return {"ok": false, "error": code, "run_id": "", "battle_id": "", "difficulty": difficulty, "seed": 0, "encounter": {}, "player_team": service.get_team(), "resumed": false}
	if not service.is_writer():
		return fail.call(SaveStore.ERR_OTHER_TAB)
	if not EggRules.is_difficulty(difficulty):
		return fail.call(service.ERR_BAD_DIFFICULTY)
	var r = _rules(service)
	var pdata := encounters(service)
	if r == null or pdata.is_empty():
		return fail.call(service.ERR_NO_ENCOUNTER)
	if service.get_team().size() != ContentIndex.TEAM_SIZE:
		return fail.call("team_size")
	if not _flush_unsettled(service):
		return fail.call(service.ERR_UNSETTLED_PENDING)
	var cur := _active_run_raw(service)
	if not cur.is_empty() and str(cur["difficulty"]) == difficulty:
		var enc := _encounter_for(service, cur)
		if not enc.is_empty():
			_register(service, cur)
			return _begin_result(service, cur, enc, true)
	var new_run_id: String = service.store.new_id()
	var started: String = EggRules.iso_utc(service.now_floor())
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("difficulty", "")) == difficulty and not _encounter_for(service, ar).is_empty():
			# A run of the same difficulty was merged in, just issued by another tab: resume it.
			return {"skip_write": true, "run": (ar as Dictionary).duplicate(true), "resumed": true}
		_abandon_in(doc)
		var seq: int = int(doc.get("pve_run_seq", 0)) + 1
		var pid: String = str(doc.get("player_id", ""))
		var seed_value: int = int(r.run_seed(pid, seq))
		var last: Dictionary = doc["last_template"]
		var enc: Variant = r.pick(pdata, difficulty, "solo", seed_value, str(last.get(difficulty, "")))
		if not enc is Dictionary or (enc as Dictionary).is_empty():
			return {"abort": service.ERR_NO_ENCOUNTER}
		var tid: String = str((enc as Dictionary).get("template_id", ""))
		var run := {"run_id": new_run_id, "seq": seq, "difficulty": difficulty, "seed": str(seed_value), "template_id": tid, "started_at_utc": started}
		if pdata.has("procedural"):
			run["encounter_json"] = JSON.stringify(enc)
		doc["active_run"] = run
		doc["pve_run_seq"] = seq
		if EggRules.is_safe_id(tid):
			last[difficulty] = tid
		return {"run": run.duplicate(true), "resumed": false, "encounter": (enc as Dictionary).duplicate(true)}
	var res: Dictionary = service._commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		if code == SaveStore.ERR_OTHER_TAB or code == service.ERR_NO_ENCOUNTER:
			return fail.call(code)
		var out: Dictionary = fail.call(service.ERR_SAVE_FAILED)
		out["save_error"] = code
		out["retryable"] = service.is_retryable(code)
		return out
	var rr: Dictionary = res["result"]
	var run_out: Dictionary = rr["run"]
	var enc_out: Dictionary = rr["encounter"] if rr.has("encounter") else _encounter_for(service, run_out)
	service._encounter_cache["%s:%s" % [str(run_out["run_id"]), str(run_out["template_id"])]] = enc_out.duplicate(true)
	# Runs abandoned by switching difficulty can no longer settle.
	for rid in service._pending.keys():
		if str(rid) != str(run_out["run_id"]) and not service._unsettled.has(rid):
			service._pending.erase(rid)
	_register(service, run_out)
	return _begin_result(service, run_out, enc_out, bool(rr.get("resumed", false)))


# Abandons the active run: no reward, abandons +1.
static func abandon_pve(service) -> Dictionary:
	if not service.is_writer():
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB}
	if not _flush_unsettled(service):
		return {"ok": false, "error": service.ERR_UNSETTLED_PENDING}
	var rid: String = str(_active_run_raw(service).get("run_id", ""))
	var res: Dictionary = service._commit(func(doc: Dictionary) -> Dictionary:
		if not doc.get("active_run", null) is Dictionary:
			return {"skip_write": true}
		_abandon_in(doc)
		return {})
	if bool(res["ok"]) and rid != "":
		service._pending.erase(rid)
		service._unsettled.erase(rid)
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# Registers the local battle core of a run, once per issue or resume. settle_pve accepts only this instance's result.
static func bind_battle(service, run_id: String, sim: Object) -> bool:
	if not service._pending.has(run_id) or sim == null or not service.accepted_sim_scripts.has(sim.get_script()):
		return false
	var entry: Dictionary = service._pending[run_id]
	if entry["sim"] != null:
		return false
	entry["sim"] = weakref(sim)
	return true


# Result of the battle core. The 1v1 player seat is on team A; cores without winner_team report `winner`.
static func is_player_win(sim: Object) -> bool:
	if sim == null or not ("is_over" in sim) or not bool(sim.get("is_over")):
		return false
	if "winner_team" in sim and str(sim.get("winner_team")) != "":
		return str(sim.get("winner_team")) == "A"
	return "winner" in sim and str(sim.get("winner")) == "player"


static func _settle_result(service, run_id: String, difficulty: String) -> Dictionary:
	return {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "mark_gained": false, "egg_marks": service.egg_marks(),
		"pending_quality": pending_win_quality(service), "quality": quality_of(difficulty) if EggRules.is_difficulty(difficulty) else 0, "egg": {},
		"source_id": EggRules.pve_source(run_id) if run_id != "" else "", "kind": service.KIND_PVE, "difficulty": difficulty, "run_id": run_id, "battle_id": run_id,
		"already_settled": false, "dex_form": "", "dex_complete": false, "rewards": []}


# Settles a challenge from the core registered with bind_battle. A loss also clears active_run (losses +1). If saving fails,
# returns retryable = true and queues the result (retry_unsettled / retry_save); retries reward it only once.
static func settle_pve(service, run_id: String, sim: Object) -> Dictionary:
	var diff: String = str((service._pending.get(run_id, {}) as Dictionary).get("difficulty", "")) if service._pending.get(run_id, null) is Dictionary else ""
	var out := _settle_result(service, run_id, diff)
	if run_id == "":
		out["error"] = service.ERR_BAD_REQUEST
		return out
	if service._settled_memo.has(run_id):
		var memo: Dictionary = (service._settled_memo[run_id] as Dictionary).duplicate(true)
		memo["already"] = true
		memo["already_settled"] = true
		memo["mark_gained"] = false
		memo["dex_form"] = ""
		memo["dex_complete"] = false
		memo["rewards"] = []
		return memo
	var entry: Variant = service._pending.get(run_id, null)
	if not entry is Dictionary:
		var src := EggRules.pve_source(run_id)
		if EggRules.is_rewarded(service.store.data, src):
			# A win settled before the reload: report it, do not reward again.
			_fill_already(service, out, service.store.data, src)
			return out
		out["error"] = service.ERR_UNKNOWN_BATTLE
		return out
	var ref: Variant = (entry as Dictionary)["sim"]
	if not ref is WeakRef or (ref as WeakRef).get_ref() != sim or sim == null:
		out["error"] = service.ERR_NOT_VERIFIED
		return out
	if not ("is_over" in sim) or not bool(sim.get("is_over")):
		out["error"] = service.ERR_NOT_FINISHED
		return out
	return _settle_verified(service, run_id, is_player_win(sim), diff)


static func _fill_already(service, out: Dictionary, doc: Dictionary, src: String) -> void:
	var diffs: Variant = doc.get("rewarded_difficulty", {})
	var d: String = str((diffs as Dictionary).get(src, out.get("difficulty", ""))) if diffs is Dictionary else str(out.get("difficulty", ""))
	var reward := pve_reward_record(doc, src)
	out["ok"] = true
	out["won"] = bool(reward.get("won", true))
	out["already"] = true
	out["already_settled"] = true
	out["difficulty"] = d
	out["quality"] = quality_of(d) if out["won"] else 0
	out["egg"] = EggRules.public_egg(EggRules.egg_for_source(doc, src), service.now_floor())


static func pve_reward_record(doc: Dictionary, source: String) -> Dictionary:
	return (doc.get("rewarded_pve_results", {}) as Dictionary).get(source, {})


static func _reveal_dex_entry(service, doc: Dictionary, source: String) -> String:
	var known := {}
	for fid in doc["seen"] + service._seen_backlog:
		known[fid] = true
	for family in doc["unlocked"]:
		for fid in service.content.forms_of_family(family):
			known[fid] = true
	var missing: Array[String] = []
	for form in service.content.forms:
		var id: String = form["id"]
		if not known.has(id):
			missing.append(id)
	if missing.is_empty():
		return ""
	var rng := EggRules.DigestRng.new("%s:dex:%s" % [doc["player_id"], source])
	var revealed := missing[EggRules.pick_index(rng.next_unit(), missing.size())]
	(doc["seen"] as Array).append(revealed)
	return revealed


# Writes a verified result to the latest save. Only active_run can settle; if this tab's unconfirmed write did reach the disk,
# its result is reported now.
static func _settle_verified(service, run_id: String, won: bool, difficulty: String) -> Dictionary:
	var out := _settle_result(service, run_id, difficulty)
	out["won"] = won
	var src := EggRules.pve_source(run_id)
	var at: String = EggRules.iso_utc(service.now_floor())
	var confirmed: Dictionary = service.store.data
	# This tab tried to save this run before. A reward found in storage is then our own unconfirmed write: report it once.
	var attempted: bool = service._unsettled.has(run_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var ar: Variant = doc.get("active_run", null)
		if ar is Dictionary and str((ar as Dictionary).get("run_id", "")) == run_id:
			var run: Dictionary = ar
			var d: String = str(run["difficulty"])
			doc["active_run"] = null
			doc["pve_settled_seq"] = maxi(int(doc.get("pve_settled_seq", 0)), int(run["seq"]))
			_bump_stat(doc, d, "wins" if won else "losses")
			var encounter := _encounter_for(service, run)
			var solo: Variant = encounter.get("solo", {})
			var opponents: Array = (solo as Dictionary).get("team", []) if solo is Dictionary else []
			var aw: Dictionary = EggRules.award_win(doc, src, d, service.content, at, opponents, won)
			var dex_form := ""
			if bool(aw["gained"]):
				dex_form = _reveal_dex_entry(service, doc, src)
				(doc["rewarded_pve_results"] as Dictionary)[src] = {"won": won, "dex_form": dex_form}
				var show: Array = doc["unannounced_rewards"]
				if not show.has(src):
					show.append(src)
			return {"won": won, "difficulty": d, "mark_gained": bool(aw["gained"]), "egg_marks": int(aw["egg_marks"]),
				"dex_form": dex_form, "dex_complete": dex_form.is_empty(),
				"pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
		if EggRules.is_rewarded(doc, src):
			# Already rewarded: either our unconfirmed write, reported now once, or a repeated settlement (possibly by another tab).
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var result := pve_reward_record(doc, src)
			var recorded_win := bool(result.get("won", true))
			var dex_form := str(result.get("dex_form", ""))
			var r := {"won": recorded_win, "difficulty": dd, "already": not ours, "mark_gained": ours, "egg_marks": int(doc.get("egg_marks", 0)),
				"dex_form": dex_form if ours else "", "dex_complete": ours and not result.is_empty() and dex_form.is_empty(),
				"pending_quality": EggRules.pending_quality_of(doc).duplicate(), "quality": quality_of(dd) if recorded_win else 0, "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours:
				r["skip_write"] = true
			return r
		if not won:
			# A loss whose run is no longer active (recorded, abandoned or replaced): nothing left to record.
			return {"skip_write": true, "won": false, "difficulty": difficulty}
		return {"abort": service.ERR_RUN_CLOSED}
	var res: Dictionary = service._commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = service.is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		if out["retryable"]:
			service._unsettled[run_id] = {"won": won, "difficulty": difficulty}
		else:
			# Not retryable (run closed, save replaced or read-only because it is newer): this result is void.
			service._unsettled.erase(run_id)
			service._pending.erase(run_id)
		return out
	service._pending.erase(run_id)
	service._unsettled.erase(run_id)
	var r2: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r2.get("won", won))
	out["already"] = bool(r2.get("already", false))
	out["already_settled"] = out["already"]
	out["difficulty"] = str(r2.get("difficulty", difficulty))
	out["quality"] = int(r2.get("quality", quality_of(str(out["difficulty"]))))
	out["mark_gained"] = bool(r2.get("mark_gained", false))
	out["egg_marks"] = int(r2.get("egg_marks", service.egg_marks()))
	out["pending_quality"] = (r2.get("pending_quality", pending_win_quality(service)) as Array).duplicate()
	var egg: Dictionary = r2.get("egg", {})
	out["egg"] = EggRules.public_egg(egg, service.now_floor())
	out["dex_form"] = str(r2.get("dex_form", ""))
	out["dex_complete"] = bool(r2.get("dex_complete", false))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"], "dex_form": out["dex_form"]}] if out["mark_gained"] else []
	_remember_settled(service, run_id, out)
	return out


static func _remember_settled(service, run_id: String, out: Dictionary) -> void:
	service._settled_memo[run_id] = out.duplicate(true)
	service._settled_order.append(run_id)
	while service._settled_order.size() > service.MAX_SETTLED_MEMO:
		service._settled_memo.erase(service._settled_order.pop_front())


static func has_unsettled(service) -> bool:
	return not service._unsettled.is_empty()


# Retries verified results that are not saved yet; returns false if any remain. Until then, resuming, abandoning or
# switching difficulty would overwrite or lose a verified result.
static func _flush_unsettled(service) -> bool:
	if service._unsettled.is_empty():
		return true
	retry_unsettled(service)
	return service._unsettled.is_empty()


static func retry_unsettled(service) -> Array:
	var results: Array = []
	for rid in service._unsettled.keys():
		var u: Dictionary = service._unsettled[rid]
		results.append(_settle_verified(service, str(rid), bool(u["won"]), str(u["difficulty"])))
	return results
