class_name DfVaultQuery
extends RefCounted

# dfgk perception/vault-query.ts (PKG vault_query, probes.gd): an obstacle low
# enough to vault.
#
# A COLUMN of forward rays from the feet to hand reach. The lowest ray that
# meets an unwalkable face is where the face begins; if the TOP ray still meets
# one, it is a wall and not a vault. DO NOT reduce the column to one shin-height
# ray: a duct or a fence with open space under it has nothing at the shin.
# Measured from the feet, which move: the same obstacle is a vault met at the
# top of a jump and a wall met from standing.
#
# The top is looked for by a downward ray just past the face, stopped just
# above the highest ray that hit, nearest offset first so a thin obstacle's top
# is not stepped over. Then a ray down past the top tells over from onto.

class VaultHit:
	extends RefCounted
	## Where the obstacle's top was found, just past the face.
	var top := Vector3.ZERO
	## The top's normal.
	var top_normal := Vector3.ZERO
	## What the top belongs to.
	var body: Object = null
	## The top's height above the feet, metres. For a falling body, above the
	## feet as this tick's fall leaves them (see Limits.fall_drop).
	var height := 0.0
	## Horizontal distance from the body's axis to the face, metres.
	var distance := 0.0
	## The lowest point of the face the column met. A move watches it for contact.
	var face_point := Vector3.ZERO
	## That face's normal, pointing back at the body.
	var face_normal := Vector3.ZERO
	## Where the top is met: over `face_point`, or on a fence set back behind it.
	var lip := Vector3.ZERO
	## Whether the body is carried PAST the obstacle (over) rather than onto it
	## (onto). Over: the ground just beyond the top is lower, or there is none
	## within a vault's reach. Onto: the top goes on, or what is beyond is not a
	## floor.
	var over := false
	## How far past `top` it was found to be over.
	var over_distance := 0.0
	## The floor beyond an obstacle that is vaulted over; null for an onto, or
	## an over with a drop past it.
	var far_point: Variant = null
	## The top is level enough to stand on. Flatness only: whether it is WIDE is
	## `over`.
	var standable := false
	## The walkable floor just short of the face, below the feet; null when
	## there is none or the body is not falling. What a falling body comes down
	## on if it does not reach the face first.
	var floor_before: Variant = null

## The numbers query() reads, all from the vault's config. Heights are above
## the feet.
class Limits:
	extends RefCounted
	## PKG vault_reach: how far ahead of the axis the column looks.
	var reach := 0.0
	## PKG max_edge_above_feet: height of the column's top ray; a face still
	## there is a wall.
	var max_edge_above_feet := 0.0
	## PKG table_ceiling(): the highest top any variant takes.
	var table_ceiling := 0.0
	## PKG: height the downward top ray is started from, less SURFACE_ORIGIN_MARGIN.
	var surface_origin_height := 0.0
	## PKG vault_over_probe_distance: how far past the top to look for a floor
	## to land on.
	var over_probe_distance := 0.0
	## The same for the speed the body arrives at: a deeper obstacle is still
	## carried past, where the floor beyond is at least `deep_over_drop` lower.
	var deep_over_distance := 0.0
	var deep_over_drop := 0.0
	## How far the feet fall this tick, metres; 0 for a body that is not
	## falling, and then nothing below changes. Non-zero, every height is
	## measured from the feet as this tick's fall leaves them, the column gets
	## one more ray at those feet, and a top is reported however little it is
	## above them: the falling rescue row starts at the feet, under the body's
	## step height.
	##
	## DO NOT measure a falling body from where its feet are now. The body moves
	## after the offer, so a face whose top is a few centimetres under the soles
	## now is met by the body's flat side within this tick: a wall, not a
	## landing, and no tick is left to see it as a rescue.
	var fall_drop := 0.0
	## Not dfgk's: height over the top at which the body's way across is looked
	## along for a wall.
	var across_height := 0.0
	## Not dfgk's: look from above too where the column met nothing. For a body
	## in the air: the edge of a platform, or a pipe, is thinner than the column's
	## rays are apart, and is passed between two of them.
	var slabs := false

## PKG COLUMN_SAMPLES: rays in the column, feet to hand reach.
const COLUMN_SAMPLES := 6
## PKG COLUMN_FLOOR_MARGIN: the lowest ray's height above the feet, so the floor
## stood on is not a face.
const COLUMN_FLOOR_MARGIN := 0.1
## PKG LEDGE_ANCHOR_MARGIN: how far past the face the top is looked for. Tried
## at 0.3 of this first, for thin obstacles.
const ANCHOR_MARGIN := 0.1
## Dial: how far short of the face the floor before it is looked for, metres.
const FLOOR_BEFORE_INSET := 0.05
## Dials: how far apart the looks from above are, and how far under a top its
## edge is looked for, metres.
const SLAB_STEP := 0.15
const SLAB_UNDER := 0.03
## Dials: how far behind a lip a fence may stand and still be reached over it, and
## how far apart it is looked for, metres. The spacing is under a rail's thickness.
const FENCE_SETBACK := 0.35
const FENCE_STEP := 0.03

