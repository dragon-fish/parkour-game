extends ParkourTest

# The df player against barbed wire and an electric fence: a ModifierVolume that
# puts a STAGGER on whoever walks in.

var w: DfWorld

func before_each() -> void:
	w = null

func after_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)

func test_a_blow_on_the_floor_drives_the_body_back_and_gives_it_back() -> void:
	w = DfWorld.make(self, "cylinder")
	w.input.set_move(0, 1)
	w.step(60)
	var c := w.character
	var from := c.footing.z
	assert_true(c.moves.force(MoveNames.STUMBLE, Vector3.BACK))
	assert_false(c.moves.force(MoveNames.STUMBLE, Vector3.BACK), "a second blow restarted it")
	w.step(20)
	assert_eq(c.moves.current_name, MoveNames.STUMBLE)
	assert_gt(c.footing.z, from + 0.5)
	w.step(30)
	assert_eq(c.moves.current_name, MoveNames.WALKING)

func test_backing_into_it_pitches_the_body_forward_and_costs_longer() -> void:
	w = DfWorld.make(self, "cylinder")
	w.step(2)
	var c := w.character
	assert_true(c.moves.force(MoveNames.STUMBLE, Vector3.FORWARD))
	w.step(40)
	assert_eq(c.moves.current_name, MoveNames.STUMBLE)
	assert_lt(c.footing.z, -2.0)
	w.step(30)
	assert_eq(c.moves.current_name, MoveNames.WALKING)

func test_a_blow_breaks_off_a_hang() -> void:
	w = DfWorld.make(self, "cylinder",
		{only = [DfWalkingMove, DfJumpMove, DfFallingMove, DfIntoGrabMove, DfGrabMove, DfStumbleMove]})
	w.box(Vector3(0, 1.5, -3.5), Vector3(6, 3, 2))
	w.input.set_move(0, 1)
	w.step(10)
	w.input.press_jump()
	var c := w.character
	for i in 120:
		w.step(1)
		if c.moves.current_name == MoveNames.INTO_GRAB:
			w.input.set_move(0, 0)
		if c.moves.current_name == MoveNames.GRAB:
			break
	assert_eq(c.moves.current_name, MoveNames.GRAB)
	assert_true(c.moves.force(MoveNames.STUMBLE, Vector3.BACK))
	w.step(5)
	assert_eq(c.moves.current_name, MoveNames.STUMBLE)
	assert_gt(c.velocity.z, 1.0)
	w.step(90)
	assert_eq(c.moves.current_name, MoveNames.WALKING)
	assert_almost_eq(c.footing.y, 0.0, 0.05)

func test_walking_into_wire_hurts_once_and_staying_in_hurts_without_stumbling_again() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	var arena: DfArena = load("res://scenes/generated/df_arena.tscn").instantiate()
	arena.capture_mouse = false
	add_child_autofree(arena)
	await step(5)
	var p := arena.player as PlayerDf
	var spec := StatusSpec.new()
	spec.effect = Status.Effect.STAGGER
	spec.amount = 35.0
	spec.seconds = 0.1
	var wire := ModifierVolume.new()
	wire.apply = [spec] as Array[StatusSpec]
	wire.refresh_interval = 0.05
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(6, 4, 6)
	wire.add_child(shape)
	wire.position = p.global_position
	add_child_autofree(wire)
	await step(5)
	assert_eq(p.current_move_name(), MoveNames.STUMBLE)
	assert_almost_eq(p.current_hp(), 65.0, 0.01)
	assert_gt(p.screen_effects.tint_amount, 0.1)
	await step(40)
	assert_eq(p.current_move_name(), MoveNames.WALKING)
	assert_almost_eq(p.current_hp(), 65.0, 0.01, "a renewal hurt")
	await step(25)
	assert_almost_eq(p.current_hp(), 30.0, 0.01, "the pain clock did not hurt")
	assert_eq(p.current_move_name(), MoveNames.WALKING)

func test_out_of_a_fence_is_square_off_its_face_and_nowhere_from_inside_it() -> void:
	var fence := Area3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(4, 2, 0.2)
	fence.add_child(shape)
	fence.rotation.y = deg_to_rad(30)
	add_child_autofree(fence)
	var out := DfHazardSide.away_from(fence, fence.to_global(Vector3(1.2, 0.5, 0.6)))
	assert_almost_eq(out.dot(fence.global_basis.z), 1.0, 1e-3)
	assert_eq(DfHazardSide.away_from(fence, fence.global_position), Vector3.ZERO)
	assert_eq(DfHazardSide.away_from(null, Vector3.ZERO), Vector3.ZERO)
