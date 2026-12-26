class_name DfWalkingMove
extends DfMove

# dfgk walking-move.ts: on the ground under the player's control -- standing,
# walking, strafing, running. Every other grounded thing the player can ask for
# starts here, as an offer to the move that does it.

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.WALKING
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfWalkingMoveConfig)

func enter(_from: StringName, _payload: Variant = null) -> void:
	character.velocity.y = 0.0

func pose() -> DfMovePose:
	if character.posture.standing_blocked:
		return DfMovePose.of("low")
	return super.pose()

func tick(dt: float) -> StringName:
	var c = character
	# A body with no room to stand is a crouched one: Crouch stands it up when
	# there is. DO NOT walk it about short: it then takes neither a crouch nor a
	# jump, and is drawn standing through the roof.
	if c.posture.standing_blocked and can_enter(MoveNames.CROUCH):
		return MoveNames.CROUCH
	# A removed crouch ability cannot grant standing speed inside a duct.
	if c.posture.standing_blocked:
		var crouched: DfMoveConfig = c.config.move(DfCrouchMoveConfig)
		return &"" if standing_step(dt, crouched.speed_modifier) else MoveNames.FALLING
	var taken := try_offers(c.movement.transitions.ground)
	if taken != &"":
		return jump_now() if taken == MoveNames.JUMP else taken
	# Off the last of the floor: the fall begins from here, with no speed downward.
	return &"" if standing_step(dt) else MoveNames.FALLING
