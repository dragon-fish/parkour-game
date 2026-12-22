class_name DfSwingLegs
extends RefCounted

# The waist and the legs of a body swinging on a bar, made here and not by a
# clip: the lower half of a double pendulum with muscles. The legs lag the swing
# by their own weight. Near either end they are pushed out the way the body is
# going, and they stay out there well into the way back. From the eye, the legs
# coming up in front tell the player the swing is far enough on to let go.
#
# DO NOT switch the push on at an angle: legs that fly up at a line and drop at
# another read as a toy on a spring. What the muscles ask for is a smooth function
# of the angle, a different one each way.

## Dials: degrees the legs are pushed forward of the body's line, and behind it.
static var FRONT := 55.0
static var BACK := 35.0
## Dial: degrees from straight down the legs are not pushed past in front.
static var HIGHEST := 105.0
## Dials: going out to either end, degrees past the bottom at which the push begins
## and at which it is whole; between the ends the legs hang loose. Coming back it
## is let go over the same span, LINGER degrees later on top of the legs' own lag.
static var PUSH_FROM := 5.0
static var PUSH_FULL := 45.0
static var LINGER := 15.0
## Dial: rad/s of swing over which going out turns into coming back.
static var TURNOVER := 1.2
## Dials: how strong the muscles are, cycles a second, how much they hold the legs
## from swinging past (1: not at all past), and the share of the swing's own
## change of speed the legs' weight feels.
static var STRENGTH := 1.5
static var HOLD := 0.85
static var WEIGHT := 0.7
## Dials: how straight the legs are in front and behind, shares of their length.
static var FRONT_STRAIGHT := 0.97
static var BACK_STRAIGHT := 0.86
## Dial: the share of the legs' angle the hips curl with.
static var CURL := 0.3
## Dial: degrees one leg leads the other by.
static var SPLIT := 5.0

## DfLineMoveConfig.swing_gravity: what turns the swing round, rad/s^2.
const SWING_GRAVITY := 10.0

## The legs' angle forward of the body's line, radians, and its speed.
var bend := 0.0
var _speed := 0.0

func reset() -> void:
	bend = 0.0
	_speed = 0.0

## What the muscles ask for at `angle` with the swing turning at `omega`, radians
## and rad/s, both positive forward.
static func wanted(angle: float, omega: float) -> float:
	var forward := smoothstep(-TURNOVER, TURNOVER, omega)
	var front := clampf(deg_to_rad(HIGHEST) - angle, 0.0, deg_to_rad(FRONT))
	return front * _push(angle, 1.0 - forward) - deg_to_rad(BACK) * _push(-angle, forward)

## The share of the push at `angle` toward one end, `returning` 0 going out to it
## and 1 coming back.
static func _push(angle: float, returning: float) -> float:
	var late := deg_to_rad(LINGER) * returning
	return smoothstep(deg_to_rad(PUSH_FROM) - late, deg_to_rad(PUSH_FULL) - late, angle)

func update(angle: float, omega: float, turning: bool, seconds: float) -> void:
	var target := 0.0 if turning else wanted(angle, omega)
	var rate := TAU * STRENGTH
	# In steps short enough to stay stable, however long the frame is.
	var left := minf(seconds, 0.1)
	while left > 0.0:
		var dt := minf(left, 1.0 / 120.0)
		left -= dt
		var pull := rate * rate * (target - bend) - 2.0 * HOLD * rate * _speed
		_speed += (pull + WEIGHT * SWING_GRAVITY * sin(angle)) * dt
		bend += _speed * dt

## Curls the hips and puts both legs where they have swung to. `angle` is the drawn
## body's, `spine` the lowest spine bone, which keeps its turn in the world: the
## head must not nod with the hips.
func pose_legs(rig: DfLegRig, spine: int, angle: float, forward: Vector3, size: float) -> void:
	var pose := rig.pose
	var right := forward.cross(Vector3.UP).normalized()
	var chest := pose.world_rotation(spine)
	var hips := Quaternion(right, bend * CURL) * pose.world_rotation(rig.pelvis)
	var above := pose.parent[rig.pelvis]
	pose.set_rotation(rig.pelvis, ((pose.world_rotation(above).inverse() * hips) if above >= 0 else hips).normalized())
	pose.set_rotation(spine, (hips.inverse() * chest).normalized())

	var ahead := smoothstep(-deg_to_rad(BACK), deg_to_rad(FRONT) * 0.6, bend)
	var straight := lerpf(BACK_STRAIGHT, FRONT_STRAIGHT, ahead)
	for side in 2:
		var sign := -1.0 if side == 0 else 1.0
		var at := angle + bend + deg_to_rad(SPLIT) * 0.5 * sign
		var along := Vector3.DOWN * cos(at) + forward * sin(at)
		var hip := pose.world_position(rig.legs[side].thigh)
		rig.reach(side, hip + along * (rig.length(side) * straight) + right * (sign * 0.02 * size), forward, true)
		# The toes pointed along the leg.
		var toes := (pose.world_position(rig.legs[side].ball) - pose.world_position(rig.legs[side].foot)).normalized()
		var top := right.cross(along)
		rig.turn_foot(side, DfLegRig._arc(toes, (along + top * 0.5).normalized()))
