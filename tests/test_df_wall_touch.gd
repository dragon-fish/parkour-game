extends ParkourTest

# Synthetic vertical surfaces in world space. The camera never enters the query.
const CENTER := Vector3(0, 1.4, 0)
const ARM := 0.6

func _wall(normal: Vector3, distance: float) -> Callable:
	return func(from: Vector3, to: Vector3) -> Array:
		var hit: Variant = Plane(normal, CENTER - normal * distance).intersects_segment(from, to)
		return [] if hit == null else [hit, normal]

func _step(hand: DfWallTouch, probe: Callable, forward: Vector3, side: float) -> void:
	var out := forward.cross(Vector3.UP) * side
	hand.update(probe, CENTER + out * 0.11, CENTER, forward, out, ARM, Vector3.ZERO, 1.0 / 60.0)

func test_facing_a_wall_uses_both_palms_on_their_own_sides_at_any_yaw() -> void:
	for forward: Vector3 in [Vector3.FORWARD, Vector3.LEFT, Vector3.BACK, Vector3.RIGHT]:
		for side: float in [-1.0, 1.0]:
			var hand := DfWallTouch.new()
			_step(hand, _wall(-forward, 0.45), forward, side)
			assert_gt(hand.weight, 0.0)
			assert_gt((hand.wrist - CENTER).dot(forward.cross(Vector3.UP)) * side, 0.0)

func test_passing_a_post_reaches_with_only_the_near_arm_and_releases() -> void:
	for side: float in [-1.0, 1.0]:
		var at := Transform3D(Basis.IDENTITY, CENTER + Vector3.RIGHT * side * 0.58)
		var box := [at, at.affine_inverse(), Vector3(0.1, 1, 0.1)]
		var probe := func(a: Vector3, b: Vector3) -> Array: return DfFigureGround._ray_box(a, b, box)
		var near := DfWallTouch.new()
		var far := DfWallTouch.new()
		var touched := false
		for i in 90:
			var center := CENTER + Vector3.FORWARD * (i / 30.0 - 1.0)
			var out := Vector3.RIGHT * side
			for hand in [near, far]:
				var way := out if hand == near else -out
				hand.update(probe, center + way * 0.11, center, Vector3.FORWARD, way, ARM, Vector3.FORWARD * 2.0, 1.0 / 60.0)
			if far.weight > 0.0:
				fail_test("The far hand crossed toward the post")
				return
			touched = touched or near.weight > 0.0
		assert_true(touched)
		assert_eq(near.weight, 0.0)

func test_contact_fades_on_its_own_side_through_a_turn() -> void:
	var hand := DfWallTouch.new()
	var front := _wall(Vector3.BACK, 0.45)
	for frame in 20:
		_step(hand, front, Vector3.FORWARD, 1.0)
	var previous := hand.weight
	_step(hand, front, Vector3.BACK, 1.0)
	assert_between(hand.weight, 0.001, previous - 0.001)
	assert_lt(hand.wrist.x, CENTER.x)

func test_rejects_distant_and_back_facing_surfaces() -> void:
	var hand := DfWallTouch.new()
	_step(hand, _wall(Vector3.BACK, 1.2), Vector3.FORWARD, 1.0)
	_step(hand, _wall(Vector3.FORWARD, -0.35), Vector3.FORWARD, 1.0)
	assert_eq(hand.weight, 0.0)

func test_forward_motion_does_not_extend_sideways_reach() -> void:
	var hand := DfWallTouch.new()
	# Diagonal rays can hit this wall, but walking parallel never brings it closer.
	hand.update(_wall(Vector3.LEFT, 0.85), CENTER + Vector3.RIGHT * 0.11, CENTER,
		Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD * 4.0, 1.0 / 60.0)
	assert_eq(hand.weight, 0.0)

func test_a_dangling_arm_keeps_its_bend_as_the_reach_begins() -> void:
	var hand := DfWallTouch.new()
	hand.wrist = Vector3.FORWARD * 0.5
	var start := Vector3.DOWN * 0.5
	var elbow := start * 0.5 + Vector3.BACK * 0.1
	hand.weight = 0.01
	var target := start.lerp(hand.wrist, hand.weight)
	var bend := hand.elbow_direction(Vector3.ZERO, elbow, start, target, Vector3.RIGHT)
	assert_gt(bend.dot(Vector3.BACK), 0.99)
	assert_almost_eq(bend.dot(target), 0.0, 0.0001)

