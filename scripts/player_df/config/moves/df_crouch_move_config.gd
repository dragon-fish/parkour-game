class_name DfCrouchMoveConfig
extends DfMoveConfig

# dfgk crouch-move.ts CrouchMoveConfig.

func _init() -> void:
	# PKG speed_modifier 0.4 (CrouchedPct): the crouched walk's share of the
	# ground speed limit.
	speed_modifier = 0.4
	# Its own half turn; see DfCrouchMove.tick().
	allows_turn = false
