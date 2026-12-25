extends ParkourTest

# Continuing a save starts the level at its checkpoint, and playing writes it.

var _real_path: String


func before_all() -> void:
	_real_path = ProgressStore.path
	ProgressStore.path = "user://save_test_%d.cfg" % OS.get_process_id()


## A clock another suite left running belongs to some other level, and stops the recording.
func before_each() -> void:
	RunClock.current = null


func after_each() -> void:
	ProgressStore.recording = false
	ProgressStore.resume_checkpoint = ""
	get_tree().current_scene = null


func after_all() -> void:
	DirAccess.remove_absolute(ProgressStore.path)
	ProgressStore.path = _real_path


func _level() -> Arena:
	var arena: Arena = load("res://scenes/main.tscn").instantiate()
	var point := Checkpoint.new()
	point.name = "Far"
	point.position = Vector3(3.0, 2.0, 4.0)
	arena.add_child(point)
	return arena


func test_a_level_resumes_at_the_saved_checkpoint_and_records_as_it_goes() -> void:
	ProgressStore.resume_checkpoint = "Far"
	ProgressStore.recording = true
	var arena := _level()
	get_tree().root.add_child(arena)
	autofree(arena)
	get_tree().current_scene = arena
	assert_almost_eq(arena.player.global_position, Vector3(3.0, 2.0, 4.0), Vector3.ONE * 0.01)
	assert_eq(ProgressStore.resume_checkpoint, "", "the next level would look for this one's checkpoint")
	await step(3)
	assert_eq(ProgressStore.load_progress().save_checkpoint, "Far")
	arena.player.active_checkpoint = null
	await step(3)
	assert_eq(ProgressStore.load_progress().save_checkpoint, "", "starting the level over was not recorded")


func test_a_level_nobody_started_from_the_menu_leaves_the_save_alone() -> void:
	ProgressStore.save_at("res://elsewhere.tscn", "There")
	var arena := _level()
	get_tree().root.add_child(arena)
	autofree(arena)
	get_tree().current_scene = arena
	await step(3)
	assert_eq(ProgressStore.load_progress().save_scene, "res://elsewhere.tscn")
