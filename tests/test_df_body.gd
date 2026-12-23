extends ParkourTest

# dfgk packages/parkour/test/body.test.ts: what the body mover has to get right
# for parkour, on both shapes.

const SHAPES := ["box", "cylinder"]

var w: DfWorld

func before_each() -> void:
	w = null

func _run(frames: int, forward: float = 1.0, strafe: float = 0.0) -> void:
	w.input.set_move(strafe, forward)
	w.step(frames)

func _feet() -> Vector3:
	return w.character.body.feet

func _world(shape: String) -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, shape)
	return w

func test_at_rest_the_body_stays_put_on_the_floor() -> void:
	for shape in SHAPES:
		_world(shape)
		w.step(120)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_lt(absf(_feet().y - 0.02), 0.01, shape)
		assert_lt(Vector2(_feet().x, _feet().z).length(), 1e-6, shape)

func test_running_heads_down_minus_z_and_reaches_top_speed() -> void:
	for shape in SHAPES:
		_world(shape)
		_run(600)
		assert_lt(absf(_feet().x), 1e-6, shape)
		assert_almost_eq(w.character.telemetry.speed, w.config.speed.ground_speed, 0.05, shape)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)

## dfgk's simulation-only props are bodies on a layer the character's queries
## do not see: here, a collision layer outside the sweeper's mask.
func test_props_outside_the_query_mask_neither_trap_the_player_nor_hide_what_is_behind_them() -> void:
	for shape in SHAPES:
		_world(shape)
		var prop := w.box(Vector3(0, 1, -3), Vector3(2, 2, 2))
		prop.collision_layer = 2
		w.box(Vector3(0, 2, -6), Vector3(10, 4, 1))
		var probes := w.character.probes
		var start := Vector3(0, 1, 0)
		var end := Vector3(0, 1, -8)
		assert_false(probes.buried(prop.position), shape)
		assert_almost_eq(probes.sphere_cast(0.1, start, end).point.z, -5.5, 0.01, shape)
		assert_almost_eq(w.sweeper.raycast(start, end).point.z, -5.5, 0.01, shape)
		w.place(Vector3(0, 0, -3))
		_run(120)
		assert_almost_eq(_feet().z, -5.5 + w.config.body.half_width, 0.05, shape)

func test_a_wall_stops_the_body_at_its_face() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 2, -6), Vector3(10, 4, 1))
		_run(240)
		assert_lt(absf(_feet().z + (5.5 - w.config.body.half_width)), 0.02, shape)
		assert_lt(w.character.telemetry.speed, 0.01, shape)

func test_a_wall_met_at_an_angle_is_slid_along_not_stuck_to() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 2, -6), Vector3(60, 4, 1))
		w.place(Vector3.ZERO, -0.6)
		_run(240)
		assert_gt(_feet().x, 3.0, shape)
		assert_gt(_feet().z, -5.3, shape)

func test_the_body_stands_at_the_very_edge_of_a_platform() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 1, 10), Vector3(10, 2, 10))
		# Three quarters of the base hanging over the drop.
		w.place(Vector3(0, 2, 5 - w.config.body.half_width / 2.0))
		w.step(60)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_lt(absf(_feet().y - 2.02), 0.01, shape)

func test_walking_off_an_edge_falls_the_whole_height() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 1, 10), Vector3(10, 2, 10))
		w.place(Vector3(0, 2, 7))
		var seen := {}
		w.input.set_move(0, 1)
		for i in 150:
			w.step(1)
			seen[w.character.moves.current_name] = true
		assert_true(seen.has(MoveNames.FALLING), shape)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_between(w.character.telemetry.last_landing_height, 1.95, 2.05, shape)

func test_a_low_step_is_climbed_and_a_tall_one_is_a_wall() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 0.15, -8), Vector3(10, 0.3, 6))
		w.box(Vector3(0, 0.45, -14), Vector3(10, 0.9, 6))
		_run(100)
		assert_lt(_feet().z, -6.0, shape)
		assert_lt(absf(_feet().y - 0.32), 0.01, shape)
		_run(300)
		assert_gt(_feet().z, -10.8, shape)
		assert_lt(absf(_feet().y - 0.32), 0.01, shape)

