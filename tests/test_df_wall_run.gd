extends ParkourTest

# dfgk packages/parkour/test/wall-run-move.test.ts.

## The wall's face is at x = FACE, on the right of a body at the origin facing
## -Z, with the shape's side 5 cm off it.
const FACE := 0.45

var w: DfWorld

func before_each() -> void:
	w = null

## A world with a 4 m wall on the right running from z = 2 to z = 2 - `length`;
## none when `length` is 0.
func _world(length: float) -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [DfWallRunMove]})
	if length > 0.0:
		w.box(Vector3(FACE + 0.5, 2, 2 - length / 2.0), Vector3(1, 4, length))
	w.input.set_move(0, 1)
	return w

## Steps one tick and appends the move to `seen` when it changes.
func _step(seen: Array) -> StringName:
	w.step(1)
	var now := w.character.moves.current_name
	if seen.is_empty() or seen.back() != now:
		seen.append(now)
	return now

## Runs ahead for `ticks`, presses jump, and steps until back on the ground:
## {seen, air_ticks}.
func _jump_after(ticks: int, seen: Array = []) -> Dictionary:
	w.step(ticks)
	assert_eq(w.character.moves.current_name, MoveNames.WALKING)
	w.input.press_jump()
	var air_ticks := 0
	for i in 300:
		_step(seen)
		if w.character.grounded:
			break
		air_ticks += 1
	return {seen = seen, air_ticks = air_ticks}

func _onto_the_wall() -> void:
	w.step(90)
	w.input.press_jump()
	var i := 0
	while i < 30 and w.character.moves.current_name != MoveNames.WALL_RUN:
		w.step(1)
		i += 1

func test_a_jump_alongside_a_wall_at_speed_runs_along_it_and_stays_up_longer_than_with_no_wall() -> void:
	_world(60)
	var beside := _jump_after(90)
	assert_has(beside.seen, MoveNames.WALL_RUN)
	_world(0)
	var open := _jump_after(90)
	assert_does_not_have(open.seen, MoveNames.WALL_RUN)
	assert_gt(beside.air_ticks, open.air_ticks)

func test_the_run_lets_go_where_the_wall_ends() -> void:
	var end := -12.0
	_world(2 - end)
	w.step(60)
	assert_gt(w.character.footing.z, end + 4)
	w.input.press_jump()
	var seen: Array = []
	var left_at := NAN
	var i := 0
	while i < 300 and is_nan(left_at):
		var was := w.character.moves.current_name
		var now := _step(seen)
		if was == MoveNames.WALL_RUN and now != MoveNames.WALL_RUN:
			left_at = w.character.footing.z
		i += 1
	assert_has(seen, MoveNames.WALL_RUN)
	assert_false(w.character.grounded)
	# Let go within a body's width of the end, not before it and not long after.
	assert_lt(left_at, end + 0.1)
	assert_gt(left_at, end - 1)

func test_a_jump_press_during_the_run_kicks_the_body_off_the_wall() -> void:
	_world(60)
	_onto_the_wall()
	assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	w.step(10)
	assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	var x := w.character.footing.x
	w.input.press_jump()
	w.step(1)
	assert_eq(w.character.moves.current_name, MoveNames.JUMP)
	# The wall is at +x: away from it is -x.
	assert_lt(w.character.velocity.x, 0.0)
	assert_gt(w.character.velocity.y, 0.0)
	w.step(15)
	assert_lt(w.character.footing.x, x - 0.1)

## Runs the wall, optionally presses turn, jumps the next tick; the speed
## straight off the wall.
func _kick_out(turn: bool) -> float:
	_world(60)
	_onto_the_wall()
	w.step(10)
	if turn:
		w.input.press_turn()
		w.step(1)
		assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	w.input.press_jump()
	w.step(1)
	assert_eq(w.character.moves.current_name, MoveNames.JUMP)
	return -w.character.velocity.x

func test_the_turn_key_on_the_wall_sweeps_the_view_off_it_and_the_kick_goes_out_as_if_looked_at_squarely() -> void:
	var plain := _kick_out(false)
	var turned := _kick_out(true)
	# Alongside the wall the plain kick barely pushes out; turned, it is the full push.
	assert_gt(turned, plain + 2)
	w.step(20)
	# The wall is at +x: facing off it is facing -x, a yaw of +90 degrees.
	assert_lt(absf(absf(w.character.yaw) - PI / 2.0), 0.2)

## Runs, lands off the run, waits `wait` ticks on the ground and jumps again
## beside the same wall: {seen, refused}.
func _again(wait: int) -> Dictionary:
	_world(80)
	var first := _jump_after(60)
	assert_has(first.seen, MoveNames.WALL_RUN)
	assert_eq(w.character.moves.current_name, MoveNames.WALKING)
	var seen: Array = []
	var refused := false
	w.step(wait)
	w.input.press_jump()
	for i in 120:
		_step(seen)
		for o: Dictionary in w.character.telemetry.offers:
			if o.move == MoveNames.WALL_RUN and String(o.refusal).contains("wall just left"):
				refused = true
		if w.character.grounded and i > 2:
			break
	return {seen = seen, refused = refused}

