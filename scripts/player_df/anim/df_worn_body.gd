class_name DfWornBody
extends Node3D

# dfgk body/beriul.ts: the body drawn in the figure's place. The figure
# (DfFigure, the UAL mannequin, never drawn) plays every clip and every turn
# after them; each frame its pose is copied onto this body bone by bone --
# each bone given the same change from rest, in the two roots' frames -- and
# its hips put where the figure's are, scaled by the two hips' heights. Then
# this body's own corrections (the arm splay); then every hand and foot the
# figure's IK brought to a target this frame is brought to the same place by
# this body's own limbs, its hips sunk so shorter legs reach the feet's
# targets: its shoulders, arms and legs are not the figure's, and copied turns
# alone leave a hanging hand a hand's width off the ledge. Its springs swing on
# top.
#
# This node is the body's root: where the figure's root is, turned as it is,
# scaled by `mount_scale` (and THIRD_PERSON_SCALE while seen from outside).
#
# THE SIZE. A body whose own tuning file (scenes/player/tuning/<model>.json,
# not default.json) gives a mount_scale is drawn as dfgk draws Beriul from that
# file: mount_scale times the body height over MOUNT_HEIGHT, so a short collider
# gets her in proportion. DO NOT draw it at mount_scale whatever the body: it
# stands a head over a short collider. Any other body falls back to the
# figure's own rule: its neck at the eye height.
#
# Bones are matched by their humanoid names (PKG's import retargets both
# skeletons to Godot's profile). One exception, dfgk's: a body whose UpperChest
# was spliced in (BoneSplice) has no chest bone of its own above Chest, so its
# Chest takes the figure's UpperChest turn and the spliced bone rides along.
# A bone with no partner keeps its rest pose against its parent.
#
# THIRD_PERSON_SCALE, STRIDE and HANG_* are dfgk's BERIUL dials, static vars the
# F1 panel (DfPanelDials) tunes live.

## The body height, metres, a tuning file's mount_scale and eye_forward were
## tuned for.
const MOUNT_HEIGHT := 1.8
## [PKG CameraConfig.third_person_body_scale; dfgk BERIUL.thirdPersonScale]
## The body's size while the chase view shows it, about its feet. Nothing else
## follows it: not the capsule, not the moves, not the eye. Drawn at
## first-person size it looms over the capsule in third person.
static var THIRD_PERSON_SCALE := 0.9
## [dfgk BERIUL_HEAD_SCALE] Head bone scales dfgk sets on a body before
## measuring it, by model file name. dfgk's only.
const HEAD_SCALES := {"beriul_body": 0.85}
## [dfgk BERIUL] A body drawn as dfgk draws Beriul (its own tuning file gives
## its size):
## STRIDE: its stride, as a share of the clip's. The figure walks shorter steps
## at a quicker cadence while it is worn (DfStrideWarp.legs). Its legs are
## shorter than the figure's; at the figure's full stride a crouch walk splits
## them.
## HANG_*: where a hand let go in the hang turn rests, from its shoulder: down,
## out to its side and forward, as shares of its arm's length. The palm at the
## side of the waist, a little in front of the hip, the arm loose. Further out
## the elbow wings out (hands on hips); straight down and back the hand goes
## behind the body.
static var STRIDE := 0.8
static var HANG_DOWN := 0.72
static var HANG_OUT := -0.05
static var HANG_FORWARD := 0.22

