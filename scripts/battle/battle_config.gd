extends RefCounted

# 战斗配置：包装 data/battle_config.json，提供便捷访问。数值全部来自配置，代码中不写死。
const DEFAULT_PATH := "res://data/battle_config.json"

var data: Dictionary = {}


# 读取默认配置文件；读取或解析失败时返回空配置并报错。
static func load_default() -> RefCounted:
	var text := FileAccess.get_file_as_string(DEFAULT_PATH)
	if text.is_empty():
		push_error("battle_config: cannot read %s" % DEFAULT_PATH)
		return from_dict({})
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("battle_config: invalid JSON in %s" % DEFAULT_PATH)
		return from_dict({})
	var roster_text := FileAccess.get_file_as_string("res://data/roster_001_100.json")
	if roster_text.is_empty():
		push_error("battle_config: cannot read roster_001_100.json")
		return from_dict(parsed as Dictionary)
	var roster_data: Variant = JSON.parse_string(roster_text)
	if not roster_data is Dictionary:
		push_error("battle_config: invalid roster_001_100.json")
		return from_dict(parsed as Dictionary)
	for section_name: String in ["creatures", "moves"]:
		var base_section: Dictionary = (parsed as Dictionary).get(section_name, {})
		var extra_section: Dictionary = (roster_data as Dictionary).get(section_name, {})
		for id: String in extra_section:
			if not base_section.has(id):
				base_section[id] = extra_section[id]
		(parsed as Dictionary)[section_name] = base_section
	return from_dict(parsed as Dictionary)


# 由字典构造（深拷贝，测试可传入修改后的字典而不影响原数据）。
static func from_dict(d: Dictionary) -> RefCounted:
	var cfg := new()
	cfg.data = d.duplicate(true)
	return cfg


func section(name: String) -> Dictionary:
	var v: Variant = data.get(name, {})
	return v as Dictionary if v is Dictionary else {}


func _entry(section_name: String, id: String) -> Dictionary:
	var s := section(section_name)
	var v: Variant = s.get(id, {})
	return v as Dictionary if v is Dictionary else {}


func creature(id: String) -> Dictionary:
	return _entry("creatures", id)


func move(id: String) -> Dictionary:
	return _entry("moves", id)


func terrain(id: String) -> Dictionary:
	return _entry("terrains", id)


# v1 遗留访问器（v2 配置已删除 commands 段，恒返回空字典）；保留以免旧调用方崩溃。
func command(id: String) -> Dictionary:
	return _entry("commands", id)


# 卡牌定义（cards 段中的一项）。
func card(id: String) -> Dictionary:
	return _entry("cards", id)


# v3：状态定义（statuses 段）与职业行为画像（roles 段）。
func status_def(id: String) -> Dictionary:
	return _entry("statuses", id)


func role(id: String) -> Dictionary:
	return _entry("roles", id)


# 卡牌种类：缺省为定义 id 本身（swap / shield / partner / evolve / signature）。
func card_kind(id: String) -> String:
	return String(card(id).get("kind", id))


# 属性相克倍率，缺省 1.0。
func type_multiplier(atk_type: String, def_type: String) -> float:
	var row := _entry("type_chart", atk_type)
	return float(row.get(def_type, 1.0))


# 地形对某招式属性的伤害倍率，缺省 1.0。
func terrain_type_multiplier(terrain_id: String, move_type: String) -> float:
	var t := terrain(terrain_id)
	var mults: Variant = t.get("type_multiplier", {})
	if mults is Dictionary:
		return float((mults as Dictionary).get(move_type, 1.0))
	return 1.0


# 便捷读取某段落中的数值。
func get_float(section_name: String, key: String, default_value: float = 0.0) -> float:
	return float(section(section_name).get(key, default_value))


func get_int(section_name: String, key: String, default_value: int = 0) -> int:
	return int(section(section_name).get(key, default_value))
