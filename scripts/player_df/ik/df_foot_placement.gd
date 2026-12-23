class_name DfFootPlacement
extends RefCounted

# dfgk body/foot-placement.ts: feet on the ground they are over. Each foot
# raised or lowered to the surface under it and tilted to its slope, the hips
# lowered for the lower foot. The clips assume a level floor at the body's
# feet; stairs, slopes and kerbs are not.
#
# Ground that drops away is followed only by a foot on it: one lifted in its
# stride keeps the height it left from and comes down to the new ground as the
# clip brings it down. Rising ground is followed at once, lifted or not.
#
# A planted foot looks for firm ground: the clip's footfall is a point in a
# small circle, and a foot across a stair's edge -- toes in the riser, or the
# heel on one tread and the ball over the next -- is moved within it to the
# place where most of the sole, and of a margin round it, stands on one height,
# a shorter move preferred. Standing with the feet much further apart in height
# than a stair's step or two, the one further from the body prefers a place
# nearer the other's height, further afield: a stop on a stair does not hold a
# split stance. A few places are tried; the foot always stands on the highest
# ground under its sole, so a place that is no better leaves it hanging off an
# edge, never in a step.
#
# Firm where the feet are easiest to see: whole while standing and walking,
# fading toward a share of it at a run, where the feet spend most of the stride
# in the air and a run only has to look right.
#
# On by default (`enabled`); off, the figure stands on the level floor the
# clips assume.
#
# Its dials are static vars, as dfgk's are one shared object: the F1 panel
# (DfPanelDials) tunes them live. Not read once into anything.

## The most a foot is raised or lowered to meet the ground, metres on the
## figure as modelled.
static var REACH := 0.45
## The most the hips come down so the lower foot reaches, metres on the figure
## as modelled.
static var PELVIS_DROP := 0.3
## At or under this speed the feet are placed in full, m/s.
static var FIRM_BELOW := 2.5
## At RUN_SPEED and over, the share of the placing kept.
static var AT_RUN := 0.5
## How fast a foot follows a change in the ground under it, seconds.
static var EASE_TIME := 0.08
## The figure's height eased over a step the way the eye's is, instead of moved
## the whole step in one tick. The feet are still put on the steps.
static var SMOOTH_STEPS := true
## How far a planted foot may be moved to find firm ground, metres on the
## figure as modelled.
static var SEARCH_RADIUS := 0.12
## The most points tried for one foot in one frame before it comes down where it was.
static var SEARCH_BUDGET := 17
## Standing, two feet further apart in height than this, metres on the figure as
## modelled, are too far: the one further from the bottom of the body looks for
## a place nearer the other's height. Within it each foot keeps its own tread;
## DO NOT pull both feet to the body's height, which stands them on one tread
## side on to a stair, a pose nobody takes.
static var LEVEL_GAP := 0.36
## How far a standing foot may be moved to come level, metres on the figure as modelled.
static var LEVEL_RADIUS := 0.3
## The most places tried for one standing foot in one frame to come level.
static var LEVEL_BUDGET := 33

