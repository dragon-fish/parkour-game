class_name DfSwingMove
extends DfHandLineMove

# dfgk mods/lines/index.ts Swing: a pendulum under a bar, caught in the air
# from either side. The forward key pumps it, jump lets go at a speed and angle
# of its own (swing_exit_*, PKG's, not dfgk's), crouch drops, and the turn key queues a turn about the bar that
# waits for the bottom of the swing.

## How light the body is after a jump off a bar, and for how many seconds.
const EXIT_GRAVITY := 0.75
const EXIT_GRAVITY_TIME := 0.7
## How far from a bar's line its own surface can be, metres.
const BAR_GIRTH := 0.2
## How much of the body's top may be level with the bar it hangs from, metres.
const HEAD_ROOM := 0.35
## Seconds the body goes through the bar it has jumped off, still over its crown:
## met, it takes the jump's speed.
const CLEAR_TIME := 0.25

## Pendulum angle from vertical, radians, positive on the forward arc.
var _angle := 0.0
## rad/s.
var _omega := 0.0
## Horizontal, the way the body faces on the bar.
var _forward := Vector3.ZERO
var _queued := false
## Seconds a jump still lets go for (swing_exit_grace).
var _grace := 0.0
## A turn about the bar in progress: {start, progress, yaw, pitch}, or null.
var _turn: Variant = null

func _init(p_character, bars: Array) -> void:
	super(p_character, bars)
	name = MoveNames.SWING
	cooldown = 1.0

func _accepts(_path: DfLinePath, point: Vector3, tangent: Vector3, _offset: float) -> bool:
	var c = character
	if c.grounded or c.footing.y >= point.y:
		return false
	# Determine the side at the nearest grip, not the middle of a long bar.
	var normal := DfLinePath.right_of(tangent)
	var toward: float = (point - c.footing).dot(normal)
	var side := signf(toward)
	return side * c.approach_direction().dot(normal) > 0.2 and side * c.forward.dot(normal) > 0.3

## Looks no nearer the line than the bar's own surface: a bar with a solid model
## round it is not in its own way.
func _blocked(p_path: DfLinePath, from: Vector3, to: Vector3) -> bool:
	var away := from - to
	return away.length() > BAR_GIRTH and super(p_path, from, to + away.normalized() * BAR_GIRTH)

## Whether a lip at `edge` is a bar itself. Never taken hold of as a ledge, not
## even just after letting go: the body would climb up and stand on it.
func covers(edge: Vector3) -> bool:
	return paths.any(func(bar: DfLinePath) -> bool:
		return bar.at(bar.nearest(edge)).position.distance_squared_to(edge) <= BAR_GIRTH ** 2)

## Whether the flight the body is on brings its hands to a bar within `seconds`,
## which it may catch, with nothing between. What is in front of such a bar is not
## to be taken hold of.
func flown_to(seconds: float) -> bool:
	return not _flight_to(seconds).is_empty()

## The bar the flight is about to catch, for the hands to go out to: {point, way, time},
## where it is held, the way the body comes at it and the seconds until then; empty when
## none is caught within `seconds`.
func bar_ahead(seconds: float) -> Dictionary:
	var c = character
	if c.moves.current_name not in [MoveNames.JUMP, MoveNames.FALLING] or not can_enter(MoveNames.SWING) \
			or c.body.shape_height < c.standing_height - 0.001:
		return {}
	var found := _flight_to(seconds)
	if found.is_empty():
		return {}
	var bar: DfLinePath = found.bar
	var margin := minf(line_cfg.swing_end_margin, bar.length / 2.0)
	var sample := bar.at(clampf(found.along, margin, bar.length - margin))
	if _blocked(bar, found.hand, sample.position):
		return {}
	var normal := DfLinePath.right_of(sample.tangent)
	return {point = sample.position, time = found.time,
		way = normal * signf((sample.position - c.footing).dot(normal))}

