class_name DfFigureIk
extends RefCounted

# The IK parts of dfgk body/mannequin.ts, run on the retargeted pose buffer once a
# frame after the clips, the head's turn and the corrections:
#   _bend_legs()   the stride stretched to the ground speed (DfStrideWarp), the
#                  feet put on the ground under them (DfFootPlacement), the hips
#                  lowered for the lower foot and for a leg that cannot reach;
#   _plant_hand()  a one-handed climb or vault's hand on the top (DfHandPlant),
#                  the chest leaned down over a short arm (_lean_to_reach);
#   _find_prop()   lying on the back: where the palms go on the floor;
#   _bend_arms()   the hands on the ledge (DfHandGrip), the hang turn's free
#                  arm, the planted hand, the propped palms;
#   line contacts  ladder, beam, ledge walk, swing bar, zipline (DfLinePose),
#                  blended in and out.
# DfFigure calls in at the points dfgk's mannequin does (see its update() and
# _turn_head()); nothing here drives the simulation.
#
# The three switches dfgk's panel has are plain bools here: `hand_grip` (the
# hang grip, the plants and the lying prop), `foot_placement`, `stride_warp`.
#
# Every read and write goes through the pose buffer: writes invalidate only the
# subtree under them and reads use the cached global poses, so nothing here
# reads a Skeleton3D global pose.

const H := preload("res://scripts/player_df/ik/df_hands.gd")

## The hang's hand-over-hand clips, whose cycle the hands' steps keep to (TRAIL_UNTIL).
const SHIMMY_CLIPS: Array[String] = ["Climb_Left", "Climb_Right"]

## Loaded reach as a share of arm length. The cable keeps its staggered grip.
const HANG_STRAIGHT := 0.94
const SWING_STRAIGHT := 0.985
## Degrees each finger joint closes about what the hand holds, and seconds to do it.
const GRIP_CURL := 55.0
const GRIP_TIME := 0.1
## The same of a hand just off a bar.
const LOOSE_CURL := 12.0
## Seconds the limbs take from one line contact to the next.
const CONTACT_EASE := 0.11

var figure: DfFigure
## The body hangs from a bar or a cable by its hands.
var hanging := false
var pose: DfPoseBuffer
## The legs, and the arms bent by the same two-bone IK.
var rig: DfLegRig
var arm_rig: DfLegRig
var stride := DfStrideWarp.new()
var swing_legs := DfSwingLegs.new()
var run_arms := DfRunArms.new()
var reach_ahead := DfReachAhead.new()
## Null until the figure is given a world (set_world()).
var placement: DfFootPlacement = null
var hands: DfHandGrip = null
var plant: DfHandPlant = null

## Signed distance the body must descend to load both arms.
var slack := -INF

## The switches. Off, a part leaves the figure exactly as the clips pose it.
var hand_grip := true:
	set(value):
		hand_grip = value
		if hands != null:
			hands.enabled = value
			plant.enabled = value
var foot_placement := true:
	set(value):
		foot_placement = value
		if placement != null:
			placement.enabled = value
var stride_warp := true:
	set(value):
		stride_warp = value
		stride.enabled = value

var _ray: Callable
var _surface: Callable
var _touch: Array[DfWallTouch] = [DfWallTouch.new(), DfWallTouch.new()]
# Where the drawn feet were when the palms last looked for a wall; INF, not since.
var _touched_at := Vector3.INF
var _ladder_gait := DfLinePose.LadderGait.new()
var _spine := PackedInt32Array()
## Per hand, the index and little finger roots: across the palm.
var _palm_edges: Array = []
## Per hand, its fingers but the thumb: bones from the knuckle out.
var _fingers: Array = [[], []]
var _thumbs: Array = []
var _curl := 0.0
## Where the ankle rests over the floor, at the body's size.
var _ankle_rest := 0.0
## The hips sunk so a leg reaches its target, eased.
var _sink := 0.0
## Lying on the back: how far the palms are propped on the floor, 0 to 1, and
## seconds down so far.
var _prop := 0.0
var _prop_time := 0.0
## The arms last came off a beam, and have caught nothing since.
var _off_beam := false
var _prop_targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Seconds into the climb or vault a hand is planted through, and how long it
## lasts; the obstacle's ledge.
var _plant_time := 0.0
var _plant_duration := 0.0
var _plant_ledge: Variant = null
## The ledge the hands are on this frame: the hang's, null otherwise.
var _ledge: Variant = null
## The way the hang is shimmying, -1 left, 1 right, 0 still.
var _shimmy_travel := 0.0
## A ledge corner being rounded: {ledge, next, progress}, or null.
var _corner: Variant = null
## The shoulders as the clip has them this frame, before the chest's turn.
var _shoulders: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