func test_the_same_wall_is_not_run_again_on_the_same_side_until_the_lockout_has_passed() -> void:
	# Past the move's own short cooldown, inside the lockout.
	var soon := _again(20)
	assert_has(soon.seen, MoveNames.JUMP)
	assert_does_not_have(soon.seen, MoveNames.WALL_RUN)
	assert_true(soon.refused)
	var later := _again(90)
	assert_has(later.seen, MoveNames.WALL_RUN)

func test_a_jump_straight_at_a_wall_is_not_a_wall_run() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [DfWallRunMove]})
	w.box(Vector3(0, 2, -12.5), Vector3(8, 4, 1)) # face at z = -12
	w.input.set_move(0, 1)
	while w.character.footing.z > -9.5:
		w.step(1)
	w.input.press_jump()
	var seen: Array = []
	var nearest := INF
	for i in 120:
		_step(seen)
		nearest = minf(nearest, w.character.footing.z + 12)
		if w.character.grounded and i > 2:
			break
	assert_has(seen, MoveNames.JUMP)
	assert_lt(nearest, w.character.body.shape_half_width + 0.1)
	assert_does_not_have(seen, MoveNames.WALL_RUN)

func _turn(radians: float) -> void:
	var pixels := -radians / w.config.view.mouse_sensitivity / 5.0
	for i in 5:
		w.input.look(pixels, 0)
		w.step(1)

func test_on_the_wall_the_view_turns_away_from_it_but_not_into_it() -> void:
	_world(60)
	_onto_the_wall()
	assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	# Running along -Z (yaw 0) with the wall on the right: right is into it.
	_turn(deg_to_rad(-40))
	assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	assert_gt(w.character.yaw, -0.02)
	# Left is away from it, and free.
	_turn(deg_to_rad(80))
	assert_eq(w.character.moves.current_name, MoveNames.WALL_RUN)
	assert_gt(w.character.yaw, deg_to_rad(70))

func test_round_a_pillar_the_view_is_carried_smoothly_and_the_flat_faces_of_its_collider_cost_no_speed() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [DfWallRunMove]})
	w.pillar(FACE + 2, -20, 2, 5)
	w.place(Vector3(0, 0, -8), 0)
	w.input.set_move(0, 1)
	var c := w.character
	var i := 0
	while i < 300 and c.footing.z > -18.6:
		w.step(1)
		i += 1
	w.input.press_jump()
	var ticks := 0
	var sharpest := 0.0
	var began := 0.0
	var slowest := 0.0
	for j in 120:
		var yaw := c.yaw
		w.step(1)
		if c.moves.current_name != MoveNames.WALL_RUN:
			continue
		if ticks == 0:
			began = c.horizontal_speed
		ticks += 1
		# The first ticks are the reach closing in on the approach's own angle.
		if ticks > 10:
			sharpest = maxf(sharpest, absf(c.yaw - yaw))
		if ticks == 40:
			slowest = c.horizontal_speed
	# Round the curve without leaving the wall, and still at speed.
	assert_gt(ticks, 40)
	assert_lt(sharpest, deg_to_rad(4.0))
	assert_gt(slowest, began * 0.9)

## Jumps at a wall ahead whose face is `off` degrees from head-on.
func _slanted(off: float, height: float) -> Array:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, height / 2.0, -10), Vector3(40, height, 1), 0.0, deg_to_rad(off))
	w.input.set_move(0, 1)
	var seen: Array = []
	while w.character.footing.z > -7.0:
		_step(seen)
	w.input.press_jump()
	for i in 60:
		_step(seen)
	return seen

func test_no_approach_angle_between_the_climb_and_the_run_is_left_unanswered() -> void:
	for off: float in [20.0, 32.0, 36.0, 45.0, 55.0, 58.0, 65.0]:
		var seen := _slanted(off, 5.0)
		assert_has(seen, MoveNames.WALL_CLIMB if off < 33.0 else MoveNames.WALL_RUN, "%.0f degrees off head-on" % off)

func test_a_wall_hung_clear_of_the_floor_is_run_along_to_its_end() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	# Its lower edge 0.6 m up: over the feet, under the height a run attaches at.
	w.box(Vector3(FACE + 0.5, 1.7, -13), Vector3(1, 2.2, 30))
	w.input.set_move(0, 1)
	var seen: Array = []
	_jump_after(90, seen)
	assert_eq(seen.count(MoveNames.WALL_RUN), 1)
	var ticks := 0
	_world(0)
	w.box(Vector3(FACE + 0.5, 1.7, -13), Vector3(1, 2.2, 30))
	_onto_the_wall()
	while w.character.moves.current_name == MoveNames.WALL_RUN:
		w.step(1)
		ticks += 1
	assert_gt(ticks, 20)

func test_a_jump_along_a_wall_rises_before_the_run_and_a_railing_is_never_run_on() -> void:
	for height: float in [1.3, 1.7, 4.0]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		w.box(Vector3(FACE + 0.5, height / 2.0, -28), Vector3(1, height, 60))
		w.input.set_move(0, 1)
		w.step(60)
		var ground := w.character.footing.y
		w.input.press_jump()
		var began := NAN
		for i in 90:
			w.step(1)
			if w.character.moves.current_name == MoveNames.WALL_RUN:
				began = w.character.footing.y - ground
				break
		if height < 1.9:
			assert_true(is_nan(began), "a wall of %.1f m" % height)
		else:
			assert_gt(began, 0.3)
