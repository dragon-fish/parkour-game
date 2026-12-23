extends ParkourTest

# The df player in a level, through the shared contract: it stands where the
# level puts it, reports dfgk's moves, and lives and dies by dfgk's rules.

const ARENA := "res://scenes/generated/df_arena.tscn"

var arena: DfArena

func before_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	arena = load(ARENA).instantiate()
	arena.capture_mouse = false
	add_child_autofree(arena)
	await step(2)

func after_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)

func _player() -> PlayerDf:
	return arena.player as PlayerDf

func test_the_arena_runs_the_df_player() -> void:
	assert_true(arena.player is PlayerDf)
	assert_ne(_player().current_move_name(), &"")

func test_the_df_player_stands_on_every_start_of_every_course() -> void:
	for course: Node in arena.get_node("Courses").get_children():
		var exits: Array = course.get_meta(DfLevelData.META_COURSE)["exits"]
		for i in exits.size():
			arena.travel_to(String(course.name), i)
			await step(30)
			var feet: Vector3 = exits[i]
			var p := _player()
			var where := "%s start %d at %s" % [course.name, i, feet]
			assert_true(p.grounded, "%s: not standing" % where)
			assert_eq(p.current_move_name(), MoveNames.WALKING, where)
			assert_almost_eq(Vector2(p.global_position.x, p.global_position.z), Vector2(feet.x, feet.z), Vector2(0.3, 0.3), "%s: moved off" % where)
			# The origin is the body's centre standing: the soles plus half the standing height.
			assert_almost_eq(p.global_position.y - p.standing_height() * 0.5, p.character.footing.y, 1e-4, where)
			assert_almost_eq(p.character.footing.y, feet.y, 0.15, "%s: wrong height" % where)

func test_moves_are_reported_by_their_dfgk_names_through_move_changed() -> void:
	var p := _player()
	var seen: Array = []
	p.move_changed.connect(func(_from: StringName, to: StringName) -> void: seen.append(to))
	var input := DfScriptedInputSource.new()
	p.use_input_source(input)
	input.press_jump()
	await step(90)
	assert_has(seen, MoveNames.JUMP)
	assert_has(seen, MoveNames.FALLING)
	assert_eq(seen.back(), MoveNames.WALKING)

func test_a_blow_that_empties_the_bar_is_announced_once_and_a_respawn_restores_it() -> void:
	var p := _player()
	var deaths := [0]
	p.died.connect(func() -> void: deaths[0] += 1)
	assert_false(p.take_damage(40.0, PlayerContract.CAUSE_HAZARD))
	assert_eq(p.current_hp(), 60.0)
	assert_true(p.take_damage(80.0, PlayerContract.CAUSE_HAZARD))
	assert_false(p.take_damage(80.0, PlayerContract.CAUSE_HAZARD))
	assert_eq(deaths[0], 1)
	p.respawn_reset()
	assert_eq(p.current_hp(), 100.0)
	assert_eq(p.current_move_name(), MoveNames.WALKING)

func test_a_fall_past_control_is_a_death_from_the_fall() -> void:
	var p := _player()
	var falls := [0]
	p.died_from_fall.connect(func() -> void: falls[0] += 1)
	p.global_position += Vector3(0.0, 30.0, 0.0)
	p.reset_to_walking()
	await step(150)
	assert_eq(falls[0], 1)
	assert_lt(p.current_hp(), 1e-6)

func test_a_respawn_out_of_a_fall_leaves_no_blur_on_the_picture() -> void:
	var p := _player()
	p.character.place_footing(p.character.footing + Vector3.UP * 200.0)
	p.character.moves._switch_to(MoveNames.FALL_UNCONTROLLED, false)
	await step(60)
	assert_gt(p.screen_effects.blur, 0.0)
	arena.reset_player()
	await step(5)
	assert_ne(p.current_move_name(), MoveNames.FALL_UNCONTROLLED)
	assert_eq(p.screen_effects.blur, 0.0)

## A pane across the player's way, `ahead` metres off, and the glass that owns it.
func _pane(ahead: float) -> BreakableGlass:
	var p := _player()
	var pane := AnimatableBody3D.new()
	pane.name = "Pane"
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 2.0, 0.02)
	collision.shape = shape
	pane.add_child(collision)
	arena.add_child(pane)
	pane.global_transform = Transform3D(p.global_basis, p.global_position - p.global_basis.z * ahead)
	var glass := BreakableGlass.new()
	glass.name = "Glass"
	glass.pane = NodePath("../Pane")
	arena.add_child(glass)
	return glass

