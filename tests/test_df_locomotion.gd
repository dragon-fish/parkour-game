extends ParkourTest

# dfgk packages/parkour/test/locomotion.test.ts: the speed model on its own.

const DT := 1.0 / 60.0

func _state() -> DfLocomotion.State:
	var s := DfLocomotion.State.new()
	s.velocity = Vector3.ZERO
	s.forward = Vector3(0, 0, -1)
	s.right = Vector3(1, 0, 0)
	return s

## Holds an input for `seconds` on a floor with the given normal; returns the state at the end.
func _run(seconds: float, forward_in: float, strafe_in: float, floor_normal: Vector3 = Vector3.UP,
		s: DfLocomotion.State = null, p: DfSpeedConfig = null) -> DfLocomotion.State:
	if s == null:
		s = _state()
	if p == null:
		p = DfSpeedConfig.new()
	var curve := DfLocomotion.build_accel_curve(p.speed_curve)
	for i in roundi(seconds * 60):
		var dir := s.forward * forward_in + s.right * strafe_in
		var sprinting := forward_in > p.sprint_input_threshold and s.velocity.dot(dir) > 0.0
		var a := DfLocomotion.sprint_acceleration(s, p, curve, forward_in, strafe_in, 0.0, DT) if sprinting \
			else DfLocomotion.walk_acceleration(s, p, forward_in, strafe_in, DT)
		s.velocity = DfLocomotion.ground_velocity(s.velocity, a, DT, DfLocomotion.slope_friction_modifier(s.velocity, floor_normal, p), p)
	return s

func test_running_on_the_flat_follows_the_speed_curve_it_is_built_from() -> void:
	var p := DfSpeedConfig.new()
	for knot in p.speed_curve.slice(1):
		var speed := _run(knot.x, 1, 0).velocity.length()
		# The curve is read back through a ten-segment approximation.
		assert_lt(absf(speed - knot.y), 0.45, "at %s s" % knot.x)
	assert_almost_eq(_run(12, 1, 0).velocity.length(), p.ground_speed, 0.05)

func test_strafing_settles_at_base_velocity_and_takes_a_running_speed_down_to_it() -> void:
	var p := DfSpeedConfig.new()
	assert_almost_eq(_run(3, 0, 1).velocity.length(), p.max_base_velocity, 0.05)
	var s := _run(8, 1, 0)
	# Sideways input with the speed still along the facing: the energy drains.
	s.velocity = Vector3(s.velocity.length(), 0, 0)
	var after := _run(5, 0, 1, Vector3.UP, s)
	assert_almost_eq(after.velocity.length(), p.max_base_velocity, 0.05)
	assert_almost_eq(after.sprint_energy, 0.0, 0.005)

func test_a_slope_taxes_the_climb_and_pays_the_descent_by_how_squarely_it_is_taken() -> void:
	var p := DfSpeedConfig.new()
	var slope := Vector3(0, cos(0.5), sin(0.5))
	var up := Vector3(0, 0, -5)
	var down := Vector3(0, 0, 5)
	var across := Vector3(5, 0, 0)
	var diagonal := Vector3(3.5, 0, -3.5)
	assert_gt(DfLocomotion.slope_friction_modifier(up, slope, p), 1.0)
	assert_lt(DfLocomotion.slope_friction_modifier(down, slope, p), 1.0)
	assert_almost_eq(DfLocomotion.slope_friction_modifier(across, slope, p), 1.0, 1e-5)
	assert_gt(DfLocomotion.slope_friction_modifier(diagonal, slope, p), 1.0)
	assert_lt(DfLocomotion.slope_friction_modifier(diagonal, slope, p), DfLocomotion.slope_friction_modifier(up, slope, p))
	assert_eq(DfLocomotion.slope_friction_modifier(up, Vector3.UP, p), 1.0)

	var flat := _run(10, 1, 0).velocity.length()
	var climbing := _run(10, 1, 0, slope).velocity.length()
	assert_lt(climbing, flat - 0.5)
	# Downhill the push runs into the hard cap.
	assert_almost_eq(_run(10, 1, 0, Vector3(0, cos(0.5), -sin(0.5))).velocity.length(), p.ground_speed, 1e-3)

func test_letting_go_brakes_to_a_stop_and_a_turn_while_running_costs_speed() -> void:
	var p := DfSpeedConfig.new()
	var s := _run(8, 1, 0)
	assert_eq(_run(1.5, 0, 0, Vector3.UP, s).velocity.length(), 0.0)

	var curve := DfLocomotion.build_accel_curve(p.speed_curve)
	var steady := _run(8, 1, 0)
	var a := _state()
	a.velocity = steady.velocity
	a.sprint_energy = steady.sprint_energy
	var b := _state()
	b.velocity = steady.velocity
	b.sprint_energy = steady.sprint_energy
	var straight := DfLocomotion.sprint_acceleration(a, p, curve, 1, 0, 0, DT)
	var turning := DfLocomotion.sprint_acceleration(b, p, curve, 1, 0, 600, DT)
	assert_lt(turning.dot(steady.forward), straight.dot(steady.forward))
