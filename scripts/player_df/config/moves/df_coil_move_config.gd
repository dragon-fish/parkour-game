class_name DfCoilMoveConfig
extends DfMoveConfig

# dfgk coil-move.ts CoilMoveConfig. None of the grab, vault or wall flags, and
# that is the move: a tuck is the player asking NOT to take hold of what is
# coming. DO NOT turn them on to "fix" a coil that passes a ledge in reach.

## PKG duration (CoilTime): seconds the tuck owns the body; the legs stay up for
## all of it.
@export var duration := 0.5
## PKG boost_duration (HeightBoostDuration): seconds the body takes to reach the
## tucked height.
@export var boost_duration := 0.25
## PKG min_trigger_speed: below this horizontal speed, m/s, a crouch pressed in
## the air does nothing.
@export var min_trigger_speed := 1.0
## PKG min_look_constraint.x (MinLookConstraint -5000 units): the lowest the view
## may pitch while tucked, degrees; the legs are folded in front of the chest.
## Upward and yaw are free, as in PKG: DO NOT transcribe the CDO's +165 as a
## ceiling.
@export var look_pitch_min_deg := -27.5

func _init() -> void:
	allows_turn = false
