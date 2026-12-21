class_name DfMovementChannels
extends RefCounted

# dfgk input/channels.ts: semantic actions resolved once per tick. Several
# bindings may drive the same channel.

const FORWARD := &"forward"
const BACK := &"back"
const LEFT := &"left"
const RIGHT := &"right"
const UP := &"up"
const DOWN := &"down"
const WALK := &"walk"
const TURN := &"turn"

var _previous := {}
## The actions that drive a channel: {id, drives, invert}.
var _actions: Array = []

func _init(actions: Array) -> void:
	for action: Dictionary in actions:
		if action.get("drives", &"") != &"":
			_actions.append(action)

func reset() -> void:
	_previous.clear()

## `held` and `pulse` answer, for an action id, whether it is down now and
## whether it was tapped since the last read.
func read(held: Callable, pulse: Callable) -> DfMoveInput:
	var input := DfMoveInput.new()
	var x := 0.0
	var y := 0.0
	for action: Dictionary in _actions:
		var id: String = action.id
		var down: bool = held.call(id)
		var tap: bool = pulse.call(id)
		var pressed := tap or (down and not _previous.has(id))
		if down:
			_previous[id] = true
		else:
			_previous.erase(id)
		var active := not (down or tap) if action.get("invert", false) else (down or tap)
		match StringName(action.drives):
			FORWARD:
				if active:
					y += 1.0
			BACK:
				if active:
					y -= 1.0
			LEFT:
				if active:
					x -= 1.0
			RIGHT:
				if active:
					x += 1.0
			WALK:
				input.walk_held = input.walk_held or active
			UP:
				input.jump_held = input.jump_held or active
				input.jump_pressed = input.jump_pressed or pressed
			DOWN:
				input.crouch_held = input.crouch_held or active
				input.crouch_pressed = input.crouch_pressed or pressed
			TURN:
				input.turn_pressed = input.turn_pressed or pressed
	input.strafe_axis = signf(x)
	var length := maxf(1.0, sqrt(x * x + y * y))
	input.move = Vector2(x / length, y / length)
	return input
