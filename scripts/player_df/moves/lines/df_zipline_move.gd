class_name DfZiplineMove
extends DfHandLineMove

# dfgk mods/lines/index.ts Zipline: a cable ridden in its travel order, caught
# in the air facing along it (a jump or a dodge from under the middle counts).
# It speeds up downhill and slows uphill, never below zip_speed; crouch lets
# go, the end of the cable lets go, and a jump does nothing.

var _speed := 0.0

func _init(p_character, p_paths: Array) -> void:
	super(p_character, p_paths)
	name = MoveNames.ZIPLINE
	cooldown = 3.0

func _accepts_from(from: DfMove) -> bool:
	return from.name == MoveNames.DODGE_JUMP or super(from)

func _accepts(p_path: DfLinePath, point: Vector3, tangent: Vector3, p_offset: float) -> bool:
	var c = character
	return not c.grounded and c.footing.y < point.y and p_offset < p_path.length \
		and c.forward.dot(DfLinePath.flat(tangent)) > 1e-6

func _attach() -> void:
	_speed = maxf(line_cfg.zip_speed, character.horizontal_speed)

func look_limits() -> DfLookLimits:
	var tangent := path.at(offset).tangent
	var pitch := atan2(tangent.y, Vector2(tangent.x, tangent.z).length())
	return DfLookLimits.yaw(DfLinePath.yaw_of(tangent), deg_to_rad(line_cfg.zip_look_yaw)).with_pitch(
		pitch - deg_to_rad(line_cfg.zip_look_down), pitch + deg_to_rad(line_cfg.zip_look_up))

func pose() -> DfMovePose:
	var sample := path.at(offset)
	var out := DfMovePose.of()
	out.facing = DfLinePath.yaw_of(sample.tangent)
	out.anchor = sample.position
	out.bar = DfLinePath.right_of(sample.tangent)
	return out

func tick(dt: float) -> StringName:
	var c = character
	var tangent := path.at(offset).tangent
	_speed = maxf(line_cfg.zip_speed, _speed + (line_cfg.zip_acceleration - 4.0 * tangent.y) * dt)
	var launch := tangent * _speed
	c.consume_buffered_jump()
	if c.consume_down():
		return _release(launch, false)
	offset += _speed * dt
	var feet := path.at(offset).position
	feet.y -= line_cfg.grip_height
	if not _place(feet, dt):
		return MoveNames.FALLING
	return _release(launch, false) if offset >= path.length else &""
