class_name DfGrabTransferMove
extends DfScriptedMove

# From a hang or a ladder straight to another hold: a pipe or a ledge to the
# side, or a ledge above the one held. Not dfgk's; the original's
# TdMove_GrabTransfer, by the ME player's GrabTransferMove.
#
# Asked on the jump press, before the pull-up and the jump off, which take the
# same key. The keys say which way; with none held, the view does, and failing
# what it points at, the side it is turned to: a pipe on the same wall lies well
# off a view turned half-way to it. A pipe that way is taken before a ledge. DO NOT take a ledge on the wall already held
# except upward: along it the hands travel.
#
# A rail a little in from the edge held cannot be hung from, the legs would be in
# the edge: the body then goes over it in one, as ME's does by its vault.
#
# The move it is asked from answers hold(): {normal, hand, ladder}, the wall's
# normal, where the hands are, and the line climbed or null.

const NONE := 0
const LEFT := -1
const RIGHT := 1
const UP := 2

## What offer() found: {to, normal, side, ledge, ladder, offset, over}.
var _plan := {}
## What it was asked from: that move's hold().
var _hold := {}
var _windup := 0.0
var _flight := 0.0
var _start := Vector3.ZERO
var _gather := Vector3.ZERO
var _thrown := false
var _from_normal := Vector3.ZERO
var _turn := 0.0
## How far the view is turned in all, and how much of it is done.
var _look := 0.0
var _carried := 0.0
var _whole := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.GRAB_TRANSFER
	group = HANDS
	enters_grounded = false
	cfg = character.config.move(DfGrabTransferMoveConfig)

func collides() -> bool:
	return false

## "up", "over", or "side" while it gathers and "thrown" in the air; the ledge is
## the one flown to, once the hands have let go.
func pose() -> DfMovePose:
	var out: DfMovePose
	if _plan.has("over"):
		out = DfMovePose.of("over", 0, _whole)
	elif _plan.side == UP:
		out = DfMovePose.of("up", 0, _whole)
	elif _thrown:
		out = DfMovePose.of("thrown", int(_plan.side))
	else:
		out = DfMovePose.of("side", int(_plan.side), _whole)
	out.facing = _yaw_into(_from_normal) + _turn * _progress()
	# The hands are on the old hold until the body leaves it, and reach for the new
	# one as it comes in; between, they are the clip's.
	if _progress() < transfer_leaves():
		if _hold.ladder != null:
			character.moves.registered(MoveNames.LADDER).show_hold(out, _hold.ladder, _hold.ladder.nearest(_hold.hand))
		else:
			out.ledge = {lip = _hold.hand + _from_normal * DfLedgeQuery.ANCHOR_MARGIN, face_normal = _from_normal}
	elif _plan.ladder != null and _progress() > 0.75:
		character.moves.registered(MoveNames.LADDER).show_hold(out, _plan.ladder, _plan.offset)
	elif _plan.ledge != null and _progress() > 0.5:
		out.ledge = {lip = _plan.ledge.edge + _plan.normal * DfLedgeQuery.ANCHOR_MARGIN, face_normal = _plan.normal}
	return out

## The share of the whole at which the hands let go.
func transfer_leaves() -> float:
	return maxf(_windup / maxf(_whole, 1e-3), 0.15)