## The figure this body copies.
var figure: Node3D
var model: Node3D
var skeleton: Skeleton3D
var pose: DfPoseBuffer
var springs: DfSprings
## The body's drawn scale (first person).
var mount_scale := 1.0
## [PKG eye_forward] Metres the eye sits ahead of the body's axis for this body,
## from its own tuning file and in proportion to the body; null without one: the
## eye uses its own.
var eye_forward: Variant = null
## Whether the chase view shows the body this frame.
var third_person := false
## Its head's size against the model's own (HEAD_SCALES), 1 for most bodies.
var head_scale := 1.0
## Microseconds the last second pass took.
var ik_usec := 0
## The share of the clip's stride this body's legs take: see DfStrideWarp.legs.
var stride_share := 1.0
## Drawn as dfgk draws Beriul: its own hang rest (HANG_*) for a hand let go.
var _own_hang := false
## This body's own limbs, bent to the figure's targets.
var _legs: DfLegRig
var _arms: DfLegRig
## Upper arm (x) and forearm (y) roll in radians, per side.
var _roll: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Metres of arm to spare hanging by the hands, of the arm with more; -INF for
## no hang this frame.
var slack := -INF
## Metres its hips are down for its feet, eased.
var _sink := 0.0

## The model in this root's frame.
var _skeleton_in_root := Transform3D.IDENTITY
## Per bone: the figure bone it copies, or -1.
var _source := PackedInt32Array()
## Per bone: the figure's rest turn inverted times this body's, in the roots' frames.
var _from_rest: Array[Quaternion] = []
## Bones parent first.
var _order := PackedInt32Array()
var _turns: Array[Quaternion] = []
var _hips := -1
var _hips_rest := Vector3.ZERO
var _figure_pelvis_rest := Vector3.ZERO
var _hips_ratio := 1.0
var _collar := PackedInt32Array()
var _blink: Node = null
## Per BoneSplay of the body: {clips, degrees, blend, bones: [[bone, side]], weight}.
var _splays: Array = []

## Builds the body `profile` names, worn over `p_figure`. Null when the profile
## names no scene or it has no humanoid skeleton.
static func wear(profile: Resource, p_figure: Node3D, first_layers: int, third_layers: int) -> DfWornBody:
	var scene: PackedScene = profile.get("scene") if profile != null else null
	if scene == null:
		return null
	var body := DfWornBody.new()
	body.name = "Body"
	body.top_level = true
	body.figure = p_figure
	p_figure.add_child(body)
	if not body._build(profile, scene, first_layers, third_layers):
		body.queue_free()
		return null
	return body

func _build(profile: Resource, scene: PackedScene, first_layers: int, third_layers: int) -> bool:
	var instance := scene.instantiate()
	if not (instance is Node3D):
		instance.free()
		return false
	model = instance
	var tuned: Dictionary = BodyTuning.load_for(scene.resource_path)
	var mount_rotation: Vector3 = profile.get("mount_rotation_degrees")
	if tuned.get("mount_rotation_degrees") is Array:
		var r: Array = tuned["mount_rotation_degrees"]
		mount_rotation = Vector3(float(r[0]), float(r[1]), float(r[2]))
	# The root faces +Z, as dfgk's bodies are modelled; a profile's mount
	# rotation is what turns its model to face -Z, so the model sits here turned
	# by that less a half turn.
	var turn := mount_rotation - Vector3(0.0, 180.0, 0.0)
	model.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(turn.x), deg_to_rad(turn.y), deg_to_rad(turn.z))), Vector3.ZERO)
	add_child(model)
	skeleton = DfFigure._find_skeleton(model)
	if skeleton == null or skeleton.find_bone("Hips") < 0 or skeleton.find_bone("Neck") < 0:
		return false
	_skeleton_in_root = Transform3D.IDENTITY
	var n: Node = skeleton
	while n != self and n is Node3D:
		_skeleton_in_root = (n as Node3D).transform * _skeleton_in_root
		n = n.get_parent()
	var model_name := scene.resource_path.get_file().get_basename()
	var head := skeleton.find_bone("Head")
	if HEAD_SCALES.has(model_name) and head >= 0:
		# Before anything is measured: the springs and the rests see the head
		# at the size it is drawn.
		head_scale = float(HEAD_SCALES[model_name])
		var rest := skeleton.get_bone_rest(head)
		skeleton.set_bone_rest(head, Transform3D(rest.basis.scaled_local(Vector3.ONE * head_scale), rest.origin))
		skeleton.reset_bone_pose(head)
	pose = DfPoseBuffer.new(skeleton)

	var c: DfCharacter = figure.character
	var size: float = c.config.body.height / MOUNT_HEIGHT
	# The model's own file only: default.json's mount_scale is the ME player's
	# number for any body, not a size dfgk draws one at.
	var own_file := FileAccess.file_exists(BodyTuning.DIRECTORY + model_name + ".json")
	var own_tuning: Dictionary = tuned if own_file else {}
	if own_tuning.has("mount_scale"):
		mount_scale = float(own_tuning["mount_scale"]) * size
		stride_share = STRIDE
		_own_hang = true
		if own_tuning.has("eye_forward"):
			eye_forward = float(own_tuning["eye_forward"]) * size
	else:
		var neck := (_skeleton_in_root * skeleton.get_bone_global_rest(skeleton.find_bone("Neck")).origin).y
		mount_scale = c.config.view.eye_height / neck if neck > 1e-3 else 1.0

	_take_over_body_nodes(first_layers, third_layers)
	_map_bones()
	for b in skeleton.get_bone_count():
		if _source[b] >= 0 or b == _hips:
			pose.write_bone(b)
	for s in _splays:
		for pair in s.bones:
			pose.write_bone(pair[0])
	for name in ["Neck", "Head"]:
		if skeleton.find_bone(name) >= 0:
			_collar.append(skeleton.find_bone(name))
	return _build_limbs()

