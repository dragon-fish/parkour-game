extends ParkourTest

# dfgk packages/parkour/test/crouch-move.test.ts, landing-move.test.ts and
# fall-uncontrolled-move.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _current() -> StringName:
	return w.character.moves.current_name

func _height() -> float:
	return w.character.body.shape_height

func _crouch_world() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	return w

# --- crouch ----------------------------------------------------------------------

func test_a_crouch_press_while_standing_crouches_and_releasing_it_stands_back_up() -> void:
	_crouch_world()
	w.step(10)
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	assert_almost_eq(_height(), w.config.body.crouch_height, 1e-3)
	w.step(30)
	assert_eq(_current(), MoveNames.CROUCH)
	w.input.release_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.WALKING)
	assert_almost_eq(_height(), w.character.standing_height, 1e-3)

func test_a_crouched_walk_is_held_to_the_crouch_share_of_the_ground_speed() -> void:
	_crouch_world()
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	w.input.set_move(0, 1)
	var top := 0.0
	for i in 180:
		w.step(1)
		top = maxf(top, w.character.horizontal_speed)
	assert_eq(_current(), MoveNames.CROUCH)
	assert_gt(top, 0.5)
	var crouched: DfMoveConfig = w.config.move(DfCrouchMoveConfig)
	# The body's position is single precision here (Godot's Vector3), so a speed
	# read back from its displacement carries about 1e-4 m/s of rounding that
	# dfgk's doubles do not.
	assert_lt(top, w.config.speed.ground_speed * crouched.speed_modifier + DfWorld.SPEED_ROUNDING)

func test_released_under_a_low_roof_the_body_stays_crouched_and_stands_once_clear() -> void:
	_crouch_world()
	# A slab whose underside is at 1.2 m, from z = -1 to z = -5.
	w.box(Vector3(0, 1.45, -3), Vector3(6, 0.5, 4))
	w.input.press_crouch()
	w.step(1)
	w.input.set_move(0, 1)
	w.step(90)
	var z := w.character.footing.z
	assert_between(z, -4.5, -1.5)
	w.input.release_crouch()
	w.step(5)
	assert_eq(_current(), MoveNames.CROUCH)
	assert_almost_eq(_height(), w.config.body.crouch_height, 1e-3)
	var i := 0
	while i < 300 and _current() == MoveNames.CROUCH:
		w.step(1)
		i += 1
	assert_eq(_current(), MoveNames.WALKING)
	assert_lt(w.character.footing.z, -5.0)
	assert_almost_eq(_height(), w.character.standing_height, 1e-3)

func test_walking_off_a_ledge_while_crouched_falls() -> void:
	_crouch_world()
	w.box(Vector3(0, 1, 0), Vector3(4, 2, 4))
	w.place(Vector3(0, 2, 0))
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	w.input.set_move(0, 1)
	var seen: Array = []
	for i in 240:
		w.step(1)
		if seen.is_empty() or seen.back() != _current():
			seen.append(_current())
		if _current() != MoveNames.CROUCH:
			break
	assert_eq(seen.back(), MoveNames.FALLING)

# --- the hard landing ------------------------------------------------------------

func test_a_hard_landing_holds_the_body_still_for_the_lockout_then_lets_it_walk() -> void:
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, 3.5, 15), Vector3(10, 7, 20))
	w.place(Vector3(0, 7, 12))
	w.input.set_move(0, 1)
	var c := w.character
	var i := 0
	while i < 600 and c.moves.current_name != MoveNames.LANDING:
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.LANDING)
	assert_true(c.grounded)

	var lockout := (w.config.move(DfLandingMoveConfig) as DfLandingMoveConfig).lockout_time
	var held := c.footing
	var ticks := 0
	while c.moves.current_name == MoveNames.LANDING and ticks < 600:
		w.step(1)
		ticks += 1
		if c.moves.current_name == MoveNames.LANDING:
			assert_eq(c.horizontal_speed, 0.0)
			assert_lt(Vector2(c.footing.x - held.x, c.footing.z - held.z).length(), 1e-3)
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	# Released on the tick the lockout runs out, not before and not long after.
	assert_lt(absf(ticks / 60.0 - lockout), 2.0 / 60.0)
	# And the keys work again.
	w.step(30)
	assert_gt(c.horizontal_speed, 0.5)

# --- the uncontrolled fall -------------------------------------------------------

## Runs off a 14 m platform, strafing and pressing crouch once control is lost.
func _drop_past_control(only: Array) -> Dictionary:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {only = only})
	w.box(Vector3(0, 7, 15), Vector3(10, 14, 20))
	w.place(Vector3(0, 14, 12))
	w.input.set_move(0, 1)
	var c := w.character
	var i := 0
	while i < 600 and c.moves.current_name != MoveNames.FALL_UNCONTROLLED:
		w.step(1)
		i += 1
	var lost_in_air := c.moves.current_name == MoveNames.FALL_UNCONTROLLED and not c.grounded
	# Steer hard sideways and ask for a roll: neither is listened to.
	w.input.set_move(1, 0)
	w.input.press_crouch()
	var x := c.velocity.x
	i = 0
	while i < 600 and c.moves.current_name == MoveNames.FALL_UNCONTROLLED:
		w.step(1)
		i += 1
	return {lost_in_air = lost_in_air, strafe_gained = absf(c.velocity.x - x), next = c.moves.current_name}

