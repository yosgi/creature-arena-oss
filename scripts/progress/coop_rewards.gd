extends RefCounted

# Co-op rewards on the client: remembering the claim of a battle, handing it from a second tab to the writing tab through the
# inbox keys, and settling the result that the server returns.
const SaveStore := preload("res://scripts/progress/save_store.gd")
const EggRules := preload("res://scripts/progress/egg_rules.gd")

# Co-op claim inbox. A read-only tab cannot write the save, so it stores claims under separate keys; the writing tab merges
# them into the save and deletes them. The keys sit in the same localStorage as the save, which already holds
# pending_coop_results, so tokens are not exposed any further. Exports leave the inbox out.
const COOP_INBOX_PREFIX := "creature_arena.coop_inbox."
const COOP_INBOX_SLOTS := 16
# Ways a seat can end that count as playing to the end.
const COOP_REWARD_REASONS: Array[String] = ["knockout", "time_limit"]


static func _coop_id(v: Variant) -> String:
	return str(v) if v is String and EggRules.is_safe_id(str(v)) else ""


static func remember_coop_claim(service, info: Dictionary) -> Dictionary:
	var token: Variant = info.get("claim_token", "")
	if not (token is String and EggRules.is_claim_token(str(token))):
		return {"ok": false, "error": service.ERR_BAD_REQUEST}
	if not service.is_writer():
		# Read-only tab: leave the claim for the writing tab, so it survives closing this page.
		var boxed := _inbox_write(service, info)
		return {"ok": false, "error": SaveStore.ERR_OTHER_TAB, "inboxed": boxed}
	for p in service.store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == str(token):
			return {"ok": true, "error": ""}
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": str(token), "room_id": _coop_id(info.get("room_id", "")), "stage_id": "", "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else "", "created_at_utc": EggRules.iso_utc(service.now_floor()), "settled": false}
	var res: Dictionary = service._commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for p in list:
			if str((p as Dictionary).get("claim_token", "")) == str(token):
				return {"skip_write": true}
		list.append(entry.duplicate())
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


static func _inbox_key(i: int) -> String:
	return "%s%d" % [COOP_INBOX_PREFIX, i]


# Writes to the inbox: the token's hash picks a slot, then linear probing. The same token already there counts as success.
static func _inbox_write(service, info: Dictionary) -> bool:
	var backend = service.store.backend
	if backend == null:
		return false
	var token := str(info.get("claim_token", ""))
	var diff: Variant = info.get("difficulty", "")
	var entry := {"claim_token": token, "room_id": _coop_id(info.get("room_id", "")), "battle_id": _coop_id(info.get("battle_id", "")),
		"seat": _coop_id(info.get("seat", "")), "difficulty": str(diff) if EggRules.is_difficulty(diff) else ""}
	var start: int = absi(token.hash()) % COOP_INBOX_SLOTS
	for k in COOP_INBOX_SLOTS:
		var key := _inbox_key((start + k) % COOP_INBOX_SLOTS)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)):
			return false
		var text: String = str(r.get("text", ""))
		if text.contains(token):
			return true
		if text == "":
			return str(backend.write(key, JSON.stringify(entry))) == ""
	return false


# Writer: merges inbox claims into the save (remember_coop_claim is idempotent), deletes their slots and returns the count.
static func drain_inbox(service) -> int:
	var backend = service.store.backend
	if backend == null or not service.is_writer() or not service.store.writable:
		return 0
	var n := 0
	for i in COOP_INBOX_SLOTS:
		var key := _inbox_key(i)
		var r: Dictionary = backend.read(key)
		if not bool(r.get("ok", false)) or str(r.get("text", "")) == "":
			continue
		var parsed: Variant = JSON.parse_string(str(r.get("text", "")))
		if not parsed is Dictionary or not EggRules.is_claim_token(str((parsed as Dictionary).get("claim_token", ""))):
			backend.remove(key)
			continue
		if bool(remember_coop_claim(service, parsed as Dictionary).get("ok", false)):
			backend.remove(key)
			n += 1
	if n > 0:
		service.coop_inbox_imported += n
	return n


