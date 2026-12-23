extends ParkourTest

# A flat lip at the height named by the probe, with a face at z = 0.
func _ray(from: Vector3, to: Vector3) -> Vector3:
	if from.y != to.y:
		return from.lerp(to, 0.5)
	return Vector3(from.x, from.y, 0.0)

func test_a_catch_during_release_takes_both_hands_to_the_new_lip() -> void:
	var grip := DfHandGrip.new(_ray)
	var shoulders: Array[Vector3] = [Vector3.LEFT * 0.2, Vector3.RIGHT * 0.2]
	var ledge := {lip = Vector3.UP * 4.0, face_normal = Vector3.BACK}
	for frame in 30:
		grip.update(ledge, shoulders, 1.0, 1.0 / 60.0)
	var high := grip.targets.duplicate()
	grip.update(null, shoulders, 1.0, 1.0 / 60.0)
	ledge.lip -= Vector3.UP
	grip.update(ledge, shoulders, 1.0, 1.0 / 60.0)
	for side in 2:
		assert_true(grip.targets[side].is_equal_approx(high[side] + Vector3.DOWN))

func test_a_long_regrip_lifts_once_and_leaves_one_hand_supporting() -> void:
	var grip := DfHandGrip.new(_ray)
	var shoulders: Array[Vector3] = [Vector3.LEFT * 0.2, Vector3.RIGHT * 0.2]
	var ledge := {lip = Vector3.UP * 3.0, face_normal = Vector3.BACK}
	grip.update(ledge, shoulders, 1.0, 1.0 / 60.0)
	var start := grip.targets.duplicate()
	for side in 2:
		shoulders[side] += Vector3.RIGHT * 0.45
	var lifts := [0, 0]
	var raised := [false, false]
	for frame in 90:
		grip.update(ledge, shoulders, 1.0, 1.0 / 60.0)
		for side in 2:
			var up: bool = grip.targets[side].y > start[side].y + 0.0001
			if up and not raised[side]:
				lifts[side] += 1
			raised[side] = up
		if raised[0] and raised[1]:
			fail_test("Both grips released together")
			return
	assert_eq(lifts, [1, 1])
	for side in 2:
		assert_true(grip.targets[side].is_equal_approx(start[side] + Vector3.RIGHT * 0.45))

func test_shimmy_reaches_past_the_leading_shoulder_while_the_other_hand_holds() -> void:
	for direction: float in [-1.0, 1.0]:
		var grip := DfHandGrip.new(_ray)
		var ledge := {lip = Vector3.UP * 3.0, face_normal = Vector3.BACK}
		var shoulders: Array[Vector3] = [Vector3.LEFT * 0.2, Vector3.RIGHT * 0.2]
		grip.update(ledge, shoulders, 1.0, 1.0 / 60.0)
		var lead := 1 if direction > 0.0 else 0
		var support := grip.targets[1 - lead]
		var start := grip.targets[lead]
		var travel := Vector3.RIGHT * direction * 0.3
		for side in 2:
			shoulders[side] += travel
		grip.update(ledge, shoulders, 1.0, 1.0 / 60.0, direction, 0.98)
		assert_true(grip.targets[1 - lead].is_equal_approx(support))
		assert_gt((grip.targets[lead] - start).dot(travel.normalized()), travel.length())
