class_name DfStance
extends RefCounted

# Which foot is in front, kept through a change of clip. The library stands, crouches and
# turns on the spot with one foot ahead, always the same; a body that stops with the other
# one there changes feet on the spot, in the length of a fade. So:
# - every clip that stands has its mirror image made here, and the one with the right foot
#   ahead is played;
# - a gait taken over from another goes on from the same point of the step instead of from
#   its first frame, and one begun from standing begins off the foot behind.
#
# The mirror images are made once for a model and shared by its figures.

const MIRRORED := "_Mirrored"
## The clips that stand, or go from standing one way to standing another.
const STANDING: Array[String] = ["Idle", "Crouch_Idle", "Crouch_Enter", "Crouch_Exit", "Turn90_L", "Turn90_R"]
const GAITS: Array[String] = ["Walk_Fwd", "Jog_Fwd", "Sprint", "Crouch_Fwd"]
## Frames a second the mirror images are written at.
const RATE := 30.0
## The foot that will be ahead this many seconds on is the one to stand on: a foot on its
## way forward is let go on.
const LOOK_AHEAD := 0.1
## Metres in the skeleton's space under which neither foot is ahead, and the last one that
## was stays.
const LEVEL := 0.05

static var _made := {}

## 1 with the left foot ahead, -1 the right.
var lead := 1
var _feet := PackedInt32Array()
var _gap := NAN
var _coming := 0.0
## Clip name -> which foot it starts with ahead, as `lead`.
var _starts := {}
## Gait -> the share of its cycle at which the left foot is furthest ahead.
var _peaks := {}
## The widest the feet get apart in the sprint, in the skeleton's space.
var _widest := 1.0

## `sample` (clip, time) puts a clip's pose on `pose`; `motion` is the scale it puts on
## positions; `names` the bones'.
func build(key: String, clips: Dictionary, names: PackedStringArray, pose: DfPoseBuffer, motion: float, sample: Callable) -> void:
	_feet = PackedInt32Array([names.find("LeftFoot"), names.find("RightFoot")])
	if _feet[0] < 0 or _feet[1] < 0:
		return
	if not _made.has(key):
		var made := {clips = {}, starts = {}, peaks = {}}
		for name in STANDING:
			if clips.has(name):
				var clip: DfClip = clips[name]
				sample.call(clip, clip.from)
				made.starts[name] = 1 if _gap_of(pose) >= 0.0 else -1
				made.clips[name + MIRRORED] = _mirror(clip, names, pose, motion, sample)
		for name in GAITS:
			if clips.has(name):
				made.peaks[name] = _peak(clips[name], pose, sample)
		made.widest = _wide(clips["Sprint"], pose, sample) if clips.has("Sprint") else 1.0
		_made[key] = made
	var found: Dictionary = _made[key]
	_starts = found.starts
	_peaks = found.peaks
	_widest = found.widest
	for name: String in found.clips:
		var source: DfClip = clips[name.trim_suffix(MIRRORED)]
		var clip := DfClip.new()
		clip.name = name
		clip.animation = found.clips[name].animation
		clip.tracks = found.clips[name].tracks
		clip.looping = source.looping
		clip.seconds = clip.animation.length
		clips[name] = clip

## Reads the feet off the pose just sampled.
func watch(pose: DfPoseBuffer, seconds: float) -> void:
	if _feet.is_empty() or _feet[0] < 0 or seconds <= 0.0:
		return
	var gap := _gap_of(pose)
	_coming = gap + ((gap - _gap) / seconds * LOOK_AHEAD if not is_nan(_gap) else 0.0)
	_gap = gap

## The feet's distance along the body in the pose just sampled, a share of the sprint's
## widest; the left foot ahead positive.
func stride() -> float:
	return 0.0 if is_nan(_gap) else _gap / _widest

## The clip that stands as the feet are: `name` or its mirror image. A turn on the spot
## changes sides with the image, to go the same way round.
func standing(name: String, playing: DfClip) -> String:
	if not _starts.has(name):
		return name
	if playing != null and base(playing.name) == name:
		return playing.name
	if absf(_coming) > LEVEL:
		lead = 1 if _coming > 0.0 else -1
	if int(_starts[name]) == lead:
		return name
	if name == "Turn90_L":
		return "Turn90_R" + MIRRORED
	if name == "Turn90_R":
		return "Turn90_L" + MIRRORED
	return name + MIRRORED

