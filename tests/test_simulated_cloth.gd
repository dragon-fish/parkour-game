extends ParkourTest

# When a cloth may stop simulating: never close to the player, wherever they
# look, and elsewhere only once a swing has had time to hang down.

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	await step(1)


## A 2 m sheet hung by one edge, `distance` in front of a camera at the origin.
func _hang(distance: float) -> SimulatedCloth:
	var cloth := SimulatedCloth.new()
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(2.0, 2.0)
	sheet.subdivide_width = 6
	sheet.subdivide_depth = 6
	cloth.mesh = sheet
	cloth.set("pinned_points", PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7]))
	cloth.wind = Vector3(0.0, 0.0, 0.5)
	cloth.position = Vector3(0.0, 0.0, -distance)
	get_tree().root.add_child(cloth)
	_nodes.append(cloth)
	return cloth


func _camera() -> Camera3D:
	var camera := Camera3D.new()
	get_tree().root.add_child(camera)
	camera.make_current()
	_nodes.append(camera)
	return camera


func _settle_ticks() -> int:
	return int(SimulatedCloth.SETTLE_S * Engine.physics_ticks_per_second) + 10


func test_a_near_cloth_goes_on_behind_the_players_back() -> void:
	var camera := _camera()
	var cloth := _hang(SimulatedCloth.NEAR_M * 0.5)
	camera.rotation.y = PI
	await step(_settle_ticks())
	assert_false(cloth.is_asleep(), "a curtain just behind the player froze where it was")


func test_a_cloth_out_of_view_hangs_down_then_sleeps_and_wakes_when_seen() -> void:
	var camera := _camera()
	var cloth := _hang(SimulatedCloth.NEAR_M * 2.0)
	await step(5)
	camera.rotation.y = PI
	await step(30)
	assert_false(cloth.is_asleep(), "it stopped in mid-swing the moment it left the view")
	await step(_settle_ticks())
	assert_true(cloth.is_asleep(), "a cloth nobody can see is still simulated")
	var held := cloth.get_point_transform(40)
	await step(20)
	assert_almost_eq(cloth.get_point_transform(40), held, Vector3.ONE * 0.0001, "it moved while asleep")
	camera.rotation.y = 0.0
	await step(3)
	assert_false(cloth.is_asleep(), "looking at it did not wake it")


func test_a_cloth_far_off_sleeps_in_plain_view() -> void:
	_camera()
	var cloth := _hang(SimulatedCloth.FAR_M + 10.0)
	await step(_settle_ticks())
	assert_true(cloth.is_asleep(), "a cloth too far to make out is still simulated")
