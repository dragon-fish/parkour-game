class_name DfFallUncontrolledMove
extends DfAirborneMove

# dfgk fall-uncontrolled-move.ts (PKG): a fall past landing.uncontrolled_height
# below where the feet left the ground. Control is taken away in the air, not on
# impact. Entered by name from DfAirborneMove.lose_control(); it takes no
# offers, and gaining height again does not hand control back. A predicted pad
# can take over the descent.
#
# The body falls under gravity alone: no steering, no probes, no tuck undone.
# The landing cannot be rolled, whatever crouch press is buffered.

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.FALL_UNCONTROLLED
	cue = DfCue.Kind.HELPLESS
	cfg = character.config.move(DfFallUncontrolledMoveConfig)
	keeps_centred_body = true

func enter(_from: StringName, _payload: Variant = null) -> void:
	# PKG: A TERMINAL STATE: nothing armed for the flight before control was lost
	# survives into it. Left armed, a long fall turned at the top came down lying
	# on its back, unhurt.
	character.back_landing_pending = false

## PKG go_into_uncontrolled_fall ignores look as well as movement.
func look_limits() -> DfLookLimits:
	return DfLookLimits.held()

func tick(dt: float) -> StringName:
	apply_air_physics(dt, false)
	# No probe_transition() at all: the config offers nothing, and not asking
	# makes that structural.
	return settle_landing(dt, true)