## flown_to()'s flight: {bar, along, hand, time} at the catch, or empty.
func _flight_to(seconds: float) -> Dictionary:
	var c = character
	if c.grounded or c.input.crouch_held:
		return {}
	var hand := _contact()
	var speed: Vector3 = c.velocity
	var dt := 0.05
	var t := 0.0
	while t < seconds:
		t += dt
		speed.y -= c.effective_gravity * dt
		var next := hand + speed * dt
		if c.body.sweeper.raycast(hand, next).hit:
			return {}
		hand = next
		for bar: DfLinePath in paths:
			if bar.ready_at > c.telemetry.tick:
				continue
			var along := bar.nearest(hand)
			var sample := bar.at(along)
			if hand.distance_squared_to(sample.position) <= bar.reach ** 2 and _accepts(bar, sample.position, sample.tangent, along):
				return {bar = bar, along = along, hand = hand, time = t}
	return {}

func _attach() -> void:
	var c = character
	# In from the ends, which are bent up or bolted to something the body would
	# swing into.
	var margin := minf(line_cfg.swing_end_margin, path.length / 2.0)
	offset = clampf(offset, margin, path.length - margin)
	var sample := path.at(offset)
	var from_bar: Vector3 = c.body.position - sample.position
	var normal := DfLinePath.right_of(sample.tangent)
	_forward = normal * -signf(from_bar.dot(normal))
	_turn = null
	_queued = false
	_grace = 0.0
	cue = DfCue.Kind.NONE
	# A small continuous backswing lets the hands settle without quantising the
	# starting angle to either zero or a whole radian.
	_angle = clampf(atan2(from_bar.dot(_forward), -from_bar.y), -deg_to_rad(8.0), 0.0)
	_omega = line_cfg.swing_max_omega * minf(c.horizontal_speed / 5.0, 1.0)

func look_limits() -> DfLookLimits:
	if _turn != null:
		return DfLookLimits.held()
	var pitch := deg_to_rad(line_cfg.swing_look_pitch)
	return DfLookLimits.yaw(DfLinePath.yaw_of(_forward), deg_to_rad(line_cfg.swing_look_yaw)).with_pitch(-pitch, pitch)

func pose() -> DfMovePose:
	var t: float = _turn.progress if _turn != null else 0.0
	var out := DfMovePose.of()
	out.facing = DfLinePath.yaw_of(_forward) - PI * t
	out.anchor = path.at(offset).position
	out.bar = DfLinePath.right_of(_forward)
	out.swing_angle = _angle
	out.swing_speed = _omega
	out.swing_turn = _turn.progress if _turn != null else NAN
	return out

func _turn_around(dt: float) -> void:
	var c = character
	var turn: Dictionary = _turn
	c.consume_buffered_jump()
	var previous: float = turn.progress
	var elapsed: float = c.moves.time - turn.start
	var t := clampf(elapsed / maxf(dt, line_cfg.swing_turn_time), 0.0, 1.0)
	turn.progress = t * t * (3.0 - 2.0 * t)
	var delta: float = turn.progress - previous
	c.carry_look((-PI + turn.yaw) * delta, -turn.pitch * delta)
	if turn.progress >= 1.0:
		_forward = -_forward
		_omega = 0.25
		_turn = null

func tick(dt: float) -> StringName:
	var next := _swing(dt)
	cue = DfCue.Kind.UP if _turn == null and _lets_go() else DfCue.Kind.NONE
	return next

## Whether a jump lets go now.
func _lets_go() -> bool:
	return _omega > line_cfg.swing_exit_omega or _grace > 0.0

