class_name DfProbeRig
extends RefCounted

# dfgk packages/parkour/src/perception/probe-rig.ts: the frame and the casts
# every detection query is written against -- where the feet are, which way is
# ahead, a ray, a swept sphere, and a record of what was cast so it can be
# drawn. It holds NO queries. Each query lives in its own file beside this one.
#
# Heights given to the rig are ABOVE THE FEET, and the feet are the character's
# footing: the floor under it when it stands. Points it returns are world
# points. DO NOT measure from the body's centre or from the shape's base: the
# shape rides a gap above the floor and changes height.
#
# What a cast sees (DfShapeSweeper matches Havok here):
# - A ray or swept shape that STARTS INSIDE a static body does not hit that
#   body at all, neither where it starts nor on the way out. It goes on to hit
#   whatever lies beyond. To tell a start that is buried, ask buried().
# - The character's own collision object is excluded from every cast.

## PKG MIN_HEIGHT_EPSILON: heights closer than this are the same height, metres.
const MIN_HEIGHT_EPSILON := 0.02
## PKG MAX_WALL_NORMAL_Y: a face leaning less than this off vertical (|normal.y|)
## is a wall.
const MAX_WALL_NORMAL_Y := 0.3
## PKG SURFACE_ORIGIN_MARGIN: how far above the highest reachable top a downward
## surface ray starts, metres.
const SURFACE_ORIGIN_MARGIN := 0.3
## PKG CEILING_PROBE_INSET: how far out from a face the ray looking for a slab
## over it starts, metres.
const CEILING_PROBE_INSET := 0.05
## PKG CEILING_CLEARANCE: how far under a found slab a downward surface ray
## starts, metres.
const CEILING_CLEARANCE := 0.02
## PKG SURFACE_UNDERSHOOT: how far below the feet a downward surface ray
## reaches, metres.
const SURFACE_UNDERSHOOT := 0.1
## PKG CLEARANCE_LIFT: how far off a surface a body is held when asking whether
## it fits there, metres.
const CLEARANCE_LIFT := 0.03
## How many no_interaction bodies one ray looks through.
const INERT_PASS_LIMIT := 8
const BURIED_RADIUS := 0.01

class ProbeHit:
	extends RefCounted
	## Where the cast met the surface. For a sphere, the contact point, not its centre.
	var point := Vector3.ZERO
	## The surface's normal, pointing back at the cast.
	var normal := Vector3.ZERO
	## What was hit; level-authored tags are read off this.
	var body: Object = null
	## How far along the cast the contact came, metres.
	var distance := 0.0
	## For a sphere: where its centre was at contact. For a ray, `point`.
	var centre := Vector3.ZERO

## One cast as it was made, for drawing: {from, to, hit (Vector3 or null), radius}.
## A query's trace: {tick, casts: Array}.

var _character  # DfCharacter; untyped, see DfMove.character
var _spheres := {}
var _trace: Dictionary = {}

func _init(character) -> void:
	_character = character

# --- the frame -----------------------------------------------------------------

## The footing: on the body's axis, at the floor it stands on (or the gap below
## its base, in the air).
var feet: Vector3:
	get:
		return _character.footing

## Horizontal unit vector the body faces. PKG's rays point along this.
var forward: Vector3:
	get:
		return _character.forward

## Horizontal unit vector to the body's right. A wall there has side +1; to the
## left, -1.
var right: Vector3:
	get:
		return _character.right

## The body's radius (half the box's side). Radius-derived distances read this;
## DO NOT write 0.4.
var radius: float:
	get:
		return _character.body.shape_half_width

## PKG pawn.walkable_floor_z: a surface at least this upright (normal.y) is a floor.
var walkable_floor_y: float:
	get:
		return _character.body.walkable_floor_y

## PKG pawn.max_step_height: nothing this low is an obstacle.
var max_step_height: float:
	get:
		return _character.body.max_step_height

## A point `height` above the feet, `ahead` along the facing and `side` to the
## right of the axis.
func at(height: float, ahead: float = 0.0, side: float = 0.0) -> Vector3:
	var p: Vector3 = feet
	p.y += height
	if ahead != 0.0:
		p += forward * ahead
	if side != 0.0:
		p += right * side
	return p

## Whether `normal` is a wall's: near enough vertical.
func is_wall(normal: Vector3) -> bool:
	return absf(normal.y) < MAX_WALL_NORMAL_Y

## Whether `normal` is a floor's: upright enough to stand on.
func is_walkable(normal: Vector3) -> bool:
	return normal.y >= walkable_floor_y

## Horizontal distance from the body's axis to `point`.
func axis_distance(point: Vector3) -> float:
	var here: Vector3 = _character.body.position
	return Vector2(point.x - here.x, point.z - here.z).length()

## PKG: the angle between a horizontal `heading` and a wall met along it,
## radians: 0 head-on, PI/2 running alongside.
func incidence(heading: Vector3, normal: Vector3) -> float:
	var flat := sqrt(normal.x * normal.x + normal.z * normal.z)
	if flat < 1e-6:
		return 0.0
	var into := -(heading.x * normal.x + heading.z * normal.z) / flat
	return acos(clampf(into, -1.0, 1.0))