## Its limbs, as the figure's: the same bones by humanoid name. Lengths on it
## are measured against the figure's: the same world size.
func _build_limbs() -> bool:
	var legs: Array[DfLegRig.Limb] = []
	var arms: Array[DfLegRig.Limb] = []
	for s in ["Left", "Right"]:
		var leg := [skeleton.find_bone(s + "UpperLeg"), skeleton.find_bone(s + "LowerLeg"), skeleton.find_bone(s + "Foot"), skeleton.find_bone(s + "Toes")]
		var arm := [skeleton.find_bone(s + "UpperArm"), skeleton.find_bone(s + "LowerArm"), skeleton.find_bone(s + "Hand"), skeleton.find_bone(s + "MiddleProximal")]
		if -1 in leg or -1 in arm:
			return false
		legs.append(DfLegRig.Limb.new(leg[0], leg[1], leg[2], leg[3]))
		arms.append(DfLegRig.Limb.new(arm[0], arm[1], arm[2], arm[3]))
		for b in leg + arm:
			pose.write_bone(b)
	var size: float = figure.scale_factor
	_legs = DfLegRig.new(pose, _hips, legs, size, _skeleton_in_root)
	# As the figure's: an elbow bends back and down.
	var elbow := Vector3(0, -1, -1)
	_arms = DfLegRig.new(pose, _hips, arms, size, _skeleton_in_root, [elbow, elbow])
	return true

## Which figure bone each of this body's bones copies, and the rests they are
## measured between.
func _map_bones() -> void:
	var f_skeleton: Skeleton3D = figure.skeleton
	var f_in_root: Transform3D = figure._skeleton_in_root
	var count := skeleton.get_bone_count()
	_source.resize(count)
	_from_rest.resize(count)
	_turns.resize(count)
	var spliced_upper_chest := false
	for node in skeleton.get_children():
		if node is BoneSplice and (node as BoneSplice).bone_name == "UpperChest":
			spliced_upper_chest = true
	var own_rot := _skeleton_in_root.basis.get_rotation_quaternion()
	var their_rot := f_in_root.basis.get_rotation_quaternion()
	for b in count:
		var name := skeleton.get_bone_name(b)
		var from := name
		if spliced_upper_chest:
			if name == "UpperChest":
				from = ""
			elif name == "Chest":
				from = "UpperChest"
		var s := f_skeleton.find_bone(from) if from != "" else -1
		_source[b] = s
		if s >= 0:
			var theirs := their_rot * f_skeleton.get_bone_global_rest(s).basis.get_rotation_quaternion()
			var mine := own_rot * skeleton.get_bone_global_rest(b).basis.get_rotation_quaternion()
			_from_rest[b] = (theirs.inverse() * mine).normalized()
	_order = DfSprings._parent_first(skeleton)
	_hips = skeleton.find_bone("Hips")
	_hips_rest = _skeleton_in_root * skeleton.get_bone_global_rest(_hips).origin
	_figure_pelvis_rest = f_in_root * f_skeleton.get_bone_global_rest(f_skeleton.find_bone("Hips")).origin
	_hips_ratio = _hips_rest.y / _figure_pelvis_rest.y if absf(_figure_pelvis_rest.y) > 1e-6 else 1.0

