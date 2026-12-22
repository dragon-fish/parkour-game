class_name DfStumbleMoveConfig
extends DfMoveConfig

# DfStumbleMove's numbers. dfgk has no such move, so they are the original's, as
# the ME player's StumbleMove and RootMotionClip carry them.

## Hit from ahead, on the ground: seconds the body is not the player's, and how
## far back it has been driven by when, [seconds, metres]. [ME:CONFIRMED
## GetHitStumbleBwd, ended by its 0.5 s timer] DO NOT smooth it into an even
## slowing down: two thirds of it in the first tenth of a second is the blow.
@export var back_duration := 0.5
@export var back_travel := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.1, 0.71), Vector2(0.2, 0.95), Vector2(0.45, 1.11)])
## Hit from behind, backing into it: pitched forward. [ME:CONFIRMED StumbleFwd]
@export var forward_duration := 1.0
@export var forward_travel := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.25, 1.16), Vector2(0.45, 2.553)])
## In the air: the seconds, and the speeds it is thrown back and up at, m/s.
## [ME:CONFIRMED TdMove_Stumble] 300 and 80 uu/s, gethitleft's 0.8 s.
@export var air_duration := 0.8
@export var throw_speed := 3.0
@export var throw_up_speed := 0.8

func _init() -> void:
	allows_turn = false

## Metres `travel` has covered by `seconds`; it stays at its last.
static func travelled(travel: PackedVector2Array, seconds: float) -> float:
	for i in range(1, travel.size()):
		if seconds < travel[i].x:
			return remap(seconds, travel[i - 1].x, travel[i].x, travel[i - 1].y, travel[i].y)
	return travel[travel.size() - 1].y
