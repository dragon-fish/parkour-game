class_name DfShapeSweeper
extends RefCounted

# dfgk packages/core/src/physics/sweep.ts: the geometric queries everything
# above is built on -- sweep a shape, cast a ray, measure penetration -- on
# Godot's Jolt instead of Havok. Shapes are queried with identity rotation: a
# body's collision never turns with its facing.
#
# WHAT JOLT GIVES AND WHAT dfgk NEEDS, and how the gap is closed here:
#
# - cast_motion() answers only [safe, unsafe] fractions, found by a binary
#   search to about a millimetre, with no normal, point or body. dfgk's sweep
#   reports the exact time of impact; the body backs off a 4 mm skin from it
#   and rebuilds its velocity from the distance it really moved, so a
#   millimetre of slack is 0.06 m/s of speed on every contact tick. The body
#   met is therefore found with get_rest_info() at the unsafe placement
#   (overlapping by at most the search's slack), its contact read again at the
#   safe placement, where the two are apart and the normal is the one at the
#   time of impact (_closest_to()), and the time refined from there: the gap
#   along the contact normal, between the body's surface plane and this
#   shape's support plane, divided by how squarely the motion closes it. Exact
#   for flat contacts, which is every face of a box level. DO NOT use the safe
#   fraction as the time of impact, and DO NOT take the normal from the
#   overlapping placement.
# - cast_motion() ignores whatever the shape starts inside, moving into it or
#   not. Havok hits it at time 0 when the motion goes INTO it and ignores it
#   otherwise; sweep() asks for an initial overlap first to keep that.
# - Jolt has no per-body proximity query. proximity() collects bodies one at a
#   time with get_rest_info(), excluding each one found, and measures each from
#   its contact the same way the time of impact is refined.
# - Rays are cast with hit_from_inside and hit_back_faces off, which is
#   Havok's behaviour: a ray started inside a body sees nothing of it, neither
#   where it starts nor on the way out. One difference stays: Havok reports a
#   ray started exactly ON a surface and going into it as a hit at distance 0;
#   Jolt misses it.
#
# ROUNDED EDGES ARE HAVOK'S, AND KEPT. Havok gives every box and cylinder a
# convex radius of about 1.5 cm: the outer size is the one asked for, and the
# edges and the base's rim are rounded by it (measured in dfgk: a sphere swept
# at a box's corner, and into a cylinder's rim). Where a base comes down on an
# edge, that rounding decides how far it sinks and which way the contact normal
# leans, and DfKinematicBody's standing test reads both. Jolt rounds a convex
# shape by its margin the same way, so every query shape is built with
# shape_margin(). DO NOT build one with margin 0 to make the body "really" flat:
# dfgk's body is not, and its edges then read differently.
#
# Havok's cylinder is not round but a 16-sided prism (DfHavokCylinder). A query
# cylinder is built as that; a CylinderShape3D here meets turned faces and
# pillars a few millimetres early.

class Hit:
	extends RefCounted
	var hit := false
	## Fraction of the way along the sweep at which contact is made; 1 when
	## nothing is hit.
	var time := 1.0
	## Surface normal of what was hit, pointing back at the swept shape.
	var normal := Vector3.ZERO
	## Contact point on what was hit, world space.
	var point := Vector3.ZERO
	## The collision object hit; surface tags are read off it.
	var body: Object = null

	func copy() -> Hit:
		var out := Hit.new()
		out.hit = hit
		out.time = time
		out.normal = normal
		out.point = point
		out.body = body
		return out

class Contact:
	extends RefCounted
	## Signed: negative when penetrating.
	var distance := 0.0
	## Pointing from the body met toward the shape.
	var normal := Vector3.ZERO
	var point := Vector3.ZERO
	var body: Object = null

