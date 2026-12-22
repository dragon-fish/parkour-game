class_name DfRampSlideMove
extends DfMove

# dfgk ramp-slide-move.ts: the uncontrolled slide down a chute tagged
# uncontrolled_slide, taken over by DfMove.chute() from whatever has the body on
# it. Steered sideways a little, held to max_speed, gone into Falling a moment
# after the chute is left and into Walking on a floor it can stand on.

var _normal := Vector3.UP
var _yaw := 0.0
var _start_yaw := 0.0
var _lost := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.RAMP_SLIDE
	cue = DfCue.Kind.DOWN
	group = LEGS
	enters_grounded = false
	cfg = character.config.move(DfRampSlideMoveConfig)

func enter(_from: StringName, payload: Variant = null) -> void:
	var c = character
	var ramp: DfRampSlideMoveConfig = cfg
	var normal: Vector3 = payload
	_normal = normal
	_lost = 0.0
	_start_yaw = c.yaw
	_yaw = atan2(-normal.x, -normal.z)
	# A chute flat enough to stand on is landed on first, as in ME, which ends
	# the fall: only the level speed goes into the slide.
	var arriving: float = c.horizontal_speed if normal.y >= c.body.walkable_floor_y else c.velocity.length()
	var speed := arriving * ramp.retain
	c.velocity = (normal * normal.y - Vector3.UP) * speed
	c.fall.reset(c.body.feet.y)
	c.posture.set_height(c.config.body.crouch_height)

func exit(_to: StringName) -> void:
	character.posture.stand()

func look_limits() -> DfLookLimits:
	var ramp: DfRampSlideMoveConfig = cfg
	var span := deg_to_rad(ramp.look_degrees)
	var yaw_centre := _start_yaw + DfCharacter.wrap_angle(_yaw - _start_yaw) * minf(1.0, character.moves.time / 0.5)
	return DfLookLimits.yaw(yaw_centre, span).with_pitch(-span, span)

func pose() -> DfMovePose:
	var out := DfMovePose.new()
	out.facing = look_limits().yaw_centre
	return out

func tick(dt: float) -> StringName:
	var c = character
	var ramp: DfRampSlideMoveConfig = cfg
	var body: DfKinematicBody = c.body
	if c.posture.can_stand() and can_enter(MoveNames.JUMP) and c.consume_buffered_jump():
		c.jump()
		return MoveNames.JUMP
	var v: Vector3 = c.velocity
	var gravity_scale := ramp.gravity_scale
	if _lost == 0.0:
		var speed := v.length()
		var right := _normal.cross(Vector3.UP)
		var strafe: float = c.input.strafe_axis
		if absf(strafe) > ramp.side_deadzone:
			v = (v + right * (signf(strafe) * ramp.side_control * dt)).normalized() * speed
		gravity_scale = ramp.chute_gravity_scale * (2.0 - _normal.y * _normal.y)
		c.fall.reset(body.feet.y)
	v.y -= c.config.air.gravity * gravity_scale * dt
	if v.length() > ramp.max_speed:
		v = v.normalized() * ramp.max_speed
	# Only this fall treats a walkable chute as a sliding contact.
	var walkable := body.walkable_floor_y
	body.walkable_floor_y = 0.9
	var report := body.fall(v, dt)
	body.walkable_floor_y = walkable
	c.velocity = report.velocity
	if report.landed:
		return MoveNames.WALKING
	var hit: DfShapeSweeper.Hit = report.contact if report.contact != null else body.sweep(Vector3(0.0, -0.08, 0.0))
	if hit.normal.y >= 0.6 and hit.normal.y < 0.9 and DfSurfaces.has_tag(hit.body, DfSurfaces.UNCONTROLLED_SLIDE):
		body.floor_normal = hit.normal
		_normal = hit.normal
		_yaw = atan2(-hit.normal.x, -hit.normal.z)
		_lost = 0.0
	else:
		_lost += dt
		if _lost > 0.1:
			return MoveNames.FALLING
	return &""