func _init(p_figure: DfFigure) -> void:
	figure = p_figure
	pose = figure.pose
	rig = figure.worn._legs
	arm_rig = figure.worn._arms
	for s in ["Left", "Right"]:
		_thumbs.append(PackedInt32Array([figure.bone(s + "ThumbMetacarpal"),
			figure.bone(s + "ThumbProximal"), figure.bone(s + "ThumbDistal")]))
		_palm_edges.append([figure.bone(s + "IndexProximal"), figure.bone(s + "LittleProximal")])
		for finger in ["Index", "Middle", "Ring", "Little"]:
			var chain := PackedInt32Array([figure.bone(s + finger + "Proximal"),
				figure.bone(s + finger + "Intermediate"), figure.bone(s + finger + "Distal")])
			if not chain.has(-1):
				_fingers[_palm_edges.size() - 1].append(chain)
	for name in DfFigure.SPINE:
		var index := figure.bone(name)
		if index >= 0:
			_spine.append(index)
	var body := figure.worn
	_ankle_rest = (body._skeleton_in_root * body.skeleton.get_bone_global_rest(rig.legs[0].foot).origin).y * body.mount_scale

## Measures the clips' authored ground speeds (DfStrideWarp.measure), before any
## clip plays: it poses the buffer.
func measure_strides(key: String, clips: Dictionary, sample: Callable) -> void:
	var family := func(name: String) -> bool:
		var f := figure.policy.family_of(name)
		return f != "" and f != "Swim" and not name.ends_with("_Idle")
	stride.measure(key, clips, family, sample, figure._sampled, figure._skeleton_in_root, figure.scale_factor,
		PackedInt32Array([figure._bones["LeftToes"], figure._bones["RightToes"]]))

## Gives the figure the world its feet stand on and its hands find a ledge's
## top and face in: `ray` (from, to) -> the first point hit or null; `ground`
## (x, z, top, bottom) -> {y, normal} or null. The shoulder fan uses
## `surface` (from, to) -> [point, normal] or an empty array.
func set_world(ray: Callable, ground: Callable, surface: Callable) -> void:
	_surface = surface
	_ray = ray
	hands = DfHandGrip.new(ray)
	plant = DfHandPlant.new(ray)
	hands.enabled = hand_grip
	plant.enabled = hand_grip
	placement = DfFootPlacement.new(ground, figure.scale_factor, _ankle_rest)
	placement.enabled = foot_placement

# --- update(): before the body's yaw -----------------------------------------

## The hang turn, before the body's facing is worked out: past the angle, the
## body swings open toward the view about the hand still holding. Returns the
## swing, radians.
func turn_hang(move: StringName, move_pose: DfMovePose, view_yaw: float, seconds: float) -> float:
	if hands == null:
		return 0.0
	var hanging := move == &"Grab" and move_pose.variant == "hang" and move_pose.side == 0 and not is_nan(move_pose.facing)
	hands.update_turn(DfCharacter.wrap_angle(view_yaw - move_pose.facing) if hanging else null, seconds)
	return hands.swing

## The hands' and the lying prop's state for this frame, from the move.
func read_move(move: StringName, move_pose: DfMovePose, grounded: bool, seconds: float) -> void:
	# Step one of the hands: hanging and shimmying. The pull-up and the corner
	# swing keep the clip's.
	_ledge = move_pose.ledge if (move == &"Grab" and move_pose.variant == "hang") or move == &"GrabTransfer" else null
	hanging = (move == &"Swing" or move == &"Zipline") and move_pose.anchor != null
	var cornering := move == &"Grab" and move_pose.variant == "corner" and move_pose.ledge != null and move_pose.turn_ledge != null
	_corner = {ledge = move_pose.ledge, next = move_pose.turn_ledge,
		progress = move_pose.corner_progress} if cornering else null
	_shimmy_travel = float(move_pose.side) if _ledge != null or _corner != null else 0.0
	var planting := (move == &"Grab" and move_pose.variant == "mantle") \
		or (move == &"Ladder" and move_pose.variant == "exit") \
		or (move == &"SpeedVault" and (move_pose.variant == "over" or move_pose.variant == "onto"))
	_plant_time = _plant_time + seconds if planting else 0.0
	_plant_duration = move_pose.duration
	_plant_ledge = move_pose.ledge if planting else null
	var lying := hand_grip and move == &"LayOnGround" and move_pose.variant == "down" and grounded
	_prop_time = _prop_time + seconds if lying else 0.0
	var prop_step := seconds / H.PLANT_EASE if H.PLANT_EASE > 0.0 else 1.0
	_prop += clampf((1.0 if lying and _prop_time >= H.PROP_FROM else 0.0) - _prop, -prop_step, prop_step)

