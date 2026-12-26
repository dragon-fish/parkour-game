class_name DfLeap
extends RefCounted

# A jump at a run: the foot on the ground drives back, the other knee goes forward and
# the arms cross them. The library's own jump throws both arms and both legs out to the
# sides, which out of a run is an ape's.
#
# The pose is the sprint's own, from its longest stride on: Leap_L pushes off the left
# foot, Leap_R the right, half a cycle on. It is played toward the other foot's footfall
# to be there as the body lands (DfCharacter.time_to_land), and the run is taken up
# again from it. On top the limbs are thrown open at once and then drawn slowly in: DO
# NOT hold them open through the flight, a body lets go of a push as soon as it is made,
# and one that does not is a statue.
#
# A body that runs off an edge pushed off nothing: no arm and no back leg is thrown. The
# front leg goes out a little and then treads back and down all the way, to be under the
# body with its weight on it as the ground comes. DO NOT hold a pose there however right
# it looks still: the tread is what makes it a step.
#
# A spring board is run up, one foot on each plant (step_on()), and leapt from off the
# second.
#
# Dials, static vars as DfViewNod's: the F1 panel tunes them live.

## Degrees, at the most open: the front thigh forward, its knee bent, the back thigh
## and arm back, the front arm forward.
static var FRONT_THIGH_DEG := 30.0
static var FRONT_KNEE_DEG := 12.0
static var BACK_THIGH_DEG := 16.0
static var FRONT_ARM_DEG := 28.0
static var BACK_ARM_DEG := 22.0
## Seconds the legs take to pass each other when the jump comes with the pushing foot only
## just down, as each of a string of jumps does; less by how far on the step already is.
## DO NOT blend across instead: the legs change sides in an instant.
static var PASS_TIME := 0.3
## Seconds to the most open, and the share of it left by the landing.
static var OPEN_TIME := 0.13
static var KEPT := 0.15
## How far open each step up a spring board is thrown, against the throw that ends it.
static var BOARD_PUSH := 0.8
## Run off an edge: how far out the front leg goes, a share of a leap's, from a stride no
## wider than half the run's widest; and from the widest, which is out already and comes
## back sooner. The seconds it takes from the first, and the share of the running arms'
## lift left for the eye.
static var EDGE_OUT := 0.5
static var EDGE_OUT_WIDE := 0.25
static var EDGE_OUT_TIME := 0.2
static var EDGE_LIFT := 0.5
## How late the foot reaches down for the ground: 1 evenly over the flight, more later.
static var REACH_LATE := 1.6
## Metres under where the flight began by which the limbs are in and the foot is down,
## ground in sight or none. DO NOT wait on the landing alone: off a tall building it is
## seconds away, and the body falls wide open until it is out of control all at once.
static var GATHERED_BY := 6.0
## Degrees less the front arm goes forward seen from the eye, where it is lifted
## already (DfRunArms), and the share of that lift gone by the landing. The push has to
## be the highest the hand comes: the eye has little else to know it by.
static var EYE_ARM_LESS_DEG := 16.0
static var EYE_LIFT_LESS := 0.35
## A leap across the way the body faces: the most the hips turn to it, degrees, and the
## share of that the chest turns with them.
static var HIPS_TURN_DEG := 60.0
static var CHEST_SHARE := 0.35
## The speed, m/s, a jump or a walk off an edge is a leap from.
static var FROM_SPEED := 3.6

## The sprint's times, as shares of its cycle: the left foot's push at its longest
## stride and the right foot's fall. The right's push is half a cycle on.
const STRIDE := 0.34
const FALL := 0.515
## Where the right foot is under the body with the weight on it.
const STAND := 0.64
## Where the tread off an edge ends, by the foot that left it: the other all but under the
## body. The sprint's two steps are not alike, so neither are these.
const TREAD: Array[float] = [0.64, 0.58]
const NAMES := ["Leap_L", "Leap_R"]
const RELEASE_EASE := 0.08
## Seconds a pushed leap takes to go over to the tread.
const TREAD_TIME := 0.4
## Seconds between looks at where the flight comes down.
const LOOK_AHEAD_EVERY := 0.1

## The foot that pushed off, 0 the left; -1 with no leap.
var foot := -1

## How far through the flight, 0 to 1.
var progress := 0.0

## The share of the running arms' lift kept, for the eye.
var lift := 1.0
## The share of the hips' turn the chest has now.
var chest_share := 0.0

## 1 for a leap that was pushed off, 0 for a run off an edge.
var _push := 1.0
## The share of the clip the legs pass to before it waits on the flight.
var _held := 0.0
## Off an edge: how far out the front leg is to go and is, shares of a leap's.
var _out := 0.0
var _out_time := 0.0
var _front := 0.0
var _front_side := 0
## On a spring board: the step under way, the sprint's times it goes between, how long
## it takes and how far on it is.
var _board := ""
var _board_from := 0.0
var _board_to := 0.0
var _board_time := 0.0
var _board_for := 0.0

