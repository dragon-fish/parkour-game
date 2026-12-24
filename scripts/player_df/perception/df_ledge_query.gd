class_name DfLedgeQuery
extends RefCounted

# dfgk perception/ledge-query.ts: ledges the hands can reach, and what lies
# beside one while hanging from it.

## PKG LEDGE_ANCHOR_MARGIN: how far past the face the ray is planted that finds
## the ledge's top, metres. Bounded both ways: smaller grazes the face plane,
## larger sails off a thin lip onto whatever is behind it.
const ANCHOR_MARGIN := 0.1
## PKG LEDGE_COLUMN_SAMPLES: rays in the column scanned for a face. 0.2 m apart
## over 2.8 m, so the near edge of a plank-thick platform is not missed between
## two of them. DO NOT thin it to the vault's six.
const COLUMN_SAMPLES := 14
## PKG COLUMN_FLOOR_MARGIN: the lowest ray sits this far above the feet, so the
## floor stood on is never a face.
const COLUMN_FLOOR_MARGIN := 0.1
## PKG INSET_LADDER: fractions of the anchor margin tried, in order, when the
## first finds no top (a railing on it).
const INSET_LADDER := [1.0, 0.5, 0.25, 0.1]
## How far over a top open_over() looks along it, metres.
const OVER_TOP := 0.06

## A lip the hands can reach. Passed from IntoGrab to Grab.
class Ledge:
	extends RefCounted
	## A point on the TOP, ANCHOR_MARGIN past the face. What the body hangs from
	## and climbs onto.
	var edge := Vector3.ZERO
	## The top's normal: roughly straight up. Not the wall's.
	var normal := Vector3.ZERO
	## Where the forward ray met the wall.
	var face_point := Vector3.ZERO
	## The wall's normal, pointing back at the body. What "square to the wall"
	## means; perpendicular to `normal`.
	var face_normal := Vector3.ZERO
	## Horizontal distance from the body's axis to the face. `edge` does not say
	## this: it is behind the face by the top's depth.
	var face_distance := 0.0
	## What the top belongs to.
	var body: Object = null

	## The same ledge after what it belongs to has moved.
	func moved(motion: Transform3D) -> Ledge:
		var out := Ledge.new()
		out.edge = motion * edge
		out.normal = motion.basis * normal
		out.face_point = motion * face_point
		out.face_normal = motion.basis * face_normal
		out.face_distance = face_distance
		out.body = body
		return out

## The ledge on the face turned onto at a corner.
class LedgeTurn:
	extends RefCounted
	## A point on the new face's top, ANCHOR_MARGIN inside its face, at the old
	## ledge's height.
	var edge := Vector3.ZERO
	## The new face's horizontal normal, pointing away from it.
	var face_normal := Vector3.ZERO

## What side_hit() met. A zero normal means the cast started inside something.
class SideHit:
	extends RefCounted
	var point := Vector3.ZERO
	var normal := Vector3.ZERO

## PKG ledge_query(): a ledge whose top is between `min_height` and
## `max_height` above the feet, on a face found within `find_distance` ahead.
##
## A COLUMN of rays from the feet to `max_height`, tried HIGHEST FIRST, and
## every band gets its turn: a block with something standing on it shows two
## faces, and the lower one may be the only reachable one. DO NOT stop at the
## first face found.
##
## Looks ahead, or the horizontal way `along`. `thin` also finds a rail not as
## deep as ANCHOR_MARGIN, its `edge` still given that far in.
##
## `spacing` metres between the rays, and none under `min_height`, for a search
## made once on a press: the ordinary column's are further apart than a rail is
## thick. DO NOT ask for it every tick.
##
## Whether a body fits on the top is not asked here; that is the move's
## question, asked of the body.
static func query(rig: DfProbeRig, min_height: float, max_height: float, find_distance: float, feet: Variant = null,
		along: Variant = null, thin := false, spacing := 0.0) -> Ledge:
	var way: Vector3 = rig.forward if along == null else along
	var at_feet: Vector3 = rig.feet if feet == null else feet
	rig.begin("ledge")
	var samples := COLUMN_SAMPLES
	var lowest := COLUMN_FLOOR_MARGIN
	if spacing > 0.0:
		lowest = min_height
		samples = maxi(2, ceili((max_height - lowest) / spacing) + 1)
	# Not dfgk's: nothing is looked for from over a ceiling. It is one skin, and a
	# ray that starts above it runs through the room upstairs.
	var under := rig.overhead(at_feet, max_height)
	for i in range(samples - 1, -1, -1):
		var t := float(i) / (samples - 1)
		var height := lowest + (max_height - lowest) * t
		if height >= under:
			continue
		var from := Vector3(at_feet.x, at_feet.y + height, at_feet.z)
		var face := rig.ray(from, from + way * find_distance)
		if face == null:
			continue
		var found := _ledge_from_face(rig, face, min_height, max_height, at_feet, way, thin)
		if found != null:
			return found
	return null

