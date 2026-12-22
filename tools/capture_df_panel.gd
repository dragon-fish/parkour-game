extends SceneTree

# Screenshots the df player's F1 panel (DfDebugPanel) in the df arena, one shot
# per page, then the overlays it switches (F4 paths, F6 body, F7 probes, F8
# history) seen from the chase view while the body runs at a box.
#
# Run with (no --headless: a real rendering context is required; the df player
# is chosen by the environment):
#   PARKOUR_PLAYER_MODEL=df .engine\Godot_v4.7.1-stable_win64_console.exe --path . \
#       --resolution 1280x900 --fixed-fps 60 --script res://tools/capture_df_panel.gd -- <output_dir>
#
# Each page is written as <output_dir>/page_<n>_<title>.png, each overlay as
# <output_dir>/overlay_<name>.png.

var _arena: Node
var _player: Node
var _out := ""

func _initialize() -> void:
	_main()

func _main() -> void:
	# The autoloads (PlayerSwap among them) join the tree after _initialize().
	await process_frame
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else "user://panel-shots"
	DirAccess.make_dir_recursive_absolute(_out)
	_arena = (load("res://scenes/generated/df_arena.tscn") as PackedScene).instantiate()
	_arena.capture_mouse = false
	root.add_child(_arena)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _ticks(5)
	_player = _arena.player
	if _player == null or not _player.has_method("set_lines_installed"):
		push_error("capture_df_panel: no df player (PARKOUR_PLAYER_MODEL=df)")
		quit(1)
		return
	var input: RefCounted = (load("res://scripts/player_df/input/df_scripted_input_source.gd") as GDScript).new()
	_player.use_input_source(input)
	var tools: Node = _player.debug_tools
	var panel: CanvasLayer = tools.panel
	panel.toggle()
	await _ticks(2)
	var titles: PackedStringArray = panel.page_titles()
	for i in titles.size():
		panel.show_page(i)
		await _shot("page_%02d_%s" % [i, titles[i].replace("/", "_")])
	panel.show_page(0)
	panel.search("ease")
	await _shot("search_ease")
	panel.search("")
	panel.toggle()

	_arena.travel_to("basics")
	await _ticks(3)
	_arena.teleport_player(Transform3D(Basis(Vector3.UP, 0.0), Vector3(12.0, 0.0, -30.0)))
	_player.set_third_person(true)
	await _ticks(3)
	var labels := {}
	for s: Dictionary in tools.dials.switches:
		labels[s.label.substr(0, 2)] = s
	for key: String in ["F6", "F4", "F7", "F8"]:
		tools.dials.change(labels[key], true)
		input.set_move(0, 1)
		await _ticks(40)
		await _shot("overlay_%s" % key)
		input.set_move(0, 0)
		tools.dials.change(labels[key], false)
		_arena.teleport_player(Transform3D(Basis(Vector3.UP, 0.0), Vector3(12.0, 0.0, -30.0)))
		await _ticks(3)
	_player.set_third_person(false)
	root.remove_child(_arena)
	_arena.free()
	quit(0)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [_out, name]
	root.get_texture().get_image().save_png(path)
	print("capture: %s" % path)
