extends ParkourTest

# dfgk packages/body/test/death-motion.test.ts and impact.test.ts: the
# velocities a death ragdoll is handed, and where a shot enters a capsule.

func test_an_impact_limits_only_the_incoming_speed_normal_to_the_landing_surface() -> void:
	var normal := Vector3(0, 1, 1).normalized()
	var tangent := Vector3(4, 2, -2)
	var incoming := tangent - normal * 35.0
	assert_almost_eq((DfDeathMotion.landing_velocity(incoming, normal) - tangent).length(), 9.0, 1e-5)
	assert_true((DfDeathMotion.landing_velocity(incoming, normal) + normal * 9.0).is_equal_approx(tangent))
	assert_true(DfDeathMotion.landing_velocity(tangent, normal).is_equal_approx(tangent))

func test_a_quaternion_sign_change_or_a_wrap_through_180_degrees_does_not_whip_a_limb_round() -> void:
	var start := Quaternion(Vector3.RIGHT, PI - 0.01)
	var end := Quaternion(Vector3.RIGHT, -PI + 0.01)
	assert_almost_eq(DfDeathMotion.angular_velocity(start, end, 0.01).x, 2.0, 1e-3)
	assert_almost_eq(DfDeathMotion.angular_velocity(start, -start, 0.01).length(), 0.0, 1e-3)
	assert_eq(DfDeathMotion.angular_velocity(start, end, 0.0).length(), 0.0)

func _shoot(origin: Vector3, direction: Vector3) -> float:
	return DfImpact.capsule_entry(origin, direction, Vector3.ZERO, Vector3.UP, 0.25)

func test_a_bullet_enters_the_near_side_of_a_limb_or_its_rounded_cap() -> void:
	assert_almost_eq(_shoot(Vector3(-1, 0.5, 0), Vector3.RIGHT), 0.75, 1e-5)
	assert_almost_eq(_shoot(Vector3(0, -1, 0), Vector3.UP), 0.75, 1e-5)
	assert_almost_eq(_shoot(Vector3(-1, 1.15, 0), Vector3.RIGHT), 0.8, 1e-5)

func test_a_passed_or_dodged_limb_cannot_intercept_a_bullet() -> void:
	assert_eq(_shoot(Vector3(1, 0.5, 0), Vector3.RIGHT), INF)
	assert_eq(_shoot(Vector3(-1, 1.26, 0), Vector3.RIGHT), INF)
