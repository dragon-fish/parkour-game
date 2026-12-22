class_name DfLandingMove
extends DfMove

# dfgk landing-move.ts (PKG): the hard landing's hold, a fall from the hard
# landing height that was not rolled out of. The body is stopped and kept where
# it landed for the whole lockout; this move reads no input at all, which is the
# penalty. DO NOT let the move keys walk the body out early: rolling is the way
# out of this, not walking.
#
# Reached by name from a settled landing (DfAirborneMove.landing_destination);
# it takes no offers.

## The view's yaw at touchdown: the centre of its reach.
var _entry_yaw := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.LANDING
	cue = DfCue.Kind.HELPLESS
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfLandingMoveConfig)

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	_entry_yaw = c.yaw
	c.velocity = Vector3.ZERO
	# PKG: declared from the body, not assumed: the landing that sends the body
	# here has just found the floor, and that is what this repeats.
	set_grounded(c.body.on_floor)
	# PKG: a body still shrunk by a crouch or slide stands back up, now or once
	# there is room: the lockout never looks at its height again.
	c.posture.stand()

## PKG: the body cannot act during the lockout, so the view is held to a narrow
## fan ahead of it.
func look_limits() -> DfLookLimits:
	var landing: DfLandingMoveConfig = cfg
	return DfLookLimits.yaw(_entry_yaw, deg_to_rad(landing.look_yaw_half_span_deg))

## "down" in the crouch the impact ends in, "rising" out of it. Presentation
## only: the body's own height is a standing one throughout.
func pose() -> DfMovePose:
	var landing: DfLandingMoveConfig = cfg
	return DfMovePose.of("rising" if character.moves.time >= landing.lockout_time - landing.rise_time else "down")

func tick(dt: float) -> StringName:
	var c = character
	var landing: DfLandingMoveConfig = cfg
	if c.grounded:
		# PKG: held on the floor: no horizontal travel, nothing carried.
		c.velocity = Vector3.ZERO
		set_grounded(c.body.walk(Vector3.ZERO).on_floor)
	else:
		# PKG: off the floor the hold is no reason to hang in the air.
		carry_ballistically(dt)
	return MoveNames.WALKING if c.moves.time >= landing.lockout_time else &""
