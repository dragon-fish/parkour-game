class_name DfDeathMotion
extends RefCounted

# dfgk body/death-motion.ts: the velocities a ragdoll is handed at a death.

## The most a fatal landing hands the ragdoll INTO the surface, m/s.
const LANDING_NORMAL_CAP := 9.0
## The fastest a limb is handed turning, rad/s.
const MAX_SPIN := 16.0

## A fatal landing's velocity for the ragdoll. The controller has already
## caught the impact: the movement along the surface is kept, and what goes
## into it is capped at LANDING_NORMAL_CAP, so the full fall speed does not hit
## the ground a second time.
static func landing_velocity(incoming: Vector3, normal: Vector3) -> Vector3:
	return incoming + normal * maxf(0.0, -LANDING_NORMAL_CAP - incoming.dot(normal))

## The turn from `before` to `after` over `seconds`, as an angular velocity in
## the world's axes, capped at MAX_SPIN. Zero with no time between them.
static func angular_velocity(before: Quaternion, after: Quaternion, seconds: float) -> Vector3:
	var delta := (after * before.inverse()).normalized()
	var axis := Vector3(delta.x, delta.y, delta.z)
	var length := axis.length()
	if length < 1e-6 or seconds <= 0.0:
		return Vector3.ZERO
	# q and -q are the same orientation: the short way between them.
	var angle := 2.0 * atan2(length, absf(delta.w))
	return axis * (minf(MAX_SPIN, angle / seconds) * (-1.0 if delta.w < 0.0 else 1.0) / length)
