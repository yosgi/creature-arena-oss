extends SceneTree

# Script behind the story button: same-origin Pages navigates directly, itch opens a new tab because
# its origin is replaced by Pages, and without an origin it uses a relative address.
# The project website has no server, so the game offers no online rooms and no cloud saves there.

const App := preload("res://scripts/app/app_main.gd")
const MenuScreen := preload("res://scripts/app/menu_screen.gd")

var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _init() -> void:
	var pages: String = MenuScreen.story_url_script("https://game.example.com")
	_check(pages.contains("\"https://game.example.com/prologue/\""), "absolute prologue url from origin")
	_check(pages.contains("window.location.assign(u)") and pages.contains("window.open(u,'_blank'"), "same origin assigns, other origin opens a tab")
	_check(MenuScreen.story_url_script("https://x.test/").contains("\"https://x.test/prologue/\""), "trailing slash trimmed")
	_check(MenuScreen.story_url_script("") == "window.location.assign('prologue/')", "empty origin falls back to relative")
	for solo_only in [false, true]:
		var app := App.new()
		app.solo_only = solo_only
		root.add_child(app)
		await process_frame
		_check(app.screen.friend_button.visible != solo_only, "online rooms need a server (solo_only %s)" % solo_only)
		_check((app.cloud_save == null) == solo_only, "cloud saves need a server (solo_only %s)" % solo_only)
		_check(app.screen.solo_button.visible and app.screen.saves_button.visible, "solo adventure and local saves always work")
		app.queue_free()
		await process_frame
	if failures.is_empty():
		print("PASS test_menu_story: %d checks" % checks)
		quit(0)
	else:
		quit(1)
