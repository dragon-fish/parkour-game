class_name DfScriptedInputSource
extends DfInputSource

# dfgk input/scripted-input-source.ts: input driven from code, for tests and the
# parity harness. Presses last one poll, holds persist, look lasts one poll.

var state := DfMoveInput.new()

func set_move(strafe: float, forward: float) -> void:
	state.move = Vector2(strafe, forward)
	var length := sqrt(strafe * strafe + forward * forward)
	if length > 1.0:
		state.move = Vector2(strafe / length, forward / length)
	state.strafe_axis = strafe

func press_jump() -> void:
	state.jump_pressed = true
	state.jump_held = true

func release_jump() -> void:
	state.jump_pressed = false
	state.jump_held = false

func press_crouch() -> void:
	state.crouch_pressed = true
	state.crouch_held = true

func release_crouch() -> void:
	state.crouch_pressed = false
	state.crouch_held = false

func press_turn() -> void:
	state.turn_pressed = true

## Mouse travel for the next poll only, pixels: +x turns right, +y looks down.
func look(x: float, y: float) -> void:
	state.look = Vector2(x, y)

func poll() -> DfMoveInput:
	var snapshot := state.copy()
	state.look = Vector2.ZERO
	state.jump_pressed = false
	state.crouch_pressed = false
	state.turn_pressed = false
	return snapshot
