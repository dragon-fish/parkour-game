class_name DfCoilMove
extends DfAirborneMove

# dfgk coil-move.ts (PKG): the legs drawn up in mid-air. The body shortens to
# crouch height about its CENTRE, so the feet rise as far as the head comes
# down. The jump's arc carries on unchanged underneath.
#
# The short body is NOT given back when the tuck's time runs out: it is held
# through the fall that follows, until the landing, and a landing out of it goes
# to Crouch, which stands when there is room. DO NOT stand the body up early
# because a standing one would not fit below: that is true of every place a
# tuck is for (a duct mouth, a gap's far lip).

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.COIL
	cfg = character.config.move(DfCoilMoveConfig)
	keeps_centred_body = true

func offer(_from: DfMove) -> bool:
	var c = character
	var coil: DfCoilMoveConfig = cfg
	if not can_enter(MoveNames.CROUCH):
		return refuse("crouch unavailable")
	if c.horizontal_speed < coil.min_trigger_speed:
		return refuse("too slow, %.1f m/s" % c.horizontal_speed)
	# The press is spent last: too slow to tuck, it is still a roll's.
	if not c.consume_down():
		return refuse("no crouch pressed")
	return true

func enter(_from: StringName, _payload: Variant = null) -> void:
	# On the entry tick, not the next: the tuck is asked for because of what is
	# coming.
	_shorten(0.0)
	# PKG: the body travels on the tick it is handed over: the move that offered
	# it has applied this tick's gravity and not moved it. DO NOT drop this: the
	# arc stalls for a tick at every tuck.
	var c = character
	c.velocity = c.body.fall(c.velocity, c.tick_seconds).velocity

## PKG: tucked, the view cannot look far down past the knees.
func look_limits() -> DfLookLimits:
	var coil: DfCoilMoveConfig = cfg
	return DfLookLimits.pitch(deg_to_rad(coil.look_pitch_min_deg))

func tick(dt: float) -> StringName:
	var c = character
	var coil: DfCoilMoveConfig = cfg
	_shorten(c.moves.time)
	apply_air_physics(dt)
	var lost := lose_control()
	if lost != &"":
		return lost
	if c.moves.time >= coil.duration:
		return MoveNames.FALLING
	# No probe_transition(): a tuck takes hold of nothing.
	return settle_landing(dt)

## Crouch decides when to stand: the body is still tucked about its centre here
## and cannot answer that itself.
func landing_destination(fall: float, rolled: bool) -> StringName:
	var destination := super.landing_destination(fall, rolled)
	return first_available([MoveNames.CROUCH, MoveNames.WALKING]) if destination == MoveNames.WALKING else destination

func _shorten(elapsed: float) -> void:
	var c = character
	var coil: DfCoilMoveConfig = cfg
	var eased := minf(elapsed / coil.boost_duration, 1.0) if coil.boost_duration > 0.0 else 1.0
	c.posture.set_height(lerpf(c.standing_height, c.config.body.crouch_height, eased), &"centre")
