class_name DfWallAheadQuery
extends RefCounted

# dfgk perception/wall-ahead-query.ts (PKG wall_ahead_query()): a wall directly
# in front, and whether it is tall enough to kick up.
#
# Two rays from the body's axis along `direction` (the facing when null),
# `reach` long: one at `chest_height` above the feet that must meet a wall, one
# at `min_wall_height` that decides `tall_enough`. `heading` (a horizontal unit
# vector, the way the body is going) is read only for `incidence`; the rays do
# not follow it.

class WallAhead:
	extends RefCounted
	## Where the chest ray met the face, world space.
	var point := Vector3.ZERO
	## The face's normal, pointing back at the body.
	var normal := Vector3.ZERO
	## Horizontal distance from the body's axis to `point`, metres.
	var distance := 0.0
	## PKG: angle between `heading` and the face, radians: 0 head-on, PI/2 alongside.
	var incidence := 0.0
	## PKG: the face is still there at `min_wall_height` above the feet. Kept
	## apart from "found": a wall too short to kick up is one for the vault and
	## the grab to look at, not nothing.
	var tall_enough := false

static func query(rig: DfProbeRig, heading: Vector3, chest_height: float, min_wall_height: float,
		reach: float, direction: Variant = null) -> WallAhead:
	rig.begin("wallAhead")
	var chest := rig.ray_ahead(chest_height, reach, direction)
	if chest == null or not rig.is_wall(chest.normal):
		return null
	var high := rig.ray_ahead(min_wall_height, reach, direction)
	var out := WallAhead.new()
	out.point = chest.point
	out.normal = chest.normal
	out.distance = rig.axis_distance(chest.point)
	out.incidence = rig.incidence(heading, chest.normal)
	out.tall_enough = high != null and rig.is_wall(high.normal)
	return out
