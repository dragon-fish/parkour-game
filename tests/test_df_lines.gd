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

func test_a_beam_left_leaning_all_the_way_throws_the_body_off_and_a_correction_in_time_saves_it() -> void:
	for corrected: bool in [false, true]:
		_fresh()
		var c := w.character
		w.box(Vector3(0, 2, -5), Vector3(0.35, 4, 10))
		_install([{kind = "balance", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)]}])
		w.place(Vector3(0, 4, -1))
		w.input.set_move(0, 1)
		_until(MoveNames.BALANCE)
		w.input.set_move(0, 0)
		var full := DfFootLineMove.FALL_LEAN - 1e-4
		var i := 0
		while i < 600 and absf(c.moves.pose.lean) < full:
			w.step(1)
			i += 1
		w.step(12)
		assert_eq(c.moves.current_name, MoveNames.BALANCE)
		w.input.set_move(-signf(c.moves.pose.lean) if corrected else 0.0, 0)
		w.step(20)
		w.input.set_move(0, 0)
		if corrected:
			assert_eq(c.moves.current_name, MoveNames.BALANCE)
			assert_lt(absf(c.moves.pose.lean), full)
		else:
			w.step(60)
			assert_ne(c.moves.current_name, MoveNames.BALANCE)

func test_the_view_on_a_beam_does_not_turn_round_to_the_back() -> void:
	for turn: float in [-1.0, 1.0]:
		_fresh()
		var c := w.character
		w.box(Vector3(0, 2, -5), Vector3(0.35, 4, 10))
		_install([{kind = "balance", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)]}])
		w.place(Vector3(0, 4, -1))
		w.input.set_move(0, 1)
		_until(MoveNames.BALANCE)
		w.input.set_move(0, 0)
		for i in 30:
			w.input.look(turn * 200.0, 0.0)
			w.step(1)
		assert_eq(c.moves.current_name, MoveNames.BALANCE)
		assert_gt(absf(c.yaw), PI / 4.0)
		assert_lt(absf(c.yaw), PI / 2.0)

func test_the_keys_on_a_beam_are_the_beams_whatever_is_looked_at() -> void:
	for look: int in [0, 60, 80, -80]:
		_fresh()
		var c := w.character
		w.box(Vector3(0, 2, -5), Vector3(0.35, 4, 10))
		_install([{kind = "balance", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)]}])
		w.place(Vector3(0, 4, -3))
		w.input.set_move(0, 1)
		_until(MoveNames.BALANCE)
		w.input.set_move(0, 0)
		w.step(1)
		c.yaw = deg_to_rad(look)
		var z: float = c.footing.z
		w.input.set_move(1, 0)
		w.step(15)
		assert_gt(c.moves.pose.lean, 0.02, "view %d" % look)
		assert_almost_eq(c.footing.z, z, 0.01, "view %d" % look)
		w.input.set_move(0, 1)
		w.step(15)
		assert_gt(z - c.footing.z, 0.3, "view %d" % look)

func test_crouch_steps_off_a_beam_only_to_a_side_the_view_is_turned_to() -> void:
	# Degrees left of the beam, and the side it is left by: 1 right, -1 left, 0 stays.
	for look: Vector2i in [Vector2i(0, 0), Vector2i(20, 0), Vector2i(-20, 0), Vector2i(-80, 1), Vector2i(80, -1)]:
		_fresh()
		var c := w.character
		w.box(Vector3(0, 2, -5), Vector3(0.35, 4, 10))
		_install([{kind = "balance", points = [Vector3(0, 4, 0), Vector3(0, 4, -10)]}])
		w.place(Vector3(0, 4, -1))
		w.input.set_move(0, 1)
		_until(MoveNames.BALANCE)
		w.input.set_move(0, 0)
		w.step(5)
		c.yaw = deg_to_rad(look.x)
		w.input.press_crouch()
		w.step(1)
		w.input.release_crouch()
		w.step(20)
		if look.y == 0:
			assert_eq(c.moves.current_name, MoveNames.BALANCE, "view %d" % look.x)
		else:
			assert_ne(c.moves.current_name, MoveNames.BALANCE, "view %d" % look.x)
			assert_gt(c.footing.x * look.y, 0.5, "view %d" % look.x)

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