## The play rate for the clip on screen, with the stride warp's say.
func play_rate(clip: String, rate: float, speed: float, grounded: bool) -> float:
	stride.legs = figure.worn.stride_share
	return stride.rate(clip, rate, speed, grounded)

## The root swung about the holding hand's grip, not the feet: that hand stays
## where it holds.
func swing_root(at: Vector3, swing: float) -> Vector3:
	var pivot: Variant = hands.pivot if hands != null else null
	if pivot == null or swing == 0.0:
		return at
	var around := at - (pivot as Vector3)
	around.y = 0.0
	var turned := Quaternion(Vector3.UP, swing) * around
	return Vector3((pivot as Vector3).x + turned.x, at.y, (pivot as Vector3).z + turned.z)

# --- _turn_head() ------------------------------------------------------------

## First thing of the posing, before the arm overlay and the chest's turn:
## where the clip has the shoulders, so a look along the wall does not walk the
## grips with it.
func begin_pose() -> void:
	rig.restore()
	arm_rig.restore()
	# The clip sets the grip spacing. Narrowing it to the model's shoulder
	# width lets the trailing hand catch up to the planted one.
	if _ledge != null or (hands != null and hands.weight > 1e-3):
		for side in 2:
			var source := figure.worn._source[arm_rig.legs[side].thigh]
			_shoulders[side] = figure._sampled.world_position(source)

## After the head's turn, the corrections and the lift cancel: every bend.
func bend(move: StringName, move_pose: DfMovePose) -> void:
	slack = -INF
	var contact := String(move) if (move_pose.anchor != null or not is_nan(move_pose.lean)) and move_pose.variant != "exit" else ""
	if move == &"GrabTransfer":
		contact = "Ladder" if move_pose.ladder != null else ""
	if contact not in ["Swing", "Ladder", "Balance"]:
		_bend_legs()
	# Before the arms: the curl of the hips carries the shoulders a little.
	if move == &"Swing" and not is_nan(move_pose.swing_angle):
		swing_legs.update(move_pose.swing_angle, move_pose.swing_speed, not is_nan(move_pose.swing_turn), figure.seconds)
		var forward := Vector3(-sin(move_pose.facing), 0.0, -cos(move_pose.facing))
		# The drawn body's own angle: the move's steps at the physics rate.
		var drawn := atan2(-figure._up.dot(forward), figure._up.y)
		swing_legs.pose_legs(rig, _spine[0], drawn, forward, figure.body_height / 1.8)
	else:
		swing_legs.reset()
	_plant_hand()
	_find_prop()
	var anchor: Variant = move_pose.anchor
	# The handle moves at physics rate. Its offset from the drawn torso is kept
	# constant between ticks instead of tugging the hands every tick.
	if move == &"Zipline" and anchor != null:
		anchor = (anchor as Vector3) + figure.feet - figure.character.footing
	var gait: Variant = _ladder_gait.update(move_pose, figure.feet.y, figure.body_height / 1.8, figure.seconds)
	_bend_arms(contact in ["Ladder", "Swing", "Zipline", "Balance", "LedgeWalk"])
	if contact == "Balance":
		_curl = 0.0
		var ahead := Vector3(-sin(move_pose.facing), 0.0, -cos(move_pose.facing))
		figure.beam.pose_limbs(figure.feet, ahead, Vector3(-ahead.z, 0.0, ahead.x), figure.body_height / 1.8, arm_rig, rig)
	elif contact != "":
		var grips := DfLinePose.pose_line(contact, move_pose, figure.body_height, figure.feet, anchor, arm_rig, rig, gait)
		if hanging:
			var straight := SWING_STRAIGHT if contact == "Swing" else HANG_STRAIGHT
			for side in 2:
				if arm_rig.reached[side]:
					var shoulder := pose.world_position(arm_rig.legs[side].thigh)
					slack = maxf(slack, arm_rig.length(side) * straight - shoulder.distance_to(arm_rig.targets[side]))
		_curl = minf(1.0, _curl + figure.seconds / GRIP_TIME)
		for side in 2:
			if grips[side] != null:
				_hold_with(side, grips[side].fingers, grips[side].palm, deg_to_rad(grips[side].get("curl", GRIP_CURL)) * _curl)
		if contact == "Swing":
			reach_ahead.hold(arm_rig, Vector3(-sin(move_pose.facing), 0.0, -cos(move_pose.facing)))
	else:
		_curl = 0.0
	arm_rig.blend_contact(contact, figure.seconds, _arm_ease(contact))
	rig.blend_contact(contact if contact in ["Ladder", "Balance", "Swing"] else "", figure.seconds, CONTACT_EASE)

