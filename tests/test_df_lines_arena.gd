extends ParkourTest

# The lines mod in the df arena: every station of the lines course, run by the
# df player from its start with scripted input, takes the body onto its
# apparatus and off it again where the course means it to land. The lines are
# read from the arena's own records (DfLevelData) through the player, as in
# play.

const ARENA := "res://scenes/generated/df_arena.tscn"
## Each station's start, on the arena's x lanes (tools/df_arena_builder.gd
## _course_lines); every station's own coordinates are measured from its start,
## which is at z = -21.
const STATION_Z := -21.0

var arena: DfArena
var input: DfScriptedInputSource

func before_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	arena = load(ARENA).instantiate()
	arena.capture_mouse = false
	add_child_autofree(arena)
	await step(2)
	input = DfScriptedInputSource.new()
	_player().use_input_source(input)

func after_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)

func _player() -> PlayerDf:
	return arena.player as PlayerDf

## Starts at the station on lane `x`, facing -Z.
func _start(x: float) -> void:
	var exits: Array = arena.get_node("Courses/lines").get_meta(DfLevelData.META_COURSE)["exits"]
	var index := -1
	for i in exits.size():
		if absf((exits[i] as Vector3).x - x) < 0.01 and absf((exits[i] as Vector3).z - STATION_Z) < 0.01:
			index = i
	assert_gt(index, -1, "no start on lane %s" % x)
	arena.travel_to("lines", index)
	await step(5)

## The footing relative to the station's start.
func _local(x: float) -> Vector3:
	return _player().character.footing - Vector3(x, 0.0, STATION_Z)

## Holds forward for up to `ticks` ticks; jumps as the feet pass z = `mark`
## (station coordinates; NAN for no jump) and again `release` ticks after each
## catch of a bar. Returns the moves seen, in order.
func _run(x: float, ticks: int, mark: float = NAN, release: int = 19, until_walking_past: float = INF) -> Array:
	var c := _player().character
	var seen: Array = []
	var jumped := false
	var held := 0
	input.set_move(0, 1)
	for i in ticks:
		var move := c.moves.current_name
		if seen.is_empty() or seen.back() != move:
			seen.append(move)
			held = 0
		input.release_jump()
		if not jumped and not is_nan(mark) and _local(x).z <= mark:
			input.press_jump()
			jumped = true
		if move == MoveNames.SWING:
			if held == release:
				input.press_jump()
			held += 1
		await step(1)
		if c.grounded and c.moves.current_name == MoveNames.WALKING and _local(x).z < until_walking_past:
			break
	return seen

func test_ladder_climbs_to_the_top_deck() -> void:
	await _start(-39.0)
	var seen: Array = await _run(-39.0, 900, NAN, 19, -10.0)
	assert_has(seen, MoveNames.LADDER)
	assert_almost_eq(_local(-39.0).y, 6.0, 0.05)

func test_beam_is_walked_to_the_far_deck_by_correcting_the_lean() -> void:
	await _start(-26.0)
	var c := _player().character
	input.set_move(0, 1)
	var previous := 0.0
	var seen: Array = []
	for i in 900:
		var move := c.moves.current_name
		if seen.is_empty() or seen.back() != move:
			seen.append(move)
		if move == MoveNames.BALANCE:
			var lean: float = c.moves.pose.lean
			input.set_move(-4.0 * lean - 2.0 * (lean - previous) * 60.0, 1)
			previous = lean
		await step(1)
		if seen.has(MoveNames.BALANCE) and c.moves.current_name == MoveNames.WALKING:
			break
	assert_has(seen, MoveNames.BALANCE)
	assert_almost_eq(_local(-26.0).y, 4.0, 0.05)
	assert_almost_eq(_local(-26.0).z, -18.0, 0.05)

func test_ledge_and_narrow_slot_are_shuffled_through() -> void:
	await _start(-13.0)
	var c := _player().character
	var seen: Array = []
	input.set_move(0, 1)
	for i in 1800:
		var move := c.moves.current_name
		if seen.is_empty() or seen.back() != move:
			# The ledge's reach holds the view toward the drop: off it, the
			# runner looks down the course again before walking on.
			if not seen.is_empty() and seen.back() == MoveNames.LEDGE_WALK:
				input.look(c.yaw / c.config.view.mouse_sensitivity, 0)
			seen.append(move)
		await step(1)
		if c.moves.current_name == MoveNames.WALKING and _local(-13.0).z < -30.0:
			break
	assert_eq(seen.count(MoveNames.LEDGE_WALK), 2, str(seen))
	assert_almost_eq(_local(-13.0).y, 4.0, 0.05)
	assert_lt(_local(-13.0).z, -29.9)
	assert_eq(c.body.shape_half_width, c.config.body.half_width)

func test_swing_bar_carries_over_the_gap() -> void:
	await _start(0.0)
	var seen: Array = await _run(0.0, 900, -9.25, 19, -16.0)
	assert_has(seen, MoveNames.SWING)
	assert_almost_eq(_local(0.0).y, 4.0, 0.05)

func test_zipline_rides_both_segments_to_the_low_deck() -> void:
	await _start(39.0)
	var seen: Array = await _run(39.0, 900, -9.0, 19, -31.0)
	assert_has(seen, MoveNames.ZIPLINE)
	assert_almost_eq(_local(39.0).y, 1.0, 0.05)

func test_triple_bars_are_caught_one_after_another() -> void:
	await _start(13.0)
	var seen: Array = await _run(13.0, 900, -9.25, 19, -26.0)
	assert_eq(seen.count(MoveNames.SWING), 3, str(seen))
	assert_almost_eq(_local(13.0).y, 4.0, 0.05)

func test_bar_hands_over_to_the_ladder_and_its_top() -> void:
	await _start(26.0)
	var seen: Array = await _run(26.0, 900, -9.25, 19, -19.0)
	assert_has(seen, MoveNames.SWING)
	assert_has(seen, MoveNames.LADDER)
	assert_almost_eq(_local(26.0).y, 10.0, 0.05)