func test_past_the_height_control_is_lost_in_mid_air_and_the_landing_is_a_hard_one() -> void:
	var fell := _drop_past_control([DfWalkingMove, DfJumpMove, DfFallingMove, DfFallUncontrolledMove, DfLandingMove, DfSkillRollMove])
	assert_true(fell.lost_in_air)
	assert_lt(fell.strafe_gained, 1e-6)
	assert_eq(fell.next, MoveNames.LANDING)
	assert_eq(w.character.horizontal_speed, 0.0)
	assert_gt(w.character.telemetry.last_landing_height, w.config.landing.uncontrolled_height)
	# The press was not spent on a roll.
	assert_true(w.character.consume_down())
	assert_ne(w.character.moves.current_name, MoveNames.SKILL_ROLL)

func test_with_no_landing_registered_the_uncontrolled_landing_ends_on_its_feet_stopped() -> void:
	var fell := _drop_past_control([DfWalkingMove, DfJumpMove, DfFallingMove, DfFallUncontrolledMove])
	assert_eq(fell.next, MoveNames.WALKING)
	assert_eq(w.character.horizontal_speed, 0.0)

func test_an_uncontrolled_fall_holds_both_the_tick_look_and_the_pending_look() -> void:
	w = DfWorld.make(self)
	w.place(Vector3(0, 30, 0))
	var c := w.character
	c.moves.start(MoveNames.FALL_UNCONTROLLED)
	var yaw := c.yaw
	var pitch := c.pitch
	w.input.look(100, -80)
	w.step(1)
	assert_eq([c.yaw, c.pitch], [yaw, pitch])
	var held := c.clamp_look(yaw + 1, pitch - 1)
	assert_eq([held[0], held[1]], [yaw, pitch])

func test_the_turn_key_in_a_crouch_turns_round_without_standing_up() -> void:
	_crouch_world()
	w.step(10)
	w.input.press_crouch()
	w.step(5)
	var from := w.character.yaw
	w.input.press_turn()
	for i in 40:
		w.step(1)
		assert_eq(_current(), MoveNames.CROUCH)
		assert_almost_eq(_height(), w.config.body.crouch_height, 1e-3)
	assert_almost_eq(absf(DfCharacter.wrap_angle(w.character.yaw - from)), PI, 1e-3)

# --- footing -----------------------------------------------------------------------

## A platform 5 m up with its edge at z = 0, and the body `past` metres beyond it.
func _over_the_edge(past: float, more: Callable = Callable()) -> void:
	_crouch_world()
	w.config.body.slide_off_ledges = true
	w.box(Vector3(0, 4.5, -2), Vector3(6, 1, 4))
	if more.is_valid():
		more.call()
	w.place(Vector3(0, 5, past))
	w.step(60)

func test_a_body_with_its_centre_over_a_drop_slides_off_the_edge() -> void:
	for past: float in [0.2, 0.3, 0.38]:
		_over_the_edge(past)
		assert_lt(w.character.footing.y, 4.9, "%.2f m past the edge" % past)

func test_holding_forward_against_a_wall_does_not_keep_a_body_on_its_trim() -> void:
	_crouch_world()
	w.config.body.slide_off_ledges = true
	w.box(Vector3(0, 6, -2), Vector3(6, 12, 4))
	w.box(Vector3(0, 4.95, 0.05), Vector3(6, 0.1, 0.1))
	w.place(Vector3(0, 5, 0.41))
	w.input.set_move(0, 1)
	w.step(180)
	assert_lt(w.character.footing.y, 4.0)

func test_a_handrail_is_run_along_and_not_stood_on() -> void:
	_crouch_world()
	w.config.body.slide_off_ledges = true
	w.box(Vector3(0, 4.96, -20), Vector3(0.08, 0.08, 40))
	w.place(Vector3(0, 5, -1))
	w.character.velocity = Vector3(0, 0, -6)
	w.input.set_move(0, 1)
	w.step(150)
	assert_almost_eq(w.character.footing.y, 5.0, 0.01, "running")
	w.input.set_move(0, 0)
	w.step(20)
	var stopped := w.character.footing.z
	w.step(120)
	assert_lt(w.character.footing.y, 4.0, "stopped")
	assert_almost_eq(w.character.footing.z, stopped, 0.5, "off its side, not along it")

func test_a_body_only_just_past_the_edge_or_over_a_gap_stands() -> void:
	_over_the_edge(0.05)
	assert_almost_eq(w.character.footing.y, 5.0, 0.01)
	_over_the_edge(0.3, func() -> void: w.box(Vector3(0, 4.5, 2.6), Vector3(6, 1, 4)))
	assert_almost_eq(w.character.footing.y, 5.0, 0.01, "over a 0.6 m gap")

func test_a_step_is_climbed_slowly_without_being_slid_off() -> void:
	_crouch_world()
	w.config.body.slide_off_ledges = true
	w.box(Vector3(0, 0.19, -10), Vector3(6, 0.38, 19))
	w.place(Vector3.ZERO)
	w.input.set_move(0, 0.25)
	w.step(240)
	assert_almost_eq(w.character.footing.y, 0.38, 0.01)

## The top of an air wall that may be stood on and nothing else is still a floor.
func test_the_top_of_a_no_interaction_wall_is_stood_on_not_slid_off() -> void:
	_crouch_world()
	w.config.body.slide_off_ledges = true
	w.box(Vector3(0, 2.0, -20), Vector3(4, 4, 4)).add_to_group(DfSurfaces.NO_INTERACTION)
	w.place(Vector3(0, 4.02, -20))
	w.step(60)
	assert_almost_eq(w.character.footing.y, 4.0, 0.03)
	assert_lt(Vector2(w.character.footing.x, w.character.footing.z + 20.0).length(), 0.01)
