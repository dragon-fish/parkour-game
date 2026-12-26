class_name DfFootLineMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts FootLine: a line walked on, at sole height. One class,
# two moves by name:
#   Balance    a beam: forward and back along it, and a lean that has to be
#              corrected by stepping toward the high side, or the body falls
#              off sideways. Crouch steps off it only with the view turned
#              well off the beam, to the side looked at.
#   LedgeWalk  a shelf along a wall: shuffled sideways, facing out (or in,
#              watched from outside); dropped from with crouch or jump. A
#              narrowSpace ledge is a slot: the body is thin while in it, keeps
#              to it, and leaves only at an end with room to stand.
#
# On a line that follows its floor (DfLinePath.follows_floor) the feet are set on
# the floor under the line, and a ledge's body is thin as in a slot.

## The lean a body falls off a beam at, radians.
const FALL_LEAN := PI / 10.0
## Metres a body at that lean stands aside of the beam's middle.
const LEAN_ASIDE := 0.15
## A thin body's half width.
const THIN_HALF_WIDTH := 0.1
## How far above and below such a line its floor is looked for.
const FLOOR_SEARCH := 0.5
## What a body stepping onto such a line may step over: the raised lip of a
## shelf, a floor a hair above the line.
const STEP_OVER := 0.3
## How far past the end of such a line a slot may still go on: the body keeps
## straight ahead until it has room to stand.
const SLOT_OVERRUN := 1.0
## And how far to the side of it that room is looked for, and in what steps: a
## slot's mouth is as wide on one side only, with the body against the other.
const SLOT_ASIDE := 0.5
const SLOT_ASIDE_STEP := 0.1

var _sign := 1.0
## How far the body has stepped aside at a slot's mouth, along path.front.
var _aside := 0.0
var _drop: Variant = null
var _drop_time := 0.0
var _lean := 0.0
var _rate := 0.0
## Seconds since the lean reached its most, or -1 with the body still in balance.
var _slipping := -1.0
var _direction := Vector3.ZERO
var _side := 0
var _last_side := 0
var _outside := false
var _turn_left := 0.0
var _turn_arc := 0.0
## The W/S travel latched at key-down: -1, 0 or 1; NAN while no key is held.
var _assist := NAN

func _init(p_character, p_paths: Array, p_name: StringName) -> void:
	super(p_character, p_paths)
	name = p_name
	if name == MoveNames.BALANCE:
		cue = DfCue.Kind.BALANCING
	group = LEGS

func _contact() -> Vector3:
	return character.footing

func _contact_on(p_path: DfLinePath, point: Vector3) -> Vector3:
	if not p_path.follows_floor:
		return point
	var rise := Vector3.UP * FLOOR_SEARCH
	var hit: DfShapeSweeper.Hit = character.body.sweeper.raycast(point + rise, point - rise)
	return Vector3(point.x, hit.point.y, point.z) if hit.hit and hit.normal.y > 0.7 else point

func _blocked(p_path: DfLinePath, from: Vector3, to: Vector3) -> bool:
	var rise := Vector3.UP * (STEP_OVER if p_path.follows_floor else 0.0)
	return super(p_path, from + rise, to + rise)

## On a line that follows its floor the body WALKS to where the line has it, over
## what a step takes it over. DO NOT sweep it straight there: the first plank edge
## or bracket on a shelf stops the sweep, and the body is dropped off the line.
## A body held up stays on the line where it is; only one with no floor is let go.
func _place(feet: Vector3, dt: float) -> bool:
	if not path.follows_floor:
		return super(feet, dt)
	var c = character
	var from: Vector3 = c.footing
	var target := _entry.lerp(feet, minf(c.moves.time / ATTACH_TIME, 1.0))
	var report: DfKinematicBody.WalkReport = c.body.walk(Vector3(target.x - from.x, 0.0, target.z - from.z))
	if not report.on_floor:
		return false
	c.velocity = (c.footing - from) * (1.0 / dt)
	c.velocity.y = 0.0
	c.fall.reset(c.body.feet.y)
	return true

## From where the body is, how far along path.front (negative: against it) the
## nearest floor is with room for the whole body and nothing between; 0 when it
## has room already or there is none.
func _room_aside() -> float:
	var body: DfKinematicBody = character.body
	var full: float = character.config.body.half_width
	for i in roundi(SLOT_ASIDE / SLOT_ASIDE_STEP) + 1:
		for side: float in [1.0, -1.0]:
			var aside: Vector3 = path.front * (side * i * SLOT_ASIDE_STEP)
			if not body.fits_at(body.feet + aside, body.shape_height, full):
				continue
			if i == 0:
				return 0.0
			var over: Vector3 = body.feet + aside + Vector3.UP * STEP_OVER
			if body.sweeper.raycast(over, over + Vector3.DOWN * (STEP_OVER + FLOOR_SEARCH)).hit and not body.sweep(aside).hit:
				return side * i * SLOT_ASIDE_STEP
	return 0.0