## Not dfgk's: query() from the body's axis, else from `half_width` to either
## side of it. The axis alone misses a plank end or a post-wide lip the body is
## already up against. The ledge's `face_point` is given from the axis, so how
## near and how closed on it is reads as for one straight ahead.
static func query_wide(rig: DfProbeRig, min_height: float, max_height: float, find_distance: float, half_width: float, thin := false) -> Ledge:
	var ahead := query(rig, min_height, max_height, find_distance, null, null, thin)
	if ahead != null:
		return ahead
	for side in [1.0, -1.0]:
		var aside: Vector3 = rig.right * (side * half_width)
		var found := query(rig, min_height, max_height, find_distance, rig.feet + aside, null, thin)
		if found != null:
			found.face_point -= aside
			return found
	return null

## PKG _ledge_from_face(): the ledge belonging to the face one band of the
## column hit, or null.
static func _ledge_from_face(rig: DfProbeRig, face: DfProbeRig.ProbeHit, min_height: float, max_height: float, feet: Vector3, way: Vector3, thin: bool) -> Ledge:
	var feet_y := feet.y
	var face_point := face.point
	var face_distance := sqrt((face_point.x - feet.x) ** 2 + (face_point.z - feet.z) ** 2)

	# A SLAB OVER THE FACE CAPS THE SEARCH. The top ray starts above the highest
	# reachable top, which indoors is often above the ceiling: it would come
	# down on the roof's upper face and the pull-up would go through the slab.
	# So look straight up from just in front of the face first.
	var ceiling_y := INF
	var toward := Vector3(face.normal.x, 0.0, face.normal.z)
	if toward.length_squared() > 1e-4:
		var below := face_point + toward.normalized() * DfProbeRig.CEILING_PROBE_INSET
		# PKG's cast reports a buried origin as a hit there; here a buried
		# origin sees nothing.
		if rig.buried(below):
			ceiling_y = below.y
		else:
			var over := rig.ray(below, Vector3(below.x, feet_y + max_height + DfProbeRig.SURFACE_ORIGIN_MARGIN + 0.01, below.z))
			if over != null:
				ceiling_y = over.point.y

	# Planted just past the face the ray ACTUALLY hit, along the facing as PKG's
	# ray is: never at the search distance.
	var column := feet + way * (face_distance + ANCHOR_MARGIN)
	var origin_y := minf(feet_y + max_height + DfProbeRig.SURFACE_ORIGIN_MARGIN, ceiling_y - DfProbeRig.CEILING_CLEARANCE)
	var origin := Vector3(column.x, origin_y, column.z)
	# PKG's top ray reports a buried origin with a zero normal, and every such
	# case is refused there (under a ceiling outright, otherwise by its height
	# being above max_height). A ray started inside sees through it here, so ask.
	if rig.buried(origin):
		return null
	var top := rig.ray(origin, Vector3(origin.x, feet_y - DfProbeRig.SURFACE_UNDERSHOOT, origin.z))
	var inset := Vector3.ZERO
	if thin and (top == null or top.point.y < face_point.y - DfProbeRig.MIN_HEIGHT_EPSILON):
		for fraction: float in INSET_LADDER:
			var back := way * (ANCHOR_MARGIN * (1.0 - fraction))
			top = rig.ray(origin - back, Vector3(origin.x, feet_y - DfProbeRig.SURFACE_UNDERSHOOT, origin.z) - back)
			if top != null and top.point.y >= face_point.y - DfProbeRig.MIN_HEIGHT_EPSILON:
				top.point += back
				inset = back
				break
	if top == null or not rig.is_walkable(top.normal):
		return null
	var edge := top.point
	# THE FACE HAS TO BE UNDER THE LIP: a band that hit a wall above the top it
	# found is looking at a different surface (a shelf on a wall that carries on
	# above it); refused so a lower band finds the shelf's own face.
	if face_point.y > edge.y + DfProbeRig.MIN_HEIGHT_EPSILON:
		return null
	var height := edge.y - feet_y
	if height <= DfProbeRig.MIN_HEIGHT_EPSILON or height < min_height or height > max_height:
		return null
	if not open_over(rig, edge - inset, face.normal):
		return null
	var out := Ledge.new()
	out.edge = edge
	out.normal = top.normal
	out.face_point = face_point
	out.face_normal = face.normal
	out.face_distance = face_distance
	out.body = top.body
	return out

## Not dfgk's: whether nothing stands between the air before a face (`outward`
## its normal) and the point `edge` on its top. A wall in a level is one skin,
## met from its front only: over a trim narrower than ANCHOR_MARGIN the ray for
## the top comes down behind the wall, and the room asked for there is the inside
## of it. DO NOT leave this to the room on top: that too is blind from behind.
static func open_over(rig: DfProbeRig, edge: Vector3, outward: Vector3) -> bool:
	var flat := Vector3(outward.x, 0.0, outward.z)
	if flat.length_squared() < 1e-4:
		return true
	var over := edge + Vector3.UP * OVER_TOP
	return rig.ray(over + flat.normalized() * (ANCHOR_MARGIN + DfProbeRig.CEILING_PROBE_INSET), over) == null

