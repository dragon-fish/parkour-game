class_name DfZiplineMove
extends DfHandLineMove

# dfgk mods/lines/index.ts Zipline: a cable ridden in its travel order, caught
# in the air facing along it (a jump or a dodge from under the middle counts).
# It speeds up downhill and slows uphill, never below zip_speed; crouch lets
# go, the end of the cable lets go, and a jump does nothing.

## [ME:CONFIRMED TdMove_IntoZipLine] a body is flown up to its cable at its own
## level speed and no slower than this, m/s. DO NOT give it a fixed time: from
## three metres under, that is a yank.
const RISE_SPEED := 4.0
## [ME:CONFIRMED TdZiplineVolume] a cable takes no one this near its far end.
const LANDING_STRIP := 5.0
## Metres past either end of a cable a body may still catch it.
const PAST_END := 1.0
## Metres past the sides and the ends of the original's volume a body is still
## caught: those are 0.65 m from the cable, a hand's breadth for a jump gone a
## little astray. DO NOT give any above or below, where the next cable is.
const BESIDE := 0.65

var _speed := 0.0

func _init(p_character, p_paths: Array) -> void:
	super(p_character, p_paths)
	name = MoveNames.ZIPLINE
	cooldown = 3.0

func _accepts_from(from: DfMove) -> bool:
	return from.name == MoveNames.DODGE_JUMP or super(from)

## A cable with a corridor is caught by where the body is under it, as the
## original's: its volume is a tall narrow box along the cable, tested against
## the body's middle, so that a jump anywhere under it takes hold. DO NOT widen a
## reach round the hands instead: a sphere big enough below is as big sideways.
func _within(p_path: DfLinePath, at: Vector3, sample: DfLinePath.Sample) -> bool:
	if p_path.corridor == Vector3.ZERO:
		return super(p_path, at, sample)
	var middle: Vector3 = at - Vector3.UP * (line_cfg.grip_height - character.standing_height * 0.5)
	if not p_path.hulls.is_empty():
		return p_path.hulls.any(func(hull: Array) -> bool:
			return hull.all(func(plane: Plane) -> bool:
				return plane.distance_to(middle) <= (BESIDE if absf(plane.normal.y) < 0.5 else 0.0)))
	var off: Vector3 = middle - sample.position
	if absf((at - sample.position).dot(sample.tangent)) > PAST_END:
		return false
	var right := DfLinePath.right_of(sample.tangent)
	var up := off.dot(right.cross(sample.tangent))
	return absf(off.dot(right)) <= p_path.corridor.x and up >= -p_path.corridor.y and up <= p_path.corridor.z

func _accepts(p_path: DfLinePath, point: Vector3, tangent: Vector3, p_offset: float) -> bool:
	var c = character
	return not c.grounded and c.footing.y < point.y and p_offset < p_path.length - (0.0 if p_path.corridor == Vector3.ZERO else LANDING_STRIP) \
		and c.forward.dot(DfLinePath.flat(tangent)) > 1e-6

func _attach() -> void:
	_speed = maxf(line_cfg.zip_speed, character.horizontal_speed)
	if path.corridor != Vector3.ZERO:
		var feet := path.at(offset).position
		feet.y -= line_cfg.grip_height
		_attach_time = maxf(ATTACH_TIME, feet.distance_to(_entry) / maxf(RISE_SPEED, character.horizontal_speed))

func look_limits() -> DfLookLimits:
	var tangent := path.at(offset).tangent
	var pitch := atan2(tangent.y, Vector2(tangent.x, tangent.z).length())
	return DfLookLimits.yaw(DfLinePath.yaw_of(tangent), deg_to_rad(line_cfg.zip_look_yaw)).with_pitch(
		pitch - deg_to_rad(line_cfg.zip_look_down), pitch + deg_to_rad(line_cfg.zip_look_up))

func pose() -> DfMovePose:
	var sample := path.at(offset)
	var out := DfMovePose.of()
	out.facing = DfLinePath.yaw_of(sample.tangent)
	# Nothing in the hands until they are nearly there.
	if character.moves.time >= _attach_time - ATTACH_TIME:
		out.anchor = sample.position
	out.bar = sample.tangent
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
