class_name DfDodgeJumpMove
extends DfAirborneMove

# dfgk dodge-jump-move.ts (PKG dodge_jump_move.gd): the sideways hop thrown off
# a strafe key: what a jump press on the ground becomes while A or D is held,
# W+A included.
#
# The impulse is spent ONCE, as a world vector, on entry. DO NOT push along the
# body's right each tick to "keep the dodge going": swinging the view mid-dodge
# must turn the carried sideways speed into forward speed, which is the
# side-jump boost the move exists for.
#
# It costs no speed: it does not mark the body as having jumped, so its landing
# is not capped. The ground speed limit catches it on touchdown.

## Which way the dodge went; it outlasts the push itself.
var _dodged_side := 0
## Square sideways in the world, kept by offer() for enter(); zero when entered
## by name.
var _direction := Vector3.ZERO

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.DODGE_JUMP
	cfg = character.config.move(DfDodgeJumpMoveConfig)

func pose() -> DfMovePose:
	return DfMovePose.of("", _dodged_side)

func offer(_from: DfMove) -> bool:
	var c = character
	var dodge: DfDodgeJumpMoveConfig = cfg
	var direction: Vector3 = c.dodge_direction(dodge.strafe_threshold)
	if direction.length_squared() == 0.0:
		return refuse("no strafe key held")
	if not c.consume_jump():
		return refuse("no jump pressed")
	_direction = direction
	_dodged_side = int(signf(direction.dot(c.right)))
	return true

func enter(_from: StringName, payload: Variant = null) -> void:
	var c = character
	var dodge: DfDodgeJumpMoveConfig = cfg
	if payload != null:
		_dodged_side = payload.side
		_direction = Vector3.ZERO
	# Entered by name, the caller has set the velocity already.
	if _direction.length_squared() == 0.0:
		return
	var kept := dodge.inertia_conservation
	c.velocity.x *= kept
	c.velocity.z *= kept
	c.velocity.y = dodge.base_jump_z
	c.velocity += _direction * dodge.jump_add_xy
	_direction = Vector3.ZERO
	c.telemetry.log_event("dodge at %.1f km/h" % (c.horizontal_speed * 3.6))

func tick(dt: float) -> StringName:
	apply_air_physics(dt)
	# No flag is set, so nothing is offered; asked anyway so what a dodge reaches
	# for stays the config's to say.
	var taken := probe_transition()
	if taken != &"":
		return taken
	var landed := settle_landing(dt)
	if landed != &"":
		return landed
	var dodge: DfDodgeJumpMoveConfig = cfg
	return MoveNames.FALLING if character.velocity.y <= dodge.enter_to_falling_z_speed else &""