func test_a_flight_of_real_steps_is_climbed_without_losing_the_floor_or_the_pace() -> void:
	for shape in SHAPES:
		_world(shape)
		# 0.2 m rise by 0.3 m run: treads much shorter than the body is wide.
		for i in 15:
			w.box(Vector3(0, 0.1 * (i + 1), -20.15 - i * 0.3), Vector3(4, 0.2 * (i + 1), 0.3))
		w.box(Vector3(0, 1.5, -28.5), Vector3(4, 3, 8))
		_run(170)
		var airborne := 0
		var slowest := INF
		w.input.set_move(0, 1)
		var i := 0
		while i < 80 and _feet().z > -24.4:
			w.step(1)
			if not w.character.moves.grounded:
				airborne += 1
			if _feet().z < -20 and _feet().z > -24.3:
				slowest = minf(slowest, w.character.telemetry.speed)
			i += 1
		_run(30)
		assert_lt(absf(_feet().y - 3.02), 0.01, shape)
		assert_eq(airborne, 0, shape)
		assert_gt(slowest, 5.0, shape)

func test_a_walkable_slope_is_climbed_on_the_floor_and_one_too_steep_is_not() -> void:
	for shape in SHAPES:
		_world(shape)
		w.ramp(-8, 30)
		var airborne := 0
		w.input.set_move(0, 1)
		for i in 200:
			w.step(1)
			if not w.character.moves.grounded:
				airborne += 1
		assert_gt(_feet().y, 2.0, shape)
		assert_eq(airborne, 0, shape)
		_world(shape)
		w.ramp(-8, 60)
		_run(240)
		assert_lt(_feet().y, 0.8, shape)

func test_crossing_a_slope_at_an_angle_keeps_the_heading_and_backing_up_retraces_it() -> void:
	for shape in SHAPES:
		_world(shape)
		w.ramp(-8, 30, 30, 80)
		w.place(Vector3(0, 0, -5), 0.45)
		var facing := w.character.forward
		var off_line := func() -> float: return _feet().x * -facing.z + (_feet().z + 5) * facing.x
		_run(150)
		assert_gt(_feet().y, 2.0, shape)
		assert_lt(absf(off_line.call()), 0.02, shape)
		_run(260, -1)
		assert_lt(_feet().y, 0.05, shape)
		assert_lt(absf(off_line.call()), 0.02, shape)

func test_climbing_is_slower_than_the_flat_and_descending_is_not() -> void:
	for shape in SHAPES:
		_world(shape)
		w.ramp(-60, 25, 60, 20)
		_run(420)
		var flat := w.character.telemetry.speed
		w.input.set_move(0, 1)
		var i := 0
		while i < 400 and _feet().y < 12:
			w.step(1)
			i += 1
		var climbing := w.character.telemetry.speed
		assert_lt(climbing, flat - 0.3, shape)
		_run(240, -1)
		_run(1, 0)
		assert_gt(_feet().y, 1.0, shape)

func test_a_jump_rises_to_the_height_its_take_off_speed_buys_and_lands() -> void:
	for shape in SHAPES:
		_world(shape)
		w.step(10)
		w.input.press_jump()
		var apex := 0.0
		for i in 120:
			w.step(1)
			apex = maxf(apex, _feet().y)
		var expected := w.config.jump.base_jump_z ** 2 / (2.0 * w.config.air.gravity)
		assert_lt(absf(apex - expected), 0.1, shape)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)

func test_hopping_does_not_outrun_running() -> void:
	for shape in SHAPES:
		_world(shape)
		_run(180)
		var running := w.character.telemetry.speed
		_world(shape)
		w.input.set_move(0, 1)
		for i in 180:
			if w.character.moves.grounded:
				w.input.press_jump()
			w.step(1)
			w.input.set_move(0, 1)
		var i := 0
		while i < 60 and not w.character.moves.grounded:
			w.step(1)
			i += 1
		assert_lt(w.character.telemetry.speed, running, shape)

func test_a_fall_past_the_hard_landing_height_holds_the_body_then_lets_go() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 3, 10), Vector3(10, 6, 10))
		w.place(Vector3(0, 6, 6))
		w.input.set_move(0, 1)
		var i := 0
		while i < 300 and w.character.moves.current_name != MoveNames.LANDING:
			w.step(1)
			i += 1
		assert_eq(w.character.moves.current_name, MoveNames.LANDING, shape)
		w.step(ceili((w.config.move(DfLandingMoveConfig) as DfLandingMoveConfig).lockout_time * 60) + 2)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)

