extends ParkourTest

# dfgk packages/parkour/test/grab-move.test.ts. IntoGrab and Grab together: a
# ledge caught out of a jump, hung from, and left by a drop or a pull-up.
# Registered with nothing else, so no other move can take a ledge these refuse.

const FACE_Z := -2.5

var w: DfWorld

func before_each() -> void:
	w = null

func _only() -> Dictionary:
	return {only = [DfWalkingMove, DfJumpMove, DfFallingMove, DfIntoGrabMove, DfGrabMove]}

## A block 6 m wide whose top is `top` high, its face at FACE_Z. `room` false
## puts a wall over it 0.15 m back from the face, 0.5 m above the lip.
func _world(top: float, room: bool = true) -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", _only())
	w.box(Vector3(0, top / 2.0, FACE_Z - 1), Vector3(6, top, 2))
	if not room:
		w.box(Vector3(0, top + 0.5 + 1.5, FACE_Z - 0.15 - 1), Vector3(6, 3, 2))
	w.step(2)

func _current() -> StringName:
	return w.character.moves.current_name

## Steps until `done` or `frames` run out, recording each move entered.
func _run(frames: int, done: Callable = Callable()) -> Array:
	var seen: Array = []
	for i in frames:
		w.step(1)
		if seen.is_empty() or seen.back() != _current():
			seen.append(_current())
		if done.is_valid() and done.call():
			break
	return seen

## Runs at the block and jumps; lets go of the stick once the reach starts, so
## the hang is not climbed at once.
func _jump_at_ledge() -> Array:
	w.input.set_move(0, 1)
	w.step(10)
	w.input.press_jump()
	var seen := _run(150, func() -> bool:
		if _current() == MoveNames.INTO_GRAB:
			w.input.set_move(0, 0)
		return _current() == MoveNames.WALKING or (_current() == MoveNames.GRAB and w.character.moves.time > 0.2))
	w.input.release_jump()
	return seen

func _until_walking() -> bool:
	return _current() == MoveNames.WALKING

## Turns the view by `radians` (positive to the left) over `ticks`, a tick at a time.
func _turn(radians: float, ticks: int) -> void:
	var pixels := -radians / w.config.view.mouse_sensitivity / ticks
	for i in ticks:
		w.input.look(pixels, 0)
		w.step(1)

## Builds `boxes` ([centre, size]) with nothing else, and hangs from the face at
## FACE_Z by jumping at it from the origin.
func _hang_on(boxes: Array) -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", _only())
	for b: Array in boxes:
		w.box(b[0], b[1])
	w.step(2)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)

func _said(text: String) -> bool:
	for e: Dictionary in w.character.telemetry.events:
		if e.text == text:
			return true
	return false

## Holds right until the shimmy reports turning a corner of `kind`, then waits
## the corner out. False if none came.
func _strafe_round(kind: String) -> bool:
	w.input.set_move(1, 0)
	for i in 300:
		w.step(1)
		if not _said("shimmy: %s" % kind):
			continue
		w.step(ceili((w.config.move(DfGrabMoveConfig) as DfGrabMoveConfig).corner_duration * 60) + 1)
		return true
	return false

func test_a_ledge_within_reach_is_caught_out_of_a_jump_and_hung_from() -> void:
	_world(2.4)
	var seen := _jump_at_ledge()
	assert_has(seen, MoveNames.INTO_GRAB)
	assert_eq(_current(), MoveNames.GRAB)
	var c := w.character
	assert_false(c.grounded)
	# Below the lip, square in front of the face, and held still.
	var before := c.footing
	w.step(30)
	assert_eq(_current(), MoveNames.GRAB)
	assert_lt((c.footing - before).length(), 1e-6)
	assert_lt(c.footing.y, 2.4 - c.config.body.crouch_height)
	assert_gt(c.body.position.z, FACE_Z)

