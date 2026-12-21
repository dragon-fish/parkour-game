class_name DfMoveInput
extends RefCounted

# dfgk packages/parkour/src/input/move-input.ts: one physics tick's worth of
# player intent.

## x is strafe (+ right), y is forward (+ ahead); length at most 1.
var move := Vector2.ZERO
## How far the strafe axis itself is pushed, before move's normalisation.
var strafe_axis := 0.0
## Mouse travel since the last poll, pixels: x right, y down.
var look := Vector2.ZERO
var jump_pressed := false
var jump_held := false
var walk_held := false
var crouch_held := false
var crouch_pressed := false
var turn_pressed := false

func copy() -> DfMoveInput:
	var out := DfMoveInput.new()
	out.move = move
	out.strafe_axis = strafe_axis
	out.look = look
	out.jump_pressed = jump_pressed
	out.jump_held = jump_held
	out.walk_held = walk_held
	out.crouch_held = crouch_held
	out.crouch_pressed = crouch_pressed
	out.turn_pressed = turn_pressed
	return out
