class_name DfStumbleMoveConfig
extends DfMoveConfig

# DfStumbleMove's numbers. Dials, all of them: dfgk has no such move, and ME's
# are read off an animation this project does not have.

## Seconds the body is not the player's.
@export var duration := 0.5
## On the ground: the speed the body is driven back at, m/s, dying out evenly
## over `duration`.
@export var push_speed := 4.4
## In the air: the speed it is thrown back at, and up, m/s.
@export var throw_speed := 3.0
@export var throw_up_speed := 0.8

func _init() -> void:
	allows_turn = false
