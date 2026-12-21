extends ParkourTest

# dfgk packages/engine/test/damage-camera.test.ts and death-camera.test.ts: the
# hit kick's direction and decay, the death clip family, the move out to the
# shoulder and the orbit, the fallback fall with no figure, and the dead body's
# passive tick.

var w: DfWorld

func before_each() -> void:
	w = null

func _side(camera: DfDamageCamera, x: float, facing: float) -> Vector3:
	camera.reset()
	camera.hit(false, Vector3(x, 0.0, 0.0), 1.0, facing, 0.0)
	return camera.update(0.03, false)

func test_lateral_recoil_mirrors_across_the_eye_and_respects_the_facing_at_impact() -> void:
	var camera := DfDamageCamera.new()
	var right := _side(camera, 35.0, 0.0)
	var left := _side(camera, -35.0, 0.0)
	assert_lt(right.x, 0.0)
	assert_almost_eq(left.x, -right.x, 1e-6)
	assert_almost_eq(left.z, -right.z, 1e-6)
	assert_almost_eq(_side(camera, 35.0, PI).x, left.x, 1e-6)
	assert_lt(absf(_side(camera, 10.0, 0.0).x), absf(right.x))

func test_a_blast_oscillates_pauses_without_advancing_and_expires_without_residual_aim() -> void:
	var camera := DfDamageCamera.new()
	camera.hit(true, Vector3(80.0, 0.0, 0.0), 1.0, 0.0, 0.0)
	var first := camera.update(0.06, false)
	assert_eq(camera.update(0.0, false), first)
	assert_lt(absf(camera.update(0.0, true).x), absf(first.x))
	assert_lt(camera.update(0.08, false).x * first.x, 0.0)
	assert_eq(camera.update(1.0, false), Vector3.ZERO)

func test_disabled_and_zero_impulses_are_silent_accumulated_hits_saturate_and_reset() -> void:
	var camera := DfDamageCamera.new()
	camera.hit(false, Vector3(100.0, 0.0, 0.0), 0.0, 0.0, 0.0)
	camera.hit(false, Vector3.ZERO, 1.0, 0.0, 0.0)
	assert_eq(camera.update(0.03, false), Vector3.ZERO)
	for i in 30:
		camera.hit(false, Vector3(0.0, 100.0, 0.0), 1.0, 0.0, 0.0)
	var kick := camera.update(0.03, false)
	assert_gt(kick.y, 0.0)
	assert_lt(kick.y, 0.1)
	camera.reset()
	assert_eq(camera.update(0.0, false), Vector3.ZERO)

func test_fall_takes_priority_over_the_wall_and_a_non_fall_selects_once_per_death() -> void:
	w = DfWorld.make(self)
	var c := w.character
	w.box(Vector3(0.0, 1.5, -1.2), Vector3(4.0, 3.0, 0.2))
	assert_eq(DfDeathCamera.death_pose(c, PlayerContract.CAUSE_FALL, 0.0), "fall")
	assert_eq(DfDeathCamera.death_pose(c, PlayerContract.CAUSE_HAZARD, 0.0), "wall")
	var camera := DfDeathCamera.new()
	var update := func() -> void:
		camera.update(c, PlayerContract.CAUSE_VOLUME, 0.0, false, 0.2, Vector2.ZERO)
	update.call()
	c.teleport(Vector3(8.0, 0.0, 0.0), 0.0)
	update.call()
	assert_eq(camera.pose, "wall")
	assert_eq(camera.blend, 1.0)
	camera.reset()
	update.call()
	assert_eq(camera.pose, "forward")
	camera.reset()
	camera.update(c, PlayerContract.CAUSE_FALL, 0.0, false, 0.2, Vector2.ZERO)
	assert_eq(camera.blend, 0.0)
	assert_gt(camera.lift, 0.0)
	assert_gt(camera.pitch, 0.0)

func test_without_a_model_the_eye_travels_sideways_as_it_rolls_and_stays_above_ground() -> void:
	var rest := DfDeathCamera.unmounted_fall(4.0, 1.6, -1.0)
	assert_gt(float(rest.y), 0.0)
	assert_gt(float(rest.x), 0.0)
	assert_almost_eq(float(rest.pitch), 0.0, 1e-6)
	assert_almost_eq(float(rest.roll), PI / 2.0, 1e-6)

