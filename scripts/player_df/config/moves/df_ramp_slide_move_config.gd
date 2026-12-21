class_name DfRampSlideMoveConfig
extends DfMoveConfig

# dfgk ramp-slide-move.ts RampSlideConfig: the uncontrolled slide down a chute
# tagged uncontrolled_slide.

## Share of gravity along the chute.
@export var gravity_scale := 0.5
## m/s.
@export var max_speed := 10.0
## The strafe's sideways steering, m/s^2.
@export var side_control := 3.5
## Share of the arriving speed kept on entry.
@export var retain := 0.75
## Degrees the view may turn either side of the chute's heading, and pitch.
@export var look_degrees := 27.47

func _init() -> void:
	allows_turn = false
	redo_move_time = 1.0