## A wall `top` high, met by a body that starts `from` metres along Z pushing
## forward, jumps `jump_at` from the face and then holds `forward`: the moves it goes
## through, up to a vault or a hang.
func _up_a_wall(top: float, from: float, jump_at: float, forward: float) -> Array:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {only = [DfWalkingMove, DfJumpMove, DfFallingMove, DfWallClimbMove, DfSpeedVaultMove, DfIntoGrabMove, DfGrabMove]})
	w.box(Vector3(0, top / 2.0, FACE_Z - 3), Vector3(6, top, 6))
	w.place(Vector3(0, 0, from))
	w.input.set_move(0, 1)
	_run(200, func() -> bool: return w.character.footing.z < FACE_Z + jump_at)
	if jump_at < 1.0:
		w.step(30)
	w.input.set_move(0, forward)
	w.step(1)
	w.input.press_jump()
	return _run(150, func() -> bool: return _current() in [MoveNames.SPEED_VAULT, MoveNames.GRAB])

func test_jumping_beside_a_wall_forward_vaults_onto_it_and_no_direction_hangs_from_it() -> void:
	assert_eq(_up_a_wall(3.0, -1.6, 0.5, 1.0).back(), MoveNames.SPEED_VAULT)
	assert_eq(_up_a_wall(3.0, -1.6, 0.5, 0.0).back(), MoveNames.GRAB)

## ME: an air conditioner's edge 3.89 m up (docs/feel-backlog.md 29 and 31). With a run
## the climb still rises when it gets there; from a standstill it is spent.
func test_a_climb_with_a_run_behind_it_vaults_the_edge_a_standing_one_hangs_from() -> void:
	assert_eq(_up_a_wall(3.8, 4.0, 1.4, 1.0).back(), MoveNames.SPEED_VAULT)
	assert_eq(_up_a_wall(3.8, -1.6, 0.5, 1.0).back(), MoveNames.GRAB)

func test_from_the_hang_pushing_forward_pulls_up_and_ends_standing_on_the_top() -> void:
	_world(2.4)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)
	w.input.set_move(0, 1)
	var seen := _run(240, _until_walking)
	assert_eq(seen, [MoveNames.GRAB, MoveNames.WALKING])
	var c := w.character
	assert_true(c.grounded)
	assert_almost_eq(c.footing.y, 2.4, 0.05)
	assert_lt(c.footing.z, FACE_Z)
	assert_eq(c.body.shape_height, c.standing_height)

func test_a_pull_up_ended_with_no_direction_held_stands_still_and_one_held_leaves_the_way_it_points() -> void:
	_world(2.4)
	_jump_at_ledge()
	w.input.press_jump()
	w.step(1)
	w.input.release_jump()
	assert_eq(_run(240, _until_walking), [MoveNames.GRAB, MoveNames.WALKING])
	assert_eq(w.character.horizontal_speed, 0.0)

	# Held, it goes the way the keys point now, not the way the climb faced: the
	# view turned along the wall on the way up.
	_world(2.4)
	_jump_at_ledge()
	w.input.set_move(0, 1)
	w.step(1)
	_turn(deg_to_rad(80), 20)
	_run(240, _until_walking)
	var v := w.character.velocity
	assert_gt(w.character.horizontal_speed, 1.0)
	assert_lt(absf(v.z), absf(v.x) * 0.25)

func test_the_drop_lets_go_and_does_not_catch_the_same_ledge_on_the_way_down() -> void:
	_world(2.4)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)
	w.input.press_crouch()
	w.step(1)
	w.input.release_crouch()
	assert_eq(_current(), MoveNames.FALLING)
	var seen := [MoveNames.FALLING]
	seen.append_array(_run(120, _until_walking))
	assert_does_not_have(seen, MoveNames.INTO_GRAB)
	assert_eq(_current(), MoveNames.WALKING)

