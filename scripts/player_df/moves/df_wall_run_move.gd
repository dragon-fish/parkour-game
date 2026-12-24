class_name DfWallRunMove
extends DfMove

# dfgk wall-run-move.ts: running along a wall out of a jump. Detection, the
# lift and the lockout are PKG's; the speed along the wall and the kick are the
# original's (ME): the body keeps the speed it arrived with, turned onto the
# wall's line, and a jump press kicks it off by where the player is looking.
#
# The view is the player's, within the reach the wall allows (look_limits()).
# The run's direction comes from the wall's normal and the velocity, never from
# the facing, so looking around on the wall changes nothing but where a kick
# goes.

## What offer() found, kept for enter().
var _found: DfWallSideQuery.WallSideHit = null
## The wall's outward normal, refreshed every tick; zero when there is no wall.
var _normal := Vector3.ZERO
## The run direction: the wall's tangent on the side the body is moving.
var _along := Vector3.ZERO
## Which side the wall is on, fixed for the whole run.
var _side := 0
var _time_on_wall := 0.0
## The run's horizontal speed, m/s.
var _speed := 0.0
## The yaw the view's reach is measured from: the wall's tangent, followed
## rather than copied.
var _line_yaw := 0.0
var _aborted := false
## ME bTurned90FromWall: the turn key was pressed on this wall, and the kick
## goes straight off it.
var _turned_out := false

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.WALL_RUN
	cue = DfCue.Kind.PUSH_OFF
	group = LEGS
	enters_grounded = false
	cfg = character.config.move(DfWallRunMoveConfig)

## PKG: no facing. The body turns with the view on a wall like anywhere else.
## DO NOT pin it along the wall: the first-person eye is held off the wall in
## the VIEW's frame and the figure in the body's, and pinned they part by most
## of a metre when the head turns.
func pose() -> DfMovePose:
	var out := DfMovePose.of("", _side)
	out.kick = _normal
	return out

func offer(_from: DfMove) -> bool:
	if character.walls_off > 0.0:
		return refuse("just turned off a climb")
	var c = character
	var run: DfWallRunMoveConfig = cfg
	if c.horizontal_speed < run.min_speed:
		return refuse("too slow, %.1f m/s" % c.horizontal_speed)
	var wall := _find()
	if wall == null:
		return refuse("no wall beside or at a slant ahead")
	# DO NOT let a jump made alongside a wall run on it from the floor: hugging a
	# wall is not going at it, and the run would begin at the ankles. One gone at
	# is run on where it is met, or the approach loses its speed to the wall.
	var into := -Vector3(c.velocity.x, 0.0, c.velocity.z).normalized().dot(wall.normal)
	if c.velocity.y > 0.0 and into < sin(run.alongside_angle) and absf(_risen()) < run.alongside_min_rise:
		return refuse("alongside, and only %.2f m up" % _risen())
	if c.recent_wall_refuses_run(wall.normal, wall.side, run.same_wall_angle):
		return refuse("the wall just left, same side")
	_found = wall
	return true

## The wall to run on: one beside the body, else one met at a slant ahead.
func _find() -> DfWallSideQuery.WallSideHit:
	var c = character
	var run: DfWallRunMoveConfig = cfg
	var heading := Vector3(c.velocity.x, 0.0, c.velocity.z).normalized()
	# The wall has to stand min_wall_height above the GROUND jumped from. DO NOT ask
	# only at side_ray_height: a railing answers there, and the run is over its top
	# as soon as it has begun. DO NOT ask it above the feet either: a wall just high
	# enough would be refused for having jumped.
	var beside := DfWallSideQuery.query(c.probes, heading, run.side_ray_height, run.check_distance)
	if beside != null and DfWallSideQuery.tracked(c.probes, -beside.normal,
			maxf(run.min_wall_height - maxf(_risen(), 0.0), run.side_ray_height), run.check_distance) != null:
		return beside
	return DfWallSideQuery.ahead(c.probes, heading, run.side_ray_height, run.check_distance,
		run.ahead_reach, run.ahead_min_incidence, run.min_wall_height)