## PKG ledge_beside(): whether the same ledge top is still there at
## `edge + step`, within `tolerance` of the edge's own height; the point there,
## or null. Asked from ABOVE, `lift` over the top, because from a hang the
## forward column cannot see the lip. `outward` is the face normal; the anchor
## margin is walked toward the face through PKG's inset ladder, for a railing
## on the top.
static func ledge_beside(rig: DfProbeRig, edge: Vector3, step: Vector3, outward: Vector3, lift: float, tolerance: float) -> Variant:
	var target := edge + step
	var flat := Vector3(outward.x, 0.0, outward.z)
	var has_face := flat.length_squared() > 1e-4
	if has_face:
		flat = flat.normalized()
	var face_plane := target + flat * ANCHOR_MARGIN if has_face else target
	for fraction: float in INSET_LADDER:
		var at := face_plane - flat * (ANCHOR_MARGIN * fraction) if has_face else target
		var from := Vector3(at.x, at.y + lift, at.z)
		# PKG's cast reports a buried origin as a hit `lift` above the edge,
		# which its own tolerance then refuses whenever lift > tolerance (PKG's
		# 0.3 and 0.15); here a buried origin is that refusal.
		if not rig.buried(from):
			var hit := rig.ray(from, Vector3(at.x, at.y - tolerance, at.z))
			if hit != null and absf(hit.point.y - edge.y) <= tolerance and open_over(rig, hit.point, flat):
				return hit.point
		if not has_face:
			break
	return null

## PKG face_beside(): whether the WALL FACE the hands hang from carries on at
## `edge + step`. A separate question from ledge_beside(): on a deep block the
## TOP runs on for metres past an outside corner while the face ends there, and
## asking only about the top walks the hands off the corner. Fired `drop` below
## the lip, inward from clear of the face, because level with the anchor the
## ray grazes the top and reports the ledge as its own wall.
static func face_beside(rig: DfProbeRig, edge: Vector3, step: Vector3, outward: Vector3, drop: float) -> bool:
	var flat := Vector3(outward.x, 0.0, outward.z)
	if flat.length_squared() < 1e-4:
		return false
	flat = flat.normalized()
	var at := edge + step
	at.y -= drop
	var from := at + flat * (ANCHOR_MARGIN + drop)
	# PKG's cast reports a buried origin as a hit; here a buried origin sees
	# through what it is in, so it is asked first and counts as a face.
	if rig.buried(from):
		return true
	return rig.ray(from, at - flat * ANCHOR_MARGIN) != null

## PKG corner_beyond(): the face round an OUTSIDE corner, found by looking back
## along the travel from `reach` past `edge`, `drop` below the lip. Past the
## corner is open air, so the ray starts outside the geometry and the first
## thing it meets is the face being looked for. Null at the end of a
## free-standing wall, which is the ordinary answer.
static func corner_beyond(rig: DfProbeRig, edge: Vector3, along: Vector3, outward: Vector3, reach: float, drop: float, tolerance: float) -> LedgeTurn:
	var travel := Vector3(along.x, 0.0, along.z)
	if travel.length_squared() < 1e-4:
		return null
	travel = travel.normalized()
	var from := edge + travel * reach
	from.y -= drop
	# PKG reports a buried origin with a zero normal, which is a miss there.
	if rig.buried(from):
		return null
	var hit := rig.ray(from, from - travel * (reach * 2.0))
	if hit == null:
		return null
	var normal := Vector3(hit.normal.x, 0.0, hit.normal.z)
	if normal.length_squared() < 1e-4:
		return null
	normal = normal.normalized()
	# A face still pointing the way the old one did is the SAME face met on a
	# gentle bend, not a corner. 0.5 is a 60 degree turn.
	if normal.x * outward.x + normal.z * outward.z > 0.5:
		return null
	var candidate := Vector3(hit.point.x, edge.y, hit.point.z) - normal * ANCHOR_MARGIN
	# PKG lifts this probe by the corner's drop, not by the shimmy's lift.
	var top: Variant = ledge_beside(rig, candidate, Vector3.ZERO, normal, drop, tolerance)
	if top == null:
		return null
	var out := LedgeTurn.new()
	out.edge = top
	out.face_normal = normal
	return out

## PKG side_hit(): what is beside `from` within `distance` along `direction`, or
## null when the way is clear. Returns the hit rather than a yes/no because an
## inside corner IS this hit: its normal says which way to turn. A buried origin
## is blocked with a zero normal, as PKG's hit-from-inside reports it, so it is
## an obstacle and never a corner.
static func side_hit(rig: DfProbeRig, from: Vector3, direction: Vector3, distance: float) -> SideHit:
	if direction.length_squared() < 1e-4 or distance <= 0.0:
		return null
	var out := SideHit.new()
	if rig.buried(from):
		out.point = from
		return out
	var hit := rig.ray(from, from + direction.normalized() * distance)
	if hit == null:
		return null
	out.point = hit.point
	out.normal = hit.normal
	return out
