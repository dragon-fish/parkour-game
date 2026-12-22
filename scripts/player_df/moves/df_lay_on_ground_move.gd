class_name DfLayOnGroundMove
extends DfMove

# dfgk lay-on-ground-move.ts (PKG TdMove_LayOnGround): down on the back, then
# up, in one move: getting up has exactly one way in. Reached from a landing on
# the back (DfCharacter.back_landing_pending, set by a forward jump turned round
# in the air). NOT the hard landing: that is a lockout that ends on its own;
# this slides, waits for the player, and ends with a get-up.
#
# The body stays down until the player asks: jump, or forward. DO NOT put this
# on a timer: being able to stay down is the point of the original's back
# landing, and a get-up that starts on its own reads as the character acting
# without being told.

var _rising := false
## Seconds since going down, or since starting to get up.
var _elapsed := 0.0
## The view's yaw on the way down: the centre of its reach.
var _entry_yaw := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.LAY_ON_GROUND
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfLayOnGroundMoveConfig)

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	_rising = false
	_elapsed = 0.0
	_entry_yaw = c.yaw
	c.velocity.y = minf(c.velocity.y, 0.0)
	# PKG: the slide's own height, so anywhere a slide ends under a low roof this
	# fits too.
	c.posture.set_height(c.config.body.crouch_height)
	set_grounded(c.body.on_floor)

func exit(_to: StringName) -> void:
	character.posture.stand()

## "down", or "rising" while getting up: a different clip. PKG
## freeze_visual_yaw: the body faces the heading it went down on.
func pose() -> DfMovePose:
	var out := DfMovePose.of("rising" if _rising else "down")
	out.facing = _entry_yaw
	return out

func look_limits() -> DfLookLimits:
	var lay: DfLayOnGroundMoveConfig = cfg
	return DfLookLimits.yaw(_entry_yaw, deg_to_rad(lay.look_yaw_half_span_deg)).with_pitch(-deg_to_rad(lay.look_pitch_down_deg))

func tick(dt: float) -> StringName:
	var c = character
	var lay: DfLayOnGroundMoveConfig = cfg
	_elapsed += dt
	if _rising:
		c.velocity.x = 0.0
		c.velocity.z = 0.0
	else:
		# ME bAvoidLedges False: nothing holds the body back from an edge; it
		# slides off and falls lying down.
		var speed: float = c.horizontal_speed
		var kept := maxf(speed - lay.slide_deceleration * dt, 0.0) / speed if speed > 0.0 else 0.0
		c.velocity.x *= kept
		c.velocity.z *= kept
	if c.grounded:
		c.velocity.y = 0.0
		var report: DfKinematicBody.WalkReport = c.body.walk(Vector3(c.velocity.x * dt, 0.0, c.velocity.z * dt))
		c.telemetry.wall = report.wall
		set_grounded(report.on_floor)
	else:
		carry_ballistically(dt)

	# PKG: the body stays the crouch's height through the get-up and stands on
	# the way out.
	if _rising:
		return MoveNames.WALKING if _elapsed >= lay.get_up_time else &""
	var asked: bool = c.input.jump_pressed or c.input.move.y > 0.5
	if asked and c.grounded and _elapsed >= lay.min_down_time:
		# The press got the body up; it must not also be the first jump of the
		# walk that follows.
		c.consume_buffered_jump()
		# No room to stand is room to crouch: the body is already the crouch's height.
		if not c.posture.can_stand():
			return first_available([MoveNames.CROUCH, MoveNames.WALKING])
		_rising = true
		_elapsed = 0.0
	return &""
