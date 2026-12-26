extends ParkourTest

# dfgk packages/parkour/test/spring-board-move.test.ts.

## The first tier's near face, metres along -Z.
const FACE := -3.0

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh(options: Dictionary = {}) -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", options)
	return w

## A 0.64 m tier 1 m deep, then a 1.24 m tier: the two plants of a spring board.
static func _two_tiers(t: DfWorld) -> void:
	t.box(Vector3(0, 0.32, FACE - 0.5), Vector3(4, 0.64, 1))
	t.box(Vector3(0, 0.62, FACE - 2), Vector3(4, 1.24, 2))

## Starts the feet `start` metres short of FACE, runs ahead if `run`, and
## presses jump once the feet are `press_at` metres short of it. `during` runs
## each tick SpringBoard has the body. Returns {seen, peak_y, hand_off, refusals}.
func _attempt(obstacle: Callable, opts: Dictionary) -> Dictionary:
	var spring_board: bool = opts.get("spring_board", true)
	_fresh({configure = func(config: DfTraversalConfig) -> void:
		# Out of reach of everything: the same press is then a plain jump.
		if not spring_board:
			(config.move(DfSpringBoardMoveConfig) as DfSpringBoardMoveConfig).trigger_distance = 0.0})
	obstacle.call(w)
	w.place(Vector3(0, 0, FACE + float(opts.get("start", 8.0))))
	w.step(2)
	var c := w.character
	if opts.get("run", true):
		w.input.set_move(0, 1)
	var out := {seen = [c.moves.current_name], peak_y = -INF, hand_off = null, refusals = []}
	var pressed := false
	var during: Callable = opts.get("during", Callable())
	for i in 400:
		# The footing is single precision: a start exactly at the press point
		# reads a hair short of it.
		if not pressed and c.footing.z <= FACE + float(opts.press_at) + 1e-5:
			w.input.press_jump()
			pressed = true
		if c.moves.current_name == MoveNames.SPRING_BOARD and during.is_valid():
			during.call()
		w.step(1)
		for o: Dictionary in c.telemetry.offers:
			if o.move == MoveNames.SPRING_BOARD and o.refusal != "":
				out.refusals.append(o.refusal)
		var now := c.moves.current_name
		var was: StringName = out.seen.back()
		if was != now:
			out.seen.append(now)
			if was == MoveNames.SPRING_BOARD:
				out.hand_off = c.velocity
		out.peak_y = maxf(out.peak_y, c.footing.y)
		if pressed and c.grounded and now != MoveNames.SPRING_BOARD and i > 10 and out.seen.size() > 1:
			break
	return out

func test_a_jump_pressed_short_of_two_tiers_steps_up_and_is_thrown_higher_than_a_jump_could_go() -> void:
	var board := _attempt(_two_tiers, {press_at = 1.5})
	assert_eq(board.seen[1], MoveNames.SPRING_BOARD)
	# Handed over at the apex.
	assert_eq(board.seen[2], MoveNames.FALLING)
	assert_lte(board.hand_off.y, 0.0)
	# The same press with the spring board refused is a plain jump.
	var plain := _attempt(_two_tiers, {press_at = 1.5, spring_board = false})
	assert_eq(plain.seen[1], MoveNames.JUMP)
	assert_gt(board.peak_y, plain.peak_y + 1.0)

func test_from_a_standstill_the_walk_up_is_driven_and_the_press_still_reaches_the_plants() -> void:
	var run := _attempt(_two_tiers, {start = 1.2, press_at = 1.2, run = false})
	assert_eq(run.seen[1], MoveNames.SPRING_BOARD)
	assert_gt(run.peak_y, 2.5)

func test_one_tier_alone_or_two_out_of_reach_is_a_plain_jump() -> void:
	var single := _attempt(func(t: DfWorld) -> void: t.box(Vector3(0, 0.32, FACE - 0.5), Vector3(4, 0.64, 1)), {press_at = 1.5})
	assert_eq(single.seen[1], MoveNames.JUMP)
	assert_has(single.refusals, "no two plants ahead")
	var far := _attempt(_two_tiers, {press_at = DfSpringBoardMoveConfig.new().trigger_distance + 0.6})
	assert_eq(far.seen[1], MoveNames.JUMP)

func test_two_bare_poles_thinner_than_the_body_are_a_spring_board() -> void:
	var run := _attempt(func(t: DfWorld) -> void:
		t.pillar(0, FACE - 0.1, 0.1, 0.64)
		t.pillar(0, FACE - 1.2, 0.1, 1.24), {press_at = 1.5})
	assert_eq(run.seen[1], MoveNames.SPRING_BOARD)
	assert_eq(run.seen[2], MoveNames.FALLING)