## The velocity a jump leaves with: at swing_exit_speed the steepest, no steeper
## than swing_exit_angle, that brings the hands to another bar with nothing in the
## body's way; else the speed nearest it that does; else the plain launch, where
## the player is looking.
func _exit_velocity() -> Vector3:
	var lc := line_cfg
	var from := path.at(offset).position
	var ahead: Array[DfLinePath] = []
	for bar: DfLinePath in paths:
		var to := bar.at(bar.nearest(from + _forward * 5.0)).position - from
		if bar != path and bar.ready_at <= character.telemetry.tick and to.dot(_forward) > 1.0 and to.length() < lc.swing_bar_range:
			ahead.append(bar)
	if not ahead.is_empty():
		var speeds: Array[float] = [lc.swing_exit_speed]
		for i in range(1, 9):
			for speed: float in [lc.swing_exit_speed - i * 0.5, lc.swing_exit_speed + i * 0.5]:
				if speed >= lc.swing_reach_speed_min and speed <= lc.swing_reach_speed_max:
					speeds.append(speed)
		for speed in speeds:
			var degrees := lc.swing_exit_angle if speed == lc.swing_exit_speed else lc.swing_reach_angle
			while degrees >= lc.swing_exit_angle_min:
				var velocity := _launch(speed, degrees)
				if _may_reach(ahead, velocity) and _reaches(ahead, velocity):
					return velocity
				degrees -= 5.0
	# Within the reach the swing gives the view. DO NOT launch square off the bar
	# whatever the view: a body that caught it off to one side then misses a narrow
	# landing it is looking straight at.
	var reach := deg_to_rad(lc.swing_look_yaw)
	var aside := clampf(DfCharacter.wrap_angle(character.yaw - DfLinePath.yaw_of(_forward)), -reach, reach)
	return _launch(lc.swing_exit_speed, lc.swing_exit_angle).rotated(Vector3.UP, aside)

func _launch(speed: float, degrees: float) -> Vector3:
	var at := deg_to_rad(degrees)
	return (_forward * cos(at) + Vector3.UP * sin(at)) * speed

## Whether a flight at `velocity` is anywhere near one of `bars` as it comes level
## with it, by the plain arc: all that is worth flying through step by step.
func _may_reach(bars: Array[DfLinePath], velocity: Vector3) -> bool:
	var hand := _contact()
	var pull: float = character.config.air.gravity
	for bar in bars:
		var to := bar.at(bar.nearest(hand + _forward * 4.0)).position - hand
		# The keys take it up to a fifth faster.
		for gain: float in [1.0, 1.2]:
			var t := to.dot(_forward) / (velocity.dot(_forward) * gain)
			var slow := minf(t, EXIT_GRAVITY_TIME)
			var rest := maxf(t - EXIT_GRAVITY_TIME, 0.0)
			var up := velocity.y * t - pull * EXIT_GRAVITY * slow * (slow / 2.0 + rest) - pull * rest * rest / 2.0
			if absf(up - to.y) < bar.reach * 1.6:
				return true
	return false

func _reaches(bars: Array[DfLinePath], velocity: Vector3) -> bool:
	var c = character
	var centre: Vector3 = c.body.position
	var hand := _contact()
	var state: DfLocomotion.State = c.locomotion_state(true)
	state.velocity = Vector3(velocity.x, 0.0, velocity.z)
	var steps: Array[Vector3] = []
	var dt := 0.05
	var t := 0.0
	while t < 1.3:
		# As the keys held now will push it: they take it a fifth faster, and into
		# what the plain arc clears.
		var asked := DfLocomotion.sprint_acceleration(state, c.config.speed, c.accel_curve, c.input.move.y, c.input.move.x, 0.0, dt)
		state.velocity += DfLocomotion.air_acceleration_bound(state.velocity, asked, dt, c.config.speed, c.config.air) * dt
		velocity.x = state.velocity.x
		velocity.z = state.velocity.z
		var pull: float = c.config.air.gravity * (EXIT_GRAVITY if t < EXIT_GRAVITY_TIME else 1.0) * dt
		t += dt
		# Half the pull: with all of it a step this long runs 0.15 m under the flight,
		# and under what the flight meets.
		var step := Vector3(velocity.x, velocity.y - pull / 2.0, velocity.z) * dt
		velocity.y -= pull
		steps.append(step)
		hand += step
		for bar in bars:
			# Well inside its reach, for keys that change on the way, and short of it:
			# a bar behind the body is not caught.
			var grip := bar.at(bar.nearest(hand)).position
			if hand.distance_to(grip) < bar.reach * 0.7 and (grip - hand).dot(_forward) > 0.0 and not _blocked(bar, hand, grip):
				return _is_clear(centre, steps)
	return false

