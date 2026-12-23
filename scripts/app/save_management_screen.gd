extends Control

# Screen for exporting and importing the save as text, and for backing it up to and restoring it from the cloud with a code.
# The dialogs are in save_dialogs.gd; reading and writing the save belongs to the progress service.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")

signal back_requested()
signal settings_imported(settings: Dictionary)
signal ui_sound(ui_id: String)

var progress = null
var bridge = null
var cloud = null
var export_button: Button
var import_button: Button
var cloud_button: Button
var restore_button: Button
var cloud_status: Label
var title_label: Label
var back_button: Button
var dialog: Control = null


func setup(p_progress, p_bridge, p_cloud = null) -> void:
	progress = p_progress
	bridge = p_bridge
	cloud = p_cloud


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UiStyle.make_screen_column(self, 20)
	title_label = UiStyle.make_label("", 48)
	col.add_child(title_label)
	export_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 34, 112)
	export_button.name = "Export"
	export_button.pressed.connect(_open_export)
	col.add_child(export_button)
	import_button = UiStyle.make_button("", UiStyle.GOLD, 34, 112)
	import_button.name = "Import"
	import_button.pressed.connect(_open_import)
	col.add_child(import_button)
	if cloud != null:
		cloud_button = UiStyle.make_button("", UiStyle.GREEN, 30, 86)
		cloud_button.name = "CloudBackup"
		cloud_button.pressed.connect(_create_cloud)
		col.add_child(cloud_button)
		restore_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 30, 86)
		restore_button.name = "CloudRestore"
		restore_button.pressed.connect(_restore_cloud)
		col.add_child(restore_button)
		cloud_status = UiStyle.make_label("", 22, UiStyle.MUTED)
		col.add_child(cloud_status)
		cloud.state_changed.connect(refresh)
	back_button = UiStyle.make_button("", UiStyle.DIM, 30, 88)
	back_button.name = "Back"
	back_button.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		back_requested.emit())
	col.add_child(back_button)
	if progress.has_signal("changed"):
		progress.changed.connect(refresh)
	refresh()


func refresh() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("menu.saves")
	export_button.text = Loc.t("progress.hub.export")
	import_button.text = Loc.t("progress.hub.import")
	back_button.text = Loc.t("progress.hub.back")
	export_button.disabled = not progress.can_export()
	import_button.disabled = not progress.can_import()
	if cloud != null:
		cloud_button.text = Loc.t("progress.cloud.show_code" if cloud.code != "" else "progress.cloud.create")
		restore_button.text = Loc.t("progress.cloud.restore")
		cloud_button.disabled = cloud.busy
		restore_button.disabled = not progress.can_import() or cloud.busy
		cloud_status.text = Loc.t("progress.cloud.status." + cloud.status)


func _open_dialog() -> Control:
	if dialog != null and is_instance_valid(dialog):
		dialog.queue_free()
	var next: Control = SaveDialogs.new()
	next.ui_sound.connect(func(id: String) -> void: ui_sound.emit(id))
	next.closed.connect(func() -> void:
		if dialog == next:
			dialog = null
		refresh())
	add_child(next)
	dialog = next
	return next


func _open_export() -> void:
	if progress.can_export():
		ui_sound.emit("ui_click")
		_open_dialog().show_export(progress, bridge)


func _open_import() -> void:
	if progress.can_import():
		ui_sound.emit("ui_click")
		var next := _open_dialog()
		next.show_import(progress, bridge)
		next.imported.connect(func() -> void:
			refresh()
			settings_imported.emit(progress.get_settings()))


func _create_cloud() -> void:
	ui_sound.emit("ui_click")
	if cloud.code != "":
		_show_code(cloud.code)
		return
	cloud.create(func(result: Dictionary) -> void:
		if bool(result.get("ok", false)):
			_show_code(str(result["code"]))
		else:
			_open_dialog().show_message(Loc.t("progress.cloud.title"), _cloud_error(str(result.get("error", "network_error"))))
	)


func _show_code(code: String) -> void:
	var groups: Array[String] = []
	for i in range(0, code.length(), 4):
		groups.append(code.substr(i, 4))
	_open_dialog().show_message(Loc.t("progress.cloud.title"), Loc.t("progress.cloud.code_body", {"code": "-".join(groups)}), [
		{"name": "Copy", "text": Loc.t("progress.cloud.copy"), "accent": UiStyle.LINK_ACCENT, "keep_open": true, "action": func() -> void:
			if bridge != null:
				bridge.copy_to_clipboard(code)
			else:
				DisplayServer.clipboard_set(code)},
		{"name": "Close", "text": Loc.t("progress.dialog.close"), "accent": UiStyle.DIM},
	])


func _restore_cloud() -> void:
	ui_sound.emit("ui_click")
	if bridge != null and bridge.is_web():
		var input: Variant = JavaScriptBridge.eval("window.prompt(%s, '')" % JSON.stringify(Loc.t("progress.cloud.prompt")), true)
		if input is String and str(input).strip_edges() != "":
			_fetch_cloud(str(input))
		return
	var prompt := ConfirmationDialog.new()
	prompt.title = Loc.t("progress.cloud.title")
	var entry := LineEdit.new()
	entry.placeholder_text = Loc.t("progress.cloud.prompt")
	prompt.add_child(entry)
	entry.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	entry.position.y = 60
	prompt.confirmed.connect(func() -> void: _fetch_cloud(entry.text))
	prompt.confirmed.connect(prompt.queue_free)
	prompt.canceled.connect(prompt.queue_free)
	add_child(prompt)
	prompt.popup_centered(Vector2i(650, 250))


func _fetch_cloud(code: String) -> void:
	cloud.fetch(code, func(result: Dictionary) -> void:
		if not bool(result.get("ok", false)):
			_open_dialog().show_message(Loc.t("progress.cloud.title"), _cloud_error(str(result.get("error", "network_error"))))
			return
		var next := _open_dialog()
		next.show_import(progress, bridge)
		next.set_import_text(str(result["save"]))
		next.check_import()
		if next.buttons["Confirm"].disabled:
			return
		next.imported.connect(func() -> void:
			cloud.link(str(result["code"]), int(result["generation"]))
			settings_imported.emit(progress.get_settings())
			refresh()))


func _cloud_error(error: String) -> String:
	var key := "progress.cloud.error." + error
	return Loc.t(key if Loc.has_key(key) else "progress.cloud.error.network_error")


func _on_locale_changed(_locale: String) -> void:
	refresh()
