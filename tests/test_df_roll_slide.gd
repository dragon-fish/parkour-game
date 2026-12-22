extends ParkourTest

# dfgk packages/parkour/test/skill-roll-move.test.ts and slide-move.test.ts.

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh(options: Dictionary = {}) -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", options)
	return w

func _current() -> StringName:
	return w.character.moves.current_name

func _height() -> float:
	return w.character.body.shape_height

# --- the skill roll --------------------------------------------------------------

## Steps until the roll starts; presses crouch once the body is falling. Returns
## the footing at the start.
func _until_roll() -> Vector3:
	var c := w.character
	var pressed := false
	var i := 0
	while i < 600 and c.moves.current_name != MoveNames.SKILL_ROLL:
		w.step(1)
		if not pressed and c.moves.current_name == MoveNames.FALLING and c.fall.fall_height > 1:
			w.input.press_crouch()
			pressed = true
		i += 1
	assert_eq(c.moves.current_name, MoveNames.SKILL_ROLL)
	return c.footing

## Steps through the roll; returns the move it hands to and the footing it ends at.
func _through_roll() -> Dictionary:
	var c := w.character
	var crouched: Array = []
	var i := 0
	while i < 600 and c.moves.current_name == MoveNames.SKILL_ROLL:
		crouched.append(c.body.shape_height == w.config.body.crouch_height)
		w.step(1)
		i += 1
	return {next = c.moves.current_name, end = c.footing, crouched = crouched}

func test_a_roll_goes_along_the_view_at_touchdown_crouch_high_for_its_set_distance() -> void:
	_fresh()
	w.box(Vector3(0, 1.75, 15), Vector3(10, 3.5, 20))
	w.place(Vector3(0, 3.5, 12))
	w.input.set_move(0, 1)
	var c := w.character
	var i := 0
	while i < 300 and c.grounded:
		w.step(1)
		i += 1
	# Running along -Z; the player looks along -X before touching down.
	c.yaw = PI / 2.0
	var start := _until_roll()
	var through := _through_roll()
	assert_false(through.crouched.has(false))
	assert_eq(through.next, MoveNames.WALKING)
	assert_eq(c.body.shape_height, c.standing_height)
	var travel: Vector3 = through.end - start
	var distance := (w.config.move(DfSkillRollMoveConfig) as DfSkillRollMoveConfig).forced_distance
	assert_lt(absf(-travel.x - distance), 0.15)
	assert_lt(absf(travel.z), 0.15)

func test_a_roll_leaves_with_its_share_of_the_arrival_speed_along_the_roll() -> void:
	_fresh()
	w.box(Vector3(0, 1.75, 15), Vector3(10, 3.5, 20))
	w.place(Vector3(0, 3.5, 12))
	w.input.set_move(0, 1)
	var c := w.character
	_until_roll()
	var arrived := c.horizontal_speed
	var cfg: DfSkillRollMoveConfig = w.config.move(DfSkillRollMoveConfig)
	# Only meaningful when the kept share is above the roll's own speed.
	assert_gt(arrived * cfg.energy_keep, cfg.forced_distance / cfg.duration + 0.5)
	w.input.set_move(0, 0)
	var rolling := 0.0
	var i := 0
	while i < 600 and c.moves.current_name == MoveNames.SKILL_ROLL:
		rolling = c.horizontal_speed
		w.step(1)
		i += 1
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_lt(rolling, arrived * cfg.energy_keep - 0.5)
	# The hand-over tick: Walking has not moved the body yet.
	assert_almost_eq(c.horizontal_speed, arrived * cfg.energy_keep, 1e-3)
	assert_lt(c.velocity.z, 0.0)

func test_a_roll_ending_under_something_low_stays_crouched() -> void:
	_fresh({moves = [DfWorld.terminal(MoveNames.CROUCH, true)]})
	w.box(Vector3(0, 1.45, -6), Vector3(6, 0.5, 9))
	w.place(Vector3(0, 4, 0))
	_until_roll()
	var through := _through_roll()
	assert_eq(w.character.body.shape_height, w.config.body.crouch_height)
	assert_eq(through.next, MoveNames.CROUCH)

func test_rolling_off_an_edge_keeps_rolling_while_falling_and_hands_to_falling_in_the_air() -> void:
	_fresh()
	w.box(Vector3(0, 10, -1), Vector3(6, 20, 2))
	w.place(Vector3(0, 23, -0.3))
	var c := w.character
	_until_roll()
	var airborne_rolling := 0
	var i := 0
	while i < 600 and c.moves.current_name == MoveNames.SKILL_ROLL:
		w.step(1)
		if c.moves.current_name == MoveNames.SKILL_ROLL and not c.grounded:
			airborne_rolling += 1
		i += 1
	assert_gt(airborne_rolling, 5)
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	assert_lt(c.velocity.y, 0.0)

