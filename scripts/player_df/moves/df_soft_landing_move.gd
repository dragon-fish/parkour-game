class_name DfSoftLandingMove
extends DfAirborneMove

# dfgk soft-landing-move.ts: the approach to a soft_landing pad. A missed pad
# still lands according to the actual height.

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.SOFT_LANDING
	cfg = character.config.move(DfSoftLandingMoveConfig)
	keeps_centred_body = true

func tick(dt: float) -> StringName:
	var c = character
	if not pad_ahead():
		var lost := lose_control()
		return lost if lost != &"" else MoveNames.FALLING
	apply_air_physics(dt, false)
	return settle_landing(dt, c.fall.fall_height >= c.config.landing.uncontrolled_height)