# --- casts ---------------------------------------------------------------------

## Starts the record of what the query `name` casts: every cast from here to the
## next begin() is kept under that name, replacing what it cast last time. Call
## it first thing in a query.
func begin(name: String) -> void:
	_trace = {tick = _character.telemetry.tick, casts = []}
	_character.telemetry.probes[name] = _trace

func _record(from: Vector3, to: Vector3, hit: Variant, radius_value: float) -> void:
	if not _trace.is_empty():
		_trace.casts.append({from = from, to = to, hit = hit, radius = radius_value})

## How high over `at_feet` the first thing overhead is, looked for from the middle
## of a standing body up to `reach`; INF for none.
func overhead(at_feet: Vector3, reach: float) -> float:
	var middle: float = _character.standing_height * 0.5
	if reach <= middle:
		return INF
	var hit := ray(at_feet + Vector3.UP * middle, at_feet + Vector3.UP * reach)
	return hit.point.y - at_feet.y if hit != null else INF

## The first surface between `from` and `to`, or null. What may only be stood on
## (no_interaction) is looked through, unless `footing` asks what holds the body up.
## DO NOT take one for the end of the ray: an air wall standing on a ledge then
## hides the ledge.
func ray(from: Vector3, to: Vector3, footing := false) -> ProbeHit:
	var sweeper: DfShapeSweeper = _character.body.sweeper
	var hit: DfShapeSweeper.Hit = sweeper.raycast(from, to)
	if not footing and hit.hit and DfSurfaces.has_tag(hit.body, DfSurfaces.NO_INTERACTION):
		var kept := sweeper.exclude
		sweeper.exclude = kept.duplicate()
		for i in INERT_PASS_LIMIT:
			sweeper.exclude.append((hit.body as CollisionObject3D).get_rid())
			hit = sweeper.raycast(from, to)
			if not hit.hit or not DfSurfaces.has_tag(hit.body, DfSurfaces.NO_INTERACTION):
				break
		sweeper.exclude = kept
	_record(from, to, hit.point if hit.hit else null, 0.0)
	if not hit.hit or (not footing and DfSurfaces.has_tag(hit.body, DfSurfaces.NO_INTERACTION)):
		return null
	var out := ProbeHit.new()
	out.point = hit.point
	out.normal = hit.normal
	out.body = hit.body
	out.distance = hit.time * from.distance_to(to)
	out.centre = hit.point
	return out

## A ray from the body's axis, `height` above the feet, `reach` along
## `direction` (the facing when null).
func ray_ahead(height: float, reach: float, direction: Variant = null) -> ProbeHit:
	var along: Vector3 = forward if direction == null else direction
	var from := at(height)
	return ray(from, from + along * reach)

## A ray straight down from `from` for `depth`.
func ray_down(from: Vector3, depth: float) -> ProbeHit:
	return ray(from, Vector3(from.x, from.y - depth, from.z))

## A sphere of `radius` swept from `from` to `to`: the first surface it
## touches, or null. `footing` as in ray().
func sphere_cast(radius_value: float, from: Vector3, to: Vector3, footing := false) -> ProbeHit:
	var delta := to - from
	var hit: DfShapeSweeper.Hit = _character.body.sweeper.sweep(_sphere(radius_value), from, delta)
	var centre := from + delta * hit.time
	_record(from, to, centre if hit.hit else null, radius_value)
	if not hit.hit or (not footing and DfSurfaces.has_tag(hit.body, DfSurfaces.NO_INTERACTION)):
		return null
	var out := ProbeHit.new()
	out.point = hit.point
	out.normal = hit.normal
	out.body = hit.body
	out.distance = hit.time * delta.length()
	out.centre = centre
	return out

## Whether a sphere of `radius` at `centre` is inside anything. Touching is not inside.
func sphere_overlaps(radius_value: float, centre: Vector3) -> bool:
	return _character.body.sweeper.overlaps(_sphere(radius_value), centre)

## Whether `point` is inside solid geometry. A cast that starts there sees
## straight through what it is in, so a query whose origin may be buried asks
## this first. Not inside a no_interaction body: ray() looks through those.
func buried(point: Vector3) -> bool:
	if not sphere_overlaps(BURIED_RADIUS, point):
		return false
	var sweeper: DfShapeSweeper = _character.body.sweeper
	var kept := sweeper.exclude
	var others: Array[RID] = kept.duplicate()
	for contact in sweeper.proximity(_sphere(BURIED_RADIUS), point, 0.0):
		if DfSurfaces.has_tag(contact.body, DfSurfaces.NO_INTERACTION):
			others.append((contact.body as CollisionObject3D).get_rid())
	if others.size() == kept.size():
		return true
	sweeper.exclude = others
	var inside := sphere_overlaps(BURIED_RADIUS, point)
	sweeper.exclude = kept
	return inside

func _sphere(radius_value: float) -> SphereShape3D:
	var shape: SphereShape3D = _spheres.get(radius_value)
	if shape == null:
		shape = SphereShape3D.new()
		shape.radius = radius_value
		shape.margin = DfShapeSweeper.shape_margin()
		_spheres[radius_value] = shape
	return shape
