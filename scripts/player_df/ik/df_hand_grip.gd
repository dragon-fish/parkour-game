class_name DfHandGrip
extends RefCounted

# dfgk body/hand-grip.ts HandGrip: where the hands hold a ledge the body hangs
# from. One grip a shoulder's width either side, found on the ledge itself by
# ray, held still while the body moves under it and taken again, hand over
# hand, once the shoulder has left it behind.
#
# Round a corner each hand moves onto the new wall in turn, the leading hand
# first and the trailing one after, and holds still in between. Neither pack
# has a corner clip.
#
# The hang turn: looking far enough along the wall, the hand on that side lets
# go and hangs, and the body swings open about the hand still holding, so the
# near shoulder leaves the view. [ME] TdMove_Grab plays HangTurnLeft/RightStart
# past StartTurningAngle and HangTurn...End back inside it; the pack has no such
# clip, so the swing and the hanging arm are made here.
#
# The dials are dfgk's HANDS, the same numbers (DfHands below); `enabled` is
# the panel's "hand grip" switch, shared with DfHandPlant and the lying prop.

## Ledge records are {lip: Vector3, face_normal: Vector3}, the face's normal
## pointing back at the body (DfMovePose.ledge).

const H := preload("res://scripts/player_df/ik/df_hands.gd")

var enabled := true
## How far the hands are on the ledge, 0 to 1, eased.
var weight := 0.0
## Where each hand's wrist is brought to this frame, before the weight.
var targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## The ledge last held, for the hands fading off it.
var last_ledge: Variant = null
var _held: Array = [null, null]
## Per hand, its step under way: {from, to, time, paced} or null. A paced step
## is timed by the shimmy clip's cycle rather than by seconds.
var _steps: Array = [null, null]
## Each hand's wall, the face's normal toward the body: round a corner the two
## hold different ones.
var _normals: Array[Vector3] = [Vector3(0, 0, 1), Vector3(0, 0, 1)]
## A corner under way: {from, to, meet, leading, n0, n1}, or null.
var _corner: Variant = null
## Both hands settle once round a corner: round an outside one they
## come round beside each other, within STEP_AT of their grips and palm over
## palm, and would hang that way.
var _settling: Array[bool] = [false, false]
## The hand to shuffle first, or -1 for either: the leading hand after a
## corner, so the two do not cross.
var _settle_first := -1
## The way the body is swung open: 1 to its left, -1 to its right, 0 neither.
## Kept while it swings back.
var _turn_side := 0.0
var _turn_active := false
## How far through the swing, 0 to 1, linear.
var _turn_time := 0.0
## (from, to) -> the first point the world has on the segment, or null.
var _ray: Callable

func _init(ray: Callable) -> void:
	_ray = ray