## Where AT_RUN applies, m/s. [PKG] body_run_reference_speed.
const RUN_SPEED := 7.2
## A foot is planted when its ankle is no higher than this over where it rests,
## metres at the figure's size: tilting follows it in.
const PLANTED_WITHIN := 0.1
## The ball's ground counts as a step up from the heel's when higher than the
## heel's slope puts it by this, metres.
const STEP := 0.02
## Half the sole's width, metres on the figure as modelled.
const SOLE_HALF_WIDTH := 0.045
## The sole's corners and middle: as shares of ankle to ball along the foot (the
## heel is behind the ankle, the toes past the ball), and which edge, -1 or 1,
## across it.
const SOLE: Array[Vector2] = [
	Vector2(-0.3, -1), Vector2(-0.3, 1),
	Vector2(0.4, -1), Vector2(0.4, 1),
	Vector2(1.15, -1), Vector2(1.15, 1),
]
## The score lost moving a foot the whole search radius.
const SEARCH_COST := 0.15
## The score lost per metre, on the figure as modelled, the feet are further
## apart in height than LEVEL_GAP.
const LEVEL_COST := 5.0
## The least score of a place a standing foot is moved to only to come level.
const LEVEL_SUPPORT := 0.9
## Under this, m/s, the body is standing: its feet may be moved to come level.
const STANDING := 0.3
## The share of a place's score that is the margin round the sole.
const MARGIN_SHARE := 0.3
## Half the width of a margin around the sole, metres on the figure as modelled.
const MARGIN_HALF_WIDTH := 0.08
## The margin's corners, as SOLE's: a sole with firm ground all round it, not
## one just on an edge.
const MARGIN: Array[Vector2] = [
	Vector2(-0.5, -1), Vector2(-0.5, 1),
	Vector2(1.35, -1), Vector2(1.35, 1),
]
## The ways a foot is moved to look for firm ground, as shares along its own
## heel-to-ball line and across it: along it first, which is across a stair's
## edge, then aslant, then sideways.
const SEARCH_WAYS: Array[Vector2] = [
	Vector2(1, 0), Vector2(-1, 0),
	Vector2(0.70710678, 0.70710678), Vector2(0.70710678, -0.70710678),
	Vector2(-0.70710678, 0.70710678), Vector2(-0.70710678, -0.70710678),
	Vector2(0, 1), Vector2(0, -1),
]

var enabled := true
## Each foot's offset from the level floor the clip assumes, eased, metres.
var offsets := PackedFloat64Array([0.0, 0.0])
## Each foot moved level to firm ground, eased, metres in the world.
var shifts: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## The hips' offset, eased: zero or below.
var pelvis := 0.0
## How much of the placing is applied, eased.
var weight := 0.0
## Where each foot was moved to last frame, not eased: tried first, so a foot
## standing well stays put cheaply.
var _chosen: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
## (x, z, top, bottom) -> {y, normal} or null: the surface under a point,
## looking down from `top` to `bottom`.
var _ground: Callable
var _size := 1.0
var ankle_height := 0.0

func _init(ground: Callable, size: float, ankle_rest: float) -> void:
	_ground = ground
	_size = size
	ankle_height = ankle_rest

## Whether anything is being applied this frame.
var active: bool:
	get:
		return weight > 1e-3

