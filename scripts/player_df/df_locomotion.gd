class_name DfLocomotion
extends RefCounted

# dfgk packages/parkour/src/locomotion.ts: the speed model -- how input becomes
# acceleration, and acceleration and friction become velocity. Pure functions
# over plain values.
#
# The arithmetic is Mirror's Edge's own (GetSprintAcceleration,
# GetWalkAcceleration, CalcVelocity and physWalking's slope friction, as PKG's
# PawnAcceleration and PawnPhysics carry them from the decompile). It is kept
# because a handful of formulas yield, without a rule apiece, the behaviours
# that are otherwise fitted one by one: strafing settles at base speed, slopes
# tax and pay, a hard turn costs speed.
#
# DO NOT add a rule here for a feel that falls out of these when their numbers
# are tuned; reach for DfSpeedConfig first.

## Rotator units (65536 a turn) per radian: the unit the turn penalty counts in.
const ROTATOR_PER_RADIAN := 65536.0 / TAU
## Samples per curve point when inverting the speed curve.
const INVERSE_SAMPLES_PER_POINT := 10
## Segments of the generated acceleration curve.
const ACCEL_CURVE_STEPS := 10
## Walking never counts the input as more than this much "ahead" when draining energy.
const WALK_DECAY_FORWARD_CAP := 0.9
## CalcVelocity brakes in slices no longer than this, seconds.
const BRAKING_SLICE := 0.03
## Braking stops the body outright under this speed, m/s.
const BRAKING_STOP_SPEED := 0.1
## Under this horizontal speed a body in the air can still be nudged into motion, m/s.
const AIR_LOW_SPEED := 0.1
## The acceleration left in the air once at full ground speed, m/s^2.
const AIR_FAST_BOUND := 0.01

## What the acceleration functions read off the body.
class State:
	extends RefCounted
	## Horizontal velocity.
	var velocity := Vector3.ZERO
	## Unit horizontal facing, and the unit vector to its right.
	var forward := Vector3.FORWARD
	var right := Vector3.RIGHT
	var falling := false
	## Speed above base velocity that running has earned, m/s. Written back.
	var sprint_energy := 0.0

## Piecewise-linear lookup over (x, y) knots, clamped to the end values.
static func eval_linear(points: Array[Vector2], x: float) -> float:
	if points.is_empty():
		return 0.0
	var first := points[0]
	var last := points[points.size() - 1]
	if points.size() < 2 or x <= first.x:
		return first.y
	if x >= last.x:
		return last.y
	for i in range(1, points.size()):
		var b := points[i]
		if x < b.x:
			var a := points[i - 1]
			var span := b.x - a.x
			return a.y if span <= 0.0 else a.y + ((b.y - a.y) * (x - a.x)) / span
	return last.y

static func _add_point(points: Array[Vector2], x: float, y: float) -> void:
	var i := 0
	while i < points.size() and points[i].x <= x:
		i += 1
	points.insert(i, Vector2(x, y))