## The body scene's own presentation nodes, put to this player's use:
## - HeadlessVariant's split (the headless copy on `first`, the whole body on
##   `third`). Its own _ready() looks for the ME player and so never runs here;
##   its split is called directly.
## - SpringChains: their groups go to DfSprings, they are switched off.
## - BoneSplay: read for dfgk's SPLAYS (the same numbers), switched off.
## - Other ClipScopedModifiers (BonePoseOffset): switched off; dfgk uses the
##   figure's own corrective poses, copied with the rest of its pose (see
##   DfBonePoses).
## - BlinkController keeps running on its own; hold_eyes() closes it.
func _take_over_body_nodes(first_layers: int, third_layers: int) -> void:
	var chains: Array = []
	for node in skeleton.get_children():
		if node is SpringChains:
			chains.append(node)
		elif node is BoneSplay:
			var splay := node as BoneSplay
			var bones: Array = []
			for name in splay.bones:
				var b := skeleton.find_bone(name)
				if b >= 0:
					var side := signf(skeleton.get_bone_global_rest(b).origin.x)
					if side != 0.0:
						bones.append([b, side])
			_splays.append({clips = splay.clips.duplicate(), degrees = splay.degrees,
				blend = splay.blend_time, bones = bones, weight = 0.0})
			splay.active = false
		elif node is ClipScopedModifier:
			(node as ClipScopedModifier).active = false
	var split := HeadlessVariant.new()
	var head_bones: Dictionary = split._head_bone_set(skeleton)
	if not head_bones.is_empty():
		split._run_split(skeleton, head_bones, first_layers, third_layers)
	split.free()
	springs = DfSprings.new()
	springs.name = "DfSprings"
	skeleton.add_child(springs)
	springs.build(skeleton, chains)
	springs.figure_root = self
	_blink = model.find_child("Blink", true, false)
	if _blink != null and not _blink.has_method("set_held_closed"):
		_blink = null

## This body's pose from the figure's, once the figure's bones are final for the
## frame; `seconds` is the frame's length. Written to the skeleton here.
func follow(seconds: float, clip: String) -> void:
	var f_pose: DfPoseBuffer = figure.pose
	var f_in_root: Transform3D = figure._skeleton_in_root
	var their_rot := f_in_root.basis.get_rotation_quaternion()
	var own_rot := _skeleton_in_root.basis.get_rotation_quaternion()
	var root_turn: Quaternion = figure.global_transform.basis.get_rotation_quaternion()
	global_transform = Transform3D(Basis(root_turn).scaled(Vector3.ONE * mount_scale * (THIRD_PERSON_SCALE if third_person else 1.0)), figure.global_position)
	pose.reset()
	for b in _order:
		var p := pose.parent[b]
		var parent_turn: Quaternion = own_rot if p < 0 else _turns[p]
		var turn: Quaternion
		var s := _source[b]
		if s >= 0:
			# The same change from rest, in the roots' frame: the figure's now
			# times its rest inverted, onto this body's rest.
			turn = (their_rot * f_pose.global_pose(s).basis.get_rotation_quaternion()) * _from_rest[b]
		else:
			turn = parent_turn * pose.rest_rotation[b]
		turn = turn.normalized()
		_turns[b] = turn
		pose.rotation[b] = (parent_turn.inverse() * turn).normalized()
	pose.invalidate_all()
	# [poolcore] The hips go where the figure's go from rest, scaled by the hips'
	# heights.
	var pelvis_in_root: Vector3 = f_in_root * f_pose.global_pose(figure.bone("Hips")).origin
	var at := (pelvis_in_root - _figure_pelvis_rest) * _hips_ratio + _hips_rest
	var in_skeleton := _skeleton_in_root.affine_inverse() * at
	var hp := pose.parent[_hips]
	pose.set_position(_hips, in_skeleton if hp < 0 else pose.global_pose(hp).affine_inverse() * in_skeleton)
	pose.to_world = skeleton.global_transform
	var forward := root_turn * Vector3(0, 0, 1)
	_correct(seconds, clip, forward)
	var ik: DfFigureIk = figure.ik
	var ik_from := Time.get_ticks_usec()
	_legs.restore()
	_arms.restore()
	_reach(ik.rig, _legs, forward, seconds, ik)
	slack = -INF
	_reach(ik.arm_rig, _arms, forward, -1.0, ik)
	# Solved again at this body's own lengths: the final pose is blended too, or
	# switching the line targets on and off snaps the wrists.
	_arms.blend_contact(ik.arm_rig.line_contact, seconds, 0.11)
	_legs.blend_contact(ik.rig.line_contact, seconds, 0.11)
	for side in 2:
		_share_grip_twist(side, seconds)
	ik_usec = Time.get_ticks_usec() - ik_from
	pose.commit()

