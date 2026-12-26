extends ParkourTest

# dfgk packages/parkour/test/speed-vault-move.test.ts.

## Near face of every obstacle, metres along -Z.
const FACE := -6.0
## The falling rescue. A run of 20 m arrives near the ground speed limit, and a
## jump 5.5 m short of a 1 m block comes down onto its face: the feet are below
## the top, but by less than the rescue row's band.
const LONG_RUN_Z := 14.0
const TOO_EARLY := 5.5

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	return w

static func _rising(v: Dictionary) -> bool:
	return float(v.max_speed_z) > 0.0

static func _rescue_row(table: String) -> Dictionary:
	for v: Dictionary in DfSpeedVaultMoveConfig.VAULT_TABLES[table]:
		if not _rising(v):
			return v
	return {}

static func _row(table: String, row_name: String) -> Dictionary:
	for v: Dictionary in DfSpeedVaultMoveConfig.VAULT_TABLES[table]:
		if v.name == row_name:
			return v
	return {}

func _thin_box(height: float) -> Callable:
	return func(t: DfWorld) -> void: t.box(Vector3(0, height / 2.0, FACE - 0.2), Vector3(6, height, 0.4))

func _deep_box(height: float) -> Callable:
	return func(t: DfWorld) -> void: t.box(Vector3(0, height / 2.0, FACE - 2.0), Vector3(6, height, 4))

## Runs at the obstacle from a standing start and, unless `jump_at` is NAN,
## jumps when the feet are that far from its near face. Stops the tick after the
## vault ends, once the body is a metre past the near face, or after it has had
## time to get past. `options`: table, rows (Callable filter), start_z.
func _run_at(obstacle: Callable, jump_at: float, options: Dictionary = {}) -> Dictionary:
	_fresh()
	var cfg: DfSpeedVaultMoveConfig = w.config.move(DfSpeedVaultMoveConfig)
	cfg.use_table(options.get("table", "PKG"))
	if options.has("rows"):
		cfg.variants = cfg.variants.filter(options.rows)
	obstacle.call(w)
	if options.has("start_z"):
		w.place(Vector3(0, 0, options.start_z))
	w.input.set_move(0, 1)
	var c := w.character
	var run := {seen = [], entry_speed = 0.0, entry_vy = 0.0, exit_speed = 0.0, end_y = NAN, end_z = NAN, peak_y = -INF, refusals = []}
	var jumped := false
	for i in 600:
		if not is_nan(jump_at) and not jumped and c.footing.z <= FACE + jump_at:
			w.input.press_jump()
			jumped = true
		w.step(1)
		var now := c.moves.current_name
		for o: Dictionary in c.telemetry.offers:
			if o.move == MoveNames.SPEED_VAULT and o.refusal != "":
				run.refusals.append(o.refusal)
		var was: Variant = run.seen.back() if not run.seen.is_empty() else null
		if was != now:
			run.seen.append(now)
		if now == MoveNames.SPEED_VAULT:
			if was != MoveNames.SPEED_VAULT:
				run.entry_speed = c.horizontal_speed
				run.entry_vy = c.velocity.y
			run.peak_y = maxf(run.peak_y, c.footing.y)
		elif was == MoveNames.SPEED_VAULT:
			run.exit_speed = c.horizontal_speed
			run.end_y = c.footing.y
			run.end_z = c.footing.z
			break
		# On top of a deep obstacle without a vault: stop before it walks off the back.
		if now != MoveNames.SPEED_VAULT and c.footing.z < FACE - 1.0:
			break
	return run

func test_a_thin_obstacle_is_vaulted_over_carried_past_to_the_floor_beyond_never_on_top() -> void:
	var run := _run_at(_thin_box(1.3), 1.0)
	assert_has(run.seen, MoveNames.SPEED_VAULT)
	assert_eq(run.seen.back(), MoveNames.WALKING)
	assert_lt(run.end_z, FACE - 0.4)
	assert_almost_eq(run.end_y, 0.0, 0.05)
	assert_lt(run.peak_y, 1.3)

