class_name DfRampSlideMoveConfig
extends DfMoveConfig

# dfgk ramp-slide-move.ts RampSlideConfig: the uncontrolled slide down a chute
# tagged uncontrolled_slide.

## Share of gravity in the air, a moment off the chute.
@export var gravity_scale := 0.5
## Share of gravity while on the chute, on the level; it grows with the slope, by
## 1 + sin^2. DO NOT use gravity_scale there, though ME's number is the same 0.5:
## ME's falling physics doubles what it integrates, and against a chute only the
## upright half of that survives. The full share runs to max_speed in half ME's
## time, and then the strafe can hardly turn the body off the fall line.
@export var chute_gravity_scale := 0.22
## m/s.
@export var max_speed := 10.0
## The strafe's sideways steering, m/s^2, times sin(slope). All of it past
## side_deadzone, a diagonal's strafe as much as a strafe alone.
@export var side_control := 3.5
@export var side_deadzone := 0.3
## Share of the arriving speed kept on entry.
@export var retain := 0.75
## Degrees the view may turn either side of the chute's heading, and pitch.
@export var look_degrees := 27.47

func _init() -> void:
	allows_turn = false
	redo_move_time = 1.0