## Where gait `next` goes on from `playing`, seconds; -1 for from its start.
func taken_up_at(next: DfClip, playing: DfClip) -> float:
	if playing == null or not _peaks.has(next.name):
		return -1.0
	var step := 0.0
	if _peaks.has(playing.name):
		step = playing.time / playing.animation.length - float(_peaks[playing.name])
	elif _starts.has(base(playing.name)):
		step = 0.0 if _gap >= 0.0 else 0.5
	else:
		return -1.0
	return fposmod(step + float(_peaks[next.name]), 1.0) * next.animation.length

static func base(name: String) -> String:
	return name.trim_suffix(MIRRORED)

func _gap_of(pose: DfPoseBuffer) -> float:
	return pose.global_pose(_feet[0]).origin.z - pose.global_pose(_feet[1]).origin.z

## The phase of the step's own frequency in the feet's distance: the furthest frame alone
## jumps about where a foot lingers.
func _peak(clip: DfClip, pose: DfPoseBuffer, sample: Callable) -> float:
	var across := Vector2.ZERO
	for i in 24:
		var share := float(i) / 24.0
		sample.call(clip, clip.animation.length * share)
		across += Vector2(cos(share * TAU), sin(share * TAU)) * _gap_of(pose)
	return fposmod(across.angle() / TAU, 1.0)

func _wide(clip: DfClip, pose: DfPoseBuffer, sample: Callable) -> float:
	var most := 1e-3
	for i in 24:
		sample.call(clip, clip.animation.length * float(i) / 24.0)
		most = maxf(most, absf(_gap_of(pose)))
	return most

## `clip` seen in a mirror: each bone takes its opposite's turn from rest, reflected across
## the body's middle (the skeleton's X). Turns are taken from REST in the skeleton's space,
## so the two sides' bones need not have mirrored axes of their own.
func _mirror(clip: DfClip, names: PackedStringArray, pose: DfPoseBuffer, motion: float, sample: Callable) -> Dictionary:
	var count := names.size()
	var opposite := PackedInt32Array()
	for i in count:
		var other := names[i]
		if other.begins_with("Left"):
			other = "Right" + other.trim_prefix("Left")
		elif other.begins_with("Right"):
			other = "Left" + other.trim_prefix("Right")
		var at := names.find(other)
		opposite.append(at if at >= 0 else i)
	pose.reset()
	var rest: Array[Quaternion] = []
	for i in count:
		rest.append(pose.global_pose(i).basis.get_rotation_quaternion())
	var animation := Animation.new()
	animation.length = clip.animation.length - clip.from
	var tracks: Array[PackedInt32Array] = []
	for entry in clip.tracks:
		var b := opposite[entry[0]]
		var made := PackedInt32Array([b, -1, -1, -1])
		# Only what is on the middle line travels; a limb's bones turn.
		for slot in [1, 2]:
			if entry[slot] < 0 or (slot == 1 and b != entry[0]):
				continue
			made[slot] = animation.add_track(Animation.TYPE_POSITION_3D if slot == 1 else Animation.TYPE_ROTATION_3D)
			animation.track_set_path(made[slot], NodePath("Skeleton:" + names[b]))
		tracks.append(made)
	var frames := maxi(ceili(animation.length * RATE), 1)
	var turned: Array[Quaternion] = []
	turned.resize(count)
	for f in frames + 1:
		var t := animation.length * float(f) / float(frames)
		sample.call(clip, clip.from + t)
		for i in count:
			var from := opposite[i]
			var turn := pose.global_pose(from).basis.get_rotation_quaternion() * rest[from].inverse()
			turned[i] = (Quaternion(turn.x, -turn.y, -turn.z, turn.w) * rest[i]).normalized()
		for made in tracks:
			var b := made[0]
			var p := pose.parent[b]
			var above := turned[p] if p >= 0 else Quaternion.IDENTITY
			if made[2] >= 0:
				animation.rotation_track_insert_key(made[2], t, (above.inverse() * turned[b]).normalized())
			if made[1] >= 0:
				var held := pose.global_pose(p) if p >= 0 else Transform3D.IDENTITY
				var place := held.basis.get_rotation_quaternion() * pose.position[b]
				place.x = -place.x
				animation.position_track_insert_key(made[1], t, above.inverse() * place / motion)
	return {animation = animation, tracks = tracks}
