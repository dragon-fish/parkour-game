class_name DfKinematicBody
extends RefCounted

# dfgk packages/core/src/physics/kinematic-body.ts: a body moved through static
# geometry by sweeps alone -- sweep, step up, probe the floor. No solver, no
# velocity of its own: the caller says how far to go and reads back how far it
# got. Nothing here calls move_and_slide() or move_and_collide(), and nothing
# may: dfgk's steps, edges and slopes all come out of this sequence of sweeps.
#
# The shape is FLAT-BOTTOMED, a box or an upright cylinder. DO NOT make it a
# capsule: a rounded foot rolls off every edge it stands near and reads a
# step's top edge as something between a wall and a floor.
#
# The price is that the body stands wherever any of its base rests, on a crack or
# a trim a few centimetres deep with the rest of it over the drop. Left so:
# DfMove.standing_step() can slide it off again, and is off by default; see
# DfBodyConfig.slide_off_ledges. DO NOT answer it here.

const SHAPE_BOX := &"box"
const SHAPE_CYLINDER := &"cylinder"

class MoveHit:
	extends DfShapeSweeper.Hit
	## The fraction of the move actually made, short of `time` by the skin.
	var moved := 1.0

class WalkReport:
	extends RefCounted
	## Still standing on a walkable floor after the move.
	var on_floor := false
	## Height gained by stepping up this move, metres; 0 when no step was taken.
	var stepped := 0.0
	## Horizontal normal of the wall that stopped or turned the move, if any.
	var wall: Variant = null
	## Why a step-up was attempted and refused, for the trace; empty otherwise.
	var step_refusal := ""

class FallReport:
	extends RefCounted
	var contact: DfShapeSweeper.Hit = null
	## Came down on a walkable floor.
	var landed := false
	## Normal of the last non-floor surface met, if any.
	var wall: Variant = null
	## Height gained by lifting the feet over an edge, metres; 0 when none was met.
	var stepped := 0.0
	## The velocity handed in, with what a surface stopped taken out of it.
	var velocity := Vector3.ZERO

## Clearance a move stops short of a surface by, metres. DO NOT set to zero: a
## body left touching a surface hits it at time 0 on any later move into it,
## and floating-point noise decides which moves those are.
const SKIN := 0.004
## A descent may meet two sides before reaching the floor.
const MAX_DESCENT_CONTACTS := 3
## A surface leaning against a motion by less than this (the cosine) does not stop it.
const HELD_OPPOSING := 0.01
## How far in from an edge, and above it, a top's own normal is read; metres.
const EDGE_INSET := 0.02
## A contact this far above the base's plane or lower is on the base, not the
## side; metres.
const EDGE_UNDER_BASE := 0.01
## The height the body hovers above its floor, and the band it is left alone in.
const FLOOR_DIST := 0.02
const FLOOR_DIST_MIN := 0.015
const FLOOR_DIST_MAX := 0.028

## Centre of the shape, world space.
var position := Vector3.ZERO

## Surfaces at least this upright (normal.y) can be stood on. 0.71 is 45 degrees.
var walkable_floor_y := 0.71
var max_step_height := 0.4
## How far below the feet a floor is still walked down onto rather than fallen to.
var max_step_down_height := 0.35

var floor_hit: DfShapeSweeper.Hit = null
var on_floor := false
var floor_normal := Vector3.UP
## Gap under the feet at the last floor probe, metres; INF with no floor in reach.
var floor_distance := INF

var sweeper: DfShapeSweeper

var _shape: Shape3D
var _kind: StringName = SHAPE_BOX
var _half_width := 0.3
var _height := 1.8
## Every shape built for this kind, by height and half width: the current one,
## fits_at()'s, and a tuck's heights, which repeat from one tuck to the next. A
## cylinder is a convex hull Jolt builds on creation, so it is never rebuilt per
## tick. Thrown away when the kind or width changes.
var _shapes := {}

func _init(p_sweeper: DfShapeSweeper) -> void:
	sweeper = p_sweeper
	_shape = _shape_for(_height, _half_width)

var shape_kind: StringName:
	get:
		return _kind
var shape_half_width: float:
	get:
		return _half_width
var shape_height: float:
	get:
		return _height
## The gap the body is held at above a floor it stands on, metres.
var floor_gap: float:
	get:
		return FLOOR_DIST
## The query shape as it is now. Read-only: replaced whenever the body changes size.
var shape: Shape3D:
	get:
		return _shape