## [dfgk beriul.ts correct(); PKG BoneSplay] The upper arms swung out from the
## body, about its forward axis, while the listed clips play: the clips were
## authored on shoulders wider than the hips, and on a narrower body a copied
## turn carries a hanging hand into the hips. Only the clips where the arms hang
## against the body: at a run they swing clear on their own.
func _correct(seconds: float, clip: String, forward: Vector3) -> void:
	if _splays.is_empty():
		return
	var by_bone := {}
	for s in _splays:
		var blend: float = s.blend
		var step := seconds / blend if blend > 0.0 else INF
		var wanted := 1.0 if clip in s.clips else 0.0
		s.weight = float(s.weight) + clampf(wanted - float(s.weight), -step, step)
		if s.weight <= 0.0:
			continue
		for pair in s.bones:
			by_bone[pair] = float(by_bone.get(pair, 0.0)) + float(s.degrees) * float(s.weight)
	for pair: Array in by_bone:
		# About the forward axis a hanging arm swings toward the body's +X: the
		# left arm takes the angle, the right its negative.
		pose.turn_in_world(pair[0], Quaternion(forward.normalized(), deg_to_rad(float(by_bone[pair]) * float(pair[1]))))

## This body's limbs to where the figure's ends are, for each limb the figure
## bent this frame. For the legs (`seconds` given, not negative) a foot its
## shorter leg cannot reach brings its hips down, eased and no further than the
## figure's own (DfStrideWarp.PELVIS_DROP): unbounded, a crouch's stride sinks
## them a third of a metre. A hand never moves them.
func _reach(theirs: DfLegRig, mine: DfLegRig, forward: Vector3, seconds: float, ik: DfFigureIk) -> void:
	var sinks := seconds >= 0.0
	var targets: Array = [null, null]
	for side in 2:
		if theirs.reached[side]:
			targets[side] = theirs.pose.world_position(theirs.legs[side].foot)
	if targets[0] == null and targets[1] == null:
		if sinks:
			_sink = 0.0
		return
	if sinks:
		var needed := 0.0
		for side in 2:
			if targets[side] != null:
				needed = maxf(needed, mine.sink_to_reach(side, targets[side]))
		var k := 1.0 - exp(-seconds / DfStrideWarp.EASE_TIME) if DfStrideWarp.EASE_TIME > 0.0 else 1.0
		_sink += (minf(needed, DfStrideWarp.PELVIS_DROP * float(figure.scale_factor)) - _sink) * k
		mine.move_pelvis(-_sink)
	var on_bar := not sinks and theirs.line_contact == "Swing"
	var straight := DfFigureIk.SWING_STRAIGHT if on_bar else DfFigureIk.HANG_STRAIGHT
	# Start easing only beyond the loaded span so the wrist stays on the bar.
	var soft := 1.0 - DfFigureIk.SWING_STRAIGHT if on_bar else DfLegRig.SOFT_REACH
	for side in 2:
		if targets[side] == null:
			continue
		var target: Vector3 = targets[side]
		# A hand let go hangs from THIS body's shoulder, by its own arm's length
		# and measures: the figure's point is out past a narrower shoulder, and
		# reaching for it wings the elbow out.
		var hang: Variant = ik.hangs[side] if not sinks and _own_hang else null
		if hang != null:
			var arm := mine.legs[side]
			var rest := Vector3(0.0, -HANG_DOWN, 0.0) + (hang.out as Vector3) * HANG_OUT + (hang.back as Vector3) * -HANG_FORWARD
			var own := pose.world_position(arm.thigh) + rest * mine.length(side)
			target += (own - (hang.at as Vector3)) * float(hang.free)
		if not sinks and ik.hanging:
			slack = maxf(slack, mine.length(side) * straight - pose.world_position(mine.legs[side].thigh).distance_to(target))
		mine.ways[side] = theirs.ways[side]
		mine.reach(side, target, forward, true, theirs.anchors[side], soft)

