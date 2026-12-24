class_name DfLinePath
extends RefCounted

# dfgk mods/lines/path.ts: an authored interest line as a polyline the line
# moves travel along by arc length.
#
# THE RECORD is dfgk's InterestLine, kept as a Dictionary with dfgk's own field
# names (the shape DfLevelData documents): kind, points, and optionally front,
# reach, spacing, wallDistance, narrowSpace, and followsFloor, corridor and drop,
# which are this project's own (see below). World metres. Ladders run bottom
# to top and cables run in travel order. Walking lines (balance, ledge) are at
# sole height, hanging lines (swing, zipline) at hand height. `front` is
# horizontal and points out from a wall. A swing accepts both sides of its bar.
# Points and front may be Vector3 or [x, y, z] arrays (the parity harness's
# JSON).
#
# Segment offsets are arc lengths, so speed does not depend on point density.

## One straight run of the line.
class Segment:
	var start := Vector3.ZERO
	var tangent := Vector3.ZERO
	var length := 0.0
	var offset := 0.0

## A point on the line and the line's direction there.
class Sample:
	var position := Vector3.ZERO
	var tangent := Vector3.ZERO

## dfgk lineReach's per-kind default, metres.
const DEFAULT_REACH := {ladder = 0.65, balance = 0.52, swing = 1.0, ledge = 0.52, zipline = 1.15}

## The record this path was built from; held, not copied, so a reread of the
## same level keeps the path (and its cooldown).
var line: Dictionary
var segments: Array[Segment] = []
var front := Vector3.ZERO
var reach := 0.0
var length := 0.0
## Where the middle of a body may be and still catch this cable: metres to either
## side of it, below it and above it. Zero: by `reach` from the hands. See
## DfLevelLines.CABLE_CORRIDOR.
var corridor := Vector3.ZERO
## The same as the original drew it, in place of `corridor`: convex hulls, each an
## array of outward planes in world space. Empty for a line that brings none.
var hulls: Array = []
## How far under this ladder's foot the middle of a body may be and still catch
## it, metres; no limit but `reach` for one that says nothing.
var drop := INF
## The telemetry tick before which the line takes no one: armed when a line
## move lets go of it.
var ready_at := 0
## False when the record is malformed; push_error has said why.
var valid := true

## dfgk lineReach: the record's own reach, or its kind's.
static func line_reach(record: Dictionary) -> float:
	if record.has("reach"):
		return float(record["reach"])
	return float(DEFAULT_REACH.get(String(record.get("kind", "")), 0.0))

## Horizontal and unit; zero stays zero.
static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()

## The character's yaw convention: 0 faces -Z.
static func yaw_of(v: Vector3) -> float:
	return atan2(-v.x, -v.z)

## Horizontal, a quarter turn clockwise seen from above: the right of a body
## facing `v`.
static func right_of(v: Vector3) -> Vector3:
	return Vector3(-v.z, 0.0, v.x).normalized()

## How far apart two points are, seen from above.
static func planar_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

static func vec(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

func _init(record: Dictionary) -> void:
	line = record
	var kind := String(record.get("kind", ""))
	front = flat(vec(record["front"]) if record.has("front") else Vector3(0.0, 0.0, 1.0))
	reach = line_reach(record)
	corridor = record.get("corridor", Vector3.ZERO)
	hulls = record.get("hulls", [])
	drop = float(record.get("drop", INF))
	var points: Array = record.get("points", [])
	if points.size() < 2 or front.length_squared() == 0.0 or not (reach > 0.0):
		_invalid("Invalid %s interest line" % kind)
		return
	if record.get("narrowSpace", false) and kind != "ledge":
		_invalid("Only ledges support narrowSpace")
		return
	if record.has("spacing") and (not is_finite(float(record["spacing"])) or float(record["spacing"]) <= 0.0):
		_invalid("Invalid ladder spacing")
		return
	var offset := 0.0
	var start := vec(points[0])
	for i in range(1, points.size()):
		var end := vec(points[i])
		var delta := end - start
		var segment_length := delta.length()
		if not is_finite(segment_length) or segment_length < 1e-6:
			_invalid("Invalid %s segment" % kind)
			return
		if delta.y <= 0.0 if kind == "ladder" else Vector2(delta.x, delta.z).length() < 1e-6:
			_invalid("Invalid %s direction" % kind)
			return
		var s := Segment.new()
		s.start = start
		s.tangent = delta / segment_length
		s.length = segment_length
		s.offset = offset
		segments.append(s)
		offset += segment_length
		start = end
	length = offset

func _invalid(message: String) -> void:
	push_error(message)
	valid = false

## The point `offset` metres along the line, clamped to its ends.
func at(offset: float) -> Sample:
	var s: Segment = segments[segments.size() - 1]
	for candidate in segments:
		if offset < candidate.offset + candidate.length:
			s = candidate
			break
	var out := Sample.new()
	out.position = s.start + s.tangent * minf(maxf(0.0, offset - s.offset), s.length)
	out.tangent = s.tangent
	return out

## The arc length of the point on the line nearest `point`.
func nearest(point: Vector3) -> float:
	var best := INF
	var offset := 0.0
	for s in segments:
		var delta := point - s.start
		var along := minf(s.length, maxf(0.0, delta.dot(s.tangent)))
		var distance := (delta - s.tangent * along).length_squared()
		if distance < best:
			best = distance
			offset = s.offset + along
	return offset

## Metres a ladder's front stands out from its line. As ME's stand on theirs, a
## pipe centred on it and a ladder's uprights just out from it, and as much
## further as the line says.
var depth: float:
	get:
		return (0.08 if pipe else 0.03) + float(line.get("modelOut", 0.0))

## A ladder that is one pipe up a wall.
var pipe: bool:
	get:
		return bool(line.get("pipe", false))

var spacing: float:
	get:
		return float(line.get("spacing", 0.3))

var narrow_space: bool:
	get:
		return bool(line.get("narrowSpace", false))

## Whether a walking line is only roughly where it is walked: the feet take their
## height from the floor under it, and a ledge's body is thin all along it, since
## the line may run nearer its wall than the body is wide. The lines of the ME
## levels are such; dfgk's own lie exactly on their floor, clear of the wall.
var follows_floor: bool:
	get:
		return bool(line.get("followsFloor", false))

var wall_distance: float:
	get:
		return float(line.get("wallDistance", 0.55))
