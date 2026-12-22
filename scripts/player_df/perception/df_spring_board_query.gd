class_name DfSpringBoardQuery
extends RefCounted

# dfgk perception/spring-board-query.ts (PKG springboard_query, probes.gd): two
# foot plants ahead, or null.
#
# FINDS POINTS, NOT FACES: every probe is a sphere dropped from above onto a
# candidate point, so a pole thinner than the body counts. Nothing about width
# or depth is asked. Whether the body FITS on the plants is the move's to say:
# query() asks it of each pair (`room`) and goes on to the next one if not. DO
# NOT give up on the first pair: among crates the next bearing often has room.
#
# The first plant is looked for straight ahead, nearest first, out to
# trigger_distance. The second on rings of plant_spacing around the first,
# inside the approach fan, walked from the facing OUTWARD: on a wide tier the
# second plant is where the facing crosses it. DO NOT pull the outer bearings in
# to make up for the sphere reaching a little past the fan's edge: the edge is
# the original's number, and nearest-first lands the first plant on a pole's
# near edge on purpose.
#
# The limits are DfSpringBoardMoveConfig's own fields.

class Plants:
	extends RefCounted
	var plant_1 := Vector3.ZERO
	var plant_2 := Vector3.ZERO

## PKG EDGE_ADVANCE_LIMIT: the most steps a plant is walked in off the lip it
## was found on.
const EDGE_ADVANCE_LIMIT := 3
## PKG: how far above the reach a dropped sphere starts, so a top exactly at the
## reach is met from above.
const DROP_HEADROOM := 0.3
## A reading must beat the best so far by more than this to walk the plant
## further in. Float noise from the physics engine only; DO NOT raise it to a
## height tolerance, which stops the walk on a lip graze that still hangs the
## point out over the drop.
const IMPROVEMENT_EPSILON := 1e-4
## Metres the ground between the plants may stray from the straight line
## joining them and still be one slope. Between tiers it strays by about the
## rise, at least plant_height_tolerance.
const SLOPE_TOLERANCE := 0.1

## `room` is func(plant_1: Vector3, plant_2: Vector3) -> bool.
static func query(rig: DfProbeRig, limits: DfSpringBoardMoveConfig, room: Callable) -> Plants:
	rig.begin("springBoard")
	var feet := rig.feet
	var forward := rig.forward
	var tol := limits.plant_height_tolerance
	var step := maxf(limits.plant_sample_step, 0.01)

	var plant_1: Variant = null
	var samples := ceili(limits.trigger_distance / step)
	for i in samples + 1:
		var at := feet + forward * (i * step)
		var top := _plant_top(rig, at, limits.plant_1_height + tol, limits)
		if is_nan(top):
			continue
		if absf(top - feet.y - limits.plant_1_height) > tol:
			continue
		plant_1 = _walk_off_the_lip(rig, at, top, forward, feet.y + limits.plant_1_height - tol,
			feet.y + limits.plant_1_height + tol, limits.plant_1_height + tol, limits)
		break
	if plant_1 == null:
		return null

	# A plant is not a point up a slope the body is running at. Points at the
	# right heights are also found up any ramp of 20 to 40 degrees, and a jump
	# taken running up a ramp is a jump. DO NOT drop this for being absent from
	# PKG: there it turns every such ramp into a spring board. And DO NOT ask for
	# a face there instead: a pipe carried clear of the ground has none, and ME
	# takes it as a plant.
	var half: float = (plant_1.y - feet.y) / 2.0
	var from := Vector3(feet.x, feet.y + half, feet.z)
	var riser := rig.ray(from, Vector3(plant_1.x, feet.y + half, plant_1.z))
	if riser != null and not rig.is_wall(riser.normal):
		return null

	# Bearings from the facing outward, alternating sides: 0, +a, -a, +2a, ...
	var half_fan := deg_to_rad(limits.approach_angle_deg)
	var bearings: Array[float] = [0.0]
	for k in range(1, 4):
		bearings.append((half_fan * k) / 3.0)
		bearings.append((-half_fan * k) / 3.0)
	# Close enough together that a rail no wider than the probe is not stepped over.
	var radii: Array[float] = [limits.plant_spacing]
	for k in range(1, floori(limits.plant_spacing_tolerance / step + 1e-6) + 1):
		radii.append(limits.plant_spacing - k * step)
		radii.append(limits.plant_spacing + k * step)
	for bearing in bearings:
		var toward := _turned(forward, bearing)
		for radius in radii:
			var at: Vector3 = plant_1 + toward * radius
			at.y = feet.y
			var top := _plant_top(rig, at, limits.plant_2_max_height, limits)
			if is_nan(top):
				continue
			var rise := top - feet.y
			if rise < limits.plant_2_min_height or rise > limits.plant_2_max_height:
				continue
			# A second TIER, not the first one again: a tall first plant's own
			# top is inside the second's range.
			if top <= plant_1.y + tol:
				continue
			var plant_2 := _walk_off_the_lip(rig, at, top, toward, maxf(feet.y + limits.plant_2_min_height, plant_1.y + tol),
				feet.y + limits.plant_2_max_height, limits.plant_2_max_height, limits)
			if _one_slope(rig, plant_1, plant_2, limits):
				continue
			if not room.call(plant_1, plant_2):
				continue
			var out := Plants.new()
			out.plant_1 = plant_1
			out.plant_2 = plant_2
			return out
	return null

