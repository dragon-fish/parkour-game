extends ParkourTest

# Puppet.pose(): which of a sequence's animations a moment falls in, and where
# in it. The original's InterpTrackAnimControl rules, not amounts of anything.

const PuppetScript := preload("res://scripts/level/puppet.gd")


func _puppet() -> Dictionary:
	var puppet := Node3D.new()
	puppet.set_script(PuppetScript)
	var body := Node3D.new()
	body.name = "Body"
	puppet.add_child(body)
	var player := AnimationPlayer.new()
	var library := AnimationLibrary.new()
	for entry in [["talk", 10.0], ["walk", 2.0]]:
		var animation := Animation.new()
		animation.length = entry[1]
		library.add_animation(entry[0], animation)
	player.add_animation_library("", library)
	body.add_child(player)
	add_child_autofree(puppet)
	return {puppet = puppet, player = player}


func test_a_moment_falls_in_the_last_animation_begun_by_then() -> void:
	var rig := _puppet()
	await step(1)
	var plays := [
		{animation = "talk", start = 4.0, offset = 1.0, rate = 1.0, loops = false},
		{animation = "walk", start = 20.0, offset = 0.0, rate = 2.0, loops = true}]
	rig.puppet.pose(plays, 1.0)
	assert_eq(String(rig.player.current_animation), "talk", "before anything has begun, the first is held")
	assert_almost_eq(rig.player.current_animation_position, 1.0, 0.001, "at its own starting offset")
	rig.puppet.pose(plays, 9.0)
	assert_almost_eq(rig.player.current_animation_position, 6.0, 0.001, "five seconds in, from an offset of one")
	rig.puppet.pose(plays, 19.0)
	assert_almost_eq(rig.player.current_animation_position, 10.0, 0.001, "one that does not loop holds its last frame")
	rig.puppet.pose(plays, 21.5)
	assert_eq(String(rig.player.current_animation), "walk")
	assert_almost_eq(rig.player.current_animation_position, 1.0, 0.001, "1.5 s at twice the rate is 3 s of a 2 s loop")


func test_the_sequence_owns_the_clock() -> void:
	var rig := _puppet()
	await step(1)
	rig.puppet.pose([{animation = "talk", start = 0.0, offset = 0.0, rate = 1.0, loops = false}], 3.0)
	await step(30)
	assert_almost_eq(rig.player.current_animation_position, 3.0, 0.001, "half a second later and nobody has said so: it has not moved on")


func test_an_animation_the_body_lacks_is_no_error() -> void:
	var rig := _puppet()
	await step(1)
	rig.puppet.pose([{animation = "missing", start = 0.0, offset = 0.0, rate = 1.0, loops = false}], 3.0)
	assert_eq(String(rig.player.current_animation), "")


# --- the camera a sequence is filmed with -------------------------------

const SceneCameraScript := preload("res://scripts/level/scene_camera.gd")


## What a puppet asks of the player it takes the view from.
class Watcher extends Node3D:
	var camera := Camera3D.new()
	var locked := false

	func _init() -> void:
		add_child(camera)

	func get_camera() -> Camera3D:
		return camera

	func lock_input() -> void:
		locked = true

	func unlock_input() -> void:
		locked = false


class Stage extends Node3D:
	var player: Watcher = null


func _curve(prefix: String, values: Array) -> Dictionary:
	var none := PackedVector3Array()
	none.resize(values.size())
	var times := PackedFloat32Array()
	var modes := PackedByteArray()
	for i in values.size():
		times.append(10.0 * i)
		modes.append(1)
	return {prefix + "times": times, prefix + "values": PackedVector3Array(values), prefix + "arrive": none,
			prefix + "leave": none, prefix + "modes": modes}


func _film(stage: Stage, look_at: Variant) -> Node3D:
	var camera := Node3D.new()
	camera.set_script(SceneCameraScript)
	var film := _curve("pos_", [Vector3.ZERO, Vector3(10.0, 0.0, 0.0)])
	film.merge(_curve("rot_", [Vector3.ZERO]))
	film.merge(_curve("fov_", [Vector3(50.0, 0.0, 0.0), Vector3(110.0, 0.0, 0.0)]))
	if look_at != null:
		film.merge(_curve("at_", [Vector3.ZERO]))
		film["at_from"] = Transform3D(Basis.IDENTITY, look_at)
	camera.set("film", film)
	stage.add_child(camera)
	return camera


func _stage() -> Stage:
	var stage := Stage.new()
	stage.player = Watcher.new()
	stage.add_child(stage.player)
	add_child_autofree(stage)
	stage.player.camera.make_current()
	return stage


func test_a_filmed_sequence_is_seen_from_its_own_camera_and_gives_the_view_back() -> void:
	var stage := _stage()
	var shot := _film(stage, Vector3(5.0, 0.0, -20.0))
	shot.pose([], 5.0)
	var camera := get_viewport().get_camera_3d()
	assert_ne(camera, stage.player.camera, "the view is still the player's")
	assert_almost_eq(camera.global_position, Vector3(5.0, 0.0, 0.0), Vector3.ONE * 0.001)
	assert_almost_eq(-camera.global_basis.z, Vector3.FORWARD, Vector3.ONE * 0.001, "kept on what it looks at")
	assert_almost_eq(camera.fov, 80.0, 0.01)
	assert_true(stage.player.locked, "the player can walk about behind the shot")
	shot.rest()
	assert_eq(get_viewport().get_camera_3d(), stage.player.camera)
	assert_false(stage.player.locked)


func test_a_camera_with_nothing_to_look_at_looks_along_the_actors_own_x() -> void:
	var stage := _stage()
	_film(stage, null).pose([], 0.0)
	assert_almost_eq(-get_viewport().get_camera_3d().global_basis.z, Vector3.RIGHT, Vector3.ONE * 0.001)


func test_overlapping_scenes_do_not_take_the_view_back_from_each_other() -> void:
	var stage := _stage()
	var first := _film(stage, null)
	var second := _film(stage, null)
	first.pose([], 0.0)
	second.pose([], 0.0)
	var held := get_viewport().get_camera_3d()
	first.pose([], 1.0)
	assert_eq(get_viewport().get_camera_3d(), held, "the one that began first took it back")
	first.rest()
	assert_eq(get_viewport().get_camera_3d(), held, "the one that ended first gave away the other's view")
	assert_true(stage.player.locked)
	second.rest()
	assert_eq(get_viewport().get_camera_3d(), stage.player.camera)
