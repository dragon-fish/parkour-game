class_name DfBeamPose
extends RefCounted

# The body on a beam, leaning. Seen from outside the view hardly banks, so this
# pose is what the lean is told by. It grows from the feet up: they stay on
# the beam, the legs lean a little over them, the waist more, the arms most. The low
# arm drops toward the side. The high one's upper arm rises no further than the line
# of the shoulders and its forearm flies up from the elbow. Each part follows at its
# own pace, the forearms loosest. DO NOT drive them all from one angle at one pace,
# or send the hands to places and let the elbows fall out of it: either is a cross
# being tipped over.
#
# Dials, static vars as DfViewNod's: the F1 panel tunes them live.

## Degrees from upright of the legs and the waist at the full lean.
static var LEGS_DEG := 4.0
static var WAIST_DEG := 15.0
## Degrees below level the low side's upper arm drops to at the full lean, and its
## forearm, and above level the high side's forearm flies to. Its upper arm is at
## the waist's lean: in line with the shoulders.
static var LOW_ARM_DEG := 45.0
static var LOW_FOREARM_DEG := 28.0
static var HIGH_FOREARM_DEG := 58.0
## How much of all of it comes early in the lean, as DfBeamView.ROLL_EARLY.
static var EARLY := 1.2
## The share of the waist's lean the neck takes back: a head keeps itself level.
static var HEAD_LEVEL := 0.6
## Degrees the forearms flap by, always and more at the full lean, the share of it
## the upper arms do, and how many times a second.
static var FLAP_DEG := 4.0
static var FLAP_MORE_DEG := 15.0
static var FLAP_UPPER := 0.35
static var FLAP_RATE := 1.3
## Degrees the upper arms and the forearms are brought forward by, seen from the eye:
## straight out to the sides they are past the edge of the picture, and it is by them
## that the lean is told. Under some 25 and 45 no hand is in the picture at all.
static var EYE_UPPER_DEG := 30.0
static var EYE_FOREARM_DEG := 60.0
const EYE_EASE := 0.12
## Seconds the arms take to come up onto the beam and to go down off it: a hand's to a
## wall and from it.
static var ARMS_UP := DfWallTouch.RAISE
static var ARMS_DOWN := DfWallTouch.RELEASE
## Seconds the legs and the waist follow the lean by, and once off the beam.
static var LEGS_EASE := 0.05
static var WAIST_EASE := 0.12
const RELEASE_EASE := 0.09
## The arms are on springs, the forearms' looser: rate, rad/s, and damping, under
## 1 to swing past. The left is a little softer than the right.
static var ARM_RATE := 9.0
static var ARM_DAMPING := 0.7
static var FOREARM_RATE := 11.0
static var FOREARM_DAMPING := 0.35
## Seconds of the upper arm's own swing the forearm is left behind by.
static var FOREARM_WHIP := 0.09
const SOFTER := [0.85, 1.0]
## Degrees above level of an upper arm and a forearm with no lean.
const UPPER_LEVEL := -8.0
const FOREARM_LEVEL := 14.0
const STEP_MOST := 1.0 / 60.0

## Radians, positive to the body's right.
var legs := 0.0
var waist := 0.0
## By side, 0 the left: how far above level each upper arm and forearm points.
var uppers := PackedFloat64Array([deg_to_rad(UPPER_LEVEL), deg_to_rad(UPPER_LEVEL)])
var forearms := PackedFloat64Array([deg_to_rad(FOREARM_LEVEL), deg_to_rad(FOREARM_LEVEL)])
## The lean's share of the full one, -1 to 1, as the body stands aside of the beam by it.
var share := 0.0

var _upper_speed := PackedFloat64Array([0.0, 0.0])
var _forearm_speed := PackedFloat64Array([0.0, 0.0])
var _time := 0.0
## 1 with the arms brought forward for the eye.
var _eye := 0.0

