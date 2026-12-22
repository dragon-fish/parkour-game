class_name DfFallingMoveConfig
extends DfMoveConfig

# dfgk falling-move.ts FallingMoveConfig: a fall may still vault and grab; it
# starts no wall climb, wall run or tuck.

func _init() -> void:
	allows_turn = false
	check_for_grab = true
	check_for_vault_over = true