static func query(rig: DfProbeRig, limits: Limits) -> VaultHit:
	rig.begin("vault")
	var drop := limits.fall_drop
	var falling := drop > 0.0
	var feet_y: float = rig.feet.y - drop

	# Heights above `feet_y`. A falling body stands on no floor the lowest ray
	# could mistake for a face, so it also looks at the soles.
	var heights: Array[float] = []
	if falling:
		heights.append(0.0)
	for i in COLUMN_SAMPLES:
		heights.append(COLUMN_FLOOR_MARGIN + ((limits.max_edge_above_feet - COLUMN_FLOOR_MARGIN) * i) / (COLUMN_SAMPLES - 1))

	var face_point: Variant = null
	var face_normal: Variant = null
	var highest_hit := feet_y
	for i in heights.size():
		var hit := rig.ray_ahead(heights[i] - drop, limits.reach)
		# A floor the body walks up is a ramp, not a face to vault.
		if hit == null or rig.is_walkable(hit.normal):
			continue
		if i == heights.size() - 1:
			return null
		highest_hit = maxf(highest_hit, feet_y + heights[i])
		if face_point == null:
			face_point = hit.point
			face_normal = hit.normal
	if face_point == null and limits.slabs:
		var edge := _slab_ahead(rig, limits)
		if edge != null:
			face_point = edge.point
			face_normal = edge.normal
			highest_hit = edge.point.y
	if face_point == null or face_normal == null:
		return null
	var distance := rig.axis_distance(face_point)

	var top: Variant = null
	var top_normal: Variant = null
	var top_body: Object = null
	var origin_height := maxf(limits.surface_origin_height, limits.table_ceiling) + DfProbeRig.SURFACE_ORIGIN_MARGIN
	for margin in [ANCHOR_MARGIN * 0.3, ANCHOR_MARGIN]:
		var from := rig.at(origin_height, distance + margin)
		var hit := _top_under(rig, from, highest_hit)
		# Something over the obstacle (a slab, a window's lintel) is met first by
		# a ray from above, and reads as a top out of reach. Look again from just
		# under the lowest thing over the face. The ray up starts inside the
		# obstacle and does not see it. DO NOT look only this way: between two
		# rails it stops under the upper one and takes the lower for the top.
		if hit == null or hit.point.y - feet_y > limits.table_ceiling:
			var over := rig.ray(Vector3(from.x, highest_hit, from.z), from)
			if over == null:
				continue
			hit = _top_under(rig, Vector3(from.x, over.point.y - DfProbeRig.CEILING_CLEARANCE, from.z), highest_hit)
			if hit == null:
				continue
		top = hit.point
		top_normal = hit.normal
		top_body = hit.body
		break
	if top == null or top_normal == null:
		return null

	var height: float = top.y - feet_y
	# A body on its feet or rising leaves what is within a step to the body
	# layer's own step-up. DO NOT drop that floor for it: walking into a curb is
	# a step, not a vault.
	if height <= (0.0 if falling else rig.max_step_height) or height > limits.table_ceiling:
		return null

	var far := _far_side(rig, top, limits)
	var out := VaultHit.new()
	out.top = top
	out.top_normal = top_normal
	out.body = top_body
	out.height = height
	out.distance = distance
	out.face_point = face_point
	out.face_normal = face_normal
	out.lip = Vector3(face_point.x, top.y, face_point.z)
	_tell_over(rig, out, limits, far)
	out.standable = rig.is_walkable(top_normal)
	out.floor_before = _floor_before(rig, face_point, face_normal, limits) if falling else null
	return out

## Fills in whether `out` is an over, from the look past its top.
static func _tell_over(rig: DfProbeRig, out: VaultHit, limits: Limits, far: Dictionary) -> void:
	out.over = far.over
	out.far_point = far.point
	out.over_distance = limits.over_probe_distance
	if not out.over:
		look_deeper(rig, out, limits)

## Makes `out` an over by the far side the body's speed carries it to, if there is
## one low enough there. False, with `out` as it was, when there is not.
static func look_deeper(rig: DfProbeRig, out: VaultHit, limits: Limits) -> bool:
	if limits.deep_over_distance <= limits.over_probe_distance:
		return false
	var deep := _far_side(rig, out.top, limits, limits.deep_over_distance)
	if not deep.over or (deep.point != null and out.top.y - deep.point.y < limits.deep_over_drop):
		return false
	out.over = true
	out.far_point = deep.point
	out.over_distance = limits.deep_over_distance
	return true

