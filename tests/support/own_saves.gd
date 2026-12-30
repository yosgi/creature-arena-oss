extends RefCounted
# Gives this process and the ones it starts an empty home folder, so that user:// is not the save
# folder of the person who runs the tests. Make it before anything reads user://, and keep it: the
# folder is deleted together with this object.

# Linux looks at these before HOME.
const XDG := ["XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"]

var _folder: DirAccess


func _init() -> void:
	_folder = DirAccess.create_temp("ca-saves")
	if _folder == null:
		OS.crash("No temporary folder for the saves")
	OS.set_environment("HOME", _folder.get_current_dir())
	for place in XDG:
		OS.set_environment(place, _folder.get_current_dir())
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
