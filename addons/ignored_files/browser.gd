@tool
extends VBoxContainer

# The project's files as they are on disk. The editor's own FileSystem dock
# lists only what it has scanned, so a folder behind a .gdignore (the extracted
# levels' library and lightmaps, me_level_common.gd hide_from_editor) is not in it.
#
# DO NOT read the tree ahead of the folders being opened, or tell the editor's
# file system about anything in it: twenty thousand files being gone over is
# what the .gdignore is there to stop.

## Folders the search does not go into: the original game's files and packages.
const NOT_SEARCHED := ["_local", "node_modules"]
const MOST_FOUND := 500
## How long the search may hold a frame.
const SEARCH_BUDGET_USEC := 6000
const PATH := 0

var _search: LineEdit
var _status: Label
var _tree: Tree
var _found: Tree
var _wanted := ""
## Folders the search has still to look in.
var _todo: Array[String] = []
var _count := 0


func _init() -> void:
	name = "Browser"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	add_child(bar)
	_search = LineEdit.new()
	_search.placeholder_text = "搜文件名或文件夹名，回车"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_submitted.connect(_start_search)
	_search.text_changed.connect(func(text: String) -> void:
		if text.is_empty():
			_end_search())
	bar.add_child(_search)
	var refresh := Button.new()
	refresh.text = "刷新"
	refresh.pressed.connect(_refresh)
	bar.add_child(refresh)
	_tree = _make_tree()
	_tree.item_collapsed.connect(_on_folded)
	_found = _make_tree()
	_found.hide_root = true
	_found.visible = false
	_status = Label.new()
	_status.clip_text = true
	add_child(_status)
	set_process(false)


func _ready() -> void:
	_refresh()


func _make_tree() -> Tree:
	var tree := Tree.new()
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	tree.item_activated.connect(func() -> void: _activate(tree.get_selected()))
	tree.item_selected.connect(func() -> void: _status.text = tree.get_selected().get_metadata(PATH))
	add_child(tree)
	return tree


# --- the tree ----------------------------------------------------------------

## Read again from the disk, with the same folders open.
func _refresh() -> void:
	var open := {}
	_note_open(_tree.get_root(), open)
	_tree.clear()
	var top := _add(_tree, null, "res://", true, false)
	top.set_text(0, "res://")
	top.collapsed = false
	_open_again(top, open)


func _note_open(item: TreeItem, open: Dictionary) -> void:
	if item == null or item.collapsed:
		return
	open[item.get_metadata(PATH)] = true
	for child in item.get_children():
		_note_open(child, open)


func _open_again(item: TreeItem, open: Dictionary) -> void:
	for child in item.get_children():
		if _is_folder(child) and open.has(child.get_metadata(PATH)):
			child.collapsed = false
			_open_again(child, open)


func _add(tree: Tree, parent: TreeItem, path: String, folder: bool, ignored: bool) -> TreeItem:
	var item := tree.create_item(parent)
	item.set_text(0, path.get_file())
	item.set_metadata(PATH, path)
	item.set_tooltip_text(0, path)
	item.set_icon(0, _icon(path, folder))
	if ignored:
		item.set_custom_color(0, get_theme_color("warning_color", "Editor"))
	if folder:
		item.set_icon_modulate(0, get_theme_color("folder_icon_color", "FileDialog"))
	if folder and tree == _tree:
		# Something to unfold; what is really there is read when it is.
		tree.create_item(item)
		item.collapsed = true
	return item


func _on_folded(item: TreeItem) -> void:
	if item.collapsed or not _is_folder(item):
		return
	var first := item.get_first_child()
	if first == null or first.get_metadata(PATH) != null:
		return
	first.free()
	var path: String = item.get_metadata(PATH)
	var ignored := _is_ignored(path)
	for folder in _folders(path):
		var at := path.path_join(folder)
		_add(_tree, item, at, true, ignored or _is_ignored(at))
	for file in _files(path):
		_add(_tree, item, path.path_join(file), false, ignored)


