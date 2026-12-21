extends ParkourTest

# dfgk packages/parkour/test/scripted-move.test.ts.
#
# Positions are single precision here and doubles in dfgk: what dfgk holds to
# 1e-6 is held to POSITION_ROUNDING.

const TICK := DfWorld.TICK
const POSITION_ROUNDING := 2e-5

## Takes the body on a jump press and carries it along `plan`.
class PathMove:
	extends DfScriptedMove

	static var plan := {from = Vector3.ZERO, to = Vector3(0, 1, -2), duration = 0.5, options = {}}

	func _init(p_character) -> void:
		super(p_character)
		name = MoveNames.SPEED_VAULT
		group = HANDS
		enters_grounded = false

	func offer(_from: DfMove) -> bool:
		return true

	func enter(_from: StringName, _payload: Variant = null) -> void:
		begin(plan.from, plan.to, plan.duration, plan.options)

	func tick(dt: float) -> StringName:
		return MoveNames.CROUCH if advance(dt) else &""

## Holds the body exactly where it was left.
class HoldMove:
	extends DfScriptedMove

	func _init(p_character) -> void:
		super(p_character)
		name = MoveNames.CROUCH
		group = LEGS
		enters_grounded = true

	func tick(_dt: float) -> StringName:
		return &""

var w: DfWorld

func before_each() -> void:
	w = null

func _world(from: Vector3, to: Vector3, duration: float, options: Dictionary = {}) -> void:
	PathMove.plan = {from = from, to = to, duration = duration, options = options}
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [PathMove, HoldMove]})

## Runs the path to its end; the footing and velocity at every tick of it.
func _ride() -> Array:
	var c := w.character
	w.step(2)
	w.input.press_jump()
	var i := 0
	while i < 5 and c.moves.current_name != MoveNames.SPEED_VAULT:
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.SPEED_VAULT)
	var seen: Array = []
	for j in 600:
		w.step(1)
		seen.append({footing = c.footing, velocity = c.velocity, collides = c.moves.collides, drawn = c.telemetry.path != null})
		if c.moves.current_name == MoveNames.CROUCH:
			break
	assert_eq(c.moves.current_name, MoveNames.CROUCH)
	return seen

func _peak(seen: Array) -> float:
	var peak := -INF
	for s: Dictionary in seen:
		peak = maxf(peak, s.footing.y)
	return peak

func test_the_path_ends_with_the_footing_on_its_target_in_the_time_it_was_given() -> void:
	_world(Vector3(0, 0, 0), Vector3(0.5, 1.2, -2), 0.5, {control_bias = 0.7})
	var seen := _ride()
	assert_lt((seen.back().footing as Vector3).distance_to(PathMove.plan.to), POSITION_ROUNDING)
	assert_lt(absf(seen.size() * TICK - 0.5), TICK * 1.01)

func test_the_paths_own_highest_point_is_at_the_height_asked_for_whichever_way_it_slopes() -> void:
	for pair in [[1.0, 1.6], [-0.4, 0.9], [1.0, 1.0]]:
		_world(Vector3(0, 0, 0), Vector3(0, pair[0], -2), 1.5, {apex_y = pair[1], control_bias = 0.3})
		assert_lt(absf(_peak(_ride()) - pair[1]), 0.005, str(pair))
	# With no height asked for it never goes above its higher end.
	_world(Vector3(0, 0, 0), Vector3(0, 1, -2), 1.0, {control_bias = 0.7})
	assert_lte(_peak(_ride()), 1.0 + POSITION_ROUNDING)

func test_the_velocity_is_the_paths_own_pace_tick_for_tick_and_adds_up_to_the_journey() -> void:
	# The path starts 1 m from where the body stands: that jump is not speed.
	_world(Vector3(1, 0.5, 0), Vector3(1, 1.5, -3), 0.6, {apex_y = 2.0, control_bias = 0.5, ease = 2.0})
	var seen := _ride()
	var travelled := Vector3.ZERO
	var fastest := 0.0
	for s: Dictionary in seen:
		travelled += s.velocity * TICK
		fastest = maxf(fastest, (s.velocity as Vector3).length())
	var journey: Vector3 = PathMove.plan.to - PathMove.plan.from
	assert_lt(travelled.distance_to(journey), POSITION_ROUNDING)
	for i in range(1, seen.size()):
		var moved: Vector3 = seen[i].footing - seen[i - 1].footing
		assert_lt(moved.distance_to(seen[i].velocity * TICK), POSITION_ROUNDING, "tick %d" % i)
	assert_lt(fastest, 20.0)

func test_the_world_lets_go_of_the_body_for_the_path_and_takes_it_back_after() -> void:
	_world(Vector3(0, 0, 0), Vector3(0, 0, -4), 0.5)
	# A wall across the straight line.
	w.box(Vector3(0, 1, -2), Vector3(6, 2, 0.5))
	var seen := _ride()
	for s: Dictionary in seen.slice(0, seen.size() - 1):
		assert_false(s.collides)
		assert_true(s.drawn)
	assert_true(seen.back().collides)
	assert_lt((seen.back().footing as Vector3).distance_to(PathMove.plan.to), POSITION_ROUNDING)
	w.step(1)
	assert_null(w.character.telemetry.path)