func test_a_jump_into_the_swing_carries_over_a_gap_on_a_timed_release() -> void:
	_fresh()
	var c := w.character
	w.box(Vector3(0, 2, -4), Vector3(6, 4, 12))
	w.box(Vector3(0, 2, -20), Vector3(6, 4, 8))
	_install([{kind = "swing", points = [Vector3(-1, 7, -12.2), Vector3(1, 7, -12.2)]}])
	w.place(Vector3(0, 4, 0))
	w.input.set_move(0, 1)
	var i := 0
	while i < 180 and c.footing.z > -9.0:
		w.step(1)
		i += 1
	w.input.press_jump()
	_until(MoveNames.SWING)
	w.input.release_jump()
	w.step(19)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	_until(MoveNames.WALKING)
	assert_lt(c.footing.z, -16.0)
	assert_almost_eq(c.footing.y, 4.0, 0.005)

func test_a_zipline_accelerates_through_a_bend_and_releases_along_the_last_segment() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "zipline", points = [Vector3(0, 10, 0), Vector3(0, 8, -5), Vector3(3, 5, -18)]}])
	w.place(Vector3(0, 8, 0))
	w.input.set_move(0, 1)
	_until(MoveNames.ZIPLINE)
	w.step(30)
	var speed := c.velocity.length()
	var start_heading := c.moves.look_limits.yaw_centre
	w.input.look(3000, 3000)
	w.step(1)
	assert_almost_eq(c.pitch, c.moves.look_limits.pitch_min, 0.005)
	assert_almost_eq(absf(c.yaw - start_heading), c.moves.look_limits.yaw_half_span, 0.005)
	w.step(50)
	assert_gt(absf(c.moves.look_limits.yaw_centre - start_heading), 0.005)
	_until(MoveNames.FALLING)
	assert_gt(c.velocity.length(), speed)
	assert_gt(c.velocity.x, 0.0)
	assert_lt(c.velocity.y, 0.0)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.FALLING)

func test_releasing_a_cable_inside_its_reach_cannot_reattach_until_a_fresh_attempt() -> void:
	_fresh()
	var c := w.character
	var lines := _install([{kind = "zipline", points = [Vector3(0, 10, 0), Vector3(0, 8, -10)]}])
	w.place(Vector3(0, 8, 0))
	w.input.set_move(0, 1)
	_until(MoveNames.ZIPLINE)
	w.step(12)
	w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	w.step(2)
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	w.place(Vector3(0, 8, 0))
	lines.reset()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.ZIPLINE)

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

## A steel ladder: its rails go on 0.97 m over the deck it leads to. The feet go
## to the deck and no higher.
func test_a_ladder_higher_than_its_deck_is_left_onto_the_deck_and_not_over_the_top() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	w.box(Vector3(0, 2.015, -7), Vector3(5, 4.03, 6))
	for x: float in [-0.35, 0.35]:
		w.box(Vector3(x, 4.5, -4), Vector3(0.05, 1.0, 0.05))
	w.place(Vector3(0, 0, -3.55))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	var highest := -INF
	var seen := []
	var topped := -1
	var left := 0
	for i in 400:
		w.step(1)
		left = i
		if topped < 0 and c.moves.pose.variant == "exit":
			topped = i
			assert_eq(c.moves.cue, DfCue.Kind.HELD, "carried without a sign of it")
		highest = maxf(highest, c.footing.y)
		if seen.is_empty() or seen[-1] != c.moves.current_name:
			seen.append(c.moves.current_name)
		if c.moves.current_name == MoveNames.WALKING:
			break
	assert_eq(seen, [MoveNames.LADDER, MoveNames.WALKING])
	assert_lt(c.footing.z, -4.0)
	assert_almost_eq(highest, 4.03, 0.05)
	assert_gt(topped, 0)
	assert_gt(left - topped, 45, "the top of a ladder costs no time")

## A pipe up a wall that goes on over it: the hands stop at its end, and so does
## the climbing.
func test_a_pipe_that_ends_against_a_wall_stops_the_body_there_hanging_still() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	w.box(Vector3(0, 6, -7.1), Vector3(5, 12, 6))
	w.place(Vector3(0, 0, -3.55))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.step(300)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	assert_eq(c.moves.pose.variant, "idle")
	assert_almost_eq(c.velocity.length(), 0.0, 1e-4)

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