func test_a_run_goes_over_a_thin_obstacle_early_or_late_and_never_stops_at_it() -> void:
	for height: float in [0.8, 1.1, 1.45]:
		for jump_at: float in [0.8, 1.5, 2.2, 3.0, 3.8]:
			_fresh()
			w.box(Vector3(0, height / 2.0, FACE - 0.33), Vector3(6, height, 0.66))
			# A plank where the body comes down.
			w.box(Vector3(0, 0.025, FACE - 2.0), Vector3(6, 0.05, 0.4))
			w.place(Vector3(0, 0, LONG_RUN_Z))
			w.input.set_move(0, 1)
			var c := w.character
			var what := "%.2f m, jumped %.1f m short" % [height, jump_at]
			var slowest := INF
			var stood_on_it := false
			var vaulted := false
			for i in 400:
				if c.footing.z <= FACE + jump_at and c.footing.z > FACE + jump_at - 0.2:
					w.input.press_jump()
				var was := c.footing.z
				w.step(1)
				if c.moves.current_name == MoveNames.SPEED_VAULT:
					vaulted = true
				# The tick it ends on is the vault's too.
				if vaulted and c.footing.z > FACE - 2.0:
					slowest = minf(slowest, (was - c.footing.z) * 60.0)
				stood_on_it = stood_on_it or (vaulted and c.grounded and c.footing.y > height - 0.1)
				if c.footing.z < FACE - 3.0:
					break
			assert_lt(c.footing.z, FACE - 3.0, what)
			assert_false(stood_on_it, what)
			assert_gt(slowest, 2.5, what)

func test_a_jump_from_a_standstill_against_it_climbs_onto_it() -> void:
	_fresh()
	w.box(Vector3(0, 0.6, FACE - 0.33), Vector3(6, 1.2, 0.66))
	w.place(Vector3(0, 0, FACE + 0.5))
	w.input.set_move(0, 1)
	w.step(30)
	w.input.press_jump()
	var vaulting := 0
	for i in 90:
		w.step(1)
		if w.character.moves.current_name == MoveNames.SPEED_VAULT:
			vaulting += 1
		elif vaulting > 0:
			break
	assert_between(vaulting, 1, 45)
	assert_almost_eq(w.character.footing.y, 1.2, 0.05)

func test_a_deep_obstacle_is_vaulted_onto_the_body_ends_standing_on_its_top() -> void:
	var run := _run_at(_deep_box(1.0), 1.0)
	assert_has(run.seen, MoveNames.SPEED_VAULT)
	assert_eq(run.seen.back(), MoveNames.WALKING)
	assert_almost_eq(run.end_y, 1.0, 0.05)
	assert_lt(run.end_z, FACE)

func test_the_sweet_spot_vault_leaves_with_its_arrival_speed_plus_the_bonus_held_to_the_limit() -> void:
	var run := _run_at(_thin_box(1.3), 1.0)
	var row := _row("PKG", "vault_over")
	assert_almost_eq(run.exit_speed, minf(run.entry_speed + float(row.speed_addition), w.config.speed.ground_speed), 5e-4)

func test_an_obstacle_whose_face_reaches_past_the_hands_is_not_vaulted() -> void:
	var run := _run_at(_deep_box(4.5), 1.0)
	assert_does_not_have(run.seen, MoveNames.SPEED_VAULT)
	assert_has(run.refusals, "nothing to vault")

func test_an_obstacle_with_no_room_to_stand_on_its_top_is_not_vaulted_onto() -> void:
	var deep := _deep_box(1.0)
	var run := _run_at(func(t: DfWorld) -> void:
		deep.call(t)
		# Underside 1.5 m over the top: a standing body does not fit there.
		t.box(Vector3(0, 3, FACE - 2), Vector3(6, 1, 4)), 1.0)
	assert_does_not_have(run.seen, MoveNames.SPEED_VAULT)
	assert_has(run.refusals, "no room where it lands")

func test_running_into_a_vaultable_obstacle_without_a_jump_does_not_vault() -> void:
	var run := _run_at(_thin_box(1.0), NAN)
	assert_eq(run.seen, [MoveNames.WALKING])
	assert_almost_eq(w.character.footing.y, 0.0, 0.005)
	assert_gt(w.character.footing.z, FACE)

