extends ParkourTest

# dfgk packages/parkour/test/coil-move.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh(setup: Callable = Callable()) -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	if setup.is_valid():
		setup.call(w)
	return w

## Runs, jumps, presses crouch `after` ticks into the jump; the moves seen until
## back on the ground.
func _coiled_jump(after: int = 6) -> Array:
	_fresh()
	w.input.set_move(0, 1)
	w.step(60)
	w.input.press_jump()
	w.step(after)
	w.input.press_crouch()
	var seen: Array = []
	for i in 200:
		w.step(1)
		var now := w.character.moves.current_name
		if seen.is_empty() or seen.back() != now:
			seen.append(now)
		if i == 0:
			w.input.release_crouch()
		if w.character.grounded and now == MoveNames.WALKING:
			break
	return seen

## A running jump, optionally with crouch pressed 6 ticks in; stepped `ticks`
## past the jump.
func _flight(tuck: bool, ticks: int) -> void:
	_fresh()
	w.input.set_move(0, 1)
	w.step(60)
	w.input.press_jump()
	w.step(6)
	if tuck:
		w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	w.step(ticks - 7)

func test_a_crouch_in_a_running_jump_tucks_about_the_centre_and_holds_it_to_the_landing() -> void:
	_flight(false, 30)
	var plain_centre := w.character.body.position.y
	_flight(true, 30)
	var c := w.character
	assert_eq(c.moves.current_name, MoveNames.COIL)
	# The arc is the same; the feet are drawn up instead of the head coming down alone.
	assert_lt(absf(c.body.position.y - plain_centre), 0.02)
	assert_almost_eq(c.body.shape_height, w.config.body.crouch_height, 1e-3)
	while c.moves.current_name == MoveNames.COIL:
		w.step(1)
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	assert_false(c.grounded)
	assert_almost_eq(c.body.shape_height, w.config.body.crouch_height, 1e-3)

func test_the_landing_out_of_a_tuck_is_not_a_slide_and_the_body_stands_again_in_the_open() -> void:
	var seen := _coiled_jump()
	assert_has(seen, MoveNames.COIL)
	assert_does_not_have(seen, MoveNames.SLIDE)
	assert_eq(seen.back(), MoveNames.WALKING)
	w.step(5)
	assert_almost_eq(w.character.body.shape_height, w.character.standing_height, 1e-3)

## The moves a running jump at a wall goes through in its first 24 ticks past
## the take-off, with a crouch pressed 6 ticks in when `tuck`.
func _moves_at_the_wall(tuck: bool) -> Dictionary:
	_fresh()
	w.input.set_move(0, 1)
	w.step(60)
	# The face is where a running jump meets it on the way up.
	w.box(Vector3(0, 2, w.character.footing.z - 2 - 4), Vector3(6, 4, 8))
	w.input.press_jump()
	w.step(6)
	if tuck:
		w.input.press_crouch()
	var seen := {}
	for i in 24:
		w.step(1)
		seen[w.character.moves.current_name] = true
	return seen

func test_a_tuck_takes_hold_of_nothing() -> void:
	var free := [MoveNames.JUMP, MoveNames.COIL, MoveNames.FALLING, MoveNames.WALKING, MoveNames.CROUCH]
	# The plain jump takes hold of the wall one way or another; the tuck does not.
	var plain := _moves_at_the_wall(false)
	assert_true(plain.keys().any(func(name: StringName) -> bool: return not free.has(name)), str(plain.keys()))
	var tucked := _moves_at_the_wall(true)
	assert_true(tucked.has(MoveNames.COIL))
	for name in tucked:
		assert_has(free, name)

func test_a_standing_jump_does_not_tuck() -> void:
	_fresh()
	w.step(5)
	w.input.press_jump()
	w.step(5)
	w.input.press_crouch()
	w.step(3)
	assert_ne(w.character.moves.current_name, MoveNames.COIL)
	assert_ne(w.character.moves.current_name, MoveNames.CROUCH)

## The mouth runs from 1.2 to 2.7 m in a wall too tall to go over; its face is at z = -20.
func _duct(t: DfWorld) -> void:
	t.box(Vector3(0, 0.6, -24), Vector3(4, 1.2, 8))
	t.box(Vector3(0, 4.35, -24), Vector3(4, 3.3, 8))

func _attempt(tuck: bool) -> void:
	_fresh(_duct)
	w.input.set_move(0, 1)
	while w.character.footing.z > -17.6:
		w.step(1)
	w.input.press_jump()
	w.step(3)
	if tuck:
		w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	w.step(90)

func test_a_duct_mouth_no_standing_jump_fits_is_entered_tucked_and_stays_crouched_inside() -> void:
	_attempt(false)
	# Turned away at the mouth, and at rest on the ground: not held against the lip.
	assert_gt(w.character.footing.z, -20.0)
	assert_lt(w.character.footing.y, 0.05)
	assert_true(w.character.grounded)
	_attempt(true)
	assert_lt(w.character.footing.z, -20.5)
	assert_eq(w.character.moves.current_name, MoveNames.CROUCH)
	assert_almost_eq(w.character.body.shape_height, w.config.body.crouch_height, 1e-3)

func test_a_blocked_crouch_leaves_the_down_press_and_prevents_a_new_tuck() -> void:
	_fresh()
	w.input.set_move(0, 1)
	w.step(60)
	w.input.press_jump()
	w.step(6)
	w.character.moves.disable(MoveNames.CROUCH)
	w.input.press_crouch()
	w.step(1)
	assert_eq(w.character.moves.current_name, MoveNames.JUMP)
	assert_true(w.character.crouch_pending)

func test_losing_crouch_mid_flight_cannot_give_a_short_body_walking_speed_in_a_duct() -> void:
	_fresh(_duct)
	w.input.set_move(0, 1)
	while w.character.footing.z > -17.6:
		w.step(1)
	w.input.press_jump()
	w.step(3)
	w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	assert_true(w.character.posture.tucked)
	w.character.moves.disable(MoveNames.CROUCH)
	w.step(90)
	assert_lt(w.character.footing.z, -20.5)
	assert_true(w.character.posture.standing_blocked)
	assert_eq(w.character.moves.pose.variant, "low")
	var crouched: DfMoveConfig = w.config.move(DfCrouchMoveConfig)
	assert_lt(w.character.horizontal_speed, w.config.speed.ground_speed * crouched.speed_modifier + DfWorld.SPEED_ROUNDING)
	w.step(120)
	assert_false(w.character.posture.low)
