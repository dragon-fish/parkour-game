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
## Which of the three it is, decided on entry: seconds it lasts, and the travel
## it is driven through on the ground (empty when it began in the air).
var _duration := 0.0
var _travel := PackedVector2Array()

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.STUMBLE
	cue = DfCue.Kind.HELPLESS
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
	if not c.grounded:
		_duration = stumble.air_duration
		_travel = PackedVector2Array()
		c.velocity = _away * stumble.throw_speed + Vector3.UP * stumble.throw_up_speed
		return
	# Well behind: struck on the side, it is not pitched the long way.
	var from_behind: bool = _away.dot(c.forward) > 0.5
	_duration = stumble.forward_duration if from_behind else stumble.back_duration
	_travel = stumble.forward_travel if from_behind else stumble.back_travel
	c.velocity = Vector3.ZERO

func tick(dt: float) -> StringName:
	var c = character
	var time: float = c.moves.time
	var over := time >= _duration
	if c.grounded:
		if over:
			return MoveNames.WALKING
		var step := 0.0
		if not _travel.is_empty():
			step = DfStumbleMoveConfig.travelled(_travel, time) - DfStumbleMoveConfig.travelled(_travel, time - dt)
		var before: Vector3 = c.body.position
		var report: DfKinematicBody.WalkReport = c.body.walk(_away * step)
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