## How much of the measured penetration one recovery iteration takes back.
const RECOVERY_AMOUNT := 0.5
const RECOVERY_ITERATIONS := 4
## The most bodies proximity() collects around one placement.
const PROXIMITY_LIMIT := 16
## A start this far inside something counts as overlapping it for sweep()'s
## time-0 rule. Jolt's own collision tolerance is about this.
const OVERLAP_EPSILON := 1e-5
## Reach beyond cast_motion()'s own slack at which _closest_to() still finds the
## body met, metres.
const CLOSEST_SLACK := 0.002

## _opposing(): how squarely a surface must face the motion to be what stopped
## it, how far off one that does not the shape is drawn, and how many are.
const OPPOSING_MIN := 0.02
const OPPOSING_NUDGE := 0.004
const OPPOSING_TRIES := 3
## Cosine within which two normals read off one body are the same surface's.
const SAME_SURFACE := 0.8
## Contacts overlaps() reads of what the shape is in, and how deep a contact
## other than the nearest must be to count, metres.
const OVERLAP_CONTACTS := 32
const OVERLAP_DEPTH := 0.01

## Collision objects never reported (the character's own body).
var exclude: Array[RID] = []
## Layers the queries see.
var collision_mask := 1

var _world: World3D
var _shape_params := {}
var _ray := PhysicsRayQueryParameters3D.new()

func _init(world: World3D) -> void:
	_world = world
	_ray.hit_from_inside = false
	_ray.hit_back_faces = false

static func no_hit() -> Hit:
	return Hit.new()

## Havok's convex radius for boxes and cylinders, metres. See the header.
const HAVOK_CONVEX_RADIUS := 0.015

## Margin a query shape must be built with. See the header.
static func shape_margin() -> float:
	return HAVOK_CONVEX_RADIUS

## The rounding Jolt actually gives `shape`: its margin, capped at the project's
## collision_margin_fraction of its shortest half-extent.
static func effective_margin(shape: Shape3D) -> float:
	if shape is DfHavokCylinder:
		return (shape as DfHavokCylinder).effective_margin()
	var fraction: float = ProjectSettings.get_setting("physics/jolt_physics_3d/collisions/collision_margin_fraction", 0.08)
	if shape is CylinderShape3D:
		var cylinder := shape as CylinderShape3D
		return minf(cylinder.margin, fraction * minf(cylinder.radius, cylinder.height * 0.5))
	if shape is BoxShape3D:
		var half := (shape as BoxShape3D).size * 0.5
		return minf(shape.margin, fraction * minf(half.x, minf(half.y, half.z)))
	return 0.0

## Moves `shape` from `from` by `delta` and reports the first thing it meets.
## A shape that starts out touching or inside something it is moving INTO hits
## at time 0; moving along or away from it does not hit.
func sweep(shape: Shape3D, from: Vector3, delta: Vector3) -> Hit:
	if delta.length_squared() == 0.0:
		return no_hit()
	var space := _world.direct_space_state
	var params := _params(shape, from, 0.0)
	var start := space.get_rest_info(params)
	if not start.is_empty():
		var contact := _contact(shape, from, start)
		if contact.distance < -OVERLAP_EPSILON and delta.dot(contact.normal) < 0.0:
			var at_start := Hit.new()
			at_start.hit = true
			at_start.time = 0.0
			at_start.normal = contact.normal
			at_start.point = contact.point
			at_start.body = contact.body
			return at_start
		# A hair inside a wall it moves along or away from. The cast ignores all
		# of a body it starts in, floor and roof included when they are one mesh,
		# so it is made from just outside. DO NOT cast from inside: the shape
		# falls through the floor of the duct whose side it brushes.
		if contact.distance < 0.0:
			from += contact.normal * (OVERLAP_EPSILON * 10.0 - contact.distance)
			params.transform.origin = from
	params.motion = delta
	var fractions := space.cast_motion(params)
	params.motion = Vector3.ZERO
	var safe: float = fractions[0]
	var unsafe: float = fractions[1]
	if safe >= 1.0 and unsafe >= 1.0:
		return no_hit()
	params.transform.origin = from + delta * unsafe
	var info := space.get_rest_info(params)
	if info.is_empty():
		params.margin = 0.002
		info = space.get_rest_info(params)
		params.margin = 0.0
	if info.is_empty():
		return no_hit()
	info = _opposing(params, info, delta)
	info = _closest_to(params, info, from + delta * safe, (unsafe - safe) * delta.length())
	var out := Hit.new()
	out.hit = true
	out.normal = info["normal"]
	out.point = info["point"]
	out.body = instance_from_id(info["collider_id"])
	var length := delta.length()
	var approach := -(delta / length).dot(out.normal)
	out.time = unsafe
	if approach > 1e-3:
		var gap := _gap(shape, from + delta * safe, out.normal, out.point)
		if gap >= 0.0:
			out.time = clampf(safe + gap / approach / length, safe, unsafe)
	return out