func test_a_ledge_with_no_room_on_top_is_hung_from_but_not_pulled_onto() -> void:
	_world(2.4, false)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)
	w.input.set_move(0, 1)
	w.input.press_jump()
	w.step(60)
	assert_eq(_current(), MoveNames.GRAB)
	assert_lt(w.character.footing.y, 2.4 - w.config.body.crouch_height)

func test_a_top_that_rises_by_less_than_a_step_behind_its_lip_is_pulled_onto() -> void:
	_hang_on([[Vector3(0, 1.5, FACE_Z - 1.5), Vector3(6, 3, 3)], [Vector3(0, 3.055, FACE_Z - 1.65), Vector3(6, 0.11, 2.7)]])
	w.input.set_move(0, 1)
	_run(200, _until_walking)
	assert_eq(_current(), MoveNames.WALKING)
	assert_almost_eq(w.character.footing.y, 3.11, 0.02)

func test_a_railing_set_back_on_a_lip_that_stops_the_body_is_hung_from_and_climbed() -> void:
	_hang_on([[Vector3(0, 0.68, FACE_Z - 2.0), Vector3(6, 1.36, 4)], [Vector3(0, 2.45, FACE_Z - 0.19), Vector3(6, 0.06, 0.045)]])
	w.input.set_move(0, 1)
	_run(200, _until_walking)
	assert_lt(w.character.footing.z, FACE_Z - 0.25)
	assert_almost_eq(w.character.footing.y, 1.36, 0.05)

func test_a_fence_hung_from_is_climbed_over_and_never_stood_on() -> void:
	for depth: float in [0.06, 0.2]:
		_hang_on([[Vector3(0, 1.5, FACE_Z - depth / 2.0), Vector3(6, 3, depth)]])
		w.input.set_move(0, 1)
		var left := []
		for i in 200:
			w.step(1)
			if left.is_empty() or left[-1] != _current():
				left.append(_current())
		assert_eq(left.slice(0, 2), [MoveNames.GRAB, MoveNames.FALLING], "%.2f m deep" % depth)
		assert_lt(w.character.footing.z, FACE_Z - depth)
		assert_almost_eq(w.character.footing.y, 0.0, 0.05)

## The room where a climb would end does not answer for a ceiling on the way: that
## is one skin, and over it is all room.
func test_a_climb_is_asked_about_its_way_up_and_not_only_about_where_it_ends() -> void:
	for ceiling: bool in [false, true]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder", _only())
		if ceiling:
			w.ceiling(2.5)
		w.step(2)
		var c := w.character
		var upstairs := c.footing + Vector3(0, 3, -1)
		assert_true(c.body.fits_at(upstairs, 0.9), "there is room up there")
		assert_eq(c.way_over(c.footing, upstairs.y, upstairs, 0.9), not ceiling)

## A door frame standing 6 cm out from a wall that is one skin, with the room
## over the door behind it, as ME's levels are built.
func test_a_trim_with_the_wall_right_behind_it_is_not_caught() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", _only())
	w.box(Vector3(0, 1.1, FACE_Z - 1), Vector3(6, 2.2, 2))
	w.skin(FACE_Z - 0.06)
	w.step(2)
	assert_does_not_have(_jump_at_ledge(), MoveNames.INTO_GRAB)

func test_a_ledge_above_reach_is_not_caught() -> void:
	_world(4.5)
	w.input.set_move(0, 1)
	w.step(10)
	w.input.press_jump()
	var seen := _run(150, _until_walking)
	assert_does_not_have(seen, MoveNames.INTO_GRAB)
	assert_eq(_current(), MoveNames.WALKING)

