class_name DfHazardSide
extends RefCounted

# Which way is out of a hazard volume, from where the body touched it: square off
# the face of a fence, whatever way the body was going or looking.

## The horizontal direction from the nearest of `volume`'s shapes to `at`, unit
## length; zero when `at` is over or inside it, or `volume` is no volume.
static func away_from(volume: Object, at: Vector3) -> Vector3:
	var here := Vector2(at.x, at.z)
	var nearest := INF
	var out := Vector2.ZERO
	if not volume is Area3D:
		return Vector3.ZERO
	for child: Node in volume.get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.disabled or collision.shape == null:
			continue
		var flat := PackedVector2Array()
		for point in _points(collision.shape):
			var world := collision.global_transform * point
			flat.append(Vector2(world.x, world.z))
		var outline := Geometry2D.convex_hull(flat)
		if outline.size() > 3 and Geometry2D.is_point_in_polygon(here, outline):
			return Vector3.ZERO
		for i in range(outline.size() - 1):
			var off := here - Geometry2D.get_closest_point_to_segment(here, outline[i], outline[i + 1])
			if off.length() < nearest:
				nearest = off.length()
				out = off
	return Vector3(out.x, 0.0, out.y).normalized()

static func _points(shape: Shape3D) -> PackedVector3Array:
	return (shape as ConvexPolygonShape3D).points if shape is ConvexPolygonShape3D else shape.get_debug_mesh().get_faces()
