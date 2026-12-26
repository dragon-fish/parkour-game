class_name DfJumpConfig
extends Resource

# dfgk config.ts JumpConfig. Provenance words as in DfBodyConfig.

## ME: take-off speed, m/s.
@export var base_jump_z := 6.3
## ME: horizontal speed a jump adds along the facing, when already moving that
## way, m/s.
@export var jump_add_xy := 1.0
## Not dfgk's: the highest edge, metres above the ground the jump left, that the
## feet are lifted over while still rising, with no speed lost. DO NOT set it to 0:
## a kerb a run steps up without noticing then stops dead a jump taken against it.
## Kept over the lowest height a rising body vaults (0.48), or what lies between
## the two is a wall. ME flies the body onto such an edge first and jumps from there
## (TdMove_Jump's ledge assist).
@export var clears_edge := 0.5
## Not dfgk's: the body travels on the tick the jump is taken on. Off is dfgk's own
## tick of standing still, for the parity harness.
@export var moves_at_once := true
## Dial: seconds after walking off an edge in which a jump still counts.
@export var coyote_time := 0.12
## Dial: seconds before touching down in which a jump press is kept.
@export var buffer_time := 0.12