func test_a_sloping_top_is_pulled_onto_from_its_side_and_the_body_ends_standing_on_the_slope() -> void:
	for degrees in [15.0, 30.0]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		var c := w.character
		# A ramp rising toward -Z, 4 m wide about x = 0, met from +X where its top is 2 m up.
		w.ramp(0, degrees, 14, 4, 0)
		w.place(Vector3(4, 0, -2 / tan(deg_to_rad(degrees))), PI / 2)
		w.input.set_move(0, 1)
		w.step(40)
		w.input.press_jump()
		var seen := {}
		var i := 0
		while i < 200 and not (c.grounded and c.footing.y > 1.5):
			w.step(1)
			seen[c.moves.current_name] = true
			i += 1
		assert_true(seen.has(MoveNames.GRAB) or seen.has(MoveNames.SPEED_VAULT), "%d degrees" % degrees)
		assert_eq(c.moves.current_name, MoveNames.WALKING, "%d degrees" % degrees)
		assert_gt(c.footing.y, 1.5, "%d degrees" % degrees)
		assert_eq(c.body.shape_height, c.standing_height, "%d degrees" % degrees)

# ---- The rest of the hang: jump off, shimmy, corners, the view's reach, a hard catch.

func test_round_either_corner_the_body_turns_with_the_swing_and_keeps_the_way_it_was_travelling() -> void:
	var corners := [
		["outside corner", [[Vector3(0, 1.2, FACE_Z - 1.5), Vector3(2, 2.4, 3)]]],
		["inside corner", [[Vector3(0, 1.2, FACE_Z - 1), Vector3(3, 2.4, 2)], [Vector3(2.5, 1.2, FACE_Z), Vector3(2, 2.4, 4)]]],
	]
	for corner: Array in corners:
		var kind: String = corner[0]
		_hang_on(corner[1])
		var c := w.character
		var square: float = c.moves.pose.facing
		w.input.set_move(1, 0)
		var i := 0
		while i < 300 and not _said("shimmy: %s" % kind):
			w.step(1)
			i += 1
		w.step(roundi((w.config.move(DfGrabMoveConfig) as DfGrabMoveConfig).corner_duration * 30))
		# Halfway round: a quarter turn half made, either way, still travelling right.
		var pose: DfMovePose = c.moves.pose
		assert_eq(pose.variant, "corner", kind)
		assert_lt(absf(absf(DfCharacter.wrap_angle(pose.facing - square)) - PI / 4), 0.15, kind)
		assert_eq(pose.side, 1, kind)

func test_jump_decides_by_the_view_near_the_wall_it_pulls_up_turned_away_it_pushes_off_backwards() -> void:
	_world(2.4)
	_jump_at_ledge()
	_turn(deg_to_rad(30), 10)
	w.input.press_jump()
	w.step(1)
	assert_eq(_current(), MoveNames.GRAB)
	assert_eq(_run(240, _until_walking), [MoveNames.GRAB, MoveNames.WALKING])
	assert_almost_eq(w.character.footing.y, 2.4, 0.05)

	_world(2.4)
	_jump_at_ledge()
	_turn(deg_to_rad(150), 30)
	w.input.press_jump()
	w.step(1)
	assert_eq(_current(), MoveNames.FALLING)
	# Off the wall (+Z) and up, not down the face.
	assert_gt(w.character.velocity.z, 0.0)
	assert_gt(w.character.velocity.y, 0.0)
	var seen := _run(180, _until_walking)
	assert_does_not_have(seen, MoveNames.INTO_GRAB)
	assert_gt(w.character.footing.z, FACE_Z + 1)

func test_the_strafe_keys_travel_the_hands_along_the_ledge_and_the_travel_is_the_walls_not_the_views() -> void:
	_hang_on([[Vector3(0, 1.2, FACE_Z - 1), Vector3(6, 2.4, 2)]])
	var c := w.character
	var start := c.footing
	# Looking 40 degrees to the left along the wall: right is still +X.
	_turn(deg_to_rad(40), 10)
	w.input.set_move(1, 0)
	w.step(60)
	var moved := c.footing - start
	assert_gt(moved.x, 0.3)
	assert_lt(absf(moved.y), 1e-3)
	assert_lt(absf(moved.z), 1e-3)
	assert_eq(_current(), MoveNames.GRAB)
	# Turned past the shimmy's band first, the same key does nothing. The turn
	# is made with the key up: held, it keeps the view near the wall.
	w.input.set_move(0, 0)
	_turn(deg_to_rad(80), 20)
	w.input.set_move(1, 0)
	var there := c.footing
	w.step(30)
	assert_lt((c.footing - there).length(), 1e-6)

