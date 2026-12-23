class_name DfLinePose
extends RefCounted

# dfgk body/line-pose.ts: the hands and feet on a line -- ladder rungs, the
# beam's centre line, a swing bar, a zipline handle, the wall behind a ledge
# walk. Targets are in world space on the worn rig.

## Metres from a ladder's middle to each upright, and half an upright's
## thickness. The hands go up the uprights, not the rungs: those are wherever the
## model has them, and a hand sent to one it does not have holds air. ME's ladders
## are all this one, and its pipes all this thick.
const RAIL := 0.22
const RAIL_HALF := 0.02
## Where a foot clasps an upright from outside, sliding.
const RAIL_OUT := 0.27
const PIPE_HALF := 0.075
## How far round a pipe's near side from its flank a palm lies, radians, and
## degrees each finger joint is bent on it.
const PIPE_ROUND := 0.6
const PIPE_CURL := 30.0

## Amplifies small corrections without changing the physics or the camera's bank.
static func balance_tilt(lean: float) -> float:
	return 0.32 * tanh(lean * 6.0)

## A diagonal hand/foot pair scored at the middle of its planted phase. From the
## body's proportions, not the animated shoulder's bob: a held rung must stay
## the same when the clip changes or the runner reverses. {stride, hand, foot}
## in rungs.
static func ladder_stride(spacing: float, scale: float) -> Dictionary:
	var pitch := spacing / scale
	var best := INF
	var out := {stride = 1, hand = 1, foot = 1}
	var hands := _candidates(1.62, pitch)
	var feet := _candidates(0.3, pitch)
	for step in _candidates(0.3, pitch):
		if step < 1:
			continue
		var span := step * pitch
		for h in hands:
			for f in feet:
				if f < 1 or h <= f:
					continue
				# The other pair is one stride ahead or behind. Leave room between
				# same-side limbs and avoid reaching at full extension under load.
				var clearance := (h - f) * pitch - span
				var high := h * pitch + span / 2.0
				var low := f * pitch - span / 2.0
				var cost := pow(h * pitch - 1.62, 2) + pow(f * pitch - 0.3, 2) + 2.0 * pow(span - 0.3, 2) \
					+ 4.0 * (pow(maxf(0.0, 0.85 - clearance), 2) + pow(maxf(0.0, high - 1.9), 2) + pow(maxf(0.0, 0.08 - low), 2))
				if cost < best:
					best = cost
					out = {stride = step, hand = h, foot = f}
	return out

static func _candidates(height: float, pitch: float) -> Array[int]:
	var nearest := maxi(1, roundi(height / pitch))
	return [nearest - 1, nearest, nearest + 1]

## dfgk LadderGait: carries a step through to double support on a stop. Only the
## offset from the travel phase is stored, so resuming or reversing never
## resets the cycle.
##
## A SLIDE is not a gait: the hands and feet keep the hold they had and go down
## with the body (`slip`). DO NOT let them follow the rungs then, they paw at the
## ladder ten times a second. Stopped, they are eased onto the nearest rungs.
class LadderGait:
	var _offset := 0.0
	var _slip := 0.0
	## The height the hold was taken at while sliding, else NAN, and the body's last.
	var _held := NAN
	var _height := 0.0
	var _sliding := 0.0
	var _pitch := 0.0
	var _scale := 0.0
	var _contacts := {}

	## {stride, hand, foot, height, slip, sliding} or null.
	func update(pose: DfMovePose, height: float, scale: float, seconds: float) -> Variant:
		var grid: Variant = pose.ladder
		if grid == null or pose.variant == "exit":
			_offset = 0.0
			_height = height
			_slip = 0.0
			_held = NAN
			_sliding = 0.0
			return null
		if float(grid.spacing) != _pitch or scale != _scale:
			_pitch = grid.spacing
			_scale = scale
			_contacts = DfLinePose.ladder_stride(_pitch, scale)
		var length := _pitch * float(_contacts.stride)
		var travel := seconds * length / 0.24
		var slides := pose.variant == "slide"
		_sliding = move_toward(_sliding, 1.0 if slides else 0.0, seconds / 0.15)
		if slides:
			if is_nan(_held):
				_held = _height + _offset
			_slip += height - _height
			_height = height
			var into := (_held - float(grid.bottom)) / length
			_held += clampf((floorf(into) + 0.5 - into) * length, -travel, travel)
			var hold := _contacts.duplicate()
			hold.height = _held
			hold.slip = _slip
			hold.sliding = _sliding
			return hold
		if not is_nan(_held):
			# The hold repeats every two strides: the same one, from where the body
			# is now, and what is left over to the nearest is eased away.
			var strides := roundf(_slip / (2.0 * length)) * 2.0 * length
			_slip -= strides
			_offset = _held + strides - height
			_held = NAN
		_height = height
		_slip = move_toward(_slip, 0.0, travel)
		var phase := (height - float(grid.bottom)) / length
		var settle := (floorf(phase) + 0.5 - phase) * length if pose.variant == "idle" else 0.0
		_offset += clampf(settle - _offset, -travel, travel)
		var out := _contacts.duplicate()
		out.height = height + _offset
		out.slip = _slip
		out.sliding = _sliding
		return out

