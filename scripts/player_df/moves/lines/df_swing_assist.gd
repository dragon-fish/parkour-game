class_name DfSwingAssist
extends RefCounted

# dfgk mods/lines/swing-assist.ts: what a swing release may do for the runner
# beyond the plain tangent launch. Both are asked only on a committed jump, and
# both check real geometry before changing anything: the body still flies under
# gravity, steers in the air and collides; it is never moved straight to a
# target.

## The launch that carries the body from the bar it swings on to the next line
## ahead (another bar, or a ladder faced with forward held), or null for none.
## The first reachable line wins, never the most distant one. Actual entry
## still goes through that line's normal offer.
##
## Not dfgk's: a ladder may stand off to the side, and lower than the bar, as
## long as the hands can come onto it. DO NOT hold it to the bar's own line: it
## is reached for by eye, and a bar is rarely hung square in front of one.
static func transfer_velocity(c, paths: Array, current: DfLinePath, origin: Vector3, forward: Vector3,
		cfg: DfLineMoveConfig) -> Variant:
	# DO NOT shorten the look with the swing's speed: it is nothing at the top, and
	# a jump pressed there then misses the bar it was meant for.
	var range_ := cfg.swing_pkg_bar_range if cfg.swing_pkg_launch else cfg.swing_aim_range
	if range_ <= 0.0:
		return null
	var end := origin + forward * range_
	var best := INF
	var launch: Variant = null
	for p: DfLinePath in paths:
		if p == current or p.ready_at > c.telemetry.tick:
			continue
		var kind := String(p.line.get("kind", ""))
		var ladder := kind == "ladder"
		if ladder:
			if cfg.swing_pkg_launch or not c.moves.can_enter(MoveNames.LADDER) or c.input.move.y < 0.0 or c.forward.dot(p.front) >= -0.35:
				continue
		elif kind != "swing" or not c.moves.can_enter(MoveNames.SWING):
			continue

		# Intersect the forward probe with the reach tube. Refine the nearest
		# point along both segments before measuring the distance to the tube.
		var at := p.at(p.nearest(end))
		var ahead := (at.position - origin).dot(forward)
		if ahead < 1.0 or ahead > range_ + p.reach:
			continue
		var probe := origin + forward * minf(ahead, range_)
		if ladder:
			# Hands under its top, so an arc that comes in high still has hold of it.
			probe.y = minf(origin.y, p.at(p.length).position.y) - 0.5
			at = p.at(maxf(p.nearest(probe), minf(cfg.ladder_hands, p.length)))
			if absf(at.position.y - probe.y) > p.reach + 0.5 or DfLinePath.planar_distance(at.position, probe) \
					> maxf(p.reach, ahead * tan(deg_to_rad(cfg.swing_ladder_angle))):
				continue
		else:
			at = p.at(p.nearest(probe))
			if at.position.distance_squared_to(probe) > p.reach ** 2:
				continue
		var delta := at.position - origin
		ahead = delta.dot(forward)
		if ahead < 1.0:
			continue
		if ladder:
			ahead += absf(delta.dot(DfLinePath.right_of(c.forward)))
		if ahead >= best or (not ladder and absf(at.tangent.dot(forward)) > 0.8):
			continue
		if c.body.sweeper.raycast(origin, origin.lerp(at.position, 0.99)).hit:
			continue

		# Aim inside the capture radius. Keep real gravity, air steering and
		# collision sweeps rather than moving the body straight to the target.
		var to: Vector3 = at.position - c.footing
		var distance := Vector2(to.x, to.z).length()
		if distance < 1.0:
			continue
		var time := 0.9
		var flight := time * (1.0 - minf(0.4, 0.65 * p.reach / distance))
		var velocity := Vector3(to.x / time, 0.0, to.z / time)
		velocity.y = (to.y - (cfg.ladder_hands if ladder else cfg.grip_height)) / flight \
			+ 0.5 * c.config.air.gravity * 0.73 * flight
		if not _clear_arc(c, velocity, flight):
			continue
		best = ahead
		launch = velocity
	return launch

