extends SceneTree

# 简单 lint：scripts/app 与 scripts/ui 中不再有直接写死的玩家可见文字。
# 检查以下写法里的字符串字面量（先去掉注释与 Loc.*("key") 调用）：
#   - `.text = "…"` / `text = "…"`（Label / Button 等）
#   - `draw_string(…, "…")`、HUD 绘制包装 `_text("…", …)`
#   - `make_label("…")` / `make_button("…")`（ui_style 构造）
#   - 仅 scripts/app：任何形如 "WORD WORD" 的全大写多词字面量（旧版大写提示）
# 允许：空串、纯符号 / 数字 / 格式符、形如 "room.seat." 的词条 key。
# 运行：godot --headless --path . -s res://tests/app/test_i18n_lint.gd

const DIRS: Array[String] = ["res://scripts/app", "res://scripts/ui", "res://scripts/view"]

var failures: Array[String] = []
var checks := 0
var _re_string := RegEx.new()
var _re_loc_call := RegEx.new()
var _re_key := RegEx.new()
var _re_format := RegEx.new()
var _re_letter := RegEx.new()
var _re_caps := RegEx.new()
var _re_patterns: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	_re_string.compile("\"((?:[^\"\\\\]|\\\\.)*)\"")
	_re_loc_call.compile("Loc\\.[a-z_]+\\(\\s*\"(?:[^\"\\\\]|\\\\.)*\"")
	_re_key.compile("^[a-z0-9_]+(\\.[a-zA-Z0-9_]+)*\\.?$")
	_re_format.compile("%[-+0-9.]*[sdfxXc%]")
	_re_letter.compile("[A-Za-z\\x{4e00}-\\x{9fff}]")
	_re_caps.compile("^[A-Z]{2,}[A-Z'!?.,]*( +[A-Z][A-Z'!?.,]*)+")
	for p in ["\\.text\\s*=(.*)$", "^\\s*text\\s*=(.*)$", "draw_string\\((.*)$", "\\b_text\\((.*)$", "make_label\\((.*)$", "make_button\\((.*)$", "\\.set_text\\((.*)$"]:
		var re := RegEx.new()
		re.compile(p)
		_re_patterns.append(re)
	var total_files := 0
	for dir in DIRS:
		for path in _list_gd(dir):
			total_files += 1
			_lint_file(path, dir == "res://scripts/app")
	_check(total_files >= 10, "linted app + ui scripts (%d files)" % total_files)
	_self_test()
	if failures.is_empty():
		print("PASS test_i18n_lint: %d checks" % checks)
		quit(0)
	else:
		printerr("test_i18n_lint: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _list_gd(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	out.sort()
	return out


func _lint_file(path: String, app_rules: bool) -> void:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	var bad: Array = []
	for i in lines.size():
		var issue := lint_line(lines[i], app_rules)
		if issue != "":
			bad.append("%s:%d %s" % [path.get_file(), i + 1, issue])
	_check(bad.is_empty(), "%s has no hard-coded player-visible text: %s" % [path, bad])


# 返回违规的字面量（"" 表示通过）
func lint_line(raw: String, app_rules: bool) -> String:
	var line := _strip_comment(raw)
	if line.strip_edges() == "":
		return ""
	line = _re_loc_call.sub(line, "Loc.f(", true)
	for re in _re_patterns:
		var m: RegExMatch = (re as RegEx).search(line)
		if m == null:
			continue
		for s in _re_string.search_all(m.get_string(1)):
			var lit := s.get_string(1)
			if _visible_text(lit):
				return "\"%s\"" % lit
	if app_rules:
		for s in _re_string.search_all(line):
			var lit := s.get_string(1)
			if _re_caps.search(lit) != null:
				return "\"%s\"" % lit
	return ""


func _visible_text(lit: String) -> bool:
	if lit == "" or _re_key.search(lit) != null:
		return false
	var stripped := _re_format.sub(lit, "", true)
	return _re_letter.search(stripped) != null


# 去掉行尾注释（忽略字符串里的 #）
static func _strip_comment(line: String) -> String:
	var in_str := false
	var quote := ""
	var i := 0
	while i < line.length():
		var c := line[i]
		if in_str:
			if c == "\\":
				i += 2
				continue
			if c == quote:
				in_str = false
		elif c == "\"" or c == "'":
			in_str = true
			quote = c
		elif c == "#":
			return line.substr(0, i)
		i += 1
	return line


# lint 规则自检：确保真的能抓到违规
func _self_test() -> void:
	_check(lint_line("\tlabel.text = \"READY\"", false) != "", "lint catches .text literal")
	_check(lint_line("\tb.text = \"CANCEL READY\" if a else \"READY\"", false) != "", "lint catches ternary literal")
	_check(lint_line("\tdraw_string(font, p, \"YOU\", 0, -1, 20)", false) != "", "lint catches draw_string literal")
	_check(lint_line("\t_text(\"RIVAL\", at, 20, c)", false) != "", "lint catches HUD _text literal")
	_check(lint_line("\tvar l := UiStyle.make_label(\"INVITE LINK\", 26)", false) != "", "lint catches make_label literal")
	_check(lint_line("\t_show(\"LINK COPIED\" if ok else \"COPY FAILED\")", true) != "", "lint catches upper-case prompts in app")
	_check(lint_line("\tl.text = \"中文提示\"", false) != "", "lint catches hard-coded Chinese")
	_check(lint_line("\tlabel.text = Loc.t(\"menu.solo\")", false) == "", "Loc.t passes")
	_check(lint_line("\tl.text = Loc.t(\"room.seat.you\" if mine else \"room.seat.friend\")", false) == "", "key literals pass")
	_check(lint_line("\tl.text = \"\"", false) == "" and lint_line("\tl.text = \" \"", false) == "" and lint_line("\tl.text = \"%d/%d\" % [a, b]", false) == "", "empty / symbols / format pass")
	_check(lint_line("\tl.text = str(n)  # \"NOT VISIBLE\"", false) == "", "comments ignored")