func test_a_kick_breaks_the_glass_in_front_and_only_within_reach() -> void:
	await step(30)
	var glass := _pane(2.5)
	await step(2)
	_player().kick()
	await step(40)
	assert_false(glass.is_broken(), "it broke from across the room")
	var pane: Node3D = arena.get_node("Pane")
	pane.global_position = _player().global_position - _player().global_basis.z * 0.7
	await step(2)
	assert_false(glass.is_broken(), "it broke with nobody kicking")
	_player().kick()
	await step(3)
	assert_true(glass.is_broken(), "the kick went through it")

func test_a_button_is_pressed_facing_it_and_not_with_the_back_to_it() -> void:
	await step(30)
	var p := _player()
	var zone := UseZone.new()
	zone.interact_type = UseZone.InteractType.BUTTON
	arena.add_child(zone)
	var pressed: Array = []
	zone.used.connect(func() -> void: pressed.append(true))
	# The zone's +X points out of the button, toward whoever presses it.
	zone.global_basis = Basis(p.global_basis.z, Vector3.UP, p.global_basis.z.cross(Vector3.UP))
	assert_true(p.use_trigger(zone), "the press was refused")
	assert_eq(pressed.size(), 1)
	zone.global_basis = Basis(-p.global_basis.z, Vector3.UP, (-p.global_basis.z).cross(Vector3.UP))
	assert_false(p.use_trigger(zone), "it was pressed by a back turned to it")
	assert_eq(pressed.size(), 1)

## A door's target across the way, `ahead` metres off.
func _door_target(ahead: float) -> KickTarget:
	var p := _player()
	var target := KickTarget.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.6, 2.0, 0.04)
	collision.shape = shape
	target.add_child(collision)
	arena.add_child(target)
	target.global_transform = Transform3D(p.global_basis, p.global_position - p.global_basis.z * ahead)
	return target

func test_a_door_opens_for_whoever_runs_at_it_before_they_are_there() -> void:
	await step(30)
	var p := _player()
	var input := DfScriptedInputSource.new()
	p.use_input_source(input)
	var target := _door_target(6.0)
	# At the half of the door the target does not cover.
	target.global_position += p.global_basis.x * 0.7
	var opened_at: Array[float] = []
	target.kicked.connect(func() -> void: opened_at.append(p.global_position.distance_to(target.global_position)))
	await step(30)
	assert_eq(opened_at.size(), 0, "it opened with nobody near")
	input.set_move(0.0, 1.0)
	await step(100)
	assert_eq(opened_at.size(), 1, "a run at it opened it %d times" % opened_at.size())
	if not opened_at.is_empty():
		assert_gt(opened_at[0], 1.2, "it waited until the runner was against it")

func test_a_door_run_past_stays_shut() -> void:
	await step(30)
	var p := _player()
	var input := DfScriptedInputSource.new()
	p.use_input_source(input)
	var target := _door_target(3.0)
	target.global_position += p.global_basis.x * 0.5
	target.global_basis = target.global_basis.rotated(Vector3.UP, PI * 0.5)
	watch_signals(target)
	input.set_move(0.0, 1.0)
	await step(60)
	assert_signal_not_emitted(target, "kicked")

## Some doors' targets stand just inside the leaf's own hull, and none is on the far side.
func test_a_door_opens_by_a_target_just_under_its_surface_only() -> void:
	await step(30)
	var p := _player()
	var ahead := -p.global_basis.z
	var leaf := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 2.4, 0.17)
	collision.shape = shape
	leaf.add_child(collision)
	leaf.transform = Transform3D(p.global_basis, p.global_position + ahead * 0.6)
	arena.add_child(leaf)
	var target := _door_target(0.6)
	watch_signals(target)
	target.global_position = leaf.global_position + ahead * 0.05
	await step(20)
	assert_signal_not_emitted(target, "kicked", "it opened from behind")
	target.global_position = leaf.global_position - ahead * 0.035
	await step(20)
	assert_signal_emitted(target, "kicked", "its target is 3 cm under the leaf")

## The jump key also skips a scene, and is still down when the input comes back.
func test_the_press_that_skips_a_scene_is_not_a_jump_after_it() -> void:
	var p := _player()
	var input := DfScriptedInputSource.new()
	p.use_input_source(input)
	await step(10)
	p._gate.locked = true
	await step(2)
	p._gate.locked = false
	input.press_jump()
	await step(3)
	input.release_jump()
	await step(PlayerDf.JUMP_MUTE_TICKS)
	assert_eq(p.current_move_name(), MoveNames.WALKING)
	input.press_jump()
	await step(2)
	assert_eq(p.current_move_name(), MoveNames.JUMP, "the key works again")
