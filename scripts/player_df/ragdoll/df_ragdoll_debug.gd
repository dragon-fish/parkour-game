class_name DfRagdollDebug
extends RefCounted

# dfgk body/ragdoll-debug.ts: a doll's collision capsules (cyan) and, at each
# joint, its parent's X, Y and Z axes (red, green, blue) with the sector each
# allows, started along the limb as it lies in the bind pose.

const SHELL := Color(0.12, 1.0, 0.95, 0.88)
const AXES: Array[Color] = [Color(1.0, 0.22, 0.18), Color(0.6, 1.0, 0.15), Color(0.36, 0.52, 1.0)]
const AXIS_VECTORS: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]

static func _arc(draw: DfDebugDraw, center: Vector3, u: Vector3, v: Vector3, start: float, stop: float, colour: Color, sector: bool = false) -> void:
	var steps := ceili((stop - start) / 15.0)
	var points: Array = [center] if sector else []
	for i in steps + 1:
		var angle := deg_to_rad(start + (stop - start) * i / steps)
		points.append(center + u * cos(angle) + v * sin(angle))
	if sector:
		points.append(center)
	draw.polyline(points, colour)

static func capsule(draw: DfDebugDraw, center: Vector3, half: Vector3, radius: float, colour: Color) -> void:
	var dir := half.normalized() if half.length_squared() > 0.0 else Vector3.UP
	var u := dir.cross(AXIS_VECTORS[0] if absf(dir.y) > 0.9 else AXIS_VECTORS[1]).normalized() * radius
	var v := dir.cross(u)
	var a := center - half
	var b := center + half
	for cap: Vector3 in [a, b]:
		_arc(draw, cap, u, v, 0.0, 360.0, colour)
	for side: Vector3 in [u, v]:
		var pole := dir * radius
		_arc(draw, a, side, pole, -180.0, 0.0, colour)
		_arc(draw, b, side, pole, 0.0, 180.0, colour)
		draw.line(a + side, b + side, colour)
		draw.line(a - side, b - side, colour)

static func draw_doll(draw: DfDebugDraw, doll: DfRagdoll) -> void:
	for i in doll.pose.parts.size():
		var part := doll.pose.parts[i]
		var body := doll.bodies[i]
		var turn := body.global_basis.get_rotation_quaternion()
		capsule(draw, body.global_position, turn * part.end, part.radius, SHELL)
		if part.parent < 0:
			continue
		var parent := doll.bodies[part.parent]
		var frame := parent.global_basis.get_rotation_quaternion()
		var pivot := parent.global_position + frame * part.a
		var size := part.radius * 1.4
		for k in 3:
			var lo: float = part.limits[k][0]
			var hi: float = part.limits[k][1]
			var axis := frame * AXIS_VECTORS[k]
			draw.line(pivot, pivot + axis * (size * 0.65), AXES[k])
			if lo == hi:
				continue
			var bind := frame * -part.b
			var ray := bind - axis * bind.dot(axis)
			if ray.length() < 0.015:
				ray = frame * AXIS_VECTORS[(k + 1) % 3]
			ray = ray.normalized() * size
			_arc(draw, pivot, ray, axis.cross(ray), lo, hi, AXES[k], true)
