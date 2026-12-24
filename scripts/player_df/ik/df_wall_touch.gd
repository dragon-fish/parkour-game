class_name DfWallTouch
extends RefCounted

# One shoulder's outward fan. All directions are in the mounted body's
# world frame, independent of the camera and the model's import rotation.
const FAN := [0.0, 12.0, 22.5, 36.0, 48.0, 60.0, 75.0, 90.0]
const FRONT := 27.0 * PI / 180.0
const RAISE := 0.32
const RELEASE := 0.45
const CONTACT_GRACE := 0.10
const GLANCE := 0.32
# Time constant of the palm settling along the wall, seconds. Running beside
# one, the hand trails by the speed times this. A dial.
const TRAIL := 0.055

var weight := 0.0
var wrist := Vector3.ZERO
var normal := Vector3.ZERO
var _progress := 0.0
var _remaining := 0.0
var _point := Vector3.ZERO
var _face := Vector3.ZERO
var _offset := Vector3.ZERO
var _facing := Vector3.ZERO
# The fan direction that found the last contact, NAN with none.
var _ray := NAN

func reset() -> void:
	_remaining = 0.0
	_progress = 0.0
	weight = 0.0
	_ray = NAN

## `travel` is how far the drawn body has moved since the last frame, by its own
## feet or by what carries it.
func update(probe: Callable, shoulder: Vector3, center: Vector3, forward: Vector3, out: Vector3,
		length: float, velocity: Vector3, seconds: float,
		travel := Vector3.ZERO) -> void:
	var origin := shoulder + Vector3.UP * (length * 0.04)
	var reach := length * (1.04 if weight > 0.0 else 0.98)
	# A passing post can be in reach for less than the lift time. Begin
	# lifting only if this shoulder will actually pass within arm's reach.
	var lead := (velocity * (RAISE * 0.75)).limit_length(length * 1.7)
	var best := INF
	var ray := NAN
	var point := Vector3.ZERO
	var face := Vector3.ZERO
	for degrees: float in FAN:
		var angle := deg_to_rad(degrees)
		var direction := forward * cos(angle) + out * sin(angle)
		var hit: Array = probe.call(origin, origin + direction * (reach + maxf(0.0, direction.dot(lead))))
		if hit.is_empty():
			continue
		var n: Vector3 = hit[1]
		var at: Vector3 = hit[0]
		if absf(n.y) > 0.35 or n.dot(direction) > -0.25:
			continue
		# Only a nearly head-on surface can take the far hand.
		var frontal := n.dot(-forward) >= cos(FRONT)
		if not frontal and n.dot(out) > -0.25:
			continue
		var target := at + n * (length * 0.05)
		if (target - center).dot(out) < length * 0.15:
			continue
		var distance := target.distance_to(shoulder)
		if distance > length * 0.98:
			var closest := Geometry3D.get_closest_point_to_segment(target, shoulder, shoulder + lead)
			if target.distance_to(closest) > length * 0.94:
				continue
		# Slightly wide in front, slightly ahead when walking alongside.
		var score := distance + length * absf(degrees - (22.5 if frontal else 60.0)) / 105.0
		if score < best:
			best = score
			ray = degrees
			point = target
			face = n
	# Steering can put a narrow post between rays for a few frames.
	# Keep the last world-space aim only while closing on it.
	if best < INF:
		_point = point
		_face = face
		_remaining = CONTACT_GRACE
	else:
		_remaining = maxf(0.0, _remaining - seconds)
		var toward := _point - shoulder
		if toward.dot(forward) <= 0.0 or toward.dot(velocity) <= 0.0 or (_point - center).dot(out) <= 0.0:
			_remaining = 0.0
		point = _point
		face = _face
	# The same ray still on the wall has moved along it with the body, and the
	# hand with it, less the trail its own running leaves. What carries the
	# body (a lift) leaves none. DO NOT leave the trail to the easing below
	# alone: the drawn step and the frame time differ, and the gap shakes.
	if weight > 0.0 and ray == _ray:
		wrist += (travel - velocity * (TRAIL * (exp(seconds / TRAIL) - 1.0))).slide(face)
	_ray = ray
	# Follow the plane without chasing every ray change along it. As
	# contact fades, carry the hand with its own shoulder through turns.
	var frame := Basis(out, Vector3.UP, forward)
	if _remaining > 1e-6:
		var t := 1.0 if weight == 0.0 else 1.0 - exp(-seconds / TRAIL)
		wrist = point + (wrist - point).slide(face) * (1.0 - t)
		normal = normal.lerp(face, t).normalized()
		if best < INF and _progress < 1.0:
			# An uncertain estimate can pause a lift, never reverse it.
			var next := minf(1.0, _progress + seconds / RAISE)
			if next > GLANCE:
				next = minf(next, _lift_limit(probe, shoulder, center, out, length, velocity))
			_progress = maxf(_progress, next)
		_offset = frame.transposed() * (wrist - shoulder)
		_facing = frame.transposed() * normal
	else:
		_progress = maxf(0.0, _progress - seconds / RELEASE)
		wrist = shoulder + frame * _offset
		normal = frame * _facing
	weight = smoothstep(0.0, 1.0, _progress)
	if weight > 0.0:
		wrist = shoulder + (wrist - shoulder).limit_length(length * 0.98)
		wrist += out * maxf(0.0, length * 0.15 - (wrist - center).dot(out))

## Estimate how long the shoulder will stay within reach of a passing
## point. A wall across the path stops the runner, and a continuous wall
## alongside offers fresh contact beyond the point.
func _lift_limit(probe: Callable, shoulder: Vector3, center: Vector3, out: Vector3, length: float, velocity: Vector3) -> float:
	var speed := velocity.length()
	if speed * RAISE <= length:
		return 1.0
	var travel := velocity / speed
	var ahead := maxf(0.0, (_point - shoulder).dot(travel))
	if not (probe.call(center, center + travel * (ahead + length)) as Array).is_empty():
		return 1.0
	var beyond := shoulder + travel * (ahead + speed * RAISE * 0.5)
	var side := out.slide(travel).normalized()
	if not side.is_zero_approx():
		var hit: Array = probe.call(beyond, beyond + side * length)
		if not hit.is_empty() and (hit[1] as Vector3).dot(side) < -0.25:
			return 1.0
	var miss_squared := (_point - shoulder).slide(travel).length_squared()
	var span := 2.0 * sqrt(maxf(0.0, length * length - miss_squared))
	var duration := maxf(length, span) / speed
	return lerpf(GLANCE, 1.0, smoothstep(0.12, RAISE, duration))

## Carry both bend directions onto the current reach axis before blending.
## Projecting a downward pole onto a still-dangling arm can flip the elbow
## as the wrist passes directly below the shoulder.
func elbow_direction(shoulder: Vector3, elbow: Vector3, start: Vector3, target: Vector3, out: Vector3) -> Vector3:
	var pole := Vector3.DOWN + out * 0.45
	if weight >= 1.0:
		return pole
	var line := (target - shoulder).normalized()
	var carry := DfLegRig._arc((start - shoulder).normalized(), line)
	var from := (carry * (elbow - shoulder)).slide(line).normalized()
	var end := (wrist - shoulder).normalized()
	var to := DfLegRig._arc(end, line) * pole.slide(end).normalized()
	if from.is_zero_approx():
		return to
	return from.rotated(line, from.signed_angle_to(to, line) * weight)
