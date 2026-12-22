extends ParkourTest

# From one hold to another on the jump press (DfGrabTransferMove).

var w: DfWorld
var _lines: DfLines

func before_each() -> void:
	w = DfWorld.make(self, "cylinder")
	_lines = null

func _current() -> StringName:
	return w.character.moves.current_name

func _until(move: StringName, frames: int = 200) -> void:
	for i in frames:
		if _current() == move:
			return
		w.step(1)
	fail_test("never %s, still %s" % [move, _current()])

func _press(x: float, y: float) -> void:
	w.input.set_move(x, y)
	w.input.press_jump()
	w.step(1)
	w.input.release_jump()

func _pipes(at: Array) -> void:
	var lines := []
	for x: float in at:
		lines.append({kind = "ladder", points = [Vector3(x, 0, -0.45), Vector3(x, 9, -0.45)]})
	_lines = DfLines.install(w.character, lines)
	w.input.set_move(0, 1)
	_until(MoveNames.LADDER)
	w.step(60)

## Hangs from a 3 m wall with a rail standing on it 0.3 m in, its top `rail`
## over the wall's.
func _hang_under_a_rail(rail: float) -> void:
	w.box(Vector3(0, 1.5, -4.5), Vector3(6, 3, 4))
	w.box(Vector3(0, 3.0 + rail / 2.0, -2.85), Vector3(6, rail, 0.1))
	_hang()

func _hang() -> void:
	w.place(Vector3(0, 0.5, -1.9))
	w.input.set_move(0, 0)
	w.character.velocity = Vector3(0, 0.5, -0.5)
	w.character.moves.start(MoveNames.FALLING)
	_until(MoveNames.GRAB)
	w.step(5)

func test_a_side_key_and_jump_on_a_pipe_goes_to_the_pipe_that_side_and_no_further_than_it_can() -> void:
	_pipes([0.0, -2.0, 2.0])
	var height := w.character.footing.y
	_press(-1, 0)
	assert_eq(_current(), MoveNames.GRAB_TRANSFER)
	w.input.set_move(0, 0)
	_until(MoveNames.LADDER)
	w.step(20)
	assert_eq(_current(), MoveNames.LADDER)
	assert_almost_eq(w.character.footing.x, -2.0, 0.02)
	assert_almost_eq(w.character.footing.y, height, 0.1)
	_press(-1, 0)
	assert_ne(_current(), MoveNames.GRAB_TRANSFER)

func test_a_wall_between_two_pipes_keeps_the_body_where_it_is() -> void:
	w.box(Vector3(-1, 4, 0), Vector3(0.1, 8, 3))
	_pipes([0.0, -2.0])
	_press(-1, 0)
	assert_ne(_current(), MoveNames.GRAB_TRANSFER)

func test_jump_under_a_rail_goes_over_it() -> void:
	_hang_under_a_rail(1.0)
	_press(0, 0)
	assert_eq(_current(), MoveNames.GRAB_TRANSFER)
	_until(MoveNames.WALKING)
	assert_lt(w.character.footing.z, -2.9)
	assert_almost_eq(w.character.footing.y, 3.0, 0.02)

func test_jump_under_a_ledge_there_is_room_to_hang_from_hangs_from_it_and_again_goes_over() -> void:
	# A plank out from the wall, with a parapet standing flush over its lip.
	w.box(Vector3(0, 2.95, -4.5), Vector3(6, 0.1, 4))
	w.box(Vector3(0, 3.95, -4.45), Vector3(6, 0.1, 4))
	_hang()
	var height := w.character.footing.y
	_press(0, 0)
	assert_eq(_current(), MoveNames.GRAB_TRANSFER)
	_until(MoveNames.GRAB)
	w.step(5)
	assert_almost_eq(w.character.footing.y, height + 1.0, 0.05)
	_press(0, 1)
	_until(MoveNames.WALKING)
	assert_lt(w.character.footing.z, -2.5)

func test_a_rail_out_of_reach_is_not_gone_up_to() -> void:
	_hang_under_a_rail(1.7)
	_press(0, 0)
	assert_eq(_current(), MoveNames.GRAB)
