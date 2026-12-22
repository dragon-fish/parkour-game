class_name DfLadderMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts Ladder: climbed with the forward key, facing the
# ladder; stepped off at the bottom onto a floor, or at the top onto the deck
# behind. Caught from the front only, with the hands at ladder_hands above the
# feet.
#
# THE DECK IS LOOKED FOR, not dfgk's: a steel ladder's rails go on most of a
# metre over its deck. DO NOT climb off at the height the ladder ends: the body
# is then lifted over the rails and dropped. A pipe up a wall has no deck, and
# the hands stop at its end.

## ME IntoClimb.CanDoMove: the facing may point this far off the ladder (cosine)
## and still catch it.
const SIDE_ON := 0.1
## The same for a body not leaving the wall the ladder is on, faster than
## LEAVING m/s. Not ME's: a wall run lets the view out from the wall, and past
## SIDE_ON the pipe goes by within a hand's breadth.
const SIDE_ON_ALONG := 0.77
const LEAVING := 0.5

var _exit_start: Variant = null
var _exit_time := 0.0
var _exit_whole := 0.0
## Where the feet come to on the deck.
var _deck := Vector3.ZERO
## How far off the ladder the body's axis hangs.
var _stand := 0.0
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
	if c.grounded:
		return c.input.move.y > 0.0 and c.forward.dot(p_path.front) < -0.35 \
			and (c.footing - point).dot(p_path.front) > 0.0
	# In the air it takes no push either, only no pull away.
	return c.input.move.y >= 0.0 and _passes(p_path, point)

## Whether a body in the air goes by the front of `p_path` at `point`, side on or
## facing it, as ME's IntoClimb takes it. DO NOT ask for a facing into the wall:
## a wall run holds the view between along the wall and away from it. DO NOT ask
## for the body to be out past the line either: a pipe's stands off its wall by
## more than a body flat on that wall does.
func _passes(p_path: DfLinePath, point: Vector3) -> bool:
	var c = character
	var limit := SIDE_ON_ALONG if c.velocity.dot(p_path.front) < LEAVING else SIDE_ON
	return c.forward.dot(p_path.front) < limit \
		and (c.footing - point).dot(p_path.front) > -c.body.shape_half_width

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
				and _passes(candidate, on_line):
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
	var feet: Vector3 = p_path.at(p_offset).position + p_path.front * _stand_off(p_path, p_offset)
	feet.y -= minf(line_cfg.ladder_hands, p_path.length)
	return feet

## A body's width off the ladder, or further where a wall or a cage it is set
## into comes out past that.
func _stand_off(p_path: DfLinePath, p_offset: float) -> float:
	var close: float = character.body.shape_half_width + 0.05
	var feet: Vector3 = p_path.at(p_offset).position
	feet.y -= minf(line_cfg.ladder_hands, p_path.length)
	if line_cfg.ladder_stand_off > close and not character.fits_standing_at(feet + p_path.front * close) \
			and character.fits_standing_at(feet + p_path.front * line_cfg.ladder_stand_off):
		return line_cfg.ladder_stand_off
	return close

## Where a body climbing off the top comes to stand, the nearest place first, or
## null: no deck there, or something between it and the ladder.
func _deck_behind() -> Variant:
	var c = character
	var top := path.at(path.length).position
	var back: float = c.body.shape_half_width + 0.05
	while back <= line_cfg.deck_reach:
		var at: Variant = _deck_at(top, back)
		if at != null and _is_open(top, at):
			if at.y - top.y <= line_cfg.deck_over_rim:
				return at
			var further: Variant = _deck_at(top, back + 2.0 * c.body.shape_half_width)
			if further != null and absf(further.y - at.y) <= c.body.max_step_height:
				return at
		back += 0.15
	return null

## Where a standing body comes to rest `back` behind the ladder, or null.
func _deck_at(top: Vector3, back: float) -> Variant:
	var c = character
	var base := top - path.front * back + Vector3.DOWN * line_cfg.deck_under
	# From lower down where there is a ceiling.
	for over: float in [line_cfg.deck_over, 0.0, -0.5]:
		var rise: float = c.body.rest_over(base, c.standing_height, line_cfg.deck_under + over)
		if is_nan(rise):
			continue
		var at := base + Vector3.UP * rise
		return at if rise > 0.0 and c.fits_standing_at(at) else null
	return null

