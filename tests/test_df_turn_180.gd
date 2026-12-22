extends ParkourTest

# dfgk packages/parkour/test/turn-180-move.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _world() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [DfTurn180Move, DfLayOnGroundMove]})
	return w

func _cfg() -> DfTurn180MoveConfig:
	return w.config.move(DfTurn180MoveConfig)

## Steps until the move is no longer `move_name`, at most `limit` ticks; the
## move it went to.
func _step_out(move_name: StringName, limit: int = 240) -> StringName:
	var i := 0
	while i < limit and w.character.moves.current_name == move_name:
		w.step(1)
		i += 1
	return w.character.moves.current_name

func test_on_the_ground_the_view_comes_half_round_clockwise_while_the_run_bleeds_away_along_its_old_line() -> void:
	_world()
	var c := w.character
	w.input.set_move(0, 1)
	w.step(120)
	var entry_speed := c.horizontal_speed
	var yaw := c.yaw
	w.input.press_turn()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.TURN_180)
	# The sprint budget is cut, not kept and not emptied.
	assert_lte(c.sprint_energy, _cfg().speed_keep_ceiling - w.config.speed.max_base_velocity + 1e-6)

	w.step(3)
	# Still carried the old way, and not stopped dead.
	assert_lt(c.velocity.z, 0.0)
	assert_gt(c.horizontal_speed, entry_speed / 2.0)
	# Clockwise is a falling yaw.
	assert_lt(DfCharacter.wrap_angle(c.yaw - yaw), 0.0)

	assert_eq(_step_out(MoveNames.TURN_180), MoveNames.WALKING)
	w.step(2)
	assert_lt(absf(DfCharacter.wrap_angle(c.yaw - (yaw - PI))), 0.02)

func test_in_the_air_off_any_wall_the_turn_is_a_passenger_and_a_forward_jump_turned_round_lands_on_its_back() -> void:
	_world()
	var c := w.character
	w.input.set_move(0, 1)
	w.step(60)
	w.input.press_jump()
	w.step(3)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	w.input.press_turn()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.TURN_180)
	var vx := c.velocity.x
	var vz := c.velocity.z
	w.input.set_move(1, -1)
	w.step(10)
	assert_almost_eq(c.velocity.x, vx, 1e-6)
	assert_almost_eq(c.velocity.z, vz, 1e-6)
	assert_eq(_step_out(MoveNames.TURN_180), MoveNames.LAY_ON_GROUND)

func test_a_standing_jump_turned_round_in_the_air_lands_on_its_feet() -> void:
	_world()
	var c := w.character
	w.step(10)
	w.input.press_jump()
	w.step(3)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	w.input.press_turn()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.TURN_180)
	assert_eq(_step_out(MoveNames.TURN_180), MoveNames.WALKING)

func _forward_jump_onto_the_back() -> void:
	_world()
	w.input.set_move(0, 1)
	w.step(60)
	w.input.press_jump()
	w.step(3)
	w.input.press_turn()
	w.step(1)
	w.input.set_move(0, 0)
	assert_eq(_step_out(MoveNames.TURN_180), MoveNames.LAY_ON_GROUND)

func test_on_its_back_the_body_stays_down_until_asked_not_before_the_down_time_and_gets_up_over_the_get_up_time() -> void:
	_forward_jump_onto_the_back()
	var c := w.character
	var lay: DfLayOnGroundMoveConfig = w.config.move(DfLayOnGroundMoveConfig)
	# Forward held from the start is not heard until the down time is up.
	w.input.set_move(0, 1)
	w.step(floori(lay.min_down_time * 60) - 2)
	assert_eq(c.moves.current_name, MoveNames.LAY_ON_GROUND)
	assert_eq(c.moves.pose.variant, "down")
	var i := 0
	while i < 4 and c.moves.pose.variant == "down":
		w.step(1)
		i += 1
	assert_eq(c.moves.pose.variant, "rising")

	# Nothing pressed: the get-up runs its time and hands over to Walking.
	w.input.set_move(0, 0)
	w.step(floori(lay.get_up_time * 60) - 3)
	assert_eq(c.moves.current_name, MoveNames.LAY_ON_GROUND)
	assert_eq(_step_out(MoveNames.LAY_ON_GROUND, 10), MoveNames.WALKING)