func test_a_free_standing_walls_end_stops_the_shimmy_the_hands_hold_on() -> void:
	# A wall 2 m long and too thin to hang round its end.
	_hang_on([[Vector3(0, 1.2, FACE_Z - 0.1), Vector3(2, 2.4, 0.2)]])
	var c := w.character
	w.input.set_move(1, 0)
	w.step(240)
	assert_eq(_current(), MoveNames.GRAB)
	assert_false(_said("shimmy: outside corner"))
	# Stopped with the leading side short of the end, not hanging off it.
	assert_lt(c.footing.x, 1.0)
	assert_gt(c.footing.x, 0.2)
	# Still asked, but going nowhere: the body says it is hanging still, not travelling.
	assert_eq(c.moves.pose.side, 0)

## A fence standing on the lip: its wire set back, its posts out to the edge.
func test_the_hands_go_past_a_post_standing_on_the_lip_but_not_past_a_block() -> void:
	for wide: float in [0.1, 1.0]:
		_hang_on([[Vector3(0, 1.2, FACE_Z - 1), Vector3(8, 2.4, 2)],
			[Vector3(0.6 + wide / 2.0 + 0.3, 3.4, FACE_Z - 0.11), Vector3(wide, 2.0, 0.2)]])
		var c := w.character
		w.input.set_move(1, 0)
		w.step(240)
		assert_eq(_current(), MoveNames.GRAB)
		assert_eq(c.footing.x > 1.6, wide < 0.5, "%.1f wide: at %.2f" % [wide, c.footing.x])

func test_an_outside_corner_is_rounded_onto_the_side_face_and_the_travel_carries_on_along_it() -> void:
	# A block 2 m wide, 3 m deep: its east face at x = 1 runs back from the corner.
	_hang_on([[Vector3(0, 1.2, FACE_Z - 1.5), Vector3(2, 2.4, 3)]])
	var c := w.character
	assert_true(_strafe_round("outside corner"))
	assert_eq(_current(), MoveNames.GRAB)
	assert_gt(c.footing.x, 1.0)
	assert_lt(c.footing.z, FACE_Z)
	var round_at := c.footing
	w.step(120)
	# Same key, onward along the new face: away from the corner, toward -Z.
	assert_lt(c.footing.z, round_at.z - 0.3)
	assert_lt(absf(c.footing.x - round_at.x), 1e-3)

func test_an_inside_corner_turns_onto_the_wall_met_sideways_when_it_carries_the_same_ledge() -> void:
	# The face at FACE_Z, and a block standing out of it at x = 1.5 with its top at the same height.
	_hang_on([
		[Vector3(0, 1.2, FACE_Z - 1), Vector3(3, 2.4, 2)],
		[Vector3(2.5, 1.2, FACE_Z), Vector3(2, 2.4, 4)],
	])
	var c := w.character
	assert_true(_strafe_round("inside corner"))
	assert_eq(_current(), MoveNames.GRAB)
	# On the new face (x = 1.5, facing -X), out in front of the old one.
	assert_lt(c.footing.x, 1.5)
	assert_gt(c.footing.z, FACE_Z)

func test_hanging_the_view_stops_short_of_the_wall_behind() -> void:
	_world(2.4)
	_jump_at_ledge()
	var c := w.character
	var grab: DfGrabMoveConfig = w.config.move(DfGrabMoveConfig)
	_turn(deg_to_rad(200), 40)
	assert_almost_eq(absf(DfCharacter.wrap_angle(c.yaw)), deg_to_rad(grab.hang_look_yaw_deg), 0.005)

