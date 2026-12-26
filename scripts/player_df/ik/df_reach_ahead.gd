class_name DfReachAhead
extends RefCounted

# The hands going out to a bar before the body is on it. The flight says when it will be
# caught (DfSwingMove.bar_ahead, by the catch's own rules), and the hands set off so as to
# be there then. Without it they jump from the run's swing to the bar in a tenth of a
# second.
#
# They only show what the flight is going to do. DO NOT let anything here decide a catch,
# and DO NOT reach for a bar merely near: a hand held out to one the body then flies past
# promises what the move does not do.
#
# Dials, static vars as DfViewNod's: the F1 panel tunes them live.

## Seconds before the catch the hands set off.
static var AHEAD := 0.4
## Seconds they come back in by when the bar is no longer to be caught.
static var LET_GO := 0.15
## How far out the arms go, a share of their length: a little short of straight, for the
## pull onto the bar to take up.
static var EXTENT := 0.92
## Metres either side of the middle a hand takes the bar at, on a 1.8 m body: as
## DfLinePose holds it.
const HALF_GRIP := 0.23
## Seconds between looks along the flight.
const LOOK_EVERY := 0.05

## How far out the hands are, 0 to 1, before easing.
var progress := 0.0
var _remaining := 0.0
var _look_in := 0.0
var _seen := false
## The bar's middle grip, and level and unit the way the body comes at it.
var _point := Vector3.ZERO
var _way := Vector3.FORWARD

var weight: float:
	get:
		return smoothstep(0.0, 1.0, progress)

func reset() -> void:
	progress = 0.0
	_look_in = 0.0
	_seen = false

## `look` is asked for the bar ahead: {point, way, time}, or empty.
func update(seconds: float, look: Callable) -> void:
	_look_in -= seconds
	_remaining -= seconds
	if _look_in <= 0.0:
		_look_in = LOOK_EVERY
		var found: Dictionary = look.call(AHEAD)
		_seen = not found.is_empty()
		if _seen:
			_point = found.point
			_way = found.way
			_remaining = found.time
	if _seen:
		# The rest of the way over the rest of the time, however late it was seen.
		progress += (1.0 - progress) * clampf(seconds / maxf(_remaining + seconds, 1e-3), 0.0, 1.0)
	else:
		progress = move_toward(progress, 0.0, seconds / maxf(LET_GO, 1e-3))

## Bends both arms out to the bar; per hand the way it now points, to lay the palm by.
func pose_arms(arms: DfLegRig, scale: float) -> Array[Vector3]:
	var w := weight
	var right := _way.cross(Vector3.UP)
	var out: Array[Vector3] = []
	for side in 2:
		var sign := 1.0 if side == 1 else -1.0
		var arm := arms.legs[side]
		var shoulder := arms.pose.world_position(arm.thigh)
		var elbow := arms.pose.world_position(arm.calf)
		var wrist := arms.pose.world_position(arm.foot)
		var to := _point + right * (sign * HALF_GRIP * scale) - shoulder
		var along := to.normalized()
		var hand := shoulder + along * minf(to.length(), arms.length(side) * EXTENT)
		# The elbow from the clip's own way to the way the bar is held with: all at once,
		# it flips over in the first frame.
		var line := (wrist - shoulder).normalized()
		var own := (elbow - shoulder) - line * (elbow - shoulder).dot(line)
		var held := (right * (sign * 0.65) + right.cross(along)).normalized()
		arms.ways[side] = own.normalized().lerp(held, w)
		arms.reach(side, wrist.lerp(hand, w), _way, true)
		out.append(along)
	return out

func way() -> Vector3:
	return _way