## Unfolds the tree down to `path` and selects it.
func _reveal(path: String) -> void:
	_search.clear()
	_end_search()
	var item := _tree.get_root()
	var at := "res://"
	for part in path.trim_prefix("res://").split("/", false):
		item.collapsed = false
		at = at.path_join(part)
		var next: TreeItem = null
		for child in item.get_children():
			if child.get_metadata(PATH) == at:
				next = child
				break
		if next == null:
			break
		item = next
	if _is_folder(item):
		item.collapsed = false
	item.select(0)
	_tree.scroll_to_item(item, true)


# --- the search --------------------------------------------------------------

func _start_search(text: String) -> void:
	_wanted = text.strip_edges().to_lower()
	if _wanted.is_empty():
		_end_search()
		return
	_found.clear()
	_found.create_item()
	_tree.visible = false
	_found.visible = true
	_todo = ["res://"]
	_count = 0
	_status.text = "搜索中……"
	set_process(true)


func _end_search() -> void:
	_todo.clear()
	set_process(false)
	_found.visible = false
	_tree.visible = true
	_status.text = ""


func _process(_delta: float) -> void:
	var until := Time.get_ticks_usec() + SEARCH_BUDGET_USEC
	while not _todo.is_empty() and Time.get_ticks_usec() < until:
		var path: String = _todo.pop_front()
		for folder in _folders(path):
			if folder in NOT_SEARCHED:
				continue
			_todo.append(path.path_join(folder))
			_match(path.path_join(folder), true)
		for file in _files(path):
			_match(path.path_join(file), false)
	if _count >= MOST_FOUND:
		_status.text = "只列出前 %d 个，换个更具体的名字" % MOST_FOUND
	elif _todo.is_empty():
		_status.text = "找到 %d 个" % _count
	else:
		return
	_todo.clear()
	set_process(false)


func _match(path: String, folder: bool) -> void:
	if _count >= MOST_FOUND or not path.get_file().to_lower().contains(_wanted):
		return
	_count += 1
	_add(_found, _found.get_root(), path, folder, _is_ignored(path if folder else path.get_base_dir()))


# --- opening -----------------------------------------------------------------

func _activate(item: TreeItem) -> void:
	if item == null:
		return
	var path: String = item.get_metadata(PATH)
	if _is_folder(item):
		if item.get_tree() == _found:
			_reveal(path)
		else:
			item.collapsed = not item.collapsed
		return
	open_file(path)


## A scene in the scene editor, a script in the script editor, any other resource in
## the inspector, which previews it; what Godot cannot load, in the system's own
## program for it.
func open_file(path: String) -> void:
	if not ResourceLoader.exists(path):
		OS.shell_open(ProjectSettings.globalize_path(path))
		return
	if path.get_extension().to_lower() in ["tscn", "scn"]:
		EditorInterface.open_scene_from_path(path)
		return
	var resource := load(path)
	if resource == null:
		_status.text = "打不开：%s" % path
	elif resource is Script:
		EditorInterface.edit_script(resource)
		EditorInterface.set_main_screen_editor("Script")
	else:
		EditorInterface.edit_resource(resource)


# --- the disk ----------------------------------------------------------------

static func _is_folder(item: TreeItem) -> bool:
	return item.get_child_count() > 0 or DirAccess.dir_exists_absolute(item.get_metadata(PATH))


static func _folders(path: String) -> PackedStringArray:
	return _shown(DirAccess.get_directories_at(path))


static func _files(path: String) -> PackedStringArray:
	return _shown(DirAccess.get_files_at(path))


static func _shown(names: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for file in names:
		if not file.begins_with(".") and not file.get_extension() in ["uid", "import"]:
			out.append(file)
	return out


## Behind a .gdignore, its own or one further up.
static func _is_ignored(folder: String) -> bool:
	var at := folder
	while true:
		if FileAccess.file_exists(at.path_join(".gdignore")):
			return true
		if at == "res://" or at.is_empty():
			return false
		at = at.get_base_dir()
	return false


func _icon(path: String, folder: bool) -> Texture2D:
	if folder:
		return get_theme_icon("folder", "FileDialog")
	var icon := ""
	match path.get_extension().to_lower():
		"tscn", "scn":
			icon = "PackedScene"
		"gd":
			icon = "GDScript"
		"res", "tres":
			icon = "Object"
	return get_theme_icon(icon if has_theme_icon(icon, "EditorIcons") else "File", "EditorIcons")
