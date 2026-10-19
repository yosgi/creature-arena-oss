extends RefCounted

# 客户端输入（WS 帧、HTTP 正文、URL 路径）的安全解析。
# 目标：任何客户端字节都不能让引擎打印 ERROR / WARNING（多行、带回溯，绕过结构化日志）。
# 实测 Godot 4.7 会打印的情形与对策：
# - get_string_from_utf8() 遇到非法 UTF-8 → "Unicode parsing error"（每个坏字节一行）。
#   对策：协议只用 ASCII；按 latin-1 解码后再转回 UTF-8 比较长度，含非 ASCII 字节或 NUL 即拒绝。
# - JSON 字符串中的 \u0000 转义 → "Unexpected NUL character"。对策：出现 \u0000 即拒绝。
# - 数字指数超过 511（如 1e512 / 1e-999）→ WARNING "Exponent too high"。
#   对策：字符串之外出现三位及以上的指数即拒绝（合法客户端从不发送）。
# 解析失败一律返回 null，由调用方走 bad_message。

static var _exp_re: RegEx = null


static func _exponent_re() -> RegEx:
	if _exp_re == null:
		_exp_re = RegEx.new()
		# 先整体匹配 JSON 字符串（占有量词，无回溯爆炸），否则匹配三位以上的指数
		_exp_re.compile("\"(?:[^\"\\\\]++|\\\\.)*+\"|[eE][+-]?[0-9]{3,}")
	return _exp_re


# 纯 ASCII 且不含 NUL 时返回文本，否则返回 null
static func ascii_text(bytes: PackedByteArray) -> Variant:
	if bytes.is_empty():
		return ""
	var text := bytes.get_string_from_ascii()   # latin-1：不会打印错误；遇 NUL 截断
	if text.to_utf8_buffer().size() != bytes.size():
		return null
	return text


# 解析为 JSON 对象（Dictionary）；任何不合规输入返回 null。不做 Serde 解码。
static func parse_json_object(bytes: PackedByteArray) -> Variant:
	var text: Variant = ascii_text(bytes)
	if text == null:
		return null
	var s: String = text
	if s.contains("\\u0000"):
		return null
	for m in _exponent_re().search_all(s):
		var match_text: String = (m as RegExMatch).get_string()
		if not match_text.begins_with("\""):
			return null
	var json := JSON.new()
	if json.parse(s) != OK:
		return null
	if not json.data is Dictionary:
		return null
	return json.data


static func is_finite_number(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return is_finite(float(v))
	return false