## No ground in sight before the limbs have to be in, and how far the pushed leap has
## gone over to an edge's tread for it, 0 to 1.
var _bottomless := false
var _tread := 0.0
var _time := 0.0
var _remaining := 0.0
var _look_in := 0.0
var _opened_at := 0.0
## How far open, 0 to 1, off each foot: one goes while the other comes.
var _open := PackedFloat64Array([0.0, 0.0])
## The legs passing: seconds of it, the sprint's time it starts at, and how far through
## the flight it ended.
var _pass := 0.0
var _pass_from := 0.0
var _passed_at := 0.0
var _bones: Array = []

## Cuts the two leaps out of `clips`' sprint; `bones` is the figure's by name.
func build(clips: Dictionary, bones: Dictionary) -> void:
	if not clips.has("Sprint"):
		return
	var sprint: DfClip = clips["Sprint"]
	var cycle := sprint.animation.length
	for side in 2:
		var leap := DfClip.new()
		leap.name = NAMES[side]
		leap.animation = sprint.animation
		leap.tracks = sprint.tracks
		leap.from = cycle * (STRIDE + 0.5 * side)
		leap.until = minf(cycle * (FALL + 0.5 * side), cycle)
		leap.seconds = leap.until - leap.from
		clips[leap.name] = leap
	for side: String in ["Left", "Right"]:
		var row := []
		for limb: String in ["UpperLeg", "LowerLeg", "UpperArm"]:
			row.append(bones.get(side + limb, -1))
		_bones.append(row)

## The foot a body running on `playing` pushes off with now, by where the sprint is.
func pushing_foot(playing: DfClip) -> int:
	if playing == null:
		return 0
	# Straight out of another leap: the foot that one came down on, or is still leaving.
	if playing.name in NAMES:
		var left := NAMES.find(playing.name)
		return 1 - left if progress > 0.5 else left
	if playing.name != "Sprint":
		return 0
	return 0 if fposmod(playing.time / playing.animation.length, 1.0) < FALL else 1

## A leap begins, off `side`, from where `playing` has the legs.
## `stride` is how far apart the feet are, a share of the run's widest.
func begin(side: int, playing: DfClip, pushed := true, stride := 0.0) -> void:
	foot = side
	_push = 1.0 if pushed else 0.0
	_pass = 0.0
	_passed_at = 0.0
	_held = 0.0
	var wide := clampf((absf(stride) - 0.5) / 0.5, 0.0, 1.0)
	_out = lerpf(EDGE_OUT, EDGE_OUT_WIDE, wide)
	_out_time = EDGE_OUT_TIME * lerpf(1.0, 0.5, wide)
	if playing != null and (playing.name == "Sprint" or playing.name in NAMES):
		var cycle := playing.animation.length
		_pass_from = fposmod(playing.time, cycle)
		var widest := cycle * (STRIDE + 0.5 * side)
		if not pushed:
			# Never back from where the step already is.
			_held = clampf((_pass_from - widest) / (cycle * (FALL - STRIDE)), 0.0, 1.0)
			widest += cycle * (FALL - STRIDE) * _held
		# Past the stride there is nothing to pass through.
		_pass = PASS_TIME * clampf((widest - _pass_from) / (cycle * (0.5 + STRIDE - FALL)), 0.0, 1.5)
	_time = 0.0
	progress = 0.0
	_look_in = 0.0
	_opened_at = 0.0
	_bottomless = false
	_tread = 0.0

## The step `phase` of a spring board begins, `seconds` long, on from where `playing` has
## the legs: the next foot comes down on the plant as the body gets there.
func step_on(phase: String, playing: DfClip, seconds: float) -> void:
	if phase == _board:
		return
	_board = phase
	if phase == "" or playing == null or playing.name != "Sprint":
		_board_for = 0.0
		return
	var cycle := playing.animation.length
	_board_from = playing.time / cycle
	# The next of the two, and not one all but come already.
	_board_to = STAND + 0.5 * ceilf((_board_from + 0.2 - STAND) / 0.5)
	_board_time = 0.0
	_board_for = maxf(seconds, 1e-3)

func end() -> void:
	foot = -1