func test_a_ledge_is_climbed_onto_on_a_jump_and_only_on_a_jump() -> void:
	for shape in SHAPES:
		_world(shape)
		# Top at 1.8 m, face at z = -6.
		w.box(Vector3(0, 0.9, -26), Vector3(6, 1.8, 40))
		_run(200)
		# Running into it does nothing but stop the body.
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_lt(_feet().y, 0.1, shape)

		w.input.press_jump()
		_run(180)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_lt(absf(_feet().y - 1.8), 0.03, shape)
		assert_lt(_feet().z, -6.3, shape)

func test_a_ledge_out_of_reach_is_not_taken() -> void:
	for shape in SHAPES:
		_world(shape)
		w.box(Vector3(0, 4, -8), Vector3(6, 8, 4))
		_run(200)
		w.input.press_jump()
		_run(240)
		assert_lt(_feet().y, 0.1, shape)

func test_a_wall_too_tall_for_the_jump_alone_is_run_up_once_and_its_ledge_taken() -> void:
	for shape in SHAPES:
		_world(shape)
		# 3.8 m: past the jump's apex plus the reach.
		w.box(Vector3(0, 1.9, -26), Vector3(6, 3.8, 40))
		_run(200)
		w.input.press_jump()
		var seen: Array[StringName] = []
		w.input.set_move(0, 1)
		for i in 240:
			w.step(1)
			if seen.is_empty() or seen[seen.size() - 1] != w.character.moves.current_name:
				seen.append(w.character.moves.current_name)
		assert_eq(seen.count(MoveNames.WALL_CLIMB), 1, "%s: %s" % [shape, seen])
		assert_gt(seen.find(MoveNames.GRAB), seen.find(MoveNames.WALL_CLIMB), "%s: %s" % [shape, seen])
		assert_lt(absf(_feet().y - 3.8), 0.03, shape)

func test_a_thin_wall_is_climbed_onto_and_stood_on() -> void:
	for shape in SHAPES:
		_world(shape)
		# 2.5 m tall, 0.8 m thick, face at z = -6. DO NOT make it thinner: a run-up
		# goes over a narrower one without standing on it.
		w.box(Vector3(0, 1.25, -6.4), Vector3(8, 2.5, 0.8))
		_run(200)
		w.input.press_jump()
		w.input.set_move(0, 1)
		var i := 0
		while i < 300 and not (w.character.moves.current_name == MoveNames.WALKING and _feet().y > 2):
			w.step(1)
			i += 1
		w.input.set_move(0, 0)
		w.step(30)
		assert_eq(w.character.moves.current_name, MoveNames.WALKING, shape)
		assert_lt(absf(_feet().y - 2.5), 0.03, shape)

func test_running_down_a_flight_of_stairs_never_leaves_the_floor() -> void:
	for shape in SHAPES:
		# Several run-ups, so the base's rim meets the step edges at different places.
		for start in [-14.0, -14.03, -14.07, -15.5, -17.0, -20.0]:
			_world(shape)
			for i in 15:
				w.box(Vector3(0, 0.1 * (i + 1), -8 - i * 0.3 - 0.15), Vector3(4, 0.2 * (i + 1), 0.3))
			w.box(Vector3(0, 1.5, -22.5), Vector3(4, 3, 20))
			w.place(Vector3(0, 3, start), PI)
			w.input.set_move(0, 1)
			var airborne := 0
			var i := 0
			while i < 400 and _feet().z < -7:
				w.step(1)
				if not w.character.grounded:
					airborne += 1
				i += 1
			assert_eq(airborne, 0, "%s from %s" % [shape, start])
			assert_lt(_feet().y, 0.05, "%s from %s" % [shape, start])

