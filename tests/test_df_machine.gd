extends ParkourTest

# dfgk packages/parkour/test/machine.test.ts: the machine's own rules, shown
# with moves that do nothing but answer.

var w: DfWorld

func before_each() -> void:
	w = null

func _offered() -> Array:
	var out: Array = []
	for offer: Dictionary in w.character.telemetry.offers:
		out.append(offer.move)
	return out

func _current() -> StringName:
	return w.character.moves.current_name

func _kinds(stubs: Array) -> Array:
	var out: Array = []
	for s: Dictionary in stubs:
		out.append(s.kind)
	return out

# --- offers ----------------------------------------------------------------------

func test_a_rising_jump_asks_every_airborne_affordance_in_order_and_a_fall_asks_fewer() -> void:
	var stubs: Array = []
	for name in [MoveNames.COIL, MoveNames.WALL_CLIMB, MoveNames.WALL_RUN, MoveNames.SPEED_VAULT, MoveNames.INTO_GRAB]:
		stubs.append(DfStubMove.make(name))
	w = DfWorld.make(self, "cylinder", {moves = _kinds(stubs)})
	w.step(2)
	w.input.press_jump()
	w.step(2)
	assert_eq(_current(), MoveNames.JUMP)
	assert_eq(_offered(), [MoveNames.COIL, MoveNames.WALL_CLIMB, MoveNames.WALL_RUN, MoveNames.SPEED_VAULT, MoveNames.INTO_GRAB])
	var i := 0
	while i < 60 and _current() != MoveNames.FALLING:
		w.step(1)
		i += 1
	w.step(1)
	assert_eq(_current(), MoveNames.FALLING)
	# The coyote jump first, then only what a fall may take.
	assert_eq(_offered(), [MoveNames.JUMP, MoveNames.SPEED_VAULT, MoveNames.INTO_GRAB])

func test_the_first_move_to_accept_takes_the_body_and_those_after_it_are_not_asked() -> void:
	var climb := DfStubMove.make(MoveNames.WALL_CLIMB)
	var run := DfStubMove.make(MoveNames.WALL_RUN, {accepts = func(_s, _f) -> bool: return true})
	var vault := DfStubMove.make(MoveNames.SPEED_VAULT, {accepts = func(_s, _f) -> bool: return true})
	w = DfWorld.make(self, "cylinder", {moves = _kinds([climb, run, vault])})
	w.step(2)
	w.input.press_jump()
	w.step(1)
	assert_eq(_current(), MoveNames.WALL_RUN)
	assert_eq(climb.log.asked, [MoveNames.JUMP])
	assert_eq(vault.log.asked, [])
	assert_eq(run.log.entered, [{from = MoveNames.JUMP, payload = null}])
	assert_eq(w.character.telemetry.offers.back(), {move = MoveNames.WALL_RUN, refusal = ""})
	for offer: Dictionary in w.character.telemetry.offers:
		if offer.move == MoveNames.WALL_CLIMB:
			assert_eq(offer.refusal, "stub says no")

func test_a_move_that_is_not_registered_is_simply_not_asked() -> void:
	w = DfWorld.make(self, "cylinder", {only = [DfWalkingMove, DfJumpMove, DfFallingMove]})
	w.step(2)
	w.input.press_jump()
	w.step(2)
	assert_eq(_current(), MoveNames.JUMP)
	assert_eq(_offered(), [])
	w.step(120)
	assert_eq(_current(), MoveNames.WALKING)

func test_a_crouch_press_a_slide_refuses_is_still_there_for_the_crouch() -> void:
	var slide := DfStubMove.make(MoveNames.SLIDE, {grounded = true,
		accepts = func(s, _f) -> bool: return s.character.horizontal_speed > 100 and s.character.consume_down()})
	var crouch := DfStubMove.make(MoveNames.CROUCH, {grounded = true,
		accepts = func(s, _f) -> bool: return s.character.consume_down()})
	w = DfWorld.make(self, "cylinder", {moves = _kinds([slide, crouch])})
	w.step(2)
	assert_eq(crouch.log.entered, [])
	w.input.press_crouch()
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	assert_eq(slide.log.asked.back(), MoveNames.WALKING)

func test_the_turn_key_offers_the_half_turn_out_of_a_move_that_allows_it_only() -> void:
	var turn := DfStubMove.make(MoveNames.TURN_180, {accepts = func(_s, _f) -> bool: return true})
	w = DfWorld.make(self, "cylinder", {moves = [turn.kind]})
	w.box(Vector3(0, 1, 10), Vector3(10, 2, 10))
	w.place(Vector3(0, 2, 7))
	w.input.set_move(0, 1)
	var i := 0
	while i < 120 and _current() != MoveNames.FALLING:
		w.step(1)
		i += 1
	w.input.press_turn()
	w.step(1)
	assert_eq(_current(), MoveNames.FALLING)
	w.step(120)
	assert_eq(_current(), MoveNames.WALKING)
	w.input.press_turn()
	w.step(1)
	assert_eq(_current(), MoveNames.TURN_180)