func test_balance_and_zipline_discard_jump_without_arming_one_on_the_next_move() -> void:
	for kind in ["balance", "zipline"]:
		_fresh()
		var c := w.character
		var zip: bool = kind == "zipline"
		var y := 7.0 if zip else 0.0
		_install([{kind = kind, points = [Vector3(0, y, 0), Vector3(0, y - (2.0 if zip else 0.0), -12)]}])
		w.place(Vector3(0, 5.0 if zip else 0.0, -1))
		w.input.set_move(0, 1)
		var move_name := MoveNames.ZIPLINE if zip else MoveNames.BALANCE
		_until(move_name)
		w.step(10)
		w.input.press_jump()
		w.step(1)
		assert_eq(c.moves.current_name, move_name)
		assert_false(c.consume_buffered_jump())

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
func _swing_launch(lines: DfLines, side: float, frames: int, look: float) -> Vector3:
	var c := w.character
	w.place(Vector3(0, 5, side * 0.7), 0.0 if side == 1.0 else PI)
	lines.reset()
	w.input.release_jump()
	w.input.set_move(0, 1)
	c.velocity = Vector3(0, 0, -side * 6.0)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.SWING)
	w.input.look(look, -look)
	w.step(frames)
	var limits := c.moves.look_limits
	assert_lte(absf(c.yaw - (0.0 if side == 1.0 else PI)), limits.yaw_half_span + 1e-5)
	assert_lte(c.pitch, limits.pitch_max)
	var angle: float = c.moves.pose.swing_angle
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	assert_gt(-side * c.velocity.z, 0.0)
	var lines_cfg := c.config.move(DfLineMoveConfig) as DfLineMoveConfig
	assert_almost_eq(atan2(c.velocity.y, Vector2(c.velocity.x, c.velocity.z).length()), deg_to_rad(lines_cfg.swing_exit_angle), 0.005)
	assert_almost_eq(c.velocity.length(), lines_cfg.swing_exit_speed, 0.005)
	assert_almost_eq(Vector2(c.velocity.x, c.velocity.z).angle_to(Vector2(c.forward.x, c.forward.z)), 0.0, 0.01)
	return c.velocity

func test_swing_chooses_the_approach_side_clamps_free_look_and_launches_where_the_player_looks_whatever_the_arc() -> void:
	_fresh()
	var lines := _install([{kind = "swing", points = [Vector3(-2, 7, 0), Vector3(2, 7, 0)]}])
	var early := _swing_launch(lines, 1.0, 20, 0.0)
	var turned := _swing_launch(lines, 1.0, 20, 3000.0)
	assert_gt(turned.x, 1.0)
	var reverse := _swing_launch(lines, -1.0, 20, 0.0)
	assert_almost_eq(reverse.z, -early.z, 0.005)
	var late := _swing_launch(lines, 1.0, 30, 0.0)
	assert_almost_eq(late.distance_to(early), 0.0, 0.005)

func test_a_swing_ignores_a_passing_runner_a_retreat_and_a_backwards_approach() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "swing", points = [Vector3(-2, 7, 0), Vector3(2, 7, 0)]}])
	for case: Array in [[0.0, 5.0, 0.0], [0.0, 0.0, 5.0], [PI, 0.0, -5.0]]:
		w.place(Vector3(0, 5, 0.6), case[0])
		c.velocity = Vector3(case[1], 0, case[2])
		w.step(1)
		assert_ne(c.moves.current_name, MoveNames.SWING)

func test_turn_waits_for_the_bottom_holds_the_grip_and_ignores_look_and_jump_until_the_reversal_is_complete() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "swing", points = [Vector3(-2, 7, 0), Vector3(2, 7, 0)]}])
	w.place(Vector3(0, 5, 0.7))
	w.input.set_move(0, 1)
	c.velocity.z = -6.0
	_until(MoveNames.SWING)
	w.step(26)
	w.input.press_turn()
	w.step(1)
	assert_true(is_nan(c.moves.pose.swing_turn))
	var i := 0
	while i < 100 and is_nan(c.moves.pose.swing_turn):
		w.step(1)
		i += 1
	assert_false(is_nan(c.moves.pose.swing_turn))
	var at := c.footing
	assert_almost_eq(at.z, 0.0, 0.005)
	i = 0
	while i < 100 and not is_nan(c.moves.pose.swing_turn):
		w.input.look(300, 300)
		w.input.press_jump()
		w.step(1)
		assert_eq(c.moves.current_name, MoveNames.SWING)
		assert_almost_eq(c.pitch, 0.0, 0.005)
		assert_almost_eq(c.footing.distance_to(at), 0.0, 0.005)
		i += 1
	assert_almost_eq(c.forward.z, 1.0, 0.005)
	w.input.release_jump()
	w.step(40)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	assert_gt(c.velocity.z, 0.0)