## Seconds the arms take into `contact` or, with none, out of the last one. Up onto a
## beam and down off it they are only balancing; anywhere else they have something to
## catch, and DO NOT keep them waiting for that, off a beam either.
func _arm_ease(contact: String) -> float:
	if contact == "Balance":
		_off_beam = true
		return DfBeamPose.ARMS_UP
	var catching := contact != "" or _ledge != null or _plant_ledge != null or (hands != null and hands.weight > 1e-3)
	if catching:
		_off_beam = false
	return DfBeamPose.ARMS_DOWN if _off_beam else CONTACT_EASE

## The legs bent after every other turn of the bones: the stride stretched to
## the ground speed, the feet put on the ground under them, the hips lowered for
## the lower foot and for a leg that cannot otherwise reach.
func _bend_legs() -> void:
	var f := figure
	var v := f.velocity
	var speed := Vector2(v.x, v.z).length()
	stride.legs = f.worn.stride_share
	stride.drawn_stride = f.worn.leg_ratio * f.worn.view_scale
	var ratio := stride.stretch(f._active, speed, f.grounded, f.seconds)
	var floor_y := f.global_position.y
	var forward := Vector3(-sin(f.body_yaw), 0.0, -cos(f.body_yaw))
	var along := v / speed if speed > 1e-3 else forward
	# How far the stride carries each foot from the clip's place, read before the
	# ground is: the ground is looked for where the foot will be.
	var clip_hips := pose.world_position(rig.pelvis)
	var stretched: Array[Vector3] = []
	for leg in rig.legs:
		var ball := pose.world_position(leg.ball)
		var reach := (ball.x - clip_hips.x) * along.x + (ball.z - clip_hips.z) * along.z
		stretched.append(along * (reach * (ratio - 1.0)))
	if placement != null:
		placement.ankle_height = _ankle_rest * f.worn.view_scale
		placement.update(rig, floor_y, f.on_foot, speed, f.seconds, stretched)
	var placing := placement != null and placement.active
	if ratio == 1.0 and not placing and _sink < 1e-4:
		_sink = 0.0
		return
	# As the clip has them, before anything is moved: how high each step is.
	var ankles: Array[float] = []
	for leg in rig.legs:
		ankles.append(pose.world_position(leg.foot).y)
	var lowered := placement.pelvis if placing else 0.0
	rig.move_pelvis(lowered)
	var targets: Array[Vector3] = []
	for side in 2:
		var target := pose.world_position(rig.legs[side].foot) + stretched[side]
		# The hips carried the ankle down with them; it goes where the ground is,
		# moved onto firm ground.
		target.y += (placement.offsets[side] if placing else 0.0) - lowered
		if placing:
			target += placement.shifts[side]
		targets.append(target)
	var needed := maxf(rig.sink_to_reach(0, targets[0]), rig.sink_to_reach(1, targets[1]))
	var k := 1.0 - exp(-f.seconds / DfStrideWarp.EASE_TIME) if DfStrideWarp.EASE_TIME > 0.0 else 1.0
	_sink += (minf(needed, DfStrideWarp.PELVIS_DROP * f.scale_factor) - _sink) * k
	rig.move_pelvis(-_sink)
	for side in 2:
		rig.reach(side, targets[side], forward)
	if placing:
		for side in 2:
			var turn: Variant = placement.tilt(side, ankles[side], floor_y)
			if turn != null:
				rig.turn_foot(side, turn)