## Not dfgk's: the fence standing just behind `hit`'s top, as the obstacle in its
## place; null for none in reach. For a top there is no room over: a railing set
## back on a roof's lip. The face stays the lip's own, which is what stops the
## body. DO NOT ask for it before the top itself is refused.
static func fence_behind(rig: DfProbeRig, hit: VaultHit, limits: Limits) -> VaultHit:
	rig.begin("vault")
	var from_height := limits.table_ceiling + DfProbeRig.SURFACE_ORIGIN_MARGIN
	var floor_y := hit.top.y + rig.max_step_height
	var setback := FENCE_STEP
	while setback <= FENCE_SETBACK:
		var from := rig.at(from_height, hit.distance + setback)
		setback += FENCE_STEP
		if from.y <= floor_y or rig.buried(from):
			return null
		var top := rig.ray(from, Vector3(from.x, floor_y, from.z))
		if top == null:
			continue
		var out := VaultHit.new()
		out.top = top.point
		out.top_normal = top.normal
		out.body = top.body
		out.height = hit.height + top.point.y - hit.top.y
		if out.height > limits.table_ceiling:
			return null
		out.distance = hit.distance
		out.face_point = hit.face_point
		out.face_normal = hit.face_normal
		out.lip = top.point
		out.standable = rig.is_walkable(top.normal)
		out.floor_before = hit.floor_before
		_tell_over(rig, out, limits, _far_side(rig, out.top, limits))
		return out
	return null

## The edge of the nearest level top ahead, looked for from above: what a ray
## just under that top meets. Null for none.
static func _slab_ahead(rig: DfProbeRig, limits: Limits) -> DfProbeRig.ProbeHit:
	var from_height := limits.table_ceiling + DfProbeRig.SURFACE_ORIGIN_MARGIN
	# As query() does: a rising body leaves what is within a step, a falling one not.
	var lowest := rig.feet.y + (-limits.fall_drop if limits.fall_drop > 0.0 else rig.max_step_height)
	var ahead := SLAB_STEP
	while ahead <= limits.reach:
		var from := rig.at(from_height, ahead)
		var top := rig.ray(from, Vector3(from.x, lowest, from.z)) if not rig.buried(from) else null
		if top != null and rig.is_walkable(top.normal):
			var face := rig.ray_ahead(top.point.y - SLAB_UNDER - rig.feet.y, limits.reach)
			return face if face != null and not rig.is_walkable(face.normal) else null
		ahead += SLAB_STEP
	return null

## The first surface below `from` that lies above the highest ray that hit (that
## ray's sample above missed), or null.
static func _top_under(rig: DfProbeRig, from: Vector3, highest_hit: float) -> DfProbeRig.ProbeHit:
	var stop := highest_hit - DfProbeRig.MIN_HEIGHT_EPSILON
	var hit := rig.ray(from, Vector3(from.x, minf(stop, from.y - 0.01), from.z))
	return hit if hit != null and hit.point.y >= highest_hit + DfProbeRig.MIN_HEIGHT_EPSILON else null

## The walkable floor just short of the face, from the feet down as deep as a
## vault reaches; null for none.
static func _floor_before(rig: DfProbeRig, face_point: Vector3, face_normal: Vector3, limits: Limits) -> Variant:
	var back := Vector3(face_normal.x, 0.0, face_normal.z)
	if back.length_squared() < 1e-8:
		return null
	var from := face_point + back.normalized() * FLOOR_BEFORE_INSET
	from.y = rig.feet.y
	if rig.buried(from):
		return null
	var hit := rig.ray_down(from, limits.table_ceiling + DfProbeRig.SURFACE_ORIGIN_MARGIN)
	return hit.point if hit != null and rig.is_walkable(hit.normal) else null

## Not dfgk's: whether nothing stands `height` over `from`'s level between there
## and `to`. A wall in a level is one skin, met from its front only: behind it
## there is no floor and all the room in the world, which reads as an obstacle to
## vault clean over. DO NOT leave this to the room where the body lands: that is
## blind from behind.
static func open_across(rig: DfProbeRig, from: Vector3, to: Vector3, height: float) -> bool:
	var level := from.y + height
	return rig.ray(Vector3(from.x, level, from.z), Vector3(to.x, level, to.z)) == null

## PKG _query_vault_over: a ray down from just over a point over_probe_distance
## past the top, as deep as a vault reaches. Nothing there is an over with a
## drop beyond (a fence over a stairwell), NOT an onto: a thin wall over a drop
## is not somewhere to stand. A floor lower than the top is an over that lands
## there. The top going on, or something that is not a floor, is an onto.
static func _far_side(rig: DfProbeRig, top: Vector3, limits: Limits, past: float = limits.over_probe_distance) -> Dictionary:
	var from := top + rig.forward * past
	if not open_across(rig, top, from, limits.across_height):
		return {over = false, point = null}
	from.y += DfProbeRig.SURFACE_ORIGIN_MARGIN
	# PKG's ray reports a buried start as a hit with no normal, which reads as
	# onto. Here a buried start would see through what it is in.
	if rig.buried(from):
		return {over = false, point = null}
	var hit := rig.ray_down(from, limits.table_ceiling + DfProbeRig.SURFACE_ORIGIN_MARGIN)
	if hit == null:
		return {over = true, point = null}
	if not rig.is_walkable(hit.normal):
		return {over = false, point = null}
	if hit.point.y > top.y - DfProbeRig.MIN_HEIGHT_EPSILON:
		return {over = false, point = null}
	return {over = true, point = hit.point}
