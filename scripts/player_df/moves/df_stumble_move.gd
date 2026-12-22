class_name DfStumbleMove
extends DfAirborneMove

# Not dfgk's: what barbed wire and an electric fence do to a body that runs into
# them, whatever it was doing. It is driven back the way it came and reads no
# input until that is over. Entered by DfMoveMachine.force() alone, with the
# direction to be driven (horizontal, unit length) as payload; takes no offers.
#
# A fall goes on being measured through it: DO NOT reset it here, or brushing
# wire on the way down would make any drop survivable.

var _away := Vector3.ZERO

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.STUMBLE
	cfg = character.config.move(DfStumbleMoveConfig)
	# A back landing armed before it does not outlive the blow.
	in_flight = false

func look_limits() -> DfLookLimits:
	return DfLookLimits.held()

func enter(_from: StringName, payload: Variant = null) -> void:
	var c = character
	var stumble: DfStumbleMoveConfig = cfg
	_away = payload if payload is Vector3 else -c.forward
	c.posture.stand()
	set_grounded(c.velocity.y <= 0.1 and c.body.probe_floor(false))
	c.velocity = _away * stumble.push_speed if c.grounded \
		else _away * stumble.throw_speed + Vector3.UP * stumble.throw_up_speed

func tick(dt: float) -> StringName:
	var c = character
	var stumble: DfStumbleMoveConfig = cfg
	var over: bool = c.moves.time >= stumble.duration
	if c.grounded:
		if over:
			return MoveNames.WALKING
		var speed: float = stumble.push_speed * (1.0 - c.moves.time / stumble.duration)
		var before: Vector3 = c.body.position
		var report: DfKinematicBody.WalkReport = c.body.walk(_away * speed * dt)
		var moved: Vector3 = c.body.position - before
		c.velocity = Vector3(moved.x / dt, 0.0, moved.z / dt)
		set_grounded(report.on_floor)
		return &""
	apply_air_physics(dt, false)
	var next := lose_control()
	if next == &"":
		next = settle_landing(dt)
	# Down on its feet with time left: it goes on stumbling there.
	if next == MoveNames.WALKING or next == MoveNames.CROUCH:
		return next if over else &""
	return MoveNames.FALLING if next == &"" and over else next

func pose() -> DfMovePose:
	return DfMovePose.of("ground" if character.grounded else "air")