func test_left_alone_on_its_back_the_body_never_gets_up() -> void:
	_forward_jump_onto_the_back()
	var c := w.character
	w.step(600)
	assert_eq(c.moves.current_name, MoveNames.LAY_ON_GROUND)
	assert_eq(c.moves.pose.variant, "down")

## Climbs the wall at z = -2.5 and presses the turn part-way up.
func _climb_and_turn() -> void:
	_world()
	var c := w.character
	w.box(Vector3(0, 4, -3), Vector3(12, 8, 1))
	w.place(Vector3.ZERO)
	w.input.set_move(0, 1)
	var i := 0
	while i < 300 and c.footing.z > -1.4:
		w.step(1)
		i += 1
	w.input.press_jump()
	i = 0
	while i < 60 and c.moves.current_name != MoveNames.WALL_CLIMB:
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.WALL_CLIMB)
	w.step(6)
	w.input.set_move(0, 0)
	w.input.press_turn()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.TURN_180)

func test_off_a_climb_a_jump_pressed_during_the_turn_kicks_out_from_the_wall_at_once() -> void:
	_climb_and_turn()
	var c := w.character
	w.step(3)
	w.input.press_jump()
	w.step(1)
	# On the press, with the view not yet round.
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	assert_true(c.sweeping_look)
	assert_gt(c.velocity.z, 0.0)
	assert_gt(c.velocity.y, 0.0)
	assert_true(c.jumped)

func test_off_a_climb_with_no_jump_the_body_falls_through_the_turn_and_the_kick_is_gone_once_its_window_closes() -> void:
	_climb_and_turn()
	var c := w.character
	var from := c.footing.y
	var rising := c.velocity.y
	var ticks := 0
	while c.moves.current_name == MoveNames.TURN_180 and ticks < 240:
		w.step(1)
		ticks += 1
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	assert_gte(ticks / 60.0, _cfg().kick_window - 1e-6)
	# Not held: gravity has been at it the whole time.
	assert_lt(c.velocity.y, rising - 5)
	assert_gt(absf(c.footing.y - from), 0.005)

func test_off_a_wall_beside_the_kick_goes_out_along_that_wall_whatever_the_facing() -> void:
	_world()
	var c := w.character
	# Face at x = 0.45, on the right of a body at the origin facing -Z.
	w.box(Vector3(0.95, 2, 0), Vector3(1, 4, 20))
	w.step(5)
	w.input.press_jump()
	w.step(12)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	w.input.press_turn()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.TURN_180)
	w.input.press_jump()
	assert_eq(_step_out(MoveNames.TURN_180), MoveNames.JUMP)
	assert_lt(c.velocity.x, 0.0)
	assert_lt(absf(c.velocity.z), 1e-6)

func test_the_wall_a_turn_kicks_off_will_not_take_the_body_back_no_run_along_it() -> void:
	_climb_and_turn()
	var c := w.character
	w.input.set_move(0, 1)
	w.step(3)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	# Half round, clockwise from facing the wall: the wall is on the body's left.
	assert_true(c.recent_wall_refuses_run(Vector3(0, 0, 1), -1, deg_to_rad(20.0)))
	var seen := {}
	for i in 90:
		w.step(1)
		seen[c.moves.current_name] = true
	assert_false(seen.has(MoveNames.WALL_RUN))

## A shaft: a wall behind as well, near enough to be reached while still rising.
func test_a_kick_off_a_climb_does_not_go_straight_into_another_climb() -> void:
	for wait: int in [1, 12, 24]:
		_climb_and_turn()
		w.box(Vector3(0, 10, 0.9), Vector3(12, 20, 1))
		w.input.set_move(0, 1)
		w.step(wait)
		w.input.press_jump()
		w.step(1)
		assert_eq(w.character.moves.current_name, MoveNames.JUMP)
		var i := 0
		while i < 120 and not w.character.grounded:
			assert_ne(w.character.moves.current_name, MoveNames.WALL_CLIMB, "kicked %d ticks after the key" % wait)
			w.step(1)
			i += 1