## dfgk also catches the cable out of a DodgeJump from either side; those two
## cases run once DodgeJump is registered.
func test_a_cable_admits_a_vertical_jump_and_dodge_from_the_middle_by_facing_not_approach_velocity() -> void:
	_fresh()
	var c := w.character
	var lines := _install([{kind = "zipline", points = [Vector3(0, 6, 8), Vector3(0, 3, 0), Vector3(0, 1, -8)]}])
	var cases: Array = [[0.0, 0.0]]
	if c.moves.has(MoveNames.DODGE_JUMP):
		cases.append_array([[-1.4, 1.0], [1.4, -1.0]])
	for case: Array in cases:
		var strafe: float = case[1]
		w.place(Vector3(case[0], 0, 0))
		lines.reset()
		w.input.set_move(strafe, 0)
		w.input.press_jump()
		w.step(1)
		w.input.release_jump()
		assert_eq(c.moves.current_name, MoveNames.DODGE_JUMP if strafe != 0.0 else MoveNames.JUMP)
		_until(MoveNames.ZIPLINE)
		assert_lt(absf((c.moves.pose.anchor as Vector3).z), 1.0)
	w.place(Vector3(0, 1, 0), PI)
	lines.reset()
	w.input.set_move(0, -1)
	c.velocity.z = -5.0
	w.step(1)
	assert_ne(c.moves.current_name, MoveNames.ZIPLINE)

func test_a_wall_run_catches_a_pipe_it_passes_without_turning_to_it() -> void:
	_fresh()
	w.box(Vector3(1.0, 3, 0), Vector3(1, 6, 60))
	_install([{kind = "ladder", points = [Vector3(0.35, 0.3, -14), Vector3(0.35, 5.8, -14)], front = Vector3(-1, 0, 0)}])
	w.input.set_move(0, 1)
	var c := w.character
	while c.footing.z > -10.0:
		w.step(1)
	w.input.press_jump()
	_until(MoveNames.WALL_RUN)
	_until(MoveNames.LADDER)

## ME's pipes stand up to half a metre off their wall: a body running on the wall
## has its middle behind their line, and its view well out from the wall.
func test_a_wall_run_catches_a_pipe_that_stands_out_past_it_with_the_view_let_out() -> void:
	for out: float in [0.0, 20.0, 40.0]:
		_fresh()
		w.box(Vector3(1.0, 3, 0), Vector3(1, 6, 60))
		_install([{kind = "ladder", points = [Vector3(-0.01, 0.3, -15), Vector3(-0.01, 5.8, -15)], front = Vector3(-1, 0, 0)}])
		w.input.set_move(0, 1)
		var c := w.character
		while c.footing.z > -10.0:
			w.step(1)
		w.input.press_jump()
		_until(MoveNames.WALL_RUN)
		c.yaw = deg_to_rad(out)
		for i in 60:
			w.step(1)
			if c.moves.current_name == MoveNames.LADDER:
				break
		assert_eq(c.moves.current_name, MoveNames.LADDER, "view %d degrees out" % out)

func test_a_jump_off_the_wall_is_not_taken_back_by_a_pipe_beside_it() -> void:
	_fresh()
	_install([{kind = "ladder", points = [Vector3(0, 0.3, 0), Vector3(0, 7, 0)], front = Vector3(-1, 0, 0)}])
	var c := w.character
	w.place(Vector3(-0.3, 3, 0.3), deg_to_rad(30.0))
	c.velocity = Vector3(-4, 2, -4)
	w.input.set_move(0, 1)
	w.step(20)
	assert_ne(c.moves.current_name, MoveNames.LADDER)

func test_walking_past_a_ladder_side_on_does_not_catch_it() -> void:
	_fresh()
	_install([{kind = "ladder", points = [Vector3(0.35, 0.3, -4), Vector3(0.35, 5.8, -4)], front = Vector3(-1, 0, 0)}])
	w.input.set_move(0, 1)
	while w.character.footing.z > -6.0:
		w.step(1)
		assert_ne(w.character.moves.current_name, MoveNames.LADDER)

## A spring board thrown at a beam; with a pipe in front of it when `pipe`. The
## first of the moves named that takes the body.
func _thrown_at_a_beam(pipe: bool) -> StringName:
	_fresh()
	w.box(Vector3(0, 0.32, -3.5), Vector3(4, 0.64, 1))
	w.box(Vector3(0, 0.62, -5), Vector3(4, 1.24, 2))
	w.box(Vector3(0, 4.9, -8.8), Vector3(6, 0.3, 0.3))
	if pipe:
		_install([{kind = "ladder", points = [Vector3(0, 0.3, -8.4), Vector3(0, 9, -8.4)]}])
	w.place(Vector3(0, 0, 5))
	w.input.set_move(0, 1)
	var c := w.character
	while c.footing.z > -1.0:
		w.step(1)
	w.input.press_jump()
	for i in 200:
		w.step(1)
		if c.moves.current_name in [MoveNames.LADDER, MoveNames.INTO_GRAB, MoveNames.SPEED_VAULT]:
			break
	return c.moves.current_name