## Metres the feet are above the ground the body took off from.
func _risen() -> float:
	return character.body.feet.y - character.ground_reference_y

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var run: DfWallRunMoveConfig = cfg
	_time_on_wall = 0.0
	_aborted = false
	_turned_out = false
	# Entered by name, with nothing found: look for a wall here.
	var wall := _found if _found != null else _find()
	_found = null
	if wall == null:
		_aborted = true
		return
	_normal = wall.normal.normalized()
	_side = wall.side
	c.note_wall_contact(_normal, _side, run.same_wall_lockout)
	_derive_along()

	# ME ReachedWall: the horizontal velocity is turned onto the wall's line
	# with its SIZE kept. DO NOT drop the part going into the wall instead: an
	# approach at an angle would lose speed by attaching.
	var begin := maxf(c.horizontal_speed, run.begin_speed_min if c.velocity.y > 0.0 else 0.0)
	c.velocity.x = _along.x * begin
	c.velocity.z = _along.z * begin
	_line_yaw = atan2(-_along.x, -_along.z)
	_speed = begin

	# The lift is ASSIGNED, as the speed that reaches what is left of
	# initial_height above the ground the body took off from, under the run's
	# rising gravity: a faster arrival is slowed to it. DO NOT add it to the
	# contact height, nor convert it against plain gravity.
	var remaining := minf(maxf(run.initial_height - _risen(), 0.0), run.initial_height)
	c.velocity.y = sqrt(2.0 * c.config.air.gravity * run.gravity_scale_rising * remaining)

func exit(_to: StringName) -> void:
	_normal = Vector3.ZERO
	_side = 0

## PKG: the view's reach belongs to the wall: from along the wall, the way the
## run goes, to a quarter turn away from it. Follows the wall's current line
## every tick, so a curved wall carries the reach round with it.
func look_limits() -> DfLookLimits:
	if _aborted or _side == 0:
		return null
	var run: DfWallRunMoveConfig = cfg
	var half := deg_to_rad(run.look_yaw_span_deg) / 2.0
	var pitch := deg_to_rad(run.look_pitch_half_span_deg)
	# Yaw grows to the left, so a wall on the right (side +1) is turned away
	# from with positive yaw.
	return DfLookLimits.yaw(_line_yaw + _side * half, half).with_pitch(-pitch, pitch)

