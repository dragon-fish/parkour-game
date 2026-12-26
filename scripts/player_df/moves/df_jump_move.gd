class_name DfJumpMove
extends DfAirborneMove

# dfgk jump-move.ts (PKG): the rise of a jump and the top of its arc. The same
# physics as Falling with more allowed: a body going up may start a wall climb,
# a wall run or a tuck, a body coming down may not, and that difference is this
# move's flags and nothing else.
#
# Offered the body, it is the plain jump: it spends the jump press and
# launches. A move with a launch of its own (a kick off a wall, a jump out of a
# slide) sets the velocity itself and returns JUMP outright.

## PKG kick_side: the side of the wall this jump kicked off, 1 right, -1 left, 0
## for any other jump. Only the figure reads it: a kick off a wall has a
## take-off of its own. Carried as the payload {kick_side}.
var _kick_side := 0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.JUMP
	cfg = character.config.move(DfJumpMoveConfig)

func enter(_from: StringName, payload: Variant = null) -> void:
	_kick_side = int(payload.get("kick_side", 0)) if payload is Dictionary else 0

func pose() -> DfMovePose:
	return DfMovePose.of("kick" if _kick_side != 0 else "", _kick_side)

func offer(_from: DfMove) -> bool:
	var c = character
	if not c.consume_jump():
		return refuse("no jump pressed")
	c.jump()
	return true

func tick(dt: float) -> StringName:
	apply_air_physics(dt)
	var taken := coil_transition()
	if taken == &"":
		taken = probe_transition()
	if taken != &"":
		if taken == MoveNames.SPEED_VAULT and character.velocity.y > 0.0:
			# A run into a vault does not stand still for the tick it is decided on.
			# The face may be met on it, and the vault is owed the speed it was met at.
			var met: Vector3 = character.velocity
			settle_landing(dt)
			character.velocity = met
		return taken
	# The body travels on the tick it hands over, too.
	var landed := settle_landing(dt)
	if landed != &"":
		return landed
	var jump_cfg: DfJumpMoveConfig = cfg
	return MoveNames.FALLING if character.velocity.y <= jump_cfg.enter_to_falling_z_speed else &""