func test_a_spring_board_at_a_pipe_takes_the_pipe_and_not_the_beam_behind_it() -> void:
	assert_eq(_thrown_at_a_beam(false), MoveNames.INTO_GRAB)
	assert_eq(_thrown_at_a_beam(true), MoveNames.LADDER)

## A bar with a lip a metre over it: the reach for the lip starts first, and the
## bar is met on the way.
func test_a_bar_met_while_reaching_for_a_lip_over_it_is_swung_on() -> void:
	# With the look ahead for a bar off, the bar is met on the way to the lip.
	for case: Array in [[false, 0.6], [true, 0.0], [true, 0.6]]:
		var bar: bool = case[0]
		_fresh()
		(w.config.move(DfIntoGrabMoveConfig) as DfIntoGrabMoveConfig).bar_ahead_time = case[1]
		w.box(Vector3(0, 9.7, -4.13), Vector3(6, 0.6, 0.26))
		if bar:
			_install([{kind = "swing", points = [Vector3(-2, 9.0, -4.1), Vector3(2, 9.0, -4.1)]}])
		var c := w.character
		w.place(Vector3(0, 8.1, -2.4))
		w.input.set_move(0, 1)
		c.moves.start(MoveNames.FALLING)
		c.velocity = Vector3(0, 0.0, -4.0)
		var seen := []
		for i in 60:
			w.step(1)
			if seen.is_empty() or seen[-1] != c.moves.current_name:
				seen.append(c.moves.current_name)
			if c.moves.current_name in [MoveNames.SWING, MoveNames.GRAB]:
				break
		if not bar or case[1] == 0.0:
			assert_has(seen, MoveNames.INTO_GRAB)
		assert_eq(seen[-1], MoveNames.SWING if bar else MoveNames.GRAB, str(seen))

## Wherever on the way forward jump is pressed, its very top and a moment after
## included, the body gets to the next bar.
func test_a_jump_anywhere_on_the_forward_swing_reaches_the_next_bar() -> void:
	for frames: int in [14, 26, 40, 52]:
		_fresh()
		_install([{kind = "swing", points = [Vector3(-1, 7, 0), Vector3(1, 7, 0)]},
			{kind = "swing", points = [Vector3(-1, 7, -5), Vector3(1, 7, -5)]}])
		var c := w.character
		w.place(Vector3(0, 5, 0.7))
		w.input.set_move(0, 1)
		c.velocity = Vector3(0, 0, -6)
		w.step(1)
		assert_eq(c.moves.current_name, MoveNames.SWING)
		w.step(frames)
		w.input.press_jump()
		w.step(1)
		assert_eq(c.moves.current_name, MoveNames.JUMP, "%d ticks in" % frames)
		_until(MoveNames.SWING)
		assert_lt(c.footing.z, -3.0, "%d ticks in" % frames)

## High, low, high, as ME's subway station hangs three: one speed and one angle
## reach neither.
func test_a_bar_well_over_or_under_the_one_left_is_reached() -> void:
	for next: Vector2 in [Vector2(-3.88, -1.52), Vector2(-5.24, 1.52)]:
		for frames: int in [14, 26, 40]:
			_fresh()
			_install([{kind = "swing", points = [Vector3(-1, 9, 0), Vector3(1, 9, 0)]},
				{kind = "swing", points = [Vector3(-1, 9 + next.y, next.x), Vector3(1, 9 + next.y, next.x)]}])
			var c := w.character
			w.place(Vector3(0, 7, 0.7))
			w.input.set_move(0, 1)
			c.velocity = Vector3(0, 0, -6)
			w.step(1)
			w.step(frames)
			w.input.press_jump()
			w.step(1)
			assert_eq(c.moves.current_name, MoveNames.JUMP)
			_until(MoveNames.SWING)
			assert_eq(c.moves.current_name, MoveNames.SWING, "to %s, %d ticks in" % [next, frames])
			assert_lt(c.footing.z, -2.0, "to %s, %d ticks in" % [next, frames])

## A lamp hung over the way between two bars, as in ME's storm drain: the steepest
## launch meets it. The body goes under, at the one speed.
func test_a_jump_to_the_next_bar_goes_under_what_hangs_over_the_way() -> void:
	for frames: int in [26, 40]:
		_fresh()
		_install([{kind = "swing", points = [Vector3(-1, 7, 0), Vector3(1, 7, 0)]},
			{kind = "swing", points = [Vector3(-1, 7, -4.64), Vector3(1, 7, -4.64)]}])
		w.box(Vector3(0, 8.0, -4.2), Vector3(2, 1.0, 0.4))
		var c := w.character
		w.place(Vector3(0, 5, 0.7))
		w.input.set_move(0, 1)
		c.velocity = Vector3(0, 0, -6)
		w.step(1)
		w.step(frames)
		w.input.press_jump()
		w.step(1)
		var cfg := c.config.move(DfLineMoveConfig) as DfLineMoveConfig
		assert_almost_eq(c.velocity.length(), cfg.swing_exit_speed, 0.005)
		assert_lt(c.velocity.y, sin(deg_to_rad(cfg.swing_exit_angle)) * cfg.swing_exit_speed - 0.1)
		_until(MoveNames.SWING)
		w.step(40)
		assert_eq(c.moves.current_name, MoveNames.SWING, "%d ticks in" % frames)
		assert_lt(c.footing.z, -3.0)