## Once a frame, after the clips have posed the bones and before any leg is
## bent. `floor_y` is the height the clips stand on, `on` whether the feet
## should be placed at all (standing or moving on the ground), `moved` how far
## each foot is carried level from the clip's place by the stride: the ground is
## read where the foot will be.
func update(rig: DfLegRig, floor_y: float, on: bool, speed: float, seconds: float, moved: Array[Vector3]) -> void:
	var k := 1.0 - exp(-seconds / EASE_TIME) if EASE_TIME > 0.0 else 1.0
	var rise := 1.0 - exp(-seconds * 4.0 / EASE_TIME) if EASE_TIME > 0.0 else 1.0
	var fade := clampf((speed - FIRM_BELOW) / (RUN_SPEED - FIRM_BELOW), 0.0, 1.0)
	var wanted_weight := 1.0 - fade * (1.0 - AT_RUN) if enabled and on else 0.0
	weight += (wanted_weight - weight) * k
	if not active and not enabled:
		weight = 0.0
		offsets[0] = 0.0
		offsets[1] = 0.0
		shifts[0] = Vector3.ZERO
		shifts[1] = Vector3.ZERO
		pelvis = 0.0
		return
	var reach := REACH * _size
	# Looked for down to twice the reach: ground found beyond the reach is
	# reached for as far as the reach goes. Down a flight of stairs the stride
	# lands two steps down, past the reach, and a foot told there is no ground
	# under it stays level with the step behind, hanging in the air. Past twice
	# the reach it is a drop, not a step, and the foot stays level.
	var top := floor_y + reach + 0.3 * _size
	var bottom := floor_y - 2.0 * reach
	var placing := enabled and on
	var pose := rig.pose
	var heels: Array[Vector3] = []
	var balls: Array[Vector3] = []
	for side in 2:
		heels.append(pose.world_position(rig.legs[side].foot) + moved[side])
		balls.append(pose.world_position(rig.legs[side].ball) + moved[side])
	# Where each foot would stand unmoved: read first, as one foot's place is
	# judged against the other's.
	var unmoved: Array = [null, null]
	if placing:
		for side in 2:
			unmoved[side] = _stand(heels[side], balls[side], Vector3.ZERO, top, bottom)
	# Standing with the feet too far apart in height: the one further from the
	# body is the one that moves. Judged by the unmoved places, so a foot that
	# has moved does not then stop counting as the far one and move back.
	var far := -1
	if placing and speed < STANDING and unmoved[0] != null and unmoved[1] != null \
			and absf(float(unmoved[0].height) - float(unmoved[1].height)) > LEVEL_GAP * _size:
		far = 0 if absf(float(unmoved[0].height) - floor_y) >= absf(float(unmoved[1].height) - floor_y) else 1
	for side in 2:
		# Off the ground the feet let go of it, eased, whatever passes under
		# them. DO NOT keep looking down in the air: the ground comes and goes out
		# of the rays' reach as the body rises, and the feet twitch with it.
		if not placing:
			offsets[side] -= offsets[side] * k
			shifts[side] *= 1.0 - k
			_normals[side] = _normals[side].lerp(Vector3.UP, k).normalized()
			continue
		var heel := heels[side]
		var ball := balls[side]
		var lift := pose.world_position(rig.legs[side].foot).y - floor_y - ankle_height
		var planted := clampf(1.0 - lift / (PLANTED_WITHIN * _size), 0.0, 1.0)
		# Only a foot on or coming onto the ground looks around; one in the air is
		# read where it is. The far foot of a stance split too wide counts the
		# split against a place.
		var other: Variant = unmoved[1 - side]
		var found: Variant = unmoved[side]
		var shift := Vector3.ZERO
		var here := float(found.score) - _unlevel(side, far, other, float(found.height)) if found != null else 0.0
		if planted > 0.0 and found != null and here < 1.0:
			var step := SEARCH_RADIUS * _size
			var wide := here < float(found.score)
			var radius := maxf(LEVEL_RADIUS * _size, step) if wide else step
			var budget := LEVEL_BUDGET if wide else SEARCH_BUDGET
			var flat := Vector2(ball.x - heel.x, ball.z - heel.z)
			var along := Vector3(flat.x / flat.length(), 0.0, flat.y / flat.length()) if flat.length() > 1e-4 else Vector3(0, 0, 1)
			var across := Vector3(-along.z, 0.0, along.x)
			var rings := maxi(ceili(float(budget) / float(SEARCH_WAYS.size())), 1)
			var tries: Array[Vector3] = []
			if _chosen[side].length_squared() > 1e-8 and _chosen[side].length() <= radius:
				tries.append(_chosen[side])
			for ring in range(1, rings + 1):
				for way in SEARCH_WAYS:
					tries.append(along * (way.x * radius * ring / rings) + across * (way.y * radius * ring / rings))
			var best := here
			for i in mini(budget, tries.size()):
				var d := tries[i]
				var there: Variant = _stand(heel, ball, d, top, bottom)
				# Coming level is not worth a foot hanging off an edge.
				if there == null or (wide and float(there.score) < LEVEL_SUPPORT and float(there.score) < float(found.score)):
					continue
				# A foot moved further is a foot further from where the clip put it.
				var level_score := float(there.score) - _unlevel(side, far, other, float(there.height))
				var score := level_score - SEARCH_COST * d.length() / step
				if score > best + 1e-3:
					best = score
					found = there
					shift = d
					if level_score >= 1.0:
						break
		_chosen[side] = shift
		shifts[side] = shifts[side].lerp(shift * weight, k)
		var target := 0.0
		var normal := Vector3.UP
		if found != null:
			normal = found.normal
			target = clampf(float(found.height) - floor_y, -reach, reach)
		# Up at once, down eased: a foot eased up onto a step is inside the step
		# until it gets there. Down only as far as the foot is planted: a foot in
		# the air following the ground under it steps down a flight of stairs one
		# tread at a time, mid-stride.
		var wanted := target * weight
		offsets[side] += (wanted - offsets[side]) * (rise if wanted > offsets[side] else k * planted)
		_normals[side] = _normals[side].lerp(normal, k).normalized()
	var lower := minf(minf(offsets[0], offsets[1]), 0.0)
	pelvis += (maxf(lower, -PELVIS_DROP * _size) - pelvis) * k