func test_a_roll_begun_looking_at_the_ground_brings_the_view_level_then_leaves_it() -> void:
	_fresh()
	w.box(Vector3(0, 1.75, 15), Vector3(10, 3.5, 20))
	w.place(Vector3(0, 3.5, 12))
	w.input.set_move(0, 1)
	var c := w.character
	var i := 0
	while i < 300 and c.grounded:
		w.step(1)
		i += 1
	c.pitch = -1.0
	_until_roll()
	w.step(40)
	assert_lt(absf(c.pitch), 0.01)
	# Level once; after that the player may look up again.
	w.input.look(0, -0.4 / w.config.view.mouse_sensitivity)
	w.step(1)
	assert_gt(c.pitch, 0.3)

# --- the slide -------------------------------------------------------------------

## Runs forward for `run_frames`, presses crouch, and steps until the slide is over.
func _slide(options: Dictionary = {}) -> Dictionary:
	_fresh()
	if options.has("setup"):
		(options.setup as Callable).call(w)
	w.input.set_move(0, 1)
	w.step(options.get("run_frames", 120))
	var entry_speed := w.character.horizontal_speed
	if not options.get("keep_running", false):
		w.input.set_move(0, 0)
	w.input.press_crouch()
	w.step(1)
	var entered := _current()
	var start_z := w.character.footing.z
	if not options.get("hold_crouch", false):
		w.input.release_crouch()
	var frames := 0
	while _current() == MoveNames.SLIDE and frames < 600:
		w.step(1)
		frames += 1
	return {entered = entered, entry_speed = entry_speed, frames = frames,
		distance = absf(start_z - w.character.footing.z), exit = _current()}

func _slide_cfg() -> DfSlideMoveConfig:
	return w.config.move(DfSlideMoveConfig)

func test_a_crouch_at_running_speed_slides_and_a_tap_still_buys_the_minimum_time() -> void:
	var r := _slide()
	assert_eq(r.entered, MoveNames.SLIDE)
	assert_gt(r.entry_speed, _slide_cfg().slide_abort_speed)
	assert_true(r.frames + 1 >= roundi(_slide_cfg().min_duration * 60))
	assert_eq(r.exit, MoveNames.WALKING)
	assert_almost_eq(_height(), w.character.standing_height, 1e-3)

func test_the_body_is_at_crouch_height_while_sliding() -> void:
	_fresh()
	w.input.set_move(0, 1)
	w.step(120)
	w.input.press_crouch()
	w.step(2)
	assert_eq(_current(), MoveNames.SLIDE)
	assert_almost_eq(_height(), w.config.body.crouch_height, 1e-3)

func test_too_slow_to_slide_the_same_press_crouches() -> void:
	assert_eq(_slide({run_frames = 3}).entered, MoveNames.CROUCH)

func test_held_to_the_end_a_slide_settles_into_a_crouch_and_released_it_ends_sooner() -> void:
	var held := _slide({hold_crouch = true})
	assert_eq(held.entered, MoveNames.SLIDE)
	assert_eq(held.exit, MoveNames.CROUCH)
	assert_almost_eq(_height(), w.config.body.crouch_height, 1e-3)
	var tapped := _slide()
	assert_lt(tapped.frames, held.frames)

func test_a_slide_that_ends_under_a_low_roof_crouches_even_with_the_key_released() -> void:
	# Find where the slide begins, then put the roof just past it.
	_fresh()
	w.input.set_move(0, 1)
	w.step(120)
	var start_z := w.character.footing.z
	var r := _slide({setup = func(t: DfWorld) -> void: t.box(Vector3(0, 1.45, start_z - 1.5 - 20), Vector3(6, 0.5, 40))})
	assert_eq(r.entered, MoveNames.SLIDE)
	assert_false(w.character.posture.can_stand())
	assert_eq(r.exit, MoveNames.CROUCH)

func test_a_jump_leaves_a_slide_but_not_under_a_roof() -> void:
	_fresh()
	w.input.set_move(0, 1)
	w.step(120)
	w.input.press_crouch()
	w.step(5)
	assert_eq(_current(), MoveNames.SLIDE)
	w.input.press_jump()
	w.step(1)
	assert_eq(_current(), MoveNames.JUMP)
	assert_gt(w.character.velocity.y, 0.0)

	_fresh()
	w.input.set_move(0, 1)
	w.step(120)
	var z := w.character.footing.z
	w.box(Vector3(0, 1.45, z - 1.5 - 20), Vector3(6, 0.5, 40))
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.SLIDE)
	var i := 0
	while i < 60 and w.character.posture.can_stand():
		w.step(1)
		i += 1
	assert_false(w.character.posture.can_stand())
	assert_eq(_current(), MoveNames.SLIDE)
	w.input.press_jump()
	w.step(1)
	assert_ne(_current(), MoveNames.JUMP)