func _thin() -> bool:
	return path.narrow_space or (path.follows_floor and name == MoveNames.LEDGE_WALK)

func _accepts(p_path: DfLinePath, point: Vector3, tangent: Vector3, p_offset: float) -> bool:
	var c = character
	if c.velocity.y > 0.0 or absf(point.y - c.footing.y) > 0.35 or c.fall.fall_height >= c.config.landing.hard_height:
		return false
	var along: float = c.approach_direction().dot(tangent)
	if p_offset == 0.0:
		return along > 0.2
	if p_offset == p_path.length:
		return along < -0.2
	return true

func _attach() -> void:
	var tangent := path.at(offset).tangent
	_sign = -1.0 if tangent.dot(character.forward) < 0.0 else 1.0
	_direction = DfLinePath.flat(tangent) * _sign
	_lean = 0.0
	_rate = 0.0
	_slipping = -1.0
	_aside = 0.0
	_side = 0
	_outside = character.view_from_outside
	_last_side = 0
	_turn_left = 0.0
	_turn_arc = 0.0
	_assist = NAN
	_drop = null
	_drop_time = 0.0
	if _thin():
		var body = character.body
		body.set_shape(body.shape_kind, THIN_HALF_WIDTH, body.shape_height)

func exit(to: StringName) -> void:
	if _thin():
		var c = character
		c.body.set_shape(c.body.shape_kind, c.config.body.half_width, c.body.shape_height)
		# Full width again nearer the wall than that: out from it, not into it.
		if not path.narrow_space:
			c.body.resolve_penetration()
	super(to)

func _ledge_facing() -> float:
	return DfLinePath.yaw_of(path.front) + (PI if _outside else 0.0)

func look_limits() -> DfLookLimits:
	if name == MoveNames.BALANCE:
		return DfLookLimits.yaw(DfLinePath.yaw_of(_direction), deg_to_rad(line_cfg.balance_look_yaw))
	var narrow := path.narrow_space
	var centre := DfLinePath.yaw_of(_direction) if narrow and _outside else _ledge_facing()
	var half: float = (12.0 if _outside else 90.0) if narrow else (line_cfg.ledge_chase_yaw if _outside else line_cfg.ledge_eye_yaw)
	return DfLookLimits.yaw(centre, deg_to_rad(half)).with_pitch(deg_to_rad(-33.0 if narrow else -76.9), PI / 2.0)

func _turning_yaw() -> float:
	return _ledge_facing() - _turn_arc * _turn_left

# W/S is latched at key-down. Turning the camera across the ledge while holding
# forward must not reverse the runner's travel.
func _shuffle(dt: float) -> float:
	var c = character
	var x: float = c.input.move.x
	var y: float = c.input.move.y
	if y == 0.0:
		_assist = NAN
	elif is_nan(_assist):
		var dot: float = c.forward.dot(_direction)
		_assist = signf(dot) if absf(dot) > sqrt(0.5) else 0.0
	if _outside != c.view_from_outside:
		var from := _turning_yaw()
		_outside = c.view_from_outside
		_turn_arc = DfCharacter.wrap_angle(_ledge_facing() - from)
		if absf(_turn_arc) > PI - 1e-5:
			var toward := DfCharacter.wrap_angle(c.yaw - from)
			_turn_arc = PI * (signf(toward) if absf(toward) > deg_to_rad(5.0) else (1.0 if _last_side < 0 else -1.0))
		_last_side *= -1
		_turn_left = 1.0
	if _turn_left > 0.0:
		_turn_left = maxf(0.0, _turn_left - dt / maxf(dt, line_cfg.ledge_turn_time))
		_side = 0
		return 0.0
	var body_right := DfLinePath.right_of(path.front) * (-1.0 if _outside else 1.0)
	var across := signf(body_right.dot(_direction))
	var along := clampf(across * x + (0.0 if is_nan(_assist) else _assist) * y, -1.0, 1.0)
	_side = int(signf(along * across))
	if _side != 0:
		_last_side = _side
	return along * line_cfg.shuffle_speed

## The keys on a beam: x leans to the right of the way faced, y travels along it.
## [ME:CONFIRMED TdMove_Balance] they are the beam's own and not the view's. DO NOT
## turn them by the view: a look aside then leaves the body no way to right itself.
func _beam_keys() -> Vector2:
	var keys: Vector2 = character.input.move
	return Vector2.ZERO if keys.length() < 0.01 else keys.normalized()

