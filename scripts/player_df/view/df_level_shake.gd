class_name DfLevelShake
extends RefCounted

# The level asking the eye to shake: something heavy passing close
# (EffectVolume, through the contract's add_camera_shake()). dfgk has no such
# effect; this is the ME camera's (CameraRig.add_shake()) with its numbers,
# so a level's volume shakes either player alike.
#
# `amplitude` and `frequency` are the ORIGINAL's own numbers, unconverted (a
# Mall train: Amplitude 1500, Frequency 0.003 for one train and 0.005 for the
# other); the two scales turn them into metres and hertz.
# [ME:UNKNOWN] what unit either of the original's numbers is in. They are
# SCALED, not converted, and the scales are dials turned by eye. What survives
# the scaling is the RATIO between two shakes, and that is the part worth being
# faithful to. DO NOT replace the scales with a derivation; there is nothing to
# derive from.
#
# THE LEVEL IS MOVING THE EYE, not the player, so it eases in and out rather
# than switching. A louder shake arriving mid-shake takes over; a quieter one
# does not cut the first one short. Display only: the eye's place, never the aim.

## Metres of eye displacement per unit of the original's Amplitude.
const AMPLITUDE_SCALE := 0.00002
## Hertz per unit of the original's Frequency.
const FREQUENCY_SCALE := 2000.0
## Seconds to reach full strength, and to die away once the hold has run out.
## EASED at both ends: a shake that switches on reads as a dropped frame rather
## than as something passing.
const ATTACK := 0.15
const RELEASE := 0.45

var _amplitude := 0.0
var _frequency := 0.0
var _hold := 0.0
var _strength := 0.0
var _phase := 0.0

func add(amplitude: float, frequency: float, hold: float) -> void:
	if amplitude <= 0.0 or frequency <= 0.0:
		return
	if amplitude >= _amplitude:
		_amplitude = amplitude
		_frequency = frequency
	_hold = maxf(_hold, hold)

## Kills the shake without easing: a respawn, where nothing that was passing
## is passing any more.
func clear() -> void:
	_hold = 0.0
	_strength = 0.0
	_amplitude = 0.0
	_frequency = 0.0
	_phase = 0.0

## The eye's displacement, advanced by `delta`, in the camera's own frame (x
## right, y up). Two axes at rates that do not divide into each other, so the
## eye traces a wandering figure rather than a line: a single sine reads as the
## camera being dragged, not as the ground shaking.
func offset(delta: float) -> Vector3:
	if _hold <= 0.0 and _strength <= 0.0:
		return Vector3.ZERO
	var rising := _hold > 0.0
	_hold = maxf(_hold - delta, 0.0)
	var seconds := ATTACK if rising else RELEASE
	var step := 1.0 if seconds <= 0.0 else delta / seconds
	_strength = clampf(_strength + (step if rising else -step), 0.0, 1.0)
	if _strength <= 0.0:
		clear()
		return Vector3.ZERO
	_phase += delta * _frequency * FREQUENCY_SCALE
	var metres := _amplitude * AMPLITUDE_SCALE * _strength
	return Vector3(sin(_phase * TAU) * metres, sin(_phase * TAU * 1.37 + 1.1) * metres, 0.0)
