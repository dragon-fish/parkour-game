class_name DfFigure
extends Node3D

# dfgk body/mannequin.ts: the body drawn for the df character. It READS the
# simulation -- the move, its pose (DfMovePose), the velocity, the input's
# direction, the view -- and never writes back: the logic moves the body, the
# clips play in place, stretched to the logic's durations (spec decision 8).
#
# Sample clips and apply view corrections in the animation library's frame.
# Only the profile's skeleton enters the scene. Its retargeted pose receives
# the contact pass before the eye reads it and springs run.

## The final pose is committed. The eye may still shift the whole body.
signal posed(figure: DfFigure)

## [PKG] body_animation_blend_time: seconds one clip takes to give way to the next.
const BLEND_TIME := 0.15
## Dial: how fast a body on the spot goes down into a crouch and stands up out of it,
## against the clips' own 0.83 s.
static var CROUCH_RATE := 1.4
## [PKG CoilConfig.landing_hold_time] Seconds a coil's landing keeps whatever
## clip is on screen: through the one tick of Crouch it passes on its way to
## Walking, and no longer. Without it the landing fades into a crouch-walk
## nobody asked for; held longer, the tuck plays on with the feet down.
const COIL_LANDING_HOLD := 0.05
## [PKG ARM_OVERLAY_BONES / ARM_OVERLAY_CLIPS] A pull-up into a duct plays a
## crouch for the body (DfClipPolicy's Grab), and these bones take the climb's
## arms on top of it, so the hands still reach for the lip while the body stays
## folded. The main chain only: the fingers follow their parents. ClimbUp_1m
## leads; ClimbLedge argued better and looked worse.
const ARM_CHAIN: Array[String] = ["LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]
const ARM_OVERLAY_CLIPS: Array[String] = ["ClimbUp_1m", "ClimbUp_2m", "ClimbLedge"]

# The body's facing apart from the view, and the head that covers the
# difference. PKG's player.gd _drive_body_yaw() and head_look.gd.

## [PKG] body_turn_input_threshold: input above this and the body turns to face the view.
const TURN_INPUT := 0.2
## [PKG] body_turn_speed_deg: how fast it does, radians a second.
const TURN_SPEED := 540.0 * PI / 180.0
## [DIAL] Moving, the view is followed in three layers: the head at once, the
## chest eased over this many seconds, the hips and legs over the longer one.
## Not PKG's, which swings the whole body round at TURN_SPEED. Judged by eye.
const CHEST_FOLLOW_TIME := 0.1
const HIPS_FOLLOW_TIME := 0.22
## [DIAL] How far each layer may trail the view while moving, radians. Past the
## SOFT angle the hips stop easing and come round at TURN_SPEED; the MAX is
## never exceeded, however fast the mouse goes. DO NOT let moving legs trail by
## the standing quarter turn: they run sideways under the body.
const HIPS_SOFT_LAG := 25.0 * PI / 180.0
const HIPS_MAX_LAG := 45.0 * PI / 180.0
const CHEST_MAX_LAG := 20.0 * PI / 180.0
## [PKG] turn_in_place_angle_deg: standing, the view may lead the body this far
## before the feet step round.
const TURN_IN_PLACE_ANGLE := PI / 2.0
## [PKG] turn_in_place_time: seconds the body takes to come round that angle.
const TURN_IN_PLACE_TIME := 0.3
## [PKG] freeze_visual_yaw: moves that hold the heading they began with whatever
## the view does.
const HOLDS_HEADING: Array[StringName] = [&"Slide", &"RampSlide", &"SpringBoard"]
## Moves that lay the body along the floor it is on. [PKG] Not while getting up:
## left upright then, the body eases back onto its feet with the clip.
const LIES_ON_FLOOR: Array[StringName] = [&"Slide", &"RampSlide", &"LayOnGround"]
## The moves where the feet carry the body over the ground and are placed on it.
const ON_FOOT: Array[StringName] = [&"Walking", &"Crouch"]
const SPINE: Array[String] = ["Spine", "Chest", "UpperChest"]
const HEAD: Array[String] = ["Neck", "Head"]
## [PKG] HeadLook: the chest takes this share of the turn, lower bones less than
## upper; the neck and head the rest.
const SPINE_YAW_SHARE := 0.5
## The one-handed vault clips, whose hips the camera's bank follows. They plant
## opposite hands: SafetyVault the right, leaning that way; ClimbUp_1m the left.
## DO NOT bank them the same way: the view leans away from the hand.
const VAULT_LEAN_CLIPS: Array[String] = ["SafetyVault", "ClimbUp_1m"]
## [PKG] allows_spine_twist = false: the moves whose hands are on a ledge, where
## the chest takes none of the head's turn. DO NOT give them the share: the
## shoulders cannot turn without taking the arms along, and the arms swing into
## the wall.
const HANDS_ON_LEDGE: Array[StringName] = [&"IntoGrab", &"Grab", &"GrabTransfer", &"Ladder", &"Swing", &"Zipline", &"LedgeWalk"]
## [PKG] The most the chest leans with the view's pitch, looking up and down, radians.
const SPINE_PITCH_UP := 8.0 * PI / 180.0
const SPINE_PITCH_DOWN := 22.0 * PI / 180.0
## [PKG] YAW_LIMIT_DEG: the head turns no further than this from the body.
const HEAD_YAW_LIMIT := PI / 2.0
## [PKG] LOWER_TWIST_LIMIT_DEG: the most the hips turn toward the way of travel
## under a forward clip.
const LOWER_TWIST_LIMIT := 50.0 * PI / 180.0
## [PKG] RATE: radians a second the head moves toward where it is asked to look.
const HEAD_RATE := 10.0
## Seconds a hanging body takes to come down onto straight arms, and metres it may.
const HANG_TIME := 0.06
const HANG_MOST := 0.35

## The simulation this figure is drawn for. Read only.
var character: DfCharacter
var policy := DfClipPolicy.new()
var tuning := DfClipTuning.new()
var worn: DfWornBody
## Public indices and poses refer to the same skeleton the player sees.
var pose: DfPoseBuffer
var _sampled: DfPoseBuffer
var _motion_scale := 1.0
var _names := PackedStringArray()
var poses := DfBonePoses.new()
## Every clip of the library, by name.
var clips := {}
## The clip on screen.
var clip := ""
## The mannequin's scale: its neck at the body's eye height.
var scale_factor := 1.0
## The same as scale_factor, by the name dfgk's lengths authored on its figure
## are multiplied by.
var mannequin_scale := 1.0
## The yaw the figure faces; the view may be elsewhere.
var body_yaw := NAN
## [PKG] Where the head is this frame against where it rests on a body standing
## at the feet, in the world. What an eye riding the head inherits. The clip's
## own offset is part of it; see clip_offset.
var head_displacement := Vector3.ZERO
## The clip's correction to where the figure sits, in the world, as applied this frame.
var clip_offset := Vector3.ZERO
## How far through its sideways swing a one-handed vault's pelvis is, 0 to 1,
## signed by the side it leans to: positive to the figure's right. Null with
## neither clip of VAULT_LEAN_CLIPS on screen. The camera banks by it, so the
## bank rises and falls with the hips (SafetyVault's swing over slowly and drop
## back fast) and leans the way they do.
var vault_bank: Variant = null
## First-person wing corrections for the springs, 0 to 1 (DfSprings).
var wing_hold := 0.0
var wing_fold := 0.0
## dfgk's IK (DfFigureIk): the stride warp, foot placement, the hands on
## ledges, tops and the floor, the line contacts. Runs after the clips, the
## head's turn and the corrections; its switches are its `hand_grip`,
## `foot_placement` and `stride_warp`.
var ik: DfFigureIk
## Called with this figure after its own IK, before anything is measured or
## written: further IK writes into `pose` here. Batch the writes, then read;
## see DfPoseBuffer.
var ik_pass: Array[Callable] = []
## Microseconds the last frame's IK took, including grip twist:
## for the debug panel and the capture tool.
var ik_usec := 0
## The view yaw and pitch of the last update, and its frame length.
var view_yaw := 0.0
var view_pitch := 0.0
var seconds := 0.0
## Where the body is drawn this frame (the logic's feet, interpolated).
var feet := Vector3.ZERO
## Horizontal velocity, grounded, on its own feet: for IK.
var velocity := Vector3.ZERO
var grounded := false
var on_foot := false

var _bones := {}
var _hips := -1
var _spine := PackedInt32Array()
var _head := PackedInt32Array()
var _limbs: Array = []
var _head_rest := Vector3.ZERO
var _pelvis_rest := 0.0
## The skeleton node's transform in this root's frame, unscaled by it.
var _skeleton_in_root := Transform3D.IDENTITY
var _playing: DfClip = null
## Clips with weight, or running: what is sampled and eased each frame.
var _active: Array[DfClip] = []
var _last_move: StringName = &""
## The last frame was in a spring board's throw.
var _was_thrown := false
var _once := ""
var _once_left := 0.0
var _coil_hold := false
var _last_tucked := false
var _stepping_round := 0.0
var _lag_carried := 0.0
var _chest_lag_carried := 0.0
var _up := Vector3.UP
var _root_turn := Quaternion.IDENTITY
## The body's lean on a beam.
var beam := DfBeamPose.new()
## The jump at a run.
var leap := DfLeap.new()
## Landed from a leap across and not yet running the way it is steered.
var _off_leap := false
## The way of a side jump with no leap in it, to its landing: 1 right, -1 left, 0 none.
var dodging := 0
var dodge_arms := DfDodgeArms.new()
## Which foot is in front, kept from one clip to the next.
var stance := DfStance.new()
var _swing_offset := Vector3.ZERO
var _offset := Vector3.ZERO
var _head_yaw := 0.0
var _chest_yaw := NAN
var _head_pitch := 0.0
var _twist := 0.0
var _lift_cancel := 0.0
## Metres the figure is let down from its hands.
var _hang_drop := 0.0
var _move_pose: DfMovePose = null
var _vault_lean := {}
var _arm_overlay: Dictionary = {}
var _arm_weight := 0.0
var _arm_time := 0.0
var _arm_duration := 0.0
var _climbing_low := false
## Sampling scratch, per bone.
var _w_pos := PackedFloat64Array()
var _w_rot := PackedFloat64Array()
var _w_scl := PackedFloat64Array()
var _acc_pos := PackedVector3Array()
var _acc_scl := PackedVector3Array()
var _acc_rot: Array[Quaternion] = []
var _touched := PackedInt32Array()
## The clip pack the mannequin came from: what its measured strides are kept by.
var _model_key := ""

## The path of the clip pack the mannequin was made from (the ragdoll lab copies it).
var pack_path: String:
	get:
		return _model_key

## Clip libraries read once per process, by path: {name: Animation}.
static var _libraries := {}

## Builds the figure for `profile` (a BodyProfile) under `parent_node`. Null when
## the profile names no scene, or none of its clip packs carries a humanoid
## skeleton to be the figure, or its scene has none to wear.
static func mount(profile: Resource, p_character: DfCharacter, parent_node: Node, first_layers: int, third_layers: int) -> DfFigure:
	if profile == null or profile.get("scene") == null:
		return null
	var figure := DfFigure.new()
	figure.name = "Figure"
	figure.character = p_character
	figure.top_level = true
	parent_node.add_child(figure)
	if not figure._build(profile, first_layers, third_layers):
		figure.queue_free()
		return null
	return figure

func _build(profile: Resource, first_layers: int, third_layers: int) -> bool:
	var model: Node3D
	var skeleton: Skeleton3D
	var scene: PackedScene = profile.get("scene")
	tuning = DfClipTuning.for_model(scene.resource_path)
	for packed: PackedScene in profile.get("animation_libraries"):
		if packed == null:
			continue
		var instance := packed.instantiate()
		var found := _find_skeleton(instance)
		if instance is Node3D and found != null and found.find_bone("Hips") >= 0 and found.find_bone("Neck") >= 0:
			model = instance
			skeleton = found
			_model_key = packed.resource_path
			break
		instance.free()
	if model == null:
		return false
	# Read the pack off-tree. Only the tracks and rest data survive setup.
	_motion_scale = skeleton.motion_scale
	_skeleton_in_root = Transform3D.IDENTITY
	var n: Node = skeleton
	while n is Node3D:
		_skeleton_in_root = (n as Node3D).transform * _skeleton_in_root
		n = n.get_parent()
	_sampled = DfPoseBuffer.new(skeleton, false)
	for i in skeleton.get_bone_count():
		_names.append(skeleton.get_bone_name(i))
		_bones[_names[i]] = i
	_hips = _bones["Hips"]
	for name in SPINE:
		if _bones.has(name):
			_spine.append(_bones[name])
	for name in HEAD:
		if _bones.has(name):
			_head.append(_bones[name])
	for name in DfBonePoses.POSED_LIMBS:
		if _bones.has(name):
			_limbs.append([name, _bones[name]])

	# [PKG] mount_scale: the figure is sized so that its NECK, not its eyes and
	# not the top of its head, lands at the body's eye height. The eye then sits
	# below the figure's own, about the top of its chest, which is where a
	# first-person view reads right; the figure comes out a little taller than
	# the body it is drawn for. DO NOT size it to the body's height: the eye is
	# then level with the figure's face.
	var eye_height: float = character.config.view.eye_height
	var neck_height := _rest_in_root(_head[0]).y
	scale_factor = eye_height / neck_height if neck_height > 1e-3 else 1.0
	mannequin_scale = scale_factor
	_pelvis_rest = _rest_in_root(_hips).y * scale_factor
	_head_rest = _rest_in_root(_head[_head.size() - 1]) * scale_factor

	_load_clips(profile, model, skeleton)
	dodge_arms.build(clips, ARM_CHAIN.map(func(n: String) -> int: return _bones.get(n, -1)))
	var count := skeleton.get_bone_count()
	_w_pos.resize(count)
	_w_rot.resize(count)
	_w_scl.resize(count)
	_acc_pos.resize(count)
	_acc_scl.resize(count)
	_acc_rot.resize(count)
	leap.build(clips, _bones)
	stance.build(_model_key, clips, _names, _sampled, _motion_scale, func(c: DfClip, t: float) -> void:
		_sampled.reset()
		_sample([[c, 1.0, t]]))
	# Measured before any clip plays.
	for name in VAULT_LEAN_CLIPS:
		if clips.has(name):
			var lean := _measure_lean(clips[name])
			if not lean.is_empty():
				_vault_lean[clips[name]] = lean
	for name in ARM_OVERLAY_CLIPS:
		if not clips.has(name):
			continue
		var overlay: DfClip = clips[name]
		var tracks: Array = []
		for entry in overlay.tracks:
			if entry[2] >= 0 and skeleton.get_bone_name(entry[0]) in ARM_CHAIN:
				tracks.append([entry[0], entry[2]])
		_arm_overlay = {clip = overlay, tracks = tracks}
		break
	_sampled.reset()
	model.free()
	worn = DfWornBody.wear(profile, self, first_layers, third_layers)
	if worn == null:
		return false
	pose = worn.pose
	ik = DfFigureIk.new(self)
	ik.measure_strides(_model_key, clips, func(c: DfClip, t: float) -> void:
		_sampled.reset()
		_sample([[c, 1.0, t]]))
	_sampled.reset()
	return true

static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null

## A bone's rest place in this root's frame at the model's own size.
func _rest_in_root(bone_index: int) -> Vector3:
	return _skeleton_in_root * _sampled.global_pose(bone_index).origin

## Every clip the profile's packs carry, the first pack naming a clip winning.
func _load_clips(profile: Resource, model: Node3D, skeleton: Skeleton3D) -> void:
	var anims := {}
	var own := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if own != null:
		for name in own.get_animation_list():
			anims[String(name)] = own.get_animation(name)
	for packed: PackedScene in profile.get("animation_libraries"):
		if packed == null:
			continue
		var library := _library(packed)
		for name: String in library:
			if not anims.has(name):
				anims[name] = library[name]
	for name: String in anims:
		clips[name] = DfClip.make(name, anims[name], skeleton, float(tuning.starts.get(name, 0.0)))

static func _library(packed: PackedScene) -> Dictionary:
	var key := packed.resource_path
	if _libraries.has(key):
		return _libraries[key]
	var out := {}
	var instance := packed.instantiate()
	var player := instance.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player == null and instance is AnimationPlayer:
		player = instance
	if player != null:
		for name in player.get_animation_list():
			out[String(name)] = player.get_animation(name)
	instance.free()
	_libraries[key] = out
	return out

# --- the figure's API ------------------------------------------------------

## The bone of this humanoid name, or -1.
func bone(bone_name: String) -> int:
	return worn.skeleton.find_bone(bone_name)

## A bone's place in the world this frame, as posed so far.
func bone_world_position(bone_index: int) -> Vector3:
	return pose.world_position(bone_index)

## The standing height, metres, of the body it is drawn for.
var body_height: float:
	get:
		return character.config.body.height

## [PKG eye_forward] Metres the eye sits ahead of the body's axis for the worn
## body; null when it has no tuning of its own and the eye uses its own.
var eye_forward: Variant:
	get:
		return worn.eye_forward

## Where the hips are in the world, this frame.
var pelvis: Vector3:
	get:
		return pose.world_position(worn._hips)

## Seconds into the clip on screen.
var clip_time: float:
	get:
		return _playing.clip_time if _playing != null else 0.0

## The points a first-person eye keeps clear of looking down: the WORN body's
## neck and head joints, in the world, this frame (dfgk collar()).
func collar() -> Array[Vector3]:
	return worn.collar()

## The pelvis's lean across the figure, radians: its own up axis tilted about
## the figure's forward. Positive to the figure's left (its own +X).
func pelvis_lean() -> float:
	var up := _sampled.world_rotation(_hips) * Vector3.UP
	var local := _root_turn.inverse() * up
	return atan2(local.x, local.y)

## Moves the whole figure, after its bones are posed: for the frame being drawn.
func shift(by: Vector3) -> void:
	if by.length_squared() == 0.0:
		return
	global_position += by
	_sampled.to_world = global_transform * _skeleton_in_root
	worn.shift(by)

## Closes the eyes (death) or lets them blink again.
func hold_eyes(closed: bool) -> void:
	worn.hold_eyes(closed)

## Forgets motion, as after a teleport.
func reset() -> void:
	ik.reset_wall_touch()
	worn.reset()

# --- the frame ---------------------------------------------------------------

## Poses the figure for the frame update() set up, `dt` game seconds long: the
## clips advanced and sampled, the head turned, the corrections, IK, the pose
## retargeted and committed to the worn body, `posed` emitted. `outside` is the
## view's: the worn body is drawn at its chase-view size.
func pose_frame(dt: float, dead: bool, outside: bool) -> void:
	worn.third_person = outside
	_animate(dt)
	_turn_head()
	hold_eyes(dead)

## The wing corrections for the worn body's springs (DfFirstPersonMotion).
func set_wings(hold: float, fold: float) -> void:
	wing_hold = hold
	wing_fold = fold
	worn.springs.wing_hold = hold
	worn.springs.wing_fold = fold

## Once a rendered frame: `p_feet` is where the frame draws the body, `p_view_yaw`
## and `p_view_pitch` where it looks, `p_seconds` the frame's length in game time.
## `death` is the death clip family ("fall", "wall", "forward") or "".
func update(p_feet: Vector3, p_view_yaw: float, p_view_pitch: float, p_seconds: float, death: String = "") -> void:
	var dead := death != ""
	var c := character
	var move: StringName = &"Death" if dead else c.moves.current_name
	var move_pose: DfMovePose
	if dead:
		move_pose = DfMovePose.of(death)
		move_pose.facing = p_view_yaw
	else:
		move_pose = c.moves.pose
	_move_pose = move_pose
	var facing := move_pose.facing
	view_yaw = p_view_yaw
	view_pitch = p_view_pitch
	var turning := c.input.move.length() > TURN_INPUT
	if is_nan(body_yaw):
		body_yaw = p_view_yaw

	var step_round := ""
	## The body is following the view in layers this frame, rather than holding a heading.
	var following := false
	# The hang turn: past the angle, the body swings open toward the view about
	# the hand still holding.
	var swing := ik.turn_hang(move, move_pose, p_view_yaw, p_seconds)
	if not is_nan(facing):
		# The move says where the body faces: into its wall, along it.
		body_yaw += _clamp_abs(_wrap(facing + swing - body_yaw), TURN_SPEED * p_seconds)
		_stepping_round = 0.0
	elif not (move in HOLDS_HEADING):
		var behind := _wrap(p_view_yaw - body_yaw)
		# [PKG] Only a direction asked for turns the body. In the air with none
		# it keeps its heading like a body standing.
		if turning:
			# Eased while the view is close; the part beyond the soft angle is
			# taken at the whole-body turn's speed; the rest beyond the most is
			# taken at once.
			var excess := maxf(absf(behind) - HIPS_SOFT_LAG, 0.0)
			var eased := absf(behind) * _ease(p_seconds, HIPS_FOLLOW_TIME)
			body_yaw += signf(behind) * maxf(eased, minf(excess, TURN_SPEED * p_seconds))
			behind = _wrap(p_view_yaw - body_yaw)
			# The most bounds what the view gains on the hips, not what they
			# inherit: out of a move that held them to its wall (a pull-up with
			# the view turned along it) they trail by up to a quarter turn, and
			# snapping that to the most in one frame throws the head, and the eye
			# riding it, a quarter metre sideways. It comes round at TURN_SPEED.
			# The chest the same, below.
			var most := maxf(HIPS_MAX_LAG, _lag_carried - TURN_SPEED * p_seconds)
			if absf(behind) > most:
				body_yaw = p_view_yaw - signf(behind) * most
			_stepping_round = 0.0
			following = true
		else:
			# Standing: the body keeps its heading and the head does the
			# looking, until the view leads by a quarter turn; then the feet
			# step round.
			if absf(behind) > TURN_IN_PLACE_ANGLE:
				body_yaw = p_view_yaw - signf(behind) * TURN_IN_PLACE_ANGLE
				behind = signf(behind) * TURN_IN_PLACE_ANGLE
			if _stepping_round == 0.0 and move == &"Walking" and absf(behind) >= TURN_IN_PLACE_ANGLE - 0.01:
				_stepping_round = signf(behind)
				step_round = stance.standing(policy.turn(behind), _playing)
			if _stepping_round != 0.0:
				body_yaw += _clamp_abs(behind, (TURN_IN_PLACE_ANGLE / TURN_IN_PLACE_TIME) * p_seconds)
				if absf(_wrap(p_view_yaw - body_yaw)) < 0.01:
					_stepping_round = 0.0
				else:
					_stepping_round = signf(behind)
	_lag_carried = absf(_wrap(p_view_yaw - body_yaw))

	# Upright, or laid along the floor; eased so a change of floor does not snap.
	var lies := move in LIES_ON_FLOOR and not (move == &"LayOnGround" and move_pose.variant == "rising")
	# A pendulum swings about the grip. Tilting the root through the full
	# pendulum angle would swing the head above the bar at its extremes.
	var pivot_arm: Variant = null
	if not is_nan(move_pose.swing_angle) and move_pose.anchor != null:
		pivot_arm = (move_pose.anchor as Vector3) - p_feet
	var wanted := Vector3.UP
	if pivot_arm != null:
		wanted = (pivot_arm as Vector3).normalized()
	elif lies and (c.grounded or move == &"RampSlide"):
		wanted = c.telemetry.floor_normal
	_up = _up.lerp(wanted, _ease(p_seconds, 0.035) if pivot_arm != null else minf(p_seconds / BLEND_TIME, 1.0)).normalized()
	var lean := Vector3.UP.cross(_up)
	var tilt := Quaternion(lean.normalized(), acos(minf(_up.y, 1.0))) if lean.length_squared() > 1e-8 else Quaternion.IDENTITY
	# The figure is modelled facing +Z; the character's yaw 0 faces -Z.
	_root_turn = tilt * Quaternion(Vector3.UP, body_yaw + PI)
	feet = p_feet

	# Following, the head is on the view at once; holding a heading it turns at
	# PKG's rate.
	var head_step := INF if following else HEAD_RATE * p_seconds
	var head_wanted: float = float(move_pose.head.yaw) if move_pose.head != null else _clamp_abs(_wrap(p_view_yaw - body_yaw), HEAD_YAW_LIMIT)
	_head_yaw += _clamp_abs(head_wanted - _head_yaw, head_step)
	# The chest: toward the view itself while following; [PKG] its share of the
	# head's turn otherwise.
	if is_nan(_chest_yaw):
		_chest_yaw = body_yaw
	var share := 0.0 if c.moves.current_name in HANDS_ON_LEDGE else SPINE_YAW_SHARE
	var chest_wanted := p_view_yaw if following else body_yaw + head_wanted * share
	_chest_yaw += _wrap(chest_wanted - _chest_yaw) * _ease(p_seconds, CHEST_FOLLOW_TIME)
	if following:
		# Like the hips: the most bounds what the view gains, and a lag carried
		# out of a hang comes round at TURN_SPEED.
		var trailing := _wrap(p_view_yaw - _chest_yaw)
		var most := maxf(CHEST_MAX_LAG, _chest_lag_carried - TURN_SPEED * p_seconds)
		if absf(trailing) > most:
			_chest_yaw = p_view_yaw - signf(trailing) * most
	_chest_lag_carried = absf(_wrap(p_view_yaw - _chest_yaw))
	var pitch_wanted: float = float(move_pose.head.pitch) if move_pose.head != null else p_view_pitch
	_head_pitch += _clamp_abs(pitch_wanted - _head_pitch, head_step)
	ik.read_move(move, move_pose, c.grounded, p_seconds)

	var v := c.velocity
	var speed := Vector2(v.x, v.z).length()
	velocity = Vector3(v.x, 0.0, v.z)
	grounded = c.grounded
	on_foot = not dead and c.grounded and move_pose.duration <= 0.0 and c.moves.current_name in ON_FOOT
	seconds = p_seconds
	var climbing_low := move == &"Grab" and move_pose.variant == "mantle-low"
	# Left where the climb ended while the arms fade back out: rewound, they
	# would swing through the whole reach on the way.
	if climbing_low:
		_arm_time = _arm_time + p_seconds if _climbing_low else 0.0
		_arm_duration = move_pose.duration
	_climbing_low = climbing_low
	_arm_weight += ((1.0 if climbing_low else 0.0) - _arm_weight) * _ease(p_seconds, BLEND_TIME)
	var was_tucked := _last_tucked
	# From a coil to the landing: the move hands the tuck to Falling, and the
	# body stays short through it.
	_last_tucked = c.posture.tucked
	var state := DfClipPolicy.BodyState.new()
	state.move = move
	state.variant = move_pose.variant
	state.side = move_pose.side
	state.speed = speed
	state.forward_arc = c.in_forward_arc(v)
	var fwd := c.forward
	var rgt := c.right
	state.travel_angle = NAN if speed < 0.2 else atan2(v.x * rgt.x + v.z * rgt.z, v.x * fwd.x + v.z * fwd.z)
	state.walk_held = c.input.walk_held
	state.pushing = c.input.move.length() > 0.01
	state.tucked = c.posture.tucked
	# A dodge with forward held is a leap across; one with the strafe key alone is not.
	var sideways := state.move == &"DodgeJump"
	var thrown: bool = state.move == &"SpringBoard" and state.variant == "rise"
	var aloft: bool = state.move == &"Falling" or sideways or thrown or (state.move == &"Jump" and state.variant == "")
	if not aloft or state.tucked:
		leap.end()
	elif (state.move != _last_move or (thrown and not _was_thrown)) and speed >= DfLeap.FROM_SPEED \
			and (c.input.move.y > 0.01 if sideways else state.forward_arc) \
			and (_last_move == &"Walking" or thrown or (_last_move == &"Falling" and state.move != &"Falling")):
		leap.begin(leap.pushing_foot(_playing), _playing, state.move != &"Falling", stance.stride())
	_was_thrown = thrown
	leap.step_on(state.variant if state.move == &"SpringBoard" and state.variant.begins_with("step") else "",
		_playing, move_pose.duration * 0.5)
	leap.update(p_seconds, c.time_to_land, c.time_to_fall)
	state.leap = leap.foot
	if sideways and leap.foot < 0:
		dodging = state.side
	elif state.move != &"Falling" or leap.foot >= 0:
		dodging = 0
	dodge_arms.update(dodging, worn.third_person, p_seconds)
	# A leap across comes down travelling outside the arc and is steered into it within a
	# few steps. The sprint takes it up at once: through the jog's sideways clip, the hips
	# swing to the front and out again.
	if leap.foot >= 0:
		_off_leap = true
	elif state.move != &"Walking" or state.forward_arc or c.input.move.y <= 0.01:
		_off_leap = false
	elif _off_leap:
		state.forward_arc = true

	if step_round != "" and clips.has(step_round):
		_once = step_round
		_once_left = (clips[step_round] as DfClip).seconds
		_playing = null
	if dead:
		_once = ""
		_coil_hold = false
	if state.move != _last_move:
		if was_tucked and (state.move == &"Crouch" or state.move == &"Walking") and _playing != null:
			# [PKG] The clip ON SCREEN, not the tuck: after a grab or a wall the
			# airborne stretch can end with something else showing.
			_once = clip
			_once_left = COIL_LANDING_HOLD
			_coil_hold = true
		elif not (_coil_hold and _once != ""):
			var one := stance.standing(policy.oneshot(_last_move, state.move, state), _playing)
			_once = one if one != "" and clips.has(one) else ""
			_once_left = (clips[_once] as DfClip).seconds if _once != "" else 0.0
			_coil_hold = false
		_last_move = state.move
	if _once != "":
		_once_left -= p_seconds
		# The clip runs on its own clock and may end before this count does:
		# once it has stopped, nothing is posing the bones.
		var over: bool = _playing != null and _playing == clips.get(_once) and not _playing.playing
		var moved := state.pushing and policy.standing_only(_once)
		if moved:
			_once = ""
		elif over or _once_left <= 0.0:
			# The view kept turning and the step's clip has run out with the body
			# still coming round: step again, the way it is turning now. DO NOT
			# leave this to the quarter-turn trigger: a view turning faster than
			# the body is never caught, the trigger never re-arms, and the body is
			# swivelled on feet that have stopped moving.
			var again := stance.standing(policy.turn(_stepping_round), null) if policy.is_turn(_once) and _stepping_round != 0.0 else ""
			_once = again if again != "" and clips.has(again) else ""
			if _once != "":
				_once_left = (clips[_once] as DfClip).seconds
				_playing = null

	# [PKG] lower_body_twist. In the forward arc ONE forward clip plays for every
	# direction, so the hips carry the way of travel. ZERO wherever the eight-way
	# set is playing: those clips turn the hips themselves, and a turn on top of
	# an authored one judders. Measured from where the hips face, which trails
	# the view here. A leap keeps it: let go in the air, the legs swing round to the
	# view and back again at the landing.
	var leaping := state.leap >= 0
	var twisting := (state.move == &"Walking" or leaping) and speed > DfClipPolicy.RUN_REFERENCE * DfClipPolicy.SPEED_SCALE_MIN \
		and (state.forward_arc or leaping) and _once == ""
	var across := _wrap(atan2(-v.x, -v.z) - body_yaw)
	# The view swung round in the air: past this the legs would flick from one side to
	# the other.
	if leaping and absf(across) > deg_to_rad(120.0):
		across = 0.0
	var twist_wanted := _clamp_abs(across, deg_to_rad(DfLeap.HIPS_TURN_DEG) if leaping else LOWER_TWIST_LIMIT) if twisting else 0.0
	# Eased: it swings 45 degrees the instant a strafe key goes down.
	_twist += _clamp_abs(twist_wanted - _twist, HEAD_RATE * p_seconds)

	var name := _once
	if name == "":
		for candidate in policy.candidates(state):
			if clips.has(candidate):
				name = candidate
				break
		if state.move in ON_FOOT:
			name = stance.standing(name, _playing)
	var next: DfClip = clips.get(name) if name != "" else null
	if next != null and next != _playing:
		# With nothing else on the bones a clip fading in is blended against the
		# figure's rest pose: the first clip of all starts whole, not faded.
		if _active.is_empty():
			next.weight = 1.0
		# A clip asked for again while it is still running starts over.
		next.stop()
		next.start()
		# The run goes on from where the leap has the legs: on the other foot, or still
		# in the step a kerb was run off in.
		if name == "Sprint" and _playing != null and _playing.name in DfLeap.NAMES:
			next.time = fposmod(_playing.time, next.animation.length)
		var step_on := stance.taken_up_at(next, _playing)
		if step_on >= 0.0:
			next.time = step_on
		var swung := dodge_arms.goes_on_at(next)
		if swung >= 0.0:
			next.time = swung
		_playing = next
		clip = DfStance.base(name)
		if not (next in _active):
			_active.append(next)
	poses.update(clip, p_seconds)
	if _playing != null:
		_playing.speed_ratio = (CROUCH_RATE if _once.begins_with("Crouch_") else 1.0) if _once != "" else ik.play_rate(clip,
			policy.play_rate(clip, _playing.seconds, _playing.looping, state, move_pose.duration), speed, c.grounded)

	var step := p_seconds / BLEND_TIME if BLEND_TIME > 0.0 else 1.0
	var nudge: Vector3 = tuning.offsets.get(clip, Vector3.ZERO)
	_offset += (nudge - _offset) * minf(step, 1.0)
	# In the body's frame: x to its right, z behind it. Metres in the world, as
	# PKG tuned them on this body.
	var sin_yaw := sin(body_yaw)
	var cos_yaw := cos(body_yaw)
	clip_offset = Vector3(cos_yaw * _offset.x + sin_yaw * _offset.z, _offset.y, -sin_yaw * _offset.x + cos_yaw * _offset.z)
	var root_position := feet + clip_offset
	# Physics swings the centre of mass on a shorter radius. Keep the full
	# shoulder-to-feet length so the bar never passes through the head.
	if pivot_arm != null:
		_swing_offset = (pivot_arm as Vector3) - _up * (body_height + 0.1 * mannequin_scale)
		_swing_offset *= minf(1.0, c.moves.time / BLEND_TIME)
	else:
		_swing_offset *= maxf(0.0, 1.0 - step)
	root_position += _swing_offset
	# Settle until the arms are all but straight: a body hung by its hands with
	# arm to spare folds its elbows behind its head. Asked of the worn body, whose
	# arms are the ones seen, on the frame before.
	if ik.hanging:
		if ik.slack > -INF and is_nan(move_pose.swing_turn):
			# Let the smaller chase model rise to the bar only once the root
			# has swung into place. During the catch the wrists are still blending.
			var limit := HANG_MOST * mannequin_scale
			var rise := limit if pivot_arm != null and c.moves.time >= BLEND_TIME else 0.0
			_hang_drop = clampf(_hang_drop + ik.slack * _ease(p_seconds, HANG_TIME), -rise, limit)
	else:
		_hang_drop *= maxf(0.0, 1.0 - step)
	root_position -= _up * _hang_drop
	# Swung about the holding hand's grip, not the feet: that hand stays where it holds.
	root_position = ik.swing_root(root_position, swing)
	# Snapped on, eased off: eased on, the hips drift off the path for as long as
	# the ramp lasts.
	_lift_cancel = 1.0 if move_pose.duration > 0.0 else _lift_cancel * (1.0 - minf(step, 1.0))
	global_transform = Transform3D(Basis(_root_turn).scaled(Vector3.ONE * scale_factor), root_position)

	var kept: Array[DfClip] = []
	for each in _active:
		var target := 1.0 if each == _playing else 0.0
		if each.weight != target:
			# Stopped AT the target, never past it.
			each.weight = minf(each.weight + step, target) if target > each.weight else maxf(each.weight - step, target)
			# Never the clip on screen: on a frame of no length it is still at 0
			# and has only just been started.
			if each.weight == 0.0 and each != _playing:
				each.stop()
		if each.weight > 0.0 or each == _playing:
			kept.append(each)
	_active = kept

## The clips move on by `dt`, and their weighted pose is sampled into `_sampled`.
## The weights handed over add up to one: short of one, the pose would jump the
## frame a clip stops and takes its share away.
func _animate(dt: float) -> void:
	for each in _active:
		each.advance(dt)
	leap.place(_playing)
	var total := 0.0
	for each in _active:
		total += each.weight
	_sampled.reset()
	if total <= 0.0:
		return
	var entries: Array = []
	for each in _active:
		if each.weight > 0.0:
			entries.append([each, each.weight / total, each.time])
	_sample(entries)
	stance.watch(_sampled, dt)

## Puts the blend of `entries` ([clip, weight, time], weights adding to one) on
## `_sampled`. A bone a clip has no track for takes rest for that clip's share.
## Positions and scales are averaged, rotations slerped in turn by each clip's
## share of the weight so far, as Babylon blends them.
func _sample(entries: Array) -> void:
	var motion := _motion_scale
	_touched.clear()
	for e in entries:
		var c: DfClip = e[0]
		var w: float = e[1]
		var t: float = e[2]
		var anim := c.animation
		for entry in c.tracks:
			var b: int = entry[0]
			if _w_pos[b] == 0.0 and _w_rot[b] == 0.0 and _w_scl[b] == 0.0:
				_touched.append(b)
				_acc_pos[b] = Vector3.ZERO
				_acc_scl[b] = Vector3.ZERO
			if entry[1] >= 0:
				_acc_pos[b] += anim.position_track_interpolate(entry[1], t) * motion * w
				_w_pos[b] += w
			if entry[2] >= 0:
				var q := anim.rotation_track_interpolate(entry[2], t)
				if _w_rot[b] == 0.0:
					_acc_rot[b] = q
				else:
					_acc_rot[b] = _acc_rot[b].slerp(q, w / (_w_rot[b] + w))
				_w_rot[b] += w
			if entry[3] >= 0:
				_acc_scl[b] += anim.scale_track_interpolate(entry[3], t) * w
				_w_scl[b] += w
	for b in _touched:
		var wp := _w_pos[b]
		if wp > 0.0:
			_sampled.position[b] = _acc_pos[b] + _sampled.rest_position[b] * (1.0 - wp) if wp < 1.0 else _acc_pos[b] / wp
		var wr := _w_rot[b]
		if wr > 0.0:
			_sampled.rotation[b] = _sampled.rest_rotation[b].slerp(_acc_rot[b], wr) if wr < 1.0 - 1e-6 else _acc_rot[b]
		var ws := _w_scl[b]
		if ws > 0.0:
			_sampled.scale[b] = _acc_scl[b] + _sampled.rest_scale[b] * (1.0 - ws) if ws < 1.0 else _acc_scl[b] / ws
		_w_pos[b] = 0.0
		_w_rot[b] = 0.0
		_w_scl[b] = 0.0
	_sampled.invalidate_all()

## [PKG _drive_arm_overlay] The climb's arms over the body's own, SCRUBBED to the
## pull-up's progress rather than played: the clip is 0.73 s and the pull-up
## longer, and played on its own clock the arms swing more than once across one
## climb.
func _overlay_arms() -> void:
	if _arm_overlay.is_empty() or _arm_weight <= 1e-3:
		return
	var overlay: DfClip = _arm_overlay.clip
	var progress := minf(_arm_time / _arm_duration, 1.0) if _arm_duration > 0.0 else 1.0
	var t := overlay.from + (overlay.animation.length - overlay.from) * progress
	for track in _arm_overlay.tracks:
		var b: int = track[0]
		var target := overlay.animation.rotation_track_interpolate(track[1], t)
		_sampled.set_rotation(b, _sampled.rotation[b].slerp(target, _arm_weight))

## The lean of a clip's pelvis at its first frame and at its furthest from that,
## sampled through it, in the root's frame; empty when it hardly leans.
func _measure_lean(c: DfClip) -> Dictionary:
	var to_root := _skeleton_in_root.basis.get_rotation_quaternion()
	var rest := 0.0
	var peak := 0.0
	var frames := 32
	for i in frames + 1:
		_sampled.reset()
		_sample([[c, 1.0, c.from + (c.animation.length - c.from) * float(i) / float(frames)]])
		var up := (to_root * _sampled.global_pose(_hips).basis.get_rotation_quaternion()) * Vector3.UP
		var lean := atan2(up.x, up.y)
		if i == 0:
			rest = lean
			peak = lean
		elif absf(lean - rest) > absf(peak - rest):
			peak = lean
	return {rest = rest, peak = peak} if absf(peak - rest) > 1e-3 else {}

## The bones turned to the view and corrected, IK given its turn, the head's
## displacement measured, the worn pose committed. Turns the head, and the chest a
## little, to where the view points: the head ends at the whole angle, each
## bone's turn carrying everything above it, so the chest's share is taken out
## of what the neck and head add.
func _turn_head() -> void:
	_sampled.to_world = global_transform * _skeleton_in_root
	ik.begin_pose()
	_overlay_arms()
	dodge_arms.overlay(_sampled)
	# The clip's own lean, before the head's turn reaches the hips.
	var measured: Dictionary = _vault_lean.get(_playing, {}) if _playing != null else {}
	if not measured.is_empty():
		var swing_share := clampf((pelvis_lean() - float(measured.rest)) / (float(measured.peak) - float(measured.rest)), 0.0, 1.0)
		# A lean is positive to the figure's left (its own +X).
		vault_bank = swing_share if float(measured.peak) < float(measured.rest) else -swing_share
	else:
		vault_bank = null
	var facing := body_yaw + PI
	# The body's own right, in the world: what a nod turns about.
	var right := Vector3(-cos(facing), 0.0, sin(facing))
	# Never past the head: the neck would have to turn back the other way.
	var chest := _wrap(_chest_yaw - body_yaw)
	var spine_yaw := clampf(chest, 0.0, _head_yaw) if _head_yaw >= 0.0 else clampf(chest, _head_yaw, 0.0)
	var spine_pitch := (minf(_head_pitch, SPINE_PITCH_UP) if _head_pitch > 0.0 else maxf(_head_pitch, -SPINE_PITCH_DOWN)) * 0.5
	# Lower bones of the chest turn less than upper ones.
	var n := _spine.size()
	var total := float(n * (n + 1)) / 2.0
	# [PKG] The hips first: turning them carries the legs, and the chest with
	# them; the chest takes that straight back off, so the turn is at the waist.
	_turn_bone(_hips, _twist, 0.0, right, poses.turn("Hips", _root_turn))
	# In a leap the chest goes some of the way with the hips; the head does not.
	var with_hips := _twist * leap.chest_share
	for i in n:
		var b := _spine[i]
		_turn_bone(b, (spine_yaw + with_hips - _twist) * float(i + 1) / total, spine_pitch * float(i + 1) / total, right,
			poses.turn(_names[b], _root_turn))
	var m := float(_head.size())
	for b in _head:
		_turn_bone(b, (_head_yaw - spine_yaw - with_hips) / m, (_head_pitch - spine_pitch) / m, right,
			poses.turn(_names[b], _root_turn))
	leap.pose_limbs(_sampled, right.rotated(Vector3.UP, with_hips), right.rotated(Vector3.UP, _twist), worn.third_person)
	if poses.touches_limbs:
		for limb in _limbs:
			_turn_bone(limb[1], 0.0, 0.0, right, poses.turn(limb[0], _root_turn))

	# Eased off once the beam is left: snapping the spine upright would jerk the
	# hands despite the arm blend.
	beam.update(_move_pose.lean, seconds, worn.third_person)
	if not beam.idle() and n > 0:
		var forward := Vector3(-sin(body_yaw), 0.0, -cos(body_yaw))
		_sampled.turn_in_world(_hips, Quaternion(forward, beam.legs))
		var lean := Quaternion(forward, (beam.waist - beam.legs) / float(n))
		for b in _spine:
			_sampled.turn_in_world(b, lean)
		var level := Quaternion(forward, -beam.waist * DfBeamPose.HEAD_LEVEL / m)
		for b in _head:
			_sampled.turn_in_world(b, level)

	# [PKG] set_clip_lift_cancelled. A clip that plays in place still lifts its
	# HIPS as far as the real action rose (StepUp 0.48 m, SafetyVault 0.83,
	# ClimbUp_2m 1.2), and a move that carries the body along a path has already
	# risen that far: the same metre twice. Only the RISE is taken out. DO NOT
	# take out a dip below rest: it is the clip gathering itself, the path has no
	# downward leg to double it, and cancelling it lifts the whole figure the
	# instant the clip cuts in.
	if _lift_cancel > 0.0:
		var lift := _sampled.world_position(_hips).y - global_position.y - _pelvis_rest
		global_position.y -= maxf(lift, 0.0) * _lift_cancel
		_sampled.to_world = global_transform * _skeleton_in_root

	var skull := _head[_head.size() - 1]
	var rest := Quaternion(Vector3.UP, facing) * _head_rest
	head_displacement = _sampled.world_position(skull) - feet - rest
	worn.retarget(seconds, clip)
	# Preserve the clip's camera reference while following the displacement
	# from foot placement, the swing and the planted-hand chest lean.
	var head := worn._collar[-1]
	var before := pose.world_position(head)
	var ik_from := Time.get_ticks_usec()
	ik.bend(character.moves.current_name, _move_pose)
	for pass_fn in ik_pass:
		pass_fn.call(self)
	worn.finish_arms(seconds)
	ik_usec = Time.get_ticks_usec() - ik_from
	head_displacement += pose.world_position(head) - before
	pose.commit()
	posed.emit(self)

## Turns one bone about its own joint, in the WORLD's axes whatever its rest
## pose is; then by `extra`, a world turn, when given. Everything a bone is
## turned by in a frame goes through ONE call.
func _turn_bone(b: int, yaw: float, pitch: float, right: Vector3, extra: Variant) -> void:
	if b < 0:
		return
	if yaw == 0.0 and pitch == 0.0 and extra == null:
		return
	var look := Quaternion(Vector3.UP, yaw) * Quaternion(right, pitch)
	var turn: Quaternion = (extra as Quaternion) * look if extra != null else look
	_sampled.turn_in_world(b, turn)


static func _ease(dt: float, time: float) -> float:
	return 1.0 - exp(-dt / time)

static func _clamp_abs(value: float, limit: float) -> float:
	return clampf(value, -limit, limit)

static func _wrap(radians: float) -> float:
	return DfCharacter.wrap_angle(radians)