func test_stairs_are_climbed_from_a_standstill_against_a_riser_wherever_the_body_stopped() -> void:
	for shape in SHAPES:
		for stop in [42, 47, 52, 58, 63, 68]:
			_world(shape)
			for i in 15:
				w.box(Vector3(0, 0.1 * (i + 1), -8 - i * 0.3 - 0.15), Vector3(4, 0.2 * (i + 1), 0.3))
			w.box(Vector3(0, 1.5, -22.5), Vector3(4, 3, 20))
			w.place(Vector3(0, 0, -6))
			# Part-way up, let go, and come to rest; then set off again from no speed.
			_run(stop)
			w.input.set_move(0, 0)
			w.step(90)
			assert_lt(_feet().y, 2.5, "%s stop %d" % [shape, stop])
			_run(240)
			assert_gt(_feet().y, 2.9, "%s stop %d" % [shape, stop])

func test_a_jump_taken_running_up_a_slope_lands_on_the_slope() -> void:
	for shape in SHAPES:
		_world(shape)
		w.ramp(-6, 30, 40, 6, 0)
		_run(110)
		var before := w.character.horizontal_speed
		w.input.press_jump()
		var airborne := 0
		for i in 90:
			w.step(1)
			if not w.character.grounded:
				airborne += 1
		# The flight ends where the arc meets the slope, well before a jump on the flat would.
		assert_lt(airborne, 30, shape)
		assert_gt(w.character.horizontal_speed, before / 2.0, shape)

func test_a_round_pillar_is_walked_around() -> void:
	for shape in SHAPES:
		_world(shape)
		w.pillar(0.9, -6, 1, 4)
		_run(300)
		assert_lt(_feet().z, -8.0, shape)

func test_a_moving_floor_carries_the_body_and_its_eye_and_a_jump_keeps_its_velocity() -> void:
	for velocity: Vector3 in [Vector3(3, 0, 0), Vector3(0, 8, 0), Vector3(0, -8, 0), Vector3(2, 4, 0)]:
		var world := DfWorld.make(self, "cylinder")
		var car := world.box(Vector3(0, 99.5, 0), Vector3(4, 1, 4))
		world.place(Vector3(0, 100, 0))
		world.step(10)
		var c := world.character
		var view := DfViewRig.new(c)
		view.tick(DfWorld.TICK)
		var stood := c.footing - car.position
		var eye := view.eye(1.0) - car.position
		for i in 60:
			car.position += velocity * DfWorld.TICK
			car.force_update_transform()
			world.step(1)
			view.tick(DfWorld.TICK)
		assert_true(c.grounded)
		assert_almost_eq(c.footing - car.position, stood, Vector3.ONE * 0.01)
		for alpha: float in [0.0, 1.0]:
			assert_almost_eq(view.eye(alpha) - car.position, eye, Vector3.ONE * 0.01)
		car.position += velocity * DfWorld.TICK
		car.force_update_transform()
		world.input.press_jump()
		world.step(1)
		assert_almost_eq(c.velocity.x, velocity.x, 0.05)
		DfWorld.drop(world)

## A duct along Z whose floor, walls and roof are ONE body of triangles, as an ME
## level's meshes are: 1.57 m high inside, its walls at x = +-0.8.
func _one_mesh_duct() -> void:
	var faces := PackedVector3Array()
	for slab: Array in [
		[Vector3(0, 1.0, 0), Vector3(2.0, 0.1, 30)], [Vector3(0, 2.72, 0), Vector3(2.0, 0.1, 30)],
		[Vector3(0.85, 1.85, 0), Vector3(0.1, 1.8, 30)], [Vector3(-0.85, 1.85, 0), Vector3(0.1, 1.8, 30)],
	]:
		var mesh := BoxMesh.new()
		mesh.size = slab[1]
		for v in mesh.get_faces():
			faces.append(v + slab[0])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.add_child(collision)
	w.add_child(body)

func test_a_duct_of_one_mesh_is_crouched_along_against_its_wall_without_falling_or_standing_up() -> void:
	for side in [1.0, -1.0]:
		DfWorld.drop(w)
		_world("cylinder")
		_one_mesh_duct()
		var c := w.character
		w.input.press_crouch()
		c.posture.set_height(w.config.body.crouch_height)
		w.place(Vector3(side * 0.38, 1.07, 10))
		c.posture.set_height(w.config.body.crouch_height)
		c.moves.start(MoveNames.CROUCH)
		w.input.set_move(side, 1)
		for i in 180:
			w.step(1)
			if c.moves.current_name != MoveNames.CROUCH:
				break
		assert_eq(c.moves.current_name, MoveNames.CROUCH)
		assert_almost_eq(_feet().y, 1.05, 0.05)
		assert_lt(_feet().z, 8.5)
		# Let go of the key: there is no room to stand, so it stays down.
		w.input.release_crouch()
		w.step(60)
		assert_eq(c.moves.current_name, MoveNames.CROUCH)
		assert_almost_eq(c.body.shape_height, w.config.body.crouch_height, 1e-3)