func test_a_jump_taken_too_early_is_put_on_the_block_slower_where_it_used_to_bounce_off() -> void:
	for table in ["PKG", "ME"]:
		var without := _run_at(_deep_box(1.0), TOO_EARLY, {start_z = LONG_RUN_Z, table = table, rows = _rising})
		assert_does_not_have(without.seen, MoveNames.SPEED_VAULT, table)
		assert_almost_eq(w.character.footing.y, 0.0, 0.05, table)
		assert_gt(w.character.footing.z, FACE, table)

		var run := _run_at(_deep_box(1.0), TOO_EARLY, {start_z = LONG_RUN_Z, table = table})
		assert_has(run.seen, MoveNames.SPEED_VAULT, table)
		assert_lt(run.entry_vy, 0.0, table)
		assert_eq(run.seen.back(), MoveNames.WALKING, table)
		assert_almost_eq(run.end_y, 1.0, 0.05, table)
		assert_lt(run.exit_speed, run.entry_speed, table)
		assert_lte(run.exit_speed, float(_rescue_row(table).clamp_speed_max) + 1e-6, table)

func test_a_well_timed_vault_is_taken_rising_and_pays_the_sweet_spot_not_the_rescue() -> void:
	for table in ["PKG", "ME"]:
		var run := _run_at(_thin_box(1.3), 1.0, {table = table})
		assert_has(run.seen, MoveNames.SPEED_VAULT, table)
		assert_gt(run.entry_vy, 0.0, table)
		var row := _row(table, "vault_over")
		assert_almost_eq(run.exit_speed, minf(run.entry_speed + float(row.speed_addition), w.config.speed.ground_speed), 5e-4, table)

func test_walking_into_a_block_without_a_jump_never_vaults_and_a_curb_is_stepped_up() -> void:
	for table in ["PKG", "ME"]:
		var block := _run_at(_deep_box(1.0), NAN, {start_z = LONG_RUN_Z, table = table})
		assert_eq(block.seen, [MoveNames.WALKING], table)
		assert_gt(w.character.footing.z, FACE, table)

		var curb := _run_at(_deep_box(0.3), NAN, {start_z = LONG_RUN_Z, table = table})
		assert_eq(curb.seen, [MoveNames.WALKING], table)
		assert_almost_eq(w.character.footing.y, 0.3, 0.05, table)

func test_a_jump_that_comes_down_on_the_tops_very_edge_lands_there_by_itself_not_rescued() -> void:
	for table in ["PKG", "ME"]:
		# Just early enough that the base meets the edge a centimetre or two
		# under the top, which the body layer still takes as a landing.
		var without := _run_at(_deep_box(1.0), 4.5, {start_z = LONG_RUN_Z, table = table, rows = _rising})
		assert_does_not_have(without.seen, MoveNames.SPEED_VAULT, table)
		assert_almost_eq(w.character.footing.y, 1.0, 0.05, table)

		var run := _run_at(_deep_box(1.0), 4.5, {start_z = LONG_RUN_Z, table = table})
		assert_does_not_have(run.seen, MoveNames.SPEED_VAULT, table)
		assert_almost_eq(w.character.footing.y, 1.0, 0.05, table)

func test_a_jump_that_lands_short_of_a_curb_steps_up_it_at_its_own_speed() -> void:
	for table in ["PKG", "ME"]:
		# Lands on the floor before the face; the top is within a step of it.
		var run := _run_at(_deep_box(0.3), 6.5, {start_z = LONG_RUN_Z, table = table})
		assert_does_not_have(run.seen, MoveNames.SPEED_VAULT, table)
		assert_almost_eq(w.character.footing.y, 0.3, 0.05, table)
		assert_gt(w.character.horizontal_speed, float(_rescue_row(table).clamp_speed_max), table)

func test_backing_off_a_ledge_never_vaults_back_onto_it() -> void:
	for height in [0.8, 1.0, 1.2, 1.5]:
		_fresh()
		_deep_box(height).call(w)
		w.place(Vector3(0, height, FACE - 0.6))
		w.input.set_move(0, -1)
		var c := w.character
		var seen: Array = []
		for i in 180:
			w.step(1)
			if seen.is_empty() or seen.back() != c.moves.current_name:
				seen.append(c.moves.current_name)
		assert_does_not_have(seen, MoveNames.SPEED_VAULT, "height %s" % height)
		assert_almost_eq(c.footing.y, 0.0, 0.05, "height %s" % height)

