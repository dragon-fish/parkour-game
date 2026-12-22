class_name DfDamageCamera
extends RefCounted

# dfgk engine/player/damage-camera.ts: a blow that does not kill kicks the
# view the way it was pushed, and the kick comes back. Display only: the aim,
# the body's yaw and its velocity are never written.
#
# THE DIRECTION IS SAMPLED AT THE IMPACT, against the view the body had then.
# DO NOT resolve it against the current view each frame: turning afterwards
# would reverse a kick in progress.
#
# An explosion's kick rings on (an oscillating aftershock); anything else is a
# single flick. A paused frame (zero seconds) does not advance it. The chase
# view takes 45% of it.

## The most pulses kept at once; the oldest goes for a new one.
const MAX_PULSES := 6
## The largest kick, radians, and the impulse at which a hit has half of it:
## a large impulse saturates, so a close blast cannot take over the view.
const STRENGTH := 5.0 * PI / 180.0
const HALF_STRENGTH_IMPULSE := 65.0

var _pulses: Array[Dictionary] = []

func reset() -> void:
	_pulses.clear()

## A hit pushing the body by `impulse` (world space, its length the strength),
## scaled by `shake` (0 is no kick), on a view at `yaw` and `pitch`. `blast` for
## an explosion.
func hit(blast: bool, impulse: Vector3, shake: float, yaw: float, pitch: float) -> void:
	var magnitude := impulse.length()
	if magnitude == 0.0 or shake <= 0.0:
		return
	var x := impulse.x
	var y := impulse.y
	var z := impulse.z
	var horizontal := x * sin(yaw) + z * cos(yaw)
	var right := x * cos(yaw) - z * sin(yaw)
	var up := y * cos(pitch) + horizontal * sin(pitch)
	var back := horizontal * cos(pitch) - y * sin(pitch)
	var strength := STRENGTH * minf(1.0, shake * magnitude / (HALF_STRENGTH_IMPULSE + magnitude))
	if _pulses.size() == MAX_PULSES:
		_pulses.pop_front()
	_pulses.append({age = 0.0, blast = blast, strength = strength,
		right = right / magnitude, up = up / magnitude, back = back / magnitude})

## Advances the kicks by `seconds` and returns what to lay over the view:
## Vector3(yaw, pitch, roll), radians.
func update(seconds: float, outside: bool) -> Vector3:
	var yaw := 0.0
	var pitch := 0.0
	var roll := 0.0
	for i in range(_pulses.size() - 1, -1, -1):
		var pulse: Dictionary = _pulses[i]
		var blast: bool = pulse.blast
		var attack := 0.055 if blast else 0.03
		# The first step also covers time before the hit: capped at the attack,
		# so a slow frame does not skip the peak.
		pulse.age += minf(seconds, attack) if pulse.age == 0.0 else seconds
		var t: float = pulse.age
		var duration := 0.56 if blast else 0.24
		if t >= duration:
			_pulses.remove_at(i)
			continue
		var rise := minf(1.0, t / attack)
		var decay := minf(1.0, (duration - t) / (duration - attack))
		var peak: float = pulse.strength * rise * (2.0 - rise) * decay * decay
		var phase := maxf(0.0, t - attack) * 2.0 * PI
		var kick := peak * (cos(phase * 6.0) if blast else 1.0)
		yaw -= pulse.right * kick
		pitch += (pulse.up + 0.65 * pulse.back) * kick
		roll -= pulse.right * 0.65 * kick
		if blast:
			pitch += peak * 0.24 * sin(phase * 8.2)
	var gain := (0.45 if outside else 1.0) * STRENGTH / maxf(STRENGTH, Vector3(yaw, pitch, roll).length())
	return Vector3(yaw * gain, pitch * gain, roll * gain)
