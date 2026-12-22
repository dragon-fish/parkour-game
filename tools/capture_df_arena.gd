extends SceneTree

# Screenshots one course of scenes/generated/df_arena.tscn from a free camera,
# for comparing against dfgk's sandbox without walking there.
#
# Run with (no --headless: a real rendering context is required):
#   .engine\Godot_v4.7.1-stable_win64_console.exe --path . --resolution 960x540 \
#       --quit-after 400 --script res://tools/capture_df_arena.gd -- \
#       <course> <output_png> <eye_x> <eye_y> <eye_z> <look_x> <look_y> <look_z>
#
# <course> is a DfArena course name (basics, obstacles, combos, lines,
# special, ragdoll) or "hub". The player is put on the course's first start
# so the route cues near it light as in play.

func _initialize() -> void:
	_run()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var course := args[0]
	var output := args[1]
	var eye := Vector3(float(args[2]), float(args[3]), float(args[4]))
	var look := Vector3(float(args[5]), float(args[6]), float(args[7]))

	var arena: Node = (load("res://scenes/generated/df_arena.tscn") as PackedScene).instantiate()
	# Never take the pointer from whoever is at the keyboard; see capture.gd.
	arena.capture_mouse = false
	root.add_child(arena)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in 30:
		await process_frame
	if course != "hub":
		arena.travel_to(course)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = eye
	camera.look_at(look, Vector3.UP)
	camera.fov = 70.0
	camera.far = 600.0
	camera.make_current()
	for i in 60:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var error := image.save_png(output)
	print("capture: %s -> %s (err %d)" % [course, output, error])
	root.remove_child(arena)
	arena.free()
	quit(0 if error == OK else 1)