func test_a_low_wall_under_a_slab_is_vaulted_when_the_body_can_stand_beyond_it() -> void:
	var wall := _thin_box(1.1)
	var run := _run_at(func(t: DfWorld) -> void:
		wall.call(t)
		# 1.5 m of room over the wall: under a standing body's height.
		t.box(Vector3(0, 3.1, FACE - 0.2), Vector3(6, 1, 0.4)), 1.0)
	assert_has(run.seen, MoveNames.SPEED_VAULT)
	assert_lt(run.end_z, FACE - 0.4)
	assert_almost_eq(run.end_y, 0.0, 0.05)

func test_a_run_carries_the_body_past_a_wall_too_deep_to_be_passed_slowly() -> void:
	var wall := func(t: DfWorld) -> void: t.box(Vector3(0, 0.55, FACE - 0.4), Vector3(6, 1.1, 0.8))
	var run := _run_at(wall, 1.0, {start_z = 14.0})
	assert_has(run.seen, MoveNames.SPEED_VAULT)
	assert_almost_eq(run.end_y, 0.0, 0.05)
	assert_lt(run.end_z, FACE - 0.8)

func test_a_gate_under_a_ceiling_too_low_to_stand_under_is_climbed_and_vaulted() -> void:
	_fresh()
	w.box(Vector3(0, 1.32, FACE - 0.03), Vector3(6, 2.64, 0.06))
	w.box(Vector3(0, 4.18, FACE), Vector3(6, 0.2, 12))
	w.input.set_move(0, 1)
	var seen := []
	var pressed := false
	for i in 300:
		if not pressed and w.character.footing.z < FACE + 1.2:
			pressed = true
			w.input.press_jump()
		w.step(1)
		seen.append(w.character.moves.current_name)
	assert_has(seen, MoveNames.SPEED_VAULT)
	assert_lt(w.character.footing.z, FACE - 0.5)
	assert_almost_eq(w.character.footing.y, 0.0, 0.05)

## Hundreds of metres up, where a single precision height rounds by more than the
## let-go's search steps can be told apart: that search has to end by itself.
func test_a_wall_with_nowhere_to_stand_past_it_is_refused_high_up_too() -> void:
	const UP := 739.52
	_fresh()
	w.box(Vector3(0, UP - 0.5, 0), Vector3(20, 1, 40))
	w.box(Vector3(0, UP + 1.32, FACE - 0.03), Vector3(6, 2.64, 0.06))
	w.box(Vector3(0, UP + 2.9, FACE - 1.6), Vector3(6, 1.8, 1.4))
	w.place(Vector3(0, UP, FACE + 4.0))
	w.input.set_move(0, 1)
	var refused := false
	var pressed := false
	for i in 150:
		if not pressed and w.character.footing.z < FACE + 1.2:
			pressed = true
			w.input.press_jump()
		w.step(1)
		for o in w.character.telemetry.offers:
			refused = refused or (o.move == MoveNames.SPEED_VAULT and o.refusal == "no room where it lands")
	assert_true(refused)

func test_a_gap_too_low_to_pass_is_not_vaulted_through() -> void:
	var wall := _thin_box(1.1)
	var run := _run_at(func(t: DfWorld) -> void:
		wall.call(t)
		t.box(Vector3(0, 4.4, FACE - 0.2), Vector3(6, 5, 0.4)), 1.0)
	assert_does_not_have(run.seen, MoveNames.SPEED_VAULT)

## Pipes side by side, the look past the first coming down between two of them.
func test_a_gap_between_pipes_too_narrow_for_the_body_does_not_stop_the_vault() -> void:
	# Pressed against them, at a walk, at a run, and at a run too early.
	for from: Array in [[FACE + 0.45, 1.2], [FACE + 4.0, 1.2], [LONG_RUN_Z, 1.2], [LONG_RUN_Z, 3.2]]:
		var run := _run_at(func(t: DfWorld) -> void:
			for z: float in [0.1, 0.35, 0.74]:
				t.box(Vector3(0, 1.34, FACE - z), Vector3(6, 0.2, 0.16)), from[1], {table = "ME", start_z = from[0]})
		assert_has(run.seen, MoveNames.SPEED_VAULT, "from %.1f, jumped at %.1f" % from)
		assert_lt(run.end_z, FACE - 0.3)

