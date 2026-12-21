class_name DfJumpConfig
extends Resource

# dfgk config.ts JumpConfig. Provenance words as in DfBodyConfig.

## ME: take-off speed, m/s.
@export var base_jump_z := 6.3
## ME: horizontal speed a jump adds along the facing, when already moving that
## way, m/s.
@export var jump_add_xy := 1.0
## Dial: seconds after walking off an edge in which a jump still counts.
@export var coyote_time := 0.12
## Dial: seconds before touching down in which a jump press is kept.
@export var buffer_time := 0.12
