extends ParkourTest

# dfgk packages/parkour/test/terrain-probe.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _world() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self)
	return w

func test_a_platform_ahead_is_read_for_distance_height_and_depth() -> void:
	_world()
	w.box(Vector3(0, 0.6, -3), Vector3(6, 1.2, 1.0))
	w.step(2)
	var obstacle := w.character.telemetry.terrain.obstacle
	assert_not_null(obstacle)
	assert_lt(absf(obstacle.distance - 2.5), 0.01)
	assert_lt(absf(obstacle.height - 1.2), 0.01)
	assert_lt(absf(obstacle.depth - 1.0), 0.02)
	assert_false(obstacle.depth_open)
	assert_true(obstacle.standable)

func test_open_ground_has_no_obstacle_and_a_wall_too_tall_has_no_top() -> void:
	_world()
	w.step(2)
	assert_null(w.character.telemetry.terrain.obstacle)
	w.box(Vector3(0, 3, -2.5), Vector3(6, 6, 1))
	w.step(2)
	assert_null(w.character.telemetry.terrain.obstacle)
	assert_lt(absf(w.character.telemetry.terrain.wall_distance - 2.0), 0.01)

func test_a_thin_wall_is_read_to_the_centimetre_and_a_top_under_a_low_ceiling_is_not_standable() -> void:
	_world()
	w.box(Vector3(0, 0.5, -2), Vector3(6, 1.0, 0.3))
	w.step(2)
	var thin := w.character.telemetry.terrain.obstacle
	assert_lt(absf(thin.depth - 0.3), 0.02)
	assert_true(thin.standable)
	_world()
	w.box(Vector3(0, 0.5, -3), Vector3(6, 1.0, 2))
	w.box(Vector3(0, 2.0, -3), Vector3(6, 0.2, 2))
	w.step(2)
	var under := w.character.telemetry.terrain.obstacle
	assert_lt(absf(under.height - 1.0), 0.01)
	assert_false(under.standable)
