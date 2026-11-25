extends RefCounted

# 战斗表现层（画面 + HUD）共用的文案取值：所有玩家可见文字经 Loc.t。
# battle.* 由本层维护（data/i18n/battle.json）；宝可梦 / 招式 / 卡牌 / 职业 / 状态 / 场地 / 拒绝原因的名称是应用 agent
# 维护的 content key（pokemon.<creature_id>.stage<n>、move.<id>、card.<def_id>(.desc)、role.<role>、status.<id>、
# terrain.<id>(.desc)、reject.<reason>）。content key 尚未提供时退回配置里的英文名（不输出缺 key 告警、不显示原始 key），
# 避免并行开发期画面出现 key 文本；有中文翻译后自动生效。
# 文案里的"可翻译参数"写成 {"loc": key, "params": {...}} 或 {"content": key, "fb": 英文回退}，渲染时再解析，
# 使切换语言后仍在显示的反馈 / 飘字同步变成新语言。

const Loc := preload("res://scripts/i18n/loc.gd")


static func t(key: String, params: Dictionary = {}) -> String:
	return Loc.t(key, resolve_params(params))


# content key：缺失时用 fallback（配置英文名），不告警
static func content(key: String, fallback: String) -> String:
	if Loc.has_key(key):
		return Loc.t(key)
	return fallback


static func resolve_params(params: Dictionary) -> Dictionary:
	if params.is_empty():
		return params
	var out: Dictionary = {}
	for k in params:
		out[k] = resolve(params[k])
	return out


# 解析一个可翻译值：String / 数字原样；{"loc": key, "params"} → Loc.t；{"content": key, "fb"} → content()
static func resolve(v) -> String:
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("loc"):
			var p: Dictionary = d.get("params", {})
			return Loc.t(str(d["loc"]), resolve_params(p))
		if d.has("content"):
			return content(str(d["content"]), str(d.get("fb", "")))
		return ""
	if v is float:
		return str(snappedf(float(v), 0.1))
	return str(v)


static func loc_ref(key: String, params: Dictionary = {}) -> Dictionary:
	return {"loc": key, "params": params}


static func content_ref(key: String, fallback: String) -> Dictionary:
	return {"content": key, "fb": fallback}


static func _pretty(id: String) -> String:
	return id.replace("_", " ").capitalize()


# ---------------------------------------------------------------- content 名称（返回可翻译引用）

static func creature_ref(creature_id: String, stage: int, cfg: Dictionary) -> Dictionary:
	var cr: Dictionary = (cfg.get("creatures", {}) as Dictionary).get(creature_id, {})
	var fb: String = str(cr.get("display_name", _pretty(creature_id))).capitalize()
	var key := "pokemon.%s.stage%d" % [creature_id, maxi(1, stage)]
	# 进化阶段的 name_key（配置中给出时优先）
	var evo: Dictionary = cr.get("evolution", {})
	var stages: Array = evo.get("stages", [])
	if stage >= 1 and stage <= stages.size() and stages[stage - 1] is Dictionary:
		key = str((stages[stage - 1] as Dictionary).get("name_key", key))
	return content_ref(key, fb)


static func unit_ref(u, cfg: Dictionary) -> Dictionary:
	if u == null:
		return content_ref("", "---")
	var stage_v = u.get("evolution_stage")
	var stage: int = int(stage_v) if stage_v != null else 1
	return creature_ref(str(u.creature_id), stage, cfg)


# 单位的下一进化形态名（已满级时为当前形态）；stage_override > 0 时直接用该阶段
static func next_form_ref(u, cfg: Dictionary, stage_override: int = 0) -> Dictionary:
	if u == null:
		return content_ref("", "---")
	var stage_v = u.get("evolution_stage")
	var max_v = u.get("max_evolution_stage")
	var stage: int = int(stage_v) if stage_v != null else 1
	var mx: int = int(max_v) if max_v != null else stage
	var nxt: int = stage_override if stage_override > 0 else mini(stage + 1, maxi(stage, mx))
	return creature_ref(str(u.creature_id), nxt, cfg)


# v7 形态派生招式（<move_id>@<form_id>，配置中带 base_id）：显示名、图标、特效与音效一律按基础招式。
# 优先用配置里的 base_id，其次在 "@" 处截断；普通 id 原样返回。
static func base_move_id(move_id: String, cfg: Dictionary = {}) -> String:
	if move_id == "":
		return ""
	var moves: Variant = cfg.get("moves", {})
	if moves is Dictionary:
		var m: Variant = (moves as Dictionary).get(move_id, null)
		if m is Dictionary and str((m as Dictionary).get("base_id", "")) != "":
			return str((m as Dictionary)["base_id"])
	return Loc.base_move_id(move_id)


# 招式定义：派生 id 在配置中缺失时退回基础招式的定义
static func move_def(move_id: String, cfg: Dictionary) -> Dictionary:
	var moves: Variant = cfg.get("moves", {})
	if not moves is Dictionary:
		return {}
	var m: Variant = (moves as Dictionary).get(move_id, null)
	if m is Dictionary:
		return m
	var base := base_move_id(move_id, cfg)
	var b: Variant = (moves as Dictionary).get(base, null) if base != move_id else null
	return b if b is Dictionary else {}


