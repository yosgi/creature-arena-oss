extends RefCounted

# 每日挑战生成（纯逻辑，不依赖 Node；docs/egg_hatching_progression.md 第 1 节、docs/v5_contract.md 第 4 节）：
# - 剧情 daily_unlock_stage（stage_03）首通后开放；固定 UTC 00:00 换日（日期按 UTC 计算，界面另显示本地换算时间）。
# - 每天 3 个槽位（0 / 1 / 2）对应难度带 easy / normal / hard；每个槽位在"已满足前置的模板"里用
#   SHA-256("<UTC 日期>:<slot>:<content_version>") 的前 4 字节稳定地挑一个（同一天、同一进度看到相同的挑战）。
#   该难度带尚未解锁（章节未通关）时按 hard → normal → easy 回落，同一天 3 个挑战互不相同。
#   槽位 0 总是 easy 带：模板都按"初始三只能挑战"设计（内容校验测试保证）。
# - 奖励源 ID 只由日期与槽位决定（daily:<日期>:<slot>），内容更新不会改掉当天已领的 ID。

const EggRules := preload("res://scripts/progress/egg_rules.gd")

const SLOTS := 3
const BANDS: Array[String] = ["easy", "normal", "hard"]


static func seed_index(date: String, slot: int, content_version: String, count: int) -> int:
	if count <= 0:
		return -1
	var rng := EggRules.DigestRng.new("%s:%d:%s" % [date, slot, content_version])
	return rng.next_u32() % count


static func _requires_met(template: Dictionary, cleared: Dictionary) -> bool:
	var req: Variant = template.get("requires", [])
	if req is Array:
		for sid in req:
			if not cleared.has(str(sid)):
				return false
	return true


# 当天的 3 个挑战：[{id, slot, template_id, band, name_key, npc_name_key, team, power, tactics_profile, tactics_enabled, terrain}]
# cleared：已首通的剧情关卡集合（stage_id -> 任意）。未开放时返回 []。
static func challenges(idx, date: String, cleared: Dictionary) -> Array:
	var out: Array = []
	if not EggRules.is_date(date) or not cleared.has(str(idx.daily_unlock_stage)):
		return out
	var chosen := {}
	for slot in SLOTS:
		var candidates: Array = []
		for b in range(mini(slot, BANDS.size() - 1), -1, -1):
			candidates.clear()
			for t in idx.daily_templates:
				var td: Dictionary = t
				if str(td.get("band", "")) == BANDS[b] and not chosen.has(str(td.get("id", ""))) and _requires_met(td, cleared):
					candidates.append(td)
			if not candidates.is_empty():
				break
		if candidates.is_empty():
			continue
		var pick: Dictionary = candidates[seed_index(date, slot, str(idx.content_version), candidates.size())]
		chosen[str(pick.get("id", ""))] = true
		out.append(entry(pick, date, slot))
	return out


static func entry(td: Dictionary, date: String, slot: int) -> Dictionary:
	var team: Array = []
	var raw_team: Variant = td.get("team", [])
	if raw_team is Array:
		for fam in raw_team:
			team.append(str(fam))
	var te: Variant = td.get("tactics_enabled", true)
	return {
		"id": EggRules.daily_source(date, slot),
		"slot": slot,
		"date": date,
		"template_id": str(td.get("id", "")),
		"band": str(td.get("band", "")),
		"name_key": str(td.get("name_key", "")),
		"npc_name_key": str(td.get("npc_name_key", "")),
		"team": team,
		"power": int(td.get("power", 1)),
		"tactics_profile": str(td.get("tactics_profile", "default")),
		"tactics_enabled": te if te is bool else true,
		"terrain": str(td.get("terrain", "neutral")),
	}