## A sloped skirt meeting a vertical wall. Its top is covered by the wall.
func _bevel(y: float) -> StaticBody3D:
	var block := w.box(Vector3(0, y + 1.4, -2.15), Vector3(4, 2.48, 0.2))
	var bevel := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for x in [-2.0, 2.0]:
		for p in [Vector2(0, -2), Vector2(0.16, -2.05), Vector2(0.16, -2.2), Vector2(0, -2.2)]:
			points.append(Vector3(x, y + p.x, p.y) - block.position)
	bevel.points = points
	var shape := CollisionShape3D.new()
	shape.shape = bevel
	block.add_child(shape)
	return block

func test_pushing_against_a_bevel_keeps_the_floor_under_the_sole() -> void:
	for shape in SHAPES:
		_world(shape)
		var wall := _bevel(0.0)
		w.place(Vector3(0, 0, -1.55), PI / 2.0)
		w.input.set_move(1.0, 0.0)
		for frame in 60:
			w.step(1)
			var body := w.character.body
			if not body.on_floor or body.floor_hit.body == wall:
				fail_test("%s lost the flat floor at %s" % [shape, _feet()])
				return
		assert_almost_eq(_feet().y, w.character.body.floor_gap, 0.001, shape)

func test_backing_away_from_a_bevel_steps_down_without_a_grab() -> void:
	for shape in SHAPES:
		_world(shape)
		_bevel(0.0)
		w.place(Vector3(0, 0.135, -1.646))
		w.input.set_move(0, -1)
		for frame in 15:
			w.step(1)
			if w.character.moves.current_name != MoveNames.WALKING:
				fail_test("%s entered %s" % [shape, w.character.moves.current_name])
				return
		assert_gt(_feet().z, -1.3)

func test_a_bevel_above_a_drop_cannot_support_the_body() -> void:
	for shape in SHAPES:
		_world(shape)
		_bevel(3.0)
		var body := w.character.body
		body.position = Vector3(0.0, 3.0 + body.shape_height * 0.5 + 0.16, -1.646)
		var start := body.position
		assert_false(body.probe_floor(true), shape)
		assert_eq(body.position, start, shape)

func test_a_floor_probe_cannot_slide_onto_a_platform_beyond_the_footprint() -> void:
	for shape in SHAPES:
		_world(shape)
		# The foot of a 60 degree incline over a drop, with a shelf
		# 25 cm below the feet but 5 cm beyond the back of the sole.
		var angle := deg_to_rad(60.0)
		var ramp_center := Vector3(0, 3, -2) + Basis(Vector3.RIGHT, angle) * Vector3(0, -0.25, -1)
		w.box(ramp_center, Vector3(4, 0.5, 2), angle)
		w.box(Vector3(0, 2.5, -0.66), Vector3(4, 0.5, 1))
		var body := w.character.body
		body.position = Vector3(0, 3.0 + body.shape_height * 0.5 + body.floor_gap, -1.61)
		var start := body.position
		assert_false(body.probe_floor(true), shape)
		assert_eq(body.position, start, shape)

## A deck 4 m up with a slot `wide` across x = 0 in it, 3 m long, and the ground under it.
func _slot(shape: String, wide: float) -> void:
	_world(shape)
	for side in [-1.0, 1.0]:
		w.box(Vector3(side * (wide / 2.0 + 2.0), 3.9, 0), Vector3(4, 0.2, 3))
		w.box(Vector3(0, 3.9, side * 6.5), Vector3(wide + 8.0, 0.2, 10))