## Where a one-handed climb or vault puts its hand, and the chest leaned down
## over that arm when it is too short to get there: the path carries the body
## higher than the clip was made for, and a straight arm left short holds a flat
## palm in the air over the top.
func _plant_hand() -> void:
	if plant == null or hands == null:
		return
	var planted: Dictionary = H.plant_of(figure.clip) if _plant_ledge != null else {}
	# The hang's grips, read before the hang lets go of them this frame.
	var grips: Array = [hands.held_grip(0), hands.held_grip(1)]
	var state := {}
	if not planted.is_empty():
		state = {progress = _plant_time / _plant_duration if _plant_duration > 0.0 else 1.0,
			duration = _plant_duration, plant = planted, ledge = _plant_ledge,
			hands = [pose.world_position(arm_rig.legs[0].foot), pose.world_position(arm_rig.legs[1].foot)],
			grips = grips if grips[0] != null or grips[1] != null else null}
	plant.update(state, figure.scale_factor)
	if planted.is_empty() or H.PLANT_LEAN <= 0.0:
		return
	var side: int = planted.hand
	var weight := plant.weights[side]
	if weight < 1e-3:
		return
	var arm := arm_rig.legs[side]
	var shoulder := pose.world_position(arm.thigh)
	var reach := arm_rig.length(side) * H.PLANT_STRAIGHT
	var target := plant.targets[side]
	# Toward the hand.
	var pivot := _spine_pivot()
	var axis := (shoulder - pivot).cross(target - pivot)
	if axis.length_squared() < 1e-8:
		return
	_lean_to_reach([shoulder], [target], [reach], axis.normalized(), H.PLANT_LEAN, weight)

func _spine_pivot() -> Vector3:
	return pose.world_position(_spine[_spine.size() / 2])

## Turns the spine about `axis` through its middle by the least angle, up to
## `cap_deg`, that brings every shoulder within its reach of its target; the
## whole cap when none does. Nothing when they already reach.
func _lean_to_reach(shoulders: Array, targets: Array, reaches: Array, axis: Vector3, cap_deg: float, weight: float) -> void:
	var pivot := _spine_pivot()
	var short := func(angle: float) -> bool:
		var turn := Quaternion(axis, angle)
		for i in shoulders.size():
			if (pivot + turn * ((shoulders[i] as Vector3) - pivot)).distance_to(targets[i]) > float(reaches[i]):
				return true
		return false
	if not short.call(0.0):
		return
	var cap := deg_to_rad(cap_deg)
	var angle := cap
	if not short.call(cap):
		var low := 0.0
		for i in 12:
			var mid := (low + angle) / 2.0
			if short.call(mid):
				low = mid
			else:
				angle = mid
	# Lower bones of the spine take less than upper ones, as with the head's turn.
	var n := _spine.size()
	var total := float(n * (n + 1)) / 2.0
	for i in n:
		pose.turn_in_world(_spine[i], Quaternion(axis, angle * weight * float(i + 1) / total))

## Lying on the back: where the palms go on the floor beside the hips. Before
## _bend_arms, which reaches them there (_prop_hands).
func _find_prop() -> void:
	if _prop <= 1e-3:
		return
	var f := figure
	var forward := Vector3(-sin(f.body_yaw), 0.0, -cos(f.body_yaw))
	var left := Vector3.UP.cross(forward).normalized()
	var hips := pose.world_position(rig.pelvis)
	var floor_y := f.global_position.y
	for side in 2:
		var out := left * (1.0 if side == 0 else -1.0)
		var at := hips + out * (H.PROP_OUT * f.scale_factor) + forward * (H.PROP_AHEAD * f.scale_factor)
		var hit: Variant = _ray.call(Vector3(at.x, floor_y + 0.5, at.z), Vector3(at.x, floor_y - 0.5, at.z)) if _ray.is_valid() else null
		at.y = (float(hit.y) if hit != null else floor_y) + H.PLANT_ABOVE * f.scale_factor
		_prop_targets[side] = at

## A hand closed on something: its fingers along `ahead`, its palm to `palm`.
func _hold_with(side: int, ahead: Vector3, palm: Vector3, closed: float) -> void:
	_flatten_palm(side, ahead, 1.0, (palm - ahead * palm.dot(ahead)).normalized())
	arm_rig.curl(side, _fingers[side], ahead.cross(palm).normalized(), closed)

