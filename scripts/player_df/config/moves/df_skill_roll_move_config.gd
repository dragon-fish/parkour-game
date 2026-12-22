class_name DfSkillRollMoveConfig
extends DfMoveConfig

# dfgk skill-roll-move.ts SkillRollMoveConfig.

## Dial: seconds the roll lasts. PKG's duration is 1.0, stopwatch-measured in
## the original, where the roll is carried by its animation.
@export var duration := 1.0
## PKG forced_distance: metres the roll carries the body, whatever speed it
## arrived with. Travelled at a constant forced_distance / duration. DO NOT
## scale it by the arrival speed: speed buys `energy_keep`, not distance.
@export var forced_distance := 3.0
## PKG energy_keep: the share of the arrival speed the body has again when the
## roll ends.
@export var energy_keep := 0.75
## PKG aim_with_view: the roll goes along the view at touchdown; false, along
## the momentum.
@export var aim_with_view := true
## PKG min/max_look_constraint.y (5000 units), with absolute_yaw_constraint: how
## far, degrees, the view may turn either side of the heading the roll began at.
@export var look_yaw_half_span_deg := 27.5
## PKG min_look_constraint.x (MinLookConstraint -2000 units): the lowest the
## view may pitch during the roll, degrees. PKG's ceiling is +180 (the view goes
## over with the body), so above it is the view's own limit.
@export var look_pitch_min_deg := -11.0

func _init() -> void:
	# Mid-roll.
	allows_turn = false
	# A roll spends the fall it landed; a drop off its end is measured from
	# where it ends.
	fall_counts_from_exit = true