static func move_ref(move_id: String, cfg: Dictionary) -> Dictionary:
	var base := base_move_id(move_id, cfg)
	var key := "move." + move_id
	if move_id != base and Loc.has_key(key):
		return content_ref(key, _pretty(move_id))
	var moves: Variant = cfg.get("moves", {})
	var m: Variant = (moves as Dictionary).get(base, {}) if moves is Dictionary else {}
	if not m is Dictionary:
		m = {}
	return content_ref("move.%s" % base, str((m as Dictionary).get("display_name", _pretty(base))).capitalize())


static func card_ref(def_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("cards", {}) as Dictionary).get(def_id, {})
	return content_ref("card.%s" % def_id, str(d.get("display_name", _pretty(def_id))).capitalize())


# 状态名：content 的 status.<id> 优先；v5 新状态在 content 尚未提供时退回本层的 battle.status.<id>，再退回可读 id
static func status_ref(status_id: String) -> Dictionary:
	var key := "status.%s" % status_id
	if not Loc.has_key(key):
		if Loc.has_key("battle.status.%s" % status_id):
			return loc_ref("battle.status.%s" % status_id)
		# 带强度后缀的 id（attack_up_1 / speed_up_2）退回基础状态名
		var cut := status_id.rfind("_")
		if cut > 0 and status_id.substr(cut + 1).is_valid_int():
			var base := status_id.substr(0, cut)
			if Loc.has_key("status.%s" % base):
				return content_ref("status.%s" % base, _pretty(base))
			if Loc.has_key("battle.status.%s" % base):
				return loc_ref("battle.status.%s" % base)
	return content_ref(key, _pretty(status_id))


static func terrain_ref(terrain_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("terrains", {}) as Dictionary).get(terrain_id, {})
	return content_ref("terrain.%s" % terrain_id, str(d.get("display_name", _pretty(terrain_id))).capitalize())


static func terrain_desc_ref(terrain_id: String, cfg: Dictionary) -> Dictionary:
	var d: Dictionary = (cfg.get("terrains", {}) as Dictionary).get(terrain_id, {})
	return content_ref("terrain.%s.desc" % terrain_id, str(d.get("description", "")))


static func role_ref(role: String) -> Dictionary:
	return content_ref("role.%s" % role, _pretty(role))


# 拒绝原因长文案：reject.<reason>；未知原因退回 reject.unknown，再退回可读的原因 id
static func reject_ref(reason: String) -> Dictionary:
	var key := "reject.%s" % reason
	if not Loc.has_key(key) and Loc.has_key("reject.unknown"):
		key = "reject.unknown"
	return content_ref(key, _pretty(reason))


# 卡面短名称（battle.card.short.<def_id>，卡面放得下的 1 个词）；没有短名时退回 card.<def_id>
static func card_short_ref(def_id: String, cfg: Dictionary) -> Dictionary:
	var key := "battle.card.short.%s" % def_id
	if Loc.has_key(key):
		return loc_ref(key)
	return card_ref(def_id, cfg)


# ---------------------------------------------------------------- "→" 字形回退
# 文案里的进化箭头"→"（U+2192）。当前字体子集缺该字形时用等宽的全角空格占位排版，再在占位处画矢量箭头，
# 宽度测量、换行、省略号都按占位字符计算；字体加入该字形后自动改用字形。

const ARROW := "→"
const ARROW_SUB := "　"


static func arrow_fallback(font: Font) -> bool:
	return font != null and not font.has_char(0x2192)


# 排版用字符串（缺字形时 → 换成占位）
static func shown(font: Font, text: String) -> String:
	if text.contains(ARROW) and arrow_fallback(font):
		return text.replace(ARROW, ARROW_SUB)
	return text


# 画 shown() 处理过的字符串；arrows = true 时在每个占位处补画箭头（只有调用方确认做过替换时才传 true）
static func draw_text(ci: CanvasItem, font: Font, pos: Vector2, text: String, px: int, color: Color, arrows: bool = false,
		outline_px: int = 0, outline_color: Color = Color(0, 0, 0, 0)) -> void:
	if outline_px > 0:
		ci.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, outline_px, outline_color)
	ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
	if not arrows:
		return
	var idx := text.find(ARROW_SUB)
	while idx >= 0:
		var x0: float = font.get_string_size(text.substr(0, idx), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var w: float = font.get_string_size(ARROW_SUB, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var c := Vector2(pos.x + x0 + w * 0.5, pos.y - float(px) * 0.33)
		if outline_px > 0:
			draw_arrow(ci, c, w * 0.78, float(px), outline_color, float(outline_px))
		draw_arrow(ci, c, w * 0.78, float(px), color, 0.0)
		idx = text.find(ARROW_SUB, idx + 1)


# 矢量右箭头：中心 c、总宽 w、按字号 px 定粗细；grow > 0 时画加粗的描边版本
static func draw_arrow(ci: CanvasItem, c: Vector2, w: float, px: float, color: Color, grow: float = 0.0) -> void:
	var t: float = maxf(1.5, px * 0.11) + grow
	var head: float = px * 0.3 + grow * 0.5
	var x0: float = c.x - w * 0.5
	var x1: float = c.x + w * 0.5
	ci.draw_line(Vector2(x0, c.y), Vector2(x1 - head * 0.6, c.y), color, t)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(x1 + grow * 0.4, c.y), Vector2(x1 - head, c.y - head * 0.8), Vector2(x1 - head, c.y + head * 0.8)]), color)
