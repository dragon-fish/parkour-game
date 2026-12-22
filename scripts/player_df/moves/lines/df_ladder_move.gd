class_name DfLadderMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts Ladder: climbed with the forward key, facing the
# ladder; stepped off at the bottom onto a floor, or out over the top onto the
# deck when the standing body fits there. Caught from the front only, with the
# hands at ladder_hands above the feet.

## ME IntoClimb.CanDoMove: the facing may point this far off the ladder (cosine)
## and still catch it.
const SIDE_ON := 0.1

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
	# Off the ground a ladder is caught passing it side on, as ME's IntoClimb
	# does. DO NOT ask for a facing into the wall there: a wall run holds the view
	# between along the wall and away from it, and could never catch a pipe.
	var facing_limit := -0.35 if c.grounded else SIDE_ON
	# In the air it takes no push either, only no pull away.
	var asked: bool = c.input.move.y > 0.0 if c.grounded else c.input.move.y >= 0.0
	return asked and c.forward.dot(p_path.front) < facing_limit \
		and (c.footing - point).dot(p_path.front) > 0.0

## Not dfgk's: also out of the moves that throw the body at a wall. A spring
## board holds the body until its apex, a wall climb until its top.
func _accepts_from(from: DfMove) -> bool:
	if from.name in [MoveNames.SPRING_BOARD, MoveNames.WALL_CLIMB, MoveNames.DODGE_JUMP]:
		return not character.grounded
	return super._accepts_from(from)

## ME IntoGrab's last test: whether a lip at `edge` lies within reach of a ladder
## the body is in front of and may catch now. Such a lip is not grabbed: a pipe
## with a ledge behind it is there to be climbed.
func covers(edge: Vector3) -> bool:
	if character.input.move.y < 0.0:
		return false
	for candidate: DfLinePath in paths:
		if candidate.ready_at > character.telemetry.tick:
			continue
		# One that starts over the hands' reach cannot be caught from here.
		if candidate.at(0.0).position.y > _contact().y + candidate.reach:
			continue
		var on_line := candidate.at(candidate.nearest(edge)).position
		if on_line.distance_squared_to(edge) <= candidate.reach ** 2 \
				and character.forward.dot(candidate.front) < SIDE_ON \
				and (character.footing - on_line).dot(candidate.front) > 0.0:
			return true
	return false

## For a transfer to another hold; see DfGrabTransferMove.
func hold() -> Dictionary:
	return {normal = path.front, hand = path.at(offset).position, ladder = path}

## The nearest ladder other than `but` that lies `way` from `hand`, within
## `reach` and no more than `slack` off the line: {to, normal, ledge, ladder,
## offset}, `to` being the footing it is climbed from there; empty for none.
func beside(but: DfLinePath, hand: Vector3, way: Vector3, reach: float, slack: float) -> Dictionary:
	var best := reach
	var out := {}
	for candidate: DfLinePath in paths:
		if candidate == but or candidate.ready_at > character.telemetry.tick:
			continue
		var along := clampf(candidate.nearest(hand), minf(line_cfg.ladder_hands, candidate.length), candidate.length)
		var at := candidate.at(along).position
		var delta := at - hand
		var distance := delta.dot(way)
		if distance < 0.1 or distance > best or absf(delta.y) > slack \
				or absf(delta.dot(DfLinePath.right_of(way))) > slack or candidate.front.dot(way) > 0.5:
			continue
		best = distance
		out = {to = _footing_on(candidate, along), normal = candidate.front, ledge = null, ladder = candidate, offset = along}
	return out

func _footing_on(p_path: DfLinePath, p_offset: float) -> Vector3:
	var feet: Vector3 = p_path.at(p_offset).position + p_path.front * (character.body.shape_half_width + 0.05)
	feet.y -= minf(line_cfg.ladder_hands, p_path.length)
	return feet

## Handed over by a transfer, it is on the ladder that found.
func enter(from: StringName, payload: Variant = null) -> void:
	if payload != null:
		path = payload.ladder
		offset = payload.offset
	super.enter(from, payload)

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
	if jump:
		var other := try_offers([MoveNames.GRAB_TRANSFER])
		if other != &"":
			return other
	if jump and can_enter(MoveNames.JUMP) and _turned() > deg_to_rad(_grip.jump_angle_deg):
		return _release(_grip.jump_velocity(c.forward, c.pitch), false)
	var speed: float = c.input.move.y * line_cfg.climb_speed if _climbing() else 0.0
	var low := _bottom_offset
	offset = clampf(offset + speed * dt, low, path.length)
	var feet := _footing_on(path, offset)
	if not _place(feet, dt):
		return MoveNames.FALLING
	if speed < 0.0 and offset == low:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if speed > 0.0 and offset == path.length and c.moves.time >= ATTACH_TIME:
		var destination := path.at(offset).position - front * stand
		if c.fits_standing_at(destination):
			_exit_start = feet
	return &""