func test_an_airborne_death_carries_momentum_slides_against_a_wall_and_settles_without_another_landing() -> void:
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0.0, 5.0, -3.0), Vector3(8.0, 10.0, 0.25))
	w.place(Vector3(0.0, 6.0, 0.0))
	var c := w.character
	c.velocity = Vector3(2.0, 3.0, -7.0)
	var landings := [0]
	c.landed_listeners.append(func(_h: float, _r: bool) -> void: landings[0] += 1)
	w.input.press_jump()
	c.tick_passive(DfWorld.TICK)
	assert_gt(c.footing.y, 6.0)
	assert_lt(c.render_feet(0.5).z, 0.0)
	for i in 125:
		c.tick_passive(DfWorld.TICK)
	assert_gt(c.footing.x, 1.0)
	assert_gt(c.footing.z, -3.0)
	assert_lt(c.footing.z, -2.0)
	assert_true(c.grounded)
	assert_eq(c.velocity.length(), 0.0)
	assert_eq(landings[0], 0)

func test_the_death_orbit_takes_over_at_once_outside_never_turning_the_body_or_carrying_locked_input() -> void:
	w = DfWorld.make(self)
	var c := w.character
	var sensitivity := c.config.view.mouse_sensitivity
	var camera := DfDeathCamera.new()
	var input := Vector2(70.0, 20.0)
	camera.update(c, PlayerContract.CAUSE_FALL, 0.0, false, DfWorld.TICK, input)
	assert_eq(camera.yaw, c.yaw)
	camera.reset()
	camera.update(c, PlayerContract.CAUSE_FALL, 0.0, true, DfWorld.TICK, input)
	assert_lt(camera.yaw, c.yaw)
	assert_eq(camera.body_yaw, 0.0)
	var pitch := camera.pitch
	camera.update(c, PlayerContract.CAUSE_FALL, 0.0, true, DfWorld.TICK, Vector2(0.0, -40.0))
	assert_gt(camera.pitch, pitch)
	camera.reset()
	camera.update(c, PlayerContract.CAUSE_HAZARD, 0.0, false, 0.02, input)
	assert_eq(camera.yaw, c.yaw)
	camera.update(c, PlayerContract.CAUSE_HAZARD, 0.0, false, 0.2, input)
	assert_almost_eq(camera.yaw, c.yaw - input.x * sensitivity, 1e-9)

func test_flight_guidance_yields_to_direct_look_then_resumes_only_at_speed() -> void:
	w = DfWorld.make(self)
	var c := w.character
	var camera := DfDeathCamera.new()
	var fast := Vector3(-12.0, 0.0, 0.0)
	camera.orbit(c, Vector2.ZERO, DfWorld.TICK, fast)
	assert_gt(camera.yaw, c.yaw)
	var before := camera.yaw
	camera.orbit(c, Vector2(120.0, 0.0), DfWorld.TICK, fast)
	assert_almost_eq(camera.yaw, before - 120.0 * c.config.view.mouse_sensitivity, 1e-8)
	var manual := camera.yaw
	camera.orbit(c, Vector2.ZERO, 0.25, fast)
	assert_eq(camera.yaw, manual)
	camera.orbit(c, Vector2.ZERO, 1.0, Vector3.ZERO)
	assert_eq(camera.yaw, manual)
	camera.orbit(c, Vector2.ZERO, DfWorld.TICK, fast)
	assert_gt(camera.yaw, manual)

func test_a_first_person_ragdoll_lead_in_never_orbits_even_from_the_chase_view() -> void:
	w = DfWorld.make(self)
	for chase in [false, true]:
		var camera := DfDeathCamera.new()
		for i in 45:
			camera.update(w.character, PlayerContract.CAUSE_HAZARD, 0.0, chase, DfWorld.TICK, Vector2(20.0, 10.0), true)
			assert_eq(camera.blend, 0.0)
			assert_eq(camera.yaw, 0.0)
		assert_eq(camera.pose, "forward")