## One frame. `ledge` the lip and the face's normal toward the body, or null
## when the hands are not on one; `shoulders` where the clip has them, before
## any turn of the chest, so a look along the wall does not walk the grips;
## `size` the figure's scale; `travel` the way a shimmy is going, -1 to the
## body's left, 1 its right, 0 holding still; `cycle` how far through its cycle
## the shimmy clip on screen is, 0 to 1, or null.
func update(ledge: Variant, shoulders: Array[Vector3], size: float, seconds: float, travel: float = 0.0, cycle: Variant = null) -> void:
	var on := enabled and ledge != null
	weight += ((1.0 if on else 0.0) - weight) * (1.0 - exp(-seconds / maxf(H.EASE_TIME, 1e-3)))
	if not on:
		# Fade the pose via targets, but release the grip immediately. A
		# lower lip can be caught well before the old weight reaches zero.
		if _held[0] != null or _corner != null:
			_held = [null, null]
			_steps = [null, null]
			_settling.fill(false)
			_settle_first = -1
			_corner = null
		if weight < 1e-3:
			last_ledge = null
		return
	last_ledge = ledge
	if _corner != null:
		_settling[0] = true
		_settling[1] = true
		_settle_first = _corner.leading
		_corner = null
	var lip: Vector3 = ledge.lip
	var n := _flat(ledge.face_normal)
	_normals[0] = n
	_normals[1] = n
	var along := Vector3.UP.cross(n)
	var middle := (shoulders[0].dot(along) + shoulders[1].dot(along)) / 2.0
	var span := absf((shoulders[0] - shoulders[1]).dot(along)) + (2.0 * H.WIDEN + H.SHIMMY_REACH) * size
	for side in 2:
		var s := (shoulders[side] - lip).dot(along)
		var out := _side_of(shoulders[side].dot(along) - middle, side)
		var base := lip + along * (s + out * H.WIDEN * size)
		var reaching: Variant = null
		if travel != 0.0 and out == travel:
			# Limit the extra reach against the supporting hand before
			# probing the lip, so the result is still a real grip.
			var extra := H.SHIMMY_REACH * size
			if _held[1 - side] != null:
				var gap := (base - (_held[1 - side] as Vector3)).dot(along) * out
				extra = clampf(span - gap, 0.0, extra)
			reaching = _grip(base + along * (travel * extra), n, size)
		var wanted: Vector3
		if reaching != null:
			wanted = reaching
		else:
			var gripped: Variant = _grip(base, n, size)
			wanted = gripped if gripped != null else _place(base, base.y, n, size)
		if _held[side] == null:
			_held[side] = wanted
			targets[side] = wanted
			continue
		var held: Vector3 = _held[side]
		var step: Variant = _steps[side]
		var paced := travel != 0.0 and cycle != null and _turn_time == 0.0
		# A paced step cut off by the shimmy stopping finishes as a shuffle from where it got to.
		if step != null and step.paced and not paced:
			step = _settle(targets[side], wanted, size)
			_steps[side] = step
		if paced:
			_settling[side] = false
			# Its own part of the cycle, in turn: the trailing hand, then the leading.
			var leading := out == travel
			var start := H.TRAIL_UNTIL if leading else 0.0
			var end := 1.0 if leading else H.TRAIL_UNTIL
			var c := float(cycle)
			var inside := c >= start and c < end
			if inside and not (step != null and step.paced):
				step = {from = held, to = wanted, time = 0.0, paced = true}
				_steps[side] = step
			if step != null and step.paced:
				step.to = wanted
				_carry(side, step, (c - start) / maxf(end - start, 1e-3) if inside else 1.0, n, size)
				continue
		elif step == null and _turn_time == 0.0:
			# Holding still, the hands shuffle back by their shoulders, one shuffle
			# at a time, in turn.
			var off := held.distance_to(wanted)
			if off > H.STEP_AT * size:
				_settling[side] = true
			if _settling[side] and off < H.SHUFFLE_DONE * size:
				_settling[side] = false
				if _settle_first == side:
					_settle_first = -1
			if _settling[side] and _steps[1 - side] == null and (_settle_first == -1 or _settle_first == side):
				step = _settle(held, wanted, size)
				_settling[side] = false
				_steps[side] = step
				_settle_first = -1
		if step != null:
			step.time = float(step.time) + seconds
			_carry(side, step, minf(float(step.time) / float(step.duration), 1.0), n, size)
			continue
		targets[side] = _held[side]

## One arc to a fixed grip. Following the animated shoulder or restarting
## the lift every few centimetres makes a stationary hand tap the ledge.
static func _settle(at: Vector3, grip: Vector3, size: float) -> Dictionary:
	var distance := at.distance_to(grip) / maxf(H.SHUFFLE_STEP * size, 1e-3)
	var duration := maxf(H.SHUFFLE_TIME, 1e-3) * sqrt(maxf(1.0, distance))
	return {from = at, to = grip, time = 0.0, duration = duration, paced = false}

