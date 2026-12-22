class_name DfStrideWarp
extends RefCounted

# dfgk body/stride-warp.ts: a locomotion clip's steps lengthened or shortened
# along the way of travel until its planted feet keep pace with the ground, the
# legs bent to reach them by DfLegRig. The cadence is left as the play rate set
# it while the stride can make up the difference; past the stride's bounds the
# play rate takes the rest, within CADENCE.
#
# On by default (`enabled`); off, the figure is exactly the clips.
#
# Its dials are static vars, as dfgk's are one shared object: the F1 panel
# (DfPanelDials) tunes them live. Not read once into anything.

## The shortest a stride is made, as a share of the clip's.
static var MIN := 0.5
## The longest. Past this the feet slide again; further, a sidestep's legs split
## or cross absurdly.
static var MAX := 1.3
## How far the hips may sink so the legs reach a lengthened stride, metres on
## the figure as modelled.
static var PELVIS_DROP := 0.12
## The most the cadence may quicken (or slow) past the play rate's own to make
## up what the stride cannot. ME moves far faster than the clips were authored
## for (a 2.88 m/s crouch, a 2 m/s sidestep on a 0.6 m/s clip): made up in full
## by the cadence, the feet patter comically. Past this the feet slide.
static var CADENCE := 1.25
## Easing of the stretch and the sink, seconds.
static var EASE_TIME := 0.1
## Under this the body is all but standing and nothing is stretched, m/s.
const MOVING := 0.3
## A planted ball is within this of its lowest point in the clip, metres at the
## figure's size.
const PLANTED_WITHIN := 0.04
## Babylon's glTF loader keys clips at 60 frames a second; dfgk samples a clip
## at twice its frame count.
const MEASURE_FPS := 60.0

var enabled := true
## The stretch applied this frame, 1 for none.
var ratio := 1.0
## m/s each locomotion clip travels at as authored, by clip name.
var authored := {}
## The share of the clip's stride the legs drawn actually take: 1 for the
## figure, less for a worn body with shorter legs. Its feet go where the
## figure's do, so the figure's own stride is shortened, its feet are put on the
## ground there, and the cadence quickens to make up the distance. DO NOT
## shorten the worn body's steps after the feet are placed: they come down off
## the ground the feet were placed on, into a stair's riser.
var legs := 1.0

## Speeds measured per clip library, by the library's key: measuring samples
## every locomotion clip a hundred times over.
static var _measured := {}

## How fast each looping locomotion clip travels as authored: the speed its
## planted balls sweep back against the figure, m/s at the figure's size.
## `sample` poses `pose` at a clip's time; `in_root` is the skeleton in the
## figure's root, `unit` the figure's scale.
##
## DO NOT take the lower of the two balls as the planted one: in a run both are
## in the air for much of the cycle, and a ball swinging through low halves the
## measured speed. A ball counts as planted only within a few centimetres of its
## own lowest point.
func measure(key: String, clips: Dictionary, family: Callable, sample: Callable, pose: DfPoseBuffer,
		in_root: Transform3D, unit: float, balls: PackedInt32Array) -> void:
	# What counts as planted is metres at the figure's size: the size is part of the key.
	key = "%s@%.6f" % [key, unit]
	if _measured.has(key):
		authored = (_measured[key] as Dictionary).duplicate()
		return
	for name: String in clips:
		var clip: DfClip = clips[name]
		if not clip.looping or not family.call(name):
			continue
		var length := clip.animation.length
		var frames := maxi(roundi(length * MEASURE_FPS * 2.0), 8)
		# Two arrays, not an Array of them: a packed array taken out of an Array
		# is a copy, and appending to it appends to nothing kept.
		var left := PackedVector3Array()
		var right := PackedVector3Array()
		for i in frames + 1:
			sample.call(clip, length * float(i) / float(frames))
			left.append(in_root * pose.global_pose(balls[0]).origin)
			right.append(in_root * pose.global_pose(balls[1]).origin)
		var paths := [left, right]
		var dt := length / float(frames)
		var sweep := 0.0
		var n := 0
		for path: PackedVector3Array in paths:
			var lowest := INF
			for p in path:
				lowest = minf(lowest, p.y)
			for i in range(1, path.size()):
				if (path[i].y - lowest) * unit > PLANTED_WITHIN or (path[i - 1].y - lowest) * unit > PLANTED_WITHIN:
					continue
				sweep += Vector2(path[i].x - path[i - 1].x, path[i].z - path[i - 1].z).length() / dt
				n += 1
		if n > 0:
			authored[name] = sweep / float(n) * unit
	_measured[key] = authored.duplicate()

## The play rate for `clip`, changed only by what the stride cannot make up
## within its bounds: raised when even the longest stride falls short of
## `speed`, lowered when even the shortest overshoots it, by no more than
## CADENCE either way. Within the bounds the cadence stays as `rate` set it.
func rate(clip: String, p_rate: float, speed: float, grounded: bool) -> float:
	var measured: float = authored.get(clip, 0.0)
	if not enabled or not grounded or speed <= MOVING or measured == 0.0:
		return p_rate
	var travel := measured * legs
	var wanted := minf(maxf(p_rate, speed / (travel * MAX)), speed / (travel * MIN))
	return minf(maxf(wanted, p_rate / CADENCE), p_rate * CADENCE)

## The stretch for this frame, eased, after the clips have posed the bones; 1
## for none. `clips` are the clips on the bones.
func stretch(clips: Array[DfClip], speed: float, grounded: bool, seconds: float) -> float:
	# What the clips on the bones travel at, as they are playing: each at its own rate.
	var travel := 0.0
	var measured := 0.0
	var total := 0.0
	for clip in clips:
		if clip.weight <= 0.0:
			continue
		total += clip.weight
		if not authored.has(clip.name):
			continue
		travel += clip.weight * float(authored[clip.name]) * legs * clip.speed_ratio
		measured += clip.weight
	var wanted := 1.0
	if enabled and grounded and speed > MOVING and measured > 0.0 and travel > 0.0:
		var s := clampf(speed / (travel / measured), MIN, MAX)
		# A clip with no measured speed on the bones (a turn, a landing) is left as it is.
		wanted = 1.0 + (s * legs - 1.0) * (measured / total)
	var k := 1.0 - exp(-seconds / EASE_TIME) if EASE_TIME > 0.0 else 1.0
	ratio += (wanted - ratio) * k
	if absf(ratio - 1.0) < 1e-3:
		ratio = 1.0
	return ratio
