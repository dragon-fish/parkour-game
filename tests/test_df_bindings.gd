extends ParkourTest

# dfgk packages/parkour/test/bindings.test.ts and channels.test.ts.

func _binding_set() -> Dictionary:
	var defaults := {move_forward = ["KeyW"], jump = ["Space"], crouch = ["ShiftLeft"], walk = ["ControlLeft", "KeyC"], turn = ["KeyQ"]}
	var actions: Array = []
	for id: String in defaults:
		var keys: Array = []
		for code: String in defaults[id]:
			keys.append(DfBindings.key(code))
		actions.append({id = id, label = id, description = "", defaults = keys})
	return {actions = actions, reserved = PackedStringArray(["KeyR"])}

func test_a_stored_table_is_cleaned() -> void:
	var binding_set := _binding_set()
	var table := DfBindings.sanitize_bindings(binding_set, {
		jump = [DfBindings.wheel("down"), {kind = "key", code = 5}, DfBindings.key("KeyX")],
		crouch = [null, null],
		turn = [DfBindings.key("KeyR"), DfBindings.key("KeyE")],
		gone = [DfBindings.key("KeyG")],
	})
	assert_eq(table.jump, [DfBindings.wheel("down"), null])
	assert_eq(table.crouch, [null, null])
	assert_eq(table.turn, [null, DfBindings.key("KeyE")])
	assert_eq(table.move_forward, [DfBindings.key("KeyW"), null])
	assert_eq(table.walk, [DfBindings.key("ControlLeft"), DfBindings.key("KeyC")])
	assert_false(table.has("gone"))
	assert_eq(DfBindings.sanitize_bindings(binding_set, "nonsense"), DfBindings.default_bindings(binding_set))

func test_a_key_taken_by_another_action_is_swapped_with_what_the_slot_held() -> void:
	var table := DfBindings.default_bindings(_binding_set())
	assert_eq(DfBindings.owner_of(table, DfBindings.key("KeyQ")), "turn")
	DfBindings.bind(table, "jump", 0, DfBindings.key("KeyQ"))
	assert_eq(table.jump[0], DfBindings.key("KeyQ"))
	assert_eq(table.turn[0], DfBindings.key("Space"))
	assert_eq(DfBindings.action_key_label(table, "turn"), "空格")
	assert_eq(DfBindings.action_key_label(table, "fly"), "???")
	DfBindings.bind(table, "turn", 0, null)
	assert_eq(DfBindings.action_key_label(table, "turn"), "未绑定")

func test_the_df_defaults_are_dfgks_keys() -> void:
	var table := DfBindings.default_bindings(DfBindings.parkour_set())
	assert_eq(table.crouch, [DfBindings.key("ShiftLeft"), null])
	assert_eq(table.walk, [DfBindings.key("ControlLeft"), DfBindings.key("KeyC")])
	assert_eq(table.turn, [DfBindings.key("KeyQ"), null])

func test_a_godot_key_event_is_named_by_its_position() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_W
	assert_eq(DfBindings.code_of(event), "KeyW")
	event.physical_keycode = KEY_SHIFT
	event.location = KEY_LOCATION_LEFT
	assert_eq(DfBindings.code_of(event), "ShiftLeft")
	event.physical_keycode = KEY_SPACE
	assert_eq(DfBindings.code_of(event), "Space")

func _action(id: String, drives: StringName, invert: bool = false) -> Dictionary:
	return {id = id, drives = drives, invert = invert, label = id, description = "", defaults = []}

func test_the_app_defines_which_actions_drive_movement_with_inverted_walk_and_a_tap() -> void:
	var channels := DfMovementChannels.new([_action("rush", DfMovementChannels.WALK, true),
		_action("duck", DfMovementChannels.DOWN), _action("raise", DfMovementChannels.UP)])
	var held := {}
	var read := func(tap: String = "") -> DfMoveInput:
		return channels.read(func(id: String) -> bool: return held.has(id), func(id: String) -> bool: return tap == id)
	assert_true(read.call().walk_held)
	held["rush"] = true
	held["duck"] = true
	var first: DfMoveInput = read.call("raise")
	assert_false(first.walk_held)
	assert_true(first.jump_pressed and first.jump_held)
	assert_true(first.crouch_pressed)
	var next: DfMoveInput = read.call()
	assert_false(next.jump_pressed or next.jump_held or next.crouch_pressed)
	assert_true(next.crouch_held)
	channels.reset()
	assert_true((read.call() as DfMoveInput).crouch_pressed)

func test_diagonal_movement_is_normalised_without_weakening_the_strafe_command() -> void:
	var channels := DfMovementChannels.new([_action("forward", DfMovementChannels.FORWARD), _action("side", DfMovementChannels.LEFT)])
	var input := channels.read(func(_id: String) -> bool: return true, func(_id: String) -> bool: return false)
	assert_almost_eq(input.move.x, -sqrt(0.5), 1e-6)
	assert_almost_eq(input.move.y, sqrt(0.5), 1e-6)
	assert_eq(input.strafe_axis, -1.0)

func test_the_settings_pages_bindings_reach_the_body_and_the_chase_view() -> void:
	var kept := DfBindings.current()
	var kept_prefs := DfChaseFraming.prefs_path
	DfChaseFraming.prefs_path = "user://df_bindings_test_%d.cfg" % OS.get_process_id()
	var table := InputBindings.defaults()
	table.jump = [InputBindings.key(KEY_E), InputBindings.mouse(MOUSE_BUTTON_WHEEL_DOWN)]
	table.turn = [{}, {}]
	table.walk = [InputBindings.key(KEY_KP_ADD), {}]
	table.zoom_out = [InputBindings.key(KEY_EQUAL), {}]
	DfBindings.use_settings(table)
	assert_true(DfBindings.matches(_key(KEY_E), "jump"))
	assert_false(DfBindings.matches(_key(KEY_SPACE), "jump"))
	assert_false(DfBindings.matches(_key(KEY_Q), "turn"))
	assert_true(DfBindings.matches(_key(KEY_KP_ADD), "walk"), "a key dfgk has no name for")
	assert_true(DfBindings.matches(_key(KEY_SHIFT, KEY_LOCATION_LEFT), "crouch"))
	assert_true(DfBindings.matches(_key(KEY_SHIFT, KEY_LOCATION_RIGHT), "crouch"))
	var notch := InputEventMouseButton.new()
	notch.button_index = MOUSE_BUTTON_WHEEL_DOWN
	notch.pressed = true
	assert_true(DfBindings.matches(notch, "jump"))
	var framing := DfChaseFraming.new()
	var before := framing.back
	framing.handle(notch, true)
	assert_eq(framing.back, before, "the wheel jumps now, it must not zoom as well")
	framing.handle(_key(KEY_EQUAL), true)
	assert_gt(framing.back, before)
	DirAccess.remove_absolute(DfChaseFraming.prefs_path)
	DfChaseFraming.prefs_path = kept_prefs
	DfBindings._current = kept

func _key(code: Key, location := KEY_LOCATION_UNSPECIFIED) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.location = location
	event.pressed = true
	return event
