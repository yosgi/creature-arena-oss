extends SceneTree

# 主菜单「故事冒险」按钮的跳转脚本：Pages 同源直接跳，itch（origin 被改成 Pages）新开标签页，取不到 origin 退回相对地址。
# 运行：godot --headless --path . -s res://tests/test_menu_story.gd

const MenuScreen := preload("res://scripts/app/menu_screen.gd")

var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _init() -> void:
	var pages: String = MenuScreen.story_url_script("https://creature-arena.pages.dev")
	_check(pages.contains("\"https://creature-arena.pages.dev/prologue/\""), "absolute prologue url from origin")
	_check(pages.contains("window.location.assign(u)") and pages.contains("window.open(u,'_blank'"), "same origin assigns, other origin opens a tab")
	_check(MenuScreen.story_url_script("https://x.test/").contains("\"https://x.test/prologue/\""), "trailing slash trimmed")
	_check(MenuScreen.story_url_script("") == "window.location.assign('prologue/')", "empty origin falls back to relative")
	if failures.is_empty():
		print("PASS test_menu_story: %d checks" % checks)
		quit(0)
	else:
		quit(1)
