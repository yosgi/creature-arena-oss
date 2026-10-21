extends Control

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")

signal back_requested()
signal settings_imported(settings: Dictionary)
signal ui_sound(ui_id: String)

var progress = null
var bridge = null
var export_button: Button
var import_button: Button
var title_label: Label
var back_button: Button
var dialog: Control = null


func setup(p_progress, p_bridge) -> void:
	progress = p_progress
	bridge = p_bridge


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
		next.show_import(progress)
		next.imported.connect(func() -> void:
			refresh()
			settings_imported.emit(progress.get_settings()))


func _on_locale_changed(_locale: String) -> void:
	refresh()
