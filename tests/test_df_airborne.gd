extends ParkourTest

# dfgk packages/parkour/test/airborne.test.ts: Jump and Falling, and what a
# landing leads to.

var w: DfWorld

## The script run before leaves its floor in the shared space until it is freed.
func before_all() -> void:
	await wait_physics_frames(2)

func before_each() -> void:
	w = null

## Runs off a platform `height` high and reports where the landing led and the
## speed carried into and out of it. `crouch` presses crouch half-way down.
## With no options, SkillRoll and FallUncontrolled are stand-ins that keep the
## body where they get it.
func _drop(height: float, crouch: bool, options: Variant = null) -> Dictionary:
	if options == null:
		options = {moves = [DfWorld.terminal(MoveNames.SKILL_ROLL, true), DfWorld.terminal(MoveNames.FALL_UNCONTROLLED, false)]}
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder", options)
	w.box(Vector3(0, height / 2.0, 15), Vector3(10, height, 20))
	w.place(Vector3(0, height, 12))
	w.input.set_move(0, 1)
	var c := w.character
	var seen := {}
	var before := 0.0
	var pressed := false
	for i in 900:
		if not c.grounded and c.moves.current_name != MoveNames.FALL_UNCONTROLLED:
			before = c.horizontal_speed
		w.step(1)
		seen[c.moves.current_name] = true
		if crouch and not pressed and c.moves.current_name == MoveNames.FALLING and c.fall.fall_height > height / 2.0:
			w.input.press_crouch()
			pressed = true
		if seen.has(MoveNames.FALLING) and (c.grounded or c.moves.current_name == MoveNames.FALL_UNCONTROLLED):
			break
	return {move = c.moves.current_name, before = before, after = c.horizontal_speed, seen = seen}

func test_a_short_drop_is_free_and_leaves_a_crouch_press_for_the_ground() -> void:
	var landed := _drop(1, true)
	assert_eq(landed.move, MoveNames.WALKING)
	assert_gt(landed.after, landed.before - 0.01)
	assert_true(w.character.consume_down())

func test_a_crouch_key_held_since_before_the_fall_lands_crouched() -> void:
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, 0.5, 15), Vector3(10, 1, 20))
	w.place(Vector3(0, 1, 6.5))
	var c := w.character
	w.step(2)
	w.input.press_crouch()
	w.step(5)
	assert_eq(c.moves.current_name, MoveNames.CROUCH)
	w.input.set_move(0, 1)
	var seen := {}
	var i := 0
	while i < 600 and not (seen.has(MoveNames.FALLING) and c.grounded):
		w.step(1)
		seen[c.moves.current_name] = true
		i += 1
	assert_true(seen.has(MoveNames.FALLING))
	# No tuck in the air to land it crouched: only the key, still down.
	assert_false(c.posture.tucked)
	assert_eq(c.moves.current_name, MoveNames.CROUCH)

func test_a_drop_worth_rolling_out_of_is_rolled_only_on_a_crouch_press_and_costs_no_speed() -> void:
	var rolled := _drop(3.5, true)
	assert_eq(rolled.move, MoveNames.SKILL_ROLL)
	assert_gt(rolled.after, rolled.before - 0.01)
	assert_false(w.character.consume_down())
	var plain := _drop(3.5, false)
	assert_eq(plain.move, MoveNames.WALKING)
	assert_gt(plain.after, plain.before - 0.01)

func test_a_hard_drop_takes_all_the_speed_unless_it_is_rolled() -> void:
	var hard := _drop(7, false)
	assert_eq(hard.move, MoveNames.LANDING)
	assert_gt(hard.before, 3.0)
	assert_eq(hard.after, 0.0)
	assert_eq(w.character.sprint_energy, 0.0)
	var rolled := _drop(7, true)
	assert_eq(rolled.move, MoveNames.SKILL_ROLL)
	assert_gt(rolled.after, rolled.before - 0.01)

func test_past_the_height_where_control_is_lost_the_body_is_taken_in_mid_air() -> void:
	var lost := _drop(14, false)
	assert_eq(lost.move, MoveNames.FALL_UNCONTROLLED)
	assert_false(w.character.grounded)
	assert_lt(w.character.fall.fall_height, 14.0)

func test_with_none_of_those_moves_registered_every_landing_still_ends_on_its_feet() -> void:
	var only := {only = [DfWalkingMove, DfJumpMove, DfFallingMove]}
	assert_eq(_drop(3.5, true, only).move, MoveNames.WALKING)
	# The press was not spent on a roll that does not exist.
	assert_true(w.character.consume_down())
	var hard := _drop(7, false, only)
	assert_eq(hard.move, MoveNames.WALKING)
	assert_eq(hard.after, 0.0)
	assert_eq(_drop(14, false, only).move, MoveNames.WALKING)