func test_a_ledge_caught_after_a_hard_landings_fall_is_hung_from_with_no_control_until_the_lockout_lets_go() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", _only())
	w.box(Vector3(0, 1.2, FACE_Z - 1), Vector3(6, 2.4, 2))
	# Dropped from high up, right against the face.
	w.place(Vector3(0, 2.4 + w.config.landing.hard_height + 1, FACE_Z + 0.45))
	_run(200, func() -> bool: return _current() == MoveNames.GRAB)
	assert_eq(_current(), MoveNames.GRAB)
	var lockout: float = (w.config.move(DfGrabMoveConfig) as DfGrabMoveConfig).hard_catch_lockout
	w.input.set_move(0, 1)
	w.step(floori(lockout * 60) - 5)
	assert_eq(_current(), MoveNames.GRAB)
	assert_eq(w.character.moves.cue, DfCue.Kind.HELPLESS)
	w.step(10)
	assert_ne(w.character.moves.cue, DfCue.Kind.HELPLESS)
	assert_has(_run(240, _until_walking), MoveNames.WALKING)

func test_asking_for_a_shimmy_with_the_view_turned_along_the_ledge_walks_the_view_back_to_the_wall() -> void:
	_world(3.0)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)
	var c := w.character
	var square := c.yaw
	var off := func() -> float: return absf(DfCharacter.wrap_angle(c.yaw - square))
	# A glance along the ledge, then asking to travel.
	_turn(deg_to_rad(80), 20)
	assert_gt(off.call(), deg_to_rad(70))
	w.input.set_move(1, 0)
	w.step(60)
	assert_eq(_current(), MoveNames.GRAB)
	assert_lt(off.call(), deg_to_rad(46))
	# Letting go of the key leaves the view where it was brought.
	w.input.set_move(0, 0)
	w.step(10)
	assert_lt(off.call(), deg_to_rad(46))

func test_a_ledge_beside_the_axis_but_in_front_of_the_body_is_caught() -> void:
	for side in [1.0, -1.0]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder", _only())
		# Its near end is 0.2 m to the side of the line the body runs along.
		w.box(Vector3(side * 1.2, 2.9, FACE_Z - 1), Vector3(2, 0.2, 2))
		w.step(2)
		_jump_at_ledge()
		assert_eq(_current(), MoveNames.GRAB)

func test_a_ledge_a_wall_led_to_may_be_caught_and_one_behind_its_face_may_not() -> void:
	_world(2.4)
	var c := w.character
	# A wall touched on the right, its face a body's half width away.
	c.note_wall_contact(Vector3.LEFT, 1, 1.0)
	var face: float = c.body.shape_half_width
	assert_false(c.recent_wall_refuses_climb_onto(c.body.position + Vector3(face * 0.5, 1, -1)))
	assert_true(c.recent_wall_refuses_climb_onto(c.body.position + Vector3(face * 1.5, 1, -1)))

## A crate on the floor upstairs, right over the body's head.
func test_a_crate_over_the_ceiling_is_not_caught_through_it() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", _only())
	w.box(Vector3(0, 2.5, -0.9), Vector3(1, 0.6, 1))
	w.step(2)
	assert_not_null(DfLedgeQuery.query(w.character.probes, 1.2, 3.0, 1.0), "the crate is a ledge without a ceiling")
	w.ceiling(2.2)
	w.step(2)
	assert_null(DfLedgeQuery.query(w.character.probes, 1.2, 3.0, 1.0))