func test_a_pipe_clear_of_the_ground_and_a_thin_rail_behind_it_are_a_spring_board() -> void:
	for spacing: float in [0.9, 1.0, 1.25, 1.35]:
		var seen: Array = _attempt(func(t: DfWorld) -> void:
			t.box(Vector3(0, 0.44, FACE - 0.08), Vector3(6, 0.15, 0.15))
			t.box(Vector3(0, 1.4, FACE - 0.08 - spacing), Vector3(6, 0.08, 0.08)), {press_at = 1.0}).seen
		assert_has(seen, MoveNames.SPRING_BOARD, "%.2f m apart" % spacing)

func test_two_points_up_one_ramp_met_from_its_side_are_a_plain_jump() -> void:
	# Over the ramp's side face its edge stands at the first plant's height, and
	# a point further up the same slope at the second's: no tier between them.
	for turn in [0.0, 17.0]:
		_fresh()
		var c := w.character
		# A 30-degree ramp rising toward -Z, 4 m wide about x = 0, met from +X
		# where its edge is 0.64 m up.
		w.ramp(0, 30, 10, 4, 0)
		w.place(Vector3(5, 0, -0.64 / tan(PI / 6.0)), PI / 2.0 - deg_to_rad(turn))
		w.step(2)
		w.input.set_move(0, 1)
		var seen: Array = [c.moves.current_name]
		for i in 200:
			if c.footing.x <= 3.3 and seen.size() == 1:
				w.input.press_jump()
			w.step(1)
			if seen.back() != c.moves.current_name:
				seen.append(c.moves.current_name)
			if seen.size() > 2:
				break
		assert_gt(seen.size(), 1, "turn %s: it never left the ground" % turn)
		assert_does_not_have(seen, MoveNames.SPRING_BOARD, "turn %s" % turn)

func test_no_room_to_stand_on_the_second_tier_is_a_plain_jump() -> void:
	var run := _attempt(func(t: DfWorld) -> void:
		_two_tiers(t)
		t.box(Vector3(0, 1.24 + 1.0 + 0.25, FACE - 2), Vector3(4, 0.5, 2)), {press_at = 1.5})
	assert_eq(run.seen[1], MoveNames.JUMP)
	assert_has(run.refusals, "no room on the second plant")

## A platform 3.6 m up, thinner than the vault's looks are apart, with a beam under
## its edge and a deck a little over it: the throw carries the body onto it.
func test_the_throw_carries_the_body_onto_a_thin_platform_and_not_to_a_hang() -> void:
	for deck: float in [0.0, 0.08]:
		var run := _attempt(func(t: DfWorld) -> void:
			_two_tiers(t)
			t.box(Vector3(0, 3.55, FACE - 5.2), Vector3(4, 0.1, 4))
			if deck > 0.0:
				t.box(Vector3(0, 3.6 + deck / 2.0, FACE - 5.35), Vector3(4, deck, 4)), {press_at = 1.5})
		assert_has(run.seen, MoveNames.SPEED_VAULT, "%s" % [run.seen])
		assert_does_not_have(run.seen, MoveNames.GRAB)
		assert_gt(w.character.footing.y, 3.5)

func test_the_throw_goes_where_the_view_points_at_the_launch_not_along_the_plants() -> void:
	var state := {turned = false}
	var run := _attempt(_two_tiers, {press_at = 1.5, during = func() -> void:
		if state.turned:
			return
		state.turned = true
		w.input.set_move(0, 0)
		w.input.look(PI / w.config.view.mouse_sensitivity, 0)})
	assert_eq(run.seen[1], MoveNames.SPRING_BOARD)
	# Facing -Z at the press; turned round, the body is thrown back toward +Z.
	assert_gt(run.hand_off.z, 0.0)

func test_a_strafe_key_held_dodges_though_a_spring_board_is_ahead() -> void:
	_fresh()
	_two_tiers(w)
	w.place(Vector3(0, 0, FACE + 1.0))
	w.step(2)
	w.input.set_move(-1, 0)
	w.input.press_jump()
	w.step(1)
	assert_eq(w.character.moves.current_name, MoveNames.DODGE_JUMP)

## A crate at the second plant's height stands right beside the first tier, and a
## post stands where the second plant would be straight ahead.
func test_clutter_beside_the_plants_does_not_stop_a_spring_board() -> void:
	var cluttered := func(t: DfWorld) -> void:
		_two_tiers(t)
		t.box(Vector3(0.45, 0.6, FACE - 0.3), Vector3(0.4, 1.2, 0.6))
		t.box(Vector3(0.2, 1.5, FACE - 1.6), Vector3(0.1, 3, 0.1))
	assert_has(_attempt(cluttered, {press_at = 1.5}).seen, MoveNames.SPRING_BOARD)