## Between two bends of a pipe there is only room to hang from the middle.
func test_a_bar_caught_near_its_end_is_swung_on_clear_of_what_holds_it() -> void:
	_fresh()
	_install([{kind = "swing", points = [Vector3(-0.5, 7, 0), Vector3(0.5, 7, 0)]}])
	for side: float in [-1.0, 1.0]:
		w.box(Vector3(side * 0.7, 6.8, 0), Vector3(0.2, 0.6, 0.2))
	var c := w.character
	w.place(Vector3(0.35, 5.1, 1.0))
	w.input.set_move(0, 1)
	c.velocity = Vector3(0, 0, -5)
	_until(MoveNames.SWING)
	w.step(60)
	assert_eq(c.moves.current_name, MoveNames.SWING)

## A walk along a line drawn 0.25 m over the floor it is for, with a 0.15 m bump
## in the way: the feet keep to the floor, over the bump, to the end and off it.
func test_a_ledge_that_follows_the_floor_is_walked_on_the_floor_and_over_what_stands_on_it() -> void:
	_fresh()
	var c := w.character
	w.box(Vector3(-0.75, 2, -5), Vector3(2.5, 4, 14))
	w.box(Vector3(-0.75, 6, -5), Vector3(0.5, 4, 6))
	w.box(Vector3(0.1, 4.075, -5), Vector3(1, 0.15, 0.4))
	_install([{kind = "ledge", points = [Vector3(0, 4.25, -2), Vector3(0, 4.25, -8)],
		front = Vector3(1, 0, 0), followsFloor = true}])
	w.place(Vector3(0, 4, -1))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	var highest := 0.0
	var i := 0
	while i < 900 and c.moves.current_name == MoveNames.LEDGE_WALK:
		w.step(1)
		highest = maxf(highest, c.footing.y)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_lt(c.footing.z, -7.5)
	assert_almost_eq(c.footing.y, 4.0, 0.05)
	assert_almost_eq(highest, 4.15, 0.05)

func test_a_slot_whose_mouth_is_wide_on_one_side_only_is_stepped_out_of_to_that_side() -> void:
	_fresh()
	var c := w.character
	# One wall runs on past the slot, close by the line; the other ends with it.
	w.box(Vector3(-0.65, 2, -8), Vector3(1, 4, 14))
	w.box(Vector3(0.65, 2, -4.5), Vector3(1, 4, 5))
	_install([{kind = "ledge", points = [Vector3(0, 0, -2), Vector3(0, 0, -7)],
		front = Vector3(1, 0, 0), followsFloor = true, narrowSpace = true}])
	w.place(Vector3(0.3, 0, -1))
	w.input.set_move(0, 1)
	_until(MoveNames.LEDGE_WALK)
	_until(MoveNames.WALKING)
	assert_lt(c.footing.z, -7.0)
	assert_almost_eq(c.body.shape_half_width, w.config.body.half_width, 1e-4)

func test_the_turn_key_looks_back_from_a_ladder_but_not_while_climbing() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 9, -4)]}])
	w.place(Vector3(0, 0, -3.55))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.step(30)
	w.input.press_turn()
	w.step(30)
	assert_almost_eq(DfCharacter.wrap_angle(c.yaw), 0.0, 1e-3)
	w.input.set_move(0, 0)
	w.step(5)
	w.input.press_turn()
	w.step(30)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	assert_lt(DfCharacter.wrap_angle(c.yaw), deg_to_rad(-150.0))

## The original's cables are caught from anywhere under them, not from arm's length.
func test_a_cable_with_a_corridor_is_caught_from_well_below_but_not_from_beside() -> void:
	for case: Array in [[0.0, 0.0, true], [1.0, 0.0, true], [2.0, 0.0, false], [0.0, -26.0, false]]:
		_fresh()
		var c := w.character
		_install([{kind = "zipline", points = [Vector3(0, 5.2, 10), Vector3(0, 4.2, -30)], corridor = Vector3(1.3, 4.0, 1.0)}])
		w.place(Vector3(case[0], 0, case[1]))
		w.input.set_move(0, 1)
		w.input.press_jump()
		w.step(1)
		w.input.release_jump()
		var caught := false
		var fastest := 0.0
		for i in 60:
			w.step(1)
			if c.moves.current_name == MoveNames.ZIPLINE:
				caught = true
				fastest = maxf(fastest, c.velocity.length())
		assert_eq(caught, case[2], "from %.1f beside, at %.0f" % [case[0], case[1]])
		assert_lt(fastest, 12.0, "yanked up to the cable")

