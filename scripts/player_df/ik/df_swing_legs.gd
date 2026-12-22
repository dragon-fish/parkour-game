class_name DfSwingLegs
extends RefCounted

# The waist and the legs of a body swinging on a bar, made here and not by a
# clip. They trail bent through the back swing and the bottom, and are thrown up
# in front once the swing is far enough forward to jump from. From the eye that
# throw is what tells the player to let go.

## Dial: degrees forward of hanging straight at which the legs are thrown up.
static var KICK_FROM := 18.0
## Dial: degrees on the way back at which they come down again.
static var KICK_UNTIL := 25.0
## Dials: the throw's pace, cycles a second, and how much it settles (1: no
## overshoot). The overshoot is the snap of it.
static var KICK_PACE := 2.4
static var KICK_DAMPING := 0.5
## Dial: degrees from straight down the legs are thrown to, in the world. Past 90
## they are over level, which puts them in the middle of the eye's view.
static var KICK_HIGH := 100.0
## Dials: degrees behind the body the legs trail, and how straight they are
## trailing and thrown, as shares of their length.
static var TRAIL := 22.0
static var TRAIL_STRAIGHT := 0.86
static var KICK_STRAIGHT := 0.97
## Dial: degrees the hips curl under with the throw.
static var CURL := 18.0
## Dial: degrees one leg leads the other by.
static var SPLIT := 5.0

## How far the legs are thrown, 0 trailing to 1 up; past 1 in the overshoot.
var kick := 0.0
var _speed := 0.0
var _up := false
var _last_angle := 0.0

func reset() -> void:
	kick = 0.0
	_speed = 0.0
	_up = false
	_last_angle = 0.0

## Advances the throw for a swing at `angle`, radians, positive forward.
func update(angle: float, turning: bool, seconds: float) -> void:
	if angle > _last_angle and angle > deg_to_rad(KICK_FROM):
		_up = true
	elif angle < _last_angle and angle < deg_to_rad(KICK_UNTIL):
		_up = false
	_last_angle = angle
	var target := 1.0 if _up and not turning else 0.0
	var rate := TAU * KICK_PACE
	# In steps a spring this quick stays stable at, however long the frame is.
	var left := minf(seconds, 0.1)
	while left > 0.0:
		var dt := minf(left, 1.0 / 120.0)
		left -= dt
		_speed += (rate * rate * (target - kick) - 2.0 * KICK_DAMPING * rate * _speed) * dt
		kick += _speed * dt

## Curls the hips and puts both legs where the throw has them. `spine` is the
## lowest spine bone, which keeps its place in the world: the head must not nod
## with the hips.
func pose_legs(rig: DfLegRig, spine: int, angle: float, forward: Vector3, size: float) -> void:
	var pose := rig.pose
	var right := forward.cross(Vector3.UP).normalized()
	var chest := pose.world_rotation(spine)
	var hips := Quaternion(right, deg_to_rad(CURL) * kick) * pose.world_rotation(rig.pelvis)
	var above := pose.parent[rig.pelvis]
	pose.set_rotation(rig.pelvis, ((pose.world_rotation(above).inverse() * hips) if above >= 0 else hips).normalized())
	pose.set_rotation(spine, (hips.inverse() * chest).normalized())

	var trailing := angle - deg_to_rad(TRAIL)
	var thrown := maxf(deg_to_rad(KICK_HIGH), angle)
	var straight := lerpf(TRAIL_STRAIGHT, KICK_STRAIGHT, clampf(kick, 0.0, 1.0))
	for side in 2:
		var sign := -1.0 if side == 0 else 1.0
		var at := lerpf(trailing, thrown, kick) + deg_to_rad(SPLIT) * 0.5 * sign
		var along := Vector3.DOWN * cos(at) + forward * sin(at)
		var hip := pose.world_position(rig.legs[side].thigh)
		rig.reach(side, hip + along * (rig.length(side) * straight) + right * (sign * 0.02 * size), forward, true)
		# The toes pointed along the leg.
		var toes := (pose.world_position(rig.legs[side].ball) - pose.world_position(rig.legs[side].foot)).normalized()
		var top := along.cross(right) * -1.0
		rig.turn_foot(side, DfLegRig._arc(toes, (along + top * 0.5).normalized()))
