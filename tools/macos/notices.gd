extends SceneTree
# Prints the licence of Godot and of the libraries inside it, for tools/macos/notices.py.


func _init() -> void:
	var text := "Godot Engine\n\n" + Engine.get_license_text()
	text += "\n\nParts of the engine\n"
	for component: Dictionary in Engine.get_copyright_info():
		text += "\n" + str(component["name"]) + "\n"
		for part: Dictionary in component["parts"]:
			for owner: String in part["copyright"]:
				text += "  (c) " + owner + "\n"
			text += "  Licence: " + str(part["license"]) + "\n"
	var licences: Dictionary = Engine.get_license_info()
	for name: String in licences:
		text += "\n\n" + name + "\n\n" + str(licences[name])
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string(text)
	file.close()
	quit()
