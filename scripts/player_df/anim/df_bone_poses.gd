class_name DfBonePoses
extends RefCounted

# dfgk body/bone-pose.ts, [PKG] BonePoseOffset: named bones turned by fixed
# angles on top of a clip that is nearly right, faded in and out while that
# clip plays. Angles, not IK: nothing here knows where the floor is, so a hand
# is put NEAR the ground by its angles, not planted on it.
#
# Degrees each bone is turned, as Euler angles about the FIGURE's own axes (x
# across to its left, y up, z forward, as the figure's root holds them, floor
# tilt included), about the bone's own joint, composed y * x * z (Godot's
# from_euler default, YXZ). A positive x pitches a bone forward. Applied parents
# first, so a turn at the waist carries everything above it before the chest's
# own turn is added.
#
# dfgk keeps only the spine and the legs of PKG's own poses: PKG tuned its arm
# turns and its coil pose on its own character, and on another body they twist
# the arms together and roll the sitting idle into a wrong tuck. The body
# scene's own corrective poses (BonePoseOffset nodes) are therefore NOT used by
# this player -- DfFigure switches them off. They pull against the leg IK,
# which aims at the figure's feet, and lying down they put the first-person eye
# inside the chest.

const POSES := [
	{
		# [PKG] LyingPose, its spine and legs. The pack's knock-down ends flat on
		# the floor; a little flex at the waist and chest reads as a body that
		# went down and is holding itself up, not one laid out.
		clips = ["LiftAir_Fall"],
		rotations = {
			"Spine": Vector3(35, 0, 0),
			"Chest": Vector3(15, 0, 0),
			"Neck": Vector3(30, 0, 0),
			"LeftUpperLeg": Vector3(-31, 0, 0),
			"LeftLowerLeg": Vector3(70, 0, 0),
			"LeftFoot": Vector3(-7, 0, 0),
			"RightUpperLeg": Vector3(-3, 0, 0),
			"RightLowerLeg": Vector3(17, 0, 0),
			"RightFoot": Vector3(-21, 0, 0),
		},
	},
	{
		# The sitting idle stands in for the tuck, its knees splayed wide (0.61 m
		# apart on the UAL mannequin). Swung in about the up axis the feet come
		# with the knees (0.40 m, ankles 0.24); about the forward axis only the
		# knees would. Past 20 degrees the feet cross.
		clips = ["GroundSit_Idle"],
		rotations = {"LeftUpperLeg": Vector3(0, -20, 0), "RightUpperLeg": Vector3(0, 20, 0)},
	},
]

## [PKG] ClipScopedModifier.blend_time: seconds a correction takes to come on or
## go off as clips change.
const POSE_BLEND := 0.2

## Every limb bone some pose turns, parents before children.
const POSED_LIMBS: Array[String] = ["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]

## The figure's own axes.
const LEFT := Vector3(1, 0, 0)
const FORWARD := Vector3(0, 0, 1)

var weights: PackedFloat64Array
var _was_on := false

func _init() -> void:
	weights.resize(POSES.size())

## Chases each pose's weight toward 1 while its clip plays, 0 otherwise.
func update(clip: String, seconds: float) -> void:
	_was_on = on
	var step := seconds / POSE_BLEND if POSE_BLEND > 0.0 else INF
	for i in POSES.size():
		var wanted := 1.0 if clip in POSES[i].clips else 0.0
		weights[i] += clampf(wanted - weights[i], -step, step)

var on: bool:
	get:
		for w in weights:
			if w > 0.0:
				return true
		return false

## Whether the limbs are turned this frame: while a pose is on, and the frame it
## goes off.
var touches_limbs: bool:
	get:
		return on or _was_on

## The world turn for `bone` under a root turned by `root`, or null when no pose
## turns it.
func turn(bone: String, root: Quaternion) -> Variant:
	var total: Variant = null
	for i in POSES.size():
		var w := weights[i]
		var rotations: Dictionary = POSES[i].rotations
		if w <= 0.0 or not rotations.has(bone):
			continue
		var r: Vector3 = rotations[bone]
		var local := Quaternion(Vector3.UP, deg_to_rad(r.y * w)) \
			* Quaternion(LEFT, deg_to_rad(r.x * w)) \
			* Quaternion(FORWARD, deg_to_rad(r.z * w))
		var world := root * local * root.inverse()
		total = world if total == null else world * (total as Quaternion)
	return total
