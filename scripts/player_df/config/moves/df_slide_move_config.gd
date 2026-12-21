class_name DfSlideMoveConfig
extends DfMoveConfig

# dfgk slide-move.ts SlideMoveConfig.

## Extra entry gate, m/s. Zero leaves the normal abort speed as the only threshold.
@export var slide_entry_speed := 0.0
## PKG slide_abort_speed, m/s: below this a slide ends.
@export var slide_abort_speed := 2.5
## PKG slide_abort_time, seconds: the longest a slide runs.
@export var slide_abort_time := 2.0
## PKG min_duration, seconds: the shortest slide a press buys. Only speed or
## time ends one sooner.
@export var min_duration := 0.5
## PKG slide_steer_rate, rad/s: how fast the input may turn the slide's line.
## Zero holds the line it launched on.
@export var slide_steer_rate := 0.0
## PKG, mirrors pawn.base_friction, m/s^2. The slide's own constant
## deceleration, PKG's model, not the destination's speed-proportional ground
## friction: DO NOT replace it with speed.ground_friction.
@export var base_friction := 40.0
## PKG, mirrors pawn.braking_friction_strength.
@export var braking_friction_strength := 0.5
## PKG, mirrors pawn.upward_slide_friction_scale / downward_slide_friction_scale:
## the friction scale straight up and straight down the fall line, lerped from 1
## on the flat by grade. Unclamped, unlike walking's scale: DO NOT apply
## walking's [min, max] clamp, it would cap the uphill 5.0 at 2.0.
@export var upward_slide_friction_scale := 5.0
@export var downward_slide_friction_scale := 1.8
## PKG min/max_look_constraint.y (MinLookConstraint -10000 units), with
## absolute_yaw_constraint: how far, degrees, the view may turn either side of
## the heading the slide began at. Measured from that captured heading; DO NOT
## measure it from the current facing: that is no limit at all.
@export var look_yaw_half_span_deg := 54.9
## PKG min/max_look_constraint.x: how far, degrees, the view may pitch up or
## down while sliding.
@export var look_pitch_half_span_deg := 54.9
## PKG recovery_time: seconds after a slide ends, by any exit, during which the
## ground speed may not pass the speed the slide ended at. A slide keeps the
## speed it was entered with; it is not a way to build more.
@export var recovery_time := 1.0

func _init() -> void:
	# PKG redo_move_time: a crouch pressed this soon after a slide ends crouches
	# instead of sliding again.
	redo_move_time = 0.5
	# The legs are busy on the floor.
	allows_turn = false
	# PKG friction_modifier (FrictionModifier 0.1): the whole of what a slide
	# does to speed is cut friction.
	friction_modifier = 0.1
