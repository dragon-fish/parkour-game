extends ParkourTest

# dfgk packages/parkour/test/lines.test.ts: the lines mod's moves on the fixture
# world, installed as the mod installs them (DfLines.install).

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	return w

func _install(records: Array) -> DfLines:
	return DfLines.install(w.character, records)

func _until(move: StringName) -> void:
	var i := 0
	while i < 720 and w.character.moves.current_name != move:
		w.step(1)
		i += 1
	assert_eq(w.character.moves.current_name, move)

func test_arc_length_and_closest_offset_agree_on_a_bent_line_with_unequal_segments() -> void:
	var p := DfLinePath.new({kind = "zipline", points = [Vector3(0, 5, 0), Vector3(0, 5, -2), Vector3(3, 1, -2)]})
	var closest := p.nearest(Vector3(1.5, 3, -4))
	assert_almost_eq(closest, 4.5, 1e-4)
	assert_almost_eq(p.at(closest).position.distance_to(Vector3(1.5, 3, -2)), 0.0, 1e-4)

func test_a_ladder_only_catches_from_the_front_descends_and_steps_out_onto_the_deck() -> void:
	_fresh()
	var c := w.character
	var lines := _install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	w.place(Vector3(0, 0, -4.5))
	w.input.set_move(0, 1)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	w.box(Vector3(0, 2.5, -7), Vector3(5, 5, 6))
	w.place()
	_until(MoveNames.LADDER)
	w.step(40)
	w.input.set_move(0, -1)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.005)
	w.place(Vector3(0, 0, -3.55))
	lines.reset()
	w.input.set_move(0, 1)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 5.0, 0.005)
	assert_lt(c.footing.z, -4.0)

func test_falling_off_a_beam_clears_the_physical_deck_correcting_the_lean_reaches_the_far_side() -> void:
	_fresh()
	var c := w.character
	w.box(Vector3(0, 2, -5), Vector3(0.35, 4, 10))
	w.box(Vector3(0, 2, -12), Vector3(5, 4, 4))
	var lines := _install([{kind = "balance", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)]}])
	w.place(Vector3(0, 4, -1))
	_until(MoveNames.BALANCE)
	_until(MoveNames.FALLING)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.005)
	w.place(Vector3(0, 4, -1))
	lines.reset()
	_until(MoveNames.BALANCE)
	var previous := 0.0
	var i := 0
	while i < 600 and c.moves.current_name == MoveNames.BALANCE:
		var lean: float = c.moves.pose.lean
		var rate := (lean - previous) * 60.0
		w.input.set_move(-4.0 * lean - 2.0 * rate, 1)
		previous = lean
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_almost_eq(c.footing.z, -10.0, 0.005)

func test_a_ledge_lets_the_runner_shuffle_in_both_directions_then_drop_without_reattaching() -> void:
	_fresh()
	var c := w.character
	w.box(Vector3(0, 2, -5), Vector3(1, 4, 10))
	_install([{kind = "ledge", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)], front = Vector3(1, 0, 0)}])
	w.place(Vector3(0, 4, -5))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	w.step(30)
	var forward := c.footing.z
	assert_lt(forward, -5.0)
	w.input.set_move(0, -1)
	w.step(10)
	assert_gt(c.footing.z, forward)
	w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	_until(MoveNames.FALLING)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.005)

func test_ledge_view_switch_turns_in_place_and_keeps_held_travel_then_reads_strafe_in_the_new_facing() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ledge", points = [Vector3(0, 0, 0), Vector3(0, 0, -20)], front = Vector3(1, 0, 0)}])
	w.place(Vector3(0, 0, -5))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	w.step(40)
	assert_eq(c.moves.pose.variant, "outward")
	var eye := c.moves.look_limits
	assert_lte(absf(c.yaw - eye.yaw_centre), eye.yaw_half_span + 1e-5)
	var before := c.footing.z
	c.view_from_outside = true
	w.step(12)
	assert_eq(c.moves.pose.variant, "turn")
	assert_almost_eq(c.footing.z, before, 0.005)
	w.step(35)
	assert_eq(c.moves.pose.variant, "inward")
	assert_gt(c.moves.look_limits.yaw_half_span, eye.yaw_half_span)
	assert_lt(c.footing.z, before)
	w.input.set_move(0, 0)
	w.step(2)
	var at_rest := c.footing.z
	assert_lt(float(c.moves.pose.head.yaw), 0.0)
	w.input.set_move(1, 0)
	w.step(5)
	assert_lt(c.footing.z, at_rest)
	c.view_from_outside = false
	w.step(45)
	assert_gt(c.footing.z, at_rest)
	assert_null(c.moves.pose.head)

