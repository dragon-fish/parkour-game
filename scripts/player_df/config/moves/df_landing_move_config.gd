class_name DfLandingMoveConfig
extends DfMoveConfig

# dfgk landing-move.ts LandingMoveConfig: the hard landing's hold.

## Dial: seconds the body is held. PKG's lockout_time is 2.0, measured in the
## original from the last Falling frame to the first Walking frame, where the
## hold is the knee-clutch animation's.
@export var lockout_time := 2.0
## PKG min/max_look_constraint.y (0.2 rad), with absolute_yaw_constraint: how
## far, degrees, the view may turn either side of the heading the body landed
## facing. Pitch is deliberately left free, as in PKG: DO NOT add a pitch limit.
@export var look_yaw_half_span_deg := 11.46

func _init() -> void:
	# PKG allows_turn false: the legs are busy absorbing the landing.
	allows_turn = false
