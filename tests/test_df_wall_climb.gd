extends ParkourTest

# dfgk packages/parkour/test/wall-climb-move.test.ts.

var w: DfWorld

## Takes the body from a climb that has run 0.05 s, and keeps it.
const GRAB_FROM_CLIMB_SOURCE := """extends DfMove
func _init(c) -> void:
	super(c)
	name = MoveNames.INTO_GRAB
	group = HANDS
	enters_grounded = false
func offer(from: DfMove) -> bool:
	if from.name != MoveNames.WALL_CLIMB:
		return refuse("not from a climb")
	return true if character.moves.time >= 0.05 else refuse("not yet")
func tick(_dt: float) -> StringName:
	return &""
"""

func before_each() -> void:
	w = null

func test_a_strafe_key_and_jump_on_a_climb_goes_off_to_that_side_and_a_plain_jump_does_not() -> void:
	for side: int in [-1, 0, 1]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		w.box(Vector3(0, 4, -3), Vector3(12, 8, 1))
		w.place(Vector3(0, 0, 0))
		w.input.set_move(0, 1)
		w.step(20)
		w.input.press_jump()
		for i in 60:
			w.step(1)
			if w.character.moves.current_name == MoveNames.WALL_CLIMB:
				break
		w.input.release_jump()
		w.step(5)
		assert_eq(w.character.moves.current_name, MoveNames.WALL_CLIMB)
		var from := w.character.footing
		w.input.set_move(side, 1)
		w.input.press_jump()
		w.step(1)
		w.input.release_jump()
		assert_eq(w.character.moves.current_name, MoveNames.DODGE_JUMP if side != 0 else MoveNames.WALL_CLIMB)
		w.step(20)
		if side != 0:
			assert_gt(side * (w.character.footing.x - from.x), 0.3)
			assert_gt(w.character.footing.y - from.y, 1.0)
			assert_gt(side * w.character.forward.x, 0.95)

class Run:
	var seen: Array = []
	## Footing height when the climb began; NAN if it never did.
	var contact := NAN
	## Highest footing while climbing.
	var peak := -INF
	## Horizontal speed on the tick before the climb began.
	var run_up := 0.0
	var refusals: Array = []

## Faces -Z toward a wall whose face crosses the axis at z = -2.5, turned
## `turn_y` about Y. Starts at z = `start`, holds forward until the footing
## passes z = `jump_at_z` (or for 20 ticks when it is NAN), jumps, and records
## until the body is back on the ground.
func _jump_at(start: float, jump_at_z: float = NAN, wall_height: float = 8.0, turn_y: float = 0.0,
		moves: Array = [], bare: bool = false, during: Callable = Callable()) -> Run:
	DfWorld.drop(w)
	var all: Array = [DfWallClimbMove]
	all.append_array(moves)
	# `bare`: nothing but the climb and the moves it is reached through, so no
	# stand-in takes the wall first.
	if bare:
		var only: Array = [DfWalkingMove, DfJumpMove, DfFallingMove]
		only.append_array(all)
		w = DfWorld.make(self, "cylinder", {only = only})
	else:
		w = DfWorld.make(self, "cylinder", {moves = all})
	w.box(Vector3(0, wall_height / 2.0, -3), Vector3(12, wall_height, 1), 0.0, turn_y)
	w.place(Vector3(0, 0, start))
	w.input.set_move(0, 1)
	var c := w.character
	if is_nan(jump_at_z):
		w.step(20)
	else:
		var i := 0
		while i < 600 and c.footing.z > jump_at_z:
			w.step(1)
			i += 1
	w.input.press_jump()
	var run := Run.new()
	var before := c.horizontal_speed
	for i in 300:
		if during.is_valid():
			during.call(i)
		w.step(1)
		var now := c.moves.current_name
		for o: Dictionary in c.telemetry.offers:
			if o.move == MoveNames.WALL_CLIMB and o.refusal != "":
				run.refusals.append(o.refusal)
		if now == MoveNames.WALL_CLIMB:
			if is_nan(run.contact):
				run.contact = c.footing.y
				run.run_up = before
			run.peak = maxf(run.peak, c.footing.y)
		if run.seen.is_empty() or run.seen.back() != now:
			run.seen.append(now)
		if run.seen.size() > 1 and c.grounded:
			break
		before = c.horizontal_speed
	return run

