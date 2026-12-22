class_name DfSkillRollMove
extends DfMove

# dfgk skill-roll-move.ts (PKG): the roll out of a landing that would otherwise
# have been a hard one. Entered by name from a settled landing that a buffered
# crouch press turned into a roll (DfAirborneMove.settle_landing); it takes no
# offers.
#
# Not steerable: the direction is fixed at touchdown, from the VIEW rather than
# the momentum, and the roll travels a fixed distance in a fixed time with the
# body crouch-high. Rolling off an edge does not end it: gravity takes the body
# at once and the roll keeps its clock. DO NOT cut to Falling the moment the
# floor runs out.

## Fixed at touchdown; zero only for a degenerate facing.
var _direction := Vector3.ZERO
var _speed := 0.0
## Horizontal speed the body is given back at the end, m/s.
var _kept_speed := 0.0
## The ground ran out mid-roll.
var _airborne := false
## The view's yaw at touchdown: the centre of its reach.
var _entry_yaw := 0.0
## The view has been brought level since the roll began.
var _levelled := false

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.SKILL_ROLL
	cue = DfCue.Kind.ROLLING
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfSkillRollMoveConfig)

## PKG camera_spin: one whole turn. The view's own pitch is brought level
## meanwhile (see look_limits), so the two end level together.
func pose() -> DfMovePose:
	var roll: DfSkillRollMoveConfig = cfg
	var out := DfMovePose.new()
	out.spin = {total = TAU, over = roll.duration}
	return out

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var roll: DfSkillRollMoveConfig = cfg
	_airborne = false
	_entry_yaw = c.yaw
	_levelled = false
	_speed = roll.forced_distance / maxf(roll.duration, 0.001)
	# "energy x energy_keep" in PKG: the share of the speed landed with.
	_kept_speed = c.horizontal_speed * roll.energy_keep
	var aim: Vector3 = c.forward if roll.aim_with_view else Vector3(c.velocity.x, 0.0, c.velocity.z)
	if aim.length_squared() <= 1e-4:
		aim = c.forward
	_direction = aim.normalized() if aim.length_squared() > 1e-4 else Vector3.ZERO
	c.posture.set_height(c.config.body.crouch_height)

## PKG: the facing is pinned through the roll: the view turns only a little off
## the roll's heading, and barely below level. The roll begins by bringing the
## view LEVEL (PKG's set_pitch(0)): the head goes over with the body, and a view
## left staring at the floor or the sky would come out of the roll there. It is
## brought level by a reach of zero that the view closes in on, never by writing
## the pitch.
##
## FIRST PERSON ONLY, the levelling (PKG) and the floor under the pitch
## (poolcore). From outside the body the view does not go over with it: there is
## nothing to come out level for, and a third-person view usually looks down on
## the body, well under the floor; either would only be seen pulling the camera
## up. The pitch is left where it was.
func look_limits() -> DfLookLimits:
	var roll: DfSkillRollMoveConfig = cfg
	var limits := DfLookLimits.yaw(_entry_yaw, deg_to_rad(roll.look_yaw_half_span_deg))
	if character.view_from_outside:
		return limits
	if not _levelled:
		return limits.with_pitch(0.0, 0.0)
	return limits.with_pitch(deg_to_rad(roll.look_pitch_min_deg))

func tick(dt: float) -> StringName:
	var c = character
	var roll: DfSkillRollMoveConfig = cfg
	if absf(c.pitch) < 1e-3:
		_levelled = true
	c.velocity.x = _direction.x * _speed
	c.velocity.z = _direction.z * _speed
	if _airborne:
		# Landing again mid-roll resumes the grounded path.
		_airborne = not carry_ballistically(dt).landed
	else:
		c.velocity.y = 0.0
		var before: Vector3 = c.body.position
		var report: DfKinematicBody.WalkReport = c.body.walk(Vector3(c.velocity.x * dt, 0.0, c.velocity.z * dt))
		var moved: Vector3 = c.body.position - before
		# What the body actually did: a wall takes the roll's speed.
		c.velocity.x = moved.x / dt
		c.velocity.z = moved.z / dt
		c.telemetry.stepped = report.stepped
		c.telemetry.step_refusal = report.step_refusal
		c.telemetry.wall = report.wall
		set_grounded(report.on_floor)
		# First tick off the edge: the vertical channel is gravity's from here.
		if not report.on_floor:
			_airborne = true
	c.telemetry.wanted_speed = _speed

	if c.moves.time < roll.duration:
		return &""
	if not c.grounded:
		return MoveNames.FALLING
	# PKG: a roll ending under something low stays crouched: Walking would run a
	# crouch-high body at full speed until there was room to stand.
	if not c.posture.can_stand():
		return first_available([MoveNames.CROUCH, MoveNames.WALKING])
	return MoveNames.WALKING

func exit(_to: StringName) -> void:
	var c = character
	# Travel the roll did not stop gets the kept speed back, along itself.
	var speed: float = c.horizontal_speed
	if speed > 0.01 and _kept_speed > speed:
		c.velocity.x *= _kept_speed / speed
		c.velocity.z *= _kept_speed / speed
	c.posture.stand()