## Whether the ground between the two plants runs straight from one to the
## other: two points up ONE slope, not two tiers. Met from its side, a ramp's
## edge stands over a face at the first plant's height and the slope further up
## is at the second's, so the riser check passes it. Between real tiers the
## ground breaks off that line: a riser, a gap (two rails or poles, which ME
## takes as a spring board), or something in the way. DO NOT replace this with
## a riser under the second plant: two rails have none.
static func _one_slope(rig: DfProbeRig, plant_1: Vector3, plant_2: Vector3, limits: DfSpringBoardMoveConfig) -> bool:
	var rise := plant_2.y - plant_1.y
	var span := sqrt((plant_2.x - plant_1.x) ** 2 + (plant_2.z - plant_1.z) ** 2)
	var samples := floori(span / maxf(limits.plant_sample_step, 0.01))
	for i in range(1, samples):
		var t := float(i) / samples
		var at := Vector3(plant_1.x + (plant_2.x - plant_1.x) * t, plant_1.y, plant_1.z + (plant_2.z - plant_1.z) * t)
		var top := _plant_top(rig, at, rise, limits)
		if is_nan(top) or absf(top - (plant_1.y + rise * t)) > SLOPE_TOLERANCE:
			return false
	return true

## `direction` turned `angle` radians about +Y; positive turns it left.
static func _turned(direction: Vector3, angle: float) -> Vector3:
	var c := cos(angle)
	var s := sin(angle)
	return Vector3(direction.x * c + direction.z * s, 0.0, -direction.x * s + direction.z * c)

## PKG _walk_plant_off_the_lip: walks an accepted point further along
## `direction` until it rests on the top's FACE rather than on its lip, and
## returns it at the best top read.
##
## A sphere dropped just short of a face comes to rest on the top EDGE, out over
## the drop, and the body would not fit at the point read from it. STOPS THE
## MOMENT THE READING STOPS IMPROVING, which keeps the point at the lip: DO NOT
## relax it to "no lower", or a wide top reads equal all the way and the point
## walks the full limit inland, out of the walk-up's reach.
static func _walk_off_the_lip(rig: DfProbeRig, at: Vector3, top: float, direction: Vector3, lo: float, hi: float,
		reach: float, limits: DfSpringBoardMoveConfig) -> Vector3:
	var best_at := at
	var best_top := top
	var probe := at
	for i in EDGE_ADVANCE_LIMIT:
		probe = probe + direction * limits.plant_sample_step
		var next := _plant_top(rig, probe, reach, limits)
		if is_nan(next) or next < lo or next > hi or next <= best_top + IMPROVEMENT_EPSILON:
			break
		best_at = probe
		best_top = next
	return Vector3(best_at.x, best_top, best_at.z)

## PKG _plant_top: the world height of the top a sphere dropped onto `at` from
## `reach` above it comes to rest on, or NAN when there is nothing down to a
## tolerance below `at`. On a face this is the surface; resting on an edge it
## reads lower, which the height tolerance absorbs.
##
## A drop that STARTS inside something (a slab over the plant) is no reading: a
## cast here sees straight through what it starts in and would report the top
## under the slab.
static func _plant_top(rig: DfProbeRig, at: Vector3, reach: float, limits: DfSpringBoardMoveConfig) -> float:
	var radius := limits.plant_probe_radius
	var start := Vector3(at.x, at.y + reach + radius + DROP_HEADROOM, at.z)
	if rig.sphere_overlaps(radius, start):
		return NAN
	var end := Vector3(at.x, at.y - limits.plant_height_tolerance, at.z)
	var hit := rig.sphere_cast(radius, start, end)
	return hit.centre.y - radius if hit != null else NAN