## One frame round a corner, from `ledge` onto `next`, `progress` 0 to 1 of the
## swing; `travel` as in update(). The grips on the new wall are where the
## hands hold it once the body has come round square to it, a shoulder's width
## either side of the point on its lip in front of the body. Each hand is held
## where it is outside its own share of the swing.
func update_corner(ledge: Dictionary, next: Dictionary, shoulders: Array[Vector3], size: float, seconds: float, travel: float, progress: float) -> void:
	weight += ((1.0 if enabled else 0.0) - weight) * (1.0 - exp(-seconds / maxf(H.EASE_TIME, 1e-3)))
	if not enabled:
		return
	var n0 := _flat(ledge.face_normal)
	var n1 := _flat(next.face_normal)
	var lip0: Vector3 = ledge.lip
	var lip1: Vector3 = next.lip
	if _corner == null:
		var along0 := Vector3.UP.cross(n0)
		var along1 := Vector3.UP.cross(n1)
		var middle := (shoulders[0].dot(along0) + shoulders[1].dot(along0)) / 2.0
		var half := absf((shoulders[0] - shoulders[1]).dot(along0)) / 2.0
		var from: Array[Vector3] = []
		var to: Array[Vector3] = []
		var leading := 0 if travel < 0.0 else 1
		for side in 2:
			# The side a hand is on, read off the old wall; the body keeps its
			# hands' sides round the corner.
			var out := _side_of(shoulders[side].dot(along0) - middle, side)
			if out == travel:
				leading = side
			from.append(_held[side] if _held[side] != null else _place(lip0 + along0 * (out * half), lip0.y, n0, size))
			var base := lip1 + along1 * (out * (half + H.WIDEN * size))
			var gripped: Variant = _grip(base, n1, size)
			to.append(gripped if gripped != null else _place(base, lip1.y, n1, size))
		# Each hand's corner: where its grip line along the old wall meets its
		# line along the new one.
		var det := along1.x * along0.z - along0.x * along1.z
		var meet: Array[Vector3] = []
		for side in 2:
			var a := from[side]
			var b := to[side]
			var at := a.lerp(b, 0.5) if absf(det) < 1e-4 else a + along0 * ((along1.x * (b.z - a.z) - (b.x - a.x) * along1.z) / det)
			at.y = (a.y + b.y) / 2.0
			meet.append(at)
		# Outside, the new wall faces the way the body travels: from the trailing
		# hand to the leading one.
		if n1.dot(from[leading] - from[1 - leading]) > 0.0:
			for side in 2:
				var m := meet[side]
				var past := to[side] - m
				past.y = 0.0
				var reach := H.CORNER_REACH * size * (1.0 if side == leading else 0.5)
				if past.length() > reach:
					to[side] = Vector3(m.x, to[side].y, m.z) + past.normalized() * reach
		_steps = [null, null]
		_corner = {from = from, to = to, meet = meet, leading = leading, n0 = n0, n1 = n1}
	var k: Dictionary = _corner
	last_ledge = next
	for side in 2:
		var span: Vector2 = H.CORNER_LEAD if side == int(k.leading) else H.CORNER_TRAIL
		var u := clampf((progress - span.x) / maxf(span.y - span.x, 1e-3), 0.0, 1.0)
		var e := u * u * (3.0 - 2.0 * u)
		# A quadratic through the corner point: out round an outside corner, into
		# an inside one; lifted in the middle.
		var at: Vector3 = (k.from[side] as Vector3) * ((1.0 - e) * (1.0 - e)) + (k.meet[side] as Vector3) * (2.0 * e * (1.0 - e)) + (k.to[side] as Vector3) * (e * e)
		_held[side] = at
		targets[side] = at + Vector3(0.0, sin(PI * u) * H.CORNER_LIFT * size, 0.0)
		_normals[side] = (k.n0 as Vector3).lerp(k.n1, e).normalized()

