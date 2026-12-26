@tool
extends EditorExportPlugin

# The extracted levels' library and lightmaps stand behind a .gdignore
# (me_level_common.gd, hide_from_editor), and an export packs only what the
# editor has scanned. This adds back the files the levels reach, and only
# those: a file no level uses stays out of the build.
#
# A path held as a plain STRING is invisible to get_dependencies(). The one
# kind a level has is mesh_path in its Kismet graph; a new kind has to be
# read here too, or an exported level goes without it silently.

const Common := preload("res://tools/me_level/me_level_common.gd")


func _get_name() -> String:
	return "MeLevelExport"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	if not DirAccess.dir_exists_absolute(Common.LEVEL_DIR):
		return
	var ignored := {}
	var todo := _visible_resources(Common.LEVEL_DIR, ignored)
	var seen := {}
	for path in todo:
		seen[path] = true
	var packed := 0
	while not todo.is_empty():
		var from: String = todo.pop_back()
		for path in _used_by(from):
			if seen.has(path) or not path.begins_with(Common.LEVEL_DIR):
				continue
			seen[path] = true
			if not FileAccess.file_exists(path):
				get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR,
						_get_name(), "%s is missing, used by %s" % [path, from])
				continue
			todo.append(path)
			if _is_ignored(path, ignored):
				add_file(path, FileAccess.get_file_as_bytes(path), false)
				packed += 1
	print("[me_level] export: %d files packed from ignored folders" % packed)


## Every resource under `dir` the editor scans; the folders it does not are
## left in `ignored`.
func _visible_resources(dir: String, ignored: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		ignored[dir] = true
		return found
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["scn", "tscn", "res", "tres"]:
			found.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		found.append_array(_visible_resources(dir.path_join(sub), ignored))
	return found


func _is_ignored(path: String, ignored: Dictionary) -> bool:
	return ignored.keys().any(func(dir: String) -> bool: return path.begins_with(dir + "/"))


func _used_by(path: String) -> Array[String]:
	var used: Array[String] = []
	for dependency in ResourceLoader.get_dependencies(path):
		# "uid::type::path", or the bare path.
		used.append(dependency.get_slice("::", dependency.get_slice_count("::") - 1))
	if path.ends_with("_kismet.res"):
		_mesh_paths(load(path).get("nodes"), used)
	return used


func _mesh_paths(value: Variant, into: Array[String]) -> void:
	if value is Dictionary:
		var mesh: String = value.get("mesh_path", "")
		if not mesh.is_empty():
			into.append(mesh)
		value = value.values()
	if value is Array:
		for item: Variant in value:
			if item is Dictionary or item is Array:
				_mesh_paths(item, into)
