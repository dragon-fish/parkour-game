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

## Thrown, not carried along: up over both ends and out from the wall. Under a
## beam there is no room for that and it still gets there.
func test_a_body_going_to_a_pipe_is_thrown_over_and_out_unless_something_is_in_the_way() -> void:
	for beam: bool in [false, true]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		_pipes([0.0, -2.0])
		var from := w.character.footing
		if beam:
			w.box(Vector3(-1, from.y + 2.0, 0), Vector3(1.0, 0.2, 3))
			w.step(1)
		_press(-1, 0)
		assert_eq(_current(), MoveNames.GRAB_TRANSFER)
		var top := -INF
		var out := -INF
		for i in 90:
			if _current() != MoveNames.GRAB_TRANSFER:
				break
			top = maxf(top, w.character.footing.y - from.y)
			out = maxf(out, w.character.footing.z - from.z)
			w.step(1)
		assert_eq(_current(), MoveNames.LADDER)
		assert_eq(top > 0.1, not beam, "rose %.2f" % top)
		assert_eq(out > 0.1, not beam, "out %.2f" % out)

## Half-way round to it is enough: the pipe is then well off the line of sight.
func test_a_view_turned_to_a_pipe_on_the_same_wall_goes_to_it_with_forward_held() -> void:
	for degrees: float in [50.0, 70.0, 90.0]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		_pipes([0.0, -2.3])
		w.character.yaw += deg_to_rad(degrees)
		_press(0, 1)
		assert_eq(_current(), MoveNames.GRAB_TRANSFER, "%d degrees" % degrees)
		_until(MoveNames.LADDER)
		assert_almost_eq(w.character.footing.x, -2.3, 0.02)

func test_a_deck_beside_a_pipe_is_gone_to_from_over_its_top_as_from_under_it() -> void:
	for over: float in [-1.2, 0.0, 0.4]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		_pipes([0.0])
		w.step(100)
		w.box(Vector3(-3.5, w.character.footing.y - over - 0.1, 0), Vector3(3, 0.2, 2))
		w.step(1)
		w.character.yaw += deg_to_rad(53.0)
		_press(-1, 0)
		assert_eq(_current(), MoveNames.GRAB_TRANSFER, "feet %.1f over it" % over)
		_until(MoveNames.GRAB)

## Bars a few centimetres thick, as a balcony's, are not to fall between the rays.
func test_up_from_a_deck_goes_to_the_thin_bar_of_its_railing() -> void:
	for lift: float in [0.0, 0.05, 0.1, 0.15]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		w.box(Vector3(0, 1.5, -4.5), Vector3(6, 3, 4))
		w.box(Vector3(0, 3.5 + lift, -2.53), Vector3(6, 0.05, 0.05))
		w.box(Vector3(0, 4.05 + lift, -2.53), Vector3(6, 0.05, 0.05))
		_hang()
		_press(0, 1)
		assert_eq(_current(), MoveNames.GRAB_TRANSFER, "lift %.2f" % lift)

## A quarter turn to the left between the walls. The view comes round only as far
## as leaves the new hold usable, and not at all when it is already looking there.
func test_the_view_is_turned_to_a_hold_round_a_corner_no_further_than_it_needs() -> void:
	for turned: float in [0.0, 30.0, 70.0]:
		DfWorld.drop(w)
		w = DfWorld.make(self, "cylinder")
		_pipes([0.0])
		w.step(100)
		w.box(Vector3(-3.5, w.character.footing.y + 0.9, 0), Vector3(3, 0.2, 2))
		w.step(1)
		var from: float = w.character.yaw
		w.character.yaw = from + deg_to_rad(turned)
		_press(-1, 0)
		assert_eq(_current(), MoveNames.GRAB_TRANSFER)
		w.input.set_move(0, 0)
		_until(MoveNames.GRAB)
		assert_almost_eq(rad_to_deg(DfCharacter.wrap_angle(w.character.yaw - from)), maxf(turned, 50.0), 1.0)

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

## Falls past a thin solid bar 3 m up, within reach of it; whether it was
## reached for as a ledge.
func _reaches_for_a_bar(lines: Array) -> bool:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	w.box(Vector3(0, 3, -2.5), Vector3(3, 0.06, 0.06))
	DfLines.install(w.character, lines)
	if not lines.is_empty():
		# Just let go of, so swinging on it is no answer this time.
		w.character.moves.registered(MoveNames.SWING).paths[0].ready_at = 1 << 30
	w.place(Vector3(0, 1.4, -1.9))
	w.input.set_move(0, 1)
	w.character.velocity = Vector3(0, -0.5, -0.5)
	w.character.moves.start(MoveNames.FALLING)
	for i in 30:
		w.step(1)
		if _current() in [MoveNames.INTO_GRAB, MoveNames.GRAB]:
			return true
	return false

func test_a_bar_to_swing_on_is_never_hung_from_as_a_ledge() -> void:
	assert_true(_reaches_for_a_bar([]), "the bar alone is a ledge; without that this proves nothing")
	assert_false(_reaches_for_a_bar([{kind = "swing", points = [Vector3(-1.5, 3, -2.5), Vector3(1.5, 3, -2.5)]}]))
