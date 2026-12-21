extends ParkourTest

# dfgk packages/parkour/test/look.test.ts: the view's reach, its closing-in, the
# commanded sweep and what the renderer is told.

var w: DfWorld

## A move that only holds the body still and declares a reach of the view: the
## reach is the character's "held_limits" metadata, which the test sets.
const HELD_SOURCE := """extends DfMove
func _init(c) -> void:
	super(c)
	name = &"Held"
	enters_grounded = true
func look_limits() -> DfLookLimits:
	return character.get_meta(&"held_limits") if character.has_meta(&"held_limits") else null
func tick(_dt: float) -> StringName:
	return &""
"""

var _held_kind: GDScript

func before_all() -> void:
	_held_kind = GDScript.new()
	_held_kind.source_code = HELD_SOURCE
	_held_kind.reload()

func before_each() -> void:
	w = null
	_limits = null

var _limits: DfLookLimits = null

func _set_limits(limits: DfLookLimits) -> void:
	_limits = limits
	if w != null and is_instance_valid(w):
		w.character.set_meta(&"held_limits", limits)

func _held() -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", {moves = [_held_kind]})
	_set_limits(_limits)
	w.step(2)
	w.character.moves.start(&"Held")

## Turns the view by `radians` (positive to the left) over `ticks`.
func _turn(radians: float, ticks: int) -> void:
	var pixels := -radians / w.config.view.mouse_sensitivity / ticks
	for i in ticks:
		w.input.look(pixels, 0)
		w.step(1)

func test_the_view_turns_freely_inside_a_reach_and_stops_at_its_edge_either_side() -> void:
	_set_limits(DfLookLimits.yaw(0.0, deg_to_rad(50)))
	_held()
	_turn(deg_to_rad(30), 10)
	assert_almost_eq(w.character.yaw, deg_to_rad(30), 1e-3)
	_turn(deg_to_rad(60), 10)
	assert_almost_eq(w.character.yaw, deg_to_rad(50), 1e-3)
	_turn(deg_to_rad(-200), 20)
	assert_almost_eq(w.character.yaw, deg_to_rad(-50), 1e-3)

func test_a_reach_is_measured_the_short_way_round_from_its_centre() -> void:
	_set_limits(DfLookLimits.yaw(deg_to_rad(170), deg_to_rad(30)))
	w = DfWorld.make(self, "cylinder", {moves = [_held_kind]})
	_set_limits(_limits)
	w.place(Vector3.ZERO, deg_to_rad(170))
	w.step(2)
	w.character.moves.start(&"Held")
	_turn(deg_to_rad(25), 10)
	assert_lt(absf(DfCharacter.wrap_angle(w.character.yaw - deg_to_rad(195))), 0.01)

func test_a_view_outside_the_reach_when_it_begins_is_closed_in_on_not_snapped() -> void:
	_held()
	_turn(deg_to_rad(120), 10)
	_set_limits(DfLookLimits.yaw(0.0, deg_to_rad(40)))
	w.step(1)
	var after := w.character.yaw
	assert_lt(after, deg_to_rad(120))
	assert_gt(after, deg_to_rad(100))
	w.step(120)
	assert_almost_eq(w.character.yaw, deg_to_rad(40), 1e-3)

func test_a_pitch_reach_holds_the_view_between_its_bounds() -> void:
	_set_limits(DfLookLimits.pitch(deg_to_rad(-20)))
	_held()
	for i in 20:
		w.input.look(0, 60)
		w.step(1)
	assert_almost_eq(w.character.pitch, deg_to_rad(-20), 1e-3)

func test_a_commanded_sweep_turns_the_view_by_its_angle_and_the_mouse_still_adds() -> void:
	_held()
	w.character.sweep_look(PI, 0.25)
	_turn(deg_to_rad(10), 15)
	w.step(10)
	assert_false(w.character.sweeping_look)
	assert_almost_eq(w.character.yaw, PI + deg_to_rad(10), 1e-3)

func test_a_held_speed_ceiling_keeps_a_run_under_it_then_lets_go() -> void:
	w = DfWorld.make(self, "cylinder")
	w.input.set_move(0, 1)
	w.step(30)
	var ceiling := w.character.horizontal_speed
	w.character.hold_speed_ceiling(ceiling, 0.5)
	w.step(25)
	assert_true(w.character.horizontal_speed <= ceiling + DfWorld.SPEED_ROUNDING)
	w.step(60)
	assert_gt(w.character.horizontal_speed, ceiling)

func test_a_turn_the_tick_made_is_reported_apart_from_the_mouse() -> void:
	_held()
	var c := w.character
	# The mouse alone: nothing to spread, the renderer already follows it frame by frame.
	_turn(deg_to_rad(20), 4)
	assert_eq(c.look_moved_this_tick[0], 0.0)
	# A sweep and the mouse together: only the sweep's share.
	c.sweep_look(PI, 0.5)
	var before := c.yaw
	_turn(deg_to_rad(3), 1)
	assert_almost_eq(c.look_moved_this_tick[0], c.yaw - before - deg_to_rad(3), 1e-6)
	w.step(60)
	# A reach closing in on a view outside it.
	_set_limits(DfLookLimits.yaw(c.yaw + deg_to_rad(90), deg_to_rad(10)))
	var outside := c.yaw
	w.step(1)
	assert_ne(c.yaw, outside)
	assert_almost_eq(c.look_moved_this_tick[0], c.yaw - outside, 1e-6)

func test_a_flick_across_the_gap_behind_a_wide_reach_stops_at_the_edge_it_left_by() -> void:
	_set_limits(DfLookLimits.yaw(0.0, deg_to_rad(170)))
	_held()
	var c := w.character
	_turn(deg_to_rad(165), 11)
	# 40 degrees in one tick: past the 20-degree gap behind, wrapped it would land inside at -155.
	_turn(deg_to_rad(40), 1)
	assert_almost_eq(c.yaw, deg_to_rad(170), 1e-4)
	# And the frame drawn with that flick still pending is held at the same edge.
	assert_almost_eq(c.clamp_look(c.yaw + deg_to_rad(40), c.pitch)[0], deg_to_rad(170), 1e-4)

func test_a_frame_drawn_on_the_tick_a_reach_appears_is_not_cut_to_its_edge() -> void:
	_held()
	var c := w.character
	_turn(deg_to_rad(60), 6)
	# The reach arrives after this tick's look was applied, as a move entered mid-tick brings it.
	_set_limits(DfLookLimits.yaw(0.0, deg_to_rad(10)))
	assert_almost_eq(c.clamp_look(c.yaw, c.pitch)[0], c.yaw, 1e-6)
	w.step(1)
	# From the next tick it closes in, a little at a time.
	assert_lt(c.yaw, deg_to_rad(60))
	assert_gt(c.yaw, deg_to_rad(45))
