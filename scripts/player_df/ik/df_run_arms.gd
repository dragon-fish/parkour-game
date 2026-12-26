class_name DfRunArms
extends RefCounted

# The arms of a run as the eye sees them. A view kept steady for the stomach's sake
# has nothing in it that moves with the stride, and running reads as gliding; the
# hands coming up into it in turn give the stride back.
#
# The clip's own swing is what is carried further: the forward half of it goes higher
# and further out, the back half stays the clip's. DO NOT drive the hands from a
# clock of their own: they then part from the feet and the footsteps.
#
# From the eye only. Dials, static vars as DfViewNod's: the F1 panel tunes them live.

## Metres, on a 1.8 m body, a hand is brought up, forward and out to its side at the
## front of its swing. Under some 0.25 up it stays below the picture; without the way
## out it crosses the middle, where the ground ahead is read.
static var UP := 0.28
static var AHEAD := 0.25
static var OUT := 0.08
## The hands keep their place in the picture as the view tilts. Looking down, less and
## less of it, none by this many degrees: the clip's own hands are in the picture there.
static var GONE_DOWN_DEG := 50.0
## Looking up, a hand comes this many metres higher by these degrees; beyond them all of
## it goes, over so many degrees more. DO NOT keep it for a view of the sky: hands
## flung up before the eyes are an ape's run.
static var MORE_UP := 0.18
static var MORE_UP_DEG := 30.0
static var GONE_UP_OVER_DEG := 15.0
## The speeds, m/s, it begins at and is whole at.
static var FROM_SPEED := 3.0
static var FULL_SPEED := 6.0
## Seconds it comes and goes by.
static var EASE := 0.2
## Where in its swing a hand begins to be carried further and where it is whole: how
## far ahead of the shoulder it is, as a share of the arm's length.
const SWING_BACK := -0.15
const SWING_FRONT := 0.4

var weight := 0.0

func reset() -> void:
	weight = 0.0

## `pitch` is the view's, radians, up positive.
func update(arm_rig: DfLegRig, forward: Vector3, pitch: float, speed: float, running: bool, scale: float, seconds: float) -> void:
	var wanted := smoothstep(FROM_SPEED, maxf(FULL_SPEED, FROM_SPEED + 0.01), speed) if running else 0.0
	weight += (wanted - weight) * (1.0 - exp(-seconds / maxf(EASE, 1e-3)))
	if weight < 1e-3:
		return
	var tilt := rad_to_deg(pitch)
	var kept := 1.0 - clampf(-tilt / maxf(GONE_DOWN_DEG, 0.1), 0.0, 1.0) \
		- smoothstep(MORE_UP_DEG, MORE_UP_DEG + maxf(GONE_UP_OVER_DEG, 0.1), tilt)
	if kept <= 0.0:
		return
	var up := UP + MORE_UP * clampf(tilt / maxf(MORE_UP_DEG, 0.1), 0.0, 1.0)
	var pose := arm_rig.pose
	var right := forward.cross(Vector3.UP)
	for side in 2:
		var arm := arm_rig.legs[side]
		var shoulder := pose.world_position(arm.thigh)
		var elbow := pose.world_position(arm.calf)
		var wrist := pose.world_position(arm.foot)
		var swing := (wrist - shoulder).dot(forward) / arm_rig.length(side)
		var share := smoothstep(SWING_BACK, SWING_FRONT, swing) * weight * kept * scale
		var out := right * (1.0 if side == 1 else -1.0)
		var target := wrist + (Vector3.UP * up + forward * AHEAD + out * OUT) * share
		arm_rig.reach(side, target, forward, true)
		# The hand stays in line with its forearm.
		var before := (wrist - elbow).normalized()
		var after := (pose.world_position(arm.foot) - pose.world_position(arm.calf)).normalized()
		arm_rig.turn_foot(side, DfLegRig._arc(before, after))