func tick(dt: float) -> StringName:
	var c = character
	var run: DfWallRunMoveConfig = cfg
	_time_on_wall += dt
	if _aborted:
		return MoveNames.FALLING

	# Tracked by the normal it already has, not by the body's sides: the run
	# follows the wall (curves included) wherever the player looks.
	var wall := DfWallSideQuery.tracked(c.probes, -_normal, run.foot_contact_height, run.check_distance)
	# A panel hung clear of the floor has nothing at the feet: the height the run
	# attached at holds it too. DO NOT hold a run to the feet alone: such a wall is
	# attached to and let go the next tick, and the lockout then refuses it.
	if wall == null:
		wall = DfWallSideQuery.tracked(c.probes, -_normal, run.side_ray_height, run.check_distance)
	if wall == null:
		return MoveNames.FALLING
	_normal = wall.normal.normalized()
	# Re-derived every tick. DO NOT cache the tangent from the attach: a curved
	# wall would be run off in a straight line.
	_derive_along()
	# PKG fan_track_speed, view_assist: the VIEW's line follows the wall's
	# rather than jumping to it. A curved wall is a ring of flat faces to the
	# physics, so its tangent turns in steps of many degrees, and taken as they
	# come the view is thrown by each one. The view is carried through part of
	# what the line turns. The BODY keeps to the true tangent: following late,
	# it would fly off a convex wall. More than a quarter turn at once is the
	# tangent flipping with the direction of travel, not a curve: re-seat and
	# carry nothing.
	var off := DfCharacter.wrap_angle(atan2(-_along.x, -_along.z) - _line_yaw)
	if absf(off) > PI / 2.0:
		_line_yaw += off
	else:
		var turned := off * minf(run.line_track_speed * dt, 1.0)
		_line_yaw += turned
		c.carry_look(turned * run.view_assist)
	# Refreshed every tick, so the lockout runs from when the wall is LEFT.
	c.note_wall_contact(_normal, _side, run.same_wall_lockout)

	# ME HandleMoveAction(Turn): the view is swept to face straight off the
	# wall, and from then the kick is as if it were looked at squarely, even
	# pressed before the sweep is done. The move's own turn, not Turn180: the
	# body stays on the wall.
	if c.consume_buffered_turn():
		_turned_out = true
		c.sweep_look(DfCharacter.wrap_angle(atan2(-_normal.x, -_normal.z) - c.yaw), run.turn_out_time)
	if can_enter(MoveNames.JUMP) and c.consume_buffered_jump():
		_kick()
		# The landing's speed cap is measured from this take-off, not from the
		# jump that reached the wall: speed built on the wall is the player's.
		c.pre_jump_speed = c.horizontal_speed
		c.jumped = true
		var kick: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt)
		c.velocity = kick.velocity
		c.telemetry.wall = kick.wall
		return hand_to(MoveNames.JUMP, {kick_side = _side})

	# ME physWallRunning: every tick the horizontal velocity is put on the
	# wall's line at the size it has, and a little friction is all that changes
	# that size. Input does not push the body on a wall, and nothing
	# accelerates it along one. What ends a run is the sink, below. The size is
	# the run's own, not what the last tick's collision left: turning onto each
	# flat face of a curved wall clips a little of one tick's travel, and read
	# back as speed that is a tenth lost per face. A body really stopped (an
	# inside corner, something in the way) does lose it.
	var measured: float = c.horizontal_speed
	if measured < _speed * run.blocked_share:
		_speed = measured
	_speed *= maxf(1.0 - run.friction_modifier * dt, 0.0)
	c.velocity.x = _along.x * _speed
	c.velocity.z = _along.z * _speed

	# Gravity cut asymmetrically by the sign of vy; the apex needs no state.
	var gravity_scale := run.gravity_scale_rising if c.velocity.y > 0.0 else run.gravity_scale_falling
	c.velocity.y -= c.config.air.gravity * gravity_scale * dt

	var report: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt)
	c.velocity = report.velocity
	c.telemetry.wall = report.wall
	if not report.landed:
		c.body.move(_normal * -run.stick_reach)
	if report.landed:
		c.velocity.y = 0.0
		set_grounded(true)
		return MoveNames.WALKING
	set_grounded(false)
	if c.horizontal_speed < run.min_speed:
		return MoveNames.FALLING
	if c.velocity.y < run.sink_limit:
		return MoveNames.FALLING
	return &""

## The wall's tangent, signed the way the body is moving along it. A wall never
## reverses the body.
func _derive_along() -> void:
	var v: Vector3 = character.velocity
	_along = _normal.cross(Vector3.UP).normalized()
	if _along.x * v.x + _along.z * v.z < 0.0:
		_along *= -1.0

## ME TdMove_WallrunJump.StartMove, as decompiled:
##
##   p    = the wall's normal . the view's heading, both flat
##   Vxy  = normal (1.2 + 4.0 p) + along-wall velocity (0.1 + 0.9 (1 - p))
##   rise = 1.0 + 0.6 p metres
##
## Looking along the wall (p = 0) leaves it with all its speed and a nudge off;
## looking square away (p = 1) trades the speed for the push.
##
## p IS NOT CLAMPED, and that is the original's wall boost: the view's reach
## takes a moment to close in after attaching, so a kick taken at once, with the
## view still turned INTO the wall (p < 0), keeps MORE than all of the
## along-wall speed. DO NOT clamp p at 0, and DO NOT make the gain depend on
## time on the wall: timing matters only through where the view has got to.
func _kick() -> void:
	var c = character
	var run: DfWallRunMoveConfig = cfg
	var p: float = 1.0 if _turned_out else _normal.dot(c.forward)
	var along_speed: float = c.velocity.x * _along.x + c.velocity.z * _along.z
	var kept := along_speed * (run.push_forward_min + (1.0 - run.push_forward_min) * (1.0 - p))
	var push := run.push_away_speed + run.push_away_pro_add * p
	var rise := maxf(run.jump_off_height + run.jump_off_height_add * p, 0.0)
	c.velocity = Vector3(
		_along.x * kept + _normal.x * push,
		sqrt(2.0 * maxf(c.config.air.gravity, 0.001) * rise),
		_along.z * kept + _normal.z * push)
	c.telemetry.log_event("wall kick after %.2f s, view %s the wall %.2f" % [_time_on_wall, "off" if p >= 0.0 else "into", absf(p)])