## `info`, or when what it names is not in the way of `delta` (a wall the shape
## slides along), the contact that is. One body can be floor, walls and roof at
## once, as a duct is, and Jolt names one contact of it, the wall as readily as
## the floor the sweep came down on. Read again with the shape drawn a little off
## each surface named that is not in the way.
func _opposing(params: PhysicsShapeQueryParameters3D, info: Dictionary, delta: Vector3) -> Dictionary:
	var space := _world.direct_space_state
	var at := params.transform.origin
	var way := delta.normalized()
	var found := info
	for i in OPPOSING_TRIES:
		if way.dot(found["normal"]) < -OPPOSING_MIN:
			break
		params.transform.origin += (found["normal"] as Vector3) * OPPOSING_NUDGE
		found = space.get_rest_info(params)
		if found.is_empty():
			break
	params.transform.origin = at
	return info if found.is_empty() or way.dot(found["normal"]) >= -OPPOSING_MIN else found

## The contact with the body `info` met, read at the safe placement `at`, which
## stops `slack` short of it: there the two are apart and the contact is their
## closest points, whose normal is the one at the time of impact. Where `info`
## was read, overlapping, Jolt answers the shortest way out instead, which for
## a corner met by a corner (a faceted body round a faceted pillar) leans
## several degrees off it. Bodies nearer than the one met are skipped, as
## proximity() does. `info` is returned when the body is not found.
func _closest_to(params: PhysicsShapeQueryParameters3D, info: Dictionary, at: Vector3, slack: float) -> Dictionary:
	var target: RID = info["rid"]
	var space := _world.direct_space_state
	params.transform.origin = at
	params.margin = slack + CLOSEST_SLACK
	var skip: Array[RID] = exclude.duplicate()
	var out := info
	for i in PROXIMITY_LIMIT:
		params.exclude = skip
		var near := space.get_rest_info(params)
		if near.is_empty():
			break
		if near["rid"] == target:
			# Nearest on the same body, but of another surface of it: a wall
			# hugged is nearer than the floor being come down on.
			if (near["normal"] as Vector3).dot(info["normal"]) > SAME_SURFACE:
				out = near
			break
		skip.append(near["rid"])
	params.exclude = exclude
	params.margin = 0.0
	return out

## The first surface a ray from `from` to `to` meets.
func raycast(from: Vector3, to: Vector3) -> Hit:
	var length := from.distance_to(to)
	if length == 0.0:
		return no_hit()
	_ray.from = from
	_ray.to = to
	_ray.collision_mask = collision_mask
	_ray.exclude = exclude
	var found := _world.direct_space_state.intersect_ray(_ray)
	if found.is_empty():
		return no_hit()
	var out := Hit.new()
	out.hit = true
	out.point = found["position"]
	out.normal = found["normal"]
	out.body = found["collider"]
	out.time = from.distance_to(out.point) / length
	return out

## Whether `shape` placed at `position` is inside anything. Touching is clear.
func overlaps(shape: Shape3D, position: Vector3) -> bool:
	for contact in proximity(shape, position, 0.0):
		if contact.distance < 0.0:
			return true
	# proximity() reads one contact of each body, and one body can be floor and
	# roof at once: every contact pair is asked for its depth too. DO NOT leave
	# this out: a body then stands up through the roof of a duct.
	var pairs := _world.direct_space_state.collide_shape(_params(shape, position, 0.0), OVERLAP_CONTACTS)
	for i in range(0, pairs.size() - 1, 2):
		if pairs[i].distance_to(pairs[i + 1]) > OVERLAP_DEPTH:
			return true
	return false