## `time_to_land` is asked for the seconds left of the flight, `time_to_fall` for those
## until it is a number of metres under where it began.
func update(seconds: float, time_to_land: Callable, time_to_fall: Callable) -> void:
	var kept := 1.0
	if foot >= 0:
		kept = 1.0 - EYE_LIFT_LESS * progress if _push > 0.0 else EDGE_LIFT
	lift += (kept - lift) * (1.0 - exp(-seconds / RELEASE_EASE))
	chest_share += ((CHEST_SHARE if foot >= 0 else 0.0) - chest_share) * (1.0 - exp(-seconds / RELEASE_EASE))
	for side in 2:
		if side != foot:
			_open[side] *= exp(-seconds / RELEASE_EASE)
	if foot < 0 or _push > 0.0:
		_front *= exp(-seconds / RELEASE_EASE)
	else:
		_front_side = 1 - foot
	_board_time += seconds
	if _board_for > 0.0:
		# The foot not on its way to the plant is the one that pushed.
		var pushing := 0 if is_equal_approx(fposmod(_board_to, 1.0), STAND) else 1
		_open[pushing] = maxf(_open[pushing], BOARD_PUSH * sin(PI * minf(_board_time / _board_for, 1.0)))
	if foot < 0:
		return
	_time += seconds
	_look_in -= seconds
	_remaining -= seconds
	if _look_in <= 0.0:
		_look_in = LOOK_AHEAD_EVERY
		var landing: float = time_to_land.call()
		var deep: float = time_to_fall.call(GATHERED_BY)
		_bottomless = deep < landing
		_remaining = minf(landing, deep)
	# A footfall is a wide step: with no ground to meet it, the foot goes on in under the
	# body. Gone over to slowly, and back when the ground shows.
	_tread = move_toward(_tread, 1.0 if _bottomless else 0.0, seconds / TREAD_TIME)
	# The rest of the way over the rest of the time: a landing seen wrong at first is
	# made up for, never jumped to.
	progress += (1.0 - progress) * clampf(seconds / maxf(_remaining + seconds, 1e-3), 0.0, 1.0)
	if _time < _pass:
		_passed_at = progress
	if _push <= 0.0:
		var out_time := maxf(maxf(_out_time, _pass), 1e-3)
		if _time < out_time:
			_front = _out * smoothstep(0.0, 1.0, _time / out_time)
			_opened_at = progress
		else:
			_front = _out * (1.0 - smoothstep(0.0, 1.0, (progress - _opened_at) / maxf(1.0 - _opened_at, 1e-3)))
		return
	var open_time := maxf(OPEN_TIME, _pass)
	if _time < open_time:
		# Fastest at the start: a push. With the legs still to pass, at the end of that.
		var share := _time / open_time
		var push := 1.0 - (1.0 - share) * (1.0 - share)
		_open[foot] = maxf(_open[foot], lerpf(push, share * share, clampf(_pass / maxf(PASS_TIME, 1e-3), 0.0, 1.0)))
		_opened_at = progress
	else:
		_open[foot] = lerpf(1.0, KEPT, smoothstep(0.0, 1.0, (progress - _opened_at) / maxf(1.0 - _opened_at, 1e-3)))

## Where in its leap the clip is held for this frame: the flight says, not a clock.
func place(playing: DfClip) -> void:
	if _board_for > 0.0 and playing != null and playing.name == "Sprint":
		playing.time = fposmod(lerpf(_board_from, _board_to, minf(_board_time / _board_for, 1.0)), 1.0) * playing.animation.length
		return
	if foot < 0 or playing == null or playing.name != NAMES[foot]:
		return
	if _time < _pass:
		playing.time = lerpf(_pass_from, playing.from + playing.seconds * _held, _time / _pass)
	else:
		# Off an edge the tread goes on all the way, evenly.
		var tread := smoothstep(0.0, 1.0, _tread) if _push > 0.0 else 1.0
		var last := lerpf(1.0, playing.animation.length * (TREAD[foot] - STRIDE) / playing.seconds, tread)
		var late := lerpf(REACH_LATE, 1.0, tread)
		var at := playing.from + playing.seconds * lerpf(_held, last, pow((progress - _passed_at) / maxf(1.0 - _passed_at, 1e-3), late))
		# The right foot's step runs over the sprint's end: past it the clip only holds.
		playing.time = at if tread <= 0.0 else fposmod(at, playing.animation.length)

## Opens the limbs of `pose`: the arms about the chest's `right`, the legs about the
## hips', which face the way of travel; `outside` is the view's.
func pose_limbs(pose: DfPoseBuffer, right: Vector3, hips_right: Vector3, outside: bool) -> void:
	if _bones.is_empty():
		return
	for side in 2:
		if absf(_open[side]) > 1e-3:
			_pose_side(pose, right, hips_right, outside, side)
	if _front > 1e-3:
		_turn(pose, _bones[_front_side][0], hips_right, FRONT_THIGH_DEG, _front)
		_turn(pose, _bones[_front_side][1], hips_right, -FRONT_KNEE_DEG, _front)

func _pose_side(pose: DfPoseBuffer, right: Vector3, hips_right: Vector3, outside: bool, side: int) -> void:
	var open := _open[side]
	var back: Array = _bones[side]
	var front: Array = _bones[1 - side]
	_turn(pose, front[0], hips_right, FRONT_THIGH_DEG, open)
	_turn(pose, front[1], hips_right, -FRONT_KNEE_DEG, open)
	_turn(pose, back[0], hips_right, -BACK_THIGH_DEG, open)
	# The arms cross the legs: the pushing foot's side is the arm in front.
	_turn(pose, back[2], right, FRONT_ARM_DEG - (0.0 if outside else EYE_ARM_LESS_DEG), open)
	_turn(pose, front[2], right, -BACK_ARM_DEG, open)

func _turn(pose: DfPoseBuffer, bone: int, right: Vector3, degrees: float, open: float) -> void:
	if bone >= 0:
		pose.turn_in_world(bone, Quaternion(right, deg_to_rad(degrees) * open))
