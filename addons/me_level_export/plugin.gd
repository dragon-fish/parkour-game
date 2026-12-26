@tool
extends EditorPlugin

const LevelExport := preload("res://addons/me_level_export/level_export.gd")

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = LevelExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null
