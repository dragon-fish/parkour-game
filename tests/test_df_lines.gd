extends ParkourTest

# dfgk packages/parkour/test/lines.test.ts: the lines mod's moves on the fixture
# world, installed as the mod installs them (DfLines.install).

var w: DfWorld

func before_each() -> void:
	w = null

func _fresh() -> DfWorld:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	return w

func _install(records: Array) -> DfLines:
	return DfLines.install(w.character, records)

func _until(move: StringName) -> void:
	var i := 0
	while i < 720 and w.character.moves.current_name != move:
		w.step(1)
		i += 1
	assert_eq(w.character.moves.current_name, move)

func test_arc_length_and_closest_offset_agree_on_a_bent_line_with_unequal_segments() -> void:
	var p := DfLinePath.new({kind = "zipline", points = [Vector3(0, 5, 0), Vector3(0, 5, -2), Vector3(3, 1, -2)]})
	var closest := p.nearest(Vector3(1.5, 3, -4))
	assert_almost_eq(closest, 4.5, 1e-4)
	assert_almost_eq(p.at(closest).position.distance_to(Vector3(1.5, 3, -2)), 0.0, 1e-4)

func test_a_ladder_only_catches_from_the_front_descends_and_steps_out_onto_the_deck() -> void:
	_fresh()
	var c := w.character
	var lines := _install([{kind = "ladder", points = [Vector3(0, 0, -4), Vector3(0, 5, -4)]}])
	w.place(Vector3(0, 0, -4.5))
	w.input.set_move(0, 1)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	w.box(Vector3(0, 2.5, -7), Vector3(5, 5, 6))
	w.place()
	_until(MoveNames.LADDER)
	w.step(40)
	w.input.set_move(0, -1)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.005)
	w.place(Vector3(0, 0, -3.55))
	lines.reset()
	w.input.set_move(0, 1)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	_until(MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 5.0, 0.005)
	assert_lt(c.footing.z, -4.0)

func test_a_ladder_ignores_a_forward_jump_releases_along_the_turned_view_and_narrows_the_fan_while_moving() -> void:
	_fresh()
	var c := w.character
	_install([{kind = "ladder", points = [Vector3(0, 0, -0.45), Vector3(0, 9, -0.45)]}])
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.step(50)
	var climbing := c.moves.look_limits.yaw_half_span
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	w.input.release_jump()
	w.input.set_move(0, 0)
	w.step(1)
	assert_gt(c.moves.look_limits.yaw_half_span, climbing)
	w.input.look(-PI / 2.0 / w.config.view.mouse_sensitivity, 0)
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.LADDER)
	w.input.press_jump()
	w.step(1)
	assert_eq(c.moves.current_name, MoveNames.FALLING)
	assert_lt(c.velocity.x, 0.0)
	assert_gt(c.velocity.y, 0.0)
	assert_almost_eq(c.velocity.z, 0.0, 0.005)

## A launch from the bar `side` (1: approached from +Z) after `frames` ticks with
## the mouse moved `look` pixels; the velocity it left with.
## dfgk also catches the cable out of a DodgeJump from either side; those two
## cases run once DodgeJump is registered.