func test_a_ladder_ignores_a_forward_jump_releases_along_the_turned_view_and_narrows_the_fan_while_moving() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -0.45), Vector3(0, 9, -0.45)]}])
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.step(50)
	var climbing := c.moves.look_limits.yaw_half_span
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	w.input.release_jump()
	w.input.set_move(0, 0)
	w.step(1)
	assert_gt(c.moves.look_limits.yaw_half_span, climbing)
	w.input.look(-PI / 2.0 / w.config.view.mouse_sensitivity, 0)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	assert_lt(c.velocity.x, 0.0)
	assert_gt(c.velocity.y, 0.0)
	assert_almost_eq(c.velocity.z, 0.0, 0.005)

func test_ledge_release_checks_the_swept_body_and_pushes_horizontally_away_from_the_wall_in_either_view() -> void:
	_fresh()
	var c := w.character
	var lines := _install([{kind = "ledge", points = [Vector3(0, 4, 0), Vector3(0, 4, -12)], front = Vector3(1, 0, 0)}])
	w.box(Vector3(0, 2, -6), Vector3(0.32, 4, 12))
	# Only the middle of the sweep intersects this post. The end position is clear.
	w.box(Vector3(0.5, 5, -3), Vector3(0.1, 2, 1))
	for outside in [false, true]:
		c.view_from_outside = outside
		w.place(Vector3(0, 4, -3))
		lines.reset()
		_until(MoveNames.LEDGE_WALK)
		w.input.press_jump()
		w.step(25)
		assert_eq(c.moves.current_name, MoveNames.LEDGE_WALK)
		assert_almost_eq(c.footing.x, 0.0, 0.005)
		w.input.release_jump()
		w.place(Vector3(0, 4, -8))
		lines.reset()
		_until(MoveNames.LEDGE_WALK)
		w.input.press_jump()
		_until(MoveNames.FALLING)
		assert_almost_eq(c.velocity.y, 0.0, 0.005)
		assert_gt(c.footing.x, 0.9)
		w.input.release_jump()

func test_a_slot_retains_blocking_and_refuses_to_expand_at_an_obstructed_exit_then_lets_the_runner_back_out() -> void:
	_fresh()
	var c := w.character
	var radius := c.body.shape_half_width
	_install([{kind = "ledge", narrowSpace = true, points = [Vector3(0, 0, 0), Vector3(0, 0, -4)], front = Vector3(1, 0, 0)}])
	for side in [-1.0, 1.0]:
		w.box(Vector3(side * 0.8, 1, -3), Vector3(1, 2, 4))
	w.place(Vector3(0, 0, 1))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	assert_lt(c.body.shape_half_width, 0.3)
	w.step(120)
	w.input.press_jump()
	w.input.press_crouch()
	w.step(180)
	assert_eq(c.moves.current_name, MoveNames.LEDGE_WALK)
	assert_almost_eq(c.footing.z, -4.0, 0.005)
	w.input.release_jump()
	w.input.release_crouch()
	w.input.set_move(0, -1)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.z, 0.0, 0.005)
	assert_eq(c.body.shape_half_width, radius)

func test_a_solid_obstruction_across_a_narrow_line_stops_travel_without_ejecting_the_runner() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ledge", narrowSpace = true, points = [Vector3(0, 0, 0), Vector3(0, 0, -5)], front = Vector3(1, 0, 0)}])
	w.box(Vector3(0, 1, -2), Vector3(1, 2, 0.2))
	w.place(Vector3(0, 0, 1))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	w.step(240)
	assert_eq(c.moves.current_name, MoveNames.LEDGE_WALK)
	assert_gt(c.footing.z, -1.9)
	w.input.set_move(0, -1)
	_until(MoveNames.WALKING)
	assert_eq(c.body.shape_half_width, w.config.body.half_width)

## A launch from the bar `side` (1: approached from +Z) after `frames` ticks with
## the mouse moved `look` pixels; the velocity it left with.
func _phase_launch(lines: DfLines, returning: bool) -> Variant:
	var c := w.character
	w.place(Vector3(0, 5, 0.7))
	lines.reset()
	w.input.release_jump()
	w.input.set_move(0, 1)
	c.velocity.z = -6.0
	_until(MoveNames.SWING)
	var previous := 0.0
	for i in 140:
		w.step(1)
		var angle: float = c.moves.pose.swing_angle
		if (previous > 0.9 and angle <= 0.9) if returning else (previous < 0.9 and angle >= 0.9):
			w.input.press_jump()
			w.step(1)
			assert_eq(c.moves.current_name, MoveNames.JUMP)
			assert_lt(c.velocity.z, 0.0)
			return c.velocity
		previous = angle
	fail_test("bar never reached the requested swing phase")
	return null

## dfgk also catches the cable out of a DodgeJump from either side; those two
## cases run once DodgeJump is registered.
