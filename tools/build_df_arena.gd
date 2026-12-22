extends SceneTree

# Generates scenes/generated/df_arena.tscn: dfgk's sandbox arena. The tree is
# built by DfArenaBuilder (tools/df_arena_builder.gd) so
# tests/test_df_arena_scene.gd can run the same builder in memory and compare
# it against the committed file.
#
# Run with:
#   .engine\Godot_v4.7.1-stable_win64_console.exe --headless --path . \
#       --script res://tools/build_df_arena.gd

func _initialize() -> void:
	var root: Node3D = DfArenaBuilder.new().build()
	DirAccess.make_dir_recursive_absolute("res://scenes/generated")
	var packed := PackedScene.new()
	var pack_error := packed.pack(root)
	assert(pack_error == OK, "pack failed: %d" % pack_error)
	var save_error := ResourceSaver.save(packed, DfArenaBuilder.OUTPUT)
	assert(save_error == OK, "save failed: %d" % save_error)
	print("wrote ", DfArenaBuilder.OUTPUT)
	root.free()
	quit(0)