func test_brief_gaps_while_approaching_a_post_do_not_reverse_the_lift() -> void:
	var hand := DfWallTouch.new()
	var post := _wall(Vector3.BACK, 0.55)
	var miss := func(_a: Vector3, _b: Vector3) -> Array: return []
	var shoulder := CENTER + Vector3.RIGHT * 0.11
	for frame in 6:
		hand.update(post, shoulder, CENTER, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD, 1.0 / 60.0)
	var raised := hand.weight
	for frame in 2:
		hand.update(miss, shoulder, CENTER, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD, 1.0 / 60.0)
	assert_eq(hand.weight, raised)
	hand.update(post, shoulder, CENTER, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD, 1.0 / 60.0)
	assert_gt(hand.weight, raised)
	for frame in 45:
		hand.update(miss, shoulder, CENTER, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD, 1.0 / 60.0)
	assert_eq(hand.weight, 0.0)

func test_a_fast_pass_limits_the_lift_until_the_runner_stops_beside_the_post() -> void:
	var at := Transform3D(Basis.IDENTITY, CENTER + Vector3.RIGHT * 0.58)
	var box := [at, at.affine_inverse(), Vector3(0.125, 1, 0.125)]
	var post := func(a: Vector3, b: Vector3) -> Array: return DfFigureGround._ray_box(a, b, box)
	var wall := _wall(Vector3.LEFT, 0.455)
	var brush := DfWallTouch.new()
	var slide := DfWallTouch.new()
	for i in 17:
		var center := CENTER + Vector3.BACK * ((16 - i) * 0.1)
		var shoulder := center + Vector3.RIGHT * 0.11
		brush.update(post, shoulder, center, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD * 6, 1.0 / 60.0)
		slide.update(wall, shoulder, center, Vector3.FORWARD, Vector3.RIGHT, ARM, Vector3.FORWARD * 6, 1.0 / 60.0)
	assert_gt(brush.weight, 0.0)
	assert_lt(brush.weight, slide.weight)
	var passing := brush.weight
	_step(brush, post, Vector3.FORWARD, 1.0)
	assert_gt(brush.weight, passing)
	assert_lt(brush.weight, 1.0)
	for frame in 30:
		_step(brush, post, Vector3.FORWARD, 1.0)
	assert_eq(brush.weight, 1.0)

func test_a_palm_keeps_level_in_a_lift_and_trails_a_run_without_shaking() -> void:
	var still := DfWallTouch.new()
	for frame in 60:
		_step(still, _wall(Vector3.BACK, 0.45), Vector3.FORWARD, 1.0)
	var rest := still.wrist - CENTER
	for travel: Vector3 in [Vector3.UP * 5.0, Vector3.DOWN * 5.0, Vector3.RIGHT * 2.0]:
		var hand := DfWallTouch.new()
		var center := CENTER
		var low := INF
		var high := -INF
		for frame in 120:
			# Frames of uneven length, as a real display gives them.
			var dt := 0.004 if frame % 3 else 0.011
			center += travel * dt
			hand.update(_wall(Vector3.BACK, 0.45), center + Vector3.RIGHT * 0.11, center, Vector3.FORWARD, Vector3.RIGHT, ARM,
				Vector3(travel.x, 0.0, travel.z), dt, travel * dt)
			if frame > 80:
				var ahead := (hand.wrist - center - rest).dot(travel.normalized())
				low = minf(low, ahead)
				high = maxf(high, ahead)
		assert_eq(hand.weight, 1.0)
		assert_lt(high - low, 0.002, "The palm shook as the body moved at %s" % travel)
		if travel.y == 0.0:
			assert_lt(high, 0.0, "Running along a wall, the palm trails")
		else:
			assert_almost_eq(low, 0.0, 0.002, "Carried by a lift, the palm keeps level")
