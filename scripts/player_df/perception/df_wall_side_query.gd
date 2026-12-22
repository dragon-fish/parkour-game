class_name DfWallSideQuery
extends RefCounted

# dfgk perception/wall-side-query.ts: walls beside the body, found and tracked.

class WallSideHit:
	extends RefCounted
	## Where the ray met the wall, world space.
	var point := Vector3.ZERO
	## The wall's normal, pointing off the wall back toward the body.
	var normal := Vector3.ZERO
	## -1 for a wall on the body's left, +1 on its right. 0 from the tracked
	## query: which side a run's wall is on is fixed when the run attaches and
	## is the move's to keep, not a probe's to re-read from the facing.
	var side := 0
	## PKG: radians between the heading and the wall: 0 head-on, PI/2
	## alongside. PI/2 from the tracked query.
	var incidence := 0.0

## PKG wall_query(): a near-vertical wall close beside the body. A ray from the
## axis `height` above the feet, `reach` straight out to the left, then one to
## the right; the left wins. `heading` is a horizontal unit vector for the
## incidence; zero reads as alongside.
##
## The rays are square to the body's own frame. That is right for FINDING a
## wall, before a run has one; DO NOT use it to keep a run on its wall (see
## tracked()).
static func query(rig: DfProbeRig, heading: Vector3, height: float, reach: float) -> WallSideHit:
	rig.begin("wallSide")
	for side in [-1, 1]:
		var hit := rig.ray(rig.at(height), rig.at(height, 0.0, side * reach))
		if hit != null and rig.is_wall(hit.normal):
			var out := WallSideHit.new()
			out.point = hit.point
			out.normal = hit.normal
			out.side = side
			out.incidence = rig.incidence(heading, hit.normal)
			return out
	return null

## Not dfgk's: a wall met at a slant, found along the facing. The side rays of
## query() are square to the body, and with a 0.4 m body and a 0.5 m reach they
## miss any wall less than about 53 degrees off head-on. The wall must be at
## least `min_incidence` off the facing, stand `min_height` above the feet, have
## its plane within `reach` of the axis, and be one `heading` runs into.
static func ahead(rig: DfProbeRig, heading: Vector3, height: float, reach: float, ahead_reach: float,
		min_incidence: float, min_height: float) -> WallSideHit:
	rig.begin("wallSlant")
	var hit := rig.ray_ahead(height, ahead_reach)
	if hit == null or not rig.is_wall(hit.normal) or heading.dot(hit.normal) >= 0.0:
		return null
	if rig.incidence(rig.forward, hit.normal) < min_incidence:
		return null
	var flat := Vector3(hit.normal.x, 0.0, hit.normal.z).normalized()
	if (rig.at(height) - hit.point).dot(flat) > reach:
		return null
	var high := rig.ray_ahead(min_height, ahead_reach)
	if high == null or not rig.is_wall(high.normal):
		return null
	var out := WallSideHit.new()
	out.point = hit.point
	out.normal = hit.normal
	out.side = 1 if hit.normal.dot(rig.right) < 0.0 else -1
	out.incidence = rig.incidence(heading, hit.normal)
	return out

## PKG wall_tracked_query(): the wall a run already has, followed by its known
## normal in world space rather than by the body's sides, so turning the view
## never swings the ray off it. `direction` is INTO the wall (the negated
## normal). The ray starts on the axis `height` above the feet: low, because
## what keeps a run alive is the feet against the wall.
##
## Every call states its own origin. DO NOT share an origin with query(): PKG
## moved one ray to the feet here and never moved it back, which left the side
## query's left ray at foot height.
static func tracked(rig: DfProbeRig, direction: Vector3, height: float, reach: float) -> WallSideHit:
	rig.begin("wallTracked")
	var length := direction.length()
	if length < 0.01:
		return null
	var from := rig.at(height)
	var hit := rig.ray(from, from + direction * (reach / length))
	if hit == null or not rig.is_wall(hit.normal):
		return null
	var out := WallSideHit.new()
	out.point = hit.point
	out.normal = hit.normal
	out.side = 0
	out.incidence = PI / 2.0
	return out