func offer(from: DfMove) -> bool:
	var c = character
	var transfer: DfGrabTransferMoveConfig = cfg
	var hold: Dictionary = from.hold()
	var into := DfLinePath.flat(-hold.normal)
	# Positive with the view turned to the left of the wall.
	var turned := rad_to_deg(DfCharacter.wrap_angle(c.yaw - DfLinePath.yaw_of(into)))
	var strafe: float = c.input.strafe_axis
	var side := NONE
	if strafe < -transfer.stick and turned > -45.0 and turned < 90.0:
		side = LEFT
	elif strafe > transfer.stick and turned < 45.0 and turned > -90.0:
		side = RIGHT
	elif absf(strafe) <= transfer.stick and absf(turned) < 45.0 and hold.ladder == null:
		# With no room to pull up there is nothing else the press could mean.
		if c.input.move.y > transfer.stick or c.pitch > deg_to_rad(transfer.up_look_deg) or not from.has_room_above():
			side = UP
	var plan := {}
	if side == UP:
		plan = _ledge_to(into, hold, true)
	else:
		if side == NONE and absf(turned) < 45.0:
			return refuse("no way asked for")
		var ways: Array[Vector3] = []
		if side == NONE:
			ways.append(c.forward)
			if absf(turned) < transfer.side_look_deg:
				ways.append(DfLinePath.right_of(into) * -signf(turned))
		else:
			ways.append(DfLinePath.right_of(into) * side)
		for way in ways:
			plan = _ladder_to(way, hold)
			if plan.is_empty():
				plan = _ledge_to(way, hold, false)
			if not plan.is_empty():
				break
	if plan.is_empty():
		return refuse("nothing to transfer to")
	var slim: float = c.body.shape_half_width - transfer.slimmer
	if not c.body.way_is_clear(c.footing, plan.to, c.standing_height, slim):
		if side != UP or not _goes_over(plan, into, slim):
			return refuse("the way there is blocked")
	plan.side = side
	_plan = plan
	_from_normal = hold.normal
	_hold = hold
	return true

func _ladder_to(way: Vector3, hold: Dictionary) -> Dictionary:
	if not can_enter(MoveNames.LADDER):
		return {}
	var transfer: DfGrabTransferMoveConfig = cfg
	return character.moves.registered(MoveNames.LADDER).beside(hold.ladder, hold.hand, way, transfer.side_reach, transfer.side_slack)

func _ledge_to(way: Vector3, hold: Dictionary, up: bool) -> Dictionary:
	var c = character
	var transfer: DfGrabTransferMoveConfig = cfg
	if not has(MoveNames.INTO_GRAB) or not has(MoveNames.GRAB):
		return {}
	var held: float = hold.hand.y - c.footing.y
	# The query sees nothing under the feet it is given.
	var under := 0.0 if up else maxf(0.0, 0.1 - transfer.side_ledge_min)
	var ledge := DfLedgeQuery.query(c.probes,
		held + transfer.up_min if up else transfer.side_ledge_min + under,
		held + transfer.up_max if up else transfer.side_ledge_max + under,
		transfer.up_reach if up else transfer.side_reach, c.footing + Vector3.DOWN * under, way, true, transfer.ledge_spacing)
	if ledge == null:
		return {}
	var normal := DfLinePath.flat(ledge.face_normal)
	if normal == Vector3.ZERO or (not up and normal.dot(hold.normal) > 0.99):
		return {}
	var reach = c.moves.registered(MoveNames.INTO_GRAB)
	ledge = reach.slid_into_safe_zone(ledge)
	return {to = reach.hanging_footing(ledge), normal = normal, ledge = ledge, ladder = null}

## Makes `plan` one over the top of its ledge: the first place past the lip to
## stand. False when there is none, or no room to rise to the top.
func _goes_over(plan: Dictionary, into: Vector3, slim: float) -> bool:
	var c = character
	var transfer: DfGrabTransferMoveConfig = cfg
	var edge: Vector3 = plan.ledge.edge
	if not c.body.way_is_clear(c.footing, Vector3(c.footing.x, edge.y, c.footing.z), c.standing_height, slim):
		return false
	var d := 0.3
	while d <= transfer.over_reach:
		var above := edge + into * d + Vector3.UP * 0.3
		var ground: DfProbeRig.ProbeHit = c.probes.ray_down(above, 0.3 + transfer.over_drop)
		if ground != null and c.probes.is_walkable(ground.normal) and c.fits_standing_at(ground.point):
			plan.to = ground.point + Vector3.UP * c.slope_allowance(ground.point)
			plan.over = true
			return true
		d += 0.1
	return false

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var transfer: DfGrabTransferMoveConfig = cfg
	c.velocity = Vector3.ZERO
	c.consume_buffered_jump()
	var distance: float = c.footing.distance_to(_plan.to)
	var flight := minf(transfer.flight_time, distance / transfer.flight_speed_min)
	if _plan.has("over"):
		flight = transfer.over_time
	_windup = transfer.turn_time
	_flight = flight
	if _plan.side == UP:
		_windup = 0.0
		if not _plan.has("over"):
			_flight = minf(transfer.up_time, distance / transfer.up_speed)
	_thrown = false
	_start = c.footing
	var way := DfLinePath.flat(_plan.to - c.footing) if _plan.side != UP else Vector3.ZERO
	_gather = Vector3.DOWN * transfer.gather_down - way * transfer.gather_back
	_whole = _windup + _flight
	_turn = DfCharacter.wrap_angle(_yaw_into(_plan.normal) - _yaw_into(_from_normal))
	_carried = 0.0
	_look = 0.0
	if absf(_turn) > 0.1:
		var off := DfCharacter.wrap_angle(c.yaw - _yaw_into(_plan.normal))
		var most := deg_to_rad(transfer.look_off_wall_deg)
		_look = clampf(off, -most, most) - off
	if _plan.ledge != null:
		hold_on(_plan.ledge.body, _plan.ledge.edge)
	if _windup <= 0.0:
		_throw()