## The ladder's own model, and a body that is stopped by it as the player's is.
func _ladder_model() -> void:
	w.box(Vector3(0, 2.5, -4), Vector3(0.7, 5, 0.08)).collision_layer = DfLevelLines.LADDER_LAYER
	w.character.body.sweeper.collision_mask |= DfLevelLines.LADDER_LAYER

## A ladder with a model that blocks, its rails on over the deck behind it.
func _solid_ladder() -> void:
	_fresh()
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	w.box(Vector3(0, 2.015, -7), Vector3(5, 4.03, 5.6))
	_ladder_model()

func test_a_solid_ladder_is_caught_climbed_and_left_onto_its_deck() -> void:
	_solid_ladder()
	var c := w.character
	w.place(Vector3(0, 0, -3.4))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 4.03, 0.01)
	assert_lt(c.footing.z, -4.0)

func test_a_solid_ladder_is_not_walked_through_from_behind() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	_ladder_model()
	w.place(Vector3(0, 0, -6), PI)
	w.input.set_move(0, 1)
	w.step(120)
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_lt(c.footing.z, -4.0)

func test_walking_out_over_a_ladder_from_its_deck_climbs_down_it() -> void:
	_solid_ladder()
	var c := w.character
	w.place(Vector3(0.1, 4.03, -6), PI)
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	assert_eq(c.moves.cue, DfCue.Kind.HELD, "carried without a sign of it")
	w.step(150)
	assert_eq(c.moves.cue, DfCue.Kind.NONE, "still shown as carried once it climbs")
	assert_eq(c.moves.current_name, MoveNames.LADDER, "still held, forward took it back up")
	assert_gt(c.footing.z, -4.0, "not on the ladder's front")
	assert_lt(absf(DfCharacter.wrap_angle(c.yaw)), 0.2, "not turned to the ladder")
	w.input.set_move(0, -1)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.01)

func test_a_pipe_that_ends_over_the_head_is_not_caught_by_a_jump_from_under_it() -> void:
	for case: Array in [[2.8, 0.0, false], [2.8, 1.5, true], [0.3, 0.0, true]]:
		_fresh()
		var c := w.character
		_install([{kind = "ladder", points = [Vector3(0, case[0], -4), Vector3(0, 9, -4)], pipe = true, drop = case[1]}])
		w.place(Vector3(0, 0, -3.5))
		w.input.set_move(0, 0)
		w.input.press_jump()
		var caught := false
		for i in 60:
			w.step(1)
			w.input.release_jump()
			caught = caught or c.moves.current_name == MoveNames.LADDER
		assert_eq(caught, case[2], "a pipe from %.1f, its volume %.1f lower" % [case[0], case[1]])

func test_a_pipe_that_ends_in_the_air_is_climbed_down_until_the_feet_are_at_its_end_and_held() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 6, -4), Vector3(0, 12, -4)], pipe = true, drop = 0.0}])
	w.place(Vector3(0, 8, -3.55))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.input.set_move(0, -1)
	w.step(240)
	assert_eq(c.moves.current_name, MoveNames.LADDER, "let go by itself at the end of the pipe")
	assert_almost_eq(c.footing.y, 6.0, 0.01)
	w.input.press_crouch()
	_until(MoveNames.FALLING)

func test_down_held_slides_down_a_ladder_and_is_stopped_at_its_end() -> void:
	for released: bool in [false, true]:
		_fresh()
		var c := w.character
		_install([{kind = "ladder", points = [Vector3(0, 6, -4), Vector3(0, 20, -4)], drop = 0.0}])
		w.place(Vector3(0, 16, -3.55))
		w.input.set_move(0, 1)
		_until(MoveNames.LADDER)
		w.input.set_move(0, -1)
		var fastest := 0.0
		for i in 240:
			if released and i == 30:
				w.input.set_move(0, 0)
			w.step(1)
			fastest = maxf(fastest, -c.velocity.y)
		assert_gt(fastest, 4.0, "climbed down, not slid")
		assert_eq(c.moves.current_name, MoveNames.LADDER)
		assert_almost_eq(c.velocity.length(), 0.0, 1e-3)
		if released:
			assert_gt(c.footing.y, 7.0, "went on down without the key")
		else:
			assert_almost_eq(c.footing.y, 6.0, 0.02)