## Middle of the base of the SHAPE, which rides `floor_gap` above the floor.
var feet: Vector3:
	get:
		return Vector3(position.x, position.y - _height / 2.0, position.z)

## `half_width` is the box's half side or the cylinder's radius. The feet stay
## where they are.
func set_shape(kind: StringName, half_width: float, height: float) -> void:
	var feet_y := position.y - _height / 2.0
	_kind = kind
	_half_width = half_width
	_height = height
	position.y = feet_y + height / 2.0
	_forget_shapes()
	_shape = _shape_for(height, half_width)

## Makes the body `height` tall. Anchored at the feet, the base stays where it
## is and the top moves: a crouch. Anchored at the centre, both ends pull in and
## the base LEAVES the floor: a tuck in the air. Growing is not checked for
## room; ask fits_at() first.
func set_height(height: float, anchor: StringName = &"feet") -> void:
	if height == _height:
		return
	if anchor == &"feet":
		position.y += (height - _height) / 2.0
	_height = height
	_shape = _shape_for(height, _half_width)

## Whether a body of this shape, `height` tall, is clear of everything with the
## middle of its base at `base`. Touching is clear; a caller testing a spot ON a
## surface lifts `base` off it first.
func fits_at(base: Vector3, height: float, half_width: float = -1.0) -> bool:
	if half_width < 0.0:
		half_width = _half_width
	return not sweeper.overlaps(_shape_for(height, half_width), Vector3(base.x, base.y + height / 2.0, base.z))

## Whether a body of this shape, that tall and wide, could be carried straight
## from standing at `from` to standing at `to`.
func way_is_clear(from: Vector3, to: Vector3, height: float, half_width: float) -> bool:
	var middle := Vector3(0.0, height / 2.0, 0.0)
	var shape := _shape_for(height, half_width)
	return not sweeper.sweep(shape, from + middle, to - from).hit and not sweeper.overlaps(shape, to + middle)

## How far over `base` a body of this shape, `height` tall, comes to rest let down
## from `lift` over it; NAN when there is no room for it up there.
func rest_over(base: Vector3, height: float, lift: float) -> float:
	var shape := _shape_for(height, _half_width)
	var above := base + Vector3.UP * (lift + height / 2.0)
	if sweeper.overlaps(shape, above):
		return NAN
	var hit := sweeper.sweep(shape, above, Vector3.DOWN * lift)
	return lift * (1.0 - hit.time) if hit.hit else 0.0

func _shape_for(height: float, half_width: float) -> Shape3D:
	var key := "%s/%s" % [height, half_width]
	var found: Shape3D = _shapes.get(key)
	if found == null:
		found = _build_shape(height, half_width)
		_shapes[key] = found
	return found

func _forget_shapes() -> void:
	for kept in _shapes.values():
		sweeper.forget(kept)
	_shapes.clear()

## A cylinder is Havok's 16-sided one; see DfHavokCylinder.
func _build_shape(height: float, half_width: float) -> Shape3D:
	if _kind == SHAPE_CYLINDER:
		return DfHavokCylinder.new(half_width, height)
	var box := BoxShape3D.new()
	box.size = Vector3(half_width * 2.0, height, half_width * 2.0)
	box.margin = DfShapeSweeper.shape_margin()
	return box

## What moving by `delta` from the current position (or `from`) would meet.
## Moves nothing.
func sweep(delta: Vector3, from: Variant = null) -> DfShapeSweeper.Hit:
	return sweeper.sweep(_shape, position if from == null else from, delta)

func overlaps_at(at: Vector3) -> bool:
	return sweeper.overlaps(_shape, at)

## Moves by `delta`, stopping a skin short of whatever is in the way.
func move(delta: Vector3) -> MoveHit:
	var out := MoveHit.new()
	var length := delta.length()
	if length < 1e-9:
		out.moved = 1.0
		return out
	var hit := sweep(delta)
	out.hit = hit.hit
	out.time = hit.time
	out.normal = hit.normal
	out.point = hit.point
	out.body = hit.body
	if not hit.hit:
		position += delta
		out.moved = 1.0
		return out
	# Back off along the motion far enough to leave SKIN of clearance along
	# the NORMAL: a glancing approach needs more of it than a square one.
	var approach := maxf(-delta.dot(hit.normal) / length, 0.05)
	out.moved = maxf(hit.time - SKIN / approach / length, 0.0)
	position += delta * out.moved
	return out

## Pushes the body out of anything it has ended up inside of.
func resolve_penetration() -> void:
	position += sweeper.depenetration(_shape, position)

