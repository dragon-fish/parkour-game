class_name DfJumpMoveConfig
extends DfMoveConfig

# dfgk jump-move.ts JumpMoveConfig. A rising jump may reach for everything.

## PKG enter_to_falling_z_speed: the jump becomes a fall once it is coming down
## this fast, m/s.
@export var enter_to_falling_z_speed := -2.0

func _init() -> void:
	check_for_grab = true
	check_for_vault_over = true
	check_for_wall_climb = true
	check_for_wall_run = true
	check_for_coil = true
