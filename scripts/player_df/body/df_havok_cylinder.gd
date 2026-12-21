class_name DfHavokCylinder
extends ConvexPolygonShape3D

# The upright cylinder as Havok builds it, for Jolt. dfgk's PhysicsShapeCylinder
# (the body, and every static pillar collided as PhysicsShapeType.CYLINDER) is
# not round in Havok: it is a 16-sided prism whose core has its corners on a
# circle of radius - 0.015, rounded all over by that 0.015 convex radius, with a
# flat top and bottom. Measured in dfgk headless by sweeping it at plates turned
# about Y and tilted: its reach matches that model to 1e-5 m in every direction,
# and is 7.4 mm short of the radius midway between corners (11.25 degrees).
#
# One corner sits on the shape's local +X (so another on +Z). The facets turn
# with the collision object's transform: a pillar turned about Y carries them
# round with it, and the body, whose queries are made with identity rotation,
# keeps them world-fixed whatever its yaw. DO NOT turn the body's query shape
# with its facing.
#
# Jolt keeps a convex hull's outer faces and rounds it by its margin, so the
# hull handed to Jolt is the core grown by the convex radius along each face.
# Jolt caps that margin at collision_margin_fraction of the hull's shortest
# half-extent, as it does a box's: a cylinder less than about 0.375 m across
# or tall is rounded less than Havok's, its faces and caps still where Havok
# has them.

const SIDES := 16

var radius: float
var height: float

func _init(p_radius: float = 0.5, p_height: float = 1.0) -> void:
	radius = p_radius
	height = p_height
	margin = DfShapeSweeper.HAVOK_CONVEX_RADIUS
	points = prism_points(radius, height)

## A static collider of this shape for a level: a plain ConvexPolygonShape3D,
## so a saved scene carries only its points and margin.
static func collider(p_radius: float, p_height: float) -> ConvexPolygonShape3D:
	var out := ConvexPolygonShape3D.new()
	out.points = prism_points(p_radius, p_height)
	out.margin = DfShapeSweeper.HAVOK_CONVEX_RADIUS
	return out

## The hull points of Havok's cylinder of `radius` and `height`, centred on the
## origin, for a ConvexPolygonShape3D whose margin is the convex radius.
static func prism_points(p_radius: float, p_height: float) -> PackedVector3Array:
	var outer := _outer_radius(p_radius)
	var out := PackedVector3Array()
	for k in SIDES:
		var a := k * TAU / SIDES
		out.append(Vector3(outer * cos(a), p_height * 0.5, outer * sin(a)))
		out.append(Vector3(outer * cos(a), -p_height * 0.5, outer * sin(a)))
	return out

## The rounding Jolt gives this hull: its margin, capped at the project's
## collision_margin_fraction of the shortest half-extent of its points.
func effective_margin() -> float:
	var fraction: float = ProjectSettings.get_setting("physics/jolt_physics_3d/collisions/collision_margin_fraction", 0.08)
	return minf(margin, fraction * minf(_outer_radius(radius), height * 0.5))

## How far the shape, centred at the origin and unrotated, reaches along the
## unit direction `u`: Jolt's core (the hull with every face moved in by the
## rounding) plus the rounding.
func support(u: Vector3) -> float:
	var m := effective_margin()
	var half_angle := PI / SIDES
	var core := (_outer_radius(radius) * cos(half_angle) - m) / cos(half_angle)
	var horizontal := sqrt(u.x * u.x + u.z * u.z)
	var reach := 0.0
	if horizontal > 0.0:
		# Angle to the nearest corner; corners every 2 * half_angle from +X.
		var off := fposmod(atan2(u.z, u.x), 2.0 * half_angle)
		reach = core * cos(minf(off, 2.0 * half_angle - off)) * horizontal
	return reach + (height * 0.5 - m) * absf(u.y) + m

## Corner radius of the hull handed to Jolt: the core's faces grown by the
## convex radius.
static func _outer_radius(p_radius: float) -> float:
	var half_angle := PI / SIDES
	var convex := DfShapeSweeper.HAVOK_CONVEX_RADIUS
	return ((p_radius - convex) * cos(half_angle) + convex) / cos(half_angle)