## One tick on the floor: `delta` is horizontal. Blocked, the body tries the
## obstacle as a step, then slides along it as a wall; afterwards the floor is
## probed and the body set at its hover height. Slopes are climbed by the same
## step-up as stairs.
func walk(delta: Vector3) -> WalkReport:
	var report := WalkReport.new()
	if delta.length_squared() > 1e-12:
		var hit := move(delta)
		if hit.hit:
			var rest := delta * (1.0 - hit.moved)
			var refusal := _step_up(rest, report)
			if refusal != "":
				report.step_refusal = refusal
				report.wall = _slide_along(rest, hit.normal)
	probe_floor(true)
	report.on_floor = on_floor
	return report

## Up one step, forward, and back down. Returns "" when taken, else why not;
## the body is put back.
func _step_up(rest: Vector3, report: WalkReport) -> String:
	var start := position
	var rise := max_step_height
	move(Vector3.UP * rise)
	var risen := position.y - start.y
	if risen < 0.01:
		position = start
		return "no room overhead"
	var forward := move(rest)
	if forward.hit and forward.moved * rest.length() < 0.002:
		position = start
		return "blocked above the step too: a wall"
	# Whatever stopped the forward move part-way is slid along, so a step taken
	# at an angle into a corner still makes its progress.
	if forward.hit:
		_slide_along(rest * (1.0 - forward.moved), forward.normal)

	var down := sweep(Vector3(0.0, -(risen + max_step_down_height), 0.0))
	if not down.hit:
		# Nothing under the far side within a step: a rail, a lip, a parapet
		# over a drop. Not a step; whether to go over it is a move's decision.
		position = start
		return "nothing to stand on beyond"
	down.normal = _standing_normal(down)
	if down.normal.y < walkable_floor_y:
		position = start
		return "lands on a slope too steep to stand on (n.y=%.2f)" % down.normal.y
	position.y -= (risen + max_step_down_height) * down.time - FLOOR_DIST
	report.stepped = position.y - start.y
	return ""

## Lifts the body, by `rise` at the most, over the edge in the way of `rest`, and
## carries it on. Nothing is asked of what lies past the edge: the body is in the
## air. Returns the height gained; 0 when it is no low edge, the body put back.
func _over_edge(rest: Vector3, rise: float) -> float:
	var start := position
	move(Vector3.UP * rise)
	var forward := move(Vector3(rest.x, 0.0, rest.z))
	if forward.hit:
		position = start
		return 0.0
	# No higher than it takes.
	move(Vector3.DOWN * (position.y - start.y))
	return position.y - start.y

## The part of `rest` that runs along a wall with horizontal normal taken from
## `normal`. Returns that horizontal normal, or null for a floor or a ceiling.
func _slide_along(rest: Vector3, normal: Vector3) -> Variant:
	var flat := Vector3(normal.x, 0.0, normal.z)
	if flat.length_squared() < 1e-8:
		return null
	flat = flat.normalized()
	var along := rest - flat * rest.dot(flat)
	along.y = 0.0
	if along.length_squared() > 1e-10 and along.dot(rest) > 0.0:
		move(along)
	return flat

## The normal to judge a surface met from above by. Where the base's rim comes
## down on the EDGE of a flat top, the sweep reports a normal leaning off the
## edge, which reads as a slope too steep to stand on though the top is level.
## There the top's own normal is asked for, just in from the edge. DO NOT judge
## standing by the sweep's normal alone: a body running down stairs meets an
## edge like this every few steps and is thrown into a fall.
func _standing_normal(hit: DfShapeSweeper.Hit) -> Vector3:
	if hit.normal.y >= walkable_floor_y:
		return hit.normal
	var inward := Vector3(-hit.normal.x, 0.0, -hit.normal.z)
	if inward.length_squared() < 1e-8:
		return hit.normal
	# Start above the contact, not inside the obstacle. An inset vertical
	# ray can start behind a wall and read a covered top as a step.
	var from := hit.point + Vector3.UP * EDGE_INSET
	var to := hit.point + (inward.normalized() + Vector3.DOWN) * EDGE_INSET
	var top := sweeper.raycast(from, to)
	return top.normal if top.hit and top.normal.y >= walkable_floor_y else hit.normal

