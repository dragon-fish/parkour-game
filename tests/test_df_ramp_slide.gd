extends ParkourTest

# The seated slide down a chute (DfRampSlideMove).

var w: DfWorld

func before_each() -> void:
	w = null

## Puts the body over a chute of `degrees` falling toward +Z, moving at
## `velocity`, and steps until it slides.
func _onto_chute(degrees: float, velocity: Vector3) -> void:
	DfWorld.drop(w)
	w = DfWorld.make(self, "cylinder")
	w.ramp(0, degrees, 60.0).add_to_group(DfSurfaces.UNCONTROLLED_SLIDE)
	var a := deg_to_rad(degrees)
	w.place(Vector3(0, sin(a) * 50.0 + 1.0, -cos(a) * 50.0), PI)
	w.character.velocity = velocity
	for i in 120:
		w.step(1)
		if w.character.moves.current_name == MoveNames.RAMP_SLIDE:
			return
	fail_test("never slid")

func test_a_chute_flat_enough_to_stand_on_takes_only_the_level_speed_of_a_fall_and_a_steeper_one_all_of_it() -> void:
	_onto_chute(38, Vector3(0, -8, 0))
	assert_lt(w.character.velocity.length(), 0.5)
	_onto_chute(50, Vector3(0, -8, 0))
	assert_gt(w.character.velocity.length(), 3.0)

func test_a_diagonal_steers_down_a_chute_as_hard_as_the_strafe_alone() -> void:
	var across: Array[float] = []
	for forward in [0, 1]:
		_onto_chute(38, Vector3(0, -1, 0))
		w.input.set_move(1, forward)
		w.step(120)
		across.append(w.character.footing.x)
	assert_lt(across[0], -2.0)
	assert_almost_eq(across[1], across[0], 0.01)