## A palm laid flat, facing `facing`, its fingers along `ahead`, by `weight`. Sets
## the whole hand, not only the fingers' line: left to the clip the palm rolls on
## its side and the knuckles go into the surface. DO NOT only level the
## wrist-to-knuckle line.
func _flatten_palm(side: int, ahead: Vector3, weight: float, facing := Vector3.DOWN) -> void:
	var arm := arm_rig.legs[side]
	var wrist := pose.world_position(arm.foot)
	var fingers := (pose.world_position(arm.ball) - wrist).normalized()
	var edges: Array = _palm_edges[side]
	if -1 in edges:
		arm_rig.turn_foot(side, Quaternion.IDENTITY.slerp(DfLegRig._arc(fingers, ahead), weight))
		return
	var across := pose.world_position(edges[0]) - pose.world_position(edges[1])
	# The palm's outward side: index-to-little crossed with the fingers turns
	# opposite ways on the two hands.
	var palm := (across.cross(fingers) if side == 1 else fingers.cross(across)).normalized()
	var point := DfLegRig._arc(fingers, ahead)
	var rolled := point * palm
	rolled = (rolled - ahead * rolled.dot(ahead)).normalized()
	var roll := DfLegRig._arc(rolled, facing)
	arm_rig.turn_foot(side, Quaternion.IDENTITY.slerp(roll * point, weight))

## Lying on the back: the palms on the floor beside the hips, a little ahead of
## them, fingers forward and out. Found under the hips every frame (_find_prop),
## so they slide with a body still sliding.
func _prop_hands(forward: Vector3) -> void:
	var w := _prop * _prop * (3.0 - 2.0 * _prop)
	var left := Vector3.UP.cross(forward).normalized()
	for side in 2:
		var arm := arm_rig.legs[side]
		var out := left * (1.0 if side == 0 else -1.0)
		# Beyond the arm: the nearest spot on the floor it does reach, in from the
		# one wanted. The palm on the floor carries the body; one held short in
		# the air reads as straining.
		var at := _prop_targets[side]
		var shoulder := pose.world_position(arm.thigh)
		var reach := arm_rig.length(side) * H.PLANT_STRAIGHT
		var level := Vector2(at.x - shoulder.x, at.z - shoulder.z).length()
		var radius := sqrt(maxf(reach * reach - pow(shoulder.y - at.y, 2), 0.0))
		if level > radius and level > 1e-4:
			at.x = shoulder.x + (at.x - shoulder.x) * radius / level
			at.z = shoulder.z + (at.z - shoulder.z) * radius / level
		arm_rig.reach(side, pose.world_position(arm.foot).lerp(at, w), forward, true)
		var splay := tan(deg_to_rad(H.PROP_SPLAY))
		_flatten_palm(side, (forward + out * splay).normalized(), w)

func reset_wall_touch() -> void:
	_touched_at = Vector3.INF
	for hand in _touch:
		hand.reset()

func _touch_wall(forward: Vector3) -> void:
	var left := pose.world_position(arm_rig.legs[0].thigh)
	var right := pose.world_position(arm_rig.legs[1].thigh)
	var center := (left + right) * 0.5
	var across := forward.cross(Vector3.UP)
	var travel := figure.feet - _touched_at if _touched_at.is_finite() else Vector3.ZERO
	_touched_at = figure.feet
	for side in 2:
		var arm := arm_rig.legs[side]
		var out := across * (-1.0 if side == 0 else 1.0)
		var touch := _touch[side]
		var shoulder := left if side == 0 else right
		touch.update(_surface, shoulder, center, forward, out, arm_rig.length(side), figure.velocity, figure.seconds, travel)
		var w := touch.weight
		if w <= 0.0:
			continue
		var wrist := pose.world_position(arm.foot)
		var target := wrist.lerp(touch.wrist, w)
		arm_rig.ways[side] = touch.elbow_direction(shoulder, pose.world_position(arm.calf), wrist, target, out)
		arm_rig.reach(side, target, forward, true)
		var up := Vector3.UP + out * 0.15 + forward * 0.32
		var fingers := (up - touch.normal * up.dot(touch.normal)).normalized()
		_flatten_palm(side, fingers, w, -touch.normal)
		# Spread in the plane of the wall, mirrored about the torso.
		var axis := touch.normal * (1.0 if side == 1 else -1.0)
		var spread := 6.0
		for chain: PackedInt32Array in _fingers[side]:
			_open_finger(chain, axis, spread, w)
			spread -= 5.0
		if not _thumbs[side].has(-1):
			_open_finger(_thumbs[side], axis, 12.0, w)