func test_the_turn_key_looks_back_from_a_hang_and_the_hands_stay() -> void:
	_world(2.4)
	_jump_at_ledge()
	assert_eq(_current(), MoveNames.GRAB)
	var c := w.character
	var at := c.footing
	var reach := deg_to_rad((w.config.move(DfGrabMoveConfig) as DfGrabMoveConfig).hang_look_yaw_deg)
	w.input.press_turn()
	w.step(30)
	assert_eq(_current(), MoveNames.GRAB)
	assert_almost_eq(c.footing, at, Vector3.ONE * 1e-3)
	# The wall is ahead at yaw 0; over the right shoulder.
	assert_almost_eq(DfCharacter.wrap_angle(c.yaw), -reach, 1e-3)
	w.input.press_jump()
	w.step(1)
	assert_ne(_current(), MoveNames.GRAB)
	assert_gt(c.velocity.z, 0.0)


## A railing under a ceiling, with something over its top that leaves no room to
## stand there, and a floor behind it that does.
func test_a_railing_under_a_low_ceiling_is_climbed_over_to_the_floor_behind() -> void:
	_hang_on([[Vector3(0, 1.5, FACE_Z - 0.05), Vector3(6, 3, 0.1)], [Vector3(0, 0.95, FACE_Z - 2.6), Vector3(6, 1.9, 5)],
		[Vector3(0, 5.3, FACE_Z - 2.0), Vector3(6, 2, 6)]])
	w.input.set_move(0, 1)
	_run(200, _until_walking)
	assert_eq(_current(), MoveNames.WALKING)
	assert_lt(w.character.footing.z, FACE_Z - 0.3)
	assert_almost_eq(w.character.footing.y, 1.9, 0.05)

## An air wall standing on the ledge, a hand's breadth over its top, hides neither
## the face nor the top from the hands, and still stops the climb.
func test_a_ledge_under_a_no_interaction_volume_is_caught() -> void:
	_world(2.4)
	w.box(Vector3(0, 2.52 + 1.5, FACE_Z - 1), Vector3(6, 3, 2)).add_to_group(DfSurfaces.NO_INTERACTION)
	assert_has(_jump_at_ledge(), MoveNames.GRAB)
	w.input.set_move(0, 1)
	_run(120)
	assert_eq(_current(), MoveNames.GRAB)


## A hook on a crane: what the hands have hold of takes the body with it, through
## the hang and the whole climb, and leaves it its velocity when it is let go.
func test_a_ledge_that_moves_carries_the_hang_and_the_climb_onto_it() -> void:
	for velocity: Vector3 in [Vector3(2, 0, 0), Vector3(0, -0.3, 0), Vector3(1, 2, 1)]:
		for drops in [false, true]:
			DfWorld.drop(w)
			w = DfWorld.make(self, "cylinder", _only())
			var block := w.box(Vector3(0, 1.4, FACE_Z - 1), Vector3(6, 2.8, 2))
			w.step(2)
			_jump_at_ledge()
			assert_eq(_current(), MoveNames.GRAB)
			var c := w.character
			var ride := func(ticks: int) -> void:
				for i in ticks:
					block.position += velocity * DfWorld.TICK
					block.force_update_transform()
					w.step(1)
			var hung: Vector3 = c.footing - block.position
			ride.call(60)
			assert_eq(_current(), MoveNames.GRAB, "held on at %s" % velocity)
			assert_almost_eq(c.footing - block.position, hung, Vector3.ONE * 0.01, "still under the lip at %s" % velocity)
			if drops:
				w.input.press_crouch()
				ride.call(1)
				assert_almost_eq(c.velocity.x, velocity.x, 0.1, "let go at its speed")
				w.input.release_crouch()
				continue
			w.input.set_move(0, 1)
			ride.call(2)
			w.input.set_move(0, 0)
			for i in 120:
				ride.call(1)
				if _until_walking():
					break
			assert_true(_until_walking(), "climbed at %s: %s" % [velocity, _current()])
			ride.call(10)
			assert_almost_eq(c.footing.y - block.position.y, 1.4, 0.05, "stands on top at %s" % velocity)
			assert_true(c.grounded)
