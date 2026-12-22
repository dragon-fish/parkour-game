class_name DfCrouchMove
extends DfMove

# dfgk crouch-move.ts: the standing crouch -- the body at crouch height, walking
# at a reduced speed. Entered from Walking on a crouch press that the slide
# refused, from a slide that ran out with the key held or under a roof, and
# from landings that leave the body low.
#
# Releasing the key stands the body up only where there is headroom: under a
# low roof it stays crouched and keeps moving. There is no jump out of a crouch;
# a jump pressed here stays buffered for Walking, as in PKG.

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.CROUCH
	cue = DfCue.Kind.DOWN
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfCrouchMoveConfig)

func offer(_from: DfMove) -> bool:
	# Slide is asked first in the ground order; a press it refused lands here.
	if not character.grounded:
		return refuse("not on the ground")
	if not character.consume_down():
		return refuse("no crouch pressed")
	return true

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	# The same height a slide uses, so a slide that settles into a crouch never
	# changes the body and never needs a headroom check of its own.
	c.posture.set_height(c.config.body.crouch_height)
	c.velocity.y = 0.0

func exit(_to: StringName) -> void:
	# A request, not a restore: a crouch that walks off a ledge under a roof
	# falls crouched rather than standing up into the roof.
	character.posture.stand()

## Turning round, the whole body comes with the view.
func pose() -> DfMovePose:
	var out := DfMovePose.of()
	if character.sweeping_look:
		out.facing = character.yaw
	return out

func tick(dt: float) -> StringName:
	var c = character
	# The half turn, made here. DO NOT hand it to Turn180: that one is made
	# standing up, and in a duct its figure goes through the roof.
	if c.input.turn_pressed and not c.sweeping_look and c.consume_buffered_turn():
		c.sweep_look(DfTurn180Move.CLOCKWISE * PI, (c.config.move(DfTurn180MoveConfig) as DfTurn180MoveConfig).turn_time)
	if not ground_step(dt).on_floor:
		c.velocity.y = 0.0
		return MoveNames.FALLING
	if not c.input.crouch_held and c.posture.can_stand():
		return MoveNames.WALKING
	return &""
