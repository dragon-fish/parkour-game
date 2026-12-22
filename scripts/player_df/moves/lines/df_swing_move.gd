class_name DfSwingMove
extends DfHandLineMove

# dfgk mods/lines/index.ts Swing: a pendulum under a bar, caught in the air
# from either side. The forward key pumps it, jump lets go along the arc's
# tangent (or, with DfSwingAssist, onto the next line ahead or a ledge just
# missed), crouch drops, and the turn key queues a turn about the bar that
# waits for the bottom of the swing.

## The angle past which a jump lets go. Short of it a press on the way forward
## waits for it (swing_jump_wait); on the way back it does nothing.
const RELEASE_FROM := 1.0 - PI / 4.0

## Every line the level has, the targets of a transfer.
var _targets: Array
## Pendulum angle from vertical, radians, positive on the forward arc.
var _angle := 0.0
## rad/s.
var _omega := 0.0
## Horizontal, the way the body faces on the bar.
var _forward := Vector3.ZERO
var _queued := false
## Seconds an early jump press is still kept.
var _jump_wait := 0.0
## Seconds the PKG rule still lets go for (swing_pkg_grace).
var _grace := 0.0
## A turn about the bar in progress: {start, progress, yaw, pitch}, or null.
var _turn: Variant = null

func _init(p_character, bars: Array, targets: Array) -> void:
	super(p_character, bars)
	name = MoveNames.SWING
	cooldown = 1.0
	_targets = targets

func _accepts(_path: DfLinePath, point: Vector3, tangent: Vector3, _offset: float) -> bool:
	var c = character
	if c.grounded or c.footing.y >= point.y:
		return false
	# Determine the side at the nearest grip, not the middle of a long bar.
	var normal := DfLinePath.right_of(tangent)
	var toward: float = (point - c.footing).dot(normal)
	var side := signf(toward)
	return side * c.approach_direction().dot(normal) > 0.2 and side * c.forward.dot(normal) > 0.3

## Whether the flight the body is on brings its hands to a bar within `seconds`,
## which it may catch, with nothing between. What is in front of such a bar is not
## to be taken hold of.
func flown_to(seconds: float) -> bool:
	var c = character
	if c.grounded or c.input.crouch_held:
		return false
	var hand := _contact()
	var speed: Vector3 = c.velocity
	var dt := 0.05
	var t := 0.0
	while t < seconds:
		t += dt
		speed.y -= c.effective_gravity * dt
		var next := hand + speed * dt
		if c.body.sweeper.raycast(hand, next).hit:
			return false
		hand = next
		for bar: DfLinePath in paths:
			if bar.ready_at > c.telemetry.tick:
				continue
			var along := bar.nearest(hand)
			var sample := bar.at(along)
			if hand.distance_squared_to(sample.position) <= bar.reach ** 2 and _accepts(bar, sample.position, sample.tangent, along):
				return true
	return false

func _attach() -> void:
	var c = character
	var sample := path.at(offset)
	var from_bar: Vector3 = c.body.position - sample.position
	var normal := DfLinePath.right_of(sample.tangent)
	_forward = normal * -signf(from_bar.dot(normal))
	_turn = null
	_queued = false
	_jump_wait = 0.0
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
	if line_cfg.swing_pkg_launch:
		return _omega > line_cfg.swing_pkg_omega or _grace > 0.0
	return _angle > RELEASE_FROM

func _swing(dt: float) -> StringName:
	var c = character
	var lc := line_cfg
	if c.consume_down():
		return _release(c.velocity, false)
	if c.moves.time >= ATTACH_TIME and c.consume_buffered_turn() and _turn == null:
		_queued = true
	if _turn != null:
		_jump_wait = 0.0
		_turn_around(dt)
		return &""
	_grace = lc.swing_pkg_grace if _omega > lc.swing_pkg_omega else maxf(_grace - dt, 0.0)
	if lc.swing_pkg_launch and _lets_go() and _wants_jump():
		var to_bar: Variant = DfSwingAssist.transfer_velocity(c, _targets, path, path.at(offset).position, _forward, lc)
		var at := deg_to_rad(lc.swing_pkg_angle)
		c.apply_gravity_window(0.75, 0.7)
		if to_bar != null:
			c.apply_gravity_window(0.73, 0.75)
			c.telemetry.log_event("swing transfer")
			return _release(to_bar, true)
		return _release((_forward * cos(at) + Vector3.UP * sin(at)) * lc.swing_exit_speed, true)
	_jump_wait = maxf(_jump_wait - dt, 0.0)
	if not lc.swing_pkg_launch and lc.swing_jump_wait > 0.0 and _angle <= RELEASE_FROM and _omega > 0.0 and _wants_jump():
		_jump_wait = lc.swing_jump_wait
	# A runner already swinging back can still jump forward until the body
	# passes the angular threshold. The sign of omega is irrelevant.
	if not lc.swing_pkg_launch and _angle > RELEASE_FROM and (_wants_jump() or _jump_wait > 0.0):
		var grip := path.at(offset).position
		var assisted: Variant = DfSwingAssist.transfer_velocity(c, _targets, path, grip, _forward, lc)
		if assisted != null:
			c.apply_gravity_window(0.73, 0.75)
			c.telemetry.log_event("swing transfer")
			return _release(assisted, true)
		var out := clampf(_angle, deg_to_rad(lc.swing_launch_min), deg_to_rad(lc.swing_launch_max))
		var launch := (_forward * cos(out) + Vector3.UP * sin(out)) * (lc.swing_exit_speed * cos(out - 1.0))
		var velocity := DfSwingAssist.ledge_assist(c, launch, _forward, lc.swing_grab_margin, lc.swing_grab_push)
		if velocity != launch:
			c.telemetry.log_event("swing ledge assist")
		c.apply_gravity_window(0.75, 0.7)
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
