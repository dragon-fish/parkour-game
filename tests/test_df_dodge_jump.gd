extends ParkourTest

# dfgk packages/parkour/test/dodge-jump-move.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	return w

## Builds the world, runs ahead with `strafe` held for `run_ticks`, and presses
## jump. Returns the move the press led to.
func _press_while_running(strafe: float, run_ticks: int = 90) -> StringName:
	_fresh()
	w.input.set_move(strafe, 1)
	w.step(run_ticks)
	w.input.press_jump()
	w.step(1)
	return w.character.moves.current_name

func test_a_jump_with_a_strafe_key_held_is_a_dodge_diagonal_included_with_none_a_plain_jump() -> void:
	assert_eq(_press_while_running(-1), MoveNames.DODGE_JUMP)
	assert_eq(_press_while_running(0), MoveNames.JUMP)

func test_a_dodge_out_of_a_run_goes_square_sideways_and_keeps_a_share_of_the_run() -> void:
	_fresh()
	var c := w.character
	w.input.set_move(0, 1)
	w.step(120)
	var run := c.horizontal_speed
	w.input.set_move(-1, 1)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.DODGE_JUMP)
	var cfg: DfDodgeJumpMoveConfig = w.config.move(DfDodgeJumpMoveConfig)
	# Facing -Z, left is -X: the impulse is all sideways, the run's forward speed
	# is kept in part, not dropped.
	assert_lt(c.velocity.x, -cfg.jump_add_xy * 0.9)
	assert_gt(-c.velocity.z, run * cfg.inertia_conservation * 0.8)
	assert_lt(-c.velocity.z, run * 0.9)
	assert_gt(c.velocity.y, 0.0)

func test_the_sideways_impulse_is_spent_once_turning_the_view_mid_dodge_does_not_turn_the_velocity() -> void:
	_press_while_running(1, 1)
	var c := w.character
	assert_eq(c.moves.current_name, MoveNames.DODGE_JUMP)
	w.input.set_move(0, 0)
	var before := atan2(c.velocity.x, c.velocity.z)
	# A quarter turn of the view in one tick.
	w.input.look(PI / 2.0 / w.config.view.mouse_sensitivity, 0)
	w.step(3)
	assert_eq(c.moves.current_name, MoveNames.DODGE_JUMP)
	assert_almost_eq(atan2(c.velocity.x, c.velocity.z), before, 0.05)

func test_a_dodge_pressed_again_on_landing_still_cooling_down_is_a_plain_jump() -> void:
	_press_while_running(-1)
	var c := w.character
	var i := 0
	while i < 120 and c.moves.current_name != MoveNames.WALKING:
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_gt(c.moves.cooldown_left(MoveNames.DODGE_JUMP), 0.0)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
