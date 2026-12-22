class_name DfFallingMove
extends DfAirborneMove

# dfgk falling-move.ts (PKG): coming down -- off an edge, out of a jump past its
# top, or let go of by another move. It may still vault and grab; it starts no
# wall climb, wall run or tuck. Those belong to a rise, and saying so is Jump's
# flags.

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.FALLING
	cfg = character.config.move(DfFallingMoveConfig)
	keeps_centred_body = true

func tick(dt: float) -> StringName:
	# A jump pressed just after the floor ran out still counts.
	if try_offers([MoveNames.JUMP]) != &"":
		return MoveNames.JUMP
	apply_air_physics(dt)
	var next := lose_control()
	if next == &"":
		next = probe_transition()
	if next == &"":
		next = settle_landing(dt)
	return next