func test_the_fall_is_measured_from_where_the_feet_left_the_ground() -> void:
	w = DfWorld.make(self, "cylinder")
	w.step(5)
	w.input.press_jump()
	w.step(120)
	assert_eq(w.character.moves.current_name, MoveNames.WALKING)
	assert_lt(w.character.telemetry.last_landing_height, 0.05)
	DfWorld.drop(w)

	# Jumped off a ledge: the ledge's height, not the ledge plus the jump.
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, 1.5, 15), Vector3(10, 3, 20))
	w.place(Vector3(0, 3, 5.6))
	w.input.set_move(0, 1)
	w.step(20)
	w.input.press_jump()
	var i := 0
	while i < 300 and not (w.character.grounded and w.character.footing.y < 1):
		w.step(1)
		i += 1
	assert_lt(absf(w.character.telemetry.last_landing_height - 3), 0.05)

func test_a_jump_is_a_jump_while_it_rises_and_a_fall_once_it_is_coming_down() -> void:
	w = DfWorld.make(self, "cylinder")
	w.step(5)
	w.input.press_jump()
	var c := w.character
	var rising_as_falling := 0
	var falling_fast_as_jump := 0
	var seen: Array = []
	for i in 120:
		w.step(1)
		if seen.is_empty() or seen.back() != c.moves.current_name:
			seen.append(c.moves.current_name)
		if c.moves.current_name == MoveNames.FALLING and c.velocity.y > 0:
			rising_as_falling += 1
		if c.moves.current_name == MoveNames.JUMP and c.velocity.y < -3:
			falling_fast_as_jump += 1
	assert_eq(seen, [MoveNames.JUMP, MoveNames.FALLING, MoveNames.WALKING])
	assert_eq(rising_as_falling, 0)
	assert_eq(falling_fast_as_jump, 0)

## A roof 5 m up with a parapet `height` high along its edge, run at and jumped
## `short` of its face. Returns the least speed toward it from the press on.
func _over_the_parapet(height: float, short: float) -> float:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, 2.5, 5), Vector3(10, 5, 10))
	w.box(Vector3(0, 5 + height / 2.0, 0.15), Vector3(10, height, 0.3))
	w.place(Vector3(0, 5, 8))
	w.input.set_move(0, 1)
	var c := w.character
	var pressed := false
	var least := INF
	for i in 240:
		if not pressed and c.body.feet.z - 0.3 <= short:
			w.input.press_jump()
			pressed = true
		w.step(1)
		if pressed:
			least = minf(least, -c.velocity.z)
		if c.body.feet.z < -1.0:
			break
	assert_lt(c.body.feet.z, -1.0, "%.2f m parapet, jumped %.2f m short" % [height, short])
	return least

func test_a_jump_is_not_stopped_by_a_parapet_a_run_steps_over() -> void:
	for height: float in [0.16, 0.3, 0.44]:
		for short: float in [0.42, 0.5, 0.6, 0.8]:
			assert_gt(_over_the_parapet(height, short), 4.0, "%.2f m parapet, jumped %.2f m short" % [height, short])

func test_the_feet_are_lifted_no_higher_than_an_edge_near_the_ground_the_jump_left() -> void:
	w = DfWorld.make(self, "cylinder", {only = [DfWalkingMove, DfJumpMove, DfFallingMove]})
	w.box(Vector3(0, 0.75, -3), Vector3(10, 1.5, 4))
	w.place(Vector3(0, 0, 4))
	w.input.set_move(0, 1)
	for i in 120:
		if w.character.body.feet.z < 0.8:
			w.input.press_jump()
		w.step(1)
	assert_gt(w.character.body.feet.z, -1.0)

func _off_the_edge(wait: int) -> DfWorld:
	var world := DfWorld.make(self, "cylinder")
	world.box(Vector3(0, 2, 15), Vector3(10, 4, 20))
	world.place(Vector3(0, 4, 6))
	world.input.set_move(0, 1)
	var i := 0
	while i < 200 and world.character.grounded:
		world.step(1)
		i += 1
	world.step(wait)
	world.input.press_jump()
	world.step(2)
	return world

func test_a_jump_pressed_just_after_the_floor_ran_out_still_jumps_and_never_twice() -> void:
	w = _off_the_edge(3)
	assert_eq(w.character.moves.current_name, MoveNames.JUMP)
	assert_gt(w.character.velocity.y, 0.0)
	w.input.press_jump()
	w.step(2)
	assert_lt(w.character.velocity.y, w.config.jump.base_jump_z - 0.2)
	DfWorld.drop(w)
	w = _off_the_edge(20)
	assert_eq(w.character.moves.current_name, MoveNames.FALLING)
	assert_lt(w.character.velocity.y, 0.0)

func test_a_jump_travels_on_the_tick_it_is_taken_on() -> void:
	w = DfWorld.make(self, "cylinder")
	w.place(Vector3(0, 0, 11))
	w.input.set_move(0, 1)
	w.step(90)
	var c := w.character
	var from: Vector3 = c.footing
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.JUMP)
	assert_gt(from.z - c.footing.z, 0.05, "the body stood still for the tick it took off on")
	assert_gt(c.footing.y - from.y, 0.05, "the body stayed on the ground for the tick it took off on")