func test_the_hands_keep_their_hold_down_a_slide_and_come_back_to_the_rungs() -> void:
	var gait := DfLinePose.LadderGait.new()
	var pose := DfMovePose.of("down")
	pose.ladder = {bottom = 0.0, top = 30.0, spacing = 0.32, pipe = false, depth = 0.0}
	var hand := func(g: Dictionary) -> float:
		return DfLinePose._rung(Vector3.ZERO, pose.ladder, 0, Vector3.FORWARD, g.height, g.stride, g.hand).y + g.slip
	var height := 20.0
	var before: float = hand.call(gait.update(pose, height, 1.0, 1.0 / 60.0)) - height
	for i in 100:
		pose.variant = "slide" if i < 80 else "idle"
		if i < 80:
			height -= 0.13
		var g: Dictionary = gait.update(pose, height, 1.0, 1.0 / 60.0)
		var now: float = hand.call(g) - height
		assert_lt(absf(now - before), 0.1, "the hand jumped on the body at tick %d" % i)
		before = now
		if i == 99:
			assert_almost_eq(float(g.slip), 0.0, 1e-4, "the hands stayed between the rungs")


## A bar with a solid model round its line, met level and from under it, is swung
## on: not in its own way, and not a wall to go over.
func test_a_bar_that_is_solid_is_swung_on_and_not_vaulted() -> void:
	for height: float in [5.1, 5.3, 5.6]:
		_fresh()
		_install([{kind = "swing", points = [Vector3(-2, 7, -4), Vector3(2, 7, -4)]}])
		w.box(Vector3(0, 7, -4), Vector3(4, 0.16, 0.16))
		var c := w.character
		w.place(Vector3(0, height, -2.0))
		w.input.set_move(0, 1)
		c.moves.start(MoveNames.FALLING)
		c.velocity = Vector3(0, 1.0, -6)
		var seen := []
		for i in 60:
			w.step(1)
			if seen.is_empty() or seen[-1] != c.moves.current_name:
				seen.append(c.moves.current_name)
			if c.moves.current_name == MoveNames.SWING:
				break
		assert_eq(seen[-1], MoveNames.SWING, "from %.1f: %s" % [height, seen])

## The body rises into the bar it swings on, and again as it jumps off: that bar
## neither knocks it off nor takes the jump's speed, and is solid again after.
func test_a_solid_bar_is_swung_on_and_left_like_one_of_air() -> void:
	var left_at := []
	for solid in [false, true]:
		_fresh()
		_install([{kind = "swing", points = [Vector3(-2, 7, -4), Vector3(2, 7, -4)]}])
		var bar: StaticBody3D = w.box(Vector3(0, 7, -4), Vector3(4, 0.16, 0.16)) if solid else null
		var c := w.character
		w.place(Vector3(0, 5.0, -3.0))
		w.input.set_move(0, 1)
		c.moves.start(MoveNames.FALLING)
		c.velocity = Vector3(0, 0.5, -6)
		_until(MoveNames.SWING)
		w.step(90)
		assert_eq(c.moves.current_name, MoveNames.SWING, "still held, solid %s" % solid)
		var swing: DfSwingMove = c.moves.registered(MoveNames.SWING)
		for i in 240:
			if swing._lets_go():
				break
			w.step(1)
		w.input.press_jump()
		w.step(1)
		assert_eq(c.moves.current_name, MoveNames.JUMP)
		var from := c.footing
		w.step(20)
		left_at.append(c.footing - from)
		if bar != null:
			w.step(20)
			assert_false(bar.get_rid() in c.body.sweeper.exclude, "the bar is solid again")
	assert_almost_eq(left_at[1], left_at[0], Vector3.ONE * 0.05, "how far each has flown")

## A hole in a deck round a ladder, 0.76 m from the wall to its edge: less than the
## body is wide.
func test_a_ladder_through_a_hole_the_body_is_too_wide_for_is_climbed_down() -> void:
	_fresh()
	var c := w.character
	w.box(Vector3(0, 5, -4.35), Vector3(5, 10, 0.3))
	w.box(Vector3(0, 4, -1.94), Vector3(5, 0.1, 3.0))
	for side: float in [-1.0, 1.0]:
		w.box(Vector3(side * 1.6, 4, -3.8), Vector3(2, 0.1, 0.8))
	_install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 8, -4)], front = Vector3(0, 0, 1)}])
	w.place(Vector3(0, 4.05, -3.2))
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.input.set_move(0, -1)
	w.step(500)
	assert_lt(c.footing.y, 1.0)
