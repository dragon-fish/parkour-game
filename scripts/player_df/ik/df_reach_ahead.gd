class_name DfReachAhead
extends RefCounted

# The hands going out to a hold before the body is on it: a bar, a ladder, a pipe, a lip.
# The flight says when it will be caught (bar_ahead, ladder_ahead and ledge_ahead of the
# moves that catch them, by the catch's own rules), and the hands set off so as to
# be there then. Without it they jump from the run's swing to the bar in a tenth of a
# second.
#
# An arm is thrown round its shoulder, low and forward and then up, bent on the way and
# out to its own side of the head: the front one first and the one behind after it, quick
# off the mark and slowing into the bar. DO NOT draw a hand straight from where it is to
# where it is going: the one behind then rises level and evenly through the face.
#
# Let go of a bar, the hands go on over the head, a little back and each out to its own
# side. They are the middle the body swung about and have next to no speed of their own:
# they stay by the bar, and the body flying off is what draws the arms back. So that part
# goes by how far the body has flown, not by a clock. From there they are let down slowly by
# the sides; or, with a hold ahead, a bar, a ladder or a wall, thrown forward at it, and
# one seen on the way down lifts them from where they are. DO NOT bring them forward from
# the moment they let go, and DO NOT let them drop to the flight's own pose between two
# bars: bar after bar the arms then flail.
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
static var EXTENT := 0.94
## How much later the hand behind sets off, and how much sooner the front one is there:
## shares of the whole reach.
static var STAGGER := 0.3
## The same for hands that have just let go of a bar, both at once.
static var STAGGER_OFF_BAR := 0.1
## How early in its way a hand is fastest: 1 the middle, less is sooner.
static var THROW := 0.65
## How much shorter the arm is half way round, bent, a share of its length.
static var BEND := 0.22
## The same for an arm that has just let go of a bar.
static var BEND_OFF_BAR := 0.3
## Degrees round from hanging, 90 straight ahead and 180 overhead, that such an arm stays
## above.
static var HIGH_OFF_BAR_DEG := 135.0
## The same from the eye, with how much they are drawn in: held as high as that, the
## forearms stand before the view and the hands are over it.
static var HIGH_EYE_DEG := 96.0
static var BEND_EYE := 0.12
## Where they are carried to as they let go: degrees back past overhead, and out to the
## side; the metres the body flies meanwhile, and the share of the way to the next hold it has before
## they are thrown at it.
static var BACK_OFF_BAR_DEG := 42.0
static var OUT_OFF_BAR_DEG := 38.0
static var BACK_TRAVEL := 0.9
static var BACK_SHARE := 0.25
## Seconds they come down by when there is no hold ahead, and once the feet are down.
static var LET_GO_OFF_BAR := 0.9
static var LET_GO_LANDED := 0.3
## Degrees an arm is out to its side half way round, and at the bar.
static var WIDE_DEG := 34.0
static var WIDE_END_DEG := 16.0
## Seconds before the catch they set off by when they have just let go of a bar.
const AHEAD_OFF_BAR := 1.3
## Seconds between looks along the flight.
const LOOK_EVERY := 0.05
## How far an elbow is turned out, against how far it is under the arm.
const ELBOW_OUT := 0.35

## How far out the hands are, 0 to 1, before easing.
var progress := 0.0
var _remaining := 0.0
var _look_in := 0.0
var _seen := false
## The bar's middle grip, and level and unit the way the body comes at it.
var _point := Vector3.ZERO
var _way := Vector3.FORWARD
## The side whose hand was in front when they set off; -1 before.
var _first := -1
var _solid := false
## Where the hands were from the shoulders on the bar just let go of, and how much of that
## they still start from, 1 to 0.
var _held: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _kept := 0.0
## Where the shoulders were as they let go.
var _left: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _drawn: Array[float] = [0.0, 0.0]

## How far round `side`'s arm is, 0 to 1.
func share(side: int) -> float:
	var apart := lerpf(STAGGER, STAGGER_OFF_BAR, _kept)
	var late := 0.0 if side == _first else apart
	var back := BACK_SHARE * _kept
	return smoothstep(0.0, 1.0, pow(clampf((progress - late - back) / maxf(1.0 - apart - back, 1e-3), 0.0, 1.0), THROW))

## On a bar: where the hands are, to go on from when they let go.
func hold(arms: DfLegRig, forward: Vector3) -> void:
	reset()
	_way = forward
	for side in 2:
		_left[side] = arms.pose.world_position(arms.legs[side].thigh)
		_held[side] = arms.pose.world_position(arms.legs[side].foot) - _left[side]
	_kept = 1.0

## Whether the hands have come off a bar and not yet down.
var off_bar: bool:
	get:
		return _kept > 0.0

## How far down by the sides hands off a bar are, 0 to 1.
var lowered: float:
	get:
		return 1.0 - smoothstep(0.0, 1.0, _kept) if off_bar else 0.0

## How much of such a hand is not the clip's.
var hand_share: float:
	get:
		return smoothstep(0.0, 0.4, _kept)

## How far the body has drawn `side`'s arm back off the bar, 0 to 1.
func drawn(side: int) -> float:
	return _drawn[side]

## Whether the arms are any of its business.
var at_work: bool:
	get:
		return progress > 0.0 or _kept > 0.0

func reset() -> void:
	_kept = 0.0
	progress = 0.0
	_first = -1
	_look_in = 0.0
	_seen = false

