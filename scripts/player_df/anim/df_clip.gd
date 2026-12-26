class_name DfClip
extends RefCounted

# One clip of the library on one figure: dfgk mannequin.ts `Clip` and the
# Babylon AnimationGroup it wraps -- where in the clip it is, how fast it runs,
# how much of the pose it has. DfFigure decides all three; this only keeps the
# clock and reads the clip's tracks for the figure's bones.
#
# Times are seconds into the Animation. `from` is where it starts, after the
# head a clip tuning skips (DfClipTuning.starts); `seconds` is what is played
# of it. A looping clip wraps back to `from`; one that does not stops on its
# last frame and holds it: [PKG] KipUp and the lying clips end on the pose they
# leave the body in.

var name := ""
var animation: Animation
var looping := false
## What is played of it, after the skipped head.
var seconds := 0.0
## The time it is started from.
var from := 0.0
## The time it ends at, short of the animation's own end; 0 for that.
var until := 0.0
var weight := 0.0
var time := 0.0
## Running on its clock: started, and not yet run out (a looping clip never does).
var playing := false
var speed_ratio := 1.0
## Per bone the clip moves: [bone, position track, rotation track, scale track],
## -1 for a track it does not have.
var tracks: Array[PackedInt32Array] = []

static func make(p_name: String, p_animation: Animation, skeleton: Skeleton3D, skip: float) -> DfClip:
	var clip := DfClip.new()
	clip.name = p_name
	clip.animation = p_animation
	clip.looping = p_animation.loop_mode != Animation.LOOP_NONE
	clip.from = minf(skip, p_animation.length)
	clip.seconds = p_animation.length - clip.from
	var by_bone := {}
	for t in p_animation.get_track_count():
		var kind := p_animation.track_get_type(t)
		var slot := 1 if kind == Animation.TYPE_POSITION_3D else (2 if kind == Animation.TYPE_ROTATION_3D else (3 if kind == Animation.TYPE_SCALE_3D else 0))
		if slot == 0:
			continue
		var path := p_animation.track_get_path(t)
		if path.get_subname_count() == 0:
			continue
		var bone := skeleton.find_bone(path.get_concatenated_subnames())
		if bone < 0:
			continue
		if not by_bone.has(bone):
			by_bone[bone] = PackedInt32Array([bone, -1, -1, -1])
		var entry: PackedInt32Array = by_bone[bone]
		entry[slot] = t
		by_bone[bone] = entry
	for bone: int in by_bone:
		clip.tracks.append(by_bone[bone])
	return clip

## From the top. A clip asked for again while it is still running starts over.
func start() -> void:
	time = from
	playing = true

func stop() -> void:
	playing = false

## Seconds into what is played of it.
var clip_time: float:
	get:
		return time - from

func advance(dt: float) -> void:
	if not playing:
		return
	time += dt * speed_ratio
	var length := until if until > 0.0 else animation.length
	if looping:
		if seconds <= 0.0:
			time = from
		elif time >= length:
			time = from + fmod(time - from, seconds)
	elif time >= length:
		time = length
		playing = false