## A roof's lip with a railing on it, set back further than the body can lean in.
func test_a_railing_set_back_on_a_lip_is_vaulted_onto_the_roof_behind_it() -> void:
	var run := _run_at(func(t: DfWorld) -> void:
		t.box(Vector3(0, 0.68, FACE - 2.0), Vector3(6, 1.36, 4))
		t.box(Vector3(0, 2.45, FACE - 0.19), Vector3(6, 0.06, 0.045)), 1.0)
	assert_has(run.seen, MoveNames.SPEED_VAULT)
	assert_gt(run.peak_y, 1.8, "over the railing, not through it")
	assert_lt(run.end_z, FACE - 0.25)
	assert_almost_eq(run.end_y, 1.36, 0.05)

## A bin against a wall, with nothing behind the wall.
func test_an_obstacle_against_a_wall_is_not_vaulted_through_the_wall() -> void:
	for depth: float in [0.06, 0.4, 0.9]:
		var against := func(t: DfWorld) -> void:
			t.box(Vector3(0, 0.5, FACE - depth * 0.5), Vector3(6, 1.0, depth))
			t.skin(FACE - depth)
		for jump_at: float in [1.5, 2.5, 3.5]:
			_run_at(against, jump_at)
			w.step(60)
			assert_gt(w.character.footing.z, FACE - depth, "%.2f m deep, jumped at %.1f" % [depth, jump_at])

func test_a_jump_off_the_top_goes_the_way_the_view_was_turned_on_the_way_up_and_the_turn_costs_speed() -> void:
	for height: float in [1.4, 2.2]:
		var left_with := {}
		for turn: float in [0.0, 45.0, 90.0, NAN]:
			var forward_held := not is_nan(turn)
			DfWorld.drop(w)
			w = DfWorld.make(self)
			w.box(Vector3(0, height / 2.0, -8), Vector3(12, height, 10))
			w.place(Vector3(0, 0, 3))
			w.input.set_move(0, 1)
			var c := w.character
			for i in 200:
				if c.footing.z < -1.7:
					break
				w.step(1)
			w.input.press_jump()
			for i in 60:
				w.step(1)
				if c.moves.current_name == MoveNames.SPEED_VAULT:
					break
			w.input.release_jump()
			assert_eq(c.moves.current_name, MoveNames.SPEED_VAULT)
			c.sweep_look(-deg_to_rad(turn if forward_held else 90.0), 0.15)
			w.input.set_move(0, 1 if forward_held else 0)
			for i in 120:
				w.step(1)
				if c.moves.current_name != MoveNames.SPEED_VAULT:
					break
			assert_eq(c.moves.current_name, MoveNames.WALKING)
			left_with[turn] = c.horizontal_speed
			w.input.press_jump()
			w.step(1)
			assert_eq(c.moves.current_name, MoveNames.JUMP)
			assert_almost_eq(c.velocity.dot(c.right), 0.0, 0.05, "%.1f m, forward %s" % [height, forward_held])
		# Only at a run: under base speed the ground makes a turn's loss good at once.
		if height < 2.0:
			assert_lt(left_with[45.0], left_with[0.0] - 0.1)
			assert_lt(left_with[90.0], left_with[45.0] - 0.1)
		assert_gt(left_with[90.0], 0.5)

func test_looking_about_during_a_vault_and_back_again_costs_nothing() -> void:
	var left_with := []
	for shaken: bool in [false, true]:
		DfWorld.drop(w)
		w = DfWorld.make(self)
		w.box(Vector3(0, 0.7, -8), Vector3(12, 1.4, 10))
		w.place(Vector3(0, 0, 3))
		w.input.set_move(0, 1)
		var c := w.character
		for i in 200:
			if c.footing.z < -1.7:
				break
			w.step(1)
		w.input.press_jump()
		var straight := c.yaw
		var ticks := 0
		for i in 120:
			w.step(1)
			if c.moves.current_name == MoveNames.SPEED_VAULT:
				ticks += 1
				# Left and right by a quarter turn, and square again before the end.
				c.yaw = straight + (PI / 2.0 * (1 if ticks % 4 < 2 else -1) if shaken and ticks < 20 else 0.0)
			elif ticks > 0:
				break
		assert_gt(ticks, 20)
		assert_eq(c.moves.current_name, MoveNames.WALKING)
		left_with.append(c.horizontal_speed)
	assert_almost_eq(left_with[1], left_with[0], 1e-3)
