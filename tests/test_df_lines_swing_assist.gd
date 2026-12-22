extends ParkourTest

# dfgk packages/parkour/test/swing-assist.test.ts: a swing release carried onto
# the next line ahead, or steered onto a ledge it would just miss.

var w: DfWorld

func before_each() -> void:
	w = null

func _bar(z: float) -> Dictionary:
	return {kind = "swing", points = [Vector3(-1.5, 7, z), Vector3(1.5, 7, z)], reach = 1.2}

## Builds the course: a 4 m deck, a gap, the far deck at `top`. Returns the run:
## Callable(mark, exit, margin) -> {moves, launch, height}. The runner jumps
## `mark` metres before the deck's end and lets go of a bar `exit` ticks after
## catching it.
func _course(records: Array, gap: float, top: float = 4.0) -> Callable:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	var c := w.character
	w.box(Vector3(0, 2, -3.5), Vector3(10, 4, 13))
	var thickness := 4.0 if top == 4.0 else 0.5
	w.box(Vector3(0, top - thickness / 2.0, -16.5 - gap), Vector3(10, thickness, 13))
	var lines := DfLines.install(c, records)
	# The tangent itself: the gaps below are measured for it.
	c.config.move(DfLineMoveConfig).swing_pkg_launch = false
	c.config.move(DfLineMoveConfig).swing_launch_min = 0.0
	c.config.move(DfLineMoveConfig).swing_launch_max = 90.0
	return func(mark: float, exit: int, margin: float = 0.4) -> Dictionary:
		c.config.move(DfLineMoveConfig).swing_grab_margin = margin
		w.place(Vector3(0, 4, 0))
		lines.reset()
		w.input.set_move(0, 1)
		var moves: Array = []
		var launch := Vector3.ZERO
		var jumped := false
		var held := 0
		for tick in 600:
			var move := c.moves.current_name
			if moves.is_empty() or move != moves.back():
				moves.append(move)
				held = 0
			w.input.release_jump()
			if not jumped and -c.footing.z >= 10.0 - mark:
				w.input.press_jump()
				jumped = true
			if move == MoveNames.SWING:
				if held == exit:
					w.input.press_jump()
				held += 1
			w.step(1)
			if move == MoveNames.SWING and c.moves.current_name == MoveNames.JUMP:
				launch = c.velocity
			if jumped and c.grounded and -c.footing.z > 10.0:
				break
		return {moves = moves, launch = launch, height = c.footing.y}

## Needs Grab and IntoGrab: the assist steers only toward a ledge a grab can take.
func _near_miss(gap: float) -> void:
	var run := _course([_bar(-10.0 - gap / 2.0)], gap)
	if not w.character.moves.has(MoveNames.GRAB) or not w.character.moves.has(MoveNames.INTO_GRAB):
		pending("needs Grab and IntoGrab")
		return
	var plain: Dictionary = run.call(0.2, 46, 0.0)
	var aided: Dictionary = run.call(0.2, 46)
	assert_eq(MoveNames.GRAB in plain.moves, gap == 9.25)
	assert_eq(MoveNames.GRAB in aided.moves, gap != 11.0)
	var change: float = (plain.launch as Vector3).distance_to(aided.launch)
	assert_eq(change > 0.0, gap == 10.0)
	assert_lte(change, 0.5)

func test_only_a_near_miss_gets_a_bounded_impulse_across_9_25_m() -> void:
	_near_miss(9.25)

func test_only_a_near_miss_gets_a_bounded_impulse_across_10_m() -> void:
	_near_miss(10.0)

func test_only_a_near_miss_gets_a_bounded_impulse_across_11_m() -> void:
	_near_miss(11.0)

func test_successive_jumps_catch_both_bars_before_landing() -> void:
	var run := _course([_bar(-14.5), _bar(-19.5), _bar(-24.5)], 19.0)
	var result: Dictionary = run.call(0.75, 19)
	assert_eq((result.moves as Array).count(MoveNames.SWING), 3)
	assert_almost_eq(float(result.height), 4.0, 0.05)

func test_the_next_grip_can_be_a_ladder_with_empty_space_below_it() -> void:
	var run := _course([_bar(-14.5), {kind = "ladder", points = [Vector3(0, 5.2, -19.5), Vector3(0, 10, -19.5)]}], 9.5, 10.0)
	var result: Dictionary = run.call(0.75, 19)
	assert_has(result.moves, MoveNames.LADDER)
	assert_almost_eq(float(result.height), 10.0, 0.05)

## As the tutorial's: further off than ME looks, to one side, and no higher than
## the bar. Every tick of a swing forward has to do.
func test_a_ladder_off_to_the_side_is_reached_whenever_in_the_forward_swing_jump_is_pressed() -> void:
	for exit: int in [2, 8, 16, 24, 32, 40]:
		var run := _course([_bar(-14.5), {kind = "ladder", points = [Vector3(1.6, 3.8, -21.3), Vector3(1.6, 7, -21.3)]}], 11.3, 10.0)
		w.character.config.move(DfLineMoveConfig).swing_launch_min = 30.0
		w.character.config.move(DfLineMoveConfig).swing_launch_max = 45.0
		var result: Dictionary = run.call(0.75, exit)
		assert_has(result.moves, MoveNames.LADDER, "let go after %d" % exit)

func test_a_low_barrier_blocks_the_body_arc_even_when_the_grip_ray_is_clear() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	var c := w.character
	c.config.move(DfLineMoveConfig).swing_pkg_launch = false
	var records := [_bar(0.0), _bar(-5.0)]
	DfLines.install(c, records)
	w.place(Vector3(0, 5, 0))
	var paths: Array = records.map(func(r: Dictionary) -> DfLinePath: return DfLinePath.new(r))
	var attempt := func() -> Variant:
		return DfSwingAssist.transfer_velocity(c, paths, paths[0], Vector3(0, 7, 0), c.forward,
			c.config.move(DfLineMoveConfig))
	assert_not_null(attempt.call())
	w.box(Vector3(0, 3.4, -2), Vector3(4, 6.8, 0.2))
	assert_null(attempt.call())