## Looks for a walkable floor within one step down. With `settle`, the body is
## then put at its hover height above it.
func probe_floor(settle: bool) -> bool:
	var reach := max_step_down_height + FLOOR_DIST
	var offset := Vector3.ZERO
	var delta := Vector3.DOWN * reach
	var hit: DfShapeSweeper.Hit
	# As in fall(), a side hit can precede the supporting face. Slide
	# the unspent probe down the obstacle, without moving the body until
	# a walkable contact is confirmed.
	for i in MAX_DESCENT_CONTACTS:
		hit = sweep(delta, position + offset)
		if not hit.hit:
			break
		offset += delta * hit.time
		var rest := delta * (1.0 - hit.time)
		if i > 0:
			hit.time = -offset.y / reach
		hit.normal = _standing_normal(hit)
		if hit.normal.y >= walkable_floor_y:
			if i > 0 and not _under_sole(hit, offset):
				hit = DfShapeSweeper.no_hit()
			break
		offset += hit.normal * SKIN
		delta = rest.slide(hit.normal)
	floor_hit = hit if hit.hit else null
	on_floor = hit.hit and hit.normal.y >= walkable_floor_y
	floor_normal = hit.normal if hit.hit else Vector3.UP
	floor_distance = reach * hit.time if hit.hit else INF
	if on_floor and settle and (floor_distance < FLOOR_DIST_MIN or floor_distance > FLOOR_DIST_MAX):
		position.x += offset.x
		position.z += offset.z
		position.y += FLOOR_DIST - floor_distance
		floor_distance = FLOOR_DIST
	return on_floor

## Sliding the query must not extend the sole across a gap. Jolt may
## report any point on a broad contact patch, including the far rim of
## the shifted foot. In that case check the same surface under the foot.
func _under_sole(hit: DfShapeSweeper.Hit, offset: Vector3) -> bool:
	var shift := Vector3(offset.x, 0.0, offset.z)
	var outward := shift.normalized()
	if (hit.point - position).dot(outward) <= DfShapeSweeper.support(_shape, outward):
		return true
	var at := hit.point - shift
	var top := sweeper.raycast(at + Vector3.UP * EDGE_INSET, at - Vector3.UP * EDGE_INSET)
	return top.hit and top.body == hit.body and top.normal.y >= walkable_floor_y

## One tick in the air. The velocity handed in comes back in the report with
## what a surface stopped taken out of it; the caller writes it back. dfgk's
## fall() takes that out of the caller's own vector in place, so DO NOT drop the
## report's velocity: the body keeps pushing into what stopped it, and a run
## round a ring of faces loses the clip each face makes. Lands on any walkable
## floor it meets.
##
## An edge no higher than `clear_to`, a world height, is lifted over by a body still
## rising instead of stopping it.
func fall(velocity: Vector3, dt: float, clear_to: float = -INF) -> FallReport:
	var report := FallReport.new()
	var delta := velocity * dt
	var i := 0
	while i < MAX_DESCENT_CONTACTS and delta.length_squared() > 1e-12:
		i += 1
		var hit := move(delta)
		if not hit.hit:
			break
		report.contact = hit
		# Meeting a walkable surface IS a landing, whichever way the body is
		# moving vertically: a jump up a slope comes down on it while still
		# rising. DO NOT require a downward velocity here: the slope is then a
		# wall the body slides up in the air, shedding speed until it stops.
		#
		# An EDGE counts only when it is the base that met it. The sweep here
		# is not straight down, so the body's side can meet the lip of a top it
		# is still below; that is a wall, and calling it a landing leaves the
		# body flickering between landed and falling against the lip.
		var under_base := hit.point.y <= feet.y + EDGE_UNDER_BASE
		if (_standing_normal(hit) if under_base else hit.normal).y >= walkable_floor_y:
			report.landed = true
			on_floor = true
			floor_normal = hit.normal
			probe_floor(true)
			report.velocity = velocity
			return report
		if velocity.y > 0.0 and clear_to > feet.y:
			var lifted := _over_edge(delta * (1.0 - hit.moved), clear_to - feet.y)
			if lifted > 0.0:
				report.stepped += lifted
				break
		report.wall = hit.normal
		# Held by a surface that is not in the way: the base's rim is a few
		# millimetres over the lip of a top, and the face under it is what the
		# sweep names. Nothing would be taken out of the velocity and the body
		# would hang there for good, so it is eased off the face.
		if hit.moved * delta.length() < 1e-4 and delta.normalized().dot(hit.normal) > -HELD_OPPOSING:
			move(hit.normal * SKIN)
		var rest := delta * (1.0 - hit.moved)
		delta = rest - hit.normal * rest.dot(hit.normal)
		var into := velocity.dot(hit.normal)
		if into < 0.0:
			velocity -= hit.normal * into
	on_floor = false
	report.velocity = velocity
	return report
