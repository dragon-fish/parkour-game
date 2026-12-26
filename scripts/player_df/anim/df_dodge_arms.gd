class_name DfDodgeArms
extends RefCounted

# The arms of a side jump as the eye sees them. The clip tells the jump with the lean and
# the legs and keeps both hands out of the picture, which then slides sideways with
# nothing in it that jumped. The arms are the sideways run's instead: in it the hand on
# the side the body goes to swings up before the eye and down again, and half its cycle
# is as long as the jump. DfRunArms lifts them as it does a run's.
#
# From the eye only: seen from outside, the clip's own arms are the better ones.
#
# Dials, static vars as DfViewNod's: the F1 panel tunes them live.

## How fast the swing goes, against the run's own.
static var RATE := 1.0
## Seconds the arms take from the clip's own to the run's, and back.
static var COME := 0.06
static var GO := 0.12

## How much further than a run's the hand is lifted: the lean of the jump carries it
## down and back.
static var LIFT := 1.7

## Per side, left first: the clip, and where in its cycle that side's hand is at its
## lowest before it comes up. The two clips are not mirrors of each other.
const CLIPS := ["Jog_Left", "Jog_Right"]
const LOW := [0.12, 0.67]
## The share of the cycle from there up and down again; the arms wait at its end.
const SWING := 0.5

var weight := 0.0
var _side := -1
var _phase := 0.0
var _under_way := false
## Per side {clip, tracks: [bone, rotation track]}.
var _arms: Array[Dictionary] = []

func build(clips: Dictionary, bones: Array) -> void:
	for name: String in CLIPS:
		if not clips.has(name):
			_arms.clear()
			return
		var clip: DfClip = clips[name]
		var tracks: Array = []
		for entry in clip.tracks:
			if entry[2] >= 0 and entry[0] in bones:
				tracks.append([entry[0], entry[2]])
		_arms.append({clip = clip, tracks = tracks})

## `going` is the way of the side jump under way, 1 right, -1 left, 0 for none.
func update(going: int, outside: bool, seconds: float) -> void:
	if _arms.is_empty():
		return
	if going != 0:
		var side := 1 if going > 0 else 0
		if not _under_way or side != _side:
			_side = side
			_phase = 0.0
		_phase = minf(_phase + seconds * RATE / (_arms[side].clip as DfClip).animation.length, SWING)
	_under_way = going != 0
	var wanted := 1.0 if _under_way and not outside else 0.0
	weight += (wanted - weight) * (1.0 - exp(-seconds / maxf(COME if wanted > 0.0 else GO, 1e-3)))

## Where `clip`, begun now, goes on from the swing the arms are in; -1 when it does not.
func goes_on_at(clip: DfClip) -> float:
	if weight < 0.5 or _side < 0 or clip != _arms[_side].clip:
		return -1.0
	return fposmod(float(LOW[_side]) + _phase, 1.0) * clip.animation.length

## The running arms' lift, for the arms as they are now.
func lift() -> float:
	return lerpf(1.0, LIFT, weight)

func overlay(pose: DfPoseBuffer) -> void:
	if weight < 1e-3 or _side < 0:
		return
	var animation: Animation = _arms[_side].clip.animation
	var t := fposmod(float(LOW[_side]) + _phase, 1.0) * animation.length
	for track in _arms[_side].tracks:
		var b: int = track[0]
		pose.set_rotation(b, pose.rotation[b].slerp(animation.rotation_track_interpolate(track[1], t), weight))