## The displacement that takes `shape` at `position` out of everything it is
## inside of, leaving `margin` of clearance; zero when it is already clear.
func depenetration(shape: Shape3D, position: Vector3, margin: float = 0.0) -> Vector3:
	var total := Vector3.ZERO
	var at := position
	for i in RECOVERY_ITERATIONS:
		var step := Vector3.ZERO
		for contact in proximity(shape, at, margin):
			# What this iteration has already recovered counts against the rest.
			var depth := margin - contact.distance - contact.normal.dot(step)
			if depth > 0.0:
				step += contact.normal * (depth * RECOVERY_AMOUNT)
		if step.length_squared() < 1e-12:
			break
		total += step
		at += step
	return total

## Every body within `max_distance` of the shape, one contact each; distance
## is negative when penetrating.
func proximity(shape: Shape3D, position: Vector3, max_distance: float) -> Array[Contact]:
	var out: Array[Contact] = []
	var space := _world.direct_space_state
	var params := _params(shape, position, max_distance)
	var skip: Array[RID] = exclude.duplicate()
	for i in PROXIMITY_LIMIT:
		params.exclude = skip
		var info := space.get_rest_info(params)
		if info.is_empty():
			break
		var contact := _contact(shape, position, info)
		if contact.distance <= max_distance:
			out.append(contact)
		skip.append(info["rid"])
	params.exclude = exclude
	return out

func _contact(shape: Shape3D, position: Vector3, info: Dictionary) -> Contact:
	var contact := Contact.new()
	contact.normal = info["normal"]
	contact.point = info["point"]
	contact.body = instance_from_id(info["collider_id"])
	contact.distance = _gap(shape, position, contact.normal, contact.point)
	return contact

## How far `shape` at `position` is from the plane through `point` with
## `normal` (the surface met, pointing toward the shape): positive clear of
## it, negative into it.
static func _gap(shape: Shape3D, position: Vector3, normal: Vector3, point: Vector3) -> float:
	return (position.dot(normal) - support(shape, -normal)) - point.dot(normal)

## How far `shape`, centred at the origin and unrotated, reaches along the unit
## direction `u`: its core's reach plus the rounding (effective_margin()).
static func support(shape: Shape3D, u: Vector3) -> float:
	if shape is DfHavokCylinder:
		return (shape as DfHavokCylinder).support(u)
	var m := effective_margin(shape)
	if shape is CylinderShape3D:
		var cylinder := shape as CylinderShape3D
		return (cylinder.radius - m) * sqrt(u.x * u.x + u.z * u.z) + (cylinder.height * 0.5 - m) * absf(u.y) + m
	if shape is BoxShape3D:
		var half := (shape as BoxShape3D).size * 0.5 - Vector3(m, m, m)
		return half.x * absf(u.x) + half.y * absf(u.y) + half.z * absf(u.z) + m
	if shape is SphereShape3D:
		return (shape as SphereShape3D).radius
	push_error("DfShapeSweeper: no support function for %s" % shape.get_class())
	return 0.0

func _params(shape: Shape3D, position: Vector3, margin: float) -> PhysicsShapeQueryParameters3D:
	var params: PhysicsShapeQueryParameters3D = _shape_params.get(shape)
	if params == null:
		params = PhysicsShapeQueryParameters3D.new()
		params.shape = shape
		_shape_params[shape] = params
	params.transform = Transform3D(Basis.IDENTITY, position)
	params.motion = Vector3.ZERO
	params.margin = margin
	params.collision_mask = collision_mask
	params.exclude = exclude
	return params

## Forgets the query parameters kept for `shape`; call when a shape is dropped.
func forget(shape: Shape3D) -> void:
	_shape_params.erase(shape)
