class_name DfImpact
extends RefCounted

# dfgk body/impact.ts: where a shot meets a body, on the parts' hit capsules
# (DfRagdollPose.Part.hits), not on the physics capsules.

## The first distance at which a ray from `from` along the unit `dir` enters the
## capsule from `a` to `b` of `radius`; 0 starting inside it, INF missing it.
static func capsule_entry(from: Vector3, dir: Vector3, a: Vector3, b: Vector3, radius: float) -> float:
	var axis := b - a
	var length := axis.length()
	axis = axis.normalized()
	var offset := from - a
	var along := offset.dot(axis)
	var axial_speed := dir.dot(axis)
	var lateral := offset - axis * along
	var tangent := dir - axis * axial_speed
	var speed2 := tangent.length_squared()
	var dot := lateral.dot(tangent)
	var gap := lateral.length_squared() - radius * radius
	if gap <= 0.0 and along >= 0.0 and along <= length:
		return 0.0
	var disc := dot * dot - speed2 * gap
	if speed2 > 1e-10 and disc >= 0.0:
		var t := (-dot - sqrt(disc)) / speed2
		var y := along + t * axial_speed
		if t >= 0.0 and y >= 0.0 and y <= length:
			return t
	var nearest := INF
	for cap: Vector3 in [a, b]:
		var d := cap - from
		var projection := d.dot(dir)
		var c := d.length_squared() - radius * radius
		if c <= 0.0:
			return 0.0
		if projection > 0.0 and projection * projection >= c:
			nearest = minf(nearest, projection - sqrt(projection * projection - c))
	return nearest

## The part (DfRagdollPose.Part) a ray from `from` along the unit `direction`
## enters first within `range`, each hit capsule grown by `margin`:
## {hit: Part or null, distance, point}. With no part met, distance is `range`
## and point is where the ray ends.
static func first_impact(parts: Array, from: Vector3, direction: Vector3, range: float, margin: float = 0.0) -> Dictionary:
	var hit: Object = null
	for part: DfRagdollPose.Part in parts:
		var t := INF
		for capsule: DfRagdollPose.HitCapsule in part.hits:
			var start := part.position + part.rotation * capsule.a
			var end := part.position + part.rotation * capsule.b
			t = minf(t, capsule_entry(from, direction, start, end, capsule.radius + margin))
		if t < range:
			range = t
			hit = part
	return {hit = hit, distance = range, point = from + direction * range}