## Turns the speed curve (seconds -> m/s) into the curve running reads
## (m/s -> m/s^2): the slope of the speed curve at the moment it passes each
## speed.
static func build_accel_curve(speed_curve: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if speed_curve.is_empty():
		return out
	var last := speed_curve[speed_curve.size() - 1]
	var samples := speed_curve.size() * INVERSE_SAMPLES_PER_POINT
	var inverse: Array[Vector2] = []
	for j in samples + 1:
		var t := (j * last.x) / samples
		_add_point(inverse, eval_linear(speed_curve, t), t)
	var h := 0.5 / ACCEL_CURVE_STEPS
	for i in ACCEL_CURVE_STEPS + 1:
		var speed := (i * last.y) / ACCEL_CURVE_STEPS
		var t := eval_linear(inverse, speed)
		_add_point(out, speed, (eval_linear(speed_curve, t + h) - eval_linear(speed_curve, t)) / h)
	return out

## This tick's view turn in the units the turn penalty counts, truncated toward zero.
static func turn_units(yaw_delta_radians: float) -> float:
	var units := yaw_delta_radians * ROTATOR_PER_RADIAN
	return float(int(units))

static func _safe_normal(v: Vector3) -> Vector3:
	var sq := v.length_squared()
	return Vector3.ZERO if sq < 1e-8 else v * (1.0 / sqrt(sq))

static func _input_direction(s: State, forward_in: float, strafe_in: float) -> Vector3:
	return _safe_normal(s.forward * forward_in + s.right * strafe_in)

## Walking and strafing: the acceleration closes the gap between the velocity
## and a target that base velocity plus the remaining energy sets. Energy drains
## the further the input is off straight ahead.
static func walk_acceleration(s: State, p: DfSpeedConfig, forward_in: float, strafe_in: float, dt: float) -> Vector3:
	var dir := _input_direction(s, forward_in, strafe_in)
	if dir.length_squared() == 0.0:
		s.sprint_energy = 0.0
		return Vector3.ZERO
	var ahead := dir.dot(s.forward)
	if s.sprint_energy > 0.0:
		var share := 1.0 - pow(clampf(ahead, 0.0, WALK_DECAY_FORWARD_CAP), p.energy_decel_exponent)
		s.sprint_energy = maxf(s.sprint_energy - ((p.ground_speed - p.max_base_velocity) * share * dt) / p.energy_decel_time, 0.0)
	var top := p.max_base_velocity - p.min_base_velocity + s.sprint_energy
	var want_forward := ahead * p.min_base_velocity + top * forward_in
	var want_right := dir.dot(s.right) * p.min_base_velocity + top * strafe_in
	var a := s.forward * ((want_forward - s.velocity.dot(s.forward)) * p.walk_accel_factor) \
		+ s.right * ((want_right - s.velocity.dot(s.right)) * p.strafe_accel_factor)
	# Cancels the flat ground's friction exactly; a slope's share is left over.
	if not s.falling:
		a += s.velocity * (p.ground_friction * 0.1)
	return a

## Running: along the input at whatever the speed curve allows at this speed,
## plus a term steering the velocity onto the input direction, minus a share of
## the velocity for how far the view turned this tick. The energy becomes the
## speed held above base velocity.
static func sprint_acceleration(s: State, p: DfSpeedConfig, accel_curve: Array[Vector2],
		forward_in: float, strafe_in: float, turn: float, dt: float) -> Vector3:
	var speed := sqrt(s.velocity.x * s.velocity.x + s.velocity.z * s.velocity.z)
	var dir := _input_direction(s, forward_in, strafe_in)
	if dir.length_squared() == 0.0:
		s.sprint_energy = 0.0
		return Vector3.ZERO
	s.sprint_energy = maxf(speed - p.max_base_velocity, 0.0)
	var a := dir * eval_linear(accel_curve, speed)
	if not s.falling:
		var gap := Vector3(dir.x * speed - s.velocity.x, 0.0, dir.z * speed - s.velocity.z)
		var gap_length := gap.length()
		var steer := minf(p.sprint_accel_factor * gap_length, gap_length / dt)
		a += _safe_normal(gap) * steer
		a += s.velocity * (p.ground_friction * 0.1)
	a -= s.velocity * ((p.turn_decel_factor * absf(turn)) / 32768.0)
	return a

## The factor a slope puts on ground friction, from last tick's velocity and
## floor: above 1 climbing, below 1 descending, 1 on the flat or across it.
static func slope_friction_modifier(velocity: Vector3, floor_normal: Vector3, p: DfSpeedConfig) -> float:
	var speed := sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
	var lean := sqrt(floor_normal.x * floor_normal.x + floor_normal.z * floor_normal.z)
	if speed < 1e-6 or lean < 1e-6:
		return 1.0
	# How squarely the slope is being climbed: 1 straight up it, -1 straight down.
	var uphill := -(floor_normal.x * velocity.x + floor_normal.z * velocity.z) / (speed * lean)
	var slope := sqrt(1.0 - clampf(floor_normal.y * floor_normal.y, 0.0, 1.0)) * uphill
	var scale := p.downward_friction_scale if uphill < 0.0 else p.upward_friction_scale
	return clampf(scale * slope + 1.0, p.min_friction_modifier, p.max_friction_modifier)

## One tick of ground velocity. With input, friction drags and the acceleration
## (capped at accel_rate) pushes; with none, the body brakes. Never faster than
## ground_speed.
static func ground_velocity(velocity: Vector3, acceleration: Vector3, dt: float, friction_modifier: float, p: DfSpeedConfig) -> Vector3:
	var friction := p.ground_friction * friction_modifier
	var v := velocity
	var a := acceleration
	if a.length_squared() > 0.0:
		if a.length_squared() > p.accel_rate * p.accel_rate:
			a = _safe_normal(a) * p.accel_rate
		v *= 1.0 - dt * friction * 0.1
	else:
		var before := v
		var total := Vector3.ZERO
		var rest := dt
		while rest > 0.0:
			var slice := minf(BRAKING_SLICE, rest)
			rest -= slice
			v *= 1.0 - 2.0 * slice * friction * p.braking_friction_strength
			if v.dot(before) > 0.0:
				total += v * (slice / dt)
		v = total
		if v.dot(before) < 0.0 or v.length_squared() < BRAKING_STOP_SPEED * BRAKING_STOP_SPEED:
			v = Vector3.ZERO
	v += a * dt
	if v.length_squared() > p.ground_speed * p.ground_speed:
		v = _safe_normal(v) * p.ground_speed
	return v

## The acceleration input may have in the air: a sliver of the ground's, more
## when all but stationary so a standing jump can drift, next to nothing once
## at full ground speed.
static func air_acceleration_bound(velocity: Vector3, acceleration: Vector3, dt: float, speed: DfSpeedConfig, air: DfAirConfig) -> Vector3:
	var a := Vector3(acceleration.x, 0.0, acceleration.z)
	var bound := speed.accel_rate * air.air_control
	var speed_2d := sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
	if speed_2d < AIR_LOW_SPEED and air.air_control > 0.0:
		bound += (AIR_LOW_SPEED - speed_2d) / dt
	elif speed_2d >= speed.ground_speed and air.air_control <= 0.05:
		bound = AIR_FAST_BOUND
	return _safe_normal(a) * bound if a.length_squared() > bound * bound else a
