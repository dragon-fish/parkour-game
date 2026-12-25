extends ParkourTest

# Touching the chapter's end goes on to what comes next, once: here, with no story around it, the menu.

const WALKER := """
extends CharacterBody3D
func touch_checkpoint(_c) -> void:
	pass
"""

var _nodes: Array[Node] = []
var _requested: Array[String] = []

func before_each() -> void:
	_requested.clear()
	PauseUi._change_scene = func(path: String) -> void: _requested.append(path)

func after_each() -> void:
	PauseUi._change_scene = Callable(PauseUi, "_real_change_scene")
	PauseUi._pending_scene_change = false
	get_tree().paused = false
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	await step(1)

func _body(script_source: String, at: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.collision_layer = Arena.PLAYER_LAYER
	if script_source != "":
		var script := GDScript.new()
		script.source_code = script_source
		script.reload()
		body.set_script(script)
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.3
	shape.shape = sphere
	body.add_child(shape)
	body.position = at
	get_tree().root.add_child(body)
	_nodes.append(body)
	return body

func _end() -> LevelEnd:
	var area := LevelEnd.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 2.0, 2.0)
	shape.shape = box
	area.add_child(shape)
	get_tree().root.add_child(area)
	_nodes.append(area)
	return area

func test_the_player_reaching_the_end_goes_to_the_menu_once() -> void:
	_end()
	var body := _body(WALKER, Vector3(10.0, 0.0, 0.0))
	await step(2)
	body.global_position = Vector3.ZERO
	await step(4)
	body.global_position = Vector3(10.0, 0.0, 0.0)
	await step(4)
	body.global_position = Vector3.ZERO
	await step(4)
	assert_eq(_requested.size(), 1, "the end asked for the menu %d times" % _requested.size())

func test_something_else_touching_the_end_does_nothing() -> void:
	_end()
	var body := _body("", Vector3(10.0, 0.0, 0.0))
	await step(2)
	body.global_position = Vector3.ZERO
	await step(4)
	assert_eq(_requested.size(), 0, "a body that is not the player ended the level")

## Chapters follow one another in the playthrough only.
func test_a_chapter_goes_on_to_the_next_in_the_playthrough_and_to_the_menu_otherwise() -> void:
	if not ResourceLoader.exists(Story.CHAPTERS[1]):
		pending("the chapters are not on this machine")
		return
	var level := Node3D.new()
	level.scene_file_path = Story.CHAPTERS[0]
	get_tree().root.add_child(level)
	_nodes.append(level)
	get_tree().current_scene = level
	var real_path := ProgressStore.path
	ProgressStore.path = "user://level_end_test_%d.cfg" % OS.get_process_id()
	for playthrough: bool in [false, true]:
		_requested.clear()
		ProgressStore.recording = playthrough
		PauseUi.complete_level()
		assert_eq(_requested, [Story.CHAPTERS[1] if playthrough else PauseUi.FRONT_DOOR_SCENE])
		await step(1)
	# The last one ends the playthrough, and leaves nothing to continue.
	level.scene_file_path = Story.CHAPTERS[-1]
	ProgressStore.save_at(Story.CHAPTERS[-1], "Somewhere")
	ProgressStore.recording = true
	_requested.clear()
	PauseUi.complete_level()
	assert_eq(_requested, [PauseUi.FRONT_DOOR_SCENE])
	assert_eq(ProgressStore.load_progress().save_scene, "", "a finished playthrough could still be continued")
	ProgressStore.recording = false
	DirAccess.remove_absolute(ProgressStore.path)
	ProgressStore.path = real_path
	get_tree().current_scene = null