func _open_finger(chain: PackedInt32Array, axis: Vector3, spread: float, weight: float) -> void:
	for bone in chain:
		pose.set_rotation(bone, pose.rotation[bone].slerp(pose.rest_rotation[bone], weight))
	pose.turn_in_world(chain[0], Quaternion(axis, deg_to_rad(spread) * weight))

## The hands brought onto the ledge the body hangs from, after every other turn
## of the bones: the chest turned to the view still leaves them where they hold.
## Or the propped palms, or the planted hand.
func _bend_arms(line_owns_arms: bool) -> void:
	if hands == null:
		return
	var f := figure
	# How far through its cycle the shimmy clip on screen is: the hands step by it.
	var cycle: Variant = null
	var on_screen: DfClip = f._playing
	if on_screen != null and on_screen.name in SHIMMY_CLIPS and on_screen.seconds > 0.0:
		cycle = fposmod((on_screen.time - on_screen.from) / on_screen.seconds, 1.0)
	if _corner != null:
		var reach := minf(arm_rig.length(0), arm_rig.length(1))
		hands.update_corner(_corner.ledge, _corner.next, f.scale_factor, f.seconds, _shimmy_travel, _corner.progress, reach)
	else:
		hands.update(_ledge, _shoulders, f.scale_factor, f.seconds, _shimmy_travel, cycle)
	var forward := Vector3(-sin(f.body_yaw), 0.0, -cos(f.body_yaw))
	var speed := Vector2(f.velocity.x, f.velocity.z).length()
	# The push of a side jump comes sooner than the running arms' own ease.
	if f.dodging != 0:
		run_arms.weight = maxf(run_arms.weight, f.dodge_arms.weight)
	run_arms.update(arm_rig, forward, f.view_pitch, speed, (f.on_foot or f.leap.foot >= 0 or f.dodging != 0) and not line_owns_arms and not f.worn.third_person, f.body_height / 1.8 * f.leap.lift * f.dodge_arms.lift(), f.seconds)
	_reach_ahead(line_owns_arms)
	if hand_grip and f.on_foot and not line_owns_arms \
			and hands.weight < 1e-3 and _prop < 1e-3 and plant.weights[0] < 1e-3 and plant.weights[1] < 1e-3:
		_touch_wall(forward)
		return
	reset_wall_touch()
	if line_owns_arms:
		return
	if _prop > 1e-3:
		_prop_hands(forward)
		return
	# A one-handed climb or vault: the planted hand on the obstacle's top (_plant_hand).
	if plant.weights[0] > 1e-3 or plant.weights[1] > 1e-3:
		for side in 2:
			var pw := plant.weights[side]
			if pw < 1e-3:
				continue
			var arm := arm_rig.legs[side]
			arm_rig.reach(side, pose.world_position(arm.foot).lerp(plant.targets[side], pw), forward, true)
			# The planted palm lies flat on the top, its fingers on over the
			# obstacle and splayed out to the hand's side. The whole hand is set,
			# not only the fingers' line: left to the clip, the palm rolls on its
			# side and the knuckles go into the top.
			if not plant.planted(side) or _plant_ledge == null:
				continue
			var n := DfHandGrip._flat(_plant_ledge.face_normal)
			var along := Vector3.UP.cross(n)
			var splay := tan(deg_to_rad(H.PLANT_SPLAY)) * (1.0 if side == 1 else -1.0)
			_flatten_palm(side, (-n + along * splay).normalized(), pw)
		return
	var w := hands.weight
	if w < 1e-3:
		return
	# Follow the torso as it swings open, independent of the clip's shoulder twist.
	var right := forward.cross(Vector3.UP)
	for side in 2:
		var arm := arm_rig.legs[side]
		var target := pose.world_position(arm.foot).lerp(hands.targets[side], w)
		var free := hands.freed(side)
		if free > 0.0:
			var length := arm_rig.length(side)
			var out := right * (-1.0 if side == 0 else 1.0)
			var down := (Vector3.DOWN + out * H.HANG_OUT + forward * -H.HANG_BACK).normalized() * H.HANG_REACH
			if f.worn._own_hang:
				down = Vector3.DOWN * DfWornBody.HANG_DOWN + out * DfWornBody.HANG_OUT + forward * DfWornBody.HANG_FORWARD
			var hang := pose.world_position(arm.thigh) + down * length
			# The fingertips pass the thigh late in the release. Peak the
			# outward arc there, then let the hand fall back to the side.
			target = target.lerp(hang, free) + out * (length * 0.42 * sin(PI * free * free))
		arm_rig.reach(side, target, forward, true)
	if (_ledge if _ledge != null else hands.last_ledge) == null:
		return
	for side in 2:
		var arm := arm_rig.legs[side]
		var fingers := hands.fingers(side)
		var free := hands.freed(side)
		var now := (pose.world_position(arm.ball) - pose.world_position(arm.foot)).normalized()
		arm_rig.turn_foot(side, Quaternion.IDENTITY.slerp(DfLegRig._arc(now, fingers), w * (1.0 - free)))
		if free > 0.0:
			var inward := right * (1.0 if side == 0 else -1.0)
			_relax_hand(side, inward, free)