## Speed shed over the first `frames` ticks of a slide, m/s per second.
func _slide_deceleration(setup: Callable = Callable(), frames: int = 12) -> float:
	_fresh()
	if setup.is_valid():
		setup.call(w)
	w.input.set_move(0, 1)
	w.step(120)
	w.input.set_move(0, 0)
	w.input.press_crouch()
	w.step(2)
	assert_eq(_current(), MoveNames.SLIDE)
	var before := w.character.horizontal_speed
	w.step(frames)
	assert_eq(_current(), MoveNames.SLIDE)
	return ((before - w.character.horizontal_speed) * 60.0) / frames

func test_a_slide_climbing_a_ramp_sheds_speed_faster_than_one_on_the_flat() -> void:
	var flat := _slide_deceleration()
	# The ramp starts 4 m ahead; the slide begins well up it.
	var climbing := _slide_deceleration(func(t: DfWorld) -> void: t.ramp(-4, 10, 40))
	assert_gt(w.character.footing.y, 0.3)
	# Gravity's share alone is not all of it: the slide's friction itself is
	# clearly higher uphill than on the flat (its own grade scale, not walking's).
	var gravity_share := w.config.air.gravity * sin(deg_to_rad(10))
	assert_gt(climbing - gravity_share, flat * 1.1)

func test_a_slide_down_a_steep_ramp_carries_further_than_one_on_the_flat() -> void:
	var flat := _slide({hold_crouch = true})
	# A 25 degree ramp rising toward -Z from z = 20; the body starts high on it facing +Z, downhill.
	var descending := _slide({hold_crouch = true, run_frames = 30, setup = func(t: DfWorld) -> void:
		t.ramp(20, 25, 40)
		t.place(Vector3(0, 30 * tan(deg_to_rad(25)) + 0.05, -10), PI)})
	assert_eq(descending.entered, MoveNames.SLIDE)
	assert_gt(descending.distance, flat.distance)

func test_a_slide_into_a_wall_ends_at_once_not_at_the_time_limit() -> void:
	_fresh()
	w.input.set_move(0, 1)
	w.step(120)
	var z := w.character.footing.z
	w.box(Vector3(0, 1, z - 1.5), Vector3(6, 2, 0.5))
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.SLIDE)
	w.input.release_crouch()
	var frames := 0
	while _current() == MoveNames.SLIDE and frames < 600:
		w.step(1)
		frames += 1
	assert_lt(frames / 60.0, _slide_cfg().min_duration)

func test_a_crouch_pressed_while_the_slide_is_cooling_down_crouches() -> void:
	var r := _slide({keep_running = true})
	assert_eq(r.exit, MoveNames.WALKING)
	assert_gt(w.character.moves.cooldown_left(MoveNames.SLIDE), 0.0)
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)

## Turns the view by `radians` (positive to the left) over `ticks`.
func _turn(radians: float, ticks: int) -> void:
	var pixels := -radians / w.config.view.mouse_sensitivity / ticks
	for i in ticks:
		w.input.look(pixels, 0)
		w.step(1)

func test_a_slide_holds_the_view_to_a_reach_about_the_heading_it_began_at() -> void:
	_fresh()
	# Facing -X, well off world -Z, so a reach centred on the world axis would show.
	var heading := PI / 2.0
	w.place(Vector3.ZERO, heading)
	w.input.set_move(0, 1)
	w.step(120)
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.SLIDE)
	var span := deg_to_rad(_slide_cfg().look_yaw_half_span_deg)
	_turn(deg_to_rad(150), 10)
	assert_eq(_current(), MoveNames.SLIDE)
	assert_almost_eq(DfCharacter.wrap_angle(w.character.yaw - heading), span, 1e-3)
	_turn(deg_to_rad(-300), 10)
	assert_eq(_current(), MoveNames.SLIDE)
	assert_almost_eq(DfCharacter.wrap_angle(w.character.yaw - heading), -span, 1e-3)

func test_after_a_slide_the_run_cannot_pass_the_speed_it_ended_at_until_stood_up() -> void:
	var r := _slide({keep_running = true})
	assert_eq(r.exit, MoveNames.WALKING)
	var ended := w.character.speed_ceiling
	assert_true(is_finite(ended))
	var recovery := _slide_cfg().recovery_time
	for i in floori(recovery * 60) - 2:
		w.step(1)
		assert_true(w.character.horizontal_speed <= ended + DfWorld.SPEED_ROUNDING, "tick %d" % i)
	w.step(60)
	assert_gt(w.character.horizontal_speed, ended)

func test_a_separate_entry_threshold_never_shortens_an_active_slide() -> void:
	_fresh()
	var cfg := _slide_cfg()
	cfg.slide_entry_speed = cfg.slide_abort_speed + 1
	w.input.set_move(0, 1)
	w.character.velocity.z = -(cfg.slide_entry_speed - 0.1)
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	w.input.release_crouch()
	w.step(1)
	w.character.velocity.z = -cfg.slide_entry_speed
	w.input.press_crouch()
	w.step(3)
	assert_lt(w.character.horizontal_speed, cfg.slide_entry_speed)
	assert_eq(_current(), MoveNames.SLIDE)