## A hand `u` of the way through its step, lifted clear of the lip in the
## middle; the step ended at 1.
func _carry(side: int, step: Dictionary, u: float, n: Vector3, size: float) -> void:
	var eased := u * u * (3.0 - 2.0 * u)
	var height := (H.STEP_LIFT if step.paced else H.SHUFFLE_LIFT) * size
	if not step.paced:
		height = maxf(0.0, height - maxf(0.0, step.from.y - step.to.y))
	var lift := sin(PI * u) * height
	var held: Vector3 = (step.from as Vector3).lerp(step.to, eased)
	_held[side] = held
	targets[side] = held + Vector3(0.0, lift, 0.0) + n * (lift * 0.5)
	if u >= 1.0:
		_held[side] = step.to
		_steps[side] = null

## One frame of the hang turn. `off` is how far the view is turned from the
## wall the body hangs facing, radians, positive to the left; null when the
## body is not hanging or is shimmying.
func update_turn(off: Variant, seconds: float) -> void:
	var angle := deg_to_rad(H.TURN_ANGLE)
	if off == null or not enabled or not H.TURN:
		_turn_active = false
	elif not _turn_active and _turn_time == 0.0 and absf(float(off)) > angle:
		_turn_active = true
		_turn_side = signf(float(off))
	elif _turn_active and (signf(float(off)) != _turn_side or absf(float(off)) < angle - deg_to_rad(H.TURN_RETURN)):
		_turn_active = false
	var step := seconds / maxf(H.TURN_TIME, 1e-3)
	_turn_time = clampf(_turn_time + (step if _turn_active else -step), 0.0, 1.0)
	if _turn_time == 0.0:
		_turn_side = 0.0

## Where a hand holds the ledge, or null when it holds nothing.
func held_grip(side: int) -> Variant:
	return _held[side] if weight > 1e-3 else null

## How far the swing has gone, 0 to 1, eased both ends.
var _turned: float:
	get:
		var u := _turn_time
		return u * u * (3.0 - 2.0 * u)

## Radians the body is swung open, positive to its left.
var swing: float:
	get:
		return _turn_side * deg_to_rad(H.TURN_SWING) * _turned

## How far a hand has let go, 0 to 1: the hand on the side the body swings to.
## Side 0 is the left.
func freed(side: int) -> float:
	if _turn_side != 0.0 and side == (0 if _turn_side > 0.0 else 1):
		return _turned
	return 0.0

## The hand the body swings about, while it swings: its grip, or null.
var pivot: Variant:
	get:
		if _turn_side == 0.0:
			return null
		return _held[1 if _turn_side > 0.0 else 0]

## The way a hand points from wrist to knuckles while holding: up its wall,
## leaning in over the lip.
func fingers(side: int) -> Vector3:
	var tip := deg_to_rad(H.FINGER_TIP)
	return _normals[side] * -sin(tip) + Vector3(0.0, cos(tip), 0.0)

## The wrist's place for a grip near `at` on the lip: the top found by looking
## down just behind the face, the face by looking in just under the top, so a
## sloped or stepped ledge is held where it actually is. Null where either is
## missing: past the ledge's end, nothing to hold.
func _grip(at: Vector3, n: Vector3, size: float) -> Variant:
	var inside := at - n * 0.05
	var top: Variant = _ray.call(inside + Vector3(0, 0.5, 0), inside + Vector3(0, -0.5, 0))
	if top == null:
		return null
	var level := Vector3(at.x, float(top.y) - 0.05, at.z)
	var face: Variant = _ray.call(level + n * 0.5, level - n * 0.3)
	if face == null:
		return null
	return _place(face, float(top.y), n, size)

## The wrist below a grip at `at`'s plan position on a top at `y`.
static func _place(at: Vector3, y: float, n: Vector3, size: float) -> Vector3:
	return Vector3(at.x, y, at.z) + n * (H.WRIST_OUT * size) + Vector3(0.0, -H.WRIST_BELOW * size, 0.0)

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()

## The side, -1 or 1 along the wall, a shoulder `offset` from the middle is on;
## side 0 (the left) is 1 when the two cannot be told apart.
static func _side_of(offset: float, side: int) -> float:
	var s := signf(offset)
	if s != 0.0:
		return s
	return 1.0 if side == 0 else -1.0