## Correct the final blended pose. Cancel each roll at the child so the
## elbow, wrist and palm stay in place. Solve from the hand back because
## a two-bone solve can spin the forearm rapidly during a grip change.
func _share_grip_twist(side: int, seconds: float) -> void:
	var arm := _arms.legs[side]
	var hand := arm.foot
	var forearm := arm.calf
	var roll := _roll[side]
	if _arms.reached[side]:
		var wrist := _axial_twist(hand, pose.rotation[hand])
		# Taper the remaining wrist roll to zero where +PI meets -PI.
		var keep := deg_to_rad(24.0) * (1.0 - smoothstep(deg_to_rad(135.0), PI, absf(wrist)))
		roll.y = move_toward(wrist, 0.0, keep)
		var corrected := pose.rotation[forearm] * Quaternion(pose.position[hand].normalized(), roll.y)
		var elbow := _axial_twist(forearm, corrected)
		# Keep the upper arm on the same side of the half-turn cut.
		if absf(elbow) > deg_to_rad(150.0) and elbow * roll.x < 0.0:
			elbow -= signf(elbow) * TAU
		var target := move_toward(elbow, 0.0, deg_to_rad(60.0)) * 0.6
		roll.x = move_toward(roll.x, target, deg_to_rad(1200.0) * seconds)
	else:
		roll = roll.move_toward(Vector2.ZERO, deg_to_rad(1200.0) * seconds)
	_roll[side] = roll
	if roll.is_zero_approx():
		return
	var upper := Quaternion(pose.position[forearm].normalized(), roll.x)
	var lower := Quaternion(pose.position[hand].normalized(), roll.y)
	pose.set_rotation(arm.thigh, (pose.rotation[arm.thigh] * upper).normalized())
	pose.set_rotation(forearm, (upper.inverse() * pose.rotation[forearm] * lower).normalized())
	pose.set_rotation(hand, (lower.inverse() * pose.rotation[hand]).normalized())

func _axial_twist(bone: int, rotation: Quaternion) -> float:
	var delta := rotation * pose.rest_rotation[bone].inverse()
	var along := Vector3(delta.x, delta.y, delta.z).dot(pose.position[bone].normalized())
	return wrapf(2.0 * atan2(along, delta.w), -PI, PI)

## The neck and head joints in the world, this frame: what the first-person eye
## keeps clear of looking down.
func collar() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for b in _collar:
		out.append(pose.world_position(b))
	return out

func shift(by: Vector3) -> void:
	global_position += by
	pose.to_world = skeleton.global_transform

func hold_eyes(closed: bool) -> void:
	if _blink != null:
		_blink.set_held_closed(closed)

## Forgets motion, as after a teleport.
func reset() -> void:
	springs.reset()
	_roll.fill(Vector2.ZERO)