func update(lean: float, seconds: float, outside: bool) -> void:
	var on := not is_nan(lean)
	_eye += ((0.0 if outside else 1.0) - _eye) * _ease(seconds, EYE_EASE)
	share = DfBeamView.share(lean)
	var amount := tanh(EARLY * share) / tanh(EARLY) if EARLY > 0.01 else share
	legs += (deg_to_rad(LEGS_DEG) * amount - legs) * _ease(seconds, LEGS_EASE if on else RELEASE_EASE)
	waist += (deg_to_rad(WAIST_DEG) * amount - waist) * _ease(seconds, WAIST_EASE if on else RELEASE_EASE)
	_time = _time + seconds if on else 0.0
	var flap := deg_to_rad(FLAP_DEG + FLAP_MORE_DEG * absf(share)) if on else 0.0
	for side in 2:
		# 1 with this arm the high one, -1 the low.
		var high := amount * (1.0 if side == 0 else -1.0)
		var upper := lerpf(UPPER_LEVEL, WAIST_DEG if high > 0.0 else -LOW_ARM_DEG, absf(high))
		var forearm := lerpf(FOREARM_LEVEL, HIGH_FOREARM_DEG if high > 0.0 else -LOW_FOREARM_DEG, absf(high))
		var wave := _wave(side)
		var left := minf(seconds, 0.25)
		while left > 1e-6:
			var dt := minf(left, STEP_MOST)
			var rate: float = ARM_RATE * SOFTER[side]
			_upper_speed[side] += (rate * rate * (deg_to_rad(upper) + flap * FLAP_UPPER * wave - uppers[side]) \
				- 2.0 * ARM_DAMPING * rate * _upper_speed[side]) * dt
			uppers[side] += _upper_speed[side] * dt
			rate = FOREARM_RATE * SOFTER[side]
			_forearm_speed[side] += (rate * rate * (deg_to_rad(forearm) + flap * wave - _upper_speed[side] * FOREARM_WHIP - forearms[side]) \
				- 2.0 * FOREARM_DAMPING * rate * _forearm_speed[side]) * dt
			forearms[side] += _forearm_speed[side] * dt
			left -= dt

## An arm's flapping, about -1 to 1, a quarter turn on for `ahead` 1: two waves out
## of step, so neither arm repeats itself or the other.
func _wave(side: int, ahead: float = 0.0) -> float:
	var t := TAU * FLAP_RATE * _time + side * 1.9 + ahead * PI / 2.0
	return 0.65 * sin(t) + 0.35 * sin(t * 1.7 + 0.8)

func idle() -> bool:
	return absf(waist) < 1e-4 and absf(legs) < 1e-4

## Puts the feet on the beam's middle, the hips over them by the legs' lean, and the
## hands out. `feet` is where the body is drawn: aside of the beam by the lean.
func pose_limbs(feet: Vector3, forward: Vector3, right: Vector3, scale: float, arm_rig: DfLegRig, leg_rig: DfLegRig) -> void:
	var p := leg_rig.pose
	var middle := feet - right * (share * DfFootLineMove.LEAN_ASIDE)
	var ankles := [p.world_position(leg_rig.legs[0].foot), p.world_position(leg_rig.legs[1].foot)]
	var hips := p.world_position(leg_rig.pelvis)
	var over := tan(legs) * (hips.y - feet.y)
	p.set_world_position(leg_rig.pelvis, hips + right * (over - (feet - middle).dot(right)))
	var upright := Quaternion(forward, -legs)
	for side in 2:
		var sign := 1.0 if side == 1 else -1.0
		var ankle: Vector3 = ankles[side]
		leg_rig.reach(side, ankle + right * (sign * 0.055 * scale - (ankle - middle).dot(right)), forward)
		# The hips' lean reached the soles.
		leg_rig.turn_foot(side, upright)
	var q := arm_rig.pose
	for side in 2:
		var out := right * (1.0 if side == 1 else -1.0)
		var arm := arm_rig.legs[side]
		var shoulder := q.world_position(arm.thigh)
		var elbow := q.world_position(arm.calf)
		# The forearms go round as they flap, not only up and down.
		var upper_out := _forward(out, forward, EYE_UPPER_DEG)
		var forearm_out := _forward(out, forward, EYE_FOREARM_DEG)
		var upper := (_raised(upper_out, uppers[side]) + forward * 0.12).normalized()
		var forearm := (_raised(forearm_out, forearms[side]) + forward * (0.28 + 0.3 * absf(share) * _wave(side, 1.0))).normalized()
		var to_elbow := upper * shoulder.distance_to(elbow)
		var to_wrist := to_elbow + forearm * elbow.distance_to(q.world_position(arm.foot))
		arm_rig.ways[side] = to_elbow - to_wrist * 0.5
		arm_rig.reach(side, shoulder + to_wrist, forward, true, null, 0.01)
		# The hand trails its forearm, nearer level.
		var current := (q.world_position(arm.ball) - q.world_position(arm.foot)).normalized()
		arm_rig.turn_foot(side, DfLegRig._arc(current, (_raised(forearm_out, forearms[side] * 0.7) + forward * 0.2).normalized()))

## `out` turned level toward the front by `degrees`, as far as the eye is looked from.
func _forward(out: Vector3, forward: Vector3, degrees: float) -> Vector3:
	var angle := deg_to_rad(degrees) * _eye
	return out * cos(angle) + forward * sin(angle)

static func _raised(out: Vector3, angle: float) -> Vector3:
	return out * cos(angle) + Vector3.UP * sin(angle)

static func _ease(seconds: float, time: float) -> float:
	return 1.0 - exp(-seconds / maxf(time, 1e-3))