func _unlevel(side: int, far: int, other: Variant, height: float) -> float:
	if side != far or other == null:
		return 0.0
	return LEVEL_COST * maxf(absf(height - float(other.height)) - LEVEL_GAP * _size, 0.0) / _size

## The foot with its ankle at `heel` and ball at `ball`, both moved by `d`: the
## height the ankle stands at so no part of the sole is in the ground (along
## the slope under the ankle), that surface's normal, and a score from 0 to 1
## for how much of the sole and of a margin round it stand on that height:
## {height, normal, score}. Null with no ground under the ankle. DO NOT judge
## the centre line alone: side on to a stair the line is on the tread while half
## the foot is in the riser or over the drop. DO NOT require all of a margin
## before a foot may move: a foot turned across a tread fills most of it, no
## place passes, and the foot hangs off the edge.
func _stand(heel: Vector3, ball: Vector3, d: Vector3, top: float, bottom: float) -> Variant:
	var hx := heel.x + d.x
	var hz := heel.z + d.z
	var under: Variant = _ground.call(hx, hz, top, bottom)
	if under == null:
		return null
	var n: Vector3 = under.normal
	var under_y: float = under.y
	var ax := ball.x - heel.x
	var az := ball.z - heel.z
	var length := maxf(Vector2(ax, az).length(), 1e-4)
	var sole := _read(SOLE, SOLE_HALF_WIDTH, hx, hz, ax, az, length, n, under_y, top, bottom)
	var margin := _read(MARGIN, MARGIN_HALF_WIDTH, hx, hz, ax, az, length, n, under_y, top, bottom)
	# A step under part of the sole: the foot stands on its edge, not in it.
	var above := 0.0
	var normal := n
	for point: Variant in sole:
		if point != null and float(point[0]) > above + STEP:
			above = point[0]
			normal = point[1]
	var ankle := 1.0 if absf(above) <= STEP else 0.0
	var score := (_on(sole, above) * SOLE.size() + ankle) / (SOLE.size() + 1) * (1.0 - MARGIN_SHARE) + _on(margin, above) * MARGIN_SHARE
	return {height = under_y + above, normal = normal, score = score}

## Each point's ground, as [height above the slope under the ankle, normal];
## null for none.
func _read(points: Array[Vector2], half_width: float, hx: float, hz: float, ax: float, az: float,
		length: float, n: Vector3, under_y: float, top: float, bottom: float) -> Array:
	var out := []
	var half := half_width * _size / length
	for p in points:
		var x := hx + ax * p.x - az * half * p.y
		var z := hz + az * p.x + ax * half * p.y
		var hit: Variant = _ground.call(x, z, top, bottom)
		if hit == null:
			out.append(null)
			continue
		var rise := -(n.x * (x - hx) + n.z * (z - hz)) / n.y if n.y > 0.1 else 0.0
		out.append([float(hit.y) - (under_y + rise), hit.normal])
	return out

## The share of `points` standing on the height `above`.
static func _on(points: Array, above: float) -> float:
	var count := 0
	for point: Variant in points:
		if point != null and absf(float(point[0]) - above) <= STEP:
			count += 1
	return float(count) / float(points.size())

## The turn that lays a foot on the slope under it: in full when planted, none
## high in a step. `ankle` is the ankle's height as the clip has it. Null for none.
func tilt(side: int, ankle: float, floor_y: float) -> Variant:
	var lift := ankle - floor_y - ankle_height
	var planted := clampf(1.0 - lift / (PLANTED_WITHIN * _size), 0.0, 1.0) * weight
	if planted < 1e-3:
		return null
	var turn := DfLegRig._arc(Vector3.UP, _normals[side])
	return Quaternion.IDENTITY.slerp(turn, planted)