static func _clear_arc(c, velocity: Vector3, flight: float) -> bool:
	var centre: Vector3 = c.body.position
	var dt := flight / 10.0
	var step := velocity * dt
	var gravity_step: float = c.config.air.gravity * 0.73 * dt * dt
	step.y -= gravity_step / 2.0
	for i in 10:
		if c.body.sweep(step, centre).hit:
			return false
		centre += step
		step.y -= gravity_step
	return true

## `launch`, or a launch changed by at most `push` so that a near miss of a
## ledge, by `margin` at the most, becomes a catch. Checks a short ballistic flight against real geometry
## before changing the launch; no wider grab volume and no correction after the
## hands let go.
static func ledge_assist(c, launch: Vector3, forward: Vector3, margin: float, push: float) -> Vector3:
	if margin <= 0.0 or not c.moves.can_enter(MoveNames.GRAB) or not c.moves.can_enter(MoveNames.INTO_GRAB):
		return launch
	var candidate: Variant = _preview(c, launch, forward, margin, push)
	if candidate == null or candidate == launch:
		return launch
	var checked: Variant = _preview(c, candidate, forward, 0.0, push)
	return launch if checked == null else checked

# A zero margin validates the corrected flight using the ordinary grab limits.
static func _preview(c, launch: Vector3, forward: Vector3, margin: float, push: float) -> Variant:
	var cfg: DfIntoGrabMoveConfig = c.config.move(DfIntoGrabMoveConfig)
	var dt: float = c.tick_seconds
	var feet: Vector3 = c.footing
	var start_y := feet.y
	var state: DfLocomotion.State = c.locomotion_state(true)
	var centre: Vector3 = c.body.position
	var reach := cfg.max_reach_distance
	var vy := launch.y
	state.velocity = Vector3(launch.x, 0.0, launch.z)
	var best := push
	var correction: Variant = null
	var tick := 1
	while tick * dt <= 1.6:
		var t := tick * dt
		tick += 1
		var speed: DfSpeedConfig = c.config.speed
		var air: DfAirConfig = c.config.air
		var asked := DfLocomotion.sprint_acceleration(state, speed, c.accel_curve, c.input.move.y, c.input.move.x, 0.0, dt)
		var accel := DfLocomotion.air_acceleration_bound(state.velocity, asked, dt, speed, air)
		state.velocity += accel * dt
		vy = maxf(vy - air.gravity * (0.75 if t < 0.7 else 1.0) * dt, -air.terminal_velocity)
		var delta := Vector3(state.velocity.x * dt, vy * dt, state.velocity.z * dt)
		var contact: DfShapeSweeper.Hit = c.body.sweep(delta, centre)
		if contact.hit:
			if contact.normal.y < -0.5:
				return null
			break
		centre += delta
		feet += delta
		if start_y - feet.y >= c.config.landing.uncontrolled_height:
			break

		# A cheap face check keeps the full ledge query off open-air samples.
		var from := feet + Vector3(0.0, cfg.min_wall_height - 0.05, 0.0)
		if not c.body.sweeper.raycast(from, from + state.forward * (reach + margin)).hit:
			continue
		var lip := DfLedgeQuery.query(c.probes, cfg.min_wall_height, cfg.ledge_max_height + margin, reach + margin, feet)
		if lip == null or c.recent_wall_refuses_climb_onto(lip.edge):
			continue
		var approach := -forward.dot(lip.face_normal)
		if approach < 0.5:
			continue
		var gap := maxf(0.0, lip.face_distance - reach)
		var low := maxf(0.0, lip.edge.y - feet.y - cfg.ledge_max_height)
		if gap == 0.0 and low == 0.0:
			return launch
		if Vector2(gap, low).length() > margin:
			continue
		var extra := forward * ((gap + 0.04) / (t * approach) if gap != 0.0 else 0.0)
		extra.y = (low + 0.04) / t if low != 0.0 else 0.0
		var cost := extra.length()
		if cost < best:
			best = cost
			correction = extra
	return launch + correction if correction != null else null