## `look` is asked for the hold ahead: {point, way, time, solid}, or empty;
## `solid` for one the hands stop at instead of going round.
func update(seconds: float, landed: bool, look: Callable) -> void:
	_look_in -= seconds
	_remaining -= seconds
	if _look_in <= 0.0:
		_look_in = LOOK_EVERY
		var found: Dictionary = look.call(AHEAD_OFF_BAR if _kept > 0.0 else AHEAD)
		_seen = not found.is_empty()
		if _seen:
			_point = found.point
			_way = found.way
			_solid = found.get("solid", false)
			_remaining = found.time
	if _seen:
		# The rest of the way over the rest of the time, however late it was seen.
		progress += (1.0 - progress) * clampf(seconds / maxf(_remaining + seconds, 1e-3), 0.0, 1.0)
	else:
		progress = move_toward(progress, 0.0, seconds / maxf(LET_GO, 1e-3))
		_kept = move_toward(_kept, 0.0, seconds / maxf(LET_GO_LANDED if landed else LET_GO_OFF_BAR, 1e-3))

## Bends both arms round toward the bar; per hand the way it now points, to lay the palm by.
func pose_arms(arms: DfLegRig, outside: bool) -> Array[Vector3]:
	var right := _way.cross(Vector3.UP)
	var pose := arms.pose
	if _first < 0:
		var ahead := [0.0, 0.0]
		for side in 2:
			ahead[side] = (pose.world_position(arms.legs[side].foot) - pose.world_position(arms.legs[side].thigh)).dot(_way)
		_first = 0 if ahead[0] > ahead[1] else 1
	var out: Array[Vector3] = []
	for side in 2:
		var s := share(side)
		var outward := right * (1.0 if side == 1 else -1.0)
		var arm := arms.legs[side]
		var shoulder := pose.world_position(arm.thigh)
		var elbow := pose.world_position(arm.calf)
		var from := pose.world_position(arm.foot) - shoulder
		var to := _point - shoulder
		var full := arms.length(side)
		# Both ends as turns about the shoulder: round from hanging, by way of straight
		# ahead, to overhead; and out to the side.
		var half := sin(PI * s)
		var round_from := _round(from)
		var side_from := _aside(from, outward)
		var length_from := from.length()
		var round := lerpf(round_from, _round(to), s)
		var wide := lerpf(side_from, deg_to_rad(WIDE_END_DEG), s)
		wide += (deg_to_rad(WIDE_DEG) - wide) * half * half
		var length := lerpf(length_from, full * EXTENT, s) - full * BEND * half
		var along := _toward(round, wide, outward)
		if _kept > 0.0:
			var gone := clampf(shoulder.distance_to(_left[side]) / maxf(BACK_TRAVEL, 1e-3), 0.0, 1.0)
			_drawn[side] = gone
			var back := _toward(PI + deg_to_rad(BACK_OFF_BAR_DEG), deg_to_rad(OUT_OFF_BAR_DEG), outward)
			var now := _held[side].normalized().slerp(back, 1.0 - (1.0 - gone) * (1.0 - gone))
			# Down by way of level out to the side, onto the clip's own.
			var down := lowered
			var level := (outward - _way * 0.15).normalized()
			now = now.slerp(level, down).slerp(level.slerp(from.normalized(), down), down)
			var high := maxf(_round(to), deg_to_rad(HIGH_OFF_BAR_DEG if outside else HIGH_EYE_DEG))
			along = now.slerp(_toward(high, deg_to_rad(WIDE_END_DEG), outward), s)
			length = lerpf(lerpf(_held[side].length(), from.length(), down), full * EXTENT, s) \
				- full * (BEND_OFF_BAR if outside else BEND_EYE) * half
		if _solid:
			length = lerpf(length, minf(length, to.length()), s)
		# The elbow on the arm's under side, as elbows bend: behind one that hangs, below
		# one held out, before one held up. DO NOT turn it out or up: it then leads the
		# hand at the bar, and the forearm lies across the face.
		var line := from.normalized()
		var own := (elbow - shoulder) - line * (elbow - shoulder).dot(line)
		var hung := along.cross(right) + Vector3.DOWN * 0.5 + outward * ELBOW_OUT
		arms.ways[side] = own.normalized().lerp(hung, clampf(maxf(s * 2.0, _kept * 2.0), 0.0, 1.0))
		arms.reach(side, shoulder + along * length, _way, true)
		out.append((pose.world_position(arm.foot) - pose.world_position(arm.calf)).normalized())
	return out

## The way an arm points that is `round` its shoulder (_round) and `wide` out to its side.
func _toward(round: float, wide: float, outward: Vector3) -> Vector3:
	return (_way * sin(round) + Vector3.DOWN * cos(round)) * cos(wide) + outward * sin(wide)

## How far out to its side a hand at `rel` from the shoulder is, radians.
func _aside(rel: Vector3, outward: Vector3) -> float:
	return asin(clampf(rel.dot(outward) / maxf(rel.length(), 1e-4), -1.0, 1.0))

## Back at rest: which hand goes first is asked anew.
func reset_arms() -> void:
	_first = -1

## The way an elbow bends on an arm along `along`, for a body whose right is `right`.
static func under(along: Vector3, right: Vector3) -> Vector3:
	return along.cross(right).normalized()

## How far round the shoulder a hand at `rel` from it is, radians: 0 hanging, PI / 2
## straight ahead, PI overhead, more than that up and behind. DO NOT let it come out
## negative there: a hand off a bar then goes down behind the back and all the way round.
func _round(rel: Vector3) -> float:
	var angle := atan2(rel.dot(_way), -rel.y)
	return angle + TAU if angle < -PI * 0.75 else angle

func way() -> Vector3:
	return _way
