class_name DfLayOnGroundMoveConfig
extends DfMoveConfig

# dfgk lay-on-ground-move.ts LayOnGroundMoveConfig.

## PKG slide_deceleration: how hard the floor brakes the body while it lies
## there, m/s^2. The original's FrictionModifier 0.15 says the body SLIDES on,
## a back landing carrying its jump across the floor; the figure is PKG's own,
## since its ground friction is not the original's.
@export var slide_deceleration := 6.0
## PKG min_down_time: seconds down before a key is heard. The going-down clip
## has to have mostly played, or the get-up starts from a body still in the air.
@export var min_down_time := 0.6
## PKG get_up_time: seconds getting up takes. UAL2's KipUp is 1.17 s long.
@export var get_up_time := 1.1
## PKG Min/MaxLookConstraint yaw, +-5000 of 65536 in the original: degrees
## either side of the heading the body went down on. Absolute, for the hard
## landing's reason.
@export var look_yaw_half_span_deg := 27.5
## PKG: the pitch floor, degrees below level: lower than the original's 11,
## because the body props itself up on its hands and looking down looks along
## it. A body posed flat wants this back above level.
@export var look_pitch_down_deg := 30.0

func _init() -> void:
	# On its back: nothing to spin on.
	allows_turn = false
