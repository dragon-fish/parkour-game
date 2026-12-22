class_name DfTerrainProbe
extends RefCounted

# dfgk packages/parkour/src/perception/terrain-probe.ts: what stands ahead --
# the silhouette of the terrain along a direction, and the first obstacle read
# out of it. Vaulting, grabbing and climbing all ask the same questions (is
# there an edge ahead, how far, how high, how deep, can it be stood on), so
# they are answered once, here, and moves only read the answer.
#
# The silhouette is taken with rays going FORWARD at a ladder of heights, not
# with rays dropped from above. DO NOT sample from above: under a roof or an
# overhang the drop finds the roof, and the platform below it is never seen.

class Obstacle:
	extends RefCounted
	## Horizontal distance from the body's axis to the obstacle's face, metres.
	var distance := 0.0
	## Its top above the feet, metres.
	var height := 0.0
	## How far the top runs on before dropping away, metres.
	var depth := 0.0
	## The top was still there at the end of the probe's reach: `depth` is a
	## lower bound.
	var depth_open := false
	## Level and with headroom enough for the body to stand on. Depth does not
	## enter into it: the body stands on whatever is under its base, a wall's
	## top or a rail included, and whether to is the player's choice.
	var standable := false
	## World position of the top's front edge.
	var edge := Vector3.ZERO
	## Which way the face looks, horizontal and unit length.
	var face_normal := Vector3.ZERO

class Profile:
	extends RefCounted
	var origin := Vector3.ZERO
	var direction := Vector3.ZERO
	## Height above the feet of each forward ray, metres.
	var heights: Array[float] = []
	## How far each forward ray got before meeting something; INF when it met nothing.
	var distances: Array[float] = []
	## Distance to the nearest face too tall to step onto, with or without a top in reach.
	var wall_distance := INF
	## Which way that face looks, horizontal and unit length; meaningless when there is none.
	var wall_normal := Vector3.ZERO
	var obstacle: Obstacle = null

## Height between forward rays, metres.
const RUNG := 0.1
## A ray getting this much further than the face has cleared its top.
const CLEAR := 0.25
## The top may undulate this much and still be one surface.
const TOP_TOLERANCE := 0.15
## How far along the top its depth is followed, metres.
const DEPTH_REACH := 2.0
## Headroom is checked this far in from the edge, or mid-top on a thinner one.
const STANDING_INSET := 0.3

## Looks ahead of `feet` along the horizontal unit `direction`. `step_height` is
## what the body walks up unaided: nothing lower is an obstacle. `headroom` is
## how tall a body must fit on a top for it to be standable.
static func probe(sweeper: DfShapeSweeper, feet: Vector3, direction: Vector3, step_height: float,
		headroom: float, p: DfProbeConfig) -> Profile:
	var heights: Array[float] = []
	var distances: Array[float] = []
	var normals: Array[Vector3] = []
	var h := RUNG
	while h <= p.max_height + 1e-6:
		var from := Vector3(feet.x, feet.y + h, feet.z)
		var hit := sweeper.raycast(from, from + direction * p.reach)
		heights.append(h)
		distances.append(hit.time * p.reach if hit.hit else INF)
		normals.append(hit.normal)
		h += RUNG

	var profile := Profile.new()
	profile.origin = feet
	profile.direction = direction
	profile.heights = heights
	profile.distances = distances
	profile.wall_normal = -direction

	# The face: the nearest thing met above stepping height.
	var face := -1
	for i in heights.size():
		if heights[i] <= step_height:
			continue
		if distances[i] < (INF if face < 0 else distances[face]):
			face = i
	if face < 0:
		return profile
	var distance := distances[face]
	profile.wall_distance = distance
	var flat := Vector3(normals[face].x, 0.0, normals[face].z)
	var face_normal := flat.normalized() if flat.length_squared() > 1e-6 else -direction
	profile.wall_normal = face_normal

	# Its top: the first rung above the face whose ray gets clear past it.
	var clear := face + 1
	while clear < heights.size() and distances[clear] <= distance + CLEAR:
		clear += 1
	if clear == heights.size():
		return profile

	var just := 0.05
	var above := heights[clear]
	var sample := func(ahead: float) -> Variant:
		var at := feet + direction * (distance + ahead) + Vector3(0.0, above, 0.0)
		var down := sweeper.raycast(at, at + Vector3(0.0, -(above + 0.5), 0.0))
		return {height = above - down.time * (above + 0.5), normal_y = down.normal.y} if down.hit else null
	var front: Variant = sample.call(just)
	if front == null or front.height < step_height:
		return profile

	var depth := just
	var depth_open := true
	var ahead := just + p.spacing
	while ahead <= DEPTH_REACH:
		# Something standing on the top ends it as surely as its far edge does.
		var blocked := sweeper.raycast(
			feet + direction * (distance + depth) + Vector3(0.0, above, 0.0),
			feet + direction * (distance + ahead) + Vector3(0.0, above, 0.0))
		var next: Variant = null if blocked.hit else sample.call(ahead)
		if next == null or absf(next.height - front.height) > TOP_TOLERANCE:
			depth_open = false
			# Close in on the far edge: a thin wall's few centimetres matter.
			var far := ahead
			for i in 5:
				var middle := (depth + far) / 2.0
				var at_middle: Variant = null if blocked.hit else sample.call(middle)
				if at_middle != null and absf(at_middle.height - front.height) <= TOP_TOLERANCE:
					depth = middle
				else:
					far = middle
			break
		depth = ahead
		ahead += p.spacing

	var edge: Vector3 = feet + direction * distance + Vector3(0.0, front.height, 0.0)
	var standing_point := edge + direction * minf(depth / 2.0, STANDING_INSET)
	var ceiling := sweeper.raycast(standing_point + Vector3(0.0, 0.05, 0.0), standing_point + Vector3(0.0, headroom, 0.0))
	var obstacle := Obstacle.new()
	obstacle.distance = distance
	obstacle.height = front.height
	obstacle.depth = depth
	obstacle.depth_open = depth_open
	obstacle.face_normal = face_normal
	obstacle.standable = front.normal_y >= 0.71 and not ceiling.hit
	obstacle.edge = edge
	profile.obstacle = obstacle
	return profile