# Locally saved co-op claims. At startup, settled = false ones are fetched with POST /api/coop/result and passed to
# settle_coop; settled = true ones only need POST /api/coop/ack and then ack_coop_claim. No session tokens or tickets.
static func pending_coop_claims(service) -> Array:
	var out: Array = []
	for p in service.store.data.get("pending_coop_results", []):
		out.append((p as Dictionary).duplicate())
	return out


# Deletes a claim after the server confirms it removed the result, or says the claim is invalid or expired.
static func ack_coop_claim(service, claim_token: String) -> Dictionary:
	var has := false
	for p in service.store.data.get("pending_coop_results", []):
		if str((p as Dictionary).get("claim_token", "")) == claim_token:
			has = true
	if not has:
		return {"ok": true, "error": ""}
	var res: Dictionary = service._commit(func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		for i in range(list.size() - 1, -1, -1):
			if str((list[i] as Dictionary).get("claim_token", "")) == claim_token:
				list.remove_at(i)
		return {})
	return {"ok": bool(res["ok"]), "error": str(res["error"])}


# Settles a co-op challenge. result is the server's coop_result plus this seat's claim_token:
# {room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable,
# finished_at_utc, claim_token}
# Rewards only winner_team == "A" with reason knockout or time_limit and rewardable == true; forfeited or disconnected never.
# Quality comes from result.difficulty (invalid -> no reward, reason bad_difficulty). The source is coop:<battle_id> in
# each player's own save.
# Idempotent: a claim marked settled or a rewarded source returns `already`. Results without a reward also return ok with a
# reason and mark the claim settled, after which the room client sends the ack. A failed write is retryable and keeps the
# claim.
# Returns {ok, error, retryable, won, already, already_settled, mark_gained, egg_marks, pending_quality, quality, egg,
# source_id, reason, difficulty, kind, rewards}.
static func settle_coop(service, result: Dictionary) -> Dictionary:
	var battle_id: String = _coop_id(result.get("battle_id", ""))
	var diff_raw: Variant = result.get("difficulty", "")
	var difficulty: String = str(diff_raw) if EggRules.is_difficulty(diff_raw) else ""
	var src: String = EggRules.coop_source(battle_id) if battle_id != "" else ""
	var out := {"ok": false, "error": "", "retryable": false, "won": false, "already": false, "already_settled": false, "mark_gained": false,
		"egg_marks": service.egg_marks(), "pending_quality": service.pending_win_quality(), "quality": service.quality_of(difficulty), "egg": {}, "source_id": src,
		"reason": "", "difficulty": difficulty, "kind": service.KIND_COOP, "rewards": [], "battle_id": battle_id, "first_clear": false}
	if battle_id == "" or not result.get("winner_team", "") is String:
		out["error"] = service.ERR_BAD_REQUEST
		return out
	var token: String = str(result.get("claim_token", "")) if result.get("claim_token", "") is String and EggRules.is_claim_token(str(result.get("claim_token", ""))) else ""
	var forfeited := false
	for key in ["forfeited", "disconnected", "seat_forfeited"]:
		if result.get(key, false) is bool and bool(result.get(key, false)):
			forfeited = true
	var seat_reason: Variant = result.get("reason", "")
	var rewardable: bool = result.get("rewardable", false) is bool and bool(result.get("rewardable", false))
	var won: bool = str(result["winner_team"]) == "A"
	var reason := ""
	if not won:
		reason = service.ERR_NOT_WON
	elif forfeited or not rewardable or not (seat_reason is String and COOP_REWARD_REASONS.has(str(seat_reason))):
		reason = service.ERR_NOT_REWARDABLE
	elif difficulty == "":
		reason = service.ERR_BAD_DIFFICULTY
	var finished: Variant = result.get("finished_at_utc", "")
	var finished_unix: int = EggRules.unix_of(finished)
	var at: String = str(finished) if finished_unix >= 0 and finished_unix <= service.now_floor() + 86400 else EggRules.iso_utc(service.now_floor())
	var confirmed: Dictionary = service.store.data
	var attempted: bool = service._coop_attempted.has(battle_id)
	var mutate := func(doc: Dictionary) -> Dictionary:
		var list: Array = doc["pending_coop_results"]
		var matched := false
		var was_settled := false
		var touched := false
		for p in list:
			var pd: Dictionary = p
			if (token != "" and str(pd.get("claim_token", "")) == token) or str(pd.get("battle_id", "")) == battle_id:
				matched = true
				if bool(pd.get("settled", false)):
					was_settled = true
				else:
					touched = true
				pd["settled"] = true
				if str(pd.get("battle_id", "")) == "":
					pd["battle_id"] = battle_id
				if str(pd.get("difficulty", "")) == "" and difficulty != "":
					pd["difficulty"] = difficulty
		if not matched and token != "":
			touched = true
			list.append({"claim_token": token, "room_id": _coop_id(result.get("room_id", "")), "stage_id": "", "battle_id": battle_id,
				"seat": _coop_id(result.get("seat", "")), "difficulty": difficulty, "created_at_utc": at, "settled": true})
		if EggRules.is_rewarded(doc, src):
			# Already rewarded: our unconfirmed write, reported now once, or a repeated settlement (reconnect, fetched again).
			var ours: bool = attempted and not EggRules.is_rewarded(confirmed, src)
			var dd: String = str((doc.get("rewarded_difficulty", {}) as Dictionary).get(src, difficulty))
			var r := {"won": true, "already": not ours, "mark_gained": ours, "difficulty": dd, "quality": service.quality_of(dd), "reason": "",
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": EggRules.egg_for_source(doc, src).duplicate()}
			if not ours and not touched:
				r["skip_write"] = true
			return r
		if was_settled:
			# The claim was settled long ago, without a reward or with a record that has left the recent list: do not reward again.
			var r2 := {"won": won and reason == "", "already": true, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r2["skip_write"] = true
			return r2
		if reason != "":
			var r3 := {"won": won and reason == "", "already": false, "mark_gained": false, "difficulty": difficulty, "reason": reason,
				"egg_marks": int(doc.get("egg_marks", 0)), "pending_quality": EggRules.pending_quality_of(doc).duplicate(), "egg": {}}
			if not touched:
				r3["skip_write"] = true
			return r3
		var aw: Dictionary = EggRules.award_win(doc, src, difficulty, service.content, at)
		if bool(aw["gained"]):
			var show: Array = doc["unannounced_rewards"]
			if not show.has(src):
				show.append(src)
		return {"won": true, "already": false, "mark_gained": bool(aw["gained"]), "difficulty": difficulty, "reason": "",
			"egg_marks": int(aw["egg_marks"]), "pending_quality": aw["pending_quality"], "quality": int(aw["quality"]), "egg": aw["egg"]}
	var res: Dictionary = service._commit(mutate, true, true)
	if not bool(res["ok"]):
		var code: String = str(res["error"])
		out["error"] = code
		out["retryable"] = service.is_retryable(code) or code == SaveStore.ERR_OTHER_TAB
		out["reason"] = reason
		if out["retryable"]:
			service._coop_attempted[battle_id] = true
		return out
	service._coop_attempted.erase(battle_id)
	var r4: Dictionary = res["result"]
	out["ok"] = true
	out["won"] = bool(r4.get("won", false))
	out["already"] = bool(r4.get("already", false))
	out["already_settled"] = out["already"]
	out["mark_gained"] = bool(r4.get("mark_gained", false))
	out["difficulty"] = str(r4.get("difficulty", difficulty))
	out["quality"] = service.quality_of(str(out["difficulty"]))
	out["egg_marks"] = int(r4.get("egg_marks", service.egg_marks()))
	out["pending_quality"] = (r4.get("pending_quality", service.pending_win_quality()) as Array).duplicate()
	out["egg"] = EggRules.public_egg(r4.get("egg", {}), service.now_floor())
	out["reason"] = str(r4.get("reason", reason))
	out["rewards"] = [{"source_id": src, "mark": 1, "egg": out["egg"]}] if out["mark_gained"] else []
	return out