func test_a_gap_mes_body_falls_into_is_fallen_into_and_the_width_comes_back_below() -> void:
	for shape in SHAPES:
		var full: float = DfBodyConfig.new().half_width
		# Standing in the middle and to a side of it, crouched, dropped onto it from a
		# height, and walked onto along it and across it.
		for way in ["middle", "aside", "crouched", "dropped", "along", "across"]:
			_slot(shape, 0.75)
			var what := "%s %s" % [shape, way]
			w.input.set_move(0, 0)
			match way:
				"aside": w.place(Vector3(0.18, 4, 0))
				"dropped": w.place(Vector3(0.05, 5, 0))
				"along":
					w.place(Vector3(0, 4, 1.9))
					w.input.set_move(0, 0.3)
				"across":
					w.place(Vector3(0.9, 4, 0), PI / 2.0)
					w.input.set_move(0, 0.3)
				_: w.place(Vector3(0, 4, 0))
			if way == "crouched":
				w.input.press_crouch()
			for i in 240:
				w.step(1)
				# The far side may be caught on the way: let go of it.
				if w.character.moves.current_name == MoveNames.GRAB:
					w.input.press_crouch()
				if w.character.grounded and _feet().y < 0.1:
					break
			w.input.release_crouch()
			w.input.set_move(0, 0)
			w.step(30)
			assert_almost_eq(_feet().y, 0.02, 0.01, what)
			assert_almost_eq(w.character.body.shape_half_width, full, 1e-4, what)

func test_a_gap_is_run_over() -> void:
	for shape in SHAPES:
		_slot(shape, 0.7)
		w.place(Vector3(2.5, 4, 0), PI / 2.0)
		w.character.velocity = Vector3(-6, 0, 0)
		_run(45)
		assert_lt(_feet().x, -1.0, shape)
		assert_almost_eq(_feet().y, 4.02, 0.01, shape)

func test_only_a_gap_slims_the_body_not_a_cliff_nor_a_slot_too_narrow_for_me() -> void:
	for shape in SHAPES:
		var full: float = DfBodyConfig.new().half_width
		# On the edge of a deck, straight and in the crook of two, with the centre
		# out past it; and over a slot 0.5 wide.
		for turn in [0.0, 0.2, 0.39]:
			for out in [0.05, 0.15, 0.25, 0.35]:
				_world(shape)
				w.box(Vector3(0, 3.9, 0), Vector3(4, 0.2, 4), 0.0, turn)
				var off := Vector3.RIGHT.rotated(Vector3.UP, turn)
				w.place(off * (2.0 + out) + Vector3.UP * 4.0)
				w.step(30)
				assert_almost_eq(_feet().y, 4.02, 0.01, "%s cliff %.2f %.2f" % [shape, turn, out])
				assert_almost_eq(w.character.body.shape_half_width, full, 1e-4)
				# A second deck past the first one's side: the crook is where they meet.
				var along := Vector3.BACK.rotated(Vector3.UP, turn)
				w.box(off * 4.0 + along * 2.0 + Vector3.UP * 3.9, Vector3(4, 0.2, 4), 0.0, turn)
				var corner := off * 2.0
				w.place(corner + (off - along) * out + Vector3.UP * 4.0)
				w.step(30)
				assert_almost_eq(_feet().y, 4.02, 0.01, "%s crook %.2f %.2f" % [shape, turn, out])
		_slot(shape, 0.5)
		w.place(Vector3(0, 4, 0))
		w.step(60)
		assert_almost_eq(_feet().y, 4.02, 0.01, shape)
		assert_almost_eq(w.character.body.shape_half_width, full, 1e-4, shape)

func test_a_slimmed_body_does_not_grow_into_the_walls_it_is_between() -> void:
	for shape in SHAPES:
		_world(shape)
		for side in [-1.0, 1.0]:
			w.box(Vector3(side * 2.375, 2.0, 0), Vector3(4, 4, 3))
		w.place(Vector3(0, 4, 0))
		w.step(120)
		assert_almost_eq(_feet().y, 0.02, 0.01, shape)
		assert_lt(w.character.body.shape_half_width, 0.375, shape)
		assert_false(w.character.body.overlaps_at(w.character.body.position), shape)
		w.input.set_move(0, 1)
		w.step(120)
		assert_lt(_feet().z, -2.0, shape)
		assert_almost_eq(w.character.body.shape_half_width, w.config.body.half_width, 1e-4, shape)