# --- transitions -----------------------------------------------------------------

func test_a_move_cannot_be_reentered_until_its_cooldown_has_run_by_offer_or_by_name() -> void:
	var config := DfMoveConfig.new()
	config.redo_move_time = 0.5
	var vault := DfStubMove.make(MoveNames.SPEED_VAULT, {grounded = true, config = config, accepts = func(_s, _f) -> bool: return true})
	var crouch := DfStubMove.make(MoveNames.CROUCH, {grounded = true})
	w = DfWorld.make(self, "cylinder", {moves = _kinds([vault, crouch])})
	var machine := w.character.moves
	w.step(2)
	w.input.press_jump()
	w.step(2)
	assert_eq(_current(), MoveNames.SPEED_VAULT)
	assert_true(machine.can_enter(MoveNames.SPEED_VAULT))

	vault.log.next = MoveNames.CROUCH
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)
	assert_false(machine.can_enter(MoveNames.SPEED_VAULT))

	# Named outright while cooling down: the intent is dropped and the body stays.
	crouch.log.next = MoveNames.SPEED_VAULT
	w.step(1)
	assert_eq(_current(), MoveNames.CROUCH)

	w.step(ceili(0.5 / DfWorld.TICK) + 1)
	assert_true(machine.can_enter(MoveNames.SPEED_VAULT))
	crouch.log.next = MoveNames.SPEED_VAULT
	w.step(1)
	assert_eq(_current(), MoveNames.SPEED_VAULT)

	# Offered while cooling down: not asked at all.
	vault.log.next = MoveNames.WALKING
	w.step(1)
	var asked: int = vault.log.asked.size()
	w.input.press_jump()
	w.step(3)
	assert_eq(_current(), MoveNames.JUMP)
	assert_eq(vault.log.asked.size(), asked)
	for offer: Dictionary in w.character.telemetry.offers:
		if offer.move == MoveNames.SPEED_VAULT:
			assert_string_contains(offer.refusal, "cooling down")

func test_what_a_move_hands_over_with_reaches_the_next_move_and_no_other() -> void:
	var grab := DfStubMove.make(MoveNames.INTO_GRAB, {accepts = func(_s, _f) -> bool: return true})
	var crouch := DfStubMove.make(MoveNames.CROUCH, {grounded = true})
	w = DfWorld.make(self, "cylinder", {moves = _kinds([grab, crouch])})
	w.step(2)
	w.input.press_jump()
	w.step(2)
	assert_eq(_current(), MoveNames.INTO_GRAB)
	grab.log.payload = {ledge = 42}
	grab.log.next = MoveNames.CROUCH
	w.step(1)
	assert_eq(crouch.log.entered, [{from = MoveNames.INTO_GRAB, payload = {ledge = 42}}])
	crouch.log.next = MoveNames.INTO_GRAB
	w.step(1)
	assert_eq(grab.log.entered.back(), {from = MoveNames.CROUCH, payload = null})

func test_the_ground_state_is_the_entered_moves_declaration_until_the_move_says_otherwise() -> void:
	var hang := DfStubMove.make(MoveNames.INTO_GRAB, {grounded = false, accepts = func(_s, _f) -> bool: return true})
	var crouch := DfStubMove.make(MoveNames.CROUCH, {grounded = true})
	w = DfWorld.make(self, "cylinder", {moves = _kinds([hang, crouch])})
	w.step(2)
	assert_true(w.character.grounded)
	w.input.press_jump()
	w.step(2)
	assert_eq(_current(), MoveNames.INTO_GRAB)
	assert_false(w.character.grounded)
	hang.log.next = MoveNames.CROUCH
	w.step(1)
	assert_true(w.character.grounded)
	w.character.set_grounded(false)
	assert_false(w.character.moves.grounded)

func test_naming_a_move_that_does_not_exist_is_an_error_not_a_silence() -> void:
	var crouch := DfStubMove.make(MoveNames.CROUCH, {grounded = true, accepts = func(s, _f) -> bool: return s.character.consume_down()})
	w = DfWorld.make(self, "cylinder", {moves = [crouch.kind]})
	w.step(2)
	w.input.press_crouch()
	w.step(1)
	crouch.log.next = &"NoSuchMove"
	w.step(1)
	assert_push_error("is not registered")