## Whether nothing stands between the ladder and a body on the deck at `at`. Asked
## of rays from just behind the ladder: its own rails are no obstacle to it.
func _is_open(top: Vector3, at: Vector3) -> bool:
	for up: float in [0.5, 1.1]:
		var from := Vector3(top.x, at.y + up, top.z) - path.front * 0.1
		if character.probes.buried(from) or character.body.sweeper.raycast(from, Vector3(at.x, from.y, at.z)).hit:
			return false
	return true

## Handed over by a transfer, it is on the ladder that found.
func enter(from: StringName, payload: Variant = null) -> void:
	if payload != null:
		path = payload.ladder
		offset = payload.offset
	super.enter(from, payload)

func _attach() -> void:
	_exit_start = null
	_exit_time = 0.0
	_stand = _stand_off(path, offset)
	# A suspended ladder ends at the hands. Only a floor can stop the feet sooner.
	var body = character.body
	var bottom: Vector3 = path.at(0.0).position + path.front * _stand
	var height := minf(line_cfg.ladder_hands, path.length)
	var floor_hit: DfShapeSweeper.Hit = body.sweeper.raycast(bottom + Vector3(0.0, 0.1, 0.0), bottom - Vector3(0.0, height, 0.0))
	_bottom_offset = clampf(height + floor_hit.point.y - bottom.y, 0.0, height) if floor_hit.hit else 0.0

## Puts into `out` what a figure's hands and feet need to hold `p_path`.
func show_hold(out: DfMovePose, p_path: DfLinePath, p_offset: float) -> void:
	out.anchor = p_path.at(p_offset).position
	out.bar = DfLinePath.right_of(-p_path.front)
	out.ladder = {bottom = p_path.at(0.0).position.y, top = p_path.at(p_path.length).position.y, spacing = p_path.spacing,
		pipe = p_path.pipe, depth = p_path.depth}

func pose() -> DfMovePose:
	var front := path.front
	var v: float = character.velocity.y
	var variant := "exit" if _exit_start != null else ("idle" if absf(v) < 0.05 else ("up" if v > 0.0 else "down"))
	var lip := path.at(path.length).position
	if _exit_start != null:
		lip.y = _deck.y
	var out := DfMovePose.of(variant, 0, _exit_whole if _exit_start != null else 0.0)
	out.facing = DfLinePath.yaw_of(-front)
	show_hold(out, path, offset)
	if _exit_start != null:
		out.ledge = {lip = lip, face_normal = front}
	return out

func tick(dt: float) -> StringName:
	var c = character
	var front := path.front
	var jump: bool = c.consume_buffered_jump()
	if _exit_start != null:
		# One curve, up first and then in, level as it arrives. Placed, not swept:
		# the way was asked before it began, and the rails stand beside it.
		_exit_time += dt
		var t := clampf(_exit_time / _exit_whole, 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		var from: Vector3 = _exit_start
		var over := Vector3(from.x, maxf(from.y, _deck.y), from.z)
		var feet := from.lerp(over, t).lerp(over.lerp(_deck, t), t)
		c.velocity = (feet - c.footing) / dt
		c.place_footing(feet)
		c.fall.reset(c.body.feet.y)
		if _exit_time < _exit_whole:
			return &""
		c.velocity = c.wish_direction() * _grip.mantle_exit_speed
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
	if not _climbing():
		_grip.look_behind(c, DfLinePath.yaw_of(-front))
	var low := _bottom_offset
	offset = clampf(offset + speed * dt, low, path.length)
	var feet: Vector3 = path.at(offset).position + front * _stand
	feet.y -= minf(line_cfg.ladder_hands, path.length)
	if not _place(feet, dt):
		return MoveNames.FALLING
	if speed < 0.0 and offset == low:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if speed > 0.0 and offset == path.length and c.moves.time >= ATTACH_TIME:
		var deck: Variant = _deck_behind()
		if deck != null:
			_deck = deck
			_exit_start = feet
			_exit_time = 0.0
			_exit_whole = line_cfg.deck_time
	return &""
