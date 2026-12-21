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

## A transient obstruction during a turn is not a crouch transition.
func pose() -> DfMovePose:
	if character.posture.standing_blocked and not can_enter(MoveNames.CROUCH):
		return DfMovePose.of("low")
	return super.pose()

func tick(dt: float) -> StringName:
	var c = character
	# A removed crouch ability cannot grant standing speed inside a duct.
	if c.posture.standing_blocked:
		var crouched: DfMoveConfig = c.config.move(DfCrouchMoveConfig)
		return &"" if ground_step(dt, crouched.speed_modifier).on_floor else MoveNames.FALLING
	var taken := try_offers(c.movement.transitions.ground)
	if taken != &"":
		return taken
	# Off the last of the floor: the fall begins from here, with no speed downward.
	return &"" if ground_step(dt).on_floor else MoveNames.FALLING