## What the hands go out to, for DfReachAhead: a bar, a ladder or a pipe, a lip to hang
## from; off a bar any wall too.
func _hold_ahead(seconds: float) -> Dictionary:
	var character: DfCharacter = figure.character
	if character.moves.has(MoveNames.SWING):
		var bar := (character.moves.registered(MoveNames.SWING) as DfSwingMove).bar_ahead(seconds)
		if not bar.is_empty():
			return bar
	var flying := character.moves.current_name in [MoveNames.JUMP, MoveNames.FALLING]
	if flying and character.moves.has(MoveNames.LADDER):
		var ladder := (character.moves.registered(MoveNames.LADDER) as DfLadderMove).ladder_ahead(seconds)
		if not ladder.is_empty():
			return ladder
	if (flying or character.moves.current_name == MoveNames.INTO_GRAB) and character.moves.has(MoveNames.INTO_GRAB):
		var ledge := (character.moves.registered(MoveNames.INTO_GRAB) as DfIntoGrabMove).ledge_ahead(seconds)
		if not ledge.is_empty():
			return ledge
	return character.wall_in_flight(seconds) if flying and reach_ahead.off_bar else {}

## The hands out to a hold the flight is about to come to.
func _reach_ahead(line_owns_arms: bool) -> void:
	if not hand_grip or line_owns_arms:
		reach_ahead.reset()
		reach_ahead.reset_arms()
		return
	# On the lip: up where they are until the grip has them. DO NOT let them down first.
	if _ledge == null:
		reach_ahead.update(figure.seconds, figure.grounded, _hold_ahead)
	elif hands.weight > 0.95:
		reach_ahead.reset()
	if not reach_ahead.at_work:
		reach_ahead.reset_arms()
		return
	var along := reach_ahead.pose_arms(arm_rig, figure.worn.third_person)
	for side in 2:
		var ahead := along[side]
		# Over the bar while the arm is up; one coming down by the side turns to the floor.
		var facing := reach_ahead.way().lerp(Vector3.DOWN, 0.8 * reach_ahead.lowered)
		var palm := facing - ahead * facing.dot(ahead)
		# Straight under the bar, or level with it, the palm still faces over it.
		palm = palm.normalized() if palm.length() > 0.05 else Vector3.DOWN
		# In line with the forearm all the way. DO NOT leave it to the clip while the arm is
		# up: the reach keeps the clip's hand as it is in the world, hanging, and the wrist
		# is then folded back on itself.
		_flatten_palm(side, ahead, maxf(smoothstep(0.0, 0.5, reach_ahead.share(side)), reach_ahead.hand_share), palm)
		# The fist opens as the bar goes out of it, and is loose after that.
		if reach_ahead.off_bar:
			arm_rig.curl(side, _fingers[side], ahead.cross(palm).normalized(),
				deg_to_rad(lerpf(GRIP_CURL, LOOSE_CURL, reach_ahead.drawn(side))) * reach_ahead.hand_share)

func _relax_hand(side: int, inward: Vector3, free: float) -> void:
	var arm := arm_rig.legs[side]
	var lower := pose.world_position(arm.foot) - pose.world_position(arm.calf)
	var ahead := lower.normalized().lerp(Vector3.DOWN, 0.3).normalized()
	var palm := (inward - ahead * inward.dot(ahead)).normalized()
	# Finish the palm roll before the forearm swings through the half-turn
	# where shortest-arc interpolation can reverse direction.
	_flatten_palm(side, ahead, smoothstep(0.0, 0.66, free), palm)
	for chain: PackedInt32Array in _fingers[side]:
		for bone in chain:
			pose.set_rotation(bone, pose.rotation[bone].slerp(pose.rest_rotation[bone], free))
	arm_rig.curl(side, _fingers[side], ahead.cross(palm).normalized(), deg_to_rad(12.0) * free)
