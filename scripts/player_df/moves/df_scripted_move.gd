class_name DfScriptedMove
extends DfMove

# dfgk moves/scripted-move.ts (PKG scripted_move.gd): a move that carries the
# body along a path of its own instead of letting collision place it. While the
# path runs the world does not push the body: its ends are the caller's to
# check for room before it begins. The base of the vault, climb and grab moves
# ported later.
#
# The path is ONE quadratic Bezier of the FOOTING -- where the soles are -- from
# start to end. Its control point lies between the two ends and is raised so
# that the curve's own peak, not the control point, is at the wanted height. DO
# NOT add a second shape (a straight line, a three-part composite, an arc on top
# of a lerp): one curve with one dial is the whole design. DO NOT replace it
# with sweeps up and then across: that moves in two straight legs with a stop
# at the corner, and reads as a lift.
#
# PKG's path is of the body's centre; a height carried over from there is lower
# here by half the body.
#
# Path options for begin(): {apex_y, control_bias, ease, aside}, every key optional.
#   apex_y        world height the path's own highest point is put at. Left
#                 out, or below both ends, the path peaks at its higher end.
#                 Needed whenever both ends are level with the obstacle between.
#   control_bias  where the control point sits between the end (0) and the
#                 start (1). Toward the start the body rises first and is
#                 carried forward after; toward the end it cuts the corner, and
#                 the corner is the wall. Default 0.
#   ease          exponent of an ease-out on the PACE along the path; 1 is a
#                 steady pace. It does not change the path's shape. Default 1.
#   aside         metres the middle of the path is pushed out by, a Vector3. For
#                 a body that leaves its wall and comes back to it. Default none.

## Points the path is published as, for drawing.
const PATH_SAMPLES := 17

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _control := Vector3.ZERO
var _duration := 0.0
var _elapsed := 0.0
var _ease := 1.0
var _running := false
var _published: Array[Vector3] = []
var _peak := 0.0

## The world lets go of the body for as long as a path is running, and no longer.
func collides() -> bool:
	return not _running

## Whether a path is running.
var on_path: bool:
	get:
		return _running

## How far along the path's time the body is, 0..1.
var progress: float:
	get:
		return minf(_elapsed / _duration, 1.0) if _duration > 0.0 else 0.0

## Seconds the running path takes in all; 0 when none is running. For
## presentation to fit itself to.
var path_duration: float:
	get:
		return _duration if _running else 0.0

## The height of the path's highest point.
var peak_height: float:
	get:
		return _peak

func pose() -> DfMovePose:
	return DfMovePose.of("", 0, path_duration)

## Sets the path from footing `from` to footing `to`, taking `duration` seconds.
## Moves nothing yet.
func begin(from: Vector3, to: Vector3, duration: float, options: Dictionary = {}) -> void:
	var bias := clampf(float(options.get("control_bias", 0.0)), 0.0, 1.0)
	_from = from
	_to = to
	_duration = maxf(duration, 0.0001)
	_elapsed = 0.0
	_ease = maxf(float(options.get("ease", 1.0)), 0.05)
	_peak = maxf(maxf(from.y, to.y), float(options.get("apex_y", -INF)))
	_control = to.lerp(from, bias)
	# A quadratic Bezier only gets about halfway to its control point: with ends
	# a, b its peak is at P when the control is at P + sqrt((P-a)(P-b)). When P
	# is one of the ends this puts the control level with that end, and the
	# curve rises to it and arrives level.
	_control.y = _peak + sqrt(maxf(_peak - from.y, 0.0) * maxf(_peak - to.y, 0.0))
	_control += (options.get("aside", Vector3.ZERO) as Vector3) * 2.0
	_running = true
	_published = []
	for i in PATH_SAMPLES:
		_published.append(sample(float(i) / (PATH_SAMPLES - 1)))
	character.telemetry.path = _published

## Where the footing is at `t` in 0..1 of the path's time.
func sample(t: float) -> Vector3:
	var eased := 1.0 - pow(1.0 - t, _ease) if _ease != 1.0 else t
	var u := 1.0 - eased
	return _from * (u * u) + _control * (2.0 * u * eased) + _to * (eased * eased)

## Moves the body one tick along the path; true once it has arrived. The
## velocity is set from this tick's two samples of the path. DO NOT read it from
## the body's displacement: the tick the path begins, the body may jump to the
## path's start, and that is not speed.
func advance(dt: float) -> bool:
	var c = character
	var before := sample(progress)
	_elapsed += dt
	var feet := sample(progress)
	c.place_footing(feet)
	c.velocity = (feet - before) * (1.0 / dt)
	c.telemetry.path = _published
	if progress < 1.0:
		return false
	_running = false
	return true

func carried(motion: Transform3D) -> void:
	super.carried(motion)
	_control = motion * _control
	_from = motion * _from
	_to = motion * _to
	_peak = _peak + motion.origin.y
	for i in _published.size():
		_published[i] = motion * _published[i]

## Drops the path part-way: the world takes the body back where it is.
func abandon_path() -> void:
	_running = false

## A subclass that overrides exit() calls this one too.
func exit(_to_name: StringName) -> void:
	_running = false
