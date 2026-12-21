class_name DfLadderMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts Ladder: climbed with the forward key, facing the
# ladder; stepped off at the bottom onto a floor, or out over the top onto the
# deck when the standing body fits there. Caught from the front only, with the
# hands at ladder_hands above the feet.

var _exit_start: Variant = null
var _exit_time := 0.0
var _bottom_offset := 0.0
var _grip: DfGrabMoveConfig

func _init(p_character, p_paths: Array) -> void:
	super(p_character, p_paths)
	name = MoveNames.LADDER
	group = HANDS
	_grip = character.config.move(DfGrabMoveConfig)

func _turned() -> float:
	return absf(DfCharacter.wrap_angle(character.yaw - DfLinePath.yaw_of(-path.front)))

func _climbing() -> bool:
	return absf(character.input.move.y) > 0.1 and _turned() <= deg_to_rad(_grip.shimmy_assist_angle_deg)

func look_limits() -> DfLookLimits:
	return _grip.grip_limits(DfLinePath.yaw_of(-path.front), _climbing(), _exit_start != null)

func _contact() -> Vector3:
	var hand: Vector3 = character.footing
	hand.y += line_cfg.ladder_hands
	return hand

func _accepts(p_path: DfLinePath, point: Vector3, _tangent: Vector3, _offset: float) -> bool:
	var c = character
	return c.input.move.y > 0.0 and c.forward.dot(p_path.front) < -0.35 \
		and (c.footing - point).dot(p_path.front) > 0.0

func _attach() -> void:
	_exit_start = null
	_exit_time = 0.0
	# A suspended ladder ends at the hands. Only a floor can stop the feet sooner.
	var body = character.body
	var bottom: Vector3 = path.at(0.0).position + path.front * (body.shape_half_width + 0.05)
	var height := minf(line_cfg.ladder_hands, path.length)
	var floor_hit: DfShapeSweeper.Hit = body.sweeper.raycast(bottom + Vector3(0.0, 0.1, 0.0), bottom - Vector3(0.0, height, 0.0))
	_bottom_offset = clampf(height + floor_hit.point.y - bottom.y, 0.0, height) if floor_hit.hit else 0.0

func pose() -> DfMovePose:
	var front := path.front
	var v: float = character.velocity.y
	var variant := "exit" if _exit_start != null else ("idle" if absf(v) < 0.05 else ("up" if v > 0.0 else "down"))
	var lip := path.at(path.length).position
	var out := DfMovePose.of(variant, 0, 0.9 if _exit_start != null else 0.0)
	out.facing = DfLinePath.yaw_of(-front)
	out.anchor = path.at(offset).position
	out.bar = DfLinePath.right_of(-front)
	out.ladder = {bottom = path.at(0.0).position.y, top = lip.y, spacing = path.spacing}
	if _exit_start != null:
		out.ledge = {lip = lip, face_normal = front}
	return out

func tick(dt: float) -> StringName:
	var c = character
	var front := path.front
	var stand: float = c.body.shape_half_width + 0.05
	var jump: bool = c.consume_buffered_jump()
	if _exit_start != null:
		# Lift the feet clear of the lip before moving over the deck.
		_exit_time += dt
		var top := path.at(path.length).position
		var feet: Vector3 = (_exit_start as Vector3).lerp(top + front * stand, minf(1.0, _exit_time / 0.55))
		feet += front * (-2.0 * stand * clampf((_exit_time - 0.55) / 0.35, 0.0, 1.0))
		if not _place(feet, dt):
			return MoveNames.FALLING
		if _exit_time < 0.9:
			return &""
		c.velocity = Vector3.ZERO
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if c.consume_down():
		return _release(front * 1.0, false)
	if jump and can_enter(MoveNames.JUMP) and _turned() > deg_to_rad(_grip.jump_angle_deg):
		return _release(_grip.jump_velocity(c.forward, c.pitch), false)
	var speed: float = c.input.move.y * line_cfg.climb_speed if _climbing() else 0.0
	var low := _bottom_offset
	offset = clampf(offset + speed * dt, low, path.length)
	var feet := path.at(offset).position + front * stand
	feet.y -= minf(line_cfg.ladder_hands, path.length)
	if not _place(feet, dt):
		return MoveNames.FALLING
	if speed < 0.0 and offset == low:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if speed > 0.0 and offset == path.length and c.moves.time >= ATTACH_TIME:
		var destination := path.at(offset).position - front * stand
		if c.fits_standing_at(destination):
			_exit_start = feet
	return &""
