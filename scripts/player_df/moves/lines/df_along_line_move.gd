class_name DfAlongLineMove
extends DfMove

# dfgk mods/lines/index.ts AlongLine: a move that carries the body along an
# authored line. Only authored lines are candidates. Each instance handles one
# kind, so the machine's ordinary ability gates apply to each independently.
#
# The lines moves are CLAIMED (DfMoveMachine.claim): offered the body every
# tick ahead of the current move, which is why offer() checks the move it would
# take the body from. They have no place in DfAffordances' order tables.

## Seconds the body takes to be drawn from where it was caught onto the line.
const ATTACH_TIME := 0.15

var line_cfg: DfLineMoveConfig
## The lines of this move's kind. Shared with DfLines, which refills it in place
## when the level's lines are read again.
var paths: Array
## The line the body is on, and how far along it.
var path: DfLinePath
var offset := 0.0
## Seconds the line takes no one after it lets go.
var cooldown := 0.6
var _entry := Vector3.ZERO
## ATTACH_TIME, or longer where a line is caught from further off.
var _attach_time := ATTACH_TIME

func _init(p_character, p_paths: Array) -> void:
	super(p_character)
	paths = p_paths
	enters_grounded = false
	cfg = character.config.move(DfLineMoveConfig)
	line_cfg = cfg

func collides() -> bool:
	return false

## Where on the body the line is caught: the feet or the hands.
func _contact() -> Vector3:
	push_error("DfAlongLineMove._contact() is abstract: %s" % name)
	return Vector3.ZERO

func _accepts(_path: DfLinePath, _point: Vector3, _tangent: Vector3, _offset: float) -> bool:
	push_error("DfAlongLineMove._accepts() is abstract: %s" % name)
	return false

## Where a body on `path` at `point` has its contact: the point itself.
func _contact_on(_path: DfLinePath, point: Vector3) -> Vector3:
	return point

## What is in the way of the body going from `from` to `to` to be caught.
func _blocked(_path: DfLinePath, from: Vector3, to: Vector3) -> bool:
	return character.body.sweeper.raycast(from, from.lerp(to, 0.97)).hit

## Whether a body with its contact at `at` is near enough to `sample`, the point
## of the line nearest it, to be caught.
func _within(p_path: DfLinePath, at: Vector3, sample: DfLinePath.Sample) -> bool:
	return DfLinePath.planar_distance(at, sample.position) <= p_path.reach \
		and at.distance_squared_to(_contact_on(p_path, sample.position)) <= p_path.reach ** 2

## Also out of a reach for a ledge that has not touched it yet, as ME's volumes
## take the body: the first of the two it meets is the one it holds. DO NOT leave
## the reach out: a bar with a lip anywhere over it is then flown past.
func _accepts_from(from: DfMove) -> bool:
	if from.name == MoveNames.INTO_GRAB:
		return not character.grounded and from.collides()
	return from.name in [MoveNames.WALKING, MoveNames.FALLING, MoveNames.JUMP, MoveNames.WALL_RUN]

func offer(from: DfMove) -> bool:
	var c = character
	if not _accepts_from(from) or c.input.crouch_held or c.input.jump_pressed \
			or c.fall.fall_height >= c.config.landing.uncontrolled_height \
			or c.body.shape_height < c.standing_height - 0.001:
		return false
	var at := _contact()
	var best := INF
	for candidate: DfLinePath in paths:
		if candidate.ready_at > c.telemetry.tick:
			continue
		var along := candidate.nearest(at)
		var sample := candidate.at(along)
		if not _within(candidate, at, sample):
			continue
		var point := _contact_on(candidate, sample.position)
		var distance := at.distance_squared_to(point)
		if distance >= best or not _accepts(candidate, point, sample.tangent, along):
			continue
		if distance > 1e-6 and _blocked(candidate, at, point):
			continue
		best = distance
		path = candidate
		offset = along
	return best < INF

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	_entry = c.footing
	c.consume_buffered_jump()
	c.consume_down()
	c.jumped = false
	c.fall.reset(c.body.feet.y)
	_attach_time = ATTACH_TIME
	_attach()
	c.velocity = Vector3.ZERO

func _attach() -> void:
	pass

func exit(_to: StringName) -> void:
	var c = character
	path.ready_at = c.telemetry.tick + ceili(cooldown / c.tick_seconds)

## Moves the footing to `feet`, drawn in from where the body was caught over
## its attach time. False when the body could not get there.
func _place(feet: Vector3, dt: float) -> bool:
	var c = character
	var target := _entry.lerp(feet, minf(c.moves.time / _attach_time, 1.0))
	var delta: Vector3 = target - c.footing
	if c.body.move(delta).moved < 0.98:
		# Drawn in past whatever sticks out on the way, to where it does fit: a body
		# caught and then let go is thrown off the line it had hold of.
		if c.moves.time > _attach_time or not c.fits_standing_at(feet):
			return false
		c.place_footing(target)
	c.velocity = delta * (1.0 / dt)
	c.fall.reset(c.body.feet.y)
	return true

## Lets go with `p_velocity`: into Jump when `jump`, else Falling.
func _release(p_velocity: Vector3, jump: bool) -> StringName:
	var c = character
	c.velocity = p_velocity
	if jump:
		c.jumped = true
		c.pre_jump_speed = c.horizontal_speed
		return MoveNames.JUMP
	return MoveNames.FALLING

func _wants_jump() -> bool:
	return can_enter(MoveNames.JUMP) and character.consume_buffered_jump()