func _is_clear(centre: Vector3, steps: Array[Vector3]) -> bool:
	for step in steps:
		if character.body.sweep(step, centre).hit:
			return false
		centre += step
	return true

## The bar held is not in the body's way. The body stays upright and rises as it
## swings, so its crown meets the bar over it, in the pull onto the bar and again
## a few degrees into the swing. Whatever it would meet lower down still is, and
## lets go. DO NOT ask with the whole height: every bar with a solid model then
## drops the body a quarter of a second after it is caught.
func _place(feet: Vector3, dt: float) -> bool:
	var c = character
	var from: Vector3 = c.footing
	if super(feet, dt):
		return true
	var target := _entry.lerp(feet, minf(c.moves.time / ATTACH_TIME, 1.0))
	if not c.body.way_is_clear(from, target, c.standing_height - HEAD_ROOM, c.body.shape_half_width) \
			and (c.moves.time > ATTACH_TIME or not c.body.fits_at(feet, c.body.shape_height, c.body.shape_half_width)):
		return false
	c.place_footing(target)
	c.velocity = (target - from) / dt
	c.fall.reset(c.body.feet.y)
	return true

## What the bar is made of over the body's width: it may be several lengths.
func _bar_bodies() -> Array[RID]:
	var out: Array[RID] = []
	var girth := SphereShape3D.new()
	girth.radius = BAR_GIRTH
	var wide: float = character.body.shape_half_width
	for along: float in [offset - wide, offset, offset + wide]:
		for contact in character.body.sweeper.proximity(girth, path.at(clampf(along, 0.0, path.length)).position, 0.0):
			if contact.body is CollisionObject3D and (contact.body as CollisionObject3D).get_rid() not in out:
				out.append((contact.body as CollisionObject3D).get_rid())
	return out

func _swing(dt: float) -> StringName:
	var c = character
	var lc := line_cfg
	if c.consume_down():
		return _release(c.velocity, false)
	if c.moves.time >= ATTACH_TIME and c.consume_buffered_turn() and _turn == null:
		_queued = true
	if _turn != null:
		_turn_around(dt)
		return &""
	_grace = lc.swing_exit_grace if _omega > lc.swing_exit_omega else maxf(_grace - dt, 0.0)
	if _lets_go() and _wants_jump():
		c.pass_through(_bar_bodies(), CLEAR_TIME)
		var velocity := _exit_velocity()
		c.apply_gravity_window(EXIT_GRAVITY, EXIT_GRAVITY_TIME)
		return _release(velocity, true)

	# Pull onto the bar before spending the arrival momentum. Damping precedes
	# the pump. Only cap travel OUT toward a peak, never the return.
	if c.moves.time >= ATTACH_TIME:
		_omega -= lc.swing_gravity * sin(_angle) * dt
		_omega -= lc.swing_damping * _omega * dt
		var drive: float = 0.0 if _queued else c.input.move.y
		if drive * _omega >= 0.0:
			_omega += drive * lc.pump * dt
		var limit := lc.swing_max_omega * cos(_angle)
		if _angle > 0.0:
			_omega = minf(_omega, limit)
		if _angle < 0.0:
			_omega = maxf(_omega, -limit)
		var before := _angle
		_angle += _omega * dt
		if _queued and (before * _angle <= 0.0 or (absf(_angle) < 0.02 and absf(_omega) < 0.2)):
			_angle = 0.0
			_omega = 0.0
			_queued = false
			_turn = {start = c.moves.time, progress = 0.0,
				yaw = DfCharacter.wrap_angle(DfLinePath.yaw_of(_forward) - c.yaw), pitch = c.pitch}
	var feet := path.at(offset).position + _forward * (lc.swing_length * sin(_angle))
	feet.y -= lc.grip_height - lc.swing_length * (1.0 - cos(_angle))
	if not _place(feet, dt):
		return MoveNames.FALLING
	if _turn != null:
		c.velocity = Vector3.ZERO
	return &""