func carried(motion: Transform3D) -> void:
	super.carried(motion)
	_start = motion * _start
	_plan.to = motion * _plan.to
	_plan.normal = motion.basis * _plan.normal
	_plan.ledge = _plan.ledge.moved(motion)
	_hold.hand = motion * _hold.hand
	_from_normal = motion.basis * _from_normal

func _throw() -> void:
	var c = character
	var transfer: DfGrabTransferMoveConfig = cfg
	_thrown = true
	var options := {}
	if _plan.has("over"):
		options = {apex_y = _plan.ledge.edge.y + 0.05, control_bias = 0.7}
	elif _plan.side != UP:
		var out := DfLinePath.flat(_from_normal + _plan.normal)
		options = {control_bias = 0.5, ease = transfer.throw_ease}
		var height := maxf(_start.y, _plan.to.y) + transfer.throw_height
		var middle: Vector3 = (_start + _plan.to) / 2.0 + out * transfer.throw_out
		middle.y = height
		var slim: float = c.body.shape_half_width - transfer.slimmer
		# Under something low, or with something beside, it goes straight.
		if c.body.way_is_clear(_start, middle, c.standing_height, slim) and c.body.way_is_clear(middle, _plan.to, c.standing_height, slim):
			options.apex_y = height
			options.aside = out * transfer.throw_out
	begin(c.footing, _plan.to, _flight, options)

func tick(dt: float) -> StringName:
	var c = character
	if _look != 0.0:
		var turn := _look * smoothstep(0.0, 1.0, _progress())
		c.carry_look(turn - _carried)
		_carried = turn
	if not _thrown:
		# Slows into the bottom of it, so the throw comes off a stop.
		var t := clampf(c.moves.time / _windup, 0.0, 1.0)
		c.place_footing(_start + _gather * sin(t * PI / 2.0))
		if t < 1.0:
			return &""
		_throw()
		return &""
	if _plan.side == UP and not _plan.has("over"):
		if not _rise(dt):
			return &""
	elif not advance(dt):
		return &""
	c.velocity = Vector3.ZERO
	if _plan.has("over"):
		c.velocity = c.wish_direction() * (c.config.move(DfGrabMoveConfig) as DfGrabMoveConfig).mantle_exit_speed
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if _plan.ladder != null:
		return hand_to(MoveNames.LADDER, _plan)
	return hand_to(MoveNames.GRAB, _plan.ledge)

## Straight up, off a stop and onto one, quickest in the first half. Not a path:
## a path that peaks at its end creeps the last of it.
func _rise(dt: float) -> bool:
	var c = character
	var t := _progress()
	var s := pow(t, 0.75)
	var before: Vector3 = c.footing
	c.place_footing(_start.lerp(_plan.to, s * s * (3.0 - 2.0 * s)))
	c.velocity = (c.footing - before) / dt
	return t >= 1.0

## Whether it threw the body, for the jolt of catching hold again.
func was_thrown() -> bool:
	return _plan.side != UP

func _progress() -> float:
	return clampf(character.moves.time / maxf(_whole, 1e-3), 0.0, 1.0)

static func _yaw_into(normal: Vector3) -> float:
	return DfLinePath.yaw_of(-normal)