func _cfg() -> DfWallClimbMoveConfig:
	return w.config.move(DfWallClimbMoveConfig)

func test_a_running_jump_at_a_tall_wall_climbs_it_and_ends_in_a_fall_no_higher_than_a_climb_goes() -> void:
	var run := _jump_at(10, -1.2)
	assert_eq(run.seen.slice(0, 3), [MoveNames.JUMP, MoveNames.WALL_CLIMB, MoveNames.FALLING])
	var rise := run.peak - run.contact
	# The ceiling is measured from the contact point and caps the climb.
	assert_lte(rise, _cfg().climb_height_running + 0.15)
	assert_gt(rise, _cfg().climb_height * 0.5)

func test_pressed_against_the_wall_with_no_run_up_forward_and_jump_still_climbs_it() -> void:
	# Axis 0.45 m from the face: touching it.
	var run := _jump_at(-2.05)
	assert_has(run.seen, MoveNames.WALL_CLIMB)
	assert_lt(run.run_up, 1.0)
	# A standing climb reaches its own height above contact, not more.
	assert_lte(run.peak - run.contact, _cfg().climb_height + 0.15)
	assert_gt(run.peak - run.contact, _cfg().climb_height - 0.15)

func test_a_wall_too_short_to_kick_up_is_left_to_the_vault_and_the_grab() -> void:
	var run := _jump_at(10, -1.8, 1.5, 0.0, [], true)
	assert_does_not_have(run.seen, MoveNames.WALL_CLIMB)
	assert_true(run.refusals.any(func(r: String) -> bool: return r.begins_with("wall under")))

func test_a_wall_met_at_a_glancing_angle_is_not_climbed_one_nearly_head_on_is() -> void:
	# The run is along -Z; the wall is turned so its normal is that far off it.
	# Bare: with the wall run registered it takes the glancing wall first.
	var glancing := _jump_at(10, -1.2, 8.0, deg_to_rad(45.0), [], true)
	assert_does_not_have(glancing.seen, MoveNames.WALL_CLIMB)
	assert_true(glancing.refusals.any(func(r: String) -> bool: return r.ends_with("off head-on")))
	var near := _jump_at(10, -1.2, 8.0, deg_to_rad(20.0))
	assert_has(near.seen, MoveNames.WALL_CLIMB)

func test_looking_away_from_the_wall_mid_climb_does_not_drop_the_climb() -> void:
	var still := _jump_at(10, -1.2)
	var peak_still := still.peak
	var turned := _jump_at(10, -1.2, 8.0, 0.0, [], false, func(_i: int) -> void:
		if w.character.moves.current_name == MoveNames.WALL_CLIMB:
			w.character.yaw = PI)
	assert_eq(turned.seen.slice(0, 3), [MoveNames.JUMP, MoveNames.WALL_CLIMB, MoveNames.FALLING])
	assert_almost_eq(turned.peak, peak_still, 0.05)

func test_a_lip_that_comes_within_reach_on_the_way_up_is_taken_through_the_airborne_order() -> void:
	var grab := GDScript.new()
	grab.source_code = GRAB_FROM_CLIMB_SOURCE
	grab.reload()
	var run := _jump_at(10, -1.2, 8.0, 0.0, [grab])
	var climb := run.seen.find(MoveNames.WALL_CLIMB)
	assert_gt(climb, 0)
	assert_eq(run.seen[climb + 1], MoveNames.INTO_GRAB)

## A wall in two parts with a slit a hand high between them is one wall to climb;
## `slit` 0 is the same wall whole.
func test_a_slit_across_a_wall_does_not_end_the_climb() -> void:
	var peaks: Array[float] = []
	for slit: float in [0.0, 0.15]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder", {only = [DfWalkingMove, DfJumpMove, DfFallingMove, DfWallClimbMove]})
		w.box(Vector3(0, 1.25, -3), Vector3(12, 2.5, 1))
		w.box(Vector3(0, 2.5 + slit + 3, -3), Vector3(12, 6, 1))
		w.input.set_move(0, 1)
		w.step(20)
		w.input.press_jump()
		var peak := 0.0
		for i in 90:
			w.step(1)
			peak = maxf(peak, w.character.footing.y)
		w.input.release_jump()
		peaks.append(peak)
	assert_gt(peaks[0], 1.6)
	assert_almost_eq(peaks[1], peaks[0], 0.05)