func pose() -> DfMovePose:
	if name == MoveNames.BALANCE:
		var reverse: bool = character.velocity.dot(_direction) < -0.01
		var balance := DfMovePose.of("back" if reverse else "")
		balance.facing = DfLinePath.yaw_of(_direction)
		balance.lean = _lean * FALL_LEAN
		return balance
	var corridor_yaw := DfLinePath.yaw_of(_direction) if path.narrow_space else NAN
	if _turn_left > 0.0:
		var turn := DfMovePose.of("turn", -1 if _turn_arc > 0.0 else 1, line_cfg.ledge_turn_time)
		turn.corridor_yaw = corridor_yaw
		turn.facing = _turning_yaw()
		return turn
	var anchor: Vector3 = character.footing - path.front * path.wall_distance
	anchor.y += character.standing_height * (0.8 if _outside else 0.66)
	var out := DfMovePose.of("inward" if _outside else "outward", _side)
	out.corridor_yaw = corridor_yaw
	out.facing = _ledge_facing()
	out.anchor = anchor
	if _outside:
		out.head = {yaw = -_last_side * deg_to_rad(40.0), pitch = deg_to_rad(-10.0)}
	return out

func tick(dt: float) -> StringName:
	var c = character
	var balance := name == MoveNames.BALANCE
	var lateral := DfLinePath.right_of(_direction)
	# DO NOT let crouch drop the body off a beam whatever the view: a key pressed
	# out of habit on the way across is then a fall.
	var aside: float = c.forward.dot(lateral)
	var outward := lateral * signf(aside) if balance else path.front
	# Consume disallowed presses here, including the last tick on the line.
	var jump: bool = c.consume_buffered_jump()
	var crouch: bool = c.consume_down()
	var narrow := path.narrow_space
	var drop_duration := 0.25
	if _drop != null:
		var step := minf(dt, drop_duration - _drop_time)
		_drop_time += step
		c.velocity = _drop
		if c.body.move((_drop as Vector3) * step).hit or _drop_time >= drop_duration - 1e-8:
			return MoveNames.FALLING
		return &""
	var lets_go := crouch and absf(aside) >= sin(deg_to_rad(line_cfg.balance_drop_yaw)) if balance else crouch or jump
	if not narrow and lets_go:
		# Push out from the wall even when the chase model faces inward. Check
		# the whole sweep before committing, not just the landing spot.
		var delta := outward * (4.0 * drop_duration)
		if not c.body.sweep(delta).hit and not c.body.overlaps_at(c.body.position + delta):
			_drop = outward * 4.0
			return &""
	var keys := _beam_keys() if balance else Vector2.ZERO
	if balance:
		# Unstable equilibrium: move into the high side to cancel accumulated
		# angular velocity. A periodic gust keeps a motionless runner tipping.
		var correction := keys.x
		var gust: float = 0.32 * sin(2.6 * c.moves.time)
		_rate += (_lean / 0.8 ** 2 + correction * (2.5 + 5.5 * absf(_lean) ** 3) + gust) * dt
		_lean += _rate * dt
		if absf(_lean) >= 1.0:
			_lean = signf(_lean)
			# What it was falling with is spent, or a rescue has that to stop first.
			_rate = 0.0
			_slipping = maxf(_slipping, 0.0)
		elif absf(_lean) < line_cfg.balance_rescue_lean:
			_slipping = -1.0
		if _slipping >= 0.0:
			if _slipping >= line_cfg.balance_rescue_time:
				_drop = lateral * (4.0 * signf(_lean))
				return &""
			_slipping += dt
	var speed := keys.y * line_cfg.balance_speed if balance else _shuffle(dt)
	offset += _sign * speed * dt
	var sample := path.at(offset)
	var position := _contact_on(path, sample.position)
	if narrow and path.follows_floor:
		offset = clampf(offset, -SLOT_OVERRUN, path.length + SLOT_OVERRUN)
		var past := offset - clampf(offset, 0.0, path.length)
		position += sample.tangent * past
		var room := _room_aside() if past != 0.0 else -_aside
		_aside = move_toward(_aside, _aside + room, line_cfg.shuffle_speed * dt)
		position += path.front * _aside
	_direction = DfLinePath.flat(sample.tangent) * _sign
	if balance:
		position += lateral * (_lean * LEAN_ASIDE)
	if not _place(position, dt):
		if not narrow:
			return MoveNames.FALLING
		offset = path.nearest(c.footing)
		c.velocity = Vector3.ZERO
		return &""
	if path.follows_floor and c.moves.time > ATTACH_TIME:
		# Held up by something: do not run on ahead of the body.
		var overrun := offset - clampf(offset, 0.0, path.length)
		if DfLinePath.planar_distance(c.footing, position) > 0.1 and overrun == 0.0:
			offset = path.nearest(c.footing)
	if offset > 0.0 and offset < path.length:
		return &""
	if narrow and not c.body.fits_at(c.body.feet, c.body.shape_height, c.config.body.half_width):
		# An end can be obstructed. Let the player reverse from the end rather
		# than accumulating distance off the path or expanding inside a wall.
		if not path.follows_floor:
			offset = clampf(offset, 0.0, path.length)
		c.velocity = Vector3.ZERO
		return &""
	return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