static func _rung(origin: Vector3, grid: Dictionary, side: int, forward: Vector3, height: float, stride: int, offset: int) -> Vector3:
	var spacing: float = grid.spacing
	var bottom: float = grid.bottom
	var u := (height - bottom) / (spacing * stride)
	var from := floori((u - side + 0.5) / 2.0) * 2 + side
	var t := maxf(0.0, u - from - 0.5)
	var last := floori((float(grid.top) - bottom) / spacing + 1e-6)
	var start := mini(last, maxi(1, offset + from * stride))
	var end := mini(last, maxi(1, offset + (from + 2) * stride))
	var target := origin - forward * (0.0 if start == end else 0.1 * sin(t * PI))
	target.y = bottom + spacing * (start + (end - start) * t * t * (3.0 - 2.0 * t))
	return target

## Ladders, the beam, a ledge walk and two-handed rides: the contacts for
## `move` from its pose. `feet` is where the body is drawn, `gait` the ladder's
## (LadderGait.update). Returns per hand {fingers, palm}, the ways a hand closed
## on what it holds points and faces, with `curl` where it does not make a fist,
## or null for one that only touches.
static func pose_line(move: String, pose: DfMovePose, body_height: float, feet: Vector3, anchor: Variant,
		arms: DfLegRig, legs: DfLegRig, gait: Variant) -> Array:
	var grips: Array = [null, null]
	if is_nan(pose.facing):
		return grips
	var forward := Vector3(-sin(pose.facing), 0.0, -cos(pose.facing))
	var right := Vector3(-forward.z, 0.0, forward.x)
	var scale := body_height / 1.8
	var bar: Variant = pose.bar
	# A pole may have been drawn in either direction.
	var across: Vector3 = right
	if bar != null:
		across = -(bar as Vector3) if (bar as Vector3).dot(right) < 0.0 else bar
	var p := arms.pose
	for side in 2:
		var sign := 1.0 if side == 1 else -1.0
		var arm := arms.legs[side]
		var shoulder := p.world_position(arm.thigh)
		var ankle := legs.pose.world_position(legs.legs[side].foot)
		var target: Vector3
		var fingers: Vector3
		if move == "Balance":
			# The wind tips the spine. The feet stay near the beam's centre line.
			var lateral := (ankle - feet).dot(right)
			var foot := ankle + right * (sign * 0.055 * scale - lateral)
			legs.reach(side, foot, forward)
			var angle := balance_tilt(0.0 if is_nan(pose.lean) else pose.lean) * 1.8
			fingers = right * (sign * cos(angle))
			fingers.y = -sign * sin(angle)
			target = shoulder + fingers * (0.59 * scale) + forward * (0.08 * scale)
			target.y -= 0.05 * scale
		elif move == "Ladder" and anchor != null and pose.ladder != null and gait != null:
			var foot := _rung(feet, pose.ladder, 1 - side, forward, gait.height, gait.stride, gait.foot)
			foot += right * (sign * (0.1 if pose.ladder.pipe else lerpf(0.16, RAIL_OUT, gait.sliding)) * scale) + forward * (0.21 * scale)
			foot.y += 0.09 * scale + gait.slip
			if foot.y - feet.y <= 0.85 * scale:
				legs.reach(side, foot, forward, true)
			target = _rung(anchor, pose.ladder, side, forward, gait.height, gait.stride, gait.hand)
			target.y += gait.slip
			if pose.ladder.pipe:
				# Too thick to close a fist on: the palm on its near outer quarter, one
				# hand over the other, the fingers laid on round the back of it.
				var outward := across * (sign * cos(PIPE_ROUND)) - forward * sin(PIPE_ROUND)
				fingers = (forward * cos(PIPE_ROUND) + across * (sign * sin(PIPE_ROUND)) + Vector3.UP * 0.35).normalized()
				target += forward * (PIPE_HALF - float(pose.ladder.depth)) + outward * (PIPE_HALF + 0.02) - fingers * (0.07 * scale)
				grips[side] = {fingers = fingers, palm = -outward, curl = PIPE_CURL}
			else:
				# Closed on an upright from outside, the wrist behind and a little under.
				target += across * (sign * (RAIL + RAIL_HALF + 0.02))
				target += forward * (RAIL_HALF - float(pose.ladder.depth) - 0.06 * scale)
				target.y -= 0.06 * scale
				fingers = (forward * 0.75 + Vector3.UP).normalized()
				grips[side] = {fingers = fingers, palm = across * -sign}
			arms.ways[side] = across * (sign * 0.6) + Vector3.DOWN - forward * 0.3
		elif move == "LedgeWalk" and anchor != null:
			var inward := pose.variant == "inward"
			target = (anchor as Vector3) + right * (sign * (0.48 if inward else 0.38) * scale)
			target += forward * ((-0.07 if inward else 0.07) * scale)
			target.y += (-0.12 if inward else -0.16) * scale
			fingers = Vector3.UP if inward else Vector3.DOWN
		elif move == "Zipline" and anchor != null and bar != null:
			# On the cable itself, one hand before the other, a palm from either side.
			fingers = (Vector3.UP + forward * 0.2).normalized()
			target = (anchor as Vector3) + (bar as Vector3) * (sign * 0.07 * scale) + right * (sign * 0.03 * scale)
			target.y -= 0.07 * scale
			grips[side] = {fingers = fingers, palm = right * -sign}
			arms.ways[side] = right * sign + forward * 0.5
		elif move == "Swing" and anchor != null:
			fingers = ((anchor as Vector3) - feet).normalized()
			var t := pose.swing_turn
			var palm := forward
			if not is_nan(t) and bar != null:
				# Reach across with the right hand first. The other hand stays
				# planted until the new grip has taken the load.
				var u := clampf((t - (0.0 if side == 1 else 0.5)) * 2.0, 0.0, 1.0)
				var arc := sin(PI * u)
				# The hand stays as it was put until it lets go.
				palm = Quaternion(Vector3.UP, PI * (t - u)) * forward
				var along := sign * 0.23 * cos(PI * u) + (0.1 * sin(PI * t) if side == 1 else 0.0)
				target = (anchor as Vector3) + (bar as Vector3) * (along * scale)
				target += forward * (0.14 * arc * scale)
				target.y -= (0.09 + 0.18 * arc) * scale
			else:
				target = (anchor as Vector3) + across * (sign * 0.23 * scale) - fingers * (0.07 * scale)
				target -= (palm - fingers * palm.dot(fingers)).normalized() * (0.03 * scale)
			grips[side] = {fingers = fingers, palm = palm}
			# Keep the elbows behind the load line even at the top of the arc.
			arms.ways[side] = right * sign * 0.65 + right.cross(fingers)
		else:
			return grips
		var soft := 1.0 - DfFigureIk.SWING_STRAIGHT if move == "Swing" else DfLegRig.SOFT_REACH
		arms.reach(side, target, forward, true, null, soft)
		if grips[side] != null:
			continue
		var current := (p.world_position(arm.ball) - p.world_position(arm.foot)).normalized()
		arms.turn_foot(side, DfLegRig._arc(current, fingers))
	return grips
